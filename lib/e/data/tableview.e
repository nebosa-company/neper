// The "data controller" over an `e.data.table`: a display order of the table's live rows.
// Sort and filter stages (docs/grid.md 5.4, steps 1-2); group, summary and search stages
// sit on the same `View`.
//
// Sorting is a stable LSD multi-key sort. The keys are applied last to first, each as one
// stable pass over the order array, so ties on every key are in row order, and a row order
// built from several keys costs the sum of its keys, not a comparer call per pair:
//   * a numeric, bool or dictionary column becomes an unsigned 64-bit key per row (the value
//     bits flipped for signed and float order, the rank of the dictionary entry for a
//     string) and is sorted with one counting pass per significant key byte;
//   * a text column that is not a dictionary is ranked once (cached until the column changes)
//     by a comparison sort of its rows, then handled as a rank;
//   * a key function `fn(ctx, row) -> u64` is a derived column for an order the table cannot
//     express (a mana cost, a symbol, a colour: build once per row, then it is an integer sort);
//   * a comparer `fn(ctx, row_a, row_b) -> i32` is the slow path: a stable merge sort stage.
// Nulls sort first ascending and last descending (a descending key reverses the whole
// order, nulls included), and are one stable partition after the value stage.
//
// Text order is ASCII upper-case folded byte order (`fold: true`, the default of the grid) or
// plain byte order (`fold: false`).
//
// ponytail: one thread; chunked parallel passes are the next step if 150k rows are too slow.

use e.mem
use e.time
use e.thread
use e.algo.sort
use e.algo.psort
use e.data.table as table

type KeyMode = enum u8 { Column, KeyFn, Compare }

type Key = struct {
    mode: KeyMode,
    column: usize,
    descending: bool,
    fold: bool,
    key_fn: fn(*void, usize) -> u64,
    compare: fn(*void, u32, u32) -> i32,
    ctx: *void
}

// Rank cache of one column: the ranks of its strings under one text order, valid while the
// column, the row set and the order are the ones it was built for.
type Cache = struct {
    ranks: []u32,
    version: u64,
    structure: u64,
    fold: bool,
    size: usize,
    valid: bool
}

type View = struct {
    t: *table.Table,
    order_rows: []u32,
    spare: []u32,
    keys: []u64,
    caches: []Cache,
    total: usize,
    matched: []u64,
    next_matched: []u64,
    shown: []u32,
    shown_total: usize,
    filtered: bool,
    workers: usize,
    today: i64,
    week_start: i64
}

const SIGN64: u64 = 9223372036854775808u64
const SIGN32: u64 = 2147483648u64
const ALL64: u64 = 18446744073709551615u64

fn no_key(ctx: *void, row: usize) -> u64 { ret 0u64 }

fn no_compare(ctx: *void, x: u32, y: u32) -> i32 { ret 0i32 }

// Sort by a column of the table.
fn column_key(col: usize, descending: bool, fold: bool) -> Key {
    ret Key { mode: KeyMode.Column, column: col, descending: descending, fold: fold, key_fn: no_key, compare: no_compare, ctx: nil }
}

// Sort by a derived unsigned key per row (a custom order the table cannot express).
fn fn_key(f: fn(*void, usize) -> u64, ctx: *void, descending: bool) -> Key {
    ret Key { mode: KeyMode.KeyFn, column: 0usize, descending: descending, fold: true, key_fn: f, compare: no_compare, ctx: ctx }
}

// Sort by a row comparer: a negative answer puts the first row before the second.
fn compare_key(f: fn(*void, u32, u32) -> i32, ctx: *void, descending: bool) -> Key {
    ret Key { mode: KeyMode.Compare, column: 0usize, descending: descending, fold: true, key_fn: no_key, compare: f, ctx: ctx }
}

// A view over `t`, sized to the table's capacity; every row is in it until a stage narrows it.
fn create(a: *mem.Arena, t: *table.Table) -> (View, err) {
    var v: View = zero
    v.t = t
    let capacity_rows = table.capacity(t)
    if capacity_rows != 0usize {
        let (first, first_error) = mem.alloc[u32](a, capacity_rows)
        if first_error != ok { ret (v, first_error) }
        v.order_rows = first
        let (second, second_error) = mem.alloc[u32](a, capacity_rows)
        if second_error != ok { ret (v, second_error) }
        v.spare = second
        let (keys, keys_error) = mem.alloc[u64](a, capacity_rows)
        if keys_error != ok { ret (v, keys_error) }
        v.keys = keys
        let (shown, shown_error) = mem.alloc[u32](a, capacity_rows)
        if shown_error != ok { ret (v, shown_error) }
        v.shown = shown
        let words = (capacity_rows + 63usize) >> 6usize
        let (matched, matched_error) = mem.alloc[u64](a, words)
        if matched_error != ok { ret (v, matched_error) }
        v.matched = matched
        let (next_matched, next_error) = mem.alloc[u64](a, words)
        if next_error != ok { ret (v, next_error) }
        v.next_matched = next_matched
        var word = 0usize
        while word < words {
            v.matched[word] = 0u64
            v.next_matched[word] = 0u64
            word += 1usize
        }
    }
    let columns = table.column_count(t)
    if columns != 0usize {
        let (caches, caches_error) = mem.alloc[Cache](a, columns)
        if caches_error != ok { ret (v, caches_error) }
        var col = 0usize
        while col < columns {
            var cache: Cache = zero
            let kind = table.column_kind(t, col)
            var size = 0usize
            if kind == table.Kind.Str { size = capacity_rows }
            if kind == table.Kind.Dict { size = table.dict_capacity(t, col) }
            if size != 0usize {
                let (ranks, ranks_error) = mem.alloc[u32](a, size)
                if ranks_error != ok { ret (v, ranks_error) }
                cache.ranks = ranks
            }
            caches[col] = cache
            col += 1usize
        }
        v.caches = caches
    }
    reset_order(&v)
    v.week_start = 1i64
    ret (v, ok)
}

// The day (days since 1970-01-01) the relative-date operators count from, and the weekday
// weeks start on (0 Sunday .. 6 Saturday). Views start at day 0 with Monday weeks.
fn set_today(v: *View, day: i64, week_start: i64) {
    v.today = day
    v.week_start = week_start
}

// The live rows of the table in row order (no sort applied).
fn reset_order(v: *View) {
    var at = 0usize
    var row = 0usize
    let stored = table.row_count(v.t)
    while row < stored {
        if table.is_live(v.t, row) {
            v.order_rows[at] = u32(row)
            at += 1usize
        }
        row += 1usize
    }
    v.total = at
}

