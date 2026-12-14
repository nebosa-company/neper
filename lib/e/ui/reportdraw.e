// One drawing of `e.ui.report`'s pages for the three places a report goes (L586). `to_pdf` writes
// them as a PDF, `draw` appends one page to a scene for an on-screen preview, and `print` sends
// each to a printer as pixels. All three take the same `Layout`, so they have its page count.
//
// Lay the report out with `measure` over `metrics(a, assets)`, which wraps with the fonts the
// pages are then drawn in. `Assets.faces` holds TrueType fonts: regular, bold and two more that an
// element's `look.face` picks. With no faces the PDF is set in Helvetica; the screen and the
// printer need at least the regular one. `pictures` are PNG or JPEG files that `Image` elements
// name.

use e.fmt.jpeg
use e.fmt.pdf.write as pdfw
use e.fmt.png
use e.gfx.chart.scene as raster
use e.gfx.geometry
use e.gfx.image
use e.gfx.paint
use e.gfx.scene
use e.gpu
use e.io
use e.mem
use e.os.shell
use e.text.layout as text_layout
use e.text.shape
use e.ui.report as rp

type Picture = struct { name: str, data: []const u8 }
type Assets = struct { faces: []const []const u8, pictures: []const Picture }
// The assets as a renderer holds them: registered fonts and a texture per picture.
type Screen = struct { assets: Assets, textures: []scene.TextureId, widths: []u32, heights: []u32 }

error Invalid

const FIRST_FONT: u32 = 58600u32

fn same(x: str, y: str) -> bool {
    if x.len != y.len { ret false }
    var i = 0usize
    while i < x.len {
        if x[i] != y[i] { ret false }
        i += 1usize
    }
    ret true
}

fn face_slot(face: usize) -> pdfw.Font {
    if face == 1usize { ret .Bold }
    if face == 2usize { ret .Third }
    if face == 3usize { ret .Fourth }
    ret .Regular
}

// The face an item draws with: its look's, or by weight.
fn face_of(item: rp.Item, faces: usize) -> usize {
    var face = usize(item.look.face)
    if face == 0usize && item.bold { face = 1usize }
    if face >= faces || face > 3usize { ret 0usize }
    ret face
}

fn embed(a: *mem.Arena, d: *pdfw.Document, assets: Assets) -> err {
    var f = 0usize
    while f < assets.faces.len && f < 4usize {
        try pdfw.embed_font(a, d, face_slot(f), assets.faces[f])
        f += 1usize
    }
    ret ok
}

// A document that only measures: the fonts of `assets`, no pages.
fn metrics(a: *mem.Arena, assets: Assets) -> (*pdfw.Document, err) {
    let (held, held_error) = mem.alloc[pdfw.Document](a, 1usize)
    if held_error != ok { ret (zero, held_error) }
    let (made, made_error) = pdfw.document(a, 1usize, 64usize, 595.0, 842.0, "")
    if made_error != ok { ret (zero, made_error) }
    held[0usize] = made
    let embed_error = embed(a, &held[0usize], assets)
    if embed_error != ok { ret (zero, embed_error) }
    ret (&held[0usize], ok)
}

fn wrap(ctx: *void, text: str, size: f32, width: f32, bold: bool, out: []str) -> usize {
    let d = mem.cast[*pdfw.Document](ctx)
    var font: pdfw.Font = .Regular
    if bold { font = .Bold }
    var at = 0usize
    var lines = 0usize
    while true {
        let (end, next, _units) = pdfw.next_line(d, text, at, f64(width), f64(size), font)
        if lines < out.len { out[lines] = text[at..end] }
        lines += 1usize
        if next >= text.len { break }
        at = next
    }
    ret lines
}

// ponytail: the engine asks by weight only, so an element in a third face wraps as regular.
fn measure(fonts: *pdfw.Document) -> rp.Measure {
    ret rp.Measure { ctx: mem.cast[*void](fonts), wrap: wrap }
}

