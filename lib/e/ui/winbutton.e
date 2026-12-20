// The Windows look's button ring: v3's TcxButton as the native Windows 11 theme draws it at 96 DPI, painted pixel
// for pixel from the captures in docs/ui/looks/ref/windows/dialogs (Search for Card, Filter Card Pool and
// Conditional Formatting draw the crisp ring; the Options, properties and legality dialogs show the same
// ring resampled one pixel wider). The visible box of a button whose control rect is W x H is (W - 2) x (H - 1), at
// (1, 1) in the rect. Three rings were captured: rest, default (accent) and disabled. Hover and pressed reuse the
// rest ring with another face (unmeasured). A ring is four 6 x 6 corners, the two-row top and bottom and the
// one-row left and right edges, and the face between; `ring_cell` and `ring_edge` compute them (see crisp_tile and shifted_cover)
// from the captures (a value of 0 is the dialog face, not painted).

use e.gfx.geometry
use e.gfx.paint
use e.gfx.scene
use e.mem
use e.str as strs
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.winnative
use e.ui.winpx
use e.ui.widget

// Generated from the v3 captures in docs/ui/looks/ref/windows/dialogs (the crisp 96 DPI buttons of Search for Card,
// Filter Card Pool and Conditional Formatting); see winbutton.e. A value of 0 is the dialog face (not painted).
fn ring_normal_face() -> u32 { ret 0xFFFDFDFDu32 }
fn ring_default_face() -> u32 { ret 0xFFFDFDFDu32 }
fn ring_disabled_face() -> u32 { ret 0xFFF9F9F9u32 }

// looks4 group a: the pressed ring (kind 3), from the live state grabs docs/ui/looks/ref/windows/states/button-pressed-*
// (Sort OK pressed, a 73 x 22 box; Clear, Cancel and OK show the same ring and face: a pressed default and a pressed plain
// button are alike). The dotted focus rectangle the press also shows is taken out of the corner cells.
fn ring_pressed_face() -> u32 { ret 0xFFCCE4F7u32 }

// Which ring: 0 rest, 1 default (accent), 2 disabled, 3 pressed.
// `dx`, `dy` (looks5): the sub-pixel shift of v3's DPI-scaled forms, `dots` the focus rectangle drawn with the ring (0 none, 1
// normal, 2 pressed) when it is shifted too.
// looks9: `dx2`, `dy2` the phase at the right and bottom edge (both zero: the phase grows by `ring_eps` per pixel).
type Ring = struct { kind: u32, face: u32, tint: u32, dx: f32, dy: f32, dots: u32, dark: bool, dx2: f32, dy2: f32, crisp: bool }

// `value` is 0xAARRGGBB; an alpha byte of 0 (a plain 0xRRGGBB) is opaque. looks5: the outer rows and corner cells of a
// ring carry the share of ring over the dialog face they sit on (v3's Filter dialog is #F9F9F9, the others #F0F0F0).
fn ring_rect(b: *scene.Builder, x: f32, y: f32, w: f32, h: f32, value: u32) -> err {
    var color = style.hex_raw(value & 0xFFFFFFu32)
    let alpha = value / 16777216u32
    if alpha != 0u32 && alpha < 255u32 { color.alpha = f32(alpha) / 255.0 }
    ret winpx.fill(b, x, y, w, h, color)
}

// One channel of a corner cell for another face: the cell is a blend of the ring colour `edge` and the captured face
// `baked`; the share of face it holds moves to the new face `face`.
// The ring line is always darker than the face, so a cell's share of face is (v - edge) / (baked - edge), clamped.
fn ring_channel(v: u32, baked: u32, edge: u32, face: u32) -> u32 {
    let span = i32(baked) - i32(edge)
    var near = i32(v) - i32(edge)
    if near < 0 { near = 0 }
    if near > span { near = span }
    var out = i32(v)
    if span > 0 { out = i32(v) + (near * (i32(face) - i32(baked)) * 2 + span) / (span * 2) }
    if out < 0 { out = 0 }
    if out > 255 { out = 255 }
    ret u32(out)
}

// A corner cell `value` (0xFFRRGGBB) re-faced from the captured `baked` face to `face` (0xRRGGBB); `edge` is the ring colour.
fn ring_pick(value: u32, baked: u32, edge: u32, face: u32) -> u32 {
    let vb = value % 256u32
    let bb = baked % 256u32
    let eb = edge % 256u32
    let fb = face % 256u32
    let blue = ring_channel(vb, bb, eb, fb)
    let vg = (value / 256u32) % 256u32
    let bg = (baked / 256u32) % 256u32
    let eg = (edge / 256u32) % 256u32
    let fg = (face / 256u32) % 256u32
    let green = ring_channel(vg, bg, eg, fg)
    let vr = (value / 65536u32) % 256u32
    let br = (baked / 65536u32) % 256u32
    let er = (edge / 65536u32) % 256u32
    let fr = (face / 65536u32) % 256u32
    let red = ring_channel(vr, br, er, fr)
    var alpha = value / 16777216u32
    if alpha == 0u32 { alpha = 255u32 }
    ret alpha * 16777216u32 + red * 65536u32 + green * 256u32 + blue
}

fn ring_measure(ctx: *void, limits: ui_layout.Constraints) -> geometry.Size {
    ret geometry.Size { width: 0.0, height: 0.0 }
}

// The dialogs' ring is the crisp ring resampled: the whole box sits a third of a pixel lower (the top rail covers 2/3 of its first row and 1/3 of the
// next, the bottom rail 2/3 of its row and 1/3 of the one below), the sides stay on whole pixels. `shifted_cover` is the share of pixel (px, py) the
// quarter circle of radius `r` with its corner at (x0, y0) covers, 8 x 8 samples.
fn shifted_cover(px: usize, py: usize, x0: f32, y0: f32, r: f32) -> f32 {
    var hits = 0i64
    var sy = 0i64
    while sy < 8i64 {
        var sx = 0i64
        while sx < 8i64 {
            let x = f32(px) + (f32(sx) + 0.5) / 8.0
            let y = f32(py) + (f32(sy) + 0.5) / 8.0
            if x >= x0 && y >= y0 {
                var inside = true
                if x < x0 + r && y < y0 + r {
                    let dx = x - x0 - r
                    let dy = y - y0 - r
                    if dx * dx + dy * dy > r * r { inside = false }
                }
                if inside { hits += 1i64 }
            }
            sx += 1i64
        }
        sy += 1i64
    }
    ret f32(hits) / 64.0
}

