// count_deck_stats reads a deck table into the numbers the Statistics chart and Editions tabs draw:
// colours (one letter, several, none), rarity, creature or spell, the curve by mana value, power and
// toughness summed by mana value, the editions and the total, all weighted by Qty.
use e.data.table as table
use e.mem
use e.os
use e.str
use e.ui.datagrid as dg
use mtg.screens as mtg

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn add(t: *table.Table, row: usize, qty: i32, color: str, rarity: str, kind: str, cmc: i32, power: str, tough: str, edition: str, code: str, block: i32, make: [6]i32) {
    let (got, append_error) = table.append_row(t)
    check(append_error == ok && got == row, 3)
    table.set_i32(t, 0usize, row, qty)
    check(table.set_str(t, 1usize, row, color) == ok, 4)
    check(table.set_str(t, 2usize, row, rarity) == ok, 4)
    check(table.set_str(t, 3usize, row, kind) == ok, 4)
    table.set_i32(t, 4usize, row, cmc)
    check(table.set_str(t, 5usize, row, power) == ok, 4)
    check(table.set_str(t, 6usize, row, tough) == ok, 4)
    check(table.set_str(t, 7usize, row, edition) == ok, 4)
    check(table.set_str(t, 8usize, row, code) == ok, 4)
    table.set_i32(t, 9usize, row, block)
    var k = 0usize
    while k < 6usize {
        table.set_i32(t, 10usize + k, row, make[k])
        k += 1usize
    }
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [16]table.Spec = zero
    spec[0usize] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "Color", kind: table.Kind.Str, heap_bytes: 256usize, dict_cap: 0usize }
    spec[2usize] = table.Spec { name: "Rarity", kind: table.Kind.Str, heap_bytes: 256usize, dict_cap: 0usize }
    spec[3usize] = table.Spec { name: "Type", kind: table.Kind.Str, heap_bytes: 512usize, dict_cap: 0usize }
    spec[4usize] = table.Spec { name: "Cmc", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[5usize] = table.Spec { name: "Power", kind: table.Kind.Str, heap_bytes: 128usize, dict_cap: 0usize }
    spec[6usize] = table.Spec { name: "Toughness", kind: table.Kind.Str, heap_bytes: 128usize, dict_cap: 0usize }
    spec[7usize] = table.Spec { name: "Edition", kind: table.Kind.Str, heap_bytes: 512usize, dict_cap: 0usize }
    spec[8usize] = table.Spec { name: "Code", kind: table.Kind.Str, heap_bytes: 128usize, dict_cap: 0usize }
    spec[9usize] = table.Spec { name: "Block", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[10usize] = table.Spec { name: "White", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[11usize] = table.Spec { name: "Blue", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[12usize] = table.Spec { name: "Black", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[13usize] = table.Spec { name: "Red", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[14usize] = table.Spec { name: "Green", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[15usize] = table.Spec { name: "Colorless", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 8usize)
    check(made_error == ok, 1)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 2)
    tables[0usize] = made
    let t = &tables[0usize]
    table.begin_load(t)
    add(t, 0usize, 2i32, "G", "Common", "Creature - Elf", 2i32, "2", "2", "Alpha", "ALP", 2i32, [6]i32{ 0i32, 0i32, 0i32, 0i32, 1i32, 0i32 })
    add(t, 1usize, 1i32, "RG", "Rare", "Instant", 3i32, "", "", "Beta", "BET", 1i32, [6]i32{ 0i32, 0i32, 0i32, 1i32, 1i32, 0i32 })
    add(t, 2usize, 3i32, "", "Common", "Land", 0i32, "", "", "Alpha", "ALP", 2i32, [6]i32{ 0i32, 0i32, 0i32, 0i32, 0i32, 2i32 })
    add(t, 3usize, 1i32, "R", "Mythic", "Creature - Dragon", 4i32, "*", "5", "Beta", "BET", 1i32, [6]i32{ 0i32, 0i32, 0i32, 0i32, 0i32, 0i32 })
    add(t, 4usize, 0i32, "W", "Rare", "Sorcery", 1i32, "", "", "Gamma", "GAM", 10i32, [6]i32{ 1i32, 0i32, 0i32, 0i32, 0i32, 0i32 })
    table.end_load(t)
    let s = mtg.count_deck_stats(t, mtg.StatColumns { qty: 1usize, color: 2usize, rarity: 3usize, kind: 4usize, cmc: 5usize, power: 6usize, toughness: 7usize, edition: 8usize, code: 9usize, block: 10usize, produce: 11usize })

    check(s.total == 7u32, 10)
    check(s.pies[0usize].n == 4usize, 11)
    check(str.eq(s.pies[0usize].names[0usize], "Green") && s.pies[0usize].counts[0usize] == 2.0, 12)
    check(str.eq(s.pies[0usize].names[1usize], "Multicolor") && s.pies[0usize].counts[1usize] == 1.0, 13)
    check(str.eq(s.pies[0usize].names[2usize], "Colorless") && s.pies[0usize].counts[2usize] == 3.0, 14)
    check(str.eq(s.pies[0usize].names[3usize], "Red") && s.pies[0usize].counts[3usize] == 1.0, 15)
    check(s.pies[1usize].n == 3usize && s.pies[1usize].counts[0usize] == 5.0 && str.eq(s.pies[1usize].names[2usize], "Mythic"), 16)
    check(s.pies[2usize].n == 2usize && str.eq(s.pies[2usize].names[0usize], "Creature") && s.pies[2usize].counts[0usize] == 3.0 && s.pies[2usize].counts[1usize] == 4.0, 17)
    check(s.curve[0usize] == 3.0 && s.curve[2usize] == 2.0 && s.curve[3usize] == 1.0 && s.curve[4usize] == 1.0 && s.curve[1usize] == 0.0, 18)
    check(s.power[2usize] == 4.0 && s.power[4usize] == 0.0, 19)
    check(s.toughness[2usize] == 4.0 && s.toughness[4usize] == 5.0, 20)
    check(s.editions == 2usize && str.eq(s.edition_names[0usize], "Alpha") && s.edition_counts[0usize] == 5u32 && str.eq(s.edition_codes[1usize], "BET") && s.edition_counts[1usize] == 2u32, 21)

    // v3 inks an edition by its block: Core Sets black, Expansions red, Commander blue, Draft Innovation pink, a block it does not name black
    check(s.edition_inks[0usize] == 0x000000u32 && s.edition_inks[1usize] == 0xFF0000u32, 23)
    check(mtg.edition_ink(10i64) == 0x0000FFu32 && mtg.edition_ink(4i64) == 0xFF1493u32 && mtg.edition_ink(100i64) == 0xFF4500u32 && mtg.edition_ink(99i64) == 0x000000u32, 24)

    // mana produced by turn (v3 stacks Red, White, Blue, Black, Green, Colorless): row 0 is 2 x G at turn 2, row 1 one R and one G at
    // turn 3, row 2 is 3 x colourless at turn 0 (a row with Qty 0 adds nothing)
    check(s.product[4usize * 11usize + 2usize] == 2.0 && s.product[3usize] == 1.0 && s.product[4usize * 11usize + 3usize] == 1.0, 25)
    check(s.product[5usize * 11usize] == 6.0 && s.product[1usize * 11usize + 1usize] == 0.0, 26)

    // no Qty column: a row is a card
    let one = mtg.count_deck_stats(t, mtg.StatColumns { qty: 0usize, color: 2usize, rarity: 0usize, kind: 0usize, cmc: 5usize, power: 0usize, toughness: 0usize, edition: 0usize, code: 0usize, block: 0usize, produce: 0usize })
    check(one.total == 5u32 && one.curve[1usize] == 1.0 && one.editions == 0usize, 22)
    os.exit(0)
    ret ok
}
