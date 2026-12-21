// The report preview window (v3's TfrxPreviewForm, FastReport's): the flat toolbar of its image list (print, save, find, zoom, page settings, edit,
// the page buttons, the page edit and "of N"), a Close button, the grey workspace with the report's page, the workspace's scroll bar and the
// status bar. Game Rules and the Reports menu's windows are this form over different pages. The application supplies the pages (`lines` of the
// first, the page count); the controls are the library's, the toolbar pictures are FastReport's own (mtg.delphiimg, from frxPreview.res).
use e.mem
use e.gfx.paint
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.layout as ui_layout
use e.ui.navigation
use e.ui.style
use mtg.apptheme
use e.ui.widget
use mtg.delphiimg

// One line of the report page: a bold navy `number` in the first column and `text` in the second; `head` marks a section's title row.
type PageLine = struct { number: str, text: str, head: bool }

// One memo of a report page, as a FastReport band lays it out: a box in the page content's coordinates (px at 96 dpi), its text in the face `face` (a font id
// of the theme: 11 Verdana, 12 Verdana Bold, 13 Arial, 14 Arial Bold) at `size`, `ink` and an optional `fill` (0xRRGGBB), `align` 0 left, 1 centre, 2 right,
// `vcenter` for vaCenter, `frame` the width of a black frame round the box (0 none) and `underline` for the underlined style.
type PageItem = struct { x: f32, y: f32, w: f32, h: f32, text: str, size: f32, face: u32, ink: u32, fill: u32, filled: bool, align: u8, vcenter: bool, frame: f32, underline: bool }

type ReportView = struct { title: str, heading: str, page: usize, pages: usize, lines: []const PageLine, items: []const PageItem, unframed: bool }

fn width() -> f32 { ret 1280.0 }
fn height() -> f32 { ret 729.0 }

fn hex_digit(v: u32) -> u8 {
    if v < 10u32 { ret u8(48u32 + v) }
    ret u8(55u32 + v)
}

// A toolbar picture (a 16 x 16 tile of mtg.delphiimg) as the pixel string the library's pixel glyphs draw.
fn picture(a: *mem.Arena, id: usize) -> (widget.Node, err) {
    var px = delphiimg.img(id)
    let w = delphiimg.img_w(id)
    let h = delphiimg.img_h(id)
    let (buf, buf_error) = mem.alloc[u8](a, w * h * 8usize)
    if buf_error != ok { ret (zero, buf_error) }
    var cell = 0usize
    while cell < w * h {
        let p = px[cell]
        let parts = [4]u32{ (p >> 16u32) & 255u32, (p >> 8u32) & 255u32, p & 255u32, p >> 24u32 }
        var d = 0usize
        while d < 4usize {
            buf[cell * 8usize + d * 2usize] = hex_digit(parts[d] / 16u32)
            buf[cell * 8usize + d * 2usize + 1usize] = hex_digit(parts[d] % 16u32)
            d += 1usize
        }
        cell += 1usize
    }
    let (node, node_error) = gl.pixels(a, buf[0usize..w * h * 8usize], f32(w), f32(h))
    ret (node, node_error)
}

fn rect(x: f32, y: f32, w: f32, h: f32, rgb: u32) -> widget.Node {
    var s = control.sized_style(w, h)
    s.background = paint.Brush { Solid: gl.rgb(rgb) }
    ret widget.positioned(0u64, x, y, s, zero)
}

fn placed(a: *mem.Arena, x: f32, y: f32, node: widget.Node) -> widget.Node {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret node }
    held[0usize] = node
    ret widget.positioned(0u64, x, y, style.defaults(), held[0usize..1usize])
}

fn on_nothing(ctx: *void, value: usize) -> err { ret ok }
fn on_nothing_text(ctx: *void, value: str) -> err { ret ok }
fn on_nothing_submit(ctx: *void) -> err { ret ok }

fn size_of_page() -> usize { ret 1170usize }

