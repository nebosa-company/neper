// Transient UI over the widget tree (D827, widget plan P1-14): a tooltip beside
// what it explains, a menu of commands under its anchor, an alert dialog in the
// middle of the window. Every one is D810's overlay placed by a control function
// under `control.Theme`, present in the tree only while the caller says so -- the
// caller keeps `shown` and `open` the way it keeps every other value (D807) -- and
// keyed so the harness and the tree can find it.

use e.math
use e.mem
use e.time
use e.gfx.geometry
use e.gfx.paint
use e.gfx.scene
use e.ui.accessibility
use e.ui.adwicon_l2 as adwicon
use e.ui.linuxshadow_l2 as linuxshadow
use e.ui.animation
use e.ui.control
use e.ui.input
use e.ui.layout as ui_layout
use e.ui.linux_card
use e.ui.style
use e.ui.widget
use e.ui.looks_b_ov
use e.ui.looks_n78
use e.ui.looks_z63
use e.ui.winchrome
use e.ui.winmsgicon
use e.ui.wintile

error TooLarge

// Whether a tooltip for `anchor` is wanted now: the anchor hovered and not held,
// or focused from the keyboard.
// v2 (D975, docs/ux/components/Tooltip): hover waits 500 ms, the next anchor in
// a 1500 ms toolbar sweep shows at once, a press hides it, and keyboard focus
// shows it at once; touch uses a 500 ms long press and remains 1500 ms after release.
fn tooltip_wanted(t: *const control.Theme, anchor: widget.Key) -> bool {
    if mem.address_of(t.runtime) == 0usize { ret false }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    ret widget.tooltip_wanted(t.runtime, anchor, touch)
}

// Whether a rich tooltip is wanted after its initial hover delay and while the
// pointer or focus crosses between its anchor and interactive surface.
fn rich_tooltip_wanted(t: *const control.Theme, anchor: widget.Key, tooltip_key: widget.Key) -> bool {
    if mem.address_of(t.runtime) == 0usize { ret false }
    ret widget.rich_tooltip_wanted(t.runtime, anchor, tooltip_key)
}

// A tooltip: `text` beside `anchor`, keyed `key`, placed only while `shown` (an
// empty box otherwise); the overlay sets the anchor's `described_by`. The plain
// tooltip of D975 below.
fn tooltip(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, text: str, shown: bool) -> (widget.Node, err) {
    let (made, made_error) = tooltip_of(a, key, t, anchor, text, "", shown)
    ret (made, made_error)
}

// v2 (D975, docs/ux/components/Tooltip, plain): `inverse-surface`, `radius-xs`, no
// border or shadow, at least 24 tall and at most 200 wide, 4 above and below and
// 8 at the sides; the text in `body-small` `inverse-on-surface`, wrapping to two
// lines, then the `shortcut` (empty for none) in the same 8 after it. Centred
// above the anchor, 4 from it, flipping below when there is no room above; a
// non-modal overlay that presses pass through.
// (D1427, docs/ux/components/Tooltip, motion) It fades and scales in from 80%
// over `duration-short-4` on the emphasized-decelerate curve and out over
// `duration-short-2`, in a box keyed `key + 8192` that is there shown or not;
// leaving, it is out of the tree and its overlay is keyed `key + 8195`.
fn tooltip_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, text: str, shortcut: str, shown: bool) -> (widget.Node, err) {
    let windows = t.tokens.profile == .Windows
    var entering = opening_share_over(t, key, shown, t.tokens.durations.short4)
    var leaving = closing_share_over(t, key, shown, t.tokens.durations.short2)
    // v3's hint window comes and goes at once (no fade, no scale).
    if windows {
        entering = 1.0
        leaving = 0.0
    }
    // The Linux look (worker l3) shows its tooltip at once, as the reference crop is a settled one.
    if t.tokens.profile == .Linux {
        entering = 1.0
        leaving = 0.0
    }
    if !shown && !(leaving > 0.0) { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
    var ink = style.color(t.tokens, .InverseOnSurface)
    if windows { ink = style.color(t.tokens, .Text) }
    let cupertino = t.tokens.profile == .CupertinoLike
    if cupertino { ink = style.color(t.tokens, .Text) }
    let linux = t.tokens.profile == .Linux
    if linux { ink = style.hex_raw(0xFFFFFFu32) }
    var caption = control.text_options()
    caption.role = .BodySmall
    caption.wrap = .Word
    caption.max_lines = 2u32
    if cupertino {
        caption.size = 11.0
        caption.max_lines = 0u32
    }
    // Neper: a plain hint wraps to its width without dropping lines (M3 sets no line cap).
    if t.tokens.profile == .Neper { caption.max_lines = 0u32 }
    if linux {
        // libadwaita's tooltip: the body text on one line (GTK wraps only past its own width limit).
        caption.role = .Body
        caption.wrap = .None
        caption.max_lines = 0u32
    }
    if windows {
        caption.role = .Body
        // v3's hint does not wrap by itself: its text carries its own line breaks.
        caption.wrap = .None
        caption.max_lines = 0u32
    }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (label_node, label_error) = control.colored_text(a, 0u64, text, t, caption, ink)
    if label_error != ok { ret (zero, label_error) }
    parts[0usize] = label_node
    if linux {
        // GTK's label is a whole number of pixels wide (hinted advances), so the tooltip's edges fall on pixel columns
        let (wide, wide_error) = control.linux_label_width(a, t, caption, text)
        if wide_error != ok { ret (zero, wide_error) }
        var held = style.defaults()
        held.width = style.Length { Px: wide }
        let (boxed, boxed_error) = mem.alloc[widget.Node](a, 1usize)
        if boxed_error != ok { ret (zero, TooLarge) }
        boxed[0usize] = label_node
        parts[0usize] = widget.box(0u64, held, boxed[0usize..1usize])
    }
    var n = 1usize
    if shortcut.len > 0usize {
        caption.wrap = .None
        let (keys_node, keys_error) = control.colored_text(a, 0u64, shortcut, t, caption, ink)
        if keys_error != ok { ret (zero, keys_error) }
        parts[1usize] = keys_node
        n = 2usize
    }
    var plate = style.defaults()
    plate.background = paint.Brush { Solid: style.color(t.tokens, .InverseSurface) }
    plate.radius = t.tokens.radii.xs
    plate.min_height = style.Length { Px: 24.0 }
    plate.max_width = style.Length { Px: 200.0 }
    let sides = style.Length { Px: 8.0 }
    let ends = style.Length { Px: 4.0 }
    plate.padding = style.EdgeLengths { left: sides, top: ends, right: sides, bottom: ends }
    var placement: widget.Placement = .AboveCenter
    var gap_y: f32 = -4.0
    if windows {
        // The Windows look (docs/ui/looks): a square white hint with a 1 px #767676 frame,
        // measured from the grid header hint (docs/grid-parity/T1-header-hint-v5.png), shown
        // below its anchor.
        plate.background = paint.Brush { Solid: style.color(t.tokens, .Surface) }
        plate.border = style.Border { width: 1.0, color: style.hex(7763574u32) }
        plate.radius = 0.0
        plate.min_height = style.Length { Px: 0.0 }
        plate.max_width = style.Length { Px: 320.0 }
        let pad_x = style.Length { Px: 4.0 }
        let pad_y = style.Length { Px: 2.0 }
        plate.padding = style.EdgeLengths { left: pad_x, top: pad_y, right: pad_x, bottom: pad_y }
        placement = .BelowCenter
        gap_y = 4.0
    }
    if cupertino {
        // macOS help tag: a light (dark) rounded face with a hairline and a low shadow, below the pointer.
        if t.tokens.palette == .Dark {
            plate.background = paint.Brush { Solid: style.hex(0x3A3A3Cu32) }
            plate.border = style.Border { width: 1.0, color: style.hexa(0xFFFFFFu32, 0.14) }
        }
        if t.tokens.palette != .Dark {
            plate.background = paint.Brush { Solid: style.hex(0xF6F6F6u32) }
            plate.border = style.Border { width: 1.0, color: style.hexa(0x000000u32, 0.16) }
        }
        plate.radius = 4.0
        plate.min_height = style.Length { Px: 0.0 }
        plate.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 1.0 }, color: paint.rgba(0.0, 0.0, 0.0, 0.12) }
        let cup_x = style.Length { Px: 6.0 }
        let cup_y = style.Length { Px: 3.0 }
        plate.padding = style.EdgeLengths { left: cup_x, top: cup_y, right: cup_x, bottom: cup_y }
        placement = .BelowCenter
        gap_y = 6.0
    }
    let (surface, surface_error) = mem.alloc[widget.Node](a, 1usize)
    if surface_error != ok { ret (zero, TooLarge) }
    surface[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, plate, parts[0usize..n])
    if linux {
        // (worker l3) tooltip.background: black 80 % with 9 px corners, 6 10 padding and a 1 px white 10 % line round it that
        // the fill does not run under (background-clip: padding-box), so the line is a box of its own around the fill.
        var fill = style.defaults()
        fill.background = paint.Brush { Solid: style.hexa(0x000000u32, 0.8) }
        fill.radius = 8.0
        fill.padding = style.EdgeLengths { left: style.Length { Px: 10.0 }, top: style.Length { Px: 6.0 }, right: style.Length { Px: 10.0 }, bottom: style.Length { Px: 6.0 } }
        var line = style.defaults()
        line.border = style.Border { width: 1.0, color: style.hexa(0xFFFFFFu32, 0.1) }
        line.radius = 9.0
        line.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: 1.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
        let (inner, inner_error) = mem.alloc[widget.Node](a, 1usize)
        if inner_error != ok { ret (zero, TooLarge) }
        inner[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 6.0 }, fill, parts[0usize..n])
        surface[0usize] = widget.box(0u64, line, inner[0usize..1usize])
        gap_y = 0.0
        placement = .BelowCenter
    }
    if windows {
        // looks5 group d: v3's toolbar hint window (#FFFFE1, bevelled), the shortcut in parentheses after the text.
        var hint_line = text
        if shortcut.len > 0usize {
            let (joined, joined_error) = mem.alloc[u8](a, text.len + shortcut.len + 3usize)
            if joined_error != ok { ret (zero, TooLarge) }
            var at = control.copy_text(joined, text)
            at += control.copy_text(joined[at..joined.len], " (")
            at += control.copy_text(joined[at..joined.len], shortcut)
            at += control.copy_text(joined[at..joined.len], ")")
            hint_line = joined[0usize..at]
        }
        let (hint, hint_error) = control.win5_hint(a, 0u64, t, hint_line, false, 0.0, 0.0)
        if hint_error != ok { ret (zero, hint_error) }
        surface[0usize] = hint
    }
    var sem: widget.Semantics = zero
    sem.role = 27u8
    sem.label = text
    let (tip, tip_error) = mem.alloc[widget.Node](a, 1usize)
    if tip_error != ok { ret (zero, TooLarge) }
    tip[0usize] = widget.semantics(0u64, sem, style.defaults(), surface[0usize..1usize])
    let (placed_node, placed_error) = transient_placed(a, t, key, shown, entering, leaving, 0.8, tip[0usize], surface[0usize], widget.Overlay { anchor: anchor, placement: placement, offset: geometry.Point { x: 0.0, y: gap_y }, modal: false, dismiss: zero })
    ret (placed_node, placed_error)
}

// (D1427) How far a transient surface keyed `key` has come in over `millis`,
// kept on its box `key + 8192` (slot `key + 8193`); shutting is at once.
// (D1491) Under reduced motion it fades over `duration-short-2`.
fn opening_share_over(t: *const control.Theme, key: widget.Key, open: bool, millis: u32) -> f32 {
    var open_goal: f32 = 0.0
    if open { open_goal = 1.0 }
    if t.tokens.motion.reduced { ret control.faded_on(t, key + 8192u64, key + 8193u64, open_goal, t.tokens.durations.short2) }
    ret control.eased_emphasized(t, key + 8192u64, key + 8193u64, open_goal, true, millis)
}

// (D1427) How far a transient surface keyed `key` still stands while it leaves
// over `millis` (slot `key + 8194`); nothing for one never shown.
fn closing_share_over(t: *const control.Theme, key: widget.Key, open: bool, millis: u32) -> f32 {
    var stay_goal: f32 = 0.0
    if open { stay_goal = 1.0 }
    if t.tokens.motion.reduced { ret control.faded_on(t, key + 8192u64, key + 8194u64, stay_goal, t.tokens.durations.short2) }
    ret control.eased_emphasized(t, key + 8192u64, key + 8194u64, stay_goal, false, millis)
}

// (D1432) A surface part way in: faded to the share and `distance` above its
// place (below for a negative distance) for the share still to come.
// Like `scaled_in` and `grown_in` it always wraps, so the tree keeps its shape
// when the motion ends and nothing inside is remade (a focused field keeps
// its focus). (D1491) Under reduced motion these helpers fade only: the surface
// stands in its place at full size.
fn slid_in(a: *mem.Arena, t: *const control.Theme, surface: widget.Node, share: f32, distance: f32) -> (widget.Node, err) {
    let (sliding, sliding_error) = mem.alloc[widget.Node](a, 2usize)
    if sliding_error != ok { ret (zero, TooLarge) }
    sliding[0usize] = surface
    var travel = distance * (1.0 - share)
    if t.tokens.motion.reduced { travel = 0.0 }
    sliding[1usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: 0.0, y: 0.0 - travel } }, style.defaults(), sliding[0usize..1usize])
    var faded = style.defaults()
    faded.opacity = share
    ret (widget.box(0u64, faded, sliding[1usize..2usize]), ok)
}

// (D1427) A surface part way in or out: faded to the share and scaled from
// `from` (1 for none).
fn scaled_in(a: *mem.Arena, t: *const control.Theme, surface: widget.Node, share: f32, from: f32) -> (widget.Node, err) {
    let (growing, growing_error) = mem.alloc[widget.Node](a, 2usize)
    if growing_error != ok { ret (zero, TooLarge) }
    growing[0usize] = surface
    var scale = from + (1.0 - from) * share
    if t.tokens.motion.reduced { scale = 1.0 }
    growing[1usize] = widget.transformed(0u64, widget.VisualTransform { scale: scale, rotation: 0.0, skew: 0.0, offset: zero }, style.defaults(), growing[0usize..1usize])
    var faded = style.defaults()
    faded.opacity = share
    ret (widget.box(0u64, faded, growing[1usize..2usize]), ok)
}

// (D1427) A transient overlay in its box `key + 8192`: shown, `named` (the
// surface in its semantics) at the entering share, keyed `key`; leaving, the
// bare `surface` at the leaving share, keyed `key + 8195`.
fn transient_placed(a: *mem.Arena, t: *const control.Theme, key: widget.Key, shown: bool, entering: f32, leaving: f32, from: f32, named: widget.Node, surface: widget.Node, placed: widget.Overlay) -> (widget.Node, err) {
    var share = entering
    var drawn_node = named
    var overlay_key = key
    if !shown {
        share = leaving
        drawn_node = surface
        overlay_key = key + 8195u64
    }
    let (scaled, scaled_error) = scaled_in(a, t, drawn_node, share, from)
    if scaled_error != ok { ret (zero, scaled_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 2usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = scaled
    held[1usize] = widget.overlay(overlay_key, placed, style.defaults(), held[0usize..1usize])
    ret (widget.box(key + 8192u64, style.defaults(), held[1usize..2usize]), ok)
}

// v2 (D975, docs/ux/components/Tooltip, rich): `surface-container`, `radius-md`,
// elevation 2, at least 48 tall and at most 312 wide, 12 above, 16 at the sides
// and 8 below; the `subhead` (empty for none) in `title-small` `on-surface` 4
// above the `body-medium` `on-surface-variant` text (up to four lines), then up to
// two text buttons (keyed `key + 1 + index`) 8 below it and 8 apart. Below the
// anchor, its end aligned with the anchor's, 4 from it, flipping above; a
// non-modal overlay, a tooltip in the tree named by the subhead (or the text).
// (D1427) It comes and goes as the plain tooltip does.
fn rich_tooltip(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, subhead: str, text: str, actions: []const MenuItem, shown: bool) -> (widget.Node, err) {
    let windows = t.tokens.profile == .Windows
    var entering = opening_share_over(t, key, shown, t.tokens.durations.short4)
    var leaving = closing_share_over(t, key, shown, t.tokens.durations.short2)
    if windows {
        entering = 1.0
        leaving = 0.0
    }
    if !shown && !(leaving > 0.0) { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
    if actions.len > 2usize { ret (zero, TooLarge) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    var words = control.text_options()
    if subhead.len > 0usize {
        words.role = .TitleSmall
        if windows { words.role = .Body }
        words.wrap = .Word
        let (head, head_error) = control.colored_text(a, 0u64, subhead, t, words, style.color(t.tokens, .OnSurface))
        if head_error != ok { ret (zero, head_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = head
        var head_gap = 4.0f32
        if t.tokens.profile == .MaterialLike { head_gap = 9.0 }
        var head_left = 0.0f32
        if t.tokens.profile == .MaterialLike { head_left = 12.0 }
        parts[n] = widget.padded(0u64, head_left, 0.0, 0.0, head_gap, style.defaults(), held[0usize..1usize])
        n += 1usize
    }
    words.role = .BodyMedium
    words.wrap = .Word
    words.max_lines = 4u32
    if windows {
        words.role = .Body
        words.wrap = .None
        words.max_lines = 0u32
    }
    var body_ink = style.color(t.tokens, .OnSurfaceVariant)
    if windows { body_ink = style.color(t.tokens, .Text) }
    let (body, body_error) = control.colored_text(a, 0u64, text, t, words, body_ink)
    if body_error != ok { ret (zero, body_error) }
    parts[n] = body
    if t.tokens.profile == .MaterialLike {
        // The action row sits 12 dp further out than the text (its label starts at the text's edge), so the plate's left side is 4 and the text 12 in.
        let (held_body, held_body_error) = mem.alloc[widget.Node](a, 1usize)
        if held_body_error != ok { ret (zero, TooLarge) }
        held_body[0usize] = body
        parts[n] = widget.padded(0u64, 12.0, 0.0, 0.0, 0.0, style.defaults(), held_body[0usize..1usize])
    }
    n += 1usize
    if actions.len > 0usize {
        let (buttons, buttons_error) = mem.alloc[widget.Node](a, actions.len)
        if buttons_error != ok { ret (zero, TooLarge) }
        var i = 0usize
        while i < actions.len {
            let action_key = key + 1u64 + u64(i)
            let state = control.control_state(t, action_key, actions[i].enabled, false)
            var look = style.resolve(t.tokens, .Plain, state)
            look.radius = 20.0
            look.custom_padding = true
            look.padding = 12.0
            look.padding_y = control.max_zero((40.0 - style.text_style(t.tokens, .Label).line_height) * 0.5)
            look.min_height = 40.0
            look.min_width = 24.0
            var caption = control.text_options()
            caption.role = .Label
            caption.wrap = .None
            let (said, said_error) = control.colored_text(a, 0u64, actions[i].label, t, caption, look.foreground)
            if said_error != ok { ret (zero, said_error) }
            let (pressed, pressed_error) = control.pressable(a, action_key, t, 3u8, actions[i].label, look, actions[i].enabled, false, &actions[i].action, said)
            if pressed_error != ok { ret (zero, pressed_error) }
            buttons[i] = pressed
            i += 1usize
        }
        let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
        if row_error != ok { ret (zero, TooLarge) }
        row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, style.defaults(), buttons[0usize..actions.len])
        var row_gap = 8.0f32
        if t.tokens.profile == .MaterialLike { row_gap = 14.0 }
        parts[n] = widget.padded(0u64, 0.0, row_gap, 0.0, 0.0, style.defaults(), row[0usize..1usize])
        n += 1usize
    }
    var raised = control.surface_options(t)
    raised.background = .SurfaceContainer
    raised.elevation = 2u8
    raised.radius = t.tokens.radii.md
    raised.padding = 16.0
    if windows {
        // The Windows look (docs/ui/looks): the square white hint with its 1 px #767676 frame.
        raised.elevation = 0u8
        raised.radius = 0.0
        raised.padding = 4.0
    }
    // Android: the level-2 shade is drawn (e.ui.matshade), not the offset copy.
    if t.tokens.profile == .MaterialLike { raised.elevation = 0u8 }
    // iOS popover: a flat system-grey plate, no hard shadow line under it
    if t.tokens.profile == .CupertinoLike {
        raised.elevation = 0u8
        if t.tokens.palette != .Dark { raised.background = .SurfaceContainerLowest }
    }
    var plate = control.surface_style(t, raised)
    if t.tokens.profile == .MaterialLike { plate.shade = 2u8 }
    if t.tokens.palette == .Dark && t.tokens.profile == .Neper { plate.border = style.Border { width: 1.0, color: style.frame_ink(t.tokens) } }
    plate.padding.top = style.Length { Px: 12.0 }
    plate.padding.bottom = style.Length { Px: 8.0 }
    if t.tokens.profile == .MaterialLike {
        plate.padding.top = style.Length { Px: 12.0 }
        plate.padding.bottom = style.Length { Px: 17.0 }
        plate.padding.left = style.Length { Px: 4.0 }
    }
    plate.min_height = style.Length { Px: 48.0 }
    plate.max_width = style.Length { Px: 312.0 }
    if windows {
        let pad_x = style.Length { Px: 4.0 }
        let pad_y = style.Length { Px: 2.0 }
        plate.padding = style.EdgeLengths { left: pad_x, top: pad_y, right: pad_x, bottom: pad_y }
        plate.min_height = style.Length { Px: 0.0 }
        plate.background = paint.Brush { Solid: style.color(t.tokens, .Surface) }
        plate.border = style.Border { width: 1.0, color: style.hex(7763574u32) }
        if t.tokens.palette == .Dark { plate.border = style.Border { width: 1.0, color: style.hex_raw(0x5A5A5Au32) } }
    }
    let (surface, surface_error) = mem.alloc[widget.Node](a, 1usize)
    if surface_error != ok { ret (zero, TooLarge) }
    surface[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, plate, parts[0usize..n])
    var sem: widget.Semantics = zero
    sem.role = 27u8
    sem.label = subhead
    if subhead.len == 0usize { sem.label = text }
    let (tip, tip_error) = mem.alloc[widget.Node](a, 1usize)
    if tip_error != ok { ret (zero, TooLarge) }
    tip[0usize] = widget.semantics(0u64, sem, style.defaults(), surface[0usize..1usize])
    let (placed_node, placed_error) = transient_placed(a, t, key, shown, entering, leaving, 0.8, tip[0usize], surface[0usize], widget.Overlay { anchor: anchor, placement: .BelowEnd, offset: geometry.Point { x: 0.0, y: 4.0 }, modal: false, dismiss: zero })
    ret (placed_node, placed_error)
}

// A command in a menu: its label, what it does, and whether it may be chosen.
type MenuItem = struct { label: str, action: widget.Submit, enabled: bool }

// A command in a v2 menu (D975): its label, what it does, whether it may be
// chosen, its shortcut's words ("Ctrl+S"; empty for none, never shown on touch),
// whether it is checkable and checked (a check in the leading slot), a radio
// choice (a 6px dot), or has a leading glyph; its optional supporting line;
// whether a separator stands before it, whether it destroys (in `error`), the
// head of the group it starts, and its optional first-level submenu.
type MenuCommand = struct { label: str, supporting: str, action: widget.Submit, enabled: bool, shortcut: str, checkable: bool, checked: bool, radio: bool, pictured: bool, glyph: control.GlyphKind, separated: bool, destructive: bool, head: str, submenu: []const MenuCommand, submenu_open: bool, submenu_toggle: widget.Submit, has_picture: bool, picture: scene.TextureId }

// A plain enabled command.
fn menu_command(label: str, action: widget.Submit) -> MenuCommand {
    var c: MenuCommand = zero
    c.label = label
    c.action = action
    c.enabled = true
    ret c
}

fn menu_radio_dot(a: *mem.Arena, color: paint.Color, slot: f32) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[widget.Node](a, 1usize)
    if marks_error != ok { ret (zero, TooLarge) }
    var dot = control.sized_style(6.0, 6.0)
    dot.background = paint.Brush { Solid: color }
    dot.radius = 3.0
    marks[0usize] = widget.box(0u64, dot, zero)
    let inset = (slot - 6.0) * 0.5
    ret (widget.padded(0u64, inset, inset, inset, inset, style.defaults(), marks[0usize..1usize]), ok)
}

// A menu: a modal overlay below `anchor` of the items keyed `key + 1 + index`,
// placed only while `open`; a press outside it or Escape fires `dismiss`. The
// items outlive the frame. The v2 menu of D975 below over plain commands.
fn menu(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, items: []const MenuItem, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let (made, made_error) = menu_arrow(a, key, t, anchor, label, items, open, dismiss, 0.0 - 1.0)
    ret (made, made_error)
}

// A menu whose root Linux panel may have an arrow centred at `arrow_x`; a
// negative value makes the regular arrowless menu.
fn menu_arrow(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, items: []const MenuItem, open: bool, dismiss: *const widget.Submit, arrow_x: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (commands, commands_error) = mem.alloc[MenuCommand](a, items.len)
    if commands_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < items.len {
        commands[i] = menu_command(items[i].label, items[i].action)
        commands[i].enabled = items[i].enabled
        i += 1usize
    }
    let (made, made_error) = menu_at_arrow(a, key, t, anchor, label, commands[0usize..items.len], open, dismiss, .Below, geometry.Point { x: 0.0, y: 4.0 }, 4.0, true, arrow_x)
    ret (made, made_error)
}

// v2 (D975, docs/ux/components/Menu): the menu 4 below its anchor (flipping
// above), its commands keyed `key + 1 + index`; submenu overlays use `key +
// 1024 + 16 * index` and their commands continue from that key.
fn menu_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, commands: []const MenuCommand, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    let rim = control.if_else(touch, 8.0, 4.0)
    let (made, made_error) = menu_at(a, key, t, anchor, label, commands, open, dismiss, .Below, geometry.Point { x: 0.0, y: 4.0 }, rim, true)
    ret (made, made_error)
}

// (D1428, docs/ux/components/Menu, motion) A menu opens fading and scaling up
// from 80% over `duration-medium-1` on the emphasized-decelerate curve, in a box
// keyed `key + 8192` that is there open or shut (`menu_at_moving` takes another
// duration and starting scale); closing is at once.
fn menu_at(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, commands: []const MenuCommand, open: bool, dismiss: *const widget.Submit, placement: widget.Placement, offset: geometry.Point, rim: f32, allow_submenus: bool) -> (widget.Node, err) {
    let (made, made_error) = menu_at_arrow(a, key, t, anchor, label, commands, open, dismiss, placement, offset, rim, allow_submenus, 0.0 - 1.0)
    ret (made, made_error)
}

// A menu with a Linux popover arrow whose centre is `arrow_x` from its surface's
// left. A negative value omits it; only the root panel receives it.
fn menu_at_arrow(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, commands: []const MenuCommand, open: bool, dismiss: *const widget.Submit, placement: widget.Placement, offset: geometry.Point, rim: f32, allow_submenus: bool, arrow_x: f32) -> (widget.Node, err) {
    let (made, made_error) = menu_at_moving(a, key, t, anchor, label, commands, open, dismiss, placement, offset, rim, allow_submenus, t.tokens.durations.medium1, 0.8, arrow_x)
    ret (made, made_error)
}

fn menu_at_moving(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, commands: []const MenuCommand, open: bool, dismiss: *const widget.Submit, placement: widget.Placement, offset: geometry.Point, rim: f32, allow_submenus: bool, in_millis: u32, from: f32, arrow_x: f32) -> (widget.Node, err) {
    var entering = opening_share_over(t, key, open, in_millis)
    // The Linux look (worker l3) shows its menus settled, as the reference crops are.
    if t.tokens.profile == .Linux { entering = 1.0 }
    if !open { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
    let (panel, panel_error) = menu_panel(a, key, t, label, commands, dismiss, rim, allow_submenus, "", 0u64, dismiss, arrow_x)
    if panel_error != ok { ret (zero, panel_error) }
    let (scaled, scaled_error) = scaled_in(a, t, panel, entering, from)
    if scaled_error != ok { ret (zero, scaled_error) }
    let (lifted, lifted_error) = mem.alloc[widget.Node](a, 2usize)
    if lifted_error != ok { ret (zero, TooLarge) }
    lifted[0usize] = scaled
    lifted[1usize] = widget.overlay(key, widget.Overlay { anchor: anchor, placement: placement, offset: offset, modal: true, dismiss: *dismiss }, style.defaults(), lifted[0usize..1usize])
    ret (widget.box(key + 8192u64, style.defaults(), lifted[1usize..2usize]), ok)
}

// v2 (D975, docs/ux/components/ContextMenu): the menu for `owner` with its
// top-start corner at the pointer `at` (+2, +2 in the window), flipping to the
// pointer's start or above it where it would overflow; or, opened from the
// keyboard (`pointed` false), below `owner` at its start edge. 8 above and below
// its commands at either density; the commands keyed `key + 1 + index` and
// submenu overlays following `menu_of`'s key scheme. Touch uses
// `context_target` and `context_menu_touch_of` below.
fn context_menu_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, owner: widget.Key, label: str, commands: []const MenuCommand, open: bool, dismiss: *const widget.Submit, at: geometry.Point, pointed: bool) -> (widget.Node, err) {
    var anchor = owner
    var placement: widget.Placement = .Below
    var offset: geometry.Point = zero
    if pointed {
        anchor = 0u64
        placement = .At
        offset = geometry.Point { x: at.x + 2.0, y: at.y + 2.0 }
    }
    // (D1428, docs/ux/components/ContextMenu, motion) Pointer menus fade and
    // scale from 95% over `duration-short-4`.
    let (made, made_error) = menu_at_moving(a, key, t, anchor, label, commands, open, dismiss, placement, offset, 8.0, true, t.tokens.durations.short4, 0.95, 0.0 - 1.0)
    ret (made, made_error)
}

// (D1228, docs/ux/components/ContextMenu, text) The context menu of the editor
// keyed `editor`: Cut, Copy, Paste and Select all with their shortcuts, each
// disabled when it cannot act now. A command acts on that editor and the menu
// closes through `dismiss` as every menu command does (D998). Wrap the field in `context_target` (keyed apart from the editor,
// naming this menu's `key`) so a secondary press, the Menu key, Shift+F10 or a
// touch hold opens it; it opens at the pointer or below the editor.
type EditorPick = struct { runtime: *widget.Runtime, editor: widget.Key, command: widget.EditorCommand }

fn editor_pick(ctx: *void) -> err {
    let p = mem.cast[*EditorPick](ctx)
    ret widget.editor_command(p.runtime, p.editor, p.command)
}

fn editor_context_menu(a: *mem.Arena, key: widget.Key, t: *const control.Theme, editor: widget.Key, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    if !open || mem.address_of(t.runtime) == 0usize { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let can = widget.editor_commands(t.runtime, editor)
    let (picks, picks_error) = mem.alloc[EditorPick](a, 4usize)
    if picks_error != ok { ret (zero, TooLarge) }
    let (commands, commands_error) = mem.alloc[MenuCommand](a, 4usize)
    if commands_error != ok { ret (zero, TooLarge) }
    picks[0usize] = EditorPick { runtime: t.runtime, editor: editor, command: .Cut }
    picks[1usize] = EditorPick { runtime: t.runtime, editor: editor, command: .Copy }
    picks[2usize] = EditorPick { runtime: t.runtime, editor: editor, command: .Paste }
    picks[3usize] = EditorPick { runtime: t.runtime, editor: editor, command: .SelectAll }
    commands[0usize] = menu_command("Cut", widget.Submit { ctx: mem.cast[*void](&picks[0usize]), invoke: editor_pick })
    commands[1usize] = menu_command("Copy", widget.Submit { ctx: mem.cast[*void](&picks[1usize]), invoke: editor_pick })
    commands[2usize] = menu_command("Paste", widget.Submit { ctx: mem.cast[*void](&picks[2usize]), invoke: editor_pick })
    commands[3usize] = menu_command("Select all", widget.Submit { ctx: mem.cast[*void](&picks[3usize]), invoke: editor_pick })
    commands[0usize].enabled = can.cut
    commands[1usize].enabled = can.copy
    commands[2usize].enabled = can.paste
    commands[0usize].shortcut = "Ctrl+X"
    commands[1usize].shortcut = "Ctrl+C"
    commands[2usize].shortcut = "Ctrl+V"
    commands[3usize].shortcut = "Ctrl+A"
    let (at, pointed) = widget.context_point(t.runtime)
    let (made, made_error) = context_menu_of(a, key, t, editor, "Edit", commands[0usize..4usize], true, dismiss, at, pointed)
    ret (made, made_error)
}

fn context_show(ctx: *void, action: u32) -> err {
    if action != accessibility.ACTION_SHOW_MENU { ret ok }
    let show = mem.cast[*const widget.Submit](ctx)
    ret widget.fire_submit(*show)
}

fn context_hold(ctx: *void, gesture: widget.Gesture) -> err {
    ret ok
}

// A target that owns a context menu. It exposes Show menu and Controls, reports
// its open state, and on touch asks the shared runtime for the 500 ms long press.
// `content` supplies the target itself and `show` outlives the element.
fn context_target(a: *mem.Arena, key: widget.Key, t: *const control.Theme, role: accessibility.Role, label: str, menu_key: widget.Key, open: bool, show: *const widget.Submit, content: widget.Node) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    if touch && mem.address_of(t.runtime) != 0usize {
        let press_error = widget.long_press(t.runtime, key, show)
        if press_error != ok { ret (zero, press_error) }
    }
    var plate = style.defaults()
    if open {
        plate.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) }
        if touch {
            plate.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLowest) }
            plate.radius = t.tokens.radii.md
            plate.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 3.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[3usize]) }
        }
    }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = content
    let (inner, inner_error) = mem.alloc[widget.Node](a, 1usize)
    if inner_error != ok { ret (zero, TooLarge) }
    inner[0usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: zero, invoke: context_hold }, gestures: 1u8 | 4u8, enabled: true, focusable: false }, plate, body[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = accessibility.role_code(role)
    sem.label = label
    sem.actions = accessibility.ACTION_SHOW_MENU
    sem.controls = menu_key
    sem.on_action = widget.Change[u32] { ctx: mem.cast[*void](show), invoke: context_show }
    if open { sem.states = accessibility.STATE_SELECTED | accessibility.STATE_EXPANDED }
    ret (widget.semantics(0u64, sem, style.defaults(), inner[0usize..1usize]), ok)
}

fn context_scrim_piece(t: *const control.Theme, width: f32, height: f32) -> widget.Node {
    var dim = style.defaults()
    dim.width = style.Length { Px: width }
    dim.height = style.Length { Px: height }
    dim.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .Scrim), t.tokens.states.scrim) }
    ret widget.box(0u64, dim, zero)
}

// Four scrim rectangles leave the target and its 4px shadow exposed, so the
// in-layout target itself is the lifted preview without duplicating keyed nodes.
fn context_scrim_around(a: *mem.Arena, t: *const control.Theme, owner: widget.Key, top: widget.Node) -> (widget.Node, err) {
    if mem.address_of(t.runtime) == 0usize {
        let (made, made_error) = with_scrim(a, t, top)
        ret (made, made_error)
    }
    let (owner_bounds, has_target) = widget.bounds_for_key(t.runtime, owner)
    let surface = widget.surface_size(t.runtime)
    if !has_target || surface.width <= 0.0 || surface.height <= 0.0 {
        let (made, made_error) = with_scrim(a, t, top)
        ret (made, made_error)
    }
    var left = owner_bounds.x - 4.0
    var top_at = owner_bounds.y - 4.0
    var right = owner_bounds.x + owner_bounds.width + 4.0
    var bottom = owner_bounds.y + owner_bounds.height + 4.0
    if left < 0.0 { left = 0.0 }
    if top_at < 0.0 { top_at = 0.0 }
    if right > surface.width { right = surface.width }
    if bottom > surface.height { bottom = surface.height }
    let (pieces, pieces_error) = mem.alloc[widget.Node](a, 4usize)
    if pieces_error != ok { ret (zero, TooLarge) }
    pieces[0usize] = context_scrim_piece(t, surface.width, top_at)
    pieces[1usize] = context_scrim_piece(t, left, bottom - top_at)
    pieces[2usize] = context_scrim_piece(t, surface.width - right, bottom - top_at)
    pieces[3usize] = context_scrim_piece(t, surface.width, surface.height - bottom)
    let (layers, layers_error) = mem.alloc[widget.Node](a, 5usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = widget.overlay(0u64, widget.Overlay { anchor: 0u64, placement: .At, offset: zero, modal: false, dismiss: zero }, style.defaults(), pieces[0usize..1usize])
    layers[1usize] = widget.overlay(0u64, widget.Overlay { anchor: 0u64, placement: .At, offset: geometry.Point { x: 0.0, y: top_at }, modal: false, dismiss: zero }, style.defaults(), pieces[1usize..2usize])
    layers[2usize] = widget.overlay(0u64, widget.Overlay { anchor: 0u64, placement: .At, offset: geometry.Point { x: right, y: top_at }, modal: false, dismiss: zero }, style.defaults(), pieces[2usize..3usize])
    layers[3usize] = widget.overlay(0u64, widget.Overlay { anchor: 0u64, placement: .At, offset: geometry.Point { x: 0.0, y: bottom }, modal: false, dismiss: zero }, style.defaults(), pieces[3usize..4usize])
    layers[4usize] = top
    ret (widget.box(0u64, style.defaults(), layers[0usize..5usize]), ok)
}

// Touch context menu: 8 below its lifted target, under the target-preserving
// scrim. The target's `show` action normally toggles `open` on long press.
// Hosts may install `widget.set_long_press_feedback` for the boundary tick.
fn context_menu_touch_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, owner: widget.Key, label: str, commands: []const MenuCommand, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (floating, menu_error) = menu_at(a, key, t, owner, label, commands, true, dismiss, .Below, geometry.Point { x: 0.0, y: 8.0 }, 8.0, true)
    if menu_error != ok { ret (zero, menu_error) }
    let (made, made_error) = context_scrim_around(a, t, owner, floating)
    ret (made, made_error)
}

// ---- the Linux look, popup menu (worker l3, round 20) -----------------------------------------------------------------
// GtkPopoverMenu in libadwaita 1.5: `popover.menu > contents` in the popover colour (#ffffff, #383838), 12 px corners and 6 px
// round 32 high rows (6 px corners, 12 px sides) whose wash is the text colour at 10 % (19 % pressed); a section break is a 1 px
// line (#e1e1e1, #565656) with 6 px above and below; the accelerator is the text colour at 55 %, 12 px after the label; a
// disabled row is its label and accelerator at 55 %. The soft shadow round the surface is drawn by `linux_menu_shadow` (e.ui.linuxshadow_l2, fitted).
fn linux_menu_rule(t: *const control.Theme) -> paint.Color {
    if t.tokens.palette == .Dark { ret style.hex_raw(0x565656u32) }
    ret style.hex_raw(0xE1E1E1u32)
}

// A node as big as the panel it sits under (it fills its stack) that paints the shadow round it.
fn linux_menu_shadow(a: *mem.Arena, key: widget.Key, across: f32, down: f32) -> (widget.Node, err) {
    let (made, made_error) = linuxshadow.menu_node(a, across, down)
    if made_error != ok { ret (zero, made_error) }
    var node = made
    node.key = key
    node.style.position = .Absolute
    ret (node, ok)
}

type LinuxArrow = struct { arena: *mem.Arena, x: f32, face: paint.Color, rim: paint.Color }

fn linux_arrow_measure(ctx: *void, limits: ui_layout.Constraints) -> geometry.Size {
    ret geometry.Size { width: 0.0, height: 0.0 }
}

fn linux_arrow_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let arrow = mem.cast[*LinuxArrow](ctx)
    let cx = area.x + arrow.x
    let top = area.y - 13.0
    let edge: f32 = 1.4142135
    // the rim: the whole triangle; the face: the triangle one pixel inside, carried 2 px into the body so the seam is the face
    let (rim_path, rim_error) = geometry.path_builder(arrow.arena, 4usize, 4usize)
    if rim_error != ok { ret rim_error }
    var rim = rim_path
    try geometry.move_to(&rim, geometry.Point { x: cx, y: top })
    try geometry.line_to(&rim, geometry.Point { x: cx + 12.0, y: area.y })
    try geometry.line_to(&rim, geometry.Point { x: cx - 12.0, y: area.y })
    try geometry.close_path(&rim)
    try scene.push(b, scene.Command { FillPath: scene.FillPath { path: geometry.finish(&rim), brush: paint.Brush { Solid: arrow.rim } } })
    let (face_path, face_error) = geometry.path_builder(arrow.arena, 4usize, 4usize)
    if face_error != ok { ret face_error }
    var face = face_path
    let run = 12.0 - edge
    try geometry.move_to(&face, geometry.Point { x: cx, y: top + edge })
    try geometry.line_to(&face, geometry.Point { x: cx + run + 2.0, y: area.y + 2.0 })
    try geometry.line_to(&face, geometry.Point { x: cx - run - 2.0, y: area.y + 2.0 })
    try geometry.close_path(&face)
    ret scene.push(b, scene.Command { FillPath: scene.FillPath { path: geometry.finish(&face), brush: paint.Brush { Solid: arrow.face } } })
}

// Round 22 (lc): the arrow of a popover opened from a button (GTK's popover
// arrow). Its centre is `x` from the surface's left; the caller keeps that
// per-panel so an open submenu cannot inherit the root popover's arrow.
fn linux_menu_arrow(a: *mem.Arena, across: f32, down: f32, x: f32, face: paint.Color, rim: paint.Color) -> (widget.Node, err) {
    let (arrows, arrows_error) = mem.alloc[LinuxArrow](a, 1usize)
    if arrows_error != ok { ret (zero, TooLarge) }
    arrows[0usize] = LinuxArrow { arena: a, x: x, face: face, rim: rim }
    var fill = control.sized_style(across, down)
    fill.position = .Absolute
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&arrows[0usize]), measure: linux_arrow_measure, paint: linux_arrow_paint, state: widget.bytes_of[LinuxArrow](&arrows[0usize]) } }, style: fill, children: none }, ok)
}

fn linux_menu_row(a: *mem.Arena, item_key: widget.Key, submenu_key: widget.Key, t: *const control.Theme, c: *const MenuCommand, slotted: bool) -> (widget.Node, err) {
    let dark = t.tokens.palette == .Dark
    var state = control.control_state(t, item_key, c.enabled, false)
    if c.submenu_open { state.hovered = true }
    var ink = style.color(t.tokens, .Text)
    var wash: f32 = 0.0
    if state.hovered { wash = 0.1 }
    if state.pressed { wash = 0.19 }
    var tint = paint.rgba(0.0, 0.0, 0.0, 1.0)
    if dark { tint = paint.rgba(1.0, 1.0, 1.0, 1.0) } else { wash = wash * 0.8 }
    if !c.enabled {
        wash = 0.0
        ink = control.with_alpha(ink, ink.alpha * 0.55)
    }
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = control.with_alpha(tint, wash)
    look.foreground = ink
    look.border_width = 0.0
    look.opacity = 1.0
    look.radius = 6.0
    look.custom_padding = true
    look.padding = 12.0
    look.padding_y = 6.0
    look.min_height = 32.0
    look.min_width = 40.0
    let (parts, parts_error) = mem.alloc[widget.Node](a, 6usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var p = 0usize
    if slotted {
        // check and radio boxes are 18 across (14 and 2 round it), start 2 before the label column and end 6 short of the label
        var mark: widget.Node = widget.box(0u64, control.sized_style(18.0, 18.0), zero)
        if c.radio {
            var circle = control.sized_style(18.0, 18.0)
            circle.radius = 9.0
            circle.border = style.Border { width: 1.0, color: control.with_alpha(ink, ink.alpha * 0.236 / 0.8) }
            let (dot, dot_error) = mem.alloc[widget.Node](a, 1usize)
            if dot_error != ok { ret (zero, TooLarge) }
            var count = 0usize
            if c.checked {
                var centre = control.sized_style(8.0, 8.0)
                centre.radius = 4.0
                centre.background = paint.Brush { Solid: ink }
                dot[0usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(16.0, 16.0), control.widget_one_of(a, widget.box(0u64, centre, zero)))
                count = 1usize
            }
            mark = widget.aligned(0u64, .Center, .Center, circle, dot[0usize..count])
        } else if c.checked {
            let (tick, tick_error) = adwicon.icon(a, adwicon.object_select(), ink, 17.0)
            if tick_error != ok { ret (zero, tick_error) }
            mark = widget.aligned(0u64, .Center, .Center, control.sized_style(18.0, 18.0), control.widget_one_of(a, tick))
        }
        var slot_box = style.defaults()
        slot_box.margin = style.EdgeLengths { left: style.Length { Px: 0.0 - 2.0 }, top: style.Length { Px: 1.0 }, right: style.Length { Px: 6.0 }, bottom: style.Length { Px: 0.0 } }
        parts[p] = widget.box(0u64, slot_box, control.widget_one_of(a, mark))
        p += 1usize
    }
    var caption = control.text_options()
    caption.role = .Body
    caption.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, c.label, t, caption, ink)
    if said_error != ok { ret (zero, said_error) }
    let (wide, wide_error) = control.linux_label_width(a, t, caption, c.label)
    if wide_error != ok { ret (zero, wide_error) }
    parts[p] = widget.aligned(0u64, .Center, .Center, control.sized_style(wide, 19.0), control.widget_one_of(a, widget.padded(0u64, 0.0, 0.0, 0.0, 2.0, style.defaults(), control.mem_one_node(a, said))))
    p += 1usize
    parts[p] = widget.spacer(0u64, 1.0)
    p += 1usize
    let has_submenu = c.submenu.len != 0usize
    if c.shortcut.len > 0usize && !has_submenu {
        // a disabled row's accelerator is as faint as its label (55 % in all), not 55 % of that
        var faint = control.with_alpha(ink, ink.alpha * 0.55)
        if !c.enabled { faint = ink }
        let (keys_node, keys_error) = control.colored_text(a, 0u64, c.shortcut, t, caption, faint)
        if keys_error != ok { ret (zero, keys_error) }
        let (keys_wide, keys_wide_error) = control.linux_label_width(a, t, caption, c.shortcut)
        if keys_wide_error != ok { ret (zero, keys_wide_error) }
        let held = widget.aligned(0u64, .Center, .Center, control.sized_style(keys_wide, 19.0), control.widget_one_of(a, widget.padded(0u64, 0.0, 0.0, 0.0, 2.0, style.defaults(), control.mem_one_node(a, keys_node))))
        parts[p] = widget.padded(0u64, 12.0, 0.0, 0.0, 0.0, style.defaults(), control.widget_one_of(a, held))
        p += 1usize
    }
    if has_submenu {
        let (arrow, arrow_error) = adwicon.icon(a, adwicon.go_next(), control.with_alpha(ink, ink.alpha * 0.25 / 0.8), 16.0)
        if arrow_error != ok { ret (zero, arrow_error) }
        // the capture's chevron sits 2 px right of and 1 px below the icon's own box
        let seat = widget.positioned(0u64, 2.0, 1.0, style.defaults(), control.widget_one_of(a, arrow))
        parts[p] = widget.padded(0u64, 6.0, 0.0, 0.0, 0.0, style.defaults(), control.widget_one_of(a, widget.stack(0u64, control.sized_style(16.0, 16.0), control.widget_one_of(a, seat))))
        p += 1usize
    }
    var line_style = style.defaults()
    line_style.width = style.Length { Percent: 100.0 }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, line_style, parts[0usize..p])
    var sem_states = 0u32
    if c.checked { sem_states = accessibility.STATE_CHECKED }
    var semantic_role = 22u8
    if c.checkable || c.checked { semantic_role = accessibility.ROLE_MENU_ITEM_CHECKBOX }
    if c.radio { semantic_role = accessibility.ROLE_MENU_ITEM_RADIO }
    var sem_actions = 0u32
    var controls = 0u64
    var chosen = &c.action
    if has_submenu {
        sem_actions = accessibility.ACTION_SHOW_MENU
        controls = submenu_key
        chosen = &c.submenu_toggle
        if c.submenu_open { sem_states = sem_states | accessibility.STATE_EXPANDED }
    }
    let (made, made_error) = control.pressable_states(a, item_key, t, semantic_role, c.label, look, c.enabled, false, sem_states, sem_actions, controls, chosen, content)
    ret (made, made_error)
}
// ---- end the Linux look, popup menu -----------------------------------------------------------------------------------

// One command of a v2 menu (D975), keyed `item_key`, as `menu_panel` draws it.
fn menu_row_of(a: *mem.Arena, item_key: widget.Key, submenu_key: widget.Key, t: *const control.Theme, c: *const MenuCommand, slotted: bool, snap: f32) -> (widget.Node, err) {
    if t.tokens.profile == .CupertinoLike {
        let (cup, cup_error) = cupertino_menu_row(a, item_key, submenu_key, t, c, slotted)
        ret (cup, cup_error)
    }
    if t.tokens.profile == .Linux {
        let (linux, linux_error) = linux_menu_row(a, item_key, submenu_key, t, c, slotted)
        ret (linux, linux_error)
    }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var row_height = control.if_else(touch, 48.0, 32.0)
    if c.supporting.len > 0usize { row_height = control.if_else(touch, 56.0, 48.0) }
    // Android: 48 dp as the M3 menu item and Flutter's PopupMenuItem (md-menu draws 56); 72 with a supporting line.
    let android = t.tokens.profile == .MaterialLike
    if android {
        row_height = 48.0
        if c.supporting.len > 0usize { row_height = 72.0 }
    }
    let slot = control.if_else(touch, 24.0, 18.0)
    var gap = control.if_else(touch, 12.0, 8.0)
    // md-menu-item puts a 16 dp gap between its slots, not on both sides of the filler: the gaps are paddings below.
    if android { gap = 0.0 }
    var role: style.TextRole = .BodyMedium
    if touch { role = .BodyLarge }
    let line = style.text_style(t.tokens, role).line_height
    let surface_ink = style.color(t.tokens, .OnSurface)
    var state = control.control_state(t, item_key, c.enabled, false)
    if c.submenu_open { state.hovered = true }
    var ink = surface_ink
    if c.destructive { ink = style.color(t.tokens, .Error) }
    var muted = style.color(t.tokens, .OnSurfaceVariant)
    var mark_ink = surface_ink
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = control.with_alpha(surface_ink, control.state_opacity(t, state))
    if !c.enabled {
        ink = control.with_alpha(surface_ink, t.tokens.states.disabled_content)
        muted = ink
        mark_ink = ink
        look.background = control.with_alpha(ink, 0.0)
        // md-menu-item (Android): a disabled item's label is 30 % opaque, its icon and supporting text in on-surface-variant at 30 %.
        if t.tokens.profile == .MaterialLike {
            ink = control.with_alpha(surface_ink, 0.3)
            muted = control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.3)
            mark_ink = ink
        }
    }
    look.foreground = ink
    look.border_width = 0.0
    look.opacity = 1.0
    look.radius = 0.0
    look.custom_padding = true
    look.padding = 12.0
    // md-menu-item: 16 dp at both sides.
    if android { look.padding = 16.0 }
    var tallest = line
    if c.supporting.len > 0usize { tallest += style.text_style(t.tokens, .BodySmall).line_height }
    if slotted && slot > tallest { tallest = slot }
    look.padding_y = control.max_zero((row_height - tallest) * 0.5)
    look.min_height = row_height
    look.min_width = 24.0
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var p = 0usize
    if slotted {
        if c.radio && c.checked {
            let (mark, mark_error) = menu_radio_dot(a, mark_ink, slot)
            if mark_error != ok { ret (zero, mark_error) }
            parts[p] = mark
        } else if c.checked {
            let (mark, mark_error) = control.icon_square(a, mark_ink, .Check, slot)
            if mark_error != ok { ret (zero, mark_error) }
            parts[p] = mark
        } else if c.has_picture && !c.radio && !c.checkable {
            // a bitmap of the application's (v3's 16 by 16 menu pictures), in its own colours
            let (pic, pic_error) = control.image(a, 0u64, c.picture, 16.0, 16.0, .Contain, "")
            if pic_error != ok { ret (zero, pic_error) }
            let (pic_box, pic_box_error) = mem.alloc[widget.Node](a, 1usize)
            if pic_box_error != ok { ret (zero, TooLarge) }
            pic_box[0usize] = pic
            parts[p] = widget.aligned(0u64, .Center, .Center, control.sized_style(slot, slot), pic_box[0usize..1usize])
        } else if c.pictured && !c.radio && !c.checkable {
            var icon_ink = muted
            if c.destructive { icon_ink = ink }
            let (mark, mark_error) = control.icon_square(a, icon_ink, c.glyph, slot)
            if mark_error != ok { ret (zero, mark_error) }
            parts[p] = mark
        } else {
            parts[p] = widget.box(0u64, control.sized_style(slot, slot), zero)
        }
        if android {
            let (lead, lead_error) = mem.alloc[widget.Node](a, 1usize)
            if lead_error != ok { ret (zero, TooLarge) }
            lead[0usize] = parts[p]
            parts[p] = widget.padded(0u64, 0.0, 0.0, 16.0, 0.0, style.defaults(), lead[0usize..1usize])
        }
        p += 1usize
    }
    var caption = control.text_options()
    caption.role = role
    caption.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, c.label, t, caption, ink)
    if said_error != ok { ret (zero, said_error) }
    var words = said
    if c.supporting.len > 0usize {
        let (lines, lines_error) = mem.alloc[widget.Node](a, 2usize)
        if lines_error != ok { ret (zero, TooLarge) }
        lines[0usize] = said
        caption.role = .BodySmall
        let (note, note_error) = control.colored_text(a, 0u64, c.supporting, t, caption, muted)
        if note_error != ok { ret (zero, note_error) }
        lines[1usize] = note
        words = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), lines[0usize..2usize])
    }
    parts[p] = words
    p += 1usize
    parts[p] = widget.spacer(0u64, 1.0)
    p += 1usize
    let has_submenu = c.submenu.len != 0usize
    if c.shortcut.len > 0usize && (!touch || android) && !has_submenu {
        caption.role = .BodyMedium
        if android { caption.role = .LabelSmall }
        let (keys_node, keys_error) = control.colored_text(a, 0u64, c.shortcut, t, caption, muted)
        if keys_error != ok { ret (zero, keys_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = keys_node
        var before = 24.0 - gap
        if android { before = 16.0 }
        // Blink lays the shortcut out from the right edge of the unrounded row, then snaps the paint: `snap` is how far the box was widened to the pixel grid.
        var after: f32 = 0.0
        if android && snap > 0.0 { after = snap }
        parts[p] = widget.padded(0u64, before, 0.0, after, 0.0, style.defaults(), held[0usize..1usize])
        p += 1usize
    }
    if has_submenu {
        let (arrow, arrow_error) = control.icon_square(a, muted, .ChevronRight, slot)
        if arrow_error != ok { ret (zero, arrow_error) }
        parts[p] = arrow
        if android {
            let (tail, tail_error) = mem.alloc[widget.Node](a, 1usize)
            if tail_error != ok { ret (zero, TooLarge) }
            tail[0usize] = arrow
            parts[p] = widget.padded(0u64, 16.0, 0.0, 0.0, 0.0, style.defaults(), tail[0usize..1usize])
        }
        p += 1usize
    }
    var line_style = style.defaults()
    // Android: the menu is as wide as its widest row, not as wide as it may be.
    if !android { line_style.width = style.Length { Percent: 100.0 } }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: gap }, line_style, parts[0usize..p])
    var sem_states = 0u32
    if c.checked { sem_states = accessibility.STATE_CHECKED }
    var semantic_role = 22u8
    if c.checkable || c.checked { semantic_role = accessibility.ROLE_MENU_ITEM_CHECKBOX }
    if c.radio { semantic_role = accessibility.ROLE_MENU_ITEM_RADIO }
    var sem_actions = 0u32
    var controls = 0u64
    var chosen = &c.action
    if has_submenu {
        sem_actions = accessibility.ACTION_SHOW_MENU
        controls = submenu_key
        chosen = &c.submenu_toggle
        if c.submenu_open { sem_states = sem_states | accessibility.STATE_EXPANDED }
    }
    let (made, made_error) = control.pressable_states(a, item_key, t, semantic_role, c.label, look, c.enabled, false, sem_states, sem_actions, controls, chosen, content)
    ret (made, made_error)
}

// A compact touch submenu's first row: back to its parent page, with the
// submenu title in `title-small` after a 24px back arrow.
fn menu_back_row(a: *mem.Arena, key: widget.Key, return_key: widget.Key, t: *const control.Theme, label: str, action: *const widget.Submit) -> (widget.Node, err) {
    let ink = style.color(t.tokens, .OnSurface)
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let state = control.control_state(t, key, true, false)
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = control.with_alpha(ink, control.state_opacity(t, state))
    look.foreground = ink
    look.border_width = 0.0
    look.radius = 0.0
    look.custom_padding = true
    look.padding = 12.0
    look.padding_y = 12.0
    look.min_height = 48.0
    look.min_width = 24.0
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (arrow, arrow_error) = control.icon_square(a, muted, .ChevronLeft, 24.0)
    if arrow_error != ok { ret (zero, arrow_error) }
    parts[0usize] = arrow
    var caption = control.text_options()
    caption.role = .TitleSmall
    caption.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, label, t, caption, ink)
    if said_error != ok { ret (zero, said_error) }
    parts[1usize] = said
    var line_style = style.defaults()
    line_style.width = style.Length { Percent: 100.0 }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 12.0 }, line_style, parts[..])
    let (made, made_error) = control.pressable_states(a, key, t, 22u8, "Back", look, true, false, 0u32, accessibility.ACTION_COLLAPSE, return_key, action, content)
    ret (made, made_error)
}

// v2 (D975, docs/ux/components/Menu): `surface-container`, `radius-sm`, elevation
// 2, no border, `rim` above and below its commands; 200 to 320 wide with a pointer
// (112 to 280 on touch). A command is a full-width row 32 tall (48 touch), or
// 48 (56 touch) with a `body-small` supporting line, 12 at
// its sides, 8 between its parts (12 touch): the 18 leading slot (24 touch; a
// check in `on-surface`, reserved in every command once any is checked), the
// `body-medium` label (`body-large` touch) in `on-surface` (`error` when
// destructive) and, with a pointer, the shortcut in `body-medium`
// `on-surface-variant` at the end, at least 24 after the label; the `state-hover`
// layer of `on-surface` on every row. A disabled command is `on-surface` at 38%
// under no layer, and skipped by the arrows. A separator is a 1px
// `outline-variant` line with 4 above and below (8 touch); a group head is
// `label-medium` `on-surface-variant`, 12 in, 8 above and 4 below. A menu in the
// tree named `label`, its commands MenuItems (Checked when checked); the runtime
// moves the focus through them with Down and Up, wrapping, and Home and End. A
// command may open one submenu to its right, overlapping by 4 with its first row
// aligned to the parent row; Right opens, Left closes, and hover uses D1004's
// delay and safe triangle. At touch density the child replaces the parent page,
// led by a Back row and separator.
fn menu_panel(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, commands: []const MenuCommand, dismiss: *const widget.Submit, rim: f32, allow_submenus: bool, back_label: str, back_target: widget.Key, back: *const widget.Submit, arrow_x: f32) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var around = control.if_else(touch, 8.0, 4.0)
    let linux = t.tokens.profile == .Linux
    if linux { around = 6.0 }
    if touch && allow_submenus {
        var opened = commands.len
        var o = 0usize
        while o < commands.len {
            if commands[o].submenu_open {
                if opened != commands.len { ret (zero, TooLarge) }
                opened = o
            }
            o += 1usize
        }
        if opened != commands.len {
            let c = &commands[opened]
            if c.submenu.len == 0usize || c.submenu.len > 8usize { ret (zero, TooLarge) }
            let item_key = key + 1u64 + u64(opened)
            let submenu_key = key + 1024u64 + 16u64 * u64(opened)
            let (page, page_error) = menu_panel(a, submenu_key, t, c.label, c.submenu, &c.submenu_toggle, rim, false, c.label, item_key, &c.submenu_toggle, 0.0 - 1.0)
            ret (page, page_error)
        }
    }
    var slotted = false
    var k = 0usize
    while k < commands.len {
        if commands[k].checkable || commands[k].checked || commands[k].radio || commands[k].pictured || commands[k].has_picture { slotted = true }
        k += 1usize
    }
    var snap: f32 = 0.0
    var android_across: f32 = 0.0
    if t.tokens.profile == .MaterialLike {
        // md-menu is as wide as its widest row (16 sides, the 24 dp icon and 16 after it, the label, 16 before a trailing shortcut), 112 to 280.
        var body_caption = control.text_options()
        body_caption.role = .BodyLarge
        body_caption.wrap = .None
        var keys_caption = body_caption
        keys_caption.role = .LabelSmall
        android_across = 112.0
        var m = 0usize
        while m < commands.len {
            let cm = &commands[m]
            let (label_w, _label_fit, _label_base, label_error) = control.run_metrics_faced(a, t, body_caption, cm.label)
            if label_error != ok { ret (zero, label_error) }
            var row_w = 32.0 + label_w
            if slotted { row_w += 40.0 }
            if cm.shortcut.len > 0usize {
                let (keys_w, _keys_fit, _keys_base, keys_error) = control.run_metrics_faced(a, t, keys_caption, cm.shortcut)
                if keys_error != ok { ret (zero, keys_error) }
                row_w += 16.0 + keys_w
            }
            if row_w > android_across { android_across = row_w }
            m += 1usize
        }
        if android_across > 280.0 { android_across = 280.0 }
        // Blink paints the box on the pixel grid (a shaped width of 167.6 is 168 wide, with a sharp edge), not on a fraction of one.
        snap = math.floor[f32](android_across + 0.5) - android_across
        android_across += snap
    }
    let (rows, rows_error) = mem.alloc[widget.Node](a, 4usize * commands.len + 2usize)
    if rows_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if back_label.len > 0usize {
        let (back_row, back_error) = menu_back_row(a, key, back_target, t, back_label, back)
        if back_error != ok { ret (zero, back_error) }
        rows[n] = back_row
        n += 1usize
        let (lines, lines_error) = mem.alloc[widget.Node](a, 1usize)
        if lines_error != ok { ret (zero, TooLarge) }
        var rule = style.defaults()
        rule.width = style.Length { Percent: 100.0 }
        rule.height = style.Length { Px: t.tokens.sizes.divider }
        rule.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
        lines[0usize] = widget.box(0u64, rule, zero)
        let (rule_body, rule_body_error) = mem.alloc[widget.Node](a, 1usize)
        if rule_body_error != ok { ret (zero, TooLarge) }
        rule_body[0usize] = widget.padded(0u64, 0.0, 0.0, 0.0, around, style.defaults(), lines[..])
        var rule_sem: widget.Semantics = zero
        rule_sem.role = accessibility.ROLE_SEPARATOR
        rows[n] = widget.semantics(0u64, rule_sem, style.defaults(), rule_body[..])
        n += 1usize
    }
    var i = 0usize
    while i < commands.len {
        let c = &commands[i]
        let has_submenu = c.submenu.len != 0usize
        if has_submenu && (!allow_submenus || c.submenu.len > 8usize) { ret (zero, TooLarge) }
        if c.separated && i > 0usize {
            let (lines, lines_error) = mem.alloc[widget.Node](a, 1usize)
            if lines_error != ok { ret (zero, TooLarge) }
            var rule = style.defaults()
            rule.width = style.Length { Percent: 100.0 }
            rule.height = style.Length { Px: t.tokens.sizes.divider }
            rule.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
            if linux { rule.background = paint.Brush { Solid: linux_menu_rule(t) } }
            lines[0usize] = widget.box(0u64, rule, zero)
            let (rule_body, rule_body_error) = mem.alloc[widget.Node](a, 1usize)
            if rule_body_error != ok { ret (zero, TooLarge) }
            rule_body[0usize] = widget.padded(0u64, 0.0, around, 0.0, around, style.defaults(), lines[0usize..1usize])
            var rule_sem: widget.Semantics = zero
            rule_sem.role = accessibility.ROLE_SEPARATOR
            rows[n] = widget.semantics(0u64, rule_sem, style.defaults(), rule_body[0usize..1usize])
            n += 1usize
        }
        if c.head.len > 0usize {
            var heading = control.text_options()
            heading.role = .LabelMedium
            heading.wrap = .None
            let (head_node, head_error) = control.colored_text(a, 0u64, c.head, t, heading, style.color(t.tokens, .OnSurfaceVariant))
            if head_error != ok { ret (zero, head_error) }
            let (heads, heads_error) = mem.alloc[widget.Node](a, 1usize)
            if heads_error != ok { ret (zero, TooLarge) }
            heads[0usize] = head_node
            rows[n] = widget.padded(0u64, 12.0, 8.0, 12.0, 4.0, style.defaults(), heads[0usize..1usize])
            n += 1usize
        }
        let item_key = key + 1u64 + u64(i)
        let submenu_key = key + 1024u64 + 16u64 * u64(i)
        let (made, made_error) = menu_row_of(a, item_key, submenu_key, t, c, slotted, snap)
        if made_error != ok { ret (zero, made_error) }
        rows[n] = made
        n += 1usize
        if has_submenu {
            let (nested, nested_error) = menu_at(a, submenu_key, t, item_key, c.label, c.submenu, c.submenu_open, &c.submenu_toggle, .Right, geometry.Point { x: -4.0, y: -rim }, rim, false)
            if nested_error != ok { ret (zero, nested_error) }
            rows[n] = nested
            n += 1usize
        }
        i += 1usize
    }
    var raised = control.surface_options(t)
    raised.background = .SurfaceContainer
    raised.elevation = 2u8
    raised.radius = t.tokens.radii.sm
    raised.padding = 0.0
    if t.tokens.profile == .MaterialLike {
        // md-menu: 4 dp corners and the drawn level-2 shade (e.ui.matshade).
        raised.elevation = 0u8
        raised.radius = 4.0
    }
    var sheet_style = control.surface_style(t, raised)
    if t.tokens.profile == .MaterialLike {
        sheet_style.shade = 2u8
        sheet_style.width = style.Length { Px: android_across }
    }
    sheet_style.padding.top = style.Length { Px: rim }
    sheet_style.padding.bottom = style.Length { Px: rim }
    sheet_style.min_width = style.Length { Px: control.if_else(touch, 112.0, 200.0) }
    sheet_style.max_width = style.Length { Px: control.if_else(touch, 280.0, 320.0) }
    if t.tokens.profile == .CupertinoLike {
        sheet_style = control.cupertino_menu_sheet_style(t, rim)
        sheet_style.min_width = style.Length { Px: 190.0 }
        sheet_style.max_width = style.Length { Px: 320.0 }
    }
    var linux_across: f32 = 0.0
    var linux_down: f32 = 0.0
    if linux {
        // popover.menu > contents: the popover colour, 12 px corners, 6 px round the rows, 120 px at least.
        sheet_style = style.defaults()
        sheet_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceBright) }
        sheet_style.radius = 12.0
        let six = style.Length { Px: 6.0 }
        sheet_style.padding = style.EdgeLengths { left: six, top: six, right: six, bottom: six }
        sheet_style.min_width = style.Length { Px: 120.0 }
        // GTK sizes the surface from its rows: 6 round them, each row its label (and accelerator, check, arrow) between 12 px sides, 32
        // high, a section break 13. The same sum fixes the box here so the shadow node can be exactly as big.
        var caption = control.text_options()
        caption.role = .Body
        caption.wrap = .None
        var across: f32 = 108.0
        // the popover of a menu button is 133 wide in the capture whatever its rows ask for
        if arrow_x >= 0.0 { across = 121.0 }
        var down: f32 = 12.0
        var m = 0usize
        while m < commands.len {
            let cm = &commands[m]
            let (label_w, label_error) = control.linux_label_width(a, t, caption, cm.label)
            if label_error != ok { ret (zero, label_error) }
            var row_w = 24.0 + label_w
            if slotted { row_w += 22.0 }
            if cm.submenu.len != 0usize {
                row_w += 22.0
            } else if cm.shortcut.len > 0usize {
                let (keys_w, keys_error) = control.linux_label_width(a, t, caption, cm.shortcut)
                if keys_error != ok { ret (zero, keys_error) }
                row_w += 12.0 + keys_w
            }
            if row_w > across { across = row_w }
            down += 32.0
            if cm.separated && m > 0usize { down += 13.0 }
            m += 1usize
        }
        sheet_style.width = style.Length { Px: across + 12.0 }
        sheet_style.height = style.Length { Px: down }
        linux_across = across + 12.0
        linux_down = down
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, sheet_style, rows[0usize..n])
    if linux {
        let (shadow, shadow_error) = linux_menu_shadow(a, 0u64, linux_across, linux_down)
        if shadow_error != ok { ret (zero, shadow_error) }
        let (layers, layers_error) = mem.alloc[widget.Node](a, 3usize)
        if layers_error != ok { ret (zero, TooLarge) }
        layers[0usize] = shadow
        layers[1usize] = column[0usize]
        var layer_count = 2usize
        if arrow_x >= 0.0 {
            let face = style.color(t.tokens, .SurfaceBright)
            let (pointer, pointer_error) = linux_menu_arrow(a, linux_across, linux_down, arrow_x, face, paint.rgba(face.red * 0.86, face.green * 0.86, face.blue * 0.86, 1.0))
            if pointer_error != ok { ret (zero, pointer_error) }
            layers[2usize] = pointer
            layer_count = 3usize
        }
        column[0usize] = widget.stack(0u64, control.sized_style(linux_across, linux_down), layers[0usize..layer_count])
    }
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: zero, cancel_action: *dismiss, keys: zero }, style.defaults(), column[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 21u8
    sem.label = label
    ret (widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

// A menu button: an outlined button keyed `key` firing `toggle`, with the menu
// (keyed `key + 1`, its items `key + 2 + index`) below it while `open`; the button
// says expanded and offers the menu in the tree.
fn menu_button(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const MenuItem, open: bool, toggle: *const widget.Submit) -> (widget.Node, err) {
    let look = style.resolve(t.tokens, .Outlined, control.control_state(t, key, true, false))
    var caption = control.text_options()
    caption.role = .Label
    caption.wrap = .None
    let (label_node, label_error) = control.colored_text(a, 0u64, label, t, caption, look.foreground)
    if label_error != ok { ret (zero, label_error) }
    var states = 0u32
    if open { states = accessibility.STATE_EXPANDED }
    let (head, head_error) = control.pressable_states(a, key, t, 3u8, label, look, true, false, states, accessibility.ACTION_SHOW_MENU, key + 1u64, toggle, label_node)
    if head_error != ok { ret (zero, head_error) }
    var arrow_x: f32 = 0.0 - 1.0
    if t.tokens.profile == .Linux && open {
        let (label_width, label_width_error) = control.linux_label_width(a, t, caption, label)
        if label_width_error != ok { ret (zero, label_width_error) }
        var end = t.tokens.spacing.md
        if look.padding > 0.0 || look.custom_padding { end = look.padding }
        var start = end
        if look.padding_start > 0.0 { start = look.padding_start }
        arrow_x = start + label_width * 0.5
    }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = head
    let (opened, opened_error) = menu_arrow(a, key + 1u64, t, key, label, items, open, toggle, arrow_x)
    if opened_error != ok { ret (zero, opened_error) }
    parts[1usize] = opened
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..2usize]), ok)
}

// What a dialog button means: the default one is filled and Enter, the cancel one
// is Escape and the dismiss, a destructive one is in the error colour, a plain one
// is just a button.
type DialogAction = enum u8 { Plain, Default, Cancel, Destructive }
type DialogButton = struct { label: str, action: widget.Submit, kind: DialogAction }

// An alert dialog: a dialog whose content is a message (keyed `key + 2`), the
// dialog described by it.
// v2 (D977, docs/ux/components/Dialog): the message in `body-medium`
// `on-surface-variant`.
fn alert_dialog(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, message: str, buttons: []const DialogButton, open: bool) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var words = control.text_options()
    words.role = .BodyMedium
    var message_ink = style.color(t.tokens, .OnSurfaceVariant)
    if t.tokens.profile == .Windows { message_ink = style.color(t.tokens, .Text) }
    if t.tokens.profile == .CupertinoLike {
        // The alert's message: 13 pt, centred, in the label colour.
        message_ink = style.color(t.tokens, .Text)
        words.size = 13.0
        words.align = .Center
    }
    let (message_node, message_error) = control.colored_text(a, key + 2u64, message, t, words, message_ink)
    if message_error != ok { ret (zero, message_error) }
    let (made, made_error) = dialog_as(a, key, t, title, message_node, buttons, open, true, accessibility.ROLE_ALERT_DIALOG)
    ret (made, made_error)
}

// The scrim under a modal overlay (D977): `scrim` at the scrim opacity across the
// window, an overlay of its own under `top`; a press on it misses the modal
// overlay, which dismisses it.
fn with_scrim(a: *mem.Arena, t: *const control.Theme, top: widget.Node) -> (widget.Node, err) {
    let (made, made_error) = with_scrim_share(a, t, top, 1.0)
    ret (made, made_error)
}

// (D1430) `with_scrim` with the scrim at `share` of its opacity.
fn with_scrim_share(a: *mem.Arena, t: *const control.Theme, top: widget.Node, share: f32) -> (widget.Node, err) {
    var dim = style.defaults()
    dim.width = style.Length { Percent: 100.0 }
    dim.height = style.Length { Percent: 100.0 }
    dim.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .Scrim), t.tokens.states.scrim * share) }
    let (dims, dims_error) = mem.alloc[widget.Node](a, 1usize)
    if dims_error != ok { ret (zero, TooLarge) }
    dims[0usize] = widget.box(0u64, dim, zero)
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = widget.overlay(0u64, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: false, dismiss: zero }, style.defaults(), dims[0usize..1usize])
    layers[1usize] = top
    ret (widget.box(0u64, style.defaults(), layers[0usize..2usize]), ok)
}

// A dialog: a modal overlay in the middle of the window, a card of the title (a
// heading keyed `key + 1`), the caller's content and the buttons in a row keyed
// `key + 3 + index`, placed only while `open`; a modal dialog in the tree labelled
// by the title and, when `described`, described by the content's key `key + 2`.
// The buttons outlive the frame.
// v2 (D977, docs/ux/components/Dialog): over a `scrim` at 32% across the window,
// the card is `surface-container-high`, `radius-xl`, elevation 3, no border, 24
// all round, 280 to 560 wide; the `headline-small` `on-surface` title (a level-2
// heading), 16 above the content, 8 above the actions at the end 8 apart -- the
// default a filled button, a destructive one filled in `error`, the others text
// buttons, all at the control height.
// The buttons stand in array order; `dialog_host_order` (D1049) orders them for
// the host and `dialog_scrolled` (D1050) adds the scroll dividers.
fn dialog(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, open: bool, described: bool) -> (widget.Node, err) {
    let (made, made_error) = dialog_as(a, key, t, title, content, buttons, open, described, 23u8)
    ret (made, made_error)
}

fn dialog_host_order(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, default_first: bool, open: bool, described: bool) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (ordered, ordered_error) = mem.alloc[DialogButton](a, buttons.len)
    if ordered_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    var group = 0usize
    while group < 3usize {
        var i = 0usize
        while i < buttons.len {
            let primary = buttons[i].kind == .Default
            let cancel = buttons[i].kind == .Cancel
            var wanted = (!primary && !cancel && group == 0usize) || (cancel && group == 1usize) || (primary && group == 2usize)
            if default_first { wanted = (primary && group == 0usize) || (!primary && !cancel && group == 1usize) || (cancel && group == 2usize) }
            if wanted {
                ordered[n] = buttons[i]
                n += 1usize
            }
            i += 1usize
        }
        group += 1usize
    }
    let (made, made_error) = dialog(a, key, t, title, content, ordered[0usize..n], true, described)
    ret (made, made_error)
}

fn dialog_scrolled(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, scrolled_above: bool, scrolled_below: bool, open: bool, described: bool) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if scrolled_above {
        let (rule, rule_error) = control.divider(a, 0u64, t, .Horizontal, 0.0)
        if rule_error != ok { ret (zero, rule_error) }
        parts[n] = rule
        n += 1usize
    }
    parts[n] = content
    n += 1usize
    if scrolled_below {
        let (rule, rule_error) = control.divider(a, 0u64, t, .Horizontal, 0.0)
        if rule_error != ok { ret (zero, rule_error) }
        parts[n] = rule
        n += 1usize
    }
    var full = style.defaults()
    full.width = style.Length { Percent: 100.0 }
    let divided = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, full, parts[0usize..n])
    let (made, made_error) = dialog(a, key, t, title, divided, buttons, true, described)
    ret (made, made_error)
}

fn dialog_state(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, open: bool, described: bool, busy: bool) -> (widget.Node, err) {
    let (made, made_error) = dialog_as_state(a, key, t, title, content, buttons, open, described, 23u8, busy, zero, false, .Info, false)
    ret (made, made_error)
}

fn dialog_with_icon(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, icon: control.GlyphKind, destructive: bool, open: bool, described: bool) -> (widget.Node, err) {
    let (made, made_error) = dialog_as_state(a, key, t, title, content, buttons, open, described, 23u8, false, zero, true, icon, destructive)
    ret (made, made_error)
}

// A basic dialog with an explicit fallback used by Escape and its scrim when
// the button list has no Cancel action.
fn dialog_dismissable(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, open: bool, described: bool, busy: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let (made, made_error) = dialog_as_state(a, key, t, title, content, buttons, open, described, 23u8, busy, *dismiss, false, .Info, false)
    ret (made, made_error)
}

fn dialog_as(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, open: bool, described: bool, semantic_role: u8) -> (widget.Node, err) {
    let (made, made_error) = dialog_as_state(a, key, t, title, content, buttons, open, described, semantic_role, false, zero, false, .Info, false)
    ret (made, made_error)
}

fn dialog_as_state(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, open: bool, described: bool, semantic_role: u8, busy: bool, fallback: widget.Submit, has_icon: bool, icon: control.GlyphKind, destructive_icon: bool) -> (widget.Node, err) {
    let (made, made_error) = dialog_as_look(a, key, t, title, content, buttons, open, described, semantic_role, busy, fallback, has_icon, icon, destructive_icon, .HeadlineSmall, .OnSurface)
    ret (made, made_error)
}

// (D1369) A dismissable dialog whose title is a `label-medium` label in
// `on-surface-variant` (the pickers' "Select date" and "Select time").
fn dialog_labelled(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let (made, made_error) = dialog_as_look(a, key, t, title, content, buttons, true, false, 23u8, false, *dismiss, false, .Info, false, .LabelMedium, .OnSurfaceVariant)
    ret (made, made_error)
}

// (D1369) `dialog_as_state` with the title's role and colour.
// (D1430, docs/ux/components/Dialog, motion) It enters over `duration-medium-4`
// on the emphasized-decelerate curve, the scrim fading in and the card fading
// and scaling up from 90%, in a box keyed `key + 8192` there open or shut;
// leaving is at once.
fn dialog_as_look(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, open: bool, described: bool, semantic_role: u8, busy: bool, fallback: widget.Submit, has_icon: bool, icon: control.GlyphKind, destructive_icon: bool, title_role: style.TextRole, title_ink: style.ColorRole) -> (widget.Node, err) {
    if t.tokens.profile == .Windows {
        let (windowed, windowed_error) = dialog_windows(a, key, t, title, content, buttons, open, described, semantic_role, busy, fallback, has_icon, icon)
        ret (windowed, windowed_error)
    }
    if t.tokens.profile == .CupertinoLike {
        let (cup, cup_error) = dialog_cupertino(a, key, t, title, content, buttons, open, described, semantic_role, busy, fallback)
        ret (cup, cup_error)
    }
    if t.tokens.profile == .Linux {
        let (linux, linux_error) = dialog_linux(a, key, t, title, content, buttons, open, described, semantic_role, busy, fallback)
        ret (linux, linux_error)
    }
    let entering = opening_share_over(t, key, open, t.tokens.durations.medium4)
    if !open { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
    var submit: widget.Submit = zero
    var cancel: widget.Submit = zero
    let (row, row_error) = mem.alloc[widget.Node](a, buttons.len)
    if row_error != ok { ret (zero, TooLarge) }
    var idle: []widget.Submit = zero
    if busy {
        let (made_idle, idle_error) = mem.alloc[widget.Submit](a, 1usize)
        if idle_error != ok { ret (zero, TooLarge) }
        made_idle[0usize] = widget.Submit { ctx: zero, invoke: zero }
        idle = made_idle
    }
    var i = 0usize
    while i < buttons.len {
        let button_key = key + 3u64 + u64(i)
        var options = control.button_options()
        options.variant = .Plain
        if buttons[i].kind == .Default {
            options.variant = .Filled
            options.loading = busy
            if !busy { submit = buttons[i].action }
        }
        // M3 dialog actions are all text buttons.
        if t.tokens.profile == .MaterialLike && buttons[i].kind != .Destructive { options.variant = .Plain }
        if buttons[i].kind == .Destructive { options.variant = .Danger }
        if buttons[i].kind == .Cancel && !busy { cancel = buttons[i].action }
        if busy && buttons[i].kind != .Default { options.enabled = false }
        var action = &buttons[i].action
        if busy { action = &idle[0usize] }
        let (pressed, pressed_error) = control.button(a, button_key, t, buttons[i].label, action, options)
        if pressed_error != ok { ret (zero, pressed_error) }
        row[i] = pressed
        i += 1usize
    }
    if !busy && !widget.submit_set(cancel.invoke) && widget.submit_set(fallback.invoke) { cancel = fallback }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var heading = control.text_options()
    heading.role = title_role
    // M3: the dialog headline is `headline-small` (md.comp.dialog.headline).
    if t.tokens.profile == .MaterialLike && title_role == .TitleLarge { heading.role = .HeadlineSmall }
    if has_icon { heading.align = .Center }
    let (title_node, title_error) = control.colored_text(a, key + 1u64, title, t, heading, style.color(t.tokens, title_ink))
    if title_error != ok { ret (zero, title_error) }
    let (titled, titled_error) = mem.alloc[widget.Node](a, 1usize)
    if titled_error != ok { ret (zero, TooLarge) }
    titled[0usize] = title_node
    var title_sem: widget.Semantics = zero
    title_sem.role = 25u8
    title_sem.label = title
    title_sem.level = 2u8
    parts[0usize] = widget.semantics(0u64, title_sem, style.defaults(), titled[0usize..1usize])
    if has_icon {
        var well_fill: style.ColorRole = .SecondaryContainer
        var well_ink: style.ColorRole = .OnSecondaryContainer
        if destructive_icon {
            well_fill = .ErrorContainer
            well_ink = .OnErrorContainer
        }
        var icon_color = style.color(t.tokens, well_ink)
        if t.tokens.profile == .MaterialLike && !destructive_icon { icon_color = style.color(t.tokens, .Secondary) }
        let (mark, mark_error) = control.icon_square(a, icon_color, icon, 24.0)
        if mark_error != ok { ret (zero, mark_error) }
        let (mark_body, mark_body_error) = mem.alloc[widget.Node](a, 1usize)
        if mark_body_error != ok { ret (zero, TooLarge) }
        mark_body[0usize] = mark
        var well = control.sized_style(40.0, 40.0)
        well.radius = 20.0
        well.background = paint.Brush { Solid: style.color(t.tokens, well_fill) }
        // md-dialog: the icon stands alone, 24 dp in `secondary`, with no well.
        if t.tokens.profile == .MaterialLike {
            well = control.sized_style(24.0, 24.0)
            well.margin.top = style.Length { Px: 1.0 }
            well.background = paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 0.0) }
        }
        let icon_well = widget.aligned(0u64, .Center, .Center, well, mark_body[0usize..1usize])
        let (header, header_error) = mem.alloc[widget.Node](a, 2usize)
        if header_error != ok { ret (zero, TooLarge) }
        header[0usize] = icon_well
        header[1usize] = parts[0usize]
        var header_gap: f32 = 16.0
        // (Android: the card stretches the header; a 100 % width would make the card as wide as its window.)
        var header_style = style.defaults()
        if t.tokens.profile == .MaterialLike {
            header_gap = 15.0
        } else {
            header_style.width = style.Length { Percent: 100.0 }
        }
        parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Center, gap: header_gap }, header_style, header[0usize..2usize])
    }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = content
    var content_top: f32 = 16.0
    // md-dialog (measured on its capture): the supporting text starts 23 below the headline, not the 16 of the Neper default.
    if t.tokens.profile == .MaterialLike { content_top = 24.0 }
    parts[1usize] = widget.padded(0u64, 0.0, content_top, 0.0, 0.0, style.defaults(), held[0usize..1usize])
    var actions_style = style.defaults()
    actions_style.padding.top = style.Length { Px: 8.0 }
    // md-dialog: 24 dp between the content and the actions.
    // The capture's panel ends 1 further under the buttons than the 24 of the card's padding.
    if t.tokens.profile == .MaterialLike {
        actions_style.padding.top = style.Length { Px: 24.0 }
        actions_style.padding.bottom = style.Length { Px: 0.0 }
    }
    parts[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .End, cross: .Center, gap: 8.0 }, actions_style, row[0usize..buttons.len])
    var raised = control.surface_options(t)
    raised.background = .SurfaceContainerHigh
    raised.elevation = 3u8
    raised.radius = t.tokens.radii.xl
    raised.padding = 24.0
    // Android: the level-3 shade is drawn (e.ui.matshade), not the offset copy.
    if t.tokens.profile == .MaterialLike { raised.elevation = 0u8 }
    var card_style = control.surface_style(t, raised)
    // md-dialog draws no shadow of its own (the surface is tonal over the scrim; its capture shows none): the shade stays off.
    card_style.min_width = style.Length { Px: 280.0 }
    card_style.max_width = style.Length { Px: 560.0 }
    // Neper dark: the panel (#292A2F) is 1.4:1 on the scrim and its shadow does not read on dark, so it takes the frame ink as an edge.
    if t.tokens.palette == .Dark && t.tokens.profile == .Neper { card_style.border = style.Border { width: 1.0, color: style.frame_ink(t.tokens) } }
    let (card, card_error) = mem.alloc[widget.Node](a, 1usize)
    if card_error != ok { ret (zero, TooLarge) }
    card[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, card_style, parts[0usize..3usize])
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: submit, cancel_action: cancel, keys: zero }, style.defaults(), card[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = semantic_role
    sem.label = title
    sem.states = accessibility.STATE_MODAL
    if busy { sem.states = sem.states | accessibility.STATE_BUSY }
    sem.labelled_by = key + 1u64
    if described { sem.described_by = key + 2u64 }
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    var outside = cancel
    if semantic_role == accessibility.ROLE_ALERT_DIALOG { outside = widget.Submit { ctx: zero, invoke: zero } }
    let (scaled, scaled_error) = scaled_in(a, t, framed[0usize], entering, 0.9)
    if scaled_error != ok { ret (zero, scaled_error) }
    framed[0usize] = scaled
    let (made, made_error) = with_scrim_share(a, t, widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: true, dismiss: outside }, style.defaults(), framed[0usize..1usize]), entering)
    if made_error != ok { ret (zero, made_error) }
    let (dialog_held, dialog_held_error) = mem.alloc[widget.Node](a, 1usize)
    if dialog_held_error != ok { ret (zero, TooLarge) }
    dialog_held[0usize] = made
    ret (widget.box(key + 8192u64, style.defaults(), dialog_held[0usize..1usize]), ok)
}

// Below the medium window threshold a form dialog becomes a full-window surface
// with a 56px Close/title/Save bar; larger sizes keep the ordinary dialog.
fn dialog_adaptive(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, open: bool, described: bool, size: style.SizeClass) -> (widget.Node, err) {
    if size != .Compact {
        let (made, made_error) = dialog(a, key, t, title, content, buttons, open, described)
        ret (made, made_error)
    }
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var submit: widget.Submit = zero
    var cancel: widget.Submit = zero
    var submit_index = 0usize
    var cancel_index = 0usize
    var i = 0usize
    while i < buttons.len {
        if buttons[i].kind == .Default {
            submit = buttons[i].action
            submit_index = i
        }
        if buttons[i].kind == .Cancel {
            cancel = buttons[i].action
            cancel_index = i
        }
        i += 1usize
    }
    if !widget.submit_set(submit.invoke) || !widget.submit_set(cancel.invoke) { ret (zero, TooLarge) }
    let (bar, bar_error) = mem.alloc[widget.Node](a, 4usize)
    if bar_error != ok { ret (zero, TooLarge) }
    let (close, close_error) = control.glyph_button(a, key + 2u64, t, .Cross, "Close", &buttons[cancel_index].action, 48.0, 24.0)
    if close_error != ok { ret (zero, close_error) }
    bar[0usize] = close
    var heading = control.text_options()
    heading.role = .TitleLarge
    heading.wrap = .None
    let (title_node, title_error) = control.colored_text(a, key + 1u64, title, t, heading, style.color(t.tokens, .OnSurface))
    if title_error != ok { ret (zero, title_error) }
    let (titled, titled_error) = mem.alloc[widget.Node](a, 1usize)
    if titled_error != ok { ret (zero, TooLarge) }
    titled[0usize] = title_node
    var title_sem: widget.Semantics = zero
    title_sem.role = 25u8
    title_sem.label = title
    title_sem.level = 2u8
    bar[1usize] = widget.semantics(0u64, title_sem, style.defaults(), titled[0usize..1usize])
    bar[2usize] = widget.spacer(0u64, 1.0)
    var save_options = control.button_options()
    save_options.variant = .Plain
    let (save, save_error) = control.button(a, key + 3u64 + u64(submit_index), t, buttons[submit_index].label, &buttons[submit_index].action, save_options)
    if save_error != ok { ret (zero, save_error) }
    bar[3usize] = save
    var bar_style = style.defaults()
    bar_style.width = style.Length { Percent: 100.0 }
    bar_style.height = style.Length { Px: 56.0 }
    bar_style.padding.left = style.Length { Px: 4.0 }
    bar_style.padding.right = style.Length { Px: 8.0 }
    let (page, page_error) = mem.alloc[widget.Node](a, 2usize)
    if page_error != ok { ret (zero, TooLarge) }
    page[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, bar_style, bar[0usize..4usize])
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = content
    page[1usize] = widget.padded(0u64, 16.0, 8.0, 16.0, 16.0, style.defaults(), held[0usize..1usize])
    var surface = style.defaults()
    surface.width = style.Length { Percent: 100.0 }
    surface.height = style.Length { Percent: 100.0 }
    surface.background = paint.Brush { Solid: style.color(t.tokens, .Surface) }
    let column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, surface, page[0usize..2usize])
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = column
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: submit, cancel_action: cancel, keys: zero }, style.defaults(), body[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 23u8
    sem.label = title
    sem.states = accessibility.STATE_MODAL
    sem.labelled_by = key + 1u64
    if described { sem.described_by = key + 2u64 }
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    ret (widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: true, dismiss: cancel }, style.defaults(), framed[0usize..1usize]), ok)
}

// -------------------------------------------- transient presentation (D841, P2-09)

// The surface a popup stands on.
// v2 (D976, docs/ux/components/Popup): `surface-container`, `radius-sm`, elevation
// 2, no border, 4 above and below the content and none at the sides (its rows
// run edge to edge), 200 to 480 wide.
fn popup_surface(a: *mem.Arena, t: *const control.Theme, content: widget.Node) -> (widget.Node, err) {
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = content
    var raised = control.surface_options(t)
    raised.background = .SurfaceContainer
    raised.elevation = 2u8
    raised.radius = t.tokens.radii.sm
    raised.padding = 0.0
    var plate = control.surface_style(t, raised)
    plate.padding.top = style.Length { Px: 4.0 }
    plate.padding.bottom = style.Length { Px: 4.0 }
    plate.min_width = style.Length { Px: 200.0 }
    plate.max_width = style.Length { Px: 480.0 }
    ret (widget.box(0u64, plate, body[0usize..1usize]), ok)
}

// The offset that stands an overlay `gap` off its anchor on the side `placement`
// names (D976).
fn gap_offset(placement: widget.Placement, gap: f32) -> geometry.Point {
    if placement == .Above || placement == .AboveCenter || placement == .AboveMatch { ret geometry.Point { x: 0.0, y: 0.0 - gap } }
    if placement == .Right { ret geometry.Point { x: gap, y: 0.0 } }
    if placement == .Left { ret geometry.Point { x: 0.0 - gap, y: 0.0 } }
    if placement == .Center || placement == .At { ret geometry.Point { x: 0.0, y: 0.0 } }
    ret geometry.Point { x: 0.0, y: gap }
}

// A popup: the content on a raised surface placed against `anchor` (keyed
// `key`), non-modal -- presses elsewhere pass through and nothing closes it but
// the caller -- placed only while `open`. A group in the tree. The v2 popup of
// D976 below, unnamed.
fn popup(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, placement: widget.Placement, content: widget.Node, open: bool) -> (widget.Node, err) {
    let (made, made_error) = popup_of(a, key, t, anchor, placement, "", content, open)
    ret (made, made_error)
}

// (D1256) A search suggestion (its label, optional meta and what running it
// does) and a named group of them ("Recent", "Files").
type SearchSuggestion = struct { label: str, meta: str, action: widget.Submit }
type SearchGroup = struct { title: str, suggestions: []const SearchSuggestion }

// (D1256) The first byte range of `label` matching `query` ignoring ASCII case.
fn match_range(label: str, query: str) -> (usize, usize, bool) {
    if query.len == 0usize || query.len > label.len { ret (0usize, 0usize, false) }
    var at = 0usize
    while at + query.len <= label.len {
        var k = 0usize
        while k < query.len {
            var x = label[at + k]
            var y = query[k]
            if x >= 65u8 && x <= 90u8 { x += 32u8 }
            if y >= 65u8 && y <= 90u8 { y += 32u8 }
            if x != y { break }
            k += 1usize
        }
        if k == query.len { ret (at, at + query.len, true) }
        at += 1usize
    }
    ret (0usize, 0usize, false)
}

// (D1263) A search view's rows: the groups, the count or no-results line and
// the fallback row, keyed as `search_view` says.
fn search_rows(a: *mem.Arena, key: widget.Key, t: *const control.Theme, query: str, groups: []const SearchGroup, fallback_label: str, fallback: *const widget.Submit) -> (widget.Node, err) {
    var total = 0usize
    var g = 0usize
    while g < groups.len {
        total += groups[g].suggestions.len
        g += 1usize
    }
    // Suggestion keys are `key + 1 + row`, while `key + 4096` and `key + 4097` are the
    // fallback and status rows; a longer list would duplicate those keys (#781).
    if total > 4095usize { ret (zero, TooLarge) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, total + groups.len + 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    var row = 0usize
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    g = 0usize
    while g < groups.len {
        if groups[g].suggestions.len > 0usize && groups[g].title.len > 0usize {
            var head = control.text_options()
            head.role = .TitleSmall
            head.wrap = .None
            let (title, title_error) = control.colored_text(a, 0u64, groups[g].title, t, head, muted)
            if title_error != ok { ret (zero, title_error) }
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = title
            parts[n] = widget.padded(0u64, 16.0, 12.0, 16.0, 4.0, style.defaults(), held[0usize..1usize])
            n += 1usize
        }
        var k = 0usize
        while k < groups[g].suggestions.len {
            let it = &groups[g].suggestions[k]
            let (from, to, found) = match_range(it.label, query)
            var start = 0usize
            var end = 0usize
            if found {
                start = from
                end = to
            }
            let (made, made_error) = popup_row_match(a, key + 1u64 + u64(row), t, it.label, start, end, it.meta, &it.action)
            if made_error != ok { ret (zero, made_error) }
            parts[n] = made
            n += 1usize
            row += 1usize
            k += 1usize
        }
        g += 1usize
    }
    // The count, or the empty line in its place.
    let (count_bytes, count_error) = mem.alloc[u8](a, 40usize + query.len)
    if count_error != ok { ret (zero, TooLarge) }
    var said_len = 0usize
    if total == 0usize {
        said_len = control.copy_text(count_bytes, "No results for “")
        said_len += control.copy_text(count_bytes[said_len..count_bytes.len], query)
        said_len += control.copy_text(count_bytes[said_len..count_bytes.len], "”")
        let (none_node, none_error) = popup_empty(a, key + 4097u64, t, count_bytes[0usize..said_len])
        if none_error != ok { ret (zero, none_error) }
        parts[n] = none_node
        n += 1usize
    } else {
        said_len = control.write_i64(count_bytes, i64(total))
        if total == 1usize {
            said_len += control.copy_text(count_bytes[said_len..count_bytes.len], " suggestion")
        } else {
            said_len += control.copy_text(count_bytes[said_len..count_bytes.len], " suggestions")
        }
        var status: widget.Semantics = zero
        status.role = 26u8
        status.label = count_bytes[0usize..said_len]
        status.live = 1u8
        parts[n] = widget.semantics(key + 4097u64, status, style.defaults(), zero)
        n += 1usize
    }
    if fallback_label.len > 0usize && mem.address_of(fallback) != 0usize {
        let (last_row, last_error) = popup_footer(a, key + 4096u64, t, fallback_label, fallback)
        if last_error != ok { ret (zero, last_error) }
        parts[n] = last_row
        n += 1usize
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), parts[0usize..n]), ok)
}

// (D1263, docs/ux/components/SearchBar, search view, full screen) The view on a
// compact window (below 600 wide): a modal overlay (keyed `key`) filling the
// window on `surface-container-high`, square and flat; a 72 header holding a
// Back icon button (keyed `key + 8192`, firing `back`, named "Back") 4 in, and
// the caller's `field` filling the rest, 16 at the end; a 1px `outline-variant`
// divider; then the rows as the docked view has them. Escape and Back both
// fire `back`. A listbox named `label`.
fn search_view_full(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, field: widget.Node, query: str, groups: []const SearchGroup, fallback_label: str, fallback: *const widget.Submit, open: bool, back: *const widget.Submit) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var window = geometry.Size { width: 360.0, height: 640.0 }
    if mem.address_of(t.runtime) != 0usize {
        let known = widget.surface_size(t.runtime)
        if known.width > 0.0 && known.height > 0.0 { window = known }
    }
    let (rows_node, rows_error) = search_rows(a, key, t, query, groups, fallback_label, fallback)
    if rows_error != ok { ret (zero, rows_error) }
    let (head, head_error) = mem.alloc[widget.Node](a, 2usize)
    if head_error != ok { ret (zero, TooLarge) }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var side = t.tokens.sizes.control_md
    if touch { side = t.tokens.sizes.target_touch }
    let (back_button, back_error) = control.glyph_action(a, key + 8192u64, t, .ArrowBack, "Back", back, side, t.tokens.sizes.icon_md, style.color(t.tokens, .OnSurfaceVariant), true, 0u32, 0u32, 0u64)
    if back_error != ok { ret (zero, back_error) }
    head[0usize] = back_button
    var grow = field
    grow.style.width = style.Length { Flex: 1.0 }
    head[1usize] = grow
    var head_style = style.defaults()
    head_style.width = style.Length { Px: window.width }
    head_style.height = style.Length { Px: 72.0 }
    let none = style.Length { Px: 0.0 }
    head_style.padding = style.EdgeLengths { left: style.Length { Px: 4.0 }, top: none, right: style.Length { Px: 16.0 }, bottom: none }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, head_style, head[0usize..2usize])
    var rule = style.defaults()
    rule.width = style.Length { Px: window.width }
    rule.height = style.Length { Px: t.tokens.sizes.divider }
    rule.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
    parts[1usize] = widget.box(0u64, rule, zero)
    parts[2usize] = rows_node
    var page = control.sized_style(window.width, window.height)
    page.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
    page.overflow = .Clip
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, page, parts[0usize..3usize])
    var sem: widget.Semantics = zero
    sem.role = 35u8
    sem.label = label
    let (named, named_error) = mem.alloc[widget.Node](a, 1usize)
    if named_error != ok { ret (zero, TooLarge) }
    named[0usize] = widget.semantics(0u64, sem, style.defaults(), column[0usize..1usize])
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: zero, default_action: zero, cancel_action: *back, keys: zero }, style.defaults(), named[0usize..1usize])
    ret (widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: true, dismiss: *back }, style.defaults(), scoped[0usize..1usize]), ok)
}

// (D1256, docs/ux/components/SearchBar, search view, docked) The view a search
// bar (`anchor`) opens into, placed 4 below it while `open`: a
// `surface-container-high` panel with `radius-xl` 28 and elevation 3, `width`
// wide (held to 360..720), no taller than 2/3 of the window. Each group is a
// `title-small` `on-surface-variant` subheader (16 in, 12 above, 4 below) over
// its suggestions as popup rows, keyed `key + 1 + n` in order, the part matching
// `query` at weight 600; with none, "No results for "query"". Last comes the
// fallback row, `fallback_label` (the caller's "Search all files for "build""),
// keyed `key + 4096`. A polite status says "6 suggestions" or "No results". A
// click outside fires `dismiss`. A listbox named `label` (keyed `key`).
// (D1262) `search_shortcuts` opens it with Ctrl+K or `/`.
// (D1263) `search_view_full` is the compact form.
// (D1365) It fades and grows in as a popup does (`opening_share`, `grown_in`).
// (D1417) `search_view_loading` runs a loading bar at its top.
fn search_view(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, query: str, groups: []const SearchGroup, fallback_label: str, fallback: *const widget.Submit, open: bool, dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    let (made, made_error) = search_view_loading(a, key, t, anchor, label, query, groups, fallback_label, fallback, open, dismiss, width, false)
    ret (made, made_error)
}

// (D1417, docs/ux/components/SearchBar, loading) `search_view` while `loading`:
// once the suggestions have been loading for 300 ms (`control.busy_visible`,
// held on the view's box, then shown at least 500 ms), a 2px indeterminate
// `primary` bar on `secondary-container` (keyed `key + 8196`) runs across the
// panel's top, over the previous suggestions, which stay.
fn search_view_loading(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, query: str, groups: []const SearchGroup, fallback_label: str, fallback: *const widget.Submit, open: bool, dismiss: *const widget.Submit, width: f32, loading: bool) -> (widget.Node, err) {
    let opened = opening_share(t, key, open)
    let busy = control.busy_visible(t, key + 8192u64, open && loading)
    if !open { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
    let (rows_node, rows_error) = search_rows(a, key, t, query, groups, fallback_label, fallback)
    if rows_error != ok { ret (zero, rows_error) }
    let (column, column_error) = mem.alloc[widget.Node](a, 3usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = rows_node
    if busy {
        let (loads, loads_error) = mem.alloc[PopupLoad](a, 1usize)
        if loads_error != ok { ret (zero, TooLarge) }
        loads[0usize] = PopupLoad { fill: style.color(t.tokens, .Primary), phase: control.progress_turn(t, 0.0 - 1.0, time.seconds(2i64)) }
        var bar = control.sized_style(0.0, 2.0)
        bar.width = style.Length { Percent: 100.0 }
        bar.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) }
        bar.overflow = .Clip
        var none: []const widget.Node = zero
        column[1usize] = widget.Node { key: key + 8196u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&loads[0usize]), measure: control.mark_measure, paint: popup_load_paint, state: widget.bytes_of[PopupLoad](&loads[0usize]) } }, style: bar, children: none }
        column[2usize] = rows_node
        column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), column[1usize..3usize])
    }
    var raised = control.surface_options(t)
    raised.background = .SurfaceContainerHigh
    raised.elevation = 3u8
    raised.radius = 28.0
    raised.padding = 0.0
    var plate = control.surface_style(t, raised)
    var wide = width
    if wide < 360.0 { wide = 360.0 }
    if wide > 720.0 { wide = 720.0 }
    plate.width = style.Length { Px: wide }
    plate.padding.top = style.Length { Px: 8.0 }
    plate.padding.bottom = style.Length { Px: 8.0 }
    plate.overflow = .Clip
    if mem.address_of(t.runtime) != 0usize {
        let window = widget.surface_size(t.runtime)
        if window.height > 0.0 { plate.max_height = style.Length { Px: window.height * 2.0 / 3.0 } }
    }
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    let (grown, grown_error) = grown_in(a, t, widget.box(0u64, plate, column[0usize..1usize]), opened, false)
    if grown_error != ok { ret (zero, grown_error) }
    framed[0usize] = grown
    var sem: widget.Semantics = zero
    sem.role = 35u8
    sem.label = label
    let (named, named_error) = mem.alloc[widget.Node](a, 1usize)
    if named_error != ok { ret (zero, TooLarge) }
    named[0usize] = widget.semantics(0u64, sem, style.defaults(), framed[0usize..1usize])
    var dismissing: widget.Submit = zero
    if mem.address_of(dismiss) != 0usize { dismissing = *dismiss }
    let (kept, kept_error) = mem.alloc[widget.Node](a, 1usize)
    if kept_error != ok { ret (zero, TooLarge) }
    kept[0usize] = widget.overlay(key, widget.Overlay { anchor: anchor, placement: .BelowMatch, offset: gap_offset(.BelowMatch, 4.0), modal: false, dismiss: dismissing }, style.defaults(), named[0usize..1usize])
    ret (widget.box(key + 8192u64, style.defaults(), kept[0usize..1usize]), ok)
}

// (D1262) A search opening key: `open`, unless `typed` and a text editor has the
// focus, where the key is the character being typed.
type SearchOpen = struct { runtime: *widget.Runtime, open: widget.Submit, typed: bool }

fn search_open_fire(ctx: *void) -> err {
    let o = mem.cast[*SearchOpen](ctx)
    if o.typed && widget.editing(o.runtime) { ret ok }
    ret widget.fire_submit(o.open)
}

// (D1262, docs/ux/components/SearchBar, opening) `content` in a scope whose
// Ctrl+K (Cmd+K) and `/` fire `open` -- the caller opens the search view and
// focuses its field; `/` stands aside while a field has the focus.
fn search_shortcuts(a: *mem.Arena, t: *const control.Theme, content: widget.Node, open: widget.Submit) -> (widget.Node, err) {
    let (opens, opens_error) = mem.alloc[SearchOpen](a, 2usize)
    if opens_error != ok { ret (zero, TooLarge) }
    let (bound, bound_error) = mem.alloc[widget.Shortcut](a, 4usize)
    if bound_error != ok { ret (zero, TooLarge) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    opens[0usize] = SearchOpen { runtime: t.runtime, open: open, typed: false }
    opens[1usize] = SearchOpen { runtime: t.runtime, open: open, typed: true }
    var control_held: input.Modifiers = zero
    control_held.control = true
    var meta_held: input.Modifiers = zero
    meta_held.meta = true
    let chord = widget.Submit { ctx: mem.cast[*void](&opens[0usize]), invoke: search_open_fire }
    let slash = widget.Submit { ctx: mem.cast[*void](&opens[1usize]), invoke: search_open_fire }
    bound[0usize] = widget.Shortcut { key: 75u32, modifiers: control_held, action: chord }
    bound[1usize] = widget.Shortcut { key: 75u32, modifiers: meta_held, action: chord }
    // `/` is 47 where keys are characters and 191 (OEM 2) where they are keys.
    bound[2usize] = widget.Shortcut { key: 47u32, modifiers: zero, action: slash }
    bound[3usize] = widget.Shortcut { key: 191u32, modifiers: zero, action: slash }
    held[0usize] = content
    ret (widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: bound[0usize..4usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), held[0usize..1usize]), ok)
}

// (D1256) What a search field's keys do round `field`: Escape clears a query
// (`query_len` > 0) and else closes the view; Down and Up move the active
// suggestion through `move` (+1, -1) while the caret stays in the query.
type SearchKey = struct { clear: widget.Submit, close: widget.Submit, has_query: bool, move: widget.Change[i32], step: i32 }

fn search_escape_fire(ctx: *void) -> err {
    let k = mem.cast[*SearchKey](ctx)
    if k.has_query { ret widget.fire_submit(k.clear) }
    ret widget.fire_submit(k.close)
}

fn search_move_fire(ctx: *void) -> err {
    let k = mem.cast[*SearchKey](ctx)
    ret widget.fire_change[i32](k.move, k.step)
}

fn search_keys(a: *mem.Arena, t: *const control.Theme, field: widget.Node, query_len: usize, clear: widget.Submit, close: widget.Submit, move: widget.Change[i32]) -> (widget.Node, err) {
    let (keys, keys_error) = mem.alloc[SearchKey](a, 3usize)
    if keys_error != ok { ret (zero, TooLarge) }
    let (bound, bound_error) = mem.alloc[widget.Shortcut](a, 3usize)
    if bound_error != ok { ret (zero, TooLarge) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    var k = 0usize
    while k < 3usize {
        keys[k] = SearchKey { clear: clear, close: close, has_query: query_len > 0usize, move: move, step: 0i32 }
        k += 1usize
    }
    keys[1usize].step = 1i32
    keys[2usize].step = -1i32
    bound[0usize] = widget.Shortcut { key: 27u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&keys[0usize]), invoke: search_escape_fire } }
    bound[1usize] = widget.Shortcut { key: 40u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&keys[1usize]), invoke: search_move_fire } }
    bound[2usize] = widget.Shortcut { key: 38u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&keys[2usize]), invoke: search_move_fire } }
    held[0usize] = field
    ret (widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: bound[0usize..3usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), held[0usize..1usize]), ok)
}

// A suggestion popup's owner: the caller's field remains the focusable child,
// while this combobox reports the open popup and its virtual active row.
fn popup_combobox(a: *mem.Arena, label: str, popup_key: widget.Key, active_key: widget.Key, open: bool, field: widget.Node) -> (widget.Node, err) {
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = field
    var sem: widget.Semantics = zero
    sem.role = accessibility.ROLE_COMBOBOX
    sem.label = label
    sem.controls = popup_key
    if open {
        sem.states = accessibility.STATE_EXPANDED
        if active_key != 0u64 { sem.active = active_key }
    }
    ret (widget.semantics(0u64, sem, style.defaults(), body[0usize..1usize]), ok)
}

// An open popup with no results: one polite body-medium status row, padded 12
// vertically and 16 at the sides instead of an empty surface.
fn popup_empty(a: *mem.Arena, key: widget.Key, t: *const control.Theme, message: str) -> (widget.Node, err) {
    var words = control.text_options()
    words.role = .BodyMedium
    words.wrap = .Word
    let (text_node, text_error) = control.colored_text(a, 0u64, message, t, words, style.color(t.tokens, .OnSurfaceVariant))
    if text_error != ok { ret (zero, text_error) }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = text_node
    var row = style.defaults()
    row.width = style.Length { Percent: 100.0 }
    row.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 12.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 12.0 } }
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.box(0u64, row, body[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 26u8
    sem.label = message
    sem.live = 1u8
    ret (widget.semantics(key, sem, style.defaults(), framed[0usize..1usize]), ok)
}

// A popup error: alert icon and message followed by one quiet Retry action.
fn popup_error(a: *mem.Arena, key: widget.Key, t: *const control.Theme, message: str, retry: *const widget.Submit) -> (widget.Node, err) {
    let (items, items_error) = mem.alloc[widget.Node](a, 4usize)
    if items_error != ok { ret (zero, TooLarge) }
    let alarm = style.color(t.tokens, .Error)
    let (mark, mark_error) = control.icon_square(a, alarm, .Alert, 18.0)
    if mark_error != ok { ret (zero, mark_error) }
    items[0usize] = mark
    var words = control.text_options()
    words.role = .BodyMedium
    words.wrap = .Word
    let (message_node, message_error) = control.colored_text(a, 0u64, message, t, words, alarm)
    if message_error != ok { ret (zero, message_error) }
    items[1usize] = message_node
    items[2usize] = widget.spacer(0u64, 1.0)
    var plain = control.button_options()
    plain.variant = .Plain
    let (again, again_error) = control.button(a, key + 1u64, t, "Retry", retry, plain)
    if again_error != ok { ret (zero, again_error) }
    items[3usize] = again
    var row = style.defaults()
    row.width = style.Length { Percent: 100.0 }
    row.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 12.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 12.0 } }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, row, items[0usize..4usize])
    var sem: widget.Semantics = zero
    sem.role = 24u8
    sem.label = message
    sem.states = accessibility.STATE_INVALID
    sem.live = 2u8
    ret (widget.semantics(key, sem, style.defaults(), body[0usize..1usize]), ok)
}

// A popup footer: a divider followed by one full-width 40px primary action row.
fn popup_footer(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, action: *const widget.Submit) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (rule, rule_error) = control.divider(a, 0u64, t, .Horizontal, 0.0)
    if rule_error != ok { ret (zero, rule_error) }
    parts[0usize] = rule
    let ink = style.color(t.tokens, .Primary)
    let state = control.control_state(t, key, true, false)
    var look = style.resolve(t.tokens, .Plain, state)
    look.foreground = ink
    look.radius = 0.0
    look.custom_padding = true
    look.padding_start = 16.0
    look.padding = 16.0
    look.padding_y = (40.0 - style.text_style(t.tokens, .BodyMedium).line_height) * 0.5
    look.min_height = 40.0
    var words = control.text_options()
    words.role = .BodyMedium
    words.wrap = .None
    let (label_node, label_error) = control.colored_text(a, 0u64, label, t, words, ink)
    if label_error != ok { ret (zero, label_error) }
    let (pressed, pressed_error) = control.pressable_states_fill(a, key, t, 3u8, label, look, true, false, 0u32, 0u32, 0u64, action, true, label_node)
    if pressed_error != ok { ret (zero, pressed_error) }
    parts[1usize] = pressed
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), parts[0usize..2usize]), ok)
}

type PopupLoad = struct { fill: paint.Color, phase: f32 }

fn popup_load_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let load = mem.cast[*PopupLoad](ctx)
    let width = area.width * 0.3
    let x = area.x - width + load.phase * (area.width + width)
    ret scene.push(b, scene.Command { FillRect: scene.FillRect { rect: geometry.rect(x, area.y, width, area.height), brush: paint.Brush { Solid: load.fill } } })
}

// A loading popup: an indeterminate 4px bar flush with the surface's top edge,
// then one polite muted status line at the final popup width.
fn popup_loading(a: *mem.Arena, key: widget.Key, t: *const control.Theme, message: str) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (loads, loads_error) = mem.alloc[PopupLoad](a, 1usize)
    if loads_error != ok { ret (zero, TooLarge) }
    loads[0usize] = PopupLoad { fill: style.color(t.tokens, .Primary), phase: control.progress_turn(t, 0.0 - 1.0, time.seconds(2i64)) }
    var bar = control.sized_style(0.0, 4.0)
    bar.width = style.Length { Percent: 100.0 }
    bar.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) }
    bar.radius = 2.0
    bar.overflow = .Clip
    bar.margin.top = style.Length { Px: 0.0 - 4.0 }
    var none: []const widget.Node = zero
    parts[0usize] = widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&loads[0usize]), measure: control.mark_measure, paint: popup_load_paint, state: widget.bytes_of[PopupLoad](&loads[0usize]) } }, style: bar, children: none }
    var words = control.text_options()
    words.role = .BodyMedium
    words.wrap = .Word
    let (message_node, message_error) = control.colored_text(a, 0u64, message, t, words, style.color(t.tokens, .OnSurfaceVariant))
    if message_error != ok { ret (zero, message_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = message_node
    var row = style.defaults()
    row.width = style.Length { Percent: 100.0 }
    row.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 12.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 8.0 } }
    parts[1usize] = widget.box(0u64, row, held[0usize..1usize])
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), parts[0usize..2usize])
    var sem: widget.Semantics = zero
    sem.role = 26u8
    sem.label = message
    sem.states = accessibility.STATE_BUSY
    sem.live = 1u8
    ret (widget.semantics(key, sem, style.defaults(), body[0usize..1usize]), ok)
}

// v2 (D976/D987, docs/ux/components/Popup): the popup surface matches its anchor
// within 200..480 and sits 4 off it on the `placement` side (flipping when that
// side overflows), a group in the tree named `label`.
// (D1364) Opening, it fades in and grows 8 from the anchor's edge over
// `duration-short-4`; it stands in a box keyed `key + 8192` that is there open or
// shut, so the opening is remembered. Reduced motion shows it at once.
// (D1416) Closing, it fades and shrinks back over `duration-short-2`
// (`closing_share`), out of the tree while it leaves.
// (D1465) Its rows highlight a match through `popup_row_match` (weight 600).
// ponytail: the anchor keeps the focus because the popup takes none.
fn popup_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, placement: widget.Placement, label: str, content: widget.Node, open: bool) -> (widget.Node, err) {
    var shown = opening_share(t, key, open)
    let leaving = closing_share(t, key, open)
    if !open {
        if !(leaving > 0.0) { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
        shown = leaving
    }
    let (surface, surface_error) = popup_surface(a, t, content)
    if surface_error != ok { ret (zero, surface_error) }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    let (grown, grown_error) = grown_in(a, t, surface, shown, placement == .Above)
    if grown_error != ok { ret (zero, grown_error) }
    body[0usize] = grown
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.semantics(0u64, sem, style.defaults(), body[0usize..1usize])
    if !open { framed[0usize] = widget.box(0u64, style.defaults(), body[0usize..1usize]) }
    var placed = placement
    if placement == .Below { placed = .BelowMatch }
    if placement == .Above { placed = .AboveMatch }
    var overlay_style = style.defaults()
    overlay_style.min_width = style.Length { Px: 200.0 }
    overlay_style.max_width = style.Length { Px: 480.0 }
    let (kept, kept_error) = mem.alloc[widget.Node](a, 1usize)
    if kept_error != ok { ret (zero, TooLarge) }
    kept[0usize] = widget.overlay(key, widget.Overlay { anchor: anchor, placement: placed, offset: gap_offset(placed, 4.0), modal: false, dismiss: zero }, overlay_style, framed[0usize..1usize])
    ret (widget.box(key + 8192u64, style.defaults(), kept[0usize..1usize]), ok)
}

// (D1364) How far a popup keyed `key` has opened, kept on its box `key + 8192`
// (slot `key + 8193`) over `duration-short-4`; shutting is at once.
fn opening_share(t: *const control.Theme, key: widget.Key, open: bool) -> f32 {
    ret opening_share_over(t, key, open, t.tokens.durations.short4)
}

// (D1416, docs/ux/components/Popup, motion) How far a popup keyed `key` still
// stands while it closes, kept on its box (slot `key + 8194`): it follows the
// popup open over `duration-short-2` and leaves on the emphasized-accelerate
// curve; never opened, nothing. (D1491) Under reduced motion both fade over
// `duration-short-2`.
fn closing_share(t: *const control.Theme, key: widget.Key, open: bool) -> f32 {
    ret closing_share_over(t, key, open, t.tokens.durations.short2)
}

// (D1364, docs/ux/components/Popup, motion) A surface part way open: faded to
// the share, and 8 nearer the anchor (above it when `above`) for the share still
// to come.
fn grown_in(a: *mem.Arena, t: *const control.Theme, surface: widget.Node, opened: f32, above: bool) -> (widget.Node, err) {
    var toward: f32 = 0.0 - 8.0 * (1.0 - opened)
    if above { toward = 0.0 - toward }
    if t.tokens.motion.reduced { toward = 0.0 }
    let (growing, growing_error) = mem.alloc[widget.Node](a, 2usize)
    if growing_error != ok { ret (zero, TooLarge) }
    growing[0usize] = surface
    growing[1usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: 0.0, y: toward } }, style.defaults(), growing[0usize..1usize])
    var faded = style.defaults()
    faded.opacity = opened
    ret (widget.box(0u64, faded, growing[1usize..2usize]), ok)
}

// v2 (D976, docs/ux/components/Popup): a suggestion row, full width, 40 tall (48
// on touch), 16 at the sides, the `body-medium` label (`body-large` on touch) in
// `on-surface` and the `meta` (empty for none) in `label-small`
// `on-surface-variant` at the end, under the `on-surface` state layer; a list item
// in the tree firing `action`.
fn popup_row_with_label(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, meta: str, action: *const widget.Submit, label_node: widget.Node) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    let row_height = control.if_else(touch, 48.0, 40.0)
    var role: style.TextRole = .BodyMedium
    if touch { role = .BodyLarge }
    let ink = style.color(t.tokens, .OnSurface)
    let state = control.control_state(t, key, true, false)
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = control.with_alpha(ink, control.state_opacity(t, state))
    look.foreground = ink
    look.border_width = 0.0
    look.opacity = 1.0
    look.radius = 0.0
    look.custom_padding = true
    look.padding = 16.0
    look.padding_y = control.max_zero((row_height - style.text_style(t.tokens, role).line_height) * 0.5)
    look.min_height = row_height
    look.min_width = 24.0
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = label_node
    parts[1usize] = widget.spacer(0u64, 1.0)
    var caption = control.text_options()
    caption.wrap = .None
    var n = 2usize
    if meta.len > 0usize {
        caption.role = .LabelSmall
        let (noted, noted_error) = control.colored_text(a, 0u64, meta, t, caption, style.color(t.tokens, .OnSurfaceVariant))
        if noted_error != ok { ret (zero, noted_error) }
        parts[2usize] = noted
        n = 3usize
    }
    var line_style = style.defaults()
    line_style.width = style.Length { Percent: 100.0 }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 12.0 }, line_style, parts[0usize..n])
    let (made, made_error) = control.pressable(a, key, t, 11u8, label, look, true, false, action, content)
    ret (made, made_error)
}

fn popup_row(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, meta: str, action: *const widget.Submit) -> (widget.Node, err) {
    var caption = control.text_options()
    caption.role = .BodyMedium
    if t.tokens.metrics.control_height > t.tokens.sizes.control_sm { caption.role = .BodyLarge }
    caption.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, label, t, caption, style.color(t.tokens, .OnSurface))
    if said_error != ok { ret (zero, said_error) }
    let (made, made_error) = popup_row_with_label(a, key, t, label, meta, action, said)
    ret (made, made_error)
}

// A suggestion row with one byte range of its label emphasized at weight 600.
// Invalid or empty ranges safely fall back to the ordinary row.
fn popup_row_match(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, match_start: usize, match_end: usize, meta: str, action: *const widget.Submit) -> (widget.Node, err) {
    if match_start >= match_end || match_end > label.len {
        let (plain, plain_error) = popup_row(a, key, t, label, meta, action)
        ret (plain, plain_error)
    }
    let (runs, runs_error) = mem.alloc[widget.Node](a, 3usize)
    if runs_error != ok { ret (zero, TooLarge) }
    var normal = control.text_options()
    normal.role = .BodyMedium
    if t.tokens.metrics.control_height > t.tokens.sizes.control_sm { normal.role = .BodyLarge }
    normal.wrap = .None
    // (D1465) The match is the row's own role at weight 600 (D1453's faces), not
    // a heavier role standing in for it.
    var strong = normal
    strong.weight = 600u32
    let ink = style.color(t.tokens, .OnSurface)
    let (before, before_error) = control.colored_text(a, 0u64, label[0usize..match_start], t, normal, ink)
    let (matched, matched_error) = control.colored_text(a, 0u64, label[match_start..match_end], t, strong, ink)
    let (after, after_error) = control.colored_text(a, 0u64, label[match_end..label.len], t, normal, ink)
    if before_error != ok { ret (zero, before_error) }
    if matched_error != ok { ret (zero, matched_error) }
    if after_error != ok { ret (zero, after_error) }
    runs[0usize] = before
    runs[1usize] = matched
    runs[2usize] = after
    let label_node = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), runs[0usize..3usize])
    let (made, made_error) = popup_row_with_label(a, key, t, label, meta, action, label_node)
    ret (made, made_error)
}

// A modal popup against an anchor: the content on the surface, taking the focus,
// Escape and a press outside firing `dismiss` (which also gives the focus back,
// D810); a dialog in the tree named `label`. The v2 flyout surface of D976.
fn light_dismissed(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, placement: widget.Placement, label: str, content: widget.Node, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = content
    var raised = control.surface_options(t)
    raised.background = .SurfaceContainer
    raised.elevation = 2u8
    raised.radius = t.tokens.radii.md
    raised.padding = control.if_else(touch, 16.0, 12.0)
    var plate = control.surface_style(t, raised)
    if !touch { plate.padding.bottom = style.Length { Px: 8.0 } }
    plate.min_width = style.Length { Px: control.if_else(touch, 240.0, 200.0) }
    plate.max_width = style.Length { Px: control.if_else(touch, 360.0, 320.0) }
    let (made, made_error) = dismissable(a, key, anchor, placement, label, widget.box(0u64, plate, body[0usize..1usize]), dismiss, 4.0)
    ret (made, made_error)
}

// The same over a surface the caller drew, `gap` from the anchor (D959) on the
// `placement` side (D976).
fn dismissable(a: *mem.Arena, key: widget.Key, anchor: widget.Key, placement: widget.Placement, label: str, surface: widget.Node, dismiss: *const widget.Submit, gap: f32) -> (widget.Node, err) {
    let (made, made_error) = dismissable_by(a, key, anchor, placement, label, surface, dismiss, gap, 0u64)
    ret (made, made_error)
}

// The same labelled by the element keyed `by` (0 for none, D976).
fn dismissable_by(a: *mem.Arena, key: widget.Key, anchor: widget.Key, placement: widget.Placement, label: str, surface: widget.Node, dismiss: *const widget.Submit, gap: f32, by: widget.Key) -> (widget.Node, err) {
    let (made, made_error) = dismissable_by_offset(a, key, anchor, placement, label, surface, dismiss, gap_offset(placement, gap), by)
    ret (made, made_error)
}

fn dismissable_by_offset(a: *mem.Arena, key: widget.Key, anchor: widget.Key, placement: widget.Placement, label: str, surface: widget.Node, dismiss: *const widget.Submit, offset: geometry.Point, by: widget.Key) -> (widget.Node, err) {
    let (made, made_error) = dismissable_by_offset_outside(a, key, anchor, placement, label, surface, dismiss, *dismiss, offset, by)
    ret (made, made_error)
}

fn dismissable_by_offset_outside(a: *mem.Arena, key: widget.Key, anchor: widget.Key, placement: widget.Placement, label: str, surface: widget.Node, dismiss: *const widget.Submit, outside: widget.Submit, offset: geometry.Point, by: widget.Key) -> (widget.Node, err) {
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = surface
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: zero, cancel_action: *dismiss, keys: zero }, style.defaults(), body[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 23u8
    sem.label = label
    sem.states = accessibility.STATE_MODAL
    sem.labelled_by = by
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    ret (widget.overlay(key, widget.Overlay { anchor: anchor, placement: placement, offset: offset, modal: true, dismiss: outside }, style.defaults(), framed[0usize..1usize]), ok)
}

// A standard flyout anchor: filled while closed, selected tonal while open, and
// reporting Show menu / Expanded / Controls to the accessibility tree.
fn flyout_button(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, flyout_key: widget.Key, open: bool, toggle: *const widget.Submit) -> (widget.Node, err) {
    var variant: style.ControlVariant = .Filled
    if open { variant = .Tonal }
    let look = control.button_look(t, style.resolve(t.tokens, variant, control.control_state(t, key, true, false)), true)
    var caption = control.text_options()
    caption.role = .Label
    caption.wrap = .None
    let (label_node, label_error) = control.colored_text(a, 0u64, label, t, caption, look.foreground)
    if label_error != ok { ret (zero, label_error) }
    var states = 0u32
    if open { states = accessibility.STATE_EXPANDED }
    let (made, made_error) = control.pressable_states(a, key, t, 3u8, label, look, true, open, states, accessibility.ACTION_SHOW_MENU, flyout_key, toggle, label_node)
    ret (made, made_error)
}

// A flyout: a light-dismissed popup against its anchor, placed while `open`.
// v2 (D976, docs/ux/components/Flyout): `surface-container`, `radius-md`,
// elevation 2, no border; 16 all round on touch, 12 at the sides and top and 8
// below with a pointer; 240 to 360 wide on touch, 200 to 320 with a pointer; 4
// off its anchor, flipping when that side overflows.
// (D1429, docs/ux/components/Flyout, motion) It fades and grows 8 from the
// anchor's edge over `duration-medium-1` on the emphasized-decelerate curve, in
// a box keyed `key + 8192` there open or shut; closing is at once.
fn flyout(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, placement: widget.Placement, label: str, content: widget.Node, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let entering = opening_share_over(t, key, open, t.tokens.durations.medium1)
    if !open { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
    let (made, made_error) = light_dismissed(a, key, t, anchor, placement, label, content, dismiss)
    if made_error != ok { ret (zero, made_error) }
    let (moved, moved_error) = entered_overlay(a, t, key, made, entering, 1.0, placement == .Above || placement == .AboveCenter || placement == .AboveMatch)
    ret (moved, moved_error)
}

// (D1429) An overlay `made` in its box `key + 8192` with its content part way
// in at `share`: grown 8 from the anchor's edge (`from` 1), or scaled up from
// `from`, and faded.
fn entered_overlay(a: *mem.Arena, t: *const control.Theme, key: widget.Key, made: widget.Node, share: f32, from: f32, above: bool) -> (widget.Node, err) {
    var moved = made
    if made.children.len == 1usize {
        let (kids, kids_error) = mem.alloc[widget.Node](a, 1usize)
        if kids_error != ok { ret (zero, TooLarge) }
        if from < 1.0 {
            let (scaled, scaled_error) = scaled_in(a, t, made.children[0usize], share, from)
            if scaled_error != ok { ret (zero, scaled_error) }
            kids[0usize] = scaled
        } else {
            let (grown, grown_error) = grown_in(a, t, made.children[0usize], share, above)
            if grown_error != ok { ret (zero, grown_error) }
            kids[0usize] = grown
        }
        moved.children = kids[0usize..1usize]
    }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = moved
    ret (widget.box(key + 8192u64, style.defaults(), held[0usize..1usize]), ok)
}

// The same flyout adapted to the caller's size class: compact touch screens use
// the existing modal bottom sheet at its medium (half-window) detent.
fn flyout_adaptive(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, placement: widget.Placement, label: str, content: widget.Node, open: bool, dismiss: *const widget.Submit, size: style.SizeClass) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    if size != .Compact || !touch {
        let (floating, floating_error) = flyout(a, key, t, anchor, placement, label, content, open, dismiss)
        ret (floating, floating_error)
    }
    var height: f32 = 320.0
    if mem.address_of(t.runtime) != 0usize { height = widget.surface_size(t.runtime).height * 0.5 }
    let (sheet_node, sheet_error) = bottom_sheet(a, key, t, label, content, open, dismiss, height)
    ret (sheet_node, sheet_error)
}

// A popover: a flyout with a title (a heading keyed `key + 1`) and a close
// button (keyed `key + 2`) above the content. The v2 popover of D976 below,
// without actions.
fn popover(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, placement: widget.Placement, title: str, content: widget.Node, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    var none: []const MenuItem = zero
    let (made, made_error) = popover_of(a, key, t, anchor, placement, title, content, none, open, dismiss)
    ret (made, made_error)
}

// v2 (D976, docs/ux/components/Popover): `surface-container-high`, `radius-md`,
// elevation 3, no border, 320 wide, 16 at the sides and top and 12 below, 12
// between its blocks: the header -- the `title-medium` `on-surface` title (a
// level-2 heading keyed `key + 1` that names the dialog) and a round Close button
// at the end (keyed `key + 2`, 40 across with a 24 `close`, 32 and 18 with a
// pointer, in `on-surface-variant`) -- then the content, then up to two actions
// at the end 8 apart (keyed `key + 3 + index`): the first, the main one, tonal
// and last, the other a text button before it. A 12 wide, 6 deep beak in the
// container's colour stands on the near edge, centred on the anchor but at least
// 16 in from a corner, its tip 4 from the anchor (the container 10); a modal
// dialog in the tree.
fn popover_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, placement: widget.Placement, title: str, content: widget.Node, actions: []const MenuItem, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let (made, made_error) = popover_state(a, key, t, anchor, placement, title, content, actions, open, false, false, dismiss)
    ret (made, made_error)
}

fn popover_action_row(a: *mem.Arena, key: widget.Key, t: *const control.Theme, actions: []const MenuItem, busy: bool) -> (widget.Node, err) {
    let (row, row_error) = mem.alloc[widget.Node](a, actions.len)
    if row_error != ok { ret (zero, TooLarge) }
    var idle: []widget.Submit = zero
    if busy {
        let (made_idle, idle_error) = mem.alloc[widget.Submit](a, 1usize)
        if idle_error != ok { ret (zero, TooLarge) }
        made_idle[0usize] = widget.Submit { ctx: zero, invoke: zero }
        idle = made_idle
    }
    var i = 0usize
    while i < actions.len {
        var options = control.button_options()
        options.variant = .Plain
        if i == 0usize { options.variant = .Tonal }
        options.enabled = actions[i].enabled
        var action = &actions[i].action
        if busy {
            if i == 0usize {
                options.loading = true
                action = &idle[0usize]
            } else {
                options.enabled = false
            }
        }
        let (pressed, pressed_error) = control.button(a, key + 3u64 + u64(i), t, actions[i].label, action, options)
        if pressed_error != ok { ret (zero, pressed_error) }
        row[actions.len - 1usize - i] = pressed
        i += 1usize
    }
    var full = style.defaults()
    full.width = style.Length { Percent: 100.0 }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .End, cross: .Center, gap: 8.0 }, full, row[0usize..actions.len]), ok)
}

// The same with the main action's loading ring shown and repeat actions ignored;
// secondary actions are disabled until the caller clears `busy`. A dirty short
// task consumes outside presses while Close and Escape still dismiss it.
// (D1429, docs/ux/components/Popover, motion) It fades and scales up from 90%
// over `duration-medium-1` on the emphasized-decelerate curve, in a box keyed
// `key + 8192` there open or shut; closing is at once.
fn popover_state(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, placement: widget.Placement, title: str, content: widget.Node, actions: []const MenuItem, open: bool, busy: bool, dirty: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let entering = opening_share_over(t, key, open, t.tokens.durations.medium1)
    if !open { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
    if actions.len > 2usize { ret (zero, TooLarge) }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var heading = control.text_options()
    heading.role = .TitleMedium
    heading.wrap = .Word
    heading.max_lines = 2u32
    let (title_node, title_error) = control.colored_text(a, key + 1u64, title, t, heading, style.color(t.tokens, .OnSurface))
    if title_error != ok { ret (zero, title_error) }
    let (titled, titled_error) = mem.alloc[widget.Node](a, 1usize)
    if titled_error != ok { ret (zero, TooLarge) }
    titled[0usize] = title_node
    var title_sem: widget.Semantics = zero
    title_sem.role = 25u8
    title_sem.label = title
    title_sem.level = 2u8
    let (head, head_error) = mem.alloc[widget.Node](a, 3usize)
    if head_error != ok { ret (zero, TooLarge) }
    head[0usize] = widget.semantics(0u64, title_sem, style.defaults(), titled[0usize..1usize])
    head[1usize] = widget.spacer(0u64, 1.0)
    let (close, close_error) = control.glyph_button(a, key + 2u64, t, .Cross, "Close", dismiss, control.if_else(touch, 40.0, 32.0), control.if_else(touch, 24.0, 18.0))
    if close_error != ok { ret (zero, close_error) }
    head[2usize] = close
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var full = style.defaults()
    full.width = style.Length { Percent: 100.0 }
    parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, full, head[0usize..3usize])
    parts[1usize] = content
    var n = 2usize
    if actions.len > 0usize {
        let (action_row, action_row_error) = popover_action_row(a, key, t, actions, busy)
        if action_row_error != ok { ret (zero, action_row_error) }
        parts[2usize] = action_row
        n = 3usize
    }
    var raised = control.surface_options(t)
    raised.background = .SurfaceContainerHigh
    raised.elevation = 3u8
    raised.radius = t.tokens.radii.md
    raised.padding = 16.0
    var plate = control.surface_style(t, raised)
    plate.padding.bottom = style.Length { Px: 12.0 }
    plate.width = style.Length { Px: 320.0 }
    let face = looks_z63.popover_face(t.tokens, plate)
    if face.styled { plate = face.plate }
    let (card, card_error) = mem.alloc[widget.Node](a, 2usize)
    if card_error != ok { ret (zero, TooLarge) }
    let fill = face.fill
    let across = placement == .Right || placement == .Left
    var pointing: control.GlyphKind = .ChevronUp
    if placement == .Right { pointing = .ChevronLeft }
    if placement == .Left { pointing = .ChevronRight }
    if placement == .Above || placement == .AboveCenter { pointing = .ChevronDown }
    let (tip, tip_error) = control.beak(a, fill, pointing, control.if_else(across, face.beak_h, face.beak_w), control.if_else(across, face.beak_w, face.beak_h))
    if tip_error != ok { ret (zero, tip_error) }
    var inset: f32 = 16.0
    var offset = gap_offset(placement, face.gap)
    if mem.address_of(t.runtime) != 0usize {
        let (anchor_bounds, has_anchor) = widget.bounds_for_key(t.runtime, anchor)
        if has_anchor {
            if across {
                offset.y = anchor_bounds.height * 0.5 - 16.0 - face.beak_w * 0.5
            } else {
                let surface = widget.surface_size(t.runtime)
                let first_placed = widget.overlay_rect(anchor_bounds, geometry.Size { width: 320.0, height: 0.0 }, widget.Overlay { anchor: anchor, placement: placement, offset: offset, modal: true, dismiss: *dismiss }, surface)
                let wanted = anchor_bounds.x + anchor_bounds.width * 0.5 - first_placed.x - face.beak_w * 0.5
                if wanted < 16.0 { offset.x += wanted - 16.0 }
                if wanted > 304.0 - face.beak_w { offset.x += wanted - (304.0 - face.beak_w) }
                let placed = widget.overlay_rect(anchor_bounds, geometry.Size { width: 320.0, height: 0.0 }, widget.Overlay { anchor: anchor, placement: placement, offset: offset, modal: true, dismiss: *dismiss }, surface)
                inset = anchor_bounds.x + anchor_bounds.width * 0.5 - placed.x - face.beak_w * 0.5
                if inset < 16.0 { inset = 16.0 }
                if inset > 304.0 - face.beak_w { inset = 304.0 - face.beak_w }
            }
        }
    }
    let (tips, tips_error) = mem.alloc[widget.Node](a, 1usize)
    if tips_error != ok { ret (zero, TooLarge) }
    tips[0usize] = tip
    var tip_node = widget.padded(0u64, inset, 0.0, 0.0, 0.0, style.defaults(), tips[0usize..1usize])
    if across { tip_node = widget.padded(0u64, 0.0, inset, 0.0, 0.0, style.defaults(), tips[0usize..1usize]) }
    let box_node = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 12.0 }, plate, parts[0usize..n])
    // The beak comes first on the anchor's side: before the card below or to the
    // right of the anchor, after it above or to the left.
    var axis: ui_layout.Axis = .Vertical
    if across { axis = .Horizontal }
    card[0usize] = tip_node
    card[1usize] = box_node
    if pointing == .ChevronDown || pointing == .ChevronRight {
        card[0usize] = box_node
        card[1usize] = tip_node
    }
    var joined = widget.flex(0u64, ui_layout.Flex { axis: axis, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), card[0usize..2usize])
    if face.styled && !face.beak { joined = box_node }
    var outside = *dismiss
    if dirty { outside = widget.Submit { ctx: zero, invoke: zero } }
    let (made, made_error) = dismissable_by_offset_outside(a, key, anchor, placement, title, joined, dismiss, outside, offset, key + 1u64)
    if made_error != ok { ret (zero, made_error) }
    let (moved, moved_error) = entered_overlay(a, t, key, made, entering, 0.9, false)
    ret (moved, moved_error)
}

// The popover stays anchored except at compact touch size, where the same body
// and actions use the existing half-height modal bottom sheet without a beak.
fn popover_adaptive(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, placement: widget.Placement, title: str, content: widget.Node, actions: []const MenuItem, open: bool, busy: bool, dirty: bool, dismiss: *const widget.Submit, size: style.SizeClass) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    if size != .Compact || !touch {
        let (floating, floating_error) = popover_state(a, key, t, anchor, placement, title, content, actions, open, busy, dirty, dismiss)
        ret (floating, floating_error)
    }
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    if actions.len > 2usize { ret (zero, TooLarge) }
    var sheet_content = content
    if actions.len > 0usize {
        let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
        if parts_error != ok { ret (zero, TooLarge) }
        parts[0usize] = content
        let (action_row, action_row_error) = popover_action_row(a, key, t, actions, busy)
        if action_row_error != ok { ret (zero, action_row_error) }
        parts[1usize] = action_row
        sheet_content = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 12.0 }, style.defaults(), parts[0usize..2usize])
    }
    var height: f32 = 320.0
    if mem.address_of(t.runtime) != 0usize { height = widget.surface_size(t.runtime).height * 0.5 }
    var outside = *dismiss
    if dirty { outside = widget.Submit { ctx: zero, invoke: zero } }
    let (sheet_node, sheet_error) = edged(a, key, t, title, sheet_content, dismiss, outside, .Below, 0.0, height)
    ret (sheet_node, sheet_error)
}

// A sheet: a modal panel `width` wide along the right edge of the window, the
// window's height, with a title and a close button (keyed `key + 1`, `key + 2`)
// above the content, placed while `open`; Escape and a press outside fire
// `dismiss`. A modal dialog in the tree named by the title.
fn sheet(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, open: bool, dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var clamped = width
    if clamped < 256.0 { clamped = 256.0 }
    if clamped > 400.0 { clamped = 400.0 }
    let (made, made_error) = edged(a, key, t, title, content, dismiss, *dismiss, .Right, clamped, 0.0)
    ret (made, made_error)
}

fn sheet_state(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, open: bool, dirty: bool, dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var clamped = width
    if clamped < 256.0 { clamped = 256.0 }
    if clamped > 400.0 { clamped = 400.0 }
    var outside = *dismiss
    if dirty { outside = widget.Submit { ctx: zero, invoke: zero } }
    let (made, made_error) = edged(a, key, t, title, content, dismiss, outside, .Right, clamped, 0.0)
    ret (made, made_error)
}

fn sheet_with_actions(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, actions: []const DialogButton, open: bool, dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var clamped = width
    if clamped < 256.0 { clamped = 256.0 }
    if clamped > 400.0 { clamped = 400.0 }
    let (made, made_error) = edged_with_actions(a, key, t, title, content, dismiss, *dismiss, .Right, clamped, 0.0, actions)
    ret (made, made_error)
}

fn standard_sheet(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, open: bool, close: *const widget.Submit, width: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var clamped = width
    if clamped < 256.0 { clamped = 256.0 }
    if clamped > 400.0 { clamped = 400.0 }
    let (made, made_error) = edged_standard(a, key, t, title, content, close, .Right, clamped, 0.0)
    ret (made, made_error)
}

// A bottom sheet: the same along the bottom edge, the window's width and
// `height` tall; v2 (D977), a drag handle rather than the close button.
fn bottom_sheet(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, open: bool, dismiss: *const widget.Submit, height: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (made, made_error) = edged(a, key, t, title, content, dismiss, *dismiss, .Below, 0.0, height)
    ret (made, made_error)
}

fn bottom_sheet_state(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, open: bool, dirty: bool, dismiss: *const widget.Submit, height: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var outside = *dismiss
    if dirty { outside = widget.Submit { ctx: zero, invoke: zero } }
    let (made, made_error) = edged(a, key, t, title, content, dismiss, outside, .Below, 0.0, height)
    ret (made, made_error)
}

fn bottom_sheet_with_actions(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, actions: []const DialogButton, open: bool, dismiss: *const widget.Submit, height: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (made, made_error) = edged_with_actions(a, key, t, title, content, dismiss, *dismiss, .Below, 0.0, height, actions)
    ret (made, made_error)
}

fn standard_bottom_sheet(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, open: bool, close: *const widget.Submit, height: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var clamped = height
    if clamped < 64.0 { clamped = 64.0 }
    let (made, made_error) = edged_standard(a, key, t, title, content, close, .Below, 0.0, clamped)
    ret (made, made_error)
}

type SheetDetent = enum u8 { Peek, Half, Full }

fn sheet_detent_height(t: *const control.Theme, detent: SheetDetent, peek_height: f32) -> f32 {
    var peek = peek_height
    if peek < 64.0 { peek = 64.0 }
    var available: f32 = 640.0
    if mem.address_of(t.runtime) != 0usize {
        let surface = widget.surface_size(t.runtime)
        available = surface.height
    }
    var full: f32 = available - 72.0
    if full < 64.0 { full = 64.0 }
    if peek > full { peek = full }
    if detent == .Half { ret available * 0.5 }
    if detent == .Full { ret full }
    ret peek
}

fn sheet_detent_label(detent: SheetDetent) -> str {
    if detent == .Half { ret "half height" }
    if detent == .Full { ret "full height" }
    ret "peek height"
}

type SheetDrag = struct { moved: f32 }
type SheetDragging = struct { cell: *SheetDrag, has_cell: bool, tap: widget.Submit, settle: widget.Submit, threshold: f32 }

fn sheet_drag_cell(t: *const control.Theme, key: widget.Key) -> (*SheetDrag, bool) {
    var none: *SheetDrag = zero
    if mem.address_of(t.runtime) == 0usize { ret (none, false) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (none, false) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (none, false) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    let (kept, _, kept_error) = widget.state[SheetDrag](&build, key, SheetDrag { moved: 0.0 })
    if kept_error != ok { ret (none, false) }
    ret (kept, true)
}

fn sheet_drag(ctx: *void, g: widget.Gesture) -> err {
    let d = mem.cast[*SheetDragging](ctx)
    switch g {
    case .Tap as at:
        ret widget.fire_submit(d.tap)
    case .DragStart as at:
        if d.has_cell { d.cell.moved = 0.0 }
        ret ok
    case .DragMove as moved:
        if d.has_cell {
            d.cell.moved = moved.position.y - moved.start.y
            if d.cell.moved < 0.0 { d.cell.moved = 0.0 }
        }
        ret ok
    case .DragEnd as at:
        if !d.has_cell { ret ok }
        let moved = d.cell.moved
        d.cell.moved = 0.0
        if moved >= d.threshold { ret widget.fire_submit(d.settle) }
        ret ok
    default:
        ret ok
    }
}

fn bottom_sheet_detent(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, open: bool, dismiss: *const widget.Submit, cycle: *const widget.Submit, detent: SheetDetent, peek_height: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var settle = cycle
    if detent == .Peek { settle = dismiss }
    let (made, made_error) = edged_detent(a, key, t, title, content, dismiss, *dismiss, .Below, 0.0, sheet_detent_height(t, detent, peek_height), cycle, settle, sheet_detent_label(detent), false, true)
    ret (made, made_error)
}

fn standard_bottom_sheet_detent(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, open: bool, close: *const widget.Submit, cycle: *const widget.Submit, detent: SheetDetent, peek_height: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (made, made_error) = edged_detent(a, key, t, title, content, close, *close, .Below, 0.0, sheet_detent_height(t, detent, peek_height), cycle, cycle, sheet_detent_label(detent), true, false)
    ret (made, made_error)
}

fn sheet_with_back(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, open: bool, dismiss: *const widget.Submit, back: *const widget.Submit, width: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var clamped = width
    if clamped < 256.0 { clamped = 256.0 }
    if clamped > 400.0 { clamped = 400.0 }
    let (made, made_error) = edged_with_back(a, key, t, title, content, dismiss, *dismiss, .Right, clamped, 0.0, back)
    ret (made, made_error)
}

fn bottom_sheet_with_back(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, open: bool, dismiss: *const widget.Submit, back: *const widget.Submit, height: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (made, made_error) = edged_with_back(a, key, t, title, content, dismiss, *dismiss, .Below, 0.0, height, back)
    ret (made, made_error)
}

// A bottom sheet's drag handle (D977): 32 by 4, `radius-full`, `on-surface-variant`
// at 40%, centred 16 from the sheet's top.
fn sheet_handle(t: *const control.Theme, grips: []widget.Node) -> widget.Node {
    var grip = control.sized_style(32.0, 4.0)
    grip.radius = 2.0
    grip.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.4) }
    grips[0usize] = widget.box(0u64, grip, zero)
    var row = style.defaults()
    row.width = style.Length { Percent: 100.0 }
    row.padding.top = style.Length { Px: 16.0 }
    ret widget.aligned(0u64, .Center, .Start, row, grips[0usize..1usize])
}

fn sheet_resize_handle(a: *mem.Arena, key: widget.Key, t: *const control.Theme, grips: []widget.Node, cycle: *const widget.Submit, settle: *const widget.Submit, cell: *SheetDrag, has_cell: bool, value: str) -> (widget.Node, err) {
    var grip = control.sized_style(32.0, 4.0)
    grip.radius = 2.0
    grip.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.4) }
    grips[0usize] = widget.box(0u64, grip, zero)
    var holder = style.defaults()
    holder.width = style.Length { Percent: 100.0 }
    holder.height = style.Length { Px: 48.0 }
    holder.padding.top = style.Length { Px: 16.0 }
    grips[1usize] = widget.aligned(0u64, .Center, .Start, holder, grips[0usize..1usize])
    let state = control.control_state(t, key, true, false)
    var target_style = style.defaults()
    target_style.width = style.Length { Percent: 100.0 }
    target_style.height = style.Length { Px: 48.0 }
    target_style.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .OnSurface), control.state_opacity(t, state)) }
    let (region_body, region_body_error) = mem.alloc[widget.Node](a, 1usize)
    if region_body_error != ok { ret (zero, TooLarge) }
    let (dragging, dragging_error) = mem.alloc[SheetDragging](a, 1usize)
    if dragging_error != ok { ret (zero, TooLarge) }
    dragging[0usize] = SheetDragging { cell: cell, has_cell: has_cell, tap: *cycle, settle: *settle, threshold: 64.0 }
    var gestures = 1u8 | 4u8
    if has_cell { gestures |= 2u8 }
    region_body[0usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&dragging[0usize]), invoke: sheet_drag }, gestures: gestures, enabled: true, focusable: true }, target_style, grips[1usize..2usize])
    var sem: widget.Semantics = zero
    sem.role = 3u8
    sem.label = "Resize sheet"
    sem.value = value
    sem.actions = accessibility.ACTION_PRESS
    ret (widget.semantics(0u64, sem, style.defaults(), region_body[0usize..1usize]), ok)
}

// v2 (D977, docs/ux/components/Sheet): the header -- the `title-large` `on-surface`
// title (a heading keyed `key + 1`), 16 in, 56 tall (48 for a side sheet with a
// pointer), and on a side sheet a round Close button at the end (keyed `key + 2`,
// 40 across with a 24 `close`, 32 and 18 with a pointer, named "Close") -- over
// the content 16 in at the sides; a bottom sheet's drag handle above the header.
fn edged(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, dismiss: *const widget.Submit, outside: widget.Submit, placement: widget.Placement, width: f32, height: f32) -> (widget.Node, err) {
    var no_actions: []const DialogButton = zero
    let (made, made_error) = edged_full(a, key, t, title, content, dismiss, outside, placement, width, height, zero, no_actions, false, zero, zero, "", false)
    ret (made, made_error)
}

fn edged_with_back(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, dismiss: *const widget.Submit, outside: widget.Submit, placement: widget.Placement, width: f32, height: f32, back: *const widget.Submit) -> (widget.Node, err) {
    var no_actions: []const DialogButton = zero
    let (made, made_error) = edged_full(a, key, t, title, content, dismiss, outside, placement, width, height, back, no_actions, false, zero, zero, "", false)
    ret (made, made_error)
}

fn edged_with_actions(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, dismiss: *const widget.Submit, outside: widget.Submit, placement: widget.Placement, width: f32, height: f32, actions: []const DialogButton) -> (widget.Node, err) {
    let (made, made_error) = edged_full(a, key, t, title, content, dismiss, outside, placement, width, height, zero, actions, false, zero, zero, "", false)
    ret (made, made_error)
}

fn edged_standard(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, close: *const widget.Submit, placement: widget.Placement, width: f32, height: f32) -> (widget.Node, err) {
    var no_actions: []const DialogButton = zero
    let (made, made_error) = edged_full(a, key, t, title, content, close, *close, placement, width, height, zero, no_actions, true, zero, zero, "", false)
    ret (made, made_error)
}

fn edged_detent(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, dismiss: *const widget.Submit, outside: widget.Submit, placement: widget.Placement, width: f32, height: f32, cycle: *const widget.Submit, settle: *const widget.Submit, value: str, standard: bool, draggable: bool) -> (widget.Node, err) {
    var no_actions: []const DialogButton = zero
    let (made, made_error) = edged_full(a, key, t, title, content, dismiss, outside, placement, width, height, zero, no_actions, standard, cycle, settle, value, draggable)
    ret (made, made_error)
}

fn edged_full(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, dismiss: *const widget.Submit, outside: widget.Submit, placement: widget.Placement, width: f32, height: f32, back: *const widget.Submit, actions: []const DialogButton, standard: bool, resize: *const widget.Submit, settle: *const widget.Submit, resize_value: str, draggable: bool) -> (widget.Node, err) {
    if actions.len > 2usize { ret (zero, TooLarge) }
    let bottom = placement == .Below
    let (drag_cell, has_drag_cell) = sheet_drag_cell(t, key + 2u64)
    var drag_offset: f32 = 0.0
    if draggable && has_drag_cell { drag_offset = drag_cell.moved }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var heading = control.text_options()
    heading.role = .TitleLarge
    heading.wrap = .None
    let (title_node, title_error) = control.colored_text(a, key + 1u64, title, t, heading, style.color(t.tokens, .OnSurface))
    if title_error != ok { ret (zero, title_error) }
    let (bits, bits_error) = mem.alloc[widget.Node](a, 7usize)
    if bits_error != ok { ret (zero, TooLarge) }
    bits[0usize] = title_node
    var title_sem: widget.Semantics = zero
    title_sem.role = 25u8
    title_sem.label = title
    title_sem.level = 1u8
    bits[1usize] = widget.semantics(0u64, title_sem, style.defaults(), bits[0usize..1usize])
    let (header, header_error) = mem.alloc[widget.Node](a, 4usize)
    if header_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    let has_back = mem.address_of(back) != 0usize
    if has_back {
        let (back_button, back_error) = control.glyph_button(a, key + 3u64, t, .ArrowBack, "Back", back, control.if_else(touch, 40.0, 32.0), control.if_else(touch, 24.0, 18.0))
        if back_error != ok { ret (zero, back_error) }
        header[n] = back_button
        n += 1usize
    }
    header[n] = bits[1usize]
    n += 1usize
    header[n] = widget.spacer(0u64, 1.0)
    n += 1usize
    if !bottom {
        let (close, close_error) = control.glyph_button(a, key + 2u64, t, .Cross, "Close", dismiss, control.if_else(touch, 40.0, 32.0), control.if_else(touch, 24.0, 18.0))
        if close_error != ok { ret (zero, close_error) }
        header[n] = close
        n += 1usize
    }
    var bar = style.defaults()
    bar.width = style.Length { Percent: 100.0 }
    bar.height = style.Length { Px: control.if_else(!bottom && !touch, 48.0, 56.0) }
    bar.padding.left = style.Length { Px: control.if_else(has_back, 8.0, 16.0) }
    bar.padding.right = style.Length { Px: control.if_else(bottom, 16.0, 8.0) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var p = 0usize
    if bottom {
        if mem.address_of(resize) != 0usize {
            let (handle, handle_error) = sheet_resize_handle(a, key + 2u64, t, bits[3usize..5usize], resize, settle, drag_cell, draggable && has_drag_cell, resize_value)
            if handle_error != ok { ret (zero, handle_error) }
            parts[0usize] = handle
        } else {
            parts[0usize] = sheet_handle(t, bits[4usize..5usize])
        }
        p = 1usize
    }
    parts[p] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, bar, header[0usize..n])
    bits[5usize] = content
    parts[p + 1usize] = widget.padded(0u64, 16.0, 0.0, 16.0, 0.0, style.defaults(), bits[5usize..6usize])
    var part_count = p + 2usize
    if actions.len > 0usize {
        let (footer, footer_error) = mem.alloc[widget.Node](a, 2usize)
        if footer_error != ok { ret (zero, TooLarge) }
        let (rule, rule_error) = control.divider(a, 0u64, t, .Horizontal, 0.0)
        if rule_error != ok { ret (zero, rule_error) }
        footer[0usize] = rule
        let (buttons, buttons_error) = mem.alloc[widget.Node](a, actions.len)
        if buttons_error != ok { ret (zero, TooLarge) }
        var i = 0usize
        while i < actions.len {
            var options = control.button_options()
            options.variant = .Plain
            if actions[i].kind == .Default { options.variant = .Filled }
            if actions[i].kind == .Cancel { options.variant = .Outlined }
            if actions[i].kind == .Destructive { options.variant = .Danger }
            let (button, button_error) = control.button(a, key + 4u64 + u64(i), t, actions[i].label, &actions[i].action, options)
            if button_error != ok { ret (zero, button_error) }
            buttons[i] = button
            i += 1usize
        }
        var footer_style = style.defaults()
        footer_style.width = style.Length { Percent: 100.0 }
        footer_style.padding.top = style.Length { Px: 16.0 }
        footer_style.padding.right = style.Length { Px: 16.0 }
        footer_style.padding.bottom = style.Length { Px: 16.0 }
        footer_style.padding.left = style.Length { Px: 16.0 }
        footer[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, footer_style, buttons[0usize..actions.len])
        parts[part_count] = widget.spacer(0u64, 1.0)
        parts[part_count + 1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), footer[0usize..2usize])
        part_count += 2usize
    }
    let column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), parts[0usize..part_count])
    if standard {
        let (made, made_error) = standard_sheet_frame(a, key, t, title, column, placement, width, height)
        ret (made, made_error)
    }
    let (made, made_error) = sheet_frame(a, key, t, title, column, dismiss, outside, placement, width, height, drag_offset)
    ret (made, made_error)
}

// v2 (D977, docs/ux/components/Sheet, modal): over a `scrim` at 32% across the
// window, `surface-container-low` with elevation 3; along the bottom the window's
// width up to 640, centred, `height` tall (0: as tall as its content), its top
// corners `radius-xl`; along a side `width` wide and the window's height, its
// open edge's corners `radius-lg`. A modal dialog in the tree named `label`,
// labelled by the element keyed `key + 1`; Escape fires `dismiss` and a press
// outside fires `outside` (normally the same action).
fn sheet_frame(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, column: widget.Node, dismiss: *const widget.Submit, outside: widget.Submit, placement: widget.Placement, width: f32, height: f32, drag_offset: f32) -> (widget.Node, err) {
    let bottom = placement == .Below
    let (body, body_error) = mem.alloc[widget.Node](a, 6usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = column
    var raised = control.surface_options(t)
    raised.background = .SurfaceContainerLow
    raised.elevation = 3u8
    raised.padding = 0.0
    var panel = control.surface_style(t, raised)
    panel.overflow = .Clip
    panel.width = style.Length { Percent: 100.0 }
    panel.height = style.Length { Percent: 100.0 }
    if width > 0.0 { panel.width = style.Length { Px: width } }
    if bottom {
        let content_high: style.Length = .Auto
        panel.height = content_high
        if height > 0.0 { panel.height = style.Length { Px: height } }
        panel.max_width = style.Length { Px: 640.0 }
        let xl = t.tokens.radii.xl
        panel.corners = style.Corners { top_left: xl, top_right: xl, bottom_right: 0.0, bottom_left: 0.0 }
    } else {
        let lg = t.tokens.radii.lg
        panel.corners = style.Corners { top_left: lg, top_right: 0.0, bottom_right: 0.0, bottom_left: lg }
        if placement == .Left { panel.corners = style.Corners { top_left: 0.0, top_right: lg, bottom_right: lg, bottom_left: 0.0 } }
    }
    body[1usize] = widget.box(0u64, panel, body[0usize..1usize])
    var placed = body[1usize]
    if bottom {
        if drag_offset > 0.0 && height > 0.0 {
            var slot = style.defaults()
            slot.width = style.Length { Percent: 100.0 }
            slot.max_width = style.Length { Px: 640.0 }
            slot.height = style.Length { Px: height }
            body[2usize] = widget.positioned(0u64, 0.0, drag_offset, slot, body[1usize..2usize])
            body[3usize] = widget.stack(0u64, slot, body[2usize..3usize])
            placed = body[3usize]
        }
        var centre = style.defaults()
        centre.width = style.Length { Percent: 100.0 }
        body[4usize] = placed
        placed = widget.aligned(0u64, .Center, .End, centre, body[4usize..5usize])
    }
    // (D1431, docs/ux/components/Sheet, motion) It slides in from its edge over
    // `duration-medium-4` on the emphasized-decelerate curve from when it is
    // first built (`appeared_share`), the scrim fading in with it.
    var arrived = appeared_share(t, key, t.tokens.durations.medium4)
    // (D1492) Under reduced motion it does not slide: it fades in over
    // `duration-short-2`.
    var sheet_fade: f32 = 1.0
    if t.tokens.motion.reduced {
        sheet_fade = arrived
        arrived = 1.0
    }
    var away: geometry.Point = zero
    if bottom {
        var travel: f32 = 480.0
        if mem.address_of(t.runtime) != 0usize {
            let window = widget.surface_size(t.runtime)
            if window.height > 0.0 { travel = window.height }
        }
        away.y = travel * (1.0 - arrived)
    } else {
        var travel: f32 = 360.0
        if width > 0.0 { travel = width }
        away.x = travel * (1.0 - arrived)
        if placement == .Left { away.x = 0.0 - away.x }
    }
    let (sliding, sliding_error) = mem.alloc[widget.Node](a, 1usize)
    if sliding_error != ok { ret (zero, TooLarge) }
    sliding[0usize] = placed
    var sheet_look = style.defaults()
    sheet_look.opacity = sheet_fade
    placed = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: away }, sheet_look, sliding[0usize..1usize])
    // Its own slot: body[4] is the aligned node's child, and a node listed among
    // its own children would nest without end (TooDeep at any depth).
    body[5usize] = placed
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: zero, cancel_action: *dismiss, keys: zero }, style.defaults(), body[5usize..6usize])
    var sem: widget.Semantics = zero
    sem.role = 23u8
    sem.label = label
    sem.states = accessibility.STATE_MODAL
    sem.labelled_by = key + 1u64
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    let (made, made_error) = with_scrim_share(a, t, widget.overlay(key, widget.Overlay { anchor: 0u64, placement: placement, offset: zero, modal: true, dismiss: outside }, style.defaults(), framed[0usize..1usize]), arrived)
    ret (made, made_error)
}

// (D1431, D1491) How far a surface keyed `key` has come in: `control.appeared_share`
// (D1496 moved it there, for badges).
fn appeared_share(t: *const control.Theme, key: widget.Key, millis: u32) -> f32 {
    ret control.appeared_share(t, key, millis)
}

fn standard_sheet_frame(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, column: widget.Node, placement: widget.Placement, width: f32, height: f32) -> (widget.Node, err) {
    let bottom = placement == .Below
    let (panel_body, panel_body_error) = mem.alloc[widget.Node](a, 1usize)
    if panel_body_error != ok { ret (zero, TooLarge) }
    panel_body[0usize] = column
    var surface = control.surface_options(t)
    surface.background = .SurfaceContainerLow
    surface.elevation = 0u8
    if bottom { surface.elevation = 1u8 }
    surface.radius = 0.0
    surface.padding = 0.0
    var panel = control.surface_style(t, surface)
    panel.width = style.Length { Flex: 1.0 }
    panel.height = style.Length { Percent: 100.0 }
    panel.overflow = .Clip
    let panel_node = widget.box(0u64, panel, panel_body[0usize..1usize])
    var edge_axis: ui_layout.Axis = .Vertical
    if bottom { edge_axis = .Horizontal }
    let (edge, edge_error) = control.divider(a, 0u64, t, edge_axis, 0.0)
    if edge_error != ok { ret (zero, edge_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = edge
    parts[1usize] = panel_node
    if placement == .Left {
        parts[0usize] = panel_node
        parts[1usize] = edge
    }
    var frame = style.defaults()
    frame.width = style.Length { Px: width }
    frame.height = style.Length { Percent: 100.0 }
    var axis: ui_layout.Axis = .Horizontal
    if bottom {
        axis = .Vertical
        frame.width = style.Length { Percent: 100.0 }
        frame.max_width = style.Length { Px: 640.0 }
    }
    if height > 0.0 { frame.height = style.Length { Px: height } }
    let sheet_node = widget.flex(0u64, ui_layout.Flex { axis: axis, main: .Start, cross: .Stretch, gap: 0.0 }, frame, parts[0usize..2usize])
    let (semantic_body, semantic_body_error) = mem.alloc[widget.Node](a, 1usize)
    if semantic_body_error != ok { ret (zero, TooLarge) }
    semantic_body[0usize] = sheet_node
    var sem: widget.Semantics = zero
    sem.role = accessibility.ROLE_REGION
    sem.label = label
    sem.labelled_by = key + 1u64
    ret (widget.semantics(key, sem, style.defaults(), semantic_body[0usize..1usize]), ok)
}

// v2 (D977): an action sheet's row, full width, 48 tall, 16 at the sides, the
// `body-large` label in `ink` under the `on-surface` state layer; a button in the
// tree.
fn sheet_row(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, ink: paint.Color, action: *const widget.Submit) -> (widget.Node, err) {
    let (made, made_error) = sheet_row_with_icon(a, key, t, label, ink, .Info, false, false, action)
    ret (made, made_error)
}

fn sheet_row_with_icon(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, ink: paint.Color, icon: control.GlyphKind, has_icon: bool, destructive: bool, action: *const widget.Submit) -> (widget.Node, err) {
    let state = control.control_state(t, key, true, false)
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = control.with_alpha(style.color(t.tokens, .OnSurface), control.state_opacity(t, state))
    look.foreground = ink
    look.border_width = 0.0
    look.opacity = 1.0
    look.radius = 0.0
    look.custom_padding = true
    look.padding = 16.0
    look.padding_y = control.max_zero((48.0 - style.text_style(t.tokens, .BodyLarge).line_height) * 0.5)
    look.min_height = 48.0
    look.min_width = 24.0
    var caption = control.text_options()
    caption.role = .BodyLarge
    caption.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, label, t, caption, ink)
    if said_error != ok { ret (zero, said_error) }
    var content = said
    if has_icon {
        var icon_ink = style.color(t.tokens, .OnSurfaceVariant)
        if destructive { icon_ink = ink }
        let (mark, mark_error) = control.icon_square(a, icon_ink, icon, 24.0)
        if mark_error != ok { ret (zero, mark_error) }
        let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
        if parts_error != ok { ret (zero, TooLarge) }
        parts[0usize] = mark
        parts[1usize] = said
        content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 16.0 }, style.defaults(), parts[0usize..2usize])
    }
    let (made, made_error) = control.pressable_states_fill(a, key, t, 3u8, label, look, true, false, 0u32, 0u32, 0u64, action, true, content)
    ret (made, made_error)
}

// An action sheet: a bottom sheet of the actions keyed `key + 3 + index` (the
// destructive ones in the error colour) with a Cancel (keyed `key + 3 + count`)
// last that fires `dismiss`.
// v2 (D977, docs/ux/components/ActionSheet, sheet of rows): the modal bottom
// sheet (`surface-container-low`, `radius-xl` top corners, elevation 3, the drag
// handle, over the scrim), as tall as its content; the `title` (empty for none)
// a header in `body-small` `on-surface-variant` keyed `key + 1`, 16 in, 4 above
// and 8 below; the actions `sheet_row`s in `on-surface`, a destructive one in
// `error` after a 1px `outline-variant` divider with 8 around; Cancel last after
// another divider. Escape, the scrim and Cancel fire `dismiss`.
// Leading icons are `action_sheet_android_with_icons` (D1046), grouped iOS cards
// `action_sheet_ios` (D1048) and the pointer-host menu `action_sheet_menu` (D1047).
// ponytail: no host locale service -- callers provide translated copy when needed.
fn action_sheet(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, buttons: []const DialogButton, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let (made, made_error) = action_sheet_localized(a, key, t, title, buttons, "Cancel", open, dismiss)
    ret (made, made_error)
}

fn action_sheet_localized(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, buttons: []const DialogButton, cancel_label: str, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    var no_icons: []const control.GlyphKind = zero
    let (made, made_error) = action_sheet_form(a, key, t, title, buttons, no_icons, cancel_label, true, open, dismiss)
    ret (made, made_error)
}

fn action_sheet_android(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, buttons: []const DialogButton, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    var no_icons: []const control.GlyphKind = zero
    let (made, made_error) = action_sheet_form(a, key, t, title, buttons, no_icons, "", false, open, dismiss)
    ret (made, made_error)
}

fn action_sheet_android_with_icons(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, buttons: []const DialogButton, icons: []const control.GlyphKind, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let (made, made_error) = action_sheet_form(a, key, t, title, buttons, icons, "", false, open, dismiss)
    ret (made, made_error)
}

fn action_sheet_menu(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, title: str, buttons: []const DialogButton, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let (commands, commands_error) = mem.alloc[MenuCommand](a, buttons.len)
    if commands_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < buttons.len {
        commands[i] = menu_command(buttons[i].label, buttons[i].action)
        commands[i].destructive = buttons[i].kind == .Destructive
        commands[i].separated = commands[i].destructive
        i += 1usize
    }
    let (made, made_error) = menu_of(a, key, t, anchor, title, commands[0usize..buttons.len], open, dismiss)
    ret (made, made_error)
}

fn ios_action_row(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, ink: paint.Color, strong: bool, action: *const widget.Submit) -> (widget.Node, err) {
    let state = control.control_state(t, key, true, false)
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = control.with_alpha(style.color(t.tokens, .OnSurface), control.state_opacity(t, state))
    look.foreground = ink
    look.border_width = 0.0
    look.opacity = 1.0
    look.radius = 0.0
    look.custom_padding = true
    look.padding = 16.0
    look.padding_y = 16.0
    look.min_height = 56.0
    look.min_width = 24.0
    var caption = control.text_options()
    caption.role = .BodyLarge
    if strong { caption.role = .TitleMedium }
    caption.align = .Center
    caption.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, label, t, caption, ink)
    if said_error != ok { ret (zero, said_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = said
    var centred = style.defaults()
    centred.width = style.Length { Percent: 100.0 }
    let content = widget.aligned(0u64, .Center, .Center, centred, held[0usize..1usize])
    let (made, made_error) = control.pressable_states_fill(a, key, t, 3u8, label, look, true, false, 0u32, 0u32, 0u64, action, true, content)
    ret (made, made_error)
}

fn action_sheet_ios(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, buttons: []const DialogButton, cancel_label: str, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    if buttons.len > 6usize { ret (zero, TooLarge) }
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize * buttons.len + 1usize)
    if rows_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if title.len > 0usize {
        var heading = control.text_options()
        heading.role = .BodySmall
        let (said, said_error) = control.colored_text(a, key + 1u64, title, t, heading, style.color(t.tokens, .OnSurfaceVariant))
        if said_error != ok { ret (zero, said_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 2usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = said
        var centred = style.defaults()
        centred.width = style.Length { Percent: 100.0 }
        held[1usize] = widget.aligned(0u64, .Center, .Center, centred, held[0usize..1usize])
        rows[n] = widget.padded(0u64, 16.0, 12.0, 16.0, 12.0, style.defaults(), held[1usize..2usize])
        n += 1usize
    }
    var i = 0usize
    while i < buttons.len {
        if i > 0usize {
            let (rule, rule_error) = control.divider(a, 0u64, t, .Horizontal, 0.0)
            if rule_error != ok { ret (zero, rule_error) }
            rows[n] = rule
            n += 1usize
        }
        var ink = style.color(t.tokens, .Primary)
        if buttons[i].kind == .Destructive { ink = style.color(t.tokens, .Error) }
        let (row, row_error) = ios_action_row(a, key + 3u64 + u64(i), t, buttons[i].label, ink, false, &buttons[i].action)
        if row_error != ok { ret (zero, row_error) }
        rows[n] = row
        n += 1usize
        i += 1usize
    }
    var card_options = control.surface_options(t)
    card_options.background = .SurfaceContainerHigh
    card_options.elevation = 3u8
    card_options.radius = t.tokens.radii.xl
    card_options.padding = 0.0
    var card_style = control.surface_style(t, card_options)
    card_style.width = style.Length { Percent: 100.0 }
    card_style.overflow = .Clip
    // Dark: the ref's actions card is 1f1f1f.
    if t.tokens.palette == .Dark { card_style.background = paint.Brush { Solid: style.hex(0x1F1F1Fu32) } }
    let action_column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), rows[0usize..n])
    let (groups, groups_error) = mem.alloc[widget.Node](a, 2usize)
    if groups_error != ok { ret (zero, TooLarge) }
    let (action_body, action_body_error) = mem.alloc[widget.Node](a, 1usize)
    if action_body_error != ok { ret (zero, TooLarge) }
    action_body[0usize] = action_column
    groups[0usize] = widget.box(0u64, card_style, action_body[0usize..1usize])
    let (cancel, cancel_error) = ios_action_row(a, key + 3u64 + u64(buttons.len), t, cancel_label, style.color(t.tokens, .Primary), true, dismiss)
    if cancel_error != ok { ret (zero, cancel_error) }
    let (cancel_body, cancel_body_error) = mem.alloc[widget.Node](a, 1usize)
    if cancel_body_error != ok { ret (zero, TooLarge) }
    cancel_body[0usize] = cancel
    // The Cancel card is the lighter of the two (Flutter CupertinoActionSheet: white over the grey actions card, 2c2c2c over 1f1f1f).
    var cancel_options = card_options
    cancel_options.background = .SurfaceContainerLowest
    if t.tokens.palette == .Dark { cancel_options.background = .SurfaceContainerHighest }
    var cancel_style = control.surface_style(t, cancel_options)
    cancel_style.width = style.Length { Percent: 100.0 }
    cancel_style.overflow = .Clip
    // Dark: the ref's Cancel card is 2c2c2c (the palette's raised grey is lighter).
    if t.tokens.palette == .Dark { cancel_style.background = paint.Brush { Solid: style.hex(0x2C2C2Cu32) } }
    groups[1usize] = widget.box(0u64, cancel_style, cancel_body[0usize..1usize])
    var group_style = style.defaults()
    group_style.width = style.Length { Percent: 100.0 }
    let grouped = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 8.0 }, group_style, groups[0usize..2usize])
    let (inset_body, inset_body_error) = mem.alloc[widget.Node](a, 1usize)
    if inset_body_error != ok { ret (zero, TooLarge) }
    inset_body[0usize] = grouped
    let inset = widget.padded(0u64, 8.0, 0.0, 8.0, 8.0, group_style, inset_body[0usize..1usize])
    let (placed_body, placed_body_error) = mem.alloc[widget.Node](a, 1usize)
    if placed_body_error != ok { ret (zero, TooLarge) }
    placed_body[0usize] = inset
    let placed = widget.aligned(0u64, .Center, .End, group_style, placed_body[0usize..1usize])
    let (scoped_body, scoped_body_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_body_error != ok { ret (zero, TooLarge) }
    scoped_body[0usize] = placed
    var none: []const widget.Shortcut = zero
    let scoped = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: zero, cancel_action: *dismiss, keys: zero }, style.defaults(), scoped_body[0usize..1usize])
    let (semantic_body, semantic_body_error) = mem.alloc[widget.Node](a, 1usize)
    if semantic_body_error != ok { ret (zero, TooLarge) }
    semantic_body[0usize] = scoped
    var sem: widget.Semantics = zero
    sem.role = 23u8
    sem.label = title
    sem.states = accessibility.STATE_MODAL
    if title.len > 0usize { sem.labelled_by = key + 1u64 }
    let framed = widget.semantics(0u64, sem, style.defaults(), semantic_body[0usize..1usize])
    let (framed_body, framed_body_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_body_error != ok { ret (zero, TooLarge) }
    framed_body[0usize] = framed
    let top = widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .Below, offset: zero, modal: true, dismiss: *dismiss }, style.defaults(), framed_body[0usize..1usize])
    let (made, made_error) = with_scrim(a, t, top)
    ret (made, made_error)
}

fn action_sheet_form(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, buttons: []const DialogButton, icons: []const control.GlyphKind, cancel_label: str, has_cancel: bool, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    if icons.len != 0usize && icons.len != buttons.len { ret (zero, TooLarge) }
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize * buttons.len + 5usize)
    if rows_error != ok { ret (zero, TooLarge) }
    let (grips, grips_error) = mem.alloc[widget.Node](a, 2usize)
    if grips_error != ok { ret (zero, TooLarge) }
    rows[0usize] = sheet_handle(t, grips[0usize..1usize])
    var n = 1usize
    if title.len > 0usize {
        var small = control.text_options()
        small.role = .BodySmall
        let (said, said_error) = control.colored_text(a, key + 1u64, title, t, small, style.color(t.tokens, .OnSurfaceVariant))
        if said_error != ok { ret (zero, said_error) }
        grips[1usize] = said
        rows[n] = widget.padded(0u64, 16.0, 20.0, 16.0, 8.0, style.defaults(), grips[1usize..2usize])
        n += 1usize
    } else {
        rows[n] = widget.box(0u64, control.sized_style(1.0, 16.0), zero)
        n += 1usize
    }
    var i = 0usize
    var count = buttons.len
    if has_cancel { count += 1usize }
    while i < count {
        let cancelling = i == buttons.len
        var ink = style.color(t.tokens, .OnSurface)
        if !cancelling && buttons[i].kind == .Destructive { ink = style.color(t.tokens, .Error) }
        if cancelling || buttons[i].kind == .Destructive {
            let (rule, rule_error) = control.divider(a, 0u64, t, .Horizontal, 0.0)
            if rule_error != ok { ret (zero, rule_error) }
            let (lines, lines_error) = mem.alloc[widget.Node](a, 1usize)
            if lines_error != ok { ret (zero, TooLarge) }
            lines[0usize] = rule
            rows[n] = widget.padded(0u64, 0.0, 8.0, 0.0, 8.0, style.defaults(), lines[0usize..1usize])
            n += 1usize
        }
        var made: widget.Node = zero
        if cancelling {
            let (row, row_error) = sheet_row(a, key + 3u64 + u64(i), t, cancel_label, ink, dismiss)
            if row_error != ok { ret (zero, row_error) }
            made = row
        } else {
            var row: widget.Node = zero
            var row_error: err = ok
            if icons.len == buttons.len {
                let (icon_row, icon_row_error) = sheet_row_with_icon(a, key + 3u64 + u64(i), t, buttons[i].label, ink, icons[i], true, buttons[i].kind == .Destructive, &buttons[i].action)
                row = icon_row
                row_error = icon_row_error
            } else {
                let (plain_row, plain_row_error) = sheet_row(a, key + 3u64 + u64(i), t, buttons[i].label, ink, &buttons[i].action)
                row = plain_row
                row_error = plain_row_error
            }
            if row_error != ok { ret (zero, row_error) }
            made = row
        }
        rows[n] = made
        n += 1usize
        i += 1usize
    }
    rows[n] = widget.box(0u64, control.sized_style(1.0, 8.0), zero)
    n += 1usize
    let column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), rows[0usize..n])
    let (made, made_error) = sheet_frame(a, key, t, title, column, dismiss, *dismiss, .Below, 0.0, 0.0, 0.0)
    ret (made, made_error)
}

// ------------------------------------------------------------- pickers (D842, P2-10)

// Two decimal digits of `value` (0..99) into `out` at `at`; the new position.
fn write_two(out: []u8, at: usize, value: i64) -> usize {
    if at + 2usize > out.len { ret at }
    out[at] = u8(48i64 + value / 10i64 % 10i64)
    out[at + 1usize] = u8(48i64 + value % 10i64)
    ret at + 2usize
}

// Four decimal year digits for the picker range; preserve wider or signed years.
fn write_year(out: []u8, at: usize, value: i64) -> usize {
    if value < 0i64 || value >= 10000i64 { ret at + control.write_i64(out[at..out.len], value) }
    if at + 4usize > out.len { ret at }
    out[at] = u8(48i64 + value / 1000i64 % 10i64)
    out[at + 1usize] = u8(48i64 + value / 100i64 % 10i64)
    out[at + 2usize] = u8(48i64 + value / 10i64 % 10i64)
    out[at + 3usize] = u8(48i64 + value % 10i64)
    ret at + 4usize
}

// A date as `YYYY-MM-DD` into `out`; the length.
fn write_date(out: []u8, d: time.Date) -> usize {
    let year_len = write_year(out, 0usize, i64(d.year))
    if year_len == 0usize || year_len + 6usize > out.len { ret 0usize }
    out[year_len] = 45u8
    var at = write_two(out, year_len + 1usize, i64(d.month))
    out[at] = 45u8
    ret write_two(out, at + 1usize, i64(d.day))
}

// (D1231) The locale's numeric date form for the `language` tag's region: the
// order (0 day-month-year, 1 month-day-year, 2 year-month-day) and separator.
// An empty tag, or no region, keeps ISO 8601 (year-month-day with '-').
type DateForm = struct { order: u8, separator: u8 }

fn date_form(language: str) -> DateForm {
    var region = ""
    var at = 0usize
    while at + 3usize <= language.len {
        if (language[at] == 45u8 || language[at] == 95u8) && (at + 3usize == language.len || language[at + 3usize] == 45u8 || language[at + 3usize] == 95u8) {
            region = language[at + 1usize..at + 3usize]
        }
        at += 1usize
    }
    if region.len != 2usize { ret DateForm { order: 2u8, separator: 45u8 } }
    if week_region_in("US PH FM", region) { ret DateForm { order: 1u8, separator: 47u8 } }
    if week_region_in("JP CN TW HK", region) { ret DateForm { order: 2u8, separator: 47u8 } }
    if week_region_in("KR HU", region) { ret DateForm { order: 2u8, separator: 46u8 } }
    if week_region_in("SE LT CA", region) { ret DateForm { order: 2u8, separator: 45u8 } }
    if week_region_in("DE AT CH RU PL NO FI CZ SK DK TR UA RO BG HR RS SI EE LV IS", region) { ret DateForm { order: 0u8, separator: 46u8 } }
    ret DateForm { order: 0u8, separator: 47u8 }
}

// (D1231) A date in the locale's numeric form ("9/25/2026", "25.09.2026",
// "2026/09/25", or ISO "2026-09-25"); the length, 0 when `out` is shorter than 12.
fn write_date_in(out: []u8, d: time.Date, language: str) -> usize {
    if out.len < 12usize { ret 0usize }
    let form = date_form(language)
    if form.order == 2u8 {
        var at = write_year(out, 0usize, i64(d.year))
        out[at] = form.separator
        at = write_two(out, at + 1usize, i64(d.month))
        out[at] = form.separator
        ret write_two(out, at + 1usize, i64(d.day))
    }
    var at = 0usize
    if form.order == 1u8 {
        at = control.write_i64(out, i64(d.month))
        out[at] = form.separator
        at += 1usize
        at += control.write_i64(out[at..out.len], i64(d.day))
    } else {
        at = write_two(out, 0usize, i64(d.day))
        out[at] = form.separator
        at = write_two(out, at + 1usize, i64(d.month))
    }
    out[at] = form.separator
    at += 1usize
    ret write_year(out, at, i64(d.year))
}

// (D1231) The hint that names the locale's form: "mm/dd/yyyy", "dd.mm.yyyy",
// "yyyy/mm/dd" or "yyyy-mm-dd".
fn date_format_hint(language: str) -> str {
    let form = date_form(language)
    if form.order == 1u8 { ret "mm/dd/yyyy" }
    if form.order == 0u8 && form.separator == 46u8 { ret "dd.mm.yyyy" }
    if form.order == 0u8 { ret "dd/mm/yyyy" }
    if form.separator == 47u8 { ret "yyyy/mm/dd" }
    if form.separator == 46u8 { ret "yyyy.mm.dd" }
    ret "yyyy-mm-dd"
}

// (D1231, docs/ux/components/DatePicker) A typed date: the locale's numeric form
// with '/', '.' or '-', ISO "yyyy-mm-dd" always, the year optional (then
// `today`'s), "today", "tomorrow", "yesterday", or a day and an English month
// name either way round ("25 sep", "Sep 25 2026"). False for anything else or a
// day the month does not have.
fn parse_date(text: str, language: str, today: time.Date) -> (time.Date, bool) {
    var none: time.Date = zero
    var start = 0usize
    var end = text.len
    while start < end && text[start] == 32u8 { start += 1usize }
    while end > start && (text[end - 1usize] == 32u8 || text[end - 1usize] == 46u8) { end -= 1usize }
    let word = text[start..end]
    let base = time.days_from_civil(i64(today.year), i64(today.month), i64(today.day))
    var shift = 0i64
    var relative = false
    if clock_word(word, "today") { relative = true }
    if clock_word(word, "tomorrow") {
        relative = true
        shift = 1i64
    }
    if clock_word(word, "yesterday") {
        relative = true
        shift = -1i64
    }
    if relative {
        let (y, m, d) = time.civil_from_days(base + shift)
        ret (time.Date { year: i32(y), month: u8(m), day: u8(d) }, true)
    }
    // Up to three parts: runs of digits or letters, split by spaces, '/', '.', '-', ','.
    var numbers: [3]i64 = zero
    var widths: [3]usize = zero
    var month_word = 0i64
    var parts = 0usize
    var i = 0usize
    while i < word.len {
        let c = word[i]
        if c >= 48u8 && c <= 57u8 {
            var j = i
            var n = 0i64
            while j < word.len && word[j] >= 48u8 && word[j] <= 57u8 {
                n = n * 10i64 + i64(word[j] - 48u8)
                j += 1usize
            }
            if parts == 3usize || j - i > 4usize { ret (none, false) }
            numbers[parts] = n
            widths[parts] = j - i
            parts += 1usize
            i = j
        } else if clock_letter(c) {
            var j = i
            while j < word.len && clock_letter(word[j]) { j += 1usize }
            if month_word != 0i64 || j - i < 3usize { ret (none, false) }
            month_word = month_of_word(word[i..j])
            if month_word == 0i64 { ret (none, false) }
            i = j
        } else if c == 32u8 || c == 47u8 || c == 46u8 || c == 45u8 || c == 44u8 {
            i += 1usize
        } else {
            ret (none, false)
        }
    }
    var year = i64(today.year)
    var month = 0i64
    var day = 0i64
    if month_word != 0i64 {
        if parts == 0usize || parts > 2usize { ret (none, false) }
        month = month_word
        day = numbers[0usize]
        if parts == 2usize { year = numbers[1usize] }
    } else {
        if parts < 2usize { ret (none, false) }
        var order = date_form(language).order
        if widths[0usize] == 4usize { order = 2u8 }
        if order == 2u8 {
            if parts != 3usize { ret (none, false) }
            year = numbers[0usize]
            month = numbers[1usize]
            day = numbers[2usize]
        } else {
            if order == 1u8 {
                month = numbers[0usize]
                day = numbers[1usize]
            } else {
                day = numbers[0usize]
                month = numbers[1usize]
            }
            if parts == 3usize { year = numbers[2usize] }
            if parts == 3usize && widths[2usize] == 2usize { year += 2000i64 }
        }
    }
    if month < 1i64 || month > 12i64 || day < 1i64 || year < 1i64 || year > 9999i64 { ret (none, false) }
    if day > time.days_in_month(year, month) { ret (none, false) }
    ret (time.Date { year: i32(year), month: u8(month), day: u8(day) }, true)
}

// The month an English month word names (its first three letters), 0 for none.
fn month_of_word(word: str) -> i64 {
    let months = "janfebmaraprmayjunjulaugsepoctnovdec"
    var m = 0usize
    while m < 12usize {
        if (word[0usize] | 32u8) == months[3usize * m] && (word[1usize] | 32u8) == months[3usize * m + 1usize] && (word[2usize] | 32u8) == months[3usize * m + 2usize] { ret i64(m + 1usize) }
        m += 1usize
    }
    ret 0i64
}

// The weekday of a date, Monday 0 to Sunday 6.
fn weekday_of(year: i64, month: i64, day: i64) -> i64 {
    // 1970-01-01 was a Thursday, day 3 from Monday.
    let days = time.days_from_civil(year, month, day) + 3i64
    let w = days % 7i64
    if w < 0i64 { ret w + 7i64 }
    ret w
}

// (D1229) The first day of the week for a BCP 47 `language` tag, as a weekday
// from Monday (0): Sunday (6) where the region -- or, with none, the language --
// starts weeks on Sunday by CLDR, Saturday (5) for the Saturday regions, and
// Monday otherwise, including an empty tag.
fn week_start_of(language: str) -> usize {
    var region = ""
    var at = 0usize
    while at < language.len {
        if (language[at] == 45u8 || language[at] == 95u8) && at + 3usize <= language.len {
            if at + 3usize == language.len || language[at + 3usize] == 45u8 || language[at + 3usize] == 95u8 {
                region = language[at + 1usize..at + 3usize]
            }
        }
        at += 1usize
    }
    let sunday = "US CA MX BR JP KR TW HK MO IL PH IN ZA SA PE CO VE GT HN NI PA PR DO SV BZ JM TT BS KE ET ZW PK TH ID"
    let saturday = "AE AF BH DJ DZ EG IQ IR JO KW LY OM QA SD SY"
    if region.len == 2usize {
        if week_region_in(sunday, region) { ret 6usize }
        if week_region_in(saturday, region) { ret 5usize }
        ret 0usize
    }
    var lang_end = 0usize
    while lang_end < language.len && language[lang_end] != 45u8 && language[lang_end] != 95u8 { lang_end += 1usize }
    if lang_end == 2usize && (language_code_is(language, "ja") || language_code_is(language, "ko") || language_code_is(language, "he")) { ret 6usize }
    ret 0usize
}

fn ascii_lower(byte: u8) -> u8 {
    if byte >= 65u8 && byte <= 90u8 { ret byte + 32u8 }
    ret byte
}

fn ascii_same(left: str, right: str) -> bool {
    if left.len != right.len { ret false }
    var at = 0usize
    while at < left.len {
        if ascii_lower(left[at]) != ascii_lower(right[at]) { ret false }
        at += 1usize
    }
    ret true
}

// Whether `language` begins with the two-letter BCP 47 `code`, ignoring ASCII case.
fn language_code_is(language: str, code: str) -> bool {
    if language.len < 2usize || code.len != 2usize { ret false }
    ret ascii_same(language[0usize..2usize], code)
}

fn week_region_in(list: str, region: str) -> bool {
    if region.len != 2usize { ret false }
    var at = 0usize
    while at + 2usize <= list.len {
        if ascii_same(list[at..at + 2usize], region) { ret true }
        at += 3usize
    }
    ret false
}

// A calendar's pick of one day, and a turn to another month. A nonzero `focus`
// keeps a clicked day as the grid's roving tab stop.
type DayPick = struct { day: time.Date, pick: widget.Change[time.Date], runtime: *widget.Runtime, focus: widget.Key }

fn day_fire(ctx: *void) -> err {
    let p = mem.cast[*DayPick](ctx)
    let picked = widget.fire_change[time.Date](p.pick, p.day)
    if picked != ok || p.focus == 0u64 { ret picked }
    ret widget.focus_key(p.runtime, p.focus)
}

// `control.pressable` owns the common button surface. Calendar changes only its
// inner region's place in the tab order; pointer and semantic behavior stay shared.
fn calendar_tab_stop(a: *mem.Arena, node: widget.Node, tabbable: bool) -> (widget.Node, err) {
    if tabbable || node.children.len != 1usize { ret (node, ok) }
    let (inner, inner_error) = mem.alloc[widget.Node](a, 1usize)
    if inner_error != ok { ret (zero, TooLarge) }
    inner[0usize] = node.children[0usize]
    switch inner[0usize].kind {
    case .Region as region:
        var untabbed = region
        untabbed.focusable = false
        inner[0usize].kind = widget.Kind { Region: untabbed }
    default:
        ret (node, ok)
    }
    var out = node
    out.children = inner[0usize..1usize]
    ret (out, ok)
}

type DayMove = struct { shown: time.Date, target: time.Date, show: widget.Change[time.Date], runtime: *widget.Runtime, calendar: widget.Key }

fn moved_date(date: time.Date, days: i64) -> time.Date {
    let (year, month, day) = time.civil_from_days(time.days_from_civil(i64(date.year), i64(date.month), i64(date.day)) + days)
    ret time.Date { year: i32(year), month: u8(month), day: u8(day) }
}

fn day_move_fire(ctx: *void) -> err {
    let move = mem.cast[*DayMove](ctx)
    if move.target.year != move.shown.year || move.target.month != move.shown.month {
        let shown = widget.fire_change[time.Date](move.show, time.Date { year: move.target.year, month: move.target.month, day: 1u8 })
        if shown != ok { ret shown }
    }
    ret widget.focus_key(move.runtime, move.calendar + 3u64 + u64(move.target.day))
}

// Whether `d` lies in `from..to` inclusive (both given), for a range's tint.
fn within_range(d: time.Date, from: time.Date, to: time.Date) -> bool {
    let n = time.days_from_civil(i64(d.year), i64(d.month), i64(d.day))
    let lo = time.days_from_civil(i64(from.year), i64(from.month), i64(from.day))
    let hi = time.days_from_civil(i64(to.year), i64(to.month), i64(to.day))
    ret n >= lo && n <= hi
}

// (D1395) Whether `a` falls before `b`.
fn date_before(a: time.Date, b: time.Date) -> bool {
    ret time.days_from_civil(i64(a.year), i64(a.month), i64(a.day)) < time.days_from_civil(i64(b.year), i64(b.month), i64(b.day))
}

fn same_date(a: time.Date, b: time.Date) -> bool {
    ret a.year == b.year && a.month == b.month && a.day == b.day
}

// A calendar of the month `shown` (its day is ignored): a header of the month
// and year, a Previous button (keyed `key + 1`) and a Next button (`key + 2`),
// each reporting the first of the neighbouring month through `show`; then the
// weekday row and the weeks, Monday first, a day button keyed `key + 3 + day`
// reporting its date through `pick`, the day of `selected` marked and the days
// from `from` to `to` (when `ranged`) banded. Page Up and Page Down report the
// previous and next month through `show`; with Shift, the previous and next year.
// Left and Right move focus by one day, Up and Down by a week, and Home and End
// to the Monday and Sunday; movement across a month also reports it through `show`.
// The selected day (else today, else day 1) is the grid's one tab stop; keyboard
// movement and clicks carry that roving focus by stable day key.
// A grid in the tree named `label`, seven columns.
fn calendar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, shown: time.Date, selected: time.Date, has_selected: bool, ranged: bool, from: time.Date, to: time.Date, show: widget.Change[time.Date], pick: widget.Change[time.Date]) -> (widget.Node, err) {
    let (made, made_error) = calendar_marked(a, key, t, label, shown, selected, has_selected, ranged, from, to, shown, false, show, pick)
    ret (made, made_error)
}

// The same with `today` marked when `has_today`.
// v2 (D959, docs/ux/components/Calendar): cells 32 with a pointer (224 wide), 40
// on touch (280) with 4 between the weeks; the header 32 tall and 8 above the
// weekdays (48 on touch) holds the month's name and year in `title-small`
// `on-surface` (`label-large` `on-surface-variant` on touch), then Previous and
// Next as round icon buttons the cell's size with `chevron-left` / `chevron-right`
// 18 (24 on touch) in `on-surface-variant`; the weekday row says Mo Tu We (M T W on
// touch) in `label-medium` `on-surface-variant`. A day is a disc the cell's size,
// its digits centred in `body-medium` `on-surface` under the `on-surface` state
// layer; today is a 1px `primary` ring with `primary` digits; the selected day --
// and in range mode both ends -- a `primary` disc with `on-primary` digits (winning
// over today); between the ends a `primary-container` band, reaching half a cell
// under each end's disc, with `on-primary-container` digits. Days of the
// neighbouring months stay empty cells.
// (D1229) The week starts on the theme language's first day (`week_start_of`):
// Monday by default, Sunday for "en-US", Saturday for "ar-EG".
// (D1307) `CalendarMarks.toggle_years` makes the title the month button and
// `year_view` shows the years (`year_grid`).
// (D1388) German, French and Spanish names, English otherwise.
fn calendar_marked(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, shown: time.Date, selected: time.Date, has_selected: bool, ranged: bool, from: time.Date, to: time.Date, today: time.Date, has_today: bool, show: widget.Change[time.Date], pick: widget.Change[time.Date]) -> (widget.Node, err) {
    var marks: CalendarMarks = zero
    let (made, made_error) = calendar_with(a, key, t, label, shown, selected, has_selected, ranged, from, to, today, has_today, show, pick, marks)
    ret (made, made_error)
}

// (D1244) What a calendar marks beyond the selection: a week-number column, a
// dot under days with `events`, and unavailable days -- those in `unavailable`,
// before `earliest` or after `latest`.
// (D1307) With `toggle_years` set the month and year are a button (keyed
// `key + 4095`) that fires it, and with `year_view` the days give way to years.
type CalendarMarks = struct { week_numbers: bool, events: []const time.Date, unavailable: []const time.Date, earliest: time.Date, has_earliest: bool, latest: time.Date, has_latest: bool, year_view: bool, toggle_years: *const widget.Submit, bare: bool, slot: f32 }

// (D1307) A year pill's press: show `day`'s month, then leave the year view.
type YearPick = struct { day: time.Date, show: widget.Change[time.Date], toggle: *const widget.Submit }

// (D1513) An arrow in the year grid: the pill it moves to (keyed `target`), and,
// when that pill is past the built rows, the viewport (keyed `viewport`) and the
// offset that puts its row in view.
type YearHop = struct { runtime: *widget.Runtime, target: widget.Key, viewport: widget.Key, offset: f32 }

fn year_hop_fire(ctx: *void) -> err {
    let h = mem.cast[*YearHop](ctx)
    let (s, state_error) = widget.state_of(h.runtime)
    if state_error != ok { ret ok }
    let (id, count) = widget.find_by_key(s, h.target)
    if count != 0usize { ret widget.focus(h.runtime, id) }
    let (view_id, view_count) = widget.find_by_key(s, h.viewport)
    if view_count != 0usize { try widget.scroll_to(h.runtime, view_id, h.offset) }
    ret widget.focus_key(h.runtime, h.target)
}

fn year_pick_fire(ctx: *void) -> err {
    let p = mem.cast[*YearPick](ctx)
    try widget.fire_change[time.Date](p.show, p.day)
    ret widget.fire_submit(*p.toggle)
}

// (D1307, docs/ux/components/Calendar, year view) Fifteen years in rows of three
// round `shown`'s (inside `earliest` and `latest`), each a pill 72 by 36 (64 by 32
// with a pointer), fully rounded, its year in `body-large` `on-surface-variant`
// (`primary` / `on-primary` for the shown year), keyed `key + 4096 + index`,
// showing that year's month and leaving the year view; `width` wide, `height`
// tall.
// (D1363) Left and Right move the focus a year, Up and Down a row of three.
// (D1422) The years run a century either side of the shown one (inside
// `earliest` and `latest`) in a viewport (keyed `key + 4094`) that opens with the
// shown year's row in the middle; the index counts from the first year listed.
// Only the rows in view (and one either side) are built.
// (D1473) The grid is one Tab stop: the focused pill, else the shown year's,
// else the first built.
// (D1513) An arrow past the built rows scrolls its row into view and focuses it.
fn year_grid(a: *mem.Arena, key: widget.Key, t: *const control.Theme, shown: time.Date, marks: *const CalendarMarks, show: widget.Change[time.Date], width: f32, height: f32) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var pill_w: f32 = 64.0
    var pill_h: f32 = 32.0
    if touch {
        pill_w = 72.0
        pill_h = 36.0
    }
    var first = shown.year - 100i32
    if marks.has_earliest && first < marks.earliest.year { first = marks.earliest.year }
    var last = shown.year + 100i32
    if marks.has_latest && last > marks.latest.year { last = marks.latest.year }
    if last < first { last = first }
    let count = usize(last - first + 1i32)
    // (D1422, docs/ux/components/Calendar, year view) The shown year's row stands
    // in the middle of the viewport when it opens or the shown year changes.
    let row_total = (count + 2usize) / 3usize
    let row_height = pill_h + 16.0
    var shown_row: f32 = 0.0
    if shown.year >= first && shown.year <= last { shown_row = f32(usize(shown.year - first) / 3usize) }
    let content_height = f32(row_total) * row_height
    var opening_offset = shown_row * row_height - (height - row_height) * 0.5
    if opening_offset > content_height - height { opening_offset = content_height - height }
    if opening_offset < 0.0 { opening_offset = 0.0 }
    var seen_offset = opening_offset
    if mem.address_of(t.runtime) != 0usize {
        let (s, state_error) = widget.state_of(t.runtime)
        if state_error == ok {
            let (view_id, view_found) = widget.find_by_key(s, key + 4094u64)
            if view_found == 1usize {
                let (current, has_current) = widget.scroll_offset_of(t.runtime, view_id)
                if has_current { seen_offset = current }
            }
        }
    }
    let (first_row, row_span) = widget.visible_range(seen_offset, height, row_total, row_height)
    let start = first_row * 3usize
    var stop = (first_row + row_span) * 3usize
    if stop > count { stop = count }
    let (picks, picks_error) = mem.alloc[YearPick](a, count)
    let (presses, presses_error) = mem.alloc[widget.Submit](a, count)
    let (pills, pills_error) = mem.alloc[widget.Node](a, count)
    let (rows, rows_error) = mem.alloc[widget.Node](a, row_span + 1usize)
    let (hops, hops_error) = mem.alloc[YearHop](a, 4usize * count)
    let (hop_keys, hop_keys_error) = mem.alloc[widget.Shortcut](a, 4usize * count)
    if picks_error != ok || presses_error != ok || pills_error != ok || rows_error != ok || hops_error != ok || hop_keys_error != ok { ret (zero, TooLarge) }
    var tab_index = start
    if shown.year >= first && usize(shown.year - first) >= start && usize(shown.year - first) < stop { tab_index = usize(shown.year - first) }
    var seek = start
    while seek < stop && mem.address_of(t.runtime) != 0usize {
        if widget.focus_within(t.runtime, key + 4096u64 + u64(seek)) {
            tab_index = seek
            break
        }
        seek += 1usize
    }
    var i = start
    while i < stop {
        let year = first + i32(i)
        let chosen = year == shown.year
        let pill_key = key + 4096u64 + u64(i)
        picks[i] = YearPick { day: time.Date { year: year, month: shown.month, day: 1u8 }, show: show, toggle: marks.toggle_years }
        presses[i] = widget.Submit { ctx: mem.cast[*void](&picks[i]), invoke: year_pick_fire }
        let state = control.control_state(t, pill_key, true, chosen)
        var look = style.resolve(t.tokens, .Plain, state)
        var ink = style.color(t.tokens, .OnSurfaceVariant)
        var ground = paint.rgba(0.0, 0.0, 0.0, 0.0)
        if chosen {
            ink = style.color(t.tokens, .OnPrimary)
            ground = style.color(t.tokens, .Primary)
        }
        look.background = style.layer(ground, ink, control.state_opacity(t, state))
        look.foreground = ink
        look.border_width = 0.0
        look.radius = pill_h * 0.5
        look.custom_padding = true
        look.padding = 0.0
        look.padding_start = 0.0
        look.padding_y = 0.0
        look.min_width = pill_w
        look.min_height = pill_h
        let (digits, digits_error) = mem.alloc[u8](a, 12usize)
        if digits_error != ok { ret (zero, TooLarge) }
        let digit_count = control.write_i64(digits, i64(year))
        var caption = control.text_options()
        caption.role = .BodyLarge
        caption.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, digits[0usize..digit_count], t, caption, ink)
        if said_error != ok { ret (zero, said_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = said
        let content = widget.aligned(0u64, .Center, .Center, control.sized_style(pill_w, pill_h), held[0usize..1usize])
        let (pressed_pill, pill_error) = control.pressable(a, pill_key, t, 3u8, digits[0usize..digit_count], look, true, chosen, &presses[i], content)
        if pill_error != ok { ret (zero, pill_error) }
        let (pill, tab_error) = calendar_tab_stop(a, pressed_pill, i == tab_index)
        if tab_error != ok { ret (zero, tab_error) }
        // (D1363, docs/ux/components/Calendar, year view) The arrows: Left 37, Up
        // 38, Right 39, Down 40, each to the year that far off, held at the ends.
        var hop = 0usize
        while hop < 4usize {
            var to = i
            if hop == 0usize && i > 0usize { to = i - 1usize }
            if hop == 1usize && i >= 3usize { to = i - 3usize }
            if hop == 2usize && i + 1usize < count { to = i + 1usize }
            if hop == 3usize && i + 3usize < count { to = i + 3usize }
            // (D1513) A hop past the built rows scrolls its row into the middle.
            var hop_offset = f32(to / 3usize) * row_height - (height - row_height) * 0.5
            if hop_offset > content_height - height { hop_offset = content_height - height }
            if hop_offset < 0.0 { hop_offset = 0.0 }
            hops[4usize * i + hop] = YearHop { runtime: t.runtime, target: key + 4096u64 + u64(to), viewport: key + 4094u64, offset: hop_offset }
            hop_keys[4usize * i + hop] = widget.Shortcut { key: 37u32 + u32(hop), modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&hops[4usize * i + hop]), invoke: year_hop_fire } }
            hop += 1usize
        }
        let (held_pill, held_pill_error) = mem.alloc[widget.Node](a, 1usize)
        if held_pill_error != ok { ret (zero, TooLarge) }
        held_pill[0usize] = pill
        pills[i] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: hop_keys[4usize * i..4usize * i + 4usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), held_pill[0usize..1usize])
        i += 1usize
    }
    var r = 0usize
    while r < row_span {
        let row_start = (first_row + r) * 3usize
        var end = row_start + 3usize
        if end > count { end = count }
        rows[r] = widget.flex(key + 8192u64 + u64(first_row + r), ui_layout.Flex { axis: .Horizontal, main: .SpaceAround, cross: .Center, gap: 0.0 }, control.sized_style(width, row_height), pills[row_start..end])
        r += 1usize
    }
    var area = control.sized_style(width, height)
    area.overflow = .Clip
    ret (widget.scroll(key + 4094u64, widget.Scroll { axis: .Vertical, offset: opening_offset, overscroll: .Clamp, momentum: true, scrollbar: true, thumb: style.color(t.tokens, .Outline), change: zero, virtual_first: first_row, virtual_count: row_total, virtual_extent: row_height, fades: false, virtual_extras: zero }, area, rows[0usize..r]), ok)
}

fn date_listed(dates: []const time.Date, d: time.Date) -> bool {
    var i = 0usize
    while i < dates.len {
        if same_date(dates[i], d) { ret true }
        i += 1usize
    }
    ret false
}

fn date_unavailable(marks: *const CalendarMarks, d: time.Date) -> bool {
    let n = time.days_from_civil(i64(d.year), i64(d.month), i64(d.day))
    if marks.has_earliest && n < time.days_from_civil(i64(marks.earliest.year), i64(marks.earliest.month), i64(marks.earliest.day)) { ret true }
    if marks.has_latest && n > time.days_from_civil(i64(marks.latest.year), i64(marks.latest.month), i64(marks.latest.day)) { ret true }
    ret date_listed(marks.unavailable, d)
}

// (D1277) Whether every day of the calendar row holding `d` is unavailable.
fn week_unavailable(marks: *const CalendarMarks, d: time.Date, week_start: usize) -> bool {
    if marks.unavailable.len == 0usize && !marks.has_earliest && !marks.has_latest { ret false }
    let column = (weekday_of(i64(d.year), i64(d.month), i64(d.day)) + 7i64 - i64(week_start)) % 7i64
    var day = moved_date(d, 0i64 - column)
    var k = 0usize
    while k < 7usize {
        if !date_unavailable(marks, day) { ret false }
        day = moved_date(day, 1i64)
        k += 1usize
    }
    ret true
}

fn date_of_slot(shown: time.Date, slot: usize, first_weekday: i64) -> time.Date {
    ret time.Date { year: shown.year, month: shown.month, day: u8(slot - usize(first_weekday) + 1usize) }
}

// The ISO 8601 week of the day `count` days from 1970-01-01: the week holding the
// year's first Thursday is week 1.
fn iso_week_of(count: i64) -> i64 {
    var weekday = (count + 3i64) % 7i64
    if weekday < 0i64 { weekday += 7i64 }
    let thursday = count - weekday + 3i64
    let (thursday_year, _, _) = time.civil_from_days(thursday)
    ret (thursday - time.days_from_civil(thursday_year, 1i64, 1i64)) / 7i64 + 1i64
}

// (D1244, docs/ux/components/Calendar) `calendar_marked` with `marks`: week numbers
// stand in a column the cell's width at the start, in `label-small`
// `on-surface-variant` -- the ISO week of the row's Monday; an event day has a 4
// `tertiary` dot centred 4 above its cell's bottom; an unavailable day's digits
// are `on-surface` at 38% under no state layer, a press does nothing and the tree
// calls it disabled, though arrow keys still reach it.
// (D1276) A day's name is its full date ("Tuesday, 10 March 2026").
// (D1277) Up and Down skip a week whose every day is unavailable.
// (D1388) Its names follow the theme language (de, fr, es; English otherwise).
fn calendar_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, shown: time.Date, selected: time.Date, has_selected: bool, ranged: bool, from: time.Date, to: time.Date, today: time.Date, has_today: bool, show: widget.Change[time.Date], pick: widget.Change[time.Date], marks: CalendarMarks) -> (widget.Node, err) {
    if t.tokens.profile == .Linux {
        let (gtk, gtk_error) = linux_calendar(a, key, t, label, shown, selected, has_selected, today, has_today, show, pick, ranged, from, to, marks)
        ret (gtk, gtk_error)
    }
    let year = i64(shown.year)
    let month = i64(shown.month)
    if month < 1i64 || month > 12i64 { ret (zero, TooLarge) }
    let days = time.days_in_month(year, month)
    let week_start = week_start_of(t.language)
    let first_weekday = (weekday_of(year, month, 1i64) + 7i64 - i64(week_start)) % 7i64
    let (turns, turns_error) = mem.alloc[DayPick](a, 4usize + usize(days))
    if turns_error != ok { ret (zero, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, 4usize + usize(days))
    if actions_error != ok { ret (zero, TooLarge) }
    var previous = time.Date { year: shown.year, month: shown.month - 1u8, day: 1u8 }
    if shown.month == 1u8 { previous = time.Date { year: shown.year - 1i32, month: 12u8, day: 1u8 } }
    var next = time.Date { year: shown.year, month: shown.month + 1u8, day: 1u8 }
    if shown.month == 12u8 { next = time.Date { year: shown.year + 1i32, month: 1u8, day: 1u8 } }
    turns[0usize] = DayPick { day: previous, pick: show, runtime: t.runtime, focus: 0u64 }
    turns[1usize] = DayPick { day: next, pick: show, runtime: t.runtime, focus: 0u64 }
    turns[2usize + usize(days)] = DayPick { day: time.Date { year: shown.year - 1i32, month: shown.month, day: 1u8 }, pick: show, runtime: t.runtime, focus: 0u64 }
    turns[3usize + usize(days)] = DayPick { day: time.Date { year: shown.year + 1i32, month: shown.month, day: 1u8 }, pick: show, runtime: t.runtime, focus: 0u64 }
    actions[0usize] = widget.Submit { ctx: mem.cast[*void](&turns[0usize]), invoke: day_fire }
    actions[1usize] = widget.Submit { ctx: mem.cast[*void](&turns[1usize]), invoke: day_fire }
    actions[2usize + usize(days)] = widget.Submit { ctx: mem.cast[*void](&turns[2usize + usize(days)]), invoke: day_fire }
    actions[3usize + usize(days)] = widget.Submit { ctx: mem.cast[*void](&turns[3usize + usize(days)]), invoke: day_fire }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var cell = t.tokens.sizes.control_sm
    var week_gap: f32 = 0.0
    var icon = t.tokens.sizes.icon_sm
    var head_height = t.tokens.sizes.control_sm
    var head_below: f32 = 8.0
    if touch {
        cell = t.tokens.sizes.control_md
        week_gap = 4.0
        icon = t.tokens.sizes.icon_md
        head_height = t.tokens.sizes.control_lg
        head_below = 0.0
    }
    let ink = style.color(t.tokens, .OnSurface)
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    // md-date-picker (Android): the weekday initials are on-surface.
    var week_ink = muted
    if t.tokens.profile == .MaterialLike { week_ink = style.color(t.tokens, .OnSurface) }
    let primary = style.color(t.tokens, .Primary)
    let clear = paint.rgba(0.0, 0.0, 0.0, 0.0)
    var lead = 0usize
    if marks.week_numbers { lead = 1usize }
    // (Android modal picker) A day sits in a slot wider than its disc: 48 dp slots round 40 dp discs, 8 dp between the weeks, the month row 24 in.
    var slot_w = cell
    if marks.slot > cell {
        slot_w = marks.slot
        week_gap = 8.0
    }
    let grid_width = f32(7usize + lead) * slot_w
    // An unavailable day's press, in the arena since the tree outlives this call.
    let (nothing, nothing_error) = mem.alloc[widget.Submit](a, 1usize)
    if nothing_error != ok { ret (zero, TooLarge) }
    var no_press: widget.Submit = zero
    nothing[0usize] = no_press
    // The header: the month and year, then Previous and Next at the end.
    let (head, head_error) = mem.alloc[widget.Node](a, 3usize)
    if head_error != ok { ret (zero, TooLarge) }
    let (title_bytes, title_error) = mem.alloc[u8](a, 24usize)
    if title_error != ok { ret (zero, TooLarge) }
    var title_len = control.copy_text(title_bytes, month_name_in(month, t.language))
    title_bytes[title_len] = 32u8
    title_len += 1usize
    title_len += control.write_i64(title_bytes[title_len..], year)
    var heading = control.text_options()
    heading.role = .TitleSmall
    heading.wrap = .None
    var heading_color = ink
    if touch {
        heading.role = .LabelLarge
        heading_color = muted
    }
    if t.tokens.profile == .CupertinoLike {
        // iOS: the month and year bold in the label colour, the turn arrows in the accent.
        heading.role = .Body
        heading.weight = 700u32
        heading_color = ink
    }
    let (title_node, title_node_error) = control.colored_text(a, 0u64, title_bytes[0usize..title_len], t, heading, heading_color)
    if title_node_error != ok { ret (zero, title_node_error) }
    var spread = title_node
    if slot_w > cell {
        let (inset, inset_error) = mem.alloc[widget.Node](a, 1usize)
        if inset_error != ok { ret (zero, TooLarge) }
        inset[0usize] = title_node
        spread = widget.padded(0u64, 12.0, 0.0, 0.0, 0.0, style.defaults(), inset[0usize..1usize])
    }
    spread.style.width = style.Length { Flex: 1.0 }
    head[0usize] = spread
    let years_toggle = mem.address_of(marks.toggle_years) != 0usize
    if years_toggle {
        // (D1307) The month button: the title and a `chevron-down` 18 (up while
        // the years show), expanded with the year view.
        let (bits, bits_error) = mem.alloc[widget.Node](a, 3usize)
        if bits_error != ok { ret (zero, TooLarge) }
        var turn: control.GlyphKind = .ChevronDown
        if marks.year_view { turn = .ChevronUp }
        let (turn_mark, turn_error) = control.mark_glyph(a, heading_color, turn, 18.0)
        if turn_error != ok { ret (zero, turn_error) }
        bits[0usize] = title_node
        bits[1usize] = turn_mark
        let month_state = control.control_state(t, key + 4095u64, true, false)
        var month_look = style.resolve(t.tokens, .Plain, month_state)
        month_look.background = style.layer(clear, heading_color, control.state_opacity(t, month_state))
        month_look.foreground = heading_color
        month_look.border_width = 0.0
        month_look.radius = head_height * 0.5
        month_look.custom_padding = true
        month_look.padding = 8.0
        month_look.padding_start = 8.0
        month_look.padding_y = 0.0
        month_look.min_height = head_height
        var month_states = 0u32
        var month_actions = accessibility.ACTION_EXPAND
        if marks.year_view {
            month_states = accessibility.STATE_EXPANDED
            month_actions = accessibility.ACTION_COLLAPSE
        }
        let (month_button, month_button_error) = control.pressable_states(a, key + 4095u64, t, 3u8, title_bytes[0usize..title_len], month_look, true, false, month_states, month_actions, 0u64, marks.toggle_years, widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), bits[0usize..2usize]))
        if month_button_error != ok { ret (zero, month_button_error) }
        bits[2usize] = month_button
        var grow = style.defaults()
        grow.width = style.Length { Flex: 1.0 }
        head[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, grow, bits[2usize..3usize])
    }
    var turn_side = cell
    if slot_w > cell { turn_side = slot_w }
    let (back, back_error) = month_turn(a, key + 1u64, t, .ChevronLeft, "Previous month", &actions[0usize], turn_side, icon)
    if back_error != ok { ret (zero, back_error) }
    head[1usize] = back
    let (forward, forward_error) = month_turn(a, key + 2u64, t, .ChevronRight, "Next month", &actions[1usize], turn_side, icon)
    if forward_error != ok { ret (zero, forward_error) }
    head[2usize] = forward
    // The weekdays, after an empty corner over the week numbers.
    let (names, names_error) = mem.alloc[widget.Node](a, 8usize)
    if names_error != ok { ret (zero, TooLarge) }
    if marks.week_numbers { names[0usize] = widget.box(0u64, control.sized_style(cell, cell), zero) }
    var weekday = 0usize
    while weekday < 7usize {
        var caption = control.text_options()
        caption.role = .LabelMedium
        caption.wrap = .None
        let (name_node, name_error) = control.colored_text(a, 0u64, weekday_name_in((week_start + weekday) % 7usize, touch, t.language), t, caption, week_ink)
        if name_error != ok { ret (zero, name_error) }
        let (named, named_error) = mem.alloc[widget.Node](a, 1usize)
        if named_error != ok { ret (zero, TooLarge) }
        named[0usize] = name_node
        names[lead + weekday] = widget.aligned(0u64, .Center, .Center, control.sized_style(slot_w, cell), named[0usize..1usize])
        weekday += 1usize
    }
    // The days: blanks before the first, then a disc a day, in rows of seven.
    let slots = usize(first_weekday) + usize(days)
    let weeks = (slots + 6usize) / 7usize
    var tab_day = 1usize
    if has_selected && selected.year == shown.year && selected.month == shown.month && selected.day >= 1u8 && i64(selected.day) <= days { tab_day = usize(selected.day) }
    if !has_selected && has_today && today.year == shown.year && today.month == shown.month && today.day >= 1u8 && i64(today.day) <= days { tab_day = usize(today.day) }
    var focused_day = 1usize
    while focused_day <= usize(days) {
        if widget.focus_within(t.runtime, key + 3u64 + u64(focused_day)) {
            tab_day = focused_day
            break
        }
        focused_day += 1usize
    }
    let (rows, rows_error) = mem.alloc[widget.Node](a, weeks)
    if rows_error != ok { ret (zero, TooLarge) }
    var week = 0usize
    while week < weeks {
        let (cells, cells_error) = mem.alloc[widget.Node](a, 8usize)
        if cells_error != ok { ret (zero, TooLarge) }
        if marks.week_numbers {
            let monday = time.days_from_civil(year, month, 1i64) + i64(week * 7usize) - first_weekday + (7i64 - i64(week_start)) % 7i64
            let (week_bytes, week_bytes_error) = mem.alloc[u8](a, 4usize)
            if week_bytes_error != ok { ret (zero, TooLarge) }
            let week_len = control.write_i64(week_bytes, iso_week_of(monday))
            var small = control.text_options()
            small.role = .LabelSmall
            small.wrap = .None
            let (week_text, week_text_error) = control.colored_text(a, 0u64, week_bytes[0usize..week_len], t, small, muted)
            if week_text_error != ok { ret (zero, week_text_error) }
            let (week_held, week_held_error) = mem.alloc[widget.Node](a, 1usize)
            if week_held_error != ok { ret (zero, TooLarge) }
            week_held[0usize] = week_text
            cells[0usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(cell, cell), week_held[0usize..1usize])
        }
        var column = 0usize
        while column < 7usize {
            let slot = week * 7usize + column
            var made = widget.box(0u64, control.sized_style(slot_w, cell), zero)
            if slot >= usize(first_weekday) && slot < slots {
                let day = slot - usize(first_weekday) + 1usize
                let date = time.Date { year: shown.year, month: shown.month, day: u8(day) }
                let day_key = key + 3u64 + u64(day)
                turns[1usize + day] = DayPick { day: date, pick: pick, runtime: t.runtime, focus: day_key }
                actions[1usize + day] = widget.Submit { ctx: mem.cast[*void](&turns[1usize + day]), invoke: day_fire }
                var end = has_selected && same_date(date, selected)
                if ranged { end = has_selected && (same_date(date, from) || same_date(date, to)) }
                let spans = ranged && !same_date(from, to)
                let inside = spans && within_range(date, from, to)
                let marked = has_today && same_date(date, today) && !end
                let unavailable = date_unavailable(&marks, date)
                var fill = clear
                var digit_color = ink
                var layer_color = ink
                var range_fill = style.color(t.tokens, .PrimaryContainer)
                var range_ink = style.color(t.tokens, .OnPrimaryContainer)
                // M3 (and the Flutter ref): the range band is `secondary-container`.
                if t.tokens.profile == .MaterialLike {
                    range_fill = style.color(t.tokens, .SecondaryContainer)
                    range_ink = style.color(t.tokens, .OnSecondaryContainer)
                }
                if inside { digit_color = range_ink }
                if marked { digit_color = primary }
                if unavailable && !end { digit_color = control.with_alpha(ink, t.tokens.states.disabled_content) }
                if end {
                    fill = primary
                    digit_color = style.color(t.tokens, .OnPrimary)
                    layer_color = digit_color
                }
                let state = control.control_state(t, day_key, true, end)
                var look = style.resolve(t.tokens, .Plain, state)
                look.background = style.layer(fill, layer_color, control.state_opacity(t, state))
                if unavailable { look.background = fill }
                look.foreground = digit_color
                look.border = primary
                look.border_width = 0.0
                if marked { look.border_width = 1.0 }
                // The Windows look draws its keyboard focus ring itself (the runtime ring is off): 2 px in the text colour round the disc.
                if t.tokens.profile == .Windows && (state.focus_visible || state.focused) && !unavailable {
                    look.border = style.color(t.tokens, .Text)
                    look.border_width = 2.0
                }
                look.radius = cell * 0.5
                look.custom_padding = true
                look.padding = 0.0
                look.padding_start = 0.0
                look.padding_y = 0.0
                look.min_width = cell
                look.min_height = cell
                let (digits, digits_error) = mem.alloc[u8](a, 4usize)
                if digits_error != ok { ret (zero, TooLarge) }
                let digit_count = control.write_i64(digits, i64(day))
                var caption = control.text_options()
                caption.role = .BodyMedium
                caption.wrap = .None
                let (label_node, label_error) = control.colored_text(a, 0u64, digits[0usize..digit_count], t, caption, digit_color)
                if label_error != ok { ret (zero, label_error) }
                let (centred, centred_error) = mem.alloc[widget.Node](a, 1usize)
                if centred_error != ok { ret (zero, TooLarge) }
                centred[0usize] = label_node
                let content = widget.aligned(0u64, .Center, .Center, control.sized_style(cell, cell), centred[0usize..1usize])
                var day_action = &actions[1usize + day]
                var day_states = 0u32
                if unavailable {
                    day_action = &nothing[0usize]
                    day_states = accessibility.STATE_DISABLED
                }
                // (D1276) A day is named by its full date, not its digits.
                let (spoken, spoken_error) = mem.alloc[u8](a, 40usize)
                if spoken_error != ok { ret (zero, TooLarge) }
                var said = control.copy_text(spoken, weekday_full(usize(weekday_of(year, month, i64(day)))))
                said += control.copy_text(spoken[said..40usize], ", ")
                said += control.write_i64(spoken[said..40usize], i64(day))
                said += control.copy_text(spoken[said..40usize], " ")
                said += control.copy_text(spoken[said..40usize], month_name_in(month, t.language))
                said += control.copy_text(spoken[said..40usize], " ")
                said += control.write_i64(spoken[said..40usize], year)
                let (pressed, pressed_error) = control.pressable_states(a, day_key, t, 3u8, spoken[0usize..said], look, true, end, day_states, 0u32, 0u64, day_action, content)
                if pressed_error != ok { ret (zero, pressed_error) }
                let (tabbed, tabbed_error) = calendar_tab_stop(a, pressed, day == tab_day)
                if tabbed_error != ok { ret (zero, tabbed_error) }
                var sized = tabbed
                sized.style.width = style.Length { Px: cell }
                sized.style.height = style.Length { Px: cell }
                made = sized
                if inside && !(slot_w > cell) {
                    // The band: the whole cell between the ends, the inner half at an end.
                    var band_x: f32 = 0.0
                    var band_width = cell
                    if same_date(date, from) {
                        band_x = cell * 0.5
                        band_width = cell * 0.5
                    }
                    if same_date(date, to) { band_width = cell * 0.5 }
                    var band = control.sized_style(band_width, cell)
                    band.background = paint.Brush { Solid: range_fill }
                    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
                    if layers_error != ok { ret (zero, TooLarge) }
                    var none: []const widget.Node = zero
                    layers[0usize] = widget.positioned(0u64, band_x, 0.0, band, none)
                    layers[1usize] = sized
                    made = widget.stack(0u64, control.sized_style(cell, cell), layers[0usize..2usize])
                }
                if date_listed(marks.events, date) {
                    var dot = control.sized_style(4.0, 4.0)
                    dot.background = paint.Brush { Solid: style.color(t.tokens, .Tertiary) }
                    dot.radius = 2.0
                    let (dotted, dotted_error) = mem.alloc[widget.Node](a, 2usize)
                    if dotted_error != ok { ret (zero, TooLarge) }
                    var no_children: []const widget.Node = zero
                    dotted[0usize] = made
                    dotted[1usize] = widget.positioned(0u64, cell * 0.5 - 2.0, cell - 8.0, dot, no_children)
                    made = widget.stack(0u64, control.sized_style(cell, cell), dotted[0usize..2usize])
                }
                let (moves, moves_error) = mem.alloc[DayMove](a, 6usize)
                if moves_error != ok { ret (zero, TooLarge) }
                let (move_actions, move_actions_error) = mem.alloc[widget.Submit](a, 6usize)
                if move_actions_error != ok { ret (zero, TooLarge) }
                let column_day = (weekday_of(i64(date.year), i64(date.month), i64(date.day)) + 7i64 - i64(week_start)) % 7i64
                moves[0usize] = DayMove { shown: shown, target: moved_date(date, -1i64), show: show, runtime: t.runtime, calendar: key }
                moves[1usize] = DayMove { shown: shown, target: moved_date(date, 1i64), show: show, runtime: t.runtime, calendar: key }
                // (D1277) Up and Down pass over a week whose every day is unavailable.
                var up_target = moved_date(date, -7i64)
                var down_target = moved_date(date, 7i64)
                var hops = 0usize
                while hops < 6usize && week_unavailable(&marks, up_target, week_start) {
                    up_target = moved_date(up_target, -7i64)
                    hops += 1usize
                }
                hops = 0usize
                while hops < 6usize && week_unavailable(&marks, down_target, week_start) {
                    down_target = moved_date(down_target, 7i64)
                    hops += 1usize
                }
                moves[2usize] = DayMove { shown: shown, target: up_target, show: show, runtime: t.runtime, calendar: key }
                moves[3usize] = DayMove { shown: shown, target: down_target, show: show, runtime: t.runtime, calendar: key }
                moves[4usize] = DayMove { shown: shown, target: moved_date(date, -column_day), show: show, runtime: t.runtime, calendar: key }
                moves[5usize] = DayMove { shown: shown, target: moved_date(date, 6i64 - column_day), show: show, runtime: t.runtime, calendar: key }
                var move_index = 0usize
                while move_index < 6usize {
                    move_actions[move_index] = widget.Submit { ctx: mem.cast[*void](&moves[move_index]), invoke: day_move_fire }
                    move_index += 1usize
                }
                let (day_keys, day_keys_error) = mem.alloc[widget.Shortcut](a, 6usize)
                if day_keys_error != ok { ret (zero, TooLarge) }
                day_keys[0usize] = widget.Shortcut { key: 37u32, modifiers: zero, action: move_actions[0usize] }
                day_keys[1usize] = widget.Shortcut { key: 39u32, modifiers: zero, action: move_actions[1usize] }
                day_keys[2usize] = widget.Shortcut { key: 38u32, modifiers: zero, action: move_actions[2usize] }
                day_keys[3usize] = widget.Shortcut { key: 40u32, modifiers: zero, action: move_actions[3usize] }
                day_keys[4usize] = widget.Shortcut { key: 36u32, modifiers: zero, action: move_actions[4usize] }
                day_keys[5usize] = widget.Shortcut { key: 35u32, modifiers: zero, action: move_actions[5usize] }
                let (day_node, day_node_error) = mem.alloc[widget.Node](a, 1usize)
                if day_node_error != ok { ret (zero, TooLarge) }
                day_node[0usize] = made
                made = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: day_keys[0usize..6usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), day_node[0usize..1usize])
            }
            if slot_w > cell && slot >= usize(first_weekday) && slot < slots {
                let (slotted, slotted_error) = mem.alloc[widget.Node](a, 1usize)
                if slotted_error != ok { ret (zero, TooLarge) }
                slotted[0usize] = made
                made = widget.aligned(0u64, .Center, .Center, control.sized_style(slot_w, cell), slotted[0usize..1usize])
                if ranged && !same_date(from, to) && within_range(date_of_slot(shown, slot, first_weekday), from, to) {
                    // A wide slot (docked calendar): the band runs unbroken across the slot, half a slot at an end.
                    var slot_x: f32 = 0.0
                    var slot_band = slot_w
                    if same_date(date_of_slot(shown, slot, first_weekday), from) {
                        slot_x = slot_w * 0.5
                        slot_band = slot_w * 0.5
                    }
                    if same_date(date_of_slot(shown, slot, first_weekday), to) { slot_band = slot_w * 0.5 }
                    var slot_style = control.sized_style(slot_band, cell)
                    slot_style.background = paint.Brush { Solid: style.color(t.tokens, .PrimaryContainer) }
                    if t.tokens.profile == .MaterialLike { slot_style.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) } }
                    let (slot_layers, slot_layers_error) = mem.alloc[widget.Node](a, 2usize)
                    if slot_layers_error != ok { ret (zero, TooLarge) }
                    var slot_none: []const widget.Node = zero
                    slot_layers[0usize] = widget.positioned(0u64, slot_x, 0.0, slot_style, slot_none)
                    slot_layers[1usize] = made
                    made = widget.stack(0u64, control.sized_style(slot_w, cell), slot_layers[0usize..2usize])
                }
            }
            cells[lead + column] = made
            column += 1usize
        }
        rows[week] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), cells[0usize..7usize + lead])
        week += 1usize
    }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var head_style = control.sized_style(grid_width, head_height)
    head_style.margin.bottom = style.Length { Px: head_below }
    parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, head_style, head[0usize..3usize])
    parts[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), names[0usize..7usize + lead])
    parts[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: week_gap }, style.defaults(), rows[0usize..weeks])
    // (D1423, docs/ux/components/Calendar, motion) A change of month slides the
    // days in from the side it came from (the end for a later month, mirrored
    // right to left) over `duration-medium-2` on `ease-standard`: the month
    // index eases on the calendar (slot `key + 1048590`) and the days stand the
    // part still to come a grid's width away, clipped to the grid.
    let month_index = f32(i64(shown.year) * 12i64 + i64(shown.month))
    let month_shown = control.eased_on(t, key, key + 1048590u64, month_index, false, t.tokens.durations.medium2)
    var slide = (month_index - month_shown) * grid_width
    if slide > grid_width { slide = grid_width }
    if slide < 0.0 - grid_width { slide = 0.0 - grid_width }
    if t.tokens.direction == .RightToLeft { slide = 0.0 - slide }
    let (sliding, sliding_error) = mem.alloc[widget.Node](a, 2usize)
    if sliding_error != ok { ret (zero, TooLarge) }
    sliding[0usize] = parts[2usize]
    sliding[1usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: slide, y: 0.0 } }, style.defaults(), sliding[0usize..1usize])
    var clip = style.defaults()
    clip.overflow = .Clip
    parts[2usize] = widget.box(0u64, clip, sliding[1usize..2usize])
    if slot_w > cell {
        // 48 dp week slots round 40 dp discs: 4 dp over the first week and under the last.
        var padded_clip = clip
        padded_clip.padding.top = style.Length { Px: 4.0 }
        padded_clip.padding.bottom = style.Length { Px: 4.0 }
        parts[2usize] = widget.box(0u64, padded_clip, sliding[1usize..2usize])
    }
    var part_count = 3usize
    if years_toggle && marks.year_view {
        // (D1307) The years stand where the weekdays and days would.
        let (years, years_error) = year_grid(a, key, t, shown, &marks, show, grid_width, cell * 7.0 + week_gap * 6.0)
        if years_error != ok { ret (zero, years_error) }
        parts[1usize] = years
        part_count = 2usize
    }
    // (D1424, docs/ux/components/Calendar, motion) Toggling the year view fades
    // the view coming in over `duration-short-4` (a share kept on the calendar,
    // slot `key + 1048591`).
    var view_goal: f32 = 0.0
    if years_toggle && marks.year_view { view_goal = 1.0 }
    let view_share = control.eased_on(t, key, key + 1048591u64, view_goal, false, t.tokens.durations.short4)
    var coming_in = 1.0 - view_share
    if view_goal > 0.0 { coming_in = view_share }
    let (fading, fading_error) = mem.alloc[widget.Node](a, 2usize)
    if fading_error != ok { ret (zero, TooLarge) }
    fading[0usize] = parts[1usize]
    fading[1usize] = parts[2usize]
    var faded = style.defaults()
    faded.opacity = coming_in
    parts[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, faded, fading[0usize..part_count - 1usize])
    part_count = 2usize
    let (column_node, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..part_count])
    // (D1461) `bare`: the days alone, without the month header or weekdays (a
    // month of the full-screen range form, whose weekdays stand once above all).
    if marks.bare { column_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), fading[1usize..2usize]) }
    var sem: widget.Semantics = zero
    sem.role = 30u8
    sem.label = label
    sem.column_count = u32(7usize + lead)
    sem.row_count = u32(weeks)
    let (calendar_node, calendar_node_error) = mem.alloc[widget.Node](a, 1usize)
    if calendar_node_error != ok { ret (zero, TooLarge) }
    calendar_node[0usize] = widget.semantics(key, sem, style.defaults(), column_node[0usize..1usize])
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 4usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    var shifted: input.Modifiers = zero
    shifted.shift = true
    shortcuts[0usize] = widget.Shortcut { key: 33u32, modifiers: zero, action: actions[0usize] }
    shortcuts[1usize] = widget.Shortcut { key: 34u32, modifiers: zero, action: actions[1usize] }
    shortcuts[2usize] = widget.Shortcut { key: 33u32, modifiers: shifted, action: actions[2usize + usize(days)] }
    shortcuts[3usize] = widget.Shortcut { key: 34u32, modifiers: shifted, action: actions[3usize + usize(days)] }
    ret (widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..4usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), calendar_node[0usize..1usize]), ok)
}

// A calendar's Previous or Next: a round icon button `size` across, its chevron
// `icon` in `on-surface-variant` under that colour's state layer.
fn month_turn(a: *mem.Arena, key: widget.Key, t: *const control.Theme, kind: control.GlyphKind, label: str, action: *const widget.Submit, size: f32, icon: f32) -> (widget.Node, err) {
    var muted = style.color(t.tokens, .OnSurfaceVariant)
    if t.tokens.profile == .CupertinoLike { muted = style.color(t.tokens, .Primary) }
    let state = control.control_state(t, key, true, false)
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = style.layer(paint.rgba(0.0, 0.0, 0.0, 0.0), muted, control.state_opacity(t, state))
    look.foreground = muted
    look.border_width = 0.0
    // The Windows look draws its keyboard focus ring itself (the runtime ring is off): 2 px in the text colour.
    if t.tokens.profile == .Windows && state.focus_visible {
        look.border = style.color(t.tokens, .Text)
        look.border_width = 2.0
    }
    look.radius = size * 0.5
    look.custom_padding = true
    look.padding = 0.0
    look.padding_start = 0.0
    look.padding_y = 0.0
    look.min_width = size
    look.min_height = size
    let (chevron, chevron_error) = control.mark_glyph(a, muted, kind, icon)
    if chevron_error != ok { ret (zero, chevron_error) }
    let (inner, inner_error) = mem.alloc[widget.Node](a, 1usize)
    if inner_error != ok { ret (zero, TooLarge) }
    inner[0usize] = chevron
    let content = widget.aligned(0u64, .Center, .Center, control.sized_style(size, size), inner[0usize..1usize])
    let (made, made_error) = control.pressable(a, key, t, 3u8, label, look, true, false, action, content)
    ret (made, made_error)
}

// (D1425) The order a language writes a date in: 0 month-day-year (no language,
// English in the US or with no region, and en-PH), 1 day-month-year (most), 2
// year-month-day (ja, zh, ko, hu, lt).
fn date_order_of(language: str) -> u8 {
    if language.len == 0usize { ret 0u8 }
    if language_code_is(language, "ja") || language_code_is(language, "zh") || language_code_is(language, "ko") || language_code_is(language, "hu") || language_code_is(language, "lt") { ret 2u8 }
    if language_code_is(language, "en") {
        if language.len == 2usize { ret 0u8 }
        if language.len >= 5usize {
            let region = language[3usize..5usize]
            if week_region_in("US PH", region) { ret 0u8 }
        }
    }
    ret 1u8
}

// (D1388, docs/ux/components/DatePicker, locale) A month's name in German,
// French or Spanish when the theme language is one, else English.
fn month_name_in(month: i64, language: str) -> str {
    if language_code_is(language, "de") {
        if month == 1i64 { ret "Januar" }
        if month == 2i64 { ret "Februar" }
        if month == 3i64 { ret "März" }
        if month == 4i64 { ret "April" }
        if month == 5i64 { ret "Mai" }
        if month == 6i64 { ret "Juni" }
        if month == 7i64 { ret "Juli" }
        if month == 8i64 { ret "August" }
        if month == 9i64 { ret "September" }
        if month == 10i64 { ret "Oktober" }
        if month == 11i64 { ret "November" }
        ret "Dezember"
    }
    if language_code_is(language, "fr") {
        if month == 1i64 { ret "janvier" }
        if month == 2i64 { ret "février" }
        if month == 3i64 { ret "mars" }
        if month == 4i64 { ret "avril" }
        if month == 5i64 { ret "mai" }
        if month == 6i64 { ret "juin" }
        if month == 7i64 { ret "juillet" }
        if month == 8i64 { ret "août" }
        if month == 9i64 { ret "septembre" }
        if month == 10i64 { ret "octobre" }
        if month == 11i64 { ret "novembre" }
        ret "décembre"
    }
    if language_code_is(language, "es") {
        if month == 1i64 { ret "enero" }
        if month == 2i64 { ret "febrero" }
        if month == 3i64 { ret "marzo" }
        if month == 4i64 { ret "abril" }
        if month == 5i64 { ret "mayo" }
        if month == 6i64 { ret "junio" }
        if month == 7i64 { ret "julio" }
        if month == 8i64 { ret "agosto" }
        if month == 9i64 { ret "septiembre" }
        if month == 10i64 { ret "octubre" }
        if month == 11i64 { ret "noviembre" }
        ret "diciembre"
    }
    ret month_name(month)
}

// (D1388) A weekday's column head (Monday 0) in German, French or Spanish when
// the theme language is one, else English.
fn weekday_name_in(day: usize, narrow: bool, language: str) -> str {
    if language_code_is(language, "de") {
        if narrow {
            if day == 0usize { ret "M" }
            if day == 1usize || day == 3usize { ret "D" }
            if day == 2usize { ret "M" }
            if day == 4usize { ret "F" }
            ret "S"
        }
        if day == 0usize { ret "Mo" }
        if day == 1usize { ret "Di" }
        if day == 2usize { ret "Mi" }
        if day == 3usize { ret "Do" }
        if day == 4usize { ret "Fr" }
        if day == 5usize { ret "Sa" }
        ret "So"
    }
    if language_code_is(language, "fr") {
        if narrow {
            if day == 0usize { ret "L" }
            if day == 1usize || day == 2usize { ret "M" }
            if day == 3usize { ret "J" }
            if day == 4usize { ret "V" }
            if day == 5usize { ret "S" }
            ret "D"
        }
        if day == 0usize { ret "lu" }
        if day == 1usize { ret "ma" }
        if day == 2usize { ret "me" }
        if day == 3usize { ret "je" }
        if day == 4usize { ret "ve" }
        if day == 5usize { ret "sa" }
        ret "di"
    }
    if language_code_is(language, "es") {
        if narrow {
            if day == 0usize { ret "L" }
            if day == 1usize || day == 2usize { ret "M" }
            if day == 3usize { ret "J" }
            if day == 4usize { ret "V" }
            if day == 5usize { ret "S" }
            ret "D"
        }
        if day == 0usize { ret "lu" }
        if day == 1usize { ret "ma" }
        if day == 2usize { ret "mi" }
        if day == 3usize { ret "ju" }
        if day == 4usize { ret "vi" }
        if day == 5usize { ret "sá" }
        ret "do"
    }
    ret weekday_name(day, narrow)
}

fn month_name(month: i64) -> str {
    if month == 1i64 { ret "January" }
    if month == 2i64 { ret "February" }
    if month == 3i64 { ret "March" }
    if month == 4i64 { ret "April" }
    if month == 5i64 { ret "May" }
    if month == 6i64 { ret "June" }
    if month == 7i64 { ret "July" }
    if month == 8i64 { ret "August" }
    if month == 9i64 { ret "September" }
    if month == 10i64 { ret "October" }
    if month == 11i64 { ret "November" }
    ret "December"
}

// Monday 0 to Sunday 6: short names with a pointer, narrow ones on touch.
// (D1276) A weekday's full English name, Monday first.
fn weekday_full(day: usize) -> str {
    if day == 0usize { ret "Monday" }
    if day == 1usize { ret "Tuesday" }
    if day == 2usize { ret "Wednesday" }
    if day == 3usize { ret "Thursday" }
    if day == 4usize { ret "Friday" }
    if day == 5usize { ret "Saturday" }
    ret "Sunday"
}

fn weekday_name(day: usize, narrow: bool) -> str {
    if narrow {
        if day == 0usize { ret "M" }
        if day == 1usize || day == 3usize { ret "T" }
        if day == 2usize { ret "W" }
        if day == 4usize { ret "F" }
        ret "S"
    }
    if day == 0usize { ret "Mo" }
    if day == 1usize { ret "Tu" }
    if day == 2usize { ret "We" }
    if day == 3usize { ret "Th" }
    if day == 4usize { ret "Fr" }
    if day == 5usize { ret "Sa" }
    ret "Su"
}

// A date picker: a field (keyed `key`) showing `value` as `YYYY-MM-DD` (or the
// label while there is none) firing `toggle`, with a calendar (keyed `key + 2`,
// in a flyout keyed `key + 1`) of the month `shown` below it while `open`; a pick
// reaches `pick`, a month turn `show`, and the flyout's dismissal is `toggle` again.
// Alt+Down opens a closed picker; opening requests focus on the selected day in
// the shown month, or day 1 otherwise.
fn date_picker(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, value: time.Date, has_value: bool, open: bool, toggle: *const widget.Submit, shown: time.Date, show: widget.Change[time.Date], pick: widget.Change[time.Date]) -> (widget.Node, err) {
    var footer: DateFooter = zero
    let (made, made_error) = dated(a, key, t, label, value, has_value, false, value, value, open, toggle, shown, show, pick, footer)
    ret (made, made_error)
}

// (D1258) The docked calendar's footer: `today` (picked by Today) and what Clear
// does; with `clear` unset there is no footer.
// (D1370) With `typing` the field is typed: the caller's `buffer` and `len`
// through `typed`, Enter committing what `parse_date` reads.
type DateFooter = struct { today: time.Date, clear: *const widget.Submit, typing: bool, buffer: []u8, len: usize, typed: widget.Change[str] }

// (D1258, docs/ux/components/DatePicker, docked) `date_picker` with the docked
// calendar's footer under the days: Today and Clear text buttons 32 tall, spread
// to the ends (keyed `key + 64` and `key + 65`). Today picks `footer.today`
// through `pick`, like a press on its day, and Clear fires `footer.clear`.
fn date_picker_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, value: time.Date, has_value: bool, open: bool, toggle: *const widget.Submit, shown: time.Date, show: widget.Change[time.Date], pick: widget.Change[time.Date], footer: DateFooter) -> (widget.Node, err) {
    let (made, made_error) = dated(a, key, t, label, value, has_value, false, value, value, open, toggle, shown, show, pick, footer)
    ret (made, made_error)
}

// A date range picker: the same over `from` and `to`, the field showing both,
// both ends marked and the days between banded; a pick reaches `pick` and the
// caller decides which end it sets.
fn date_range_picker(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, from: time.Date, to: time.Date, has_range: bool, open: bool, toggle: *const widget.Submit, shown: time.Date, show: widget.Change[time.Date], pick: widget.Change[time.Date]) -> (widget.Node, err) {
    var footer: DateFooter = zero
    let (made, made_error) = dated(a, key, t, label, from, has_range, true, from, to, open, toggle, shown, show, pick, footer)
    ret (made, made_error)
}

// (D1257, D1395) A typed date's Enter: the text as last built, parsed in the
// theme's language against `today`, reaching `picked` only when it reads as a
// date within the optional bounds.
type DateCommit = struct { text: str, language: str, today: time.Date, earliest: time.Date, latest: time.Date, picked: widget.Change[time.Date] }

// (D1366) Whether an element held the focus at the last build, kept on it.
type FocusMemo = struct { held: bool }

fn focus_memo(t: *const control.Theme, key: widget.Key) -> (*FocusMemo, bool) {
    var none: *FocusMemo = zero
    if mem.address_of(t.runtime) == 0usize { ret (none, false) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (none, false) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (none, false) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    let (kept, _, kept_error) = widget.state[FocusMemo](&build, key + 4099u64, FocusMemo { held: false })
    if kept_error != ok { ret (none, false) }
    ret (kept, true)
}

fn date_commit_fire(ctx: *void) -> err {
    let c = mem.cast[*DateCommit](ctx)
    let (day, read) = parse_date(c.text, c.language, c.today)
    if !read { ret ok }
    if c.earliest.year != 0i32 && date_before(day, c.earliest) { ret ok }
    if c.latest.year != 0i32 && date_before(c.latest, day) { ret ok }
    ret widget.fire_change[time.Date](c.picked, day)
}

// (D1257, docs/ux/components/DatePicker, input mode) A date typed into an
// outlined field (keyed `key`, the caller's `buffer` and `len` through `change`)
// `width` wide, with the locale's form ("mm/dd/yyyy") below it in `body-small`
// `on-surface-variant`. Enter commits what `parse_date` reads -- the locale's
// form, ISO, "25 sep", "today" -- through `picked`. Once the field loses the
// focus holding text that is no date, it turns `error` and the line below says
// "Enter a date as mm/dd/yyyy" in `error`, a live status tied to the field
// (keyed `key + 1`).
// (D1366) The build after the field loses the focus, a date it reads is
// rewritten in the locale's form through `change` ("25 sep" becomes
// "9/25/2026" in en-US).
// (D1395) `date_entry_within` adds the earliest and latest date and their message.
fn date_entry(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, change: widget.Change[str], picked: widget.Change[time.Date], today: time.Date, width: f32) -> (widget.Node, err) {
    var open_end: time.Date = zero
    let (made, made_error) = date_entry_within(a, key, t, label, buffer, len, change, picked, today, width, open_end, open_end)
    ret (made, made_error)
}

// (D1395) "September 8, 2026" in the theme language's month names.
fn write_long_date(out: []u8, d: time.Date, language: str) -> usize {
    var n = control.copy_text(out, month_name_in(i64(d.month), language))
    n += control.copy_text(out[n..out.len], " ")
    n += control.write_i64(out[n..out.len], i64(d.day))
    n += control.copy_text(out[n..out.len], ", ")
    n += control.write_i64(out[n..out.len], i64(d.year))
    ret n
}

// (D1395, docs/ux/components/DatePicker, invalid) `date_entry` held to
// `earliest` and `latest` (a year of 0 for no bound): a date read outside them,
// once the field has lost the focus, turns the field `error` with "Choose a date
// from September 8, 2026", "... up to ...", or "... from ... to ...".
fn date_entry_within(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, change: widget.Change[str], picked: widget.Change[time.Date], today: time.Date, width: f32, earliest: time.Date, latest: time.Date) -> (widget.Node, err) {
    let text = buffer[0usize..len]
    let (day, read) = parse_date(text, t.language, today)
    var focused = false
    if mem.address_of(t.runtime) != 0usize { focused = widget.focus_within(t.runtime, key) }
    // (D1366, docs/ux/components/DatePicker, input mode) Reformatted on blur.
    let (memo, has_memo) = focus_memo(t, key)
    if has_memo {
        if memo.held && !focused && read {
            let (formed, formed_error) = mem.alloc[u8](a, 16usize)
            if formed_error != ok { ret (zero, TooLarge) }
            let formed_len = write_date_in(formed, day, t.language)
            let rewritten = formed[0usize..formed_len]
            if formed_len > 0usize && !control.same_text(rewritten, text) {
                let told = widget.fire_change[str](change, rewritten)
                if told != ok { ret (zero, told) }
            }
        }
        memo.held = focused
    }
    let wrong = len > 0usize && !read && !focused
    let has_earliest = earliest.year != 0i32
    let has_latest = latest.year != 0i32
    let too_early = has_earliest && date_before(day, earliest)
    let too_late = has_latest && date_before(latest, day)
    let outside = read && !focused && (too_early || too_late)
    let hint = date_format_hint(t.language)
    let (commits, commits_error) = mem.alloc[DateCommit](a, 1usize)
    if commits_error != ok { ret (zero, TooLarge) }
    commits[0usize] = DateCommit { text: text, language: t.language, today: today, earliest: earliest, latest: latest, picked: picked }
    var options = control.field_options()
    options.width = width
    options.invalid = wrong || outside
    options.placeholder = hint
    options.on_raised = t.tokens.profile == .MaterialLike
    let (field_node, field_error) = control.text_field(a, key, t, label, buffer, len, change, widget.Submit { ctx: mem.cast[*void](&commits[0usize]), invoke: date_commit_fire }, options)
    if field_error != ok { ret (zero, field_error) }
    var line = control.Message { validity: .Valid, text: hint }
    if wrong {
        let (said, said_error) = mem.alloc[u8](a, 32usize)
        if said_error != ok { ret (zero, TooLarge) }
        var at = control.copy_text(said, "Enter a date as ")
        at += control.copy_text(said[at..said.len], hint)
        line = control.Message { validity: .Invalid, text: said[0usize..at] }
    }
    if outside {
        let (said, said_error) = mem.alloc[u8](a, 96usize)
        if said_error != ok { ret (zero, TooLarge) }
        var at = control.copy_text(said, "Choose a date ")
        if has_earliest {
            at += control.copy_text(said[at..said.len], "from ")
            at += write_long_date(said[at..said.len], earliest, t.language)
            if has_latest { at += control.copy_text(said[at..said.len], " to ") }
        } else {
            at += control.copy_text(said[at..said.len], "up to ")
        }
        if has_latest { at += write_long_date(said[at..said.len], latest, t.language) }
        line = control.Message { validity: .Invalid, text: said[0usize..at] }
    }
    let (message, message_error) = control.field_message(a, key + 1u64, t, line, key)
    if message_error != ok { ret (zero, message_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = field_node
    parts[1usize] = message
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 4.0 }, style.defaults(), parts[0usize..2usize]), ok)
}

// (D1461) A date's short words: "Sep 14".
fn short_date(a: *mem.Arena, d: time.Date, language: str) -> str {
    let (said, said_error) = mem.alloc[u8](a, 16usize)
    if said_error != ok || d.month < 1u8 || d.month > 12u8 { ret "" }
    let month = month_name_in(i64(d.month), language)
    var n = control.copy_text(said, month[0usize..3usize])
    n += control.copy_text(said[n..16usize], " ")
    n += control.write_i64(said[n..16usize], i64(d.day))
    ret said[0usize..n]
}

// (D1461, docs/ux/components/DatePicker, range, compact) The full-screen range
// form on compact touch hosts: on `surface-container-high`, `width` by `height`,
// a 56 top bar with Close (`key + 1`, firing `close`, as does Escape) and a Save
// text button (`key + 2`, firing `save`); "Select range" in `label-medium`
// `on-surface-variant`; the range in `headline-small` ("Sep 14 – Sep 18", "Sep 14
// – End date" while the end is open, "Start date – End date" before either); a
// sticky weekday row over a divider; then `months` months from `first`, each a
// `title-small` heading ("October 2026") over its days (a bare `calendar_with`
// keyed `key + 16384 x (index + 1)`, the range banded), scrolling vertically
// (`key + 3`). A day's press reaches `pick`. A modal dialog named "Select range";
// it slides up from the bottom over `duration-medium-4` as it first appears.
fn date_range_fullscreen(a: *mem.Arena, key: widget.Key, t: *const control.Theme, from: time.Date, has_from: bool, to: time.Date, has_to: bool, first: time.Date, months: usize, pick: widget.Change[time.Date], close: *const widget.Submit, save: *const widget.Submit, width: f32, height: f32) -> (widget.Node, err) {
    if months == 0usize || months > 24usize { ret (zero, TooLarge) }
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let ink = style.color(t.tokens, .OnSurface)
    // The top bar.
    let (bar, bar_error) = mem.alloc[widget.Node](a, 3usize)
    if bar_error != ok { ret (zero, TooLarge) }
    let (closer, closer_error) = control.glyph_action(a, key + 1u64, t, .Cross, "Close", close, 48.0, t.tokens.sizes.icon_md, ink, true, 0u32, 0u32, 0u64)
    if closer_error != ok { ret (zero, closer_error) }
    var plain = control.button_options()
    plain.variant = .Plain
    let (saver, saver_error) = control.button(a, key + 2u64, t, "Save", save, plain)
    if saver_error != ok { ret (zero, saver_error) }
    bar[0usize] = closer
    bar[1usize] = widget.spacer(0u64, 1.0)
    bar[2usize] = saver
    var bar_style = control.sized_style(width, 56.0)
    bar_style.padding = style.EdgeLengths { left: style.Length { Px: 4.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 12.0 }, bottom: style.Length { Px: 0.0 } }
    // The title and the range.
    var small = control.text_options()
    small.role = .LabelMedium
    small.wrap = .None
    let (titled, titled_error) = control.colored_text(a, 0u64, "Select range", t, small, muted)
    if titled_error != ok { ret (zero, titled_error) }
    let (summary_bytes, summary_error) = mem.alloc[u8](a, 48usize)
    if summary_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if has_from { n = control.copy_text(summary_bytes, short_date(a, from, t.language)) } else { n = control.copy_text(summary_bytes, "Start date") }
    n += control.copy_text(summary_bytes[n..48usize], " – ")
    if has_to { n += control.copy_text(summary_bytes[n..48usize], short_date(a, to, t.language)) } else { n += control.copy_text(summary_bytes[n..48usize], "End date") }
    var big = control.text_options()
    big.role = .HeadlineSmall
    big.wrap = .None
    let (summary, summary_node_error) = control.colored_text(a, key + 4u64, summary_bytes[0usize..n], t, big, ink)
    if summary_node_error != ok { ret (zero, summary_node_error) }
    let (headed, headed_error) = mem.alloc[widget.Node](a, 2usize)
    if headed_error != ok { ret (zero, TooLarge) }
    headed[0usize] = titled
    headed[1usize] = summary
    // The sticky weekdays.
    let week_start = week_start_of(t.language)
    let cell = t.tokens.sizes.control_md
    let (names, names_error) = mem.alloc[widget.Node](a, 14usize)
    if names_error != ok { ret (zero, TooLarge) }
    var weekday = 0usize
    while weekday < 7usize {
        var caption = control.text_options()
        caption.role = .LabelMedium
        caption.wrap = .None
        let (name_node, name_error) = control.colored_text(a, 0u64, weekday_name_in((week_start + weekday) % 7usize, true, t.language), t, caption, muted)
        if name_error != ok { ret (zero, name_error) }
        names[7usize + weekday] = name_node
        names[weekday] = widget.aligned(0u64, .Center, .Center, control.sized_style(cell, cell), names[7usize + weekday..8usize + weekday])
        weekday += 1usize
    }
    let (rule, rule_error) = control.divider(a, 0u64, t, .Horizontal, 0.0)
    if rule_error != ok { ret (zero, rule_error) }
    // The months, scrolling.
    let (month_parts, month_parts_error) = mem.alloc[widget.Node](a, 2usize * months)
    if month_parts_error != ok { ret (zero, TooLarge) }
    var heading = control.text_options()
    heading.role = .TitleSmall
    heading.wrap = .None
    var no_marks: CalendarMarks = zero
    no_marks.bare = true
    var m = 0usize
    while m < months {
        var year = i64(first.year)
        var month = i64(first.month) + i64(m)
        while month > 12i64 {
            month -= 12i64
            year += 1i64
        }
        let shown = time.Date { year: i32(year), month: u8(month), day: 1u8 }
        let (title_bytes, title_error) = mem.alloc[u8](a, 32usize)
        if title_error != ok { ret (zero, TooLarge) }
        var tn = control.copy_text(title_bytes, month_name_in(month, t.language))
        tn += control.copy_text(title_bytes[tn..32usize], " ")
        tn += control.write_i64(title_bytes[tn..32usize], year)
        let (title_node, title_node_error) = control.colored_text(a, 0u64, title_bytes[0usize..tn], t, heading, ink)
        if title_node_error != ok { ret (zero, title_node_error) }
        let (padded_title, padded_error) = mem.alloc[widget.Node](a, 1usize)
        if padded_error != ok { ret (zero, TooLarge) }
        padded_title[0usize] = title_node
        month_parts[2usize * m] = widget.padded(0u64, 24.0, 16.0, 24.0, 8.0, style.defaults(), padded_title[0usize..1usize])
        var selected = from
        if !has_from { selected = shown }
        var end = to
        if !has_to { end = from }
        let (days, days_error) = calendar_with(a, key + 16384u64 * u64(m + 1usize), t, title_bytes[0usize..tn], shown, selected, has_from, true, from, end, shown, false, zero, pick, no_marks)
        if days_error != ok { ret (zero, days_error) }
        month_parts[2usize * m + 1usize] = days
        m += 1usize
    }
    let (listing, listing_error) = mem.alloc[widget.Node](a, 1usize)
    if listing_error != ok { ret (zero, TooLarge) }
    listing[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), month_parts[0usize..2usize * months])
    let fixed_height = 56.0 + 16.0 + 40.0 + cell + t.tokens.sizes.divider + 24.0
    var viewport = control.sized_style(width, control.max_zero(height - fixed_height))
    viewport.overflow = .Clip
    // The page.
    let (column, column_error) = mem.alloc[widget.Node](a, 6usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bar_style, bar[0usize..3usize])
    column[1usize] = widget.padded(0u64, 24.0, 16.0, 24.0, 24.0, style.defaults(), headed[0usize..2usize])
    column[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, control.sized_style(width, cell), names[0usize..7usize])
    column[3usize] = rule
    column[4usize] = widget.scroll(key + 3u64, widget.Scroll { axis: .Vertical, offset: 0.0, overscroll: .Clamp, momentum: true, scrollbar: true, thumb: control.with_alpha(muted, 0.5), change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: zero }, viewport, listing[0usize..1usize])
    var page = control.sized_style(width, height)
    page.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
    page.overflow = .Clip
    let (framed, framed_error) = mem.alloc[widget.Node](a, 4usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, page, column[0usize..5usize])
    var none: []const widget.Shortcut = zero
    framed[1usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: zero, cancel_action: *close, keys: zero }, style.defaults(), framed[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 23u8
    sem.label = "Select range"
    sem.states = accessibility.STATE_MODAL
    framed[2usize] = widget.semantics(0u64, sem, style.defaults(), framed[1usize..2usize])
    // It slides up as it first appears.
    // (D1492) Under reduced motion it fades in instead.
    var arrived = appeared_share(t, key, t.tokens.durations.medium4)
    var modal_look = style.defaults()
    if t.tokens.motion.reduced {
        modal_look.opacity = arrived
        arrived = 1.0
    }
    framed[3usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: 0.0, y: height * (1.0 - arrived) } }, modal_look, framed[2usize..3usize])
    ret (widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: true, dismiss: *close }, style.defaults(), framed[3usize..4usize]), ok)
}

// (D1293) A modal date picker's state beyond the date: whether it is in input
// mode and what toggles it, the typed text's buffer and length and whom it tells,
// and today (for typed words like "tomorrow").
type DateModalOptions = struct { typing: bool, toggle_mode: *const widget.Submit, buffer: []u8, len: usize, typed: widget.Change[str], today: time.Date }

// (D1293, docs/ux/components/DatePicker, modal) The touch picker, a modal dialog
// (keyed `key`) titled "Select date": the pending date in `headline-large`
// ("Tue, Sep 15", "Select a date" with none) beside a 40 mode toggle
// (`key + 30`; "Switch to input" with an `edit` pencil, "Switch to calendar"
// with the calendar) over a divider, then the calendar (`key + 40`) of the
// month `shown` or, typing, `date_entry` (`key + 32`); Cancel fires `cancel`, OK
// `confirm`, and a pick in either mode reaches `pick` as the pending date.
// (D1369) "Select date" is a `label-medium` label in `on-surface-variant`
// (`dialog_labelled`).
// (D1461) `date_range_fullscreen` is the compact range form.
fn date_picker_modal(a: *mem.Arena, key: widget.Key, t: *const control.Theme, pending: time.Date, has_pending: bool, shown: time.Date, show: widget.Change[time.Date], pick: widget.Change[time.Date], open: bool, cancel: *const widget.Submit, confirm: *const widget.Submit, options: DateModalOptions) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (said, said_error) = mem.alloc[u8](a, 24usize)
    if said_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if has_pending && pending.month >= 1u8 && pending.month <= 12u8 {
        let weekday = weekday_full(usize(weekday_of(i64(pending.year), i64(pending.month), i64(pending.day))))
        n = control.copy_text(said, weekday[0usize..3usize])
        n += control.copy_text(said[n..24usize], ", ")
        let month = month_name_in(i64(pending.month), t.language)
        n += control.copy_text(said[n..24usize], month[0usize..3usize])
        n += control.copy_text(said[n..24usize], " ")
        n += control.write_i64(said[n..24usize], i64(pending.day))
    } else {
        n = control.copy_text(said, "Select a date")
    }
    var big = control.text_options()
    big.role = .HeadlineLarge
    big.wrap = .None
    let (date_line, date_line_error) = control.colored_text(a, 0u64, said[0usize..n], t, big, style.color(t.tokens, .OnSurface))
    if date_line_error != ok { ret (zero, date_line_error) }
    var toggle_glyph: control.GlyphKind = .Edit
    var toggle_name = "Switch to input"
    if options.typing {
        toggle_glyph = .Calendar
        toggle_name = "Switch to calendar"
    }
    let (mode_button, mode_error) = control.glyph_action(a, key + 30u64, t, toggle_glyph, toggle_name, options.toggle_mode, 40.0, t.tokens.sizes.icon_md, style.color(t.tokens, .OnSurfaceVariant), mem.address_of(options.toggle_mode) != 0usize, 0u32, 0u32, 0u64)
    if mode_error != ok { ret (zero, mode_error) }
    if t.tokens.profile == .MaterialLike {
        let (made_android, android_error) = date_modal_android(a, key, t, date_line, toggle_glyph, toggle_name, pending, has_pending, shown, show, pick, cancel, confirm, options)
        ret (made_android, android_error)
    }
    let (head, head_error) = mem.alloc[widget.Node](a, 3usize)
    if head_error != ok { ret (zero, TooLarge) }
    var grow = date_line
    grow.style.width = style.Length { Flex: 1.0 }
    head[0usize] = grow
    head[1usize] = mode_button
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var head_style = style.defaults()
    head_style.width = style.Length { Px: 7.0 * 40.0 }
    parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, head_style, head[0usize..2usize])
    var rule = control.sized_style(7.0 * 40.0, t.tokens.sizes.divider)
    rule.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
    parts[1usize] = widget.box(0u64, rule, zero)
    if options.typing {
        let (entry, entry_error) = date_entry(a, key + 32u64, t, "Date", options.buffer, options.len, options.typed, pick, options.today, 7.0 * 40.0)
        if entry_error != ok { ret (zero, entry_error) }
        parts[2usize] = entry
    } else {
        let (month, month_error) = calendar(a, key + 40u64, t, "Date", shown, pending, has_pending, false, pending, pending, show, pick)
        if month_error != ok { ret (zero, month_error) }
        parts[2usize] = month
    }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 12.0 }, style.defaults(), parts[0usize..3usize])
    let (buttons, buttons_error) = mem.alloc[DialogButton](a, 2usize)
    if buttons_error != ok { ret (zero, TooLarge) }
    buttons[0usize] = DialogButton { label: "Cancel", action: *cancel, kind: .Cancel }
    buttons[1usize] = DialogButton { label: "OK", action: *confirm, kind: .Default }
    let (made, made_error) = dialog_labelled(a, key, t, "Select date", content, buttons[0usize..2usize], cancel)
    ret (made, made_error)
}

// (Android, M3 modal date picker) A 360 wide card, 28 round on `surface-container-high` under the level 3 shade: a 120 tall header (the
// 14 / 20 label "Select date" 16 down, the headline 32 / 40 beside the 48 mode toggle, 24 in on the left and 12 on the right), a
// divider, the calendar on 48 dp day slots (12 at the sides; `CalendarMarks.slot`), and Cancel and OK as text buttons 8 above the
// card's 12 bottom padding.
fn date_modal_android(a: *mem.Arena, key: widget.Key, t: *const control.Theme, date_line: widget.Node, toggle_glyph: control.GlyphKind, toggle_name: str, pending: time.Date, has_pending: bool, shown: time.Date, show: widget.Change[time.Date], pick: widget.Change[time.Date], cancel: *const widget.Submit, confirm: *const widget.Submit, options: DateModalOptions) -> (widget.Node, err) {
    let entering = opening_share_over(t, key, true, t.tokens.durations.medium4)
    var label = control.text_options()
    label.role = .LabelLarge
    label.wrap = .None
    let (support, support_error) = control.colored_text(a, 0u64, "Select date", t, label, style.color(t.tokens, .OnSurfaceVariant))
    if support_error != ok { ret (zero, support_error) }
    let (mode_button, mode_error) = control.glyph_action(a, key + 30u64, t, toggle_glyph, toggle_name, options.toggle_mode, 48.0, 24.0, style.color(t.tokens, .OnSurfaceVariant), mem.address_of(options.toggle_mode) != 0usize, 0u32, 0u32, 0u64)
    if mode_error != ok { ret (zero, mode_error) }
    let (headline, headline_error) = mem.alloc[widget.Node](a, 2usize)
    if headline_error != ok { ret (zero, TooLarge) }
    var grow = date_line
    grow.style.width = style.Length { Flex: 1.0 }
    headline[0usize] = grow
    headline[1usize] = mode_button
    let (header_parts, header_parts_error) = mem.alloc[widget.Node](a, 2usize)
    if header_parts_error != ok { ret (zero, TooLarge) }
    header_parts[0usize] = support
    header_parts[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, control.sized_style(324.0, 48.0), headline[0usize..2usize])
    var header_style = control.sized_style(360.0, 120.0)
    header_style.padding = style.EdgeLengths { left: style.Length { Px: 24.0 }, top: style.Length { Px: 16.0 }, right: style.Length { Px: 12.0 }, bottom: style.Length { Px: 0.0 } }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 32.0 }, header_style, header_parts[0usize..2usize])
    var rule = control.sized_style(360.0, t.tokens.sizes.divider)
    rule.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
    parts[1usize] = widget.box(0u64, rule, zero)
    var days_node: widget.Node = zero
    if options.typing {
        let (entry, entry_error) = date_entry(a, key + 32u64, t, "Date", options.buffer, options.len, options.typed, pick, options.today, 312.0)
        if entry_error != ok { ret (zero, entry_error) }
        let (held_entry, held_entry_error) = mem.alloc[widget.Node](a, 1usize)
        if held_entry_error != ok { ret (zero, TooLarge) }
        held_entry[0usize] = entry
        days_node = widget.padded(0u64, 24.0, 21.0, 24.0, 0.0, style.defaults(), held_entry[0usize..1usize])
    } else {
        var marks: CalendarMarks = zero
        marks.slot = 48.0
        let (month, month_error) = calendar_with(a, key + 40u64, t, "Date", shown, pending, has_pending, false, pending, pending, options.today, true, show, pick, marks)
        if month_error != ok { ret (zero, month_error) }
        let (held_month, held_month_error) = mem.alloc[widget.Node](a, 1usize)
        if held_month_error != ok { ret (zero, TooLarge) }
        held_month[0usize] = month
        days_node = widget.padded(0u64, 12.0, 0.0, 12.0, 0.0, style.defaults(), held_month[0usize..1usize])
    }
    parts[2usize] = days_node
    let (buttons, buttons_error) = mem.alloc[widget.Node](a, 2usize)
    if buttons_error != ok { ret (zero, TooLarge) }
    var plain = control.button_options()
    plain.variant = .Plain
    let (cancel_button, cancel_error) = control.button(a, key + 3u64, t, "Cancel", cancel, plain)
    if cancel_error != ok { ret (zero, cancel_error) }
    let (ok_button, ok_error) = control.button(a, key + 4u64, t, "OK", confirm, plain)
    if ok_error != ok { ret (zero, ok_error) }
    buttons[0usize] = cancel_button
    buttons[1usize] = ok_button
    var actions_style = control.sized_style(360.0, 48.0)
    actions_style.padding = style.EdgeLengths { left: style.Length { Px: 12.0 }, top: style.Length { Px: 8.0 }, right: style.Length { Px: 12.0 }, bottom: style.Length { Px: 0.0 } }
    parts[3usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .End, cross: .Center, gap: 8.0 }, actions_style, buttons[0usize..2usize])
    var raised = control.surface_options(t)
    raised.background = .SurfaceContainerHigh
    raised.elevation = 0u8
    raised.radius = t.tokens.radii.xl
    raised.padding = 0.0
    var card_style = control.surface_style(t, raised)
    card_style.shade = 3u8
    card_style.width = style.Length { Px: 360.0 }
    card_style.padding.bottom = style.Length { Px: 12.0 }
    card_style.overflow = .Clip
    let (card, card_error) = mem.alloc[widget.Node](a, 1usize)
    if card_error != ok { ret (zero, TooLarge) }
    card[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, card_style, parts[0usize..4usize])
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: *confirm, cancel_action: *cancel, keys: zero }, style.defaults(), card[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 23u8
    sem.label = "Select date"
    sem.states = accessibility.STATE_MODAL
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    let (scaled, scaled_error) = scaled_in(a, t, framed[0usize], entering, 0.9)
    if scaled_error != ok { ret (zero, scaled_error) }
    framed[0usize] = scaled
    let (made, made_error) = with_scrim_share(a, t, widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: true, dismiss: *cancel }, style.defaults(), framed[0usize..1usize]), entering)
    if made_error != ok { ret (zero, made_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = made
    ret (widget.box(key + 8192u64, style.defaults(), held[0usize..1usize]), ok)
}

type DateOpen = struct { toggle: widget.Submit, runtime: *widget.Runtime, focus: widget.Key }

fn date_open_fire(ctx: *void) -> err {
    let o = mem.cast[*DateOpen](ctx)
    let opened = widget.fire_submit(o.toggle)
    if opened != ok { ret opened }
    ret widget.focus_key(o.runtime, o.focus)
}

// v2 (D959, docs/ux/components/DatePicker, docked): the field is the outlined
// read-only field (control.field_head) 40 tall with a pointer and 56 on touch, the
// label in its notch once a date is set, a trailing calendar mark 18 (24 on touch)
// in `on-surface-variant`, `primary` in the 2px `primary` outline while open, the
// field saying Expanded. The calendar stands 4 below it on `surface-container-high`
// with 12 corners and elevation 2, 8 above it and 12 at the sides and below, as
// wide as seven cells and 32 (256 with a pointer).
// (D1231) The value is written in the theme language's numeric form
// (`write_date_in`, ISO with no language); `parse_date` reads typed dates and
// `date_format_hint` names the form.
// (D1257) `date_entry` is the typed form (input mode) with its inline error.
// (D1258) `date_picker_with` adds the Today and Clear footer.
// (D1293) `date_picker_modal` is the touch form.
// (D1370, docs/ux/components/DatePicker, always typeable) With
// `footer.typing` the field is D960's clocked field with a calendar mark
// (editor `key`, the mark `key + 1` opening the calendar, the frame `key + 2`),
// Enter commits what `parse_date` reads through `pick`, and the calendar's keys
// move to `key + 1048576` on (its overlay `+ 1`, the month `+ 2`).
fn dated(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, value: time.Date, has_value: bool, ranged: bool, from: time.Date, to: time.Date, open: bool, toggle: *const widget.Submit, shown: time.Date, show: widget.Change[time.Date], pick: widget.Change[time.Date], footer: DateFooter) -> (widget.Node, err) {
    let (text_bytes, text_error) = mem.alloc[u8](a, 32usize)
    if text_error != ok { ret (zero, TooLarge) }
    var caption: str = label
    if has_value {
        var n = write_date_in(text_bytes, value, t.language)
        if ranged && n > 0usize && n + 13usize <= text_bytes.len {
            text_bytes[n] = 32u8
            text_bytes[n + 1usize] = 45u8
            text_bytes[n + 2usize] = 32u8
            n = n + 3usize + write_date_in(text_bytes[n + 3usize..text_bytes.len], to, t.language)
        }
        caption = text_bytes[0usize..n]
    }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var field_height = t.tokens.sizes.control_md
    var cell = t.tokens.sizes.control_sm
    if touch {
        field_height = t.tokens.sizes.control_xl
        cell = t.tokens.sizes.control_md
    }
    var trigger = toggle
    if !open {
        var focus_day = 1u8
        if has_value && shown.month >= 1u8 && shown.month <= 12u8 && value.year == shown.year && value.month == shown.month && value.day >= 1u8 && i64(value.day) <= time.days_in_month(i64(shown.year), i64(shown.month)) { focus_day = value.day }
        let (opens, opens_error) = mem.alloc[DateOpen](a, 1usize)
        if opens_error != ok { ret (zero, TooLarge) }
        let (open_actions, open_actions_error) = mem.alloc[widget.Submit](a, 1usize)
        if open_actions_error != ok { ret (zero, TooLarge) }
        opens[0usize] = DateOpen { toggle: *toggle, runtime: t.runtime, focus: base_of(key, footer.typing) + 5u64 + u64(focus_day) }
        open_actions[0usize] = widget.Submit { ctx: mem.cast[*void](&opens[0usize]), invoke: date_open_fire }
        trigger = &open_actions[0usize]
    }
    // (D1370) Typed, the calendar's keys stand clear of the field's.
    var base = key
    var anchor = key
    if footer.typing {
        base = key + 1048576u64
        anchor = key + 2u64
    }
    var head: widget.Node = zero
    if t.tokens.profile == .Linux {
        // GNOME: a menu button showing the date, its calendar in a popover (no typed field).
        let (face, face_width, face_error) = control.linux_menu_button(a, key, t, label, caption, zero, false, 0.0, 34.0, true, open, trigger, true)
        if face_error != ok { ret (zero, face_error) }
        head = face
        anchor = key
    } else if footer.typing && t.tokens.profile == .Windows {
        // The Windows look (docs/ui/looks, pickers): v3's TcxDateEdit, an edit with a drop button.
        var typed_look = control.field_options()
        typed_look.width = 120.0
        let (flat_head, flat_head_error) = control.win_edit_frame(a, key, t, label, footer.buffer, footer.len, footer.typed, open, trigger, typed_look)
        if flat_head_error != ok { ret (zero, flat_head_error) }
        head = flat_head
        anchor = key + 1048701u64
    } else if footer.typing {
        var typed_look = control.field_options()
        typed_look.width = 7.0 * cell + 32.0
        let (typed_head, typed_head_error) = clocked_field_glyph(a, key, t, label, footer.buffer, footer.len, footer.typed, "", true, open, trigger, typed_look, .Calendar)
        if typed_head_error != ok { ret (zero, typed_head_error) }
        head = typed_head
    } else if ranged && t.tokens.profile == .Windows {
        let (range_head, range_head_error) = looks_b_ov.windows_range_head(a, key, t, label, caption, has_value, open, trigger)
        if range_head_error != ok { ret (zero, range_head_error) }
        head = range_head
    } else {
        let (plain_head, plain_head_error) = control.field_head(a, key, t, label, caption, has_value, open, trigger, field_height, .Calendar, .Calendar, true)
        if plain_head_error != ok { ret (zero, plain_head_error) }
        head = plain_head
    }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = head
    var popup_node = widget.box(0u64, style.defaults(), zero)
    if open {
        // Android: the M3 docked picker is 360 wide, its day cells 48 dp apart (md.comp.date-picker.docked.container.width).
        var docked_marks: CalendarMarks = zero
        if t.tokens.profile == .MaterialLike { docked_marks.slot = 48.0 }
        let (month, month_error) = calendar_with(a, base + 2u64, t, label, shown, value, has_value, ranged, from, to, shown, false, show, pick, docked_marks)
        if month_error != ok { ret (zero, month_error) }
        let (inside, inside_error) = mem.alloc[widget.Node](a, 4usize)
        if inside_error != ok { ret (zero, TooLarge) }
        inside[0usize] = month
        if mem.address_of(footer.clear) != 0usize {
            let (todays, todays_error) = mem.alloc[DayPick](a, 1usize)
            if todays_error != ok { ret (zero, TooLarge) }
            let (today_press, today_press_error) = mem.alloc[widget.Submit](a, 1usize)
            if today_press_error != ok { ret (zero, TooLarge) }
            todays[0usize] = DayPick { day: footer.today, pick: pick, runtime: t.runtime, focus: 0u64 }
            today_press[0usize] = widget.Submit { ctx: mem.cast[*void](&todays[0usize]), invoke: day_fire }
            var plain = control.button_options()
            plain.variant = .Plain
            // v3's date buttons are real buttons.
            if t.tokens.profile == .Windows { plain.variant = .Filled }
            let (today_button, today_error) = control.button(a, base + 64u64, t, "Today", &today_press[0usize], plain)
            if today_error != ok { ret (zero, today_error) }
            let (clear_button, clear_error) = control.button(a, base + 65u64, t, "Clear", footer.clear, plain)
            if clear_error != ok { ret (zero, clear_error) }
            inside[2usize] = today_button
            inside[3usize] = clear_button
            var foot = style.defaults()
            foot.width = style.Length { Px: 7.0 * cell }
            foot.min_height = style.Length { Px: 32.0 }
            let (footed, footed_error) = mem.alloc[widget.Node](a, 2usize)
            if footed_error != ok { ret (zero, TooLarge) }
            footed[0usize] = month
            footed[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .SpaceBetween, cross: .Center, gap: 0.0 }, foot, inside[2usize..4usize])
            inside[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 8.0 }, style.defaults(), footed[0usize..2usize])
        }
        var raised = control.surface_options(t)
        raised.background = .SurfaceContainerHigh
        raised.radius = t.tokens.radii.md
        raised.elevation = 2u8
        raised.padding = 12.0
        var raised_style = control.surface_style(t, raised)
        raised_style.padding.top = style.Length { Px: 8.0 }
        raised_style.width = style.Length { Px: 7.0 * cell + 32.0 }
        if t.tokens.profile == .MaterialLike { raised_style.width = style.Length { Px: 360.0 } }
        var gap_below: f32 = 4.0
        if t.tokens.profile == .CupertinoLike {
            // The iOS graphical picker's popover: the cell colour, 14 round, a hairline and a soft shadow.
            raised_style.background = paint.Brush { Solid: style.color(t.tokens, .Surface) }
            raised_style.radius = 14.0
            raised_style.border = style.Border { width: 0.5, color: style.cupertino_separator(t.tokens) }
            raised_style.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 2.0 }, color: paint.rgba(0.0, 0.0, 0.0, 0.12) }
            gap_below = 6.0
        }
        if t.tokens.profile == .Windows {
            // The drop-down sits against the edit: white, a grey edge, square, a hard shadow.
            raised_style.background = paint.Brush { Solid: style.color(t.tokens, .Surface) }
            raised_style.border = style.Border { width: 1.0, color: style.hex(12369084u32) }
            raised_style.shadow = style.Shadow { offset: geometry.Point { x: 1.0, y: 2.0 }, color: paint.rgba(0.0, 0.0, 0.0, 0.35) }
            raised_style.radius = 0.0
            raised_style.padding = style.EdgeLengths { left: style.Length { Px: 6.0 }, top: style.Length { Px: 6.0 }, right: style.Length { Px: 6.0 }, bottom: style.Length { Px: 6.0 } }
            gap_below = 0.0
        }
        var body_node = widget.box(0u64, raised_style, inside[0usize..1usize])
        if t.tokens.profile == .Linux {
            // A GNOME popover: the popover colour, 12 px corners, 6 px of padding, its soft shadow painted under it.
            raised_style = control.linux_popover_style(t, 0.0, 0usize)
            raised_style.width = style.Length { Px: 281.0 }
            raised_style.height = style.Length { Px: 248.0 }
            raised_style.padding = style.EdgeLengths { left: style.Length { Px: 6.0 }, top: style.Length { Px: 6.0 }, right: style.Length { Px: 6.0 }, bottom: style.Length { Px: 6.0 } }
            let (shade, shade_error) = linuxshadow.node(a, 281.0, 248.0, 6.0, 6.0, style.color(t.tokens, .SurfaceBright))
            if shade_error != ok { ret (zero, shade_error) }
            let (stacked, stacked_error) = mem.alloc[widget.Node](a, 2usize)
            if stacked_error != ok { ret (zero, TooLarge) }
            stacked[0usize] = shade
            stacked[1usize] = inside[0usize]
            body_node = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, raised_style, stacked[0usize..2usize])
            gap_below = 7.074
        }
        let (lifted, lifted_error) = dismissable(a, base + 1u64, anchor, .Below, label, body_node, toggle, gap_below)
        if lifted_error != ok { ret (zero, lifted_error) }
        popup_node = lifted
    }
    parts[1usize] = popup_node
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    if open { sem.states = accessibility.STATE_EXPANDED }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..2usize])
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    var shortcuts: []const widget.Shortcut = zero
    if !open {
        let (keys, keys_error) = mem.alloc[widget.Shortcut](a, 1usize)
        if keys_error != ok { ret (zero, TooLarge) }
        var alt: input.Modifiers = zero
        alt.alt = true
        keys[0usize] = widget.Shortcut { key: 40u32, modifiers: alt, action: *trigger }
        shortcuts = keys[0usize..1usize]
    }
    // (D1370) Typed, Enter commits the text.
    var committing: widget.Submit = zero
    if footer.typing {
        let (commits, commits_error) = mem.alloc[DateCommit](a, 1usize)
        if commits_error != ok { ret (zero, TooLarge) }
        commits[0usize] = DateCommit { text: footer.buffer[0usize..footer.len], language: t.language, today: footer.today, earliest: zero, latest: zero, picked: pick }
        committing = widget.Submit { ctx: mem.cast[*void](&commits[0usize]), invoke: date_commit_fire }
    }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts, default_action: committing, cancel_action: zero, keys: zero }, style.defaults(), column[0usize..1usize])
    ret (widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

// A part of a time of day stepped: which part, the whole value, whom to tell.
type TimePart = struct { part: u8, value: time.Time, change: widget.Change[time.Time] }

fn time_part_fire(ctx: *void, moved: i64) -> err {
    let p = mem.cast[*TimePart](ctx)
    var next = p.value
    if p.part == 0u8 { next.hour = u8(moved) }
    if p.part == 1u8 { next.minute = u8(moved) }
    if p.part == 2u8 { next.second = u8(moved) }
    ret widget.fire_change[time.Time](p.change, next)
}

// A time picker: D830's steppers for the hour (keyed `key + 1`), the minute
// (`key + 4`) and, when `seconds`, the second (`key + 7`), colons between; each
// step reaches `change` with the whole time. A group in the tree named `label`.
fn time_picker(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, value: time.Time, seconds: bool, change: widget.Change[time.Time]) -> (widget.Node, err) {
    var count = 3usize
    if seconds { count = 5usize }
    let (parts, parts_error) = mem.alloc[widget.Node](a, count)
    if parts_error != ok { ret (zero, TooLarge) }
    let (ticks, ticks_error) = mem.alloc[TimePart](a, 3usize)
    if ticks_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < 3usize {
        ticks[i] = TimePart { part: u8(i), value: value, change: change }
        i += 1usize
    }
    let (hours, hours_error) = control.stepper(a, key + 1u64, t, "Hour", i64(value.hour), 0i64, 23i64, 1i64, widget.Change[i64] { ctx: mem.cast[*void](&ticks[0usize]), invoke: time_part_fire })
    if hours_error != ok { ret (zero, hours_error) }
    parts[0usize] = hours
    let (colon, colon_error) = control.text(a, 0u64, ":", t, control.text_options())
    if colon_error != ok { ret (zero, colon_error) }
    parts[1usize] = colon
    let (minutes, minutes_error) = control.stepper(a, key + 4u64, t, "Minute", i64(value.minute), 0i64, 59i64, 1i64, widget.Change[i64] { ctx: mem.cast[*void](&ticks[1usize]), invoke: time_part_fire })
    if minutes_error != ok { ret (zero, minutes_error) }
    parts[2usize] = minutes
    if seconds {
        parts[3usize] = colon
        let (secs, secs_error) = control.stepper(a, key + 7u64, t, "Second", i64(value.second), 0i64, 59i64, 1i64, widget.Change[i64] { ctx: mem.cast[*void](&ticks[2usize]), invoke: time_part_fire })
        if secs_error != ok { ret (zero, secs_error) }
        parts[4usize] = secs
    }
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: t.tokens.spacing.xs }, style.defaults(), parts[0usize..count])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    ret (widget.semantics(key, sem, style.defaults(), row[0usize..1usize]), ok)
}

// A part of a duration stepped: hours, minutes or seconds of the whole.
type DurationPart = struct { part: u8, value: time.Duration, change: widget.Change[time.Duration] }

fn duration_part_fire(ctx: *void, moved: i64) -> err {
    let p = mem.cast[*DurationPart](ctx)
    let second = 1000000000i64
    let total = p.value.nanos / second
    var hours = total / 3600i64
    var minutes = total / 60i64 % 60i64
    var secs = total % 60i64
    if p.part == 0u8 { hours = moved }
    if p.part == 1u8 { minutes = moved }
    if p.part == 2u8 { secs = moved }
    ret widget.fire_change[time.Duration](p.change, time.Duration { nanos: (hours * 3600i64 + minutes * 60i64 + secs) * second })
}

// A duration picker: steppers for the hours (keyed `key + 1`, up to 999), the
// minutes (`key + 4`) and the seconds (`key + 7`) of `value`, each step reaching
// `change` with the whole duration; a group in the tree named `label`.
fn duration_picker(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, value: time.Duration, change: widget.Change[time.Duration]) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (ticks, ticks_error) = mem.alloc[DurationPart](a, 3usize)
    if ticks_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < 3usize {
        ticks[i] = DurationPart { part: u8(i), value: value, change: change }
        i += 1usize
    }
    let total = value.nanos / 1000000000i64
    let (hours, hours_error) = control.stepper(a, key + 1u64, t, "Hours", total / 3600i64, 0i64, 999i64, 1i64, widget.Change[i64] { ctx: mem.cast[*void](&ticks[0usize]), invoke: duration_part_fire })
    if hours_error != ok { ret (zero, hours_error) }
    parts[0usize] = hours
    let (colon, colon_error) = control.text(a, 0u64, ":", t, control.text_options())
    if colon_error != ok { ret (zero, colon_error) }
    parts[1usize] = colon
    let (minutes, minutes_error) = control.stepper(a, key + 4u64, t, "Minutes", total / 60i64 % 60i64, 0i64, 59i64, 1i64, widget.Change[i64] { ctx: mem.cast[*void](&ticks[1usize]), invoke: duration_part_fire })
    if minutes_error != ok { ret (zero, minutes_error) }
    parts[2usize] = minutes
    parts[3usize] = colon
    let (secs, secs_error) = control.stepper(a, key + 7u64, t, "Seconds", total % 60i64, 0i64, 59i64, 1i64, widget.Change[i64] { ctx: mem.cast[*void](&ticks[2usize]), invoke: duration_part_fire })
    if secs_error != ok { ret (zero, secs_error) }
    parts[4usize] = secs
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: t.tokens.spacing.xs }, style.defaults(), parts[0usize..5usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    ret (widget.semantics(key, sem, style.defaults(), row[0usize..1usize]), ok)
}

// v2 (D960, docs/ux/components/TimePicker, DurationPicker): the field both are on
// pointer hosts -- the outlined text field over the caller's buffer, 40 tall with
// a pointer and 56 on touch (`body-medium` at 40), a trailing `clock` 18 (24 on
// touch) in `on-surface-variant` (`primary` while open) centred in a 32 circle (40
// on touch) 4 in from the end -- over its supporting text `note` in `body-small`,
// 4 below and 16 in, `on-surface-variant` or `error` while invalid. The frame is
// keyed `key + 2`; the clock `key + 1` fires `toggle` when `opener`, and is a
// plain mark otherwise.
fn clocked_field(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], note: str, opener: bool, open: bool, toggle: *const widget.Submit, options: control.FieldOptions) -> (widget.Node, err) {
    let (made, made_error) = clocked_field_glyph(a, key, t, label, buffer, len, typed, note, opener, open, toggle, options, .Clock)
    ret (made, made_error)
}

// (D1370) The key a docked date picker's calendar parts count from.
fn base_of(key: widget.Key, typing: bool) -> widget.Key {
    if typing { ret key + 1048576u64 }
    ret key
}

// (D1370) `clocked_field` with another mark than the clock.
fn clocked_field_glyph(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], note: str, opener: bool, open: bool, toggle: *const widget.Submit, options: control.FieldOptions, glyph: control.GlyphKind) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var h = t.tokens.sizes.control_md
    var side = t.tokens.sizes.control_sm
    var size = t.tokens.sizes.icon_sm
    if touch {
        h = t.tokens.sizes.control_xl
        side = t.tokens.sizes.control_md
        size = t.tokens.sizes.icon_md
    }
    let cupertino = t.tokens.profile == .CupertinoLike
    if cupertino {
        h = 34.0
        side = 28.0
        size = 18.0
    }
    // A clocked field keeps the medium control height on a Neper pointer host: ui_pickers2_v2 pins
    // the time field's frame at 200 by 40, which is `control_md`, where this used to take
    // `text_edit`'s 48 (`control_lg`) instead.
    var kept = options
    kept.height = h
    kept.end_space = control.max_zero(side + 4.0 - 16.0)
    if cupertino { kept.end_space = 24.0 }
    let (edit_node, edit_error) = control.text_field(a, key, t, label, buffer, len, typed, zero, kept)
    if edit_error != ok { ret (zero, edit_error) }
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    var face_color = muted
    if open || cupertino { face_color = style.color(t.tokens, .Primary) }
    let (face, face_error) = control.mark_glyph(a, face_color, glyph, size)
    if face_error != ok { ret (zero, face_error) }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 4usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[3usize] = face
    var end_mark = widget.aligned(key + 1u64, .Center, .Center, control.sized_style(side, side), layers[3usize..4usize])
    if opener {
        let state = control.control_state(t, key + 1u64, true, false)
        var look = style.resolve(t.tokens, .Plain, state)
        look.background = control.with_alpha(muted, control.state_opacity(t, state))
        look.foreground = muted
        look.radius = side * 0.5
        if cupertino {
            look.background = control.cup_clear()
            if state.pressed { look.background = style.cup_fill(t.tokens, 1.6) }
            if state.hovered && !state.pressed { look.background = style.cup_fill(t.tokens, 0.9) }
            look.radius = 6.0
            look.border_width = 0.0
            look.elevation = 0u8
        }
        look.custom_padding = true
        look.padding = (side - size) * 0.5
        look.padding_start = look.padding
        look.padding_y = look.padding
        look.min_width = side
        look.min_height = side
        var states = 0u32
        if open { states = accessibility.STATE_EXPANDED }
        let (pressed, pressed_error) = control.pressable_states(a, key + 1u64, t, 3u8, "Times", look, true, false, states, accessibility.ACTION_SHOW_MENU, key + 3u64, toggle, face)
        if pressed_error != ok { ret (zero, pressed_error) }
        end_mark = pressed
    }
    layers[2usize] = end_mark
    layers[0usize] = edit_node
    layers[1usize] = widget.positioned(0u64, options.width - 4.0 - side, control.max_zero((h - side) * 0.5), style.defaults(), layers[2usize..3usize])
    let framed = widget.stack(key + 2u64, style.defaults(), layers[0usize..2usize])
    if note.len == 0usize { ret (framed, ok) }
    var small = control.text_options()
    small.role = .BodySmall
    small.wrap = .None
    var note_color = muted
    if options.invalid { note_color = style.color(t.tokens, .Error) }
    let (note_node, note_error) = control.colored_text(a, 0u64, note, t, small, note_color)
    if note_error != ok { ret (zero, note_error) }
    let (lines, lines_error) = mem.alloc[widget.Node](a, 5usize)
    if lines_error != ok { ret (zero, TooLarge) }
    lines[2usize] = note_node
    // (D1387) Invalid, the note is led by the 16 `error` icon, 4 before it.
    if options.invalid {
        let (alert, alert_error) = control.icon_square(a, style.color(t.tokens, .Error), .Alert, 16.0)
        if alert_error != ok { ret (zero, alert_error) }
        lines[3usize] = alert
        lines[4usize] = note_node
        lines[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), lines[3usize..5usize])
    }
    var note_style = style.defaults()
    note_style.padding.left = style.Length { Px: 16.0 }
    note_style.padding.top = style.Length { Px: 4.0 }
    note_style.min_height = style.Length { Px: 4.0 + style.text_style(t.tokens, .BodySmall).line_height }
    lines[0usize] = framed
    lines[1usize] = widget.box(0u64, note_style, lines[2usize..3usize])
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), lines[0usize..2usize]), ok)
}

// A time list's row (D960): 32 tall, 12 each side, the time in `body-medium`
// `on-surface` and its offset at the end in `on-surface-variant` under the state
// layer; the selected row `secondary-container`, its time `on-secondary-container`.
fn time_row(a: *mem.Arena, key: widget.Key, t: *const control.Theme, clock_text: str, offset: str, chosen: bool, action: *const widget.Submit, width: f32) -> (widget.Node, err) {
    let state = control.control_state(t, key, true, chosen)
    var fill = paint.rgba(0.0, 0.0, 0.0, 0.0)
    var words = style.color(t.tokens, .OnSurface)
    if chosen {
        fill = style.color(t.tokens, .SecondaryContainer)
        words = style.color(t.tokens, .OnSecondaryContainer)
    }
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = style.layer(fill, words, control.state_opacity(t, state))
    look.foreground = words
    look.border_width = 0.0
    look.radius = 0.0
    look.custom_padding = true
    look.padding = 12.0
    look.padding_start = 12.0
    look.padding_y = control.max_zero((t.tokens.sizes.control_sm - style.text_style(t.tokens, .BodyMedium).line_height) * 0.5)
    look.min_height = t.tokens.sizes.control_sm
    look.min_width = width
    var caption = control.text_options()
    caption.role = .BodyMedium
    caption.wrap = .None
    let (bits, bits_error) = mem.alloc[widget.Node](a, 2usize)
    if bits_error != ok { ret (zero, TooLarge) }
    let (time_node, time_error) = control.colored_text(a, 0u64, clock_text, t, caption, words)
    if time_error != ok { ret (zero, time_error) }
    let (offset_node, offset_error) = control.colored_text(a, 0u64, offset, t, caption, style.color(t.tokens, .OnSurfaceVariant))
    if offset_error != ok { ret (zero, offset_error) }
    bits[0usize] = time_node
    bits[1usize] = offset_node
    var spread = style.defaults()
    spread.min_width = style.Length { Px: control.max_zero(width - 24.0) }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .SpaceBetween, cross: .Center, gap: 12.0 }, spread, bits[0usize..2usize])
    let (made, made_error) = control.pressable(a, key, t, 3u8, clock_text, look, true, chosen, action, content)
    ret (made, made_error)
}

// (D1275) Whether `text` equals `word`, or starts it, ignoring ASCII case.
fn same_text_folded(word: str, text: str) -> bool {
    ret word.len == text.len && starts_folded(word, text)
}

fn starts_folded(word: str, text: str) -> bool {
    if text.len > word.len { ret false }
    var i = 0usize
    while i < text.len {
        var x = word[i]
        var y = text[i]
        if x >= 65u8 && x <= 90u8 { x += 32u8 }
        if y >= 65u8 && y <= 90u8 { y += 32u8 }
        if x != y { ret false }
        i += 1usize
    }
    ret true
}

// (D1294) What a modal time picker's parts ask: set the hour or minute to
// `value`, choose AM (0) or PM (1), or make the hour or minute box the active one.
type TimeChoiceKind = enum u8 { Hour, Minute, Period, EditHour, EditMinute }
type TimeChoice = struct { kind: TimeChoiceKind, value: u8 }
type TimeChoosing = struct { choice: TimeChoice, change: widget.Change[TimeChoice] }

fn time_choice_fire(ctx: *void) -> err {
    let c = mem.cast[*TimeChoosing](ctx)
    ret widget.fire_change[TimeChoice](c.change, c.choice)
}

// (D1294) A time picker's box: 80 by 64, `radius-sm`, its two digits in
// `display-small`, `primary-container` when active and else
// `surface-container-highest`; a button named `name` that makes it active.
fn time_box(a: *mem.Arena, key: widget.Key, t: *const control.Theme, digits: str, name: str, active: bool, action: *const widget.Submit) -> (widget.Node, err) {
    let state = control.control_state(t, key, true, active)
    var fill = style.color(t.tokens, .SurfaceContainerHighest)
    var ink = style.color(t.tokens, .OnSurface)
    if active {
        fill = style.color(t.tokens, .PrimaryContainer)
        ink = style.color(t.tokens, .OnPrimaryContainer)
    }
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = style.layer(fill, ink, control.state_opacity(t, state))
    look.foreground = ink
    look.border_width = 0.0
    look.radius = t.tokens.radii.sm
    look.custom_padding = true
    look.padding = 0.0
    look.padding_start = 0.0
    look.padding_y = 0.0
    // The Android look: the M3 selector is 96 by 80 (the other looks 80 by 64).
    var box_w: f32 = 80.0
    var box_h: f32 = 64.0
    if t.tokens.profile == .MaterialLike {
        box_w = 96.0
        box_h = 80.0
    }
    look.min_width = box_w
    look.min_height = box_h
    var big = control.text_options()
    big.role = looks_n78.time_digit_role(t)
    big.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, digits, t, big, ink)
    if said_error != ok { ret (zero, said_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = said
    let centred = widget.aligned(0u64, .Center, .Center, control.sized_style(box_w, box_h), held[0usize..1usize])
    let (made, made_error) = control.pressable_states(a, key, t, 3u8, name, look, true, active, 0u32, 0u32, 0u64, action, centred)
    ret (made, made_error)
}

fn two_digits(a: *mem.Arena, value: u8) -> str {
    let (out, out_error) = mem.alloc[u8](a, 2usize)
    if out_error != ok { ret "" }
    out[0usize] = 48u8 + value / 10u8
    out[1usize] = 48u8 + value % 10u8
    ret out[0usize..2usize]
}

// (D1294, docs/ux/components/TimePicker, modal dial) The touch time picker, a
// modal dialog (keyed `key`) titled "Select time" (D1369: a `label-medium`
// label in `on-surface-variant`): the hour box (`key + 1`, its
// hour in the clock `twelve` asks for) and the minute box (`key + 2`) with a
// `display-small` ":" between; with `twelve`, the AM/PM selector -- two stacked
// 48 by 64 segments (`key + 3`, `key + 4`), the chosen one
// `tertiary-container`; then the 224 dial on `surface-container-highest` with
// twelve 48 numbers round it (`key + 10 + i`) -- the hours 12, 1..11 (0..11 on
// a 24-hour clock), or the minutes in fives while the minute box is active --
// the chosen one on a 44 `primary` knob in `on-primary`, a 2 wide `primary`
// hand from an 8 centre dot to it. Presses report `TimeChoice`s through
// `change`; Cancel fires `cancel`, OK `confirm`. (D1306) The dial takes the
// focus (`key + 7`): Up and Right move the knob on an hour or a minute, Down and
// Left back, and Page Up and Page Down five minutes on the minute dial.
// (D1362) A press or drag on the dial turns it: the hour at the nearest of the
// twelve places, or the whole minute at the nearest of sixty; releasing the
// hour dial asks for the minutes (`EditMinute`).
// (D1403) A fast drag snaps minutes to the fives.
// (D1419) A minute off the fives turns the hand to that minute and ends it on a
// small 16 `primary` knob. (D1420) The hand sweeps; (D1421) a switch of dial
// fades the numbers in; (D1471) the old dial's numbers fade out under them
// (`key + 48 + index`).
// (D1349) A wheel's drag, kept on the wheel: the value it started from.
// (D1389) `at` is the value the drag last asked for, `last_y` and `step` the
// last move's place and travel (a fling's speed). (D1418) `coasting` from
// `coast_from` since `coast_since` (0: not yet stamped).
type WheelCell = struct { base: usize, held: bool, at: i64, last_y: f32, step: f32, coasting: bool, coast_from: i64, coast_since: i64 }
type WheelPick = struct { index: usize, pick: widget.Change[usize] }
type WheelDrag = struct { cell: *WheelCell, has_cell: bool, selected: usize, count: usize, pick: widget.Change[usize], runtime: *widget.Runtime, key: widget.Key }

fn wheel_pick_fire(ctx: *void) -> err {
    let p = mem.cast[*WheelPick](ctx)
    ret widget.fire_change[usize](p.pick, p.index)
}

fn wheel_drag_gesture(ctx: *void, g: widget.Gesture) -> err {
    let d = mem.cast[*WheelDrag](ctx)
    switch g {
    case .Tap as at:
        // A press picks the row it lands on.
        let (s, state_error) = widget.state_of(d.runtime)
        if state_error != ok { ret ok }
        let (id, found) = widget.find_by_key(s, d.key)
        if found != 1usize { ret ok }
        let (area, has_area) = widget.bounds_of(d.runtime, id)
        if !has_area || at.y < area.y { ret ok }
        let row = i64((at.y - area.y) / 36.0)
        let wanted = i64(d.selected) + row - 2i64
        if row > 4i64 || wanted < 0i64 || wanted >= i64(d.count) { ret ok }
        ret widget.fire_change[usize](d.pick, usize(wanted))
    case .DragStart as at:
        if !d.has_cell { ret ok }
        d.cell.base = d.selected
        d.cell.held = true
        d.cell.at = i64(d.selected)
        d.cell.last_y = at.y
        d.cell.step = 0.0
        ret ok
    case .DragMove as moved:
        if !d.has_cell { ret ok }
        d.cell.step = moved.position.y - d.cell.last_y
        d.cell.last_y = moved.position.y
        // A detent every 36 up or down from where the drag began.
        let rows = (moved.position.y - moved.start.y) / 36.0
        var steps = i64(rows)
        if rows < 0.0 { steps = i64(rows - 0.5) } else { steps = i64(rows + 0.5) }
        var wanted = i64(d.cell.base) - steps
        if wanted < 0i64 { wanted = 0i64 }
        if wanted >= i64(d.count) { wanted = i64(d.count) - 1i64 }
        d.cell.at = wanted
        if usize(wanted) == d.selected { ret ok }
        ret widget.fire_change[usize](d.pick, usize(wanted))
    case .DragEnd as at:
        if !d.has_cell { ret ok }
        d.cell.held = false
        // (D1389, docs/ux/components/TimePicker, wheels) A fling -- a last move
        // over 16 (1000 px/s at 60 Hz) -- coasts on: four more of that move's
        // rows, held to the ends.
        let step = d.cell.step
        d.cell.step = 0.0
        if step > -16.0 && step < 16.0 { ret ok }
        var coasted = d.cell.at - i64(step * 4.0 / 36.0)
        if coasted < 0i64 { coasted = 0i64 }
        if coasted >= i64(d.count) { coasted = i64(d.count) - 1i64 }
        if coasted == d.cell.at { ret ok }
        d.cell.coasting = true
        d.cell.coast_from = d.cell.at
        d.cell.coast_since = 0i64
        ret widget.fire_change[usize](d.pick, usize(coasted))
    default:
        ret ok
    }
}

// (D1349, docs/ux/components/TimePicker, wheels) A wheel: 5 rows 36 tall (180),
// `width` wide, over a `surface-container-highest` `radius-sm` band across the
// middle row. The chosen value stands in the band in `title-large` `on-surface`,
// its neighbours `body-large` `on-surface-variant`, the outer rows `body-small` at
// 60%; beyond the ends the rows are blank. A press on a row picks it, a drag
// turns the wheel a detent every 36, and Up and Down step it. A spin button
// named `label` with the value as its value, keyed `key` (its rows `key + 1 +
// offset`, 0..4).
// (D1389) A fling coasts on a few rows.
// (D1418) The coast decelerates through the rows between: the value is set at
// once, and the rows drawn run to it over `duration-medium-4`.
fn wheel(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, values: []const str, selected: usize, pick: widget.Change[usize], width: f32) -> (widget.Node, err) {
    if values.len == 0usize || selected >= values.len { ret (zero, TooLarge) }
    var no_cell: *WheelCell = zero
    var cell = no_cell
    var has_cell = false
    if mem.address_of(t.runtime) != 0usize {
        let (s, state_error) = widget.state_of(t.runtime)
        if state_error == ok {
            let (id, found) = widget.find_by_key(s, key)
            if found == 1usize {
                var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
                var fresh: WheelCell = zero
                let (kept, _, kept_error) = widget.state[WheelCell](&build, key + 1048576u64, fresh)
                if kept_error == ok {
                    cell = kept
                    has_cell = true
                }
            }
        }
    }
    // (D1418, docs/ux/components/TimePicker, wheels: momentum) The rows drawn
    // run from where the fling left the wheel to `selected` on a decelerating
    // (ease-out cubic) curve.
    var drawn_at = selected
    if has_cell && cell.coasting {
        let now = widget.frame_time(t.runtime).nanos
        if cell.coast_since == 0i64 { cell.coast_since = now }
        let span = i64(t.tokens.durations.medium4) * 1000000i64
        var progress: f32 = 1.0
        if span > 0i64 && now >= cell.coast_since { progress = f32(now - cell.coast_since) / f32(span) }
        if t.tokens.motion.reduced || progress >= 1.0 {
            cell.coasting = false
        } else {
            let left = 1.0 - progress
            let eased = 1.0 - left * left * left
            let travel = f32(i64(selected) - cell.coast_from) * eased
            var passed = i64(travel + 0.5)
            if travel < 0.0 { passed = i64(travel - 0.5) }
            let drawn = cell.coast_from + passed
            if drawn >= 0i64 && drawn < i64(values.len) { drawn_at = usize(drawn) }
            widget.request_animation_frame(t.runtime)
        }
    }
    let (rows, rows_error) = mem.alloc[widget.Node](a, 5usize)
    let (picks, picks_error) = mem.alloc[WheelPick](a, 7usize)
    let (presses, presses_error) = mem.alloc[widget.Submit](a, 7usize)
    let (held, held_error) = mem.alloc[widget.Node](a, 12usize)
    if rows_error != ok || picks_error != ok || presses_error != ok || held_error != ok { ret (zero, TooLarge) }
    var r = 0usize
    while r < 5usize {
        let offset = i64(r) - 2i64
        let at = i64(drawn_at) + offset
        var row_style = control.sized_style(width, 36.0)
        if at < 0i64 || at >= i64(values.len) {
            rows[r] = widget.box(0u64, row_style, zero)
            r += 1usize
            continue
        }
        var words = control.text_options()
        words.wrap = .None
        var ink = style.color(t.tokens, .OnSurfaceVariant)
        words.role = .BodyLarge
        if offset == 0i64 {
            words.role = .TitleLarge
            ink = style.color(t.tokens, .OnSurface)
        }
        if offset == -2i64 || offset == 2i64 {
            words.role = .BodySmall
            ink = control.with_alpha(ink, 0.6)
        }
        let (said, said_error) = control.colored_text(a, 0u64, values[usize(at)], t, words, ink)
        if said_error != ok { ret (zero, said_error) }
        held[2usize * r] = said
        held[2usize * r + 1usize] = widget.aligned(0u64, .Center, .Center, row_style, held[2usize * r..2usize * r + 1usize])
        rows[r] = widget.box(key + 1u64 + u64(r), row_style, held[2usize * r + 1usize..2usize * r + 2usize])
        r += 1usize
    }
    // The band behind the middle row, the rows over it.
    var band = control.sized_style(width, 36.0)
    band.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHighest) }
    band.radius = t.tokens.radii.sm
    // Round 70 b: the Cupertino picker has one selection band across every wheel (wheel_row draws it), not one pill each.
    if t.tokens.profile == .CupertinoLike { band.background = paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 0.0) } }
    held[10usize] = widget.positioned(0u64, 0.0, 72.0, band, zero)
    held[11usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, control.sized_style(width, 180.0), rows[0usize..5usize])
    let (layers, layers_error) = mem.alloc[widget.Node](a, 4usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = held[10usize]
    layers[1usize] = held[11usize]
    layers[2usize] = widget.stack(0u64, control.sized_style(width, 180.0), layers[0usize..2usize])
    // The drag, kept on the wheel.
    let (drags, drags_error) = mem.alloc[WheelDrag](a, 1usize)
    if drags_error != ok { ret (zero, TooLarge) }
    drags[0usize] = WheelDrag { cell: cell, has_cell: has_cell, selected: selected, count: values.len, pick: pick, runtime: t.runtime, key: key }
    var up = selected
    if up > 0usize { up -= 1usize }
    var down = selected
    if down + 1usize < values.len { down += 1usize }
    picks[5usize] = WheelPick { index: up, pick: pick }
    picks[6usize] = WheelPick { index: down, pick: pick }
    presses[5usize] = widget.Submit { ctx: mem.cast[*void](&picks[5usize]), invoke: wheel_pick_fire }
    presses[6usize] = widget.Submit { ctx: mem.cast[*void](&picks[6usize]), invoke: wheel_pick_fire }
    let (keys, keys_error) = mem.alloc[widget.Shortcut](a, 2usize)
    if keys_error != ok { ret (zero, TooLarge) }
    keys[0usize] = widget.Shortcut { key: 38u32, modifiers: zero, action: presses[5usize] }
    keys[1usize] = widget.Shortcut { key: 40u32, modifiers: zero, action: presses[6usize] }
    control.focus_look(t)
    layers[3usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&drags[0usize]), invoke: wheel_drag_gesture }, gestures: 1u8 | widget.GESTURE_DRAG, enabled: true, focusable: true }, control.sized_style(width, 180.0), layers[2usize..3usize])
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: keys[0usize..2usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), layers[3usize..4usize])
    var sem: widget.Semantics = zero
    sem.role = 15u8
    sem.label = label
    sem.value = values[selected]
    sem.actions = accessibility.ACTION_INCREMENT | accessibility.ACTION_DECREMENT
    ret (widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

// Round 70 b: the wheels of a picker side by side. Under Cupertino they touch and share one 36 tall `radius-sm` band across the
// middle row (the Flutter and UIKit picker), else they stand 8 apart each in its own band.
fn wheel_row(a: *mem.Arena, t: *const control.Theme, parts: []const widget.Node, total: f32) -> (widget.Node, err) {
    if t.tokens.profile != .CupertinoLike {
        ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 8.0 }, style.defaults(), parts), ok)
    }
    var band = control.sized_style(total, 36.0)
    band.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHighest) }
    band.radius = t.tokens.radii.sm
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = widget.positioned(0u64, 0.0, 72.0, band, zero)
    layers[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts)
    ret (widget.stack(0u64, control.sized_style(total, 180.0), layers[0usize..2usize]), ok)
}

// (D1349) The two-digit strings 00..count-1, for a wheel of hours or minutes.
fn wheel_numbers(a: *mem.Arena, count: usize, from: usize) -> ([]str, err) {
    var none: []str = zero
    let (values, values_error) = mem.alloc[str](a, count)
    if values_error != ok { ret (none, TooLarge) }
    var i = 0usize
    while i < count {
        values[i] = two_digits(a, u8(from + i))
        i += 1usize
    }
    ret (values, ok)
}

// (D1349, docs/ux/components/TimePicker, wheels) The iOS time picker: an hour
// wheel (1-12 or 00-23), a minute wheel (00-59) and, on a 12-hour clock, an
// AM/PM wheel, 8 apart, each 72 wide (keyed `key`, `key + 16`, `key + 32`); a
// turn reports the `TimeChoice` its wheel sets.
fn time_wheels(a: *mem.Arena, key: widget.Key, t: *const control.Theme, hour: u8, minute: u8, twelve: bool, change: widget.Change[TimeChoice]) -> (widget.Node, err) {
    var hour_count = 24usize
    var hour_from = 0usize
    if twelve {
        hour_count = 12usize
        hour_from = 1usize
    }
    let (hour_values, hour_error) = wheel_numbers(a, hour_count, hour_from)
    let (minute_values, minute_error) = wheel_numbers(a, 60usize, 0usize)
    if hour_error != ok || minute_error != ok { ret (zero, TooLarge) }
    let (relays, relays_error) = mem.alloc[TimeWheelRelay](a, 3usize)
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    let (periods, periods_error) = mem.alloc[str](a, 2usize)
    if relays_error != ok || parts_error != ok || periods_error != ok { ret (zero, TooLarge) }
    relays[0usize] = TimeWheelRelay { kind: .Hour, change: change, twelve: twelve, pm: hour >= 12u8 }
    relays[1usize] = TimeWheelRelay { kind: .Minute, change: change, twelve: twelve, pm: hour >= 12u8 }
    relays[2usize] = TimeWheelRelay { kind: .Period, change: change, twelve: twelve, pm: hour >= 12u8 }
    var hour_at = usize(hour % 24u8)
    if twelve {
        hour_at = usize(hour % 12u8)
        if hour_at == 0usize { hour_at = 12usize }
        hour_at -= 1usize
    }
    let (hours_wheel, hours_error) = wheel(a, key, t, "Hour", hour_values, hour_at, widget.Change[usize] { ctx: mem.cast[*void](&relays[0usize]), invoke: time_wheel_fire }, 72.0)
    if hours_error != ok { ret (zero, hours_error) }
    let (minutes_wheel, minutes_error) = wheel(a, key + 16u64, t, "Minute", minute_values, usize(minute % 60u8), widget.Change[usize] { ctx: mem.cast[*void](&relays[1usize]), invoke: time_wheel_fire }, 72.0)
    if minutes_error != ok { ret (zero, minutes_error) }
    parts[0usize] = hours_wheel
    parts[1usize] = minutes_wheel
    var n = 2usize
    if twelve {
        periods[0usize] = "AM"
        periods[1usize] = "PM"
        var period_at = 0usize
        if hour >= 12u8 { period_at = 1usize }
        let (period_wheel, period_error) = wheel(a, key + 32u64, t, "AM or PM", periods[0usize..2usize], period_at, widget.Change[usize] { ctx: mem.cast[*void](&relays[2usize]), invoke: time_wheel_fire }, 72.0)
        if period_error != ok { ret (zero, period_error) }
        parts[2usize] = period_wheel
        n = 3usize
    }
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = "Time"
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    let (wheels_row, wheels_row_error) = wheel_row(a, t, parts[0usize..n], 72.0 * f32(n))
    if wheels_row_error != ok { ret (zero, wheels_row_error) }
    row[0usize] = wheels_row
    ret (widget.semantics(0u64, sem, style.defaults(), row[0usize..1usize]), ok)
}

// (D1350) A duration wheel's turn: which unit (0 hours, 1 minutes, 2 seconds)
// and its new value.
type DurationChoice = struct { unit: u8, value: u32 }
type DurationWheelRelay = struct { unit: u8, change: widget.Change[DurationChoice] }

fn duration_wheel_fire(ctx: *void, index: usize) -> err {
    let r = mem.cast[*DurationWheelRelay](ctx)
    ret widget.fire_change[DurationChoice](r.change, DurationChoice { unit: r.unit, value: u32(index) })
}

// (D1350, docs/ux/components/DurationPicker, wheels) The iOS duration picker: an
// hours wheel (0-23), a minutes and a seconds wheel (0-59), each 64 wide with
// its unit ("hours", "min", "sec") in `body-large` `on-surface` beside the
// band's right end, 8 apart (keyed `key`, `key + 16`, `key + 32`); a turn
// reports the unit and value as a `DurationChoice`.
fn duration_wheels(a: *mem.Arena, key: widget.Key, t: *const control.Theme, hours: u32, minutes: u32, seconds: u32, change: widget.Change[DurationChoice]) -> (widget.Node, err) {
    let (hour_values, hour_error) = wheel_numbers(a, 24usize, 0usize)
    let (minute_values, minute_error) = wheel_numbers(a, 60usize, 0usize)
    if hour_error != ok || minute_error != ok { ret (zero, TooLarge) }
    let (relays, relays_error) = mem.alloc[DurationWheelRelay](a, 3usize)
    let (parts, parts_error) = mem.alloc[widget.Node](a, 9usize)
    if relays_error != ok || parts_error != ok { ret (zero, TooLarge) }
    var units: [3]str = zero
    units[0usize] = "hours"
    units[1usize] = "min"
    units[2usize] = "sec"
    var values: [3]u32 = zero
    values[0usize] = hours % 24u32
    values[1usize] = minutes % 60u32
    values[2usize] = seconds % 60u32
    var u = 0usize
    while u < 3usize {
        relays[u] = DurationWheelRelay { unit: u8(u), change: change }
        var column = minute_values
        if u == 0usize { column = hour_values }
        let (turned, turned_error) = wheel(a, key + 16u64 * u64(u), t, units[u], column, usize(values[u]), widget.Change[usize] { ctx: mem.cast[*void](&relays[u]), invoke: duration_wheel_fire }, 64.0)
        if turned_error != ok { ret (zero, turned_error) }
        var said_look = control.text_options()
        said_look.role = .BodyLarge
        said_look.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, units[u], t, said_look, style.color(t.tokens, .OnSurface))
        if said_error != ok { ret (zero, said_error) }
        parts[3usize * u + 1usize] = turned
        parts[3usize * u + 2usize] = said
        parts[3usize * u] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, control.sized_style(120.0, 180.0), parts[3usize * u + 1usize..3usize * u + 3usize])
        u += 1usize
    }
    let (row, row_error) = mem.alloc[widget.Node](a, 3usize)
    if row_error != ok { ret (zero, TooLarge) }
    row[0usize] = parts[0usize]
    row[1usize] = parts[3usize]
    row[2usize] = parts[6usize]
    let (grouped, grouped_error) = mem.alloc[widget.Node](a, 1usize)
    if grouped_error != ok { ret (zero, TooLarge) }
    grouped[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 8.0 }, style.defaults(), row[0usize..3usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = "Duration"
    ret (widget.semantics(0u64, sem, style.defaults(), grouped[0usize..1usize]), ok)
}

// (D1351) A date wheel's turn: the date with that part changed, the day kept in
// the month it lands in.
type DateWheelRelay = struct { part: u8, date: time.Date, first_year: i32, change: widget.Change[time.Date] }

fn date_wheel_fire(ctx: *void, index: usize) -> err {
    let r = mem.cast[*DateWheelRelay](ctx)
    var moved = r.date
    if r.part == 0u8 { moved.month = u8(index + 1usize) }
    if r.part == 1u8 { moved.day = u8(index + 1usize) }
    if r.part == 2u8 { moved.year = r.first_year + i32(index) }
    let days = time.days_in_month(i64(moved.year), i64(moved.month))
    if i64(moved.day) > days { moved.day = u8(days) }
    ret widget.fire_change[time.Date](r.change, moved)
}

// (D1351, docs/ux/components/DatePicker, wheels) The iOS date wheels: the month by
// name (120 wide), the day (1 to the month's last, 56) and the year (the date's
// year and 50 either side, 80), 8 apart (keyed `key`, `key + 16`, `key + 32`); a
// turn reports the whole date, its day kept in its month.
// (D1388) Its months follow the theme language.
// (D1425) The wheels stand in the theme language's date order (`date_order_of`).
fn date_wheels(a: *mem.Arena, key: widget.Key, t: *const control.Theme, date: time.Date, change: widget.Change[time.Date]) -> (widget.Node, err) {
    if date.month < 1u8 || date.month > 12u8 { ret (zero, TooLarge) }
    let days = usize(time.days_in_month(i64(date.year), i64(date.month)))
    let (months, months_error) = mem.alloc[str](a, 12usize)
    let (day_values, day_error) = wheel_numbers(a, days, 1usize)
    let (years, years_error) = mem.alloc[str](a, 101usize)
    let (relays, relays_error) = mem.alloc[DateWheelRelay](a, 3usize)
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if months_error != ok || day_error != ok || years_error != ok || relays_error != ok || parts_error != ok { ret (zero, TooLarge) }
    var m = 0usize
    while m < 12usize {
        months[m] = month_name_in(i64(m + 1usize), t.language)
        m += 1usize
    }
    let first_year = date.year - 50i32
    var y = 0usize
    while y < 101usize {
        let (digits, digits_error) = mem.alloc[u8](a, 12usize)
        if digits_error != ok { ret (zero, TooLarge) }
        let n = control.write_i64(digits, i64(first_year) + i64(y))
        years[y] = digits[0usize..n]
        y += 1usize
    }
    var part = 0usize
    while part < 3usize {
        relays[part] = DateWheelRelay { part: u8(part), date: date, first_year: first_year, change: change }
        part += 1usize
    }
    var day_at = usize(date.day)
    if day_at < 1usize { day_at = 1usize }
    if day_at > days { day_at = days }
    let (month_wheel, month_error) = wheel(a, key, t, "Month", months[0usize..12usize], usize(date.month) - 1usize, widget.Change[usize] { ctx: mem.cast[*void](&relays[0usize]), invoke: date_wheel_fire }, 120.0)
    if month_error != ok { ret (zero, month_error) }
    let (day_wheel, day_wheel_error) = wheel(a, key + 16u64, t, "Day", day_values, day_at - 1usize, widget.Change[usize] { ctx: mem.cast[*void](&relays[1usize]), invoke: date_wheel_fire }, 56.0)
    if day_wheel_error != ok { ret (zero, day_wheel_error) }
    let (year_wheel, year_error) = wheel(a, key + 32u64, t, "Year", years[0usize..101usize], 50usize, widget.Change[usize] { ctx: mem.cast[*void](&relays[2usize]), invoke: date_wheel_fire }, 80.0)
    if year_error != ok { ret (zero, year_error) }
    parts[0usize] = month_wheel
    parts[1usize] = day_wheel
    parts[2usize] = year_wheel
    let order = date_order_of(t.language)
    if order == 1u8 {
        parts[0usize] = day_wheel
        parts[1usize] = month_wheel
    }
    if order == 2u8 {
        parts[0usize] = year_wheel
        parts[1usize] = month_wheel
        parts[2usize] = day_wheel
    }
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    let (wheels_row, wheels_row_error) = wheel_row(a, t, parts[0usize..3usize], 256.0)
    if wheels_row_error != ok { ret (zero, wheels_row_error) }
    row[0usize] = wheels_row
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = "Date"
    ret (widget.semantics(0u64, sem, style.defaults(), row[0usize..1usize]), ok)
}

// (D1349) A time wheel's turn as the `TimeChoice` it sets: a 12-hour wheel's
// hour kept in the half of the day the period says.
type TimeWheelRelay = struct { kind: TimeChoiceKind, change: widget.Change[TimeChoice], twelve: bool, pm: bool }

fn time_wheel_fire(ctx: *void, index: usize) -> err {
    let r = mem.cast[*TimeWheelRelay](ctx)
    var value = u8(index)
    if r.kind == .Hour && r.twelve {
        value = u8((index + 1usize) % 12usize)
        if r.pm { value += 12u8 }
    }
    ret widget.fire_change[TimeChoice](r.change, TimeChoice { kind: r.kind, value: value })
}

fn time_picker_modal(a: *mem.Arena, key: widget.Key, t: *const control.Theme, hour: u8, minute: u8, editing_minute: bool, twelve: bool, open: bool, change: widget.Change[TimeChoice], cancel: *const widget.Submit, confirm: *const widget.Submit) -> (widget.Node, err) {
    var dial_only: TimeModalOptions = zero
    let (made, made_error) = time_picker_modal_with(a, key, t, hour, minute, editing_minute, twelve, open, change, cancel, confirm, dial_only)
    ret (made, made_error)
}

// (D1295) A modal time picker's input mode: whether it is typing and what
// toggles it, and the hour's and minute's typed text (the caller's buffers and
// lengths, reporting through `typed_hour` and `typed_minute`).
type TimeModalOptions = struct { typing: bool, toggle_mode: *const widget.Submit, hour_text: []u8, hour_len: usize, minute_text: []u8, minute_len: usize, typed_hour: widget.Change[str], typed_minute: widget.Change[str] }

// (D1295, docs/ux/components/TimePicker, input mode) `time_picker_modal` with its
// input mode: typing, the boxes are outlined 80 wide text fields (`key + 1`,
// `key + 2`) over the caller's text with "Hour" and "Minute" in `body-small`
// `on-surface-variant` under them, and the dial gives way; a 40 mode toggle
// (`key + 6`) at the start of the actions says "Switch to text input" with an
// `edit` pencil or "Switch to clock" with a clock.
// ponytail: the typed text is the caller's to read and range-check.
fn time_picker_modal_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, hour: u8, minute: u8, editing_minute: bool, twelve: bool, open: bool, change: widget.Change[TimeChoice], cancel: *const widget.Submit, confirm: *const widget.Submit, options: TimeModalOptions) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (choices, choices_error) = mem.alloc[TimeChoosing](a, 16usize)
    if choices_error != ok { ret (zero, TooLarge) }
    let (presses, presses_error) = mem.alloc[widget.Submit](a, 16usize)
    if presses_error != ok { ret (zero, TooLarge) }
    var c = 0usize
    while c < 16usize {
        presses[c] = widget.Submit { ctx: mem.cast[*void](&choices[c]), invoke: time_choice_fire }
        c += 1usize
    }
    choices[0usize] = TimeChoosing { choice: TimeChoice { kind: .EditHour, value: 0u8 }, change: change }
    choices[1usize] = TimeChoosing { choice: TimeChoice { kind: .EditMinute, value: 0u8 }, change: change }
    choices[2usize] = TimeChoosing { choice: TimeChoice { kind: .Period, value: 0u8 }, change: change }
    choices[3usize] = TimeChoosing { choice: TimeChoice { kind: .Period, value: 1u8 }, change: change }
    var shown_hour = hour % 24u8
    let pm = shown_hour >= 12u8
    if twelve {
        shown_hour = shown_hour % 12u8
        if shown_hour == 0u8 { shown_hour = 12u8 }
    }
    var hour_box: widget.Node = zero
    var minute_box: widget.Node = zero
    if options.typing {
        let (typed_hour_box, typed_hour_error) = typed_time_box(a, key + 1u64, t, "Hour", options.hour_text, options.hour_len, options.typed_hour)
        let (typed_minute_box, typed_minute_error) = typed_time_box(a, key + 2u64, t, "Minute", options.minute_text, options.minute_len, options.typed_minute)
        if typed_hour_error != ok || typed_minute_error != ok { ret (zero, TooLarge) }
        hour_box = typed_hour_box
        minute_box = typed_minute_box
    } else {
        let (hour_node, hour_error) = time_box(a, key + 1u64, t, two_digits(a, shown_hour), "Hour", !editing_minute, &presses[0usize])
        if hour_error != ok { ret (zero, hour_error) }
        let (minute_node, minute_error) = time_box(a, key + 2u64, t, two_digits(a, minute % 60u8), "Minute", editing_minute, &presses[1usize])
        if minute_error != ok { ret (zero, minute_error) }
        hour_box = hour_node
        minute_box = minute_node
    }
    var big = control.text_options()
    big.role = looks_n78.time_digit_role(t)
    big.wrap = .None
    let (colon, colon_error) = control.colored_text(a, 0u64, ":", t, big, style.color(t.tokens, .OnSurface))
    if colon_error != ok { ret (zero, colon_error) }
    let (row_parts, row_parts_error) = mem.alloc[widget.Node](a, 7usize)
    if row_parts_error != ok { ret (zero, TooLarge) }
    row_parts[0usize] = hour_box
    row_parts[4usize] = colon
    // The Android look: the M3 row is 96, a 24 colon, 96, then 12 and the 52 period selector (the others: 16 colon, 12 between).
    var colon_w: f32 = 16.0
    var colon_h: f32 = 64.0
    var row_gap: f32 = 12.0
    var period_pad: f32 = 0.0
    if t.tokens.profile == .MaterialLike {
        colon_w = 24.0
        colon_h = 80.0
        row_gap = 0.0
        period_pad = 12.0
    }
    row_parts[1usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(colon_w, colon_h), row_parts[4usize..5usize])
    row_parts[2usize] = minute_box
    var row_count = 3usize
    if twelve {
        let (am, am_error) = period_segment(a, key + 3u64, t, "AM", !pm, &presses[2usize])
        let (pm_node, pm_error) = period_segment(a, key + 4u64, t, "PM", pm, &presses[3usize])
        if am_error != ok || pm_error != ok { ret (zero, TooLarge) }
        row_parts[5usize] = am
        row_parts[6usize] = pm_node
        var period_style = style.defaults()
        period_style.padding = style.EdgeLengths { left: style.Length { Px: period_pad }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
        row_parts[3usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, period_style, row_parts[5usize..7usize])
        if t.tokens.profile == .MaterialLike {
            // One frame: the PM segment starts on the AM's last row so the two 1 px edges make one divider.
            let (framed, framed_error) = mem.alloc[widget.Node](a, 2usize)
            if framed_error != ok { ret (zero, TooLarge) }
            framed[0usize] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), row_parts[5usize..6usize])
            framed[1usize] = widget.positioned(0u64, 0.0, 39.0, style.defaults(), row_parts[6usize..7usize])
            let (held_period, held_period_error) = mem.alloc[widget.Node](a, 1usize)
            if held_period_error != ok { ret (zero, TooLarge) }
            held_period[0usize] = widget.stack(0u64, control.sized_style(52.0, 80.0), framed[0usize..2usize])
            row_parts[3usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, period_style, held_period[0usize..1usize])
        }
        row_count = 4usize
    }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: row_gap }, style.defaults(), row_parts[0usize..row_count])
    var used = 1usize
    if !options.typing {
        let (dial_node, dial_error) = time_dial(a, key, t, hour, minute, editing_minute, twelve, change, choices[4usize..16usize], presses[4usize..16usize])
        if dial_error != ok { ret (zero, dial_error) }
        parts[used] = dial_node
        used += 1usize
    }
    if mem.address_of(options.toggle_mode) != 0usize {
        var mode_glyph: control.GlyphKind = .Edit
        var mode_name = "Switch to text input"
        if options.typing {
            mode_glyph = .Clock
            mode_name = "Switch to clock"
        }
        let (mode_button, mode_error) = control.glyph_action(a, key + 6u64, t, mode_glyph, mode_name, options.toggle_mode, 40.0, t.tokens.sizes.icon_md, style.color(t.tokens, .OnSurfaceVariant), true, 0u32, 0u32, 0u64)
        if mode_error != ok { ret (zero, mode_error) }
        let (mode_row, mode_row_error) = mem.alloc[widget.Node](a, 1usize)
        if mode_row_error != ok { ret (zero, TooLarge) }
        mode_row[0usize] = mode_button
        parts[used] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, control.sized_style(280.0, 40.0), mode_row[0usize..1usize])
        used += 1usize
    }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Center, gap: 24.0 }, style.defaults(), parts[0usize..used])
    let (buttons, buttons_error) = mem.alloc[DialogButton](a, 2usize)
    if buttons_error != ok { ret (zero, TooLarge) }
    buttons[0usize] = DialogButton { label: "Cancel", action: *cancel, kind: .Cancel }
    buttons[1usize] = DialogButton { label: "OK", action: *confirm, kind: .Default }
    let (made, made_error) = dialog_labelled(a, key, t, "Select time", content, buttons[0usize..2usize], cancel)
    ret (made, made_error)
}

// (D1295) A typed time box: an outlined 80 wide text field over the caller's
// text with its `label` in `body-small` `on-surface-variant` under it.
fn typed_time_box(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str]) -> (widget.Node, err) {
    var boxed = control.field_options()
    boxed.width = 80.0
    boxed.height = 64.0
    let (field_node, field_error) = control.text_field(a, key, t, label, buffer, len, typed, zero, boxed)
    if field_error != ok { ret (zero, field_error) }
    var small = control.text_options()
    small.role = .BodySmall
    small.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, label, t, small, style.color(t.tokens, .OnSurfaceVariant))
    if said_error != ok { ret (zero, said_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = field_node
    parts[1usize] = said
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 4.0 }, style.defaults(), parts[0usize..2usize]), ok)
}

// (D1294) An AM or PM segment: 48 by 64 with a 1px `outline` edge, the chosen
// one `tertiary-container`; a radio named by its word.
fn period_segment(a: *mem.Arena, key: widget.Key, t: *const control.Theme, word: str, chosen: bool, action: *const widget.Submit) -> (widget.Node, err) {
    let state = control.control_state(t, key, true, chosen)
    var fill = paint.rgba(0.0, 0.0, 0.0, 0.0)
    var ink = style.color(t.tokens, .OnSurfaceVariant)
    if chosen {
        fill = style.color(t.tokens, .TertiaryContainer)
        ink = style.color(t.tokens, .OnTertiaryContainer)
    }
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = style.layer(fill, ink, control.state_opacity(t, state))
    look.foreground = ink
    look.border = style.color(t.tokens, .Outline)
    look.border_width = t.tokens.sizes.divider
    look.radius = t.tokens.radii.sm
    // The Android look: AM over PM is one 8 round frame (the AM's top corners, the PM's bottom ones).
    if t.tokens.profile == .MaterialLike {
        var up: f32 = t.tokens.radii.sm
        var down: f32 = 0.0
        if word[0usize] != 65u8 {
            up = 0.0
            down = t.tokens.radii.sm
        }
        look.corners = style.Corners { top_left: up, top_right: up, bottom_right: down, bottom_left: down }
    }
    look.custom_padding = true
    look.padding = 0.0
    look.padding_start = 0.0
    look.padding_y = 0.0
    // The Android look: the M3 period selector is 52 by 80, each segment 40 high (the other looks 48 by 64).
    var seg_w: f32 = 48.0
    var seg_h: f32 = 32.0
    if t.tokens.profile == .MaterialLike {
        seg_w = 52.0
        seg_h = 40.0
    }
    look.min_width = seg_w
    look.min_height = seg_h
    if t.tokens.profile == .MaterialLike && word[0usize] != 65u8 { look.min_height = seg_h + 1.0 }
    var caption = control.text_options()
    caption.role = .LabelLarge
    caption.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, word, t, caption, ink)
    if said_error != ok { ret (zero, said_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = said
    let centred = widget.aligned(0u64, .Center, .Center, control.sized_style(seg_w, look.min_height), held[0usize..1usize])
    var states = 0u32
    if chosen { states = accessibility.STATE_CHECKED }
    let (made, made_error) = control.pressable_states(a, key, t, 5u8, word, look, true, false, states, 0u32, 0u64, action, centred)
    ret (made, made_error)
}

// (D1294) The dial: twelve numbers round a 224 circle, the knob on the chosen.
// (D1362) The dial's drag: where the pointer stands round the centre of the
// dial region (keyed `ring`) picks the hour or minute.
type DialTurn = struct { runtime: *widget.Runtime, ring: widget.Key, hour: u8, editing_minute: bool, change: widget.Change[TimeChoice] }

fn dial_turn_to(d: *DialTurn, at: geometry.Point, fast: bool) -> err {
    let (area, has_area) = widget.bounds_for_key(d.runtime, d.ring)
    if !has_area { ret ok }
    let dx = at.x - (area.x + area.width * 0.5)
    let dy = at.y - (area.y + area.height * 0.5)
    if dx * dx + dy * dy < 16.0 { ret ok }
    // 0 at the top, growing clockwise, in turns.
    var turn = math.atan2[f32](dx, 0.0 - dy) / 6.2831853
    if turn < 0.0 { turn += 1.0 }
    if d.editing_minute {
        var minute = u8(usize(math.round[f32](turn * 60.0)) % 60usize)
        // (D1403, docs/ux/components/TimePicker, dial) A fast drag snaps to the
        // fives; only a slow one (under 4 a move) picks single minutes.
        if fast { minute = u8((usize(math.round[f32](turn * 12.0)) % 12usize) * 5usize) }
        ret widget.fire_change[TimeChoice](d.change, TimeChoice { kind: .Minute, value: minute })
    }
    var value = u8(usize(math.round[f32](turn * 12.0)) % 12usize)
    if d.hour >= 12u8 { value += 12u8 }
    ret widget.fire_change[TimeChoice](d.change, TimeChoice { kind: .Hour, value: value })
}

fn dial_turn_gesture(ctx: *void, g: widget.Gesture) -> err {
    let d = mem.cast[*DialTurn](ctx)
    switch g {
    case .DragStart as began:
        ret dial_turn_to(d, began, false)
    case .DragMove as moved:
        let travel = moved.delta.x * moved.delta.x + moved.delta.y * moved.delta.y
        ret dial_turn_to(d, moved.position, travel > 16.0)
    case .DragEnd as ended:
        if d.editing_minute { ret ok }
        ret widget.fire_change[TimeChoice](d.change, TimeChoice { kind: .EditMinute, value: 0u8 })
    default:
        ret ok
    }
}

// (D1420) The goal a dial's hand last turned to, unwrapped so each turn takes
// the short way round.
type DialSweep = struct { goal: f32, set: bool }

// (D1420, docs/ux/components/TimePicker, motion) The angle a dial's hand and
// knob stand at this frame: they sweep the short way to each new `angle` over
// `duration-medium-2` on `ease-standard` (kept on the ring `face_key`), and follow
// at once while the ring is pressed (a drag) or under reduced motion.
fn dial_swept(t: *const control.Theme, face_key: widget.Key, angle: f32) -> f32 {
    if mem.address_of(t.runtime) == 0usize { ret angle }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret angle }
    let (id, found) = widget.find_by_key(s, face_key)
    if found != 1usize { ret angle }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: DialSweep = zero
    let (sweep, _, sweep_error) = widget.state[DialSweep](&build, face_key + 1048577u64, fresh)
    if sweep_error != ok { ret angle }
    var goal = angle
    if sweep.set {
        while goal - sweep.goal > 3.1415927 { goal -= 6.2831855 }
        while sweep.goal - goal > 3.1415927 { goal += 6.2831855 }
    }
    sweep.goal = goal
    sweep.set = true
    var millis = t.tokens.durations.medium2
    if control.control_state(t, face_key, true, false).pressed { millis = 0u32 }
    ret control.eased_on(t, face_key, face_key + 1048578u64, goal, false, millis)
}

fn time_dial(a: *mem.Arena, key: widget.Key, t: *const control.Theme, hour: u8, minute: u8, editing_minute: bool, twelve: bool, change: widget.Change[TimeChoice], choices: []TimeChoosing, presses: []widget.Submit) -> (widget.Node, err) {
    let (layers, layers_error) = mem.alloc[widget.Node](a, 40usize)
    if layers_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    // The Android look draws the M3 dial: 256 across, numbers on a 100 ring, a 48 handle (the other looks 224, 88 and 44).
    var dial_size: f32 = 224.0
    var spoke: f32 = 88.0
    var handle: f32 = 44.0
    if t.tokens.profile == .MaterialLike {
        dial_size = 256.0
        spoke = 100.0
        handle = 48.0
    }
    let mid = dial_size * 0.5
    var face = control.sized_style(dial_size, dial_size)
    face.radius = mid
    face.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHighest) }
    layers[n] = widget.box(0u64, face, zero)
    n += 1usize
    // Which place the knob stands on: 0 at the top, clockwise.
    var place = usize(hour % 12u8)
    if editing_minute { place = usize(minute % 60u8) / 5usize }
    let on_number = !editing_minute || minute % 5u8 == 0u8
    let primary = style.color(t.tokens, .Primary)
    var angle = f32(place) * 0.5235988
    // (D1419, docs/ux/components/TimePicker, dial) Between the five-minute marks
    // the hand points at the exact minute (6 degrees a minute).
    if !on_number { angle = f32(minute % 60u8) * 0.10471976 }
    angle = dial_swept(t, key + 7u64, angle)
    // (D1421, docs/ux/components/TimePicker, motion) Switching between the hour
    // and minute dials fades the new numbers in over `duration-short-4` (kept on
    // the ring, slot `key + 7 + 1048579`), each number in a box keyed `key + 32 +
    // index` while it fades.
    var mode_goal: f32 = 0.0
    if editing_minute { mode_goal = 1.0 }
    let mode_share = control.eased_on(t, key + 7u64, key + 7u64 + 1048579u64, mode_goal, false, t.tokens.durations.short4)
    var numbers_in = 1.0 - mode_share
    if editing_minute { numbers_in = mode_share }
    let knob_x = mid + spoke * math.sin[f32](angle)
    let knob_y = mid - spoke * math.cos[f32](angle)
    // The hand: a 2 wide bar from the centre to the knob, turned by the angle.
    var hand = control.sized_style(2.0, spoke)
    hand.background = paint.Brush { Solid: primary }
    let (hands, hands_error) = mem.alloc[widget.Node](a, 2usize)
    if hands_error != ok { ret (zero, TooLarge) }
    hands[0usize] = widget.box(0u64, hand, zero)
    // Turned about its own centre, set half way from the dot to the knob.
    hands[1usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: angle, skew: 0.0, offset: zero }, style.defaults(), hands[0usize..1usize])
    layers[n] = widget.positioned(0u64, mid - 1.0 + spoke * 0.5 * math.sin[f32](angle), mid - spoke * 0.5 - spoke * 0.5 * math.cos[f32](angle), style.defaults(), hands[1usize..2usize])
    n += 1usize
    var dot = control.sized_style(8.0, 8.0)
    dot.radius = 4.0
    dot.background = paint.Brush { Solid: primary }
    layers[n] = widget.positioned(0u64, mid - 4.0, mid - 4.0, dot, zero)
    n += 1usize
    if on_number {
        var knob = control.sized_style(handle, handle)
        knob.radius = handle * 0.5
        knob.background = paint.Brush { Solid: primary }
        layers[n] = widget.positioned(0u64, knob_x - handle * 0.5, knob_y - handle * 0.5, knob, zero)
        n += 1usize
    } else {
        var small_knob = control.sized_style(16.0, 16.0)
        small_knob.radius = 8.0
        small_knob.background = paint.Brush { Solid: primary }
        layers[n] = widget.positioned(0u64, knob_x - 8.0, knob_y - 8.0, small_knob, zero)
        n += 1usize
    }
    var i = 0usize
    while i < 12usize {
        var value = u8(i)
        var label_value = value
        if editing_minute {
            value = u8(i * 5usize)
            label_value = value
        } else if twelve {
            label_value = value
            if label_value == 0u8 { label_value = 12u8 }
            if hour >= 12u8 { value = value + 12u8 }
        } else if hour >= 12u8 {
            value = value + 12u8
            label_value = value
        }
        var kind: TimeChoiceKind = .Hour
        if editing_minute { kind = .Minute }
        choices[i] = TimeChoosing { choice: TimeChoice { kind: kind, value: value }, change: change }
        let chosen = on_number && i == place
        var ink = style.color(t.tokens, .OnSurface)
        if chosen { ink = style.color(t.tokens, .OnPrimary) }
        var caption = control.text_options()
        caption.role = .BodyLarge
        caption.wrap = .None
        var digits = two_digits(a, label_value)
        if !editing_minute && label_value < 10u8 { digits = digits[1usize..2usize] }
        let (said, said_error) = control.colored_text(a, 0u64, digits, t, caption, ink)
        if said_error != ok { ret (zero, said_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 2usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = said
        if numbers_in < 1.0 {
            held[1usize] = said
            var fading = style.defaults()
            fading.opacity = numbers_in
            held[0usize] = widget.box(key + 32u64 + u64(i), fading, held[1usize..2usize])
        }
        let centred = widget.aligned(0u64, .Center, .Center, control.sized_style(48.0, 48.0), held[0usize..1usize])
        // (D1471) While the dials switch, the old dial's number fades out under
        // the new one: minutes in fives under the hours, hours under the minutes.
        var fading_count = 0usize
        let (outgoing, outgoing_error) = mem.alloc[widget.Node](a, 3usize)
        if outgoing_error != ok { ret (zero, TooLarge) }
        if numbers_in < 1.0 {
            var old_value = u8(i)
            if !editing_minute {
                old_value = u8(i * 5usize)
            } else if twelve {
                if old_value == 0u8 { old_value = 12u8 }
            } else if hour >= 12u8 {
                old_value = old_value + 12u8
            }
            var old_digits = two_digits(a, old_value)
            if editing_minute && old_value < 10u8 { old_digits = old_digits[1usize..2usize] }
            let (old_said, old_said_error) = control.colored_text(a, 0u64, old_digits, t, caption, style.color(t.tokens, .OnSurface))
            if old_said_error != ok { ret (zero, old_said_error) }
            outgoing[0usize] = old_said
            var leaving = style.defaults()
            leaving.opacity = 1.0 - numbers_in
            outgoing[1usize] = widget.box(key + 48u64 + u64(i), leaving, outgoing[0usize..1usize])
            outgoing[2usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(48.0, 48.0), outgoing[1usize..2usize])
            fading_count = 1usize
        }
        let (cells, cells_error) = mem.alloc[widget.Node](a, 1usize)
        if cells_error != ok { ret (zero, TooLarge) }
        cells[0usize] = widget.region(key + 10u64 + u64(i), widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&presses[i]), invoke: control.press_tap }, gestures: 1u8, enabled: true, focusable: false }, control.sized_style(48.0, 48.0), held[0usize..0usize])
        let (both, both_error) = mem.alloc[widget.Node](a, 3usize)
        if both_error != ok { ret (zero, TooLarge) }
        var laid = 0usize
        if fading_count == 1usize {
            both[0usize] = outgoing[2usize]
            laid = 1usize
        }
        both[laid] = centred
        both[laid + 1usize] = cells[0usize]
        let a_i = f32(i) * 0.5235988
        let x = mid + spoke * math.sin[f32](a_i) - 24.0
        let y = mid - spoke * math.cos[f32](a_i) - 24.0
        var number_sem: widget.Semantics = zero
        number_sem.role = 5u8
        number_sem.label = digits
        number_sem.actions = accessibility.ACTION_PRESS
        if chosen { number_sem.states = accessibility.STATE_CHECKED }
        let (stacked, stacked_error) = mem.alloc[widget.Node](a, 2usize)
        if stacked_error != ok { ret (zero, TooLarge) }
        stacked[0usize] = widget.stack(0u64, control.sized_style(48.0, 48.0), both[0usize..laid + 2usize])
        stacked[1usize] = widget.semantics(0u64, number_sem, style.defaults(), stacked[0usize..1usize])
        layers[n] = widget.positioned(0u64, x, y, style.defaults(), stacked[1usize..2usize])
        n += 1usize
        i += 1usize
    }
    var dial_sem: widget.Semantics = zero
    dial_sem.role = 2u8
    dial_sem.label = "Hours"
    if editing_minute { dial_sem.label = "Minutes" }
    let (dial, dial_error) = mem.alloc[widget.Node](a, 1usize)
    if dial_error != ok { ret (zero, TooLarge) }
    dial[0usize] = widget.stack(key + 5u64, control.sized_style(dial_size, dial_size), layers[0usize..n])
    // (D1306) The keys: on and back a step, and five minutes with the page keys.
    var kind: TimeChoiceKind = .Hour
    var up = (hour + 1u8) % 24u8
    var down = (hour + 23u8) % 24u8
    var far_up = up
    var far_down = down
    if editing_minute {
        kind = .Minute
        up = (minute + 1u8) % 60u8
        down = (minute + 59u8) % 60u8
        far_up = (minute + 5u8) % 60u8
        far_down = (minute + 55u8) % 60u8
    }
    let (steps, steps_error) = mem.alloc[TimeChoosing](a, 4usize)
    let (step_presses, step_presses_error) = mem.alloc[widget.Submit](a, 4usize)
    let (dial_keys, dial_keys_error) = mem.alloc[widget.Shortcut](a, 6usize)
    let (focused, focused_error) = mem.alloc[widget.Node](a, 2usize)
    if steps_error != ok || step_presses_error != ok || dial_keys_error != ok || focused_error != ok { ret (zero, TooLarge) }
    steps[0usize] = TimeChoosing { choice: TimeChoice { kind: kind, value: up }, change: change }
    steps[1usize] = TimeChoosing { choice: TimeChoice { kind: kind, value: down }, change: change }
    steps[2usize] = TimeChoosing { choice: TimeChoice { kind: kind, value: far_up }, change: change }
    steps[3usize] = TimeChoosing { choice: TimeChoice { kind: kind, value: far_down }, change: change }
    var s_i = 0usize
    while s_i < 4usize {
        step_presses[s_i] = widget.Submit { ctx: mem.cast[*void](&steps[s_i]), invoke: time_choice_fire }
        s_i += 1usize
    }
    dial_keys[0usize] = widget.Shortcut { key: 38u32, modifiers: zero, action: step_presses[0usize] }
    dial_keys[1usize] = widget.Shortcut { key: 39u32, modifiers: zero, action: step_presses[0usize] }
    dial_keys[2usize] = widget.Shortcut { key: 40u32, modifiers: zero, action: step_presses[1usize] }
    dial_keys[3usize] = widget.Shortcut { key: 37u32, modifiers: zero, action: step_presses[1usize] }
    dial_keys[4usize] = widget.Shortcut { key: 33u32, modifiers: zero, action: step_presses[2usize] }
    dial_keys[5usize] = widget.Shortcut { key: 34u32, modifiers: zero, action: step_presses[3usize] }
    focused[0usize] = widget.semantics(0u64, dial_sem, style.defaults(), dial[0usize..1usize])
    let (turns, turns_error) = mem.alloc[DialTurn](a, 1usize)
    if turns_error != ok { ret (zero, TooLarge) }
    turns[0usize] = DialTurn { runtime: t.runtime, ring: key + 7u64, hour: hour, editing_minute: editing_minute, change: change }
    var dial_ring = style.defaults()
    dial_ring.radius = mid
    control.focus_look(t)
    focused[1usize] = widget.region(key + 7u64, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&turns[0usize]), invoke: dial_turn_gesture }, gestures: widget.GESTURE_DRAG | widget.GESTURE_HOVER, enabled: true, focusable: true }, dial_ring, focused[0usize..1usize])
    ret (widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: dial_keys[0usize..6usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), focused[1usize..2usize]), ok)
}

// A time field (D960): the clocked field (editor `key`, clock `key + 1`, frame
// `key + 2`) whose clock fires `toggle`; while `open`, the time list below it (the
// overlay keyed `key + 3`, its viewport `key + 4`, rows `key + 5 + index`), each
// row a time the caller wrote (`write_clock`) with its offset ("30 min", or empty),
// firing its own pick. Alt+Down opens a closed list; Escape is `toggle`, Enter
// the selected pick. (D1368) Shut, Up and Down step the hour or minute under the
// caret. The caller keeps the text and parses it. (D1367) The build
// after the field loses the focus, a time `parse_clock` reads is rewritten in
// the locale's clock (`write_clock_in`) through `typed`.
// v2 (D960, docs/ux/components/TimePicker, field with time list): the list is a
// menu at pointer density on `surface-container`, 8 corners, elevation 2, 8 above
// and below the rows, 4 below the field and as wide; 6 rows show and it scrolls
// to put the selected one first.
// (D1230) Callers write rows and the value with `write_clock_in` for the
// theme language's 12- or 24-hour clock and read typed text with `parse_clock`.
// (D1275) Typing filters the list to the times the text starts.
// (D1294) `time_picker_modal` is the touch dial form.
// (D1295) `time_picker_modal_with` adds its input mode.
// (D1349) `time_wheels` is the iOS form.
// (D1387) Text that reads as no time, once the field has lost the focus, marks
// it invalid with an `error` icon and "Enter a time from 00:00 to 23:59" (12:00
// AM to 11:59 PM on a 12-hour clock) in place of the note.
fn time_field(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], open: bool, toggle: *const widget.Submit, times: []const str, offsets: []const str, selected: usize, picks: []const widget.Submit, note: str, options: control.FieldOptions) -> (widget.Node, err) {
    if picks.len != times.len || offsets.len != times.len { ret (zero, TooLarge) }
    // (D1387, docs/ux/components/TimePicker, invalid) Unreadable text, unfocused.
    var shown_note = note
    var look = options
    let (_, reads) = parse_clock(buffer[0usize..len])
    var holding_focus = false
    if mem.address_of(t.runtime) != 0usize { holding_focus = widget.focus_within(t.runtime, key) }
    if len > 0usize && !reads && !holding_focus {
        look.invalid = true
        shown_note = "Enter a time from 00:00 to 23:59"
        if uses_12_hour(t.language) { shown_note = "Enter a time from 12:00 AM to 11:59 PM" }
    }
    let (boxed, boxed_error) = clocked_field(a, key, t, label, buffer, len, typed, shown_note, true, open, toggle, look)
    if boxed_error != ok { ret (zero, boxed_error) }
    // (D1275) Typing filters the list: while the field has the focus and its text
    // is not the selected time, only the times it starts (ignoring case) stay;
    // none left, no list.
    let text = buffer[0usize..len]
    // (D1367, docs/ux/components/TimePicker, field) Reformatted on blur.
    let (memo, has_memo) = focus_memo(t, key)
    if has_memo {
        let holding = widget.focus_within(t.runtime, key)
        let (clock, clock_read) = parse_clock(text)
        if memo.held && !holding && clock_read {
            let (formed, formed_error) = mem.alloc[u8](a, 16usize)
            if formed_error != ok { ret (zero, TooLarge) }
            let formed_len = write_clock_in(formed, clock, t.language)
            let rewritten = formed[0usize..formed_len]
            if formed_len > 0usize && !control.same_text(rewritten, text) {
                let told = widget.fire_change[str](typed, rewritten)
                if told != ok { ret (zero, told) }
            }
        }
        memo.held = holding
    }
    var filtering = len > 0usize && mem.address_of(t.runtime) != 0usize && widget.focus_within(t.runtime, key)
    if selected < times.len && same_text_folded(times[selected], text) { filtering = false }
    let (kept, kept_error) = mem.alloc[bool](a, times.len)
    if kept_error != ok { ret (zero, TooLarge) }
    var kept_count = 0usize
    var k = 0usize
    while k < times.len {
        kept[k] = !filtering || starts_folded(times[k], text)
        if kept[k] { kept_count += 1usize }
        k += 1usize
    }
    let listing = open && kept_count > 0usize
    var count = 1usize
    if listing { count = 2usize }
    let (parts, parts_error) = mem.alloc[widget.Node](a, count)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = boxed
    var default_action: widget.Submit = zero
    var list_keys: []const widget.Shortcut = zero
    if !open {
        let (keys, keys_error) = mem.alloc[widget.Shortcut](a, 3usize)
        let (steps, steps_error) = mem.alloc[ClockStep](a, 2usize)
        if keys_error != ok || steps_error != ok { ret (zero, TooLarge) }
        var alt: input.Modifiers = zero
        alt.alt = true
        keys[0usize] = widget.Shortcut { key: 40u32, modifiers: alt, action: *toggle }
        // (D1368, docs/ux/components/TimePicker, field) Shut, Up and Down step the
        // part under the caret -- the hour before the ":", the minute after it --
        // by one, wrapping, and rewrite the text in the locale's clock.
        steps[0usize] = ClockStep { runtime: t.runtime, key: key, text: text, language: t.language, typed: typed, up: true }
        steps[1usize] = ClockStep { runtime: t.runtime, key: key, text: text, language: t.language, typed: typed, up: false }
        keys[1usize] = widget.Shortcut { key: 38u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&steps[0usize]), invoke: clock_step_fire } }
        keys[2usize] = widget.Shortcut { key: 40u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&steps[1usize]), invoke: clock_step_fire } }
        list_keys = keys[0usize..3usize]
    }
    if listing {
        let row_height = t.tokens.sizes.control_sm
        let (items, items_error) = mem.alloc[widget.Node](a, times.len)
        if items_error != ok { ret (zero, TooLarge) }
        var i = 0usize
        var built = 0usize
        while i < times.len {
            if !kept[i] {
                i += 1usize
                continue
            }
            let (row, row_error) = time_row(a, key + 5u64 + u64(i), t, times[i], offsets[i], i == selected, &picks[i], options.width)
            if row_error != ok { ret (zero, row_error) }
            var entry: widget.Semantics = zero
            entry.role = 11u8
            entry.label = times[i]
            if i == selected { entry.states = accessibility.STATE_SELECTED }
            let (wrapped, wrapped_error) = mem.alloc[widget.Node](a, 1usize)
            if wrapped_error != ok { ret (zero, TooLarge) }
            wrapped[0usize] = row
            items[built] = widget.semantics(0u64, entry, style.defaults(), wrapped[0usize..1usize])
            built += 1usize
            i += 1usize
        }
        var shown = built
        if shown > 6usize { shown = 6usize }
        var first = 0usize
        if selected < times.len && !filtering { first = selected }
        if first + shown > built { first = built - shown }
        let (column, column_error) = mem.alloc[widget.Node](a, 2usize)
        if column_error != ok { ret (zero, TooLarge) }
        column[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), items[0usize..built])
        let view_style = control.sized_style(options.width, f32(shown) * row_height)
        column[0usize] = widget.scroll(key + 4u64, widget.Scroll { axis: .Vertical, offset: f32(first) * row_height, overscroll: .Clamp, momentum: true, scrollbar: true, thumb: style.color(t.tokens, .Outline), change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: zero }, view_style, column[1usize..2usize])
        var raised = control.surface_options(t)
        raised.background = .SurfaceContainer
        raised.elevation = 2u8
        raised.radius = t.tokens.radii.sm
        raised.padding = 0.0
        var raised_style = control.surface_style(t, raised)
        raised_style.padding.top = style.Length { Px: 8.0 }
        raised_style.padding.bottom = style.Length { Px: 8.0 }
        let (lifted, lifted_error) = mem.alloc[widget.Node](a, 2usize)
        if lifted_error != ok { ret (zero, TooLarge) }
        lifted[1usize] = widget.box(0u64, raised_style, column[0usize..1usize])
        var list_sem: widget.Semantics = zero
        list_sem.role = 10u8
        list_sem.label = label
        list_sem.row_count = u32(built)
        lifted[0usize] = widget.semantics(0u64, list_sem, style.defaults(), lifted[1usize..2usize])
        parts[1usize] = widget.overlay(key + 3u64, widget.Overlay { anchor: key + 2u64, placement: .Below, offset: geometry.Point { x: 0.0, y: 4.0 }, modal: false, dismiss: zero }, style.defaults(), lifted[0usize..1usize])
        if selected < picks.len {
            default_action = picks[selected]
            let (keys, keys_error) = mem.alloc[widget.Shortcut](a, 2usize)
            if keys_error != ok { ret (zero, TooLarge) }
            var n = 0usize
            if selected > 0usize {
                keys[n] = widget.Shortcut { key: 38u32, modifiers: zero, action: picks[selected - 1usize] }
                n += 1usize
            }
            if selected + 1usize < picks.len {
                keys[n] = widget.Shortcut { key: 40u32, modifiers: zero, action: picks[selected + 1usize] }
                n += 1usize
            }
            list_keys = keys[0usize..n]
        }
    }
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 2usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..count])
    var cancel: widget.Submit = zero
    if listing { cancel = *toggle }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: list_keys, default_action: default_action, cancel_action: cancel, keys: zero }, style.defaults(), scoped[1usize..2usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    if listing {
        sem.states = accessibility.STATE_EXPANDED
        if selected < times.len { sem.active = key + 5u64 + u64(selected) }
    }
    ret (widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

// A duration field (D960): the clocked field (editor `key`, clock mark `key + 1`,
// frame `key + 2`) whose `note` the caller keeps as the hint, the live reading
// ("Reads as 45 min", from `read_duration` and `write_duration`) or the error;
// with `presets`, a row of filter chips (keyed `key + 3 + index`) under it, the
// one at `chosen` selected, each firing its own pick.
// v2 (D960, docs/ux/components/DurationPicker, typed field with presets): the
// chips are 32 tall, 8 apart, 12 below the field's supporting text, the selected
// one `secondary-container` with its check; the row is a group named "Presets".
// (D1296) The chips wrap to the field's width.
// (D1350) `duration_wheels` is the iOS form.
// (D1352) `duration_boxes` is the touch form.
// ponytail: the caller's text carries the value.
// (D1352) A duration's unit boxes: each unit's typed text (the caller's buffer
// and length) and whom its typing tells.
type DurationBoxes = struct { hours: []u8, hours_len: usize, minutes: []u8, minutes_len: usize, seconds: []u8, seconds_len: usize, typed_hours: widget.Change[str], typed_minutes: widget.Change[str], typed_seconds: widget.Change[str] }

// (D1352, docs/ux/components/DurationPicker, unit boxes) The touch form: a typed
// box per unit -- hours, minutes, seconds (keyed `key + 1`, `key + 2`,
// `key + 3`), each with its unit under it -- a `display-small` ":" between; the
// caller reads the digits and rolls them over with `duration_roll`.
// (D1354) The second digit typed in hours or minutes moves focus to the next box.
// (D1426) `duration_modal` puts them in a modal with presets.
fn duration_boxes(a: *mem.Arena, key: widget.Key, t: *const control.Theme, boxes: DurationBoxes) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    let (relays, relays_error) = mem.alloc[UnitBoxRelay](a, 2usize)
    if parts_error != ok || relays_error != ok { ret (zero, TooLarge) }
    relays[0usize] = UnitBoxRelay { typed: boxes.typed_hours, runtime: t.runtime, next: key + 2u64 }
    relays[1usize] = UnitBoxRelay { typed: boxes.typed_minutes, runtime: t.runtime, next: key + 3u64 }
    let (hours_box, hours_error) = typed_time_box(a, key + 1u64, t, "Hours", boxes.hours, boxes.hours_len, widget.Change[str] { ctx: mem.cast[*void](&relays[0usize]), invoke: unit_box_fire })
    let (minutes_box, minutes_error) = typed_time_box(a, key + 2u64, t, "Minutes", boxes.minutes, boxes.minutes_len, widget.Change[str] { ctx: mem.cast[*void](&relays[1usize]), invoke: unit_box_fire })
    let (seconds_box, seconds_error) = typed_time_box(a, key + 3u64, t, "Seconds", boxes.seconds, boxes.seconds_len, boxes.typed_seconds)
    if hours_error != ok || minutes_error != ok || seconds_error != ok { ret (zero, TooLarge) }
    var colon_look = control.text_options()
    colon_look.role = .DisplaySmall
    colon_look.wrap = .None
    let (first_colon, first_colon_error) = control.colored_text(a, 0u64, ":", t, colon_look, style.color(t.tokens, .OnSurface))
    let (second_colon, second_colon_error) = control.colored_text(a, 0u64, ":", t, colon_look, style.color(t.tokens, .OnSurface))
    if first_colon_error != ok || second_colon_error != ok { ret (zero, TooLarge) }
    parts[0usize] = hours_box
    parts[1usize] = first_colon
    parts[2usize] = minutes_box
    parts[3usize] = second_colon
    parts[4usize] = seconds_box
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 8.0 }, style.defaults(), parts[0usize..5usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = "Duration"
    ret (widget.semantics(key, sem, style.defaults(), row[0usize..1usize]), ok)
}

// (D1354) A unit box's typing, passed on; two digits move focus to `next`.
type UnitBoxRelay = struct { typed: widget.Change[str], runtime: *widget.Runtime, next: widget.Key }

fn unit_box_fire(ctx: *void, text: str) -> err {
    let r = mem.cast[*UnitBoxRelay](ctx)
    let told = widget.fire_change[str](r.typed, text)
    if told != ok { ret told }
    if text.len >= 2usize && mem.address_of(r.runtime) != 0usize { ret widget.focus_key(r.runtime, r.next) }
    ret ok
}

// (D1352) Typed units rolled over: seconds past 59 into minutes and minutes past
// 59 into hours (75 min is 1 h 15 min), the hours held to `most`.
fn duration_roll(hours: u32, minutes: u32, seconds: u32, most: u32) -> (u32, u32, u32) {
    let total_seconds = u64(hours) * 3600u64 + u64(minutes) * 60u64 + u64(seconds)
    var h = total_seconds / 3600u64
    let m = (total_seconds % 3600u64) / 60u64
    let s = total_seconds % 60u64
    if h > u64(most) { h = u64(most) }
    ret (u32(h), u32(m), u32(s))
}

fn duration_field(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], note: str, presets: []const str, chosen: usize, picks: []const widget.Submit, options: control.FieldOptions) -> (widget.Node, err) {
    if picks.len != presets.len { ret (zero, TooLarge) }
    var no_toggle: widget.Submit = zero
    let (boxed, boxed_error) = clocked_field(a, key, t, label, buffer, len, typed, note, false, false, &no_toggle, options)
    if boxed_error != ok { ret (zero, boxed_error) }
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = boxed
    if presets.len == 0usize { ret (widget.semantics(0u64, sem, style.defaults(), parts[0usize..1usize]), ok) }
    let (chips, chips_error) = mem.alloc[widget.Node](a, presets.len)
    if chips_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < presets.len {
        let (made, made_error) = control.chip(a, key + 3u64 + u64(i), t, presets[i], .Filter, i == chosen, &picks[i], &picks[i])
        if made_error != ok { ret (zero, made_error) }
        chips[i] = made
        i += 1usize
    }
    // (D1296) The chips wrap within the field's width, 8 apart both ways.
    var row_style = style.defaults()
    row_style.margin.top = style.Length { Px: 12.0 }
    if options.width > 0.0 { row_style.width = style.Length { Px: options.width } }
    parts[2usize] = widget.wrap(0u64, ui_layout.Wrap { axis: .Horizontal, main_gap: 8.0, cross_gap: 8.0 }, row_style, chips[0usize..presets.len])
    var group: widget.Semantics = zero
    group.role = 2u8
    group.label = "Presets"
    parts[1usize] = widget.semantics(0u64, group, style.defaults(), parts[2usize..3usize])
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..2usize])
    ret (widget.semantics(0u64, sem, style.defaults(), column[0usize..1usize]), ok)
}

// (D1426, docs/ux/components/DurationPicker, modal picker) The touch modal: a
// dialog labelled `title` (keyed `key`) holding the unit boxes (`duration_boxes`
// keyed `key + 16`) and, with `presets`, their filter chips (keyed `key + 32 +
// index`, the one at `chosen` selected, each firing its pick) 8 apart under
// them in a group named "Presets"; Cancel fires `cancel` (as do Escape and the
// scrim) and OK `confirm`.
fn duration_modal(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, boxes: DurationBoxes, presets: []const str, chosen: usize, picks: []const widget.Submit, cancel: *const widget.Submit, confirm: *const widget.Submit) -> (widget.Node, err) {
    if picks.len != presets.len { ret (zero, TooLarge) }
    let (units, units_error) = duration_boxes(a, key + 16u64, t, boxes)
    if units_error != ok { ret (zero, units_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = units
    var used = 1usize
    if presets.len > 0usize {
        let (chips, chips_error) = mem.alloc[widget.Node](a, presets.len)
        if chips_error != ok { ret (zero, TooLarge) }
        var i = 0usize
        while i < presets.len {
            let (made, made_error) = control.chip(a, key + 32u64 + u64(i), t, presets[i], .Filter, i == chosen, &picks[i], &picks[i])
            if made_error != ok { ret (zero, made_error) }
            chips[i] = made
            i += 1usize
        }
        var row_style = style.defaults()
        row_style.width = style.Length { Px: 312.0 }
        parts[2usize] = widget.wrap(0u64, ui_layout.Wrap { axis: .Horizontal, main_gap: 8.0, cross_gap: 8.0 }, row_style, chips[0usize..presets.len])
        var group: widget.Semantics = zero
        group.role = 2u8
        group.label = "Presets"
        parts[1usize] = widget.semantics(0u64, group, style.defaults(), parts[2usize..3usize])
        used = 2usize
    }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 24.0 }, style.defaults(), parts[0usize..used])
    let (buttons, buttons_error) = mem.alloc[DialogButton](a, 2usize)
    if buttons_error != ok { ret (zero, TooLarge) }
    buttons[0usize] = DialogButton { label: "Cancel", action: *cancel, kind: .Cancel }
    buttons[1usize] = DialogButton { label: "OK", action: *confirm, kind: .Default }
    let (made, made_error) = dialog_labelled(a, key, t, title, content, buttons[0usize..2usize], cancel)
    ret (made, made_error)
}

// A time of day as zero-padded `HH:MM` into `out`; the length (0 when it does not fit).
// (D1230) Whether the `language` tag's region reads the time on a 12-hour
// clock by CLDR (the US, Canada, Australia, New Zealand, India, the Philippines,
// Pakistan, Bangladesh, Egypt, Saudi Arabia, Mexico, Colombia, Korea, Taiwan);
// an empty tag or any other region reads 24 hours.
fn uses_12_hour(language: str) -> bool {
    let twelve = "US CA AU NZ IN PH PK BD EG SA MX CO KR TW"
    var at = 0usize
    while at + 3usize <= language.len {
        if language[at] == 45u8 || language[at] == 95u8 {
            if (at + 3usize == language.len || language[at + 3usize] == 45u8 || language[at + 3usize] == 95u8) && week_region_in(twelve, language[at + 1usize..at + 3usize]) { ret true }
        }
        at += 1usize
    }
    ret false
}

// (D1368) A step of a time field's text: the part under the caret, up or down.
type ClockStep = struct { runtime: *widget.Runtime, key: widget.Key, text: str, language: str, typed: widget.Change[str], up: bool }

fn clock_step_fire(ctx: *void) -> err {
    let c = mem.cast[*ClockStep](ctx)
    let (clock, read) = parse_clock(c.text)
    if !read || mem.address_of(c.runtime) == 0usize { ret ok }
    let (s, state_error) = widget.state_of(c.runtime)
    if state_error != ok { ret ok }
    let (id, found) = widget.find_by_key(s, c.key)
    if found != 1usize { ret ok }
    let (_, caret, has_caret) = widget.edit_selection(c.runtime, id)
    var colon = c.text.len
    var i = 0usize
    while i < c.text.len {
        if c.text[i] == 58u8 || c.text[i] == 46u8 {
            colon = i
            break
        }
        i += 1usize
    }
    var moved = clock
    let on_minute = has_caret && caret > colon
    if on_minute {
        if c.up { moved.minute = u8((u32(clock.minute) + 1u32) % 60u32) } else { moved.minute = u8((u32(clock.minute) + 59u32) % 60u32) }
    } else {
        if c.up { moved.hour = u8((u32(clock.hour) + 1u32) % 24u32) } else { moved.hour = u8((u32(clock.hour) + 23u32) % 24u32) }
    }
    var out: [16]u8 = zero
    let n = write_clock_in(out[..], moved, c.language)
    ret widget.fire_change[str](c.typed, out[0usize..n])
}

// (D1230) A time of day in the locale's clock: "14:30" on a 24-hour clock, or
// "2:30 PM" (midnight "12:05 AM") on a 12-hour one; the length (0 when `out` is
// shorter than 8).
fn write_clock_in(out: []u8, value: time.Time, language: str) -> usize {
    if out.len < 8usize { ret 0usize }
    if !uses_12_hour(language) { ret write_clock(out, value) }
    var hour = i64(value.hour) % 12i64
    if hour == 0i64 { hour = 12i64 }
    var at = control.write_i64(out, hour)
    out[at] = 58u8
    at = write_two(out, at + 1usize, i64(value.minute))
    if value.hour < 12u8 { at += control.copy_text(out[at..out.len], " AM") } else { at += control.copy_text(out[at..out.len], " PM") }
    ret at
}

// (D1230, docs/ux/components/TimePicker) A typed time in any common form --
// "1430", "930", "14:30", "14.30", "9", "2:30 pm", "2pm", "12 am", "noon",
// "midnight" -- as a time of day; false when it is none.
fn parse_clock(text: str) -> (time.Time, bool) {
    var none: time.Time = zero
    var start = 0usize
    var end = text.len
    while start < end && text[start] == 32u8 { start += 1usize }
    while end > start && text[end - 1usize] == 32u8 { end -= 1usize }
    let word = text[start..end]
    if clock_word(word, "noon") { ret (time.Time { hour: 12u8, minute: 0u8, second: 0u8, nanos: 0u32 }, true) }
    if clock_word(word, "midnight") { ret (none, true) }
    // An am/pm suffix, with or without a space or dots.
    var body_end = word.len
    var period = 0u8
    var k = word.len
    var letters = 0usize
    while k > 0usize && (clock_letter(word[k - 1usize]) || word[k - 1usize] == 46u8) {
        if clock_letter(word[k - 1usize]) { letters += 1usize }
        k -= 1usize
    }
    if letters > 0usize {
        let suffix = word[k..word.len]
        let first = suffix[0usize] | 32u8
        if letters > 2usize || (first != 97u8 && first != 112u8) { ret (none, false) }
        if letters == 2usize {
            var m_seen = false
            var j = 0usize
            while j < suffix.len {
                if (suffix[j] | 32u8) == 109u8 { m_seen = true }
                j += 1usize
            }
            if !m_seen { ret (none, false) }
        }
        period = 1u8
        if first == 112u8 { period = 2u8 }
        body_end = k
        while body_end > 0usize && word[body_end - 1usize] == 32u8 { body_end -= 1usize }
    }
    let body = word[0usize..body_end]
    if body.len == 0usize { ret (none, false) }
    // Digits with one optional ':' or '.' separator, or a run of 1 to 4 digits.
    var hour = 0i64
    var minute = 0i64
    var split = body.len
    var i = 0usize
    while i < body.len {
        let c = body[i]
        if c == 58u8 || c == 46u8 {
            if split != body.len { ret (none, false) }
            split = i
        } else if c < 48u8 || c > 57u8 {
            ret (none, false)
        }
        i += 1usize
    }
    if split != body.len {
        let left = body[0usize..split]
        let right = body[split + 1usize..body.len]
        if left.len == 0usize || left.len > 2usize || right.len != 2usize { ret (none, false) }
        hour = clock_digits(left)
        minute = clock_digits(right)
    } else {
        if body.len > 4usize { ret (none, false) }
        if body.len <= 2usize {
            hour = clock_digits(body)
        } else {
            hour = clock_digits(body[0usize..body.len - 2usize])
            minute = clock_digits(body[body.len - 2usize..body.len])
        }
    }
    if minute > 59i64 { ret (none, false) }
    if period != 0u8 {
        if hour < 1i64 || hour > 12i64 { ret (none, false) }
        if hour == 12i64 { hour = 0i64 }
        if period == 2u8 { hour += 12i64 }
    }
    if hour > 23i64 { ret (none, false) }
    ret (time.Time { hour: u8(hour), minute: u8(minute), second: 0u8, nanos: 0u32 }, true)
}

fn clock_letter(c: u8) -> bool {
    ret (c >= 65u8 && c <= 90u8) || (c >= 97u8 && c <= 122u8)
}

fn clock_word(text: str, word: str) -> bool {
    if text.len != word.len { ret false }
    var i = 0usize
    while i < text.len {
        if (text[i] | 32u8) != word[i] { ret false }
        i += 1usize
    }
    ret true
}

fn clock_digits(text: str) -> i64 {
    var n = 0i64
    var i = 0usize
    while i < text.len {
        n = n * 10i64 + i64(text[i] - 48u8)
        i += 1usize
    }
    ret n
}

// The complete spelling of a typed duration unit, in seconds. Keeping this
// table exact prevents a typo such as `minutely` from silently becoming minutes.
fn duration_unit(text: str) -> i64 {
    if clock_word(text, "h") || clock_word(text, "hr") || clock_word(text, "hrs") || clock_word(text, "hour") || clock_word(text, "hours") { ret 3600i64 }
    if clock_word(text, "m") || clock_word(text, "min") || clock_word(text, "mins") || clock_word(text, "minute") || clock_word(text, "minutes") { ret 60i64 }
    if clock_word(text, "s") || clock_word(text, "sec") || clock_word(text, "secs") || clock_word(text, "second") || clock_word(text, "seconds") { ret 1i64 }
    ret 0i64
}

fn write_clock(out: []u8, value: time.Time) -> usize {
    if out.len < 5usize { ret 0usize }
    let at = write_two(out, 0usize, i64(value.hour))
    out[at] = 58u8
    ret write_two(out, at + 1usize, i64(value.minute))
}

// A duration written with its units, largest first and zero parts dropped
// ("1 h 30 min", "45 s", "0 min"), whole seconds rounded; the length (0 when
// `out` is shorter than 32).
fn write_duration(out: []u8, d: time.Duration) -> usize {
    if out.len < 32usize || d.nanos < 0i64 { ret 0usize }
    let total = (d.nanos + 500000000i64) / 1000000000i64
    let hours = total / 3600i64
    let minutes = total / 60i64 % 60i64
    let secs = total % 60i64
    var at = 0usize
    if hours != 0i64 {
        at = at + control.write_i64(out[at..out.len], hours)
        at = at + control.copy_text(out[at..out.len], " h")
    }
    if minutes != 0i64 || total == 0i64 {
        if at != 0usize { at = at + control.copy_text(out[at..out.len], " ") }
        at = at + control.write_i64(out[at..out.len], minutes)
        at = at + control.copy_text(out[at..out.len], " min")
    }
    if secs != 0i64 {
        if at != 0usize { at = at + control.copy_text(out[at..out.len], " ") }
        at = at + control.write_i64(out[at..out.len], secs)
        at = at + control.copy_text(out[at..out.len], " s")
    }
    ret at
}

fn is_digit(c: u8) -> bool {
    ret c >= 48u8 && c <= 57u8
}

// A typed duration read (D960, docs/ux/components/DurationPicker): "90m", "90 min",
// "2 hours", "1h30", "1.5h", "45 s", "1:30" (h:mm) and "1:30:00"; a number
// without a unit is the unit below the one before it, minutes at first. False for
// anything else.
fn read_duration(text: str) -> (time.Duration, bool) {
    let second = 1000000000i64
    var i = 0usize
    var colons = 0usize
    while i < text.len {
        if text[i] == 58u8 { colons += 1usize }
        i += 1usize
    }
    if colons > 2usize { ret (zero, false) }
    if colons != 0usize {
        var acc = 0i64
        var part = 0i64
        var digits = 0usize
        var field = 0usize
        i = 0usize
        while i <= text.len {
            var c = 58u8
            if i < text.len { c = text[i] }
            if c == 58u8 {
                if digits == 0usize || digits > 6usize { ret (zero, false) }
                if field > 0usize && part > 59i64 { ret (zero, false) }
                acc = acc * 60i64 + part
                part = 0i64
                digits = 0usize
                field += 1usize
            } else {
                if is_digit(c) {
                    part = part * 10i64 + i64(c - 48u8)
                    digits += 1usize
                } else {
                    if c != 32u8 { ret (zero, false) }
                }
            }
            i += 1usize
        }
        if colons == 1usize { acc = acc * 60i64 }
        ret (time.Duration { nanos: acc * second }, true)
    }
    var total = 0i64
    var last = 0i64
    var any = false
    i = 0usize
    while i < text.len {
        if text[i] == 32u8 {
            i += 1usize
            continue
        }
        var whole = 0i64
        var frac = 0i64
        var den = 1i64
        var seen = false
        while i < text.len && is_digit(text[i]) {
            whole = whole * 10i64 + i64(text[i] - 48u8)
            if whole > 1000000i64 { ret (zero, false) }
            seen = true
            i += 1usize
        }
        if i < text.len && text[i] == 46u8 {
            i += 1usize
            while i < text.len && is_digit(text[i]) {
                if den < 1000i64 {
                    frac = frac * 10i64 + i64(text[i] - 48u8)
                    den = den * 10i64
                }
                seen = true
                i += 1usize
            }
        }
        if !seen { ret (zero, false) }
        while i < text.len && text[i] == 32u8 { i += 1usize }
        var unit = 0i64
        let unit_from = i
        while i < text.len && clock_letter(text[i]) { i += 1usize }
        if i > unit_from {
            unit = duration_unit(text[unit_from..i])
            if unit == 0i64 { ret (zero, false) }
        }
        if unit == 0i64 {
            if last == 0i64 { unit = 60i64 }
            if last == 3600i64 { unit = 60i64 }
            if last == 60i64 { unit = 1i64 }
            if unit == 0i64 { ret (zero, false) }
        }
        total = total + whole * unit * second + frac * unit * second / den
        last = unit
        any = true
    }
    ret (time.Duration { nanos: total }, any)
}

// A channel of a colour moved by its slider.
type Channel = struct { channel: u8, value: paint.Color, change: widget.Change[paint.Color] }

fn channel_fire(ctx: *void, moved: f32) -> err {
    let c = mem.cast[*Channel](ctx)
    var next = c.value
    if c.channel == 0u8 { next.red = moved }
    if c.channel == 1u8 { next.green = moved }
    if c.channel == 2u8 { next.blue = moved }
    if c.channel == 3u8 { next.alpha = moved }
    ret widget.fire_change[paint.Color](c.change, next)
}

// A colour picker: a swatch of `value` beside D820's sliders for red (keyed
// `key + 1`), green (`key + 2`), blue (`key + 3`) and, when `with_alpha`, alpha
// (`key + 4`), each move reaching `change` with the whole colour; the colour
// model is the runtime's own (straight RGBA in 0..1), a host's native picker
// being the caller's to offer. A group in the tree named `label`.
fn color_picker(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, value: paint.Color, with_alpha: bool, change: widget.Change[paint.Color], width: f32) -> (widget.Node, err) {
    var count = 3usize
    if with_alpha { count = 4usize }
    let (channels, channels_error) = mem.alloc[Channel](a, 4usize)
    if channels_error != ok { ret (zero, TooLarge) }
    let (bars, bars_error) = mem.alloc[widget.Node](a, count)
    if bars_error != ok { ret (zero, TooLarge) }
    var names: [4]str = zero
    names[0usize] = "Red"
    names[1usize] = "Green"
    names[2usize] = "Blue"
    names[3usize] = "Alpha"
    var levels: [4]f32 = zero
    levels[0usize] = value.red
    levels[1usize] = value.green
    levels[2usize] = value.blue
    levels[3usize] = value.alpha
    var i = 0usize
    while i < count {
        channels[i] = Channel { channel: u8(i), value: value, change: change }
        let (bar, bar_error) = control.slider(a, key + 1u64 + u64(i), t, names[i], levels[i], 0.0, 1.0, 0.01, widget.Change[f32] { ctx: mem.cast[*void](&channels[i]), invoke: channel_fire }, true)
        if bar_error != ok { ret (zero, bar_error) }
        var sized = bar
        sized.style.width = style.Length { Px: width - t.tokens.metrics.hit_target - t.tokens.spacing.sm }
        // Android (round 88): each slider is named by its channel letter and reads its 0 to 255 value, as a colour dialog does (the sliders alone were unlabelled); the slider keeps its width, the letter and the reading stand beside it, so the picker is 68 wider.
        bars[i] = sized
        if t.tokens.profile == .MaterialLike {
            let letters = [4]str{ "R", "G", "B", "A" }
            var small = control.text_options()
            small.role = .LabelLarge
            let (letter, letter_error) = control.colored_text(a, 0u64, letters[i], t, small, style.color(t.tokens, .OnSurfaceVariant))
            if letter_error != ok { ret (zero, letter_error) }
            let (digits, digits_error) = mem.alloc[u8](a, 8usize)
            if digits_error != ok { ret (zero, TooLarge) }
            let shown = control.write_i64(digits, i64(levels[i] * 255.0 + 0.5))
            let (reading, reading_error) = control.colored_text(a, 0u64, digits[0usize..shown], t, small, style.color(t.tokens, .OnSurfaceVariant))
            if reading_error != ok { ret (zero, reading_error) }
            var letter_box = control.sized_style(16.0, 24.0)
            var reading_box = control.sized_style(28.0, 24.0)
            let (hold_letter, hold_letter_error) = mem.alloc[widget.Node](a, 1usize)
            let (hold_reading, hold_reading_error) = mem.alloc[widget.Node](a, 1usize)
            if hold_letter_error != ok || hold_reading_error != ok { ret (zero, TooLarge) }
            hold_letter[0usize] = letter
            hold_reading[0usize] = reading
            let (trio, trio_error) = mem.alloc[widget.Node](a, 3usize)
            if trio_error != ok { ret (zero, TooLarge) }
            trio[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, letter_box, hold_letter[0usize..1usize])
            trio[1usize] = sized
            trio[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .End, cross: .Center, gap: 0.0 }, reading_box, hold_reading[0usize..1usize])
            var whole = style.defaults()
            whole.width = style.Length { Px: width - t.tokens.metrics.hit_target - t.tokens.spacing.sm + 16.0 + 28.0 + 24.0 }
            bars[i] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 12.0 }, whole, trio[0usize..3usize])
        }
        i += 1usize
    }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var swatch = control.sized_style(t.tokens.metrics.hit_target, t.tokens.metrics.hit_target)
    swatch.background = paint.Brush { Solid: value }
    swatch.radius = t.tokens.radii.xs
    swatch.border = style.Border { width: t.tokens.borders.regular, color: style.color(t.tokens, .Border) }
    parts[0usize] = widget.box(key + 5u64, swatch, zero)
    parts[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: t.tokens.spacing.xs }, style.defaults(), bars[0usize..count])
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: t.tokens.spacing.sm }, style.defaults(), parts[0usize..2usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    ret (widget.semantics(key, sem, style.defaults(), row[0usize..1usize]), ok)
}

// ------------------------------------------------ colour picker v2 (D961, P5-06)

// A colour's hue in degrees (0..360), saturation and brightness (0..1).
fn hsv_of(c: paint.Color) -> (f32, f32, f32) {
    var high = c.red
    if c.green > high { high = c.green }
    if c.blue > high { high = c.blue }
    var low = c.red
    if c.green < low { low = c.green }
    if c.blue < low { low = c.blue }
    let span = high - low
    var hue: f32 = 0.0
    if span > 0.0 {
        if high == c.red {
            hue = 60.0 * (c.green - c.blue) / span
            if hue < 0.0 { hue += 360.0 }
        } else if high == c.green {
            hue = 60.0 * ((c.blue - c.red) / span + 2.0)
        } else {
            hue = 60.0 * ((c.red - c.green) / span + 4.0)
        }
    }
    var saturation: f32 = 0.0
    if high > 0.0 { saturation = span / high }
    ret (hue, saturation, high)
}

// The colour at a hue, saturation, brightness and alpha.
fn hsv_color(hue: f32, saturation: f32, bright: f32, alpha: f32) -> paint.Color {
    var h = hue / 60.0
    if h < 0.0 { h = 0.0 }
    while h >= 6.0 { h = h - 6.0 }
    let sector = i64(h)
    let f = h - f32(sector)
    let p = bright * (1.0 - saturation)
    let q = bright * (1.0 - saturation * f)
    let u = bright * (1.0 - saturation * (1.0 - f))
    if sector == 0i64 { ret paint.rgba(bright, u, p, alpha) }
    if sector == 1i64 { ret paint.rgba(q, bright, p, alpha) }
    if sector == 2i64 { ret paint.rgba(p, bright, u, alpha) }
    if sector == 3i64 { ret paint.rgba(p, q, bright, alpha) }
    if sector == 4i64 { ret paint.rgba(u, p, bright, alpha) }
    ret paint.rgba(bright, p, q, alpha)
}

fn hex_digit(v: u32) -> u8 {
    if v < 10u32 { ret u8(48u32 + v) }
    ret u8(55u32 + v)
}

fn channel_byte(v: f32) -> u32 {
    var c = v
    if c < 0.0 { c = 0.0 }
    if c > 1.0 { c = 1.0 }
    ret u32(c * 255.0 + 0.5)
}

// The colour as "#RRGGBB" (upper case) into `out`, "#RRGGBBAA" when it is not
// opaque; the length written.
fn write_hex(out: []u8, c: paint.Color) -> usize {
    if out.len < 9usize { ret 0usize }
    var bytes: [4]u32 = zero
    bytes[0usize] = channel_byte(c.red)
    bytes[1usize] = channel_byte(c.green)
    bytes[2usize] = channel_byte(c.blue)
    bytes[3usize] = channel_byte(c.alpha)
    var count = 3usize
    if bytes[3usize] != 255u32 { count = 4usize }
    out[0usize] = 35u8
    var i = 0usize
    while i < count {
        out[1usize + 2usize * i] = hex_digit(bytes[i] / 16u32)
        out[2usize + 2usize * i] = hex_digit(bytes[i] % 16u32)
        i += 1usize
    }
    ret 1usize + 2usize * count
}

fn hex_value(c: u8) -> u32 {
    if c >= 48u8 && c <= 57u8 { ret u32(c) - 48u32 }
    if c >= 65u8 && c <= 70u8 { ret u32(c) - 55u32 }
    if c >= 97u8 && c <= 102u8 { ret u32(c) - 87u32 }
    ret 16u32
}

// (D1322) A colour field's channel format: hex, RGB channels, or HSL.
type ColorFormat = enum u8 { Hex, Rgb, Hsl }

// (D1322) The colour as HSL: hue in degrees, saturation and lightness 0..1.
fn hsl_of(c: paint.Color) -> (f32, f32, f32) {
    let (hue, s_v, v) = hsv_of(c)
    let l = v * (1.0 - s_v * 0.5)
    var room = l
    if 1.0 - l < room { room = 1.0 - l }
    var s_l: f32 = 0.0
    if room > 0.0 { s_l = (v - l) / room }
    ret (hue, s_l, l)
}

// (D1322) The colour at an HSL hue, saturation and lightness.
fn hsl_color(hue: f32, saturation: f32, lightness: f32, alpha: f32) -> paint.Color {
    var room = lightness
    if 1.0 - lightness < room { room = 1.0 - lightness }
    let v = lightness + saturation * room
    var s_v: f32 = 0.0
    if v > 0.0 { s_v = 2.0 * (1.0 - lightness / v) }
    ret hsv_color(hue, s_v, v, alpha)
}

// (D1322) The colour as text in `format`: "#rrggbb", "r, g, b" (0-255) or
// "h, s%, l%"; how many bytes it wrote to `out` (at least 24 long).
fn write_color(out: []u8, c: paint.Color, format: ColorFormat) -> usize {
    if format == .Hex { ret write_hex(out, c) }
    if out.len < 24usize { ret 0usize }
    var first = i64(channel_byte(c.red))
    var second = i64(channel_byte(c.green))
    var third = i64(channel_byte(c.blue))
    var marked = false
    if format == .Hsl {
        let (h, s_l, l) = hsl_of(c)
        first = i64(h + 0.5)
        if first >= 360i64 { first = 0i64 }
        second = i64(s_l * 100.0 + 0.5)
        third = i64(l * 100.0 + 0.5)
        marked = true
    }
    var n = control.write_i64(out, first)
    n += control.copy_text(out[n..out.len], ", ")
    n += control.write_i64(out[n..out.len], second)
    if marked { n += control.copy_text(out[n..out.len], "%") }
    n += control.copy_text(out[n..out.len], ", ")
    n += control.write_i64(out[n..out.len], third)
    if marked { n += control.copy_text(out[n..out.len], "%") }
    ret n
}

// (D1322) Typed text in `format`: hex as `read_hex`; RGB as three whole numbers
// 0-255 and HSL as a hue 0-360 and two percentages, each set apart by anything
// but digits (so "rgb(12, 34, 56)" and "30 100% 50%" read); false for anything
// else. The alpha is 1.
fn read_color(text: str, format: ColorFormat) -> (paint.Color, bool) {
    if format == .Hex {
        let (hexed, hexed_ok) = read_hex(text)
        ret (hexed, hexed_ok)
    }
    var values: [3]i64 = zero
    var count = 0usize
    var i = 0usize
    while i < text.len {
        if text[i] >= 48u8 && text[i] <= 57u8 {
            if count >= 3usize { ret (zero, false) }
            var v = 0i64
            while i < text.len && text[i] >= 48u8 && text[i] <= 57u8 {
                v = v * 10i64 + i64(text[i] - 48u8)
                if v > 1000i64 { ret (zero, false) }
                i += 1usize
            }
            values[count] = v
            count += 1usize
        } else {
            i += 1usize
        }
    }
    if count != 3usize { ret (zero, false) }
    if format == .Rgb {
        if values[0usize] > 255i64 || values[1usize] > 255i64 || values[2usize] > 255i64 { ret (zero, false) }
        ret (paint.rgba(f32(values[0usize]) / 255.0, f32(values[1usize]) / 255.0, f32(values[2usize]) / 255.0, 1.0), true)
    }
    if values[0usize] > 360i64 || values[1usize] > 100i64 || values[2usize] > 100i64 { ret (zero, false) }
    ret (hsl_color(f32(values[0usize] % 360i64), f32(values[1usize]) / 100.0, f32(values[2usize]) / 100.0, 1.0), true)
}

// (D1323) A colour field's memory of the last hue and saturation a chromatic
// colour had, kept on the field so a grey or black does not reset them.
type HueMemo = struct { hue: f32, saturation: f32, set: bool }

fn hue_memo(t: *const control.Theme, key: widget.Key) -> (*HueMemo, bool) {
    var none: *HueMemo = zero
    if mem.address_of(t.runtime) == 0usize { ret (none, false) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (none, false) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (none, false) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: HueMemo = zero
    let (kept, _, kept_error) = widget.state[HueMemo](&build, key + 2097152u64, fresh)
    if kept_error != ok { ret (none, false) }
    ret (kept, true)
}

// (D1339) A typed percentage: a whole number 0-100, spaces and a trailing "%"
// allowed; the share (0..1), or false for anything else.
fn read_percent(text: str) -> (f32, bool) {
    var value = 0u32
    var digits = 0usize
    var i = 0usize
    while i < text.len && text[i] == 32u8 { i += 1usize }
    while i < text.len && text[i] >= 48u8 && text[i] <= 57u8 {
        value = value * 10u32 + u32(text[i] - 48u8)
        digits += 1usize
        if value > 100u32 { ret (0.0, false) }
        i += 1usize
    }
    while i < text.len && text[i] == 32u8 { i += 1usize }
    if i < text.len && text[i] == 37u8 { i += 1usize }
    while i < text.len && text[i] == 32u8 { i += 1usize }
    if digits == 0usize || i != text.len { ret (0.0, false) }
    ret (f32(value) / 100.0, true)
}

// (D1343) A touch colour panel's mode, kept on the field: the spectrum rather
// than the swatches; and a mode segment's press.
type ColorMode = struct { spectrum: bool }
type ColorModePick = struct { runtime: *widget.Runtime, cell: *ColorMode, spectrum: bool }

fn color_mode_fire(ctx: *void) -> err {
    let p = mem.cast[*ColorModePick](ctx)
    p.cell.spectrum = p.spectrum
    widget.request_animation_frame(p.runtime)
    ret ok
}

fn color_mode(t: *const control.Theme, key: widget.Key) -> (*ColorMode, bool) {
    var none: *ColorMode = zero
    if mem.address_of(t.runtime) == 0usize { ret (none, false) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (none, false) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (none, false) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: ColorMode = zero
    let (kept, _, kept_error) = widget.state[ColorMode](&build, key + 4194304u64, fresh)
    if kept_error != ok { ret (none, false) }
    ret (kept, true)
}

// (D1322) A format segment's press.
type FormatPick = struct { format: ColorFormat, pick: widget.Change[ColorFormat] }

fn format_pick_fire(ctx: *void) -> err {
    let p = mem.cast[*FormatPick](ctx)
    ret widget.fire_change[ColorFormat](p.pick, p.format)
}

// Typed hex: 3, 6 or 8 digits, with or without "#"; false for anything else.
fn read_hex(text: str) -> (paint.Color, bool) {
    var start = 0usize
    if text.len > 0usize && text[0usize] == 35u8 { start = 1usize }
    let n = text.len - start
    if n != 3usize && n != 6usize && n != 8usize { ret (zero, false) }
    var digits: [8]u32 = zero
    var i = 0usize
    while i < n {
        let d = hex_value(text[start + i])
        if d > 15u32 { ret (zero, false) }
        digits[i] = d
        i += 1usize
    }
    if n == 3usize { ret (paint.rgba(f32(digits[0usize] * 17u32) / 255.0, f32(digits[1usize] * 17u32) / 255.0, f32(digits[2usize] * 17u32) / 255.0, 1.0), true) }
    var alpha: f32 = 1.0
    if n == 8usize { alpha = f32(digits[6usize] * 16u32 + digits[7usize]) / 255.0 }
    ret (paint.rgba(f32(digits[0usize] * 16u32 + digits[1usize]) / 255.0, f32(digits[2usize] * 16u32 + digits[3usize]) / 255.0, f32(digits[4usize] * 16u32 + digits[5usize]) / 255.0, alpha), true)
}

// (D1444) Where a colour picker's thumb stands for `value`, kept on the picker
// keyed `key` (slot `key + offset`; its spectrum and strips are remade as their
// colours change): easing there over `duration-short-3`, at once while the
// thumb's own `area` is pressed.
fn thumb_eased(t: *const control.Theme, key: widget.Key, offset: u64, area: widget.Key, value: f32) -> f32 {
    var millis = t.tokens.durations.short3
    if control.control_state(t, area, true, false).pressed { millis = 0u32 }
    ret control.eased_on(t, key, key + offset, value, false, millis)
}

// A spectrum, a strip or a swatch: what it paints (`kind` 0 the saturation and
// brightness area, 1 the hue strip, 2 the opacity strip, 3 a swatch), the colour
// as hue, saturation, brightness and alpha, the checkerboard's and the thumb's
// colours, and, for a pointer, where it is and whom to tell.
// (D1338) `thumb` scales the thumb: 1 for the 20 thumb, 1.2 hovered (24), 1.4 on
// touch (28).
type Tint = struct { runtime: *widget.Runtime, key: widget.Key, kind: u8, hue: f32, saturation: f32, bright: f32, alpha: f32, color: paint.Color, light: paint.Color, dark: paint.Color, outer: paint.Color, inner: paint.Color, ink: paint.Color, hairline: paint.Color, chosen: bool, layer: f32, change: widget.Change[paint.Color], arena: *mem.Arena, thumb: f32 }

fn fill_rect(b: *scene.Builder, r: geometry.Rect, brush: paint.Brush) -> err {
    ret scene.push(b, scene.Command { FillRect: scene.FillRect { rect: r, brush: brush } })
}

// The 5px checkerboard in `light` and `dark` over `area`.
fn checker(b: *scene.Builder, area: geometry.Rect, light: paint.Color, dark: paint.Color) -> err {
    try fill_rect(b, area, paint.Brush { Solid: light })
    var row = 0usize
    var y = area.y
    while y < area.y + area.height {
        var col = row % 2usize
        var x = area.x + 5.0 * f32(col)
        while x < area.x + area.width {
            try fill_rect(b, geometry.Rect { x: x, y: y, width: 5.0, height: 5.0 }, paint.Brush { Solid: dark })
            x += 10.0
        }
        y += 5.0
        row += 1usize
    }
    ret ok
}

fn two_stops(a: *mem.Arena, from: paint.Color, to: paint.Color) -> ([]const paint.Stop, err) {
    var none: []const paint.Stop = zero
    let (stops, stops_error) = mem.alloc[paint.Stop](a, 2usize)
    if stops_error != ok { ret (none, TooLarge) }
    stops[0usize] = paint.Stop { offset: 0.0, color: from }
    stops[1usize] = paint.Stop { offset: 1.0, color: to }
    ret (stops[0usize..2usize], ok)
}

fn disc(k: *const Tint, b: *scene.Builder, cx: f32, cy: f32, radius: f32, color: paint.Color) -> err {
    let (path, path_error) = control.arc_path(k.arena, cx, cy, radius, 1.0)
    if path_error != ok { ret path_error }
    ret scene.push(b, scene.Command { FillPath: scene.FillPath { path: path, brush: paint.Brush { Solid: color } } })
}

fn ring(k: *const Tint, b: *scene.Builder, cx: f32, cy: f32, radius: f32, width: f32, color: paint.Color) -> err {
    let (path, path_error) = control.arc_path(k.arena, cx, cy, radius, 1.0)
    if path_error != ok { ret path_error }
    ret scene.push(b, scene.Command { StrokePath: scene.StrokePath { path: path, brush: paint.Brush { Solid: color }, stroke: paint.Stroke { width: width, cap: .Butt, join: .Round, miter_limit: 4.0 } } })
}

// v2 (D961, docs/ux/components/ColorPicker): the area is the hue at full
// saturation, white fading out left to right and black fading in top to bottom,
// in `radius-sm` corners, its thumb a 20 disc of the colour in a 2
// `surface-container-lowest` ring and a 1 `outline` ring; the hue strip is the
// hue circle and the opacity strip the colour from transparent to opaque over the
// 5px `outline-variant` and `surface-container-lowest` checkerboard, both pills,
// their thumbs the same rings hollow; a swatch is a disc of its colour (over the
// checkerboard when it is not opaque) with a 1px `on-surface` 16% hairline inside.
fn tint_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let k = mem.cast[*Tint](ctx)
    var save: scene.Command = .Save
    var restore: scene.Command = .Restore
    var corner = area.height * 0.5
    if k.kind == 0u8 { corner = 8.0 }
    if k.kind == 3u8 && area.width * 0.5 < corner { corner = area.width * 0.5 }
    if k.kind == 3u8 && k.layer > 0.0 { try disc(k, b, area.x + area.width * 0.5, area.y + area.height * 0.5, area.width * 0.5 + 4.0, control.with_alpha(k.ink, k.layer)) }
    try scene.push(b, save)
    try scene.push(b, scene.Command { Clip: scene.Clip { Rounded: widget.rounded(area, corner) } })
    let left = geometry.Point { x: area.x, y: area.y }
    let across = geometry.Point { x: area.x + area.width, y: area.y }
    if k.kind == 0u8 {
        try fill_rect(b, area, paint.Brush { Solid: hsv_color(k.hue, 1.0, 1.0, 1.0) })
        let (whites, whites_error) = two_stops(k.arena, paint.rgba(1.0, 1.0, 1.0, 1.0), paint.rgba(1.0, 1.0, 1.0, 0.0))
        if whites_error != ok { ret whites_error }
        try fill_rect(b, area, paint.Brush { Linear: paint.LinearGradient { start: left, end: across, stops: whites } })
        let (blacks, blacks_error) = two_stops(k.arena, paint.rgba(0.0, 0.0, 0.0, 0.0), paint.rgba(0.0, 0.0, 0.0, 1.0))
        if blacks_error != ok { ret blacks_error }
        try fill_rect(b, area, paint.Brush { Linear: paint.LinearGradient { start: left, end: geometry.Point { x: area.x, y: area.y + area.height }, stops: blacks } })
    }
    if k.kind == 1u8 {
        let (stops, stops_error) = mem.alloc[paint.Stop](k.arena, 7usize)
        if stops_error != ok { ret TooLarge }
        var i = 0usize
        while i < 7usize {
            stops[i] = paint.Stop { offset: f32(i) / 6.0, color: hsv_color(60.0 * f32(i % 6usize), 1.0, 1.0, 1.0) }
            i += 1usize
        }
        try fill_rect(b, area, paint.Brush { Linear: paint.LinearGradient { start: left, end: across, stops: stops[0usize..7usize] } })
    }
    if k.kind == 2u8 {
        try checker(b, area, k.light, k.dark)
        let (fade, fade_error) = two_stops(k.arena, control.with_alpha(k.color, 0.0), control.with_alpha(k.color, 1.0))
        if fade_error != ok { ret fade_error }
        try fill_rect(b, area, paint.Brush { Linear: paint.LinearGradient { start: left, end: across, stops: fade } })
    }
    if k.kind == 3u8 {
        if k.color.alpha < 1.0 { try checker(b, area, k.light, k.dark) }
        try fill_rect(b, area, paint.Brush { Solid: k.color })
    }
    try scene.push(b, restore)
    let cy = area.y + area.height * 0.5
    if k.kind == 3u8 {
        let mid = area.x + area.width * 0.5
        if k.chosen { try ring(k, b, mid, cy, area.width * 0.5 + 3.0, 2.0, k.ink) }
        ret ring(k, b, mid, cy, area.width * 0.5 - 0.5, 1.0, k.hairline)
    }
    if k.kind == 0u8 {
        let tx = area.x + k.saturation * area.width
        let ty = area.y + (1.0 - k.bright) * area.height
        try disc(k, b, tx, ty, 10.0 * k.thumb, k.outer)
        try disc(k, b, tx, ty, 10.0 * k.thumb - 1.0, k.inner)
        ret disc(k, b, tx, ty, 10.0 * k.thumb - 3.0, control.with_alpha(k.color, 1.0))
    }
    var share = k.hue / 360.0
    if k.kind == 2u8 { share = k.alpha }
    let tx = area.x + share * area.width
    try ring(k, b, tx, cy, 10.0 * k.thumb - 0.5, 1.0, k.outer)
    ret ring(k, b, tx, cy, 10.0 * k.thumb - 2.0, 2.0, k.inner)
}

// A press or a drag on the area sets saturation (across) and brightness (up); on
// a strip, the hue or the opacity (across); each reaches `change` as the colour.
fn tint_at(k: *const Tint, p: geometry.Point) -> err {
    let (area, has_area) = control.keyed_bounds(k.runtime, k.key)
    if !has_area || area.width <= 0.0 || area.height <= 0.0 { ret ok }
    var sx = (p.x - area.x) / area.width
    var sy = (p.y - area.y) / area.height
    if sx < 0.0 { sx = 0.0 }
    if sx > 1.0 { sx = 1.0 }
    if sy < 0.0 { sy = 0.0 }
    if sy > 1.0 { sy = 1.0 }
    var next = hsv_color(k.hue, sx, 1.0 - sy, k.alpha)
    if k.kind == 1u8 { next = hsv_color(sx * 360.0, k.saturation, k.bright, k.alpha) }
    if k.kind == 2u8 { next = control.with_alpha(k.color, sx) }
    ret widget.fire_change[paint.Color](k.change, next)
}

fn tint_gesture(ctx: *void, g: widget.Gesture) -> err {
    let k = mem.cast[*Tint](ctx)
    switch g {
    case .Tap as p:
        ret tint_at(k, p)
    case .DragMove as d:
        ret tint_at(k, d.position)
    default:
        ret ok
    }
}

// A swatch's press: its colour to `change`.
type Swatch = struct { color: paint.Color, change: widget.Change[paint.Color] }

fn swatch_fire(ctx: *void) -> err {
    let s = mem.cast[*Swatch](ctx)
    ret widget.fire_change[paint.Color](s.change, s.color)
}

fn same_color(x: paint.Color, y: paint.Color) -> bool {
    ret channel_byte(x.red) == channel_byte(y.red) && channel_byte(x.green) == channel_byte(y.green) && channel_byte(x.blue) == channel_byte(y.blue) && channel_byte(x.alpha) == channel_byte(y.alpha)
}

// A painted tint `w` x `h`: a Custom node over `tints[at]`, a slider region keyed
// `key` in the tree named `label` with `value` when it takes the pointer.
// (D1232, docs/ux/components/ColorPicker) One keyboard step of a tinted region:
// saturation and brightness moved (the spectrum), the hue moved in degrees, or the
// opacity moved; `to` sets the moved part outright (Home and End) when `set`.
type TintStep = struct { tint: *Tint, ds: f32, dv: f32, dh: f32, da: f32, set: bool, to: f32 }

fn tint_step_fire(ctx: *void) -> err {
    let st = mem.cast[*TintStep](ctx)
    let k = st.tint
    var saturation = k.saturation + st.ds
    var bright = k.bright + st.dv
    var hue = k.hue + st.dh
    var alpha = k.alpha + st.da
    if st.set && k.kind == 1u8 { hue = st.to }
    if st.set && k.kind == 2u8 { alpha = st.to }
    if saturation < 0.0 { saturation = 0.0 }
    if saturation > 1.0 { saturation = 1.0 }
    if bright < 0.0 { bright = 0.0 }
    if bright > 1.0 { bright = 1.0 }
    if hue < 0.0 { hue = 0.0 }
    if hue > 359.0 { hue = 359.0 }
    if alpha < 0.0 { alpha = 0.0 }
    if alpha > 1.0 { alpha = 1.0 }
    var next = hsv_color(hue, saturation, bright, k.alpha)
    if k.kind == 2u8 { next = control.with_alpha(k.color, alpha) }
    ret widget.fire_change[paint.Color](k.change, next)
}

fn tint_keys(a: *mem.Arena, tint: *Tint, held: []widget.Node) -> (widget.Node, err) {
    let (steps, steps_error) = mem.alloc[TintStep](a, 8usize)
    if steps_error != ok { ret (zero, TooLarge) }
    let (keys, keys_error) = mem.alloc[widget.Shortcut](a, 8usize)
    if keys_error != ok { ret (zero, TooLarge) }
    var shifted: input.Modifiers = zero
    shifted.shift = true
    var codes: [8]u32 = zero
    var mods: [8]input.Modifiers = zero
    var i = 0usize
    while i < 8usize {
        steps[i] = TintStep { tint: tint, ds: 0.0, dv: 0.0, dh: 0.0, da: 0.0, set: false, to: 0.0 }
        i += 1usize
    }
    if tint.kind == 0u8 {
        // Left/Right saturation, Up/Down brightness, 1% or 10% with Shift.
        codes[0usize] = 37u32
        codes[1usize] = 39u32
        codes[2usize] = 38u32
        codes[3usize] = 40u32
        steps[0usize].ds = -0.01
        steps[1usize].ds = 0.01
        steps[2usize].dv = 0.01
        steps[3usize].dv = -0.01
        i = 0usize
        while i < 4usize {
            codes[4usize + i] = codes[i]
            mods[4usize + i] = shifted
            steps[4usize + i].ds = steps[i].ds * 10.0
            steps[4usize + i].dv = steps[i].dv * 10.0
            i += 1usize
        }
    } else {
        // A strip: arrows by one unit, Page Up/Down by ten, Home and End to the ends.
        var unit: f32 = 1.0
        var last: f32 = 359.0
        if tint.kind == 2u8 {
            unit = 0.01
            last = 1.0
        }
        codes[0usize] = 37u32
        codes[1usize] = 40u32
        codes[2usize] = 39u32
        codes[3usize] = 38u32
        codes[4usize] = 34u32
        codes[5usize] = 33u32
        codes[6usize] = 36u32
        codes[7usize] = 35u32
        var deltas: [6]f32 = zero
        deltas[0usize] = 0.0 - unit
        deltas[1usize] = 0.0 - unit
        deltas[2usize] = unit
        deltas[3usize] = unit
        deltas[4usize] = 0.0 - unit * 10.0
        deltas[5usize] = unit * 10.0
        i = 0usize
        while i < 6usize {
            if tint.kind == 1u8 { steps[i].dh = deltas[i] } else { steps[i].da = deltas[i] }
            i += 1usize
        }
        steps[6usize].set = true
        steps[7usize].set = true
        steps[7usize].to = last
    }
    i = 0usize
    while i < 8usize {
        keys[i] = widget.Shortcut { key: codes[i], modifiers: mods[i], action: widget.Submit { ctx: mem.cast[*void](&steps[i]), invoke: tint_step_fire } }
        i += 1usize
    }
    ret (widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: keys[0usize..8usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), held), ok)
}

fn tinted(a: *mem.Arena, key: widget.Key, tint: *Tint, w: f32, h: f32, label: str, value: str) -> (widget.Node, err) {
    var none: []const widget.Node = zero
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](tint), measure: control.mark_measure, paint: tint_paint, state: widget.bytes_of[Tint](tint) } }, style: control.sized_style(w, h), children: none }
    let (hit, hit_error) = mem.alloc[widget.Node](a, 1usize)
    if hit_error != ok { ret (zero, TooLarge) }
    hit[0usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](tint), invoke: tint_gesture }, gestures: 1u8 | 2u8 | 4u8, enabled: true, focusable: true }, control.sized_style(w, h), body[0usize..1usize])
    let (keyed, keyed_error) = tint_keys(a, tint, hit[0usize..1usize])
    if keyed_error != ok { ret (zero, keyed_error) }
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = keyed
    var sem: widget.Semantics = zero
    sem.role = 15u8
    sem.label = label
    sem.value = value
    sem.actions = accessibility.ACTION_SET_VALUE
    ret (widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

fn percent_text(a: *mem.Arena, share: f32, suffix: str) -> str {
    let (out, out_error) = mem.alloc[u8](a, 32usize)
    if out_error != ok { ret "" }
    var n = control.write_i64(out, i64(share + 0.5))
    n += control.copy_text(out[n..32usize], suffix)
    ret out[0usize..n]
}

// A colour field (D961): the trigger (keyed `key`) showing the colour as a 20
// swatch and its hex, firing `toggle`; open, the panel (the overlay `key + 1`,
// the panel box `key + 7`) holds the saturation and brightness area (`key + 2`),
// the hue strip (`key + 3`), with `with_alpha` the opacity strip (`key + 4`), the
// hex field (`key + 5`) over the caller's `hex` text reaching `typed` (the caller
// parses it with `read_hex`), the opacity readout (`key + 6`) and the caller's
// `swatches` under "Theme" (keyed `key + 8 + index`), a transparent one standing
// for No colour; every move reaches `change` with the whole colour.
// v2 (D961, docs/ux/components/ColorPicker, swatches and spectrum): the trigger
// is the read-only field's box 40 tall (56 on touch) with the 20 swatch leading;
// the panel is a popover 4 below it on `surface-container-high`, `radius-md` 12,
// elevation 3, `width` wide (296 in the spec) with 16 padding and 16 between
// blocks; the area 150 tall (200 on touch) and full width, the strips 12 tall (16
// on touch); the channel fields 32 tall (48 on touch), 8 apart; the section label
// in `label-medium` `on-surface-variant`; the swatches 32 (40 on touch) in 40
// cells, so 8 apart, the chosen one in a 2px `on-surface` ring 2 outside it.
// (D1274) `color_field_with` adds the Recent swatches.
// (D1322) `color_field_format` adds the Hex / RGB / HSL select (`write_color`,
// `read_color`).
// (D1323) A grey keeps the last chromatic colour's hue (`HueMemo`), black its
// saturation too.
// (D1338) Thumbs are 28 on touch and grow to 24 hovered.
// (D1339) `color_field_typed` makes the opacity readout a field.
// (D1343) On touch a Swatches / Spectrum switch shows one part at a time.
// (D1355) On touch the panel is a bottom sheet.
// ponytail: no host panel ("More colours...").
fn color_field(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, value: paint.Color, with_alpha: bool, change: widget.Change[paint.Color], open: bool, toggle: *const widget.Submit, swatches: []const paint.Color, hex: []u8, hex_len: usize, typed: widget.Change[str], width: f32) -> (widget.Node, err) {
    var no_recent: []const paint.Color = zero
    let (made, made_error) = color_field_with(a, key, t, label, value, with_alpha, change, open, toggle, swatches, no_recent, hex, hex_len, typed, width)
    ret (made, made_error)
}

// (D1274, docs/ux/components/ColorPicker, recent) `color_field` with the caller's
// `recent` colours (newest first, at most 8 shown) as a second swatch section,
// "Recent", after "Theme", keyed on from the theme swatches
// (`key + 8 + swatches.len + index`); the caller adds each committed colour.
fn color_field_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, value: paint.Color, with_alpha: bool, change: widget.Change[paint.Color], open: bool, toggle: *const widget.Submit, swatches: []const paint.Color, recent_colors: []const paint.Color, hex: []u8, hex_len: usize, typed: widget.Change[str], width: f32) -> (widget.Node, err) {
    var no_format: widget.Change[ColorFormat] = zero
    let (made, made_error) = color_field_format(a, key, t, label, value, with_alpha, change, open, toggle, swatches, recent_colors, hex, hex_len, typed, width, .Hex, no_format)
    ret (made, made_error)
}

// (D1322, docs/ux/components/ColorPicker, channel row) `color_field_with` whose
// channel text is in `format`: with `pick_format` set, a Hex / RGB / HSL
// segmented select (keyed `key + 4096`, its segments after)
// stands over the channel row, a segment reporting its format; the field (named
// by the format) holds the caller's text, which the caller writes with
// `write_color` and reads with `read_color`.
fn color_field_format(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, value: paint.Color, with_alpha: bool, change: widget.Change[paint.Color], open: bool, toggle: *const widget.Submit, swatches: []const paint.Color, recent_colors: []const paint.Color, hex: []u8, hex_len: usize, typed: widget.Change[str], width: f32, format: ColorFormat, pick_format: widget.Change[ColorFormat]) -> (widget.Node, err) {
    var no_text: []u8 = zero
    var no_typed: widget.Change[str] = zero
    let (made, made_error) = color_field_typed(a, key, t, label, value, with_alpha, change, open, toggle, swatches, recent_colors, hex, hex_len, typed, width, format, pick_format, no_text, 0usize, no_typed)
    ret (made, made_error)
}

// (D1339) `color_field_format` whose opacity readout is typed: with `alpha_text`
// the readout (keyed `key + 6`) is a field over the caller's text ending in "%",
// told through `typed_alpha`; the caller reads it with `read_percent`.
fn color_field_typed(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, value: paint.Color, with_alpha: bool, change: widget.Change[paint.Color], open: bool, toggle: *const widget.Submit, swatches: []const paint.Color, recent_colors: []const paint.Color, hex: []u8, hex_len: usize, typed: widget.Change[str], width: f32, format: ColorFormat, pick_format: widget.Change[ColorFormat], alpha_text: []u8, alpha_len: usize, typed_alpha: widget.Change[str]) -> (widget.Node, err) {
    if swatches.len > 64usize { ret (zero, TooLarge) }
    var recent = recent_colors
    if recent.len > 8usize { recent = recent_colors[0usize..8usize] }
    let spots = swatches.len + recent.len
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    let (raw_hue, raw_saturation, bright) = hsv_of(value)
    // (D1323) A grey keeps the last hue, and black the last saturation too.
    var hue = raw_hue
    var saturation = raw_saturation
    let (memo, has_memo) = hue_memo(t, key)
    if has_memo {
        if raw_saturation > 0.0 && bright > 0.0 {
            memo.hue = raw_hue
            memo.saturation = raw_saturation
            memo.set = true
        } else if memo.set {
            hue = memo.hue
            if bright <= 0.0 { saturation = memo.saturation }
        }
    }
    let light = style.color(t.tokens, .SurfaceContainerLowest)
    let dark = style.color(t.tokens, .OutlineVariant)
    let ink = style.color(t.tokens, .OnSurface)
    let (tints, tints_error) = mem.alloc[Tint](a, 4usize + spots)
    if tints_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < 4usize + spots {
        tints[i] = Tint { runtime: t.runtime, key: key + 2u64 + u64(i), kind: u8(i), hue: hue, saturation: saturation, bright: bright, alpha: value.alpha, color: value, light: light, dark: dark, outer: style.color(t.tokens, .Outline), inner: light, ink: ink, hairline: control.with_alpha(ink, 0.16), chosen: false, layer: 0.0, change: change, arena: a, thumb: 1.0 }
        // (D1338) 28 thumbs on touch; with a pointer, 24 while hovered.
        if i < 3usize {
            if touch {
                tints[i].thumb = 1.4
            } else if control.control_state(t, tints[i].key, true, false).hovered {
                tints[i].thumb = 1.2
            }
        }
        if i >= 3usize {
            tints[i].kind = 3u8
            tints[i].key = 0u64
        }
        i += 1usize
    }
    // (D1444, docs/ux/components/ColorPicker, motion) A keyboard step moves the
    // thumbs over `duration-short-3` on `ease-standard` (kept on each spectrum or
    // strip); a drag and reduced motion move them at once.
    tints[0usize].saturation = thumb_eased(t, key, 1048603u64, tints[0usize].key, saturation)
    tints[0usize].bright = thumb_eased(t, key, 1048604u64, tints[0usize].key, bright)
    tints[1usize].hue = thumb_eased(t, key, 1048605u64, tints[1usize].key, hue)
    tints[2usize].alpha = thumb_eased(t, key, 1048606u64, tints[2usize].key, value.alpha)
    // The trigger: the value's swatch and hex.
    let (shown, shown_error) = mem.alloc[u8](a, 9usize)
    if shown_error != ok { ret (zero, TooLarge) }
    let shown_len = write_hex(shown, value)
    let swatch_size: f32 = 20.0
    var none: []const widget.Node = zero
    let (leads, leads_error) = mem.alloc[widget.Node](a, 1usize)
    if leads_error != ok { ret (zero, TooLarge) }
    leads[0usize] = widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&tints[3usize]), measure: control.mark_measure, paint: tint_paint, state: widget.bytes_of[Tint](&tints[3usize]) } }, style: control.sized_style(swatch_size, swatch_size), children: none }
    let field_h: f32 = control.if_else(touch, t.tokens.sizes.control_xl, t.tokens.sizes.control_md)
    let (head, head_error) = control.led_head(a, key, t, label, shown[0usize..shown_len], true, open, toggle, field_h, .ChevronDown, .ChevronUp, true, leads[0usize..1usize])
    if head_error != ok { ret (zero, head_error) }
    var count = 1usize
    if open { count = 2usize }
    let (parts, parts_error) = mem.alloc[widget.Node](a, count)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = head
    if open {
        let inner = control.max_zero(width - 32.0)
        let (blocks, blocks_error) = mem.alloc[widget.Node](a, 10usize)
        if blocks_error != ok { ret (zero, TooLarge) }
        var used = 0usize
        let area_h: f32 = control.if_else(touch, 200.0, 150.0)
        let strip_h: f32 = control.if_else(touch, 16.0, 12.0)
        let (spectrum, spectrum_error) = tinted(a, key + 2u64, &tints[0usize], inner, area_h, "Saturation and brightness", percent_text(a, saturation * 100.0, "%"))
        if spectrum_error != ok { ret (zero, spectrum_error) }
        blocks[used] = spectrum
        used += 1usize
        let (hues, hues_error) = tinted(a, key + 3u64, &tints[1usize], inner, strip_h, "Hue", percent_text(a, hue, " degrees"))
        if hues_error != ok { ret (zero, hues_error) }
        blocks[used] = hues
        used += 1usize
        if with_alpha {
            let (fades, fades_error) = tinted(a, key + 4u64, &tints[2usize], inner, strip_h, "Opacity", percent_text(a, value.alpha * 100.0, "%"))
            if fades_error != ok { ret (zero, fades_error) }
            blocks[used] = fades
            used += 1usize
        }
        // (D1322) The format select over the channel row.
        if widget.change_set[ColorFormat](pick_format.invoke) {
            let (format_labels, format_labels_error) = mem.alloc[str](a, 3usize)
            let (format_picks, format_picks_error) = mem.alloc[FormatPick](a, 3usize)
            let (format_presses, format_presses_error) = mem.alloc[widget.Submit](a, 3usize)
            if format_labels_error != ok || format_picks_error != ok || format_presses_error != ok { ret (zero, TooLarge) }
            format_labels[0usize] = "Hex"
            format_labels[1usize] = "RGB"
            format_labels[2usize] = "HSL"
            format_picks[0usize] = FormatPick { format: .Hex, pick: pick_format }
            format_picks[1usize] = FormatPick { format: .Rgb, pick: pick_format }
            format_picks[2usize] = FormatPick { format: .Hsl, pick: pick_format }
            var fp = 0usize
            while fp < 3usize {
                format_presses[fp] = widget.Submit { ctx: mem.cast[*void](&format_picks[fp]), invoke: format_pick_fire }
                fp += 1usize
            }
            var chosen_format = 0usize
            if format == .Rgb { chosen_format = 1usize }
            if format == .Hsl { chosen_format = 2usize }
            let (formats, formats_error) = control.segmented_control(a, key + 4096u64, t, "Format", format_labels[0usize..3usize], chosen_format, format_presses[0usize..3usize], true)
            if formats_error != ok { ret (zero, formats_error) }
            blocks[used] = formats
            used += 1usize
        }
        // The channel row: the hex field and, with alpha, the opacity readout.
        let channel_h: f32 = control.if_else(touch, t.tokens.sizes.control_lg, t.tokens.sizes.control_sm)
        var readout_w: f32 = 0.0
        if with_alpha { readout_w = 72.0 }
        var field = control.field_options()
        field.width = inner - readout_w - control.if_else(with_alpha, 8.0, 0.0)
        field.height = channel_h
        // Unlabelled, so no notch cuts the 32 field; the group carries the name.
        let (hexed, hexed_error) = control.text_field(a, key + 5u64, t, "", hex, hex_len, typed, zero, field)
        if hexed_error != ok { ret (zero, hexed_error) }
        let (channel_row, channel_error) = mem.alloc[widget.Node](a, 4usize)
        if channel_error != ok { ret (zero, TooLarge) }
        channel_row[3usize] = hexed
        var hex_sem: widget.Semantics = zero
        hex_sem.role = 2u8
        hex_sem.label = "Hex"
        if format == .Rgb { hex_sem.label = "RGB" }
        if format == .Hsl { hex_sem.label = "HSL" }
        channel_row[0usize] = widget.semantics(0u64, hex_sem, style.defaults(), channel_row[3usize..4usize])
        var channel_count = 1usize
        if with_alpha && alpha_text.len > 0usize {
            // (D1339) The typed opacity.
            var alpha_field = control.field_options()
            alpha_field.width = readout_w
            alpha_field.height = channel_h
            alpha_field.suffix = "%"
            var no_submit: widget.Submit = zero
            let (alpha_node, alpha_error) = control.text_field(a, key + 6u64, t, "", alpha_text, alpha_len, typed_alpha, no_submit, alpha_field)
            if alpha_error != ok { ret (zero, alpha_error) }
            var alpha_sem: widget.Semantics = zero
            alpha_sem.role = 2u8
            alpha_sem.label = "Opacity"
            channel_row[2usize] = alpha_node
            channel_row[1usize] = widget.semantics(0u64, alpha_sem, style.defaults(), channel_row[2usize..3usize])
            channel_count = 2usize
        } else if with_alpha {
            var words = control.text_options()
            words.role = .BodyMedium
            words.wrap = .None
            let (amount, amount_error) = control.colored_text(a, 0u64, percent_text(a, value.alpha * 100.0, "%"), t, words, ink)
            if amount_error != ok { ret (zero, amount_error) }
            channel_row[2usize] = amount
            var readout = control.sized_style(readout_w, channel_h)
            readout.radius = t.tokens.radii.xs
            readout.border = style.Border { width: t.tokens.sizes.divider, color: style.color(t.tokens, .Outline) }
            channel_row[1usize] = widget.aligned(key + 6u64, .Center, .Center, readout, channel_row[2usize..3usize])
            channel_count = 2usize
        }
        blocks[used] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, style.defaults(), channel_row[0usize..channel_count])
        used += 1usize
        // (D1343) Where the spectrum's blocks end and the swatches' begin.
        let spectrum_end = used
        var section_at = 0usize
        while section_at < 2usize {
            var list = swatches
            var first = 0usize
            var title = "Theme"
            if section_at == 1usize {
                list = recent
                first = swatches.len
                title = "Recent"
            }
            section_at += 1usize
            if list.len == 0usize { continue }
            let (swatch_picks, swatch_picks_error) = mem.alloc[Swatch](a, list.len)
            if swatch_picks_error != ok { ret (zero, TooLarge) }
            let (submits, submits_error) = mem.alloc[widget.Submit](a, list.len)
            if submits_error != ok { ret (zero, TooLarge) }
            let (cells, cells_error) = mem.alloc[widget.Node](a, 2usize * list.len)
            if cells_error != ok { ret (zero, TooLarge) }
            let dot: f32 = control.if_else(touch, 40.0, 32.0)
            var j = 0usize
            while j < list.len {
                let tint = &tints[4usize + first + j]
                let swatch_key = key + 8u64 + u64(first + j)
                let chosen = same_color(list[j], value)
                tint.color = list[j]
                tint.chosen = chosen
                tint.layer = control.state_opacity(t, control.control_state(t, swatch_key, true, chosen))
                swatch_picks[j] = Swatch { color: list[j], change: change }
                submits[j] = widget.Submit { ctx: mem.cast[*void](&swatch_picks[j]), invoke: swatch_fire }
                cells[list.len + j] = widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](tint), measure: control.mark_measure, paint: tint_paint, state: widget.bytes_of[Tint](tint) } }, style: control.sized_style(dot, dot), children: none }
                var cell_style = control.sized_style(dot, dot)
                cell_style.radius = dot * 0.5
                let (pressed_cell, pressed_error) = mem.alloc[widget.Node](a, 1usize)
                if pressed_error != ok { ret (zero, TooLarge) }
                pressed_cell[0usize] = widget.region(swatch_key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&submits[j]), invoke: control.press_tap }, gestures: 1u8 | 4u8, enabled: true, focusable: true }, cell_style, cells[list.len + j..list.len + j + 1usize])
                var entry: widget.Semantics = zero
                entry.role = 5u8
                let (named, named_error) = mem.alloc[u8](a, 9usize)
                if named_error != ok { ret (zero, TooLarge) }
                entry.label = named[0usize..write_hex(named, list[j])]
                if list[j].alpha <= 0.0 { entry.label = "No colour" }
                entry.actions = accessibility.ACTION_PRESS
                if chosen { entry.states = accessibility.STATE_CHECKED }
                cells[j] = widget.semantics(0u64, entry, style.defaults(), pressed_cell[0usize..1usize])
                j += 1usize
            }
            var section = control.text_options()
            section.role = .LabelMedium
            section.wrap = .None
            let (theme_label, theme_label_error) = control.colored_text(a, 0u64, title, t, section, style.color(t.tokens, .OnSurfaceVariant))
            if theme_label_error != ok { ret (zero, theme_label_error) }
            let (group, group_error) = mem.alloc[widget.Node](a, 3usize)
            if group_error != ok { ret (zero, TooLarge) }
            var flow = style.defaults()
            flow.width = style.Length { Px: inner }
            group[0usize] = theme_label
            group[2usize] = widget.wrap(0u64, ui_layout.Wrap { axis: .Horizontal, main_gap: 8.0, cross_gap: control.if_else(touch, 16.0, 8.0) }, flow, cells[0usize..list.len])
            var radio: widget.Semantics = zero
            radio.role = 2u8
            radio.label = title
            group[1usize] = widget.semantics(0u64, radio, style.defaults(), group[2usize..3usize])
            blocks[used] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 8.0 }, style.defaults(), group[0usize..2usize])
            used += 1usize
        }
        var raised = control.surface_options(t)
        raised.background = .SurfaceContainerHigh
        raised.radius = t.tokens.radii.md
        raised.elevation = 3u8
        raised.padding = 16.0
        var raised_style = control.surface_style(t, raised)
        // (D1355) On touch the sheet is the surface; the panel only lays out.
        if touch { raised_style = style.defaults() }
        raised_style.width = style.Length { Px: width }
        raised_style.overflow = .Visible
        let (panel_body, panel_error) = mem.alloc[widget.Node](a, 1usize)
        if panel_error != ok { ret (zero, TooLarge) }
        var shown_blocks = blocks[0usize..used]
        if touch {
            // (D1343, docs/ux/components/ColorPicker, touch) A Swatches / Spectrum
            // segmented switch (keyed `key + 4200`, the swatches first) shows one
            // part at a time, the choice kept on the field.
            let (mode_cell, has_mode_cell) = color_mode(t, key)
            let spectrum_shown = has_mode_cell && mode_cell.spectrum
            let (mode_labels, mode_labels_error) = mem.alloc[str](a, 2usize)
            let (mode_picks, mode_picks_error) = mem.alloc[ColorModePick](a, 2usize)
            let (mode_presses, mode_presses_error) = mem.alloc[widget.Submit](a, 2usize)
            let (moded, moded_error) = mem.alloc[widget.Node](a, used + 1usize)
            if mode_labels_error != ok || mode_picks_error != ok || mode_presses_error != ok || moded_error != ok { ret (zero, TooLarge) }
            mode_labels[0usize] = "Swatches"
            mode_labels[1usize] = "Spectrum"
            var chosen_mode = 0usize
            if spectrum_shown { chosen_mode = 1usize }
            if has_mode_cell {
                mode_picks[0usize] = ColorModePick { runtime: t.runtime, cell: mode_cell, spectrum: false }
                mode_picks[1usize] = ColorModePick { runtime: t.runtime, cell: mode_cell, spectrum: true }
                mode_presses[0usize] = widget.Submit { ctx: mem.cast[*void](&mode_picks[0usize]), invoke: color_mode_fire }
                mode_presses[1usize] = widget.Submit { ctx: mem.cast[*void](&mode_picks[1usize]), invoke: color_mode_fire }
            }
            let (switch_node, switch_error) = control.segmented_control(a, key + 4200u64, t, "Colour mode", mode_labels[0usize..2usize], chosen_mode, mode_presses[0usize..2usize], true)
            if switch_error != ok { ret (zero, switch_error) }
            moded[0usize] = switch_node
            var m = 1usize
            var b = 0usize
            if !spectrum_shown { b = spectrum_end }
            var b_end = used
            if spectrum_shown { b_end = spectrum_end }
            while b < b_end {
                moded[m] = blocks[b]
                m += 1usize
                b += 1usize
            }
            shown_blocks = moded[0usize..m]
        }
        panel_body[0usize] = widget.flex(key + 7u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 16.0 }, raised_style, shown_blocks)
        if touch {
            // (D1355, docs/ux/components/ColorPicker, touch) The panel is a modal
            // bottom sheet (keyed `key + 1048600`, clear of the panel's keys) as tall
            // as its content, titled by the label.
            let (sheeted, sheeted_error) = bottom_sheet(a, key + 1048600u64, t, label, panel_body[0usize], true, toggle, 0.0)
            if sheeted_error != ok { ret (zero, sheeted_error) }
            parts[1usize] = sheeted
        } else {
            let (made, made_error) = dismissable(a, key + 1u64, key, .Below, label, panel_body[0usize], toggle, 4.0)
            if made_error != ok { ret (zero, made_error) }
            parts[1usize] = made
        }
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..count])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    sem.value = shown[0usize..shown_len]
    if open { sem.states = accessibility.STATE_EXPANDED }
    ret (widget.semantics(0u64, sem, style.defaults(), column[0usize..1usize]), ok)
}

// (D1547, docs/ux/components/Canvas, interactive) A point of an interactive
// canvas: where it stands in the paint area, its series, and what it says
// ("Thursday", "build 66 s, target 53 s").
type CanvasPoint = struct { x: f32, y: f32, series: usize, name: str, value: str }

// (D1547) A canvas key's move: the point it goes to, told to `focus`.
type CanvasStep = struct { index: usize, change: widget.Change[usize] }

fn canvas_step_fire(ctx: *void) -> err {
    let c = mem.cast[*CanvasStep](ctx)
    ret widget.fire_change[usize](c.change, c.index)
}

// (D1547) A tap or hover on an interactive canvas inspects the nearest point
// within 48 (in the paint area's space: the canvas keyed `key` less its
// `pad`); leaving it inspects none (`points.len`).
type CanvasTouch = struct { runtime: *widget.Runtime, key: widget.Key, pad: f32, points: []const CanvasPoint, focus: widget.Change[usize] }

fn canvas_touch(ctx: *void, g: widget.Gesture) -> err {
    let c = mem.cast[*CanvasTouch](ctx)
    var at: geometry.Point = zero
    switch g {
    case .Tap as tapped:
        at = tapped
    case .Hover as hovered:
        at = hovered
    case .HoverEnd:
        ret widget.fire_change[usize](c.focus, c.points.len)
    default:
        ret ok
    }
    let (area, has_area) = widget.bounds_for_key(c.runtime, c.key)
    if !has_area { ret ok }
    let x = at.x - area.x - c.pad
    let y = at.y - area.y - c.pad
    var best = c.points.len
    var best_d: f32 = 48.0 * 48.0
    var i = 0usize
    while i < c.points.len {
        let dx = c.points[i].x - x
        let dy = c.points[i].y - y
        let d = dx * dx + dy * dy
        if d <= best_d {
            best = i
            best_d = d
        }
        i += 1usize
    }
    if best == c.points.len { ret ok }
    ret widget.fire_change[usize](c.focus, best)
}

// (D1547) The point a key moves to from `at`: along its series by `step` (-1,
// +1) in index order, or to the neighbouring series' point nearest in x
// (`across`); `at` itself when there is none, and the first with none focused.
fn canvas_next(points: []const CanvasPoint, at: usize, step: i32, across: bool) -> usize {
    if at >= points.len { ret 0usize }
    let here = points[at]
    var best = at
    var best_d: f32 = 1.0e30
    var i = 0usize
    while i < points.len {
        let p = points[i]
        var wanted = false
        var d: f32 = 0.0
        if across {
            wanted = (step < 0i32 && p.series + 1usize == here.series) || (step > 0i32 && p.series == here.series + 1usize)
            d = p.x - here.x
            if d < 0.0 { d = -d }
        } else {
            wanted = p.series == here.series && ((step < 0i32 && i < at) || (step > 0i32 && i > at))
            if i < at { d = f32(at - i) } else { d = f32(i - at) }
        }
        if wanted && d < best_d {
            best = i
            best_d = d
        }
        i += 1usize
    }
    ret best
}

// (D1547) The key code of a canvas move: Left, Right, Up, Down, Home, End.
fn canvas_code(k: usize) -> u32 {
    if k == 0usize { ret 37u32 }
    if k == 1usize { ret 39u32 }
    if k == 2usize { ret 38u32 }
    if k == 3usize { ret 40u32 }
    if k == 4usize { ret 36u32 }
    ret 35u32
}

// (D1547, docs/ux/components/Canvas, interactive) `control.framed_canvas`
// (keyed `key + 1`) taking input: a focusable region (keyed `key`) in a group
// named by the options' label. Left and Right move `focused` along its series,
// Up and Down to the neighbouring series' nearest point, Home and End to the
// first and last point, each told to `focus`; Enter tells `open` the focused
// point and Escape leaves it (`focus` hears `points.len`). A tap or hover
// inspects the nearest point within 48. Each point is a list item in the tree
// named "NAME, VALUE" (keyed `key + 16 + index`), selected while focused. The
// focused point stands under a 1px `on-surface-variant` cursor line with its
// marker, a 5 radius `primary` dot in a 2px ring of the frame's colour (keyed
// `key + 8`), and its rich tooltip (keyed `key + 12`): the name over the value.
// ponytail: the cursor line is solid, not dashed 2/3; markers keep one shape and
// colour whatever the series; no loading, empty or error content or legend; the
// hover shows at once rather than after `duration-short-2`.
fn interactive_canvas(a: *mem.Arena, key: widget.Key, t: *const control.Theme, custom: widget.Custom, options: control.CanvasOptions, points: []const CanvasPoint, focused: usize, focus: widget.Change[usize], open: widget.Change[usize]) -> (widget.Node, err) {
    if points.len > 256usize { ret (zero, TooLarge) }
    let (framed, framed_error) = control.framed_canvas(a, key + 1u64, t, custom, options)
    if framed_error != ok { ret (zero, framed_error) }
    let width = control.max_of(options.width, 48.0)
    let height = control.max_of(options.height, 48.0)
    let pad = options.padding
    let (layers, layers_error) = mem.alloc[widget.Node](a, points.len + 4usize)
    let (held, held_error) = mem.alloc[widget.Node](a, 2usize * points.len + 8usize)
    if layers_error != ok || held_error != ok { ret (zero, TooLarge) }
    layers[0usize] = framed
    var n = 1usize
    // The points as the reader's elements, each a 10 square over its place.
    var i = 0usize
    while i < points.len {
        let (said, said_error) = mem.alloc[u8](a, points[i].name.len + points[i].value.len + 2usize)
        if said_error != ok { ret (zero, TooLarge) }
        var m = control.copy_text(said, points[i].name)
        if points[i].value.len > 0usize {
            m += control.copy_text(said[m..said.len], ", ")
            m += control.copy_text(said[m..said.len], points[i].value)
        }
        var item: widget.Semantics = zero
        item.role = 11u8
        item.label = said[0usize..m]
        if i == focused { item.states = accessibility.STATE_SELECTED }
        held[2usize * i] = widget.box(0u64, control.sized_style(10.0, 10.0), zero)
        held[2usize * i + 1usize] = widget.semantics(key + 16u64 + u64(i), item, style.defaults(), held[2usize * i..2usize * i + 1usize])
        layers[n] = widget.positioned(0u64, pad + points[i].x - 5.0, pad + points[i].y - 5.0, style.defaults(), held[2usize * i + 1usize..2usize * i + 2usize])
        n += 1usize
        i += 1usize
    }
    let extra = 2usize * points.len
    if focused < points.len {
        let p = points[focused]
        var cursor = control.sized_style(1.0, control.max_zero(height - 2.0 * pad))
        cursor.background = paint.Brush { Solid: style.color(t.tokens, .OnSurfaceVariant) }
        held[extra] = widget.box(0u64, cursor, zero)
        layers[n] = widget.positioned(0u64, pad + p.x, pad, style.defaults(), held[extra..extra + 1usize])
        n += 1usize
        var dot = control.sized_style(14.0, 14.0)
        dot.radius = 7.0
        dot.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
        dot.border = style.Border { width: 2.0, color: style.color(t.tokens, .SurfaceContainerLowest) }
        held[extra + 1usize] = widget.box(key + 8u64, dot, zero)
        layers[n] = widget.positioned(0u64, pad + p.x - 7.0, pad + p.y - 7.0, style.defaults(), held[extra + 1usize..extra + 2usize])
        n += 1usize
        var no_actions: []const MenuItem = zero
        let (tip, tip_error) = rich_tooltip(a, key + 12u64, t, key + 8u64, p.name, p.value, no_actions, true)
        if tip_error != ok { ret (zero, tip_error) }
        layers[n] = tip
        n += 1usize
    }
    held[extra + 2usize] = widget.stack(0u64, control.sized_style(width, height), layers[0usize..n])
    // The keys.
    let (steps, steps_error) = mem.alloc[CanvasStep](a, 8usize)
    let (presses, presses_error) = mem.alloc[widget.Submit](a, 8usize)
    let (bound, bound_error) = mem.alloc[widget.Shortcut](a, 8usize)
    let (touches, touches_error) = mem.alloc[CanvasTouch](a, 1usize)
    if steps_error != ok || presses_error != ok || bound_error != ok || touches_error != ok { ret (zero, TooLarge) }
    var last = 0usize
    if points.len > 0usize { last = points.len - 1usize }
    steps[0usize] = CanvasStep { index: canvas_next(points, focused, -1i32, false), change: focus }
    steps[1usize] = CanvasStep { index: canvas_next(points, focused, 1i32, false), change: focus }
    steps[2usize] = CanvasStep { index: canvas_next(points, focused, -1i32, true), change: focus }
    steps[3usize] = CanvasStep { index: canvas_next(points, focused, 1i32, true), change: focus }
    steps[4usize] = CanvasStep { index: 0usize, change: focus }
    steps[5usize] = CanvasStep { index: last, change: focus }
    steps[6usize] = CanvasStep { index: points.len, change: focus }
    steps[7usize] = CanvasStep { index: focused, change: open }
    var k = 0usize
    while k < 8usize {
        presses[k] = widget.Submit { ctx: mem.cast[*void](&steps[k]), invoke: canvas_step_fire }
        k += 1usize
    }
    var count = 0usize
    if points.len > 0usize {
        k = 0usize
        while k < 6usize {
            bound[k] = widget.Shortcut { key: canvas_code(k), modifiers: zero, action: presses[k] }
            k += 1usize
        }
        count = 6usize
    }
    if focused < points.len {
        bound[count] = widget.Shortcut { key: 13u32, modifiers: zero, action: presses[7usize] }
        bound[count + 1usize] = widget.Shortcut { key: 27u32, modifiers: zero, action: presses[6usize] }
        count += 2usize
    }
    touches[0usize] = CanvasTouch { runtime: t.runtime, key: key, pad: pad, points: points, focus: focus }
    held[extra + 3usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&touches[0usize]), invoke: canvas_touch }, gestures: 5u8, enabled: options.enabled, focusable: options.enabled }, style.defaults(), held[extra + 2usize..extra + 3usize])
    held[extra + 4usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: bound[0usize..count], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), held[extra + 3usize..extra + 4usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = options.label
    if !options.enabled { sem.states = accessibility.STATE_DISABLED }
    ret (widget.semantics(0u64, sem, style.defaults(), held[extra + 4usize..extra + 5usize]), ok)
}

// ---- Windows look, dialog window (docs/ui/looks, group feedback) ----
// v3 dialogs are ordinary Windows 11 windows, not cards over a scrim: the dark caption
// (title at 31, a 34 x 30 close button), a #F0F0F0 face, and a button row at the bottom right,
// 9 from the right edge and 7 from the bottom, the buttons 75 x 22 and 9 apart, the default
// one with the accent border. Measured from docs/grid-parity/tcxgrid/00-options-interface-
// controls-v3.png. A message box (an alert dialog, or a dialog with an icon) takes the stock
// Windows layout from memory: a white area with the icon and the message above the grey
// button strip. Unmeasured: the width (a fixed 420), the body padding, the 8 px
// corner radius (Windows 11 rounding), the message icon and every state but rest.
fn windows_dialog_width() -> f32 { ret 420.0 }

fn windows_close_button(a: *mem.Arena, key: widget.Key, t: *const control.Theme, action: *const widget.Submit, light: bool, button_w: f32) -> (widget.Node, err) {
    let state = control.control_state(t, key, true, false)
    var fill = paint.rgba(0.0, 0.0, 0.0, 0.0)
    var ink = style.windows_caption_ink(true)
    if light { ink = style.windows_caption_light_ink() }
    if state.hovered || state.pressed {
        fill = style.windows_caption_close(state.pressed)
        ink = style.hex_raw(16777215u32)
    }
    // looks3: the X is the capture's own pixels (e.ui.winchrome), 33 wide on a dialog's lone close button.
    let (glyph, glyph_error) = winchrome.glyph_node(a, 2u32, (u32(ink.red * 255.0 + 0.5) * 65536u32) + (u32(ink.green * 255.0 + 0.5) * 256u32) + u32(ink.blue * 255.0 + 0.5), 1.0, button_w)
    if glyph_error != ok { ret (zero, glyph_error) }
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = fill
    look.foreground = ink
    look.border_width = 0.0
    look.radius = 0.0
    look.custom_padding = true
    look.padding = 0.0
    look.padding_y = 0.0
    look.min_width = button_w
    look.min_height = style.windows_caption_height()
    let (centred, centred_error) = mem.alloc[widget.Node](a, 1usize)
    if centred_error != ok { ret (zero, TooLarge) }
    centred[0usize] = glyph
    let cell = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, control.sized_style(button_w, style.windows_caption_height()), centred[0usize..1usize])
    let (pressed, pressed_error) = control.pressable(a, key, t, 3u8, "Close", look, true, false, action, cell)
    ret (pressed, pressed_error)
}

// The window visual: caption, body, button row. `close` is what the X does.
fn windows_dialog_card(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, busy: bool, message_box: bool, has_icon: bool, icon: control.GlyphKind, close: widget.Submit) -> (widget.Node, err) {
    var width = windows_dialog_width()
    // round 10: the system message box (native capture ref/windows-native/light/messagebox-active) is 338 wide with a light caption in the light look
    var close_w: f32 = 33.0
    var title_x: f32 = 30.0
    if message_box {
        width = 338.0
        // the system message box caption has no icon, a title at 9 and a 46 wide close button
        close_w = 46.0
        title_x = 9.0
    }
    let light_caption = message_box && t.tokens.palette != .Dark
    let bar_h = style.windows_caption_height()
    // the caption
    var words = control.text_options()
    words.wrap = .None
    words.size = 12.0
    words.weight = 400u32
    var caption_ink = style.windows_caption_ink(true)
    if light_caption { caption_ink = style.windows_caption_light_ink() }
    let (word, word_error) = control.colored_text(a, key + 1u64, title, t, words, caption_ink)
    if word_error != ok { ret (zero, word_error) }
    let (title_cell, title_cell_error) = mem.alloc[widget.Node](a, 1usize)
    if title_cell_error != ok { ret (zero, TooLarge) }
    title_cell[0usize] = word
    let titled = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, control.sized_style(width - close_w - title_x, bar_h), title_cell[0usize..1usize])
    let (closes, closes_error) = mem.alloc[widget.Submit](a, 1usize)
    if closes_error != ok { ret (zero, TooLarge) }
    closes[0usize] = close
    let (x_button, x_error) = windows_close_button(a, key + 2u64, t, &closes[0usize], light_caption, close_w)
    if x_error != ok { ret (zero, x_error) }
    let (bar_parts, bar_parts_error) = mem.alloc[widget.Node](a, 3usize)
    if bar_parts_error != ok { ret (zero, TooLarge) }
    let (title_held, title_held_error) = mem.alloc[widget.Node](a, 1usize)
    if title_held_error != ok { ret (zero, TooLarge) }
    title_held[0usize] = titled
    let (x_held, x_held_error) = mem.alloc[widget.Node](a, 1usize)
    if x_held_error != ok { ret (zero, TooLarge) }
    x_held[0usize] = x_button
    bar_parts[0usize] = widget.positioned(0u64, title_x, 0.0, style.defaults(), title_held[0usize..1usize])
    var close_x = width - close_w
    // (the native caption is 354 wide over a 338 wide body: its close button hangs 7 px past the body's right edge, clipped here)
    if message_box { close_x = width - 39.0 }
    bar_parts[1usize] = widget.positioned(0u64, close_x, 0.0, style.defaults(), x_held[0usize..1usize])
    let (icon_held, icon_held_error) = mem.alloc[widget.Node](a, 1usize)
    if icon_held_error != ok { ret (zero, TooLarge) }
    let (own_icon, has_own_icon, own_icon_error) = winchrome.icon_node(a)
    if own_icon_error != ok { ret (zero, own_icon_error) }
    icon_held[0usize] = own_icon
    bar_parts[2usize] = widget.positioned(0u64, 10.0, 7.0, style.defaults(), icon_held[0usize..1usize])
    var bar_count = 3usize
    if message_box { bar_count = 2usize }
    var bar = control.sized_style(width, bar_h)
    bar.background = paint.Brush { Solid: style.windows_caption_face(true) }
    if light_caption { bar.background = paint.Brush { Solid: style.windows_caption_light_face() } }
    let caption = widget.stack(0u64, bar, bar_parts[0usize..bar_count])
    // the body
    var body_style = style.defaults()
    body_style.width = style.Length { Px: width }
    var body_ground: style.ColorRole = .Background
    var pad: f32 = 12.0
    let (held, held_error) = mem.alloc[widget.Node](a, 2usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = content
    var held_count = 1usize
    var body_gap: f32 = 16.0
    var body_top: f32 = 12.0
    if message_box {
        body_ground = .Surface
        pad = 21.0
        body_top = 23.0
        body_gap = 9.0
        if has_icon {
            let (mark, mark_error) = control.icon_square(a, style.color(t.tokens, .Primary), icon, 32.0)
            if mark_error != ok { ret (zero, mark_error) }
            held[0usize] = mark
            // round 11: the light message box draws the native question bitmap (ref/windows-native/light/messagebox-active, the only
            // message box icon captured; Info stands for it: no other kind has a bitmap)
            if light_caption && icon == .Info {
                let question = winmsgicon.question_px()
                let (native, native_error) = wintile.tile_node(a, winmsgicon.question_w(), winmsgicon.question_h(), question[0usize..1056usize])
                if native_error != ok { ret (zero, native_error) }
                held[0usize] = native
            }
            held[1usize] = content
            held_count = 2usize
        }
    }
    body_style.background = paint.Brush { Solid: style.color(t.tokens, body_ground) }
    if light_caption { body_style.background = paint.Brush { Solid: style.hex_raw(0xFFFFFFu32) } }
    let side = style.Length { Px: pad }
    // (the native question bitmap is 33 tall: a 22 px bottom edge centres it on the row at the capture's y 23)
    var bottom_side = side
    if light_caption && message_box && has_icon && icon == .Info { bottom_side = style.Length { Px: 22.0 } }
    body_style.padding = style.EdgeLengths { left: side, top: style.Length { Px: body_top }, right: side, bottom: bottom_side }
    body_style.min_height = style.Length { Px: 48.0 }
    // the native message box: the body is 78 tall, the icon 32 wide at (21, 23) and the text 9 after it, centred on it
    if message_box { body_style.min_height = style.Length { Px: 78.0 } }
    var body_cross: ui_layout.CrossAlign = .Start
    if message_box && has_icon { body_cross = .Center }
    let body = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: body_cross, gap: body_gap }, body_style, held[0usize..held_count])
    // the button row
    let (row, row_error) = mem.alloc[widget.Node](a, buttons.len)
    if row_error != ok { ret (zero, TooLarge) }
    var idle: []widget.Submit = zero
    if busy {
        let (made_idle, idle_error) = mem.alloc[widget.Submit](a, 1usize)
        if idle_error != ok { ret (zero, TooLarge) }
        made_idle[0usize] = widget.Submit { ctx: zero, invoke: zero }
        idle = made_idle
    }
    var i = 0usize
    while i < buttons.len {
        var options = control.button_options()
        options.variant = .Filled
        if buttons[i].kind == .Default {
            options.variant = .Default
            options.loading = busy
        }
        if busy { options.enabled = false }
        var action = &buttons[i].action
        if busy { action = &idle[0usize] }
        let (pressed, pressed_error) = control.button(a, key + 3u64 + u64(i), t, buttons[i].label, action, options)
        if pressed_error != ok { ret (zero, pressed_error) }
        row[i] = pressed
        i += 1usize
    }
    var strip = style.defaults()
    strip.width = style.Length { Px: width }
    strip.padding = style.EdgeLengths { left: style.Length { Px: 9.0 }, top: style.Length { Px: 10.0 }, right: style.Length { Px: 9.0 }, bottom: style.Length { Px: 7.0 } }
    var strip_gap: f32 = 9.0
    if message_box {
        // the native message box footer: 41 tall, the buttons 10 below its top, 16 from the right edge and 11 apart
        strip.padding = style.EdgeLengths { left: style.Length { Px: 9.0 }, top: style.Length { Px: 10.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 9.0 } }
        strip_gap = 11.0
    }
    let actions = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .End, cross: .Center, gap: strip_gap }, strip, row[0usize..buttons.len])
    // the window
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = caption
    parts[1usize] = body
    var window_parts = 3usize
    parts[2usize] = actions
    if message_box && !(t.tokens.palette == .Dark) {
        // the #F5F5F5 row between the white body and the grey footer
        var edge = control.sized_style(width, 1.0)
        edge.background = paint.Brush { Solid: style.hex_raw(0xF5F5F5u32) }
        parts[2usize] = widget.box(0u64, edge, zero)
        parts[3usize] = actions
        window_parts = 4usize
    }
    var face = control.surface_style(t, control.surface_options(t))
    face.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    let none_px = style.Length { Px: 0.0 }
    face.padding = style.EdgeLengths { left: none_px, top: none_px, right: none_px, bottom: none_px }
    face.width = style.Length { Px: width }
    // The capture is square-cornered (PrintWindow omits the DWM rounding Windows 11 adds on screen).
    face.radius = 0.0
    face.overflow = .Clip
    // Windows 11 dark: the window keeps a thin #484848 edge so it stands off the #202020 ground (the caption is #1F2022 either way).
    if t.tokens.palette == .Dark {
        face.border = style.Border { width: 1.0, color: style.hex_raw(0x484848u32) }
        let edge_px = style.Length { Px: 1.0 }
        face.padding = style.EdgeLengths { left: edge_px, top: edge_px, right: edge_px, bottom: edge_px }
        face.width = style.Length { Px: width + 2.0 }
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, face, parts[0usize..window_parts]), ok)
}

// looks3: a v3 form window of `width` x `height` (the visible window of the capture): the #F0F0F0 face with `children`
// laid over it, every one a node already positioned in window coordinates (the caption among them, a title bar from
// e.ui.navigation). v3 forms are laid out by hand in the DFM, so there is no flow: the caller places the controls.
fn windows_window(a: *mem.Arena, t: *const control.Theme, width: f32, height: f32, children: []const widget.Node) -> (widget.Node, err) {
    let (win, win_error) = windows_window_with(a, t, width, height, children, false)
    ret (win, win_error)
}

// looks5: `bottom` adds the #F5F5F5 row the last row of the legality, properties, About, Options and Customization dialog captures is.
fn windows_window_with(a: *mem.Arena, t: *const control.Theme, width: f32, height: f32, children: []const widget.Node, bottom: bool) -> (widget.Node, err) {
    var face = control.sized_style(width, height)
    face.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    // The row under the caption is #F5F5F5 across the whole width in every captured form (the DWM client edge); a page or list
    // covering it (About's page control, Options' category list) overpaints it, as the captures show.
    var edge = control.sized_style(width, 1.0)
    edge.background = paint.Brush { Solid: style.hex(0xF5F5F5u32) }
    let (all, all_error) = mem.alloc[widget.Node](a, children.len + 2usize)
    if all_error != ok { ret (zero, TooLarge) }
    all[0usize] = widget.positioned(0u64, 0.0, style.windows_caption_height(), style.defaults(), mem_one_box(a, edge))
    var i = 0usize
    while i < children.len {
        all[i + 1usize] = children[i]
        i += 1usize
    }
    var count = children.len + 1usize
    if bottom {
        all[count] = widget.positioned(0u64, 0.0, height - 1.0, style.defaults(), mem_one_box(a, edge))
        count += 1usize
    }
    ret (widget.stack(0u64, face, all[0usize..count]), ok)
}

fn mem_one_box(a: *mem.Arena, look: style.Style) -> []const widget.Node {
    let (one, one_error) = mem.alloc[widget.Node](a, 1usize)
    if one_error != ok { ret zero }
    one[0usize] = widget.box(0u64, look, zero)
    ret one[0usize..1usize]
}

// The Windows dialog as an overlay: the window centred, no scrim (a Windows modal dialog does
// not dim its owner), the default and cancel keys as in the Neper dialog.
fn dialog_windows(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, open: bool, described: bool, semantic_role: u8, busy: bool, fallback: widget.Submit, has_icon: bool, icon: control.GlyphKind) -> (widget.Node, err) {
    if !open { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
    var submit: widget.Submit = zero
    var cancel: widget.Submit = zero
    var i = 0usize
    while i < buttons.len {
        if buttons[i].kind == .Default && !busy { submit = buttons[i].action }
        if buttons[i].kind == .Cancel && !busy { cancel = buttons[i].action }
        i += 1usize
    }
    if !busy && !widget.submit_set(cancel.invoke) && widget.submit_set(fallback.invoke) { cancel = fallback }
    let message_box = semantic_role == accessibility.ROLE_ALERT_DIALOG || has_icon
    let (card, card_error) = windows_dialog_card(a, key, t, title, content, buttons, busy, message_box, has_icon, icon, cancel)
    if card_error != ok { ret (zero, card_error) }
    let (card_held, card_held_error) = mem.alloc[widget.Node](a, 1usize)
    if card_held_error != ok { ret (zero, TooLarge) }
    card_held[0usize] = card
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: submit, cancel_action: cancel, keys: zero }, style.defaults(), card_held[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = semantic_role
    sem.label = title
    sem.states = accessibility.STATE_MODAL
    if busy { sem.states = sem.states | accessibility.STATE_BUSY }
    sem.labelled_by = key + 1u64
    if described { sem.described_by = key + 2u64 }
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    var outside = cancel
    if semantic_role == accessibility.ROLE_ALERT_DIALOG { outside = widget.Submit { ctx: zero, invoke: zero } }
    let (placed, placed_error) = mem.alloc[widget.Node](a, 1usize)
    if placed_error != ok { ret (zero, TooLarge) }
    placed[0usize] = widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: true, dismiss: outside }, style.defaults(), framed[0usize..1usize])
    ret (widget.box(key + 8192u64, style.defaults(), placed[0usize..1usize]), ok)
}

// ---- the Cupertino look: menu row, alert, tooltip (docs/ui/looks/cupertino) -------------------------------

// A command row of a macOS menu (see control.cupertino_menu_row_parts), with the tree's role for it.
fn cupertino_menu_row(a: *mem.Arena, item_key: widget.Key, submenu_key: widget.Key, t: *const control.Theme, c: *const MenuCommand, slotted: bool) -> (widget.Node, err) {
    let has_submenu = c.submenu.len != 0usize
    let (look, content, parts_error) = control.cupertino_menu_row_parts(a, t, item_key, c.label, c.shortcut, c.checked, c.radio, c.enabled, c.destructive, has_submenu, c.submenu_open, slotted)
    if parts_error != ok { ret (zero, parts_error) }
    var sem_states = 0u32
    if c.checked { sem_states = accessibility.STATE_CHECKED }
    var semantic_role = 22u8
    if c.checkable || c.checked { semantic_role = accessibility.ROLE_MENU_ITEM_CHECKBOX }
    if c.radio { semantic_role = accessibility.ROLE_MENU_ITEM_RADIO }
    var sem_actions = 0u32
    var controls = 0u64
    var chosen = &c.action
    if has_submenu {
        sem_actions = accessibility.ACTION_SHOW_MENU
        controls = submenu_key
        chosen = &c.submenu_toggle
        if c.submenu_open { sem_states = sem_states | accessibility.STATE_EXPANDED }
    }
    let (made, made_error) = control.pressable_states(a, item_key, t, semantic_role, c.label, look, c.enabled, false, sem_states, sem_actions, controls, chosen, content)
    ret (made, made_error)
}

// The iOS alert card (UIAlertController, HIG 270 wide, 14 round): the title (17 semibold) and message centred over a
// hairline, then the buttons 44 tall -- two sit side by side, more stack -- in the accent (the default one semibold,
// a destructive one red), pressed they take a grey fill. The card is a flat, near-opaque face (iOS blurs what is
// behind it).
fn cupertino_alert_card(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, message: widget.Node, buttons: []const DialogButton, busy: bool) -> (widget.Node, err) {
    let dark = t.tokens.palette == .Dark
    let sideways = buttons.len == 2usize
    var each: f32 = 270.0
    if sideways { each = 135.0 }
    let (cells, cells_error) = mem.alloc[widget.Node](a, buttons.len * 2usize)
    if cells_error != ok { ret (zero, TooLarge) }
    var idle: []widget.Submit = zero
    if busy {
        let (made_idle, idle_error) = mem.alloc[widget.Submit](a, 1usize)
        if idle_error != ok { ret (zero, TooLarge) }
        made_idle[0usize] = widget.Submit { ctx: zero, invoke: zero }
        idle = made_idle
    }
    var used = 0usize
    let rule_ink = style.cupertino_separator(t.tokens)
    var i = 0usize
    while i < buttons.len {
        let button_key = key + 3u64 + u64(i)
        let state = control.control_state(t, button_key, !busy, false)
        var look = style.cupertino_resolve(t.tokens, .Plain, state, 44.0)
        look.background = control.with_alpha(style.color(t.tokens, .Text), 0.0)
        if state.hovered && !state.pressed { look.background = style.cup_fill(t.tokens, 0.8) }
        if state.pressed { look.background = style.cup_fill(t.tokens, 2.2) }
        look.foreground = style.color(t.tokens, .Primary)
        if buttons[i].kind == .Destructive { look.foreground = style.color(t.tokens, .Error) }
        look.radius = 0.0
        look.corners = style.Corners { top_left: 0.0, top_right: 0.0, bottom_right: 0.0, bottom_left: 0.0 }
        look.elevation = 0u8
        look.min_width = each
        look.min_height = 44.0
        look.padding = 0.0
        var weight = 400u32
        if buttons[i].kind == .Default { weight = 600u32 }
        let (word, word_error) = control.cup_label(a, t, buttons[i].label, 17.0, weight, look.foreground)
        if word_error != ok { ret (zero, word_error) }
        let (one, one_error) = mem.alloc[widget.Node](a, 1usize)
        if one_error != ok { ret (zero, TooLarge) }
        one[0usize] = word
        let content = widget.aligned(0u64, .Center, .Center, control.sized_style(each, 44.0), one[0usize..1usize])
        var sem_states = 0u32
        if busy && buttons[i].kind == .Default { sem_states = accessibility.STATE_BUSY }
        var action = &buttons[i].action
        if busy { action = &idle[0usize] }
        let (pressed, pressed_error) = control.pressable_states(a, button_key, t, 3u8, buttons[i].label, look, !busy, false, sem_states, 0u32, 0u64, action, content)
        if pressed_error != ok { ret (zero, pressed_error) }
        cells[used] = pressed
        used += 1usize
        if i + 1usize < buttons.len {
            var rule = control.sized_style(0.5, 44.0)
            if !sideways { rule = control.sized_style(270.0, 0.5) }
            rule.background = paint.Brush { Solid: rule_ink }
            cells[used] = widget.box(0u64, rule, zero)
            used += 1usize
        }
        i += 1usize
    }
    var axis: ui_layout.Axis = .Vertical
    if sideways { axis = .Horizontal }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var heading = control.text_options()
    heading.role = .Heading
    heading.align = .Center
    heading.size = 17.0
    heading.weight = 600u32
    let (title_node, title_error) = control.colored_text(a, key + 1u64, title, t, heading, style.color(t.tokens, .Text))
    if title_error != ok { ret (zero, title_error) }
    let (titled, titled_error) = mem.alloc[widget.Node](a, 1usize)
    if titled_error != ok { ret (zero, TooLarge) }
    titled[0usize] = title_node
    var title_sem: widget.Semantics = zero
    title_sem.role = 25u8
    title_sem.label = title
    title_sem.level = 2u8
    var texts = style.defaults()
    texts.width = style.Length { Px: 270.0 }
    texts.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 20.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 20.0 } }
    let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
    if pair_error != ok { ret (zero, TooLarge) }
    pair[0usize] = widget.semantics(0u64, title_sem, style.defaults(), titled[0usize..1usize])
    pair[1usize] = message
    parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Center, gap: 6.0 }, texts, pair[0usize..2usize])
    var line = control.sized_style(270.0, 0.5)
    line.background = paint.Brush { Solid: rule_ink }
    parts[1usize] = widget.box(0u64, line, zero)
    parts[2usize] = widget.flex(0u64, ui_layout.Flex { axis: axis, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), cells[0usize..used])
    var card = style.defaults()
    card.width = style.Length { Px: 270.0 }
    card.radius = 14.0
    card.overflow = .Clip
    if dark {
        card.background = paint.Brush { Solid: style.hex(0x2C2C2Eu32) }
    }
    if !dark {
        card.background = paint.Brush { Solid: style.hex(0xF4F4F6u32) }
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, card, parts[0usize..3usize]), ok)
}

// The Cupertino dialog: the alert card over the scrim, centred. Enter is the default button, Escape the cancel one
// (an alert dialog ignores a press outside, as on iOS).
fn dialog_cupertino(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, open: bool, described: bool, semantic_role: u8, busy: bool, fallback: widget.Submit) -> (widget.Node, err) {
    let entering = opening_share_over(t, key, open, t.tokens.durations.medium4)
    if !open { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
    var submit: widget.Submit = zero
    var cancel: widget.Submit = zero
    var i = 0usize
    while i < buttons.len {
        if buttons[i].kind == .Default && !busy { submit = buttons[i].action }
        if buttons[i].kind == .Cancel && !busy { cancel = buttons[i].action }
        i += 1usize
    }
    if !busy && !widget.submit_set(cancel.invoke) && widget.submit_set(fallback.invoke) { cancel = fallback }
    let (card, card_error) = cupertino_alert_card(a, key, t, title, content, buttons, busy)
    if card_error != ok { ret (zero, card_error) }
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = card
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: submit, cancel_action: cancel, keys: zero }, style.defaults(), held[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = semantic_role
    sem.label = title
    sem.states = accessibility.STATE_MODAL
    if busy { sem.states = sem.states | accessibility.STATE_BUSY }
    sem.labelled_by = key + 1u64
    if described { sem.described_by = key + 2u64 }
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    var outside = cancel
    if semantic_role == accessibility.ROLE_ALERT_DIALOG { outside = widget.Submit { ctx: zero, invoke: zero } }
    let (scaled, scaled_error) = scaled_in(a, t, framed[0usize], entering, 0.9)
    if scaled_error != ok { ret (zero, scaled_error) }
    framed[0usize] = scaled
    let (made, made_error) = with_scrim_share(a, t, widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: true, dismiss: outside }, style.defaults(), framed[0usize..1usize]), entering)
    if made_error != ok { ret (zero, made_error) }
    let (dialog_held, dialog_held_error) = mem.alloc[widget.Node](a, 1usize)
    if dialog_held_error != ok { ret (zero, TooLarge) }
    dialog_held[0usize] = made
    ret (widget.box(key + 8192u64, style.defaults(), dialog_held[0usize..1usize]), ok)
}

// ---- the Linux look, alert dialog (worker l4, round 20) -------------------------------------------------------------------------
// libadwaita 1.5 AdwAlertDialog: a 300 x 146 card (dialog_bg_color) of 13 px corners, the heading (title-2: Cantarell Ultra-Bold 20 px, which
// fontconfig meets with the Extra Bold face) and the body (14.667 px) centred over a hairline, then the responses side by side, each
// 43 high with bold labels (destructive in destructive_color, suggested in the accent), a 1 px rule between them. Round 26: these are the
// real library's numbers (the earlier ones, 294 x 142 and so on, were fitted to a capture squeezed by 0.982 x 0.976, see scripts/linux/
// gallery.py window_texture). The card's face and its shadow are drawn (e.ui.linuxshadow_l2); the window's dimming is the scrim.
fn linux_dialog_face(t: *const control.Theme) -> paint.Color {
    if t.tokens.palette == .Dark { ret style.color(t.tokens, .SurfaceBright) }
    ret style.color(t.tokens, .Background)
}

// The scrim of an alert over a Light window is black at 13.6 %, over a Dark one 50 % (measured: 250 to 216, 36 to 18).
fn linux_scrim_share(t: *const control.Theme) -> f32 {
    var wanted: f32 = 0.136
    if t.tokens.palette == .Dark { wanted = 0.5 }
    ret wanted / t.tokens.states.scrim
}

fn linux_alert_card(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, message: widget.Node, buttons: []const DialogButton, busy: bool) -> (widget.Node, err) {
    let width: f32 = 300.0
    let ink = style.color(t.tokens, .OnSurface)
    var heading = control.text_options()
    heading.role = .Label
    heading.size = 20.0
    heading.weight = 800u32
    heading.align = .Center
    let (title_node, title_error) = control.colored_text(a, key + 1u64, title, t, heading, ink)
    if title_error != ok { ret (zero, title_error) }
    var title_sem: widget.Semantics = zero
    title_sem.role = 25u8
    title_sem.label = title
    title_sem.level = 2u8
    let flat = style.Length { Px: 0.0 }
    var head_style = style.defaults()
    head_style.width = style.Length { Px: width }
    head_style.padding = style.EdgeLengths { left: style.Length { Px: 30.0 }, top: style.Length { Px: 23.0 }, right: style.Length { Px: 30.0 }, bottom: flat }
    let titled = widget.semantics(0u64, title_sem, style.defaults(), one_of_node(a, title_node))
    var body_style = style.defaults()
    body_style.width = style.Length { Px: width }
    body_style.padding = style.EdgeLengths { left: style.Length { Px: 30.0 }, top: style.Length { Px: 10.0 }, right: style.Length { Px: 30.0 }, bottom: style.Length { Px: 25.0 } }
    let (block_parts, block_error) = mem.alloc[widget.Node](a, 2usize)
    if block_error != ok { ret (zero, TooLarge) }
    block_parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Start, gap: 0.0 }, head_style, one_of_node(a, titled))
    block_parts[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Start, gap: 0.0 }, body_style, one_of_node(a, message))
    var block_style = style.defaults()
    block_style.height = style.Length { Px: 102.0 }
    let text_block = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, block_style, block_parts[0usize..2usize])
    // The hairline: one row, black 11.6 % (250 to 221), white 15 % Dark (56 to 86).
    var rule = control.sized_style(width, 1.0)
    var rule_ink = paint.rgba(0.0, 0.0, 0.0, 0.116)
    if t.tokens.palette == .Dark { rule_ink = paint.rgba(1.0, 1.0, 1.0, 0.15) }
    rule.background = paint.Brush { Solid: rule_ink }
    let (cells, cells_error) = mem.alloc[widget.Node](a, 2usize * buttons.len)
    if cells_error != ok { ret (zero, TooLarge) }
    var idle: []widget.Submit = zero
    if busy {
        let (made_idle, idle_error) = mem.alloc[widget.Submit](a, 1usize)
        if idle_error != ok { ret (zero, TooLarge) }
        made_idle[0usize] = widget.Submit { ctx: zero, invoke: zero }
        idle = made_idle
    }
    var used = 0usize
    var i = 0usize
    while i < buttons.len {
        let button_key = key + 3u64 + u64(i)
        let state = control.control_state(t, button_key, !busy, false)
        var look = style.adwaita_resolve(t.tokens, .Plain, state)
        look.radius = 0.0
        look.min_height = 43.0
        look.min_width = 0.0
        look.padding = 0.0
        look.padding_y = 0.0
        var ink_of = ink
        if buttons[i].kind == .Destructive { ink_of = style.color(t.tokens, .Error) }
        if buttons[i].kind == .Default { ink_of = style.adwaita_accent(t.tokens) }
        look.foreground = ink_of
        var each = (width - f32(buttons.len - 1usize)) / f32(buttons.len)
        if i == 0usize { each = f32(i32(each + 0.99)) }
        if i + 1usize == buttons.len && i > 0usize { each = width - f32(buttons.len - 1usize) - f32(buttons.len - 1usize) * f32(i32(each + 0.99)) }
        var label = control.text_options()
        label.role = .Label
        label.wrap = .None
        let (word, word_error) = control.colored_text(a, 0u64, buttons[i].label, t, label, ink_of)
        if word_error != ok { ret (zero, word_error) }
        // GTK centres the label in the button less its 1 px rule: the first button's label box is 123 wide from 14, the next's 122 from 13
        var shove_left: f32 = 0.0
        var shove_right: f32 = 0.0
        if i == 0usize { shove_left = 1.0 } else { shove_right = 2.0 }
        let held = widget.padded(0u64, shove_left, 0.0, shove_right, 2.0, style.defaults(), one_of_node(a, word))
        let content = widget.aligned(0u64, .Center, .Center, control.sized_style(each, 43.0), one_of_node(a, held))
        var sem_states = 0u32
        if busy && buttons[i].kind == .Default { sem_states = accessibility.STATE_BUSY }
        var action = &buttons[i].action
        if busy { action = &idle[0usize] }
        let (pressed, pressed_error) = control.pressable_states(a, button_key, t, 3u8, buttons[i].label, look, !busy, false, sem_states, 0u32, 0u64, action, content)
        if pressed_error != ok { ret (zero, pressed_error) }
        cells[used] = pressed
        used += 1usize
        if i + 1usize < buttons.len {
            var divider = control.sized_style(1.0, 43.0)
            divider.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
            divider.background = paint.Brush { Solid: rule_ink }
            cells[used] = widget.box(0u64, divider, zero)
            used += 1usize
        }
        i += 1usize
    }
    let responses = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, control.sized_style(width, 43.0), cells[0usize..used])
    let (column, column_error) = mem.alloc[widget.Node](a, 3usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = text_block
    column[1usize] = widget.box(0u64, rule, zero)
    column[2usize] = responses
    var face = style.defaults()
    face.width = style.Length { Px: width }
    // the shadow node under it paints the card's face (its fractional rim included); this box only clips to the corners
    face.radius = 13.0
    face.overflow = .Clip
    let card = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, face, column[0usize..3usize])
    // the rim and shadow round it, then the card
    let (shadow, shadow_error) = linux_card.alert_shadow_node(a, width, 146.0, linux_dialog_face(t))
    if shadow_error != ok { ret (zero, shadow_error) }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = shadow
    layers[1usize] = card
    var outer = style.defaults()
    outer.width = style.Length { Px: width }
    let held = widget.stack(0u64, outer, layers[0usize..2usize])
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, outer, one_of_node(a, held)), ok)
}

fn one_of_node(a: *mem.Arena, node: widget.Node) -> []const widget.Node {
    let (one, one_error) = mem.alloc[widget.Node](a, 1usize)
    if one_error != ok { ret zero }
    one[0usize] = node
    ret one[0usize..1usize]
}
// ---- end the Linux look, alert dialog (worker l4) -----------------------------------------------------------------------------

// The open dialog of the Linux look: the alert card over the window's dimming, as `dialog_cupertino` does for its card.
fn dialog_linux(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, buttons: []const DialogButton, open: bool, described: bool, semantic_role: u8, busy: bool, fallback: widget.Submit) -> (widget.Node, err) {
    let entering = opening_share_over(t, key, open, t.tokens.durations.medium4)
    if !open { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
    var submit: widget.Submit = zero
    var cancel: widget.Submit = zero
    var i = 0usize
    while i < buttons.len {
        if buttons[i].kind == .Default && !busy { submit = buttons[i].action }
        if buttons[i].kind == .Cancel && !busy { cancel = buttons[i].action }
        i += 1usize
    }
    if !busy && !widget.submit_set(cancel.invoke) && widget.submit_set(fallback.invoke) { cancel = fallback }
    let (card, card_error) = linux_alert_card(a, key, t, title, content, buttons, busy)
    if card_error != ok { ret (zero, card_error) }
    var none: []const widget.Shortcut = zero
    let scoped = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: submit, cancel_action: cancel, keys: zero }, style.defaults(), one_of_node(a, card))
    var sem: widget.Semantics = zero
    sem.role = semantic_role
    sem.label = title
    sem.states = accessibility.STATE_MODAL
    if busy { sem.states = sem.states | accessibility.STATE_BUSY }
    sem.labelled_by = key + 1u64
    if described { sem.described_by = key + 2u64 }
    var framed = widget.semantics(0u64, sem, style.defaults(), one_of_node(a, scoped))
    var outside = cancel
    if semantic_role == accessibility.ROLE_ALERT_DIALOG { outside = widget.Submit { ctx: zero, invoke: zero } }
    let (scaled, scaled_error) = scaled_in(a, t, framed, entering, 0.9)
    if scaled_error != ok { ret (zero, scaled_error) }
    framed = scaled
    let (made, made_error) = with_scrim_share(a, t, widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: true, dismiss: outside }, style.defaults(), one_of_node(a, framed)), entering * linux_scrim_share(t))
    if made_error != ok { ret (zero, made_error) }
    ret (widget.box(key + 8192u64, style.defaults(), one_of_node(a, made)), ok)
}
// ---- end the Linux look, open alert dialog (worker l4) -------------------------------------------------------------------------

// ---- round 20, l2: the Linux look's calendar (GtkCalendar in libadwaita 1.5) ---------------------------------------------
// 269 x 236: a 1 px frame (the text view's colours) round the view colour; a 34 high header of two groups (month: previous, the name,
// next; year: the same) over a 1 px rule in the border colour; the weekday names, then six rows of days 28 high in seven equal columns,
// the days of the neighbouring months at 30 % of the text colour; the chosen day is a 34 x 25 box in the accent with a white number.
fn linux_turn_button(a: *mem.Arena, key: widget.Key, t: *const control.Theme, svg: str, label: str, action: *const widget.Submit) -> (widget.Node, err) {
    let state = control.control_state(t, key, true, false)
    var tint = paint.rgba(0.0, 0.0, 0.0, 0.0)
    if state.hovered || state.pressed {
        var over: f32 = 0.056
        if state.pressed { over = 0.124 }
        if t.tokens.palette == .Dark {
            over = 0.068
            if state.pressed { over = 0.151 }
            tint = paint.rgba(1.0, 1.0, 1.0, over)
        } else {
            tint = paint.rgba(0.0, 0.0, 0.0, over)
        }
    }
    let (mark, mark_error) = adwicon.icon(a, svg, style.color(t.tokens, .Text), 16.0)
    if mark_error != ok { ret (zero, mark_error) }
    var face = control.sized_style(32.0, 34.0)
    face.background = paint.Brush { Solid: tint }
    face.radius = 6.0
    // GTK's keyboard focus ring: the accent at 50 %, 2 px inside the edge.
    if state.focus_visible { face.border = style.Border { width: 2.0, color: control.with_alpha(style.color(t.tokens, .Primary), 0.5) } }
    let held = widget.aligned(0u64, .Center, .Center, face, widget_pair(a, mark))
    let region = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](action), invoke: control.press_tap }, gestures: 1u8 | 4u8, enabled: true, focusable: true }, style.defaults(), widget_pair(a, held))
    var sem: widget.Semantics = zero
    sem.role = 3u8
    sem.label = label
    sem.actions = accessibility.ACTION_PRESS
    ret (widget.semantics(0u64, sem, style.defaults(), widget_pair(a, region)), ok)
}

fn widget_pair(a: *mem.Arena, node: widget.Node) -> []const widget.Node {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret zero }
    held[0usize] = node
    ret held[0usize..1usize]
}

// One group of the header: a turn button, the centred name, a turn button, `width` wide.
fn linux_head_group(a: *mem.Arena, t: *const control.Theme, back: widget.Node, name: str, forward: widget.Node, width: f32, tabular: bool) -> (widget.Node, err) {
    var caption = control.text_options()
    caption.role = .Body
    caption.wrap = .None
    // the year's digits are the font's tabular figures (GTK's calendar header)
    var words_theme = control.Theme { tokens: t.tokens, fonts: t.fonts, language: t.language, runtime: t.runtime }
    if tabular { words_theme.language = "tnpg" }
    let (word, word_error) = control.colored_text(a, 0u64, name, &words_theme, caption, style.color(t.tokens, .Text))
    if word_error != ok { ret (zero, word_error) }
    var grow = style.defaults()
    grow.width = style.Length { Flex: 1.0 }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = back
    parts[1usize] = widget.aligned(0u64, .Center, .Center, grow, widget_pair(a, widget.padded(0u64, 0.0, 0.0, 0.0, 2.0, style.defaults(), widget_pair(a, word))))
    parts[2usize] = forward
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, control.sized_style(width, 34.0), parts[0usize..3usize]), ok)
}

fn linux_calendar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, shown: time.Date, selected: time.Date, has_selected: bool, today: time.Date, has_today: bool, show: widget.Change[time.Date], pick: widget.Change[time.Date], ranged: bool, from: time.Date, to: time.Date, marks: CalendarMarks) -> (widget.Node, err) {
    let year = i64(shown.year)
    let month = i64(shown.month)
    if month < 1i64 || month > 12i64 { ret (zero, TooLarge) }
    let days = time.days_in_month(year, month)
    let week_start = week_start_of(t.language)
    let first_weekday = (weekday_of(year, month, 1i64) + 7i64 - i64(week_start)) % 7i64
    // Week numbers (the GTK calendar's show-week-numbers) add a 29 wide column at the start, dim and small; the widths grow with it.
    var extra: f32 = 0.0
    var lead = 0usize
    if marks.week_numbers {
        extra = 29.0
        lead = 1usize
    }
    // Previous, next, previous year, next year; then 42 cells (the days of the grid).
    let (turns, turns_error) = mem.alloc[DayPick](a, 46usize)
    if turns_error != ok { ret (zero, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, 46usize)
    if actions_error != ok { ret (zero, TooLarge) }
    var previous = time.Date { year: shown.year, month: shown.month - 1u8, day: 1u8 }
    if shown.month == 1u8 { previous = time.Date { year: shown.year - 1i32, month: 12u8, day: 1u8 } }
    var next = time.Date { year: shown.year, month: shown.month + 1u8, day: 1u8 }
    if shown.month == 12u8 { next = time.Date { year: shown.year + 1i32, month: 1u8, day: 1u8 } }
    turns[0usize] = DayPick { day: previous, pick: show, runtime: t.runtime, focus: 0u64 }
    turns[1usize] = DayPick { day: next, pick: show, runtime: t.runtime, focus: 0u64 }
    turns[2usize] = DayPick { day: time.Date { year: shown.year - 1i32, month: shown.month, day: 1u8 }, pick: show, runtime: t.runtime, focus: 0u64 }
    turns[3usize] = DayPick { day: time.Date { year: shown.year + 1i32, month: shown.month, day: 1u8 }, pick: show, runtime: t.runtime, focus: 0u64 }
    var n = 0usize
    while n < 4usize {
        actions[n] = widget.Submit { ctx: mem.cast[*void](&turns[n]), invoke: day_fire }
        n += 1usize
    }
    let ink = style.color(t.tokens, .Text)
    let dim = control.with_alpha(ink, ink.alpha * 0.3)
    // The header.
    let (month_back, mb_error) = linux_turn_button(a, key + 1u64, t, adwicon.pan_start(), "Previous month", &actions[0usize])
    if mb_error != ok { ret (zero, mb_error) }
    let (month_forward, mf_error) = linux_turn_button(a, key + 2u64, t, adwicon.pan_end(), "Next month", &actions[1usize])
    if mf_error != ok { ret (zero, mf_error) }
    let (year_back, yb_error) = linux_turn_button(a, key + 4001u64, t, adwicon.pan_start(), "Previous year", &actions[2usize])
    if yb_error != ok { ret (zero, yb_error) }
    let (year_forward, yf_error) = linux_turn_button(a, key + 4002u64, t, adwicon.pan_end(), "Next year", &actions[3usize])
    if yf_error != ok { ret (zero, yf_error) }
    let (year_bytes, year_bytes_error) = mem.alloc[u8](a, 12usize)
    if year_bytes_error != ok { ret (zero, TooLarge) }
    let year_len = control.write_i64(year_bytes, year)
    let (month_group, month_group_error) = linux_head_group(a, t, month_back, month_name_in(month, t.language), month_forward, 138.0, false)
    if month_group_error != ok { ret (zero, month_group_error) }
    let (year_group, year_group_error) = linux_head_group(a, t, year_back, year_bytes[0usize..year_len], year_forward, 112.0, true)
    if year_group_error != ok { ret (zero, year_group_error) }
    let (head_parts, head_parts_error) = mem.alloc[widget.Node](a, 3usize)
    if head_parts_error != ok { ret (zero, TooLarge) }
    head_parts[0usize] = month_group
    head_parts[1usize] = widget.box(0u64, control.sized_style(15.0 + extra, 1.0), zero)
    head_parts[2usize] = year_group
    var head_style = control.sized_style(267.0 + extra, 34.0)
    head_style.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
    let head = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, head_style, head_parts[0usize..3usize])
    var rule = control.sized_style(267.0 + extra, 1.0)
    rule.background = paint.Brush { Solid: style.color(t.tokens, .Border) }
    // The weekday names.
    let (names, names_error) = mem.alloc[widget.Node](a, 7usize)
    if names_error != ok { ret (zero, TooLarge) }
    var column_share = style.defaults()
    column_share.width = style.Length { Px: 37.83 }
    column_share.height = style.Length { Px: 28.0 }
    column_share.min_width = style.Length { Px: 37.83 }
    var weekday = 0usize
    while weekday < 7usize {
        var caption = control.text_options()
        caption.role = .Body
        caption.wrap = .None
        let (name_node, name_error) = control.colored_text(a, 0u64, weekday_full((week_start + weekday) % 7usize)[0usize..3usize], t, caption, ink)
        if name_error != ok { ret (zero, name_error) }
        names[weekday] = widget.aligned(0u64, .Center, .Start, column_share, widget_pair(a, widget.padded(0u64, control.if_else(weekday == 4usize, 1.0, 0.0), 5.5, control.if_else(weekday == 6usize, 2.0, control.if_else(weekday == 4usize, 0.0, 1.0)), 0.0, style.defaults(), widget_pair(a, name_node))))
        weekday += 1usize
    }
    // The days: six rows of seven, the neighbouring months' days dim.
    var tab_day = 1usize
    if has_selected && selected.year == shown.year && selected.month == shown.month && selected.day >= 1u8 && i64(selected.day) <= days { tab_day = usize(selected.day) }
    if !has_selected && has_today && today.year == shown.year && today.month == shown.month && today.day >= 1u8 && i64(today.day) <= days { tab_day = usize(today.day) }
    var focused_day = 1usize
    while focused_day <= usize(days) {
        if widget.focus_within(t.runtime, key + 3u64 + u64(focused_day)) {
            tab_day = focused_day
            break
        }
        focused_day += 1usize
    }
    let before_days = time.days_in_month(i64(previous.year), i64(previous.month))
    let (rows, rows_error) = mem.alloc[widget.Node](a, 6usize)
    if rows_error != ok { ret (zero, TooLarge) }
    var week = 0usize
    while week < 6usize {
        let (cells, cells_error) = mem.alloc[widget.Node](a, 8usize)
        if cells_error != ok { ret (zero, TooLarge) }
        var column = 0usize
        while column < 7usize {
            let slot = i64(week * 7usize + column) - first_weekday
            var date = time.Date { year: shown.year, month: shown.month, day: 1u8 }
            var inside = true
            if slot < 0i64 {
                inside = false
                date = time.Date { year: previous.year, month: previous.month, day: u8(before_days + slot + 1i64) }
            } else if slot >= days {
                inside = false
                date = time.Date { year: next.year, month: next.month, day: u8(slot - days + 1i64) }
            } else {
                date = time.Date { year: shown.year, month: shown.month, day: u8(slot + 1i64) }
            }
            let index = 4usize + week * 7usize + column
            var day_key = key + 3u64 + u64(date.day)
            if !inside { day_key = key + 300u64 + u64(index) }
            turns[index] = DayPick { day: date, pick: pick, runtime: t.runtime, focus: day_key }
            actions[index] = widget.Submit { ctx: mem.cast[*void](&turns[index]), invoke: day_fire }
            var chosen = has_selected && same_date(date, selected)
            // A range: its two ends are the chosen days, the days between wear a band, today an accent ring.
            if ranged { chosen = inside && (same_date(date, from) || same_date(date, to)) }
            let banded = ranged && inside && !same_date(from, to) && within_range(date, from, to)
            let marked = has_today && inside && same_date(date, today) && !chosen
            var digit_color = ink
            if !inside { digit_color = dim }
            if chosen { digit_color = style.color(t.tokens, .OnPrimary) }
            let state = control.control_state(t, day_key, true, chosen)
            var fill = paint.rgba(0.0, 0.0, 0.0, 0.0)
            if chosen {
                fill = style.color(t.tokens, .Primary)
            } else if state.hovered || state.pressed {
                var over: f32 = 0.056
                if state.pressed { over = 0.124 }
                if t.tokens.palette == .Dark {
                    over = 0.068
                    if state.pressed { over = 0.151 }
                    fill = paint.rgba(1.0, 1.0, 1.0, over)
                } else {
                    fill = paint.rgba(0.0, 0.0, 0.0, over)
                }
            }
            let (digits, digits_error) = mem.alloc[u8](a, 4usize)
            if digits_error != ok { ret (zero, TooLarge) }
            let digit_count = control.write_i64(digits, i64(date.day))
            var caption = control.text_options()
            caption.role = .Body
            caption.wrap = .None
            let tabular = control.Theme { tokens: t.tokens, fonts: t.fonts, language: "tnpg", runtime: t.runtime }
            let (label_node, label_error) = control.colored_text(a, 0u64, digits[0usize..digit_count], &tabular, caption, digit_color)
            if label_error != ok { ret (zero, label_error) }
            var box_style = control.sized_style(34.0, 25.0)
            box_style.background = paint.Brush { Solid: fill }
            box_style.radius = 6.0
            if marked { box_style.border = style.Border { width: 1.0, color: style.color(t.tokens, .Primary) } }
            // GTK draws the keyboard focus ring inside the day: the accent at 50 %, 2 px.
            if state.focus_visible && inside {
                var focus_ink = control.with_alpha(style.color(t.tokens, .Primary), 0.5)
                if chosen { focus_ink = control.with_alpha(style.color(t.tokens, .OnPrimary), 0.6) }
                box_style.border = style.Border { width: 2.0, color: focus_ink }
            }
            // GTK's seven cells are whole numbers of unequal widths (38, 38, 39, 38, 37, 37, 38), so a day number lands off an even grid: left of it
            // by a pixel in the last two columns (one digit) and in the seventh (two digits) and by two in a one digit seventh column
            var nudge: f32 = 0.0
            if column == 6usize { nudge = -2.0 }
            if digit_count == 1usize && column == 5usize { nudge = -2.0 }
            if digit_count == 1usize && column == 6usize { nudge = -4.0 }
            let digits_held = widget.aligned(0u64, .Center, .Center, box_style, widget_pair(a, widget.padded(0u64, control.if_else(nudge > 0.0, nudge, 0.0), 0.0, control.if_else(nudge < 0.0, 0.0 - nudge, 0.0), 0.0, style.defaults(), widget_pair(a, label_node))))
            let (spoken, spoken_error) = mem.alloc[u8](a, 40usize)
            if spoken_error != ok { ret (zero, TooLarge) }
            var said = control.copy_text(spoken, weekday_full(usize(weekday_of(i64(date.year), i64(date.month), i64(date.day)))))
            said += control.copy_text(spoken[said..40usize], ", ")
            said += control.write_i64(spoken[said..40usize], i64(date.day))
            said += control.copy_text(spoken[said..40usize], " ")
            said += control.copy_text(spoken[said..40usize], month_name_in(i64(date.month), t.language))
            said += control.copy_text(spoken[said..40usize], " ")
            said += control.write_i64(spoken[said..40usize], i64(date.year))
            var press_look = style.resolve(t.tokens, .Plain, state)
            press_look.background = paint.rgba(0.0, 0.0, 0.0, 0.0)
            press_look.border_width = 0.0
            press_look.custom_padding = true
            press_look.padding = 0.0
            press_look.padding_start = 0.0
            press_look.padding_y = 0.0
            press_look.min_width = 0.0
            press_look.min_height = 28.0
            let (pressed, pressed_error) = control.pressable_states_fill(a, day_key, t, 3u8, spoken[0usize..said], press_look, true, chosen, 0u32, 0u32, 0u64, &actions[index], true, widget.aligned(0u64, .Center, .Center, control.sized_style(34.0, 28.0), widget_pair(a, digits_held)))
            if pressed_error != ok { ret (zero, pressed_error) }
            // A neighbouring month's day is no Tab stop either (the focus wrapped round to the last of them).
            var tabbed = pressed
            let (stop, stop_error) = calendar_tab_stop(a, pressed, inside && usize(date.day) == tab_day)
            if stop_error != ok { ret (zero, stop_error) }
            tabbed = stop
            var cell_node = tabbed
            if inside {
                let (moves, moves_error) = mem.alloc[DayMove](a, 4usize)
                if moves_error != ok { ret (zero, TooLarge) }
                let (move_actions, move_actions_error) = mem.alloc[widget.Submit](a, 4usize)
                if move_actions_error != ok { ret (zero, TooLarge) }
                moves[0usize] = DayMove { shown: shown, target: moved_date(date, -1i64), show: show, runtime: t.runtime, calendar: key }
                moves[1usize] = DayMove { shown: shown, target: moved_date(date, 1i64), show: show, runtime: t.runtime, calendar: key }
                moves[2usize] = DayMove { shown: shown, target: moved_date(date, -7i64), show: show, runtime: t.runtime, calendar: key }
                moves[3usize] = DayMove { shown: shown, target: moved_date(date, 7i64), show: show, runtime: t.runtime, calendar: key }
                var mk = 0usize
                while mk < 4usize {
                    move_actions[mk] = widget.Submit { ctx: mem.cast[*void](&moves[mk]), invoke: day_move_fire }
                    mk += 1usize
                }
                let (day_keys, day_keys_error) = mem.alloc[widget.Shortcut](a, 4usize)
                if day_keys_error != ok { ret (zero, TooLarge) }
                day_keys[0usize] = widget.Shortcut { key: 37u32, modifiers: zero, action: move_actions[0usize] }
                day_keys[1usize] = widget.Shortcut { key: 39u32, modifiers: zero, action: move_actions[1usize] }
                day_keys[2usize] = widget.Shortcut { key: 38u32, modifiers: zero, action: move_actions[2usize] }
                day_keys[3usize] = widget.Shortcut { key: 40u32, modifiers: zero, action: move_actions[3usize] }
                cell_node = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: day_keys[0usize..4usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), widget_pair(a, tabbed))
            }
            var share = style.defaults()
            share.width = style.Length { Px: 38.0 }
            share.height = style.Length { Px: 28.0 }
            share.min_width = style.Length { Px: 38.0 }
            // GTK's days sit 1.85 px right of the cell's middle
            var day_cell = widget.aligned(0u64, .Center, .Start, share, widget_pair(a, widget.padded(0u64, 2.0, 0.0, 0.0, 0.0, style.defaults(), widget_pair(a, cell_node))))
            let evented = inside && date_listed(marks.events, date)
            if banded || evented {
                let (layers, layers_error) = mem.alloc[widget.Node](a, 3usize)
                if layers_error != ok { ret (zero, TooLarge) }
                var none: []const widget.Node = zero
                var band_x: f32 = 0.0
                var band_w: f32 = 38.0
                if same_date(date, from) {
                    band_x = 19.0
                    band_w = 19.0
                }
                if same_date(date, to) { band_w = 19.0 }
                var band = control.sized_style(band_w, 25.0)
                if banded { band.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .Primary), 0.18) } }
                layers[0usize] = widget.positioned(0u64, band_x, 1.5, band, none)
                layers[1usize] = day_cell
                var dot = control.sized_style(3.0, 3.0)
                dot.radius = 1.5
                dot.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
                if chosen { dot.background = paint.Brush { Solid: style.color(t.tokens, .OnPrimary) } }
                if !evented { dot.background = paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 0.0) } }
                layers[2usize] = widget.positioned(0u64, 19.5, 20.5, dot, none)
                day_cell = widget.stack(0u64, control.sized_style(38.0, 28.0), layers[0usize..3usize])
            }
            cells[1usize + column] = day_cell
            column += 1usize
        }
        var row_style = control.sized_style(267.0 + extra, 28.0)
        row_style.padding.left = style.Length { Px: 1.0 }
        if lead == 1usize {
            // The ISO week of the row's Monday, small and dim.
            let row_first = time.days_from_civil(year, month, 1i64) + i64(week * 7usize) - first_weekday
            let monday = row_first + (8i64 - i64(week_start)) % 7i64
            let (week_bytes, week_bytes_error) = mem.alloc[u8](a, 4usize)
            if week_bytes_error != ok { ret (zero, TooLarge) }
            let week_len = control.write_i64(week_bytes, iso_week_of(monday))
            var small = control.text_options()
            small.role = .Body
            small.size = 12.0
            small.wrap = .None
            let (week_text, week_text_error) = control.colored_text(a, 0u64, week_bytes[0usize..week_len], t, small, dim)
            if week_text_error != ok { ret (zero, week_text_error) }
            cells[0usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(extra, 28.0), widget_pair(a, week_text))
        }
        rows[week] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, row_style, cells[1usize - lead..8usize])
        week += 1usize
    }
    let (body, body_error) = mem.alloc[widget.Node](a, 4usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = head
    body[1usize] = widget.box(0u64, rule, zero)
    var weekday_row = control.sized_style(267.0 + extra, 29.0)
    weekday_row.margin.top = style.Length { Px: 0.5 }
    weekday_row.padding.left = style.Length { Px: 2.0 + extra }
    body[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, weekday_row, names[0usize..7usize])
    body[3usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), rows[0usize..6usize])
    var frame = control.sized_style(269.0 + extra, 236.0)
    frame.background = paint.Brush { Solid: style.color(t.tokens, .Surface) }
    var edge = style.hex(0xDDDDDDu32)
    if t.tokens.palette == .Dark { edge = style.hex(0x454545u32) }
    frame.border = style.Border { width: 1.0, color: edge }
    frame.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: 1.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
    ret (widget.flex(key, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame, body[0usize..4usize]), ok)
}
// ---- end round 20, l2 -------------------------------------------------------------------------------------------------
