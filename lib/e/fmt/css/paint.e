// Painting a finished layout into scene commands (tracker 3.1, 3.4, 3.6): CSS 2.1 Appendix E paint order over stacking
// contexts, backgrounds with radius, borders of every style, outlines, box shadows, text and text decorations,
// inline boxes, list markers, replaced images with object-fit, overflow clips, opacity layers and 2D transforms.
//
// Input: a `Layout`, a `PaintEnv` that supplies text layouts and images (the library knows no fonts or decoders), a
// `scene.Builder` and a `view` rectangle in document coordinates. The commands are in view coordinates (the document
// is shifted by `-view.x`, `-view.y`), boxes outside `view` are skipped, so a tall page is painted tile by tile within
// the scene's limits. Fixed-position boxes keep their viewport position.
//
// Not painted yet: gradients and background images (tracker 3.5), `clip-path`/`mask`/`filter` (3.8, 3.9), collapsed
// border conflict resolution, `text-shadow`, selection, the ellipsis mark of `text-overflow`.
//
// Memory: the arena is retained; paths and extents live in it.

use e.data.list as list
use e.fmt.css.geom as geom
use e.fmt.css.layout as layout
use e.fmt.css.style as style
use e.fmt.html as html
use e.gfx.cssvalue as cv
use e.gfx.geometry as geo
use e.gfx.paint as pt
use e.gfx.scene as scene
use e.gfx.svg as svg
use e.math
use e.mem
use e.str
use e.text.layout as tl

// A vector image has `svg` text instead of a texture.
type ImageRef = struct { found: bool, texture: scene.TextureId, width: f32, height: f32, svg: str, has_w: bool, has_h: bool, ratio: f32 }

// The tile size of a vector background image in a positioning area `aw` by `ah`: `mode` 1 is contain, 2 is cover, else
// `spec_w` and `spec_h` are the sizes given (-1 for auto). A missing intrinsic size comes from the aspect ratio or, with no ratio,
// from the area.
fn svg_tile_size(img: ImageRef, mode: u8, spec_w: f64, spec_h: f64, aw: f64, ah: f64) -> (f64, f64) {
    let ratio = f64(img.ratio)
    if mode != 0u8 {
        if ratio <= 0.0f64 { ret (aw, ah) }
        var w = aw
        var h = aw / ratio
        let fits = h <= ah
        if (mode == 1u8 && !fits) || (mode == 2u8 && fits) {
            h = ah
            w = ah * ratio
        }
        ret (w, h)
    }
    if spec_w >= 0.0f64 && spec_h >= 0.0f64 { ret (spec_w, spec_h) }
    if spec_w >= 0.0f64 {
        if ratio > 0.0f64 { ret (spec_w, spec_w / ratio) }
        if img.has_h { ret (spec_w, f64(img.height)) }
        ret (spec_w, ah)
    }
    if spec_h >= 0.0f64 {
        if ratio > 0.0f64 { ret (spec_h * ratio, spec_h) }
        if img.has_w { ret (f64(img.width), spec_h) }
        ret (aw, spec_h)
    }
    if img.has_w && img.has_h { ret (f64(img.width), f64(img.height)) }
    if img.has_w {
        if ratio > 0.0f64 { ret (f64(img.width), f64(img.width) / ratio) }
        ret (f64(img.width), ah)
    }
    if img.has_h {
        if ratio > 0.0f64 { ret (f64(img.height) * ratio, f64(img.height)) }
        ret (aw, f64(img.height))
    }
    if ratio > 0.0f64 {
        var w2 = aw
        var h2 = aw / ratio
        if h2 > ah {
            h2 = ah
            w2 = ah * ratio
        }
        ret (w2, h2)
    }
    ret (aw, ah)
}

// Draws `img` into the destination rectangle.
fn draw_ref(p: *Painter, img: ImageRef, dx: f64, dy: f64, dw: f64, dh: f64) {
    if img.svg.len > 0usize {
        // A document the SVG drawer cannot handle leaves a blank image, not a failed page.
        if p.status == ok {
            let drawn = svg.draw(p.a, p.b, img.svg, grect(dx, dy, dw, dh), pt.rgba(0.0, 0.0, 0.0, 1.0))
        }
        ret
    }
    let sx0 = snap(dx)
    let sy0 = snap(dy)
    let sx1 = snap(dx + dw)
    let sy1 = snap(dy + dh)
    if sx1 <= sx0 || sy1 <= sy0 { ret }
    emit(p, scene.Command { Image: scene.DrawImage { texture: img.texture, source: geo.rect(0.0f32, 0.0f32, img.width, img.height), destination: grect(sx0, sy0, sx1 - sx0, sy1 - sy0), opacity: 1.0f32 } })
}

// `text` returns the shaped layout of a run in the style's font (an address of 0: nothing to draw); `image` the texture
// of a replaced element's picture.
type PaintEnv = struct {
    ctx: *void,
    text: fn(*void, *const style.Style, str) -> *const tl.Layout,
    image: fn(*void, html.NodeId) -> ImageRef,
    url_image: fn(*void, str) -> ImageRef
}

type Entry = struct { box: u32, z: i64, real: bool }

type Painter = struct {
    l: *const layout.Layout, a: *mem.Arena, env: PaintEnv, b: *scene.Builder,
    vx: f64, vy: f64, vw: f64, vh: f64, scroll_x: f64, scroll_y: f64,
    ext: []f64, status: err, moved: usize
}

fn emit(p: *Painter, c: scene.Command) {
    if p.status == ok { p.status = scene.push(p.b, c) }
}

// The scene renderer blends the colour values it is given as they are (display-referred, like a browser's default
// compositing), so an sRGB byte is simply scaled to 0..1; `pt.srgb8` would linearise it and darken every midtone.
fn color_of(c: u32) -> pt.Color {
    ret pt.rgba(f32((c >> 16u32) & 255u32) / 255.0f32, f32((c >> 8u32) & 255u32) / 255.0f32, f32(c & 255u32) / 255.0f32, f32((c >> 24u32) & 255u32) / 255.0f32)
}

fn alpha_of(c: u32) -> u32 { ret (c >> 24u32) & 255u32 }

fn solid(c: u32) -> pt.Brush { ret pt.Brush { Solid: color_of(c) } }

// A page's text is laid out with unhinted advances, so it is drawn unhinted too: ClearType's hinted, whole-pixel advances would
// run wider than the layout left room for and close the space before the next inline box.
fn text_brush(c: u32) -> pt.Brush {
    if alpha_of(c) == 255u32 && scene.text_aa_mode() == .ClearType { ret pt.Brush { Solid: scene.gray_text(color_of(c)) } }
    ret solid(c)
}

fn grect(x: f64, y: f64, w: f64, h: f64) -> geo.Rect { ret geo.rect(f32(x), f32(y), f32(w), f32(h)) }

// A box edge lands on a device pixel (the nearer one), like the other engines: a rectangle keeps at least the pixels its
// snapped edges enclose.
fn snap(v: f64) -> f64 { ret f64(i64(floor_f(v + 0.5f64))) }

fn floor_f(v: f64) -> f64 {
    let t = f64(i64(v))
    if t > v { ret t - 1.0f64 }
    ret t
}

fn fill(p: *Painter, x: f64, y: f64, w: f64, h: f64, c: u32) {
    if w <= 0.0f64 || h <= 0.0f64 || alpha_of(c) == 0u32 { ret }
    let x0 = snap(x)
    let y0 = snap(y)
    let x1 = snap(x + w)
    let y1 = snap(y + h)
    if x1 <= x0 || y1 <= y0 { ret }
    emit(p, scene.Command { FillRect: scene.FillRect { rect: grect(x0, y0, x1 - x0, y1 - y0), brush: solid(c) } })
}

fn save(p: *Painter) {
    let c: scene.Command = .Save
    emit(p, c)
}

fn restore(p: *Painter) {
    let c: scene.Command = .Restore
    emit(p, c)
}

fn shade(c: u32, factor: f64) -> u32 {
    let a = (c >> 24u32) & 255u32
    let r = u32(f64((c >> 16u32) & 255u32) * factor)
    let g = u32(f64((c >> 8u32) & 255u32) * factor)
    let b = u32(f64(c & 255u32) * factor)
    ret (a << 24u32) | (r << 16u32) | (g << 8u32) | b
}

fn border_color_of(s: *const style.Style, side: usize) -> u32 {
    if s.border_current[side] { ret s.color }
    ret s.border_color[side]
}

fn has_border(s: *const style.Style, side: usize) -> bool {
    ret s.border_width[side] > 0.0f64 && s.border_style[side] != .None && s.border_style[side] != .Hidden
}

// --- Paths.

fn quad_path(a: *mem.Arena, x0: f64, y0: f64, x1: f64, y1: f64, x2: f64, y2: f64, x3: f64, y3: f64) -> geo.Path {
    let (pb, e) = geo.path_builder(a, 8usize, 8usize)
    if e != ok { ret zero }
    var b = pb
    let m = geo.move_to(&b, geo.Point { x: f32(x0), y: f32(y0) })
    let l1 = geo.line_to(&b, geo.Point { x: f32(x1), y: f32(y1) })
    let l2 = geo.line_to(&b, geo.Point { x: f32(x2), y: f32(y2) })
    let l3 = geo.line_to(&b, geo.Point { x: f32(x3), y: f32(y3) })
    let c = geo.close_path(&b)
    ret geo.finish(&b)
}

fn fill_quad(p: *Painter, x0: f64, y0: f64, x1: f64, y1: f64, x2: f64, y2: f64, x3: f64, y3: f64, c: u32) {
    if alpha_of(c) == 0u32 { ret }
    emit(p, scene.Command { FillPath: scene.FillPath { path: quad_path(p.a, x0, y0, x1, y1, x2, y2, x3, y3), brush: solid(c) } })
}

// A rounded rectangle as a path (cubic corners).
fn rrect_path(a: *mem.Arena, rr: geo.RRect) -> geo.Path {
    let (pb, e) = geo.path_builder(a, 16usize, 32usize)
    if e != ok { ret zero }
    var b = pb
    let k = 0.5522847498f32
    let x0 = rr.rect.x
    let y0 = rr.rect.y
    let x1 = rr.rect.x + rr.rect.width
    let y1 = rr.rect.y + rr.rect.height
    let m = geo.move_to(&b, geo.Point { x: x0 + rr.top_left.x, y: y0 })
    let a1 = geo.line_to(&b, geo.Point { x: x1 - rr.top_right.x, y: y0 })
    let c1 = geo.cubic_to(&b, geo.Point { x: x1 - rr.top_right.x * (1.0f32 - k), y: y0 }, geo.Point { x: x1, y: y0 + rr.top_right.y * (1.0f32 - k) }, geo.Point { x: x1, y: y0 + rr.top_right.y })
    let a2 = geo.line_to(&b, geo.Point { x: x1, y: y1 - rr.bottom_right.y })
    let c2 = geo.cubic_to(&b, geo.Point { x: x1, y: y1 - rr.bottom_right.y * (1.0f32 - k) }, geo.Point { x: x1 - rr.bottom_right.x * (1.0f32 - k), y: y1 }, geo.Point { x: x1 - rr.bottom_right.x, y: y1 })
    let a3 = geo.line_to(&b, geo.Point { x: x0 + rr.bottom_left.x, y: y1 })
    let c3 = geo.cubic_to(&b, geo.Point { x: x0 + rr.bottom_left.x * (1.0f32 - k), y: y1 }, geo.Point { x: x0, y: y1 - rr.bottom_left.y * (1.0f32 - k) }, geo.Point { x: x0, y: y1 - rr.bottom_left.y })
    let a4 = geo.line_to(&b, geo.Point { x: x0, y: y0 + rr.top_left.y })
    let c4 = geo.cubic_to(&b, geo.Point { x: x0, y: y0 + rr.top_left.y * (1.0f32 - k) }, geo.Point { x: x0 + rr.top_left.x * (1.0f32 - k), y: y0 }, geo.Point { x: x0 + rr.top_left.x, y: y0 })
    let cl = geo.close_path(&b)
    ret geo.finish(&b)
}

// The used corner radii of a box of size w x h, scaled down when they would overlap (CSS Backgrounds 5.5).
fn corner_radii(s: *const style.Style, w: f64, h: f64) -> [4]geo.Radius {
    var out: [4]geo.Radius = zero
    var rx: [4]f64 = zero
    var ry: [4]f64 = zero
    var i = 0usize
    while i < 4usize {
        rx[i] = maxf(0.0f64, layout.resolve_or(s.radius_h[i], w, 0.0f64))
        ry[i] = maxf(0.0f64, layout.resolve_or(s.radius_v[i], h, 0.0f64))
        i += 1usize
    }
    var f = 1.0f64
    if rx[0usize] + rx[1usize] > w && rx[0usize] + rx[1usize] > 0.0f64 { f = minf(f, w / (rx[0usize] + rx[1usize])) }
    if rx[3usize] + rx[2usize] > w && rx[3usize] + rx[2usize] > 0.0f64 { f = minf(f, w / (rx[3usize] + rx[2usize])) }
    if ry[0usize] + ry[3usize] > h && ry[0usize] + ry[3usize] > 0.0f64 { f = minf(f, h / (ry[0usize] + ry[3usize])) }
    if ry[1usize] + ry[2usize] > h && ry[1usize] + ry[2usize] > 0.0f64 { f = minf(f, h / (ry[1usize] + ry[2usize])) }
    i = 0usize
    while i < 4usize {
        out[i] = geo.Radius { x: f32(rx[i] * f), y: f32(ry[i] * f) }
        i += 1usize
    }
    ret out
}

fn has_radius(s: *const style.Style) -> bool {
    var i = 0usize
    while i < 4usize {
        if (s.radius_h[i].kind == .Px && (s.radius_h[i].px > 0.0f64 || s.radius_h[i].pct > 0.0f64)) || (s.radius_v[i].kind == .Px && (s.radius_v[i].px > 0.0f64 || s.radius_v[i].pct > 0.0f64)) { ret true }
        i += 1usize
    }
    ret false
}

fn maxf(x: f64, y: f64) -> f64 {
    if x > y { ret x }
    ret y
}

fn minf(x: f64, y: f64) -> f64 {
    if x < y { ret x }
    ret y
}

// The rounded rectangle of a box region, inset by `inset` on each side from the border box (negative: outset).
fn region_rrect(s: *const style.Style, x: f64, y: f64, w: f64, h: f64, in_t: f64, in_r: f64, in_b: f64, in_l: f64) -> geo.RRect {
    let radii = corner_radii(s, w, h)
    let rw = maxf(0.0f64, w - in_l - in_r)
    let rh = maxf(0.0f64, h - in_t - in_b)
    ret geo.RRect {
        rect: grect(x + in_l, y + in_t, rw, rh),
        top_left: geo.Radius { x: maxf32(0.0f32, radii[0usize].x - f32(in_l)), y: maxf32(0.0f32, radii[0usize].y - f32(in_t)) },
        top_right: geo.Radius { x: maxf32(0.0f32, radii[1usize].x - f32(in_r)), y: maxf32(0.0f32, radii[1usize].y - f32(in_t)) },
        bottom_right: geo.Radius { x: maxf32(0.0f32, radii[2usize].x - f32(in_r)), y: maxf32(0.0f32, radii[2usize].y - f32(in_b)) },
        bottom_left: geo.Radius { x: maxf32(0.0f32, radii[3usize].x - f32(in_l)), y: maxf32(0.0f32, radii[3usize].y - f32(in_b)) }
    }
}

