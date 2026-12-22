// The Deck Properties window (v3's TDeckPropertiesForm): the deck format and file under the application's icon, the library's property grid with
// v3's General rows and its Computed rows (the quantities, the Land, Crea and Spell break-down, the colour coins, the archetype, the strategy bar
// with its marker, the five legality letters), and OK / Cancel. The application supplies the deck; the grid, the buttons and the layout are the
// library's, the pictures are v3's own (mtg.delphiimg), and the strategy bar and its marker are computed the way vgPropertiesDrawValue draws them.
use e.mem
use e.gfx.paint
use e.ui.collection
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.layout as ui_layout
use e.ui.style
use mtg.apptheme
use e.ui.widget
use mtg.delphiimg

// The deck: `general` the nine General values (Name, Author, e-mail, Created, Modified, Version, Description, File Name, File Type), `quantities`
// the Deck and Sideboard counts then Lands, Creatures and Spells, `colors` a mask (1 white, 2 blue, 4 black, 8 red, 16 green), `strategy_at` the
// strategy's place in v3's seven (0 very aggressive to 6 land), `legality` the state in Standard, Modern, Extended, Legacy and Vintage (0 legal,
// 1 banned, 2 restricted, 3 has a legal reprint), `shut` the General and Computed categories' closed flags.
type DeckProps = struct { format: str, path: str, general: [9]str, quantities: [5]i64, colors: u8, archetype: str, strategy: str, strategy_at: usize, legality: [5]u8, shut: [2]u8, selected: usize }

// The deck of the capture the gallery and the window's fixture are measured against: a new deck, 8 and 2 spells and creatures, banned in three formats.
fn sample() -> DeckProps {
    var dp: DeckProps = zero
    dp.format = "MTG Studio"
    dp.path = "C:\\Users\\gaddl\\Desktop\\New Deck.deck"
    dp.general = [9]str{ "New Deck", "gaddl", "", "10/11/2026", "10/11/2026", "1.0", "", "C:\\Users\\gaddl\\Desktop\\New...", "MTG Studio (Xml)" }
    dp.quantities = [5]i64{ 12i64, 0i64, 2i64, 8i64, 2i64 }
    dp.colors = 29u8
    dp.archetype = "Unspecified"
    dp.strategy = "Very Aggressive"
    dp.strategy_at = 0usize
    dp.legality = [5]u8{ 1u8, 1u8, 1u8, 0u8, 0u8 }
    ret dp
}

type Cx = struct { dp: *DeckProps, t: *const control.Theme }

fn width() -> f32 { ret 348.0 }
fn height() -> f32 { ret 513.0 }
fn name_key() -> u64 { ret 101u64 }

fn names(index: usize) -> str {
    if index == 0usize { ret "Name" }
    if index == 1usize { ret "Author" }
    if index == 2usize { ret "e-mail" }
    if index == 3usize { ret "Created" }
    if index == 4usize { ret "Modified" }
    if index == 5usize { ret "Version" }
    if index == 6usize { ret "Description" }
    if index == 7usize { ret "File Name" }
    if index == 8usize { ret "File Type" }
    if index == 9usize || index == 10usize { ret "" }
    if index == 11usize { ret "Colors" }
    if index == 12usize { ret "Archetype" }
    if index == 13usize { ret "Strategy" }
    ret "Legality"
}

fn property_at(ctx: *void, index: usize) -> collection.Property {
    var group = "General"
    if index > 8usize { group = "Computed" }
    ret collection.Property { key: name_key() + u64(index), name: names(index), group: group }
}

fn count_of(ctx: *void) -> usize { ret 15usize }

fn hex_digit(v: u32) -> u8 {
    if v < 10u32 { ret u8(48u32 + v) }
    ret u8(55u32 + v)
}

