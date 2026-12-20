// Round 87, lane x: Windows and Windows Dark completion. datagrid.e and collection.e call this file with plain values.

use e.mem
use e.gfx.paint
use e.ui.style
use e.ui.widget

error TooLarge

// The group box chip, hot or pressed, of the 1:1 capture (data_grid_group2, the pressed first-column chip, #BCDCF4): a flat 66 x 19 box without
// the ring; the sort triangle (8 x 8) and the filter button (10 x 10) are cut from it. The hot pair (7 x 8 and 10 x 10, on #D9EBF9) is cut from the hot
// first-column header of data_grid_group; the hot chip uses it too (the 1:1 set has no hot chip).
fn chip_tri_pressed() -> str { ret "BCDCF4BCDCF4BCDCF4A0A0A0BCDCF4BCDCF4BCDCF4BCDCF4BCDCF4BCDCF4BCDCF4A0A0A0BCDCF4BCDCF4BCDCF4BCDCF4BCDCF4BCDCF4A0A0A0BCDCF4A0A0A0BCDCF4BCDCF4BCDCF4BCDCF4BCDCF4A0A0A0BCDCF4A0A0A0BCDCF4BCDCF4BCDCF4BCDCF4A0A0A0BCDCF4BCDCF4BCDCF4A0A0A0BCDCF4BCDCF4BCDCF4A0A0A0BCDCF4BCDCF4BCDCF4A0A0A0BCDCF4BCDCF4A0A0A0BCDCF4BCDCF4BCDCF4BCDCF4BCDCF4A0A0A0BCDCF4A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0BCDCF4" }
fn chip_filter_pressed() -> str { ret "98ACBA91A1AE91A1AE91A1AE91A1AE91A1AE91A1AE91A1AE91A1AE99ADBC91A1AEBCDCF4BCDCF4BCDCF4BCDCF4BCDCF4BCDCF4BCDCF4BCDCF491A1AE91A1AEB6D4EB777F8591A1AE91A1AE91A1AE91A1AE798288BCDCF491A1AE91A1AEBCDCF4A0B6C697A9B8BCDCF4BADAF18E9EAAAAC4D7BCDCF491A1AE91A1AEBCDCF4BCDCF4AAC3D692A3B08B99A4B2CEE3BCDCF4BCDCF491A1AE91A1AEBCDCF4BCDCF4BCDCF490A1AD91A2AFBCDCF4BCDCF4BCDCF491A1AE91A1AEBCDCF4BCDCF4BCDCF48D9CA895A8B6BCDCF4BCDCF4BCDCF491A1AE91A1AEBCDCF4BCDCF4BCDCF48A98A39AAFBEBCDCF4BCDCF4BCDCF491A1AE91A1AEBCDCF4BCDCF4BCDCF4BCDCF4BCDCF4BCDCF4BCDCF4BCDCF491A1AE98ACBA91A1AE91A1AE91A1AE91A1AE91A1AE91A1AE91A1AE91A1AE99ADBC" }
fn chip_tri_hot() -> str { ret "D9EBF9D9EBF9D9EBF9A0A0A0D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9A0A0A0D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9A0A0A0D9EBF9A0A0A0D9EBF9D9EBF9D9EBF9D9EBF9A0A0A0D9EBF9A0A0A0D9EBF9D9EBF9D9EBF9A0A0A0D9EBF9D9EBF9D9EBF9A0A0A0D9EBF9D9EBF9A0A0A0D9EBF9D9EBF9D9EBF9A0A0A0D9EBF9A0A0A0D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0" }
fn chip_filter_hot() -> str { ret "AAB5BDA0A9B1A0A9B1A0A9B1A0A9B1A0A9B1A0A9B1A0A9B1A0A9B1ABB7BFA0A9B1D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9A0A9B1A0A9B1D2E2EF7F8387A0A9B1A0A9B1A0A9B1A0A9B1818689D9EBF9A0A9B1A0A9B1D9EBF9B4C0CAA8B2BAD9EBF9D7E8F69CA5ACC1D0DBD9EBF9A0A9B1A0A9B1D9EBF9D9EBF9C1CFDAA2ABB398A0A6CBDBE8D9EBF9D9EBF9A0A9B1A0A9B1D9EBF9D9EBF9D9EBF99FA9B0A1AAB2D9EBF9D9EBF9D9EBF9A0A9B1A0A9B1D9EBF9D9EBF9D9EBF99BA3AAA6B0B9D9EBF9D9EBF9D9EBF9A0A9B1A0A9B1D9EBF9D9EBF9D9EBF9979FA5ADB8C1D9EBF9D9EBF9D9EBF9A0A9B1A0A9B1D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9D9EBF9A0A9B1AAB5BDA0A9B1A0A9B1A0A9B1A0A9B1A0A9B1A0A9B1A0A9B1A0A9B1ABB7BF" }

