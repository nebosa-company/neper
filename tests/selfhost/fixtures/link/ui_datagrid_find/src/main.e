// The data grid's find panel: a query box above the grid (words, "phrases", -exclusion, column:word) that
// counts the visible rows it matches, steps to the next and previous match with wrapping, and paints the
// matched text of every cell with a highlight. A query that names no column, or an empty one, matches
// nothing and paints nothing. Every check has its own exit code.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.fmt.png
use e.fs
use e.io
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

// how many pixels of the box are the highlight colour (#FFE08A)
fn marked(shot: image.Image, x: f32, y: f32, width: f32, height: f32) -> usize {
    var count = 0usize
    var iy = y
    while iy < y + height {
        var ix = x
        while ix < x + width {
            let at = px(ix, iy)
            if shot.pixels[at] == 255u8 && shot.pixels[at + 1usize] == 224u8 && shot.pixels[at + 2usize] == 138u8 { count += 1usize }
            ix += 1.0
        }
        iy += 1.0
    }
    ret count
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [2]table.Spec = zero
    spec[0usize] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "Type", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 8usize)
    check(made_error == ok, 1)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 2)
    tables[0usize] = made
    let t = &tables[0usize]
    let names = [6]str{ "Zombie Knight", "Goblin Chief", "Knight of Dawn", "Elf Scout", "Wall of Fire", "Lava Knight" }
    let types = [6]str{ "Creature - Zombie", "Creature - Goblin", "Creature - Human", "Creature - Elf", "Instant", "Creature - Elemental" }
    table.begin_load(t)
    var row = 0usize
    while row < 6usize {
        let (got, append_error) = table.append_row(t)
        check(append_error == ok && got == row, 3)
        check(table.set_str(t, 0usize, row, names[row]) == ok && table.set_str(t, 1usize, row, types[row]) == ok, 4)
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
    specs[0usize] = dg.ColumnSpec { title: "Name", width: 200.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: false, choice: false }
    specs[1usize] = dg.ColumnSpec { title: "Type", width: 200.0, column: 1usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: false, choice: false }
    let (made_grid, grid_error) = dg.create(a, t, &groupings[0usize], specs[0..], dg.no_events(), 1000u64)
    if grid_error != ok { os.exit(11) }
    var grid = made_grid

    // nothing is shown, counted or marked before the panel is opened
    check(!dg.find_shown(&grid) && dg.find_count(&grid) == 0usize, 12)
    dg.show_find_panel(&grid, true)
    check(dg.find_shown(&grid) && dg.find_count(&grid) == 0usize, 13)

    // words are ANDed across the columns; the count is the visible data rows
    check(dg.set_find_query(&grid, "knight") == ok && dg.find_count(&grid) == 3usize, 20)
    check(dg.set_find_query(&grid, "creature -knight") == ok && dg.find_count(&grid) == 2usize, 21)
    check(dg.set_find_query(&grid, "knight -zombie") == ok && dg.find_count(&grid) == 2usize, 22)
    check(dg.set_find_query(&grid, "type:instant") == ok && dg.find_count(&grid) == 1usize, 23)
    check(dg.set_find_query(&grid, "\"of dawn\"") == ok && dg.find_count(&grid) == 1usize, 24)
    check(dg.set_find_query(&grid, "KNIGHT") == ok && dg.find_count(&grid) == 3usize, 25)
    check(dg.set_find_query(&grid, "") == ok && dg.find_count(&grid) == 0usize, 26)
    check(dg.set_find_query(&grid, "nowhere:x") == ok && dg.find_count(&grid) == 0usize, 27)
    check(dg.set_find_query(&grid, "dragon") == ok && dg.find_count(&grid) == 0usize, 28)

    // next and previous step through the matches in the display order and wrap
    check(dg.set_find_query(&grid, "knight") == ok, 30)
    check(dg.find_next(&grid, true) == ok && grid.has_selection && grid.selected_row == 0usize, 31)
    check(dg.find_next(&grid, true) == ok && grid.selected_row == 2usize, 32)
    check(dg.find_next(&grid, true) == ok && grid.selected_row == 5usize, 33)
    check(dg.find_next(&grid, true) == ok && grid.selected_row == 0usize, 34)
    check(dg.find_next(&grid, false) == ok && grid.selected_row == 5usize, 35)
    check(dg.find_next(&grid, false) == ok && grid.selected_row == 2usize, 36)
    // a query with no match leaves the selection where it is
    check(dg.set_find_query(&grid, "dragon") == ok && dg.find_next(&grid, true) == ok && grid.selected_row == 2usize, 37)
    // closing the panel forgets the query
    dg.show_find_panel(&grid, false)
    check(!dg.find_shown(&grid) && dg.find_count(&grid) == 0usize && dg.find_query(&grid).len == 0usize, 38)

    // painted: the matched text of a cell is the highlight colour behind the glyphs, other cells are not
    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 40)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 41)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 4u32)
    check(renderer_error == ok, 42)
    var renderer = made_renderer
    let tokens = style.reference(.Light)
    let (fonts, fonts_error) = mem.alloc[shape.Font](a, 1usize)
    check(fonts_error == ok, 43)
    let (face, face_error) = fs.read_file(a, "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf", 4194304usize)
    check(face_error == ok, 44)
    fonts[0usize] = shape.Font { id: 7u32, data: face, face_index: 0u32 }
    check(scene.register_font(&renderer, fonts[0usize]) == ok, 45)
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 4096usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 16384usize })
    check(runtime_error == ok, 46)
    var runtime = made_runtime
    let theme = control.Theme { tokens: &tokens, fonts: fonts, language: "", runtime: &runtime }
    let (made_harness, harness_error) = testing.harness(a, &runtime, 600u32, 400u32, 1.0)
    check(harness_error == ok, 47)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 4194304usize)
    check(frame_error == ok, 48)
    var frame = mem.arena_from(frame_bytes)

    let (plain_root, plain_error) = dg.build(&frame, &grid, &theme, 400.0)
    check(plain_error == ok && settle(&harness, plain_root, 1000000000i64) == ok, 50)
    check(testing.by_key(&harness, dg.find_key(&grid)).count == 0usize, 51)
    let (plain_shot, plain_shot_error) = testing.snapshot(&harness, a)
    check(plain_shot_error == ok, 52)
    let plain_found = testing.by_key(&harness, dg.row_key(&grid, 0usize))
    check(plain_found.count == 1usize, 53)
    let (plain_bounds, plain_placed) = widget.bounds_of(&runtime, plain_found.element)
    check(plain_placed && marked(plain_shot, plain_bounds.x, plain_bounds.y, 400.0, plain_bounds.height) == 0usize, 54)

    dg.show_find_panel(&grid, true)
    check(dg.set_find_query(&grid, "knight") == ok, 55)
    mem.reset(&frame, 0usize)
    let (root, build_error) = dg.build(&frame, &grid, &theme, 400.0)
    check(build_error == ok && settle(&harness, root, 3000000000i64) == ok, 56)
    check(testing.by_key(&harness, dg.find_key(&grid)).count == 1usize, 57)
    let (shot, shot_error) = testing.snapshot(&harness, a)
    check(shot_error == ok, 58)
    let hit = testing.by_key(&harness, dg.row_key(&grid, 0usize))
    let miss = testing.by_key(&harness, dg.row_key(&grid, 1usize))
    check(hit.count == 1usize && miss.count == 1usize, 59)
    let (hit_bounds, hit_placed) = widget.bounds_of(&runtime, hit.element)
    let (miss_bounds, miss_placed) = widget.bounds_of(&runtime, miss.element)
    check(hit_placed && miss_placed, 60)
    check(marked(shot, hit_bounds.x, hit_bounds.y, 400.0, hit_bounds.height) > 40usize, 61)
    check(marked(shot, miss_bounds.x, miss_bounds.y, 400.0, miss_bounds.height) == 0usize, 62)
    if args.len == 2usize {
        let (room, room_error) = mem.alloc[u8](a, 4194304usize)
        check(room_error == ok, 70)
        var state = io.SliceWriter { data: room, off: 0usize }
        var writer = io.slice_writer(&state)
        var options: png.EncodeOptions = zero
        let (view_of, view_of_error) = image.make_const(shot.pixels, shot.width, shot.height, shot.stride, shot.format, shot.alpha)
        check(view_of_error == ok && png.encode(&writer, view_of, options) == ok, 71)
        check(fs.write_file(a, args[1usize], room[0usize..state.off]) == ok, 72)
    }
    os.exit(0)
    ret ok
}
