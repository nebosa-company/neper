// The application's dialogs as OS windows of their own, owned by the window they open over and modal to it: which are
// wanted, what each shows, and the host that opens, steps and closes them beside the main window. Windows only.
use e.mem
use e.os
use e.time
use e.ui.app
use e.ui.control
use e.ui.datagrid as dg
use e.ui.style
use e.ui.widget
use e.ui.window
use mtg.cardartpreview
use mtg.demo

@import("user32.dll", "SetWindowLongPtrW")
extern fn set_window_long(handle: usize, index: i32, value: usize) -> usize
@import("user32.dll", "EnableWindow")
extern fn enable_window(handle: usize, enable: i32) -> i32
@import("user32.dll", "SetForegroundWindow")
extern fn set_foreground(handle: usize) -> i32
@import("user32.dll", "GetWindowRect")
extern fn window_rect(handle: usize, rect: *i32) -> i32
@import("user32.dll", "SetWindowPos")
extern fn set_window_pos(handle: usize, after: usize, x: i32, y: i32, width: i32, height: i32, flags: u32) -> i32
@import("user32.dll", "GetClientRect")
extern fn client_rect(handle: usize, rect: *i32) -> i32
@import("user32.dll", "MonitorFromWindow")
extern fn monitor_of(handle: usize, flags: u32) -> usize
@import("user32.dll", "GetMonitorInfoW")
extern fn monitor_info(monitor: usize, info: *i32) -> i32
@import("user32.dll", "GetSystemMetrics")
extern fn system_metric(index: i32) -> i32

// One place for each thing that can be open: the application's own window, and the card pool's sort, rules, rule and
// criteria windows.
type Slot = struct { host: *Host, k: usize, which: u8, open: bool, loaded: bool, window: app.App, hwnd: usize, owner: usize, theme: control.Theme, storage: []u8, arena: mem.Arena, space: mem.Arena, frame: []u8, wide: f32, tall: f32 }
// `room` is the most a dialog's content may be tall, in logical pixels; 0 takes what the monitor's work area leaves.
type Host = struct { m: *demo.Model, main: app.App, main_hwnd: usize, scale: f32, slots: []Slot, room: f32 }

// The window a slot is wanted for, as a number of its own; 0 when nothing is.
fn wanted(m: *demo.Model, k: usize) -> u8 {
    let pool = &m.main.grids.pool_grid
    if k == 0usize && m.grid.app_open != 0u8 && m.grid.app_open != m.grid.app_home { ret m.grid.app_open }
    if k == 1usize && pool.sort_dialog_open { ret 15u8 }
    if k == 2usize && pool.rules_dialog_open { ret 20u8 }
    if k == 3usize && pool.wiz_open && !pool.print_open { ret 21u8 }
    if k == 4usize && pool.crit_open { ret 22u8 }
    ret 0u8
}

fn dismiss(m: *demo.Model, k: usize) {
    let pool = &m.main.grids.pool_grid
    if k == 0usize { dg.close_app_window(&m.grid) }
    if k == 1usize { pool.sort_dialog_open = false }
    if k == 2usize { pool.rules_dialog_open = false }
    if k == 3usize {
        pool.wiz_open = false
        pool.fmt_open = false
    }
    if k == 4usize { pool.crit_open = false }
}

fn title(which: u8) -> str {
    if which == 1u8 { ret "Messages" }
    if which == 2u8 { ret "Options" }
    if which == 3u8 { ret "Statistics" }
    if which == 4u8 { ret "Deck Legality" }
    if which == 5u8 { ret "About MTG Studio" }
    if which == 6u8 { ret "Deck Properties" }
    if which == 8u8 { ret "Missing Set Cards" }
    if which == 9u8 { ret "Search Card" }
    if which == 10u8 { ret "Card Art Preview" }
    if which == 12u8 { ret "Update Prices" }
    if which == 13u8 { ret "Filter Card Pool" }
    if which == 15u8 { ret "Sort" }
    if which == 20u8 { ret "Conditional Formatting Rules Manager" }
    if which == 21u8 { ret "Conditional Formatting Rule" }
    if which == 22u8 { ret "Filter Builder" }
    ret "MTG Studio"
}