// Rows in display order.
fn rows(v: *const View) -> []const u32 {
    if v.filtered { ret v.shown[0usize..v.shown_total] }
    ret v.order_rows[0usize..v.total]
}

fn len(v: *const View) -> usize {
    if v.filtered { ret v.shown_total }
    ret v.total
}

fn row_at(v: *const View, position: usize) -> usize {
    if v.filtered { ret usize(v.shown[position]) }
    ret usize(v.order_rows[position])
}

// ---- text ranks ------------------------------------------------------------------

type TextCtx = struct { t: *table.Table, col: usize, dict: bool, fold: bool }

fn text_at(c: *TextCtx, i: u32) -> str {
    if c.dict { ret table.dict_str(c.t, c.col, i) }
    ret table.get_str(c.t, c.col, usize(i))
}

fn compare_bytes(x: str, y: str) -> i32 {
    var at = 0usize
    while at < x.len && at < y.len {
        if x[at] != y[at] {
            if x[at] < y[at] { ret -1i32 }
            ret 1i32
        }
        at += 1usize
    }
    if x.len < y.len { ret -1i32 }
    if x.len > y.len { ret 1i32 }
    ret 0i32
}

fn compare_text(c: *TextCtx, x: u32, y: u32) -> i32 {
    if c.fold { ret table.compare_fold(text_at(c, x), text_at(c, y)) }
    ret compare_bytes(text_at(c, x), text_at(c, y))
}

// Dense ranks of `n` strings (dictionary entries, or the rows of a Str column) into `out`.
fn compare_text_void(ctx: *void, x: u32, y: u32) -> i32 { ret compare_text(mem.cast[*TextCtx](ctx), x, y) }

// Threads used to rank strings (the one sort here that is a comparison sort); 1 sorts on the
// calling thread. Row-key radix passes and user comparers stay on the calling thread.
fn set_workers(v: *View, workers: usize) {
    if workers < 1usize { v.workers = 1usize } else { v.workers = workers }
}

fn rank_texts(c: *TextCtx, n: usize, out: []u32, scratch: *mem.Arena, workers: usize) -> err {
    if n == 0usize { ret ok }
    let marker = mem.mark(scratch)
    let (ids, ids_error) = mem.alloc[u32](scratch, n)
    if ids_error != ok { ret ids_error }
    var at = 0usize
    while at < n {
        ids[at] = u32(at)
        at += 1usize
    }
    let sort_error = psort.sort_u32(scratch, ids, mem.cast[*void](c), compare_text_void, workers)
    if sort_error != ok { ret sort_error }
    var rank = 0u32
    at = 0usize
    while at < n {
        if at > 0usize && compare_text(c, ids[at - 1usize], ids[at]) != 0i32 { rank += 1u32 }
        out[usize(ids[at])] = rank
        at += 1usize
    }
    mem.reset(scratch, marker)
    ret ok
}

// The cache of `col` holds the ranks of its strings under `fold`; build them when it does not.
fn ensure_text_ranks(v: *View, col: usize, fold: bool, scratch: *mem.Arena) -> err {
    let is_dict = table.column_kind(v.t, col) == table.Kind.Dict
    var n = table.row_count(v.t)
    if is_dict { n = table.dict_len(v.t, col) }
    let cache = &v.caches[col]
    let version = table.column_version(v.t, col)
    let structure = table.structure_version(v.t)
    if cache.valid && cache.version == version && cache.structure == structure && cache.fold == fold && cache.size == n { ret ok }
    var c = TextCtx { t: v.t, col: col, dict: is_dict, fold: fold }
    try rank_texts(&c, n, cache.ranks, scratch, v.workers)
    cache.version = version
    cache.structure = structure
    cache.fold = fold
    cache.size = n
    cache.valid = true
    ret ok
}

// ---- key derivation --------------------------------------------------------------

// The maximum of the keys written and whether any live row is null.
type Derived = struct { max: u64, any_null: bool }

fn derive_column(v: *View, col: usize, fold: bool, scratch: *mem.Arena) -> (Derived, err) {
    var out = Derived { max: 0u64, any_null: false }
    let kind = table.column_kind(v.t, col)
    var cached = false
    var dict_ranks: []const u32 = v.order_rows[0usize..0usize]
    if kind == table.Kind.Str {
        let str_error = ensure_text_ranks(v, col, fold, scratch)
        if str_error != ok { ret (out, str_error) }
        cached = true
    }
    if kind == table.Kind.Dict {
        if fold {
            let (rank_slice, rank_error) = table.ranks(v.t, col, scratch)
            if rank_error != ok { ret (out, rank_error) }
            dict_ranks = rank_slice
        } else {
            let ensure_error = ensure_text_ranks(v, col, false, scratch)
            if ensure_error != ok { ret (out, ensure_error) }
            cached = true
        }
    }
    var least = ALL64
    var at = 0usize
    while at < v.total {
        let row = usize(v.order_rows[at])
        var key = 0u64
        if table.is_null(v.t, col, row) {
            out.any_null = true
        } else if table.is_i32(kind) {
            key = u64(mem.bitcast[u32](table.get_i32(v.t, col, row))) ^ SIGN32
        } else if table.is_i64(kind) {
            key = mem.bitcast[u64](table.get_i64(v.t, col, row)) ^ SIGN64
        } else if kind == table.Kind.F64 {
            let bits = mem.bitcast[u64](table.get_f64(v.t, col, row))
            if (bits >> 63u64) == 1u64 { key = ALL64 ^ bits } else { key = bits ^ SIGN64 }
        } else if kind == table.Kind.Bool {
            if table.get_bool(v.t, col, row) { key = 1u64 }
        } else if kind == table.Kind.Dict {
            let id = usize(table.dict_id(v.t, col, row))
            if cached { key = u64(v.caches[col].ranks[id]) } else { key = u64(dict_ranks[id]) }
        } else {
            key = u64(v.caches[col].ranks[row])
        }
        v.keys[row] = key
        if key > out.max { out.max = key }
        if !table.is_null(v.t, col, row) && key < least { least = key }
        at += 1usize
    }
    // Rebase on the smallest key so a column whose values span a small range sorts in as
    // few radix passes as that range needs, not as the sign-biased 32 or 64 bits.
    if least != ALL64 && least != 0u64 {
        at = 0usize
        while at < v.total {
            let row = usize(v.order_rows[at])
            if !table.is_null(v.t, col, row) { v.keys[row] = v.keys[row] - least }
            at += 1usize
        }
        out.max = out.max - least
    }
    ret (out, ok)
}

