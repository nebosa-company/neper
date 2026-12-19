// `e.ui.html_view` end to end: HTML and CSS in, pixels out. The page is parsed, styled and laid out against an
// Ahem-like font (every glyph a 1em square, ascent 0.8, descent 0.2), painted by `html_view`'s canvas into a scene and
// rendered by the CPU renderer; the pixels of the glyph squares, a blue block and the background are read back. Also
// the link under a point, wheel scrolling and the document height.

use e.fs
use e.fmt.css.paint as cpaint
use e.gfx.geometry as geo
use e.gfx.scene as scene
use e.gpu
use e.mem
use e.os
use e.str
use e.text.fontset as fontset
use e.text.shape as shape
use e.ui.html_view as view
use e.ui.widget

const SIDE: usize = 128usize
const BLACK: u32 = 4278190080u32
const WHITE: u32 = 4294967295u32
const BLUE: u32 = 4278190335u32

fn drag(v: *view.View, x0: f32, y0: f32, x1: f32, y1: f32) -> err {
    let area = view.region(v)
    let from = geo.Point { x: x0, y: y0 }
    let to = geo.Point { x: x1, y: y1 }
    ret area.gesture.invoke(area.gesture.ctx, widget.Gesture { DragMove: widget.Drag { start: from, position: to, delta: zero } })
}

// Selecting, copying and finding text: a match may run across elements, a soft wrap is a space, a break and a new
// block are line ends, and a find scrolls to what it found.
fn selection(a: *mem.Arena, fonts_value: *fontset.Set) -> err {
    let (backing, backing_error) = mem.alloc[u8](a, 67108864usize)
    if backing_error != ok { os.exit(50i32) }
    var view_arena = mem.arena_from(backing)
    let no_sheets: []const str = zero
    let page = "<html><body style=\"margin:0;font:10px Ahem\"><div>Alpha <b>be</b>ta<br>gamma</div><div style=\"width:60px\">one two</div><div style=\"margin-top:400px\">omega</div></body></html>"
    let (v, open_error) = view.open(&view_arena, page, no_sheets, fonts_value, view.no_images(), 128.0, 128.0)
    if open_error != ok { os.exit(51i32) }
    if view.selected_text(v).len != 0usize { os.exit(52i32) }
    view.select_all(v)
    if !str.eq(view.selected_text(v), "Alpha beta\ngamma\none two\nomega") { os.exit(53i32) }
    if !view.find(v, "BETA") || !str.eq(view.selected_text(v), "beta") { os.exit(54i32) }
    if view.find(v, "zzz") || view.selected_text(v).len != 0usize { os.exit(55i32) }
    // The next find goes on from the last one and comes round to the top.
    if !view.find(v, "a") || !view.find(v, "a") || !str.eq(view.selected_text(v), "a") { os.exit(56i32) }
    if view.scroll_y(v) != 0.0 { os.exit(57i32) }
    if !view.find(v, "omega") || !(view.scroll_y(v) > 0.0) { os.exit(58i32) }
    if !view.find(v, "alpha") || view.scroll_y(v) != 0.0 { os.exit(59i32) }
    // A drag selects from the letter it started at to the one it is over, either way round.
    try drag(v, 1.0, 5.0, 49.0, 5.0)
    if !str.eq(view.selected_text(v), "Alpha") { os.exit(60i32) }
    try drag(v, 49.0, 15.0, 1.0, 5.0)
    if !str.eq(view.selected_text(v), "Alpha beta\ngamma") { os.exit(61i32) }
    let area = view.region(v)
    try area.gesture.invoke(area.gesture.ctx, widget.Gesture { Tap: geo.Point { x: 5.0, y: 5.0 } })
    if view.selected_text(v).len != 0usize { os.exit(62i32) }
    ret ok
}

