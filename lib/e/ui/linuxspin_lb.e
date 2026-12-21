// The Linux look's spinner (libadwaita's process-working-symbolic), drawn: a ring with a fading tail and a round head, turned about its centre by
// the animation; the rest angle is the one the library's still capture shows (130.25 degrees clockwise).

use e.gfx.geometry
use e.gfx.paint
use e.gfx.scene
use e.math
use e.mem
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.widget

error TooLarge

type Spin = struct { ink: paint.Color, turn: f32 }

fn measure(ctx: *void, limits: ui_layout.Constraints) -> geometry.Size {
    ret geometry.Size { width: 32.0, height: 32.0 }
}

// The spinner in its own 32 x 32 units about (16, 16): a ring from radius 7.98 to 13.85 whose ink fades in linearly with the angle (0.132 at 0 degrees,
// 0.0045 a degree, angles counted clockwise from the east, from -90 to 270) up to 271.3 degrees, ending in a round head of radius 2.74 on the ring's
// middle; fitted to libadwaita's process-working-symbolic (rms 3.9 levels of 255).
fn cover_at(x: f32, y: f32) -> f32 {
    let dx = x - 16.0
    let dy = y - 16.0
    let r = math.sqrt[f32](dx * dx + dy * dy)
    var deg = math.atan2[f32](dy, dx) * 57.29578
    if deg < -90.0 { deg += 360.0 }
    if r >= 7.98 && r <= 13.85 && deg <= 271.28 && deg >= -40.0 {
        var a = 0.1322 + 0.0045 * deg
        if a < 0.0 { a = 0.0 }
        if a > 1.0 { a = 1.0 }
        ret a
    }
    let hx: f32 = 16.2439
    let hy: f32 = 5.087
    let ex = x - hx
    let ey = y - hy
    if ex * ex + ey * ey <= 2.7426 * 2.7426 { ret 1.0 }
    ret 0.0
}

fn spin_level(cosine: f32, sine: f32, alpha: f32, scale: f32, x: i32, y: i32) -> u8 {
    var total: f32 = 0.0
    var k: i32 = 0
    while k < 16 {
        let lx = (f32(x) + (f32(k % 4) + 0.5) / 4.0) / scale - 16.0
        let ly = (f32(y) + (f32(k / 4) + 0.5) / 4.0) / scale - 16.0
        total += cover_at(cosine * lx + sine * ly + 16.0, 0.0 - sine * lx + cosine * ly + 16.0)
        k += 1
    }
    ret u8(total / 16.0 * alpha * 255.0 + 0.5)
}

fn paint_spin(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let spin = mem.cast[*Spin](ctx)
    let scale = scene.builder_scale(b)
    let angle = 2.2733 + spin.turn * 6.2831855
    let c = math.cos[f32](angle)
    let s = math.sin[f32](angle)
    let side = i32(32.0 * scale + 0.5)
    var y: i32 = 0
    while y < side {
        var x: i32 = 0
        while x < side {
            let level = spin_level(c, s, spin.ink.alpha, scale, x, y)
            if level == 0u8 {
                x += 1
                continue
            }
            var run: i32 = 1
            while x + run < side {
                if spin_level(c, s, spin.ink.alpha, scale, x + run, y) != level { break }
                run += 1
            }
            try scene.push(b, scene.Command { FillRect: scene.FillRect { rect: geometry.Rect { x: area.x + f32(x) / scale, y: area.y + f32(y) / scale, width: f32(run) / scale, height: 1.0 / scale }, brush: paint.Brush { Solid: paint.Color { red: spin.ink.red, green: spin.ink.green, blue: spin.ink.blue, alpha: f32(level) / 255.0 } } } })
            x += run
        }
        y += 1
    }
    ret ok
}

// A 32 x 32 node painting the spinner at `turn` turns past its rest angle in `ink`.
fn node(a: *mem.Arena, key: widget.Key, ink: paint.Color, turn: f32) -> (widget.Node, err) {
    let (spins, spins_error) = mem.alloc[Spin](a, 1usize)
    if spins_error != ok { ret (zero, TooLarge) }
    spins[0usize] = Spin { ink: ink, turn: turn }
    var s = style.defaults()
    s.width = style.Length { Px: 32.0 }
    s.height = style.Length { Px: 32.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: key, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&spins[0usize]), measure: measure, paint: paint_spin, state: widget.bytes_of[Spin](&spins[0usize]) } }, style: s, children: none }, ok)
}
