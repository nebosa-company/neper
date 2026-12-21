// The Price window (v3's TPriceForm, price.vcl.form.dfm): the grid of the prices a store offers, the Correction group (a radio per rule,
// a spin edit beside each fixed amount or percentage) and the old and new price, with eBay Sales, Refresh Prices, OK and Cancel.
// The application supplies the rows and the chosen rule; there is no capture of this form, so the positions are the dfm's.
use e.mem
use e.gfx.paint
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.layout as ui_layout
use e.ui.style
use mtg.apptheme
use e.ui.widget

// The chosen correction rule (0 store price, 1 smart average, 2 fixed, 3 add fixed, 4 subtract fixed, 5 add percentage, 6 subtract
// percentage, 7 leave unassigned), the amounts of rules 2 to 6 in hundredths, and the two prices shown in cents.
type Price = struct { rule: usize, amount: [5]i64, current: i64, replacement: i64, smart: i64 }

fn width() -> f32 { ret 906.0 }
fn body_h() -> f32 { ret 808.0 }

type Amount = struct { price: *Price, at: usize }

fn on_amount(ctx: *void, value: i64) -> err {
    let amount = mem.cast[*Amount](ctx)
    amount.price.amount[amount.at] = value
    ret ok
}

fn on_text(ctx: *void, value: str) -> err { ret ok }

fn placed(a: *mem.Arena, x: f32, y: f32, node: widget.Node) -> widget.Node {
    ret dg.st_place(a, x, y, node)
}

fn windows_theme(a: *mem.Arena, grid: *dg.Grid) -> (control.Theme, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    ret (control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }, ok)
}