// A corner cell (the four 6 x 6 corners in order top left, top right, bottom left, bottom right): the line colour on the outer ring mixed toward the
// face by the inner share, at the outer share as alpha; the bottom corners are the top ones turned over with the box a third lower.
fn ring_cell(kind: u32, i: usize) -> u32 {
    let c = i / 36usize
    let k = i % 36usize
    var px = k % 6usize
    var py = k / 6usize
    if c == 1usize || c == 3usize { px = 5usize - px }
    var top: f32 = 0.3333
    var ink = crisp_line(kind)
    if c >= 2usize {
        py = 5usize - py
        top = 0.6667
        ink = crisp_bottom(kind)
    }
    let face = ring_baked(kind) & 0xFFFFFFu32
    let outer = shifted_cover(px, py, 0.0, top, 4.0)
    if outer <= 0.0 { ret 0u32 }
    let share = shifted_cover(px, py, 1.0, top + 1.0, 3.0) / outer
    let alpha = u32(outer * 255.0 + 0.5)
    ret (alpha << 24u32) | (channel_mix((ink >> 16u32) & 255u32, (face >> 16u32) & 255u32, share) << 16u32) | (channel_mix((ink >> 8u32) & 255u32, (face >> 8u32) & 255u32, share) << 8u32) | channel_mix(ink & 255u32, face & 255u32, share)
}

// The edge cells: top0 top1 bottom1 bottom0 left0 left1 right1 right0.
fn ring_edge(kind: u32, i: usize) -> u32 {
    let line = crisp_line(kind)
    let bottom = crisp_bottom(kind)
    let face = ring_baked(kind) & 0xFFFFFFu32
    if i == 0usize { ret 0xAA000000u32 | line }
    if i == 1usize { ret 0xFF000000u32 | (channel_mix((line >> 16u32) & 255u32, (face >> 16u32) & 255u32, 0.6667) << 16u32) | (channel_mix((line >> 8u32) & 255u32, (face >> 8u32) & 255u32, 0.6667) << 8u32) | channel_mix(line & 255u32, face & 255u32, 0.6667) }
    if i == 2usize { ret 0xFF000000u32 | (channel_mix((bottom >> 16u32) & 255u32, (face >> 16u32) & 255u32, 0.3333) << 16u32) | (channel_mix((bottom >> 8u32) & 255u32, (face >> 8u32) & 255u32, 0.3333) << 8u32) | channel_mix(bottom & 255u32, face & 255u32, 0.3333) }
    if i == 3usize { ret 0x55000000u32 | bottom }
    if i == 5usize || i == 6usize { ret 0xFF000000u32 | face }
    ret 0xFF000000u32 | line
}

fn ring_baked(kind: u32) -> u32 {
    if kind == 3u32 { ret ring_pressed_face() }
    if kind == 1u32 { ret ring_default_face() }
    if kind == 2u32 { ret ring_disabled_face() }
    ret ring_normal_face()
}

// The colour of the ring line, to tell a corner cell's face share from its edge share.
fn ring_line(kind: u32) -> u32 {
    if kind == 3u32 { ret 0x005499u32 }
    if kind == 1u32 { ret 0x0078D4u32 }
    if kind == 2u32 { ret 0xE9E9E9u32 }
    ret 0xD0D0D0u32
}

// The inner rows next to the face (edges 1 and 2: top1 and bottom1) are the ring line over the face it was captured on: the same
// re-facing as a corner cell, so a hovered button (face #E0EEF9) shows them over its own face.

// ---- the dark palette ---------------------------------------------------------------------------------------------------
// A dark ring is the same tables with the colours mapped (winpx.dark_argb, family 2): the ring line of a plain button becomes the
// #6B6B6B stroke, an accent line (default, focused) the dark accent #4CC2FF, the disabled line #3A3A3A; a corner cell or inner
// row keeps its share of line over face and re-faces to `d.face` (the dark face of the state).
fn ring_line_dark(kind: u32) -> u32 {
    if kind == 1u32 || kind == 3u32 { ret 0x4CC2FFu32 }
    if kind == 2u32 { ret 0x3A3A3Au32 }
    ret 0x6B6B6Bu32
}

// An outer-row or side value of the ring: the table's own, or in the dark palette its mapped colour (alpha kept).
fn ring_edge_c(d: *const Ring, which: usize) -> u32 {
    let v = ring_edge(d.kind, which)
    if !d.dark { ret v }
    ret winpx.dark_argb(v, 2u32, d.face)
}

// A corner cell or inner row `value` re-faced to the ring's face: the light share of line over face (read from the red channel, the
// channel that tells every line from its face), painted as the same share of the dark line over the dark face.
fn ring_cell_c(d: *const Ring, value: u32) -> u32 {
    if !d.dark { ret ring_pick(value, ring_baked(d.kind), ring_line(d.kind), d.face) }
    let line = ring_line(d.kind)
    let baked = ring_baked(d.kind)
    let vr = i32((value >> 16u32) & 255u32)
    let er = i32((line >> 16u32) & 255u32)
    let br = i32((baked >> 16u32) & 255u32)
    var share: i32 = 256
    if br != er { share = ((vr - er) * 256) / (br - er) }
    if share < 0 { share = 0 }
    if share > 256 { share = 256 }
    let edge = ring_line_dark(d.kind)
    var alpha = value / 16777216u32
    if alpha == 0u32 { alpha = 255u32 }
    let r = darkmix((edge >> 16u32) & 255u32, (d.face >> 16u32) & 255u32, share)
    let g = darkmix((edge >> 8u32) & 255u32, (d.face >> 8u32) & 255u32, share)
    let b = darkmix(edge & 255u32, d.face & 255u32, share)
    ret alpha * 16777216u32 + r * 65536u32 + g * 256u32 + b
}

