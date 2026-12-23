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
use e.ui.app
use e.ui.control
use e.ui.window
use mtg.demo
use mtg.dialogs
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

@import("user32.dll", "PostMessageW")
extern fn post_message(handle: usize, message: u32, first: usize, second: usize) -> i32
@import("user32.dll", "GetWindow")
extern fn related_window(handle: usize, relation: u32) -> usize
@import("user32.dll", "IsWindowEnabled")
extern fn is_enabled(handle: usize) -> i32
@import("user32.dll", "IsWindow")
extern fn is_window(handle: usize) -> i32
@import("user32.dll", "GetClientRect")
extern fn client_rect(handle: usize, rect: *i32) -> i32
@import("user32.dll", "GetWindowRect")
extern fn outer_rect(handle: usize, rect: *i32) -> i32
@import("user32.dll", "SystemParametersInfoW")
extern fn system_parameter(action: u32, size: u32, value: *i32, change: u32) -> i32
@import("user32.dll", "GetSystemMetrics")
extern fn system_metric(index: i32) -> i32

// The dialog a slot holds, drawn as its window draws it (uncut), then the named button pressed.
fn press(h: *testing.Harness, m: *demo.Model, now: *i64, k: usize, label: str, scratch: []u8) {
    var step = 0usize
    while step < 3usize {
        var frame = mem.arena_from(scratch)
        let (node, node_error) = dialogs.panel(&frame, m, k)
        check(node_error == ok, 50)
        *now = *now + 250000000i64
        check(testing.pump(h, node, time.Instant { nanos: *now }) == ok, 51)
        step += 1usize
    }
    let found = testing.by_text(h, label)
    if found.count == 0usize { say("no button on slot ", k) }
    check(found.count > 0usize, 52)
    let (state, state_error) = testing.state_of(h)
    check(state_error == ok, 53)
    let (box, has_box) = widget.bounds_of(state.runtime, found.element)
    check(has_box, 54)
    check(testing.tap(h, box.x + box.width / 2.0, box.y + box.height / 2.0) == ok, 55)
}

fn open_dialog(m: *demo.Model, which: u8) -> usize {
    let pool = &m.main.grids.pool_grid
    if which == 15u8 {
        dg.open_sort_dialog(pool)
        ret 1usize
    }
    if which == 20u8 {
        dg.open_rules_manager(pool)
        ret 2usize
    }
    m.grid.app_open = which
    ret 0usize
}

// The drawn close button's red (#C75050) must lie wholly within what a dialog window cuts off the top.
fn uncut(h: *testing.Harness, a: *mem.Arena, m: *demo.Model, now: *i64, scratch: []u8) {
    let whiches = [13]u8{ 1u8, 2u8, 3u8, 4u8, 5u8, 6u8, 8u8, 9u8, 12u8, 13u8, 15u8, 20u8, 10u8 }
    var i = 0usize
    var showing = 0usize
    while i < 13usize {
        let k = open_dialog(m, whiches[i])
        var step = 0usize
        while step < 3usize {
            var frame = mem.arena_from(scratch)
            let (node, node_error) = dialogs.panel(&frame, m, k)
            check(node_error == ok, 90)
            *now = *now + 250000000i64
            check(testing.pump(h, node, time.Instant { nanos: *now }) == ok, 91)
            step += 1usize
        }
        var used = mem.mark(a)
        let (picture, picture_error) = testing.snapshot(h, a)
        check(picture_error == ok, 92)
        let (_, _, top, _) = dialogs.extent(whiches[i])
        var at = usize(top * 1.5) * 7200usize
        var red = 0usize
        while at < (usize(top * 1.5) + 6usize) * 7200usize {
            let p = picture.pixels
            if p[at + 1usize] == 80u8 && ((p[at] == 199u8 && p[at + 2usize] == 80u8) || (p[at] == 80u8 && p[at + 2usize] == 199u8)) { red += 1usize }
            at += 4usize
        }
        mem.reset(a, used)
        if red != 0usize {
            say("title bar showing on dialog ", usize(whiches[i]))
            showing += 1usize
        }
        dg.close_app_window(&m.grid)
        m.main.grids.pool_grid.sort_dialog_open = false
        m.main.grids.pool_grid.rules_dialog_open = false
        i += 1usize
    }
    check(showing == 0usize, 93)
}

