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

fn put_box(a: *mem.Arena, x: f32, y: f32, w: f32, h: f32, rgb: u32) -> widget.Node {
    ret widget.positioned(0u64, x, y, style.defaults(), mem_one_node(a, swatch(rgb, w, h, 0.0)))
}

// one channel of a vertical ramp from `top` (row 0) to `mid` (row 10), rounded as the capture's is
fn ramp_channel(top: u32, mid: u32, row: i64) -> u32 {
    let v = (20i64 * i64(top) + 2i64 * (i64(mid) - i64(top)) * row + 10i64) / 20i64
    ret u32(v)
}

fn ramp_rgb(top: u32, mid: u32, row: i64) -> u32 {
    let r = ramp_channel((top >> 16u32) & 255u32, (mid >> 16u32) & 255u32, row)
    let g = ramp_channel((top >> 8u32) & 255u32, (mid >> 8u32) & 255u32, row)
    let b = ramp_channel(top & 255u32, mid & 255u32, row)
    ret (r << 16u32) | (g << 8u32) | b
}

// a flat `w` x `h` picture of one colour (a picture is not clipped by the row as boxes are; the tags run into the row's hairline)
fn flat_picture(a: *mem.Arena, rgb: u32, w: usize, h: usize) -> (widget.Node, err) {
    let (buf, buf_error) = mem.alloc[u8](a, w * h * 6usize)
    if buf_error != ok { ret (zero, buf_error) }
    var at = 0usize
    while at < w * h {
        var d = 0usize
        while d < 6usize {
            buf[at * 6usize + d] = hex_digit((rgb >> u32(20usize - 4usize * d)) & 15u32)
            d += 1usize
        }
        at += 1usize
    }
    let (node, node_error) = gl.pixels(a, buf[0usize..w * h * 6usize], f32(w), f32(h))
    ret (node, node_error)
}

// a tag box: eleven ramp rows and a flat foot of seven (the row's last row lies on the hairline, the capture has the tags run into it), `x` and `w` in the editor's pixels, from row `y`
fn tag_box(a: *mem.Arena, parts: []widget.Node, n: usize, x: f32, y: f32, w: f32, top: u32, mid: u32, bottom: u32) -> (usize, err) {
    var row = 0i64
    var k = n
    while row <= 10i64 {
        parts[k] = put_box(a, x, y + f32(row), w, 1.0, ramp_rgb(top, mid, row))
        k += 1usize
        row += 1i64
    }
    let (flat, flat_error) = flat_picture(a, bottom, usize(w), 7usize)
    if flat_error != ok { ret (k, flat_error) }
    parts[k] = widget.positioned(0u64, x, y + 11.0, style.defaults(), mem_one_node(a, flat))
    ret (k + 1usize, ok)
}

fn light_tags(a: *mem.Arena, out: *widget.Node) -> err {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 29usize)
    if parts_error != ok { ret parts_error }
    let (red_end, red_error) = tag_box(a, parts, 0usize, 42.0, 0.0, 45.0, 0xECC9C9u32, 0xCF7272u32, 0xBF4444u32)
    if red_error != ok { ret red_error }
    let (green_end, green_error) = tag_box(a, parts, red_end, 87.0, 0.0, 30.0, 0xCAE7BCu32, 0x75C250u32, 0x48AE17u32)
    if green_error != ok { ret green_error }
    var n = green_end
    var xs = [5]f32{ 44.0, 58.0, 75.0, 90.0, 104.0 }
    var ws = [5]f32{ 12.0, 13.0, 10.0, 10.0, 11.0 }
    var hs = [5]f32{ 14.0, 13.0, 13.0, 13.0, 13.0 }
    var pics = [5]str{ vg_letter_c0(), vg_letter_c1(), vg_letter_c2(), vg_letter_c3(), vg_letter_c4() }
    var i = 0usize
    while i < 5usize {
        let (letter, letter_error) = gl.pixels(a, pics[i], ws[i], hs[i])
        if letter_error != ok { ret letter_error }
        parts[n] = widget.positioned(0u64, xs[i], 2.0, style.defaults(), mem_one_node(a, letter))
        n += 1usize
        i += 1usize
    }
    *out = widget.stack(0u64, looks.size_style(160.0, 19.0), parts[0usize..n])
    ret ok
}

// round 85: the dark twin of the tags: deep red and green boxes with white letters (the capture's dark letters on mapped pastel boxes were 2.7 : 1), 9.4 and 6.5 : 1
fn dark_tags(a: *mem.Arena, t: *const control.Theme, out: *widget.Node) -> err {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 7usize)
    if parts_error != ok { ret parts_error }
    var red = looks.size_style(45.0, 19.0)
    red.background = paint.Brush { Solid: style.hex_raw(0x7A2E2Eu32) }
    var green = looks.size_style(30.0, 19.0)
    green.background = paint.Brush { Solid: style.hex_raw(0x2E6B1Fu32) }
    parts[0usize] = widget.positioned(0u64, 42.0, 0.0, style.defaults(), mem_one_node(a, widget.box(0u64, red, zero)))
    parts[1usize] = widget.positioned(0u64, 87.0, 0.0, style.defaults(), mem_one_node(a, widget.box(0u64, green, zero)))
    var xs = [5]f32{ 46.0, 60.0, 76.0, 91.0, 105.0 }
    var letters = [5]str{ "S", "M", "E", "L", "V" }
    var i = 0usize
    while i < 5usize {
        let (text, text_error) = control.colored_text(a, 0u64, letters[i], t, control.text_options(), style.hex_raw(0xFFFFFFu32))
        if text_error != ok { ret text_error }
        parts[2usize + i] = widget.positioned(0u64, xs[i], 1.0, style.defaults(), mem_one_node(a, text))
        i += 1usize
    }
    *out = widget.stack(0u64, looks.size_style(160.0, 19.0), parts[0usize..7usize])
    ret ok
}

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

