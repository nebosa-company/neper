// libadwaita's check and radio marks, drawn: a 14 x 14 icon in a 20 x 20 indicator.

use e.gfx.geometry
use e.gfx.paint
use e.gfx.scene
use e.math
use e.mem
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.widget

error TooLarge

type Mark = struct { color: paint.Color, kind: u8 }

fn measure(ctx: *void, limits: ui_layout.Constraints) -> geometry.Size {
    ret geometry.Size { width: 14.0, height: 14.0 }
}

fn seg_dist(px: f32, py: f32, ax: f32, ay: f32, bx: f32, by: f32) -> f32 {
    let dx = bx - ax
    let dy = by - ay
    var t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)
    if t < 0.0 { t = 0.0 }
    if t > 1.0 { t = 1.0 }
    let ex = px - (ax + t * dx)
    let ey = py - (ay + t * dy)
    ret math.sqrt[f32](ex * ex + ey * ey)
}

// Whether the 14 x 14 icon (1 px = 1 unit) covers the point: the bullet is the disc of radius 3.975 at (7.005, 7.005), the tick the 2.5 wide
// round-capped polyline (1.927, 7.253), (5.739, 11.2), (12.284, 3.832); fitted to libadwaita's two icons (rms 1.4 and 4.7 levels of 255).
fn covers(kind: u8, x: f32, y: f32) -> bool {
    if kind == 1u8 {
        let ex = x - 7.005
        let ey = y - 7.005
        ret ex * ex + ey * ey <= 3.975 * 3.975
    }
    let d1 = seg_dist(x, y, 1.927, 7.253, 5.739, 11.2)
    let d2 = seg_dist(x, y, 5.739, 11.2, 12.284, 3.832)
    ret d1 <= 1.2535 || d2 <= 1.2535
}

fn mark_level(kind: u8, alpha: f32, scale: f32, x: i32, y: i32) -> u8 {
    var hit: i32 = 0
    var k: i32 = 0
    while k < 64 {
        let u = (f32(x) + (f32(k % 8) + 0.5) / 8.0) / scale
        let v = (f32(y) + (f32(k / 8) + 0.5) / 8.0) / scale
        if covers(kind, u, v) { hit += 1 }
        k += 1
    }
    ret u8(f32(hit) / 64.0 * alpha * 255.0 + 0.5)
}

// Each device pixel is the 8 x 8 area coverage of the icon.
fn paint_mark(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let mark = mem.cast[*Mark](ctx)
    let scale = scene.builder_scale(b)
    let ox = math.floor[f32](area.x * scale + 0.5) / scale
    let oy = math.floor[f32](area.y * scale + 0.5) / scale
    let side = i32(14.0 * scale + 0.5)
    var y: i32 = 0
    while y < side {
        var x: i32 = 0
        while x < side {
            let level = mark_level(mark.kind, mark.color.alpha, scale, x, y)
            if level == 0u8 {
                x += 1
                continue
            }
            var run: i32 = 1
            while x + run < side {
                if mark_level(mark.kind, mark.color.alpha, scale, x + run, y) != level { break }
                run += 1
            }
            try scene.push(b, scene.Command { FillRect: scene.FillRect { rect: geometry.Rect { x: ox + f32(x) / scale, y: oy + f32(y) / scale, width: f32(run) / scale, height: 1.0 / scale }, brush: paint.Brush { Solid: paint.Color { red: mark.color.red, green: mark.color.green, blue: mark.color.blue, alpha: f32(level) / 255.0 } } } })
            x += run
        }
        y += 1
    }
    ret ok
}

// The 14 x 14 mark node: `kind` 0 the tick, 1 the bullet.
fn mark_node(a: *mem.Arena, kind: u8, color: paint.Color) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, TooLarge) }
    marks[0usize] = Mark { color: color, kind: kind }
    var s = style.defaults()
    s.width = style.Length { Px: 14.0 }
    s.height = style.Length { Px: 14.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: measure, paint: paint_mark, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: s, children: none }, ok)
}
