// `e.ui.app` (D802): the scheduling primitive over the whole chain. `init` opens the
// device, the window, the renderer, the widget runtime and the input queue, and
// keeps the application's builder; `step` waits up to the timeout for input, drains
// it into dispatch, and when a frame is due -- the first step, an event delivered,
// an element invalidated, a resize -- resets the frame arena, builds the tree
// through the builder, reconciles it under the window's logical size, renders it
// into the window's target at the host's scale and shows it. `run` repeats `step`;
// `stop` ends it.
//
// The builder is generic over its context and the app is not: `init[Ctx]` keeps
// the context erased to `*void` and the build function's bits behind a pun a
// per-`Ctx` trampoline reads back, since a function value has no cast.
// ponytail: one window per app; `frame_arena_bytes` is taken whole from the
// application arena at `init`.

use e.gpu
use e.io
use e.str
use e.mem
use e.os
use e.os.shell
use e.time
use e.gfx.geometry
use e.gfx.gpuraster
use e.gfx.scene
use e.ui.accessibility
use e.ui.input
use e.ui.layout as ui_layout
use e.ui.widget
use e.ui.window

type App = struct { state: *void }
type Builder[Ctx: type] = struct { ctx: *Ctx, build: fn(*Ctx, *widget.BuildContext) -> (widget.Node, err) }
type Options = struct {
    window: window.Options,
    widget_limits: widget.Limits,
    frame_arena_bytes: usize,
    // Raw host records that may wait for this App while another App is polling.
    // A full queue applies shared-stream backpressure until this App steps.
    event_capacity: usize,
    backend: gpu.Backend,
}
error Closed
error Failed

type Pun[Ctx: type] = union { typed: fn(*Ctx, *widget.BuildContext) -> (widget.Node, err), bits: usize }
type State = struct {
    arena: *mem.Arena,
    device: *gpu.Device,
    win: window.Window,
    renderer: scene.Renderer,
    runtime: widget.Runtime,
    events: input.Queue,
    frame_storage: []u8,
    ctx: *void,
    build_bits: usize,
    trampoline: fn(*void, usize, *widget.BuildContext) -> (widget.Node, err),
    frame_due: bool,
    echo: bool,
    // (D1334) The pointer cursor set on the window, as widget.cursor_of counts.
    cursor_shown: u8,
    cursor_locked: bool,
    stopped: bool,
    closed: bool,
    frames: u64,
    idle: widget.Submit,
    idle_pending: bool,
    // (D1602) The host's assistive technology has had a tree published to it.
    assisted: bool,
    // NEPER_FRAME_STATS=1: print one line per frame that changed pixels (or the first), see `report_frame`.
    stats: bool,
    stats_first: bool,
}

// The per-context trampoline: the erased context and the build function's bits
// become the typed call.
fn call_builder[Ctx: type](ctx: *void, bits: usize, build_context: *widget.BuildContext) -> (widget.Node, err) {
    var pun: Pun[Ctx] = zero
    pun.bits = bits
    let (node, build_error) = pun.typed(mem.cast[*Ctx](ctx), build_context)
    ret (node, build_error)
}

fn init[Ctx: type](a: *mem.Arena, options: Options, builder: Builder[Ctx]) -> (App, err) {
    if options.frame_arena_bytes < 65536usize || options.event_capacity == 0usize { ret (zero, Failed) }
    let (device, open_error) = gpu.open_preferred(a, options.backend)
    if open_error != ok { ret (zero, Failed) }
    let (queue, queue_error) = gpu.queue(device)
    if queue_error != ok {
        let abandoned = gpu.close(device)
        ret (zero, Failed)
    }
    // The window opens its target on the renderer's queue: a frame can only be presented through the queue
    // it was acquired from, and a second queue on the same device made the app fail at startup.
    let (win, window_error) = window.open(a, device, queue, options.window)
    if window_error != ok {
        let abandoned = gpu.close(device)
        ret (zero, Failed)
    }
    var opened = win
    let (renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 256u32)
    if renderer_error != ok { ret (zero, Failed) }
    // NEPER_RASTER=gpu or check (D5929): the tile rasteriser draws the frames on a Vulkan device; a device whose self-test fails, or
    // any other backend, keeps the CPU rasteriser. check draws every frame both ways and prints the difference.
    if options.backend == .Vulkan {
        let (raster_mode, raster_error) = os.env(a, "NEPER_RASTER")
        if raster_error == ok && (str.eq(raster_mode, "gpu") || str.eq(raster_mode, "check")) {
            var raster_target = renderer
            let (raster_context, raster_install_error) = gpuraster.install(&raster_target, a, queue, 256usize, str.eq(raster_mode, "check"))
            if s_stats_requested(a) {
                var verdict = "raster: install failed, the CPU draws\n"
                if raster_install_error == ok { verdict = "raster: gpu installed\n" }
                if raster_install_error == gpuraster.Refused { verdict = "raster: refused by its self-test, the CPU draws\n" }
                let said = io.print(verdict)
            }
        }
    }
    let (states, states_error) = mem.alloc[State](a, 1usize)
    if states_error != ok { ret (zero, Failed) }
    var s: State = zero
    s.arena = a
    let (stats_text, stats_error) = os.env(a, "NEPER_FRAME_STATS")
    s.stats = stats_error == ok && stats_text.len > 0usize
    s.device = device
    s.win = opened
    s.renderer = renderer
    let (runtime, runtime_error) = widget.runtime(a, &states[0usize].renderer, options.widget_limits)
    if runtime_error != ok { ret (zero, Failed) }
    s.runtime = runtime
    let (frame_storage, storage_error) = mem.alloc[u8](a, options.frame_arena_bytes)
    if storage_error != ok { ret (zero, Failed) }
    s.frame_storage = frame_storage
    // Bind input after the remaining fallible allocation: a failed init must not
    // leave an uncloseable owner registered in the process-wide event router.
    let (events, events_error) = input.queue_for(a, opened.id, options.event_capacity)
    if events_error != ok { ret (zero, Failed) }
    s.events = events
    s.ctx = mem.cast[*void](builder.ctx)
    var pun: Pun[Ctx] = zero
    pun.typed = builder.build
    s.build_bits = pun.bits
    s.trampoline = call_builder[Ctx]
    s.frame_due = true
    states[0usize] = s
    native_resize_state = mem.cast[*void](&states[0usize])
    let resize_error = window.on_resize(opened, on_native_resize)
    ret (App { state: mem.cast[*void](&states[0usize]) }, ok)
}

var native_resize_state: *void = zero