fn maxf32(x: f32, y: f32) -> f32 {
    if x > y { ret x }
    ret y
}

// --- Backgrounds, borders, outlines, shadows.

fn first_token(a: *mem.Arena, s: *const style.Style, name: str) -> str {
    let (v, has) = geom.extra_of(s, name)
    if !has { ret "" }
    let toks = cv.split_top_level_spaces(a, cv.lower(a, v))
    if toks.len == 0usize { ret "" }
    ret toks[0usize]
}

fn paint_background(p: *Painter, b: u32, s: *const style.Style, x: f64, y: f64, w: f64, h: f64) {
    paint_background_color(p, b, s, x, y, w, h)
    paint_layers(p, b, s, x, y, w, h)
}

// Whether the style masks the element with an image (an icon cut out of a solid fill, usually); masks are not rendered
// yet, so the fill is left out rather than painted as a solid block.
fn has_mask(p: *Painter, s: *const style.Style) -> bool {
    let (m1, h1) = geom.extra_of(s, "mask-image")
    if h1 && !str.eq(cv.lower(p.a, cv.trim_ws(m1)), "none") { ret true }
    let (m2, h2) = geom.extra_of(s, "-webkit-mask-image")
    if h2 && !str.eq(cv.lower(p.a, cv.trim_ws(m2)), "none") { ret true }
    ret false
}

fn paint_background_color(p: *Painter, b: u32, s: *const style.Style, x: f64, y: f64, w: f64, h: f64) {
    if alpha_of(s.background_color) == 0u32 { ret }
    if has_mask(p, s) { ret }
    let bb = &p.l.boxes.items[usize(b)]
    var in_t = 0.0f64
    var in_r = 0.0f64
    var in_b = 0.0f64
    var in_l = 0.0f64
    let clip = first_token(p.a, s, "background-clip")
    if str.eq(clip, "padding-box") || str.eq(clip, "content-box") {
        in_t = bb.border[0usize]
        in_r = bb.border[1usize]
        in_b = bb.border[2usize]
        in_l = bb.border[3usize]
        if str.eq(clip, "content-box") {
            in_t += bb.padding[0usize]
            in_r += bb.padding[1usize]
            in_b += bb.padding[2usize]
            in_l += bb.padding[3usize]
        }
    }
    if has_radius(s) {
        save(p)
        emit(p, scene.Command { Clip: scene.Clip { Rounded: region_rrect(s, x, y, w, h, in_t, in_r, in_b, in_l) } })
        fill(p, x + in_l, y + in_t, w - in_l - in_r, h - in_t - in_b, s.background_color)
        restore(p)
    } else {
        fill(p, x + in_l, y + in_t, w - in_l - in_r, h - in_t - in_b, s.background_color)
    }
}

// One side of a plain border as a band, with the colour already shaded for its style.
fn side_color(s: *const style.Style, side: usize) -> u32 {
    let c = border_color_of(s, side)
    let st = s.border_style[side]
    if st == .Inset {
        if side == 0usize || side == 3usize { ret shade(c, 0.6f64) }
        ret c
    }
    if st == .Outset {
        if side == 2usize || side == 1usize { ret shade(c, 0.6f64) }
        ret c
    }
    ret c
}

// A straight run of dashes or dots along a band (x0,y0)-(x1,y1) of thickness `t`; `horizontal` picks the axis.
fn dashed_run(p: *Painter, x: f64, y: f64, len: f64, t: f64, horizontal: bool, dot: bool, c: u32) {
    var step = t * 3.0f64
    var dash = t * 3.0f64
    if dot {
        step = t * 2.0f64
        dash = t
    }
    if step < 1.0f64 { step = 1.0f64 }
    var at = 0.0f64
    var n = 0usize
    while at < len && n < 400usize {
        let seg = minf(dash, len - at)
        if horizontal { fill(p, x + at, y, seg, t, c) } else { fill(p, x, y + at, t, seg, c) }
        at += step
        n += 1usize
    }
}

fn paint_border_side(p: *Painter, s: *const style.Style, side: usize, x: f64, y: f64, w: f64, h: f64, bt: f64, br: f64, bbm: f64, bl: f64, trapezoid: bool) {
    if !has_border(s, side) { ret }
    let st = s.border_style[side]
    let c = side_color(s, side)
    // Band geometry: side 0 top, 1 right, 2 bottom, 3 left.
    var bx = x
    var by = y
    var bw = w
    var bh = bt
    if side == 1usize {
        bx = x + w - br
        by = y
        bw = br
        bh = h
    } else if side == 2usize {
        bx = x
        by = y + h - bbm
        bw = w
        bh = bbm
    } else if side == 3usize {
        bx = x
        by = y
        bw = bl
        bh = h
    }
    var inner_a = 0.0f64
    var inner_b = 0.0f64
    if st == .Dashed || st == .Dotted {
        if side == 0usize || side == 2usize {
            dashed_run(p, bx + bl * 0.0f64, by, bw, bh, true, st == .Dotted, c)
        } else {
            dashed_run(p, bx, by, bh, bw, false, st == .Dotted, c)
        }
        ret
    }
    if st == .Double && s.border_width[side] >= 3.0f64 {
        let third = s.border_width[side] / 3.0f64
        if side == 0usize {
            fill(p, bx, by, bw, third, c)
            fill(p, bx + bl / 3.0f64, by + 2.0f64 * third, bw - bl / 3.0f64 - br / 3.0f64, third, c)
        } else if side == 2usize {
            fill(p, bx, by + 2.0f64 * third, bw, third, c)
            fill(p, bx + bl / 3.0f64, by, bw - bl / 3.0f64 - br / 3.0f64, third, c)
        } else if side == 3usize {
            fill(p, bx, by, third, bh, c)
            fill(p, bx + 2.0f64 * third, by + bt / 3.0f64, third, bh - bt / 3.0f64 - bbm / 3.0f64, c)
        } else {
            fill(p, bx + 2.0f64 * third, by, third, bh, c)
            fill(p, bx, by + bt / 3.0f64, third, bh - bt / 3.0f64 - bbm / 3.0f64, c)
        }
        ret
    }
    if st == .Groove || st == .Ridge {
        // Two halves: the outer and the inner shade swap between groove and ridge.
        let base = border_color_of(s, side)
        var outer = shade(base, 0.6f64)
        var inner = base
        if st == .Ridge {
            outer = base
            inner = shade(base, 0.6f64)
        }
        if side == 0usize {
            fill(p, bx, by, bw, bh / 2.0f64, outer)
            fill(p, bx + bl / 2.0f64, by + bh / 2.0f64, bw - bl / 2.0f64 - br / 2.0f64, bh / 2.0f64, inner)
        } else if side == 2usize {
            fill(p, bx, by + bh / 2.0f64, bw, bh / 2.0f64, outer)
            fill(p, bx + bl / 2.0f64, by, bw - bl / 2.0f64 - br / 2.0f64, bh / 2.0f64, inner)
        } else if side == 3usize {
            fill(p, bx, by, bw / 2.0f64, bh, outer)
            fill(p, bx + bw / 2.0f64, by + bt / 2.0f64, bw / 2.0f64, bh - bt / 2.0f64 - bbm / 2.0f64, inner)
        } else {
            fill(p, bx + bw / 2.0f64, by, bw / 2.0f64, bh, outer)
            fill(p, bx, by + bt / 2.0f64, bw / 2.0f64, bh - bt / 2.0f64 - bbm / 2.0f64, inner)
        }
        ret
    }
    if trapezoid {
        // The corners are cut on the diagonals so that neighbouring colours meet.
        if side == 0usize {
            fill_quad(p, x, y, x + w, y, x + w - br, y + bt, x + bl, y + bt, c)
        } else if side == 1usize {
            fill_quad(p, x + w, y, x + w, y + h, x + w - br, y + h - bbm, x + w - br, y + bt, c)
        } else if side == 2usize {
            fill_quad(p, x + w, y + h, x, y + h, x + bl, y + h - bbm, x + w - br, y + h - bbm, c)
        } else {
            fill_quad(p, x, y + h, x, y, x + bl, y + bt, x + bl, y + h - bbm, c)
        }
        ret
    }
    // Top and bottom run the full width; left and right fit between them.
    if side == 1usize || side == 3usize {
        fill(p, bx, by + bt, bw, h - bt - bbm, c)
    } else {
        fill(p, bx, by, bw, bh, c)
    }
}

fn borders_uniform(s: *const style.Style) -> bool {
    var i = 1usize
    while i < 4usize {
        if s.border_style[i] != s.border_style[0usize] || s.border_width[i] != s.border_width[0usize] || border_color_of(s, i) != border_color_of(s, 0usize) { ret false }
        i += 1usize
    }
    ret true
}

fn paint_borders(p: *Painter, s: *const style.Style, x: f64, y: f64, w: f64, h: f64) {
    var any = false
    var i = 0usize
    while i < 4usize {
        if has_border(s, i) { any = true }
        i += 1usize
    }
    if !any { ret }
    let bt = maxf(0.0f64, s.border_width[0usize])
    let br = maxf(0.0f64, s.border_width[1usize])
    let bbm = maxf(0.0f64, s.border_width[2usize])
    let bl = maxf(0.0f64, s.border_width[3usize])
    let uniform = borders_uniform(s)
    if has_radius(s) {
        if uniform && s.border_style[0usize] == .Solid {
            // One stroke around the rounded box.
            let half = bt / 2.0f64
            let rr = region_rrect(s, x, y, w, h, half, half, half, half)
            emit(p, scene.Command { StrokePath: scene.StrokePath { path: rrect_path(p.a, rr), brush: solid(border_color_of(s, 0usize)), stroke: pt.Stroke { width: f32(bt), cap: .Butt, join: .Miter, miter_limit: 4.0f32 } } })
            ret
        }
        save(p)
        emit(p, scene.Command { Clip: scene.Clip { Rounded: region_rrect(s, x, y, w, h, 0.0f64, 0.0f64, 0.0f64, 0.0f64) } })
    }
    let cut = !uniform && ((has_border(s, 0usize) && has_border(s, 3usize) && border_color_of(s, 0usize) != border_color_of(s, 3usize)) || (has_border(s, 0usize) && has_border(s, 1usize) && border_color_of(s, 0usize) != border_color_of(s, 1usize)) || (has_border(s, 2usize) && has_border(s, 3usize) && border_color_of(s, 2usize) != border_color_of(s, 3usize)) || (has_border(s, 2usize) && has_border(s, 1usize) && border_color_of(s, 2usize) != border_color_of(s, 1usize)))
    i = 0usize
    while i < 4usize {
        paint_border_side(p, s, i, x, y, w, h, bt, br, bbm, bl, cut)
        i += 1usize
    }
    if has_radius(s) { restore(p) }
}

fn paint_outline(p: *Painter, s: *const style.Style, x: f64, y: f64, w: f64, h: f64) {
    if s.outline_style == .None || s.outline_style == .Hidden || s.outline_width <= 0.0f64 { ret }
    var c = s.outline_color
    if s.outline_current { c = s.color }
    let t = s.outline_width
    let o = s.outline_offset
    let ox = x - o - t
    let oy = y - o - t
    let ow = w + 2.0f64 * (o + t)
    let oh = h + 2.0f64 * (o + t)
    fill(p, ox, oy, ow, t, c)
    fill(p, ox, oy + oh - t, ow, t, c)
    fill(p, ox, oy + t, t, oh - 2.0f64 * t, c)
    fill(p, ox + ow - t, oy + t, t, oh - 2.0f64 * t, c)
}

// `box-shadow: <x> <y> <blur> <spread> <color>` (outer shadows): the blur is approximated by stacked translucent bands.
fn paint_box_shadow(p: *Painter, s: *const style.Style, x: f64, y: f64, w: f64, h: f64) {
    let (raw, has) = geom.extra_of(s, "box-shadow")
    if !has { ret }
    let text = cv.trim_ws(raw)
    if text.len == 0usize || str.eq(cv.lower(p.a, text), "none") { ret }
    let shadows = cv.split_top_level_commas(p.a, text)
    let ctx = style.new_context(p.a, p.l.viewport_width, p.l.viewport_height)
    var si = shadows.len
    while si > 0usize {
        si -= 1usize
        let toks = cv.split_top_level_spaces(p.a, shadows[si])
        var nums: [4]f64 = zero
        var count = 0usize
        var color = s.color
        var inset = false
        var k = 0usize
        while k < toks.len {
            let t = toks[k]
            k += 1usize
            if str.eq(cv.lower(p.a, t), "inset") {
                inset = true
                continue
            }
            let (len, good) = style.parse_len(&ctx, t, s.font_size, style.A_NEGATIVE)
            if good && len.kind == .Px && count < 4usize {
                nums[count] = len.px
                count += 1usize
            } else {
                let (col, cgood) = cv.parse_color(p.a, t)
                if cgood { color = col }
            }
        }
        if inset || count < 2usize { continue }
        let dx = nums[0usize]
        let dy = nums[1usize]
        let blur = maxf(0.0f64, nums[2usize])
        let spread = nums[3usize]
        let base_alpha = f64(alpha_of(color)) / 255.0f64
        let rgb = color & 16777215u32
        let steps = 6usize
        var n = 0usize
        // Layers from the widest, faintest to the core.
        while n < steps {
            let t = f64(n) / f64(steps)
            let grow = spread + blur * (1.0f64 - t) / 2.0f64
            let a = u32(255.0f64 * base_alpha / f64(steps) * (0.5f64 + t))
            let col = (a << 24u32) | rgb
            let rx = x + dx - grow
            let ry = y + dy - grow
            let rw = w + 2.0f64 * grow
            let rh = h + 2.0f64 * grow
            if has_radius(s) {
                save(p)
                emit(p, scene.Command { Clip: scene.Clip { Rounded: region_rrect(s, rx, ry, rw, rh, 0.0f64, 0.0f64, 0.0f64, 0.0f64) } })
                fill(p, rx, ry, rw, rh, col)
                restore(p)
            } else {
                fill(p, rx, ry, rw, rh, col)
            }
            n += 1usize
        }
    }
}

// --- Collapsed table borders.

fn edge_visible(e: layout.Edge) -> bool {
    ret e.set && e.w > 0.0f64 && e.bs != .None && e.bs != .Hidden
}

fn edge_width_at(arr: []const layout.Edge, at: usize) -> f64 {
    if edge_visible(arr[at]) { ret arr[at].w }
    ret 0.0f64
}

