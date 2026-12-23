// MTG Studio as a window: the main window of examples/mtg with its menus and dialogs, over sample data (mtg.demo).
// Windows only, run from the repository root.
use e.mem
use e.os
use e.time
use e.ui.app
use e.ui.widget
use e.ui.window
use mtg.demo

// Windows reports 100% until the process says it draws in device pixels, which e.os only does when the first window opens.
@import("user32.dll", "SetProcessDpiAwarenessContext")
extern fn set_dpi_awareness(context: isize) -> i32

fn build(m: *demo.Model, ctx: *widget.BuildContext) -> (widget.Node, err) {
    if !m.loaded {
        let start_error = demo.start(m, ctx.runtime)
        if start_error != ok { ret (zero, start_error) }
    }
    if m.grid.app_open == 0u8 { os.exit(0i32) }
    let (node, node_error) = demo.frame(m)
    ret (node, node_error)
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (m, create_error) = demo.create(a)
    if create_error != ok { ret create_error }

    // the window is asked for in device pixels: v3's 786 x 595 at the primary screen's scale (-4 is per-monitor aware v2)
    let aware = set_dpi_awareness(0isize - 4isize)
    var scale: f32 = 1.0
    let (screens, screens_error) = window.screens(a, 8usize)
    if screens_error == ok {
        var k = 0usize
        while k < screens.len {
            if screens[k].primary { scale = screens[k].scale }
            k += 1usize
        }
    }
    let wide = u32(786.0 * scale)
    let tall = u32(595.0 * scale)

    let options = app.Options {
        window: window.Options { title: "MTG Studio", width: wide, height: tall, min_width: wide, min_height: tall, resizable: false, transparent: false, mode: .Windowed },
        widget_limits: widget.Limits { max_elements: 32768usize, max_states: 4096usize, state_bytes: 4096usize, state_classes: 16u16, max_depth: 96u16, max_commands: 524288usize },
        frame_arena_bytes: 67108864usize,
        event_capacity: 256usize,
        backend: .Cpu,
    }
    let (application, init_error) = app.init[demo.Model](a, options, app.Builder[demo.Model] { ctx: m, build: build })
    if init_error != ok { ret init_error }
    var running = application
    while true {
        let (more, step_error) = app.step(&running, time.millis(16i64))
        if step_error != ok { ret step_error }
        if !more { break }
    }
    ret app.close(&running)
}
