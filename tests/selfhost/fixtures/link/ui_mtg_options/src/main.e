// MTG Studio's Options pages (examples/mtg, mtg.screens) against the v3 captures: the structural pixels off per page, and a tap on
// a check box of the Interface page.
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

const INTERFACE_CEILING: usize = 29050usize
const DECKS_CEILING: usize = 31760usize
const PASSWORDS_CEILING: usize = 34475usize
const INTERNET_CEILING: usize = 28515usize
const RULES_CEILING: usize = 34100usize
const PRICES_CEILING: usize = 33960usize
const GRIDS_CEILING: usize = 33800usize
const DEFAULTS_CEILING: usize = 30825usize
const CARD_ART_CEILING: usize = 34950usize
const MORPH_CEILING: usize = 32180usize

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
// bounds, (dx, dy) being the window's offset in the harness. Mode 0 hovers it, 1 holds it down, 2 focuses it, 4 hovers its mark 6 px in.
fn button_off(h: *testing.Harness, a: *mem.Arena, frame: *mem.Arena, grid: *dg.Grid, theme: *const control.Theme, runtime: *widget.Runtime, key: widget.Key, path: str, mode: u8, dx: usize, dy: usize, at: i64) -> usize {
    let (box, found) = widget.bounds_of(runtime, testing.by_key(h, key).element)
    if !found { ret 99999999usize }
    let away = testing.pointer_at(2.0, 2.0)
    let mid_x = box.x + box.width * 0.5
    let mid_y = box.y + box.height * 0.5
    if mode == 0u8 && testing.hover(h, mid_x, mid_y) != ok { ret 99999999usize }
    if mode == 4u8 && testing.hover(h, box.x + 6.0, mid_y) != ok { ret 99999999usize }
    // the drop button at the combo's right end: hovered (5) or held (6)
    if mode == 5u8 && testing.hover(h, box.x + box.width - 10.0, mid_y) != ok { ret 99999999usize }
    if mode == 6u8 && testing.send(h, input.Event { PointerDown: testing.pointer_at(box.x + box.width - 10.0, mid_y) }) != ok { ret 99999999usize }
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
    if mode == 1u8 || mode == 6u8 {
        // the pointer leaves before the release, so nothing is clicked
        var up = away
        if testing.send(h, input.Event { PointerMove: up }) != ok { ret 99999999usize }
        up.buttons = 0u32
        if testing.send(h, input.Event { PointerUp: up }) != ok { ret 99999999usize }
    }
    if (mode == 0u8 || mode == 4u8) && testing.hover(h, 2.0, 2.0) != ok { ret 99999999usize }
    ret off
}