// One edge segment: a band of width `w` centred on the line through (`cx`, `cy`), `len` long, `horizontal` or vertical.
fn paint_edge_band(p: *Painter, e: layout.Edge, x: f64, y: f64, len: f64, horizontal: bool) {
    let w = e.w
    if len <= 0.0f64 || w <= 0.0f64 { ret }
    var bx0 = x
    var by0 = y
    var bw = len
    var bh = w
    if horizontal {
        by0 = y - w / 2.0f64
    } else {
        bx0 = x - w / 2.0f64
        bw = w
        bh = len
    }
    if e.bs == .Double && w >= 3.0f64 {
        let t = w / 3.0f64
        if horizontal {
            fill(p, bx0, by0, bw, t, e.color)
            fill(p, bx0, by0 + w - t, bw, t, e.color)
        } else {
            fill(p, bx0, by0, t, bh, e.color)
            fill(p, bx0 + w - t, by0, t, bh, e.color)
        }
        ret
    }
    if e.bs == .Dashed || e.bs == .Dotted {
        dashed_run(p, bx0, by0, len, w, horizontal, e.bs == .Dotted, e.color)
        ret
    }
    fill(p, bx0, by0, bw, bh, e.color)
}

// Draws the resolved borders of table box `t` (border box at (x, y)) over its cells.
fn paint_collapsed(p: *Painter, t: u32, x: f64, y: f64) {
    let tb = &p.l.boxes.items[usize(t)]
    if tb.aux2 == 0u32 { ret }
    let td = p.l.tables.items[usize(tb.aux2 - 1u32)]
    if !td.collapsed || td.cols == 0usize || td.rows == 0usize { ret }
    let ncols = td.cols
    let nrows = td.rows
    let hw = ncols + 1usize
    let rtl = layout.st(p.l, tb.style).direction == .Rtl
    let (colx, ce) = mem.alloc[f64](p.a, ncols + 1usize)
    let (rowy, re) = mem.alloc[f64](p.a, nrows + 1usize)
    if ce != ok || re != ok { ret }
    var k = 0usize
    while k <= ncols {
        colx[k] = -1000000.0f64
        k += 1usize
    }
    k = 0usize
    while k <= nrows {
        rowy[k] = -1000000.0f64
        k += 1usize
    }
    let (tox, toy) = layout.abs_origin(p.l, t)
    var ci = 0usize
    while ci < td.cells.len {
        let info = td.cells.items[ci]
        ci += 1usize
        let (cox, coy) = layout.abs_origin(p.l, info.box)
        let cb = &p.l.boxes.items[usize(info.box)]
        let rx = cox - tox
        let ry = coy - toy
        let left_line = layout.table_left_line(ncols, info.col, info.col + info.cs, rtl)
        let right_line = layout.table_right_line(ncols, info.col, info.col + info.cs, rtl)
        colx[left_line] = rx
        colx[right_line] = rx + cb.w
        if info.row < nrows + 1usize { rowy[info.row] = ry }
        if info.row + info.rs <= nrows { rowy[info.row + info.rs] = ry + cb.h }
    }
    // Lines no cell starts or ends at (empty columns or rows) follow their neighbours.
    k = 1usize
    while k <= ncols {
        if colx[k] < -100000.0f64 { colx[k] = colx[k - 1usize] }
        k += 1usize
    }
    k = 1usize
    while k <= nrows {
        if rowy[k] < -100000.0f64 { rowy[k] = rowy[k - 1usize] }
        k += 1usize
    }
    if colx[0usize] < -100000.0f64 { colx[0usize] = 0.0f64 }
    if rowy[0usize] < -100000.0f64 { rowy[0usize] = 0.0f64 }
    // Horizontal edges, carried over the corners.
    var r = 0usize
    while r <= nrows {
        var c = 0usize
        while c < ncols {
            let e = td.hedge[r * hw + c]
            if edge_visible(e) {
                var left = 0.0f64
                var right = 0.0f64
                if r > 0usize { left = maxf(left, edge_width_at(td.vedge, (r - 1usize) * hw + c)) }
                if r < nrows { left = maxf(left, edge_width_at(td.vedge, r * hw + c)) }
                if r > 0usize { right = maxf(right, edge_width_at(td.vedge, (r - 1usize) * hw + c + 1usize)) }
                if r < nrows { right = maxf(right, edge_width_at(td.vedge, r * hw + c + 1usize)) }
                let x0 = colx[c] - left / 2.0f64
                let x1 = colx[c + 1usize] + right / 2.0f64
                paint_edge_band(p, e, x + x0, y + rowy[r], x1 - x0, true)
            }
            c += 1usize
        }
        r += 1usize
    }
    // Vertical edges between the horizontal ones.
    r = 0usize
    while r < nrows {
        var j = 0usize
        while j <= ncols {
            let e2 = td.vedge[r * hw + j]
            if edge_visible(e2) {
                var top = 0.0f64
                var bottom = 0.0f64
                if j > 0usize { top = maxf(top, edge_width_at(td.hedge, r * hw + j - 1usize)) }
                if j < ncols { top = maxf(top, edge_width_at(td.hedge, r * hw + j)) }
                if j > 0usize { bottom = maxf(bottom, edge_width_at(td.hedge, (r + 1usize) * hw + j - 1usize)) }
                if j < ncols { bottom = maxf(bottom, edge_width_at(td.hedge, (r + 1usize) * hw + j)) }
                let y0 = rowy[r] + top / 2.0f64
                let y1 = rowy[r + 1usize] - bottom / 2.0f64
                paint_edge_band(p, e2, x + colx[j], y + y0, y1 - y0, false)
            }
            j += 1usize
        }
        r += 1usize
    }
}

// Background, border and shadow of a box with its border box at (x, y).
fn paint_decor(p: *Painter, b: u32, x: f64, y: f64) {
    let bb = &p.l.boxes.items[usize(b)]
    if bb.inner == .Text || bb.inner == .Marker { ret }
    let s = layout.st(p.l, bb.style)
    if s.visibility != .Visible { ret }
    // An inline split around a block child paints only in its empty fragments, which have no extent here.
    if layout.is_split_inline(p.l, b) { ret }
    if bb.inner == .Column || bb.inner == .ColumnGroup {
        paint_column_background(p, b, s, x, y)
        ret
    }
    var dy = y
    var dh = bb.h
    // The captions sit outside the table box proper: its background and border stop short of them.
    if bb.inner == .Table && bb.aux2 != 0u32 {
        let td = p.l.tables.items[usize(bb.aux2 - 1u32)]
        dy = y + td.cap_t
        dh = bb.h - td.cap_t - td.cap_b
    }
    paint_box_shadow(p, s, x, dy, bb.w, dh)
    if bb.cf_count > 0u32 && bb.inner != .Table && bb.inner != .Row && bb.inner != .RowGroup {
        // A box a multicol container breaks paints each column's slice of it.
        var ci = 0usize
        while ci < usize(bb.cf_count) {
            let cf = p.l.cfrags.items[usize(bb.cf_first) + ci]
            paint_background(p, b, s, x + cf.dx, y + cf.dy, bb.w, cf.h)
            paint_borders(p, s, x + cf.dx, y + cf.dy, bb.w, cf.h)
            ci += 1usize
        }
        ret
    }
    if (bb.inner == .Row || bb.inner == .RowGroup) && !bb.coll {
        paint_row_background(p, b, s, x, y, bb.w, bb.h)
    } else {
        paint_background(p, b, s, x, dy, bb.w, dh)
    }
    if !bb.coll && dh > 0.001f64 { paint_borders(p, s, x, dy, bb.w, dh) }
}

// The columns a column box covers, as (first, end) over the table's column indices; (0, 0) when it is not found.
fn column_range(p: *Painter, t: u32, want: u32) -> (usize, usize) {
    var idx = 0usize
    var g = p.l.boxes.items[usize(t)].first
    while g != layout.NONE {
        let gb = &p.l.boxes.items[usize(g)]
        if gb.inner == .Column {
            let n = layout.span_attr(p.l, gb.node, "span")
            if g == want { ret (idx, idx + n) }
            idx += n
        } else if gb.inner == .ColumnGroup {
            let start = idx
            var any = false
            var c = gb.first
            while c != layout.NONE {
                let cb = &p.l.boxes.items[usize(c)]
                if cb.inner == .Column {
                    any = true
                    let n = layout.span_attr(p.l, cb.node, "span")
                    if c == want { ret (idx, idx + n) }
                    idx += n
                }
                c = cb.next
            }
            if !any { idx += layout.span_attr(p.l, gb.node, "span") }
            if g == want { ret (start, idx) }
        }
        g = gb.next
    }
    ret (0usize, 0usize)
}

// A column or column group paints its background under the cells of its columns, over the full height of the grid.
fn paint_column_background(p: *Painter, b: u32, s: *const style.Style, x: f64, y: f64) {
    var t = p.l.boxes.items[usize(b)].parent
    while t != layout.NONE && p.l.boxes.items[usize(t)].inner != .Table { t = p.l.boxes.items[usize(t)].parent }
    if t == layout.NONE || p.l.boxes.items[usize(t)].aux2 == 0u32 { ret }
    let td = p.l.tables.items[usize(p.l.boxes.items[usize(t)].aux2 - 1u32)]
    if td.collapsed { ret }
    let (c0, c1) = column_range(p, t, b)
    if c1 <= c0 { ret }
    let (bx0, by0) = layout.abs_origin(p.l, b)
    let shx = x - bx0
    let shy = y - by0
    var minx = 1000000000.0f64
    var miny = 1000000000.0f64
    var maxx = -1000000000.0f64
    var maxy = -1000000000.0f64
    var pass = 0usize
    while pass < 2usize {
        var ci = 0usize
        while ci < td.cells.len {
            let info = td.cells.items[ci]
            ci += 1usize
            let (cx, cy) = layout.abs_origin(p.l, info.box)
            let cb = &p.l.boxes.items[usize(info.box)]
            if pass == 0usize {
                if info.col >= c0 && info.col + info.cs <= c1 {
                    minx = minf(minx, cx)
                    maxx = maxf(maxx, cx + cb.w)
                }
                miny = minf(miny, cy)
                maxy = maxf(maxy, cy + cb.h)
            } else if info.col < c1 && info.col + info.cs > c0 {
                save(p)
                emit(p, scene.Command { Clip: scene.Clip { Rect: grect(cx + shx, cy + shy, cb.w, cb.h) } })
                paint_background(p, b, s, minx + shx, miny + shy, maxx - minx, maxy - miny)
                restore(p)
            }
        }
        if pass == 0usize && minx > maxx { ret }
        pass += 1usize
    }
}

// A row or row group in the separate borders model paints its background only under its cells, not under the spacing.
fn paint_row_background(p: *Painter, b: u32, s: *const style.Style, x: f64, y: f64, w: f64, h: f64) {
    var t = p.l.boxes.items[usize(b)].parent
    while t != layout.NONE && p.l.boxes.items[usize(t)].inner != .Table { t = p.l.boxes.items[usize(t)].parent }
    if t == layout.NONE || p.l.boxes.items[usize(t)].aux2 == 0u32 {
        paint_background(p, b, s, x, y, w, h)
        ret
    }
    let td = p.l.tables.items[usize(p.l.boxes.items[usize(t)].aux2 - 1u32)]
    let (ox, oy) = layout.abs_origin(p.l, b)
    // The box the background is placed against spans exactly its cells (the outer spacing is not part of it).
    var minx = 1000000000.0f64
    var miny = 1000000000.0f64
    var maxx = -1000000000.0f64
    var maxy = -1000000000.0f64
    var pass = 0usize
    while pass < 2usize {
        var ci = 0usize
        while ci < td.cells.len {
            let info = td.cells.items[ci]
            ci += 1usize
            let rb = td.row_box[info.row]
            var mine = rb == b
            if !mine && rb != layout.NONE && p.l.boxes.items[usize(rb)].parent == b { mine = true }
            if !mine { continue }
            let (cx, cy) = layout.abs_origin(p.l, info.box)
            let cb = &p.l.boxes.items[usize(info.box)]
            if pass == 0usize {
                minx = minf(minx, cx)
                miny = minf(miny, cy)
                maxx = maxf(maxx, cx + cb.w)
                maxy = maxf(maxy, cy + cb.h)
            } else {
                save(p)
                emit(p, scene.Command { Clip: scene.Clip { Rect: grect(x + cx - ox, y + cy - oy, cb.w, cb.h) } })
                paint_background(p, b, s, x + minx - ox, y + miny - oy, maxx - minx, maxy - miny)
                restore(p)
            }
        }
        pass += 1usize
    }
}

// --- Text and inline content.

fn font_metrics_of(p: *Painter, s: *const style.Style) -> layout.FontMetrics {
    ret p.l.measure.metrics(p.l.measure.ctx, s)
}

// The text decoration lines in force for a run: the nearest ancestor up to the block container that sets any.
fn decoration_in_force(p: *Painter, text_box: u32) -> (u8, u32, style.DecorationStyle) {
    var cur = text_box
    while cur != layout.NONE {
        let cb = &p.l.boxes.items[usize(cur)]
        let cs = layout.st(p.l, cb.style)
        if cs.decoration_line != 0u8 {
            var c = cs.decoration_color
            if cs.decoration_current { c = cs.color }
            ret (cs.decoration_line, c, cs.decoration_style)
        }
        // Decorations propagate from a block container to its in-flow block descendants; floats, absolutely positioned boxes and
        // atomic inlines (inline-block, inline-table, replaced) start afresh.
        if cb.inner != .Text {
            if cs.floating != .None || cs.position == .Absolute || cs.position == .Fixed { break }
            if cb.inline_level && cb.inner != .Flow { break }
        }
        cur = cb.parent
    }
    ret (0u8, 0u32, .Solid)
}

fn paint_decoration_line(p: *Painter, x: f64, y: f64, w: f64, t: f64, c: u32, how: style.DecorationStyle) {
    if how == .Double {
        fill(p, x, y, w, t, c)
        fill(p, x, y + 2.0f64 * t, w, t, c)
    } else if how == .Dotted {
        dashed_run(p, x, y, w, t, true, true, c)
    } else if how == .Dashed {
        dashed_run(p, x, y, w, t, true, false, c)
    } else {
        fill(p, x, y, w, t, c)
    }
}

// Text with `letter-spacing` / `word-spacing`: one character at a time, each followed by the extra space (no kerning or joining).
fn paint_spaced(p: *Painter, ts: *const style.Style, text: str, x: f64, y: f64) {
    let env = p.env
    var cx = x
    var i = 0usize
    while i < text.len {
        var j = i + 1usize
        while j < text.len && (text[j] & 192u8) == 128u8 { j += 1usize }
        let ch = text[i..j]
        let cl = env.text(env.ctx, ts, ch)
        if mem.address_of(cl) != 0usize {
            emit(p, scene.Command { Text: scene.DrawText { layout: cl, origin: geo.Point { x: f32(cx), y: f32(y) }, brush: text_brush(ts.color) } })
        }
        cx += p.l.measure.width(p.l.measure.ctx, ts, ch)
        cx += ts.letter_spacing
        if text[i] == 32u8 { cx += ts.word_spacing }
        i = j
    }
}

fn paint_text_run(p: *Painter, text_box: u32, text: str, x: f64, y: f64, w: f64) {
    paint_text_run_color(p, text_box, zero, text, x, y, w)
}

