// The Windows look's window chrome: the caption's minimise, maximise and close glyphs and the title-bar close tool (looks3), and the
// application's own icon for the caption (`icon_node`, read from the executable's resources).

use e.gfx.geometry
use e.gfx.paint
use e.gfx.scene
use e.mem
use e.os.shell
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.winpx
use e.ui.wintile
use e.ui.widget

fn icon_measure(ctx: *void, limits: ui_layout.Constraints) -> geometry.Size {
    ret geometry.Size { width: 0.0, height: 0.0 }
}

// The application's own icon, 16 x 16, for a Windows caption: the icon the executable's resources carry (`--resources`), none when it has none
// (the node is then an empty 16 x 16 box and `has` says so). Each pixel is 0xAARRGGBB, a share over the caption.
fn icon_node(a: *mem.Arena) -> (widget.Node, bool, err) {
    let (icon, icon_error) = shell.app_icon(a, 16u32)
    if icon_error != ok { ret (zero, false, icon_error) }
    if icon.width != 16u32 || icon.height != 16u32 || icon.pixels.len < 256usize {
        var s = style.defaults()
        s.width = style.Length { Px: 16.0 }
        s.height = style.Length { Px: 16.0 }
        var none: []const widget.Node = zero
        ret (widget.box(0u64, s, none), false, ok)
    }
    let (tile, tile_error) = wintile.tile_node(a, 16usize, 16usize, icon.pixels[0usize..256usize])
    if tile_error != ok { ret (zero, false, tile_error) }
    ret (tile, true, ok)
}

// The minimise, maximise and close glyphs of a 46 x 31 caption button, painted from their geometry the way the live capture antialiases them (each
// pixel by the share of it a shape covers): the dash a 10 x 0.75 rectangle at (16.75, 15.25), the square a one pixel outline about 10 x 10 from
// (16.75, 10.75), the X two butt capped diagonals about 9.8 long and 0.9 wide. `kind` 0 minimise, 1 maximise, 2 close, 3 and 7 the close X of a 33 wide
// caption on an odd pixel, 4 and 5 the dash and square of one, 6 the X of a 46 wide one on an odd pixel, 8 the lone X of a native dark dialog; 16 and up
// the native dark caption, 2 px left and 1 below. `ink` is 0xRRGGBB, `alpha` its opacity.
type Glyph = struct { kind: u32, ink: u32, alpha: f32, width: f32 }

fn glyph_rect(b: *scene.Builder, area: geometry.Rect, x: f32, y: f32, w: f32, h: f32, ink: u32, alpha: f32) -> err {
    var c = style.hex_raw(ink)
    c.alpha = alpha
    ret winpx.fill(b, area.x + x, area.y + y, w, h, c)
}

// The share of the pixel (`px`, `py`) the rectangle from (`x0`, `y0`) to (`x1`, `y1`) covers.
fn rect_share(x0: f32, y0: f32, x1: f32, y1: f32, px: usize, py: usize) -> f32 {
    var lo_x = x0
    if lo_x < f32(px) { lo_x = f32(px) }
    var hi_x = x1
    if hi_x > f32(px) + 1.0 { hi_x = f32(px) + 1.0 }
    var lo_y = y0
    if lo_y < f32(py) { lo_y = f32(py) }
    var hi_y = y1
    if hi_y > f32(py) + 1.0 { hi_y = f32(py) + 1.0 }
    if hi_x <= lo_x || hi_y <= lo_y { ret 0.0 }
    ret (hi_x - lo_x) * (hi_y - lo_y)
}

