// The data grid hosts one application window through a hook (G014): the grid keeps no knowledge of what the
// window shows. An unrelated window (a 300 x 200 box with one tappable region) is built through the hook, a tap
// on it reaches the application's tap handler with its kind and value, and the handler's answer closes it.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.fs
use e.gfx.geometry
use e.gfx.scene
use e.gpu
use e.mem
use e.os
use e.text.shape
use e.time
use e.ui.control
use e.ui.datagrid as dg
use e.ui.style
use e.ui.testing
use e.ui.widget

type Probe = struct { opened: u8, kind: u8, value: usize, taps: usize }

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

fn one(a: *mem.Arena, node: widget.Node) -> []widget.Node {
    let (nodes, nodes_error) = mem.alloc[widget.Node](a, 1usize)
    if nodes_error != ok { ret zero }
    nodes[0usize] = node
    ret nodes[0usize..1usize]
}

fn ignore_gesture(ctx: *void, g: widget.Gesture) -> err { ret ok }

fn app_panel(ctx: *void, a: *mem.Arena, grid: *dg.Grid, which: u8) -> (widget.Node, err) {
    let probe = mem.cast[*Probe](ctx)
    probe.opened = which
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 1usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    taps[0usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 77usize }
    let inner = widget.region(grid.key + dg.MENU_KEY + 900001u64, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&taps[0usize]), invoke: dg.on_design_tap }, gestures: 1u8, enabled: true, focusable: false }, control.sized_style(300.0, 200.0), zero)
    ret (widget.region(grid.key + dg.MENU_KEY + 900000u64, widget.Region { gesture: widget.GestureAction { ctx: nil, invoke: ignore_gesture }, gestures: 0u8, enabled: true, focusable: false }, control.sized_style(300.0, 200.0), one(a, inner)), ok)
}

fn app_tap(ctx: *void, grid: *dg.Grid, kind: u8, value: usize) -> bool {
    let probe = mem.cast[*Probe](ctx)
    probe.kind = kind
    probe.value = value
    probe.taps += 1usize
    ret true
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [1]table.Spec = zero
    spec[0usize] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 8usize)
    check(made_error == ok, 1)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 2)
    tables[0usize] = made
    let t = &tables[0usize]
    table.begin_load(t)
    let (got, append_error) = table.append_row(t)
    check(append_error == ok && got == 0usize, 3)
    check(table.set_str(t, 0usize, 0usize, "Card") == ok, 4)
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
    var specs: [1]dg.ColumnSpec = zero
    specs[0usize] = dg.ColumnSpec { title: "Name", width: 200.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: false, choice: false }
    let (made_grid, grid_error) = dg.create(a, t, &groupings[0usize], specs[0..], dg.no_events(), 1000u64)
    check(grid_error == ok, 11)
    var grid = made_grid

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
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 8192usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 32768usize })
    check(runtime_error == ok, 26)
    var runtime = made_runtime
    let theme = control.Theme { tokens: &tokens, fonts: fonts, language: "", runtime: &runtime }
    let (made_harness, harness_error) = testing.harness(a, &runtime, 1300u32, 900u32, 1.0)
    check(harness_error == ok, 27)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 8388608usize)
    check(frame_error == ok, 28)
    var frame = mem.arena_from(frame_bytes)

    let (probes, probes_error) = mem.alloc[Probe](a, 1usize)
    check(probes_error == ok, 29)
    probes[0usize] = Probe { opened: 0u8, kind: 0u8, value: 0usize, taps: 0usize }
    grid.app_panel = app_panel
    grid.app_tap = app_tap
    grid.app_ctx = mem.cast[*void](&probes[0usize])

    var now = 1000000000i64
    let k_box = grid.key + dg.MENU_KEY + 900001u64
    // closed: the grid builds none of it
    mem.reset(&frame, 0usize)
    let (root0, build0) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build0 == ok && settle(&harness, root0, now) == ok, 30)
    now += 2000000000i64
    check(testing.by_key(&harness, k_box).count == 0usize && probes[0usize].opened == 0u8, 31)

    // opened with a window number of the application's own: the hook builds it
    dg.show_app_window(&grid, 9u8)
    mem.reset(&frame, 0usize)
    let (root1, build1) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build1 == ok && settle(&harness, root1, now) == ok, 32)
    now += 2000000000i64
    check(testing.by_key(&harness, k_box).count == 1usize, 33)
    check(probes[0usize].opened == 9u8 && grid.app_open == 9u8, 34)

    // a tap on it reaches the application's handler with the kind and value the window set
    let (box, found) = widget.bounds_of(&runtime, testing.by_key(&harness, k_box).element)
    check(found, 35)
    check(testing.tap(&harness, box.x + 20.0, box.y + 20.0) == ok, 36)
    check(probes[0usize].taps == 1usize && probes[0usize].kind == 22u8 && probes[0usize].value == 77usize, 37)

    // the handler said close: the window is gone and the grid forgot it
    check(grid.app_open == 0u8 && !grid.wiz_open, 38)
    mem.reset(&frame, 0usize)
    let (root2, build2) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build2 == ok && settle(&harness, root2, now) == ok, 39)
    check(testing.by_key(&harness, k_box).count == 0usize, 40)
    ret ok
}
