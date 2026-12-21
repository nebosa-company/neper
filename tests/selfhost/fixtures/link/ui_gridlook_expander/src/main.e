// The grid's expander box is drawn by the library from its border, corner, gradient and ink (gridlook.expander_box), and the box is pixel for
// pixel the 9 x 9 tile the 1:1 capture gave (the captured closed and open boxes). The sort arrow is DevExpress's DrawSortingArrow, its vertex
// list drawn with GDI's line rule (gridlook.sort_arrow), and it is pixel for pixel the capture's 7 x 8 triangle (the captured triangle).
use e.fs
use e.gfx.scene
use e.gfx.paint
use e.gpu
use e.mem
use e.os
use e.text.shape
use e.time
use e.ui.control
use e.ui.gridlook as gl
use e.ui.linux_card
use e.ui.style
use e.ui.testing
use e.ui.widget
use e.ui.winbutton
use e.ui.winchrome
use e.ui.winedit

fn one(a: *mem.Arena, node: widget.Node) -> []widget.Node {
    let (nodes, nodes_error) = mem.alloc[widget.Node](a, 1usize)
    if nodes_error != ok { ret zero }
    nodes[0usize] = node
    ret nodes[0usize..1usize]
}

fn captured_triangle() -> str { ret "FFFFFFFFFFFFFFFFFFA0A0A0FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFA0A0A0FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFA0A0A0FFFFFFA0A0A0FFFFFFFFFFFFFFFFFFFFFFFFA0A0A0FFFFFFA0A0A0FFFFFFFFFFFFFFFFFFA0A0A0FFFFFFFFFFFFFFFFFFA0A0A0FFFFFFFFFFFFA0A0A0FFFFFFFFFFFFFFFFFFA0A0A0FFFFFFA0A0A0FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFA0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0A0" }

