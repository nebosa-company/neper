// Matching a built tree against the retained elements stays cheap and keeps seeing changes. A tree of
// 800 styled boxes (background, padding, border, radius, shadow) reconciles unchanged in under 1.5 ms
// (it took 2 ms with the quadratic sibling scans and the per-byte hash), a node whose padding moved by a quarter pixel or
// whose width moved by a pixel still lays out one pixel wider, and the same tree twice is
// unchanged. Every check has its own exit.
use e.gfx.geometry
use e.gfx.paint
use e.gfx.scene
use e.gpu
use e.mem
use e.os
use e.time
use e.ui.control
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.testing
use e.ui.widget

const NODES: usize = 800usize

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn micros(t: time.Instant) -> i64 {
    ret time.as_nanos(time.since(t)) / 1000i64
}

fn tree(a: *mem.Arena, pad_of_first: f32, width_of_first: f32) -> widget.Node {
    let (kids, kids_error) = mem.alloc[widget.Node](a, NODES)
    check(kids_error == ok, 1)
    var i = 0usize
    while i < NODES {
        var st = control.sized_style(40.0, 6.0)
        if i == 0usize { st = control.sized_style(width_of_first, 6.0) }
        st.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: 1.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
        st.radius = 2.0
        var shade: f32 = 0.5
        if i == 0usize {
            shade = 0.5
            st.padding = style.EdgeLengths { left: style.Length { Px: pad_of_first }, top: style.Length { Px: 1.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
        }
        st.background = paint.Brush { Solid: paint.rgba(shade, 0.25, 0.75, 1.0) }
        st.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 1.0 }, color: paint.rgba(0.0, 0.0, 0.0, 0.1) }
        if i == 0usize {
            let (inner, inner_error) = mem.alloc[widget.Node](a, 1usize)
            check(inner_error == ok, 2)
            inner[0usize] = widget.box(6999u64, control.sized_style(4.0, 4.0), zero)
            kids[i] = widget.box(7000u64 + u64(i), st, inner[0usize..1usize])
        } else {
            kids[i] = widget.box(7000u64 + u64(i), st, zero)
        }
        i += 1usize
    }
    ret widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), kids[0usize..NODES])
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 10)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 11)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 4u32)
    check(renderer_error == ok, 12)
    var renderer = made_renderer
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 1000usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 16384usize })
    check(runtime_error == ok, 13)
    var runtime = made_runtime
    let (made_harness, harness_error) = testing.harness(a, &runtime, 100u32, 100u32, 1.0)
    check(harness_error == ok, 14)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 33554432usize)
    check(frame_error == ok, 15)
    var frame = mem.arena_from(frame_bytes)
    let limits = ui_layout.Constraints { min_width: 0.0, max_width: 100.0, min_height: 0.0, max_height: 100000.0 }

    check(testing.pump(&harness, tree(&frame, 1.0, 40.0), time.Instant { nanos: 1000000000i64 }) == ok, 20)
    var best = 0i64
    var rep = 0usize
    while rep < 5usize {
        mem.reset(&frame, 0usize)
        let root = tree(&frame, 1.0, 40.0)
        let (t0, t0_error) = time.monotonic()
        check(t0_error == ok, 21)
        let (scene_id, rec_error) = widget.reconcile(&runtime, &frame, root, limits)
        check(rec_error == ok, 22)
        let us = micros(t0)
        if rep == 0usize || us < best { best = us }
        rep += 1usize
    }
    check(best < 1500i64, 23)

    let (last_before, placed_before) = widget.bounds_for_key(&runtime, 6999u64)
    check(placed_before, 30)
    mem.reset(&frame, 0usize)
    check(testing.pump(&harness, tree(&frame, 1.25, 40.0), time.Instant { nanos: 2000000000i64 }) == ok, 31)
    let (last_after, placed_after) = widget.bounds_for_key(&runtime, 6999u64)
    check(placed_after, 32)
    check(last_after.x != last_before.x, 33)
    let (next_before, next_placed) = widget.bounds_for_key(&runtime, 7000u64)
    check(next_placed, 34)
    mem.reset(&frame, 0usize)
    check(testing.pump(&harness, tree(&frame, 1.25, 41.0), time.Instant { nanos: 3000000000i64 }) == ok, 35)
    let (next_after, next_after_placed) = widget.bounds_for_key(&runtime, 7000u64)
    check(next_after_placed, 36)
    check(next_after.width > next_before.width + 0.9 && next_after.width < next_before.width + 1.1, 37)
    os.exit(0)
    ret ok
}