// As `paint_text_run`, with `sty` (when not null) naming the brush colour: `::first-line` colours the block's first line.
// Only the colour is taken from it - the metrics stay the box's, so line breaking is untouched.
fn paint_text_run_color(p: *Painter, text_box: u32, sty: *const style.Style, text: str, x: f64, y: f64, w: f64) {
    let box_style = layout.st(p.l, p.l.boxes.items[usize(text_box)].style)
    var ink = box_style.color
    if mem.address_of(sty) != 0usize { ink = sty.color }
    if box_style.visibility != .Visible { ret }
    if text.len > 0usize {
        let env = p.env
        let lay = env.text(env.ctx, box_style, text)
        let ts0 = box_style
        if mem.address_of(lay) != 0usize {
            if ts0.writing_mode != .HorizontalTb {
                // Vertical text is set sideways: the run is turned a quarter clockwise about its top-right corner.
                save(p)
                emit(p, scene.Command { Transform: geo.Transform { m00: 0.0f32, m01: -1.0f32, m02: f32(snap(x + w)), m10: 1.0f32, m11: 0.0f32, m12: f32(snap(y)) } })
                emit(p, scene.Command { Text: scene.DrawText { layout: lay, origin: geo.Point { x: 0.0f32, y: 0.0f32 }, brush: text_brush(ink) } })
                restore(p)
            } else if ts0.letter_spacing != 0.0f64 || ts0.word_spacing != 0.0f64 {
                paint_spaced(p, ts0, text, x, y)
            } else {
                emit(p, scene.Command { Text: scene.DrawText { layout: lay, origin: geo.Point { x: f32(snap(x)), y: f32(snap(y)) }, brush: text_brush(ink) } })
            }
        }
    }
    let ts = box_style
    let (bits, col, how) = decoration_in_force(p, text_box)
    if bits != 0u8 {
        let fm = font_metrics_of(p, ts)
        let t = maxf(1.0f64, ts.font_size / 16.0f64)
        let baseline = y + fm.ascent
        if (bits & style.DECORATION_UNDERLINE) != 0u8 { paint_decoration_line(p, x, baseline + t, w, t, col, how) }
        if (bits & style.DECORATION_OVERLINE) != 0u8 { paint_decoration_line(p, x, y, w, t, col, how) }
        if (bits & style.DECORATION_LINE_THROUGH) != 0u8 { paint_decoration_line(p, x, baseline - fm.x_height / 2.0f64 - t / 2.0f64, w, t, col, how) }
    }
}

// A list marker: the classic bullets are drawn as shapes, numbers as text.
fn paint_marker(p: *Painter, mb: u32, text: str, x: f64, y: f64, w: f64) {
    let ms = layout.st(p.l, p.l.boxes.items[usize(mb)].style)
    if ms.visibility != .Visible { ret }
    let fm = font_metrics_of(p, ms)
    // `list-style-image` replaces the marker's glyph (and wins over `list-style-type: none`) when the image loads.
    let img_low = cv.lower(p.a, cv.trim_ws(ms.list_style_image))
    if img_low.len > 0usize && !str.eq(img_low, "none") {
        let layer = parse_layer_image(p, ms.list_style_image)
        if layer.kind == 4u8 {
            let env = p.env
            let tex = env.url_image(env.ctx, layer.body)
            if tex.found && tex.width > 0.0f32 && tex.height > 0.0f32 {
                let iw = f64(tex.width)
                let ih = f64(tex.height)
                emit(p, scene.Command { Image: scene.DrawImage { texture: tex.texture, source: geo.rect(0.0f32, 0.0f32, tex.width, tex.height), destination: grect(x + w - iw, y + fm.ascent - ih, iw, ih), opacity: 1.0f32 } })
                ret
            }
        }
    }
    let kind = cv.lower(p.a, ms.list_style_type)
    if str.eq(kind, "none") { ret }
    if str.eq(kind, "disc") || str.eq(kind, "circle") || str.eq(kind, "square") {
        let size = maxf(3.0f64, ms.font_size * 0.35f64)
        let mx = x + (w - size) / 2.0f64 - ms.font_size * 0.1f64
        let my = y + fm.ascent - fm.x_height / 2.0f64 - size / 2.0f64
        if str.eq(kind, "square") {
            fill(p, mx, my, size, size, ms.color)
        } else {
            let r = f32(size / 2.0f64)
            let rr = geo.RRect { rect: grect(mx, my, size, size), top_left: geo.Radius { x: r, y: r }, top_right: geo.Radius { x: r, y: r }, bottom_right: geo.Radius { x: r, y: r }, bottom_left: geo.Radius { x: r, y: r } }
            if str.eq(kind, "disc") {
                emit(p, scene.Command { FillPath: scene.FillPath { path: rrect_path(p.a, rr), brush: solid(ms.color) } })
            } else {
                emit(p, scene.Command { StrokePath: scene.StrokePath { path: rrect_path(p.a, rr), brush: solid(ms.color), stroke: pt.Stroke { width: 1.0f32, cap: .Butt, join: .Miter, miter_limit: 4.0f32 } } })
            }
        }
        ret
    }
    paint_text_run(p, mb, text, x, y, w)
}

fn paint_inline_decor(p: *Painter, ob: u32, fr: layout.Frag, cx: f64, cy: f64) {
    let s = layout.st(p.l, p.l.boxes.items[usize(ob)].style)
    if s.visibility != .Visible { ret }
    let x = cx + fr.x
    let y = cy + fr.y
    fill(p, x, y, fr.w, fr.h, s.background_color)
    var bt = 0.0f64
    var bbm = 0.0f64
    var bl = 0.0f64
    var br = 0.0f64
    if has_border(s, 0usize) { bt = s.border_width[0usize] }
    if has_border(s, 2usize) { bbm = s.border_width[2usize] }
    if fr.first && has_border(s, 3usize) { bl = s.border_width[3usize] }
    if fr.last && has_border(s, 1usize) { br = s.border_width[1usize] }
    if bt > 0.0f64 { fill(p, x, y, fr.w, bt, border_color_of(s, 0usize)) }
    if bbm > 0.0f64 { fill(p, x, y + fr.h - bbm, fr.w, bbm, border_color_of(s, 2usize)) }
    if bl > 0.0f64 { fill(p, x, y + bt, bl, fr.h - bt - bbm, border_color_of(s, 3usize)) }
    if br > 0.0f64 { fill(p, x + fr.w - br, y + bt, br, fr.h - bt - bbm, border_color_of(s, 1usize)) }
}

// A text fragment of a line that ends with an ellipsis (text-overflow or a clamped line): the text is cut at a character where
// the ellipsis still fits in the box's content width, the ellipsis follows it, later fragments are dropped.
fn paint_ellipsized(p: *Painter, owner: u32, bb: *const layout.Box, ln: layout.Line, fr: layout.Frag, cx: f64, cy: f64, last_content: bool) {
    // The character, its font and its colour come from the content the line ends with; a clamp container only names a
    // `block-ellipsis` string of its own.
    let ts = layout.st(p.l, bb.style)
    let dot_owner = owner
    let env = p.env
    let content_w = bb.w - bb.border[1usize] - bb.border[3usize] - bb.padding[1usize] - bb.padding[3usize]
    var dots: str = "\xe2\x80\xa6"
    if ln.clamp {
        let cs = layout.bstyle(p.l, ln.ell_box)
        // A string replaces the "…"; the empty string is a block ellipsis that draws nothing.
        if layout.clamp_ellipsis_kind(cs) == 1u8 { dots = layout.clamp_ellipsis_text(cs) }
    } else {
        let (custom_dots, has_custom) = geom.extra_of(ts, "x-text-overflow-string")
        if has_custom { dots = custom_dots }
    }
    // Its baseline is the line's, whatever the font of the text it replaces.
    let dots_y = cy + ln.baseline - font_metrics_of(p, ts).ascent
    let dl = env.text(env.ctx, ts, dots)
    var ew = 0.0f64
    if mem.address_of(dl) != 0usize { ew = p.l.measure.width(p.l.measure.ctx, ts, dots) }
    // Where the line's content ends: past the fragments that reach furthest (inline box edges after the text count too).
    // `paint_lines` says which text or atomic fragment is the last content on the line.
    var tail_end = fr.x + fr.w
    var li2 = 0usize
    while li2 < usize(ln.frag_count) {
        let of = p.l.frags.items[usize(ln.frag_first) + li2]
        li2 += 1usize
        if (of.kind == .Segment || of.kind == .Text) && of.x + of.w > tail_end { tail_end = of.x + of.w }
    }
    let is_last = last_content
    if fr.x >= content_w - ew && !is_last { ret }
    if !is_last && fr.x + fr.w + ew <= content_w + 0.01f64 {
        paint_text_run(p, fr.box, fr.text, cx + fr.x, cy + fr.y, fr.w)
        ret
    }
    if !is_last { ret }
    if tail_end + ew <= content_w + 0.01f64 {
        paint_text_run(p, fr.box, fr.text, cx + fr.x, cy + fr.y, fr.w)
        paint_text_run(p, dot_owner, dots, cx + tail_end, dots_y, ew)
        ret
    }
    // A block ellipsis can itself overflow the line: the line's `text-overflow` then applies to it too, so it is cut
    // and ended with "…". A `text-overflow: <string>` that overflows is clipped after the text instead.
    if ew > content_w - fr.x + 0.01f64 && ts.text_overflow == .Ellipsis && ln.clamp {
        let mark: str = "\xe2\x80\xa6"
        let mw = p.l.measure.width(p.l.measure.ctx, ts, mark)
        var dc = dots.len
        var fit = false
        var dw = 0.0f64
        while dc > 0usize {
            dc -= 1usize
            while dc > 0usize && (dots[dc] & 192u8) == 128u8 { dc -= 1usize }
            let w = p.l.measure.width(p.l.measure.ctx, ts, dots[0usize..dc])
            if w + mw <= content_w - fr.x + 0.01f64 {
                let (joined, je) = str.concat(p.a, dots[0usize..dc], mark)
                if je == ok {
                    dots = joined
                    ew = w + mw
                    fit = true
                }
                break
            }
        }
        if !fit && dots.len > 1usize {
            dots = mark
            ew = mw
        }
    }
    // Cut at the longest prefix that leaves room.
    var cut = fr.text.len
    var width_left = content_w - ew - fr.x
    if width_left < -0.01f64 { width_left = content_w - fr.x }
    while cut > 0usize {
        // Back up to a character boundary.
        cut -= 1usize
        while cut > 0usize && (fr.text[cut] & 192u8) == 128u8 { cut -= 1usize }
        let pre = fr.text[0usize..cut]
        let pl = env.text(env.ctx, layout.st(p.l, p.l.boxes.items[usize(fr.box)].style), pre)
        if mem.address_of(pl) != 0usize && f64(pl.bounds.width) <= width_left + 0.01f64 {
            var shown = pre
            var shown_w = f64(pl.bounds.width)
            // The ellipsis goes after the last break opportunity that fits: a word cut in the middle is dropped whole.
            // A clamped line can only end where a soft wrap opportunity allows, and one that offers none at all
            // (`white-space: pre`, `nowrap`) keeps nothing before the ellipsis.
            var mode = 2u8
            if ln.clamp { mode = clamp_break_mode(layout.st(p.l, p.l.boxes.items[usize(fr.box)].style)) }
            if ln.clamp && mode == 0u8 {
                shown = ""
                shown_w = 0.0f64
            } else if cut < fr.text.len && fr.text[cut] != 32u8 && cut > 0usize && fr.text[cut - 1usize] != 32u8 && !(ln.clamp && mode == 1u8) {
                var sp = cut
                while sp > 0usize && fr.text[sp - 1usize] != 32u8 { sp -= 1usize }
                var e = sp
                while e > 0usize && fr.text[e - 1usize] == 32u8 { e -= 1usize }
                if e > 0usize {
                    let w2 = env.text(env.ctx, layout.st(p.l, p.l.boxes.items[usize(fr.box)].style), fr.text[0usize..e])
                    if mem.address_of(w2) != 0usize {
                        shown = fr.text[0usize..e]
                        shown_w = f64(w2.bounds.width)
                    }
                } else if ln.clamp {
                    shown = ""
                    shown_w = 0.0f64
                }
            }
            paint_text_run(p, fr.box, shown, cx + fr.x, cy + fr.y, shown_w)
            paint_text_run(p, dot_owner, dots, cx + fr.x + shown_w, dots_y, ew)
            ret
        }
    }
    paint_text_run(p, dot_owner, dots, cx + fr.x, dots_y, ew)
}

// How a clamped line may end: 0 nowhere (no soft wrap opportunity in an unbreakable run), 1 at any character
// (`break-all`, `overflow-wrap: anywhere`), 2 at a space. `white-space: pre` and `nowrap` come first: they allow no wrap
// at all, so `break-all` cannot put a character before the ellipsis of a clamped line.
fn clamp_break_mode(s: *const style.Style) -> u8 {
    if s.white_space == .Pre || s.white_space == .Nowrap { ret 0u8 }
    if s.word_break == .BreakAll || s.overflow_wrap == .Anywhere { ret 1u8 }
    ret 2u8
}

// An atomic inline cannot be cut like text. When it is the final content on a
// clamped line, keep it and put the block ellipsis after it (or at the content
// edge when the atomic itself reaches that edge).
fn paint_atomic_ellipsis(p: *Painter, owner: u32, bb: *const layout.Box, ln: layout.Line, fr: layout.Frag, cx: f64, cy: f64) {
    let ts = layout.st(p.l, bb.style)
    var dots: str = "\xe2\x80\xa6"
    if ln.clamp {
        let cs = layout.bstyle(p.l, ln.ell_box)
        // A string replaces the "…"; the empty string is a block ellipsis that draws nothing.
        if layout.clamp_ellipsis_kind(cs) == 1u8 { dots = layout.clamp_ellipsis_text(cs) }
    } else {
        let (custom_dots, has_custom) = geom.extra_of(ts, "x-text-overflow-string")
        if has_custom { dots = custom_dots }
    }
    let dl = p.env.text(p.env.ctx, ts, dots)
    var ew = 0.0f64
    if mem.address_of(dl) != 0usize { ew = p.l.measure.width(p.l.measure.ctx, ts, dots) }
    let content_w = bb.w - bb.border[1usize] - bb.border[3usize] - bb.padding[1usize] - bb.padding[3usize]
    var dots_x = fr.x + fr.w
    if dots_x + ew > content_w { dots_x = content_w - ew }
    if dots_x < 0.0f64 { dots_x = 0.0f64 }
    let dots_y = cy + ln.baseline - font_metrics_of(p, ts).ascent
    paint_text_run(p, owner, dots, cx + dots_x, dots_y, ew)
}

