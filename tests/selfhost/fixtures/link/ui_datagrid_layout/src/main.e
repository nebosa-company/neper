// The data grid's saved layout keys everything by column title, not by position: the widths, the
// order, what is hidden, the alignment, the sort, the filter texts, the value lists, the view
// options (footer, group box, header, lines, filter row, navigator, preview). A grid whose columns
// changed since the save (reordered, one added, one gone) reads the layout back onto the right
// columns; a new column keeps its own look and stands after the listed ones, and what refers to a
// gone column is dropped. A version 1 text (by position) still loads. Every check has its own exit.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.mem
use e.os
use e.str
use e.ui.datagrid as dg
use e.gfx.geometry
use e.ui.collection
use e.ui.widget

const COLS: usize = 5usize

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

fn spec_of(title: str, column: usize) -> dg.ColumnSpec {
    ret dg.ColumnSpec { title: title, width: 100.0, column: column, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: true, editable: false, choice: false }
}

fn grid_of(a: *mem.Arena, t: *table.Table, specs: []const dg.ColumnSpec, key: u64) -> *dg.Grid {
    let (rows_view, view_error) = view.create(a, t)
    check(view_error == ok, 1)
    let (views, views_error) = mem.alloc[view.View](a, 1usize)
    check(views_error == ok, 2)
    views[0usize] = rows_view
    let (grouping, grouping_error) = grp.create(a, &views[0usize], 8usize)
    check(grouping_error == ok, 3)
    let (groupings, groupings_error) = mem.alloc[grp.Grouping](a, 1usize)
    check(groupings_error == ok, 4)
    groupings[0usize] = grouping
    let (scratch_bytes, scratch_error) = mem.alloc[u8](a, 65536usize)
    check(scratch_error == ok, 5)
    var scratch = mem.arena_from(scratch_bytes)
    check(grp.refresh(&groupings[0usize], &scratch) == ok, 6)
    let (grids, grids_error) = mem.alloc[dg.Grid](a, 1usize)
    check(grids_error == ok, 7)
    let (made, made_error) = dg.create(a, t, &groupings[0usize], specs, dg.no_events(), key)
    check(made_error == ok, 8)
    grids[0usize] = made
    ret &grids[0usize]
}


fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [COLS]table.Spec = zero
    spec[0usize] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 512usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[2usize] = table.Spec { name: "Price", kind: table.Kind.F64, heap_bytes: 0usize, dict_cap: 0usize }
    spec[3usize] = table.Spec { name: "Set", kind: table.Kind.Dict, heap_bytes: 256usize, dict_cap: 8usize }
    spec[4usize] = table.Spec { name: "Foil", kind: table.Kind.Bool, heap_bytes: 0usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 4usize)
    check(made_error == ok, 10)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 11)
    tables[0usize] = made
    let t = &tables[0usize]
    table.begin_load(t)
    var row = 0usize
    while row < 3usize {
        let (got, append_error) = table.append_row(t)
        check(append_error == ok && got == row, 12)
        check(table.set_str(t, 0usize, row, "Card") == ok && table.set_str(t, 3usize, row, "Alpha") == ok, 13)
        row += 1usize
    }
    table.end_load(t)

    // The first grid: Name, Qty, Price, Set; its layout set to something of every kind.
    var first: [4]dg.ColumnSpec = zero
    first[0usize] = spec_of("Name", 0usize)
    first[1usize] = spec_of("Qty", 1usize)
    first[2usize] = spec_of("Price", 2usize)
    first[3usize] = spec_of("Set\tcode", 3usize)
    let g1 = grid_of(a, t, first[0..], 1000u64)
    dg.resize_column(g1, 0usize, 210.0)
    dg.resize_column(g1, 2usize, 64.5)
    g1.hidden[1usize] = true
    g1.aligns[2usize] = 3u8
    g1.aligns[0usize] = 2u8
    g1.order[0usize] = 2usize
    g1.order[1usize] = 0usize
    g1.order[2usize] = 3usize
    g1.order[3usize] = 1usize
    g1.sort_column = 2usize
    g1.descending = true
    g1.extra_count = 1usize
    g1.extra_sort[0usize] = 0usize
    g1.extra_desc[0usize] = false
    g1.filter_visible = true
    g1.navigator_visible = true
    g1.footer_visible = false
    g1.group_box_visible = true
    g1.header_off = true
    g1.lines = dg.GridLines.None
    g1.fill_width = 120.0
    g1.filter_lens[0usize] = 4usize
    g1.filter_text[0usize] = 98u8
    g1.filter_text[1usize] = 111u8
    g1.filter_text[2usize] = 108u8
    g1.filter_text[3usize] = 116u8
    g1.values.include = 8u64
    check(dg.store_value(g1.values, 3usize, "Alpha\nbeta") == ok, 20)
    let (text1, save_error) = dg.save_layout(a, g1)
    check(save_error == ok, 21)
    check(str.starts_with(text1, "datagrid 2\n"), 22)

    // The same columns: everything comes back.
    let g2 = grid_of(a, t, first[0..], 2000u64)
    check(dg.load_layout(g2, text1) == ok, 30)
    check(g2.widths[0usize] == 210.0 && g2.widths[2usize] == 64.5 && g2.widths[1usize] == 100.0, 31)
    check(g2.hidden[1usize] && !g2.hidden[0usize] && !g2.hidden[2usize] && !g2.hidden[3usize], 32)
    check(g2.aligns[0usize] == 2u8 && g2.aligns[2usize] == 3u8 && g2.aligns[1usize] == 0u8, 33)
    check(g2.order[0usize] == 2usize && g2.order[1usize] == 0usize && g2.order[2usize] == 3usize && g2.order[3usize] == 1usize, 34)
    check(g2.sort_column == 2usize && g2.descending && g2.extra_count == 1usize && g2.extra_sort[0usize] == 0usize && !g2.extra_desc[0usize], 35)
    check(g2.filter_visible && g2.navigator_visible && !g2.footer_visible && g2.group_box_visible && g2.header_off, 36)
    check(g2.lines == dg.GridLines.None && g2.fill_width == 120.0, 37)
    check(g2.filter_lens[0usize] == 4usize && same(g2.filter_text[0usize..4usize], "bolt") && g2.filter_lens[1usize] == 0usize, 38)
    check(g2.values.include == 8u64 && g2.values.count == 1usize && g2.values.spec[0usize] == 3usize && same(dg.stored_value(g2.values, 0usize), "Alpha\nbeta"), 39)

    // Columns changed since the save: Foil added in front, Set and Name swapped, Qty gone.
    var second: [4]dg.ColumnSpec = zero
    second[0usize] = spec_of("Foil", 4usize)
    second[1usize] = spec_of("Set\tcode", 3usize)
    second[2usize] = spec_of("Name", 0usize)
    second[3usize] = spec_of("Price", 2usize)
    second[0usize].width = 40.0
    let g3 = grid_of(a, t, second[0..], 3000u64)
    check(dg.load_layout(g3, text1) == ok, 40)
    // widths follow the titles: Name 210, Price 64.5, the new Foil keeps 40, Set keeps its 100
    check(g3.widths[2usize] == 210.0 && g3.widths[3usize] == 64.5 && g3.widths[0usize] == 40.0 && g3.widths[1usize] == 100.0, 41)
    check(g3.aligns[2usize] == 2u8 && g3.aligns[3usize] == 3u8 && g3.aligns[0usize] == 0u8, 42)
    check(!g3.hidden[0usize] && !g3.hidden[1usize] && !g3.hidden[2usize] && !g3.hidden[3usize], 43)
    // order: Price, Name, Set as saved, then the new Foil after them
    check(g3.order[0usize] == 3usize && g3.order[1usize] == 2usize && g3.order[2usize] == 1usize && g3.order[3usize] == 0usize, 44)
    check(g3.sort_column == 3usize && g3.descending && g3.extra_count == 1usize && g3.extra_sort[0usize] == 2usize, 45)
    check(g3.filter_lens[2usize] == 4usize && g3.filter_lens[0usize] == 0usize, 46)
    check(g3.values.count == 1usize && g3.values.spec[0usize] == 1usize && (g3.values.include & 2u64) != 0u64, 47)
    check(g3.footer_visible == false && g3.lines == dg.GridLines.None, 48)

    // A layout that names a column the grid lacks: its sort is dropped, not moved.
    let (text2, save2_error) = dg.save_layout(a, g1)
    check(save2_error == ok, 50)
    var third: [2]dg.ColumnSpec = zero
    third[0usize] = spec_of("Name", 0usize)
    third[1usize] = spec_of("Foil", 4usize)
    let g4 = grid_of(a, t, third[0..], 4000u64)
    check(dg.load_layout(g4, text2) == ok, 51)
    check(g4.sort_column == g4.all.len && g4.extra_count == 1usize && g4.extra_sort[0usize] == 0usize, 52)
    check(g4.widths[0usize] == 210.0 && g4.widths[1usize] == 100.0, 53)

    // A version 1 text, by position, still loads; garbage lines and unknown keys are skipped.
    let g5 = grid_of(a, t, first[0..], 5000u64)
    check(dg.load_layout(g5, "datagrid 1\nwidths 90 91\nhidden 2\n") == ok && g5.widths[0usize] == 90.0 && g5.widths[1usize] == 91.0 && g5.hidden[2usize], 60)
    check(dg.load_layout(g5, "datagrid 2\nnonsense\t1\ncol\tNo such\t50\t1\t0\nwidgets\t4\n") == ok && g5.widths[0usize] == 90.0, 61)
    check(dg.load_layout(g5, "widths 10\n") == dg.BadLayout, 62)
    check(dg.load_layout(g5, "datagrid 9\n") == dg.BadLayout, 63)
    // A layout is a whole state: one with no sort, filter or list clears the ones the grid had.
    let g6 = grid_of(a, t, first[0..], 6000u64)
    let (plain, plain_error) = dg.save_layout(a, g6)
    check(plain_error == ok, 70)
    check(dg.load_layout(g2, plain) == ok, 71)
    check(g2.sort_column == g2.all.len && g2.extra_count == 0usize && g2.filter_lens[0usize] == 0usize, 72)
    check(g2.values.count == 0usize && g2.values.include == 0u64 && !g2.hidden[1usize] && g2.widths[0usize] == 100.0, 73)

    // Group levels ride in the layout by column title; the application applies them with the
    // levels `take_layout_groups` hands back, once per load.
    g1.g.levels[0usize] = grp.GroupLevel { column: 3usize, descending: true, fold: true }
    g1.g.levels[1usize] = grp.GroupLevel { column: 0usize, descending: false, fold: false }
    g1.g.parts[1usize] = grp.DatePart.Year
    g1.g.level_count = 2usize
    let (text7, save7_error) = dg.save_layout(a, g1)
    check(save7_error == ok, 80)
    let g7 = grid_of(a, t, first[0..], 7000u64)
    check(dg.load_layout(g7, text7) == ok, 81)
    var levels: [4]grp.GroupLevel = zero
    var parts: [4]grp.DatePart = zero
    let (count7, pending7) = dg.take_layout_groups(g7, levels[0..], parts[0..])
    check(pending7 && count7 == 2usize, 82)
    check(levels[0usize].column == 3usize && levels[0usize].descending && levels[0usize].fold && parts[0usize] == grp.DatePart.None, 83)
    check(levels[1usize].column == 0usize && !levels[1usize].descending && !levels[1usize].fold && parts[1usize] == grp.DatePart.Year, 84)
    let (count7b, pending7b) = dg.take_layout_groups(g7, levels[0..], parts[0..])
    check(!pending7b && count7b == 0usize, 85)
    // a layout with no group lines asks for no grouping; a level on a gone column is dropped
    check(dg.load_layout(g7, plain) == ok, 86)
    let (count8, pending8) = dg.take_layout_groups(g7, levels[0..], parts[0..])
    check(pending8 && count8 == 0usize, 87)
    var two: [2]dg.ColumnSpec = zero
    two[0usize] = spec_of("Name", 0usize)
    two[1usize] = spec_of("Qty", 1usize)
    let g8 = grid_of(a, t, two[0..], 8000u64)
    check(dg.load_layout(g8, text7) == ok, 88)
    let (count9, pending9) = dg.take_layout_groups(g8, levels[0..], parts[0..])
    check(pending9 && count9 == 1usize && levels[0usize].column == 0usize && parts[0usize] == grp.DatePart.Year, 89)
    // two columns share the title "Price": sort, extra sort, filter and group name the one they were set on
    var twin: [3]dg.ColumnSpec = zero
    twin[0usize] = spec_of("Price", 1usize)
    twin[1usize] = spec_of("Name", 0usize)
    twin[2usize] = spec_of("Price", 2usize)
    let g9 = grid_of(a, t, twin[0..], 9000u64)
    g9.sort_column = 2usize
    g9.descending = true
    g9.extra_count = 1usize
    g9.extra_sort[0usize] = 0usize
    g9.extra_desc[0usize] = true
    g9.filter_lens[2usize] = 2usize
    g9.filter_text[2usize * 40usize] = 49u8
    g9.filter_text[2usize * 40usize + 1usize] = 50u8
    let (text9, save9_error) = dg.save_layout(a, g9)
    check(save9_error == ok, 90)
    let g10 = grid_of(a, t, twin[0..], 10000u64)
    check(dg.load_layout(g10, text9) == ok, 91)
    check(g10.sort_column == 2usize && g10.descending, 92)
    check(g10.extra_count == 1usize && g10.extra_sort[0usize] == 0usize && g10.extra_desc[0usize], 93)
    check(g10.filter_lens[2usize] == 2usize && g10.filter_lens[0usize] == 0usize, 94)
    // a layout saved before the occurrence was written still reads onto the first column of that title
    let g11 = grid_of(a, t, twin[0..], 11000u64)
    check(dg.load_layout(g11, "datagrid 2\nsort\tPrice\tdesc\nfilter\tPrice\t7\n") == ok && g11.sort_column == 0usize && g11.filter_lens[0usize] == 1usize && g11.filter_lens[2usize] == 0usize, 95)
    // v3 switches sorting, grouping, moving and resizing off on some columns, and keeps some out of the chooser
    let g12 = grid_of(a, t, first[0..], 12000u64)
    dg.set_column_options(g12, 0usize, dg.COL_NO_SORT | dg.COL_NO_GROUP | dg.COL_NO_MOVE | dg.COL_NO_RESIZE)
    let c12 = mem.cast[*void](g12)
    check(dg.on_sort(c12, 0usize) == ok && g12.sort_column == g12.all.len, 120)
    check(dg.on_sort(c12, 1usize) == ok && g12.sort_column == 1usize, 121)
    let width0 = dg.column_width(g12, 0usize)
    check(dg.on_resize(c12, collection.ColumnResize { column: 0usize, width: 300.0 }) == ok && dg.column_width(g12, 0usize) == width0, 122)
    check(dg.on_resize(c12, collection.ColumnResize { column: 1usize, width: 300.0 }) == ok && dg.column_width(g12, 1usize) == 300.0, 123)
    check(dg.on_reorder(c12, collection.Reorder { from: 0usize, to: 2usize }) == ok && g12.origin[0usize] == 0usize, 124)
    check(dg.on_reorder(c12, collection.Reorder { from: 1usize, to: 3usize }) == ok && g12.origin[1usize] != 1usize, 125)
    let tag = collection.header_payload_tag()
    var at_origin: geometry.Point = zero
    check(dg.on_group_drop(c12, widget.Gesture { Drop: widget.Dropped { position: at_origin, payload: tag + 1u64 } }) == ok, 126)
    let (held_spec, held) = dg.take_group_drop(g12)
    check(!held, 127)
    check(dg.on_group_drop(c12, widget.Gesture { Drop: widget.Dropped { position: at_origin, payload: tag + 2u64 } }) == ok, 128)
    let (next_spec, next) = dg.take_group_drop(g12)
    check(next, 129)
    check(dg.in_chooser(g12, 2usize), 130)
    dg.set_column_options(g12, 2usize, dg.COL_NO_CHOOSER)
    check(!dg.in_chooser(g12, 2usize) && dg.in_chooser(g12, 1usize), 131)
    os.exit(0)
    ret ok
}
