// The vertical grid / property grid (TcxVerticalGrid) under every look:
// docs/ui/looks/<look>/vertical_grid.png. Run from the repository root; see docs/ui/looks-howto.md.
//
// Left: v3's Deck Properties grid as the live 100 % capture shows it (ref/windows/vertical_grid.png,
// cropped from ref/windows/dialogs/deck-properties@1x.png at (16, 79), 330 x 425): the General
// category with its nine rows (the Name row focused), the Computed category with the rows that are
// plain text (the capture's picture, bar and multi-cell rows are not reproduced). Right: the same
// grid with both categories shut. Row header 164 px, 330 px in all, as in the DFM.

use e.gfx.paint
use e.mem
use e.ui.gridlook as gl
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.collection
use e.ui.control
use e.ui.looks
use e.ui.widget
use e.gfx.geometry
use e.ui.wintile
use mtg.deckprops
use mtg.delphiimg

const COUNT: usize = 12usize
const NAME_KEY: u64 = 101u64

type Pick = struct { selected: usize, shut: bool }
var pick: Pick = zero

// looks5-e: under the Windows look the Computed category has v3's six rows (Deck | Sideboard, Land | Crea | Spell, Colors,
// Archetype, Strategy, Legality), some with cell lines of their own and taller than the rest (ref/windows/vertical_grid.png)
var windows_rows: bool = false
var foot_pressed: bool = false
// the first sheet's capture (the dialog grab) shows another file name than the states grabs
var desktop: bool = false

// A v3 image-list picture (mtg.delphiimg) as a 16 square ARGB tile in the arena.
fn deck_picture(a: *mem.Arena, id: usize, size: usize) -> ([]const u32, err) {
    let (tile, tile_error) = mem.alloc[u32](a, size * size)
    if tile_error != ok { ret (zero, tile_error) }
    let art = delphiimg.img(id)
    var k = 0usize
    while k < size * size {
        tile[k] = art[k]
        k += 1usize
    }
    ret (tile[0usize..size * size], ok)
}

fn shapes(a: *mem.Arena, on: bool) -> err {
    windows_rows = on
    collection.property_shapes_clear()
    if !on { ret ok }
    collection.property_row_shape(9usize, 17.0, 96.0, 0.0, 247.0, 0.0, "Deck", "Sideboard", "")
    collection.property_row_shape(10usize, 17.0, 73.0, 119.0, 220.0, 275.0, "Land", "Crea", "Spell")
    if style.windows_dark_on() {
        collection.property_row_text_x(9usize, 49.0, 0.0, 0.0)
        collection.property_row_text_x(10usize, 45.0, 91.0, 137.0)
    } else {
        collection.property_row_text_x(9usize, 49.0, 0.0, 0.0)
        collection.property_row_text_x(10usize, 47.0, 93.0, 139.0)
    }
    let (land, land_error) = deck_picture(a, 61usize, 16usize)
    if land_error != ok { ret land_error }
    let (crea, crea_error) = deck_picture(a, 62usize, 16usize)
    if crea_error != ok { ret crea_error }
    let (spell, spell_error) = deck_picture(a, 63usize, 16usize)
    if spell_error != ok { ret spell_error }
    collection.property_row_tiles(10usize, 28.0, land, 74.0, crea, 120.0, spell, 16usize, 1.0)
    collection.property_row_shape(11usize, 17.0, 0.0, 0.0, 0.0, 0.0, "", "", "")
    collection.property_row_shape(12usize, 18.0, 0.0, 0.0, 0.0, 0.0, "", "", "")
    collection.property_row_shape(13usize, 24.0, 0.0, 0.0, 0.0, 0.0, "", "", "")
    collection.property_row_shape(14usize, 17.0, 0.0, 0.0, 0.0, 0.0, "", "", "")
    ret ok
}

// the row of Archetype: its index under the Windows look
fn archetype_index() -> usize {
    if windows_rows { ret 12usize }
    ret 9usize
}

fn noop_key(ctx: *void, value: widget.Key) -> err { ret ok }