// WM_SIZE arrives inside the Windows sizing loop, so present from the handler itself.
fn on_native_resize(w: os.Window, width: u32, height: u32) {
    if mem.address_of(native_resize_state) == 0usize { ret }
    let s = mem.cast[*State](native_resize_state)
    if s.closed { ret }
    let ignored = present_frame(s)
}

fn state_of(app: *App) -> (*State, err) {
    let s = mem.cast[*State](app.state)
    if mem.address_of(s) == 0usize || s.closed { ret (s, Closed) }
    ret (s, ok)
}

// One frame of the application: input, then a frame when one is due.
fn step(app: *App, timeout: time.Duration) -> (bool, err) {
    let (s, state_error) = state_of(app)
    if state_error != ok { ret (false, state_error) }
    if s.stopped { ret (false, ok) }
    var remaining = timeout
    var drained = 0usize
    while drained < 256usize {
        let (event, any, poll_error) = input.poll_for(&s.events, s.win.id, remaining)
        if poll_error != ok { ret (false, Failed) }
        if !any { break }
        remaining = time.Duration { nanos: 0i64 }
        drained += 1usize
        if event.tag == .Close {
            s.stopped = true
            ret (false, ok)
        }
        // The frame `present_frame` requested comes back as the next Frame event:
        // that echo is not a reason for another frame, or a CPU renderer never
        // rests; a host's own Frame (a repaint asked of the window) still is (D913).
        if event.tag == .Frame && s.echo {
            s.echo = false
            continue
        }
        if event.tag == .Resize || event.tag == .Frame { s.frame_due = true }
        let dispatch_error = widget.dispatch(&s.runtime, event)
        if dispatch_error != ok { ret (false, dispatch_error) }
        s.frame_due = true
    }
    // (D1602) What an assistive technology asked is performed, and its first look
    // at the window is answered with a frame that publishes the tree.
    if accessibility.serve(&s.runtime, s.win.id) { s.frame_due = true }
    if !s.assisted && accessibility.listening(s.win.id) { s.frame_due = true }
    if s.frame_due {
        let frame_error = present_frame(s)
        if frame_error != ok { ret (false, frame_error) }
    }
    // The step's slack, after the frame if there was one: the idle work, once.
    if s.idle_pending {
        s.idle_pending = false
        let idle_error = s.idle.invoke(s.idle.ctx)
        if idle_error != ok { ret (false, idle_error) }
    }
    ret (true, ok)
}

// NEPER_FRAME_STATS=1 (D5926): "frame N render=<ms> present=<ms> box=x0,y0,x1,y1" on stdout for the first frame and every frame
// that changed pixels, the render (rasterise + upload into the target) and the present (readback + blit, or swapchain) apart.
// Written to measure the GDI present against the swapchain and the GPU rasteriser on the same scene; costs a clock read per frame.
fn report_frame(s: *State, scratch: *mem.Arena, x0: usize, y0: usize, x1: usize, y1: usize, render_ns: i64, present_ns: i64) {
    if x1 <= x0 && y1 <= y0 && s.stats_first { ret }
    s.stats_first = true
    let (b, b_error) = str.builder(scratch, 160usize)
    if b_error != ok { ret }
    var out = b
    let e1 = str.push(&out, "frame ")
    let e2 = str.push_u64(&out, s.frames)
    let e3 = str.push(&out, " render_us=")
    let e4 = str.push_u64(&out, u64(render_ns / 1000i64))
    let e5 = str.push(&out, " present_us=")
    let e6 = str.push_u64(&out, u64(present_ns / 1000i64))
    let e7 = str.push(&out, " box=")
    let e8 = str.push_u64(&out, u64(x0))
    let e9 = str.push(&out, ",")
    let e10 = str.push_u64(&out, u64(y0))
    let e11 = str.push(&out, ",")
    let e12 = str.push_u64(&out, u64(x1))
    let e13 = str.push(&out, ",")
    let e14 = str.push_u64(&out, u64(y1))
    let e15 = str.push(&out, "\n")
    let printed = io.print(str.done(&out))
}

fn force_cursor(shape: window.Cursor) {
    if mem.address_of(native_resize_state) == 0usize { ret }
    let s = mem.cast[*State](native_resize_state)
    let result = window.cursor(&s.win, shape)
    if result == ok {
        s.cursor_locked = true
    }
}

fn present_frame(s: *State) -> err {
    let (metrics, metrics_error) = window.metrics(&s.win)
    if metrics_error != ok { ret Failed }
    // A minimised window has a 0 x 0 client: the build under zero constraints fails (widget.InvalidTree) and ended the program (SLUST,
    // observed on minimise). Nothing is drawn until the restore's resize event makes a frame due again.
    if metrics.framebuffer_width == 0u32 || metrics.framebuffer_height == 0u32 {
        s.frame_due = false
        ret ok
    }
    let (now, clock_error) = time.monotonic()
    if clock_error != ok { ret Failed }
    widget.begin_frame(&s.runtime, now)
    var frame = mem.arena_from(s.frame_storage)
    if metrics.scale > 0.0 { widget.set_snap(&s.runtime, 1.0 / metrics.scale) }
    let (root, has_root) = widget.root_of(&s.runtime)
    var build_context = widget.BuildContext { runtime: &s.runtime, element: root, frame: s.frames }
    let (tree, build_error) = s.trampoline(s.ctx, s.build_bits, &build_context)
    if build_error != ok { ret build_error }
    let limits = ui_layout.Constraints { min_width: 0.0, max_width: metrics.logical_size.width, min_height: 0.0, max_height: metrics.logical_size.height }
    let (compiled, reconcile_error) = widget.reconcile(&s.runtime, &frame, tree, limits)
    if reconcile_error != ok { ret reconcile_error }
    // (D1602) The tree for the host's assistive technology, once it has asked; a
    // tree that does not fit the frame is not published, and the frame goes on.
    if accessibility.listening(s.win.id) {
        s.assisted = true
        let presented = accessibility.present(&frame, &s.runtime, s.win.id)
    }
    // (D1334) The pointer cursor the frame asked for, set when it changes.
    let wanted = widget.cursor_of(&s.runtime)
    if !s.cursor_locked && wanted != s.cursor_shown {
        var shape: window.Cursor = .Arrow
        if wanted == 1u8 { shape = .Text }
        if wanted == 2u8 { shape = .Hand }
        if wanted == 3u8 { shape = .Crosshair }
        if wanted == 4u8 { shape = .ResizeHorizontal }
        if wanted == 5u8 { shape = .ResizeVertical }
        if window.cursor(&s.win, shape) == ok { s.cursor_shown = wanted }
    }
    let (canvas, canvas_error) = window.draw_target(&s.win)
    if canvas_error != ok { ret Failed }
    let (render_start, render_start_error) = time.monotonic()
    let render_error = scene.render_scaled(&s.renderer, compiled, canvas, metrics.logical_size, metrics.scale)
    let (render_end, render_end_error) = time.monotonic()
    if render_error != ok { ret render_error }
    // (D5905) A presenter uploads only what the renderer changed.
    let (x0, y0, x1, y1) = scene.changed_box(&s.renderer)
    if window.report_changed(&s.win, window.Changed { x0: u32(x0), y0: u32(y0), x1: u32(x1), y1: u32(y1) }) != ok { ret Failed }
    if window.request_frame(&s.win) != ok { ret Failed }
    if s.stats {
        let (present_end, present_end_error) = time.monotonic()
        report_frame(s, &frame, x0, y0, x1, y1, render_end.nanos - render_start.nanos, present_end.nanos - render_end.nanos)
    }
    s.frames += 1u64
    s.frame_due = widget.animation_frame_requested(&s.runtime)
    s.echo = true
    ret ok
}

