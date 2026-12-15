// Conditional formatting rules of the data grid (docs/grid.md 5.5, the rules of
// `dxSpreadSheetConditionalFormattingRules` the grid reuses): a rule says which cells of a
// column it applies to and how they look; `format` answers the look of one cell.
//
// Kinds: `CellIs` (a number against one or two bounds, or text equal to the rule's text),
// `Text` (contains / begins / ends with), `Blank`, `Above` / `Below` the column's average,
// `Top` / `Bottom` N (or N percent) with ties kept, `Duplicate` / `Unique` values, a two- or
// three-colour `Scale`, a data `Bar` and an `Icons` set of up to five buckets.
//
// A cell takes, field by field, the first rule (in the order added) that sets the field, so
// the order is the priority. A rule marked `whole_row` is evaluated on its column but
// formats every cell of the row. Statistics (average, thresholds, minima, duplicate counts)
// are computed over the live rows of the table by `refresh`, which does nothing for a rule
// whose column has not changed since; the grid asks `format` per visible cell, O(rules).
// Text rules over a dictionary column are decided once per distinct entry.
//
// ponytail: statistics are over every live row, not the filtered view (DevExpress agrees).

use e.mem
use e.str
use e.algo.sort
use e.data.table as table
use e.gfx.paint
use e.ui.style

type Kind = enum u8 { CellIs, Text, Blank, Above, Below, Top, Bottom, Duplicate, Unique, Scale, Bar, Icons, Expr }
type Op = enum u8 { Eq, Ne, Lt, Le, Gt, Ge, Between, Contains, Begins, Ends }

type Rule = struct {
    column: usize,
    kind: Kind,
    op: Op,
    a: f64,
    b: f64,
    text: str,
    fold: bool,
    count: usize,
    percent: bool,
    ink: style.ColorRole,
    has_ink: bool,
    fill: paint.Color,
    has_fill: bool,
    bold: bool,
    whole_row: bool,
    low: paint.Color,
    mid: paint.Color,
    high: paint.Color,
    three: bool,
    buckets: u8,
    bar_only: bool,
    stop: bool,
    has_min: bool,
    min_value: f64,
    has_max: bool,
    max_value: f64,
    min_pct: bool,
    max_pct: bool,
    min_ptile: bool,
    max_ptile: bool,
    has_ignore: bool,
    ignore_above: f64,
    bar_solid: bool,
    bar_border: bool,
    bar_rtl: bool,
    bar_axis: u8,
    has_neg: bool,
    neg: paint.Color,
    show_axis: bool,
    axis: paint.Color,
    prog: []ExprNode,
    root: usize
}

// The look of one cell. `bar` is the filled fraction 0..1 of a data bar (0 for none); `icon`
// is 1..buckets for an icon set (0 for none).
type Format = struct {
    has_ink: bool,
    ink: style.ColorRole,
    has_fill: bool,
    fill: paint.Color,
    bold: bool,
    has_bar: bool,
    bar_only: bool,
    bar_solid: bool,
    bar_border: bool,
    bar_rtl: bool,
    bar_left: f32,
    bar_span: f32,
    bar_axis_at: f32,
    has_axis_line: bool,
    axis_line: paint.Color,
    bar: f32,
    bar_color: paint.Color,
    icon: u8,
    buckets: u8
}

type Stat = struct {
    built: u64,
    structure: u64,
    ready: bool,
    low: f64,
    high: f64,
    average: f64,
    threshold: f64,
    p_low: f64,
    p_high: f64,
    sorted: []f64,
    sorted_len: usize,
    entries: []u32
}

type Rules = struct {
    t: *const table.Table,
    rules: []Rule,
    stats: []Stat,
    total: usize
}

error TooMany
error BadColumn
error BadRule

fn rule(column: usize, kind: Kind) -> Rule {
    let none = paint.rgba(0.0, 0.0, 0.0, 0.0)
    ret Rule { column: column, kind: kind, op: Op.Eq, a: 0.0, b: 0.0, text: "", fold: true, count: 10usize, percent: false, ink: .Text, has_ink: false, fill: none, has_fill: false, bold: false, whole_row: false, low: none, mid: none, high: none, three: false, buckets: 3u8, bar_only: false, stop: false, has_min: false, min_value: 0.0, has_max: false, max_value: 0.0, min_pct: false, max_pct: false, min_ptile: false, max_ptile: false, has_ignore: false, ignore_above: 0.0, bar_solid: false, bar_border: false, bar_rtl: false, bar_axis: 0u8, has_neg: false, neg: none, show_axis: false, axis: paint.rgba(0.0, 0.0, 0.0, 1.0), prog: zero, root: 0usize }
}