// A picture as the RGBA pixel string (eight digits a pixel) the library's pixel glyphs draw, soft edges kept.
fn pixels_of(a: *mem.Arena, px: []const u32, w: usize, h: usize) -> (widget.Node, err) {
    let (buf, buf_error) = mem.alloc[u8](a, w * h * 8usize)
    if buf_error != ok { ret (zero, buf_error) }
    var at = 0usize
    while at < w * h {
        let p = px[at]
        let parts = [4]u32{ (p >> 16u32) & 255u32, (p >> 8u32) & 255u32, p & 255u32, p >> 24u32 }
        var d = 0usize
        while d < 4usize {
            buf[at * 8usize + d * 2usize] = hex_digit(parts[d] / 16u32)
            buf[at * 8usize + d * 2usize + 1usize] = hex_digit(parts[d] % 16u32)
            d += 1usize
        }
        at += 1usize
    }
    let (node, node_error) = gl.pixels(a, buf[0usize..w * h * 8usize], f32(w), f32(h))
    ret (node, node_error)
}

fn picture(a: *mem.Arena, id: usize) -> (widget.Node, err) {
    var px = delphiimg.img(id)
    let (node, node_error) = pixels_of(a, px[0usize..324usize], delphiimg.img_w(id), delphiimg.img_h(id))
    ret (node, node_error)
}

// A v3 image-list picture as the ARGB tile the property grid's header pictures take (empty when the arena is full).
fn picture_tile(a: *mem.Arena, id: usize) -> []const u32 {
    let size = delphiimg.img_w(id)
    let px = delphiimg.img(id)
    let (tile, tile_error) = mem.alloc[u32](a, size * size)
    if tile_error != ok { ret zero }
    var at = 0usize
    while at < size * size {
        tile[at] = px[at]
        at += 1usize
    }
    ret tile[0usize..size * size]
}

// The value cell's face: Segoe UI 11, as the capture draws the values.
fn value_text(a: *mem.Arena, t: *const control.Theme, text: str) -> (widget.Node, err) {
    let (face, face_error) = control.windows_segoe_theme(a, t, 11.0)
    if face_error != ok { ret (zero, face_error) }
    let (copies, copies_error) = mem.alloc[control.Theme](a, 1usize)
    if copies_error != ok { ret (zero, copies_error) }
    copies[0usize] = face
    let (node, node_error) = control.text(a, 0u64, text, &copies[0usize], control.text_options())
    ret (node, node_error)
}

fn one(a: *mem.Arena, node: widget.Node) -> []const widget.Node {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret zero }
    held[0usize] = node
    ret held[0usize..1usize]
}

// A text centred in a `w` x `h` cell.
fn centred(a: *mem.Arena, t: *const control.Theme, text: str, w: f32, h: f32) -> (widget.Node, err) {
    let (node, node_error) = value_text(a, t, text)
    if node_error != ok { ret (zero, node_error) }
    var box = control.sized_style(w, h)
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, box, one(a, node)), ok)
}

fn text_of(a: *mem.Arena, v: i64) -> str {
    if v <= 0i64 { ret "0" }
    let (digits, digits_error) = mem.alloc[u8](a, 20usize)
    if digits_error != ok { ret "0" }
    var n = 0usize
    var rest = v
    while rest > 0i64 {
        digits[19usize - n] = u8(48i64 + rest % 10i64)
        rest = rest / 10i64
        n += 1usize
    }
    ret digits[20usize - n..20usize]
}