// An open combo list against v3's capture of the popup window, which sits under the combo's box.
fn list_off(h: *testing.Harness, a: *mem.Arena, runtime: *widget.Runtime, key: widget.Key, path: str, tag: str) -> usize {
    let (box, found) = widget.bounds_of(runtime, testing.by_key(h, key).element)
    if !found { ret 99999998usize }
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret 99999997usize }
    let (data, read_error) = fs.read_file(a, path, 4194304usize)
    if read_error != ok { ret 99999996usize }
    var source = io.SliceReader { data: data, off: 0usize }
    let (decoded, decode_error) = png.decode(a, io.slice_reader(&source), png.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64, verify_crc: true })
    if decode_error != ok { ret 99999995usize }
    let ax = usize(box.x + 0.5)
    let ay = usize(box.y + box.height + 0.5)
    // the popup's screen position is not in the capture: the best origin within 4 px of the combo's foot
    var best = 99999999usize
    var shift = 0usize
    while shift < 81usize {
        let ox = ax + shift % 9usize - 4usize
        let oy = ay + shift / 9usize - 4usize
        var off = 0usize
        var y = 0usize
        while y < usize(decoded.height) && oy + y < usize(shot.height) {
            var x = 0usize
            while x < usize(decoded.width) && ox + x < usize(shot.width) {
                var k = 0usize
                var worst = 0i32
                while k < 3usize {
                    var d = i32(shot.pixels[(oy + y) * usize(shot.stride) + (ox + x) * 4usize + k]) - i32(decoded.pixels[y * usize(decoded.stride) + x * 4usize + k])
                    if d < 0i32 { d = 0i32 - d }
                    if d > worst { worst = d }
                    k += 1usize
                }
                if worst > 8i32 { off += 1usize }
                x += 1usize
            }
            y += 1usize
        }
        if off < best { best = off }
        shift += 1usize
    }
    ret best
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


    mtg.show_options(&grid)
    screens.sw_page = 0u8
    mem.reset(&frame, 0usize)
    let (root, build_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(build_error == ok && settle(&harness, root, now) == ok, 98)
    // the counts are against a Windows ClearType capture
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/options-01-interface@1x.png", 8usize, 31usize, 31usize, 52usize, "interface off ", INTERFACE_CEILING), 99) }
    // each combo open: the dialog showing it, and the list against v3's popup capture
    if os.NATIVE_SEPARATOR == 92u8 {
        screens.sw_page = 4u8
        screens.opt_drop = 1u8
        mem.reset(&frame, 0usize)
        let (open0, open0_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(open0_error == ok && settle(&harness, open0, now) == ok, 640)
        let combo0 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852540u64, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-options-auth-type@1x.png", 3u8, 23usize, 21usize, now)
        say("open auth-type off ", combo0)
        check(combo0 <= 1310usize, 650)
        let list0 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852540u64, "docs/ui/looks/ref/windows/states/combo-box-open-list-options-auth-type@1x.png", "auth-type")
        say("list auth-type off ", list0)
        check(list0 <= 30usize, 660)
        screens.sw_page = 8u8
        screens.opt_drop = 2u8
        mem.reset(&frame, 0usize)
        let (open1, open1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(open1_error == ok && settle(&harness, open1, now) == ok, 641)
        let combo1 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852590u64, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-options-condition@1x.png", 3u8, 23usize, 21usize, now)
        say("open condition off ", combo1)
        check(combo1 <= 1430usize, 651)
        let list1 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852590u64, "docs/ui/looks/ref/windows/states/combo-box-open-list-options-condition@1x.png", "condition")
        say("list condition off ", list1)
        check(list1 <= 3530usize, 661)
        screens.sw_page = 10u8
        screens.opt_drop = 3u8
        mem.reset(&frame, 0usize)
        let (open2, open2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(open2_error == ok && settle(&harness, open2, now) == ok, 642)
        let combo2 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852635u64, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-options-card-art-position@1x.png", 3u8, 23usize, 21usize, now)
        say("open card-art-position off ", combo2)
        check(combo2 <= 830usize, 652)
        let list2 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852635u64, "docs/ui/looks/ref/windows/states/combo-box-open-list-options-card-art-position@1x.png", "card-art-position")
        say("list card-art-position off ", list2)
        check(list2 <= 1680usize, 662)
        screens.sw_page = 7u8
        screens.opt_drop = 4u8
        mem.reset(&frame, 0usize)
        let (open3, open3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(open3_error == ok && settle(&harness, open3, now) == ok, 643)
        let combo3 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-options-row-color@1x.png", 3u8, 23usize, 21usize, now)
        say("open row-color off ", combo3)
        check(combo3 <= 630usize, 653)
        let list3 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/combo-box-open-list-options-row-color@1x.png", "row-color")
        say("list row-color off ", list3)
        check(list3 <= 3610usize, 663)
        screens.sw_page = 7u8
        screens.opt_drop = 5u8
        mem.reset(&frame, 0usize)
        let (open4, open4_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(open4_error == ok && settle(&harness, open4, now) == ok, 644)
        let combo4 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852710u64, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-options-font-size@1x.png", 3u8, 23usize, 21usize, now)
        say("open font-size off ", combo4)
        check(combo4 <= 280usize, 654)
        let list4 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852710u64, "docs/ui/looks/ref/windows/states/combo-box-open-list-options-font-size@1x.png", "font-size")
        say("list font-size off ", list4)
        check(list4 <= 740usize, 664)
        screens.opt_drop = 0u8
        screens.sw_page = 0u8
        mem.reset(&frame, 0usize)
        let (shut, shut_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(shut_error == ok && settle(&harness, shut, now) == ok, 670)
        let extra_from = a.off
        // each list with the pointer on its rows, then each closed combo with it on the value and the drop button
        screens.sw_page = 4u8
        screens.opt_drop = 1u8
        mem.reset(&frame, 0usize)
        let (again1, again1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(again1_error == ok && settle(&harness, again1, now) == ok, 691)
        let (at1, at1_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852540u64).element)
        check(at1_found, 681)
        let extra0 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852540u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-auth-type-open@1x.png", "auth-type")
        say("hover-list-auth-type-open off ", extra0)
        check(extra0 <= 30usize, 700)
        a.off = extra_from
        check(testing.hover(&harness, at1.x + 20.0, at1.y + at1.height + 1.0 + 7.5) == ok, 671)
        mem.reset(&frame, 0usize)
        let (row1_1, row1_1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row1_1_error == ok && settle(&harness, row1_1, now) == ok, 661)
        let extra1 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852540u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-auth-type-row1@1x.png", "auth-type")
        say("hover-list-auth-type-row1 off ", extra1)
        check(extra1 <= 30usize, 701)
        a.off = extra_from
        check(testing.hover(&harness, at1.x + 20.0, at1.y + at1.height + 1.0 + 22.5) == ok, 671)
        mem.reset(&frame, 0usize)
        let (row1_2, row1_2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row1_2_error == ok && settle(&harness, row1_2, now) == ok, 661)
        let extra2 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852540u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-auth-type-row2@1x.png", "auth-type")
        say("hover-list-auth-type-row2 off ", extra2)
        check(extra2 <= 30usize, 702)
        a.off = extra_from
        // the pointer under the two rows
        check(testing.hover(&harness, at1.x + 20.0, at1.y + at1.height + 1.0 + 37.5) == ok, 671)
        mem.reset(&frame, 0usize)
        let (row1_3, row1_3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row1_3_error == ok && settle(&harness, row1_3, now) == ok, 661)
        let auth3 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852540u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-auth-type-row3@1x.png", "auth-type")
        say("hover-list-auth-type-row3 off ", auth3)
        check(auth3 <= 30usize, 703)
        a.off = extra_from
        check(testing.hover(&harness, at1.x + 20.0, at1.y + at1.height + 1.0 + 22.5) == ok, 671)
        mem.reset(&frame, 0usize)
        let (held1, held1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(held1_error == ok && settle(&harness, held1, now) == ok, 661)
        let extra3 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852540u64, "docs/ui/looks/ref/windows/states/combo-box-open-list-options-auth-type-row2@1x.png", "auth-type")
        say("list-auth-type-row2 off ", extra3)
        check(extra3 <= 30usize, 703)
        a.off = extra_from
        let extra4 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852540u64, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-options-auth-type-row2@1x.png", 3u8, 23usize, 21usize, now)
        say("open-auth-type-row2 off ", extra4)
        check(extra4 <= 1310usize, 704)
        a.off = extra_from
        check(testing.hover(&harness, 2.0, 2.0) == ok, 671)
        screens.opt_drop = 0u8
        mem.reset(&frame, 0usize)
        let (closed1, closed1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(closed1_error == ok && settle(&harness, closed1, now) == ok, 651)
        let extra5 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852540u64, "docs/ui/looks/ref/windows/states/hover-combo-box-drop-options-auth-type@1x.png", 5u8, 23usize, 21usize, now)
        say("hover-drop-auth-type off ", extra5)
        check(extra5 <= 1310usize, 705)
        a.off = extra_from
        let extra6 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852540u64, "docs/ui/looks/ref/windows/states/hover-combo-box-edit-options-auth-type@1x.png", 0u8, 23usize, 21usize, now)
        say("hover-edit-auth-type off ", extra6)
        check(extra6 <= 1290usize, 706)
        a.off = extra_from
        screens.sw_page = 8u8
        screens.opt_drop = 2u8
        mem.reset(&frame, 0usize)
        let (again2, again2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(again2_error == ok && settle(&harness, again2, now) == ok, 692)
        let (at2, at2_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852590u64).element)
        check(at2_found, 682)
        let extra7 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852590u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-condition-open@1x.png", "condition")
        say("hover-list-condition-open off ", extra7)
        check(extra7 <= 3530usize, 707)
        a.off = extra_from
        check(testing.hover(&harness, at2.x + 20.0, at2.y + at2.height + 1.0 + 7.5) == ok, 672)
        mem.reset(&frame, 0usize)
        let (row2_1, row2_1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row2_1_error == ok && settle(&harness, row2_1, now) == ok, 662)
        let extra8 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852590u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-condition-row1@1x.png", "condition")
        say("hover-list-condition-row1 off ", extra8)
        check(extra8 <= 3530usize, 708)
        a.off = extra_from
        check(testing.hover(&harness, at2.x + 20.0, at2.y + at2.height + 1.0 + 112.5) == ok, 672)
        mem.reset(&frame, 0usize)
        let (row2_2, row2_2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row2_2_error == ok && settle(&harness, row2_2, now) == ok, 662)
        let extra9 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852590u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-condition-row2@1x.png", "condition")
        say("hover-list-condition-row2 off ", extra9)
        check(extra9 <= 4200usize, 709)
        a.off = extra_from
        check(testing.hover(&harness, at2.x + 20.0, at2.y + at2.height + 1.0 + 52.5) == ok, 672)
        mem.reset(&frame, 0usize)
        let (held2, held2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(held2_error == ok && settle(&harness, held2, now) == ok, 662)
        let extra10 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852590u64, "docs/ui/looks/ref/windows/states/combo-box-open-list-options-condition-row2@1x.png", "condition")
        say("list-condition-row2 off ", extra10)
        check(extra10 <= 4100usize, 710)
        a.off = extra_from
        let extra11 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852590u64, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-options-condition-row2@1x.png", 3u8, 23usize, 21usize, now)
        say("open-condition-row2 off ", extra11)
        check(extra11 <= 1430usize, 711)
        a.off = extra_from
        check(testing.hover(&harness, at2.x + 20.0, at2.y + at2.height + 1.0 + 217.5) == ok, 672)
        mem.reset(&frame, 0usize)
        let (row2_3, row2_3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row2_3_error == ok && settle(&harness, row2_3, now) == ok, 662)
        let extra12 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852590u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-condition-row3@1x.png", "condition")
        say("hover-list-condition-row3 off ", extra12)
        check(extra12 <= 3860usize, 712)
        a.off = extra_from
        check(testing.hover(&harness, 2.0, 2.0) == ok, 671)
        screens.opt_drop = 0u8
        mem.reset(&frame, 0usize)
        let (closed2, closed2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(closed2_error == ok && settle(&harness, closed2, now) == ok, 652)
        let extra13 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852590u64, "docs/ui/looks/ref/windows/states/hover-combo-box-drop-options-condition@1x.png", 5u8, 23usize, 21usize, now)
        say("hover-drop-condition off ", extra13)
        check(extra13 <= 1440usize, 713)
        a.off = extra_from
        screens.sw_page = 10u8
        screens.opt_drop = 3u8
        mem.reset(&frame, 0usize)
        let (again3, again3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(again3_error == ok && settle(&harness, again3, now) == ok, 693)
        let (at3, at3_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852635u64).element)
        check(at3_found, 683)
        let extra14 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852635u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-card-art-position-open@1x.png", "card-art-position")
        say("hover-list-card-art-position-open off ", extra14)
        check(extra14 <= 1680usize, 714)
        a.off = extra_from
        check(testing.hover(&harness, at3.x + 20.0, at3.y + at3.height + 1.0 + 7.5) == ok, 673)
        mem.reset(&frame, 0usize)
        let (row3_1, row3_1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row3_1_error == ok && settle(&harness, row3_1, now) == ok, 663)
        let extra15 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852635u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-card-art-position-row1@1x.png", "card-art-position")
        say("hover-list-card-art-position-row1 off ", extra15)
        check(extra15 <= 1680usize, 715)
        a.off = extra_from
        check(testing.hover(&harness, at3.x + 20.0, at3.y + at3.height + 1.0 + 22.5) == ok, 673)
        mem.reset(&frame, 0usize)
        let (row3_2, row3_2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row3_2_error == ok && settle(&harness, row3_2, now) == ok, 663)
        let extra16 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852635u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-card-art-position-row2@1x.png", "card-art-position")
        say("hover-list-card-art-position-row2 off ", extra16)
        check(extra16 <= 1830usize, 716)
        a.off = extra_from
        check(testing.hover(&harness, at3.x + 20.0, at3.y + at3.height + 1.0 + 37.5) == ok, 673)
        mem.reset(&frame, 0usize)
        let (held3, held3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(held3_error == ok && settle(&harness, held3, now) == ok, 663)
        let extra17 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852635u64, "docs/ui/looks/ref/windows/states/combo-box-open-list-options-card-art-position-row2@1x.png", "card-art-position")
        say("list-card-art-position-row2 off ", extra17)
        check(extra17 <= 1660usize, 717)
        a.off = extra_from
        let extra18 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852635u64, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-options-card-art-position-row2@1x.png", 3u8, 23usize, 21usize, now)
        say("open-card-art-position-row2 off ", extra18)
        check(extra18 <= 840usize, 718)
        a.off = extra_from
        check(testing.hover(&harness, at3.x + 20.0, at3.y + at3.height + 1.0 + 37.5) == ok, 673)
        mem.reset(&frame, 0usize)
        let (row3_3, row3_3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row3_3_error == ok && settle(&harness, row3_3, now) == ok, 663)
        let extra19 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852635u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-card-art-position-row3@1x.png", "card-art-position")
        say("hover-list-card-art-position-row3 off ", extra19)
        check(extra19 <= 1660usize, 719)
        a.off = extra_from
        check(testing.hover(&harness, 2.0, 2.0) == ok, 671)
        screens.opt_drop = 0u8
        mem.reset(&frame, 0usize)
        let (closed3, closed3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(closed3_error == ok && settle(&harness, closed3, now) == ok, 653)
        let extra20 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852635u64, "docs/ui/looks/ref/windows/states/hover-combo-box-drop-options-card-art-position@1x.png", 5u8, 23usize, 21usize, now)
        say("hover-drop-card-art-position off ", extra20)
        check(extra20 <= 840usize, 720)
        a.off = extra_from
        screens.sw_page = 7u8
        screens.opt_drop = 4u8
        mem.reset(&frame, 0usize)
        let (again4, again4_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(again4_error == ok && settle(&harness, again4, now) == ok, 694)
        let (at4, at4_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852700u64).element)
        check(at4_found, 684)
        let extra21 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-row-color-open@1x.png", "row-color")
        say("hover-list-row-color-open off ", extra21)
        check(extra21 <= 3610usize, 721)
        a.off = extra_from
        check(testing.hover(&harness, at4.x + 20.0, at4.y + at4.height + 1.0 + 6.5) == ok, 674)
        mem.reset(&frame, 0usize)
        let (row4_1, row4_1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row4_1_error == ok && settle(&harness, row4_1, now) == ok, 664)
        let extra22 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-row-color-row1@1x.png", "row-color")
        say("hover-list-row-color-row1 off ", extra22)
        check(extra22 <= 3330usize, 722)
        a.off = extra_from
        check(testing.hover(&harness, at4.x + 20.0, at4.y + at4.height + 1.0 + 19.5) == ok, 674)
        mem.reset(&frame, 0usize)
        let (row4_2, row4_2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row4_2_error == ok && settle(&harness, row4_2, now) == ok, 664)
        let extra23 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-row-color-row2@1x.png", "row-color")
        say("hover-list-row-color-row2 off ", extra23)
        check(extra23 <= 3610usize, 723)
        a.off = extra_from
        check(testing.hover(&harness, at4.x + 20.0, at4.y + at4.height + 1.0 + 32.5) == ok, 674)
        mem.reset(&frame, 0usize)
        let (held4, held4_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(held4_error == ok && settle(&harness, held4, now) == ok, 664)
        let extra24 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/combo-box-open-list-options-row-color-row2@1x.png", "row-color")
        say("list-row-color-row2 off ", extra24)
        check(extra24 <= 3220usize, 724)
        a.off = extra_from
        let extra25 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-options-row-color-row2@1x.png", 3u8, 23usize, 21usize, now)
        say("open-row-color-row2 off ", extra25)
        check(extra25 <= 640usize, 725)
        a.off = extra_from
        check(testing.hover(&harness, at4.x + 20.0, at4.y + at4.height + 1.0 + 32.5) == ok, 674)
        mem.reset(&frame, 0usize)
        let (row4_3, row4_3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row4_3_error == ok && settle(&harness, row4_3, now) == ok, 664)
        let extra26 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-row-color-row3@1x.png", "row-color")
        say("hover-list-row-color-row3 off ", extra26)
        check(extra26 <= 3220usize, 726)
        a.off = extra_from
        check(testing.hover(&harness, 2.0, 2.0) == ok, 671)
        screens.opt_drop = 0u8
        mem.reset(&frame, 0usize)
        let (closed4, closed4_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(closed4_error == ok && settle(&harness, closed4, now) == ok, 654)
        let extra27 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/hover-combo-box-drop-options-row-color@1x.png", 5u8, 23usize, 21usize, now)
        say("hover-drop-row-color off ", extra27)
        check(extra27 <= 650usize, 727)
        a.off = extra_from
        let extra28 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/hover-combo-box-edit-options-row-color@1x.png", 0u8, 23usize, 21usize, now)
        say("hover-edit-row-color off ", extra28)
        check(extra28 <= 650usize, 728)
        a.off = extra_from
        let extra29 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/combo-box-drop-button-pressed-options-row-color@1x.png", 6u8, 23usize, 21usize, now)
        say("combo-pressed-row-color off ", extra29)
        check(extra29 <= 5550usize, 729)
        a.off = extra_from
        let extra30 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852700u64, "docs/ui/looks/ref/windows/states/combo-box-focused-options-row-color@1x.png", 2u8, 23usize, 21usize, now)
        say("combo-focused-row-color off ", extra30)
        check(extra30 <= 1370usize, 730)
        a.off = extra_from
        screens.sw_page = 7u8
        screens.opt_drop = 5u8
        mem.reset(&frame, 0usize)
        let (again5, again5_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(again5_error == ok && settle(&harness, again5, now) == ok, 695)
        let (at5, at5_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852710u64).element)
        check(at5_found, 685)
        let extra31 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852710u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-font-size-open@1x.png", "font-size")
        say("hover-list-font-size-open off ", extra31)
        check(extra31 <= 740usize, 731)
        a.off = extra_from
        check(testing.hover(&harness, at5.x + 20.0, at5.y + at5.height + 1.0 + 6.5) == ok, 675)
        mem.reset(&frame, 0usize)
        let (row5_1, row5_1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row5_1_error == ok && settle(&harness, row5_1, now) == ok, 665)
        let extra32 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852710u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-font-size-row1@1x.png", "font-size")
        say("hover-list-font-size-row1 off ", extra32)
        check(extra32 <= 740usize, 732)
        a.off = extra_from
        check(testing.hover(&harness, at5.x + 20.0, at5.y + at5.height + 1.0 + 32.5) == ok, 675)
        mem.reset(&frame, 0usize)
        let (row5_2, row5_2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row5_2_error == ok && settle(&harness, row5_2, now) == ok, 665)
        let extra33 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852710u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-font-size-row2@1x.png", "font-size")
        say("hover-list-font-size-row2 off ", extra33)
        check(extra33 <= 740usize, 733)
        a.off = extra_from
        check(testing.hover(&harness, at5.x + 20.0, at5.y + at5.height + 1.0 + 45.5) == ok, 675)
        mem.reset(&frame, 0usize)
        let (held5, held5_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(held5_error == ok && settle(&harness, held5, now) == ok, 665)
        let extra34 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852710u64, "docs/ui/looks/ref/windows/states/combo-box-open-list-options-font-size-row2@1x.png", "font-size")
        say("list-font-size-row2 off ", extra34)
        check(extra34 <= 740usize, 734)
        a.off = extra_from
        let extra35 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852710u64, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-options-font-size-row2@1x.png", 3u8, 23usize, 21usize, now)
        say("open-font-size-row2 off ", extra35)
        check(extra35 <= 280usize, 735)
        a.off = extra_from
        check(testing.hover(&harness, at5.x + 20.0, at5.y + at5.height + 1.0 + 45.5) == ok, 675)
        mem.reset(&frame, 0usize)
        let (row5_3, row5_3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(row5_3_error == ok && settle(&harness, row5_3, now) == ok, 665)
        let extra36 = list_off(&harness, a, &runtime, grid.key + dg.MENU_KEY + 852710u64, "docs/ui/looks/ref/windows/states/hover-combo-list-options-font-size-row3@1x.png", "font-size")
        say("hover-list-font-size-row3 off ", extra36)
        check(extra36 <= 740usize, 736)
        a.off = extra_from
        check(testing.hover(&harness, 2.0, 2.0) == ok, 671)
        screens.opt_drop = 0u8
        mem.reset(&frame, 0usize)
        let (closed5, closed5_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(closed5_error == ok && settle(&harness, closed5, now) == ok, 655)
        screens.opt_drop = 0u8
        screens.sw_page = 0u8
        mem.reset(&frame, 0usize)
        let (done_root, done_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(done_error == ok && settle(&harness, done_root, now) == ok, 672)
        // each page at rest against v3's state-set captures, then the spin editors' parts
        let (spare_bytes, spare_error) = mem.alloc[u8](a, 33554432usize)
        check(spare_error == ok, 719)
        var spare = mem.arena_from(spare_bytes)
        screens.sw_page = 0u8
        mem.reset(&frame, 0usize)
        let (pg720, pg720_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg720_error == ok && settle(&harness, pg720, now) == ok, 720)
        let part0 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-interface-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("dialog-options-interface-rest off ", part0)
        check(part0 <= 24420usize, 800)
        let part1 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-options-interface-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("hover-options-interface-rest off ", part1)
        check(part1 <= 24420usize, 801)
        screens.sw_page = 1u8
        mem.reset(&frame, 0usize)
        let (pg721, pg721_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg721_error == ok && settle(&harness, pg721, now) == ok, 721)
        let part2 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-decks-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("dialog-options-decks-rest off ", part2)
        check(part2 <= 26380usize, 802)
        let part3 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-options-decks-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("hover-options-decks-rest off ", part3)
        check(part3 <= 26380usize, 803)
        screens.sw_page = 2u8
        mem.reset(&frame, 0usize)
        let (pg722, pg722_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg722_error == ok && settle(&harness, pg722, now) == ok, 722)
        let part4 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-shortcuts-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("dialog-options-shortcuts-rest off ", part4)
        check(part4 <= 57610usize, 804)
        let part5 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-options-shortcuts-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("hover-options-shortcuts-rest off ", part5)
        check(part5 <= 57610usize, 805)
        screens.sw_page = 3u8
        mem.reset(&frame, 0usize)
        let (pg723, pg723_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg723_error == ok && settle(&harness, pg723, now) == ok, 723)
        let part6 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-passwords-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("dialog-options-passwords-rest off ", part6)
        check(part6 <= 31560usize, 806)
        let part7 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-options-passwords-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("hover-options-passwords-rest off ", part7)
        check(part7 <= 31560usize, 807)
        screens.sw_page = 4u8
        mem.reset(&frame, 0usize)
        let (pg724, pg724_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg724_error == ok && settle(&harness, pg724, now) == ok, 724)
        let part8 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-internet-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("dialog-options-internet-rest off ", part8)
        check(part8 <= 24350usize, 808)
        let part9 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-options-internet-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("hover-options-internet-rest off ", part9)
        check(part9 <= 24350usize, 809)
        screens.sw_page = 5u8
        mem.reset(&frame, 0usize)
        let (pg725, pg725_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg725_error == ok && settle(&harness, pg725, now) == ok, 725)
        let part10 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-rules-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("dialog-options-rules-rest off ", part10)
        check(part10 <= 41490usize, 810)
        let part11 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-options-rules-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("hover-options-rules-rest off ", part11)
        check(part11 <= 41490usize, 811)
        screens.sw_page = 6u8
        mem.reset(&frame, 0usize)
        let (pg726, pg726_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg726_error == ok && settle(&harness, pg726, now) == ok, 726)
        let part12 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-prices-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("dialog-options-prices-rest off ", part12)
        check(part12 <= 30250usize, 812)
        let part13 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-options-prices-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("hover-options-prices-rest off ", part13)
        check(part13 <= 30250usize, 813)
        screens.sw_page = 7u8
        mem.reset(&frame, 0usize)
        let (pg727, pg727_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg727_error == ok && settle(&harness, pg727, now) == ok, 727)
        let part14 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-grids-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("dialog-options-grids-rest off ", part14)
        check(part14 <= 33640usize, 814)
        let part15 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-options-grids-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("hover-options-grids-rest off ", part15)
        check(part15 <= 33640usize, 815)
        screens.sw_page = 8u8
        mem.reset(&frame, 0usize)
        let (pg728, pg728_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg728_error == ok && settle(&harness, pg728, now) == ok, 728)
        let part16 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-defaults-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("dialog-options-defaults-rest off ", part16)
        check(part16 <= 25440usize, 816)
        let part17 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-options-defaults-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("hover-options-defaults-rest off ", part17)
        check(part17 <= 25440usize, 817)
        screens.sw_page = 9u8
        mem.reset(&frame, 0usize)
        let (pg729, pg729_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg729_error == ok && settle(&harness, pg729, now) == ok, 729)
        let part18 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-cardart-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("dialog-options-cardart-rest off ", part18)
        check(part18 <= 34010usize, 818)
        let part19 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-options-cardart-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("hover-options-cardart-rest off ", part19)
        check(part19 <= 34010usize, 819)
        screens.sw_page = 10u8
        mem.reset(&frame, 0usize)
        let (pg730, pg730_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg730_error == ok && settle(&harness, pg730, now) == ok, 730)
        let part20 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-morph-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("dialog-options-morph-rest off ", part20)
        check(part20 <= 35780usize, 820)
        let part21 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-options-morph-rest@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now)
        say("hover-options-morph-rest off ", part21)
        check(part21 <= 35780usize, 821)
        screens.sw_page = 1u8
        mem.reset(&frame, 0usize)
        let (pg740, pg740_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg740_error == ok && settle(&harness, pg740, now) == ok, 740)
        let part22 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-spin-edit-arrow-left-options-max-same-cards@1x.png", 213usize, 161usize, 124usize, 21usize, 297usize, 170usize, 0u8, now)
        say("hover-spin-edit-arrow-left-options-max-same-cards off ", part22)
        check(part22 <= 690usize, 822)
        let part23 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-spin-edit-arrow-up-options-max-same-cards@1x.png", 213usize, 161usize, 124usize, 21usize, 311usize, 166usize, 0u8, now)
        say("hover-spin-edit-arrow-up-options-max-same-cards off ", part23)
        check(part23 <= 680usize, 823)
        let part24 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-spin-edit-arrow-down-options-max-same-cards@1x.png", 213usize, 161usize, 124usize, 21usize, 311usize, 175usize, 0u8, now)
        say("hover-spin-edit-arrow-down-options-max-same-cards off ", part24)
        check(part24 <= 670usize, 824)
        let part25 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-spin-edit-arrow-right-options-max-same-cards@1x.png", 213usize, 161usize, 124usize, 21usize, 327usize, 170usize, 0u8, now)
        say("hover-spin-edit-arrow-right-options-max-same-cards off ", part25)
        check(part25 <= 690usize, 825)
        let part26 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-spin-edit-options-max-same-cards@1x.png", 213usize, 161usize, 124usize, 21usize, 250usize, 170usize, 0u8, now)
        say("hover-spin-edit-options-max-same-cards off ", part26)
        check(part26 <= 650usize, 826)
        let part27 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/spin-edit-arrow-left-pressed-options-max-same-cards@1x.png", 213usize, 161usize, 124usize, 21usize, 297usize, 170usize, 1u8, now)
        say("spin-edit-arrow-left-pressed-options-max-same-cards off ", part27)
        check(part27 <= 660usize, 827)
        let part28 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/spin-edit-arrow-up-pressed-options-max-same-cards@1x.png", 213usize, 161usize, 124usize, 21usize, 311usize, 166usize, 1u8, now)
        say("spin-edit-arrow-up-pressed-options-max-same-cards off ", part28)
        check(part28 <= 660usize, 828)
        let part29 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/spin-edit-arrow-down-pressed-options-max-same-cards@1x.png", 213usize, 161usize, 124usize, 21usize, 311usize, 175usize, 1u8, now)
        say("spin-edit-arrow-down-pressed-options-max-same-cards off ", part29)
        check(part29 <= 650usize, 829)
        let part30 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/spin-edit-arrow-right-pressed-options-max-same-cards@1x.png", 213usize, 161usize, 124usize, 21usize, 327usize, 170usize, 1u8, now)
        say("spin-edit-arrow-right-pressed-options-max-same-cards off ", part30)
        check(part30 <= 690usize, 830)
        let part31 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/spin-edit-focused-options-max-same-cards@1x.png", 213usize, 161usize, 124usize, 21usize, 250usize, 170usize, 2u8, now)
        say("spin-edit-focused-options-max-same-cards off ", part31)
        check(part31 <= 650usize, 831)
        screens.sw_page = 10u8
        mem.reset(&frame, 0usize)
        let (pg741, pg741_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg741_error == ok && settle(&harness, pg741, now) == ok, 741)
        let part32 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-spin-edit-arrow-up-options-morph-speed@1x.png", 406usize, 108usize, 68usize, 19usize, 466usize, 112usize, 0u8, now)
        say("hover-spin-edit-arrow-up-options-morph-speed off ", part32)
        check(part32 <= 480usize, 832)
        let part33 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-spin-edit-arrow-down-options-morph-speed@1x.png", 406usize, 108usize, 68usize, 19usize, 466usize, 121usize, 0u8, now)
        say("hover-spin-edit-arrow-down-options-morph-speed off ", part33)
        check(part33 <= 480usize, 833)
        let part34 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-spin-edit-options-morph-speed@1x.png", 406usize, 108usize, 68usize, 19usize, 420usize, 117usize, 0u8, now)
        say("hover-spin-edit-options-morph-speed off ", part34)
        check(part34 <= 480usize, 834)
        let part35 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/spin-edit-arrow-up-pressed-options-morph-speed@1x.png", 406usize, 108usize, 68usize, 19usize, 466usize, 112usize, 1u8, now)
        say("spin-edit-arrow-up-pressed-options-morph-speed off ", part35)
        check(part35 <= 520usize, 835)
        let part36 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/spin-edit-arrow-down-pressed-options-morph-speed@1x.png", 406usize, 108usize, 68usize, 19usize, 466usize, 121usize, 1u8, now)
        say("spin-edit-arrow-down-pressed-options-morph-speed off ", part36)
        check(part36 <= 520usize, 836)
        let part37 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/spin-edit-focused-options-morph-speed@1x.png", 406usize, 108usize, 68usize, 19usize, 420usize, 117usize, 2u8, now)
        say("spin-edit-focused-options-morph-speed off ", part37)
        check(part37 <= 500usize, 837)
        let kept_rules = screens.opt_rules
        let kept_prices = screens.opt_prices
        let kept_art = screens.opt_art
        // the check lists and edit fields: rows and boxes hovered, held and clicked
        screens.sw_page = 5u8
        screens.opt_check = 0u8
        mem.reset(&frame, 0usize)
        let (pg743, pg743_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg743_error == ok && settle(&harness, pg743, now) == ok, 743)
        let part38 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-check-list-box-checkbox-options-rules@1x.png", 213usize, 94usize, 500usize, 50usize, 224usize, 134usize, 0u8, now)
        say("hover-check-list-box-checkbox-options-rules off ", part38)
        check(part38 <= 4940usize, 838)
        let part39 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-check-list-box-row-options-rules@1x.png", 213usize, 94usize, 500usize, 50usize, 300usize, 119usize, 0u8, now)
        say("hover-check-list-box-row-options-rules off ", part39)
        check(part39 <= 4940usize, 839)
        let part40 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-check-list-box-empty-options-rules@1x.png", 213usize, 94usize, 500usize, 50usize, 600usize, 300usize, 0u8, now)
        say("hover-check-list-box-empty-options-rules off ", part40)
        check(part40 <= 4820usize, 840)
        let part41 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/check-list-box-checkbox-pressed-options-rules@1x.png", 213usize, 94usize, 500usize, 50usize, 224usize, 134usize, 1u8, now)
        say("check-list-box-checkbox-pressed-options-rules off ", part41)
        check(part41 <= 16980usize, 841)
        let part42 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/check-list-box-focused-options-rules@1x.png", 213usize, 94usize, 500usize, 50usize, 300usize, 134usize, 2u8, now)
        say("check-list-box-focused-options-rules off ", part42)
        check(part42 <= 5000usize, 842)
        let part43 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/check-list-box-row-selected-focused-options-rules@1x.png", 213usize, 94usize, 500usize, 50usize, 300usize, 119usize, 2u8, now)
        say("check-list-box-row-selected-focused-options-rules off ", part43)
        check(part43 <= 5120usize, 843)
        let part44 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/check-list-box-row-selected-unfocused-options-rules@1x.png", 213usize, 94usize, 500usize, 50usize, 300usize, 119usize, 2u8, now)
        say("check-list-box-row-selected-unfocused-options-rules off ", part44)
        check(part44 <= 4990usize, 844)
        screens.sw_page = 6u8
        screens.opt_check = 0u8
        mem.reset(&frame, 0usize)
        let (pg744, pg744_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg744_error == ok && settle(&harness, pg744, now) == ok, 744)
        let part45 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-check-list-box-row-options-prices@1x.png", 213usize, 94usize, 500usize, 50usize, 300usize, 119usize, 0u8, now)
        say("hover-check-list-box-row-options-prices off ", part45)
        check(part45 <= 4210usize, 845)
        let part46 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/check-list-box-row-selected-focused-options-prices@1x.png", 213usize, 94usize, 500usize, 50usize, 300usize, 134usize, 2u8, now)
        say("check-list-box-row-selected-focused-options-prices off ", part46)
        check(part46 <= 4230usize, 846)
        screens.sw_page = 9u8
        screens.opt_check = 0u8
        mem.reset(&frame, 0usize)
        let (pg745, pg745_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg745_error == ok && settle(&harness, pg745, now) == ok, 745)
        let part47 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-check-list-box-row-options-cardart@1x.png", 213usize, 94usize, 500usize, 50usize, 300usize, 119usize, 0u8, now)
        say("hover-check-list-box-row-options-cardart off ", part47)
        check(part47 <= 2250usize, 847)
        let part48 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/check-list-box-row-selected-focused-options-cardart@1x.png", 213usize, 94usize, 500usize, 50usize, 300usize, 134usize, 2u8, now)
        say("check-list-box-row-selected-focused-options-cardart off ", part48)
        check(part48 <= 7700usize, 848)
        let part49 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-edit-button-ellipsis-options-cardart@1x.png", 660usize, 385usize, 20usize, 22usize, 670usize, 396usize, 0u8, now)
        say("hover-edit-button-ellipsis-options-cardart off ", part49)
        check(part49 <= 190usize, 849)
        let part50 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/edit-button-ellipsis-pressed-options-cardart@1x.png", 660usize, 385usize, 20usize, 22usize, 670usize, 396usize, 1u8, now)
        say("edit-button-ellipsis-pressed-options-cardart off ", part50)
        check(part50 <= 350usize, 850)
        screens.sw_page = 1u8
        screens.opt_check = 0u8
        mem.reset(&frame, 0usize)
        let (pg746, pg746_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg746_error == ok && settle(&harness, pg746, now) == ok, 746)
        let part51 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-edit-options-deck-path@1x.png", 213usize, 96usize, 500usize, 20usize, 400usize, 106usize, 0u8, now)
        say("hover-edit-options-deck-path off ", part51)
        check(part51 <= 3200usize, 851)
        let part52 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-edit-button-ellipsis-options-deck-path@1x.png", 213usize, 96usize, 500usize, 20usize, 701usize, 105usize, 0u8, now)
        say("hover-edit-button-ellipsis-options-deck-path off ", part52)
        check(part52 <= 3220usize, 852)
        let part53 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/edit-button-ellipsis-pressed-options-deck-path@1x.png", 213usize, 96usize, 500usize, 20usize, 701usize, 105usize, 1u8, now)
        say("edit-button-ellipsis-pressed-options-deck-path off ", part53)
        check(part53 <= 4970usize, 853)
        let part54 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/edit-focused-options-deck-path@1x.png", 213usize, 96usize, 500usize, 20usize, 400usize, 106usize, 2u8, now)
        say("edit-focused-options-deck-path off ", part54)
        check(part54 <= 3230usize, 854)
        let part55 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/edit-selected-options-deck-path@1x.png", 213usize, 96usize, 500usize, 20usize, 400usize, 106usize, 2u8, now)
        say("edit-selected-options-deck-path off ", part55)
        check(part55 <= 4850usize, 855)
        screens.sw_page = 3u8
        screens.opt_check = 0u8
        mem.reset(&frame, 0usize)
        let (pg747, pg747_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg747_error == ok && settle(&harness, pg747, now) == ok, 747)
        let part56 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-edit-options-old-password@1x.png", 213usize, 92usize, 500usize, 19usize, 400usize, 101usize, 0u8, now)
        say("hover-edit-options-old-password off ", part56)
        check(part56 <= 1010usize, 856)
        let part57 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/edit-focused-options-old-password@1x.png", 213usize, 92usize, 500usize, 19usize, 400usize, 101usize, 2u8, now)
        say("edit-focused-options-old-password off ", part57)
        check(part57 <= 1070usize, 857)
        let part58 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/edit-focused-options-new-password@1x.png", 213usize, 147usize, 500usize, 19usize, 400usize, 156usize, 2u8, now)
        say("edit-focused-options-new-password off ", part58)
        check(part58 <= 1070usize, 858)
        screens.sw_page = 2u8
        screens.opt_check = 0u8
        mem.reset(&frame, 0usize)
        let (pg748, pg748_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg748_error == ok && settle(&harness, pg748, now) == ok, 748)
        let part59 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-edit-options-shortcut-hotkey@1x.png", 213usize, 414usize, 330usize, 22usize, 300usize, 424usize, 0u8, now)
        say("hover-edit-options-shortcut-hotkey off ", part59)
        check(part59 <= 2360usize, 859)
        let part60 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/edit-focused-options-shortcut-hotkey@1x.png", 213usize, 414usize, 330usize, 22usize, 300usize, 424usize, 2u8, now)
        say("edit-focused-options-shortcut-hotkey off ", part60)
        check(part60 <= 2380usize, 860)
        // the Shortcuts table: rows, headers and scroll bar
        let kept_row = screens.opt_row
        screens.sw_page = 2u8
        screens.opt_row = 0u8
        screens.opt_focus = 0u8
        let row_off0 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-row-options-shortcuts@1x.png", 8usize, 31usize, 712usize, 455usize, 310usize, 100usize, 0u8, now + 201000000000i64)
        say("hover-grid-row-options-shortcuts off ", row_off0)
        check(row_off0 <= 57620usize, 861)
        screens.opt_row = 0u8
        screens.opt_focus = 0u8
        let row_off1 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/grid-row-selected-focused-options-shortcuts@1x.png", 8usize, 31usize, 712usize, 455usize, 310usize, 118usize, 2u8, now + 202000000000i64)
        say("grid-row-selected-focused-options-shortcuts off ", row_off1)
        check(row_off1 <= 58820usize, 862)
        screens.opt_row = 0u8
        screens.opt_focus = 0u8
        let row_off2 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/grid-row-selected-unfocused-options-shortcuts@1x.png", 8usize, 31usize, 712usize, 455usize, 310usize, 118usize, 2u8, now + 203000000000i64)
        say("grid-row-selected-unfocused-options-shortcuts off ", row_off2)
        check(row_off2 <= 58820usize, 863)
        screens.opt_row = 0u8
        screens.opt_focus = 0u8
        let row_off3 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-header-options-shortcuts-command@1x.png", 8usize, 31usize, 712usize, 455usize, 368usize, 82usize, 0u8, now + 204000000000i64)
        say("hover-grid-header-options-shortcuts-command off ", row_off3)
        check(row_off3 <= 59780usize, 864)
        screens.opt_row = 0u8
        screens.opt_focus = 0u8
        let row_off4 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-header-options-shortcuts-key@1x.png", 8usize, 31usize, 712usize, 455usize, 540usize, 82usize, 0u8, now + 205000000000i64)
        say("hover-grid-header-options-shortcuts-key off ", row_off4)
        check(row_off4 <= 62770usize, 865)
        screens.opt_row = 0u8
        screens.opt_focus = 0u8
        let row_off5 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/grid-header-pressed-options-shortcuts@1x.png", 8usize, 31usize, 712usize, 455usize, 368usize, 82usize, 1u8, now + 206000000000i64)
        say("grid-header-pressed-options-shortcuts off ", row_off5)
        check(row_off5 <= 74260usize, 866)
        screens.opt_row = 0u8
        screens.opt_focus = 0u8
        let row_off6 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-scroll-bar-arrow-up-options-shortcuts@1x.png", 8usize, 31usize, 712usize, 455usize, 700usize, 82usize, 0u8, now + 207000000000i64)
        say("hover-scroll-bar-arrow-up-options-shortcuts off ", row_off6)
        check(row_off6 <= 57710usize, 867)
        screens.opt_row = 0u8
        screens.opt_focus = 0u8
        let row_off7 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-scroll-bar-thumb-options-shortcuts@1x.png", 8usize, 31usize, 712usize, 455usize, 700usize, 106usize, 0u8, now + 208000000000i64)
        say("hover-scroll-bar-thumb-options-shortcuts off ", row_off7)
        check(row_off7 <= 57680usize, 868)
        screens.opt_row = 0u8
        screens.opt_focus = 0u8
        let row_off8 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-scroll-bar-track-options-shortcuts@1x.png", 8usize, 31usize, 712usize, 455usize, 700usize, 300usize, 0u8, now + 209000000000i64)
        say("hover-scroll-bar-track-options-shortcuts off ", row_off8)
        check(row_off8 <= 57620usize, 869)
        screens.opt_row = 0u8
        screens.opt_focus = 0u8
        let row_off9 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-scroll-bar-arrow-down-options-shortcuts@1x.png", 8usize, 31usize, 712usize, 455usize, 700usize, 397usize, 0u8, now + 210000000000i64)
        say("hover-scroll-bar-arrow-down-options-shortcuts off ", row_off9)
        check(row_off9 <= 57670usize, 870)
        screens.opt_row = 0u8
        screens.opt_focus = 0u8
        let row_off10 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/scroll-bar-thumb-pressed-options-shortcuts@1x.png", 8usize, 31usize, 712usize, 455usize, 700usize, 106usize, 2u8, now + 211000000000i64)
        say("scroll-bar-thumb-pressed-options-shortcuts off ", row_off10)
        check(row_off10 <= 71080usize, 871)
        screens.opt_row = kept_row
        screens.opt_focus = 0u8
        // more of the Options pages under the pointer
        let kept_page = screens.sw_page
        screens.sw_page = 0u8
        let more0 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-interface-after@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now + 221000000000i64)
        say("dialog-options-interface-after off ", more0)
        check(more0 <= 45900usize, 900)
        screens.sw_page = 7u8
        let more1 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/dialog-options-grids-after@1x.png", 8usize, 31usize, 712usize, 455usize, 2usize, 2usize, 0u8, now + 222000000000i64)
        say("dialog-options-grids-after off ", more1)
        check(more1 <= 34230usize, 901)
        screens.sw_page = 0u8
        let more2 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-panel-options-header@1x.png", 8usize, 31usize, 712usize, 455usize, 400usize, 47usize, 0u8, now + 223000000000i64)
        say("hover-panel-options-header off ", more2)
        check(more2 <= 25430usize, 902)
        screens.sw_page = 0u8
        let more3 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-category-list-options-decks@1x.png", 8usize, 31usize, 712usize, 455usize, 90usize, 90usize, 0u8, now + 224000000000i64)
        say("hover-category-list-options-decks off ", more3)
        check(more3 <= 25430usize, 903)
        screens.sw_page = 0u8
        let more4 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-category-list-options-selected@1x.png", 8usize, 31usize, 712usize, 455usize, 90usize, 54usize, 0u8, now + 225000000000i64)
        say("hover-category-list-options-selected off ", more4)
        check(more4 <= 25430usize, 904)
        screens.sw_page = 0u8
        let more5 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/category-list-pressed-options-decks@1x.png", 8usize, 31usize, 712usize, 455usize, 90usize, 90usize, 1u8, now + 226000000000i64)
        say("category-list-pressed-options-decks off ", more5)
        check(more5 <= 45900usize, 905)
        screens.sw_page = 0u8
        let more6 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-button-options-cancel-pressed@1x.png", 8usize, 31usize, 712usize, 455usize, 590usize, 467usize, 0u8, now + 227000000000i64)
        say("hover-button-options-cancel-pressed off ", more6)
        check(more6 <= 26110usize, 906)
        screens.sw_page = 3u8
        let more7 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-button-options-password-change@1x.png", 8usize, 31usize, 712usize, 455usize, 252usize, 243usize, 0u8, now + 228000000000i64)
        say("hover-button-options-password-change off ", more7)
        check(more7 <= 32880usize, 907)
        screens.sw_page = 3u8
        let more8 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/button-pressed-options-password-change@1x.png", 8usize, 31usize, 712usize, 455usize, 252usize, 243usize, 1u8, now + 229000000000i64)
        say("button-pressed-options-password-change off ", more8)
        check(more8 <= 31730usize, 908)
        screens.sw_page = 3u8
        let more9 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/button-focused-options-password-change@1x.png", 8usize, 31usize, 712usize, 455usize, 252usize, 243usize, 2u8, now + 230000000000i64)
        say("button-focused-options-password-change off ", more9)
        check(more9 <= 31590usize, 909)
        screens.sw_page = 9u8
        let more10 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-button-options-cardart-validate@1x.png", 8usize, 31usize, 712usize, 455usize, 495usize, 427usize, 0u8, now + 231000000000i64)
        say("hover-button-options-cardart-validate off ", more10)
        check(more10 <= 35610usize, 910)
        screens.sw_page = 9u8
        let more11 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/button-pressed-options-cardart-validate@1x.png", 8usize, 31usize, 712usize, 455usize, 495usize, 427usize, 1u8, now + 232000000000i64)
        say("button-pressed-options-cardart-validate off ", more11)
        check(more11 <= 45710usize, 911)
        screens.sw_page = 9u8
        let more12 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-button-image-options-cardart-move-up@1x.png", 8usize, 31usize, 712usize, 455usize, 697usize, 103usize, 0u8, now + 233000000000i64)
        say("hover-button-image-options-cardart-move-up off ", more12)
        check(more12 <= 35000usize, 912)
        screens.sw_page = 9u8
        let more13 = part_off(&harness, a, &spare, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/button-image-pressed-options-cardart-move-up@1x.png", 8usize, 31usize, 712usize, 455usize, 697usize, 103usize, 1u8, now + 234000000000i64)
        say("button-image-pressed-options-cardart-move-up off ", more13)
        check(more13 <= 45500usize, 913)
        screens.sw_page = kept_page
        screens.opt_rules = kept_rules
        screens.opt_prices = kept_prices
        screens.opt_art = kept_art
        screens.opt_check = 0u8
        screens.sw_page = 0u8
        mem.reset(&frame, 0usize)
        let (pg742, pg742_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(pg742_error == ok && settle(&harness, pg742, now) == ok, 742)
    }
    // check boxes and radios hovered, held down and focused, against v3's state captures
    if os.NATIVE_SEPARATOR == 92u8 {
        screens.sw_page = 0u8
        mem.reset(&frame, 0usize)
        let (page0, page0_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(page0_error == ok && settle(&harness, page0, now) == ok, 600)
        let st0 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852500u64, "docs/ui/looks/ref/windows/states/hover-checkbox-options-hide-splash-label@1x.png", 0u8, 23usize, 21usize, now)
        say("hover-checkbox-options-hide-splash-label off ", st0)
        check(st0 <= 970usize, 620)
        let st1 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852502u64, "docs/ui/looks/ref/windows/states/hover-checkbox-options-card-preview-label@1x.png", 0u8, 23usize, 21usize, now)
        say("hover-checkbox-options-card-preview-label off ", st1)
        check(st1 <= 960usize, 621)
        let st2 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852500u64, "docs/ui/looks/ref/windows/states/hover-checkbox-options-hide-splash@1x.png", 4u8, 23usize, 21usize, now)
        say("hover-checkbox-options-hide-splash off ", st2)
        check(st2 <= 970usize, 622)
        let st3 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852500u64, "docs/ui/looks/ref/windows/states/checkbox-pressed-options-hide-splash@1x.png", 1u8, 23usize, 21usize, now)
        say("checkbox-pressed-options-hide-splash off ", st3)
        check(st3 <= 1500usize, 623)
        let st4 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852503u64, "docs/ui/looks/ref/windows/states/hover-checkbox-options-show-tooltips@1x.png", 4u8, 23usize, 21usize, now)
        say("hover-checkbox-options-show-tooltips off ", st4)
        check(st4 <= 570usize, 624)
        let st5 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852503u64, "docs/ui/looks/ref/windows/states/checkbox-pressed-options-show-tooltips@1x.png", 1u8, 23usize, 21usize, now)
        say("checkbox-pressed-options-show-tooltips off ", st5)
        check(st5 <= 870usize, 625)
        let st6 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852500u64, "docs/ui/looks/ref/windows/states/checkbox-focused-options-hide-splash@1x.png", 2u8, 23usize, 21usize, now)
        say("checkbox-focused-options-hide-splash off ", st6)
        check(st6 <= 1520usize, 626)
        let st7 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852503u64, "docs/ui/looks/ref/windows/states/checkbox-focused-options-show-tooltips@1x.png", 2u8, 23usize, 21usize, now)
        say("checkbox-focused-options-show-tooltips off ", st7)
        check(st7 <= 870usize, 627)
        screens.sw_page = 7u8
        mem.reset(&frame, 0usize)
        let (page7, page7_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(page7_error == ok && settle(&harness, page7, now) == ok, 607)
        let st8 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852577u64, "docs/ui/looks/ref/windows/states/hover-radio-options-search-within-label@1x.png", 0u8, 23usize, 21usize, now)
        say("hover-radio-options-search-within-label off ", st8)
        check(st8 <= 1880usize, 628)
        let st9 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852571u64, "docs/ui/looks/ref/windows/states/hover-checkbox-options-show-foil@1x.png", 4u8, 23usize, 21usize, now)
        say("hover-checkbox-options-show-foil off ", st9)
        check(st9 <= 700usize, 629)
        let st10 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852571u64, "docs/ui/looks/ref/windows/states/checkbox-pressed-options-show-foil@1x.png", 1u8, 23usize, 21usize, now)
        say("checkbox-pressed-options-show-foil off ", st10)
        check(st10 <= 1160usize, 630)
        let st11 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852572u64, "docs/ui/looks/ref/windows/states/hover-checkbox-options-show-filter-row@1x.png", 4u8, 23usize, 21usize, now)
        say("hover-checkbox-options-show-filter-row off ", st11)
        check(st11 <= 750usize, 631)
        let st12 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852572u64, "docs/ui/looks/ref/windows/states/checkbox-pressed-options-show-filter-row@1x.png", 1u8, 23usize, 21usize, now)
        say("checkbox-pressed-options-show-filter-row off ", st12)
        check(st12 <= 1100usize, 632)
        let st13 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852576u64, "docs/ui/looks/ref/windows/states/hover-radio-options-search-from-start@1x.png", 4u8, 23usize, 21usize, now)
        say("hover-radio-options-search-from-start off ", st13)
        check(st13 <= 2150usize, 633)
        let st14 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852576u64, "docs/ui/looks/ref/windows/states/radio-pressed-options-search-from-start@1x.png", 1u8, 23usize, 21usize, now)
        say("radio-pressed-options-search-from-start off ", st14)
        check(st14 <= 3340usize, 634)
        let st15 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852577u64, "docs/ui/looks/ref/windows/states/hover-radio-options-search-within@1x.png", 4u8, 23usize, 21usize, now)
        say("hover-radio-options-search-within off ", st15)
        check(st15 <= 1880usize, 635)
        let st16 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852577u64, "docs/ui/looks/ref/windows/states/radio-pressed-options-search-within@1x.png", 1u8, 23usize, 21usize, now)
        say("radio-pressed-options-search-within off ", st16)
        check(st16 <= 2910usize, 636)
        let st17 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852582u64, "docs/ui/looks/ref/windows/states/hover-radio-options-move-next-row@1x.png", 4u8, 23usize, 21usize, now)
        say("hover-radio-options-move-next-row off ", st17)
        check(st17 <= 650usize, 637)
        let st18 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852582u64, "docs/ui/looks/ref/windows/states/radio-pressed-options-move-next-row@1x.png", 1u8, 23usize, 21usize, now)
        say("radio-pressed-options-move-next-row off ", st18)
        check(st18 <= 1030usize, 638)
        let st19 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852571u64, "docs/ui/looks/ref/windows/states/checkbox-focused-options-show-foil@1x.png", 2u8, 23usize, 21usize, now)
        say("checkbox-focused-options-show-foil off ", st19)
        check(st19 <= 1070usize, 639)
        let st20 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852576u64, "docs/ui/looks/ref/windows/states/radio-focused-options-search-from-start@1x.png", 2u8, 23usize, 21usize, now)
        say("radio-focused-options-search-from-start off ", st20)
        check(st20 <= 3390usize, 640)
        let st21 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852577u64, "docs/ui/looks/ref/windows/states/radio-focused-options-search-within@1x.png", 2u8, 23usize, 21usize, now)
        say("radio-focused-options-search-within off ", st21)
        check(st21 <= 2990usize, 641)
        screens.sw_page = 10u8
        mem.reset(&frame, 0usize)
        let (page10, page10_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(page10_error == ok && settle(&harness, page10, now) == ok, 610)
        let st22 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852620u64, "docs/ui/looks/ref/windows/states/hover-checkbox-options-morph-use@1x.png", 4u8, 23usize, 21usize, now)
        say("hover-checkbox-options-morph-use off ", st22)
        check(st22 <= 700usize, 642)
        let st23 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852620u64, "docs/ui/looks/ref/windows/states/checkbox-pressed-options-morph-use@1x.png", 1u8, 23usize, 21usize, now)
        say("checkbox-pressed-options-morph-use off ", st23)
        check(st23 <= 1060usize, 643)
        let st24 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852620u64, "docs/ui/looks/ref/windows/states/checkbox-focused-options-morph-use@1x.png", 2u8, 23usize, 21usize, now)
        say("checkbox-focused-options-morph-use off ", st24)
        check(st24 <= 1070usize, 644)
        screens.sw_page = 0u8
        mem.reset(&frame, 0usize)
        let (back, back_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(back_error == ok && settle(&harness, back, now) == ok, 611)
    }
    // the first box starts unchecked: a tap checks it
    check(screens.opt_flags[0usize] == 0u8, 101)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852500u64), 102)
    check(screens.opt_flags[0usize] == 1u8, 103)
    screens.sw_page = 1u8
    mem.reset(&frame, 0usize)
    let (decks_root, decks_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(decks_error == ok && settle(&harness, decks_root, now) == ok, 104)
    check(screens.opt_max_same == 4i64, 105)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/options-02-decks@1x.png", 8usize, 31usize, 31usize, 52usize, "decks off ", DECKS_CEILING), 106) }
    screens.sw_page = 3u8
    mem.reset(&frame, 0usize)
    let (pass_root, pass_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(pass_error == ok && settle(&harness, pass_root, now) == ok, 107)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/options-04-passwords@1x.png", 8usize, 31usize, 31usize, 52usize, "passwords off ", PASSWORDS_CEILING), 108) }
    screens.sw_page = 4u8
    mem.reset(&frame, 0usize)
    let (net_root, net_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(net_error == ok && settle(&harness, net_root, now) == ok, 109)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/options-05-internet-authentication@1x.png", 8usize, 31usize, 31usize, 52usize, "internet off ", INTERNET_CEILING), 110) }
    // the combo opens on a tap, and under Basic Authentication the username and password edits appear (v3's pnlBasicAuthentication)
    check(!tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852545u64), 140)
    check(screens.opt_drop == 0u8, 141)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852540u64), 142)
    check(screens.opt_drop == 1u8, 143)
    screens.opt_drop = 0u8
    screens.opt_auth = 1u8
    mem.reset(&frame, 0usize)
    let (basic_root, basic_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(basic_error == ok && settle(&harness, basic_root, now) == ok, 144)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852545u64), 145)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852546u64), 146)
    screens.opt_auth = 0u8
    mem.reset(&frame, 0usize)
    let (back_root, back_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(back_error == ok && settle(&harness, back_root, now) == ok, 147)
    screens.sw_page = 5u8
    mem.reset(&frame, 0usize)
    let (rules_root, rules_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(rules_error == ok && settle(&harness, rules_root, now) == ok, 111)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/options-06-rules@1x.png", 8usize, 31usize, 31usize, 52usize, "rules off ", RULES_CEILING), 112) }
    check(screens.opt_rules[0usize] == 1u8, 113)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852550u64 + 1u64), 114)
    check(screens.opt_rules[0usize] == 0u8, 115)
    screens.sw_page = 6u8
    mem.reset(&frame, 0usize)
    let (prices_root, prices_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(prices_error == ok && settle(&harness, prices_root, now) == ok, 116)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/options-07-prices@1x.png", 8usize, 31usize, 31usize, 52usize, "prices off ", PRICES_CEILING), 117) }
    check(screens.opt_prices[4usize] == 1u8, 118)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852560u64 + 5u64), 119)
    check(screens.opt_prices[4usize] == 0u8, 120)
    screens.sw_page = 7u8
    mem.reset(&frame, 0usize)
    let (grids_root, grids_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(grids_error == ok && settle(&harness, grids_root, now) == ok, 121)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/options-08-grids@1x.png", 8usize, 31usize, 31usize, 52usize, "grids off ", GRIDS_CEILING), 122) }
    check(screens.opt_grid[1usize] == 1u8, 123)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852571u64), 124)
    check(screens.opt_grid[1usize] == 0u8, 125)
    screens.sw_page = 8u8
    mem.reset(&frame, 0usize)
    let (defaults_root, defaults_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(defaults_error == ok && settle(&harness, defaults_root, now) == ok, 126)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/options-09-defaults@1x.png", 8usize, 31usize, 31usize, 52usize, "defaults off ", DEFAULTS_CEILING), 127) }
    screens.sw_page = 9u8
    screens.opt_check = 0u8
    mem.reset(&frame, 0usize)
    let (art_root, art_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(art_error == ok && settle(&harness, art_root, now) == ok, 128)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/options-10-card-art@1x.png", 8usize, 31usize, 31usize, 52usize, "card art off ", CARD_ART_CEILING), 129) }
    // the list's two rows carry v3's own pictures (supplied through mtg.cardartlist): the folder's magnifier handle and the hand's dark finger are
    // inked where the 16 px pictures put them, which are bare white without them
    let (art_shot, art_shot_error) = testing.snapshot(&harness, a)
    check(art_shot_error == ok, 153)
    let art_stride = usize(art_shot.width)
    check(art_shot.pixels[(108usize * art_stride + 256usize) * 4usize] < 200u8 && art_shot.pixels[(122usize * art_stride + 257usize) * 4usize] < 100u8, 154)
    check(screens.opt_art[1usize] == 1u8, 130)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852600u64 + 2u64), 131)
    check(screens.opt_art[1usize] == 0u8, 132)
    screens.sw_page = 10u8
    mem.reset(&frame, 0usize)
    let (morph_root, morph_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(morph_error == ok && settle(&harness, morph_root, now) == ok, 133)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/options-11-morph@1x.png", 8usize, 31usize, 31usize, 52usize, "morph off ", MORPH_CEILING), 134) }
    check(screens.opt_morph[1usize] == 1u8, 135)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852620u64 + 1u64), 136)
    check(screens.opt_morph[1usize] == 0u8, 137)
    // Row Color and Font Size open on a tap (last, so the pointer left on their buttons cannot change a later page's pixels)
    screens.sw_page = 7u8
    mem.reset(&frame, 0usize)
    let (again_root, again_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(again_error == ok && settle(&harness, again_root, now) == ok, 148)
    // Row Color and Font Size open on a tap
    check(screens.opt_drop == 0u8, 149)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852700u64 + 1u64), 150)
    check(screens.opt_drop == 4u8, 151)
    screens.opt_drop = 0u8
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852710u64 + 1u64), 152)
    check(screens.opt_drop == 5u8, 153)
    screens.opt_drop = 0u8
    // picking an item of an open combo (kind 47, id * 16 + item) selects it and closes the list
    screens.opt_drop = 4u8
    let closes_a = grid.app_tap(grid.app_ctx, &grid, 47u8, 4usize * 16usize + 2usize)
    check(!closes_a, 154)
    check(screens.opt_row_color == 2u8 && screens.opt_drop == 0u8, 155)
    screens.opt_drop = 1u8
    let closes_b = grid.app_tap(grid.app_ctx, &grid, 47u8, 1usize * 16usize + 1usize)
    check(!closes_b, 156)
    check(screens.opt_auth == 1u8 && screens.opt_drop == 0u8, 157)

    // the Options page list is the library's: a named list, and Down moves to the next page
    mtg.show_options(&grid)
    screens.sw_page = 0u8
    screens.opt_drop = 0u8
    mem.reset(&frame, 0usize)
    let (pl, ple) = dg.build(&frame, &grid, &theme, 1280.0)
    check(ple == ok && settle(&harness, pl, now + 900000000000i64) == ok, 160)
    check(testing.by_text(&harness, "Options pages").count > 0usize, 161)
    let (first_at, first_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852100u64).element)
    check(first_found, 162)
    var pt = testing.pointer_at(first_at.x + first_at.width * 0.5, first_at.y + first_at.height * 0.5)
    check(testing.send(&harness, input.Event { PointerDown: pt }) == ok, 163)
    pt.buttons = 0u32
    check(testing.send(&harness, input.Event { PointerUp: pt }) == ok, 164)
    var plain: input.Modifiers = zero
    check(testing.press_key(&harness, 40u32, plain) == ok, 165)
    check(screens.sw_page == 1u8, 166)
    os.exit(0)
    ret ok
}