// ---- expression rules ------------------------------------------------------------------------
//
// formula  = or ; or = and { "or" and } ; and = not { "and" not } ; not = "not" not | compare
// compare  = sum [ (= <> != < <= > >= | contains | begins | ends) sum | "is" ["not"] "null" ]
// sum      = term { (+ | -) term } ; term = atom { (* | /) atom }
// atom     = number | 'text' | true | false | [Column] | ( formula ) | - atom
// A comparison with a null cell is false (`is null` asks), a text against a number is false, text
// operators fold case, a division by zero is a null.

type ExprNode = struct { op: u8, l: i32, r: i32, num: f64, text: str, col: usize }

const X_NUM: u8 = 1u8
const X_TEXT: u8 = 2u8
const X_COL: u8 = 3u8
const X_ADD: u8 = 10u8
const X_SUB: u8 = 11u8
const X_MUL: u8 = 12u8
const X_DIV: u8 = 13u8
const X_NEG: u8 = 14u8
const X_EQ: u8 = 20u8
const X_NE: u8 = 21u8
const X_LT: u8 = 22u8
const X_LE: u8 = 23u8
const X_GT: u8 = 24u8
const X_GE: u8 = 25u8
const X_HAS: u8 = 26u8
const X_BEGIN: u8 = 27u8
const X_END: u8 = 28u8
const X_AND: u8 = 30u8
const X_OR: u8 = 31u8
const X_NOT: u8 = 32u8
const X_NULL: u8 = 33u8
const X_FULL: u8 = 34u8

type Parser = struct { src: str, at: usize, nodes: []ExprNode, n: usize, t: *const table.Table, bad: bool }

// A value of the formula: 0 null, 1 number, 2 text.
type Val = struct { kind: u8, num: f64, text: str }

fn expression(column: usize, text: str) -> Rule {
    var r = rule(column, Kind.Expr)
    r.text = text
    ret r
}

fn blank_at(p: *Parser) {
    while p.at < p.src.len && (p.src[p.at] == 32u8 || p.src[p.at] == 9u8 || p.src[p.at] == 10u8 || p.src[p.at] == 13u8) { p.at += 1usize }
}

fn word_char(b: u8) -> bool { ret (b >= 97u8 && b <= 122u8) || (b >= 65u8 && b <= 90u8) || (b >= 48u8 && b <= 57u8) || b == 95u8 }

// Takes the keyword `w` (any case) when it stands as a whole word.
fn take_word(p: *Parser, w: str) -> bool {
    blank_at(p)
    if p.at + w.len > p.src.len { ret false }
    if !same_at(p.src, p.at, w, true) { ret false }
    if p.at + w.len < p.src.len && word_char(p.src[p.at + w.len]) { ret false }
    p.at += w.len
    ret true
}

fn take_sign(p: *Parser, w: str) -> bool {
    blank_at(p)
    if p.at + w.len > p.src.len || !same_at(p.src, p.at, w, false) { ret false }
    p.at += w.len
    ret true
}

fn put(p: *Parser, n: ExprNode) -> i32 {
    if p.n >= p.nodes.len {
        p.bad = true
        ret 0i32
    }
    p.nodes[p.n] = n
    p.n += 1usize
    ret i32(p.n - 1usize)
}

fn node(op: u8, l: i32, r: i32) -> ExprNode { ret ExprNode { op: op, l: l, r: r, num: 0.0, text: "", col: 0usize } }

fn parse_or(p: *Parser) -> i32 {
    var left = parse_and(p)
    while !p.bad && take_word(p, "or") {
        let right = parse_and(p)
        left = put(p, node(X_OR, left, right))
    }
    ret left
}

fn parse_and(p: *Parser) -> i32 {
    var left = parse_not(p)
    while !p.bad && take_word(p, "and") {
        let right = parse_not(p)
        left = put(p, node(X_AND, left, right))
    }
    ret left
}

fn parse_not(p: *Parser) -> i32 {
    if take_word(p, "not") {
        let inner = parse_not(p)
        ret put(p, node(X_NOT, inner, 0i32))
    }
    ret parse_compare(p)
}