fn derive_key_fn(v: *View, key: Key) -> Derived {
    var out = Derived { max: 0u64, any_null: false }
    var at = 0usize
    while at < v.total {
        let row = usize(v.order_rows[at])
        let k = key.key_fn(key.ctx, row)
        v.keys[row] = k
        if k > out.max { out.max = k }
        at += 1usize
    }
    ret out
}

// ---- stable passes ---------------------------------------------------------------

// Reverse the key order inside [0, max] so an ascending pass sorts descending.
fn flip_keys(v: *View, max: u64) {
    var at = 0usize
    while at < v.total {
        let row = usize(v.order_rows[at])
        v.keys[row] = max - v.keys[row]
        at += 1usize
    }
}

fn swap_order(v: *View) {
    let held = v.order_rows
    v.order_rows = v.spare
    v.spare = held
}

// One stable counting pass over key byte `shift / 8`.
fn counting_pass(v: *View, shift: u64) {
    var counts: [256]usize = zero
    var at = 0usize
    while at < v.total {
        let digit = (v.keys[usize(v.order_rows[at])] >> shift) & 255u64
        counts[usize(digit)] += 1usize
        at += 1usize
    }
    var running = 0usize
    var slot = 0usize
    while slot < 256usize {
        let held = counts[slot]
        counts[slot] = running
        running += held
        slot += 1usize
    }
    at = 0usize
    while at < v.total {
        let row = v.order_rows[at]
        let digit = usize((v.keys[usize(row)] >> shift) & 255u64)
        v.spare[counts[digit]] = row
        counts[digit] += 1usize
        at += 1usize
    }
    swap_order(v)
}

// Stable sort of the order by the keys of v.keys, one pass per significant byte.
fn radix(v: *View, max: u64) {
    var shift = 0u64
    while shift < 64u64 && (max >> shift) != 0u64 {
        counting_pass(v, shift)
        shift += 8u64
    }
}

// Stable partition: null rows of `col` first (or last).
fn partition_nulls(v: *View, col: usize, nulls_first: bool) {
    var null_count = 0usize
    var at = 0usize
    while at < v.total {
        if table.is_null(v.t, col, usize(v.order_rows[at])) { null_count += 1usize }
        at += 1usize
    }
    var next_null = 0usize
    var next_value = null_count
    if !nulls_first {
        next_null = v.total - null_count
        next_value = 0usize
    }
    at = 0usize
    while at < v.total {
        let row = v.order_rows[at]
        if table.is_null(v.t, col, usize(row)) {
            v.spare[next_null] = row
            next_null += 1usize
        } else {
            v.spare[next_value] = row
            next_value += 1usize
        }
        at += 1usize
    }
    swap_order(v)
}

type CompareCtx = struct { f: fn(*void, u32, u32) -> i32, ctx: *void, descending: bool }

fn call_compare(c: *CompareCtx, x: u32, y: u32) -> i32 {
    let answer = three_way_int(i64(c.f(c.ctx, x, y)), 0i64)
    if c.descending { ret 0i32 - answer }
    ret answer
}

// Sorts the live rows by `keys` (the first key is the most significant). `scratch` supplies
// the working storage of rank building and merge stages; the caller may reset it afterwards.
fn apply_sort(v: *View, keys: []const Key, scratch: *mem.Arena) -> err {
    reset_order(v)
    var at = keys.len
    while at > 0usize {
        at -= 1usize
        let key = keys[at]
        if key.mode == KeyMode.Compare {
            var cc = CompareCtx { f: key.compare, ctx: key.ctx, descending: key.descending }
            try sort.stable_in_place_by[u32, CompareCtx](scratch, v.order_rows[0usize..v.total], &cc, call_compare)
        } else if key.mode == KeyMode.KeyFn {
            let derived = derive_key_fn(v, key)
            if key.descending { flip_keys(v, derived.max) }
            radix(v, derived.max)
        } else {
            let (derived, derive_error) = derive_column(v, key.column, key.fold, scratch)
            if derive_error != ok { ret derive_error }
            if key.descending { flip_keys(v, derived.max) }
            radix(v, derived.max)
            if derived.any_null { partition_nulls(v, key.column, !key.descending) }
        }
    }
    if v.filtered { rebuild_shown(v) }
    ret ok
}

// ---- filter ----------------------------------------------------------------------
//
// A filter is a tree of nodes in one flat array: a group node names its children as a
// contiguous run `first .. first + count`, a leaf compares one column with constants.
// `apply_filter` evaluates it over the sorted order and keeps the order: the rows that
// pass are the same rows in the same positions, so changing a filter never re-sorts
// (and a sort keeps the filter, through the `matched` bitset).
//
// Per column kind the evaluation is specialised: a dictionary column evaluates the
// operator once per distinct entry and a row costs one array read; a numeric column is a
// typed compare; a heap string column evaluates the text operator per row.
//
// Text operators are case-insensitive unless the leaf says `match_case` (ASCII folding,
// the order of `compare_fold`). `Like` has two wildcards: `*` any run of bytes (also
// none) and `?` exactly one byte. A null cell matches only `Null` and the negative
// operators (`Ne`, `NotLike`, `NotContains`, `NotBetween`, `NotIn`, `NotNull`).

type Op = enum u8 { Eq, Ne, Lt, Le, Gt, Ge, Like, NotLike, Contains, NotContains, Begins, Ends, Between, NotBetween, In, NotIn, Null, NotNull, Rel, Custom }

// The relative-date family, on a Date column, against the day set by `set_today`. A day is
// counted whole: `Last7Days` is the seven days before today (today excluded), `NextNDays`
// the days after it, `LastWeek` the calendar week before the current one (weeks start on
// `set_today`'s week_start), `LastTwoWeeks` the two weeks before the current one. A null
// cell matches none of them. `LastNDays`/`NextNDays` take their count from the leaf.
type Rel = enum u8 { Yesterday, Today, Tomorrow, LastNDays, Last7Days, Last14Days, Last30Days, LastWeek, LastTwoWeeks, LastMonth, LastYear, InPast, ThisWeek, ThisMonth, ThisYear, NextNDays, Next7Days, Next14Days, Next30Days, NextWeek, NextTwoWeeks, NextMonth, NextYear, InFuture }

const MICROS_PER_DAY: i64 = 86400000000i64
const FAR_PAST: i64 = -9223372036854775807i64
const FAR_FUTURE: i64 = 9223372036854775807i64

fn no_pred(ctx: *void, row: usize) -> bool { ret true }

type OperandKind = enum u8 { Int, Real, Text }

type Operand = struct { kind: OperandKind, integer: i64, real: f64, text: str }

type Leaf = struct { column: usize, op: Op, a: Operand, b: Operand, items: []const Operand, match_case: bool, rel: Rel, pred: fn(*void, usize) -> bool, ctx: *void }

