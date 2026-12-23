// MTG Studio's About window (examples/mtg, mtg.about) against the v3 capture: the structural pixels off, the artwork drawn
// from the application's texture, the Details tab, and a tap on OK.
use e.fmt.bmp
use e.fmt.jpeg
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
use mtg.mainwindow
use mtg.maingrids
use e.text.fontset as fontset
fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn say(label: str, n: usize) {
    var buf: [128]u8 = zero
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
fn is_vector(n: widget.Node, depth: usize) -> bool {
    switch n.kind {
    case .Custom:
        ret true
    default:
        var i = 0usize
        while i < n.children.len && depth < 4usize {
            if is_vector(n.children[i], depth + 1usize) { ret true }
            i += 1usize
        }
        ret false
    }
}

// the pool's icon column draws v3's own set symbols (icSetSymbols SVG through the library's vector mark), not a baked bitmap: the cell is a stack holding a custom node
fn symbol_is_svg(a: *mem.Arena, theme: *const control.Theme) -> bool {
    var cell: widget.Node = zero
    var cell_error: err = ok
    let windows = style.windows(.Light)
    let windows_theme = control.Theme { tokens: &windows, fonts: theme.fonts, language: "", runtime: theme.runtime }
    cell_error = maingrids.coll_cell(mem.cast[*void](&cell), a, &windows_theme, 1usize, 0usize, &cell)
    if cell_error != ok { ret false }
    // a baked bitmap is the cell's own custom node; the vector mark sits inside the cell's stack
    var nested = false
    var i = 0usize
    while i < cell.children.len {
        if is_vector(cell.children[i], 0usize) { nested = true }
        i += 1usize
    }
    ret nested
}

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

// the capture predates the removal of the left panel's two-tab strip (282 x 29), so the window now differs from it by that strip as well
const MAIN_CEILING: usize = 60400usize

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

// Marker magenta (#FF00FF) pixels in the rectangle (x0, y0) to (x1, y1) of the frame: the navigator draws the picture the application supplied.
fn marker_in(h: *testing.Harness, a: *mem.Arena, x0: usize, y0: usize, x1: usize, y1: usize) -> usize {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret 0usize }
    var hits = 0usize
    var y = y0
    while y < y1 {
        var x = x0
        while x < x1 {
            let at = y * shot.stride + x * 4usize
            if usize(shot.pixels[at]) > 200usize && usize(shot.pixels[at + 1usize]) < 60usize && usize(shot.pixels[at + 2usize]) > 200usize { hits += 1usize }
            x += 1usize
        }
        y += 1usize
    }
    say("marker pixels ", hits)
    ret hits
}

fn tap_key(h: *testing.Harness, runtime: *widget.Runtime, key: widget.Key) -> bool {
    let (b, found) = widget.bounds_of(runtime, testing.by_key(h, key).element)
    if !found { ret false }
    ret testing.tap(h, b.x + b.width * 0.5, b.y + b.height * 0.5) == ok
}

fn settle(h: *testing.Harness, root: widget.Node, start: i64) -> err {
    var step = 0i64
    while step < 6i64 {
        let pumped = testing.pump(h, root, time.Instant { nanos: start + step * 250000000i64 })
        if pumped != ok {
            say("pump failed at step ", usize(step))
            if pumped == scene.Invalid { say("pump error is scene.Invalid ", 1usize) }
            if pumped == scene.TooLarge { say("pump error is scene.TooLarge ", 1usize) }
            if pumped == scene.OutOfMemory { say("pump error is scene.OutOfMemory ", 1usize) }
            if pumped == scene.Lost { say("pump error is scene.Lost ", 1usize) }
            if pumped == widget.DuplicateKey { say("pump error is widget.DuplicateKey ", 1usize) }
            if pumped == widget.InvalidTree { say("pump error is widget.InvalidTree ", 1usize) }
            if pumped == widget.TooDeep { say("pump error is widget.TooDeep ", 1usize) }
            if pumped == widget.TooLarge { say("pump error is widget.TooLarge ", 1usize) }
            ret pumped
        }
        step += 1i64
    }
    ret ok
}

// One toolbar button's crop off v3's capture of the whole window with the pointer on it (held down when `down`): the harness holds
// the window's client 24 right and 21 down of the capture.
fn bar_off(h: *testing.Harness, a: *mem.Arena, frame: *mem.Arena, grid: *dg.Grid, theme: *const control.Theme, path: str, x: usize, y: usize, w: usize, hh: usize, down: bool, now: time.Instant) -> usize {
    let px = f32(x + 24usize) + f32(w) * 0.5
    let py = f32(y + 21usize) + f32(hh) * 0.5
    if down {
        if testing.send(h, input.Event { PointerDown: testing.pointer_at(px, py) }) != ok { ret 99999999usize }
    } else if testing.hover(h, px, py) != ok { ret 99999999usize }
    mem.reset(frame, 0usize)
    let (root, build_error) = dg.build(frame, grid, theme, 1280.0)
    if build_error != ok || settle(h, root, now.nanos) != ok { ret 99999999usize }
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret 99999999usize }
    let (data, read_error) = fs.read_file(a, path, 4194304usize)
    if read_error != ok { ret 99999999usize }
    var source = io.SliceReader { data: data, off: 0usize }
    let (decoded, decode_error) = png.decode(a, io.slice_reader(&source), png.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64, verify_crc: true })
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
    if down {
        var up = testing.pointer_at(2.0, 2.0)
        if testing.send(h, input.Event { PointerMove: up }) != ok { ret 99999999usize }
        up.buttons = 0u32
        if testing.send(h, input.Event { PointerUp: up }) != ok { ret 99999999usize }
    } else if testing.hover(h, 2.0, 2.0) != ok { ret 99999999usize }
    ret off
}