// The editor's "..." button as DX draws it in the Windows look: a 14 x 14 rounded box at (1, 1) of its 16 x 15 cell, a 1 px #D0D0D0 rim
// with a darker #BABABA foot, the #FDFDFD face and three one-pixel black dots (x 5, 8 and 11, row 7).
fn ellipsis_button(a: *mem.Arena) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, parts_error) }
    var face = looks.size_style(14.0, 14.0)
    face.background = paint.Brush { Solid: gl.rgb(0xFDFDFDu32) }
    face.border = style.Border { width: 1.0, color: gl.rgb(0xD0D0D0u32) }
    face.radius = 4.0
    parts[0usize] = widget.positioned(0u64, 1.0, 1.5, style.defaults(), mem_one_node(a, widget.box(0u64, face, zero)))
    parts[1usize] = widget.positioned(0u64, 4.0, 14.5, style.defaults(), mem_one_node(a, swatch(0xBABABAu32, 8.0, 1.0, 0.0)))
    var k = 0usize
    while k < 3usize {
        parts[2usize + k] = widget.positioned(0u64, 5.0 + 3.0 * f32(k), 7.5, style.defaults(), mem_one_node(a, swatch(0x000000u32, 1.0, 1.0, 0.0)))
        k += 1usize
    }
    ret (widget.stack(0u64, looks.size_style(16.0, 15.0), parts[0usize..5usize]), ok)
}

fn light_h(t: *const control.Theme, other: f32, light: f32) -> f32 {
    if t.tokens.profile == .Windows && !style.windows_dark_on() { ret light }
    ret other
}

// the 1:1 capture's picture under the Windows light look, the first one under every other
fn light_pic(t: *const control.Theme, other: str, light: str) -> str {
    if t.tokens.profile == .Windows && !style.windows_dark_on() { ret light }
    ret other
}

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
    if windows_rows {
        if index == 9usize || index == 10usize { ret "" }
        if index == 11usize { ret "Colors" }
        if index == 12usize { ret "Archetype" }
        if index == 13usize { ret "Strategy" }
        ret "Legality"
    }
    if index == 9usize { ret "Archetype" }
    if index == 10usize { ret "Deck" }
    ret "Sideboard"
}

fn values(index: usize) -> str {
    if index == 0usize { ret "New Deck" }
    if index == 1usize { ret "gaddl" }
    if index == 3usize || index == 4usize { ret "10/11/2026" }
    if index == 5usize { ret "1.0" }
    if index == 7usize {
        if desktop { ret "C:\\Users\\gaddl\\Desktop\\New..." }
        ret "D:\\Temp\\claude\\v3run\\Probe ..."
    }
    if index == 8usize { ret "MTG Studio (Xml)" }
    if windows_rows {
        if index == 12usize { ret "Unspecified" }
        ret ""
    }
    if index == 9usize { ret "Unspecified" }
    if index == 10usize { ret "12" }
    if index == 11usize { ret "0" }
    ret ""
}

fn property_at(ctx: *void, index: usize) -> collection.Property {
    var group = "General"
    if index > 8usize { group = "Computed" }
    ret collection.Property { key: NAME_KEY + u64(index), name: names(index), group: group }
}

fn count_of(ctx: *void) -> usize {
    if windows_rows { ret 15usize }
    ret COUNT
}

// A text centred in a `w` x `h` cell (Tahoma, the Windows look).
fn centred(a: *mem.Arena, t: *const control.Theme, text: str, w: f32, h: f32) -> (widget.Node, err) {
    let (node, node_error) = control.text(a, 0u64, text, t, control.text_options())
    if node_error != ok { ret (zero, node_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, held_error) }
    held[0usize] = node
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, looks.size_style(w, h), held[0usize..1usize]), ok)
}

fn row_of(a: *mem.Arena, nodes: []const widget.Node, h: f32) -> widget.Node {
    ret widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, looks.size_style(330.0, h), nodes)
}

// A coloured box (a disc or a tag), `w` x `h`, `radius` rounded.
fn swatch(color: u32, w: f32, h: f32, radius: f32) -> widget.Node {
    var s = looks.size_style(w, h)
    s.background = paint.Brush { Solid: gl.rgb(color) }
    s.radius = radius
    ret widget.box(0u64, s, zero)
}

fn ramp_stops(a: *mem.Arena) -> []const paint.Stop {
    let (stops, stops_error) = mem.alloc[paint.Stop](a, 3usize)
    if stops_error != ok { ret zero }
    stops[0usize] = paint.Stop { offset: 0.0, color: style.hex(0xFF0000u32) }
    stops[1usize] = paint.Stop { offset: 0.5, color: style.hex(0x8A4A00u32) }
    stops[2usize] = paint.Stop { offset: 1.0, color: style.hex(0x007000u32) }
    ret stops[0usize..3usize]
}

