// What the application hands the library reaches its output (G014): a Grid's document_title is the PDF's title, a tab's
// measured ink replaces the library's own rounding (win5_tab_text), and a BarCommand's art tile is what the popup menu
// draws for the item. Each check differs from the same call without the application's value.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.fs
use e.gfx.geometry
use e.gfx.paint
use e.gfx.scene
use e.gpu
use e.mem
use e.os
use e.text.shape
use e.time
use e.ui.collection
use e.ui.control
use e.ui.datagrid as dg
use e.ui.linux_card
use e.ui.style
use e.ui.testing
use e.ui.navigation
use e.ui.widget
use e.str

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn ignore_submit(ctx: *void) -> err { ret ok }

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
    let tokens = style.windows(.Light)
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

    // tab ink: an idle tab, a chosen tab, and a tab the application measured nothing for
    let art = control.TabPicture { size: 0usize, pixels: zero, ink: 31.0, ink_chosen: 48.0 }
    let none = control.TabPicture { size: 0usize, pixels: zero, ink: 0.0, ink_chosen: 0.0 }
    check(control.win5_tab_text(art, 29.6, false) == 31.0, 40)
    check(control.win5_tab_text(art, 29.6, true) == 48.0, 41)
    check(control.win5_tab_text(none, 29.6, false) == 30.0, 42)
    check(control.win5_tab_text(none, 29.6, true) == 30.0, 43)

    // document title: the PDF carries what the application set, and nothing of it when none was set
    let (plain, plain_error) = dg.export_pdf(a, &grid, 100usize)
    check(plain_error == ok && !str.contains(plain, "/Title "), 44)
    grid.document_title = "Probe Title"
    let (titled, titled_error) = dg.export_pdf(a, &grid, 100usize)
    check(titled_error == ok && str.contains(titled, "/Title <FEFF0050"), 45)

    // menu tile: a 16 x 16 tile of one colour no other part of the menu uses is drawn only when the command carries it
    var tile: [256]u32 = zero
    var i = 0usize
    while i < 256usize {
        tile[i] = 0xFFFF00FFu32
        i += 1usize
    }
    let (dismiss, dismiss_error) = mem.alloc[widget.Submit](a, 1usize)
    check(dismiss_error == ok, 46)
    dismiss[0usize] = widget.Submit { ctx: zero, invoke: ignore_submit }
    let (commands, commands_error) = mem.alloc[navigation.BarCommand](a, 1usize)
    check(commands_error == ok, 47)
    var base: navigation.BarCommand = zero
    base.label = "Item"
    base.enabled = true
    base.pictured = true
    base.glyph = .Picture
    base.action = dismiss[0usize]
    commands[0usize] = base
    var now = 1000000000i64
    var without = 0usize
    var with = 0usize
    var pass = 0usize
    while pass < 2usize {
        if pass == 1usize { commands[0usize].art = tile[0usize..256usize] }
        // the menu fades in over its first builds: look once it has arrived
        var arrive = 0usize
        while arrive < 4usize {
            let at = time.Instant { nanos: now }
            mem.reset(&frame, 0usize)
            let (menu, menu_error) = navigation.bar_menu_limited(&frame, 21u64, &theme, 20u64, "Menu", commands, true, &dismiss[0usize], 300.0)
            check(menu_error == ok, 48)
            let (parts, parts_error) = mem.alloc[widget.Node](&frame, 2usize)
            check(parts_error == ok, 49)
            parts[0usize] = widget.box(20u64, control.sized_style(1.0, 1.0), zero)
            parts[1usize] = menu
            let root = widget.stack(0u64, control.sized_style(400.0, 400.0), parts[0usize..2usize])
            check(testing.begin(&harness, at) == ok, 54)
            check(testing.pump(&harness, root, at) == ok, 50)
            now += 500000000i64
            arrive += 1usize
        }
        let (shot, shot_error) = testing.snapshot(&harness, a)
        check(shot_error == ok, 51)
        var n = 0usize
        var p = 0usize
        while p + 3usize < shot.pixels.len {
            if shot.pixels[p] > 200u8 && shot.pixels[p + 1usize] < 80u8 && shot.pixels[p + 2usize] > 200u8 { n += 1usize }
            p += 4usize
        }
        if pass == 0usize { without = n } else { with = n }
        pass += 1usize
    }
    check(without == 0usize, 52)
    check(with >= 200usize, 53)

    // the native question icon: a blue disc (the corner of its tile is clear) with a white question mark of the theme's text on it
    let (qi_node, qi_error) = control.native_question_icon(a, &theme, 22.0, 11.5, 2.5)
    check(qi_error == ok, 60)
    let (qi_parts, qi_parts_error) = mem.alloc[widget.Node](a, 1usize)
    check(qi_parts_error == ok, 61)
    qi_parts[0usize] = widget.positioned(0u64, 4.0, 4.0, style.defaults(), mem_one(a, qi_node))
    let (qi_made, qi_made_error) = testing.harness(a, &runtime, 40u32, 41u32, 1.0)
    check(qi_made_error == ok, 62)
    var qi_harness = qi_made
    let qi_at = time.Instant { nanos: 90000000000i64 }
    check(testing.begin(&qi_harness, qi_at) == ok, 63)
    check(testing.pump(&qi_harness, widget.stack(0u64, control.sized_style(40.0, 41.0), qi_parts[0usize..1usize]), qi_at) == ok, 64)
    let (qi_shot, qi_shot_error) = testing.snapshot(&qi_harness, a)
    check(qi_shot_error == ok, 65)
    let qi_w = usize(qi_shot.width)
    let corner_red = qi_shot.pixels[(4usize * qi_w + 4usize) * 4usize]
    let corner_blue = qi_shot.pixels[(4usize * qi_w + 4usize) * 4usize + 2usize]
    check(!(corner_red < 60u8 && corner_blue > 200u8), 66)
    let side_red = qi_shot.pixels[(20usize * qi_w + 8usize) * 4usize]
    let side_blue = qi_shot.pixels[(20usize * qi_w + 8usize) * 4usize + 2usize]
    check(side_red < 60u8 && side_blue > 200u8, 67)
    var qi_white = 0usize
    var qi_y = 12usize
    while qi_y < 30usize {
        var qi_x = 17usize
        while qi_x < 25usize {
            if qi_shot.pixels[(qi_y * qi_w + qi_x) * 4usize] > 180u8 { qi_white += 1usize }
            qi_x += 1usize
        }
        qi_y += 1usize
    }
    check(qi_white >= 8usize, 68)

    // the dark balloon tip: a white outline round a #2B2B2B face with 8 px corners and a tail at the top left, black outside it
    let (bl_node, bl_error) = control.win_native_balloon(a, 0u64, &theme, "Tip", "Text")
    check(bl_error == ok, 69)
    let (bl_made, bl_made_error) = testing.harness(a, &runtime, 159u32, 74u32, 1.0)
    check(bl_made_error == ok, 70)
    var bl_harness = bl_made
    let bl_at = time.Instant { nanos: 95000000000i64 }
    check(testing.begin(&bl_harness, bl_at) == ok, 71)
    check(testing.pump(&bl_harness, bl_node, bl_at) == ok, 72)
    let (bl_shot, bl_shot_error) = testing.snapshot(&bl_harness, a)
    check(bl_shot_error == ok, 73)
    let bl_w = usize(bl_shot.width)
    check(bl_shot.pixels[(1usize * bl_w + 1usize) * 4usize] > 240u8, 74)
    check(bl_shot.pixels[(18usize * bl_w + 5usize) * 4usize] > 240u8, 75)
    check(bl_shot.pixels[(18usize * bl_w + 4usize) * 4usize] < 10u8, 76)
    check(bl_shot.pixels[(40usize * bl_w + 0usize) * 4usize] > 240u8, 77)
    check(bl_shot.pixels[(66usize * bl_w + 150usize) * 4usize] == 43u8, 78)
    check(bl_shot.pixels[(10usize * bl_w + 60usize) * 4usize] < 10u8, 79)
    check(bl_shot.pixels[(73usize * bl_w + 80usize) * 4usize] < 10u8, 80)

    // the Linux switch, on: the knob's shade darkens the track below the knob and the white page under it, and the knob stays white above the shade
    let (sw_node, sw_error) = collection.linux_switch(a, &theme, true)
    check(sw_error == ok, 81)
    let (sw_parts, sw_parts_error) = mem.alloc[widget.Node](a, 2usize)
    check(sw_parts_error == ok, 82)
    var sw_back = control.sized_style(46.0, 28.0)
    sw_back.background = paint.Brush { Solid: style.hex_raw(0xFFFFFFu32) }
    sw_parts[0usize] = widget.box(0u64, sw_back, zero)
    sw_parts[1usize] = sw_node
    let (sw_made, sw_made_error) = testing.harness(a, &runtime, 46u32, 28u32, 1.0)
    check(sw_made_error == ok, 83)
    var sw_harness = sw_made
    let sw_at = time.Instant { nanos: 100000000000i64 }
    check(testing.begin(&sw_harness, sw_at) == ok, 84)
    check(testing.pump(&sw_harness, widget.stack(0u64, control.sized_style(46.0, 28.0), sw_parts[0usize..2usize]), sw_at) == ok, 85)
    let (sw_shot, sw_shot_error) = testing.snapshot(&sw_harness, a)
    check(sw_shot_error == ok, 86)
    let sw_w = usize(sw_shot.width)
    let sw_plain = sw_shot.pixels[(13usize * sw_w + 10usize) * 4usize + 2usize]
    let sw_shaded = sw_shot.pixels[(24usize * sw_w + 32usize) * 4usize + 2usize]
    let sw_below = sw_shot.pixels[(26usize * sw_w + 32usize) * 4usize]
    check(sw_shaded + 12u8 < sw_plain, 87)
    check(sw_below > 240u8 && sw_below < 252u8, 88)
    check(sw_shot.pixels[(13usize * sw_w + 33usize) * 4usize] == 255u8 && sw_shot.pixels[(10usize * sw_w + 33usize) * 4usize] == 255u8, 89)
    check(sw_shot.pixels[(0usize * sw_w + 0usize) * 4usize] == 255u8, 90)

    // a boxed list card's shade (Light): the row just above the top edge is black 4 % over the page, four rows up it is 0.4 %, the face is not
    // darkened, and the corner outside the arc stays the page
    let (cd_node, cd_error) = linux_card.corners_node(a, 120.0, 60.0, false)
    check(cd_error == ok, 91)
    var cd_back = control.sized_style(136.0, 76.0)
    cd_back.background = paint.Brush { Solid: style.hex_raw(0xFAFAFAu32) }
    var cd_card = control.sized_style(120.0, 60.0)
    cd_card.background = paint.Brush { Solid: style.hex_raw(0xFFFFFFu32) }
    cd_card.radius = 12.0
    let (cd_parts, cd_parts_error) = mem.alloc[widget.Node](a, 3usize)
    check(cd_parts_error == ok, 92)
    cd_parts[0usize] = widget.box(0u64, cd_back, zero)
    cd_parts[1usize] = widget.positioned(0u64, 8.0, 8.0, style.defaults(), mem_one(a, widget.box(0u64, cd_card, zero)))
    cd_parts[2usize] = widget.positioned(0u64, 8.0, 8.0, style.defaults(), mem_one(a, cd_node))
    let (cd_made, cd_made_error) = testing.harness(a, &runtime, 136u32, 76u32, 1.0)
    check(cd_made_error == ok, 93)
    var cd_harness = cd_made
    let cd_at = time.Instant { nanos: 105000000000i64 }
    check(testing.begin(&cd_harness, cd_at) == ok, 94)
    check(testing.pump(&cd_harness, widget.stack(0u64, control.sized_style(136.0, 76.0), cd_parts[0usize..3usize]), cd_at) == ok, 95)
    let (cd_shot, cd_shot_error) = testing.snapshot(&cd_harness, a)
    check(cd_shot_error == ok, 96)
    let cd_w = usize(cd_shot.width)
    let cd_rim = cd_shot.pixels[(7usize * cd_w + 70usize) * 4usize]
    let cd_far = cd_shot.pixels[(4usize * cd_w + 70usize) * 4usize]
    check(cd_rim > 235u8 && cd_rim < 245u8 && cd_far > 246u8 && cd_far < 251u8, 97)
    check(cd_shot.pixels[(38usize * cd_w + 70usize) * 4usize] == 255u8 && cd_shot.pixels[(8usize * cd_w + 8usize) * 4usize] > 244u8, 98)
    ret ok
}

fn mem_one(a: *mem.Arena, node: widget.Node) -> []widget.Node {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret zero }
    held[0usize] = node
    ret held[0usize..1usize]
}