fn run(app: *App) -> err {
    while true {
        let (more, step_error) = step(app, time.millis(16i64))
        if step_error != ok { ret step_error }
        if !more { ret ok }
    }
    ret ok
}

fn stop(app: *App) {
    let (s, state_error) = state_of(app)
    if state_error != ok { ret }
    s.stopped = true
}

fn close(app: *App) -> err {
    let (s, state_error) = state_of(app)
    if state_error != ok { ret state_error }
    input.forget(s.win.id)
    let events_closed = input.close(&s.events)
    let runtime_closed = widget.close(&s.runtime)
    let renderer_closed = scene.close(&s.renderer)
    let window_closed = window.close(&s.win)
    let device_closed = gpu.close(s.device)
    s.closed = true
    ret ok
}

// The frames presented so far, for a test that steps by hand.
fn frames_of(app: *const App) -> u64 {
    let s = mem.cast[*State](app.state)
    if mem.address_of(s) == 0usize { ret 0u64 }
    ret s.frames
}

// ---------------------------------------------------------------- tray (D886)
//
// The system tray (widget plan P4-01) as a typed controller over `e.os.shell`: a
// `Tray` is the caller's icon, tooltip, badge and command menu under one id, and
// `tray_poll` turns the shell's activations into the caller's -- a context
// activation with a menu attached becomes the shell's popup menu at the pointer,
// and its choice a `.Command` with the item's id. The badge is composed into the
// icon here, since the shell has no badge of its own: a filled disc in the top
// right corner while the count is not zero, (D1392) carrying the count 1 to 9
// (a "+" past that) in white from a 3 by 5 pixel figure scaled to the disc, so no
// font face is needed. Every call answers
// `shell.Unsupported` where the host has no tray, and `tray_supported` says so
// before one is opened.

type Tray = struct { id: u32, width: u32, height: u32, source: []const u32, composed: []u32, tooltip: str, badge: u32, menu: []const shell.MenuItem, open: bool }
type TrayActivationKind = enum u8 { Select, Open, Command, Dismissed, NoticeSelect, NoticeDismiss }
type TrayActivation = struct { kind: TrayActivationKind, command: u32, x: i32, y: i32 }

const BADGE_COLOUR: u32 = 4293281869u32

fn tray_supported() -> bool {
    ret shell.capabilities().tray
}

fn composed_icon(t: *const Tray) -> shell.Icon {
    ret shell.Icon { width: t.width, height: t.height, pixels: t.composed[0usize..t.composed.len] }
}

// The source pixels, and the badge over them when the count is not zero: a disc
// of a quarter of the shorter side, its centre a radius in from the top right.
fn compose(t: *Tray) {
    let count = usize(t.width) * usize(t.height)
    var at = 0usize
    while at < count {
        t.composed[at] = t.source[at]
        at += 1usize
    }
    if t.badge == 0u32 { ret }
    var side = t.width
    if t.height < side { side = t.height }
    let radius = i32(side / 4u32)
    if radius == 0i32 { ret }
    let centre_x = i32(t.width) - radius
    let centre_y = radius
    var y = 0i32
    while y < i32(t.height) {
        var x = 0i32
        while x < i32(t.width) {
            let dx = x - centre_x
            let dy = y - centre_y
            if dx * dx + dy * dy <= radius * radius { t.composed[usize(y) * usize(t.width) + usize(x)] = BADGE_COLOUR }
            x += 1i32
        }
        y += 1i32
    }
    // (D1392) The count's figure, centred in the disc: a pixel for each set bit of
    // its five rows of three, `scale` wide.
    var scale = radius / 4i32
    if scale < 1i32 { scale = 1i32 }
    let figure = badge_figure(t.badge)
    let left = centre_x - (3i32 * scale) / 2i32
    let top = centre_y - (5i32 * scale) / 2i32
    var fy = 0i32
    while fy < 5i32 * scale {
        var fx = 0i32
        while fx < 3i32 * scale {
            let bit = 14u32 - u32((fy / scale) * 3i32 + fx / scale)
            let px = left + fx
            let py = top + fy
            if (figure >> bit) & 1u32 == 1u32 && px >= 0i32 && py >= 0i32 && px < i32(t.width) && py < i32(t.height) { t.composed[usize(py) * usize(t.width) + usize(px)] = 4294967295u32 }
            fx += 1i32
        }
        fy += 1i32
    }
}

// (D1392) A badge count's 3 by 5 figure, fifteen bits read row by row from the
// top left: the digits 1 to 9, and "+" for ten or more.
fn badge_figure(count: u32) -> u32 {
    if count == 1u32 { ret 11415u32 }
    if count == 2u32 { ret 29671u32 }
    if count == 3u32 { ret 29647u32 }
    if count == 4u32 { ret 23497u32 }
    if count == 5u32 { ret 31183u32 }
    if count == 6u32 { ret 31215u32 }
    if count == 7u32 { ret 29257u32 }
    if count == 8u32 { ret 31727u32 }
    if count == 9u32 { ret 31695u32 }
    ret 1488u32
}

fn tray_open(a: *mem.Arena, id: u32, icon: shell.Icon, tooltip: str) -> (Tray, err) {
    var t: Tray = zero
    if !tray_supported() { ret (t, shell.Unsupported) }
    if icon.width == 0u32 || icon.height == 0u32 || icon.pixels.len < usize(icon.width) * usize(icon.height) { ret (t, shell.Invalid) }
    let (composed, allocation_error) = mem.alloc[u32](a, usize(icon.width) * usize(icon.height))
    if allocation_error != ok { ret (t, allocation_error) }
    t.id = id
    t.width = icon.width
    t.height = icon.height
    t.source = icon.pixels
    t.composed = composed
    t.tooltip = tooltip
    compose(&t)
    let added = shell.tray_add(a, id, composed_icon(&t), tooltip)
    if added != ok { ret (t, added) }
    t.open = true
    ret (t, ok)
}