// Where a line starts in its box.
fn aligned(item: rp.Item, wide: f32) -> f32 {
    if item.align == .Center { ret item.x + (item.width - wide) / 2.0 }
    if item.align == .Right { ret item.x + item.width - wide - 2.0 }
    ret item.x + 2.0
}

fn channel(colour: u32, shift: u32) -> u8 {
    ret u8((colour >> shift) & 255u32)
}

// ---- PDF -----------------------------------------------------------------------------------------------

fn pdf_colour(colour: u32) -> pdfw.Color {
    ret pdfw.rgb(channel(colour, 16u32), channel(colour, 8u32), channel(colour, 0u32))
}

fn pdf_item(d: *pdfw.Document, item: rp.Item, assets: Assets) -> err {
    let x = f64(item.x)
    let y = f64(item.y)
    let w = f64(item.width)
    let h = f64(item.height)
    if item.kind == .Text {
        if item.text.len == 0usize { ret ok }
        let font = face_slot(face_of(item, 4usize))
        let (wide, wide_error) = pdfw.measure(d, item.text, f64(item.size), font)
        if wide_error != ok { ret wide_error }
        let turned = item.look.turn != 0u32
        if turned { try pdfw.turn(d, x + w / 2.0, y + h / 2.0, item.look.turn) }
        try pdfw.put_text(d, f64(aligned(item, f32(wide))), y + f64(item.size), f64(item.size), font, pdf_colour(item.look.ink), item.text)
        if turned { try pdfw.unturn(d) }
        ret ok
    }
    if item.kind == .Line { ret pdfw.draw_line(d, x, y, x + w, y + h, 0.5, pdf_colour(item.look.ink)) }
    if w <= 0.0 || h <= 0.0 { ret ok }
    if item.kind == .Rect { ret pdfw.stroke_rect(d, x, y, w, h, 0.5, pdf_colour(item.look.ink)) }
    if item.kind == .Fill { ret pdfw.fill_rect(d, x, y, w, h, pdf_colour(item.look.fill)) }
    var p = 0usize
    while p < assets.pictures.len {
        if same(assets.pictures[p].name, item.text) { ret pdfw.put_image(d, p, x, y, w, h) }
        p += 1usize
    }
    ret ok
}

// The pages as a PDF of `width` by `height` points.
fn to_pdf(a: *mem.Arena, laid: rp.Layout, assets: Assets, width: f32, height: f32, title: str) -> (str, err) {
    var items = 0usize
    var p = 0usize
    while p < laid.pages.len {
        items += laid.pages[p].items.len
        p += 1usize
    }
    var most = laid.pages.len
    if most == 0usize { ret ("", Invalid) }
    let (made, made_error) = pdfw.document(a, most, 4096usize + items * 512usize, f64(width), f64(height), title)
    if made_error != ok { ret ("", made_error) }
    var d = made
    let embed_error = embed(a, &d, assets)
    if embed_error != ok { ret ("", embed_error) }
    p = 0usize
    while p < assets.pictures.len {
        let (number, image_error) = pdfw.add_image(a, &d, assets.pictures[p].data)
        if image_error != ok { ret ("", image_error) }
        p += 1usize
    }
    p = 0usize
    while p < laid.pages.len {
        let begin_error = pdfw.begin_page(&d)
        if begin_error != ok { ret ("", begin_error) }
        var i = 0usize
        while i < laid.pages[p].items.len {
            let item_error = pdf_item(&d, laid.pages[p].items[i], assets)
            if item_error != ok { ret ("", item_error) }
            i += 1usize
        }
        let end_error = pdfw.end_page(&d)
        if end_error != ok { ret ("", end_error) }
        p += 1usize
    }
    let (bytes, bytes_error) = pdfw.finish(a, &d)
    ret (bytes, bytes_error)
}

// ---- screen and printer ----------------------------------------------------------------------------------