// The lines of block container `b`, whose border box is at (ax, ay).
fn paint_lines(p: *Painter, b: u32, ax: f64, ay: f64) {
    let bb = &p.l.boxes.items[usize(b)]
    if bb.line_count == 0u32 { ret }
    let cx = ax + bb.border[3usize] + bb.padding[3usize]
    let cy = ay + bb.border[0usize] + bb.padding[0usize]
    // `::first-line`: the block's first line takes the pseudo-element's colour. Only the colour, so the metrics and the
    // line breaking stay the box's; that covers colour-only cases like `quotes-first-line`.
    var first_line: *const style.Style = zero
    let fln = layout.st(p.l, bb.style)
    if mem.address_of(fln.pseudo[4usize]) != 0usize { first_line = fln.pseudo[4usize] }
    var li = 0usize
    while li < usize(bb.line_count) {
        let ln = p.l.lines.items[usize(bb.line_first) + li]
        li += 1usize
        if p.moved == 0usize && (cy + ln.y > p.vy + p.vh + 2.0f64 || cy + ln.y + ln.h < p.vy - 2.0f64) { continue }
        // Inline box backgrounds first, outer boxes under inner ones (inner boxes close first, so run backwards).
        var fi = usize(ln.frag_count)
        while fi > 0usize {
            fi -= 1usize
            let fr = p.l.frags.items[usize(ln.frag_first) + fi]
            if fr.kind == .Segment { paint_inline_decor(p, fr.box, fr, cx, cy) }
        }
        // A line can end with a Segment for inline padding or borders. Find
        // the actual final text/atomic content before choosing where to add
        // its ellipsis.
        var last_content = usize(ln.frag_count)
        var ci = 0usize
        while ci < usize(ln.frag_count) {
            let cfr = p.l.frags.items[usize(ln.frag_first) + ci]
            if cfr.kind == .Text || cfr.kind == .Atomic { last_content = ci }
            ci += 1usize
        }
        fi = 0usize
        while fi < usize(ln.frag_count) {
            let fr = p.l.frags.items[usize(ln.frag_first) + fi]
            let is_last_content = fi == last_content
            fi += 1usize
            if fr.kind == .Text {
                if ln.overflow_ellipsis {
                    paint_ellipsized(p, b, bb, ln, fr, cx, cy, is_last_content)
                } else {
                    var fl_sty: *const style.Style = zero
                    if li == 1usize { fl_sty = first_line }
                    paint_text_run_color(p, fr.box, fl_sty, fr.text, cx + fr.x, cy + fr.y, fr.w)
                }
            } else if fr.kind == .Marker {
                paint_marker(p, fr.box, fr.text, cx + fr.x, cy + fr.y, fr.w)
            } else if fr.kind == .Atomic {
                let ab = &p.l.boxes.items[usize(fr.box)]
                paint_atomic(p, fr.box, ax + ab.x, ay + ab.y)
                if ln.overflow_ellipsis && is_last_content { paint_atomic_ellipsis(p, b, bb, ln, fr, cx, cy) }
            }
        }
    }
}

// --- Replaced content.

fn paint_replaced(p: *Painter, b: u32, x: f64, y: f64) {
    let node = p.l.boxes.items[usize(b)].node
    if node == layout.NONE { ret }
    let env = p.env
    let img = env.image(env.ctx, node)
    if !img.found || img.width <= 0.0f32 || img.height <= 0.0f32 { ret }
    let bb = &p.l.boxes.items[usize(b)]
    let s = layout.st(p.l, bb.style)
    if s.visibility != .Visible { ret }
    let cx = x + bb.border[3usize] + bb.padding[3usize]
    let cy = y + bb.border[0usize] + bb.padding[0usize]
    let cw = maxf(0.0f64, bb.w - bb.border[1usize] - bb.border[3usize] - bb.padding[1usize] - bb.padding[3usize])
    let ch = maxf(0.0f64, bb.h - bb.border[0usize] - bb.border[2usize] - bb.padding[0usize] - bb.padding[2usize])
    if cw <= 0.0f64 || ch <= 0.0f64 { ret }
    let iw = f64(img.width)
    let ih = f64(img.height)
    let fit = first_token(p.a, s, "object-fit")
    var dw = cw
    var dh = ch
    if str.eq(fit, "contain") || str.eq(fit, "scale-down") {
        var k = minf(cw / iw, ch / ih)
        if str.eq(fit, "scale-down") && k > 1.0f64 { k = 1.0f64 }
        dw = iw * k
        dh = ih * k
    } else if str.eq(fit, "cover") {
        let k2 = maxf(cw / iw, ch / ih)
        dw = iw * k2
        dh = ih * k2
    } else if str.eq(fit, "none") {
        dw = iw
        dh = ih
    }
    // object-position defaults to the centre.
    var fx = 0.5f64
    var fy = 0.5f64
    let (pos, has_pos) = geom.extra_of(s, "object-position")
    if has_pos {
        let (px, py) = cv.parse_transform_origin(p.a, pos)
        fx = px
        fy = py
    }
    let dx = cx + (cw - dw) * fx
    let dy = cy + (ch - dh) * fy
    save(p)
    emit(p, scene.Command { Clip: scene.Clip { Rect: grect(cx, cy, cw, ch) } })
    draw_ref(p, img, dx, dy, dw, dh)
    restore(p)
}

// --- Extents, clips and culling.

fn is_plain_inline(l: *const layout.Layout, b: u32) -> bool {
    let bb = &l.boxes.items[usize(b)]
    ret bb.inline_level && bb.inner == .Flow
}

fn clips_overflow(s: *const style.Style) -> bool { ret s.overflow_x != .Visible || s.overflow_y != .Visible }

// The union of a box's border box, its lines and its descendants' extents, in its own border-box coordinates
// (`ext[4b..4b+4]` = x0, y0, x1, y1). A clipping box bounds its content.
fn compute_ext(p: *Painter, b: u32) {
    let bb = &p.l.boxes.items[usize(b)]
    var x0 = 0.0f64
    var y0 = 0.0f64
    var x1 = bb.w
    var y1 = bb.h
    let s = layout.st(p.l, bb.style)
    var pad = 2.0f64
    let (sh, has_sh) = geom.extra_of(s, "box-shadow")
    if (has_sh && !str.eq(cv.lower(p.a, cv.trim_ws(sh)), "none")) || s.outline_style != .None { pad = 96.0f64 }
    let clip = clips_overflow(s) && bb.parent != layout.NONE && p.l.boxes.items[usize(bb.parent)].parent != layout.NONE
    var kid = bb.first
    while kid != layout.NONE {
        compute_ext(p, kid)
        let kb = &p.l.boxes.items[usize(kid)]
        if !clip && kb.inner != .Text {
            let k = usize(kid) * 4usize
            x0 = minf(x0, kb.x + p.ext[k])
            y0 = minf(y0, kb.y + p.ext[k + 1usize])
            x1 = maxf(x1, kb.x + p.ext[k + 2usize])
            y1 = maxf(y1, kb.y + p.ext[k + 3usize])
        }
        kid = kb.next
    }
    if !clip {
        var li = 0usize
        while li < usize(bb.line_count) {
            let ln = p.l.lines.items[usize(bb.line_first) + li]
            let ox = bb.border[3usize] + bb.padding[3usize]
            let oy = bb.border[0usize] + bb.padding[0usize]
            x0 = minf(x0, ox + ln.x)
            y0 = minf(y0, oy + ln.y)
            x1 = maxf(x1, ox + ln.x + ln.w)
            y1 = maxf(y1, oy + ln.y + ln.h)
            li += 1usize
        }
    }
    let k2 = usize(b) * 4usize
    p.ext[k2] = x0 - pad
    p.ext[k2 + 1usize] = y0 - pad
    p.ext[k2 + 2usize] = x1 + pad
    p.ext[k2 + 3usize] = y1 + pad
}

// Whether box `b` at (ax, ay) lies wholly outside the view (not decided inside a transformed space).
fn outside_view(p: *Painter, b: u32, ax: f64, ay: f64) -> bool {
    if p.moved > 0usize { ret false }
    let k = usize(b) * 4usize
    if ax + p.ext[k + 2usize] < p.vx || ax + p.ext[k] > p.vx + p.vw { ret true }
    if ay + p.ext[k + 3usize] < p.vy || ay + p.ext[k + 1usize] > p.vy + p.vh { ret true }
    ret false
}

// Starts the clip of a box that clips its overflow (the padding box, rounded with the border radius); the root
// element's overflow belongs to the viewport and is not applied.
fn push_overflow_clip(p: *Painter, b: u32, ax: f64, ay: f64) -> bool {
    let bb = &p.l.boxes.items[usize(b)]
    let s = layout.st(p.l, bb.style)
    if !clips_overflow(s) || bb.parent == layout.NONE || p.l.boxes.items[usize(bb.parent)].parent == layout.NONE { ret false }
    if layout.overflow_propagated(p.l, b) { ret false }
    if bb.inner == .Table || bb.inner == .Row || bb.inner == .RowGroup { ret false }
    if bb.first == layout.NONE && bb.line_count == 0u32 { ret false }
    save(p)
    // `overflow: clip` and `overflow: hidden` boxes may move the clip edge by `overflow-clip-margin` from a chosen
    // visual box; a box that scrolls has a fixed clip edge (008) and on a hidden one the box cannot reach past the
    // padding box, so `border-box` makes the declaration invalid there.
    let mx = s.overflow_x != .Visible
    let my = s.overflow_y != .Visible
    let scrollable = s.overflow_x == .Scroll || s.overflow_x == .Auto || s.overflow_y == .Scroll || s.overflow_y == .Auto
    let scroller = s.overflow_x != .Clip || s.overflow_y != .Clip
    var m = 0.0f64
    var il = 0.0f64
    var it = 0.0f64
    var ir = 0.0f64
    var ib = 0.0f64
    var has_margin = false
    if (mx || my) && !scrollable {
        let (ocm, has_ocm) = geom.extra_of(s, "overflow-clip-margin")
        if has_ocm {
            var inset_kind = 1u8
            var valid = true
            let toks = cv.split_top_level_spaces(p.a, cv.lower(p.a, cv.trim_ws(ocm)))
            let ctx = style.new_context(p.a, p.l.viewport_width, p.l.viewport_height)
            var ti = 0usize
            while ti < toks.len {
                if str.eq(toks[ti], "content-box") {
                    inset_kind = 2u8
                    valid = true
                } else if str.eq(toks[ti], "border-box") {
                    if scroller { valid = false }
                    inset_kind = 0u8
                } else if str.eq(toks[ti], "padding-box") { inset_kind = 1u8 } else {
                    let (len, good) = style.parse_len(&ctx, toks[ti], s.font_size, style.A_NEGATIVE)
                    if good && len.kind == .Px { m = len.px }
                }
                ti += 1usize
            }
            if !valid {
                m = 0.0f64
                inset_kind = 1u8
            }
            if inset_kind >= 1u8 {
                il = bb.border[3usize]
                it = bb.border[0usize]
                ir = bb.border[1usize]
                ib = bb.border[2usize]
            }
            if inset_kind == 2u8 {
                il += bb.padding[3usize]
                it += bb.padding[0usize]
                ir += bb.padding[1usize]
                ib += bb.padding[2usize]
            }
            has_margin = true
        }
    }
    if has_radius(s) && mx && my {
        // A rounded clip takes the same margin, and its radii follow the enlarged box.
        if has_margin {
            emit(p, scene.Command { Clip: scene.Clip { Rounded: region_rrect(s, ax + il - m, ay + it - m, bb.w - il - ir + 2.0f64 * m, bb.h - it - ib + 2.0f64 * m, 0.0f64, 0.0f64, 0.0f64, 0.0f64) } })
        } else {
            emit(p, scene.Command { Clip: scene.Clip { Rounded: region_rrect(s, ax, ay, bb.w, bb.h, bb.border[0usize], bb.border[1usize], bb.border[2usize], bb.border[3usize]) } })
        }
    } else {
        // An axis that does not clip stays open (overflow-x: clip with overflow-y: visible).
        var cx = ax + bb.border[3usize]
        var cw = bb.w - bb.border[1usize] - bb.border[3usize]
        var cy = ay + bb.border[0usize]
        var ch = bb.h - bb.border[0usize] - bb.border[2usize]
        if has_margin {
            if mx {
                cx = ax + il - m
                cw = bb.w - il - ir + 2.0f64 * m
            }
            if my {
                cy = ay + it - m
                ch = bb.h - it - ib + 2.0f64 * m
            }
        }
        if s.overflow_x == .Visible {
            cx = -1000000.0f64
            cw = 2000000.0f64
        }
        if s.overflow_y == .Visible {
            cy = -1000000.0f64
            ch = 2000000.0f64
        }
        emit(p, scene.Command { Clip: scene.Clip { Rect: grect(cx, cy, cw, ch) } })
    }
    ret true
}

fn is_entry(p: *Painter, b: u32) -> bool {
    let bb = &p.l.boxes.items[usize(b)]
    if bb.inner == .Text || bb.inner == .Marker { ret false }
    let s = layout.st(p.l, bb.style)
    ret s.position != .Static || geom.is_stacking_context(p.a, p.l, b)
}

// --- The paint layers of CSS 2.1 Appendix E.

// Step 3: backgrounds and borders of in-flow, non-positioned block-level descendants, and their replaced content.
fn paint_block_backgrounds(p: *Painter, b: u32, ax: f64, ay: f64) {
    var kid = p.l.boxes.items[usize(b)].first
    while kid != layout.NONE {
        let kb = &p.l.boxes.items[usize(kid)]
        let nxt = kb.next
        let ks = layout.st(p.l, kb.style)
        if kb.inner != .Text && kb.inner != .Marker && !kb.inline_level && ks.floating == .None && !is_entry(p, kid) {
            let cx = ax + kb.x
            let cy = ay + kb.y
            if !outside_view(p, kid, cx, cy) {
                paint_decor(p, kid, cx, cy)
                if kb.inner == .Replaced { paint_replaced(p, kid, cx, cy) }
                let clip = push_overflow_clip(p, kid, cx, cy)
                paint_block_backgrounds(p, kid, cx, cy)
                if kb.inner == .Table { paint_collapsed(p, kid, cx, cy) }
                if clip { restore(p) }
            }
        }
        kid = nxt
    }
}

// Step 4: floats, each painted as if it were a stacking context of its own.
fn paint_floats(p: *Painter, b: u32, ax: f64, ay: f64) {
    var kid = p.l.boxes.items[usize(b)].first
    while kid != layout.NONE {
        let kb = &p.l.boxes.items[usize(kid)]
        let nxt = kb.next
        let ks = layout.st(p.l, kb.style)
        if kb.inner != .Text && kb.inner != .Marker && !is_entry(p, kid) {
            let cx = ax + kb.x
            let cy = ay + kb.y
            if ks.floating != .None && ks.position != .Absolute && ks.position != .Fixed {
                paint_atomic(p, kid, cx, cy)
            } else if (!kb.inline_level || is_plain_inline(p.l, kid)) && !outside_view(p, kid, cx, cy) {
                let clip = push_overflow_clip(p, kid, cx, cy)
                paint_floats(p, kid, cx, cy)
                if clip { restore(p) }
            }
        }
        kid = nxt
    }
}

// Step 5: inline content of the container and of its in-flow block descendants: lines, markers, outlines.
fn paint_inline_layer(p: *Painter, b: u32, ax: f64, ay: f64) {
    let bb = &p.l.boxes.items[usize(b)]
    var ri = 0usize
    while ri < p.l.rules.len {
        let rr = p.l.rules.items[ri]
        if rr.box == b { fill(p, ax + rr.x, ay + rr.y, rr.w, rr.h, rr.color) }
        ri += 1usize
    }
    paint_lines(p, b, ax, ay)
    var kid = bb.first
    while kid != layout.NONE {
        let kb = &p.l.boxes.items[usize(kid)]
        let nxt = kb.next
        let ks = layout.st(p.l, kb.style)
        if kb.inner == .Marker && !kb.inline_level {
            paint_marker(p, kid, kb.text, ax + kb.x, ay + kb.y, kb.w)
        } else if kb.inner != .Text && !kb.inline_level && ks.floating == .None && !is_entry(p, kid) {
            let cx = ax + kb.x
            let cy = ay + kb.y
            if !outside_view(p, kid, cx, cy) {
                let clip = push_overflow_clip(p, kid, cx, cy)
                paint_inline_layer(p, kid, cx, cy)
                if clip { restore(p) }
                paint_outline(p, layout.st(p.l, kb.style), cx, cy, kb.w, kb.h)
            }
        }
        kid = nxt
    }
}