// the red-to-green bar under the word: the capture's ramp is linear in each channel (fitted to its 160 columns, within two levels), in 2 px
// steps as the capture's own pairs of equal columns are, as one 160 x 5 picture built here (a picture is not clipped by the row as boxes are)
fn strip_bar(a: *mem.Arena) -> (str, err) {
    let (buf, buf_error) = mem.alloc[u8](a, 4800usize)
    if buf_error != ok { ret ("", buf_error) }
    var x = 0usize
    while x < 160usize {
        let centre = f32(x / 2usize) * 2.0 + 1.0
        let red = u32(252.34 - 1.5803 * (centre - 0.5) + 0.5)
        let green = u32(1.33 + 0.7933 * (centre - 0.5) + 0.5)
        var row = 0usize
        while row < 5usize {
            let at = (row * 160usize + x) * 6usize
            buf[at] = hex_digit(red / 16u32)
            buf[at + 1usize] = hex_digit(red % 16u32)
            buf[at + 2usize] = hex_digit(green / 16u32)
            buf[at + 3usize] = hex_digit(green % 16u32)
            buf[at + 4usize] = 48u8
            buf[at + 5usize] = 48u8
            row += 1usize
        }
        x += 1usize
    }
    ret (buf[0usize..4800usize], ok)
}

