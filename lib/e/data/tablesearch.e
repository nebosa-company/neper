// Search and value lists over an `e.data.table` (docs/grid.md 5.4, steps 5 and 6).
//
// `find` is the incremental search of the grid (`Locate` / `LocateNext` / previous): over a
// display order (the rows of a view, or of a grouping) it answers the first position, from a
// start and in a direction, whose cell begins with or contains the text, optionally
// wrapping round. A dictionary column evaluates the match once per distinct entry, so a
// row costs one array read and a search costs O(entries + distance); a heap string column
// tests each row. Text is ASCII upper-case folded unless `fold` is false.
//
// `value_list` is the distinct-value list of a column's filter popup: the dictionary
// entries in use among the given rows with their row counts, in fold order, plus the count
// of null cells, without a scan of strings per row.

use e.mem
use e.str
use e.time
use e.algo.sort
use e.data.table as table
use e.data.tableview as view

type Mode = enum u8 { Begins, Within }

// One distinct value of a column: its dictionary id and how many of the rows have it.
type Value = struct { id: u32, count: u32 }

error BadColumn
error TooSmall

fn row_matches(t: *const table.Table, column: usize, kind: table.Kind, accepted: []const bool, text: str, mode: Mode, fold: bool, row: usize) -> bool {
    if table.is_null(t, column, row) { ret false }
    if kind == table.Kind.Dict { ret accepted[usize(table.dict_id(t, column, row))] }
    ret view.contains_text(table.get_str(t, column, row), text, !fold, mode == Mode.Begins, false)
}

// The first position of `rows`, examined from `start` (inclusive) forward or backward and
// wrapping round when `wrap`, whose cell in `column` begins with or contains `text`. The
// empty text matches every non-null cell.
fn find(v: *const view.View, rows: []const u32, column: usize, text: str, mode: Mode, fold: bool, start: usize, forward: bool, wrap: bool, scratch: *mem.Arena) -> (usize, bool, err) {
    let t = v.t
    if column >= table.column_count(t) { ret (0usize, false, BadColumn) }
    let kind = table.column_kind(t, column)
    if kind != table.Kind.Str && kind != table.Kind.Dict { ret (0usize, false, BadColumn) }
    if rows.len == 0usize { ret (0usize, false, ok) }
    let marker = mem.mark(scratch)
    var accepted: []bool = zero
    if kind == table.Kind.Dict {
        let n = table.dict_len(t, column)
        if n != 0usize {
            let (flags, flags_error) = mem.alloc[bool](scratch, n)
            if flags_error != ok { ret (0usize, false, flags_error) }
            var id = 0usize
            while id < n {
                flags[id] = view.contains_text(table.dict_str(t, column, u32(id)), text, !fold, mode == Mode.Begins, false)
                id += 1usize
            }
            accepted = flags
        }
    }
    var at = start
    if at >= rows.len {
        if !wrap {
            mem.reset(scratch, marker)
            ret (0usize, false, ok)
        }
        if forward { at = 0usize } else { at = rows.len - 1usize }
    }
    var examined = 0usize
    var limit = rows.len
    if !wrap {
        if forward { limit = rows.len - at } else { limit = at + 1usize }
    }
    while examined < limit {
        if row_matches(t, column, kind, accepted, text, mode, fold, usize(rows[at])) {
            mem.reset(scratch, marker)
            ret (at, true, ok)
        }
        examined += 1usize
        if forward {
            at += 1usize
            if at == rows.len { at = 0usize }
        } else {
            if at == 0usize { at = rows.len - 1usize } else { at -= 1usize }
        }
    }
    mem.reset(scratch, marker)
    ret (0usize, false, ok)
}

type RankCtx = struct { ranks: []const u32 }

fn by_rank(c: *RankCtx, x: u32, y: u32) -> i32 {
    let rx = c.ranks[usize(x)]
    let ry = c.ranks[usize(y)]
    if rx < ry { ret -1i32 }
    if rx > ry { ret 1i32 }
    ret 0i32
}

