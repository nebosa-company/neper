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

// One place for each thing that can be open: the application's own window, and the card pool's sort, rules, rule and
// criteria windows.
type Slot = struct { host: *Host, k: usize, which: u8, open: bool, loaded: bool, window: app.App, hwnd: usize, owner: usize, theme: control.Theme, storage: []u8, arena: mem.Arena, space: mem.Arena, frame: []u8 }
type Host = struct { m: *demo.Model, main: app.App, main_hwnd: usize, scale: f32, slots: []Slot }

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
    let (node, node_error) = panel(&s.arena, m, s.k)
    if node_error != ok { ret (zero, node_error) }
    let (moved, moved_error) = cut(&s.arena, s.which, node)
    ret (moved, moved_error)
}

// What each dialog draws, in logical pixels: its whole width and height, then the title bar and the border it draws,
// which the OS window has of its own and so are cut off.
fn extent(which: u8) -> (f32, f32, f32, f32) {
    if which == 1u8 { ret (457.0, 216.0, 32.0, 0.0) }
    if which == 2u8 { ret (714.0, 488.0, 32.0, 0.0) }
    if which == 3u8 { ret (943.0, 503.0, 32.0, 0.0) }
    if which == 4u8 { ret (541.0, 480.0, 32.0, 0.0) }
    if which == 5u8 { ret (438.0, 366.0, 32.0, 0.0) }
    if which == 6u8 { ret (350.0, 546.0, 32.0, 0.0) }
    if which == 8u8 { ret (252.0, 497.0, 32.0, 0.0) }
    if which == 9u8 { ret (311.0, 251.0, 32.0, 0.0) }
    if which == 10u8 { ret (1200.0, 800.0, 0.0, 0.0) }
    if which == 12u8 { ret (908.0, 841.0, 32.0, 0.0) }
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
// its buttons are hit where they are seen.
fn cut(a: *mem.Arena, which: u8, content: widget.Node) -> (widget.Node, err) {
    let (_, _, top, border) = extent(which)
    let (wide, tall) = size(which)
    let (held, held_error) = mem.alloc[widget.Node](a, 2usize)
    if held_error != ok { ret (zero, held_error) }
    held[0usize] = content
    var none: []const widget.VirtualExtra = zero
    held[1usize] = widget.scroll(1u64, widget.Scroll { axis: .Horizontal, offset: border, overscroll: .Clamp, momentum: false, scrollbar: false, thumb: zero, change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: none }, control.sized_style(wide, tall + top), held[0usize..1usize])
    let (outer, outer_error) = mem.alloc[widget.Node](a, 1usize)
    if outer_error != ok { ret (zero, outer_error) }
    outer[0usize] = held[1usize]
    ret (widget.scroll(2u64, widget.Scroll { axis: .Vertical, offset: top, overscroll: .Clamp, momentum: false, scrollbar: false, thumb: zero, change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: none }, control.sized_style(wide, tall), outer[0usize..1usize]), ok)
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
    let (wide_f, tall_f) = size(which)
    let wide = u32(wide_f * h.scale)
    let tall = u32(tall_f * h.scale)
    s.space = mem.arena_from(s.storage)
    let options = app.Options {
        window: window.Options { title: title(which), width: wide, height: tall, min_width: wide, min_height: tall, resizable: false, transparent: false, mode: .Windowed },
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
    if had_over != 0i32 && had_own != 0i32 {
        let x = (over[0usize] + over[2usize]) / 2i32 - (own[2usize] - own[0usize]) / 2i32
        var y = (over[1usize] + over[3usize]) / 2i32 - (own[3usize] - own[1usize]) / 2i32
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
