// The About window (v3's TAboutForm): a two-tab page control, MTG Studio (the product, its version, two hot-links and the
// artwork in a framed panel) and Details (v3 shows about.html in an embedded browser; `e.ui.html_view` draws the page the
// application hands in), and OK. The application supplies the version, the artwork's texture and the details page.
use e.mem
use e.gfx.paint
use e.gfx.scene
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.html_view as view
use e.ui.layout as ui_layout
use e.ui.style
use mtg.apptheme
use e.ui.widget

// What the window shows: the chosen tab, the version line, the artwork (generation 0 = none yet), the Details page.
type About = struct { tab: u8, version: str, logo: scene.TextureId, page: *view.View }

// A tab's tap: which About, which tab.
type Pick = struct { about: *About, index: u8 }

fn width() -> f32 { ret 436.0 }
fn body_h() -> f32 { ret 333.0 }
fn page_w() -> f32 { ret 434.0 }
fn page_h() -> f32 { ret 268.0 }

fn pick_tab(ctx: *void) -> err {
    let p = mem.cast[*Pick](ctx)
    p.about.tab = p.index
    ret ok
}

fn placed(a: *mem.Arena, x: f32, y: f32, node: widget.Node) -> widget.Node {
    ret dg.st_place(a, x, y, node)
}

// A TcxLabel of the form: Tahoma, centred on a whole pixel in a box `box_w` wide; `phase` is the DPI-scaled form's underline phase.
fn label(a: *mem.Arena, grid: *dg.Grid, text: str, size: f32, weight: u32, ink: u32, underline: bool, box_w: f32, phase: f32) -> (widget.Node, err) {
    let (node, node_error) = control.windows_label_faced(a, grid.theme, text, size, weight, style.hex(ink), underline, 0.0, 8u32, box_w, phase, false)
    ret (node, node_error)
}

// The page control's two tabs on the white band above the sheet.
fn tabs(a: *mem.Arena, grid: *dg.Grid, ab: *About) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (picks, picks_error) = mem.alloc[widget.Submit](a, 2usize)
    if picks_error != ok { ret (zero, control.TooLarge) }
    let (taps, taps_error) = mem.alloc[Pick](a, 2usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 2usize {
        taps[i] = Pick { about: ab, index: u8(i) }
        picks[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: pick_tab }
        i += 1usize
    }
    let labels: [2]str = [2]str{ "&MTG Studio", "D&etails" }
    let (strip, strip_error) = control.tabs_of(a, grid.key + dg.MENU_KEY + 853300u64, &wt, labels[0usize..2usize], usize(ab.tab), picks[0usize..2usize], control.tabs_options())
    if strip_error != ok { ret (zero, strip_error) }
    var outer = control.sized_style(width(), 24.0)
    outer.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    ret (widget.stack(0u64, outer, dg.one(a, placed(a, 0.0, -1.0, strip))), ok)
}

// The artwork panel: the picture, 202 x 276 at (-2, -7) of a 202 x 270 panel that clips it, and the panel's 1 px frame.
fn artwork(a: *mem.Arena, grid: *dg.Grid, ab: *About) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (picture, picture_error) = control.image(a, 0u64, ab.logo, 202.0, 276.0, .Fill, "")
    if picture_error != ok { ret (zero, picture_error) }
    parts[0usize] = placed(a, -2.0 + 234.0 * 0.001053, -7.5, picture)
    var n = 1usize
    let xs: [4]f32 = [4]f32{ 0.0, 0.0, 0.0, 201.0 }
    let ys: [4]f32 = [4]f32{ 0.0, 269.0, 0.0, 0.0 }
    let ws: [4]f32 = [4]f32{ 202.0, 202.0, 1.0, 1.0 }
    let hs: [4]f32 = [4]f32{ 1.0, 1.0, 270.0, 270.0 }
    var i = 0usize
    while i < 4usize {
        let (edge, edge_error) = dg.st_rect(a, 0.0, 0.0, ws[i], hs[i], 0x858585u32, 0x858585u32, 0.0)
        if edge_error != ok { ret (zero, edge_error) }
        parts[n] = placed(a, xs[i], ys[i], edge)
        n += 1usize
        i += 1usize
    }
    var box = control.sized_style(202.0, 270.0)
    box.overflow = .Clip
    ret (widget.stack(0u64, box, parts[0usize..n]), ok)
}