fn parse_compare(p: *Parser) -> i32 {
    let left = parse_sum(p)
    if p.bad { ret 0i32 }
    var op = 0u8
    if take_sign(p, "<>") || take_sign(p, "!=") { op = X_NE } else if take_sign(p, "<=") { op = X_LE } else if take_sign(p, ">=") { op = X_GE } else if take_sign(p, "<") { op = X_LT } else if take_sign(p, ">") { op = X_GT } else if take_sign(p, "=") { op = X_EQ } else if take_word(p, "contains") { op = X_HAS } else if take_word(p, "begins") { op = X_BEGIN } else if take_word(p, "ends") { op = X_END } else if take_word(p, "is") {
        var kind = X_NULL
        if take_word(p, "not") { kind = X_FULL }
        if !take_word(p, "null") {
            p.bad = true
            ret 0i32
        }
        ret put(p, node(kind, left, 0i32))
    }
    if op == 0u8 { ret left }
    let right = parse_sum(p)
    ret put(p, node(op, left, right))
}

fn parse_sum(p: *Parser) -> i32 {
    var left = parse_term(p)
    while !p.bad {
        var op = 0u8
        if take_sign(p, "+") { op = X_ADD } else if take_sign(p, "-") { op = X_SUB }
        if op == 0u8 { break }
        let right = parse_term(p)
        left = put(p, node(op, left, right))
    }
    ret left
}

fn parse_term(p: *Parser) -> i32 {
    var left = parse_atom(p)
    while !p.bad {
        var op = 0u8
        if take_sign(p, "*") { op = X_MUL } else if take_sign(p, "/") { op = X_DIV }
        if op == 0u8 { break }
        let right = parse_atom(p)
        left = put(p, node(op, left, right))
    }
    ret left
}

fn parse_atom(p: *Parser) -> i32 {
    blank_at(p)
    if p.bad || p.at >= p.src.len {
        p.bad = true
        ret 0i32
    }
    let c = p.src[p.at]
    if take_sign(p, "(") {
        let inner = parse_or(p)
        if !take_sign(p, ")") { p.bad = true }
        ret inner
    }
    if take_sign(p, "-") {
        let inner = parse_atom(p)
        ret put(p, node(X_NEG, inner, 0i32))
    }
    if c == 91u8 {
        let start = p.at + 1usize
        var stop = start
        while stop < p.src.len && p.src[stop] != 93u8 { stop += 1usize }
        if stop >= p.src.len {
            p.bad = true
            ret 0i32
        }
        var col = 0usize
        var found = false
        while col < table.column_count(p.t) && !found {
            if text_hit(table.column_name(p.t, col), p.src[start..stop], Op.Eq, true) { found = true } else { col += 1usize }
        }
        if !found {
            p.bad = true
            ret 0i32
        }
        p.at = stop + 1usize
        var n = node(X_COL, 0i32, 0i32)
        n.col = col
        ret put(p, n)
    }
    if c == 39u8 {
        let start = p.at + 1usize
        var stop = start
        while stop < p.src.len && p.src[stop] != 39u8 { stop += 1usize }
        if stop >= p.src.len {
            p.bad = true
            ret 0i32
        }
        p.at = stop + 1usize
        var n = node(X_TEXT, 0i32, 0i32)
        n.text = p.src[start..stop]
        ret put(p, n)
    }
    if take_word(p, "true") {
        var n = node(X_NUM, 0i32, 0i32)
        n.num = 1.0
        ret put(p, n)
    }
    if take_word(p, "false") { ret put(p, node(X_NUM, 0i32, 0i32)) }
    if (c >= 48u8 && c <= 57u8) || c == 46u8 {
        var stop = p.at
        while stop < p.src.len && ((p.src[stop] >= 48u8 && p.src[stop] <= 57u8) || p.src[stop] == 46u8) { stop += 1usize }
        let (v, parse_error) = str.parse_f64(p.src[p.at..stop])
        if parse_error != ok {
            p.bad = true
            ret 0i32
        }
        p.at = stop
        var n = node(X_NUM, 0i32, 0i32)
        n.num = v
        ret put(p, n)
    }
    p.bad = true
    ret 0i32
}

// Compiles the rule's formula into `nodes`; false when it does not parse.
fn compile(t: *const table.Table, text: str, nodes: []ExprNode) -> (usize, bool) {
    var p = Parser { src: text, at: 0usize, nodes: nodes, n: 0usize, t: t, bad: false }
    let root = parse_or(&p)
    blank_at(&p)
    if p.bad || p.at != p.src.len || p.n == 0usize { ret (0usize, false) }
    ret (usize(root), true)
}