fn darkmix(edge: u32, face: u32, share: i32) -> u32 {
    let v = i32(edge) + ((i32(face) - i32(edge)) * share + 128) / 256
    if v < 0 { ret 0u32 }
    if v > 255 { ret 255u32 }
    ret u32(v)
}

fn ring_edge_faced(d: *const Ring, which: usize) -> u32 {
    ret ring_cell_c(d, ring_edge(d.kind, which))
}

fn ring_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let d = mem.cast[*Ring](ctx)
    if d.dark { ret ring_paint_native(d, b, area) }
    if d.crisp { ret ring_paint_crisp(d, b, area) }
    if d.dx != 0.0 || d.dy != 0.0 || d.dx2 != 0.0 || d.dy2 != 0.0 {
        ret ring_paint_shifted(d, b, area)
    }
    let w = f32(u32(area.width + 0.5))
    let h = f32(u32(area.height + 0.5))
    let x0 = winpx.origin(b, area.x)
    let y0 = winpx.origin(b, area.y)
    try ring_rect(b, x0 + 6.0, y0 + 1.0, w - 12.0, h - 2.0, d.face)
    try ring_rect(b, x0 + 1.0, y0 + 6.0, 5.0, h - 12.0, d.face)
    try ring_rect(b, x0 + w - 6.0, y0 + 6.0, 5.0, h - 12.0, d.face)
    try ring_rect(b, x0 + 6.0, y0, w - 12.0, 1.0, ring_edge_c(d, 0usize))
    try ring_rect(b, x0 + 6.0, y0 + 1.0, w - 12.0, 1.0, ring_edge_faced(d, 1usize))
    // bottom: edge 2 is the row h - 2, edge 3 the row h - 1
    try ring_rect(b, x0 + 6.0, y0 + h - 2.0, w - 12.0, 1.0, ring_edge_faced(d, 2usize))
    try ring_rect(b, x0 + 6.0, y0 + h - 1.0, w - 12.0, 1.0, ring_edge_c(d, 3usize))
    try ring_rect(b, x0, y0 + 6.0, 1.0, h - 12.0, ring_edge_c(d, 4usize))
    try ring_rect(b, x0 + w - 1.0, y0 + 6.0, 1.0, h - 12.0, ring_edge_c(d, 7usize))
    var c = 0usize
    while c < 4usize {
        var ox: f32 = 0.0
        var oy: f32 = 0.0
        if c == 1usize || c == 3usize { ox = w - 6.0 }
        if c >= 2usize { oy = h - 6.0 }
        var k = 0usize
        while k < 36usize {
            let cell = ring_cell(d.kind, c * 36usize + k)
            if cell != 0u32 {
                try ring_rect(b, x0 + ox + f32(k % 6usize), y0 + oy + f32(k / 6usize), 1.0, 1.0, ring_cell_c(d, cell))
            }
            k += 1usize
        }
        c += 1usize
    }
    ret ok
}

// ---- looks5: v3's DPI-scaled forms ------------------------------------------------------------------------------------------
// Options, properties, legality and About draw every button as the crisp one moved by a sub-pixel offset that grows
// with its position in the form (about x / 1440 across and y / 1000 down: measured, `fitshift.py` fits it per capture) with
// bilinear mixing, a blur at the ring, the focus rectangle and the caption. The renderer fills a rectangle on whole pixels, so
// the shifted ring is mixed here pixel by pixel and painted as runs of equal colour.

// The ring's pixel (x, y) of the visible box `w` x `h` as 0xAARRGGBB, 0 where it is not painted (outside the rounded corner).
fn ring_value(d: *const Ring, x: i32, y: i32, w: i32, h: i32) -> u32 {
    if x < 0 || y < 0 || x >= w || y >= h { ret 0u32 }
    let face = 0xFF000000u32 | d.face
    var corner: i32 = -1
    var cx: i32 = 0
    var cy: i32 = 0
    if x < 6 && y < 6 {
        corner = 0
        cx = x
        cy = y
    }
    if x >= w - 6 && y < 6 {
        corner = 1
        cx = x - (w - 6)
        cy = y
    }
    if x < 6 && y >= h - 6 {
        corner = 2
        cx = x
        cy = y - (h - 6)
    }
    if x >= w - 6 && y >= h - 6 {
        corner = 3
        cx = x - (w - 6)
        cy = y - (h - 6)
    }
    if corner >= 0 {
        let cell = ring_cell(d.kind, usize(corner * 36 + cy * 6 + cx))
        if cell == 0u32 { ret 0u32 }
        ret ring_cell_c(d, cell)
    }
    if y < 6 || y >= h - 6 {
        if y == 0 { ret ring_edge_c(d, 0usize) }
        if y == 1 { ret ring_edge_faced(d, 1usize) }
        if y == h - 2 { ret ring_edge_faced(d, 2usize) }
        if y == h - 1 { ret ring_edge_c(d, 3usize) }
        ret face
    }
    if x == 0 { ret ring_edge_c(d, 4usize) }
    if x == w - 1 { ret ring_edge_c(d, 7usize) }
    ret face
}

