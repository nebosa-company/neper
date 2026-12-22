// MTG Studio's Deck Properties window (examples/mtg, mtg.deckprops) against the v3 capture: the structural pixels off, a tap on the Computed
// category's caption shutting it, and a tap on OK.
use e.fmt.png
use e.gfx.image
use e.io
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
use e.ui.gridlook as gl
use e.ui.style
use e.ui.testing
use e.ui.input
use e.ui.gridrules as gr
use e.gfx.paint
use e.ui.collection
use e.ui.widget

use mtg.screens as mtg
use mtg.deckprops
use e.text.fontset as fontset
fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn say(label: str, n: usize) {
    var buf: [96]u8 = zero
    var len = 0usize
    var k = 0usize
    while k < label.len {
        buf[len] = label[k]
        len += 1usize
        k += 1usize
    }
    var digits: [20]u8 = zero
    var count = 0usize
    var v = n
    if v == 0usize {
        digits[0usize] = 48u8
        count = 1usize
    }
    while v > 0usize {
        digits[count] = u8(48usize + v % 10usize)
        count += 1usize
        v = v / 10usize
    }
    while count > 0usize {
        count -= 1usize
        buf[len] = digits[count]
        len += 1usize
    }
    buf[len] = 10u8
    len += 1usize
    let (_w, _e) = os.write(os.stdout(), buf[0..len])
}

// the structural pixels of the capture below its title bar (x0, y0) against the window's client at (ax, ay)
fn measure(h: *testing.Harness, a: *mem.Arena, path: str, x0: usize, y0: usize, ax: usize, ay: usize, name: str, ceiling: usize) -> bool {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret false }
    let (actual, actual_error) = image.make_const(shot.pixels, shot.width, shot.height, shot.stride, .Rgba8, .Premultiplied)
    if actual_error != ok { ret false }
    let (data, read_error) = fs.read_file(a, path, 4194304usize)
    if read_error != ok { ret false }
    var source = io.SliceReader { data: data, off: 0usize }
    let (decoded, decode_error) = png.decode(a, io.slice_reader(&source), png.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64, verify_crc: true })
    if decode_error != ok { ret false }
    let (expected, expected_error) = image.make_const(decoded.pixels, decoded.width, decoded.height, decoded.stride, .Rgba8, .Straight)
    if expected_error != ok { ret false }
    let (off, total, cmp_error) = testing.structural_off(a, actual, expected, x0, y0, usize(decoded.width) - x0 - 1usize, usize(decoded.height) - y0 - 1usize, ax - x0, ay - y0, 2u8)
    if cmp_error != ok { ret false }
    say(name, off)
    say("  of ", total)
    ret off <= ceiling
}

const DECKPROPS_CEILING: usize = 20250usize

// The Land picture of the Computed category (the application's ilDecker bitmap handed to the property grid as an ARGB tile) has its dark ink
// in the 16 square at (68, 337) of the shot; without the tile the header holds only its caption.
fn land_ink(h: *testing.Harness, a: *mem.Arena) -> bool {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret false }
    var dark = 0usize
    var y = 337usize
    while y < 353usize {
        var x = 68usize
        while x < 84usize {
            let px = shot.pixels[y * shot.stride + x * 4usize..y * shot.stride + x * 4usize + 3usize]
            if usize(px[0usize]) < 90usize && usize(px[1usize]) < 90usize && usize(px[2usize]) < 90usize { dark += 1usize }
            x += 1usize
        }
        y += 1usize
    }
    say("land dark ", dark)
    ret dark >= 30usize
}

fn tap_key(h: *testing.Harness, runtime: *widget.Runtime, key: widget.Key) -> bool {
    let (b, found) = widget.bounds_of(runtime, testing.by_key(h, key).element)
    if !found { ret false }
    ret testing.tap(h, b.x + b.width * 0.5, b.y + b.height * 0.5) == ok
}

fn settle(h: *testing.Harness, root: widget.Node, start: i64) -> err {
    var step = 0i64
    while step < 6i64 {
        try testing.pump(h, root, time.Instant { nanos: start + step * 250000000i64 })
        step += 1i64
    }
    ret ok
}

