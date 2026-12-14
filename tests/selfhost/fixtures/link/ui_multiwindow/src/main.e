// An app with a main window, a tool window and a dialog: each has its own tree and takes its own
// input, the dialog holds the main window's input until it closes, and closing the main window
// closes the rest. Events are put into the host's queue, so no hand is needed. With `hold` the
// windows stay open until the main one is closed by hand. A host with no windows says so.
use e.io
use e.mem
use e.os
use e.time

use e.gfx.paint
use e.ui.app

use e.ui.multiwindow as many
use e.ui.style
use e.ui.widget
use e.ui.window

type View = struct { taps: usize, color: u32 }

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn on_tap(ctx: *void, gesture: widget.Gesture) -> err {
    if gesture.tag != .Tap { ret ok }
    let view = mem.cast[*View](ctx)
    view.taps += 1usize
    ret ok
}

fn build(view: *View, context: *widget.BuildContext) -> (widget.Node, err) {
    var fill = style.defaults()
    fill.width = style.Length { Px: 2000.0 }
    fill.height = style.Length { Px: 2000.0 }
    let channel = f32(view.color) * 0.25
    fill.background = paint.Brush { Solid: paint.Color { red: channel, green: 0.35, blue: 1.0 - channel, alpha: 1.0 } }
    var none: []const widget.Node = zero
    ret (widget.region(10u64, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](view), invoke: on_tap }, gestures: 1u8, enabled: true, focusable: true }, fill, none), ok)
}

fn options(title: str, width: u32, height: u32) -> app.Options {
    ret app.Options {
        window: window.Options { title: title, width: width, height: height, min_width: 0u32, min_height: 0u32, resizable: true, transparent: false, mode: .Windowed },
        widget_limits: widget.Limits { max_elements: 64usize, max_states: 8usize, state_bytes: 256usize, state_classes: 2u16, max_depth: 8u16, max_commands: 256usize },
        frame_arena_bytes: 1048576usize,
        event_capacity: 64usize,
        backend: .Cpu,
    }
}

fn pump(set: *many.Set) -> bool {
    var more = true
    var rounds = 0usize
    while rounds < 8usize && more {
        let (still, step_error) = many.step(set, time.millis(10i64))
        check(step_error == ok, 90)
        more = still
        rounds += 1usize
    }
    ret more
}

fn push(set: *many.Set, slot: usize, kind: os.WindowEventKind) {
    let (host, host_error) = many.host_of(many.app_of(set, slot))
    check(host_error == ok, 91)
    var event: os.WindowEvent = zero
    event.kind = kind
    event.window = host
    event.x = 40i32
    event.y = 40i32
    os.window_push(event)
}

fn tap(set: *many.Set, slot: usize) {
    push(set, slot, .PointerDown)
    push(set, slot, .PointerUp)
    let more = pump(set)
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (probe, probe_error) = os.window_open(a, os.WindowOptions { title: "probe", width: 32u32, height: 32u32, resizable: false, visible: false, mode: .Windowed })
    if probe_error == os.Unsupported {
        try io.print("ui multiwindow unsupported\n")
        ret ok
    }
    check(probe_error == ok && os.window_close(probe) == ok, 1)

    let (views, views_error) = mem.alloc[View](a, 3usize)
    check(views_error == ok, 2)
    var i = 0usize
    while i < 3usize {
        views[i].taps = 0usize
        views[i].color = u32(i) + 1u32
        i += 1usize
    }
    let (made, made_error) = app.init[View](a, options("neper main", 420u32, 300u32), app.Builder[View] { ctx: &views[0usize], build: build })
    check(made_error == ok, 3)
    let (sets, sets_error) = mem.alloc[many.Set](a, 1usize)
    check(sets_error == ok, 4)
    var empty: many.Set = zero
    sets[0usize] = empty
    let set = &sets[0usize]
    many.start(set, made)
    check(pump(set), 5)
    tap(set, 0usize)
    check(views[0usize].taps == 1usize, 6)

    let (tool, tool_error) = many.open[View](set, a, 0usize, .Tool, options("neper tool", 220u32, 320u32), app.Builder[View] { ctx: &views[1usize], build: build })
    check(tool_error == ok && tool == 1usize && !many.blocked(set, 0usize), 10)
    check(pump(set), 11)
    tap(set, tool)
    tap(set, 0usize)
    check(views[1usize].taps == 1usize && views[0usize].taps == 2usize, 12)

    let (dialog, dialog_error) = many.open[View](set, a, 0usize, .Dialog, options("neper dialog", 280u32, 160u32), app.Builder[View] { ctx: &views[2usize], build: build })
    check(dialog_error == ok && dialog == 2usize && many.blocked(set, 0usize) && !many.blocked(set, tool), 20)
    check(pump(set), 21)

    if args.len == 2usize {
        try io.print("holding\n")
        ret many.run(set)
    }

    // The owner takes no input, and does not close; the others go on.
    tap(set, 0usize)
    tap(set, dialog)
    tap(set, tool)
    check(views[0usize].taps == 2usize && views[2usize].taps == 1usize && views[1usize].taps == 2usize, 22)
    push(set, 0usize, .Close)
    check(pump(set) && many.is_open(set, 0usize), 23)

    // Closing the dialog gives the owner back.
    push(set, dialog, .Close)
    check(pump(set) && !many.is_open(set, dialog) && !many.blocked(set, 0usize), 30)
    tap(set, 0usize)
    check(views[0usize].taps == 3usize, 31)

    // Closing the main window closes what it owns.
    push(set, 0usize, .Close)
    check(!pump(set), 40)
    check(!many.is_open(set, 0usize) && !many.is_open(set, tool), 41)
    try io.print("ui multiwindow ok\n")
    ret ok
}