// The focus rectangle's pixel (x, y) of the visible box (`focus_paint` below as a query), 0 where there is none.
fn dot_value(d: *const Ring, x: i32, y: i32, w: i32, h: i32) -> u32 {
    if d.dots == 0u32 { ret 0u32 }
    if d.dots == 3u32 {
        // the crisp focus rectangle of a DPI-scaled form (GDI DrawFocusRect: a 1 px pen of every second pixel, inverting the face, i.e. black
        // on a light button); `dots_over` resamples it by the ring's phase, as v3's forms are shown
        let rx3 = x + 1
        let ry3 = y + 1
        let rw3 = w + 2
        let rh3 = h + 1
        if ry3 == 3 || ry3 == rh3 - 4 {
            if rx3 == 4 || rx3 == rw3 - 5 || (rx3 >= 6 && rx3 <= rw3 - 7 && (rx3 - 6) % 2 == 0) { ret 0xFF000000u32 }
        }
        if (rx3 == 3 || rx3 == rw3 - 4) && ry3 >= 4 && ry3 <= rh3 - 4 && ry3 % 2 == 0 { ret 0xFF000000u32 }
        ret 0u32
    }
    var dark = 0xFF555555u32
    var light = 0xFFAAAAAAu32
    var dark_corner = 0xFF505355u32
    var light_corner = 0xFF9FA4A8u32
    if d.dots == 2u32 {
        dark = 0xFF665E57u32
        light = 0xFF99A1A8u32
        dark_corner = 0xFF615B55u32
        light_corner = 0xFF919BA4u32
    }
    if d.dark {
        dark = winpx.dark_argb(dark, 3u32, 0u32)
        light = winpx.dark_argb(light, 3u32, 0u32)
        dark_corner = winpx.dark_argb(dark_corner, 3u32, 0u32)
        light_corner = winpx.dark_argb(light_corner, 3u32, 0u32)
    }
    let rx = x + 1
    let ry = y + 1
    let rw = w + 2
    let rh = h + 1
    var out = 0u32
    let run = rx >= 6 && rx <= rw - 7 && (rx - 6) % 2 == 0
    if ry == 3 {
        if rx == 4 || rx == rw - 5 { out = dark_corner }
        if run { out = dark }
    }
    if ry == 4 {
        if rx == 3 { out = dark }
        if rx == 4 { out = light }
        if rx == rw - 5 { out = light }
        if rx == rw - 4 { out = dark }
        if run { out = light }
    }
    if ry == rh - 4 {
        if rx == 4 || rx == rw - 5 { out = dark }
        if run { out = dark }
    }
    if ry == rh - 3 {
        if rx == 4 || rx == rw - 5 { out = light_corner }
        if run { out = light }
    }
    if (rx == 3 || rx == rw - 4) && ry >= 5 && ry <= rh - 4 {
        out = light
        if ry % 2 == 0 { out = dark }
    }
    ret out
}

// The pixel as the button shows it: the focus rectangle over the ring.
fn raster_value(d: *const Ring, x: i32, y: i32, w: i32, h: i32) -> u32 {
    let dot = dot_value(d, x, y, w, h)
    if dot != 0u32 { ret dot }
    ret ring_value(d, x, y, w, h)
}

fn channel_of(v: u32, shift: u32) -> f32 {
    ret f32((v >> shift) & 255u32)
}

// looks9: the pixel (ox, oy) of the sub-pixel shifted raster as the crisp ring and focus rectangle bilinearly mixed (0 where
// nothing is painted). Used for the corner cells and the focus dots; the straight rails are exact (`rail_value`).
fn bilinear_value(d: *const Ring, ox: i32, oy: i32, w: i32, h: i32) -> u32 {
    let fx = phase_x(d, ox, w)
    let fy = phase_y(d, oy, h)
    let w00 = (1.0 - fx) * (1.0 - fy)
    let w10 = fx * (1.0 - fy)
    let w01 = (1.0 - fx) * fy
    let w11 = fx * fy
    let s00 = raster_value(d, ox, oy, w, h)
    let s10 = raster_value(d, ox - 1, oy, w, h)
    let s01 = raster_value(d, ox, oy - 1, w, h)
    let s11 = raster_value(d, ox - 1, oy - 1, w, h)
    var alpha: f32 = 0.0
    var red: f32 = 0.0
    var green: f32 = 0.0
    var blue: f32 = 0.0
    var k = 0usize
    while k < 4usize {
        var v = s00
        var weight = w00
        if k == 1usize {
            v = s10
            weight = w10
        }
        if k == 2usize {
            v = s01
            weight = w01
        }
        if k == 3usize {
            v = s11
            weight = w11
        }
        if v != 0u32 && weight > 0.0 {
            var a = v / 16777216u32
            if a == 0u32 { a = 255u32 }
            let covered = weight * f32(a) / 255.0
            alpha += covered
            red += covered * channel_of(v, 16u32)
            green += covered * channel_of(v, 8u32)
            blue += covered * channel_of(v, 0u32)
        }
        k += 1usize
    }
    if alpha > 0.004 {
        let q = u32(alpha * 255.0 + 0.5)
        ret (q << 24u32) | (u32(red / alpha + 0.5) << 16u32) | (u32(green / alpha + 0.5) << 8u32) | u32(blue / alpha + 0.5)
    }
    ret 0u32
}

// looks9: `base` (0xAARRGGBB) with the focus rectangle's dots over it, the dots bilinearly mixed by the phase as v3 resamples them
// (a dot is one pixel of an opaque colour; the share of the pixel the dots take is the sum of the weights of the taps that hold one).
fn dots_over(d: *const Ring, ox: i32, oy: i32, w: i32, h: i32, base: u32) -> u32 {
    let fx = phase_x(d, ox, w)
    var fy = phase_y(d, oy, h)
    // the rails sit a third of a pixel lower than the dots' pixel grid (band3 below), and the crisp dots follow the rails
    if d.dots == 3u32 { fy += 1.0 / 3.0 }
    var share: f32 = 0.0
    var red: f32 = 0.0
    var green: f32 = 0.0
    var blue: f32 = 0.0
    var k = 0usize
    while k < 4usize {
        var weight = (1.0 - fx) * (1.0 - fy)
        var tx = ox
        var ty = oy
        if k == 1usize {
            weight = fx * (1.0 - fy)
            tx = ox - 1
        }
        if k == 2usize {
            weight = (1.0 - fx) * fy
            ty = oy - 1
        }
        if k == 3usize {
            weight = fx * fy
            tx = ox - 1
            ty = oy - 1
        }
        let v = dot_value(d, tx, ty, w, h)
        if v != 0u32 && weight > 0.0 {
            share += weight
            red += weight * channel_of(v, 16u32)
            green += weight * channel_of(v, 8u32)
            blue += weight * channel_of(v, 0u32)
        }
        k += 1usize
    }
    if share < 0.004 { ret base }
    var base_alpha: f32 = 0.0
    if base != 0u32 { base_alpha = f32(base / 16777216u32) / 255.0 }
    let keep = (1.0 - share) * base_alpha
    let alpha = keep + share
    let r = (red + keep * channel_of(base, 16u32)) / alpha
    let g = (green + keep * channel_of(base, 8u32)) / alpha
    let bl = (blue + keep * channel_of(base, 0u32)) / alpha
    ret (u32(alpha * 255.0 + 0.5) << 24u32) | (u32(r + 0.5) << 16u32) | (u32(g + 0.5) << 8u32) | u32(bl + 0.5)
}