fn tray_push(a: *mem.Arena, t: *Tray) -> err {
    if !t.open { ret shell.NotFound }
    compose(t)
    ret shell.tray_update(a, t.id, composed_icon(t), t.tooltip)
}

// A new icon has to be the size the tray was opened with, since the composed
// pixels are allocated once.
fn tray_set_icon(a: *mem.Arena, t: *Tray, icon: shell.Icon) -> err {
    if icon.width != t.width || icon.height != t.height || icon.pixels.len < usize(icon.width) * usize(icon.height) { ret shell.Invalid }
    t.source = icon.pixels
    ret tray_push(a, t)
}

fn tray_set_tooltip(a: *mem.Arena, t: *Tray, tooltip: str) -> err {
    t.tooltip = tooltip
    ret tray_push(a, t)
}

fn tray_set_badge(a: *mem.Arena, t: *Tray, count: u32) -> err {
    t.badge = count
    ret tray_push(a, t)
}

// The menu the next context activation shows; the items are the caller's and
// have to outlive the tray. An empty menu means a context activation is reported
// as such and nothing is shown.
fn tray_set_menu(t: *Tray, items: []const shell.MenuItem) {
    t.menu = items
}

// The oldest activation of this tray, with a context activation resolved through
// the menu when one is attached: `.Command` names the chosen item, `.Dismissed`
// a menu closed without a choice. Activations of other trays are left in the queue's
// order and dropped, since a tray is the whole of its id.
fn tray_poll(a: *mem.Arena, t: *Tray) -> (TrayActivation, bool, err) {
    var none: TrayActivation = zero
    if !t.open { ret (none, false, shell.NotFound) }
    while true {
        let (event, any) = shell.tray_poll()
        if !any { ret (none, false, ok) }
        if event.id != t.id { continue }
        var reported: TrayActivation = zero
        reported.x = event.x
        reported.y = event.y
        if event.kind == .Select {
            reported.kind = .Select
            ret (reported, true, ok)
        }
        if event.kind == .Open {
            reported.kind = .Open
            ret (reported, true, ok)
        }
        if event.kind == .NoticeSelect {
            reported.kind = .NoticeSelect
            ret (reported, true, ok)
        }
        if event.kind == .NoticeDismiss {
            reported.kind = .NoticeDismiss
            ret (reported, true, ok)
        }
        if t.menu.len == 0usize {
            reported.kind = .Dismissed
            ret (reported, true, ok)
        }
        let (chosen, has_chosen, menu_error) = shell.popup_menu(a, t.menu, event.x, event.y)
        if menu_error != ok { ret (none, false, menu_error) }
        reported.kind = .Dismissed
        if has_chosen {
            reported.kind = .Command
            reported.command = chosen
        }
        ret (reported, true, ok)
    }
    ret (none, false, ok)
}

fn tray_close(a: *mem.Arena, t: *Tray) -> err {
    if !t.open { ret shell.NotFound }
    t.open = false
    ret shell.tray_remove(a, t.id)
}

// ------------------------------------------------- taskbar and jump list (D887)
//
// Widget plan P4-02, three thin controllers over `e.os.shell` for the app's own
// window: the taskbar button's progress and overlay, and the jump list's tasks.
// Each answers `shell.Unsupported` where the host has no taskbar or jump list,
// which `taskbar_supported` and `jump_list_supported` say first.

fn taskbar_supported() -> bool {
    ret shell.capabilities().taskbar
}

fn jump_list_supported() -> bool {
    ret shell.capabilities().jump_list
}

fn host_window(app: *App) -> (os.Window, err) {
    let (s, state_error) = state_of(app)
    if state_error != ok { ret (zero, state_error) }
    let (handle, host_error) = window.host_window(&s.win)
    if host_error != ok { ret (zero, Failed) }
    ret (handle, ok)
}

fn taskbar_progress(a: *mem.Arena, app: *App, state: shell.ProgressState, completed: u64, total: u64) -> err {
    let (handle, handle_error) = host_window(app)
    if handle_error != ok { ret handle_error }
    ret shell.taskbar_progress(a, handle, state, completed, total)
}

// An icon of no width clears the overlay.
fn taskbar_overlay(a: *mem.Arena, app: *App, icon: shell.Icon, description: str) -> err {
    let (handle, handle_error) = host_window(app)
    if handle_error != ok { ret handle_error }
    ret shell.taskbar_overlay(a, handle, icon, description)
}

// The application's jump list tasks, replaced whole; `jump_list_clear` removes it.
fn jump_list(a: *mem.Arena, tasks: []const shell.JumpTask) -> err {
    ret shell.jump_list(a, tasks)
}

fn jump_list_clear(a: *mem.Arena) -> err {
    ret shell.jump_list_clear(a)
}

// ---------------------------------------------- shell file operations (D888)
//
// Widget plan P4-09: the host shell's open verb, file-manager reveal and
// recoverable deletion, delegated as they are. Each is the shell's answer --
// `shell.Invalid` for an empty argument, `shell.NotFound` for a missing item,
// `shell.Unsupported` where the host has no such verb -- and `shell_capabilities`
// says beforehand which verbs this host has.

fn shell_capabilities() -> shell.Capabilities {
    ret shell.capabilities()
}

fn open_uri(a: *mem.Arena, uri: str) -> err {
    ret shell.open_uri(a, uri)
}

fn reveal_in_file_manager(a: *mem.Arena, path: str) -> err {
    ret shell.reveal(a, path)
}

fn move_to_trash(a: *mem.Arena, path: str) -> err {
    ret shell.trash(a, path)
}

// ------------------------------------------------------- notifications (D889)
//
// Widget plan P4-03 over `e.os.shell`'s notices: a `Notification` published on
// the app's tray item (the shell's balloon on Windows; the desktop's daemon on
// Linux, where the tray is not consulted), updated in place by its id and
// removed where the host can. Its activation and dismissal come back through
// `tray_poll` as `.NoticeSelect` and `.NoticeDismiss`. Buttons on a notice are
// what neither host offers this way, so `notification_actions_supported` is
// false and the record says so before a caller designs for them; the permission
// is the host's answer, asked before the first notice.

type Notification = struct { title: str, body: str, silent: bool }

fn notification_permission(a: *mem.Arena) -> shell.NoticePermission {
    ret shell.notice_permission(a)
}

fn notification_supported() -> bool {
    ret shell.capabilities().notices
}

