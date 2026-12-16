// The grid's export of the grouped, summarised view: CSV, plain text, XML, HTML and the Excel
// sheet each hold the header, the group lines (label in the first column, the group's summaries
// under their columns), the data rows in view order and the whole view's summary line; a flat
// export (no flags) and Copy Selected keep their old shape. Every check has its own exit.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.mem
use e.os
use e.fmt.xlsx as xlsx
use e.fmt.xlsx.book as book
use e.str
use e.ui.datagrid as dg

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn same(x: str, y: str) -> bool {
    if x.len != y.len { ret false }
    var at = 0usize
    while at < x.len {
        if x[at] != y[at] { ret false }
        at += 1usize
    }
    ret true
}

fn spec_of(title: str, column: usize, kind: dg.CellKind, summary: i32) -> dg.ColumnSpec {
    ret dg.ColumnSpec { title: title, width: 100.0, column: column, kind: kind, decimals: 0u8, summary: summary, summary_kind: grp.SummaryKind.Sum, filter: true, editable: false, choice: false }
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [3]table.Spec = zero
    spec[0usize] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 512usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[2usize] = table.Spec { name: "Set", kind: table.Kind.Dict, heap_bytes: 256usize, dict_cap: 8usize }
    let (made, made_error) = table.create(a, spec[0..], 8usize)
    check(made_error == ok, 1)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 2)
    tables[0usize] = made
    let t = &tables[0usize]
    table.begin_load(t)
    let names = [5]str{ "A<&>", "B", "C\"q", "D", "E" }
    let sets = [5]str{ "Alpha", "Beta", "Alpha", "Beta", "Alpha" }
    var row = 0usize
    while row < 5usize {
        let (got, append_error) = table.append_row(t)
        check(append_error == ok && got == row, 3)
        table.set_i32(t, 1usize, row, i32(row) + 1i32)
        check(table.set_str(t, 0usize, row, names[row]) == ok && table.set_str(t, 2usize, row, sets[row]) == ok, 4)
        row += 1usize
    }
    table.end_load(t)
    let (rows_view, view_error) = view.create(a, t)
    check(view_error == ok, 5)
    let (views, views_error) = mem.alloc[view.View](a, 1usize)
    check(views_error == ok, 6)
    views[0usize] = rows_view
    let (grouping, grouping_error) = grp.create(a, &views[0usize], 8usize)
    check(grouping_error == ok, 7)
    let (groupings, groupings_error) = mem.alloc[grp.Grouping](a, 1usize)
    check(groupings_error == ok, 8)
    groupings[0usize] = grouping
    let g = &groupings[0usize]
    let (scratch_bytes, scratch_error) = mem.alloc[u8](a, 65536usize)
    check(scratch_error == ok, 9)
    var scratch = mem.arena_from(scratch_bytes)
    var level: [1]grp.GroupLevel = zero
    level[0usize] = grp.GroupLevel { column: 2usize, descending: false, fold: false }
    var none: [1]view.Key = zero
    check(grp.group_by(g, level[0usize..1usize], none[0usize..0usize], &scratch) == ok, 10)
    var sums: [1]grp.SummarySpec = zero
    sums[0usize] = grp.SummarySpec { column: 1usize }
    check(grp.apply_summaries(g, sums[0usize..1usize], a) == ok, 11)
    check(grp.refresh(g, &scratch) == ok, 12)
    check(grp.set_expanded(g, 0usize, true) == ok && grp.set_expanded(g, 1usize, true) == ok, 15)
    var specs: [3]dg.ColumnSpec = zero
    specs[0usize] = spec_of("Name", 0usize, dg.CellKind.Text, -1)
    specs[1usize] = spec_of("Qty", 1usize, dg.CellKind.Int, 0)
    specs[2usize] = spec_of("Set", 2usize, dg.CellKind.Text, -1)
    let (grids, grids_error) = mem.alloc[dg.Grid](a, 1usize)
    check(grids_error == ok, 13)
    let (built, built_error) = dg.create(a, t, g, specs[0..], dg.no_events(), 1000u64)
    check(built_error == ok, 14)
    grids[0usize] = built
    let grid = &grids[0usize]
    let both = dg.EXPORT_GROUPS | dg.EXPORT_SUMMARIES

    let (csv, csv_error) = dg.export_view(a, grid, dg.EXPORT_CSV, false, 100usize, both)
    check(csv_error == ok, 20)
    check(same(csv, "\"Name\",\"Qty\",\"Set\"\n\"Alpha (3)\",\"9\",\"\"\n\"A<&>\",\"1\",\"Alpha\"\n\"C\"\"q\",\"3\",\"Alpha\"\n\"E\",\"5\",\"Alpha\"\n\"Beta (2)\",\"6\",\"\"\n\"B\",\"2\",\"Beta\"\n\"D\",\"4\",\"Beta\"\n\"\",\"15\",\"\"\n"), 21)

    let (flat, flat_error) = dg.export_view(a, grid, dg.EXPORT_CSV, false, 100usize, 0u32)
    check(flat_error == ok && same(flat, "\"Name\",\"Qty\",\"Set\"\n\"A<&>\",\"1\",\"Alpha\"\n\"C\"\"q\",\"3\",\"Alpha\"\n\"E\",\"5\",\"Alpha\"\n\"B\",\"2\",\"Beta\"\n\"D\",\"4\",\"Beta\"\n"), 22)
    let (old_flat, old_error) = dg.export_string(a, grid, dg.EXPORT_CSV, false, 100usize)
    check(old_error == ok && same(old_flat, flat), 23)

    let (groups_only, groups_error) = dg.export_view(a, grid, dg.EXPORT_CSV, false, 100usize, dg.EXPORT_GROUPS)
    check(groups_error == ok && same(groups_only, "\"Name\",\"Qty\",\"Set\"\n\"Alpha (3)\",\"\",\"\"\n\"A<&>\",\"1\",\"Alpha\"\n\"C\"\"q\",\"3\",\"Alpha\"\n\"E\",\"5\",\"Alpha\"\n\"Beta (2)\",\"\",\"\"\n\"B\",\"2\",\"Beta\"\n\"D\",\"4\",\"Beta\"\n"), 24)

    let (limited, limited_error) = dg.export_view(a, grid, dg.EXPORT_CSV, false, 2usize, both)
    check(limited_error == ok && same(limited, "\"Name\",\"Qty\",\"Set\"\n\"Alpha (3)\",\"9\",\"\"\n\"A<&>\",\"1\",\"Alpha\"\n\"C\"\"q\",\"3\",\"Alpha\"\n\"\",\"15\",\"\"\n"), 25)

    let (text, text_error) = dg.export_view(a, grid, dg.EXPORT_TEXT, false, 100usize, both)
    check(text_error == ok && same(text, "Name\tQty\tSet\nAlpha (3)\t9\t\nA<&>\t1\tAlpha\nC\"q\t3\tAlpha\nE\t5\tAlpha\nBeta (2)\t6\t\nB\t2\tBeta\nD\t4\tBeta\n\t15\t\n"), 26)

    let (html, html_error) = dg.export_view(a, grid, dg.EXPORT_HTML, false, 100usize, both)
    check(html_error == ok && str.contains(html, "<tr class=\"group\"><td>Alpha (3)</td><td>9</td><td></td></tr>\n<tr><td>A&lt;&amp;&gt;</td>"), 27)
    check(str.contains(html, "<tr class=\"total\"><td></td><td>15</td><td></td></tr>\n</table>"), 28)
    check(str.contains(html, "<tr><th>Name</th><th>Qty</th><th>Set</th></tr>\n"), 29)

    let (xml, xml_error) = dg.export_view(a, grid, dg.EXPORT_XML, false, 100usize, both)
    check(xml_error == ok && str.contains(xml, "  <group><field name=\"Name\">Alpha (3)</field><field name=\"Qty\">9</field></group>\n  <card><field name=\"Name\">A&lt;&amp;&gt;</field>"), 30)
    check(str.contains(xml, "  <total><field name=\"Qty\">15</field></total>\n</cards>"), 31)

    // Copy Selected stays flat whatever the flags: no group lines, no summary
    grid.has_selection = true
    grid.selected_row = 1usize
    let (picked, picked_error) = dg.export_view(a, grid, dg.EXPORT_TEXT, true, 100usize, both)
    check(picked_error == ok && same(picked, "Name\tQty\tSet\nB\t2\tBeta\n"), 32)

    // copy without captions (CopyCaptionsToClipboard off), and the selection's storage rows for a card payload
    let (bare, bare_error) = dg.export_view(a, grid, dg.EXPORT_TEXT, true, 100usize, dg.EXPORT_NO_CAPTIONS)
    check(bare_error == ok && same(bare, "B\t2\tBeta\n"), 36)
    let (picked_rows, picked_rows_error) = dg.selected_rows(a, grid)
    check(picked_rows_error == ok && picked_rows.len == 1usize && picked_rows[0usize] == 1usize, 37)
    dg.set_multi_select(grid, true)
    dg.set_mark(grid, 4usize, true)
    dg.set_mark(grid, 0usize, true)
    let (many_rows, many_rows_error) = dg.selected_rows(a, grid)
    check(many_rows_error == ok && many_rows.len == 2usize && many_rows[0usize] == 0usize && many_rows[1usize] == 4usize, 38)
    let (many_text, many_text_error) = dg.export_view(a, grid, dg.EXPORT_TEXT, true, 100usize, dg.EXPORT_NO_CAPTIONS)
    check(many_text_error == ok && same(many_text, "A<&>\t1\tAlpha\nE\t5\tAlpha\n"), 39)
    dg.set_multi_select(grid, false)

    // a collapsed group shows no rows, and the export leaves them out as the grid does
    check(grp.set_expanded(g, 1usize, false) == ok, 33)
    let (folded, folded_error) = dg.export_view(a, grid, dg.EXPORT_CSV, false, 100usize, both)
    check(folded_error == ok && same(folded, "\"Name\",\"Qty\",\"Set\"\n\"Alpha (3)\",\"9\",\"\"\n\"A<&>\",\"1\",\"Alpha\"\n\"C\"\"q\",\"3\",\"Alpha\"\n\"E\",\"5\",\"Alpha\"\n\"Beta (2)\",\"6\",\"\"\n\"\",\"15\",\"\"\n"), 34)
    check(grp.set_expanded(g, 1usize, true) == ok, 35)

    // the Excel sheet carries the same lines
    let (flat_book, flat_book_error) = dg.export_xlsx_view(a, grid, 100usize, 0u32)
    check(flat_book_error == ok && flat_book.len > 100usize && flat_book[0usize] == 80u8 && flat_book[1usize] == 75u8, 40)
    let (full_book, full_book_error) = dg.export_xlsx_view(a, grid, 100usize, both)
    check(full_book_error == ok && full_book.len > 100usize && full_book[0usize] == 80u8 && full_book[1usize] == 75u8, 41)
    check(full_book.len != flat_book.len, 42)

    // cell by cell: the grouped sheet reads back as the lines it was written from
    let (read, read_error) = book.decode(a, full_book)
    check(read_error == ok && read.len == 1usize && same(read[0usize].name, "Cards") && read[0usize].grid.len == 9usize, 43)
    let sheet = read[0usize].grid
    check(sheet[0usize][0usize].kind == xlsx.Kind.Text && same(sheet[0usize][1usize].text, "Qty"), 44)
    check(same(sheet[1usize][0usize].text, "Alpha (3)") && sheet[1usize][1usize].kind == xlsx.Kind.Text && same(sheet[1usize][1usize].text, "9"), 45)
    check(same(sheet[2usize][0usize].text, "A<&>") && sheet[2usize][1usize].kind == xlsx.Kind.Number && sheet[2usize][1usize].number == 1.0 && same(sheet[2usize][2usize].text, "Alpha"), 46)
    check(sheet[8usize][1usize].kind == xlsx.Kind.Text && same(sheet[8usize][1usize].text, "15"), 47)
    check(sheet[8usize][0usize].kind == xlsx.Kind.Empty || same(sheet[8usize][0usize].text, ""), 48)
    // a text column keeps text that reads as a number ("007", "1e5", a year): only numeric columns become numbers
    var codes_spec: [2]table.Spec = zero
    codes_spec[0usize] = table.Spec { name: "Code", kind: table.Kind.Str, heap_bytes: 256usize, dict_cap: 0usize }
    codes_spec[1usize] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    let (codes_made, codes_made_error) = table.create(a, codes_spec[0..], 4usize)
    check(codes_made_error == ok, 50)
    let (codes_tables, codes_tables_error) = mem.alloc[table.Table](a, 1usize)
    check(codes_tables_error == ok, 51)
    codes_tables[0usize] = codes_made
    let codes_t = &codes_tables[0usize]
    let codes = [3]str{ "007", "1e5", "1996" }
    table.begin_load(codes_t)
    var code_row = 0usize
    while code_row < 3usize {
        let (got, append_error) = table.append_row(codes_t)
        check(append_error == ok && got == code_row, 52)
        check(table.set_str(codes_t, 0usize, code_row, codes[code_row]) == ok, 53)
        table.set_i32(codes_t, 1usize, code_row, i32(code_row) + 7i32)
        code_row += 1usize
    }
    table.end_load(codes_t)
    let (codes_view, codes_view_error) = view.create(a, codes_t)
    check(codes_view_error == ok, 54)
    let (codes_views, codes_views_error) = mem.alloc[view.View](a, 1usize)
    check(codes_views_error == ok, 55)
    codes_views[0usize] = codes_view
    let (codes_group, codes_group_error) = grp.create(a, &codes_views[0usize], 4usize)
    check(codes_group_error == ok, 56)
    let (codes_groups, codes_groups_error) = mem.alloc[grp.Grouping](a, 1usize)
    check(codes_groups_error == ok, 57)
    codes_groups[0usize] = codes_group
    check(grp.refresh(&codes_groups[0usize], &scratch) == ok, 58)
    var code_specs: [2]dg.ColumnSpec = zero
    code_specs[0usize] = spec_of("Code", 0usize, dg.CellKind.Text, -1)
    code_specs[1usize] = spec_of("Qty", 1usize, dg.CellKind.Int, -1)
    let (code_grid, code_grid_error) = dg.create(a, codes_t, &codes_groups[0usize], code_specs[0..], dg.no_events(), 2000u64)
    check(code_grid_error == ok, 59)
    let (code_grids, code_grids_error) = mem.alloc[dg.Grid](a, 1usize)
    check(code_grids_error == ok, 60)
    code_grids[0usize] = code_grid
    let (code_book, code_book_error) = dg.export_xlsx_view(a, &code_grids[0usize], 100usize, 0u32)
    check(code_book_error == ok, 61)
    let (code_read, code_read_error) = book.decode(a, code_book)
    check(code_read_error == ok && code_read.len == 1usize && code_read[0usize].grid.len == 4usize, 62)
    let code_sheet = code_read[0usize].grid
    check(code_sheet[1usize][0usize].kind == xlsx.Kind.Text && same(code_sheet[1usize][0usize].text, "007"), 63)
    check(code_sheet[2usize][0usize].kind == xlsx.Kind.Text && same(code_sheet[2usize][0usize].text, "1e5"), 64)
    check(code_sheet[3usize][0usize].kind == xlsx.Kind.Text && same(code_sheet[3usize][0usize].text, "1996"), 65)
    check(code_sheet[1usize][1usize].kind == xlsx.Kind.Number && code_sheet[3usize][1usize].number == 9.0, 66)
    os.exit(0)
    ret ok
}