// The distinct values of a dictionary column among `rows`, in fold order: `out` receives up
// to `out.len` values (`TooSmall` when there are more) and the answer is how many, then the
// number of null cells. With `merge_fold` the entries that differ only in ASCII case are
// one value (its id is the first by dictionary order; its count is the sum).
fn value_list(v: *view.View, column: usize, rows: []const u32, merge_fold: bool, out: []Value, scratch: *mem.Arena) -> (usize, usize, err) {
    let t = v.t
    if column >= table.column_count(t) || table.column_kind(t, column) != table.Kind.Dict { ret (0usize, 0usize, BadColumn) }
    let marker = mem.mark(scratch)
    let n = table.dict_len(t, column)
    var nulls = 0usize
    if n == 0usize {
        var at = 0usize
        while at < rows.len {
            nulls += 1usize
            at += 1usize
        }
        mem.reset(scratch, marker)
        ret (0usize, nulls, ok)
    }
    let (counts, counts_error) = mem.alloc[u32](scratch, n)
    if counts_error != ok { ret (0usize, 0usize, counts_error) }
    var id = 0usize
    while id < n {
        counts[id] = 0u32
        id += 1usize
    }
    var at = 0usize
    while at < rows.len {
        let row = usize(rows[at])
        if table.is_null(t, column, row) {
            nulls += 1usize
        } else {
            counts[usize(table.dict_id(t, column, row))] += 1u32
        }
        at += 1usize
    }
    let (used, used_error) = mem.alloc[u32](scratch, n)
    if used_error != ok {
        mem.reset(scratch, marker)
        ret (0usize, 0usize, used_error)
    }
    var used_count = 0usize
    id = 0usize
    while id < n {
        if counts[id] != 0u32 {
            used[used_count] = u32(id)
            used_count += 1usize
        }
        id += 1usize
    }
    let (rank_slice, rank_error) = table.ranks(v.t, column, scratch)
    if rank_error != ok {
        mem.reset(scratch, marker)
        ret (0usize, 0usize, rank_error)
    }
    var ctx = RankCtx { ranks: rank_slice }
    let sort_error = sort.stable_in_place_by[u32, RankCtx](scratch, used[0usize..used_count], &ctx, by_rank)
    if sort_error != ok {
        mem.reset(scratch, marker)
        ret (0usize, 0usize, sort_error)
    }
    var written = 0usize
    at = 0usize
    while at < used_count {
        let entry = used[at]
        if merge_fold && written > 0usize && rank_slice[usize(out[written - 1usize].id)] == rank_slice[usize(entry)] {
            out[written - 1usize].count += counts[usize(entry)]
        } else {
            if written >= out.len {
                mem.reset(scratch, marker)
                ret (written, nulls, TooSmall)
            }
            out[written] = Value { id: entry, count: counts[usize(entry)] }
            written += 1usize
        }
        at += 1usize
    }
    mem.reset(scratch, marker)
    ret (written, nulls, ok)
}

// ---- display text, spans and the find panel ---------------------------------------

// Writes the text a cell is searched as: `f(ctx, column, row, scratch)`; the text may live in
// `scratch`, which the search resets after every row.
type Display = struct { f: fn(*void, usize, usize, *mem.Arena) -> str, ctx: *void }

