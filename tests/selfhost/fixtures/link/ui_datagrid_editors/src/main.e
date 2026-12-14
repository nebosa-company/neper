// The data grid's picture drop-down, date and masked cell editors: what they write, that they commit
// and cancel like the other editors, and picking on screen. With a path, the grid with the picture
// list open and with the calendar open are written there as `<path>-pictures.png` and
// `<path>-date.png`. Every check has its own exit code.
use e.data.table as table
use e.data.tableview as view
use e.data.tablegroup as grp
use e.fmt.png
use e.fs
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
use e.ui.input
use e.ui.style
use e.ui.testing
use e.ui.widget

const GRID_KEY: u64 = 1000u64

type App = struct { changes: usize }

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn on_value_changed(ctx: *void, row: usize, spec: usize, old: str, new: str) -> err {
    let app = mem.cast[*App](ctx)
    app.changes += 1usize
    ret ok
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

fn masked(mask: str, typed: str, want: str, complete: bool) -> bool {
    var room: [64]u8 = zero
    let (n, full) = dg.mask_fill(mask, typed, room[0..])
    ret full == complete && same(room[0usize..n], want)
}

fn settle(h: *testing.Harness, root: widget.Node, start: i64) -> err {
    var step = 0i64
    while step < 6i64 {
        try testing.pump(h, root, time.Instant { nanos: start + step * 250000000i64 })
        step += 1i64
    }
    ret ok
}

fn tap_text(h: *testing.Harness, runtime: *widget.Runtime, text: str) -> bool {
    let found = testing.by_text(h, text)
    if found.count == 0usize { ret false }
    let (b, placed) = widget.bounds_of(runtime, found.element)
    ret placed && testing.tap(h, b.x + b.width * 0.5, b.y + b.height * 0.5) == ok
}

fn save(a: *mem.Arena, h: *testing.Harness, prefix: str, suffix: str) -> bool {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret false }
    let (view_of, view_error) = image.make_const(shot.pixels, shot.width, shot.height, shot.stride, shot.format, shot.alpha)
    if view_error != ok { ret false }
    let (room, room_error) = mem.alloc[u8](a, 4194304usize)
    if room_error != ok { ret false }
    var state = io.SliceWriter { data: room, off: 0usize }
    var writer = io.slice_writer(&state)
    var options: png.EncodeOptions = zero
    if png.encode(&writer, view_of, options) != ok { ret false }
    let (path, path_error) = mem.alloc[u8](a, prefix.len + suffix.len)
    if path_error != ok { ret false }
    mem.copy[u8](path, prefix)
    mem.copy[u8](path[prefix.len..], suffix)
    ret fs.write_file(a, path, room[0usize..state.off]) == ok
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [5]table.Spec = zero
    spec[0usize] = table.Spec { name: "Task", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "State", kind: table.Kind.Dict, heap_bytes: 256usize, dict_cap: 8usize }
    spec[2usize] = table.Spec { name: "Due", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    spec[3usize] = table.Spec { name: "Code", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    spec[4usize] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 4usize)
    check(made_error == ok, 1)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 2)
    tables[0usize] = made
    let t = &tables[0usize]
    let tasks = [4]str{ "Paint", "Sand", "Ship", "Test" }
    table.begin_load(t)
    var row = 0usize
    while row < 4usize {
        let (got, append_error) = table.append_row(t)
        check(append_error == ok && got == row, 3)
        check(table.set_str(t, 0usize, row, tasks[row]) == ok, 4)
        check(table.set_str(t, 1usize, row, "Open") == ok, 5)
        table.set_i32(t, 4usize, row, i32(row))
        row += 1usize
    }
    table.end_load(t)

    let (rows_view, view_error) = view.create(a, t)
    check(view_error == ok, 6)
    let (views, views_error) = mem.alloc[view.View](a, 1usize)
    check(views_error == ok, 7)
    views[0usize] = rows_view
    let (grouping, grouping_error) = grp.create(a, &views[0usize], 8usize)
    check(grouping_error == ok, 8)
    let (groupings, groupings_error) = mem.alloc[grp.Grouping](a, 1usize)
    check(groupings_error == ok, 9)
    groupings[0usize] = grouping
    let (scratch_bytes, scratch_error) = mem.alloc[u8](a, 65536usize)
    check(scratch_error == ok, 10)
    var scratch = mem.arena_from(scratch_bytes)
    check(grp.refresh(&groupings[0usize], &scratch) == ok, 11)

    let titles = [5]str{ "Task", "State", "Due", "Code", "Qty" }
    var specs: [5]dg.ColumnSpec = zero
    var c = 0usize
    while c < 5usize {
        specs[c] = dg.ColumnSpec { title: titles[c], width: 160.0, column: c, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
        c += 1usize
    }
    specs[4usize].width = 60.0
    specs[4usize].kind = dg.CellKind.Int
    let (apps, apps_error) = mem.alloc[App](a, 1usize)
    check(apps_error == ok, 12)
    apps[0usize].changes = 0usize
    let app = &apps[0usize]
    var events = dg.no_events()
    events.ctx = mem.cast[*void](app)
    events.value_changed = on_value_changed
    let (grids, grids_error) = mem.alloc[dg.Grid](a, 1usize)
    check(grids_error == ok, 13)
    let (made_grid, grid_error) = dg.create(a, t, &groupings[0usize], specs[0..], events, GRID_KEY)
    check(grid_error == ok, 14)
    grids[0usize] = made_grid
    let grid = &grids[0usize]
    let me = mem.cast[*void](grid)

    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 20)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 21)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 8u32)
    check(renderer_error == ok, 22)
    var renderer = made_renderer
    // one dot of colour for each choice
    var textures: [3]scene.TextureId = zero
    var k = 0usize
    while k < 3usize {
        let (pixels, pixels_error) = mem.alloc[u8](a, 64usize)
        check(pixels_error == ok, 23)
        var p = 0usize
        while p < 16usize {
            pixels[4usize * p] = 0u8
            pixels[4usize * p + 1usize] = 0u8
            pixels[4usize * p + 2usize] = 0u8
            pixels[4usize * p + k] = 200u8
            pixels[4usize * p + 3usize] = 255u8
            p += 1usize
        }
        let (dot, dot_error) = image.make_const(pixels, 4u32, 4u32, 16usize, .Rgba8, .Straight)
        check(dot_error == ok, 24)
        let (texture, texture_error) = scene.upload_image(&renderer, dot)
        check(texture_error == ok, 25)
        textures[k] = texture
        k += 1usize
    }
    let states = [3]str{ "Blocked", "Done", "Waiting" }

    // Text columns only.
    check(dg.set_date_editor(grid, 4usize, time.Date { year: 2026i32, month: 3u8, day: 1u8 }) == dg.NotEditable, 30)
    check(dg.set_picture_editor(grid, 1usize, states[0..], textures[0usize..2usize]) == dg.NotEditable, 31)
    check(dg.set_picture_editor(grid, 1usize, states[0..], textures[0..]) == ok, 32)
    check(dg.set_date_editor(grid, 2usize, time.Date { year: 2026i32, month: 3u8, day: 1u8 }) == ok, 33)
    check(dg.set_mask_editor(grid, 3usize, "(000) LL") == ok, 34)

    // The mask: its own characters write themselves, the wrong ones are dropped.
    check(masked("(000) LL", "12", "(12", false), 40)
    check(masked("(000) LL", "123ab", "(123) ab", true), 41)
    check(masked("(000) LL", "1x2", "(12", false), 42)
    check(masked("(000) LL", "(123) a", "(123) a", false), 43)
    check(masked("00%", "12", "12", true), 44)

    // A part-filled mask keeps the editor open; a filled one commits; Escape's path leaves the cell.
    check(dg.begin_edit(grid, 0usize, 3usize) == ok, 50)
    check(dg.on_edit_change(me, "12") == ok && dg.commit_edit(grid) == ok && grid.editing && grid.edit_invalid, 51)
    check(dg.on_edit_change(me, "123ab") == ok && dg.commit_edit(grid) == ok && !grid.editing, 52)
    check(same(table.get_str(t, 3usize, 0usize), "(123) ab") && app.changes == 1usize, 53)
    check(dg.begin_edit(grid, 0usize, 3usize) == ok && dg.on_edit_change(me, "999zz") == ok, 54)
    dg.cancel_edit(grid)
    check(!grid.editing && same(table.get_str(t, 3usize, 0usize), "(123) ab") && app.changes == 1usize, 55)
    check(dg.set_mask_editor(grid, 3usize, "00%") == ok && dg.begin_edit(grid, 1usize, 3usize) == ok, 56)
    check(dg.on_edit_change(me, "45") == ok && dg.commit_edit(grid) == ok && same(table.get_str(t, 3usize, 1usize), "45%"), 57)

    let tokens = style.reference(.Light)
    let (fonts, fonts_error) = mem.alloc[shape.Font](a, 1usize)
    check(fonts_error == ok, 60)
    let (face, face_error) = fs.read_file(a, "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf", 4194304usize)
    check(face_error == ok, 61)
    fonts[0usize] = shape.Font { id: 7u32, data: face, face_index: 0u32 }
    check(scene.register_font(&renderer, fonts[0usize]) == ok, 62)
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 4096usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 16384usize })
    check(runtime_error == ok, 63)
    var runtime = made_runtime
    let theme = control.Theme { tokens: &tokens, fonts: fonts, language: "", runtime: &runtime }
    let (made_harness, harness_error) = testing.harness(a, &runtime, 720u32, 520u32, 1.0)
    check(harness_error == ok, 64)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 8388608usize)
    check(frame_error == ok, 65)
    var frame = mem.arena_from(frame_bytes)
    var now = 1000000000i64

    // The drop-down opens with the editor and a pick commits.
    check(dg.begin_edit(grid, 1usize, 1usize) == ok && grid.select_open, 70)
    let (root1, root1_error) = dg.build(&frame, grid, &theme, 520.0)
    check(root1_error == ok && settle(&harness, root1, now) == ok, 71)
    check(testing.by_text(&harness, "Waiting").count != 0usize, 72)
    if args.len == 2usize { check(save(a, &harness, args[1usize], "-pictures.png"), 73) }
    check(tap_text(&harness, &runtime, "Waiting"), 74)
    check(!grid.editing && same(table.get_str(t, 1usize, 1usize), "Waiting") && app.changes == 3usize, 75)

    // Escape cancels it.
    check(dg.begin_edit(grid, 2usize, 1usize) == ok, 80)
    now += 2000000000i64
    mem.reset(&frame, 0usize)
    let (root2, root2_error) = dg.build(&frame, grid, &theme, 520.0)
    check(root2_error == ok && settle(&harness, root2, now) == ok, 81)
    var plain: input.Modifiers = zero
    check(testing.press_key(&harness, 27u32, plain) == ok && !grid.editing, 82)
    check(same(table.get_str(t, 1usize, 2usize), "Open") && app.changes == 3usize, 83)

    // The calendar opens on today's month for an empty cell, and a day commits it as text.
    check(dg.begin_edit(grid, 2usize, 2usize) == ok && grid.select_open && grid.date_shown.month == 3u8, 90)
    now += 2000000000i64
    mem.reset(&frame, 0usize)
    let (root3, root3_error) = dg.build(&frame, grid, &theme, 520.0)
    check(root3_error == ok && settle(&harness, root3, now) == ok, 91)
    if args.len == 2usize { check(save(a, &harness, args[1usize], "-date.png"), 92) }
    check(tap_text(&harness, &runtime, "17"), 93)
    check(!grid.editing && same(table.get_str(t, 2usize, 2usize), "2026-03-17") && app.changes == 4usize, 94)
    // Editing it again opens on the cell's month.
    check(dg.begin_edit(grid, 2usize, 2usize) == ok && grid.date_shown.month == 3u8, 95)
    dg.cancel_edit(grid)
    ret ok
}
