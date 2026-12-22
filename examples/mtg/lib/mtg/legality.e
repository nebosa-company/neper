// The Deck Legality window (v3's TDeckLegalityForm): twelve format buttons in a group box, a sunken panel holding the
// verdict as an HTML page (v3 shows it in an embedded browser; here `e.ui.html_view` draws the same page), and a Help
// button, the date of the format data and Close under it. The application hands in the verdict (`Legality`); the
// rules engine that makes it is the application's and is not here.
use e.mem
use e.str
use e.gfx.paint
use e.text.fontset as fontset
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.html_view as view
use e.ui.layout as ui_layout
use e.ui.style
use mtg.apptheme
use e.ui.widget

type Rule = struct { passed: bool, text: str }

// What the page shows: the format name, the verdict, the rules in order, the date of the data, the page itself.
type Legality = struct { format: str, legal: bool, n: usize, rules: [16]Rule, updated: str, page: *view.View }

fn width() -> f32 { ret 539.0 }
fn body_h() -> f32 { ret 447.0 }
fn page_w() -> f32 { ret 514.0 }
fn page_h() -> f32 { ret 293.0 }

// v3's CSS classes: bold green `Passed.`, bold dark red `NOT LEGAL`, the body in 13 px Arial.
fn page_html(a: *mem.Arena, lg: *const Legality) -> (str, err) {
    let (b, b_error) = str.builder(a, 8192usize)
    if b_error != ok { ret ("", b_error) }
    var out = b
    try str.push(&out, "<html><head><style>body{margin:0;padding:16px 0 4px 6px;font:11px/13px Verdana,Arial,sans-serif;color:#000}b.ok{color:#008000}b.bad{color:#800000}b.n{color:#000}p{margin:0}</style></head><body>")
    try str.push(&out, "<p>Deck Legality for <b class=n>")
    try str.push(&out, lg.format)
    try str.push(&out, "</b> format - ")
    if lg.legal { try str.push(&out, "<b class=ok>LEGAL</b>") } else { try str.push(&out, "<b class=bad>NOT LEGAL</b>") }
    try str.push(&out, "</p>")
    var i = 0usize
    while i < lg.n {
        try str.push(&out, "<p")
        if i == 0usize { try str.push(&out, " style=\"margin-top:12px\"") }
        try str.push(&out, ">Rule ")
        try str.push_i64(&out, i64(i + 1usize))
        try str.push(&out, ": ")
        if lg.rules[i].passed { try str.push(&out, "<b class=ok>Passed.</b> ") } else { try str.push(&out, "<b class=bad>Failed.</b> ") }
        try str.push(&out, lg.rules[i].text)
        try str.push(&out, "</p>")
        i += 1usize
    }
    try str.push(&out, "</body></html>")
    ret (str.done(&out), ok)
}

// Opens the page over `lg` in `a`, which the caller keeps for as long as the window may be shown.
fn open_page(a: *mem.Arena, lg: *Legality, fonts: *fontset.Set) -> err {
    let (html, html_error) = page_html(a, lg)
    if html_error != ok { ret html_error }
    let no_sheets = apptheme.sheets()
    let (v, open_error) = view.open(a, html, no_sheets, fonts, view.no_images(), page_w(), page_h())
    if open_error != ok { ret open_error }
    lg.page = v
    ret ok
}

// v3's dialog text: Tahoma 8 pt (11 px, the theme's font 1), on one line.
fn dialog_text(a: *mem.Arena, grid: *dg.Grid, text: str, ink: u32) -> (widget.Node, err) {
    var words = control.text_options()
    words.wrap = .None
    words.size = 11.0
    words.face = 8u32
    let (node, node_error) = control.colored_text(a, 0u64, text, grid.theme, words, gl.rgb(ink))
    ret (node, node_error)
}

fn placed(a: *mem.Arena, x: f32, y: f32, node: widget.Node) -> widget.Node {
    ret dg.st_place(a, x, y, node)
}