// looks9: the phase grows with the position in the form: v3's DPI-scaled forms are the crisp bitmap stretched by 1.00074 (measured on
// every Options, properties, legality and About button: top and bottom rails differ by 0.0145 over 21 rows, left and right
// by 0.050 over 72 columns). `dx`, `dy` of a ring are the phase at its top left pixel.
fn ring_eps() -> f32 { ret 0.00074 }

// The phase along x at column `ox` and along y at row `oy` of a box `w` x `h`.
fn phase_x(d: *const Ring, ox: i32, w: i32) -> f32 {
    if d.dx2 != 0.0 { ret d.dx + (d.dx2 - d.dx) * f32(ox) / f32(w - 1) }
    ret d.dx + ring_eps() * f32(ox)
}

fn phase_y(d: *const Ring, oy: i32, h: i32) -> f32 {
    if d.dy2 != 0.0 { ret d.dy + (d.dy2 - d.dy) * f32(oy) / f32(h - 1) }
    ret d.dy + ring_eps() * f32(oy)
}

// looks9: the overlap of [lo, lo + 1) with [a, b).
fn overlap1(lo: f32, a: f32, b: f32) -> f32 {
    var l = lo
    if a > l { l = a }
    var u = lo + 1.0
    if b < u { u = b }
    if u > l { ret u - l }
    ret 0.0
}

// looks9: one pixel of a straight rail of the ring moved by a sub-pixel phase. v3's DPI-scaled forms draw the native ring at a
// fractional position, and the ring is a one pixel line at a third of a pixel (measured: the soft row and the line row of a
// pressed Options button are 35 / 65 % of a pixel, 156 and 72 on the red channel, and shift with the button's position). The
// pixel [lo, lo + 1) along the rail's axis crosses three bands: page (alpha 0, `c0` = 0), `c1` the line and `c2` the face
// (or page for a bottom or right rail), at the edges e0 and e1; a colour is 0xFFRRGGBB, 0 is the page. Returns 0xAARRGGBB.
fn band3(lo: f32, e0: f32, e1: f32, c0: u32, c1: u32, c2: u32) -> u32 {
    var page: f32 = 0.0
    var red: f32 = 0.0
    var green: f32 = 0.0
    var blue: f32 = 0.0
    var k = 0usize
    while k < 3usize {
        var c = c0
        var s = overlap1(lo, -100000.0, e0)
        if k == 1usize {
            c = c1
            s = overlap1(lo, e0, e1)
        }
        if k == 2usize {
            c = c2
            s = overlap1(lo, e1, 100000.0)
        }
        if c == 0u32 {
            page += s
        } else {
            red += s * channel_of(c, 16u32)
            green += s * channel_of(c, 8u32)
            blue += s * channel_of(c, 0u32)
        }
        k += 1usize
    }
    let covered = 1.0 - page
    if covered < 0.004 { ret 0u32 }
    var q = u32(covered * 255.0 + 0.5)
    if q > 255u32 { q = 255u32 }
    ret (q << 24u32) | (u32(red / covered + 0.5) << 16u32) | (u32(green / covered + 0.5) << 8u32) | u32(blue / covered + 0.5)
}

fn ring_paint_shifted(d: *const Ring, b: *scene.Builder, area: geometry.Rect) -> err {
    let w = i32(area.width + 0.5)
    let h = i32(area.height + 0.5)
    let top_line = 0xFF000000u32 | (ring_edge_c(d, 0usize) & 0xFFFFFFu32)
    let bottom_line = 0xFF000000u32 | (ring_edge_c(d, 3usize) & 0xFFFFFFu32)
    let side_line = 0xFF000000u32 | (ring_edge_c(d, 4usize) & 0xFFFFFFu32)
    let face = 0xFF000000u32 | d.face
    let exact = d.kind != 2u32
    var oy: i32 = 0
    while oy <= h {
        var run_from: i32 = 0
        var run_value = 0u32
        var ox: i32 = 0
        while ox <= w + 1 {
            var value = 0u32
            if ox <= w {
                // the arc of a corner cell takes 4 of its 6 pixels (the rest is rail): 5 with the phase
                let corner = (ox < 5 || ox >= w - 5) && (oy < 5 || oy >= h - 5)
                var dotted = false
                if d.dots != 0u32 {
                    dotted = dot_value(d, ox, oy, w, h) != 0u32 || dot_value(d, ox - 1, oy, w, h) != 0u32 || dot_value(d, ox, oy - 1, w, h) != 0u32 || dot_value(d, ox - 1, oy - 1, w, h) != 0u32
                }
                if corner || !exact {
                    value = bilinear_value(d, ox, oy, w, h)
                } else if oy < 6 && ox >= 5 && ox < w - 5 {
                    // looks12: the first straight row of a side (oy 5, h - 6) is the side's, not the top or bottom rail's: the rail only spans between the corner cells
                    value = band3(f32(oy) - phase_y(d, oy, h), 1.0 / 3.0, 4.0 / 3.0, 0u32, top_line, face)
                } else if oy >= h - 6 && ox >= 5 && ox < w - 5 {
                    value = band3(f32(oy) - phase_y(d, oy, h), f32(h) - 5.0 / 3.0, f32(h) - 2.0 / 3.0, face, bottom_line, 0u32)
                } else if ox < 6 {
                    value = band3(f32(ox) - phase_x(d, ox, w), 0.0, 1.0, 0u32, side_line, face)
                } else if ox >= w - 6 {
                    value = band3(f32(ox) - phase_x(d, ox, w), f32(w) - 1.0, f32(w), face, side_line, 0u32)
                } else {
                    value = face
                }
                // the dots stay inside the rails: v3's rail rows show no spill of the dotted rows next to them
                if dotted && !corner && exact && oy > 1 && oy < h - 2 && ox > 1 && ox < w - 2 { value = dots_over(d, ox, oy, w, h, value) }
            }
            // a run of equal pixels ends here
            if ox > 0 && value != run_value {
                if run_value != 0u32 {
                    try ring_rect(b, area.x + f32(run_from), area.y + f32(oy), f32(ox - run_from), 1.0, run_value)
                }
                run_from = ox
            }
            run_value = value
            ox += 1
        }
        oy += 1
    }
    ret ok
}