// A tag of the Legality row: a coloured box with its letter.
fn tag(a: *mem.Arena, t: *const control.Theme, letter: str, color: u32) -> (widget.Node, err) {
    let (letter_node, letter_error) = control.colored_text(a, 0u64, letter, t, control.text_options(), gl.rgb(0xFFFFFFu32))
    if letter_error != ok { ret (zero, letter_error) }
    let (letter_held, letter_held_error) = mem.alloc[widget.Node](a, 1usize)
    if letter_held_error != ok { ret (zero, letter_held_error) }
    letter_held[0usize] = letter_node
    let text = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, looks.size_style(15.0, 17.0), letter_held[0usize..1usize])
    let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
    if pair_error != ok { ret (zero, pair_error) }
    pair[0usize] = swatch(color, 15.0, 17.0, 0.0)
    pair[1usize] = text
    ret (widget.stack(0u64, looks.size_style(15.0, 17.0), pair[0usize..2usize]), ok)
}

// round 46: the Windows light look draws what is not artwork of the Computed rows' pictures (the strip's gradient, the tag boxes' fills) and
// keeps small tiles of the artwork itself (the colour discs, the strip's marker, the tag letters), all cut from the 1:1 capture
fn light_on(t: *const control.Theme) -> bool { ret t.tokens.profile == .Windows && !style.windows_dark_on() }

// v3's four colour icons: the White, Black, Red and Green mana pictures (mtg.delphiimg) as the library's tiles.
fn colour_discs(a: *mem.Arena, out: *widget.Node) -> err {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret parts_error }
    var xs = [4]f32{ 43.0, 62.0, 81.0, 100.0 }
    var ids = [4]usize{ 0usize, 2usize, 3usize, 4usize }
    var i = 0usize
    while i < 4usize {
        let (tile, tile_error) = deck_picture(a, ids[i], 18usize)
        if tile_error != ok { ret tile_error }
        let (disc, disc_error) = wintile.tile_node(a, 18usize, 18usize, tile)
        if disc_error != ok { ret disc_error }
        parts[i] = widget.positioned(0u64, xs[i], 1.0, style.defaults(), mem_one_node(a, disc))
        i += 1usize
    }
    *out = widget.stack(0u64, looks.size_style(160.0, 17.0), parts[0usize..4usize])
    ret ok
}

fn hex_digit(v: u32) -> u8 {
    if v < 10u32 { ret u8(48u32 + v) }
    ret u8(55u32 + v)
}