// The panel of the window: the title bar and the 539 x 447 body, every control at v3's design position.
fn legality_panel(a: *mem.Arena, grid: *dg.Grid, lg: *Legality) -> (widget.Node, err) {
    let (title, title_error) = dg.window_title(a, grid, 2u8, "Deck Legality", width(), 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 24usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    // the library's group box, "Select Format" on its top line
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = style.windows(.Light)
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    var group = control.group_options()
    group.width = 513.0
    var fill = style.defaults()
    fill.height = style.Length { Px: 68.0 }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, control.TooLarge) }
    held[0usize] = widget.padded(0u64, 0.0, 0.0, 0.0, 0.0, fill, zero)
    let (frame, frame_error) = control.windows_group_box(a, grid.key + dg.MENU_KEY + 853090u64, &wt, "Select Format", group, held[0usize..1usize])
    if frame_error != ok { ret (zero, frame_error) }
    parts[n] = placed(a, 18.0, 7.0, frame)
    n += 1usize
    let names: [12]str = [12]str{ "&Standard", "&Modern", "&Pioneer", "&Legacy", "&Vintage", "&All", "&Pauper", "&2HG", "&Commander", "Comm &1v1", "&Brawl", "P&easant" }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 14usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 12usize {
        taps[i] = dg.DesignTap { grid: grid, kind: 28u8, value: i }
        let (button, button_error) = dg.v3_library_button(a, grid, names[i], grid.key + dg.MENU_KEY + 853000u64 + u64(i), &taps[i], 0.0, 0.0, 0.0)
        if button_error != ok { ret (zero, button_error) }
        parts[n] = placed(a, 33.0 + 81.0 * f32(i % 6usize), 35.0 + 29.0 * f32(i / 6usize), button)
        n += 1usize
        i += 1usize
    }
    // the sunken panel around the page
    let (bevel, bevel_error) = dg.st_rect(a, 0.0, 0.0, 516.0, 295.0, 0xFFFFFFu32, 0xA0A0A0u32, 0.0)
    if bevel_error != ok { ret (zero, bevel_error) }
    parts[n] = placed(a, 15.0, 107.0, bevel)
    n += 1usize
    if mem.address_of(lg.page) != 0usize {
        var page_box = control.sized_style(page_w() - 15.0, page_h())
        var bar_box = control.sized_style(15.0, page_h())
        let (canvas, canvas_error) = mem.alloc[widget.Node](a, 1usize)
        if canvas_error != ok { ret (zero, control.TooLarge) }
        canvas[0usize] = widget.Node { key: 0u64, kind: widget.Kind { Custom: view.custom(lg.page) }, style: page_box, children: zero }
        parts[n] = placed(a, 16.0, 108.0, widget.region(grid.key + dg.MENU_KEY + 853100u64, view.region(lg.page), page_box, canvas[0usize..1usize]))
        n += 1usize
        let (bar, bar_error) = mem.alloc[widget.Node](a, 1usize)
        if bar_error != ok { ret (zero, control.TooLarge) }
        bar[0usize] = widget.Node { key: 0u64, kind: widget.Kind { Custom: view.scrollbar(lg.page) }, style: bar_box, children: zero }
        parts[n] = placed(a, 16.0 + page_w() - 15.0, 108.0, widget.region(grid.key + dg.MENU_KEY + 853101u64, view.scrollbar_region(lg.page), bar_box, bar[0usize..1usize]))
        n += 1usize
    }
    // the foot: Help, the date of the data, Close
    taps[12usize] = dg.DesignTap { grid: grid, kind: 29u8, value: 0usize }
    let (help, help_error) = dg.v3_library_button(a, grid, "Help", grid.key + dg.MENU_KEY + 853200u64, &taps[12usize], 0.0, 0.0, 0.0)
    if help_error != ok { ret (zero, help_error) }
    parts[n] = placed(a, 14.0, 418.0, help)
    n += 1usize
    let (stamp, stamp_error) = dialog_text(a, grid, lg.updated, 0x808080u32)
    if stamp_error != ok { ret (zero, stamp_error) }
    parts[n] = placed(a, 96.0, 421.0, stamp)
    n += 1usize
    taps[13usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 0usize }
    let (close, close_error) = dg.v3_library_button(a, grid, "Close", grid.key + dg.MENU_KEY + 853201u64, &taps[13usize], 0.0, 0.0, 0.0)
    if close_error != ok { ret (zero, close_error) }
    parts[n] = placed(a, 452.0, 418.0, close)
    n += 1usize
    var body_box = control.sized_style(width(), body_h())
    body_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    let body = widget.stack(0u64, body_box, parts[0usize..n])
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    rows[0usize] = title
    rows[1usize] = body
    var frame_box = control.sized_style(width() + 2.0, 480.0)
    frame_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    frame_box.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    frame_box.padding = style.EdgeLengths { left: style.Length { Px: 2.0 }, top: style.Length { Px: 2.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame_box, rows[0usize..2usize]), ok)
}
