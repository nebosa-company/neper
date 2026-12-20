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

// The minimise and maximise glyphs of a 46 x 31 caption button, painted with fractional rectangles the way the live
// capture antialiases them: the dash is 10 x 0.75 at (16.8, 15.25), the square a 1 px outline 10 x 10 at (16.75, 10.75)
// (both 1.25 px left of the button's centre). `kind` 0 minimise, 1 maximise, 2 close; `ink` is 0xRRGGBB, `alpha` its opacity.
type Glyph = struct { kind: u32, ink: u32, alpha: f32, width: f32 }

fn glyph_rect(b: *scene.Builder, area: geometry.Rect, x: f32, y: f32, w: f32, h: f32, ink: u32, alpha: f32) -> err {
    var c = style.hex_raw(ink)
    c.alpha = alpha
    ret winpx.fill(b, area.x + x, area.y + y, w, h, c)
}

// The close X: 10 columns by 11 rows of coverage (0 to 255) at (18, 10) of the 46 x 31 button, from the capture.
fn cross_cover() -> [110]u32 { ret [110]u32{ 50u32, 8u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 8u32, 51u32, 170u32, 128u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 128u32, 170u32, 25u32, 189u32, 128u32, 8u32, 0u32, 0u32, 8u32, 128u32, 189u32, 25u32, 0u32, 25u32, 175u32, 128u32, 0u32, 0u32, 128u32, 175u32, 25u32, 0u32, 0u32, 0u32, 25u32, 189u32, 133u32, 133u32, 189u32, 25u32, 0u32, 0u32, 0u32, 0u32, 0u32, 25u32, 214u32, 214u32, 25u32, 0u32, 0u32, 0u32, 0u32, 0u32, 8u32, 128u32, 200u32, 200u32, 128u32, 8u32, 0u32, 0u32, 0u32, 0u32, 128u32, 175u32, 25u32, 25u32, 175u32, 128u32, 0u32, 0u32, 8u32, 128u32, 189u32, 25u32, 0u32, 0u32, 25u32, 189u32, 128u32, 8u32, 127u32, 175u32, 25u32, 0u32, 0u32, 0u32, 0u32, 25u32, 175u32, 127u32, 154u32, 24u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 25u32, 152u32 } }