fn panel(a: *mem.Arena, m: *demo.Model, k: usize) -> (widget.Node, err) {
    let pool = &m.main.grids.pool_grid
    if k == 1usize {
        let (node, node_error) = dg.sort_dialog_panel(a, pool)
        ret (node, node_error)
    }
    if k == 2usize {
        let (node, node_error) = dg.rules_dialog_panel(a, pool)
        ret (node, node_error)
    }
    if k == 3usize {
        let (node, node_error) = dg.wiz_panel(a, pool)
        ret (node, node_error)
    }
    if k == 4usize {
        let (node, node_error) = dg.criteria_panel(a, pool)
        ret (node, node_error)
    }
    let (node, node_error) = m.grid.app_panel(m.grid.app_ctx, a, &m.grid, m.grid.app_open)
    ret (node, node_error)
}

// Every dialog window of the host draws its content with its own theme, whose runtime is that window's.
fn aim(s: *Slot) {
    let pool = &s.host.m.main.grids.pool_grid
    s.host.m.grid.theme = &s.theme
    pool.theme = &s.theme
}

fn create(a: *mem.Arena, m: *demo.Model, main_window: app.App, main_hwnd: usize, scale: f32) -> (*Host, err) {
    let (hosts, hosts_error) = mem.alloc[Host](a, 1usize)
    if hosts_error != ok { ret (zero, hosts_error) }
    let (slots, slots_error) = mem.alloc[Slot](a, 5usize)
    if slots_error != ok { ret (zero, slots_error) }
    let h = &hosts[0usize]
    var k = 0usize
    while k < 5usize {
        var empty: Slot = zero
        slots[k] = empty
        slots[k].host = h
        slots[k].k = k
        k += 1usize
    }
    h.m = m
    h.main = main_window
    h.main_hwnd = main_hwnd
    h.scale = scale
    h.slots = slots
    h.room = 0.0
    // the grids leave their windows to the host
    m.grid.hosted = true
    m.main.grids.pool_grid.hosted = true
    ret (h, ok)
}

fn build(s: *Slot, ctx: *widget.BuildContext) -> (widget.Node, err) {
    let m = s.host.m
    if !s.loaded {
        let assets_error = demo.assets(m, widget.renderer_of(ctx.runtime))
        if assets_error != ok { ret (zero, assets_error) }
        s.loaded = true
    }
    var nothing: []const widget.Node = zero
    // a tap may have closed it a moment ago
    if wanted(m, s.k) != s.which { ret (widget.box(0u64, control.sized_style(1.0, 1.0), nothing), ok) }
    s.theme = control.Theme { tokens: &m.tokens, fonts: m.fonts, language: "", runtime: ctx.runtime }
    aim(s)
    var frame = mem.arena_from(s.frame)
    s.arena = frame
    // v3's preview covers the screen, without a title bar to cut off; Escape is its way out
    if s.which == 10u8 {
        let (canvas, canvas_error) = cardartpreview.cardartpreview_canvas(&s.arena, &m.grid, &m.preview, s.wide, s.tall)
        if canvas_error != ok { ret (zero, canvas_error) }
        let (inside, inside_error) = mem.alloc[widget.Node](&s.arena, 1usize)
        if inside_error != ok { ret (zero, inside_error) }
        inside[0usize] = canvas
        var no_action: widget.Submit = zero
        ret (widget.scope(7200u64, widget.Scope { traps_focus: false, shortcuts: zero, default_action: no_action, cancel_action: widget.Submit { ctx: mem.cast[*void](s), invoke: on_escape }, keys: zero }, style.defaults(), inside[0usize..1usize]), ok)
    }
    let (node, node_error) = panel(&s.arena, m, s.k)
    if node_error != ok { ret (zero, node_error) }
    let (moved, moved_error) = cut(&s.arena, s, node)
    ret (moved, moved_error)
}

fn on_escape(ctx: *void) -> err {
    let s = mem.cast[*Slot](ctx)
    dismiss(s.host.m, s.k)
    ret ok
}

