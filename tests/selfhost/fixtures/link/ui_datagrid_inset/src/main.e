// P010: the first ink of a body cell's text stands where v3's does. v3 (recorded at 150 %, ledger
// docs/grid-parity.md) puts a text cell's first glyph pixel 6 physical px from the column line, 4 logical,
// for a left-aligned "C" (the Type column; the v3 font's glyph bearing is part of it). The fixture
// draws a name that starts with "C" in the measured look and reads the distance from the column's left
// edge to the first dark pixel; the grid's font differs, so the tolerance is one logical pixel.
// Every check has its own exit.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.fs
use e.gfx.image
use e.gfx.scene
use e.gpu
use e.mem
use e.os
use e.text.shape
use e.time
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.style
use e.ui.testing
use e.ui.widget

const W: usize = 600usize

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn px(x: f32, y: f32) -> usize {
    ret (usize(y) * W + usize(x)) * 4usize
}

fn settle(h: *testing.Harness, root: widget.Node, start: i64) -> err {
    var step = 0i64
    while step < 6i64 {
        try testing.pump(h, root, time.Instant { nanos: start + step * 250000000i64 })
        step += 1i64
    }
    ret ok
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [1]table.Spec = zero
    spec[0usize] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 4usize)
    check(made_error == ok, 1)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 2)
    tables[0usize] = made
    let t = &tables[0usize]
    table.begin_load(t)
    var row = 0usize
    while row < 3usize {
        let (got, append_error) = table.append_row(t)
        check(append_error == ok && got == row, 3)
        check(table.set_str(t, 0usize, row, "Creature - Zombie Knight") == ok, 4)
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
    var specs: [1]dg.ColumnSpec = zero
    specs[0usize] = dg.ColumnSpec { title: "Name", width: 200.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: false, choice: false }
    let (made_grid, grid_error) = dg.create(a, t, &groupings[0usize], specs[0..], dg.no_events(), 1000u64)
    check(grid_error == ok, 11)
    var grid = made_grid
    dg.set_look(&grid, gl.v3())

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
    let (made_harness, harness_error) = testing.harness(a, &runtime, 600u32, 300u32, 1.0)
    check(harness_error == ok, 27)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 4194304usize)
    check(frame_error == ok, 28)
    var frame = mem.arena_from(frame_bytes)
    let (root, build_error) = dg.build(&frame, &grid, &theme, 400.0)
    check(build_error == ok && settle(&harness, root, 1000000000i64) == ok, 29)
    let (shot, shot_error) = testing.snapshot(&harness, a)
    check(shot_error == ok, 30)
    let found = testing.by_key(&harness, dg.row_key(&grid, 0usize))
    check(found.count == 1usize, 31)
    let (bounds, placed) = widget.bounds_of(&runtime, found.element)
    check(placed, 32)

    // the first dark pixel of the cell's text, in logical pixels from the cell's left edge
    var ink_x: f32 = 0.0
    var inked = false
    while ink_x < 60.0 && !inked {
        var ink_y: f32 = 2.0
        while ink_y < 17.0 {
            let at = px(bounds.x + ink_x, bounds.y + ink_y)
            if shot.pixels[at] < 150u8 && shot.pixels[at + 1usize] < 150u8 && shot.pixels[at + 2usize] < 150u8 { inked = true }
            ink_y += 1.0
        }
        if !inked { ink_x += 1.0 }
    }
    check(inked, 40)
    check(ink_x >= 3.0 && ink_x <= 5.0, 41)
    os.exit(0)
    ret ok
}