// Breaks `text` into the lines a memo `memo` wide holds (a GDI memo wraps at its width less its 2 px gaps), greedily by words at the face's hinted
// advances; answers the line count and fills `out` with the lines.
fn break_lines(a: *mem.Arena, wt: *const control.Theme, text: str, memo: f32, weight: u32, out: []str) -> usize {
    var opts = control.text_options()
    opts.size = 13.0
    opts.face = 13u32
    if weight == 700u32 { opts.face = 14u32 }
    opts.weight = weight
    let (space, _, _, space_error) = control.run_metrics_faced(a, wt, opts, " ")
    if space_error != ok { out[0usize] = text
        ret 1usize }
    var lines = 0usize
    var used: f32 = 0.0
    var start = 0usize
    var from = 0usize
    var i = 0usize
    while i <= text.len {
        if i == text.len || text[i] == 32u8 {
            if i > from {
                let (w, _, _, w_error) = control.run_metrics_faced(a, wt, opts, text[from..i])
                if w_error != ok { out[lines] = text[start..text.len]
                    ret lines + 1usize }
                if used == 0.0 {
                    used = w
                } else if used + space + w <= memo {
                    used = used + space + w
                } else if lines + 1usize < out.len {
                    out[lines] = text[start..from - 1usize]
                    lines += 1usize
                    start = from
                    used = w
                } else {
                    used = used + space + w
                }
            }
            from = i + 1usize
        }
        i += 1usize
    }
    out[lines] = text[start..text.len]
    ret lines + 1usize
}

