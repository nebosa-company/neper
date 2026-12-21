// The Linux look's drawn pieces over a boxed list card (libadwaita 1.5): the card's rim and shadow, the 20 px check box, the switch's knob shade
// and the column view's scroll glow, all computed (fitted to the GTK captures in docs/ui/looks/ref/linux), none baked.

use e.gfx.geometry
use e.gfx.paint
use e.gfx.scene
use e.math
use e.mem
use e.ui.layout as ui_layout
use e.ui.gridlook as gl
use e.ui.linuxshadow_l2 as linuxshadow
use e.ui.style
use e.ui.winpx
use e.ui.widget



fn corners_measure(ctx: *void, limits: ui_layout.Constraints) -> geometry.Size {
    ret geometry.Size { width: 0.0, height: 0.0 }
}

// The 20 x 20 check button box of the boxed list (libadwaita 1.5), ticked or not, drawn at 100 %: a rounded square of radius 6.07 (the dark one's
// unticked rim 5.2) over the page colour; unticked it is a 2 px rim in black 12 % (Light) or white 17 % (Dark) round nothing, ticked it is filled
// #3584E4 with a white check, the polyline (4.98, 10.28), (8.74, 14.20), (15.29, 6.82) 2.52 px wide. Fitted to the GTK captures' boxed list.
type CheckBox = struct { dark: bool, checked: bool }

fn rgb_mix(face: u32, ink: u32, cover: f32) -> u32 {
    var out = 0u32
    var c = 0u32
    while c < 3u32 {
        let sh = c * 8u32
        let f = f32((face >> sh) & 255u32)
        let k = f32((ink >> sh) & 255u32)
        out = out | (u32(i32(f + (k - f) * cover + 0.5)) << sh)
        c += 1u32
    }
    ret out
}

fn check_dist2(x: f32, y: f32, ax: f32, ay: f32, bx: f32, by: f32) -> f32 {
    let dx = bx - ax
    let dy = by - ay
    var t = ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)
    if t < 0.0 { t = 0.0 }
    if t > 1.0 { t = 1.0 }
    let ex = x - (ax + t * dx)
    let ey = y - (ay + t * dy)
    ret ex * ex + ey * ey
}

// The share of pixel (px, py) the check covers (8 x 8 samples).
fn check_cover(px: usize, py: usize) -> f32 {
    var hits = 0i64
    var sy = 0i64
    while sy < 8i64 {
        var sx = 0i64
        while sx < 8i64 {
            let x = f32(px) + (f32(sx) + 0.5) / 8.0
            let y = f32(py) + (f32(sy) + 0.5) / 8.0
            var d = check_dist2(x, y, 4.983, 10.282, 8.738, 14.195)
            let e = check_dist2(x, y, 8.738, 14.195, 15.291, 6.824)
            if e < d { d = e }
            if d <= 1.2585 * 1.2585 { hits += 1i64 }
            sx += 1i64
        }
        sy += 1i64
    }
    ret f32(hits) / 64.0
}

fn check_box_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    if scene.builder_scale(b) != 1.0 { ret ok }
    let k = mem.cast[*CheckBox](ctx)
    let ox = f32(i32(area.x + 0.5))
    let oy = f32(i32(area.y + 0.5))
    var page = 0xFFFFFFu32
    var rim = 0xE1E1E1u32
    var outer: f32 = 6.07
    var inner: f32 = 4.11
    if k.dark {
        page = 0x242424u32
        rim = 0x525252u32
        if !k.checked {
            outer = 5.2
            inner = 4.9
        }
    }
    var py = 0usize
    while py < 20usize {
        var px = 0usize
        while px < 20usize {
            let whole = gl.rrect_cover(0.0, 0.0, 20.0, 20.0, outer, 0.0, px, py)
            if whole > 0.0 {
                if k.checked {
                    let blue = rgb_mix(page, 0x3584E4u32, whole)
                    try winpx.fill(b, ox + f32(px), oy + f32(py), 1.0, 1.0, style.hex_raw(rgb_mix(blue, 0xFFFFFFu32, check_cover(px, py))))
                } else {
                    let ring = whole - gl.rrect_cover(2.0, 2.0, 18.0, 18.0, inner, 0.0, px, py)
                    if ring > 0.0 { try winpx.fill(b, ox + f32(px), oy + f32(py), 1.0, 1.0, style.hex_raw(rgb_mix(page, rim, ring))) }
                }
            }
            px += 1usize
        }
        py += 1usize
    }
    ret ok
}