// vgPropertiesDrawValue's strategy cell: DrawGradient from red to green in 100 steps under the word (the bar is the cell's last five rows), and
// the polygon marker (black pen, the tooltip colour inside) whose left end is `at` / 7 of the way along. One 160 x 10 picture, the marker's rows
// above the bar and over it, the rest transparent.
fn strategy_strip(a: *mem.Arena, at: usize) -> (widget.Node, err) {
    let w = 160usize
    let h = 10usize
    let (buf, buf_error) = mem.alloc[u8](a, w * h * 6usize)
    if buf_error != ok { ret (zero, buf_error) }
    var i = 0usize
    while i < w * h * 6usize {
        buf[i] = 90u8
        i += 1usize
    }
    var step = 0usize
    while step < 100usize {
        let left = (step * w + 50usize) / 100usize
        let right = ((step + 1usize) * w + 50usize) / 100usize
        let red = 255usize - (step * 255usize + 49usize) / 99usize
        let green = (step * 128usize + 49usize) / 99usize
        var x = left
        while x < right {
            var row = 5usize
            while row < 10usize {
                let o = (row * w + x) * 6usize
                buf[o] = hex_digit(u32(red) / 16u32)
                buf[o + 1usize] = hex_digit(u32(red) % 16u32)
                buf[o + 2usize] = hex_digit(u32(green) / 16u32)
                buf[o + 3usize] = hex_digit(u32(green) % 16u32)
                buf[o + 4usize] = 48u8
                buf[o + 5usize] = 48u8
                row += 1usize
            }
            x += 1usize
        }
        step += 1usize
    }
    let ox = at * w / 7usize
    var y = 0usize
    while y < 10usize {
        var xl = ox + (5usize * y + 4usize) / 9usize
        var xr = ox + 9usize - (4usize * y + 4usize) / 9usize
        if y == 0usize { xr = ox + 8usize }
        var x = xl
        while x <= xr {
            let o = (y * w + x) * 6usize
            var ink = 0u32
            if x > xl && x < xr && y > 0usize { ink = 0xFFFFE1u32 }
            buf[o] = hex_digit(((ink >> 16u32) & 255u32) / 16u32)
            buf[o + 1usize] = hex_digit(((ink >> 16u32) & 255u32) % 16u32)
            buf[o + 2usize] = hex_digit(((ink >> 8u32) & 255u32) / 16u32)
            buf[o + 3usize] = hex_digit(((ink >> 8u32) & 255u32) % 16u32)
            buf[o + 4usize] = hex_digit((ink & 255u32) / 16u32)
            buf[o + 5usize] = hex_digit((ink & 255u32) % 16u32)
            x += 1usize
        }
        y += 1usize
    }
    let (node, node_error) = gl.pixels(a, buf[0usize..w * h * 6usize], f32(w), f32(h))
    ret (node, node_error)
}

fn positioned(a: *mem.Arena, x: f32, y: f32, node: widget.Node) -> widget.Node {
    ret widget.positioned(0u64, x, y, style.defaults(), one(a, node))
}

// The cells of the Computed rows.
fn computed_editor(a: *mem.Arena, cx: *Cx, index: usize, out: *widget.Node) -> err {
    let dp = cx.dp
    if index == 9usize || index == 10usize {
        // the value cells' numbers, each centred where the capture centres it (x of the capture, the editor starts at 169)
        let (kids, kids_error) = mem.alloc[widget.Node](a, 3usize)
        if kids_error != ok { ret kids_error }
        var centres = [3]f32{ 206.0, 287.5, 0.0 }
        var values = [3]i64{ dp.quantities[0usize], dp.quantities[1usize], 0i64 }
        var count = 2usize
        if index == 10usize {
            centres = [3]f32{ 192.5, 247.5, 301.5 }
            values = [3]i64{ dp.quantities[2usize], dp.quantities[3usize], dp.quantities[4usize] }
            count = 3usize
        }
        var at = 0usize
        while at < count {
            let (num, num_error) = centred(a, cx.t, text_of(a, values[at]), 40.0, 17.0)
            if num_error != ok { ret num_error }
            kids[at] = positioned(a, centres[at] - 169.0 - 20.0 + 1.0, 0.0, num)
            at += 1usize
        }
        *out = widget.stack(0u64, control.sized_style(160.0, 17.0), kids[0usize..count])
        ret ok
    }
    if index == 11usize {
        // the deck's colour coins, white to green, as DrawManaCost sets them: 18 px each a pixel apart, centred
        var shown = 0usize
        var bit = 0usize
        while bit < 5usize {
            if (u32(dp.colors) >> u32(bit)) & 1u32 == 1u32 { shown += 1usize }
            bit += 1usize
        }
        let (kids, kids_error) = mem.alloc[widget.Node](a, 5usize)
        if kids_error != ok { ret kids_error }
        var n = 0usize
        var x: f32 = f32((162usize - 19usize * shown) / 2usize)
        bit = 0usize
        while bit < 5usize {
            if (u32(dp.colors) >> u32(bit)) & 1u32 == 1u32 {
                let (coin, coin_error) = picture(a, bit)
                if coin_error != ok { ret coin_error }
                kids[n] = positioned(a, x, 1.0, coin)
                n += 1usize
                x += 19.0
            }
            bit += 1usize
        }
        *out = widget.stack(0u64, control.sized_style(160.0, 17.0), kids[0usize..n])
        ret ok
    }
    if index == 13usize {
        // the strategy's word centred over its bar
        let (word, word_error) = centred(a, cx.t, dp.strategy, 153.0, 17.0)
        if word_error != ok { ret word_error }
        let (strip, strip_error) = strategy_strip(a, dp.strategy_at)
        if strip_error != ok { ret strip_error }
        let (col, col_error) = mem.alloc[widget.Node](a, 2usize)
        if col_error != ok { ret col_error }
        col[0usize] = word
        col[1usize] = positioned(a, 0.0, 15.0, strip)
        *out = widget.stack(0u64, control.sized_style(160.0, 24.0), col[0usize..2usize])
        ret ok
    }
    // the five legality letters (LEGALITY_LETTERS_*, 15 x 18) side by side, centred
    let (kids, kids_error) = mem.alloc[widget.Node](a, 5usize)
    if kids_error != ok { ret kids_error }
    var f = 0usize
    while f < 5usize {
        let (letter, letter_error) = picture(a, 64usize + f * 4usize + usize(dp.legality[f]))
        if letter_error != ok { ret letter_error }
        kids[f] = positioned(a, 42.0 + 15.0 * f32(f), 1.0, letter)
        f += 1usize
    }
    *out = widget.stack(0u64, control.sized_style(160.0, 19.0), kids[0usize..5usize])
    ret ok
}