// Strings as they are, integers and enums in decimal, booleans as true/false, floats as the
// shortest text that reads back, dates as YYYY-MM-DD. `ctx` is the `*table.Table`.
fn plain_display(ctx: *void, column: usize, row: usize, scratch: *mem.Arena) -> str {
    let t = mem.cast[*table.Table](ctx)
    let kind = table.column_kind(t, column)
    if kind == table.Kind.Str { ret table.get_str(t, column, row) }
    if kind == table.Kind.Dict { ret table.dict_str(t, column, table.dict_id(t, column, row)) }
    let (b, b_error) = str.builder(scratch, 40usize)
    if b_error != ok { ret "" }
    var sb = b
    if table.is_i32(kind) { let _ = str.push_i64(&sb, i64(table.get_i32(t, column, row))) }
    if kind == table.Kind.I64 { let _ = str.push_i64(&sb, table.get_i64(t, column, row)) }
    if kind == table.Kind.F64 { let _ = str.push_f64(&sb, table.get_f64(t, column, row)) }
    if kind == table.Kind.Bool {
        if table.get_bool(t, column, row) { let _ = str.push(&sb, "true") } else { let _ = str.push(&sb, "false") }
    }
    if kind == table.Kind.Date {
        var day = table.get_i64(t, column, row) / 86400000000i64
        if table.get_i64(t, column, row) % 86400000000i64 < 0i64 { day -= 1i64 }
        let (year, month, of_month) = time.civil_from_days(day)
        let _ = str.push_i64(&sb, year)
        let _ = str.push_byte(&sb, 45u8)
        if month < 10i64 { let _ = str.push_byte(&sb, 48u8) }
        let _ = str.push_i64(&sb, month)
        let _ = str.push_byte(&sb, 45u8)
        if of_month < 10i64 { let _ = str.push_byte(&sb, 48u8) }
        let _ = str.push_i64(&sb, of_month)
    }
    ret str.done(&sb)
}

fn display_matches(d: Display, column: usize, row: usize, text: str, mode: Mode, fold: bool, scratch: *mem.Arena) -> bool {
    let marker = mem.mark(scratch)
    let shown = d.f(d.ctx, column, row, scratch)
    let hit = view.contains_text(shown, text, !fold, mode == Mode.Begins, false)
    mem.reset(scratch, marker)
    ret hit
}

// `find` over the display text of `column`, whatever its kind; null cells never match.
fn find_display(v: *const view.View, rows: []const u32, column: usize, text: str, mode: Mode, fold: bool, start: usize, forward: bool, wrap: bool, d: Display, scratch: *mem.Arena) -> (usize, bool, err) {
    let t = v.t
    if column >= table.column_count(t) { ret (0usize, false, BadColumn) }
    if rows.len == 0usize { ret (0usize, false, ok) }
    var at = start
    if at >= rows.len {
        if !wrap { ret (0usize, false, ok) }
        if forward { at = 0usize } else { at = rows.len - 1usize }
    }
    var limit = rows.len
    if !wrap {
        if forward { limit = rows.len - at } else { limit = at + 1usize }
    }
    var examined = 0usize
    while examined < limit {
        let row = usize(rows[at])
        if !table.is_null(t, column, row) && display_matches(d, column, row, text, mode, fold, scratch) { ret (at, true, ok) }
        examined += 1usize
        if forward {
            at += 1usize
            if at == rows.len { at = 0usize }
        } else {
            if at == 0usize { at = rows.len - 1usize } else { at -= 1usize }
        }
    }
    ret (0usize, false, ok)
}

// The byte offset of the first match of `needle` in `hay` at or after `from`, for painting a
// highlight; a begins-with match is only at offset 0. Walk with `from = start + needle.len`.
fn match_span(hay: str, needle: str, mode: Mode, fold: bool, from: usize) -> (usize, bool) {
    if needle.len > hay.len { ret (0usize, false) }
    var start = from
    var last = hay.len - needle.len
    if mode == Mode.Begins { last = 0usize }
    while start <= last {
        var same = true
        var k = 0usize
        while k < needle.len {
            var x = hay[start + k]
            var y = needle[k]
            if fold {
                x = view.fold_byte(x)
                y = view.fold_byte(y)
            }
            if x != y {
                same = false
                break
            }
            k += 1usize
        }
        if same { ret (start, true) }
        start += 1usize
    }
    ret (0usize, false)
}

fn text_equal(x: str, y: str) -> bool {
    if x.len != y.len { ret false }
    var at = 0usize
    while at < x.len {
        if x[at] != y[at] { ret false }
        at += 1usize
    }
    ret true
}