// What each dialog draws, in logical pixels: its whole width and height, then the title bar and the border it draws,
// which the OS window has of its own and so are cut off.
fn extent(which: u8) -> (f32, f32, f32, f32) {
    if which == 1u8 { ret (457.0, 216.0, 32.0, 0.0) }
    if which == 2u8 { ret (714.0, 488.0, 32.0, 0.0) }
    if which == 3u8 { ret (943.0, 503.0, 32.0, 0.0) }
    if which == 4u8 { ret (541.0, 480.0, 33.0, 0.0) }
    if which == 5u8 { ret (438.0, 366.0, 32.0, 0.0) }
    if which == 6u8 { ret (350.0, 546.0, 33.0, 0.0) }
    if which == 8u8 { ret (252.0, 497.0, 33.0, 0.0) }
    if which == 9u8 { ret (311.0, 251.0, 33.0, 0.0) }

    if which == 12u8 { ret (908.0, 841.0, 33.0, 0.0) }
    if which == 13u8 { ret (694.0, 487.0, 32.0, 0.0) }
    if which == 15u8 { ret (367.0, 347.0, 31.0, 8.0) }
    if which == 20u8 { ret (700.0, 421.0, 31.0, 8.0) }
    if which == 21u8 { ret (520.0, 596.0, 40.0, 0.0) }
    ret (700.0, 500.0, 32.0, 0.0)
}

fn size(which: u8) -> (f32, f32) {
    let (wide, tall, top, border) = extent(which)
    ret (wide - 2.0 * border, tall - top - border)
}

// The content moved up and left by what is cut off: a scroll held at that offset lays it out at its full size, and
// its buttons are hit where they are seen. Innermost is the scroll the wheel reaches, which moves what does not fit
// the window and, when all of it fits, takes the wheel so the cut title bar never comes back.
fn cut(a: *mem.Arena, s: *Slot, content: widget.Node) -> (widget.Node, err) {
    let (full, whole, top, border) = extent(s.which)
    let (wide, tall) = size(s.which)
    let (held, held_error) = mem.alloc[widget.Node](a, 4usize)
    if held_error != ok { ret (zero, held_error) }
    var none: []const widget.VirtualExtra = zero
    held[0usize] = content
    held[1usize] = widget.box(7102u64, control.sized_style(full, whole), held[0usize..1usize])
    var thumb = style.color(&s.host.m.tokens, .OnSurfaceVariant)
    held[2usize] = widget.scroll(7101u64, widget.Scroll { axis: .Vertical, offset: 0.0, overscroll: .Clamp, momentum: false, scrollbar: tall > s.tall, thumb: thumb, change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: none }, control.sized_style(full, top + s.tall), held[1usize..2usize])
    held[3usize] = widget.scroll(1u64, widget.Scroll { axis: .Horizontal, offset: border, overscroll: .Clamp, momentum: false, scrollbar: false, thumb: zero, change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: none }, control.sized_style(wide, top + s.tall), held[2usize..3usize])
    ret (widget.scroll(2u64, widget.Scroll { axis: .Vertical, offset: top, overscroll: .Clamp, momentum: false, scrollbar: false, thumb: zero, change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: none }, control.sized_style(wide, s.tall), held[3usize..4usize]), ok)
}