fn editor_of(ctx: *void, a: *mem.Arena, index: usize, out: *widget.Node) -> err {
    let cx = mem.cast[*Cx](ctx)
    if index == 9usize || index == 10usize || index == 11usize || index == 13usize || index == 14usize { ret computed_editor(a, cx, index, out) }
    var text = cx.dp.archetype
    if index < 9usize { text = cx.dp.general[index] }
    let (node, node_error) = value_text(a, cx.t, text)
    if node_error != ok { ret node_error }
    *out = node
    ret ok
}

fn on_pick_row(ctx: *void, key: widget.Key) -> err {
    let dp = mem.cast[*DeckProps](ctx)
    if key >= name_key() && key < name_key() + 9u64 { dp.selected = usize(key - name_key()) }
    ret ok
}

fn on_toggle(ctx: *void, key: widget.Key) -> err {
    let dp = mem.cast[*DeckProps](ctx)
    if key == collection.property_group_key("General") { dp.shut[0usize] = dp.shut[0usize] ^ 1u8 }
    if key == collection.property_group_key("Computed") { dp.shut[1usize] = dp.shut[1usize] ^ 1u8 }
    ret ok
}

// v3's shaped rows of the Computed category: Deck and Sideboard, then Land, Crea and Spell with their pictures; the heights and the places of the
// captions are the capture's.
fn shapes(a: *mem.Arena) {
    collection.property_shapes_clear()
    collection.property_row_shape(9usize, 17.0, 96.0, 0.0, 247.0, 0.0, "Deck", "Sideboard", "")
    collection.property_row_shape(10usize, 17.0, 73.0, 119.0, 220.0, 275.0, "Land", "Crea", "Spell")
    collection.property_row_text_x(9usize, 49.0, 0.0, 0.0)
    collection.property_row_text_x(10usize, 47.0, 93.0, 139.0)
    collection.property_row_tiles(10usize, 28.0, picture_tile(a, 61usize), 74.0, picture_tile(a, 62usize), 120.0, picture_tile(a, 63usize), 16usize, 0.0)
    collection.property_row_shape(11usize, 17.0, 0.0, 0.0, 0.0, 0.0, "", "", "")
    collection.property_row_shape(12usize, 18.0, 0.0, 0.0, 0.0, 0.0, "", "", "")
    collection.property_row_shape(13usize, 24.0, 0.0, 0.0, 0.0, 0.0, "", "", "")
    collection.property_row_shape(14usize, 17.0, 0.0, 0.0, 0.0, 0.0, "", "", "")
}

fn button(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, text: str, key: u64, tap: *dg.DesignTap, is_default: bool) -> (widget.Node, err) {
    let (act, act_error) = mem.alloc[widget.Submit](a, 1usize)
    if act_error != ok { ret (zero, control.TooLarge) }
    act[0usize] = widget.Submit { ctx: mem.cast[*void](tap), invoke: dg.on_design_press }
    var o = control.button_options()
    if is_default { o.variant = .Default }
    let none = style.Corners { top_left: 0.0, top_right: 0.0, bottom_right: 0.0, bottom_left: 0.0 }
    let (made, made_error) = control.windows_button(a, key, wt, text, zero, false, true, false, none, &act[0usize], o)
    ret (made, made_error)
}

