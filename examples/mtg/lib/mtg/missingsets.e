// The Missing Set Cards window (v3's TMissingSetCardsForm): which editions' card availability to check (a TcxGrid list of
// editions, each in the colour of its kind, the chosen one highlighted with a focus rectangle), the Show Cards radio group,
// OK and Cancel. The application supplies the chosen row and mode.
use e.mem
use e.gfx.paint
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.layout as ui_layout
use e.ui.style
use mtg.apptheme
use e.ui.widget

// The chosen edition row and the Show Cards mode (0 missing only, 1 available only, 2 both).
type MissingSets = struct { row: usize, mode: usize }

fn width() -> f32 { ret 250.0 }
fn body_h() -> f32 { ret 464.0 }
fn row_h() -> f32 { ret 18.0 }

fn rect(x: f32, y: f32, w: f32, h: f32, rgb: u32) -> widget.Node {
    var s = control.sized_style(w, h)
    s.background = paint.Brush { Solid: gl.rgb(rgb) }
    ret widget.positioned(0u64, x, y, s, zero)
}

fn placed(a: *mem.Arena, x: f32, y: f32, node: widget.Node) -> widget.Node {
    ret dg.st_place(a, x, y, node)
}

fn windows_theme(a: *mem.Arena, grid: *dg.Grid) -> (control.Theme, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    ret (control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }, ok)
}

// One text of the form in Tahoma 11.
fn label(a: *mem.Arena, wt: *const control.Theme, text: str, ink: u32) -> (widget.Node, err) {
    let (node, node_error) = control.windows_label_faced(a, wt, text, 11.0, 400u32, style.hex(ink), false, 0.0, 8u32, 0.0, 0.0, false)
    ret (node, node_error)
}

fn button(a: *mem.Arena, wt: *const control.Theme, text: str, key: u64, tap: *dg.DesignTap, primary: bool) -> (widget.Node, err) {
    let (act, act_error) = mem.alloc[widget.Submit](a, 1usize)
    if act_error != ok { ret (zero, control.TooLarge) }
    act[0usize] = widget.Submit { ctx: mem.cast[*void](tap), invoke: dg.on_design_press }
    var o = control.button_options()
    if primary { o.variant = .Default }
    let none = style.Corners { top_left: 0.0, top_right: 0.0, bottom_right: 0.0, bottom_left: 0.0 }
    let (node, node_error) = control.windows_button(a, key, wt, text, zero, false, true, false, none, &act[0usize], o)
    ret (node, node_error)
}

// The grid's editions as the list shows them: name and ink (v3 colours an edition by its kind).
fn edition(k: usize) -> (str, u32) {
    let names = [13]str{ "Mystery Booster Commander Edition", "Reality Fracture", "Reality Fracture Commander", "The Zeta Set", "The Hobbit", "The Hobbit Eternal", "Marvel Super Heroes", "Marvel Super Heroes Commander", "Secrets of Strixhaven", "Secrets of Strixhaven Commander", "Secrets of Strixhaven Mystical Archive", "Teenage Mutant Ninja Turtles", "Teenage Mutant Ninja Turtles Eternal" }
    let inks = [13]u32{ 0xE21493u32, 0xFF0013u32, 0x2000FBu32, 0xD3854Bu32, 0xFA0012u32, 0xFF0013u32, 0xFA0000u32, 0x0000FFu32, 0xFF0000u32, 0x0000FFu32, 0xFA6347u32, 0xFF0000u32, 0xFA0000u32 }
    ret (names[k], inks[k])
}

// The grid: its header row, the rows (every other one shaded), the chosen row highlighted with its focus rectangle, the scroll bar.
fn editions_grid(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, ms: *MissingSets) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 96usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    let (head, head_error) = label(a, wt, "Edition", 0x000000u32)
    if head_error != ok { ret (zero, head_error) }
    parts[n] = placed(a, 3.0, 4.0, head)
    n += 1usize
    var k = 0usize
    while k < 13usize {
        // a row is 18 tall; the shaded ones (the cell borders of the grid's look) carry a two line top edge and a two line bottom edge
        let top = 20.0 + row_h() * f32(k)
        let (name, ink) = edition(k)
        if k == ms.row {
            parts[n] = rect(1.0, top, 222.0, 17.0, 0xA6D2FFu32)
            n += 1usize
            parts[n] = rect(1.0, top + 18.0, 222.0, 1.0, 0xF3F3F3u32)
            n += 1usize
        } else if k % 2usize == 0usize {
            parts[n] = rect(1.0, top - 1.0, 222.0, 1.0, 0xE8E8E8u32)
            n += 1usize
            parts[n] = rect(1.0, top, 222.0, 1.0, 0xE9E9E9u32)
            n += 1usize
            parts[n] = rect(1.0, top + 1.0, 222.0, 16.0, 0xEFEFEFu32)
            n += 1usize
            parts[n] = rect(1.0, top + 17.0, 222.0, 1.0, 0xE2E2E2u32)
            n += 1usize
            parts[n] = rect(1.0, top + 18.0, 222.0, 1.0, 0xF3F3F3u32)
            n += 1usize
        }
        let (text, text_error) = label(a, wt, name, ink)
        if text_error != ok { ret (zero, text_error) }
        parts[n] = placed(a, 4.0, top + 1.0, text)
        n += 1usize
        k += 1usize
    }
    let (bar, bar_error) = control.windows_scroll_bar(a, grid.key + dg.MENU_KEY + 853600u64, wt, true, 254.0, 254.0, 8000.0, 0.0)
    if bar_error != ok { ret (zero, bar_error) }
    parts[n] = placed(a, 217.0, 0.0, bar)
    n += 1usize
    var box = control.sized_style(232.0, 254.0)
    box.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    ret (widget.stack(0u64, box, parts[0usize..n]), ok)
}

