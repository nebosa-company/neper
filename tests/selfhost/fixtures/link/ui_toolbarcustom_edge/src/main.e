// `e.ui.toolbarcustom`: a bar dragged by its grip onto an edge target docks there, and a drop anywhere
// else changes nothing.

use e.fs
use e.gpu
use e.mem
use e.os
use e.time
use e.gfx.geometry
use e.gfx.scene
use e.text.shape
use e.ui.control
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.testing
use e.ui.toolbarcustom
use e.ui.widget

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn centre(r: geometry.Rect) -> geometry.Point {
    ret geometry.Point { x: r.x + r.width / 2.0, y: r.y + r.height / 2.0 }
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 1)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 2)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 8u32)
    check(renderer_error == ok, 3)
    var renderer = made_renderer
    let tokens = style.reference(.Light)
    let (fonts, fonts_error) = mem.alloc[shape.Font](a, 1usize)
    check(fonts_error == ok, 4)
    let (face, face_error) = fs.read_file(a, "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf", 4194304usize)
    check(face_error == ok, 5)
    fonts[0usize] = shape.Font { id: 7u32, data: face, face_index: 0u32 }
    check(scene.register_font(&renderer, fonts[0usize]) == ok, 6)
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 4096usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 16384usize })
    check(runtime_error == ok, 7)
    var runtime = made_runtime
    let theme = control.Theme { tokens: &tokens, fonts: fonts, language: "", runtime: &runtime }
    let (made_harness, harness_error) = testing.harness(a, &runtime, 400u32, 80u32, 1.0)
    check(harness_error == ok, 8)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 4194304usize)
    check(frame_error == ok, 9)
    var frame = mem.arena_from(frame_bytes)

    let labels: [2]str = [2]str{ "New", "Open" }
    let bars: [2]u8 = [2]u8{ 0u8, 1u8 }
    let (made, made_error) = toolbarcustom.create(labels[0usize..2usize], bars[0usize..2usize])
    check(made_error == ok, 10)
    var l = made

    let (parts, parts_error) = mem.alloc[widget.Node](&frame, 7usize)
    check(parts_error == ok, 11)
    let (grip0, grip0_error) = toolbarcustom.bar_grip(&frame, 100u64, &theme, &l, 0u8)
    check(grip0_error == ok, 12)
    parts[0usize] = grip0
    let (grip1, grip1_error) = toolbarcustom.bar_grip(&frame, 100u64, &theme, &l, 1u8)
    check(grip1_error == ok, 13)
    parts[1usize] = grip1
    var e = 0u8
    while e < 4u8 {
        let (pad, pad_error) = toolbarcustom.edge_target(&frame, 100u64, &theme, &l, e, 40.0, 24.0)
        check(pad_error == ok, 14)
        parts[2usize + usize(e)] = pad
        e += 1u8
    }
    let (strip, strip_error) = toolbarcustom.customise_bar(&frame, 100u64, &theme, &l, 0u8)
    check(strip_error == ok, 40)
    parts[6usize] = strip
    check(testing.pump(&harness, widget.flex(1u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 8.0 }, style.defaults(), parts[0usize..7usize]), time.Instant { nanos: 1000000000i64 }) == ok, 15)

    let (grip_box, has_grip) = control.keyed_bounds(&runtime, 300u64)
    let (left_box, has_left) = control.keyed_bounds(&runtime, 302u64 + 100u64)
    let (bottom_box, has_bottom) = control.keyed_bounds(&runtime, 301u64 + 100u64)
    let (grip1_box, has_grip1) = control.keyed_bounds(&runtime, 301u64)
    check(has_grip && has_left && has_bottom && has_grip1, 16)

    check(toolbarcustom.edge_of(&l, 0u8) == toolbarcustom.EDGE_TOP, 17)
    check(testing.drag(&harness, centre(grip_box), centre(left_box), 8usize) == ok, 18)
    check(toolbarcustom.edge_of(&l, 0u8) == toolbarcustom.EDGE_LEFT && toolbarcustom.edge_of(&l, 1u8) == toolbarcustom.EDGE_TOP, 19)
    // the other bar's grip docks that bar, and a bar can move again
    check(testing.drag(&harness, centre(grip1_box), centre(bottom_box), 8usize) == ok, 20)
    check(toolbarcustom.edge_of(&l, 1u8) == toolbarcustom.EDGE_BOTTOM && toolbarcustom.edge_of(&l, 0u8) == toolbarcustom.EDGE_LEFT, 21)
    check(testing.drag(&harness, centre(grip_box), centre(bottom_box), 8usize) == ok, 22)
    check(toolbarcustom.edge_of(&l, 0u8) == toolbarcustom.EDGE_BOTTOM, 23)
    // a drop away from every target changes nothing
    check(testing.drag(&harness, centre(grip_box), geometry.Point { x: 380.0, y: 70.0 }, 8usize) == ok, 24)
    check(toolbarcustom.edge_of(&l, 0u8) == toolbarcustom.EDGE_BOTTOM && toolbarcustom.edge_of(&l, 1u8) == toolbarcustom.EDGE_BOTTOM, 25)
    // a button dragged onto an edge target is not a bar: nothing docks
    let (button_box, has_button) = control.keyed_bounds(&runtime, 101u64)
    check(has_button, 41)
    check(testing.drag(&harness, centre(button_box), centre(left_box), 8usize) == ok, 42)
    check(toolbarcustom.edge_of(&l, 0u8) == toolbarcustom.EDGE_BOTTOM && toolbarcustom.edge_of(&l, 1u8) == toolbarcustom.EDGE_BOTTOM, 43)
    os.exit(0)
    ret ok
}