type NodeKind = enum u8 { Leaf, And, Or, NotAnd, NotOr }

type Node = struct { kind: NodeKind, leaf: Leaf, first: usize, count: usize }

error BadFilter
error TooManyKeys
error NotInView

// Per node: for a leaf over a dictionary column, the verdict of each dictionary entry.
type Accept = struct { entries: []bool }

type Range = struct { low: i64, high: i64 }

type Compiled = struct { nodes: []const Node, accept: []Accept, ranges: []Range, serial: bool }

fn int_operand(value: i64) -> Operand {
    ret Operand { kind: OperandKind.Int, integer: value, real: 0.0f64, text: "" }
}

fn real_operand(value: f64) -> Operand {
    ret Operand { kind: OperandKind.Real, integer: 0i64, real: value, text: "" }
}

fn text_operand(value: str) -> Operand {
    ret Operand { kind: OperandKind.Text, integer: 0i64, real: 0.0f64, text: value }
}

// A leaf comparing `column` with one constant (or none for Null/NotNull).
fn leaf_node(column: usize, op: Op, a: Operand) -> Node {
    ret Node { kind: NodeKind.Leaf, leaf: Leaf { column: column, op: op, a: a, b: a, items: zero, match_case: false, rel: Rel.Today, pred: no_pred, ctx: nil }, first: 0usize, count: 0usize }
}

// A leaf with two constants (Between, NotBetween).
fn between_node(column: usize, op: Op, low: Operand, high: Operand) -> Node {
    ret Node { kind: NodeKind.Leaf, leaf: Leaf { column: column, op: op, a: low, b: high, items: zero, match_case: false, rel: Rel.Today, pred: no_pred, ctx: nil }, first: 0usize, count: 0usize }
}

// A leaf comparing `column` with a list of constants (In, NotIn).
fn list_node(column: usize, op: Op, items: []const Operand) -> Node {
    let none = int_operand(0i64)
    ret Node { kind: NodeKind.Leaf, leaf: Leaf { column: column, op: op, a: none, b: none, items: items, match_case: false, rel: Rel.Today, pred: no_pred, ctx: nil }, first: 0usize, count: 0usize }
}

// The same leaf, exact case.
fn match_case(n: Node) -> Node {
    var copy = n
    copy.leaf.match_case = true
    ret copy
}

// A group whose children are nodes[first .. first + count] of the same array.
fn group_node(kind: NodeKind, first: usize, count: usize) -> Node {
    let none = int_operand(0i64)
    ret Node { kind: kind, leaf: Leaf { column: 0usize, op: Op.Eq, a: none, b: none, items: zero, match_case: false, rel: Rel.Today, pred: no_pred, ctx: nil }, first: first, count: count }
}

// A relative-date leaf on a Date column; `n` is the day count of LastNDays and NextNDays.
fn relative_node(column: usize, rel: Rel, n: i64) -> Node {
    var node = leaf_node(column, Op.Rel, int_operand(n))
    node.leaf.rel = rel
    ret node
}

// A leaf that asks `pred(ctx, row)` for each storage row. The predicate runs on the calling
// thread only, so it may touch anything; a tree with one is not evaluated in parallel.
fn custom_node(pred: fn(*void, usize) -> bool, ctx: *void) -> Node {
    var node = leaf_node(0usize, Op.Custom, int_operand(0i64))
    node.leaf.pred = pred
    node.leaf.ctx = ctx
    ret node
}

// ---- relative dates --------------------------------------------------------------

fn floor_div(x: i64, y: i64) -> i64 {
    var q = x / y
    if x % y != 0i64 && ((x < 0i64) != (y < 0i64)) { q -= 1i64 }
    ret q
}

// The first day of the week that holds `day` (day 0, 1970-01-01, was a Thursday).
fn week_floor(day: i64, week_start: i64) -> i64 {
    let weekday = day + 4i64 - floor_div(day + 4i64, 7i64) * 7i64
    var back = weekday - week_start
    if back < 0i64 { back += 7i64 }
    ret day - back
}

fn month_first_day(today: i64, offset: i64) -> i64 {
    let (year, month, day) = time.civil_from_days(today)
    let index = year * 12i64 + month - 1i64 + offset
    let shifted = floor_div(index, 12i64)
    ret time.days_from_civil(shifted, index - shifted * 12i64 + 1i64, 1i64)
}

// The half-open range of microsecond values a relative operator accepts.
fn relative_range(rel: Rel, n: i64, today: i64, week_start: i64) -> Range {
    var low = today
    var high = today + 1i64
    let week = week_floor(today, week_start)
    let (year, month, day) = time.civil_from_days(today)
    if rel == Rel.Yesterday { low = today - 1i64 } else if rel == Rel.Tomorrow { low = today + 1i64 } else if rel == Rel.LastNDays { low = today - n } else if rel == Rel.Last7Days { low = today - 7i64 } else if rel == Rel.Last14Days { low = today - 14i64 } else if rel == Rel.Last30Days { low = today - 30i64 } else if rel == Rel.LastWeek { low = week - 7i64 } else if rel == Rel.LastTwoWeeks { low = week - 14i64 } else if rel == Rel.LastMonth { low = month_first_day(today, -1i64) } else if rel == Rel.LastYear { low = time.days_from_civil(year - 1i64, 1i64, 1i64) } else if rel == Rel.ThisWeek { low = week } else if rel == Rel.ThisMonth { low = month_first_day(today, 0i64) } else if rel == Rel.ThisYear { low = time.days_from_civil(year, 1i64, 1i64) } else if rel == Rel.NextNDays { low = today + 1i64 } else if rel == Rel.Next7Days { low = today + 1i64 } else if rel == Rel.Next14Days { low = today + 1i64 } else if rel == Rel.Next30Days { low = today + 1i64 } else if rel == Rel.NextWeek { low = week + 7i64 } else if rel == Rel.NextTwoWeeks { low = week + 7i64 } else if rel == Rel.NextMonth { low = month_first_day(today, 1i64) } else if rel == Rel.NextYear { low = time.days_from_civil(year + 1i64, 1i64, 1i64) } else if rel == Rel.InFuture { low = today + 1i64 }
    if rel == Rel.Yesterday { high = today } else if rel == Rel.Tomorrow { high = today + 2i64 } else if rel == Rel.LastNDays || rel == Rel.Last7Days || rel == Rel.Last14Days || rel == Rel.Last30Days || rel == Rel.InPast { high = today } else if rel == Rel.LastWeek || rel == Rel.LastTwoWeeks { high = week } else if rel == Rel.LastMonth { high = month_first_day(today, 0i64) } else if rel == Rel.LastYear { high = time.days_from_civil(year, 1i64, 1i64) } else if rel == Rel.ThisWeek { high = week + 7i64 } else if rel == Rel.ThisMonth { high = month_first_day(today, 1i64) } else if rel == Rel.ThisYear { high = time.days_from_civil(year + 1i64, 1i64, 1i64) } else if rel == Rel.NextNDays { high = today + 1i64 + n } else if rel == Rel.Next7Days { high = today + 8i64 } else if rel == Rel.Next14Days { high = today + 15i64 } else if rel == Rel.Next30Days { high = today + 31i64 } else if rel == Rel.NextWeek { high = week + 14i64 } else if rel == Rel.NextTwoWeeks { high = week + 21i64 } else if rel == Rel.NextMonth { high = month_first_day(today, 2i64) } else if rel == Rel.NextYear { high = time.days_from_civil(year + 2i64, 1i64, 1i64) }
    var out = Range { low: low * MICROS_PER_DAY, high: high * MICROS_PER_DAY }
    if rel == Rel.InPast { out.low = FAR_PAST }
    if rel == Rel.InFuture { out.high = FAR_FUTURE }
    ret out
}