// The ring, `width` x `height` (the visible box), over a face 0xRRGGBB; `kind` as in `Ring`. A node to put under a button's label.
fn ring_node(a: *mem.Arena, kind: u32, face: u32, width: f32, height: f32, dx: f32, dy: f32, dx2: f32, dy2: f32, dots: u32, dark: bool, crisp: bool) -> (widget.Node, err) {
    let (rings, rings_error) = mem.alloc[Ring](a, 1usize)
    if rings_error != ok { ret (zero, rings_error) }
    rings[0usize] = Ring { kind: kind, face: face, tint: 0u32, dx: dx, dy: dy, dots: dots, dark: dark, dx2: dx2, dy2: dy2, crisp: crisp }
    var s = style.defaults()
    s.width = style.Length { Px: width }
    s.height = style.Length { Px: height }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&rings[0usize]), measure: ring_measure, paint: ring_paint, state: widget.bytes_of[Ring](&rings[0usize]) } }, style: s, children: none }, ok)
}

// A caption with a mnemonic ("&Apply"): the caption without its '&' and the byte index of the underlined character
// (the length of the caption when there is none; "&&" is a literal '&' and not handled).
fn mnemonic(a: *mem.Arena, label: str) -> (str, usize, err) {
    var i = 0usize
    while i < label.len {
        if label[i] == 38u8 && i + 1usize < label.len {
            let (shown, shown_error) = strs.concat(a, label[0usize..i], label[i + 1usize..])
            if shown_error != ok { ret ("", 0usize, shown_error) }
            ret (shown, i, ok)
        }
        i += 1usize
    }
    ret (label, label.len, ok)
}

// ---- looks4 group a: v3's dotted focus rectangle, pixel for pixel -------------------------------------------------
// Captured on the focused Invert of Filter Card Pool and on every pressed button (states/button-focused-filter-invert,
// button-pressed-sort-ok; both 75 x 23 rects). In rect coordinates (the box plus 1 above and left): two rows at y = 3
// and 4 (and h - 4 and h - 3) of dots every 2 px from x = 6 to w - 7, two columns at x = 3 and w - 4 that alternate
// per row, and four corner cells that are blends. The dot colours depend on the face: grey #555555 / #AAAAAA on the
// #FDFDFD face, #665E57 / #99A1A8 on the pressed face.
type FocusDots = struct { pressed: bool, dark: bool, crisp: bool, face: u32 }

fn focus_measure(ctx: *void, limits: ui_layout.Constraints) -> geometry.Size {
    ret geometry.Size { width: 0.0, height: 0.0 }
}

// One pixel at rect coordinates (rx, ry).
fn focus_px(b: *scene.Builder, area: geometry.Rect, rx: f32, ry: f32, value: u32) -> err {
    ret ring_rect(b, winpx.origin(b, area.x) + rx - 1.0, winpx.origin(b, area.y) + ry - 1.0, 1.0, 1.0, value)
}

fn focus_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let d = mem.cast[*FocusDots](ctx)
    if d.dark { ret focus_paint_native(d, b, area) }
    if d.crisp { ret focus_paint_crisp(d, b, area) }
    let w = f32(u32(area.width + 0.5)) + 2.0
    let h = f32(u32(area.height + 0.5)) + 1.0
    var dark = 0x555555u32
    var light = 0xAAAAAAu32
    var dark_corner = 0x505355u32
    var light_corner = 0x9FA4A8u32
    if d.pressed {
        dark = 0x665E57u32
        light = 0x99A1A8u32
        dark_corner = 0x615B55u32
        light_corner = 0x919BA4u32
    }
    if d.dark {
        dark = winpx.dark_argb(dark, 3u32, 0u32)
        light = winpx.dark_argb(light, 3u32, 0u32)
        dark_corner = winpx.dark_argb(dark_corner, 3u32, 0u32)
        light_corner = winpx.dark_argb(light_corner, 3u32, 0u32)
    }
    // the top rows: x = 4 and w - 5 are the corner cells
    try focus_px(b, area, 4.0, 3.0, dark_corner)
    try focus_px(b, area, w - 5.0, 3.0, dark_corner)
    try focus_px(b, area, 3.0, 4.0, dark)
    try focus_px(b, area, 4.0, 4.0, light)
    try focus_px(b, area, w - 5.0, 4.0, light)
    try focus_px(b, area, w - 4.0, 4.0, dark)
    // the bottom rows
    try focus_px(b, area, 4.0, h - 4.0, dark)
    try focus_px(b, area, w - 5.0, h - 4.0, dark)
    try focus_px(b, area, 4.0, h - 3.0, light_corner)
    try focus_px(b, area, w - 5.0, h - 3.0, light_corner)
    var x: f32 = 6.0
    while x <= w - 7.0 {
        try focus_px(b, area, x, 3.0, dark)
        try focus_px(b, area, x, 4.0, light)
        try focus_px(b, area, x, h - 4.0, dark)
        try focus_px(b, area, x, h - 3.0, light)
        x += 2.0
    }
    // the side columns alternate per row: dark on even rows, light on odd ones
    var y: f32 = 5.0
    while y <= h - 4.0 {
        var v = light
        if (u32(y) % 2u32) == 0u32 { v = dark }
        try focus_px(b, area, 3.0, y, v)
        try focus_px(b, area, w - 4.0, y, v)
        y += 1.0
    }
    ret ok
}

// The focus rectangle over a ring box of `width` x `height` (the visible box); `pressed` for the pressed face.
fn focus_node(a: *mem.Arena, pressed: bool, width: f32, height: f32, dark: bool, crisp: bool, face: u32) -> (widget.Node, err) {
    let (dots, dots_error) = mem.alloc[FocusDots](a, 1usize)
    if dots_error != ok { ret (zero, dots_error) }
    dots[0usize] = FocusDots { pressed: pressed, dark: dark, crisp: crisp, face: face }
    var s = style.defaults()
    s.width = style.Length { Px: width }
    s.height = style.Length { Px: height }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&dots[0usize]), measure: focus_measure, paint: focus_paint, state: widget.bytes_of[FocusDots](&dots[0usize]) } }, style: s, children: none }, ok)
}