// ... with the marker's tile over its left end
fn light_strip(a: *mem.Arena, out: *widget.Node) -> err {
    let (pix, pix_error) = strip_bar(a)
    if pix_error != ok { ret pix_error }
    let (bar, bar_error) = gl.pixels(a, pix, 160.0, 5.0)
    if bar_error != ok { ret bar_error }
    let (marker, marker_error) = gl.pixels(a, vg_marker_c(), 9.0, 10.0)
    if marker_error != ok { ret marker_error }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret parts_error }
    parts[0usize] = widget.positioned(0u64, 0.0, 6.0, style.defaults(), mem_one_node(a, bar))
    parts[1usize] = widget.positioned(0u64, 0.0, 1.0, style.defaults(), mem_one_node(a, marker))
    *out = widget.stack(0u64, looks.size_style(160.0, 11.0), parts[0usize..2usize])
    ret ok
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
        var strip: widget.Node = zero
        var strip_error: err = ok
        if light_on(t) {
            strip_error = light_strip(a, &strip)
        } else {
            let (picture, picture_error) = gl.pixels(a, vg_strip(), vg_strip_w(), vg_strip_h())
            strip = picture
            strip_error = picture_error
        }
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
        var tags: widget.Node = zero
        var tags_error: err = ok
        if style.windows_dark_on() {
            tags_error = dark_tags(a, t, &tags)
        } else if t.tokens.profile == .Windows {
            tags_error = light_tags(a, &tags)
        } else {
            let (picture, picture_error) = gl.pixels(a, vg_legality(), vg_legality_w(), vg_legality_h())
            tags = picture
            tags_error = picture_error
        }
        if tags_error != ok { ret tags_error }
        // the tags' last pixel row lies on the row's hairline, under the tags only
        let (foot, foot_error) = gl.pixels(a, foot_pixels(), vg_legality_foot_w(), vg_legality_foot_h())
        if foot_error != ok { ret foot_error }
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
        let (button, button_error) = gl.pixels(a, light_pic(c.t, gl.gx_ellipsis_button(), vg_ellipsis_c()), gl.gx_ellipsis_button_w(), gl.gx_ellipsis_button_h())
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
fn vg_ellipsis_c() -> str { ret "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF9F9F9DCDCDCD3D3D3D0D0D0D0D0D0D0D0D0D0D0D0D0D0D0D0D0D0D0D0D0D0D0D0DFDFDFF9F9F9FFFFFFFFFFFFF9F9F9D3D3D3E7E7E7FBFBFBFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFBFBFBE9E9E9D3D3D3F9F9F9FFFFFFDFDFDFEAEAEAFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDE6E6E6DCDCDCFFFFFFD0D0D0FAFAFAFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFAFAFAD3D3D3FFFFFFD0D0D0FDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDD0D0D0FFFFFFD0D0D0FDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDD0D0D0FFFFFFD0D0D0FDFDFDFDFDFDFDFDFD000000FDFDFDFDFDFD000000FDFDFDFDFDFD000000FDFDFDFDFDFDFDFDFDD0D0D0FFFFFFD0D0D0FDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDD0D0D0FFFFFFD0D0D0FDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDD0D0D0FFFFFFD0D0D0FDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDD0D0D0FFFFFFD3D3D3FAFAFAFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFAFAFAD0D0D0FFFFFFDCDCDCE6E6E6FDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDE9E9E9DFDFDFFFFFFFF9F9F9D3D3D3E9E9E9FAFAFAFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFDFAFAFAE6E6E6D3D3D3F9F9F9FFFFFFFFFFFFF9F9F9D2D2D2BBBBBBBABABABABABABABABABABABABABABABABABABABABABEBEBED0D0D0F9F9F9FFFFFF" }
fn vg_strip() -> str { ret "909090909090909090909090909090909090909090F2F2F2FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFDCB685AFCFE9F2F9FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFDCB6867F786F6F6F6F6F6F9FC5E7F1F8FFFFDCB7867F786F6F6F6F6F6F9FC4E7F0F8FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF6F6F626F6F626F6F626F6F626F6F626F6F620D0D0CE0E0E0FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFE1FFFFE1FFFFE1FFFFE1FFFFE19D9D8B737371EEEEEEFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF2F2D6FFFFE1FFFFE1FFFFE1FFFFE11E1E1AE0E0E0FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFE1E1C7FFFFE1FFFFE1FFFFE19D9D8B737371EEEEEEFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF8D8071F2F2D6FFFFE1FFFFE11E1E1ADC8380F99491F99591F79591F79591F69691F69691F59691F49791F49791F39791F39791F29891F19991F19991F09991EE9A91EE9A91ED9A91ED9A91EC9B91EB9B91EB9B91EA9C91EA9C91E99D91E89D91E89D91E79D91E69E91E69E91E59F91E49F91E49F91E2A091E2A091E1A091E1A091E0A191DFA191DFA191DEA291DEA291DDA391DCA391DCA391DBA491D9A491D9A491D8A591D8A591D7A591D6A691D6A691D5A691D5A691D4A791D3A891D3A891D2A891D1A991D1A991D0A991CFA991CFAA91CDAA91CDAA91CCAB91CCAB91CBAB91CAAC91CAAC91C9AC91C9AC91C8AD91C7AE91C7AE91C6AE91C4AF91C4AF91C3AF91C3B091C2B091C1B091C1B091C0B191C0B191BFB291BEB291BEB291BDB391BCB391BCB391BAB491BAB491BAB491B8B591B8B591B7B591B7B691B6B691B5B791B5B791B4B791B3B891B3B891B2B891B2B991B1B991B0B991B0B991AEBA91AEBA91ADBB91ACBB91ACBB91ABBB91ABBC91AABC91A9BD91A9BD91A8BD91A7BE91A6BE91A5BE91A5BF91A5BF91A3BF91A3BF91A2C091A2C091A1C191A0C191A0C1919FC1919EC2919DC2919DC3919DC3919CC3919BC4919AC49199C49199C59198C59197C69197C69196C69195C79195C79194C79194C79193C89192C89191C8911E0000E1E1C7FFFFE19E9E8C6E130FE20600F20600F00800ED0900ED0900EA0A00EA0A00E80C00E50D00E50D00E30E00E30E00E01000DE1100DE1100DB1200D81300D81300D61500D61500D31600D11700D11700CE1900CE1900CB1A00C91B00C91B00C61C00C41E00C41E00C11F00C11F00BF2000BC2200BC2200B92300B92300B72400B42500B42500B22700B22700AF2800AD2900AD2900AA2B00A72C00A72C00A52D00A52D00A22F00A03000A030009D31009D31009B32009834009834009535009336009336009038009038008E39008B3A008B3A00893B00893B00863D00833E00833E00813F00813F007F41007C42007C42007A43007745007645007446007446007247006F48006F48006D4A006C4A006A4B00684C00674C00654E00624F00624F006050005F50005D51005B53005A53005854005854005655005357005257005058004E59004D59004B5B004B5B00495C00465D00465D00445E00435E004160003E61003E61003C62003B62003964003765003665003466003267003167002F69002E69002C6A002A6B00296B00276D00276D00256E00226F00216F001F70001D72001C72001A73001A73001874001576001576001377001277001078000D7A000D7A000B7B00087C00087C00067D00057D00037F000180000080007C01008D8171F2F2D61E1E1AD80400F20600F20600F00800ED0900ED0900EA0A00EA0A00E80C00E50D00E50D00E30E00E30E00E01000DE1100DE1100DB1200D81300D81300D61500D61500D31600D11700D11700CE1900CE1900CB1A00C91B00C91B00C61C00C41E00C41E00C11F00C11F00BF2000BC2200BC2200B92300B92300B72400B42500B42500B22700B22700AF2800AD2900AD2900AA2B00A72C00A72C00A52D00A52D00A22F00A03000A030009D31009D31009B32009834009834009535009336009336009038009038008E39008B3A008B3A00893B00893B00863D00833E00833E00813F00813F007F41007C42007C42007A43007745007645007446007446007247006F48006F48006D4A006C4A006A4B00684C00674C00654E00624F00624F006050005F50005D51005B53005A53005854005854005655005357005257005058004E59004D59004B5B004B5B00495C00465D00465D00445E00435E004160003E61003E61003C62003B62003964003765003665003466003267003167002F69002E69002C6A002A6B00296B00276D00276D00256E00226F00216F001F70001D72001C72001A73001A73001874001576001576001377001277001078000D7A000D7A000B7B00087C00087C00067D00057D00037F00018000008000FA03001D00008080716F130FE50500F20600F20600F00800ED0900ED0900EA0A00EA0A00E80C00E50D00E50D00E30E00E30E00E01000DE1100DE1100DB1200D81300D81300D61500D61500D31600D11700D11700CE1900CE1900CB1A00C91B00C91B00C61C00C41E00C41E00C11F00C11F00BF2000BC2200BC2200B92300B92300B72400B42500B42500B22700B22700AF2800AD2900AD2900AA2B00A72C00A72C00A52D00A52D00A22F00A03000A030009D31009D31009B32009834009834009535009336009336009038009038008E39008B3A008B3A00893B00893B00863D00833E00833E00813F00813F007F41007C42007C42007A43007745007645007446007446007247006F48006F48006D4A006C4A006A4B00684C00674C00654E00624F00624F006050005F50005D51005B53005A53005854005854005655005357005257005058004E59004D59004B5B004B5B00495C00465D00465D00445E00435E004160003E61003E61003C62003B62003964003765003665003466003267003167002F69002E69002C6A002A6B00296B00276D00276D00256E00226F00216F001F70001D72001C72001A73001A73001874001576001576001377001277001078000D7A000D7A000B7B00087C00087C00067D00057D00037F00018000008000FA03007C01000D0000DA0400F50500F20600F20600F00800ED0900ED0900EA0A00EA0A00E80C00E50D00E50D00E30E00E30E00E01000DE1100DE1100DB1200D81300D81300D61500D61500D31600D11700D11700CE1900CE1900CB1A00C91B00C91B00C61C00C41E00C41E00C11F00C11F00BF2000BC2200BC2200B92300B92300B72400B42500B42500B22700B22700AF2800AD2900AD2900AA2B00A72C00A72C00A52D00A52D00A22F00A03000A030009D31009D31009B32009834009834009535009336009336009038009038008E39008B3A008B3A00893B00893B00863D00833E00833E00813F00813F007F41007C42007C42007A43007745007645007446007446007247006F48006F48006D4A006C4A006A4B00684C00674C00654E00624F00624F006050005F50005D51005B53005A53005854005854005655005357005257005058004E59004D59004B5B004B5B00495C00465D00465D00445E00435E004160003E61003E61003C62003B62003964003765003665003466003267003167002F69002E69002C6A002A6B00296B00276D00276D00256E00226F00216F001F70001D72001C72001A73001A73001874001576001576001377001277001078000D7A000D7A000B7B00087C00087C00067D00057D00037F00018000008000D34646D34646554546C14746D14846CF4846CF4846CE4946CC4A46CC4A46CA4A46CA4A46C94B46C84C46C74C46C64D46C64D46C54E46C34E46C34E46C24F46C05046C05046BF5146BF5146BD5146BC5246BC5246BA5346BA5346B95346B85446B75446B65546B55646B55646B35646B35646B25746B05846B05846AE5946AE5946AD5946AC5A46AB5A46AA5B46AA5B46A95B46A85C46A75C46A65D46A45E46A45E46A35E46A35E46A15F46A06046A060469F61469E61469D61469C62469B62469A63469963469964469765469765469665469466469466469366469366469167469068468F68468F69468E69468D6A468C6A468B6A468A6B46886C46886C46876D46876D46856D46846E46846E46836F46826F46816F468070467F70467E71467D72467D72467B72467B72467A73467874467874467775467775467675467476467476467377467177467178467078467079466E79466D7A466D7A466B7A466B7A466A7B46687C46687C46677D46667D46657E46647E46647E46637F46617F46617F465F80465F81465E81465C82465C82465B83465B83465A83465884465884465785465586465586465486465486465287465188465188464F88464F89464E89464C8A464C8A464B8B464A8B46498B46488C46488C46478D46458E46458E46" }
fn vg_strip_w() -> f32 { ret 160.0 }
fn vg_strip_h() -> f32 { ret 11.0 }
fn vg_legality() -> str { ret "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEECECEEBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6EBC6C6CDE0BAC7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8C7E6B8F4FAF1FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFECC6C6E9BDBDE9BDBDE9BDBDE8BDBDE8BDBDE8BDBDE7BCBCE7BCBCE7BCBCE7BDBDE8BDBDE8BDBDE9BDBDE9BDBDE9BDBDE8BDBDE8BDBDE7BDBDE7BDBDE7BDBDE8BDBDE8BDBDE8BDBDE7BDBDE7BCBCE7BDBDE8BDBDE8BDBDE9BDBDE9BDBDE9BDBDE9BDBDE8BDBDE8BDBDE7BDBDE7BCBCE6BCBCE6BCBCE7BCBCE7BDBDE8BDBDE8BDBDE9BDBDE9BDBDC5DCB0BEE2ADBEE2ADBEE2ADBEE2ADBEE1ADBEE1ADBEE1ADBEE2ADBEE2ADBEE2ADBEE2ADBEE2ADBEE2ADBEE2ADBEE2ADBEE2ADBEE2ADBEE2ADBEE1ADBEE1ADBEE2ADBEE2ADBEE2ADBEE2ADBEE1ADBEE1ADBEE2ADBEE2ADBEE2ADF3FAEFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFE9BFBFE6B4B4E6B4B4E5B4B4E4B4B4E1B3B3DEB2B2DBB1B1DAB0B0DBB0B0DEB2B2E2B3B3E4B4B4E5B4B4E6B4B4E6B4B4E5B3B3E2B3B3DEB2B2DEB1B1DFB2B2E2B3B3E3B3B3E1B3B3DEB2B2DDB1B1DFB2B2E2B3B3E4B4B4E5B4B4E6B4B4E6B4B4E6B4B4E5B3B3E2B3B3DEB2B2DCB1B1DAB0B0DAB0B0DBB0B0DDB1B1E1B3B3E4B3B3E5B4B4E6B4B4BED7A5B6DEA2B6DEA2B5DEA2B4DBA1B3D9A1B3D8A1B4DAA1B5DDA2B6DEA2B6DEA2B6DEA2B6DEA2B6DEA2B6DEA2B6DEA2B6DEA2B5DDA2B4DBA1B3D9A1B3D9A1B4DBA2B5DDA2B5DCA2B4DAA1B3D9A1B4DAA1B5DCA2B5DEA2B6DEA2F1F9EDFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFE7B7B7E3ABABE2ABABE1ABABDCA9A9D6A9A9D7B4B4DCC1C1DCC2C2DCBEBEDAB6B6DAAAAADFAAAAE2ABABE3ABABE3ABABE0AAAAD9A8A8E2C3C3E3C7C7DCB9B9D9AAAADAA9A9D6A7A7E1C2C2E3C7C7DFBFBFDAACACDFAAAAE2ABABE3ABABE3ABABE3ABABE0AAAAD9A8A8E2C2C2E1C7C7E0C6C6DFC6C6E1C7C7E3C8C8DBAEAEDEAAAAE2ABABE3ABABB6D39BADDB97ADDB97ACD896A9D296C4DFB7CAE1BEB1D5A0ACD697ADDA97ADDB97ADDB97ADDB97ADDB97ADDB97ADDB97ADDA97ACD896B1D69FC5DFB9C1DCB4ADD49BAAD596AAD396BBD9ACC8E0BCB7D8A7ACD798ADDA97ADDB97EFF8EBFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFE4AFAFE0A2A2DFA2A2DAA1A1D19F9FDABDBDE8DBDBF1EBEBEEE8E8F1E9E9ECDEDED5A7A7D9A0A0DFA2A2E0A2A2E0A2A2DAA0A0CE9D9DF3E8E8F9F6F6EEE1E1CFA5A5CD9C9CCEA6A6F2EAEAF9F6F6EEE4E4D3A8A8D9A0A0DFA2A2E0A2A2E0A2A2E0A2A2DAA0A0CE9D9DF2E7E7F9F6F6F9F6F6F9F6F6F9F6F6FAF6F6D8ADADD9A1A1DFA2A2E0A2A2AFCE90A5D78CA5D78CA2D28B9EC88AE7F1E2F6F9F5B5D3A7A3CF8DA4D58CA5D78CA5D78CA5D78CA5D78CA5D78CA5D78CA5D68CA2D28BA9CE98E9F2E4EBF2E7ABCD9A9FCA8B9DC68ADAE8D3F4F8F2B9D6ACA4D08EA4D58CA5D78CEEF7E9FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFE2A8A8DD9A9ADC9A9AD39696CDA3A3F0E8E8F9F7F7D9CFCFD1BFBFDDCCCCF0E6E6D1A1A1D59898DC9999DD9A9ADD9A9AD69898C59292F6EEEEFFFFFFFFFFFFCBADADBC9191DBC6C6FAF8F8FFFFFFF4F0F0CDA0A0D39797DC9999DD9A9ADD9A9ADD9A9AD69898C59292F5EDEDFFFFFFE2D9D9D9CBCBDDCCCCE2CECED19E9ED69898DC9999DD9A9AA8C9869DD3829DD38299CD8194BE7FECF3E8FFFFFFB3CEA59AC8839BD1829CD3829DD3829DD3829DD3829DD3829DD3829DD3829ACD8196C181E9F1E4FEFFFEAECAA195BE819BBE89ECF3E9FCFDFCA9CB9898C9819CD1829DD382ECF7E7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFDFA1A1DA9292D89191CD8D8DCDA9A9F8F3F3F8F7F7BEACACAC8E8EAE8686C9A6A6C99191D29090D99191DA9292DA9292D18F8FBE8888F5EDEDFFFFFFFEFEFEE1D5D5B39393EFE8E8FDFDFDFFFFFFF3EEEEC69898CE8E8ED89191DA9292DA9292DA9292D18F8FBE8888F4EBEBFFFFFFCABABAB89D9DBE9D9DC59999CA8F8FD39090D99191DA9292A0C57C94CF7794CF7791C8778AB774EAF2E7FFFFFFABC89E91C37992CD7794CF7794CF7794CF7794CF7794CF7794CF7794CF7792CB778DBD75CCDEC3F8FAF7C5D6BD8FB27EAEC7A3F2F6F0E2EADD9AC38790C77694CE7794CF77EBF6E5FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFDC9A9AD78989D58888CB8585C39393EFE6E6FEFDFDE6E0E0D5C7C7CBB2B2C29B9BC18484CD8686D58888D78989D78989CD8686B87E7EF4EBEBFFFFFFE7E2E2F9F8F8D1C2C2F7F4F4EAE7E7FBFAFAF2EDEDC28F8FCA8585D58989D78989D78989D78989CE8686B97E7EF3EAEAFFFFFFEDE8E8E4DADAE7D9D9E1C9C9CD8F8FD18787D68989D7898998C0718BCC6C8BCC6C88C46C80B169E8F1E5FFFFFFA5C39688BD6E8AC86C8BCB6C8BCC6C8BCC6C8BCC6C8BCC6C8BCC6C8BCC6C8AC96C85BD6B98BD86EDF3EAE9EFE78BA87DD0DCCAFAFBF9AFC9A289BB7189C66C8BCB6C8BCC6CE9F5E3FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFDA9292D48080D37F7FCA7D7DBB7A7ACCABABE2D4D4F0EBEBFDFCFCFCFAFAE8DCDCC08D8DC67D7DD17F7FD48080D48080CA7D7DB37575F3EAEAFFFFFFB7A3A3F2EEEEFBFAFAEFEAEACCC0C0F6F4F4F1ECECBD8787C67B7BD28080D48080D48080D48080CA7D7DB47575F2E8E8FFFFFFE6DEDEDBCBCBDFCACADDBEBEC98686CE7E7ED38080D4808091BC6783C86183C8617FBF6177AB5EE7F0E3FFFFFF9DBD8E7EB56380C16182C66182C76183C86183C86183C86183C86183C86183C7617FBE6079AD60E2ECDEFEFEFE95AB8CE7ECE4FBFCFB91B97D7DB96082C56183C86183C861E7F5E1FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFD78A8AD17777CF7676C77474BD7979AB7171AD8484B89E9EC6B7B7F0EDEDFEFEFEC8A4A4BF7676CC7575D07777D17777C67474AE6B6BF2E8E8FFFFFF9D7979E0D2D2FDFBFBC4ACACC0ABABF5F2F2F0EAEAB97F7FC27272CF7777D17777D17777D17777C67474AE6B6BF1E7E7FFFFFFB7A0A0A07575AA7474B47373BF7272CA7575D07777D1777789B75C7AC4567AC45677BB566EA653E5EFE1FFFFFF93B18570A55773B25476BA5578C0567AC3567AC4567AC4567AC4567AC4567AC45678BE5671AD53BFD5B5F7F9F6CCD5C9F3F5F2DAE5D581B36976B9557AC2567AC4567AC456E6F4DFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFD07575C85F5FC55D5DB95A5AC18585C49B9BAA7F7F8B5E5E8E6E6EE5DFDFFDFDFDBF9696B35E5EC25D5DC85E5EC85F5FBD5B5BA25151F0E4E4FFFFFF9B6565B47F7FD1A5A59B5C5CB79494F5F0F0EEE7E7AD6868B85959C65E5EC85F5FC85F5FC85F5FBD5B5BA25151EFE2E2FFFFFFC7B5B5B69696BD9595C69898B66262BF5C5CC75E5EC85F5F74AA3F62BA3862BA385EAF37549834E1ECDBFFFFFFB8C9B09ABB8B9BC2887BB55F62B03D61B63862B93862BA3862BA3862BA3862BA3861B6385AA73670A358E6EEE2FFFFFFFFFFFF8FB57E5EA43D5FB23762B93862BA3862BA38E1F2D9FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFC85E5EBF4444BA4242AC3D3DBD8282EADCDCDDCCCCBEA5A5CAB9B9F4F0F0E1CFCFA45B5BAA3F3FBA4242BF4444BF4444B440409A3636EFE0E0FFFFFF9D51519B3737A33A3A983636B88787F5EEEEEEE4E4A75252AF3E3EBD4343BF4444BF4444BF4444B440409A3636EEDEDEFFFFFFF9F7F7F2EDEDF2ECECF4ECECB15858B34040BD4343BF44445C9C1F48AE1748AE1744A4163A8D12DCEAD5FFFFFFF8F9F7EEF2ECECF2E99AC3874FA32646A91748AD1748AE1748AE1748AE1748AE1748AC1742A0153B8916D6E5CEFEFEFEFAFCF95D9B4040991546A91748AE1748AE1748AE17DCEFD3FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFC85E5EBF4444BC4343B13F3FB05D5DC89999D4B5B5D7BCBCD8BDBDCCA5A5AC6868A44040B34040BD4343BF4444BF4444B84141A63B3BD09B9BD8ADADAA4B4BAF3E3EB54040AC3D3DB66969D2A2A2CF9D9DAC4A4AB44040BE4444BF4444BF4444BF4444B84141A73B3BCD9999D2AAAACFA9A9CFA9A9D1AAAAD6ACACB04F4FB54040BE4444BF44445C9C1F48AE1748AE1745A7163F98149AC584ABCC9CABCA9CABCB9CACCE9C7FB7644CA42146A91748AE1748AE1748AE1748AE1748AE1748AE1745A6163F981491C07BABCD9AA6CB94519F2C43A21547AC1748AE1748AE1748AE17DCEFD3FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFC85E5EBF4444BE4444B84242AC3E3EA03939A04848A15050A352529C3B3BA63B3BB34040BB4343BF4444BF4444BF4444BC4343B44040AC3D3DAA3D3DB23F3FBA4242BD4343B84242AF3E3EA83C3CAA3D3DB23F3FBA4242BE4444BF4444BF4444BF4444BC4343B44040A83C3C9F38389B37379B37379E3838A63B3BB23F3FBA4242BE4444BF44445C9C1F48AE1748AE1747AB1744A4164099143C91133B8D133B8E133D9413419C1545A51647AB1748AE1748AE1748AE1748AE1748AE1748AE1747AB1744A516409A143D95133E971443A11546A91648AD1748AE1748AE1748AE17DCEFD3FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFC85E5EBF4444BE4444BD4444BA4242B54141B03F3FAE3E3EAF3E3EB34040B84141BC4343BE4444BF4444BF4444BF4444BF4444BC4343BA4242BA4242BC4343BE4343BE4444BD4444BB4242B94242BA4242BC4343BE4343BF4444BF4444BF4444BF4444BF4444BC4343B94242B64141B54141B54141B64141B84141BB4343BE4343BF4444BF44445C9C1F48AE1748AE1748AE1747AB1746A91645A61645A51645A51645A71646A91647AC1748AD1748AE1748AE1748AE1748AE1748AE1748AE1748AE1747AC1746A91645A71646A81647AB1647AD1748AE1748AE1748AE1748AE17DCEFD3FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFC85E5EBF4444BF4444BF4444BF4444BE4444BD4444BD4343BD4343BE4343BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF44445C9C1F48AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE17DCEFD3FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFC85E5EBF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF4444BF44445C9C1F48AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE1748AE17DCEFD3FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF" }
fn vg_legality_w() -> f32 { ret 160.0 }
fn vg_legality_h() -> f32 { ret 17.0 }
fn vg_legality_foot() -> str { ret "B77A7BB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6CB26A6C789E566CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA8516CA851" }
// round 17: the General-pressed capture's tag foot row (one pixel row, blended another way)
fn vg_legality_foot_pressed() -> str { ret "B38183AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577AF7577809E6576A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A76176A761" }
fn foot_pixels() -> str {
    if foot_pressed { ret vg_legality_foot_pressed() }
    ret vg_legality_foot()
}
fn vg_legality_foot_w() -> f32 { ret 75.0 }
fn vg_legality_foot_h() -> f32 { ret 1.0 }