fn captured_expander_closed() -> str { ret "BABBBC919191919191919191919191919191919191919191BABBBC919191FCFCFCFCFCFCFCFCFCFCFCFCFCFCFCFCFCFCFCFCFC919191919191FCFCFCFCFCFCFCFCFC294272FCFCFCFCFCFCFCFCFC919191919191FAFBFBFAFBFBFAFBFB294272FAFBFBFAFBFBFAFBFB919191919191FAFBFB4B63A74B63A74B63A74B63A74B63A7FAFBFB919191919191EDEDECEDEDECEDEDEC294272EDEDECEDEDECEDEDEC919191919191E3E3E3E3E3E3E3E3E3294272E3E3E3E3E3E3E3E3E3919191919191E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3919191BABBBC919191919191919191919191919191919191919191BABBBC" }
fn captured_expander_open() -> str { ret "BABBBC919191919191919191919191919191919191919191BABBBC919191FAFBFBFAFBFBFAFBFBFAFBFBFAFBFBFAFBFBFAFBFB919191919191FAFBFBFAFBFBFAFBFBFAFBFBFAFBFBFAFBFBFAFBFB919191919191FAFBFBFAFBFBFAFBFBFAFBFBFAFBFBFAFBFBFAFBFB919191919191EDEDEC4B63A74B63A74B63A74B63A74B63A7EDEDEC919191919191EDEDECEDEDECEDEDECEDEDECEDEDECEDEDECEDEDEC919191919191E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3919191919191E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3E3919191BABBBC919191919191919191919191919191919191919191BABBBC" }

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 1)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 2)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 4u32)
    check(renderer_error == ok, 3)
    var renderer = made_renderer
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 64usize, max_states: 16usize, state_bytes: 256usize, state_classes: 4u16, max_depth: 8u16, max_commands: 32768usize })
    check(runtime_error == ok, 4)
    var runtime = made_runtime
    let (made_harness, harness_error) = testing.harness(a, &runtime, 16u32, 16u32, 1.0)
    check(harness_error == ok, 5)
    var harness = made_harness
    var side = 0usize
    while side < 2usize {
        var from: [81]u32 = zero
        var which = 0usize
        while which < 2usize {
            let open = side == 1usize
            var root: widget.Node = zero
            if which == 0usize {
                var tile = captured_expander_closed()
                if open { tile = captured_expander_open() }
                let (node, node_error) = gl.pixels(a, tile, 9.0, 9.0)
                check(node_error == ok, 6)
                root = node
            } else {
                let (node, node_error) = gl.expander_box(a, open)
                check(node_error == ok, 7)
                root = node
            }
            let at = time.Instant { nanos: 1000000000i64 + i64(side * 2usize + which) * 1000000000i64 }
            check(testing.begin(&harness, at) == ok, 8)
            check(testing.pump(&harness, root, at) == ok, 9)
            let (shot, shot_error) = testing.snapshot(&harness, a)
            check(shot_error == ok, 10)
            var y = 0usize
            while y < 9usize {
                var x = 0usize
                while x < 9usize {
                    let p = (y * usize(shot.width) + x) * 4usize
                    let v = u32(shot.pixels[p]) * 65536u32 + u32(shot.pixels[p + 1usize]) * 256u32 + u32(shot.pixels[p + 2usize])
                    if which == 0usize { from[y * 9usize + x] = v } else { check(from[y * 9usize + x] == v, 20 + i32(side)) }
                    x += 1usize
                }
                y += 1usize
            }
            which += 1usize
        }
        side += 1usize
    }
    // the sort arrow over a white backdrop, as the tile (which paints its own white) sits on one in the grid's chips
    var from_tile: [16 * 16]u32 = zero
    var variant = 0usize
    while variant < 2usize {
        var back = control.sized_style(16.0, 16.0)
        back.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
        let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
        check(parts_error == ok, 30)
        parts[0usize] = widget.box(0u64, back, zero)
        if variant == 0usize {
            let (node, node_error) = gl.pixels(a, captured_triangle(), 7.0, 8.0)
            check(node_error == ok, 31)
            parts[1usize] = widget.positioned(0u64, 2.0, 3.0, style.defaults(), one(a, node))
        } else {
            let (node, node_error) = gl.sort_arrow(a, true, gl.rgb(0xA0A0A0u32))
            check(node_error == ok, 32)
            parts[1usize] = widget.positioned(0u64, 2.0, 3.0, style.defaults(), one(a, node))
        }
        let root = widget.stack(0u64, control.sized_style(16.0, 16.0), parts[0usize..2usize])
        let at = time.Instant { nanos: 20000000000i64 + i64(variant) * 1000000000i64 }
        check(testing.begin(&harness, at) == ok, 33)
        check(testing.pump(&harness, root, at) == ok, 34)
        let (shot, shot_error) = testing.snapshot(&harness, a)
        check(shot_error == ok, 35)
        var y = 0usize
        while y < 16usize {
            var x = 0usize
            while x < 16usize {
                let p = (y * usize(shot.width) + x) * 4usize
                let v = u32(shot.pixels[p]) * 65536u32 + u32(shot.pixels[p + 1usize]) * 256u32 + u32(shot.pixels[p + 2usize])
                if variant == 0usize { from_tile[y * 16usize + x] = v } else { check(from_tile[y * 16usize + x] == v, 40) }
                x += 1usize
            }
            y += 1usize
        }
        variant += 1usize
    }
    // the filter row's equals sign: two dark bars on rows 0 and 2, columns 0 to 8, clear between and beside
    var back_eq = control.sized_style(16.0, 16.0)
    back_eq.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    let (eq_parts, eq_parts_error) = mem.alloc[widget.Node](a, 2usize)
    check(eq_parts_error == ok, 50)
    eq_parts[0usize] = widget.box(0u64, back_eq, zero)
    let (eq_node, eq_error) = gl.equals(a, gl.rgb(0x6B6B6Bu32))
    check(eq_error == ok, 51)
    eq_parts[1usize] = widget.positioned(0u64, 2.0, 3.0, style.defaults(), one(a, eq_node))
    let eq_root = widget.stack(0u64, control.sized_style(16.0, 16.0), eq_parts[0usize..2usize])
    let eq_at = time.Instant { nanos: 30000000000i64 }
    check(testing.begin(&harness, eq_at) == ok, 52)
    check(testing.pump(&harness, eq_root, eq_at) == ok, 53)
    let (eq_shot, eq_shot_error) = testing.snapshot(&harness, a)
    check(eq_shot_error == ok, 54)
    var ey = 0usize
    while ey < 4usize {
        var ex = 0usize
        while ex < 10usize {
            let p = ((3usize + ey) * usize(eq_shot.width) + 2usize + ex) * 4usize
            let dark = eq_shot.pixels[p] == 0x6Bu8
            let want = (ey == 0usize || ey == 2usize) && ex < 9usize
            check(dark == want, 55)
            ex += 1usize
        }
        ey += 1usize
    }
    // the row indicator's arrow: DevExpress's CX_ARROWBITMAP triangle (2,0) (2,9) (7,5) in 8 x 9, black, area coverage at the tip
    var back_ra = control.sized_style(16.0, 16.0)
    back_ra.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    let (ra_parts, ra_parts_error) = mem.alloc[widget.Node](a, 2usize)
    check(ra_parts_error == ok, 60)
    ra_parts[0usize] = widget.box(0u64, back_ra, zero)
    let (ra_node, ra_error) = gl.row_arrow(a, gl.rgb(0x000000u32))
    check(ra_error == ok, 61)
    ra_parts[1usize] = widget.positioned(0u64, 2.0, 3.0, style.defaults(), one(a, ra_node))
    let ra_root = widget.stack(0u64, control.sized_style(16.0, 16.0), ra_parts[0usize..2usize])
    let ra_at = time.Instant { nanos: 31000000000i64 }
    check(testing.begin(&harness, ra_at) == ok, 62)
    check(testing.pump(&harness, ra_root, ra_at) == ok, 63)
    let (ra_shot, ra_shot_error) = testing.snapshot(&harness, a)
    check(ra_shot_error == ok, 64)
    let ra_w = usize(ra_shot.width)
    check(ra_shot.pixels[((3usize + 4usize) * ra_w + 2usize + 2usize) * 4usize] < 30u8, 65)
    check(ra_shot.pixels[((3usize + 4usize) * ra_w + 2usize + 0usize) * 4usize] > 240u8, 66)
    check(ra_shot.pixels[((3usize + 0usize) * ra_w + 2usize + 7usize) * 4usize] > 240u8, 67)
    let tip = ra_shot.pixels[((3usize + 5usize) * ra_w + 2usize + 6usize) * 4usize]
    check(tip > 100u8 && tip < 220u8, 68)
    // the filter funnel: DevExpress's CX_FILTERBITMAP polygon, black; the bar on row 1, the stem at columns 3 and 4 on row 7, clear beside the stem
    var back_fn = control.sized_style(16.0, 16.0)
    back_fn.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    let (fn_parts, fn_parts_error) = mem.alloc[widget.Node](a, 2usize)
    check(fn_parts_error == ok, 70)
    fn_parts[0usize] = widget.box(0u64, back_fn, zero)
    let (fn_node, fn_error) = gl.funnel(a, 9.0, gl.rgb(0x000000u32))
    check(fn_error == ok, 71)
    fn_parts[1usize] = widget.positioned(0u64, 2.0, 3.0, style.defaults(), one(a, fn_node))
    let fn_root = widget.stack(0u64, control.sized_style(16.0, 16.0), fn_parts[0usize..2usize])
    let fn_at = time.Instant { nanos: 32000000000i64 }
    check(testing.begin(&harness, fn_at) == ok, 72)
    check(testing.pump(&harness, fn_root, fn_at) == ok, 73)
    let (fn_shot, fn_shot_error) = testing.snapshot(&harness, a)
    check(fn_shot_error == ok, 74)
    let fn_w = usize(fn_shot.width)
    check(fn_shot.pixels[((3usize + 1usize) * fn_w + 2usize + 3usize) * 4usize] < 60u8, 75)
    check(fn_shot.pixels[((3usize + 7usize) * fn_w + 2usize + 3usize) * 4usize] < 200u8, 76)
    check(fn_shot.pixels[((3usize + 7usize) * fn_w + 2usize + 1usize) * 4usize] > 240u8, 77)
    check(fn_shot.pixels[((3usize + 8usize) * fn_w + 2usize + 7usize) * 4usize] > 240u8, 78)
    // the arrow with a tail: DevExpress's CX_MULTIARROWBITMAP in 10 x 10; body dark on row 5, clear above and below it, head tip at column 9
    var back_at = control.sized_style(16.0, 16.0)
    back_at.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    let (at_parts, at_parts_error) = mem.alloc[widget.Node](a, 2usize)
    check(at_parts_error == ok, 80)
    at_parts[0usize] = widget.box(0u64, back_at, zero)
    let (at_node, at_error) = gl.arrow_tail(a, gl.rgb(0x000000u32))
    check(at_error == ok, 81)
    at_parts[1usize] = widget.positioned(0u64, 2.0, 3.0, style.defaults(), one(a, at_node))
    let at_root = widget.stack(0u64, control.sized_style(16.0, 16.0), at_parts[0usize..2usize])
    let at_at = time.Instant { nanos: 33000000000i64 }
    check(testing.begin(&harness, at_at) == ok, 82)
    check(testing.pump(&harness, at_root, at_at) == ok, 83)
    let (at_shot, at_shot_error) = testing.snapshot(&harness, a)
    check(at_shot_error == ok, 84)
    let at_w = usize(at_shot.width)
    check(at_shot.pixels[((3usize + 5usize) * at_w + 2usize + 3usize) * 4usize] < 40u8, 85)
    check(at_shot.pixels[((3usize + 3usize) * at_w + 2usize + 3usize) * 4usize] > 240u8, 86)
    check(at_shot.pixels[((3usize + 8usize) * at_w + 2usize + 3usize) * 4usize] > 240u8, 87)
    check(at_shot.pixels[((3usize + 5usize) * at_w + 2usize + 0usize) * 4usize] > 240u8, 88)
    // the scroll bar's arrow as DevExpress computes it: a 9 x 5 triangle, rows of 1, 3, 5, 7 and 9 pixels; down is the same flipped
    var up_ok = true
    var sa_dir = 0usize
    while sa_dir < 2usize {
        var back_sa = control.sized_style(16.0, 16.0)
        back_sa.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
        let (sa_parts, sa_parts_error) = mem.alloc[widget.Node](a, 2usize)
        check(sa_parts_error == ok, 90)
        sa_parts[0usize] = widget.box(0u64, back_sa, zero)
        let (sa_node, sa_error) = gl.scroll_arrow(a, sa_dir == 1usize, gl.rgb(0x000000u32))
        check(sa_error == ok, 91)
        sa_parts[1usize] = widget.positioned(0u64, 2.0, 3.0, style.defaults(), one(a, sa_node))
        let sa_root = widget.stack(0u64, control.sized_style(16.0, 16.0), sa_parts[0usize..2usize])
        let sa_at = time.Instant { nanos: 34000000000i64 + i64(sa_dir) * 1000000000i64 }
        check(testing.begin(&harness, sa_at) == ok, 92)
        check(testing.pump(&harness, sa_root, sa_at) == ok, 93)
        let (sa_shot, sa_shot_error) = testing.snapshot(&harness, a)
        check(sa_shot_error == ok, 94)
        let sa_w = usize(sa_shot.width)
        var row = 0usize
        while row < 5usize {
            var drawn = row
            if sa_dir == 1usize { drawn = 4usize - row }
            var count = 0usize
            var col = 0usize
            while col < 9usize {
                if sa_shot.pixels[((3usize + row) * sa_w + 2usize + col) * 4usize] < 40u8 { count += 1usize }
                col += 1usize
            }
            if count != 2usize * drawn + 1usize { up_ok = false }
            row += 1usize
        }
        sa_dir += 1usize
    }
    check(up_ok, 95)
    // the pencil of a row being edited: DevExpress's CX_EDITBITMAP, dark along its diagonal from the top right, clear at the other two corners
    var back_pn = control.sized_style(16.0, 16.0)
    back_pn.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    let (pn_parts, pn_parts_error) = mem.alloc[widget.Node](a, 2usize)
    check(pn_parts_error == ok, 96)
    pn_parts[0usize] = widget.box(0u64, back_pn, zero)
    let (pn_node, pn_error) = gl.pencil(a, gl.rgb(0x000000u32))
    check(pn_error == ok, 97)
    pn_parts[1usize] = widget.positioned(0u64, 2.0, 3.0, style.defaults(), one(a, pn_node))
    let pn_root = widget.stack(0u64, control.sized_style(16.0, 16.0), pn_parts[0usize..2usize])
    let pn_at = time.Instant { nanos: 40000000000i64 }
    check(testing.begin(&harness, pn_at) == ok, 98)
    check(testing.pump(&harness, pn_root, pn_at) == ok, 99)
    let (pn_shot, pn_shot_error) = testing.snapshot(&harness, a)
    check(pn_shot_error == ok, 100)
    let pn_w = usize(pn_shot.width)
    check(pn_shot.pixels[((3usize + 2usize) * pn_w + 2usize + 7usize) * 4usize] < 40u8, 101)
    check(pn_shot.pixels[((3usize + 0usize) * pn_w + 2usize + 0usize) * 4usize] > 240u8, 102)
    check(pn_shot.pixels[((3usize + 9usize) * pn_w + 2usize + 8usize) * 4usize] > 240u8, 103)
    // the Windows light button ring's corners: the outer pixel clear, a radius 4 curve (the top row's third pixel mostly covered, the first
    // barely), the ring line on the straight run and the face inside
    let ring = winbutton.crisp_tile(winbutton.crisp_line(0u32), winbutton.crisp_bottom(0u32), 0xFDFDFDu32, 4.0, 3.0)
    check((ring[0usize] >> 24u32) == 0u32, 113)
    check((ring[1usize] >> 24u32) < 0x60u32, 114)
    check((ring[3usize] >> 24u32) > 0xE0u32, 115)
    check(ring[4usize] == 0xFFD0D0D0u32, 116)
    check(ring[35usize] == 0xFFFDFDFDu32, 117)
    // the dialogs' resampled ring: the crisp ring a third of a pixel lower, so the top rail covers 2/3 of its first row and the bottom rail 1/3 of the row below
    check(winbutton.ring_edge(0u32, 0usize) == 0xAAD0D0D0u32, 118)
    check(winbutton.ring_edge(0u32, 1usize) == 0xFFEEEEEEu32, 119)
    check(winbutton.ring_edge(0u32, 2usize) == 0xFFD0D0D0u32, 120)
    check(winbutton.ring_edge(0u32, 3usize) == 0x55BABABAu32, 121)
    check(winbutton.ring_cell(0u32, 0usize) == 0u32, 122)
    check((winbutton.ring_cell(0u32, 2usize) >> 24u32) > 0x40u32 && (winbutton.ring_cell(0u32, 2usize) >> 24u32) < 0xA0u32, 123)
    // the Windows light radio mark: off is a dark ring round a light face, on a blue disc with a white dot, clear in the corners
    var rd_kind = 0usize
    while rd_kind < 2usize {
        var back_rd = control.sized_style(16.0, 16.0)
        back_rd.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
        let (rd_parts, rd_parts_error) = mem.alloc[widget.Node](a, 2usize)
        check(rd_parts_error == ok, 104)
        rd_parts[0usize] = widget.box(0u64, back_rd, zero)
        var rd_node: widget.Node = zero
        var rd_error: err = ok
        if rd_kind == 0usize {
            let (off_node, off_error) = gl.radio(a, gl.rgb(0x626262u32), gl.rgb(0xF3F3F3u32), 0usize)
            rd_node = off_node
            rd_error = off_error
        } else {
            let (on_node, on_error) = gl.radio(a, gl.rgb(0x005FB8u32), gl.rgb(0xFFFFFFu32), 1usize)
            rd_node = on_node
            rd_error = on_error
        }
        check(rd_error == ok, 105)
        rd_parts[1usize] = widget.positioned(0u64, 1.0, 1.0, style.defaults(), one(a, rd_node))
        let rd_root = widget.stack(0u64, control.sized_style(16.0, 16.0), rd_parts[0usize..2usize])
        let rd_at = time.Instant { nanos: 41000000000i64 + i64(rd_kind) * 1000000000i64 }
        check(testing.begin(&harness, rd_at) == ok, 106)
        check(testing.pump(&harness, rd_root, rd_at) == ok, 107)
        let (rd_shot, rd_shot_error) = testing.snapshot(&harness, a)
        check(rd_shot_error == ok, 108)
        let rd_w = usize(rd_shot.width)
        // the left edge of the ring, the centre, and a corner of the box
        let edge = rd_shot.pixels[((1usize + 6usize) * rd_w + 1usize + 0usize) * 4usize]
        let centre = rd_shot.pixels[((1usize + 6usize) * rd_w + 1usize + 6usize) * 4usize]
        let corner = rd_shot.pixels[((1usize + 0usize) * rd_w + 1usize + 0usize) * 4usize]
        check(corner > 250u8, 109)
        if rd_kind == 0usize {
            check(edge < 120u8 && centre > 235u8 && centre < 250u8, 110)
        } else {
            check(edge < 10u8 && centre > 250u8, 111)
            check(rd_shot.pixels[((1usize + 6usize) * rd_w + 1usize + 2usize) * 4usize] < 10u8, 112)
        }
        rd_kind += 1usize
    }
    // the Windows light check box: off is a dark border round a light face, on the accent box with a half transparent white check, clear in the corners
    var cb_kind = 0usize
    while cb_kind < 2usize {
        var back_cb = control.sized_style(16.0, 17.0)
        back_cb.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
        let (cb_parts, cb_parts_error) = mem.alloc[widget.Node](a, 2usize)
        check(cb_parts_error == ok, 140)
        cb_parts[0usize] = widget.box(0u64, back_cb, zero)
        var cb_node: widget.Node = zero
        var cb_error: err = ok
        if cb_kind == 0usize {
            let (off_cb, off_cb_error) = gl.check_box(a, gl.rgb(0x777777u32), gl.rgb(0xF3F3F3u32), 0usize)
            cb_node = off_cb
            cb_error = off_cb_error
        } else {
            let (on_cb, on_cb_error) = gl.check_box(a, gl.rgb(0x005FB8u32), gl.rgb(0x005FB8u32), 1usize)
            cb_node = on_cb
            cb_error = on_cb_error
        }
        check(cb_error == ok, 141)
        cb_parts[1usize] = widget.positioned(0u64, 1.0, 1.0, style.defaults(), one(a, cb_node))
        let cb_root = widget.stack(0u64, control.sized_style(16.0, 17.0), cb_parts[0usize..2usize])
        let cb_at = time.Instant { nanos: 43000000000i64 + i64(cb_kind) * 1000000000i64 }
        check(testing.begin(&harness, cb_at) == ok, 142)
        check(testing.pump(&harness, cb_root, cb_at) == ok, 143)
        let (cb_shot, cb_shot_error) = testing.snapshot(&harness, a)
        check(cb_shot_error == ok, 144)
        let cb_w = usize(cb_shot.width)
        // the left edge, the centre and the top left corner of the box, a pixel off the check, and one on it
        let cb_edge = cb_shot.pixels[((1usize + 7usize) * cb_w + 1usize + 0usize) * 4usize]
        let cb_centre = cb_shot.pixels[((1usize + 3usize) * cb_w + 1usize + 8usize) * 4usize]
        let cb_corner = cb_shot.pixels[((1usize + 0usize) * cb_w + 1usize + 0usize) * 4usize]
        let cb_check = cb_shot.pixels[((1usize + 8usize) * cb_w + 1usize + 4usize) * 4usize]
        check(cb_corner > 250u8, 145)
        if cb_kind == 0usize {
            check(cb_edge < 150u8 && cb_edge > 100u8 && cb_centre > 235u8 && cb_centre < 250u8, 146)
            check(cb_check > 235u8, 147)
        } else {
            check(cb_edge < 10u8 && cb_centre < 10u8, 148)
            check(cb_check > 40u8 && cb_check < 200u8, 149)
        }
        cb_kind += 1usize
    }
    // the native Windows 11 marks (theme * 15 + id * 3 + state): the dark check's ink and accent fill, the light mixed disabled box's dash, the dark radio's dot
    // inside its accent ring, and the light pressed off radio's dot on its grey face. Each is the red channel at one pixel of the 13 x 13 mark.
    let nm_slots = [4]u32{ 15u32 + 3u32, 2u32 * 3u32 + 2u32, 15u32 + 4u32 * 3u32, 3u32 * 3u32 + 1u32 }
    let nm_probe_x = [8]usize{ 8usize, 5usize, 6usize, 0usize, 6usize, 1usize, 6usize, 2usize }
    let nm_probe_y = [8]usize{ 3usize, 8usize, 6usize, 6usize, 6usize, 6usize, 6usize, 6usize }
    let nm_low = [8]u8{ 88u8, 0u8, 232u8, 189u8, 0u8, 88u8, 252u8, 220u8 }
    let nm_high = [8]u8{ 104u8, 60u8, 248u8, 201u8, 10u8, 104u8, 255u8, 232u8 }
    var nm_case = 0usize
    while nm_case < 4usize {
        var back_nm = control.sized_style(15.0, 15.0)
        back_nm.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
        let (nm_parts, nm_parts_error) = mem.alloc[widget.Node](a, 2usize)
        check(nm_parts_error == ok, 150)
        nm_parts[0usize] = widget.box(0u64, back_nm, zero)
        let (nm_node, nm_error) = gl.native_mark(a, nm_slots[nm_case])
        check(nm_error == ok, 151)
        nm_parts[1usize] = widget.positioned(0u64, 1.0, 1.0, style.defaults(), one(a, nm_node))
        let nm_root = widget.stack(0u64, control.sized_style(15.0, 15.0), nm_parts[0usize..2usize])
        let nm_at = time.Instant { nanos: 44000000000i64 + i64(nm_case) * 1000000000i64 }
        check(testing.begin(&harness, nm_at) == ok, 152)
        check(testing.pump(&harness, nm_root, nm_at) == ok, 153)
        let (nm_shot, nm_shot_error) = testing.snapshot(&harness, a)
        check(nm_shot_error == ok, 154)
        let nm_w = usize(nm_shot.width)
        check(nm_shot.pixels[((1usize + 0usize) * nm_w + 1usize + 0usize) * 4usize] > 250u8, 155)
        var nm_probe = 0usize
        while nm_probe < 2usize {
            let nm_i = nm_case * 2usize + nm_probe
            let nm_value = nm_shot.pixels[((1usize + nm_probe_y[nm_i]) * nm_w + 1usize + nm_probe_x[nm_i]) * 4usize]
            check(nm_value >= nm_low[nm_i] && nm_value <= nm_high[nm_i], 156 + i32(nm_i))
            nm_probe += 1usize
        }
        nm_case += 1usize
    }
    // the native dark button ring, 108 x 30 on white: the grey rail on the top row and at the left, the shadow row at the bottom, the face inside, the
    // corner a quarter circle (the outside stays white, the first pixel of the top row is mostly white, the third a grey half way).
    var rg_back = control.sized_style(110.0, 32.0)
    rg_back.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    let (rg_parts, rg_parts_error) = mem.alloc[widget.Node](a, 2usize)
    check(rg_parts_error == ok, 170)
    rg_parts[0usize] = widget.box(0u64, rg_back, zero)
    let (rg_node, rg_error) = winbutton.ring_node(a, 0u32, 0x333333u32, 108.0, 30.0, 0.0, 0.0, 0.0, 0.0, 0u32, true, false)
    check(rg_error == ok, 171)
    rg_parts[1usize] = widget.positioned(0u64, 1.0, 1.0, style.defaults(), one(a, rg_node))
    let rg_root = widget.stack(0u64, control.sized_style(110.0, 32.0), rg_parts[0usize..2usize])
    let (rg_made, rg_made_error) = testing.harness(a, &runtime, 112u32, 34u32, 1.0)
    check(rg_made_error == ok, 177)
    var rg_harness = rg_made
    let rg_at = time.Instant { nanos: 48000000000i64 }
    check(testing.begin(&rg_harness, rg_at) == ok, 172)
    check(testing.pump(&rg_harness, rg_root, rg_at) == ok, 173)
    let (rg_shot, rg_shot_error) = testing.snapshot(&rg_harness, a)
    check(rg_shot_error == ok, 174)
    let rg_w = usize(rg_shot.width)
    let rg_x = [7]usize{ 1usize + 54usize, 1usize + 54usize, 1usize + 54usize, 1usize + 0usize, 1usize + 0usize, 1usize + 2usize, 1usize + 3usize }
    let rg_y = [7]usize{ 1usize + 0usize, 1usize + 29usize, 1usize + 15usize, 1usize + 15usize, 1usize + 0usize, 1usize + 0usize, 1usize + 0usize }
    let rg_low = [7]u8{ 151u8, 135u8, 47u8, 151u8, 250u8, 180u8, 150u8 }
    let rg_high = [7]u8{ 159u8, 143u8, 55u8, 159u8, 255u8, 205u8, 175u8 }
    var rg_i = 0usize
    while rg_i < 7usize {
        let rg_value = rg_shot.pixels[(rg_y[rg_i] * rg_w + rg_x[rg_i]) * 4usize]
        check(rg_value >= rg_low[rg_i] && rg_value <= rg_high[rg_i], 180 + i32(rg_i))
        rg_i += 1usize
    }
    // the native dark list combo's chevron, 10 x 6 at (w - 14, 9) of a 150 x 23 box (the frame paints 151 x 24): its tip and a pixel beside it carry the ink
    // (#C2C2C2 at the tip, the face #333333 a pixel away), and the corner of its box is the face
    let (cv_node, cv_error) = winedit.native_combo(a, 1u32, 0u32, 150.0, 23.0)
    check(cv_error == ok, 190)
    var cv_back = control.sized_style(154.0, 28.0)
    cv_back.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    let (cv_parts, cv_parts_error) = mem.alloc[widget.Node](a, 2usize)
    check(cv_parts_error == ok, 191)
    cv_parts[0usize] = widget.box(0u64, cv_back, zero)
    cv_parts[1usize] = widget.positioned(0u64, 1.0, 1.0, style.defaults(), one(a, cv_node))
    let cv_root = widget.stack(0u64, control.sized_style(154.0, 28.0), cv_parts[0usize..2usize])
    let (cv_made, cv_made_error) = testing.harness(a, &runtime, 154u32, 28u32, 1.0)
    check(cv_made_error == ok, 192)
    var cv_harness = cv_made
    let cv_at = time.Instant { nanos: 49000000000i64 }
    check(testing.begin(&cv_harness, cv_at) == ok, 193)
    check(testing.pump(&cv_harness, cv_root, cv_at) == ok, 194)
    let (cv_shot, cv_shot_error) = testing.snapshot(&cv_harness, a)
    check(cv_shot_error == ok, 195)
    let cv_w = usize(cv_shot.width)
    let cv_tip = cv_shot.pixels[((1usize + 9usize + 4usize) * cv_w + 1usize + 137usize + 4usize) * 4usize]
    let cv_face = cv_shot.pixels[((1usize + 9usize + 4usize) * cv_w + 1usize + 137usize + 1usize) * 4usize]
    check(cv_tip > 160u8 && cv_tip < 190u8, 196)
    check(cv_face > 45u8 && cv_face < 60u8, 197)
    // the native dark spin edit, DFM width 100 and 24 high (it paints 101 x 24): the frame, the well, the two buttons' lines and shadows and their arrows
    // at rest; the pressed upper button's face and arrow; the greyed upper arrow. The buttons start at x 84 (w - 17).
    var sp_case = 0usize
    while sp_case < 3usize {
        var sp_press = 0u32
        var sp_dim = 0u32
        if sp_case == 1usize { sp_press = 1u32 }
        if sp_case == 2usize { sp_dim = 1u32 }
        let (sp_node, sp_error) = winedit.native_chrome(a, 1u32, 0u32, 0u32, sp_press, sp_dim, 100.0, 24.0)
        check(sp_error == ok, 200)
        var sp_back = control.sized_style(104.0, 28.0)
        sp_back.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
        let (sp_parts, sp_parts_error) = mem.alloc[widget.Node](a, 2usize)
        check(sp_parts_error == ok, 201)
        sp_parts[0usize] = widget.box(0u64, sp_back, zero)
        sp_parts[1usize] = widget.positioned(0u64, 1.0, 1.0, style.defaults(), one(a, sp_node))
        let sp_root = widget.stack(0u64, control.sized_style(104.0, 28.0), sp_parts[0usize..2usize])
        let (sp_made, sp_made_error) = testing.harness(a, &runtime, 104u32, 28u32, 1.0)
        check(sp_made_error == ok, 202)
        var sp_harness = sp_made
        let sp_at = time.Instant { nanos: 50000000000i64 + i64(sp_case) * 1000000000i64 }
        check(testing.begin(&sp_harness, sp_at) == ok, 203)
        check(testing.pump(&sp_harness, sp_root, sp_at) == ok, 204)
        let (sp_shot, sp_shot_error) = testing.snapshot(&sp_harness, a)
        check(sp_shot_error == ok, 205)
        let sp_w = usize(sp_shot.width)
        let sp_x = [8]usize{ 1usize + 0usize, 1usize + 100usize, 1usize + 91usize, 1usize + 91usize, 1usize + 91usize, 1usize + 91usize, 1usize + 87usize, 1usize + 91usize }
        let sp_y = [8]usize{ 1usize + 5usize, 1usize + 5usize, 1usize + 2usize, 1usize + 11usize, 1usize + 6usize, 1usize + 21usize, 1usize + 5usize, 1usize + 17usize }
        let sp_low = [8]u8{ 150u8, 174u8, 150u8, 134u8, 250u8, 134u8, 48u8, 250u8 }
        let sp_high = [8]u8{ 160u8, 184u8, 160u8, 144u8, 255u8, 144u8, 54u8, 255u8 }
        var sp_i = 0usize
        while sp_i < 8usize {
            var low = sp_low[sp_i]
            var high = sp_high[sp_i]
            if sp_case == 1usize && sp_i == 0usize {
                low = 250u8
                high = 255u8
            }
            if sp_case == 1usize && sp_i == 3usize {
                low = 150u8
                high = 158u8
            }
            if sp_case == 1usize && sp_i == 6usize {
                low = 94u8
                high = 102u8
            }
            if sp_case == 1usize && sp_i == 4usize {
                low = 220u8
                high = 228u8
            }
            if sp_case == 2usize && sp_i == 4usize {
                low = 120u8
                high = 130u8
            }
            let sp_value = sp_shot.pixels[(sp_y[sp_i] * sp_w + sp_x[sp_i]) * 4usize]
            check(sp_value >= low && sp_value <= high, 210 + i32(sp_case) * 10 + i32(sp_i))
            sp_i += 1usize
        }
        sp_case += 1usize
    }
    // the caption glyphs of a 46 x 31 button on black (white ink): the minimise dash is 0.75 of a row (about 191) from x 16.75, the close X is centred
    // (its centre white, the column beside its first stroke clear) and the maximise square an outline with a clear middle; and the tool window's red close box.
    var gl_kind = 0usize
    while gl_kind < 4usize {
        var gl_node: widget.Node = zero
        var gl_error: err = ok
        if gl_kind == 3usize {
            gl_node = winchrome.tool_close_node()
        } else {
            let (made_glyph, made_glyph_error) = winchrome.glyph_node(a, u32(gl_kind), 0xFFFFFFu32, 1.0, 46.0)
            gl_node = made_glyph
            gl_error = made_glyph_error
        }
        check(gl_error == ok, 220)
        var gl_back = control.sized_style(50.0, 34.0)
        gl_back.background = paint.Brush { Solid: gl.rgb(0x000000u32) }
        let (gl_parts, gl_parts_error) = mem.alloc[widget.Node](a, 2usize)
        check(gl_parts_error == ok, 221)
        gl_parts[0usize] = widget.box(0u64, gl_back, zero)
        gl_parts[1usize] = widget.positioned(0u64, 1.0, 1.0, style.defaults(), one(a, gl_node))
        let gl_root = widget.stack(0u64, control.sized_style(50.0, 34.0), gl_parts[0usize..2usize])
        let (gl_made, gl_made_error) = testing.harness(a, &runtime, 50u32, 34u32, 1.0)
        check(gl_made_error == ok, 222)
        var gl_harness = gl_made
        let gl_at = time.Instant { nanos: 60000000000i64 + i64(gl_kind) * 1000000000i64 }
        check(testing.begin(&gl_harness, gl_at) == ok, 223)
        check(testing.pump(&gl_harness, gl_root, gl_at) == ok, 224)
        let (gl_shot, gl_shot_error) = testing.snapshot(&gl_harness, a)
        check(gl_shot_error == ok, 225)
        let gl_w = usize(gl_shot.width)
        let gl_x = [3]usize{ 1usize + 20usize, 1usize + 20usize, 1usize + 23usize }
        let gl_y = [3]usize{ 1usize + 15usize, 1usize + 10usize, 1usize + 15usize }
        if gl_kind == 0usize {
            let dash = gl_shot.pixels[(gl_y[0usize] * gl_w + gl_x[0usize]) * 4usize]
            let above = gl_shot.pixels[((gl_y[0usize] - 1usize) * gl_w + gl_x[0usize]) * 4usize]
            check(dash > 180u8 && dash < 200u8 && above < 8u8, 226)
        }
        if gl_kind == 1usize {
            let edge = gl_shot.pixels[(gl_y[1usize] * gl_w + gl_x[1usize]) * 4usize]
            let inside = gl_shot.pixels[((gl_y[1usize] + 4usize) * gl_w + gl_x[1usize]) * 4usize]
            check(edge > 40u8 && edge < 90u8 && inside < 8u8, 227)
        }
        if gl_kind == 2usize {
            let centre = gl_shot.pixels[(gl_y[2usize] * gl_w + gl_x[2usize]) * 4usize]
            let beside = gl_shot.pixels[(gl_y[2usize] * gl_w + gl_x[2usize] - 4usize) * 4usize]
            check(centre > 150u8 && beside < 8u8, 228)
        }
        if gl_kind == 3usize {
            let fill = gl_shot.pixels[((1usize + 5usize) * gl_w + 1usize + 4usize) * 4usize]
            let cross = gl_shot.pixels[((1usize + 11usize) * gl_w + 1usize + 11usize) * 4usize]
            let left = gl_shot.pixels[((1usize + 10usize) * gl_w + 1usize + 1usize) * 4usize]
            check(fill > 195u8 && fill < 203u8 && cross > 220u8 && left > 205u8 && left < 214u8, 229)
        }
        gl_kind += 1usize
    }
    // the light chrome of the spin, button edit and drop-down box, on white at (1, 1): the up arrow's wide row is dark, the down button's lower right
    // corner is rounded (the grey behind it shows), the ellipsis box's top left corner is white, the chevron's centre line is dark.
    var lc_kind = 0usize
    while lc_kind < 9usize {
        var lc_node: widget.Node = zero
        var lc_error: err = ok
        if lc_kind == 0usize {
            let (made_lc, made_lc_error) = winedit.light_chrome(a, 2u32, 0u32, 0u32, 100.0, 22.0, 0u32)
            lc_node = made_lc
            lc_error = made_lc_error
        }
        if lc_kind == 1usize {
            let (made_lc, made_lc_error) = winedit.light_chrome(a, 3u32, 0u32, 0u32, 80.0, 22.0, 0u32)
            lc_node = made_lc
            lc_error = made_lc_error
        }
        if lc_kind == 2usize {
            let (made_lc, made_lc_error) = winedit.combo_chrome(a, 0u32, 80.0, 21.0)
            lc_node = made_lc
            lc_error = made_lc_error
        }
        if lc_kind == 3usize {
            let (made_lc, made_lc_error) = winedit.native_chrome(a, 3u32, 0u32, 0u32, 0u32, 0u32, 100.0, 24.0)
            lc_node = made_lc
            lc_error = made_lc_error
        }
        if lc_kind == 4usize {
            let (made_lc, made_lc_error) = control.native_tooltip_corner_node(a, 0usize)
            lc_node = made_lc
            lc_error = made_lc_error
        }
        if lc_kind == 5usize {
            let (made_lc, made_lc_error) = control.win_dark_bullets(a, 1usize)
            lc_node = made_lc
            lc_error = made_lc_error
        }
        if lc_kind >= 6usize {
            let (made_lc, made_lc_error) = linux_card.check_box_node(a, lc_kind == 8usize, lc_kind != 6usize)
            lc_node = made_lc
            lc_error = made_lc_error
        }
        check(lc_error == ok, 230)
        let (lc_parts, lc_parts_error) = mem.alloc[widget.Node](a, 2usize)
        check(lc_parts_error == ok, 231)
        var lc_back = control.sized_style(104.0, 26.0)
        lc_back.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
        lc_parts[0usize] = widget.box(0u64, lc_back, zero)
        lc_parts[1usize] = widget.positioned(0u64, 1.0, 1.0, style.defaults(), one(a, lc_node))
        let lc_root = widget.stack(0u64, control.sized_style(104.0, 26.0), lc_parts[0usize..2usize])
        let (lc_made, lc_made_error) = testing.harness(a, &runtime, 104u32, 26u32, 1.0)
        check(lc_made_error == ok, 232)
        var lc_harness = lc_made
        let lc_at = time.Instant { nanos: 70000000000i64 + i64(lc_kind) * 1000000000i64 }
        check(testing.begin(&lc_harness, lc_at) == ok, 233)
        check(testing.pump(&lc_harness, lc_root, lc_at) == ok, 234)
        let (lc_shot, lc_shot_error) = testing.snapshot(&lc_harness, a)
        check(lc_shot_error == ok, 235)
        let lc_w = usize(lc_shot.width)
        if lc_kind == 0usize {
            let arrow = lc_shot.pixels[(7usize * lc_w + 91usize) * 4usize]
            let corner = lc_shot.pixels[(19usize * lc_w + 98usize) * 4usize]
            let inside = lc_shot.pixels[(18usize * lc_w + 86usize) * 4usize]
            let shoulder = lc_shot.pixels[(6usize * lc_w + 89usize) * 4usize]
            check(arrow < 40u8 && corner > 215u8 && inside > 235u8 && shoulder > 120u8 && shoulder < 215u8, 236)
        }
        if lc_kind == 1usize {
            let corner = lc_shot.pixels[(3usize * lc_w + 65usize) * 4usize]
            let edge = lc_shot.pixels[(3usize * lc_w + 74usize) * 4usize]
            check(corner > 244u8 && edge < 225u8, 237)
        }
        if lc_kind == 2usize {
            let line = lc_shot.pixels[(13usize * lc_w + 72usize) * 4usize]
            let beside = lc_shot.pixels[(12usize * lc_w + 67usize) * 4usize]
            check(line < 130u8 && beside > 200u8, 238)
        }
        if lc_kind == 3usize {
            // the dark ellipsis box at (85, 3): its top left corner is round (the edit's dark face shows), the top line and the face are not
            let corner = lc_shot.pixels[(3usize * lc_w + 85usize) * 4usize]
            let line = lc_shot.pixels[(3usize * lc_w + 95usize) * 4usize]
            let face = lc_shot.pixels[(10usize * lc_w + 95usize) * 4usize]
            check(corner < 80u8 && line > 140u8 && face < 80u8 && face > 30u8, 239)
        }
        if lc_kind == 4usize {
            // the native tooltip's top left 6 x 6 corner at (1, 1): the very corner is outside the window (white here), the pixel right of it is face, the
            // frame fades in along the top (234 at x 2, 229 from x 3) and the ring's diagonal pixel is about 230
            let outside = lc_shot.pixels[(1usize * lc_w + 1usize) * 4usize]
            let near = lc_shot.pixels[(1usize * lc_w + 2usize) * 4usize]
            let fade = lc_shot.pixels[(1usize * lc_w + 3usize) * 4usize]
            let frame = lc_shot.pixels[(1usize * lc_w + 5usize) * 4usize]
            let diagonal = lc_shot.pixels[(2usize * lc_w + 2usize) * 4usize]
            check(outside > 252u8 && near > 244u8 && fade > 228u8 && fade < 240u8 && frame > 226u8 && frame < 232u8 && diagonal > 225u8 && diagonal < 236u8, 240)
        }
        if lc_kind == 5usize {
            // one dark password bullet at (1, 1): a disc of radius 2.64, ClearType's coloured edges (the left edge pixel lights its blue third, the
            // right one its red), the corner clear
            let corner = lc_shot.pixels[(1usize * lc_w + 1usize) * 4usize]
            let centre = lc_shot.pixels[(3usize * lc_w + 4usize) * 4usize]
            let left_blue = lc_shot.pixels[(3usize * lc_w + 1usize) * 4usize + 2usize]
            let left_red = lc_shot.pixels[(3usize * lc_w + 1usize) * 4usize]
            let right_red = lc_shot.pixels[(3usize * lc_w + 7usize) * 4usize]
            let right_blue = lc_shot.pixels[(3usize * lc_w + 7usize) * 4usize + 2usize]
            check(corner < 40u8 && centre > 250u8 && left_blue > 90u8 && left_blue < 150u8 && left_red < 50u8 && right_red > 120u8 && right_red < 190u8 && right_blue < 50u8, 241)
        }
        if lc_kind >= 6usize {
            // the Linux check box (20 x 20 at (1, 1)): unticked a 2 px rim in grey 225 with the corner and the middle left clear (white behind it),
            // ticked a blue square (53, 132, 228) with a white check through (7, 13) and the clear corner
            let rim = lc_shot.pixels[(11usize * lc_w + 1usize) * 4usize]
            let middle = lc_shot.pixels[(11usize * lc_w + 11usize) * 4usize]
            let corner = lc_shot.pixels[(1usize * lc_w + 1usize) * 4usize]
            let face = lc_shot.pixels[(3usize * lc_w + 11usize) * 4usize]
            let face_green = lc_shot.pixels[(3usize * lc_w + 11usize) * 4usize + 1usize]
            let tick = lc_shot.pixels[(13usize * lc_w + 7usize) * 4usize]
            if lc_kind == 6usize { check(rim > 220u8 && rim < 230u8 && middle == 255u8 && corner == 255u8, 242) }
            if lc_kind >= 7usize { check(face == 53u8 && face_green == 132u8 && tick > 240u8 && corner > 240u8, 243) }
        }
        lc_kind += 1usize
    }
    ret ok
}