// The cells of the Computed rows as the capture shows them; the pictures (the Land, Crea and Spell icons, the colour discs) are
// artwork and stand in as plain discs.
fn computed_editor(a: *mem.Arena, t: *const control.Theme, index: usize, out: *widget.Node) -> err {
    let (tahoma, tahoma_error) = value_face(a, t)
    if tahoma_error != ok { ret tahoma_error }
    let (copies, copies_error) = mem.alloc[control.Theme](a, 1usize)
    if copies_error != ok { ret copies_error }
    copies[0usize] = tahoma
    let tt = &copies[0usize]
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize)
    if parts_error != ok { ret parts_error }
    if index == 9usize || index == 10usize {
        // the value cells' numbers, each centred where the capture centres it (x of the capture, the editor starts at 169)
        let (kids, kids_error) = mem.alloc[widget.Node](a, 3usize)
        if kids_error != ok { ret kids_error }
        var n = 0usize
        var texts = [3]str{ "12", "0", "" }
        var centres = [3]f32{ 206.0, 287.5, 0.0 }
        var count = 2usize
        if index == 10usize {
            texts = [3]str{ "2", "8", "2" }
            centres = [3]f32{ 192.5, 247.5, 301.5 }
            count = 3usize
        }
        var at = 0usize
        while at < count {
            let (num, num_error) = centred(a, tt, texts[at], 40.0, 17.0)
            if num_error != ok { ret num_error }
            // (the 1:1 capture's numbers stand a pixel further right)
            var nudge: f32 = 0.0
            if t.tokens.profile == .Windows && !style.windows_dark_on() { nudge = 1.0 }
            kids[n] = widget.positioned(0u64, centres[at] - 169.0 - 20.0 + nudge, 0.0, style.defaults(), mem_one_node(a, num))
            n += 1usize
            at += 1usize
        }
        *out = widget.stack(0u64, looks.size_style(160.0, 17.0), kids[0usize..n])
        ret ok
    }
    if index == 11usize {
        // v3's four colour icons, the capture's pixels (artwork)
        ret colour_discs(a, out)
    }
    if index == 13usize {
        // "Very Aggressive" centred over a bar that runs from red to green
        let (word, word_error) = centred(a, tt, "Very Aggressive", 153.0, 17.0)
        if word_error != ok { ret word_error }
        // v3's red-to-green bar with its marker, the capture's pixels (artwork), under the word
        let (strip, strip_error) = deckprops.strategy_strip(a, 0usize)
        if strip_error != ok { ret strip_error }
        let (col, col_error) = mem.alloc[widget.Node](a, 2usize)
        if col_error != ok { ret col_error }
        col[0usize] = word
        col[1usize] = widget.positioned(0u64, 0.0, 15.0, style.defaults(), mem_one_node(a, strip))
        *out = widget.stack(0u64, looks.size_style(160.0, 24.0), col[0usize..2usize])
        ret ok
    }
    if index == 14usize {
        // v3's five tags S M E L V, the capture's pixels (artwork)
        let (kids, kids_error) = mem.alloc[widget.Node](a, 5usize)
        if kids_error != ok { ret kids_error }
        var states = [5]usize{ 1usize, 1usize, 1usize, 0usize, 0usize }
        var f = 0usize
        while f < 5usize {
            let (letter, letter_error) = deckprops.picture(a, 64usize + f * 4usize + states[f])
            if letter_error != ok { ret letter_error }
            kids[f] = widget.positioned(0u64, 42.0 + 15.0 * f32(f), 1.0, style.defaults(), mem_one_node(a, letter))
            f += 1usize
        }
        let tags = widget.stack(0u64, looks.size_style(160.0, 19.0), kids[0usize..5usize])
        // the tags' last pixel row lies on the row's hairline, under the tags only
        let (runs, runs_error) = mem.alloc[widget.Node](a, 2usize)
        if runs_error != ok { ret runs_error }
        var red = 0xB26A6Cu32
        var green = 0x6CA851u32
        if foot_pressed {
            red = 0xAF7577u32
            green = 0x76A761u32
        }
        runs[0usize] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), mem_one_node(a, swatch(red, 45.0, 1.0, 0.0)))
        runs[1usize] = widget.positioned(0u64, 45.0, 0.0, style.defaults(), mem_one_node(a, swatch(green, 30.0, 1.0, 0.0)))
        let foot = widget.stack(0u64, looks.size_style(75.0, 1.0), runs[0usize..2usize])
        let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
        if pair_error != ok { ret pair_error }
        pair[0usize] = widget.positioned(0u64, 0.0, 1.0, style.defaults(), mem_one_node(a, tags))
        pair[1usize] = widget.positioned(0u64, 41.0, 18.0, style.defaults(), mem_one_node(a, foot))
        var shown = 2usize
        if light_on(t) { shown = 1usize }
        *out = widget.stack(0u64, looks.size_style(160.0, light_h(t, 17.0, 19.0)), pair[0usize..shown])
        ret ok
    }
    *out = widget.spacer(0u64, 1.0)
    ret ok
}

// round 43: the face of a value cell under the Windows look: Segoe UI 11 as the 1:1 capture draws it, Tahoma in the dark look
fn value_face(a: *mem.Arena, t: *const control.Theme) -> (control.Theme, err) {
    if style.windows_dark_on() {
        let (tahoma, tahoma_error) = control.windows_tahoma_theme(a, t, 11.0)
        ret (tahoma, tahoma_error)
    }
    let (segoe, segoe_error) = control.windows_segoe_theme(a, t, 11.0)
    ret (segoe, segoe_error)
}

