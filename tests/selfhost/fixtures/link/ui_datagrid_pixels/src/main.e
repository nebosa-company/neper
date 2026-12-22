// Pixel comparison with MTG Studio v3 (D7973): `testing.structural_off` counts the structural pixels (a straight run of
// 11 or more equal pixels) of a v3 capture that the grid's own window draws more than 2 levels off. The comparer is
// checked on a made-up pair first; then the Options (Shortcuts page) and Statistics windows (Colors and four more tabs) at 1300 x 900
// window and their off counts must not rise above the ceilings below, which are the measured gap (a ratchet, not a pass:
// the policy passes a state only at 0). Lower a ceiling when the gap closes. Every check has its own exit code.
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
use mtg.screens as mtg
use e.ui.gridlook as gl
use e.ui.style
use e.ui.testing
use e.ui.input
use e.ui.gridrules as gr
use e.gfx.paint
use e.ui.widget

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

const OPTIONS_CEILING: usize = 52075usize
const STATS_CEILING: usize = 11420usize

fn tab_index(i: usize) -> u8 {
    if i == 0usize { ret 7u8 }
    if i == 1usize { ret 8u8 }
    if i == 2usize { ret 9u8 }
    if i == 3usize { ret 10u8 }
    if i == 4usize { ret 1u8 }
    if i == 5usize { ret 2u8 }
    if i == 6usize { ret 4u8 }
    if i == 7usize { ret 5u8 }
    if i == 8usize { ret 6u8 }
    ret 3u8
}

fn tab_name(i: usize) -> str {
    if i == 0usize { ret "probability off " }
    if i == 1usize { ret "mana slots off " }
    if i == 2usize { ret "start hand off " }
    if i == 3usize { ret "advanced off " }
    if i == 4usize { ret "rarity off " }
    if i == 5usize { ret "card type off " }
    if i == 6usize { ret "mana analyser off " }
    if i == 7usize { ret "mana product off " }
    if i == 8usize { ret "power off " }
    ret "editions off "
}

fn tab_path(i: usize) -> str {
    if i == 0usize { ret "docs/ui/looks/ref/windows/dialogs/stat-probability@1x.png" }
    if i == 1usize { ret "docs/ui/looks/ref/windows/dialogs/stat-mana-slots@1x.png" }
    if i == 2usize { ret "docs/ui/looks/ref/windows/dialogs/stat-start-hand@1x.png" }
    if i == 3usize { ret "docs/ui/looks/ref/windows/dialogs/stat-advanced@1x.png" }
    if i == 4usize { ret "docs/ui/looks/ref/windows/dialogs/stat-rarity@1x.png" }
    if i == 5usize { ret "docs/ui/looks/ref/windows/dialogs/stat-card-type@1x.png" }
    if i == 6usize { ret "docs/ui/looks/ref/windows/dialogs/stat-mana-analyser@1x.png" }
    if i == 7usize { ret "docs/ui/looks/ref/windows/dialogs/stat-mana-product@1x.png" }
    if i == 8usize { ret "docs/ui/looks/ref/windows/dialogs/stat-power-analyser@1x.png" }
    ret "docs/ui/looks/ref/windows/dialogs/stat-editions@1x.png"
}

fn tab_ceiling(i: usize) -> usize {
    if i == 0usize { ret 22260usize }
    if i == 1usize { ret 14940usize }
    if i == 2usize { ret 18910usize }
    if i == 3usize { ret 18820usize }
    if i == 4usize { ret 11395usize }
    if i == 5usize { ret 11570usize }
    if i == 6usize { ret 21840usize }
    if i == 7usize { ret 22490usize }
    if i == 8usize { ret 17400usize }
    ret 13560usize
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
fn tab_underlined(h: *testing.Harness, a: *mem.Arena) -> bool {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret false }
    var x = 62usize
    while x <= 68usize {
        if shot.pixels[71usize * usize(shot.stride) + x * 4usize] > 40u8 { ret false }
        x += 1usize
    }
    ret true
}

// Card Type's Details Level list has v3's drop-down chevron; its darkest pixels (#6E6E6E) are two columns of a 2 px stroke, which no run of 11 sees
fn chevron_drawn(h: *testing.Harness, a: *mem.Arena) -> bool {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret false }
    let stride = usize(shot.stride)
    ret shot.pixels[94usize * stride + 379usize * 4usize] < 130u8 && shot.pixels[97usize * stride + 382usize * 4usize] < 130u8
}

// the pixels of a rectangle of the capture (sx, sy, w, hh) that differ by more than 8 levels from the window's client at (ax, ay)
fn region_off(h: *testing.Harness, a: *mem.Arena, path: str, sx: usize, sy: usize, w: usize, hh: usize, ax: usize, ay: usize) -> usize {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret 99999999usize }
    let (data, read_error) = fs.read_file(a, path, 4194304usize)
    if read_error != ok { ret 99999999usize }
    var source = io.SliceReader { data: data, off: 0usize }
    let (decoded, decode_error) = png.decode(a, io.slice_reader(&source), png.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64, verify_crc: true })
    if decode_error != ok { ret 99999999usize }
    let sstride = usize(shot.stride)
    let dstride = usize(decoded.stride)
    var off = 0usize
    var y = 0usize
    while y < hh {
        var x = 0usize
        while x < w {
            var k = 0usize
            var worst = 0i32
            while k < 3usize {
                let got = i32(shot.pixels[(ay + y) * sstride + (ax + x) * 4usize + k])
                let want = i32(decoded.pixels[(sy + y) * dstride + (sx + x) * 4usize + k])
                var d = got - want
                if d < 0i32 { d = 0i32 - d }
                if d > worst { worst = d }
                k += 1usize
            }
            if worst > 8i32 { off += 1usize }
            x += 1usize
        }
        y += 1usize
    }
    ret off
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