// ---- text operators --------------------------------------------------------------

fn fold_byte(b: u8) -> u8 {
    if b >= 97u8 && b <= 122u8 { ret b - 32u8 }
    ret b
}

fn bytes_equal(x: str, y: str, exact_case: bool) -> bool {
    if x.len != y.len { ret false }
    var at = 0usize
    while at < x.len {
        var xb = x[at]
        var yb = y[at]
        if !exact_case {
            xb = fold_byte(xb)
            yb = fold_byte(yb)
        }
        if xb != yb { ret false }
        at += 1usize
    }
    ret true
}

fn compare_text_op(x: str, y: str, exact_case: bool) -> i32 {
    if exact_case { ret compare_bytes(x, y) }
    ret table.compare_fold(x, y)
}

// `needle` occurs in `hay` (anywhere, at the start or at the end).
fn contains_text(hay: str, needle: str, exact_case: bool, at_start: bool, at_end: bool) -> bool {
    if needle.len > hay.len { ret false }
    if needle.len == 0usize { ret true }
    var start = 0usize
    var last = hay.len - needle.len
    if at_start { last = 0usize }
    if at_end { start = hay.len - needle.len }
    while start <= last {
        var same = true
        var k = 0usize
        while k < needle.len {
            var hb = hay[start + k]
            var nb = needle[k]
            if !exact_case {
                hb = fold_byte(hb)
                nb = fold_byte(nb)
            }
            if hb != nb {
                same = false
                break
            }
            k += 1usize
        }
        if same { ret true }
        start += 1usize
    }
    ret false
}

// `*` matches any run of bytes, `?` exactly one: the classic two-pointer match with one
// backtrack point, linear in practice.
fn like_text(text: str, pattern: str, exact_case: bool) -> bool {
    var t = 0usize
    var p = 0usize
    var star = pattern.len
    var mark = 0usize
    var have_star = false
    while t < text.len {
        if p < pattern.len && pattern[p] == 42u8 {
            have_star = true
            star = p
            mark = t
            p += 1usize
        } else if p < pattern.len && (pattern[p] == 63u8 || (exact_case && pattern[p] == text[t]) || (!exact_case && fold_byte(pattern[p]) == fold_byte(text[t]))) {
            p += 1usize
            t += 1usize
        } else if have_star {
            mark += 1usize
            t = mark
            p = star + 1usize
        } else {
            ret false
        }
    }
    while p < pattern.len && pattern[p] == 42u8 { p += 1usize }
    ret p == pattern.len
}

// The verdict of a text operator on a non-null string.
fn text_verdict(l: *const Leaf, s: str) -> bool {
    let exact_case = l.match_case
    if l.op == Op.Eq { ret bytes_equal(s, l.a.text, exact_case) }
    if l.op == Op.Ne { ret !bytes_equal(s, l.a.text, exact_case) }
    if l.op == Op.Lt { ret compare_text_op(s, l.a.text, exact_case) < 0i32 }
    if l.op == Op.Le { ret compare_text_op(s, l.a.text, exact_case) <= 0i32 }
    if l.op == Op.Gt { ret compare_text_op(s, l.a.text, exact_case) > 0i32 }
    if l.op == Op.Ge { ret compare_text_op(s, l.a.text, exact_case) >= 0i32 }
    if l.op == Op.Like { ret like_text(s, l.a.text, exact_case) }
    if l.op == Op.NotLike { ret !like_text(s, l.a.text, exact_case) }
    if l.op == Op.Contains { ret contains_text(s, l.a.text, exact_case, false, false) }
    if l.op == Op.NotContains { ret !contains_text(s, l.a.text, exact_case, false, false) }
    if l.op == Op.Begins { ret contains_text(s, l.a.text, exact_case, true, false) }
    if l.op == Op.Ends { ret contains_text(s, l.a.text, exact_case, false, true) }
    if l.op == Op.Between || l.op == Op.NotBetween {
        let inside = compare_text_op(s, l.a.text, exact_case) >= 0i32 && compare_text_op(s, l.b.text, exact_case) <= 0i32
        if l.op == Op.Between { ret inside }
        ret !inside
    }
    // In, NotIn
    var found = false
    var at = 0usize
    while at < l.items.len && !found {
        if bytes_equal(s, l.items[at].text, exact_case) { found = true }
        at += 1usize
    }
    if l.op == Op.In { ret found }
    ret !found
}

// ---- numeric operators -----------------------------------------------------------

fn apply_comparison(op: Op, c: i32) -> bool {
    if op == Op.Eq { ret c == 0i32 }
    if op == Op.Ne { ret c != 0i32 }
    if op == Op.Lt { ret c < 0i32 }
    if op == Op.Le { ret c <= 0i32 }
    if op == Op.Gt { ret c > 0i32 }
    ret c >= 0i32
}

fn three_way_int(x: i64, y: i64) -> i32 {
    if x < y { ret -1i32 }
    if x > y { ret 1i32 }
    ret 0i32
}

fn three_way_real(x: f64, y: f64) -> i32 {
    if x < y { ret -1i32 }
    if x > y { ret 1i32 }
    ret 0i32
}

// Compares a numeric cell with one operand: as integers when both are, else as reals.
fn compare_number(integer_cell: bool, cell_int: i64, cell_real: f64, o: Operand) -> i32 {
    if integer_cell && o.kind == OperandKind.Int { ret three_way_int(cell_int, o.integer) }
    var cell = cell_real
    if integer_cell { cell = f64(cell_int) }
    var other = o.real
    if o.kind == OperandKind.Int { other = f64(o.integer) }
    ret three_way_real(cell, other)
}