fn value_of(t: *const table.Table, prog: []const ExprNode, i: usize, row: usize) -> Val {
    let n = prog[i]
    if n.op == X_NUM { ret Val { kind: 1u8, num: n.num, text: "" } }
    if n.op == X_TEXT { ret Val { kind: 2u8, num: 0.0, text: n.text } }
    if n.op == X_COL {
        if table.is_null(t, n.col, row) { ret Val { kind: 0u8, num: 0.0, text: "" } }
        let kind = table.column_kind(t, n.col)
        if is_text(kind) { ret Val { kind: 2u8, num: 0.0, text: table.get_str(t, n.col, row) } }
        if is_numeric(kind) { ret Val { kind: 1u8, num: number(t, n.col, kind, row), text: "" } }
        ret Val { kind: 0u8, num: 0.0, text: "" }
    }
    if n.op == X_NEG {
        let v = value_of(t, prog, usize(n.l), row)
        if v.kind != 1u8 { ret Val { kind: 0u8, num: 0.0, text: "" } }
        ret Val { kind: 1u8, num: 0.0 - v.num, text: "" }
    }
    if n.op >= X_ADD && n.op <= X_DIV {
        let x = value_of(t, prog, usize(n.l), row)
        let y = value_of(t, prog, usize(n.r), row)
        if x.kind != 1u8 || y.kind != 1u8 { ret Val { kind: 0u8, num: 0.0, text: "" } }
        if n.op == X_ADD { ret Val { kind: 1u8, num: x.num + y.num, text: "" } }
        if n.op == X_SUB { ret Val { kind: 1u8, num: x.num - y.num, text: "" } }
        if n.op == X_MUL { ret Val { kind: 1u8, num: x.num * y.num, text: "" } }
        if y.num == 0.0 { ret Val { kind: 0u8, num: 0.0, text: "" } }
        ret Val { kind: 1u8, num: x.num / y.num, text: "" }
    }
    ret Val { kind: 0u8, num: 0.0, text: "" }
}

fn truth(t: *const table.Table, prog: []const ExprNode, i: usize, row: usize) -> bool {
    let n = prog[i]
    if n.op == X_AND { ret truth(t, prog, usize(n.l), row) && truth(t, prog, usize(n.r), row) }
    if n.op == X_OR { ret truth(t, prog, usize(n.l), row) || truth(t, prog, usize(n.r), row) }
    if n.op == X_NOT { ret !truth(t, prog, usize(n.l), row) }
    if n.op == X_NULL { ret value_of(t, prog, usize(n.l), row).kind == 0u8 }
    if n.op == X_FULL { ret value_of(t, prog, usize(n.l), row).kind != 0u8 }
    if n.op >= X_EQ && n.op <= X_END {
        let x = value_of(t, prog, usize(n.l), row)
        let y = value_of(t, prog, usize(n.r), row)
        if x.kind == 0u8 || y.kind == 0u8 || x.kind != y.kind { ret false }
        if x.kind == 2u8 {
            if n.op == X_EQ { ret text_hit(x.text, y.text, Op.Eq, true) }
            if n.op == X_NE { ret text_hit(x.text, y.text, Op.Ne, true) }
            if n.op == X_HAS { ret text_hit(x.text, y.text, Op.Contains, true) }
            if n.op == X_BEGIN { ret text_hit(x.text, y.text, Op.Begins, true) }
            if n.op == X_END { ret text_hit(x.text, y.text, Op.Ends, true) }
            ret false
        }
        if n.op == X_EQ { ret x.num == y.num }
        if n.op == X_NE { ret x.num != y.num }
        if n.op == X_LT { ret x.num < y.num }
        if n.op == X_LE { ret x.num <= y.num }
        if n.op == X_GT { ret x.num > y.num }
        if n.op == X_GE { ret x.num >= y.num }
        ret false
    }
    let v = value_of(t, prog, i, row)
    ret v.kind == 1u8 && v.num != 0.0
}

fn create(a: *mem.Arena, t: *const table.Table, capacity: usize) -> (Rules, err) {
    let (rules, rules_error) = mem.alloc[Rule](a, capacity)
    if rules_error != ok { ret (zero, rules_error) }
    let (stats, stats_error) = mem.alloc[Stat](a, capacity)
    if stats_error != ok { ret (zero, stats_error) }
    ret (Rules { t: t, rules: rules, stats: stats, total: 0usize }, ok)
}

