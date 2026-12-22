// MTG Studio's About window (examples/mtg, mtg.about) against the v3 capture: the structural pixels off, the artwork drawn
// from the application's texture, the Details tab, and a tap on OK.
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
use mtg.about
use mtg.apptheme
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

const ABOUT_CEILING: usize = 9600usize

// The artwork's dark pixels in its framed panel (x 250 to 450, y 62 to 330 of the capture's frame).
fn logo_ink(h: *testing.Harness, a: *mem.Arena) -> bool {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret false }
    var dark = 0usize
    var y = 70usize
    while y < 320usize {
        var x = 260usize
        while x < 440usize {
            let px = shot.pixels[y * shot.stride + x * 4usize..y * shot.stride + x * 4usize + 3usize]
            if usize(px[0usize]) < 150usize && usize(px[1usize]) < 150usize && usize(px[2usize]) < 170usize { dark += 1usize }
            x += 1usize
        }
        y += 1usize
    }
    say("logo dark ", dark)
    ret dark > 2000usize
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


    // the artwork: v3's logo.png, decoded and uploaded the way an application would
    let (logo_data, logo_read_error) = fs.read_file(a, "tests/selfhost/fixtures/link/ui_mtg_about/assets/logo.png", 4194304usize)
    check(logo_read_error == ok, 90)
    var logo_source = io.SliceReader { data: logo_data, off: 0usize }
    let (logo, logo_decode_error) = png.decode(a, io.slice_reader(&logo_source), png.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64, verify_crc: true })
    check(logo_decode_error == ok, 91)
    let (logo_view, logo_view_error) = image.make_const(logo.pixels, logo.width, logo.height, logo.stride, .Rgba8, .Straight)
    check(logo_view_error == ok, 92)
    let (texture, texture_error) = scene.upload_image(&renderer, logo_view)
    check(texture_error == ok, 93)

    var ab: about.About = zero
    ab.version = "version 3.235.0"
    ab.logo = texture
    screens.about = &ab
    mtg.show_about(&grid)
    mem.reset(&frame, 0usize)
    let (root, build_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(build_error == ok && settle(&harness, root, now) == ok, 98)
    check(logo_ink(&harness, a), 102)
    // the counts are against a Windows ClearType capture
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/help-about@1x.png", 8usize, 31usize, 31usize, 52usize, "about off ", ABOUT_CEILING), 99) }
    // the Details tab hides the artwork
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 853300u64 + 2u64), 105)
    check(ab.tab == 1u8, 106)
    // OK closes the window
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 853303u64), 103)
    check(grid.app_open == 0u8, 104)
    // the application's dark palette: the dialog body is dark, no longer #F0F0F0
    apptheme.set_dark(true)
    let dark_tokens = apptheme.tokens()
    let dark_theme = control.Theme { tokens: &dark_tokens, fonts: theme_fonts, language: "", runtime: &runtime }
    mtg.show_about(&grid)
    mem.reset(&frame, 0usize)
    let (dark_root, dark_error) = dg.build(&frame, &grid, &dark_theme, 1280.0)
    check(dark_error == ok && settle(&harness, dark_root, now + 2000000000i64) == ok, 107)
    let (dark_shot, dark_shot_error) = testing.snapshot(&harness, a)
    check(dark_shot_error == ok, 108)
    let dark_px = dark_shot.pixels[200usize * dark_shot.stride + 40usize * 4usize..200usize * dark_shot.stride + 40usize * 4usize + 3usize]
    check(usize(dark_px[0usize]) + usize(dark_px[1usize]) + usize(dark_px[2usize]) < 300usize, 109)
    apptheme.set_dark(false)
    mtg.show_about(&grid)
    mem.reset(&frame, 0usize)
    let (again_root, again_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(again_error == ok && settle(&harness, again_root, now + 4000000000i64) == ok, 110)
    // the buttons hovered, pressed and focused, against v3's state captures (Windows ClearType)
    if os.NATIVE_SEPARATOR == 92u8 {
        let off0 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853303u64, "docs/ui/looks/ref/windows/states/hover-button-about-ok@1x.png", 0u8, 23usize, 21usize, now + 5000000000i64)
        say("hover-button-about-ok off ", off0)
        check(off0 <= 450usize, 200)
        let off1 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 853303u64, "docs/ui/looks/ref/windows/states/button-pressed-about-ok@1x.png", 1u8, 23usize, 21usize, now + 6000000000i64)
        say("button-pressed-about-ok off ", off1)
        check(off1 <= 450usize, 201)
    }
    // the dialog under the pointer against v3's state captures (Windows ClearType)
    if os.NATIVE_SEPARATOR == 92u8 {
        let (spare_bytes, spare_error) = mem.alloc[u8](a, 16777216usize)
        check(spare_error == ok, 209)
        var spare = mem.arena_from(spare_bytes)
        let part0 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-about-rest@1x.png", 8usize, 31usize, 436usize, 333usize, 2usize, 2usize, 0u8, now + 41000000000i64)
        say("dialog-about-rest off ", part0)
        check(part0 <= 54280usize, 210)
        let part1 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-about-rest@1x.png", 8usize, 31usize, 436usize, 333usize, 2usize, 2usize, 0u8, now + 42000000000i64)
        say("hover-about-rest off ", part1)
        check(part1 <= 54280usize, 211)
        let part2 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-label-link-about-support@1x.png", 8usize, 31usize, 436usize, 333usize, 200usize, 300usize, 0u8, now + 43000000000i64)
        say("hover-label-link-about-support off ", part2)
        check(part2 <= 54280usize, 212)
        let part3 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/label-link-pressed-about-support@1x.png", 8usize, 31usize, 436usize, 333usize, 200usize, 300usize, 1u8, now + 44000000000i64)
        say("label-link-pressed-about-support off ", part3)
        check(part3 <= 54280usize, 213)
    }
    os.exit(0)
    ret ok
}