fn glyph_paint(ctx: *void, b: *scene.Builder, plain_area: geometry.Rect) -> err {
    let g = mem.cast[*Glyph](ctx)
    // round 15: the native dark caption (window-active, dialog-active of ref/windows-native/dark) sets every glyph 2 px left of
    // and 1 px below v3's live windows (a Glyph kind of 16 or more)
    let kind = g.kind % 16u32
    var area = plain_area
    if g.kind >= 16u32 {
        area = geometry.Rect { x: plain_area.x - 2.0, y: plain_area.y + 1.0, width: plain_area.width, height: plain_area.height }
    }
    if kind == 8u32 {
        // round 15: the native dark dialog's lone close X (dialog-active), 11 x 11 coverage from (16, 10) of the 46 wide button
        let x46 = native_dialog_cross()
        var u = 0usize
        while u < 121usize {
            if x46[u] != 0u32 { try glyph_rect(b, area, 16.0 + f32(u % 11usize), 10.0 + f32(u / 11usize), 1.0, 1.0, g.ink, g.alpha * f32(x46[u]) / 255.0) }
            u += 1usize
        }
        ret ok
    }
    if kind == 2u32 {
        let cover = cross_cover()
        var i = 0usize
        while i < 110usize {
            if cover[i] != 0u32 { try glyph_rect(b, area, f32(u32((g.width - 10.0) * 0.5 + 0.5)) + f32(i % 10usize), 10.0 + f32(i / 10usize), 1.0, 1.0, g.ink, g.alpha * f32(cover[i]) / 255.0) }
            i += 1usize
        }
        ret ok
    }
    // looks4: the dash and the square as per-pixel coverage (0 to 255) of the live active main window caption (white on
    // #1F2022: a full line is 191 = 0.75), 11 columns from x = 16 of the 46 wide button; the square 11 rows from y = 10.
    // looks4: the close X of a 33 wide dialog caption whose button starts on an odd pixel (About, Options) is a half pixel
    // to the left of the one on an even pixel (Search for Card): 12 columns from x = 11 of the button, 11 rows from y = 10.
    if kind == 4u32 {
        var e = 0usize
        while e < 10usize {
            try glyph_rect(b, area, 17.0 + f32(e), 15.0, 1.0, 1.0, g.ink, g.alpha * 191.0 / 255.0)
            e += 1usize
        }
        ret ok
    }
    if kind == 5u32 {
        let box = square_cover_odd()
        var m = 0usize
        while m < 110usize {
            if box[m] != 0u32 { try glyph_rect(b, area, 17.0 + f32(m % 10usize), 10.0 + f32(m / 10usize), 1.0, 1.0, g.ink, g.alpha * f32(box[m]) / 255.0) }
            m += 1usize
        }
        ret ok
    }
    if kind == 6u32 {
        let wide = cross46_cover_odd()
        var n = 0usize
        while n < 121usize {
            if wide[n] != 0u32 { try glyph_rect(b, area, 18.0 + f32(n % 11usize), 10.0 + f32(n / 11usize), 1.0, 1.0, g.ink, g.alpha * f32(wide[n]) / 255.0) }
            n += 1usize
        }
        ret ok
    }
    if kind == 3u32 || kind == 7u32 {
        var odd = cross_cover_odd()
        if kind == 7u32 { odd = cross_cover_odd_active() }
        var k = 0usize
        while k < 132usize {
            if odd[k] != 0u32 { try glyph_rect(b, area, 11.0 + f32(k % 12usize), 10.0 + f32(k / 12usize), 1.0, 1.0, g.ink, g.alpha * f32(odd[k]) / 255.0) }
            k += 1usize
        }
        ret ok
    }
    if kind == 0u32 {
        let dash = dash_cover()
        var d = 0usize
        while d < 11usize {
            try glyph_rect(b, area, 16.0 + f32(d), 15.0, 1.0, 1.0, g.ink, g.alpha * f32(dash[d]) / 255.0)
            d += 1usize
        }
        ret ok
    }
    let square = square_cover()
    var q = 0usize
    while q < 121usize {
        if square[q] != 0u32 { try glyph_rect(b, area, 16.0 + f32(q % 11usize), 10.0 + f32(q / 11usize), 1.0, 1.0, g.ink, g.alpha * f32(square[q]) / 255.0) }
        q += 1usize
    }
    ret ok
}

fn native_dialog_cross() -> [121]u32 { ret [121]u32{ 14u32,39u32,0u32,0u32,0u32,0u32,0u32,0u32,0u32,25u32,44u32,39u32,204u32,75u32,0u32,0u32,0u32,0u32,0u32,25u32,189u32,116u32,0u32,75u32,205u32,65u32,0u32,0u32,0u32,25u32,176u32,130u32,0u32,0u32,0u32,65u32,205u32,75u32,0u32,25u32,189u32,130u32,8u32,0u32,0u32,0u32,0u32,75u32,205u32,76u32,176u32,130u32,0u32,0u32,0u32,0u32,0u32,0u32,0u32,76u32,229u32,164u32,8u32,0u32,0u32,0u32,0u32,0u32,0u32,25u32,176u32,164u32,205u32,65u32,0u32,0u32,0u32,0u32,0u32,25u32,189u32,130u32,8u32,65u32,205u32,75u32,0u32,0u32,0u32,25u32,176u32,130u32,0u32,0u32,0u32,75u32,205u32,65u32,0u32,25u32,189u32,130u32,8u32,0u32,0u32,0u32,0u32,65u32,205u32,74u32,44u32,116u32,0u32,0u32,0u32,0u32,0u32,0u32,0u32,74u32,129u32 } }

fn cross_cover_odd() -> [132]u32 { ret [132]u32{ 14u32, 41u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 26u32, 43u32, 0u32, 39u32, 207u32, 75u32, 0u32, 0u32, 0u32, 0u32, 0u32, 26u32, 189u32, 119u32, 0u32, 0u32, 75u32, 206u32, 67u32, 0u32, 0u32, 0u32, 26u32, 178u32, 130u32, 0u32, 0u32, 0u32, 0u32, 67u32, 206u32, 75u32, 0u32, 26u32, 190u32, 130u32, 9u32, 0u32, 0u32, 0u32, 0u32, 0u32, 75u32, 206u32, 78u32, 178u32, 130u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 78u32, 230u32, 164u32, 9u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 26u32, 178u32, 164u32, 206u32, 67u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 26u32, 190u32, 130u32, 9u32, 67u32, 206u32, 75u32, 0u32, 0u32, 0u32, 0u32, 26u32, 178u32, 130u32, 0u32, 0u32, 0u32, 75u32, 206u32, 67u32, 0u32, 0u32, 26u32, 189u32, 130u32, 9u32, 0u32, 0u32, 0u32, 0u32, 67u32, 206u32, 72u32, 0u32, 46u32, 119u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 73u32, 129u32, 0u32 } }