fn count(rs: *const Rules) -> usize { ret rs.total }

fn is_numeric(k: table.Kind) -> bool {
    ret k == table.Kind.I32 || k == table.Kind.I64 || k == table.Kind.F64 || k == table.Kind.Bool
}

fn is_text(k: table.Kind) -> bool { ret k == table.Kind.Str || k == table.Kind.Dict }

fn number(t: *const table.Table, column: usize, kind: table.Kind, row: usize) -> f64 {
    if kind == table.Kind.I32 { ret f64(table.get_i32(t, column, row)) }
    if kind == table.Kind.I64 { ret f64(table.get_i64(t, column, row)) }
    if kind == table.Kind.F64 { ret table.get_f64(t, column, row) }
    if table.get_bool(t, column, row) { ret 1.0f64 }
    ret 0.0f64
}

fn fold_byte(b: u8) -> u8 {
    if b >= 97u8 && b <= 122u8 { ret b - 32u8 }
    ret b
}

fn same_at(s: str, at: usize, needle: str, fold: bool) -> bool {
    var i = 0usize
    while i < needle.len {
        var x = s[at + i]
        var y = needle[i]
        if fold {
            x = fold_byte(x)
            y = fold_byte(y)
        }
        if x != y { ret false }
        i += 1usize
    }
    ret true
}

// Does `s` equal / contain / begin / end with `needle` (the rule's op).
fn text_hit(s: str, needle: str, op: Op, fold: bool) -> bool {
    if op == Op.Eq { ret s.len == needle.len && same_at(s, 0usize, needle, fold) }
    if op == Op.Ne { ret !(s.len == needle.len && same_at(s, 0usize, needle, fold)) }
    if needle.len > s.len { ret false }
    if op == Op.Begins { ret same_at(s, 0usize, needle, fold) }
    if op == Op.Ends { ret same_at(s, s.len - needle.len, needle, fold) }
    var at = 0usize
    while at + needle.len <= s.len {
        if same_at(s, at, needle, fold) { ret true }
        at += 1usize
    }
    ret false
}

fn number_hit(v: f64, op: Op, a: f64, b: f64) -> bool {
    if op == Op.Eq { ret v == a }
    if op == Op.Ne { ret v != a }
    if op == Op.Lt { ret v < a }
    if op == Op.Le { ret v <= a }
    if op == Op.Gt { ret v > a }
    if op == Op.Ge { ret v >= a }
    if op == Op.Between {
        var lo = a
        var hi = b
        if lo > hi {
            lo = b
            hi = a
        }
        ret v >= lo && v <= hi
    }
    ret false
}

// First index of `sorted[..n]` whose value is >= v (lower bound) or > v (upper bound).
fn bound(sorted: []const f64, n: usize, v: f64, upper: bool) -> usize {
    var lo = 0usize
    var hi = n
    while lo < hi {
        let mid = (lo + hi) >> 1usize
        let x = sorted[mid]
        var go_right = x < v
        if upper { go_right = x <= v }
        if go_right { lo = mid + 1usize } else { hi = mid }
    }
    ret lo
}

type Order = struct { unused: u8 }

fn by_value(c: *Order, x: f64, y: f64) -> i32 {
    if x < y { ret -1i32 }
    if x > y { ret 1i32 }
    ret 0i32
}

fn needs_sorted(k: Kind) -> bool { ret k == Kind.Duplicate || k == Kind.Unique }