fn check_box_node(a: *mem.Arena, dark: bool, checked: bool) -> (widget.Node, err) {
    let (made, made_error) = mem.alloc[CheckBox](a, 1usize)
    if made_error != ok { ret (zero, made_error) }
    made[0usize] = CheckBox { dark: dark, checked: checked }
    var s = style.defaults()
    s.width = style.Length { Px: 20.0 }
    s.height = style.Length { Px: 20.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&made[0usize]), measure: corners_measure, paint: check_box_paint, state: widget.bytes_of[CheckBox](&made[0usize]) } }, style: s, children: none }, ok)
}

// The overlay scroll bar of the column view at the scrolled window's right edge, drawn: `body` high (the rows' area), 53 wide, its thumb
// `thumb` long from the top. The thumb is an ellipse 3.7 px across the edge, half cut off by it, and the soft shade round it a cone,
// 50 px wide at its tip, down to nothing at the thumb's length; fitted to the column view of docs/ui/looks/ref/linux (the shade is the
// grey distance from the view colour per pixel: black over the white view (Light), white over the dark one).
type Scroll = struct { dark: bool, body: f32, thumb: f32 }

fn scroll_level(k: *Scroll, px: f32, py: f32) -> f32 {
    var cone: f32 = 50.0
    var peak: f32 = 10.231
    var tip: f32 = 23.321
    var rim: f32 = 53.836
    var soft: f32 = 0.694
    var across: f32 = 3.687
    if k.dark {
        cone = 50.89
        peak = 11.233
        tip = 26.558
        rim = 53.86
        soft = 0.682
        across = 3.698
    }
    let half = k.thumb * 0.5
    let ey = (py - half) / half
    let dx = (px - 53.0) / cone
    let r = math.sqrt[f32](dx * dx + ey * ey)
    var level: f32 = 0.0
    if r < 1.0 { level = peak * (1.0 - r) }
    let ex = (px - rim) / across
    let f = ex * ex + ey * ey - 1.0
    let gx = 2.0 * ex / across
    let gy = 2.0 * ey / half
    let g = math.sqrt[f32](gx * gx + gy * gy)
    var cover: f32 = 0.0
    if g < 0.0001 {
        if f < 0.0 { cover = 1.0 }
    } else {
        cover = math.max[f32](0.0, math.min[f32](1.0, 0.5 - f / g / soft))
    }
    ret level + tip * cover
}

// The scroll glow, a run of equal pixels in a row as one rectangle.
fn glow_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let k = mem.cast[*Scroll](ctx)
    let ox = f32(i32(area.x + 0.5))
    let oy = f32(i32(area.y + 0.5))
    let rows = i32(k.body + 0.5)
    var levels: [53]u8 = zero
    var y: i32 = 0
    while y < rows {
        var x = 0usize
        while x < 53usize {
            levels[x] = u8(math.min[f32](255.0, scroll_level(k, f32(x) + 0.5, f32(y) + 0.5) + 0.5))
            x += 1usize
        }
        x = 0usize
        while x < 53usize {
            let d = levels[x]
            if d == 0u8 {
                x += 1usize
                continue
            }
            var run = 1usize
            while x + run < 53usize && levels[x + run] == d { run += 1usize }
            var shade = paint.rgba(0.0, 0.0, 0.0, f32(d) / 255.0)
            if k.dark { shade = paint.rgba(1.0, 1.0, 1.0, f32(d) / 225.0) }
            try winpx.fill(b, ox + f32(x), oy + f32(y), f32(run), 1.0, shade)
            x += run
        }
        y += 1
    }
    ret ok
}

