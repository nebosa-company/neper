// `e.ui.gridrules` expression rules: a rule whose condition is a formula over the row's own
// columns ([Name] in brackets, numbers, 'text', + - * /, comparisons, contains / begins / ends,
// is null, and / or / not, parentheses). Each formula is checked on ten rows against a predicate
// the fixture writes out by hand; then precedence, null cells, a type mismatch, the refusals
// (unknown column, unfinished formula, stray text), a whole-row rule, Stop If True, and a cell
// edit seen at once. Every check has its own exit code.
use e.os
use e.mem
use e.data.table as table
use e.gfx.paint
use e.ui.style
use e.ui.gridrules as gr

const C_NAME: usize = 0usize
const C_CMC: usize = 1usize
const C_QTY: usize = 2usize
const C_NEED: usize = 3usize
const C_FOIL: usize = 4usize
const C_RARITY: usize = 5usize
const ROWS: usize = 10usize

fn name_of(row: usize) -> str {
    if row == 0usize { ret "Bolt" }
    if row == 1usize { ret "Counterspell" }
    if row == 2usize { ret "Giant Growth" }
    if row == 3usize { ret "Lightning Helix" }
    if row == 4usize { ret "Ancestral Recall" }
    if row == 5usize { ret "Black Lotus" }
    if row == 6usize { ret "Lotus Petal" }
    if row == 7usize { ret "Time Walk" }
    if row == 8usize { ret "Mox Pearl" }
    ret "Sol Ring"
}

fn qty_of(row: usize) -> i32 { ret i32((row * 3usize) % 7usize) }

fn foil_of(row: usize) -> bool { ret row % 3usize == 0usize }

fn rare_of(row: usize) -> bool { ret row % 2usize == 1usize }