fn notification_actions_supported() -> bool {
    ret shell.capabilities().notice_actions
}

fn notify(a: *mem.Arena, t: *const Tray, n: Notification) -> (u32, err) {
    let (id, publish_error) = shell.notice_publish(a, t.id, n.title, n.body, n.silent)
    ret (id, publish_error)
}

fn notification_update(a: *mem.Arena, t: *const Tray, notice_id: u32, n: Notification) -> err {
    ret shell.notice_update(a, t.id, notice_id, n.title, n.body, n.silent)
}

fn notification_remove(a: *mem.Arena, t: *const Tray, notice_id: u32) -> err {
    ret shell.notice_remove(a, t.id, notice_id)
}

// -------------------------------------------------- typed data exchange (D891)
//
// Widget plan P4-04: one typed model over `e.os.shell`'s representations. A
// `ContentType` is a kind and, for bytes, the MIME name the other side registers
// the same way; its name is the MIME name the kind maps to, and `content_type_of`
// reads one back. A `DataOffer` is the types on offer and a `DataProvider` that
// produces each representation when a hand-off asks -- the clipboard write or
// the drag start, not the offer's construction -- so a large representation is
// built only for a receiver that takes it. `offer_of` is the eager case: an
// offer over representations already in hand. The representation itself is
// `shell.Content`; there is no second type for it.

type ContentType = struct { kind: shell.ContentKind, mime: str }
type DataProvider = struct { ctx: *void, provide: fn(*void, *mem.Arena, ContentType, *shell.Content) -> err }
type DataOffer = struct { types: []const ContentType, provider: DataProvider }
type Held = struct { items: []const shell.Content }

fn content_type_name(t: ContentType) -> str {
    if t.kind == .Text { ret "text/plain;charset=utf-8" }
    if t.kind == .Files { ret "text/uri-list" }
    if t.kind == .Image { ret "image/bmp" }
    ret t.mime
}

fn same_text(a: str, b: str) -> bool {
    if a.len != b.len { ret false }
    var i = 0usize
    while i < a.len {
        if a[i] != b[i] { ret false }
        i += 1usize
    }
    ret true
}

// The type a MIME name means here; any other name is bytes under that name.
fn content_type_of(name: str) -> ContentType {
    if same_text(name, "text/plain;charset=utf-8") || same_text(name, "text/plain") { ret ContentType { kind: .Text, mime: "" } }
    if same_text(name, "text/uri-list") { ret ContentType { kind: .Files, mime: "" } }
    if same_text(name, "image/bmp") { ret ContentType { kind: .Image, mime: "" } }
    ret ContentType { kind: .Bytes, mime: name }
}

fn content_type_of_content(c: shell.Content) -> ContentType {
    ret ContentType { kind: c.kind, mime: c.mime }
}

fn same_type(x: ContentType, y: ContentType) -> bool {
    if x.kind != y.kind { ret false }
    if x.kind != .Bytes { ret true }
    ret same_text(x.mime, y.mime)
}

// Every representation on offer, produced now, in the offer's order.
fn offer_materialize(a: *mem.Arena, offer: DataOffer) -> ([]shell.Content, err) {
    var nothing: []shell.Content = zero
    if offer.types.len == 0usize { ret (nothing, shell.Invalid) }
    let (items, allocation_error) = mem.alloc[shell.Content](a, offer.types.len)
    if allocation_error != ok { ret (nothing, allocation_error) }
    var at = 0usize
    while at < offer.types.len {
        var produced: shell.Content = zero
        let provide_error = offer.provider.provide(offer.provider.ctx, a, offer.types[at], &produced)
        if provide_error != ok { ret (nothing, provide_error) }
        if !same_type(content_type_of_content(produced), offer.types[at]) { ret (nothing, shell.Invalid) }
        items[at] = produced
        at += 1usize
    }
    ret (items[0usize..offer.types.len], ok)
}

fn provide_held(ctx: *void, a: *mem.Arena, t: ContentType, out: *shell.Content) -> err {
    let held = mem.cast[*Held](ctx)
    var at = 0usize
    while at < held.items.len {
        if same_type(content_type_of_content(held.items[at]), t) {
            *out = held.items[at]
            ret ok
        }
        at += 1usize
    }
    ret shell.NotFound
}

// An offer over representations in hand; the slice has to outlive the offer.
fn offer_of(a: *mem.Arena, items: []const shell.Content) -> (DataOffer, err) {
    var nothing: DataOffer = zero
    if items.len == 0usize { ret (nothing, shell.Invalid) }
    let (types, types_error) = mem.alloc[ContentType](a, items.len)
    if types_error != ok { ret (nothing, types_error) }
    let (holders, holder_error) = mem.alloc[Held](a, 1usize)
    if holder_error != ok { ret (nothing, holder_error) }
    var at = 0usize
    while at < items.len {
        types[at] = content_type_of_content(items[at])
        at += 1usize
    }
    holders[0usize] = Held { items: items }
    ret (DataOffer { types: types[0usize..items.len], provider: DataProvider { ctx: mem.cast[*void](&holders[0usize]), provide: provide_held } }, ok)
}

// ---------------------------------------- cross-application drag and drop (D892)
//
// Widget plan P4-05 over `e.os.shell`: a drag from this program offers a
// `DataOffer`, materialised at the start (the shell copies each block only when
// the receiver asks for it) and blocks until the receiver copies, moves or the
// drag is cancelled -- the `DragOperation` the caller allowed and the result it
// got; a drop target is the app's own window, with the drops copied into the
// caller's storage arena and taken in order by `drop_take`; a `PromisedFile`
// is a representation the receiver writes out itself, its name and its
// contents, which Explorer takes as a file. Both sides say `shell.Unsupported`
// where the host has neither, and the two predicates say so first.

type DragOperation = struct { allow_move: bool }

fn drag_source_supported() -> bool {
    ret shell.capabilities().drag_source
}

fn drop_target_supported() -> bool {
    ret shell.capabilities().drop_target
}

// The drag, from a pointer-down of the caller's; the answer is what the receiver did.
fn drag_offer(a: *mem.Arena, offer: DataOffer, operation: DragOperation) -> (shell.DragResult, err) {
    let (items, materialize_error) = offer_materialize(a, offer)
    if materialize_error != ok { ret (.Cancelled, materialize_error) }
    let (result, drag_error) = shell.drag_start(a, items, operation.allow_move)
    ret (result, drag_error)
}

fn drop_target_open(a: *mem.Arena, app: *App, storage: *mem.Arena) -> err {
    let (handle, handle_error) = host_window(app)
    if handle_error != ok { ret handle_error }
    ret shell.drop_target_register(a, handle, storage)
}

