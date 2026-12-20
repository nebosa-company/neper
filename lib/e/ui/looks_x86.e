// Round 86, lane x: Windows and Windows Dark completion. datagrid.e calls this file with plain values.

use e.mem
use e.str
use e.gfx.paint
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.widget
use e.ui.wintile
use e.ui.gridlook as gl
use e.ui.winedit

// v3's open in-cell editor of the current row, light 1:1 capture (data_grid_bottom): the spin editor's step buttons one pixel inside the
// cell's left and right edges, the button editor's three-dots button two pixels inside the right edge, the value between them.
error TooLarge

fn one_of(a: *mem.Arena, node: widget.Node) -> []widget.Node {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret zero }
    held[0usize] = node
    ret held[0usize..1usize]
}

// The value centred in the cell (`width` wide, 18 tall), the tiles on top at the capture's pixels.
fn editor(a: *mem.Arena, value: widget.Node, width: f32, tile: widget.Node, tile_x: f32, tile_y: f32, other: widget.Node, other_x: f32, has_other: bool) -> (widget.Node, err) {
    var wide = style.defaults()
    wide.width = style.Length { Px: width - 1.0 }
    wide.height = style.Length { Px: 18.0 }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, parts_error) }
    parts[0usize] = widget.aligned(0u64, .Start, .Center, wide, one_of(a, value))
    parts[1usize] = widget.positioned(0u64, tile_x, tile_y, style.defaults(), one_of(a, tile))
    var n = 2usize
    if has_other {
        parts[2usize] = widget.positioned(0u64, other_x, tile_y, style.defaults(), one_of(a, other))
        n = 3usize
    }
    ret (widget.stack(0u64, style.defaults(), parts[0usize..n]), ok)
}

fn spin(a: *mem.Arena, value: widget.Node, width: f32, pad: f32) -> (widget.Node, err) {
    let (left, left_error) = winedit.cell_spin_half(a, false)
    if left_error != ok { ret (zero, left_error) }
    let (right, right_error) = winedit.cell_spin_half(a, true)
    if right_error != ok { ret (zero, right_error) }
    let (node, node_error) = editor(a, value, width, left, 1.0 - pad, 1.0, right, width - 10.0 - pad, true)
    ret (node, node_error)
}

fn dots(a: *mem.Arena, value: widget.Node, width: f32, pad: f32) -> (widget.Node, err) {
    let (button, button_error) = winedit.cell_dots(a)
    if button_error != ok { ret (zero, button_error) }
    let (node, node_error) = editor(a, value, width, button, width - 18.0 - pad, 2.0, button, 0.0, false)
    ret (node, node_error)
}

// The hot Favorite header of the 1:1 capture (data_grid_hover3): the application's star and, 10 px to its right, the filter button on the hot fill #D9EBF9,
// 23 x 22.
fn fav_hot(a: *mem.Arena, star: []const u32) -> (widget.Node, err) {
    var side = 0usize
    while side * side < star.len { side += 1usize }
    let (star_node, star_error) = wintile.tile_node(a, side, side, star)
    if star_error != ok { ret (zero, star_error) }
    let (button, button_error) = gl.flat_filter_button(a, 10.0, 10.0, style.hex_raw(0xD9EBF9u32), 0.184, style.hex_raw(0xA0A0A0u32), 7.0, 1.0, 1.0)
    if button_error != ok { ret (zero, button_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = widget.positioned(0u64, 0.0 - 1.0, 3.0, style.defaults(), one_of(a, star_node))
    parts[1usize] = widget.positioned(0u64, 10.0, 3.0, style.defaults(), one_of(a, button))
    var size = style.defaults()
    size.width = style.Length { Px: 23.0 }
    size.height = style.Length { Px: 22.0 }
    size.min_width = style.Length { Px: 23.0 }
    size.min_height = style.Length { Px: 22.0 }
    ret (widget.stack(0u64, size, parts[0usize..2usize]), ok)
}

// The marked picture column's header of the 1:1 capture (data_grid_bottom): the colour marker, a one pixel #FFDB90 bar, and the hollow triangle in #A0A0A0 on
// white, `h` high (19, or 21 in the older cut, which sits one pixel lower: `drop`).
fn pic_head(a: *mem.Arena, h: f32, drop: f32) -> (widget.Node, err) {
    let (arrow, arrow_error) = gl.sort_arrow(a, false, style.hex_raw(0xA0A0A0u32))
    if arrow_error != ok { ret (zero, arrow_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = gl.flat_box(a, 19.0, h, style.hex_raw(0xFFFFFFu32))
    parts[1usize] = widget.positioned(0u64, 1.0, 6.0 + drop, style.defaults(), one_of(a, gl.flat_box(a, 1.0, 8.0, style.hex_raw(0xFFDB90u32))))
    parts[2usize] = widget.positioned(0u64, 6.0, 5.0 + drop, style.defaults(), one_of(a, arrow))
    var size = style.defaults()
    size.width = style.Length { Px: 19.0 }
    size.height = style.Length { Px: h }
    size.min_width = style.Length { Px: 19.0 }
    size.min_height = style.Length { Px: h }
    ret (widget.stack(0u64, size, parts[0usize..3usize]), ok)
}

// The row indicator's header glyph of the 1:1 capture (7 x 9): three bars with a dot before the first, third and fifth line (rows 0, 4, 8: dot
// and bar; rows 2, 6: bar), clear elsewhere.
fn list_glyph(a: *mem.Arena) -> (widget.Node, err) {
    var g: [63]u32 = zero
    var row = 0usize
    while row < 9usize {
        if row % 2usize == 0usize {
            var c = 3usize
            while c < 7usize {
                g[row * 7usize + c] = 0xFF000000u32
                c += 1usize
            }
            if row % 4usize == 0usize { g[row * 7usize + 1usize] = 0xFF000000u32 }
        }
        row += 1usize
    }
    let (tile, tile_error) = wintile.tile_node(a, 7usize, 9usize, g[0usize..63usize])
    ret (tile, tile_error)
}

// A 1 x 1 pixel of `color` at (x, y) in its parent stack.
fn one_px(a: *mem.Arena, x: f32, y: f32, color: paint.Color) -> widget.Node { ret one_box(a, x, y, 1.0, 1.0, color) }

// A `w` x `h` box of `color` at (x, y) in its parent stack.
fn one_box(a: *mem.Arena, x: f32, y: f32, w: f32, h: f32, color: paint.Color) -> widget.Node {
    var s = style.defaults()
    s.width = style.Length { Px: w }
    s.height = style.Length { Px: h }
    s.background = paint.Brush { Solid: color }
    var none: []const widget.Node = zero
    ret widget.positioned(0u64, x, y, style.defaults(), one_of(a, widget.box(0u64, s, none)))
}

// A pixel string (RRGGBB a pixel, `w` pixels a row) one row lower: the bar's #F0F0F0 on top, the last row dropped.
fn down_one(a: *mem.Arena, pix: str, w: usize) -> (str, err) {
    let (b, b_error) = str.builder(a, pix.len + 6usize * w)
    if b_error != ok { ret ("", b_error) }
    var sb = b
    var k = 0usize
    while k < w {
        if str.push(&sb, "F0F0F0") != ok { ret ("", TooLarge) }
        k += 1usize
    }
    if str.push(&sb, pix[0usize..pix.len - 6usize * w]) != ok { ret ("", TooLarge) }
    ret (str.done(&sb), ok)
}
