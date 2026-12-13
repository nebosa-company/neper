// The JavaScript interpreter core (browser tracker 5.3/5.4/5.6): values, objects, environments and a tree-walking evaluator
// over the flat tree of `e.js.ast`.
//
// A `Value` is undefined, null, boolean, number (f64), string (UTF-8 `str`; length and indexing count UTF-16 code units, see
// `units`), symbol or object. Objects live in an arena and are never freed while their realm lives (there is no collector
// yet: a realm is discarded whole). An object keeps its own properties in insertion order in `props` (linear scan, plus a
// hash index once it grows), array elements in `elems`, and a class tag the builtins use to recognise their instances.
// Exceptions travel as the `Throw` error with the thrown value in `Interp.thrown`. Generators, async functions, proxies,
// modules and BigInt are not implemented yet.
//
// Builtins (`Object`, `Array`, ...) live in `e.js.realm`, which fills `Interp.protos` and the global object; this module
// only needs the intrinsics it reaches through `Interp`.

use e.data.list as list
use e.data.map as map
use e.js.ast as ast
use e.js.bigint as bigint
use e.js.early as early
use e.js.parser as jsparse
use e.math
use e.mem
use e.str
use e.sync
use e.thread
use e.time

error Throw
error OutOfMemory
error Unsupported

// Object classes.
const C_OBJECT: u8 = 0u8
const C_ARRAY: u8 = 1u8
const C_FUNCTION: u8 = 2u8
const C_ERROR: u8 = 3u8
const C_BOOLEAN: u8 = 4u8
const C_NUMBER: u8 = 5u8
const C_STRING: u8 = 6u8
const C_SYMBOL: u8 = 7u8
const C_DATE: u8 = 8u8
const C_REGEXP: u8 = 9u8
const C_ARGUMENTS: u8 = 10u8
const C_MAP: u8 = 11u8
const C_SET: u8 = 12u8
const C_PROMISE: u8 = 13u8
const C_GENERATOR: u8 = 14u8
const C_BOUND: u8 = 15u8
const C_PROXY: u8 = 16u8
const C_WEAKMAP: u8 = 17u8
const C_WEAKSET: u8 = 18u8
const C_BIGINT: u8 = 19u8
const C_ARRAYBUFFER: u8 = 20u8
const C_TYPEDARRAY: u8 = 21u8
const C_DATAVIEW: u8 = 22u8
const C_ITERATOR: u8 = 23u8
const C_NAMESPACE: u8 = 24u8
const C_SHADOWREALM: u8 = 25u8
const C_WMODULE: u8 = 26u8
const C_WINSTANCE: u8 = 27u8
const C_WMEMORY: u8 = 28u8
const C_WTABLE: u8 = 29u8
const C_WGLOBAL: u8 = 30u8

// Property flags.
const P_WRITABLE: u8 = 1u8
const P_ENUMERABLE: u8 = 2u8
const P_CONFIGURABLE: u8 = 4u8
const P_ACCESSOR: u8 = 8u8
const P_DEFAULT: u8 = 7u8
const P_HIDDEN: u8 = 5u8

type Sym = struct { description: str, has_description: bool, id: u32, registered: bool, private: bool }

type Value = union enum u8 { Undefined, Null, Bool: bool, Num: f64, Str: str, Sym: *Sym, Obj: *Obj, Big: bigint.Big }

// A property key: a string name (`idx` >= 0 when it is a canonical array index) or a symbol.
type Key = struct { name: str, sym: *Sym, idx: i64 }

type Prop = struct { key: Key, value: Value, getter: *Obj, setter: *Obj, flags: u8 }

type NativeFn = fn(*Interp, Value, []const Value) -> (Value, err)

// Modules (module.e): the host resolves, fetches and parses a module (answers its record), and the evaluator calls back for
// dynamic `import()` (op 1: value is the specifier) and `import.meta` (op 2), told which program asked.
type ModuleLoader = fn(*Interp, str, str) -> (*void, err)
type ModuleHook = fn(*Interp, u8, Value, *const ast.Program) -> (Value, err)

// A module namespace object's exports, sorted by name: the binding a name reads (an environment and a binding name) or, for
// `export * as ns`, the namespace object itself.
type NsEntry = struct { name: str, env: *Env, binding: str, ns_value: Value, is_ns: bool }
type NsData = struct { entries: []const NsEntry, deferred: bool, module: *void }

// The Proxy internal methods live in b_proxy.e; `op` is one of PX_* (see the end of this file).
type ProxyHook = fn(*Interp, u8, *Obj, Key, Value, Value) -> (Value, err)

type Env = struct { vars: list.List[Binding], parent: *Env, with_obj: *Obj, has_with: bool, is_var: bool, captured: bool, in_params: bool, owns_arguments: bool, argobj: *Obj }

// Binding flags.
const B_CONST: u8 = 1u8
const B_TDZ: u8 = 2u8
const B_STRICT_CONST: u8 = 4u8
// An import binding: `value` names the binding of the exporting module's environment (`target`) it reads.
const B_ALIAS: u8 = 8u8
// A let / const / class binding (set with the temporal dead zone): a sloppy direct eval's `var` may not redeclare it.
const B_LEX: u8 = 16u8
// A `var` created by sloppy direct eval is configurable: `delete x` removes it.
const B_DELETABLE: u8 = 32u8

type Binding = struct { name: str, value: Value, flags: u8, target: *Env }

type Obj = struct {
    class: u8, proto: *Obj, has_proto: bool, extensible: bool,
    props: list.List[Prop], index: map.Map[str, usize], indexed: bool,
    elems: list.List[Value], holes: bool,
    // functions
    prog: *const ast.Program, node: u32, env: *Env, native: NativeFn, has_native: bool, ctor_kind: u8, home: *Obj, has_home: bool,
    fields: *Obj, has_fields: bool, this_val: Value, this_cell: *Obj, bound_target: *Obj, bound_this: Value, bound_args: []const Value,
    // primitive wrappers, dates, internal slots
    prim: Value, data: *void, num: f64, text: str, aux: *Obj, id: u64, realm: *Interp, pmeths: *Obj, has_pmeths: bool, pinits: *Obj, has_pinits: bool
}

// Constructor kinds of a function object.
const K_NONE: u8 = 0u8
const K_BASE: u8 = 1u8
const K_DERIVED: u8 = 2u8
// The host's [[IsHTMLDDA]] object ($262.IsHTMLDDA): typeof "undefined", falsy, loosely equal to null and undefined, callable.
const K_DDA: u8 = 99u8

type Protos = struct {
    object: *Obj, function: *Obj, array: *Obj, string: *Obj, number: *Obj, boolean: *Obj, symbol: *Obj, error_proto: *Obj,
    type_error: *Obj, range_error: *Obj, syntax_error: *Obj, reference_error: *Obj, eval_error: *Obj, uri_error: *Obj,
    iterator: *Obj, array_iterator: *Obj, generator: *Obj, promise: *Obj, regexp: *Obj, date: *Obj, map: *Obj, set: *Obj,
    bigint: *Obj, arguments: *Obj, gen_function: *Obj, async_function: *Obj, async_generator: *Obj, async_gen_function: *Obj, map_iterator: *Obj, set_iterator: *Obj, weakmap: *Obj, weakset: *Obj, regexp_string_iterator: *Obj, array_buffer: *Obj, typed_array: *Obj, data_view: *Obj, aggregate_error: *Obj
}

// Shared by a main realm and the agent realms ($262.agent) it starts, each on its own thread.
type Waiter = struct { used: bool, notified: bool, buf: *Obj, byte: usize, seq: u64, is_async: bool, promise: *Obj, owner: *Interp, deadline: f64 }
type AgentHub = struct {
    lock: sync.Mutex, cond: sync.Condition, waiters: [64]Waiter, wseq: u64,
    live: u32, starting: u32, receivers: u32, pending: u32, shutdown: bool,
    gen: u64, msg: Value, msg_num: f64, reports: [64]str, rhead: usize, rtail: usize
}

// A tagged template's strings array is made once per call site (the program and the template node) in each realm.
type TemplateSite = struct { prog: *const ast.Program, node: u32, obj: *Obj }

type Interp = struct {
    a: *mem.Arena, protos: Protos, global: *Obj, global_env: *Env, thrown: Value, depth: u32, max_depth: u32, eval_depth: u32,
    next_symbol: u32, callee: *Obj, new_target: Value, has_new_target: bool, steps: u64, step_limit: u64,
    sym_iterator: *Sym, sym_has_instance: *Sym, sym_to_primitive: *Sym, sym_to_string_tag: *Sym, sym_species: *Sym,
    sym_async_iterator: *Sym, sym_is_concat_spreadable: *Sym, sym_unscopables: *Sym, sym_dispose: *Sym, sym_async_dispose: *Sym, sym_match: *Sym, sym_replace: *Sym,
    sym_search: *Sym, sym_split: *Sym, sym_match_all: *Sym, registry: list.List[*Sym], message: str, host: *void, hole: *Sym, eval_fn: *Obj, last: *Obj, rng_state: u64, next_object: u64, jobs: list.List[Job], promise_ctor: *Obj, regexp_ctor: *Obj, array_buffer_ctor: *Obj, last_abstract: *Obj, ta_ctors: [13]*Obj, ta_protos: [13]*Obj, last_print: str, quiet: bool, px_hook: ProxyHook, px_err: err, mem_limit: usize, array_values_fn: *Obj, array_next_fn: *Obj, obj_to_string_fn: *Obj, env_free: *Env, suppressed_ctor: *Obj, array_ctor: *Obj, function_ctor: *Obj, str_iter_proto: *Obj, thrower: *Obj, proto_indexed: bool, var_names: list.List[str], var_names_init: bool, tmpl_sites: list.List[TemplateSite], tmpl_init: bool, gprog: *ast.Program, rx_valid: bool, rx_input_ok: bool, rx_input: str, rx_units: []const u16, rx_caps: []const i64, ux_src: str, ux_units: []const u16,
    modules: list.List[*void], module_loader: ModuleLoader, module_hook: ModuleHook, has_modules: bool, script_url: str,
    pending_module_body: bool, caller: *Interp, has_caller: bool, donor: *Interp, hub: *AgentHub, has_hub: bool, tzdb: *void, has_tzdb: bool, shadow_proto: *Obj, eval_early: bool, eval_probe: bool, class_hint: str, tail_fn: Value, tail_this: Value, tail_args: []const Value, tail_set: bool, mod_order: u32, loading_internal: bool, rx_quiet: bool,
    gens: list.List[*GenState], wasm: *void, no_eval: bool
}

fn root_realm(it: *Interp) -> *Interp {
    var r = it
    while r.donor != null_interp() { r = r.donor }
    ret r
}

fn hub_peek(it: *Interp) -> (*AgentHub, bool) {
    let r = root_realm(it)
    ret (r.hub, r.has_hub)
}

fn hub_of(it: *Interp) -> *AgentHub {
    let r = root_realm(it)
    if !r.has_hub {
        let (cell, ce) = mem.alloc[AgentHub](r.a, 1usize)
        if ce == ok {
            var blank: AgentHub = zero
            blank.lock = sync.mutex()
            blank.cond = sync.condition()
            blank.msg = undefv()
            cell[0usize] = blank
            r.hub = &cell[0usize]
            r.has_hub = true
        }
    }
    ret r.hub
}

// Ends every agent thread of this realm and waits for them: their arenas are carved from the realm's, which is about to be reused.
fn agents_shutdown(it: *Interp) {
    let (h, has) = hub_peek(it)
    if !has { ret }
    sync.mutex_lock(&h.lock)
    h.shutdown = true
    sync.condition_broadcast(&h.cond)
    var tries = 0u32
    while h.live > 0u32 && tries < 2000u32 {
        let w = sync.condition_wait_for(&h.cond, &h.lock, time.millis(20i64))
        tries += 1u32
    }
    sync.mutex_unlock(&h.lock)
}

fn null_interp() -> *Interp {
    var none: *Interp = zero
    ret none
}

fn undefv() -> Value {
    var v: Value = .Undefined
    ret v
}
fn null_value() -> Value {
    var v: Value = .Null
    ret v
}
fn bool_value(b: bool) -> Value { ret Value { Bool: b } }
fn num_value(n: f64) -> Value { ret Value { Num: n } }
fn str_value(s: str) -> Value { ret Value { Str: s } }
fn obj_value(o: *Obj) -> Value { ret Value { Obj: o } }

fn is_undefined(v: Value) -> bool {
    switch v {
    case .Undefined:
        ret true
    default:
        ret false
    }
}

fn is_null(v: Value) -> bool {
    switch v {
    case .Null:
        ret true
    default:
        ret false
    }
}

fn is_nullish(v: Value) -> bool {
    switch v {
    case .Undefined:
        ret true
    case .Null:
        ret true
    default:
        ret false
    }
}

fn is_object(v: Value) -> bool {
    switch v {
    case .Obj as o:
        ret true
    default:
        ret false
    }
}

fn is_number(v: Value) -> bool {
    switch v {
    case .Num as n:
        ret true
    default:
        ret false
    }
}

fn is_string(v: Value) -> bool {
    switch v {
    case .Str as s:
        ret true
    default:
        ret false
    }
}

fn as_object(v: Value) -> *Obj {
    switch v {
    case .Obj as o:
        ret o
    default:
        var none: *Obj = zero
        ret none
    }
}

fn null_obj() -> *Obj {
    var none: *Obj = zero
    ret none
}

fn null_sym() -> *Sym {
    var none: *Sym = zero
    ret none
}

fn is_callable(v: Value) -> bool {
    switch v {
    case .Obj as o:
        ret o.class == C_FUNCTION || o.class == C_BOUND || (o.class == C_PROXY && o.num == 1.0f64)
    default:
        ret false
    }
}

fn is_array(v: Value) -> bool {
    switch v {
    case .Obj as o:
        ret o.class == C_ARRAY
    default:
        ret false
    }
}

// --- numbers

fn is_nan(x: f64) -> bool { ret x != x }

fn is_finite(x: f64) -> bool { ret x == x && x - x == 0.0f64 }

fn is_infinite(x: f64) -> bool { ret x == x && x - x != 0.0f64 }

fn nan() -> f64 {
    var z = 0.0f64
    ret z / z
}

fn infinity() -> f64 {
    var z = 0.0f64
    ret 1.0f64 / z
}

fn is_neg_zero(x: f64) -> bool { ret x == 0.0f64 && 1.0f64 / x < 0.0f64 }

fn trunc(x: f64) -> f64 {
    if !is_finite(x) { ret x }
    if x >= 9007199254740992.0f64 || x <= -9007199254740992.0f64 { ret x }
    let t = f64(i64(x))
    if t == 0.0f64 && x < 0.0f64 { ret -0.0f64 }
    ret t
}

fn floor(x: f64) -> f64 {
    if !is_finite(x) { ret x }
    if x >= 9007199254740992.0f64 || x <= -9007199254740992.0f64 { ret x }
    var t = f64(i64(x))
    if t > x { t = t - 1.0f64 }
    if t == 0.0f64 && (x < 0.0f64 || is_neg_zero(x)) { ret -0.0f64 }
    ret t
}

// ToIntegerOrInfinity.
fn to_integer(x: f64) -> f64 {
    if is_nan(x) { ret 0.0f64 }
    let t = trunc(x)
    if t == 0.0f64 { ret 0.0f64 }
    ret t
}

// ToInt32 / ToUint32.
fn to_uint32_bits(x: f64) -> u32 {
    if !is_finite(x) { ret 0u32 }
    let t = trunc(x)
    var m = t - floor(t / 4294967296.0f64) * 4294967296.0f64
    if m < 0.0f64 { m = m + 4294967296.0f64 }
    ret u32(i64(m))
}

fn to_int32_value(x: f64) -> i32 {
    let u = to_uint32_bits(x)
    if u >= 2147483648u32 { ret i32(i64(u) - 4294967296i64) }
    ret i32(u)
}

// --- number to string (Number::toString(10))

fn push_digits(b: *str.Builder, s: str) {
    let e = str.push(b, s)
}

fn number_to_string(a: *mem.Arena, x: f64) -> str {
    if is_nan(x) { ret "NaN" }
    if x == 0.0f64 { ret "0" }
    if is_infinite(x) {
        if x < 0.0f64 { ret "-Infinity" }
        ret "Infinity"
    }
    let (b0, be) = str.builder(a, 48usize)
    if be != ok { ret "" }
    var raw = b0
    let pe = str.push_f64(&raw, x)
    let text = str.done(&raw)
    // Extract sign, the digit string and the decimal exponent n (value = 0.DIGITS x 10^n).
    var neg = false
    var at = 0usize
    if text.len > 0usize && text[0usize] == 45u8 {
        neg = true
        at = 1usize
    }
    let (db, dbe) = str.builder(a, text.len + 8usize)
    if dbe != ok { ret "" }
    var digits = db
    var point = -1i64
    var exp10 = 0i64
    var count = 0i64
    var i = at
    var seen_exp = false
    while i < text.len {
        let c = text[i]
        if seen_exp {
            // exponent digits
            i += 1usize
        } else if c >= 48u8 && c <= 57u8 {
            let de = str.push_byte(&digits, c)
            count += 1i64
            i += 1usize
        } else if c == 46u8 {
            point = count
            i += 1usize
        } else if c == 101u8 || c == 69u8 {
            seen_exp = true
            i += 1usize
            var eneg = false
            if i < text.len && (text[i] == 43u8 || text[i] == 45u8) {
                eneg = text[i] == 45u8
                i += 1usize
            }
            var ev = 0i64
            while i < text.len && text[i] >= 48u8 && text[i] <= 57u8 {
                ev = ev * 10i64 + i64(text[i] - 48u8)
                i += 1usize
            }
            if eneg { ev = -ev }
            exp10 = ev
        } else {
            i += 1usize
        }
    }
    var ds = str.done(&digits)
    if point < 0i64 { point = count }
    var n = point + exp10
    // Strip leading zeros (each lowers n) and trailing zeros.
    var lead = 0usize
    while lead + 1usize < ds.len && ds[lead] == 48u8 {
        lead += 1usize
        n -= 1i64
    }
    var tail = ds.len
    while tail > lead + 1usize && ds[tail - 1usize] == 48u8 { tail -= 1usize }
    ds = ds[lead..tail]
    let k = i64(ds.len)
    let (ob, obe) = str.builder(a, 40usize)
    if obe != ok { ret "" }
    var out = ob
    if neg { let pe2 = str.push_byte(&out, 45u8) }
    if k <= n && n <= 21i64 {
        push_digits(&out, ds)
        var z = n - k
        while z > 0i64 {
            let pz = str.push_byte(&out, 48u8)
            z -= 1i64
        }
    } else if 0i64 < n && n <= 21i64 {
        push_digits(&out, ds[0usize..usize(n)])
        let pd = str.push_byte(&out, 46u8)
        push_digits(&out, ds[usize(n)..])
    } else if -6i64 < n && n <= 0i64 {
        push_digits(&out, "0.")
        var z2 = -n
        while z2 > 0i64 {
            let pz2 = str.push_byte(&out, 48u8)
            z2 -= 1i64
        }
        push_digits(&out, ds)
    } else {
        let e = n - 1i64
        let pf = str.push_byte(&out, ds[0usize])
        if k > 1i64 {
            let pd2 = str.push_byte(&out, 46u8)
            push_digits(&out, ds[1usize..])
        }
        let pe3 = str.push_byte(&out, 101u8)
        if e >= 0i64 { let ps = str.push_byte(&out, 43u8) } else { let pm = str.push_byte(&out, 45u8) }
        var ev2 = e
        if ev2 < 0i64 { ev2 = -ev2 }
        let pi = str.push_i64(&out, ev2)
    }
    ret str.done(&out)
}

// StringToNumber.
fn is_js_space(c: u8) -> bool { ret c == 32u8 || (c >= 9u8 && c <= 13u8) }

// The whitespace byte length at the start of `s` (ASCII, NBSP, BOM, line/paragraph separators, other Zs), or 0.
fn space_len(s: str, at: usize) -> usize {
    if at >= s.len { ret 0usize }
    let c = s[at]
    if is_js_space(c) { ret 1usize }
    if c == 194u8 && at + 1usize < s.len && s[at + 1usize] == 160u8 { ret 2usize }
    if c == 239u8 && at + 2usize < s.len && s[at + 1usize] == 187u8 && s[at + 2usize] == 191u8 { ret 3usize }
    if c == 225u8 && at + 2usize < s.len && s[at + 1usize] == 154u8 && s[at + 2usize] == 128u8 { ret 3usize }
    if c == 226u8 && at + 2usize < s.len && s[at + 1usize] == 128u8 && ((s[at + 2usize] >= 128u8 && s[at + 2usize] <= 138u8) || s[at + 2usize] == 168u8 || s[at + 2usize] == 169u8 || s[at + 2usize] == 175u8) { ret 3usize }
    if c == 226u8 && at + 2usize < s.len && s[at + 1usize] == 129u8 && s[at + 2usize] == 159u8 { ret 3usize }
    if c == 227u8 && at + 2usize < s.len && s[at + 1usize] == 128u8 && s[at + 2usize] == 128u8 { ret 3usize }
    ret 0usize
}

fn trim_js(s: str) -> str {
    var start = 0usize
    while start < s.len {
        let n = space_len(s, start)
        if n == 0usize { break }
        start += n
    }
    var end = s.len
    while end > start {
        // Step back over one whitespace unit.
        var found = false
        var w = 1usize
        while w <= 3usize && w <= end - start {
            if space_len(s, end - w) == w {
                end -= w
                found = true
                break
            }
            w += 1usize
        }
        if !found { break }
    }
    ret s[start..end]
}

fn digit_value(c: u8) -> i32 {
    if c >= 48u8 && c <= 57u8 { ret i32(c) - 48i32 }
    if c >= 97u8 && c <= 122u8 { ret i32(c) - 87i32 }
    if c >= 65u8 && c <= 90u8 { ret i32(c) - 55i32 }
    ret -1i32
}

fn string_to_number(a: *mem.Arena, input: str) -> f64 {
    let s = trim_js(input)
    if s.len == 0usize { ret 0.0f64 }
    if s.len > 2usize && s[0usize] == 48u8 && (s[1usize] == 120u8 || s[1usize] == 88u8 || s[1usize] == 111u8 || s[1usize] == 79u8 || s[1usize] == 98u8 || s[1usize] == 66u8) {
        var radix = 16i32
        if s[1usize] == 111u8 || s[1usize] == 79u8 { radix = 8i32 }
        if s[1usize] == 98u8 || s[1usize] == 66u8 { radix = 2i32 }
        var v = 0.0f64
        var i = 2usize
        while i < s.len {
            let d = digit_value(s[i])
            if d < 0i32 || d >= radix { ret nan() }
            v = v * f64(radix) + f64(d)
            i += 1usize
        }
        ret v
    }
    var at = 0usize
    var neg = false
    if s[0usize] == 43u8 || s[0usize] == 45u8 {
        neg = s[0usize] == 45u8
        at = 1usize
    }
    let rest = s[at..]
    if str.eq(rest, "Infinity") {
        if neg { ret -infinity() }
        ret infinity()
    }
    // Decimal literal: digits [. digits] [e[+-]digits], at least one digit in the mantissa.
    var i2 = 0usize
    var mant = 0usize
    while i2 < rest.len && rest[i2] >= 48u8 && rest[i2] <= 57u8 {
        i2 += 1usize
        mant += 1usize
    }
    if i2 < rest.len && rest[i2] == 46u8 {
        i2 += 1usize
        while i2 < rest.len && rest[i2] >= 48u8 && rest[i2] <= 57u8 {
            i2 += 1usize
            mant += 1usize
        }
    }
    if mant == 0usize { ret nan() }
    if i2 < rest.len && (rest[i2] == 101u8 || rest[i2] == 69u8) {
        i2 += 1usize
        if i2 < rest.len && (rest[i2] == 43u8 || rest[i2] == 45u8) { i2 += 1usize }
        var ed = 0usize
        while i2 < rest.len && rest[i2] >= 48u8 && rest[i2] <= 57u8 {
            i2 += 1usize
            ed += 1usize
        }
        if ed == 0usize { ret nan() }
    }
    if i2 != rest.len { ret nan() }
    var text = rest
    if text[0usize] == 46u8 {
        let (fixed, fe) = str.concat(a, "0", text)
        if fe == ok { text = fixed }
    }
    let (dot_e, has_dot_e) = str.find(text, ".e")
    if has_dot_e {
        let (left, le) = str.concat(a, text[0usize..dot_e], text[dot_e + 1usize..])
        if le == ok { text = left }
    }
    let (dot_E, has_dot_E) = str.find(text, ".E")
    if has_dot_E {
        let (left2, le2) = str.concat(a, text[0usize..dot_E], text[dot_E + 1usize..])
        if le2 == ok { text = left2 }
    }
    if text.len > 0usize && text[text.len - 1usize] == 46u8 { text = text[0usize..text.len - 1usize] }
    // `parse_f64` spells the exponent marker with a lowercase `e` only.
    let (upper_e, has_upper_e) = str.find(text, "E")
    if has_upper_e {
        let (lb, lbe) = str.builder(a, text.len + 1usize)
        if lbe == ok {
            var lo = lb
            var li = 0usize
            while li < text.len {
                if text[li] == 69u8 { let pl = str.push_byte(&lo, 101u8) } else { let pl2 = str.push_byte(&lo, text[li]) }
                li += 1usize
            }
            text = str.done(&lo)
        }
    }
    var (v2, pe) = str.parse_f64(text)
    if pe != ok {
        let (epos, has_e) = str.find(text, "e")
        let (epos2, has_E) = str.find(text, "E")
        if !has_e && !has_E {
            v2 = infinity()
        } else {
            var at_e = epos
            if !has_e { at_e = epos2 }
            if at_e + 1usize < text.len && text[at_e + 1usize] == 45u8 { v2 = 0.0f64 } else { v2 = infinity() }
        }
    }
    if neg { ret -v2 }
    ret v2
}

// --- strings: UTF-16 view of a UTF-8 string

fn is_ascii(s: str) -> bool {
    var i = 0usize
    while i < s.len {
        if s[i] >= 128u8 { ret false }
        i += 1usize
    }
    ret true
}

// The code point at byte `at` and its byte length.
fn decode_at(s: str, at: usize) -> (u32, usize) {
    let c = s[at]
    if c < 128u8 { ret (u32(c), 1usize) }
    if c >= 240u8 && at + 3usize < s.len { ret (((u32(c) & 7u32) << 18u32) | ((u32(s[at + 1usize]) & 63u32) << 12u32) | ((u32(s[at + 2usize]) & 63u32) << 6u32) | (u32(s[at + 3usize]) & 63u32), 4usize) }
    if c >= 224u8 && at + 2usize < s.len { ret (((u32(c) & 15u32) << 12u32) | ((u32(s[at + 1usize]) & 63u32) << 6u32) | (u32(s[at + 2usize]) & 63u32), 3usize) }
    if c >= 192u8 && at + 1usize < s.len { ret (((u32(c) & 31u32) << 6u32) | (u32(s[at + 1usize]) & 63u32), 2usize) }
    ret (65533u32, 1usize)
}

// Length in UTF-16 code units.
fn units(s: str) -> usize {
    var n = 0usize
    var i = 0usize
    while i < s.len {
        if s[i] < 128u8 {
            n += 1usize
            i += 1usize
        } else {
            let (cp, l) = decode_at(s, i)
            if cp >= 65536u32 { n += 2usize } else { n += 1usize }
            i += l
        }
    }
    ret n
}

// The UTF-16 code unit at unit index `idx` (ok false past the end).
fn unit_at(s: str, idx: usize) -> (u32, bool) {
    var n = 0usize
    var i = 0usize
    while i < s.len {
        if s[i] < 128u8 {
            if n == idx { ret (u32(s[i]), true) }
            n += 1usize
            i += 1usize
        } else {
            let (cp, l) = decode_at(s, i)
            if cp >= 65536u32 {
                let v = cp - 65536u32
                if n == idx { ret (55296u32 + (v >> 10u32), true) }
                if n + 1usize == idx { ret (56320u32 + (v & 1023u32), true) }
                n += 2usize
            } else {
                if n == idx { ret (cp, true) }
                n += 1usize
            }
            i += l
        }
    }
    ret (0u32, false)
}

// The byte offset of unit index `idx` (s.len at the end; a unit inside a surrogate pair maps to the pair's start).
fn byte_of_unit(s: str, idx: usize) -> usize {
    var n = 0usize
    var i = 0usize
    while i < s.len {
        if n >= idx { ret i }
        if s[i] < 128u8 {
            n += 1usize
            i += 1usize
        } else {
            let (cp, l) = decode_at(s, i)
            if cp >= 65536u32 { n += 2usize } else { n += 1usize }
            i += l
        }
    }
    ret s.len
}

fn put_cp(b: *str.Builder, c: u32) {
    var e: err = ok
    if c < 128u32 {
        e = str.push_byte(b, u8(c))
    } else if c < 2048u32 {
        e = str.push_byte(b, u8(192u32 | (c >> 6u32)))
        e = str.push_byte(b, u8(128u32 | (c & 63u32)))
    } else if c < 65536u32 {
        e = str.push_byte(b, u8(224u32 | (c >> 12u32)))
        e = str.push_byte(b, u8(128u32 | ((c >> 6u32) & 63u32)))
        e = str.push_byte(b, u8(128u32 | (c & 63u32)))
    } else {
        e = str.push_byte(b, u8(240u32 | (c >> 18u32)))
        e = str.push_byte(b, u8(128u32 | ((c >> 12u32) & 63u32)))
        e = str.push_byte(b, u8(128u32 | ((c >> 6u32) & 63u32)))
        e = str.push_byte(b, u8(128u32 | (c & 63u32)))
    }
}

// The substring covering UTF-16 units [from, to).
fn substring_units(a: *mem.Arena, s: str, from: usize, to: usize) -> str {
    if from >= to { ret "" }
    if is_ascii(s) {
        if to > s.len { ret s[from..] }
        ret s[from..to]
    }
    let (b, be) = str.builder(a, s.len + 4usize)
    if be != ok { ret "" }
    var out = b
    var n = 0usize
    var i = 0usize
    while i < s.len && n < to {
        let (cp, l) = decode_at(s, i)
        if cp >= 65536u32 {
            let v = cp - 65536u32
            let hi_in = n >= from && n < to
            let lo_in = n + 1usize >= from && n + 1usize < to
            if hi_in && lo_in {
                put_cp(&out, cp)
            } else if hi_in {
                put_cp(&out, 55296u32 + (v >> 10u32))
            } else if lo_in {
                put_cp(&out, 56320u32 + (v & 1023u32))
            }
            n += 2usize
        } else {
            if n >= from && n < to { put_cp(&out, cp) }
            n += 1usize
        }
        i += l
    }
    ret str.done(&out)
}

// --- keys

// The canonical array index spelled by `s` (-1 when it is not one).
fn array_index_of(s: str) -> i64 {
    if s.len == 0usize || s.len > 10usize { ret -1i64 }
    if s[0usize] == 48u8 {
        if s.len == 1usize { ret 0i64 }
        ret -1i64
    }
    var v = 0i64
    var i = 0usize
    while i < s.len {
        if s[i] < 48u8 || s[i] > 57u8 { ret -1i64 }
        v = v * 10i64 + i64(s[i] - 48u8)
        i += 1usize
    }
    if v >= 4294967295i64 { ret -1i64 }
    ret v
}

fn key_of(s: str) -> Key { ret Key { name: s, sym: null_sym(), idx: array_index_of(s) } }

fn key_of_symbol(s: *Sym) -> Key { ret Key { name: "", sym: s, idx: -1i64 } }

fn is_symbol_key(k: Key) -> bool {
    let z = null_sym()
    ret k.sym != z
}

fn keys_equal(x: Key, y: Key) -> bool {
    let z = null_sym()
    if x.sym != z || y.sym != z { ret x.sym == y.sym }
    ret str.eq(x.name, y.name)
}

// Strict equality of two values.
fn strict_equals(x: Value, y: Value) -> bool {
    switch x {
    case .Undefined:
        ret is_undefined(y)
    case .Null:
        ret is_null(y)
    case .Bool as bx:
        switch y {
        case .Bool as by:
            ret bx == by
        default:
            ret false
        }
    case .Num as nx:
        switch y {
        case .Num as ny:
            ret nx == ny
        default:
            ret false
        }
    case .Str as sx:
        switch y {
        case .Str as sy:
            ret str.eq(sx, sy)
        default:
            ret false
        }
    case .Sym as ysx:
        switch y {
        case .Sym as ysy:
            ret ysx == ysy
        default:
            ret false
        }
    case .Obj as ox:
        switch y {
        case .Obj as oy:
            ret ox == oy
        default:
            ret false
        }
    case .Big as gx:
        switch y {
        case .Big as gy:
            ret bigint.eq(gx, gy)
        default:
            ret false
        }
    }
    ret false
}

// SameValueZero (`includes`, Map keys) and SameValue (`Object.is`).
fn same_value_zero(x: Value, y: Value) -> bool {
    switch x {
    case .Num as nx:
        switch y {
        case .Num as ny:
            if is_nan(nx) && is_nan(ny) { ret true }
            ret nx == ny
        default:
            ret false
        }
    default:
        ret strict_equals(x, y)
    }
}

fn same_value(x: Value, y: Value) -> bool {
    switch x {
    case .Num as nx:
        switch y {
        case .Num as ny:
            if is_nan(nx) && is_nan(ny) { ret true }
            if nx == 0.0f64 && ny == 0.0f64 { ret is_neg_zero(nx) == is_neg_zero(ny) }
            ret nx == ny
        default:
            ret false
        }
    default:
        ret strict_equals(x, y)
    }
}

fn is_dda(o: *Obj) -> bool { ret o.has_native && o.ctor_kind == K_DDA }

fn to_boolean(v: Value) -> bool {
    switch v {
    case .Undefined:
        ret false
    case .Null:
        ret false
    case .Bool as b:
        ret b
    case .Num as n:
        ret !(n == 0.0f64 || is_nan(n))
    case .Str as s:
        ret s.len > 0usize
    case .Sym as sy:
        ret true
    case .Obj as o:
        ret !is_dda(o)
    case .Big as bg:
        ret !bigint.is_zero(bg)
    }
    ret false
}

fn type_of(v: Value) -> str {
    switch v {
    case .Undefined:
        ret "undefined"
    case .Null:
        ret "object"
    case .Bool as b:
        ret "boolean"
    case .Num as n:
        ret "number"
    case .Str as s:
        ret "string"
    case .Sym as sy:
        ret "symbol"
    case .Obj as o:
        if is_dda(o) { ret "undefined" }
        if is_callable(v) { ret "function" }
        ret "object"
    case .Big as bt:
        ret "bigint"
    }
    ret "undefined"
}

// --- errors

// Throws `v`: records it in the interpreter and answers the `Throw` error.
fn throw_value(it: *Interp, v: Value) -> err {
    it.thrown = v
    ret Throw
}

fn new_obj(it: *Interp, class: u8, proto: *Obj) -> *Obj {
    let (cell, ce) = mem.alloc[Obj](it.a, 1usize)
    if ce != ok {
        var none: *Obj = zero
        ret none
    }
    var blank: Obj = zero
    cell[0usize] = blank
    let o = &cell[0usize]
    o.class = class
    o.proto = proto
    it.next_object += 1u64
    o.id = it.next_object
    let z = null_obj()
    o.has_proto = proto != z
    o.extensible = true
    let (props, pe) = list.init[Prop](it.a, 0usize)
    o.props = props
    let (elems, ee) = list.init[Value](it.a, 0usize)
    o.elems = elems
    o.prim = undefv()
    o.this_val = undefv()
    o.bound_this = undefv()
    o.home = z
    o.bound_target = z
    o.fields = z
    o.aux = z
    o.realm = it
    o.pmeths = z
    ret o
}

// Room for `n` properties / elements up front: growing a list by doubling leaves each outgrown buffer in the arena.
fn reserve_props(it: *Interp, o: *Obj, n: usize) {
    let (v, ve) = list.init[Prop](it.a, n)
    if ve == ok { o.props = v }
}

fn reserve_elems(it: *Interp, o: *Obj, n: usize) {
    let (v, ve) = list.init[Value](it.a, n)
    if ve == ok { o.elems = v }
}

fn new_plain(it: *Interp) -> *Obj { ret new_obj(it, C_OBJECT, it.protos.object) }

fn make_error(it: *Interp, proto: *Obj, message: str) -> Value {
    let o = new_obj(it, C_ERROR, proto)
    let z = null_obj()
    if o == z { ret undefv() }
    let key = key_of("message")
    let e = define_data(it, o, key, str_value(message), P_HIDDEN)
    ret obj_value(o)
}

fn throw_type(it: *Interp, message: str) -> err { ret throw_value(it, make_error(it, it.protos.type_error, message)) }
fn throw_range(it: *Interp, message: str) -> err { ret throw_value(it, make_error(it, it.protos.range_error, message)) }
fn throw_reference(it: *Interp, message: str) -> err { ret throw_value(it, make_error(it, it.protos.reference_error, message)) }
fn throw_syntax(it: *Interp, message: str) -> err { ret throw_value(it, make_error(it, it.protos.syntax_error, message)) }
fn throw_plain(it: *Interp, message: str) -> err { ret throw_value(it, make_error(it, it.protos.error_proto, message)) }

fn new_symbol(it: *Interp, description: str, has: bool) -> *Sym {
    let (cell, ce) = mem.alloc[Sym](it.a, 1usize)
    if ce != ok { ret null_sym() }
    var blank: Sym = zero
    cell[0usize] = blank
    let s = &cell[0usize]
    s.description = description
    s.has_description = has
    it.next_symbol += 1u32
    s.id = it.next_symbol
    ret s
}

fn hole_value(it: *Interp) -> Value { ret Value { Sym: it.hole } }

fn is_hole(it: *Interp, v: Value) -> bool {
    switch v {
    case .Sym as s:
        ret s == it.hole
    default:
        ret false
    }
}

// --- own properties

fn index_of_prop(o: *const Obj, key: Key) -> (usize, bool) {
    var i = 0usize
    if o.indexed && !is_symbol_key(key) {
        let (at, found) = map.get[str, usize](&o.index, key.name)
        if found { ret (at, true) }
        // Symbol-keyed and string-keyed properties share the list; the index only holds string keys.
        ret (0usize, false)
    }
    while i < o.props.len {
        if keys_equal(o.props.items[i].key, key) { ret (i, true) }
        i += 1usize
    }
    ret (0usize, false)
}

fn rebuild_index(it: *Interp, o: *Obj) {
    let (m, me) = map.init[str, usize](it.a, o.props.len * 2usize + 8usize)
    if me != ok { ret }
    o.index = m
    var i = 0usize
    while i < o.props.len {
        if !is_symbol_key(o.props.items[i].key) {
            let (r, pe) = map.put[str, usize](&o.index, o.props.items[i].key.name, i)
        }
        i += 1usize
    }
    o.indexed = true
}

fn append_prop(it: *Interp, o: *Obj, p: Prop) -> err {
    // An index property on Object.prototype / Array.prototype switches the push fast paths off (they would skip its setter).
    if p.key.idx >= 0i64 && (o == it.protos.object || o == it.protos.array) { it.proto_indexed = true }
    try list.push[Prop](&o.props, p)
    if o.indexed {
        if !is_symbol_key(p.key) {
            let (r, pe) = map.put[str, usize](&o.index, p.key.name, o.props.len - 1usize)
        }
    } else if o.props.len > 32usize {
        rebuild_index(it, o)
    }
    ret ok
}

fn remove_prop_at(it: *Interp, o: *Obj, at: usize) {
    var i = at
    while i + 1usize < o.props.len {
        o.props.items[i] = o.props.items[i + 1usize]
        i += 1usize
    }
    o.props.len -= 1usize
    if o.indexed { rebuild_index(it, o) }
}

// Defines (or overwrites) an own data property directly, with no checks.
fn define_data(it: *Interp, o: *Obj, key: Key, val: Value, flags: u8) -> err {
    let (at, found) = index_of_prop(o, key)
    let z = null_obj()
    if found {
        o.props.items[at].value = val
        o.props.items[at].flags = flags
        o.props.items[at].getter = z
        o.props.items[at].setter = z
        ret ok
    }
    let p = Prop { key: key, value: val, getter: z, setter: z, flags: flags }
    ret append_prop(it, o, p)
}

fn define_accessor_raw(it: *Interp, o: *Obj, key: Key, getter: *Obj, setter: *Obj, flags: u8) -> err {
    let (at, found) = index_of_prop(o, key)
    if found {
        o.props.items[at].value = undefv()
        o.props.items[at].getter = getter
        o.props.items[at].setter = setter
        o.props.items[at].flags = flags | P_ACCESSOR
        ret ok
    }
    let p = Prop { key: key, value: undefv(), getter: getter, setter: setter, flags: flags | P_ACCESSOR }
    ret append_prop(it, o, p)
}

fn set_named(it: *Interp, o: *Obj, name: str, val: Value) -> err { ret define_data(it, o, key_of(name), val, P_DEFAULT) }
fn set_hidden(it: *Interp, o: *Obj, name: str, val: Value) -> err { ret define_data(it, o, key_of(name), val, P_HIDDEN) }

// --- arrays

fn new_array(it: *Interp) -> *Obj {
    let o = new_obj(it, C_ARRAY, it.protos.array)
    ret o
}

fn array_length(o: *const Obj) -> f64 {
    if o.num < f64(o.elems.len) { ret f64(o.elems.len) }
    ret o.num
}

fn array_push(it: *Interp, o: *Obj, v: Value) -> err {
    try list.push[Value](&o.elems, v)
    if o.num < f64(o.elems.len) { o.num = f64(o.elems.len) }
    ret ok
}

fn array_from(it: *Interp, items: []const Value) -> *Obj {
    let o = new_array(it)
    var i = 0usize
    while i < items.len {
        let pe = array_push(it, o, items[i])
        i += 1usize
    }
    ret o
}

// Sets the array length, dropping elements at or past it. Shrinking stops above the highest element that cannot be deleted;
// answers false when it did.
fn array_set_length(it: *Interp, o: *Obj, len_in: f64) -> bool {
    var len = len_in
    var blocked = false
    var pi = 0usize
    while pi < o.props.len {
        let pk = o.props.items[pi].key
        if pk.idx >= 0i64 && f64(pk.idx) >= len && (o.props.items[pi].flags & P_CONFIGURABLE) == 0u8 && f64(pk.idx) + 1.0f64 > len {
            len = f64(pk.idx) + 1.0f64
            blocked = true
        }
        pi += 1usize
    }
    if len < f64(o.elems.len) { o.elems.len = usize(len) }
    // Generic index properties at or past the new length go too.
    var i = 0usize
    while i < o.props.len {
        let k = o.props.items[i].key
        if k.idx >= 0i64 && f64(k.idx) >= len {
            remove_prop_at(it, o, i)
        } else {
            i += 1usize
        }
    }
    o.num = len
    ret !blocked
}

// Touching a string-keyed export of a deferred namespace evaluates the module first (`then` is exempt).
fn ns_touch(it: *Interp, o: *Obj, name: str) -> err {
    let nd = mem.cast[*NsData](o.data)
    if !nd.deferred || str.eq(name, "then") { ret ok }
    var none: *const ast.Program = zero
    let (v, e) = it.module_hook(it, 3u8, obj_value(o), none)
    ret e
}

// The own property `key` of `o`, with exotic objects (arrays, strings, arguments) synthesised.
fn get_own(it: *Interp, o: *Obj, key: Key) -> (Prop, bool) {
    let z = null_obj()
    if o.class == C_NAMESPACE {
        if is_symbol_key(key) {
            if key.sym == it.sym_to_string_tag {
                var tag_name = "Module"
                if mem.cast[*NsData](o.data).deferred { tag_name = "Deferred Module" }
                ret (Prop { key: key, value: str_value(tag_name), getter: z, setter: z, flags: 0u8 }, true)
            }
            ret (zero, false)
        }
        let te = ns_touch(it, o, key.name)
        if te != ok {
            it.px_err = te
            ret (zero, false)
        }
        let (ev, found, ee) = ns_read(it, o, key.name)
        if ee != ok {
            it.px_err = ee
            ret (zero, false)
        }
        if !found { ret (zero, false) }
        ret (Prop { key: key, value: ev, getter: z, setter: z, flags: P_WRITABLE | P_ENUMERABLE }, true)
    }
    if o.class == C_PROXY {
        let (gv, ge) = px_call(it, PX_GETOWN, o, key, undefv(), undefv())
        if ge != ok {
            it.px_err = ge
            ret (zero, false)
        }
        if !is_object(gv) { ret (zero, false) }
        let (gd, gde) = to_descriptor(it, gv)
        if gde != ok {
            it.px_err = gde
            ret (zero, false)
        }
        ret (desc_to_prop(key, gd), true)
    }
    if o.class == C_ARRAY || o.class == C_ARGUMENTS {
        if key.idx >= 0i64 && key.idx < i64(o.elems.len) {
            let ev = o.elems.items[usize(key.idx)]
            if !is_hole(it, ev) {
                ret (Prop { key: key, value: ev, getter: z, setter: z, flags: P_DEFAULT }, true)
            }
            // A hole in the dense part: the index may still live among the generic properties (after materialisation).
            if !o.indexed && o.props.len == 0usize { ret (zero, false) }
        }
        if o.class == C_ARRAY && !is_symbol_key(key) && str.eq(key.name, "length") {
            var lf = P_WRITABLE
            if o.text.len == 1usize { lf = 0u8 }
            ret (Prop { key: key, value: num_value(array_length(o)), getter: z, setter: z, flags: lf }, true)
        }
    }
    if o.class == C_TYPEDARRAY && !is_symbol_key(key) {
        let (is_num, nv) = numeric_index(it, key.name)
        if is_num {
            if ta_valid_index(o, nv) { ret (Prop { key: key, value: ta_get_index(it, o, usize(nv)), getter: z, setter: z, flags: P_DEFAULT }, true) }
            ret (zero, false)
        }
    }
    if o.class == C_STRING && !is_symbol_key(key) {
        let s = prim_string(o)
        if key.idx >= 0i64 {
            let (u, has) = unit_at(s, usize(key.idx))
            if has {
                let sub = substring_units(it.a, s, usize(key.idx), usize(key.idx) + 1usize)
                ret (Prop { key: key, value: str_value(sub), getter: z, setter: z, flags: P_ENUMERABLE }, true)
            }
        }
        if str.eq(key.name, "length") {
            ret (Prop { key: key, value: num_value(f64(units(s))), getter: z, setter: z, flags: 0u8 }, true)
        }
    }
    let (at, found) = index_of_prop(o, key)
    if found { ret (o.props.items[at], true) }
    ret (zero, false)
}

fn prim_string(o: *const Obj) -> str {
    switch o.prim {
    case .Str as s:
        ret s
    default:
        ret ""
    }
}

// --- property access with prototype chain, accessors and primitives

fn proto_of(o: *const Obj) -> (*Obj, bool) {
    if o.has_proto { ret (o.proto, true) }
    ret (null_obj(), false)
}

// [[Get]]: walks the prototype chain; accessors run with `receiver` as `this`.
fn get_prop(it: *Interp, o: *Obj, key: Key, receiver: Value) -> (Value, err) {
    if is_symbol_key(key) && key.sym.private {
        let (pv, pe) = private_get(it, o, key, receiver)
        ret (pv, pe)
    }
    it.steps += 1u64
    if it.step_limit != 0u64 && it.steps > it.step_limit { ret (undefv(), throw_range(it, "execution step limit exceeded")) }
    var cur = o
    var guard = 0u32
    while guard < 100000u32 {
        guard += 1u32
        if cur.class == C_PROXY {
            let (pr, pe) = px_call(it, PX_GET, cur, key, receiver, undefv())
            ret (pr, pe)
        }
        let (p, found) = get_own(it, cur, key)
        if cur.class == C_NAMESPACE && it.px_err != ok { ret (undefv(), take_px_err(it)) }
        if found {
            if (p.flags & P_ACCESSOR) != 0u8 {
                let z = null_obj()
                if p.getter == z { ret (undefv(), ok) }
                let (r, re) = call_function(it, obj_value(p.getter), receiver, zero_args())
                ret (r, re)
            }
            ret (p.value, ok)
        }
        if cur.class == C_TYPEDARRAY && !is_symbol_key(key) {
            let (is_num, nv) = numeric_index(it, key.name)
            if is_num { ret (undefv(), ok) }
        }
        if !cur.has_proto { ret (undefv(), ok) }
        cur = cur.proto
    }
    ret (undefv(), ok)
}

// --- private elements: own properties keyed by a private symbol, never reached through the prototype chain or a proxy trap

fn private_get(it: *Interp, o: *Obj, key: Key, receiver: Value) -> (Value, err) {
    let (at, found) = index_of_prop(o, key)
    if !found { ret (undefv(), throw_type(it, str_concat3(it, "Cannot read private member #", key.sym.description, " from an object whose class did not declare it"))) }
    let p = o.props.items[at]
    if (p.flags & P_ACCESSOR) != 0u8 {
        if p.getter == null_obj() { ret (undefv(), throw_type(it, str_concat3(it, "'#", key.sym.description, "' was defined without a getter"))) }
        let (r, re) = call_function(it, obj_value(p.getter), receiver, zero_args())
        ret (r, re)
    }
    ret (p.value, ok)
}

fn private_set(it: *Interp, o: *Obj, key: Key, val: Value, receiver: Value) -> (bool, err) {
    let (at, found) = index_of_prop(o, key)
    if !found { ret (false, throw_type(it, str_concat3(it, "Cannot write private member #", key.sym.description, " to an object whose class did not declare it"))) }
    let p = o.props.items[at]
    if (p.flags & P_ACCESSOR) != 0u8 {
        if p.setter == null_obj() { ret (false, throw_type(it, str_concat3(it, "'#", key.sym.description, "' was defined without a setter"))) }
        let (r, re) = call_function(it, obj_value(p.setter), receiver, one_arg(it, val))
        if re != ok { ret (false, re) }
        ret (true, ok)
    }
    if (p.flags & P_WRITABLE) == 0u8 { ret (false, throw_type(it, str_concat3(it, "Private method '#", key.sym.description, "' is not writable"))) }
    o.props.items[at].value = val
    ret (true, ok)
}

// Adds a private field (kind 0), method (1), getter (2) or setter (3) to `o`; a second definition of the same name is a TypeError.
fn private_install(it: *Interp, o: *Obj, key: Key, kind: u8, val: Value) -> err {
    let (at, found) = index_of_prop(o, key)
    let z = null_obj()
    if !found && !o.extensible && o.class != C_PROXY { ret throw_type(it, "Cannot add a private member to a non-extensible object") }
    if kind == 2u8 || kind == 3u8 {
        if found {
            if (o.props.items[at].flags & P_ACCESSOR) == 0u8 { ret throw_type(it, "Cannot initialize private methods of class twice on the same object") }
            if kind == 2u8 {
                if o.props.items[at].getter != z { ret throw_type(it, "Cannot initialize private methods of class twice on the same object") }
                o.props.items[at].getter = as_object(val)
            } else {
                if o.props.items[at].setter != z { ret throw_type(it, "Cannot initialize private methods of class twice on the same object") }
                o.props.items[at].setter = as_object(val)
            }
            ret ok
        }
        var g = z
        var s = z
        if kind == 2u8 { g = as_object(val) } else { s = as_object(val) }
        ret append_prop(it, o, Prop { key: key, value: undefv(), getter: g, setter: s, flags: P_ACCESSOR })
    }
    if found { ret throw_type(it, "Cannot initialize private field twice on the same object") }
    var flags = P_WRITABLE
    if kind == 1u8 { flags = 0u8 }
    ret append_prop(it, o, Prop { key: key, value: val, getter: z, setter: z, flags: flags })
}

fn three_values(it: *Interp, a: Value, b: Value, c: Value) -> []const Value {
    let (cell, ce) = mem.alloc[Value](it.a, 3usize)
    if ce != ok { ret zero_args() }
    cell[0usize] = a
    cell[1usize] = b
    cell[2usize] = c
    ret cell[0usize..3usize]
}

fn zero_args() -> []const Value {
    var none: []const Value = zero
    ret none
}

fn get_named(it: *Interp, o: *Obj, name: str) -> (Value, err) {
    let (v, e) = get_prop(it, o, key_of(name), obj_value(o))
    ret (v, e)
}

// The object a primitive's property lookups start from.
fn proto_for_primitive(it: *Interp, v: Value) -> (*Obj, bool) {
    switch v {
    case .Bool as b:
        ret (it.protos.boolean, true)
    case .Num as n:
        ret (it.protos.number, true)
    case .Str as s:
        ret (it.protos.string, true)
    case .Sym as sy:
        ret (it.protos.symbol, true)
    case .Big as bp:
        ret (it.protos.bigint, true)
    default:
        ret (null_obj(), false)
    }
}

fn describe_key(it: *Interp, key: Key) -> str {
    if is_symbol_key(key) { ret "symbol" }
    ret key.name
}

// `base[key]` for any base value.
fn get_value(it: *Interp, base: Value, key: Key) -> (Value, err) {
    switch base {
    case .Obj as o:
        let (v, e) = get_prop(it, o, key, base)
        ret (v, e)
    case .Str as s:
        if !is_symbol_key(key) {
            if key.idx >= 0i64 {
                let (u, has) = unit_at(s, usize(key.idx))
                if has { ret (str_value(substring_units(it.a, s, usize(key.idx), usize(key.idx) + 1usize)), ok) }
            } else if str.eq(key.name, "length") {
                ret (num_value(f64(units(s))), ok)
            }
        }
        let (v2, e2) = get_prop(it, it.protos.string, key, base)
        ret (v2, e2)
    case .Undefined:
        ret (undefv(), throw_type(it, str_concat3(it, "Cannot read properties of undefined (reading '", describe_key(it, key), "')")))
    case .Null:
        ret (undefv(), throw_type(it, str_concat3(it, "Cannot read properties of null (reading '", describe_key(it, key), "')")))
    default:
        let (proto, has) = proto_for_primitive(it, base)
        if !has { ret (undefv(), ok) }
        let (v3, e3) = get_prop(it, proto, key, base)
        ret (v3, e3)
    }
    ret (undefv(), ok)
}

fn str_concat3(it: *Interp, x: str, y: str, z: str) -> str {
    ret str_concat(it, str_concat(it, x, y), z)
}

// WTF-8: a trailing high surrogate followed by a leading low surrogate must fuse into one 4-byte code point.
fn str_concat(it: *Interp, x: str, y: str) -> str {
    if x.len == 0usize { ret y }
    if y.len == 0usize { ret x }
    if x.len >= 3usize && y.len >= 3usize && x[x.len - 3usize] == 237u8 && x[x.len - 2usize] >= 160u8 && x[x.len - 2usize] <= 175u8 && y[0usize] == 237u8 && y[1usize] >= 176u8 {
        let hi = (u32(x[x.len - 2usize] & 15u8) << 6u32) | u32(x[x.len - 1usize] & 63u8)
        let lo = (u32(y[1usize] & 15u8) << 6u32) | u32(y[2usize] & 63u8)
        let cp = 65536u32 + (hi << 10u32) + lo
        let (b, be) = str.builder(it.a, x.len + y.len + 4usize)
        if be != ok { ret x }
        var out = b
        let h = str.push(&out, x[0usize..x.len - 3usize])
        put_cp(&out, cp)
        let t = str.push(&out, y[3usize..y.len])
        ret str.done(&out)
    }
    let (r, e) = str.concat(it.a, x, y)
    if e != ok { ret x }
    ret r
}

// [[Set]]. Answers false when the assignment is rejected (read-only, no setter, frozen); the caller throws in strict code.
fn set_prop(it: *Interp, o: *Obj, key: Key, val: Value, receiver: Value) -> (bool, err) {
    if is_symbol_key(key) && key.sym.private {
        let (sv, se) = private_set(it, o, key, val, receiver)
        ret (sv, se)
    }
    if o.class == C_NAMESPACE { ret (false, ok) }
    var cur = o
    var guard = 0u32
    while guard < 100000u32 {
        guard += 1u32
        if cur.class == C_PROXY {
            let (sv, se) = px_call(it, PX_SET, cur, key, val, receiver)
            if se != ok { ret (false, se) }
            ret (to_boolean(sv), ok)
        }
        if cur.class == C_TYPEDARRAY && !is_symbol_key(key) {
            // A canonical numeric key never reaches the prototype chain: it sets the element when the receiver is the array itself,
            // does nothing for an invalid index, and otherwise sets a data property on the receiver.
            let (is_num, nv) = numeric_index(it, key.name)
            if is_num {
                var same = false
                switch receiver {
                case .Obj as rcv:
                    same = rcv == cur
                default:
                    same = false
                }
                if same {
                    let (rawv, ne) = ta_raw_of(it, ta_of(cur).kind, val)
                    if ne != ok { ret (false, ne) }
                    if ta_valid_index(cur, nv) { ta_set_raw(it, cur, usize(nv), rawv) }
                    ret (true, ok)
                }
                if !ta_valid_index(cur, nv) { ret (true, ok) }
            }
        }
        let (p, found) = get_own(it, cur, key)
        if found {
            if (p.flags & P_ACCESSOR) != 0u8 {
                let z = null_obj()
                if p.setter == z { ret (false, ok) }
                let args = one_arg(it, val)
                let (r, re) = call_function(it, obj_value(p.setter), receiver, args)
                if re != ok { ret (false, re) }
                ret (true, ok)
            }
            if (p.flags & P_WRITABLE) == 0u8 { ret (false, ok) }
            // Writable data property: set on the receiver.
            break
        }
        if !cur.has_proto { break }
        cur = cur.proto
    }
    switch receiver {
    case .Obj as ro:
        if ro.class == C_PROXY {
            let (cur_p, has_cur, ce0) = get_own_e(it, ro, key)
            if ce0 != ok { ret (false, ce0) }
            if has_cur {
                if (cur_p.flags & P_ACCESSOR) != 0u8 { ret (false, ok) }
                if (cur_p.flags & P_WRITABLE) == 0u8 { ret (false, ok) }
                var vd = empty_desc()
                vd.value = val
                vd.has_value = true
                let (dr, de) = define_own(it, ro, key, vd)
                ret (dr, de)
            }
            let (dr2, de2) = define_own(it, ro, key, data_desc(val, P_DEFAULT))
            ret (dr2, de2)
        }
        if ro.class == C_TYPEDARRAY && !is_symbol_key(key) {
            let (is_num2, nv2) = numeric_index(it, key.name)
            if is_num2 {
                if !ta_valid_index(ro, nv2) { ret (false, ok) }
                let (rawv, ne) = ta_raw_of(it, ta_of(ro).kind, val)
                if ne != ok { ret (false, ne) }
                if ta_valid_index(ro, nv2) { ta_set_raw(it, ro, usize(nv2), rawv) }
                ret (true, ok)
            }
        }
        let (existing, has, geo) = get_own_e(it, ro, key)
        if geo != ok { ret (false, geo) }
        if has {
            if (existing.flags & P_ACCESSOR) != 0u8 { ret (false, ok) }
            if (existing.flags & P_WRITABLE) == 0u8 { ret (false, ok) }
            let (okv, ee) = write_own_value(it, ro, key, val)
            ret (okv, ee)
        }
        if !ro.extensible { ret (false, ok) }
        let (cr, ce) = create_data(it, ro, key, val)
        ret (cr, ce)
    default:
        ret (false, ok)
    }
    ret (false, ok)
}

fn one_arg(it: *Interp, v: Value) -> []const Value {
    let (cell, ce) = mem.alloc[Value](it.a, 1usize)
    if ce != ok { ret zero_args() }
    cell[0usize] = v
    ret cell[0usize..1usize]
}

fn two_args(it: *Interp, x: Value, y: Value) -> []const Value {
    let (cell, ce) = mem.alloc[Value](it.a, 2usize)
    if ce != ok { ret zero_args() }
    cell[0usize] = x
    cell[1usize] = y
    ret cell[0usize..2usize]
}

// Writes the value of an existing own data property (array elements and `length` included).
fn write_own_value(it: *Interp, o: *Obj, key: Key, val: Value) -> (bool, err) {
    if o.class == C_ARRAY || o.class == C_ARGUMENTS {
        if key.idx >= 0i64 && key.idx < i64(o.elems.len) {
            o.elems.items[usize(key.idx)] = val
            if o.class == C_ARGUMENTS { arg_element_changed(it, o, key, val) }
            ret (true, ok)
        }
        if o.class == C_ARRAY && !is_symbol_key(key) && str.eq(key.name, "length") {
            // ArraySetLength reads the value twice: ToUint32, then ToNumber.
            let (n1, ne1) = to_number(it, val)
            if ne1 != ok { ret (false, ne1) }
            let (n, ne) = to_number(it, val)
            if ne != ok { ret (false, ne) }
            let len = to_uint32_bits(n1)
            if f64(len) != n { ret (false, throw_range(it, "Invalid array length")) }
            if o.text.len == 1usize { ret (false, ok) }
            let full = array_set_length(it, o, f64(len))
            ret (full, ok)
        }
    }
    let (at, found) = index_of_prop(o, key)
    if found {
        o.props.items[at].value = val
        if o.class == C_ARGUMENTS { arg_element_changed(it, o, key, val) }
        ret (true, ok)
    }
    ret (false, ok)
}

// Creates a new own enumerable/writable/configurable data property (array growth handled).
fn create_data(it: *Interp, o: *Obj, key: Key, val: Value) -> (bool, err) {
    if o.class == C_ARRAY || o.class == C_ARGUMENTS {
        if key.idx >= 0i64 {
            let idx = usize(key.idx)
            if o.class == C_ARRAY && o.text.len == 1usize && f64(key.idx) >= array_length(o) { ret (false, ok) }
            if idx < o.elems.len && is_hole(it, o.elems.items[idx]) {
                // Filling a hole of a dense array.
                if !o.extensible { ret (false, ok) }
                o.elems.items[idx] = val
                ret (true, ok)
            }
            if idx == o.elems.len {
                try list.push[Value](&o.elems, val)
                if o.class == C_ARRAY && o.num < f64(o.elems.len) { o.num = f64(o.elems.len) }
                ret (true, ok)
            }
            if idx > o.elems.len && idx < o.elems.len + 4096usize {
                while o.elems.len < idx { try list.push[Value](&o.elems, hole_value(it)) }
                try list.push[Value](&o.elems, val)
                if o.class == C_ARRAY && o.num < f64(o.elems.len) { o.num = f64(o.elems.len) }
                ret (true, ok)
            }
            if o.class == C_ARRAY && f64(key.idx) >= o.num { o.num = f64(key.idx) + 1.0f64 }
        }
    }
    let z = null_obj()
    try append_prop(it, o, Prop { key: key, value: val, getter: z, setter: z, flags: P_DEFAULT })
    ret (true, ok)
}

// `o[key] = val`, throwing a TypeError when rejected and `strict`.
fn put(it: *Interp, base: Value, key: Key, val: Value, strict: bool) -> err {
    switch base {
    case .Obj as o:
        let (done, e) = set_prop(it, o, key, val, base)
        if e != ok { ret e }
        if !done && strict { ret throw_type(it, str_concat3(it, "Cannot assign to read only property '", describe_key(it, key), "'")) }
        ret ok
    case .Undefined:
        ret throw_type(it, str_concat3(it, "Cannot set properties of undefined (setting '", describe_key(it, key), "')"))
    case .Null:
        ret throw_type(it, str_concat3(it, "Cannot set properties of null (setting '", describe_key(it, key), "')"))
    default:
        // A primitive: setters on the prototype chain still run.
        let (proto, has) = proto_for_primitive(it, base)
        if has {
            let (done2, e2) = set_prop(it, proto, key, val, base)
            if e2 != ok { ret e2 }
            if !done2 && strict { ret throw_type(it, "Cannot create property on a primitive") }
        }
        ret ok
    }
    ret ok
}

fn has_own(it: *Interp, o: *Obj, key: Key) -> bool {
    let (p, found) = get_own(it, o, key)
    ret found
}

fn has_property(it: *Interp, o: *Obj, key: Key) -> bool {
    var cur = o
    var guard = 0u32
    while guard < 100000u32 {
        guard += 1u32
        if cur.class == C_PROXY {
            let (hv, he) = px_call(it, PX_HAS, cur, key, undefv(), undefv())
            if he != ok {
                it.px_err = he
                ret false
            }
            ret to_boolean(hv)
        }
        if cur.class == C_NAMESPACE && !is_symbol_key(key) {
            let te2 = ns_touch(it, cur, key.name)
            if te2 != ok {
                it.px_err = te2
                ret false
            }
            ret ns_has_export(cur, key.name)
        }
        let (p, found) = get_own(it, cur, key)
        if found { ret true }
        if cur.class == C_TYPEDARRAY && !is_symbol_key(key) {
            let (is_num, nv) = numeric_index(it, key.name)
            if is_num { ret false }
        }
        if !cur.has_proto { ret false }
        cur = cur.proto
    }
    ret false
}

fn delete_prop(it: *Interp, o: *Obj, key: Key) -> bool {
    if o.class == C_NAMESPACE {
        if is_symbol_key(key) { ret key.sym != it.sym_to_string_tag }
        let te3 = ns_touch(it, o, key.name)
        if te3 != ok {
            it.px_err = te3
            ret false
        }
        ret !ns_has_export(o, key.name)
    }
    if o.class == C_PROXY {
        let (dv, de) = px_call(it, PX_DELETE, o, key, undefv(), undefv())
        if de != ok {
            it.px_err = de
            ret false
        }
        ret to_boolean(dv)
    }
    if o.class == C_TYPEDARRAY && !is_symbol_key(key) {
        let (is_num, nv) = numeric_index(it, key.name)
        if is_num { ret !ta_valid_index(o, nv) }
    }
    if o.class == C_ARRAY || o.class == C_ARGUMENTS {
        if key.idx >= 0i64 && key.idx < i64(o.elems.len) && !is_hole(it, o.elems.items[usize(key.idx)]) {
            if o.class == C_ARGUMENTS { arg_unmap(o, key) }
            if usize(key.idx) + 1usize == o.elems.len && o.class != C_ARRAY {
                o.elems.len -= 1usize
            } else {
                o.elems.items[usize(key.idx)] = hole_value(it)
            }
            ret true
        }
        if o.class == C_ARRAY && !is_symbol_key(key) && str.eq(key.name, "length") { ret false }
    }
    if o.class == C_STRING && !is_symbol_key(key) {
        let s = prim_string(o)
        if key.idx >= 0i64 && key.idx < i64(units(s)) { ret false }
        if str.eq(key.name, "length") { ret false }
    }
    let (at, found) = index_of_prop(o, key)
    if !found { ret true }
    if (o.props.items[at].flags & P_CONFIGURABLE) == 0u8 { ret false }
    if o.class == C_ARGUMENTS { arg_unmap(o, key) }
    remove_prop_at(it, o, at)
    ret true
}

// --- property descriptors

type Desc = struct {
    value: Value, has_value: bool, getter: Value, has_get: bool, setter: Value, has_set: bool,
    writable: bool, has_writable: bool, enumerable: bool, has_enumerable: bool, configurable: bool, has_configurable: bool
}

fn empty_desc() -> Desc {
    ret Desc { value: undefv(), has_value: false, getter: undefv(), has_get: false, setter: undefv(), has_set: false, writable: false, has_writable: false, enumerable: false, has_enumerable: false, configurable: false, has_configurable: false }
}

fn data_desc(val: Value, flags: u8) -> Desc {
    var d = empty_desc()
    d.value = val
    d.has_value = true
    d.writable = (flags & P_WRITABLE) != 0u8
    d.has_writable = true
    d.enumerable = (flags & P_ENUMERABLE) != 0u8
    d.has_enumerable = true
    d.configurable = (flags & P_CONFIGURABLE) != 0u8
    d.has_configurable = true
    ret d
}

fn prop_to_desc(p: Prop) -> Desc {
    var d = empty_desc()
    d.has_enumerable = true
    d.enumerable = (p.flags & P_ENUMERABLE) != 0u8
    d.has_configurable = true
    d.configurable = (p.flags & P_CONFIGURABLE) != 0u8
    if (p.flags & P_ACCESSOR) != 0u8 {
        let z = null_obj()
        d.has_get = true
        d.has_set = true
        if p.getter != z { d.getter = obj_value(p.getter) }
        if p.setter != z { d.setter = obj_value(p.setter) }
    } else {
        d.has_value = true
        d.value = p.value
        d.has_writable = true
        d.writable = (p.flags & P_WRITABLE) != 0u8
    }
    ret d
}

// ValidateAndApplyPropertyDescriptor over an ordinary or array object. Answers false when the change is not allowed.
// A mapped (sloppy, simple-parameter) arguments object: element i shares the binding of parameter i while `mapped[i]` holds.
type ArgMap = struct { env: *Env, names: list.List[str], mapped: list.List[bool] }

fn arg_map_of(o: *Obj) -> *ArgMap {
    ret mem.cast[*ArgMap](o.data)
}

fn arg_is_mapped(o: *Obj, key: Key) -> bool {
    if o.class != C_ARGUMENTS || key.idx < 0i64 { ret false }
    var nullp: *void = zero
    if o.data == nullp { ret false }
    let m = arg_map_of(o)
    ret usize(key.idx) < m.mapped.len && m.mapped.items[usize(key.idx)]
}

// Stores `val` in element `idx` wherever it lives (dense elements, or an index property after the object was materialised).
fn arg_store_element(it: *Interp, o: *Obj, idx: usize, val: Value) {
    if idx < o.elems.len && !is_hole(it, o.elems.items[idx]) {
        o.elems.items[idx] = val
        ret
    }
    let (at, found) = index_of_prop(o, key_of(index_string(it, idx)))
    if found && (o.props.items[at].flags & P_ACCESSOR) == 0u8 { o.props.items[at].value = val }
}

// A parameter binding was assigned: the mapped element follows.
fn arg_param_changed(it: *Interp, e: *Env, name: str, val: Value) {
    let o = e.argobj
    let m = arg_map_of(o)
    var i = 0usize
    while i < m.names.len {
        if m.mapped.items[i] && str.eq(m.names.items[i], name) { arg_store_element(it, o, i, val) }
        i += 1usize
    }
}

// The element was assigned: the parameter binding follows.
fn arg_element_changed(it: *Interp, o: *Obj, key: Key, val: Value) {
    if !arg_is_mapped(o, key) { ret }
    let m = arg_map_of(o)
    let (at, found) = env_index(m.env, m.names.items[usize(key.idx)])
    if found { m.env.vars.items[at].value = val }
}

fn arg_unmap(o: *Obj, key: Key) {
    if !arg_is_mapped(o, key) { ret }
    let m = arg_map_of(o)
    m.mapped.items[usize(key.idx)] = false
}

fn define_own(it: *Interp, o: *Obj, key: Key, d: Desc) -> (bool, err) {
    if !arg_is_mapped(o, key) {
        let (r0, e0) = define_own_ordinary(it, o, key, d)
        ret (r0, e0)
    }
    // [[DefineOwnProperty]] of a mapped arguments object (10.4.4.2).
    var nd = d
    let m = arg_map_of(o)
    let is_data = d.has_value || d.has_writable
    if is_data && !d.has_value && d.has_writable && !d.writable {
        let (at, found) = env_index(m.env, m.names.items[usize(key.idx)])
        if found {
            nd.value = m.env.vars.items[at].value
            nd.has_value = true
        }
    }
    let (r, e) = define_own_ordinary(it, o, key, nd)
    if e != ok || !r { ret (r, e) }
    if d.has_get || d.has_set {
        arg_unmap(o, key)
    } else {
        if d.has_value { arg_element_changed(it, o, key, d.value) }
        if d.has_writable && !d.writable { arg_unmap(o, key) }
    }
    ret (true, ok)
}

fn define_own_ordinary(it: *Interp, o: *Obj, key: Key, d: Desc) -> (bool, err) {
    let z = null_obj()
    if o.class == C_NAMESPACE {
        if is_symbol_key(key) {
            if key.sym != it.sym_to_string_tag { ret (false, ok) }
            if d.has_configurable && d.configurable { ret (false, ok) }
            if d.has_enumerable && d.enumerable { ret (false, ok) }
            if d.has_get || d.has_set { ret (false, ok) }
            if d.has_writable && d.writable { ret (false, ok) }
            var tag_name2 = "Module"
            if mem.cast[*NsData](o.data).deferred { tag_name2 = "Deferred Module" }
            if d.has_value && !same_value(d.value, str_value(tag_name2)) { ret (false, ok) }
            ret (true, ok)
        }
        let te4 = ns_touch(it, o, key.name)
        if te4 != ok { ret (false, te4) }
        let (cur, found, ce) = ns_read(it, o, key.name)
        if ce != ok { ret (false, ce) }
        if !found { ret (false, ok) }
        if d.has_configurable && d.configurable { ret (false, ok) }
        if d.has_enumerable && !d.enumerable { ret (false, ok) }
        if d.has_get || d.has_set { ret (false, ok) }
        if d.has_writable && !d.writable { ret (false, ok) }
        if d.has_value && !same_value(d.value, cur) { ret (false, ok) }
        ret (true, ok)
    }
    if o.class == C_PROXY {
        let (pv, pe) = px_call(it, PX_DEFINE, o, key, from_descriptor(it, d), undefv())
        if pe != ok { ret (false, pe) }
        ret (to_boolean(pv), ok)
    }
    if o.class == C_TYPEDARRAY && !is_symbol_key(key) {
        let (is_num, nv) = numeric_index(it, key.name)
        if is_num {
            if !ta_valid_index(o, nv) { ret (false, ok) }
            if d.has_configurable && !d.configurable { ret (false, ok) }
            if d.has_enumerable && !d.enumerable { ret (false, ok) }
            if d.has_get || d.has_set { ret (false, ok) }
            if d.has_writable && !d.writable { ret (false, ok) }
            if d.has_value {
                let (rawv, ne) = ta_raw_of(it, ta_of(o).kind, d.value)
                if ne != ok { ret (false, ne) }
                if ta_valid_index(o, nv) { ta_set_raw(it, o, usize(nv), rawv) }
            }
            ret (true, ok)
        }
    }
    // Array exotics: `length` and index growth.
    if o.class == C_ARRAY && !is_symbol_key(key) && str.eq(key.name, "length") {
        // ArraySetLength reads the value twice (ToUint32, then ToNumber) and rejects a bad length before validating the rest.
        var new_len = 0u32
        if d.has_value {
            let (n1, ne1) = to_number(it, d.value)
            if ne1 != ok { ret (false, ne1) }
            let (n, ne) = to_number(it, d.value)
            if ne != ok { ret (false, ne) }
            new_len = to_uint32_bits(n1)
            if f64(new_len) != n { ret (false, throw_range(it, "Invalid array length")) }
        }
        if d.has_get || d.has_set { ret (false, ok) }
        if d.has_configurable && d.configurable { ret (false, ok) }
        if d.has_enumerable && d.enumerable { ret (false, ok) }
        var blocked = false
        if d.has_value {
            let len = new_len
            let old_len = array_length(o)
            if o.text.len == 1usize {
                if f64(len) != old_len { ret (false, ok) }
            } else if !array_set_length(it, o, f64(len)) {
                blocked = true
            }
        }
        if d.has_writable {
            if d.writable && o.text.len == 1usize { ret (false, ok) }
            if !d.writable { o.text = "1" }
        }
        if blocked { ret (false, ok) }
        ret (true, ok)
    }
    let (cur, exists) = get_own(it, o, key)
    if !exists {
        if !o.extensible { ret (false, ok) }
        if o.class == C_ARRAY && key.idx >= 0i64 && o.text.len == 1usize && f64(key.idx) >= array_length(o) { ret (false, ok) }
        var flags = 0u8
        if d.has_enumerable && d.enumerable { flags = flags | P_ENUMERABLE }
        if d.has_configurable && d.configurable { flags = flags | P_CONFIGURABLE }
        if d.has_get || d.has_set {
            var g = z
            var s = z
            if d.has_get && is_object(d.getter) { g = as_object(d.getter) }
            if d.has_set && is_object(d.setter) { s = as_object(d.setter) }
            // Array element accessors move to generic properties.
            if (o.class == C_ARRAY || o.class == C_ARGUMENTS) && key.idx >= 0i64 {
                if !materialize_elements(it, o) { ret (false, ok) }
            }
            try define_accessor_raw(it, o, key, g, s, flags)
            if o.class == C_ARRAY && key.idx >= 0i64 && f64(key.idx) >= o.num { o.num = f64(key.idx) + 1.0f64 }
            ret (true, ok)
        }
        if d.has_writable && d.writable { flags = flags | P_WRITABLE }
        var val = undefv()
        if d.has_value { val = d.value }
        if (o.class == C_ARRAY || o.class == C_ARGUMENTS) && key.idx >= 0i64 {
            if flags != P_DEFAULT {
                if !materialize_elements(it, o) { ret (false, ok) }
            } else {
                let (cr, ce) = create_data(it, o, key, val)
                ret (cr, ce)
            }
            if o.class == C_ARRAY && f64(key.idx) >= o.num { o.num = f64(key.idx) + 1.0f64 }
        }
        try define_data(it, o, key, val, flags)
        ret (true, ok)
    }
    // Existing property.
    let cur_configurable = (cur.flags & P_CONFIGURABLE) != 0u8
    let cur_accessor = (cur.flags & P_ACCESSOR) != 0u8
    if !cur_configurable {
        if d.has_configurable && d.configurable { ret (false, ok) }
        if d.has_enumerable && d.enumerable != ((cur.flags & P_ENUMERABLE) != 0u8) { ret (false, ok) }
        let wants_accessor = d.has_get || d.has_set
        let wants_data = d.has_value || d.has_writable
        if wants_accessor && !cur_accessor { ret (false, ok) }
        if wants_data && cur_accessor { ret (false, ok) }
        if cur_accessor {
            if d.has_get {
                var cg = undefv()
                if cur.getter != z { cg = obj_value(cur.getter) }
                if !same_value(cg, d.getter) { ret (false, ok) }
            }
            if d.has_set {
                var cs = undefv()
                if cur.setter != z { cs = obj_value(cur.setter) }
                if !same_value(cs, d.setter) { ret (false, ok) }
            }
        } else if (cur.flags & P_WRITABLE) == 0u8 {
            if d.has_writable && d.writable { ret (false, ok) }
            if d.has_value && !same_value(d.value, cur.value) { ret (false, ok) }
        }
    }
    var flags2 = cur.flags & (P_ENUMERABLE | P_CONFIGURABLE)
    if d.has_enumerable {
        if d.enumerable { flags2 = flags2 | P_ENUMERABLE } else { flags2 = flags2 & (255u8 - P_ENUMERABLE) }
    }
    if d.has_configurable {
        if d.configurable { flags2 = flags2 | P_CONFIGURABLE } else { flags2 = flags2 & (255u8 - P_CONFIGURABLE) }
    }
    let to_accessor = d.has_get || d.has_set
    let to_data = d.has_value || d.has_writable
    if (o.class == C_ARRAY || o.class == C_ARGUMENTS) && key.idx >= 0i64 && key.idx < i64(o.elems.len) {
        // Plain element: keep it dense unless the new attributes differ from the defaults.
        var wr = true
        if d.has_writable { wr = d.writable }
        if !to_accessor && wr && flags2 == (P_ENUMERABLE | P_CONFIGURABLE) {
            if d.has_value { o.elems.items[usize(key.idx)] = d.value }
            ret (true, ok)
        }
        if !materialize_elements(it, o) { ret (false, ok) }
        let (cur2, ex2) = get_own(it, o, key)
        let (done_again, de) = define_own_ordinary(it, o, key, d)
        ret (done_again, de)
    }
    if to_accessor {
        var g2 = z
        var s2 = z
        if cur_accessor {
            g2 = cur.getter
            s2 = cur.setter
        }
        if d.has_get { if is_object(d.getter) { g2 = as_object(d.getter) } else { g2 = z } }
        if d.has_set { if is_object(d.setter) { s2 = as_object(d.setter) } else { s2 = z } }
        try define_accessor_raw(it, o, key, g2, s2, flags2)
        ret (true, ok)
    }
    if cur_accessor && !to_data {
        // A generic descriptor only changes the attributes of an accessor.
        try define_accessor_raw(it, o, key, cur.getter, cur.setter, flags2)
        ret (true, ok)
    }
    var w = (cur.flags & P_WRITABLE) != 0u8
    var val2 = cur.value
    if cur_accessor {
        w = false
        val2 = undefv()
    }
    if d.has_writable { w = d.writable }
    if d.has_value { val2 = d.value }
    if w { flags2 = flags2 | P_WRITABLE }
    if o.class == C_STRING && cur.flags == 0u8 { ret (true, ok) }
    try define_data(it, o, key, val2, flags2)
    ret (true, ok)
}

// Moves a dense array's elements into generic index properties so each can carry its own attributes.
fn materialize_elements(it: *Interp, o: *Obj) -> bool {
    var i = 0usize
    let z = null_obj()
    while i < o.elems.len {
        let ev = o.elems.items[i]
        if !is_hole(it, ev) {
            let k = key_of(index_string(it, i))
            let pe = append_prop(it, o, Prop { key: k, value: ev, getter: z, setter: z, flags: P_DEFAULT })
            if pe != ok { ret false }
        }
        i += 1usize
    }
    if o.class == C_ARRAY && o.num < f64(o.elems.len) { o.num = f64(o.elems.len) }
    o.elems.len = 0usize
    ret true
}

fn index_string(it: *Interp, i: usize) -> str {
    let (b, be) = str.builder(it.a, 12usize)
    if be != ok { ret "" }
    var out = b
    let pe = str.push_i64(&out, i64(i))
    ret str.done(&out)
}

// --- conversions

fn to_primitive(it: *Interp, v: Value, hint: str) -> (Value, err) {
    switch v {
    case .Obj as o:
        let (ex, ee) = get_prop(it, o, key_of_symbol(it.sym_to_primitive), v)
        if ee != ok { ret (undefv(), ee) }
        if !is_nullish(ex) {
            if !is_callable(ex) { ret (undefv(), throw_type(it, "@@toPrimitive is not callable")) }
            let (r, re) = call_function(it, ex, v, one_arg(it, str_value(hint)))
            if re != ok { ret (undefv(), re) }
            if is_object(r) { ret (undefv(), throw_type(it, "Cannot convert object to primitive value")) }
            ret (r, ok)
        }
        var first = "valueOf"
        var second = "toString"
        if str.eq(hint, "string") {
            first = "toString"
            second = "valueOf"
        }
        let (m1, e1) = get_prop(it, o, key_of(first), v)
        if e1 != ok { ret (undefv(), e1) }
        if is_callable(m1) {
            let (r1, re1) = call_function(it, m1, v, zero_args())
            if re1 != ok { ret (undefv(), re1) }
            if !is_object(r1) { ret (r1, ok) }
        }
        let (m2, e2) = get_prop(it, o, key_of(second), v)
        if e2 != ok { ret (undefv(), e2) }
        if is_callable(m2) {
            let (r2, re2) = call_function(it, m2, v, zero_args())
            if re2 != ok { ret (undefv(), re2) }
            if !is_object(r2) { ret (r2, ok) }
        }
        ret (undefv(), throw_type(it, "Cannot convert object to primitive value"))
    default:
        ret (v, ok)
    }
    ret (v, ok)
}

fn to_number(it: *Interp, v: Value) -> (f64, err) {
    switch v {
    case .Undefined:
        ret (nan(), ok)
    case .Null:
        ret (0.0f64, ok)
    case .Bool as b:
        if b { ret (1.0f64, ok) }
        ret (0.0f64, ok)
    case .Num as n:
        ret (n, ok)
    case .Str as s:
        ret (string_to_number(it.a, s), ok)
    case .Sym as sy:
        ret (0.0f64, throw_type(it, "Cannot convert a Symbol value to a number"))
    case .Big as bn:
        ret (0.0f64, throw_type(it, "Cannot convert a BigInt value to a number"))
    case .Obj as o:
        let (p, pe) = to_primitive(it, v, "number")
        if pe != ok { ret (0.0f64, pe) }
        let (n2, ne) = to_number(it, p)
        ret (n2, ne)
    }
    ret (0.0f64, ok)
}

// --- BigInt support

fn to_bigint(it: *Interp, v: Value) -> (bigint.Big, err) {
    let (p, pe) = to_primitive(it, v, "number")
    if pe != ok { ret (bigint.zero_big(), pe) }
    switch p {
    case .Big as b:
        ret (b, ok)
    case .Bool as bo:
        var bit = 0u64
        if bo { bit = 1u64 }
        let (r, e) = bigint.from_u64(it.a, bit)
        if e != ok { ret (r, big_error(it, e)) }
        ret (r, ok)
    case .Str as s:
        let (sb, valid) = string_to_bigint(it, s)
        if !valid { ret (bigint.zero_big(), throw_syntax(it, str_concat3(it, "Cannot convert ", s, " to a BigInt"))) }
        ret (sb, ok)
    default:
        ret (bigint.zero_big(), throw_type(it, "Cannot convert value to a BigInt"))
    }
    ret (bigint.zero_big(), ok)
}

fn big_value(b: bigint.Big) -> Value { ret Value { Big: b } }

fn is_bigint(v: Value) -> bool {
    switch v {
    case .Big as b:
        ret true
    default:
        ret false
    }
    ret false
}

fn big_of(v: Value) -> bigint.Big {
    switch v {
    case .Big as b:
        ret b
    default:
        ret bigint.zero_big()
    }
    ret bigint.zero_big()
}

fn big_error(it: *Interp, e: err) -> err {
    if e == bigint.DivideByZero { ret throw_range(it, "Division by zero") }
    if e == bigint.TooBig { ret throw_range(it, "Maximum BigInt size exceeded") }
    ret throw_range(it, "out of memory")
}

fn mix_error(it: *Interp) -> err { ret throw_type(it, "Cannot mix BigInt and other types, use explicit conversions") }

// ToNumeric: a number or a BigInt.
fn to_numeric(it: *Interp, v: Value) -> (Value, err) {
    let (p, pe) = to_primitive(it, v, "number")
    if pe != ok { ret (undefv(), pe) }
    if is_bigint(p) { ret (p, ok) }
    let (n, ne) = to_number(it, p)
    if ne != ok { ret (undefv(), ne) }
    ret (num_value(n), ok)
}

fn is_ws_byte_or_unicode(s: str, i: usize) -> usize {
    let c = s[i]
    if c == 32u8 || (c >= 9u8 && c <= 13u8) { ret 1usize }
    if c == 194u8 && i + 1usize < s.len && s[i + 1usize] == 160u8 { ret 2usize }
    ret 0usize
}

// StringToBigInt: whitespace trimmed, "" is 0n, decimal with an optional sign or 0x / 0o / 0b digits; false when invalid.
fn string_to_bigint(it: *Interp, text: str) -> (bigint.Big, bool) {
    var s = text
    // Trim JavaScript whitespace (ASCII ones and U+00A0, U+FEFF, U+2028/9, U+3000, other spaces by the generic helper).
    s = trim_js(s)
    if s.len == 0usize { ret (bigint.zero_big(), true) }
    var radix = 10u32
    var digits = s
    var neg = false
    if s.len > 2usize && s[0usize] == 48u8 && (s[1usize] == 120u8 || s[1usize] == 88u8) {
        radix = 16u32
        digits = s[2usize..]
    } else if s.len > 2usize && s[0usize] == 48u8 && (s[1usize] == 111u8 || s[1usize] == 79u8) {
        radix = 8u32
        digits = s[2usize..]
    } else if s.len > 2usize && s[0usize] == 48u8 && (s[1usize] == 98u8 || s[1usize] == 66u8) {
        radix = 2u32
        digits = s[2usize..]
    } else if s[0usize] == 43u8 {
        digits = s[1usize..]
    } else if s[0usize] == 45u8 {
        neg = true
        digits = s[1usize..]
    }
    let (b, good, e) = bigint.parse_digits(it.a, digits, radix)
    if e != ok || !good { ret (bigint.zero_big(), false) }
    if neg { ret (bigint.negate(b), true) }
    ret (b, true)
}

fn number_to_bigint(it: *Interp, n: f64) -> (bigint.Big, err) {
    if is_nan(n) || is_infinite(n) || n != f64(i64_trunc(n)) && n < 4503599627370496.0f64 && n > -4503599627370496.0f64 {
        ret (bigint.zero_big(), throw_range(it, "The number cannot be converted to a BigInt because it is not an integer"))
    }
    let (b, e) = bigint.from_f64(it.a, n)
    if e != ok { ret (b, big_error(it, e)) }
    ret (b, ok)
}

fn i64_trunc(n: f64) -> i64 {
    if n >= 9.2e18f64 || n <= -9.2e18f64 { ret 0i64 }
    ret i64(n)
}

// The arithmetic and bitwise operators on two BigInts.
fn bigint_binary(it: *Interp, op: u8, x: bigint.Big, y: bigint.Big) -> (Value, err) {
    if op == ast.O_ADD {
        let (r, e) = bigint.add(it.a, x, y)
        if e != ok { ret (undefv(), big_error(it, e)) }
        ret (big_value(r), ok)
    }
    if op == ast.O_SUB {
        let (r2, e2) = bigint.sub(it.a, x, y)
        if e2 != ok { ret (undefv(), big_error(it, e2)) }
        ret (big_value(r2), ok)
    }
    if op == ast.O_MUL {
        let (r3, e3) = bigint.mul(it.a, x, y)
        if e3 != ok { ret (undefv(), big_error(it, e3)) }
        ret (big_value(r3), ok)
    }
    if op == ast.O_DIV || op == ast.O_MOD {
        let (q, rm, e4) = bigint.divrem(it.a, x, y)
        if e4 != ok { ret (undefv(), big_error(it, e4)) }
        if op == ast.O_DIV { ret (big_value(q), ok) }
        ret (big_value(rm), ok)
    }
    if op == ast.O_EXP {
        if y.neg { ret (undefv(), throw_range(it, "Exponent must be non-negative")) }
        let (r5, e5) = bigint.pow(it.a, x, y)
        if e5 != ok { ret (undefv(), big_error(it, e5)) }
        ret (big_value(r5), ok)
    }
    if op == ast.O_SHL || op == ast.O_SHR {
        var count = y
        if op == ast.O_SHR { count = bigint.negate(y) }
        let (r6, e6) = bigint.shift_by(it.a, x, count)
        if e6 != ok { ret (undefv(), big_error(it, e6)) }
        ret (big_value(r6), ok)
    }
    if op == ast.O_USHR { ret (undefv(), throw_type(it, "BigInts have no unsigned right shift, use >> instead")) }
    var kind = 0u8
    if op == ast.O_BITOR { kind = 1u8 }
    if op == ast.O_BITXOR { kind = 2u8 }
    let (r7, e7) = bigint.bitwise(it.a, x, y, kind)
    if e7 != ok { ret (undefv(), big_error(it, e7)) }
    ret (big_value(r7), ok)
}

fn to_string(it: *Interp, v: Value) -> (str, err) {
    switch v {
    case .Undefined:
        ret ("undefined", ok)
    case .Null:
        ret ("null", ok)
    case .Bool as b:
        if b { ret ("true", ok) }
        ret ("false", ok)
    case .Num as n:
        ret (number_to_string(it.a, n), ok)
    case .Str as s:
        ret (s, ok)
    case .Sym as sy:
        ret ("", throw_type(it, "Cannot convert a Symbol value to a string"))
    case .Big as bs:
        let (txt, te) = bigint.to_string(it.a, bs, 10u32)
        if te != ok { ret ("", big_error(it, te)) }
        ret (txt, ok)
    case .Obj as o:
        let (p, pe) = to_primitive(it, v, "string")
        if pe != ok { ret ("", pe) }
        let (s2, se) = to_string(it, p)
        ret (s2, se)
    }
    ret ("", ok)
}

fn to_object(it: *Interp, v: Value) -> (*Obj, err) {
    switch v {
    case .Obj as o:
        ret (o, ok)
    case .Undefined:
        ret (null_obj(), throw_type(it, "Cannot convert undefined to object"))
    case .Null:
        ret (null_obj(), throw_type(it, "Cannot convert null to object"))
    case .Bool as b:
        let w = new_obj(it, C_BOOLEAN, it.protos.boolean)
        w.prim = v
        ret (w, ok)
    case .Num as n:
        let w2 = new_obj(it, C_NUMBER, it.protos.number)
        w2.prim = v
        ret (w2, ok)
    case .Str as s:
        let w3 = new_obj(it, C_STRING, it.protos.string)
        w3.prim = v
        ret (w3, ok)
    case .Sym as sy:
        let w4 = new_obj(it, C_SYMBOL, it.protos.symbol)
        w4.prim = v
        ret (w4, ok)
    case .Big as bo:
        let w5 = new_obj(it, C_BIGINT, it.protos.bigint)
        w5.prim = v
        ret (w5, ok)
    }
    ret (null_obj(), ok)
}

fn to_property_key(it: *Interp, v: Value) -> (Key, err) {
    switch v {
    case .Str as s:
        ret (key_of(s), ok)
    case .Sym as sy:
        ret (key_of_symbol(sy), ok)
    case .Num as n:
        ret (key_of(number_to_string(it.a, n)), ok)
    case .Obj as o:
        let (p, pe) = to_primitive(it, v, "string")
        if pe != ok { ret (key_of(""), pe) }
        let (k, ke) = to_property_key(it, p)
        ret (k, ke)
    default:
        let (s2, se) = to_string(it, v)
        ret (key_of(s2), se)
    }
    ret (key_of(""), ok)
}

fn to_length(it: *Interp, v: Value) -> (f64, err) {
    let (n, e) = to_number(it, v)
    if e != ok { ret (0.0f64, e) }
    let i = to_integer(n)
    if i <= 0.0f64 { ret (0.0f64, ok) }
    if i > 9007199254740991.0f64 { ret (9007199254740991.0f64, ok) }
    ret (i, ok)
}

fn to_int32(it: *Interp, v: Value) -> (i32, err) {
    let (n, e) = to_number(it, v)
    if e != ok { ret (0i32, e) }
    ret (to_int32_value(n), ok)
}

fn to_uint32(it: *Interp, v: Value) -> (u32, err) {
    let (n, e) = to_number(it, v)
    if e != ok { ret (0u32, e) }
    ret (to_uint32_bits(n), ok)
}

// `length` of an array-like.
fn length_of(it: *Interp, o: *Obj) -> (f64, err) {
    if o.class == C_ARRAY { ret (array_length(o), ok) }
    let (lv, le) = get_prop(it, o, key_of("length"), obj_value(o))
    if le != ok { ret (0.0f64, le) }
    let (n, ne) = to_length(it, lv)
    ret (n, ne)
}

fn get_index(it: *Interp, o: *Obj, i: f64) -> (Value, err) {
    if o.class == C_ARRAY && i >= 0.0f64 && i < f64(o.elems.len) {
        let ev = o.elems.items[usize(i)]
        if !is_hole(it, ev) { ret (ev, ok) }
    }
    let (v, e) = get_prop(it, o, key_of(number_to_string(it.a, i)), obj_value(o))
    ret (v, e)
}

fn set_index(it: *Interp, o: *Obj, i: f64, val: Value) -> err {
    let (done, e) = set_prop(it, o, key_of(number_to_string(it.a, i)), val, obj_value(o))
    if e != ok { ret e }
    if !done { ret throw_type(it, "Cannot assign to read only property") }
    ret ok
}

fn same_object(x: *Obj, y: *Obj) -> bool { ret x == y }

// OrdinaryHasInstance and `instanceof`.
fn instance_of(it: *Interp, v: Value, ctor: Value) -> (bool, err) {
    if !is_object(ctor) { ret (false, throw_type(it, "Right-hand side of 'instanceof' is not callable")) }
    let co = as_object(ctor)
    let (h, he) = get_prop(it, co, key_of_symbol(it.sym_has_instance), ctor)
    if he != ok { ret (false, he) }
    if !is_nullish(h) {
        let (r, re) = call_function(it, h, ctor, one_arg(it, v))
        if re != ok { ret (false, re) }
        ret (to_boolean(r), ok)
    }
    if !is_callable(ctor) { ret (false, throw_type(it, "Right-hand side of 'instanceof' is not callable")) }
    let (b, be) = ordinary_has_instance(it, ctor, v)
    ret (b, be)
}

fn ordinary_has_instance(it: *Interp, ctor: Value, v: Value) -> (bool, err) {
    if !is_callable(ctor) { ret (false, ok) }
    let co = as_object(ctor)
    if co.class == C_BOUND {
        let (r, re) = instance_of(it, v, obj_value(co.bound_target))
        ret (r, re)
    }
    if !is_object(v) { ret (false, ok) }
    let (pv, pe) = get_prop(it, co, key_of("prototype"), ctor)
    if pe != ok { ret (false, pe) }
    if !is_object(pv) { ret (false, throw_type(it, "Function has non-object prototype in instanceof check")) }
    let tgt = as_object(pv)
    var cur = as_object(v)
    var guard = 0u32
    while guard < 100000u32 {
        guard += 1u32
        let (pv2, pe2) = proto_get(it, cur)
        if pe2 != ok { ret (false, pe2) }
        if !is_object(pv2) { ret (false, ok) }
        cur = as_object(pv2)
        if cur == tgt { ret (true, ok) }
    }
    ret (false, ok)
}

// Abstract equality (`==`).
fn is_dda_value(v: Value) -> bool {
    if is_object(v) { ret is_dda(as_object(v)) }
    ret false
}

fn loose_equals(it: *Interp, x: Value, y: Value) -> (bool, err) {
    switch x {
    case .Undefined:
        ret (is_nullish(y) || is_dda_value(y), ok)
    case .Null:
        ret (is_nullish(y) || is_dda_value(y), ok)
    case .Big as gx:
        switch y {
        case .Big as gy:
            ret (bigint.eq(gx, gy), ok)
        case .Num as gn:
            ret (bigint.cmp_f64(it.a, gx, gn) == 0i32, ok)
        case .Str as gs:
            let (gb, gv) = string_to_bigint(it, gs)
            ret (gv && bigint.eq(gx, gb), ok)
        case .Bool as gbo:
            var bv = 0.0f64
            if gbo { bv = 1.0f64 }
            ret (bigint.cmp_f64(it.a, gx, bv) == 0i32, ok)
        case .Obj as go:
            let (gp, gpe) = to_primitive(it, y, "default")
            if gpe != ok { ret (false, gpe) }
            let (gr, gre) = loose_equals(it, x, gp)
            ret (gr, gre)
        default:
            ret (false, ok)
        }
    case .Num as nx:
        switch y {
        case .Num as ny:
            ret (nx == ny, ok)
        case .Big as ngy:
            ret (bigint.cmp_f64(it.a, ngy, nx) == 0i32, ok)
        case .Str as sy:
            ret (nx == string_to_number(it.a, sy), ok)
        case .Bool as by:
            var bn = 0.0f64
            if by { bn = 1.0f64 }
            ret (nx == bn, ok)
        case .Obj as oy:
            let (py, pe) = to_primitive(it, y, "default")
            if pe != ok { ret (false, pe) }
            let (r, re) = loose_equals(it, x, py)
            ret (r, re)
        default:
            ret (false, ok)
        }
    case .Str as sx:
        switch y {
        case .Str as sy2:
            ret (str.eq(sx, sy2), ok)
        case .Big as sgy:
            let (sgb, sgv) = string_to_bigint(it, sx)
            ret (sgv && bigint.eq(sgb, sgy), ok)
        case .Num as ny2:
            ret (string_to_number(it.a, sx) == ny2, ok)
        case .Bool as by2:
            var bn2 = 0.0f64
            if by2 { bn2 = 1.0f64 }
            ret (string_to_number(it.a, sx) == bn2, ok)
        case .Obj as oy2:
            let (py2, pe2) = to_primitive(it, y, "default")
            if pe2 != ok { ret (false, pe2) }
            let (r2, re2) = loose_equals(it, x, py2)
            ret (r2, re2)
        default:
            ret (false, ok)
        }
    case .Bool as bx:
        var xn = 0.0f64
        if bx { xn = 1.0f64 }
        let (r3, re3) = loose_equals(it, num_value(xn), y)
        ret (r3, re3)
    case .Sym as symx:
        switch y {
        case .Sym as symy:
            ret (symx == symy, ok)
        case .Obj as oy3:
            let (py3, pe3) = to_primitive(it, y, "default")
            if pe3 != ok { ret (false, pe3) }
            ret (strict_equals(x, py3), ok)
        default:
            ret (false, ok)
        }
    case .Obj as ox:
        switch y {
        case .Obj as oy4:
            ret (ox == oy4, ok)
        case .Undefined:
            ret (is_dda(ox), ok)
        case .Null:
            ret (is_dda(ox), ok)
        default:
            let (px, pxe) = to_primitive(it, x, "default")
            if pxe != ok { ret (false, pxe) }
            let (r4, re4) = loose_equals(it, px, y)
            ret (r4, re4)
        }
    }
    ret (false, ok)
}

// --- environments

fn new_env(it: *Interp, parent: *Env) -> *Env {
    let nonenv = null_env()
    if it.env_free != nonenv {
        // Reuse a scope that no closure captured; its binding buffer keeps its capacity.
        let r = it.env_free
        it.env_free = r.parent
        r.vars.len = 0usize
        r.parent = parent
        r.with_obj = null_obj()
        r.has_with = false
        r.is_var = false
        r.captured = false
        r.in_params = false
        r.owns_arguments = false
        r.argobj = null_obj()
        ret r
    }
    let (cell, ce) = mem.alloc[Env](it.a, 1usize)
    if ce != ok {
        var none: *Env = zero
        ret none
    }
    var blank: Env = zero
    cell[0usize] = blank
    let e = &cell[0usize]
    let (vars, ve) = list.init[Binding](it.a, 0usize)
    e.vars = vars
    e.parent = parent
    e.has_with = false
    e.with_obj = null_obj()
    ret e
}

// Hands a finished call's scope back for reuse when nothing captured it.
fn release_env(it: *Interp, e: *Env) {
    if e.captured || e.has_with { ret }
    e.parent = it.env_free
    it.env_free = e
}

// A function created in `e` keeps it, and every scope outside it, alive: loops then give each iteration a scope of its own.
fn mark_captured(e: *Env) {
    var cur = e
    let none = null_env()
    while cur != none && !cur.captured {
        cur.captured = true
        cur = cur.parent
    }
}

fn null_env() -> *Env {
    var none: *Env = zero
    ret none
}

fn env_index(e: *const Env, name: str) -> (usize, bool) {
    var i = 0usize
    while i < e.vars.len {
        if str.eq(e.vars.items[i].name, name) { ret (i, true) }
        i += 1usize
    }
    ret (0usize, false)
}

fn declare(it: *Interp, e: *Env, name: str, val: Value, flags_in: u8) -> err {
    var flags = flags_in
    if (flags & B_TDZ) != 0u8 { flags = flags | B_LEX }
    let (at, found) = env_index(e, name)
    if found {
        e.vars.items[at].value = val
        e.vars.items[at].flags = flags | (e.vars.items[at].flags & B_DELETABLE)
        ret ok
    }
    ret list.push[Binding](&e.vars, Binding { name: name, value: val, flags: flags, target: null_env() })
}

// A `var`/parameter-style declaration: leaves an existing binding's value alone.
fn declare_var_deletable(it: *Interp, e: *Env, name: str) -> err {
    let (at, found) = env_index(e, name)
    if found { ret ok }
    ret list.push[Binding](&e.vars, Binding { name: name, value: undefv(), flags: B_DELETABLE, target: null_env() })
}

fn declare_var(it: *Interp, e: *Env, name: str) -> err {
    let (at, found) = env_index(e, name)
    if found { ret ok }
    ret list.push[Binding](&e.vars, Binding { name: name, value: undefv(), flags: 0u8, target: null_env() })
}

type Frame = struct {
    prog: *const ast.Program, env: *Env, this_val: Value, has_this: bool, func: *Obj, has_func: bool, new_target: Value,
    strict: bool, home: *Obj, has_home: bool, args: []const Value, gen: *void, has_gen: bool, this_cell: *Obj, derived_ctor: bool,
    disp: *list.List[DispRes], has_disp: bool, tail_ok: bool, no_tail: u32
}

// A resource registered by a `using` declaration: disposed in reverse order when its scope ends.
type DispRes = struct { value: Value, method: Value, has_method: bool, is_async: bool, discard: bool }

// Completion kinds.
const CK_NORMAL: u8 = 0u8
const CK_BREAK: u8 = 1u8
const CK_CONTINUE: u8 = 2u8
const CK_RETURN: u8 = 3u8

type Completion = struct { kind: u8, value: Value, label: str }

fn normal() -> Completion { ret Completion { kind: CK_NORMAL, value: empty_value(), label: "" } }

// The "empty" completion value (a statement that produces none) is a null symbol, distinct from a real `undefined`.
fn empty_value() -> Value {
    var z: *Sym = zero
    ret Value { Sym: z }
}

fn is_empty_value(v: Value) -> bool {
    var z: *Sym = zero
    switch v {
    case .Sym as ps:
        ret ps == z
    default:
        ret false
    }
    ret false
}

// UpdateEmpty: a completion without a value takes `v`.
fn upd(c: Completion, v: Value) -> Completion {
    var r = c
    if is_empty_value(r.value) { r.value = v }
    ret r
}

// Whether the `with` object of `e` binds `name` (own or inherited, minus @@unscopables).
fn with_has(it: *Interp, e: *Env, name: str) -> (bool, err) {
    let key = key_of(name)
    let (present, pre) = has_property_e(it, e.with_obj, key)
    if pre != ok { ret (false, pre) }
    if !present { ret (false, ok) }
    let (u, ue) = get_prop(it, e.with_obj, key_of_symbol(it.sym_unscopables), obj_value(e.with_obj))
    if ue != ok { ret (false, ue) }
    if is_object(u) {
        let (b, be) = get_prop(it, as_object(u), key, u)
        if be != ok { ret (false, be) }
        if to_boolean(b) { ret (false, ok) }
    }
    ret (true, ok)
}

// Resolves `name` to the scope that binds it (a declarative or `with` environment) or null for the global object;
// the reference stays valid even if the binding disappears before it is written.
fn resolve_scope(it: *Interp, f: *Frame, name: str) -> (*Env, err) {
    var e = f.env
    let z = null_env()
    while e != z {
        if e.has_with {
            let (has, he) = with_has(it, e, name)
            if he != ok { ret (z, he) }
            if has { ret (e, ok) }
        } else {
            let (at, found) = env_index(e, name)
            if found { ret (e, ok) }
        }
        e = e.parent
    }
    ret (z, ok)
}

fn get_in_scope(it: *Interp, holder: *Env, name: str) -> (Value, err) {
    let (v, e) = get_in_scope_s(it, holder, name, false)
    ret (v, e)
}

// GetBindingValue; `strict` makes a `with` binding that vanished since it was resolved a ReferenceError.
fn get_in_scope_s(it: *Interp, holder: *Env, name: str, strict: bool) -> (Value, err) {
    if holder != null_env() {
        if holder.has_with {
            let key = key_of(name)
            let (present, pre) = has_property_e(it, holder.with_obj, key)
            if pre != ok { ret (undefv(), pre) }
            if !present {
                if strict { ret (undefv(), throw_reference(it, str_concat(it, name, " is not defined"))) }
                ret (undefv(), ok)
            }
            let (wv, we) = get_prop(it, holder.with_obj, key, obj_value(holder.with_obj))
            ret (wv, we)
        }
        let (at, found) = env_index(holder, name)
        if found {
            if (holder.vars.items[at].flags & B_ALIAS) != 0u8 {
                let tenv = holder.vars.items[at].target
                let (tat, tfound) = env_index(tenv, value_str(holder.vars.items[at].value))
                if !tfound || (tenv.vars.items[tat].flags & B_TDZ) != 0u8 { ret (undefv(), throw_reference(it, str_concat3(it, "Cannot access '", name, "' before initialization"))) }
                ret (tenv.vars.items[tat].value, ok)
            }
            if (holder.vars.items[at].flags & B_TDZ) != 0u8 { ret (undefv(), throw_reference(it, str_concat3(it, "Cannot access '", name, "' before initialization"))) }
            ret (holder.vars.items[at].value, ok)
        }
    }
    let key2 = key_of(name)
    if has_property(it, it.global, key2) {
        let (gv, ge) = get_prop(it, it.global, key2, obj_value(it.global))
        ret (gv, ge)
    }
    ret (undefv(), throw_reference(it, str_concat(it, name, " is not defined")))
}

fn put_in_scope(it: *Interp, f: *Frame, holder: *Env, name: str, val: Value) -> err {
    if holder != null_env() {
        if holder.has_with {
            let wkey = key_of(name)
            let (still, stille) = has_property_e(it, holder.with_obj, wkey)
            if stille != ok { ret stille }
            if f.strict && !still { ret throw_reference(it, str_concat(it, name, " is not defined")) }
            let (done, se) = set_prop(it, holder.with_obj, wkey, val, obj_value(holder.with_obj))
            if se != ok { ret se }
            if !done && f.strict { ret throw_type(it, str_concat3(it, "Cannot assign to read only property '", name, "'")) }
            ret ok
        }
        let (at, found) = env_index(holder, name)
        if found {
            let fl = holder.vars.items[at].flags
            if (fl & B_ALIAS) != 0u8 { ret throw_type(it, "Assignment to constant variable.") }
            if (fl & B_TDZ) != 0u8 { ret throw_reference(it, str_concat3(it, "Cannot access '", name, "' before initialization")) }
            if (fl & B_CONST) != 0u8 {
                if (fl & B_STRICT_CONST) != 0u8 || f.strict { ret throw_type(it, "Assignment to constant variable.") }
                ret ok
            }
            holder.vars.items[at].value = val
            if holder.argobj != null_obj() { arg_param_changed(it, holder, name, val) }
            ret ok
        }
    }
    let key2 = key_of(name)
    if has_property(it, it.global, key2) {
        let (done2, se2) = set_prop(it, it.global, key2, val, obj_value(it.global))
        if se2 != ok { ret se2 }
        if !done2 && f.strict { ret throw_type(it, "Cannot assign to read only property") }
        ret ok
    }
    if f.strict { ret throw_reference(it, str_concat(it, name, " is not defined")) }
    let (cr, ce) = create_data(it, it.global, key2, val)
    ret ce
}

fn lookup_value(it: *Interp, f: *Frame, name: str) -> (Value, err) {
    let (h, he) = resolve_scope(it, f, name)
    if he != ok { ret (undefv(), he) }
    let (gv, ge) = get_in_scope_s(it, h, name, f.strict)
    ret (gv, ge)
}

fn assign_name(it: *Interp, f: *Frame, name: str, val: Value) -> err {
    let (h, he) = resolve_scope(it, f, name)
    if he != ok { ret he }
    ret put_in_scope(it, f, h, name, val)
}

// Initialises a binding declared earlier (clears its TDZ).
fn init_binding(it: *Interp, e: *Env, name: str, val: Value) -> err {
    let (at, found) = env_index(e, name)
    if found {
        e.vars.items[at].value = val
        e.vars.items[at].flags = e.vars.items[at].flags & (255u8 - B_TDZ)
        if e.argobj != null_obj() { arg_param_changed(it, e, name, val) }
        ret ok
    }
    ret list.push[Binding](&e.vars, Binding { name: name, value: val, flags: 0u8, target: null_env() })
}

// --- functions

// Whether finding `f`'s realm hits a revoked proxy (GetFunctionRealm throws a TypeError there).
fn realm_chain_revoked(f: *Obj) -> bool {
    var cur = f
    var guard = 0u32
    while guard < 64u32 {
        guard += 1u32
        if cur.class == C_BOUND {
            cur = cur.bound_target
        } else if cur.class == C_PROXY {
            if cur.aux == null_obj() { ret true }
            cur = cur.aux
        } else {
            break
        }
    }
    ret false
}

fn proto_value_of(it: *Interp, ctor: *Obj, fallback: *Obj) -> (*Obj, err) {
    let (pv, pe) = get_prop(it, ctor, key_of("prototype"), obj_value(ctor))
    if pe != ok { ret (fallback, pe) }
    if is_object(pv) { ret (as_object(pv), ok) }
    if realm_chain_revoked(ctor) { ret (fallback, throw_type(it, "Cannot perform GetFunctionRealm on a revoked proxy")) }
    ret (realm_proto(it, ctor, fallback), ok)
}

// The function's realm (a bound function's target, a proxy's target).
fn function_realm(it: *Interp, f: *Obj) -> *Interp {
    var cur = f
    var guard = 0u32
    while guard < 64u32 {
        guard += 1u32
        if cur.class == C_BOUND {
            cur = cur.bound_target
        } else if cur.class == C_PROXY && cur.aux != null_obj() {
            // A proxy's realm is its target's (a revoked proxy keeps the realm of the current function).
            cur = cur.aux
        } else {
            break
        }
    }
    if cur.realm == null_interp() { ret it }
    ret cur.realm
}

// `p` is an intrinsic prototype of `it`; the same intrinsic of the realm of `ctor`.
fn realm_proto(it: *Interp, ctor: *Obj, p: *Obj) -> *Obj {
    let rl = function_realm(it, ctor)
    if rl == it { ret p }
    if p == it.protos.object { ret rl.protos.object }
    if p == it.protos.function { ret rl.protos.function }
    if p == it.protos.array { ret rl.protos.array }
    if p == it.protos.string { ret rl.protos.string }
    if p == it.protos.number { ret rl.protos.number }
    if p == it.protos.boolean { ret rl.protos.boolean }
    if p == it.protos.symbol { ret rl.protos.symbol }
    if p == it.protos.error_proto { ret rl.protos.error_proto }
    if p == it.protos.type_error { ret rl.protos.type_error }
    if p == it.protos.range_error { ret rl.protos.range_error }
    if p == it.protos.syntax_error { ret rl.protos.syntax_error }
    if p == it.protos.reference_error { ret rl.protos.reference_error }
    if p == it.protos.eval_error { ret rl.protos.eval_error }
    if p == it.protos.uri_error { ret rl.protos.uri_error }
    if p == it.protos.iterator { ret rl.protos.iterator }
    if p == it.protos.generator { ret rl.protos.generator }
    if p == it.protos.promise { ret rl.protos.promise }
    if p == it.protos.regexp { ret rl.protos.regexp }
    if p == it.protos.date { ret rl.protos.date }
    if p == it.protos.map { ret rl.protos.map }
    if p == it.protos.set { ret rl.protos.set }
    if p == it.protos.bigint { ret rl.protos.bigint }
    if p == it.protos.gen_function { ret rl.protos.gen_function }
    if p == it.protos.async_function { ret rl.protos.async_function }
    if p == it.protos.async_generator { ret rl.protos.async_generator }
    if p == it.protos.async_gen_function { ret rl.protos.async_gen_function }
    if p == it.protos.weakmap { ret rl.protos.weakmap }
    if p == it.protos.weakset { ret rl.protos.weakset }
    if p == it.protos.array_buffer { ret rl.protos.array_buffer }
    if p == it.protos.data_view { ret rl.protos.data_view }
    if p == it.protos.aggregate_error { ret rl.protos.aggregate_error }
    var k = 0usize
    while k < 13usize {
        if p == it.ta_protos[k] { ret rl.ta_protos[k] }
        k += 1usize
    }
    ret p
}

fn count_params_length(f: *const Frame, fid: u32) -> f64 { ret f.prog.nodes[usize(fid)].num }

// A derived constructor's `this` is shared with the arrow functions and direct evals inside it (any of them may call super()):
// once one is created the binding moves into a cell (`num` is 1 once initialised, `this_val` the value).
fn ensure_this_cell(it: *Interp, f: *Frame) {
    let z = null_obj()
    if f.this_cell != z || !f.derived_ctor { ret }
    let cell = new_obj(it, C_OBJECT, z)
    cell.this_val = f.this_val
    if f.has_this { cell.num = 1.0f64 } else { cell.num = 0.0f64 }
    f.this_cell = cell
}

fn this_ready(f: *const Frame) -> bool {
    let z = null_obj()
    if f.this_cell != z { ret f.this_cell.num == 1.0f64 }
    ret f.has_this
}

fn this_get(f: *const Frame) -> Value {
    let z = null_obj()
    if f.this_cell != z { ret f.this_cell.this_val }
    ret f.this_val
}

// Creates the function object for N_FUNC `fid` closed over `f.env`.
fn make_function(it: *Interp, f: *Frame, fid: u32) -> (*Obj, err) {
    let n = f.prog.nodes[usize(fid)]
    var fproto = it.protos.function
    if (n.flags & ast.F_GENERATOR) != 0u16 && it.protos.gen_function != null_obj() { fproto = it.protos.gen_function }
    if (n.flags & ast.F_GENERATOR) == 0u16 && (n.flags & ast.F_ASYNC) != 0u16 && it.protos.async_function != null_obj() { fproto = it.protos.async_function }
    if (n.flags & ast.F_GENERATOR) != 0u16 && (n.flags & ast.F_ASYNC) != 0u16 && it.protos.async_gen_function != null_obj() { fproto = it.protos.async_gen_function }
    let fo = new_obj(it, C_FUNCTION, fproto)
    fo.prog = f.prog
    fo.node = fid
    fo.env = f.env
    mark_captured(f.env)
    let is_arrow = (n.flags & ast.F_ARROW) != 0u16 && (n.flags & ast.F_METHOD) == 0u16
    let is_method = (n.flags & ast.F_METHOD) != 0u16
    let is_gen = (n.flags & ast.F_GENERATOR) != 0u16
    let is_async = (n.flags & ast.F_ASYNC) != 0u16
    if is_arrow {
        ensure_this_cell(it, f)
        fo.this_val = f.this_val
        fo.this_cell = f.this_cell
        fo.bound_this = f.new_target
        fo.home = f.home
        fo.has_home = f.has_home
        if f.has_func { fo.bound_target = f.func }
    }
    fo.ctor_kind = K_NONE
    if !is_arrow && !is_method && !is_gen && !is_async { fo.ctor_kind = K_BASE }
    if fo.ctor_kind == K_BASE || is_gen { reserve_props(it, fo, 3usize) } else { reserve_props(it, fo, 2usize) }
    try define_data(it, fo, key_of("length"), num_value(n.num), P_CONFIGURABLE)
    var fn_name = n.text
    if str.eq(n.text, "*default*") { fn_name = "default" }
    try define_data(it, fo, key_of("name"), str_value(fn_name), P_CONFIGURABLE)
    if fo.ctor_kind == K_BASE {
        let proto = new_plain(it)
        reserve_props(it, proto, 1usize)
        try define_data(it, proto, key_of("constructor"), obj_value(fo), P_HIDDEN)
        try define_data(it, fo, key_of("prototype"), obj_value(proto), P_WRITABLE)
    } else if is_gen {
        var gp_parent = it.protos.generator
        if is_async { gp_parent = it.protos.async_generator }
        let gproto = new_obj(it, C_OBJECT, gp_parent)
        try define_data(it, fo, key_of("prototype"), obj_value(gproto), P_WRITABLE)
    }
    ret (fo, ok)
}

fn make_native(it: *Interp, name: str, length: u32, native: NativeFn) -> *Obj {
    let fo = new_obj(it, C_FUNCTION, it.protos.function)
    fo.native = native
    fo.has_native = true
    let e1 = define_data(it, fo, key_of("length"), num_value(f64(length)), P_CONFIGURABLE)
    let e2 = define_data(it, fo, key_of("name"), str_value(name), P_CONFIGURABLE)
    ret fo
}

// Installs a native method on `o` (non-enumerable).
fn add_method(it: *Interp, o: *Obj, name: str, length: u32, native: NativeFn) {
    let fo = make_native(it, name, length, native)
    let e = define_data(it, o, key_of(name), obj_value(fo), P_HIDDEN)
}

fn add_getter(it: *Interp, o: *Obj, name: str, native: NativeFn) {
    let fo = make_native(it, str_concat(it, "get ", name), 0u32, native)
    let e = define_accessor_raw(it, o, key_of(name), fo, null_obj(), P_CONFIGURABLE)
}

fn add_value(it: *Interp, o: *Obj, name: str, val: Value) {
    let e = define_data(it, o, key_of(name), val, P_HIDDEN)
}

fn this_coerce(it: *Interp, v: Value) -> Value {
    switch v {
    case .Undefined:
        ret obj_value(it.global)
    case .Null:
        ret obj_value(it.global)
    case .Obj as o:
        ret v
    default:
        let (o2, e) = to_object(it, v)
        if e != ok { ret v }
        ret obj_value(o2)
    }
    ret v
}

fn call_function(it: *Interp, fv: Value, this_val: Value, args: []const Value) -> (Value, err) {
    switch fv {
    case .Obj as fo:
        if fo.class == C_BOUND {
            // Bound function: prepend the bound arguments.
            let total = fo.bound_args.len + args.len
            let (cell, ce) = mem.alloc[Value](it.a, total + 1usize)
            if ce != ok { ret (undefv(), throw_range(it, "out of memory")) }
            var i = 0usize
            while i < fo.bound_args.len {
                cell[i] = fo.bound_args[i]
                i += 1usize
            }
            var k = 0usize
            while k < args.len {
                cell[fo.bound_args.len + k] = args[k]
                k += 1usize
            }
            let (r, re) = call_function(it, obj_value(fo.bound_target), fo.bound_this, cell[0usize..total])
            ret (r, re)
        }
        if fo.class == C_PROXY {
            let (parr, pae) = args_array(it, args)
            if pae != ok { ret (undefv(), pae) }
            let (pr, pe) = px_call(it, PX_CALL, fo, key_of(""), this_val, obj_value(parr))
            ret (pr, pe)
        }
        if fo.class != C_FUNCTION { ret (undefv(), throw_type(it, "not a function")) }
        if fo.realm != it && fo.realm != null_interp() {
            // A function of another realm (a frame's window) runs in its own realm; its exception comes back through `thrown`.
            let rl = fo.realm
            rl.caller = it
            rl.has_caller = true
            let (cr, cre) = call_function(rl, fv, this_val, args)
            rl.has_caller = false
            if cre == Throw { it.thrown = rl.thrown }
            ret (cr, cre)
        }
        it.depth += 1u32
        if it.depth > it.max_depth {
            it.depth -= 1u32
            ret (undefv(), throw_range(it, "Maximum call stack size exceeded"))
        }
        if fo.has_native {
            let saved_callee = it.callee
            let saved_nt = it.new_target
            let saved_has = it.has_new_target
            it.callee = fo
            it.has_new_target = false
            it.new_target = undefv()
            let (r2, re2) = fo.native(it, this_val, args)
            it.callee = saved_callee
            it.new_target = saved_nt
            it.has_new_target = saved_has
            it.depth -= 1u32
            if re2 == ok && it.px_err != ok { ret (undefv(), take_px_err(it)) }
            ret (r2, re2)
        }
        let (r3, re3) = call_js(it, fo, this_val, args, undefv(), false)
        it.depth -= 1u32
        ret (r3, re3)
    default:
        ret (undefv(), throw_type(it, "not a function"))
    }
    ret (undefv(), ok)
}

fn is_constructor(v: Value) -> bool {
    switch v {
    case .Obj as o:
        if o.class == C_BOUND { ret is_constructor(obj_value(o.bound_target)) }
        if o.class == C_PROXY { ret o.ctor_kind != K_NONE }
        if o.class != C_FUNCTION { ret false }
        if is_dda(o) { ret false }
        if o.has_native { ret o.ctor_kind != K_NONE }
        ret o.ctor_kind != K_NONE
    default:
        ret false
    }
}

fn construct(it: *Interp, fv: Value, args: []const Value, new_target: Value) -> (Value, err) {
    if !is_constructor(fv) { ret (undefv(), throw_type(it, "not a constructor")) }
    let fo = as_object(fv)
    if fo.class == C_PROXY {
        let (carr, cae) = args_array(it, args)
        if cae != ok { ret (undefv(), cae) }
        let (cr, ce0) = px_call(it, PX_CONSTRUCT, fo, key_of(""), obj_value(carr), new_target)
        ret (cr, ce0)
    }
    if fo.class == C_BOUND {
        let total = fo.bound_args.len + args.len
        let (cell, ce) = mem.alloc[Value](it.a, total + 1usize)
        if ce != ok { ret (undefv(), throw_range(it, "out of memory")) }
        var i = 0usize
        while i < fo.bound_args.len {
            cell[i] = fo.bound_args[i]
            i += 1usize
        }
        var k = 0usize
        while k < args.len {
            cell[fo.bound_args.len + k] = args[k]
            k += 1usize
        }
        var nt = new_target
        if strict_equals(new_target, fv) { nt = obj_value(fo.bound_target) }
        let (r, re) = construct(it, obj_value(fo.bound_target), cell[0usize..total], nt)
        ret (r, re)
    }
    if fo.realm != it && fo.realm != null_interp() {
        let rl2 = fo.realm
        rl2.caller = it
        rl2.has_caller = true
        let (xr, xre) = construct(rl2, fv, args, new_target)
        rl2.has_caller = false
        if xre == Throw { it.thrown = rl2.thrown }
        ret (xr, xre)
    }
    it.depth += 1u32
    if it.depth > it.max_depth {
        it.depth -= 1u32
        ret (undefv(), throw_range(it, "Maximum call stack size exceeded"))
    }
    if fo.has_native {
        let saved_callee = it.callee
        let saved_nt = it.new_target
        let saved_has = it.has_new_target
        it.callee = fo
        it.new_target = new_target
        it.has_new_target = true
        let (r2, re2) = fo.native(it, undefv(), args)
        it.callee = saved_callee
        it.new_target = saved_nt
        it.has_new_target = saved_has
        it.depth -= 1u32
        ret (r2, re2)
    }
    var this_val = undefv()
    if fo.ctor_kind == K_BASE {
        let nto = as_object(new_target)
        let (proto, pe) = proto_value_of(it, nto, it.protos.object)
        if pe != ok {
            it.depth -= 1u32
            ret (undefv(), pe)
        }
        let o = new_obj(it, C_OBJECT, proto)
        this_val = obj_value(o)
        let fe = init_fields(it, fo, o)
        if fe != ok {
            it.depth -= 1u32
            ret (undefv(), fe)
        }
    }
    let (r3, re3) = call_js(it, fo, this_val, args, new_target, true)
    it.depth -= 1u32
    ret (r3, re3)
}

// Runs a class constructor's field initialisers on a new instance.
fn init_fields(it: *Interp, ctor: *Obj, inst: *Obj) -> err {
    if ctor.has_pmeths {
        // Private methods and accessors are installed on every instance before the fields.
        let pl = ctor.pmeths
        var pk = 0usize
        while pk < pl.elems.len {
            let pentry = as_object(pl.elems.items[pk])
            pk += 1usize
            var pkey = key_of("")
            switch pentry.elems.items[0usize] {
            case .Sym as psym:
                pkey = key_of_symbol(psym)
            default:
                pkey = key_of("")
            }
            let pkind = u8(num_of(pentry.elems.items[2usize]))
            let pie = private_install(it, inst, pkey, pkind, pentry.elems.items[1usize])
            if pie != ok { ret pie }
        }
    }
    if ctor.has_pinits {
        let ie = run_initializers(it, ctor.pinits, obj_value(inst))
        if ie != ok { ret ie }
    }
    if !ctor.has_fields { ret ok }
    let list_obj = ctor.fields
    var i = 0usize
    while i < list_obj.elems.len {
        // Each entry is a [key, initialiser-or-undefined] array.
        let entry = as_object(list_obj.elems.items[i])
        let kv = entry.elems.items[0usize]
        let init_fn = entry.elems.items[1usize]
        var val = undefv()
        if is_object(init_fn) {
            let (r, re) = call_function(it, init_fn, obj_value(inst), zero_args())
            if re != ok { ret re }
            val = r
        }
        var key = key_of("")
        switch kv {
        case .Sym as ks:
            key = key_of_symbol(ks)
        case .Str as kstr:
            key = key_of(kstr)
        default:
            key = key_of("")
        }
        let fe = field_define(it, inst, key, val)
        if fe != ok { ret fe }
        i += 1usize
    }
    ret ok
}

fn field_define(it: *Interp, inst: *Obj, key: Key, val: Value) -> err {
    if is_symbol_key(key) && key.sym.private { ret private_install(it, inst, key, 0u8, val) }
    let (done, de) = define_own(it, inst, key, data_desc(val, P_DEFAULT))
    if de != ok { ret de }
    if !done { ret throw_type(it, "Cannot define class field") }
    ret ok
}

// Runs a JS function; a strict `return f(...)` in tail position is stashed by the callee's frame and looped on here, so proper
// tail calls use no native stack.
fn call_js(it: *Interp, fo0: *Obj, this0: Value, args0: []const Value, nt0: Value, constructing0: bool) -> (Value, err) {
    var fo = fo0
    var this_in = this0
    var args = args0
    var nt = nt0
    var constructing = constructing0
    while true {
        let (r, e) = call_js_once(it, fo, this_in, args, nt, constructing)
        if e != ok {
            it.tail_set = false
            ret (r, e)
        }
        if !it.tail_set { ret (r, e) }
        it.tail_set = false
        fo = as_object(it.tail_fn)
        this_in = it.tail_this
        args = it.tail_args
        nt = undefv()
        constructing = false
    }
    ret (undefv(), ok)
}

// The checks after a constructor body ran are made once its context is gone, so their errors belong to the calling realm.
fn throw_in_caller(it: *Interp, type_error: bool, message: str) -> err {
    var r = it
    if it.has_caller { r = it.caller }
    if type_error { ret throw_value(it, make_error(r, r.protos.type_error, message)) }
    ret throw_value(it, make_error(r, r.protos.reference_error, message))
}

fn call_js_once(it: *Interp, fo: *Obj, this_in: Value, args: []const Value, new_target: Value, constructing: bool) -> (Value, err) {
    let n = fo.prog.nodes[usize(fo.node)]
    let is_arrow = (n.flags & ast.F_ARROW) != 0u16 && (n.flags & ast.F_METHOD) == 0u16
    let is_class_ctor = fo.ctor_kind == K_DERIVED || (fo.ctor_kind == K_BASE && fo.num == 1.0f64)
    if is_class_ctor && !constructing { ret (undefv(), throw_type(it, "Class constructor cannot be invoked without 'new'")) }
    var f: Frame = zero
    f.prog = fo.prog
    if it.mem_limit != 0usize && mem.mark(it.a) > it.mem_limit { ret (undefv(), throw_range(it, "out of memory")) }
    f.env = new_env(it, fo.env)
    if f.env == null_env() { ret (undefv(), throw_range(it, "out of memory")) }
    let env0 = f.env
    var env_cap = usize(n.b) + usize(n.hoist_count)
    if (n.flags & ast.F_USES_ARGS) != 0u16 && !is_arrow { env_cap += 1usize }
    if (n.flags & ast.F_EXPR_BODY) == 0u16 {
        let body = fo.prog.nodes[usize(n.c)]
        env_cap += lexical_count(&f, body.a, body.b)
    }
    presize_env(it, f.env, env_cap)
    f.func = fo
    f.has_func = true
    f.args = args
    f.strict = (n.flags & ast.F_STRICT) != 0u16
    f.home = fo.home
    f.has_home = fo.has_home
    if is_arrow {
        f.this_val = fo.this_val
        f.has_this = true
        f.this_cell = fo.this_cell
        f.new_target = fo.bound_this
        if fo.has_home { f.home = fo.home }
        if fo.bound_target != null_obj() {
            f.func = fo.bound_target
        }
    } else {
        f.new_target = new_target
        if constructing && fo.ctor_kind == K_DERIVED {
            f.has_this = false
            f.this_val = undefv()
            f.derived_ctor = true
        } else {
            f.has_this = true
            if f.strict { f.this_val = this_in } else { f.this_val = this_coerce(it, this_in) }
        }
    }
    let be = bind_function(it, &f, fo, n, args)
    if (n.flags & ast.F_GENERATOR) != 0u16 || (n.flags & ast.F_ASYNC) != 0u16 {
        if be != ok {
            // An async function reports parameter errors through its promise.
            if (n.flags & ast.F_GENERATOR) == 0u16 && be == Throw {
                let (ap, ape) = new_promise(it)
                if ape != ok { ret (undefv(), ape) }
                let rj = promise_reject(it, ap, it.thrown)
                ret (obj_value(ap), ok)
            }
            ret (undefv(), be)
        }
        let (sr, se2) = make_suspendable(it, fo, f, n)
        ret (sr, se2)
    }
    if be != ok { ret (undefv(), be) }
    var result = undefv()
    if (n.flags & ast.F_EXPR_BODY) != 0u16 {
        // A class field's initialiser names an anonymous function after the field.
        if (n.flags & ast.F_METHOD) != 0u16 && fo.text.len > 0usize {
            let (nv, nve) = eval_named(it, &f, n.c, fo.text)
            if nve != ok { ret (undefv(), nve) }
            result = nv
        } else {
            let (v, ve) = eval(it, &f, n.c)
            if ve != ok { ret (undefv(), ve) }
            result = v
        }
    } else {
        f.tail_ok = f.strict && !constructing
        let (c, ce) = exec_body(it, &f, n.c)
        if ce != ok { ret (undefv(), ce) }
        if c.kind == CK_RETURN { result = c.value }
    }
    if f.env != env0 { release_env(it, f.env) }
    release_env(it, env0)
    if constructing {
        if is_object(result) { ret (result, ok) }
        if fo.ctor_kind == K_DERIVED {
            if !is_undefined(result) { ret (undefv(), throw_in_caller(it, true, "Derived constructors may only return object or undefined")) }
            if !this_ready(&f) { ret (undefv(), throw_in_caller(it, false, "Must call super constructor in derived class before accessing 'this' or returning from derived constructor")) }
        }
        ret (this_get(&f), ok)
    }
    ret (result, ok)
}

fn thrower_native(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    // Sloppy ordinary functions answer `caller` / `arguments` with null instead (implementations that keep those properties do).
    if is_object(this_val) {
        let fo = as_object(this_val)
        if fo.class == C_FUNCTION && !fo.has_native && fo.ctor_kind == K_BASE {
            let fnode = fo.prog.nodes[usize(fo.node)]
            if (fnode.flags & ast.F_STRICT) == 0u16 { ret (undefv(), ok) }
        }
    }
    ret (undefv(), throw_type(it, "'caller', 'callee', and 'arguments' properties may not be accessed on strict mode functions or arguments objects"))
}

// %ThrowTypeError%: one frozen function per realm.
fn thrower_fn(it: *Interp) -> *Obj {
    if it.thrower != null_obj() { ret it.thrower }
    let fo = make_native(it, "", 0u32, thrower_native)
    freeze_object(it, fo)
    it.thrower = fo
    ret fo
}

// Binds parameters, `arguments`, hoisted `var`s and function declarations of a call.
fn bind_function(it: *Interp, f: *Frame, fo: *Obj, n: ast.Node, args: []const Value) -> err {
    let is_arrow = (n.flags & ast.F_ARROW) != 0u16 && (n.flags & ast.F_METHOD) == 0u16
    // Named function expressions see their own name.
    var i = 0usize
    var simple = true
    while i < usize(n.b) {
        let pk = f.prog.nodes[usize(f.prog.kids[usize(n.a) + i])].kind
        if pk != ast.N_IDENT { simple = false }
        i += 1usize
    }
    if (n.flags & ast.F_USES_ARGS) != 0u16 && !is_arrow {
        let ao = new_obj(it, C_ARGUMENTS, it.protos.arguments)
        reserve_elems(it, ao, args.len)
        reserve_props(it, ao, 3usize)
        var k = 0usize
        while k < args.len {
            let pe = list.push[Value](&ao.elems, args[k])
            k += 1usize
        }
        try define_data(it, ao, key_of("length"), num_value(f64(args.len)), P_HIDDEN)
        if it.array_values_fn != null_obj() {
            try define_data(it, ao, key_of_symbol(it.sym_iterator), obj_value(it.array_values_fn), P_HIDDEN)
        } else {
            let (vals, ve) = get_prop(it, it.protos.array, key_of("values"), obj_value(it.protos.array))
            if ve == ok { try define_data(it, ao, key_of_symbol(it.sym_iterator), vals, P_HIDDEN) }
        }
        if !f.strict && simple {
            try define_data(it, ao, key_of("callee"), obj_value(fo), P_HIDDEN)
            if n.b > 0u32 && args.len > 0usize {
                // Mapped arguments: the first min(args, params) elements share the parameters' bindings (the last of equal names wins).
                let (cell, ce) = mem.alloc[ArgMap](it.a, 1usize)
                if ce != ok { ret ce }
                let (nl, nle) = list.init[str](it.a, usize(n.b))
                let (ml, mle) = list.init[bool](it.a, usize(n.b))
                var am = ArgMap { env: f.env, names: nl, mapped: ml }
                var pi = 0usize
                while pi < usize(n.b) {
                    let pname = f.prog.nodes[usize(f.prog.kids[usize(n.a) + pi])].text
                    try list.push[str](&am.names, pname)
                    try list.push[bool](&am.mapped, pi < args.len)
                    pi += 1usize
                }
                pi = 0usize
                while pi < usize(n.b) {
                    var pj = pi + 1usize
                    while pj < usize(n.b) {
                        if str.eq(am.names.items[pi], am.names.items[pj]) { am.mapped.items[pi] = false }
                        pj += 1usize
                    }
                    pi += 1usize
                }
                cell[0usize] = am
                ao.data = mem.cast[*void](&cell[0usize])
                f.env.argobj = ao
                mark_captured(f.env)
            }
        } else {
            let th = thrower_fn(it)
            try define_accessor_raw(it, ao, key_of("callee"), th, th, 0u8)
        }
        try declare(it, f.env, "arguments", obj_value(ao), 0u8)
    }
    f.env.in_params = !simple
    f.env.is_var = true
    f.env.owns_arguments = !is_arrow
    if !simple {
        // Parameters are in their temporal dead zone until bound, so a default can not read its own or a later parameter.
        var t = 0usize
        while t < usize(n.b) {
            try declare_pattern_names(it, f, f.prog.kids[usize(n.a) + t], B_TDZ)
            t += 1usize
        }
    }
    i = 0usize
    while i < usize(n.b) {
        let pid = f.prog.kids[usize(n.a) + i]
        let pn = f.prog.nodes[usize(pid)]
        if pn.kind == ast.N_SPREAD {
            let rest = new_array(it)
            var r = i
            while r < args.len {
                try array_push(it, rest, args[r])
                r += 1usize
            }
            try bind_pattern(it, f, pn.a, obj_value(rest), 3u8)
        } else {
            var av = undefv()
            if i < args.len { av = args[i] }
            try bind_pattern(it, f, pid, av, 3u8)
        }
        i += 1usize
    }
    f.env.in_params = false
    // Hoisted `var`s. With a non-simple parameter list the body has a variable scope of its own, seeded from same-named parameters.
    f.env.is_var = true
    var param_env = null_env()
    if !simple {
        param_env = f.env
        let body_env = new_env(it, param_env)
        if body_env == null_env() { ret throw_range(it, "out of memory") }
        presize_env(it, body_env, usize(n.hoist_count) + 1usize)
        body_env.is_var = true
        f.env = body_env
    }
    var h = 0usize
    while h < usize(n.hoist_count) {
        let hid = f.prog.kids[usize(n.hoist_first) + h]
        let hn = f.prog.nodes[usize(hid)]
        if !(hn.kind == ast.N_FUNC && hn.op == 2u8) {
            try declare_var(it, f.env, hn.text)
            if param_env != null_env() {
                let (pat, pfound) = env_index(param_env, hn.text)
                if pfound {
                    let (bat, bfound) = env_index(f.env, hn.text)
                    if bfound { f.env.vars.items[bat].value = param_env.vars.items[pat].value }
                }
            }
        }
        h += 1usize
    }
    ret ok
}

// --- binding patterns
//
// `mode`: 0 assign (targets are references), 1 `var`, 2 `let`/`const` initialisation (const flag in 4), 3 parameter.

fn bind_name(it: *Interp, f: *Frame, name: str, val: Value, mode: u8) -> err {
    if mode == 0u8 { ret assign_name(it, f, name, val) }
    if mode == 1u8 {
        // `var`: assign to the hoisted binding.
        ret assign_name(it, f, name, val)
    }
    if mode == 3u8 { ret declare(it, f.env, name, val, 0u8) }
    if mode == 6u8 || mode == 7u8 {
        var fl = B_LEX
        if mode == 7u8 { fl = B_LEX | B_CONST | B_STRICT_CONST }
        let (at, found) = env_index(f.env, name)
        if found && (f.env.vars.items[at].flags & B_TDZ) == 0u8 && mode != 6u8 { ret ok }
        if found {
            f.env.vars.items[at].value = val
            f.env.vars.items[at].flags = fl
            ret ok
        }
        ret list.push[Binding](&f.env.vars, Binding { name: name, value: val, flags: fl, target: null_env() })
    }
    ret ok
}

fn pbn_is_ident(f: *Frame, id: u32) -> bool { ret f.prog.nodes[usize(id)].kind == ast.N_IDENT }

fn bind_pattern(it: *Interp, f: *Frame, pid: u32, val: Value, mode: u8) -> err {
    let pn = f.prog.nodes[usize(pid)]
    if pn.kind == ast.N_CALL && mode == 0u8 {
        let (cv0, ce0) = eval(it, f, pid)
        if ce0 != ok { ret ce0 }
        ret throw_reference(it, "Invalid assignment target")
    }
    if pn.kind == ast.N_IDENT {
        ret bind_name(it, f, pn.text, val, mode)
    }
    if pn.kind == ast.N_ASSIGN {
        var v = val
        if is_undefined(v) {
            let (dv, de) = eval_named(it, f, pn.b, target_name(f, pn.a))
            if de != ok { ret de }
            v = dv
        }
        ret bind_pattern(it, f, pn.a, v, mode)
    }
    if pn.kind == ast.N_MEMBER {
        if mode != 0u8 { ret throw_syntax(it, "Invalid destructuring tgt") }
        if f.prog.nodes[usize(pn.a)].kind == ast.N_SUPER {
            let (sb, skv, sk, sre) = prep_target(it, f, pid)
            if sre != ok { ret sre }
            ret put_target(it, f, pid, sb, skv, val)
        }
        let (base, be) = eval(it, f, pn.a)
        if be != ok { ret be }
        let (key, ke) = member_key(it, f, pn)
        if ke != ok { ret ke }
        ret put(it, base, key, val, f.strict)
    }
    if pn.kind == ast.N_ARRAY {
        if is_nullish(val) { ret throw_type(it, "undefined is not iterable") }
        let (iter, ie) = get_iterator(it, val)
        if ie != ok { ret ie }
        var done = false
        var i = 0usize
        while i < usize(pn.b) {
            let eid = f.prog.kids[usize(pn.a) + i]
            let en = f.prog.nodes[usize(eid)]
            i += 1usize
            if en.kind == ast.N_HOLE {
                if !done {
                    let (nv, nd, ne) = iterator_step(it, iter)
                    if ne != ok { ret ne }
                    if nd { done = true }
                }
                continue
            }
            if en.kind == ast.N_SPREAD {
                // The target is evaluated before the rest of the iterator is read.
                var rbase = undefv()
                var rkey = undefv()
                var rkind = 0u8
                if mode == 0u8 {
                    let (rb, rk, rkd, rre) = prep_target(it, f, en.a)
                    if rre != ok {
                        if !done { ret iterator_close_for(it, iter, rre) }
                        ret rre
                    }
                    rbase = rb
                    rkey = rk
                    rkind = rkd
                }
                let rest = new_array(it)
                while !done {
                    let (sv, sd, se) = iterator_step(it, iter)
                    if se != ok { ret se }
                    if sd { done = true } else { try array_push(it, rest, sv) }
                }
                if rkind != 0u8 {
                    let rpe = put_target(it, f, en.a, rbase, rkey, obj_value(rest))
                    if rpe != ok { ret rpe }
                } else {
                    try bind_pattern(it, f, en.a, obj_value(rest), mode)
                }
                continue
            }
            // An element: `target`, `target = default` or a nested pattern.
            var tid = eid
            var dflt = ast.NONE
            if en.kind == ast.N_ASSIGN {
                tid = en.a
                dflt = en.b
            }
            var ebase = undefv()
            var ekey = undefv()
            var ekind = 0u8
            if mode == 0u8 {
                let (eb, ek, ekd, ere) = prep_target(it, f, tid)
                if ere != ok {
                    if !done { ret iterator_close_for(it, iter, ere) }
                    ret ere
                }
                ebase = eb
                ekey = ek
                ekind = ekd
            }
            var ev = undefv()
            if !done {
                let (sv2, sd2, se2) = iterator_step(it, iter)
                if se2 != ok { ret se2 }
                if sd2 { done = true } else { ev = sv2 }
            }
            var fail_e: err = ok
            if dflt != ast.NONE && is_undefined(ev) {
                let (dv, de) = eval_named(it, f, dflt, target_name(f, tid))
                if de != ok { fail_e = de } else { ev = dv }
            }
            if fail_e == ok {
                if ekind != 0u8 {
                    fail_e = put_target(it, f, tid, ebase, ekey, ev)
                } else {
                    fail_e = bind_pattern(it, f, tid, ev, mode)
                }
            }
            if fail_e != ok {
                if !done { ret iterator_close_for(it, iter, fail_e) }
                ret fail_e
            }
        }
        if !done { try iterator_close(it, iter) }
        ret ok
    }
    if pn.kind == ast.N_OBJECT {
        if is_nullish(val) { ret throw_type(it, "Cannot destructure undefined or null") }
        let (used0, used_error) = list.init[Key](it.a, usize(pn.b) + 1usize)
        if used_error != ok { ret used_error }
        var used = used0
        var i2 = 0usize
        while i2 < usize(pn.b) {
            let prop_id = f.prog.kids[usize(pn.a) + i2]
            let prop = f.prog.nodes[usize(prop_id)]
            i2 += 1usize
            if prop.op == ast.M_SPREAD {
                var sbase = undefv()
                var skey = undefv()
                var skind = 0u8
                if mode == 0u8 {
                    let (sb, sk, skd, sre) = prep_target(it, f, prop.b)
                    if sre != ok { ret sre }
                    sbase = sb
                    skey = sk
                    skind = skd
                }
                let rest_obj = new_plain(it)
                let (src, se3) = to_object(it, val)
                if se3 != ok { ret se3 }
                let (keys, ke3) = own_keys(it, src)
                if ke3 != ok { ret ke3 }
                var kk = 0usize
                while kk < keys.len {
                    var skip = false
                    var u = 0usize
                    while u < used.items.len {
                        if keys_equal(used.items[u], keys[kk]) { skip = true }
                        u += 1usize
                    }
                    if !skip {
                        let (kp, kfound) = get_own(it, src, keys[kk])
                        if kfound && (kp.flags & P_ENUMERABLE) != 0u8 {
                            let (kv, kve) = get_prop(it, src, keys[kk], obj_value(src))
                            if kve != ok { ret kve }
                            let (cr, ce2) = create_data(it, rest_obj, keys[kk], kv)
                            if ce2 != ok { ret ce2 }
                        }
                    }
                    kk += 1usize
                }
                if skind != 0u8 {
                    let spe = put_target(it, f, prop.b, sbase, skey, obj_value(rest_obj))
                    if spe != ok { ret spe }
                } else {
                    try bind_pattern(it, f, prop.b, obj_value(rest_obj), mode)
                }
                continue
            }
            var key = key_of("")
            if (prop.flags & ast.F_COMPUTED) != 0u16 {
                let (kv2, kve2) = eval(it, f, prop.a)
                if kve2 != ok { ret kve2 }
                let (k2, k2e) = to_property_key(it, kv2)
                if k2e != ok { ret k2e }
                key = k2
            } else {
                let kn = f.prog.nodes[usize(prop.a)]
                if kn.kind == ast.N_NUM {
                    key = key_of(number_to_string(it.a, kn.num))
                } else {
                    key = key_of(kn.text)
                }
            }
            try list.push[Key](&used, key)
            var ptid = prop.b
            var pdflt = ast.NONE
            let pbn = f.prog.nodes[usize(prop.b)]
            if pbn.kind == ast.N_ASSIGN {
                ptid = pbn.a
                pdflt = pbn.b
            }
            var pbase = undefv()
            var pkey = undefv()
            var pkind = 0u8
            if mode == 0u8 {
                let (pb, pk, pkd, pre) = prep_target(it, f, ptid)
                if pre != ok { ret pre }
                pbase = pb
                pkey = pk
                pkind = pkd
            }
            // A plain identifier target is resolved before the value is read.
            var early_h = null_env()
            var has_early = false
            if (mode == 0u8 || mode == 1u8) && pbn_is_ident(f, ptid) {
                let (eh, ehe) = resolve_scope(it, f, f.prog.nodes[usize(ptid)].text)
                if ehe != ok { ret ehe }
                early_h = eh
                has_early = true
            }
            let (pv0, pe) = get_value(it, val, key)
            if pe != ok { ret pe }
            var pv = pv0
            if pdflt != ast.NONE && is_undefined(pv) {
                let (dv2, de2) = eval_named(it, f, pdflt, target_name(f, ptid))
                if de2 != ok { ret de2 }
                pv = dv2
            }
            if pkind != 0u8 {
                let ppe = put_target(it, f, ptid, pbase, pkey, pv)
                if ppe != ok { ret ppe }
            } else if has_early {
                let epe = put_in_scope(it, f, early_h, f.prog.nodes[usize(ptid)].text, pv)
                if epe != ok { ret epe }
            } else {
                try bind_pattern(it, f, ptid, pv, mode)
            }
        }
        ret ok
    }
    ret throw_syntax(it, "Invalid destructuring tgt")
}

// The evaluated part of an assignment target that is a property reference (`a.b`, `a[k]`): the base and the key expression's
// value, with the key's conversion left for the assignment. kind 0 means the target is no property reference.
fn prep_target(it: *Interp, f: *Frame, tid: u32) -> (Value, Value, u8, err) {
    let tn = f.prog.nodes[usize(tid)]
    if tn.kind != ast.N_MEMBER { ret (undefv(), undefv(), 0u8, ok) }
    if f.prog.nodes[usize(tn.a)].kind == ast.N_SUPER {
        let (sb, skv, sre) = super_ref(it, f, tn)
        if sre != ok { ret (undefv(), undefv(), 0u8, sre) }
        ret (sb, skv, 2u8, ok)
    }
    let (base, be) = eval(it, f, tn.a)
    if be != ok { ret (undefv(), undefv(), 0u8, be) }
    var kv = undefv()
    if (tn.flags & ast.F_COMPUTED) != 0u16 {
        let (v, e) = eval(it, f, tn.b)
        if e != ok { ret (undefv(), undefv(), 0u8, e) }
        kv = v
    }
    ret (base, kv, 1u8, ok)
}

fn put_target(it: *Interp, f: *Frame, tid: u32, base: Value, kv: Value, val: Value) -> err {
    let tn = f.prog.nodes[usize(tid)]
    if f.prog.nodes[usize(tn.a)].kind == ast.N_SUPER {
        let (key, ke) = super_key(it, f, tn, kv)
        if ke != ok { ret ke }
        ret super_write(it, f, base, key, val)
    }
    var key = key_of("")
    if (tn.flags & ast.F_COMPUTED) != 0u16 {
        if is_nullish(base) { ret throw_type(it, "Cannot set properties of null or undefined") }
        let (k, ke2) = to_property_key(it, kv)
        if ke2 != ok { ret ke2 }
        key = k
    } else {
        let (k3, ke3) = member_key(it, f, tn)
        if ke3 != ok { ret ke3 }
        key = k3
    }
    ret put(it, base, key, val, f.strict)
}

fn target_name(f: *const Frame, id: u32) -> str {
    let n = f.prog.nodes[usize(id)]
    if n.kind == ast.N_IDENT && n.d != 1u32 { ret n.text }
    ret ""
}

// Evaluates `id`, naming an anonymous function or class `name`.
fn eval_named(it: *Interp, f: *Frame, id: u32, name: str) -> (Value, err) {
    let n = f.prog.nodes[usize(id)]
    if name.len > 0usize && (n.kind == ast.N_FUNC || n.kind == ast.N_CLASS) && n.text.len == 0usize {
        if n.kind == ast.N_CLASS { it.class_hint = name }
        let (v, e) = eval(it, f, id)
        if e != ok { ret (undefv(), e) }
        set_function_name(it, v, name)
        ret (v, ok)
    }
    let (v2, e2) = eval(it, f, id)
    ret (v2, e2)
}

// Accessor functions are always named "get x" / "set x".
fn force_function_name(it: *Interp, fo: *Obj, name: str) {
    let e = define_data(it, fo, key_of("name"), str_value(name), P_CONFIGURABLE)
}

fn set_function_name(it: *Interp, v: Value, name: str) {
    if !is_object(v) { ret }
    let fo = as_object(v)
    if fo.class != C_FUNCTION { ret }
    // A class that defines its own static `name` keeps it.
    let (cur, has) = get_own(it, fo, key_of("name"))
    if has && (cur.flags & P_ACCESSOR) != 0u8 { ret }
    if has && is_string(cur.value) && value_str(cur.value).len > 0usize { ret }
    if has && !is_string(cur.value) { ret }
    let e = define_data(it, fo, key_of("name"), str_value(name), P_CONFIGURABLE)
}

// --- iteration

type Iter = struct { obj: Value, next: Value, array: *Obj, is_array: bool, pos: usize, sync_wrapped: bool }

// GetIterator: arrays take a fast path while their `Symbol.iterator` is the original `values`.
fn get_iterator(it: *Interp, v: Value) -> (Iter, err) {
    let (m, me) = get_value(it, v, key_of_symbol(it.sym_iterator))
    if me != ok { ret (zero, me) }
    let (iter, ie) = get_iterator_from(it, v, m)
    ret (iter, ie)
}

// GetIteratorFromMethod: `m` is the already-fetched @@iterator method of `v`.
fn get_iterator_from(it: *Interp, v: Value, m: Value) -> (Iter, err) {
    if !is_callable(m) { ret (zero, throw_type(it, "object is not iterable")) }
    let (iobj, ie) = call_function(it, m, v, zero_args())
    if ie != ok { ret (zero, ie) }
    if !is_object(iobj) { ret (zero, throw_type(it, "Result of the Symbol.iterator method is not an object")) }
    let (nx, ne) = get_value(it, iobj, key_of("next"))
    if ne != ok { ret (zero, ne) }
    var iter: Iter = zero
    iter.obj = iobj
    iter.next = nx
    // A plain array walked by the built-in array iterator needs no result objects: step it in place.
    if is_object(nx) && it.array_next_fn != null_obj() && as_object(nx) == it.array_next_fn {
        let io = as_object(iobj)
        if io.class == C_ITERATOR && io.proto == it.protos.array_iterator && io.aux != null_obj() && io.aux.class == C_ARRAY && str.eq(io.text, "array-values") {
            iter.is_array = true
        }
    }
    ret (iter, ok)
}

// One step: (value, done).
fn iterator_step(it: *Interp, iter: Iter) -> (Value, bool, err) {
    if iter.is_array {
        let io = as_object(iter.obj)
        let arr = io.aux
        if arr == null_obj() { ret (undefv(), true, ok) }
        if io.num >= array_length(arr) {
            io.aux = null_obj()
            ret (undefv(), true, ok)
        }
        let at = io.num
        io.num = at + 1.0f64
        let (ev, ee) = get_index(it, arr, at)
        if ee != ok { ret (undefv(), true, ee) }
        ret (ev, false, ok)
    }
    let (r, re) = call_function(it, iter.next, iter.obj, zero_args())
    if re != ok { ret (undefv(), true, re) }
    if !is_object(r) { ret (undefv(), true, throw_type(it, "Iterator result is not an object")) }
    let ro = as_object(r)
    let (dv, de) = get_prop(it, ro, key_of("done"), r)
    if de != ok { ret (undefv(), true, de) }
    if to_boolean(dv) { ret (undefv(), true, ok) }
    let (vv, ve) = get_prop(it, ro, key_of("value"), r)
    if ve != ok { ret (undefv(), true, ve) }
    ret (vv, false, ok)
}

// IteratorClose for the abrupt completion `e`: a throw stays whatever `return` does, a generator return lets `return` fail.
fn iterator_close_for(it: *Interp, iter: Iter, e: err) -> err {
    if e == GenReturn {
        let ce = iterator_close(it, iter)
        if ce != ok { ret ce }
        ret e
    }
    iterator_close_quiet(it, iter)
    ret e
}

// IteratorClose for a throw completion: the pending exception stays, whatever `return` does.
fn iterator_close_quiet(it: *Interp, iter: Iter) {
    let saved = it.thrown
    let ce = iterator_close(it, iter)
    it.thrown = saved
}

fn iterator_close(it: *Interp, iter: Iter) -> err {
    let (rm, rme) = get_value(it, iter.obj, key_of("return"))
    if rme != ok { ret rme }
    if is_nullish(rm) { ret ok }
    let (r, re) = call_function(it, rm, iter.obj, zero_args())
    if re != ok { ret re }
    if !is_object(r) { ret throw_type(it, "iterator.return() did not return an object") }
    ret ok
}

// IteratorToList over the already-fetched @@iterator method `m` of `v`.
fn iterate_to_list_from(it: *Interp, v: Value, m: Value) -> (list.List[Value], err) {
    let (l, le) = list.init[Value](it.a, 8usize)
    var out = l
    if le != ok { ret (out, le) }
    let (iter, ie) = get_iterator_from(it, v, m)
    if ie != ok { ret (out, ie) }
    while true {
        let (sv, sd, se) = iterator_step(it, iter)
        if se != ok { ret (out, se) }
        if sd { break }
        try list.push[Value](&out, sv)
    }
    ret (out, ok)
}

// Collects an iterable's values.
fn iterate_to_list(it: *Interp, v: Value) -> (list.List[Value], err) {
    let (l, le) = list.init[Value](it.a, 8usize)
    var out = l
    if le != ok { ret (out, le) }
    let (iter, ie) = get_iterator(it, v)
    if ie != ok { ret (out, ie) }
    while true {
        let (sv, sd, se) = iterator_step(it, iter)
        if se != ok { ret (out, se) }
        if sd { break }
        try list.push[Value](&out, sv)
    }
    ret (out, ok)
}

// Own property keys in spec order: integer indices ascending, then strings, then symbols (private names excluded).
fn own_keys(it: *Interp, o: *Obj) -> ([]const Key, err) {
    let (l, le) = list.init[Key](it.a, o.props.len + o.elems.len + 4usize)
    var out = l
    if le != ok { ret (zero, le) }
    if o.class == C_NAMESPACE {
        let te5 = ns_touch(it, o, "")
        if te5 != ok { ret (zero, te5) }
        let nd = mem.cast[*NsData](o.data)
        var ni = 0usize
        while ni < nd.entries.len {
            try list.push[Key](&out, key_of(nd.entries[ni].name))
            ni += 1usize
        }
        try list.push[Key](&out, key_of_symbol(it.sym_to_string_tag))
        ret (list.slice_const[Key](&out), ok)
    }
    if o.class == C_PROXY {
        let (kv, ke) = px_call(it, PX_KEYS, o, key_of(""), undefv(), undefv())
        if ke != ok { ret (zero, ke) }
        let ko = as_object(kv)
        var q = 0usize
        while q < ko.elems.len {
            let ev = ko.elems.items[q]
            switch ev {
            case .Sym as qs:
                try list.push[Key](&out, key_of_symbol(qs))
            default:
                try list.push[Key](&out, key_of(value_str(ev)))
            }
            q += 1usize
        }
        ret (list.slice_const[Key](&out), ok)
    }
    if o.class == C_TYPEDARRAY {
        let tn = ta_length(o)
        var t = 0usize
        while t < tn {
            try list.push[Key](&out, key_of(index_string(it, t)))
            t += 1usize
        }
    }
    if o.class == C_STRING {
        let n = units(prim_string(o))
        var s = 0usize
        while s < n {
            try list.push[Key](&out, key_of(index_string(it, s)))
            s += 1usize
        }
    }
    var i = 0usize
    while i < o.elems.len {
        if !is_hole(it, o.elems.items[i]) { try list.push[Key](&out, key_of(index_string(it, i))) }
        i += 1usize
    }
    // Index-like generic properties sorted ascending.
    var idx_keys: list.List[Key] = zero
    let (il, ile) = list.init[Key](it.a, 4usize)
    idx_keys = il
    var j = 0usize
    while j < o.props.len {
        let k = o.props.items[j].key
        if !is_symbol_key(k) && k.idx >= 0i64 { try list.push[Key](&idx_keys, k) }
        j += 1usize
    }
    // Insertion sort by index.
    var a1 = 1usize
    while a1 < idx_keys.len {
        let cur = idx_keys.items[a1]
        var b1 = a1
        while b1 > 0usize && idx_keys.items[b1 - 1usize].idx > cur.idx {
            idx_keys.items[b1] = idx_keys.items[b1 - 1usize]
            b1 -= 1usize
        }
        idx_keys.items[b1] = cur
        a1 += 1usize
    }
    var c1 = 0usize
    while c1 < idx_keys.len {
        try list.push[Key](&out, idx_keys.items[c1])
        c1 += 1usize
    }
    if o.class == C_ARRAY { try list.push[Key](&out, key_of("length")) }
    if o.class == C_STRING { try list.push[Key](&out, key_of("length")) }
    var j2 = 0usize
    while j2 < o.props.len {
        let k2 = o.props.items[j2].key
        if !is_symbol_key(k2) && k2.idx < 0i64 { try list.push[Key](&out, k2) }
        j2 += 1usize
    }
    var j3 = 0usize
    while j3 < o.props.len {
        let k3 = o.props.items[j3].key
        if is_symbol_key(k3) && !k3.sym.private { try list.push[Key](&out, k3) }
        j3 += 1usize
    }
    ret (list.slice_const[Key](&out), ok)
}

fn key_to_value(k: Key) -> Value {
    if is_symbol_key(k) { ret Value { Sym: k.sym } }
    ret str_value(k.name)
}

// --- members

fn member_key(it: *Interp, f: *Frame, n: ast.Node) -> (Key, err) {
    if (n.flags & ast.F_COMPUTED) != 0u16 {
        let (kv, ke) = eval(it, f, n.b)
        if ke != ok { ret (key_of(""), ke) }
        let (k, e) = to_property_key(it, kv)
        ret (k, e)
    }
    if n.b != ast.NONE {
        // A private name `#x`: a symbol bound in an enclosing class scope.
        let pn = f.prog.nodes[usize(n.b)]
        let (sv, se) = lookup_value(it, f, str_concat(it, "#", pn.text))
        if se != ok { ret (key_of(""), se) }
        switch sv {
        case .Sym as ps:
            ret (key_of_symbol(ps), ok)
        default:
            ret (key_of(""), throw_syntax(it, "Private field is not defined"))
        }
    }
    ret (key_of(n.text), ok)
}

// As `member_key`, but a null or undefined `base` throws before the key is converted (RequireObjectCoercible comes first).
fn member_key_b(it: *Interp, f: *Frame, n: ast.Node, base: Value) -> (Key, err) {
    if (n.flags & ast.F_COMPUTED) != 0u16 {
        let (kv, ke) = eval(it, f, n.b)
        if ke != ok { ret (key_of(""), ke) }
        if is_nullish(base) { ret (key_of(""), throw_type(it, "Cannot read properties of null or undefined")) }
        let (k, e) = to_property_key(it, kv)
        ret (k, e)
    }
    let (k2, e2) = member_key(it, f, n)
    ret (k2, e2)
}

// --- operators

fn fmod_js(x: f64, y: f64) -> f64 {
    if is_nan(x) || is_nan(y) || is_infinite(x) || y == 0.0f64 { ret nan() }
    if is_infinite(y) { ret x }
    if x == 0.0f64 { ret x }
    var ax = x
    if ax < 0.0f64 { ax = -ax }
    var ay = y
    if ay < 0.0f64 { ay = -ay }
    var r = ax
    if ax >= ay {
        // Reduce by repeated scaled subtraction, exact for doubles.
        var scaled = ay
        var guard = 0u32
        while scaled <= ax / 2.0f64 && guard < 2100u32 {
            scaled = scaled * 2.0f64
            guard += 1u32
        }
        while r >= ay {
            if r >= scaled { r = r - scaled }
            if scaled > ay { scaled = scaled / 2.0f64 } else if r >= ay { r = r - ay }
        }
    }
    if x < 0.0f64 {
        if r == 0.0f64 { ret -0.0f64 }
        ret -r
    }
    ret r
}

fn is_odd_integer(y: f64) -> bool {
    if is_nan(y) || is_infinite(y) { ret false }
    if y >= 9007199254740992.0f64 || y <= -9007199254740992.0f64 { ret false }
    if trunc(y) != y { ret false }
    ret fmod_js(y, 2.0f64) != 0.0f64
}

fn arith(it: *Interp, op: u8, x: f64, y: f64) -> f64 {
    if op == ast.O_ADD { ret x + y }
    if op == ast.O_SUB { ret x - y }
    if op == ast.O_MUL { ret x * y }
    if op == ast.O_DIV { ret x / y }
    if op == ast.O_MOD { ret fmod_js(x, y) }
    if op == ast.O_EXP {
        if is_nan(y) { ret nan() }
        if y == 0.0f64 { ret 1.0f64 }
        if (x == 1.0f64 || x == -1.0f64) && is_infinite(y) { ret nan() }
        let odd = is_odd_integer(y)
        if x == 0.0f64 {
            let neg = 1.0f64 / x < 0.0f64
            if y > 0.0f64 {
                if odd && neg { ret -0.0f64 }
                ret 0.0f64
            }
            if odd && neg { ret -infinity() }
            ret infinity()
        }
        if is_infinite(x) && x < 0.0f64 {
            if y > 0.0f64 {
                if odd { ret -infinity() }
                ret infinity()
            }
            if odd { ret -0.0f64 }
            ret 0.0f64
        }
        ret math.pow(x, y)
    }
    if op == ast.O_SHL { ret f64(to_int32_value(x) << (to_uint32_bits(y) & 31u32)) }
    if op == ast.O_SHR { ret f64(to_int32_value(x) >> (to_uint32_bits(y) & 31u32)) }
    if op == ast.O_USHR { ret f64(to_uint32_bits(x) >> (to_uint32_bits(y) & 31u32)) }
    if op == ast.O_BITAND { ret f64(to_int32_value(x) & to_int32_value(y)) }
    if op == ast.O_BITOR { ret f64(to_int32_value(x) | to_int32_value(y)) }
    if op == ast.O_BITXOR { ret f64(to_int32_value(x) ^ to_int32_value(y)) }
    ret nan()
}

// Relational comparison: -1 false, 1 true, 0 undefined (NaN).
fn compare_values(it: *Interp, x: Value, y: Value, left_first: bool) -> (i32, bool, err) {
    // Result: (x < y as 1/0, undefined flag, err)
    var px = x
    var py = y
    if left_first {
        let (a1, e1) = to_primitive(it, x, "number")
        if e1 != ok { ret (0i32, false, e1) }
        px = a1
        let (b1, e2) = to_primitive(it, y, "number")
        if e2 != ok { ret (0i32, false, e2) }
        py = b1
    } else {
        let (b2, e3) = to_primitive(it, y, "number")
        if e3 != ok { ret (0i32, false, e3) }
        py = b2
        let (a2, e4) = to_primitive(it, x, "number")
        if e4 != ok { ret (0i32, false, e4) }
        px = a2
    }
    if is_string(px) && is_string(py) {
        let sx = value_str(px)
        let sy = value_str(py)
        if compare_utf16(sx, sy) < 0i32 { ret (1i32, false, ok) }
        ret (0i32, false, ok)
    }
    if is_bigint(px) || is_bigint(py) {
        // BigInt against BigInt, number or string.
        var xb = bigint.zero_big()
        var yb = bigint.zero_big()
        var xn = 0.0f64
        var yn = 0.0f64
        var x_big = false
        var y_big = false
        if is_bigint(px) {
            xb = big_of(px)
            x_big = true
        } else if is_string(px) {
            let (sb, sv) = string_to_bigint(it, value_str(px))
            if !sv { ret (0i32, true, ok) }
            xb = sb
            x_big = true
        } else {
            let (nn, nne) = to_number(it, px)
            if nne != ok { ret (0i32, false, nne) }
            xn = nn
        }
        if is_bigint(py) {
            yb = big_of(py)
            y_big = true
        } else if is_string(py) {
            let (sb2, sv2) = string_to_bigint(it, value_str(py))
            if !sv2 { ret (0i32, true, ok) }
            yb = sb2
            y_big = true
        } else {
            let (nn2, nne2) = to_number(it, py)
            if nne2 != ok { ret (0i32, false, nne2) }
            yn = nn2
        }
        var c = 0i32
        if x_big && y_big {
            c = bigint.cmp(xb, yb)
        } else if x_big {
            let cf = bigint.cmp_f64(it.a, xb, yn)
            if cf == 2i32 { ret (0i32, true, ok) }
            c = cf
        } else {
            let cf2 = bigint.cmp_f64(it.a, yb, xn)
            if cf2 == 2i32 { ret (0i32, true, ok) }
            c = 0i32 - cf2
        }
        if c < 0i32 { ret (1i32, false, ok) }
        ret (0i32, false, ok)
    }
    let (nx, ne1) = to_number(it, px)
    if ne1 != ok { ret (0i32, false, ne1) }
    let (ny, ne2) = to_number(it, py)
    if ne2 != ok { ret (0i32, false, ne2) }
    if is_nan(nx) || is_nan(ny) { ret (0i32, true, ok) }
    if nx < ny { ret (1i32, false, ok) }
    ret (0i32, false, ok)
}

fn num_of(v: Value) -> f64 {
    switch v {
    case .Num as n:
        ret n
    default:
        ret 0.0f64
    }
}

fn value_str(v: Value) -> str {
    switch v {
    case .Str as s:
        ret s
    default:
        ret ""
    }
}

// Compares by UTF-16 code units (surrogates sort below U+E000.. which UTF-8 byte order would not).
fn compare_utf16(x: str, y: str) -> i32 {
    var i = 0usize
    var j = 0usize
    while i < x.len && j < y.len {
        let (cx, lx) = decode_at(x, i)
        let (cy, ly) = decode_at(y, j)
        if cx != cy {
            var ux = cx
            var uy = cy
            if ux >= 65536u32 { ux = 55296u32 + ((ux - 65536u32) >> 10u32) }
            if uy >= 65536u32 { uy = 55296u32 + ((uy - 65536u32) >> 10u32) }
            if ux != uy {
                if ux < uy { ret -1i32 }
                ret 1i32
            }
            if cx < cy { ret -1i32 }
            ret 1i32
        }
        i += lx
        j += ly
    }
    if i < x.len { ret 1i32 }
    if j < y.len { ret -1i32 }
    ret 0i32
}

fn binary_op(it: *Interp, op: u8, x: Value, y: Value) -> (Value, err) {
    if op == ast.O_ADD {
        // Fast paths.
        if is_number(x) && is_number(y) { ret (num_value(num_of(x) + num_of(y)), ok) }
        let (px, e1) = to_primitive(it, x, "default")
        if e1 != ok { ret (undefv(), e1) }
        let (py, e2) = to_primitive(it, y, "default")
        if e2 != ok { ret (undefv(), e2) }
        if is_string(px) || is_string(py) {
            let (sx, e3) = to_string(it, px)
            if e3 != ok { ret (undefv(), e3) }
            let (sy, e4) = to_string(it, py)
            if e4 != ok { ret (undefv(), e4) }
            ret (str_value(str_concat(it, sx, sy)), ok)
        }
        if is_bigint(px) || is_bigint(py) {
            if !(is_bigint(px) && is_bigint(py)) {
                if is_bigint(px) {
                    let (chk, ce5) = to_number(it, py)
                    if ce5 != ok { ret (undefv(), ce5) }
                } else {
                    let (chk2, ce6) = to_number(it, px)
                    if ce6 != ok { ret (undefv(), ce6) }
                }
                ret (undefv(), mix_error(it))
            }
            let (bsum, bse) = bigint_binary(it, op, big_of(px), big_of(py))
            ret (bsum, bse)
        }
        let (nx2, e5) = to_number(it, px)
        if e5 != ok { ret (undefv(), e5) }
        let (ny2, e6) = to_number(it, py)
        if e6 != ok { ret (undefv(), e6) }
        ret (num_value(nx2 + ny2), ok)
    }
    if op == ast.O_SEQ { ret (bool_value(strict_equals(x, y)), ok) }
    if op == ast.O_SNE { ret (bool_value(!strict_equals(x, y)), ok) }
    if op == ast.O_EQ {
        let (r, re) = loose_equals(it, x, y)
        ret (bool_value(r), re)
    }
    if op == ast.O_NE {
        let (r2, re2) = loose_equals(it, x, y)
        ret (bool_value(!r2), re2)
    }
    if op == ast.O_LT {
        let (c, und, ce) = compare_values(it, x, y, true)
        if ce != ok { ret (undefv(), ce) }
        ret (bool_value(!und && c == 1i32), ok)
    }
    if op == ast.O_GT {
        let (c2, und2, ce2) = compare_values(it, y, x, false)
        if ce2 != ok { ret (undefv(), ce2) }
        ret (bool_value(!und2 && c2 == 1i32), ok)
    }
    if op == ast.O_LE {
        let (c3, und3, ce3) = compare_values(it, y, x, false)
        if ce3 != ok { ret (undefv(), ce3) }
        ret (bool_value(!und3 && c3 == 0i32), ok)
    }
    if op == ast.O_GE {
        let (c4, und4, ce4) = compare_values(it, x, y, true)
        if ce4 != ok { ret (undefv(), ce4) }
        ret (bool_value(!und4 && c4 == 0i32), ok)
    }
    if op == ast.O_INSTANCEOF {
        let (r3, re3) = instance_of(it, x, y)
        ret (bool_value(r3), re3)
    }
    if op == ast.O_IN {
        if !is_object(y) { ret (undefv(), throw_type(it, "Cannot use 'in' operator to search for a key in a non-object")) }
        let (k, ke) = to_property_key(it, x)
        if ke != ok { ret (undefv(), ke) }
        let (hr, hre) = has_property_e(it, as_object(y), k)
        if hre != ok { ret (undefv(), hre) }
        ret (bool_value(hr), ok)
    }
    // Arithmetic and bitwise.
    let (nvx, e7) = to_numeric(it, x)
    if e7 != ok { ret (undefv(), e7) }
    let (nvy, e8) = to_numeric(it, y)
    if e8 != ok { ret (undefv(), e8) }
    if is_bigint(nvx) || is_bigint(nvy) {
        if !(is_bigint(nvx) && is_bigint(nvy)) { ret (undefv(), mix_error(it)) }
        let (br, bre) = bigint_binary(it, op, big_of(nvx), big_of(nvy))
        ret (br, bre)
    }
    ret (num_value(arith(it, op, num_of(nvx), num_of(nvy))), ok)
}

// --- calls from the evaluator

fn eval_args(it: *Interp, f: *Frame, first: u32, count: u32) -> ([]const Value, err) {
    let (l, le) = list.init[Value](it.a, usize(count) + 1usize)
    var out = l
    if le != ok { ret (zero, le) }
    var i = 0usize
    while i < usize(count) {
        let aid = f.prog.kids[usize(first) + i]
        let an = f.prog.nodes[usize(aid)]
        if an.kind == ast.N_SPREAD {
            let (sv, se) = eval(it, f, an.a)
            if se != ok { ret (zero, se) }
            let (vals, ie) = iterate_to_list(it, sv)
            if ie != ok { ret (zero, ie) }
            var k = 0usize
            while k < vals.len {
                try list.push[Value](&out, vals.items[k])
                k += 1usize
            }
        } else {
            let (v, ve) = eval(it, f, aid)
            if ve != ok { ret (zero, ve) }
            try list.push[Value](&out, v)
        }
        i += 1usize
    }
    ret (list.slice_const[Value](&out), ok)
}

fn describe_callee(f: *const Frame, id: u32) -> str {
    let n = f.prog.nodes[usize(id)]
    if n.kind == ast.N_IDENT { ret n.text }
    if n.kind == ast.N_MEMBER && (n.flags & ast.F_COMPUTED) == 0u16 { ret n.text }
    ret "expression"
}

// Evaluates a callee, answering the function and its `this`.
fn eval_callee(it: *Interp, f: *Frame, id: u32) -> (Value, Value, err) {
    let n = f.prog.nodes[usize(id)]
    if n.kind == ast.N_MEMBER {
        if f.prog.nodes[usize(n.a)].kind == ast.N_SUPER {
            let (sv, se) = eval_super_member(it, f, n)
            ret (sv, this_get(f), se)
        }
        let (base, be) = eval(it, f, n.a)
        if be != ok { ret (undefv(), undefv(), be) }
        if (n.flags & ast.F_OPTIONAL) != 0u16 && is_nullish(base) { ret (undefv(), undefv(), OptShort) }
        let (key, ke) = member_key_b(it, f, n, base)
        if ke != ok { ret (undefv(), undefv(), ke) }
        let (fv, fe) = get_value(it, base, key)
        ret (fv, base, fe)
    }
    if n.kind == ast.N_OPTCHAIN {
        let (fv2, this2, e2) = eval_callee(it, f, n.a)
        if e2 == OptShort { ret (undefv(), undefv(), ok) }
        ret (fv2, this2, e2)
    }
    if n.kind == ast.N_IDENT {
        let (holder, he) = resolve_scope(it, f, n.text)
        if he != ok { ret (undefv(), undefv(), he) }
        let (fv3, e3) = get_in_scope_s(it, holder, n.text, f.strict)
        if e3 != ok { ret (undefv(), undefv(), e3) }
        // A `with` object supplies `this` for names it owns.
        if holder != null_env() && holder.has_with { ret (fv3, obj_value(holder.with_obj), ok) }
        ret (fv3, undefv(), ok)
    }
    let (fv4, e4) = eval(it, f, id)
    ret (fv4, undefv(), e4)
}

error OptShort

// The reference `super.x` / `super[e]`: `this` is bound first, a computed key expression is evaluated, then the super base is read;
// the key itself is converted last (`super_key`), so a toString that changes the prototype chain cannot change the base.
fn super_ref(it: *Interp, f: *Frame, tn: ast.Node) -> (Value, Value, err) {
    if !f.has_home { ret (undefv(), undefv(), throw_syntax(it, "'super' keyword unexpected here")) }
    if !this_ready(f) { ret (undefv(), undefv(), throw_reference(it, "Must call super constructor in derived class before accessing 'this'")) }
    var kv = undefv()
    if (tn.flags & ast.F_COMPUTED) != 0u16 {
        let (v, e) = eval(it, f, tn.b)
        if e != ok { ret (undefv(), undefv(), e) }
        kv = v
    }
    if !f.home.has_proto { ret (null_value(), kv, ok) }
    ret (obj_value(f.home.proto), kv, ok)
}

fn super_key(it: *Interp, f: *Frame, tn: ast.Node, kv: Value) -> (Key, err) {
    if (tn.flags & ast.F_COMPUTED) != 0u16 {
        let (k, e) = to_property_key(it, kv)
        ret (k, e)
    }
    ret (key_of(tn.text), ok)
}

fn super_read(it: *Interp, f: *Frame, sbase: Value, key: Key) -> (Value, err) {
    if is_null(sbase) { ret (undefv(), throw_type(it, str_concat3(it, "Cannot read properties of null (reading '", describe_key(it, key), "')"))) }
    let (v, e) = get_prop(it, as_object(sbase), key, this_get(f))
    ret (v, e)
}

fn super_write(it: *Interp, f: *Frame, sbase: Value, key: Key, val: Value) -> err {
    if is_null(sbase) { ret throw_type(it, str_concat3(it, "Cannot set properties of null (setting '", describe_key(it, key), "')")) }
    let (done, e) = set_prop(it, as_object(sbase), key, val, this_get(f))
    if e != ok { ret e }
    if !done && f.strict { ret throw_type(it, str_concat3(it, "Cannot assign to read only property '", describe_key(it, key), "'")) }
    ret ok
}

fn eval_super_member(it: *Interp, f: *Frame, n: ast.Node) -> (Value, err) {
    let (sbase, kv, re) = super_ref(it, f, n)
    if re != ok { ret (undefv(), re) }
    let (key, ke) = super_key(it, f, n, kv)
    if ke != ok { ret (undefv(), ke) }
    let (v, e) = super_read(it, f, sbase, key)
    ret (v, e)
}

fn eval_call(it: *Interp, f: *Frame, n: ast.Node) -> (Value, err) {
    let (r, e) = eval_call_x(it, f, n, false)
    ret (r, e)
}

// The expression of a `return` statement: a call in tail position (through ?:, &&, ||, ?? and the comma operator) is deferred.
fn tail_eval(it: *Interp, f: *Frame, id: u32, tail: bool) -> (Value, err) {
    let n = f.prog.nodes[usize(id)]
    if tail {
        if n.kind == ast.N_CALL && (n.flags & ast.F_OPTIONAL) == 0u16 {
            let (cr, ce) = eval_call_x(it, f, n, true)
            ret (cr, ce)
        }
        if n.kind == ast.N_TAGGED {
            let (tr, te) = eval_tagged_x(it, f, n, true)
            ret (tr, te)
        }
        if n.kind == ast.N_COND {
            let (c, ce) = eval(it, f, n.a)
            if ce != ok { ret (undefv(), ce) }
            var pick = n.c
            if to_boolean(c) { pick = n.b }
            let (v, e) = tail_eval(it, f, pick, true)
            ret (v, e)
        }
        if n.kind == ast.N_LOGICAL {
            let (l, le) = eval(it, f, n.a)
            if le != ok { ret (undefv(), le) }
            if n.op == ast.O_AND {
                if !to_boolean(l) { ret (l, ok) }
            } else if n.op == ast.O_OR {
                if to_boolean(l) { ret (l, ok) }
            } else {
                if !is_nullish(l) { ret (l, ok) }
            }
            let (v2, e2) = tail_eval(it, f, n.b, true)
            ret (v2, e2)
        }
        if n.kind == ast.N_SEQ && n.b > 0u32 {
            var i = 0usize
            while i + 1usize < usize(n.b) {
                let (sv, se) = eval(it, f, f.prog.kids[usize(n.a) + i])
                if se != ok { ret (undefv(), se) }
                i += 1usize
            }
            let (v3, e3) = tail_eval(it, f, f.prog.kids[usize(n.a) + i], true)
            ret (v3, e3)
        }
    }
    let (v4, e4) = eval(it, f, id)
    ret (v4, e4)
}

fn eval_call_x(it: *Interp, f: *Frame, n: ast.Node, tail: bool) -> (Value, err) {
    let callee = f.prog.nodes[usize(n.a)]
    if callee.kind == ast.N_SUPER {
        // super(...): construct the parent with this frame's new.tgt.
        if !f.has_func { ret (undefv(), throw_syntax(it, "'super' keyword unexpected here")) }
        let ctor = f.func
        if !ctor.has_proto { ret (undefv(), throw_type(it, "Super constructor is not a constructor")) }
        let parent = obj_value(ctor.proto)
        let (args, ae) = eval_args(it, f, n.b, n.c)
        if ae != ok { ret (undefv(), ae) }
        if !is_constructor(parent) { ret (undefv(), throw_type(it, "Super constructor is not a constructor")) }
        let (r, re) = construct(it, parent, args, f.new_target)
        if re != ok { ret (undefv(), re) }
        if this_ready(f) { ret (undefv(), throw_reference(it, "Super constructor may only be called once")) }
        f.this_val = r
        f.has_this = true
        if f.this_cell != null_obj() {
            f.this_cell.this_val = r
            f.this_cell.num = 1.0f64
        }
        let fe = init_fields(it, ctor, as_object(r))
        if fe != ok { ret (undefv(), fe) }
        ret (r, ok)
    }
    let (fv, this_val, ce) = eval_callee(it, f, n.a)
    if ce != ok { ret (undefv(), ce) }
    if (n.flags & ast.F_OPTIONAL) != 0u16 && is_nullish(fv) { ret (undefv(), OptShort) }
    let (args2, ae2) = eval_args(it, f, n.b, n.c)
    if ae2 != ok { ret (undefv(), ae2) }
    if !is_callable(fv) { ret (undefv(), throw_type(it, str_concat(it, describe_callee(f, n.a), " is not a function"))) }
    // Direct eval sees the caller's scope.
    if (n.flags & ast.F_OPTIONAL) == 0u16 && callee.kind == ast.N_IDENT && str.eq(callee.text, "eval") && is_object(fv) && as_object(fv) == it.eval_fn {
        if args2.len == 0usize { ret (undefv(), ok) }
        let (r2, re2) = direct_eval(it, f, args2[0usize])
        ret (r2, re2)
    }
    let (r3, re3) = call_or_tail(it, fv, this_val, args2, tail)
    ret (r3, re3)
}

// Calls `fv`, or, in tail position, stashes a plain JS function for the caller's call_js loop to run.
fn call_or_tail(it: *Interp, fv: Value, this_val: Value, args: []const Value, tail: bool) -> (Value, err) {
    if tail && is_object(fv) {
        let tfo = as_object(fv)
        if tfo.class == C_FUNCTION && !tfo.has_native && (tfo.realm == it || tfo.realm == null_interp()) {
            it.tail_fn = fv
            it.tail_this = this_val
            it.tail_args = args
            it.tail_set = true
            ret (undefv(), ok)
        }
    }
    let (r, re) = call_function(it, fv, this_val, args)
    ret (r, re)
}

// --- the expression evaluator

fn tick(it: *Interp) -> err {
    it.steps += 1u64
    if it.step_limit != 0u64 && it.steps > it.step_limit { ret throw_range(it, "execution step limit exceeded") }
    ret ok
}

// How deeply the evaluator may recurse into one expression (a left-associative chain of a hundred thousand `+` is that deep in the
// tree): past it a RangeError is thrown, not a stack overflow. Measured on the 8 MB Linux debug stack, where each level costs
// about 7.6 KB: 1200 overflowed at about 1100 before the guard fired, so 500 leaves a 2x margin (D7901).
const MAX_EVAL_DEPTH: u32 = 500u32

fn eval(it: *Interp, f: *Frame, id: u32) -> (Value, err) {
    if it.eval_depth >= MAX_EVAL_DEPTH { ret (undefv(), throw_range(it, "Maximum call stack size exceeded")) }
    it.eval_depth += 1u32
    let (v, e) = eval_node(it, f, id)
    it.eval_depth -= 1u32
    ret (v, e)
}

fn eval_node(it: *Interp, f: *Frame, id: u32) -> (Value, err) {
    let n = f.prog.nodes[usize(id)]
    let k = n.kind
    if k == ast.N_NUM { ret (num_value(n.num), ok) }
    if k == ast.N_BIGINT {
        var digits = n.text
        if digits.len > 0usize && digits[digits.len - 1usize] == 110u8 { digits = digits[0usize..digits.len - 1usize] }
        var radix = 10u32
        if digits.len > 2usize && digits[0usize] == 48u8 {
            let p = digits[1usize]
            if p == 120u8 || p == 88u8 {
                radix = 16u32
                digits = digits[2usize..]
            } else if p == 111u8 || p == 79u8 {
                radix = 8u32
                digits = digits[2usize..]
            } else if p == 98u8 || p == 66u8 {
                radix = 2u32
                digits = digits[2usize..]
            }
        }
        var clean = digits
        var has_sep = false
        var si = 0usize
        while si < digits.len {
            if digits[si] == 95u8 { has_sep = true }
            si += 1usize
        }
        if has_sep {
            let (bb, be) = str.builder(it.a, digits.len)
            var b2 = bb
            var sj = 0usize
            while sj < digits.len {
                if digits[sj] != 95u8 { let pe = str.push_byte(&b2, digits[sj]) }
                sj += 1usize
            }
            clean = str.done(&b2)
        }
        let (bv, good, pe2) = bigint.parse_digits(it.a, clean, radix)
        if pe2 != ok || !good { ret (undefv(), throw_syntax(it, "Invalid BigInt literal")) }
        ret (big_value(bv), ok)
    }
    if k == ast.N_STR { ret (str_value(n.text), ok) }
    if k == ast.N_IDENT {
        if str.eq(n.text, "undefined") {
            // `undefined` is a non-writable global; skip the lookup unless shadowed.
            var e = f.env
            let z = null_env()
            var shadowed = false
            while e != z {
                let (at, found) = env_index(e, "undefined")
                if found { shadowed = true }
                e = e.parent
            }
            if !shadowed { ret (undefv(), ok) }
        }
        let (v, e2) = lookup_value(it, f, n.text)
        ret (v, e2)
    }
    if k == ast.N_THIS {
        if !this_ready(f) { ret (undefv(), throw_reference(it, "Must call super constructor in derived class before accessing 'this'")) }
        ret (this_get(f), ok)
    }
    if k == ast.N_NULL { ret (null_value(), ok) }
    if k == ast.N_TRUE { ret (bool_value(true), ok) }
    if k == ast.N_FALSE { ret (bool_value(false), ok) }
    try tick(it)
    if k == ast.N_MEMBER {
        if f.prog.nodes[usize(n.a)].kind == ast.N_SUPER {
            let (sv, se) = eval_super_member(it, f, n)
            ret (sv, se)
        }
        let (base, be) = eval(it, f, n.a)
        if be != ok { ret (undefv(), be) }
        if (n.flags & ast.F_OPTIONAL) != 0u16 && is_nullish(base) { ret (undefv(), OptShort) }
        let (key, ke) = member_key_b(it, f, n, base)
        if ke != ok { ret (undefv(), ke) }
        let (v2, ve) = get_value(it, base, key)
        ret (v2, ve)
    }
    if k == ast.N_CALL {
        let (rt2, re2) = eval_call(it, f, n)
        ret (rt2, re2)
    }
    if k == ast.N_ASSIGN {
        let (rt3, re3) = eval_assign(it, f, n)
        ret (rt3, re3)
    }
    if k == ast.N_BINARY {
        if n.op == ast.O_IN && f.prog.nodes[usize(n.a)].kind == ast.N_PRIVATE {
            let (rv, rve) = eval(it, f, n.b)
            if rve != ok { ret (undefv(), rve) }
            if !is_object(rv) { ret (undefv(), throw_type(it, "Cannot use 'in' operator to search for a private field in a non-object")) }
            let (sv, se) = lookup_value(it, f, str_concat(it, "#", f.prog.nodes[usize(n.a)].text))
            if se != ok { ret (undefv(), se) }
            switch sv {
            case .Sym as ps:
                let (pat, pfound) = index_of_prop(as_object(rv), key_of_symbol(ps))
                ret (bool_value(pfound), ok)
            default:
                ret (undefv(), throw_syntax(it, "Private field is not defined"))
            }
        }
        let (l, le) = eval(it, f, n.a)
        if le != ok { ret (undefv(), le) }
        let (r, re) = eval(it, f, n.b)
        if re != ok { ret (undefv(), re) }
        let (v3, e3) = binary_op(it, n.op, l, r)
        ret (v3, e3)
    }
    if k == ast.N_LOGICAL {
        let (l2, le2) = eval(it, f, n.a)
        if le2 != ok { ret (undefv(), le2) }
        if n.op == ast.O_AND {
            if !to_boolean(l2) { ret (l2, ok) }
        } else if n.op == ast.O_OR {
            if to_boolean(l2) { ret (l2, ok) }
        } else {
            if !is_nullish(l2) { ret (l2, ok) }
        }
        let (r2, re2) = eval(it, f, n.b)
        ret (r2, re2)
    }
    if k == ast.N_UNARY {
        let (rt4, re4) = eval_unary(it, f, n)
        ret (rt4, re4)
    }
    if k == ast.N_UPDATE {
        if f.prog.nodes[usize(n.a)].kind == ast.N_CALL {
            let (cv0, ce0) = eval(it, f, n.a)
            if ce0 != ok { ret (undefv(), ce0) }
            ret (undefv(), throw_reference(it, "Invalid assignment target"))
        }
        let (rt5, re5) = eval_update(it, f, n)
        ret (rt5, re5)
    }
    if k == ast.N_COND {
        let (c, ce) = eval(it, f, n.a)
        if ce != ok { ret (undefv(), ce) }
        if to_boolean(c) {
            let (v4, e4) = eval(it, f, n.b)
            ret (v4, e4)
        }
        let (v5, e5) = eval(it, f, n.c)
        ret (v5, e5)
    }
    if k == ast.N_ARRAY {
        let arr = new_array(it)
        reserve_elems(it, arr, usize(n.b))
        var i = 0usize
        while i < usize(n.b) {
            let eid = f.prog.kids[usize(n.a) + i]
            let en = f.prog.nodes[usize(eid)]
            i += 1usize
            if en.kind == ast.N_HOLE {
                try list.push[Value](&arr.elems, hole_value(it))
                arr.num = f64(arr.elems.len)
                continue
            }
            if en.kind == ast.N_SPREAD {
                let (sv2, se2) = eval(it, f, en.a)
                if se2 != ok { ret (undefv(), se2) }
                let (vals, ie) = iterate_to_list(it, sv2)
                if ie != ok { ret (undefv(), ie) }
                var j = 0usize
                while j < vals.len {
                    try array_push(it, arr, vals.items[j])
                    j += 1usize
                }
                continue
            }
            let (ev, ee) = eval(it, f, eid)
            if ee != ok { ret (undefv(), ee) }
            try array_push(it, arr, ev)
        }
        ret (obj_value(arr), ok)
    }
    if k == ast.N_OBJECT {
        let (rt6, re6) = eval_object(it, f, n)
        ret (rt6, re6)
    }
    if k == ast.N_FUNC {
        let (fo, fe) = make_function(it, f, id)
        if fe != ok { ret (undefv(), fe) }
        // A named function expression binds its own name in a scope of its own.
        if n.text.len > 0usize && (n.flags & ast.F_DECL) == 0u16 && (n.flags & ast.F_ARROW) == 0u16 && (n.flags & ast.F_METHOD) == 0u16 {
            let ne = new_env(it, f.env)
            try declare(it, ne, n.text, obj_value(fo), B_CONST)
            fo.env = ne
        }
        ret (obj_value(fo), ok)
    }
    if k == ast.N_CLASS {
        let (cv, ce2) = eval_class(it, f, n)
        ret (cv, ce2)
    }
    if k == ast.N_NEW {
        let (cv2, ce3) = eval(it, f, n.a)
        if ce3 != ok { ret (undefv(), ce3) }
        let (args, ae) = eval_args(it, f, n.b, n.c)
        if ae != ok { ret (undefv(), ae) }
        if !is_constructor(cv2) { ret (undefv(), throw_type(it, str_concat(it, describe_callee(f, n.a), " is not a constructor"))) }
        let (r3, re3) = construct(it, cv2, args, cv2)
        ret (r3, re3)
    }
    if k == ast.N_TEMPLATE {
        let (b0, be0) = str.builder(it.a, 64usize)
        if be0 != ok { ret (undefv(), throw_range(it, "out of memory")) }
        var parts: list.List[str] = zero
        let (pl, ple) = list.init[str](it.a, usize(n.b) * 2usize + 1usize)
        parts = pl
        var s = 0usize
        // Evaluate substitutions first (a builder must stay on top of the arena).
        while s < usize(n.b) {
            try list.push[str](&parts, f.prog.strs[usize(n.a) + s].cooked)
            if s < usize(n.d) {
                let (sv3, se3) = eval(it, f, f.prog.kids[usize(n.c) + s])
                if se3 != ok { ret (undefv(), se3) }
                if is_object(sv3) || is_symbol_value(sv3) {
                    let (ps, pse) = to_string(it, sv3)
                    if pse != ok { ret (undefv(), pse) }
                    try list.push[str](&parts, ps)
                } else {
                    let (ps2, pse2) = to_string(it, sv3)
                    if pse2 != ok { ret (undefv(), pse2) }
                    try list.push[str](&parts, ps2)
                }
            }
            s += 1usize
        }
        var total = 0usize
        var q = 0usize
        while q < parts.len {
            total += parts.items[q].len
            q += 1usize
        }
        let (b1, be1) = str.builder(it.a, total + 1usize)
        if be1 != ok { ret (undefv(), throw_range(it, "out of memory")) }
        var out = b1
        var r4 = 0usize
        while r4 < parts.len {
            let pe = str.push(&out, parts.items[r4])
            r4 += 1usize
        }
        ret (str_value(str.done(&out)), ok)
    }
    if k == ast.N_TAGGED {
        let (rt7, re7) = eval_tagged(it, f, n)
        ret (rt7, re7)
    }
    if k == ast.N_SEQ {
        var last = undefv()
        var i2 = 0usize
        while i2 < usize(n.b) {
            let (v6, e6) = eval(it, f, f.prog.kids[usize(n.a) + i2])
            if e6 != ok { ret (undefv(), e6) }
            last = v6
            i2 += 1usize
        }
        ret (last, ok)
    }
    if k == ast.N_OPTCHAIN {
        let (v7, e7) = eval(it, f, n.a)
        if e7 == OptShort { ret (undefv(), ok) }
        ret (v7, e7)
    }
    if k == ast.N_REGEX {
        it.rx_quiet = f.prog.internal
        let (rv, re4) = make_regexp(it, n.text, n.text2)
        it.rx_quiet = false
        ret (rv, re4)
    }
    if k == ast.N_SPREAD { ret (undefv(), throw_syntax(it, "unexpected spread")) }
    if k == ast.N_NEWTARGET {
        if !f.has_func && is_undefined(f.new_target) { ret (undefv(), ok) }
        ret (f.new_target, ok)
    }
    if k == ast.N_YIELD {
        var yv = undefv()
        if n.a != ast.NONE {
            let (ev, ee) = eval(it, f, n.a)
            if ee != ok { ret (undefv(), ee) }
            yv = ev
        }
        if (n.flags & ast.F_DELEGATE) != 0u16 {
            if f.has_gen && gen_state_of(f).kind == 2u8 {
                let (ar, are) = gen_yield_star_async(it, f, yv)
                ret (ar, are)
            }
            let (dr, de) = gen_yield_star(it, f, yv)
            ret (dr, de)
        }
        let (r5, re5) = gen_yield(it, f, yv)
        ret (r5, re5)
    }
    if k == ast.N_AWAIT {
        let (av, ae) = eval(it, f, n.a)
        if ae != ok { ret (undefv(), ae) }
        let (r6, re6) = await_value(it, f, av)
        ret (r6, re6)
    }
    if k == ast.N_IMPORT_CALL || k == ast.N_IMPORT_META {
        if !it.has_modules { ret (undefv(), throw_syntax(it, "modules are not supported here")) }
        if k == ast.N_IMPORT_META {
            let (mv, me) = it.module_hook(it, 2u8, undefv(), f.prog)
            ret (mv, me)
        }
        var spec = undefv()
        if n.c > 0u32 {
            let (sv, se) = eval(it, f, f.prog.kids[usize(n.b)])
            if se != ok { ret (undefv(), se) }
            spec = sv
        }
        var opts = undefv()
        if n.c > 1u32 {
            let (ov, oe) = eval(it, f, f.prog.kids[usize(n.b) + 1usize])
            if oe != ok { ret (undefv(), oe) }
            opts = ov
        }
        // The specifier is converted first, then the options are checked; either failing rejects the promise.
        let (specs, spe) = to_string(it, spec)
        if spe != ok {
            if spe != Throw { ret (undefv(), spe) }
            let (rp, rpe) = rejected_promise(it, it.thrown)
            ret (rp, rpe)
        }
        let (ty, ve) = check_import_options(it, opts)
        if ve != ok {
            if ve != Throw { ret (undefv(), ve) }
            let (rp2, rpe2) = rejected_promise(it, it.thrown)
            ret (rp2, rpe2)
        }
        var full_spec = specs
        if ty.len > 0usize { full_spec = str_concat3(it, specs, "\0", ty) }
        if n.a == 2u32 {
            // A source text module has no source phase representation.
            let (sp, spe2) = rejected_promise(it, make_error(it, it.protos.syntax_error, "The module has no source phase representation"))
            ret (sp, spe2)
        }
        var op = 1u8
        if n.a == 1u32 { op = 4u8 }
        let (iv, ie) = it.module_hook(it, op, str_value(full_spec), f.prog)
        ret (iv, ie)
    }
    if k == ast.N_PRIVATE { ret (undefv(), throw_syntax(it, "unexpected private name")) }
    if k == ast.N_SUPER { ret (undefv(), throw_syntax(it, "'super' keyword unexpected here")) }
    ret (undefv(), throw_syntax(it, "unsupported expression"))
}

fn rejected_promise(it: *Interp, reason: Value) -> (Value, err) {
    let (p, pe) = new_promise(it)
    if pe != ok { ret (undefv(), pe) }
    let re = promise_reject(it, p, reason)
    ret (obj_value(p), ok)
}

// The second argument of `import()`: undefined, or an object whose `with` is undefined or an object of string values.
fn check_import_options(it: *Interp, opts: Value) -> (str, err) {
    var kind = ""
    if is_undefined(opts) { ret (kind, ok) }
    if !is_object(opts) { ret ("", throw_type(it, "The second argument of import() must be an object")) }
    let (w, we) = get_value(it, opts, key_of("with"))
    if we != ok { ret ("", we) }
    if is_undefined(w) { ret (kind, ok) }
    if !is_object(w) { ret ("", throw_type(it, "The 'with' option of import() must be an object")) }
    let wo = as_object(w)
    let (keys, ke) = own_keys(it, wo)
    if ke != ok { ret ("", ke) }
    var i = 0usize
    while i < keys.len {
        let key = keys[i]
        i += 1usize
        if is_symbol_key(key) { continue }
        let (d, found) = get_own(it, wo, key)
        if !found || (d.flags & P_ENUMERABLE) == 0u8 { continue }
        let (v, ve) = get_prop(it, wo, key, w)
        if ve != ok { ret ("", ve) }
        if !is_string(v) { ret ("", throw_type(it, "Import attribute values must be strings")) }
        if !is_symbol_key(key) && str.eq(key.name, "type") { kind = value_str(v) }
    }
    ret (kind, ok)
}

fn is_symbol_value(v: Value) -> bool {
    switch v {
    case .Sym as s:
        ret true
    default:
        ret false
    }
}

// Builds a RegExp object through the realm's intrinsic constructor, never through the
// user-reassignable global `RegExp` binding.
fn make_regexp(it: *Interp, pattern: str, flags: str) -> (Value, err) {
    let ctor = obj_value(it.regexp_ctor)
    let (r, re) = construct(it, ctor, two_args(it, str_value(pattern), str_value(flags)), ctor)
    ret (r, re)
}

fn eval_tagged(it: *Interp, f: *Frame, n: ast.Node) -> (Value, err) {
    let (r, e) = eval_tagged_x(it, f, n, false)
    ret (r, e)
}

fn eval_tagged_x(it: *Interp, f: *Frame, n: ast.Node, tail: bool) -> (Value, err) {
    let tn = f.prog.nodes[usize(n.b)]
    let (fv, this_val, fe) = eval_callee(it, f, n.a)
    if fe != ok { ret (undefv(), fe) }
    // The strings array (cooked) with a frozen `raw` array, one per call site.
    var cached = false
    var strings = null_obj()
    if it.tmpl_init {
        var ci = 0usize
        while ci < it.tmpl_sites.len && !cached {
            if mem.address_of(it.tmpl_sites.items[ci].prog) == mem.address_of(f.prog) && it.tmpl_sites.items[ci].node == n.b {
                strings = it.tmpl_sites.items[ci].obj
                cached = true
            }
            ci += 1usize
        }
    }
    if !cached {
        strings = new_array(it)
        let raw = new_array(it)
        var s = 0usize
        while s < usize(tn.b) {
            let ts = f.prog.strs[usize(tn.a) + s]
            if ts.valid { try array_push(it, strings, str_value(ts.cooked)) } else { try array_push(it, strings, undefv()) }
            try array_push(it, raw, str_value(ts.raw))
            s += 1usize
        }
        try define_data(it, strings, key_of("raw"), obj_value(raw), 0u8)
        freeze_object(it, raw)
        freeze_object(it, strings)
        if !it.tmpl_init {
            let (tl, tle) = list.init[TemplateSite](it.a, 16usize)
            it.tmpl_sites = tl
            it.tmpl_init = true
        }
        let site_pushed = list.push[TemplateSite](&it.tmpl_sites, TemplateSite { prog: f.prog, node: n.b, obj: strings })
    }
    let (l, le) = list.init[Value](it.a, usize(tn.d) + 1usize)
    var args = l
    if le != ok { ret (undefv(), le) }
    try list.push[Value](&args, obj_value(strings))
    var e = 0usize
    while e < usize(tn.d) {
        let (v, ve) = eval(it, f, f.prog.kids[usize(tn.c) + e])
        if ve != ok { ret (undefv(), ve) }
        try list.push[Value](&args, v)
        e += 1usize
    }
    if !is_callable(fv) { ret (undefv(), throw_type(it, "tag is not a function")) }
    let (r, re) = call_or_tail(it, fv, this_val, list.slice_const[Value](&args), tail)
    ret (r, re)
}

fn freeze_object(it: *Interp, o: *Obj) {
    if o.class == C_ARRAY || o.class == C_ARGUMENTS { let m = materialize_elements(it, o) }
    var i = 0usize
    while i < o.props.len {
        o.props.items[i].flags = o.props.items[i].flags & (255u8 - P_CONFIGURABLE)
        if (o.props.items[i].flags & P_ACCESSOR) == 0u8 { o.props.items[i].flags = o.props.items[i].flags & (255u8 - P_WRITABLE) }
        i += 1usize
    }
    o.extensible = false
    if o.class == C_ARRAY { o.text = "1" }
}

fn eval_unary(it: *Interp, f: *Frame, n: ast.Node) -> (Value, err) {
    if n.op == ast.O_TYPEOF {
        let an = f.prog.nodes[usize(n.a)]
        if an.kind == ast.N_IDENT {
            // `typeof undeclared` is "undefined" rather than a ReferenceError.
            let (holder, he) = resolve_scope(it, f, an.text)
            if he != ok { ret (undefv(), he) }
            if holder == null_env() && !has_property(it, it.global, key_of(an.text)) { ret (str_value("undefined"), ok) }
            let (v, e) = get_in_scope(it, holder, an.text)
            if e != ok { ret (undefv(), e) }
            ret (str_value(type_of(v)), ok)
        }
        let (v2, e2) = eval(it, f, n.a)
        if e2 != ok { ret (undefv(), e2) }
        ret (str_value(type_of(v2)), ok)
    }
    if n.op == ast.O_DELETE {
        let an2 = f.prog.nodes[usize(n.a)]
        if an2.kind == ast.N_MEMBER {
            if f.prog.nodes[usize(an2.a)].kind == ast.N_SUPER {
                // `delete super.x` evaluates the reference (this, key expression) and then always fails.
                let (dsb, dskv, dsre) = super_ref(it, f, an2)
                if dsre != ok { ret (undefv(), dsre) }
                ret (undefv(), throw_reference(it, "Unsupported reference to 'super'"))
            }
            let (base, be) = eval(it, f, an2.a)
            if be != ok { ret (undefv(), be) }
            let (key, ke) = member_key(it, f, an2)
            if ke != ok { ret (undefv(), ke) }
            let (bo, oe) = to_object(it, base)
            if oe != ok { ret (undefv(), oe) }
            let (done, dpe) = delete_prop_e(it, bo, key)
            if dpe != ok { ret (undefv(), dpe) }
            if !done && f.strict { ret (undefv(), throw_type(it, "Cannot delete property")) }
            ret (bool_value(done), ok)
        }
        if an2.kind == ast.N_OPTCHAIN && f.prog.nodes[usize(an2.a)].kind == ast.N_MEMBER && f.prog.nodes[usize(f.prog.nodes[usize(an2.a)].a)].kind != ast.N_SUPER {
            let mn = f.prog.nodes[usize(an2.a)]
            let (obase, obe) = eval(it, f, mn.a)
            if obe == OptShort { ret (bool_value(true), ok) }
            if obe != ok { ret (undefv(), obe) }
            if (mn.flags & ast.F_OPTIONAL) != 0u16 && is_nullish(obase) { ret (bool_value(true), ok) }
            let (okey, oke) = member_key(it, f, mn)
            if oke != ok { ret (undefv(), oke) }
            let (obo, ooe) = to_object(it, obase)
            if ooe != ok { ret (undefv(), ooe) }
            let (odone, odpe) = delete_prop_e(it, obo, okey)
            if odpe != ok { ret (undefv(), odpe) }
            if !odone && f.strict { ret (undefv(), throw_type(it, "Cannot delete property")) }
            ret (bool_value(odone), ok)
        }
        if an2.kind == ast.N_OPTCHAIN {
            let (r, re) = eval(it, f, n.a)
            if re == OptShort { ret (bool_value(true), ok) }
            ret (bool_value(true), re)
        }
        if an2.kind == ast.N_IDENT {
            // Variables are not deletable; properties of a `with` object and of the global object are.
            let (holder, he) = resolve_scope(it, f, an2.text)
            if he != ok { ret (undefv(), he) }
            if holder != null_env() {
                if holder.has_with { ret (bool_value(delete_prop(it, holder.with_obj, key_of(an2.text))), ok) }
                let (dat, dfound) = env_index(holder, an2.text)
                if dfound && (holder.vars.items[dat].flags & B_DELETABLE) != 0u8 {
                    // The binding goes away: its name no longer matches anything.
                    holder.vars.items[dat].name = ""
                    ret (bool_value(true), ok)
                }
                ret (bool_value(false), ok)
            }
            let done2 = delete_prop(it, it.global, key_of(an2.text))
            ret (bool_value(done2), ok)
        }
        let (v3, e4) = eval(it, f, n.a)
        if e4 != ok { ret (undefv(), e4) }
        ret (bool_value(true), ok)
    }
    let (v4, e5) = eval(it, f, n.a)
    if e5 != ok { ret (undefv(), e5) }
    if n.op == ast.O_NOT { ret (bool_value(!to_boolean(v4)), ok) }
    if n.op == ast.O_VOID { ret (undefv(), ok) }
    if n.op == ast.O_PLUS {
        let (pnum, pne) = to_number(it, v4)
        if pne != ok { ret (undefv(), pne) }
        ret (num_value(pnum), ok)
    }
    let (nv, ne) = to_numeric(it, v4)
    if ne != ok { ret (undefv(), ne) }
    if is_bigint(nv) {
        if n.op == ast.O_NEG { ret (big_value(bigint.negate(big_of(nv))), ok) }
        if n.op == ast.O_BITNOT {
            let (bn2, bne2) = bigint.bit_not(it.a, big_of(nv))
            if bne2 != ok { ret (undefv(), big_error(it, bne2)) }
            ret (big_value(bn2), ok)
        }
        ret (undefv(), ok)
    }
    let num = num_of(nv)
    if n.op == ast.O_NEG { ret (num_value(-num), ok) }
    if n.op == ast.O_BITNOT { ret (num_value(f64(~to_int32_value(num))), ok) }
    ret (undefv(), ok)
}

// ToNumeric(old) and that value plus `delta` (a Number or a BigInt, as `old` is).
fn bump_numeric(it: *Interp, old: Value, delta: f64) -> (Value, Value, err) {
    let (numv, ne) = to_numeric(it, old)
    if ne != ok { ret (undefv(), undefv(), ne) }
    if is_bigint(numv) {
        let (one, ioe) = bigint.from_i64(it.a, i64(delta))
        if ioe != ok { ret (undefv(), undefv(), big_error(it, ioe)) }
        let (nb, nbe) = bigint.add(it.a, big_of(numv), one)
        if nbe != ok { ret (undefv(), undefv(), big_error(it, nbe)) }
        ret (numv, big_value(nb), ok)
    }
    ret (numv, num_value(num_of(numv) + delta), ok)
}

// Reads the current value of an assignment tgt and answers a closure-free writer: (value, base, key).
fn eval_update(it: *Interp, f: *Frame, n: ast.Node) -> (Value, err) {
    let tn = f.prog.nodes[usize(n.a)]
    var delta = 1.0f64
    if n.op == ast.O_DEC { delta = -1.0f64 }
    let prefix = (n.flags & ast.F_PREFIX) != 0u16
    if tn.kind == ast.N_IDENT {
        let (holder, he) = resolve_scope(it, f, tn.text)
        if he != ok { ret (undefv(), he) }
        let (old, oe) = get_in_scope_s(it, holder, tn.text, f.strict)
        if oe != ok { ret (undefv(), oe) }
        let (numv, ne) = to_numeric(it, old)
        if ne != ok { ret (undefv(), ne) }
        if is_bigint(numv) {
            let (one, ioe) = bigint.from_i64(it.a, i64(delta))
            if ioe != ok { ret (undefv(), big_error(it, ioe)) }
            let (nb, nbe) = bigint.add(it.a, big_of(numv), one)
            if nbe != ok { ret (undefv(), big_error(it, nbe)) }
            let aeb = put_in_scope(it, f, holder, tn.text, big_value(nb))
            if aeb != ok { ret (undefv(), aeb) }
            if prefix { ret (big_value(nb), ok) }
            ret (numv, ok)
        }
        let num = num_of(numv)
        let nv = num + delta
        let ae = put_in_scope(it, f, holder, tn.text, num_value(nv))
        if ae != ok { ret (undefv(), ae) }
        if prefix { ret (num_value(nv), ok) }
        ret (num_value(num), ok)
    }
    if tn.kind == ast.N_MEMBER {
        var base = f.this_val
        var key = key_of("")
        var is_super = false
        var sbase = undefv()
        if f.prog.nodes[usize(tn.a)].kind == ast.N_SUPER {
            is_super = true
            let (sb, skv, sre) = super_ref(it, f, tn)
            if sre != ok { ret (undefv(), sre) }
            sbase = sb
            let (kk, kke) = super_key(it, f, tn, skv)
            if kke != ok { ret (undefv(), kke) }
            key = kk
        } else {
            let (b, be) = eval(it, f, tn.a)
            if be != ok { ret (undefv(), be) }
            base = b
            let (k2, ke) = member_key_b(it, f, tn, base)
            if ke != ok { ret (undefv(), ke) }
            key = k2
        }
        var old2 = undefv()
        if is_super {
            let (ov, oe3) = super_read(it, f, sbase, key)
            if oe3 != ok { ret (undefv(), oe3) }
            old2 = ov
        } else {
            let (ov2, oe2) = get_value(it, base, key)
            if oe2 != ok { ret (undefv(), oe2) }
            old2 = ov2
        }
        let (oldn, newn, bne) = bump_numeric(it, old2, delta)
        if bne != ok { ret (undefv(), bne) }
        var pe = ok
        if is_super { pe = super_write(it, f, sbase, key, newn) } else { pe = put(it, base, key, newn, f.strict) }
        if pe != ok { ret (undefv(), pe) }
        if prefix { ret (newn, ok) }
        ret (oldn, ok)
    }
    ret (undefv(), throw_syntax(it, "Invalid left-hand side expression in postfix operation"))
}

fn eval_assign(it: *Interp, f: *Frame, n: ast.Node) -> (Value, err) {
    let tn = f.prog.nodes[usize(n.a)]
    if tn.kind == ast.N_CALL {
        // Web compatibility: the call runs, then the assignment is a ReferenceError.
        let (cv0, ce0) = eval(it, f, n.a)
        if ce0 != ok { ret (undefv(), ce0) }
        ret (undefv(), throw_reference(it, "Invalid assignment target"))
    }
    let logical = (n.flags & ast.F_OPTIONAL) != 0u16
    if n.op == ast.O_ASSIGN && !logical {
        if tn.kind == ast.N_IDENT {
            let (holder, he) = resolve_scope(it, f, tn.text)
            if he != ok { ret (undefv(), he) }
            // An unresolvable reference in strict code stays unresolvable even if the right-hand side creates the global.
            let unresolved = holder == null_env() && !has_property(it, it.global, key_of(tn.text))
            let (v, e) = eval_named(it, f, n.b, target_name(f, n.a))
            if e != ok { ret (undefv(), e) }
            if unresolved && f.strict { ret (undefv(), throw_reference(it, str_concat(it, tn.text, " is not defined"))) }
            let ae = put_in_scope(it, f, holder, tn.text, v)
            if ae != ok { ret (undefv(), ae) }
            ret (v, ok)
        }
        if tn.kind == ast.N_MEMBER {
            var base = f.this_val
            var key = key_of("")
            if f.prog.nodes[usize(tn.a)].kind == ast.N_SUPER {
                let (sb, skv, sre) = super_ref(it, f, tn)
                if sre != ok { ret (undefv(), sre) }
                let (sv2, se2) = eval(it, f, n.b)
                if se2 != ok { ret (undefv(), se2) }
                let (kk, kke) = super_key(it, f, tn, skv)
                if kke != ok { ret (undefv(), kke) }
                let spe = super_write(it, f, sb, kk, sv2)
                if spe != ok { ret (undefv(), spe) }
                ret (sv2, ok)
            } else {
                let (b, be) = eval(it, f, tn.a)
                if be != ok { ret (undefv(), be) }
                base = b
                // A computed key is converted only after the right-hand side ran (and the base was checked).
                if (tn.flags & ast.F_COMPUTED) != 0u16 {
                    let (kraw, kre) = eval(it, f, tn.b)
                    if kre != ok { ret (undefv(), kre) }
                    let (rv, rve) = eval(it, f, n.b)
                    if rve != ok { ret (undefv(), rve) }
                    if is_nullish(base) { ret (undefv(), throw_type(it, "Cannot set properties of null or undefined")) }
                    let (kk3, kke3) = to_property_key(it, kraw)
                    if kke3 != ok { ret (undefv(), kke3) }
                    let pe3 = put(it, base, kk3, rv, f.strict)
                    if pe3 != ok { ret (undefv(), pe3) }
                    ret (rv, ok)
                }
                let (k2, ke) = member_key(it, f, tn)
                if ke != ok { ret (undefv(), ke) }
                key = k2
            }
            let (v2, e2) = eval(it, f, n.b)
            if e2 != ok { ret (undefv(), e2) }
            let pe = put(it, base, key, v2, f.strict)
            if pe != ok { ret (undefv(), pe) }
            ret (v2, ok)
        }
        if tn.kind == ast.N_ARRAY || tn.kind == ast.N_OBJECT {
            let (v3, e3) = eval(it, f, n.b)
            if e3 != ok { ret (undefv(), e3) }
            let be2 = bind_pattern(it, f, n.a, v3, 0u8)
            if be2 != ok { ret (undefv(), be2) }
            ret (v3, ok)
        }
        ret (undefv(), throw_syntax(it, "Invalid left-hand side in assignment"))
    }
    // Compound and logical assignment: read, combine, write.
    if tn.kind == ast.N_IDENT {
        let (holder, he) = resolve_scope(it, f, tn.text)
        if he != ok { ret (undefv(), he) }
        let (old, oe) = get_in_scope_s(it, holder, tn.text, f.strict)
        if oe != ok { ret (undefv(), oe) }
        if logical {
            if n.op == ast.O_AND && !to_boolean(old) { ret (old, ok) }
            if n.op == ast.O_OR && to_boolean(old) { ret (old, ok) }
            if n.op == ast.O_NULLISH && !is_nullish(old) { ret (old, ok) }
            let (rv, re) = eval_named(it, f, n.b, target_name(f, n.a))
            if re != ok { ret (undefv(), re) }
            let ae2 = put_in_scope(it, f, holder, tn.text, rv)
            if ae2 != ok { ret (undefv(), ae2) }
            ret (rv, ok)
        }
        let (rhs, rhe) = eval(it, f, n.b)
        if rhe != ok { ret (undefv(), rhe) }
        let (res, ce) = binary_op(it, n.op, old, rhs)
        if ce != ok { ret (undefv(), ce) }
        let ae3 = put_in_scope(it, f, holder, tn.text, res)
        if ae3 != ok { ret (undefv(), ae3) }
        ret (res, ok)
    }
    if tn.kind == ast.N_MEMBER {
        var base = f.this_val
        var key = key_of("")
        var is_super = false
        var sbase = undefv()
        if f.prog.nodes[usize(tn.a)].kind == ast.N_SUPER {
            is_super = true
            let (sb, skv, sre) = super_ref(it, f, tn)
            if sre != ok { ret (undefv(), sre) }
            sbase = sb
            let (kk2, kke2) = super_key(it, f, tn, skv)
            if kke2 != ok { ret (undefv(), kke2) }
            key = kk2
        } else {
            let (b2, be3) = eval(it, f, tn.a)
            if be3 != ok { ret (undefv(), be3) }
            base = b2
            let (k3, ke3) = member_key_b(it, f, tn, base)
            if ke3 != ok { ret (undefv(), ke3) }
            key = k3
        }
        var old2 = undefv()
        if is_super {
            let (ov, oe3) = super_read(it, f, sbase, key)
            if oe3 != ok { ret (undefv(), oe3) }
            old2 = ov
        } else {
            let (ov2, oe2) = get_value(it, base, key)
            if oe2 != ok { ret (undefv(), oe2) }
            old2 = ov2
        }
        if logical {
            if n.op == ast.O_AND && !to_boolean(old2) { ret (old2, ok) }
            if n.op == ast.O_OR && to_boolean(old2) { ret (old2, ok) }
            if n.op == ast.O_NULLISH && !is_nullish(old2) { ret (old2, ok) }
            let (rv2, re2) = eval(it, f, n.b)
            if re2 != ok { ret (undefv(), re2) }
            var pe2 = ok
            if is_super { pe2 = super_write(it, f, sbase, key, rv2) } else { pe2 = put(it, base, key, rv2, f.strict) }
            if pe2 != ok { ret (undefv(), pe2) }
            ret (rv2, ok)
        }
        let (rhs2, rhe2) = eval(it, f, n.b)
        if rhe2 != ok { ret (undefv(), rhe2) }
        let (res2, ce2) = binary_op(it, n.op, old2, rhs2)
        if ce2 != ok { ret (undefv(), ce2) }
        var pe3 = ok
        if is_super { pe3 = super_write(it, f, sbase, key, res2) } else { pe3 = put(it, base, key, res2, f.strict) }
        if pe3 != ok { ret (undefv(), pe3) }
        ret (res2, ok)
    }
    ret (undefv(), throw_syntax(it, "Invalid left-hand side in assignment"))
}

fn eval_object(it: *Interp, f: *Frame, n: ast.Node) -> (Value, err) {
    let o = new_plain(it)
    if n.b <= 64u32 { reserve_props(it, o, usize(n.b)) }
    var i = 0usize
    while i < usize(n.b) {
        let pid = f.prog.kids[usize(n.a) + i]
        let pn = f.prog.nodes[usize(pid)]
        i += 1usize
        if pn.op == ast.M_SPREAD {
            let (sv, se) = eval(it, f, pn.b)
            if se != ok { ret (undefv(), se) }
            let ce = copy_data_properties(it, o, sv, zero_keys())
            if ce != ok { ret (undefv(), ce) }
            continue
        }
        var key = key_of("")
        if (pn.flags & ast.F_COMPUTED) != 0u16 {
            let (kv, kve) = eval(it, f, pn.a)
            if kve != ok { ret (undefv(), kve) }
            let (k2, k2e) = to_property_key(it, kv)
            if k2e != ok { ret (undefv(), k2e) }
            key = k2
        } else {
            let kn = f.prog.nodes[usize(pn.a)]
            if kn.kind == ast.N_NUM { key = key_of(number_to_string(it.a, kn.num)) } else { key = key_of(kn.text) }
        }
        if pn.op == ast.M_INIT {
            let is_proto_setter = (pn.flags & ast.F_COMPUTED) == 0u16 && (pn.flags & ast.F_SHORTHAND) == 0u16 && !is_symbol_key(key) && str.eq(key.name, "__proto__")
            var nm = key_name_for_function(it, key)
            if is_proto_setter { nm = "" }
            let (v, ve) = eval_named(it, f, pn.b, nm)
            if ve != ok { ret (undefv(), ve) }
            // `__proto__: value` sets the prototype.
            if is_proto_setter {
                if is_object(v) {
                    o.proto = as_object(v)
                    o.has_proto = true
                } else if is_null(v) {
                    o.has_proto = false
                    o.proto = null_obj()
                }
                continue
            }
            let (done, de) = define_own(it, o, key, data_desc(v, P_DEFAULT))
            if de != ok { ret (undefv(), de) }
            continue
        }
        // Methods and accessors.
        let (fo, fe) = make_function(it, f, pn.b)
        if fe != ok { ret (undefv(), fe) }
        fo.home = o
        fo.has_home = true
        if pn.op == ast.M_METHOD {
            set_function_name(it, obj_value(fo), key_name_for_function(it, key))
            let (done2, de2) = define_own(it, o, key, data_desc(obj_value(fo), P_DEFAULT))
            if de2 != ok { ret (undefv(), de2) }
        } else {
            var prefix = "get "
            if pn.op == ast.M_SET { prefix = "set " }
            force_function_name(it, fo, str_concat(it, prefix, key_name_for_function(it, key)))
            var d = empty_desc()
            d.has_enumerable = true
            d.enumerable = true
            d.has_configurable = true
            d.configurable = true
            if pn.op == ast.M_GET {
                d.has_get = true
                d.getter = obj_value(fo)
            } else {
                d.has_set = true
                d.setter = obj_value(fo)
            }
            let (done3, de3) = define_own(it, o, key, d)
            if de3 != ok { ret (undefv(), de3) }
        }
    }
    ret (obj_value(o), ok)
}

fn zero_keys() -> []const Key {
    var none: []const Key = zero
    ret none
}

fn key_name_for_function(it: *Interp, key: Key) -> str {
    if is_symbol_key(key) && key.sym.private { ret str_concat(it, "#", key.sym.description) }
    if is_symbol_key(key) {
        if key.sym.has_description { ret str_concat3(it, "[", key.sym.description, "]") }
        ret ""
    }
    ret key.name
}

// CopyDataProperties (object spread and rest).
fn copy_data_properties(it: *Interp, tgt: *Obj, source: Value, excluded: []const Key) -> err {
    if is_nullish(source) { ret ok }
    let (src, se) = to_object(it, source)
    if se != ok { ret se }
    let (keys, ke) = own_keys(it, src)
    if ke != ok { ret ke }
    var i = 0usize
    while i < keys.len {
        var skip = false
        var j = 0usize
        while j < excluded.len {
            if keys_equal(excluded[j], keys[i]) { skip = true }
            j += 1usize
        }
        if !skip {
            let (p, found) = get_own(it, src, keys[i])
            if found && (p.flags & P_ENUMERABLE) != 0u8 {
                let (v, ve) = get_prop(it, src, keys[i], obj_value(src))
                if ve != ok { ret ve }
                let (done, de) = define_own(it, tgt, keys[i], data_desc(v, P_DEFAULT))
                if de != ok { ret de }
            }
        }
        i += 1usize
    }
    ret ok
}

// --- classes

fn eval_class(it: *Interp, f: *Frame, n: ast.Node) -> (Value, err) {
    let class_env = new_env(it, f.env)
    let saved_env = f.env
    let saved_strict = f.strict
    f.env = class_env
    f.strict = true
    // Private names of this class.
    var m = 0usize
    while m < usize(n.c) {
        let mem_node = f.prog.nodes[usize(f.prog.kids[usize(n.b) + m])]
        if mem_node.op != ast.M_STATIC_BLOCK {
            let kn = f.prog.nodes[usize(mem_node.a)]
            if kn.kind == ast.N_PRIVATE {
                let (pn, found) = env_index(class_env, str_concat(it, "#", kn.text))
                if !found {
                    let sym = new_symbol(it, kn.text, true)
                    sym.private = true
                    let de = declare(it, class_env, str_concat(it, "#", kn.text), Value { Sym: sym }, 0u8)
                    if de != ok {
                        f.env = saved_env
                        f.strict = saved_strict
                        ret (undefv(), de)
                    }
                }
            }
        }
        m += 1usize
    }
    let hint = it.class_hint
    it.class_hint = ""
    let (r, re) = eval_class_body(it, f, n, class_env, hint)
    f.env = saved_env
    f.strict = saved_strict
    ret (r, re)
}

fn eval_class_body(it: *Interp, f: *Frame, n: ast.Node, class_env: *Env, hint: str) -> (Value, err) {
    // The class's own name binding is in its temporal dead zone while `extends` is evaluated.
    if n.text.len > 0usize && !str.eq(n.text, "*default*") { try declare(it, class_env, n.text, undefv(), B_CONST | B_TDZ) }
    let (class_decos, cde) = eval_decorator_list(it, f, n)
    if cde != ok { ret (undefv(), cde) }
    let meta = new_obj(it, C_OBJECT, null_obj())
    meta.has_proto = false
    let inst_inits = new_array(it)
    let static_inits = new_array(it)
    let class_inits = new_array(it)
    var proto_parent = it.protos.object
    var ctor_parent = it.protos.function
    var has_proto_parent = true
    if n.a != ast.NONE {
        let (sv, se) = eval(it, f, n.a)
        if se != ok { ret (undefv(), se) }
        if is_null(sv) {
            has_proto_parent = false
            proto_parent = null_obj()
        } else {
            if !is_constructor(sv) { ret (undefv(), throw_type(it, "Class extends value is not a constructor or null")) }
            let so = as_object(sv)
            let (pp, ppe) = get_prop(it, so, key_of("prototype"), sv)
            if ppe != ok { ret (undefv(), ppe) }
            if is_object(pp) {
                proto_parent = as_object(pp)
            } else if is_null(pp) {
                has_proto_parent = false
                proto_parent = null_obj()
            } else {
                ret (undefv(), throw_type(it, "Class extends value does not have valid prototype property"))
            }
            ctor_parent = so
        }
    }
    let proto = new_obj(it, C_OBJECT, proto_parent)
    if !has_proto_parent {
        proto.has_proto = false
        proto.proto = null_obj()
    }
    // The constructor: the `constructor` method or a synthesised default.
    var ctor_node = ast.NONE
    var i = 0usize
    while i < usize(n.c) {
        let mem_id = f.prog.kids[usize(n.b) + i]
        let mn = f.prog.nodes[usize(mem_id)]
        if mn.op == ast.M_METHOD && (mn.flags & ast.F_STATIC) == 0u16 && (mn.flags & ast.F_COMPUTED) == 0u16 {
            let kn = f.prog.nodes[usize(mn.a)]
            if kn.kind == ast.N_STR && str.eq(kn.text, "constructor") { ctor_node = mn.b }
        }
        i += 1usize
    }
    var ctor: *Obj = null_obj()
    if ctor_node != ast.NONE {
        let (co, ce) = make_function(it, f, ctor_node)
        if ce != ok { ret (undefv(), ce) }
        ctor = co
    } else {
        ctor = new_obj(it, C_FUNCTION, it.protos.function)
        ctor.prog = f.prog
        ctor.node = ast.NONE
        ctor.env = f.env
        mark_captured(f.env)
        ctor.native = default_constructor
        ctor.has_native = true
        let de = define_data(it, ctor, key_of("length"), num_value(0.0f64), P_CONFIGURABLE)
    }
    ctor.ctor_kind = K_BASE
    if n.a != ast.NONE { ctor.ctor_kind = K_DERIVED }
    ctor.num = 1.0f64
    ctor.text = n.text2
    ctor.proto = ctor_parent
    ctor.has_proto = true
    ctor.home = proto
    ctor.has_home = true
    var name = n.text
    if str.eq(n.text, "*default*") { name = "default" }
    if name.len == 0usize { name = hint }
    try define_data(it, ctor, key_of("name"), str_value(name), P_CONFIGURABLE)
    try define_data(it, ctor, key_of("prototype"), obj_value(proto), 0u8)
    try define_data(it, proto, key_of("constructor"), obj_value(ctor), P_HIDDEN)
    // Members.
    let (field_list, fle) = list.init[Value](it.a, 4usize)
    var fields = field_list
    let static_fields = new_array(it)
    let (pm_list, pme) = list.init[Value](it.a, 4usize)
    var pmeths_list = pm_list
    var j = 0usize
    while j < usize(n.c) {
        let mem_id2 = f.prog.kids[usize(n.b) + j]
        let mn2 = f.prog.nodes[usize(mem_id2)]
        j += 1usize
        let is_static = (mn2.flags & ast.F_STATIC) != 0u16
        let tgt = ctor
        if mn2.op == ast.M_STATIC_BLOCK {
            let (sbf, sbe) = make_function(it, f, mn2.b)
            if sbe != ok { ret (undefv(), sbe) }
            sbf.home = ctor
            sbf.has_home = true
            let sbe2 = array_push(it, static_fields, obj_value(sbf))
            continue
        }
        let (edecos, ede) = eval_decorator_list(it, f, mn2)
        if ede != ok { ret (undefv(), ede) }
        var key = key_of("")
        let kn2 = f.prog.nodes[usize(mn2.a)]
        if (mn2.flags & ast.F_COMPUTED) != 0u16 {
            let (kv, kve) = eval(it, f, mn2.a)
            if kve != ok { ret (undefv(), kve) }
            let (k2, k2e) = to_property_key(it, kv)
            if k2e != ok { ret (undefv(), k2e) }
            key = k2
        } else if kn2.kind == ast.N_PRIVATE {
            let (sv2, sve) = lookup_value(it, f, str_concat(it, "#", kn2.text))
            if sve != ok { ret (undefv(), sve) }
            switch sv2 {
            case .Sym as ps:
                key = key_of_symbol(ps)
            default:
                key = key_of("")
            }
        } else if kn2.kind == ast.N_NUM {
            key = key_of(number_to_string(it.a, kn2.num))
        } else {
            key = key_of(kn2.text)
        }
        var holder = proto
        if is_static { holder = ctor }
        let priv_el = (mn2.flags & ast.F_COMPUTED) == 0u16 && kn2.kind == ast.N_PRIVATE
        var name_v = key_to_value(key)
        if priv_el { name_v = str_value(str_concat(it, "#", kn2.text)) }
        var el_inits = inst_inits
        if is_static { el_inits = static_inits }
        if mn2.op == ast.M_FIELD {
            // Instance fields are initialised per instance; static ones now.
            var init_fn = undefv()
            if mn2.b != ast.NONE {
                let (ff, ffe) = make_function(it, f, mn2.b)
                if ffe != ok { ret (undefv(), ffe) }
                ff.home = holder
                ff.has_home = true
                ff.text = key_name_for_function(it, key)
                init_fn = obj_value(ff)
            }
            var entry_key = key
            if edecos.elems.len > 0usize && mn2.c != 1u32 {
                let (nif, nife) = apply_field_decorators(it, edecos, init_fn, name_v, is_static, priv_el, key, el_inits, meta)
                if nife != ok { ret (undefv(), nife) }
                init_fn = nif
            }
            if mn2.c == 1u32 {
                // `accessor` field: storage lives under a fresh private name, reached through a getter/setter pair on `key`.
                let backing = new_symbol(it, key_name_for_function(it, key), true)
                backing.private = true
                entry_key = key_of_symbol(backing)
                let ag = make_native(it, str_concat(it, "get ", key_name_for_function(it, key)), 0u32, auto_get)
                ag.prim = key_to_value(entry_key)
                let asf = make_native(it, str_concat(it, "set ", key_name_for_function(it, key)), 1u32, auto_set)
                asf.prim = key_to_value(entry_key)
                var cur_get = obj_value(ag)
                var cur_set = obj_value(asf)
                if edecos.elems.len > 0usize {
                    let (dg, ds, di, dae) = apply_accessor_decorators(it, edecos, cur_get, cur_set, init_fn, name_v, is_static, priv_el, key, el_inits, meta)
                    if dae != ok { ret (undefv(), dae) }
                    cur_get = dg
                    cur_set = ds
                    init_fn = di
                }
                if kn2.kind == ast.N_PRIVATE && (mn2.flags & ast.F_COMPUTED) == 0u16 {
                    if is_static {
                        let a1 = private_install(it, ctor, key, 2u8, cur_get)
                        if a1 != ok { ret (undefv(), a1) }
                        let a2 = private_install(it, ctor, key, 3u8, cur_set)
                        if a2 != ok { ret (undefv(), a2) }
                    } else {
                        try list.push[Value](&pmeths_list, obj_value(array_from(it, three_values(it, key_to_value(key), cur_get, num_value(2.0f64)))))
                        try list.push[Value](&pmeths_list, obj_value(array_from(it, three_values(it, key_to_value(key), cur_set, num_value(3.0f64)))))
                    }
                } else {
                    var ad = empty_desc()
                    ad.has_enumerable = true
                    ad.enumerable = false
                    ad.has_configurable = true
                    ad.configurable = true
                    ad.has_get = true
                    ad.getter = cur_get
                    ad.has_set = true
                    ad.setter = cur_set
                    let (adone, ade) = define_own(it, holder, key, ad)
                    if ade != ok { ret (undefv(), ade) }
                    if !adone { ret (undefv(), throw_type(it, "Cannot redefine a class member")) }
                }
            }
            let entry = array_from(it, two_args(it, key_to_value(entry_key), init_fn))
            if is_static {
                let pe = array_push(it, static_fields, obj_value(entry))
            } else {
                try list.push[Value](&fields, obj_value(entry))
            }
            continue
        }
        // Methods and accessors.
        if mn2.b == ast.NONE { continue }
        if ctor_node != ast.NONE && mn2.b == ctor_node { continue }
        let (fo, fe) = make_function(it, f, mn2.b)
        if fe != ok { ret (undefv(), fe) }
        fo.home = holder
        fo.has_home = true
        fo.ctor_kind = K_NONE
        let is_private_member = (mn2.flags & ast.F_COMPUTED) == 0u16 && kn2.kind == ast.N_PRIVATE
        if is_private_member {
            var pfx = ""
            if mn2.op == ast.M_GET { pfx = "get " } else if mn2.op == ast.M_SET { pfx = "set " }
            let pne = define_data(it, fo, key_of("name"), str_value(str_concat(it, pfx, key_name_for_function(it, key))), P_CONFIGURABLE)
        }
        if mn2.op == ast.M_METHOD {
            set_function_name(it, obj_value(fo), key_name_for_function(it, key))
            var fv = obj_value(fo)
            if edecos.elems.len > 0usize {
                let (dm, dme) = apply_replace_decorators(it, edecos, fv, "method", name_v, is_static, priv_el, key, 1u8, el_inits, meta)
                if dme != ok { ret (undefv(), dme) }
                fv = dm
            }
            if is_private_member {
                if is_static {
                    let spe = private_install(it, ctor, key, 1u8, fv)
                    if spe != ok { ret (undefv(), spe) }
                } else {
                    try list.push[Value](&pmeths_list, obj_value(array_from(it, three_values(it, key_to_value(key), fv, num_value(1.0f64)))))
                }
                continue
            }
            let (done, de) = define_own(it, holder, key, data_desc(fv, P_HIDDEN))
            if de != ok { ret (undefv(), de) }
            if !done { ret (undefv(), throw_type(it, "Cannot redefine a class member")) }
        } else {
            var prefix = "get "
            if mn2.op == ast.M_SET { prefix = "set " }
            force_function_name(it, fo, str_concat(it, prefix, key_name_for_function(it, key)))
            var fv2 = obj_value(fo)
            if edecos.elems.len > 0usize {
                var dkind = "getter"
                var dmask = 1u8
                if mn2.op == ast.M_SET {
                    dkind = "setter"
                    dmask = 2u8
                }
                let (dm2, dme2) = apply_replace_decorators(it, edecos, fv2, dkind, name_v, is_static, priv_el, key, dmask, el_inits, meta)
                if dme2 != ok { ret (undefv(), dme2) }
                fv2 = dm2
            }
            if is_private_member {
                var akind = 2u8
                if mn2.op == ast.M_SET { akind = 3u8 }
                if is_static {
                    let spe2 = private_install(it, ctor, key, akind, fv2)
                    if spe2 != ok { ret (undefv(), spe2) }
                } else {
                    try list.push[Value](&pmeths_list, obj_value(array_from(it, three_values(it, key_to_value(key), fv2, num_value(f64(akind))))))
                }
                continue
            }
            var d = empty_desc()
            d.has_enumerable = true
            d.enumerable = false
            d.has_configurable = true
            d.configurable = true
            if mn2.op == ast.M_GET {
                d.has_get = true
                d.getter = fv2
            } else {
                d.has_set = true
                d.setter = fv2
            }
            let (done2, de2) = define_own(it, holder, key, d)
            if de2 != ok { ret (undefv(), de2) }
            if !done2 { ret (undefv(), throw_type(it, "Cannot redefine a class member")) }
        }
    }
    if fields.len > 0usize {
        ctor.fields = array_from(it, list.slice_const[Value](&fields))
        ctor.has_fields = true
    }
    if pmeths_list.len > 0usize {
        ctor.pmeths = array_from(it, list.slice_const[Value](&pmeths_list))
        ctor.has_pmeths = true
    }
    if inst_inits.elems.len > 0usize {
        ctor.pinits = inst_inits
        ctor.has_pinits = true
    }
    if n.text.len > 0usize { try init_binding(it, class_env, n.text, obj_value(ctor)) }
    var final_ctor = ctor
    if class_decos.elems.len > 0usize {
        var cname_v = undefv()
        if name.len > 0usize { cname_v = str_value(name) }
        let (cv, cve) = apply_replace_decorators(it, class_decos, obj_value(ctor), "class", cname_v, false, false, key_of(""), 0u8, class_inits, meta)
        if cve != ok { ret (undefv(), cve) }
        if !is_object(cv) { ret (undefv(), throw_type(it, "class decorator must return a constructor")) }
        final_ctor = as_object(cv)
    }
    // Static fields and blocks, in order, with `this` the class.
    var s = 0usize
    while s < static_fields.elems.len {
        let item = as_object(static_fields.elems.items[s])
        s += 1usize
        if item.class == C_FUNCTION {
            let (r, re) = call_function(it, obj_value(item), obj_value(ctor), zero_args())
            if re != ok { ret (undefv(), re) }
        } else {
            let kv2 = item.elems.items[0usize]
            let iv = item.elems.items[1usize]
            var val = undefv()
            if is_object(iv) {
                let (r2, re2) = call_function(it, iv, obj_value(ctor), zero_args())
                if re2 != ok { ret (undefv(), re2) }
                val = r2
            }
            var key3 = key_of("")
            switch kv2 {
            case .Sym as ks:
                key3 = key_of_symbol(ks)
            case .Str as kstr:
                key3 = key_of(kstr)
            default:
                key3 = key_of("")
            }
            let fe2 = field_define(it, ctor, key3, val)
            if fe2 != ok { ret (undefv(), fe2) }
        }
    }
    let sie = run_initializers(it, static_inits, obj_value(ctor))
    if sie != ok { ret (undefv(), sie) }
    let cie = run_initializers(it, class_inits, obj_value(final_ctor))
    if cie != ok { ret (undefv(), cie) }
    ret (obj_value(final_ctor), ok)
}

// --- decorators

fn eval_decorator_list(it: *Interp, f: *Frame, n: ast.Node) -> (*Obj, err) {
    let decos = new_array(it)
    var i = 0u32
    while i < n.hoist_count {
        let (dv, de) = eval(it, f, f.prog.kids[usize(n.hoist_first + i)])
        if de != ok { ret (decos, de) }
        let pe = array_push(it, decos, dv)
        i += 1u32
    }
    ret (decos, ok)
}

fn deco_key(v: Value) -> Key {
    switch v {
    case .Sym as s:
        ret key_of_symbol(s)
    case .Str as t:
        ret key_of(t)
    default:
        ret key_of("")
    }
}

fn deco_target(it: *Interp, args: []const Value) -> (*Obj, err) {
    if args.len == 0usize || !is_object(args[0usize]) { ret (null_obj(), throw_type(it, "decorator access needs an object")) }
    ret (as_object(args[0usize]), ok)
}

fn deco_has(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let (o, oe) = deco_target(it, args)
    if oe != ok { ret (undefv(), oe) }
    let key = deco_key(it.callee.prim)
    if is_symbol_key(key) && key.sym.private {
        let (at, found) = index_of_prop(o, key)
        ret (bool_value(found), ok)
    }
    ret (bool_value(has_property(it, o, key)), ok)
}

fn deco_get(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let (o, oe) = deco_target(it, args)
    if oe != ok { ret (undefv(), oe) }
    let key = deco_key(it.callee.prim)
    if is_symbol_key(key) && key.sym.private {
        let (pv, pe) = private_get(it, o, key, args[0usize])
        ret (pv, pe)
    }
    let (v, e) = get_prop(it, o, key, args[0usize])
    ret (v, e)
}

fn deco_set(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let (o, oe) = deco_target(it, args)
    if oe != ok { ret (undefv(), oe) }
    let key = deco_key(it.callee.prim)
    var nv = undefv()
    if args.len > 1usize { nv = args[1usize] }
    if is_symbol_key(key) && key.sym.private {
        let (pok, pe) = private_set(it, o, key, nv, args[0usize])
        if pe != ok { ret (undefv(), pe) }
        ret (undefv(), ok)
    }
    let (sok, se) = set_prop(it, o, key, nv, args[0usize])
    if se != ok { ret (undefv(), se) }
    if !sok { ret (undefv(), throw_type(it, "Cannot assign to read only property")) }
    ret (undefv(), ok)
}

fn deco_add_init(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let pair = as_object(it.callee.prim)
    let st = as_object(pair.elems.items[0usize])
    let inits = as_object(pair.elems.items[1usize])
    if st.num != 0.0f64 { ret (undefv(), throw_type(it, "addInitializer can only be called during decoration")) }
    if args.len == 0usize || !is_callable(args[0usize]) { ret (undefv(), throw_type(it, "initializer must be a function")) }
    let pe = array_push(it, inits, args[0usize])
    ret (undefv(), ok)
}

// A field or accessor initialiser wrapped by a decorator: the decorator's function receives the initial value and returns the new one.
fn deco_init_wrap(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let pair = as_object(it.callee.prim)
    let orig = pair.elems.items[0usize]
    let wrapper = pair.elems.items[1usize]
    var v = undefv()
    if is_object(orig) {
        let (ov, oe) = call_function(it, orig, this_val, zero_args())
        if oe != ok { ret (undefv(), oe) }
        v = ov
    }
    let (r, re) = call_function(it, wrapper, this_val, one_arg(it, v))
    ret (r, re)
}

fn compose_init(it: *Interp, orig: Value, wrapper: Value) -> Value {
    let w = make_native(it, "", 0u32, deco_init_wrap)
    w.prim = obj_value(array_from(it, two_args(it, orig, wrapper)))
    ret obj_value(w)
}

// The context object handed to a decorator; `mask` 1 gives access.get and 2 access.set (0: a class, with no access member).
fn deco_context(it: *Interp, kind: str, name: Value, is_static: bool, is_private: bool, key: Key, mask: u8, inits: *Obj, st: *Obj, meta: *Obj) -> (*Obj, err) {
    let ctx = new_plain(it)
    try define_data(it, ctx, key_of("kind"), str_value(kind), P_DEFAULT)
    try define_data(it, ctx, key_of("name"), name, P_DEFAULT)
    if mask != 0u8 {
        let acc = new_plain(it)
        let hf = make_native(it, "has", 1u32, deco_has)
        hf.prim = key_to_value(key)
        try define_data(it, acc, key_of("has"), obj_value(hf), P_DEFAULT)
        if (mask & 1u8) != 0u8 {
            let gf = make_native(it, "get", 1u32, deco_get)
            gf.prim = key_to_value(key)
            try define_data(it, acc, key_of("get"), obj_value(gf), P_DEFAULT)
        }
        if (mask & 2u8) != 0u8 {
            let sf = make_native(it, "set", 2u32, deco_set)
            sf.prim = key_to_value(key)
            try define_data(it, acc, key_of("set"), obj_value(sf), P_DEFAULT)
        }
        try define_data(it, ctx, key_of("access"), obj_value(acc), P_DEFAULT)
        try define_data(it, ctx, key_of("static"), bool_value(is_static), P_DEFAULT)
        try define_data(it, ctx, key_of("private"), bool_value(is_private), P_DEFAULT)
    }
    let ai = make_native(it, "addInitializer", 1u32, deco_add_init)
    ai.prim = obj_value(array_from(it, two_args(it, obj_value(st), obj_value(inits))))
    try define_data(it, ctx, key_of("addInitializer"), obj_value(ai), P_DEFAULT)
    try define_data(it, ctx, key_of("metadata"), obj_value(meta), P_DEFAULT)
    ret (ctx, ok)
}

fn call_decorator(it: *Interp, dec: Value, arg: Value, kind: str, name: Value, is_static: bool, is_private: bool, key: Key, mask: u8, inits: *Obj, meta: *Obj) -> (Value, err) {
    if !is_callable(dec) { ret (undefv(), throw_type(it, "decorator must be a function")) }
    let st = new_plain(it)
    let (ctx, ce) = deco_context(it, kind, name, is_static, is_private, key, mask, inits, st, meta)
    if ce != ok { ret (undefv(), ce) }
    let (r, re) = call_function(it, dec, undefv(), two_args(it, arg, obj_value(ctx)))
    st.num = 1.0f64
    ret (r, re)
}

// Methods, getters, setters and classes: each decorator, last first, may replace the function.
fn apply_replace_decorators(it: *Interp, decos: *Obj, start: Value, kind: str, name: Value, is_static: bool, is_private: bool, key: Key, mask: u8, inits: *Obj, meta: *Obj) -> (Value, err) {
    var cur = start
    var i = decos.elems.len
    while i > 0usize {
        i -= 1usize
        let (r, re) = call_decorator(it, decos.elems.items[i], cur, kind, name, is_static, is_private, key, mask, inits, meta)
        if re != ok { ret (undefv(), re) }
        if is_undefined(r) { continue }
        if !is_callable(r) { ret (undefv(), throw_type(it, "decorator must return a function or undefined")) }
        cur = r
    }
    ret (cur, ok)
}

fn apply_field_decorators(it: *Interp, decos: *Obj, init_fn: Value, name: Value, is_static: bool, is_private: bool, key: Key, inits: *Obj, meta: *Obj) -> (Value, err) {
    var cur = init_fn
    var i = decos.elems.len
    while i > 0usize {
        i -= 1usize
        let (r, re) = call_decorator(it, decos.elems.items[i], undefv(), "field", name, is_static, is_private, key, 3u8, inits, meta)
        if re != ok { ret (undefv(), re) }
        if is_undefined(r) { continue }
        if !is_callable(r) { ret (undefv(), throw_type(it, "field decorator must return a function or undefined")) }
        cur = compose_init(it, cur, r)
    }
    ret (cur, ok)
}

fn deco_member(it: *Interp, v: Value, name: str) -> (Value, err) {
    let (mv, me) = get_prop(it, as_object(v), key_of(name), v)
    if me != ok { ret (undefv(), me) }
    if !is_undefined(mv) && !is_callable(mv) { ret (undefv(), throw_type(it, "accessor decorator result members must be functions")) }
    ret (mv, ok)
}

// An auto-accessor: the decorator gets {get, set} and may return {get, set, init}; returns the final getter, setter and initialiser.
fn apply_accessor_decorators(it: *Interp, decos: *Obj, getter: Value, setter: Value, init_fn: Value, name: Value, is_static: bool, is_private: bool, key: Key, inits: *Obj, meta: *Obj) -> (Value, Value, Value, err) {
    var cg = getter
    var cs = setter
    var ci = init_fn
    var i = decos.elems.len
    while i > 0usize {
        i -= 1usize
        let value = new_plain(it)
        let e1 = define_data(it, value, key_of("get"), cg, P_DEFAULT)
        let e2 = define_data(it, value, key_of("set"), cs, P_DEFAULT)
        let (r, re) = call_decorator(it, decos.elems.items[i], obj_value(value), "accessor", name, is_static, is_private, key, 3u8, inits, meta)
        if re != ok { ret (undefv(), undefv(), undefv(), re) }
        if is_undefined(r) { continue }
        if !is_object(r) { ret (undefv(), undefv(), undefv(), throw_type(it, "accessor decorator must return an object or undefined")) }
        let (g, ge) = deco_member(it, r, "get")
        if ge != ok { ret (undefv(), undefv(), undefv(), ge) }
        let (s, se) = deco_member(it, r, "set")
        if se != ok { ret (undefv(), undefv(), undefv(), se) }
        let (iv, ie) = deco_member(it, r, "init")
        if ie != ok { ret (undefv(), undefv(), undefv(), ie) }
        if !is_undefined(g) { cg = g }
        if !is_undefined(s) { cs = s }
        if !is_undefined(iv) { ci = compose_init(it, ci, iv) }
    }
    ret (cg, cs, ci, ok)
}

fn run_initializers(it: *Interp, inits: *Obj, this_val: Value) -> err {
    var i = 0usize
    while i < inits.elems.len {
        let (r, re) = call_function(it, inits.elems.items[i], this_val, zero_args())
        if re != ok { ret re }
        i += 1usize
    }
    ret ok
}

fn auto_get(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    if !is_object(this_val) { ret (undefv(), throw_type(it, "accessor getter called on a non-object")) }
    var key = key_of("")
    switch it.callee.prim {
    case .Sym as ks:
        key = key_of_symbol(ks)
    default:
        key = key_of("")
    }
    let (gv, ge) = private_get(it, as_object(this_val), key, this_val)
    ret (gv, ge)
}

fn auto_set(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    if !is_object(this_val) { ret (undefv(), throw_type(it, "accessor setter called on a non-object")) }
    var key = key_of("")
    switch it.callee.prim {
    case .Sym as ks:
        key = key_of_symbol(ks)
    default:
        key = key_of("")
    }
    var nv = undefv()
    if args.len > 0usize { nv = args[0usize] }
    let (ok2, e) = private_set(it, as_object(this_val), key, nv, this_val)
    if e != ok { ret (undefv(), e) }
    ret (undefv(), ok)
}

fn default_constructor(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let ctor = it.callee
    if !it.has_new_target { ret (undefv(), throw_type(it, "Class constructor cannot be invoked without 'new'")) }
    if ctor.ctor_kind == K_DERIVED {
        let parent = obj_value(ctor.proto)
        if !is_constructor(parent) { ret (undefv(), throw_type(it, "Super constructor is not a constructor")) }
        let nt = it.new_target
        let (r, re) = construct(it, parent, args, nt)
        if re != ok { ret (undefv(), re) }
        let fe = init_fields(it, ctor, as_object(r))
        if fe != ok { ret (undefv(), fe) }
        ret (r, ok)
    }
    let nto = as_object(it.new_target)
    let (proto, pe) = proto_value_of(it, nto, it.protos.object)
    if pe != ok { ret (undefv(), pe) }
    let o = new_obj(it, C_OBJECT, proto)
    let fe2 = init_fields(it, ctor, o)
    if fe2 != ok { ret (undefv(), fe2) }
    ret (obj_value(o), ok)
}

// --- statements

fn is_lexical_decl(f: *const Frame, id: u32) -> bool {
    let n = f.prog.nodes[usize(id)]
    if n.kind == ast.N_VAR { ret n.op != ast.D_VAR }
    if n.kind == ast.N_CLASS { ret (n.flags & ast.F_DECL) != 0u16 }
    ret false
}

// Declares the lexical bindings (let/const/class/function) of a statement list in `f.env`: let/const/class start in their
// temporal dead zone, function declarations are created now.
fn hoist_declarations(it: *Interp, f: *Frame, first: u32, count: u32) -> err {
    ret hoist_declarations_in(it, f, first, count, null_env())
}

// Creates a function declaration's binding: in `vscope` (sloppy direct eval: the caller's variable scope) or the current scope.
fn bind_function_decl(it: *Interp, f: *Frame, vscope: *Env, name: str, fo: *Obj) -> err {
    if vscope == null_env() { ret declare(it, f.env, name, obj_value(fo), 0u8) }
    if vscope.parent == null_env() {
        note_var_name(it, name)
        ret global_function_binding(it, name, fo, true)
    }
    try declare_var(it, vscope, name)
    let (at, found) = env_index(vscope, name)
    if found {
        vscope.vars.items[at].value = obj_value(fo)
        if vscope.argobj != null_obj() { arg_param_changed(it, vscope, name, obj_value(fo)) }
    }
    ret ok
}

fn hoist_declarations_in(it: *Interp, f: *Frame, first: u32, count: u32, vscope: *Env) -> err {
    var i = 0usize
    while i < usize(count) {
        var sid = f.prog.kids[usize(first) + i]
        var sn = f.prog.nodes[usize(sid)]
        i += 1usize
        if sn.kind == ast.N_EXPORT && (sn.op == ast.X_DECL || sn.op == ast.X_DEFAULT_DECL) {
            sid = sn.a
            sn = f.prog.nodes[usize(sid)]
        }
        if sn.kind == ast.N_VAR && sn.op != ast.D_VAR {
            var flags = B_TDZ
            if sn.op == ast.D_CONST { flags = flags | B_CONST | B_STRICT_CONST }
            var d = 0usize
            while d < usize(sn.b) {
                let dn = f.prog.nodes[usize(f.prog.kids[usize(sn.a) + d])]
                try declare_pattern_names(it, f, dn.a, flags)
                d += 1usize
            }
        } else if sn.kind == ast.N_CLASS && (sn.flags & ast.F_DECL) != 0u16 {
            try declare(it, f.env, sn.text, undefv(), B_TDZ)
        } else if sn.kind == ast.N_FUNC && (sn.flags & ast.F_DECL) != 0u16 {
            let (fo, fe) = make_function(it, f, sid)
            if fe != ok { ret fe }
            try bind_function_decl(it, f, vscope, sn.text, fo)
        } else if sn.kind == ast.N_LABELED {
            // A labelled function declaration.
            var inner = sn.a
            var guard = 0u32
            while f.prog.nodes[usize(inner)].kind == ast.N_LABELED && guard < 100u32 {
                inner = f.prog.nodes[usize(inner)].a
                guard += 1u32
            }
            let inn = f.prog.nodes[usize(inner)]
            if inn.kind == ast.N_FUNC && (inn.flags & ast.F_DECL) != 0u16 {
                let (fo2, fe2) = make_function(it, f, inner)
                if fe2 != ok { ret fe2 }
                try bind_function_decl(it, f, vscope, inn.text, fo2)
            }
        }
    }
    ret ok
}

fn declare_pattern_names(it: *Interp, f: *Frame, pid: u32, flags: u8) -> err {
    if pid == ast.NONE { ret ok }
    let pn = f.prog.nodes[usize(pid)]
    if pn.kind == ast.N_IDENT { ret declare(it, f.env, pn.text, undefv(), flags) }
    if pn.kind == ast.N_ARRAY || pn.kind == ast.N_OBJECT {
        var i = 0usize
        while i < usize(pn.b) {
            try declare_pattern_names(it, f, f.prog.kids[usize(pn.a) + i], flags)
            i += 1usize
        }
        ret ok
    }
    if pn.kind == ast.N_PROP { ret declare_pattern_names(it, f, pn.b, flags) }
    if pn.kind == ast.N_ASSIGN { ret declare_pattern_names(it, f, pn.a, flags) }
    if pn.kind == ast.N_SPREAD { ret declare_pattern_names(it, f, pn.a, flags) }
    ret ok
}

// How many names the lexical declarations among these statements bind, at least (a destructuring pattern may bind more).
fn lexical_count(f: *const Frame, first: u32, count: u32) -> usize {
    var i = 0usize
    var n = 0usize
    while i < usize(count) {
        let sid = f.prog.kids[usize(first) + i]
        let sn = f.prog.nodes[usize(sid)]
        i += 1usize
        if sn.kind == ast.N_VAR && sn.op != ast.D_VAR { n += usize(sn.b) }
        if sn.kind == ast.N_CLASS && (sn.flags & ast.F_DECL) != 0u16 { n += 1usize }
        if sn.kind == ast.N_FUNC && (sn.flags & ast.F_DECL) != 0u16 { n += 1usize }
    }
    ret n
}

// A scope's binding list is sized up front: growing it by doubling leaves every outgrown buffer behind in the arena.
fn presize_env(it: *Interp, e: *Env, cap: usize) {
    if cap == 0usize || e.vars.items.len >= cap { ret }
    let (v, ve) = list.init[Binding](it.a, cap)
    if ve == ok { e.vars = v }
}

fn has_lexical(f: *const Frame, first: u32, count: u32) -> bool {
    var i = 0usize
    while i < usize(count) {
        let sid = f.prog.kids[usize(first) + i]
        let sn = f.prog.nodes[usize(sid)]
        i += 1usize
        if sn.kind == ast.N_VAR && sn.op != ast.D_VAR { ret true }
        if sn.kind == ast.N_CLASS && (sn.flags & ast.F_DECL) != 0u16 { ret true }
        if sn.kind == ast.N_FUNC && (sn.flags & ast.F_DECL) != 0u16 { ret true }
        if sn.kind == ast.N_LABELED { ret true }
    }
    ret false
}

// The statements of a module body: its declarations were instantiated when the module was linked.
fn exec_module_statements(it: *Interp, f: *Frame, root_id: u32) -> (Completion, err) {
    let bn = f.prog.nodes[usize(root_id)]
    if !has_using(f, bn.a, bn.b) {
        let (c0, e0) = exec_module_statements_inner(it, f, root_id)
        ret (c0, e0)
    }
    let (sl, sle) = list.init[DispRes](it.a, 2usize)
    var scope = sl
    let saved_disp = f.disp
    let saved_has = f.has_disp
    f.disp = &scope
    f.has_disp = true
    let (c, e) = exec_module_statements_inner(it, f, root_id)
    f.disp = saved_disp
    f.has_disp = saved_has
    let (c2, e2) = dispose_scope(it, f, &scope, c, e)
    ret (c2, e2)
}

fn exec_module_statements_inner(it: *Interp, f: *Frame, root_id: u32) -> (Completion, err) {
    let bn = f.prog.nodes[usize(root_id)]
    var i = 0usize
    while i < usize(bn.b) {
        let (c, e) = exec(it, f, f.prog.kids[usize(bn.a) + i])
        if e != ok { ret (normal(), e) }
        i += 1usize
    }
    ret (normal(), ok)
}

// The body of a function: declarations hoisted into the call's own scope.
// --- explicit resource management

fn has_using(f: *const Frame, first: u32, count: u32) -> bool {
    var i = 0usize
    while i < usize(count) {
        let sn = f.prog.nodes[usize(f.prog.kids[usize(first) + i])]
        i += 1usize
        if sn.kind == ast.N_VAR && (sn.flags & ast.F_USING) != 0u16 { ret true }
    }
    ret false
}

// Registers the value of a `using` / `await using` initializer with the innermost scope.
fn add_disposable(it: *Interp, f: *Frame, v: Value, is_await: bool) -> err {
    if !f.has_disp { ret throw_syntax(it, "using declarations are not allowed here") }
    if is_nullish(v) {
        if is_await { try list.push[DispRes](f.disp, DispRes { value: undefv(), method: undefv(), has_method: false, is_async: true, discard: false }) }
        ret ok
    }
    if !is_object(v) { ret throw_type(it, "using declarations need an object, null or undefined") }
    var method = undefv()
    var discard = false
    if is_await {
        let (am, ame) = get_value(it, v, key_of_symbol(it.sym_async_dispose))
        if ame != ok { ret ame }
        if is_nullish(am) {
            let (sm, sme) = get_value(it, v, key_of_symbol(it.sym_dispose))
            if sme != ok { ret sme }
            if is_nullish(sm) { ret throw_type(it, "the value is not async disposable") }
            method = sm
            discard = true
        } else { method = am }
    } else {
        let (dm, dme) = get_value(it, v, key_of_symbol(it.sym_dispose))
        if dme != ok { ret dme }
        if is_nullish(dm) { ret throw_type(it, "the value is not disposable") }
        method = dm
    }
    if !is_callable(method) { ret throw_type(it, "the dispose method is not callable") }
    ret list.push[DispRes](f.disp, DispRes { value: v, method: method, has_method: true, is_async: is_await, discard: discard })
}

// A SuppressedError for `error` suppressing `suppressed`.
fn suppress(it: *Interp, err_value: Value, suppressed: Value) -> Value {
    if it.suppressed_ctor == null_obj() { ret err_value }
    let args = three_values(it, err_value, suppressed, undefv())
    let (r, re) = construct(it, obj_value(it.suppressed_ctor), args, obj_value(it.suppressed_ctor))
    if re != ok { ret it.thrown }
    ret r
}

// DisposeResources: runs the scope's disposers in reverse; a failure replaces a normal completion or is suppressed by the earlier error.
fn dispose_scope(it: *Interp, f: *Frame, scope: *list.List[DispRes], c: Completion, e: err) -> (Completion, err) {
    var has_throw = e == Throw
    var thrown = undefv()
    if has_throw { thrown = it.thrown }
    if e != ok && e != Throw { ret (c, e) }
    var needs_await = false
    var has_awaited = false
    var i = scope.len
    while i > 0usize {
        i -= 1usize
        let r = scope.items[i]
        if !r.has_method {
            needs_await = true
            continue
        }
        var (rv, re) = call_function(it, r.method, r.value, zero_args())
        if re == ok && r.is_async {
            if r.discard { rv = undefv() }
            let (av, ae) = await_value(it, f, rv)
            re = ae
            has_awaited = true
        }
        if re == Throw {
            if has_throw { thrown = suppress(it, it.thrown, thrown) } else {
                has_throw = true
                thrown = it.thrown
            }
        } else if re != ok { ret (c, re) }
    }
    scope.len = 0usize
    if needs_await && !has_awaited {
        let (av2, ae2) = await_value(it, f, undefv())
        if ae2 == Throw {
            if has_throw { thrown = suppress(it, it.thrown, thrown) } else {
                has_throw = true
                thrown = it.thrown
            }
        } else if ae2 != ok { ret (c, ae2) }
    }
    if has_throw {
        it.thrown = thrown
        ret (normal(), Throw)
    }
    ret (c, e)
}

fn exec_block(it: *Interp, f: *Frame, bn: ast.Node) -> (Completion, err) {
    if !has_using(f, bn.a, bn.b) {
        let (c0, e0) = exec_block_inner(it, f, bn)
        ret (c0, e0)
    }
    let (sl, sle) = list.init[DispRes](it.a, 2usize)
    var scope = sl
    let saved_disp = f.disp
    let saved_has = f.has_disp
    f.disp = &scope
    f.has_disp = true
    let (c, e) = exec_block_inner(it, f, bn)
    f.disp = saved_disp
    f.has_disp = saved_has
    let (c2, e2) = dispose_scope(it, f, &scope, c, e)
    ret (c2, e2)
}

fn exec_body(it: *Interp, f: *Frame, bid: u32) -> (Completion, err) {
    let bn = f.prog.nodes[usize(bid)]
    if !has_using(f, bn.a, bn.b) {
        let (c0, e0) = exec_body_inner(it, f, bid)
        ret (c0, e0)
    }
    let (sl, sle) = list.init[DispRes](it.a, 2usize)
    var scope = sl
    let saved_disp = f.disp
    let saved_has = f.has_disp
    f.disp = &scope
    f.has_disp = true
    let (c, e) = exec_body_inner(it, f, bid)
    f.disp = saved_disp
    f.has_disp = saved_has
    let (c2, e2) = dispose_scope(it, f, &scope, c, e)
    ret (c2, e2)
}

fn exec_for(it: *Interp, f: *Frame, n: ast.Node, labels: []const str) -> (Completion, err) {
    var using_head = false
    if n.a != ast.NONE {
        let hn = f.prog.nodes[usize(n.a)]
        using_head = hn.kind == ast.N_VAR && (hn.flags & ast.F_USING) != 0u16
    }
    if !using_head {
        let (c0, e0) = exec_for_inner(it, f, n, labels)
        ret (c0, e0)
    }
    let (sl, sle) = list.init[DispRes](it.a, 2usize)
    var scope = sl
    let saved_disp = f.disp
    let saved_has = f.has_disp
    f.disp = &scope
    f.has_disp = true
    let (c, e) = exec_for_inner(it, f, n, labels)
    f.disp = saved_disp
    f.has_disp = saved_has
    let (c2, e2) = dispose_scope(it, f, &scope, c, e)
    ret (c2, e2)
}

fn exec_body_inner(it: *Interp, f: *Frame, bid: u32) -> (Completion, err) {
    let bn = f.prog.nodes[usize(bid)]
    try hoist_declarations(it, f, bn.a, bn.b)
    var i = 0usize
    while i < usize(bn.b) {
        let (c, e) = exec(it, f, f.prog.kids[usize(bn.a) + i])
        if e != ok { ret (normal(), e) }
        if c.kind != CK_NORMAL { ret (c, ok) }
        i += 1usize
    }
    ret (normal(), ok)
}

fn exec_block_inner(it: *Interp, f: *Frame, bn: ast.Node) -> (Completion, err) {
    var scoped = false
    let saved = f.env
    if has_lexical(f, bn.a, bn.b) {
        f.env = new_env(it, saved)
        presize_env(it, f.env, lexical_count(f, bn.a, bn.b))
        scoped = true
        let he = hoist_declarations(it, f, bn.a, bn.b)
        if he != ok {
            f.env = saved
            ret (normal(), he)
        }
    }
    var result = normal()
    var i = 0usize
    while i < usize(bn.b) {
        let (c, e) = exec(it, f, f.prog.kids[usize(bn.a) + i])
        if e != ok {
            f.env = saved
            ret (normal(), e)
        }
        if c.kind != CK_NORMAL {
            let prev = result.value
            result = c
            if is_empty_value(c.value) { result.value = prev }
            break
        }
        if !is_empty_value(c.value) { result.value = c.value }
        i += 1usize
    }
    f.env = saved
    ret (result, ok)
}

fn label_matches(c: Completion, label: str) -> bool { ret str.eq(c.label, label) }

// Whether a break/continue completion terminates the loop whose labels are `labels`.
fn loop_exit(c: Completion, labels: []const str) -> (bool, bool) {
    // (exit loop, propagate)
    if c.kind == CK_BREAK {
        if c.label.len == 0usize { ret (true, false) }
        var i = 0usize
        while i < labels.len {
            if str.eq(labels[i], c.label) { ret (true, false) }
            i += 1usize
        }
        ret (true, true)
    }
    if c.kind == CK_CONTINUE {
        if c.label.len == 0usize { ret (false, false) }
        var j = 0usize
        while j < labels.len {
            if str.eq(labels[j], c.label) { ret (false, false) }
            j += 1usize
        }
        ret (true, true)
    }
    ret (true, true)
}

fn exec(it: *Interp, f: *Frame, id: u32) -> (Completion, err) {
    let (r, re) = exec_labeled(it, f, id, zero_labels())
    ret (r, re)
}

fn zero_labels() -> []const str {
    var none: []const str = zero
    ret none
}

fn exec_labeled(it: *Interp, f: *Frame, id: u32, labels: []const str) -> (Completion, err) {
    let n = f.prog.nodes[usize(id)]
    let k = n.kind
    try tick(it)
    if k == ast.N_EXPR_STMT {
        let (v, e) = eval(it, f, n.a)
        if e != ok { ret (normal(), e) }
        var c = normal()
        c.value = v
        ret (c, ok)
    }
    if k == ast.N_VAR {
        var i = 0usize
        while i < usize(n.b) {
            let dn = f.prog.nodes[usize(f.prog.kids[usize(n.a) + i])]
            i += 1usize
            var mode = 1u8
            if n.op == ast.D_LET { mode = 6u8 }
            if n.op == ast.D_CONST { mode = 7u8 }
            if dn.b == ast.NONE {
                if n.op == ast.D_VAR { continue }
                // `let x;` initialises to undefined.
                try bind_pattern(it, f, dn.a, undefv(), mode)
                continue
            }
            // Inside `with`, the target of a `var x = ...` is resolved before the initialiser runs (it may delete the binding).
            if n.op == ast.D_VAR && f.prog.nodes[usize(dn.a)].kind == ast.N_IDENT {
                let idn = f.prog.nodes[usize(dn.a)]
                let (wh, whe) = resolve_scope(it, f, idn.text)
                if whe != ok { ret (normal(), whe) }
                if wh != null_env() && wh.has_with {
                    let (wv, wve) = eval_named(it, f, dn.b, idn.text)
                    if wve != ok { ret (normal(), wve) }
                    let wpe = put_in_scope(it, f, wh, idn.text, wv)
                    if wpe != ok { ret (normal(), wpe) }
                    continue
                }
            }
            let (v, e) = eval_named(it, f, dn.b, target_name(f, dn.a))
            if e != ok { ret (normal(), e) }
            try bind_pattern(it, f, dn.a, v, mode)
            if (n.flags & ast.F_USING) != 0u16 { try add_disposable(it, f, v, (n.flags & ast.F_AWAIT_USING) != 0u16) }
        }
        ret (normal(), ok)
    }
    if k == ast.N_RETURN {
        var v2 = undefv()
        if n.a != ast.NONE {
            let (rv, re) = tail_eval(it, f, n.a, f.tail_ok && f.no_tail == 0u32 && !f.has_disp)
            if re != ok { ret (normal(), re) }
            v2 = rv
            if f.has_gen && gen_state_of(f).kind == 2u8 {
                let (awr, awre) = await_value(it, f, v2)
                if awre != ok { ret (normal(), awre) }
                v2 = awr
            }
        }
        ret (Completion { kind: CK_RETURN, value: v2, label: "" }, ok)
    }
    if k == ast.N_IF {
        let (t, te) = eval(it, f, n.a)
        if te != ok { ret (normal(), te) }
        if to_boolean(t) {
            let (c2, e2) = exec(it, f, n.b)
            ret (upd(c2, undefv()), e2)
        }
        if n.c != ast.NONE {
            let (c3, e3) = exec(it, f, n.c)
            ret (upd(c3, undefv()), e3)
        }
        var ifc = normal()
        ifc.value = undefv()
        ret (ifc, ok)
    }
    if k == ast.N_BLOCK {
        let (c4, e4) = exec_block(it, f, n)
        ret (c4, e4)
    }
    if k == ast.N_FUNC && n.op == 1u8 && !f.strict && f.env.parent != f.env && !(f.has_func && str.eq(n.text, "arguments")) {
        // Annex B.3.3: evaluating a block-level function declaration copies it to the function-level `var`.
        let (at, found) = env_index(f.env, n.text)
        if found {
            let bv = f.env.vars.items[at].value
            var tgt = f.env.parent
            let z = null_env()
            while tgt.parent != z && !env_is_var_scope(it, tgt) { tgt = tgt.parent }
            if tgt.parent == z {
                let saved_env = f.env
                f.env = tgt
                let ae = assign_name(it, f, n.text, bv)
                f.env = saved_env
                if ae != ok { ret (normal(), ae) }
            } else {
                let (vat, vfound) = env_index(tgt, n.text)
                if vfound {
                    tgt.vars.items[vat].value = bv
                    if tgt.argobj != null_obj() { arg_param_changed(it, tgt, n.text, bv) }
                }
            }
        }
        ret (normal(), ok)
    }
    if k == ast.N_FUNC || k == ast.N_EMPTY || k == ast.N_DEBUGGER || k == ast.N_IMPORT { ret (normal(), ok) }
    if k == ast.N_EXPORT {
        if n.op == ast.X_DECL || n.op == ast.X_DEFAULT_DECL {
            let (xc, xe) = exec(it, f, n.a)
            ret (xc, xe)
        }
        if n.op == ast.X_DEFAULT_EXPR {
            let (dv, de) = eval_named(it, f, n.a, "default")
            if de != ok { ret (normal(), de) }
            try init_binding(it, f.env, "*default*", dv)
        }
        ret (normal(), ok)
    }
    if k == ast.N_CLASS {
        let (cv, ce) = eval_class(it, f, n)
        if ce != ok { ret (normal(), ce) }
        try init_binding(it, f.env, n.text, cv)
        ret (normal(), ok)
    }
    if k == ast.N_FOR {
        let (rt8, re8) = exec_for(it, f, n, labels)
        ret (rt8, re8)
    }
    if k == ast.N_WHILE {
        var last = undefv()
        while true {
            let (t2, te2) = eval(it, f, n.a)
            if te2 != ok { ret (normal(), te2) }
            if !to_boolean(t2) { break }
            let (bc, be) = exec(it, f, n.b)
            if be != ok { ret (normal(), be) }
            if !is_empty_value(bc.value) { last = bc.value }
            if bc.kind != CK_NORMAL {
                let (leave, prop) = loop_exit(bc, labels)
                if prop { ret (upd(bc, last), ok) }
                if leave { break }
            }
        }
        var res = normal()
        res.value = last
        ret (res, ok)
    }
    if k == ast.N_DOWHILE {
        var last2 = undefv()
        while true {
            let (bc2, be2) = exec(it, f, n.b)
            if be2 != ok { ret (normal(), be2) }
            if !is_empty_value(bc2.value) { last2 = bc2.value }
            if bc2.kind != CK_NORMAL {
                let (leave2, prop2) = loop_exit(bc2, labels)
                if prop2 { ret (upd(bc2, last2), ok) }
                if leave2 { break }
            }
            let (t3, te3) = eval(it, f, n.a)
            if te3 != ok { ret (normal(), te3) }
            if !to_boolean(t3) { break }
        }
        var res2 = normal()
        res2.value = last2
        ret (res2, ok)
    }
    if k == ast.N_FORIN || k == ast.N_FOROF {
        f.no_tail += 1u32
        let (rt9, re9) = exec_for_in_of(it, f, n, labels)
        f.no_tail -= 1u32
        ret (rt9, re9)
    }
    if k == ast.N_BREAK { ret (Completion { kind: CK_BREAK, value: empty_value(), label: n.text }, ok) }
    if k == ast.N_CONTINUE { ret (Completion { kind: CK_CONTINUE, value: empty_value(), label: n.text }, ok) }
    if k == ast.N_THROW {
        let (tv, tve) = eval(it, f, n.a)
        if tve != ok { ret (normal(), tve) }
        ret (normal(), throw_value(it, tv))
    }
    if k == ast.N_TRY {
        let (rt10, re10) = exec_try(it, f, n)
        ret (rt10, re10)
    }
    if k == ast.N_SWITCH {
        let (rt11, re11) = exec_switch(it, f, n, labels)
        ret (rt11, re11)
    }
    if k == ast.N_LABELED {
        // Collect the chain of labels, then run the labelled statement with them.
        var chain: [16]str = zero
        var count = 0usize
        var cur = id
        while f.prog.nodes[usize(cur)].kind == ast.N_LABELED && count < 16usize {
            chain[count] = f.prog.nodes[usize(cur)].text
            count += 1usize
            cur = f.prog.nodes[usize(cur)].a
        }
        let (lc, le) = exec_labeled(it, f, cur, chain[0usize..count])
        if le != ok { ret (normal(), le) }
        if lc.kind == CK_BREAK && lc.label.len > 0usize {
            var q = 0usize
            while q < count {
                if str.eq(chain[q], lc.label) {
                    var lbc = normal()
                    lbc.value = lc.value
                    ret (lbc, ok)
                }
                q += 1usize
            }
        }
        ret (lc, ok)
    }
    if k == ast.N_WITH {
        let (wv, we) = eval(it, f, n.a)
        if we != ok { ret (normal(), we) }
        let (wo, woe) = to_object(it, wv)
        if woe != ok { ret (normal(), woe) }
        let saved = f.env
        let ne = new_env(it, saved)
        ne.has_with = true
        ne.with_obj = wo
        f.env = ne
        let (wc, wce) = exec(it, f, n.b)
        f.env = saved
        ret (upd(wc, undefv()), wce)
    }
    ret (normal(), throw_syntax(it, "unsupported statement"))
}

fn exec_for_inner(it: *Interp, f: *Frame, n: ast.Node, labels: []const str) -> (Completion, err) {
    let saved = f.env
    var per_iteration = false
    if n.a != ast.NONE {
        let init = f.prog.nodes[usize(n.a)]
        if init.kind == ast.N_VAR && init.op != ast.D_VAR {
            f.env = new_env(it, saved)
            var d = 0usize
            var flags = B_TDZ
            if init.op == ast.D_CONST { flags = flags | B_CONST | B_STRICT_CONST }
            while d < usize(init.b) {
                let dn = f.prog.nodes[usize(f.prog.kids[usize(init.a) + d])]
                let de = declare_pattern_names(it, f, dn.a, flags)
                if de != ok {
                    f.env = saved
                    ret (normal(), de)
                }
                d += 1usize
            }
            if init.op == ast.D_LET {
                // The fresh scope per iteration copies every binding of the loop head; no
                // separate name list is needed.
                per_iteration = true
            }
        }
        var e: err = ok
        if init.kind == ast.N_VAR {
            let (c, ce) = exec(it, f, n.a)
            e = ce
        } else {
            let (v0, ve) = eval(it, f, n.a)
            e = ve
        }
        if e != ok {
            f.env = saved
            ret (normal(), e)
        }
    }
    var last = undefv()
    var first_pass = true
    while true {
        // CreatePerIterationEnvironment runs once before the first test and then after each body, not again after the update.
        if per_iteration && f.env.captured && first_pass {
            // A fresh scope per iteration copies the loop variables.
            let fresh = new_env(it, saved)
            presize_env(it, fresh, f.env.vars.len)
            var v2 = 0usize
            while v2 < f.env.vars.len {
                let pe = list.push[Binding](&fresh.vars, f.env.vars.items[v2])
                v2 += 1usize
            }
            f.env = fresh
        }
        first_pass = false
        if n.b != ast.NONE {
            let (t, te) = eval(it, f, n.b)
            if te != ok {
                f.env = saved
                ret (normal(), te)
            }
            if !to_boolean(t) { break }
        }
        let (bc, be) = exec(it, f, n.d)
        if be != ok {
            f.env = saved
            ret (normal(), be)
        }
        if !is_empty_value(bc.value) { last = bc.value }
        if bc.kind != CK_NORMAL {
            let (leave, prop) = loop_exit(bc, labels)
            if prop {
                f.env = saved
                ret (upd(bc, last), ok)
            }
            if leave { break }
        }
        if per_iteration && f.env.captured {
            let fresh2 = new_env(it, saved)
            presize_env(it, fresh2, f.env.vars.len)
            var v3 = 0usize
            while v3 < f.env.vars.len {
                let pe2 = list.push[Binding](&fresh2.vars, f.env.vars.items[v3])
                v3 += 1usize
            }
            f.env = fresh2
        }
        if n.c != ast.NONE {
            let (u, ue) = eval(it, f, n.c)
            if ue != ok {
                f.env = saved
                ret (normal(), ue)
            }
        }
    }
    f.env = saved
    var res = normal()
    res.value = last
    ret (res, ok)
}

fn exec_for_in_of(it: *Interp, f: *Frame, n: ast.Node, labels: []const str) -> (Completion, err) {
    let saved = f.env
    let head = f.prog.nodes[usize(n.a)]
    var decl_mode = 0u8
    var lexical = false
    var target_id = n.a
    var flags = B_TDZ
    if head.kind == ast.N_VAR {
        target_id = f.prog.nodes[usize(f.prog.kids[usize(head.a)])].a
        if head.op == ast.D_VAR {
            decl_mode = 1u8
        } else if head.op == ast.D_LET {
            decl_mode = 6u8
            lexical = true
        } else {
            decl_mode = 7u8
            lexical = true
            flags = flags | B_CONST | B_STRICT_CONST
        }
    }
    // Annex B.3.5: `for (var x = init in obj)` evaluates the initialiser once, before the iterated expression.
    if n.kind == ast.N_FORIN && head.kind == ast.N_VAR && head.op == ast.D_VAR {
        let dn0 = f.prog.nodes[usize(f.prog.kids[usize(head.a)])]
        if dn0.b != ast.NONE {
            let (iv, ive) = eval_named(it, f, dn0.b, target_name(f, dn0.a))
            if ive != ok { ret (normal(), ive) }
            let ibe = bind_pattern(it, f, dn0.a, iv, 1u8)
            if ibe != ok { ret (normal(), ibe) }
        }
    }
    // The iterated expression is evaluated with the loop variables in their dead zone.
    if lexical {
        f.env = new_env(it, saved)
        let de = declare_pattern_names(it, f, target_id, flags)
        if de != ok {
            f.env = saved
            ret (normal(), de)
        }
    }
    let (coll, ce) = eval(it, f, n.b)
    f.env = saved
    if ce != ok { ret (normal(), ce) }
    var last = undefv()
    if n.kind == ast.N_FORIN {
        if is_nullish(coll) { ret (Completion { kind: CK_NORMAL, value: undefv(), label: "" }, ok) }
        let (co, coe) = to_object(it, coll)
        if coe != ok { ret (normal(), coe) }
        // Enumerable string keys along the prototype chain, each name once.
        let (seen_l, sle) = list.init[Key](it.a, 8usize)
        var seen = seen_l
        var cur = co
        var guard = 0u32
        while guard < 10000u32 {
            guard += 1u32
            let (keys, ke) = own_keys(it, cur)
            if ke != ok { ret (normal(), ke) }
            var i = 0usize
            while i < keys.len {
                let key = keys[i]
                i += 1usize
                if is_symbol_key(key) { continue }
                var dup = false
                var s = 0usize
                while s < seen.len {
                    if keys_equal(seen.items[s], key) { dup = true }
                    s += 1usize
                }
                if dup { continue }
                let (p, found, goe) = get_own_e(it, cur, key)
                if goe != ok { ret (normal(), goe) }
                if !found { continue }
                let pe = list.push[Key](&seen, key)
                if (p.flags & P_ENUMERABLE) == 0u8 { continue }
                let (bc, be) = for_body(it, f, n, target_id, str_value(key.name), decl_mode, lexical, flags, saved)
                if be != ok { ret (normal(), be) }
                if !is_empty_value(bc.value) { last = bc.value }
                if bc.kind != CK_NORMAL {
                    let (leave, prop) = loop_exit(bc, labels)
                    if prop { ret (upd(bc, last), ok) }
                    if leave {
                        var done = normal()
                        done.value = last
                        ret (done, ok)
                    }
                }
            }
            let (pv, pve) = proto_get(it, cur)
            if pve != ok { ret (normal(), pve) }
            if !is_object(pv) { break }
            cur = as_object(pv)
        }
        var res = normal()
        res.value = last
        ret (res, ok)
    }
    if (n.flags & ast.F_ASYNC) != 0u16 {
        let (aiter, aie) = get_async_iterator(it, coll)
        if aie != ok { ret (normal(), aie) }
        while true {
            let (av, adone, ase) = async_iterator_step(it, f, aiter)
            if ase != ok { ret (normal(), ase) }
            if adone { break }
            let (abc, abe) = for_body(it, f, n, target_id, av, decl_mode, lexical, flags, saved)
            if abe != ok {
                // The loop body's own throw wins over anything closing the iterator reports.
                let saved_thrown = it.thrown
                let acl = async_iterator_close(it, f, aiter)
                if abe == Throw { it.thrown = saved_thrown }
                ret (normal(), abe)
            }
            if !is_empty_value(abc.value) { last = abc.value }
            if abc.kind != CK_NORMAL {
                let (aleave, aprop) = loop_exit(abc, labels)
                if aleave || aprop {
                    let acl2 = async_iterator_close(it, f, aiter)
                    if acl2 != ok { ret (normal(), acl2) }
                }
                if aprop { ret (upd(abc, last), ok) }
                if aleave { break }
            }
        }
        var ares = normal()
        ares.value = last
        ret (ares, ok)
    }
    // for-of
    let (iter, ie) = get_iterator(it, coll)
    if ie != ok { ret (normal(), ie) }
    while true {
        let (v, done, se) = iterator_step(it, iter)
        if se != ok { ret (normal(), se) }
        if done { break }
        let (bc2, be2) = for_body(it, f, n, target_id, v, decl_mode, lexical, flags, saved)
        if be2 != ok {
            ret (normal(), iterator_close_for(it, iter, be2))
        }
        if !is_empty_value(bc2.value) { last = bc2.value }
        if bc2.kind != CK_NORMAL {
            let (leave2, prop2) = loop_exit(bc2, labels)
            if leave2 || prop2 {
                let cle2 = iterator_close(it, iter)
                if cle2 != ok { ret (normal(), cle2) }
            }
            if prop2 { ret (upd(bc2, last), ok) }
            if leave2 { break }
        }
    }
    var res2 = normal()
    res2.value = last
    ret (res2, ok)
}

fn for_body(it: *Interp, f: *Frame, n: ast.Node, target_id: u32, v: Value, decl_mode: u8, lexical: bool, flags: u8, saved: *Env) -> (Completion, err) {
    if lexical {
        f.env = new_env(it, saved)
        let de = declare_pattern_names(it, f, target_id, flags)
        if de != ok {
            f.env = saved
            ret (normal(), de)
        }
    }
    let be = bind_pattern(it, f, target_id, v, decl_mode)
    if be != ok {
        f.env = saved
        ret (normal(), be)
    }
    let head = f.prog.nodes[usize(n.a)]
    if head.kind == ast.N_VAR && (head.flags & ast.F_USING) != 0u16 {
        // `for (using x of ...)`: the binding is disposed at the end of each iteration.
        let (sl, sle) = list.init[DispRes](it.a, 1usize)
        var scope = sl
        let saved_disp = f.disp
        let saved_has = f.has_disp
        f.disp = &scope
        f.has_disp = true
        let ue = add_disposable(it, f, v, (head.flags & ast.F_AWAIT_USING) != 0u16)
        var uc = normal()
        var ux: err = ue
        if ue == ok {
            let (c3, e3) = exec(it, f, n.c)
            uc = c3
            ux = e3
        }
        f.disp = saved_disp
        f.has_disp = saved_has
        f.env = saved
        let (c4, e4) = dispose_scope(it, f, &scope, uc, ux)
        ret (c4, e4)
    }
    let (c, e) = exec(it, f, n.c)
    f.env = saved
    ret (c, e)
}

fn is_reference_error(it: *Interp) -> bool {
    if !is_object(it.thrown) { ret false }
    var cur = as_object(it.thrown)
    var guard = 0u32
    while guard < 1000u32 {
        guard += 1u32
        if !cur.has_proto { ret false }
        cur = cur.proto
        if cur == it.protos.reference_error { ret true }
    }
    ret false
}

fn exec_try(it: *Interp, f: *Frame, n: ast.Node) -> (Completion, err) {
    let saved_env = f.env
    let saved_depth = it.depth
    let guarded = n.b != ast.NONE || n.c != ast.NONE
    if guarded { f.no_tail += 1u32 }
    var (c, e) = exec(it, f, n.a)
    if guarded { f.no_tail -= 1u32 }
    if e == Throw && n.b != ast.NONE {
        // Catch: bind the parameter in a fresh scope.
        let caught = it.thrown
        f.env = saved_env
        it.depth = saved_depth
        let cn = f.prog.nodes[usize(n.b)]
        let ce = new_env(it, saved_env)
        f.env = ce
        var pe: err = ok
        if cn.a != ast.NONE {
            let de = declare_pattern_names(it, f, cn.a, 0u8)
            if de != ok { pe = de } else { pe = bind_pattern(it, f, cn.a, caught, 6u8) }
            // Annex B.3.4: a simple catch parameter may be redeclared by a `var` of a direct eval, so it is not a lexical binding for that check.
            if pe == ok && f.prog.nodes[usize(cn.a)].kind == ast.N_IDENT {
                let (cat, cfound) = env_index(f.env, f.prog.nodes[usize(cn.a)].text)
                if cfound { f.env.vars.items[cat].flags = f.env.vars.items[cat].flags & (255u8 - B_LEX) }
            }
        }
        if pe != ok {
            c = normal()
            e = pe
        } else {
            if n.c != ast.NONE { f.no_tail += 1u32 }
            let (cb, cbe) = exec_block(it, f, f.prog.nodes[usize(cn.b)])
            if n.c != ast.NONE { f.no_tail -= 1u32 }
            c = cb
            e = cbe
        }
        f.env = saved_env
    }
    if n.c != ast.NONE {
        // finally: runs whatever happened; its own abrupt completion wins.
        let pending_thrown = it.thrown
        let saved_depth2 = it.depth
        f.env = saved_env
        it.depth = saved_depth
        let (fc, fe) = exec_block(it, f, f.prog.nodes[usize(n.c)])
        f.env = saved_env
        if fe != ok { ret (normal(), fe) }
        if fc.kind != CK_NORMAL { ret (upd(fc, undefv()), ok) }
        it.thrown = pending_thrown
    }
    if e == ok { ret (upd(c, undefv()), e) }
    ret (c, e)
}

fn exec_switch(it: *Interp, f: *Frame, n: ast.Node, labels: []const str) -> (Completion, err) {
    let (d, de) = eval(it, f, n.a)
    if de != ok { ret (normal(), de) }
    let saved = f.env
    f.env = new_env(it, saved)
    // Lexical declarations of every case share one scope.
    var ci = 0usize
    while ci < usize(n.c) {
        let cn = f.prog.nodes[usize(f.prog.kids[usize(n.b) + ci])]
        let he = hoist_declarations(it, f, cn.b, cn.c)
        if he != ok {
            f.env = saved
            ret (normal(), he)
        }
        ci += 1usize
    }
    var start = 0usize
    var matched = false
    var default_at = usize(n.c)
    var i = 0usize
    while i < usize(n.c) && !matched {
        let cn2 = f.prog.nodes[usize(f.prog.kids[usize(n.b) + i])]
        if cn2.a == ast.NONE {
            default_at = i
        } else {
            let (tv, te) = eval(it, f, cn2.a)
            if te != ok {
                f.env = saved
                ret (normal(), te)
            }
            if strict_equals(d, tv) {
                start = i
                matched = true
            }
        }
        i += 1usize
    }
    if !matched {
        if default_at == usize(n.c) {
            f.env = saved
            var swc = normal()
            swc.value = undefv()
            ret (swc, ok)
        }
        start = default_at
    }
    var last = undefv()
    var j = start
    while j < usize(n.c) {
        let cn3 = f.prog.nodes[usize(f.prog.kids[usize(n.b) + j])]
        var s = 0usize
        while s < usize(cn3.c) {
            let (c, e) = exec(it, f, f.prog.kids[usize(cn3.b) + s])
            if e != ok {
                f.env = saved
                ret (normal(), e)
            }
            if !is_empty_value(c.value) { last = c.value }
            if c.kind != CK_NORMAL {
                f.env = saved
                if c.kind == CK_BREAK && c.label.len == 0usize {
                    var out = normal()
                    out.value = last
                    ret (out, ok)
                }
                if c.kind == CK_BREAK {
                    var q = 0usize
                    while q < labels.len {
                        if str.eq(labels[q], c.label) {
                            var slc = normal()
                            slc.value = last
                            ret (slc, ok)
                        }
                        q += 1usize
                    }
                }
                ret (upd(c, last), ok)
            }
            s += 1usize
        }
        j += 1usize
    }
    f.env = saved
    var res = normal()
    res.value = last
    ret (res, ok)
}

// --- programs

fn new_frame_global(it: *Interp, prog: *const ast.Program) -> Frame {
    var f: Frame = zero
    f.prog = prog
    f.env = it.global_env
    f.this_val = obj_value(it.global)
    f.has_this = true
    f.new_target = undefv()
    ret f
}

// [[VarNames]] of the global environment: every name a script or an eval declared with `var` or a function declaration.
fn note_var_name(it: *Interp, name: str) {
    if !it.var_names_init {
        let (l, le) = list.init[str](it.a, 16usize)
        it.var_names = l
        it.var_names_init = true
    }
    var i = 0usize
    while i < it.var_names.len {
        if str.eq(it.var_names.items[i], name) { ret }
        i += 1usize
    }
    let pe = list.push[str](&it.var_names, name)
}

fn has_var_name(it: *Interp, name: str) -> bool {
    if !it.var_names_init { ret false }
    var i = 0usize
    while i < it.var_names.len {
        if str.eq(it.var_names.items[i], name) { ret true }
        i += 1usize
    }
    ret false
}

fn has_lexical_global(it: *Interp, name: str) -> bool {
    let (at, found) = env_index(it.global_env, name)
    ret found && (it.global_env.vars.items[at].flags & B_LEX) != 0u8
}

// A global property that cannot be deleted (and so may not be shadowed by a lexical declaration).
fn has_restricted_global(it: *Interp, name: str) -> bool {
    let (p, found) = get_own(it, it.global, key_of(name))
    ret found && (p.flags & P_CONFIGURABLE) == 0u8
}

fn can_declare_global_function(it: *Interp, name: str) -> bool {
    let (p, found) = get_own(it, it.global, key_of(name))
    if !found { ret it.global.extensible }
    if (p.flags & P_CONFIGURABLE) != 0u8 { ret true }
    ret (p.flags & P_ACCESSOR) == 0u8 && (p.flags & P_WRITABLE) != 0u8 && (p.flags & P_ENUMERABLE) != 0u8
}

fn can_declare_global_var(it: *Interp, name: str) -> bool {
    let (p, found) = get_own(it, it.global, key_of(name))
    if found { ret true }
    ret it.global.extensible
}

// CreateGlobalFunctionBinding: `configurable` is true for eval-declared functions.
fn global_function_binding(it: *Interp, name: str, fo: *Obj, configurable: bool) -> err {
    let key = key_of(name)
    let (p, found) = get_own(it, it.global, key)
    if !found || (p.flags & P_CONFIGURABLE) != 0u8 {
        var fl = P_WRITABLE | P_ENUMERABLE
        if configurable { fl = fl | P_CONFIGURABLE }
        let (dr, de) = define_own(it, it.global, key, data_desc(obj_value(fo), fl))
        if de != ok { ret de }
        if !dr { ret throw_type(it, str_concat3(it, "Cannot redefine property: ", name, "")) }
    } else {
        var vd = empty_desc()
        vd.value = obj_value(fo)
        vd.has_value = true
        let (dr2, de2) = define_own(it, it.global, key, vd)
        if de2 != ok { ret de2 }
    }
    let (sr, se) = set_prop(it, it.global, key, obj_value(fo), obj_value(it.global))
    ret se
}

fn collect_pattern_names(f: *const Frame, pid: u32, out: *list.List[str]) {
    if pid == ast.NONE { ret }
    let pn = f.prog.nodes[usize(pid)]
    if pn.kind == ast.N_IDENT {
        let pe = list.push[str](out, pn.text)
        ret
    }
    if pn.kind == ast.N_ARRAY || pn.kind == ast.N_OBJECT {
        var i = 0usize
        while i < usize(pn.b) {
            collect_pattern_names(f, f.prog.kids[usize(pn.a) + i], out)
            i += 1usize
        }
        ret
    }
    if pn.kind == ast.N_PROP { collect_pattern_names(f, pn.b, out) }
    if pn.kind == ast.N_ASSIGN { collect_pattern_names(f, pn.a, out) }
    if pn.kind == ast.N_SPREAD { collect_pattern_names(f, pn.a, out) }
}

// GlobalDeclarationInstantiation, steps that can fail: nothing is created until every check has passed.
fn global_declaration_checks(it: *Interp, f: *Frame, root: ast.Node) -> err {
    let (ll, lle) = list.init[str](it.a, 8usize)
    var lex = ll
    var i = 0usize
    while i < usize(root.b) {
        let sn = f.prog.nodes[usize(f.prog.kids[usize(root.a) + i])]
        i += 1usize
        if sn.kind == ast.N_VAR && sn.op != ast.D_VAR {
            var d = 0usize
            while d < usize(sn.b) {
                let dn = f.prog.nodes[usize(f.prog.kids[usize(sn.a) + d])]
                collect_pattern_names(f, dn.a, &lex)
                d += 1usize
            }
        } else if sn.kind == ast.N_CLASS && (sn.flags & ast.F_DECL) != 0u16 {
            let pe = list.push[str](&lex, sn.text)
        }
    }
    var k = 0usize
    while k < lex.len {
        let name = lex.items[k]
        k += 1usize
        if has_lexical_global(it, name) || has_restricted_global(it, name) {
            ret throw_syntax(it, str_concat3(it, "Identifier '", name, "' has already been declared"))
        }
    }
    var h = 0usize
    while h < usize(root.hoist_count) {
        let hn = f.prog.nodes[usize(f.prog.kids[usize(root.hoist_first) + h])]
        h += 1usize
        if has_lexical_global(it, hn.text) { ret throw_syntax(it, str_concat3(it, "Identifier '", hn.text, "' has already been declared")) }
    }
    // Functions (the last declaration of a name wins), then plain vars.
    var fi = 0usize
    while fi < usize(root.b) {
        let fnode = f.prog.nodes[usize(f.prog.kids[usize(root.a) + fi])]
        fi += 1usize
        if fnode.kind == ast.N_FUNC && (fnode.flags & ast.F_DECL) != 0u16 {
            if has_lexical_global(it, fnode.text) { ret throw_syntax(it, str_concat3(it, "Identifier '", fnode.text, "' has already been declared")) }
            if !can_declare_global_function(it, fnode.text) { ret throw_type(it, str_concat3(it, "Cannot declare global function '", fnode.text, "'")) }
        }
    }
    h = 0usize
    while h < usize(root.hoist_count) {
        let hn3 = f.prog.nodes[usize(f.prog.kids[usize(root.hoist_first) + h])]
        h += 1usize
        if hn3.kind != ast.N_FUNC {
            if !can_declare_global_var(it, hn3.text) { ret throw_type(it, str_concat3(it, "Cannot declare global variable '", hn3.text, "'")) }
        }
    }
    ret ok
}

// Runs a parsed script in the global scope; answers the completion value of its last statement.
fn run_program(it: *Interp, prog: *const ast.Program) -> (Value, err) {
    let root = prog.nodes[usize(prog.root)]
    var f = new_frame_global(it, prog)
    f.strict = (root.flags & ast.F_STRICT) != 0u16
    try global_declaration_checks(it, &f, root)
    // Top-level `var`s and functions become properties of the global object; let/const live in the global environment.
    var h = 0usize
    while h < usize(root.hoist_count) {
        let hid = prog.kids[usize(root.hoist_first) + h]
        let name = prog.nodes[usize(hid)].text
        let skip_b = prog.nodes[usize(hid)].kind == ast.N_FUNC && prog.nodes[usize(hid)].op == 2u8
        if !skip_b && !has_own(it, it.global, key_of(name)) {
            try define_data(it, it.global, key_of(name), undefv(), P_WRITABLE | P_ENUMERABLE)
        }
        if !skip_b { note_var_name(it, name) }
        h += 1usize
    }
    var i = 0usize
    while i < usize(root.b) {
        let sid = prog.kids[usize(root.a) + i]
        let sn = prog.nodes[usize(sid)]
        i += 1usize
        if sn.kind == ast.N_FUNC && (sn.flags & ast.F_DECL) != 0u16 {
            let (fo, fe) = make_function(it, &f, sid)
            if fe != ok { ret (undefv(), fe) }
            try global_function_binding(it, sn.text, fo, false)
        }
    }
    try hoist_lexical_only(it, &f, root.a, root.b)
    var last = undefv()
    var k = 0usize
    while k < usize(root.b) {
        let (c, e) = exec(it, &f, prog.kids[usize(root.a) + k])
        if e != ok { ret (undefv(), e) }
        if !is_empty_value(c.value) { last = c.value }
        k += 1usize
    }
    ret (last, ok)
}

// let/const/class of a script (functions were already created on the global object).
fn hoist_lexical_only(it: *Interp, f: *Frame, first: u32, count: u32) -> err {
    var i = 0usize
    while i < usize(count) {
        let sn = f.prog.nodes[usize(f.prog.kids[usize(first) + i])]
        i += 1usize
        if sn.kind == ast.N_VAR && sn.op != ast.D_VAR {
            var flags = B_TDZ
            if sn.op == ast.D_CONST { flags = flags | B_CONST | B_STRICT_CONST }
            var d = 0usize
            while d < usize(sn.b) {
                let dn = f.prog.nodes[usize(f.prog.kids[usize(sn.a) + d])]
                try declare_pattern_names(it, f, dn.a, flags)
                d += 1usize
            }
        } else if sn.kind == ast.N_CLASS && (sn.flags & ast.F_DECL) != 0u16 {
            try declare(it, f.env, sn.text, undefv(), B_TDZ)
        }
    }
    ret ok
}

// Parses and runs `source` as a script. Syntax errors surface as a thrown SyntaxError.
fn eval_source(it: *Interp, source: str) -> (Value, err) {
    let (parsed, pe) = jsparse.parse_program(it.a, source)
    if pe != ok { ret (undefv(), throw_syntax(it, str_concat(it, "SyntaxError: ", parsed.message))) }
    let (cell, ce) = mem.alloc[ast.Program](it.a, 1usize)
    if ce != ok { ret (undefv(), throw_range(it, "out of memory")) }
    cell[0usize] = parsed.program
    cell[0usize].url = it.script_url
    cell[0usize].internal = it.loading_internal
    let (rt1, re1) = run_program(it, &cell[0usize])
    ret (rt1, re1)
}

// A parsed program that several realms can run (the tree is read-only), so each frame need not parse the page runtime again.
fn parse_shared(it: *Interp, source: str) -> (*void, err) {
    let (parsed, pe) = jsparse.parse_program(it.a, source)
    if pe != ok { ret (mem.cast[*void](it), throw_syntax(it, str_concat(it, "SyntaxError: ", parsed.message))) }
    let (cell, ce) = mem.alloc[ast.Program](it.a, 1usize)
    if ce != ok { ret (mem.cast[*void](it), throw_range(it, "out of memory")) }
    cell[0usize] = parsed.program
    cell[0usize].url = it.script_url
    ret (mem.cast[*void](&cell[0usize]), ok)
}

fn run_shared(it: *Interp, prog: *void) -> (Value, err) {
    let (r, e) = run_program(it, mem.cast[*ast.Program](prog))
    ret (r, e)
}

// Indirect eval: the code runs in the global scope as an eval (its own lexical scope, configurable var bindings).
fn indirect_eval(it: *Interp, arg: Value) -> (Value, err) {
    if !is_string(arg) { ret (arg, ok) }
    if it.gprog == zero_prog() {
        let (parsed, pe) = jsparse.parse_program(it.a, "")
        if pe != ok { ret (undefv(), throw_syntax(it, "cannot start eval")) }
        let (cell, ce) = mem.alloc[ast.Program](it.a, 1usize)
        if ce != ok { ret (undefv(), throw_range(it, "out of memory")) }
        cell[0usize] = parsed.program
        cell[0usize].url = it.script_url
        it.gprog = &cell[0usize]
    }
    var gf = new_frame_global(it, it.gprog)
    let (v, e) = direct_eval(it, &gf, arg)
    ret (v, e)
}

fn zero_prog() -> *ast.Program {
    var z: *ast.Program = zero
    ret z
}

// `eval(source)` called directly: runs in the caller's scope (a fresh scope in strict code).
fn direct_eval(it: *Interp, f: *Frame, arg: Value) -> (Value, err) {
    if !is_string(arg) { ret (arg, ok) }
    if it.no_eval { ret (undefv(), throw_value(it, make_error(it, it.protos.eval_error, "Refused to evaluate a string as JavaScript because 'unsafe-eval' is not an allowed source of script in the Content Security Policy"))) }
    let source = value_str(arg)
    var eo: early.EvalOpts = zero
    eo.strict = f.strict
    eo.super_prop = f.has_home
    if f.has_func {
        let fnode = f.func.prog.nodes[usize(f.func.node)]
        eo.new_target = (fnode.flags & ast.F_ARROW) == 0u16 || (fnode.flags & ast.F_METHOD) != 0u16 || f.func.bound_target != null_obj()
        eo.super_call = f.func.ctor_kind == K_DERIVED
        eo.in_field_init = (fnode.flags & ast.F_METHOD) != 0u16 && (fnode.flags & ast.F_ARROW) != 0u16 && (fnode.flags & ast.F_EXPR_BODY) != 0u16
    }
    var pnames: list.List[str] = zero
    let (pl, ple) = list.init[str](it.a, 4usize)
    pnames = pl
    var pe_env = f.env
    let zenv = null_env()
    while pe_env != zenv {
        var vi = 0usize
        while vi < pe_env.vars.len {
            let vn = pe_env.vars.items[vi].name
            if vn.len > 1usize && vn[0usize] == 35u8 { let pp = list.push[str](&pnames, vn[1usize..]) }
            vi += 1usize
        }
        pe_env = pe_env.parent
    }
    eo.privates = list.slice_const[str](&pnames)
    let (parsed, pe) = jsparse.parse_eval(it.a, source, &eo)
    let first_eval = it.eval_probe
    it.eval_probe = false
    if pe != ok && first_eval { it.eval_early = true }
    if pe != ok { ret (undefv(), throw_syntax(it, str_concat(it, "SyntaxError: ", parsed.message))) }
    let (cell, ce) = mem.alloc[ast.Program](it.a, 1usize)
    if ce != ok { ret (undefv(), throw_range(it, "out of memory")) }
    cell[0usize] = parsed.program
    cell[0usize].url = f.prog.url
    let prog = &cell[0usize]
    let root = prog.nodes[usize(prog.root)]
    var g: Frame = zero
    g.prog = prog
    g.env = new_env(it, f.env)
    ensure_this_cell(it, f)
    g.this_val = f.this_val
    g.has_this = f.has_this
    g.this_cell = f.this_cell
    g.func = f.func
    g.has_func = f.has_func
    g.new_target = f.new_target
    g.home = f.home
    g.has_home = f.has_home
    g.strict = f.strict || (root.flags & ast.F_STRICT) != 0u16
    g.env.is_var = g.strict
    var tgt = g.env
    if !g.strict {
        tgt = f.env
        let z = null_env()
        while tgt.parent != z && !env_is_var_scope(it, tgt) { tgt = tgt.parent }
    }
    // An eval in a parameter expression declares into the parameter scope, but may not redeclare `arguments`.
    let var_limit = tgt
    var param_eval = false
    if !g.strict && tgt.in_params {
        param_eval = true
    }
    if !g.strict {
        // EvalDeclarationInstantiation: a `var` / function name may not collide with a lexical binding between here and the variable scope.
        var ch = 0usize
        while ch < usize(root.hoist_count) {
            let cnode = prog.nodes[usize(prog.kids[usize(root.hoist_first) + ch])]
            let cname = cnode.text
            if param_eval && str.eq(cname, "arguments") {
                let (aat, afound) = env_index(var_limit, "arguments")
                if afound || var_limit.owns_arguments { ret (undefv(), throw_syntax(it, "Identifier 'arguments' has already been declared")) }
            }
            var ce2 = f.env
            if cnode.kind == ast.N_FUNC && cnode.op == 2u8 { ce2 = null_env() }
            let zv = null_env()
            while ce2 != zv {
                let (cat, cfound) = env_index(ce2, cname)
                if cfound && (ce2.vars.items[cat].flags & B_LEX) != 0u8 { ret (undefv(), throw_syntax(it, str_concat3(it, "Identifier '", cname, "' has already been declared"))) }
                if ce2 == var_limit { break }
                ce2 = ce2.parent
            }
            ch += 1usize
        }
    }
    if !g.strict && tgt.parent == null_env() {
        // CanDeclareGlobalFunction / CanDeclareGlobalVar: nothing is created when one fails.
        var cf = 0usize
        while cf < usize(root.b) {
            let fnode2 = prog.nodes[usize(prog.kids[usize(root.a) + cf])]
            cf += 1usize
            if fnode2.kind == ast.N_FUNC && (fnode2.flags & ast.F_DECL) != 0u16 {
                if !can_declare_global_function(it, fnode2.text) { ret (undefv(), throw_type(it, str_concat3(it, "Cannot declare global function '", fnode2.text, "'"))) }
            }
        }
        var cv = 0usize
        while cv < usize(root.hoist_count) {
            let vnode = prog.nodes[usize(prog.kids[usize(root.hoist_first) + cv])]
            cv += 1usize
            if vnode.kind != ast.N_FUNC && !can_declare_global_var(it, vnode.text) {
                ret (undefv(), throw_type(it, str_concat3(it, "Cannot declare global variable '", vnode.text, "'")))
            }
        }
    }
    var h = 0usize
    while h < usize(root.hoist_count) {
        let hid = prog.kids[usize(root.hoist_first) + h]
        let name = prog.nodes[usize(hid)].text
        if prog.nodes[usize(hid)].kind == ast.N_FUNC && prog.nodes[usize(hid)].op == 2u8 {
            h += 1usize
            continue
        }
        // `var`s of sloppy direct eval land in the caller's variable scope.
        if tgt.parent == null_env() {
            if !has_own(it, it.global, key_of(name)) { try define_data(it, it.global, key_of(name), undefv(), P_DEFAULT) }
            note_var_name(it, name)
        } else {
            try declare_var_deletable(it, tgt, name)
        }
        h += 1usize
    }
    // Functions a sloppy direct eval declares are as deletable as its vars (unless the scope already had the name).
    var fresh_fns: [32]str = zero
    var fresh_n = 0usize
    if !g.strict && tgt.parent != null_env() {
        var fz = 0usize
        while fz < usize(root.b) && fresh_n < 32usize {
            let fnode3 = prog.nodes[usize(prog.kids[usize(root.a) + fz])]
            fz += 1usize
            if fnode3.kind == ast.N_FUNC && (fnode3.flags & ast.F_DECL) != 0u16 {
                let (fat, ffound) = env_index(tgt, fnode3.text)
                if !ffound {
                    fresh_fns[fresh_n] = fnode3.text
                    fresh_n += 1usize
                }
            }
        }
    }
    var lex_scope = null_env()
    if !g.strict { lex_scope = tgt }
    try hoist_declarations_in(it, &g, root.a, root.b, lex_scope)
    var fm = 0usize
    while fm < fresh_n {
        let (mat, mfound) = env_index(tgt, fresh_fns[fm])
        if mfound { tgt.vars.items[mat].flags = tgt.vars.items[mat].flags | B_DELETABLE }
        fm += 1usize
    }
    var last = undefv()
    var k = 0usize
    while k < usize(root.b) {
        let (c, e) = exec(it, &g, prog.kids[usize(root.a) + k])
        if e != ok { ret (undefv(), e) }
        if !is_empty_value(c.value) { last = c.value }
        k += 1usize
    }
    ret (last, ok)
}

fn env_is_var_scope(it: *Interp, e: *Env) -> bool {
    // A function call's scope holds its parameters or `arguments`; the global scope has no parent.
    ret e.is_var || e.parent == null_env()
}

// --- coroutines: generators and async functions
//
// A generator (and an async function) runs its body on a thread of its own that hands control back and forth with its caller
// through two events, so exactly one of them runs at any instant and the interpreter needs no locking. `gen_resume` switches
// into the body; `gen_yield` switches back out. An abandoned generator leaves its thread parked until the process ends.

error GenReturn

type GenState = struct {
    it: *Interp, frame: Frame, body: u32, expr_body: bool, kind: u8,
    state: u8, mode: u8, send: Value, out: Value, out_raw: bool, out_err: err, ret_val: Value,
    gen_ev: sync.Event, caller_ev: sync.Event, started: bool, saved_depth: u32,
    promise: *Obj, awaiting: bool, owner: *Obj, queue: list.List[AgRequest], busy: bool, module_body: bool
}

// Generator states.
const GS_START: u8 = 0u8
const GS_SUSPENDED: u8 = 1u8
const GS_RUNNING: u8 = 2u8
const GS_DONE: u8 = 3u8

// Resume modes.
const RM_NEXT: u8 = 0u8
const RM_THROW: u8 = 1u8
const RM_RETURN: u8 = 2u8
const RM_KILL: u8 = 3u8

fn gen_state_of(f: *const Frame) -> *GenState { ret mem.cast[*GenState](f.gen) }

fn gen_thread_main(gs: *GenState) {
    let it = gs.it
    gs.state = GS_RUNNING
    var result = undefv()
    var e: err = ok
    if gs.expr_body {
        let (v, ve) = eval(it, &gs.frame, gs.body)
        result = v
        e = ve
    } else if gs.module_body {
        let (mc, mce) = exec_module_statements(it, &gs.frame, gs.body)
        e = mce
    } else {
        let (c, ce) = exec_body(it, &gs.frame, gs.body)
        e = ce
        if ce == ok && c.kind == CK_RETURN { result = c.value }
    }
    if e == GenReturn {
        result = gs.ret_val
        e = ok
    }
    gs.out = result
    gs.out_err = e
    gs.out_raw = false
    gs.state = GS_DONE
    sync.event_set(&gs.caller_ev)
}

// Switches into the coroutine with `mode`/`val`; answers (value, done, error).
fn gen_resume(it: *Interp, gs: *GenState, mode: u8, val: Value) -> (Value, bool, err) {
    if gs.state == GS_RUNNING { ret (undefv(), true, throw_type(it, "Generator is already running")) }
    if gs.state == GS_DONE {
        if mode == RM_THROW { ret (undefv(), true, throw_value(it, val)) }
        if mode == RM_RETURN { ret (val, true, ok) }
        ret (undefv(), true, ok)
    }
    if gs.state == GS_START {
        if mode == RM_THROW {
            gs.state = GS_DONE
            ret (undefv(), true, throw_value(it, val))
        }
        if mode == RM_RETURN {
            gs.state = GS_DONE
            ret (val, true, ok)
        }
    }
    let saved_depth = it.depth
    let saved_callee = it.callee
    let saved_nt = it.new_target
    let saved_has = it.has_new_target
    gs.mode = mode
    gs.send = val
    gs.state = GS_RUNNING
    if !gs.started {
        gs.started = true
        let (th, te) = thread.spawn[GenState](gen_thread_main, gs, 16777216usize)
        if te != ok {
            gs.state = GS_DONE
            ret (undefv(), true, throw_range(it, "cannot start generator thread"))
        }
        let de = thread.detach(th)
        let ge = list.push[*GenState](&root_realm(it).gens, gs)
    } else {
        sync.event_set(&gs.gen_ev)
    }
    sync.event_wait(&gs.caller_ev)
    it.depth = saved_depth
    it.callee = saved_callee
    it.new_target = saved_nt
    it.has_new_target = saved_has
    if gs.state == GS_DONE {
        if gs.out_err != ok { ret (undefv(), true, gs.out_err) }
        ret (gs.out, true, ok)
    }
    ret (gs.out, false, ok)
}

// Called on the coroutine's thread: hands `v` to the resumer and waits to be resumed; answers (mode, sent value).
fn gen_suspend(it: *Interp, gs: *GenState, v: Value, raw: bool) -> (u8, Value) {
    gs.out = v
    gs.out_raw = raw
    gs.state = GS_SUSPENDED
    gs.saved_depth = it.depth
    sync.event_set(&gs.caller_ev)
    sync.event_wait(&gs.gen_ev)
    if gs.mode == RM_KILL {
        gs.state = GS_DONE
        sync.event_set(&gs.caller_ev)
        var never = sync.event(false, false)
        sync.event_wait(&never)
    }
    it.depth = gs.saved_depth
    ret (gs.mode, gs.send)
}

// Parks every abandoned generator thread of the realm on its own stack, off the arena, so the arena can be reset: a thread left waiting on an event
// word in reset memory is woken by whatever event later lands at that address.
fn shutdown_generators(it: *Interp) {
    let root = root_realm(it)
    var i = 0usize
    while i < root.gens.len {
        let gs = root.gens.items[i]
        if gs.state == GS_SUSPENDED {
            gs.mode = RM_KILL
            sync.event_set(&gs.gen_ev)
            sync.event_wait(&gs.caller_ev)
        }
        i += 1usize
    }
    root.gens.len = 0usize
}

// `yield v` inside a generator body.
fn gen_yield(it: *Interp, f: *Frame, v: Value) -> (Value, err) {
    if !f.has_gen { ret (undefv(), throw_syntax(it, "yield outside a generator")) }
    let gs = gen_state_of(f)
    var yielded = v
    if gs.kind == 2u8 {
        let (av, ae) = await_value(it, f, v)
        if ae != ok { ret (undefv(), ae) }
        yielded = av
    }
    let (mode, sent) = gen_suspend(it, gs, yielded, false)
    if mode == RM_NEXT { ret (sent, ok) }
    if mode == RM_THROW { ret (undefv(), throw_value(it, sent)) }
    var rv = sent
    if gs.kind == 2u8 {
        let (rav, rae) = await_value(it, f, sent)
        if rae != ok { ret (undefv(), rae) }
        rv = rav
    }
    gs.ret_val = rv
    ret (undefv(), GenReturn)
}

fn gen_yield_star(it: *Interp, f: *Frame, iterable: Value) -> (Value, err) {
    if !f.has_gen { ret (undefv(), throw_syntax(it, "yield outside a generator")) }
    let gs = gen_state_of(f)
    let (iter, ie) = get_iterator(it, iterable)
    if ie != ok { ret (undefv(), ie) }
    var mode = RM_NEXT
    var received = undefv()
    while true {
        var r = undefv()
        if mode == RM_NEXT {
            let (rv, re) = call_function(it, iter.next, iter.obj, one_arg(it, received))
            if re != ok { ret (undefv(), re) }
            r = rv
        } else if mode == RM_THROW {
            let (tm, tme) = get_value(it, iter.obj, key_of("throw"))
            if tme != ok { ret (undefv(), tme) }
            if is_nullish(tm) {
                let ce = iterator_close(it, iter)
                if ce != ok { ret (undefv(), ce) }
                ret (undefv(), throw_type(it, "The iterator does not provide a 'throw' method"))
            }
            let (rv2, re2) = call_function(it, tm, iter.obj, one_arg(it, received))
            if re2 != ok { ret (undefv(), re2) }
            r = rv2
        } else {
            let (rm, rme) = get_value(it, iter.obj, key_of("return"))
            if rme != ok { ret (undefv(), rme) }
            if is_nullish(rm) {
                gs.ret_val = received
                ret (undefv(), GenReturn)
            }
            let (rv3, re3) = call_function(it, rm, iter.obj, one_arg(it, received))
            if re3 != ok { ret (undefv(), re3) }
            if !is_object(rv3) { ret (undefv(), throw_type(it, "iterator result is not an object")) }
            let (dv, de) = get_value(it, rv3, key_of("done"))
            if de != ok { ret (undefv(), de) }
            if to_boolean(dv) {
                let (vv, ve) = get_value(it, rv3, key_of("value"))
                if ve != ok { ret (undefv(), ve) }
                gs.ret_val = vv
                ret (undefv(), GenReturn)
            }
            let (m2, s2) = gen_suspend(it, gs, rv3, true)
            mode = m2
            received = s2
            continue
        }
        if !is_object(r) { ret (undefv(), throw_type(it, "iterator result is not an object")) }
        let (dn, dne) = get_value(it, r, key_of("done"))
        if dne != ok { ret (undefv(), dne) }
        if to_boolean(dn) {
            let (vv2, ve2) = get_value(it, r, key_of("value"))
            if ve2 != ok { ret (undefv(), ve2) }
            ret (vv2, ok)
        }
        let (m3, s3) = gen_suspend(it, gs, r, true)
        mode = m3
        received = s3
    }
    ret (undefv(), ok)
}

// Builds the generator object (or starts the async function) for a call whose frame is already bound.
fn make_suspendable(it: *Interp, fo: *Obj, f: Frame, n: ast.Node) -> (Value, err) {
    let is_gen = (n.flags & ast.F_GENERATOR) != 0u16
    let is_async = (n.flags & ast.F_ASYNC) != 0u16
    let (cell, ce) = mem.alloc[GenState](it.a, 1usize)
    if ce != ok { ret (undefv(), throw_range(it, "out of memory")) }
    var blank: GenState = zero
    cell[0usize] = blank
    let gs = &cell[0usize]
    gs.it = it
    gs.frame = f
    gs.body = n.c
    gs.expr_body = (n.flags & ast.F_EXPR_BODY) != 0u16
    gs.gen_ev = sync.event(false, false)
    gs.caller_ev = sync.event(false, false)
    gs.state = GS_START
    gs.send = undefv()
    gs.out = undefv()
    gs.ret_val = undefv()
    gs.frame.gen = mem.cast[*void](gs)
    gs.frame.has_gen = true
    gs.module_body = it.pending_module_body
    if is_gen && is_async {
        gs.kind = 2u8
        let (ql, qle) = list.init[AgRequest](it.a, 2usize)
        gs.queue = ql
        var aproto = it.protos.async_generator
        let (apv, ape) = get_prop(it, fo, key_of("prototype"), obj_value(fo))
        if ape != ok { ret (undefv(), ape) }
        if is_object(apv) { aproto = as_object(apv) }
        let ag = new_obj(it, C_GENERATOR, aproto)
        ag.data = mem.cast[*void](gs)
        gs.owner = ag
        ret (obj_value(ag), ok)
    }
    if is_gen {
        gs.kind = 0u8
        var proto = it.protos.generator
        let (pv, pe) = get_prop(it, fo, key_of("prototype"), obj_value(fo))
        if pe != ok { ret (undefv(), pe) }
        if is_object(pv) { proto = as_object(pv) }
        let g = new_obj(it, C_GENERATOR, proto)
        g.data = mem.cast[*void](gs)
        gs.owner = g
        ret (obj_value(g), ok)
    }
    // Async function: the body runs eagerly up to its first await; the result is a promise.
    gs.kind = 1u8
    let (p, pe2) = new_promise(it)
    if pe2 != ok { ret (undefv(), pe2) }
    gs.promise = p
    async_step(it, gs, RM_NEXT, undefv())
    ret (obj_value(p), ok)
}

// `await v` inside an async function: suspends until the promise settles.
fn await_value(it: *Interp, f: *Frame, v: Value) -> (Value, err) {
    if !f.has_gen { ret (undefv(), throw_syntax(it, "await outside an async function")) }
    let gs = gen_state_of(f)
    gs.awaiting = true
    let (mode, sent) = gen_suspend(it, gs, v, false)
    gs.awaiting = false
    if mode == RM_THROW { ret (undefv(), throw_value(it, sent)) }
    ret (sent, ok)
}

// Resumes an async function and arranges for the next resumption when it awaits again.
fn async_step(it: *Interp, gs: *GenState, mode: u8, val: Value) {
    let (r, done, e) = gen_resume(it, gs, mode, val)
    if e != ok {
        if e == Throw {
            let rj = promise_reject(it, gs.promise, it.thrown)
        } else {
            let rj2 = promise_reject(it, gs.promise, make_error(it, it.protos.error_proto, "internal error"))
        }
        ret
    }
    if done {
        let rs = promise_resolve_with(it, gs.promise, r)
        ret
    }
    // Awaiting `r`: resolve it to a promise and continue on settlement.
    let (pr, pe) = promise_resolve_value(it, r)
    if pe != ok {
        async_step(it, gs, RM_THROW, it.thrown)
        ret
    }
    let onf = make_native(it, "", 1u32, async_fulfilled)
    onf.data = mem.cast[*void](gs)
    let onr = make_native(it, "", 1u32, async_rejected)
    onr.data = mem.cast[*void](gs)
    let te = promise_then_raw(it, pr, obj_value(onf), obj_value(onr))
}

fn async_fulfilled(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let gs = mem.cast[*GenState](it.callee.data)
    var v = undefv()
    if args.len > 0usize { v = args[0usize] }
    async_step(it, gs, RM_NEXT, v)
    ret (undefv(), ok)
}

fn async_rejected(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let gs = mem.cast[*GenState](it.callee.data)
    var v = undefv()
    if args.len > 0usize { v = args[0usize] }
    async_step(it, gs, RM_THROW, v)
    ret (undefv(), ok)
}

// --- promises

type Reaction = struct { is_reject: bool, handler: Value, cap_promise: Value, cap_resolve: Value, cap_reject: Value, has_cap: bool }

type PromiseState = struct { state: u8, result: Value, fulfill: list.List[Reaction], reject: list.List[Reaction], handled: bool }

type Job = struct { kind: u8, a: Value, b: Value, c: Value, d: Value, is_reject: bool }

fn promise_state_of(o: *Obj) -> *PromiseState { ret mem.cast[*PromiseState](o.data) }

fn new_promise_with_proto(it: *Interp, proto: *Obj) -> (*Obj, err) {
    let p = new_obj(it, C_PROMISE, proto)
    let (cell, ce) = mem.alloc[PromiseState](it.a, 1usize)
    if ce != ok { ret (p, throw_range(it, "out of memory")) }
    var blank: PromiseState = zero
    cell[0usize] = blank
    let st = &cell[0usize]
    st.result = undefv()
    let (fl, fe) = list.init[Reaction](it.a, 0usize)
    st.fulfill = fl
    let (rl, re) = list.init[Reaction](it.a, 0usize)
    st.reject = rl
    p.data = mem.cast[*void](st)
    ret (p, ok)
}

fn new_promise(it: *Interp) -> (*Obj, err) {
    let (p, e) = new_promise_with_proto(it, it.protos.promise)
    ret (p, e)
}

// Realms made from another (frames, $262.createRealm) share the job queue of the realm at the root of the chain.
fn enqueue_job(it: *Interp, j: Job) {
    var root = it
    while root.donor != null_interp() { root = root.donor }
    let pe = list.push[Job](&root.jobs, j)
}

fn trigger_reactions(it: *Interp, reactions: list.List[Reaction], arg: Value) {
    var i = 0usize
    while i < reactions.len {
        let r = reactions.items[i]
        enqueue_job(it, Job { kind: 1u8, a: r.handler, b: arg, c: r.cap_resolve, d: r.cap_reject, is_reject: r.is_reject })
        i += 1usize
    }
}

fn promise_fulfill(it: *Interp, p: *Obj, v: Value) {
    let st = promise_state_of(p)
    if st.state != 0u8 { ret }
    st.state = 1u8
    st.result = v
    trigger_reactions(it, st.fulfill, v)
    st.fulfill.len = 0usize
    st.reject.len = 0usize
}

fn promise_reject(it: *Interp, p: *Obj, v: Value) -> err {
    let st = promise_state_of(p)
    if st.state != 0u8 { ret ok }
    st.state = 2u8
    st.result = v
    trigger_reactions(it, st.reject, v)
    st.fulfill.len = 0usize
    st.reject.len = 0usize
    ret ok
}

// The promise's resolve function semantics.
fn promise_resolve_with(it: *Interp, p: *Obj, resolution: Value) -> err {
    if is_object(resolution) && as_object(resolution) == p {
        ret promise_reject(it, p, make_error(it, it.protos.type_error, "Chaining cycle detected for promise"))
    }
    if !is_object(resolution) {
        promise_fulfill(it, p, resolution)
        ret ok
    }
    let (th, te) = get_prop(it, as_object(resolution), key_of("then"), resolution)
    if te != ok {
        if te == Throw { ret promise_reject(it, p, it.thrown) }
        ret te
    }
    if !is_callable(th) {
        promise_fulfill(it, p, resolution)
        ret ok
    }
    enqueue_job(it, Job { kind: 2u8, a: obj_value(p), b: resolution, c: th, d: undefv(), is_reject: false })
    ret ok
}

type ResolveCell = struct { promise: *Obj, done: bool }

fn resolving_resolve(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let cell = mem.cast[*ResolveCell](it.callee.data)
    if cell.done { ret (undefv(), ok) }
    cell.done = true
    var v = undefv()
    if args.len > 0usize { v = args[0usize] }
    let e = promise_resolve_with(it, cell.promise, v)
    if e != ok { ret (undefv(), e) }
    ret (undefv(), ok)
}

fn resolving_reject(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let cell = mem.cast[*ResolveCell](it.callee.data)
    if cell.done { ret (undefv(), ok) }
    cell.done = true
    var v = undefv()
    if args.len > 0usize { v = args[0usize] }
    let e = promise_reject(it, cell.promise, v)
    if e != ok { ret (undefv(), e) }
    ret (undefv(), ok)
}

// CreateResolvingFunctions: (resolve, reject) sharing one `already resolved` flag.
fn create_resolving_functions(it: *Interp, p: *Obj) -> (*Obj, *Obj, err) {
    let (cell, ce) = mem.alloc[ResolveCell](it.a, 1usize)
    if ce != ok { ret (null_obj(), null_obj(), throw_range(it, "out of memory")) }
    cell[0usize] = ResolveCell { promise: p, done: false }
    let rs = make_native(it, "", 1u32, resolving_resolve)
    rs.data = mem.cast[*void](&cell[0usize])
    let rj = make_native(it, "", 1u32, resolving_reject)
    rj.data = mem.cast[*void](&cell[0usize])
    ret (rs, rj, ok)
}

type Capability = struct { promise: Value, resolve: Value, reject: Value }

fn capability_executor(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let cap = it.callee.aux
    // The executor stores the resolving functions in slots of its own `aux` object.
    let (rv, re) = get_prop(it, cap, key_of("resolve"), obj_value(cap))
    if re != ok { ret (undefv(), re) }
    let (jv, je) = get_prop(it, cap, key_of("reject"), obj_value(cap))
    if je != ok { ret (undefv(), je) }
    if !is_undefined(rv) || !is_undefined(jv) { ret (undefv(), throw_type(it, "Promise executor has already been invoked with non-undefined arguments")) }
    var a0 = undefv()
    var a1 = undefv()
    if args.len > 0usize { a0 = args[0usize] }
    if args.len > 1usize { a1 = args[1usize] }
    let e1 = define_data(it, cap, key_of("resolve"), a0, P_DEFAULT)
    let e2 = define_data(it, cap, key_of("reject"), a1, P_DEFAULT)
    ret (undefv(), ok)
}

fn new_promise_capability(it: *Interp, ctor: Value) -> (Capability, err) {
    var cap: Capability = zero
    if is_object(ctor) && as_object(ctor) == it.promise_ctor {
        let (p, pe) = new_promise(it)
        if pe != ok { ret (cap, pe) }
        let (rs, rj, re) = create_resolving_functions(it, p)
        if re != ok { ret (cap, re) }
        cap.promise = obj_value(p)
        cap.resolve = obj_value(rs)
        cap.reject = obj_value(rj)
        ret (cap, ok)
    }
    if !is_constructor(ctor) { ret (cap, throw_type(it, "Promise capability constructor is not a constructor")) }
    let holder = new_plain(it)
    let ex = make_native(it, "", 2u32, capability_executor)
    ex.aux = holder
    let (pv, ce) = construct(it, ctor, one_arg(it, obj_value(ex)), ctor)
    if ce != ok { ret (cap, ce) }
    let (rv, rve) = get_prop(it, holder, key_of("resolve"), obj_value(holder))
    if rve != ok { ret (cap, rve) }
    let (jv, jve) = get_prop(it, holder, key_of("reject"), obj_value(holder))
    if jve != ok { ret (cap, jve) }
    if !is_callable(rv) || !is_callable(jv) { ret (cap, throw_type(it, "Promise resolve or reject function is not callable")) }
    cap.promise = pv
    cap.resolve = rv
    cap.reject = jv
    ret (cap, ok)
}

// PerformPromiseThen on `p` with an optional result capability.
fn perform_then(it: *Interp, p: *Obj, on_ful: Value, on_rej: Value, cap: Capability, has_cap: bool) {
    let st = promise_state_of(p)
    var fh = undefv()
    var rh = undefv()
    if is_callable(on_ful) { fh = on_ful }
    if is_callable(on_rej) { rh = on_rej }
    let fr = Reaction { is_reject: false, handler: fh, cap_promise: cap.promise, cap_resolve: cap.resolve, cap_reject: cap.reject, has_cap: has_cap }
    let rr = Reaction { is_reject: true, handler: rh, cap_promise: cap.promise, cap_resolve: cap.resolve, cap_reject: cap.reject, has_cap: has_cap }
    if st.state == 0u8 {
        let a1 = list.push[Reaction](&st.fulfill, fr)
        let a2 = list.push[Reaction](&st.reject, rr)
    } else if st.state == 1u8 {
        enqueue_job(it, Job { kind: 1u8, a: fh, b: st.result, c: cap.resolve, d: cap.reject, is_reject: false })
    } else {
        enqueue_job(it, Job { kind: 1u8, a: rh, b: st.result, c: cap.resolve, d: cap.reject, is_reject: true })
    }
    st.handled = true
}

fn promise_then_raw(it: *Interp, p: *Obj, on_ful: Value, on_rej: Value) -> err {
    var cap: Capability = zero
    cap.promise = undefv()
    cap.resolve = undefv()
    cap.reject = undefv()
    perform_then(it, p, on_ful, on_rej, cap, false)
    ret ok
}

// PromiseResolve(%Promise%, v).
fn promise_resolve_value(it: *Interp, v: Value) -> (*Obj, err) {
    if is_object(v) && as_object(v).class == C_PROMISE {
        let (c, ce) = get_prop(it, as_object(v), key_of("constructor"), v)
        if ce != ok { ret (null_obj(), ce) }
        if is_object(c) && as_object(c) == it.promise_ctor { ret (as_object(v), ok) }
    }
    let (p, pe) = new_promise(it)
    if pe != ok { ret (p, pe) }
    let re = promise_resolve_with(it, p, v)
    if re != ok { ret (p, re) }
    ret (p, ok)
}

fn run_job(it: *Interp, j: Job) -> err {
    if j.kind == 2u8 {
        // PromiseResolveThenableJob.
        let p = as_object(j.a)
        let (rs, rj, re) = create_resolving_functions(it, p)
        if re != ok { ret re }
        let (r, ce) = call_function(it, j.c, j.b, two_args(it, obj_value(rs), obj_value(rj)))
        if ce != ok {
            if ce != Throw { ret ce }
            let (r2, ce2) = call_function(it, obj_value(rj), undefv(), one_arg(it, it.thrown))
            if ce2 != ok { ret ce2 }
        }
        ret ok
    }
    // Reaction job.
    var handler_result = undefv()
    var failed = false
    if is_undefined(j.a) {
        if j.is_reject {
            failed = true
            handler_result = j.b
        } else {
            handler_result = j.b
        }
    } else {
        let (r3, ce3) = call_function(it, j.a, undefv(), one_arg(it, j.b))
        if ce3 != ok {
            if ce3 != Throw { ret ce3 }
            failed = true
            handler_result = it.thrown
        } else {
            handler_result = r3
        }
    }
    if is_undefined(j.c) { ret ok }
    var tgt = j.c
    if failed { tgt = j.d }
    let (r4, ce4) = call_function(it, tgt, undefv(), one_arg(it, handler_result))
    ret ce4
}

// Runs queued promise jobs until none are left.
fn now_ms() -> f64 {
    let (t, te) = time.monotonic()
    ret f64(t.nanos) / 1000000.0f64
}

// Settles the async waiters of this realm's thread that were notified or timed out; true while any are still pending.
fn pump_waiters(it: *Interp) -> bool {
    let (h, has) = hub_peek(it)
    if !has { ret false }
    let root = root_realm(it)
    while true {
        var found = 64usize
        var pending = false
        var result = "ok"
        sync.mutex_lock(&h.lock)
        var s = 0usize
        while s < 64usize && found == 64usize {
            let w = h.waiters[s]
            if w.used && w.is_async && root_realm(w.owner) == root {
                if w.notified {
                    found = s
                } else if now_ms() >= w.deadline {
                    found = s
                    result = "timed-out"
                } else {
                    pending = true
                }
            }
            s += 1usize
        }
        if found == 64usize {
            sync.mutex_unlock(&h.lock)
            ret pending
        }
        let w2 = h.waiters[found]
        h.waiters[found].used = false
        sync.mutex_unlock(&h.lock)
        let pr = promise_resolve_with(w2.owner, w2.promise, str_value(result))
    }
    ret false
}

fn run_jobs(it: *Interp) -> err {
    var i = 0usize
    while i < it.jobs.len {
        let j = it.jobs.items[i]
        i += 1usize
        // A busy promise loop (a polled timer) must still see Atomics.waitAsync waiters settle.
        if (i & 63usize) == 0usize {
            let (hh, has_hub) = hub_peek(it)
            if has_hub { let pw = pump_waiters(it) }
        }
        let e = run_job(it, j)
        if e != ok { ret e }
    }
    it.jobs.len = 0usize
    ret ok
}

// --- async iteration and async generators

fn get_async_iterator(it: *Interp, v: Value) -> (Iter, err) {
    let (m, me) = get_value(it, v, key_of_symbol(it.sym_async_iterator))
    if me != ok { ret (zero, me) }
    var iter: Iter = zero
    if is_nullish(m) {
        // Falls back to the sync iterator; its values are awaited as they come.
        let (si, se) = get_iterator(it, v)
        if se != ok { ret (zero, se) }
        iter = si
        iter.sync_wrapped = true
        ret (iter, ok)
    }
    if !is_callable(m) { ret (zero, throw_type(it, "object is not async iterable")) }
    let (io2, ie) = call_function(it, m, v, zero_args())
    if ie != ok { ret (zero, ie) }
    if !is_object(io2) { ret (zero, throw_type(it, "Result of the Symbol.asyncIterator method is not an object")) }
    let (nx, ne) = get_value(it, io2, key_of("next"))
    if ne != ok { ret (zero, ne) }
    iter.obj = io2
    iter.next = nx
    ret (iter, ok)
}

// A sync iterator behind `for await` or `yield*` is closed (its `return` called, errors from it ignored) when awaiting one of
// its values fails; the error being reported is kept.
fn sync_iter_close_quiet(it: *Interp, iter: Iter) {
    let saved = it.thrown
    let (rm, rme) = get_value(it, iter.obj, key_of("return"))
    if rme == ok && is_callable(rm) {
        let (rr, rre) = call_function(it, rm, iter.obj, zero_args())
    }
    it.thrown = saved
}

// One step of `for await`: (value, done, error); the frame supplies `await`.
fn async_iterator_step(it: *Interp, f: *Frame, iter: Iter) -> (Value, bool, err) {
    let (r, re) = call_function(it, iter.next, iter.obj, zero_args())
    if re != ok { ret (undefv(), true, re) }
    var result = r
    if !iter.sync_wrapped {
        let (aw, awe) = await_value(it, f, r)
        if awe != ok { ret (undefv(), true, awe) }
        result = aw
    }
    if !is_object(result) { ret (undefv(), true, throw_type(it, "Iterator result is not an object")) }
    let ro = as_object(result)
    let (dv, de) = get_prop(it, ro, key_of("done"), result)
    if de != ok { ret (undefv(), true, de) }
    let is_done = to_boolean(dv)
    if is_done && !iter.sync_wrapped { ret (undefv(), true, ok) }
    let (vv, ve) = get_prop(it, ro, key_of("value"), result)
    if ve != ok { ret (undefv(), true, ve) }
    if iter.sync_wrapped {
        // AsyncFromSyncIteratorContinuation: the value is wrapped in a promise whose settlement resolves the promise that is awaited.
        let (vw, vwe) = promise_resolve_value(it, vv)
        let (outp, ope) = new_promise(it)
        if ope != ok { ret (undefv(), true, ope) }
        if vwe != ok {
            // The abrupt completion rejects the promise the loop awaits (after the iterator is closed).
            let rj = promise_reject(it, outp, it.thrown)
            if !is_done { sync_iter_close_quiet(it, iter) }
            let (xw, xwe) = await_value(it, f, obj_value(outp))
            ret (undefv(), true, xwe)
        }
        let onf = make_native(it, "", 1u32, afs_fulfilled)
        onf.data = mem.cast[*void](outp)
        let onr = make_native(it, "", 1u32, afs_rejected)
        onr.data = mem.cast[*void](outp)
        let te = promise_then_raw(it, vw, obj_value(onf), obj_value(onr))
        let (aw2, awe2) = await_value(it, f, obj_value(outp))
        if awe2 != ok {
            if !is_done { sync_iter_close_quiet(it, iter) }
            ret (undefv(), true, awe2)
        }
        if is_done { ret (undefv(), true, ok) }
        ret (aw2, false, ok)
    }
    ret (vv, false, ok)
}

fn afs_fulfilled(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let p = mem.cast[*Obj](it.callee.data)
    var v = undefv()
    if args.len > 0usize { v = args[0usize] }
    let re = promise_resolve_with(it, p, v)
    ret (undefv(), ok)
}

fn afs_rejected(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let p = mem.cast[*Obj](it.callee.data)
    var v = undefv()
    if args.len > 0usize { v = args[0usize] }
    let re = promise_reject(it, p, v)
    ret (undefv(), ok)
}

fn async_iterator_close(it: *Interp, f: *Frame, iter: Iter) -> err {
    let (rm, rme) = get_value(it, iter.obj, key_of("return"))
    if rme != ok { ret rme }
    if is_nullish(rm) { ret ok }
    let (r, re) = call_function(it, rm, iter.obj, zero_args())
    if re != ok { ret re }
    if iter.sync_wrapped {
        // AsyncFromSyncIterator.return: the sync result must be an object, and its value is
        // awaited like any other promise in the chain.
        if !is_object(r) { ret throw_type(it, "iterator.return() did not return an object") }
        let (v, ve) = get_prop(it, as_object(r), key_of("value"), r)
        if ve != ok { ret ve }
        let (_, awe) = await_value(it, f, v)
        ret awe
    }
    let (aw, awe2) = await_value(it, f, r)
    if awe2 != ok { ret awe2 }
    if !is_object(aw) { ret throw_type(it, "iterator.return() did not return an object") }
    ret ok
}

type AgRequest = struct { mode: u8, val: Value, cap: Capability }

fn ag_iter_result(it: *Interp, v: Value, done: bool) -> Value {
    let r = new_plain(it)
    let e1 = set_named(it, r, "value", v)
    let e2 = set_named(it, r, "done", bool_value(done))
    ret obj_value(r)
}

// Pops the front request after settling it.
fn ag_settle(it: *Interp, gs: *GenState, ok_value: bool, v: Value, done: bool) {
    if gs.queue.len == 0usize { ret }
    let req = gs.queue.items[0usize]
    var i = 0usize
    while i + 1usize < gs.queue.len {
        gs.queue.items[i] = gs.queue.items[i + 1usize]
        i += 1usize
    }
    gs.queue.len -= 1usize
    if ok_value {
        let (r, re) = call_function(it, req.cap.resolve, undefv(), one_arg(it, ag_iter_result(it, v, done)))
    } else {
        let (r2, re2) = call_function(it, req.cap.reject, undefv(), one_arg(it, v))
    }
}

fn ag_continue(it: *Interp, gs: *GenState, mode: u8, val: Value) {
    gs.busy = false
    ag_resume(it, gs, mode, val)
    ag_drain(it, gs)
}

fn ag_await_fulfilled(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let gs = mem.cast[*GenState](it.callee.data)
    var v = undefv()
    if args.len > 0usize { v = args[0usize] }
    ag_continue(it, gs, RM_NEXT, v)
    ret (undefv(), ok)
}

fn ag_await_rejected(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let gs = mem.cast[*GenState](it.callee.data)
    var v = undefv()
    if args.len > 0usize { v = args[0usize] }
    ag_continue(it, gs, RM_THROW, v)
    ret (undefv(), ok)
}

// A return request on a finished generator: the value is awaited, then the request resolves.
fn ag_return_fulfilled(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let gs = mem.cast[*GenState](it.callee.data)
    var v = undefv()
    if args.len > 0usize { v = args[0usize] }
    gs.busy = false
    ag_settle(it, gs, true, v, true)
    ag_drain(it, gs)
    ret (undefv(), ok)
}

fn ag_return_rejected(it: *Interp, this_val: Value, args: []const Value) -> (Value, err) {
    let gs = mem.cast[*GenState](it.callee.data)
    var v = undefv()
    if args.len > 0usize { v = args[0usize] }
    gs.busy = false
    ag_settle(it, gs, false, v, true)
    ag_drain(it, gs)
    ret (undefv(), ok)
}

// Resumes the body for the front request and handles how it comes back.
fn ag_resume(it: *Interp, gs: *GenState, mode: u8, val: Value) {
    let (r, done, e) = gen_resume(it, gs, mode, val)
    if e != ok {
        var reason = it.thrown
        if e != Throw { reason = make_error(it, it.protos.error_proto, "internal error") }
        ag_settle(it, gs, false, reason, true)
        ret
    }
    if done {
        ag_settle(it, gs, true, r, true)
        ret
    }
    if gs.awaiting {
        gs.busy = true
        let (pr, pe) = promise_resolve_value(it, r)
        if pe != ok {
            gs.busy = false
            ag_resume(it, gs, RM_THROW, it.thrown)
            ret
        }
        let onf = make_native(it, "", 1u32, ag_await_fulfilled)
        onf.data = mem.cast[*void](gs)
        let onr = make_native(it, "", 1u32, ag_await_rejected)
        onr.data = mem.cast[*void](gs)
        let te = promise_then_raw(it, pr, obj_value(onf), obj_value(onr))
        ret
    }
    ag_settle(it, gs, true, r, false)
}

fn ag_drain(it: *Interp, gs: *GenState) {
    while gs.queue.len > 0usize && !gs.busy && gs.state != GS_RUNNING && !gs.awaiting {
        let req = gs.queue.items[0usize]
        if gs.state == GS_DONE || (gs.state == GS_START && req.mode != RM_NEXT) {
            gs.state = GS_DONE
            if req.mode == RM_NEXT {
                ag_settle(it, gs, true, undefv(), true)
            } else if req.mode == RM_THROW {
                ag_settle(it, gs, false, req.val, true)
            } else {
                gs.busy = true
                let (pr, pe) = promise_resolve_value(it, req.val)
                if pe != ok {
                    gs.busy = false
                    ag_settle(it, gs, false, it.thrown, true)
                } else {
                    let onf = make_native(it, "", 1u32, ag_return_fulfilled)
                    onf.data = mem.cast[*void](gs)
                    let onr = make_native(it, "", 1u32, ag_return_rejected)
                    onr.data = mem.cast[*void](gs)
                    let te = promise_then_raw(it, pr, obj_value(onf), obj_value(onr))
                }
            }
        } else {
            ag_resume(it, gs, req.mode, req.val)
        }
    }
}

// AsyncGenerator.prototype.next/return/throw: queue the request and run the generator when idle.
fn ag_enqueue(it: *Interp, this_val: Value, mode: u8, val: Value) -> (Value, err) {
    let (cap, cape) = new_promise_capability(it, obj_value(it.promise_ctor))
    if cape != ok { ret (undefv(), cape) }
    if !is_object(this_val) || as_object(this_val).class != C_GENERATOR || mem.cast[*GenState](as_object(this_val).data).kind != 2u8 {
        let (r, re) = call_function(it, cap.reject, undefv(), one_arg(it, make_error(it, it.protos.type_error, "not an async generator")))
        ret (cap.promise, re)
    }
    let gs = mem.cast[*GenState](as_object(this_val).data)
    let pe = list.push[AgRequest](&gs.queue, AgRequest { mode: mode, val: val, cap: cap })
    ag_drain(it, gs)
    ret (cap.promise, ok)
}

// `yield*` inside an async generator: delegates through the async iterator protocol, awaiting each inner result.
fn gen_yield_star_async(it: *Interp, f: *Frame, iterable: Value) -> (Value, err) {
    let gs = gen_state_of(f)
    let (iter, ie) = get_async_iterator(it, iterable)
    if ie != ok { ret (undefv(), ie) }
    var mode = RM_NEXT
    var received = undefv()
    while true {
        var inner = undefv()
        if mode == RM_NEXT {
            let (rv, re) = call_function(it, iter.next, iter.obj, one_arg(it, received))
            if re != ok { ret (undefv(), re) }
            inner = rv
        } else if mode == RM_THROW {
            let (tm, tme) = get_value(it, iter.obj, key_of("throw"))
            if tme != ok { ret (undefv(), tme) }
            if is_nullish(tm) {
                let ce = async_iterator_close(it, f, iter)
                if ce != ok { ret (undefv(), ce) }
                ret (undefv(), throw_type(it, "The iterator does not provide a 'throw' method"))
            }
            let (rv2, re2) = call_function(it, tm, iter.obj, one_arg(it, received))
            if re2 != ok { ret (undefv(), re2) }
            inner = rv2
        } else {
            let (rm, rme) = get_value(it, iter.obj, key_of("return"))
            if rme != ok { ret (undefv(), rme) }
            if is_nullish(rm) {
                let (aw, awe) = await_value(it, f, received)
                if awe != ok { ret (undefv(), awe) }
                gs.ret_val = aw
                ret (undefv(), GenReturn)
            }
            let (rv3, re3) = call_function(it, rm, iter.obj, one_arg(it, received))
            if re3 != ok { ret (undefv(), re3) }
            inner = rv3
        }
        // Await the inner result (a sync iterator's result is not a promise).
        if !iter.sync_wrapped {
            let (aw2, awe2) = await_value(it, f, inner)
            if awe2 != ok { ret (undefv(), awe2) }
            inner = aw2
        }
        if !is_object(inner) { ret (undefv(), throw_type(it, "iterator result is not an object")) }
        let (dn, dne) = get_value(it, inner, key_of("done"))
        if dne != ok { ret (undefv(), dne) }
        var value = undefv()
        let (vv, ve) = get_value(it, inner, key_of("value"))
        if ve != ok { ret (undefv(), ve) }
        value = vv
        if iter.sync_wrapped {
            let (aw3, awe3) = await_value(it, f, value)
            if awe3 != ok {
                sync_iter_close_quiet(it, iter)
                ret (undefv(), awe3)
            }
            value = aw3
        }
        if to_boolean(dn) {
            if mode == RM_RETURN {
                gs.ret_val = value
                ret (undefv(), GenReturn)
            }
            ret (value, ok)
        }
        let (m2, s2) = gen_suspend(it, gs, value, false)
        mode = m2
        received = s2
        if mode == RM_RETURN {
            // The resumption value of a return request is awaited before it reaches the inner iterator.
            let (aw4, awe4) = await_value(it, f, received)
            if awe4 != ok { ret (undefv(), awe4) }
            received = aw4
        }
    }
    ret (undefv(), ok)
}

// --- typed arrays (the integer-indexed exotic object) and their buffers

// A buffer's bytes are `store[0..len]`; a resizable or growable one keeps room for `max` bytes.
type Buf = struct { bytes: []u8, detached: bool, store: []u8, max: usize, resizable: bool, is_shared: bool, immutable: bool }

type TArr = struct { buffer: *Obj, offset: usize, length: usize, kind: u8, tracking: bool }

fn buf_of(o: *Obj) -> *Buf { ret mem.cast[*Buf](o.data) }
fn ta_of(o: *Obj) -> *TArr { ret mem.cast[*TArr](o.data) }

fn is_big_kind(kind: u8) -> bool { ret kind == 10u8 || kind == 11u8 }

fn pow2_exact(e: i64) -> f64 { ret mem.bitcast[f64](u64(e + 1023i64) << 52u64) }

// Half-precision conversions (Float16Array, DataView, Math.f16round).
fn f16_to_f64(h: u64) -> f64 {
    let sign = (h >> 15u64) & 1u64
    let e = i64((h >> 10u64) & 31u64)
    let m = f64(h & 1023u64)
    var v = 0.0f64
    if e == 0i64 { v = m * pow2_exact(-24i64) } else if e == 31i64 {
        if m != 0.0f64 { ret mem.bitcast[f64](9221120237041090560u64) }
        v = mem.bitcast[f64](9218868437227405312u64)
    } else { v = (1.0f64 + m / 1024.0f64) * pow2_exact(e - 15i64) }
    if sign == 1u64 { ret -v }
    ret v
}

fn round_half_even(x: f64) -> f64 {
    let f = floor(x)
    let diff = x - f
    if diff > 0.5f64 || (diff == 0.5f64 && fmod_js(f, 2.0f64) != 0.0f64) { ret f + 1.0f64 }
    ret f
}

fn f64_to_f16(n: f64) -> u64 {
    if n != n { ret 32256u64 }
    let bits = mem.bitcast[u64](n)
    let sign = ((bits >> 63u64) & 1u64) << 15u64
    var a = n
    if a < 0.0f64 { a = -a }
    if a == 0.0f64 { ret sign }
    if a >= 65520.0f64 { ret sign | 31744u64 }
    if a < 6.103515625e-5f64 {
        let sub = round_half_even(a * 16777216.0f64)
        ret sign | u64(sub)
    }
    var ex = i64((mem.bitcast[u64](a) >> 52u64) & 2047u64) - 1023i64
    let mant = a / pow2_exact(ex)
    var m = round_half_even((mant - 1.0f64) * 1024.0f64)
    if m >= 1024.0f64 {
        m = 0.0f64
        ex += 1i64
    }
    if ex > 15i64 { ret sign | 31744u64 }
    ret sign | (u64(ex + 15i64) << 10u64) | u64(m)
}

fn ta_elem_size(kind: u8) -> usize {
    if kind == 1u8 || kind == 2u8 || kind == 3u8 { ret 1usize }
    if kind == 4u8 || kind == 5u8 || kind == 12u8 { ret 2usize }
    if kind == 6u8 || kind == 7u8 || kind == 8u8 { ret 4usize }
    ret 8usize
}

// Whether the view's buffer is immutable (its elements can not be written).
fn ta_immutable(o: *Obj) -> bool { ret buf_of(ta_of(o).buffer).immutable }

// Whether a view no longer fits its buffer (detached, or shrunk below the view's end).
fn ta_out_of_bounds(o: *Obj) -> bool {
    let t = ta_of(o)
    let b = buf_of(t.buffer)
    if b.detached { ret true }
    if t.tracking { ret t.offset > b.bytes.len }
    ret t.offset + t.length * ta_elem_size(t.kind) > b.bytes.len
}

// The current element count (a length-tracking view follows its buffer; a detached one is zero).
fn ta_length(o: *Obj) -> usize {
    let t = ta_of(o)
    let b = buf_of(t.buffer)
    if b.detached { ret 0usize }
    if t.tracking {
        if t.offset > b.bytes.len { ret 0usize }
        ret (b.bytes.len - t.offset) / ta_elem_size(t.kind)
    }
    if t.offset + t.length * ta_elem_size(t.kind) > b.bytes.len { ret 0usize }
    ret t.length
}

fn read_unit(bytes: []const u8, at: usize, size: usize) -> u64 {
    var v = 0u64
    var i = 0usize
    while i < size {
        v = v | (u64(bytes[at + i]) << u64(8usize * i))
        i += 1usize
    }
    ret v
}

// The element bits of `v` for a typed array of `kind`: converts like the element setters do (a number for the numeric kinds,
// a BigInt for BigInt64Array and BigUint64Array).
fn ta_raw_of(it: *Interp, kind: u8, v: Value) -> (u64, err) {
    if is_big_kind(kind) {
        let (b, be) = to_bigint(it, v)
        if be != ok { ret (0u64, be) }
        ret (bigint.to_u64_wrapping(b), ok)
    }
    let (n, ne) = to_number(it, v)
    if ne != ok { ret (0u64, ne) }
    ret (value_to_raw(kind, n), ok)
}

// The same for a value that already has the element type (read back from a typed array): no conversion can fail.
fn ta_raw_of_typed(kind: u8, v: Value) -> u64 {
    if is_big_kind(kind) { ret bigint.to_u64_wrapping(big_of(v)) }
    ret value_to_raw(kind, num_of(v))
}

fn raw_to_value(it: *Interp, kind: u8, raw: u64) -> Value {
    if kind == 10u8 {
        let (b, e) = bigint.from_i64(it.a, mem.bitcast[i64](raw))
        ret big_value(b)
    }
    if kind == 11u8 {
        let (b2, e2) = bigint.from_u64(it.a, raw)
        ret big_value(b2)
    }
    if kind == 2u8 || kind == 3u8 { ret num_value(f64(raw & 255u64)) }
    if kind == 1u8 {
        var v = i64(raw & 255u64)
        if v >= 128i64 { v = v - 256i64 }
        ret num_value(f64(v))
    }
    if kind == 5u8 { ret num_value(f64(raw & 65535u64)) }
    if kind == 4u8 {
        var v2 = i64(raw & 65535u64)
        if v2 >= 32768i64 { v2 = v2 - 65536i64 }
        ret num_value(f64(v2))
    }
    if kind == 7u8 { ret num_value(f64(raw & 4294967295u64)) }
    if kind == 6u8 {
        var v3 = i64(raw & 4294967295u64)
        if v3 >= 2147483648i64 { v3 = v3 - 4294967296i64 }
        ret num_value(f64(v3))
    }
    if kind == 8u8 { ret num_value(f64(mem.bitcast[f32](u32(raw & 4294967295u64)))) }
    if kind == 12u8 { ret num_value(f16_to_f64(raw & 65535u64)) }
    ret num_value(mem.bitcast[f64](raw))
}

fn value_to_raw(kind: u8, n: f64) -> u64 {
    if kind == 9u8 { ret mem.bitcast[u64](n) }
    if kind == 8u8 { ret u64(mem.bitcast[u32](f32(n))) }
    if kind == 12u8 { ret f64_to_f16(n) }
    if kind == 3u8 {
        if js_is_nan_value(n) { ret 0u64 }
        if n <= 0.0f64 { ret 0u64 }
        if n >= 255.0f64 { ret 255u64 }
        // Round half to even.
        let f = floor(n)
        let diff = n - f
        var r = f
        if diff > 0.5f64 || (diff == 0.5f64 && fmod_js(f, 2.0f64) != 0.0f64) { r = f + 1.0f64 }
        ret u64(i64(r))
    }
    let u = to_uint32_bits(n)
    if kind == 1u8 || kind == 2u8 { ret u64(u & 255u32) }
    if kind == 4u8 || kind == 5u8 { ret u64(u & 65535u32) }
    ret u64(u)
}

fn js_is_nan_value(n: f64) -> bool { ret n != n }

fn ta_get_index(it: *Interp, o: *Obj, idx: usize) -> Value {
    let t = ta_of(o)
    let b = buf_of(t.buffer)
    let size = ta_elem_size(t.kind)
    if idx >= ta_length(o) { ret undefv() }
    ret raw_to_value(it, t.kind, read_unit(b.bytes, t.offset + idx * size, size))
}

// Copies one element's bytes between two typed arrays of the same element type (keeps NaN payloads).
fn ta_copy_raw(it: *Interp, dst: *Obj, di: usize, src: *Obj, si: usize) {
    let t = ta_of(src)
    let b = buf_of(t.buffer)
    if si >= ta_length(src) { ret }
    let size = ta_elem_size(t.kind)
    ta_set_raw(it, dst, di, read_unit(b.bytes, t.offset + si * size, size))
}

fn ta_set_raw(it: *Interp, o: *Obj, idx: usize, raw: u64) {
    let t = ta_of(o)
    let b = buf_of(t.buffer)
    if b.immutable || idx >= ta_length(o) { ret }
    let size = ta_elem_size(t.kind)
    var i = 0usize
    while i < size {
        b.bytes[t.offset + idx * size + i] = u8((raw >> u64(8usize * i)) & 255u64)
        i += 1usize
    }
}

// CanonicalNumericIndexString: (is numeric, value).
fn numeric_index(it: *Interp, name: str) -> (bool, f64) {
    if name.len == 0usize { ret (false, 0.0f64) }
    if str.eq(name, "-0") { ret (true, -0.0f64) }
    let c = name[0usize]
    if !(c == 45u8 || (c >= 48u8 && c <= 57u8) || c == 73u8 || c == 78u8) { ret (false, 0.0f64) }
    let n = string_to_number(it.a, name)
    if str.eq(number_to_string(it.a, n), name) { ret (true, n) }
    ret (false, 0.0f64)
}

fn ta_valid_index(o: *Obj, n: f64) -> bool {
    if n != to_integer(n) { ret false }
    if is_neg_zero(n) { ret false }
    if n < 0.0f64 || n >= f64(ta_length(o)) { ret false }
    ret true
}

fn to_descriptor(it: *Interp, v: Value) -> (Desc, err) {
    var d = empty_desc()
    if !is_object(v) { ret (d, throw_type(it, "Property description must be an object")) }
    let o = as_object(v)
    if has_property(it, o, key_of("enumerable")) {
        let (x, xe) = get_prop(it, o, key_of("enumerable"), v)
        if xe != ok { ret (d, xe) }
        d.has_enumerable = true
        d.enumerable = to_boolean(x)
    }
    if has_property(it, o, key_of("configurable")) {
        let (x2, xe2) = get_prop(it, o, key_of("configurable"), v)
        if xe2 != ok { ret (d, xe2) }
        d.has_configurable = true
        d.configurable = to_boolean(x2)
    }
    if has_property(it, o, key_of("value")) {
        let (x3, xe3) = get_prop(it, o, key_of("value"), v)
        if xe3 != ok { ret (d, xe3) }
        d.has_value = true
        d.value = x3
    }
    if has_property(it, o, key_of("writable")) {
        let (x4, xe4) = get_prop(it, o, key_of("writable"), v)
        if xe4 != ok { ret (d, xe4) }
        d.has_writable = true
        d.writable = to_boolean(x4)
    }
    if has_property(it, o, key_of("get")) {
        let (x5, xe5) = get_prop(it, o, key_of("get"), v)
        if xe5 != ok { ret (d, xe5) }
        if !is_undefined(x5) && !is_callable(x5) { ret (d, throw_type(it, "Getter must be a function")) }
        d.has_get = true
        d.getter = x5
    }
    if has_property(it, o, key_of("set")) {
        let (x6, xe6) = get_prop(it, o, key_of("set"), v)
        if xe6 != ok { ret (d, xe6) }
        if !is_undefined(x6) && !is_callable(x6) { ret (d, throw_type(it, "Setter must be a function")) }
        d.has_set = true
        d.setter = x6
    }
    if (d.has_get || d.has_set) && (d.has_value || d.has_writable) { ret (d, throw_type(it, "Invalid property descriptor. Cannot both specify accessors and a value or writable attribute")) }
    ret (d, ok)
}

fn from_descriptor(it: *Interp, d: Desc) -> Value {
    let o = new_plain(it)
    if d.has_value { let e1 = set_named(it, o, "value", d.value) }
    if d.has_writable { let e2 = set_named(it, o, "writable", bool_value(d.writable)) }
    if d.has_get { let e3 = set_named(it, o, "get", d.getter) }
    if d.has_set { let e4 = set_named(it, o, "set", d.setter) }
    if d.has_enumerable { let e5 = set_named(it, o, "enumerable", bool_value(d.enumerable)) }
    if d.has_configurable { let e6 = set_named(it, o, "configurable", bool_value(d.configurable)) }
    ret obj_value(o)
}


fn zero_entries() -> []const NsEntry {
    var none: []const NsEntry = zero
    ret none
}

// The value of export `name` of namespace object `o`: (value, exists, error); reading an uninitialised binding is a
// ReferenceError.
// Whether the module namespace exports `name` (no binding is read, so an uninitialised one counts).
fn ns_has_export(o: *Obj, name: str) -> bool {
    let nd = mem.cast[*NsData](o.data)
    var i = 0usize
    while i < nd.entries.len {
        if str.eq(nd.entries[i].name, name) { ret true }
        i += 1usize
    }
    ret false
}

fn ns_read(it: *Interp, o: *Obj, name: str) -> (Value, bool, err) {
    let nd = mem.cast[*NsData](o.data)
    var i = 0usize
    while i < nd.entries.len {
        if str.eq(nd.entries[i].name, name) {
            let en = nd.entries[i]
            if en.is_ns { ret (en.ns_value, true, ok) }
            let (at, found) = env_index(en.env, en.binding)
            if !found || (en.env.vars.items[at].flags & B_TDZ) != 0u8 { ret (undefv(), true, throw_reference(it, str_concat3(it, "Cannot access '", name, "' before initialization"))) }
            ret (en.env.vars.items[at].value, true, ok)
        }
        i += 1usize
    }
    ret (undefv(), false, ok)
}

// --- Proxy plumbing (the traps themselves are in b_proxy.e)

const PX_GET: u8 = 1u8
const PX_SET: u8 = 2u8
const PX_HAS: u8 = 3u8
const PX_DELETE: u8 = 4u8
const PX_GETOWN: u8 = 5u8
const PX_DEFINE: u8 = 6u8
const PX_KEYS: u8 = 7u8
const PX_GETPROTO: u8 = 8u8
const PX_SETPROTO: u8 = 9u8
const PX_PREVENT: u8 = 10u8
const PX_ISEXT: u8 = 11u8
const PX_CALL: u8 = 12u8
const PX_CONSTRUCT: u8 = 13u8

fn px_call(it: *Interp, op: u8, p: *Obj, key: Key, a: Value, b: Value) -> (Value, err) {
    let (v, e) = it.px_hook(it, op, p, key, a, b)
    ret (v, e)
}

fn args_array(it: *Interp, args: []const Value) -> (*Obj, err) {
    let arr = new_array(it)
    var i = 0usize
    while i < args.len {
        try array_push(it, arr, args[i])
        i += 1usize
    }
    ret (arr, ok)
}

fn take_px_err(it: *Interp) -> err {
    let e = it.px_err
    it.px_err = ok
    ret e
}

fn has_property_e(it: *Interp, o: *Obj, key: Key) -> (bool, err) {
    it.px_err = ok
    let r = has_property(it, o, key)
    let e = take_px_err(it)
    if e != ok { ret (false, e) }
    ret (r, ok)
}

fn delete_prop_e(it: *Interp, o: *Obj, key: Key) -> (bool, err) {
    it.px_err = ok
    let r = delete_prop(it, o, key)
    let e = take_px_err(it)
    if e != ok { ret (false, e) }
    ret (r, ok)
}

fn get_own_e(it: *Interp, o: *Obj, key: Key) -> (Prop, bool, err) {
    it.px_err = ok
    let (p, found) = get_own(it, o, key)
    let e = take_px_err(it)
    if e != ok { ret (zero, false, e) }
    ret (p, found, ok)
}

fn desc_to_prop(key: Key, d: Desc) -> Prop {
    let z = null_obj()
    var flags = 0u8
    if d.has_enumerable && d.enumerable { flags = flags | P_ENUMERABLE }
    if d.has_configurable && d.configurable { flags = flags | P_CONFIGURABLE }
    var p = Prop { key: key, value: undefv(), getter: z, setter: z, flags: flags }
    if d.has_get || d.has_set {
        p.flags = p.flags | P_ACCESSOR
        if is_object(d.getter) { p.getter = as_object(d.getter) }
        if is_object(d.setter) { p.setter = as_object(d.setter) }
    } else {
        if d.has_writable && d.writable { p.flags = p.flags | P_WRITABLE }
        p.value = d.value
    }
    ret p
}

// [[GetPrototypeOf]]: (prototype or null, error).
fn proto_get(it: *Interp, o: *Obj) -> (Value, err) {
    if o.class == C_PROXY {
        let (v, e) = px_call(it, PX_GETPROTO, o, key_of(""), undefv(), undefv())
        ret (v, e)
    }
    if !o.has_proto { ret (null_value(), ok) }
    ret (obj_value(o.proto), ok)
}

// [[SetPrototypeOf]]: false when the change is not allowed.
fn proto_set(it: *Interp, o: *Obj, v: Value) -> (bool, err) {
    if o.class == C_PROXY {
        let (r, e) = px_call(it, PX_SETPROTO, o, key_of(""), v, undefv())
        if e != ok { ret (false, e) }
        ret (to_boolean(r), ok)
    }
    // Object.prototype is an immutable prototype exotic object.
    if o == o.realm.protos.object { ret (same_value(v, if_proto_value(o)), ok) }
    if is_null(v) {
        if !o.extensible && o.has_proto { ret (false, ok) }
        o.has_proto = false
        o.proto = null_obj()
        ret (true, ok)
    }
    let np = as_object(v)
    if o.has_proto && o.proto == np { ret (true, ok) }
    if !o.extensible { ret (false, ok) }
    var cur = np
    var guard = 0u32
    while guard < 100000u32 {
        guard += 1u32
        if cur == o { ret (false, ok) }
        if cur.class == C_PROXY {
            // A proxy's [[GetPrototypeOf]] may report any object, including `o` itself.
            let (pv, pe) = proto_get(it, cur)
            if pe != ok { ret (false, pe) }
            if is_null(pv) { break }
            if !is_object(pv) { ret (false, throw_type(it, "proxy getPrototypeOf must return an object or null")) }
            cur = as_object(pv)
        } else {
            if !cur.has_proto { break }
            cur = cur.proto
        }
    }
    o.proto = np
    o.has_proto = true
    ret (true, ok)
}

fn if_proto_value(o: *Obj) -> Value {
    if !o.has_proto { ret null_value() }
    ret obj_value(o.proto)
}

fn prevent_extensions(it: *Interp, o: *Obj) -> (bool, err) {
    if o.class == C_PROXY {
        let (r, e) = px_call(it, PX_PREVENT, o, key_of(""), undefv(), undefv())
        if e != ok { ret (false, e) }
        ret (to_boolean(r), ok)
    }
    // A typed array whose length can change (length-tracking, or over a resizable buffer) cannot be made non-extensible.
    if o.class == C_TYPEDARRAY {
        let ta = ta_of(o)
        let tb = buf_of(ta.buffer)
        if ta.tracking || (tb.resizable && !tb.is_shared) { ret (false, ok) }
    }
    o.extensible = false
    ret (true, ok)
}

fn is_extensible(it: *Interp, o: *Obj) -> (bool, err) {
    if o.class == C_PROXY {
        let (r, e) = px_call(it, PX_ISEXT, o, key_of(""), undefv(), undefv())
        if e != ok { ret (false, e) }
        ret (to_boolean(r), ok)
    }
    ret (o.extensible, ok)
}

// IsArray: sees through proxies.
fn is_array_e(it: *Interp, v: Value) -> (bool, err) {
    switch v {
    case .Obj as o:
        if o.class == C_PROXY {
            if o.aux == null_obj() { ret (false, throw_type(it, "Cannot perform 'IsArray' on a proxy that has been revoked")) }
            let (r, e) = is_array_e(it, obj_value(o.aux))
            ret (r, e)
        }
        ret (o.class == C_ARRAY, ok)
    default:
        ret (false, ok)
    }
    ret (false, ok)
}
