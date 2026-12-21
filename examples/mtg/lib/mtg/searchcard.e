// The Search for Card window (v3's TSearchForm): the card name in a combo box, the Search in radio group (Cards or Collection),
// OK and Cancel. The application supplies the mode.
use e.mem
use e.gfx.paint
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.layout as ui_layout
use e.ui.style
use mtg.apptheme
use e.ui.widget

// The Search in mode: 0 Cards, 1 Collection.
type SearchCard = struct { mode: usize }

fn nothing(ctx: *void) -> err { ret ok }

fn width() -> f32 { ret 309.0 }
fn body_h() -> f32 { ret 218.0 }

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

fn searchcard_panel(a: *mem.Arena, grid: *dg.Grid, sc: *SearchCard) -> (widget.Node, err) {
    let (title, title_error) = dg.window_title(a, grid, 2u8, "Search for Card", width(), 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    let (wt, wt_error) = windows_theme(a, grid)
    if wt_error != ok { ret (zero, wt_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 6usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    let (caption, caption_error) = label(a, &wt, "Card:", 0x000000u32)
    if caption_error != ok { ret (zero, caption_error) }
    parts[n] = placed(a, 12.0, 16.0, caption)
    n += 1usize
    let (toggle, toggle_error) = mem.alloc[widget.Submit](a, 1usize)
    if toggle_error != ok { ret (zero, control.TooLarge) }
    toggle[0usize] = widget.Submit { ctx: zero, invoke: nothing }
    let (picks, picks_error) = mem.alloc[widget.Submit](a, 1usize)
    if picks_error != ok { ret (zero, control.TooLarge) }
    picks[0usize] = toggle[0usize]
    let names = [1]str{ "" }
    var no_icons: []const widget.Node = zero
    let (combo, combo_error) = control.image_select_at(a, grid.key + dg.MENU_KEY + 853620u64, &wt, "Card", names[0usize..1usize], no_icons, 0usize, false, true, &toggle[0usize], picks, 289.0, 71.0, 371.0)
    if combo_error != ok { ret (zero, combo_error) }
    parts[n] = placed(a, 11.0, 38.0, combo)
    n += 1usize
    let (acts, acts_error) = mem.alloc[widget.Submit](a, 2usize)
    if acts_error != ok { ret (zero, control.TooLarge) }
    let (mode_taps, mode_taps_error) = mem.alloc[dg.DesignTap](a, 2usize)
    if mode_taps_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 2usize {
        mode_taps[i] = dg.DesignTap { grid: grid, kind: 43u8, value: i }
        acts[i] = widget.Submit { ctx: mem.cast[*void](&mode_taps[i]), invoke: dg.on_design_press }
        i += 1usize
    }
    let modes = [2]str{ "Cards", "Collection" }
    let (group, group_error) = control.windows_radio_group_at(a, grid.key + dg.MENU_KEY + 853621u64, &wt, "Search in ", modes[0usize..2usize], sc.mode, acts[0usize..2usize], true, 289.0, 105.0, false, 20.0, 102.0)
    if group_error != ok { ret (zero, group_error) }
    parts[n] = placed(a, 11.0, 70.0, group)
    n += 1usize
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 2usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    taps[0usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 0usize }
    taps[1usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 1usize }
    let (ok_button, ok_error) = button(a, &wt, "OK", grid.key + dg.MENU_KEY + 853630u64, &taps[0usize], true)
    if ok_error != ok { ret (zero, ok_error) }
    parts[n] = placed(a, 75.0, 185.0, ok_button)
    n += 1usize
    let (cancel, cancel_error) = button(a, &wt, "Cancel", grid.key + dg.MENU_KEY + 853631u64, &taps[1usize], false)
    if cancel_error != ok { ret (zero, cancel_error) }
    parts[n] = placed(a, 159.0, 185.0, cancel)
    n += 1usize
    var body_box = control.sized_style(width(), body_h())
    body_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    let body = widget.stack(0u64, body_box, parts[0usize..n])
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    rows[0usize] = title
    rows[1usize] = body
    var frame_box = control.sized_style(width() + 2.0, 251.0)
    frame_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    frame_box.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    frame_box.padding = style.EdgeLengths { left: style.Length { Px: 2.0 }, top: style.Length { Px: 2.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame_box, rows[0usize..2usize]), ok)
}
