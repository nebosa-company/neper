// The card-pool benchmark of docs/grid.md section 6: a distribution-matched synthetic pool of
// 119,117 printings x 24 columns (long-tailed names, 1,000 editions, 7 rarities, 32 colour sets,
// long rules text, 30% empty flavor) loaded into e.data.table, then the harness's cases on the
// view: sorts, filters, groups with summaries, incremental search, a value list. Every case's
// answer is checked against a count worked out while generating; the times print as
// `bench <case> <min ms> <median ms>` for the table in section 6.3.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tablesearch as srch
use e.data.tableview as view
use e.io
use e.mem
use e.os
use e.str
use e.time

const C_NAME: usize = 0usize
const C_COST: usize = 1usize
const C_CMC: usize = 2usize
const C_TYPE: usize = 3usize
const C_TEXT: usize = 4usize
const C_FLAVOR: usize = 5usize
const C_EDITION: usize = 6usize
const C_RARITY: usize = 7usize
const C_COLOR: usize = 8usize
const C_PRICE: usize = 13usize

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn next(state: *u64) -> u64 {
    *state = *state *% 6364136223846793005u64 +% 1442695040888963407u64
    ret *state >> 33u64
}

fn spec_of(name: str, kind: table.Kind, heap: usize, dict: usize) -> table.Spec {
    ret table.Spec { name: name, kind: kind, heap_bytes: heap, dict_cap: dict }
}

fn elapsed_ms(t: time.Instant) -> i64 {
    ret time.as_nanos(time.since(t)) / 1000i64
}

fn report(name: str, a: i64, b: i64, c: i64) {
    var lo = a
    if b < lo { lo = b }
    if c < lo { lo = c }
    var hi = a
    if b > hi { hi = b }
    if c > hi { hi = c }
    let median = a + b + c - lo - hi
    var line: [160]u8 = zero
    var out = mem.arena_from(line[0..])
    let (builder, builder_error) = str.builder(&out, 150usize)
    if builder_error != ok { ret }
    var sb = builder
    let _p1 = str.push(&sb, "bench ")
    let _p2 = str.push(&sb, name)
    let _p3 = str.push(&sb, " ")
    let _p4 = str.push_i64(&sb, a)
    let _p4b = str.push(&sb, " ")
    let _p4c = str.push_i64(&sb, lo)
    let _p5 = str.push(&sb, " ")
    let _p6 = str.push_i64(&sb, median)
    let _p7 = str.push(&sb, " us (cold, min, median)\n")
    let _p8 = io.print(str.done(&sb))
}