// The OK of the form: its default button, focused as the window opens (ActiveControl = btnOK). The form is DPI scaled: the button and its
// focus ring sit at sub-pixel phases that grow with the position (the factors of the looks sheet's About, measured on the capture).
fn default_button(a: *mem.Arena, grid: *dg.Grid, text: str, key: u64, tap: *dg.DesignTap) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (act, act_error) = mem.alloc[widget.Submit](a, 1usize)
    if act_error != ok { ret (zero, control.TooLarge) }
    act[0usize] = widget.Submit { ctx: mem.cast[*void](tap), invoke: dg.on_design_press }
    var o = control.button_options()
    o.variant = .Default
    o.scaled = true
    o.focused = true
    o.shift_x = 360.0 * 0.001053
    o.shift_y = 334.0 * 0.001377
    o.ring_x = 360.0 * 0.000995
    o.ring_y = 334.0 * 0.000928
    let none = style.Corners { top_left: 0.0, top_right: 0.0, bottom_right: 0.0, bottom_left: 0.0 }
    let (button, button_error) = control.windows_button(a, key, &wt, text, zero, false, true, false, none, &act[0usize], o)
    ret (button, button_error)
}

// The panel of the window: the title bar and the 436 x 333 client, every control at v3's design position.
fn about_panel(a: *mem.Arena, grid: *dg.Grid, ab: *About) -> (widget.Node, err) {
    let (title, title_error) = dg.window_title(a, grid, 2u8, "About MTG Studio", width(), 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 12usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    let (strip, strip_error) = tabs(a, grid, ab)
    if strip_error != ok { ret (zero, strip_error) }
    parts[n] = strip
    n += 1usize
    if ab.tab == 0u8 {
        let (product, product_error) = label(a, grid, "MTG Studio", 21.0, 700u32, 0x336CCCu32, false, 202.0, 0.0)
        if product_error != ok { ret (zero, product_error) }
        parts[n] = placed(a, 10.0, 31.0, product)
        n += 1usize
        let (version, version_error) = label(a, grid, ab.version, 13.0, 700u32, 0x000000u32, false, 202.0, 0.0)
        if version_error != ok { ret (zero, version_error) }
        parts[n] = placed(a, 10.0, 57.0, version)
        n += 1usize
        let (support, support_error) = label(a, grid, "Send email to Support", 11.0, 400u32, 0x336CCCu32, true, 205.0, 0.59)
        if support_error != ok { ret (zero, support_error) }
        parts[n] = placed(a, 7.0, 239.0, support)
        n += 1usize
        let (home, home_error) = label(a, grid, "https://mtg.studio", 11.0, 400u32, 0x336CCCu32, true, 202.0, 0.61)
        if home_error != ok { ret (zero, home_error) }
        parts[n] = placed(a, 10.0, 262.0, home)
        n += 1usize
        let (logo, logo_error) = artwork(a, grid, ab)
        if logo_error != ok { ret (zero, logo_error) }
        parts[n] = placed(a, 234.0, 25.0, logo)
        n += 1usize
    } else if mem.address_of(ab.page) != 0usize {
        var page_box = control.sized_style(page_w() - 15.0, page_h())
        var bar_box = control.sized_style(15.0, page_h())
        let (canvas, canvas_error) = mem.alloc[widget.Node](a, 1usize)
        if canvas_error != ok { ret (zero, control.TooLarge) }
        canvas[0usize] = widget.Node { key: 0u64, kind: widget.Kind { Custom: view.custom(ab.page) }, style: page_box, children: zero }
        parts[n] = placed(a, 1.0, 25.0, widget.region(grid.key + dg.MENU_KEY + 853301u64, view.region(ab.page), page_box, canvas[0usize..1usize]))
        n += 1usize
        let (bar, bar_error) = mem.alloc[widget.Node](a, 1usize)
        if bar_error != ok { ret (zero, control.TooLarge) }
        bar[0usize] = widget.Node { key: 0u64, kind: widget.Kind { Custom: view.scrollbar(ab.page) }, style: bar_box, children: zero }
        parts[n] = placed(a, 1.0 + page_w() - 15.0, 25.0, widget.region(grid.key + dg.MENU_KEY + 853302u64, view.scrollbar_region(ab.page), bar_box, bar[0usize..1usize]))
        n += 1usize
    }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 1usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    taps[0usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 0usize }
    let (ok_button, ok_error) = default_button(a, grid, "OK", grid.key + dg.MENU_KEY + 853303u64, &taps[0usize])
    if ok_error != ok { ret (zero, ok_error) }
    parts[n] = placed(a, 352.0, 303.0, ok_button)
    n += 1usize
    var body_box = control.sized_style(width(), body_h())
    body_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    let body = widget.stack(0u64, body_box, parts[0usize..n])
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    rows[0usize] = title
    rows[1usize] = body
    var frame_box = control.sized_style(width() + 2.0, 366.0)
    frame_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    frame_box.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    frame_box.padding = style.EdgeLengths { left: style.Length { Px: 2.0 }, top: style.Length { Px: 2.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame_box, rows[0usize..2usize]), ok)
}