fn drop_target_close(a: *mem.Arena, app: *App) -> err {
    let (handle, handle_error) = host_window(app)
    if handle_error != ok { ret handle_error }
    ret shell.drop_target_unregister(a, handle)
}

fn drop_take() -> (shell.Drop, bool) {
    let (landed, any) = shell.drop_poll()
    ret (landed, any)
}

// A file the receiver will write: its name and its contents, as one representation.
fn promised_file(name: str, contents: []const u8) -> shell.Content {
    ret shell.Content { kind: .Promise, mime: "", text: name, paths: zero, image: zero, bytes: contents }
}

// ------------------------------------------- system clipboard and sharing (D893)
//
// Widget plan P4-06. The clipboard takes a `DataOffer` -- materialised at the
// write, one representation each -- and gives one representation back by its
// type; `clipboard_holds` asks without reading. A `ClipboardMonitor` is the
// shell's change counter remembered, and `clipboard_changed` compares it, so a
// program learns of a change without reading anyone's clipboard unasked.
// Sharing -- the share sheet and being a share target -- is a WinRT flow on
// Windows and a portal on Linux, neither of which this library speaks, so both
// are `shell.Unsupported` and the predicates say so first.

type ClipboardMonitor = struct { sequence: u32 }

fn clipboard_supported() -> bool {
    ret shell.capabilities().clipboard_text
}

fn clipboard_offer(a: *mem.Arena, offer: DataOffer) -> err {
    let (items, materialize_error) = offer_materialize(a, offer)
    if materialize_error != ok { ret materialize_error }
    ret shell.clipboard_write(a, items)
}

fn clipboard_holds(a: *mem.Arena, t: ContentType) -> bool {
    ret shell.clipboard_has(a, t.kind, t.mime)
}

fn clipboard_take(a: *mem.Arena, t: ContentType) -> (shell.Content, err) {
    let (item, read_error) = shell.clipboard_read(a, t.kind, t.mime)
    ret (item, read_error)
}

fn clipboard_monitor() -> ClipboardMonitor {
    ret ClipboardMonitor { sequence: shell.clipboard_sequence() }
}

// Whether the clipboard changed since the last ask; the monitor moves with it.
fn clipboard_changed(m: *ClipboardMonitor) -> bool {
    let now = shell.clipboard_sequence()
    if now == m.sequence { ret false }
    m.sequence = now
    ret true
}

fn share_supported() -> bool {
    ret false
}

fn share_target_supported() -> bool {
    ret false
}

fn share(a: *mem.Arena, offer: DataOffer) -> err {
    if offer.types.len == 0usize { ret shell.Invalid }
    ret shell.Unsupported
}

fn share_target_take() -> (shell.Drop, bool) {
    var none: shell.Drop = zero
    ret (none, false)
}

// --------------------------------------------- file and document access (D895)
//
// Widget plan P4-07 over `e.os.shell`'s dialogs: the native open, save and
// folder dialogs over the app's window (or none), each answering a
// `DocumentGrant`. On the desktop hosts a grant is the path itself -- nothing
// sandboxes them -- and it is a type of its own so that a sandboxed host can
// carry its bookmark in it later without the callers changing. The recent list
// takes a grant. Every dialog is `shell.Cancelled` when the user closes it
// without a choice and `shell.Unsupported` where the host has none, which the
// predicates say first.

type DocumentGrant = struct { path: str }
type FileDialogOptions = struct { title: str, filters: []const shell.FileFilter, initial: str, default_extension: str, folder: str }

fn file_dialogs_supported() -> bool {
    ret shell.capabilities().file_dialogs
}

fn recent_documents_supported() -> bool {
    ret shell.capabilities().recent_documents
}

fn grant_of(path: str) -> DocumentGrant {
    ret DocumentGrant { path: path }
}

fn grant_path(g: DocumentGrant) -> str {
    ret g.path
}

fn owner_window(owner: *App) -> (os.Window, err) {
    var none: os.Window = zero
    if mem.address_of(owner) == 0usize { ret (none, ok) }
    let (handle, handle_error) = host_window(owner)
    ret (handle, handle_error)
}

fn show_dialog(a: *mem.Arena, owner: *App, kind: shell.DialogKind, options: FileDialogOptions, multiple: bool) -> ([]const str, err) {
    var nothing: []const str = zero
    let (window_handle, owner_error) = owner_window(owner)
    if owner_error != ok { ret (nothing, owner_error) }
    let dialog = shell.FileDialog { kind: kind, title: options.title, filters: options.filters, multiple: multiple, initial: options.initial, default_extension: options.default_extension, folder: options.folder }
    let (paths, dialog_error) = shell.file_dialog(a, window_handle, dialog)
    ret (paths, dialog_error)
}

fn grants_of(a: *mem.Arena, paths: []const str) -> ([]DocumentGrant, err) {
    var nothing: []DocumentGrant = zero
    let (grants, allocation_error) = mem.alloc[DocumentGrant](a, paths.len)
    if allocation_error != ok { ret (nothing, allocation_error) }
    var at = 0usize
    while at < paths.len {
        grants[at] = DocumentGrant { path: paths[at] }
        at += 1usize
    }
    ret (grants[0usize..paths.len], ok)
}

// The open dialog: one grant, or every chosen one when `multiple`.
fn open_file(a: *mem.Arena, owner: *App, options: FileDialogOptions, multiple: bool) -> ([]DocumentGrant, err) {
    var nothing: []DocumentGrant = zero
    let (paths, dialog_error) = show_dialog(a, owner, .Open, options, multiple)
    if dialog_error != ok { ret (nothing, dialog_error) }
    let (grants, grants_error) = grants_of(a, paths)
    ret (grants, grants_error)
}

fn save_file(a: *mem.Arena, owner: *App, options: FileDialogOptions) -> (DocumentGrant, err) {
    var nothing: DocumentGrant = zero
    let (paths, dialog_error) = show_dialog(a, owner, .Save, options, false)
    if dialog_error != ok { ret (nothing, dialog_error) }
    if paths.len != 1usize { ret (nothing, shell.Failed) }
    ret (DocumentGrant { path: paths[0usize] }, ok)
}

fn pick_folder(a: *mem.Arena, owner: *App, options: FileDialogOptions) -> (DocumentGrant, err) {
    var nothing: DocumentGrant = zero
    let (paths, dialog_error) = show_dialog(a, owner, .Folder, options, false)
    if dialog_error != ok { ret (nothing, dialog_error) }
    if paths.len != 1usize { ret (nothing, shell.Failed) }
    ret (DocumentGrant { path: paths[0usize] }, ok)
}

fn recent_add(a: *mem.Arena, g: DocumentGrant) -> err {
    ret shell.recent_add(a, g.path)
}

