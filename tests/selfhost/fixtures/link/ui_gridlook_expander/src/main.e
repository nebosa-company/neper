// The grid's expander box is drawn by the library from its border, corner, gradient and ink (gridlook.expander_box), and the box is pixel for
// pixel the 9 x 9 tile the 1:1 capture gave (gx_expander_c closed, gx_expander_m open). The sort arrow is DevExpress's DrawSortingArrow, its vertex
// list drawn with GDI's line rule (gridlook.sort_arrow), and it is pixel for pixel the capture's 7 x 8 triangle (gx_chip_tri_c).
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
use e.ui.style
use e.ui.testing
use e.ui.widget

fn one(a: *mem.Arena, node: widget.Node) -> []widget.Node {
    let (nodes, nodes_error) = mem.alloc[widget.Node](a, 1usize)
    if nodes_error != ok { ret zero }
    nodes[0usize] = node
    ret nodes[0usize..1usize]
}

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
                var tile = gl.gx_expander_c()
                if open { tile = gl.gx_expander_m() }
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
            let (node, node_error) = gl.pixels(a, gl.gx_chip_tri_c(), 7.0, 8.0)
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
    ret ok
}