// A whole dialog window with the pointer acted on it (0 over, 1 held, 2 clicked; positions in v3's capture) against that
// capture; the window stands at `ox`, `oy` in the harness.
fn win_off(h: *testing.Harness, a: *mem.Arena, frame: *mem.Arena, grid: *dg.Grid, theme: *const control.Theme, path: str, ox: usize, oy: usize, w: usize, hh: usize, px: usize, py: usize, mode: u8, at: i64) -> usize {
    let fx = f32(ox + px)
    let fy = f32(oy + py)
    mem.reset(frame, 0usize)
    let (shown, shown_error) = dg.build(frame, grid, theme, 1280.0)
    if shown_error != ok || settle(h, shown, at - 5000000i64) != ok { ret 99999999usize }
    if mode == 0u8 && testing.hover(h, fx, fy) != ok { ret 99999999usize }
    if mode == 1u8 && testing.send(h, input.Event { PointerDown: testing.pointer_at(fx, fy) }) != ok { ret 99999999usize }
    if mode == 2u8 && testing.tap(h, fx, fy) != ok { ret 99999999usize }
    mem.reset(frame, 0usize)
    let (root, build_error) = dg.build(frame, grid, theme, 1280.0)
    if build_error != ok || settle(h, root, at) != ok { ret 99999999usize }
    // decoded after the tree in the frame arena: the program arena has no room left for one more buffer
    let held = a.off
    let off = region_off(h, a, path, 0usize, 0usize, w, hh, ox, oy)
    a.off = held
    if mode == 1u8 {
        var up = testing.pointer_at(2.0, 2.0)
        if testing.send(h, input.Event { PointerMove: up }) != ok { ret 99999999usize }
        up.buttons = 0u32
        if testing.send(h, input.Event { PointerUp: up }) != ok { ret 99999999usize }
    } else if testing.hover(h, 2.0, 2.0) != ok { ret 99999999usize }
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

    // the comparer: 20 equal pixels are structural, one moved by 5 levels is off at tolerance 2 and not at 5
    var flat: [80]u8 = zero
    var i = 0usize
    while i < 80usize {
        flat[i] = 100u8
        i += 1usize
    }
    var moved = flat
    moved[40usize] = 105u8
    let (flat_img, flat_error) = image.make_const(flat[0..], 20u32, 1u32, 80usize, .Rgba8, .Opaque)
    let (moved_img, moved_error) = image.make_const(moved[0..], 20u32, 1u32, 80usize, .Rgba8, .Opaque)
    check(flat_error == ok && moved_error == ok, 80)
    let (off2, total2, cmp2) = testing.structural_off(&frame, moved_img, flat_img, 0usize, 0usize, 20usize, 1usize, 0usize, 0usize, 2u8)
    check(cmp2 == ok && off2 == 1usize && total2 == 20usize, 81)
    let (off5, _t5, _c5) = testing.structural_off(&frame, moved_img, flat_img, 0usize, 0usize, 20usize, 1usize, 0usize, 0usize, 5u8)
    check(off5 == 0usize, 82)
    mem.reset(&frame, 0usize)

    // a real tap on a Qty cell opens its editor; the editor then stands in the tree and takes the caret at the tap's point over the next frames
    dg.set_immediate_edit(&grid, true)
    let (re0, be0) = dg.build(&frame, &grid, &theme, 1280.0)
    check(be0 == ok && settle(&harness, re0, now) == ok, 251)
    now += 1000000000i64
    let (edit_row, edit_row_found) = widget.bounds_for_key(&runtime, dg.row_key(&grid, 0usize))
    check(edit_row_found && testing.tap(&harness, edit_row.x + 230.0, edit_row.y + edit_row.height * 0.5) == ok, 252)
    check(grid.editing, 253)
    var edit_pumps = 0usize
    while edit_pumps < 6usize && (grid.edit_focus_pending || grid.edit_select_pending || grid.edit_caret_frames > 0usize || edit_pumps == 0usize) {
        let (re1, be1) = dg.build(&frame, &grid, &theme, 1280.0)
        check(be1 == ok && settle(&harness, re1, now) == ok, 251)
        now += 1000000000i64
        edit_pumps += 1usize
    }
    let (edit_box, edit_box_found) = widget.bounds_for_key(&runtime, grid.key + dg.EDIT_KEY)
    check(edit_box_found && grid.edit_caret_frames == 0usize && !grid.edit_focus_pending && !grid.edit_select_pending, 254)
    let (edit_focus, edit_has_focus) = widget.focused(&runtime)
    check(edit_has_focus, 255)
    let (edit_focus_box, edit_focus_found) = widget.bounds_of(&runtime, edit_focus)
    check(edit_focus_found && edit_focus_box.x >= edit_box.x - 1.0 && edit_focus_box.x + edit_focus_box.width <= edit_box.x + edit_box.width + 1.0, 255)
    dg.set_immediate_edit(&grid, false)
    dg.cancel_edit(&grid)
    mem.reset(&frame, 0usize)

    // a header the pointer rests on shows its hint only after the pointer has rested (500 ms of the widget, then the grid's own 400 ms)
    var hint_texts: [2]str = zero
    hint_texts[0usize] = "The card's name"
    hint_texts[1usize] = "How many"
    dg.set_header_hints(&grid, hint_texts[0usize..2usize])
    var hint_now = now + 20000000000i64
    let (re2, be2) = dg.build(&frame, &grid, &theme, 1280.0)
    check(be2 == ok && settle(&harness, re2, hint_now) == ok, 251)
    hint_now += 2000000000i64
    let (hdr, hdr_found) = widget.bounds_for_key(&runtime, grid.key + 1u64)
    check(hdr_found && testing.hover(&harness, hdr.x + hdr.width * 0.5, hdr.y + hdr.height * 0.5) == ok, 252)
    var hint_step = 0i64
    var hint_early = false
    var hint_late = false
    while hint_step < 24i64 {
        mem.reset(&frame, 0usize)
        let (re3, be3) = dg.build(&frame, &grid, &theme, 1280.0)
        check(be3 == ok && testing.pump(&harness, re3, time.Instant { nanos: hint_now + hint_step * 100000000i64 }) == ok, 251)
        let (hint_box, hint_found) = widget.bounds_of(&runtime, testing.by_text(&harness, "Name - The card's name").element)
        if hint_found && hint_step < 5i64 { hint_early = true }
        if hint_found && hint_step >= 10i64 { hint_late = true }
        hint_step += 1i64
    }
    check(!hint_early, 253)
    check(hint_late, 254)

    // the captures are Windows ClearType text in Segoe UI and Tahoma; off Windows the grid draws other faces, so the counts mean nothing
    if os.NATIVE_SEPARATOR != 92u8 { ret ok }
    // Options, Shortcuts page
    mtg.show_options(&grid)
    let (r1, b1) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1 == ok && settle(&harness, r1, now) == ok, 30)
    now += 2000000000i64
    check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/options-03-shortcuts@1x.png", 8usize, 31usize, 31usize, 52usize, "options off ", OPTIONS_CEILING) , 31)

    // Escape closes the Options window
    let (opt_box, opt_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852100u64 + 2u64).element)
    check(opt_found, 107)
    check(testing.tap(&harness, opt_box.x + opt_box.width * 0.5, opt_box.y + opt_box.height * 0.5) == ok, 108)
    check(grid.app_open == 2u8, 109)
    // Down and Up on the category list move the page
    check(testing.press_key(&harness, 40u32, zero) == ok, 112)
    check(screens.sw_page == 3u8, 113)
    check(testing.press_key(&harness, 38u32, zero) == ok, 114)
    check(screens.sw_page == 2u8, 115)
    check(testing.press_key(&harness, 27u32, zero) == ok, 110)
    check(grid.app_open == 0u8, 111)
    // OK and Cancel close the Options window (the settings are not kept yet)
    var which = 0usize
    while which < 2usize {
        mtg.show_options(&grid)
        mem.reset(&frame, 0usize)
        let (r1b, b1b) = dg.build(&frame, &grid, &theme, 1280.0)
        check(b1b == ok && settle(&harness, r1b, now + 6000000000i64 + i64(which) * 500000000i64) == ok, 121)
        let (btn, btn_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852401u64 + u64(which)).element)
        check(btn_found, 122)
        check(grid.app_open == 2u8, 123)
        check(testing.tap(&harness, btn.x + btn.width * 0.5, btn.y + btn.height * 0.5) == ok, 124)
        check(grid.app_open == 0u8, 125)
        which += 1usize
    }
    // Tab stays inside the Options window (150 Tabs, then Escape still closes it)
    mtg.show_options(&grid)
    mem.reset(&frame, 0usize)
    let (r1n, b1n) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1n == ok && settle(&harness, r1n, now + 6900000000i64) == ok, 191)
    let (ent, ent_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852410u64 + 2u64).element)
    check(ent_found, 192)
    check(testing.tap(&harness, ent.x + 100.0, ent.y + ent.height * 0.5) == ok, 193)
    var trap_tabs = 0usize
    while trap_tabs < 150usize {
        check(testing.tab(&harness, false) == ok, 194)
        trap_tabs += 1usize
    }
    check(testing.press_key(&harness, 27u32, zero) == ok, 195)
    check(grid.app_open == 0u8, 196)
    screens.opt_row = 0u8
    // the OK button hovered, against v3's capture of it (the footer is the same on every page)
    mtg.show_options(&grid)
    mem.reset(&frame, 0usize)
    let (r1c, b1c) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1c == ok && settle(&harness, r1c, now + 7000000000i64) == ok, 126)
    let (okb, okb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852401u64).element)
    check(okb_found, 127)
    let ok_rest = region_off(&harness, a, "docs/ui/looks/ref/windows/states/dialog-options-interface-rest@1x.png", 469usize, 457usize, 74usize, 22usize, 492usize, 478usize)
    say("ok rest off ", ok_rest)
    check(ok_rest <= 270usize, 132)
    check(testing.hover(&harness, okb.x + okb.width * 0.5, okb.y + okb.height * 0.5) == ok, 128)
    mem.reset(&frame, 0usize)
    let (r1d, b1d) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1d == ok && settle(&harness, r1d, now + 7500000000i64) == ok, 129)
    let ok_hover = region_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-button-options-ok@1x.png", 469usize, 457usize, 74usize, 22usize, 492usize, 478usize)
    say("ok hover off ", ok_hover)
    check(ok_hover <= 500usize, 130)
    check(testing.hover(&harness, 5.0, 5.0) == ok, 131)
    // the buttons hovered, held down and focused, against v3's state captures
    let st16 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852401u64, "docs/ui/looks/ref/windows/states/button-pressed-options-ok@1x.png", 1u8, 23usize, 21usize, now + 7600000000i64)
    say("button-pressed-options-ok off ", st16)
    check(st16 <= 430usize, 516)
    let st17 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852402u64, "docs/ui/looks/ref/windows/states/hover-button-options-cancel@1x.png", 0u8, 23usize, 21usize, now + 7700000000i64)
    say("hover-button-options-cancel off ", st17)
    check(st17 <= 300usize, 517)
    let st18 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852402u64, "docs/ui/looks/ref/windows/states/button-pressed-options-cancel@1x.png", 1u8, 23usize, 21usize, now + 7800000000i64)
    say("button-pressed-options-cancel off ", st18)
    check(st18 <= 550usize, 518)
    let st19 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852407u64, "docs/ui/looks/ref/windows/states/hover-button-options-apply@1x.png", 0u8, 23usize, 21usize, now + 7900000000i64)
    say("hover-button-options-apply off ", st19)
    check(st19 <= 310usize, 519)
    let st20 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852407u64, "docs/ui/looks/ref/windows/states/button-pressed-options-apply@1x.png", 1u8, 23usize, 21usize, now + 8000000000i64)
    say("button-pressed-options-apply off ", st20)
    check(st20 <= 580usize, 520)
    let st21 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852407u64, "docs/ui/looks/ref/windows/states/button-focused-options-apply@1x.png", 2u8, 23usize, 21usize, now + 8100000000i64)
    say("button-focused-options-apply off ", st21)
    check(st21 <= 340usize, 521)
    // Set and Reset on the Shortcuts page, at rest and hovered, against v3's captures
    mtg.show_options(&grid)
    mem.reset(&frame, 0usize)
    let (r1e, b1e) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1e == ok && settle(&harness, r1e, now + 8000000000i64) == ok, 133)
    let (setb, setb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852403u64).element)
    check(setb_found, 134)
    let set_rest = region_off(&harness, a, "docs/ui/looks/ref/windows/states/dialog-options-shortcuts-rest@1x.png", 551usize, 413usize, 74usize, 23usize, 574usize, 434usize)
    say("set rest off ", set_rest)
    check(set_rest <= 600usize, 135)
    check(testing.hover(&harness, setb.x + setb.width * 0.5, setb.y + setb.height * 0.5) == ok, 136)
    mem.reset(&frame, 0usize)
    let (r1f, b1f) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1f == ok && settle(&harness, r1f, now + 8500000000i64) == ok, 137)
    let set_hover = region_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-button-options-shortcut-set@1x.png", 551usize, 413usize, 74usize, 23usize, 574usize, 434usize)
    say("set hover off ", set_hover)
    check(set_hover <= set_rest + 40usize, 138)
    check(testing.hover(&harness, 5.0, 5.0) == ok, 139)
    // the buttons hovered, held down and focused, against v3's state captures
    let st22 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852403u64, "docs/ui/looks/ref/windows/states/button-pressed-options-shortcut-set@1x.png", 1u8, 23usize, 21usize, now + 8600000000i64)
    say("button-pressed-options-shortcut-set off ", st22)
    check(st22 <= 960usize, 522)
    let st23 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852404u64, "docs/ui/looks/ref/windows/states/hover-button-options-shortcut-reset@1x.png", 0u8, 23usize, 21usize, now + 8700000000i64)
    say("hover-button-options-shortcut-reset off ", st23)
    check(st23 <= 820usize, 523)
    let st24 = button_off(&harness, a, &frame, &grid, &theme, &runtime, grid.key + dg.MENU_KEY + 852404u64, "docs/ui/looks/ref/windows/states/button-pressed-options-shortcut-reset@1x.png", 1u8, 23usize, 21usize, now + 8800000000i64)
    say("button-pressed-options-shortcut-reset off ", st24)
    check(st24 <= 1100usize, 524)
    // a tap on a row of the Shortcuts table selects it: the highlight leaves row 0 and the model follows
    mtg.show_options(&grid)
    mem.reset(&frame, 0usize)
    let (r1g, b1g) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1g == ok && settle(&harness, r1g, now + 9000000000i64) == ok, 140)
    let (shot_a, shot_a_error) = testing.snapshot(&harness, a)
    check(shot_a_error == ok, 141)
    check(shot_a.pixels[121usize * usize(shot_a.stride) + 423usize * 4usize] == 213u8, 142)
    let (rowb, rowb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852410u64 + 5u64).element)
    check(rowb_found, 143)
    check(testing.tap(&harness, rowb.x + 100.0, rowb.y + rowb.height * 0.5) == ok, 144)
    check(screens.opt_row == 5u8, 145)
    mem.reset(&frame, 0usize)
    let (r1h, b1h) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1h == ok && settle(&harness, r1h, now + 9500000000i64) == ok, 146)
    let (shot_b, shot_b_error) = testing.snapshot(&harness, a)
    check(shot_b_error == ok, 147)
    check(shot_b.pixels[121usize * usize(shot_b.stride) + 423usize * 4usize] != 213u8, 148)
    // the edit box shows the selected row's shortcut
    check(testing.by_text(&harness, "Ctrl + N").count == 0usize, 149)
    let (row9, row9_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852410u64 + 9u64).element)
    check(row9_found, 154)
    check(testing.tap(&harness, row9.x + 100.0, row9.y + row9.height * 0.5) == ok, 150)
    mem.reset(&frame, 0usize)
    let (r1i, b1i) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1i == ok && settle(&harness, r1i, now + 9700000000i64) == ok, 151)
    check(testing.by_text(&harness, "F6").count >= 1usize, 152)
    check(testing.by_text(&harness, "Ctrl + N").count == 0usize, 153)
    // typing a chord in the box, Set keeps it for the row, Reset gives the default back
    let (eb, eb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852440u64).element)
    check(eb_found, 155)
    check(testing.tap(&harness, eb.x + 20.0, eb.y + eb.height * 0.5) == ok, 156)
    check(testing.press_key(&harness, 118u32, zero) == ok, 157)
    check(screens.opt_pend == 118u32, 158)
    mem.reset(&frame, 0usize)
    let (r1j, b1j) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1j == ok && settle(&harness, r1j, now + 9800000000i64) == ok, 159)
    check(testing.by_text(&harness, "F7").count >= 1usize, 160)
    let (setb2, setb2_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852403u64).element)
    check(setb2_found, 161)
    check(testing.tap(&harness, setb2.x + 10.0, setb2.y + setb2.height * 0.5) == ok, 162)
    check(screens.opt_code[9usize] == 118u32 && screens.opt_pend == 0u32, 163)
    mem.reset(&frame, 0usize)
    let (r1k, b1k) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1k == ok && settle(&harness, r1k, now + 9900000000i64) == ok, 168)
    check(testing.by_text(&harness, "F7").count >= 2usize, 169)
    let (resb, resb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852404u64).element)
    check(resb_found, 164)
    check(testing.tap(&harness, resb.x + 10.0, resb.y + resb.height * 0.5) == ok, 165)
    check(screens.opt_code[9usize] == 0u32, 166)
    // Down and Up move the selected table row while focus is in the table
    let (rk, rk_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852410u64 + 3u64).element)
    check(rk_found, 170)
    check(testing.tap(&harness, rk.x + 100.0, rk.y + rk.height * 0.5) == ok, 171)
    check(screens.opt_row == 3u8, 172)
    check(testing.press_key(&harness, 40u32, zero) == ok, 173)
    check(screens.opt_row == 4u8 && screens.sw_page == 2u8, 174)
    check(testing.press_key(&harness, 38u32, zero) == ok, 175)
    check(screens.opt_row == 3u8, 176)
    // Tab until Cancel holds focus: the default ring moves to it, against v3's focused capture
    let (cb, cb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852402u64).element)
    check(cb_found, 182)
    var cdown: input.Pointer = testing.pointer_at(cb.x + cb.width * 0.5, cb.y + cb.height * 0.5)
    check(testing.send(&harness, input.Event { PointerDown: cdown }) == ok, 187)
    var cup: input.Pointer = testing.pointer_at(5.0, 5.0)
    check(testing.send(&harness, input.Event { PointerUp: cup }) == ok, 188)
    check(grid.app_open == 2u8, 189)
    check(testing.tab(&harness, true) == ok, 183)
    check(testing.tab(&harness, false) == ok, 190)
    mem.reset(&frame, 0usize)
    let (r1m, b1m) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1m == ok && settle(&harness, r1m, now + 9950000000i64) == ok, 184)
    let cancel_focus = region_off(&harness, a, "docs/ui/looks/ref/windows/states/button-focused-options-cancel@1x.png", 551usize, 457usize, 74usize, 22usize, 574usize, 478usize)
    say("cancel focus off ", cancel_focus)
    check(cancel_focus <= 320usize, 185)
    screens.opt_row = 0u8
    screens.opt_row = 0u8

    // Escape closes the Designer once focus is in it
    grid.app_open = 0u8
    dg.show_designer(&grid)
    mem.reset(&frame, 0usize)
    let (r1q, b1q) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1q == ok && settle(&harness, r1q, now + 7100000000i64) == ok, 202)
    check(grid.print_open && grid.pv_design, 203)
    let (dzb, dzb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 851203u64).element)
    check(dzb_found, 204)
    var dzd: input.Pointer = testing.pointer_at(dzb.x + dzb.width * 0.5, dzb.y + dzb.height * 0.5)
    check(testing.send(&harness, input.Event { PointerDown: dzd }) == ok, 205)
    var dzu: input.Pointer = testing.pointer_at(5.0, 5.0)
    check(testing.send(&harness, input.Event { PointerUp: dzu }) == ok, 208)
    check(testing.press_key(&harness, 27u32, zero) == ok, 206)
    check(!grid.pv_design && !grid.print_open, 207)
    // Escape closes the print preview once focus is in it
    grid.app_open = 0u8
    dg.show_print_preview(&grid)
    mem.reset(&frame, 0usize)
    let (r1r, b1r) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1r == ok && settle(&harness, r1r, now + 7200000000i64) == ok, 209)
    check(grid.print_open && !grid.pv_design, 210)
    let (prb, prb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 850390u64).element)
    check(prb_found, 211)
    var prd: input.Pointer = testing.pointer_at(prb.x + prb.width * 0.5, prb.y + prb.height * 0.5)
    check(testing.send(&harness, input.Event { PointerDown: prd }) == ok, 212)
    var pru: input.Pointer = testing.pointer_at(5.0, 5.0)
    check(testing.send(&harness, input.Event { PointerUp: pru }) == ok, 213)
    check(testing.press_key(&harness, 27u32, zero) == ok, 214)
    check(!grid.print_open, 215)
    // Escape closes Page Setup (back to the preview) once focus is in it
    grid.app_open = 0u8
    dg.show_page_setup(&grid)
    mem.reset(&frame, 0usize)
    let (r1s, b1s) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1s == ok && settle(&harness, r1s, now + 7300000000i64) == ok, 216)
    check(grid.print_open && grid.pv_setup, 217)
    let (sub, sub_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 850428u64).element)
    check(sub_found, 218)
    var sud: input.Pointer = testing.pointer_at(sub.x + sub.width * 0.5, sub.y + sub.height * 0.5)
    check(testing.send(&harness, input.Event { PointerDown: sud }) == ok, 219)
    var suu: input.Pointer = testing.pointer_at(5.0, 5.0)
    check(testing.send(&harness, input.Event { PointerUp: suu }) == ok, 220)
    check(testing.press_key(&harness, 27u32, zero) == ok, 221)
    check(!grid.pv_setup && grid.print_open, 222)
    // Escape closes the column chooser once focus is in it
    grid.app_open = 0u8
    grid.pv_setup = false
    grid.print_open = false
    grid.wiz_open = false
    dg.show_chooser(&grid, true)
    mem.reset(&frame, 0usize)
    let (r1c2, b1c2) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1c2 == ok && settle(&harness, r1c2, now + 7400000000i64) == ok, 223)
    check(grid.chooser_open, 224)
    let (chb, chb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.CHOOSER_KEY + 1u64).element)
    check(chb_found, 225)
    var cd: input.Pointer = testing.pointer_at(chb.x + chb.width * 0.5, chb.y + chb.height * 0.5)
    check(testing.send(&harness, input.Event { PointerDown: cd }) == ok, 226)
    var cu: input.Pointer = testing.pointer_at(5.0, 5.0)
    check(testing.send(&harness, input.Event { PointerUp: cu }) == ok, 227)
    check(testing.press_key(&harness, 27u32, zero) == ok, 228)
    check(!grid.chooser_open, 229)
    // Escape closes the find panel once focus is in its field
    dg.show_find_panel(&grid, true)
    mem.reset(&frame, 0usize)
    let (r1fp, b1fp) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1fp == ok && settle(&harness, r1fp, now + 7500000000i64) == ok, 230)
    check(grid.find_visible, 231)
    let (fb, fb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.FIND_KEY).element)
    check(fb_found, 232)
    var fd: input.Pointer = testing.pointer_at(fb.x + fb.width * 0.5, fb.y + fb.height * 0.5)
    check(testing.send(&harness, input.Event { PointerDown: fd }) == ok, 233)
    var fu: input.Pointer = testing.pointer_at(fb.x + fb.width * 0.5, fb.y + fb.height * 0.5)
    check(testing.send(&harness, input.Event { PointerUp: fu }) == ok, 234)
    check(testing.press_key(&harness, 27u32, zero) == ok, 235)
    check(!grid.find_visible, 236)
    // the filter operator pop-up is a modal overlay: Escape fires its dismiss
    dg.show_find_panel(&grid, false)
    grid.filter_visible = true
    grid.filter_pop = 1usize
    mem.reset(&frame, 0usize)
    let (r1p, b1p) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1p == ok && settle(&harness, r1p, now + 7600000000i64) == ok, 237)
    check(grid.filter_pop == 1usize, 238)
    check(testing.press_key(&harness, 27u32, zero) == ok, 239)
    check(grid.filter_pop == 0usize, 240)
    // the rules wizard builds (its Preview strip held a slice of a dead stack array), and Escape closes the
    // Data Bar Rule Style Settings window once focus is in it
    grid.filter_visible = false
    grid.app_open = 0u8
    grid.print_open = false
    grid.wiz_open = true
    grid.wiz_type = 0u8
    grid.wiz_palette = 0u8
    grid.wiz_bar_style = 0u8
    mem.reset(&frame, 0usize)
    let (r1w, b1w) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1w == ok && settle(&harness, r1w, now + 7700000000i64) == ok, 241)
    check(dg.on_wiz_format(mem.cast[*void](&grid), widget.Gesture { Tap: geometry.Point { x: 0.0, y: 0.0 } }) == ok, 242)
    check(grid.fmt_open, 243)
    mem.reset(&frame, 0usize)
    let (r1fm, b1fm) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1fm == ok && settle(&harness, r1fm, now + 7800000000i64) == ok, 244)
    let (db, db_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 850362u64).element)
    check(db_found, 245)
    var dd: input.Pointer = testing.pointer_at(db.x + db.width * 0.5, db.y + db.height * 0.5)
    check(testing.send(&harness, input.Event { PointerDown: dd }) == ok, 246)
    var du: input.Pointer = testing.pointer_at(5.0, 5.0)
    check(testing.send(&harness, input.Event { PointerUp: du }) == ok, 247)
    check(testing.press_key(&harness, 27u32, zero) == ok, 248)
    check(!grid.fmt_open, 249)
    // the Statistics tab strip: a click focuses a tab and the arrow keys move the selection
    grid.wiz_open = false
    mtg.show_statistics(&grid)
    screens.sw_tab = 0u8
    mem.reset(&frame, 0usize)
    let (r1t, b1t) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1t == ok && settle(&harness, r1t, now + 7900000000i64) == ok, 12)
    let (tb, tb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852199u64 + 1u64).element)
    check(tb_found, 13)
    var td: input.Pointer = testing.pointer_at(tb.x + tb.width * 0.5, tb.y + tb.height * 0.5)
    check(testing.send(&harness, input.Event { PointerDown: td }) == ok, 14)
    var tu: input.Pointer = testing.pointer_at(tb.x + tb.width * 0.5, tb.y + tb.height * 0.5)
    check(testing.send(&harness, input.Event { PointerUp: tu }) == ok, 15)
    check(screens.sw_tab == 0u8, 16)
    check(testing.press_key(&harness, 39u32, zero) == ok, 17)
    check(screens.sw_tab == 1u8, 18)
    mem.reset(&frame, 0usize)
    let (r1u, b1u) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1u == ok && settle(&harness, r1u, now + 7950000000i64) == ok, 32)
    check(testing.press_key(&harness, 37u32, zero) == ok, 19)
    check(screens.sw_tab == 0u8, 29)
    // a window follows its title bar when the pointer drags it
    mem.reset(&frame, 0usize)
    let (r1wd, b1wd) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1wd == ok && settle(&harness, r1wd, now + 8000000000i64) == ok, 33)
    let (gb, gb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 899800u64 + 4u64).element)
    check(gb_found, 34)
    let win_x_was = grid.win_x[2usize]
    let win_y_was = grid.win_y[2usize]
    check(testing.drag(&harness, geometry.Point { x: gb.x + 40.0, y: gb.y + 8.0 }, geometry.Point { x: gb.x + 90.0, y: gb.y + 38.0 }, 5usize) == ok, 35)
    check(grid.win_x[2usize] == win_x_was + 50.0 && grid.win_y[2usize] == win_y_was + 30.0, 36)
    // a header dragged onto the Column window takes its column out of the grid
    grid.app_open = 0u8
    grid.wiz_open = false
    dg.show_chooser(&grid, true)
    mem.reset(&frame, 0usize)
    let (r1hd, b1hd) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1hd == ok && settle(&harness, r1hd, now + 8100000000i64) == ok, 37)
    let (hb, hb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + 1u64).element)
    check(hb_found, 38)
    let (cw, cw_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.CHOOSER_KEY + 3u64).element)
    check(cw_found, 39)
    check(!grid.hidden[0usize] && !grid.hidden[1usize], 42)
    check(testing.drag(&harness, geometry.Point { x: hb.x + hb.width * 0.5, y: hb.y + hb.height * 0.5 }, geometry.Point { x: cw.x + cw.width * 0.5, y: cw.y + cw.height * 0.5 }, 6usize) == ok, 43)
    check(grid.hidden[0usize] || grid.hidden[1usize], 44)
    // and a hidden column dragged from the Column window back onto a header returns to the grid
    mem.reset(&frame, 0usize)
    let (r1hu, b1hu) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1hu == ok && settle(&harness, r1hu, now + 8200000000i64) == ok, 51)
    let (ib, ib_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.CHOOSER_KEY + 8u64).element)
    check(ib_found, 52)
    let (hb2, hb2_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + 1u64).element)
    check(hb2_found, 47)
    check(testing.drag(&harness, geometry.Point { x: ib.x + ib.width * 0.5, y: ib.y + ib.height * 0.5 }, geometry.Point { x: hb2.x + hb2.width * 0.5, y: hb2.y + hb2.height * 0.5 }, 6usize) == ok, 48)
    check(!grid.hidden[0usize] && !grid.hidden[1usize], 49)
    // a header dropped on the group box asks to group by its column
    dg.show_group_box(&grid, true)
    mem.reset(&frame, 0usize)
    let (r1gb, b1gb) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1gb == ok && settle(&harness, r1gb, now + 8300000000i64) == ok, 53)
    let (gbb, gbb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.GROUP_BOX_KEY).element)
    check(gbb_found, 54)
    let (hb3, hb3_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + 1u64).element)
    check(hb3_found, 55)
    check(testing.drag(&harness, geometry.Point { x: hb3.x + hb3.width * 0.5, y: hb3.y + hb3.height * 0.5 }, geometry.Point { x: gbb.x + gbb.width * 0.5, y: gbb.y + gbb.height * 0.5 }, 6usize) == ok, 56)
    let (grouped_column, grouped) = dg.take_group_drop(&grid)
    check(grouped, 57)
    check(grouped_column == 0usize, 58)
    // a grouping chip dragged out of the group box takes its grouping away
    var chip_levels: [1]grp.GroupLevel = zero
    chip_levels[0usize] = grp.GroupLevel { column: 0usize, descending: false, fold: true }
    var chip_keys: [1]view.Key = zero
    chip_keys[0usize] = view.column_key(0usize, false, true)
    check(grp.group_by(&groupings[0usize], chip_levels[0usize..1usize], chip_keys[0usize..1usize], &scratch) == ok, 59)
    grid.command = 0u8
    mem.reset(&frame, 0usize)
    let (r1ch, b1ch) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1ch == ok && settle(&harness, r1ch, now + 8400000000i64) == ok, 60)
    let (chpb, chpb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.GROUP_BOX_KEY + 16u64).element)
    check(chpb_found, 61)
    let (gbb2, gbb2_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.GROUP_BOX_KEY).element)
    check(gbb2_found, 62)
    check(testing.drag(&harness, geometry.Point { x: chpb.x + chpb.width * 0.5, y: chpb.y + chpb.height * 0.5 }, geometry.Point { x: chpb.x + chpb.width * 0.5, y: gbb2.y + gbb2.height + 80.0 }, 6usize) == ok, 63)
    check(grid.command == dg.CMD_CLEAR_GROUPING, 64)
    // a chip dropped on another swaps their order
    var swap_levels: [2]grp.GroupLevel = zero
    swap_levels[0usize] = grp.GroupLevel { column: 0usize, descending: false, fold: true }
    swap_levels[1usize] = grp.GroupLevel { column: 1usize, descending: false, fold: true }
    var swap_keys: [1]view.Key = zero
    swap_keys[0usize] = view.column_key(0usize, false, true)
    check(grp.group_by(&groupings[0usize], swap_levels[0usize..2usize], swap_keys[0usize..1usize], &scratch) == ok, 65)
    grid.command = 0u8
    mem.reset(&frame, 0usize)
    let (r1sw, b1sw) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1sw == ok && settle(&harness, r1sw, now + 8500000000i64) == ok, 66)
    let (c0b, c0b_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.GROUP_BOX_KEY + 16u64).element)
    let (c1b, c1b_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.GROUP_BOX_KEY + 17u64).element)
    check(c0b_found && c1b_found, 67)
    check(testing.drag(&harness, geometry.Point { x: c0b.x + c0b.width * 0.5, y: c0b.y + c0b.height * 0.5 }, geometry.Point { x: c1b.x + c1b.width * 0.5, y: c1b.y + c1b.height * 0.5 }, 6usize) == ok, 68)
    check(grid.command == dg.CMD_GROUP_SWAP, 69)
    check(grid.command_spec == 0usize, 71)
    // a cell editor settles over frames: it takes the keyboard on its first and selects its whole number from its second
    grid.command = 0u8
    check(dg.begin_edit(&grid, 0usize, 1usize) == ok && grid.editing, 85)
    check(grid.edit_focus_pending, 91)
    var edit_frames = 0usize
    var edit_now = now + 8600000000i64
    while edit_frames < 4usize && (grid.edit_focus_pending || grid.edit_select_pending || edit_frames == 0usize) {
        mem.reset(&frame, 0usize)
        let (r1ed, b1ed) = dg.build(&frame, &grid, &theme, 1280.0)
        check(b1ed == ok && settle(&harness, r1ed, edit_now) == ok, 86)
        edit_now += 100000000i64
        edit_frames += 1usize
    }
    check(!grid.edit_focus_pending, 87)
    check(!grid.edit_select_pending, 88)
    let (_edit_focus, tap_has_focus) = testing.focused(&harness)
    check(tap_has_focus, 89)
    check(edit_frames <= 4usize, 90)
    // Enter in the Options shortcut table is the default button: it closes the window (OK)
    grid.app_open = 0u8
    grid.editing = false
    mtg.show_options(&grid)
    mem.reset(&frame, 0usize)
    let (r1en, b1en) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1en == ok && settle(&harness, r1en, now + 8800000000i64) == ok, 116)
    check(grid.app_open != 0u8, 117)
    let (enr, enr_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852410u64 + 3u64).element)
    check(enr_found, 118)
    var end: input.Pointer = testing.pointer_at(enr.x + enr.width * 0.5, enr.y + enr.height * 0.5)
    check(testing.send(&harness, input.Event { PointerDown: end }) == ok, 119)
    var enu: input.Pointer = testing.pointer_at(5.0, 5.0)
    check(testing.send(&harness, input.Event { PointerUp: enu }) == ok, 120)
    check(testing.press_key(&harness, 13u32, zero) == ok, 167)
    check(grid.app_open == 0u8, 186)
    // Apply commits an edited shortcut table and stays open; Cancel gives back what Apply last kept and closes
    mtg.show_options(&grid)
    screens.opt_code[0usize] = 65u32
    mem.reset(&frame, 0usize)
    let (r1ap, b1ap) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1ap == ok && settle(&harness, r1ap, now + 8900000000i64) == ok, 197)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852407u64), 198)
    check(screens.opt_saved[0usize] == 65u32, 199)
    screens.opt_code[0usize] = 66u32
    mem.reset(&frame, 0usize)
    let (r1ca2, b1ca2) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b1ca2 == ok && settle(&harness, r1ca2, now + 9000000000i64) == ok, 200)
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 852402u64), 201)
    check(screens.opt_code[0usize] == 65u32 && grid.app_open == 0u8, 250)
    // Statistics, Colors tab
    mtg.show_statistics(&grid)
    screens.sw_tab = 0u8
    mem.reset(&frame, 0usize)
    let (r2, b2) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b2 == ok && settle(&harness, r2, now) == ok, 40)
    check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/stat-colors@1x.png", 8usize, 31usize, 31usize, 52usize, "statistics off ", STATS_CEILING), 41)
    // the capture taken from the deck window's own Statistics command: the same dialog over a 12-card deck, where the fixture holds stat-colors' 10
    check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/deck-statistics@1x.png", 8usize, 31usize, 31usize, 52usize, "deck statistics off ", 26400usize), 488)
    let held_st = a.off
    let st_rest = region_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-statistics-rest@1x.png", 8usize, 31usize, 940usize, 470usize, 31usize, 52usize)
    a.off = held_st
    say("hover-statistics-rest off ", st_rest)
    check(st_rest <= 24640usize, 760)
    check(tab_underlined(&harness, a), 70)
    // the tab strip with each tab chosen, and with the pointer on each (v3 draws no hover on a tab), against v3's captures
    let tab_from = a.off
    var tab_i = 0usize
    while tab_i < 11usize {
        screens.sw_tab = u8(tab_i)
        check(testing.hover(&harness, 2.0, 2.0) == ok, 90)
        mem.reset(&frame, 0usize)
        let (tr, te) = dg.build(&frame, &grid, &theme, 1280.0)
        check(te == ok && settle(&harness, tr, now) == ok, 93)
        // v3's chosen tab holds the focus: it was clicked
        check(widget.focus_key(&runtime, grid.key + dg.MENU_KEY + 852199u64 + 1u64 + u64(tab_i)) == ok, 101)
        mem.reset(&frame, 0usize)
        let (fr, fe) = dg.build(&frame, &grid, &theme, 1280.0)
        check(fe == ok && settle(&harness, fr, now) == ok, 102)
        let chosen_files = [11]str{ "docs/ui/looks/ref/windows/states/tab-selected-statistics-1@1x.png", "docs/ui/looks/ref/windows/states/tab-selected-statistics-2@1x.png", "docs/ui/looks/ref/windows/states/tab-selected-statistics-3@1x.png", "docs/ui/looks/ref/windows/states/tab-selected-statistics-4@1x.png", "docs/ui/looks/ref/windows/states/tab-selected-statistics-5@1x.png", "docs/ui/looks/ref/windows/states/tab-selected-statistics-6@1x.png", "docs/ui/looks/ref/windows/states/tab-selected-statistics-7@1x.png", "docs/ui/looks/ref/windows/states/tab-selected-statistics-8@1x.png", "docs/ui/looks/ref/windows/states/tab-selected-statistics-9@1x.png", "docs/ui/looks/ref/windows/states/tab-selected-statistics-10@1x.png", "docs/ui/looks/ref/windows/states/tab-selected-statistics-11@1x.png" }
        let chosen = region_off(&harness, a, chosen_files[tab_i], 8usize, 31usize, 941usize, 26usize, 31usize, 52usize)
        say(chosen_files[tab_i], chosen)
        check(chosen <= 7400usize, 94)
        a.off = tab_from
        tab_i += 1usize
    }
    screens.sw_tab = 0u8
    var over_i = 0usize
    while over_i < 11usize {
        if over_i != 2usize {
            mem.reset(&frame, 0usize)
            let (hr, he) = dg.build(&frame, &grid, &theme, 1280.0)
            check(he == ok && settle(&harness, hr, now) == ok, 95)
            let (tb_at, tb_at_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852199u64 + 1u64 + u64(over_i)).element)
            check(tb_at_found && testing.hover(&harness, tb_at.x + tb_at.width * 0.5, tb_at.y + tb_at.height * 0.5) == ok, 96)
            mem.reset(&frame, 0usize)
            let (hv, hve) = dg.build(&frame, &grid, &theme, 1280.0)
            check(hve == ok && settle(&harness, hv, now) == ok, 97)
    let over_files = [11]str{ "docs/ui/looks/ref/windows/states/hover-tab-statistics-1@1x.png", "docs/ui/looks/ref/windows/states/hover-tab-statistics-2@1x.png", "docs/ui/looks/ref/windows/states/hover-tab-statistics-3@1x.png", "docs/ui/looks/ref/windows/states/hover-tab-statistics-4@1x.png", "docs/ui/looks/ref/windows/states/hover-tab-statistics-5@1x.png", "docs/ui/looks/ref/windows/states/hover-tab-statistics-6@1x.png", "docs/ui/looks/ref/windows/states/hover-tab-statistics-7@1x.png", "docs/ui/looks/ref/windows/states/hover-tab-statistics-8@1x.png", "docs/ui/looks/ref/windows/states/hover-tab-statistics-9@1x.png", "docs/ui/looks/ref/windows/states/hover-tab-statistics-10@1x.png", "docs/ui/looks/ref/windows/states/hover-tab-statistics-11@1x.png" }
            let over = region_off(&harness, a, over_files[over_i], 8usize, 31usize, 941usize, 26usize, 31usize, 52usize)
            say(over_files[over_i], over)
            check(over <= 7400usize, 98)
            a.off = tab_from
        }
        over_i += 1usize
    }
    check(testing.hover(&harness, 2.0, 2.0) == ok, 99)
    mem.reset(&frame, 0usize)
    let (back_r, back_e) = dg.build(&frame, &grid, &theme, 1280.0)
    check(back_e == ok && settle(&harness, back_r, now) == ok, 100)
    // the Close button at rest, then hovered, against v3's state captures (docs/ui/looks/ref/windows/states)
    let rest_off = region_off(&harness, a, "docs/ui/looks/ref/windows/states/dialog-statistics-rest@1x.png", 867usize, 473usize, 71usize, 20usize, 890usize, 494usize)
    say("close rest off ", rest_off)
    check(rest_off <= 400usize, 75)
    let (close_box, close_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852300u64).element)
    check(close_found, 72)
    check(testing.hover(&harness, close_box.x + close_box.width * 0.5, close_box.y + close_box.height * 0.5) == ok, 73)
    mem.reset(&frame, 0usize)
    let (r2h, b2h) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b2h == ok && settle(&harness, r2h, now + 1000000000i64) == ok, 74)
    let hover_off = region_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-button-statistics-close@1x.png", 867usize, 473usize, 71usize, 20usize, 890usize, 494usize)
    say("close hover off ", hover_off)
    check(hover_off <= 400usize, 76)
    // pressed: the face turns #CCE4F7 with a #005499 edge; the pointer leaves before the release, so no Close happens
    let down_at = testing.pointer_at(close_box.x + close_box.width * 0.5, close_box.y + close_box.height * 0.5)
    check(testing.send(&harness, input.Event { PointerDown: down_at }) == ok, 91)
    mem.reset(&frame, 0usize)
    let (r2p, b2p) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b2p == ok && settle(&harness, r2p, now + 1500000000i64) == ok, 92)
    let pressed_off = region_off(&harness, a, "docs/ui/looks/ref/windows/states/button-pressed-statistics-close@1x.png", 867usize, 473usize, 71usize, 20usize, 890usize, 494usize)
    say("close pressed off ", pressed_off)
    check(pressed_off <= 600usize, 93)
    var up_at = testing.pointer_at(close_box.x - 200.0, close_box.y - 150.0)
    check(testing.send(&harness, input.Event { PointerMove: up_at }) == ok, 95)
    up_at.buttons = 0u32
    check(testing.send(&harness, input.Event { PointerUp: up_at }) == ok, 94)
    // v3 draws no hover on a Statistics tab: the strip hovered is the strip at rest
    let strip_rest = region_off(&harness, a, "docs/ui/looks/ref/windows/states/dialog-statistics-rest@1x.png", 8usize, 31usize, 941usize, 24usize, 31usize, 52usize)
    say("tabs rest off ", strip_rest)
    check(strip_rest <= 6500usize, 81)
    let (tab_box, tab_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852200u64 + 2u64).element)
    check(tab_found, 77)
    check(testing.hover(&harness, tab_box.x + tab_box.width * 0.5, tab_box.y + tab_box.height * 0.5) == ok, 78)
    mem.reset(&frame, 0usize)
    let (r2t, b2t) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b2t == ok && settle(&harness, r2t, now + 2000000000i64) == ok, 79)
    let strip_hover = region_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-tab-statistics-3@1x.png", 8usize, 31usize, 941usize, 24usize, 31usize, 52usize)
    say("tabs hover off ", strip_hover)
    check(strip_hover <= strip_rest + 20usize, 80)
    // a tap on a tab raises its page
    let (pick_box, pick_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852200u64 + 4u64).element)
    check(pick_found, 82)
    check(testing.tap(&harness, pick_box.x + pick_box.width * 0.5, pick_box.y + pick_box.height * 0.5) == ok, 83)
    check(screens.sw_tab == 4u8, 84)
    screens.sw_tab = 0u8
    // keys: Tab reaches the Close button, Space presses it, and the window closes
    var reached = false
    var tabs_sent = 0usize
    while tabs_sent < 40usize && !reached {
        check(testing.tab(&harness, false) == ok, 96)
        tabs_sent += 1usize
        let (fe, has_fe) = testing.focused(&harness)
        let ce = testing.by_key(&harness, grid.key + dg.MENU_KEY + 852300u64).element
        if has_fe && fe.slot == ce.slot && fe.generation == ce.generation { reached = true }
    }
    say("tabs to Close ", tabs_sent)
    check(reached, 97)
    check(grid.app_open != 0u8, 98)
    check(testing.press_key(&harness, 32u32, zero) == ok, 99)
    check(grid.app_open == 0u8, 100)
    // Escape closes the dialog as in v3
    mtg.show_statistics(&grid)
    mem.reset(&frame, 0usize)
    let (r2e, b2e) = dg.build(&frame, &grid, &theme, 1280.0)
    check(b2e == ok && settle(&harness, r2e, now + 5000000000i64) == ok, 101)
    check(grid.app_open != 0u8, 102)
    let (esc_box, esc_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852200u64 + 2u64).element)
    check(esc_found, 103)
    check(testing.tap(&harness, esc_box.x + esc_box.width * 0.5, esc_box.y + esc_box.height * 0.5) == ok, 106)
    check(testing.press_key(&harness, 27u32, zero) == ok, 104)
    check(grid.app_open == 0u8, 105)

    // Messages as v3 raised it for a deck of cards without an edition (scripts/grab_v3_messages.ps1)
    var lines: mtg.MessageList = zero
    lines.n = 9usize
    var li = 0usize
    while li < 9usize {
        lines.event[li] = "Import Card"
        lines.time[li] = "17-12-26 10:39:30 AM"
        lines.text[li] = "The card with name \"Chaos Warp\" was not found in any edition"
        li += 1usize
    }
    lines.time[7usize] = "17-12-26 10:39:29 AM"
    lines.time[8usize] = "17-12-26 10:39:29 AM"
    lines.text[0usize] = "The card with name \"Chaos Warp\" was not found in any edition"
    lines.text[1usize] = "The card with name \"Chromatic Lantern\" was not found in any edition"
    lines.text[2usize] = "The card with name \"Fellwar Stone\" was not found in any edition"
    lines.text[3usize] = "The card with name \"Jeweled Amulet\" was not found in any edition"
    lines.text[4usize] = "The card with name \"Mind Stone\" was not found in any edition"
    lines.text[5usize] = "The card with name \"Swiftfoot Boots\" was not found in any edition"
    lines.text[6usize] = "The card with name \"Thought Vessel\" was not found in any edition"
    lines.text[7usize] = "The card with name \"Jet Collector\" was not found in any edition"
    lines.text[8usize] = "The card with name \"Euru, Acorn Scrounger\" was not found in any edition"
    mtg.set_messages(&grid, lines)
    mtg.show_messages(&grid)
    mem.reset(&frame, 0usize)
    let (rm, bm) = dg.build(&frame, &grid, &theme, 1280.0)
    check(bm == ok && settle(&harness, rm, now) == ok, 45)
    check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/messages@1x.png", 8usize, 31usize, 31usize, 52usize, "messages off ", 8230usize), 46)
    // Escape closes the Messages window once focus is in it
    let (mb, mb_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852194u64).element)
    check(mb_found, 181)
    check(testing.tap(&harness, mb.x + 50.0, mb.y + 10.0) == ok, 177)
    check(testing.press_key(&harness, 27u32, zero) == ok, 178)
    check(grid.app_open == 0u8, 179)
    mtg.show_messages(&grid)
    mem.reset(&frame, 0usize)
    let (rm2, bm2) = dg.build(&frame, &grid, &theme, 1280.0)
    check(bm2 == ok && settle(&harness, rm2, now + 100000000i64) == ok, 180)

    // the four tabs captured from v3 (scripts/grab_v3_statistics.ps1)
    var tab = 0usize
    while tab < 10usize {
        mtg.show_statistics(&grid)
        screens.sw_tab = tab_index(tab)
        mem.reset(&frame, 0usize)
        let (rt, bt) = dg.build(&frame, &grid, &theme, 1280.0)
        check(bt == ok && settle(&harness, rt, now + i64(tab) * 3000000000i64) == ok, 50)
        check(measure(&harness, a, tab_path(tab), 8usize, 31usize, 31usize, 52usize, tab_name(tab), tab_ceiling(tab)), 51 + i32(tab))
        if tab == 5usize { check(chevron_drawn(&harness, a), 71) }
        // And/Or are library radios: a tap on Or picks it
        if tab == 0usize {
            let (or_box, or_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 1900001u64).element)
            check(or_found && testing.tap(&harness, or_box.x + 7.0, or_box.y + or_box.height * 0.5) == ok, 784)
            check(screens.stat_pick[0usize] == 1u8, 785)
            screens.stat_pick[0usize] = 0u8
        }
        // the Details Level box is the library's drop-down: a tap opens its list, a second shuts it
        if tab == 5usize {
            let (level_box, level_found) = widget.bounds_of(&runtime, testing.by_key(&harness, grid.key + dg.MENU_KEY + 852640u64).element)
            check(level_found && testing.tap(&harness, level_box.x + level_box.width * 0.5, level_box.y + level_box.height * 0.5) == ok, 782)
            check(screens.opt_drop == 6u8, 783)
            screens.opt_drop = 0u8
        }
        tab += 1usize
    }

    // View > Sort of v3 (TSortColumnsForm, the window with its frame): the columns of its Card Pool
    var sort_specs: [15]dg.ColumnSpec = zero
    sort_specs[0usize] = dg.ColumnSpec { title: "Favorite", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[1usize] = dg.ColumnSpec { title: "ES", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[2usize] = dg.ColumnSpec { title: "Name", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[3usize] = dg.ColumnSpec { title: "Legal", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[4usize] = dg.ColumnSpec { title: "Edition", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[5usize] = dg.ColumnSpec { title: "Color", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[6usize] = dg.ColumnSpec { title: "Type", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[7usize] = dg.ColumnSpec { title: "Rarity", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[8usize] = dg.ColumnSpec { title: "Cost", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[9usize] = dg.ColumnSpec { title: "P/T", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[10usize] = dg.ColumnSpec { title: "Text", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[11usize] = dg.ColumnSpec { title: "Flavor", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[12usize] = dg.ColumnSpec { title: "Artist", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[13usize] = dg.ColumnSpec { title: "Number", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    sort_specs[14usize] = dg.ColumnSpec { title: "Qty", width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    let (sort_made, sort_made_error) = dg.create(a, t, &groupings[0usize], sort_specs[0..], dg.no_events(), 1000u64)
    check(sort_made_error == ok, 62)
    var sort_grid = sort_made
    dg.set_look(&sort_grid, gl.v3())
    dg.open_sort_dialog(&sort_grid)
    sort_grid.sort_marks[4usize] = 2u8
    sort_grid.sort_marks[7usize] = 1u8
    mem.reset(&frame, 0usize)
    let (rs, bs) = dg.build(&frame, &sort_grid, &theme, 1280.0)
    check(bs == ok && settle(&harness, rs, now + 40000000000i64) == ok, 60)
    check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/view-sort@1x.png", 0usize, 0usize, usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), "sort off ", 12190usize), 61)
    // the buttons hovered, held down and focused, against v3's state captures
    let st0 = button_off(&harness, a, &frame, &sort_grid, &theme, &runtime, sort_grid.key + dg.MENU_KEY + 699990u64, "docs/ui/looks/ref/windows/states/hover-button-sort-clear@1x.png", 0u8, usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), now + 41000000000i64)
    say("hover-button-sort-clear off ", st0)
    check(st0 <= 550usize, 500)
    let st1 = button_off(&harness, a, &frame, &sort_grid, &theme, &runtime, sort_grid.key + dg.MENU_KEY + 699990u64, "docs/ui/looks/ref/windows/states/button-pressed-sort-clear@1x.png", 1u8, usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), now + 41100000000i64)
    say("button-pressed-sort-clear off ", st1)
    check(st1 <= 730usize, 501)
    let st2 = button_off(&harness, a, &frame, &sort_grid, &theme, &runtime, sort_grid.key + dg.MENU_KEY + 699991u64, "docs/ui/looks/ref/windows/states/hover-button-sort-ok@1x.png", 0u8, usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), now + 41200000000i64)
    say("hover-button-sort-ok off ", st2)
    check(st2 <= 500usize, 502)
    let st3 = button_off(&harness, a, &frame, &sort_grid, &theme, &runtime, sort_grid.key + dg.MENU_KEY + 699991u64, "docs/ui/looks/ref/windows/states/button-pressed-sort-ok@1x.png", 1u8, usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), now + 41300000000i64)
    say("button-pressed-sort-ok off ", st3)
    check(st3 <= 670usize, 503)
    // the window with the pointer on it, against v3's state captures
    let sr0_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/dialog-sort-rest@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 2usize, 2usize, 0u8, now + 41120000000i64 + 500000000i64)
    say("dialog-sort-rest off ", sr0_off)
    check(sr0_off <= 14590usize, 700)
    let sr1_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/hover-sort-rest@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 2usize, 2usize, 0u8, now + 41140000000i64 + 500000000i64)
    say("hover-sort-rest off ", sr1_off)
    check(sr1_off <= 14590usize, 701)
    let sr2_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-row-sort@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 100usize, 127usize, 0u8, now + 41160000000i64 + 500000000i64)
    say("hover-grid-row-sort off ", sr2_off)
    check(sr2_off <= 14590usize, 702)
    let sr3_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-cell-sort-order@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 240usize, 127usize, 0u8, now + 41180000000i64 + 500000000i64)
    say("hover-grid-cell-sort-order off ", sr3_off)
    check(sr3_off <= 14590usize, 703)
    let sr4_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-header-sort-column@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 100usize, 52usize, 0u8, now + 41200000000i64 + 500000000i64)
    say("hover-grid-header-sort-column off ", sr4_off)
    check(sr4_off <= 17200usize, 704)
    let sr5_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-header-sort-order@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 240usize, 52usize, 0u8, now + 41220000000i64 + 500000000i64)
    say("hover-grid-header-sort-order off ", sr5_off)
    check(sr5_off <= 17120usize, 705)
    let sr6_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/grid-header-pressed-sort@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 100usize, 52usize, 1u8, now + 41240000000i64 + 500000000i64)
    say("grid-header-pressed-sort off ", sr6_off)
    check(sr6_off <= 20020usize, 706)
    let sr7_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/hover-scroll-bar-thumb-sort@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 340usize, 100usize, 0u8, now + 41260000000i64 + 500000000i64)
    say("hover-scroll-bar-thumb-sort off ", sr7_off)
    check(sr7_off <= 15020usize, 707)
    let sr8_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/scroll-bar-thumb-pressed-sort@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 340usize, 100usize, 1u8, now + 41280000000i64 + 500000000i64)
    say("scroll-bar-thumb-pressed-sort off ", sr8_off)
    check(sr8_off <= 15020usize, 708)
    // more of this window under the pointer, against v3's state captures
    let sx0_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/grid-row-selected-focused-sort@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 100usize, 108usize, 2u8, now + 41200000000i64)
    say("grid-row-selected-focused-sort off ", sx0_off)
    check(sx0_off <= 17480usize, 730)
    let sx1_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/grid-row-selected-unfocused-sort@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 100usize, 108usize, 2u8, now + 41220000000i64)
    say("grid-row-selected-unfocused-sort off ", sx1_off)
    check(sx1_off <= 17480usize, 731)
    let sx2_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/image-combo-box-cell-editor-sort@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 240usize, 89usize, 2u8, now + 41240000000i64)
    say("image-combo-box-cell-editor-sort off ", sx2_off)
    check(sx2_off <= 17880usize, 732)
    let sx3_off = win_off(&harness, a, &frame, &sort_grid, &theme, "docs/ui/looks/ref/windows/states/image-combo-box-open-dialog-sort@1x.png", usize(sort_grid.win_x[0usize]), usize(sort_grid.win_y[0usize]), 367usize, 347usize, 240usize, 89usize, 2u8, now + 41260000000i64)
    say("image-combo-box-open-dialog-sort off ", sx3_off)
    check(sx3_off <= 17780usize, 733)
    // a click on a row cycles its order (None, then Ascending)
    let (sr, sr_found) = widget.bounds_of(&runtime, testing.by_key(&harness, sort_grid.key + dg.MENU_KEY + 700000u64).element)
    check(sr_found, 63)
    check(testing.tap(&harness, sr.x + 20.0, sr.y + 8.0) == ok, 64)
    check(sort_grid.sort_marks[0usize] == 1u8, 65)
    // the band grid's Customization window with its Columns tab: eight hidden columns
    let cols_titles: [8]str = [8]str{ "Artist", "Edition Name", "Flavor", "Legal", "No", "Power", "Row", "Toughness" }
    var cols_specs: [8]dg.ColumnSpec = zero
    var ci = 0usize
    while ci < 8usize {
        cols_specs[ci] = dg.ColumnSpec { title: cols_titles[ci], width: 100.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
        ci += 1usize
    }
    let (cols_made, cols_made_error) = dg.create(a, t, &groupings[0usize], cols_specs[0..], dg.no_events(), 1100u64)
    check(cols_made_error == ok, 66)
    var cols_grid = cols_made
    dg.set_look(&cols_grid, gl.v3())
    dg.set_band_tabs(&cols_grid, true)
    ci = 0usize
    while ci < 8usize {
        cols_grid.hidden[ci] = true
        ci += 1usize
    }
    dg.show_chooser(&cols_grid, true)
    cols_grid.chooser_placed = true
    cols_grid.chooser_active = true
    cols_grid.chooser_x = 100.0
    cols_grid.chooser_y = 100.0
    mem.reset(&frame, 0usize)
    let (rc, bc) = dg.build(&frame, &cols_grid, &theme, 1280.0)
    check(bc == ok && settle(&harness, rc, now + 40000000000i64) == ok, 67)
    check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/view-show-columns@1x.png", 0usize, 0usize, usize(cols_grid.chooser_x), usize(cols_grid.chooser_y), "show columns off ", 2860usize), 68)
    // the Customization window under the pointer, against v3's state captures
    let cu0_off = win_off(&harness, a, &frame, &cols_grid, &theme, "docs/ui/looks/ref/windows/states/dialog-customization-rest@1x.png", usize(cols_grid.chooser_x), usize(cols_grid.chooser_y), 180usize, 300usize, 2usize, 2usize, 0u8, now + 40300000000i64)
    say("dialog-customization-rest off ", cu0_off)
    check(cu0_off <= 4090usize, 718)
    let cu1_off = win_off(&harness, a, &frame, &cols_grid, &theme, "docs/ui/looks/ref/windows/states/hover-customization-rest@1x.png", usize(cols_grid.chooser_x), usize(cols_grid.chooser_y), 180usize, 300usize, 2usize, 2usize, 0u8, now + 40320000000i64)
    say("hover-customization-rest off ", cu1_off)
    check(cu1_off <= 4090usize, 719)
    let cu2_off = win_off(&harness, a, &frame, &cols_grid, &theme, "docs/ui/looks/ref/windows/states/hover-tab-customization-columns@1x.png", usize(cols_grid.chooser_x), usize(cols_grid.chooser_y), 180usize, 300usize, 79usize, 43usize, 0u8, now + 40340000000i64)
    say("hover-tab-customization-columns off ", cu2_off)
    check(cu2_off <= 4090usize, 720)
    let cu3_off = win_off(&harness, a, &frame, &cols_grid, &theme, "docs/ui/looks/ref/windows/states/tab-pressed-customization-columns@1x.png", usize(cols_grid.chooser_x), usize(cols_grid.chooser_y), 180usize, 300usize, 79usize, 43usize, 1u8, now + 40360000000i64)
    say("tab-pressed-customization-columns off ", cu3_off)
    check(cu3_off <= 25340usize, 721)
    let cu4_off = win_off(&harness, a, &frame, &cols_grid, &theme, "docs/ui/looks/ref/windows/states/hover-list-box-row-customization@1x.png", usize(cols_grid.chooser_x), usize(cols_grid.chooser_y), 180usize, 300usize, 40usize, 68usize, 0u8, now + 40380000000i64)
    say("hover-list-box-row-customization off ", cu4_off)
    check(cu4_off <= 4090usize, 722)
    let cu5_off = win_off(&harness, a, &frame, &cols_grid, &theme, "docs/ui/looks/ref/windows/states/hover-list-box-row2-customization@1x.png", usize(cols_grid.chooser_x), usize(cols_grid.chooser_y), 180usize, 300usize, 40usize, 87usize, 0u8, now + 40400000000i64)
    say("hover-list-box-row2-customization off ", cu5_off)
    check(cu5_off <= 6470usize, 723)
    // more of this window under the pointer, against v3's state captures
    let cx0_off = win_off(&harness, a, &frame, &cols_grid, &theme, "docs/ui/looks/ref/windows/states/list-box-row-selected-focused-customization@1x.png", usize(cols_grid.chooser_x), usize(cols_grid.chooser_y), 180usize, 300usize, 40usize, 68usize, 2u8, now + 40400000000i64)
    say("list-box-row-selected-focused-customization off ", cx0_off)
    check(cx0_off <= 11240usize, 734)
    let cx1_off = win_off(&harness, a, &frame, &cols_grid, &theme, "docs/ui/looks/ref/windows/states/list-box-row-selected-unfocused-customization@1x.png", usize(cols_grid.chooser_x), usize(cols_grid.chooser_y), 180usize, 300usize, 40usize, 68usize, 2u8, now + 40420000000i64)
    say("list-box-row-selected-unfocused-customization off ", cx1_off)
    check(cx1_off <= 11470usize, 735)
    // a tap on the Bands tab shows the bands, and a tap on a column of the Columns tab takes it back into the grid
    let (bt, bt_found) = widget.bounds_of(&runtime, testing.by_key(&harness, cols_grid.key + dg.CHOOSER_KEY + 6u64).element)
    check(bt_found, 69)
    check(testing.tap(&harness, bt.x + 10.0, bt.y + 8.0) == ok, 72)
    check(cols_grid.chooser_bands, 73)
    // the criteria editor (v3's Advanced Filter) with no condition yet
    let (crit_made, crit_made_error) = dg.create(a, t, &groupings[0usize], cols_specs[0..], dg.no_events(), 1200u64)
    check(crit_made_error == ok, 74)
    var crit_grid = crit_made
    dg.set_look(&crit_grid, gl.v3())
    dg.open_criteria_editor(&crit_grid)
    mem.reset(&frame, 0usize)
    let (rf, bf) = dg.build(&frame, &crit_grid, &theme, 1280.0)
    check(bf == ok && settle(&harness, rf, now + 40000000000i64) == ok, 75)
    check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/search-advanced-filter@1x.png", 0usize, 0usize, usize(crit_grid.win_x[3usize]), usize(crit_grid.win_y[3usize]), "filter off ", 4130usize), 76)
    // the buttons hovered, held down and focused, against v3's state captures
    let st4 = button_off(&harness, a, &frame, &crit_grid, &theme, &runtime, crit_grid.key + dg.MENU_KEY + 899993u64, "docs/ui/looks/ref/windows/states/hover-button-advanced-filter-ok@1x.png", 0u8, usize(crit_grid.win_x[3usize]), usize(crit_grid.win_y[3usize]), now + 41000000000i64)
    say("hover-button-advanced-filter-ok off ", st4)
    check(st4 <= 400usize, 504)
    let st5 = button_off(&harness, a, &frame, &crit_grid, &theme, &runtime, crit_grid.key + dg.MENU_KEY + 899993u64, "docs/ui/looks/ref/windows/states/button-pressed-advanced-filter-ok@1x.png", 1u8, usize(crit_grid.win_x[3usize]), usize(crit_grid.win_y[3usize]), now + 41100000000i64)
    say("button-pressed-advanced-filter-ok off ", st5)
    check(st5 <= 550usize, 505)
    let st6 = button_off(&harness, a, &frame, &crit_grid, &theme, &runtime, crit_grid.key + dg.MENU_KEY + 899991u64, "docs/ui/looks/ref/windows/states/hover-button-advanced-filter-open@1x.png", 0u8, usize(crit_grid.win_x[3usize]), usize(crit_grid.win_y[3usize]), now + 41200000000i64)
    say("hover-button-advanced-filter-open off ", st6)
    check(st6 <= 540usize, 506)
    let st7 = button_off(&harness, a, &frame, &crit_grid, &theme, &runtime, crit_grid.key + dg.MENU_KEY + 899991u64, "docs/ui/looks/ref/windows/states/button-pressed-advanced-filter-open@1x.png", 1u8, usize(crit_grid.win_x[3usize]), usize(crit_grid.win_y[3usize]), now + 41300000000i64)
    say("button-pressed-advanced-filter-open off ", st7)
    check(st7 <= 700usize, 507)
    // the window with the pointer on it, against v3's state captures
    let af0_off = win_off(&harness, a, &frame, &crit_grid, &theme, "docs/ui/looks/ref/windows/states/dialog-advanced-filter-rest@1x.png", usize(crit_grid.win_x[3usize]), usize(crit_grid.win_y[3usize]), 560usize, 355usize, 2usize, 2usize, 0u8, now + 41420000000i64 + 500000000i64)
    say("dialog-advanced-filter-rest off ", af0_off)
    check(af0_off <= 7580usize, 709)
    let af1_off = win_off(&harness, a, &frame, &crit_grid, &theme, "docs/ui/looks/ref/windows/states/hover-advanced-filter-rest@1x.png", usize(crit_grid.win_x[3usize]), usize(crit_grid.win_y[3usize]), 560usize, 355usize, 2usize, 2usize, 0u8, now + 41440000000i64 + 500000000i64)
    say("hover-advanced-filter-rest off ", af1_off)
    check(af1_off <= 7580usize, 710)
    let af2_off = win_off(&harness, a, &frame, &crit_grid, &theme, "docs/ui/looks/ref/windows/states/hover-filter-control-advanced-filter-root@1x.png", usize(crit_grid.win_x[3usize]), usize(crit_grid.win_y[3usize]), 560usize, 355usize, 103usize, 42usize, 0u8, now + 41460000000i64 + 500000000i64)
    say("hover-filter-control-advanced-filter-root off ", af2_off)
    check(af2_off <= 7580usize, 711)
    // more of this window under the pointer, against v3's state captures
    let fx0_off = win_off(&harness, a, &frame, &crit_grid, &theme, "docs/ui/looks/ref/windows/states/filter-control-focused-advanced-filter@1x.png", usize(crit_grid.win_x[3usize]), usize(crit_grid.win_y[3usize]), 560usize, 355usize, 103usize, 42usize, 2u8, now + 40500000000i64)
    say("filter-control-focused-advanced-filter off ", fx0_off)
    check(fx0_off <= 7580usize, 736)
    // the Conditional Formatting Rules Manager with no rule yet
    let (rules_made, rules_made_error) = dg.create(a, t, &groupings[0usize], cols_specs[0..], dg.no_events(), 1200u64)
    check(rules_made_error == ok, 77)
    var rules_grid = rules_made
    dg.set_look(&rules_grid, gl.v3())
    dg.open_rules_manager(&rules_grid)
    mem.reset(&frame, 0usize)
    let (rr, br) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(br == ok && settle(&harness, rr, now + 40000000000i64) == ok, 78)
    check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/view-conditional-formatting@1x.png", 0usize, 0usize, usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), "rules off ", 4360usize), 79)
    // more of this window under the pointer, against v3's state captures
    let cf0_off = win_off(&harness, a, &frame, &rules_grid, &theme, "docs/ui/looks/ref/windows/states/dialog-conditional-formatting-rest@1x.png", usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), 700usize, 421usize, 2usize, 2usize, 0u8, now + 40700000000i64)
    say("dialog-conditional-formatting-rest off ", cf0_off)
    check(cf0_off <= 9820usize, 737)
    let cf1_off = win_off(&harness, a, &frame, &rules_grid, &theme, "docs/ui/looks/ref/windows/states/hover-conditional-formatting-rest@1x.png", usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), 700usize, 421usize, 2usize, 2usize, 0u8, now + 40720000000i64)
    say("hover-conditional-formatting-rest off ", cf1_off)
    check(cf1_off <= 9820usize, 738)
    let cf2_off = win_off(&harness, a, &frame, &rules_grid, &theme, "docs/ui/looks/ref/windows/states/hover-combo-box-drop-conditional-formatting-show@1x.png", usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), 700usize, 421usize, 282usize, 51usize, 0u8, now + 40740000000i64)
    say("hover-combo-box-drop-conditional-formatting-show off ", cf2_off)
    check(cf2_off <= 11970usize, 739)
    let cf3_off = win_off(&harness, a, &frame, &rules_grid, &theme, "docs/ui/looks/ref/windows/states/hover-button-conditional-formatting-apply@1x.png", usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), 700usize, 421usize, 639usize, 390usize, 0u8, now + 40760000000i64)
    say("hover-button-conditional-formatting-apply off ", cf3_off)
    check(cf3_off <= 9820usize, 740)
    let cf4_off = win_off(&harness, a, &frame, &rules_grid, &theme, "docs/ui/looks/ref/windows/states/button-focused-conditional-formatting-apply@1x.png", usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), 700usize, 421usize, 639usize, 390usize, 2u8, now + 40780000000i64)
    say("button-focused-conditional-formatting-apply off ", cf4_off)
    check(cf4_off <= 9760usize, 741)
    let cf5_off = win_off(&harness, a, &frame, &rules_grid, &theme, "docs/ui/looks/ref/windows/states/hover-tree-list-conditional-formatting@1x.png", usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), 700usize, 421usize, 300usize, 200usize, 0u8, now + 40800000000i64)
    say("hover-tree-list-conditional-formatting off ", cf5_off)
    check(cf5_off <= 9820usize, 742)
    let cf6_off = win_off(&harness, a, &frame, &rules_grid, &theme, "docs/ui/looks/ref/windows/states/tree-list-focused-conditional-formatting@1x.png", usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), 700usize, 421usize, 300usize, 200usize, 2u8, now + 40820000000i64)
    say("tree-list-focused-conditional-formatting off ", cf6_off)
    check(cf6_off <= 9630usize, 743)
    let cf7_off = win_off(&harness, a, &frame, &rules_grid, &theme, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-conditional-formatting-show@1x.png", usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), 700usize, 421usize, 282usize, 51usize, 2u8, now + 40840000000i64)
    say("combo-box-open-dialog-conditional-formatting-show off ", cf7_off)
    check(cf7_off <= 16250usize, 744)
    let cf8_off = win_off(&harness, a, &frame, &rules_grid, &theme, "docs/ui/looks/ref/windows/states/combo-box-open-dialog-conditional-formatting-show-row2@1x.png", usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), 700usize, 421usize, 282usize, 51usize, 2u8, now + 40860000000i64)
    say("combo-box-open-dialog-conditional-formatting-show-row2 off ", cf8_off)
    check(cf8_off <= 11980usize, 745)
    // the drop-down list of "Show formatting rules for", against v3's captures of the popup
    let scope_key = rules_grid.key + dg.MENU_KEY + 799970u64
    rules_grid.rules_scope_open = true
    mem.reset(&frame, 0usize)
    let (lo0, lo0_error) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(lo0_error == ok && settle(&harness, lo0, now + 42500000000i64) == ok, 770)
    let list_held0 = a.off
    let li0_off = list_off(&harness, a, &runtime, scope_key, "docs/ui/looks/ref/windows/states/combo-box-open-list-conditional-formatting-show@1x.png", "cf")
    a.off = list_held0
    say("combo-box-open-list-conditional-formatting-show off ", li0_off)
    check(li0_off <= 4190usize, 774)
    check(testing.hover(&harness, 2.0, 2.0) == ok, 780)
    mem.reset(&frame, 0usize)
    let (lo1, lo1_error) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(lo1_error == ok && settle(&harness, lo1, now + 42540000000i64) == ok, 770)
    let (at1, at1_found) = widget.bounds_of(&runtime, testing.by_key(&harness, scope_key).element)
    check(at1_found, 771)
    check(testing.hover(&harness, at1.x + 20.0, at1.y + at1.height + 33.0) == ok, 772)
    mem.reset(&frame, 0usize)
    let (lh1, lh1_error) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(lh1_error == ok && settle(&harness, lh1, now + 42560000000i64) == ok, 773)
    let list_held1 = a.off
    let li1_off = list_off(&harness, a, &runtime, scope_key, "docs/ui/looks/ref/windows/states/combo-box-open-list-conditional-formatting-show-row2@1x.png", "cf")
    a.off = list_held1
    say("combo-box-open-list-conditional-formatting-show-row2 off ", li1_off)
    check(li1_off <= 4400usize, 775)
    check(testing.hover(&harness, 2.0, 2.0) == ok, 780)
    mem.reset(&frame, 0usize)
    let (lo2, lo2_error) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(lo2_error == ok && settle(&harness, lo2, now + 42580000000i64) == ok, 770)
    let list_held2 = a.off
    let li2_off = list_off(&harness, a, &runtime, scope_key, "docs/ui/looks/ref/windows/states/hover-combo-list-conditional-formatting-show-open@1x.png", "cf")
    a.off = list_held2
    say("hover-combo-list-conditional-formatting-show-open off ", li2_off)
    check(li2_off <= 6590usize, 776)
    check(testing.hover(&harness, 2.0, 2.0) == ok, 780)
    mem.reset(&frame, 0usize)
    let (lo3, lo3_error) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(lo3_error == ok && settle(&harness, lo3, now + 42620000000i64) == ok, 770)
    let (at3, at3_found) = widget.bounds_of(&runtime, testing.by_key(&harness, scope_key).element)
    check(at3_found, 771)
    check(testing.hover(&harness, at3.x + 20.0, at3.y + at3.height + 7.0) == ok, 772)
    mem.reset(&frame, 0usize)
    let (lh3, lh3_error) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(lh3_error == ok && settle(&harness, lh3, now + 42640000000i64) == ok, 773)
    let list_held3 = a.off
    let li3_off = list_off(&harness, a, &runtime, scope_key, "docs/ui/looks/ref/windows/states/hover-combo-list-conditional-formatting-show-row1@1x.png", "cf")
    a.off = list_held3
    say("hover-combo-list-conditional-formatting-show-row1 off ", li3_off)
    check(li3_off <= 3760usize, 777)
    check(testing.hover(&harness, 2.0, 2.0) == ok, 780)
    mem.reset(&frame, 0usize)
    let (lo4, lo4_error) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(lo4_error == ok && settle(&harness, lo4, now + 42660000000i64) == ok, 770)
    let (at4, at4_found) = widget.bounds_of(&runtime, testing.by_key(&harness, scope_key).element)
    check(at4_found, 771)
    check(testing.hover(&harness, at4.x + 20.0, at4.y + at4.height + 33.0) == ok, 772)
    mem.reset(&frame, 0usize)
    let (lh4, lh4_error) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(lh4_error == ok && settle(&harness, lh4, now + 42680000000i64) == ok, 773)
    let list_held4 = a.off
    let li4_off = list_off(&harness, a, &runtime, scope_key, "docs/ui/looks/ref/windows/states/hover-combo-list-conditional-formatting-show-row2@1x.png", "cf")
    a.off = list_held4
    say("hover-combo-list-conditional-formatting-show-row2 off ", li4_off)
    check(li4_off <= 6460usize, 778)
    check(testing.hover(&harness, 2.0, 2.0) == ok, 780)
    mem.reset(&frame, 0usize)
    let (lo5, lo5_error) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(lo5_error == ok && settle(&harness, lo5, now + 42700000000i64) == ok, 770)
    let (at5, at5_found) = widget.bounds_of(&runtime, testing.by_key(&harness, scope_key).element)
    check(at5_found, 771)
    check(testing.hover(&harness, at5.x + 20.0, at5.y + at5.height + 98.0) == ok, 772)
    mem.reset(&frame, 0usize)
    let (lh5, lh5_error) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(lh5_error == ok && settle(&harness, lh5, now + 42720000000i64) == ok, 773)
    let list_held5 = a.off
    let li5_off = list_off(&harness, a, &runtime, scope_key, "docs/ui/looks/ref/windows/states/hover-combo-list-conditional-formatting-show-row3@1x.png", "cf")
    a.off = list_held5
    say("hover-combo-list-conditional-formatting-show-row3 off ", li5_off)
    check(li5_off <= 3890usize, 779)
    check(testing.hover(&harness, 2.0, 2.0) == ok, 780)
    rules_grid.rules_scope_open = false
    mem.reset(&frame, 0usize)
    let (shut_scope, shut_scope_error) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(shut_scope_error == ok && settle(&harness, shut_scope, now + 42900000000i64) == ok, 781)
    // the buttons hovered, held down and focused, against v3's state captures
    let st8 = button_off(&harness, a, &frame, &rules_grid, &theme, &runtime, rules_grid.key + dg.MENU_KEY + 799980u64, "docs/ui/looks/ref/windows/states/hover-button-conditional-formatting-new-rule@1x.png", 0u8, usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), now + 41000000000i64)
    say("hover-button-conditional-formatting-new-rule off ", st8)
    check(st8 <= 1040usize, 508)
    let st9 = button_off(&harness, a, &frame, &rules_grid, &theme, &runtime, rules_grid.key + dg.MENU_KEY + 799980u64, "docs/ui/looks/ref/windows/states/button-pressed-conditional-formatting-new-rule@1x.png", 1u8, usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), now + 41100000000i64)
    say("button-pressed-conditional-formatting-new-rule off ", st9)
    check(st9 <= 1280usize, 509)
    let st10 = button_off(&harness, a, &frame, &rules_grid, &theme, &runtime, rules_grid.key + dg.MENU_KEY + 799990u64, "docs/ui/looks/ref/windows/states/hover-button-conditional-formatting-ok@1x.png", 0u8, usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), now + 41200000000i64)
    say("hover-button-conditional-formatting-ok off ", st10)
    check(st10 <= 430usize, 510)
    let st11 = button_off(&harness, a, &frame, &rules_grid, &theme, &runtime, rules_grid.key + dg.MENU_KEY + 799990u64, "docs/ui/looks/ref/windows/states/button-pressed-conditional-formatting-ok@1x.png", 1u8, usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), now + 41300000000i64)
    say("button-pressed-conditional-formatting-ok off ", st11)
    check(st11 <= 600usize, 511)
    let st12 = button_off(&harness, a, &frame, &rules_grid, &theme, &runtime, rules_grid.key + dg.MENU_KEY + 799981u64, "docs/ui/looks/ref/windows/states/hover-button-conditional-formatting-edit-rule-disabled@1x.png", 0u8, usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), now + 41400000000i64)
    say("hover-button-conditional-formatting-edit-rule-disabled off ", st12)
    check(st12 <= 770usize, 512)
    let st13 = button_off(&harness, a, &frame, &rules_grid, &theme, &runtime, rules_grid.key + dg.MENU_KEY + 799981u64, "docs/ui/looks/ref/windows/states/button-disabled-conditional-formatting-edit-rule@1x.png", 3u8, usize(rules_grid.win_x[1usize]), usize(rules_grid.win_y[1usize]), now + 41500000000i64)
    say("button-disabled-conditional-formatting-edit-rule off ", st13)
    check(st13 <= 770usize, 513)
    let (rs_made, rs_error) = gr.create(a, t, 8usize)
    check(rs_error == ok, 480)
    var rset = rs_made
    var q1 = gr.rule(0usize, gr.Kind.CellIs)
    q1.op = gr.Op.Eq
    q1.text = "Mythic"
    q1.has_fill = true
    q1.fill = paint.rgba(0.2, 0.7, 0.3, 1.0)
    let (_i1, f1) = gr.add(a, &rset, q1)
    var q2 = gr.rule(1usize, gr.Kind.Bar)
    q2.fill = paint.rgba(0.1, 0.2, 0.9, 1.0)
    let (_i2, f2) = gr.add(a, &rset, q2)
    var q3 = gr.rule(0usize, gr.Kind.Blank)
    q3.stop = true
    q3.whole_row = true
    let (_i3, f3) = gr.add(a, &rset, q3)
    check(f1 == ok && f2 == ok && f3 == ok && gr.refresh(&rset, a) == ok, 481)
    dg.set_rules(&rules_grid, &rset)
    mem.reset(&frame, 0usize)
    let (rr2, br2) = dg.build(&frame, &rules_grid, &theme, 1280.0)
    check(br2 == ok && settle(&harness, rr2, now + 40000000000i64) == ok, 482)
    // a tap on the second rule's row selects it
    check(testing.tap(&harness, rules_grid.win_x[1usize] + 120.0, rules_grid.win_y[1usize] + 180.0) == ok, 483)
    check(rules_grid.rules_selected == 1usize, 484)
    // a tap on the third rule's Stop If True cell clears its flag
    check(rset.rules[2usize].stop, 485)
    check(testing.tap(&harness, rules_grid.win_x[1usize] + 620.0, rules_grid.win_y[1usize] + 210.0) == ok, 486)
    check(!rset.rules[2usize].stop, 487)
    os.exit(0)
    ret ok
}
