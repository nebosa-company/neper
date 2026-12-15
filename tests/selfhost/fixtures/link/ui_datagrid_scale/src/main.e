// The data grid at the card pool's scale: 150,000 rows x 12 columns sorted by name, one frame of
// about 60 visible rows built at the top, the middle and the end of the view. Each frame must hold
// the row the offset names (found by its key after one settle); the times print as
// `bench frame_<where> <build us> <build+pump us>` for docs/grid.md section 6.3.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.fs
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

const ROWS: usize = 150000usize
const COLS: usize = 12usize

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn now() -> time.Instant {
    let (s, e) = time.monotonic()
    ret s
}

fn micros(t: time.Instant) -> i64 {
    ret time.as_nanos(time.since(t)) / 1000i64
}

fn next(state: *u64) -> u64 {
    *state = *state *% 6364136223846793005u64 +% 1442695040888963407u64
    ret *state >> 33u64
}

fn note(name: str, a: i64, b: i64) {
    var line: [96]u8 = zero
    var out = mem.arena_from(line[0..])
    let (builder, builder_error) = str.builder(&out, 90usize)
    if builder_error != ok { ret }
    var sb = builder
    let _p1 = str.push(&sb, "bench ")
    let _p2 = str.push(&sb, name)
    let _p3 = str.push(&sb, " ")
    let _p4 = str.push_i64(&sb, a)
    let _p5 = str.push(&sb, " ")
    let _p6 = str.push_i64(&sb, b)
    let _p7 = str.push(&sb, " us\n")
    let _p8 = io.print(str.done(&sb))
}