fn number_verdict(l: *const Leaf, integer_cell: bool, cell_int: i64, cell_real: f64) -> bool {
    if l.op == Op.Between || l.op == Op.NotBetween {
        let low = compare_number(integer_cell, cell_int, cell_real, l.a)
        let high = compare_number(integer_cell, cell_int, cell_real, l.b)
        let inside = low >= 0i32 && high <= 0i32
        if l.op == Op.Between { ret inside }
        ret !inside
    }
    if l.op == Op.In || l.op == Op.NotIn {
        var found = false
        var at = 0usize
        while at < l.items.len && !found {
            if compare_number(integer_cell, cell_int, cell_real, l.items[at]) == 0i32 { found = true }
            at += 1usize
        }
        if l.op == Op.In { ret found }
        ret !found
    }
    ret apply_comparison(l.op, compare_number(integer_cell, cell_int, cell_real, l.a))
}

fn negative_op(op: Op) -> bool {
    ret op == Op.Ne || op == Op.NotLike || op == Op.NotContains || op == Op.NotBetween || op == Op.NotIn || op == Op.NotNull
}

fn text_op(op: Op) -> bool {
    ret op == Op.Like || op == Op.NotLike || op == Op.Contains || op == Op.NotContains || op == Op.Begins || op == Op.Ends
}

// ---- compile and evaluate --------------------------------------------------------

// Checks the operands against the column kind and, for a dictionary column, evaluates the
// operator once per entry.
fn compile_leaf(v: *const View, l: *const Leaf, out: *Accept, scratch: *mem.Arena) -> err {
    if l.op == Op.Custom { ret ok }
    if l.column >= table.column_count(v.t) { ret BadFilter }
    let kind = table.column_kind(v.t, l.column)
    let textual = kind == table.Kind.Str || kind == table.Kind.Dict
    if l.op == Op.Null || l.op == Op.NotNull { ret ok }
    if l.op == Op.Rel {
        if kind != table.Kind.Date { ret BadFilter }
        ret ok
    }
    if textual {
        if l.op == Op.In || l.op == Op.NotIn {
            var at = 0usize
            while at < l.items.len {
                if l.items[at].kind != OperandKind.Text { ret BadFilter }
                at += 1usize
            }
        } else {
            if l.a.kind != OperandKind.Text { ret BadFilter }
            if (l.op == Op.Between || l.op == Op.NotBetween) && l.b.kind != OperandKind.Text { ret BadFilter }
        }
    } else {
        if text_op(l.op) { ret BadFilter }
        if l.op == Op.In || l.op == Op.NotIn {
            var at = 0usize
            while at < l.items.len {
                if l.items[at].kind == OperandKind.Text { ret BadFilter }
                at += 1usize
            }
        } else {
            if l.a.kind == OperandKind.Text { ret BadFilter }
            if (l.op == Op.Between || l.op == Op.NotBetween) && l.b.kind == OperandKind.Text { ret BadFilter }
        }
    }
    if kind == table.Kind.Dict {
        let n = table.dict_len(v.t, l.column)
        if n != 0usize {
            let (entries, entries_error) = mem.alloc[bool](scratch, n)
            if entries_error != ok { ret entries_error }
            var id = 0usize
            while id < n {
                entries[id] = text_verdict(l, table.dict_str(v.t, l.column, u32(id)))
                id += 1usize
            }
            out.entries = entries
        }
    }
    ret ok
}

fn compile(v: *const View, nodes: []const Node, scratch: *mem.Arena) -> (Compiled, err) {
    var c = Compiled { nodes: nodes, accept: zero, ranges: zero, serial: false }
    if nodes.len == 0usize { ret (c, ok) }
    let (accept, accept_error) = mem.alloc[Accept](scratch, nodes.len)
    if accept_error != ok { ret (c, accept_error) }
    let (ranges, ranges_error) = mem.alloc[Range](scratch, nodes.len)
    if ranges_error != ok { ret (c, ranges_error) }
    var at = 0usize
    while at < nodes.len {
        accept[at] = Accept { entries: zero }
        ranges[at] = Range { low: 0i64, high: 0i64 }
        at += 1usize
    }
    at = 0usize
    while at < nodes.len {
        if nodes[at].kind == NodeKind.Leaf {
            let leaf_error = compile_leaf(v, &nodes[at].leaf, &accept[at], scratch)
            if leaf_error != ok { ret (c, leaf_error) }
            if nodes[at].leaf.op == Op.Custom { c.serial = true }
            if nodes[at].leaf.op == Op.Rel {
                ranges[at] = relative_range(nodes[at].leaf.rel, nodes[at].leaf.a.integer, v.today, v.week_start)
            }
        } else if nodes[at].first > nodes.len || nodes[at].count > nodes.len - nodes[at].first || nodes[at].first <= at {
            // children come after their group: a cycle or an out-of-range run is refused
            ret (c, BadFilter)
        }
        at += 1usize
    }
    c.accept = accept
    c.ranges = ranges
    ret (c, ok)
}

fn eval_leaf(v: *const View, c: *const Compiled, index: usize, row: usize) -> bool {
    let l = &c.nodes[index].leaf
    if l.op == Op.Custom { ret l.pred(l.ctx, row) }
    let cell_null = table.is_null(v.t, l.column, row)
    if l.op == Op.Rel {
        if cell_null { ret false }
        let stamp = table.get_i64(v.t, l.column, row)
        ret stamp >= c.ranges[index].low && stamp < c.ranges[index].high
    }
    if l.op == Op.Null { ret cell_null }
    if l.op == Op.NotNull { ret !cell_null }
    if cell_null { ret negative_op(l.op) }
    let kind = table.column_kind(v.t, l.column)
    if kind == table.Kind.Dict { ret c.accept[index].entries[usize(table.dict_id(v.t, l.column, row))] }
    if kind == table.Kind.Str { ret text_verdict(l, table.get_str(v.t, l.column, row)) }
    if table.is_i32(kind) { ret number_verdict(l, true, i64(table.get_i32(v.t, l.column, row)), 0.0f64) }
    if table.is_i64(kind) { ret number_verdict(l, true, table.get_i64(v.t, l.column, row), 0.0f64) }
    if kind == table.Kind.Bool {
        var as_int = 0i64
        if table.get_bool(v.t, l.column, row) { as_int = 1i64 }
        ret number_verdict(l, true, as_int, 0.0f64)
    }
    ret number_verdict(l, false, 0i64, table.get_f64(v.t, l.column, row))
}