// The idle cell: plain text, in Tahoma under the Windows look (v3 draws an editor only in the
// focused row).
fn editor_of(ctx: *void, a: *mem.Arena, index: usize, out: *widget.Node) -> err {
    let t = mem.cast[*const control.Theme](ctx)
    if windows_rows && (index == 9usize || index == 10usize || index == 11usize || index == 13usize || index == 14usize) { ret computed_editor(a, t, index, out) }
    var made: widget.Node = zero
    var made_error: err = ok
    if t.tokens.profile == .Windows {
        // round 43: the 1:1 capture draws the value cells in Segoe UI 11 (its labels stay Tahoma), the dark look keeps its Tahoma
        let (face, face_error) = value_face(a, t)
        if face_error != ok { ret face_error }
        let (copies, copies_error) = mem.alloc[control.Theme](a, 1usize)
        if copies_error != ok { ret copies_error }
        copies[0usize] = face
        let (node, node_error) = control.text(a, 0u64, values(index), &copies[0usize], control.text_options())
        made = node
        made_error = node_error
    } else {
        let (node, node_error) = control.text(a, 0u64, values(index), t, control.text_options())
        made = node
        made_error = node_error
    }
    if made_error != ok { ret made_error }
    *out = made
    ret ok
}

fn grid(a: *mem.Arena, t: *const control.Theme, key: widget.Key, collapsed: []const widget.Key) -> (widget.Node, err) {
    foot_pressed = false
    let source = collection.PropertySource { ctx: mem.cast[*void](t), count: count_of, property: property_at, editor: editor_of }
    var options = collection.property_grid_options()
    options.selected = NAME_KEY + u64(pick.selected)
    options.height = 425.0
    let (made, made_error) = collection.property_grid_of(a, key, t, "Deck properties", source, collapsed, widget.Change[widget.Key] { ctx: zero, invoke: noop_key }, 164.0, 330.0, options)
    ret (made, made_error)
}

fn build(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    try shapes(a, t.tokens.profile == .Windows)
    // round 43: the 1:1 set has one Deck Properties grab (the Probe Deck under D:\Temp), which stands for the first sheet's too
    desktop = t.tokens.profile == .Windows && style.windows_dark_on()
    let (shut, shut_error) = mem.alloc[widget.Key](a, 2usize)
    if shut_error != ok { ret (0usize, shut_error) }
    shut[0usize] = collection.property_group_key("General")
    shut[1usize] = collection.property_group_key("Computed")
    let (left, left_error) = grid(a, t, 1000u64, shut[0usize..0usize])
    if left_error != ok { ret (0usize, left_error) }
    let (right, right_error) = grid(a, t, 2000u64, shut[0usize..2usize])
    if right_error != ok { ret (0usize, right_error) }
    cells[0usize] = looks.Cell { caption: "Deck Properties: all categories open, Name focused", node: left, drive: .None }
    cells[1usize] = looks.Cell { caption: "General and Computed shut", node: right, drive: .None }
    ret (2usize, ok)
}

// ---- sheet 2: vertical_grid_states, the five interaction states of Deck Properties ---------------------------------
// ref/windows/vertical_grid_states.png: crops of states/vertical-grid-*-deck-properties-*@1x.png at (16, 79), 330 x 425,
// laid out as the sheet lays out its cells (three to a row). Name focused (its text selected), Author selected, Description
// selected with the open editor's ellipsis button, Archetype selected (the combo editor shows no button at rest), and the
// General category pressed (shut, with the focus rectangle on its caption).

type StateCtx = struct { t: *const control.Theme, mode: usize }