// Adds a rule at the lowest priority; the answer is its index.
fn add(a: *mem.Arena, rs: *Rules, r: Rule) -> (usize, err) {
    if rs.total >= rs.rules.len { ret (0usize, TooMany) }
    let t = rs.t
    if r.column >= table.column_count(t) { ret (0usize, BadColumn) }
    let kind = table.column_kind(t, r.column)
    var ok_kind = true
    if r.kind == Kind.CellIs {
        if is_text(kind) { ok_kind = r.op == Op.Eq || r.op == Op.Ne } else { ok_kind = r.op != Op.Contains && r.op != Op.Begins && r.op != Op.Ends }
    }
    if r.kind == Kind.Text { ok_kind = is_text(kind) && (r.op == Op.Contains || r.op == Op.Begins || r.op == Op.Ends) }
    if r.kind == Kind.Above || r.kind == Kind.Below || r.kind == Kind.Top || r.kind == Kind.Bottom || r.kind == Kind.Scale || r.kind == Kind.Bar || r.kind == Kind.Icons { ok_kind = is_numeric(kind) && kind != table.Kind.Bool }
    if r.kind == Kind.Duplicate || r.kind == Kind.Unique { ok_kind = is_numeric(kind) || kind == table.Kind.Dict }
    if !ok_kind { ret (0usize, BadRule) }
    if r.kind == Kind.Icons && (r.buckets < 2u8 || r.buckets > 5u8) { ret (0usize, BadRule) }
    var stat: Stat = zero
    if needs_sorted(r.kind) && is_numeric(kind) {
        let (sorted, sorted_error) = mem.alloc[f64](a, table.capacity(t))
        if sorted_error != ok { ret (0usize, sorted_error) }
        stat.sorted = sorted
    }
    if kind == table.Kind.Dict && (needs_sorted(r.kind) || r.kind == Kind.Text || r.kind == Kind.CellIs) {
        let (entries, entries_error) = mem.alloc[u32](a, table.dict_capacity(t, r.column))
        if entries_error != ok { ret (0usize, entries_error) }
        stat.entries = entries
    }
    var held = r
    if r.kind == Kind.Expr {
        let (nodes, nodes_error) = mem.alloc[ExprNode](a, r.text.len + 1usize)
        if nodes_error != ok { ret (0usize, nodes_error) }
        let (root, parsed) = compile(t, r.text, nodes)
        if !parsed { ret (0usize, BadRule) }
        held.prog = nodes
        held.root = root
    }
    let at = rs.total
    rs.rules[at] = held
    rs.stats[at] = stat
    rs.total += 1usize
    ret (at, ok)
}

fn remove_all(rs: *Rules) { rs.total = 0usize }

// Takes rule `at` out; the rules after it move up (statistics with them).
fn remove(rs: *Rules, at: usize) {
    if at >= rs.total { ret }
    var i = at
    while i + 1usize < rs.total {
        rs.rules[i] = rs.rules[i + 1usize]
        rs.stats[i] = rs.stats[i + 1usize]
        i += 1usize
    }
    rs.total -= 1usize
}

// Exchanges two rules (their order is the order they are applied in).
fn swap(rs: *Rules, x: usize, y: usize) {
    if x >= rs.total || y >= rs.total { ret }
    let r = rs.rules[x]
    rs.rules[x] = rs.rules[y]
    rs.rules[y] = r
    let st = rs.stats[x]
    rs.stats[x] = rs.stats[y]
    rs.stats[y] = st
}

// Recomputes the statistics of the rules whose column (or row set) changed.
fn refresh(rs: *Rules, scratch: *mem.Arena) -> err {
    let t = rs.t
    var i = 0usize
    while i < rs.total {
        let r = rs.rules[i]
        let version = table.column_version(t, r.column)
        let structure = table.structure_version(t)
        let s = &rs.stats[i]
        if !s.ready || s.built != version || s.structure != structure {
            try build_stat(rs, scratch, i)
            s.built = version
            s.structure = structure
            s.ready = true
        }
        i += 1usize
    }
    ret ok
}