// The picture as straight RGBA.
fn pixels_of(a: *mem.Arena, data: []const u8) -> (image.ConstImage, err) {
    var nothing: image.ConstImage = zero
    var source = io.SliceReader { data: data, off: 0usize }
    var decoded: image.Image = zero
    if data.len > 2usize && data[0usize] == 255u8 && data[1usize] == 216u8 {
        var options: jpeg.DecodeOptions = zero
        let (photo, photo_error) = jpeg.decode(a, io.slice_reader(&source), options)
        if photo_error != ok { ret (nothing, photo_error) }
        decoded = photo
    } else {
        var options: png.DecodeOptions = zero
        options.verify_crc = true
        let (picture, picture_error) = png.decode(a, io.slice_reader(&source), options)
        if picture_error != ok { ret (nothing, picture_error) }
        decoded = picture
    }
    let width = usize(decoded.width)
    let (rgba, rgba_error) = mem.alloc[u8](a, width * usize(decoded.height) * 4usize)
    if rgba_error != ok { ret (nothing, rgba_error) }
    var y = 0usize
    while y < usize(decoded.height) {
        var x = 0usize
        while x < width {
            let to = 4usize * (y * width + x)
            if decoded.format == .R8 {
                let grey = decoded.pixels[y * decoded.stride + x]
                rgba[to] = grey
                rgba[to + 1usize] = grey
                rgba[to + 2usize] = grey
                rgba[to + 3usize] = 255u8
            } else {
                var k = 0usize
                while k < 4usize {
                    rgba[to + k] = decoded.pixels[y * decoded.stride + 4usize * x + k]
                    k += 1usize
                }
            }
            x += 1usize
        }
        y += 1usize
    }
    let (view, view_error) = image.make_const(rgba, decoded.width, decoded.height, width * 4usize, .Rgba8, .Straight)
    ret (view, view_error)
}

// Registers the fonts and uploads the pictures with `renderer`, once for every page drawn with it.
fn screen(a: *mem.Arena, renderer: *scene.Renderer, assets: Assets) -> (Screen, err) {
    var nothing: Screen = zero
    if assets.faces.len == 0usize { ret (nothing, Invalid) }
    var f = 0usize
    while f < assets.faces.len && f < 4usize {
        let font_error = scene.register_font(renderer, shape.Font { id: FIRST_FONT + u32(f), data: assets.faces[f], face_index: 0u32 })
        if font_error != ok { ret (nothing, font_error) }
        f += 1usize
    }
    let (textures, textures_error) = mem.alloc[scene.TextureId](a, assets.pictures.len + 1usize)
    if textures_error != ok { ret (nothing, textures_error) }
    let (widths, widths_error) = mem.alloc[u32](a, assets.pictures.len + 1usize)
    if widths_error != ok { ret (nothing, widths_error) }
    let (heights, heights_error) = mem.alloc[u32](a, assets.pictures.len + 1usize)
    if heights_error != ok { ret (nothing, heights_error) }
    var p = 0usize
    while p < assets.pictures.len {
        let (view, view_error) = pixels_of(a, assets.pictures[p].data)
        if view_error != ok { ret (nothing, view_error) }
        let (texture, texture_error) = scene.upload_image(renderer, view)
        if texture_error != ok { ret (nothing, texture_error) }
        textures[p] = texture
        widths[p] = view.width
        heights[p] = view.height
        p += 1usize
    }
    ret (Screen { assets: assets, textures: textures, widths: widths, heights: heights }, ok)
}

fn solid(colour: u32) -> paint.Brush {
    ret paint.Brush { Solid: paint.srgb8(channel(colour, 16u32), channel(colour, 8u32), channel(colour, 0u32), 255u8) }
}

fn fill(builder: *scene.Builder, x: f32, y: f32, w: f32, h: f32, colour: u32) -> err {
    if w <= 0.0 || h <= 0.0 { ret ok }
    ret scene.push(builder, scene.Command { FillRect: scene.FillRect { rect: geometry.Rect { x: x, y: y, width: w, height: h }, brush: solid(colour) } })
}

