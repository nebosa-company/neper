// The widget runtime finds an element by its key without scanning every slot. A tree of 3,000
// keyed boxes in a 4,000-slot runtime must answer 1,000 interaction lookups in under 10 ms (a
// linear scan took 20 ms), keep every lookup right while half the keys retire and come back (the
// freed slots are reused: the third frame has no room unless they are), and count a key two
// elements share. Every check has its own exit.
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

const KEYS: usize = 3000usize

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn micros(t: time.Instant) -> i64 {
    ret time.as_nanos(time.since(t)) / 1000i64
}

fn tree(a: *mem.Arena, every: usize, twin: bool) -> widget.Node {
    let (kids, kids_error) = mem.alloc[widget.Node](a, KEYS + 1usize)
    check(kids_error == ok, 1)
    var n = 0usize
    var i = 0usize
    while i < KEYS {
        if i % every == 0usize {
            kids[n] = widget.box(5000u64 + u64(i), control.sized_style(10.0, 2.0), zero)
            n += 1usize
        }
        i += 1usize
    }
    if twin {
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        check(held_error == ok, 2)
        held[0usize] = widget.box(5000u64, control.sized_style(10.0, 2.0), zero)
        kids[n] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), held[0usize..1usize])
        n += 1usize
    }
    ret widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), kids[0usize..n])
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 10)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 11)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 4u32)
    check(renderer_error == ok, 12)
    var renderer = made_renderer
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 4000usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 16384usize })
    check(runtime_error == ok, 13)
    var runtime = made_runtime
    let (made_harness, harness_error) = testing.harness(a, &runtime, 100u32, 100u32, 1.0)
    check(harness_error == ok, 14)
    var harness = made_harness
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 4194304usize)
    check(frame_error == ok, 15)
    var frame = mem.arena_from(frame_bytes)

    check(testing.pump(&harness, tree(&frame, 1usize, false), time.Instant { nanos: 1000000000i64 }) == ok, 20)
    var i = 0usize
    while i < KEYS {
        check(testing.by_key(&harness, 5000u64 + u64(i)).count == 1usize, 21)
        i += 1usize
    }
    check(testing.by_key(&harness, 4999u64).count == 0usize, 22)


    let (begin, begin_error) = time.monotonic()
    check(begin_error == ok, 23)
    var rep = 0usize
    var seen = 0usize
    while rep < 1000usize {
        let state = widget.interaction(&runtime, 5000u64 + u64(rep))
        if !state.hovered { seen += 1usize }
        rep += 1usize
    }
    check(seen == 1000usize, 24)
    check(micros(begin) < 10000i64, 25)

    mem.reset(&frame, 0usize)
    check(testing.pump(&harness, tree(&frame, 2usize, false), time.Instant { nanos: 2000000000i64 }) == ok, 30)
    i = 0usize
    while i < KEYS {
        var want = 0usize
        if i % 2usize == 0usize { want = 1usize }
        check(testing.by_key(&harness, 5000u64 + u64(i)).count == want, 31)
        i += 1usize
    }

    mem.reset(&frame, 0usize)
    check(testing.pump(&harness, tree(&frame, 1usize, false), time.Instant { nanos: 3000000000i64 }) == ok, 40)
    i = 0usize
    while i < KEYS {
        check(testing.by_key(&harness, 5000u64 + u64(i)).count == 1usize, 41)
        i += 1usize
    }

    mem.reset(&frame, 0usize)
    check(testing.pump(&harness, tree(&frame, 1usize, true), time.Instant { nanos: 4000000000i64 }) == ok, 50)
    check(testing.by_key(&harness, 5000u64).count == 2usize, 51)
    check(testing.by_key(&harness, 5001u64).count == 1usize, 52)
    os.exit(0)
    ret ok
}