// A float, an inline-block or a positioned box with z-index auto: its own background, then the layers inside it.
fn paint_atomic(p: *Painter, b: u32, x: f64, y: f64) {
    if outside_view(p, b, x, y) { ret }
    let bb = &p.l.boxes.items[usize(b)]
    paint_decor(p, b, x, y)
    if bb.inner == .Replaced {
        paint_replaced(p, b, x, y)
        paint_outline(p, layout.st(p.l, bb.style), x, y, bb.w, bb.h)
        ret
    }
    let clip = push_overflow_clip(p, b, x, y)
    paint_block_backgrounds(p, b, x, y)
    if bb.inner == .Table { paint_collapsed(p, b, x, y) }
    paint_floats(p, b, x, y)
    paint_inline_layer(p, b, x, y)
    if clip { restore(p) }
    paint_outline(p, layout.st(p.l, bb.style), x, y, bb.w, bb.h)
}

// --- Stacking contexts.

fn collect(p: *Painter, root: u32, out: *list.List[Entry]) {
    var kid = p.l.boxes.items[usize(root)].first
    while kid != layout.NONE {
        let kb = &p.l.boxes.items[usize(kid)]
        let nxt = kb.next
        if kb.inner != .Text && kb.inner != .Marker {
            let ks = layout.st(p.l, kb.style)
            if geom.is_stacking_context(p.a, p.l, kid) {
                var z = 0i64
                let pin = p.l.boxes.items[usize(p.l.boxes.items[usize(kid)].parent)].inner
                if !ks.z_index_auto && (ks.position != .Static || pin == .Flex || pin == .Grid) { z = ks.z_index }
                let pushed = list.push[Entry](out, Entry { box: kid, z: z, real: true })
            } else if ks.position != .Static {
                let pushed = list.push[Entry](out, Entry { box: kid, z: 0i64, real: false })
                collect(p, kid, out)
            } else {
                collect(p, kid, out)
            }
        }
        kid = nxt
    }
}

// Insertion sort by z (stable), for the small lists a context has.
fn sort_entries(items: []Entry, n: usize) {
    var i = 1usize
    while i < n {
        let e = items[i]
        var j = i
        while j > 0usize && items[j - 1usize].z > e.z {
            items[j] = items[j - 1usize]
            j -= 1usize
        }
        items[j] = e
        i += 1usize
    }
}

// The ancestor clips that apply to a positioned box: from its parent up to its containing block.
fn push_entry_clips(p: *Painter, e: u32, root: u32, rx: f64, ry: f64) -> usize {
    let (rox, roy) = layout.abs_origin(p.l, root)
    var chain: [32]u32 = zero
    var n = 0usize
    var cur = p.l.boxes.items[usize(e)].parent
    var fixed = layout.st(p.l, p.l.boxes.items[usize(e)].style).position == .Fixed
    let e_is_relative = layout.st(p.l, p.l.boxes.items[usize(e)].style).position == .Relative || layout.st(p.l, p.l.boxes.items[usize(e)].style).position == .Sticky
    while cur != layout.NONE && cur != root && n < 32usize && !fixed {
        let cs = layout.st(p.l, p.l.boxes.items[usize(cur)].style)
        // An absolutely positioned element is only clipped by its containing block (and what lies above it): a static box between
        // them is not in its chain of containing blocks. A relatively positioned one stays in its parent's flow, so every ancestor
        // that clips applies.
        if clips_overflow(cs) && (cs.position != .Static || e_is_relative) {
            chain[n] = cur
            n += 1usize
        }
        if cs.position != .Static { break }
        cur = p.l.boxes.items[usize(cur)].parent
    }
    var pushed = 0usize
    var i = n
    while i > 0usize {
        i -= 1usize
        let cb = chain[i]
        let (ox, oy) = layout.abs_origin(p.l, cb)
        if push_overflow_clip(p, cb, rx + ox - rox, ry + oy - roy) { pushed += 1usize }
    }
    ret pushed
}

// The clip rectangle (x, y, w, h) of `clip: rect(top, right, bottom, left)` for a box at (x, y) of size w x h; `auto` is the border edge.
fn clip_rect_of(p: *Painter, s: *const style.Style, x: f64, y: f64, w: f64, h: f64) -> ([4]f64, bool) {
    var out: [4]f64 = zero
    let (v, has) = geom.extra_of(s, "clip")
    if !has { ret (out, false) }
    let t = cv.lower(p.a, cv.trim_ws(v))
    if !str.starts_with(t, "rect(") || t[t.len - 1usize] != 41u8 { ret (out, false) }
    let inner = t[5usize..t.len - 1usize]
    // Commas and spaces both separate the four values.
    let (spaced, spe) = str.replace(p.a, inner, ",", " ")
    if spe != ok { ret (out, false) }
    let parts = cv.split_top_level_spaces(p.a, spaced)
    if parts.len != 4usize { ret (out, false) }
    let ctx = style.new_context(p.a, p.l.viewport_width, p.l.viewport_height)
    var vals: [4]f64 = zero
    var i = 0usize
    while i < 4usize {
        if str.eq(parts[i], "auto") {
            if i == 0usize { vals[i] = 0.0f64 } else if i == 1usize { vals[i] = w } else if i == 2usize { vals[i] = h } else { vals[i] = 0.0f64 }
        } else {
            let (len, good) = style.parse_len(&ctx, parts[i], s.font_size, style.A_NEGATIVE)
            if !good || len.kind != .Px { ret (out, false) }
            vals[i] = len.px
        }
        i += 1usize
    }
    out[0usize] = x + vals[3usize]
    out[1usize] = y + vals[0usize]
    out[2usize] = maxf(0.0f64, vals[1usize] - vals[3usize])
    out[3usize] = maxf(0.0f64, vals[2usize] - vals[0usize])
    ret (out, true)
}

fn paint_entry(p: *Painter, en: Entry, root: u32, rx: f64, ry: f64) {
    let (rox, roy) = layout.abs_origin(p.l, root)
    let (eox, eoy) = layout.abs_origin(p.l, en.box)
    var ex = rx + eox - rox
    var ey = ry + eoy - roy
    let eb = &p.l.boxes.items[usize(en.box)]
    let es = layout.st(p.l, eb.style)
    if es.position == .Fixed && p.moved == 0usize {
        ex += p.scroll_x
        ey += p.scroll_y
    }
    if es.visibility != .Visible && !en.real && eb.first == layout.NONE { ret }
    if outside_view(p, en.box, ex, ey) { ret }
    var clips = push_entry_clips(p, en.box, root, rx, ry)
    // The deprecated `clip: rect(...)` of an absolutely positioned box clips the box and its descendants.
    if es.position == .Absolute || es.position == .Fixed {
        let (cr, has_clip) = clip_rect_of(p, es, ex, ey, eb.w, eb.h)
        if has_clip {
            save(p)
            emit(p, scene.Command { Clip: scene.Clip { Rect: grect(cr[0usize], cr[1usize], cr[2usize], cr[3usize]) } })
            clips += 1usize
        }
    }
    if !en.real {
        paint_atomic(p, en.box, ex, ey)
    } else {
        let (m, has_t) = geom.box_transform(p.a, p.l, en.box)
        if es.opacity < 1.0f64 {
            // The layer covers the subtree's extent, kept to the view when untransformed.
            let k = usize(en.box) * 4usize
            var lx = ex + p.ext[k]
            var ly = ey + p.ext[k + 1usize]
            var lw = p.ext[k + 2usize] - p.ext[k]
            var lh = p.ext[k + 3usize] - p.ext[k + 1usize]
            if has_t || p.moved > 0usize {
                lx = -100000.0f64
                ly = -100000.0f64
                lw = 200000.0f64
                lh = 200000.0f64
            } else {
                let x0 = maxf(lx, p.vx)
                let y0 = maxf(ly, p.vy)
                let x1 = minf(lx + lw, p.vx + p.vw)
                let y1 = minf(ly + lh, p.vy + p.vh)
                lx = x0
                ly = y0
                lw = maxf(0.0f64, x1 - x0)
                lh = maxf(0.0f64, y1 - y0)
            }
            emit(p, scene.Command { OpacityLayer: scene.OpacityLayer { bounds: grect(lx, ly, lw, lh), opacity: f32(es.opacity) } })
        } else {
            save(p)
        }
        if has_t {
            let t = geo.Transform { m00: f32(m[0usize]), m01: f32(m[2usize]), m02: f32(m[4usize] + ex), m10: f32(m[1usize]), m11: f32(m[3usize]), m12: f32(m[5usize] + ey) }
            emit(p, scene.Command { Transform: t })
            p.moved += 1usize
            paint_context(p, en.box, 0.0f64, 0.0f64)
            p.moved -= 1usize
        } else {
            paint_context(p, en.box, ex, ey)
        }
        restore(p)
    }
    var i = 0usize
    while i < clips {
        restore(p)
        i += 1usize
    }
}

// Paints stacking context `root` with its border box at (x, y): its own decor, negative layers, the normal-flow
// layers, then the z-index 0 and positive ones.
fn paint_context(p: *Painter, root: u32, x: f64, y: f64) {
    let (lm, le) = list.init[Entry](p.a, 16usize)
    if le != ok {
        p.status = le
        ret
    }
    var entries = lm
    collect(p, root, &entries)
    sort_entries(entries.items, entries.len)
    let rb = &p.l.boxes.items[usize(root)]
    if rb.parent != layout.NONE { paint_decor(p, root, x, y) }
    let clip = push_overflow_clip(p, root, x, y)
    var i = 0usize
    while i < entries.len {
        if entries.items[i].z < 0i64 { paint_entry(p, entries.items[i], root, x, y) }
        i += 1usize
    }
    if rb.inner == .Replaced { paint_replaced(p, root, x, y) }
    paint_block_backgrounds(p, root, x, y)
    if rb.inner == .Table { paint_collapsed(p, root, x, y) }
    paint_floats(p, root, x, y)
    paint_inline_layer(p, root, x, y)
    i = 0usize
    while i < entries.len {
        if entries.items[i].z >= 0i64 { paint_entry(p, entries.items[i], root, x, y) }
        i += 1usize
    }
    if clip { restore(p) }
    if rb.parent != layout.NONE { paint_outline(p, layout.st(p.l, rb.style), x, y, rb.w, rb.h) }
}

// The canvas background: the root element's, else the body's, over the whole view.
fn paint_canvas(p: *Painter) {
    let vp = p.l.root
    let html_box = p.l.boxes.items[usize(vp)].first
    if html_box == layout.NONE { ret }
    let hs = layout.st(p.l, p.l.boxes.items[usize(html_box)].style)
    var c = hs.background_color
    if alpha_of(c) == 0u32 {
        var kid = p.l.boxes.items[usize(html_box)].first
        while kid != layout.NONE {
            let kb = &p.l.boxes.items[usize(kid)]
            if kb.node != layout.NONE && str.eq(p.l.d.nodes[usize(kb.node)].name, "body") {
                c = layout.st(p.l, kb.style).background_color
                break
            }
            kid = kb.next
        }
    }
    // Nothing specified: the page sits on white.
    if alpha_of(c) == 0u32 { c = 4294967295u32 }
    fill(p, p.vx, p.vy, p.vw, p.vh, c)
}

// Paints `view` (document coordinates) of the layout into `b`. `scroll_x`, `scroll_y` is where fixed boxes sit.
fn paint(a: *mem.Arena, l: *const layout.Layout, env: PaintEnv, b: *scene.Builder, view: geo.Rect, scroll_x: f64, scroll_y: f64) -> err {
    if l.root == layout.NONE { ret ok }
    let (ext, ee) = mem.alloc[f64](a, l.boxes.len * 4usize + 4usize)
    if ee != ok { ret ee }
    var p = Painter { l: l, a: a, env: env, b: b, vx: f64(view.x), vy: f64(view.y), vw: f64(view.width), vh: f64(view.height), scroll_x: scroll_x, scroll_y: scroll_y, ext: ext, status: ok, moved: 0usize }
    compute_ext(&p, l.root)
    save(&p)
    emit(&p, scene.Command { Transform: geo.transform_translate(0.0f32 - view.x, 0.0f32 - view.y) })
    paint_canvas(&p)
    paint_context(&p, l.root, 0.0f64, 0.0f64)
    restore(&p)
    ret p.status
}

// --- Background layers: gradients and images with position, size, repeat, origin and clip (CSS Backgrounds 3).

type Stp = struct { off: f64, color: u32, has: bool }

fn lerpf(a: f64, b: f64, t: f64) -> f64 { ret a + (b - a) * t }

fn absf(x: f64) -> f64 {
    if x < 0.0f64 { ret -x }
    ret x
}

// Premultiplied interpolation of two ARGB colours in sRGB space.
fn mix_argb(c0: u32, c1: u32, t: f64) -> u32 {
    let a0 = f64((c0 >> 24u32) & 255u32) / 255.0f64
    let a1 = f64((c1 >> 24u32) & 255u32) / 255.0f64
    let a = lerpf(a0, a1, t)
    if a <= 0.0f64 { ret 0u32 }
    let r = lerpf(f64((c0 >> 16u32) & 255u32) * a0, f64((c1 >> 16u32) & 255u32) * a1, t) / a
    let g = lerpf(f64((c0 >> 8u32) & 255u32) * a0, f64((c1 >> 8u32) & 255u32) * a1, t) / a
    let b = lerpf(f64(c0 & 255u32) * a0, f64(c1 & 255u32) * a1, t) / a
    ret (u32(a * 255.0f64 + 0.5f64) << 24u32) | (clamp255(r) << 16u32) | (clamp255(g) << 8u32) | clamp255(b)
}

fn clamp255(v: f64) -> u32 {
    if v <= 0.0f64 { ret 0u32 }
    if v >= 255.0f64 { ret 255u32 }
    ret u32(v + 0.5f64)
}

fn is_len_text(t: str) -> bool {
    if t.len == 0usize { ret false }
    let c = t[0usize]
    ret (c >= 48u8 && c <= 57u8) || c == 46u8 || c == 43u8 || c == 45u8 || str.starts_with(t, "calc(") || str.starts_with(t, "min(") || str.starts_with(t, "max(") || str.starts_with(t, "clamp(")
}

