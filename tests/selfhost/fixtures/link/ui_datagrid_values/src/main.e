// The data grid's value list filter: the funnel on a header, its ticked list, search and Select All,
// `filter_nodes` joining it to the filter row and the Advanced Filter's conditions, and the saved
// layout. With a path, the grid with a list open is also written there as a PNG. Every check has its
// own exit code.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.fmt.png
use e.fs
use e.gfx.geometry
use e.gfx.image
use e.gfx.scene
use e.gpu
use e.io
use e.mem
use e.os
use e.str
use e.text.shape
use e.time
use e.ui.control
use e.ui.datagrid as dg
use e.ui.style
use e.ui.testing
use e.ui.widget

const GRID_KEY: u64 = 1000u64

type App = struct { rows: view.View, grid: *dg.Grid, grouping: *grp.Grouping, scratch: mem.Arena, calls: usize }

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

// The application's side: every filter change applies the grid's whole tree.
fn apply(app: *App) -> err {
    let mark = mem.mark(&app.scratch)
    let (nodes, nodes_error) = dg.filter_nodes(&app.scratch, app.grid)
    if nodes_error != ok { ret nodes_error }
    let applied = view.apply_filter(&app.rows, nodes, false, &app.scratch)
    if applied != ok { ret applied }
    let refreshed = grp.refresh(app.grouping, &app.scratch)
    mem.reset(&app.scratch, mark)
    ret refreshed
}

fn on_filter_changed(ctx: *void, spec: usize, text: str) -> err {
    let app = mem.cast[*App](ctx)
    app.calls += 1usize
    ret apply(app)
}

fn shown(app: *App) -> usize {
    check(apply(app) == ok, 2)
    ret view.len(&app.rows)
}