fn build_stat(rs: *Rules, scratch: *mem.Arena, index: usize) -> err {
    let t = rs.t
    let r = rs.rules[index]
    let s = &rs.stats[index]
    if r.kind == Kind.Expr { ret ok }
    let kind = table.column_kind(t, r.column)
    let rows = table.row_count(t)
    if kind == table.Kind.Dict && s.entries.len != 0usize {
        let n = table.dict_len(t, r.column)
        var id = 0usize
        while id < n {
            var verdict = 0u32
            let text = table.dict_str(t, r.column, u32(id))
            if r.kind == Kind.Text || r.kind == Kind.CellIs {
                if text_hit(text, r.text, r.op, r.fold) { verdict = 1u32 }
            }
            s.entries[id] = verdict
            id += 1usize
        }
        if needs_sorted(r.kind) {
            id = 0usize
            while id < n {
                s.entries[id] = 0u32
                id += 1usize
            }
            var row = 0usize
            while row < rows {
                if table.is_live(t, row) && !table.is_null(t, r.column, row) { s.entries[usize(table.dict_id(t, r.column, row))] += 1u32 }
                row += 1usize
            }
        }
        ret ok
    }
    if !is_numeric(kind) { ret ok }
    // numeric statistics over the live, non-null rows
    var live = 0usize
    var sum = 0.0f64
    var low = 0.0f64
    var high = 0.0f64
    var row = 0usize
    while row < rows {
        if table.is_live(t, row) && !table.is_null(t, r.column, row) && !(r.has_ignore && number(t, r.column, kind, row) > r.ignore_above) {
            let v = number(t, r.column, kind, row)
            if live == 0usize {
                low = v
                high = v
            }
            if v < low { low = v }
            if v > high { high = v }
            sum += v
            live += 1usize
        }
        row += 1usize
    }
    s.low = low
    s.high = high
    s.average = 0.0f64
    if live != 0usize { s.average = sum / f64(live) }
    let want_ptile = (r.has_min && r.min_ptile) || (r.has_max && r.max_ptile)
    let want_sorted = needs_sorted(r.kind) || r.kind == Kind.Top || r.kind == Kind.Bottom || want_ptile
    if !want_sorted { ret ok }
    let marker = mem.mark(scratch)
    var values: []f64 = s.sorted
    if s.sorted.len == 0usize {
        let (spare, spare_error) = mem.alloc[f64](scratch, live + 1usize)
        if spare_error != ok { ret spare_error }
        values = spare
    }
    var n = 0usize
    row = 0usize
    while row < rows {
        if table.is_live(t, row) && !table.is_null(t, r.column, row) && !(r.has_ignore && number(t, r.column, kind, row) > r.ignore_above) {
            values[n] = number(t, r.column, kind, row)
            n += 1usize
        }
        row += 1usize
    }
    var by: Order = Order { unused: 0u8 }
    sort.in_place_by[f64, Order](values[0usize..n], &by, by_value)
    s.sorted_len = n
    // Percentile bounds (v3's wizard): the value standing that share of the way up the sorted values
    if want_ptile && n != 0usize {
        if r.has_min && r.min_ptile {
            var at = usize(f64(n - 1usize) * r.min_value / 100.0)
            if at >= n { at = n - 1usize }
            s.p_low = values[at]
        }
        if r.has_max && r.max_ptile {
            var at_high = usize(f64(n - 1usize) * r.max_value / 100.0)
            if at_high >= n { at_high = n - 1usize }
            s.p_high = values[at_high]
        }
    }
    if r.kind == Kind.Top || r.kind == Kind.Bottom {
        var take = r.count
        if r.percent { take = (n * r.count + 99usize) / 100usize }
        if take < 1usize { take = 1usize }
        if take > n { take = n }
        if n != 0usize {
            if r.kind == Kind.Top { s.threshold = values[n - take] } else { s.threshold = values[take - 1usize] }
        }
    }
    mem.reset(scratch, marker)
    ret ok
}

fn merge_ink(f: *Format, r: *const Rule) {
    if r.has_ink && !f.has_ink {
        f.has_ink = true
        f.ink = r.ink
    }
    if r.has_fill && !f.has_fill {
        f.has_fill = true
        f.fill = r.fill
    }
    if r.bold { f.bold = true }
}

fn lerp(x: paint.Color, y: paint.Color, t: f32) -> paint.Color {
    ret paint.rgba(x.red + (y.red - x.red) * t, x.green + (y.green - x.green) * t, x.blue + (y.blue - x.blue) * t, x.alpha + (y.alpha - x.alpha) * t)
}

// Does rule `i` hold for the row's cell of its column?
fn holds(rs: *const Rules, i: usize, row: usize) -> bool {
    let t = rs.t
    let r = &rs.rules[i]
    let s = &rs.stats[i]
    if r.kind == Kind.Expr { ret truth(t, r.prog, r.root, row) }
    let kind = table.column_kind(t, r.column)
    let null = table.is_null(t, r.column, row)
    if r.kind == Kind.Blank { ret null }
    if null { ret false }
    if is_text(kind) && (r.kind == Kind.Text || r.kind == Kind.CellIs) {
        if kind == table.Kind.Dict && s.entries.len != 0usize { ret s.entries[usize(table.dict_id(t, r.column, row))] == 1u32 }
        ret text_hit(table.get_str(t, r.column, row), r.text, r.op, r.fold)
    }
    if kind == table.Kind.Dict && needs_sorted(r.kind) {
        let c = s.entries[usize(table.dict_id(t, r.column, row))]
        if r.kind == Kind.Duplicate { ret c > 1u32 }
        ret c == 1u32
    }
    if !is_numeric(kind) { ret false }
    let v = number(t, r.column, kind, row)
    if r.kind == Kind.CellIs { ret number_hit(v, r.op, r.a, r.b) }
    if r.kind == Kind.Above { ret v > s.average }
    if r.kind == Kind.Below { ret v < s.average }
    if r.kind == Kind.Top { ret s.sorted_len != 0usize && v >= s.threshold }
    if r.kind == Kind.Bottom { ret s.sorted_len != 0usize && v <= s.threshold }
    if needs_sorted(r.kind) {
        let n = bound(s.sorted, s.sorted_len, v, true) - bound(s.sorted, s.sorted_len, v, false)
        if r.kind == Kind.Duplicate { ret n > 1usize }
        ret n == 1usize
    }
    ret true
}