// The page's rows, as ComprehensiveRules.fr3 lays them out: each row is a band at least 24.567 tall holding the rule id memo (Verdana bold 13, navy, 4.68
// from the band's left, 1.78 below its top) and the rule memo (Arial 13, 604.7 wide at 105.83, 1.46 below the top, growing to fit its lines); a memo's
// text starts 2 px inside it (GapX), its lines are 15 apart and a band is 5 plus 14.6 per line (fitted to the capture).
fn page_rows(a: *mem.Arena, wt: *const control.Theme, rv: *ReportView) -> (widget.Node, err) {
    let (rows, rows_error) = mem.alloc[widget.Node](a, rv.lines.len * 10usize + 1usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    var y: f32 = 0.0
    var n = 0usize
    var i = 0usize
    while i < rv.lines.len {
        let line = rv.lines[i]
        var weight = 400u32
        var face = 13u32
        if line.head {
            weight = 700u32
            face = 14u32
        }
        let (num, num_error) = control.windows_label_faced(a, wt, line.number, 13.0, 700u32, style.hex(0x000080u32), false, 0.0, 12u32, 0.0, 0.0, false)
        if num_error != ok { ret (zero, num_error) }
        rows[n] = placed(a, 4.677 + 2.0, y + 1.78, num)
        n += 1usize
        var broken = [8]str{ "", "", "", "", "", "", "", "" }
        let count = break_lines(a, wt, line.text, 600.725, weight, broken[0usize..8usize])
        var k = 0usize
        while k < count {
            let (text, text_error) = control.windows_label_faced(a, wt, broken[k], 13.0, weight, style.hex(0u32), false, 0.0, face, 0.0, 0.0, false)
            if text_error != ok { ret (zero, text_error) }
            rows[n] = placed(a, 105.827, y + 1.457 + 15.0 * f32(k), text)
            n += 1usize
            k += 1usize
        }
        let tall = 5.0 + 14.6 * f32(count)
        if tall > 24.567 { y += tall } else { y += 24.567 }
        i += 1usize
    }
    ret (widget.stack(0u64, control.sized_style(718.11, y), rows[0usize..n]), ok)
}

// A memo's nodes: its fill, its frame and its text (a memo's text starts 2 px inside it, GapX).
fn item_nodes(a: *mem.Arena, wt: *const control.Theme, it: PageItem, out: []widget.Node, from: usize) -> (usize, err) {
    var n = from
    if it.filled {
        out[n] = rect(it.x, it.y, it.w, it.h, it.fill)
        n += 1usize
    }
    if it.frame > 0.0 {
        out[n] = rect(it.x, it.y, it.w, it.frame, 0u32)
        out[n + 1usize] = rect(it.x, it.y + it.h - it.frame, it.w, it.frame, 0u32)
        out[n + 2usize] = rect(it.x, it.y, it.frame, it.h, 0u32)
        out[n + 3usize] = rect(it.x + it.w - it.frame, it.y, it.frame, it.h, 0u32)
        n += 4usize
    }
    if it.text.len > 0usize {
        var weight = 400u32
        if it.face == 12u32 || it.face == 14u32 { weight = 700u32 }
        let (label, label_error) = control.windows_label_faced(a, wt, it.text, it.size, weight, style.hex(it.ink), it.underline, 0.0, it.face, 0.0, 0.0, false)
        if label_error != ok { ret (n, label_error) }
        var opts = control.text_options()
        opts.size = it.size
        opts.face = it.face
        opts.weight = weight
        let (run, _, _, run_error) = control.run_metrics_faced(a, wt, opts, it.text)
        if run_error != ok { ret (n, run_error) }
        var x = it.x
        if it.align == 1u8 { x = it.x + (it.w - run) * 0.5 }
        if it.align == 2u8 { x = it.x + it.w - run }
        var y = it.y
        if it.vcenter { y = it.y + (it.h - it.size * 1.15) * 0.5 }
        out[n] = placed(a, x, y, label)
        n += 1usize
    }
    ret (n, ok)
}

fn digits_of(a: *mem.Arena, v: usize) -> str {
    let (buf, buf_error) = mem.alloc[u8](a, 24usize)
    if buf_error != ok { ret "0" }
    if v == 0usize { ret "0" }
    var n = 0usize
    var rest = v
    while rest > 0usize {
        buf[23usize - n] = u8(48usize + rest % 10usize)
        rest = rest / 10usize
        n += 1usize
    }
    ret buf[24usize - n..24usize]
}

fn joined(a: *mem.Arena, head: str, tail: str) -> str {
    let (buf, buf_error) = mem.alloc[u8](a, head.len + tail.len)
    if buf_error != ok { ret head }
    var i = 0usize
    while i < head.len {
        buf[i] = head[i]
        i += 1usize
    }
    var j = 0usize
    while j < tail.len {
        buf[head.len + j] = tail[j]
        j += 1usize
    }
    ret buf[0usize..head.len + tail.len]
}

fn of_caption(a: *mem.Arena, pages: usize) -> str { ret joined(a, "of ", digits_of(a, pages)) }

fn page_caption(a: *mem.Arena, pages: usize) -> str { ret joined(a, "Page 1 ", of_caption(a, pages)) }

fn centred_box(a: *mem.Arena, node: widget.Node, w: f32, h: f32) -> widget.Node {
    ret widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, control.sized_style(w, h), one(a, node))
}

fn one(a: *mem.Arena, node: widget.Node) -> []const widget.Node {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret zero }
    held[0usize] = node
    ret held[0usize..1usize]
}