fn screen_item(a: *mem.Arena, builder: *scene.Builder, held: Screen, item: rp.Item) -> err {
    if item.kind == .Text {
        if item.text.len == 0usize { ret ok }
        let face = face_of(item, held.assets.faces.len)
        let (fonts, fonts_error) = mem.alloc[text_layout.FontChoice](a, 1usize)
        if fonts_error != ok { ret fonts_error }
        fonts[0usize] = text_layout.FontChoice { font: shape.Font { id: FIRST_FONT + u32(face), data: held.assets.faces[face], face_index: 0u32 }, size: item.size }
        let style = text_layout.Style { fonts: fonts, language: "", line_height: 0.0 }
        let options = text_layout.Options { width: 0.0, max_lines: 1u32, align: .Start, wrap: .None, ellipsis: "", notdef: true }
        let (laid, laid_error) = text_layout.layout(a, item.text, style, options)
        if laid_error != ok { ret laid_error }
        if laid.lines.len == 0usize { ret ok }
        let (kept, kept_error) = mem.alloc[text_layout.Layout](a, 1usize)
        if kept_error != ok { ret kept_error }
        kept[0usize] = laid
        let origin = geometry.Point { x: aligned(item, laid.bounds.width), y: item.y + item.size - laid.lines[0usize].baseline }
        let turned = item.look.turn != 0u32
        if turned {
            // Clockwise about the item's centre, y growing down.
            var cosine: f32 = 0.0 - 1.0
            var sine: f32 = 0.0
            if item.look.turn != 180u32 {
                cosine = 0.0
                sine = 1.0
                if item.look.turn == 270u32 { sine = 0.0 - 1.0 }
            }
            let cx = item.x + item.width / 2.0
            let cy = item.y + item.height / 2.0
            var keep: scene.Command = .Save
            try scene.push(builder, keep)
            try scene.push(builder, scene.Command { Transform: geometry.Transform { m00: cosine, m01: 0.0 - sine, m02: cx - cosine * cx + sine * cy, m10: sine, m11: cosine, m12: cy - sine * cx - cosine * cy } })
        }
        try scene.push(builder, scene.Command { Text: scene.DrawText { layout: &kept[0usize], origin: origin, brush: solid(item.look.ink) } })
        if turned {
            var back: scene.Command = .Restore
            try scene.push(builder, back)
        }
        ret ok
    }
    if item.kind == .Line {
        // ponytail: report lines run across or down; a slanted one draws as its bounding box.
        var w = item.width
        var h = item.height
        if w < 0.5 { w = 0.5 }
        if h < 0.5 { h = 0.5 }
        ret fill(builder, item.x, item.y, w, h, item.look.ink)
    }
    if item.kind == .Fill { ret fill(builder, item.x, item.y, item.width, item.height, item.look.fill) }
    if item.kind == .Rect {
        try fill(builder, item.x, item.y, item.width, 0.5, item.look.ink)
        try fill(builder, item.x, item.y + item.height - 0.5, item.width, 0.5, item.look.ink)
        try fill(builder, item.x, item.y, 0.5, item.height, item.look.ink)
        ret fill(builder, item.x + item.width - 0.5, item.y, 0.5, item.height, item.look.ink)
    }
    var p = 0usize
    while p < held.assets.pictures.len {
        if same(held.assets.pictures[p].name, item.text) && item.width > 0.0 && item.height > 0.0 {
            let from = geometry.Rect { x: 0.0, y: 0.0, width: f32(held.widths[p]), height: f32(held.heights[p]) }
            let into = geometry.Rect { x: item.x, y: item.y, width: item.width, height: item.height }
            ret scene.push(builder, scene.Command { Image: scene.DrawImage { texture: held.textures[p], source: from, destination: into, opacity: 1.0 } })
        }
        p += 1usize
    }
    ret ok
}

