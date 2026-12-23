// Every wired item of MTG Studio's main menu, picked over the application's own sample data: each is in a menu, leaves
// the window drawing, and shows something. Windows only: the sample reads Windows fonts.
use e.gfx.scene
use e.gpu
use e.io
use e.mem
use e.os
use e.str
use e.time
use e.ui.datagrid as dg
use e.ui.navigation
use e.ui.testing
use e.ui.widget
use mtg.demo
use mtg.mainmenu
use mtg.screens as mtg

fn say(label: str, n: usize) {
    var buf: [128]u8 = zero
    var bytes = mem.arena_from(buf[0..])
    let (builder, builder_error) = str.builder(&bytes, 96usize)
    if builder_error != ok { ret }
    var line = builder
    let a = str.push(&line, label)
    let b = str.push_u64(&line, u64(n))
    let c = str.push(&line, "\n")
    let printed = io.print(str.done(&line))
}

fn check(holds: bool, code: i32) {
    if !holds {
        say("failed check ", usize(code))
        os.exit(code)
    }
}

fn nothing(ctx: *void) -> err { ret ok }

// Marks every id the command tree reaches: each command's context points at its id.
fn walk(list: []const navigation.BarCommand, seen: []bool) {
    var i = 0usize
    while i < list.len {
        if mem.address_of(list[i].action.ctx) != 0usize {
            let id = *mem.cast[*usize](list[i].action.ctx)
            if id < seen.len { seen[id] = true }
        }
        walk(list[i].submenu, seen)
        i += 1usize
    }
}

fn settle(h: *testing.Harness, m: *demo.Model, now: *i64) {
    var step = 0usize
    while step < 3usize {
        let (node, node_error) = demo.frame(m)
        check(node_error == ok, 40)
        *now = *now + 250000000i64
        let pumped = testing.pump(h, node, time.Instant { nanos: *now })
        if pumped == widget.TooLarge { say("widget.TooLarge ", step) }
        if pumped == widget.DuplicateKey { say("widget.DuplicateKey ", step) }
        if pumped == scene.TooLarge { say("scene.TooLarge ", step) }
        if pumped == widget.InvalidTree { say("widget.InvalidTree ", step) }
        if pumped == widget.TooDeep { say("widget.TooDeep ", step) }
        if pumped == scene.Invalid { say("scene.Invalid ", step) }
        if pumped == scene.OutOfMemory { say("scene.OutOfMemory ", step) }
        check(pumped == ok, 41)
        step += 1usize
    }
}

// The window's pixels, copied out so two frames can be compared.
fn shot(h: *testing.Harness, a: *mem.Arena, out: []u8) {
    var used = mem.mark(a)
    let (picture, picture_error) = testing.snapshot(h, a)
    check(picture_error == ok, 42)
    check(picture.pixels.len >= out.len, 43)
    mem.copy[u8](out, picture.pixels[0usize..out.len])
    mem.reset(a, used)
}

fn differing(x: []const u8, y: []const u8) -> usize {
    var n = 0usize
    var i = 0usize
    while i < x.len {
        if x[i] != y[i] || x[i + 1usize] != y[i + 1usize] || x[i + 2usize] != y[i + 2usize] { n += 1usize }
        i += 4usize
    }
    ret n
}

fn main(a: *mem.Arena, args: []str) -> err {
    if os.NATIVE_SEPARATOR != 92u8 { ret ok }
    let (m, create_error) = demo.create(a)
    check(create_error == ok, 1)
    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 2)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 3)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 16u32, 64u32)
    check(renderer_error == ok, 4)
    var renderer = made_renderer
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 32768usize, max_states: 4096usize, state_bytes: 4096usize, state_classes: 16u16, max_depth: 96u16, max_commands: 524288usize })
    check(runtime_error == ok, 5)
    var runtime = made_runtime
    let (made_harness, harness_error) = testing.harness(a, &runtime, 786u32, 595u32, 1.0)
    check(harness_error == ok, 6)
    var h = made_harness
    // the application's own frame arena is this large; the harness's 16 MB is not enough for the whole window
    let (state, state_error) = testing.state_of(&h)
    check(state_error == ok, 12)
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 67108864usize)
    check(frame_error == ok, 13)
    state.frame_storage = frame_bytes
    check(demo.start(m, &runtime) == ok, 7)

    // every id is on an item of some menu
    var ids: [31]usize = zero
    var picks: [31]widget.Submit = zero
    var i = 0usize
    while i < 31usize {
        ids[i] = i
        picks[i] = widget.Submit { ctx: mem.cast[*void](&ids[i]), invoke: nothing }
        i += 1usize
    }
    var subs: [4]widget.Submit = zero
    i = 0usize
    while i < 4usize {
        subs[i] = widget.Submit { ctx: zero, invoke: nothing }
        i += 1usize
    }
    var seen: [31]bool = zero
    var menu = 0usize
    while menu < 10usize {
        let (list, list_error) = mainmenu.commands(a, menu, picks[0..], 0u8, subs[0..])
        check(list_error == ok, 8)
        walk(list, seen[0..])
        menu += 1usize
    }
    i = 1usize
    while i < 31usize {
        if !seen[i] { say("on no menu: ", i) }
        check(seen[i], 9)
        i += 1usize
    }

    let bytes = 786usize * 595usize * 4usize
    let (before, before_error) = mem.alloc[u8](a, bytes)
    check(before_error == ok, 10)
    let (after, after_error) = mem.alloc[u8](a, bytes)
    check(after_error == ok, 11)
    var now = 1000000000i64
    settle(&h, m, &now)

    // dialogs first, then the grid's own items in an order in which each has something to change (the record items skip
    // group rows, so the groups are open while they run); the grid's two dialogs
    // last, as they stay up
    let order = [30]usize{ 1usize, 2usize, 3usize, 6usize, 7usize, 8usize, 9usize, 10usize, 11usize, 12usize, 13usize, 14usize, 4usize, 5usize, 17usize, 26usize, 25usize, 30usize, 29usize, 28usize, 27usize, 18usize, 22usize, 23usize, 24usize, 21usize, 16usize, 19usize, 15usize, 20usize }

    var k = 0usize
    while k < 30usize {
        let id = order[k]
        say("picking ", id)
        shot(&h, a, before)
        mtg.menu_command(&m.main, &m.grid, id)
        settle(&h, m, &now)
        shot(&h, a, after)
        let changed = differing(before, after)
        say("  pixels changed ", changed)
        check(changed > 0usize, i32(100usize + id))
        if m.grid.app_open != 11u8 {
            dg.close_app_window(&m.grid)
            settle(&h, m, &now)
        }
        k += 1usize
    }

    ret ok
}