// A popup whose place v3's capture does not hold (a submenu, a hint): its least count over the origins in the window given.
fn near_off(h: *testing.Harness, a: *mem.Arena, path: str, x0: usize, x1: usize, y0: usize, y1: usize) -> usize {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret 99999999usize }
    let (data, read_error) = fs.read_file(a, path, 4194304usize)
    if read_error != ok { ret 99999999usize }
    var source = io.SliceReader { data: data, off: 0usize }
    let (decoded, decode_error) = png.decode(a, io.slice_reader(&source), png.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64, verify_crc: true })
    if decode_error != ok { ret 99999999usize }
    var best = 99999999usize
    var best_x = 0usize
    var best_y = 0usize
    var oy = y0
    while oy < y1 && oy + usize(decoded.height) <= usize(shot.height) {
        var ox = x0
        while ox < x1 {
            var off = 0usize
            var y = 0usize
            while y < usize(decoded.height) && off < best {
                var x = 0usize
                while x < usize(decoded.width) {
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
            if off < best {
                best = off
                best_x = ox
                best_y = oy
            }
            ox += 1usize
        }
        oy += 1usize
    }
    say("sub x ", best_x)
    say("sub y ", best_y)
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
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 8192usize, max_states: 512usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 131072usize })
    check(runtime_error == ok, 26)
    var runtime = made_runtime
    let theme = control.Theme { tokens: &tokens, fonts: theme_fonts, language: "", runtime: &runtime }
    check(symbol_is_svg(a, &theme), 100)
    let (made_harness, harness_error) = testing.harness(a, &runtime, 1300u32, 900u32, 1.0)
    check(harness_error == ok, 27)
    var harness = made_harness
    if os.NATIVE_SEPARATOR == 92u8 { scene.set_text_aa(.ClearType) }
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 33554432usize)
    check(frame_error == ok, 28)
    var frame = mem.arena_from(frame_bytes)
    var now = 1000000000i64


    var mw: mainwindow.MainWindow = zero
    // the card: the user's own downloaded picture (v3 shows it from its Card Art folder); without it the window builds without one
    let card_path = "C:/Users/gaddl/AppData/Roaming/MTG Studio/Card Art/MTG Studio/Vintage Masters/Ancestral Recall.full.jpg"
    let (card_data, card_error) = fs.read_file(a, card_path, 4194304usize)
    if card_error == ok {
        var card_source = io.SliceReader { data: card_data, off: 0usize }
        let (card, card_decode_error) = jpeg.decode(a, io.slice_reader(&card_source), jpeg.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64 })
        check(card_decode_error == ok, 91)
        let (card_view, card_view_error) = image.make_const(card.pixels, card.width, card.height, card.stride, .Rgba8, .Straight)
        check(card_view_error == ok, 92)
        let (texture, texture_error) = scene.upload_image(&renderer, card_view)
        check(texture_error == ok, 93)
        mw.card = texture
        mw.have_card = true
    }
    // v3's GRID_BACK picture stands behind an empty grid (its own bin/data/bmp/other/grid_back.bmp)
    let (back_data, back_error) = fs.read_file(a, "D:/repos/mtg.studio.src/version-3/bin/data/bmp/other/grid_back.bmp", 1048576usize)
    if back_error == ok {
        var back_source = io.SliceReader { data: back_data, off: 0usize }
        let (back, back_decode_error) = bmp.decode(a, io.slice_reader(&back_source), bmp.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64 })
        check(back_decode_error == ok, 142)
        let (back_view, back_view_error) = image.make_const(back.pixels, back.width, back.height, back.stride, .Rgba8, .Straight)
        check(back_view_error == ok, 143)
        let (back_texture, back_texture_error) = scene.upload_image(&renderer, back_view)
        check(back_texture_error == ok, 144)
        dg.set_backdrop_tiled(back_texture, f32(back.width), f32(back.height))
    }
    mw.title = "MTG Studio - Card Pool [Assertions] [No Optimization]"
    screens.main = &mw
    // the Rules page: Verdana where it exists (the capture's), Cantarell elsewhere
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
    check(regular_error == ok, 94)
    check(fontset.add(&page_fonts, family, 400u32, false, regular, 0u32) == ok, 95)
    if os.NATIVE_SEPARATOR == 92u8 {
        let (bold, bold_error) = fs.read_file(a, "C:/Windows/Fonts/verdanab.ttf", 16777216usize)
        check(bold_error == ok, 96)
        check(fontset.add(&page_fonts, family, 700u32, false, bold, 0u32) == ok, 97)
    }
    fontset.set_generic(&page_fonts, "sans-serif", family)
    check(scene.register_font(&renderer, page_fonts.faces.items[0usize].font) == ok, 100)
    if os.NATIVE_SEPARATOR == 92u8 { check(scene.register_font(&renderer, page_fonts.faces.items[1usize].font) == ok, 101) }
    let (page_bytes, page_bytes_error) = mem.alloc[u8](a, 67108864usize)
    check(page_bytes_error == ok, 89)
    var page_arena = mem.arena_from(page_bytes)
    check(mainwindow.open_rules(&page_arena, &mw, &page_fonts) == ok, 99)
    // the two grids of the window: the capture's pool and collection samples
    let (mains, mains_error) = mem.alloc[maingrids.Main](a, 4usize)
    check(mains_error == ok, 102)
    var mseed: maingrids.Main = zero
    mseed.a = a
    mseed.light = true
    mains[0usize] = mseed
    check(maingrids.setup_main(&mains[0usize], os.NATIVE_SEPARATOR == 92u8) == ok, 103)
    mw.grids = &mains[0usize]
    mw.open = 99usize
    mtg.show_main_window(&grid)
    mem.reset(&frame, 0usize)
    let (root, build_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(build_error == ok, 97)
    check(settle(&harness, root, now) == ok, 98)
    // the counts are against a Windows ClearType capture
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/main-window@1x.png", 8usize, 31usize, 32usize, 52usize, "main off ", MAIN_CEILING), 99) }
    // Tools | Locate My Collection opens no window: its capture is the main window itself
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/tools-locate-my-collection-main@1x.png", 8usize, 31usize, 32usize, 52usize, "locate off ", 66000usize), 150) }
    // View | Card Rules, View | Legality and the two Help links leave the main window as their capture
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/view-card-rules-main@1x.png", 8usize, 31usize, 32usize, 52usize, "rules off ", 64100usize), 152) }
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/view-legality-main@1x.png", 8usize, 31usize, 32usize, 52usize, "legal off ", 63800usize), 153) }
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/help-version-history-main@1x.png", 8usize, 31usize, 32usize, 52usize, "history off ", 64100usize), 154) }
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/help-report-missing-card-main@1x.png", 8usize, 31usize, 32usize, 52usize, "report off ", 64100usize), 155) }
    // each control of the main window under the pointer, its own box against v3's capture (the captures show the pool ungrouped,
    // with another card, so the rest of the window is not comparable)
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card {
        let state_files = [30]str{ "docs/ui/looks/ref/windows/states/hover-toolbar-button-standard-1@1x.png", "docs/ui/looks/ref/windows/states/hover-toolbar-button-standard-2@1x.png", "docs/ui/looks/ref/windows/states/hover-toolbar-button-standard-3@1x.png", "docs/ui/looks/ref/windows/states/hover-toolbar-button-standard-8@1x.png", "docs/ui/looks/ref/windows/states/hover-toolbar-button-cards-1@1x.png", "docs/ui/looks/ref/windows/states/hover-toolbar-button-cards-plus@1x.png", "docs/ui/looks/ref/windows/states/hover-toolbar-button-cards-minus@1x.png", "docs/ui/looks/ref/windows/states/hover-toolbar-button-search-4@1x.png", "docs/ui/looks/ref/windows/states/hover-toolbar-button-search-5@1x.png", "docs/ui/looks/ref/windows/states/hover-toolbar-button-search-pencil@1x.png", "docs/ui/looks/ref/windows/states/hover-toolbar-combo-card-edit@1x.png", "docs/ui/looks/ref/windows/states/hover-hint-toolbar-cards-expand-context@1x.png", "docs/ui/looks/ref/windows/states/hover-hint-toolbar-cards-f-context@1x.png", "docs/ui/looks/ref/windows/states/hover-hint-toolbar-help-home-context@1x.png", "docs/ui/looks/ref/windows/states/hover-hint-toolbar-search-binoculars-context@1x.png", "docs/ui/looks/ref/windows/states/hover-hint-toolbar-search-filter-context@1x.png", "docs/ui/looks/ref/windows/states/hover-grid-navigator-first@1x.png", "docs/ui/looks/ref/windows/states/hover-grid-navigator-prior@1x.png", "docs/ui/looks/ref/windows/states/hover-grid-navigator-bottom-first@1x.png", "docs/ui/looks/ref/windows/states/hover-scroll-bar-horizontal-thumb@1x.png", "docs/ui/looks/ref/windows/states/hover-scroll-bar-vertical-arrow-up@1x.png", "docs/ui/looks/ref/windows/states/hover-scroll-bar-vertical-arrow-down@1x.png", "docs/ui/looks/ref/windows/states/hover-scroll-bar-vertical-thumb@1x.png", "docs/ui/looks/ref/windows/states/hover-scroll-bar-vertical-track@1x.png", "docs/ui/looks/ref/windows/states/hover-splitter-vertical@1x.png", "docs/ui/looks/ref/windows/states/hover-splitter-horizontal@1x.png", "docs/ui/looks/ref/windows/states/hover-status-bar-panel-1@1x.png", "docs/ui/looks/ref/windows/states/hover-status-bar-panel-2@1x.png", "docs/ui/looks/ref/windows/states/hover-status-bar-panel-3@1x.png", "docs/ui/looks/ref/windows/states/hover-status-bar-panel-4@1x.png" }
        let state_x = [30]usize{ 18usize, 45usize, 70usize, 198usize, 234usize, 332usize, 356usize, 535usize, 558usize, 581usize, 19usize, 384usize, 407usize, 617usize, 512usize, 466usize, 217usize, 239usize, 217usize, 458usize, 778usize, 778usize, 780usize, 780usize, 209usize, 425usize, 10usize, 293usize, 446usize, 620usize }
        let state_y = [30]usize{ 85usize, 85usize, 85usize, 85usize, 85usize, 85usize, 85usize, 85usize, 85usize, 85usize, 60usize, 85usize, 85usize, 85usize, 85usize, 85usize, 299usize, 299usize, 549usize, 303usize, 115usize, 285usize, 127usize, 200usize, 280usize, 321usize, 576usize, 576usize, 576usize, 576usize }
        let state_w = [30]usize{ 23usize, 23usize, 23usize, 23usize, 23usize, 23usize, 23usize, 23usize, 23usize, 23usize, 150usize, 24usize, 24usize, 24usize, 24usize, 24usize, 22usize, 22usize, 22usize, 162usize, 11usize, 11usize, 7usize, 7usize, 7usize, 160usize, 278usize, 148usize, 160usize, 150usize }
        let state_h = [30]usize{ 23usize, 23usize, 23usize, 23usize, 23usize, 23usize, 23usize, 23usize, 23usize, 23usize, 20usize, 23usize, 23usize, 23usize, 23usize, 23usize, 21usize, 21usize, 21usize, 14usize, 9usize, 9usize, 16usize, 40usize, 40usize, 7usize, 14usize, 14usize, 14usize, 14usize }
        let state_ceiling = [30]usize{ 60usize, 80usize, 50usize, 40usize, 60usize, 70usize, 70usize, 120usize, 120usize, 130usize, 40usize, 320usize, 290usize, 290usize, 320usize, 260usize, 290usize, 270usize, 290usize, 1290usize, 90usize, 90usize, 130usize, 50usize, 120usize, 740usize, 1550usize, 20usize, 190usize, 20usize }
        let state_from = a.off
        var state_k = 0usize
        while state_k < 30usize {
            let under = bar_off(&harness, a, &frame, &grid, &theme, state_files[state_k], state_x[state_k], state_y[state_k], state_w[state_k], state_h[state_k], false, time.Instant { nanos: now })
            say(state_files[state_k], under)
            check(under <= state_ceiling[state_k], 172)
            a.off = state_from
            state_k += 1usize
        }
    }
    // the pool navigator's arrows and funnel are the application's pictures on the library's button face: a marker handed in for Next (slot 3) and for the funnel
    // (slot 12) is what the buttons show
    if os.NATIVE_SEPARATOR == 92u8 {
        var marker = 0usize
        while marker < 256usize {
            mains[0usize].pool_grid.nav_pic_px[3usize * 324usize + marker] = 0xFFFF00FFu32
            mains[0usize].pool_grid.nav_pic_px[12usize * 324usize + marker] = 0xFFFF00FFu32
            marker += 1usize
        }
        // no reset: a rebuilt tile at the same address has the same state bytes and would not repaint
        let (marked_root, marked_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(marked_error == ok && settle(&harness, marked_root, now) == ok, 108)
        check(marker_in(&harness, a, 459usize, 323usize, 475usize, 339usize) > 40usize, 109)
        check(marker_in(&harness, a, 515usize, 316usize, 550usize, 348usize) > 40usize, 110)
        mains[0usize].pool_grid.nav_pic_px = maingrids.navigator_pictures()
    }
    // each menu opened under its title against its own capture (Windows only): the popup's top-left in the window and the ceiling per menu
    let menu_files = [10]str{ "File", "Cards", "Search", "View", "CardArt", "Online", "Reports", "Tools", "Admin", "Help" }
    let menu_names = [10]str{ "menu0 ", "menu1 ", "menu2 ", "menu3 ", "menu4 ", "menu5 ", "menu6 ", "menu7 ", "menu8 ", "menu9 " }
    let menu_x = [10]usize{ 43usize, 72usize, 113usize, 162usize, 201usize, 258usize, 304usize, 358usize, 399usize, 445usize }
    let menu_y = [10]usize{ 78usize, 78usize, 78usize, 78usize, 79usize, 79usize, 78usize, 78usize, 79usize, 78usize }
    let menu_ceiling = [10]usize{ 7280usize, 4330usize, 6150usize, 6560usize, 1010usize, 350usize, 2520usize, 2560usize, 80usize, 1590usize }
    var menu_k = 0usize
    while menu_k < 10usize && os.NATIVE_SEPARATOR == 92u8 {
        // an open menu is modal: close the last one before the next opens
        mw.open = 99usize
        mem.reset(&frame, 0usize)
        let (shut_root, shut_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(shut_error == ok, 107)
        check(settle(&harness, shut_root, now) == ok, 108)
        mw.open = menu_k
        mem.reset(&frame, 0usize)
        let (open_root, open_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(open_error == ok, 104)
        check(settle(&harness, open_root, now) == ok, 105)
        let pieces = [3]str{ "docs/ui/looks/ref/windows/dialogs/menu-", menu_files[menu_k], "@1x.png" }
        let (path, path_error) = str.join(a, pieces[0usize..3usize], "")
        check(path_error == ok, 106)
        check(measure(&harness, a, path, 0usize, 0usize, menu_x[menu_k], menu_y[menu_k], menu_names[menu_k], menu_ceiling[menu_k]), 110 + i32(menu_k))
        menu_k += 1usize
    }
    // every menu row hovered (and v3's keyboard-selected row, which it draws the same), against its popup capture
    let row_files = [60]str{ "docs/ui/looks/ref/windows/states/hover-menu-cardart-row1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-cardart-row2@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-cardart-row3@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-cards-row2@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-cards-row3@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-cards-row4@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-cards-row5@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-cards-row6@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-cards-row7@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-file-row10@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-file-row3@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-file-row4@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-file-row5@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-file-row6@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-file-row7@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-file-row8@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-file-row9@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-help-row1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-help-row2@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-help-row3@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-help-row4@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-online-row1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-online-row2@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-reports-row1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-reports-row2@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-reports-row3@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-reports-row4@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-search-row1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-search-row2@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-search-row4@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-search-row5@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-search-row6@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-search-row7@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-search-row8@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-tools-row1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-tools-row2@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-tools-row3@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-view-row1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-view-row2@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-view-row3@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-view-row4@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-view-row5@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-view-row6@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-cardart-1@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-cardart-3@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-cards-1@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-cards-4@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-file-1@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-file-24@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-help-1@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-help-4@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-online-1@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-reports-1@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-reports-4@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-search-1@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-search-5@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-tools-1@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-tools-3@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-view-1@1x.png", "docs/ui/looks/ref/windows/states/menu-item-selected-view-5@1x.png" }
    let row_menu = [60]usize{ 4usize, 4usize, 4usize, 1usize, 1usize, 1usize, 1usize, 1usize, 1usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 9usize, 9usize, 9usize, 9usize, 5usize, 5usize, 6usize, 6usize, 6usize, 6usize, 2usize, 2usize, 2usize, 2usize, 2usize, 2usize, 2usize, 7usize, 7usize, 7usize, 3usize, 3usize, 3usize, 3usize, 3usize, 3usize, 4usize, 4usize, 1usize, 1usize, 0usize, 0usize, 9usize, 9usize, 5usize, 6usize, 6usize, 2usize, 2usize, 7usize, 7usize, 3usize, 3usize }
    let row_dx = [60]usize{ 94usize, 94usize, 94usize, 108usize, 108usize, 108usize, 108usize, 108usize, 108usize, 125usize, 125usize, 125usize, 125usize, 125usize, 125usize, 125usize, 125usize, 95usize, 95usize, 95usize, 95usize, 81usize, 81usize, 114usize, 114usize, 114usize, 114usize, 113usize, 113usize, 113usize, 113usize, 113usize, 113usize, 113usize, 127usize, 127usize, 127usize, 107usize, 107usize, 107usize, 107usize, 107usize, 107usize, 94usize, 94usize, 108usize, 108usize, 125usize, 125usize, 95usize, 95usize, 81usize, 114usize, 114usize, 113usize, 113usize, 127usize, 127usize, 107usize, 107usize }
    let row_dy = [60]usize{ 35usize, 95usize, 159usize, 103usize, 123usize, 343usize, 373usize, 393usize, 433usize, 567usize, 317usize, 337usize, 377usize, 427usize, 477usize, 497usize, 537usize, 33usize, 93usize, 143usize, 203usize, 33usize, 53usize, 103usize, 123usize, 143usize, 163usize, 13usize, 53usize, 157usize, 221usize, 325usize, 385usize, 455usize, 33usize, 103usize, 153usize, 75usize, 139usize, 199usize, 303usize, 483usize, 553usize, 35usize, 75usize, 13usize, 73usize, 13usize, 537usize, 13usize, 73usize, 13usize, 13usize, 73usize, 13usize, 117usize, 13usize, 53usize, 35usize, 139usize }
    let row_ceiling = [60]usize{ 980usize, 980usize, 970usize, 4760usize, 4760usize, 4760usize, 4720usize, 4720usize, 4760usize, 7280usize, 10340usize, 7240usize, 7290usize, 7290usize, 7280usize, 7280usize, 7280usize, 1960usize, 1970usize, 1960usize, 1970usize, 330usize, 330usize, 2980usize, 2980usize, 2980usize, 2980usize, 6600usize, 6600usize, 6560usize, 6360usize, 6360usize, 6600usize, 6590usize, 3040usize, 3040usize, 3070usize, 6210usize, 5980usize, 6180usize, 6210usize, 6180usize, 6160usize, 980usize, 980usize, 7680usize, 7320usize, 10820usize, 7280usize, 1970usize, 1970usize, 340usize, 5370usize, 6050usize, 6600usize, 6320usize, 3040usize, 3040usize, 5990usize, 5980usize }
    var row_k = 0usize
    // each popup capture decodes into the same memory
    let held_off = a.off
    while row_k < 60usize && os.NATIVE_SEPARATOR == 92u8 {
        mw.open = 99usize
        mem.reset(&frame, 0usize)
        let (closed, closed_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(closed_error == ok && settle(&harness, closed, now) == ok, 160)
        let at_menu = row_menu[row_k]
        mw.open = at_menu
        mem.reset(&frame, 0usize)
        let (shown, shown_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(shown_error == ok && settle(&harness, shown, now) == ok, 161)
        check(testing.hover(&harness, f32(menu_x[at_menu] + row_dx[row_k]), f32(menu_y[at_menu] + row_dy[row_k])) == ok, 162)
        mem.reset(&frame, 0usize)
        let (lit, lit_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(lit_error == ok && settle(&harness, lit, now) == ok, 163)
        check(measure(&harness, a, row_files[row_k], 0usize, 0usize, menu_x[at_menu], menu_y[at_menu], row_files[row_k], row_ceiling[row_k]), 164)
        check(testing.hover(&harness, 2.0, 2.0) == ok, 165)
        a.off = held_off
        row_k += 1usize
    }
    // the menu bar's titles under the pointer, and each with its menu open (v3 has no capture of Admin open)
    if os.NATIVE_SEPARATOR == 92u8 {
        let title_files = [10]str{ "file", "cards", "search", "view", "cardart", "online", "reports", "tools", "admin", "help" }
        let title_x = [10]usize{ 19usize, 48usize, 89usize, 138usize, 177usize, 234usize, 280usize, 334usize, 375usize, 421usize }
        let title_w = [10]usize{ 29usize, 41usize, 49usize, 39usize, 58usize, 47usize, 55usize, 42usize, 47usize, 37usize }
        let title_ceiling = [20]usize{ 200usize, 320usize, 420usize, 340usize, 550usize, 480usize, 570usize, 410usize, 470usize, 390usize, 200usize, 320usize, 420usize, 340usize, 510usize, 470usize, 570usize, 410usize, 20usize, 390usize }
        let title_from = a.off
        var title_k = 0usize
        while title_k < 20usize {
            let which = title_k % 10usize
            let opened = title_k >= 10usize
            if !(opened && which == 8usize) {
                mw.open = 99usize
                mem.reset(&frame, 0usize)
                let (quiet, quiet_error) = dg.build(&frame, &grid, &theme, 1280.0)
                check(quiet_error == ok && settle(&harness, quiet, now) == ok, 260)
                if opened {
                    mw.open = which
                    mem.reset(&frame, 0usize)
                    let (wide, wide_error) = dg.build(&frame, &grid, &theme, 1280.0)
                    check(wide_error == ok && settle(&harness, wide, now) == ok, 261)
                }
                var kind = "docs/ui/looks/ref/windows/states/hover-menubar-title-"
                if opened { kind = "docs/ui/looks/ref/windows/states/menu-bar-open-title-" }
                let parts = [3]str{ kind, title_files[which], "@1x.png" }
                let (path, path_error) = str.join(a, parts[0usize..3usize], "")
                check(path_error == ok, 262)
                let off = bar_off(&harness, a, &frame, &grid, &theme, path, title_x[which], 33usize, title_w[which], 20usize, false, time.Instant { nanos: now })
                say(path, off)
                check(off <= title_ceiling[title_k], 263)
                a.off = title_from
            }
            title_k += 1usize
        }
        mw.open = 99usize
    }
    // the enabled toolbar buttons hovered and held down, against v3's captures
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card {
        mw.open = 99usize
        mem.reset(&frame, 0usize)
        let (bars, bars_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(bars_error == ok && settle(&harness, bars, now) == ok, 170)
        let bar_off_from = a.off
        let bar0 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-toolbar-button-cards-expand@1x.png", 384usize, 85usize, 24usize, 23usize, false, time.Instant { nanos: now })
        say("cards-expand off ", bar0)
        check(bar0 <= 320usize, 171)
        a.off = bar_off_from
        let bar1 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-toolbar-button-cards-f@1x.png", 407usize, 85usize, 24usize, 23usize, false, time.Instant { nanos: now })
        say("cards-f off ", bar1)
        check(bar1 <= 290usize, 172)
        a.off = bar_off_from
        let bar2 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-toolbar-button-help-discord@1x.png", 640usize, 85usize, 24usize, 23usize, false, time.Instant { nanos: now })
        say("help-discord off ", bar2)
        check(bar2 <= 300usize, 173)
        a.off = bar_off_from
        let bar3 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-toolbar-button-help-home@1x.png", 617usize, 85usize, 24usize, 23usize, false, time.Instant { nanos: now })
        say("help-home off ", bar3)
        check(bar3 <= 290usize, 174)
        a.off = bar_off_from
        let bar4 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-toolbar-button-search-binoculars@1x.png", 512usize, 85usize, 24usize, 23usize, false, time.Instant { nanos: now })
        say("search-binoculars off ", bar4)
        check(bar4 <= 320usize, 175)
        a.off = bar_off_from
        let bar5 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-toolbar-button-search-binoculars-pressed@1x.png", 512usize, 85usize, 23usize, 22usize, true, time.Instant { nanos: now })
        say("search-binoculars-pressed off ", bar5)
        check(bar5 <= 290usize, 176)
        a.off = bar_off_from
        let bar6 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-toolbar-button-search-filter-plus@1x.png", 489usize, 85usize, 24usize, 23usize, false, time.Instant { nanos: now })
        say("search-filter-plus off ", bar6)
        check(bar6 <= 310usize, 177)
        a.off = bar_off_from
        let bar7 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-toolbar-button-search-filter@1x.png", 466usize, 85usize, 24usize, 23usize, false, time.Instant { nanos: now })
        say("search-filter off ", bar7)
        check(bar7 <= 260usize, 178)
        a.off = bar_off_from
        let bar8 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-toolbar-button-search-filter-pressed@1x.png", 466usize, 85usize, 23usize, 22usize, true, time.Instant { nanos: now })
        say("search-filter-pressed off ", bar8)
        check(bar8 <= 240usize, 179)
        a.off = bar_off_from
        let combo0 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-toolbar-combo-card-drop@1x.png", 19usize, 60usize, 150usize, 20usize, false, time.Instant { nanos: now })
        say("combo-card-drop off ", combo0)
        check(combo0 <= 40usize, 190)
        a.off = bar_off_from
        let combo1 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-toolbar-combo-mode@1x.png", 660usize, 60usize, 130usize, 20usize, false, time.Instant { nanos: now })
        say("combo-mode off ", combo1)
        check(combo1 <= 1000usize, 191)
        a.off = bar_off_from
    }
    // the toolbar hints under a resting pointer, against v3's hint windows
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card {
        mw.open = 99usize
        mem.reset(&frame, 0usize)
        let (calm, calm_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(calm_error == ok && settle(&harness, calm, now) == ok, 209)
        let hint_from = a.off
        check(testing.hover(&harness, 420.0, 117.0) == ok, 210)
        now += 900000000i64
        var wait0 = 0usize
        while wait0 < 3usize {
            mem.reset(&frame, 0usize)
            let (tip_root, tip_error) = dg.build(&frame, &grid, &theme, 1280.0)
            check(tip_error == ok && settle(&harness, tip_root, now) == ok, 215)
            now += 1500000000i64
            wait0 += 1usize
        }
        let tip0 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-hint-toolbar-cards-expand@1x.png", 200usize, 464usize, 100usize, 150usize)
        say("hint-cards-expand off ", tip0)
        check(tip0 <= 60usize, 220)
        a.off = hint_from
        check(testing.hover(&harness, 2.0, 2.0) == ok, 225)
        check(testing.hover(&harness, 443.0, 117.0) == ok, 211)
        now += 900000000i64
        var wait1 = 0usize
        while wait1 < 3usize {
            mem.reset(&frame, 0usize)
            let (tip_root, tip_error) = dg.build(&frame, &grid, &theme, 1280.0)
            check(tip_error == ok && settle(&harness, tip_root, now) == ok, 216)
            now += 1500000000i64
            wait1 += 1usize
        }
        let tip1 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-hint-toolbar-cards-f@1x.png", 200usize, 487usize, 100usize, 150usize)
        say("hint-cards-f off ", tip1)
        check(tip1 <= 70usize, 221)
        a.off = hint_from
        check(testing.hover(&harness, 2.0, 2.0) == ok, 226)
        check(testing.hover(&harness, 502.0, 117.0) == ok, 212)
        now += 900000000i64
        var wait2 = 0usize
        while wait2 < 3usize {
            mem.reset(&frame, 0usize)
            let (tip_root, tip_error) = dg.build(&frame, &grid, &theme, 1280.0)
            check(tip_error == ok && settle(&harness, tip_root, now) == ok, 217)
            now += 1500000000i64
            wait2 += 1usize
        }
        let tip2 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-hint-toolbar-search-filter@1x.png", 200usize, 546usize, 100usize, 150usize)
        say("hint-search-filter off ", tip2)
        check(tip2 <= 40usize, 222)
        a.off = hint_from
        check(testing.hover(&harness, 2.0, 2.0) == ok, 227)
        check(testing.hover(&harness, 548.0, 117.0) == ok, 213)
        now += 900000000i64
        var wait3 = 0usize
        while wait3 < 3usize {
            mem.reset(&frame, 0usize)
            let (tip_root, tip_error) = dg.build(&frame, &grid, &theme, 1280.0)
            check(tip_error == ok && settle(&harness, tip_root, now) == ok, 218)
            now += 1500000000i64
            wait3 += 1usize
        }
        let tip3 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-hint-toolbar-search-binoculars@1x.png", 200usize, 592usize, 100usize, 150usize)
        say("hint-search-binoculars off ", tip3)
        check(tip3 <= 40usize, 223)
        a.off = hint_from
        check(testing.hover(&harness, 2.0, 2.0) == ok, 228)
        check(testing.hover(&harness, 653.0, 117.0) == ok, 214)
        now += 900000000i64
        var wait4 = 0usize
        while wait4 < 3usize {
            mem.reset(&frame, 0usize)
            let (tip_root, tip_error) = dg.build(&frame, &grid, &theme, 1280.0)
            check(tip_error == ok && settle(&harness, tip_root, now) == ok, 219)
            now += 1500000000i64
            wait4 += 1usize
        }
        let tip4 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-hint-toolbar-help-home@1x.png", 200usize, 697usize, 100usize, 150usize)
        say("hint-help-home off ", tip4)
        check(tip4 <= 70usize, 224)
        a.off = hint_from
        check(testing.hover(&harness, 2.0, 2.0) == ok, 229)
    }
    // View > Toolbars open: the menu with its row lit, and the submenu popup, against v3's two captures and their hover pair
    // the menus as v3 showed them when the pointer had moved on or between titles (each capture equals its popup at rest)
    if os.NATIVE_SEPARATOR == 92u8 {
        let pop_files = [19]str{ "docs/ui/looks/ref/windows/states/hover-menu-file-rest@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-cards-rest@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-search-rest@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-view-rest@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-cardart-rest@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-online-rest@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-reports-rest@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-tools-rest@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-help-rest@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-cards-row1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-file-row1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-file-row2@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-search-row3@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-switch-file-to-search-popup1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-switch-file-to-view-popup1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-switch-help-to-file-popup1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-switch-search-to-reports-popup1@1x.png", "docs/ui/looks/ref/windows/states/hover-menu-switch-view-to-tools-popup1@1x.png", "docs/ui/looks/ref/windows/states/menu-reports-deck-mode@1x.png" }
        let pop_menu = [19]usize{ 0usize, 1usize, 2usize, 3usize, 4usize, 5usize, 6usize, 7usize, 9usize, 1usize, 0usize, 0usize, 2usize, 2usize, 3usize, 0usize, 6usize, 7usize, 6usize }
        let pop_deck = [19]usize{ 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize, 1usize }
        let pop_ceiling = [19]usize{ 6760usize, 4300usize, 6120usize, 5770usize, 1000usize, 360usize, 2500usize, 2540usize, 1560usize, 4300usize, 6760usize, 6760usize, 6120usize, 6120usize, 5770usize, 6960usize, 2500usize, 2540usize, 3030usize }
        let pop_from = a.off
        var pop_k = 0usize
        while pop_k < 19usize {
            mw.open = 99usize
            mem.reset(&frame, 0usize)
            let (shut, shut_error) = dg.build(&frame, &grid, &theme, 1280.0)
            check(shut_error == ok && settle(&harness, shut, now) == ok, 182)
            mw.deck = pop_deck[pop_k] == 1usize
            mw.open = pop_menu[pop_k]
            mem.reset(&frame, 0usize)
            let (popped, popped_error) = dg.build(&frame, &grid, &theme, 1280.0)
            check(popped_error == ok && settle(&harness, popped, now) == ok, 180)
            check(measure(&harness, a, pop_files[pop_k], 0usize, 0usize, menu_x[pop_menu[pop_k]], menu_y[pop_menu[pop_k]], pop_files[pop_k], pop_ceiling[pop_k]), 181)
            a.off = pop_from
            pop_k += 1usize
        }
        mw.deck = false
        mw.open = 99usize
    }
    // live: a title click opens its menu, and resting on a row with a submenu opens that submenu
    if os.NATIVE_SEPARATOR == 92u8 {
        let live_from = a.off
        mw.open = 99usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (l0, l0_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(l0_error == ok && settle(&harness, l0, now) == ok, 240)
        check(testing.tap(&harness, 80.0, 67.0) == ok && mw.open == 1usize, 241)
        mem.reset(&frame, 0usize)
        let (l1, l1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(l1_error == ok && settle(&harness, l1, now) == ok, 242)
        let (row_at, row_found) = widget.bounds_of(&runtime, testing.by_text(&harness, "Print").element)
        check(row_found && testing.hover(&harness, row_at.x + 40.0, row_at.y + row_at.height * 0.5) == ok, 243)
        check(settle(&harness, l1, now + 3000000000i64) == ok && mw.submenu == 2u8, 244)
        mem.reset(&frame, 0usize)
        let (l2, l2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(l2_error == ok && settle(&harness, l2, now + 6000000000i64) == ok, 245)
        check(testing.by_text(&harness, "Page Setup...").count == 1usize, 246)
        let (next_at, next_found) = widget.bounds_of(&runtime, testing.by_text(&harness, "Export").element)
        check(next_found && testing.hover(&harness, next_at.x + 40.0, next_at.y + next_at.height * 0.5) == ok, 248)
        check(settle(&harness, l2, now + 9000000000i64) == ok && mw.submenu == 3u8, 249)
        check(testing.hover(&harness, 2.0, 2.0) == ok, 247)
        mw.open = 99usize
        mw.submenu = 0u8
        a.off = live_from
    }
    // a menu item runs: a dialog opens over the window, a click beside it keeps it, Escape closes it; a grid item acts on the pool
    if os.NATIVE_SEPARATOR == 92u8 {
        let item_from = a.off
        var no_keys: input.Modifiers = zero
        mw.open = 3usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (m0, m0_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(m0_error == ok && settle(&harness, m0, now) == ok, 260)
        let (item_at, item_found) = widget.bounds_of(&runtime, testing.by_text(&harness, "Messages").element)
        check(item_found && testing.tap(&harness, item_at.x + 4.0, item_at.y + 4.0) == ok, 261)
        check(grid.app_open == 1u8 && mw.open == 99usize, 262)
        mem.reset(&frame, 0usize)
        let (m1, m1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(m1_error == ok && settle(&harness, m1, now) == ok, 263)
        check(testing.tap(&harness, 760.0, 560.0) == ok && grid.app_open == 1u8, 264)
        check(testing.press_key(&harness, 27u32, no_keys) == ok && grid.app_open == 11u8, 265)
        mw.open = 3usize
        mw.submenu = 4u8
        mem.reset(&frame, 0usize)
        let (m2, m2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(m2_error == ok && settle(&harness, m2, now) == ok, 266)
        let was = mw.grids.pool_grid.lines
        let (none_at, none_found) = widget.bounds_of(&runtime, testing.by_text(&harness, "None").element)
        check(none_found && testing.tap(&harness, none_at.x + 4.0, none_at.y + 4.0) == ok, 267)
        check(mw.grids.pool_grid.lines == dg.GridLines.None && mw.open == 99usize, 268)
        dg.set_grid_lines(&mw.grids.pool_grid, was)
        // the sort dialog is the pool grid's own: the pick must put it on screen, not only set its flag
        mw.open = 3usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (m3, m3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(m3_error == ok && settle(&harness, m3, now) == ok, 269)
        let oks = testing.by_text(&harness, "OK").count
        let (sort_at, sort_found) = widget.bounds_of(&runtime, testing.by_text(&harness, "Sort...").element)
        check(sort_found && testing.tap(&harness, sort_at.x + 4.0, sort_at.y + 4.0) == ok && mw.grids.pool_grid.sort_dialog_open, 270)
        mem.reset(&frame, 0usize)
        let (m4, m4_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(m4_error == ok && settle(&harness, m4, now) == ok, 271)
        say("ok buttons before and after ", oks * 100usize + testing.by_text(&harness, "OK").count)
        check(testing.by_text(&harness, "OK").count > oks, 272)
        mw.grids.pool_grid.sort_dialog_open = false
        a.off = item_from
    }
    // the Print, Export and Show Grid Lines submenus: the parent menu with the row lit, and the submenu where it stands
    if os.NATIVE_SEPARATOR == 92u8 {
        let sm_from = a.off
        mw.open = 99usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (sa0, sa0_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sa0_error == ok && settle(&harness, sa0, now) == ok, 190)
        mw.open = 1usize
        mw.submenu = 2u8
        mem.reset(&frame, 0usize)
        let (sb0, sb0_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sb0_error == ok && settle(&harness, sb0, now) == ok, 191)
        mem.reset(&frame, 0usize)
        let (sc0, sc0_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sc0_error == ok && settle(&harness, sc0, now) == ok, 192)
        check(measure(&harness, a, "docs/ui/looks/ref/windows/states/menu-submenu-open-cards-print-1@1x.png", 0usize, 0usize, menu_x[1usize], menu_y[1usize], "menu-submenu-open-cards-print-1 ", 4910usize), 193)
        a.off = sm_from
        mw.open = 99usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (sa1, sa1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sa1_error == ok && settle(&harness, sa1, now) == ok, 190)
        mw.open = 1usize
        mw.submenu = 2u8
        mem.reset(&frame, 0usize)
        let (sb1, sb1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sb1_error == ok && settle(&harness, sb1, now) == ok, 191)
        mem.reset(&frame, 0usize)
        let (sc1, sc1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sc1_error == ok && settle(&harness, sc1, now) == ok, 192)
        check(measure(&harness, a, "docs/ui/looks/ref/windows/states/hover-menu-submenu-cards-print-popup2@1x.png", 0usize, 0usize, menu_x[1usize], menu_y[1usize], "hover-menu-submenu-cards-print-popup2 ", 4910usize), 193)
        a.off = sm_from
        mw.open = 99usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (sa2, sa2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sa2_error == ok && settle(&harness, sa2, now) == ok, 190)
        mw.open = 1usize
        mw.submenu = 3u8
        mem.reset(&frame, 0usize)
        let (sb2, sb2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sb2_error == ok && settle(&harness, sb2, now) == ok, 191)
        mem.reset(&frame, 0usize)
        let (sc2, sc2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sc2_error == ok && settle(&harness, sc2, now) == ok, 192)
        check(measure(&harness, a, "docs/ui/looks/ref/windows/states/menu-submenu-open-cards-export-1@1x.png", 0usize, 0usize, menu_x[1usize], menu_y[1usize], "menu-submenu-open-cards-export-1 ", 4960usize), 193)
        a.off = sm_from
        mw.open = 99usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (sa3, sa3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sa3_error == ok && settle(&harness, sa3, now) == ok, 190)
        mw.open = 3usize
        mw.submenu = 4u8
        mem.reset(&frame, 0usize)
        let (sb3, sb3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sb3_error == ok && settle(&harness, sb3, now) == ok, 191)
        mem.reset(&frame, 0usize)
        let (sc3, sc3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sc3_error == ok && settle(&harness, sc3, now) == ok, 192)
        check(measure(&harness, a, "docs/ui/looks/ref/windows/states/menu-submenu-open-view-show-grid-lines-1@1x.png", 0usize, 0usize, menu_x[3usize], menu_y[3usize], "menu-submenu-open-view-show-grid-lines-1 ", 6360usize), 193)
        a.off = sm_from
        mw.open = 99usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (sa4, sa4_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sa4_error == ok && settle(&harness, sa4, now) == ok, 190)
        mw.open = 3usize
        mw.submenu = 4u8
        mem.reset(&frame, 0usize)
        let (sb4, sb4_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sb4_error == ok && settle(&harness, sb4, now) == ok, 191)
        mem.reset(&frame, 0usize)
        let (sc4, sc4_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sc4_error == ok && settle(&harness, sc4, now) == ok, 192)
        check(measure(&harness, a, "docs/ui/looks/ref/windows/states/hover-menu-submenu-view-grid-lines-popup2@1x.png", 0usize, 0usize, menu_x[3usize], menu_y[3usize], "hover-menu-submenu-view-grid-lines-popup2 ", 6360usize), 193)
        a.off = sm_from
        mw.open = 99usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (sa5, sa5_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sa5_error == ok && settle(&harness, sa5, now) == ok, 190)
        mw.open = 1usize
        mw.submenu = 2u8
        mem.reset(&frame, 0usize)
        let (sb5, sb5_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sb5_error == ok && settle(&harness, sb5, now) == ok, 191)
        mem.reset(&frame, 0usize)
        let (sc5, sc5_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sc5_error == ok && settle(&harness, sc5, now) == ok, 192)
        let so5 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/menu-submenu-open-cards-print-0@1x.png", 200usize, 460usize, 100usize, 700usize)
        say("menu-submenu-open-cards-print-0 ", so5)
        check(so5 <= 2160usize, 194)
        a.off = sm_from
        mw.open = 99usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (sa6, sa6_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sa6_error == ok && settle(&harness, sa6, now) == ok, 190)
        mw.open = 1usize
        mw.submenu = 2u8
        mem.reset(&frame, 0usize)
        let (sb6, sb6_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sb6_error == ok && settle(&harness, sb6, now) == ok, 191)
        mem.reset(&frame, 0usize)
        let (sc6, sc6_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sc6_error == ok && settle(&harness, sc6, now) == ok, 192)
        let so6 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-menu-submenu-cards-print-popup1@1x.png", 200usize, 460usize, 100usize, 700usize)
        say("hover-menu-submenu-cards-print-popup1 ", so6)
        check(so6 <= 3700usize, 194)
        a.off = sm_from
        mw.open = 99usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (sa7, sa7_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sa7_error == ok && settle(&harness, sa7, now) == ok, 190)
        mw.open = 1usize
        mw.submenu = 3u8
        mem.reset(&frame, 0usize)
        let (sb7, sb7_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sb7_error == ok && settle(&harness, sb7, now) == ok, 191)
        mem.reset(&frame, 0usize)
        let (sc7, sc7_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sc7_error == ok && settle(&harness, sc7, now) == ok, 192)
        let so7 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/menu-submenu-open-cards-export-0@1x.png", 200usize, 460usize, 100usize, 700usize)
        say("menu-submenu-open-cards-export-0 ", so7)
        check(so7 <= 1700usize, 194)
        a.off = sm_from
        mw.open = 99usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (sa8, sa8_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sa8_error == ok && settle(&harness, sa8, now) == ok, 190)
        mw.open = 3usize
        mw.submenu = 4u8
        mem.reset(&frame, 0usize)
        let (sb8, sb8_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sb8_error == ok && settle(&harness, sb8, now) == ok, 191)
        mem.reset(&frame, 0usize)
        let (sc8, sc8_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sc8_error == ok && settle(&harness, sc8, now) == ok, 192)
        let so8 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/menu-submenu-open-view-show-grid-lines-0@1x.png", 200usize, 460usize, 100usize, 700usize)
        say("menu-submenu-open-view-show-grid-lines-0 ", so8)
        check(so8 <= 1120usize, 194)
        a.off = sm_from
        mw.open = 99usize
        mw.submenu = 0u8
        mem.reset(&frame, 0usize)
        let (sa9, sa9_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sa9_error == ok && settle(&harness, sa9, now) == ok, 190)
        mw.open = 3usize
        mw.submenu = 4u8
        mem.reset(&frame, 0usize)
        let (sb9, sb9_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sb9_error == ok && settle(&harness, sb9, now) == ok, 191)
        mem.reset(&frame, 0usize)
        let (sc9, sc9_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(sc9_error == ok && settle(&harness, sc9, now) == ok, 192)
        let so9 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-menu-submenu-view-grid-lines-popup1@1x.png", 200usize, 460usize, 100usize, 700usize)
        say("hover-menu-submenu-view-grid-lines-popup1 ", so9)
        check(so9 <= 2370usize, 194)
        a.off = sm_from
        mw.open = 99usize
        mw.submenu = 0u8
    }
    if os.NATIVE_SEPARATOR == 92u8 {
        mw.open = 99usize
        mem.reset(&frame, 0usize)
        let (none_root, none_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(none_error == ok && settle(&harness, none_root, now) == ok, 200)
        mw.open = 3usize
        mw.submenu = 1u8
        var pass = 0usize
        while pass < 2usize {
            mem.reset(&frame, 0usize)
            let (sub_root, sub_error) = dg.build(&frame, &grid, &theme, 1280.0)
            check(sub_error == ok && settle(&harness, sub_root, now) == ok, 201)
            pass += 1usize
        }
        let sub_from = a.off
        check(measure(&harness, a, "docs/ui/looks/ref/windows/states/menu-submenu-open-view-toolbars-1@1x.png", 0usize, 0usize, menu_x[3usize], menu_y[3usize], "sub0 ", 6290usize), 202)
        a.off = sub_from
        check(measure(&harness, a, "docs/ui/looks/ref/windows/states/hover-menu-submenu-view-toolbars-popup2@1x.png", 0usize, 0usize, menu_x[3usize], menu_y[3usize], "sub1 ", 6290usize), 203)
        a.off = sub_from
        let sub2 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/menu-submenu-open-view-toolbars-0@1x.png", 350usize, 400usize, 300usize, 700usize)
        say("sub2 off ", sub2)
        check(sub2 <= 1930usize, 204)
        a.off = sub_from
        let sub3 = near_off(&harness, a, "docs/ui/looks/ref/windows/states/hover-menu-submenu-view-toolbars-popup1@1x.png", 350usize, 400usize, 300usize, 700usize)
        say("sub3 off ", sub3)
        check(sub3 <= 3710usize, 205)
        a.off = sub_from
        mw.submenu = 0u8
        mw.open = 99usize
    }
    // deck mode (Mode: Deck from Pool): the open deck replaces the collection grid and the decks page control sits under it
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card {
        mw.open = 99usize
        mw.deck = true
        mw.title = "MTG Studio - Deck [Assertions] [No Optimization]"
        mem.reset(&frame, 0usize)
        let (deck_root, deck_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(deck_error == ok, 124)
        check(settle(&harness, deck_root, now) == ok, 125)
        check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/main-window-deck-mode@1x.png", 8usize, 31usize, 32usize, 52usize, "deck mode ", 67000usize), 126)
        // the window as v3 showed it after the dialogs were closed: the same Deck mode
        check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/main-window-end@1x.png", 8usize, 31usize, 32usize, 52usize, "end off ", 67000usize), 151)
        mw.deck = false
    }
    // the decks page control under the grids (a crop of the deck-open capture: its one tab, 496 wide)
    if os.NATIVE_SEPARATOR == 92u8 {
        mem.reset(&frame, 0usize)
        let (pages_theme, pages_theme_error) = mainwindow.windows_theme(&frame, &grid)
        check(pages_theme_error == ok, 120)
        let (pages, pages_error) = mainwindow.deck_pages(&frame, &grid, &pages_theme)
        check(pages_error == ok, 121)
        check(settle(&harness, pages, now) == ok, 122)
        check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/main-window-deck-tabs@1x.png", 0usize, 0usize, 0usize, 0usize, "deck tabs", 260usize), 123)
    }
    // the pool with nothing in it and a Name filter typed in the filter row: "<No cards in card pool>", the filter panel under the grid
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card {
        var empty_seed: maingrids.Main = zero
        empty_seed.a = a
        empty_seed.light = true
        empty_seed.pool_empty = true
        empty_seed.deck_empty = true
        empty_seed.extra_w = 79.0
        empty_seed.lift = 8.0
        mains[1usize] = empty_seed
        check(maingrids.setup_main(&mains[1usize], true) == ok, 130)
        let word = "zzzq"
        var at = 0usize
        while at < word.len {
            mains[1usize].pool_grid.filter_text[4usize * 40usize + at] = word[at]
            at += 1usize
        }
        mains[1usize].pool_grid.filter_lens[4usize] = word.len
        mains[1usize].pool_grid.filter_off = false
        dg.set_empty_text(&mains[1usize].pool_grid, "<No cards in card pool>")
        dg.show_group_box(&mains[1usize].pool_grid, false)
        dg.show_footer(&mains[1usize].pool_grid, false)
        // the capture's columns: ES and Legal hidden, Type 150 wide
        mains[1usize].pool_grid.hidden[2usize] = true
        mains[1usize].pool_grid.hidden[3usize] = true
        mains[1usize].pool_grid.widths[7usize] = 150.0
        dg.relayout(&mains[1usize].pool_grid)
        mw.grids = &mains[1usize]
        mw.open = 99usize
        mw.deck = true
        mw.title = "MTG Studio - Card Pool [Assertions] [No Optimization]"
        // the capture's card is Gargantos, the Endbringer (v3's own Card Art folder), with its details on the Rules page
        let kept_card = mw.card
        let kept_rules = mw.rules
        let gar_path = "D:/repos/mtg.studio.src/version-3/bin/Card Art/MTG Studio/Darkhold Destiny Commander/Gargantos, the Endbringer.full.jpg"
        let (gar_data, gar_error) = fs.read_file(a, gar_path, 4194304usize)
        if gar_error == ok {
            var gar_source = io.SliceReader { data: gar_data, off: 0usize }
            let (gar_pic, gar_decode_error) = jpeg.decode(a, io.slice_reader(&gar_source), jpeg.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64 })
            check(gar_decode_error == ok, 134)
            let (gar_view, gar_view_error) = image.make_const(gar_pic.pixels, gar_pic.width, gar_pic.height, gar_pic.stride, .Rgba8, .Straight)
            check(gar_view_error == ok, 135)
            let (gar_texture, gar_texture_error) = scene.upload_image(&renderer, gar_view)
            check(gar_texture_error == ok, 136)
            mw.card = gar_texture
        }
        let (gar_html, gar_html_error) = str.concat(a, mainwindow.rules_head(), "<p><b class=g>\"Gargantos, the Endbringer\"</b></p><p><b>NAME AS PRINTED:</b><br>Gargantos, the Endbringer</p><p style=\"margin-top:13px\"><b>Color</b> = Multicolor <b>Type</b> = Legendary Creature &mdash; Elder God Horror <b>Cost</b> = <br><b>Edition</b> = Darkhold Destiny Commander (MDC) <b>Rarity</b> = Rare</p></body></html>")
        check(gar_html_error == ok, 137)
        check(mainwindow.open_rules_html(&page_arena, &mw, &page_fonts, gar_html, 192.0) == ok, 138)
        mem.reset(&frame, 0usize)
        let (empty_root, empty_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(empty_error == ok, 131)
        check(settle(&harness, empty_root, now) == ok, 132)
        // the Name filter's editor holds the keyboard: v3 shows the row selected blue
        check(widget.focus_key(theme.runtime, mains[1usize].pool_grid.key + dg.FILTER_KEY + 4u64) == ok, 139)
        mem.reset(&frame, 0usize)
        let (held_root, held_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(held_error == ok, 140)
        check(settle(&harness, held_root, now) == ok, 141)
        check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/main-window-empty-pool@1x.png", 8usize, 31usize, 32usize, 52usize, "empty pool ", 77050usize), 133)
        // File | Deck from Card Pool with a new deck: the whole pool over an empty deck that has its tab
        var new_seed: maingrids.Main = zero
        new_seed.a = a
        new_seed.light = true
        new_seed.deck_empty = true
        new_seed.deck_new = true
        new_seed.pool_flat = true
        mains[2usize] = new_seed
        check(maingrids.setup_main(&mains[2usize], true) == ok, 145)
        dg.set_empty_text(&mains[2usize].deck_grid, "<No cards in deck. To create a new deck use File | Deck menu.>")
        // the capture's pool: flat, no filter row, group box or footer, ES and Legal hidden; the Rules page full width
        dg.show_filter_row(&mains[2usize].pool_grid, false)
        dg.show_group_box(&mains[2usize].pool_grid, false)
        dg.show_footer(&mains[2usize].pool_grid, false)
        mains[2usize].pool_grid.hidden[2usize] = true
        mains[2usize].pool_grid.hidden[3usize] = true
        mains[2usize].pool_grid.widths[7usize] = 150.0
        dg.relayout(&mains[2usize].pool_grid)
        if gar_error == ok { check(mainwindow.open_rules_html(&page_arena, &mw, &page_fonts, gar_html, 262.0) == ok, 149) }
        mw.grids = &mains[2usize]
        mem.reset(&frame, 0usize)
        let (new_root, new_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(new_error == ok, 146)
        check(settle(&harness, new_root, now) == ok, 147)
        check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/main-window-deck-open@1x.png", 8usize, 31usize, 32usize, 52usize, "deck open ", 80350usize), 148)
        mw.deck = false
        mw.grids = &mains[0usize]
        mw.card = kept_card
        mw.page_w = 262.0
        mw.rules = kept_rules
    }
    // the grid headers under the pointer, against v3's captures
    if os.NATIVE_SEPARATOR == 92u8 && mw.have_card {
        // the header captures: the flat pool over the collection
        var flat_seed: maingrids.Main = zero
        flat_seed.a = a
        flat_seed.light = true
        flat_seed.pool_flat = true
        mains[3usize] = flat_seed
        check(maingrids.setup_main(&mains[3usize], true) == ok, 229)
        mains[3usize].extra_w = 80.0
        dg.show_filter_row(&mains[3usize].pool_grid, false)
        dg.show_group_box(&mains[3usize].pool_grid, false)
        dg.show_footer(&mains[3usize].pool_grid, false)
        mains[3usize].pool_grid.widths[1usize] = 23.0
        mains[3usize].pool_grid.hidden[3usize] = true
        mains[3usize].pool_grid.widths[7usize] = 150.0
        dg.show_sort(&mains[3usize].pool_grid, 5usize, false)
        dg.show_sort(&mains[3usize].pool_grid, 2usize, true)
        dg.relayout(&mains[3usize].pool_grid)
        mw.grids = &mains[3usize]
        let head_from = a.off
        mem.reset(&frame, 0usize)
        let (calm0, calm0_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(calm0_error == ok && settle(&harness, calm0, now) == ok, 230)
        let head0 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-header-name@1x.png", 273usize, 110usize, 150usize, 23usize, false, time.Instant { nanos: now })
        say("grid-header-name off ", head0)
        check(head0 <= 970usize, 240)
        a.off = head_from
        mem.reset(&frame, 0usize)
        let (calm1, calm1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(calm1_error == ok && settle(&harness, calm1, now) == ok, 231)
        let head1 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-header-edition@1x.png", 423usize, 110usize, 70usize, 23usize, false, time.Instant { nanos: now })
        say("grid-header-edition off ", head1)
        check(head1 <= 720usize, 241)
        a.off = head_from
        mem.reset(&frame, 0usize)
        let (calm2, calm2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(calm2_error == ok && settle(&harness, calm2, now) == ok, 232)
        let head2 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-header-color@1x.png", 493usize, 110usize, 60usize, 23usize, false, time.Instant { nanos: now })
        say("grid-header-color off ", head2)
        check(head2 <= 600usize, 242)
        a.off = head_from
        mem.reset(&frame, 0usize)
        let (calm3, calm3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(calm3_error == ok && settle(&harness, calm3, now) == ok, 233)
        let head3 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-header-type@1x.png", 553usize, 110usize, 151usize, 23usize, false, time.Instant { nanos: now })
        say("grid-header-type off ", head3)
        check(head3 <= 970usize, 243)
        a.off = head_from
        mem.reset(&frame, 0usize)
        let (calm4, calm4_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(calm4_error == ok && settle(&harness, calm4, now) == ok, 234)
        let head4 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-header-rarity@1x.png", 703usize, 110usize, 50usize, 23usize, false, time.Instant { nanos: now })
        say("grid-header-rarity off ", head4)
        check(head4 <= 610usize, 244)
        a.off = head_from
        mem.reset(&frame, 0usize)
        let (calm5, calm5_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(calm5_error == ok && settle(&harness, calm5, now) == ok, 235)
        let head5 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-header-bottom-name@1x.png", 250usize, 331usize, 150usize, 20usize, false, time.Instant { nanos: now })
        say("grid-header-bottom-name off ", head5)
        check(head5 <= 670usize, 245)
        a.off = head_from
        mem.reset(&frame, 0usize)
        let (calm6, calm6_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(calm6_error == ok && settle(&harness, calm6, now) == ok, 236)
        let head6 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-star-header@1x.png", 229usize, 110usize, 23usize, 23usize, false, time.Instant { nanos: now })
        say("grid-star-header off ", head6)
        check(head6 <= 350usize, 246)
        a.off = head_from
        // the navigator buttons under the pointer, on the same flat pool
        mem.reset(&frame, 0usize)
        let (still0, still0_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(still0_error == ok && settle(&harness, still0, now) == ok, 250)
        let nav0 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-navigator-next@1x.png", 354usize, 298usize, 21usize, 23usize, false, time.Instant { nanos: now })
        say("nav-next off ", nav0)
        check(nav0 <= 290usize, 255)
        a.off = head_from
        mem.reset(&frame, 0usize)
        let (still1, still1_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(still1_error == ok && settle(&harness, still1, now) == ok, 251)
        let nav1 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-navigator-last@1x.png", 376usize, 298usize, 21usize, 23usize, false, time.Instant { nanos: now })
        say("nav-last off ", nav1)
        check(nav1 <= 340usize, 256)
        a.off = head_from
        mem.reset(&frame, 0usize)
        let (still2, still2_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(still2_error == ok && settle(&harness, still2, now) == ok, 252)
        let nav2 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-navigator-filter@1x.png", 420usize, 298usize, 21usize, 23usize, false, time.Instant { nanos: now })
        say("nav-filter off ", nav2)
        check(nav2 <= 480usize, 257)
        a.off = head_from
        mem.reset(&frame, 0usize)
        let (still3, still3_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(still3_error == ok && settle(&harness, still3, now) == ok, 253)
        let nav3 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-navigator-bottom-next@1x.png", 324usize, 548usize, 21usize, 23usize, false, time.Instant { nanos: now })
        say("nav-bottom-next off ", nav3)
        check(nav3 <= 290usize, 258)
        a.off = head_from
        mem.reset(&frame, 0usize)
        let (still4, still4_error) = dg.build(&frame, &grid, &theme, 1280.0)
        check(still4_error == ok && settle(&harness, still4, now) == ok, 254)
        let nav4 = bar_off(&harness, a, &frame, &grid, &theme, "docs/ui/looks/ref/windows/states/hover-grid-navigator-bottom-filter@1x.png", 408usize, 548usize, 21usize, 23usize, false, time.Instant { nanos: now })
        say("nav-bottom-filter off ", nav4)
        check(nav4 <= 480usize, 259)
        a.off = head_from
        mw.grids = &mains[0usize]
    }
    os.exit(0)
    ret ok
}
