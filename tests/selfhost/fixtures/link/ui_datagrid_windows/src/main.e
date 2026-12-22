// v3's small windows of the card-grid app opened at the 1300 x 900 window: View > Messages, Options (its page list
// at the left) and File > Statistics. Each stands whole inside the window, its close button shuts it, and an
// Options page button switches the page. Every check has its own exit code.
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
use mtg.screens as mtg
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

// a text stands with its box within 4 px of (x, y)
fn text_near(h: *testing.Harness, runtime: *widget.Runtime, text: str, x: f32, y: f32) -> bool {
    let m = testing.by_text(h, text)
    if m.count != 1usize { ret false }
    let (b, found) = widget.bounds_of(runtime, m.element)
    if !found { ret false }
    var dx = b.x - x
    var dy = b.y - y
    if dx < 0.0 { dx = 0.0 - dx }
    if dy < 0.0 { dy = 0.0 - dy }
    ret dx <= 4.0 && dy <= 4.0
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
    var screens: mtg.Screens = zero
    mtg.install(&grid, &screens)
    dg.set_look(&grid, gl.v3())
    dg.set_immediate_edit(&grid, true)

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
    let (made_harness, harness_error) = testing.harness(a, &runtime, 1300u32, 900u32, 1.0)
    check(harness_error == ok, 27)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 4194304usize)
    check(frame_error == ok, 28)
    var frame = mem.arena_from(frame_bytes)
    var now = 1000000000i64

    // Messages, with one line of the list
    var note: mtg.MessageList = zero
    note.n = 1usize
    note.event[0usize] = "Import Card"
    note.time[0usize] = "17-12-26 10:39:30 AM"
    note.text[0usize] = "No edition"
    mtg.set_messages(&grid, note)
    mtg.show_messages(&grid)
    let (r1, b1) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1 == ok && settle(&harness, r1, now) == ok, 30)
    now += 2000000000i64
    let close_key = grid.key + dg.MENU_KEY + 899800u64 + 4u64 + 1u64
    let title_key = close_key - 1u64
    check(testing.by_key(&harness, close_key).count == 1usize, 31)
    let (tb, tfound) = widget.bounds_of(&runtime, testing.by_key(&harness, title_key).element)
    check(tfound && tb.x >= 0.0 && tb.y >= 0.0 && tb.x + 457.0 <= 1300.0 && tb.y + 216.0 <= 900.0 && tb.height == 31.0, 32)
    check(testing.by_text(&harness, "Import Card").count == 1usize && testing.by_text(&harness, "No edition").count == 1usize, 35)
    check(tap_key(&harness, &runtime, close_key), 33)
    check(grid.app_open == 0u8 && !grid.wiz_open, 34)

    // Options, the Shortcuts page first
    mtg.show_options(&grid)
    mem.reset(&frame, 0usize)
    let (r2, b2) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b2 == ok && settle(&harness, r2, now) == ok, 40)
    now += 2000000000i64
    var page = 0u64
    while page < 11u64 {
        let (pb, pfound) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852100u64 + page).element)
        check(pfound && pb.width == 187.0 && pb.x + pb.width <= 1300.0 && pb.y + pb.height <= 900.0, 41)
        page += 1u64
    }
    check(screens.sw_page == 2u8, 42)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852100u64 + 7u64), 43)
    check(screens.sw_page == 7u8, 44)
    check(tap_key(&harness, &runtime, close_key), 45)
    check(grid.app_open == 0u8, 46)

    // Statistics: its eleven tabs
    mtg.show_statistics(&grid)
    mem.reset(&frame, 0usize)
    let (r3, b3) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b3 == ok && settle(&harness, r3, now) == ok, 50)
    now += 2000000000i64
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852200u64 + 5u64), 51)
    check(screens.sw_tab == 5u8, 52)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852300u64), 53)
    check(grid.app_open == 0u8, 54)

    // the tabs stand where v3's controls do (deck-statistics.controls.json, client at x 31, y 52 of the window)
    var tab = 0u8
    while tab < 4u8 {
        mtg.show_statistics(&grid)
        var which = 7u8
        if tab == 1u8 { which = 8u8 }
        if tab == 2u8 { which = 9u8 }
        if tab == 3u8 { which = 0u8 }
        screens.sw_tab = which
        mem.reset(&frame, 0usize)
        let (rt, bt) = dg.build(&frame, &grid, &theme, 1280.0)
        check(bt == ok && settle(&harness, rt, now) == ok, 60)
        now += 2000000000i64
        if which == 7u8 {
            check(text_near(&harness, &runtime, "Turn", 31.0 + 363.0, 52.0 + 63.0 + 252.0), 61)
        }
        if which == 8u8 {
            check(text_near(&harness, &runtime, "Needed Mana Slots:", 31.0 + 777.0 + 7.0, 52.0 + 63.0 + 6.0), 62)
        }
        if which == 9u8 {
            check(text_near(&harness, &runtime, "Cards in Play", 31.0 + 736.0, 52.0 + 25.0 + 55.0), 63)
            check(text_near(&harness, &runtime, "Cards in Hand", 31.0 + 240.0, 52.0 + 25.0 + 55.0), 64)
        }
        tab += 1u8
    }

    // the deck's own numbers replace the sample on the chart tabs
    var stats: mtg.DeckStats = zero
    stats.total = 7u32
    stats.pies[1usize].n = 2usize
    stats.pies[1usize].names[0usize] = "Zebra"
    stats.pies[1usize].names[1usize] = "Mythic"
    stats.pies[1usize].counts[0usize] = 3.0
    stats.pies[1usize].counts[1usize] = 4.0
    mtg.set_deck_stats(&grid, stats)
    mtg.show_statistics(&grid)
    screens.sw_tab = 1u8
    mem.reset(&frame, 0usize)
    let (rs, bs) = dg.build(&frame, &grid, &theme, 1280.0)
    check(bs == ok && settle(&harness, rs, now) == ok, 65)
    check(testing.by_text(&harness, "Zebra").count == 1usize, 66)
    check(testing.by_text(&harness, "Total: 7").count == 1usize, 67)
    check(testing.by_text(&harness, "Uncommon").count == 0usize, 68)
    screens.sw_tab = 2u8
    mem.reset(&frame, 0usize)
    let (rd, bd) = dg.build(&frame, &grid, &theme, 1280.0)
    check(bd == ok && settle(&harness, rd, now + 2000000000i64) == ok, 69)
    // the Details Level drop-down, showing its first choice
    let (level, level_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852640u64).element)
    check(level_found && level.x > 193.0 && level.x < 201.0 && level.y > 83.0 && level.y < 91.0 && testing.by_text(&harness, "General").count > 0usize, 70)
    stats.editions = 1usize
    stats.edition_names[0usize] = "Zenith Flare"
    stats.edition_codes[0usize] = "ZNF"
    stats.edition_counts[0usize] = 17u32
    mtg.set_deck_stats(&grid, stats)
    screens.sw_tab = 3u8
    mem.reset(&frame, 0usize)
    let (re, be) = dg.build(&frame, &grid, &theme, 1280.0)
    check(be == ok && settle(&harness, re, now + 4000000000i64) == ok, 71)
    check(testing.by_text(&harness, "Zenith Flare").count == 1usize, 72)
    check(testing.by_text(&harness, "17").count == 1usize, 73)
    check(testing.by_text(&harness, "Weatherlight").count == 0usize, 74)
    os.exit(0)
    ret ok
}