fn parse_color_text(p: *Painter, tok: str, current: u32) -> (u32, bool) {
    let low = cv.lower(p.a, cv.trim_ws(tok))
    if str.eq(low, "currentcolor") { ret (current, true) }
    if str.eq(low, "transparent") { ret (0u32, true) }
    if str.starts_with(low, "color-mix(") {
        let (mixed, mixed_ok) = cv.parse_color_mix(p.a, tok, true, current)
        ret (mixed, mixed_ok)
    }
    if str.starts_with(low, "contrast-color(") {
        let (contrast, contrast_ok) = cv.parse_contrast_color(p.a, tok, true, current)
        ret (contrast, contrast_ok)
    }
    let (col, good) = cv.parse_color(p.a, tok)
    ret (col, good)
}

// The stops in `args[from..]` ("<color> [<position>{1,2}]" and bare hints), positions as fractions of `line` pixels.
fn parse_stops(p: *Painter, s: *const style.Style, args: []const str, from: usize, line: f64) -> ([]Stp, usize) {
    let (made, e) = list.init[Stp](p.a, args.len * 2usize + 4usize)
    if e != ok { ret (zero, 0usize) }
    var out = made
    let ctx = style.new_context(p.a, p.l.viewport_width, p.l.viewport_height)
    var i = from
    while i < args.len {
        let toks = cv.split_top_level_spaces(p.a, args[i])
        i += 1usize
        if toks.len == 0usize { continue }
        if toks.len == 1usize && is_len_text(toks[0usize]) { continue }
        var color = s.color
        var good = false
        var positions: [2]f64 = zero
        var np = 0usize
        var k = 0usize
        while k < toks.len {
            let t = toks[k]
            k += 1usize
            if is_len_text(t) && !str.starts_with(cv.lower(p.a, t), "rgb") {
                let (len, lg) = style.parse_len(&ctx, t, s.font_size, style.A_PERCENT | style.A_NEGATIVE)
                if lg && np < 2usize && line > 0.0f64 {
                    positions[np] = (len.px + len.pct * line) / line
                    np += 1usize
                }
            } else {
                let (c, cg) = parse_color_text(p, t, s.color)
                if cg {
                    color = c
                    good = true
                }
            }
        }
        if !good { continue }
        let pushed = list.push[Stp](&out, Stp { off: positions[0usize], color: color, has: np > 0usize })
        if np > 1usize {
            let pushed2 = list.push[Stp](&out, Stp { off: positions[1usize], color: color, has: true })
        }
    }
    let n = out.len
    if n == 0usize { ret (out.items[0usize..0usize], 0usize) }
    // Defaults: the first at 0, the last at 1; the others spread between their defined neighbours.
    if !out.items[0usize].has {
        out.items[0usize].off = 0.0f64
        out.items[0usize].has = true
    }
    if !out.items[n - 1usize].has {
        out.items[n - 1usize].off = 1.0f64
        out.items[n - 1usize].has = true
    }
    var j = 1usize
    while j < n {
        if !out.items[j].has {
            var nxt = j
            while nxt < n && !out.items[nxt].has { nxt += 1usize }
            let lo = out.items[j - 1usize].off
            let hi = out.items[nxt].off
            var q = j
            while q < nxt {
                out.items[q].off = lerpf(lo, hi, f64(q - j + 1usize) / f64(nxt - j + 1usize))
                q += 1usize
            }
            j = nxt
        } else {
            j += 1usize
        }
    }
    // Positions never decrease.
    j = 1usize
    while j < n {
        if out.items[j].off < out.items[j - 1usize].off { out.items[j].off = out.items[j - 1usize].off }
        j += 1usize
    }
    ret (out.items[0usize..n], n)
}

// The colour of the stop list at `t`, interpolated in sRGB (hard edges resolved to the later stop).
fn color_at(stops: []const Stp, t: f64) -> u32 {
    let n = stops.len
    if t <= stops[0usize].off { ret stops[0usize].color }
    var i = 1usize
    while i < n {
        if t < stops[i].off {
            let span = stops[i].off - stops[i - 1usize].off
            if span <= 0.0f64 { ret stops[i].color }
            ret mix_argb(stops[i - 1usize].color, stops[i].color, (t - stops[i - 1usize].off) / span)
        }
        i += 1usize
    }
    ret stops[n - 1usize].color
}

// Brush stops for a gradient: sub-divided so the renderer's linear-light interpolation looks like CSS's sRGB one, cut to
// 0..1, and tiled for the repeating forms.
fn brush_stops(p: *Painter, stops: []const Stp, repeating: bool) -> []const pt.Stop {
    let n = stops.len
    if n == 0usize { ret zero }
    let (ext, ee) = list.init[Stp](p.a, n * 8usize + 8usize)
    if ee != ok { ret zero }
    var e = ext
    var first = stops[0usize].off
    var last = stops[n - 1usize].off
    if repeating && last - first > 0.0001f64 {
        let period = last - first
        var cycle = 0i64
        let lo_cycle = i64((0.0f64 - last) / period) - 1i64
        let hi_cycle = i64((1.0f64 - first) / period) + 1i64
        cycle = lo_cycle
        var count = 0usize
        while cycle <= hi_cycle && count < 64usize {
            var q = 0usize
            while q < n {
                let pushed = list.push[Stp](&e, Stp { off: stops[q].off + f64(cycle) * period, color: stops[q].color, has: true })
                q += 1usize
            }
            cycle += 1i64
            count += 1usize
        }
    } else {
        var q = 0usize
        while q < n {
            let pushed = list.push[Stp](&e, stops[q])
            q += 1usize
        }
    }
    let m = e.len
    let (outm, oe) = list.init[pt.Stop](p.a, m * 8usize + 8usize)
    if oe != ok { ret zero }
    var out = outm
    let c0 = color_at(e.items[0usize..m], 0.0f64)
    let pushed0 = list.push[pt.Stop](&out, pt.Stop { offset: 0.0f32, color: color_of(c0) })
    var i = 0usize
    while i < m {
        let off = e.items[i].off
        if off > 0.0f64 && off < 1.0f64 {
            let pushed = list.push[pt.Stop](&out, pt.Stop { offset: f32(off), color: color_of(e.items[i].color) })
        }
        if i + 1usize < m {
            let nxt = e.items[i + 1usize].off
            if nxt > off + 0.0001f64 {
                var step = 1usize
                while step < 8usize {
                    let t = off + (nxt - off) * f64(step) / 8.0f64
                    if t > 0.0f64 && t < 1.0f64 {
                        let col = mix_argb(e.items[i].color, e.items[i + 1usize].color, f64(step) / 8.0f64)
                        let pushed = list.push[pt.Stop](&out, pt.Stop { offset: f32(t), color: color_of(col) })
                    }
                    step += 1usize
                }
            }
        }
        i += 1usize
    }
    let c1 = color_at(e.items[0usize..m], 1.0f64)
    let pushed1 = list.push[pt.Stop](&out, pt.Stop { offset: 1.0f32, color: color_of(c1) })
    ret list.slice_const[pt.Stop](&out)
}

// A linear gradient over the tile rectangle: fills it.
fn fill_linear(p: *Painter, s: *const style.Style, args: []const str, repeating: bool, x: f64, y: f64, w: f64, h: f64) {
    if args.len < 2usize || w <= 0.0f64 || h <= 0.0f64 { ret }
    var dx = 0.0f64
    var dy = 1.0f64
    var from = 0usize
    let first = cv.lower(p.a, cv.trim_ws(args[0usize]))
    if str.starts_with(first, "to ") {
        var sx = 0.0f64
        var sy = 0.0f64
        let words = cv.split_top_level_spaces(p.a, first)
        var wi = 1usize
        while wi < words.len {
            if str.eq(words[wi], "left") { sx = -1.0f64 }
            if str.eq(words[wi], "right") { sx = 1.0f64 }
            if str.eq(words[wi], "top") { sy = -1.0f64 }
            if str.eq(words[wi], "bottom") { sy = 1.0f64 }
            wi += 1usize
        }
        if sx != 0.0f64 && sy != 0.0f64 {
            let vx = sx * h
            let vy = sy * w
            let norm = math.sqrt[f64](vx * vx + vy * vy)
            dx = vx / norm
            dy = vy / norm
        } else {
            dx = sx
            dy = sy
        }
        from = 1usize
    } else if is_angle_text(first) {
        let (ang, okang) = angle_arg(p, first)
        if okang {
            dx = math.sin[f64](ang)
            dy = -math.cos[f64](ang)
            from = 1usize
        }
    }
    let len = absf(w * dx) + absf(h * dy)
    if len <= 0.0f64 { ret }
    let (stps, count) = parse_stops(p, s, args, from, len)
    if count == 0usize { ret }
    let cx = x + w / 2.0f64
    let cy = y + h / 2.0f64
    let bs = brush_stops(p, stps, repeating)
    if bs.len == 0usize { ret }
    let lg = pt.LinearGradient { start: geo.Point { x: f32(cx - dx * len / 2.0f64), y: f32(cy - dy * len / 2.0f64) }, end: geo.Point { x: f32(cx + dx * len / 2.0f64), y: f32(cy + dy * len / 2.0f64) }, stops: bs }
    emit(p, scene.Command { FillRect: scene.FillRect { rect: grect(x, y, w, h), brush: pt.Brush { Linear: lg } } })
}

fn is_angle_text(t: str) -> bool {
    if t.len == 0usize { ret false }
    let c = t[0usize]
    if !((c >= 48u8 && c <= 57u8) || c == 46u8 || c == 43u8 || c == 45u8) { ret false }
    ret str.ends_with(t, "deg") || str.ends_with(t, "rad") || str.ends_with(t, "turn") || str.ends_with(t, "grad")
}

fn angle_arg(p: *Painter, t: str) -> (f64, bool) {
    let deg = cv.angle_of(p.a, t)
    ret (deg * 3.141592653589793f64 / 180.0f64, true)
}

// A radial gradient over the tile rectangle: circle or ellipse, sized by keyword or lengths, positioned by `at`.
fn fill_radial(p: *Painter, s: *const style.Style, args: []const str, repeating: bool, x: f64, y: f64, w: f64, h: f64) {
    if args.len < 2usize || w <= 0.0f64 || h <= 0.0f64 { ret }
    var circle = false
    var size_kw = "farthest-corner"
    var cx = x + w / 2.0f64
    var cy = y + h / 2.0f64
    var rx = 0.0f64
    var ry = 0.0f64
    var explicit = false
    var from = 0usize
    let ctx = style.new_context(p.a, p.l.viewport_width, p.l.viewport_height)
    let first = cv.lower(p.a, cv.trim_ws(args[0usize]))
    let first_toks = cv.split_top_level_spaces(p.a, first)
    var is_prelude = false
    var ti = 0usize
    var lens: [2]f64 = zero
    var nl = 0usize
    var at_seen = false
    var pos_toks: [4]str = zero
    var np = 0usize
    while ti < first_toks.len {
        let t = first_toks[ti]
        ti += 1usize
        if str.eq(t, "circle") {
            circle = true
            is_prelude = true
        } else if str.eq(t, "ellipse") {
            is_prelude = true
        } else if str.eq(t, "closest-side") || str.eq(t, "farthest-side") || str.eq(t, "closest-corner") || str.eq(t, "farthest-corner") {
            size_kw = t
            is_prelude = true
        } else if str.eq(t, "at") {
            at_seen = true
            is_prelude = true
        } else if at_seen {
            if np < 4usize {
                pos_toks[np] = t
                np += 1usize
            }
        } else if is_len_text(t) {
            let (len, lg) = style.parse_len(&ctx, t, s.font_size, style.A_PERCENT)
            if lg && nl < 2usize {
                lens[nl] = len.px + len.pct * w
                if len.pct != 0.0f64 && nl == 1usize { lens[nl] = len.px + len.pct * h }
                nl += 1usize
                is_prelude = true
            }
        }
    }
    if is_prelude { from = 1usize }
    if np > 0usize {
        var px = 0.5f64
        var py = 0.5f64
        var seen_x = false
        var k = 0usize
        while k < np {
            let t = pos_toks[k]
            k += 1usize
            if str.eq(t, "left") {
                px = 0.0f64
                seen_x = true
            } else if str.eq(t, "right") {
                px = 1.0f64
                seen_x = true
            } else if str.eq(t, "top") {
                py = 0.0f64
            } else if str.eq(t, "bottom") {
                py = 1.0f64
            } else if str.eq(t, "center") {
                if !seen_x { seen_x = true } else { py = 0.5f64 }
            } else {
                let (len, lg) = style.parse_len(&ctx, t, s.font_size, style.A_PERCENT | style.A_NEGATIVE)
                if lg {
                    if !seen_x {
                        px = (len.px + len.pct * w) / w
                        seen_x = true
                    } else {
                        py = (len.px + len.pct * h) / h
                    }
                }
            }
        }
        cx = x + px * w
        cy = y + py * h
    }
    if nl == 1usize {
        rx = lens[0usize]
        ry = lens[0usize]
        circle = true
        explicit = true
    } else if nl == 2usize {
        rx = lens[0usize]
        ry = lens[1usize]
        explicit = true
    }
    if !explicit {
        let left = cx - x
        let right = x + w - cx
        let top = cy - y
        let bottom = y + h - cy
        if str.eq(size_kw, "closest-side") {
            rx = minf(left, right)
            ry = minf(top, bottom)
            if circle {
                rx = minf(rx, ry)
                ry = rx
            }
        } else if str.eq(size_kw, "farthest-side") {
            rx = maxf(left, right)
            ry = maxf(top, bottom)
            if circle {
                rx = maxf(rx, ry)
                ry = rx
            }
        } else if str.eq(size_kw, "closest-corner") || str.eq(size_kw, "farthest-corner") {
            let far = str.eq(size_kw, "farthest-corner")
            var ax = minf(left, right)
            var ay = minf(top, bottom)
            if far {
                ax = maxf(left, right)
                ay = maxf(top, bottom)
            }
            if circle {
                rx = math.sqrt[f64](ax * ax + ay * ay)
                ry = rx
            } else {
                // The ellipse through the corner with the side ratios.
                if ax <= 0.0f64 || ay <= 0.0f64 {
                    rx = ax
                    ry = ay
                } else {
                    rx = ax * 1.4142135623730951f64
                    ry = ay * 1.4142135623730951f64
                }
            }
        }
    }
    if rx <= 0.0f64 || ry <= 0.0f64 { ret }
    let (stps, count) = parse_stops(p, s, args, from, rx)
    if count == 0usize { ret }
    let bs = brush_stops(p, stps, repeating)
    if bs.len == 0usize { ret }
    let rg = pt.RadialGradient { center: geo.Point { x: 0.0f32, y: 0.0f32 }, radius: 1.0f32, stops: bs }
    // Unit-circle space: the rectangle is mapped by the inverse of the ellipse's scale and offset.
    save(p)
    emit(p, scene.Command { Transform: geo.Transform { m00: f32(rx), m01: 0.0f32, m02: f32(cx), m10: 0.0f32, m11: f32(ry), m12: f32(cy) } })
    emit(p, scene.Command { FillRect: scene.FillRect { rect: grect((x - cx) / rx, (y - cy) / ry, w / rx, h / ry), brush: pt.Brush { Radial: rg } } })
    restore(p)
}

// One image layer value: "none", a gradient function or url(). Kinds: 0 none, 1 linear, 2 radial, 3 conic, 4 url.
type LayerImage = struct { kind: u8, repeating: bool, body: str }