// --------------------------------------------- activation and associations (D897)
//
// Widget plan P4-08 over `e.os.shell`: what the command line means as an
// `Activation`, file and protocol associations registered for this user and
// removed again, the program started at login or not, and a single instance --
// the first under an id receives the later ones' arguments through
// `activation_poll`, a later one hands its own over and is told to exit.
// Declarative package registration is a packaging matter this library does
// not have; the runtime routing is here. The predicates say what the host has.

fn activation(a: *mem.Arena, args: []const str) -> shell.Activation {
    ret shell.activation_of(a, args)
}

fn associations_supported() -> bool {
    ret shell.capabilities().associations
}

fn startup_supported() -> bool {
    ret shell.capabilities().startup
}

fn single_instance_supported() -> bool {
    ret shell.capabilities().single_instance
}

fn register_file_type(a: *mem.Arena, extension: str, program_id: str, description: str) -> err {
    ret shell.associate_file(a, extension, program_id, description)
}

fn unregister_file_type(a: *mem.Arena, extension: str, program_id: str) -> err {
    ret shell.dissociate_file(a, extension, program_id)
}

fn register_protocol(a: *mem.Arena, scheme: str, description: str) -> err {
    ret shell.associate_protocol(a, scheme, description)
}

fn unregister_protocol(a: *mem.Arena, scheme: str) -> err {
    ret shell.dissociate_protocol(a, scheme)
}

fn startup_registration(a: *mem.Arena, id: str, enabled: bool) -> err {
    ret shell.startup_set(a, id, enabled)
}

fn startup_registered(a: *mem.Arena, id: str) -> (bool, err) {
    let (enabled, query_error) = shell.startup_enabled(a, id)
    ret (enabled, query_error)
}

fn single_instance(a: *mem.Arena, id: str, args: []const str, storage: *mem.Arena) -> (bool, err) {
    let (first, instance_error) = shell.single_instance(a, id, args, storage)
    ret (first, instance_error)
}

fn activation_poll() -> (shell.Activation, bool) {
    let (received, any) = shell.activation_poll()
    ret (received, any)
}

// ------------------------------------------- global input and lifecycle (D899)
//
// Widget plan P4-10 over `e.os.shell`: a `GlobalShortcutSession` holds the
// shortcuts registered for the whole desktop under the caller's ids and drains
// their presses; the background permission is the host's answer; a login item
// is D897's startup registration under another name, since that is what a login
// item is on both hosts; a `PowerInhibitor` keeps the system (and the display,
// when asked) awake until released; the session's shutdown, suspend and resume
// come through `lifecycle_poll`; and session restore is the host relaunching
// the program with the arguments it registered, which `activation` then reads.
// The predicates say what the host has; the rest is `shell.Unsupported`.

type GlobalShortcutSession = struct { registered: u32 }
type PowerInhibitor = struct { held: bool }

fn global_shortcuts_supported() -> bool {
    ret shell.capabilities().hotkeys
}

fn power_inhibit_supported() -> bool {
    ret shell.capabilities().power_inhibit
}

fn lifecycle_events_supported() -> bool {
    ret shell.capabilities().lifecycle_events
}

fn session_restore_supported() -> bool {
    ret shell.capabilities().restart
}

fn global_shortcut_session() -> GlobalShortcutSession {
    ret GlobalShortcutSession { registered: 0u32 }
}

fn global_shortcut_add(a: *mem.Arena, session: *GlobalShortcutSession, id: u32, key: shell.Hotkey) -> err {
    let added = shell.hotkey_register(a, id, key)
    if added != ok { ret added }
    session.registered += 1u32
    ret ok
}

fn global_shortcut_remove(a: *mem.Arena, session: *GlobalShortcutSession, id: u32) -> err {
    let removed = shell.hotkey_unregister(a, id)
    if removed != ok { ret removed }
    if session.registered != 0u32 { session.registered -= 1u32 }
    ret ok
}

// The oldest press of a registered shortcut, by its id.
fn global_shortcut_poll() -> (u32, bool) {
    let (id, any) = shell.hotkey_poll()
    ret (id, any)
}

fn background_permission(a: *mem.Arena) -> shell.Permission {
    ret shell.background_permission(a)
}

fn login_item_set(a: *mem.Arena, id: str, enabled: bool) -> err {
    ret shell.startup_set(a, id, enabled)
}

fn login_item_enabled(a: *mem.Arena, id: str) -> (bool, err) {
    let (enabled, query_error) = shell.startup_enabled(a, id)
    ret (enabled, query_error)
}

fn power_inhibitor_acquire(a: *mem.Arena, keep_display: bool) -> (PowerInhibitor, err) {
    let held = shell.power_inhibit(a, keep_display)
    if held != ok { ret (PowerInhibitor { held: false }, held) }
    ret (PowerInhibitor { held: true }, ok)
}

fn power_inhibitor_release(a: *mem.Arena, inhibitor: *PowerInhibitor) -> err {
    if !inhibitor.held { ret shell.NotFound }
    let released = shell.power_release(a)
    if released != ok { ret released }
    inhibitor.held = false
    ret ok
}

fn lifecycle_poll() -> (shell.LifecycleEvent, bool) {
    let (event, any) = shell.lifecycle_poll()
    ret (event, any)
}

// The host restarts the program with these arguments after a crash or an
// update; `activation` reads them on the way back in.
fn session_restore_register(a: *mem.Arena, arguments: str) -> err {
    ret shell.restart_register(a, arguments)
}

fn session_restore_unregister(a: *mem.Arena) -> err {
    ret shell.restart_unregister(a)
}

// ------------------------------------------------------------ printing (D901)
//
// Widget plan P4-11 over `e.os.shell`: the print dialog answers the printer the
// user chose with the range and copies, the page setup dialog the paper and
// margins, and a `PrintJob` takes pages as pixels -- the caller renders each
// page at `printer_page`'s size -- until ended or cancelled. A named printer, or
// the default, opens without a dialog, and a job with an output path prints to
// a file where the printer writes one. The predicates say what the host has.

fn printing_supported() -> bool {
    ret shell.capabilities().printing
}

fn print_dialogs_supported() -> bool {
    ret shell.capabilities().print_dialogs
}

fn print_dialog(a: *mem.Arena, owner: *App, min_page: u32, max_page: u32) -> (shell.Printer, err) {
    var nothing: shell.Printer = zero
    let (window_handle, owner_error) = owner_window(owner)
    if owner_error != ok { ret (nothing, owner_error) }
    let (printer, dialog_error) = shell.print_dialog(a, window_handle, min_page, max_page)
    ret (printer, dialog_error)
}