// The share of the pixel a line `lw` wide from (`ax`, `ay`) to (`bx`, `by`) covers, its ends cut square, 8 x 8 samples.
fn line_cover(ax: f32, ay: f32, bx: f32, by: f32, lw: f32, px: usize, py: usize) -> f32 {
    let dx = bx - ax
    let dy = by - ay
    let len = dx * dx + dy * dy
    var root: f32 = 1.0
    while root * root < len { root += 0.01 }
    var hits = 0i64
    var sy = 0i64
    while sy < 8i64 {
        var sx = 0i64
        while sx < 8i64 {
            let x = f32(px) + (f32(sx) + 0.5) / 8.0
            let y = f32(py) + (f32(sy) + 0.5) / 8.0
            let t = ((x - ax) * dx + (y - ay) * dy) / len
            var across = ((x - ax) * dy - (y - ay) * dx) / root
            if across < 0.0 { across = 0.0 - across }
            if t >= 0.0 && t <= 1.0 && across <= lw * 0.5 { hits += 1i64 }
            sx += 1i64
        }
        sy += 1i64
    }
    ret f32(hits) / 64.0
}

// An X of two diagonals in the box of `cols` x `rows` pixels at (`ox`, `oy`): from (`x0`, `y0`) across `sx` and down `sy` (relative to the box), `lw` wide.
fn glyph_cross(b: *scene.Builder, area: geometry.Rect, ox: f32, oy: f32, cols: usize, rows: usize, x0: f32, y0: f32, sx: f32, sy: f32, lw: f32, ink: u32, alpha: f32) -> err {
    var j = 0usize
    while j < rows {
        var i = 0usize
        while i < cols {
            var share = line_cover(x0, y0, x0 + sx, y0 + sy, lw, i, j)
            let second = line_cover(x0 + sx, y0, x0, y0 + sy, lw, i, j)
            if second > share { share = second }
            if share > 0.0 { try glyph_rect(b, area, ox + f32(i), oy + f32(j), 1.0, 1.0, ink, alpha * share) }
            i += 1usize
        }
        j += 1usize
    }
    ret ok
}

// A square outline `lw` wide, outer corner (`x0`, `y0`) and side `side`, in the box of `cols` x `rows` pixels at (`ox`, `oy`).
fn glyph_square(b: *scene.Builder, area: geometry.Rect, ox: f32, oy: f32, cols: usize, rows: usize, x0: f32, y0: f32, side: f32, lw: f32, ink: u32, alpha: f32) -> err {
    var j = 0usize
    while j < rows {
        var i = 0usize
        while i < cols {
            let share = rect_share(x0, y0, x0 + side, y0 + side, i, j) - rect_share(x0 + lw, y0 + lw, x0 + side - lw, y0 + side - lw, i, j)
            if share > 0.0 { try glyph_rect(b, area, ox + f32(i), oy + f32(j), 1.0, 1.0, ink, alpha * share) }
            i += 1usize
        }
        j += 1usize
    }
    ret ok
}

fn glyph_paint(ctx: *void, b: *scene.Builder, plain_area: geometry.Rect) -> err {
    let g = mem.cast[*Glyph](ctx)
    // round 15: the native dark caption (window-active, dialog-active of ref/windows-native/dark) sets every glyph 2 px left of
    // and 1 px below v3's live windows (a Glyph kind of 16 or more)
    let kind = g.kind % 16u32
    var area = plain_area
    if g.kind >= 16u32 {
        area = geometry.Rect { x: plain_area.x - 2.0, y: plain_area.y + 1.0, width: plain_area.width, height: plain_area.height }
    }
    // the X of a 46 wide button is centred; the odd and native dark ones sit where the captures put them
    if kind == 2u32 { ret glyph_cross(b, area, f32(u32((g.width - 10.0) * 0.5 + 0.5)), 10.0, 10usize, 11usize, 0.197, 0.751, 9.63, 9.758, 0.933, g.ink, g.alpha) }
    if kind == 8u32 { ret glyph_cross(b, area, 16.0, 10.0, 11usize, 11usize, 0.799, 0.662, 9.858, 10.036, 0.875, g.ink, g.alpha) }
    if kind == 3u32 { ret glyph_cross(b, area, 11.0, 10.0, 12usize, 11usize, 0.763, 0.647, 9.949, 10.002, 0.889, g.ink, g.alpha) }
    if kind == 7u32 { ret glyph_cross(b, area, 11.0, 10.0, 12usize, 11usize, 0.799, 0.675, 9.84, 9.928, 0.847, g.ink, g.alpha) }
    if kind == 6u32 { ret glyph_cross(b, area, 18.0, 10.0, 11usize, 11usize, 0.419, 0.734, 9.803, 9.849, 0.96, g.ink, g.alpha) }
    // the dash: 10 x 0.75 from x 16.75 (the odd caption's from 17), the line 0.75 of a row
    if kind == 4u32 { ret glyph_rect(b, area, 17.0, 15.25, 10.0, 0.75, g.ink, g.alpha) }
    if kind == 0u32 { ret glyph_rect(b, area, 16.75, 15.25, 10.0, 0.75, g.ink, g.alpha) }
    if kind == 5u32 { ret glyph_square(b, area, 17.0, 10.0, 10usize, 11usize, 0.0, 0.757, 9.875, 1.009, g.ink, g.alpha) }
    ret glyph_square(b, area, 16.0, 10.0, 11usize, 11usize, 0.75, 0.75, 9.94, 1.05, g.ink, g.alpha)
}

