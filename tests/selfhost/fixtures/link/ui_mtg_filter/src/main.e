// MTG Studio's Filter Card Pool window (examples/mtg, mtg.filter) against the v3 capture: the structural pixels off, the
// results page drawn by e.ui.html_view in the sunken panel, and taps on Formats and OK.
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
use mtg.filtertree as ft
use mtg.filter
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
const FILTER_CEILING: usize = 79500usize

// Black pixels of the page's bold heading, inside the sunken panel on the right.
fn page_ink(h: *testing.Harness, a: *mem.Arena) -> bool {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret false }
    var dark = 0usize
    var y = 100usize
    while y < 140usize {
        var x = 350usize
        while x < 600usize {
            let px = shot.pixels[y * shot.stride + x * 4usize..y * shot.stride + x * 4usize + 3usize]
            if usize(px[0usize]) < 90usize && usize(px[1usize]) < 90usize && usize(px[2usize]) < 90usize { dark += 1usize }
            x += 1usize
        }
        y += 1usize
    }
    say("dark ", dark)
    ret dark > 40usize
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

    var f: filter.Filter = zero
    let (page_bytes, page_bytes_error) = mem.alloc[u8](a, 67108864usize)
    check(page_bytes_error == ok, 96)
    var page_arena = mem.arena_from(page_bytes)
    check(filter.open_page(&page_arena, &f, &page_fonts) == ok, 97)
    screens.filter = &f
    mtg.show_filter(&grid)
    mem.reset(&frame, 0usize)
    let (root, build_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(build_error == ok && settle(&harness, root, now) == ok, 98)
    // the page's own CSS reaches the pixels: the bold heading in black ink
    check(page_ink(&harness, a), 102)
    // the counts are against a Windows ClearType capture
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/search-filter-top@1x.png", 8usize, 31usize, 31usize, 52usize, "filter off ", FILTER_CEILING), 99) }
    // the Filter Collection capture: the same page under the other title
    f.collection = true
    mem.reset(&frame, 0usize)
    let (held_root, held_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(held_error == ok && settle(&harness, held_root, now) == ok, 108)
    // the count cannot tell the titles apart, so the title is asked for by its text
    check(testing.by_text(&harness, "Filter Collection").count != 0usize && testing.by_text(&harness, "Filter Card Pool").count == 0usize, 110)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/search-filter-bottom@1x.png", 8usize, 31usize, 31usize, 52usize, "collection off ", FILTER_CEILING), 109) }
    // Formats is picked by a tap on it, and OK closes the window
    check(f.mode == 0u8, 105)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 853511u64), 106)
    check(f.mode == 1u8, 107)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 853552u64), 103)
    check(grid.app_open == 0u8, 104)
    mtg.show_filter(&grid)
    mem.reset(&frame, 0usize)
    let (again_root, again_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(again_error == ok && settle(&harness, again_root, now + 30000000000i64) == ok, 199)
    // the buttons hovered, pressed and focused, against v3's state captures (Windows ClearType)
    if os.NATIVE_SEPARATOR == 92u8 {
        let off0 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853552u64, "docs/ui/looks/ref/windows/states/hover-button-filter-ok@1x.png", 0u8, 23usize, 21usize, now + 31000000000i64)
        say("hover-button-filter-ok off ", off0)
        check(off0 <= 750usize, 200)
        let off1 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853552u64, "docs/ui/looks/ref/windows/states/button-pressed-filter-ok@1x.png", 1u8, 23usize, 21usize, now + 32000000000i64)
        say("button-pressed-filter-ok off ", off1)
        check(off1 <= 830usize, 201)
        let off2 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853550u64, "docs/ui/looks/ref/windows/states/hover-button-filter-clear@1x.png", 0u8, 23usize, 21usize, now + 33000000000i64)
        say("hover-button-filter-clear off ", off2)
        check(off2 <= 750usize, 202)
        let off3 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853550u64, "docs/ui/looks/ref/windows/states/button-pressed-filter-clear@1x.png", 1u8, 23usize, 21usize, now + 34000000000i64)
        say("button-pressed-filter-clear off ", off3)
        check(off3 <= 910usize, 203)
        let off4 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853530u64, "docs/ui/looks/ref/windows/states/hover-button-filter-all@1x.png", 0u8, 23usize, 21usize, now + 35000000000i64)
        say("hover-button-filter-all off ", off4)
        check(off4 <= 640usize, 204)
        let off5 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853530u64, "docs/ui/looks/ref/windows/states/button-pressed-filter-all@1x.png", 1u8, 23usize, 21usize, now + 36000000000i64)
        say("button-pressed-filter-all off ", off5)
        check(off5 <= 810usize, 205)
        let off6 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853532u64, "docs/ui/looks/ref/windows/states/hover-button-filter-invert@1x.png", 0u8, 23usize, 21usize, now + 37000000000i64)
        say("hover-button-filter-invert off ", off6)
        check(off6 <= 780usize, 206)
        let off7 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853532u64, "docs/ui/looks/ref/windows/states/button-focused-filter-invert@1x.png", 2u8, 23usize, 21usize, now + 38000000000i64)
        say("button-focused-filter-invert off ", off7)
        check(off7 <= 930usize, 207)
    }
    // the dialog with its tree, radios, tabs and scroll bar acted on, against v3's state captures (Windows ClearType)
    if os.NATIVE_SEPARATOR == 92u8 {
        let (spare_bytes, spare_error) = mem.alloc[u8](a, 33554432usize)
        check(spare_error == ok, 719)
        f.mode = 0u8
        f.collection = false
        var spare = mem.arena_from(spare_bytes)
        ft.set_state(false, false)
        let part0 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-filter-rest@1x.png", 8usize, 31usize, 692usize, 450usize, 2usize, 2usize, 0u8, now + 31000000000i64)
        say("dialog-filter-rest off ", part0)
        check(part0 <= 55320usize, 210)
        ft.set_state(false, false)
        let part1 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-filter-rest@1x.png", 8usize, 31usize, 692usize, 450usize, 2usize, 2usize, 0u8, now + 32000000000i64)
        say("hover-filter-rest off ", part1)
        check(part1 <= 55320usize, 211)
        ft.set_state(false, false)
        let part2 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-radio-filter-blocks@1x.png", 8usize, 31usize, 692usize, 450usize, 28usize, 74usize, 0u8, now + 33000000000i64)
        say("hover-radio-filter-blocks off ", part2)
        check(part2 <= 55320usize, 212)
        ft.set_state(false, false)
        let part3 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-radio-filter-formats@1x.png", 8usize, 31usize, 692usize, 450usize, 115usize, 74usize, 0u8, now + 34000000000i64)
        say("hover-radio-filter-formats off ", part3)
        check(part3 <= 55320usize, 213)
        ft.set_state(true, true)
        let part4 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/radio-pressed-filter-blocks@1x.png", 8usize, 31usize, 692usize, 450usize, 28usize, 74usize, 1u8, now + 35000000000i64)
        say("radio-pressed-filter-blocks off ", part4)
        check(part4 <= 68720usize, 214)
        ft.set_state(true, true)
        let part5 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/radio-pressed-filter-formats@1x.png", 8usize, 31usize, 692usize, 450usize, 115usize, 74usize, 1u8, now + 36000000000i64)
        say("radio-pressed-filter-formats off ", part5)
        check(part5 <= 68690usize, 215)
        ft.set_state(true, true)
        let part6 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/radio-focused-filter-blocks@1x.png", 8usize, 31usize, 692usize, 450usize, 28usize, 74usize, 2u8, now + 37000000000i64)
        say("radio-focused-filter-blocks off ", part6)
        check(part6 <= 68750usize, 216)
        ft.set_state(false, false)
        let part7 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-tab-filter-blocks-selected@1x.png", 8usize, 31usize, 692usize, 450usize, 77usize, 43usize, 0u8, now + 38000000000i64)
        say("hover-tab-filter-blocks-selected off ", part7)
        check(part7 <= 55270usize, 217)
        ft.set_state(false, false)
        let part8 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-tab-filter-cards@1x.png", 8usize, 31usize, 692usize, 450usize, 167usize, 43usize, 0u8, now + 39000000000i64)
        say("hover-tab-filter-cards off ", part8)
        check(part8 <= 55270usize, 218)
        ft.set_state(false, false)
        let part9 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-tab-filter-options@1x.png", 8usize, 31usize, 692usize, 450usize, 212usize, 43usize, 0u8, now + 40000000000i64)
        say("hover-tab-filter-options off ", part9)
        check(part9 <= 55270usize, 219)
        ft.set_state(false, false)
        let part10 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-tree-list-row-filter@1x.png", 8usize, 31usize, 692usize, 450usize, 150usize, 133usize, 0u8, now + 41000000000i64)
        say("hover-tree-list-row-filter off ", part10)
        check(part10 <= 55270usize, 220)
        ft.set_state(false, false)
        let part11 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-tree-list-checkbox-filter@1x.png", 8usize, 31usize, 692usize, 450usize, 44usize, 133usize, 0u8, now + 42000000000i64)
        say("hover-tree-list-checkbox-filter off ", part11)
        check(part11 <= 55270usize, 221)
        ft.set_state(false, false)
        let part12 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-tree-list-expander-filter@1x.png", 8usize, 31usize, 692usize, 450usize, 28usize, 133usize, 0u8, now + 43000000000i64)
        say("hover-tree-list-expander-filter off ", part12)
        check(part12 <= 55270usize, 222)
        ft.set_state(false, false)
        let part13 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/tree-list-row-selected-focused-filter@1x.png", 8usize, 31usize, 692usize, 450usize, 150usize, 133usize, 2u8, now + 44000000000i64)
        say("tree-list-row-selected-focused-filter off ", part13)
        check(part13 <= 55220usize, 223)
        ft.set_state(false, false)
        let part14 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/tree-list-row-selected-unfocused-filter@1x.png", 8usize, 31usize, 692usize, 450usize, 150usize, 133usize, 2u8, now + 45000000000i64)
        say("tree-list-row-selected-unfocused-filter off ", part14)
        check(part14 <= 55220usize, 224)
        ft.set_state(true, false)
        let part15 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/tree-list-checkbox-pressed-filter@1x.png", 8usize, 31usize, 692usize, 450usize, 44usize, 133usize, 2u8, now + 46000000000i64)
        say("tree-list-checkbox-pressed-filter off ", part15)
        check(part15 <= 55310usize, 225)
        ft.set_state(true, true)
        let part16 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/tree-list-expander-pressed-filter@1x.png", 8usize, 31usize, 692usize, 450usize, 28usize, 133usize, 2u8, now + 47000000000i64)
        say("tree-list-expander-pressed-filter off ", part16)
        check(part16 <= 69670usize, 226)
        ft.set_state(false, false)
        let part17 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-scroll-bar-thumb-filter-tree@1x.png", 8usize, 31usize, 692usize, 450usize, 318usize, 160usize, 0u8, now + 48000000000i64)
        say("hover-scroll-bar-thumb-filter-tree off ", part17)
        check(part17 <= 55250usize, 227)
        ft.set_state(false, false)
        let part18 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-scroll-bar-track-filter-tree@1x.png", 8usize, 31usize, 692usize, 450usize, 318usize, 300usize, 0u8, now + 49000000000i64)
        say("hover-scroll-bar-track-filter-tree off ", part18)
        check(part18 <= 55250usize, 228)
        ft.set_state(true, true)
        let part19 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/scroll-bar-thumb-pressed-filter-tree@1x.png", 8usize, 31usize, 692usize, 450usize, 318usize, 160usize, 2u8, now + 50000000000i64)
        say("scroll-bar-thumb-pressed-filter-tree off ", part19)
        check(part19 <= 72270usize, 229)
        ft.set_state(false, false)
        let part20 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-splitter-filter@1x.png", 8usize, 31usize, 692usize, 450usize, 336usize, 250usize, 0u8, now + 51000000000i64)
        say("hover-splitter-filter off ", part20)
        check(part20 <= 55230usize, 230)
        ft.set_state(true, true)
        let part21 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/splitter-pressed-filter@1x.png", 8usize, 31usize, 692usize, 450usize, 336usize, 250usize, 1u8, now + 52000000000i64)
        say("splitter-pressed-filter off ", part21)
        check(part21 <= 68730usize, 231)
        ft.set_state(true, true)
        let part22 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-filter-after@1x.png", 8usize, 31usize, 692usize, 450usize, 2usize, 2usize, 0u8, now + 53000000000i64)
        say("dialog-filter-after off ", part22)
        check(part22 <= 72060usize, 232)
        f.tab = 0u8
        ft.set_state(true, true)
        let page0 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/tab-selected-filter-cards@1x.png", 8usize, 31usize, 692usize, 450usize, 167usize, 43usize, 2u8, now + 70000000000i64)
        say("tab-selected-filter-cards off ", page0)
        check(page0 <= 63200usize, 240)
        f.tab = 0u8
        ft.set_state(true, true)
        let page1 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/tab-selected-filter-options@1x.png", 8usize, 31usize, 692usize, 450usize, 212usize, 43usize, 2u8, now + 71000000000i64)
        say("tab-selected-filter-options off ", page1)
        check(page1 <= 28870usize, 241)
        f.tab = 0u8
    }
    // the tree answers the pointer: the plus box opens Core Sets, the check box ticks it, a row is picked
    ft.set_state(false, false)
    f.tab = 0u8
    let at_x: [3]f32 = [3]f32{ 51.0, 67.0, 173.0 }
    let at_y: [3]f32 = [3]f32{ 154.0, 154.0, 137.0 }
    var click = 0usize
    while click < 3usize {
        mem.reset(&frame, 0usize)
        let (tree_root, tree_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(tree_error == ok && settle(&harness, tree_root, now + 90000000000i64 + i64(click) * 1000000000i64) == ok, 250)
        var point = testing.pointer_at(at_x[click], at_y[click])
        check(testing.send(&harness, input.Event { PointerDown: point }) == ok, 251)
        point.buttons = 0u32
        check(testing.send(&harness, input.Event { PointerUp: point }) == ok, 252)
        if click == 0usize { check(ft.is_expanded(), 253) }
        if click == 1usize { check(ft.checked_two(), 254) }
        if click == 2usize { check(ft.selected() == 1u64, 255) }
        click += 1usize
    }
    // each tab of the Additional group is picked by a tap on it
    f.tab = 1u8
    var sub = 1usize
    while sub < 6usize {
        mem.reset(&frame, 0usize)
        let (strip_root, strip_root_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(strip_root_error == ok && settle(&harness, strip_root, now + 100000000000i64 + i64(sub) * 2000000000i64) == ok, 180)
        let (tab_at, tab_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 853610u64 + 1u64 + u64(sub)).element)
        check(tab_found, 181)
        var point = testing.pointer_at(tab_at.x + tab_at.width * 0.5, tab_at.y + tab_at.height * 0.5)
        check(testing.send(&harness, input.Event { PointerDown: point }) == ok, 182)
        point.buttons = 0u32
        check(testing.send(&harness, input.Event { PointerUp: point }) == ok, 183)
        check(usize(f.sub) == sub, 184)
        mem.reset(&frame, 0usize)
        let (sub_root, sub_root_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sub_root_error == ok && settle(&harness, sub_root, now + 101000000000i64 + i64(sub) * 2000000000i64) == ok, 189)
        // the Abilities tab holds the library's list box for the chosen abilities
        if sub == 5usize {
            mem.reset(&frame, 0usize)
            let (ab, abe) = dg.build(&frame, &grid, &theme, 1280.0)
            check(abe == ok && settle(&harness, ab, now + 150000000000i64) == ok, 198)
            check(testing.by_text(&harness, "Chosen abilities").count > 0usize, 199)
        }
        sub += 1usize
    }
    os.exit(0)
    ret ok
}