// Appends `page` to `builder` on white paper of `width` by `height` points, its top left at
// (`left`, `top`) and each point `zoom` units. `a` must hold until the scene is compiled.
fn draw(a: *mem.Arena, builder: *scene.Builder, held: Screen, page: rp.Page, width: f32, height: f32, left: f32, top: f32, zoom: f32) -> err {
    if zoom <= 0.0 { ret Invalid }
    var keep: scene.Command = .Save
    try scene.push(builder, keep)
    try scene.push(builder, scene.Command { Transform: geometry.Transform { m00: zoom, m01: 0.0, m02: left, m10: 0.0, m11: zoom, m12: top } })
    try fill(builder, 0.0, 0.0, width, height, 16777215u32)
    var i = 0usize
    while i < page.items.len {
        try screen_item(a, builder, held, page.items[i])
        i += 1usize
    }
    var back: scene.Command = .Restore
    ret scene.push(builder, back)
}

// Page `page` as pixels, `zoom` of them to the point, drawn by the CPU.
fn render_page(a: *mem.Arena, assets: Assets, page: rp.Page, width: f32, height: f32, zoom: f32) -> (image.ConstImage, err) {
    var nothing: image.ConstImage = zero
    let wide = u32(width * zoom + 0.5)
    let high = u32(height * zoom + 0.5)
    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    if device_error != ok { ret (nothing, device_error) }
    defer let _ = gpu.close(device)
    let (queue, queue_error) = gpu.queue(device)
    if queue_error != ok { ret (nothing, queue_error) }
    let (surface_target, target_error) = gpu.open_target(queue, gpu.Surface { kind: .Offscreen, handle: zero, context: zero }, wide, high, .Rgba8)
    if target_error != ok { ret (nothing, target_error) }
    defer let _ = gpu.close_target(surface_target)
    let (canvas, canvas_error) = scene.target_of(a, surface_target)
    if canvas_error != ok { ret (nothing, canvas_error) }
    let (made, renderer_error) = scene.renderer(a, device, queue, 1u32, u32(assets.pictures.len) + 1u32)
    if renderer_error != ok { ret (nothing, renderer_error) }
    var renderer = made
    let (held, held_error) = screen(a, &renderer, assets)
    if held_error != ok { ret (nothing, held_error) }
    let (made_builder, builder_error) = scene.builder(a, 16usize + 8usize * page.items.len)
    if builder_error != ok { ret (nothing, builder_error) }
    var builder = made_builder
    let draw_error = draw(a, &builder, held, page, width, height, 0.0, 0.0, zoom)
    if draw_error != ok { ret (nothing, draw_error) }
    let (view, view_error) = raster.rasterize(a, queue, surface_target, canvas, &renderer, &builder, wide, high)
    ret (view, view_error)
}

// Sends every page to the job's printer, drawn at `dpi` dots to the inch. The caller starts and
// ends the job; `a` is given back after each page.
fn print(a: *mem.Arena, job: *shell.PrintJob, laid: rp.Layout, assets: Assets, width: f32, height: f32, dpi: u32) -> err {
    if dpi == 0u32 { ret Invalid }
    var p = 0usize
    while p < laid.pages.len {
        let mark = mem.mark(a)
        let (view, view_error) = render_page(a, assets, laid.pages[p], width, height, f32(dpi) / 72.0)
        if view_error != ok { ret view_error }
        let count = usize(view.width) * usize(view.height)
        let (pixels, pixels_error) = mem.alloc[u32](a, count)
        if pixels_error != ok { ret pixels_error }
        var i = 0usize
        while i < count {
            pixels[i] = (u32(view.pixels[4usize * i]) << 16u32) | (u32(view.pixels[4usize * i + 1usize]) << 8u32) | u32(view.pixels[4usize * i + 2usize]) | 4278190080u32
            i += 1usize
        }
        try shell.print_page(a, job, shell.Icon { width: view.width, height: view.height, pixels: pixels })
        mem.reset(a, mark)
        p += 1usize
    }
    ret ok
}
