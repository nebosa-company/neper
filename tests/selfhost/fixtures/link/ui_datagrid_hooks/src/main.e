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
use e.ui.linuxmark_lb as linuxmark
use e.ui.linuxspin_lb as linuxspin
use e.ui.navigation
use e.ui.style
use e.ui.testing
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
    check(bl_shot.pixels[(39usize * bl_w + 19usize) * 4usize] > 240u8 && bl_shot.pixels[(39usize * bl_w + 15usize) * 4usize] < 60u8, 141)
    check(bl_shot.pixels[(39usize * bl_w + 15usize) * 4usize + 2usize] > 150u8 && bl_shot.pixels[(31usize * bl_w + 12usize) * 4usize] == 43u8, 142)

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

    // the check and radio marks (white on black, 14 x 14): the bullet's centre is solid and its corner clear; the tick is solid on its stroke
    // (5, 10), clear far off it (12, 12), and the stroke's ends are not square
    var mk_kind: u8 = 0u8
    while mk_kind < 2u8 {
        let (mk_node, mk_error) = linuxmark.mark_node(a, mk_kind, paint.Color { red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0 })
        check(mk_error == ok, 99)
        var mk_back = control.sized_style(14.0, 14.0)
        mk_back.background = paint.Brush { Solid: style.hex_raw(0x000000u32) }
        let (mk_parts, mk_parts_error) = mem.alloc[widget.Node](a, 2usize)
        check(mk_parts_error == ok, 100)
        mk_parts[0usize] = widget.box(0u64, mk_back, zero)
        mk_parts[1usize] = mk_node
        let (mk_made, mk_made_error) = testing.harness(a, &runtime, 14u32, 14u32, 1.0)
        check(mk_made_error == ok, 101)
        var mk_harness = mk_made
        let mk_at = time.Instant { nanos: 106000000000i64 }
        check(testing.begin(&mk_harness, mk_at) == ok, 102)
        check(testing.pump(&mk_harness, widget.stack(0u64, control.sized_style(14.0, 14.0), mk_parts[0usize..2usize]), mk_at) == ok, 103)
        let (mk_shot, mk_shot_error) = testing.snapshot(&mk_harness, a)
        check(mk_shot_error == ok, 104)
        let mk_w = usize(mk_shot.width)
        if mk_kind == 1u8 {
            check(mk_shot.pixels[(7usize * mk_w + 7usize) * 4usize] == 255u8 && mk_shot.pixels[(0usize * mk_w + 0usize) * 4usize] == 0u8, 105)
        } else {
            check(mk_shot.pixels[(10usize * mk_w + 5usize) * 4usize] > 250u8 && mk_shot.pixels[(12usize * mk_w + 12usize) * 4usize] == 0u8, 106)
        }
        mk_kind += 1u8
    }

    // the spinner at its rest angle (white on black, 32 x 32): the ring is solid at its head side and absent at its centre and in the corner
    let (sp_node, sp_error) = linuxspin.node(a, 7u64, paint.Color { red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0 }, 0.0)
    check(sp_error == ok, 107)
    var sp_back = control.sized_style(32.0, 32.0)
    sp_back.background = paint.Brush { Solid: style.hex_raw(0x000000u32) }
    let (sp_parts, sp_parts_error) = mem.alloc[widget.Node](a, 2usize)
    check(sp_parts_error == ok, 108)
    sp_parts[0usize] = widget.box(0u64, sp_back, zero)
    sp_parts[1usize] = sp_node
    let (sp_made, sp_made_error) = testing.harness(a, &runtime, 32u32, 32u32, 1.0)
    check(sp_made_error == ok, 109)
    var sp_harness = sp_made
    let sp_at = time.Instant { nanos: 107000000000i64 }
    check(testing.begin(&sp_harness, sp_at) == ok, 110)
    check(testing.pump(&sp_harness, widget.stack(0u64, control.sized_style(32.0, 32.0), sp_parts[0usize..2usize]), sp_at) == ok, 111)
    let (sp_shot, sp_shot_error) = testing.snapshot(&sp_harness, a)
    check(sp_shot_error == ok, 112)
    let sp_w = usize(sp_shot.width)
    var sp_ink: usize = 0usize
    var sp_sy: usize = 0usize
    while sp_sy < 32usize {
        var sp_sx: usize = 0usize
        while sp_sx < 32usize {
            if sp_shot.pixels[(sp_sy * sp_w + sp_sx) * 4usize] > 200u8 { sp_ink += 1usize }
            sp_sx += 1usize
        }
        sp_sy += 1usize
    }
    check(sp_ink > 100usize && sp_ink < 180usize, 113)
    check(sp_shot.pixels[(16usize * sp_w + 16usize) * 4usize] == 0u8 && sp_shot.pixels[(0usize * sp_w + 0usize) * 4usize] == 0u8, 114)

    // the native dark menu's art on its #2C2C2C (the hovered row's corners on its #353535 fill): the outline is white on the straight edge and the
    // menu colour inside and in the corner; the check and the chevron are bright on their strokes and clear beside them; the hovered row's corner
    // is the menu colour and its middle the fill
    var da_kind: u8 = 0u8
    while da_kind < 4u8 {
        var da_w: f32 = 40.0
        var da_h: f32 = 22.0
        if da_kind == 1u8 {
            da_w = 10.0
            da_h = 7.0
        }
        if da_kind == 2u8 {
            da_w = 5.0
            da_h = 9.0
        }
        let (da_node, da_error) = navigation.menu_art_node(a, da_kind, da_w, da_h)
        check(da_error == ok, 115)
        var da_back = control.sized_style(da_w, da_h)
        da_back.background = paint.Brush { Solid: style.hex_raw(0x2C2C2Cu32) }
        if da_kind == 3u8 { da_back.background = paint.Brush { Solid: style.hex_raw(0x353535u32) } }
        let (da_parts, da_parts_error) = mem.alloc[widget.Node](a, 2usize)
        check(da_parts_error == ok, 116)
        da_parts[0usize] = widget.box(0u64, da_back, zero)
        da_parts[1usize] = da_node
        let (da_made, da_made_error) = testing.harness(a, &runtime, u32(da_w), u32(da_h), 1.0)
        check(da_made_error == ok, 117)
        var da_harness = da_made
        let da_at = time.Instant { nanos: 108000000000i64 }
        check(testing.begin(&da_harness, da_at) == ok, 118)
        check(testing.pump(&da_harness, widget.stack(0u64, control.sized_style(da_w, da_h), da_parts[0usize..2usize]), da_at) == ok, 119)
        let (da_shot, da_shot_error) = testing.snapshot(&da_harness, a)
        check(da_shot_error == ok, 120)
        let da_w_px = usize(da_shot.width)
        if da_kind == 0u8 {
            check(da_shot.pixels[(0usize * da_w_px + 20usize) * 4usize] > 250u8 && da_shot.pixels[(11usize * da_w_px + 20usize) * 4usize] == 44u8 && da_shot.pixels[(0usize * da_w_px + 0usize) * 4usize] < 60u8, 121)
        }
        if da_kind == 1u8 {
            check(da_shot.pixels[(3usize * da_w_px + 1usize) * 4usize] > 190u8 && da_shot.pixels[(6usize * da_w_px + 9usize) * 4usize] == 44u8, 122)
        }
        if da_kind == 2u8 {
            check(da_shot.pixels[(3usize * da_w_px + 3usize) * 4usize] > 190u8 && da_shot.pixels[(0usize * da_w_px + 4usize) * 4usize] == 44u8, 123)
        }
        if da_kind == 3u8 {
            check(da_shot.pixels[(0usize * da_w_px + 0usize) * 4usize] < 48u8 && da_shot.pixels[(11usize * da_w_px + 20usize) * 4usize] == 53u8 && da_shot.pixels[(3usize * da_w_px + 3usize) * 4usize] > 50u8, 124)
        }
        da_kind += 1u8
    }

    // the native bar's arrows on the face #F0F0F0: the disabled up arrow is #A4A4A4 inside and the face in the corner, the pressed up arrow is
    // #686868 inside with a part-covered last row, and the disabled left arrow is the up arrow turned
    var ar_kind: u8 = 0u8
    while ar_kind < 3u8 {
        var ar_dir: u8 = 0u8
        var ar_pressed = false
        var ar_w: f32 = 10.0
        var ar_h: f32 = 6.0
        if ar_kind == 1u8 {
            ar_pressed = true
            ar_w = 12.0
            ar_h = 8.0
        }
        if ar_kind == 2u8 {
            ar_dir = 2u8
            ar_w = 6.0
            ar_h = 10.0
        }
        let (ar_node, ar_error) = control.native_arrow(a, ar_dir, ar_pressed)
        check(ar_error == ok, 125)
        var ar_back = control.sized_style(ar_w, ar_h)
        ar_back.background = paint.Brush { Solid: style.hex_raw(0xF0F0F0u32) }
        let (ar_parts, ar_parts_error) = mem.alloc[widget.Node](a, 2usize)
        check(ar_parts_error == ok, 126)
        ar_parts[0usize] = widget.box(0u64, ar_back, zero)
        ar_parts[1usize] = ar_node
        let (ar_made, ar_made_error) = testing.harness(a, &runtime, u32(ar_w), u32(ar_h), 1.0)
        check(ar_made_error == ok, 127)
        var ar_harness = ar_made
        let ar_at = time.Instant { nanos: 109000000000i64 }
        check(testing.begin(&ar_harness, ar_at) == ok, 128)
        check(testing.pump(&ar_harness, widget.stack(0u64, control.sized_style(ar_w, ar_h), ar_parts[0usize..2usize]), ar_at) == ok, 129)
        let (ar_shot, ar_shot_error) = testing.snapshot(&ar_harness, a)
        check(ar_shot_error == ok, 130)
        let ar_stride = usize(ar_shot.width)
        if ar_kind == 0u8 {
            check(ar_shot.pixels[(4usize * ar_stride + 5usize) * 4usize] == 164u8 && ar_shot.pixels[(0usize * ar_stride + 0usize) * 4usize] == 240u8, 131)
        }
        if ar_kind == 1u8 {
            check(ar_shot.pixels[(4usize * ar_stride + 7usize) * 4usize] == 104u8 && ar_shot.pixels[(0usize * ar_stride + 0usize) * 4usize] == 240u8 && ar_shot.pixels[(7usize * ar_stride + 7usize) * 4usize] > 170u8 && ar_shot.pixels[(7usize * ar_stride + 7usize) * 4usize] < 210u8, 132)
        }
        if ar_kind == 2u8 {
            check(ar_shot.pixels[(5usize * ar_stride + 4usize) * 4usize] == 164u8 && ar_shot.pixels[(0usize * ar_stride + 0usize) * 4usize] == 240u8, 133)
        }
        ar_kind += 1u8
    }

    // the toolbar combo's hot ring (the Mode combo, 127 wide plus the ring's 4: 131 x 21) on the page colour: the left side is #BFBFBF, the top row
    // #BBBBBB, the drop arrow black at its middle and the button face #F0F0F0 beside it
    let (hr_cells, hr_cells_error) = mem.alloc[control.Win5Hot](a, 1usize)
    check(hr_cells_error == ok, 134)
    hr_cells[0usize] = control.Win5Hot { card: false }
    var hr_none: []const widget.Node = zero
    let hr_node = widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&hr_cells[0usize]), measure: control.win3_measure, paint: control.win5_hot_paint, state: widget.bytes_of[control.Win5Hot](&hr_cells[0usize]) } }, style: control.sized_style(131.0, 21.0), children: hr_none }
    let (hr_made, hr_made_error) = testing.harness(a, &runtime, 131u32, 21u32, 1.0)
    check(hr_made_error == ok, 135)
    var hr_harness = hr_made
    let hr_at = time.Instant { nanos: 110000000000i64 }
    check(testing.begin(&hr_harness, hr_at) == ok, 136)
    check(testing.pump(&hr_harness, hr_node, hr_at) == ok, 137)
    let (hr_shot, hr_shot_error) = testing.snapshot(&hr_harness, a)
    check(hr_shot_error == ok, 138)
    let hr_w = usize(hr_shot.width)
    check(hr_shot.pixels[(10usize * hr_w + 0usize) * 4usize] == 191u8 && hr_shot.pixels[(0usize * hr_w + 10usize) * 4usize] == 187u8, 139)
    check(hr_shot.pixels[(9usize * hr_w + 122usize) * 4usize] < 40u8 && hr_shot.pixels[(6usize * hr_w + 122usize) * 4usize] == 240u8, 140)
    ret ok
}

fn mem_one(a: *mem.Arena, node: widget.Node) -> []widget.Node {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret zero }
    held[0usize] = node
    ret held[0usize..1usize]
}