// A page's text is drawn unhinted (the gray-text mark on its brush): its layout is unhinted, and ClearType's hinted whole-pixel advances
// would run wider than the room the layout left, closing the space before the next inline box ("for <b>Standard</b>").
fn text_is_unhinted(a: *mem.Arena, fonts_value: *fontset.Set) -> err {
    scene.set_text_aa(.ClearType)
    let (backing, backing_error) = mem.alloc[u8](a, 67108864usize)
    if backing_error != ok { os.exit(70i32) }
    var view_arena = mem.arena_from(backing)
    let no_sheets: []const str = zero
    let page = "<html><body style=\"margin:0;font:10px Ahem;color:#000\">ab <b>cd</b></body></html>"
    let (v, open_error) = view.open(&view_arena, page, no_sheets, fonts_value, view.no_images(), 128.0, 128.0)
    if open_error != ok { os.exit(71i32) }
    let (bv, be) = scene.builder(a, 4096usize)
    if be != ok { os.exit(72i32) }
    var b = bv
    let custom = view.custom(v)
    if custom.paint(custom.ctx, &b, geo.rect(0.0, 0.0, 128.0, 128.0)) != ok { os.exit(73i32) }
    let cmds = scene.finish(&b).commands
    var texts = 0usize
    var marked = 0usize
    var i = 0usize
    while i < cmds.len {
        switch cmds[i] {
        case .Text as t:
            texts += 1usize
            switch t.brush {
            case .Solid as c:
                if scene.is_gray_text(c) { marked += 1usize }
            default:
                texts += 0usize
            }
        default:
            texts += 0usize
        }
        i += 1usize
    }
    scene.set_text_aa(.Grayscale)
    if texts == 0usize || marked != texts { os.exit(74i32) }
    ret ok
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (font_bytes, font_error) = fs.read_file(a, "tests/browser/assets/ahem.ttf", 1048576usize)
    if font_error != ok { os.exit(1i32) }
    let (made, made_error) = fontset.new(a)
    if made_error != ok { os.exit(2i32) }
    var fonts_value = made
    if fontset.add(&fonts_value, "Ahem", 400u32, false, font_bytes, 0u32) != ok { os.exit(3i32) }
    fontset.set_generic(&fonts_value, "sans-serif", "Ahem")
    try text_is_unhinted(a, &fonts_value)
    let page = "<html><body style=\"margin:0;background:#fff\"><div style=\"font:20px Ahem;color:#000;width:40px\"><a href=\"/x\" style=\"color:#000\">ab</a></div><div style=\"height:10px;background:#00f\"></div></body></html>"
    let no_sheets: []const str = zero
    // The view owns its own arena: it rewinds it for every paint.
    let (backing, backing_error) = mem.alloc[u8](a, 67108864usize)
    if backing_error != ok { os.exit(4i32) }
    var view_arena = mem.arena_from(backing)
    let (v, open_error) = view.open(&view_arena, page, no_sheets, &fonts_value, view.no_images(), 128.0, 128.0)
    if open_error != ok { os.exit(4i32) }
    if view.document_height(v) < 29.0 || view.document_height(v) > 129.0 { os.exit(5i32) }
    // Links: link_at also reports the target ("") the link names.
    let (href, has, link_target) = view.link_at(v, 10.0, 10.0)
    if !has || !str.eq(href, "/x") || !str.eq(link_target, "") { os.exit(6i32) }
    let (nothing, has_far, far_target) = view.link_at(v, 100.0, 100.0)
    if has_far || !str.eq(far_target, "") { os.exit(7i32) }
    // Rendering.
    let (device, open_device_error) = gpu.open(a, gpu.Backend.Cpu, 0u32)
    if open_device_error != ok { os.exit(8i32) }
    let (q, queue_error) = gpu.queue(device)
    if queue_error != ok { os.exit(8i32) }
    let (frames, frames_error) = gpu.open_target(q, gpu.Surface { kind: gpu.SurfaceKind.Offscreen, handle: zero, context: zero }, u32(SIDE), u32(SIDE), gpu.Format.Bgra8)
    if frames_error != ok { os.exit(9i32) }
    let (canvas, canvas_error) = scene.target_of(a, frames)
    if canvas_error != ok { os.exit(9i32) }
    let (renderer_value, renderer_error) = scene.renderer(a, device, q, 2u32, 1u32)
    if renderer_error != ok { os.exit(10i32) }
    var renderer = renderer_value
    if scene.register_font(&renderer, fonts_value.faces.items[0usize].font) != ok { os.exit(11i32) }
    let (bv, be) = scene.builder(a, 4096usize)
    if be != ok { os.exit(12i32) }
    var b = bv
    let custom = view.custom(v)
    let paint_error = custom.paint(custom.ctx, &b, geo.rect(0.0, 0.0, 128.0, 128.0))
    if paint_error != ok { os.exit(13i32) }
    let (id, compile_error) = scene.compile(&renderer, scene.finish(&b))
    if compile_error != ok { os.exit(14i32) }
    if scene.render(&renderer, id, canvas, geo.Size { width: 128.0, height: 128.0 }) != ok { os.exit(15i32) }
    let (image, presented_error) = gpu.presented(frames)
    if presented_error != ok { os.exit(16i32) }
    let (pixels, pixels_error) = mem.alloc[u32](a, SIDE * SIDE)
    if pixels_error != ok { os.exit(17i32) }
    if gpu.read_image(q, image, pixels) != ok { os.exit(18i32) }
    // Two glyph squares in the first 40 x 20 pixels, white after them, the blue block below.
    if pixels[10usize * SIDE + 10usize] != BLACK { os.exit(20i32) }
    if pixels[10usize * SIDE + 30usize] != BLACK { os.exit(21i32) }
    if pixels[10usize * SIDE + 50usize] != WHITE { os.exit(22i32) }
    if pixels[25usize * SIDE + 10usize] != BLUE { os.exit(23i32) }
    if pixels[25usize * SIDE + 100usize] != BLUE { os.exit(24i32) }
    if pixels[60usize * SIDE + 10usize] != WHITE { os.exit(25i32) }
    // A gradient background renders from red on the left to blue on the right.
    let (backing2, backing2_error) = mem.alloc[u8](a, 67108864usize)
    if backing2_error != ok { os.exit(30i32) }
    var view_arena2 = mem.arena_from(backing2)
    let page2 = "<html><body style=\"margin:0\"><div style=\"height:20px;background:linear-gradient(to right,#f00,#00f)\"></div></body></html>"
    let (v2, open2_error) = view.open(&view_arena2, page2, no_sheets, &fonts_value, view.no_images(), 128.0, 128.0)
    if open2_error != ok { os.exit(31i32) }
    let (bv2, be2) = scene.builder(a, 4096usize)
    if be2 != ok { os.exit(32i32) }
    var b2 = bv2
    let custom2 = view.custom(v2)
    if custom2.paint(custom2.ctx, &b2, geo.rect(0.0, 0.0, 128.0, 128.0)) != ok { os.exit(33i32) }
    let (id2, compile2_error) = scene.compile(&renderer, scene.finish(&b2))
    if compile2_error != ok { os.exit(34i32) }
    if scene.render(&renderer, id2, canvas, geo.Size { width: 128.0, height: 128.0 }) != ok { os.exit(35i32) }
    let (image2, presented2_error) = gpu.presented(frames)
    if presented2_error != ok { os.exit(36i32) }
    let (pixels2, pixels2_error) = mem.alloc[u32](a, SIDE * SIDE)
    if pixels2_error != ok { os.exit(37i32) }
    if gpu.read_image(q, image2, pixels2) != ok { os.exit(38i32) }
    let left = pixels2[10usize * SIDE + 2usize]
    let right = pixels2[10usize * SIDE + 125usize]
    if ((left >> 16u32) & 255u32) < 200u32 || (left & 255u32) > 60u32 { os.exit(40i32) }
    if (right & 255u32) < 200u32 || ((right >> 16u32) & 255u32) > 60u32 { os.exit(41i32) }
    try selection(a, &fonts_value)
    ret ok
}