fn missingsets_panel(a: *mem.Arena, grid: *dg.Grid, ms: *MissingSets) -> (widget.Node, err) {
    let (title, title_error) = dg.window_title(a, grid, 2u8, "Missing Set Cards", width(), 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    let (wt, wt_error) = windows_theme(a, grid)
    if wt_error != ok { ret (zero, wt_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    let (l1, l1_error) = label(a, &wt, "Select which edition cards' availability to be", 0x000000u32)
    if l1_error != ok { ret (zero, l1_error) }
    parts[n] = placed(a, 10.0, 10.0, l1)
    n += 1usize
    let (l2, l2_error) = label(a, &wt, "checked:", 0x000000u32)
    if l2_error != ok { ret (zero, l2_error) }
    parts[n] = placed(a, 10.0, 25.0, l2)
    n += 1usize
    let (list, list_error) = editions_grid(a, grid, &wt, ms)
    if list_error != ok { ret (zero, list_error) }
    var frame = control.sized_style(234.0, 256.0)
    frame.border = style.Border { width: 1.0, color: gl.rgb(0xA7AAB0u32) }
    parts[n] = placed(a, 7.0, 47.0, widget.stack(0u64, frame, one(a, list)))
    n += 1usize
    let (acts, acts_error) = mem.alloc[widget.Submit](a, 3usize)
    if acts_error != ok { ret (zero, control.TooLarge) }
    let (mode_taps, mode_taps_error) = mem.alloc[dg.DesignTap](a, 3usize)
    if mode_taps_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 3usize {
        mode_taps[i] = dg.DesignTap { grid: grid, kind: 42u8, value: i }
        acts[i] = widget.Submit { ctx: mem.cast[*void](&mode_taps[i]), invoke: dg.on_design_press }
        i += 1usize
    }
    let modes = [3]str{ "&Missing Only", "&Available Only", "&Both Missing and Available" }
    let (group, group_error) = control.windows_radio_group_rows(a, grid.key + dg.MENU_KEY + 853601u64, &wt, "Show Cards ", modes[0usize..3usize], ms.mode, acts[0usize..3usize], true, 234.0, 99.0, false, 16.0, 351.0, 24.0)
    if group_error != ok { ret (zero, group_error) }
    parts[n] = placed(a, 7.0, 319.0, group)
    n += 1usize
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 2usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    taps[0usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 0usize }
    taps[1usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 1usize }
    let (ok_button, ok_error) = button(a, &wt, "OK", grid.key + dg.MENU_KEY + 853610u64, &taps[0usize], true)
    if ok_error != ok { ret (zero, ok_error) }
    parts[n] = placed(a, 85.0, 434.0, ok_button)
    n += 1usize
    let (cancel, cancel_error) = button(a, &wt, "Cancel", grid.key + dg.MENU_KEY + 853611u64, &taps[1usize], false)
    if cancel_error != ok { ret (zero, cancel_error) }
    parts[n] = placed(a, 166.0, 434.0, cancel)
    n += 1usize
    var body_box = control.sized_style(width(), body_h())
    body_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    let body = widget.stack(0u64, body_box, parts[0usize..n])
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    rows[0usize] = title
    rows[1usize] = body
    var frame_box = control.sized_style(width() + 2.0, 497.0)
    frame_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    frame_box.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    frame_box.padding = style.EdgeLengths { left: style.Length { Px: 2.0 }, top: style.Length { Px: 2.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame_box, rows[0usize..2usize]), ok)
}

fn one(a: *mem.Arena, node: widget.Node) -> []const widget.Node {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret zero }
    held[0usize] = node
    ret held[0usize..1usize]
}