// One word of a find-panel query: `text` must appear (or, with `negate`, not appear) in the
// cells of `column` (the column named so, or every searched column when it is empty).
type Term = struct { text: str, negate: bool, column: str }

// A column the panel searches: its table column and the name `column:` refers to.
type PanelColumn = struct { column: usize, name: str }

const MAX_TERMS: usize = 16usize
const MAX_PANEL_COLUMNS: usize = 32usize
const NO_COLUMN: usize = 18446744073709551615usize

// Splits a find-panel query into terms: words separated by spaces, "quoted phrases" (an
// unterminated quote runs to the end), a leading `-` excludes, `name:` before a word or a
// phrase restricts it to that column. `TooSmall` when there are more terms than `out` holds.
fn parse_query(query: str, out: []Term) -> (usize, err) {
    var count = 0usize
    var i = 0usize
    while i < query.len {
        if query[i] == 32u8 {
            i += 1usize
            continue
        }
        var negate = false
        if query[i] == 45u8 && i + 1usize < query.len && query[i + 1usize] != 32u8 {
            negate = true
            i += 1usize
        }
        var column = ""
        if query[i] != 34u8 {
            var j = i
            while j < query.len && query[j] != 32u8 && query[j] != 58u8 && query[j] != 34u8 { j += 1usize }
            if j < query.len && query[j] == 58u8 && j > i {
                column = query[i..j]
                i = j + 1usize
            }
        }
        var first = i
        var last = i
        if i < query.len && query[i] == 34u8 {
            first = i + 1usize
            last = first
            while last < query.len && query[last] != 34u8 { last += 1usize }
            i = last
            if i < query.len { i += 1usize }
        } else {
            while last < query.len && query[last] != 32u8 { last += 1usize }
            i = last
        }
        if last > first {
            if count >= out.len { ret (count, TooSmall) }
            out[count] = Term { text: query[first..last], negate: negate, column: column }
            count += 1usize
        }
    }
    ret (count, ok)
}

type Panel = struct { terms: []Term, which: []usize, columns: []const PanelColumn, d: Display, fold: bool, texts: []str, ready: []bool }

fn names_equal_fold(x: str, y: str) -> bool {
    if x.len != y.len { ret false }
    var at = 0usize
    while at < x.len {
        if view.fold_byte(x[at]) != view.fold_byte(y[at]) { ret false }
        at += 1usize
    }
    ret true
}

fn panel_prepare(columns: []const PanelColumn, d: Display, query: str, fold: bool, scratch: *mem.Arena) -> (Panel, err) {
    var p: Panel = zero
    if columns.len > MAX_PANEL_COLUMNS { ret (p, TooSmall) }
    let (terms, terms_error) = mem.alloc[Term](scratch, MAX_TERMS)
    if terms_error != ok { ret (p, terms_error) }
    let (count, parse_error) = parse_query(query, terms)
    if parse_error != ok { ret (p, parse_error) }
    let (which, which_error) = mem.alloc[usize](scratch, MAX_TERMS)
    if which_error != ok { ret (p, which_error) }
    let (texts, texts_error) = mem.alloc[str](scratch, MAX_PANEL_COLUMNS)
    if texts_error != ok { ret (p, texts_error) }
    let (ready, ready_error) = mem.alloc[bool](scratch, MAX_PANEL_COLUMNS)
    if ready_error != ok { ret (p, ready_error) }
    var i = 0usize
    while i < count {
        which[i] = NO_COLUMN
        if terms[i].column.len != 0usize {
            var c = 0usize
            while c < columns.len {
                if names_equal_fold(columns[c].name, terms[i].column) { which[i] = c }
                c += 1usize
            }
            if which[i] == NO_COLUMN { ret (p, BadColumn) }
        }
        i += 1usize
    }
    p = Panel { terms: terms[0usize..count], which: which, columns: columns, d: d, fold: fold, texts: texts, ready: ready }
    ret (p, ok)
}