fn glyph_node(a: *mem.Arena, kind: u32, ink: u32, alpha: f32, width: f32) -> (widget.Node, err) {
    let (gs, gs_error) = mem.alloc[Glyph](a, 1usize)
    if gs_error != ok { ret (zero, gs_error) }
    gs[0usize] = Glyph { kind: kind, ink: ink, alpha: alpha, width: width }
    var s = style.defaults()
    s.width = style.Length { Px: width }
    s.height = style.Length { Px: 31.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&gs[0usize]), measure: icon_measure, paint: glyph_paint, state: widget.bytes_of[Glyph](&gs[0usize]) } }, style: s, children: none }, ok)
}

// ---- looks5: the tool window's close box -----------------------------------------------------------------------------------
// v3's Customization window (a TcxGridBandedTableCustomizationForm) is a tool window: a light caption with the title at x = 8, no
// icon, and a red close box with a white x, 22 x 23 pixels at (142, 7) of the window, from docs/ui/looks/ref/windows/states/
// dialog-customization-rest (opaque pixels over the light caption #F0F4F8; 0 is the caption showing through).
// The red box is drawn: a #C75050 fill with a one pixel frame (#E6CBCE on top, #E6CACD at the right, #D1797A at the left and bottom), softened corners
// and a white X, two diagonals about 4.4 across 1.46 wide with squared ends, from (9.43, 9.90).
fn tool_close_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    try winpx.fill(b, area.x + 2.0, area.y + 2.0, 19.0, 19.0, style.hex(0xC75050u32))
    try winpx.fill(b, area.x + 2.0, area.y + 1.0, 19.0, 1.0, style.hex(0xE6CBCEu32))
    try winpx.fill(b, area.x + 21.0, area.y + 2.0, 1.0, 19.0, style.hex(0xE6CACDu32))
    try winpx.fill(b, area.x + 1.0, area.y + 2.0, 1.0, 19.0, style.hex(0xD1797Au32))
    try winpx.fill(b, area.x + 2.0, area.y + 21.0, 19.0, 1.0, style.hex(0xD1797Au32))
    try winpx.fill(b, area.x + 1.0, area.y + 1.0, 1.0, 1.0, style.hex(0xE8D5D8u32))
    try winpx.fill(b, area.x + 21.0, area.y + 1.0, 1.0, 1.0, style.hex(0xEDE9EDu32))
    try winpx.fill(b, area.x + 1.0, area.y + 21.0, 1.0, 1.0, style.hex(0xD9989Au32))
    try winpx.fill(b, area.x + 21.0, area.y + 21.0, 1.0, 1.0, style.hex(0xE8D4D8u32))
    ret glyph_cross(b, area, 7.0, 7.0, 9usize, 8usize, 2.427, 2.901, 4.42, 4.197, 1.463, 0xFFFFFFu32, 1.0)
}

fn tool_close_node() -> widget.Node {
    var s = style.defaults()
    s.width = style.Length { Px: 22.0 }
    s.height = style.Length { Px: 23.0 }
    var none: []const widget.Node = zero
    var state: []const u8 = zero
    ret widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: zero, measure: icon_measure, paint: tool_close_paint, state: state } }, style: s, children: none }
}