fn buttons(h: *testing.Harness, m: *demo.Model, now: *i64, scratch: []u8) {
    let whiches = [21]u8{ 2u8, 2u8, 3u8, 4u8, 5u8, 6u8, 6u8, 8u8, 8u8, 9u8, 9u8, 12u8, 12u8, 13u8, 13u8, 15u8, 15u8, 20u8, 20u8, 0u8, 0u8 }
    let labels = [21]str{ "OK", "Cancel", "Close", "Close", "OK", "OK", "Cancel", "OK", "Cancel", "OK", "Cancel", "OK", "Cancel", "OK", "Cancel", "OK", "Cancel", "OK", "Cancel", "", "" }
    var i = 0usize
    while i < 19usize {
        let k = open_dialog(m, whiches[i])
        check(dialogs.wanted(m, k) == whiches[i], 56)
        press(h, m, now, k, labels[i], scratch)
        if dialogs.wanted(m, k) != 0u8 {
            say("still open after the button, dialog ", usize(whiches[i]))
            say("  button number ", i)
        }
        check(dialogs.wanted(m, k) == 0u8, 57)
        i += 1usize
    }
}

fn blank(m: *demo.Model, ctx: *widget.BuildContext) -> (widget.Node, err) {
    var none: []const widget.Node = zero
    ret (widget.box(0u64, control.sized_style(1.0, 1.0), none), ok)
}

fn turn(host: *dialogs.Host) {
    var i = 0usize
    while i < 4usize {
        let (more, main_error) = app.step(&host.main, time.millis(1i64))
        check(main_error == ok, 70)
        check(dialogs.pump(host) == ok, 71)
        i += 1usize
    }
}