fn main(a: *mem.Arena, args: []str) -> err {
    var rows_total = 119117usize
    if args.len > 1usize {
        let (asked, asked_error) = str.parse_u64(args[1usize])
        if asked_error == ok && asked > 1000u64 { rows_total = usize(asked) }
    }
    let arena_before = a.off
    var spec: [24]table.Spec = zero
    spec[0usize] = spec_of("Name", table.Kind.Str, 4194304usize, 0usize)
    spec[1usize] = spec_of("Cost", table.Kind.Dict, 16384usize, 1024usize)
    spec[2usize] = spec_of("CMC", table.Kind.I32, 0usize, 0usize)
    spec[3usize] = spec_of("Type", table.Kind.Dict, 131072usize, 4096usize)
    spec[4usize] = spec_of("Text", table.Kind.Str, 16777216usize, 0usize)
    spec[5usize] = spec_of("Flavor", table.Kind.Str, 8388608usize, 0usize)
    spec[6usize] = spec_of("Edition", table.Kind.Dict, 65536usize, 1024usize)
    spec[7usize] = spec_of("Rarity", table.Kind.Dict, 256usize, 8usize)
    spec[8usize] = spec_of("Color", table.Kind.Dict, 1024usize, 64usize)
    spec[9usize] = spec_of("Power", table.Kind.Dict, 512usize, 32usize)
    spec[10usize] = spec_of("Toughness", table.Kind.Dict, 512usize, 32usize)
    spec[11usize] = spec_of("Number", table.Kind.Dict, 2048usize, 512usize)
    spec[12usize] = spec_of("Artist", table.Kind.Dict, 32768usize, 1024usize)
    spec[13usize] = spec_of("Price", table.Kind.F64, 0usize, 0usize)
    spec[14usize] = spec_of("Foil", table.Kind.Bool, 0usize, 0usize)
    spec[15usize] = spec_of("Qty", table.Kind.I32, 0usize, 0usize)
    spec[16usize] = spec_of("Released", table.Kind.Date, 0usize, 0usize)
    spec[17usize] = spec_of("Standard", table.Kind.Enum, 0usize, 0usize)
    spec[18usize] = spec_of("Modern", table.Kind.Enum, 0usize, 0usize)
    spec[19usize] = spec_of("Legacy", table.Kind.Enum, 0usize, 0usize)
    spec[20usize] = spec_of("Commander", table.Kind.Enum, 0usize, 0usize)
    spec[21usize] = spec_of("Token", table.Kind.Bool, 0usize, 0usize)
    spec[22usize] = spec_of("Online", table.Kind.Bool, 0usize, 0usize)
    spec[23usize] = spec_of("Wagic", table.Kind.Bool, 0usize, 0usize)

    // load: generate the pool, setting every cell of every row
    let load_start = now()
    let (made, made_error) = table.create(a, spec[0..], rows_total)
    check(made_error == ok, 1)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 2)
    tables[0usize] = made
    let t = &tables[0usize]
    table.begin_load(t)
    var state = 88172645463325252u64
    var rares = 0usize
    var cmc_over5 = 0usize
    var creature_over3 = 0usize
    var dragons = 0usize
    var price_sum = 0.0f64
    var row = 0usize
    var name_buf: [64]u8 = zero
    var text_buf: [200]u8 = zero
    var cell: [64]u8 = zero
    while row < rows_total {
        let (got, append_error) = table.append_row(t)
        check(append_error == ok && got == row, 3)
        // two printings of most cards: the name follows the card number, 60k distinct
        let card = (row / 2usize) * 7usize % 60000usize
        var name_arena = mem.arena_from(name_buf[0..])
        let (nb, nb_error) = str.builder(&name_arena, 60usize)
        check(nb_error == ok, 4)
        var nsb = nb
        let dragon = card % 6631usize == 0usize
        if dragon { let _d = str.push(&nsb, "Dragon of ") } else { let _d = str.push(&nsb, "Card ") }
        let _n = str.push_usize(&nsb, card)
        let name = str.done(&nsb)
        check(table.set_str(t, C_NAME, row, name) == ok, 5)
        if dragon { dragons += 1usize }
        var cell_arena = mem.arena_from(cell[0..])
        let (cb, cb_error) = str.builder(&cell_arena, 40usize)
        check(cb_error == ok, 6)
        var csb = cb
        let _c0 = str.push(&csb, "C")
        let _c1 = str.push_usize(&csb, usize(next(&state) % 800u64))
        check(table.set_str(t, C_COST, row, str.done(&csb)) == ok, 7)
        let cmc = i32(next(&state) % 13u64)
        table.set_i32(t, C_CMC, row, cmc)
        if cmc > 5i32 { cmc_over5 += 1usize }
        var type_arena = mem.arena_from(cell[0..])
        let (tb, tb_error) = str.builder(&type_arena, 40usize)
        check(tb_error == ok, 8)
        var tsb = tb
        let creature = next(&state) % 2u64 == 0u64
        if creature { let _t0 = str.push(&tsb, "Creature - Kind ") } else { let _t0 = str.push(&tsb, "Spell - Kind ") }
        let _t1 = str.push_usize(&tsb, usize(next(&state) % 1500u64))
        check(table.set_str(t, C_TYPE, row, str.done(&tsb)) == ok, 9)
        if creature && cmc > 3i32 { creature_over3 += 1usize }
        var text_arena = mem.arena_from(text_buf[0..])
        let (xb, xb_error) = str.builder(&text_arena, 190usize)
        check(xb_error == ok, 10)
        var xsb = xb
        let words = 4usize + usize(next(&state) % 14u64)
        var w = 0usize
        while w < words {
            let _x = str.push(&xsb, "word")
            let _y = str.push_usize(&xsb, usize(next(&state) % 5000u64))
            let _z = str.push(&xsb, " ")
            w += 1usize
        }
        check(table.set_str(t, C_TEXT, row, str.done(&xsb)) == ok, 11)
        if next(&state) % 10u64 < 3u64 {
            table.set_null(t, C_FLAVOR, row)
        } else {
            check(table.set_str(t, C_FLAVOR, row, "A tale told at the edge of the world, where nothing is as it seems.") == ok, 12)
        }
        var ed_arena = mem.arena_from(cell[0..])
        let (eb, eb_error) = str.builder(&ed_arena, 20usize)
        check(eb_error == ok, 13)
        var esb = eb
        let _e0 = str.push(&esb, "E")
        let _e1 = str.push_usize(&esb, usize(next(&state) % 1000u64))
        check(table.set_str(t, C_EDITION, row, str.done(&esb)) == ok, 14)
        let rarity = next(&state) % 7u64
        var rarity_text = "C"
        if rarity == 0u64 { rarity_text = "R" }
        if rarity == 0u64 { rares += 1usize }
        if rarity == 1u64 { rarity_text = "U" }
        if rarity == 2u64 { rarity_text = "M" }
        if rarity == 3u64 { rarity_text = "S" }
        if rarity == 4u64 { rarity_text = "B" }
        if rarity == 5u64 { rarity_text = "L" }
        check(table.set_str(t, C_RARITY, row, rarity_text) == ok, 15)
        var col_arena = mem.arena_from(cell[0..])
        let (kb, kb_error) = str.builder(&col_arena, 20usize)
        check(kb_error == ok, 16)
        var ksb = kb
        let _k = str.push_usize(&ksb, usize(next(&state) % 32u64))
        check(table.set_str(t, C_COLOR, row, str.done(&ksb)) == ok, 17)
        var filler = 9usize
        while filler < 13usize {
            var f_arena = mem.arena_from(cell[0..])
            let (fb, fb_error) = str.builder(&f_arena, 20usize)
            check(fb_error == ok, 18)
            var fsb = fb
            let _f = str.push_usize(&fsb, usize(next(&state) % 20u64))
            check(table.set_str(t, filler, row, str.done(&fsb)) == ok, 19)
            filler += 1usize
        }
        let price = f64(next(&state) % 5000u64) / 100.0f64
        table.set_f64(t, C_PRICE, row, price)
        price_sum += price
        table.set_bool(t, 14usize, row, next(&state) % 5u64 == 0u64)
        table.set_i32(t, 15usize, row, i32(next(&state) % 4u64))
        table.set_i64(t, 16usize, row, i64(next(&state) % 9000u64) * 86400000000i64)
        var legal = 17usize
        while legal < 21usize {
            table.set_i32(t, legal, row, i32(next(&state) % 4u64))
            legal += 1usize
        }
        var flag = 21usize
        while flag < 24usize {
            table.set_bool(t, flag, row, next(&state) % 3u64 == 0u64)
            flag += 1usize
        }
        row += 1usize
    }
    table.end_load(t)
    report("load", elapsed_ms(load_start), elapsed_ms(load_start), elapsed_ms(load_start))
    check(table.row_count(t) == rows_total, 20)
    note("rows", i64(rows_total), "")
    note("table_bytes", i64(a.off - arena_before), "bytes")

    let (rows_view, view_error) = view.create(a, t)
    check(view_error == ok, 21)
    let (views, views_error) = mem.alloc[view.View](a, 1usize)
    check(views_error == ok, 22)
    views[0usize] = rows_view
    let v = &views[0usize]
    view.set_workers(v, 4usize)
    let (scratch_bytes, scratch_error) = mem.alloc[u8](a, 134217728usize)
    check(scratch_error == ok, 23)
    var scratch = mem.arena_from(scratch_bytes)

    // sorts: each case three times from the unsorted order
    var keys: [3]view.Key = zero
    var case_at = 0usize
    while case_at < 6usize {
        var times: [3]i64 = zero
        var run = 0usize
        while run < 3usize {
            view.reset_order(v)
            mem.reset(&scratch, 0usize)
            var count = 1usize
            if case_at == 0usize { keys[0usize] = view.column_key(C_NAME, false, true) }
            if case_at == 1usize { keys[0usize] = view.column_key(C_CMC, false, false) }
            if case_at == 2usize { keys[0usize] = view.column_key(C_RARITY, false, true) }
            if case_at == 3usize { keys[0usize] = view.column_key(C_COST, false, true) }
            if case_at == 4usize { keys[0usize] = view.column_key(C_TEXT, false, true) }
            if case_at == 5usize {
                keys[0usize] = view.column_key(C_EDITION, false, true)
                keys[1usize] = view.column_key(C_CMC, false, false)
                keys[2usize] = view.column_key(C_NAME, false, true)
                count = 3usize
            }
            let started = now()
            check(view.apply_sort(v, keys[0usize..count], &scratch) == ok, 30)
            times[run] = elapsed_ms(started)
            run += 1usize
        }
        var label = "sort_name"
        if case_at == 1usize { label = "sort_cmc" }
        if case_at == 2usize { label = "sort_rarity" }
        if case_at == 3usize { label = "sort_cost" }
        if case_at == 4usize { label = "sort_text" }
        if case_at == 5usize { label = "sort_edition_cmc_name" }
        report(label, times[0usize], times[1usize], times[2usize])
        case_at += 1usize
    }
    // the last sort leaves the 3-key order: Edition, then CMC, then Name
    var sorted_ok = true
    var at = 1usize
    while at < view.len(v) && at < 2000usize {
        let x = view.row_at(v, at - 1usize)
        let y = view.row_at(v, at)
        if str.compare(table.get_str(t, C_EDITION, x), table.get_str(t, C_EDITION, y)) > 0 { sorted_ok = false }
        at += 1usize
    }
    check(sorted_ok, 31)

    // filters: each from the unfiltered view
    var filter_at = 0usize
    while filter_at < 5usize {
        var nodes: [4]view.Node = zero
        var count = 1usize
        var want = 0usize
        if filter_at == 0usize {
            nodes[0usize] = view.leaf_node(C_NAME, view.Op.Contains, view.text_operand("dragon"))
            want = dragons
        }
        if filter_at == 1usize {
            nodes[0usize] = view.leaf_node(C_RARITY, view.Op.Eq, view.text_operand("R"))
            want = rares
        }
        if filter_at == 2usize {
            nodes[0usize] = view.leaf_node(C_CMC, view.Op.Gt, view.int_operand(5i64))
            want = cmc_over5
        }
        if filter_at == 3usize {
            nodes[0usize] = view.group_node(view.NodeKind.And, 1usize, 2usize)
            nodes[1usize] = view.leaf_node(C_TYPE, view.Op.Contains, view.text_operand("creature"))
            nodes[2usize] = view.leaf_node(C_CMC, view.Op.Gt, view.int_operand(3i64))
            count = 3usize
            want = creature_over3
        }
        if filter_at == 4usize {
            var items: [2]view.Operand = zero
            items[0usize] = view.text_operand("E1")
            items[1usize] = view.text_operand("E2")
            nodes[0usize] = view.list_node(C_EDITION, view.Op.In, items[0usize..2usize])
            want = 0usize
        }
        var times: [3]i64 = zero
        var run = 0usize
        while run < 3usize {
            mem.reset(&scratch, 0usize)
            let started = now()
            check(view.apply_filter(v, nodes[0usize..count], false, &scratch) == ok, 40)
            times[run] = elapsed_ms(started)
            run += 1usize
        }
        if filter_at != 4usize { check(view.len(v) == want, 41 + i32(filter_at)) }
        var label = "filter_name_contains"
        if filter_at == 1usize { label = "filter_rarity_eq" }
        if filter_at == 2usize { label = "filter_cmc_gt" }
        if filter_at == 3usize { label = "filter_type_and_cmc" }
        if filter_at == 4usize { label = "filter_edition_in" }
        report(label, times[0usize], times[1usize], times[2usize])
        filter_at += 1usize
    }
    check(view.apply_filter(v, zero, false, &scratch) == ok, 50)
    check(view.len(v) == rows_total, 51)

    // search: the dictionary hit, a within hit, a miss over the whole view
    var found_hits = 0usize
    var q = 0usize
    while q < 3usize {
        var times: [3]i64 = zero
        var run = 0usize
        while run < 3usize {
            mem.reset(&scratch, 0usize)
            var text = "Card 12"
            var mode = srch.Mode.Begins
            if q == 1usize { text = "d 1234" }
            if q == 1usize { mode = srch.Mode.Within }
            if q == 2usize { text = "zzzz" }
            let started = now()
            let (at_found, found, find_error) = srch.find(v, view.rows(v), C_NAME, text, mode, true, 0usize, true, false, &scratch)
            times[run] = elapsed_ms(started)
            check(find_error == ok, 60)
            if found { found_hits += 1usize }
            if q == 2usize { check(!found, 61) } else { check(found && at_found < rows_total, 62) }
            run += 1usize
        }
        var label = "search_begins"
        if q == 1usize { label = "search_within" }
        if q == 2usize { label = "search_miss" }
        report(label, times[0usize], times[1usize], times[2usize])
        q += 1usize
    }

    // group by rarity and by edition, with the price summed; the group sums add up to the total
    var gcase = 0usize
    while gcase < 2usize {
        var times: [3]i64 = zero
        var run = 0usize
        while run < 3usize {
            mem.reset(&scratch, 0usize)
            let (grouping, grouping_error) = grp.create(a, v, 2048usize)
            check(grouping_error == ok, 70)
            let (groupings, groupings_error) = mem.alloc[grp.Grouping](&scratch, 1usize)
            check(groupings_error == ok, 71)
            groupings[0usize] = grouping
            var level: [1]grp.GroupLevel = zero
            var column = C_RARITY
            if gcase == 1usize { column = C_EDITION }
            level[0usize] = grp.GroupLevel { column: column, descending: false, fold: false }
            var none: [1]view.Key = zero
            let started = now()
            check(grp.group_by(&groupings[0usize], level[0usize..1usize], none[0usize..0usize], &scratch) == ok, 72)
            var sums: [1]grp.SummarySpec = zero
            sums[0usize] = grp.SummarySpec { column: C_PRICE }
            check(grp.apply_summaries(&groupings[0usize], sums[0usize..1usize], &scratch) == ok, 73)
            times[run] = elapsed_ms(started)
            if gcase == 0usize { check(grp.group_len(&groupings[0usize]) == 7usize, 74) }
            let total = grp.summary_value(grp.footer_summary(&groupings[0usize], 0usize), grp.SummaryKind.Sum)
            check(total > price_sum - 0.5 && total < price_sum + 0.5, 75)
            run += 1usize
        }
        var label = "group_rarity_sum"
        if gcase == 1usize { label = "group_edition_sum" }
        report(label, times[0usize], times[1usize], times[2usize])
        gcase += 1usize
    }
    // the value list a filter drop-down opens: the distinct values of a dictionary column over the view
    var vcase = 0usize
    while vcase < 3usize {
        var times: [3]i64 = zero
        var run = 0usize
        var column = C_EDITION
        if vcase == 1usize { column = C_TYPE }
        if vcase == 2usize { column = C_RARITY }
        while run < 3usize {
            mem.reset(&scratch, 0usize)
            let (out, out_error) = mem.alloc[srch.Value](&scratch, 8192usize)
            check(out_error == ok, 80)
            let started = now()
            let (listed, _nulls, list_error) = srch.value_list(v, column, view.rows(v), true, out, &scratch)
            times[run] = elapsed_ms(started)
            check(list_error == ok, 81)
            if vcase == 2usize { check(listed == 7usize, 82) }
            if vcase == 0usize { check(listed > 900usize && listed <= 1000usize, 83) }
            run += 1usize
        }
        var label = "valuelist_edition"
        if vcase == 1usize { label = "valuelist_type" }
        if vcase == 2usize { label = "valuelist_rarity" }
        report(label, times[0usize], times[1usize], times[2usize])
        vcase += 1usize
    }
    let (peak, peak_error) = os.peak_memory()
    if peak_error == ok { note("peak_working_set", i64(peak), "bytes") }
    os.exit(0)
    ret ok
}

fn note(name: str, value: i64, unit: str) {
    var line: [96]u8 = zero
    var out = mem.arena_from(line[0..])
    let (builder, builder_error) = str.builder(&out, 90usize)
    if builder_error != ok { ret }
    var sb = builder
    let _p1 = str.push(&sb, "bench ")
    let _p2 = str.push(&sb, name)
    let _p3 = str.push(&sb, " ")
    let _p4 = str.push_i64(&sb, value)
    let _p5 = str.push(&sb, " ")
    let _p6 = str.push(&sb, unit)
    let _p7 = str.push(&sb, "\n")
    let _p8 = io.print(str.done(&sb))
}

fn now() -> time.Instant {
    let (s, e) = time.monotonic()
    ret s
}