fn label(a: *mem.Arena, wt: *const control.Theme, text: str, size: f32) -> (widget.Node, err) {
    let (node, node_error) = control.windows_label_faced(a, wt, text, size, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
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

// "12.34" of 1234 hundredths.
fn money(a: *mem.Arena, cents: i64) -> str {
    let (buf, buf_error) = mem.alloc[u8](a, 24usize)
    if buf_error != ok { ret "" }
    var n = 0usize
    var whole = cents / 100i64
    var frac = cents % 100i64
    var digits = [20]u8{ 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8, 0u8 }
    var d = 0usize
    if whole == 0i64 {
        digits[0usize] = 48u8
        d = 1usize
    }
    while whole > 0i64 {
        digits[d] = u8(48i64 + whole % 10i64)
        whole = whole / 10i64
        d += 1usize
    }
    while d > 0usize {
        d -= 1usize
        buf[n] = digits[d]
        n += 1usize
    }
    buf[n] = 46u8
    buf[n + 1usize] = u8(48i64 + frac / 10i64)
    buf[n + 2usize] = u8(48i64 + frac % 10i64)
    ret buf[0usize..n + 3usize]
}

// One column header of the prices grid: a raised cell with the caption left aligned, as the Windows grid's header is.
fn header_cell(a: *mem.Arena, wt: *const control.Theme, text: str, x: f32, w: f32) -> (widget.Node, err) {
    var box = control.sized_style(w, 22.0)
    box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    box.border = style.Border { width: 1.0, color: gl.rgb(0xDCDCDCu32) }
    let (caption, caption_error) = label(a, wt, text, 11.0)
    if caption_error != ok { ret (zero, caption_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, control.TooLarge) }
    held[0usize] = placed(a, 4.0, 3.0, caption)
    ret (placed(a, x, 0.0, widget.stack(0u64, box, held[0usize..1usize])), ok)
}

fn prices_grid(a: *mem.Arena, wt: *const control.Theme) -> (widget.Node, err) {
    let names = [9]str{ "Store", "Edition", "Condition", "Foil", "Qty", "Similarity", "Store Price", "New Price", "TotalPrice" }
    let widths = [9]f32{ 150.0, 100.0, 100.0, 40.0, 40.0, 75.0, 75.0, 75.0, 75.0 }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 9usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var x: f32 = 0.0
    var i = 0usize
    while i < 9usize {
        let (cell, cell_error) = header_cell(a, wt, names[i], x, widths[i])
        if cell_error != ok { ret (zero, cell_error) }
        parts[i] = cell
        x += widths[i]
        i += 1usize
    }
    var frame = control.sized_style(877.0, 408.0)
    frame.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    frame.border = style.Border { width: 1.0, color: gl.rgb(0xA7AAB0u32) }
    ret (widget.stack(0u64, frame, parts[0usize..9usize]), ok)
}

// The Correction group: v3 places each radio and each spin edit by hand inside the box (389 x 323).
fn correction(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, price: *Price) -> (widget.Node, err) {
    let names = [8]str{ "Use Store Price", "Use Smart Average", "Use Fixed Price", "Add Fixed", "Subtract Fixed", "Add Percentage", "Subtract Percentage", "Leave Unassigned" }
    let ys = [8]f32{ 31.0, 68.0, 105.0, 139.0, 175.0, 211.0, 246.0, 281.0 }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 14usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 8usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (acts, acts_error) = mem.alloc[widget.Submit](a, 8usize)
    if acts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    var i = 0usize
    while i < 8usize {
        taps[i] = dg.DesignTap { grid: grid, kind: 44u8, value: i }
        acts[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: dg.on_design_press }
        let (radio, radio_error) = control.windows_radio_sized(a, grid.key + dg.MENU_KEY + 853700u64 + u64(i), wt, names[i], price.rule == i, &acts[i], true, 22.0)
        if radio_error != ok { ret (zero, radio_error) }
        parts[n] = placed(a, 17.0, ys[i], radio)
        n += 1usize
        i += 1usize
    }
    let (smart, smart_error) = label(a, wt, money(a, price.smart), 13.0)
    if smart_error != ok { ret (zero, smart_error) }
    parts[n] = placed(a, 231.0, 67.0, smart)
    n += 1usize
    let spin_ys = [5]f32{ 102.0, 137.0, 173.0, 208.0, 243.0 }
    let (amounts, amounts_error) = mem.alloc[Amount](a, 5usize)
    if amounts_error != ok { ret (zero, control.TooLarge) }
    var s = 0usize
    while s < 5usize {
        amounts[s] = Amount { price: price, at: s }
        let (buffer, buffer_error) = mem.alloc[u8](a, 16usize)
        if buffer_error != ok { ret (zero, control.TooLarge) }
        let (spin, spin_error) = control.windows_spin_places(a, grid.key + dg.MENU_KEY + 853720u64 + u64(s), wt, "Amount", buffer, price.amount[s], 0i64, 9999900i64, 25i64, widget.Change[i64] { ctx: mem.cast[*void](&amounts[s]), invoke: on_amount }, widget.Change[str] { ctx: zero, invoke: on_text }, 147.0, true, 440.0 + spin_ys[s], 2usize)
        if spin_error != ok { ret (zero, spin_error) }
        parts[n] = placed(a, 231.0, spin_ys[s], spin)
        n += 1usize
        s += 1usize
    }
    let (group, group_error) = control.windows_group_sized(a, grid.key + dg.MENU_KEY + 853730u64, wt, "Correction ", true, 389.0, 323.0, true, parts[0usize..n])
    ret (group, group_error)
}

fn price_panel(a: *mem.Arena, grid: *dg.Grid, price: *Price) -> (widget.Node, err) {
    let (title, title_error) = dg.window_title(a, grid, 2u8, "Price", width(), 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    let (wt, wt_error) = windows_theme(a, grid)
    if wt_error != ok { ret (zero, wt_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 12usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    let (list, list_error) = prices_grid(a, &wt)
    if list_error != ok { ret (zero, list_error) }
    parts[n] = placed(a, 12.0, 12.0, list)
    n += 1usize
    let (group, group_error) = correction(a, grid, &wt, price)
    if group_error != ok { ret (zero, group_error) }
    parts[n] = placed(a, 10.0, 424.0, group)
    n += 1usize
    let headers = [2]str{ "Current Price:", "New Price:" }
    let values = [2]i64{ price.current, price.replacement }
    var k = 0usize
    while k < 2usize {
        let (head, head_error) = label(a, &wt, headers[k], 20.0)
        if head_error != ok { ret (zero, head_error) }
        parts[n] = placed(a, 496.0, 571.0 + 53.0 * f32(k), head)
        n += 1usize
        let (amount, amount_error) = label(a, &wt, money(a, values[k]), 20.0)
        if amount_error != ok { ret (zero, amount_error) }
        parts[n] = placed(a, 714.0, 571.0 + 53.0 * f32(k), amount)
        n += 1usize
        k += 1usize
    }
    // the foot panel: eBay Sales, Refresh Prices, OK, Cancel
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 4usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    taps[0usize] = dg.DesignTap { grid: grid, kind: 45u8, value: 0usize }
    taps[1usize] = dg.DesignTap { grid: grid, kind: 45u8, value: 1usize }
    taps[2usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 0usize }
    taps[3usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 1usize }
    let foot_names = [4]str{ "&eBay Sales", "&Refresh Prices", "OK", "Cancel" }
    let foot_x = [4]f32{ 12.0, 95.0, 731.0, 814.0 }
    let foot_w = [4]f32{ 75.0, 130.0, 75.0, 75.0 }
    var f = 0usize
    while f < 4usize {
        let (btn, btn_error) = button(a, &wt, foot_names[f], grid.key + dg.MENU_KEY + 853740u64 + u64(f), &taps[f], f == 2usize)
        if btn_error != ok { ret (zero, btn_error) }
        let sized = control.sized_style(foot_w[f], 23.0)
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, control.TooLarge) }
        held[0usize] = btn
        parts[n] = placed(a, foot_x[f], 757.0 + 20.0, widget.stack(0u64, sized, held[0usize..1usize]))
        n += 1usize
        f += 1usize
    }
    var body_box = control.sized_style(width(), body_h())
    body_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    let body = widget.stack(0u64, body_box, parts[0usize..n])
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    rows[0usize] = title
    rows[1usize] = body
    var frame_box = control.sized_style(width() + 2.0, body_h() + 33.0)
    frame_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    frame_box.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    frame_box.padding = style.EdgeLengths { left: style.Length { Px: 2.0 }, top: style.Length { Px: 2.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame_box, rows[0usize..2usize]), ok)
}
