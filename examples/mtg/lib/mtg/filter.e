// The Filter Card Pool window (v3's TFilterForm), its first page: Blocks / Formats / Editions. The page control's three tabs, the three
// radio buttons that pick what the list shows, the block list (`mtg.filtertree`) with All, None and Invert under it, the splitter, the
// sunken page on the right (v3 shows the chosen block's text in an embedded browser; `e.ui.html_view` draws the page the application
// hands in), and Clear, Help, OK, Cancel and Apply.
use e.mem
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
use mtg.filtertree as ft

// What the window shows: the radio button chosen (0 Blocks, 1 Formats, 2 Editions) and the page on the right.
type Filter = struct { mode: u8, page: *view.View, collection: bool }

fn width() -> f32 { ret 692.0 }
fn body_h() -> f32 { ret 454.0 }
fn page_w() -> f32 { ret 344.0 }
fn page_h() -> f32 { ret 366.0 }

// The page of the first block: its name in bold.
fn open_page(a: *mem.Arena, f: *Filter, fonts: *fontset.Set) -> err {
    let html = "<html><body style=\"margin:0;padding:12px 10px;font:bold 14px Segoe UI,Arial,sans-serif;color:#000\">Expansions</body></html>"
    let no_sheets = apptheme.sheets()
    let (v, open_error) = view.open(a, html, no_sheets, fonts, view.no_images(), page_w(), page_h())
    if open_error != ok { ret open_error }
    f.page = v
    ret ok
}

fn placed(a: *mem.Arena, x: f32, y: f32, node: widget.Node) -> widget.Node {
    ret dg.st_place(a, x, y, node)
}

// The window: the title bar and the page control (its tab strip, then the page), the foot's five buttons, at v3's design positions.
fn filter_panel(a: *mem.Arena, grid: *dg.Grid, f: *Filter, title_text: str) -> (widget.Node, err) {
    let (title, title_error) = dg.window_title(a, grid, 2u8, title_text, width(), 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 32usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (picks, picks_error) = mem.alloc[widget.Submit](a, 6usize)
    if picks_error != ok { ret (zero, control.TooLarge) }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 14usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 3usize {
        taps[i] = dg.DesignTap { grid: grid, kind: 48u8, value: i }
        picks[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: dg.on_design_press }
        i += 1usize
    }
    // the page control's tabs
    let tab_names: [3]str = [3]str{ "Blocks / Formats / Editions", "&Cards", "&Options" }
    let (strip, strip_error) = control.tabs_of(a, grid.key + dg.MENU_KEY + 853500u64, &wt, tab_names[0usize..3usize], 0usize, picks[0usize..3usize], control.tabs_options())
    if strip_error != ok { ret (zero, strip_error) }
    parts[n] = placed(a, 4.0, 0.0, strip)
    n += 1usize
    // the sheet: its frame, then the radio buttons
    let (sheet, sheet_error) = dg.st_rect(a, 0.0, 0.0, 684.0, 387.0, 0xFFFFFFu32, 0xD9D9D9u32, 0.0)
    if sheet_error != ok { ret (zero, sheet_error) }
    parts[n] = placed(a, 4.0, 24.0, sheet)
    n += 1usize
    let mode_names: [3]str = [3]str{ "Blocks", "Formats", "Editions" }
    let mode_x: [3]f32 = [3]f32{ 13.0, 101.0, 196.0 }
    let mode_w: [3]f32 = [3]f32{ 82.0, 89.0, 72.0 }
    i = 0usize
    while i < 3usize {
        taps[3usize + i] = dg.DesignTap { grid: grid, kind: 49u8, value: i }
        picks[3usize + i] = widget.Submit { ctx: mem.cast[*void](&taps[3usize + i]), invoke: dg.on_design_press }
        let (radio, radio_error) = control.windows_radio_sized(a, grid.key + dg.MENU_KEY + 853510u64 + u64(i), &wt, mode_names[i], usize(f.mode) == i, &picks[3usize + i], true, 17.0)
        if radio_error != ok { ret (zero, radio_error) }
        parts[n] = placed(a, mode_x[i], 34.0, radio)
        n += 1usize
        i += 1usize
    }
    // the list
    let (list, list_error) = ft.filter_list(a, &wt, grid.key + dg.MENU_KEY + 853520u64, false)
    if list_error != ok { ret (zero, list_error) }
    parts[n] = placed(a, 13.0, 57.0, list)
    n += 1usize
    // All, None, Invert
    let sel_names: [3]str = [3]str{ "All", "None", "Invert" }
    let sel_x: [3]f32 = [3]f32{ 20.0, 101.0, 187.0 }
    i = 0usize
    while i < 3usize {
        taps[6usize + i] = dg.DesignTap { grid: grid, kind: 50u8, value: i }
        let (button, button_error) = dg.v3_library_button(a, grid, sel_names[i], grid.key + dg.MENU_KEY + 853530u64 + u64(i), &taps[6usize + i], 0.0, 0.0, 0.0)
        if button_error != ok { ret (zero, button_error) }
        parts[n] = placed(a, sel_x[i], 382.0, button)
        n += 1usize
        i += 1usize
    }
    // the splitter and the page
    let (split, split_error) = control.windows_splitter(a, &wt, false, 8.0, 387.0)
    if split_error != ok { ret (zero, split_error) }
    parts[n] = placed(a, 324.0, 24.0, split)
    n += 1usize
    let (bevel, bevel_error) = dg.st_rect(a, 0.0, 0.0, 346.0, 368.0, 0xFFFFFFu32, 0xA0A0A0u32, 0.0)
    if bevel_error != ok { ret (zero, bevel_error) }
    parts[n] = placed(a, 338.0, 37.0, bevel)
    n += 1usize
    if mem.address_of(f.page) != 0usize {
        var page_box = control.sized_style(page_w(), page_h())
        let (canvas, canvas_error) = mem.alloc[widget.Node](a, 1usize)
        if canvas_error != ok { ret (zero, control.TooLarge) }
        canvas[0usize] = widget.Node { key: 0u64, kind: widget.Kind { Custom: view.custom(f.page) }, style: page_box, children: zero }
        parts[n] = placed(a, 339.0, 38.0, widget.region(grid.key + dg.MENU_KEY + 853540u64, view.region(f.page), page_box, canvas[0usize..1usize]))
        n += 1usize
    }
    // the foot
    let foot_names: [5]str = [5]str{ "C&lear", "&Help", "OK", "Cancel", "&Apply" }
    let foot_x: [5]f32 = [5]f32{ 15.0, 96.0, 443.0, 524.0, 608.0 }
    i = 0usize
    while i < 5usize {
        taps[9usize + i] = dg.DesignTap { grid: grid, kind: 51u8, value: i }
        let (button, button_error) = dg.v3_library_button(a, grid, foot_names[i], grid.key + dg.MENU_KEY + 853550u64 + u64(i), &taps[9usize + i], 0.0, 0.0, 0.0)
        if button_error != ok { ret (zero, button_error) }
        parts[n] = placed(a, foot_x[i], 424.0, button)
        n += 1usize
        i += 1usize
    }
    var body_box = control.sized_style(width(), body_h())
    body_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    let body = widget.stack(0u64, body_box, parts[0usize..n])
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    rows[0usize] = title
    rows[1usize] = body
    var frame_box = control.sized_style(width() + 2.0, 487.0)
    frame_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    frame_box.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame_box, rows[0usize..2usize]), ok)
}