fn build(a: *mem.Arena) -> table.Table {
    var spec: [6]table.Spec = zero
    spec[C_NAME] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    spec[C_CMC] = table.Spec { name: "cmc", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[C_QTY] = table.Spec { name: "qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[C_NEED] = table.Spec { name: "need", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[C_FOIL] = table.Spec { name: "foil", kind: table.Kind.Bool, heap_bytes: 0usize, dict_cap: 0usize }
    spec[C_RARITY] = table.Spec { name: "rarity", kind: table.Kind.Dict, heap_bytes: 512usize, dict_cap: 8usize }
    let (made, made_error) = table.create(a, spec[0..], 16usize)
    if made_error != ok { os.exit(1) }
    var t = made
    table.begin_load(&t)
    var row = 0usize
    while row < ROWS {
        let (got, append_error) = table.append_row(&t)
        if append_error != ok || got != row { os.exit(2) }
        if table.set_str(&t, C_NAME, row, name_of(row)) != ok { os.exit(3) }
        table.set_i32(&t, C_CMC, row, i32(row))
        table.set_i32(&t, C_QTY, row, qty_of(row))
        table.set_i32(&t, C_NEED, row, 4i32)
        table.set_bool(&t, C_FOIL, row, foil_of(row))
        var rarity = "Common"
        if rare_of(row) { rarity = "Rare" }
        if table.set_str(&t, C_RARITY, row, rarity) != ok { os.exit(4) }
        row += 1usize
    }
    table.set_null(&t, C_QTY, 7usize)
    table.end_load(&t)
    ret t
}

fn has(s: str, needle: str) -> bool {
    var at = 0usize
    while at + needle.len <= s.len {
        var i = 0usize
        while i < needle.len && s[at + i] == needle[i] { i += 1usize }
        if i == needle.len { ret true }
        at += 1usize
    }
    ret false
}

// the hand-written predicate of formula number `which`
fn expect(which: usize, row: usize) -> bool {
    let cmc = row
    let null_qty = row == 7usize
    let qty = usize(qty_of(row))
    if which == 0usize { ret cmc > 3usize && !null_qty && qty >= 4usize }
    if which == 1usize { ret rare_of(row) || foil_of(row) }
    if which == 2usize { ret !(cmc < 5usize) }
    if which == 3usize { ret null_qty }
    if which == 4usize { ret has(name_of(row), "o") }
    if which == 5usize { ret cmc == 1usize || (cmc == 2usize && !null_qty && qty > 100usize) }
    if which == 6usize { ret cmc * 2usize > 8usize }
    if which == 7usize { ret !null_qty && f64(qty) / 2.0 + 1.0 >= 3.0 }
    if which == 8usize { ret name_of(row)[0usize] == 66u8 }
    if which == 9usize { ret !null_qty && qty != 0usize && qty - 1usize < 3usize }
    ret false
}

fn formula(which: usize) -> str {
    if which == 0usize { ret "[cmc] > 3 and [qty] >= [need]" }
    if which == 1usize { ret "[rarity] = 'Rare' or [foil] = true" }
    if which == 2usize { ret "not ([cmc] < 5)" }
    if which == 3usize { ret "[qty] is null" }
    if which == 4usize { ret "[Name] contains 'O'" }
    if which == 5usize { ret "[cmc] = 1 or [cmc] = 2 and [qty] > 100" }
    if which == 6usize { ret "[cmc] * 2 > [need] + 4" }
    if which == 7usize { ret "[qty] / 2 + 1 >= 3" }
    if which == 8usize { ret "[name] begins 'B'" }
    ret "[qty] <> 0 and [qty] - 1 < 3"
}

fn fill_rule(column: usize, text: str) -> gr.Rule {
    var r = gr.expression(column, text)
    r.has_fill = true
    r.fill = paint.rgba(1.0, 0.0, 0.0, 1.0)
    ret r
}

fn main(a: *mem.Arena, args: []str) -> err {
    var t = build(a)
    var scratch_room: [65536]u8 = zero
    var scratch = mem.arena_from(scratch_room[0..])

    // every formula, one rule on the name column, against its predicate
    var which = 0usize
    while which < 10usize {
        let (rs, rs_error) = gr.create(a, &t, 4usize)
        if rs_error != ok { os.exit(10) }
        var rules = rs
        let (_, add_error) = gr.add(a, &rules, fill_rule(C_NAME, formula(which)))
        if add_error != ok { os.exit(20 + i32(which)) }
        if gr.refresh(&rules, &scratch) != ok { os.exit(11) }
        var row = 0usize
        while row < ROWS {
            if gr.format(&rules, row, C_NAME).has_fill != expect(which, row) { os.exit(40 + i32(which)) }
            row += 1usize
        }
        which += 1usize
    }

    // refusals: an unknown column, an unfinished formula, text after the formula, a bad bracket
    let (rs2, rs2_error) = gr.create(a, &t, 4usize)
    if rs2_error != ok { os.exit(60) }
    var bad = rs2
    let (_, e1) = gr.add(a, &bad, fill_rule(C_NAME, "[nope] > 1"))
    if e1 == ok { os.exit(61) }
    let (_, e2) = gr.add(a, &bad, fill_rule(C_NAME, "[cmc] >"))
    if e2 == ok { os.exit(62) }
    let (_, e3) = gr.add(a, &bad, fill_rule(C_NAME, "[cmc] > 1 )"))
    if e3 == ok { os.exit(63) }
    let (_, e4) = gr.add(a, &bad, fill_rule(C_NAME, "[cmc > 1"))
    if e4 == ok { os.exit(64) }
    let (_, e5) = gr.add(a, &bad, fill_rule(C_NAME, ""))
    if e5 == ok { os.exit(65) }
    if gr.count(&bad) != 0usize { os.exit(66) }

    // a text compared with a number holds for no row; a null cell never satisfies a comparison
    let (rs3, rs3_error) = gr.create(a, &t, 4usize)
    if rs3_error != ok { os.exit(70) }
    var mixed = rs3
    let (_, m1) = gr.add(a, &mixed, fill_rule(C_NAME, "[name] > 3"))
    if m1 != ok { os.exit(71) }
    let (_, m2) = gr.add(a, &mixed, fill_rule(C_CMC, "[qty] = 0 or [qty] <> 0"))
    if m2 != ok { os.exit(72) }
    let (_, m3) = gr.add(a, &mixed, fill_rule(C_FOIL, "[qty] = [qty]"))
    if m3 != ok { os.exit(75) }
    let (_, m4) = gr.add(a, &mixed, fill_rule(C_NEED, "[cmc] / 0 >= 0"))
    if m4 != ok { os.exit(77) }
    var row = 0usize
    while row < ROWS {
        if gr.format(&mixed, row, C_NAME).has_fill { os.exit(73) }
        if gr.format(&mixed, row, C_CMC).has_fill == (row == 7usize) { os.exit(74) }
        if gr.format(&mixed, row, C_FOIL).has_fill == (row == 7usize) { os.exit(76) }
        if gr.format(&mixed, row, C_NEED).has_fill { os.exit(78) }
        row += 1usize
    }

    // a whole-row rule formats every cell of its rows; Stop If True keeps the later rule off
    let (rs4, rs4_error) = gr.create(a, &t, 4usize)
    if rs4_error != ok { os.exit(80) }
    var wide = rs4
    var first = fill_rule(C_NAME, "[cmc] = 5")
    first.whole_row = true
    first.stop = true
    var second = fill_rule(C_QTY, "[cmc] >= 5")
    second.fill = paint.rgba(0.0, 1.0, 0.0, 1.0)
    let (_, w1) = gr.add(a, &wide, first)
    let (_, w2) = gr.add(a, &wide, second)
    if w1 != ok || w2 != ok { os.exit(81) }
    if !gr.format(&wide, 5usize, C_FOIL).has_fill { os.exit(82) }
    if gr.format(&wide, 4usize, C_FOIL).has_fill { os.exit(83) }
    if gr.format(&wide, 5usize, C_QTY).fill.green > 0.5f32 { os.exit(84) }
    if gr.format(&wide, 6usize, C_QTY).fill.green < 0.5f32 { os.exit(85) }

    // an edit shows at once, without a refresh
    let (rs5, rs5_error) = gr.create(a, &t, 4usize)
    if rs5_error != ok { os.exit(90) }
    var live = rs5
    let (_, l1) = gr.add(a, &live, fill_rule(C_NAME, "[qty] >= 100"))
    if l1 != ok { os.exit(91) }
    if gr.format(&live, 2usize, C_NAME).has_fill { os.exit(92) }
    table.set_i32(&t, C_QTY, 2usize, 500i32)
    if !gr.format(&live, 2usize, C_NAME).has_fill { os.exit(93) }
    os.exit(0)
    ret ok
}