// ---- round 10: the native dark ring ---------------------------------------------------------------------------------------
// The dark button is the Windows 11 DarkMode ring read from the native captures (docs/ui/looks/ref/windows-native/dark/button-*,
// tables in e.ui.winnative): the grey line, the bottom shadow row, the corner cells; the face is the control's own.
fn native_corners(kind: u32) -> [72]u32 {
    if kind == 1u32 { ret winnative.nring_corners_1() }
    if kind == 2u32 { ret winnative.nring_corners_2() }
    if kind == 3u32 { ret winnative.nring_corners_3() }
    ret winnative.nring_corners_0()
}

fn native_line(kind: u32) -> u32 {
    if kind == 1u32 { ret winnative.nring_line_1() }
    if kind == 2u32 { ret winnative.nring_line_2() }
    if kind == 3u32 { ret winnative.nring_line_3() }
    ret winnative.nring_line_0()
}

fn native_shadow(kind: u32) -> u32 {
    if kind == 1u32 { ret winnative.nring_shadow_1() }
    if kind == 2u32 { ret winnative.nring_shadow_2() }
    if kind == 3u32 { ret winnative.nring_shadow_3() }
    ret winnative.nring_shadow_0()
}

fn native_face(kind: u32) -> u32 {
    if kind == 1u32 { ret winnative.nring_face_1() }
    if kind == 2u32 { ret winnative.nring_face_2() }
    if kind == 3u32 { ret winnative.nring_face_3() }
    ret winnative.nring_face_0()
}

fn ring_paint_native(d: *const Ring, b: *scene.Builder, area: geometry.Rect) -> err {
    let w = f32(u32(area.width + 0.5))
    let h = f32(u32(area.height + 0.5))
    let x0 = area.x
    let y0 = area.y
    let line = native_line(d.kind)
    let baked = native_face(d.kind)
    try ring_rect(b, x0 + 1.0, y0 + 1.0, w - 2.0, h - 2.0, d.face)
    try ring_rect(b, x0 + 6.0, y0, w - 12.0, 1.0, line)
    try ring_rect(b, x0 + 6.0, y0 + h - 1.0, w - 12.0, 1.0, native_shadow(d.kind))
    try ring_rect(b, x0, y0 + 6.0, 1.0, h - 12.0, line)
    try ring_rect(b, x0 + w - 1.0, y0 + 6.0, 1.0, h - 12.0, line)
    let cells = native_corners(d.kind)
    var c = 0usize
    while c < 4usize {
        let right = c == 1usize || c == 3usize
        let low = c >= 2usize
        var ox: f32 = 0.0
        var oy: f32 = 0.0
        if right { ox = w - 6.0 }
        if low { oy = h - 6.0 }
        var k = 0usize
        while k < 36usize {
            var at = k
            if low { at = 36usize + k }
            var v = cells[at]
            let i = k % 6usize
            let j = k / 6usize
            var px = f32(i)
            if right { px = f32(5usize - i) }
            if v == baked { v = d.face }
            if v != 0xFF202020u32 { try ring_rect(b, x0 + ox + px, y0 + oy + f32(j), 1.0, 1.0, v) }
            k += 1usize
        }
        c += 1usize
    }
    ret ok
}

// The native dark focus rectangle: a one pixel dotted line two pixels inside the box, the pixels alternating between the face
// inverted (#CCCCCC on #333333) and the face xor #20 (#131313), by (x + y) parity (button-focus, button-hover-pressed).
fn focus_paint_native(d: *const FocusDots, b: *scene.Builder, area: geometry.Rect) -> err {
    let w = i32(area.width + 0.5)
    let h = i32(area.height + 0.5)
    var face = 0x333333u32
    if d.pressed { face = 0x666666u32 }
    let on = (face ^ 0xFFFFFFu32) & 0xFFFFFFu32
    let off = (face ^ 0x202020u32) & 0xFFFFFFu32
    var x: i32 = 2
    while x <= w - 3 {
        var top = off
        if (x + 2) % 2 == 0 { top = on }
        var low = off
        if (x + h - 3) % 2 == 0 { low = on }
        try ring_rect(b, area.x + f32(x), area.y + 2.0, 1.0, 1.0, top)
        try ring_rect(b, area.x + f32(x), area.y + f32(h - 3), 1.0, 1.0, low)
        x += 1
    }
    var y: i32 = 3
    while y <= h - 4 {
        var left = off
        if (2 + y) % 2 == 0 { left = on }
        var right = off
        if (w - 3 + y) % 2 == 0 { right = on }
        try ring_rect(b, area.x + 2.0, area.y + f32(y), 1.0, 1.0, left)
        try ring_rect(b, area.x + f32(w - 3), area.y + f32(y), 1.0, 1.0, right)
        y += 1
    }
    ret ok
}

// ---- Windows light, crisp: the ring of the true 1:1 v3 captures ----------------------------------------------------------------
// docs/ui/looks/ref/windows-1to1 shows v3's TcxButton as the native theme draws it at 96 dpi: a box W - 2 by H - 2, one pixel rails
// (the line colour on top and at the sides, a darker line on the bottom row), the face between, and four 6 x 6 anti-aliased corners. Every
// position and every state of the captures shows the same corners (24 identical pressed buttons), so there is no sub-pixel phase.
// The corners are painted from a radius 4 quarter circle (crisp_tile); everything else is drawn.

// The line colour of the sides and top, and of the bottom row, of a ring kind (0 rest, 1 accent, 2 disabled, 3 pressed).
fn crisp_line(kind: u32) -> u32 {
    if kind == 1u32 { ret 0x0078D4u32 }
    if kind == 2u32 { ret 0xE9E9E9u32 }
    if kind == 3u32 { ret 0x005499u32 }
    ret 0xD0D0D0u32
}

fn crisp_bottom(kind: u32) -> u32 {
    if kind == 1u32 { ret 0x006BBEu32 }
    if kind == 2u32 { ret 0xE9E9E9u32 }
    if kind == 3u32 { ret 0x005499u32 }
    ret 0xBABABAu32
}

