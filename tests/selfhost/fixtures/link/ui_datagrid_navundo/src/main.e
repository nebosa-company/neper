// The undo arrow of an editing grid's navigator (v3's collection view) is a button: with an edit history
// on, a tap takes back the latest edit; with nothing to take back it does nothing. Every check has its
// own exit code.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.fs
use e.gfx.geometry
use e.gfx.scene
use e.gpu
use e.mem
use e.os
use e.str
use e.text.shape
use e.time
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.style
use e.ui.testing
use e.ui.widget

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn settle(h: *testing.Harness, root: widget.Node, start: i64) -> err {
    var step = 0i64
    while step < 6i64 {
        try testing.pump(h, root, time.Instant { nanos: start + step * 250000000i64 })
        step += 1i64
    }
    ret ok
}

fn tap_key(h: *testing.Harness, runtime: *widget.Runtime, key: widget.Key) -> bool {
    let (b, found) = widget.bounds_of(runtime, testing.by_key(h, key).element)
    if !found { ret false }
    ret testing.tap(h, b.x + b.width * 0.5, b.y + b.height * 0.5) == ok
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [2]table.Spec = zero
    spec[0usize] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 8usize)
    check(made_error == ok, 1)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 2)
    tables[0usize] = made
    let t = &tables[0usize]
    table.begin_load(t)
    var row = 0usize
    while row < 4usize {
        let (got, append_error) = table.append_row(t)
        check(append_error == ok && got == row, 3)
        check(table.set_str(t, 0usize, row, "Card") == ok, 4)
        table.set_i32(t, 1usize, row, i32(row) + 1i32)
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
    let (scratch_bytes, scratch_error) = mem.alloc[u8](a, 65536usize)
    check(scratch_error == ok, 9)
    var scratch = mem.arena_from(scratch_bytes)
    check(grp.refresh(&groupings[0usize], &scratch) == ok, 10)
    var specs: [2]dg.ColumnSpec = zero
    specs[0usize] = dg.ColumnSpec { title: "Name", width: 200.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    specs[1usize] = dg.ColumnSpec { title: "Qty", width: 120.0, column: 1usize, kind: dg.CellKind.Int, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    let (made_grid, grid_error) = dg.create(a, t, &groupings[0usize], specs[0..], dg.no_events(), 1000u64)
    check(grid_error == ok, 11)
    var grid = made_grid
    dg.set_look(&grid, gl.v3())
    dg.set_immediate_edit(&grid, true)
    dg.show_navigator(&grid, true)
    check(dg.enable_undo(&grid, a, 16usize) == ok, 12)

    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 20)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 21)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 4u32)
    check(renderer_error == ok, 22)
    var renderer = made_renderer
    let tokens = style.reference(.Light)
    let (fonts, fonts_error) = mem.alloc[shape.Font](a, 1usize)
    check(fonts_error == ok, 23)
    let (face, face_error) = fs.read_file(a, "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf", 4194304usize)
    check(face_error == ok, 24)
    fonts[0usize] = shape.Font { id: 7u32, data: face, face_index: 0u32 }
    check(scene.register_font(&renderer, fonts[0usize]) == ok, 25)
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 4096usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 16384usize })
    check(runtime_error == ok, 26)
    var runtime = made_runtime
    let theme = control.Theme { tokens: &tokens, fonts: fonts, language: "", runtime: &runtime }
    let (made_harness, harness_error) = testing.harness(a, &runtime, 600u32, 400u32, 1.0)
    check(harness_error == ok, 27)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 4194304usize)
    check(frame_error == ok, 28)
    var frame = mem.arena_from(frame_bytes)
    let k_undo = dg.navigator_key(&grid) + 10u64
    var now = 1000000000i64

    // nothing to take back: the arrow stands, a tap changes nothing
    let (root0, build0) = dg.build(&frame, &grid, &theme, 400.0)
    check(build0 == ok && settle(&harness, root0, now) == ok, 30)
    now += 2000000000i64
    check(testing.by_key(&harness, k_undo).count == 1usize, 31)
    check(tap_key(&harness, &runtime, k_undo), 32)
    check(table.get_i32(t, 1usize, 1usize) == 2i32, 33)

    // an edit, then a tap on the arrow takes it back and the history is empty again
    check(dg.begin_edit(&grid, 1usize, 1usize) == ok, 40)
    dg.copy_edit(&grid, "70")
    check(dg.commit_edit(&grid) == ok && table.get_i32(t, 1usize, 1usize) == 70i32 && dg.can_undo(&grid), 41)
    mem.reset(&frame, 0usize)
    let (root1, build1) = dg.build(&frame, &grid, &theme, 400.0)
    check(build1 == ok && settle(&harness, root1, now) == ok, 42)
    now += 2000000000i64
    check(tap_key(&harness, &runtime, k_undo), 43)
    check(table.get_i32(t, 1usize, 1usize) == 2i32 && !dg.can_undo(&grid) && dg.can_redo(&grid), 44)

    // v3's row indicator is the arrow on the current row and a pencil while one of its cells is edited
    grid.has_selection = true
    grid.selected_row = 1usize
    check(dg.indicator_glyph(&grid, 1usize) == 1u8 && dg.indicator_glyph(&grid, 2usize) == 0u8, 50)
    check(dg.begin_edit(&grid, 1usize, 1usize) == ok, 51)
    check(dg.indicator_glyph(&grid, 1usize) == 2u8 && dg.indicator_glyph(&grid, 2usize) == 0u8, 52)
    dg.copy_edit(&grid, "9")
    check(dg.commit_edit(&grid) == ok && dg.indicator_glyph(&grid, 1usize) == 1u8, 53)

    // v3's deck view: Tab moves a grey focus cell along the row and opens no editor
    let (_r0, _c0, has0) = dg.focus_cell(&grid)
    check(!has0, 60)
    dg.set_tab_focus(&grid, true)
    let (at_row, at_cell, has_cell) = dg.focus_cell(&grid)
    check(has_cell && at_row == 1usize && at_cell == 1usize, 61)
    check(dg.on_row_tab(mem.cast[*void](&grid)) == ok && !grid.editing, 62)
    let (_row2, cell2, has2) = dg.focus_cell(&grid)
    check(has2 && cell2 == 1usize, 63)
    // the first column is the one before Qty: Shift is not modelled, a fresh row starts at the first cell
    grid.selected_row = 2usize
    let (row3, cell3, has3) = dg.focus_cell(&grid)
    check(has3 && row3 == 2usize && cell3 == 1usize, 64)
    grid.rest_spec = 0usize
    check(dg.on_row_tab(mem.cast[*void](&grid)) == ok && !grid.editing, 65)
    let (_row4, cell4, _has4) = dg.focus_cell(&grid)
    check(cell4 == 1usize, 66)
    dg.set_tab_focus(&grid, false)

    // v3's spin box opens with its whole number selected, so the first digit typed replaces it
    dg.set_editor(&grid, 1usize, dg.EDITOR_SPIN)
    grid.selected_row = 1usize
    check(dg.begin_edit(&grid, 1usize, 1usize) == ok, 70)
    var spin_step = 0i64
    while spin_step < 4i64 {
        mem.reset(&frame, 0usize)
        let (spin_root, spin_build) = dg.build(&frame, &grid, &theme, 400.0)
        check(spin_build == ok && settle(&harness, spin_root, now + spin_step * 2000000000i64) == ok, 71)
        spin_step += 1i64
    }
    let spin_edit = testing.by_key(&harness, grid.key + dg.EDIT_KEY)
    check(spin_edit.count == 1usize, 72)
    let (sel_start, sel_end, sel_has) = widget.edit_selection(&runtime, spin_edit.element)
    check(sel_has && sel_start == 0usize && sel_end == grid.edit_len && grid.edit_len > 0usize, 73)
    os.exit(0)
    ret ok
}