fn eval_node(v: *const View, c: *const Compiled, index: usize, row: usize) -> bool {
    let node = &c.nodes[index]
    if node.kind == NodeKind.Leaf { ret eval_leaf(v, c, index, row) }
    var any_pass = false
    var all_pass = true
    var at = 0usize
    while at < node.count {
        let pass = eval_node(v, c, node.first + at, row)
        if pass { any_pass = true } else { all_pass = false }
        // short circuit: an And stops at the first false, an Or at the first true
        if (node.kind == NodeKind.And || node.kind == NodeKind.NotAnd) && !pass { break }
        if (node.kind == NodeKind.Or || node.kind == NodeKind.NotOr) && pass { break }
        at += 1usize
    }
    if node.count == 0usize { ret true }
    if node.kind == NodeKind.And { ret all_pass }
    if node.kind == NodeKind.Or { ret any_pass }
    if node.kind == NodeKind.NotAnd { ret !all_pass }
    ret !any_pass
}

// Rebuilds the shown rows from the matched set, in the current sort order.
fn rebuild_shown(v: *View) {
    var count_shown = 0usize
    var at = 0usize
    while at < v.total {
        let row = v.order_rows[at]
        if bit_is_set(v.matched, usize(row)) {
            v.shown[count_shown] = row
            count_shown += 1usize
        }
        at += 1usize
    }
    v.shown_total = count_shown
}

fn bit_is_set(words: []const u64, index: usize) -> bool {
    ret ((words[index >> 6usize] >> u64(index & 63usize)) & 1u64) != 0u64
}

fn bit_put(words: []u64, index: usize) {
    words[index >> 6usize] = words[index >> 6usize] | (1u64 << u64(index & 63usize))
}

const MIN_PARALLEL_FILTER: usize = 8192usize
const MAX_FILTER_WORKERS: usize = 64usize
const FILTER_STACK: usize = 262144usize

type RangeJob = struct { work: fn(*void, usize, usize), ctx: *void, low: usize, high: usize }

fn range_work(j: *RangeJob) { j.work(j.ctx, j.low, j.high) }

// Runs `work(ctx, low, high)` over [0, total) cut into at most `workers` contiguous chunks,
// one thread each, and joins them. The one thread-job type of the grid modules: a second
// `spawn_all` instance costs the compiler enough arena to push the datagrid fixtures over.
fn run_ranges(scratch: *mem.Arena, total: usize, workers: usize, work: fn(*void, usize, usize), ctx: *void) -> err {
    var count = workers
    if count > MAX_FILTER_WORKERS { count = MAX_FILTER_WORKERS }
    if count < 1usize { count = 1usize }
    let (jobs, jobs_error) = mem.alloc[RangeJob](scratch, count)
    if jobs_error != ok { ret jobs_error }
    let chunk = (total + count - 1usize) / count
    var made = 0usize
    var low = 0usize
    while low < total {
        var high = low + chunk
        if high > total { high = total }
        jobs[made] = RangeJob { work: work, ctx: ctx, low: low, high: high }
        made += 1usize
        low = high
    }
    let (group, start_error) = thread.spawn_all[RangeJob](scratch, range_work, jobs[0usize..made], FILTER_STACK)
    if start_error != ok { ret start_error }
    ret thread.join_all(group)
}

type FilterCtx = struct {
    v: *const View,
    c: *const Compiled,
    verdicts: []u8,
    narrowing: bool
}

fn filter_range(ctx: *void, low: usize, high: usize) {
    let j = mem.cast[*FilterCtx](ctx)
    var at = low
    while at < high {
        let row = usize(j.v.order_rows[at])
        var pass = false
        if !j.narrowing || bit_is_set(j.v.matched, row) { pass = eval_node(j.v, j.c, 0usize, row) }
        if pass { j.verdicts[at] = 1u8 } else { j.verdicts[at] = 0u8 }
        at += 1usize
    }
}

// One verdict byte per display position, computed by `v.workers` threads over contiguous
// chunks (each writes only its own bytes, and the table and view are only read).
fn evaluate_parallel(v: *const View, c: *const Compiled, narrowing: bool, scratch: *mem.Arena) -> ([]u8, err) {
    let (verdicts, verdicts_error) = mem.alloc[u8](scratch, v.total)
    if verdicts_error != ok { ret (verdicts, verdicts_error) }
    var ctx = FilterCtx { v: v, c: c, verdicts: verdicts, narrowing: narrowing }
    let ran = run_ranges(scratch, v.total, v.workers, filter_range, mem.cast[*void](&ctx))
    ret (verdicts, ran)
}

// Filters the display order by the tree rooted at nodes[0]. The rows that pass keep their
// sort positions. With `refine` the new filter is taken to pass only rows the current one
// passes (typing on in a filter box, AND-ing a condition): only those rows are evaluated.
// An empty `nodes` clears the filter.
fn apply_filter(v: *View, nodes: []const Node, refine: bool, scratch: *mem.Arena) -> err {
    if nodes.len == 0usize {
        clear_filter(v)
        ret ok
    }
    let marker = mem.mark(scratch)
    let (compiled, compile_error) = compile(v, nodes, scratch)
    if compile_error != ok {
        mem.reset(scratch, marker)
        ret compile_error
    }
    let narrowing = refine && v.filtered
    var count_shown = 0usize
    var at = 0usize
    // the previous matches are consulted while the new ones are written: build into `next`
    var word = 0usize
    while word < v.next_matched.len {
        v.next_matched[word] = 0u64
        word += 1usize
    }
    var verdicts: []u8 = zero
    var chunked = false
    if !compiled.serial && v.workers > 1usize && v.total >= MIN_PARALLEL_FILTER {
        let (found, found_error) = evaluate_parallel(v, &compiled, narrowing, scratch)
        if found_error != ok {
            mem.reset(scratch, marker)
            ret found_error
        }
        verdicts = found
        chunked = true
    }
    while at < v.total {
        let row = v.order_rows[at]
        var pass = false
        if chunked {
            pass = verdicts[at] != 0u8
        } else if !narrowing || bit_is_set(v.matched, usize(row)) {
            pass = eval_node(v, &compiled, 0usize, usize(row))
        }
        if pass {
            bit_put(v.next_matched, usize(row))
            v.shown[count_shown] = row
            count_shown += 1usize
        }
        at += 1usize
    }
    mem.reset(scratch, marker)
    let held = v.matched
    v.matched = v.next_matched
    v.next_matched = held
    v.shown_total = count_shown
    v.filtered = true
    ret ok
}