// Pixels of one button off its v3 state capture, more than 8 levels in any channel. The capture's crop follows the button's own
// bounds, (dx, dy) being the window's offset in the harness. Mode 0 hovers it, 1 holds it down, 2 focuses it.
fn button_off(h: *testing.Harness, a: *mem.Arena, frame: *mem.Arena, grid: *dg.Grid, theme: *const control.Theme, runtime: *widget.Runtime, key: widget.Key, path: str, mode: u8, dx: usize, dy: usize, at: i64) -> usize {
    let (box, found) = widget.bounds_of(runtime, testing.by_key(h, key).element)
    if !found { ret 99999999usize }
    let away = testing.pointer_at(2.0, 2.0)
    let mid_x = box.x + box.width * 0.5
    let mid_y = box.y + box.height * 0.5
    if mode == 0u8 && testing.hover(h, mid_x, mid_y) != ok { ret 99999999usize }
    if mode == 1u8 && testing.send(h, input.Event { PointerDown: testing.pointer_at(mid_x, mid_y) }) != ok { ret 99999999usize }
    if mode == 2u8 && widget.focus_key(runtime, key) != ok { ret 99999999usize }
    mem.reset(frame, 0usize)
    let (root, build_error) = dg.build(frame, grid, theme, 1280.0)
    if build_error != ok || settle(h, root, time.Instant { nanos: at }.nanos) != ok { ret 99999999usize }
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret 99999999usize }
    let (data, read_error) = fs.read_file(a, path, 4194304usize)
    if read_error != ok { ret 99999999usize }
    var source = io.SliceReader { data: data, off: 0usize }
    let (decoded, decode_error) = png.decode(a, io.slice_reader(&source), png.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64, verify_crc: true })
    if decode_error != ok { ret 99999999usize }
    let ax = usize(box.x + 0.5)
    let ay = usize(box.y + 0.5)
    var off = 0usize
    var y = 0usize
    while y < usize(box.height + 0.5) {
        var x = 0usize
        while x < usize(box.width + 0.5) {
            var k = 0usize
            var worst = 0i32
            while k < 3usize {
                var d = i32(shot.pixels[(ay + y) * usize(shot.stride) + (ax + x) * 4usize + k]) - i32(decoded.pixels[(ay - dy + y) * usize(decoded.stride) + (ax - dx + x) * 4usize + k])
                if d < 0i32 { d = 0i32 - d }
                if d > worst { worst = d }
                k += 1usize
            }
            if worst > 8i32 { off += 1usize }
            x += 1usize
        }
        y += 1usize
    }
    if mode == 1u8 {
        // the pointer leaves before the release, so nothing is clicked
        var up = away
        if testing.send(h, input.Event { PointerMove: up }) != ok { ret 99999999usize }
        up.buttons = 0u32
        if testing.send(h, input.Event { PointerUp: up }) != ok { ret 99999999usize }
    }
    if mode == 0u8 && testing.hover(h, 2.0, 2.0) != ok { ret 99999999usize }
    ret off
}