fn word(a: *mem.Arena, prefix: str, n: usize) -> str {
    let (b, b_error) = str.builder(a, 40usize)
    check(b_error == ok, 90)
    var sb = b
    let _x = str.push(&sb, prefix)
    let _y = str.push_usize(&sb, n)
    ret str.done(&sb)
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [12]table.Spec = zero
    spec[0usize] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 4194304usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "Cost", kind: table.Kind.Dict, heap_bytes: 16384usize, dict_cap: 1024usize }
    spec[2usize] = table.Spec { name: "CMC", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[3usize] = table.Spec { name: "Type", kind: table.Kind.Dict, heap_bytes: 131072usize, dict_cap: 4096usize }
    spec[4usize] = table.Spec { name: "Edition", kind: table.Kind.Dict, heap_bytes: 65536usize, dict_cap: 1024usize }
    spec[5usize] = table.Spec { name: "Rarity", kind: table.Kind.Dict, heap_bytes: 256usize, dict_cap: 8usize }
    spec[6usize] = table.Spec { name: "Color", kind: table.Kind.Dict, heap_bytes: 1024usize, dict_cap: 64usize }
    spec[7usize] = table.Spec { name: "Power", kind: table.Kind.Dict, heap_bytes: 512usize, dict_cap: 32usize }
    spec[8usize] = table.Spec { name: "Artist", kind: table.Kind.Dict, heap_bytes: 32768usize, dict_cap: 1024usize }
    spec[9usize] = table.Spec { name: "Price", kind: table.Kind.F64, heap_bytes: 0usize, dict_cap: 0usize }
    spec[10usize] = table.Spec { name: "Foil", kind: table.Kind.Bool, heap_bytes: 0usize, dict_cap: 0usize }
    spec[11usize] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], ROWS)
    check(made_error == ok, 1)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 2)
    tables[0usize] = made
    let t = &tables[0usize]
    let (word_bytes, word_error) = mem.alloc[u8](a, 4096usize)
    check(word_error == ok, 3)
    var words = mem.arena_from(word_bytes)
    table.begin_load(t)
    var state = 88172645463325252u64
    var row = 0usize
    while row < ROWS {
        let (got, append_error) = table.append_row(t)
        check(append_error == ok && got == row, 4)
        mem.reset(&words, 0usize)
        check(table.set_str(t, 0usize, row, word(&words, "Card ", (row / 2usize) * 7usize % 60000usize)) == ok, 5)
        check(table.set_str(t, 1usize, row, word(&words, "C", usize(next(&state) % 800u64))) == ok, 6)
        table.set_i32(t, 2usize, row, i32(next(&state) % 13u64))
        check(table.set_str(t, 3usize, row, word(&words, "Creature - Kind ", usize(next(&state) % 1500u64))) == ok, 7)
        check(table.set_str(t, 4usize, row, word(&words, "E", usize(next(&state) % 1000u64))) == ok, 8)
        check(table.set_str(t, 5usize, row, word(&words, "R", usize(next(&state) % 7u64))) == ok, 9)
        check(table.set_str(t, 6usize, row, word(&words, "", usize(next(&state) % 32u64))) == ok, 10)
        check(table.set_str(t, 7usize, row, word(&words, "", usize(next(&state) % 20u64))) == ok, 11)
        check(table.set_str(t, 8usize, row, word(&words, "Artist ", usize(next(&state) % 900u64))) == ok, 12)
        table.set_f64(t, 9usize, row, f64(next(&state) % 5000u64) / 100.0f64)
        table.set_bool(t, 10usize, row, next(&state) % 5u64 == 0u64)
        table.set_i32(t, 11usize, row, i32(next(&state) % 4u64))
        row += 1usize
    }
    table.end_load(t)

    let (rows_view, view_error) = view.create(a, t)
    check(view_error == ok, 13)
    let (views, views_error) = mem.alloc[view.View](a, 1usize)
    check(views_error == ok, 14)
    views[0usize] = rows_view
    let v = &views[0usize]
    view.set_workers(v, 4usize)
    let (scratch_bytes, scratch_error) = mem.alloc[u8](a, 134217728usize)
    check(scratch_error == ok, 15)
    var scratch = mem.arena_from(scratch_bytes)
    var keys: [1]view.Key = zero
    keys[0usize] = view.column_key(0usize, false, true)
    check(view.apply_sort(v, keys[0usize..1usize], &scratch) == ok, 16)
    let (groupings, groupings_error) = mem.alloc[grp.Grouping](a, 1usize)
    check(groupings_error == ok, 17)
    let (grouping, grouping_error) = grp.create(a, v, 8usize)
    check(grouping_error == ok, 18)
    groupings[0usize] = grouping
    check(grp.refresh(&groupings[0usize], &scratch) == ok, 19)
    check(grp.visible_len(&groupings[0usize]) == ROWS, 20)

    var specs: [12]dg.ColumnSpec = zero
    var c = 0usize
    while c < COLS {
        specs[c] = dg.ColumnSpec { title: spec[c].name, width: 110.0, column: c, kind: dg.CellKind.Text, decimals: 2u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: true, editable: false, choice: false }
        c += 1usize
    }
    specs[2usize].kind = dg.CellKind.Int
    specs[9usize].kind = dg.CellKind.Currency
    specs[10usize].kind = dg.CellKind.Bool
    specs[11usize].kind = dg.CellKind.Int
    let (grids, grids_error) = mem.alloc[dg.Grid](a, 1usize)
    check(grids_error == ok, 21)
    let (made_grid, grid_error) = dg.create(a, t, &groupings[0usize], specs[0..], dg.no_events(), 1000u64)
    check(grid_error == ok, 22)
    grids[0usize] = made_grid
    let grid = &grids[0usize]

    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 30)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 31)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 4u32)
    check(renderer_error == ok, 32)
    var renderer = made_renderer
    let tokens = style.reference(.Light)
    let (fonts, fonts_error) = mem.alloc[shape.Font](a, 1usize)
    check(fonts_error == ok, 33)
    let (face, face_error) = fs.read_file(a, "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf", 4194304usize)
    check(face_error == ok, 34)
    fonts[0usize] = shape.Font { id: 7u32, data: face, face_index: 0u32 }
    check(scene.register_font(&renderer, fonts[0usize]) == ok, 35)
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 16384usize, max_states: 512usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 65536usize })
    check(runtime_error == ok, 36)
    var runtime = made_runtime
    let theme = control.Theme { tokens: &tokens, fonts: fonts, language: "", runtime: &runtime }
    let (made_harness, harness_error) = testing.harness(a, &runtime, 1500u32, 1500u32, 1.0)
    check(harness_error == ok, 37)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 33554432usize)
    check(frame_error == ok, 38)
    var frame = mem.arena_from(frame_bytes)

    var where = 0usize
    while where < 3usize {
        var offset = 0usize
        if where == 1usize { offset = ROWS / 2usize }
        if where == 2usize { offset = ROWS - 70usize }
        var build_us = 0i64
        var total_us = 0i64
        var run = 0usize
        while run < 3usize {
            mem.reset(&frame, 0usize)
            grid.offset = f32(offset) * grid.row_height
            let started = now()
            let (root, build_error) = dg.build(&frame, grid, &theme, 1500.0)
            let built = micros(started)
            check(build_error == ok, 40)
            check(testing.pump(&harness, root, time.Instant { nanos: 1000000000i64 + i64(run) * 250000000i64 }) == ok, 41)
            let both = micros(started)
            if run == 0usize || built < build_us { build_us = built }
            if run == 0usize || both < total_us { total_us = both }
            run += 1usize
        }
        check(grid.page_rows >= 40usize, 42)
        let first = grp.visible_row(&groupings[0usize], offset)
        check(testing.by_key(&harness, dg.row_key(grid, first)).count == 1usize, 43)
        var label = "frame_top"
        if where == 1usize { label = "frame_middle" }
        if where == 2usize { label = "frame_end" }
        note(label, build_us, total_us)
        where += 1usize
    }
    note("frame_rows", i64(grid.page_rows), 0i64)
    os.exit(0)
    ret ok
}