fn clear_filter(v: *View) {
    v.filtered = false
    v.shown_total = 0usize
}

fn is_filtered(v: *const View) -> bool { ret v.filtered }

// ---- one row changed -------------------------------------------------------------
//
// A cell edit touches one row. Sorting 150,000 rows again to move one is not needed:
// `reposition` takes the row out of the sorted order and puts it back where the same keys
// would have placed it, found by a binary search (ties by row, as in `apply_sort`), and
// `refilter_row` re-evaluates the filter for that row alone.

const MAX_REPOSITION_KEYS: usize = 8usize

// A key's text order of one column for comparisons: the dictionary ranks when it is folded.
type KeyPrep = struct { ranks: []const u32, has_ranks: bool }

fn compare_u32(x: u32, y: u32) -> i32 {
    if x < y { ret -1i32 }
    if x > y { ret 1i32 }
    ret 0i32
}

// The order of rows x and y under one column key (without the row tie-break).
fn compare_by_column(v: *const View, key: Key, prep: KeyPrep, x: usize, y: usize) -> i32 {
    let t = v.t
    let xn = table.is_null(t, key.column, x)
    let yn = table.is_null(t, key.column, y)
    var c = 0i32
    if xn || yn {
        if xn && yn { c = 0i32 } else if xn { c = -1i32 } else { c = 1i32 }
    } else {
        let kind = table.column_kind(t, key.column)
        if table.is_i32(kind) {
            c = three_way_int(i64(table.get_i32(t, key.column, x)), i64(table.get_i32(t, key.column, y)))
        } else if table.is_i64(kind) {
            c = three_way_int(table.get_i64(t, key.column, x), table.get_i64(t, key.column, y))
        } else if kind == table.Kind.F64 {
            c = three_way_real(table.get_f64(t, key.column, x), table.get_f64(t, key.column, y))
        } else if kind == table.Kind.Bool {
            var bx = 0i64
            var by = 0i64
            if table.get_bool(t, key.column, x) { bx = 1i64 }
            if table.get_bool(t, key.column, y) { by = 1i64 }
            c = three_way_int(bx, by)
        } else if kind == table.Kind.Dict && key.fold && prep.has_ranks {
            c = compare_u32(prep.ranks[usize(table.dict_id(t, key.column, x))], prep.ranks[usize(table.dict_id(t, key.column, y))])
        } else {
            let sx = table.get_str(t, key.column, x)
            let sy = table.get_str(t, key.column, y)
            if key.fold { c = table.compare_fold(sx, sy) } else { c = compare_bytes(sx, sy) }
        }
    }
    if key.descending { ret 0i32 - c }
    ret c
}

fn compare_by_keys(v: *const View, keys: []const Key, preps: []const KeyPrep, x: usize, y: usize) -> i32 {
    var at = 0usize
    while at < keys.len {
        let key = keys[at]
        var c = 0i32
        if key.mode == KeyMode.Compare {
            c = three_way_int(i64(key.compare(key.ctx, u32(x), u32(y))), 0i64)
            if key.descending { c = 0i32 - c }
        } else if key.mode == KeyMode.KeyFn {
            c = compare_u64(key.key_fn(key.ctx, x), key.key_fn(key.ctx, y))
            if key.descending { c = 0i32 - c }
        } else {
            c = compare_by_column(v, key, preps[at], x, y)
        }
        if c != 0i32 { ret c }
        at += 1usize
    }
    if x < y { ret -1i32 }
    if x > y { ret 1i32 }
    ret 0i32
}

fn compare_u64(x: u64, y: u64) -> i32 {
    if x < y { ret -1i32 }
    if x > y { ret 1i32 }
    ret 0i32
}

// Puts `row` where `keys` place it in an order that is sorted by `keys` except for that row.
// The keys are the ones of the last `apply_sort`. `TooManyKeys` past eight keys.
fn reposition(v: *View, keys: []const Key, row: usize, scratch: *mem.Arena) -> err {
    if keys.len > MAX_REPOSITION_KEYS { ret TooManyKeys }
    var preps: [8]KeyPrep = zero
    var k = 0usize
    while k < keys.len {
        preps[k] = KeyPrep { ranks: v.order_rows[0usize..0usize], has_ranks: false }
        if keys[k].mode == KeyMode.Column && keys[k].fold && table.column_kind(v.t, keys[k].column) == table.Kind.Dict {
            let (rank_slice, rank_error) = table.ranks(v.t, keys[k].column, scratch)
            if rank_error != ok { ret rank_error }
            preps[k] = KeyPrep { ranks: rank_slice, has_ranks: true }
        }
        k += 1usize
    }
    // out of the order
    var at = 0usize
    while at < v.total && usize(v.order_rows[at]) != row { at += 1usize }
    if at >= v.total { ret NotInView }
    while at + 1usize < v.total {
        v.order_rows[at] = v.order_rows[at + 1usize]
        at += 1usize
    }
    let rest = v.total - 1usize
    // the first position whose row sorts after `row`
    var low = 0usize
    var high = rest
    while low < high {
        let middle = (low + high) / 2usize
        if compare_by_keys(v, keys, preps[0usize..keys.len], usize(v.order_rows[middle]), row) < 0i32 {
            low = middle + 1usize
        } else {
            high = middle
        }
    }
    // and back in
    var j = rest
    while j > low {
        v.order_rows[j] = v.order_rows[j - 1usize]
        j -= 1usize
    }
    v.order_rows[low] = u32(row)
    if v.filtered { rebuild_shown(v) }
    ret ok
}

// Re-evaluates the filter tree `nodes` for one row: its match bit and its place in the shown
// rows follow. A view with no filter is left alone.
fn refilter_row(v: *View, nodes: []const Node, row: usize, scratch: *mem.Arena) -> err {
    if !v.filtered || nodes.len == 0usize { ret ok }
    let marker = mem.mark(scratch)
    let (compiled, compile_error) = compile(v, nodes, scratch)
    if compile_error != ok {
        mem.reset(scratch, marker)
        ret compile_error
    }
    let pass = eval_node(v, &compiled, 0usize, row)
    mem.reset(scratch, marker)
    let word = row >> 6usize
    let bit = 1u64 << u64(row & 63usize)
    if pass {
        v.matched[word] = v.matched[word] | bit
    } else {
        v.matched[word] = v.matched[word] & (ALL64 ^ bit)
    }
    rebuild_shown(v)
    ret ok
}

// Whether the filter keeps `row`, as of the last `apply_filter` or `refilter_row`.
fn row_matches(v: *const View, row: usize) -> bool {
    if !v.filtered { ret true }
    ret bit_is_set(v.matched, row)
}