// Real windows: a dialog is an OS window of its own, owned by the main window, which takes no input while it is up.
fn windows(a: *mem.Arena, m: *demo.Model) {
    let options = app.Options { window: window.Options { title: "MTG Studio test", width: 786u32, height: 595u32, min_width: 0u32, min_height: 0u32, resizable: false, transparent: false, mode: .Windowed }, widget_limits: widget.Limits { max_elements: 1024usize, max_states: 256usize, state_bytes: 4096usize, state_classes: 16u16, max_depth: 32u16, max_commands: 4096usize }, frame_arena_bytes: 1048576usize, event_capacity: 256usize, backend: .Cpu }
    let (main_window, init_error) = app.init[demo.Model](a, options, app.Builder[demo.Model] { ctx: m, build: blank })
    check(init_error == ok, 60)
    var running = main_window
    let (handle, handle_error) = app.host_window(&running)
    check(handle_error == ok, 61)
    let (main_hwnd, _, native_error) = os.window_native(handle)
    check(native_error == ok, 62)
    let (host, host_error) = dialogs.create(a, m, running, main_hwnd, 1.0)
    check(host_error == ok, 63)

    // About, closed by the program
    mtg.menu_command(&m.main, &m.grid, 12usize)
    turn(host)
    check(host.slots[0usize].open, 64)
    let about = host.slots[0usize].hwnd
    check(about != main_hwnd && is_window(about) != 0i32, 65)
    check(related_window(about, 4u32) == main_hwnd, 66)
    check(is_enabled(main_hwnd) == 0i32, 67)
    dg.close_app_window(&m.grid)
    turn(host)
    check(!host.slots[0usize].open && is_window(about) == 0i32, 68)
    check(is_enabled(main_hwnd) != 0i32, 69)

    // Sort, closed by the window's own close button (0x10 is WM_CLOSE)
    mtg.menu_command(&m.main, &m.grid, 15usize)
    turn(host)
    check(host.slots[1usize].open, 72)
    let sort = host.slots[1usize].hwnd
    let posted = post_message(sort, 16u32, 0usize, 0usize)
    turn(host)
    check(!host.slots[1usize].open && is_window(sort) == 0i32, 73)
    check(dialogs.wanted(m, 1usize) == 0u8, 74)
    check(is_enabled(main_hwnd) != 0i32, 75)

    // Update Prices where there is less room than it is tall: the window takes what there is, and the wheel scrolls
    // the rest into view without ever bringing back the cut title bar
    host.room = 400.0
    dg.show_app_window(&m.grid, 12u8)
    turn(host)
    check(host.slots[0usize].open, 77)
    let prices = host.slots[0usize].hwnd
    var inside: [4]i32 = zero
    var outside: [4]i32 = zero
    check(client_rect(prices, &inside[0usize]) != 0i32 && outer_rect(prices, &outside[0usize]) != 0i32, 78)
    check(inside[3usize] == 400i32, 79)
    let runtime = host.slots[0usize].theme.runtime
    let (start, has_start) = control.keyed_bounds(runtime, 7102u64)
    check(has_start && start.height > 700.0, 80)
    let middle = (usize((outside[1usize] + outside[3usize]) / 2i32) << 16usize) | (usize((outside[0usize] + outside[2usize]) / 2i32) & 65535usize)
    // 522 is WM_MOUSEWHEEL; the high half of the first word is the notch, -120 down and 120 up
    check(post_message(prices, 522u32, 4287102976usize, middle) != 0i32, 81)
    turn(host)
    let (down, has_down) = control.keyed_bounds(runtime, 7102u64)
    check(has_down && down.y < start.y, 82)
    var n = 0usize
    while n < 3usize {
        let posted_up = post_message(prices, 522u32, 7864320usize, middle)
        n += 1usize
    }
    turn(host)
    let (back, has_back) = control.keyed_bounds(runtime, 7102u64)
    check(has_back && back.y == start.y, 83)
    dg.close_app_window(&m.grid)
    turn(host)
    check(!host.slots[0usize].open, 84)

    // with no limit of the test's own the monitor's work area (48 is SPI_GETWORKAREA) is the limit
    host.room = 0.0
    dg.show_app_window(&m.grid, 12u8)
    turn(host)
    var work: [4]i32 = zero
    check(system_parameter(48u32, 0u32, &work[0usize], 0u32) != 0i32 && outer_rect(host.slots[0usize].hwnd, &outside[0usize]) != 0i32, 85)
    check(outside[3usize] - outside[1usize] <= work[3usize] - work[1usize], 86)
    dg.close_app_window(&m.grid)
    turn(host)

    // Card Art Preview covers the screen with no frame (0 and 1 are the primary screen's width and height), the card as
    // tall as it is, and Escape (0x100 is WM_KEYDOWN, scan code 1 in its second word) closes it
    // the window draws at the screen's scale, so the host has to be told the same
    let (screens, screens_error) = window.screens(a, 8usize)
    check(screens_error == ok, 101)
    var s = 0usize
    while s < screens.len {
        if screens[s].primary { host.scale = screens[s].scale }
        s += 1usize
    }
    dg.show_app_window(&m.grid, 10u8)
    turn(host)
    let art = host.slots[0usize].hwnd
    check(outer_rect(art, &outside[0usize]) != 0i32 && client_rect(art, &inside[0usize]) != 0i32, 96)
    check(outside[0usize] == 0i32 && outside[1usize] == 0i32 && inside[2usize] == system_metric(0i32) && inside[3usize] == system_metric(1i32), 97)
    let (card, has_card) = control.keyed_bounds(host.slots[0usize].theme.runtime, 7201u64)
    check(has_card && i32(card.height * host.scale + 0.5) == inside[3usize], 98)
    check(post_message(art, 256u32, 27usize, 65537usize) != 0i32, 99)
    turn(host)
    check(!host.slots[0usize].open, 100)
    check(app.close(&host.main) == ok, 76)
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

    let pool = &m.main.grids.pool_grid
    pool.sort_dialog_open = false
    pool.rules_dialog_open = false
    let (scratch, scratch_error) = mem.alloc[u8](a, 33554432usize)
    check(scratch_error == ok, 14)
    settle(&h, m, &now)
    check(testing.by_text(&h, "MTG Studio - Card Pool").count > 0usize, 87)
    m.grid.hosted = true
    pool.hosted = true
    // the dialogs are larger than the main window, so their buttons are pressed on a screen that holds them
    let (made_wide, wide_error) = testing.harness(a, &runtime, 1200u32, 1000u32, 1.0)
    check(wide_error == ok, 15)
    var wide = made_wide
    let (wide_state, wide_state_error) = testing.state_of(&wide)
    check(wide_state_error == ok, 16)
    wide_state.frame_storage = frame_bytes
    buttons(&wide, m, &now, scratch)
    // at 150%, where a row left in by rounding shows
    let (made_sharp, sharp_error) = testing.harness(a, &runtime, 1800u32, 1500u32, 1.5)
    check(sharp_error == ok, 94)
    var sharp = made_sharp
    let (sharp_state, sharp_state_error) = testing.state_of(&sharp)
    check(sharp_state_error == ok, 95)
    sharp_state.frame_storage = frame_bytes
    uncut(&sharp, a, m, &now, scratch)
    // a main window of the application's own has Windows' title bar, so it draws none
    settle(&h, m, &now)
    windows(a, m)
    settle(&h, m, &now)
    check(testing.by_text(&h, "MTG Studio - Card Pool").count == 0usize, 88)

    ret ok
}
