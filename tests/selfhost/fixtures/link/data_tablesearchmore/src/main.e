// `e.data.tablesearch`: search over the display text of any column kind (integers, booleans,
// dates, and a caller's own formatter), the byte span of a match for highlighting, and the
// find-panel query (terms, phrases, exclusions, `column:` restriction) against a brute-force
// reference that builds each cell's text itself. Every check has its own exit code.
use e.os
use e.mem
use e.str
use e.time
use e.data.table as table
use e.data.tableview as view
use e.data.tablesearch as srch

const N: usize = 20000usize
const DAY: i64 = 86400000000i64
const TODAY: i64 = 20802i64
const C_NAME: usize = 0usize
const C_KIND: usize = 1usize
const C_CMC: usize = 2usize
const C_WHEN: usize = 3usize
const C_FLAG: usize = 4usize

fn mix(x: u64) -> u64 {
    var v = x *% 6364136223846793005u64 +% 1442695040888963407u64
    v = v ^ (v >> 29u64)
    v = v *% 6364136223846793005u64
    ret v ^ (v >> 32u64)
}

fn word_a(i: usize) -> str {
    if i == 0usize { ret "Lightning" }
    if i == 1usize { ret "Serra" }
    if i == 2usize { ret "Black" }
    if i == 3usize { ret "Giant" }
    if i == 4usize { ret "Dark" }
    ret "Llanowar"
}

fn word_b(i: usize) -> str {
    if i == 0usize { ret "Bolt" }
    if i == 1usize { ret "Angel" }
    if i == 2usize { ret "Lotus" }
    if i == 3usize { ret "Growth" }
    if i == 4usize { ret "Ritual" }
    ret "Elves"
}

fn kind_of(i: usize) -> str {
    if i == 0usize { ret "Instant" }
    if i == 1usize { ret "Creature" }
    if i == 2usize { ret "Artifact" }
    ret "Sorcery"
}

fn cmc_of(r: usize) -> i32 { ret i32(mix(u64(r) + 1u64) % 17u64) }
fn when_of(r: usize) -> i64 { ret (TODAY - 700i64 + i64(mix(u64(r) + 2u64) % 1400u64)) * DAY }
fn flag_of(r: usize) -> bool { ret mix(u64(r) + 3u64) % 3u64 == 0u64 }
fn cmc_null(r: usize) -> bool { ret r % 19usize == 4usize }
fn when_null(r: usize) -> bool { ret r % 23usize == 6usize }