fn reportview_panel(a: *mem.Arena, grid: *dg.Grid, rv: *ReportView) -> (widget.Node, err) {
    let (title, title_error) = dg.window_title(a, grid, 2u8, rv.title, width() + 2.0, 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 40usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    // the toolbar (TToolBar, 31 high, BorderWidth 2, 23 px buttons) and its rule
    parts[n] = rect(0.0, 0.0, width(), 31.0, 0xF0F0F0u32)
    n += 1usize
    parts[n] = rect(0.0, 31.0, width(), 1.0, 0xA7A7A7u32)
    n += 1usize
    var ids = [11]usize{ 85usize, 84usize, 86usize, 92usize, 93usize, 87usize, 94usize, 88usize, 89usize, 90usize, 91usize }
    // the page panel ("1" and "of N") is as wide as its text, and the buttons after it follow
    let of_text = of_caption(a, rv.pages)
    var of_opts = control.text_options()
    of_opts.size = 11.0
    of_opts.face = 8u32
    let (of_w, _, _, of_w_error) = control.run_metrics_faced(a, &wt, of_opts, of_text)
    if of_w_error != ok { ret (zero, of_w_error) }
    let next_x = 337.0 + of_w + 8.0 + 4.0
    var xs = [11]f32{ 6.0, 29.0, 52.0, 83.0, 161.0, 192.0, 215.0, 247.0, 270.0, next_x, next_x + 23.0 }
    var k = 0usize
    while k < 11usize {
        let (icon, icon_error) = picture(a, ids[k])
        if icon_error != ok { ret (zero, icon_error) }
        parts[n] = placed(a, xs[k], 8.0, icon)
        n += 1usize
        k += 1usize
    }
    let (zoom, zoom_error) = zoom_box(a, &wt)
    if zoom_error != ok { ret (zero, zoom_error) }
    parts[n] = placed(a, 108.0, 6.0, zoom)
    n += 1usize
    let (page_buffer, page_buffer_error) = mem.alloc[u8](a, 16usize)
    if page_buffer_error != ok { ret (zero, control.TooLarge) }
    let page_len = control.copy_text(page_buffer, "1")
    var page_options = control.field_options()
    page_options.width = 37.0
    let (page_edit, page_edit_error) = control.windows_field(a, 853504u64, &wt, "Page", page_buffer, page_len, widget.Change[str] { ctx: zero, invoke: on_nothing_text }, widget.Submit { ctx: zero, invoke: on_nothing_submit }, page_options, false)
    if page_edit_error != ok { ret (zero, page_edit_error) }
    parts[n] = placed(a, 294.0, 8.0, page_edit)
    n += 1usize
    let (of, of_error) = control.windows_label_faced(a, &wt, of_text, 11.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if of_error != ok { ret (zero, of_error) }
    parts[n] = placed(a, 337.0, 9.0, of)
    n += 1usize
    var tap: dg.DesignTap = dg.DesignTap { grid: grid, kind: 22u8, value: 0usize }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 1usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    taps[0usize] = tap
    let (act, act_error) = mem.alloc[widget.Submit](a, 1usize)
    if act_error != ok { ret (zero, control.TooLarge) }
    act[0usize] = widget.Submit { ctx: mem.cast[*void](&taps[0usize]), invoke: dg.on_design_press }
    var bo = control.button_options()
    bo.width = 65.0
    bo.height = 20.0
    let none = style.Corners { top_left: 0.0, top_right: 0.0, bottom_right: 0.0, bottom_left: 0.0 }
    let (close, close_error) = control.windows_button(a, grid.key + dg.MENU_KEY + 853500u64, &wt, "Close", zero, false, true, false, none, &act[0usize], bo)
    if close_error != ok { ret (zero, close_error) }
    parts[n] = placed(a, next_x + 23.0 + 55.0, 6.0, close)
    n += 1usize
    // the workspace, the report's page and its scroll bar
    parts[n] = rect(0.0, 32.0, 1264.0, 678.0, 0x808080u32)
    n += 1usize
    parts[n] = rect(230.0, 40.0, 797.0, 1200.0, 0xFFC73Cu32)
    n += 1usize
    parts[n] = rect(232.0, 42.0, 793.0, 1200.0, 0xFFFFFFu32)
    n += 1usize
    let (rows, rows_error) = page_rows(a, &wt, rv)
    if rows_error != ok { ret (zero, rows_error) }
    let (head, head_error) = control.windows_label_faced(a, &wt, rv.heading, 29.0, 700u32, style.hex(0u32), false, 0.0, 12u32, 0.0, 0.0, false)
    if head_error != ok { ret (zero, head_error) }
    if !rv.unframed {
        parts[n] = rect(268.795, 78.795, 720.11, 1200.0, 0xCCCCCCu32)
        n += 1usize
        parts[n] = rect(269.795, 79.795, 718.11, 1200.0, 0xFFFFFFu32)
        n += 1usize
    }
    if rv.heading.len > 0usize {
        parts[n] = placed(a, 269.795 + 7.559, 79.795 + 3.78, centred_box(a, head, 702.99, 45.354))
        n += 1usize
    }
    if rv.lines.len > 0usize {
        parts[n] = placed(a, 269.795, 79.795 + 52.913, rows)
        n += 1usize
    }
    var item_parts = 0usize
    var m = 0usize
    let (page_items, page_items_error) = mem.alloc[widget.Node](a, rv.items.len * 6usize + 1usize)
    if page_items_error != ok { ret (zero, control.TooLarge) }
    while m < rv.items.len {
        let (after, item_error) = item_nodes(a, &wt, rv.items[m], page_items, item_parts)
        if item_error != ok { ret (zero, item_error) }
        item_parts = after
        m += 1usize
    }
    if item_parts > 0usize {
        parts[n] = placed(a, 269.795, 79.795, widget.stack(0u64, control.sized_style(718.11, 1100.0), page_items[0usize..item_parts]))
        n += 1usize
    }
    let (bar, bar_error) = control.windows_scroll_bar(a, grid.key + dg.MENU_KEY + 853501u64, &wt, true, 678.0, 678.0, 1123.0 * f32(rv.pages), 0.0)
    if bar_error != ok { ret (zero, bar_error) }
    parts[n] = placed(a, 1264.0, 32.0, bar)
    n += 1usize
    // the status bar: "Page n of N" and two empty panels
    var items: [3]navigation.StatusItem = zero
    items[0usize].text = page_caption(a, rv.pages)
    items[0usize].panel_width = 199.0
    items[1usize].panel_width = 540.0
    items[2usize].panel_width = 541.0
    let (status, status_error) = navigation.windows_status_bar_report(a, grid.key + dg.MENU_KEY + 853502u64, &wt, items[0usize..3usize], width())
    if status_error != ok { ret (zero, status_error) }
    parts[n] = placed(a, 0.0, 710.0, status)
    n += 1usize
    var body_box = control.sized_style(width(), height())
    body_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    let body = widget.stack(0u64, body_box, parts[0usize..n])
    let (col, col_error) = mem.alloc[widget.Node](a, 2usize)
    if col_error != ok { ret (zero, control.TooLarge) }
    col[0usize] = title
    col[1usize] = body
    var frame_box = control.sized_style(width() + 2.0, height() + 33.0)
    frame_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    frame_box.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    frame_box.padding = style.EdgeLengths { left: style.Length { Px: 2.0 }, top: style.Length { Px: 2.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame_box, col[0usize..2usize]), ok)
}

// The toolbar's zoom combo (TfrxComboBox, 49 wide) showing 100%.
fn zoom_box(a: *mem.Arena, wt: *const control.Theme) -> (widget.Node, err) {
    let (buffer, buffer_error) = mem.alloc[u8](a, 16usize)
    if buffer_error != ok { ret (zero, control.TooLarge) }
    let n = control.copy_text(buffer, "100%")
    let choices = [3]str{ "100%", "50%", "200%" }
    let (picks, picks_error) = mem.alloc[widget.Submit](a, 3usize)
    if picks_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 3usize {
        picks[i] = widget.Submit { ctx: zero, invoke: on_nothing_submit }
        i += 1usize
    }
    let (toggle, toggle_error) = mem.alloc[widget.Submit](a, 1usize)
    if toggle_error != ok { ret (zero, control.TooLarge) }
    toggle[0usize] = widget.Submit { ctx: zero, invoke: on_nothing_submit }
    var options = control.field_options()
    options.width = 49.0
    let (combo, combo_error) = control.combo_box(a, 853503u64, wt, "Zoom", buffer, n, widget.Change[str] { ctx: zero, invoke: on_nothing_text }, choices[0usize..3usize], 0usize, false, picks, widget.Change[usize] { ctx: zero, invoke: on_nothing }, &toggle[0usize], options)
    ret (combo, combo_error)
}