// round 46: the 1:1 capture's tiles of the Computed rows (see scripts/gen_vgtiles.py)
fn vg_marker_c() -> str { ret "000000000000000000000000000000000000000000000000FFFFFFFFFFE1FFFFE1FFFFE1FFFFE1FFFFE1FFFFE1FFFFE1000000FFFFFFFFFFE1FFFFE1FFFFE1FFFFE1FFFFE1FFFFE1000000FFFFFFFFFFFF000000FFFFE1FFFFE1FFFFE1FFFFE1FFFFE1000000FFFFFFFFFFFF000000FFFFE1FFFFE1FFFFE1FFFFE1000000FFFFFFFFFFFFFFFFFFFC0100000000FFFFE1FFFFE1FFFFE1000000F20600F20600F00800FC0100000000FFFFE1FFFFE1000000F50500F20600F20600F00800FC0100FA0300000000FFFFE1000000F50500F20600F20600F00800FC0100FA0300000000000000F70400F50500F20600F20600F00800FC0100FA0300FA0300000000F70400F50500F20600F20600F00800" }
fn vg_letter_c0() -> str { ret "E7B8B8E7B8B8E6B8B8E5B7B7E4B7B7E2B6B6E2B6B6E2B6B6E4B7B7E6B7B7E6B8B8E7B8B8E4AFAFE3AFAFE0AEAEDBACACD5AAAAD1A9A9D0A8A8D3A9A9D8ABABDEADADE2AFAFE4AFAFE0A6A6DDA5A5D5A2A2CCA4A4DBC7C7EDE5E5EDE5E5E7DADADDC2C2D5A2A2DDA5A5E1A6A6DD9D9DD59A9AC89B9BF0EAEAFFFFFFF9F7F7EFE9E9FFFFFFFFFFFFCD9898D89B9BDE9D9DD99595CD9090D1B4B4FFFFFFF1EFEFA18686A68282B58D8DE1CCCCCA9090D59494DB9595D58C8CC98787C8A6A6FFFFFFFFFFFFCDC1C1B29898A77B7BB48080C68686D28B8BD88D8DD48383C98080B98080ECE3E3FFFFFFFFFFFFFFFFFFF8F5F5D1B9B9BA7A7ACC8181D48383D07A7AC97777B87272A97373C2A7A7E0D7D7FFFFFFFFFFFFFFFFFFB88888C27575D07A7ACC7171C26E6EC18484A66B6B935D5D8659597D5C5CECE9E9FFFFFFC6A5A5BA6B6BCC7171B94242A93C3CC69898EDE3E3BEA0A0885959A88E8EFFFFFFFFFFFF9A5555A93C3CBC4343BA4242AB3D3DB97F7FF6F1F1FFFFFFFFFFFFFFFFFFF5F1F1AD7A7A9A3737B34040BE4343BD4343B44040A33A3A9234349B5555A06161A262628E32329E3838B03F3FBB4242BF4444BE4444BB4343B54141AE3E3EA73B3BA43A3AA63B3BAD3E3EB54040BB4343BE4444BF4444BF4444BF4444BF4444BE4444BC4343BB4343BC4343BE4343BF4444BF4444BF4444BF4444" }
fn vg_letter_c1() -> str { ret "E6B7B7E5B7B7E3B7B7E3B7B7E4B7B7E6B7B7E6B7B7E5B7B7E3B7B7E3B6B6E4B7B7E5B7B7E6B8B8E2AEAEDDADADD7AAAAD6AAAAD9ABABDEADADDFAEAEDCADADD6AAAAD5AAAAD8ABABDEADADE2AFAFDCA4A4D1A1A1F6EFEFF5EFEFDDC5C5D1A1A1D4A2A2CC9F9FF5EFEFF5EFEFE7D6D6D3A2A2DDA5A5D69B9BC69595FFFFFFFFFFFFFFFFFFBF9393C49494D0B4B4FFFFFFFFFFFFF3EEEEC99696D79B9BD29292BD8B8BFFFFFFFFFFFFFFFFFFC5ACACAE8686F8F6F6FFFFFFFFFFFFF1ECECC18C8CD39393CD8989B78181FFFFFFFFFFFFFBFBFBFBFBFBA88B8BFFFFFFFBFBFBFFFFFFF0EAEABB8282CF8A8ACA8080B27777FFFFFFFFFFFFC2B3B3FFFFFFF7F4F4FFFFFFCAC0C0FFFFFFEFE9E9B67979CB8181C67777AC6E6EFFFFFFFFFFFF896464FFFFFFFFFFFFD5C8C8C0AFAFFFFFFFEEE7E7B16F6FC77777C26E6EA76464FFFFFFFFFFFF8D5B5BDAC7C7FFFFFF946161C2ABABFFFFFFEDE5E5AB6565C46E6EB03F3F913333FFFFFFFFFFFF822E2E9435359A37378C3232B99494FFFFFFE9DEDE953535B23F3FB440409C3737FFFFFFFFFFFF983636AC3D3DB13F3FA33A3AC59898FFFFFFECDFDFA03939B54141BA4242AE3E3EA23A3AA23A3AAE3E3EBA4242BD4343B44040A63B3B9E3838A23A3AAF3E3EBA4242BE4343BA4242B64141B64141BA4242BE4343BE4444BB4343B74141B54040B64141BA4242BE4343" }
fn vg_letter_c2() -> str { ret "E6B7B7E5B7B7E3B7B7E2B6B6E1B6B6E1B6B6E2B6B6E3B7B7E5B7B7E6B7B7E2AEAEDDADADD6AAAAD2A9A9D0A8A8D0A8A8D2A9A9D6AAAADDADADE2AEAEDCA4A4D1A1A1F6EFEFF4EFEFF4EFEFF4EFEFF5EFEFF6F0F0D4A2A2DCA5A5D69B9BC69595FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFCE9898D99C9CD29292BD8B8BFFFFFFFFFFFFAB9393A58282B08686BD8B8BCC9090D69494CD8989B78181FFFFFFFFFFFFDACFCFCFBCBCD6BEBED1ABABCA8888D48B8BCA8080B27777FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF4EAEAC77F7FD18282C67777AC6E6EFFFFFFFFFFFFB9A2A2A87F7FB68383BB7B7BC47676CE7A7AC26E6EA76464FFFFFFFFFFFF937070905C5C9F6161AD6666BE6C6CCA7171B03F3F913333FFFFFFFFFFFFF3EFEFE7DDDDEADEDEECDFDFA43A3AB64141B440409C3737FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFA33A3AB64141BA4242AE3E3E9C37379133338C32328D32329334349E3838AF3E3EBA4242BE4343BA4242B44040AF3E3EAE3E3EAE3E3EAF3E3EB44040BA4242BE4343" }
fn vg_letter_c3() -> str { ret "B9E0A7B9DEA6B8DDA6B8DDA6B9DEA6B9E0A7B9E0A7B9E0A7B9E0A7B9E0A7B0DA9BAED69BADD29BADD29BAED69BB0DA9BB1DC9CB1DC9CB1DC9CB1DC9CA6D490A2CB8FF0F6EDF0F5EDA8CD97A6D390A8D891A8D991A8D991A8D9919CCD8597BF83FFFFFFFFFFFFA6C7969CCC859FD486A0D586A0D586A0D58694C97B8DB779FFFFFFFFFFFF9DBF8D93C67A97D17C98D17C98D17C98D17C8BC47083B06DFFFFFFFFFFFF95B9838AC16F8ECC718FCD718FCD718FCD7182BF6579AA62FFFFFFFFFFFF8CB37A81BC6486C86686CA6686CA6686CA667ABB5A70A457FFFFFFFFFFFF82A87075AF587ABD5A7CC25B7DC45B7EC55B71B64F669E4CFFFFFFFFFFFF74976564994B6BA84D6FB34E73BC5074C15042A015368411FFFFFFFFFFFFF0F3EEDEE7DADFE9DA7AB160429F1547AB1744A4163B8E13FFFFFFFFFFFFFFFFFFFFFFFFFFFFFF9CC489429E1547AB1746A916429E153B8E13368411358011368311398B123F981444A41647AC1747AD1746A91644A41642A015429E15429F1543A21545A61647AB1748AD17" }
fn vg_letter_c4() -> str { ret "B9DFA7B9DEA6B8DDA6B8DEA6B9DFA7B9E0A7B9DFA7B8DEA6B8DDA6B9DEA6B9DFA7AFDA9BAED69BADD29BADD39BAFD79BAFD99BAFD79BADD39BADD29BAED69BAFDA9BA6D390B8D6AAF0F6EDD7E6D0A2CB8FA4D090A2CB8FD7E6D0F0F6EDB8D6AAA6D3909CCD859AC287FFFFFFFFFFFF96BD8398C48496BD83FFFFFFFFFFFF9AC2879CCD8595CA7B8FBB79F7F9F5FFFFFFA5C1988CB478A5C198FFFFFFF7F9F58FBB7995CA7B8DC97087BA6FB4CBA9FFFFFFD1DDCC7DA16BD1DDCCFFFFFFB4CBA987BA6F8DC97086C86681BC647DAA66FFFFFFFFFFFF6D8D5EFFFFFFFFFFFF7DAA6681BC6486C8667EC55B7ABD5A72A857F4F7F3FFFFFF93A68BFFFFFFF4F7F372A8577ABD5A7EC55B75C25073BD506BAB4DA2BE95FFFFFFFFFFFFFFFFFFA2BE956BAB4D73BD5075C25048AE1747AB17409A14397F18FFFFFFFFFFFFFFFFFF397F18409A1447AB1748AE1748AE1748AD1743A2153A8D13F0F5EEFFFFFFF0F5EE3A8D1343A21548AD1748AE1748AE1748AE1746A916429F153B8F13398A123B8F13429F1546A91648AE1748AE1748AE1748AE1747AD1746A91644A41643A21544A41646A91647AD1748AE1748AE17" }
