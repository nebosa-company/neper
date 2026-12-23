// The data grid's Conditional Formatting Rules Manager works on a working copy: Delete, Up, Down and the
// Stop If True column change the list, Cancel puts the rules back as they were, OK keeps them and closes,
// Apply keeps them and leaves the dialog open (it is enabled only once something changed). Every check
// has its own exit code.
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
use e.ui.gridrules as gr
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

fn bounds(h: *testing.Harness, runtime: *widget.Runtime, key: widget.Key) -> (geometry.Rect, bool) {
    let (b, found) = widget.bounds_of(runtime, testing.by_key(h, key).element)
    ret (b, found)
}

fn press_key(h: *testing.Harness, runtime: *widget.Runtime, key: widget.Key, dx: f32) -> bool {
    let (b, found) = bounds(h, runtime, key)
    if !found { ret false }
    ret testing.tap(h, b.x + dx, b.y + 8.0) == ok
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [3]table.Spec = zero
    spec[0usize] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "Rarity", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    spec[2usize] = table.Spec { name: "Cmc", kind: table.Kind.I64, heap_bytes: 0usize, dict_cap: 0usize }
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
        check(table.set_str(t, 0usize, row, "Card") == ok && table.set_str(t, 1usize, row, "Mythic") == ok, 4)
        table.set_i64(t, 2usize, row, i64(row))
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
    var specs: [3]dg.ColumnSpec = zero
    specs[0usize] = dg.ColumnSpec { title: "Name", width: 400.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: false, choice: false }
    specs[1usize] = dg.ColumnSpec { title: "Rarity", width: 300.0, column: 1usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: false, choice: false }
    specs[2usize] = dg.ColumnSpec { title: "Cmc", width: 120.0, column: 2usize, kind: dg.CellKind.Int, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: false, choice: false }
    let (made_grid, grid_error) = dg.create(a, t, &groupings[0usize], specs[0..], dg.no_events(), 1000u64)
    if grid_error != ok { os.exit(11) }
    var grid = made_grid

    let (rset_made, rset_error) = gr.create(a, t, 8usize)
    check(rset_error == ok, 12)
    let (sets, sets_error) = mem.alloc[gr.Rules](a, 1usize)
    check(sets_error == ok, 13)
    sets[0usize] = rset_made
    var first = gr.rule(1usize, gr.Kind.CellIs)
    first.text = "Mythic"
    var second = gr.rule(2usize, gr.Kind.Bar)
    var third = gr.rule(0usize, gr.Kind.Blank)
    let (_a1, e1) = gr.add(a, &sets[0usize], first)
    let (_a2, e2) = gr.add(a, &sets[0usize], second)
    let (_a3, e3) = gr.add(a, &sets[0usize], third)
    check(e1 == ok && e2 == ok && e3 == ok && gr.refresh(&sets[0usize], a) == ok, 14)
    dg.set_rules(&grid, &sets[0usize])
    dg.set_rules_arena(&grid, a)
    let rs = &sets[0usize]

    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 20)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 21)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 4u32)
    check(renderer_error == ok, 22)
    var renderer = made_renderer
    let tokens = style.reference(.Light)
    let (fonts, fonts_error) = mem.alloc[shape.Font](a, 2usize)
    check(fonts_error == ok, 23)
    let (face, face_error) = fs.read_file(a, "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf", 4194304usize)
    check(face_error == ok, 24)
    fonts[0usize] = shape.Font { id: 7u32, data: face, face_index: 0u32 }
    check(scene.register_font(&renderer, fonts[0usize]) == ok, 25)
    // the dialog's labels are the library's Windows labels, Tahoma 11 px in font 1 (Cantarell stands in off Windows)
    fonts[1usize] = shape.Font { id: 8u32, data: face, face_index: 0u32 }
    if os.NATIVE_SEPARATOR == 92u8 {
        let (tahoma, tahoma_error) = fs.read_file(a, "C:/Windows/Fonts/tahoma.ttf", 16777216usize)
        check(tahoma_error == ok, 24)
        fonts[1usize] = shape.Font { id: 8u32, data: tahoma, face_index: 0u32 }
    }
    check(scene.register_font(&renderer, fonts[1usize]) == ok, 25)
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

    let k_delete = grid.key + dg.MENU_KEY + 799982u64
    let k_up = grid.key + dg.MENU_KEY + 799983u64
    let k_down = grid.key + dg.MENU_KEY + 799984u64
    let k_ok = grid.key + dg.MENU_KEY + 799990u64
    let k_cancel = grid.key + dg.MENU_KEY + 799991u64
    let k_apply = grid.key + dg.MENU_KEY + 799992u64
    let k_row = grid.key + dg.MENU_KEY + 800000u64
    let k_stop = grid.key + dg.MENU_KEY + 810000u64
    var now = 1000000000i64

    // opened: three rules in the list, the buttons stand
    dg.open_rules_manager(&grid)
    mem.reset(&frame, 0usize)
    let (root0, build0) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build0 == ok && settle(&harness, root0, now) == ok, 30)
    now += 2000000000i64
    check(testing.by_key(&harness, k_row + 2u64).count == 1usize && testing.by_key(&harness, k_row + 3u64).count == 0usize, 31)
    // Apply is on screen from the start, disabled until a change
    check(testing.by_key(&harness, k_apply).count == 1usize && !grid.rules_dirty, 32)

    // Delete removes the selected rule
    check(press_key(&harness, &runtime, k_row, 40.0), 33)
    mem.reset(&frame, 0usize)
    let (root1, build1) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build1 == ok && settle(&harness, root1, now) == ok, 34)
    now += 2000000000i64
    check(press_key(&harness, &runtime, k_delete, 20.0), 35)
    check(rs.total == 2usize && rs.rules[0usize].kind == gr.Kind.Bar, 36)

    // Cancel puts the three rules back in their first order
    mem.reset(&frame, 0usize)
    let (root2, build2) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build2 == ok && settle(&harness, root2, now) == ok, 37)
    now += 2000000000i64
    check(press_key(&harness, &runtime, k_cancel, 20.0), 38)
    check(rs.total == 3usize && rs.rules[0usize].kind == gr.Kind.CellIs && rs.rules[1usize].kind == gr.Kind.Bar && rs.rules[2usize].kind == gr.Kind.Blank, 39)
    check(dg.take_rules_changed(&grid), 40)

    // Down moves the first rule, Up moves it back; OK keeps the order and closes the dialog
    dg.open_rules_manager(&grid)
    mem.reset(&frame, 0usize)
    let (root3, build3) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build3 == ok && settle(&harness, root3, now) == ok, 41)
    now += 2000000000i64
    check(press_key(&harness, &runtime, k_down, 20.0), 42)
    check(rs.rules[0usize].kind == gr.Kind.Bar && rs.rules[1usize].kind == gr.Kind.CellIs, 43)
    mem.reset(&frame, 0usize)
    let (root4, build4) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build4 == ok && settle(&harness, root4, now) == ok, 44)
    now += 2000000000i64
    check(press_key(&harness, &runtime, k_up, 20.0), 45)
    check(rs.rules[0usize].kind == gr.Kind.CellIs && rs.rules[1usize].kind == gr.Kind.Bar, 46)
    mem.reset(&frame, 0usize)
    let (root5, build5) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build5 == ok && settle(&harness, root5, now) == ok, 47)
    now += 2000000000i64
    check(press_key(&harness, &runtime, k_down, 20.0), 48)
    mem.reset(&frame, 0usize)
    let (root6, build6) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build6 == ok && settle(&harness, root6, now) == ok, 49)
    now += 2000000000i64
    check(press_key(&harness, &runtime, k_ok, 20.0), 50)
    check(rs.total == 3usize && rs.rules[0usize].kind == gr.Kind.Bar && rs.rules[1usize].kind == gr.Kind.CellIs, 51)
    mem.reset(&frame, 0usize)
    let (root7, build7) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build7 == ok && settle(&harness, root7, now) == ok, 52)
    now += 2000000000i64
    check(testing.by_key(&harness, k_ok).count == 0usize, 53)

    // Stop If True: a tap in the last column flips it; Cancel puts it back
    dg.open_rules_manager(&grid)
    mem.reset(&frame, 0usize)
    let (root8, build8) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build8 == ok && settle(&harness, root8, now) == ok, 54)
    now += 2000000000i64
    check(press_key(&harness, &runtime, k_stop, 20.0), 55)
    check(rs.rules[0usize].stop, 56)
    mem.reset(&frame, 0usize)
    let (root9, build9) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build9 == ok && settle(&harness, root9, now) == ok, 57)
    now += 2000000000i64

    // changed: Apply stands, keeps the change and leaves the dialog open; Cancel afterwards does not undo it
    check(testing.by_key(&harness, k_apply).count == 1usize, 58)
    check(press_key(&harness, &runtime, k_apply, 20.0), 59)
    mem.reset(&frame, 0usize)
    let (root10, build10) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build10 == ok && settle(&harness, root10, now) == ok, 60)
    now += 2000000000i64
    check(testing.by_key(&harness, k_ok).count == 1usize && rs.rules[0usize].stop, 61)
    check(press_key(&harness, &runtime, k_stop + 1u64, 20.0), 62)
    check(rs.rules[1usize].stop, 63)
    mem.reset(&frame, 0usize)
    let (root11, build11) = dg.build(&frame, &grid, &theme, 1300.0)
    check(build11 == ok && settle(&harness, root11, now) == ok, 64)
    now += 2000000000i64
    check(press_key(&harness, &runtime, k_cancel, 20.0), 65)
    check(rs.rules[0usize].stop && !rs.rules[1usize].stop, 66)
    // in the Windows Dark palette the dialog's library buttons have dark faces
    let dark_tokens = style.windows(.Dark)
    let dark_theme = control.Theme { tokens: &dark_tokens, fonts: fonts, language: "", runtime: &runtime }
    grid.theme = &dark_theme
    dg.open_rules_manager(&grid)
    now += 2000000000i64
    mem.reset(&frame, 0usize)
    let (root12, build12) = dg.build(&frame, &grid, &dark_theme, 1300.0)
    check(build12 == ok && settle(&harness, root12, now) == ok, 67)
    let (dark_box, dark_placed) = widget.bounds_of(&runtime, testing.by_key(&harness, k_cancel).element)
    let (shot, shot_error) = testing.snapshot(&harness, a)
    check(dark_placed && shot_error == ok, 68)
    let at = usize(dark_box.y + dark_box.height * 0.5) * shot.stride + usize(dark_box.x + 5.0) * 4usize
    check(shot.pixels[at] < 128u8, 69)
    os.exit(0)
    ret ok
}