// The glow of a view `body` high; the capture's thumb fills its track (ponytail: no thumb length from the content and no scroll offset).
fn scroll_glow_node(a: *mem.Arena, dark: bool, body: f32) -> (widget.Node, err) {
    let (made, made_error) = mem.alloc[Scroll](a, 1usize)
    if made_error != ok { ret (zero, made_error) }
    made[0usize] = Scroll { dark: dark, body: body, thumb: body }
    var s = style.defaults()
    s.width = style.Length { Px: 53.0 }
    s.height = style.Length { Px: body }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&made[0usize]), measure: corners_measure, paint: glow_paint, state: widget.bytes_of[Scroll](&made[0usize]) } }, style: s, children: none }, ok)
}

// The alert card's face and its soft shadow round the box this node fills (the card): drawn by e.ui.linuxshadow_l2.
fn alert_shadow_node(a: *mem.Arena, w: f32, h: f32, face: paint.Color) -> (widget.Node, err) {
    let (node, node_error) = linuxshadow.card_node(a, w, h, face)
    ret (node, node_error)
}

// The shade of an AdwSwitch's knob, on (the switch is 46 x 28 with it): the knob is the 20 px disc at (23, 3), its shadow one layer, black 18 % blurred by a
// Gaussian of 1.43 px and 2.13 px down (a fit of the capture's switch, rms 2 levels of 255; both themes). It is laid between the track and the knob.
fn switch_shade_node(a: *mem.Arena) -> (widget.Node, err) {
    var sh: linuxshadow.Shade = zero
    sh.rl = 23.0
    sh.rt = 3.0
    sh.rw = 20.0
    sh.rh = 20.0
    sh.radius = 10.0
    sh.margin = 8.0
    sh.count = 1usize
    sh.layers[0usize] = linuxshadow.Layer { oy: 2.13, spread: 0.0, sigma: 1.43, alpha: 0.18 }
    let (made, made_error) = linuxshadow.made_node(a, sh, 0.0, 0.0)
    ret (made, made_error)
}

// The card's rim and shadow, round the `w` x `h` card this node fills (it paints outside the card only, 8 px round it, so the strip above a list's top
// edge and the corners show it): two layers, a rim 1 px out that is black 8.8 % (Light) or 13 % (Dark) and a soft shade 1.8 px down, fitted to the
// boxed list's corners and the glow over its top edge (rms 1.0 and 0.45 levels of 255).
fn corners_node(a: *mem.Arena, w: f32, h: f32, dark: bool) -> (widget.Node, err) {
    var sh: linuxshadow.Shade = zero
    sh.rw = w
    sh.rh = h
    sh.margin = 8.0
    sh.count = 2usize
    if dark {
        sh.radius = 12.1
        sh.layers[0usize] = linuxshadow.Layer { oy: 0.6474, spread: 0.6706, sigma: 0.7103, alpha: 0.1316 }
        sh.layers[1usize] = linuxshadow.Layer { oy: 1.9165, spread: 1.7108, sigma: 0.3, alpha: 0.0303 }
    } else {
        sh.radius = 11.74
        sh.layers[0usize] = linuxshadow.Layer { oy: 0.6914, spread: 0.9414, sigma: 0.4512, alpha: 0.0879 }
        sh.layers[1usize] = linuxshadow.Layer { oy: 1.7859, spread: 0.3184, sigma: 3.0707, alpha: 0.0397 }
    }
    let (made, made_error) = linuxshadow.made_node(a, sh, w, h)
    ret (made, made_error)
}

// The 4 px above a boxed list's top edge, where the card's shade shows (the card's node paints it): only the room.
fn top_glow_node(a: *mem.Arena, w: f32, dark: bool) -> (widget.Node, err) {
    var s = style.defaults()
    s.width = style.Length { Px: w }
    s.height = style.Length { Px: 4.0 }
    var none: []const widget.Node = zero
    ret (widget.box(0u64, s, none), ok)
}