// The corner tile of a ring: the accent ring on the hover face (#E0EEF9) is the hover ring.
// The share of a pixel an outer or inner corner curve covers: the rounded rectangle's corner quarter circle of radius `r` about (x0 + r, x0 + r), 8 x 8 samples.
fn corner_cover(px: usize, py: usize, x0: f32, r: f32) -> f32 {
    var hits = 0i64
    var sy = 0i64
    while sy < 8i64 {
        var sx = 0i64
        while sx < 8i64 {
            let x = f32(px) + (f32(sx) + 0.5) / 8.0
            let y = f32(py) + (f32(sy) + 0.5) / 8.0
            if x >= x0 && y >= x0 {
                var inside = true
                if x < x0 + r && y < x0 + r {
                    let dx = x - x0 - r
                    let dy = y - x0 - r
                    if dx * dx + dy * dy > r * r { inside = false }
                }
                if inside { hits += 1i64 }
            }
            sx += 1i64
        }
        sy += 1i64
    }
    ret f32(hits) / 64.0
}

fn channel_mix(a: u32, b: u32, share: f32) -> u32 {
    ret u32(f32(a) * (1.0 - share) + f32(b) * share + 0.5)
}

// The four 6 x 6 corners of a ring, painted from a radius 4 quarter circle: the line colour on the outer ring, the face inside.
fn crisp_tile(kind: u32, face: u32) -> [144]u32 {
    var out: [144]u32 = zero
    var c = 0usize
    while c < 4usize {
        var ink = crisp_line(kind)
        if c >= 2usize { ink = crisp_bottom(kind) }
        var k = 0usize
        while k < 36usize {
            var px = k % 6usize
            var py = k / 6usize
            if c == 1usize || c == 3usize { px = 5usize - px }
            if c >= 2usize { py = 5usize - py }
            let outer = corner_cover(px, py, 0.0, 4.0)
            if outer > 0.0 {
                let inner = corner_cover(px, py, 1.0, 3.0)
                let share = inner / outer
                let r = channel_mix((ink >> 16u32) & 255u32, (face >> 16u32) & 255u32, share)
                let g = channel_mix((ink >> 8u32) & 255u32, (face >> 8u32) & 255u32, share)
                let bl = channel_mix(ink & 255u32, face & 255u32, share)
                let alpha = u32(outer * 255.0 + 0.5)
                out[c * 36usize + k] = (alpha << 24u32) | (r << 16u32) | (g << 8u32) | bl
            }
            k += 1usize
        }
        c += 1usize
    }
    ret out
}

// The origin of a crisp ring on whole device pixels: a box centred by its parent (an odd height in an even room) lands on a half pixel, and
// v3's buttons never do; a half pixel goes up and left, as the captures' integer layouts would put it.
fn crisp_origin(b: *scene.Builder, v: f32) -> f32 {
    ret winpx.edge(v - 0.01, scene.builder_scale(b))
}

fn ring_paint_crisp(d: *const Ring, b: *scene.Builder, area: geometry.Rect) -> err {
    let w = f32(u32(area.width + 0.5))
    let h = f32(u32(area.height + 0.5))
    let x0 = crisp_origin(b, area.x)
    let y0 = crisp_origin(b, area.y)
    let line = crisp_line(d.kind)
    let bottom = crisp_bottom(d.kind)
    try ring_rect(b, x0 + 6.0, y0 + 1.0, w - 12.0, h - 2.0, d.face)
    try ring_rect(b, x0 + 1.0, y0 + 6.0, 5.0, h - 12.0, d.face)
    try ring_rect(b, x0 + w - 6.0, y0 + 6.0, 5.0, h - 12.0, d.face)
    try ring_rect(b, x0 + 6.0, y0, w - 12.0, 1.0, line)
    try ring_rect(b, x0 + 6.0, y0 + h - 1.0, w - 12.0, 1.0, bottom)
    try ring_rect(b, x0, y0 + 6.0, 1.0, h - 12.0, line)
    try ring_rect(b, x0 + w - 1.0, y0 + 6.0, 1.0, h - 12.0, line)
    let tile = crisp_tile(d.kind, d.face)
    var c = 0usize
    while c < 4usize {
        var ox: f32 = 0.0
        var oy: f32 = 0.0
        if c == 1usize || c == 3usize { ox = w - 6.0 }
        if c >= 2usize { oy = h - 6.0 }
        var k = 0usize
        while k < 36usize {
            let value = tile[c * 36usize + k]
            if value != 0u32 { try ring_rect(b, x0 + ox + f32(k % 6usize), y0 + oy + f32(k / 6usize), 1.0, 1.0, value) }
            k += 1usize
        }
        c += 1usize
    }
    ret ok
}

// v3's focus rectangle (DrawFocusRect, an XOR): a one pixel dotted line two pixels inside the box, every other pixel the colour inverted,
// the pixels with x + y odd (from the box's corner); the four corners of the rectangle are never dots.
fn focus_paint_crisp(d: *const FocusDots, b: *scene.Builder, area: geometry.Rect) -> err {
    let w = i32(area.width + 0.5)
    let h = i32(area.height + 0.5)
    let x0 = crisp_origin(b, area.x)
    let y0 = crisp_origin(b, area.y)
    let ink = (d.face ^ 0xFFFFFFu32) & 0xFFFFFFu32
    var x: i32 = 3
    while x <= w - 4 {
        if (x + 2) % 2 == 1 { try ring_rect(b, x0 + f32(x), y0 + 2.0, 1.0, 1.0, ink) }
        if (x + h - 3) % 2 == 1 { try ring_rect(b, x0 + f32(x), y0 + f32(h - 3), 1.0, 1.0, ink) }
        x += 1
    }
    var y: i32 = 3
    while y <= h - 4 {
        if (2 + y) % 2 == 1 { try ring_rect(b, x0 + 2.0, y0 + f32(y), 1.0, 1.0, ink) }
        if (w - 3 + y) % 2 == 1 { try ring_rect(b, x0 + f32(w - 3), y0 + f32(y), 1.0, 1.0, ink) }
        y += 1
    }
    ret ok
}