fn open(h: *Host, s: *Slot, which: u8) -> err {
    if s.storage.len == 0usize {
        let (storage, storage_error) = mem.alloc[u8](h.m.keep, 201326592usize)
        if storage_error != ok { ret storage_error }
        s.storage = storage
        let (frame, frame_error) = mem.alloc[u8](h.m.keep, 16777216usize)
        if frame_error != ok { ret frame_error }
        s.frame = frame
    }
    // the dialog is owned by the window opened last, and that window takes no input while it is up
    var owner = h.main_hwnd
    var k = 0usize
    while k < h.slots.len {
        if h.slots[k].open { owner = h.slots[k].hwnd }
        k += 1usize
    }
    let (wide_f, whole) = size(which)
    // the monitor's work area (MONITORINFO's ninth to twelfth words) less the frame a window has around its content
    var info: [10]i32 = zero
    info[0usize] = 40i32
    var outer: [4]i32 = zero
    var client: [4]i32 = zero
    // 2 is MONITOR_DEFAULTTONEAREST
    let known = monitor_info(monitor_of(h.main_hwnd, 2u32), &info[0usize]) != 0i32 && window_rect(h.main_hwnd, &outer[0usize]) != 0i32 && client_rect(h.main_hwnd, &client[0usize]) != 0i32
    var room = h.room
    if room == 0.0 && known { room = f32(info[8usize] - info[6usize] - (outer[3usize] - outer[1usize] - client[3usize])) / h.scale }
    var tall_f = whole
    if room > 0.0 && tall_f > room { tall_f = room }
    // full screen is the primary screen (0 and 1 are its width and height), the one window mode there is for it
    let full = which == 10u8
    var shown = wide_f
    if full {
        shown = f32(system_metric(0i32)) / h.scale
        tall_f = f32(system_metric(1i32)) / h.scale
    }
    s.wide = shown
    s.tall = tall_f
    let wide = u32(shown * h.scale)
    let tall = u32(tall_f * h.scale)
    var mode: window.Mode = .Windowed
    if full { mode = .Fullscreen }
    s.space = mem.arena_from(s.storage)
    let options = app.Options {
        window: window.Options { title: title(which), width: wide, height: tall, min_width: wide, min_height: tall, resizable: false, transparent: false, mode: mode },
        widget_limits: widget.Limits { max_elements: 16384usize, max_states: 2048usize, state_bytes: 4096usize, state_classes: 16u16, max_depth: 96u16, max_commands: 262144usize },
        frame_arena_bytes: 33554432usize,
        event_capacity: 256usize,
        backend: .Cpu,
    }
    s.which = which
    s.loaded = false
    let (opened, init_error) = app.init[Slot](&s.space, options, app.Builder[Slot] { ctx: s, build: build })
    if init_error != ok { ret init_error }
    s.window = opened
    let (handle, handle_error) = app.host_window(&s.window)
    if handle_error != ok { ret handle_error }
    let (hwnd, _, native_error) = os.window_native(handle)
    if native_error != ok { ret native_error }
    s.hwnd = hwnd
    s.owner = owner
    s.open = true
    // -8 is GWLP_HWNDPARENT: an owned window stays above its owner and has no button on the taskbar
    let previous = set_window_long(hwnd, 0i32 - 8i32, owner)
    var over: [4]i32 = zero
    var own: [4]i32 = zero
    let had_over = window_rect(owner, &over[0usize])
    let had_own = window_rect(hwnd, &own[0usize])
    if !full && had_over != 0i32 && had_own != 0i32 {
        var x = (over[0usize] + over[2usize]) / 2i32 - (own[2usize] - own[0usize]) / 2i32
        if known && x + own[2usize] - own[0usize] > info[7usize] { x = info[7usize] - (own[2usize] - own[0usize]) }
        if known && x < info[5usize] { x = info[5usize] }
        var y = (over[1usize] + over[3usize]) / 2i32 - (own[3usize] - own[1usize]) / 2i32
        if known && y + own[3usize] - own[1usize] > info[8usize] { y = info[8usize] - (own[3usize] - own[1usize]) }
        if y < 0i32 { y = 0i32 }
        // 1 | 4 is SWP_NOSIZE | SWP_NOZORDER
        let moved = set_window_pos(hwnd, 0usize, x, y, 0i32, 0i32, 5u32)
    }
    let disabled = enable_window(owner, 0i32)
    let fronted = set_foreground(hwnd)
    ret ok
}

fn shut(h: *Host, s: *Slot) -> err {
    // the owner takes input again before the dialog goes, so Windows gives it the focus back
    let enabled = enable_window(s.owner, 1i32)
    let fronted = set_foreground(s.owner)
    s.open = false
    try app.close(&s.window)
    ret app.request_frame(&h.main)
}

// One turn of the dialogs: open what is newly wanted, step what is up, close what is done with.
fn pump(h: *Host) -> err {
    var k = 0usize
    while k < h.slots.len {
        let s = &h.slots[k]
        let want = wanted(h.m, k)
        if s.open && want != s.which { try shut(h, s) }
        if !s.open && want != 0u8 { try open(h, s, want) }
        if s.open {
            aim(s)
            let (more, step_error) = app.step(&s.window, time.millis(0i64))
            if step_error != ok { ret step_error }
            if !more {
                dismiss(h.m, k)
                try shut(h, s)
            }
        }
        k += 1usize
    }
    ret ok
}