fn label(a: *mem.Arena, wt: *const control.Theme, text: str, size: f32, weight: u32, ink: u32, face: u32) -> (widget.Node, err) {
    let (node, node_error) = control.windows_label_faced(a, wt, text, size, weight, style.hex(ink), false, 0.0, face, 0.0, 0.0, false)
    ret (node, node_error)
}

fn deckprops_panel(a: *mem.Arena, grid: *dg.Grid, dp: *DeckProps) -> (widget.Node, err) {
    let (title, title_error) = dg.window_title(a, grid, 2u8, "Deck Properties", width(), 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var big = delphiimg.big()
    let (icon, icon_error) = pixels_of(a, big[0usize..1024usize], delphiimg.big_w(), delphiimg.big_h())
    if icon_error != ok { ret (zero, icon_error) }
    parts[0usize] = dg.st_place(a, 9.0, 5.0, icon)
    let (format, format_error) = label(a, &wt, dp.format, 13.0, 700u32, 0x334F6Cu32, 8u32)
    if format_error != ok { ret (zero, format_error) }
    parts[1usize] = dg.st_place(a, 49.0, 3.0, format)
    let (path, path_error) = label(a, &wt, dp.path, 12.0, 400u32, 0u32, 7u32)
    if path_error != ok { ret (zero, path_error) }
    parts[2usize] = dg.st_place(a, 48.0, 24.0, path)
    shapes(a)
    let (cxs, cxs_error) = mem.alloc[Cx](a, 1usize)
    if cxs_error != ok { ret (zero, control.TooLarge) }
    cxs[0usize] = Cx { dp: dp, t: &wt }
    let source = collection.PropertySource { ctx: mem.cast[*void](&cxs[0usize]), count: count_of, property: property_at, editor: editor_of }
    var options = collection.property_grid_options()
    options.selected = name_key() + u64(dp.selected)
    options.pick = widget.Change[widget.Key] { ctx: mem.cast[*void](dp), invoke: on_pick_row }
    options.has_pick = true
    options.height = 425.0
    let (shut, shut_error) = mem.alloc[widget.Key](a, 2usize)
    if shut_error != ok { ret (zero, control.TooLarge) }
    var closed = 0usize
    if dp.shut[0usize] != 0u8 {
        shut[closed] = collection.property_group_key("General")
        closed += 1usize
    }
    if dp.shut[1usize] != 0u8 {
        shut[closed] = collection.property_group_key("Computed")
        closed += 1usize
    }
    let (grid_node, grid_error) = collection.property_grid_of(a, grid.key + dg.MENU_KEY + 853400u64, &wt, "Deck properties", source, shut[0usize..closed], widget.Change[widget.Key] { ctx: mem.cast[*void](dp), invoke: on_toggle }, 164.0, 330.0, options)
    if grid_error != ok { ret (zero, grid_error) }
    parts[3usize] = dg.st_place(a, 8.0, 48.0, grid_node)
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 2usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    taps[0usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 0usize }
    taps[1usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 1usize }
    let (ok_button, ok_error) = button(a, grid, &wt, "OK", grid.key + dg.MENU_KEY + 853401u64, &taps[0usize], true)
    if ok_error != ok { ret (zero, ok_error) }
    parts[4usize] = dg.st_place(a, 181.0, 484.0, ok_button)
    let (cancel_button, cancel_error) = button(a, grid, &wt, "Cancel", grid.key + dg.MENU_KEY + 853402u64, &taps[1usize], false)
    if cancel_error != ok { ret (zero, cancel_error) }
    parts[5usize] = dg.st_place(a, 265.0, 484.0, cancel_button)
    var body_box = control.sized_style(width(), height())
    body_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    let body = widget.stack(0u64, body_box, parts[0usize..6usize])
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    rows[0usize] = title
    rows[1usize] = body
    var frame_box = control.sized_style(width() + 2.0, height() + 33.0)
    frame_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    frame_box.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    frame_box.padding = style.EdgeLengths { left: style.Length { Px: 2.0 }, top: style.Length { Px: 2.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame_box, rows[0usize..2usize]), ok)
}