// The look of the cell of `column` in storage `row`. Call `refresh` after the table changes.
fn format(rs: *const Rules, row: usize, column: usize) -> Format {
    var f: Format = zero
    var i = 0usize
    while i < rs.total {
        let r = &rs.rules[i]
        if r.column == column || r.whole_row {
            if holds(rs, i, row) {
                if r.kind == Kind.Scale || r.kind == Kind.Bar || r.kind == Kind.Icons {
                    apply_range(rs, i, row, &f)
                } else {
                    merge_ink(&f, r)
                }
                // Stop If True (v3): the rules after this one are not applied to the cell
                if r.stop { break }
            }
        }
        i += 1usize
    }
    ret f
}

fn apply_range(rs: *const Rules, i: usize, row: usize, f: *Format) {
    let t = rs.t
    let r = &rs.rules[i]
    let s = &rs.stats[i]
    let v = number(t, r.column, table.column_kind(t, r.column), row)
    // Minimum / Maximum of the wizard: a number replaces the column's lowest or highest value
    var low = s.low
    var high = s.high
    if r.has_min {
        low = r.min_value
        // Percent: a share of the way from the column's lowest to its highest value
        if r.min_pct { low = s.low + (s.high - s.low) * r.min_value / 100.0 }
        if r.min_ptile { low = s.p_low }
    }
    if r.has_max {
        high = r.max_value
        if r.max_pct { high = s.low + (s.high - s.low) * r.max_value / 100.0 }
        if r.max_ptile { high = s.p_high }
    }
    var x = 1.0f32
    if high > low { x = f32((v - low) / (high - low)) }
    if x < 0.0f32 { x = 0.0f32 }
    if x > 1.0f32 { x = 1.0f32 }
    if r.kind == Kind.Scale {
        if f.has_fill { ret }
        var c = lerp(r.low, r.high, x)
        if r.three {
            if x < 0.5f32 { c = lerp(r.low, r.mid, x * 2.0f32) } else { c = lerp(r.mid, r.high, (x - 0.5f32) * 2.0f32) }
        }
        f.has_fill = true
        f.fill = c
        ret
    }
    if r.kind == Kind.Bar {
        if f.has_bar { ret }
        f.has_bar = true
        f.bar_only = r.bar_only
        f.bar_solid = r.bar_solid
        f.bar_border = r.bar_border
        f.bar_rtl = r.bar_rtl
        f.bar = x
        f.bar_color = r.fill
        // the axis (Axis Settings): Automatic puts it at zero when the range crosses zero, Cell midpoint
        // in the middle, None at the left edge; the bar runs from the axis to the value
        var axis = 0.0f32
        if r.bar_axis == 1u8 { axis = 0.5f32 }
        if r.bar_axis == 0u8 && low < 0.0 && high > 0.0 { axis = f32((0.0 - low) / (high - low)) }
        var near_edge = axis
        var far_edge = x
        if x < axis {
            near_edge = x
            far_edge = axis
        }
        f.bar_span = far_edge - near_edge
        f.bar_left = near_edge
        if r.bar_rtl { f.bar_left = 1.0f32 - far_edge }
        // Negative Bar Appearance: a colour of its own for the bars below zero; Axis Settings: the axis
        // drawn as a line in its colour where the bars start
        if r.has_neg && v < 0.0 { f.bar_color = r.neg }
        if r.show_axis && axis > 0.0f32 && axis < 1.0f32 {
            f.has_axis_line = true
            f.bar_axis_at = axis
            if r.bar_rtl { f.bar_axis_at = 1.0f32 - axis }
            f.axis_line = r.axis
        }
        ret
    }
    if f.icon != 0u8 { ret }
    var bucket = u8(x * f32(r.buckets)) + 1u8
    if bucket > r.buckets { bucket = r.buckets }
    f.icon = bucket
    f.buckets = r.buckets
}