fn panel_text(p: *Panel, t: *const table.Table, c: usize, row: usize, scratch: *mem.Arena) -> (str, bool) {
    if table.is_null(t, p.columns[c].column, row) { ret ("", false) }
    if !p.ready[c] {
        p.texts[c] = p.d.f(p.d.ctx, p.columns[c].column, row, scratch)
        p.ready[c] = true
    }
    ret (p.texts[c], true)
}

fn panel_row(p: *Panel, t: *const table.Table, row: usize, scratch: *mem.Arena) -> bool {
    let marker = mem.mark(scratch)
    var c = 0usize
    while c < p.columns.len {
        p.ready[c] = false
        c += 1usize
    }
    var pass = true
    var i = 0usize
    while i < p.terms.len && pass {
        var present = false
        c = 0usize
        while c < p.columns.len && !present {
            if p.which[i] == NO_COLUMN || p.which[i] == c {
                let (cell, has) = panel_text(p, t, c, row, scratch)
                if has && view.contains_text(cell, p.terms[i].text, !p.fold, false, false) { present = true }
            }
            c += 1usize
        }
        if p.terms[i].negate == present { pass = false }
        i += 1usize
    }
    mem.reset(scratch, marker)
    ret pass
}

// The positions of `rows` that satisfy the find-panel `query` over `columns`, in order, into
// `out`; the answer is how many (`TooSmall` when `out` fills). An empty query matches every
// row; a `column:` name that is not in `columns` answers `BadColumn`.
fn panel_collect(v: *const view.View, rows: []const u32, columns: []const PanelColumn, d: Display, query: str, fold: bool, out: []u32, scratch: *mem.Arena) -> (usize, err) {
    let marker = mem.mark(scratch)
    let (panel, prepared) = panel_prepare(columns, d, query, fold, scratch)
    if prepared != ok {
        mem.reset(scratch, marker)
        ret (0usize, prepared)
    }
    var p = panel
    var written = 0usize
    var at = 0usize
    while at < rows.len {
        if panel_row(&p, v.t, usize(rows[at]), scratch) {
            if written >= out.len {
                mem.reset(scratch, marker)
                ret (written, TooSmall)
            }
            out[written] = rows[at]
            written += 1usize
        }
        at += 1usize
    }
    mem.reset(scratch, marker)
    ret (written, ok)
}

// The first position of `rows`, from `start` in a direction (wrapping when `wrap`), that
// satisfies the find-panel query.
fn find_panel(v: *const view.View, rows: []const u32, columns: []const PanelColumn, d: Display, query: str, fold: bool, start: usize, forward: bool, wrap: bool, scratch: *mem.Arena) -> (usize, bool, err) {
    if rows.len == 0usize { ret (0usize, false, ok) }
    let marker = mem.mark(scratch)
    let (panel, prepared) = panel_prepare(columns, d, query, fold, scratch)
    if prepared != ok {
        mem.reset(scratch, marker)
        ret (0usize, false, prepared)
    }
    var p = panel
    var at = start
    if at >= rows.len {
        if !wrap {
            mem.reset(scratch, marker)
            ret (0usize, false, ok)
        }
        if forward { at = 0usize } else { at = rows.len - 1usize }
    }
    var limit = rows.len
    if !wrap {
        if forward { limit = rows.len - at } else { limit = at + 1usize }
    }
    var examined = 0usize
    while examined < limit {
        if panel_row(&p, v.t, usize(rows[at]), scratch) {
            mem.reset(scratch, marker)
            ret (at, true, ok)
        }
        examined += 1usize
        if forward {
            at += 1usize
            if at == rows.len { at = 0usize }
        } else {
            if at == 0usize { at = rows.len - 1usize } else { at -= 1usize }
        }
    }
    mem.reset(scratch, marker)
    ret (0usize, false, ok)
}
