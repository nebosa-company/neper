// MTG Studio's Deck Legality window (examples/mtg, mtg.legality) against the v3 capture: the structural pixels off, the
// results page drawn by e.ui.html_view in the sunken panel, and a tap on Close.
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
use e.ui.widget

use mtg.screens as mtg
use mtg.legality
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

// v3 underlines the mnemonic of each Statistics tab label (the C of Colors): seven dark pixels on one row, which no run of 11 sees
const LEGALITY_CEILING: usize = 41000usize

// Green (#008000) and maroon (#800000) pixels of the verdict page, inside the sunken panel.
fn page_ink(h: *testing.Harness, a: *mem.Arena) -> bool {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret false }
    var green = 0usize
    var maroon = 0usize
    var y = 150usize
    while y < 450usize {
        var x = 60usize
        while x < 560usize {
            let px = shot.pixels[y * shot.stride + x * 4usize..y * shot.stride + x * 4usize + 3usize]
            let r = usize(px[0usize])
            let g = usize(px[1usize])
            let b = usize(px[2usize])
            if r < 60usize && g > 90usize && g < 170usize && b < 60usize { green += 1usize }
            if r > 100usize && r < 160usize && g < 40usize && b < 40usize { maroon += 1usize }
            x += 1usize
        }
        y += 1usize
    }
    say("green ", green)
    say("maroon ", maroon)
    // off Windows the page has no bold face, so the thin "NOT LEGAL" strokes leave fewer solid pixels
    var need = 40usize
    if os.NATIVE_SEPARATOR != 92u8 { need = 10usize }
    ret green > need && maroon > need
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
    let point = testing.pointer_at(f32(px + 23usize), f32(py + 21usize))
    mem.reset(frame, 0usize)
    let (shown, shown_error) = dg.build(frame, grid, theme, 1280.0)
    if shown_error != ok || settle(h, shown, at - 500000000i64) != ok { ret 99999999usize }
    if mode == 0u8 && testing.hover(h, f32(px + 23usize), f32(py + 21usize)) != ok { ret 99999999usize }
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
                var d = i32(shot.pixels[(y + 21usize + dy) * usize(shot.stride) + (x + 23usize + dx) * 4usize + k]) - i32(decoded.pixels[(y + dy) * usize(decoded.stride) + (x + dx) * 4usize + k])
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
    let (fonts, fonts_error) = mem.alloc[shape.Font](a, 2usize)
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
        theme_fonts = fonts[0usize..2usize]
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

    // the fonts of the page: Verdana where it exists (the capture's), Cantarell elsewhere
    let (made_set, set_error) = fontset.new(a)
    check(set_error == ok, 90)
    var page_fonts = made_set
    var regular_path: str = "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf"
    var family: str = "Cantarell"
    if os.NATIVE_SEPARATOR == 92u8 {
        regular_path = "C:/Windows/Fonts/verdana.ttf"
        family = "Verdana"
    }
    let (regular, regular_error) = fs.read_file(a, regular_path, 16777216usize)
    check(regular_error == ok, 91)
    check(fontset.add(&page_fonts, family, 400u32, false, regular, 0u32) == ok, 92)
    if os.NATIVE_SEPARATOR == 92u8 {
        let (bold, bold_error) = fs.read_file(a, "C:/Windows/Fonts/verdanab.ttf", 16777216usize)
        check(bold_error == ok, 93)
        check(fontset.add(&page_fonts, family, 700u32, false, bold, 0u32) == ok, 94)
    }
    fontset.set_generic(&page_fonts, "sans-serif", family)
    // the renderer draws a page's glyphs from the faces it has been given
    check(scene.register_font(&renderer, page_fonts.faces.items[0usize].font) == ok, 100)
    if os.NATIVE_SEPARATOR == 92u8 { check(scene.register_font(&renderer, page_fonts.faces.items[1usize].font) == ok, 101) }

    // the verdict of the capture: Standard, nine rules passed, not legal
    var lg: legality.Legality = zero
    lg.format = "Standard"
    lg.legal = false
    lg.updated = "Last update on October 10, 2026"
    let cards: [9]str = [9]str{ "Jet Collector", "Euru, Acorn Scrounger", "Dust to Dust", "Chaos Warp", "Chromatic Lantern", "Fellwar Stone", "Jeweled Amulet", "Mind Stone", "Swiftfoot Boots" }
    var r = 0usize
    while r < 9usize {
        let (sb, sb_error) = str.builder(a, 256usize)
        check(sb_error == ok, 95)
        var said = sb
        check(str.push(&said, "Not more than 4 copies of ") == ok && str.push(&said, cards[r]) == ok && str.push(&said, " are allowed in deck. You have 1 copy of ") == ok && str.push(&said, cards[r]) == ok && str.push(&said, ".") == ok, 95)
        lg.rules[r] = legality.Rule { passed: true, text: str.done(&said) }
        r += 1usize
    }
    lg.n = 9usize
    let (page_bytes, page_bytes_error) = mem.alloc[u8](a, 67108864usize)
    check(page_bytes_error == ok, 96)
    var page_arena = mem.arena_from(page_bytes)
    check(legality.open_page(&page_arena, &lg, &page_fonts) == ok, 97)
    screens.legality = &lg
    mtg.show_legality(&grid)
    mem.reset(&frame, 0usize)
    let (root, build_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(build_error == ok && settle(&harness, root, now) == ok, 98)
    // the page's own CSS reaches the pixels: bold green "Passed." and the dark-red "NOT LEGAL"
    check(page_ink(&harness, a), 102)
    // the counts are against a Windows ClearType capture
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/deck-legality@1x.png", 8usize, 31usize, 31usize, 52usize, "legality off ", LEGALITY_CEILING), 99) }
    // Close closes the window
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 853201u64), 103)
    check(grid.app_open == 0u8, 104)
    mtg.show_legality(&grid)
    mem.reset(&frame, 0usize)
    let (again_root, again_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(again_error == ok && settle(&harness, again_root, now + 30000000000i64) == ok, 199)
    // the buttons hovered, pressed and focused, against v3's state captures (Windows ClearType)
    if os.NATIVE_SEPARATOR == 92u8 {
        let off0 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853201u64, "docs/ui/looks/ref/windows/states/hover-button-deck-legality-close@1x.png", 0u8, 23usize, 21usize, now + 31000000000i64)
        say("hover-button-deck-legality-close off ", off0)
        check(off0 <= 730usize, 200)
        let off1 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853201u64, "docs/ui/looks/ref/windows/states/button-pressed-deck-legality-close@1x.png", 1u8, 23usize, 21usize, now + 32000000000i64)
        say("button-pressed-deck-legality-close off ", off1)
        check(off1 <= 850usize, 201)
        let off2 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853000u64, "docs/ui/looks/ref/windows/states/hover-button-deck-legality-standard@1x.png", 0u8, 23usize, 21usize, now + 33000000000i64)
        say("hover-button-deck-legality-standard off ", off2)
        check(off2 <= 560usize, 202)
        let off3 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853000u64, "docs/ui/looks/ref/windows/states/button-pressed-deck-legality-standard@1x.png", 1u8, 23usize, 21usize, now + 34000000000i64)
        say("button-pressed-deck-legality-standard off ", off3)
        check(off3 <= 570usize, 203)
        let off4 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853001u64, "docs/ui/looks/ref/windows/states/hover-button-deck-legality-modern@1x.png", 0u8, 23usize, 21usize, now + 35000000000i64)
        say("hover-button-deck-legality-modern off ", off4)
        check(off4 <= 570usize, 204)
        let off5 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853001u64, "docs/ui/looks/ref/windows/states/button-focused-deck-legality-modern@1x.png", 2u8, 23usize, 21usize, now + 36000000000i64)
        say("button-focused-deck-legality-modern off ", off5)
        check(off5 <= 760usize, 205)
    }
    // the dialog under the pointer against v3's state captures (Windows ClearType)
    if os.NATIVE_SEPARATOR == 92u8 {
        let (spare_bytes, spare_error) = mem.alloc[u8](a, 16777216usize)
        check(spare_error == ok, 209)
        var spare = mem.arena_from(spare_bytes)
        let part0 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-deck-legality-rest@1x.png", 8usize, 31usize, 539usize, 447usize, 2usize, 2usize, 0u8, now + 41000000000i64)
        say("dialog-deck-legality-rest off ", part0)
        check(part0 <= 73270usize, 230)
        let part1 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-deck-legality-rest@1x.png", 8usize, 31usize, 539usize, 447usize, 2usize, 2usize, 0u8, now + 42000000000i64)
        say("hover-deck-legality-rest off ", part1)
        check(part1 <= 73270usize, 231)
    }
    os.exit(0)
    ret ok
}