// looks5: the same X on an ACTIVE caption (white ink: the capture's coverage is not linear in the ink, so the inactive table above
// is up to 5 levels off there): the About, Options, properties and missing-cards dialogs read the same table.
fn cross_cover_odd_active() -> [132]u32 { ret [132]u32{ 14u32, 39u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 24u32, 43u32, 0u32, 39u32, 202u32, 74u32, 0u32, 0u32, 0u32, 0u32, 0u32, 25u32, 188u32, 116u32, 0u32, 0u32, 74u32, 204u32, 65u32, 0u32, 0u32, 0u32, 25u32, 175u32, 129u32, 0u32, 0u32, 0u32, 0u32, 65u32, 204u32, 74u32, 0u32, 25u32, 188u32, 129u32, 8u32, 0u32, 0u32, 0u32, 0u32, 0u32, 74u32, 204u32, 76u32, 175u32, 129u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 76u32, 228u32, 163u32, 8u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 25u32, 175u32, 163u32, 204u32, 65u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 25u32, 188u32, 129u32, 8u32, 65u32, 204u32, 74u32, 0u32, 0u32, 0u32, 0u32, 25u32, 175u32, 129u32, 0u32, 0u32, 0u32, 74u32, 204u32, 65u32, 0u32, 0u32, 24u32, 188u32, 129u32, 8u32, 0u32, 0u32, 0u32, 0u32, 65u32, 204u32, 73u32, 0u32, 44u32, 116u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 74u32, 128u32, 0u32 } }

fn dash_cover() -> [11]u32 { ret [11]u32{ 48u32, 191u32, 191u32, 191u32, 191u32, 191u32, 191u32, 191u32, 191u32, 191u32, 143u32 } }

fn square_cover() -> [121]u32 { ret [121]u32{ 4u32, 47u32, 64u32, 64u32, 64u32, 64u32, 64u32, 64u32, 64u32, 58u32, 12u32, 47u32, 218u32, 171u32, 171u32, 171u32, 171u32, 171u32, 171u32, 171u32, 214u32, 140u32, 64u32, 171u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 98u32, 191u32, 64u32, 171u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 96u32, 191u32, 64u32, 171u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 96u32, 191u32, 64u32, 171u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 96u32, 191u32, 64u32, 171u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 96u32, 191u32, 64u32, 171u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 96u32, 191u32, 64u32, 171u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 97u32, 191u32, 58u32, 214u32, 98u32, 96u32, 96u32, 96u32, 96u32, 96u32, 97u32, 178u32, 175u32, 12u32, 140u32, 191u32, 191u32, 191u32, 191u32, 191u32, 191u32, 191u32, 175u32, 36u32 } }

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

// looks4: the same glyphs of a caption whose buttons start on an odd pixel (the legality dialog, 539 wide): the dash is 10
// full pixels at x = 17 to 26, the square 10 columns from x = 17 and the X 11 columns from x = 18 of the 46 wide button.
fn square_cover_odd() -> [110]u32 { ret [110]u32{ 26u32, 62u32, 64u32, 64u32, 64u32, 64u32, 64u32, 64u32, 62u32, 26u32, 197u32, 185u32, 171u32, 171u32, 171u32, 171u32, 171u32, 171u32, 185u32, 197u32, 227u32, 36u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 33u32, 224u32, 227u32, 36u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 32u32, 223u32, 227u32, 36u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 32u32, 223u32, 227u32, 36u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 32u32, 223u32, 227u32, 36u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 32u32, 223u32, 227u32, 36u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 32u32, 223u32, 227u32, 36u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 32u32, 223u32, 227u32, 126u32, 96u32, 96u32, 96u32, 96u32, 96u32, 96u32, 125u32, 227u32, 79u32, 186u32, 191u32, 191u32, 191u32, 191u32, 191u32, 191u32, 186u32, 79u32 } }
fn cross46_cover_odd() -> [121]u32 { ret [121]u32{ 43u32, 25u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 39u32, 14u32, 116u32, 188u32, 25u32, 0u32, 0u32, 0u32, 0u32, 0u32, 74u32, 202u32, 39u32, 0u32, 129u32, 175u32, 25u32, 0u32, 0u32, 0u32, 65u32, 204u32, 74u32, 0u32, 0u32, 8u32, 129u32, 188u32, 25u32, 0u32, 74u32, 204u32, 65u32, 0u32, 0u32, 0u32, 0u32, 0u32, 129u32, 175u32, 76u32, 204u32, 74u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 8u32, 163u32, 228u32, 76u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 65u32, 204u32, 163u32, 175u32, 25u32, 0u32, 0u32, 0u32, 0u32, 0u32, 74u32, 204u32, 65u32, 8u32, 129u32, 188u32, 25u32, 0u32, 0u32, 0u32, 65u32, 204u32, 74u32, 0u32, 0u32, 0u32, 129u32, 175u32, 25u32, 0u32, 73u32, 204u32, 65u32, 0u32, 0u32, 0u32, 0u32, 8u32, 129u32, 188u32, 24u32, 131u32, 73u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 116u32, 43u32 } }