fn state_editor(ctx: *void, a: *mem.Arena, index: usize, out: *widget.Node) -> err {
    let c = mem.cast[*const StateCtx](ctx)
    var plain: widget.Node = zero
    let plain_error = editor_of(mem.cast[*void](c.t), a, index, &plain)
    if plain_error != ok { ret plain_error }
    *out = plain
    if c.t.tokens.profile != .Windows { ret ok }
    if c.mode == 0usize && index == 0usize {
        // the text selected: #0078D7 under white text, 2 in and 2 down
        let (face, face_error) = value_face(a, c.t)
        if face_error != ok { ret face_error }
        let (copies, copies_error) = mem.alloc[control.Theme](a, 1usize)
        if copies_error != ok { ret copies_error }
        copies[0usize] = face
        let (white, white_error) = control.colored_text(a, 0u64, values(0usize), &copies[0usize], control.text_options(), gl.raw(0xFFFFFFu32))
        if white_error != ok { ret white_error }
        var mark = style.defaults()
        mark.background = paint.Brush { Solid: gl.rgb(0x0078D7u32) }
        mark.height = style.Length { Px: 13.0 }
        mark.width = style.Length { Px: 52.04 }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret held_error }
        held[0usize] = white
        *out = widget.padded(0u64, 2.0, 2.0, 0.0, 0.0, style.defaults(), held[0usize..1usize])
        let (marked, marked_error) = mem.alloc[widget.Node](a, 1usize)
        if marked_error != ok { ret marked_error }
        marked[0usize] = widget.padded(0u64, 2.0, 0.0, 1.0, 0.0, mark, held[0usize..1usize])
        *out = widget.padded(0u64, 0.0, 0.76, 0.0, 0.0, style.defaults(), marked[0usize..1usize])
        if !style.windark_active() {
            // round 43: the 1:1 capture's selection is 52 x 13, flush with the cell's text origin, three rows down
            mark.width = style.Length { Px: 52.0 }
            // (the white text stands a row higher in the capture)
            let (lifted, lifted_error) = mem.alloc[widget.Node](a, 1usize)
            if lifted_error != ok { ret lifted_error }
            lifted[0usize] = widget.positioned(0u64, 0.0, 0.0 - 1.0, style.defaults(), held[0usize..1usize])
            marked[0usize] = widget.stack(0u64, mark, lifted[0usize..1usize])
            // (the cell centres its content on a half pixel: 2 puts the 13 rows on whole ones)
            *out = widget.padded(0u64, 0.0, 2.0, 0.0, 0.0, style.defaults(), marked[0usize..1usize])
        }
    }
    if c.mode == 2usize && index == 6usize {
        let (button, button_error) = ellipsis_button(a)
        if button_error != ok { ret button_error }
        let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
        if pair_error != ok { ret pair_error }
        pair[0usize] = widget.spacer(0u64, 1.0)
        pair[1usize] = widget.padded(0u64, 0.0, 1.0, 2.0, 0.0, style.defaults(), mem_one_node(a, button))
        var row = style.defaults()
        row.width = style.Length { Percent: 100.0 }
        *out = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, row, pair[0usize..2usize])
    }
    ret ok
}

fn mem_one_node(a: *mem.Arena, node: widget.Node) -> []const widget.Node {
    let (nodes, nodes_error) = mem.alloc[widget.Node](a, 1usize)
    if nodes_error != ok { ret zero }
    nodes[0usize] = node
    ret nodes[0usize..1usize]
}

fn state_grid(a: *mem.Arena, t: *const control.Theme, key: widget.Key, mode: usize) -> (widget.Node, err) {
    let (ctxs, ctxs_error) = mem.alloc[StateCtx](a, 1usize)
    if ctxs_error != ok { ret (zero, ctxs_error) }
    ctxs[0usize] = StateCtx { t: t, mode: mode }
    foot_pressed = mode == 4usize
    let source = collection.PropertySource { ctx: mem.cast[*void](&ctxs[0usize]), count: count_of, property: property_at, editor: state_editor }
    var options = collection.property_grid_options()
    options.height = 425.0
    var selected = NAME_KEY
    if mode == 1usize { selected = NAME_KEY + 1u64 }
    if mode == 2usize { selected = NAME_KEY + 6u64 }
    if mode == 3usize { selected = NAME_KEY + u64(archetype_index()) }
    if mode == 4usize { selected = collection.property_group_key("General") }
    options.selected = selected
    let (shut, shut_error) = mem.alloc[widget.Key](a, 1usize)
    if shut_error != ok { ret (zero, shut_error) }
    shut[0usize] = collection.property_group_key("General")
    var closed = shut[0usize..0usize]
    if mode == 4usize { closed = shut[0usize..1usize] }
    let (made, made_error) = collection.property_grid_of(a, key, t, "Deck properties", source, closed, widget.Change[widget.Key] { ctx: zero, invoke: noop_key }, 164.0, 330.0, options)
    ret (made, made_error)
}

fn build_states(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    try shapes(a, t.tokens.profile == .Windows)
    let captions = [5]str{ "Name focused, text selected", "Author selected", "Description selected, editor button", "Archetype selected", "General pressed" }
    var i = 0usize
    while i < 5usize {
        let (node, node_error) = state_grid(a, t, u64(3000usize + 1000usize * i), i)
        if node_error != ok { ret (0usize, node_error) }
        cells[i] = looks.Cell { caption: captions[i], node: node, drive: .None }
        i += 1usize
    }
    ret (5usize, ok)
}

