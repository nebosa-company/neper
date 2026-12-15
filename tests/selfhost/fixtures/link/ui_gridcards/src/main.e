// `e.ui.gridcards`: the legality letter strip and the foil name cell the grid's custom painters hand
// back. A letter shows for a format with a state and not for one without, a gap keeps the letters
// in line between rows, the chip colour follows the state (read from the rendered frame), and the
// foil cell adds its mark only for a foil card. Every check has its own exit code.
use e.fmt.png
use e.fs
use e.io
use e.gfx.image
use e.gfx.scene
use e.gpu
use e.mem
use e.os
use e.text.shape
use e.time
use e.ui.control
use e.ui.gridcards as cards
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.testing
use e.ui.widget

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn near(x: u8, y: u32) -> bool {
    var d = u32(x)
    if d < y { d = y - d } else { d = d - y }
    ret d <= 14u32
}

fn pixel(shot: image.Image, x: f32, y: f32) -> (u32, u32, u32) {
    let at = (usize(y) * shot.stride) + usize(x) * 4usize
    ret (u32(shot.pixels[at]), u32(shot.pixels[at + 1usize]), u32(shot.pixels[at + 2usize]))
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
    let (made_harness, harness_error) = testing.harness(a, &runtime, 320u32, 120u32, 1.0)
    check(harness_error == ok, 8)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 4194304usize)
    check(frame_error == ok, 9)
    var frame = mem.arena_from(frame_bytes)
    var now = 1000000000i64

    // Letters for the formats with a state; none for the one without.
    let states_a = [4]u8{ 1u8, 0u8, 3u8, 4u8 }
    let (strip_a, strip_a_error) = cards.legality_cell(&frame, &theme, "SMLV", states_a[0..])
    check(strip_a_error == ok, 10)
    let (kids, kids_error) = mem.alloc[widget.Node](&frame, 1usize)
    check(kids_error == ok, 11)
    kids[0usize] = strip_a
    var pad = style.defaults()
    pad.padding = style.EdgeLengths { left: style.Length { Px: 20.0 }, top: style.Length { Px: 20.0 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
    check(testing.pump(&harness, widget.flex(1u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, pad, kids[0usize..1usize]), time.Instant { nanos: now }) == ok, 12)
    check(testing.by_text(&harness, "S").count == 1usize && testing.by_text(&harness, "L").count == 1usize && testing.by_text(&harness, "V").count == 1usize, 13)
    check(testing.by_text(&harness, "M").count == 0usize, 14)
    let (l_box_a, l_found_a) = widget.bounds_of(&runtime, testing.by_text(&harness, "L").element)
    check(l_found_a, 15)

    // The chip colour follows the state: legal green, banned red, restricted blue.
    let (shot, shot_error) = testing.snapshot(&harness, a)
    check(shot_error == ok, 16)
    let (s_box, s_found) = widget.bounds_of(&runtime, testing.by_text(&harness, "S").element)
    let (v_box, v_found) = widget.bounds_of(&runtime, testing.by_text(&harness, "V").element)
    check(s_found && v_found, 17)
    let (sr, sg, sb) = pixel(shot, s_box.x - 2.0, s_box.y + s_box.height * 0.5)
    check(near(u8(sr), 46u32) && near(u8(sg), 140u32) && near(u8(sb), 87u32), 18)
    let (lr, lg, lb) = pixel(shot, l_box_a.x - 2.0, l_box_a.y + l_box_a.height * 0.5)
    check(near(u8(lr), 191u32) && near(u8(lg), 38u32) && near(u8(lb), 38u32), 19)
    let (vr, vg, vb) = pixel(shot, v_box.x - 2.0, v_box.y + v_box.height * 0.5)
    check(near(u8(vr), 51u32) && near(u8(vg), 89u32) && near(u8(vb), 191u32), 20)
    if args.len == 2usize {
        let (path, path_error) = mem.alloc[u8](a, args[1usize].len + 11usize)
        check(path_error == ok, 21)
        mem.copy[u8](path, args[1usize])
        mem.copy[u8](path[args[1usize].len..], "-legal.png")
        check(save(a, &harness, path[0usize..args[1usize].len + 10usize]), 22)
    }

    // A gap keeps the later letters where they are when the earlier format has a state.
    mem.reset(&frame, 0usize)
    now += 2000000000i64
    let states_b = [4]u8{ 1u8, 2u8, 3u8, 4u8 }
    let (strip_b, strip_b_error) = cards.legality_cell(&frame, &theme, "SMLV", states_b[0..])
    check(strip_b_error == ok, 30)
    let (kids2, kids2_error) = mem.alloc[widget.Node](&frame, 1usize)
    check(kids2_error == ok, 31)
    kids2[0usize] = strip_b
    check(testing.pump(&harness, widget.flex(1u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, pad, kids2[0usize..1usize]), time.Instant { nanos: now }) == ok, 32)
    check(testing.by_text(&harness, "M").count == 1usize, 33)
    let (l_box_b, l_found_b) = widget.bounds_of(&runtime, testing.by_text(&harness, "L").element)
    check(l_found_b && l_box_b.x == l_box_a.x, 34)

    // The foil cell: the name always, the mark only for a foil card.
    mem.reset(&frame, 0usize)
    now += 2000000000i64
    var textures: [1]scene.TextureId = zero
    let texture = textures[0usize]
    let (plain, plain_error) = cards.foil_name_cell(&frame, &theme, "Bolt", false, texture, false)
    check(plain_error == ok, 40)
    let (kids3, kids3_error) = mem.alloc[widget.Node](&frame, 1usize)
    check(kids3_error == ok, 41)
    kids3[0usize] = plain
    check(testing.pump(&harness, widget.flex(1u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, pad, kids3[0usize..1usize]), time.Instant { nanos: now }) == ok, 42)
    check(testing.by_text(&harness, "Bolt").count == 1usize && testing.by_text(&harness, "F").count == 0usize, 43)
    mem.reset(&frame, 0usize)
    now += 2000000000i64
    let (shiny, shiny_error) = cards.foil_name_cell(&frame, &theme, "Bolt", true, texture, false)
    check(shiny_error == ok, 44)
    let (kids4, kids4_error) = mem.alloc[widget.Node](&frame, 1usize)
    check(kids4_error == ok, 45)
    kids4[0usize] = shiny
    check(testing.pump(&harness, widget.flex(1u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, pad, kids4[0usize..1usize]), time.Instant { nanos: now }) == ok, 46)
    check(testing.by_text(&harness, "Bolt").count == 1usize && testing.by_text(&harness, "F").count == 1usize, 47)
    if args.len == 2usize { check(save(a, &harness, args[1usize]), 48) }
    os.exit(0)
    ret ok
}

fn save(a: *mem.Arena, h: *testing.Harness, path: str) -> bool {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret false }
    let (view_of, view_error) = image.make_const(shot.pixels, shot.width, shot.height, shot.stride, shot.format, shot.alpha)
    if view_error != ok { ret false }
    let (room, room_error) = mem.alloc[u8](a, 4194304usize)
    if room_error != ok { ret false }
    var state = io.SliceWriter { data: room, off: 0usize }
    var writer = io.slice_writer(&state)
    var options: png.EncodeOptions = zero
    if png.encode(&writer, view_of, options) != ok { ret false }
    ret fs.write_file(a, path, room[0usize..state.off]) == ok
}