fn parse_layer_image(p: *Painter, text: str) -> LayerImage {
    let t = cv.trim_ws(text)
    let low = cv.lower(p.a, t)
    var out = LayerImage { kind: 0u8, repeating: false, body: "" }
    if str.starts_with(low, "url(") {
        out.kind = 4u8
        var body = t[4usize..]
        if body.len > 0usize && body[body.len - 1usize] == 41u8 { body = body[0usize..body.len - 1usize] }
        body = cv.trim_ws(body)
        if body.len >= 2usize && (body[0usize] == 34u8 || body[0usize] == 39u8) { body = body[1usize..body.len - 1usize] }
        out.body = body
        ret out
    }
    var name_len = 0usize
    if str.starts_with(low, "linear-gradient(") {
        out.kind = 1u8
        name_len = 16usize
    } else if str.starts_with(low, "repeating-linear-gradient(") {
        out.kind = 1u8
        out.repeating = true
        name_len = 26usize
    } else if str.starts_with(low, "radial-gradient(") {
        out.kind = 2u8
        name_len = 16usize
    } else if str.starts_with(low, "repeating-radial-gradient(") {
        out.kind = 2u8
        out.repeating = true
        name_len = 26usize
    } else if str.starts_with(low, "conic-gradient(") || str.starts_with(low, "repeating-conic-gradient(") {
        out.kind = 3u8
        ret out
    } else {
        ret out
    }
    var body = t[name_len..]
    if body.len > 0usize && body[body.len - 1usize] == 41u8 { body = body[0usize..body.len - 1usize] }
    out.body = body
    ret out
}

// The i-th comma-separated value of a layered property (cycling), or `fallback`.
fn layer_value(p: *Painter, s: *const style.Style, name: str, i: usize, fallback: str) -> str {
    let (raw, has) = geom.extra_of(s, name)
    if !has { ret fallback }
    let parts = cv.split_top_level_commas(p.a, raw)
    if parts.len == 0usize { ret fallback }
    ret cv.trim_ws(parts[i % parts.len])
}

// A position component to pixels: keyword or length/percentage of the free space.
fn bg_pos_component(p: *Painter, s: *const style.Style, tok: str, free: f64, horizontal: bool) -> f64 {
    let low = cv.lower(p.a, tok)
    if str.eq(low, "left") || str.eq(low, "top") { ret 0.0f64 }
    if str.eq(low, "right") || str.eq(low, "bottom") { ret free }
    if str.eq(low, "center") { ret free / 2.0f64 }
    let ctx = style.new_context(p.a, p.l.viewport_width, p.l.viewport_height)
    let (len, lg) = style.parse_len(&ctx, low, s.font_size, style.A_PERCENT | style.A_NEGATIVE)
    if !lg { ret 0.0f64 }
    ret len.px + len.pct * free
}

fn is_edge_word(t: str) -> bool { ret str.eq(t, "left") || str.eq(t, "right") || str.eq(t, "top") || str.eq(t, "bottom") || str.eq(t, "center") }

// The tile's offset from the origin box: "x y", keywords, and the four-value "right 10px bottom 5px" form.
fn bg_position(p: *Painter, s: *const style.Style, text: str, free_w: f64, free_h: f64) -> (f64, f64) {
    let toks = cv.split_top_level_spaces(p.a, cv.lower(p.a, text))
    var px = 0.0f64
    var py = 0.0f64
    if toks.len == 0usize { ret (0.0f64, 0.0f64) }
    if toks.len == 1usize {
        let t = toks[0usize]
        if str.eq(t, "top") || str.eq(t, "bottom") {
            px = free_w / 2.0f64
            py = bg_pos_component(p, s, t, free_h, false)
        } else {
            px = bg_pos_component(p, s, t, free_w, true)
            py = free_h / 2.0f64
        }
        ret (px, py)
    }
    if toks.len == 2usize {
        var a = toks[0usize]
        var b = toks[1usize]
        // "top left" order: a vertical keyword first swaps the pair.
        if (str.eq(a, "top") || str.eq(a, "bottom")) && !(str.eq(b, "top") || str.eq(b, "bottom")) {
            let tmp = a
            a = b
            b = tmp
        }
        ret (bg_pos_component(p, s, a, free_w, true), bg_pos_component(p, s, b, free_h, false))
    }
    // Three or four values: edge keywords each followed by an optional offset.
    var i = 0usize
    while i < toks.len {
        let k = toks[i]
        i += 1usize
        if !is_edge_word(k) { continue }
        var off = 0.0f64
        if i < toks.len && !is_edge_word(toks[i]) {
            let ctx = style.new_context(p.a, p.l.viewport_width, p.l.viewport_height)
            let (len, lg) = style.parse_len(&ctx, toks[i], s.font_size, style.A_PERCENT | style.A_NEGATIVE)
            i += 1usize
            if lg { off = len.px }
        }
        if str.eq(k, "left") { px = off }
        if str.eq(k, "right") { px = free_w - off }
        if str.eq(k, "top") { py = off }
        if str.eq(k, "bottom") { py = free_h - off }
        if str.eq(k, "center") {
            if px == 0.0f64 { px = free_w / 2.0f64 } else { py = free_h / 2.0f64 }
        }
    }
    ret (px, py)
}

fn paint_layers(p: *Painter, b: u32, s: *const style.Style, x: f64, y: f64, w: f64, h: f64) {
    let (img_raw, has_img) = geom.extra_of(s, "background-image")
    if !has_img { ret }
    let low = cv.lower(p.a, cv.trim_ws(img_raw))
    if str.eq(low, "none") || low.len == 0usize { ret }
    let images = cv.split_top_level_commas(p.a, img_raw)
    let bb = &p.l.boxes.items[usize(b)]
    let bt = bb.border[0usize]
    let br = bb.border[1usize]
    let bbm = bb.border[2usize]
    let bl = bb.border[3usize]
    let pt_ = bb.padding[0usize]
    let pr = bb.padding[1usize]
    let pbm = bb.padding[2usize]
    let pl = bb.padding[3usize]
    // Layers paint from the last (bottom) to the first (top).
    var li = images.len
    while li > 0usize {
        li -= 1usize
        let layer = parse_layer_image(p, images[li])
        if layer.kind == 0u8 || layer.kind == 3u8 { continue }
        // Painting area (clip) and positioning area (origin).
        var in_t = 0.0f64
        var in_r = 0.0f64
        var in_b = 0.0f64
        var in_l = 0.0f64
        let clip_kw = layer_value(p, s, "background-clip", li, "border-box")
        if str.eq(clip_kw, "padding-box") {
            in_t = bt
            in_r = br
            in_b = bbm
            in_l = bl
        } else if str.eq(clip_kw, "content-box") {
            in_t = bt + pt_
            in_r = br + pr
            in_b = bbm + pbm
            in_l = bl + pl
        }
        var o_t = bt
        var o_r = br
        var o_b = bbm
        var o_l = bl
        let origin_kw = layer_value(p, s, "background-origin", li, "padding-box")
        if str.eq(origin_kw, "border-box") {
            o_t = 0.0f64
            o_r = 0.0f64
            o_b = 0.0f64
            o_l = 0.0f64
        } else if str.eq(origin_kw, "content-box") {
            o_t = bt + pt_
            o_r = br + pr
            o_b = bbm + pbm
            o_l = bl + pl
        }
        var ox = x + o_l
        var oy = y + o_t
        var ow = w - o_l - o_r
        var oh = h - o_t - o_b
        let attachment = layer_value(p, s, "background-attachment", li, "scroll")
        if str.eq(attachment, "fixed") && p.moved == 0usize {
            ox = p.vx
            oy = p.vy
            ow = p.vw
            oh = p.vh
        }
        if ow <= 0.0f64 || oh <= 0.0f64 { continue }
        // Tile size.
        var iw = 0.0f64
        var ih = 0.0f64
        var tex = ImageRef { found: false, texture: zero, width: 0.0f32, height: 0.0f32, svg: "", has_w: false, has_h: false, ratio: 0.0f32 }
        var natural = false
        if layer.kind == 4u8 {
            let env = p.env
            tex = env.url_image(env.ctx, layer.body)
            if !tex.found || tex.width <= 0.0f32 || tex.height <= 0.0f32 { continue }
            iw = f64(tex.width)
            ih = f64(tex.height)
            natural = true
        }
        let size_text = cv.lower(p.a, layer_value(p, s, "background-size", li, "auto"))
        var tw = ow
        var th = oh
        if natural {
            tw = iw
            th = ih
        }
        let sz = cv.split_top_level_spaces(p.a, size_text)
        let ctx = style.new_context(p.a, p.l.viewport_width, p.l.viewport_height)
        let vector = natural && tex.svg.len > 0usize
        if vector && (str.eq(size_text, "cover") || str.eq(size_text, "contain")) {
            var vmode = 1u8
            if str.eq(size_text, "cover") { vmode = 2u8 }
            let (vw0, vh0) = svg_tile_size(tex, vmode, -1.0f64, -1.0f64, ow, oh)
            tw = vw0
            th = vh0
        } else if vector {
            var swv = -1.0f64
            var shv = -1.0f64
            if sz.len >= 1usize && !str.eq(sz[0usize], "auto") {
                let (lw0, gw0) = style.parse_len(&ctx, sz[0usize], s.font_size, style.A_PERCENT)
                if gw0 { swv = lw0.px + lw0.pct * ow }
            }
            if sz.len >= 2usize && !str.eq(sz[1usize], "auto") {
                let (lh0, gh0) = style.parse_len(&ctx, sz[1usize], s.font_size, style.A_PERCENT)
                if gh0 { shv = lh0.px + lh0.pct * oh }
            }
            let (vw1, vh1) = svg_tile_size(tex, 0u8, swv, shv, ow, oh)
            tw = vw1
            th = vh1
        } else if str.eq(size_text, "cover") && natural {
            let k = maxf(ow / iw, oh / ih)
            tw = iw * k
            th = ih * k
        } else if str.eq(size_text, "contain") && natural {
            let k2 = minf(ow / iw, oh / ih)
            tw = iw * k2
            th = ih * k2
        } else if sz.len >= 1usize && !str.eq(size_text, "auto") && !str.eq(size_text, "cover") && !str.eq(size_text, "contain") {
            var wv = -1.0f64
            var hv = -1.0f64
            if !str.eq(sz[0usize], "auto") {
                let (lw, gw) = style.parse_len(&ctx, sz[0usize], s.font_size, style.A_PERCENT)
                if gw { wv = lw.px + lw.pct * ow }
            }
            if sz.len >= 2usize && !str.eq(sz[1usize], "auto") {
                let (lh, gh) = style.parse_len(&ctx, sz[1usize], s.font_size, style.A_PERCENT)
                if gh { hv = lh.px + lh.pct * oh }
            }
            if natural {
                if wv >= 0.0f64 && hv < 0.0f64 { hv = ih * wv / iw }
                if hv >= 0.0f64 && wv < 0.0f64 { wv = iw * hv / ih }
            }
            if wv >= 0.0f64 { tw = wv }
            if hv >= 0.0f64 { th = hv }
        }
        if tw <= 0.0f64 || th <= 0.0f64 { continue }
        // Repeat.
        let rep = cv.split_top_level_spaces(p.a, cv.lower(p.a, layer_value(p, s, "background-repeat", li, "repeat")))
        var rx = true
        var ry = true
        var round_x = false
        var round_y = false
        var space_x = false
        var space_y = false
        if rep.len >= 1usize {
            if str.eq(rep[0usize], "repeat-x") {
                ry = false
            } else if str.eq(rep[0usize], "repeat-y") {
                rx = false
            } else if str.eq(rep[0usize], "no-repeat") {
                rx = false
                ry = false
            } else {
                var vy = rep[0usize]
                if rep.len >= 2usize { vy = rep[1usize] }
                if str.eq(rep[0usize], "no-repeat") { rx = false }
                if str.eq(vy, "no-repeat") { ry = false }
                if str.eq(rep[0usize], "round") { round_x = true }
                if str.eq(vy, "round") { round_y = true }
                if str.eq(rep[0usize], "space") { space_x = true }
                if str.eq(vy, "space") { space_y = true }
            }
        }
        if round_x && ow > 0.0f64 { tw = ow / maxf(1.0f64, f64(i64(ow / tw + 0.5f64))) }
        if round_y && oh > 0.0f64 { th = oh / maxf(1.0f64, f64(i64(oh / th + 0.5f64))) }
        var gap_x = 0.0f64
        var gap_y = 0.0f64
        if space_x && tw < ow {
            let n = i64(ow / tw)
            if n >= 2i64 { gap_x = (ow - f64(n) * tw) / f64(n - 1i64) } else {
                space_x = false
                rx = false
            }
        }
        if space_y && th < oh {
            let n2 = i64(oh / th)
            if n2 >= 2i64 { gap_y = (oh - f64(n2) * th) / f64(n2 - 1i64) } else {
                space_y = false
                ry = false
            }
        }
        let (offx, offy) = bg_position(p, s, layer_value(p, s, "background-position", li, "0% 0%"), ow - tw, oh - th)
        var sx = ox + offx
        var sy = oy + offy
        if space_x { sx = ox }
        if space_y { sy = oy }
        // The painting area, clipped (rounded with the border radius).
        var cx = x + in_l
        var cy = y + in_t
        var cw = w - in_l - in_r
        var ch = h - in_t - in_b
        // The root element's background belongs to the canvas: its image is positioned by the root box but covers the whole view.
        var on_canvas = false
        if bb.parent == p.l.root && p.moved == 0usize {
            on_canvas = true
            cx = p.vx
            cy = p.vy
            cw = p.vw
            ch = p.vh
        }
        if cw <= 0.0f64 || ch <= 0.0f64 { continue }
        save(p)
        if has_radius(s) && !on_canvas {
            emit(p, scene.Command { Clip: scene.Clip { Rounded: region_rrect(s, x, y, w, h, in_t, in_r, in_b, in_l) } })
        } else {
            emit(p, scene.Command { Clip: scene.Clip { Rect: grect(cx, cy, cw, ch) } })
        }
        // First tile column and row that touch the painting area.
        let step_x = tw + gap_x
        let step_y = th + gap_y
        var x0 = sx
        var y0 = sy
        if rx { x0 = sx - f64(i64((sx - cx) / step_x + 1.0f64)) * step_x }
        if ry { y0 = sy - f64(i64((sy - cy) / step_y + 1.0f64)) * step_y }
        var count = 0usize
        var ty = y0
        while count < 4000usize {
            var tx = x0
            while count < 4000usize {
                if tx + tw > cx && tx < cx + cw && ty + th > cy && ty < cy + ch {
                    if layer.kind == 4u8 {
                        draw_ref(p, tex, tx, ty, tw, th)
                    } else {
                        let parts = cv.split_top_level_commas(p.a, layer.body)
                        if layer.kind == 1u8 { fill_linear(p, s, parts, layer.repeating, tx, ty, tw, th) } else { fill_radial(p, s, parts, layer.repeating, tx, ty, tw, th) }
                    }
                    count += 1usize
                }
                if !rx { break }
                tx += step_x
                if tx >= cx + cw { break }
            }
            if !ry { break }
            ty += step_y
            if ty >= cy + ch { break }
        }
        restore(p)
    }
}