// The states of the captures (states/vertical-grid-*): the Author row selected, and General shut with Computed open (what the
// press on the General caption leaves). One cell each, 330 x 425, the grid as in the first sheet.
fn build_state(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    try shapes(a, t.tokens.profile == .Windows)
    let (shut, shut_error) = mem.alloc[widget.Key](a, 2usize)
    if shut_error != ok { ret (0usize, shut_error) }
    shut[0usize] = collection.property_group_key("General")
    var closed = 0usize
    if pick.shut { closed = 1usize }
    let (one, one_error) = grid(a, t, 1000u64, shut[0usize..closed])
    if one_error != ok { ret (0usize, one_error) }
    cells[0usize] = looks.Cell { caption: "State", node: one, drive: .None }
    ret (1usize, ok)
}

fn main_states(a: *mem.Arena) -> err {
    pick.selected = 1usize
    let author = looks.Sheet { name: "vertical_grid_author", cells: 1usize, columns: 1usize, cell_w: 330.0, cell_h: 425.0, ctx: zero, build: build_state }
    try looks.run_all(a, &author)
    pick.selected = 0usize
    pick.shut = true
    let shutg = looks.Sheet { name: "vertical_grid_shut", cells: 1usize, columns: 1usize, cell_w: 330.0, cell_h: 425.0, ctx: zero, build: build_state }
    ret looks.run_all(a, &shutg)
}

// looks5-e: the five hover captures of Deck Properties (states/hover-vertical-grid-*: caption of Author, the General category's
// collapse button, the Archetype value cell, the Description value cell, the Name value cell); v3 shows no hover look on any of
// them (all five are pixel-identical to the rest grab), so the grid at rest with the pointer over those places must not change.
fn build_hover(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    try shapes(a, t.tokens.profile == .Windows)
    let captions = [5]str{ "Hover: caption of Author", "Hover: General category button", "Hover: Archetype value", "Hover: Description value", "Hover: Name value" }
    var k = 0usize
    while k < 5usize {
        let (shut, shut_error) = mem.alloc[widget.Key](a, 1usize)
        if shut_error != ok { ret (0usize, shut_error) }
        shut[0usize] = collection.property_group_key("General")
        let (node, node_error) = grid(a, t, u64(1000 + k * 1000), shut[0usize..0usize])
        if node_error != ok { ret (0usize, node_error) }
        var px: f32 = 80.0
        var py: f32 = 50.0
        if k == 1usize {
            px = 318.0
            py = 11.0
        }
        if k == 2usize {
            px = 250.0
            py = 283.0
        }
        if k == 3usize {
            px = 250.0
            py = 145.0
        }
        if k == 4usize {
            px = 250.0
            py = 31.0
        }
        looks.aim(k, px - 165.0, py - 212.5)
        cells[k] = looks.Cell { caption: captions[k], node: node, drive: .Hover }
        k += 1usize
    }
    ret (5usize, ok)
}

fn main(a: *mem.Arena, args: []str) -> err {
    if args.len > 1usize && args[1usize][0usize] == 104u8 {
        let hover = looks.Sheet { name: "vertical_grid_hover", cells: 5usize, columns: 3usize, cell_w: 330.0, cell_h: 425.0, ctx: zero, build: build_hover }
        ret looks.run_all(a, &hover)
    }
    // `vertical_grid.exe a` renders the Author and shut sheets, `s` the states sheet
    if args.len > 1usize && args[1usize][0usize] == 97u8 { ret main_states(a) }
    if args.len > 1usize {
        // `vertical_grid.exe states`: the states sheet alone
        let states = looks.Sheet { name: "vertical_grid_states", cells: 5usize, columns: 3usize, cell_w: 330.0, cell_h: 425.0, ctx: zero, build: build_states }
        ret looks.run_all(a, &states)
    }
    let sheet = looks.Sheet { name: "vertical_grid", cells: 2usize, columns: 2usize, cell_w: 330.0, cell_h: 425.0, ctx: zero, build: build }
    ret looks.run_all(a, &sheet)
}

// v3 artwork of the Computed rows, cut from the Deck Properties grab (states/vertical-grid-author-deck-properties, at (16, 79)); RGB per pixel.
// round 45: the same pictures cut from the 1:1 capture (the Windows light look; the other looks keep the first ones)
// round 46: the 1:1 capture's tiles of the Computed rows (see scripts/gen_vgtiles.py)