// A box of the dialog with the pointer at a point of it (v3 capture coordinates): hovered (0), held (1) or clicked (2).
fn part_off(h: *testing.Harness, a: *mem.Arena, spare: *mem.Arena, frame: *mem.Arena, grid: *dg.Grid, theme: *const control.Theme, path: str, x: usize, y: usize, w: usize, hh: usize, px: usize, py: usize, mode: u8, at: i64) -> usize {
    mem.reset(spare, 0usize)
    let point = testing.pointer_at(f32(px + 24usize), f32(py + 21usize))
    // the pointer lands on what is shown now, not on the frame left by the capture before
    mem.reset(frame, 0usize)
    let (shown, shown_error) = dg.build(frame, grid, theme, 1280.0)
    if shown_error != ok || settle(h, shown, at - 500000000i64) != ok { ret 99999999usize }
    if mode == 0u8 && testing.hover(h, f32(px + 24usize), f32(py + 21usize)) != ok { ret 99999999usize }
    if mode != 0u8 && testing.send(h, input.Event { PointerDown: point }) != ok { ret 99999999usize }
    if mode == 2u8 {
        var lifted = point
        lifted.buttons = 0u32
        if testing.send(h, input.Event { PointerUp: lifted }) != ok { ret 99999999usize }
    }
    mem.reset(frame, 0usize)
    let (root, build_error) = dg.build(frame, grid, theme, 1280.0)
    if build_error != ok || settle(h, root, at) != ok { ret 99999999usize }
    let (shot, shot_error) = testing.snapshot(h, spare)
    if shot_error != ok { ret 99999999usize }
    let (data, read_error) = fs.read_file(spare, path, 4194304usize)
    if read_error != ok { ret 99999999usize }
    var source = io.SliceReader { data: data, off: 0usize }
    let (decoded, decode_error) = png.decode(spare, io.slice_reader(&source), png.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64, verify_crc: true })
    if decode_error != ok { ret 99999999usize }
    var off = 0usize
    var dy = 0usize
    while dy < hh {
        var dx = 0usize
        while dx < w {
            var k = 0usize
            var worst = 0i32
            while k < 3usize {
                var d = i32(shot.pixels[(y + 21usize + dy) * usize(shot.stride) + (x + 24usize + dx) * 4usize + k]) - i32(decoded.pixels[(y + dy) * usize(decoded.stride) + (x + dx) * 4usize + k])
                if d < 0i32 { d = 0i32 - d }
                if d > worst { worst = d }
                k += 1usize
            }
            if worst > 8i32 { off += 1usize }
            dx += 1usize
        }
        dy += 1usize
    }
    var away = testing.pointer_at(2.0, 2.0)
    if mode == 1u8 {
        if testing.send(h, input.Event { PointerMove: away }) != ok { ret 99999999usize }
        away.buttons = 0u32
        if testing.send(h, input.Event { PointerUp: away }) != ok { ret 99999999usize }
    } else if testing.hover(h, 2.0, 2.0) != ok { ret 99999999usize }
    ret off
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
    let (fonts, fonts_error) = mem.alloc[shape.Font](a, 3usize)
    check(fonts_error == ok, 23)
    var face_path: str = "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf"
    if os.NATIVE_SEPARATOR == 92u8 { face_path = "C:/Windows/Fonts/segoeui.ttf" }
    let (face, face_error) = fs.read_file(a, face_path, 16777216usize)
    check(face_error == ok, 24)
    fonts[0usize] = shape.Font { id: 7u32, data: face, face_index: 0u32 }
    check(scene.register_font(&renderer, fonts[0usize]) == ok, 25)
    // v3's dialog text is Tahoma 11 px: the library's Windows controls take font 1 (id 8) to the lead (control.win3_dialog_theme)
    var theme_fonts = fonts[0usize..1usize]
    if os.NATIVE_SEPARATOR == 92u8 {
        let (tahoma, tahoma_error) = fs.read_file(a, "C:/Windows/Fonts/tahoma.ttf", 16777216usize)
        check(tahoma_error == ok, 24)
        fonts[1usize] = shape.Font { id: 8u32, data: tahoma, face_index: 0u32 }
        check(scene.register_font(&renderer, fonts[1usize]) == ok, 25)
        // Tahoma Bold (id 10): the product and version labels
        let (tahoma_bold, tahoma_bold_error) = fs.read_file(a, "C:/Windows/Fonts/tahomabd.ttf", 16777216usize)
        check(tahoma_bold_error == ok, 24)
        fonts[2usize] = shape.Font { id: 10u32, data: tahoma_bold, face_index: 0u32 }
        check(scene.register_font(&renderer, fonts[2usize]) == ok, 25)
        theme_fonts = fonts[0usize..3usize]
    }
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 4096usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 16384usize })
    check(runtime_error == ok, 26)
    var runtime = made_runtime
    let theme = control.Theme { tokens: &tokens, fonts: theme_fonts, language: "", runtime: &runtime }
    let (made_harness, harness_error) = testing.harness(a, &runtime, 1300u32, 900u32, 1.0)
    check(harness_error == ok, 27)
    var harness = made_harness
    if os.NATIVE_SEPARATOR == 92u8 { scene.set_text_aa(.ClearType) }
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 4194304usize)
    check(frame_error == ok, 28)
    var frame = mem.arena_from(frame_bytes)
    var now = 1000000000i64


    // the deck of the capture: a new deck, no cards, no colours, Standard, Modern and Extended banned, Legacy and Vintage legal
    var dp: deckprops.DeckProps = zero
    dp.format = "MTG Studio"
    dp.path = "C:\\Users\\gaddl\\Desktop\\New Deck.deck"
    dp.general = [9]str{ "New Deck", "gaddl", "", "10/11/2026", "10/11/2026", "1.0", "", "C:\\Users\\gaddl\\Desktop\\New...", "MTG Studio (Xml)" }
    dp.quantities = [5]i64{ 12i64, 0i64, 2i64, 8i64, 2i64 }
    dp.colors = 29u8
    dp.archetype = "Unspecified"
    dp.strategy = "Very Aggressive"
    dp.strategy_at = 0usize
    dp.legality = [5]u8{ 1u8, 1u8, 1u8, 0u8, 0u8 }
    screens.deckprops = &dp
    mtg.show_deck_properties(&grid)
    mem.reset(&frame, 0usize)
    let (root, build_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(build_error == ok && settle(&harness, root, now) == ok, 98)
    // the counts are against a Windows ClearType capture
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/deck-properties@1x.png", 8usize, 31usize, 32usize, 52usize, "deckprops off ", DECKPROPS_CEILING), 99) }
    if os.NATIVE_SEPARATOR == 92u8 { check(land_ink(&harness, a), 104) }
    // a tap on the Computed category's caption shuts it
    check(dp.shut[1usize] == 0u8, 105)
    check(tap_key(&harness, &runtime, collection.property_group_heading_key(grid.key + dg.MENU_KEY + 853400u64, "Computed")), 106)
    check(dp.shut[1usize] == 1u8, 107)
    // OK closes the window
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 853401u64), 103)
    check(grid.app_open == 0u8, 104)
    mtg.show_deck_properties(&grid)
    mem.reset(&frame, 0usize)
    let (again_root, again_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(again_error == ok && settle(&harness, again_root, now + 30000000000i64) == ok, 199)
    // the buttons hovered, pressed and focused, against v3's state captures (Windows ClearType)
    if os.NATIVE_SEPARATOR == 92u8 {
        let off0 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853401u64, "docs/ui/looks/ref/windows/states/hover-button-deck-properties-ok@1x.png", 0u8, 24usize, 21usize, now + 31000000000i64)
        say("hover-button-deck-properties-ok off ", off0)
        check(off0 <= 490usize, 200)
        let off1 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853401u64, "docs/ui/looks/ref/windows/states/button-pressed-deck-properties-ok@1x.png", 1u8, 24usize, 21usize, now + 32000000000i64)
        say("button-pressed-deck-properties-ok off ", off1)
        check(off1 <= 730usize, 201)
    }
    // the property grid's rows, captions and category acted on, against v3's state captures (Windows ClearType)
    if os.NATIVE_SEPARATOR == 92u8 {
        mtg.show_deck_properties(&grid)
        let (spare_bytes, spare_error) = mem.alloc[u8](a, 33554432usize)
        check(spare_error == ok, 209)
        var spare = mem.arena_from(spare_bytes)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part0 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-deck-properties-rest@1x.png", 8usize, 31usize, 348usize, 513usize, 2usize, 2usize, 0u8, now + 41000000000i64)
        say("dialog-deck-properties-rest off ", part0)
        check(part0 <= 28680usize, 210)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part1 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-deck-properties-rest@1x.png", 8usize, 31usize, 348usize, 513usize, 2usize, 2usize, 0u8, now + 42000000000i64)
        say("hover-deck-properties-rest off ", part1)
        check(part1 <= 28680usize, 211)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part2 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-vertical-grid-row-deck-properties-name@1x.png", 8usize, 31usize, 348usize, 513usize, 75usize, 111usize, 0u8, now + 43000000000i64)
        say("hover-vertical-grid-row-deck-properties-name off ", part2)
        check(part2 <= 28680usize, 212)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part3 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-vertical-grid-caption-deck-properties-author@1x.png", 8usize, 31usize, 348usize, 513usize, 75usize, 130usize, 0u8, now + 44000000000i64)
        say("hover-vertical-grid-caption-deck-properties-author off ", part3)
        check(part3 <= 28680usize, 213)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part4 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-vertical-grid-category-deck-properties-general@1x.png", 8usize, 31usize, 348usize, 513usize, 55usize, 91usize, 0u8, now + 45000000000i64)
        say("hover-vertical-grid-category-deck-properties-general off ", part4)
        check(part4 <= 28680usize, 214)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part5 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-vertical-grid-row-deck-properties-description@1x.png", 8usize, 31usize, 348usize, 513usize, 75usize, 225usize, 0u8, now + 46000000000i64)
        say("hover-vertical-grid-row-deck-properties-description off ", part5)
        check(part5 <= 28680usize, 215)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part6 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-vertical-grid-combo-deck-properties-archetype@1x.png", 8usize, 31usize, 348usize, 513usize, 250usize, 362usize, 0u8, now + 47000000000i64)
        say("hover-vertical-grid-combo-deck-properties-archetype off ", part6)
        check(part6 <= 28680usize, 216)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part7 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/vertical-grid-row-focused-deck-properties-name@1x.png", 8usize, 31usize, 348usize, 513usize, 250usize, 111usize, 2u8, now + 48000000000i64)
        say("vertical-grid-row-focused-deck-properties-name off ", part7)
        check(part7 <= 29080usize, 217)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part8 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/vertical-grid-row-selected-deck-properties-author@1x.png", 8usize, 31usize, 348usize, 513usize, 75usize, 130usize, 2u8, now + 49000000000i64)
        say("vertical-grid-row-selected-deck-properties-author off ", part8)
        check(part8 <= 33680usize, 218)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part9 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/vertical-grid-editor-open-deck-properties-description@1x.png", 8usize, 31usize, 348usize, 513usize, 250usize, 225usize, 2u8, now + 50000000000i64)
        say("vertical-grid-editor-open-deck-properties-description off ", part9)
        check(part9 <= 33690usize, 219)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part10 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/vertical-grid-editor-combo-deck-properties-archetype@1x.png", 8usize, 31usize, 348usize, 513usize, 250usize, 362usize, 2u8, now + 51000000000i64)
        say("vertical-grid-editor-combo-deck-properties-archetype off ", part10)
        check(part10 <= 33750usize, 220)
        dp.shut[0usize] = 0u8
        dp.shut[1usize] = 0u8
        let part11 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/vertical-grid-category-pressed-deck-properties-general@1x.png", 8usize, 31usize, 348usize, 513usize, 55usize, 91usize, 2u8, now + 52000000000i64)
        say("vertical-grid-category-pressed-deck-properties-general off ", part11)
        check(part11 <= 17280usize, 221)
    }
    // a tap on a row's caption picks the row
    mtg.show_deck_properties(&grid)
    dp.shut[0usize] = 0u8
    dp.shut[1usize] = 0u8
    dp.selected = 0usize
    mem.reset(&frame, 0usize)
    let (pick_root, pick_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(pick_error == ok && settle(&harness, pick_root, now + 80000000000i64) == ok, 240)
    var on_author = testing.pointer_at(99.0, 151.0)
    check(testing.send(&harness, input.Event { PointerDown: on_author }) == ok, 241)
    on_author.buttons = 0u32
    check(testing.send(&harness, input.Event { PointerUp: on_author }) == ok, 242)
    check(dp.selected == 1usize, 243)
    os.exit(0)
    ret ok
}