fn type_into(buffer: []u8, text: str) -> usize {
    mem.copy[u8](buffer, text)
    ret text.len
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
    let found = testing.by_key(h, key)
    if found.count == 0usize { ret false }
    let (b, placed) = widget.bounds_of(runtime, found.element)
    ret placed && testing.tap(h, b.x + b.width * 0.5, b.y + b.height * 0.5) == ok
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [5]table.Spec = zero
    spec[0usize] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "Colour", kind: table.Kind.Dict, heap_bytes: 256usize, dict_cap: 8usize }
    spec[2usize] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[3usize] = table.Spec { name: "Price", kind: table.Kind.F64, heap_bytes: 0usize, dict_cap: 0usize }
    spec[4usize] = table.Spec { name: "Ripe", kind: table.Kind.Bool, heap_bytes: 0usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 8usize)
    check(made_error == ok, 3)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 4)
    tables[0usize] = made
    let t = &tables[0usize]
    let names = [8]str{ "apple", "banana", "cherry", "Apple", "date", "", "fig", "grape" }
    let colours = [8]str{ "red", "yellow", "red", "green", "", "yellow", "red", "green" }
    let amounts = [8]i32{ 1i32, 2i32, 3i32, 1i32, 1i32, 0i32, 3i32, 2i32 }
    let prices = [8]f64{ 1.5f64, 0.25f64, 10.0f64, 1.5f64, 4.0f64, 2.0f64, 0.0f64, 0.25f64 }
    let ripe = [8]bool{ true, false, true, false, false, true, false, true }
    table.begin_load(t)
    var row = 0usize
    while row < 8usize {
        let (got, append_error) = table.append_row(t)
        check(append_error == ok && got == row, 5)
        check(table.set_str(t, 0usize, row, names[row]) == ok, 6)
        if row != 4usize { check(table.set_str(t, 1usize, row, colours[row]) == ok, 7) }
        if row != 5usize { table.set_i32(t, 2usize, row, amounts[row]) }
        if row != 6usize { table.set_f64(t, 3usize, row, prices[row]) }
        table.set_bool(t, 4usize, row, ripe[row])
        row += 1usize
    }
    table.end_load(t)

    let (apps, apps_error) = mem.alloc[App](a, 1usize)
    check(apps_error == ok, 8)
    let app = &apps[0usize]
    let (rows_view, view_error) = view.create(a, t)
    check(view_error == ok, 9)
    app.rows = rows_view
    app.calls = 0usize
    let (scratch_bytes, scratch_error) = mem.alloc[u8](a, 1048576usize)
    check(scratch_error == ok, 10)
    app.scratch = mem.arena_from(scratch_bytes)
    let (groupings, groupings_error) = mem.alloc[grp.Grouping](a, 1usize)
    check(groupings_error == ok, 11)
    let (grouping, grouping_error) = grp.create(a, &app.rows, 8usize)
    check(grouping_error == ok, 12)
    groupings[0usize] = grouping
    app.grouping = &groupings[0usize]

    let titles = [5]str{ "Name", "Colour", "Qty", "Price", "Ripe" }
    var specs: [5]dg.ColumnSpec = zero
    var c = 0usize
    while c < 5usize {
        specs[c] = dg.ColumnSpec { title: titles[c], width: 120.0, column: c, kind: dg.CellKind.Text, decimals: 2u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: true, editable: false, choice: false }
        c += 1usize
    }
    specs[2usize].kind = dg.CellKind.Int
    specs[3usize].kind = dg.CellKind.Currency
    specs[4usize].kind = dg.CellKind.Bool
    var events = dg.no_events()
    events.ctx = mem.cast[*void](app)
    events.filter_changed = on_filter_changed
    let (grids, grids_error) = mem.alloc[dg.Grid](a, 2usize)
    check(grids_error == ok, 13)
    let (made_grid, grid_error) = dg.create(a, t, &groupings[0usize], specs[0..], events, GRID_KEY)
    check(grid_error == ok, 14)
    grids[0usize] = made_grid
    let grid = &grids[0usize]
    app.grid = grid
    dg.show_value_filters(grid, true)

    // Nothing asked: no filter.
    let (none, none_error) = dg.filter_nodes(a, grid)
    check(none_error == ok && none.len == 0usize, 20)
    // Untick values, then blanks.
    check(dg.check_value(grid, 1usize, "red", false) == ok && app.calls == 1usize, 21)
    check(view.len(&app.rows) == 5usize, 22)
    check(dg.check_value(grid, 1usize, "", false) == ok && view.len(&app.rows) == 4usize, 23)
    // The filter row narrows the same view.
    grid.filter_ops[0usize] = 8u8
    grid.filter_lens[0usize] = type_into(grid.filter_text[0usize..], "an")
    check(shown(app) == 1usize, 24)
    // v3 (DevExpress): under the default "=", text holding a wildcard is matched as a pattern, other text literally
    grid.filter_ops[0usize] = 0u8
    grid.filter_lens[0usize] = type_into(grid.filter_text[0usize..], "*an*")
    check(shown(app) == 1usize, 40)
    grid.filter_lens[0usize] = type_into(grid.filter_text[0usize..], "an")
    check(shown(app) == 0usize, 41)
    grid.filter_ops[0usize] = 8u8
    grid.filter_lens[0usize] = 0usize
    // Select All cleared keeps no row; ticked values, and ticked blanks, bring theirs back.
    check(dg.select_all_values(a, grid, 1usize, false) == ok && view.len(&app.rows) == 0usize, 25)
    check(dg.check_value(grid, 1usize, "green", true) == ok && view.len(&app.rows) == 2usize, 26)
    check(dg.check_value(grid, 1usize, "", true) == ok && view.len(&app.rows) == 3usize, 27)
    check(dg.select_all_values(a, grid, 1usize, true) == ok && view.len(&app.rows) == 8usize, 28)
    check(!dg.value_filter_active(grid, 1usize), 29)

    // Numbers, their blanks, and a flag.
    check(dg.check_value(grid, 3usize, "1.5", false) == ok && view.len(&app.rows) == 6usize, 30)
    check(dg.check_value(grid, 3usize, "", false) == ok && view.len(&app.rows) == 5usize, 31)
    check(dg.select_all_values(a, grid, 2usize, false) == ok && dg.check_value(grid, 2usize, "2", true) == ok, 32)
    check(view.len(&app.rows) == 2usize, 33)
    check(dg.select_all_values(a, grid, 2usize, true) == ok && dg.select_all_values(a, grid, 3usize, true) == ok, 34)
    check(dg.check_value(grid, 4usize, "true", false) == ok && view.len(&app.rows) == 4usize, 35)
    check(dg.select_all_values(a, grid, 4usize, true) == ok, 36)

    // The Advanced Filter: begins with "app", or (more than 2 and green) in a nested group.
    grid.crit_count = 2usize
    grid.crit_group = 1u8
    grid.crit_spec[0usize] = 0usize
    grid.crit_op[0usize] = 6u8
    grid.crit_len[0usize] = type_into(grid.crit_text[0usize..], "app")
    grid.crit_spec[1usize] = 2usize
    grid.crit_op[1usize] = 3u8
    grid.crit_len[1usize] = type_into(grid.crit_text[dg.CRIT_TEXT..], "2")
    check(shown(app) == 4usize, 40)
    grid.crit_count = 3usize
    grid.crit_sub[1usize] = true
    grid.crit_sub[2usize] = true
    grid.crit_sub_group = 0u8
    grid.crit_spec[2usize] = 1usize
    grid.crit_op[2usize] = 0u8
    grid.crit_len[2usize] = type_into(grid.crit_text[2usize * dg.CRIT_TEXT..], "green")
    check(shown(app) == 2usize, 41)
    check(dg.check_value(grid, 1usize, "green", false) == ok && view.len(&app.rows) == 1usize, 42)
    // "Is any of" takes a list.
    grid.crit_count = 1usize
    grid.crit_sub[1usize] = false
    grid.crit_sub[2usize] = false
    grid.crit_spec[0usize] = 2usize
    grid.crit_op[0usize] = 10u8
    grid.crit_len[0usize] = type_into(grid.crit_text[0usize..], "2, 3")
    check(shown(app) == 3usize, 43)
    grid.crit_count = 0usize
    check(dg.select_all_values(a, grid, 1usize, true) == ok, 44)

    // Search narrows the list, and Select All then ticks only what it lists.
    dg.open_value_list(grid, 1usize)
    check(dg.list_values(a, grid, 1usize) == ok && grid.values.listed == 4usize, 50)
    grid.values.search_len = type_into(grid.values.search[0usize..], "RE")
    check(dg.list_values(a, grid, 1usize) == ok && grid.values.listed == 2usize, 51)
    check(dg.select_all_values(a, grid, 1usize, false) == ok && view.len(&app.rows) == 3usize, 52)
    // The filter panel's tick suspends the value lists with the filter row.
    grid.filter_off = true
    check(shown(app) == 8usize, 53)
    grid.filter_off = false

    // The layout keeps the lists, in either form, and another grid reads them back.
    check(dg.select_all_values(a, grid, 1usize, false) == ok, 60)
    grid.values.search_len = 0usize
    check(dg.select_all_values(a, grid, 2usize, false) == ok && dg.check_value(grid, 2usize, "1", true) == ok, 61)
    let (layout, layout_error) = dg.save_layout(a, grid)
    check(layout_error == ok && str.contains(layout, "\nvalues\tQty") && str.contains(layout, "\nvalue\tColour\tgreen"), 62)
    let before = shown(app)
    let (second_grid, second_error) = dg.create(a, t, &groupings[0usize], specs[0..], events, GRID_KEY + 100000u64)
    check(second_error == ok, 63)
    grids[1usize] = second_grid
    check(dg.load_layout(&grids[1usize], layout) == ok, 64)
    app.grid = &grids[1usize]
    check(shown(app) == before && before != 8usize, 65)
    app.grid = grid
    check(dg.select_all_values(a, grid, 1usize, true) == ok && dg.select_all_values(a, grid, 2usize, true) == ok, 66)

    // On screen: the funnel opens the list, a tick filters, Select All restores, Close closes.
    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 70)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 71)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 4u32)
    check(renderer_error == ok, 72)
    var renderer = made_renderer
    let tokens = style.reference(.Light)
    let (fonts, fonts_error) = mem.alloc[shape.Font](a, 1usize)
    check(fonts_error == ok, 73)
    let (face, face_error) = fs.read_file(a, "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf", 4194304usize)
    check(face_error == ok, 74)
    fonts[0usize] = shape.Font { id: 7u32, data: face, face_index: 0u32 }
    check(scene.register_font(&renderer, fonts[0usize]) == ok, 75)
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 4096usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 16384usize })
    check(runtime_error == ok, 76)
    var runtime = made_runtime
    let theme = control.Theme { tokens: &tokens, fonts: fonts, language: "", runtime: &runtime }
    let (made_harness, harness_error) = testing.harness(a, &runtime, 800u32, 600u32, 1.0)
    check(harness_error == ok, 77)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 8388608usize)
    check(frame_error == ok, 78)
    var frame = mem.arena_from(frame_bytes)
    var now = 1000000000i64

    check(apply(app) == ok, 79)
    grid.values.open = 0usize
    let (root1, root1_error) = dg.build(&frame, grid, &theme, 480.0)
    check(root1_error == ok && settle(&harness, root1, now) == ok, 80)
    let funnel = GRID_KEY + dg.VALUE_KEY + 2048u64 + 1u64
    let probe = testing.by_key(&harness, funnel)
    var funnels_seen = 0i32
    var key_at = 0u64
    while key_at < 8u64 {
        if testing.by_key(&harness, GRID_KEY + dg.VALUE_KEY + 2048u64 + key_at).count != 0usize { funnels_seen += 1i32 }
        key_at += 1u64
    }
    var heads_seen = 0i32
    key_at = 0u64
    while key_at < 12u64 {
        if testing.by_key(&harness, GRID_KEY + 1u64 + key_at).count != 0usize { heads_seen += 1i32 }
        key_at += 1u64
    }
    check(probe.count != 0usize, 100 + funnels_seen * 20 + heads_seen)
    let (probe_rect, probe_placed) = widget.bounds_of(&runtime, probe.element)
    check(probe_placed && probe_rect.width > 0.0, 181)
    check(tap_key(&harness, &runtime, funnel), 81)
    now += 2000000000i64
    mem.reset(&frame, 0usize)
    let (root2, root2_error) = dg.build(&frame, grid, &theme, 480.0)
    check(root2_error == ok && settle(&harness, root2, now) == ok, 82)
    // blanks, green, red, yellow
    check(grid.values.open == 2usize && grid.values.listed == 4usize, 182)
    check(testing.by_key(&harness, GRID_KEY + dg.VALUE_KEY + 19u64).count == 1usize, 184)
    let calls = app.calls
    check(tap_key(&harness, &runtime, GRID_KEY + dg.VALUE_KEY + 18u64), 84)
    check(app.calls == calls + 1usize && view.len(&app.rows) == 5usize, 85)
    now += 2000000000i64
    mem.reset(&frame, 0usize)
    let (root3, root3_error) = dg.build(&frame, grid, &theme, 480.0)
    check(root3_error == ok && settle(&harness, root3, now) == ok, 86)
    if args.len == 2usize {
        let (shot, shot_error) = testing.snapshot(&harness, a)
        check(shot_error == ok, 87)
        let (room, room_error) = mem.alloc[u8](a, 4194304usize)
        check(room_error == ok, 88)
        var state = io.SliceWriter { data: room, off: 0usize }
        var writer = io.slice_writer(&state)
        var options: png.EncodeOptions = zero
        let (view_of, view_of_error) = image.make_const(shot.pixels, shot.width, shot.height, shot.stride, shot.format, shot.alpha)
        check(view_of_error == ok && png.encode(&writer, view_of, options) == ok, 89)
        check(fs.write_file(a, args[1usize], room[0usize..state.off]) == ok, 90)
    }
    check(tap_key(&harness, &runtime, GRID_KEY + dg.VALUE_KEY + 2u64) && view.len(&app.rows) == 8usize, 91)
    check(tap_key(&harness, &runtime, GRID_KEY + dg.VALUE_KEY + 4u64) && grid.values.open == 0usize, 92)
    // v3's favourite column: a drop-down that picks one value, its recent picks listed first (DevExpress keeps no
    // recent list where values are ticked)
    dg.set_column_options(grid, 1usize, dg.COL_SINGLE_PICK)
    var step = 0usize
    while step < 4usize {
        now += 2000000000i64
        mem.reset(&frame, 0usize)
        let (closed, closed_error) = dg.build(&frame, grid, &theme, 480.0)
        check(closed_error == ok && settle(&harness, closed, now) == ok, 93)
        check(tap_key(&harness, &runtime, funnel), 94)
        now += 2000000000i64
        mem.reset(&frame, 0usize)
        let (open, open_error) = dg.build(&frame, grid, &theme, 480.0)
        check(open_error == ok && settle(&harness, open, now) == ok, 95)
        let recent = testing.by_key(&harness, GRID_KEY + dg.VALUE_KEY + 600u64).count + testing.by_key(&harness, GRID_KEY + dg.VALUE_KEY + 601u64).count
        if step == 0usize {
            // green alone
            check(recent == 0usize && tap_key(&harness, &runtime, GRID_KEY + dg.VALUE_KEY + 17u64), 96)
            check(grid.values.open == 0usize && view.len(&app.rows) == 2usize, 97)
        } else if step == 1usize {
            check(recent == 1usize && tap_key(&harness, &runtime, GRID_KEY + dg.VALUE_KEY + 18u64), 98)
            check(view.len(&app.rows) == 3usize, 99)
        } else if step == 2usize {
            // newest first: red, then green
            check(recent == 2usize && tap_key(&harness, &runtime, GRID_KEY + dg.VALUE_KEY + 601u64), 190)
            check(view.len(&app.rows) == 2usize, 191)
        } else {
            check(tap_key(&harness, &runtime, GRID_KEY + dg.VALUE_KEY + 2u64), 192)
            check(grid.values.open == 0usize && view.len(&app.rows) == 8usize, 193)
        }
        step += 1usize
    }
    let (first_recent, has_first) = dg.recent_value(grid, 1usize, 0usize)
    check(has_first && first_recent.len == 5usize, 194)
    // five are kept
    let more = [6]str{ "a", "b", "c", "d", "e", "f" }
    var k = 0usize
    while k < 6usize {
        check(dg.pick_value(grid, 1usize, more[k]) == ok, 195)
        k += 1usize
    }
    let (fifth, has_fifth) = dg.recent_value(grid, 1usize, 4usize)
    let (sixth, has_sixth) = dg.recent_value(grid, 1usize, 5usize)
    check(has_fifth && !has_sixth && fifth.len == 1usize && fifth[0usize] == 98u8, 196)
    ret ok
}