// ---- looks5: the tool window's close box -----------------------------------------------------------------------------------
// v3's Customization window (a TcxGridBandedTableCustomizationForm) is a tool window: a light caption with the title at x = 8, no
// icon, and a red close box with a white x, 22 x 23 pixels at (142, 7) of the window, from docs/ui/looks/ref/windows/states/
// dialog-customization-rest (opaque pixels over the light caption #F0F4F8; 0 is the caption showing through).
fn tool_close_pixels() -> [506]u32 { ret [506]u32{ 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0xFFE8D5D8u32, 0xFFE6CBCEu32, 0xFFE6CBCEu32, 0xFFE6CBCEu32, 0xFFE6CBCEu32, 0xFFE6CBCEu32, 0xFFE6CBCEu32, 0xFFE6CBCEu32, 0xFFE6CBCEu32, 0xFFE6CBCDu32, 0xFFE6CBCDu32, 0xFFE6CBCDu32, 0xFFE6CBCDu32, 0xFFE6CACDu32, 0xFFE6CACDu32, 0xFFE6CACDu32, 0xFFE6CACDu32, 0xFFE6CACDu32, 0xFFE6CACDu32, 0xFFE6CACDu32, 0xFFEDE9EDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFCB5B5Bu32, 0xFFD57C7Cu32, 0xFFD27171u32, 0xFFC75050u32, 0xFFCB5B5Bu32, 0xFFD57C7Cu32, 0xFFD27171u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFCB5B5Bu32, 0xFFF4DEDEu32, 0xFFFBF4F4u32, 0xFFD27171u32, 0xFFF4DEDEu32, 0xFFFFFFFFu32, 0xFFD27171u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFF4DEDEu32, 0xFFFFFFFFu32, 0xFFFBF4F4u32, 0xFFD27171u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFF4DEDEu32, 0xFFFFFFFFu32, 0xFFFBF4F4u32, 0xFFD27171u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFCB5B5Bu32, 0xFFF4DEDEu32, 0xFFFBF4F4u32, 0xFFD27171u32, 0xFFF4DEDEu32, 0xFFFFFFFFu32, 0xFFD27171u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFCB5B5Bu32, 0xFFD57C7Cu32, 0xFFD27171u32, 0xFFC75050u32, 0xFFCB5B5Bu32, 0xFFD57C7Cu32, 0xFFD27171u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD1797Au32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFC75050u32, 0xFFE6CACDu32, 0u32, 0xFFD9989Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFD1797Au32, 0xFFE8D4D8u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32 } }

fn tool_close_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let pixels = tool_close_pixels()
    var i = 0usize
    while i < 506usize {
        if pixels[i] != 0u32 { try winpx.fill(b, area.x + f32(i % 22usize), area.y + f32(i / 22usize), 1.0, 1.0, style.hex(pixels[i] & 0xFFFFFFu32)) }
        i += 1usize
    }
    ret ok
}

fn tool_close_node() -> widget.Node {
    var s = style.defaults()
    s.width = style.Length { Px: 22.0 }
    s.height = style.Length { Px: 23.0 }
    var none: []const widget.Node = zero
    var state: []const u8 = zero
    ret widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: zero, measure: icon_measure, paint: tool_close_paint, state: state } }, style: s, children: none }
}