fn build(a: *mem.Arena) -> table.Table {
    var spec: [5]table.Spec = zero
    spec[0usize] = table.Spec { name: "name", kind: table.Kind.Str, heap_bytes: 1000000usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "kind", kind: table.Kind.Dict, heap_bytes: 256usize, dict_cap: 16usize }
    spec[2usize] = table.Spec { name: "cmc", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[3usize] = table.Spec { name: "when", kind: table.Kind.Date, heap_bytes: 0usize, dict_cap: 0usize }
    spec[4usize] = table.Spec { name: "flag", kind: table.Kind.Bool, heap_bytes: 0usize, dict_cap: 0usize }
    var (t, made) = table.create(a, spec[0usize..5usize], N)
    if made != ok { os.exit(1) }
    var r = 0usize
    while r < N {
        let (row, appended) = table.append_row(&t)
        if appended != ok || row != r { os.exit(2) }
        let (b, b_error) = str.builder(a, 40usize)
        if b_error != ok { os.exit(3) }
        var sb = b
        let _ = str.push(&sb, word_a(usize(mix(u64(r)) % 6u64)))
        let _ = str.push_byte(&sb, 32u8)
        let _ = str.push(&sb, word_b(usize(mix(u64(r) + 9u64) % 6u64)))
        if table.set_str(&t, C_NAME, r, str.done(&sb)) != ok { os.exit(4) }
        if table.set_str(&t, C_KIND, r, kind_of(usize(mix(u64(r) + 4u64) % 4u64))) != ok { os.exit(5) }
        if !cmc_null(r) { table.set_i32(&t, C_CMC, r, cmc_of(r)) }
        if !when_null(r) { table.set_i64(&t, C_WHEN, r, when_of(r)) }
        table.set_bool(&t, C_FLAG, r, flag_of(r))
        r += 1usize
    }
    ret t
}

fn pad2(sb: *str.Builder, n: i64) {
    if n < 10i64 { let _ = str.push_byte(sb, 48u8) }
    let _ = str.push_i64(sb, n)
}

// the reference text of a non-null cell, built here and not by the library
fn ref_cell(t: *const table.Table, column: usize, row: usize, a: *mem.Arena) -> str {
    if column == C_NAME || column == C_KIND { ret table.get_str(t, column, row) }
    let (b, b_error) = str.builder(a, 40usize)
    if b_error != ok { os.exit(6) }
    var sb = b
    if column == C_CMC { let _ = str.push_i64(&sb, i64(table.get_i32(t, column, row))) }
    if column == C_FLAG {
        if table.get_bool(t, column, row) { let _ = str.push(&sb, "true") } else { let _ = str.push(&sb, "false") }
    }
    if column == C_WHEN {
        let day = table.get_i64(t, column, row) / DAY
        let (y, m, d) = time.civil_from_days(day)
        let _ = str.push_i64(&sb, y)
        let _ = str.push_byte(&sb, 45u8)
        pad2(&sb, m)
        let _ = str.push_byte(&sb, 45u8)
        pad2(&sb, d)
    }
    ret str.done(&sb)
}

fn up(b: u8) -> u8 {
    if b >= 97u8 && b <= 122u8 { ret b - 32u8 }
    ret b
}

fn ref_has(hay: str, needle: str, begins: bool, fold: bool) -> bool {
    if needle.len > hay.len { ret false }
    var start = 0usize
    while start + needle.len <= hay.len {
        var same = true
        var k = 0usize
        while k < needle.len {
            var x = hay[start + k]
            var y = needle[k]
            if fold {
                x = up(x)
                y = up(y)
            }
            if x != y {
                same = false
                break
            }
            k += 1usize
        }
        if same { ret true }
        if begins { ret false }
        start += 1usize
    }
    ret false
}

// first position of `rows` from `start` going forward with wrap whose cell text matches
fn ref_find(t: *const table.Table, rows: []const u32, column: usize, text: str, begins: bool, start: usize, forward: bool, a: *mem.Arena) -> (usize, bool) {
    var at = start
    var seen = 0usize
    while seen < rows.len {
        let row = usize(rows[at])
        if !table.is_null(t, column, row) {
            let marker = mem.mark(a)
            let cell = ref_cell(t, column, row, a)
            let hit = ref_has(cell, text, begins, true)
            mem.reset(a, marker)
            if hit { ret (at, true) }
        }
        seen += 1usize
        if forward {
            at += 1usize
            if at == rows.len { at = 0usize }
        } else {
            if at == 0usize { at = rows.len - 1usize } else { at -= 1usize }
        }
    }
    ret (0usize, false)
}

fn check_display(t: *const table.Table, v: *const view.View, disp: srch.Display, rows: []const u32, a: *mem.Arena, column: usize, text: str, begins: bool, code: i32) {
    var mode = srch.Mode.Within
    if begins { mode = srch.Mode.Begins }
    var starts: [4]usize = zero
    starts[1usize] = 1usize
    starts[2usize] = N / 2usize
    starts[3usize] = N - 1usize
    var s = 0usize
    while s < 4usize {
        var dir = 0i32
        while dir < 2i32 {
            let forward = dir == 0i32
            let (pos, found, search_error) = srch.find_display(v, rows, column, text, mode, true, starts[s], forward, true, disp, a)
            if search_error != ok { os.exit(code) }
            let (want, want_found) = ref_find(t, rows, column, text, begins, starts[s], forward, a)
            if found != want_found || (found && pos != want) { os.exit(code + 1) }
            dir += 1i32
        }
        s += 1usize
    }
    // no wrap: a start past the last hit finds nothing
    let (p2, f2, e2) = srch.find_display(v, rows, column, text, mode, true, rows.len, true, false, disp, a)
    if e2 != ok || f2 || p2 != 0usize { os.exit(code + 2) }
}

fn plain_hash(ctx: *void, column: usize, row: usize, scratch: *mem.Arena) -> str {
    let t = mem.cast[*table.Table](ctx)
    let (b, b_error) = str.builder(scratch, 24usize)
    if b_error != ok { ret "" }
    var sb = b
    let _ = str.push_byte(&sb, 35u8)
    let _ = str.push_i64(&sb, i64(table.get_i32(t, column, row)))
    ret str.done(&sb)
}

fn check_spans() {
    let (s0, f0) = srch.match_span("Lightning Bolt", "bolt", srch.Mode.Within, true, 0usize)
    if !f0 || s0 != 10usize { os.exit(60) }
    let (s1, f1) = srch.match_span("Lightning Bolt", "lig", srch.Mode.Begins, true, 0usize)
    if !f1 || s1 != 0usize { os.exit(61) }
    let (s2, f2) = srch.match_span("Lightning Bolt", "bolt", srch.Mode.Begins, true, 0usize)
    if f2 { os.exit(62) }
    let (s3, f3) = srch.match_span("Lightning Bolt", "bolt", srch.Mode.Within, false, 0usize)
    if f3 { os.exit(63) }
    let (s4, f4) = srch.match_span("aaa", "a", srch.Mode.Within, true, 1usize)
    if !f4 || s4 != 1usize { os.exit(64) }
    // non-overlapping spans walked the way a painter does
    var spans = 0usize
    var from = 0usize
    while true {
        let (st, hit) = srch.match_span("abababab", "ab", srch.Mode.Within, true, from)
        if !hit { break }
        if st != spans * 2usize { os.exit(65) }
        spans += 1usize
        from = st + 2usize
    }
    if spans != 4usize { os.exit(66) }
    // a begins-with span past the start is never a match
    let (s5, f5) = srch.match_span("abab", "ab", srch.Mode.Begins, true, 1usize)
    if f5 { os.exit(67) }
}

type Spec = struct { text: str, negate: bool, column: str }

fn term_is(t: srch.Term, want: Spec) -> bool {
    ret t.negate == want.negate && srch.text_equal(t.text, want.text) && srch.text_equal(t.column, want.column)
}

fn check_parse() {
    var terms: [8]srch.Term = zero
    let (n, e) = srch.parse_query("bolt \"serra angel\" -instant kind:creature -kind:\"dark ritual\"  ", terms[0usize..8usize])
    if e != ok || n != 5usize { os.exit(70) }
    if !term_is(terms[0usize], Spec { text: "bolt", negate: false, column: "" }) { os.exit(71) }
    if !term_is(terms[1usize], Spec { text: "serra angel", negate: false, column: "" }) { os.exit(72) }
    if !term_is(terms[2usize], Spec { text: "instant", negate: true, column: "" }) { os.exit(73) }
    if !term_is(terms[3usize], Spec { text: "creature", negate: false, column: "kind" }) { os.exit(74) }
    if !term_is(terms[4usize], Spec { text: "dark ritual", negate: true, column: "kind" }) { os.exit(75) }
    let (n2, e2) = srch.parse_query("   ", terms[0usize..8usize])
    if e2 != ok || n2 != 0usize { os.exit(76) }
    let (n3, e3) = srch.parse_query("a b c", terms[0usize..2usize])
    if e3 == ok { os.exit(77) }
    // an unterminated quote runs to the end of the query
    let (n4, e4) = srch.parse_query("x \"open end", terms[0usize..8usize])
    if e4 != ok || n4 != 2usize || !term_is(terms[1usize], Spec { text: "open end", negate: false, column: "" }) { os.exit(78) }
}

// the reference for one query: every positive term in some eligible cell, no negated term in any
fn ref_panel(t: *const table.Table, cols: []const srch.PanelColumn, terms: []const Spec, row: usize, a: *mem.Arena) -> bool {
    var i = 0usize
    while i < terms.len {
        var present = false
        var c = 0usize
        while c < cols.len {
            let eligible = terms[i].column.len == 0usize || (cols[c].name.len == terms[i].column.len && ref_has(cols[c].name, terms[i].column, true, true))
            if eligible && !table.is_null(t, cols[c].column, row) {
                let marker = mem.mark(a)
                let cell = ref_cell(t, cols[c].column, row, a)
                if ref_has(cell, terms[i].text, false, true) { present = true }
                mem.reset(a, marker)
            }
            c += 1usize
        }
        if terms[i].negate { if present { ret false } } else if !present { ret false }
        i += 1usize
    }
    ret true
}

fn check_panel(t: *const table.Table, v: *const view.View, disp: srch.Display, rows: []const u32, a: *mem.Arena, query: str, terms: []const Spec, code: i32) -> usize {
    var cols: [5]srch.PanelColumn = zero
    cols[0usize] = srch.PanelColumn { column: C_NAME, name: "name" }
    cols[1usize] = srch.PanelColumn { column: C_KIND, name: "kind" }
    cols[2usize] = srch.PanelColumn { column: C_CMC, name: "cmc" }
    cols[3usize] = srch.PanelColumn { column: C_WHEN, name: "when" }
    cols[4usize] = srch.PanelColumn { column: C_FLAG, name: "flag" }
    let (out, out_error) = mem.alloc[u32](a, N)
    if out_error != ok { os.exit(code) }
    let (count, collect_error) = srch.panel_collect(v, rows, cols[0usize..5usize], disp, query, true, out, a)
    if collect_error != ok { os.exit(code + 1) }
    var want = 0usize
    var at = 0usize
    while at < rows.len {
        if ref_panel(t, cols[0usize..5usize], terms, usize(rows[at]), a) {
            if want >= count || out[want] != rows[at] { os.exit(code + 2) }
            want += 1usize
        }
        at += 1usize
    }
    if want != count { os.exit(code + 3) }
    // find_panel agrees with the collected list from every start
    let (pos, found, find_error) = srch.find_panel(v, rows, cols[0usize..5usize], disp, query, true, 0usize, true, true, a)
    if find_error != ok { os.exit(code + 4) }
    if count == 0usize {
        if found { os.exit(code + 5) }
    } else {
        if !found || rows[pos] != out[0usize] { os.exit(code + 5) }
    }
    ret count
}

fn main(a: *mem.Arena, args: []str) -> err {
    var t = build(a)
    let (vv, ve) = view.create(a, &t)
    if ve != ok { os.exit(7) }
    var v = vv
    // a sorted order, so positions differ from row numbers
    var keys: [1]view.Key = zero
    keys[0usize] = view.column_key(C_NAME, false, true)
    if view.apply_sort(&v, keys[0usize..1usize], a) != ok { os.exit(8) }
    let rows = view.rows(&v)
    let disp = srch.Display { f: srch.plain_display, ctx: mem.cast[*void](&t) }

    check_display(&t, &v, disp, rows, a, C_CMC, "12", false, 10)
    check_display(&t, &v, disp, rows, a, C_CMC, "1", true, 14)
    check_display(&t, &v, disp, rows, a, C_CMC, "16", true, 18)
    check_display(&t, &v, disp, rows, a, C_FLAG, "tru", true, 22)
    check_display(&t, &v, disp, rows, a, C_FLAG, "ALS", false, 26)
    check_display(&t, &v, disp, rows, a, C_WHEN, "2026-1", true, 30)
    check_display(&t, &v, disp, rows, a, C_WHEN, "-12-1", false, 34)
    check_display(&t, &v, disp, rows, a, C_WHEN, "2027-02-31", false, 38)
    check_display(&t, &v, disp, rows, a, C_NAME, "bolt", false, 42)
    check_display(&t, &v, disp, rows, a, C_KIND, "creat", true, 46)

    // a caller's formatter decides the text searched
    let custom = srch.Display { f: plain_hash, ctx: mem.cast[*void](&t) }
    let (cp, cf, ce) = srch.find_display(&v, rows, C_CMC, "#13", srch.Mode.Begins, true, 0usize, true, true, custom, a)
    if ce != ok || !cf { os.exit(50) }
    if table.get_i32(&t, C_CMC, usize(rows[cp])) != 13i32 { os.exit(51) }
    let (xp, xf, xe) = srch.find_display(&v, rows, C_CMC, "13", srch.Mode.Begins, true, 0usize, true, true, custom, a)
    if xe != ok || xf { os.exit(52) }

    check_spans()
    check_parse()

    var q: [4]Spec = zero
    q[0usize] = Spec { text: "bolt", negate: false, column: "" }
    let c1 = check_panel(&t, &v, disp, rows, a, "bolt", q[0usize..1usize], 80)
    if c1 == 0usize || c1 == N { os.exit(90) }
    q[1usize] = Spec { text: "instant", negate: true, column: "" }
    let c2 = check_panel(&t, &v, disp, rows, a, "bolt -instant", q[0usize..2usize], 100)
    if c2 >= c1 { os.exit(91) }
    q[0usize] = Spec { text: "serra angel", negate: false, column: "" }
    let c3 = check_panel(&t, &v, disp, rows, a, "\"serra angel\"", q[0usize..1usize], 110)
    if c3 == 0usize { os.exit(92) }
    q[0usize] = Spec { text: "creature", negate: false, column: "kind" }
    q[1usize] = Spec { text: "12", negate: false, column: "cmc" }
    let c4 = check_panel(&t, &v, disp, rows, a, "kind:creature cmc:12", q[0usize..2usize], 120)
    if c4 == 0usize { os.exit(93) }
    q[0usize] = Spec { text: "creature", negate: false, column: "name" }
    let c5 = check_panel(&t, &v, disp, rows, a, "name:creature", q[0usize..1usize], 130)
    if c5 != 0usize { os.exit(94) }
    q[0usize] = Spec { text: "true", negate: false, column: "" }
    q[1usize] = Spec { text: "2026", negate: false, column: "" }
    q[2usize] = Spec { text: "dark", negate: true, column: "name" }
    let c6 = check_panel(&t, &v, disp, rows, a, "true 2026 -name:dark", q[0usize..3usize], 140)
    if c6 == 0usize { os.exit(95) }
    // an unknown column name is refused
    var cols: [1]srch.PanelColumn = zero
    cols[0usize] = srch.PanelColumn { column: C_NAME, name: "name" }
    let (out, out_error) = mem.alloc[u32](a, N)
    if out_error != ok { os.exit(96) }
    let (bn, be) = srch.panel_collect(&v, rows, cols[0usize..1usize], disp, "nosuch:x", true, out, a)
    if be == ok { os.exit(97) }
    os.exit(0)
    ret ok
}