// The current row's arrow of the 1:1 capture (data_grid_group, 10 x 10 on white; the same pixels in every crisp grid)

fn one_of(a: *mem.Arena, node: widget.Node) -> []widget.Node {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret zero }
    held[0usize] = node
    ret held[0usize..1usize]
}

fn px(a: *mem.Arena, x: f32, y: f32, w: f32, h: f32, color: u32) -> widget.Node {
    var s = style.defaults()
    s.width = style.Length { Px: w }
    s.height = style.Length { Px: h }
    s.background = paint.Brush { Solid: style.hex_raw(color) }
    var none: []const widget.Node = zero
    ret widget.positioned(0u64, x, y, style.defaults(), one_of(a, widget.box(0u64, s, none)))
}

// The pressed or hot vertical thumb of the 1:1 capture (data_grid_top4): a pill 6 wide on whole pixels, `h` rows: the end rows 4 wide (#BABABA,
// #8C8C8C, #8C8C8C, #B4B4B4), the next rows #B3B3B3 and #BABABA at the edges, the third and the third from last #8C8C8C at the edges, #858585 between.
fn pill(a: *mem.Arena, h: f32) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 16usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = px(a, 1.0, 0.0, 1.0, 1.0, 0xBABABAu32)
    parts[1usize] = px(a, 2.0, 0.0, 2.0, 1.0, 0x8C8C8Cu32)
    parts[2usize] = px(a, 4.0, 0.0, 1.0, 1.0, 0xB4B4B4u32)
    parts[3usize] = px(a, 0.0, 1.0, 1.0, 1.0, 0xB3B3B3u32)
    parts[4usize] = px(a, 5.0, 1.0, 1.0, 1.0, 0xBABABAu32)
    parts[5usize] = px(a, 0.0, 2.0, 1.0, 1.0, 0x8C8C8Cu32)
    parts[6usize] = px(a, 5.0, 2.0, 1.0, 1.0, 0x8C8C8Cu32)
    parts[7usize] = px(a, 0.0, h - 3.0, 1.0, 1.0, 0x8C8C8Cu32)
    parts[8usize] = px(a, 5.0, h - 3.0, 1.0, 1.0, 0x8C8C8Cu32)
    parts[9usize] = px(a, 0.0, h - 2.0, 1.0, 1.0, 0xBABABAu32)
    parts[10usize] = px(a, 5.0, h - 2.0, 1.0, 1.0, 0xB4B4B4u32)
    parts[11usize] = px(a, 1.0, h - 1.0, 1.0, 1.0, 0xB3B3B3u32)
    parts[12usize] = px(a, 2.0, h - 1.0, 2.0, 1.0, 0x8C8C8Cu32)
    parts[13usize] = px(a, 4.0, h - 1.0, 1.0, 1.0, 0xBBBBBBu32)
    parts[14usize] = px(a, 1.0, 1.0, 4.0, h - 2.0, 0x858585u32)
    parts[15usize] = px(a, 0.0, 3.0, 6.0, h - 6.0, 0x858585u32)
    ret (widget.stack(0u64, style.defaults(), parts[0usize..16usize]), ok)
}

// The favourite star for the Windows Dark grid header, 16 x 17: the light star's coverage (white to #CCCCCC) from #2B2B2B to #EAEAEA (x2.6), and every pixel of coverage 16 percent or more floored at #7C7C7C: at 3 : 1 or better on the #2B2B2B face over the whole glyph, only the faint edge fringe below
