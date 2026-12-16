// `e.ui.toolbarcustom.customise_bar`: the user drags a toolbar button onto another to put it in that
// one's place, and taps one to hide or show it. The gestures run through the harness's pointer, and
// the bar built again shows the new order.

use e.fs
use e.gpu
use e.mem
use e.os
use e.time
use e.gfx.geometry
use e.gfx.scene
use e.text.shape
use e.ui.control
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
    var now = 1000000000i64

    let labels: [4]str = [4]str{ "New", "Open", "Save", "Find" }
    let bars: [4]u8 = [4]u8{ 0u8, 0u8, 0u8, 0u8 }
    let (made, made_error) = toolbarcustom.create(labels[0usize..4usize], bars[0usize..4usize])
    check(made_error == ok, 10)
    var l = made

    let (bar, bar_error) = toolbarcustom.customise_bar(&frame, 100u64, &theme, &l, 0u8)
    check(bar_error == ok, 11)
    check(testing.pump(&harness, bar, time.Instant { nanos: now }) == ok, 12)
    let (new_box, has_new) = control.keyed_bounds(&runtime, 101u64)
    let (find_box, has_find) = control.keyed_bounds(&runtime, 104u64)
    check(has_new && has_find && new_box.x < find_box.x, 13)

    // Find dragged onto New takes New's place
    check(testing.drag(&harness, centre(find_box), centre(new_box), 8usize) == ok, 14)
    check(toolbarcustom.visible_item(&l, 0u8, 0usize) == 3usize && toolbarcustom.visible_item(&l, 0u8, 1usize) == 0usize && toolbarcustom.visible_item(&l, 0u8, 3usize) == 2usize, 15)

    // the bar built again shows it: Find now stands left of New
    now += 100000000i64
    let (bar2, bar2_error) = toolbarcustom.customise_bar(&frame, 100u64, &theme, &l, 0u8)
    check(bar2_error == ok, 16)
    check(testing.pump(&harness, bar2, time.Instant { nanos: now }) == ok, 17)
    let (find_after, has_find_after) = control.keyed_bounds(&runtime, 104u64)
    let (new_after, has_new_after) = control.keyed_bounds(&runtime, 101u64)
    check(has_find_after && has_new_after && find_after.x < new_after.x, 18)

    // a button dropped on itself stays put
    check(testing.drag(&harness, geometry.Point { x: find_after.x + 6.0, y: centre(find_after).y }, geometry.Point { x: find_after.x + find_after.width - 6.0, y: centre(find_after).y }, 4usize) == ok, 19)
    check(toolbarcustom.visible_item(&l, 0u8, 0usize) == 3usize, 20)

    // New dragged onto Save, further along the bar, takes Save's place: Find, Open, Save, New
    let (new_now, has_new_now) = control.keyed_bounds(&runtime, 101u64)
    let (save_now, has_save_now) = control.keyed_bounds(&runtime, 103u64)
    check(has_new_now && has_save_now, 40)
    check(testing.drag(&harness, centre(new_now), centre(save_now), 8usize) == ok, 41)
    check(toolbarcustom.visible_item(&l, 0u8, 0usize) == 3usize && toolbarcustom.visible_item(&l, 0u8, 1usize) == 1usize && toolbarcustom.visible_item(&l, 0u8, 2usize) == 2usize && toolbarcustom.visible_item(&l, 0u8, 3usize) == 0usize, 42)
    now += 100000000i64
    let (bar_s, bar_s_error) = toolbarcustom.customise_bar(&frame, 100u64, &theme, &l, 0u8)
    check(bar_s_error == ok, 43)
    check(testing.pump(&harness, bar_s, time.Instant { nanos: now }) == ok, 44)

    // a tap on Save hides it, a second shows it again
    let (save_box, has_save) = control.keyed_bounds(&runtime, 103u64)
    check(has_save, 21)
    check(testing.tap(&harness, centre(save_box).x, centre(save_box).y) == ok, 22)
    check(toolbarcustom.visible_count(&l, 0u8) == 3usize, 23)
    now += 100000000i64
    let (bar3, bar3_error) = toolbarcustom.customise_bar(&frame, 100u64, &theme, &l, 0u8)
    check(bar3_error == ok, 24)
    check(testing.pump(&harness, bar3, time.Instant { nanos: now }) == ok, 25)
    let (save_again, has_save_again) = control.keyed_bounds(&runtime, 103u64)
    check(has_save_again, 26)
    check(testing.tap(&harness, centre(save_again).x, centre(save_again).y) == ok, 27)
    check(toolbarcustom.visible_count(&l, 0u8) == 4usize, 28)
    os.exit(0)
    ret ok
}