fn page_setup_dialog(a: *mem.Arena, owner: *App, current: shell.PageSetup) -> (shell.PageSetup, err) {
    var nothing: shell.PageSetup = zero
    let (window_handle, owner_error) = owner_window(owner)
    if owner_error != ok { ret (nothing, owner_error) }
    let (chosen, dialog_error) = shell.page_setup_dialog(a, window_handle, current)
    ret (chosen, dialog_error)
}

fn printer_open(a: *mem.Arena, name: str) -> (shell.Printer, err) {
    let (printer, open_error) = shell.printer_open(a, name)
    ret (printer, open_error)
}

fn printer_close(a: *mem.Arena, printer: shell.Printer) -> err {
    ret shell.printer_close(a, printer)
}

fn printer_page(printer: shell.Printer) -> shell.PrintPage {
    ret shell.printer_page(printer)
}

fn print_job_start(a: *mem.Arena, printer: shell.Printer, document: str, output: str) -> (shell.PrintJob, err) {
    let (job, start_error) = shell.print_job_start(a, printer, document, output)
    ret (job, start_error)
}

fn print_job_page(a: *mem.Arena, job: *shell.PrintJob, page: shell.Icon) -> err {
    ret shell.print_page(a, job, page)
}

fn print_job_end(a: *mem.Arena, job: *shell.PrintJob) -> err {
    ret shell.print_job_end(a, job)
}

fn print_job_cancel(a: *mem.Arena, job: *shell.PrintJob) -> err {
    ret shell.print_job_cancel(a, job)
}

// -------------------------------------------- hardware and security (D903)
//
// Widget plan P4-12 over `e.os.shell`: a `PermissionStatus` is the host's
// answer for a gated capability, asked before it is used and requested where
// the host has a way to change it; the camera, the microphone and the location
// are delivered as that gate -- their capture and positioning are media and
// sensor subsystems, not this one; the photo library picker is the host's
// picker of pictures; biometric authentication is what the host offers, which
// is nothing here; the credential store keeps a secret under a target name;
// screen capture answers the primary screen's pixels. The predicates say what
// the host has and the rest is `shell.Unsupported`.

fn permission_status(a: *mem.Arena, c: shell.Capability) -> shell.Permission {
    ret shell.permission_status(a, c)
}

fn permission_request(a: *mem.Arena, c: shell.Capability) -> (shell.Permission, err) {
    let (status, request_error) = shell.permission_request(a, c)
    ret (status, request_error)
}

fn camera_access(a: *mem.Arena) -> (shell.Permission, err) {
    let (status, request_error) = shell.permission_request(a, .Camera)
    ret (status, request_error)
}

fn microphone_access(a: *mem.Arena) -> (shell.Permission, err) {
    let (status, request_error) = shell.permission_request(a, .Microphone)
    ret (status, request_error)
}

fn location_access(a: *mem.Arena) -> (shell.Permission, err) {
    let (status, request_error) = shell.permission_request(a, .Location)
    ret (status, request_error)
}

fn photo_picker_supported() -> bool {
    ret shell.capabilities().photo_picker
}

fn pick_photos(a: *mem.Arena, owner: *App, multiple: bool) -> ([]DocumentGrant, err) {
    var nothing: []DocumentGrant = zero
    let (window_handle, owner_error) = owner_window(owner)
    if owner_error != ok { ret (nothing, owner_error) }
    let (paths, picker_error) = shell.photo_picker(a, window_handle, multiple)
    if picker_error != ok { ret (nothing, picker_error) }
    let (grants, grants_error) = grants_of(a, paths)
    ret (grants, grants_error)
}

fn biometrics_supported() -> bool {
    ret shell.capabilities().biometrics
}

fn biometric_verify(a: *mem.Arena, reason: str) -> (shell.Permission, err) {
    let (verdict, verify_error) = shell.biometric_verify(a, reason)
    ret (verdict, verify_error)
}

fn credentials_supported() -> bool {
    ret shell.capabilities().credentials
}

fn credential_store(a: *mem.Arena, target_name: str, user: str, secret: []const u8) -> err {
    ret shell.credential_store(a, target_name, user, secret)
}

fn credential_read(a: *mem.Arena, target_name: str) -> (shell.Credential, err) {
    let (credential, read_error) = shell.credential_read(a, target_name)
    ret (credential, read_error)
}

fn credential_delete(a: *mem.Arena, target_name: str) -> err {
    ret shell.credential_delete(a, target_name)
}

fn screen_capture_supported() -> bool {
    ret shell.capabilities().screen_capture
}

fn screen_capture(a: *mem.Arena) -> (shell.Icon, err) {
    let (screen, capture_error) = shell.screen_capture(a)
    ret (screen, capture_error)
}

// ----------------------------------------------- scheduling algorithms (D904)
//
// Debounce and throttle over the caller's clock, a frame requested outside the
// input loop, and idle work run when a step has no frame to present.

type Debounce = struct { delay: time.Duration, interval: time.Duration, due: time.Instant, last: time.Instant, pending: bool, has_last: bool }

// `triggered` arms the delay again; the answer is true once, when the delay has
// passed since the last trigger.
fn debounce(d: *Debounce, now: time.Instant, triggered: bool) -> bool {
    if triggered {
        d.pending = true
        d.due = time.Instant { nanos: now.nanos + d.delay.nanos }
    }
    if d.pending && now.nanos >= d.due.nanos {
        d.pending = false
        ret true
    }
    ret false
}

// True at most once per interval.
fn throttle(d: *Debounce, now: time.Instant) -> bool {
    if d.has_last && now.nanos - d.last.nanos < d.interval.nanos { ret false }
    d.last = now
    d.has_last = true
    ret true
}

// The next step presents a frame whether or not an event arrives.
fn request_frame(app: *App) -> err {
    let (s, state_error) = state_of(app)
    if state_error != ok { ret state_error }
    s.frame_due = true
    ret ok
}

// Work for the slack of the next step, after its frame if it presents one: run
// once, then forgotten.
fn request_idle(app: *App, work: widget.Submit) -> err {
    let (s, state_error) = state_of(app)
    if state_error != ok { ret state_error }
    s.idle = work
    s.idle_pending = true
    ret ok
}

// The window an app draws in, for the window services that take one.
fn window_of(app: *App) -> (*window.Window, err) {
    let (s, state_error) = state_of(app)
    if state_error != ok { ret (zero, state_error) }
    ret (&s.win, ok)
}

fn s_stats_requested(a: *mem.Arena) -> bool {
    let (text, text_error) = os.env(a, "NEPER_FRAME_STATS")
    ret text_error == ok && text.len > 0usize
}
