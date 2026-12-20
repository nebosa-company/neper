// Application structure over the controls (D828, widget plan P1-15): the bars a
// window or a page is framed by, a stack of destinations pushed and popped, and
// the top-level destinations in the form the width calls for. Navigation state is
// the caller's data -- the titles, the pages, which destination is current -- and
// every control here only places what it is given and fires the caller's actions
// (§3.7 of the proposal).

use e.mem
use e.str as string
use e.time
use e.gfx.geometry
use e.gfx.paint
use e.gfx.scene
use e.text.unicode
use e.ui.accessibility
use e.ui.animation
use e.ui.control
use e.ui.input
use e.ui.looks_e_draw
use e.ui.looks_q79
use e.ui.looks_u81
use e.ui.looks_y86
use e.ui.looks_y87
use e.ui.looks_y63
use e.ui.layout as ui_layout
use e.ui.overlay
use e.ui.style
use e.ui.widget
use e.ui.winbutton
use e.ui.winchrome
use e.ui.wintile
use e.ui.window as win
use e.ui.winpx

error TooLarge

// An action in a bar: its label (the tree's name, and the face when there is no
// icon), what it does, its icon (a zero id for none), and whether it may be taken.
type Action = struct { label: str, action: widget.Submit, icon: scene.TextureId, enabled: bool }

// One action as a button of `variant`: the icon when there is one, the label
// otherwise; the action outlives the frame.
fn action_button(a: *mem.Arena, key: widget.Key, t: *const control.Theme, item: *const Action, variant: style.ControlVariant) -> (widget.Node, err) {
    var options = control.button_options()
    options.variant = variant
    options.enabled = item.enabled
    if item.icon.slot != 0u32 || item.icon.generation != 0u32 {
        let (pictured, pictured_error) = control.icon_button(a, key, t, item.icon, item.label, &item.action, options)
        ret (pictured, pictured_error)
    }
    let (worded, worded_error) = control.button(a, key, t, item.label, &item.action, options)
    ret (worded, worded_error)
}

// The actions as plain buttons in a row, keyed `key + index`, `space-2` apart;
// right-to-left layouts mirror their physical order (D944, D1158,
// docs/ux/components/ActionRow).
fn action_row(a: *mem.Arena, key: widget.Key, t: *const control.Theme, items: []const Action, variant: style.ControlVariant) -> (widget.Node, err) {
    let (row, row_error) = spaced_row(a, key, t, items, variant, 8.0, t.tokens.direction == .RightToLeft)
    ret (row, row_error)
}

fn spaced_row(a: *mem.Arena, key: widget.Key, t: *const control.Theme, items: []const Action, variant: style.ControlVariant, gap: f32, reverse: bool) -> (widget.Node, err) {
    let (buttons, buttons_error) = mem.alloc[widget.Node](a, items.len)
    if buttons_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < items.len {
        let (made, made_error) = action_button(a, key + u64(i), t, &items[i], variant)
        if made_error != ok { ret (zero, made_error) }
        var slot = i
        if reverse { slot = items.len - 1usize - i }
        buttons[slot] = made
        i += 1usize
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: gap }, style.defaults(), buttons[0usize..items.len]), ok)
}

// An app bar: the leading actions (keyed `key + 1 + index`, at most 8), the title
// as a heading of level 1, then the trailing actions (keyed `key + 9 + index`) at
// the end, `width` wide; a group named by the title. The small bar of D972 below.
fn app_bar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, leading: []const Action, trailing: []const Action, width: f32) -> (widget.Node, err) {
    let (made, made_error) = app_bar_of(a, key, t, title, leading, trailing, app_bar_options(), width)
    ret (made, made_error)
}

// The four top app bar sizes (D972, docs/ux/components/AppBar).
type AppBarSize = enum u8 { Small, Center, Medium, Large }

// An app bar's state (D972): its size; whether content has scrolled under it; the
// contextual title ("3 selected"; set, the bar leads with Clear selection firing
// `clear`); past three trailing actions, whether the More menu is open and what
// toggles it; Back's name (set, an `arrow-back` action firing `back` leads;
// `closing`, a `close` one, D974); and
// a node standing in place of the title (`headed`), the bar still named by it.
type AppBarOptions = struct { size: AppBarSize, scrolled: bool, contextual: str, clear: widget.Submit, more_open: bool, more: widget.Submit, back_label: str, back: widget.Submit, back_disabled: bool, closing: bool, heading: widget.Node, headed: bool, offset: f32, shown: f32, hides: bool, subtitle: str, end_inset: f32 }

fn app_bar_options() -> AppBarOptions {
    var out: AppBarOptions = zero
    // (D1268) Fully shown until the caller hides it.
    out.shown = 1.0
    ret out
}

// ---- the Linux look, header bar (worker l3, round 20) -------------------------------------------------------------------
// AdwHeaderBar in libadwaita 1.5: 47 high (46 and a 1 px line under it, #e1e1e1 Light, #1f1f1f Dark) in the headerbar colour (#ffffff,
// #303030), 6 px round its 34 px buttons, the title (Cantarell Bold) centred on the bar with an optional subtitle under it (12 px, 55 %).
// `start` and `end` are the buttons; `end_inset` is how far the end group stops short of the bar's right edge (the window controls).
fn linux_header_bar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, subtitle: str, start: []const widget.Node, end: []const widget.Node, end_inset: f32, width: f32) -> (widget.Node, err) {
    let dark = t.tokens.palette == .Dark
    var face = control.sized_style(width, 47.0)
    face.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
    var line_ink = style.hex_raw(0xE1E1E1u32)
    if dark { line_ink = style.hex_raw(0x1F1F1Fu32) }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 5usize)
    if layers_error != ok { ret (zero, TooLarge) }
    var count = 0usize
    var rule = control.sized_style(width, 1.0)
    rule.background = paint.Brush { Solid: line_ink }
    layers[count] = widget.positioned(0u64, 0.0, 46.0, style.defaults(), control.mem_one_node(a, widget.box(0u64, rule, zero)))
    count += 1usize
    // the title block, centred on the bar
    var words = control.text_options()
    words.role = .Label
    words.wrap = .None
    let ink = style.color(t.tokens, .Text)
    let (heading, heading_error) = control.colored_text(a, 0u64, title, t, words, ink)
    if heading_error != ok { ret (zero, heading_error) }
    let (title_wide, title_wide_error) = control.linux_label_width(a, t, words, title)
    if title_wide_error != ok { ret (zero, title_wide_error) }
    let (block, block_error) = mem.alloc[widget.Node](a, 2usize)
    if block_error != ok { ret (zero, TooLarge) }
    block[0usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(title_wide, 19.0), control.widget_one_of(a, widget.padded(0u64, 0.0, 0.0, 0.0, 2.0, style.defaults(), control.mem_one_node(a, heading))))
    var block_n = 1usize
    var block_h: f32 = 19.0
    if subtitle.len > 0usize {
        var small = control.text_options()
        small.role = .BodySmall
        small.size = 12.223
        small.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, subtitle, t, small, style.hexa(0x000000u32, 0.44))
        if said_error != ok { ret (zero, said_error) }
        if dark {
            let (pale, pale_error) = control.colored_text(a, 0u64, subtitle, t, small, style.hexa(0xFFFFFFu32, 0.553))
            if pale_error != ok { ret (zero, pale_error) }
            block[1usize] = widget.padded(0u64, 2.0, 0.0, 0.0, 0.0, style.defaults(), control.mem_one_node(a, pale))
        } else {
            block[1usize] = widget.padded(0u64, 2.0, 0.0, 0.0, 0.0, style.defaults(), control.mem_one_node(a, said))
        }
        block_n = 2usize
        block_h = 35.0
    }
    let column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Center, gap: 1.0 }, control.sized_style(width, block_h), block[0usize..block_n])
    layers[count] = widget.positioned(0u64, 0.0, (46.0 - block_h) * 0.5 - 1.0, style.defaults(), control.mem_one_node(a, column))
    count += 1usize
    var left = style.defaults()
    left.height = style.Length { Px: 34.0 }
    layers[count] = widget.positioned(0u64, 6.0, 6.0, style.defaults(), control.mem_one_node(a, widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 6.0 }, left, start)))
    count += 1usize
    var right = control.sized_style(width - end_inset, 34.0)
    layers[count] = widget.positioned(0u64, 0.0, 6.0, style.defaults(), control.mem_one_node(a, widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .End, cross: .Center, gap: 6.0 }, right, end)))
    count += 1usize
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = title
    ret (widget.semantics(key, sem, style.defaults(), control.mem_one_node(a, widget.stack(0u64, face, layers[0usize..count]))), ok)
}
// ---- end the Linux look, header bar ---------------------------------------------------------------------------------------

// One bar action (D972): an icon action keyed `key` (the icon button at the
// density's size), or a worded one as a text button in `color`.
fn bar_action(a: *mem.Arena, key: widget.Key, t: *const control.Theme, item: *const Action, color: paint.Color) -> (widget.Node, err) {
    var options = control.button_options()
    options.variant = .Plain
    options.enabled = item.enabled
    if item.icon.slot != 0u32 || item.icon.generation != 0u32 {
        let (pictured, pictured_error) = control.icon_button(a, key, t, item.icon, item.label, &item.action, options)
        ret (pictured, pictured_error)
    }
    // Android: M3's bottom app bar holds 48 dp icon buttons, not words. The actions carry a label only, so the named ones take their Material icon.
    if t.tokens.profile == .MaterialLike {
        var kind: control.GlyphKind = .Search
        var known = true
        if string.eq(item.label, "Share") { kind = .Share } else if string.eq(item.label, "Archive") { kind = .Archive } else if string.eq(item.label, "Delete") { kind = .Delete } else if !string.eq(item.label, "Search") { known = false }
        if known {
            let (glyph, glyph_error) = control.material_icon_button(a, key, t, kind, item.label, &item.action, .Plain, item.enabled, false)
            ret (glyph, glyph_error)
        }
    }
    if !item.enabled {
        let (dim, dim_error) = control.button(a, key, t, item.label, &item.action, options)
        ret (dim, dim_error)
    }
    let (worded, worded_error) = control.tinted_button(a, key, t, item.label, &item.action, color)
    ret (worded, worded_error)
}

fn bar_group(items: []const widget.Node) -> widget.Node {
    ret widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), items)
}

// v2 (D972, docs/ux/components/AppBar): full-bleed and square on `surface`
// (`surface-container` once scrolled, `secondary-container` contextual), with no
// divider or shadow, 4 in at the sides. At pointer density the row is 48 with 32
// icon actions and a `title-medium` title; at touch density it is 64 with 40
// actions and `title-large`. The title is one line cut with an ellipsis, 8 after
// the leading action (16 in with none), centred in the center-aligned bar;
// medium (112) and large (152) set it on its own line in `headline-small` and
// `headline-medium`, 16 in and 16 (28) above the bottom edge. Leading content is
// `on-surface`, trailing `on-surface-variant` (`on-secondary-container`
// contextual); actions stand 4 apart, at most three, the rest in a More menu:
// `more-vert` (keyed `key + 12`), its menu `key + 20`, items `key + 21 + index`.
// The contextual bar leads with Clear selection (`key + 1`) and says its title
// politely; Back, when named, leads as `arrow-back` (`key + 1`).
// (D1267) `options.offset` (the content's scroll) tints the bar and collapses a
// medium or large one to the small row as the page scrolls.
// (D1268) With `hides` it stands `shown` of its height, sliding away on scroll.
// (D1318) While a medium or large bar collapses, its headline cross-fades into
// the row's small title over the first 40 of travel (the row title out of the
// tree).
// (D1391) The contextual bar fades in with a 4 drop.
// (D1462) A disabled action at its group's outer end is hidden.
// ponytail: worded actions stay text buttons.
fn app_bar_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, leading: []const Action, trailing: []const Action, options: AppBarOptions, width: f32) -> (widget.Node, err) {
    if leading.len > 8usize || trailing.len > 8usize { ret (zero, TooLarge) }
    if t.tokens.profile == .Linux {
        let (starts, starts_error) = mem.alloc[widget.Node](a, leading.len + 1usize)
        if starts_error != ok { ret (zero, TooLarge) }
        let (ends, ends_error) = mem.alloc[widget.Node](a, trailing.len + 1usize)
        if ends_error != ok { ret (zero, TooLarge) }
        var n = 0usize
        var lead_count = leading.len
        if options.back_label.len > 0usize {
            let (back, back_error) = looks_e_draw.linux_back(a, key + 1u64, t, options.back_label, options.back)
            if back_error != ok { ret (zero, back_error) }
            starts[leading.len] = back
            lead_count = leading.len + 1usize
        }
        while n < leading.len {
            let (one, one_error) = bar_action(a, key + 2u64 + u64(n), t, &leading[n], style.color(t.tokens, .Text))
            if one_error != ok { ret (zero, one_error) }
            starts[n] = one
            n += 1usize
        }
        n = 0usize
        while n < trailing.len {
            let (one, one_error) = bar_action(a, key + 12u64 + u64(n), t, &trailing[n], style.color(t.tokens, .Text))
            if one_error != ok { ret (zero, one_error) }
            ends[n] = one
            n += 1usize
        }
        let (bar, bar_error) = linux_header_bar(a, key, t, title, options.subtitle, starts[0usize..lead_count], ends[0usize..trailing.len], options.end_inset, width)
        ret (bar, bar_error)
    }
    if t.tokens.profile == .CupertinoLike {
        let (cup, cup_error) = cupertino_nav_bar(a, key, t, title, leading, trailing, options, width)
        ret (cup, cup_error)
    }
    // The options' actions outlive the frame in the arena.
    let (held, held_error) = mem.alloc[widget.Submit](a, 3usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = options.clear
    held[1usize] = options.more
    held[2usize] = options.back
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var side = t.tokens.sizes.control_sm
    var glyph = t.tokens.sizes.icon_sm
    var row_height: f32 = 48.0
    var role: style.TextRole = .TitleMedium
    if touch {
        side = t.tokens.sizes.control_md
        glyph = t.tokens.sizes.icon_md
        row_height = 64.0
        role = .TitleLarge
    }
    let row_role = role
    var tall = options.size == .Medium || options.size == .Large
    var height = row_height
    var above: f32 = 16.0
    if options.size == .Medium {
        height = 112.0
        role = .HeadlineSmall
    }
    if options.size == .Large {
        height = 152.0
        role = .HeadlineMedium
        above = 28.0
    }
    // (D1267) A medium or large bar collapses with the page's `offset`: it loses
    // the offset's worth of height down to the small row, the headline fading as
    // it goes, and at the row it is the small bar; with reduced motion it snaps
    // at the collapse point.
    var fade: f32 = 1.0
    if tall && options.offset > 0.0 {
        let span = height - row_height
        var share: f32 = 1.0
        if span > 0.0 { share = options.offset / span }
        if share > 1.0 { share = 1.0 }
        if t.tokens.motion.reduced {
            share = 0.0
            if options.offset >= span { share = 1.0 }
        }
        height = height - span * share
        // (D1318) The headline gives way over the first 40 of travel.
        var crossed: f32 = options.offset / 40.0
        if crossed > 1.0 { crossed = 1.0 }
        if t.tokens.motion.reduced { crossed = share }
        fade = 1.0 - crossed
        if share >= 1.0 {
            tall = false
            role = row_role
        }
    }
    let contextual = options.contextual.len > 0usize
    var ground: style.ColorRole = .Background
    if options.scrolled || options.offset > 0.0 { ground = .SurfaceContainer }
    var ink = style.color(t.tokens, .OnSurface)
    var muted = style.color(t.tokens, .OnSurfaceVariant)
    var named = title
    if contextual {
        ground = .SecondaryContainer
        ink = style.color(t.tokens, .OnSecondaryContainer)
        muted = ink
        named = options.contextual
    }
    // The leading group.
    // (D1462, docs/ux/components/AppBar, action states) A disabled action is
    // hidden where its absence moves no other: at the outer end of its group (the
    // leading group's end, the trailing group's start); elsewhere it is dimmed.
    var lead_count = leading.len
    while lead_count > 0usize && !leading[lead_count - 1usize].enabled { lead_count -= 1usize }
    let backed = options.back_label.len > 0usize
    if contextual || backed { lead_count = 1usize }
    let (fronts, fronts_error) = mem.alloc[widget.Node](a, lead_count)
    if fronts_error != ok { ret (zero, TooLarge) }
    if contextual {
        let (clearing, clearing_error) = control.glyph_action(a, key + 1u64, t, .Cross, "Clear selection", &held[0usize], side, glyph, ink, true, 0u32, 0u32, 0u64)
        if clearing_error != ok { ret (zero, clearing_error) }
        fronts[0usize] = clearing
    } else {
        if backed {
            var kind: control.GlyphKind = .ArrowBack
            if options.closing { kind = .Cross }
            let (going, going_error) = control.glyph_action(a, key + 1u64, t, kind, options.back_label, &held[2usize], side, glyph, ink, !options.back_disabled, 0u32, 0u32, 0u64)
            if going_error != ok { ret (zero, going_error) }
            fronts[0usize] = going
        } else {
            var i = 0usize
            while i < lead_count {
                let (made, made_error) = bar_action(a, key + 1u64 + u64(i), t, &leading[i], ink)
                if made_error != ok { ret (zero, made_error) }
                fronts[i] = made
                i += 1usize
            }
        }
    }
    // The trailing group: three, then More over the rest.
    var shown = trailing.len
    let overflow = trailing.len > 3usize
    if overflow { shown = 3usize }
    var skipped = 0usize
    if !overflow {
        while skipped < shown && !trailing[skipped].enabled { skipped += 1usize }
    }
    var back_count = shown - skipped
    if overflow { back_count = shown + 1usize }
    if overflow && options.more_open { back_count = shown + 2usize }
    let (backs, backs_error) = mem.alloc[widget.Node](a, back_count)
    if backs_error != ok { ret (zero, TooLarge) }
    var j = skipped
    while j < shown {
        let (made, made_error) = bar_action(a, key + 9u64 + u64(j), t, &trailing[j], muted)
        if made_error != ok { ret (zero, made_error) }
        backs[j - skipped] = made
        j += 1usize
    }
    if overflow {
        let (rest, rest_error) = mem.alloc[overlay.MenuItem](a, trailing.len - shown)
        if rest_error != ok { ret (zero, TooLarge) }
        var k = 0usize
        while k < trailing.len - shown {
            let item = &trailing[shown + k]
            rest[k] = overlay.MenuItem { label: item.label, action: item.action, enabled: item.enabled }
            k += 1usize
        }
        var states = 0u32
        if options.more_open { states = accessibility.STATE_EXPANDED }
        let (more_node, more_error) = control.glyph_action(a, key + 12u64, t, .MoreVert, "More options", &held[1usize], side, glyph, muted, true, states, accessibility.ACTION_SHOW_MENU, key + 20u64)
        if more_error != ok { ret (zero, more_error) }
        backs[shown] = more_node
        let (menu_node, menu_error) = overlay.menu(a, key + 20u64, t, key + 12u64, "More options", rest[0usize..trailing.len - shown], options.more_open, &held[1usize])
        if menu_error != ok { ret (zero, menu_error) }
        if options.more_open { backs[shown + 1usize] = menu_node }
    }
    // The title, a heading of level 1 (said politely when contextual).
    var heading = control.text_options()
    heading.role = role
    heading.wrap = .None
    heading.ellipsis = "..."
    heading.max_lines = 1u32
    if options.size == .Center { heading.align = .Center }
    let (title_node, title_error) = control.colored_text(a, 0u64, named, t, heading, ink)
    if title_error != ok { ret (zero, title_error) }
    let (titled, titled_error) = mem.alloc[widget.Node](a, 1usize)
    if titled_error != ok { ret (zero, TooLarge) }
    titled[0usize] = title_node
    if options.headed { titled[0usize] = options.heading }
    var title_sem: widget.Semantics = zero
    title_sem.role = 25u8
    title_sem.label = named
    title_sem.level = 1u8
    if contextual { title_sem.live = 1u8 }
    var inset: f32 = 12.0
    if lead_count > 0usize { inset = 8.0 }
    if tall { inset = 12.0 }
    var end_inset: f32 = 8.0
    if options.size == .Center { end_inset = inset }
    var title_style = style.defaults()
    title_style.width = style.Length { Flex: 1.0 }
    let flat = style.Length { Px: 0.0 }
    var bottom = flat
    if tall { bottom = style.Length { Px: above } }
    title_style.padding = style.EdgeLengths { left: style.Length { Px: inset }, top: flat, right: style.Length { Px: end_inset }, bottom: bottom }
    if tall { title_style.opacity = fade }
    let title_box = widget.semantics(0u64, title_sem, title_style, titled[0usize..1usize])
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = bar_group(fronts[0usize..lead_count])
    parts[2usize] = bar_group(backs[0usize..back_count])
    var bar = control.sized_style(width, height)
    bar.background = paint.Brush { Solid: style.color(t.tokens, ground) }
    bar.overflow = .Clip
    let ends = style.Length { Px: 4.0 }
    bar.padding = style.EdgeLengths { left: ends, top: flat, right: ends, bottom: flat }
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    if tall {
        parts[1usize] = widget.spacer(0u64, 1.0)
        if fade < 1.0 {
            // (D1318) The row's small title, fading in as the headline fades out.
            var small = control.text_options()
            small.role = row_role
            small.wrap = .None
            small.ellipsis = "..."
            small.max_lines = 1u32
            let (small_node, small_error) = control.colored_text(a, 0u64, named, t, small, ink)
            if small_error != ok { ret (zero, small_error) }
            let (smalls, smalls_error) = mem.alloc[widget.Node](a, 1usize)
            if smalls_error != ok { ret (zero, TooLarge) }
            smalls[0usize] = small_node
            var small_style = style.defaults()
            small_style.width = style.Length { Flex: 1.0 }
            small_style.opacity = 1.0 - fade
            small_style.padding = style.EdgeLengths { left: style.Length { Px: inset }, top: flat, right: style.Length { Px: end_inset }, bottom: flat }
            var quiet: widget.Semantics = zero
            quiet.hidden = true
            parts[1usize] = widget.semantics(0u64, quiet, small_style, smalls[0usize..1usize])
        }
        var top_style = style.defaults()
        top_style.height = style.Length { Px: row_height }
        let (lines, lines_error) = mem.alloc[widget.Node](a, 3usize)
        if lines_error != ok { ret (zero, TooLarge) }
        lines[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, top_style, parts[0usize..3usize])
        lines[1usize] = widget.spacer(0u64, 1.0)
        lines[2usize] = title_box
        row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, bar, lines[0usize..3usize])
    } else {
        parts[1usize] = title_box
        row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bar, parts[0usize..3usize])
    }
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = named
    // (D1268) A bar that `hides` (compact only) stands `shown` (0..1) of its
    // height: slid up under a clip as the content scrolls down, back on any
    // upward scroll -- the caller eases `shown`. Hidden, it leaves the tree.
    if options.hides && options.shown < 1.0 {
        var share = options.shown
        if share < 0.0 { share = 0.0 }
        if t.tokens.motion.reduced { share = 0.0 }
        if share <= 0.0 { ret (widget.box(key, control.sized_style(width, 0.0), zero), ok) }
        let (slid, slid_error) = mem.alloc[widget.Node](a, 2usize)
        if slid_error != ok { ret (zero, TooLarge) }
        slid[1usize] = widget.semantics(0u64, sem, style.defaults(), row[0usize..1usize])
        slid[0usize] = widget.positioned(0u64, 0.0, 0.0 - height * (1.0 - share), style.defaults(), slid[1usize..2usize])
        var window = control.sized_style(width, height * share)
        window.overflow = .Clip
        ret (widget.stack(key, window, slid[0usize..1usize]), ok)
    }
    // (D1391, docs/ux/components/AppBar, contextual) Entering, the contextual bar
    // fades in from 4 above over `duration-medium-2` on
    // `ease-emphasized-decelerate` (kept on the bar, slot `key + 1048000`);
    // leaving, and under reduced motion, it changes at once.
    var context_goal: f32 = 0.0
    if contextual { context_goal = 1.0 }
    let entered = control.eased_emphasized(t, key, key + 1048000u64, context_goal, true, t.tokens.durations.medium2)
    if contextual && entered < 1.0 {
        let (easing, easing_error) = mem.alloc[widget.Node](a, 2usize)
        if easing_error != ok { ret (zero, TooLarge) }
        easing[0usize] = row[0usize]
        easing[1usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: 0.0, y: 0.0 - 4.0 * (1.0 - entered) } }, style.defaults(), easing[0usize..1usize])
        var faded = style.defaults()
        faded.opacity = entered
        row[0usize] = widget.box(0u64, faded, easing[1usize..2usize])
    }
    ret (widget.semantics(key, sem, style.defaults(), row[0usize..1usize]), ok)
}

// v2 (D972, docs/ux/components/AppBar, bottom): 80 tall and full-bleed on
// `surface-container`, 4 in at the start and 16 at the end; up to four actions
// (keyed `key + 1 + index`) in `on-surface-variant`, 4 apart, then the FAB (keyed
// `key + 9`; an empty label for none) at the end: 56 on `primary-container` with
// `radius-lg` and a 24 icon, casting no shadow. A group named `label`.
fn bottom_app_bar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, actions: []const Action, fab: *const Action, width: f32) -> (widget.Node, err) {
    if actions.len > 4usize { ret (zero, TooLarge) }
    if looks_y63.owns(t) {
        let (flat, flat_error) = mem.alloc[looks_y63.Act](a, actions.len)
        if flat_error != ok { ret (zero, TooLarge) }
        var k = 0usize
        while k < actions.len {
            flat[k] = looks_y63.Act { label: actions[k].label, action: &actions[k].action, enabled: actions[k].enabled }
            k += 1usize
        }
        let (made_bar, made_bar_error) = looks_y63.bottom_bar(a, key, t, label, flat, looks_y63.Act { label: fab.label, action: &fab.action, enabled: fab.enabled }, width)
        ret (made_bar, made_bar_error)
    }
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let (items, items_error) = mem.alloc[widget.Node](a, actions.len)
    if items_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < actions.len {
        let (made, made_error) = bar_action(a, key + 1u64 + u64(i), t, &actions[i], muted)
        if made_error != ok { ret (zero, made_error) }
        items[i] = made
        i += 1usize
    }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = bar_group(items[0usize..actions.len])
    parts[1usize] = widget.spacer(0u64, 1.0)
    var count = 2usize
    if fab.label.len > 0usize {
        var look = style.resolve(t.tokens, .Container, control.control_state(t, key + 9u64, true, false))
        look.elevation = 0u8
        look.radius = t.tokens.radii.lg
        look.custom_padding = true
        look.padding = 16.0
        look.padding_y = 16.0
        look.min_width = 56.0
        look.min_height = 56.0
        let icon_size = t.tokens.sizes.icon_md
        var picture = widget.box(0u64, control.sized_style(icon_size, icon_size), zero)
        let (mark, mark_error) = control.icon_square(a, look.foreground, .Edit, icon_size)
        if mark_error != ok { ret (zero, mark_error) }
        picture = mark
        if fab.icon.slot != 0u32 || fab.icon.generation != 0u32 { picture = widget.image(0u64, widget.Image { texture: fab.icon, fit: .Contain }, control.sized_style(icon_size, icon_size)) }
        let (button, button_error) = control.pressable(a, key + 9u64, t, 3u8, fab.label, look, true, false, &fab.action, picture)
        if button_error != ok { ret (zero, button_error) }
        parts[2usize] = button
        count = 3usize
    }
    var bar = control.sized_style(width, 80.0)
    bar.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
    let flat = style.Length { Px: 0.0 }
    bar.padding = style.EdgeLengths { left: style.Length { Px: 4.0 }, top: flat, right: style.Length { Px: 16.0 }, bottom: flat }
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bar, parts[0usize..count])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    ret (widget.semantics(key, sem, style.defaults(), row[0usize..1usize]), ok)
}

// Two words as one, in the arena (D972).
fn joined(a: *mem.Arena, first: str, second: str) -> (str, err) {
    let (bytes, bytes_error) = mem.alloc[u8](a, first.len + second.len)
    if bytes_error != ok { ret ("", TooLarge) }
    let n = control.copy_text(bytes, first)
    let m = control.copy_text(bytes[n..first.len + second.len], second)
    ret (bytes[0usize..n + m], ok)
}

// A toolbar: the actions as plain buttons in a row keyed `key + 1 + index`; a
// group named `label`. v2 (D944, docs/ux/components/Toolbar, docked): square on
// `surface-container`, 4 apart and 4 in at pointer density, 8 at touch density.
fn toolbar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const Action) -> (widget.Node, err) {
    if t.tokens.profile == .Windows {
        let (flat, flat_error) = windows_toolbar(a, key, t, label, items)
        ret (flat, flat_error)
    }
    var gap: f32 = 4.0
    if t.tokens.metrics.control_height > t.tokens.sizes.control_sm { gap = 8.0 }
    let (row, row_error) = spaced_row(a, key + 1u64, t, items, .Plain, gap, false)
    if row_error != ok { ret (zero, row_error) }
    var options = control.surface_options(t)
    options.background = .SurfaceContainer
    options.padding = gap
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = row
    let (sheet, sheet_error) = mem.alloc[widget.Node](a, 1usize)
    if sheet_error != ok { ret (zero, TooLarge) }
    sheet[0usize] = widget.box(0u64, control.surface_style(t, options), body[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    ret (widget.semantics(key, sem, style.defaults(), sheet[0usize..1usize]), ok)
}

// A status bar item (D971): its text, an optional 16 glyph, its tone (Error and
// Warning colour the glyph; anything else is `on-surface-variant`), whether it
// sits in the end group, an optional press (unset: a plain item), and a progress
// share for the meter item (below zero: none), and optional action tooltip.
// (D1238) `drop_order` ranks an end item for narrowing: 0 never drops, and a
// higher one drops before a lower one. (looks) `panel_width` fixes a Windows-look panel (0 hugs its text), `fills` takes the rest, `centered` centres its text.
type StatusItem = struct { text: str, glyph: control.GlyphKind, marked: bool, tone: control.StatusTone, end: bool, action: widget.Submit, progress: f32, tooltip: str, drop_order: u8, panel_width: f32, fills: bool, centered: bool }

// A plain text item at the start.
fn status_item(text: str) -> StatusItem {
    var out: StatusItem = zero
    out.text = text
    out.tone = .Neutral
    out.progress = 0.0 - 1.0
    ret out
}

// A status bar: the sections as items, the first (the message) at the start and
// the rest in the end group.
fn status_bar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, sections: []const str, width: f32) -> (widget.Node, err) {
    let (items, items_error) = mem.alloc[StatusItem](a, sections.len)
    if items_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < sections.len {
        items[i] = status_item(sections[i])
        items[i].end = i > 0usize
        i += 1usize
    }
    let (node, node_error) = status_bar_of(a, key, t, items[0usize..sections.len], false, width)
    ret (node, node_error)
}

// v2 (D971, docs/ux/components/StatusBar): full-bleed and square, 24 tall on
// `surface-container` (`primary-container` in a mode), 4 in at the ends; the start
// group, a spacer, then the end group. An item is 24 tall with 8 at its sides, an
// optional 16 glyph (in `error` or `warning` for those tones) 4 before its
// `body-small` text in `on-surface-variant` (`on-primary-container` in a mode), or
// a 48x4 fully rounded meter, `primary` on `secondary-container`, before its
// words; a pressable item (keyed `key + 1 + index`) is a button named by its text
// under the `state-hover` layer. Only the first item, the message, is a polite
// status named by its text. Pressable items share one roving Tab stop, with
// Left/Right and Home/End moving in visual order.
// (D1238) Narrower than its items, it drops end items by `drop_order` and the
// message ends in an ellipsis; (D1243) hovered, it shows its full text as a
// tooltip.
type StatusMove = struct { runtime: *widget.Runtime, keys: []const widget.Key, backward: bool, edge: bool }

fn status_move_fire(ctx: *void) -> err {
    let m = mem.cast[*StatusMove](ctx)
    var current = 0usize
    while current < m.keys.len {
        if widget.focus_within(m.runtime, m.keys[current]) { break }
        current += 1usize
    }
    if current == m.keys.len { ret ok }
    var next = current
    if m.edge {
        if m.backward { next = 0usize } else { next = m.keys.len - 1usize }
    } else if m.backward {
        if next > 0usize { next -= 1usize }
    } else if next + 1usize < m.keys.len {
        next += 1usize
    }
    ret widget.focus_key(m.runtime, m.keys[next])
}

fn status_bar_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, items: []const StatusItem, mode: bool, width: f32) -> (widget.Node, err) {
    if t.tokens.profile == .Windows && items.len > 0usize && items[0usize].drop_order == 77u8 {
        let (report, report_error) = windows_status_bar_report(a, key, t, items, width)
        ret (report, report_error)
    }
    if t.tokens.profile == .Windows {
        let (flat, flat_error) = windows_status_bar_of(a, key, t, items, width)
        ret (flat, flat_error)
    }
    var ground: style.ColorRole = .SurfaceContainer
    var ink = style.color(t.tokens, .OnSurfaceVariant)
    if mode {
        ground = .PrimaryContainer
        ink = style.color(t.tokens, .OnPrimaryContainer)
    }
    let cupertino = t.tokens.profile == .CupertinoLike
    // The macOS window's bottom bar: the window colour under a hairline, 12 pt text in the secondary label colour.
    if cupertino {
        ground = .SurfaceContainer
        ink = style.color(t.tokens, .TextMuted)
    }
    // The Linux look (worker l3): GtkActionBar, the headerbar colour under a 1 px line, Cantarell Regular body text, 6 px padding.
    let linux = t.tokens.profile == .Linux
    if linux {
        ground = .SurfaceContainerHigh
        ink = style.color(t.tokens, .Text)
    }
    let (starts, starts_error) = mem.alloc[widget.Node](a, items.len)
    if starts_error != ok { ret (zero, TooLarge) }
    let (ends, ends_error) = mem.alloc[widget.Node](a, items.len)
    if ends_error != ok { ret (zero, TooLarge) }
    let (action_keys, action_keys_error) = mem.alloc[widget.Key](a, items.len)
    if action_keys_error != ok { ret (zero, TooLarge) }
    // (D1238) Narrowing: each item's width -- its 16 of padding, its words, a 16
    // glyph or the 48 meter with the 4 between -- and, while the bar is wider than
    // `width`, the end item with the highest `drop_order` leaves; the message then
    // takes what is left and ends in an ellipsis.
    let (widths, widths_error) = mem.alloc[f32](a, items.len)
    if widths_error != ok { ret (zero, TooLarge) }
    let (dropped, dropped_error) = mem.alloc[bool](a, items.len)
    if dropped_error != ok { ret (zero, TooLarge) }
    var total: f32 = 8.0
    var measured = 0usize
    while measured < items.len {
        let (advance, _, _, metrics_error) = control.run_metrics(a, t, .BodySmall, items[measured].text)
        if metrics_error != ok { ret (zero, metrics_error) }
        var wide = 16.0 + advance
        if linux { wide = 6.0 + advance }
        if items[measured].progress >= 0.0 { wide += 52.0 } else if items[measured].marked { wide += 20.0 }
        widths[measured] = wide
        dropped[measured] = false
        total += wide
        measured += 1usize
    }
    while total > width {
        var worst = items.len
        var candidate = 0usize
        while candidate < items.len {
            let c = &items[candidate]
            if c.end && !dropped[candidate] && c.drop_order > 0u8 && (worst == items.len || c.drop_order > items[worst].drop_order) { worst = candidate }
            candidate += 1usize
        }
        if worst == items.len { break }
        dropped[worst] = true
        total -= widths[worst]
    }
    var action_count = 0usize
    var pass = 0usize
    while pass < 2usize {
        var at = 0usize
        while at < items.len {
            if !dropped[at] && items[at].end == (pass == 1usize) && widget.submit_set(items[at].action.invoke) {
                action_keys[action_count] = key + 1u64 + u64(at)
                action_count += 1usize
            }
            at += 1usize
        }
        pass += 1usize
    }
    var tab_key = 0u64
    if action_count > 0usize { tab_key = action_keys[0usize] }
    var active = 0usize
    while active < action_count {
        if widget.focus_within(t.runtime, action_keys[active]) { tab_key = action_keys[active] }
        active += 1usize
    }
    var s = 0usize
    var e = 0usize
    var i = 0usize
    while i < items.len {
        if dropped[i] {
            i += 1usize
            continue
        }
        let item = &items[i]
        let (bits, bits_error) = mem.alloc[widget.Node](a, 3usize)
        if bits_error != ok { ret (zero, TooLarge) }
        var n = 0usize
        if item.progress >= 0.0 {
            let (meters, meters_error) = mem.alloc[widget.Node](a, 1usize)
            if meters_error != ok { ret (zero, TooLarge) }
            var share = item.progress
            if share > 1.0 { share = 1.0 }
            var filled = control.sized_style(48.0 * share, 4.0)
            filled.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
            filled.radius = 2.0
            meters[0usize] = widget.box(0u64, filled, zero)
            var track = control.sized_style(48.0, 4.0)
            track.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) }
            track.radius = 2.0
            track.overflow = .Clip
            bits[n] = widget.box(0u64, track, meters[0usize..1usize])
            n += 1usize
        }
        if item.progress < 0.0 && item.marked {
            var tint = ink
            if item.tone == .Error { tint = style.color(t.tokens, .Error) }
            if item.tone == .Warning { tint = style.color(t.tokens, .Warning) }
            let (mark, mark_error) = control.stroked_glyph(a, tint, item.glyph, 16.0, 1.5)
            if mark_error != ok { ret (zero, mark_error) }
            bits[n] = mark
            n += 1usize
        }
        var small = control.text_options()
        small.role = .BodySmall
        small.wrap = .None
        if cupertino { small.size = 12.0 }
        if linux { small.role = .Body }
        let squeezed = i == 0usize && !item.end && total > width
        if squeezed {
            small.max_lines = 1u32
            small.ellipsis = "…"
            if t.tokens.profile == .MaterialLike { small.wrap = .Word }
        }
        var words = ink
        if t.tokens.profile == .MaterialLike && item.tone == .Error { words = style.color(t.tokens, .Error) }
        let (said, said_error) = control.colored_text(a, 0u64, item.text, t, small, words)
        if said_error != ok { ret (zero, said_error) }
        bits[n] = said
        if squeezed {
            // The words stand in the spare third slot so the clip does not hold itself.
            bits[2usize] = said
            let room = control.max_zero(widths[0usize] - (total - width) - 16.0)
            var clip = control.sized_style(room, 16.0)
            clip.overflow = .Clip
            bits[n] = widget.box(0u64, clip, bits[2usize..3usize])
        }
        n += 1usize
        var line_style = style.defaults()
        line_style.height = style.Length { Px: 16.0 }
        if linux { line_style.height = style.Length { Px: 19.0 } }
        let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, line_style, bits[0usize..n])
        var made = content
        if widget.submit_set(item.action.invoke) {
            let state = control.control_state(t, key + 1u64 + u64(i), true, false)
            var look = style.resolve(t.tokens, .Plain, state)
            look.background = control.with_alpha(ink, control.state_opacity(t, state))
            look.foreground = ink
            look.border_width = 0.0
            look.radius = 0.0
            if cupertino { look.radius = 5.0 }
            look.custom_padding = true
            look.padding = 8.0
            look.padding_y = 4.0
            look.min_height = 24.0
            look.min_width = 16.0
            let (built, pressed_error) = control.pressable(a, key + 1u64 + u64(i), t, 3u8, item.text, look, true, false, &item.action, content)
            if pressed_error != ok { ret (zero, pressed_error) }
            var pressed = built
            switch pressed.kind {
            case .Semantics as pressed_sem:
                var inset_sem = pressed_sem
                inset_sem.focus_inset = 3.0
                pressed.kind = widget.Kind { Semantics: inset_sem }
            default:
                pressed = built
            }
            made = pressed
            if key + 1u64 + u64(i) != tab_key {
                let (untabbed, untabbed_error) = untab_pressable(a, made)
                if untabbed_error != ok { ret (zero, untabbed_error) }
                made = untabbed
            }
            if item.tooltip.len > 0usize {
                let item_key = key + 1u64 + u64(i)
                let (tip, tip_error) = overlay.tooltip(a, key + 1000000u64 + u64(i), t, item_key, item.tooltip, overlay.tooltip_wanted(t, item_key))
                if tip_error != ok { ret (zero, tip_error) }
                let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
                if layers_error != ok { ret (zero, TooLarge) }
                layers[0usize] = made
                layers[1usize] = tip
                made = widget.stack(0u64, style.defaults(), layers[0usize..2usize])
            }
        } else {
            let (wraps, wraps_error) = mem.alloc[widget.Node](a, 1usize)
            if wraps_error != ok { ret (zero, TooLarge) }
            wraps[0usize] = content
            var item_style = style.defaults()
            item_style.height = style.Length { Px: 24.0 }
            made = widget.padded(0u64, 8.0, 4.0, 8.0, 4.0, item_style, wraps[0usize..1usize])
            if linux {
                item_style.height = style.Length { Px: 19.0 }
                made = widget.padded(0u64, 0.0, 0.0, 6.0, 0.0, item_style, wraps[0usize..1usize])
            }
            if i == 0usize {
                let (lives, lives_error) = mem.alloc[widget.Node](a, 1usize)
                if lives_error != ok { ret (zero, TooLarge) }
                lives[0usize] = made
                var live: widget.Semantics = zero
                live.role = 26u8
                live.label = item.text
                live.live = 1u8
                made = widget.semantics(0u64, live, style.defaults(), lives[0usize..1usize])
            }
            // (D1243) A squeezed message hovers (keyed `key + 1 + i`) and shows its
            // full text as a tooltip.
            if squeezed {
                let tip_key = key + 1u64 + u64(i)
                let (hovers, hovers_error) = mem.alloc[widget.Node](a, 1usize)
                if hovers_error != ok { ret (zero, TooLarge) }
                hovers[0usize] = made
                let hovering = widget.region(tip_key, widget.Region { gesture: zero, gestures: widget.GESTURE_HOVER, enabled: true, focusable: false }, style.defaults(), hovers[0usize..1usize])
                let (tip, tip_error) = overlay.tooltip(a, key + 1000000u64 + u64(i), t, tip_key, item.text, overlay.tooltip_wanted(t, tip_key))
                if tip_error != ok { ret (zero, tip_error) }
                let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
                if layers_error != ok { ret (zero, TooLarge) }
                layers[0usize] = hovering
                layers[1usize] = tip
                made = widget.stack(0u64, style.defaults(), layers[0usize..2usize])
            }
        }
        if item.end {
            ends[e] = made
            e += 1usize
        } else {
            starts[s] = made
            s += 1usize
        }
        i += 1usize
    }
    let (groups, groups_error) = mem.alloc[widget.Node](a, 3usize)
    if groups_error != ok { ret (zero, TooLarge) }
    groups[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), starts[0usize..s])
    groups[1usize] = widget.spacer(0u64, 1.0)
    groups[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), ends[0usize..e])
    var bar = control.sized_style(width, 24.0)
    if cupertino { bar = control.sized_style(width, 26.0) }
    bar.background = paint.Brush { Solid: style.color(t.tokens, ground) }
    let ends_pad = style.Length { Px: 4.0 }
    let flat = style.Length { Px: 0.0 }
    bar.padding = style.EdgeLengths { left: ends_pad, top: flat, right: ends_pad, bottom: flat }
    if linux {
        bar = control.sized_style(width, 32.0)
        bar.background = paint.Brush { Solid: style.color(t.tokens, ground) }
        let side = style.Length { Px: 6.0 }
        bar.padding = style.EdgeLengths { left: side, top: style.Length { Px: 1.0 }, right: style.Length { Px: 0.0 }, bottom: flat }
    }
    let (boxed, boxed_error) = mem.alloc[widget.Node](a, 2usize)
    if boxed_error != ok { ret (zero, TooLarge) }
    boxed[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bar, groups[0usize..3usize])
    if linux {
        let (piled, piled_error) = mem.alloc[widget.Node](a, 2usize)
        if piled_error != ok { ret (zero, TooLarge) }
        piled[0usize] = boxed[0usize]
        var rule = control.sized_style(width, 1.0)
        var line_ink = style.hex_raw(0xE1E1E1u32)
        if t.tokens.palette == .Dark { line_ink = style.hex_raw(0x1F1F1Fu32) }
        rule.background = paint.Brush { Solid: line_ink }
        piled[1usize] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), control.mem_one_node(a, widget.box(0u64, rule, zero)))
        boxed[0usize] = widget.stack(0u64, control.sized_style(width, 32.0), piled[0usize..2usize])
    }
    if cupertino {
        let (piled, piled_error) = mem.alloc[widget.Node](a, 2usize)
        if piled_error != ok { ret (zero, TooLarge) }
        piled[0usize] = boxed[0usize]
        var hair = control.sized_style(width, 0.5)
        hair.background = paint.Brush { Solid: style.cupertino_separator(t.tokens) }
        piled[1usize] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), control.mem_one_node(a, widget.box(0u64, hair, zero)))
        boxed[0usize] = widget.stack(0u64, control.sized_style(width, 26.0), piled[0usize..2usize])
    }
    var layer = 0usize
    if action_count > 0usize {
        let (moves, moves_error) = mem.alloc[StatusMove](a, 4usize)
        if moves_error != ok { ret (zero, TooLarge) }
        let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 4usize)
        if shortcuts_error != ok { ret (zero, TooLarge) }
        var move = 0usize
        while move < 4usize {
            moves[move] = StatusMove { runtime: t.runtime, keys: action_keys[0usize..action_count], backward: move == 0usize || move == 2usize, edge: move >= 2usize }
            move += 1usize
        }
        shortcuts[0usize] = widget.Shortcut { key: 37u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&moves[0usize]), invoke: status_move_fire } }
        shortcuts[1usize] = widget.Shortcut { key: 39u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&moves[1usize]), invoke: status_move_fire } }
        shortcuts[2usize] = widget.Shortcut { key: 36u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&moves[2usize]), invoke: status_move_fire } }
        shortcuts[3usize] = widget.Shortcut { key: 35u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&moves[3usize]), invoke: status_move_fire } }
        boxed[1usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..4usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), boxed[0usize..1usize])
        layer = 1usize
    }
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = "Status bar"
    ret (widget.semantics(key, sem, style.defaults(), boxed[layer..layer + 1usize]), ok)
}

// A navigation stack: the top of `titles` and `pages` (the same length, the last
// the top) under an app bar (keyed `key + 1`) with a back button (keyed `key + 2`)
// while there is somewhere to go back to, firing `pop`; Escape -- and so the
// host's back gesture -- pops the same way. The page is a group (keyed `key + 3`)
// named by its title.
fn navigation_stack(a: *mem.Arena, key: widget.Key, t: *const control.Theme, titles: []const str, pages: []const widget.Node, pop: *const widget.Submit, width: f32) -> (widget.Node, err) {
    var none: []const widget.Submit = zero
    let (made, made_error) = navigation_stack_of(a, key, t, titles, pages, pop, none, width)
    ret (made, made_error)
}

// A backable scope: Escape, Alt+Left and Command+[ share the caller-owned action.
fn back_scope(a: *mem.Arena, key: widget.Key, content: widget.Node, back: widget.Submit) -> (widget.Node, err) {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = content
    let (keys, keys_error) = mem.alloc[widget.Shortcut](a, 3usize)
    if keys_error != ok { ret (zero, TooLarge) }
    var alt: input.Modifiers = zero
    alt.alt = true
    keys[0usize] = widget.Shortcut { key: 37u32, modifiers: alt, action: back }
    var command: input.Modifiers = zero
    command.meta = true
    keys[1usize] = widget.Shortcut { key: 219u32, modifiers: command, action: back }
    keys[2usize] = widget.Shortcut { key: 91u32, modifiers: command, action: back }
    ret (widget.scope(key, widget.Scope { traps_focus: false, shortcuts: keys[0usize..3usize], default_action: zero, cancel_action: back, keys: zero }, style.defaults(), held[0usize..1usize]), ok)
}

// (D1272) A stack page's discard guard: while `dirty`, Back, Escape and Alt+Left
// ask through `request_discard`; `discard_open` shows the question.
type StackGuard = struct { dirty: bool, discard_open: bool, request_discard: widget.Submit, keep_editing: widget.Submit }

// (D1272, docs/ux/components/NavigationStack, discard) `navigation_stack_of` with
// the top page's guard: while it is dirty every pop asks instead, and while the
// question is open the shared alert (keyed `key + 16`) says "Discard changes
// to <page>?" with Keep editing (`keep_editing`) and Discard, destructive, which
// pops.
fn navigation_stack_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, titles: []const str, pages: []const widget.Node, pop: *const widget.Submit, jumps: []const widget.Submit, width: f32, guard: StackGuard) -> (widget.Node, err) {
    if !guard.dirty || titles.len < 2usize {
        let (plain, plain_error) = navigation_stack_of(a, key, t, titles, pages, pop, jumps, width)
        ret (plain, plain_error)
    }
    let (asks, asks_error) = mem.alloc[widget.Submit](a, 1usize)
    if asks_error != ok { ret (zero, TooLarge) }
    asks[0usize] = guard.request_discard
    let (stack, stack_error) = navigation_stack_of(a, key, t, titles, pages, &asks[0usize], jumps, width)
    if stack_error != ok || !guard.discard_open { ret (stack, stack_error) }
    let (front, front_error) = joined(a, "Discard changes to ", titles[titles.len - 1usize])
    if front_error != ok { ret (zero, front_error) }
    let (prompt, prompt_error) = joined(a, front, "?")
    if prompt_error != ok { ret (zero, prompt_error) }
    let (buttons, buttons_error) = mem.alloc[overlay.DialogButton](a, 2usize)
    if buttons_error != ok { ret (zero, TooLarge) }
    buttons[0usize] = overlay.DialogButton { label: "Keep editing", action: guard.keep_editing, kind: .Cancel }
    buttons[1usize] = overlay.DialogButton { label: "Discard", action: *pop, kind: .Destructive }
    let (alert, alert_error) = overlay.alert_dialog(a, key + 16u64, t, prompt, "Your changes will be lost.", buttons[0usize..2usize], true)
    if alert_error != ok { ret (zero, alert_error) }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = stack
    layers[1usize] = alert
    ret (widget.box(0u64, style.defaults(), layers[0usize..2usize]), ok)
}

// (D1271) A stack's memory: its depth last frame and who pushed each level.
// (D1499) `left_from` is the depth a pop left, so its page can be built again
// while it slides away.
type StackCell = struct { depth: usize, pushers: [16]widget.Key, popped: bool, left_from: usize }

fn stack_cell(t: *const control.Theme, key: widget.Key) -> (*StackCell, bool) {
    var none: *StackCell = zero
    if mem.address_of(t.runtime) == 0usize { ret (none, false) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (none, false) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (none, false) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: StackCell = zero
    let (kept, _, kept_error) = widget.state[StackCell](&build, key, fresh)
    if kept_error != ok { ret (none, false) }
    ret (kept, true)
}

// (D1319) A stack's depth eased, kept on the stack. (D1445) A push eases over
// `duration-medium-2` on `ease-emphasized-decelerate`, a pop over
// `duration-medium-1` on `ease-emphasized-accelerate`.
fn eased_on_depth(t: *const control.Theme, key: widget.Key, depth: usize, popping: bool) -> f32 {
    var millis = t.tokens.durations.medium2
    if popping { millis = t.tokens.durations.medium1 }
    ret control.eased_emphasized(t, key, key + 1048576u64, f32(depth), false, millis)
}

// v2 (D972, docs/ux/components/NavigationStack): the top page fills on `surface`
// under the v2 app bar (48 with `title-medium` at pointer density, 64 with
// `title-large` at touch), led while there is a page beneath by Back: an
// `arrow-back` icon action in `on-surface` named "Back to <the page beneath>".
// With `jumps` (one a level) on a pointer host three or more levels deep,
// breadcrumbs (keyed `key + 4`, the ancestors jumping to their levels) stand in
// the bar in place of the title.
// Alt+Left and Command+[ share Back and Escape's pop action.
// (D1271) The stack keeps, across frames, its depth and the key that held the
// focus when each page was pushed: on a push the focus moves to the new page's
// Back (keyed `key + 2`; its heading is not focusable), and on a pop it returns
// to the element that pushed the page.
// (D1272) `navigation_stack_with` guards a dirty page's pop.
// (D1319) A push slides the new page in from the end over `duration-medium-2`;
// a pop slides the page beneath back from 30% towards the start; reduced motion
// shows it at once.
// (D1499) `navigation_stack_leaving` draws the page a pop leaves.
// ponytail: no predictive back; the page beneath is not kept in the tree, so its
// scroll is the caller's.
fn navigation_stack_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, titles: []const str, pages: []const widget.Node, pop: *const widget.Submit, jumps: []const widget.Submit, width: f32) -> (widget.Node, err) {
    var no_leaving: PageBuilder = zero
    let (made, made_error) = navigation_stack_core(a, key, t, titles, pages, pop, jumps, width, no_leaving)
    ret (made, made_error)
}

// (D1499, docs/ux/components/NavigationStack, motion) The stack with the page a
// pop leaves: built by `leaving` (its `ctx` not null) for its index (the level it stood at) while the
// pop runs, it slides out to the end over the revealed page's parallax.
fn navigation_stack_leaving(a: *mem.Arena, key: widget.Key, t: *const control.Theme, titles: []const str, pages: []const widget.Node, pop: *const widget.Submit, jumps: []const widget.Submit, width: f32, leaving: PageBuilder) -> (widget.Node, err) {
    let (made, made_error) = navigation_stack_core(a, key, t, titles, pages, pop, jumps, width, leaving)
    ret (made, made_error)
}

fn navigation_stack_core(a: *mem.Arena, key: widget.Key, t: *const control.Theme, titles: []const str, pages: []const widget.Node, pop: *const widget.Submit, jumps: []const widget.Submit, width: f32, leaving: PageBuilder) -> (widget.Node, err) {
    if titles.len != pages.len || titles.len == 0usize { ret (zero, TooLarge) }
    let top = titles.len - 1usize
    let (cell, has_cell) = stack_cell(t, key)
    var popping = false
    var left_from = titles.len
    if has_cell {
        // (D1445) Which way the depth last moved, so the ease keeps its duration.
        if titles.len != cell.depth { cell.popped = titles.len < cell.depth }
        if titles.len < cell.depth { cell.left_from = cell.depth }
        if cell.popped && cell.left_from > titles.len { left_from = cell.left_from }
        popping = cell.popped
        if cell.depth > 0usize && titles.len > cell.depth {
            let (pusher, has_pusher) = widget.focused_key(t.runtime)
            if has_pusher && cell.depth - 1usize < 16usize { cell.pushers[cell.depth - 1usize] = pusher }
            let moved = widget.focus_key(t.runtime, key + 2u64)
            if moved != ok { ret (zero, moved) }
        }
        if titles.len < cell.depth && top < 16usize && cell.pushers[top] != 0u64 {
            let returned = widget.focus_key(t.runtime, cell.pushers[top])
            if returned != ok { ret (zero, returned) }
        }
        cell.depth = titles.len
    }
    var bar_options = app_bar_options()
    if top > 0usize {
        let (named, named_error) = joined(a, "Back to ", titles[top - 1usize])
        if named_error != ok { ret (zero, named_error) }
        bar_options.back_label = named
        bar_options.back = *pop
        if t.tokens.profile == .CupertinoLike { bar_options.back_label = titles[top - 1usize] }
    }
    let pointer = t.tokens.metrics.control_height <= t.tokens.sizes.control_sm
    if pointer && top >= 2usize && jumps.len == titles.len {
        let (trail, trail_error) = breadcrumbs(a, key + 4u64, t, "Location", titles, jumps)
        if trail_error != ok { ret (zero, trail_error) }
        bar_options.heading = trail
        bar_options.headed = true
    }
    var nothing: []const Action = zero
    let (bar, bar_error) = app_bar_of(a, key + 1u64, t, titles[top], nothing, nothing, bar_options, width)
    if bar_error != ok { ret (zero, bar_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = bar
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = pages[top]
    var page_sem: widget.Semantics = zero
    page_sem.role = 2u8
    page_sem.label = titles[top]
    var grow = style.defaults()
    grow.width = style.Length { Px: width }
    grow.height = style.Length { Flex: 1.0 }
    grow.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    parts[1usize] = widget.semantics(key + 3u64, page_sem, grow, body[0usize..1usize])
    // (D1319) The page slides as the depth eases to its new value: still to come
    // on a push (from the end), past on a pop (a 30% parallax from the start).
    let depth_now = eased_on_depth(t, key, titles.len, popping)
    let left = f32(titles.len) - depth_now
    // ponytail: the slide's wrapper stands only while the page moves, so content
    // focused inside the page is remade when the slide ends (the Back that takes
    // the focus is in the bar, outside it); always wrapping moved the page's layout.
    if left != 0.0 {
        var dx = left * width
        if left < 0.0 { dx = left * width * 0.3 }
        if t.tokens.direction == .RightToLeft { dx = 0.0 - dx }
        let (slid, slid_error) = mem.alloc[widget.Node](a, 1usize)
        if slid_error != ok { ret (zero, TooLarge) }
        slid[0usize] = parts[1usize]
        parts[1usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: dx, y: 0.0 } }, grow, slid[0usize..1usize])
        // (D1499) Popping, the page left slides from its place out to the end,
        // over the revealed page (keyed `key + 5`).
        if left < 0.0 && left_from > titles.len && mem.address_of(leaving.ctx) != 0usize {
            let levels = f32(left_from - titles.len)
            let (left_page, left_page_error) = leaving.build(leaving.ctx, a, left_from - 1usize)
            if left_page_error != ok { ret (zero, left_page_error) }
            var out_dx = (1.0 + left / levels) * width
            if t.tokens.direction == .RightToLeft { out_dx = 0.0 - out_dx }
            let (both, both_error) = mem.alloc[widget.Node](a, 4usize)
            if both_error != ok { ret (zero, TooLarge) }
            both[2usize] = left_page
            both[3usize] = widget.box(key + 5u64, grow, both[2usize..3usize])
            both[0usize] = parts[1usize]
            both[1usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: out_dx, y: 0.0 } }, grow, both[3usize..4usize])
            parts[1usize] = widget.stack(0u64, grow, both[0usize..2usize])
        }
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    var clipped = style.defaults()
    clipped.overflow = .Clip
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, clipped, parts[0usize..2usize])
    if top > 0usize {
        let (backed, backed_error) = back_scope(a, key, column[0usize], *pop)
        ret (backed, backed_error)
    }
    var shortcuts: []const widget.Shortcut = zero
    ret (widget.scope(key, widget.Scope { traps_focus: false, shortcuts: shortcuts, default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), column[0usize..1usize]), ok)
}

// The form the top-level destinations take at a width: a bar along the bottom on
// a compact screen, a narrow rail at medium width, a sidebar with room for the
// labels when expanded (§3.7). v2 (D973, docs/ux/components/DestinationBar): the
// bar under 600, the rail from 600 and the sidebar from 1200.
type DestinationForm = enum u8 { Bottom, Rail, Sidebar }

fn destination_form(width: f32) -> DestinationForm {
    if width < 600.0 { ret .Bottom }
    if width < 1200.0 { ret .Rail }
    ret .Sidebar
}

// A destination (D973): its label, an optional drawn icon (`pictured`), a badge
// (a count or a word; `dot` for a dot on the icon), and the section heading it
// starts (a sidebar or a drawer draws a divider and the heading before it).
type Destination = struct { label: str, glyph: control.GlyphKind, pictured: bool, badge: str, dot: bool, section: str }

fn destination(label: str) -> Destination {
    var out: Destination = zero
    out.label = label
    ret out
}

fn destinations_of(a: *mem.Arena, labels: []const str) -> ([]Destination, err) {
    let (items, items_error) = mem.alloc[Destination](a, labels.len)
    if items_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < labels.len {
        items[i] = destination(labels[i])
        i += 1usize
    }
    ret (items[0usize..labels.len], ok)
}

// A destination's name (D973): its label and its badge's meaning ("Builds, 3";
// a dot is "new").
fn destination_name(a: *mem.Arena, item: *const Destination) -> (str, err) {
    if item.dot {
        let (named, named_error) = control.badge_name(a, item.label, "new")
        ret (named, named_error)
    }
    if item.badge.len > 0usize {
        let (counted, counted_error) = control.badge_name(a, item.label, item.badge)
        ret (counted, counted_error)
    }
    ret (item.label, ok)
}

type DestinationPick = struct { action: widget.Submit, runtime: *widget.Runtime, focus: widget.Key }

fn destination_pick_fire(ctx: *void) -> err {
    let p = mem.cast[*DestinationPick](ctx)
    let picked = widget.fire_submit(p.action)
    if picked != ok { ret picked }
    ret widget.focus_key(p.runtime, p.focus)
}

fn destination_actions(a: *mem.Arena, first: widget.Key, t: *const control.Theme, picks: []const widget.Submit, selected: usize) -> ([]widget.Submit, usize, err) {
    let (contexts, contexts_error) = mem.alloc[DestinationPick](a, picks.len)
    if contexts_error != ok { ret (zero, 0usize, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, picks.len)
    if actions_error != ok { ret (zero, 0usize, TooLarge) }
    var tab_stop = selected
    if tab_stop >= picks.len { tab_stop = 0usize }
    var i = 0usize
    while i < picks.len {
        if widget.focus_within(t.runtime, first + u64(i)) { tab_stop = i }
        contexts[i] = DestinationPick { action: picks[i], runtime: t.runtime, focus: first + u64(i) }
        actions[i] = widget.Submit { ctx: mem.cast[*void](&contexts[i]), invoke: destination_pick_fire }
        i += 1usize
    }
    ret (actions[0usize..picks.len], tab_stop, ok)
}

type DestinationMove = struct { runtime: *widget.Runtime, first: widget.Key, count: usize, backward: bool, edge: bool }

fn destination_move_fire(ctx: *void) -> err {
    let m = mem.cast[*DestinationMove](ctx)
    var current = 0usize
    while current < m.count {
        if widget.focus_within(m.runtime, m.first + u64(current)) { break }
        current += 1usize
    }
    if current == m.count { ret ok }
    var next_index = current
    if m.edge {
        if m.backward { next_index = 0usize } else { next_index = m.count - 1usize }
    } else if m.backward {
        if next_index > 0usize { next_index -= 1usize }
    } else if next_index + 1usize < m.count {
        next_index += 1usize
    }
    ret widget.focus_key(m.runtime, m.first + u64(next_index))
}

fn destination_tab_list(a: *mem.Arena, key: widget.Key, t: *const control.Theme, form: DestinationForm, picks: []const widget.Submit, direct_keys: bool, sem: widget.Semantics, body: widget.Node) -> (widget.Node, err) {
    let (moves, moves_error) = mem.alloc[DestinationMove](a, 4usize)
    if moves_error != ok { ret (zero, TooLarge) }
    var direct = 0usize
    if direct_keys && t.tokens.metrics.control_height <= t.tokens.sizes.control_sm {
        direct = picks.len
        if direct > 9usize { direct = 9usize }
    }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 4usize + direct)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    let horizontal = form == .Bottom
    var previous = 38u32
    var next = 40u32
    if horizontal {
        previous = 37u32
        next = 39u32
    }
    moves[0usize] = DestinationMove { runtime: t.runtime, first: key + 1u64, count: picks.len, backward: true, edge: false }
    moves[1usize] = DestinationMove { runtime: t.runtime, first: key + 1u64, count: picks.len, backward: false, edge: false }
    moves[2usize] = DestinationMove { runtime: t.runtime, first: key + 1u64, count: picks.len, backward: true, edge: true }
    moves[3usize] = DestinationMove { runtime: t.runtime, first: key + 1u64, count: picks.len, backward: false, edge: true }
    shortcuts[0usize] = widget.Shortcut { key: previous, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&moves[0usize]), invoke: destination_move_fire } }
    shortcuts[1usize] = widget.Shortcut { key: next, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&moves[1usize]), invoke: destination_move_fire } }
    shortcuts[2usize] = widget.Shortcut { key: 36u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&moves[2usize]), invoke: destination_move_fire } }
    shortcuts[3usize] = widget.Shortcut { key: 35u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&moves[3usize]), invoke: destination_move_fire } }
    var ctrl: input.Modifiers = zero
    ctrl.control = true
    var i = 0usize
    while i < direct {
        shortcuts[4usize + i] = widget.Shortcut { key: 49u32 + u32(i), modifiers: ctrl, action: picks[i] }
        i += 1usize
    }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = body
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..4usize + direct], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), held[0usize..1usize])
    ret (widget.semantics(key, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

// The destinations as tabs keyed `key + 1 + index`, the current one selected and
// each firing its own pick: a row when the form is the bottom bar, a column
// otherwise. A tab list in the tree. The caller places it where the form says
// and lays the content out beside or above it; the width or the height it takes
// is `extent`. The v2 forms of D973 below over labels alone.
fn destination_bar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, labels: []const str, selected: usize, picks: []const widget.Submit, form: DestinationForm, extent: f32) -> (widget.Node, err) {
    let (items, items_error) = destinations_of(a, labels)
    if items_error != ok { ret (zero, items_error) }
    let (made, made_error) = destination_bar_of(a, key, t, items, selected, picks, form, extent)
    ret (made, made_error)
}

// Drawer and sidebar rows (D973): each destination a row keyed `first + index`,
// `height` tall and `width` wide, `start` and `end` in, fully rounded; its 24
// icon and `label-large` label 12 apart in `on-surface-variant`, a trailing
// badge word in the same colour, the active row `secondary-container` with
// `on-secondary-container` content, under the content's state layer. A section
// starts with a 1px `outline-variant` divider (16 at the sides, 8 above and
// below; none before the first) and its `label-medium` heading in
// `on-surface-variant`, 16 in, 16 above and 8 below.
fn items_y63(a: *mem.Arena, items: []const Destination) -> ([]looks_y63.Item, err) {
    let (out, out_error) = mem.alloc[looks_y63.Item](a, items.len)
    if out_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < items.len {
        out[i] = looks_y63.Item { label: items[i].label, glyph: items[i].glyph, pictured: items[i].pictured, badge: items[i].badge, dot: items[i].dot, section: items[i].section }
        i += 1usize
    }
    ret (out, ok)
}

fn destination_rows(a: *mem.Arena, first: widget.Key, t: *const control.Theme, items: []const Destination, selected: usize, picks: []const widget.Submit, tab_stop: usize, height: f32, start: f32, end: f32, width: f32) -> ([]widget.Node, err) {
    if looks_y63.owns(t) {
        let (flat, flat_error) = items_y63(a, items)
        if flat_error != ok { ret (zero, flat_error) }
        let (made, made_error) = looks_y63.rows(a, first, t, flat, selected, picks, tab_stop, width)
        ret (made, made_error)
    }
    let (rows, rows_error) = mem.alloc[widget.Node](a, 3usize * items.len)
    if rows_error != ok { ret (zero, TooLarge) }
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    var n = 0usize
    var i = 0usize
    while i < items.len {
        let item = &items[i]
        if item.section.len > 0usize {
            if n > 0usize {
                var line = style.defaults()
                line.width = style.Length { Percent: 100.0 }
                line.height = style.Length { Px: t.tokens.sizes.divider }
                line.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
                let (lines, lines_error) = mem.alloc[widget.Node](a, 1usize)
                if lines_error != ok { ret (zero, TooLarge) }
                lines[0usize] = widget.box(0u64, line, zero)
                var ruled = style.defaults()
                ruled.width = style.Length { Px: width }
                rows[n] = widget.padded(0u64, 16.0, 8.0, 16.0, 8.0, ruled, lines[0usize..1usize])
                n += 1usize
            }
            var heading = control.text_options()
            heading.role = .LabelMedium
            heading.wrap = .None
            let (said, said_error) = control.colored_text(a, 0u64, item.section, t, heading, muted)
            if said_error != ok { ret (zero, said_error) }
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = said
            var head_sem: widget.Semantics = zero
            head_sem.role = 25u8
            head_sem.label = item.section
            head_sem.level = 2u8
            let (heads, heads_error) = mem.alloc[widget.Node](a, 1usize)
            if heads_error != ok { ret (zero, TooLarge) }
            heads[0usize] = widget.padded(0u64, 16.0, 16.0, 16.0, 8.0, style.defaults(), held[0usize..1usize])
            rows[n] = widget.semantics(0u64, head_sem, style.defaults(), heads[0usize..1usize])
            n += 1usize
        }
        let chosen = i == selected
        let row_key = first + u64(i)
        let state = control.control_state(t, row_key, true, chosen)
        var ink = muted
        var look = style.resolve(t.tokens, .Plain, state)
        look.background = control.with_alpha(ink, control.state_opacity(t, state))
        if chosen {
            ink = style.color(t.tokens, .OnSecondaryContainer)
            look.background = style.layer(style.color(t.tokens, .SecondaryContainer), ink, control.state_opacity(t, state))
        }
        look.foreground = ink
        look.border_width = 0.0
        look.opacity = 1.0
        look.radius = height * 0.5
        if t.tokens.profile == .MaterialLike && state.focus_visible {
            look.border_width = 3.0
            look.border = style.color(t.tokens, .FocusRing)
        }
        look.custom_padding = true
        look.padding = end
        look.padding_start = start
        look.padding_y = 0.0
        look.min_height = height
        look.min_width = width
        let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
        if parts_error != ok { ret (zero, TooLarge) }
        var p = 0usize
        if item.pictured {
            // (D1530) The selected destination's icon is its filled "on" form.
            let (icon, icon_error) = control.icon_square_of(a, ink, item.glyph, 24.0, chosen, style.color(t.tokens, .SecondaryContainer))
            if icon_error != ok { ret (zero, icon_error) }
            parts[p] = icon
            p += 1usize
        }
        var caption = control.text_options()
        caption.role = .LabelLarge
        caption.wrap = .None
        caption.ellipsis = "..."
        caption.max_lines = 1u32
        let (label_node, label_error) = control.colored_text(a, 0u64, item.label, t, caption, ink)
        if label_error != ok { ret (zero, label_error) }
        parts[p] = label_node
        p += 1usize
        parts[p] = widget.spacer(0u64, 1.0)
        p += 1usize
        if item.badge.len > 0usize && !item.dot {
            let (count_node, count_error) = control.colored_text(a, 0u64, item.badge, t, caption, ink)
            if count_error != ok { ret (zero, count_error) }
            parts[p] = count_node
            p += 1usize
        }
        var line_style = style.defaults()
        line_style.width = style.Length { Px: control.max_zero(width - start - end) }
        line_style.height = style.Length { Px: height }
        let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 12.0 }, line_style, parts[0usize..p])
        let (named, named_error) = destination_name(a, item)
        if named_error != ok { ret (zero, named_error) }
        var states = 0u32
        if chosen { states = accessibility.STATE_CURRENT }
        let (row, row_error) = control.pressable_states(a, row_key, t, 19u8, named, look, true, chosen, states, 0u32, 0u64, &picks[i], content)
        if row_error != ok { ret (zero, row_error) }
        var placed = row
        if tab_stop < items.len && i != tab_stop {
            let (untabbed, untabbed_error) = untab_pressable(a, row)
            if untabbed_error != ok { ret (zero, untabbed_error) }
            placed = untabbed
        }
        rows[n] = placed
        n += 1usize
        i += 1usize
    }
    ret (rows[0usize..n], ok)
}

// v2 (D973, docs/ux/components/DestinationBar). The bar: 80 tall and `extent`
// wide on `surface-container`, 12 above, 16 below and 8 at the sides, the
// destinations sharing the width. The rail: `extent` (80) wide on `surface`, 16
// above, the destinations 12 apart. A bar or rail destination is its icon in a
// 32 tall fully rounded pill (64 wide in the bar, 56 in the rail) over its
// `label-medium` label, 4 apart and centred; at rest both are
// `on-surface-variant`, active the pill is `secondary-container` with the icon in
// `on-secondary-container` and the label `on-surface`; the state layer rides on
// the pill; a badge is D971's count (or dot) on the icon. With no icon the label
// stands in the pill. The sidebar: `extent` (240-360) wide on
// `surface-container-low`, 12 in, its destinations 40 tall rows (56 touch) of
// `destination_rows`, 16 in and 24 at the end. Every destination is a tab named
// by its label and badge, the active one Selected and Current, in a tab list
// named "Main". The current or focused destination is the bar's one Tab stop;
// Left/Right in the bottom bar or Up/Down in the rail and sidebar move focus,
// Home and End jump, the pressable's Enter and Space activate it, and pointer
// density binds Ctrl+1 through Ctrl+9 directly to the matching destination.
// (D1266) `destination_bar_with` adds the rail's menu button and FAB and the
// sidebar's header.
// (D1317) A newly active pill fills from its centre outwards over
// `duration-medium-1` (the fill keyed `key + 1 + index + 1048576`); reduced
// motion shows it at once.
// (D1376) The fill grows on `ease-emphasized-decelerate`.
// (D1450) `destination_bar_hiding` hides the bottom bar on scroll.
// ponytail: tabs rather than links in a navigation landmark (the spec allows
// tabs where the content changes without a URL).
// (D1266) A destination bar's extras: the rail's `menu` button (firing `menu`,
// which opens the modal drawer) and its FAB (`fab`, the caller's 56 button), and
// the sidebar's `header` (the app or workspace name).
type DestinationExtras = struct { menu: *const widget.Submit, fab: widget.Node, has_fab: bool, header: str }

// (D1266, docs/ux/components/DestinationBar, rail and sidebar extras) The bar
// with its extras above the destinations, outside the tab list: on the rail a 48
// round `menu` icon button named "Open navigation" (keyed `key + 4096`) and the
// FAB, 8 apart and 8 above the destinations, centred in the rail on `surface`;
// on the sidebar the header in `title-medium` `on-surface`, 16 in, 16 above
// and 8 below on `surface-container-low`. The bottom bar has none.
fn destination_bar_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, items: []const Destination, selected: usize, picks: []const widget.Submit, form: DestinationForm, extent: f32, extras: DestinationExtras) -> (widget.Node, err) {
    let (bar, bar_error) = destination_bar_of(a, key, t, items, selected, picks, form, extent)
    if bar_error != ok || form == .Bottom { ret (bar, bar_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    var top = style.defaults()
    top.width = style.Length { Px: extent }
    if form == .Sidebar {
        if extras.header.len == 0usize { ret (bar, ok) }
        var head = control.text_options()
        head.role = .TitleMedium
        head.wrap = .None
        head.ellipsis = "..."
        head.max_lines = 1u32
        let (said, said_error) = control.colored_text(a, 0u64, extras.header, t, head, style.color(t.tokens, .OnSurface))
        if said_error != ok { ret (zero, said_error) }
        parts[n] = said
        n += 1usize
        top.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
        top.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 16.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 8.0 } }
    } else {
        if mem.address_of(extras.menu) == 0usize && !extras.has_fab { ret (bar, ok) }
        if mem.address_of(extras.menu) != 0usize {
            let (menu_button, menu_error) = control.glyph_action(a, key + 4096u64, t, .Menu, "Open navigation", extras.menu, 48.0, t.tokens.sizes.icon_md, style.color(t.tokens, .OnSurfaceVariant), true, 0u32, 0u32, 0u64)
            if menu_error != ok { ret (zero, menu_error) }
            parts[n] = menu_button
            n += 1usize
        }
        if extras.has_fab {
            parts[n] = extras.fab
            n += 1usize
        }
        top.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
        top.padding = style.EdgeLengths { left: style.Length { Px: 0.0 }, top: style.Length { Px: 12.0 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 8.0 } }
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 2usize)
    if column_error != ok { ret (zero, TooLarge) }
    var cross: ui_layout.CrossAlign = .Center
    if form == .Sidebar { cross = .Start }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: cross, gap: 8.0 }, top, parts[0usize..n])
    column[1usize] = bar
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), column[0usize..2usize]), ok)
}

// (D1450, docs/ux/components/DestinationBar, hidden) A bottom bar that hides
// while its content scrolls down: `bar` (`height` tall) in a clipping box keyed
// `key`, slid down out of it while `hidden` (the caller's "scrolled down") and
// back on scroll up, over `duration-medium-2` on the emphasized pair (kept on the
// box, slot `key + 1048610`); reduced motion changes at once. Hidden, the bar is
// out of the tree.
fn destination_bar_hiding(a: *mem.Arena, key: widget.Key, t: *const control.Theme, bar: widget.Node, hidden: bool, width: f32, height: f32) -> (widget.Node, err) {
    var goal: f32 = 0.0
    if hidden { goal = 1.0 }
    let gone = control.eased_emphasized(t, key, key + 1048610u64, goal, false, t.tokens.durations.medium2)
    let (held, held_error) = mem.alloc[widget.Node](a, 3usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[2usize] = bar
    var quiet: widget.Semantics = zero
    quiet.hidden = hidden
    held[1usize] = widget.semantics(0u64, quiet, style.defaults(), held[2usize..3usize])
    held[0usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: 0.0, y: height * gone } }, style.defaults(), held[1usize..2usize])
    var clip = control.sized_style(width, height)
    clip.overflow = .Clip
    ret (widget.box(key, clip, held[0usize..1usize]), ok)
}

// (D1448, docs/ux/components/DestinationBar, motion) The page a destination
// shows, keyed `key`: when `selected` changes it fades in over
// `duration-medium-1` on `ease-emphasized-decelerate` (the chosen index eases on
// the page, slot `key + 1048608`). It always stands in its fading box; reduced
// motion changes at once.
// (D1498) `destination_pages` builds the leaving page too and fades through.
fn destination_page(a: *mem.Arena, key: widget.Key, t: *const control.Theme, selected: usize, content: widget.Node) -> (widget.Node, err) {
    let shown = control.eased_emphasized(t, key, key + 1048608u64, f32(selected), false, t.tokens.durations.medium1)
    var still = f32(selected) - shown
    if still < 0.0 { still = 0.0 - still }
    if still > 1.0 { still = 1.0 }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = content
    var fading = style.defaults()
    fading.opacity = 1.0 - still
    ret (widget.box(key, fading, held[0usize..1usize]), ok)
}

// (D1498) A destination's page, built on demand for its index.
type PageBuilder = struct { ctx: *void, build: fn(*void, *mem.Arena, usize) -> (widget.Node, err) }

// (D1498) A destination page's change, kept on the page box: the destination
// shown, the one before it, and when the change began.
type PageFade = struct { last: usize, prior: usize, since: i64, set: bool, changing: bool }

// (D1498, docs/ux/components/DestinationBar, motion) The page for `selected`,
// built by `pages`, keyed `key`, fading through on a change: the page left fades
// out over `duration-short-3` on `ease-emphasized-accelerate`, then the new one
// fades in over `duration-medium-1` on `ease-emphasized-decelerate`; reduced
// motion cross-fades over `duration-short-2`. Only the page on show is built
// (both while they cross-fade). It always stands in its box.
fn destination_pages(a: *mem.Arena, key: widget.Key, t: *const control.Theme, selected: usize, pages: PageBuilder) -> (widget.Node, err) {
    var leaving = selected
    var out_share: f32 = 1.0
    var in_share: f32 = 1.0
    if mem.address_of(t.runtime) != 0usize {
        let (s, state_error) = widget.state_of(t.runtime)
        if state_error == ok {
            let (id, found) = widget.find_by_key(s, key)
            if found == 1usize {
                var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
                var fresh: PageFade = zero
                let (fade, _, fade_error) = widget.state[PageFade](&build, key + 1048609u64, fresh)
                if fade_error == ok {
                    let now = widget.frame_time(t.runtime).nanos
                    if !fade.set {
                        fade.set = true
                        fade.last = selected
                    } else if fade.last != selected {
                        fade.prior = fade.last
                        fade.last = selected
                        fade.since = now
                        fade.changing = true
                    }
                    if fade.changing {
                        let elapsed = now - fade.since
                        let out_span = i64(t.tokens.durations.short3) * 1000000i64
                        let in_span = i64(t.tokens.durations.medium1) * 1000000i64
                        if t.tokens.motion.reduced {
                            let cross_span = i64(t.tokens.durations.short2) * 1000000i64
                            if elapsed >= cross_span {
                                fade.changing = false
                            } else {
                                in_share = f32(elapsed) / f32(cross_span)
                                out_share = 1.0 - in_share
                                leaving = fade.prior
                            }
                        } else if elapsed < out_span {
                            out_share = 1.0 - animation.ease(.EmphasizedAccelerate, f32(elapsed) / f32(out_span))
                            in_share = 0.0
                            leaving = fade.prior
                        } else if elapsed < out_span + in_span {
                            in_share = animation.ease(.EmphasizedDecelerate, f32(elapsed - out_span) / f32(in_span))
                        } else {
                            fade.changing = false
                        }
                        if fade.changing { widget.request_animation_frame(t.runtime) }
                    }
                }
            }
        }
    }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 4usize)
    if layers_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if leaving != selected {
        let (old_page, old_error) = pages.build(pages.ctx, a, leaving)
        if old_error != ok { ret (zero, old_error) }
        layers[2usize] = old_page
        var old_look = style.defaults()
        old_look.opacity = out_share
        layers[n] = widget.box(key + 1u64, old_look, layers[2usize..3usize])
        n += 1usize
    }
    if in_share > 0.0 || leaving == selected {
        let (new_page, new_error) = pages.build(pages.ctx, a, selected)
        if new_error != ok { ret (zero, new_error) }
        layers[3usize] = new_page
        var new_look = style.defaults()
        new_look.opacity = in_share
        layers[n] = widget.box(key + 2u64, new_look, layers[3usize..4usize])
        n += 1usize
    }
    ret (widget.stack(key, style.defaults(), layers[0usize..n]), ok)
}

fn destination_bar_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, items: []const Destination, selected: usize, picks: []const widget.Submit, form: DestinationForm, extent: f32) -> (widget.Node, err) {
    if picks.len != items.len { ret (zero, TooLarge) }
    let (pick_actions, tab_stop, pick_actions_error) = destination_actions(a, key + 1u64, t, picks, selected)
    if pick_actions_error != ok { ret (zero, pick_actions_error) }
    var sem: widget.Semantics = zero
    sem.role = 20u8
    sem.label = "Main"
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    if form == .Sidebar {
        let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
        var row_height: f32 = 40.0
        if touch { row_height = 56.0 }
        let (rows, rows_error) = destination_rows(a, key + 1u64, t, items, selected, pick_actions[0usize..items.len], tab_stop, row_height, 16.0, 24.0, control.max_zero(extent - 24.0))
        if rows_error != ok { ret (zero, rows_error) }
        var side = style.defaults()
        side.width = style.Length { Px: extent }
        side.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
        let rim = style.Length { Px: 12.0 }
        side.padding = style.EdgeLengths { left: rim, top: rim, right: rim, bottom: rim }
        body[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, side, rows)
        sem.row_count = u32(items.len)
        let (made, made_error) = destination_tab_list(a, key, t, form, pick_actions, true, sem, body[0usize])
        ret (made, made_error)
    }
    if form == .Rail && looks_y63.owns(t) {
        let (flat, flat_error) = items_y63(a, items)
        if flat_error != ok { ret (zero, flat_error) }
        let (flat_rail, flat_rail_error) = looks_y63.rail(a, key + 1u64, t, flat, selected, pick_actions[0usize..items.len], tab_stop, extent)
        if flat_rail_error != ok { ret (zero, flat_rail_error) }
        sem.row_count = u32(items.len)
        let (made_rail, made_rail_error) = destination_tab_list(a, key, t, form, pick_actions, true, sem, flat_rail)
        ret (made_rail, made_rail_error)
    }
    let bottom = form == .Bottom
    var pill_width: f32 = 56.0
    var cell = extent
    var cell_height: f32 = 56.0
    if bottom {
        pill_width = 64.0
        cell_height = 52.0
        if items.len > 0usize { cell = control.max_zero(extent - 16.0) / f32(items.len) }
        // The Android reference (spec CSS) keeps 8 dp between destinations 8 in from the ends: the same centres as destinations (extent - 8)
        // / n wide from 4 in, which also keeps the gaps pressable.
        if t.tokens.profile == .MaterialLike { cell = control.max_zero(extent - 8.0) / f32(items.len) }
    }
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let (cells, cells_error) = mem.alloc[widget.Node](a, items.len)
    if cells_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < items.len {
        let item = &items[i]
        let chosen = i == selected
        let tab_key = key + 1u64 + u64(i)
        let state = control.control_state(t, tab_key, true, chosen)
        var icon_ink = muted
        var label_ink = muted
        var pill = control.sized_style(pill_width, 32.0)
        pill.radius = 16.0
        // Material 3 focus indicator: a 3 px ring round the pill for the keyboard focus.
        if t.tokens.profile == .MaterialLike && state.focus_visible { pill.border = style.Border { width: 3.0, color: style.color(t.tokens, .FocusRing) } }
        var wash_ink = muted
        // md.comp.navigation-bar: an inactive item's hover and press layers are on-surface.
        if t.tokens.profile == .MaterialLike { wash_ink = style.color(t.tokens, .OnSurface) }
        pill.background = paint.Brush { Solid: control.with_alpha(wash_ink, control.state_opacity(t, state)) }
        // (D1317) The active fill's share of the pill, eased from the centre.
        var fill_goal: f32 = 0.0
        if chosen { fill_goal = 1.0 }
        let grown = control.eased_emphasized(t, tab_key, tab_key + 1048576u64, fill_goal, false, t.tokens.durations.medium1)
        if chosen {
            icon_ink = style.color(t.tokens, .OnSecondaryContainer)
            label_ink = style.color(t.tokens, .OnSurface)
            pill.background = paint.Brush { Solid: style.layer(style.color(t.tokens, .SecondaryContainer), icon_ink, control.state_opacity(t, state)) }
        }
        let growing = grown > 0.0 && grown < 1.0
        if growing { pill.background = paint.Brush { Solid: control.with_alpha(wash_ink, control.state_opacity(t, state)) } }
        var caption = control.text_options()
        caption.role = .LabelMedium
        caption.wrap = .None
        caption.ellipsis = "..."
        caption.max_lines = 1u32
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
        if parts_error != ok { ret (zero, TooLarge) }
        var p = 1usize
        if item.pictured {
            let (icon, icon_error) = control.icon_square_of(a, icon_ink, item.glyph, 24.0, chosen, style.color(t.tokens, .SecondaryContainer))
            if icon_error != ok { ret (zero, icon_error) }
            held[0usize] = icon
            if item.dot || item.badge.len > 0usize {
                var kind: control.BadgeKind = .Urgent
                if item.dot { kind = .Dot }
                var mark: widget.Node = zero
                var mark_error: err = ok
                if t.tokens.profile == .MaterialLike {
                    // The Android look's captures hold the badge settled, not growing in.
                    let (bare, bare_error) = control.badge_bare(a, 0u64, t, item.badge, kind)
                    mark = bare
                    mark_error = bare_error
                } else {
                    let (swelled, swelled_error) = control.badge_of(a, 0u64, t, item.badge, kind)
                    mark = swelled
                    mark_error = swelled_error
                }
                if mark_error != ok { ret (zero, mark_error) }
                let (marked, marked_error) = control.badge_anchor_by(a, 0u64, icon, 24.0, mark, item.dot, nav_badge_along(t))
                if marked_error != ok { ret (zero, marked_error) }
                held[0usize] = marked
            }
            let (label_node, label_error) = control.colored_text(a, 0u64, item.label, t, caption, label_ink)
            if label_error != ok { ret (zero, label_error) }
            parts[1usize] = label_node
            p = 2usize
        } else {
            let (label_node, label_error) = control.colored_text(a, 0u64, item.label, t, caption, label_ink)
            if label_error != ok { ret (zero, label_error) }
            held[0usize] = label_node
        }
        parts[0usize] = widget.aligned(0u64, .Center, .Center, pill, held[0usize..1usize])
        if growing {
            // (D1317) The fill as wide as its share, centred under the icon.
            var fill = control.sized_style(pill_width * grown, 32.0)
            fill.radius = 16.0
            fill.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) }
            let (layers, layers_error) = mem.alloc[widget.Node](a, 3usize)
            if layers_error != ok { ret (zero, TooLarge) }
            layers[2usize] = widget.box(tab_key + 1048576u64, fill, zero)
            layers[0usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(pill_width, 32.0), layers[2usize..3usize])
            layers[1usize] = parts[0usize]
            parts[0usize] = widget.stack(0u64, style.defaults(), layers[0usize..2usize])
        }
        var column_style = style.defaults()
        column_style.width = style.Length { Px: cell }
        let content = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Center, gap: 4.0 }, column_style, parts[0usize..p])
        var look = style.resolve(t.tokens, .Plain, state)
        look.background = control.with_alpha(muted, 0.0)
        look.foreground = label_ink
        look.border_width = 0.0
        look.opacity = 1.0
        look.radius = 0.0
        look.custom_padding = true
        look.padding = 0.0
        look.padding_y = 0.0
        look.min_width = cell
        look.min_height = cell_height
        let (named, named_error) = destination_name(a, item)
        if named_error != ok { ret (zero, named_error) }
        var states = 0u32
        if chosen { states = accessibility.STATE_CURRENT }
        let (tab, tab_error) = control.pressable_states(a, tab_key, t, 19u8, named, look, true, chosen, states, 0u32, 0u64, &pick_actions[i], content)
        if tab_error != ok { ret (zero, tab_error) }
        var placed = tab
        if i != tab_stop {
            let (untabbed, untabbed_error) = untab_pressable(a, tab)
            if untabbed_error != ok { ret (zero, untabbed_error) }
            placed = untabbed
        }
        cells[i] = placed
        i += 1usize
    }
    var sheet = style.defaults()
    var bar_inset: f32 = 8.0
    if t.tokens.profile == .MaterialLike { bar_inset = 4.0 }
    if bottom {
        sheet = control.sized_style(extent, 80.0)
        sheet.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
        sheet.padding = style.EdgeLengths { left: style.Length { Px: bar_inset }, top: style.Length { Px: 12.0 }, right: style.Length { Px: bar_inset }, bottom: style.Length { Px: 16.0 } }
        body[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, sheet, cells[0usize..items.len])
        sem.column_count = u32(items.len)
    } else {
        sheet.width = style.Length { Px: extent }
        sheet.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
        let flat = style.Length { Px: 0.0 }
        sheet.padding = style.EdgeLengths { left: flat, top: style.Length { Px: 16.0 }, right: flat, bottom: flat }
        body[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Center, gap: 12.0 }, sheet, cells[0usize..items.len])
        sem.row_count = u32(items.len)
    }
    let (made, made_error) = destination_tab_list(a, key, t, form, pick_actions, true, sem, body[0usize])
    ret (made, made_error)
}

// --------------------------------------------------- adaptive navigation (D840, P2-08)

// A menu of a menu bar: its title and its commands.
type MenuBarItem = struct { label: str, items: []const overlay.MenuItem }

// A command in a menu bar's menu (D972): its label, what it does, whether it may
// be chosen, its shortcut's words ("Ctrl+S"; empty for none), whether it is
// checkable and checked, a radio choice or pictured with a leading glyph,
// whether a separator stands before it, whether it destroys (in `error`), and
// its first-level submenu state and toggle.
type BarCommand = struct { label: str, action: widget.Submit, enabled: bool, shortcut: str, checkable: bool, checked: bool, radio: bool, pictured: bool, glyph: control.GlyphKind, separated: bool, destructive: bool, submenu: []const BarCommand, submenu_open: bool, submenu_toggle: widget.Submit, header: bool, split: bool, selected: bool, dither_flip: bool, art: []const u32 }

// A menu of the v2 menu bar (D972): its title and its commands.
type BarMenu = struct { label: str, commands: []const BarCommand }

fn menu_title_label(a: *mem.Arena, t: *const control.Theme, label: str, caption: control.TextOptions, ink: paint.Color, underlined: bool) -> (widget.Node, err) {
    if !underlined || label.len == 0usize {
        let (plain, plain_error) = control.colored_text(a, 0u64, label, t, caption, ink)
        ret (plain, plain_error)
    }
    let (_, first_bytes) = unicode.read_utf8(label, 0usize)
    let (advance, fit, baseline, metrics_error) = control.run_metrics(a, t, caption.role, label[0usize..first_bytes])
    if metrics_error != ok { ret (zero, metrics_error) }
    let (text_look, style_error) = control.text_style(a, t, caption.role)
    if style_error != ok { ret (zero, style_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (first, first_error) = control.colored_text(a, 0u64, label[0usize..first_bytes], t, caption, ink)
    if first_error != ok { ret (zero, first_error) }
    parts[0usize] = first
    var rule = control.sized_style(fit, t.tokens.sizes.divider)
    rule.background = paint.Brush { Solid: ink }
    parts[1usize] = widget.positioned(0u64, 0.0, baseline + 2.0, rule, zero)
    parts[2usize] = widget.stack(0u64, control.sized_style(advance, text_look.line_height), parts[0usize..2usize])
    let (rest, rest_error) = control.colored_text(a, 0u64, label[first_bytes..label.len], t, caption, ink)
    if rest_error != ok { ret (zero, rest_error) }
    parts[3usize] = rest
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), parts[2usize..4usize]), ok)
}

// A menu bar: the menus' titles in a row, 256 keys apart from `key + 1` (a
// title, its menu, up to fourteen commands and their first-level submenus), the
// one at `open` open (an index past the end for none), each firing its toggle; a
// group in the tree named `label`. The v2 bar of D972 below over plain commands.
fn menu_bar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, menus: []const MenuBarItem, open: usize, toggles: []const widget.Submit) -> (widget.Node, err) {
    let (bars, bars_error) = mem.alloc[BarMenu](a, menus.len)
    if bars_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < menus.len {
        let items = menus[i].items
        let (commands, commands_error) = mem.alloc[BarCommand](a, items.len)
        if commands_error != ok { ret (zero, TooLarge) }
        var j = 0usize
        while j < items.len {
            var command: BarCommand = zero
            command.label = items[j].label
            command.action = items[j].action
            command.enabled = items[j].enabled
            commands[j] = command
            j += 1usize
        }
        bars[i] = BarMenu { label: menus[i].label, commands: commands[0usize..items.len] }
        i += 1usize
    }
    let (made, made_error) = menu_bar_of(a, key, t, label, bars[0usize..menus.len], open, toggles)
    ret (made, made_error)
}

// v2 (D972, docs/ux/components/MenuBar): full-bleed and square, 32 tall on
// `surface`, 4 in at the ends. A title (keyed `key + 1 + 256 * index`) is 24 tall,
// 8 at its sides, `radius-xs`, its `body-medium` label in `on-surface` under the
// `state-hover` layer, the titles touching; the open one is `secondary-container`
// with `on-secondary-container` and Expanded, its menu (keyed `key + 2 + 256 *
// index`, its commands `key + 3 + 256 * index + j`, at most 14) hanging 2 below
// it: `surface-container`, `radius-sm`, elevation 2, 8 at top and bottom, 200 to
// 320 wide. A command is 32 tall, 12 at its sides, 8 between its parts: the 18
// leading slot (a check; reserved in every command once any is checked), the
// `body-medium` label in `on-surface` (`error` when destructive) and the
// shortcut in `on-surface-variant` at the end, at least 32 after the label. A
// separator is a 1px `outline-variant` line with 8 above and below. A disabled
// command is `on-surface` at 38% under no layer. A MenuBar in the tree named
// by `label`.
// A command can open a submenu to its right, overlapping by 4 and aligned 8
// above the row; cascades repeat that rule, Right opens one level, Left closes
// it, and a leaf closes the full chain.
// (D1234) `menu_bar_collapsed` is the folded form; (D1251) `menu_bar_fits`
// says, from the measured titles, whether the full bar fits a width.
// Command dismissal and focus return are shared by the widget runtime.
// (D1251) Whether the full menu bar fits `width`: 4 at each end and each title's
// measured label plus its 8 at each side.
fn menu_bar_fits(a: *mem.Arena, t: *const control.Theme, menus: []const BarMenu, width: f32) -> bool {
    var total: f32 = 8.0
    var caption = control.text_options()
    caption.role = .BodyMedium
    caption.wrap = .None
    var i = 0usize
    while i < menus.len {
        let (said, said_error) = control.colored_text(a, 0u64, menus[i].label, t, caption, style.color(t.tokens, .OnSurface))
        if said_error != ok { ret true }
        total += widget.text_width(a, said) + 16.0
        i += 1usize
    }
    ret total <= width
}

fn menu_bar_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, menus: []const BarMenu, open: usize, toggles: []const widget.Submit) -> (widget.Node, err) {
    if toggles.len != menus.len { ret (zero, TooLarge) }
    if t.tokens.profile == .Windows {
        let (flat, flat_error) = windows_menu_bar_of(a, key, t, label, menus, open, toggles)
        ret (flat, flat_error)
    }
    let cupertino = t.tokens.profile == .CupertinoLike
    let linux = t.tokens.profile == .Linux
    var lead_count = 0usize
    if cupertino { lead_count = 1usize }
    let (heads, heads_error) = mem.alloc[widget.Node](a, 2usize * menus.len + 1usize)
    if heads_error != ok { ret (zero, TooLarge) }
    let ink = style.color(t.tokens, .OnSurface)
    if cupertino {
        // The Apple menu: the logo at 14 pt in the label colour, 10 in from the bar's start.
        let (logo, logo_error) = control.cup_mark(a, 20u32, style.color(t.tokens, .Text), style.color(t.tokens, .Background), 0.0, 0.0, 13.0, 16.0)
        if logo_error != ok { ret (zero, logo_error) }
        heads[0usize] = widget.padded(0u64, 10.0, 0.0, 6.0, 0.0, style.defaults(), control.widget_one_of(a, logo))
    }
    var i = 0usize
    while i < menus.len {
        if menus[i].commands.len > 14usize { ret (zero, TooLarge) }
        let title_key = key + 1u64 + 256u64 * u64(i)
        let opened = i == open
        let state = control.control_state(t, title_key, true, false)
        var tint = ink
        var look = style.resolve(t.tokens, .Plain, state)
        look.background = control.with_alpha(ink, control.state_opacity(t, state))
        if opened {
            tint = style.color(t.tokens, .OnSecondaryContainer)
            look.background = style.layer(style.color(t.tokens, .SecondaryContainer), tint, control.state_opacity(t, state))
        }
        look.foreground = tint
        look.border_width = 0.0
        look.opacity = 1.0
        look.radius = t.tokens.radii.xs
        look.custom_padding = true
        look.padding = 8.0
        look.padding_y = 2.0
        look.min_height = 24.0
        look.min_width = 16.0
        var caption = control.text_options()
        caption.role = .BodyMedium
        caption.wrap = .None
        if cupertino {
            // macOS: 13 pt titles (the first, the app's, bold), no hover; the open title is a translucent grey chip.
            tint = style.color(t.tokens, .Text)
            look.background = control.cup_clear()
            if opened || state.pressed {
                look.background = style.hexa(0x000000u32, 0.14)
                if t.tokens.palette == .Dark { look.background = style.hexa(0xFFFFFFu32, 0.20) }
            }
            look.foreground = tint
            look.radius = 5.0
            look.padding = 8.0
            look.padding_y = 1.0
            look.min_height = 20.0
            caption.role = .Body
            caption.size = 13.0
            if i == 0usize { caption.weight = 700u32 }
        }
        if linux {
            // (worker l3) GtkPopoverMenuBar: `menubar > item` has 4 8 padding, 6 px corners and, selected (hovered or open), the
            // text colour at 10 %; the title is 19 high Cantarell Regular, as wide as GTK's whole-pixel layout makes it.
            tint = style.color(t.tokens, .Text)
            look.background = style.hexa(0x000000u32, 0.0)
            if t.tokens.palette == .Dark { look.background = style.hexa(0xFFFFFFu32, 0.0) }
            if opened || state.hovered || state.pressed {
                look.background = style.hexa(0x000000u32, 0.08)
                if t.tokens.palette == .Dark { look.background = style.hexa(0xFFFFFFu32, 0.1) }
            }
            look.foreground = tint
            look.radius = 6.0
            look.padding = 8.0
            look.padding_y = 4.0
            look.min_height = 27.0
            look.min_width = 0.0
            caption.role = .Body
        }
        if looks_q79.is_material(t) {
            looks_q79.title_look(t, &look, opened, state)
            tint = look.foreground
            caption.role = .LabelLarge
        }
        let (label_node, label_error) = menu_title_label(a, t, menus[i].label, caption, tint, widget.menu_access_keys_visible(t.runtime))
        if label_error != ok { ret (zero, label_error) }
        var shown = label_node
        if looks_q79.is_material(t) {
            var fill = style.defaults()
            fill.height = style.Length { Px: 48.0 }
            shown = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, fill, control.mem_one_node(a, label_node))
        }
        if linux {
            let (wide, wide_error) = control.linux_label_width(a, t, caption, menus[i].label)
            if wide_error != ok { ret (zero, wide_error) }
            shown = widget.aligned(0u64, .Center, .Center, control.sized_style(wide, 19.0), control.widget_one_of(a, widget.padded(0u64, 0.0, 0.0, 0.0, 2.0, style.defaults(), control.mem_one_node(a, label_node))))
        }
        var states = 0u32
        if opened { states = accessibility.STATE_EXPANDED }
        let (head, head_error) = control.pressable_states(a, title_key, t, 3u8, menus[i].label, look, true, false, states, accessibility.ACTION_SHOW_MENU, title_key + 1u64, &toggles[i], shown)
        if head_error != ok { ret (zero, head_error) }
        heads[2usize * i + lead_count] = head
        let (hung, hung_error) = bar_menu(a, title_key + 1u64, t, title_key, menus[i].label, menus[i].commands, opened, &toggles[i])
        if hung_error != ok { ret (zero, hung_error) }
        heads[2usize * i + 1usize + lead_count] = hung
        i += 1usize
    }
    var bar = style.defaults()
    bar.width = style.Length { Percent: 100.0 }
    bar.height = style.Length { Px: 32.0 }
    bar.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    if cupertino {
        // The macOS menu bar: 24 tall, the window material (an opaque approximation), a hairline under it.
        bar.height = style.Length { Px: 24.0 }
        bar.background = paint.Brush { Solid: style.hex(0xF6F6F6u32) }
        if t.tokens.palette == .Dark { bar.background = paint.Brush { Solid: style.hex(0x2A2A2Cu32) } }
        bar.border = style.Border { width: 0.0, color: paint.rgba(0.0, 0.0, 0.0, 0.0) }
    }
    if linux {
        // 28 high: the titles 27, then the `menubar` box-shadow line (the text colour at 12 % over the window, as one opaque row).
        let (line_parts, line_error) = mem.alloc[widget.Node](a, 2usize)
        if line_error != ok { ret (zero, TooLarge) }
        var items = style.defaults()
        items.width = style.Length { Percent: 100.0 }
        items.height = style.Length { Px: 27.0 }
        line_parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, items, heads[0usize..2usize * menus.len])
        var rule = style.defaults()
        rule.width = style.Length { Percent: 100.0 }
        rule.height = style.Length { Px: 1.0 }
        rule.background = paint.Brush { Solid: control.linux_rule(t) }
        line_parts[1usize] = widget.box(0u64, rule, zero)
        bar.height = style.Length { Px: 28.0 }
        bar.width = style.Length { Percent: 100.0 }
        let (both, both_error) = mem.alloc[widget.Node](a, 1usize)
        if both_error != ok { ret (zero, TooLarge) }
        both[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, bar, line_parts[0usize..2usize])
        var linux_sem: widget.Semantics = zero
        linux_sem.role = accessibility.ROLE_MENU_BAR
        linux_sem.label = label
        ret (widget.semantics(key, linux_sem, style.defaults(), both[0usize..1usize]), ok)
    }
    let ends = style.Length { Px: 4.0 }
    let flat = style.Length { Px: 0.0 }
    bar.padding = style.EdgeLengths { left: ends, top: flat, right: ends, bottom: flat }
    if looks_q79.is_material(t) { bar = looks_q79.bar_style(t) }
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bar, heads[0usize..2usize * menus.len + lead_count])
    var sem: widget.Semantics = zero
    sem.role = accessibility.ROLE_MENU_BAR
    sem.label = label
    ret (widget.semantics(key, sem, style.defaults(), row[0usize..1usize]), ok)
}

// A menu bar's menu (D972): a modal overlay 2 below `anchor` while `open`, the
// commands keyed `key + 1 + index`; a press outside it or Escape fires `dismiss`.
// (D1234, docs/ux/components/MenuBar, collapsed) The same menus folded into one
// `menu` icon button (keyed `key + 1`, named `label`, firing `toggle`, 32 with an
// 18 glyph, 40 and 24 on touch). While `open`, its menu (keyed `key + 2`) hangs 2
// below it with one row per title; each row cascades the title's commands to its
// right as a submenu, the row at `opened` open (an index past the end for none),
// each row firing its own `title_toggles` entry. For a window narrower than the
// titles or a custom title bar; the caller chooses the form.
fn menu_bar_collapsed(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, menus: []const BarMenu, open: bool, toggle: *const widget.Submit, opened: usize, title_toggles: []const widget.Submit) -> (widget.Node, err) {
    if title_toggles.len != menus.len || menus.len > 14usize { ret (zero, TooLarge) }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    let (button, button_error) = control.glyph_button(a, key + 1u64, t, .Menu, label, toggle, control.if_else(touch, 40.0, 32.0), control.if_else(touch, 24.0, 18.0))
    if button_error != ok { ret (zero, button_error) }
    if !open { ret (button, ok) }
    let (titles, titles_error) = mem.alloc[BarCommand](a, menus.len)
    if titles_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < menus.len {
        var row: BarCommand = zero
        row.label = menus[i].label
        row.enabled = true
        row.submenu = menus[i].commands
        row.submenu_open = i == opened
        row.submenu_toggle = title_toggles[i]
        titles[i] = row
        i += 1usize
    }
    let (menu, menu_error) = bar_menu(a, key + 2u64, t, key + 1u64, label, titles[0usize..menus.len], true, toggle)
    if menu_error != ok { ret (zero, menu_error) }
    let (both, both_error) = mem.alloc[widget.Node](a, 2usize)
    if both_error != ok { ret (zero, TooLarge) }
    both[0usize] = button
    both[1usize] = menu
    ret (widget.box(0u64, style.defaults(), both[0usize..2usize]), ok)
}

fn bar_menu(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, commands: []const BarCommand, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let (made, made_error) = bar_menu_at(a, key, t, anchor, label, commands, open, dismiss, .Below, geometry.Point { x: 0.0, y: 2.0 }, 0u8)
    ret (made, made_error)
}

// (looks) A main-menu popup no taller than `max_height` px (the room the screen leaves): under the
// Windows look a taller menu is clipped over a bottom scroll arrow, as v3 draws View; the other looks scroll it between
// two chevrons (0: the menu takes all its rows).
fn bar_menu_limited(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, commands: []const BarCommand, open: bool, dismiss: *const widget.Submit, max_height: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    if t.tokens.profile == .Windows {
        let (flat, flat_error) = windows_bar_menu_at(a, key, t, anchor, label, commands, dismiss, .Below, geometry.Point { x: 0.0, y: 2.0 }, 0u8, max_height)
        ret (flat, flat_error)
    }
    let (made, made_error) = bar_menu_clamped(a, key, t, anchor, label, commands, dismiss, .Below, geometry.Point { x: 0.0, y: 2.0 }, 0u8, max_height)
    ret (made, made_error)
}

fn bar_menu_at(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, commands: []const BarCommand, open: bool, dismiss: *const widget.Submit, placement: widget.Placement, offset: geometry.Point, depth: u8) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    if t.tokens.profile == .Windows {
        let (flat, flat_error) = windows_bar_menu_at(a, key, t, anchor, label, commands, dismiss, placement, offset, depth, 0.0)
        ret (flat, flat_error)
    }
    // A menu taller than the window scrolls: the room is the window's height less a margin (no window known: none).
    var room: f32 = 0.0
    if mem.address_of(t.runtime) != 0usize {
        let window = widget.surface_size(t.runtime)
        if window.height > 16.0 { room = window.height - 16.0 }
    }
    // Android: a top-level panel hangs flush under its title (Flutter's menuPaddingOffset is zero there), no 2 px gap.
    var at = offset
    if looks_q79.is_material(t) && depth == 0u8 && placement == .Below { at.y = 0.0 }
    let (made, made_error) = bar_menu_clamped(a, key, t, anchor, label, commands, dismiss, placement, at, depth, room)
    ret (made, made_error)
}

// The key of a long menu's scrolling view (its two chevron strips are the next two keys).
fn menu_scroll_key(key: widget.Key) -> widget.Key {
    ret key * 32u64 + 8u64
}

// The non-Windows menu (Neper, Cupertino, Material, Linux): every command a row, however many; taller than `max_height`
// (0: never) the rows scroll between a chevron up and a chevron down (the wheel, or the keyboard focus moving, scrolls it).
fn bar_menu_clamped(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, commands: []const BarCommand, dismiss: *const widget.Submit, placement: widget.Placement, offset: geometry.Point, depth: u8, max_height: f32) -> (widget.Node, err) {
    var est_height: f32 = 0.0
    var widest: f32 = 0.0
    var slotted = false
    var k = 0usize
    while k < commands.len {
        if commands[k].checkable || commands[k].checked || commands[k].radio || commands[k].pictured { slotted = true }
        k += 1usize
    }
    let (rows, rows_error) = mem.alloc[widget.Node](a, 3usize * commands.len)
    if rows_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    var i = 0usize
    while i < commands.len {
        let c = &commands[i]
        let has_submenu = c.submenu.len != 0usize
        if t.tokens.profile == .CupertinoLike {
            // A macOS menu row: 13 pt, the accent under the pointer, the shortcut at the end, a hairline for a separator.
            if c.separated && i > 0usize {
                var hair = style.defaults()
                hair.width = style.Length { Percent: 100.0 }
                hair.height = style.Length { Px: 0.5 }
                hair.background = paint.Brush { Solid: style.cupertino_separator(t.tokens) }
                let (hairs, hairs_error) = mem.alloc[widget.Node](a, 1usize)
                if hairs_error != ok { ret (zero, TooLarge) }
                hairs[0usize] = widget.box(0u64, hair, zero)
                rows[n] = widget.padded(0u64, 10.0, 4.0, 10.0, 4.0, style.defaults(), hairs[0usize..1usize])
                n += 1usize
                est_height += 8.5
            }
            let cup_key = key + 1u64 + u64(i)
            let (cup_look, cup_content, cup_error) = control.cupertino_menu_row_parts(a, t, cup_key, c.label, c.shortcut, c.checked, c.radio, c.enabled, c.destructive, has_submenu, c.submenu_open, slotted)
            if cup_error != ok { ret (zero, cup_error) }
            var cup_states = 0u32
            if c.checked { cup_states = accessibility.STATE_CHECKED }
            var cup_role = 22u8
            if c.checkable || c.checked { cup_role = accessibility.ROLE_MENU_ITEM_CHECKBOX }
            if c.radio { cup_role = accessibility.ROLE_MENU_ITEM_RADIO }
            var cup_actions = 0u32
            var cup_controls = 0u64
            var cup_chosen = &c.action
            let cup_submenu_key = key * 32u64 + 16u64 + u64(i)
            if has_submenu {
                cup_actions = accessibility.ACTION_SHOW_MENU
                cup_controls = cup_submenu_key
                cup_chosen = &c.submenu_toggle
                if c.submenu_open { cup_states = cup_states | accessibility.STATE_EXPANDED }
            }
            let (cup_made, cup_made_error) = control.pressable_states(a, cup_key, t, cup_role, c.label, cup_look, c.enabled, false, cup_states, cup_actions, cup_controls, cup_chosen, cup_content)
            if cup_made_error != ok { ret (zero, cup_made_error) }
            rows[n] = cup_made
            n += 1usize
            est_height += 22.0
            if has_submenu {
                let (cup_nested, cup_nested_error) = bar_menu_at(a, cup_submenu_key, t, cup_key, c.label, c.submenu, c.submenu_open, &c.submenu_toggle, .Right, geometry.Point { x: -4.0, y: -8.0 }, depth + 1u8)
                if cup_nested_error != ok { ret (zero, cup_nested_error) }
                rows[n] = cup_nested
                n += 1usize
            }
            i += 1usize
            continue
        }
        if c.separated && i > 0usize {
            let (lines, lines_error) = mem.alloc[widget.Node](a, 1usize)
            if lines_error != ok { ret (zero, TooLarge) }
            var line = style.defaults()
            line.width = style.Length { Percent: 100.0 }
            line.height = style.Length { Px: t.tokens.sizes.divider }
            line.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
            lines[0usize] = widget.box(0u64, line, zero)
            // Android: Flutter's `Divider(height: 16)` is 16 rows in all (8, the line, 7).
            var below: f32 = 8.0
            if looks_q79.is_material(t) { below = 7.0 }
            rows[n] = widget.padded(0u64, 0.0, 8.0, 0.0, below, style.defaults(), lines[0usize..1usize])
            n += 1usize
            est_height += 8.0 + below + t.tokens.sizes.divider
        }
        // Neper: a section header (v3's grey row) is a dim label line, no hover, no press, no focus stop.
        if c.header && t.tokens.profile == .Neper {
            var heading = control.text_options()
            heading.role = .LabelSmall
            heading.wrap = .None
            let (title, title_error) = control.colored_text(a, 0u64, c.label, t, heading, style.color(t.tokens, .OnSurfaceVariant))
            if title_error != ok { ret (zero, title_error) }
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = title
            var above: f32 = 10.0
            if i == 0usize { above = 6.0 }
            rows[n] = widget.padded(0u64, 12.0, above, 12.0, 4.0, style.defaults(), held[0usize..1usize])
            n += 1usize
            est_height += above + 4.0 + 16.0
            i += 1usize
            continue
        }
        let item_key = key + 1u64 + u64(i)
        var state = control.control_state(t, item_key, c.enabled, false)
        if c.submenu_open || c.selected { state.hovered = true }
        var ink = style.color(t.tokens, .OnSurface)
        if c.destructive { ink = style.color(t.tokens, .Error) }
        var muted = style.color(t.tokens, .OnSurfaceVariant)
        var look = style.resolve(t.tokens, .Plain, state)
        look.background = control.with_alpha(ink, control.state_opacity(t, state))
        if !c.enabled {
            ink = control.with_alpha(style.color(t.tokens, .OnSurface), t.tokens.states.disabled_content)
            muted = ink
            look.background = control.with_alpha(ink, 0.0)
        }
        look.foreground = ink
        look.border_width = 0.0
        look.opacity = 1.0
        look.radius = 0.0
        look.custom_padding = true
        look.padding = 12.0
        look.padding_y = 0.0
        look.min_height = 32.0
        look.min_width = 24.0
        if looks_q79.is_material(t) { look.min_height = 48.0 }
        let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
        if parts_error != ok { ret (zero, TooLarge) }
        var p = 0usize
        if slotted {
            if c.radio && c.checked {
                let (tick, tick_error) = overlay.menu_radio_dot(a, ink, 18.0)
                if tick_error != ok { ret (zero, tick_error) }
                parts[p] = tick
            } else if c.checked {
                let (tick, tick_error) = control.icon_square(a, ink, .Check, 18.0)
                if tick_error != ok { ret (zero, tick_error) }
                parts[p] = tick
            } else if c.pictured && !c.radio && !c.checkable {
                var icon_ink = muted
                if c.destructive { icon_ink = ink }
                let (tick, tick_error) = control.icon_square(a, icon_ink, menu_base_glyph(c.glyph), 18.0)
                if tick_error != ok { ret (zero, tick_error) }
                parts[p] = tick
            } else {
                parts[p] = widget.box(0u64, control.sized_style(18.0, 18.0), zero)
            }
            if looks_q79.is_material(t) {
                let (held_slot, held_slot_error) = mem.alloc[widget.Node](a, 1usize)
                if held_slot_error != ok { ret (zero, TooLarge) }
                held_slot[0usize] = parts[p]
                parts[p] = widget.padded(0u64, 0.0, 0.0, 12.0, 0.0, style.defaults(), held_slot[0usize..1usize])
            }
            p += 1usize
        }
        var caption = control.text_options()
        caption.role = .BodyMedium
        if looks_q79.is_material(t) { caption.role = .LabelLarge }
        caption.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, c.label, t, caption, ink)
        if said_error != ok { ret (zero, said_error) }
        parts[p] = said
        p += 1usize
        parts[p] = widget.spacer(0u64, 1.0)
        p += 1usize
        // Android: the panel is as wide as its widest row (Flutter's IntrinsicWidth); the label, 12, the shortcut, 12, the arrow.
        var keys_ink = muted
        var keys_gap: f32 = 24.0
        var row_gap: f32 = 8.0
        if looks_q79.is_material(t) {
            let (label_w, label_f, label_b, label_e) = control.run_metrics_faced(a, t, caption, c.label)
            if label_e != ok { ret (zero, label_e) }
            var keys_w: f32 = 0.0
            if c.shortcut.len > 0usize {
                let (kw, kf, kb, ke) = control.run_metrics_faced(a, t, caption, c.shortcut)
                if ke != ok { ret (zero, ke) }
                keys_w = kw
            }
            let this_w = looks_u81.row_width(label_w, keys_w, c.shortcut.len > 0usize, has_submenu, slotted)
            if this_w > widest { widest = this_w }
            // Flutter's shortcut Text inherits the button's on-surface, not the muted ink.
            keys_ink = ink
            keys_gap = 12.0
            row_gap = 0.0
        }
        if c.shortcut.len > 0usize {
            let (keys_node, keys_error) = control.colored_text(a, 0u64, c.shortcut, t, caption, keys_ink)
            if keys_error != ok { ret (zero, keys_error) }
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = keys_node
            parts[p] = widget.padded(0u64, keys_gap, 0.0, 0.0, 0.0, style.defaults(), held[0usize..1usize])
            p += 1usize
        }
        if has_submenu {
            let (arrow, arrow_error) = control.icon_square(a, muted, .ChevronRight, 18.0)
            if arrow_error != ok { ret (zero, arrow_error) }
            parts[p] = arrow
            if row_gap == 0.0 {
                let (held_arrow, held_arrow_error) = mem.alloc[widget.Node](a, 1usize)
                if held_arrow_error != ok { ret (zero, TooLarge) }
                held_arrow[0usize] = arrow
                parts[p] = widget.padded(0u64, 12.0, 0.0, 0.0, 0.0, style.defaults(), held_arrow[0usize..1usize])
            }
            p += 1usize
        }
        var line_style = style.defaults()
        line_style.width = style.Length { Percent: 100.0 }
        // Neper: the content fills the 32 high row, so its text centres in the hover fill (a content box of its own height sat at the row's top).
        if t.tokens.profile == .Neper { line_style.height = style.Length { Px: 32.0 } }
        if looks_q79.is_material(t) { line_style.height = style.Length { Px: 48.0 } }
        let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: row_gap }, line_style, parts[0usize..p])
        var sem_states = 0u32
        if c.checked { sem_states = accessibility.STATE_CHECKED }
        var semantic_role = 22u8
        if c.checkable || c.checked { semantic_role = accessibility.ROLE_MENU_ITEM_CHECKBOX }
        if c.radio { semantic_role = accessibility.ROLE_MENU_ITEM_RADIO }
        var sem_actions = 0u32
        var controls = 0u64
        var chosen = &c.action
        let submenu_key = key * 32u64 + 16u64 + u64(i)
        if has_submenu {
            sem_actions = accessibility.ACTION_SHOW_MENU
            controls = submenu_key
            chosen = &c.submenu_toggle
            if c.submenu_open { sem_states = sem_states | accessibility.STATE_EXPANDED }
        }
        let (made, made_error) = control.pressable_states(a, item_key, t, semantic_role, c.label, look, c.enabled, false, sem_states, sem_actions, controls, chosen, content)
        if made_error != ok { ret (zero, made_error) }
        rows[n] = made
        n += 1usize
        est_height += 32.0
        if has_submenu {
            let (nested, nested_error) = bar_menu_at(a, submenu_key, t, item_key, c.label, c.submenu, c.submenu_open, &c.submenu_toggle, .Right, geometry.Point { x: -4.0, y: -8.0 }, depth + 1u8)
            if nested_error != ok { ret (zero, nested_error) }
            rows[n] = nested
            n += 1usize
        }
        i += 1usize
    }
    var sheet = control.surface_options(t)
    sheet.background = .SurfaceContainer
    sheet.elevation = 2u8
    sheet.radius = t.tokens.radii.sm
    if looks_q79.is_material(t) {
        sheet.radius = 4.0
        sheet.elevation = 0u8
    }
    sheet.padding = 0.0
    var sheet_style = control.surface_style(t, sheet)
    let flat = style.Length { Px: 0.0 }
    let rim = style.Length { Px: 8.0 }
    sheet_style.padding = style.EdgeLengths { left: flat, top: rim, right: flat, bottom: rim }
    sheet_style.min_width = style.Length { Px: 200.0 }
    if looks_q79.is_material(t) {
        sheet_style.min_width = style.Length { Px: 112.0 }
        sheet_style.width = style.Length { Px: looks_u81.panel_width(widest) }
        sheet_style.shade = 2u8
    }
    sheet_style.max_width = style.Length { Px: 320.0 }
    if looks_q79.is_material(t) { sheet_style.max_width = style.Length { Px: 280.0 } }
    // Neper dark: the panel is 1.1:1 on the page and its shadow does not read on dark, so it takes the frame ink as an edge.
    if t.tokens.profile == .Neper && t.tokens.palette == .Dark { sheet_style.border = style.Border { width: 1.0, color: style.frame_ink(t.tokens) } }
    if t.tokens.profile == .CupertinoLike {
        sheet_style = control.cupertino_menu_sheet_style(t, 4.0)
        sheet_style.min_width = style.Length { Px: 190.0 }
        sheet_style.max_width = style.Length { Px: 320.0 }
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    if max_height > 0.0 && est_height + 16.0 > max_height {
        // Taller than the room: the rows in a clipped, scrolling view between two 20 high chevron strips.
        let strip: f32 = 20.0
        var view = style.defaults()
        view.width = style.Length { Percent: 100.0 }
        view.height = style.Length { Px: max_height - 16.0 - 2.0 * strip }
        view.overflow = .Clip
        var inner = style.defaults()
        inner.width = style.Length { Percent: 100.0 }
        let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
        if body_error != ok { ret (zero, TooLarge) }
        body[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, inner, rows[0usize..n])
        let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
        if parts_error != ok { ret (zero, TooLarge) }
        let hidden_thumb = paint.rgba(0.0, 0.0, 0.0, 0.0)
        let chevron_ink = style.color(t.tokens, .OnSurfaceVariant)
        var edge = 0usize
        while edge < 2usize {
            var kind = control.GlyphKind.ChevronUp
            if edge == 1usize { kind = .ChevronDown }
            let (glyph, glyph_error) = control.icon_square(a, chevron_ink, kind, 18.0)
            if glyph_error != ok { ret (zero, glyph_error) }
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = glyph
            var strip_style = control.sized_style(1.0, strip)
            strip_style.width = style.Length { Percent: 100.0 }
            let cell = widget.aligned(0u64, .Center, .Center, strip_style, held[0usize..1usize])
            // Resting the pointer on a strip scrolls the rows toward it (the runtime's hover scroll: GESTURE_HOLD, the semantic parent's `controls`).
            let (zones, zones_error) = mem.alloc[widget.Node](a, 3usize)
            if zones_error != ok { ret (zero, TooLarge) }
            zones[0usize] = cell
            zones[1usize] = widget.region(menu_scroll_key(key) + 1u64 + u64(edge), widget.Region { gesture: zero, gestures: 4u8 | 64u8, enabled: true, focusable: false }, strip_style, zones[0usize..1usize])
            var strip_sem: widget.Semantics = zero
            strip_sem.hidden = true
            strip_sem.controls = menu_scroll_key(key)
            zones[2usize] = widget.semantics(0u64, strip_sem, style.defaults(), zones[1usize..2usize])
            if edge == 0usize { parts[0usize] = zones[2usize] } else { parts[2usize] = zones[2usize] }
            edge += 1usize
        }
        parts[1usize] = widget.scroll(menu_scroll_key(key), widget.Scroll { axis: .Vertical, offset: 0.0, overscroll: .Clamp, momentum: false, scrollbar: false, thumb: hidden_thumb, change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: zero }, view, body[0usize..1usize])
        column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, sheet_style, parts[0usize..3usize])
    } else {
        column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, sheet_style, rows[0usize..n])
    }
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: zero, cancel_action: *dismiss, keys: zero }, style.defaults(), column[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 21u8
    sem.label = label
    let (lifted, lifted_error) = mem.alloc[widget.Node](a, 1usize)
    if lifted_error != ok { ret (zero, TooLarge) }
    lifted[0usize] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    // (D1432, docs/ux/components/MenuBar, motion) A menu comes in with a fade
    // and a 4 slide down over `duration-short-4` from its first build.
    let arrived = overlay.appeared_share(t, key, t.tokens.durations.short4)
    let (slid, slid_error) = overlay.slid_in(a, t, lifted[0usize], arrived, 4.0)
    if slid_error != ok { ret (zero, slid_error) }
    // Android: Flutter's MenuAnchor panel simply appears, so no slide (it left the panel on a fraction of a pixel).
    if !looks_q79.is_material(t) { lifted[0usize] = slid }
    ret (widget.overlay(key, widget.Overlay { anchor: anchor, placement: placement, offset: offset, modal: true, dismiss: *dismiss }, style.defaults(), lifted[0usize..1usize]), ok)
}

// A context menu: D827's menu (keyed `key`, items `key + 1 + index`) below
// `anchor` while `open`; the caller opens it from the secondary press or the
// keyboard's menu key it handles itself, and `dismiss` closes it. v2 (D975):
// `overlay.context_menu_of` as opened from the keyboard, below `anchor`; touch
// density uses the lifted-target scrim form.
fn context_menu(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, items: []const overlay.MenuItem, open: bool, dismiss: *const widget.Submit) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (commands, commands_error) = mem.alloc[overlay.MenuCommand](a, items.len)
    if commands_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < items.len {
        commands[i] = overlay.menu_command(items[i].label, items[i].action)
        commands[i].enabled = items[i].enabled
        i += 1usize
    }
    if t.tokens.metrics.control_height > t.tokens.sizes.control_sm {
        let (made, made_error) = overlay.context_menu_touch_of(a, key, t, anchor, label, commands[0usize..items.len], open, dismiss)
        ret (made, made_error)
    }
    let (made, made_error) = overlay.context_menu_of(a, key, t, anchor, label, commands[0usize..items.len], open, dismiss, zero, false)
    ret (made, made_error)
}

// A navigation split: `primary` and `detail` side by side in D826's split view
// (keyed `key`, the pane `key + 1`) when the width reaches the medium size
// class; compact, one of them alone -- the detail while `showing_detail`, so a
// push shows it and a pop (the caller's) shows the primary again. The v2 split
// of D973 below, side by side from medium width.
fn navigation_split(a: *mem.Arena, key: widget.Key, t: *const control.Theme, primary: widget.Node, detail: widget.Node, showing_detail: bool, position: f32, change: widget.Change[f32], width: f32, height: f32) -> (widget.Node, err) {
    var options = navigation_split_options()
    options.medium = true
    let (made, made_error) = navigation_split_of(a, key, t, primary, detail, showing_detail, position, change, width, height, options)
    ret (made, made_error)
}

// A navigation split's form (D973): side by side from the medium size class
// (600) rather than expanded (840); the panes' names (the list's also names
// Back); the statement the detail shows while nothing is selected (empty: the
// detail itself); and in a single pane, the detail's title under a Back bar
// firing `pop` (no title: no bar).
// (D1410) `list_focus` and `detail_focus` (keys of a focusable element in each
// pane) let F6 move the focus between the panes side by side.
// (D1546) `supporting` (with `has_supporting`) is the large window's third pane,
// a group named `supporting_label`.
type NavigationSplitOptions = struct { medium: bool, list_label: str, detail_label: str, empty: str, detail_title: str, pop: widget.Submit, list_focus: widget.Key, detail_focus: widget.Key, supporting: widget.Node, has_supporting: bool, supporting_label: str }

fn navigation_split_options() -> NavigationSplitOptions {
    var out: NavigationSplitOptions = zero
    out.list_label = "List"
    out.detail_label = "Detail"
    out.supporting_label = "Supporting"
    ret out
}

// (D1546, docs/ux/components/NavigationSplit, supporting pane) From the large
// width (1200) a split with a supporting pane stands it at the end, 320 wide:
// flush on `surface-container-low` after a 1px `outline-variant` line with a
// pointer, 24 after the split on touch with `radius-lg`; `split` is what the
// list and detail were built into, `split_width` wide.
fn split_supported(a: *mem.Arena, t: *const control.Theme, split: widget.Node, split_width: f32, height: f32, touch: bool, options: NavigationSplitOptions) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = split
    var gap: f32 = 0.0
    var n = 1usize
    if touch {
        gap = 24.0
    } else {
        var line = control.sized_style(1.0, height)
        line.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
        parts[1usize] = widget.box(0u64, line, zero)
        n = 2usize
    }
    parts[4usize] = options.supporting
    var pane = control.sized_style(320.0, height)
    pane.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
    pane.overflow = .Clip
    if touch { pane.radius = t.tokens.radii.lg }
    parts[3usize] = widget.box(0u64, pane, parts[4usize..5usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = options.supporting_label
    parts[n] = widget.semantics(0u64, sem, style.defaults(), parts[3usize..4usize])
    n += 1usize
    var row = style.defaults()
    row.width = style.Length { Px: split_width + gap + 320.0 + control.if_else(touch, 0.0, 1.0) }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: gap }, row, parts[0usize..n]), ok)
}

// v2 (D973, docs/ux/components/NavigationSplit): side by side from expanded
// width (840; medium, 600, on request), the list pane on
// `surface-container-low` and the detail on `surface`, flush at pointer density
// across D966's 1px `outline-variant` sash named "Resize list"; the list keeps
// 200 and the detail 320 (280 and 360 at touch density, where the window is 16
// in and both panes take `radius-lg`, the detail on
// `surface-container-lowest`). Each pane is a group named by its label. With
// nothing selected the detail shows the `empty` statement centred in
// `body-medium` `on-surface-variant`. In a single pane the list, or the detail
// under a v2 app bar (keyed `key + 4`) led by Back (`key + 5`) named "Back to
// <the list>"; Escape and Alt+Left share its `pop` action.
// (D1546) From 1200 wide `supporting` stands as a third pane (`split_supported`).
// ponytail: the touch gutter is D966's 24 sash with its grip always shown, and
// its 1px line stays; the dragged handle does not widen to 12; no Back motion.
// (D1412) A push slides the detail
// in. (D1411) Escape in the detail
// returns the focus to the list. (D1409) On touch the
// list snaps to 360 and half.
fn navigation_split_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, primary: widget.Node, detail: widget.Node, showing_detail: bool, position: f32, change: widget.Change[f32], whole: f32, height: f32, options: NavigationSplitOptions) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    let size = style.size_class(whole)
    let side_by_side = size == .Expanded || (options.medium && size != .Compact)
    // (D1546) The large window's supporting pane takes 320 and its gap.
    let supported = side_by_side && options.has_supporting && whole >= 1200.0
    var width = whole
    if supported { width = whole - 320.0 - control.if_else(touch, 24.0, 1.0) }
    var radius: f32 = 0.0
    if touch && side_by_side { radius = t.tokens.radii.lg }
    // The list pane.
    let (lists, lists_error) = mem.alloc[widget.Node](a, 1usize)
    if lists_error != ok { ret (zero, TooLarge) }
    lists[0usize] = primary
    var list_style = style.defaults()
    list_style.width = style.Length { Percent: 100.0 }
    list_style.height = style.Length { Percent: 100.0 }
    list_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
    list_style.radius = radius
    list_style.overflow = .Clip
    let (list_boxes, list_boxes_error) = mem.alloc[widget.Node](a, 1usize)
    if list_boxes_error != ok { ret (zero, TooLarge) }
    list_boxes[0usize] = widget.box(0u64, list_style, lists[0usize..1usize])
    var list_sem: widget.Semantics = zero
    list_sem.role = 2u8
    list_sem.label = options.list_label
    let list_pane = widget.semantics(0u64, list_sem, style.defaults(), list_boxes[0usize..1usize])
    // The detail pane.
    let (details, details_error) = mem.alloc[widget.Node](a, 1usize)
    if details_error != ok { ret (zero, TooLarge) }
    details[0usize] = detail
    if options.empty.len > 0usize {
        var said = control.text_options()
        said.role = .BodyMedium
        said.align = .Center
        let (statement, statement_error) = control.colored_text(a, 0u64, options.empty, t, said, style.color(t.tokens, .OnSurfaceVariant))
        if statement_error != ok { ret (zero, statement_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = statement
        var middle = style.defaults()
        middle.width = style.Length { Percent: 100.0 }
        middle.height = style.Length { Percent: 100.0 }
        details[0usize] = widget.aligned(0u64, .Center, .Center, middle, held[0usize..1usize])
    }
    var detail_style = style.defaults()
    detail_style.width = style.Length { Percent: 100.0 }
    detail_style.height = style.Length { Percent: 100.0 }
    if side_by_side {
        // Beside the pane the detail stands in a flexible slot, where a 100%
        // width would ask for the whole row: it is what the pane and sash leave.
        var hit: f32 = 8.0
        var inset: f32 = 0.0
        if touch {
            hit = 24.0
            inset = 16.0
        }
        detail_style.width = style.Length { Px: control.max_zero(width - 2.0 * inset - position - hit) }
    }
    if !side_by_side && showing_detail && options.detail_title.len > 0usize {
        // Under the Back bar the detail takes what the bar leaves.
        var bar_height: f32 = 48.0
        if touch { bar_height = 64.0 }
        detail_style.height = style.Length { Px: control.max_zero(height - bar_height) }
    }
    detail_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    if touch && side_by_side { detail_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLowest) } }
    detail_style.radius = radius
    detail_style.overflow = .Clip
    let (detail_boxes, detail_boxes_error) = mem.alloc[widget.Node](a, 1usize)
    if detail_boxes_error != ok { ret (zero, TooLarge) }
    detail_boxes[0usize] = widget.box(0u64, detail_style, details[0usize..1usize])
    var detail_sem: widget.Semantics = zero
    detail_sem.role = 2u8
    detail_sem.label = options.detail_label
    var detail_pane = widget.semantics(0u64, detail_sem, style.defaults(), detail_boxes[0usize..1usize])
    // (D1411, docs/ux/components/NavigationSplit, keyboard) Side by side, Escape in
    // the detail returns the focus to the list's `list_focus`.
    if side_by_side && options.list_focus != 0u64 && mem.address_of(t.runtime) != 0usize {
        let (backs, backs_error) = mem.alloc[control.FocusTo](a, 1usize)
        let (escaping, escaping_error) = mem.alloc[widget.Node](a, 1usize)
        if backs_error != ok || escaping_error != ok { ret (zero, TooLarge) }
        backs[0usize] = control.FocusTo { runtime: t.runtime, key: options.list_focus }
        escaping[0usize] = detail_pane
        detail_pane = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: zero, default_action: zero, cancel_action: widget.Submit { ctx: mem.cast[*void](&backs[0usize]), invoke: control.focus_to_fire }, keys: zero }, style.defaults(), escaping[0usize..1usize])
    }
    if side_by_side {
        var least_list: f32 = 200.0
        var least_detail: f32 = 320.0
        var inset: f32 = 0.0
        if touch {
            least_list = 280.0
            least_detail = 360.0
            inset = 16.0
        }
        // (D1409, docs/ux/components/NavigationSplit, snap points) On touch the
        // list snaps to 360 and to half the split within 16.
        var split_options: control.SplitOptions = zero
        // (D1410, docs/ux/components/NavigationSplit, keyboard) F6 cycles the panes.
        split_options.first_focus = options.list_focus
        split_options.second_focus = options.detail_focus
        let (points, points_error) = mem.alloc[f32](a, 2usize)
        if points_error != ok { ret (zero, TooLarge) }
        if touch {
            points[0usize] = 360.0
            points[1usize] = control.max_zero(width - 2.0 * inset) * 0.5
            split_options.snaps = true
            split_options.points = points[0usize..2usize]
        }
        let (split_made, split_error) = control.split_view_with(a, key, t, "Resize list", .Horizontal, list_pane, detail_pane, position, least_list, least_detail, change, control.max_zero(width - 2.0 * inset), control.max_zero(height - 2.0 * inset), split_options)
        if split_error != ok { ret (zero, split_error) }
        var split = split_made
        if supported {
            let (with_support, support_error) = split_supported(a, t, split_made, control.max_zero(width - 2.0 * inset), control.max_zero(height - 2.0 * inset), touch, options)
            if support_error != ok { ret (zero, support_error) }
            split = with_support
        }
        if !touch { ret (split, ok) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = split
        var window = control.sized_style(whole, height)
        window.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
        ret (widget.padded(0u64, inset, inset, inset, inset, window, held[0usize..1usize]), ok)
    }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = list_pane
    if showing_detail {
        body[0usize] = detail_pane
        if options.detail_title.len > 0usize {
            var bar_options = app_bar_options()
            let (named, named_error) = joined(a, "Back to ", options.list_label)
            if named_error != ok { ret (zero, named_error) }
            bar_options.back_label = named
            bar_options.back = options.pop
            if t.tokens.profile == .CupertinoLike { bar_options.back_label = options.list_label }
            var nothing: []const Action = zero
            let (bar, bar_error) = app_bar_of(a, key + 4u64, t, options.detail_title, nothing, nothing, bar_options, width)
            if bar_error != ok { ret (zero, bar_error) }
            let (stacked, stacked_error) = mem.alloc[widget.Node](a, 2usize)
            if stacked_error != ok { ret (zero, TooLarge) }
            stacked[0usize] = bar
            stacked[1usize] = detail_pane
            var column = style.defaults()
            column.width = style.Length { Px: width }
            column.height = style.Length { Px: height }
            body[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, column, stacked[0usize..2usize])
        }
    }
    // (D1412, docs/ux/components/NavigationSplit, motion) In a single pane the
    // detail pushes in from the end over `duration-medium-2` on
    // `ease-emphasized-decelerate` (kept on the page, slot `key + 1048003`);
    // Back and reduced motion change at once.
    var push_goal: f32 = 0.0
    if showing_detail { push_goal = 1.0 }
    let pushed = control.eased_emphasized(t, key, key + 1048003u64, push_goal, true, t.tokens.durations.medium2)
    if showing_detail {
        let (pushing, pushing_error) = mem.alloc[widget.Node](a, 1usize)
        if pushing_error != ok { ret (zero, TooLarge) }
        var toward = width * (1.0 - pushed)
        if t.tokens.direction == .RightToLeft { toward = 0.0 - toward }
        pushing[0usize] = body[0usize]
        body[0usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: toward, y: 0.0 } }, style.defaults(), pushing[0usize..1usize])
    }
    var page = control.sized_style(width, height)
    page.overflow = .Clip
    var sem: widget.Semantics = zero
    sem.role = 2u8
    let (boxed, boxed_error) = mem.alloc[widget.Node](a, 1usize)
    if boxed_error != ok { ret (zero, TooLarge) }
    boxed[0usize] = widget.box(key, page, body[0usize..1usize])
    let made = widget.semantics(0u64, sem, style.defaults(), boxed[0usize..1usize])
    if showing_detail && options.detail_title.len > 0usize {
        let (backed, backed_error) = back_scope(a, key + 6u64, made, options.pop)
        ret (backed, backed_error)
    }
    ret (made, ok)
}

// A navigation drawer: the destinations (their rows keyed `key + 2 + index`) in
// a modal overlay (keyed `key`) along the left edge of the window while `open`;
// a press outside or Escape fires `dismiss`; nothing while shut. The v2 modal
// drawer of D973 below over labels alone.
fn navigation_drawer(a: *mem.Arena, key: widget.Key, t: *const control.Theme, labels: []const str, selected: usize, picks: []const widget.Submit, open: bool, dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    let (items, items_error) = destinations_of(a, labels)
    if items_error != ok { ret (zero, items_error) }
    let (made, made_error) = navigation_drawer_of(a, key, t, "", items, selected, picks, open, dismiss, width)
    ret (made, made_error)
}

// A drawer's sheet (D973): the optional header, then the rows, in a column
// `width` wide, `pad` in; a list named "Main" (keyed `key`). The selected or
// focused row is its one Tab stop; Up/Down move focus, Home/End jump, and the
// pressable's Enter and Space activate it. The runtime's buffered TabList
// typeahead moves focus by label.
fn drawer_sheet(a: *mem.Arena, key: widget.Key, t: *const control.Theme, header: str, items: []const Destination, selected: usize, picks: []const widget.Submit, row_height: f32, start: f32, end: f32, pad: f32, head_top: f32, head_bottom: f32, width: f32) -> (widget.Node, err) {
    if picks.len != items.len { ret (zero, TooLarge) }
    let (pick_actions, tab_stop, pick_actions_error) = destination_actions(a, key + 1u64, t, picks, selected)
    if pick_actions_error != ok { ret (zero, pick_actions_error) }
    let (rows, rows_error) = destination_rows(a, key + 1u64, t, items, selected, pick_actions, tab_stop, row_height, start, end, control.max_zero(width - 2.0 * pad))
    if rows_error != ok { ret (zero, rows_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, rows.len + 1usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if header.len > 0usize {
        var heading = control.text_options()
        heading.role = .TitleSmall
        heading.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, header, t, heading, style.color(t.tokens, .OnSurfaceVariant))
        if said_error != ok { ret (zero, said_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = said
        let sides = control.max_zero(16.0 - pad)
        parts[0usize] = widget.padded(0u64, sides, control.max_zero(head_top - pad), sides, head_bottom, style.defaults(), held[0usize..1usize])
        n = 1usize
    }
    var k = 0usize
    while k < rows.len {
        parts[n] = rows[k]
        n += 1usize
        k += 1usize
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..n])
    var sem: widget.Semantics = zero
    sem.role = 20u8
    sem.label = "Main"
    sem.row_count = u32(items.len)
    let (made, made_error) = destination_tab_list(a, key, t, .Sidebar, pick_actions, false, sem, column[0usize])
    ret (made, made_error)
}

type DrawerPick = struct { pick: widget.Submit, dismiss: widget.Submit }

fn drawer_pick_fire(ctx: *void) -> err {
    let p = mem.cast[*DrawerPick](ctx)
    let picked = widget.fire_submit(p.pick)
    if picked != ok { ret picked }
    ret widget.fire_submit(p.dismiss)
}

// (D1270) An edge swipe's drag: past 56 inward it opens the drawer.
type EdgeSwipe = struct { open: widget.Submit, rtl: bool }

fn edge_swipe_drag(ctx: *void, g: widget.Gesture) -> err {
    let e = mem.cast[*EdgeSwipe](ctx)
    switch g {
    case .DragMove as d:
        var moved = d.position.x - d.start.x
        if e.rtl { moved = 0.0 - moved }
        if moved >= 56.0 { ret widget.fire_submit(e.open) }
        ret ok
    default:
        ret ok
    }
}

// (D1270, docs/ux/components/NavigationDrawer, edge swipe) `content` (`width` by
// `height`) with a 20 wide drag strip (keyed `key`) along its start edge (the
// end in right-to-left): a drag from it 56 inward fires `open`, which the caller
// answers by opening the modal drawer. The strip takes no tap, focus or place in
// the tree. Callers leave it out where the host's gesture navigation claims the
// edge.
fn drawer_edge_swipe(a: *mem.Arena, key: widget.Key, t: *const control.Theme, content: widget.Node, open: widget.Submit, width: f32, height: f32) -> (widget.Node, err) {
    let rtl = t.tokens.direction == .RightToLeft
    let (swipes, swipes_error) = mem.alloc[EdgeSwipe](a, 1usize)
    if swipes_error != ok { ret (zero, TooLarge) }
    swipes[0usize] = EdgeSwipe { open: open, rtl: rtl }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 3usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = content
    layers[2usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&swipes[0usize]), invoke: edge_swipe_drag }, gestures: widget.GESTURE_DRAG, enabled: true, focusable: false }, control.sized_style(20.0, height), zero)
    var x: f32 = 0.0
    if rtl { x = control.max_zero(width - 20.0) }
    layers[1usize] = widget.positioned(0u64, x, 0.0, style.defaults(), layers[2usize..3usize])
    ret (widget.stack(0u64, control.sized_style(width, height), layers[0usize..2usize]), ok)
}

// v2 (D973, docs/ux/components/NavigationDrawer, modal): 256 to 360 wide and the
// window's height on `surface-container-low`, its end corners `radius-lg`,
// elevation 1, 12 in, over a `scrim` at 32% across the window; the header in
// `title-small` `on-surface-variant` 16 in, 16 above and 12 below; the rows of
// `destination_rows` 56 tall, 16 in and 24 at the end, sections with their
// headings and dividers. A modal dialog named "Navigation" round the list; a
// successful destination pick, press on the scrim or Escape fires `dismiss`.
// (D1270) `drawer_edge_swipe` opens it from the start edge; (D1286) it slides
// in and out.
fn navigation_drawer_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, header: str, items: []const Destination, selected: usize, picks: []const widget.Submit, open: bool, dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    // (D1286) The drawer slides in from its edge over `duration-medium-2` with the
    // scrim fading in, and out over `duration-short-4`, still built while it
    // leaves (no longer modal, so the focus returns at once); it stands in a box
    // keyed `key + 8192` that is there open or shut, so
    // the slide is remembered. Reduced motion jumps.
    var goal: f32 = 0.0
    var span = t.tokens.durations.short4
    if open {
        goal = 1.0
        span = t.tokens.durations.medium2
    }
    // (D1447, docs/ux/components/NavigationDrawer, motion) Entering decelerates
    // and leaving accelerates, on the emphasized pair.
    let shown = control.eased_emphasized(t, key + 8192u64, key + 8193u64, goal, false, span)
    if !open && shown <= 0.0 { ret (widget.box(key + 8192u64, style.defaults(), zero), ok) }
    if picks.len != items.len { ret (zero, TooLarge) }
    let (pick_contexts, pick_contexts_error) = mem.alloc[DrawerPick](a, picks.len)
    if pick_contexts_error != ok { ret (zero, TooLarge) }
    let (closing_picks, closing_picks_error) = mem.alloc[widget.Submit](a, picks.len)
    if closing_picks_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < picks.len {
        pick_contexts[i] = DrawerPick { pick: picks[i], dismiss: *dismiss }
        closing_picks[i] = widget.Submit { ctx: mem.cast[*void](&pick_contexts[i]), invoke: drawer_pick_fire }
        i += 1usize
    }
    var wide = width
    if wide < 256.0 { wide = 256.0 }
    if wide > 360.0 { wide = 360.0 }
    let (sheet_node, sheet_error) = drawer_sheet(a, key + 1u64, t, header, items, selected, closing_picks[0usize..picks.len], 56.0, 16.0, 24.0, 12.0, 16.0, 12.0, wide)
    if sheet_error != ok { ret (zero, sheet_error) }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = sheet_node
    var sheet = control.surface_options(t)
    sheet.background = .SurfaceContainerLow
    sheet.elevation = 1u8
    sheet.radius = 0.0
    sheet.padding = 12.0
    var sheet_style = control.surface_style(t, sheet)
    sheet_style.width = style.Length { Px: wide }
    sheet_style.height = style.Length { Percent: 100.0 }
    let lg = t.tokens.radii.lg
    sheet_style.corners = style.Corners { top_left: 0.0, top_right: lg, bottom_right: lg, bottom_left: 0.0 }
    let rtl = t.tokens.direction == .RightToLeft
    if rtl { sheet_style.corners = style.Corners { top_left: lg, top_right: 0.0, bottom_right: 0.0, bottom_left: lg } }
    if looks_y63.owns(t) {
        // Windows' overlay pane rounds its end corners 8; GNOME's and Apple's sidebars are square.
        var flat_end: f32 = 0.0
        if t.tokens.profile == .Windows { flat_end = 8.0 }
        sheet_style.corners = style.Corners { top_left: 0.0, top_right: flat_end, bottom_right: flat_end, bottom_left: 0.0 }
        if rtl { sheet_style.corners = style.Corners { top_left: flat_end, top_right: 0.0, bottom_right: 0.0, bottom_left: flat_end } }
    }
    let (panel, panel_error) = mem.alloc[widget.Node](a, 1usize)
    if panel_error != ok { ret (zero, TooLarge) }
    panel[0usize] = widget.box(0u64, sheet_style, body[0usize..1usize])
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: open, shortcuts: none, default_action: zero, cancel_action: *dismiss, keys: zero }, style.defaults(), panel[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 23u8
    sem.label = "Navigation"
    sem.states = accessibility.STATE_MODAL
    let (drawer, drawer_error) = mem.alloc[widget.Node](a, 1usize)
    if drawer_error != ok { ret (zero, TooLarge) }
    drawer[0usize] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    let rtl_slide = t.tokens.direction == .RightToLeft
    if shown < 1.0 {
        var dx = 0.0 - (1.0 - shown) * (wide + 24.0)
        if rtl_slide { dx = 0.0 - dx }
        let (sliding, sliding_error) = mem.alloc[widget.Node](a, 1usize)
        if sliding_error != ok { ret (zero, TooLarge) }
        sliding[0usize] = drawer[0usize]
        drawer[0usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: dx, y: 0.0 } }, style.defaults(), sliding[0usize..1usize])
    }
    // The scrim is an overlay of its own under the drawer: a press on it misses
    // the modal drawer, which dismisses it.
    var dim = style.defaults()
    dim.width = style.Length { Percent: 100.0 }
    dim.height = style.Length { Percent: 100.0 }
    dim.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .Scrim), t.tokens.states.scrim * shown) }
    let (dims, dims_error) = mem.alloc[widget.Node](a, 1usize)
    if dims_error != ok { ret (zero, TooLarge) }
    dims[0usize] = widget.box(0u64, dim, zero)
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = widget.overlay(0u64, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: false, dismiss: zero }, style.defaults(), dims[0usize..1usize])
    var placement: widget.Placement = .Left
    if rtl { placement = .Right }
    layers[1usize] = widget.overlay(key, widget.Overlay { anchor: 0u64, placement: placement, offset: zero, modal: open, dismiss: *dismiss }, style.defaults(), drawer[0usize..1usize])
    ret (widget.box(key + 8192u64, style.defaults(), layers[0usize..2usize]), ok)
}

// (D1269) A standard drawer's state: shown, hidden (nothing), or collapsed to
// the rail.
type DrawerState = enum u8 { Shown, Hidden, Rail }

// (D1269, docs/ux/components/NavigationDrawer, standard states) The standard
// drawer as `state` asks: hidden, an empty box (keyed `key`) no wider than
// nothing; collapsed, the destinations as an 80 rail (`destination_bar_of`,
// keyed `key`); shown, the drawer with the ResizablePane sash on its end edge
// (`pane_with_reserve`, keyed `key + 4096`) reporting widths held to 200..280
// through `resize` when that is set. The caller keeps the state and width.
fn navigation_drawer_standard_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, header: str, items: []const Destination, selected: usize, picks: []const widget.Submit, width: f32, height: f32, state: DrawerState, resize: widget.Change[f32]) -> (widget.Node, err) {
    if state == .Hidden { ret (widget.box(key, control.sized_style(0.0, height), zero), ok) }
    if state == .Rail {
        let (rail, rail_error) = destination_bar_of(a, key, t, items, selected, picks, .Rail, 80.0)
        ret (rail, rail_error)
    }
    let (drawer, drawer_error) = navigation_drawer_standard(a, key, t, header, items, selected, picks, width, height)
    if drawer_error != ok || !widget.change_set[f32](resize.invoke) { ret (drawer, drawer_error) }
    let (sized, sized_error) = control.pane_with_reserve(a, key + 4096u64, t, "Navigation width", .Horizontal, width, 200.0, 280.0, 0u64, 0.0, resize, drawer, false)
    ret (sized, sized_error)
}

// v2 (D973, docs/ux/components/NavigationDrawer, standard): in the layout,
// `width` wide (200-280 at pointer density) and `height` tall, square with no
// shadow on `surface-container-low`, 8 in (12 touch); the header 12 above and 8
// below (16 and 12 touch); rows 40 tall 12 in at both ends (56, 16 and 24
// touch); the list (keyed `key + 1`, rows `key + 2 + index`) in a group named
// "Main" keyed `key`.
// (D1269) `navigation_drawer_standard_with` hides it, collapses it to the rail
// or gives it its resizing sash.
fn navigation_drawer_standard(a: *mem.Arena, key: widget.Key, t: *const control.Theme, header: str, items: []const Destination, selected: usize, picks: []const widget.Submit, width: f32, height: f32) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var row_height: f32 = 40.0
    var start: f32 = 12.0
    var end: f32 = 12.0
    var pad: f32 = 8.0
    var head_top: f32 = 12.0
    var head_bottom: f32 = 8.0
    if touch {
        row_height = 56.0
        start = 16.0
        end = 24.0
        pad = 12.0
        head_top = 16.0
        head_bottom = 12.0
    }
    let (sheet_node, sheet_error) = drawer_sheet(a, key + 1u64, t, header, items, selected, picks, row_height, start, end, pad, head_top, head_bottom, width)
    if sheet_error != ok { ret (zero, sheet_error) }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = sheet_node
    var sheet_style = control.sized_style(width, height)
    sheet_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
    let rim = style.Length { Px: pad }
    sheet_style.padding = style.EdgeLengths { left: rim, top: rim, right: rim, bottom: rim }
    let (panel, panel_error) = mem.alloc[widget.Node](a, 1usize)
    if panel_error != ok { ret (zero, TooLarge) }
    panel[0usize] = widget.box(0u64, sheet_style, body[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = "Main"
    ret (widget.semantics(key, sem, style.defaults(), panel[0usize..1usize]), ok)
}

// The three explicit forms of the destination bar, for a caller that chooses.
fn navigation_rail(a: *mem.Arena, key: widget.Key, t: *const control.Theme, labels: []const str, selected: usize, picks: []const widget.Submit, width: f32) -> (widget.Node, err) {
    let (made, made_error) = destination_bar(a, key, t, labels, selected, picks, .Rail, width)
    ret (made, made_error)
}

fn bottom_navigation(a: *mem.Arena, key: widget.Key, t: *const control.Theme, labels: []const str, selected: usize, picks: []const widget.Submit, width: f32) -> (widget.Node, err) {
    let (made, made_error) = destination_bar(a, key, t, labels, selected, picks, .Bottom, width)
    ret (made, made_error)
}

fn sidebar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, labels: []const str, selected: usize, picks: []const widget.Submit, width: f32) -> (widget.Node, err) {
    let (made, made_error) = destination_bar(a, key, t, labels, selected, picks, .Sidebar, width)
    ret (made, made_error)
}

// Breadcrumbs: the path's names in a row, every one but the last a link keyed
// `key + 1 + index` firing its pick, the last the current place; a group in the
// tree named `label`. The full trail of D972 below.
fn breadcrumbs(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, names: []const str, picks: []const widget.Submit) -> (widget.Node, err) {
    let (made, made_error) = breadcrumbs_of(a, key, t, label, names, picks, breadcrumbs_options())
    ret (made, made_error)
}

// A trail's form (D972): `hidden` middle levels collapsed into one overflow crumb
// (keyed `key + 40`; its menu `key + 41`, the levels `key + 42 + index`) that
// `toggle` opens while `open`; or `compact`, the parent link alone.
// (D1250) `width`, when set and `hidden` is not, collapses as many levels as the
// trail needs to fit it (`breadcrumbs_fit`).
// (D1308) `root_icon` leads the root crumb with `root_glyph`. With `edit` set,
// Ctrl+L on the trail or a press on its empty space fires it; `editing` puts the
// path field in the trail's place over `path` (the caller's buffer, `path_len`
// long, told through `typed`), Enter firing `go` and Escape `cancel`, and
// `path_error` said under it.
// (D1326) With `sibling_toggle` set, a hovered or focused ancestor crumb shows a
// `chevron-down` (keyed `key + 100 + index`) reporting its index; `sibling_open`
// (the index plus one, 0 for none) opens that crumb's menu of `siblings`.
// (D1361) A drag dropped on a crumb: the crumb's index and the drag's payload.
type CrumbDrop = struct { index: usize, payload: u64 }
type CrumbDropAsk = struct { index: usize, drop: widget.Change[CrumbDrop] }

fn crumb_drop_gesture(ctx: *void, g: widget.Gesture) -> err {
    let d = mem.cast[*CrumbDropAsk](ctx)
    switch g {
    case .Drop as dropped:
        ret widget.fire_change[CrumbDrop](d.drop, CrumbDrop { index: d.index, payload: dropped.payload })
    default:
        ret ok
    }
}

// (D1361) `drop`, when set, makes each crumb before the current place a drop
// target. (D1396) `complete`, when set, is Tab in the editable path: the host's
// folder-name completion, which rewrites `path` through `typed`.
type BreadcrumbsOptions = struct { hidden: usize, open: bool, toggle: widget.Submit, compact: bool, width: f32, root_icon: bool, root_glyph: control.GlyphKind, edit: widget.Submit, editing: bool, path: []u8, path_len: usize, typed: widget.Change[str], go: widget.Submit, cancel: widget.Submit, path_error: str, sibling_toggle: widget.Change[usize], sibling_open: usize, siblings: []const overlay.MenuItem, drop: widget.Change[CrumbDrop], complete: widget.Submit }

// (D1326) A sibling chevron's press: which crumb.
type SiblingAsk = struct { index: usize, toggle: widget.Change[usize] }

fn sibling_ask_fire(ctx: *void) -> err {
    let s = mem.cast[*SiblingAsk](ctx)
    ret widget.fire_change[usize](s.toggle, s.index)
}

fn breadcrumbs_options() -> BreadcrumbsOptions {
    var out: BreadcrumbsOptions = zero
    ret out
}

// A crumb's look (D972): `height` tall, 8 at the sides, `radius-sm`, the ink
// `on-surface-variant` (`on-surface` hovered) and its `state-hover` layer.
fn crumb_look(t: *const control.Theme, key: widget.Key, height: f32) -> (style.ResolvedControl, paint.Color) {
    let state = control.control_state(t, key, true, false)
    var ink = style.color(t.tokens, .OnSurfaceVariant)
    if state.hovered { ink = style.color(t.tokens, .OnSurface) }
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = control.with_alpha(ink, control.state_opacity(t, state))
    look.foreground = ink
    look.border_width = 0.0
    look.opacity = 1.0
    look.radius = t.tokens.radii.sm
    look.custom_padding = true
    look.padding = 8.0
    look.padding_y = 0.0
    look.min_height = height
    look.min_width = 16.0
    ret (look, ink)
}

// One crumb (D972): a link keyed `key` named `label`, its `body-medium` words (or
// `glyph` when `drawn`) under the crumb look, at most `widest` across.
// (D1290) `text` cut in the middle to fit `room` as `caption` measures it: as
// many characters kept from each end as fit around "...", the start taking the
// odd one; the text itself when it fits or nothing measures (no fonts).
fn middle_cut(a: *mem.Arena, t: *const control.Theme, text: str, caption: control.TextOptions, room: f32) -> str {
    let ink = style.color(t.tokens, .OnSurface)
    let (whole, whole_error) = control.colored_text(a, 0u64, text, t, caption, ink)
    if whole_error != ok { ret text }
    let full = widget.text_width(a, whole)
    if full <= room || full <= 0.0 { ret text }
    let (out, out_error) = mem.alloc[u8](a, text.len + 3usize)
    if out_error != ok { ret text }
    // Character starts, so a cut never splits one.
    let (starts, starts_error) = mem.alloc[usize](a, text.len + 1usize)
    if starts_error != ok { ret text }
    var chars = 0usize
    var i = 0usize
    while i < text.len {
        if (u32(text[i]) & 192u32) != 128u32 {
            starts[chars] = i
            chars += 1usize
        }
        i += 1usize
    }
    starts[chars] = text.len
    // The pieces are measured apart and summed: the ends and the dots.
    let (dots, dots_error) = control.colored_text(a, 0u64, "...", t, caption, ink)
    if dots_error != ok { ret text }
    let dots_width = widget.text_width(a, dots)
    // The most characters that fit, found by halving (the width grows with them).
    var low = 0usize
    var high = chars - 1usize
    while low < high {
        let keep = (low + high + 1usize) / 2usize
        let head = (keep + 1usize) / 2usize
        let tail = keep - head
        let (front, front_error) = control.colored_text(a, 0u64, text[0usize..starts[head]], t, caption, ink)
        let (back, back_error) = control.colored_text(a, 0u64, text[starts[chars - tail]..text.len], t, caption, ink)
        if front_error != ok || back_error != ok { ret text }
        if widget.text_width(a, front) + dots_width + widget.text_width(a, back) <= room {
            low = keep
        } else {
            high = keep - 1usize
        }
    }
    let head = (low + 1usize) / 2usize
    let tail = low - head
    var n = control.copy_text(out, text[0usize..starts[head]])
    n += control.copy_text(out[n..out.len], "...")
    n += control.copy_text(out[n..out.len], text[starts[chars - tail]..text.len])
    ret out[0usize..n]
}

fn trail_crumb(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, action: *const widget.Submit, height: f32, widest: f32) -> (widget.Node, err) {
    let (made, made_error) = trail_crumb_icon(a, key, t, label, action, height, widest, false, .MoreHoriz)
    ret (made, made_error)
}

// (D1308) The same led, with `has_icon`, by an 18 `glyph` 4 before the label.
fn trail_crumb_icon(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, action: *const widget.Submit, height: f32, widest: f32, has_icon: bool, glyph: control.GlyphKind) -> (widget.Node, err) {
    let (look, ink) = crumb_look(t, key, height)
    var caption = control.text_options()
    caption.role = .BodyMedium
    caption.wrap = .None
    caption.ellipsis = "..."
    caption.max_lines = 1u32
    // (D1290) A long name is cut in its middle, its whole name kept as the
    // crumb's name in the tree.
    var room = control.max_zero(widest - 16.0)
    if has_icon { room = control.max_zero(room - 22.0) }
    let shown = middle_cut(a, t, label, caption, room)
    let (said, said_error) = control.colored_text(a, 0u64, shown, t, caption, ink)
    if said_error != ok { ret (zero, said_error) }
    var content = said
    if has_icon {
        let (lead, lead_error) = control.icon_square(a, ink, glyph, 18.0)
        if lead_error != ok { ret (zero, lead_error) }
        let (bits, bits_error) = mem.alloc[widget.Node](a, 2usize)
        if bits_error != ok { ret (zero, TooLarge) }
        bits[0usize] = lead
        bits[1usize] = said
        content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), bits[0usize..2usize])
    }
    if t.tokens.profile == .MaterialLike {
        // Android (round 86): the label is centred in the crumb's full target height, on the line of the chevrons and the current place.
        let (held_label, held_label_error) = mem.alloc[widget.Node](a, 1usize)
        if held_label_error != ok { ret (zero, TooLarge) }
        held_label[0usize] = content
        var centred = style.defaults()
        centred.height = style.Length { Px: height }
        content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, centred, held_label[0usize..1usize])
    }
    let (made, made_error) = control.pressable_states(a, key, t, 9u8, label, look, true, false, 0u32, 0u32, 0u64, action, content)
    if made_error != ok { ret (zero, made_error) }
    var capped = made
    capped.style.max_width = style.Length { Px: widest }
    // (D1291) A cut name shows whole in a tooltip (keyed `key + 1000000`) on
    // hover or keyboard focus.
    if shown.len != label.len {
        let (tip, tip_error) = overlay.tooltip(a, key + 1000000u64, t, key, label, overlay.tooltip_wanted(t, key))
        if tip_error != ok { ret (zero, tip_error) }
        let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
        if layers_error != ok { ret (zero, TooLarge) }
        layers[0usize] = capped
        layers[1usize] = tip
        ret (widget.stack(0u64, style.defaults(), layers[0usize..2usize]), ok)
    }
    ret (capped, ok)
}

// (D1250) How many levels a trail of `names` must collapse to fit `width`: the
// fewest, keeping the root and the last two, from its measured crumbs -- each
// label plus 16 of padding, capped at 200 (160 touch; the current place at 320),
// a 16 chevron between, and the overflow crumb its height square.
fn breadcrumbs_fit(a: *mem.Arena, t: *const control.Theme, names: []const str, width: f32) -> usize {
    if names.len < 4usize { ret 0usize }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var widest: f32 = 200.0
    var more: f32 = 32.0
    if touch {
        widest = 160.0
        more = 48.0
    }
    let last = names.len - 1usize
    let (widths, widths_error) = mem.alloc[f32](a, names.len)
    if widths_error != ok { ret 0usize }
    var i = 0usize
    while i < names.len {
        var caption = control.text_options()
        caption.role = .BodyMedium
        if i == last { caption.role = .TitleSmall }
        caption.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, names[i], t, caption, style.color(t.tokens, .OnSurface))
        var w: f32 = 16.0
        if said_error == ok { w += widget.text_width(a, said) }
        if i < last && w > widest { w = widest }
        if i == last && w > 320.0 { w = 320.0 }
        widths[i] = w
        i += 1usize
    }
    var hidden = 0usize
    while hidden + 3usize <= names.len {
        var total: f32 = 0.0
        var shown = 0usize
        i = 0usize
        while i < names.len {
            if hidden > 0usize && i >= 1usize && i <= hidden {
                if i == 1usize {
                    total += more
                    shown += 1usize
                }
            } else {
                total += widths[i]
                shown += 1usize
            }
            i += 1usize
        }
        total += 16.0 * f32(shown - 1usize)
        if total <= width { ret hidden }
        hidden += 1usize
    }
    ret names.len - 3usize
}

// v2 (D972, docs/ux/components/Breadcrumbs): one row that never wraps. A crumb is
// a link 32 tall at pointer density (48 touch), 8 at its sides, `radius-sm`, its
// `body-medium` label in `on-surface-variant` (`on-surface` hovered) under the
// `state-hover` layer, at most 200 wide (160 touch) and cut with an ellipsis.
// Between crumbs stands a 16 direction-mirrored chevron in
// `on-surface-variant`, out of the tree. The current place is `body-medium` at 600 (D1466) in
// `on-surface`, at most 320 wide: text marked Current, no Tab stop. With `hidden`
// levels the root and the last two stay and the rest collapse into a `more-horiz`
// crumb, a button named "Show 3 hidden levels" with a menu of them in order.
// Compact, the trail is the parent alone as a 48 tall link led by
// a start-facing chevron. The trail is a group named `label` round a list.
// (D1250) With `options.width` the trail measures its crumbs and collapses the
// fewest levels that let it fit.
// (D1290) A long crumb is cut in its middle (`middle_cut`).
// (D1291) A cut crumb's whole name is its tooltip.
// (D1308) The root crumb's icon and the editable path (`BreadcrumbsOptions`):
// the path field is keyed `key + 60`, the empty space after the trail `key + 61`.
// (D1326) Sibling menus from `BreadcrumbsOptions.sibling_toggle`.
// (D1361) Drop targets from `BreadcrumbsOptions.drop`.
// (D1374) A drag held there `duration-long-2` navigates to the crumb.
// (D1396) Tab completes folder names through `BreadcrumbsOptions.complete`.
fn breadcrumbs_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, names: []const str, picks: []const widget.Submit, given: BreadcrumbsOptions) -> (widget.Node, err) {
    if picks.len != names.len || names.len == 0usize { ret (zero, TooLarge) }
    var options = given
    // The trail's own actions, in the arena since the tree outlives this call:
    // edit, go and cancel.
    let (path_actions, path_actions_error) = mem.alloc[widget.Submit](a, 3usize)
    if path_actions_error != ok { ret (zero, TooLarge) }
    path_actions[0usize] = options.edit
    path_actions[1usize] = options.go
    path_actions[2usize] = options.cancel
    let editable = widget.submit_set(options.edit.invoke)
    // (D1443, docs/ux/components/Breadcrumbs, motion) The edit field fades in over
    // `duration-short-3` on `ease-standard` (a share kept on the trail, slot `key
    // + 1048602`); reduced motion shows it at once.
    var edit_goal: f32 = 0.0
    if options.editing { edit_goal = 1.0 }
    let edit_share = control.eased_on(t, key, key + 1048602u64, edit_goal, false, t.tokens.durations.short3)
    if options.editing {
        // (D1308) The path as editable text in the trail's place.
        var field = control.field_options()
        field.width = options.width
        field.invalid = options.path_error.len != 0usize
        let (field_node, field_error) = control.text_field(a, key + 60u64, t, label, options.path, options.path_len, options.typed, path_actions[1usize], field)
        if field_error != ok { ret (zero, field_error) }
        let (edited, edited_error) = mem.alloc[widget.Node](a, 2usize)
        if edited_error != ok { ret (zero, TooLarge) }
        edited[0usize] = field_node
        var edited_count = 1usize
        if options.path_error.len != 0usize {
            let (said, said_error) = control.field_message(a, key + 62u64, t, control.Message { validity: .Invalid, text: options.path_error }, key + 60u64)
            if said_error != ok { ret (zero, said_error) }
            edited[1usize] = said
            edited_count = 2usize
        }
        let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
        if column_error != ok { ret (zero, TooLarge) }
        var fading = style.defaults()
        fading.opacity = edit_share
        column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 4.0 }, fading, edited[0usize..edited_count])
        let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
        if scoped_error != ok { ret (zero, TooLarge) }
        // (D1396, docs/ux/components/Breadcrumbs, editing) With `complete`, Tab
        // asks the host to complete the folder name rather than leaving the field.
        var path_keys: []const widget.Shortcut = zero
        if widget.submit_set(options.complete.invoke) {
            let (tabbing, tabbing_error) = mem.alloc[widget.Shortcut](a, 1usize)
            if tabbing_error != ok { ret (zero, TooLarge) }
            tabbing[0usize] = widget.Shortcut { key: 9u32, modifiers: zero, action: options.complete }
            path_keys = tabbing[0usize..1usize]
        }
        scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: path_keys, default_action: zero, cancel_action: path_actions[2usize], keys: zero }, style.defaults(), column[0usize..1usize])
        var editing_sem: widget.Semantics = zero
        editing_sem.role = 2u8
        editing_sem.label = label
        ret (widget.semantics(key, editing_sem, style.defaults(), scoped[0usize..1usize]), ok)
    }
    if options.width > 0.0 && options.hidden == 0usize && !options.compact { options.hidden = breadcrumbs_fit(a, t, names, options.width) }
    if options.hidden > 0usize && options.hidden + 3usize > names.len { ret (zero, TooLarge) }
    let (held, held_error) = mem.alloc[widget.Submit](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = options.toggle
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var h: f32 = 32.0
    var widest: f32 = 200.0
    if touch {
        h = 48.0
        widest = 160.0
    }
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let rtl = t.tokens.direction == .RightToLeft
    let last = names.len - 1usize
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize * names.len + 3usize)
    let (sibling_asks, sibling_asks_error) = mem.alloc[SiblingAsk](a, names.len)
    let (sibling_presses, sibling_presses_error) = mem.alloc[widget.Submit](a, names.len)
    if sibling_asks_error != ok || sibling_presses_error != ok { ret (zero, TooLarge) }
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if options.compact && names.len > 1usize {
        let parent = last - 1usize
        let parent_key = key + 1u64 + u64(parent)
        let (look, ink) = crumb_look(t, parent_key, 48.0)
        let (bits, bits_error) = mem.alloc[widget.Node](a, 2usize)
        if bits_error != ok { ret (zero, TooLarge) }
        var parent_glyph: control.GlyphKind = .ChevronLeft
        if rtl { parent_glyph = .ChevronRight }
        let (chevron, chevron_error) = control.icon_square(a, ink, parent_glyph, 18.0)
        if chevron_error != ok { ret (zero, chevron_error) }
        bits[0usize] = chevron
        var caption = control.text_options()
        caption.role = .BodyMedium
        caption.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, names[parent], t, caption, ink)
        if said_error != ok { ret (zero, said_error) }
        bits[1usize] = said
        // The row stands the target's full 48, so the chevron and name centre in it.
        var row_style = style.defaults()
        row_style.height = style.Length { Px: 48.0 }
        let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, row_style, bits[0usize..2usize])
        let (made, made_error) = control.pressable_states(a, parent_key, t, 9u8, names[parent], look, true, false, 0u32, 0u32, 0u64, &picks[parent], content)
        if made_error != ok { ret (zero, made_error) }
        parts[0usize] = made
        n = 1usize
    } else {
        var i = 0usize
        while i < names.len {
            if i > 0usize {
                var separator_glyph: control.GlyphKind = .ChevronRight
                if rtl { separator_glyph = .ChevronLeft }
                let (chevron, chevron_error) = control.icon_square(a, muted, separator_glyph, 16.0)
                if chevron_error != ok { ret (zero, chevron_error) }
                parts[n] = chevron
                n += 1usize
            }
            if options.hidden > 0usize && i == 1usize {
                // The overflow crumb over the collapsed levels.
                let (items, items_error) = mem.alloc[overlay.MenuItem](a, options.hidden)
                if items_error != ok { ret (zero, TooLarge) }
                var k = 0usize
                while k < options.hidden {
                    items[k] = overlay.MenuItem { label: names[1usize + k], action: picks[1usize + k], enabled: true }
                    k += 1usize
                }
                let (digits, digits_error) = mem.alloc[u8](a, 21usize)
                if digits_error != ok { ret (zero, TooLarge) }
                let count = control.write_i64(digits, i64(options.hidden))
                var tail = " hidden levels"
                if options.hidden == 1usize { tail = " hidden level" }
                let (front, front_error) = joined(a, "Show ", digits[0usize..count])
                if front_error != ok { ret (zero, front_error) }
                let (named, named_error) = joined(a, front, tail)
                if named_error != ok { ret (zero, named_error) }
                let (look, ink) = crumb_look(t, key + 40u64, h)
                let (dots_glyph, dots_error) = control.icon_square(a, ink, .MoreHoriz, 18.0)
                if dots_error != ok { ret (zero, dots_error) }
                var dots = dots_glyph
                if t.tokens.profile == .MaterialLike {
                    let (held_dots, held_dots_error) = mem.alloc[widget.Node](a, 1usize)
                    if held_dots_error != ok { ret (zero, TooLarge) }
                    held_dots[0usize] = dots_glyph
                    var centred_dots = style.defaults()
                    centred_dots.height = style.Length { Px: h }
                    dots = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, centred_dots, held_dots[0usize..1usize])
                }
                var states = 0u32
                if options.open { states = accessibility.STATE_EXPANDED }
                let (more, more_error) = control.pressable_states(a, key + 40u64, t, 3u8, named, look, true, false, states, accessibility.ACTION_SHOW_MENU, key + 41u64, &held[0usize], dots)
                if more_error != ok { ret (zero, more_error) }
                parts[n] = more
                n += 1usize
                let (menu_node, menu_error) = overlay.menu(a, key + 41u64, t, key + 40u64, "Hidden levels", items[0usize..options.hidden], options.open, &held[0usize])
                if menu_error != ok { ret (zero, menu_error) }
                parts[n] = menu_node
                n += 1usize
                i += options.hidden
                continue
            }
            if i < last {
                let (made, made_error) = trail_crumb_icon(a, key + 1u64 + u64(i), t, names[i], &picks[i], h, widest, i == 0usize && options.root_icon, options.root_glyph)
                if made_error != ok { ret (zero, made_error) }
                parts[n] = made
                // (D1361, docs/ux/components/Breadcrumbs, drop target) With `drop`
                // the crumb stands in a drop region (keyed `key + 200 + index`)
                // that fills `primary-container` while a drag is over it.
                if widget.change_set[CrumbDrop](options.drop.invoke) {
                    let drop_key = key + 200u64 + u64(i)
                    let (drop_asks, drop_asks_error) = mem.alloc[CrumbDropAsk](a, 1usize)
                    let (held_crumb, held_crumb_error) = mem.alloc[widget.Node](a, 1usize)
                    if drop_asks_error != ok || held_crumb_error != ok { ret (zero, TooLarge) }
                    drop_asks[0usize] = CrumbDropAsk { index: i, drop: options.drop }
                    held_crumb[0usize] = made
                    var target_look = style.defaults()
                    target_look.radius = t.tokens.radii.sm
                    let (_, has_drag) = widget.dragging(t.runtime)
                    var held_over = false
                    if has_drag {
                        let (drop_box, has_drop_box) = widget.bounds_for_key(t.runtime, drop_key)
                        let at = widget.pointer_position(t.runtime)
                        if has_drop_box && at.x >= drop_box.x && at.x < drop_box.x + drop_box.width && at.y >= drop_box.y && at.y < drop_box.y + drop_box.height {
                            target_look.background = paint.Brush { Solid: style.color(t.tokens, .PrimaryContainer) }
                            held_over = true
                        }
                    }
                    // (D1374, docs/ux/components/Breadcrumbs, drop target) Held over
                    // the crumb `duration-long-2`, the drag navigates there: an ease on
                    // the region (asked every frame, so it starts from rest) that
                    // fires the crumb's pick on arriving.
                    var hold_goal: f32 = 0.0
                    if held_over { hold_goal = 1.0 }
                    let crumb_held = control.eased_on(t, drop_key, drop_key + 1048576u64, hold_goal, true, t.tokens.durations.long2)
                    if held_over && !(crumb_held < 1.0) {
                        let went = widget.fire_submit(picks[i])
                        if went != ok { ret (zero, went) }
                    }
                    parts[n] = widget.region(drop_key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&drop_asks[0usize]), invoke: crumb_drop_gesture }, gestures: widget.GESTURE_DROP, enabled: true, focusable: false }, target_look, held_crumb[0usize..1usize])
                }
                n += 1usize
                // (D1326) The crumb's sibling chevron, while hovered or focused or open.
                if widget.change_set[usize](options.sibling_toggle.invoke) {
                    let chevron_key = key + 100u64 + u64(i)
                    let crumb_state = control.control_state(t, key + 1u64 + u64(i), true, false)
                    let chevron_state = control.control_state(t, chevron_key, true, false)
                    let opened = options.sibling_open == i + 1usize
                    if opened || crumb_state.hovered || crumb_state.focused || chevron_state.hovered || chevron_state.focused {
                        sibling_asks[i] = SiblingAsk { index: i, toggle: options.sibling_toggle }
                        sibling_presses[i] = widget.Submit { ctx: mem.cast[*void](&sibling_asks[i]), invoke: sibling_ask_fire }
                        var states = 0u32
                        if opened { states = accessibility.STATE_EXPANDED }
                        let (chevron, chevron_error) = control.glyph_action(a, chevron_key, t, .ChevronDown, "Show siblings", &sibling_presses[i], 24.0, 16.0, muted, true, states, accessibility.ACTION_SHOW_MENU, key + 99u64)
                        if chevron_error != ok { ret (zero, chevron_error) }
                        parts[n] = chevron
                        n += 1usize
                        if opened {
                            let (sibling_menu, sibling_menu_error) = overlay.menu(a, key + 99u64, t, chevron_key, "Siblings", options.siblings, true, &sibling_presses[i])
                            if sibling_menu_error != ok { ret (zero, sibling_menu_error) }
                            parts[n] = sibling_menu
                            n += 1usize
                        }
                    }
                }
            } else {
                // (D1466) The current place is `body-medium` at weight 600, not a
                // heavier role standing in for it.
                var here = control.text_options()
                here.role = .BodyMedium
                here.weight = 600u32
                here.wrap = .None
                here.ellipsis = "..."
                here.max_lines = 1u32
                let (current, current_error) = control.colored_text(a, 0u64, names[i], t, here, style.color(t.tokens, .OnSurface))
                if current_error != ok { ret (zero, current_error) }
                let (held_text, held_text_error) = mem.alloc[widget.Node](a, 1usize)
                if held_text_error != ok { ret (zero, TooLarge) }
                held_text[0usize] = current
                var place = style.defaults()
                place.height = style.Length { Px: h }
                place.max_width = style.Length { Px: 320.0 }
                let sides = style.Length { Px: 8.0 }
                let flat = style.Length { Px: 0.0 }
                place.padding = style.EdgeLengths { left: sides, top: flat, right: sides, bottom: flat }
                let (placed, placed_error) = mem.alloc[widget.Node](a, 1usize)
                if placed_error != ok { ret (zero, TooLarge) }
                placed[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, place, held_text[0usize..1usize])
                var here_sem: widget.Semantics = zero
                here_sem.role = 6u8
                here_sem.states = accessibility.STATE_CURRENT
                parts[n] = widget.semantics(0u64, here_sem, style.defaults(), placed[0usize..1usize])
                n += 1usize
            }
            i += 1usize
        }
    }
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), parts[0usize..n])
    var list_sem: widget.Semantics = zero
    list_sem.role = 10u8
    list_sem.row_count = u32(names.len)
    let (listed, listed_error) = mem.alloc[widget.Node](a, 3usize)
    if listed_error != ok { ret (zero, TooLarge) }
    listed[0usize] = widget.semantics(0u64, list_sem, style.defaults(), row[0usize..1usize])
    if editable && !options.compact {
        // (D1308) Ctrl+L edits the path; so does a press on the trail's empty space.
        var space = style.defaults()
        space.width = style.Length { Flex: 1.0 }
        space.height = style.Length { Px: h }
        listed[1usize] = listed[0usize]
        listed[2usize] = widget.region(key + 61u64, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&path_actions[0usize]), invoke: control.press_tap }, gestures: 1u8, enabled: true, focusable: false }, space, zero)
        var line = style.defaults()
        if options.width > 0.0 { line.width = style.Length { Px: options.width } }
        let (edit_keys, edit_keys_error) = mem.alloc[widget.Shortcut](a, 1usize)
        if edit_keys_error != ok { ret (zero, TooLarge) }
        var held_control: input.Modifiers = zero
        held_control.control = true
        edit_keys[0usize] = widget.Shortcut { key: 76u32, modifiers: held_control, action: path_actions[0usize] }
        let (lined, lined_error) = mem.alloc[widget.Node](a, 1usize)
        if lined_error != ok { ret (zero, TooLarge) }
        lined[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, line, listed[1usize..3usize])
        listed[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: edit_keys[0usize..1usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), lined[0usize..1usize])
    }
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    ret (widget.semantics(key, sem, style.defaults(), listed[0usize..1usize]), ok)
}

// ------------------------------------------------------ document workspace (D852, P3-03)

// An open document: its stable key, its title, whether it has unsaved changes,
// whether it is pinned (its tab keeps no close button and stays where it is).
type Document = struct { key: widget.Key, title: str, dirty: bool, pinned: bool }

// A document tab moved from one index to another.
type DocumentMove = struct { from: usize, to: usize }

// A tab's gestures: a tap picks it, a drag begins a move carrying the index
// (D844), a drop of another's tab on it ends one.
type TabGesture = struct { runtime: *widget.Runtime, focus: widget.Key, index: usize, pinned: bool, pick: widget.Change[usize], move: widget.Change[DocumentMove], group: usize, transfer: widget.Change[DocumentTransfer] }

fn tab_gesture(ctx: *void, g: widget.Gesture) -> err {
    let h = mem.cast[*TabGesture](ctx)
    switch g {
    case .Tap as at:
        let picked = widget.fire_change[usize](h.pick, h.index)
        if picked != ok { ret picked }
        ret widget.focus_key(h.runtime, h.focus)
    case .DragStart as at:
        if h.pinned { ret ok }
        ret widget.begin_drag(h.runtime, tab_payload(h.group, h.index))
    case .Drop as d:
        let (from_group, from, is_tab) = tab_payload_of(d.payload)
        if !is_tab || h.pinned { ret ok }
        // (D1347) Another group's tab moves across; this group's reorders.
        if from_group != h.group { ret widget.fire_change[DocumentTransfer](h.transfer, DocumentTransfer { from_group: from_group, from_index: from, to_group: h.group, to_index: h.index }) }
        if from == h.index { ret ok }
        ret widget.fire_change[DocumentMove](h.move, DocumentMove { from: from, to: h.index })
    default:
        ret ok
    }
}

type TabClose = struct { index: usize, close: widget.Change[usize] }

fn tab_close_fire(ctx: *void) -> err {
    let c = mem.cast[*TabClose](ctx)
    ret widget.fire_change[usize](c.close, c.index)
}

type TabPick = struct { index: usize, pick: widget.Change[usize], runtime: *widget.Runtime, focus: widget.Key }

fn tab_pick_fire(ctx: *void) -> err {
    let p = mem.cast[*TabPick](ctx)
    let picked = widget.fire_change[usize](p.pick, p.index)
    if picked != ok { ret picked }
    ret widget.focus_key(p.runtime, p.focus)
}

type TabMove = struct { move: widget.Change[DocumentMove], from: usize, to: usize, runtime: *widget.Runtime, focus: widget.Key }

fn tab_move_fire(ctx: *void) -> err {
    let m = mem.cast[*TabMove](ctx)
    let moved = widget.fire_change[DocumentMove](m.move, DocumentMove { from: m.from, to: m.to })
    if moved != ok { ret moved }
    ret widget.focus_key(m.runtime, m.focus)
}

// A shared pressable remains pointer-accessible while excluded from a roving
// Tab order.
fn untab_pressable(a: *mem.Arena, node: widget.Node) -> (widget.Node, err) {
    if node.children.len != 1usize { ret (node, ok) }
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

// Document tabs: a tab a document keyed `key + 1 + 2 * index`, the current one
// selected, with a close button (keyed `key + 2 + 2 * index`) after the title
// unless pinned; a tap picks, a close reports the index through `close`, a tab
// dragged onto another reports a `DocumentMove` (pinned tabs neither move nor
// take a drop), and Left and Right from a focused tab pick the neighbours. A tab
// list in the tree named `label`. The v2 strip of D974 below, no group active.
fn document_tabs(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, documents: []const Document, current: usize, pick: widget.Change[usize], close: widget.Change[usize], move: widget.Change[DocumentMove]) -> (widget.Node, err) {
    let (made, made_error) = document_tabs_marked(a, key, t, label, documents, current, pick, close, move, false, false)
    ret (made, made_error)
}

// The same in an editor group (D969): `active` when the group has the keyboard
// focus, which marks its current tab. (`marked` is kept for the callers of
// D969; every v2 tab keeps room for the line.)
//
// v2 (D974, docs/ux/components/DocumentTabs): a strip 40 tall (56 touch) on
// `surface-container`, 4 in at the sides, its tabs 2 apart along the bottom. A
// tab is 36 tall (48 touch), 96 to 220 wide (120 to 240), `radius-sm` at its top
// corners: 12 in at the start (16 touch), 4 at the end, 8 between its parts. Its
// `body-medium` title is one line with an ellipsis, `on-surface-variant` at rest
// under the `state-hover` layer; the current tab is `surface` with an
// `on-surface` title, and in the active group a 2px `primary` line runs along its
// top edge. The close slot is a 24 round button (40 touch) with a 16 (24)
// `close` glyph named "Close <title>"; while the document is dirty and the tab
// neither hovered nor focused it holds an 8 dot in the title colour instead. A
// pinned tab has no close. A tab is named with its state ("lower.e, unsaved
// changes", "neper.json, pinned"), its position and Selected; Home and End pick
// the ends and Delete closes the current tab, beside Left and Right. Ctrl+PageUp
// and Ctrl+PageDown select the previous or next tab in strip order, wrapping;
// adding Shift moves the current tab one place without wrapping.
// The current or focused tab is the strip's one tab stop; close buttons remain
// pointer-only.
// (D1233) Each tab offers Show menu: Close, Close others, Close to the right and
// Close saved over its unpinned tabs.
// (D1329) `document_tabs_with` adds file-type icons, the read-only mark and the
// preview tab's name.
// (D1336) With `width`, overflow scrolling and Show all open files.
// (D1337) The menu's further commands from `DocumentTabsOptions.more`.
// (D1344) A dragged tab lifts and a drop line stands where it would land.
// (D1453) A preview tab's title is italic where the theme has the face.
// (D1477) A ghost of the lifted tab follows the pointer along the strip (an
// overlay keyed `key + 132`); the tab keeps its place until the drop. (D1479)
// The drop line is repeated over the ghost (`key + 133`).
// (D1233) A document strip's tab menu, kept across frames on the strip: whether
// it is open and for which tab.
type TabMenu = struct { open: bool, index: usize }
type TabMenuAsk = struct { runtime: *widget.Runtime, cell: *TabMenu, index: usize }

fn tab_menu_cell(t: *const control.Theme, key: widget.Key) -> (*TabMenu, bool) {
    var none: *TabMenu = zero
    if mem.address_of(t.runtime) == 0usize { ret (none, false) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (none, false) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (none, false) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    let (kept, _, kept_error) = widget.state[TabMenu](&build, key, TabMenu { open: false, index: 0usize })
    if kept_error != ok { ret (none, false) }
    ret (kept, true)
}

fn tab_menu_ask(ctx: *void, action: u32) -> err {
    let ask = mem.cast[*TabMenuAsk](ctx)
    if action != accessibility.ACTION_SHOW_MENU { ret ok }
    ask.cell.open = true
    ask.cell.index = ask.index
    widget.request_animation_frame(ask.runtime)
    ret ok
}

// (D1233) A tab menu command: `close` for each index listed, highest first so
// the caller's lower indices still name the same documents; then the menu shuts.
type TabCloseMany = struct { runtime: *widget.Runtime, cell: *TabMenu, close: widget.Change[usize], indices: []const usize }

fn tab_close_many(ctx: *void) -> err {
    let c = mem.cast[*TabCloseMany](ctx)
    c.cell.open = false
    widget.request_animation_frame(c.runtime)
    var at = c.indices.len
    while at > 0usize {
        at -= 1usize
        try widget.fire_change[usize](c.close, c.indices[at])
    }
    ret ok
}

// (D1233, docs/ux/components/DocumentTabs) The menu of the tab `menu_for`: Close,
// Close others, Close to the right and Close saved, each over the unpinned tabs
// it names and disabled when it names none.
fn tab_menu(a: *mem.Arena, key: widget.Key, t: *const control.Theme, documents: []const Document, menu_for: usize, cell: *TabMenu, close: widget.Change[usize], more: []const str, more_pick: widget.Change[TabCommand]) -> (widget.Node, err) {
    let n = documents.len
    let (lists, lists_error) = mem.alloc[usize](a, 4usize * n)
    if lists_error != ok { ret (zero, TooLarge) }
    var counts: [4]usize = zero
    var i = 0usize
    while i < n {
        if !documents[i].pinned {
            if i == menu_for {
                lists[counts[0usize]] = i
                counts[0usize] += 1usize
            } else {
                lists[n + counts[1usize]] = i
                counts[1usize] += 1usize
            }
            if i > menu_for {
                lists[2usize * n + counts[2usize]] = i
                counts[2usize] += 1usize
            }
            if !documents[i].dirty {
                lists[3usize * n + counts[3usize]] = i
                counts[3usize] += 1usize
            }
        }
        i += 1usize
    }
    let (runs, runs_error) = mem.alloc[TabCloseMany](a, 5usize)
    if runs_error != ok { ret (zero, TooLarge) }
    let (commands, commands_error) = mem.alloc[overlay.MenuCommand](a, 4usize + more.len)
    if commands_error != ok { ret (zero, TooLarge) }
    let (mores, mores_error) = mem.alloc[TabMore](a, more.len)
    if mores_error != ok { ret (zero, TooLarge) }
    var names: [4]str = zero
    names[0usize] = "Close"
    names[1usize] = "Close others"
    names[2usize] = "Close to the right"
    names[3usize] = "Close saved"
    var none: []const usize = zero
    i = 0usize
    while i < 4usize {
        runs[i] = TabCloseMany { runtime: t.runtime, cell: cell, close: close, indices: lists[i * n..i * n + counts[i]] }
        commands[i] = overlay.menu_command(names[i], widget.Submit { ctx: mem.cast[*void](&runs[i]), invoke: tab_close_many })
        commands[i].enabled = counts[i] > 0usize
        i += 1usize
    }
    // (D1337) The caller's further commands after a separator.
    var m = 0usize
    while m < more.len {
        mores[m] = TabMore { runtime: t.runtime, cell: cell, pick: more_pick, ask: TabCommand { index: menu_for, command: m } }
        commands[4usize + m] = overlay.menu_command(more[m], widget.Submit { ctx: mem.cast[*void](&mores[m]), invoke: tab_more_fire })
        if m == 0usize { commands[4usize].separated = true }
        m += 1usize
    }
    runs[4usize] = TabCloseMany { runtime: t.runtime, cell: cell, close: close, indices: none }
    let (closer, closer_error) = mem.alloc[widget.Submit](a, 1usize)
    if closer_error != ok { ret (zero, TooLarge) }
    closer[0usize] = widget.Submit { ctx: mem.cast[*void](&runs[4usize]), invoke: tab_close_many }
    let (at, pointed) = widget.context_point(t.runtime)
    let (made, made_error) = overlay.context_menu_of(a, key, t, key - 129u64 + 2u64 * u64(menu_for), documents[menu_for].title, commands[0usize..4usize + more.len], true, &closer[0usize], at, pointed)
    ret (made, made_error)
}

fn document_tabs_marked(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, documents: []const Document, current: usize, pick: widget.Change[usize], close: widget.Change[usize], move: widget.Change[DocumentMove], marked: bool, active: bool) -> (widget.Node, err) {
    var none_node: widget.Node = zero
    // A group keys its location bar at +150 and actions at +190; the tabs use
    // +1/+2 + 2*i, so more than 73 collide with them.
    if documents.len > 73usize { ret (none_node, TooLarge) }
    var plain: DocumentTabsOptions = zero
    let (made, made_error) = document_tabs_styled(a, key, t, label, documents, current, pick, close, move, active, plain)
    ret (made, made_error)
}

// (D1329, docs/ux/components/DocumentTabs) A strip's per-document extras, by
// index: `icons` a file-type glyph before each title (a pinned tab with one shows
// the icon alone), `read_only` a 16 `visibility` mark after the title with "read
// only" in the tab's name, and `preview` (the index plus one, 0 for none) the
// preview tab, named so.
// (D1336) With `width` the strip scrolls sideways within it, keeping the
// focused tab in view, and ends in a 32 "Show all open files" button (keyed
// `key + 128`) firing `toggle_all`; `all_open` stands its menu of every document
// (keyed `key + 129`), a row picking that document.
// (D1337) `more` names the tab menu's further commands (Pin, Copy path, Reveal
// in folder, Split right -- the caller's words), after a separator; one reports
// the tab and the command's index through `more_pick`.
// (D1347) `group` names the strip's editor group in its drags; a tab of another
// group dropped on one of this strip's reaches `transfer`.
type DocumentTabsOptions = struct { icons: []const control.GlyphKind, read_only: []const bool, preview: usize, width: f32, all_open: bool, toggle_all: widget.Submit, more: []const str, more_pick: widget.Change[TabCommand], group: usize, transfer: widget.Change[DocumentTransfer] }

// (D1347) A document dragged from one group's strip onto another's tab.
type DocumentTransfer = struct { from_group: usize, from_index: usize, to_group: usize, to_index: usize }

// (D1347) A tab drag's payload: this tag plus the group times 4096 plus the index
// plus one.
fn tab_payload_tag() -> u64 {
    ret 4398046511104u64
}

fn tab_payload(group: usize, index: usize) -> u64 {
    ret tab_payload_tag() + u64(group) * 4096u64 + u64(index) + 1u64
}

// (D1347) The group and index a tab drag's payload carries.
fn tab_payload_of(payload: u64) -> (usize, usize, bool) {
    if payload <= tab_payload_tag() || payload > tab_payload_tag() + 4096u64 * 4096u64 { ret (0usize, 0usize, false) }
    let raw = payload - tab_payload_tag() - 1u64
    ret (usize(raw / 4096u64), usize(raw % 4096u64), true)
}

// (D1337) A tab menu's further command: which tab, which command.
type TabCommand = struct { index: usize, command: usize }
type TabMore = struct { runtime: *widget.Runtime, cell: *TabMenu, pick: widget.Change[TabCommand], ask: TabCommand }

fn tab_more_fire(ctx: *void) -> err {
    let m = mem.cast[*TabMore](ctx)
    m.cell.open = false
    widget.request_animation_frame(m.runtime)
    ret widget.fire_change[TabCommand](m.pick, m.ask)
}

// (D1329) `document_tabs` with those extras.
fn document_tabs_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, documents: []const Document, current: usize, pick: widget.Change[usize], close: widget.Change[usize], move: widget.Change[DocumentMove], options: DocumentTabsOptions) -> (widget.Node, err) {
    let (made, made_error) = document_tabs_styled(a, key, t, label, documents, current, pick, close, move, false, options)
    ret (made, made_error)
}

fn document_tabs_styled(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, documents: []const Document, current: usize, pick: widget.Change[usize], close: widget.Change[usize], move: widget.Change[DocumentMove], active: bool, options: DocumentTabsOptions) -> (widget.Node, err) {
    var none_node: widget.Node = zero
    if documents.len > 73usize { ret (none_node, TooLarge) }
    if documents.len > 64usize { ret (zero, TooLarge) }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var strip_height: f32 = 40.0
    var tab_height: f32 = 36.0
    var least: f32 = 96.0
    var most: f32 = 220.0
    var start: f32 = 12.0
    var closer: f32 = 24.0
    var cross: f32 = 16.0
    if touch {
        strip_height = 56.0
        tab_height = 48.0
        least = 120.0
        most = 240.0
        start = 16.0
        closer = 40.0
        cross = 24.0
    }
    let (tabs, tabs_error) = mem.alloc[widget.Node](a, documents.len)
    if tabs_error != ok { ret (zero, TooLarge) }
    let (gestures, gestures_error) = mem.alloc[TabGesture](a, documents.len)
    if gestures_error != ok { ret (zero, TooLarge) }
    let (closes, closes_error) = mem.alloc[TabClose](a, documents.len)
    if closes_error != ok { ret (zero, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, documents.len)
    if actions_error != ok { ret (zero, TooLarge) }
    let (picks, picks_error) = mem.alloc[TabPick](a, 6usize)
    if picks_error != ok { ret (zero, TooLarge) }
    let (moves, moves_error) = mem.alloc[TabMove](a, 2usize)
    if moves_error != ok { ret (zero, TooLarge) }
    let (menu_cell, has_menu_cell) = tab_menu_cell(t, key)
    let (asks, asks_error) = mem.alloc[TabMenuAsk](a, documents.len)
    if asks_error != ok { ret (zero, TooLarge) }
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    var tab_stop = current
    if tab_stop >= documents.len { tab_stop = 0usize }
    var focused = 0usize
    while focused < documents.len {
        if widget.focus_within(t.runtime, key + 1u64 + 2u64 * u64(focused)) {
            tab_stop = focused
            break
        }
        focused += 1usize
    }
    // (D1344) A tab being dragged: which, and which tab the pointer stands over.
    var lifted = documents.len
    var landing = documents.len
    var lift_shift: f32 = 0.0
    if mem.address_of(t.runtime) != 0usize {
        let (payload, has_payload) = widget.dragging(t.runtime)
        let (payload_group, payload_index, is_tab_payload) = tab_payload_of(payload)
        if has_payload && is_tab_payload && payload_group == options.group && payload_index < documents.len {
            lifted = payload_index
            let (rs, rs_error) = widget.state_of(t.runtime)
            let at = widget.pointer_position(t.runtime)
            lift_shift = at.x - widget.pointer_origin(t.runtime).x
            var look = 0usize
            while rs_error == ok && look < documents.len {
                let (look_id, look_count) = widget.find_by_key(rs, key + 1u64 + 2u64 * u64(look))
                if look_count == 1usize {
                    let (look_box, has_look_box) = widget.bounds_of(t.runtime, look_id)
                    if has_look_box && at.x >= look_box.x && at.x < look_box.x + look_box.width { landing = look }
                }
                look += 1usize
            }
        }
    }
    var i = 0usize
    while i < documents.len {
        let d = documents[i]
        let chosen = i == current
        let tab_key = key + 1u64 + 2u64 * u64(i)
        let close_key = key + 2u64 + 2u64 * u64(i)
        gestures[i] = TabGesture { runtime: t.runtime, focus: tab_key, index: i, pinned: d.pinned, pick: pick, move: move, group: options.group, transfer: options.transfer }
        closes[i] = TabClose { index: i, close: close }
        actions[i] = widget.Submit { ctx: mem.cast[*void](&closes[i]), invoke: tab_close_fire }
        let state = control.control_state(t, tab_key, true, chosen)
        var ink = muted
        var ground = control.with_alpha(muted, control.state_opacity(t, state))
        if chosen {
            ink = style.color(t.tokens, .OnSurface)
            ground = style.layer(style.color(t.tokens, .Background), ink, control.state_opacity(t, state))
            // macOS: the chosen tab is a raised pill, not a flat face on the strip.
            if t.tokens.profile == .CupertinoLike { ground = style.layer(style.hex_raw(looks_y86.tab_face(t.tokens.palette == .Dark)), ink, control.state_opacity(t, state)) }
        }
        var caption = control.text_options()
        caption.role = .BodyMedium
        caption.wrap = .None
        caption.ellipsis = "..."
        caption.max_lines = 1u32
        // (D1453) A preview tab's title asks for the theme's italic face.
        caption.italic = options.preview == i + 1usize
        let (title_node, title_node_error) = control.colored_text(a, 0u64, d.title, t, caption, ink)
        if title_node_error != ok { ret (zero, title_node_error) }
        let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
        if parts_error != ok { ret (zero, TooLarge) }
        parts[0usize] = title_node
        // (D1329) The file-type icon before the title (alone on a pinned tab) and
        // the read-only mark after it.
        let iconed = i < options.icons.len
        let locked = i < options.read_only.len && options.read_only[i]
        if iconed || locked {
            let (heads, heads_error) = mem.alloc[widget.Node](a, 3usize)
            if heads_error != ok { ret (zero, TooLarge) }
            var head_count = 0usize
            if iconed {
                let (file_icon, file_icon_error) = control.icon_square(a, ink, options.icons[i], control.if_else(touch, 24.0, 18.0))
                if file_icon_error != ok { ret (zero, file_icon_error) }
                heads[head_count] = file_icon
                head_count += 1usize
            }
            if !(iconed && d.pinned) {
                heads[head_count] = title_node
                head_count += 1usize
            }
            if locked {
                let (lock, lock_error) = control.icon_square(a, muted, .Visibility, 16.0)
                if lock_error != ok { ret (zero, lock_error) }
                heads[head_count] = lock
                head_count += 1usize
            }
            parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, style.defaults(), heads[0usize..head_count])
        }
        var part_count = 1usize
        if !d.pinned {
            // The close slot: the close glyph, or the unsaved dot at rest.
            let close_state = control.control_state(t, close_key, true, false)
            let showing = !d.dirty || state.hovered || state.focus_visible || close_state.hovered || close_state.focus_visible
            var slot_look = style.resolve(t.tokens, .Plain, close_state)
            slot_look.background = control.with_alpha(muted, control.state_opacity(t, close_state))
            slot_look.foreground = muted
            slot_look.border_width = 0.0
            slot_look.opacity = 1.0
            slot_look.radius = closer * 0.5
            slot_look.custom_padding = true
            slot_look.padding = (closer - cross) * 0.5
            slot_look.padding_y = (closer - cross) * 0.5
            slot_look.min_width = closer
            slot_look.min_height = closer
            var mark = widget.box(0u64, control.sized_style(cross, cross), zero)
            if showing {
                let (glyph, glyph_error) = control.icon_square(a, muted, .Cross, cross)
                if glyph_error != ok { ret (zero, glyph_error) }
                mark = glyph
            } else {
                let (dots, dots_error) = mem.alloc[widget.Node](a, 1usize)
                if dots_error != ok { ret (zero, TooLarge) }
                var dot = control.sized_style(8.0, 8.0)
                dot.radius = 4.0
                dot.background = paint.Brush { Solid: ink }
                dots[0usize] = widget.box(0u64, dot, zero)
                mark = widget.aligned(0u64, .Center, .Center, control.sized_style(cross, cross), dots[0usize..1usize])
            }
            let (close_name, close_name_error) = joined(a, "Close ", d.title)
            if close_name_error != ok { ret (zero, close_name_error) }
            let (closing, closing_error) = control.pressable(a, close_key, t, 3u8, close_name, slot_look, true, false, &actions[i], mark)
            if closing_error != ok { ret (zero, closing_error) }
            let (untabbed, untabbed_error) = untab_pressable(a, closing)
            if untabbed_error != ok { ret (zero, untabbed_error) }
            parts[1usize] = untabbed
            part_count = 2usize
        }
        var line_style = style.defaults()
        line_style.height = style.Length { Px: tab_height - 2.0 }
        line_style.min_width = style.Length { Px: least }
        let flat = style.Length { Px: 0.0 }
        line_style.padding = style.EdgeLengths { left: style.Length { Px: start }, top: flat, right: style.Length { Px: 4.0 }, bottom: flat }
        let (lined, lined_error) = mem.alloc[widget.Node](a, 2usize)
        if lined_error != ok { ret (zero, TooLarge) }
        var line = style.defaults()
        line.height = style.Length { Px: 2.0 }
        if chosen && active { line.background = paint.Brush { Solid: style.color(t.tokens, .Primary) } }
        lined[0usize] = widget.box(0u64, line, zero)
        lined[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .SpaceBetween, cross: .Center, gap: 8.0 }, line_style, parts[0usize..part_count])
        let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
        if body_error != ok { ret (zero, TooLarge) }
        body[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), lined[0usize..2usize])
        var tab_style = style.defaults()
        tab_style.background = paint.Brush { Solid: ground }
        // (D1344) The dragged tab lifted: `surface-container-highest` at elevation 2.
        if i == lifted {
            tab_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHighest) }
            tab_style.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 2.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[2usize]) }
        }
        tab_style.height = style.Length { Px: tab_height }
        tab_style.min_width = style.Length { Px: least }
        tab_style.max_width = style.Length { Px: most }
        let sm = t.tokens.radii.sm
        tab_style.corners = style.Corners { top_left: sm, top_right: sm, bottom_right: 0.0, bottom_left: 0.0 }
        if t.tokens.profile == .CupertinoLike { tab_style.corners = style.Corners { top_left: 8.0, top_right: 8.0, bottom_right: 8.0, bottom_left: 8.0 } }
        tab_style.overflow = .Clip
        let (region, region_error) = mem.alloc[widget.Node](a, 1usize)
        if region_error != ok { ret (zero, TooLarge) }
        control.focus_look(t)
        region[0usize] = widget.region(tab_key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&gestures[i]), invoke: tab_gesture }, gestures: 1u8 | 2u8 | 4u8 | 8u8, enabled: true, focusable: i == tab_stop }, tab_style, body[0usize..1usize])
        var named = d.title
        if d.dirty {
            let (dirty_name, dirty_error) = joined(a, d.title, ", unsaved changes")
            if dirty_error != ok { ret (zero, dirty_error) }
            named = dirty_name
        }
        if d.pinned {
            let (pinned_name, pinned_error) = joined(a, named, ", pinned")
            if pinned_error != ok { ret (zero, pinned_error) }
            named = pinned_name
        }
        if locked {
            let (locked_name, locked_error) = joined(a, named, ", read only")
            if locked_error != ok { ret (zero, locked_error) }
            named = locked_name
        }
        if options.preview == i + 1usize {
            let (preview_name, preview_error) = joined(a, named, ", preview")
            if preview_error != ok { ret (zero, preview_error) }
            named = preview_name
        }
        var sem: widget.Semantics = zero
        sem.role = 19u8
        sem.label = named
        sem.column = u32(i + 1usize)
        sem.column_count = u32(documents.len)
        sem.actions = accessibility.ACTION_PRESS
        if has_menu_cell {
            asks[i] = TabMenuAsk { runtime: t.runtime, cell: menu_cell, index: i }
            sem.actions = accessibility.ACTION_PRESS | accessibility.ACTION_SHOW_MENU
            sem.on_action = widget.Change[u32] { ctx: mem.cast[*void](&asks[i]), invoke: tab_menu_ask }
        }
        // the strip clips its tabs, so the Cupertino ring is drawn inside the pill
        if t.tokens.profile == .CupertinoLike { sem.focus_inset = 3.0 }
        if chosen { sem.states = accessibility.STATE_SELECTED }
        if d.dirty { sem.hint = "unsaved" }
        tabs[i] = widget.semantics(0u64, sem, style.defaults(), region[0usize..1usize])
        i += 1usize
    }
    // Left and Right pick the neighbours of the current tab, Home and End the
    // ends; Delete closes it.
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 7usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    let (move_shortcuts, move_shortcuts_error) = mem.alloc[widget.Shortcut](a, 2usize)
    if move_shortcuts_error != ok { ret (zero, TooLarge) }
    var bound = 0usize
    var move_bound = 0usize
    if current > 0usize && current < documents.len {
        picks[0usize] = TabPick { index: current - 1usize, pick: pick, runtime: t.runtime, focus: key + 1u64 + 2u64 * u64(current - 1usize) }
        shortcuts[bound] = widget.Shortcut { key: 37u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&picks[0usize]), invoke: tab_pick_fire } }
        picks[2usize] = TabPick { index: 0usize, pick: pick, runtime: t.runtime, focus: key + 1u64 }
        shortcuts[bound + 1usize] = widget.Shortcut { key: 36u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&picks[2usize]), invoke: tab_pick_fire } }
        bound += 2usize
    }
    if current + 1usize < documents.len {
        picks[1usize] = TabPick { index: current + 1usize, pick: pick, runtime: t.runtime, focus: key + 1u64 + 2u64 * u64(current + 1usize) }
        shortcuts[bound] = widget.Shortcut { key: 39u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&picks[1usize]), invoke: tab_pick_fire } }
        picks[3usize] = TabPick { index: documents.len - 1usize, pick: pick, runtime: t.runtime, focus: key + 1u64 + 2u64 * u64(documents.len - 1usize) }
        shortcuts[bound + 1usize] = widget.Shortcut { key: 35u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&picks[3usize]), invoke: tab_pick_fire } }
        bound += 2usize
    }
    if current < documents.len && !documents[current].pinned {
        shortcuts[bound] = widget.Shortcut { key: 46u32, modifiers: zero, action: actions[current] }
        bound += 1usize
    }
    if documents.len > 1usize && current < documents.len {
        var previous = documents.len - 1usize
        if current > 0usize { previous = current - 1usize }
        var next = 0usize
        if current + 1usize < documents.len { next = current + 1usize }
        picks[4usize] = TabPick { index: previous, pick: pick, runtime: t.runtime, focus: key + 1u64 + 2u64 * u64(previous) }
        picks[5usize] = TabPick { index: next, pick: pick, runtime: t.runtime, focus: key + 1u64 + 2u64 * u64(next) }
        var ctrl: input.Modifiers = zero
        ctrl.control = true
        shortcuts[bound] = widget.Shortcut { key: 33u32, modifiers: ctrl, action: widget.Submit { ctx: mem.cast[*void](&picks[4usize]), invoke: tab_pick_fire } }
        shortcuts[bound + 1usize] = widget.Shortcut { key: 34u32, modifiers: ctrl, action: widget.Submit { ctx: mem.cast[*void](&picks[5usize]), invoke: tab_pick_fire } }
        bound += 2usize
        ctrl.shift = true
        if current > 0usize {
            moves[0usize] = TabMove { move: move, from: current, to: current - 1usize, runtime: t.runtime, focus: key + 1u64 + 2u64 * u64(current - 1usize) }
            move_shortcuts[move_bound] = widget.Shortcut { key: 33u32, modifiers: ctrl, action: widget.Submit { ctx: mem.cast[*void](&moves[0usize]), invoke: tab_move_fire } }
            move_bound += 1usize
        }
        if current + 1usize < documents.len {
            moves[1usize] = TabMove { move: move, from: current, to: current + 1usize, runtime: t.runtime, focus: key + 1u64 + 2u64 * u64(current + 1usize) }
            move_shortcuts[move_bound] = widget.Shortcut { key: 34u32, modifiers: ctrl, action: widget.Submit { ctx: mem.cast[*void](&moves[1usize]), invoke: tab_move_fire } }
            move_bound += 1usize
        }
    }
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    var strip = style.defaults()
    strip.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
    strip.height = style.Length { Px: strip_height }
    let sides = style.Length { Px: 4.0 }
    let flat = style.Length { Px: 0.0 }
    strip.padding = style.EdgeLengths { left: sides, top: flat, right: sides, bottom: flat }
    // (D1344) The drop line, 2 by 28 `primary`, before the tab the pointer stands
    // over while another is dragged (keyed `key + 131`); the tabs part for it.
    var strip_tabs = tabs[0usize..documents.len]
    if lifted < documents.len {
        let (with_line, with_line_error) = mem.alloc[widget.Node](a, documents.len + 4usize)
        if with_line_error != ok { ret (zero, TooLarge) }
        var drop_line = control.sized_style(2.0, 28.0)
        drop_line.radius = 1.0
        drop_line.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
        var w = 0usize
        var r = 0usize
        while r < documents.len {
            if r == landing && landing != lifted {
                with_line[w] = widget.box(key + 131u64, drop_line, zero)
                w += 1usize
            }
            with_line[w] = tabs[r]
            w += 1usize
            r += 1usize
        }
        // (D1477) The ghost: the lifted tab's `surface-container-highest` at
        // elevation 2, its width last frame, its title, moved by the pointer's
        // travel over the strip.
        let lifted_key = key + 1u64 + 2u64 * u64(lifted)
        let (lifted_box, has_lifted_box) = control.keyed_bounds(t.runtime, lifted_key)
        if has_lifted_box {
            var ghost_look = control.sized_style(lifted_box.width, lifted_box.height)
            ghost_look.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHighest) }
            ghost_look.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 2.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[2usize]) }
            let sm = t.tokens.radii.sm
            ghost_look.corners = style.Corners { top_left: sm, top_right: sm, bottom_right: 0.0, bottom_left: 0.0 }
            var ghost_words = control.text_options()
            ghost_words.role = .BodyMedium
            ghost_words.wrap = .None
            let (ghost_title, ghost_title_error) = control.colored_text(a, 0u64, documents[lifted].title, t, ghost_words, style.color(t.tokens, .OnSurface))
            if ghost_title_error != ok { ret (zero, ghost_title_error) }
            let (ghost, ghost_error) = mem.alloc[widget.Node](a, 2usize)
            if ghost_error != ok { ret (zero, TooLarge) }
            ghost[0usize] = ghost_title
            ghost[1usize] = widget.aligned(0u64, .Center, .Center, ghost_look, ghost[0usize..1usize])
            with_line[w] = widget.overlay(key + 132u64, widget.Overlay { anchor: lifted_key, placement: .Below, offset: geometry.Point { x: lift_shift, y: 0.0 - lifted_box.height }, modal: false, dismiss: zero }, style.defaults(), ghost[1usize..2usize])
            w += 1usize
            // (D1479) The drop line over the ghost, on the line's own place.
            if landing < documents.len && landing != lifted {
                let (line_node, line_node_error) = mem.alloc[widget.Node](a, 1usize)
                if line_node_error != ok { ret (zero, TooLarge) }
                line_node[0usize] = widget.box(0u64, drop_line, zero)
                with_line[w] = widget.overlay(key + 133u64, widget.Overlay { anchor: key + 131u64, placement: .Below, offset: geometry.Point { x: 0.0, y: 0.0 - 28.0 }, modal: false, dismiss: zero }, style.defaults(), line_node[0usize..1usize])
                w += 1usize
            }
        }
        strip_tabs = with_line[0usize..w]
    }
    row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .End, gap: 2.0 }, strip, strip_tabs)
    // (D1336) Past its width the strip scrolls, and ends in Show all open files.
    var all_menu: widget.Node = zero
    var has_all_menu = false
    if options.width > 0.0 {
        let (overflow, overflow_error) = mem.alloc[widget.Node](a, 4usize)
        let (all_picks, all_picks_error) = mem.alloc[TabPick](a, documents.len)
        let (all_items, all_items_error) = mem.alloc[overlay.MenuItem](a, documents.len)
        let (all_presses, all_presses_error) = mem.alloc[widget.Submit](a, 1usize)
        if overflow_error != ok || all_picks_error != ok || all_items_error != ok || all_presses_error != ok { ret (zero, TooLarge) }
        all_presses[0usize] = options.toggle_all
        let strip_key = key + 1048576u64
        var focused_tab: widget.Key = 0u64
        var has_focused_tab = false
        if current < documents.len {
            focused_tab = key + 1u64 + 2u64 * u64(current)
            has_focused_tab = true
        }
        let offset = control.tab_strip_offset(t.runtime, strip_key, focused_tab, has_focused_tab, 0.0)
        var view = style.defaults()
        view.width = style.Length { Px: control.max_zero(options.width - 36.0) }
        view.overflow = .Clip
        view.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
        overflow[3usize] = row[0usize]
        overflow[0usize] = widget.scroll(strip_key, widget.Scroll { axis: .Horizontal, offset: offset, overscroll: .Clamp, momentum: true, scrollbar: false, thumb: paint.rgba(0.0, 0.0, 0.0, 0.0), change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: zero }, view, overflow[3usize..4usize])
        var states = 0u32
        if options.all_open { states = accessibility.STATE_EXPANDED }
        let (all_button, all_button_error) = control.glyph_action(a, key + 128u64, t, .ChevronDown, "Show all open files", &all_presses[0usize], 32.0, 18.0, muted, true, states, accessibility.ACTION_SHOW_MENU, key + 129u64)
        if all_button_error != ok { ret (zero, all_button_error) }
        overflow[1usize] = all_button
        var ended = style.defaults()
        ended.width = style.Length { Px: options.width }
        ended.height = style.Length { Px: strip_height }
        ended.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
        row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .SpaceBetween, cross: .Center, gap: 4.0 }, ended, overflow[0usize..2usize])
        if options.all_open {
            var d_at = 0usize
            while d_at < documents.len {
                all_picks[d_at] = TabPick { index: d_at, pick: pick, runtime: t.runtime, focus: key + 1u64 + 2u64 * u64(d_at) }
                all_items[d_at] = overlay.MenuItem { label: documents[d_at].title, action: widget.Submit { ctx: mem.cast[*void](&all_picks[d_at]), invoke: tab_pick_fire }, enabled: true }
                d_at += 1usize
            }
            let (menu_node, menu_error) = overlay.menu(a, key + 129u64, t, key + 128u64, "Open files", all_items[0usize..documents.len], true, &all_presses[0usize])
            if menu_error != ok { ret (zero, menu_error) }
            all_menu = menu_node
            has_all_menu = true
        }
    }
    let (moving, moving_error) = mem.alloc[widget.Node](a, 1usize)
    if moving_error != ok { ret (zero, TooLarge) }
    moving[0usize] = row[0usize]
    if move_bound > 0usize {
        moving[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: move_shortcuts[0usize..move_bound], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), row[0usize..1usize])
    }
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..bound], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), moving[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 20u8
    sem.label = label
    sem.column_count = u32(documents.len)
    var strip_node = widget.semantics(key, sem, style.defaults(), scoped[0usize..1usize])
    if has_all_menu {
        let (with_menu, with_menu_error) = mem.alloc[widget.Node](a, 2usize)
        if with_menu_error != ok { ret (zero, TooLarge) }
        with_menu[0usize] = strip_node
        with_menu[1usize] = all_menu
        strip_node = widget.box(0u64, style.defaults(), with_menu[0usize..2usize])
    }
    // (D1233) The open tab menu stands beside the strip.
    if has_menu_cell && menu_cell.open && menu_cell.index < documents.len {
        let (menu, menu_error) = tab_menu(a, key + 130u64, t, documents, menu_cell.index, menu_cell, close, options.more, options.more_pick)
        if menu_error != ok { ret (zero, menu_error) }
        let (both, both_error) = mem.alloc[widget.Node](a, 2usize)
        if both_error != ok { ret (zero, TooLarge) }
        both[0usize] = strip_node
        both[1usize] = menu
        ret (widget.box(0u64, style.defaults(), both[0usize..2usize]), ok)
    }
    ret (strip_node, ok)
}

// A dock panel: the docked panel of D966 below, unfocused.
fn dock_panel(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, close: *const widget.Submit) -> (widget.Node, err) {
    let (made, made_error) = dock_panel_of(a, key, t, title, content, close, dock_panel_options())
    ret (made, made_error)
}

// A dock panel's state (D967): focus inside it, floating rather than docked,
// maximised, busy, the empty-state sentence (set: shown in place of the
// content), the tab group sharing its slot (the panels' names, their count badges
// -- empty or one each --, the current one and a pick each), and the Maximise and
// Dock actions (none: no button).
// (D1297) `move` hears a floating panel's header dragged: each move's distance.
// (D1346) `drag_payload`, when set, lets a docked panel's header drag it away as
// a drag carrying the payload (the dock layout's panel moves).
type DockPanelOptions = struct { focused: bool, floating: bool, maximised: bool, busy: bool, empty: str, tabs: []const str, counts: []const str, current: usize, picks: []const widget.Submit, maximise: *const widget.Submit, dock: *const widget.Submit, move: widget.Change[geometry.Point], drag_payload: u64 }

fn dock_panel_options() -> DockPanelOptions {
    var out: DockPanelOptions = zero
    ret out
}

// (D1297) A panel header's gestures: a double press maximises, a drag moves.
type DockHeader = struct { maximise: *const widget.Submit, move: widget.Change[geometry.Point], runtime: *widget.Runtime, payload: u64 }

fn dock_header_gesture(ctx: *void, g: widget.Gesture) -> err {
    let h = mem.cast[*DockHeader](ctx)
    switch g {
    case .DoubleTap as at:
        if mem.address_of(h.maximise) == 0usize { ret ok }
        ret widget.fire_submit(*h.maximise)
    case .DragStart as at:
        // (D1346) A docked panel's header starts the panel's move.
        if h.payload != 0u64 && mem.address_of(h.runtime) != 0usize { ret widget.begin_drag(h.runtime, h.payload) }
        ret ok
    case .DragMove as d:
        ret widget.fire_change[geometry.Point](h.move, d.delta)
    default:
        ret ok
    }
}

// A panel tab (D967): `label-medium`, 12 each side, 32 tall under the
// `on-surface` state layer; the current one `on-surface` over a 2px `primary`
// line as wide as its label, the others `on-surface-variant`; a count badge on
// `secondary-container` after the label.
fn panel_tab(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, count: str, chosen: bool, pick: *const widget.Submit) -> (widget.Node, err) {
    let state = control.control_state(t, key, true, chosen)
    var ink = style.color(t.tokens, .OnSurfaceVariant)
    if chosen { ink = style.color(t.tokens, .OnSurface) }
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = style.layer(paint.rgba(0.0, 0.0, 0.0, 0.0), style.color(t.tokens, .OnSurface), control.state_opacity(t, state))
    look.foreground = ink
    look.border_width = 0.0
    look.opacity = 1.0
    look.radius = 0.0
    look.custom_padding = true
    look.padding = 12.0
    look.padding_y = 0.0
    look.min_height = t.tokens.sizes.control_sm
    look.min_width = 24.0
    var caption = control.text_options()
    caption.role = .LabelMedium
    caption.wrap = .None
    let (words, words_error) = control.colored_text(a, 0u64, label, t, caption, ink)
    if words_error != ok { ret (zero, words_error) }
    let (bits, bits_error) = mem.alloc[widget.Node](a, 4usize)
    if bits_error != ok { ret (zero, TooLarge) }
    bits[0usize] = words
    var used = 1usize
    if count.len != 0usize {
        var small = control.text_options()
        small.role = .LabelSmall
        small.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, count, t, small, style.color(t.tokens, .OnSecondaryContainer))
        if said_error != ok { ret (zero, said_error) }
        bits[3usize] = said
        var pill = style.defaults()
        pill.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) }
        pill.radius = 8.0
        pill.min_width = style.Length { Px: 16.0 }
        pill.min_height = style.Length { Px: 16.0 }
        pill.padding = style.EdgeLengths { left: style.Length { Px: 4.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 4.0 }, bottom: style.Length { Px: 0.0 } }
        bits[1usize] = widget.box(0u64, pill, bits[3usize..4usize])
        used = 2usize
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 3usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), bits[0usize..used])
    var line = style.defaults()
    line.height = style.Length { Px: 2.0 }
    if chosen { line.background = paint.Brush { Solid: style.color(t.tokens, .Primary) } }
    column[1usize] = widget.box(0u64, line, zero)
    var stacked = style.defaults()
    stacked.height = style.Length { Px: t.tokens.sizes.control_sm }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .End, cross: .Stretch, gap: 7.0 }, stacked, column[0usize..2usize])
    let (made, made_error) = control.pressable_states(a, key, t, 19u8, label, look, true, chosen, 0u32, 0u32, 0u64, pick, content)
    ret (made, made_error)
}

// v2 (D966, D967, docs/ux/components/DockPanel): docked, `surface-container-low`,
// square, no border and no padding (sashes separate panels), at least 160 wide,
// under a 32 header, 12 at the start and 4 at the end: the title in
// `label-medium` `on-surface-variant` (`on-surface` while `focused`, with a 2px
// `primary` line inside the header's top edge) -- or, as a tab group, the panel
// tabs (keyed `key + 4 + index`, Left and Right picking the neighbours) -- then
// the header actions, 32 round buttons with 18 drawn icons and no gap: Maximise
// (keyed `key + 2`; "Restore panel" with `chevron-down` while maximised), Ctrl+M,
// and Close (keyed `key + 1`), named "Close <title> panel". Floating, the panel is
// `surface-container`, `radius-md`, `elevation-3`, at least 240 x 160, its
// header 40 with a drag handle leading and a Dock button (`key + 3`, `dock-left`)
// before Maximise, the title `on-surface` and no focus line. Double-clicking the
// header fires that same Maximise action. Busy, a 2px
// `primary` bar sweeps under the header (centred and pulsing with reduced motion);
// with an empty sentence the body is that sentence in `body-small`
// `on-surface-variant`, 12 in and 8 down. A region in the tree named by the title,
// busy while busy.
// (D1297) A floating panel's header drags it through `move`.
// ponytail: no snap to the window's edges while it moves.
fn dock_panel_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, content: widget.Node, close: *const widget.Submit, options: DockPanelOptions) -> (widget.Node, err) {
    let floating = options.floating
    let focused = options.focused || widget.focus_within(t.runtime, key)
    var h = t.tokens.sizes.control_sm
    if floating { h = t.tokens.sizes.control_md }
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    var ink = muted
    if focused || floating { ink = style.color(t.tokens, .OnSurface) }
    let (head, head_error) = mem.alloc[widget.Node](a, 6usize)
    if head_error != ok { ret (zero, TooLarge) }
    var used = 0usize
    if floating {
        let (handle, handle_error) = control.icon_square(a, muted, .DragHandle, t.tokens.sizes.icon_sm)
        if handle_error != ok { ret (zero, handle_error) }
        head[used] = handle
        used += 1usize
    }
    if options.tabs.len != 0usize {
        if options.picks.len != options.tabs.len { ret (zero, TooLarge) }
        let (tabbed, tabbed_error) = mem.alloc[widget.Node](a, options.tabs.len)
        if tabbed_error != ok { ret (zero, TooLarge) }
        var i = 0usize
        while i < options.tabs.len {
            var count: str = ""
            if options.counts.len == options.tabs.len { count = options.counts[i] }
            let (tab, tab_error) = panel_tab(a, key + 4u64 + u64(i), t, options.tabs[i], count, i == options.current, &options.picks[i])
            if tab_error != ok { ret (zero, tab_error) }
            tabbed[i] = tab
            i += 1usize
        }
        let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 2usize)
        if shortcuts_error != ok { ret (zero, TooLarge) }
        var bound = 0usize
        if options.current > 0usize && options.current < options.tabs.len {
            shortcuts[bound] = widget.Shortcut { key: 37u32, modifiers: zero, action: options.picks[options.current - 1usize] }
            bound += 1usize
        }
        if options.current + 1usize < options.tabs.len {
            shortcuts[bound] = widget.Shortcut { key: 39u32, modifiers: zero, action: options.picks[options.current + 1usize] }
            bound += 1usize
        }
        let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
        if row_error != ok { ret (zero, TooLarge) }
        row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), tabbed[0usize..options.tabs.len])
        var strip: widget.Semantics = zero
        strip.role = 20u8
        strip.label = title
        strip.column_count = u32(options.tabs.len)
        let (listed, listed_error) = mem.alloc[widget.Node](a, 1usize)
        if listed_error != ok { ret (zero, TooLarge) }
        listed[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..bound], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), row[0usize..1usize])
        head[used] = widget.semantics(0u64, strip, style.defaults(), listed[0usize..1usize])
    } else {
        var caption = control.text_options()
        caption.role = .LabelMedium
        caption.wrap = .None
        let (title_node, title_error) = control.colored_text(a, 0u64, title, t, caption, ink)
        if title_error != ok { ret (zero, title_error) }
        head[used] = title_node
    }
    used += 1usize
    head[used] = widget.spacer(0u64, 1.0)
    used += 1usize
    if floating && mem.address_of(options.dock) != 0usize {
        let (docker, docker_error) = control.glyph_button(a, key + 3u64, t, .DockLeft, "Dock panel", options.dock, 32.0, t.tokens.sizes.icon_sm)
        if docker_error != ok { ret (zero, docker_error) }
        head[used] = docker
        used += 1usize
    }
    if mem.address_of(options.maximise) != 0usize {
        var kind: control.GlyphKind = .Maximize
        var said: str = "Maximise panel"
        if options.maximised {
            kind = .ChevronDown
            said = "Restore panel"
        }
        let (bigger, bigger_error) = control.glyph_button(a, key + 2u64, t, kind, said, options.maximise, 32.0, t.tokens.sizes.icon_sm)
        if bigger_error != ok { ret (zero, bigger_error) }
        head[used] = bigger
        used += 1usize
    }
    let (named, named_error) = mem.alloc[u8](a, title.len + 12usize)
    if named_error != ok { ret (zero, TooLarge) }
    var n = control.copy_text(named, "Close ")
    n += control.copy_text(named[n..named.len], title)
    n += control.copy_text(named[n..named.len], " panel")
    let (closer, closer_error) = control.glyph_button(a, key + 1u64, t, .Cross, named[0usize..n], close, 32.0, t.tokens.sizes.icon_sm)
    if closer_error != ok { ret (zero, closer_error) }
    head[used] = closer
    used += 1usize
    var bar = style.defaults()
    bar.width = style.Length { Percent: 100.0 }
    bar.height = style.Length { Px: h }
    bar.padding = style.EdgeLengths { left: style.Length { Px: 12.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 4.0 }, bottom: style.Length { Px: 0.0 } }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 6usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[3usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bar, head[0usize..used])
    parts[0usize] = parts[3usize]
    if !floating {
        // Keep the line layer in the tree at rest so gaining focus does not
        // replace the header subtree (and retire the focused child).
        var line = style.defaults()
        line.width = style.Length { Percent: 100.0 }
        line.height = style.Length { Px: 2.0 }
        if focused { line.background = paint.Brush { Solid: style.color(t.tokens, .Primary) } }
        parts[4usize] = widget.positioned(0u64, 0.0, 0.0, line, zero)
        var header = style.defaults()
        header.width = style.Length { Percent: 100.0 }
        header.height = style.Length { Px: h }
        parts[0usize] = widget.stack(0u64, header, parts[3usize..5usize])
    }
    let moving = floating && widget.change_set[geometry.Point](options.move.invoke)
    let tearing = !floating && options.drag_payload != 0u64
    if mem.address_of(options.maximise) != 0usize || moving || tearing {
        let (header_child, header_child_error) = mem.alloc[widget.Node](a, 1usize)
        if header_child_error != ok { ret (zero, TooLarge) }
        header_child[0usize] = parts[0usize]
        let (headers, headers_error) = mem.alloc[DockHeader](a, 1usize)
        if headers_error != ok { ret (zero, TooLarge) }
        headers[0usize] = DockHeader { maximise: options.maximise, move: options.move, runtime: t.runtime, payload: options.drag_payload }
        let gesture = widget.GestureAction { ctx: mem.cast[*void](&headers[0usize]), invoke: dock_header_gesture }
        // (D1297) A floating panel's header drags it (keyed `key + 4096`).
        var gestures = 1u8
        var header_key = 0u64
        if moving || tearing {
            gestures = 1u8 | widget.GESTURE_DRAG
            header_key = key + 4096u64
        }
        parts[0usize] = widget.region(header_key, widget.Region { gesture: gesture, gestures: gestures, enabled: true, focusable: false }, style.defaults(), header_child[0usize..1usize])
    }
    var count = 1usize
    if options.busy {
        // A 40% `primary` segment sweeps across the clear track; reduced motion
        // keeps it centred and pulses its opacity.
        let (segments, segments_error) = mem.alloc[widget.Node](a, 3usize)
        if segments_error != ok { ret (zero, TooLarge) }
        let turn = animation.cycle(t.runtime, time.seconds(2i64))
        var before = 3.0 * turn
        var after = 3.0 * (1.0 - turn)
        var alpha: f32 = 1.0
        if t.tokens.motion.reduced {
            before = 1.5
            after = 1.5
            alpha = 0.38 + 0.62 * animation.triangle(turn)
        }
        var busy_bar = style.defaults()
        busy_bar.width = style.Length { Flex: 2.0 }
        busy_bar.height = style.Length { Px: 2.0 }
        busy_bar.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
        busy_bar.opacity = alpha
        segments[0usize] = widget.spacer(0u64, before)
        segments[1usize] = widget.box(key + 64u64, busy_bar, zero)
        segments[2usize] = widget.spacer(0u64, after)
        var track = style.defaults()
        track.height = style.Length { Px: 2.0 }
        parts[count] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, track, segments[0usize..3usize])
        count += 1usize
    }
    parts[count] = content
    if options.empty.len != 0usize {
        var said = control.text_options()
        said.role = .BodySmall
        let (sentence, sentence_error) = control.colored_text(a, 0u64, options.empty, t, said, muted)
        if sentence_error != ok { ret (zero, sentence_error) }
        parts[5usize] = sentence
        parts[count] = widget.padded(0u64, 12.0, 8.0, 12.0, 0.0, style.defaults(), parts[5usize..6usize])
    }
    count += 1usize
    var panel = style.defaults()
    panel.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
    panel.width = style.Length { Percent: 100.0 }
    panel.height = style.Length { Percent: 100.0 }
    panel.min_width = style.Length { Px: 160.0 }
    panel.overflow = .Clip
    if floating {
        panel.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
        panel.radius = t.tokens.radii.md
        panel.min_width = style.Length { Px: 240.0 }
        panel.min_height = style.Length { Px: 160.0 }
        panel.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 6.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[3usize]) }
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, panel, parts[0usize..count])
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 1usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    var shortcut_count = 0usize
    if mem.address_of(options.maximise) != 0usize {
        var held: input.Modifiers = zero
        held.control = true
        shortcuts[0usize] = widget.Shortcut { key: 77u32, modifiers: held, action: *options.maximise }
        shortcut_count = 1usize
    }
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..shortcut_count], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), column[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = accessibility.ROLE_REGION
    sem.label = title
    if options.busy { sem.states = accessibility.STATE_BUSY }
    ret (widget.semantics(key, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

// v2 (D967, docs/ux/components/DockPanel, stacked): several tools in one side
// slot on `surface-container-low`, each under a 32 header (keyed
// `key + 1 + 2 * index`, 12 at the start) of a `chevron-down` (`chevron-right`
// collapsed) 18 in `on-surface-variant` and the title in `label-medium`
// `on-surface-variant`, under the `on-surface` state layer, firing its toggle
// and controlling its body (`key + 2 + 2 * index`); the open bodies share the
// height left, 1px `outline-variant` lines between sections. A group in the tree
// named `label`; each open body is a region labelled by its header.
fn dock_stack(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, titles: []const str, contents: []const widget.Node, open: []const bool, toggles: []const widget.Submit) -> (widget.Node, err) {
    let n = titles.len
    if contents.len != n || open.len != n || toggles.len != n { ret (zero, TooLarge) }
    let (items, items_error) = mem.alloc[widget.Node](a, 3usize * n)
    if items_error != ok { ret (zero, TooLarge) }
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    var count = 0usize
    var i = 0usize
    while i < n {
        let header_key = key + 1u64 + 2u64 * u64(i)
        if i > 0usize {
            var line = style.defaults()
            line.height = style.Length { Px: t.tokens.sizes.divider }
            line.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
            items[count] = widget.box(0u64, line, zero)
            count += 1usize
        }
        let state = control.control_state(t, header_key, true, false)
        var look = style.resolve(t.tokens, .Plain, state)
        look.background = style.layer(paint.rgba(0.0, 0.0, 0.0, 0.0), style.color(t.tokens, .OnSurface), control.state_opacity(t, state))
        look.foreground = muted
        look.border_width = 0.0
        look.opacity = 1.0
        look.radius = 0.0
        look.custom_padding = true
        look.padding = 4.0
        look.padding_start = 12.0
        look.padding_y = (t.tokens.sizes.control_sm - t.tokens.sizes.icon_sm) * 0.5
        look.min_height = t.tokens.sizes.control_sm
        look.min_width = 1.0
        var kind: control.GlyphKind = .ChevronRight
        if open[i] { kind = .ChevronDown }
        let (bits, bits_error) = mem.alloc[widget.Node](a, 2usize)
        if bits_error != ok { ret (zero, TooLarge) }
        let (chevron, chevron_error) = control.icon_square(a, muted, kind, t.tokens.sizes.icon_sm)
        if chevron_error != ok { ret (zero, chevron_error) }
        bits[0usize] = chevron
        var caption = control.text_options()
        caption.role = .LabelMedium
        caption.wrap = .None
        let (words, words_error) = control.colored_text(a, 0u64, titles[i], t, caption, muted)
        if words_error != ok { ret (zero, words_error) }
        bits[1usize] = words
        let row = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), bits[0usize..2usize])
        var states = 0u32
        var actions = accessibility.ACTION_EXPAND
        if open[i] {
            states = accessibility.STATE_EXPANDED
            actions = accessibility.ACTION_COLLAPSE
        }
        let (header, header_error) = control.pressable_states_fill(a, header_key, t, 3u8, titles[i], look, true, false, states, actions, header_key + 1u64, &toggles[i], true, row)
        if header_error != ok { ret (zero, header_error) }
        items[count] = header
        count += 1usize
        if open[i] {
            let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
            if body_error != ok { ret (zero, TooLarge) }
            body[0usize] = contents[i]
            var sem: widget.Semantics = zero
            sem.role = accessibility.ROLE_REGION
            sem.labelled_by = header_key
            var share = style.defaults()
            share.height = style.Length { Flex: 1.0 }
            share.overflow = .Clip
            items[count] = widget.semantics(header_key + 1u64, sem, share, body[0usize..1usize])
            count += 1usize
        }
        i += 1usize
    }
    var panel = style.defaults()
    panel.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
    panel.width = style.Length { Percent: 100.0 }
    panel.height = style.Length { Percent: 100.0 }
    panel.overflow = .Clip
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, panel, items[0usize..count])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    ret (widget.semantics(key, sem, style.defaults(), column[0usize..1usize]), ok)
}

// The sizes of a dock layout's side panels, the caller's value.
type DockSizes = struct { left: f32, right: f32, bottom: f32 }

// One sash's move turned into the whole sizes value: the left sash sizes the
// left panel, the middle's sizes the middle (the right is what remains of
// `extent`, the width), the bottom's sizes the centre (the bottom is what remains
// of `extent`, the height).
type DockMove = struct { side: u8, sizes: DockSizes, extent: f32, handle: f32, change: widget.Change[DockSizes] }

fn dock_move_fire(ctx: *void, moved: f32) -> err {
    let m = mem.cast[*DockMove](ctx)
    var next = m.sizes
    if m.side == 0u8 { next.left = moved }
    if m.side == 1u8 {
        next.right = m.extent - m.sizes.left - moved - 2.0 * m.handle
        if next.right < 0.0 { next.right = 0.0 }
    }
    if m.side == 2u8 {
        next.bottom = m.extent - moved - m.handle
        if next.bottom < 0.0 { next.bottom = 0.0 }
    }
    // (D968) The middle's sash with no left slot's width in `extent`.
    if m.side == 3u8 {
        next.right = m.extent - moved - m.handle
        if next.right < 0.0 { next.right = 0.0 }
    }
    ret widget.fire_change[DockSizes](m.change, next)
}

// A dock layout: `left` and `right` panels beside a middle of `centre` over
// `bottom`, `width` by `height`, the panels sized by `sizes` (the caller's) and
// resized by sashes -- the left panel's (keyed `key + 1`, its content `key + 2`,
// its sash `key + 3`), the middle's (`key + 4`, whose move sizes the right panel
// by what remains) and the bottom's inside the middle (`key + 7`); every move
// reaches `change` with the whole sizes. A group in the tree.
// v2 (D966, docs/ux/components/DockLayout): the sashes are 8 hit strips around a
// 1px `outline-variant` line that turns a 4px `primary` bar on hover and drag,
// each a slider named "Resize left panel", "Resize right panel" or "Resize
// bottom panel"; the sides keep at least 160, the bottom 96 (a 32 header and
// 64), and the centre 320 x 160; the centre stands on `surface`.
// ponytail: fixed left/centre/right/bottom slots; the activity strip, panel
// moving (ghost, dock guide, drop preview, tear-off), collapse, maximise, reset
// and persistence need a panel-to-slot model.
fn dock_layout(a: *mem.Arena, key: widget.Key, t: *const control.Theme, left: widget.Node, centre: widget.Node, right: widget.Node, bottom: widget.Node, sizes: DockSizes, change: widget.Change[DockSizes], width: f32, height: f32) -> (widget.Node, err) {
    var handle: f32 = 8.0
    if t.tokens.metrics.control_height > t.tokens.sizes.control_sm { handle = 24.0 }
    let side_min: f32 = 160.0
    let bottom_min = t.tokens.sizes.control_sm + 64.0
    let (moves, moves_error) = mem.alloc[DockMove](a, 3usize)
    if moves_error != ok { ret (zero, TooLarge) }
    moves[0usize] = DockMove { side: 0u8, sizes: sizes, extent: width, handle: handle, change: change }
    moves[1usize] = DockMove { side: 1u8, sizes: sizes, extent: width, handle: handle, change: change }
    moves[2usize] = DockMove { side: 2u8, sizes: sizes, extent: height, handle: handle, change: change }
    // The middle: the centre over the bottom panel, the centre's height the rest.
    var middle_height = height - sizes.bottom - handle
    if middle_height < 0.0 { middle_height = 0.0 }
    let (centred, centred_error) = mem.alloc[widget.Node](a, 1usize)
    if centred_error != ok { ret (zero, TooLarge) }
    centred[0usize] = centre
    var centre_style = style.defaults()
    centre_style.width = style.Length { Percent: 100.0 }
    centre_style.height = style.Length { Px: middle_height }
    centre_style.overflow = .Clip
    centre_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    let (stack, stack_error) = mem.alloc[widget.Node](a, 2usize)
    if stack_error != ok { ret (zero, TooLarge) }
    stack[0usize] = widget.box(0u64, centre_style, centred[0usize..1usize])
    // The bottom panel's sash sits above it: the centre is the resizable pane,
    // its size the centre's height, so a drag reports the bottom by what remains.
    let (bottom_boxed, bottom_boxed_error) = mem.alloc[widget.Node](a, 1usize)
    if bottom_boxed_error != ok { ret (zero, TooLarge) }
    bottom_boxed[0usize] = bottom
    var bottom_style = style.defaults()
    bottom_style.width = style.Length { Percent: 100.0 }
    bottom_style.height = style.Length { Px: sizes.bottom }
    bottom_style.overflow = .Clip
    stack[1usize] = widget.box(0u64, bottom_style, bottom_boxed[0usize..1usize])
    let (middle_pane, middle_pane_error) = control.pane_with_reserve(a, key + 7u64, t, "Resize bottom panel", .Vertical, middle_height, 160.0, height - bottom_min - handle, 0u64, 0.0, widget.Change[f32] { ctx: mem.cast[*void](&moves[2usize]), invoke: dock_move_fire }, stack[0usize], true)
    if middle_pane_error != ok { ret (zero, middle_pane_error) }
    let (middle_parts, middle_parts_error) = mem.alloc[widget.Node](a, 2usize)
    if middle_parts_error != ok { ret (zero, TooLarge) }
    middle_parts[0usize] = middle_pane
    middle_parts[1usize] = stack[1usize]
    var middle_style = style.defaults()
    middle_style.width = style.Length { Percent: 100.0 }
    middle_style.height = style.Length { Px: height }
    let middle = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, middle_style, middle_parts[0usize..2usize])
    // The row: the left panel, the middle (whose sash sizes the right), the right.
    var middle_width = width - sizes.left - sizes.right - 2.0 * handle
    if middle_width < 0.0 { middle_width = 0.0 }
    let (left_pane, left_error) = control.pane_with_reserve(a, key + 1u64, t, "Resize left panel", .Horizontal, sizes.left, side_min, width - sizes.right - 320.0 - 2.0 * handle, 0u64, 0.0, widget.Change[f32] { ctx: mem.cast[*void](&moves[0usize]), invoke: dock_move_fire }, left, true)
    if left_error != ok { ret (zero, left_error) }
    let (middle_sized, middle_sized_error) = control.pane_with_reserve(a, key + 4u64, t, "Resize right panel", .Horizontal, middle_width, 320.0, width - sizes.left - side_min - 2.0 * handle, 0u64, 0.0, widget.Change[f32] { ctx: mem.cast[*void](&moves[1usize]), invoke: dock_move_fire }, middle, true)
    if middle_sized_error != ok { ret (zero, middle_sized_error) }
    let (righted, righted_error) = mem.alloc[widget.Node](a, 1usize)
    if righted_error != ok { ret (zero, TooLarge) }
    righted[0usize] = right
    // Sized, not a flex share: a panel's 100% would ask for the whole row (D968).
    var right_style = style.defaults()
    right_style.width = style.Length { Px: max_f(width - sizes.left - middle_width - 2.0 * handle, 0.0) }
    right_style.height = style.Length { Percent: 100.0 }
    right_style.overflow = .Clip
    let (row, row_error) = mem.alloc[widget.Node](a, 3usize)
    if row_error != ok { ret (zero, TooLarge) }
    row[0usize] = left_pane
    row[1usize] = middle_sized
    row[2usize] = widget.box(0u64, right_style, righted[0usize..1usize])
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, control.sized_style(width, height), row[0usize..3usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    ret (widget.semantics(key, sem, style.defaults(), body[0usize..1usize]), ok)
}

// ------------------------------------------------- the dock layout's slot model (D968)

// Where a panel stands: a side slot, the bottom slot, floating over the layout,
// or closed.
type DockSlot = enum u8 { Left, Right, Bottom, Floating, Hidden }

// A panel's place in a dock layout, the caller's: its name and activity-strip
// mark, the slot it is in and the slot it docks back to, and, floating, its
// rectangle over the layout.
type DockPlacement = struct { name: str, icon: control.GlyphKind, slot: DockSlot, home: DockSlot, x: f32, y: f32, width: f32, height: f32 }

// The layout's own state, the caller's: the slot sizes, the panel each side slot
// shows (`current[0]` left, `[1]` right, `[2]` bottom), which slots are
// collapsed, and what is maximised (0 nothing, 1 left, 2 right, 3 bottom, 4 the
// centre). A plain value, so the caller can save and restore it.
type DockModel = struct { sizes: DockSizes, current: [3]usize, collapsed: [3]bool, maximised: u8 }

// What a press or a drag in the layout asks of the model.
// (D1298) `Drag` moves a floating panel by `offset`.
type DockEventKind = enum u8 { Resize, Pick, Toggle, Close, Maximise, Dock, Move, Drag }
type DockEvent = struct { kind: DockEventKind, panel: usize, slot: DockSlot, sizes: DockSizes, offset: geometry.Point }

type DockFire = struct { event: DockEvent, change: widget.Change[DockEvent] }

fn dock_fire(ctx: *void) -> err {
    let f = mem.cast[*DockFire](ctx)
    ret widget.fire_change[DockEvent](f.change, f.event)
}

type DockFocus = struct { runtime: *widget.Runtime, backward: bool, centre: bool }

fn dock_focus_fire(ctx: *void) -> err {
    let f = mem.cast[*DockFocus](ctx)
    var roles: [3]u8 = zero
    roles[0usize] = accessibility.ROLE_MAIN
    if !f.centre {
        roles[1usize] = accessibility.ROLE_REGION
        roles[2usize] = accessibility.ROLE_SEPARATOR
    }
    ret widget.focus_semantics(f.runtime, roles[..], f.backward)
}

type DockResize = struct { change: widget.Change[DockEvent] }

fn dock_resize_fire(ctx: *void, sizes: DockSizes) -> err {
    let r = mem.cast[*DockResize](ctx)
    ret widget.fire_change[DockEvent](r.change, DockEvent { kind: .Resize, panel: 0usize, slot: .Left, sizes: sizes, offset: zero })
}

fn slot_index(slot: DockSlot) -> usize {
    if slot == .Right { ret 1usize }
    if slot == .Bottom { ret 2usize }
    ret 0usize
}

fn side_slot(slot: DockSlot) -> bool {
    ret slot == .Left || slot == .Right || slot == .Bottom
}

// The panel a slot shows: its current one while it stands there, else the first
// that does (`placements.len` for none).
fn slot_panel(model: DockModel, placements: []const DockPlacement, slot: DockSlot) -> usize {
    let wanted = model.current[slot_index(slot)]
    if wanted < placements.len && placements[wanted].slot == slot { ret wanted }
    var i = 0usize
    while i < placements.len {
        if placements[i].slot == slot { ret i }
        i += 1usize
    }
    ret placements.len
}

// An event applied to the caller's model and placements: a resize takes the new
// sizes; a pick shows a panel in its slot; a toggle (an activity-strip button)
// collapses the slot showing that panel, or shows it (reopening a closed one in
// its home slot); a close hides a panel; a maximise maximises its slot or
// restores it (panel `placements.len`: the centre); a dock returns a floating
// panel to its home slot; a move puts a panel in `slot` (a side slot becomes its
// home) -- the caller drives moves and tear-offs through this, and sets a
// floating panel's rectangle itself.
fn dock_apply(model: *DockModel, placements: []DockPlacement, e: DockEvent) {
    if e.kind == .Resize {
        model.sizes = e.sizes
        ret
    }
    if e.kind == .Maximise {
        var wanted_slot = 4u8
        if e.panel < placements.len { wanted_slot = u8(slot_index(placements[e.panel].slot)) + 1u8 }
        if model.maximised == wanted_slot {
            model.maximised = 0u8
        } else {
            model.maximised = wanted_slot
        }
        ret
    }
    if e.panel >= placements.len { ret }
    let p = &placements[e.panel]
    if e.kind == .Pick && side_slot(p.slot) { model.current[slot_index(p.slot)] = e.panel }
    if e.kind == .Toggle {
        if side_slot(p.slot) {
            let s = slot_index(p.slot)
            if slot_panel(*model, placements, p.slot) == e.panel && !model.collapsed[s] {
                model.collapsed[s] = true
                ret
            }
        }
        if p.slot == .Hidden { p.slot = p.home }
        if side_slot(p.slot) {
            model.current[slot_index(p.slot)] = e.panel
            model.collapsed[slot_index(p.slot)] = false
        }
    }
    if e.kind == .Close { p.slot = .Hidden }
    // (D1298) A floating panel dragged by its header moves its rectangle.
    if e.kind == .Drag && p.slot == .Floating {
        p.x += e.offset.x
        p.y += e.offset.y
    }
    if e.kind == .Dock {
        p.slot = p.home
        if side_slot(p.slot) { model.current[slot_index(p.slot)] = e.panel }
    }
    if e.kind == .Move {
        // (D1346) Torn off to float, it stands where it was dropped.
        if e.slot == .Floating && p.slot != .Floating && (e.offset.x != 0.0 || e.offset.y != 0.0) {
            p.x = e.offset.x
            p.y = e.offset.y
        }
        p.slot = e.slot
        if side_slot(e.slot) {
            p.home = e.slot
            model.current[slot_index(e.slot)] = e.panel
            model.collapsed[slot_index(e.slot)] = false
        }
    }
}

// (D1346) A dock drag's payload: this tag plus the panel plus one.
fn dock_payload_tag() -> u64 {
    ret 2199023255552u64
}

// (D1346) Which panel a drag carries, if a dock panel's.
fn dock_dragged(runtime: *widget.Runtime, count: usize) -> (usize, bool) {
    if mem.address_of(runtime) == 0usize { ret (0usize, false) }
    let (payload, has_payload) = widget.dragging(runtime)
    if !has_payload || payload <= dock_payload_tag() || payload > dock_payload_tag() + u64(count) { ret (0usize, false) }
    ret (usize(payload - dock_payload_tag() - 1u64), true)
}

// (D1346) A drop on a guide target, or on the layout (tear-off): the panel the
// drag carries moves to `slot`, a floating one where it was dropped, relative to
// the layout keyed `layout`.
type DockDrop = struct { runtime: *widget.Runtime, layout: widget.Key, slot: DockSlot, count: usize, change: widget.Change[DockEvent] }

fn dock_drop_gesture(ctx: *void, g: widget.Gesture) -> err {
    let d = mem.cast[*DockDrop](ctx)
    switch g {
    case .Drop as dropped:
        if dropped.payload <= dock_payload_tag() || dropped.payload > dock_payload_tag() + u64(d.count) { ret ok }
        let panel = usize(dropped.payload - dock_payload_tag() - 1u64)
        var at: geometry.Point = zero
        if d.slot == .Floating {
            let (s, state_error) = widget.state_of(d.runtime)
            if state_error == ok {
                let (id, found) = widget.find_by_key(s, d.layout)
                if found == 1usize {
                    let (area, has_area) = widget.bounds_of(d.runtime, id)
                    if has_area { at = geometry.Point { x: max_f(dropped.position.x - area.x, 1.0), y: max_f(dropped.position.y - area.y, 1.0) } }
                }
            }
        }
        ret widget.fire_change[DockEvent](d.change, DockEvent { kind: .Move, panel: panel, slot: d.slot, sizes: zero, offset: at })
    default:
        ret ok
    }
}

// The fire for an event about `panel`.
fn dock_action(a: *mem.Arena, kind: DockEventKind, panel: usize, change: widget.Change[DockEvent]) -> (*widget.Submit, err) {
    let (fires, fires_error) = mem.alloc[DockFire](a, 1usize)
    if fires_error != ok { ret (zero, TooLarge) }
    fires[0usize] = DockFire { event: DockEvent { kind: kind, panel: panel, slot: .Left, sizes: zero, offset: zero }, change: change }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, 1usize)
    if actions_error != ok { ret (zero, TooLarge) }
    actions[0usize] = widget.Submit { ctx: mem.cast[*void](&fires[0usize]), invoke: dock_fire }
    ret (&actions[0usize], ok)
}

// (D1298) A floating panel's header drag as a dock event.
type DockDrag = struct { panel: usize, change: widget.Change[DockEvent] }

fn dock_drag_fire(ctx: *void, delta: geometry.Point) -> err {
    let d = mem.cast[*DockDrag](ctx)
    ret widget.fire_change[DockEvent](d.change, DockEvent { kind: .Drag, panel: d.panel, slot: .Floating, sizes: zero, offset: delta })
}

// The panel a slot shows, as a dock panel keyed `key` (its tabs the slot's
// panels when it holds more than one), or a floating panel.
fn slot_node(a: *mem.Arena, key: widget.Key, t: *const control.Theme, model: DockModel, placements: []const DockPlacement, contents: []const widget.Node, shown: usize, change: widget.Change[DockEvent]) -> (widget.Node, err) {
    let slot = placements[shown].slot
    var options = dock_panel_options()
    let (maximise, maximise_error) = dock_action(a, .Maximise, shown, change)
    if maximise_error != ok { ret (zero, maximise_error) }
    let s = slot_index(slot)
    options.maximised = side_slot(slot) && model.maximised == u8(s) + 1u8
    if slot == .Floating {
        options.floating = true
        let (docking, docking_error) = dock_action(a, .Dock, shown, change)
        if docking_error != ok { ret (zero, docking_error) }
        options.dock = docking
        // (D1298) Its header drags it: each move a `Drag` event.
        let (drags, drags_error) = mem.alloc[DockDrag](a, 1usize)
        if drags_error != ok { ret (zero, TooLarge) }
        drags[0usize] = DockDrag { panel: shown, change: change }
        options.move = widget.Change[geometry.Point] { ctx: mem.cast[*void](&drags[0usize]), invoke: dock_drag_fire }
    } else {
        options.maximise = maximise
        // (D1346) A docked panel drags away by its header.
        options.drag_payload = dock_payload_tag() + u64(shown) + 1u64
        var n = 0usize
        var i = 0usize
        while i < placements.len {
            if placements[i].slot == slot { n += 1usize }
            i += 1usize
        }
        if n > 1usize {
            let (names, names_error) = mem.alloc[str](a, n)
            if names_error != ok { ret (zero, TooLarge) }
            let (picks, picks_error) = mem.alloc[widget.Submit](a, n)
            if picks_error != ok { ret (zero, TooLarge) }
            var k = 0usize
            i = 0usize
            while i < placements.len {
                if placements[i].slot == slot {
                    names[k] = placements[i].name
                    let (pick, pick_error) = dock_action(a, .Pick, i, change)
                    if pick_error != ok { ret (zero, pick_error) }
                    picks[k] = *pick
                    if i == shown { options.current = k }
                    k += 1usize
                }
                i += 1usize
            }
            options.tabs = names[0usize..n]
            options.picks = picks[0usize..n]
        }
    }
    let (closing, closing_error) = dock_action(a, .Close, shown, change)
    if closing_error != ok { ret (zero, closing_error) }
    let (made, made_error) = dock_panel_of(a, key, t, placements[shown].name, contents[shown], closing, options)
    ret (made, made_error)
}

// v2 (D968, docs/ux/components/DockLayout): the dock layout over a slot model.
// The activity strip leads, 40 wide on `surface-container`, with a 32 round
// button (keyed `key + 20 + index`, 4 apart and 4 in) for each panel whose home
// is a side slot, the open ones tonal (`secondary-container`); a press toggles
// the panel (collapse its slot, or show it). The left, right and bottom slots
// show their current panel (a dock panel keyed `key + 40`, `key + 56` and
// `key + 72`, tabbed when the slot holds several, its Maximise and Close raising
// events), sized by D966's sashes (160 sides, 96 bottom, 320 x 160 centre); a
// collapsed or empty slot takes no room and no sash. Maximised, the slot's panel
// or the centre fills the area beside the strip. Floating panels (keyed
// `key + 100 + 16 * index`) stand over the layout at their rectangles with a Dock
// button. Every press and drag reaches `change` as a `DockEvent`, which
// `dock_apply` turns into the caller's next model and placements. A group in the
// tree.
// (D1298) A floating panel drags by its header (`Drag`, which `dock_apply` applies).
// (D1346) A docked panel drags by its header: the ghost, the dock guide with its
// drop preview, and a drop elsewhere tearing it off to float, each a `Move`.
// (D1358) The guide stands over the slot under the pointer.
// ponytail: the targets dock to the layout's left, right and bottom slots, not
// the sides of the slot under the pointer; no top or centre targets, and no fade
// or slide.
fn dock_layout_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, model: DockModel, placements: []const DockPlacement, contents: []const widget.Node, centre: widget.Node, change: widget.Change[DockEvent], width: f32, height: f32) -> (widget.Node, err) {
    if contents.len != placements.len { ret (zero, TooLarge) }
    let (main_child, main_child_error) = mem.alloc[widget.Node](a, 1usize)
    if main_child_error != ok { ret (zero, TooLarge) }
    main_child[0usize] = centre
    var main_sem: widget.Semantics = zero
    main_sem.role = accessibility.ROLE_MAIN
    let main = widget.semantics(key + 8u64, main_sem, style.defaults(), main_child[0usize..1usize])
    var handle: f32 = 8.0
    if t.tokens.metrics.control_height > t.tokens.sizes.control_sm { handle = 24.0 }
    // The activity strip.
    let (buttons, buttons_error) = mem.alloc[widget.Node](a, placements.len + 1usize)
    if buttons_error != ok { ret (zero, TooLarge) }
    var strip_count = 0usize
    var i = 0usize
    while i < placements.len {
        let home = placements[i].home
        if home == .Left || home == .Right {
            let s = slot_index(placements[i].slot)
            let open = (placements[i].slot == .Left || placements[i].slot == .Right) && !model.collapsed[s] && slot_panel(model, placements, placements[i].slot) == i
            let (toggle, toggle_error) = dock_action(a, .Toggle, i, change)
            if toggle_error != ok { ret (zero, toggle_error) }
            let (button, button_error) = control.glyph_toggle(a, key + 20u64 + u64(i), t, placements[i].icon, placements[i].name, toggle, t.tokens.sizes.control_sm, t.tokens.sizes.icon_sm, open)
            if button_error != ok { ret (zero, button_error) }
            buttons[strip_count] = button
            strip_count += 1usize
        }
        i += 1usize
    }
    var strip_w: f32 = 0.0
    if strip_count > 0usize { strip_w = t.tokens.sizes.control_md }
    let area_w = width - strip_w
    // The side slots.
    let shown_left = slot_panel(model, placements, .Left)
    let shown_right = slot_panel(model, placements, .Right)
    let shown_bottom = slot_panel(model, placements, .Bottom)
    let has_left = shown_left < placements.len && !model.collapsed[0usize]
    let has_right = shown_right < placements.len && !model.collapsed[1usize]
    let has_bottom = shown_bottom < placements.len && !model.collapsed[2usize]
    let (resizes, resizes_error) = mem.alloc[DockResize](a, 1usize)
    if resizes_error != ok { ret (zero, TooLarge) }
    resizes[0usize] = DockResize { change: change }
    let sized = widget.Change[DockSizes] { ctx: mem.cast[*void](&resizes[0usize]), invoke: dock_resize_fire }
    var body: widget.Node = zero
    var full = style.defaults()
    full.width = style.Length { Px: area_w }
    full.height = style.Length { Px: height }
    full.overflow = .Clip
    let (single, single_error) = mem.alloc[widget.Node](a, 1usize)
    if single_error != ok { ret (zero, TooLarge) }
    if model.maximised != 0u8 {
        // The maximised slot's panel, or the centre, alone.
        single[0usize] = main
        full.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
        var chosen = placements.len
        if model.maximised == 1u8 { chosen = shown_left }
        if model.maximised == 2u8 { chosen = shown_right }
        if model.maximised == 3u8 { chosen = shown_bottom }
        if chosen < placements.len {
            let (panel_node, panel_error) = slot_node(a, key + 40u64 + 16u64 * u64(model.maximised - 1u8), t, model, placements, contents, chosen, change)
            if panel_error != ok { ret (zero, panel_error) }
            single[0usize] = panel_node
        }
        body = widget.box(0u64, full, single[0usize..1usize])
    } else {
        var left_w: f32 = 0.0
        if has_left { left_w = model.sizes.left + handle }
        var right_w: f32 = 0.0
        if has_right { right_w = model.sizes.right + handle }
        let middle_w = max_f(area_w - left_w - right_w, 0.0)
        // The middle: the centre over the bottom slot.
        var middle_height = height
        if has_bottom { middle_height = max_f(height - model.sizes.bottom - handle, 0.0) }
        let (centred, centred_error) = mem.alloc[widget.Node](a, 1usize)
        if centred_error != ok { ret (zero, TooLarge) }
        centred[0usize] = main
        var centre_style = style.defaults()
        centre_style.width = style.Length { Percent: 100.0 }
        centre_style.height = style.Length { Px: middle_height }
        centre_style.overflow = .Clip
        centre_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
        let centre_box = widget.box(0u64, centre_style, centred[0usize..1usize])
        var middle = centre_box
        if has_bottom {
            let (bottom_node, bottom_error) = slot_node(a, key + 72u64, t, model, placements, contents, shown_bottom, change)
            if bottom_error != ok { ret (zero, bottom_error) }
            let (lower, lower_error) = mem.alloc[widget.Node](a, 2usize)
            if lower_error != ok { ret (zero, TooLarge) }
            lower[0usize] = bottom_node
            var bottom_style = style.defaults()
            bottom_style.width = style.Length { Percent: 100.0 }
            bottom_style.height = style.Length { Px: model.sizes.bottom }
            bottom_style.overflow = .Clip
            lower[1usize] = widget.box(0u64, bottom_style, lower[0usize..1usize])
            let (moves, moves_error) = mem.alloc[DockMove](a, 1usize)
            if moves_error != ok { ret (zero, TooLarge) }
            moves[0usize] = DockMove { side: 2u8, sizes: model.sizes, extent: height, handle: handle, change: sized }
            let (pane, pane_error) = control.pane_with_reserve(a, key + 7u64, t, "Resize bottom panel", .Vertical, middle_height, 160.0, height - t.tokens.sizes.control_sm - 64.0 - handle, 0u64, 0.0, widget.Change[f32] { ctx: mem.cast[*void](&moves[0usize]), invoke: dock_move_fire }, centre_box, true)
            if pane_error != ok { ret (zero, pane_error) }
            let (stacked, stacked_error) = mem.alloc[widget.Node](a, 2usize)
            if stacked_error != ok { ret (zero, TooLarge) }
            stacked[0usize] = pane
            stacked[1usize] = lower[1usize]
            var middle_style = style.defaults()
            middle_style.width = style.Length { Percent: 100.0 }
            middle_style.height = style.Length { Px: height }
            middle = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, middle_style, stacked[0usize..2usize])
        }
        let (row, row_error) = mem.alloc[widget.Node](a, 3usize)
        if row_error != ok { ret (zero, TooLarge) }
        var row_count = 0usize
        if has_left {
            let (left_node, left_node_error) = slot_node(a, key + 40u64, t, model, placements, contents, shown_left, change)
            if left_node_error != ok { ret (zero, left_node_error) }
            let (moves, moves_error) = mem.alloc[DockMove](a, 1usize)
            if moves_error != ok { ret (zero, TooLarge) }
            moves[0usize] = DockMove { side: 0u8, sizes: model.sizes, extent: area_w, handle: handle, change: sized }
            let (pane, pane_error) = control.pane_with_reserve(a, key + 1u64, t, "Resize left panel", .Horizontal, model.sizes.left, 160.0, area_w - right_w - 320.0 - handle, 0u64, 0.0, widget.Change[f32] { ctx: mem.cast[*void](&moves[0usize]), invoke: dock_move_fire }, left_node, true)
            if pane_error != ok { ret (zero, pane_error) }
            row[row_count] = pane
            row_count += 1usize
        }
        if has_right {
            // The middle's sash sizes the middle; the right is what remains.
            let (moves, moves_error) = mem.alloc[DockMove](a, 1usize)
            if moves_error != ok { ret (zero, TooLarge) }
            moves[0usize] = DockMove { side: 3u8, sizes: model.sizes, extent: area_w - left_w, handle: handle, change: sized }
            let (pane, pane_error) = control.pane_with_reserve(a, key + 4u64, t, "Resize right panel", .Horizontal, middle_w, 320.0, area_w - left_w - 160.0 - handle, 0u64, 0.0, widget.Change[f32] { ctx: mem.cast[*void](&moves[0usize]), invoke: dock_move_fire }, middle, true)
            if pane_error != ok { ret (zero, pane_error) }
            row[row_count] = pane
            row_count += 1usize
            let (right_node, right_node_error) = slot_node(a, key + 56u64, t, model, placements, contents, shown_right, change)
            if right_node_error != ok { ret (zero, right_node_error) }
            let (righted, righted_error) = mem.alloc[widget.Node](a, 1usize)
            if righted_error != ok { ret (zero, TooLarge) }
            righted[0usize] = right_node
            // Sized, not a flex share: a panel's 100% would ask for the whole row.
            var right_style = style.defaults()
            right_style.width = style.Length { Px: max_f(area_w - left_w - middle_w - handle, 0.0) }
            right_style.height = style.Length { Percent: 100.0 }
            right_style.overflow = .Clip
            row[row_count] = widget.box(0u64, right_style, righted[0usize..1usize])
            row_count += 1usize
        } else {
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = middle
            var rest = style.defaults()
            rest.width = style.Length { Px: max_f(area_w - left_w, 0.0) }
            rest.height = style.Length { Percent: 100.0 }
            row[row_count] = widget.box(0u64, rest, held[0usize..1usize])
            row_count += 1usize
        }
        body = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, full, row[0usize..row_count])
    }
    // The strip beside the body, and the floating panels over both.
    let (outer, outer_error) = mem.alloc[widget.Node](a, 2usize)
    if outer_error != ok { ret (zero, TooLarge) }
    var outer_count = 0usize
    if strip_count > 0usize {
        var strip = style.defaults()
        strip.width = style.Length { Px: strip_w }
        strip.height = style.Length { Px: height }
        strip.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
        let edge = style.Length { Px: 4.0 }
        strip.padding = style.EdgeLengths { left: edge, top: edge, right: edge, bottom: edge }
        outer[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 4.0 }, strip, buttons[0usize..strip_count])
        outer_count = 1usize
    }
    outer[outer_count] = body
    outer_count += 1usize
    let (layers, layers_error) = mem.alloc[widget.Node](a, placements.len + 1usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, control.sized_style(width, height), outer[0usize..outer_count])
    var layer_count = 1usize
    i = 0usize
    while i < placements.len {
        let p = placements[i]
        if p.slot == .Floating {
            let (floated, floated_error) = slot_node(a, key + 100u64 + 16u64 * u64(i), t, model, placements, contents, i, change)
            if floated_error != ok { ret (zero, floated_error) }
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = floated
            layers[layer_count] = widget.positioned(0u64, p.x, p.y, control.sized_style(p.width, p.height), held[0usize..1usize])
            layer_count += 1usize
        }
        i += 1usize
    }
    // (D1346, docs/ux/components/DockLayout, moving) While a panel is dragged: the
    // tear-off area under everything (`key + 1048799`, a drop there floats it); the
    // dock guide over the layout's centre -- 32 targets 4 apart on
    // `surface-container-high` for the left, right and bottom slots (`key + 1048800 +
    // slot`), the one under the pointer `primary` / `on-primary` -- with the drop
    // preview, `primary-container` at 72% where that slot would stand; and the
    // ghost, the panel's name in a 32 tall `surface-container-high` chip at 92%
    // under the pointer (`key + 1048700`).
    let (dragged_panel, is_dragging) = dock_dragged(t.runtime, placements.len)
    var all_layers = layers[0usize..layer_count]
    if is_dragging {
        let (moved, moved_error) = mem.alloc[widget.Node](a, layer_count + 8usize)
        let (drops, drops_error) = mem.alloc[DockDrop](a, 4usize)
        let (bits, bits_error) = mem.alloc[widget.Node](a, 12usize)
        if moved_error != ok || drops_error != ok || bits_error != ok { ret (zero, TooLarge) }
        drops[0usize] = DockDrop { runtime: t.runtime, layout: key, slot: .Floating, count: placements.len, change: change }
        drops[1usize] = DockDrop { runtime: t.runtime, layout: key, slot: .Left, count: placements.len, change: change }
        drops[2usize] = DockDrop { runtime: t.runtime, layout: key, slot: .Right, count: placements.len, change: change }
        drops[3usize] = DockDrop { runtime: t.runtime, layout: key, slot: .Bottom, count: placements.len, change: change }
        // The layout's own layers keep their places, so nothing under the drag is
        // rebuilt; the tear-off area comes after them, the guide over it.
        var m = 0usize
        var l = 0usize
        while l < layer_count {
            moved[m] = layers[l]
            m += 1usize
            l += 1usize
        }
        moved[m] = widget.region(key + 1048799u64, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&drops[0usize]), invoke: dock_drop_gesture }, gestures: widget.GESTURE_DROP, enabled: true, focusable: false }, control.sized_style(width, height), zero)
        m += 1usize
        let pointer = widget.pointer_position(t.runtime)
        let (rs, rs_error) = widget.state_of(t.runtime)
        var origin: geometry.Point = zero
        if rs_error == ok {
            let (layout_id, layout_count) = widget.find_by_key(rs, key)
            if layout_count == 1usize {
                let (layout_box, has_layout_box) = widget.bounds_of(t.runtime, layout_id)
                if has_layout_box { origin = geometry.Point { x: layout_box.x, y: layout_box.y } }
            }
        }
        let local = geometry.Point { x: pointer.x - origin.x, y: pointer.y - origin.y }
        // The guide: a 3 x 3 grid of 32 targets 4 apart, 4 in, centred on the
        // layout -- (D1358) or on the docked slot's panel (`key + 40`, `key + 56`,
        // `key + 72`) the pointer stands over.
        let side: f32 = 32.0 * 3.0 + 4.0 * 2.0 + 8.0
        var over_area = geometry.Rect { x: 0.0, y: 0.0, width: width, height: height }
        var slot_look = 0usize
        while rs_error == ok && slot_look < 3usize {
            let (slot_id, slot_count) = widget.find_by_key(rs, key + 40u64 + 16u64 * u64(slot_look))
            if slot_count == 1usize {
                let (slot_box, has_slot_box) = widget.bounds_of(t.runtime, slot_id)
                if has_slot_box && pointer.x >= slot_box.x && pointer.x < slot_box.x + slot_box.width && pointer.y >= slot_box.y && pointer.y < slot_box.y + slot_box.height {
                    over_area = geometry.Rect { x: slot_box.x - origin.x, y: slot_box.y - origin.y, width: slot_box.width, height: slot_box.height }
                }
            }
            slot_look += 1usize
        }
        let gx = max_f(over_area.x + (over_area.width - side) * 0.5, 0.0)
        let gy = max_f(over_area.y + (over_area.height - side) * 0.5, 0.0)
        // (D1451, docs/ux/components/DockLayout, motion) The guide, its targets
        // and the preview fade in over `duration-short-3` from the drag's first
        // frame (`overlay.appeared_share` on the tear-off area); reduced motion
        // shows them at once.
        let guide_in = overlay.appeared_share(t, key + 1048799u64, t.tokens.durations.short3)
        var guide = control.sized_style(side, side)
        guide.opacity = guide_in
        guide.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
        guide.radius = t.tokens.radii.md
        guide.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 2.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[2usize]) }
        moved[m] = widget.positioned(0u64, gx, gy, guide, zero)
        m += 1usize
        var hot = 0usize
        var g = 1usize
        while g < 4usize {
            var tx = gx + 4.0
            var ty = gy + 4.0 + 36.0
            var glyph: control.GlyphKind = .ChevronLeft
            if g == 2usize {
                tx = gx + 4.0 + 72.0
                glyph = .ChevronRight
            }
            if g == 3usize {
                tx = gx + 4.0 + 36.0
                ty = gy + 4.0 + 72.0
                glyph = .ChevronDown
            }
            let over = local.x >= tx && local.x < tx + 32.0 && local.y >= ty && local.y < ty + 32.0
            if over { hot = g }
            var target_look = control.sized_style(32.0, 32.0)
            target_look.radius = t.tokens.radii.sm
            target_look.opacity = guide_in
            var ink = style.color(t.tokens, .OnSurfaceVariant)
            target_look.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHighest) }
            if over {
                ink = style.color(t.tokens, .OnPrimary)
                target_look.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
            }
            let (arrow, arrow_error) = control.icon_square(a, ink, glyph, 18.0)
            if arrow_error != ok { ret (zero, arrow_error) }
            bits[3usize * g] = arrow
            bits[3usize * g + 1usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(32.0, 32.0), bits[3usize * g..3usize * g + 1usize])
            bits[3usize * g + 2usize] = widget.region(key + 1048800u64 + u64(g), widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&drops[g]), invoke: dock_drop_gesture }, gestures: widget.GESTURE_DROP, enabled: true, focusable: false }, target_look, bits[3usize * g + 1usize..3usize * g + 2usize])
            moved[m] = widget.positioned(0u64, tx, ty, control.sized_style(32.0, 32.0), bits[3usize * g + 2usize..3usize * g + 3usize])
            m += 1usize
            g += 1usize
        }
        if hot != 0usize {
            // The drop preview where the slot would stand.
            var px: f32 = strip_w + 4.0
            var py: f32 = 4.0
            var pw = model.sizes.left
            var ph = max_f(height - 8.0, 0.0)
            if hot == 2usize {
                pw = model.sizes.right
                px = max_f(width - pw - 4.0, 0.0)
            }
            if hot == 3usize {
                pw = max_f(width - strip_w - 8.0, 0.0)
                ph = model.sizes.bottom
                py = max_f(height - ph - 4.0, 0.0)
            }
            var preview = control.sized_style(pw, ph)
            preview.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .PrimaryContainer), 0.72) }
            preview.border = style.Border { width: 2.0, color: style.color(t.tokens, .Primary) }
            preview.radius = t.tokens.radii.xs
            preview.opacity = guide_in
            moved[m] = widget.positioned(0u64, px, py, preview, zero)
            m += 1usize
        }
        // The ghost under the pointer.
        var chip_words = control.text_options()
        chip_words.role = .LabelMedium
        chip_words.wrap = .None
        let (chip_text, chip_text_error) = control.colored_text(a, 0u64, placements[dragged_panel].name, t, chip_words, style.color(t.tokens, .OnSurface))
        if chip_text_error != ok { ret (zero, chip_text_error) }
        bits[0usize] = chip_text
        var chip = style.defaults()
        chip.height = style.Length { Px: 32.0 }
        chip.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
        chip.radius = t.tokens.radii.sm
        chip.opacity = 0.92
        chip.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 4.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[4usize]) }
        chip.padding = style.EdgeLengths { left: style.Length { Px: 12.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 12.0 }, bottom: style.Length { Px: 0.0 } }
        bits[1usize] = widget.flex(key + 1048700u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, chip, bits[0usize..1usize])
        moved[m] = widget.positioned(0u64, max_f(local.x + 12.0, 0.0), max_f(local.y + 12.0, 0.0), style.defaults(), bits[1usize..2usize])
        m += 1usize
        all_layers = moved[0usize..m]
    }
    let (stacked, stacked_error) = mem.alloc[widget.Node](a, 1usize)
    if stacked_error != ok { ret (zero, TooLarge) }
    stacked[0usize] = all_layers[0usize]
    // (D1346) Always a stack, so a drag's layers join it without reshaping the tree.
    stacked[0usize] = widget.stack(0u64, control.sized_style(width, height), all_layers)
    let (focuses, focuses_error) = mem.alloc[DockFocus](a, 3usize)
    if focuses_error != ok { ret (zero, TooLarge) }
    focuses[0usize] = DockFocus { runtime: t.runtime, backward: false, centre: false }
    focuses[1usize] = DockFocus { runtime: t.runtime, backward: true, centre: false }
    focuses[2usize] = DockFocus { runtime: t.runtime, backward: false, centre: true }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 2usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    shortcuts[0usize] = widget.Shortcut { key: 65475u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&focuses[0usize]), invoke: dock_focus_fire } }
    var shifted: input.Modifiers = zero
    shifted.shift = true
    shortcuts[1usize] = widget.Shortcut { key: 65475u32, modifiers: shifted, action: widget.Submit { ctx: mem.cast[*void](&focuses[1usize]), invoke: dock_focus_fire } }
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..2usize], default_action: zero, cancel_action: widget.Submit { ctx: mem.cast[*void](&focuses[2usize]), invoke: dock_focus_fire }, keys: zero }, style.defaults(), stacked[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    ret (widget.semantics(key, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

fn max_f(a: f32, b: f32) -> f32 {
    if a > b { ret a }
    ret b
}

// A multi-document workspace: the document tabs (keyed `key + 1`) over the
// current document's view, `width` by `height`, under a scope whose Ctrl+W
// closes the current document and whose Ctrl+PageDown and Ctrl+PageUp pick the
// next and the previous; a group in the tree named `label`.
// v2 (D966, docs/ux/components/MultiDocumentWorkspace): the view stands on
// `surface`; Ctrl+PageDown and Ctrl+PageUp wrap at the ends; with no documents
// the strip gives way to the empty state centred in the view: "No open files" in
// `title-medium` over `body-medium` `on-surface-variant` rows 240 wide, 8 apart,
// naming the shortcuts that open and switch documents, 12 between the blocks.
// (D1397) Alt+1..9 pick a tab by position.
// (D1398) `multi_document_workspace_with` adds most-recently-used Ctrl+Tab and
// Ctrl+Shift+T from the caller's history.
// ponytail: one editor group; split groups, the location bar, the compact count
// button, the Open recent
// button and restore hooks need a group model the caller does not pass yet.
fn multi_document_workspace(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, documents: []const Document, current: usize, view: widget.Node, pick: widget.Change[usize], close: widget.Change[usize], move: widget.Change[DocumentMove], width: f32, height: f32) -> (widget.Node, err) {
    var no_history: WorkspaceHistory = zero
    let (made, made_error) = multi_document_workspace_with(a, key, t, label, documents, current, view, pick, close, move, width, height, no_history)
    ret (made, made_error)
}

// (D1398) A workspace's history from the caller: `recent`, the documents' indices
// most recently used first (the current one first), and `reopen`, which brings
// back the last closed document.
// (D1399) `open_recent`, when set, is the empty state's tonal Open recent button
// (keyed `key + 3`).
type WorkspaceHistory = struct { recent: []const usize, reopen: widget.Submit, open_recent: widget.Submit }

// (D1398, docs/ux/components/MultiDocumentWorkspace, switch and close) The
// workspace with its history: Ctrl+Tab picks the next most recently used
// document and Ctrl+Shift+Tab the least recent, and Ctrl+Shift+T fires `reopen`.
fn multi_document_workspace_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, documents: []const Document, current: usize, view: widget.Node, pick: widget.Change[usize], close: widget.Change[usize], move: widget.Change[DocumentMove], width: f32, height: f32, history: WorkspaceHistory) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var view_style = style.defaults()
    view_style.width = style.Length { Px: width }
    view_style.height = style.Length { Flex: 1.0 }
    view_style.overflow = .Clip
    view_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    let (viewed, viewed_error) = mem.alloc[widget.Node](a, 1usize)
    if viewed_error != ok { ret (zero, TooLarge) }
    viewed[0usize] = view
    if documents.len == 0usize {
        var recent_press: *const widget.Submit = zero
        if widget.submit_set(history.open_recent.invoke) {
            let (held_recent, held_recent_error) = mem.alloc[widget.Submit](a, 1usize)
            if held_recent_error != ok { ret (zero, TooLarge) }
            held_recent[0usize] = history.open_recent
            recent_press = &held_recent[0usize]
        }
        let (empty, empty_error) = workspace_empty(a, t, key + 3u64, recent_press)
        if empty_error != ok { ret (zero, empty_error) }
        viewed[0usize] = empty
        view_style.height = style.Length { Px: height }
        let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
        if column_error != ok { ret (zero, TooLarge) }
        column[0usize] = widget.aligned(0u64, .Center, .Center, view_style, viewed[0usize..1usize])
        var bare: widget.Semantics = zero
        bare.role = 2u8
        bare.label = label
        ret (widget.semantics(key, bare, style.defaults(), column[0usize..1usize]), ok)
    }
    let (strip, strip_error) = document_tabs(a, key + 1u64, t, label, documents, current, pick, close, move)
    if strip_error != ok { ret (zero, strip_error) }
    parts[0usize] = strip
    parts[1usize] = widget.box(0u64, view_style, viewed[0usize..1usize])
    let (keys, keys_error) = mem.alloc[TabClose](a, 15usize)
    if keys_error != ok { ret (zero, TooLarge) }
    var next = 0usize
    if current + 1usize < documents.len { next = current + 1usize }
    var previous = documents.len - 1usize
    if current > 0usize { previous = current - 1usize }
    keys[0usize] = TabClose { index: current, close: close }
    keys[1usize] = TabClose { index: next, close: pick }
    keys[2usize] = TabClose { index: previous, close: pick }
    var held: input.Modifiers = zero
    held.control = true
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 15usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    shortcuts[0usize] = widget.Shortcut { key: 87u32, modifiers: held, action: widget.Submit { ctx: mem.cast[*void](&keys[0usize]), invoke: tab_close_fire } }
    shortcuts[1usize] = widget.Shortcut { key: 34u32, modifiers: held, action: widget.Submit { ctx: mem.cast[*void](&keys[1usize]), invoke: tab_close_fire } }
    shortcuts[2usize] = widget.Shortcut { key: 33u32, modifiers: held, action: widget.Submit { ctx: mem.cast[*void](&keys[2usize]), invoke: tab_close_fire } }
    // (D1397, docs/ux/components/MultiDocumentWorkspace, switch) Alt+1 to Alt+9
    // pick the tab at that position.
    var alt_held: input.Modifiers = zero
    alt_held.alt = true
    var bound = 3usize
    while bound - 3usize < 9usize && bound - 3usize < documents.len {
        keys[bound] = TabClose { index: bound - 3usize, close: pick }
        shortcuts[bound] = widget.Shortcut { key: 49u32 + u32(bound - 3usize), modifiers: alt_held, action: widget.Submit { ctx: mem.cast[*void](&keys[bound]), invoke: tab_close_fire } }
        bound += 1usize
    }
    // (D1398) The history's keys: Ctrl+Tab and Ctrl+Shift+Tab through `recent`,
    // Ctrl+Shift+T `reopen`.
    var shift_held = held
    shift_held.shift = true
    if history.recent.len > 1usize && history.recent[1usize] < documents.len && history.recent[history.recent.len - 1usize] < documents.len {
        keys[bound] = TabClose { index: history.recent[1usize], close: pick }
        shortcuts[bound] = widget.Shortcut { key: 9u32, modifiers: held, action: widget.Submit { ctx: mem.cast[*void](&keys[bound]), invoke: tab_close_fire } }
        bound += 1usize
        keys[bound] = TabClose { index: history.recent[history.recent.len - 1usize], close: pick }
        shortcuts[bound] = widget.Shortcut { key: 9u32, modifiers: shift_held, action: widget.Submit { ctx: mem.cast[*void](&keys[bound]), invoke: tab_close_fire } }
        bound += 1usize
    }
    if widget.submit_set(history.reopen.invoke) {
        shortcuts[bound] = widget.Shortcut { key: 84u32, modifiers: shift_held, action: history.reopen }
        bound += 1usize
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, control.sized_style(width, height), parts[0usize..2usize])
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(key, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..bound], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), column[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    ret (widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

// The workspace's empty state (D966): the heading over the shortcut rows; and
// (D969) with `recent`, a small tonal Open recent button (keyed `key`) under them.
fn workspace_empty(a: *mem.Arena, t: *const control.Theme, key: widget.Key, recent: *const widget.Submit) -> (widget.Node, err) {
    let (rows, rows_error) = mem.alloc[widget.Node](a, 3usize)
    if rows_error != ok { ret (zero, TooLarge) }
    var said = control.text_options()
    said.role = .BodyMedium
    said.wrap = .None
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let (one, one_error) = control.colored_text(a, 0u64, "Open a file  Ctrl+O", t, said, muted)
    let (two, two_error) = control.colored_text(a, 0u64, "New file  Ctrl+N", t, said, muted)
    let (three, three_error) = control.colored_text(a, 0u64, "Switch files  Ctrl+Tab", t, said, muted)
    if one_error != ok || two_error != ok || three_error != ok { ret (zero, TooLarge) }
    rows[0usize] = one
    rows[1usize] = two
    rows[2usize] = three
    var caption = control.text_options()
    caption.role = .TitleMedium
    caption.wrap = .None
    let (heading, heading_error) = control.colored_text(a, 0u64, "No open files", t, caption, style.color(t.tokens, .OnSurface))
    if heading_error != ok { ret (zero, heading_error) }
    let (blocks, blocks_error) = mem.alloc[widget.Node](a, 3usize)
    if blocks_error != ok { ret (zero, TooLarge) }
    blocks[0usize] = heading
    var list = style.defaults()
    list.width = style.Length { Px: 240.0 }
    blocks[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 8.0 }, list, rows[0usize..3usize])
    var count = 2usize
    if mem.address_of(recent) != 0usize {
        var tonal = control.button_options()
        tonal.variant = .Tonal
        let (button, button_error) = control.button(a, key, t, "Open recent", recent, tonal)
        if button_error != ok { ret (zero, button_error) }
        blocks[2usize] = button
        count = 3usize
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Center, gap: 12.0 }, style.defaults(), blocks[0usize..count]), ok)
}

// ------------------------------------------------- editor groups (D969)

// An editor group, the caller's: its documents and current one, its documents
// most recently used first (for Ctrl+Tab), and the location bar's crumbs (none:
// no bar).
type EditorGroup = struct { documents: []const Document, current: usize, recent: []const usize, crumbs: []const str }

// What a press or a key in the workspace asks: pick, close or move a document of
// `group`, split the active group, reopen the last closed document, open a
// recent one, follow crumb `index`, open the document switcher, or open the
// group's actions menu.
// (D1347) `Transfer`: a document dragged from `group` (at `index`) to `to_group`
// at `move.to`.
type WorkspaceEventKind = enum u8 { Pick, Close, Move, Split, Reopen, OpenRecent, Crumb, Switcher, GroupMenu, Resize, Transfer }
// (D1273) `size` is a Resize's new size of `group` along the axis.
type WorkspaceEvent = struct { kind: WorkspaceEventKind, group: usize, index: usize, move: DocumentMove, size: f32, to_group: usize }

// The workspace's layout: the active group, the axis the groups divide
// (Horizontal: side by side), and the compact form.
// (D1273) `sizes` holds each group's size along the axis (the last takes the
// rest); with `resizable` a sash between groups reports `Resize` events.
// (D1299) `grid` sets four groups two by two.
type WorkspaceOptions = struct { active: usize, axis: ui_layout.Axis, compact: bool, sizes: []const f32, resizable: bool, grid: bool }

// (D1273) A group sash's report, as a workspace event.
type GroupResize = struct { group: usize, change: widget.Change[WorkspaceEvent] }

fn group_resize_fire(ctx: *void, size: f32) -> err {
    let r = mem.cast[*GroupResize](ctx)
    ret widget.fire_change[WorkspaceEvent](r.change, WorkspaceEvent { kind: .Resize, group: r.group, index: 0usize, move: zero, size: size, to_group: 0usize })
}

fn workspace_options() -> WorkspaceOptions {
    var out: WorkspaceOptions = zero
    out.axis = .Horizontal
    ret out
}

type GroupRelay = struct { kind: WorkspaceEventKind, group: usize, index: usize, change: widget.Change[WorkspaceEvent] }

fn relay_index_fire(ctx: *void, index: usize) -> err {
    let r = mem.cast[*GroupRelay](ctx)
    ret widget.fire_change[WorkspaceEvent](r.change, WorkspaceEvent { kind: r.kind, group: r.group, index: index, move: zero, size: 0.0, to_group: 0usize })
}

fn relay_move_fire(ctx: *void, moved: DocumentMove) -> err {
    let r = mem.cast[*GroupRelay](ctx)
    ret widget.fire_change[WorkspaceEvent](r.change, WorkspaceEvent { kind: .Move, group: r.group, index: moved.from, move: moved, size: 0.0, to_group: 0usize })
}

// (D1347) A document dragged in from another group.
fn relay_transfer_fire(ctx: *void, moved: DocumentTransfer) -> err {
    let r = mem.cast[*GroupRelay](ctx)
    ret widget.fire_change[WorkspaceEvent](r.change, WorkspaceEvent { kind: .Transfer, group: moved.from_group, index: moved.from_index, move: DocumentMove { from: moved.from_index, to: moved.to_index }, size: 0.0, to_group: moved.to_group })
}

fn relay_fire(ctx: *void) -> err {
    let r = mem.cast[*GroupRelay](ctx)
    ret widget.fire_change[WorkspaceEvent](r.change, WorkspaceEvent { kind: r.kind, group: r.group, index: r.index, move: zero, size: 0.0, to_group: 0usize })
}

fn relay(a: *mem.Arena, kind: WorkspaceEventKind, group: usize, index: usize, change: widget.Change[WorkspaceEvent]) -> (*GroupRelay, err) {
    let (relays, relays_error) = mem.alloc[GroupRelay](a, 1usize)
    if relays_error != ok { ret (zero, TooLarge) }
    relays[0usize] = GroupRelay { kind: kind, group: group, index: index, change: change }
    ret (&relays[0usize], ok)
}

fn relay_submit(a: *mem.Arena, kind: WorkspaceEventKind, group: usize, index: usize, change: widget.Change[WorkspaceEvent]) -> (*widget.Submit, err) {
    let (r, r_error) = relay(a, kind, group, index, change)
    if r_error != ok { ret (zero, r_error) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, 1usize)
    if actions_error != ok { ret (zero, TooLarge) }
    actions[0usize] = widget.Submit { ctx: mem.cast[*void](r), invoke: relay_fire }
    ret (&actions[0usize], ok)
}

// A location bar (D969): 24 tall, the crumbs 24 tall with 4 at each side in
// `body-small` `on-surface-variant`, the last `label-medium` `on-surface`,
// `chevron-right` 12 marks between; a crumb press is a Crumb event. Keyed
// `key + index`.
fn location_bar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, crumbs: []const str, group: usize, change: widget.Change[WorkspaceEvent]) -> (widget.Node, err) {
    let (items, items_error) = mem.alloc[widget.Node](a, 2usize * crumbs.len)
    if items_error != ok { ret (zero, TooLarge) }
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    var count = 0usize
    var i = 0usize
    while i < crumbs.len {
        if i > 0usize {
            let (mark, mark_error) = control.icon_square(a, muted, .ChevronRight, 12.0)
            if mark_error != ok { ret (zero, mark_error) }
            items[count] = mark
            count += 1usize
        }
        let last = i + 1usize == crumbs.len
        var ink = muted
        var caption = control.text_options()
        caption.role = .BodySmall
        caption.wrap = .None
        if last {
            ink = style.color(t.tokens, .OnSurface)
            caption.role = .LabelMedium
        }
        let (words, words_error) = control.colored_text(a, 0u64, crumbs[i], t, caption, ink)
        if words_error != ok { ret (zero, words_error) }
        let (go, go_error) = relay_submit(a, .Crumb, group, i, change)
        if go_error != ok { ret (zero, go_error) }
        let state = control.control_state(t, key + u64(i), true, false)
        var look = style.resolve(t.tokens, .Plain, state)
        look.background = style.layer(paint.rgba(0.0, 0.0, 0.0, 0.0), style.color(t.tokens, .OnSurface), control.state_opacity(t, state))
        look.foreground = ink
        look.border_width = 0.0
        look.opacity = 1.0
        look.radius = t.tokens.radii.xs
        look.custom_padding = true
        look.padding = 4.0
        look.padding_y = 4.0
        look.min_height = 24.0
        look.min_width = 8.0
        let (crumb, crumb_error) = control.pressable(a, key + u64(i), t, 9u8, crumbs[i], look, true, false, go, words)
        if crumb_error != ok { ret (zero, crumb_error) }
        items[count] = crumb
        count += 1usize
        i += 1usize
    }
    var bar = style.defaults()
    bar.height = style.Length { Px: 24.0 }
    bar.padding = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 8.0 }, bottom: style.Length { Px: 0.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bar, items[0usize..count]), ok)
}

// v2 (D969, docs/ux/components/MultiDocumentWorkspace): the workspace over the
// caller's editor groups, `width` by `height`, divided along the options' axis by
// 1px `outline-variant` lines. A group (its parts keyed from `key + 1 + 200 *
// group`; its tabs from `+ 2`) is its document tabs (marked: the active group's current tab over the
// 2px `primary` line), a `more-horiz` 32 button at the strip's end for its
// actions menu, the location bar under them while it has crumbs, and its view on
// `surface`. The active group's scope holds the keys: Ctrl+W closes, Ctrl+PageDown
// and Ctrl+PageUp pick the next and previous (wrapping), Ctrl+Tab the most
// recently used before the current and Ctrl+Shift+Tab the least, Alt+1..9 the
// document at that place, Ctrl+Shift+T reopens and Ctrl+\ splits. With no
// documents in any group, the empty state stands centred with the tonal Open
// recent button (`key + 900`). Compact, the active group's current document
// stands alone under a 56 app bar of its title in `title-large` and a 32
// outlined `radius-sm` count button (`key + 901`, 48 target) opening the
// switcher. Every press and key is a `WorkspaceEvent` for the caller to apply.
// A group in the tree named `label`, each group a group named by its current
// document.
// (D1273) With `sizes` the groups take the caller's sizes, and `resizable` puts
// a sash between them.
// (D1299) With `grid` four groups stand two by two.
// (D1347) A tab dragged onto another group's tab moves there (`Transfer`).
// ponytail: the switcher itself is the caller's (window_switcher);
// no restore hooks beyond the caller's own model; macOS/Web key maps not done.
fn multi_document_workspace_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, groups: []const EditorGroup, views: []const widget.Node, options: WorkspaceOptions, change: widget.Change[WorkspaceEvent], width: f32, height: f32) -> (widget.Node, err) {
    if views.len != groups.len { ret (zero, TooLarge) }
    var total = 0usize
    var g = 0usize
    while g < groups.len {
        total += groups[g].documents.len
        g += 1usize
    }
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    let (single, single_error) = mem.alloc[widget.Node](a, 2usize)
    if single_error != ok { ret (zero, TooLarge) }
    var ground = control.sized_style(width, height)
    ground.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    ground.overflow = .Clip
    if total == 0usize {
        let (recent, recent_error) = relay_submit(a, .OpenRecent, 0usize, 0usize, change)
        if recent_error != ok { ret (zero, recent_error) }
        let (empty, empty_error) = workspace_empty(a, t, key + 900u64, recent)
        if empty_error != ok { ret (zero, empty_error) }
        single[0usize] = empty
        single[1usize] = widget.aligned(0u64, .Center, .Center, ground, single[0usize..1usize])
        ret (widget.semantics(key, sem, style.defaults(), single[1usize..2usize]), ok)
    }
    var active = options.active
    if active >= groups.len { active = 0usize }
    if options.compact {
        let group = groups[active]
        var title: str = ""
        if group.current < group.documents.len { title = group.documents[group.current].title }
        let (bar_parts, bar_parts_error) = mem.alloc[widget.Node](a, 4usize)
        if bar_parts_error != ok { ret (zero, TooLarge) }
        var caption = control.text_options()
        caption.role = .TitleLarge
        caption.wrap = .None
        let (heading, heading_error) = control.colored_text(a, 0u64, title, t, caption, style.color(t.tokens, .OnSurface))
        if heading_error != ok { ret (zero, heading_error) }
        bar_parts[0usize] = heading
        bar_parts[1usize] = widget.spacer(0u64, 1.0)
        let (counted, counted_error) = mem.alloc[u8](a, 24usize)
        if counted_error != ok { ret (zero, TooLarge) }
        let n = control.write_i64(counted, i64(total))
        var small = control.text_options()
        small.role = .LabelMedium
        small.wrap = .None
        let (number, number_error) = control.colored_text(a, 0u64, counted[0usize..n], t, small, style.color(t.tokens, .OnSurface))
        if number_error != ok { ret (zero, number_error) }
        let (switcher, switcher_error) = relay_submit(a, .Switcher, active, 0usize, change)
        if switcher_error != ok { ret (zero, switcher_error) }
        let state = control.control_state(t, key + 901u64, true, false)
        var look = style.resolve(t.tokens, .Plain, state)
        look.background = style.layer(paint.rgba(0.0, 0.0, 0.0, 0.0), style.color(t.tokens, .OnSurface), control.state_opacity(t, state))
        look.foreground = style.color(t.tokens, .OnSurface)
        look.border = style.color(t.tokens, .Outline)
        look.border_width = 1.0
        look.opacity = 1.0
        look.radius = t.tokens.radii.sm
        look.custom_padding = true
        look.padding = 8.0
        look.padding_y = 8.0
        look.min_width = 32.0
        look.min_height = 32.0
        let (counter, counter_error) = control.pressable(a, key + 901u64, t, 3u8, "Documents", look, true, false, switcher, number)
        if counter_error != ok { ret (zero, counter_error) }
        bar_parts[3usize] = counter
        // The count button's 48 target around its 32 box.
        bar_parts[2usize] = widget.padded(0u64, 8.0, 8.0, 8.0, 8.0, style.defaults(), bar_parts[3usize..4usize])
        var bar = style.defaults()
        bar.width = style.Length { Px: width }
        bar.height = style.Length { Px: 56.0 }
        bar.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 4.0 }, bottom: style.Length { Px: 0.0 } }
        let (column, column_error) = mem.alloc[widget.Node](a, 3usize)
        if column_error != ok { ret (zero, TooLarge) }
        column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bar, bar_parts[0usize..3usize])
        column[2usize] = views[active]
        var view_style = style.defaults()
        view_style.width = style.Length { Px: width }
        view_style.height = style.Length { Px: max_f(height - 56.0, 0.0) }
        view_style.overflow = .Clip
        column[1usize] = widget.box(0u64, view_style, column[2usize..3usize])
        single[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, ground, column[0usize..2usize])
        ret (widget.semantics(key, sem, style.defaults(), single[0usize..1usize]), ok)
    }
    // The groups along the axis, equal shares between 1px lines; (D1273) or the
    // caller's `sizes`, the last group taking what is left.
    let n_groups = groups.len
    let across = options.axis == .Horizontal
    var share_w = width
    var share_h = height
    if across {
        share_w = (width - f32(n_groups - 1usize)) / f32(n_groups)
    } else {
        share_h = (height - f32(n_groups - 1usize)) / f32(n_groups)
    }
    // (D1299) Four groups in a grid take a quarter each between 1px lines.
    let gridded = options.grid && n_groups == 4usize
    if gridded {
        share_w = (width - 1.0) / 2.0
        share_h = (height - 1.0) / 2.0
    }
    let sized = !gridded && options.sizes.len == n_groups && n_groups > 1usize
    var span = height
    if across { span = width }
    let resizing = sized && options.resizable && widget.change_set[WorkspaceEvent](change.invoke)
    // Between groups stands a 1px line, or the sash's hit strip (8, 24 on touch).
    var between: f32 = 1.0
    if resizing {
        between = 8.0
        if t.tokens.metrics.control_height > t.tokens.sizes.control_sm { between = 24.0 }
    }
    var rest = span - between * f32(n_groups - 1usize)
    let (resizes, resizes_error) = mem.alloc[GroupResize](a, n_groups)
    if resizes_error != ok { ret (zero, TooLarge) }
    let (cells, cells_error) = mem.alloc[widget.Node](a, 2usize * n_groups)
    if cells_error != ok { ret (zero, TooLarge) }
    var count = 0usize
    g = 0usize
    while g < n_groups {
        let group = groups[g]
        let base = key + 1u64 + 200u64 * u64(g)
        if sized {
            var own = options.sizes[g]
            if g + 1usize == n_groups { own = rest }
            if own < 0.0 { own = 0.0 }
            if g + 1usize < n_groups { rest -= own }
            if across { share_w = own } else { share_h = own }
        }
        if g > 0usize && !resizing && !gridded {
            var line = style.defaults()
            line.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
            if across {
                line.width = style.Length { Px: 1.0 }
                line.height = style.Length { Px: height }
            } else {
                line.height = style.Length { Px: 1.0 }
                line.width = style.Length { Px: width }
            }
            cells[count] = widget.box(0u64, line, zero)
            count += 1usize
        }
        let (picked, picked_error) = relay(a, .Pick, g, 0usize, change)
        let (closed, closed_error) = relay(a, .Close, g, 0usize, change)
        let (moved, moved_error) = relay(a, .Move, g, 0usize, change)
        if picked_error != ok || closed_error != ok || moved_error != ok { ret (zero, TooLarge) }
        let pick = widget.Change[usize] { ctx: mem.cast[*void](picked), invoke: relay_index_fire }
        let close = widget.Change[usize] { ctx: mem.cast[*void](closed), invoke: relay_index_fire }
        let move = widget.Change[DocumentMove] { ctx: mem.cast[*void](moved), invoke: relay_move_fire }
        let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
        if parts_error != ok { ret (zero, TooLarge) }
        let (strip_parts, strip_parts_error) = mem.alloc[widget.Node](a, 3usize)
        if strip_parts_error != ok { ret (zero, TooLarge) }
        // (D1347) The strip names its group, so a tab dragged between groups moves.
        var strip_options: DocumentTabsOptions = zero
        strip_options.group = g
        strip_options.transfer = widget.Change[DocumentTransfer] { ctx: mem.cast[*void](moved), invoke: relay_transfer_fire }
        let (strip, strip_error) = document_tabs_styled(a, base + 1u64, t, label, group.documents, group.current, pick, close, move, g == active, strip_options)
        if strip_error != ok { ret (zero, strip_error) }
        strip_parts[0usize] = strip
        strip_parts[1usize] = widget.spacer(0u64, 1.0)
        let (menu, menu_error) = relay_submit(a, .GroupMenu, g, 0usize, change)
        if menu_error != ok { ret (zero, menu_error) }
        let (more, more_error) = control.glyph_button(a, base + 190u64, t, .MoreHoriz, "Group actions", menu, 32.0, t.tokens.sizes.icon_sm)
        if more_error != ok { ret (zero, more_error) }
        strip_parts[2usize] = more
        var head = style.defaults()
        head.width = style.Length { Px: share_w }
        head.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceVariant) }
        parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, head, strip_parts[0usize..3usize])
        var used = 1usize
        if group.crumbs.len != 0usize {
            let (located, located_error) = location_bar(a, base + 150u64, t, group.crumbs, g, change)
            if located_error != ok { ret (zero, located_error) }
            parts[used] = located
            used += 1usize
        }
        parts[3usize] = views[g]
        var view_style = style.defaults()
        view_style.width = style.Length { Px: share_w }
        view_style.height = style.Length { Flex: 1.0 }
        view_style.overflow = .Clip
        view_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
        parts[used] = widget.box(0u64, view_style, parts[3usize..4usize])
        used += 1usize
        let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
        if framed_error != ok { ret (zero, TooLarge) }
        framed[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, control.sized_style(share_w, share_h), parts[0usize..used])
        // The active group's keys.
        var held = framed[0usize]
        if g == active && group.documents.len > 0usize {
            let docs = group.documents.len
            let (keys, keys_error) = mem.alloc[widget.Shortcut](a, 16usize)
            if keys_error != ok { ret (zero, TooLarge) }
            var bound = 0usize
            var ctrl: input.Modifiers = zero
            ctrl.control = true
            var ctrl_shift = ctrl
            ctrl_shift.shift = true
            var alt: input.Modifiers = zero
            alt.alt = true
            var next = 0usize
            if group.current + 1usize < docs { next = group.current + 1usize }
            var previous = docs - 1usize
            if group.current > 0usize && group.current < docs { previous = group.current - 1usize }
            let (closing, closing_error) = relay_submit(a, .Close, g, group.current, change)
            let (forward, forward_error) = relay_submit(a, .Pick, g, next, change)
            let (backward, backward_error) = relay_submit(a, .Pick, g, previous, change)
            let (reopen, reopen_error) = relay_submit(a, .Reopen, g, 0usize, change)
            let (split, split_error) = relay_submit(a, .Split, g, 0usize, change)
            if closing_error != ok || forward_error != ok || backward_error != ok || reopen_error != ok || split_error != ok { ret (zero, TooLarge) }
            keys[0usize] = widget.Shortcut { key: 87u32, modifiers: ctrl, action: *closing }
            keys[1usize] = widget.Shortcut { key: 34u32, modifiers: ctrl, action: *forward }
            keys[2usize] = widget.Shortcut { key: 33u32, modifiers: ctrl, action: *backward }
            keys[3usize] = widget.Shortcut { key: 84u32, modifiers: ctrl_shift, action: *reopen }
            keys[4usize] = widget.Shortcut { key: 220u32, modifiers: ctrl, action: *split }
            bound = 5usize
            // A stale MRU list can name documents that no longer exist; the single-group path
            // guards the same way, so a Pick never carries an index the caller cannot use
            // (#127 item 7).
            if group.recent.len > 1usize && group.recent[1usize] < docs && group.recent[group.recent.len - 1usize] < docs {
                let (mru, mru_error) = relay_submit(a, .Pick, g, group.recent[1usize], change)
                let (lru, lru_error) = relay_submit(a, .Pick, g, group.recent[group.recent.len - 1usize], change)
                if mru_error != ok || lru_error != ok { ret (zero, TooLarge) }
                keys[bound] = widget.Shortcut { key: 9u32, modifiers: ctrl, action: *mru }
                keys[bound + 1usize] = widget.Shortcut { key: 9u32, modifiers: ctrl_shift, action: *lru }
                bound += 2usize
            }
            var place = 0usize
            while place < docs && place < 9usize {
                let (jump, jump_error) = relay_submit(a, .Pick, g, place, change)
                if jump_error != ok { ret (zero, jump_error) }
                keys[bound] = widget.Shortcut { key: 49u32 + u32(place), modifiers: alt, action: *jump }
                bound += 1usize
                place += 1usize
            }
            // A scope holds at most 8 shortcuts: nest one per 8.
            let (wraps, wraps_error) = mem.alloc[widget.Node](a, 3usize)
            if wraps_error != ok { ret (zero, TooLarge) }
            wraps[0usize] = framed[0usize]
            var from = 0usize
            var level = 0usize
            while from < bound {
                var upto = from + 8usize
                if upto > bound { upto = bound }
                wraps[level + 1usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: keys[from..upto], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), wraps[level..level + 1usize])
                level += 1usize
                from = upto
            }
            held = wraps[level]
        }
        let (named, named_error) = mem.alloc[widget.Node](a, 1usize)
        if named_error != ok { ret (zero, TooLarge) }
        named[0usize] = held
        var group_sem: widget.Semantics = zero
        group_sem.role = 2u8
        if group.current < group.documents.len { group_sem.label = group.documents[group.current].title }
        cells[count] = widget.semantics(base, group_sem, style.defaults(), named[0usize..1usize])
        // (D1273) A resizable group but the last carries the ResizablePane sash on
        // its end edge (keyed `base + 196`), at least 120 and leaving 120 for each
        // group after it.
        if resizing && g + 1usize < n_groups {
            resizes[g] = GroupResize { group: g, change: change }
            var own = share_h
            if across { own = share_w }
            var high = span - (120.0 + between) * f32(n_groups - 1usize - g)
            var k = 0usize
            while k < g {
                high -= options.sizes[k]
                k += 1usize
            }
            let (sashed, sashed_error) = control.pane_with_reserve(a, base + 195u64, t, "Group size", options.axis, own, 120.0, control.max_zero(high), 0u64, 0.0, widget.Change[f32] { ctx: mem.cast[*void](&resizes[g]), invoke: group_resize_fire }, cells[count], false)
            if sashed_error != ok { ret (zero, sashed_error) }
            cells[count] = sashed
        }
        count += 1usize
        g += 1usize
    }
    if gridded {
        // Two rows of two, a 1px line between the groups of a row and between rows.
        let rule = style.color(t.tokens, .OutlineVariant)
        let (grid_parts, grid_parts_error) = mem.alloc[widget.Node](a, 9usize)
        if grid_parts_error != ok { ret (zero, TooLarge) }
        var vertical = control.sized_style(1.0, share_h)
        vertical.background = paint.Brush { Solid: rule }
        var horizontal = control.sized_style(width, 1.0)
        horizontal.background = paint.Brush { Solid: rule }
        grid_parts[0usize] = cells[0usize]
        grid_parts[1usize] = widget.box(0u64, vertical, zero)
        grid_parts[2usize] = cells[1usize]
        grid_parts[3usize] = cells[2usize]
        grid_parts[4usize] = widget.box(0u64, vertical, zero)
        grid_parts[5usize] = cells[3usize]
        grid_parts[6usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), grid_parts[0usize..3usize])
        grid_parts[7usize] = widget.box(0u64, horizontal, zero)
        grid_parts[8usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), grid_parts[3usize..6usize])
        let (rows_parts, rows_parts_error) = mem.alloc[widget.Node](a, 3usize)
        if rows_parts_error != ok { ret (zero, TooLarge) }
        rows_parts[0usize] = grid_parts[6usize]
        rows_parts[1usize] = grid_parts[7usize]
        rows_parts[2usize] = grid_parts[8usize]
        single[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, ground, rows_parts[0usize..3usize])
        ret (widget.semantics(key, sem, style.defaults(), single[0usize..1usize]), ok)
    }
    single[0usize] = widget.flex(0u64, ui_layout.Flex { axis: options.axis, main: .Start, cross: .Start, gap: 0.0 }, ground, cells[0usize..count])
    ret (widget.semantics(key, sem, style.defaults(), single[0usize..1usize]), ok)
}

// ------------------------------------------------- productivity navigation (D853, P3-04)

// A wizard step (D974): its label, a second line ("Optional", or what needs
// fixing) and whether it needs attention.
type WizardStep = struct { label: str, note: str, attention: bool }

// The three wizard forms (D974, docs/ux/components/Wizard).
type WizardForm = enum u8 { Horizontal, Vertical, Compact }

// A wizard's options (D974): its form, whether it stands in a dialog, the last
// step's action ("Create project"; empty: "Finish"), and an optional step-pick
// path. With `pressable_steps`, completed and current steps can be revisited;
// `nonlinear` also makes upcoming steps reachable; `finishing` replaces the
// last action's label with its progress ring and disables competing actions.
// A dirty wizard routes Cancel through `request_discard`; `discard_open` shows
// the standard alert, whose Keep editing and Discard actions stay caller-owned.
type WizardOptions = struct { form: WizardForm, dialog: bool, finish_label: str, pressable_steps: bool, nonlinear: bool, step: widget.Change[usize], finishing: bool, dirty: bool, discard_open: bool, request_discard: widget.Submit, keep_editing: widget.Submit }

fn wizard_options() -> WizardOptions {
    var out: WizardOptions = zero
    ret out
}

// A wizard: the steps' names in a stepper, the current `content`, and a footer
// of Cancel (keyed `key + 1`), Back (`key + 2`, disabled on the first step) and
// Next (`key + 3`) or, on the last step, Finish (`key + 4`), the two disabled
// while `can_advance` is false; Enter is Next or Finish, Escape is Cancel. The
// page (keyed `key + 5`) is a group named by the step, the wizard a group named
// by its title at the current step of the count. Drawn as the v2 horizontal
// wizard of D974 below.
fn wizard(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, steps: []const str, current: usize, content: widget.Node, can_advance: bool, back: *const widget.Submit, next: *const widget.Submit, finish: *const widget.Submit, cancel: *const widget.Submit, width: f32, height: f32) -> (widget.Node, err) {
    let (named, named_error) = mem.alloc[WizardStep](a, steps.len)
    if named_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < steps.len {
        var step: WizardStep = zero
        step.label = steps[i]
        named[i] = step
        i += 1usize
    }
    let (made, made_error) = wizard_drawn(a, key, t, title, named[0usize..steps.len], current, content, can_advance, true, back, next, finish, cancel, wizard_options(), width, height)
    ret (made, made_error)
}

// v2 (D974, docs/ux/components/Wizard): the wizard of its specification, Next
// always enabled (the caller reports an invalid step through its `attention` and
// `note`) and Back hidden on the first step.
fn wizard_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, steps: []const WizardStep, current: usize, content: widget.Node, back: *const widget.Submit, next: *const widget.Submit, finish: *const widget.Submit, cancel: *const widget.Submit, options: WizardOptions, width: f32, height: f32) -> (widget.Node, err) {
    let (made, made_error) = wizard_drawn(a, key, t, title, steps, current, content, true, false, back, next, finish, cancel, options, width, height)
    ret (made, made_error)
}

type WizardMove = struct { action: widget.Submit, runtime: *widget.Runtime, focus: widget.Key }

fn wizard_move_fire(ctx: *void) -> err {
    let m = mem.cast[*WizardMove](ctx)
    let moved = widget.fire_submit(m.action)
    if moved != ok { ret moved }
    ret widget.focus_key(m.runtime, m.focus)
}

type WizardStepPick = struct { index: usize, pick: widget.Change[usize], runtime: *widget.Runtime, focus: widget.Key }

fn wizard_step_pick(ctx: *void, gesture: widget.Gesture) -> err {
    if gesture.tag != .Tap { ret ok }
    let p = mem.cast[*WizardStepPick](ctx)
    let picked = widget.fire_change[usize](p.pick, p.index)
    if picked != ok { ret picked }
    ret widget.focus_key(p.runtime, p.focus)
}

// One step of the stepper (D974): the 24 marker, then 8 on, the label over its
// note; a list item named with its state. When reachable it is a 32 (48 touch)
// pressable target keyed by the caller, with one roving stepper Tab stop.
fn wizard_step(a: *mem.Arena, key: widget.Key, t: *const control.Theme, step: *const WizardStep, index: usize, count: usize, current: usize, pressable: bool, focusable: bool, pick: *WizardStepPick) -> (widget.Node, err) {
    let done = index < current
    let now = index == current
    let primary = style.color(t.tokens, .Primary)
    let on_primary = style.color(t.tokens, .OnPrimary)
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let ink = style.color(t.tokens, .OnSurface)
    let (digits, digits_error) = mem.alloc[u8](a, 21usize)
    if digits_error != ok { ret (zero, TooLarge) }
    let digit_count = control.write_i64(digits, i64(index + 1usize))
    var number = control.text_options()
    number.role = .LabelMedium
    number.wrap = .None
    var marker = widget.box(0u64, control.sized_style(24.0, 24.0), zero)
    if step.attention {
        let (alert, alert_error) = control.icon_square(a, style.color(t.tokens, .Error), .Alert, 24.0)
        if alert_error != ok { ret (zero, alert_error) }
        marker = alert
    } else {
        let (inside, inside_error) = mem.alloc[widget.Node](a, 1usize)
        if inside_error != ok { ret (zero, TooLarge) }
        var disc = control.sized_style(24.0, 24.0)
        disc.radius = 12.0
        if done || now {
            disc.background = paint.Brush { Solid: primary }
            if done {
                let (tick, tick_error) = control.icon_square(a, on_primary, .Check, 18.0)
                if tick_error != ok { ret (zero, tick_error) }
                inside[0usize] = tick
            } else {
                let (said, said_error) = control.colored_text(a, 0u64, digits[0usize..digit_count], t, number, on_primary)
                if said_error != ok { ret (zero, said_error) }
                inside[0usize] = said
            }
        } else {
            disc.border = style.Border { width: 1.0, color: style.color(t.tokens, .Outline) }
            let (said, said_error) = control.colored_text(a, 0u64, digits[0usize..digit_count], t, number, muted)
            if said_error != ok { ret (zero, said_error) }
            inside[0usize] = said
        }
        marker = widget.aligned(0u64, .Center, .Center, disc, inside[0usize..1usize])
    }
    var caption = control.text_options()
    caption.role = .BodyMedium
    caption.wrap = .None
    var label_ink = ink
    if now { caption.role = .TitleSmall }
    if !done && !now && !step.attention { label_ink = muted }
    let (lines, lines_error) = mem.alloc[widget.Node](a, 2usize)
    if lines_error != ok { ret (zero, TooLarge) }
    let (label_node, label_error) = control.colored_text(a, 0u64, step.label, t, caption, label_ink)
    if label_error != ok { ret (zero, label_error) }
    lines[0usize] = label_node
    var line_count = 1usize
    if step.note.len > 0usize {
        var small = control.text_options()
        small.role = .BodySmall
        small.wrap = .None
        var note_ink = muted
        if step.attention { note_ink = style.color(t.tokens, .Error) }
        let (note_node, note_error) = control.colored_text(a, 0u64, step.note, t, small, note_ink)
        if note_error != ok { ret (zero, note_error) }
        lines[1usize] = note_node
        line_count = 2usize
    }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = marker
    parts[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), lines[0usize..line_count])
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, style.defaults(), parts[0usize..2usize])
    var named = step.label
    if done {
        let (finished, finished_error) = joined(a, step.label, ", completed")
        if finished_error != ok { ret (zero, finished_error) }
        named = finished
    }
    if step.attention {
        let (flagged, flagged_error) = joined(a, step.label, ", needs attention")
        if flagged_error != ok { ret (zero, flagged_error) }
        named = flagged
        if step.note.len > 0usize {
            let (said, said_error) = joined(a, flagged, ": ")
            if said_error != ok { ret (zero, said_error) }
            let (full, full_error) = joined(a, said, step.note)
            if full_error != ok { ret (zero, full_error) }
            named = full
        }
    }
    var sem: widget.Semantics = zero
    sem.role = 11u8
    sem.label = named
    sem.row = u32(index + 1usize)
    sem.row_count = u32(count)
    if now { sem.states = accessibility.STATE_CURRENT }
    if !pressable { ret (widget.semantics(0u64, sem, style.defaults(), held[0usize..1usize]), ok) }
    sem.actions = accessibility.ACTION_PRESS
    var hit = style.defaults()
    hit.min_height = style.Length { Px: 32.0 }
    if t.tokens.metrics.control_height > t.tokens.sizes.control_sm { hit.min_height = style.Length { Px: 48.0 } }
    let state = control.control_state(t, key, true, now)
    hit.background = paint.Brush { Solid: control.with_alpha(ink, control.state_opacity(t, state)) }
    hit.radius = t.tokens.radii.sm
    control.focus_look(t)
    let (region, region_error) = mem.alloc[widget.Node](a, 1usize)
    if region_error != ok { ret (zero, TooLarge) }
    region[0usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](pick), invoke: wizard_step_pick }, gestures: 1u8 | 4u8, enabled: true, focusable: focusable }, hit, held[0usize..1usize])
    ret (widget.semantics(0u64, sem, style.defaults(), region[0usize..1usize]), ok)
}

// v2 (D974, docs/ux/components/Wizard). Expanded, the wizard is `width` by
// `height` on `surface` (a dialog: `surface-container-high`, `radius-xl`): the
// `headline-small` title 24 in and 20 from the top, a level-1 heading; the
// stepper 24 in and 16 above and below; the content 24 in and 8 below it; the
// footer 24 in and 16 above and below, Cancel a text button at the start, Back
// outlined and Next (Finish, or the task's verb, on the last step) filled at the
// end, 8 apart. A step is its 24 marker -- upcoming a 1px `outline` ring round
// its `label-medium` number in `on-surface-variant`, current a `primary` disc
// with the number in `on-primary`, done the disc with a check, needing attention
// the 24 `error` alert -- then, 8 on, its `body-medium` label (`on-surface-variant`
// upcoming, `title-small` current, `on-surface` done) over an optional
// `body-small` note (`error` when the step needs attention). Horizontal steps
// stand in a row joined by connectors at least 16 long, 8 clear of each step, 1px
// `outline-variant` or 2px `primary` after a done step; vertical steps stand in
// a 240 column at the start, joined by 16 tall connectors under their markers.
// Compact, the wizard is full screen on `surface` under a v2 app bar (keyed
// `key + 6`) led by Back (`arrow-back`) or on the first step Close, "Step 2 of 4:
// Build" in `label-medium` `on-surface-variant` over a 4 tall `primary` bar
// (keyed `key + 8`) on `secondary-container`, the content 16 in, and Next
// full-width at the foot, 16 in. The stepper is a list of its steps, each named
// with its state ("Account, completed", "Build, needs attention: fix 1 field")
// and the current one Current. The content exposes its step name as a level-2
// heading keyed `key + 5`; successful Back and Next request it across rebuilds.
// At pointer density Alt+B and Alt+N invoke those same backward and forward
// paths. On the last step `finishing` keeps the primary button's width while an
// indeterminate 18 ring replaces its label and disables Back, Cancel, access
// keys, step picks and repeated Finish activation. Cancel, Escape and compact
// Close ask before discarding a dirty wizard.
// `legacy` keeps D853's contract: Back stays (disabled) on the first step and
// Next and Finish follow `can_advance`.
fn wizard_drawn(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, steps: []const WizardStep, current: usize, content: widget.Node, can_advance: bool, legacy: bool, back: *const widget.Submit, next: *const widget.Submit, finish: *const widget.Submit, cancel: *const widget.Submit, options: WizardOptions, width: f32, height: f32) -> (widget.Node, err) {
    if steps.len == 0usize || current >= steps.len { ret (zero, TooLarge) }
    let last = current + 1usize == steps.len
    let compact = options.form == .Compact
    let vertical = options.form == .Vertical
    let advancing = !legacy || can_advance
    let finishing = options.finishing && last
    let (moves, moves_error) = mem.alloc[WizardMove](a, 2usize)
    if moves_error != ok { ret (zero, TooLarge) }
    let (move_actions, move_actions_error) = mem.alloc[widget.Submit](a, 4usize)
    if move_actions_error != ok { ret (zero, TooLarge) }
    moves[0usize] = WizardMove { action: *back, runtime: t.runtime, focus: key + 5u64 }
    moves[1usize] = WizardMove { action: *next, runtime: t.runtime, focus: key + 5u64 }
    move_actions[0usize] = widget.Submit { ctx: mem.cast[*void](&moves[0usize]), invoke: wizard_move_fire }
    move_actions[1usize] = widget.Submit { ctx: mem.cast[*void](&moves[1usize]), invoke: wizard_move_fire }
    move_actions[2usize] = widget.Submit { ctx: zero, invoke: zero }
    move_actions[3usize] = *cancel
    if options.dirty { move_actions[3usize] = options.request_discard }
    if finishing { move_actions[3usize] = move_actions[2usize] }
    var pressable_count = 0usize
    if options.pressable_steps {
        pressable_count = current + 1usize
        if options.nonlinear { pressable_count = steps.len }
    }
    if finishing { pressable_count = 0usize }
    var step_tab_stop = current
    var focused_step = 0usize
    while focused_step < pressable_count {
        if widget.focus_within(t.runtime, key + 16u64 + u64(focused_step)) { step_tab_stop = focused_step }
        focused_step += 1usize
    }
    let (step_picks, step_picks_error) = mem.alloc[WizardStepPick](a, steps.len)
    if step_picks_error != ok { ret (zero, TooLarge) }
    let flat = style.Length { Px: 0.0 }
    var finish_label = options.finish_label
    if finish_label.len == 0usize { finish_label = "Finish" }
    // The stepper.
    let (items, items_error) = mem.alloc[widget.Node](a, 2usize * steps.len)
    if items_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    var i = 0usize
    while i < steps.len {
        let step_key = key + 16u64 + u64(i)
        step_picks[i] = WizardStepPick { index: i, pick: options.step, runtime: t.runtime, focus: step_key }
        let (made, made_error) = wizard_step(a, step_key, t, &steps[i], i, steps.len, current, i < pressable_count, i == step_tab_stop, &step_picks[i])
        if made_error != ok { ret (zero, made_error) }
        items[n] = made
        n += 1usize
        if i + 1usize < steps.len {
            var joint = style.defaults()
            var thick: f32 = 1.0
            joint.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
            if i < current {
                thick = 2.0
                joint.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
            }
            if vertical {
                joint.width = style.Length { Px: thick }
                joint.height = style.Length { Px: 16.0 }
                let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
                if held_error != ok { ret (zero, TooLarge) }
                held[0usize] = widget.box(0u64, joint, zero)
                items[n] = widget.aligned(0u64, .Center, .Center, control.sized_style(24.0, 16.0), held[0usize..1usize])
            } else {
                joint.height = style.Length { Px: thick }
                joint.width = style.Length { Flex: 1.0 }
                joint.min_width = style.Length { Px: 16.0 }
                items[n] = widget.box(0u64, joint, zero)
            }
            n += 1usize
        }
        i += 1usize
    }
    var list_sem: widget.Semantics = zero
    list_sem.role = 10u8
    list_sem.row_count = u32(steps.len)
    let (listed, listed_error) = mem.alloc[widget.Node](a, 1usize)
    if listed_error != ok { ret (zero, TooLarge) }
    var stepper_style = style.defaults()
    if vertical {
        stepper_style.width = style.Length { Px: 240.0 }
        stepper_style.padding = style.EdgeLengths { left: style.Length { Px: 24.0 }, top: style.Length { Px: 16.0 }, right: style.Length { Px: 24.0 }, bottom: style.Length { Px: 16.0 } }
        listed[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 4.0 }, stepper_style, items[0usize..n])
    } else {
        stepper_style.width = style.Length { Px: width }
        stepper_style.padding = style.EdgeLengths { left: style.Length { Px: 24.0 }, top: style.Length { Px: 16.0 }, right: style.Length { Px: 24.0 }, bottom: style.Length { Px: 16.0 } }
        listed[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, stepper_style, items[0usize..n])
    }
    var stepper = widget.semantics(0u64, list_sem, style.defaults(), listed[0usize..1usize])
    if pressable_count > 0usize {
        let (step_moves, step_moves_error) = mem.alloc[DestinationMove](a, 4usize)
        if step_moves_error != ok { ret (zero, TooLarge) }
        let (step_shortcuts, step_shortcuts_error) = mem.alloc[widget.Shortcut](a, 4usize)
        if step_shortcuts_error != ok { ret (zero, TooLarge) }
        var previous = 37u32
        var next_key = 39u32
        if vertical {
            previous = 38u32
            next_key = 40u32
        }
        step_moves[0usize] = DestinationMove { runtime: t.runtime, first: key + 16u64, count: pressable_count, backward: true, edge: false }
        step_moves[1usize] = DestinationMove { runtime: t.runtime, first: key + 16u64, count: pressable_count, backward: false, edge: false }
        step_moves[2usize] = DestinationMove { runtime: t.runtime, first: key + 16u64, count: pressable_count, backward: true, edge: true }
        step_moves[3usize] = DestinationMove { runtime: t.runtime, first: key + 16u64, count: pressable_count, backward: false, edge: true }
        step_shortcuts[0usize] = widget.Shortcut { key: previous, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&step_moves[0usize]), invoke: destination_move_fire } }
        step_shortcuts[1usize] = widget.Shortcut { key: next_key, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&step_moves[1usize]), invoke: destination_move_fire } }
        step_shortcuts[2usize] = widget.Shortcut { key: 36u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&step_moves[2usize]), invoke: destination_move_fire } }
        step_shortcuts[3usize] = widget.Shortcut { key: 35u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&step_moves[3usize]), invoke: destination_move_fire } }
        let (step_held, step_held_error) = mem.alloc[widget.Node](a, 1usize)
        if step_held_error != ok { ret (zero, TooLarge) }
        step_held[0usize] = stepper
        stepper = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: step_shortcuts[0usize..4usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), step_held[0usize..1usize])
    }
    // The page, growing.
    // (D1446, docs/ux/components/Wizard, motion) A step change slides the content
    // 8% of the page and fades it in from the direction of travel (from the end
    // going forward) over `duration-medium-1` on the emphasized curve: the step
    // index eases on the wizard (slot `key + 1048607`) and the content stands the
    // part still to come away. It always stands in its wrappers; reduced motion
    // changes at once.
    let step_shown = control.eased_emphasized(t, key, key + 1048607u64, f32(current), false, t.tokens.durations.medium1)
    var travel = f32(current) - step_shown
    if travel > 1.0 { travel = 1.0 }
    if travel < -1.0 { travel = -1.0 }
    var coming = travel
    if coming < 0.0 { coming = 0.0 - coming }
    var shift = travel * 0.08 * width
    if t.tokens.direction == .RightToLeft { shift = 0.0 - shift }
    let (body, body_error) = mem.alloc[widget.Node](a, 3usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[2usize] = content
    body[1usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: shift, y: 0.0 } }, style.defaults(), body[2usize..3usize])
    var arriving = style.defaults()
    arriving.opacity = 1.0 - coming
    body[0usize] = widget.box(0u64, arriving, body[1usize..2usize])
    var page = style.defaults()
    page.width = style.Length { Flex: 1.0 }
    if !vertical {
        page.width = style.Length { Px: width }
        page.height = style.Length { Flex: 1.0 }
    }
    page.overflow = .Clip
    var sides: f32 = 24.0
    if compact { sides = 16.0 }
    var page_top: f32 = 8.0
    if vertical { page_top = 16.0 }
    page.padding = style.EdgeLengths { left: style.Length { Px: sides }, top: style.Length { Px: page_top }, right: style.Length { Px: sides }, bottom: flat }
    var page_sem: widget.Semantics = zero
    page_sem.role = 25u8
    page_sem.label = steps[current].label
    page_sem.level = 2u8
    let page_node = widget.semantics(key + 5u64, page_sem, page, body[0usize..1usize])
    // The footer.
    var default_action: widget.Submit = zero
    var forward: *const widget.Submit = &move_actions[1usize]
    var forward_key = key + 3u64
    var forward_label = "Next"
    if last {
        forward = finish
        forward_key = key + 4u64
        forward_label = finish_label
    }
    if advancing && !finishing { default_action = *forward }
    let (foot, foot_error) = mem.alloc[widget.Node](a, 4usize)
    if foot_error != ok { ret (zero, TooLarge) }
    var f = 0usize
    var footer = style.defaults()
    footer.width = style.Length { Px: width }
    if compact {
        // Next full-width at the foot.
        let state = control.control_state(t, forward_key, advancing, false)
        var look = control.button_look(t, style.resolve(t.tokens, .Filled, state), advancing)
        look.min_width = control.max_zero(width - 32.0)
        look.min_height = t.tokens.sizes.control_md
        var caption = control.text_options()
        caption.role = .LabelLarge
        caption.wrap = .None
        var label_ink = look.foreground
        if finishing { label_ink.alpha = 0.0 }
        let (said, said_error) = control.colored_text(a, 0u64, forward_label, t, caption, label_ink)
        if said_error != ok { ret (zero, said_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = said
        var centre = style.defaults()
        centre.min_width = style.Length { Px: control.max_zero(width - 32.0 - 2.0 * look.padding) }
        var label_node = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, centre, held[0usize..1usize])
        if finishing {
            var inked = control.progress_options()
            inked.content = look.foreground
            let (ring, ring_error) = control.progress_ring_of(a, 0u64, t, forward_label, 0.0, true, t.tokens.sizes.icon_sm, inked)
            if ring_error != ok { ret (zero, ring_error) }
            let (loading, loading_error) = mem.alloc[widget.Node](a, 3usize)
            if loading_error != ok { ret (zero, TooLarge) }
            loading[0usize] = ring
            loading[1usize] = label_node
            loading[2usize] = widget.aligned(0u64, .Center, .Center, style.defaults(), loading[0usize..1usize])
            label_node = widget.stack(0u64, style.defaults(), loading[1usize..3usize])
        }
        var forward_action = forward
        if finishing { forward_action = &move_actions[2usize] }
        var forward_states = 0u32
        if finishing { forward_states = accessibility.STATE_BUSY }
        let (going, going_error) = control.pressable_states(a, forward_key, t, 3u8, forward_label, look, advancing, false, forward_states, 0u32, 0u64, forward_action, label_node)
        if going_error != ok { ret (zero, going_error) }
        foot[0usize] = going
        f = 1usize
        footer.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: flat, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 16.0 } }
    } else {
        var plain = control.button_options()
        plain.variant = .Plain
        plain.enabled = !finishing
        let (cancel_button, cancel_error) = control.button(a, key + 1u64, t, "Cancel", &move_actions[3usize], plain)
        if cancel_error != ok { ret (zero, cancel_error) }
        foot[0usize] = cancel_button
        foot[1usize] = widget.spacer(0u64, 1.0)
        f = 2usize
        if legacy || current > 0usize {
            var outlined = control.button_options()
            outlined.variant = .Outlined
            outlined.enabled = current > 0usize && !finishing
            let (back_button, back_error) = control.button(a, key + 2u64, t, "Back", &move_actions[0usize], outlined)
            if back_error != ok { ret (zero, back_error) }
            foot[f] = back_button
            f += 1usize
        }
        var filled = control.button_options()
        filled.enabled = advancing
        filled.loading = finishing
        var forward_action = forward
        if finishing { forward_action = &move_actions[2usize] }
        let (next_button, next_error) = control.button(a, forward_key, t, forward_label, forward_action, filled)
        if next_error != ok { ret (zero, next_error) }
        foot[f] = next_button
        f += 1usize
        let edge = style.Length { Px: 24.0 }
        let rim = style.Length { Px: 16.0 }
        footer.padding = style.EdgeLengths { left: edge, top: rim, right: edge, bottom: rim }
    }
    let footer_node = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, footer, foot[0usize..f])
    // The head, then the steps, the page and the footer.
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var p = 0usize
    if compact {
        var bar_options = app_bar_options()
        bar_options.back_label = "Close"
        bar_options.back = move_actions[3usize]
        bar_options.closing = true
        if current > 0usize {
            bar_options.back_label = "Back"
            bar_options.back = move_actions[0usize]
            bar_options.closing = false
        }
        if finishing {
            bar_options.back = move_actions[2usize]
            bar_options.back_disabled = true
        }
        var nothing: []const Action = zero
        let (bar, bar_error) = app_bar_of(a, key + 6u64, t, title, nothing, nothing, bar_options, width)
        if bar_error != ok { ret (zero, bar_error) }
        parts[p] = bar
        p += 1usize
        // "Step 2 of 4: Build" over the progress bar.
        let cap = steps[current].label.len + 48usize
        let (said, said_error) = mem.alloc[u8](a, cap)
        if said_error != ok { ret (zero, TooLarge) }
        var m = control.copy_text(said, "Step ")
        m += control.write_i64(said[m..cap], i64(current + 1usize))
        m += control.copy_text(said[m..cap], " of ")
        m += control.write_i64(said[m..cap], i64(steps.len))
        m += control.copy_text(said[m..cap], ": ")
        m += control.copy_text(said[m..cap], steps[current].label)
        var small = control.text_options()
        small.role = .LabelMedium
        small.wrap = .None
        let (step_words, step_words_error) = control.colored_text(a, 0u64, said[0usize..m], t, small, muted)
        if step_words_error != ok { ret (zero, step_words_error) }
        let span = control.max_zero(width - 32.0)
        let share = f32(current + 1usize) / f32(steps.len)
        var filled = control.sized_style(span * share, 4.0)
        filled.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
        filled.radius = 2.0
        let (fills, fills_error) = mem.alloc[widget.Node](a, 1usize)
        if fills_error != ok { ret (zero, TooLarge) }
        fills[0usize] = widget.box(0u64, filled, zero)
        var track = control.sized_style(span, 4.0)
        track.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) }
        track.radius = 2.0
        track.overflow = .Clip
        let (progress, progress_error) = mem.alloc[widget.Node](a, 2usize)
        if progress_error != ok { ret (zero, TooLarge) }
        progress[0usize] = step_words
        progress[1usize] = widget.box(key + 8u64, track, fills[0usize..1usize])
        var told = style.defaults()
        told.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 8.0 }, right: style.Length { Px: 16.0 }, bottom: flat }
        parts[p] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 8.0 }, told, progress[0usize..2usize])
        p += 1usize
        parts[p] = page_node
        p += 1usize
    } else {
        var heading = control.text_options()
        heading.role = .HeadlineSmall
        heading.wrap = .None
        heading.ellipsis = "..."
        heading.max_lines = 1u32
        let (title_node, title_error) = control.colored_text(a, 0u64, title, t, heading, style.color(t.tokens, .OnSurface))
        if title_error != ok { ret (zero, title_error) }
        let (titled, titled_error) = mem.alloc[widget.Node](a, 1usize)
        if titled_error != ok { ret (zero, TooLarge) }
        titled[0usize] = title_node
        var title_sem: widget.Semantics = zero
        title_sem.role = 25u8
        title_sem.label = title
        title_sem.level = 1u8
        var title_style = style.defaults()
        title_style.padding = style.EdgeLengths { left: style.Length { Px: 24.0 }, top: style.Length { Px: 20.0 }, right: style.Length { Px: 24.0 }, bottom: flat }
        parts[p] = widget.semantics(0u64, title_sem, title_style, titled[0usize..1usize])
        p += 1usize
        if vertical {
            let (middle, middle_error) = mem.alloc[widget.Node](a, 2usize)
            if middle_error != ok { ret (zero, TooLarge) }
            middle[0usize] = stepper
            middle[1usize] = page_node
            var middle_style = style.defaults()
            middle_style.width = style.Length { Px: width }
            middle_style.height = style.Length { Flex: 1.0 }
            parts[p] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, middle_style, middle[0usize..2usize])
            p += 1usize
        } else {
            parts[p] = stepper
            p += 1usize
            parts[p] = page_node
            p += 1usize
        }
    }
    parts[p] = footer_node
    p += 1usize
    var outer = control.sized_style(width, height)
    outer.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    if options.dialog && !compact {
        outer.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
        outer.radius = t.tokens.radii.xl
        outer.overflow = .Clip
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, outer, parts[0usize..p])
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 2usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    var shortcut_count = 0usize
    if t.tokens.metrics.control_height <= t.tokens.sizes.control_sm {
        var alt: input.Modifiers = zero
        alt.alt = true
        if current > 0usize && !finishing {
            shortcuts[shortcut_count] = widget.Shortcut { key: 66u32, modifiers: alt, action: move_actions[0usize] }
            shortcut_count += 1usize
        }
        if advancing && !finishing {
            shortcuts[shortcut_count] = widget.Shortcut { key: 78u32, modifiers: alt, action: *forward }
            shortcut_count += 1usize
        }
    }
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(key, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..shortcut_count], default_action: default_action, cancel_action: move_actions[3usize], keys: zero }, style.defaults(), column[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = title
    sem.row = u32(current + 1usize)
    sem.row_count = u32(steps.len)
    let wizard_node = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    if !options.dirty || !options.discard_open || finishing { ret (wizard_node, ok) }
    let (question, question_error) = joined(a, "Discard ", title)
    if question_error != ok { ret (zero, question_error) }
    let (prompt, prompt_error) = joined(a, question, "?")
    if prompt_error != ok { ret (zero, prompt_error) }
    let (buttons, buttons_error) = mem.alloc[overlay.DialogButton](a, 2usize)
    if buttons_error != ok { ret (zero, TooLarge) }
    buttons[0usize] = overlay.DialogButton { label: "Keep editing", action: options.keep_editing, kind: .Cancel }
    buttons[1usize] = overlay.DialogButton { label: "Discard", action: *cancel, kind: .Destructive }
    let (alert, alert_error) = overlay.alert_dialog(a, key + 10u64, t, prompt, "Your changes will be lost.", buttons[0usize..2usize], true)
    if alert_error != ok { ret (zero, alert_error) }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = wizard_node
    layers[1usize] = alert
    ret (widget.box(0u64, style.defaults(), layers[0usize..2usize]), ok)
}

// A pick of an index through a change, for a row.
type IndexPick = struct { index: usize, pick: widget.Change[usize] }

fn index_pick_fire(ctx: *void) -> err {
    let p = mem.cast[*IndexPick](ctx)
    ret widget.fire_change[usize](p.pick, p.index)
}

// The rows of a switcher or a palette: plain buttons keyed `first + index`, the
// active one filled and selected, each reporting its index through `pick`.
// v2 (D978, docs/ux/components/CommandPalette, WindowSwitcher): a row is 40 tall,
// 12 at its sides, `radius-sm`, its `body-medium` label in `on-surface`, centred
// in its height, under the `on-surface` state layer; the active one
// `secondary-container` with its label in `on-secondary-container`. A list item
// in the tree with its position, Selected when active.
fn choice_rows(a: *mem.Arena, first: widget.Key, t: *const control.Theme, names: []const str, categories: []const str, match_starts: []const usize, match_ends: []const usize, shortcuts: []const str, unavailable: []const str, active: usize, compact: bool, pick: widget.Change[usize]) -> ([]widget.Node, err) {
    var none: []widget.Node = zero
    let (rows, rows_error) = mem.alloc[widget.Node](a, names.len)
    if rows_error != ok { ret (none, TooLarge) }
    let (picks, picks_error) = mem.alloc[IndexPick](a, names.len)
    if picks_error != ok { ret (none, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, names.len)
    if actions_error != ok { ret (none, TooLarge) }
    let line = style.text_style(t.tokens, .BodyMedium).line_height
    var i = 0usize
    while i < names.len {
        picks[i] = IndexPick { index: i, pick: pick }
        actions[i] = widget.Submit { ctx: mem.cast[*void](&picks[i]), invoke: index_pick_fire }
        let row_key = first + u64(i)
        let enabled = unavailable.len != names.len || unavailable[i].len == 0usize
        let state = control.control_state(t, row_key, enabled, false)
        var fill = paint.rgba(0.0, 0.0, 0.0, 0.0)
        var ink = style.color(t.tokens, .OnSurface)
        if i == active && enabled && !compact {
            fill = style.color(t.tokens, .SecondaryContainer)
            ink = style.color(t.tokens, .OnSecondaryContainer)
            if t.tokens.profile == .CupertinoLike {
                fill = style.hex_raw(looks_y86.row_select(t.tokens.palette == .Dark))
                ink = style.hex_raw(0xFFFFFFu32)
            }
        }
        var look = style.resolve(t.tokens, .Plain, state)
        look.background = style.layer(fill, ink, control.state_opacity(t, state))
        look.foreground = ink
        look.border_width = 0.0
        look.opacity = 1.0
        look.radius = t.tokens.radii.sm
        look.custom_padding = true
        look.padding = 12.0
        var row_height: f32 = 40.0
        if compact { row_height = 48.0 }
        look.padding_y = control.max_zero((row_height - line) * 0.5)
        look.min_height = row_height
        look.min_width = 24.0
        if !enabled { look.opacity = t.tokens.states.disabled_content }
        var caption = control.text_options()
        caption.role = .BodyMedium
        caption.wrap = .None
        var name_node: widget.Node = zero
        let matched = match_starts.len == names.len && match_ends.len == names.len && match_starts[i] < match_ends[i] && match_ends[i] <= names[i].len
        if matched {
            let (runs, runs_error) = mem.alloc[widget.Node](a, 5usize)
            if runs_error != ok { ret (none, TooLarge) }
            var strong = caption
            strong.role = .TitleSmall
            var match_ink = style.color(t.tokens, .Primary)
            if i == active { match_ink = ink }
            var before_text = names[i][0usize..match_starts[i]]
            var before_gap: f32 = 0.0
            if before_text.len > 0usize && before_text[before_text.len - 1usize] == 32u8 {
                before_text = before_text[0usize..before_text.len - 1usize]
                before_gap = 4.0
            }
            var after_text = names[i][match_ends[i]..names[i].len]
            var after_gap: f32 = 0.0
            if after_text.len > 0usize && after_text[0usize] == 32u8 {
                after_text = after_text[1usize..after_text.len]
                after_gap = 4.0
            }
            let (before, before_error) = control.colored_text(a, 0u64, before_text, t, caption, ink)
            let (hit, hit_error) = control.colored_text(a, 0u64, names[i][match_starts[i]..match_ends[i]], t, strong, match_ink)
            let (after, after_error) = control.colored_text(a, 0u64, after_text, t, caption, ink)
            if before_error != ok { ret (none, before_error) }
            if hit_error != ok { ret (none, hit_error) }
            if after_error != ok { ret (none, after_error) }
            var empty_children: []const widget.Node = zero
            runs[0usize] = before
            runs[1usize] = widget.box(0u64, control.sized_style(before_gap, 0.0), empty_children)
            runs[2usize] = hit
            runs[3usize] = widget.box(0u64, control.sized_style(after_gap, 0.0), empty_children)
            runs[4usize] = after
            name_node = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), runs[0usize..5usize])
        } else {
            let (plain_name, name_error) = control.colored_text(a, 0u64, names[i], t, caption, ink)
            if name_error != ok { ret (none, name_error) }
            name_node = plain_name
        }
        var said = name_node
        var semantic_label = names[i]
        if categories.len == names.len && categories[i].len > 0usize {
            let (category_label, category_error) = string.concat(a, categories[i], ":")
            if category_error != ok { ret (none, TooLarge) }
            let (category_space, category_space_error) = string.concat(a, category_label, " ")
            if category_space_error != ok { ret (none, TooLarge) }
            let (full_label, full_label_error) = string.concat(a, category_space, names[i])
            if full_label_error != ok { ret (none, TooLarge) }
            semantic_label = full_label
            var category_ink = style.color(t.tokens, .OnSurfaceVariant)
            if i == active { category_ink = ink }
            let (category_node, category_node_error) = control.colored_text(a, 0u64, category_label, t, caption, category_ink)
            if category_node_error != ok { ret (none, category_node_error) }
            let (caption_parts, caption_parts_error) = mem.alloc[widget.Node](a, 2usize)
            if caption_parts_error != ok { ret (none, TooLarge) }
            caption_parts[0usize] = category_node
            caption_parts[1usize] = name_node
            said = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), caption_parts[0usize..2usize])
        }
        var trailing: widget.Node = zero
        var has_trailing = false
        if !enabled {
            var reason_options = caption
            reason_options.role = .BodySmall
            let (reason, reason_error) = control.colored_text(a, 0u64, unavailable[i], t, reason_options, style.color(t.tokens, .OnSurfaceVariant))
            if reason_error != ok { ret (none, reason_error) }
            trailing = reason
            has_trailing = true
        } else if !compact && shortcuts.len == names.len && shortcuts[i].len > 0usize {
            let (caps, caps_error) = control.compact_key_caps(a, t, shortcuts[i])
            if caps_error != ok { ret (none, caps_error) }
            trailing = caps
            has_trailing = true
            let (spoken_prefix, spoken_prefix_error) = string.concat(a, semantic_label, ", ")
            if spoken_prefix_error != ok { ret (none, TooLarge) }
            let (spoken, spoken_error) = string.concat(a, spoken_prefix, shortcuts[i])
            if spoken_error != ok { ret (none, TooLarge) }
            semantic_label = spoken
        }
        if has_trailing {
            let (row_parts, row_parts_error) = mem.alloc[widget.Node](a, 2usize)
            if row_parts_error != ok { ret (none, TooLarge) }
            row_parts[0usize] = said
            row_parts[1usize] = trailing
            var spread = style.defaults()
            spread.width = style.Length { Percent: 100.0 }
            said = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .SpaceBetween, cross: .Center, gap: 12.0 }, spread, row_parts[0usize..2usize])
        }
        let (made, made_error) = control.pressable(a, row_key, t, 3u8, semantic_label, look, enabled, false, &actions[i], said)
        if made_error != ok { ret (none, made_error) }
        var stretched = made
        stretched.style.width = style.Length { Percent: 100.0 }
        var entry: widget.Semantics = zero
        entry.role = accessibility.ROLE_OPTION
        entry.label = semantic_label
        entry.row = u32(i + 1usize)
        entry.row_count = u32(names.len)
        if i == active { entry.states = accessibility.STATE_SELECTED }
        if !enabled {
            entry.states = entry.states | accessibility.STATE_DISABLED
            entry.hint = unavailable[i]
        }
        let (wrapped, wrapped_error) = mem.alloc[widget.Node](a, 1usize)
        if wrapped_error != ok { ret (none, TooLarge) }
        wrapped[0usize] = stretched
        var full = style.defaults()
        full.width = style.Length { Percent: 100.0 }
        rows[i] = widget.semantics(0u64, entry, full, wrapped[0usize..1usize])
        i += 1usize
    }
    ret (rows[0usize..names.len], ok)
}

// The Up and Down shortcuts moving `active` through `activate`, Enter picking
// it and, when `close` is set, Delete closing it; v2 (D978), wrapping at the
// ends.
fn choice_scope(a: *mem.Arena, key: widget.Key, count: usize, active: usize, runnable: bool, activate: widget.Change[usize], pick: widget.Change[usize], close: widget.Change[usize], dismiss: *const widget.Submit, content: widget.Node) -> (widget.Node, err) {
    let (moves, moves_error) = mem.alloc[IndexPick](a, 4usize)
    if moves_error != ok { ret (zero, TooLarge) }
    var previous = active
    if active > 0usize { previous = active - 1usize }
    if active == 0usize && count > 0usize { previous = count - 1usize }
    var next = 0usize
    if active + 1usize < count { next = active + 1usize }
    moves[0usize] = IndexPick { index: previous, pick: activate }
    moves[1usize] = IndexPick { index: next, pick: activate }
    moves[2usize] = IndexPick { index: active, pick: pick }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 3usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    shortcuts[0usize] = widget.Shortcut { key: 38u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&moves[0usize]), invoke: index_pick_fire } }
    shortcuts[1usize] = widget.Shortcut { key: 40u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&moves[1usize]), invoke: index_pick_fire } }
    var shortcut_count = 2usize
    if active < count && widget.change_set[usize](close.invoke) {
        moves[3usize] = IndexPick { index: active, pick: close }
        shortcuts[2usize] = widget.Shortcut { key: 46u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&moves[3usize]), invoke: index_pick_fire } }
        shortcut_count = 3usize
    }
    var default_action: widget.Submit = zero
    if count > 0usize && runnable { default_action = widget.Submit { ctx: mem.cast[*void](&moves[2usize]), invoke: index_pick_fire } }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = content
    ret (widget.scope(key, widget.Scope { traps_focus: true, shortcuts: shortcuts[0usize..shortcut_count], default_action: default_action, cancel_action: *dismiss, keys: zero }, style.defaults(), body[0usize..1usize]), ok)
}

// A modal panel holding `content` (keyed `key`), Escape and a press outside
// firing `dismiss`; a modal dialog in the tree named `label`.
// v2 (D978): `surface-container-high`, `radius-xl`, elevation 3, no border, no
// padding, `width` wide, top-centred 64 below the window's top; over a `scrim`
// at 32% across the window when `dimmed`.
fn centred_modal(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, content: widget.Node, dismiss: *const widget.Submit, width: f32, dimmed: bool) -> (widget.Node, err) {
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = content
    var options = control.surface_options(t)
    options.background = .SurfaceContainerHigh
    options.elevation = 3u8
    options.radius = t.tokens.radii.xl
    options.padding = 0.0
    var panel = control.surface_style(t, options)
    // Cupertino: the shadow has no blur here, so a 3 pt offset reads as a hard band; one point at low strength reads as the panel's edge.
    if t.tokens.profile == .CupertinoLike { panel.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 1.0 }, color: paint.rgba(0.0, 0.0, 0.0, looks_y87.edge_shadow(t.tokens.palette == .Dark)) } }
    panel.width = style.Length { Px: width }
    let (boxed, boxed_error) = mem.alloc[widget.Node](a, 1usize)
    if boxed_error != ok { ret (zero, TooLarge) }
    boxed[0usize] = widget.box(0u64, panel, body[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 23u8
    sem.label = label
    sem.states = accessibility.STATE_MODAL
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.semantics(0u64, sem, style.defaults(), boxed[0usize..1usize])
    // (D1432, docs/ux/components/CommandPalette and WindowSwitcher, motion) It
    // comes in over `duration-short-4` on the emphasized-decelerate curve from
    // its first build (`overlay.appeared_share`): the dimmed palette fades and
    // moves down 8 into place over its fading scrim, the undimmed switcher fades
    // and scales up from 95%.
    let arrived = overlay.appeared_share(t, key, t.tokens.durations.short4)
    if dimmed {
        let (dropped, dropped_error) = overlay.slid_in(a, t, framed[0usize], arrived, 8.0)
        if dropped_error != ok { ret (zero, dropped_error) }
        framed[0usize] = dropped
    } else {
        let (scaled, scaled_error) = overlay.scaled_in(a, t, framed[0usize], arrived, 0.95)
        if scaled_error != ok { ret (zero, scaled_error) }
        framed[0usize] = scaled
    }
    let top = widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .TopCenter, offset: geometry.Point { x: 0.0, y: 64.0 }, modal: true, dismiss: *dismiss }, style.defaults(), framed[0usize..1usize])
    if !dimmed { ret (top, ok) }
    let (made, made_error) = overlay.with_scrim_share(a, t, top, arrived)
    ret (made, made_error)
}

fn compact_modal(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, content: widget.Node, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = content
    var full = style.defaults()
    full.width = style.Length { Percent: 100.0 }
    full.height = style.Length { Percent: 100.0 }
    full.background = paint.Brush { Solid: style.color(t.tokens, .Surface) }
    let (boxed, boxed_error) = mem.alloc[widget.Node](a, 1usize)
    if boxed_error != ok { ret (zero, TooLarge) }
    boxed[0usize] = widget.box(0u64, full, body[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 23u8
    sem.label = label
    sem.states = accessibility.STATE_MODAL
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.semantics(0u64, sem, style.defaults(), boxed[0usize..1usize])
    ret (widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: true, dismiss: *dismiss }, style.defaults(), framed[0usize..1usize]), ok)
}

// A window switcher: the application's windows or documents by name in a modal
// panel in the middle of the window while `open`, the active one filled; Up and
// Down move the active one through `activate` (the caller keeps it), Enter and a
// tap pick through `pick`, Escape and a press outside fire `dismiss`. The rows
// are keyed `key + 2 + index`, the scope `key + 1`. The caller opens it from
// whatever chord its host lets it hear.
// v2 (D978, docs/ux/components/WindowSwitcher, list form): the panel of
// `centred_modal`, no scrim, the rows 4 above and below and 8 at the sides.
fn window_switcher(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, names: []const str, active: usize, open: bool, activate: widget.Change[usize], pick: widget.Change[usize], dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    let (made, made_error) = window_switcher_closable(a, key, t, label, names, active, open, activate, pick, zero, dismiss, width)
    ret (made, made_error)
}

fn window_switcher_closable(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, names: []const str, active: usize, open: bool, activate: widget.Change[usize], pick: widget.Change[usize], close: widget.Change[usize], dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var no_categories: []const str = zero
    var no_shortcuts: []const str = zero
    var no_matches: []const usize = zero
    let (rows, rows_error) = choice_rows(a, key + 2u64, t, names, no_categories, no_matches, no_matches, no_shortcuts, no_shortcuts, active, false, pick)
    if rows_error != ok { ret (zero, rows_error) }
    var inset = style.defaults()
    inset.padding = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: style.Length { Px: 4.0 }, right: style.Length { Px: 8.0 }, bottom: style.Length { Px: 4.0 } }
    let column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, inset, rows)
    let (list_body, list_body_error) = mem.alloc[widget.Node](a, 1usize)
    if list_body_error != ok { ret (zero, TooLarge) }
    list_body[0usize] = column
    var list_sem: widget.Semantics = zero
    list_sem.role = accessibility.ROLE_LISTBOX
    list_sem.label = label
    list_sem.row_count = u32(names.len)
    if active < names.len { list_sem.active = key + 2u64 + u64(active) }
    let list = widget.semantics(0u64, list_sem, style.defaults(), list_body[0usize..1usize])
    let (scoped, scoped_error) = choice_scope(a, key + 1u64, names.len, active, true, activate, pick, close, dismiss, list)
    if scoped_error != ok { ret (zero, scoped_error) }
    let (made, made_error) = centred_modal(a, key, t, label, scoped, dismiss, width, false)
    ret (made, made_error)
}

type SwitcherItem = struct { name: str, context: str, state: str, thumbnail: scene.TextureId }

// The caller-owned Ctrl+Tab hold lifecycle. Feed host events through
// `switcher_hold_event`, then build `window_switcher_grid_held`: the first chord
// selects the previous MRU item without drawing, another Tab steps (Shift goes
// back), the panel appears after 200ms, modifier release picks, and Escape or
// window blur cancels.
type SwitcherHold = struct { started: time.Instant, holding: bool }

fn switcher_hold_event(hold: *SwitcherHold, runtime: *widget.Runtime, event: input.Event, count: usize, current: usize, activate: widget.Change[usize], pick: widget.Change[usize], dismiss: *const widget.Submit) -> (bool, err) {
    switch event {
    case .KeyDown as k:
        let code = widget.key_code(k.key.physical)
        if code == 27u32 && hold.holding {
            hold.holding = false
            ret (true, widget.fire_submit(*dismiss))
        }
        if code != 9u32 || !k.modifiers.control || count <= 1usize { ret (false, ok) }
        var next = current
        if !hold.holding {
            hold.holding = true
            hold.started = widget.frame_time(runtime)
            next = 1usize
            if k.modifiers.shift { next = count - 1usize }
        } else if k.modifiers.shift {
            if next == 0usize { next = count - 1usize } else { next -= 1usize }
        } else {
            next += 1usize
            if next >= count { next = 0usize }
        }
        widget.request_animation_frame(runtime)
        ret (true, widget.fire_change[usize](activate, next))
    case .KeyUp as k:
        if !hold.holding || k.modifiers.control { ret (false, ok) }
        hold.holding = false
        ret (true, widget.fire_change[usize](pick, current))
    case .Blur as w:
        if !hold.holding { ret (false, ok) }
        hold.holding = false
        ret (true, widget.fire_submit(*dismiss))
    default:
        ret (false, ok)
    }
}

fn switcher_hold_open(hold: *const SwitcherHold, runtime: *widget.Runtime) -> bool {
    if !hold.holding { ret false }
    let elapsed = widget.frame_time(runtime).nanos - hold.started.nanos
    if elapsed < 200000000i64 {
        widget.request_animation_frame(runtime)
        ret false
    }
    ret true
}

fn switcher_item_label(a: *mem.Arena, item: SwitcherItem) -> (str, err) {
    var label = item.name
    if item.context.len > 0usize {
        let (prefix, prefix_error) = string.concat(a, label, ", ")
        if prefix_error != ok { ret ("", TooLarge) }
        let (full_label, full_label_error) = string.concat(a, prefix, item.context)
        if full_label_error != ok { ret ("", TooLarge) }
        label = full_label
    }
    if item.state.len > 0usize {
        let (prefix, prefix_error) = string.concat(a, label, ", ")
        if prefix_error != ok { ret ("", TooLarge) }
        let (full_label, full_label_error) = string.concat(a, prefix, item.state)
        if full_label_error != ok { ret ("", TooLarge) }
        label = full_label
    }
    ret (label, ok)
}

fn switcher_item_detail(a: *mem.Arena, item: SwitcherItem) -> (str, err) {
    if item.context.len == 0usize { ret (item.state, ok) }
    if item.state.len == 0usize { ret (item.context, ok) }
    let (prefix, prefix_error) = string.concat(a, item.context, ", ")
    if prefix_error != ok { ret ("", TooLarge) }
    let (detail, detail_error) = string.concat(a, prefix, item.state)
    if detail_error != ok { ret ("", TooLarge) }
    ret (detail, ok)
}

fn switcher_grid_rows(a: *mem.Arena, first: widget.Key, t: *const control.Theme, items: []const SwitcherItem, active: usize, pick: widget.Change[usize], close: widget.Change[usize]) -> ([]widget.Node, err) {
    var none: []widget.Node = zero
    let (tiles, tiles_error) = mem.alloc[widget.Node](a, items.len)
    if tiles_error != ok { ret (none, TooLarge) }
    let (picks, picks_error) = mem.alloc[IndexPick](a, items.len)
    if picks_error != ok { ret (none, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, items.len)
    if actions_error != ok { ret (none, TooLarge) }
    let (closes, closes_error) = mem.alloc[TabClose](a, items.len)
    if closes_error != ok { ret (none, TooLarge) }
    let (close_actions, close_actions_error) = mem.alloc[widget.Submit](a, items.len)
    if close_actions_error != ok { ret (none, TooLarge) }
    let closable = widget.change_set[usize](close.invoke)
    var i = 0usize
    while i < items.len {
        picks[i] = IndexPick { index: i, pick: pick }
        actions[i] = widget.Submit { ctx: mem.cast[*void](&picks[i]), invoke: index_pick_fire }
        let row_key = first + u64(i)
        let close_key = first + 1024u64 + u64(i)
        var ink = style.color(t.tokens, .OnSurface)
        var fill = paint.rgba(0.0, 0.0, 0.0, 0.0)
        if i == active {
            ink = style.color(t.tokens, .OnSecondaryContainer)
            fill = style.color(t.tokens, .SecondaryContainer)
        }
        let (content, content_error) = mem.alloc[widget.Node](a, 2usize)
        if content_error != ok { ret (none, TooLarge) }
        let has_thumbnail = items[i].thumbnail.slot != 0u32 || items[i].thumbnail.generation != 0u32
        var picture: widget.Node = zero
        if has_thumbnail {
            let (image_node, image_error) = control.image(a, 0u64, items[i].thumbnail, 120.0, 84.0, .Cover, "")
            if image_error != ok { ret (none, image_error) }
            picture = image_node
        } else {
            picture = widget.box(0u64, control.sized_style(120.0, 84.0), zero)
        }
        let (picture_body, picture_body_error) = mem.alloc[widget.Node](a, 1usize)
        if picture_body_error != ok { ret (none, TooLarge) }
        picture_body[0usize] = picture
        var frame = control.sized_style(120.0, 84.0)
        frame.background = paint.Brush { Solid: style.color(t.tokens, .Surface) }
        frame.border = style.Border { width: t.tokens.sizes.divider, color: style.color(t.tokens, .OutlineVariant) }
        frame.radius = t.tokens.radii.sm
        frame.overflow = .Clip
        content[0usize] = widget.box(0u64, frame, picture_body[0usize..1usize])
        let (caption, caption_error) = mem.alloc[widget.Node](a, 2usize)
        if caption_error != ok { ret (none, TooLarge) }
        let (icon, icon_error) = control.icon_square(a, ink, .Picture, 16.0)
        if icon_error != ok { ret (none, icon_error) }
        caption[0usize] = icon
        var words = control.text_options()
        words.role = .BodySmall
        words.wrap = .None
        words.ellipsis = "…"
        let (name, name_error) = control.colored_text(a, 0u64, items[i].name, t, words, ink)
        if name_error != ok { ret (none, name_error) }
        caption[1usize] = name
        content[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, style.defaults(), caption[0usize..2usize])
        let face = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 8.0 }, style.defaults(), content[0usize..2usize])
        var look = style.resolve(t.tokens, .Plain, control.control_state(t, row_key, true, false))
        look.background = style.layer(fill, ink, control.state_opacity(t, control.control_state(t, row_key, true, false)))
        look.foreground = ink
        look.border_width = 0.0
        if i == active {
            look.border_width = 3.0
            look.border = style.color(t.tokens, .FocusRing)
        }
        look.radius = t.tokens.radii.md
        look.custom_padding = true
        look.padding = 8.0
        look.padding_y = 8.0
        look.min_width = 136.0
        look.min_height = 120.0
        let (semantic_label, semantic_label_error) = switcher_item_label(a, items[i])
        if semantic_label_error != ok { ret (none, semantic_label_error) }
        let (pressed, pressed_error) = control.pressable(a, row_key, t, 3u8, semantic_label, look, true, false, &actions[i], face)
        if pressed_error != ok { ret (none, pressed_error) }
        var tile = pressed
        if closable {
            let state = control.control_state(t, row_key, true, false)
            let close_state = control.control_state(t, close_key, true, false)
            if state.hovered || close_state.hovered || close_state.focus_visible {
                closes[i] = TabClose { index: i, close: close }
                close_actions[i] = widget.Submit { ctx: mem.cast[*void](&closes[i]), invoke: tab_close_fire }
                let (close_name, close_name_error) = joined(a, "Close ", items[i].name)
                if close_name_error != ok { ret (none, close_name_error) }
                let close_ink = style.color(t.tokens, .OnSurface)
                let (close_icon, close_icon_error) = control.icon_square(a, close_ink, .Cross, 14.0)
                if close_icon_error != ok { ret (none, close_icon_error) }
                var close_look = style.resolve(t.tokens, .Plain, close_state)
                close_look.background = style.layer(style.color(t.tokens, .SurfaceContainerHighest), close_ink, control.state_opacity(t, close_state))
                close_look.foreground = close_ink
                close_look.border_width = 0.0
                close_look.radius = 12.0
                close_look.custom_padding = true
                close_look.padding = 5.0
                close_look.padding_y = 5.0
                close_look.min_width = 24.0
                close_look.min_height = 24.0
                let (button, button_error) = control.pressable(a, close_key, t, 3u8, close_name, close_look, true, false, &close_actions[i], close_icon)
                if button_error != ok { ret (none, button_error) }
                let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
                if layers_error != ok { ret (none, TooLarge) }
                layers[0usize] = pressed
                let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
                if held_error != ok { ret (none, TooLarge) }
                held[0usize] = button
                layers[1usize] = widget.positioned(0u64, 108.0, 4.0, style.defaults(), held[0usize..1usize])
                tile = widget.stack(0u64, control.sized_style(136.0, 120.0), layers[0usize..2usize])
            }
        }
        let (wrapped, wrapped_error) = mem.alloc[widget.Node](a, 1usize)
        if wrapped_error != ok { ret (none, TooLarge) }
        wrapped[0usize] = tile
        var sem: widget.Semantics = zero
        sem.role = accessibility.ROLE_OPTION
        sem.label = semantic_label
        sem.row = u32(i + 1usize)
        sem.row_count = u32(items.len)
        if i == active { sem.states = accessibility.STATE_SELECTED }
        tiles[i] = widget.semantics(0u64, sem, style.defaults(), wrapped[0usize..1usize])
        i += 1usize
    }
    ret (tiles, ok)
}

fn window_switcher_grid(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const SwitcherItem, active: usize, open: bool, activate: widget.Change[usize], pick: widget.Change[usize], dismiss: *const widget.Submit) -> (widget.Node, err) {
    let (made, made_error) = window_switcher_grid_closable(a, key, t, label, items, active, open, activate, pick, zero, dismiss)
    ret (made, made_error)
}

fn window_switcher_grid_closable(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const SwitcherItem, active: usize, open: bool, activate: widget.Change[usize], pick: widget.Change[usize], close: widget.Change[usize], dismiss: *const widget.Submit) -> (widget.Node, err) {
    if !open || items.len <= 1usize { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (tiles, tiles_error) = switcher_grid_rows(a, key + 2u64, t, items, active, pick, close)
    if tiles_error != ok { ret (zero, tiles_error) }
    var columns = items.len
    if columns > 6usize { columns = 6usize }
    let inner_width = f32(columns) * 136.0 + f32(columns - 1usize) * 8.0
    var grid_style = style.defaults()
    grid_style.width = style.Length { Px: inner_width }
    let grid = widget.wrap(0u64, ui_layout.Wrap { axis: .Horizontal, main_gap: 8.0, cross_gap: 8.0 }, grid_style, tiles)
    let (list_body, list_body_error) = mem.alloc[widget.Node](a, 1usize)
    if list_body_error != ok { ret (zero, TooLarge) }
    list_body[0usize] = grid
    var list_sem: widget.Semantics = zero
    list_sem.role = accessibility.ROLE_LISTBOX
    list_sem.label = label
    list_sem.row_count = u32(items.len)
    if active < items.len { list_sem.active = key + 2u64 + u64(active) }
    let list = widget.semantics(0u64, list_sem, style.defaults(), list_body[0usize..1usize])
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = list
    var part_count = 1usize
    if active < items.len {
        var title = control.text_options()
        title.role = .TitleSmall
        title.wrap = .None
        let (name, name_error) = control.colored_text(a, 0u64, items[active].name, t, title, style.color(t.tokens, .OnSurface))
        if name_error != ok { ret (zero, name_error) }
        let (detail_parts, detail_parts_error) = mem.alloc[widget.Node](a, 2usize)
        if detail_parts_error != ok { ret (zero, TooLarge) }
        detail_parts[0usize] = name
        let (detail, detail_error) = switcher_item_detail(a, items[active])
        if detail_error != ok { ret (zero, detail_error) }
        var small = control.text_options()
        small.role = .BodySmall
        small.wrap = .None
        let (context, context_error) = control.colored_text(a, 0u64, detail, t, small, style.color(t.tokens, .OnSurfaceVariant))
        if context_error != ok { ret (zero, context_error) }
        detail_parts[1usize] = context
        var detail_style = style.defaults()
        detail_style.width = style.Length { Percent: 100.0 }
        parts[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .SpaceBetween, cross: .Center, gap: 12.0 }, detail_style, detail_parts[0usize..2usize])
        part_count = 2usize
    }
    var panel = control.surface_style(t, control.surface_options(t))
    panel.width = style.Length { Px: inner_width + 32.0 }
    panel.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 16.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 16.0 } }
    panel.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
    panel.border.width = 0.0
    panel.radius = t.tokens.radii.xl
    panel.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 3.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[3usize]) }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 12.0 }, panel, parts[0usize..part_count])
    let (scoped, scoped_error) = choice_scope(a, key + 1u64, items.len, active, true, activate, pick, close, dismiss, content)
    if scoped_error != ok { ret (zero, scoped_error) }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = scoped
    var sem: widget.Semantics = zero
    sem.role = 23u8
    sem.label = label
    sem.states = accessibility.STATE_MODAL
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = widget.semantics(0u64, sem, style.defaults(), body[0usize..1usize])
    let lifted = widget.overlay(key, widget.Overlay { anchor: 0u64, placement: .Center, offset: zero, modal: true, dismiss: *dismiss }, style.defaults(), framed[0usize..1usize])
    let (made, made_error) = overlay.with_scrim(a, t, lifted)
    ret (made, made_error)
}

fn window_switcher_grid_held(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const SwitcherItem, active: usize, hold: *const SwitcherHold, activate: widget.Change[usize], pick: widget.Change[usize], close: widget.Change[usize], dismiss: *const widget.Submit) -> (widget.Node, err) {
    let open = items.len > 1usize && switcher_hold_open(hold, t.runtime)
    let (made, made_error) = window_switcher_grid_closable(a, key, t, label, items, active, open, activate, pick, close, dismiss)
    ret (made, made_error)
}

type PaletteMode = enum u8 { Commands, Files, Symbols, Line }
type PaletteCommand = struct { name: str, group: str, category: str, match_start: usize, match_end: usize, shortcut: str, unavailable: str, recency: u32 }

type PaletteRanked = struct { command: PaletteCommand, source: usize, score: u64 }
type PaletteIndexMap = struct { indices: []const usize, change: widget.Change[usize] }

fn palette_mapped_change(ctx: *void, index: usize) -> err {
    let mapped = mem.cast[*PaletteIndexMap](ctx)
    if index >= mapped.indices.len { ret ok }
    ret widget.fire_change[usize](mapped.change, mapped.indices[index])
}

fn palette_prefix(haystack: str, needle: str) -> bool {
    ret needle.len > 0usize && needle.len <= haystack.len && string.compare(haystack[0usize..needle.len], needle) == 0i32
}

fn palette_word_match(haystack: str, needle: str) -> (usize, bool) {
    if needle.len == 0usize || needle.len > haystack.len { ret (0usize, false) }
    var i = 0usize
    while i + needle.len <= haystack.len {
        let boundary = i == 0usize || haystack[i - 1usize] == 32u8 || haystack[i - 1usize] == 45u8 || haystack[i - 1usize] == 95u8 || haystack[i - 1usize] == 47u8 || haystack[i - 1usize] == 58u8
        if boundary && string.compare(haystack[i..i + needle.len], needle) == 0i32 { ret (i, true) }
        i += 1usize
    }
    ret (0usize, false)
}

fn palette_subsequence(haystack: str, needle: str, name_offset: usize) -> (usize, bool) {
    if needle.len == 0usize { ret (0usize, true) }
    var q = 0usize
    var first_name = haystack.len
    var i = 0usize
    while i < haystack.len && q < needle.len {
        if haystack[i] == needle[q] {
            if i >= name_offset && first_name == haystack.len { first_name = i - name_offset }
            q += 1usize
        }
        i += 1usize
    }
    if q != needle.len { ret (0usize, false) }
    if first_name == haystack.len { first_name = 0usize }
    ret (first_name, true)
}

fn palette_before(a: PaletteRanked, b: PaletteRanked) -> bool {
    if a.score != b.score { ret a.score > b.score }
    let names = string.compare(a.command.name, b.command.name)
    if names != 0i32 { ret names < 0i32 }
    ret a.source < b.source
}

// ponytail: insertion sort is enough for command lists; replace it if palettes
// with thousands of commands make ranking measurable.
fn palette_rank(a: *mem.Arena, commands: []const PaletteCommand, query: str) -> ([]PaletteRanked, err) {
    var none: []PaletteRanked = zero
    let (folded_query, query_error) = unicode.casefold(a, query)
    if query_error != ok { ret (none, TooLarge) }
    let (ranked, ranked_error) = mem.alloc[PaletteRanked](a, commands.len)
    if ranked_error != ok { ret (none, TooLarge) }
    var count = 0usize
    var i = 0usize
    while i < commands.len {
        let (folded_name, name_error) = unicode.casefold(a, commands[i].name)
        if name_error != ok { ret (none, TooLarge) }
        let (folded_category, category_error) = unicode.casefold(a, commands[i].category)
        if category_error != ok { ret (none, TooLarge) }
        var tier = 0u64
        var match_start = 0usize
        var match_end = 0usize
        if folded_query.len == 0usize {
            tier = 1u64
        } else if palette_prefix(folded_name, folded_query) || palette_prefix(folded_category, folded_query) {
            tier = 4u64
            if palette_prefix(folded_name, folded_query) { match_end = folded_query.len }
        } else {
            let (name_word, has_name_word) = palette_word_match(folded_name, folded_query)
            let (_, has_category_word) = palette_word_match(folded_category, folded_query)
            if has_name_word || has_category_word {
                tier = 3u64
                if has_name_word {
                    match_start = name_word
                    match_end = name_word + folded_query.len
                }
            } else {
                let (category_gap, category_gap_error) = string.concat(a, folded_category, " ")
                if category_gap_error != ok { ret (none, TooLarge) }
                let (searchable, searchable_error) = string.concat(a, category_gap, folded_name)
                if searchable_error != ok { ret (none, TooLarge) }
                let (name_hit, has_subsequence) = palette_subsequence(searchable, folded_query, category_gap.len)
                if has_subsequence {
                    tier = 2u64
                    if name_hit < folded_name.len {
                        match_start = name_hit
                        match_end = name_hit + 1usize
                    }
                }
            }
        }
        if tier > 0u64 {
            var command = commands[i]
            command.match_start = match_start
            command.match_end = match_end
            ranked[count] = PaletteRanked { command: command, source: i, score: tier * 1000000u64 + u64(commands[i].recency) }
            count += 1usize
        }
        i += 1usize
    }
    i = 1usize
    while i < count {
        var j = i
        while j > 0usize && palette_before(ranked[j], ranked[j - 1usize]) {
            let swap = ranked[j - 1usize]
            ranked[j - 1usize] = ranked[j]
            ranked[j] = swap
            j -= 1usize
        }
        i += 1usize
    }
    ret (ranked[0usize..count], ok)
}

fn palette_mode_prefix(mode: PaletteMode) -> str {
    if mode == .Commands { ret ">" }
    if mode == .Symbols { ret "@" }
    if mode == .Line { ret ":" }
    ret ""
}

fn palette_mode_placeholder(mode: PaletteMode) -> str {
    if mode == .Files { ret "Search files by name" }
    if mode == .Symbols { ret "Go to symbol" }
    if mode == .Line { ret "Go to line" }
    ret "Type a command"
}

type PaletteTyped = struct { typed: widget.Change[str], activate: widget.Change[usize] }

fn palette_typed_fire(ctx: *void, value: str) -> err {
    let typed_state = mem.cast[*PaletteTyped](ctx)
    let reset_error = widget.fire_change[usize](typed_state.activate, 0usize)
    if reset_error != ok { ret reset_error }
    ret widget.fire_change[str](typed_state.typed, value)
}

fn palette_grouped_rows(a: *mem.Arena, t: *const control.Theme, rows: []widget.Node, groups: []const str) -> ([]widget.Node, err) {
    var none: []widget.Node = zero
    let (grouped, grouped_error) = mem.alloc[widget.Node](a, rows.len * 2usize)
    if grouped_error != ok { ret (none, TooLarge) }
    var n = 0usize
    var i = 0usize
    while i < rows.len {
        let changed = i == 0usize || string.compare(groups[i], groups[i - 1usize]) != 0i32
        if groups[i].len > 0usize && changed {
            var heading = control.text_options()
            heading.role = .LabelMedium
            heading.wrap = .None
            let (said, said_error) = control.colored_text(a, 0u64, groups[i], t, heading, style.color(t.tokens, .OnSurfaceVariant))
            if said_error != ok { ret (none, said_error) }
            let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
            if body_error != ok { ret (none, TooLarge) }
            body[0usize] = said
            var inset = style.defaults()
            inset.width = style.Length { Percent: 100.0 }
            inset.padding = style.EdgeLengths { left: style.Length { Px: 12.0 }, top: style.Length { Px: 8.0 }, right: style.Length { Px: 12.0 }, bottom: style.Length { Px: 4.0 } }
            let padded = widget.box(0u64, inset, body[0usize..1usize])
            let (semantic_body, semantic_body_error) = mem.alloc[widget.Node](a, 1usize)
            if semantic_body_error != ok { ret (none, TooLarge) }
            semantic_body[0usize] = padded
            var sem: widget.Semantics = zero
            sem.role = 2u8
            sem.label = groups[i]
            grouped[n] = widget.semantics(0u64, sem, style.defaults(), semantic_body[0usize..1usize])
            n += 1usize
        }
        grouped[n] = rows[i]
        n += 1usize
        i += 1usize
    }
    ret (grouped[0usize..n], ok)
}

// v2 (D978, docs/ux/components/CommandPalette): the palette's field, 56 tall and
// the panel's width, 16 at its sides and 12 between its parts: a 24 `search`
// glyph in `on-surface-variant`, the mode prefix in `primary`, the query in
// `body-large` `on-surface` (keyed
// `key`) over the placeholder in `on-surface-variant`, and an "Esc" hint in
// `body-small` `on-surface-variant` at the end.
fn palette_field(a: *mem.Arena, key: widget.Key, t: *const control.Theme, buffer: []u8, len: usize, typed: widget.Change[str], mode: PaletteMode) -> (widget.Node, err) {
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let (query_look, look_error) = control.text_style(a, t, .BodyLarge)
    if look_error != ok { ret (zero, look_error) }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 6usize)
    if layers_error != ok { ret (zero, TooLarge) }
    var at = 0usize
    if len == 0usize {
        var hint = control.text_options()
        hint.role = .BodyLarge
        hint.wrap = .None
        let (hint_node, hint_error) = control.colored_text(a, 0u64, palette_mode_placeholder(mode), t, hint, muted)
        if hint_error != ok { ret (zero, hint_error) }
        layers[at] = hint_node
        at += 1usize
    }
    var editor_style = style.defaults()
    editor_style.width = style.Length { Percent: 100.0 }
    editor_style.min_height = style.Length { Px: style.text_style(t.tokens, .BodyLarge).line_height }
    layers[at] = widget.edit(key, widget.Edit { buffer: buffer, len: len, style: query_look, color: style.color(t.tokens, .OnSurface), selection: style.color(t.tokens, .TextSelection), change: typed, submit: zero, enabled: true, read_only: false, multiline: false, secret: false, marked: zero, caret: zero, untabbed: false, ringed: false }, editor_style)
    let (named_query, named_query_error) = control.named_editor(a, key, "Search commands", "", false, editor_style, layers[at])
    if named_query_error != ok { ret (zero, named_query_error) }
    layers[at] = named_query
    at += 1usize
    let (lens, lens_error) = control.icon_square(a, muted, .Search, 24.0)
    if lens_error != ok { ret (zero, lens_error) }
    layers[2usize] = lens
    var field_end = 3usize
    let prefix = palette_mode_prefix(mode)
    if prefix.len > 0usize {
        var prefix_options = control.text_options()
        prefix_options.role = .BodyLarge
        prefix_options.wrap = .None
        let (prefix_node, prefix_error) = control.colored_text(a, 0u64, prefix, t, prefix_options, style.color(t.tokens, .Primary))
        if prefix_error != ok { ret (zero, prefix_error) }
        layers[field_end] = prefix_node
        field_end += 1usize
    }
    var grow = style.defaults()
    grow.width = style.Length { Flex: 1.0 }
    layers[field_end] = widget.stack(0u64, grow, layers[0usize..at])
    field_end += 1usize
    var small = control.text_options()
    small.role = .BodySmall
    small.wrap = .None
    let (esc, esc_error) = control.colored_text(a, 0u64, "Esc", t, small, muted)
    if esc_error != ok { ret (zero, esc_error) }
    layers[field_end] = esc
    field_end += 1usize
    var bar = style.defaults()
    bar.width = style.Length { Percent: 100.0 }
    bar.height = style.Length { Px: 56.0 }
    bar.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 0.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 12.0 }, bar, layers[2usize..field_end]), ok)
}

fn palette_compact_field(a: *mem.Arena, key: widget.Key, t: *const control.Theme, buffer: []u8, len: usize, typed: widget.Change[str], mode: PaletteMode, dismiss: *const widget.Submit) -> (widget.Node, err) {
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let (query_look, look_error) = control.text_style(a, t, .BodyMedium)
    if look_error != ok { ret (zero, look_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (back, back_error) = control.glyph_button(a, key + 200u64, t, .ArrowBack, "Back", dismiss, 32.0, 24.0)
    if back_error != ok { ret (zero, back_error) }
    parts[0usize] = back
    var at = 0usize
    if len == 0usize {
        var hint = control.text_options()
        hint.role = .BodyMedium
        hint.wrap = .None
        let (hint_node, hint_error) = control.colored_text(a, 0u64, palette_mode_placeholder(mode), t, hint, muted)
        if hint_error != ok { ret (zero, hint_error) }
        parts[2usize + at] = hint_node
        at += 1usize
    }
    var editor_style = style.defaults()
    editor_style.width = style.Length { Percent: 100.0 }
    editor_style.min_height = style.Length { Px: style.text_style(t.tokens, .BodyMedium).line_height }
    parts[2usize + at] = widget.edit(key, widget.Edit { buffer: buffer, len: len, style: query_look, color: style.color(t.tokens, .OnSurface), selection: style.color(t.tokens, .TextSelection), change: typed, submit: zero, enabled: true, read_only: false, multiline: false, secret: false, marked: zero, caret: zero, untabbed: false, ringed: false }, editor_style)
    let (named_compact, named_compact_error) = control.named_editor(a, key, "Search commands", "", false, editor_style, parts[2usize + at])
    if named_compact_error != ok { ret (zero, named_compact_error) }
    parts[2usize + at] = named_compact
    at += 1usize
    var grow = style.defaults()
    grow.width = style.Length { Flex: 1.0 }
    parts[1usize] = widget.stack(0u64, grow, parts[2usize..2usize + at])
    var bar = style.defaults()
    bar.height = style.Length { Px: 48.0 }
    bar.margin = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: style.Length { Px: 8.0 }, right: style.Length { Px: 8.0 }, bottom: style.Length { Px: 8.0 } }
    bar.padding = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 12.0 }, bottom: style.Length { Px: 0.0 } }
    bar.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
    bar.radius = t.tokens.radii.full
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, bar, parts[0usize..2usize]), ok)
}

// A command palette: a search field (keyed `key + 2`, over the caller's buffer,
// typed text reaching `typed` for the caller to filter by) over the matching
// commands' names in a modal panel in the middle of the window while `open`, the
// active one filled; Up and Down move it through `activate`, Enter and a tap run
// one through `run`, Escape and a press outside fire `dismiss`. The rows are keyed
// `key + 3 + index`, the scope `key + 1`.
// v2 (D978, docs/ux/components/CommandPalette): over a `scrim` at 32%, the panel
// of `centred_modal` top-centred 64 down; `palette_field`, a 1px `outline-variant`
// divider, the results 4 above, 8 at the sides and 8 below (the field has no
// Clear button now, so no key collides with the rows'); with no match, an empty
// state 24 above and below and 16 at the sides: "No matching commands" in
// `title-small` `on-surface` over "Check the spelling or try fewer words." in
// `body-medium` `on-surface-variant`, centred. The footer is 32 tall, 16 at the
// sides, below a 1px `outline-variant` line: "Up and Down to move, Enter to run"
// in `body-small` `on-surface-variant`.
// command_palette_ranked owns matching while the source-compatible wrappers
// keep caller filtering; its adaptive form uses the compact full-screen layout.
fn command_palette(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], commands: []const str, active: usize, open: bool, activate: widget.Change[usize], run: widget.Change[usize], dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    let (made, made_error) = command_palette_mode(a, key, t, label, buffer, len, typed, .Commands, commands, active, open, activate, run, dismiss, width)
    ret (made, made_error)
}

fn command_palette_mode(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], mode: PaletteMode, commands: []const str, active: usize, open: bool, activate: widget.Change[usize], run: widget.Change[usize], dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    var no_text: []const str = zero
    var no_matches: []const usize = zero
    let (made, made_error) = command_palette_of(a, key, t, label, buffer, len, typed, mode, commands, no_text, no_text, no_matches, no_matches, no_text, no_text, active, false, false, open, activate, run, dismiss, width)
    ret (made, made_error)
}

fn command_palette_grouped(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], mode: PaletteMode, commands: []const PaletteCommand, active: usize, open: bool, activate: widget.Change[usize], run: widget.Change[usize], dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    let (made, made_error) = command_palette_grouped_busy(a, key, t, label, buffer, len, typed, mode, commands, active, false, open, activate, run, dismiss, width)
    ret (made, made_error)
}

fn command_palette_grouped_busy(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], mode: PaletteMode, commands: []const PaletteCommand, active: usize, busy: bool, open: bool, activate: widget.Change[usize], run: widget.Change[usize], dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    let (made, made_error) = command_palette_grouped_form(a, key, t, label, buffer, len, typed, mode, commands, active, busy, false, open, activate, run, dismiss, width)
    ret (made, made_error)
}

fn command_palette_grouped_form(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], mode: PaletteMode, commands: []const PaletteCommand, active: usize, busy: bool, compact: bool, open: bool, activate: widget.Change[usize], run: widget.Change[usize], dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    let (names, names_error) = mem.alloc[str](a, commands.len)
    if names_error != ok { ret (zero, TooLarge) }
    let (groups, groups_error) = mem.alloc[str](a, commands.len)
    if groups_error != ok { ret (zero, TooLarge) }
    let (categories, categories_error) = mem.alloc[str](a, commands.len)
    if categories_error != ok { ret (zero, TooLarge) }
    let (match_starts, match_starts_error) = mem.alloc[usize](a, commands.len)
    if match_starts_error != ok { ret (zero, TooLarge) }
    let (match_ends, match_ends_error) = mem.alloc[usize](a, commands.len)
    if match_ends_error != ok { ret (zero, TooLarge) }
    let (shortcuts, shortcuts_error) = mem.alloc[str](a, commands.len)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    let (unavailable, unavailable_error) = mem.alloc[str](a, commands.len)
    if unavailable_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < commands.len {
        names[i] = commands[i].name
        groups[i] = commands[i].group
        categories[i] = commands[i].category
        match_starts[i] = commands[i].match_start
        match_ends[i] = commands[i].match_end
        shortcuts[i] = commands[i].shortcut
        unavailable[i] = commands[i].unavailable
        i += 1usize
    }
    let (made, made_error) = command_palette_of(a, key, t, label, buffer, len, typed, mode, names, groups, categories, match_starts, match_ends, shortcuts, unavailable, active, busy, compact, open, activate, run, dismiss, width)
    ret (made, made_error)
}

fn command_palette_ranked(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], mode: PaletteMode, commands: []const PaletteCommand, active: usize, busy: bool, open: bool, activate: widget.Change[usize], run: widget.Change[usize], dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    let (made, made_error) = command_palette_ranked_form(a, key, t, label, buffer, len, typed, mode, commands, active, busy, false, open, activate, run, dismiss, width)
    ret (made, made_error)
}

fn command_palette_ranked_adaptive(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], mode: PaletteMode, commands: []const PaletteCommand, active: usize, busy: bool, open: bool, activate: widget.Change[usize], run: widget.Change[usize], dismiss: *const widget.Submit, width: f32, size: style.SizeClass) -> (widget.Node, err) {
    let (made, made_error) = command_palette_ranked_form(a, key, t, label, buffer, len, typed, mode, commands, active, busy, size == .Compact, open, activate, run, dismiss, width)
    ret (made, made_error)
}

fn command_palette_ranked_form(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], mode: PaletteMode, commands: []const PaletteCommand, active: usize, busy: bool, compact: bool, open: bool, activate: widget.Change[usize], run: widget.Change[usize], dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    var query_len = len
    if query_len > buffer.len { query_len = buffer.len }
    let (ranked, ranked_error) = palette_rank(a, commands, buffer[0usize..query_len])
    if ranked_error != ok { ret (zero, ranked_error) }
    let (shown, shown_error) = mem.alloc[PaletteCommand](a, ranked.len)
    if shown_error != ok { ret (zero, TooLarge) }
    let (indices, indices_error) = mem.alloc[usize](a, ranked.len)
    if indices_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < ranked.len {
        shown[i] = ranked[i].command
        indices[i] = ranked[i].source
        i += 1usize
    }
    let (maps, maps_error) = mem.alloc[PaletteIndexMap](a, 1usize)
    if maps_error != ok { ret (zero, TooLarge) }
    maps[0usize] = PaletteIndexMap { indices: indices, change: run }
    let mapped_run = widget.Change[usize] { ctx: mem.cast[*void](&maps[0usize]), invoke: palette_mapped_change }
    let (made, made_error) = command_palette_grouped_form(a, key, t, label, buffer, query_len, typed, mode, shown, active, busy, compact, open, activate, mapped_run, dismiss, width)
    ret (made, made_error)
}

fn command_palette_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], mode: PaletteMode, commands: []const str, groups: []const str, categories: []const str, match_starts: []const usize, match_ends: []const usize, shortcuts: []const str, unavailable: []const str, active: usize, busy: bool, compact: bool, open: bool, activate: widget.Change[usize], run: widget.Change[usize], dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    let (relays, relays_error) = mem.alloc[PaletteTyped](a, 1usize)
    if relays_error != ok { ret (zero, TooLarge) }
    relays[0usize] = PaletteTyped { typed: typed, activate: activate }
    let relayed = widget.Change[str] { ctx: mem.cast[*void](&relays[0usize]), invoke: palette_typed_fire }
    var field: widget.Node = zero
    var field_error: err = ok
    if compact {
        let (made_field, made_field_error) = palette_compact_field(a, key + 2u64, t, buffer, len, relayed, mode, dismiss)
        field = made_field
        field_error = made_field_error
    } else {
        let (made_field, made_field_error) = palette_field(a, key + 2u64, t, buffer, len, relayed, mode)
        field = made_field
        field_error = made_field_error
    }
    if field_error != ok { ret (zero, field_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (field_body, field_body_error) = mem.alloc[widget.Node](a, 1usize)
    if field_body_error != ok { ret (zero, TooLarge) }
    field_body[0usize] = field
    var combo_sem: widget.Semantics = zero
    combo_sem.role = accessibility.ROLE_COMBOBOX
    combo_sem.label = label
    combo_sem.states = accessibility.STATE_EXPANDED
    if active < commands.len { combo_sem.active = key + 3u64 + u64(active) }
    parts[0usize] = widget.semantics(0u64, combo_sem, style.defaults(), field_body[0usize..1usize])
    if busy {
        var bar_width = width
        if compact {
            bar_width = 360.0
            if mem.address_of(t.runtime) != 0usize { bar_width = widget.surface_size(t.runtime).width }
        }
        var progress_options = control.progress_options()
        progress_options.full_bleed = true
        let (progress, progress_error) = control.progress_bar_of(a, key + 100u64, t, "Loading commands", 0.0, true, bar_width, progress_options)
        if progress_error != ok { ret (zero, progress_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = progress
        var clipped = control.sized_style(0.0, 2.0)
        clipped.width = style.Length { Percent: 100.0 }
        clipped.overflow = .Clip
        parts[1usize] = widget.box(0u64, clipped, held[0usize..1usize])
    } else {
        let (rule, rule_error) = control.divider(a, 0u64, t, .Horizontal, 0.0)
        if rule_error != ok { ret (zero, rule_error) }
        parts[1usize] = rule
    }
    var results = style.defaults()
    if !compact { results.padding = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: style.Length { Px: 4.0 }, right: style.Length { Px: 8.0 }, bottom: style.Length { Px: 8.0 } } }
    if commands.len > 0usize {
        let (plain_rows, rows_error) = choice_rows(a, key + 3u64, t, commands, categories, match_starts, match_ends, shortcuts, unavailable, active, compact, run)
        if rows_error != ok { ret (zero, rows_error) }
        var rows = plain_rows
        if groups.len == commands.len {
            let (grouped, grouped_error) = palette_grouped_rows(a, t, rows, groups)
            if grouped_error != ok { ret (zero, grouped_error) }
            rows = grouped
        }
        parts[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, results, rows)
    } else {
        var said = control.text_options()
        said.role = .TitleSmall
        said.align = .Center
        let (statement, statement_error) = control.colored_text(a, 0u64, "No matching commands", t, said, style.color(t.tokens, .OnSurface))
        if statement_error != ok { ret (zero, statement_error) }
        said.role = .BodyMedium
        let (advice, advice_error) = control.colored_text(a, 0u64, "Check the spelling or try fewer words.", t, said, style.color(t.tokens, .OnSurfaceVariant))
        if advice_error != ok { ret (zero, advice_error) }
        parts[5usize] = statement
        parts[6usize] = advice
        var empty = style.defaults()
        empty.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 24.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 24.0 } }
        parts[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Center, gap: 4.0 }, empty, parts[5usize..7usize])
    }
    let (result_body, result_body_error) = mem.alloc[widget.Node](a, 1usize)
    if result_body_error != ok { ret (zero, TooLarge) }
    result_body[0usize] = parts[2usize]
    var result_sem: widget.Semantics = zero
    result_sem.role = accessibility.ROLE_LISTBOX
    result_sem.label = label
    result_sem.row_count = u32(commands.len)
    if active < commands.len { result_sem.active = key + 3u64 + u64(active) }
    parts[2usize] = widget.semantics(0u64, result_sem, style.defaults(), result_body[0usize..1usize])
    var part_count = 3usize
    if !compact {
        var foot = style.defaults()
        foot.width = style.Length { Percent: 100.0 }
        foot.height = style.Length { Px: 32.0 }
        foot.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 0.0 } }
        var small = control.text_options()
        small.role = .BodySmall
        small.wrap = .None
        let (hints, hints_error) = control.colored_text(a, 0u64, "Up and Down to move, Enter to run", t, small, style.color(t.tokens, .OnSurfaceVariant))
        if hints_error != ok { ret (zero, hints_error) }
        parts[7usize] = hints
        let (edge, edge_error) = control.divider(a, 0u64, t, .Horizontal, 0.0)
        if edge_error != ok { ret (zero, edge_error) }
        parts[3usize] = edge
        parts[4usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, foot, parts[7usize..8usize])
        part_count = 5usize
    }
    let column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), parts[0usize..part_count])
    let runnable = active < commands.len && (unavailable.len != commands.len || unavailable[active].len == 0usize)
    let (scoped, scoped_error) = choice_scope(a, key + 1u64, commands.len, active, runnable, activate, run, zero, dismiss, column)
    if scoped_error != ok { ret (zero, scoped_error) }
    if compact {
        let (made, made_error) = compact_modal(a, key, t, label, scoped, dismiss)
        ret (made, made_error)
    }
    let (made, made_error) = centred_modal(a, key, t, label, scoped, dismiss, width, true)
    ret (made, made_error)
}

type SwitcherRanked = struct { item: SwitcherItem, source: usize, score: u64 }

fn switcher_match_rank(haystack: str, needle: str, base: u64) -> u64 {
    if palette_prefix(haystack, needle) { ret base + 2u64 }
    let (_, word) = palette_word_match(haystack, needle)
    if word { ret base + 1u64 }
    let (_, subsequence) = palette_subsequence(haystack, needle, 0usize)
    if subsequence { ret base }
    ret 0u64
}

fn switcher_rank(a: *mem.Arena, items: []const SwitcherItem, query: str) -> ([]SwitcherRanked, err) {
    var none: []SwitcherRanked = zero
    let (ranked, ranked_error) = mem.alloc[SwitcherRanked](a, items.len)
    if ranked_error != ok { ret (none, TooLarge) }
    let (folded_query, query_error) = unicode.casefold(a, query)
    if query_error != ok { ret (none, TooLarge) }
    var count = 0usize
    var i = 0usize
    while i < items.len {
        var score = 1u64
        if folded_query.len > 0usize {
            let (name, name_error) = unicode.casefold(a, items[i].name)
            if name_error != ok { ret (none, TooLarge) }
            score = switcher_match_rank(name, folded_query, 4u64)
            if score == 0u64 {
                let (context, context_error) = unicode.casefold(a, items[i].context)
                if context_error != ok { ret (none, TooLarge) }
                score = switcher_match_rank(context, folded_query, 1u64)
            }
        }
        if score > 0u64 {
            ranked[count] = SwitcherRanked { item: items[i], source: i, score: score }
            count += 1usize
        }
        i += 1usize
    }
    i = 1usize
    while i < count {
        var j = i
        while j > 0usize && (ranked[j].score > ranked[j - 1usize].score || (ranked[j].score == ranked[j - 1usize].score && ranked[j].source < ranked[j - 1usize].source)) {
            let swap = ranked[j - 1usize]
            ranked[j - 1usize] = ranked[j]
            ranked[j] = swap
            j -= 1usize
        }
        i += 1usize
    }
    ret (ranked[0usize..count], ok)
}

fn switcher_filter_field(a: *mem.Arena, key: widget.Key, t: *const control.Theme, buffer: []u8, len: usize, typed: widget.Change[str]) -> (widget.Node, err) {
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let (text_look, text_error) = control.text_style(a, t, .BodyLarge)
    if text_error != ok { ret (zero, text_error) }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
    if layers_error != ok { ret (zero, TooLarge) }
    var at = 0usize
    if len == 0usize {
        var hint = control.text_options()
        hint.role = .BodyLarge
        hint.wrap = .None
        let (placeholder, placeholder_error) = control.colored_text(a, 0u64, "Filter open windows", t, hint, muted)
        if placeholder_error != ok { ret (zero, placeholder_error) }
        layers[at] = placeholder
        at += 1usize
    }
    var editor_style = style.defaults()
    editor_style.width = style.Length { Percent: 100.0 }
    editor_style.min_height = style.Length { Px: style.text_style(t.tokens, .BodyLarge).line_height }
    layers[at] = widget.edit(key, widget.Edit { buffer: buffer, len: len, style: text_look, color: style.color(t.tokens, .OnSurface), selection: style.color(t.tokens, .TextSelection), change: typed, submit: zero, enabled: true, read_only: false, multiline: false, secret: false, marked: zero, caret: zero, untabbed: false, ringed: false }, editor_style)
    let (named_filter, named_filter_error) = control.named_editor(a, key, "Filter windows", "", false, editor_style, layers[at])
    if named_filter_error != ok { ret (zero, named_filter_error) }
    layers[at] = named_filter
    at += 1usize
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (search, search_error) = control.icon_square(a, muted, .Search, 24.0)
    if search_error != ok { ret (zero, search_error) }
    parts[0usize] = search
    var grow = style.defaults()
    grow.width = style.Length { Flex: 1.0 }
    parts[1usize] = widget.stack(0u64, grow, layers[0usize..at])
    var bar = style.defaults()
    bar.width = style.Length { Percent: 100.0 }
    bar.height = style.Length { Px: 48.0 }
    bar.padding = style.EdgeLengths { left: style.Length { Px: 12.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 12.0 }, bottom: style.Length { Px: 0.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 12.0 }, bar, parts[0usize..2usize]), ok)
}

fn switcher_list_rows(a: *mem.Arena, first: widget.Key, t: *const control.Theme, items: []const SwitcherItem, active: usize, pick: widget.Change[usize]) -> ([]widget.Node, err) {
    var none: []widget.Node = zero
    let (rows, rows_error) = mem.alloc[widget.Node](a, items.len)
    if rows_error != ok { ret (none, TooLarge) }
    let (picks, picks_error) = mem.alloc[IndexPick](a, items.len)
    if picks_error != ok { ret (none, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, items.len)
    if actions_error != ok { ret (none, TooLarge) }
    var i = 0usize
    while i < items.len {
        picks[i] = IndexPick { index: i, pick: pick }
        actions[i] = widget.Submit { ctx: mem.cast[*void](&picks[i]), invoke: index_pick_fire }
        let row_key = first + u64(i)
        var ink = style.color(t.tokens, .OnSurface)
        var fill = paint.rgba(0.0, 0.0, 0.0, 0.0)
        if i == active {
            ink = style.color(t.tokens, .OnSecondaryContainer)
            fill = style.color(t.tokens, .SecondaryContainer)
        }
        let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
        if parts_error != ok { ret (none, TooLarge) }
        let (icon, icon_error) = control.icon_square(a, ink, .Picture, 18.0)
        if icon_error != ok { ret (none, icon_error) }
        parts[0usize] = icon
        var words = control.text_options()
        words.role = .BodyMedium
        words.wrap = .None
        words.ellipsis = "…"
        let (name, name_error) = control.colored_text(a, 0u64, items[i].name, t, words, ink)
        if name_error != ok { ret (none, name_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (none, TooLarge) }
        held[0usize] = name
        var grow = style.defaults()
        grow.width = style.Length { Flex: 1.0 }
        parts[1usize] = widget.box(0u64, grow, held[0usize..1usize])
        let (detail, detail_error) = switcher_item_detail(a, items[i])
        if detail_error != ok { ret (none, detail_error) }
        words.role = .BodySmall
        let (context, context_error) = control.colored_text(a, 0u64, detail, t, words, style.color(t.tokens, .OnSurfaceVariant))
        if context_error != ok { ret (none, context_error) }
        parts[2usize] = context
        var row_style = style.defaults()
        row_style.width = style.Length { Percent: 100.0 }
        row_style.height = style.Length { Px: 40.0 }
        let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, row_style, parts[0usize..3usize])
        var look = style.resolve(t.tokens, .Plain, control.control_state(t, row_key, true, false))
        look.background = style.layer(fill, ink, control.state_opacity(t, control.control_state(t, row_key, true, false)))
        look.foreground = ink
        look.border_width = 0.0
        look.radius = t.tokens.radii.sm
        look.custom_padding = true
        look.padding = 12.0
        look.padding_y = 0.0
        look.min_height = 40.0
        let (semantic_label, semantic_label_error) = switcher_item_label(a, items[i])
        if semantic_label_error != ok { ret (none, semantic_label_error) }
        let (pressed, pressed_error) = control.pressable(a, row_key, t, 3u8, semantic_label, look, true, false, &actions[i], content)
        if pressed_error != ok { ret (none, pressed_error) }
        let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
        if body_error != ok { ret (none, TooLarge) }
        body[0usize] = pressed
        var sem: widget.Semantics = zero
        sem.role = accessibility.ROLE_OPTION
        sem.label = semantic_label
        sem.row = u32(i + 1usize)
        sem.row_count = u32(items.len)
        if i == active { sem.states = accessibility.STATE_SELECTED }
        rows[i] = widget.semantics(0u64, sem, style.defaults(), body[0usize..1usize])
        i += 1usize
    }
    ret (rows, ok)
}

fn window_switcher_filterable(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, buffer: []u8, len: usize, typed: widget.Change[str], items: []const SwitcherItem, active: usize, open: bool, activate: widget.Change[usize], pick: widget.Change[usize], close: widget.Change[usize], dismiss: *const widget.Submit, width: f32) -> (widget.Node, err) {
    if !open { ret (widget.box(0u64, style.defaults(), zero), ok) }
    var query_len = len
    if query_len > buffer.len { query_len = buffer.len }
    let (ranked, ranked_error) = switcher_rank(a, items, buffer[0usize..query_len])
    if ranked_error != ok { ret (zero, ranked_error) }
    let (shown, shown_error) = mem.alloc[SwitcherItem](a, ranked.len)
    if shown_error != ok { ret (zero, TooLarge) }
    let (indices, indices_error) = mem.alloc[usize](a, ranked.len)
    if indices_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < ranked.len {
        shown[i] = ranked[i].item
        indices[i] = ranked[i].source
        i += 1usize
    }
    let (maps, maps_error) = mem.alloc[PaletteIndexMap](a, 2usize)
    if maps_error != ok { ret (zero, TooLarge) }
    maps[0usize] = PaletteIndexMap { indices: indices, change: pick }
    maps[1usize] = PaletteIndexMap { indices: indices, change: close }
    let mapped_pick = widget.Change[usize] { ctx: mem.cast[*void](&maps[0usize]), invoke: palette_mapped_change }
    var mapped_close: widget.Change[usize] = zero
    if widget.change_set[usize](close.invoke) { mapped_close = widget.Change[usize] { ctx: mem.cast[*void](&maps[1usize]), invoke: palette_mapped_change } }
    let (relays, relays_error) = mem.alloc[PaletteTyped](a, 1usize)
    if relays_error != ok { ret (zero, TooLarge) }
    relays[0usize] = PaletteTyped { typed: typed, activate: activate }
    let relayed = widget.Change[str] { ctx: mem.cast[*void](&relays[0usize]), invoke: palette_typed_fire }
    let (field, field_error) = switcher_filter_field(a, key + 2u64, t, buffer, query_len, relayed)
    if field_error != ok { ret (zero, field_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (field_body, field_body_error) = mem.alloc[widget.Node](a, 1usize)
    if field_body_error != ok { ret (zero, TooLarge) }
    field_body[0usize] = field
    var combo_sem: widget.Semantics = zero
    combo_sem.role = accessibility.ROLE_COMBOBOX
    combo_sem.label = label
    combo_sem.states = accessibility.STATE_EXPANDED
    if active < shown.len { combo_sem.active = key + 3u64 + u64(active) }
    parts[0usize] = widget.semantics(0u64, combo_sem, style.defaults(), field_body[0usize..1usize])
    let (divider, divider_error) = control.divider(a, 0u64, t, .Horizontal, 0.0)
    if divider_error != ok { ret (zero, divider_error) }
    parts[1usize] = divider
    var inset = style.defaults()
    inset.padding = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: style.Length { Px: 4.0 }, right: style.Length { Px: 8.0 }, bottom: style.Length { Px: 8.0 } }
    if shown.len > 0usize {
        let (rows, rows_error) = switcher_list_rows(a, key + 3u64, t, shown, active, mapped_pick)
        if rows_error != ok { ret (zero, rows_error) }
        parts[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, inset, rows)
    } else {
        var message = control.text_options()
        message.role = .BodyMedium
        message.align = .Center
        let (empty, empty_error) = control.colored_text(a, 0u64, "No matching windows", t, message, style.color(t.tokens, .OnSurfaceVariant))
        if empty_error != ok { ret (zero, empty_error) }
        let (empty_body, empty_body_error) = mem.alloc[widget.Node](a, 1usize)
        if empty_body_error != ok { ret (zero, TooLarge) }
        empty_body[0usize] = empty
        inset.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 24.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 24.0 } }
        parts[2usize] = widget.box(0u64, inset, empty_body[0usize..1usize])
    }
    let (result_body, result_body_error) = mem.alloc[widget.Node](a, 1usize)
    if result_body_error != ok { ret (zero, TooLarge) }
    result_body[0usize] = parts[2usize]
    var list_sem: widget.Semantics = zero
    list_sem.role = accessibility.ROLE_LISTBOX
    list_sem.label = label
    list_sem.row_count = u32(shown.len)
    if active < shown.len { list_sem.active = key + 3u64 + u64(active) }
    parts[2usize] = widget.semantics(0u64, list_sem, style.defaults(), result_body[0usize..1usize])
    let column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), parts[0usize..3usize])
    let (scoped, scoped_error) = choice_scope(a, key + 1u64, shown.len, active, true, activate, mapped_pick, mapped_close, dismiss, column)
    if scoped_error != ok { ret (zero, scoped_error) }
    let (made, made_error) = centred_modal(a, key, t, label, scoped, dismiss, width, false)
    ret (made, made_error)
}

// ---------------------------------------------------------------- ribbon (D2280, L087)

// An Office-style ribbon over the command and action model of this module: a quick-access
// bar, a strip of tabs (some contextual, under a tinted band naming their context), and for
// the current tab a panel of groups of commands; collapsed it shows only the strip and puts
// the panel in an overlay under the chosen tab. The caller owns the state (which tab is
// current, whether the ribbon is collapsed or its panel is out, which menu or gallery is
// open) and every control fires the caller's `widget.Submit`.

// A tile of a gallery: its name, what it does, whether it is the current choice, whether it may be chosen.
type RibbonItem = struct { label: str, action: widget.Submit, selected: bool, enabled: bool }

// A command in a group. A plain command presses `action`; with `toggle` it also says whether it is `checked`.
// With a `menu` and an `action` it is a split command (the arrow beside it fires `menu_toggle` and opens the
// menu); with a `menu` and no `action` it is a dropdown whose whole face fires `menu_toggle`. With a `gallery` it is
// a grid of `columns` by `rows` tiles of `gallery` followed by a button that fires `gallery_toggle` and opens the
// rest in an overlay; `large` commands stand the full height of the group with the glyph over the label, others
// are 24 tall in stacks of three.
type RibbonCommand = struct {
    label: str, glyph: control.GlyphKind, action: widget.Submit, enabled: bool, large: bool,
    toggle: bool, checked: bool, tooltip: str,
    menu: []const overlay.MenuItem, menu_open: bool, menu_toggle: widget.Submit,
    gallery: []const RibbonItem, columns: usize, rows: usize, gallery_open: bool, gallery_toggle: widget.Submit,
}

// A group: its name under the commands and, when `launcher` is set, a small button after the name that opens the
// group's dialog (named `launcher_label`).
type RibbonGroup = struct { label: str, commands: []const RibbonCommand, launcher: widget.Submit, launcher_label: str }

// A tab: its name, its groups, the context it belongs to (empty for an ordinary tab) and whether it is shown now.
type RibbonTab = struct { label: str, groups: []const RibbonGroup, context: str, visible: bool }

// How the ribbon stands: the current tab (an index into all the tabs), whether it is collapsed and, if so, whether
// its panel is out, what each tab fires (`picks`, one per tab), what the collapse button and Ctrl+F1 fire, what
// Escape or a press outside fires to put a collapsed panel away, the quick-access actions, and the width.
type RibbonOptions = struct { selected: usize, collapsed: bool, popup: bool, picks: []const widget.Submit, collapse: widget.Submit, dismiss: widget.Submit, quick: []const Action, width: f32 }

fn ribbon_options() -> RibbonOptions {
    var out: RibbonOptions = zero
    out.width = 960.0
    ret out
}

// Key layout, relative to the ribbon's key: the quick-access buttons `+ 1 + index`, the collapse button `+ 90`, the
// tabs `+ 100 + index`, the context bands `+ 300 + index`, the launchers `+ 900 + group`, the panel's overlay
// `+ 499`; a command `+ 4096 + (group * 32 + command) * 64` with its arrow at `+ 1`, its menu or gallery overlay
// at `+ 2` (its items after), its tooltip at `+ 21` and the gallery tiles at `+ 24 + index`.
fn ribbon_command_key(key: widget.Key, group: usize, command: usize) -> widget.Key {
    ret key + 4096u64 + (u64(group) * 32u64 + u64(command)) * 64u64
}

fn ribbon_tab_key(key: widget.Key, tab: usize) -> widget.Key { ret key + 100u64 + u64(tab) }

fn ribbon_tile_count(c: *const RibbonCommand) -> usize {
    var shown = c.columns * c.rows
    if shown > c.gallery.len { shown = c.gallery.len }
    ret shown
}

// The keys of the current panel that take the arrow keys, in visual order: a command, its arrow, a gallery's shown
// tiles and its button, and the launchers last of their group.
fn ribbon_panel_keys(key: widget.Key, tab: *const RibbonTab, out: []widget.Key) -> usize {
    var n = 0usize
    var g = 0usize
    while g < tab.groups.len {
        let group = &tab.groups[g]
        var c = 0usize
        while c < group.commands.len {
            let command = &group.commands[c]
            let base = ribbon_command_key(key, g, c)
            if command.gallery.len > 0usize {
                var tile = 0usize
                while tile < ribbon_tile_count(command) {
                    out[n] = base + 24u64 + u64(tile)
                    n += 1usize
                    tile += 1usize
                }
                out[n] = base + 1u64
                n += 1usize
            } else {
                out[n] = base
                n += 1usize
                if command.menu.len > 0usize && widget.submit_set(command.action.invoke) {
                    out[n] = base + 1u64
                    n += 1usize
                }
            }
            c += 1usize
        }
        if widget.submit_set(group.launcher.invoke) {
            out[n] = key + 900u64 + u64(g)
            n += 1usize
        }
        g += 1usize
    }
    ret n
}

fn ribbon_ink(t: *const control.Theme, enabled: bool) -> paint.Color {
    if !enabled { ret control.with_alpha(style.color(t.tokens, .OnSurface), t.tokens.states.disabled_content) }
    ret style.color(t.tokens, .OnSurface)
}

// The face of a command: the glyph over the label (large) or before it, with a small chevron after the label of a dropdown.
fn ribbon_face(a: *mem.Arena, t: *const control.Theme, label: str, glyph: control.GlyphKind, large: bool, chevron: bool, ink: paint.Color) -> (widget.Node, err) {
    var caption = control.text_options()
    caption.role = .BodySmall
    caption.wrap = .None
    caption.align = .Center
    let (word, word_error) = control.colored_text(a, 0u64, label, t, caption, ink)
    if word_error != ok { ret (zero, word_error) }
    var side: f32 = 16.0
    if large { side = 28.0 }
    let (picture, picture_error) = control.stroked_glyph(a, ink, glyph, side, 1.5)
    if picture_error != ok { ret (zero, picture_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    parts[n] = picture
    n += 1usize
    parts[n] = word
    n += 1usize
    if chevron {
        let (tail, tail_error) = control.stroked_glyph(a, ink, .ChevronDown, 12.0, 1.5)
        if tail_error != ok { ret (zero, tail_error) }
        parts[n] = tail
        n += 1usize
    }
    if large {
        // large: glyph, then the label (and a chevron beside it)
        if chevron {
            let (line, line_error) = mem.alloc[widget.Node](a, 2usize)
            if line_error != ok { ret (zero, TooLarge) }
            line[0usize] = parts[1usize]
            line[1usize] = parts[2usize]
            parts[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 2.0 }, style.defaults(), line[0usize..2usize])
            n = 2usize
        }
        ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Center, cross: .Center, gap: 2.0 }, style.defaults(), parts[0usize..n]), ok)
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 6.0 }, style.defaults(), parts[0usize..n]), ok)
}

// One pressable of the panel: `ink` text, `state-hover` layer, `secondary-container` while checked, 4 rounded; the
// roving Tab stop keeps its focusability, the others are reached with the arrow keys.
fn ribbon_press(a: *mem.Arena, t: *const control.Theme, key: widget.Key, name: str, face: widget.Node, large: bool, wide: f32, enabled: bool, checked: bool, toggle: bool, expanded: bool, menu: bool, action: *const widget.Submit, stop: bool) -> (widget.Node, err) {
    let state = control.control_state(t, key, enabled, checked)
    let ink = ribbon_ink(t, enabled)
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = control.with_alpha(ink, control.state_opacity(t, state))
    if checked { look.background = style.color(t.tokens, .SecondaryContainer) }
    look.foreground = ink
    look.border_width = 0.0
    look.radius = 4.0
    look.custom_padding = true
    look.padding = 4.0
    look.padding_y = 2.0
    look.min_width = 24.0
    look.min_height = 24.0
    if large {
        look.min_width = 56.0
        look.min_height = 66.0
        look.padding_y = 4.0
    }
    if wide > look.min_width { look.min_width = wide }
    var states = 0u32
    if toggle && checked { states = accessibility.STATE_CHECKED }
    if expanded { states = states | accessibility.STATE_EXPANDED }
    var actions = 0u32
    if menu { actions = accessibility.ACTION_SHOW_MENU }
    let (pressed, pressed_error) = control.pressable_states(a, key, t, 3u8, name, look, enabled, checked && !toggle, states, actions, 0u64, action, face)
    if pressed_error != ok { ret (zero, pressed_error) }
    var made = pressed
    if !stop {
        let (untabbed, untabbed_error) = untab_pressable(a, made)
        if untabbed_error != ok { ret (zero, untabbed_error) }
        made = untabbed
    }
    ret (made, ok)
}

fn ribbon_tipped(a: *mem.Arena, t: *const control.Theme, key: widget.Key, node: widget.Node, tip: str) -> (widget.Node, err) {
    if tip.len == 0usize { ret (node, ok) }
    let (shown, shown_error) = overlay.tooltip(a, key + 21u64, t, key, tip, overlay.tooltip_wanted(t, key))
    if shown_error != ok { ret (zero, shown_error) }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = node
    layers[1usize] = shown
    ret (widget.stack(0u64, style.defaults(), layers[0usize..2usize]), ok)
}

// A gallery tile: its label in a 64 by 40 rounded box, `secondary-container` with a `primary` outline when chosen.
fn ribbon_tile(a: *mem.Arena, t: *const control.Theme, key: widget.Key, item: *const RibbonItem, stop: bool) -> (widget.Node, err) {
    let state = control.control_state(t, key, item.enabled, item.selected)
    let ink = ribbon_ink(t, item.enabled)
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = control.with_alpha(ink, control.state_opacity(t, state))
    look.foreground = ink
    look.border_width = 1.0
    look.border = style.color(t.tokens, .OutlineVariant)
    look.radius = 4.0
    look.custom_padding = true
    look.padding = 4.0
    look.padding_y = 4.0
    look.min_width = 80.0
    look.min_height = 40.0
    if item.selected {
        look.background = style.color(t.tokens, .SecondaryContainer)
        look.border = style.color(t.tokens, .Primary)
        look.border_width = 2.0
    }
    var caption = control.text_options()
    caption.role = .BodySmall
    caption.wrap = .None
    caption.align = .Center
    let (word, word_error) = control.colored_text(a, 0u64, item.label, t, caption, ink)
    if word_error != ok { ret (zero, word_error) }
    let (centred, centred_error) = mem.alloc[widget.Node](a, 1usize)
    if centred_error != ok { ret (zero, TooLarge) }
    centred[0usize] = word
    let face = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Center, cross: .Center, gap: 0.0 }, control.sized_style(72.0, 32.0), centred[0usize..1usize])
    var states = 0u32
    if item.selected { states = accessibility.STATE_SELECTED }
    let (pressed, pressed_error) = control.pressable_states(a, key, t, 3u8, item.label, look, item.enabled, item.selected, states, 0u32, 0u64, &item.action, face)
    if pressed_error != ok { ret (zero, pressed_error) }
    if stop { ret (pressed, ok) }
    let (untabbed, untabbed_error) = untab_pressable(a, pressed)
    if untabbed_error != ok { ret (zero, untabbed_error) }
    ret (untabbed, ok)
}

// The tiles `from..to` of a gallery as rows of `columns`, 4 apart.
fn ribbon_grid(a: *mem.Arena, t: *const control.Theme, base: widget.Key, c: *const RibbonCommand, from: usize, to: usize, columns: usize, tab_key: widget.Key) -> (widget.Node, err) {
    var cols = columns
    if cols == 0usize { cols = 1usize }
    let rows = (to - from + cols - 1usize) / cols
    let (lines, lines_error) = mem.alloc[widget.Node](a, rows + 1usize)
    if lines_error != ok { ret (zero, TooLarge) }
    var r = 0usize
    while r < rows {
        let (tiles, tiles_error) = mem.alloc[widget.Node](a, cols)
        if tiles_error != ok { ret (zero, TooLarge) }
        var n = 0usize
        while n < cols && from + r * cols + n < to {
            let index = from + r * cols + n
            let (tile, tile_error) = ribbon_tile(a, t, base + 24u64 + u64(index), &c.gallery[index], base + 24u64 + u64(index) == tab_key)
            if tile_error != ok { ret (zero, tile_error) }
            tiles[n] = tile
            n += 1usize
        }
        lines[r] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 4.0 }, style.defaults(), tiles[0usize..n])
        r += 1usize
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 4.0 }, style.defaults(), lines[0usize..rows]), ok)
}

// A command as one node of its group.
fn ribbon_command(a: *mem.Arena, t: *const control.Theme, base: widget.Key, c: *const RibbonCommand, tab_key: widget.Key) -> (widget.Node, err) {
    let ink = ribbon_ink(t, c.enabled)
    if c.gallery.len > 0usize {
        let shown = ribbon_tile_count(c)
        let (grid, grid_error) = ribbon_grid(a, t, base, c, 0usize, shown, c.columns, tab_key)
        if grid_error != ok { ret (zero, grid_error) }
        // the button that opens the rest: a 16 wide strip of the grid's height with a chevron
        let (chevron, chevron_error) = control.stroked_glyph(a, ink, .ChevronDown, 12.0, 1.5)
        if chevron_error != ok { ret (zero, chevron_error) }
        let (more, more_error) = ribbon_press(a, t, base + 1u64, c.label, chevron, false, 16.0, c.enabled, false, false, c.gallery_open, true, &c.gallery_toggle, base + 1u64 == tab_key)
        if more_error != ok { ret (zero, more_error) }
        let (pieces, pieces_error) = mem.alloc[widget.Node](a, 3usize)
        if pieces_error != ok { ret (zero, TooLarge) }
        pieces[0usize] = grid
        pieces[1usize] = more
        let row = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 2.0 }, style.defaults(), pieces[0usize..2usize])
        // the overlay: every tile in `columns` columns on a raised card
        let (all, all_error) = ribbon_grid(a, t, base, c, 0usize, c.gallery.len, c.columns, tab_key)
        if all_error != ok { ret (zero, all_error) }
        var card = control.surface_options(t)
        card.background = .SurfaceContainerHigh
        card.padding = 8.0
        let (inner, inner_error) = mem.alloc[widget.Node](a, 1usize)
        if inner_error != ok { ret (zero, TooLarge) }
        inner[0usize] = all
        let raised = widget.box(0u64, control.surface_style(t, card), inner[0usize..1usize])
        var sem: widget.Semantics = zero
        sem.role = 35u8
        sem.label = c.label
        let (popup_nodes, popup_error) = mem.alloc[widget.Node](a, 1usize)
        if popup_error != ok { ret (zero, TooLarge) }
        popup_nodes[0usize] = widget.semantics(0u64, sem, style.defaults(), mem_one(a, raised))
        pieces[2usize] = widget.box(0u64, style.defaults(), zero)
        if c.gallery_open {
            pieces[2usize] = widget.overlay(base + 2u64, widget.Overlay { anchor: base + 1u64, placement: .Below, offset: zero, modal: false, dismiss: c.gallery_toggle }, style.defaults(), popup_nodes[0usize..1usize])
        }
        let (stack, stack_error) = mem.alloc[widget.Node](a, 2usize)
        if stack_error != ok { ret (zero, TooLarge) }
        stack[0usize] = row
        stack[1usize] = pieces[2usize]
        ret (widget.stack(0u64, style.defaults(), stack[0usize..2usize]), ok)
    }
    let split = c.menu.len > 0usize && widget.submit_set(c.action.invoke)
    let dropdown = c.menu.len > 0usize && !split
    let (face, face_error) = ribbon_face(a, t, c.label, c.glyph, c.large, dropdown, ink)
    if face_error != ok { ret (zero, face_error) }
    var press: *const widget.Submit = &c.action
    if dropdown { press = &c.menu_toggle }
    let (main, main_error) = ribbon_press(a, t, base, c.label, face, c.large, 0.0, c.enabled, c.checked, c.toggle, dropdown && c.menu_open, dropdown, press, base == tab_key)
    if main_error != ok { ret (zero, main_error) }
    var node = main
    if split {
        let (chevron, chevron_error) = control.stroked_glyph(a, ink, .ChevronDown, 12.0, 1.5)
        if chevron_error != ok { ret (zero, chevron_error) }
        let (arrow, arrow_error) = ribbon_press(a, t, base + 1u64, c.label, chevron, false, 0.0, c.enabled, false, false, c.menu_open, true, &c.menu_toggle, base + 1u64 == tab_key)
        if arrow_error != ok { ret (zero, arrow_error) }
        let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
        if pair_error != ok { ret (zero, TooLarge) }
        pair[0usize] = main
        pair[1usize] = arrow
        if c.large {
            node = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), pair[0usize..2usize])
        } else {
            node = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), pair[0usize..2usize])
        }
    }
    if c.menu.len > 0usize {
        var anchor = base
        if split { anchor = base + 1u64 }
        let (opened, opened_error) = overlay.menu(a, base + 2u64, t, anchor, c.label, c.menu, c.menu_open, &c.menu_toggle)
        if opened_error != ok { ret (zero, opened_error) }
        let (menu_parts, menu_parts_error) = mem.alloc[widget.Node](a, 2usize)
        if menu_parts_error != ok { ret (zero, menu_parts_error) }
        menu_parts[0usize] = node
        menu_parts[1usize] = opened
        node = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), menu_parts[0usize..2usize])
    }
    let (tipped, tipped_error) = ribbon_tipped(a, t, base, node, c.tooltip)
    if tipped_error != ok { ret (zero, tipped_error) }
    ret (tipped, ok)
}

fn mem_one(a: *mem.Arena, node: widget.Node) -> []const widget.Node {
    let (one, one_error) = mem.alloc[widget.Node](a, 1usize)
    if one_error != ok { ret zero }
    one[0usize] = node
    ret one[0usize..1usize]
}

// A group: its commands side by side (small ones stacked three high), then its name 4 under them, centred, with
// the launcher at the end.
fn ribbon_group(a: *mem.Arena, t: *const control.Theme, key: widget.Key, index: usize, group: *const RibbonGroup, tab_key: widget.Key) -> (widget.Node, err) {
    let (cells, cells_error) = mem.alloc[widget.Node](a, group.commands.len + 1usize)
    if cells_error != ok { ret (zero, TooLarge) }
    var made = 0usize
    var c = 0usize
    while c < group.commands.len {
        let command = &group.commands[c]
        if command.large || command.gallery.len > 0usize {
            let (node, node_error) = ribbon_command(a, t, ribbon_command_key(key, index, c), command, tab_key)
            if node_error != ok { ret (zero, node_error) }
            cells[made] = node
            made += 1usize
            c += 1usize
            continue
        }
        // up to three small commands in a column
        let (column, column_error) = mem.alloc[widget.Node](a, 3usize)
        if column_error != ok { ret (zero, TooLarge) }
        var n = 0usize
        while n < 3usize && c < group.commands.len && !group.commands[c].large && group.commands[c].gallery.len == 0usize {
            let (node, node_error) = ribbon_command(a, t, ribbon_command_key(key, index, c), &group.commands[c], tab_key)
            if node_error != ok { ret (zero, node_error) }
            column[n] = node
            n += 1usize
            c += 1usize
        }
        cells[made] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), column[0usize..n])
        made += 1usize
    }
    var caption = control.text_options()
    caption.role = .BodySmall
    caption.wrap = .None
    caption.align = .Center
    let (name, name_error) = control.colored_text(a, 0u64, group.label, t, caption, style.color(t.tokens, .OnSurfaceVariant))
    if name_error != ok { ret (zero, name_error) }
    let (foot, foot_error) = mem.alloc[widget.Node](a, 4usize)
    if foot_error != ok { ret (zero, TooLarge) }
    var f = 0usize
    foot[f] = name
    f += 1usize
    if widget.submit_set(group.launcher.invoke) {
        let launcher_key = key + 900u64 + u64(index)
        let (arrow, arrow_error) = control.stroked_glyph(a, style.color(t.tokens, .OnSurfaceVariant), .Maximize, 10.0, 1.2)
        if arrow_error != ok { ret (zero, arrow_error) }
        let (button, button_error) = ribbon_press(a, t, launcher_key, group.launcher_label, arrow, false, 16.0, true, false, false, false, false, &group.launcher, launcher_key == tab_key)
        if button_error != ok { ret (zero, button_error) }
        foot[f] = button
        f += 1usize
    }
    var foot_style = style.defaults()
    foot_style.height = style.Length { Px: 20.0 }
    let row = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 4.0 }, foot_style, foot[0usize..f])
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var body_style = style.defaults()
    body_style.height = style.Length { Px: 68.0 }
    parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 2.0 }, body_style, cells[0usize..made])
    parts[1usize] = row
    var part_count = 2usize
    // macOS toolbar: items carry their own labels, there is no group caption or dialog launcher under them
    if t.tokens.profile == .CupertinoLike { part_count = 1usize }
    var column_style = style.defaults()
    column_style.padding = style.EdgeLengths { left: style.Length { Px: 4.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 4.0 }, bottom: style.Length { Px: 0.0 } }
    let column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 4.0 }, column_style, parts[0usize..part_count])
    let (wrapped, wrapped_error) = mem.alloc[widget.Node](a, 1usize)
    if wrapped_error != ok { ret (zero, TooLarge) }
    wrapped[0usize] = column
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = group.label
    ret (widget.semantics(0u64, sem, style.defaults(), wrapped[0usize..1usize]), ok)
}

type RibbonTabStep = struct { runtime: *widget.Runtime, tabs: []const widget.Key, picks: []const widget.Submit, backward: bool, edge: bool }

// Left and Right from a focused tab pick its visible neighbour (Home and End the ends) and move the focus to it.
fn ribbon_tab_step(ctx: *void) -> err {
    let m = mem.cast[*RibbonTabStep](ctx)
    var current = 0usize
    while current < m.tabs.len {
        if m.tabs[current] != 0u64 && widget.focus_within(m.runtime, m.tabs[current]) { break }
        current += 1usize
    }
    if current == m.tabs.len { ret ok }
    var next = current
    if m.edge {
        var scan = 0usize
        if !m.backward { scan = m.tabs.len }
        var found = false
        while !found {
            if m.backward {
                if scan >= m.tabs.len { break }
                if m.tabs[scan] != 0u64 {
                    next = scan
                    found = true
                } else {
                    scan += 1usize
                }
            } else {
                if scan == 0usize { break }
                scan -= 1usize
                if m.tabs[scan] != 0u64 {
                    next = scan
                    found = true
                }
            }
        }
    } else if m.backward {
        var scan = current
        while scan > 0usize {
            scan -= 1usize
            if m.tabs[scan] != 0u64 {
                next = scan
                break
            }
        }
    } else {
        var scan = current + 1usize
        while scan < m.tabs.len {
            if m.tabs[scan] != 0u64 {
                next = scan
                break
            }
            scan += 1usize
        }
    }
    if next == current { ret ok }
    try m.picks[next].invoke(m.picks[next].ctx)
    ret widget.focus_key(m.runtime, m.tabs[next])
}

type RibbonJump = struct { runtime: *widget.Runtime, to: widget.Key, dismiss: widget.Submit, dismisses: bool }

// Down from a tab enters the panel; Escape or Up from the panel returns to the tab (and puts a collapsed panel away).
fn ribbon_jump(ctx: *void) -> err {
    let j = mem.cast[*RibbonJump](ctx)
    if j.dismisses && widget.submit_set(j.dismiss.invoke) { try j.dismiss.invoke(j.dismiss.ctx) }
    ret widget.focus_key(j.runtime, j.to)
}

// The quick-access bar. Cupertino draws Save, Undo and Redo as glyphs (macOS toolbar items are icons; the name stays the accessible label); every other look keeps its text buttons.
fn ribbon_quick(a: *mem.Arena, key: widget.Key, t: *const control.Theme, items: []const Action) -> (widget.Node, err) {
    if t.tokens.profile != .CupertinoLike {
        let (plain, plain_error) = spaced_row(a, key, t, items, .Plain, 2.0, false)
        ret (plain, plain_error)
    }
    let (buttons, buttons_error) = mem.alloc[widget.Node](a, items.len)
    if buttons_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < items.len {
        let item = &items[i]
        let code = looks_y87.quick_code(item.label)
        if code == 255u8 {
            let (made, made_error) = action_button(a, key + u64(i), t, item, .Plain)
            if made_error != ok { ret (zero, made_error) }
            buttons[i] = made
        } else {
            var kind: control.GlyphKind = .SaveTray
            if code == 6u8 { kind = .Undo }
            if code == 7u8 { kind = .Redo }
            let ink = style.color(t.tokens, .Primary)
            let (picture, picture_error) = control.stroked_glyph(a, ribbon_ink_of(ink, item.enabled, t), kind, 18.0, 1.5)
            if picture_error != ok { ret (zero, picture_error) }
            let (made, made_error) = ribbon_press(a, t, key + u64(i), item.label, picture, false, 32.0, item.enabled, false, false, false, false, &item.action, true)
            if made_error != ok { ret (zero, made_error) }
            buttons[i] = made
        }
        i += 1usize
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 2.0 }, style.defaults(), buttons[0usize..items.len]), ok)
}

fn ribbon_ink_of(ink: paint.Color, enabled: bool, t: *const control.Theme) -> paint.Color {
    if !enabled { ret control.with_alpha(ink, t.tokens.states.disabled_content) }
    ret ink
}

// The ribbon. The quick-access bar is 32 tall, the strip 32, the panel 100; the tabs, group names and commands are
// the caller's data. `tabs` lists every tab, shown or not; `options.picks` has one action per tab.
fn ribbon(a: *mem.Arena, key: widget.Key, t: *const control.Theme, tabs: []const RibbonTab, options: RibbonOptions) -> (widget.Node, err) {
    if options.picks.len != tabs.len || options.selected >= tabs.len || tabs.len > 64usize { ret (zero, TooLarge) }
    let current = &tabs[options.selected]
    // the panel's roving Tab stop and the keys the arrow keys travel
    let (panel_keys, panel_keys_error) = mem.alloc[widget.Key](a, 1usize + ribbon_key_budget(current))
    if panel_keys_error != ok { ret (zero, TooLarge) }
    let panel_count = ribbon_panel_keys(key, current, panel_keys)
    var tab_key = 0u64
    if panel_count > 0usize { tab_key = panel_keys[0usize] }
    var pk = 0usize
    while pk < panel_count {
        if widget.focus_within(t.runtime, panel_keys[pk]) { tab_key = panel_keys[pk] }
        pk += 1usize
    }
    // quick access
    let (rows, rows_error) = mem.alloc[widget.Node](a, 4usize)
    if rows_error != ok { ret (zero, TooLarge) }
    var row = 0usize
    var bar_style = style.defaults()
    bar_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
    if t.tokens.profile == .CupertinoLike { bar_style.background = paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 0.0) } }
    bar_style.height = style.Length { Px: 32.0 }
    bar_style.padding = style.EdgeLengths { left: style.Length { Px: 4.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 4.0 }, bottom: style.Length { Px: 0.0 } }
    if options.quick.len > 0usize {
        let (quick, quick_error) = ribbon_quick(a, key + 1u64, t, options.quick)
        if quick_error != ok { ret (zero, quick_error) }
        let (quick_wrap, quick_wrap_error) = mem.alloc[widget.Node](a, 1usize)
        if quick_wrap_error != ok { ret (zero, TooLarge) }
        quick_wrap[0usize] = quick
        var quick_sem: widget.Semantics = zero
        quick_sem.role = 2u8
        quick_sem.label = "Quick access"
        let (quick_group, quick_group_error) = mem.alloc[widget.Node](a, 1usize)
        if quick_group_error != ok { ret (zero, TooLarge) }
        quick_group[0usize] = widget.semantics(0u64, quick_sem, style.defaults(), quick_wrap[0usize..1usize])
        rows[row] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bar_style, quick_group[0usize..1usize])
        row += 1usize
    }
    // the strip: measured tabs, a band over contextual runs, the collapse button at the end
    let (widths, widths_error) = mem.alloc[f32](a, tabs.len)
    if widths_error != ok { ret (zero, TooLarge) }
    let (tab_keys, tab_keys_error) = mem.alloc[widget.Key](a, tabs.len)
    if tab_keys_error != ok { ret (zero, TooLarge) }
    let (tab_nodes, tab_nodes_error) = mem.alloc[widget.Node](a, tabs.len + 2usize)
    if tab_nodes_error != ok { ret (zero, TooLarge) }
    let (band_nodes, band_nodes_error) = mem.alloc[widget.Node](a, tabs.len + 1usize)
    if band_nodes_error != ok { ret (zero, TooLarge) }
    var shown = 0usize
    var any_context = false
    var i = 0usize
    while i < tabs.len {
        tab_keys[i] = 0u64
        if tabs[i].visible || i == options.selected {
            let (advance, _, _, metrics_error) = control.run_metrics(a, t, .TitleSmall, tabs[i].label)
            if metrics_error != ok { ret (zero, metrics_error) }
            var wide = advance + 32.0
            if wide < 64.0 { wide = 64.0 }
            widths[i] = wide
            tab_keys[i] = ribbon_tab_key(key, i)
            if tabs[i].context.len > 0usize { any_context = true }
            shown += 1usize
        }
        i += 1usize
    }
    var placed = 0usize
    var band_at = 0usize
    i = 0usize
    while i < tabs.len {
        if tab_keys[i] == 0u64 {
            i += 1usize
            continue
        }
        let chosen = i == options.selected
        let contextual = tabs[i].context.len > 0usize
        var ink = style.color(t.tokens, .OnSurfaceVariant)
        if chosen { ink = style.color(t.tokens, .OnSurface) }
        if contextual && t.tokens.profile != .CupertinoLike { ink = style.color(t.tokens, .OnTertiaryContainer) }
        let state = control.control_state(t, tab_keys[i], true, chosen)
        var look = style.resolve(t.tokens, .Plain, state)
        look.background = control.with_alpha(ink, control.state_opacity(t, state))
        if chosen { look.background = style.color(t.tokens, .SurfaceContainer) }
        look.foreground = ink
        look.border_width = 0.0
        look.radius = 0.0
        look.corners = style.Corners { top_left: 6.0, top_right: 6.0, bottom_right: 0.0, bottom_left: 0.0 }
        look.custom_padding = true
        look.padding = 16.0
        look.padding_y = 0.0
        look.min_width = widths[i]
        look.min_height = 32.0
        // macOS toolbar tab strip: the chosen tab is a raised pill, the others are plain labels
        if t.tokens.profile == .CupertinoLike {
            look.corners = style.Corners { top_left: 8.0, top_right: 8.0, bottom_right: 8.0, bottom_left: 8.0 }
            if chosen { look.background = style.hex_raw(looks_y86.tab_face(t.tokens.palette == .Dark)) }
        }
        var caption = control.text_options()
        caption.role = .TitleSmall
        caption.wrap = .None
        caption.align = .Center
        let (label, label_error) = control.colored_text(a, 0u64, tabs[i].label, t, caption, ink)
        if label_error != ok { ret (zero, label_error) }
        let (centred, centred_error) = mem.alloc[widget.Node](a, 1usize)
        if centred_error != ok { ret (zero, TooLarge) }
        centred[0usize] = label
        var face_style = control.sized_style(widths[i] - 32.0, 32.0)
        face_style.min_width = style.Length { Px: widths[i] - 32.0 }
        let face = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Center, cross: .Center, gap: 0.0 }, face_style, centred[0usize..1usize])
        let (pressed, pressed_error) = control.pressable(a, tab_keys[i], t, 19u8, tabs[i].label, look, true, chosen, &options.picks[i], face)
        if pressed_error != ok { ret (zero, pressed_error) }
        // every shown tab takes focus, so a press leaves the arrow keys working from it
        let tab_node = pressed
        tab_nodes[placed] = tab_node
        placed += 1usize
        // the band: the first tab of a run of one context carries its name over the run's width
        var run_start = !contextual
        if contextual {
            var before = i
            var previous_shown = false
            while before > 0usize {
                before -= 1usize
                if tab_keys[before] != 0u64 {
                    previous_shown = true
                    break
                }
            }
            run_start = !previous_shown || !same_words(tabs[before].context, tabs[i].context)
        }
        if contextual && run_start {
            var span = widths[i]
            var after = i + 1usize
            while after < tabs.len {
                if tab_keys[after] != 0u64 {
                    if !same_words(tabs[after].context, tabs[i].context) { break }
                    span += widths[after] + 2.0
                }
                after += 1usize
            }
            var band_caption = control.text_options()
            band_caption.role = .LabelSmall
            band_caption.wrap = .None
            band_caption.align = .Center
            var band_ink = style.color(t.tokens, .OnTertiaryContainer)
            if t.tokens.profile == .CupertinoLike { band_ink = style.color(t.tokens, .OnSurfaceVariant) }
            let (band_word, band_word_error) = control.colored_text(a, 0u64, tabs[i].context, t, band_caption, band_ink)
            if band_word_error != ok { ret (zero, band_word_error) }
            let (band_inner, band_inner_error) = mem.alloc[widget.Node](a, 1usize)
            if band_inner_error != ok { ret (zero, TooLarge) }
            band_inner[0usize] = band_word
            var band_style = control.sized_style(span, 20.0)
            band_style.background = paint.Brush { Solid: style.color(t.tokens, .TertiaryContainer) }
            // macOS: a section label over the tab run, no coloured band
            if t.tokens.profile == .CupertinoLike { band_style.background = paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 0.0) } }
            band_style.corners = style.Corners { top_left: 6.0, top_right: 6.0, bottom_right: 0.0, bottom_left: 0.0 }
            let piece = widget.flex(key + 300u64 + u64(i), ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, band_style, band_inner[0usize..1usize])
            band_nodes[band_at] = piece
            band_at += 1usize
        } else if !contextual {
            let blank = control.sized_style(widths[i], 20.0)
            band_nodes[band_at] = widget.box(0u64, blank, zero)
            band_at += 1usize
        }
        i += 1usize
    }
    // the collapse button, at the strip's end
    var collapse_glyph: control.GlyphKind = .ChevronUp
    if options.collapsed { collapse_glyph = .ChevronDown }
    let (collapse_mark, collapse_mark_error) = control.stroked_glyph(a, style.color(t.tokens, .OnSurfaceVariant), collapse_glyph, 14.0, 1.5)
    if collapse_mark_error != ok { ret (zero, collapse_mark_error) }
    var collapse_name = "Collapse the ribbon"
    if options.collapsed { collapse_name = "Expand the ribbon" }
    let (collapse_cell, collapse_cell_error) = mem.alloc[widget.Submit](a, 1usize)
    if collapse_cell_error != ok { ret (zero, TooLarge) }
    collapse_cell[0usize] = options.collapse
    let (collapse_button, collapse_error) = ribbon_press(a, t, key + 90u64, collapse_name, collapse_mark, false, 28.0, true, false, false, false, false, &collapse_cell[0usize], false)
    if collapse_error != ok { ret (zero, collapse_error) }
    let (strip_parts, strip_parts_error) = mem.alloc[widget.Node](a, placed + 2usize)
    if strip_parts_error != ok { ret (zero, TooLarge) }
    var s = 0usize
    while s < placed {
        strip_parts[s] = tab_nodes[s]
        s += 1usize
    }
    strip_parts[placed] = widget.spacer(0u64, 1.0)
    strip_parts[placed + 1usize] = collapse_button
    var strip_style = style.defaults()
    strip_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
    if t.tokens.profile == .CupertinoLike { strip_style.background = paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 0.0) } }
    strip_style.height = style.Length { Px: 32.0 }
    strip_style.padding = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 8.0 }, bottom: style.Length { Px: 0.0 } }
    let strip = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .End, gap: 2.0 }, strip_style, strip_parts[0usize..placed + 2usize])
    var band_row = widget.box(0u64, style.defaults(), zero)
    if any_context {
        var band_style = style.defaults()
        band_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
        band_style.height = style.Length { Px: 20.0 }
        band_style.padding = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 8.0 }, bottom: style.Length { Px: 0.0 } }
        band_row = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .End, gap: 2.0 }, band_style, band_nodes[0usize..band_at])
    }
    // arrow keys on the strip
    let (steps, steps_error) = mem.alloc[RibbonTabStep](a, 4usize)
    if steps_error != ok { ret (zero, TooLarge) }
    let (jumps, jumps_error) = mem.alloc[RibbonJump](a, 3usize)
    if jumps_error != ok { ret (zero, TooLarge) }
    let (strip_shortcuts, strip_shortcuts_error) = mem.alloc[widget.Shortcut](a, 6usize)
    if strip_shortcuts_error != ok { ret (zero, TooLarge) }
    var move = 0usize
    while move < 4usize {
        steps[move] = RibbonTabStep { runtime: t.runtime, tabs: tab_keys[0usize..tabs.len], picks: options.picks, backward: move == 0usize || move == 2usize, edge: move >= 2usize }
        move += 1usize
    }
    var forward_key = 39u32
    var backward_key = 37u32
    if t.tokens.direction == .RightToLeft {
        forward_key = 37u32
        backward_key = 39u32
    }
    strip_shortcuts[0usize] = widget.Shortcut { key: backward_key, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&steps[0usize]), invoke: ribbon_tab_step } }
    strip_shortcuts[1usize] = widget.Shortcut { key: forward_key, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&steps[1usize]), invoke: ribbon_tab_step } }
    strip_shortcuts[2usize] = widget.Shortcut { key: 36u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&steps[2usize]), invoke: ribbon_tab_step } }
    strip_shortcuts[3usize] = widget.Shortcut { key: 35u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&steps[3usize]), invoke: ribbon_tab_step } }
    var shortcut_count = 4usize
    if panel_count > 0usize {
        jumps[0usize] = RibbonJump { runtime: t.runtime, to: panel_keys[0usize], dismiss: zero, dismisses: false }
        strip_shortcuts[4usize] = widget.Shortcut { key: 40u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&jumps[0usize]), invoke: ribbon_jump } }
        shortcut_count = 5usize
    }
    if options.collapsed && options.popup {
        jumps[2usize] = RibbonJump { runtime: t.runtime, to: ribbon_tab_key(key, options.selected), dismiss: options.dismiss, dismisses: true }
        strip_shortcuts[shortcut_count] = widget.Shortcut { key: 27u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&jumps[2usize]), invoke: ribbon_jump } }
        shortcut_count += 1usize
    }
    let (strip_inner, strip_inner_error) = mem.alloc[widget.Node](a, 1usize)
    if strip_inner_error != ok { ret (zero, TooLarge) }
    strip_inner[0usize] = strip
    let strip_scoped = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: strip_shortcuts[0usize..shortcut_count], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), strip_inner[0usize..1usize])
    var list_sem: widget.Semantics = zero
    list_sem.role = 20u8
    list_sem.label = "Ribbon tabs"
    let (strip_list, strip_list_error) = mem.alloc[widget.Node](a, 1usize)
    if strip_list_error != ok { ret (zero, TooLarge) }
    strip_list[0usize] = strip_scoped
    let tab_list = widget.semantics(0u64, list_sem, style.defaults(), strip_list[0usize..1usize])
    let (head_parts, head_parts_error) = mem.alloc[widget.Node](a, 2usize)
    if head_parts_error != ok { ret (zero, TooLarge) }
    var head_n = 0usize
    if any_context {
        head_parts[head_n] = band_row
        head_n += 1usize
    }
    head_parts[head_n] = tab_list
    head_n += 1usize
    rows[row] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), head_parts[0usize..head_n])
    row += 1usize
    // the panel
    let showing = !options.collapsed || options.popup
    if showing {
        let (groups, groups_error) = mem.alloc[widget.Node](a, current.groups.len * 2usize + 1usize)
        if groups_error != ok { ret (zero, TooLarge) }
        var g = 0usize
        var n = 0usize
        while g < current.groups.len {
            let (made, made_error) = ribbon_group(a, t, key, g, &current.groups[g], tab_key)
            if made_error != ok { ret (zero, made_error) }
            groups[n] = made
            n += 1usize
            if g + 1usize < current.groups.len {
                var rule = control.sized_style(t.tokens.sizes.divider, 80.0)
                rule.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
                groups[n] = widget.box(0u64, rule, zero)
                n += 1usize
            }
            g += 1usize
        }
        var panel_style = style.defaults()
        panel_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
        panel_style.height = style.Length { Px: 100.0 }
        panel_style.width = style.Length { Px: options.width }
        panel_style.padding = style.EdgeLengths { left: style.Length { Px: 4.0 }, top: style.Length { Px: 6.0 }, right: style.Length { Px: 4.0 }, bottom: style.Length { Px: 0.0 } }
        let panel_row = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 2.0 }, panel_style, groups[0usize..n])
        // arrow keys in the panel
        let (panel_moves, panel_moves_error) = mem.alloc[StatusMove](a, 4usize)
        if panel_moves_error != ok { ret (zero, TooLarge) }
        let (panel_shortcuts, panel_shortcuts_error) = mem.alloc[widget.Shortcut](a, 7usize)
        if panel_shortcuts_error != ok { ret (zero, TooLarge) }
        var pm = 0usize
        while pm < 4usize {
            panel_moves[pm] = StatusMove { runtime: t.runtime, keys: panel_keys[0usize..panel_count], backward: pm == 0usize || pm == 2usize, edge: pm >= 2usize }
            pm += 1usize
        }
        panel_shortcuts[0usize] = widget.Shortcut { key: backward_key, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&panel_moves[0usize]), invoke: status_move_fire } }
        panel_shortcuts[1usize] = widget.Shortcut { key: forward_key, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&panel_moves[1usize]), invoke: status_move_fire } }
        panel_shortcuts[2usize] = widget.Shortcut { key: 36u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&panel_moves[2usize]), invoke: status_move_fire } }
        panel_shortcuts[3usize] = widget.Shortcut { key: 35u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&panel_moves[3usize]), invoke: status_move_fire } }
        jumps[1usize] = RibbonJump { runtime: t.runtime, to: ribbon_tab_key(key, options.selected), dismiss: options.dismiss, dismisses: options.collapsed && options.popup }
        panel_shortcuts[4usize] = widget.Shortcut { key: 27u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&jumps[1usize]), invoke: ribbon_jump } }
        panel_shortcuts[5usize] = widget.Shortcut { key: 38u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&jumps[1usize]), invoke: ribbon_jump } }
        let (panel_inner, panel_inner_error) = mem.alloc[widget.Node](a, 1usize)
        if panel_inner_error != ok { ret (zero, TooLarge) }
        panel_inner[0usize] = panel_row
        var panel_node = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: panel_shortcuts[0usize..6usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), panel_inner[0usize..1usize])
        var panel_sem: widget.Semantics = zero
        panel_sem.role = 2u8
        panel_sem.label = current.label
        let (panel_wrap, panel_wrap_error) = mem.alloc[widget.Node](a, 1usize)
        if panel_wrap_error != ok { ret (zero, TooLarge) }
        panel_wrap[0usize] = panel_node
        panel_node = widget.semantics(key + 499u64 + 1u64, panel_sem, style.defaults(), panel_wrap[0usize..1usize])
        if options.collapsed {
            let (floating, floating_error) = mem.alloc[widget.Node](a, 1usize)
            if floating_error != ok { ret (zero, TooLarge) }
            floating[0usize] = panel_node
            panel_node = widget.overlay(key + 499u64, widget.Overlay { anchor: ribbon_tab_key(key, options.selected), placement: .Below, offset: zero, modal: false, dismiss: options.dismiss }, style.defaults(), floating[0usize..1usize])
        }
        rows[row] = panel_node
        row += 1usize
    }
    // Ctrl+F1 collapses and expands
    let (collapse_shortcuts, collapse_shortcuts_error) = mem.alloc[widget.Shortcut](a, 1usize)
    if collapse_shortcuts_error != ok { ret (zero, TooLarge) }
    var ctrl: input.Modifiers = zero
    ctrl.control = true
    collapse_shortcuts[0usize] = widget.Shortcut { key: 112u32, modifiers: ctrl, action: options.collapse }
    var column_style = style.defaults()
    column_style.width = style.Length { Px: options.width }
    let column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, column_style, rows[0usize..row])
    let (column_wrap, column_wrap_error) = mem.alloc[widget.Node](a, 1usize)
    if column_wrap_error != ok { ret (zero, TooLarge) }
    column_wrap[0usize] = column
    let scoped = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: collapse_shortcuts[0usize..1usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), column_wrap[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 39u8
    sem.label = "Ribbon"
    let (scoped_wrap, scoped_wrap_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_wrap_error != ok { ret (zero, TooLarge) }
    scoped_wrap[0usize] = scoped
    ret (widget.semantics(key, sem, style.defaults(), scoped_wrap[0usize..1usize]), ok)
}

fn same_words(x: str, y: str) -> bool {
    if x.len != y.len { ret false }
    var i = 0usize
    while i < x.len {
        if x[i] != y[i] { ret false }
        i += 1usize
    }
    ret true
}

// Room for every key `ribbon_panel_keys` can write for `tab`.
fn ribbon_key_budget(tab: *const RibbonTab) -> usize {
    var total = 0usize
    var g = 0usize
    while g < tab.groups.len {
        total += 1usize
        var c = 0usize
        while c < tab.groups[g].commands.len {
            total += 2usize + tab.groups[g].commands[c].columns * tab.groups[g].commands[c].rows
            c += 1usize
        }
        g += 1usize
    }
    ret total
}

// ---------------------------------------------------------------- title bar (D2281, L088)

// An application-drawn window caption over the geometry of `e.ui.window` (`caption_layout`, `hit_region`): the title, a
// drag region and the platform's own caption buttons -- minimise, maximise or restore, close -- at the platform's end
// (macOS at the start, as 12 round traffic lights), every rectangle exactly the one `caption_layout` answers so the host's
// hit test and the drawn bar agree. Over host chrome (`frameless` false) it is the title alone and claims no drag; in
// fullscreen it is nothing. What a press means is the caller's: the buttons fire `minimize`, `maximize` (which
// restores while maximised) and `close`, a drag begun on the bar fires `move`, and a double press fires `toggle`.
type TitleBarOptions = struct {
    platform: win.Platform, mode: win.Mode, frameless: bool, minimizable: bool, maximizable: bool, resizable: bool,
    icon: bool, rtl: bool, active: bool, glyph: control.GlyphKind,
    // looks5 (Windows look): the light caption of v3's DevExpress dialogs, and the tool window's (no icon, title at 8, red close box)
    light: bool, tool: bool,
    minimize: widget.Submit, maximize: widget.Submit, close: widget.Submit, move: widget.Submit, toggle: widget.Submit,
}

fn title_bar_options(platform: win.Platform) -> TitleBarOptions {
    var out: TitleBarOptions = zero
    let base = win.caption_options(platform)
    out.platform = platform
    out.mode = base.mode
    out.frameless = base.frameless
    out.minimizable = base.minimizable
    out.maximizable = base.maximizable
    out.resizable = base.resizable
    out.icon = base.icon
    out.active = true
    out.glyph = .Menu
    ret out
}

type TitleDrag = struct { move: widget.Submit, toggle: widget.Submit }

fn title_drag_fire(ctx: *void, g: widget.Gesture) -> err {
    let d = mem.cast[*TitleDrag](ctx)
    switch g {
    case .DragStart as start:
        if widget.submit_set(d.move.invoke) { ret d.move.invoke(d.move.ctx) }
    case .DoubleTap as tap:
        if widget.submit_set(d.toggle.invoke) { ret d.toggle.invoke(d.toggle.ctx) }
    default:
        ret ok
    }
    ret ok
}

// The caption options a title bar's options stand for.
fn title_caption(options: *const TitleBarOptions) -> win.CaptionOptions {
    var out: win.CaptionOptions = zero
    out.platform = options.platform
    out.mode = options.mode
    out.frameless = options.frameless
    out.minimizable = options.minimizable
    out.maximizable = options.maximizable
    out.resizable = options.resizable
    out.icon = options.icon
    out.rtl = options.rtl
    ret out
}

fn caption_name(slot: win.CaptionSlot) -> str {
    if slot.kind == .Minimize { ret "Minimize" }
    if slot.kind == .Maximize {
        if slot.restore { ret "Restore" }
        ret "Maximize"
    }
    ret "Close"
}

// The face of one caption button: a Windows or Linux glyph (a dash, a square, two squares, a cross) in `ink`, or a macOS
// traffic light's coloured disc (grey when the window is not active).
fn caption_face(a: *mem.Arena, t: *const control.Theme, slot: win.CaptionSlot, platform: win.Platform, ink: paint.Color, active: bool, hovered: bool) -> (widget.Node, err) {
    if platform == .Mac {
        var disc = style.color(t.tokens, .Success)
        if slot.kind == .Minimize { disc = style.color(t.tokens, .Warning) }
        if slot.kind == .Close { disc = style.color(t.tokens, .Error) }
        if !active { disc = style.color(t.tokens, .OutlineVariant) }
        var look = control.sized_style(12.0, 12.0)
        look.background = paint.Brush { Solid: disc }
        look.radius = 6.0
        // Cupertino: over the group the lights show their glyphs (cross, dash, two arrows) in the dark tint of the disc, as macOS does.
        if hovered && active && t.tokens.profile == .CupertinoLike {
            var glyph_kind: control.GlyphKind = .Dash
            if slot.kind == .Close { glyph_kind = .Cross }
            if slot.kind == .Maximize { glyph_kind = .Maximize }
            let (mark, mark_error) = control.stroked_glyph(a, paint.rgba(0.0, 0.0, 0.0, 0.62), glyph_kind, 6.0, 1.2)
            if mark_error != ok { ret (zero, mark_error) }
            let (pair, pair_error) = mem.alloc[widget.Node](a, 1usize)
            if pair_error != ok { ret (zero, TooLarge) }
            pair[0usize] = mark
            ret (widget.aligned(0u64, .Center, .Center, look, pair[0usize..1usize]), ok)
        }
        ret (widget.box(0u64, look, zero), ok)
    }
    var side: f32 = 10.0
    if platform == .Linux { side = 12.0 }
    // The Windows look: v3's minimise dash and maximise square, painted from the live capture (e.ui.winchrome).
    if t.tokens.profile == .Windows && platform == .Windows && (slot.kind == .Minimize || slot.kind == .Close || (slot.kind == .Maximize && !slot.restore)) {
        var which = 0u32
        if slot.kind == .Maximize { which = 1u32 }
        if slot.kind == .Close { which = 2u32 }
        // a dialog's 33 wide close button on an odd pixel draws its X half a pixel left (winchrome.cross_cover_odd)
        if slot.kind == .Close && slot.rect.width < 40.0 && (u32(slot.rect.x + 0.5) % 2u32) == 1u32 {
            which = 3u32
            if active { which = 7u32 }
        }
        // the 46 wide buttons of a window of odd width start on an odd pixel and draw all three glyphs half a pixel right
        if slot.rect.width > 40.0 && (u32(slot.rect.x + 0.5) % 2u32) == 1u32 {
            if slot.kind == .Minimize { which = 4u32 }
            if slot.kind == .Maximize { which = 5u32 }
            if slot.kind == .Close { which = 6u32 }
        }
        if style.windows_dark_on() && which < 3u32 { which += 16u32 }
        if style.windows_dark_on() && slot.kind == .Close && caption_dialog_x && slot.rect.width > 40.0 { which = 8u32 }
        let (shape, shape_error) = winchrome.glyph_node(a, which, (u32(ink.red * 255.0 + 0.5) * 65536u32) + (u32(ink.green * 255.0 + 0.5) * 256u32) + u32(ink.blue * 255.0 + 0.5), ink.alpha, slot.rect.width)
        ret (shape, shape_error)
    }
    var glyph: control.GlyphKind = .Dash
    if slot.kind == .Close { glyph = .Cross }
    if slot.kind == .Maximize && !slot.restore { glyph = .Maximize }
    if slot.kind == .Maximize && slot.restore {
        // two squares, the front one offset down and to the left
        var frame = control.sized_style(7.0, 7.0)
        frame.border = style.Border { width: 1.0, color: ink }
        let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
        if pair_error != ok { ret (zero, TooLarge) }
        pair[0usize] = widget.positioned(0u64, 3.0, 0.0, style.defaults(), mem_one(a, widget.box(0u64, frame, zero)))
        var front = control.sized_style(7.0, 7.0)
        front.border = style.Border { width: 1.0, color: ink }
        front.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
        if hovered { front.background = paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 0.0) } }
        pair[1usize] = widget.positioned(0u64, 0.0, 3.0, style.defaults(), mem_one(a, widget.box(0u64, front, zero)))
        ret (widget.stack(0u64, control.sized_style(10.0, 10.0), pair[0usize..2usize]), ok)
    }
    if slot.kind == .Minimize {
        // a 10 by 1 line, centred (the dash glyph is a dotted mark at this size)
        var line = control.sized_style(10.0, 1.0)
        line.background = paint.Brush { Solid: ink }
        ret (widget.box(0u64, line, zero), ok)
    }
    // The Windows look: v3's close X is 10 logical px across (docs/ui/looks), a 20 px glyph box.
    if t.tokens.profile == .Windows && platform == .Windows && glyph == .Cross { side = 20.0 }
    let (mark, mark_error) = control.stroked_glyph(a, ink, glyph, side, 1.0)
    if mark_error != ok { ret (zero, mark_error) }
    ret (mark, ok)
}

// The Windows look's caption geometry (looks3): v3's dark caption as the live captures measure it, applied over the
// platform layout. 31 tall (the platform's 32 less the row under it), the icon at (10, 7), the title at 30, and the
// buttons from the right: 46 wide each when the window has minimise or maximise, a lone close button 33 wide; a
// button the window cannot use is not drawn (a width of 0) because v3's dialogs show only the X. The host's hit test
// (`win.caption_layout`) stays the platform's 32 / 46 / 32, up to 2 px away from what is drawn.
// round 15: set by `windows_caption_v3`: the caption being built is a dialog's (the X alone)
var caption_dialog_x: bool = false

fn windows_caption_v3(c: win.Caption, width: f32) -> win.Caption {
    var out = c
    if out.count == 0usize || out.leading { ret out }
    let h = style.windows_caption_height()
    out.bar = geometry.rect(0.0, 0.0, width, h)
    var drawn = 0usize
    var i = 0usize
    while i < out.count {
        if out.slots[i].enabled && out.slots[i].kind != .Close { drawn += 1usize }
        i += 1usize
    }
    // a dialog (neither minimise nor maximise usable) shows the X alone, 33 wide; any other window the three, 46 each
    caption_dialog_x = drawn == 0usize
    var button_w: f32 = 46.0
    // round 15: only v3 (the light look) has the 33 wide dialog X; the native dark dialog (dialog-active) has the 46 wide one
    if drawn == 0usize && !style.windows_dark_on() { button_w = 33.0 }
    var right = width
    i = out.count
    while i > 0usize {
        i -= 1usize
        if drawn > 0usize || out.slots[i].kind == .Close {
            right -= button_w
            out.slots[i].rect = geometry.rect(right, 0.0, button_w, h)
        } else {
            out.slots[i].rect = geometry.rect(0.0, 0.0, 0.0, 0.0)
        }
    }
    // v3's captions carry the program icon and start the title at 30; a caption with no icon (the native Windows 11 dialog) starts it at 16
    var title_x: f32 = 30.0
    if out.icon.width == 0.0 { title_x = 16.0 }
    out.drag = geometry.rect(title_x, 0.0, right - title_x, h)
    out.title = out.drag
    if out.icon.width > 0.0 { out.icon = geometry.rect(10.0, 7.0, 16.0, 16.0) }
    ret out
}

// The title bar `width` wide. Keys from `key`: the drag region and title `+ 1`, minimise `+ 2`, maximise `+ 3`, close `+ 4`.
// The bar is a group named "Title bar"; the buttons are named Minimize, Maximize or Restore, and Close.
fn title_bar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, options: TitleBarOptions, width: f32) -> (widget.Node, err) {
    style.windows_dark_enter(t.tokens)
    let caption_options = title_caption(&options)
    var words = control.text_options()
    words.role = .LabelLarge
    words.wrap = .None
    if options.platform == .Mac { words.align = .Center }
    var ink = style.color(t.tokens, .OnSurface)
    if !options.active { ink = style.color(t.tokens, .OnSurfaceVariant) }
    // The Windows look: v3's dark Windows 11 caption, white 12 px regular title.
    let windows = t.tokens.profile == .Windows && options.platform == .Windows
    if windows {
        ink = style.windows_caption_ink(options.active)
        if options.light || options.tool { ink = style.windows_caption_light_ink() }
        if options.light && !options.tool && !options.active { ink = style.windows_caption_light_ink_inactive() }
        // 12 px Segoe UI, 0.4% smaller: the captions' ink is up to 2 px narrower than the shaped run over a long title
        words.size = 11.95
        words.weight = 400u32
    }
    let (advance, _, _, metrics_error) = control.run_metrics(a, t, .LabelLarge, title)
    if metrics_error != ok { ret (zero, metrics_error) }
    var caption = win.caption_layout(width, caption_options, advance)
    if windows { caption = windows_caption_v3(caption, width) }
    if windows && options.tool {
        // the tool window: the title from x = 8, no icon, no caption buttons (the red close box is drawn below)
        var k = 0usize
        while k < caption.count {
            caption.slots[k].rect = geometry.rect(0.0, 0.0, 0.0, 0.0)
            k += 1usize
        }
        caption.drag = geometry.rect(8.0, 0.0, width - 8.0 - 22.0, caption.bar.height)
        caption.title = caption.drag
        caption.icon = geometry.rect(0.0, 0.0, 0.0, 0.0)
    }
    if caption.bar.height == 0.0 {
        var sem: widget.Semantics = zero
        sem.role = 2u8
        sem.label = "Title bar"
        ret (widget.semantics(key, sem, control.sized_style(width, 0.0), zero), ok)
    }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    // the title inside the drag region
    let (word, word_error) = control.colored_text(a, key + 6u64, title, t, words, ink)
    if word_error != ok { ret (zero, word_error) }
    let (title_cell, title_cell_error) = mem.alloc[widget.Node](a, 1usize)
    if title_cell_error != ok { ret (zero, TooLarge) }
    title_cell[0usize] = word
    var title_look = control.sized_style(caption.drag.width, caption.drag.height)
    // the native dark dialog (no icon) sets its title one pixel higher than the centred line box (dialog-active, dialog-inactive)
    if windows && style.windows_dark_on() && !options.icon && !options.light && !options.tool {
        title_look.padding = style.EdgeLengths { left: style.Length { Px: 0.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 2.0 } }
    }
    var title_main: ui_layout.MainAlign = .Start
    if options.platform == .Mac { title_main = .Center }
    if options.rtl && options.platform != .Mac { title_main = .End }
    let (drag_cell, drag_cell_error) = mem.alloc[TitleDrag](a, 1usize)
    if drag_cell_error != ok { ret (zero, TooLarge) }
    drag_cell[0usize] = TitleDrag { move: options.move, toggle: options.toggle }
    let titled = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: title_main, cross: .Center, gap: 0.0 }, title_look, title_cell[0usize..1usize])
    let (region_cell, region_cell_error) = mem.alloc[widget.Node](a, 1usize)
    if region_cell_error != ok { ret (zero, TooLarge) }
    region_cell[0usize] = titled
    let region_style = control.sized_style(caption.drag.width, caption.drag.height)
    let region = widget.region(key + 1u64, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&drag_cell[0usize]), invoke: title_drag_fire }, gestures: widget.GESTURE_TAP | widget.GESTURE_DRAG, enabled: caption.draggable, focusable: false }, region_style, region_cell[0usize..1usize])
    parts[n] = widget.positioned(0u64, caption.drag.x, 0.0, style.defaults(), mem_one(a, region))
    n += 1usize
    if options.icon && caption.icon.width > 0.0 {
        let (icon, icon_error) = control.stroked_glyph(a, ink, options.glyph, 16.0, 1.5)
        if icon_error != ok { ret (zero, icon_error) }
        var mark = icon
        if windows {
            let (own, has_own, own_error) = winchrome.icon_node(a)
            if own_error != ok { ret (zero, own_error) }
            if has_own { mark = own }
        }
        parts[n] = widget.positioned(key + 5u64, caption.icon.x, caption.icon.y, style.defaults(), mem_one(a, mark))
        n += 1usize
    }
    // the buttons
    let (presses, presses_error) = mem.alloc[widget.Submit](a, 3usize)
    if presses_error != ok { ret (zero, TooLarge) }
    presses[0usize] = options.minimize
    presses[1usize] = options.maximize
    presses[2usize] = options.close
    var i = 0usize
    while i < caption.count {
        let slot = caption.slots[i]
        if windows && slot.rect.width == 0.0 {
            i += 1usize
            continue
        }
        var index = 2usize
        if slot.kind == .Maximize { index = 1usize }
        if slot.kind == .Minimize { index = 0usize }
        let button_key = key + 2u64 + u64(index)
        let state = control.control_state(t, button_key, slot.enabled, false)
        var fill = paint.rgba(0.0, 0.0, 0.0, 0.0)
        var glyph_ink = ink
        if !slot.enabled { glyph_ink = control.with_alpha(ink, t.tokens.states.disabled_content) }
        if options.platform != .Mac && (state.hovered || state.pressed) && slot.enabled {
            fill = control.with_alpha(ink, 0.08)
            if state.pressed { fill = control.with_alpha(ink, 0.12) }
            if slot.kind == .Close {
                fill = style.color(t.tokens, .Error)
                glyph_ink = style.color(t.tokens, .OnError)
                if windows {
                    fill = style.windows_caption_close(state.pressed)
                    glyph_ink = style.hex(16777215u32)
                }
            }
            // looks5: v3's hovered minimise and maximise buttons wash #2C2D2F over the dark caption (states/hover-caption-*)
            if windows && slot.kind != .Close && !options.light && !options.tool {
                fill = style.windows_caption_hot()
                if state.pressed { fill = style.mix(fill, style.hex_raw(16777215u32), 0.06) }
            }
        }
        let (face, face_error) = caption_face(a, t, slot, options.platform, glyph_ink, options.active, state.hovered)
        if face_error != ok { ret (zero, face_error) }
        var look = style.resolve(t.tokens, .Plain, state)
        look.background = fill
        look.foreground = glyph_ink
        look.border_width = 0.0
        look.radius = 0.0
        if options.platform != .Windows { look.radius = slot.rect.height * 0.5 }
        look.custom_padding = true
        look.padding = 0.0
        look.padding_y = 0.0
        look.min_width = slot.rect.width
        look.min_height = slot.rect.height
        let (centred, centred_error) = mem.alloc[widget.Node](a, 1usize)
        if centred_error != ok { ret (zero, TooLarge) }
        centred[0usize] = face
        var cell = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, control.sized_style(slot.rect.width, slot.rect.height), centred[0usize..1usize])
        if windows && fill.alpha > 0.0 {
            // the hover wash of the capture is 29 rows (1 to 29): on a three button caption each button's wash is 46 wide, the minimise and
            // maximise ones a pixel left of their slot; on a dialog's lone X it covers the slot, its first column three quarters blended
            var hot_x: f32 = 0.0
            var hot_w = slot.rect.width
            look.background = paint.rgba(0.0, 0.0, 0.0, 0.0)
            let (layers, layers_error) = mem.alloc[widget.Node](a, 4usize)
            if layers_error != ok { ret (zero, TooLarge) }
            var count = 0usize
            if slot.rect.width > 40.0 && slot.kind != .Close {
                // looks9: the washes start at a fractional pixel (the captured buttons are 46.3 and 45.8 wide): the first column, two pixels (minimise,
                // 31 %, 46 columns follow) or one (maximise, 77 %, 45 follow) left of the slot, is blended
                hot_x = 0.0
                var first_share: f32 = 0.31
                var first_x: f32 = 0.0 - 2.0
                if slot.kind == .Minimize { hot_x = 0.0 - 1.0 }
                if slot.kind == .Maximize {
                    first_share = 0.77
                    first_x = 0.0 - 1.0
                    hot_w = slot.rect.width - 1.0
                }
                layers[count] = widget.positioned(0u64, first_x, 1.0, style.defaults(), mem_one(a, widget.box(0u64, windows_flat_sized(1.0, 29.0, control.with_alpha(fill, first_share)), zero)))
                count += 1usize
            }
            if slot.rect.width < 40.0 {
                layers[count] = widget.positioned(0u64, 0.0, 1.0, style.defaults(), mem_one(a, widget.box(0u64, windows_flat_sized(1.0, 29.0, control.with_alpha(fill, 0.75)), zero)))
                count += 1usize
                hot_x = 1.0
                hot_w = slot.rect.width - 1.0
            }
            layers[count] = widget.positioned(0u64, hot_x, 1.0, style.defaults(), mem_one(a, widget.box(0u64, windows_flat_sized(hot_w, 29.0, fill), zero)))
            count += 1usize
            layers[count] = cell
            count += 1usize
            cell = widget.stack(0u64, control.sized_style(slot.rect.width, slot.rect.height), layers[0usize..count])
        }
        let (pressed, pressed_error) = control.pressable(a, button_key, t, 3u8, caption_name(slot), look, slot.enabled, false, &presses[index], cell)
        if pressed_error != ok { ret (zero, pressed_error) }
        parts[n] = widget.positioned(0u64, slot.rect.x, slot.rect.y, style.defaults(), mem_one(a, pressed))
        n += 1usize
        i += 1usize
    }
    if windows && options.tool {
        parts[n] = widget.positioned(0u64, width - 22.0, 7.0, style.defaults(), mem_one(a, winchrome.tool_close_node()))
        n += 1usize
    }
    var bar = control.sized_style(width, caption.bar.height)
    bar.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
    if !options.active { bar.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) } }
    if windows { bar.background = paint.Brush { Solid: style.windows_caption_face(options.active) } }
    if windows && (options.light || options.tool) { bar.background = paint.Brush { Solid: style.windows_caption_light_face() } }
    if windows && options.light && !options.tool && !options.active { bar.background = paint.Brush { Solid: style.windows_caption_light_face_inactive() } }
    // Windows 11 dark: a thin #484848 edge keeps the #1F2022 caption apart from the #202020 window ground.
    // (round 10: removed. The native dark window and dialog captions, ref/windows-native/dark/window-active, are #1F2022 straight against the #202020 ground, no edge.)
    let (bar_cell, bar_cell_error) = mem.alloc[widget.Node](a, 1usize)
    if bar_cell_error != ok { ret (zero, TooLarge) }
    bar_cell[0usize] = widget.stack(0u64, bar, parts[0usize..n])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = "Title bar"
    ret (widget.semantics(key, sem, style.defaults(), bar_cell[0usize..1usize]), ok)
}

// A box `w` x `h` filled `color` (the caption's hover wash).
fn windows_flat_sized(w: f32, h: f32, color: paint.Color) -> style.Style {
    var look = control.sized_style(w, h)
    look.background = paint.Brush { Solid: color }
    ret look
}

// ---- The Windows look, bars (docs/ui/looks, group `bars`): the dxBar strip, the main menu,
// the popup menu and the status bar as the reference application draws them (TdxBarManager, TdxBarPopupMenu,
// TdxStatusBar). Colours and metrics are measured from docs/grid-parity (main window, popup menu
// and status bar captures at 150 %); the hover blues and the progress panel are guesses.

fn windows_flat(color: u32) -> style.Style {
    var s = style.defaults()
    s.background = paint.Brush { Solid: style.hex(color) }
    ret s
}

// (round 7) The same with a colour that is already final (a Windows dark value: the maps would change it again).
fn windows_flat_raw(color: u32) -> style.Style {
    var s = style.defaults()
    s.background = paint.Brush { Solid: style.hex_raw(color) }
    ret s
}

fn windows_rect_raw(x: f32, y: f32, w: f32, h: f32, color: u32) -> widget.Node {
    var s = windows_flat_raw(color)
    s.width = style.Length { Px: w }
    s.height = style.Length { Px: h }
    ret widget.positioned(0u64, x, y, s, zero)
}

fn windows_rule_raw(w: f32, h: f32, color: u32) -> widget.Node {
    var s = windows_flat_raw(color)
    if w > 0.0 { s.width = style.Length { Px: w } }
    if h > 0.0 { s.height = style.Length { Px: h } }
    ret widget.box(0u64, s, zero)
}

// (round 7) The face of a popup menu: #F0F0F0, or #2C2C2C under the Windows dark palette.
fn windows_menu_flat() -> style.Style {
    if style.windows_dark_on() { ret windows_flat_raw(0x2C2C2Cu32) }
    ret windows_flat(15790320u32)
}

// A plain rectangle of `color`; a zero width or height is left to the parent.
fn windows_rule(w: f32, h: f32, color: u32) -> widget.Node {
    var s = windows_flat(color)
    if w > 0.0 { s.width = style.Length { Px: w } }
    if h > 0.0 { s.height = style.Length { Px: h } }
    ret widget.box(0u64, s, zero)
}

// `inner` framed by a 1 px rim on two sides: `near` on its left and top, `far` on its right
// and bottom (a raised bevel; swap them for a sunken one). A set `width`/`height` is the whole.
fn windows_bevel(a: *mem.Arena, near: u32, far: u32, inner: widget.Node, width: f32, height: f32) -> (widget.Node, err) {
    let (held, held_error) = mem.alloc[widget.Node](a, 2usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = inner
    var near_style = windows_flat(near)
    var far_style = windows_flat(far)
    if width > 0.0 {
        near_style.width = style.Length { Px: width - 1.0 }
        far_style.width = style.Length { Px: width }
    }
    if height > 0.0 {
        near_style.height = style.Length { Px: height - 1.0 }
        far_style.height = style.Length { Px: height }
    }
    held[1usize] = widget.padded(0u64, 1.0, 1.0, 0.0, 0.0, near_style, held[0usize..1usize])
    ret (widget.padded(0u64, 0.0, 0.0, 1.0, 1.0, far_style, held[1usize..2usize]), ok)
}

// A layer of the strip: `color` over the whole parent, `inner` inset by (l, t, r, b), so each
// edge line of the strip is one more layer.
fn windows_layer(a: *mem.Arena, color: u32, l: f32, t: f32, r: f32, b: f32, inner: widget.Node) -> (widget.Node, err) {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = inner
    var s = windows_flat(color)
    s.width = style.Length { Percent: 100.0 }
    s.height = style.Length { Percent: 100.0 }
    ret (widget.padded(0u64, l, t, r, b, s, held[0usize..1usize]), ok)
}

// A 1-unit-grid rectangle at (x, y) of a strip.
fn windows_rect(x: f32, y: f32, w: f32, h: f32, color: u32) -> widget.Node {
    var s = windows_flat(color)
    s.width = style.Length { Px: w }
    s.height = style.Length { Px: h }
    ret widget.positioned(0u64, x, y, s, zero)
}

// A toolbar's grip (1:1 capture): two groups of three columns from x 4. White, face and #A0A0A0 down rows 1 to 22 (the white pair at
// the top of rows 1, the dark pair at the foot), the same in every bar.
fn windows_toolbar_grip(parts: []widget.Node, at: usize) -> usize {
    var n = at
    var g = 0usize
    while g < 2usize {
        let x = 4.0 + 3.0 * f32(g)
        parts[n] = windows_rect(x, 1.0, 1.0, 22.0, 16777215u32)
        parts[n + 1usize] = windows_rect(x + 2.0, 1.0, 1.0, 22.0, 10526880u32)
        n += 2usize
        g += 1usize
    }
    parts[n] = windows_rect(5.0, 1.0, 1.0, 1.0, 16777215u32)
    parts[n + 1usize] = windows_rect(8.0, 1.0, 1.0, 1.0, 16777215u32)
    parts[n + 2usize] = windows_rect(5.0, 22.0, 2.0, 1.0, 10526880u32)
    parts[n + 3usize] = windows_rect(8.0, 22.0, 2.0, 1.0, 10526880u32)
    ret n + 4usize
}

// A closed toolbar's last column: #A0A0A0 from the top to the foot line.
fn windows_toolbar_edges(parts: []widget.Node, at: usize, width: f32, height: f32) -> usize {
    parts[at] = windows_rect(width - 1.0, 0.0, 1.0, height - 1.0, 10526880u32)
    ret at + 1usize
}

// The dxBar strip, `height` tall (26 in v3: measured at 100 % from the live main window): #F0F0F0
// with an #F5F5F5 line above, a `lead` line at its left (#FFFFFF for the first bar of a row,
// #F3F3F3 for the next), a dark and a light line below (#BEBEBE, #D2D2D2), the two-line grip
// (white, face, #A0A0A0, three px each, four from the left) and, on a closed bar of `width`, a
// #AAAAAA line at its right. The main menu (`menu`) has a white dock line above the #F5F5F5 one,
// its grip runs through the bottom lines and those begin right of it. The items start 11 in.
// `width` 0 fills the parent.
fn windows_bar_strip(a: *mem.Arena, nodes: []const widget.Node, height: f32, grip: bool, width: f32, menu: bool, lead: u32, closed: bool) -> (widget.Node, err) {
    if style.windows_dark_on() {
        let (flat, flat_error) = windows_bar_strip_dark(a, nodes, height, grip, width, menu, lead, closed)
        ret (flat, flat_error)
    }
    let leaf_style = windows_flat(15790320u32)
    var fill = leaf_style
    fill.width = style.Length { Percent: 100.0 }
    fill.height = style.Length { Percent: 100.0 }
    let (core, core_error) = mem.alloc[widget.Node](a, 1usize)
    if core_error != ok { ret (zero, TooLarge) }
    core[0usize] = widget.box(0u64, fill, zero)
    var dark = 10526880u32
    var light = 15790320u32
    var x2: widget.Node = zero
    var x3: widget.Node = zero
    if menu {
        dark = 10526880u32
        light = 16777215u32
        let (a3, e3) = windows_layer(a, 15790320u32, 0.0, 1.0, 0.0, 0.0, core[0usize])
        if e3 != ok { ret (zero, e3) }
        x3 = a3
        let (a2, e2) = windows_layer(a, 16777215u32, 1.0, 1.0, 0.0, 0.0, x3)
        if e2 != ok { ret (zero, e2) }
        x2 = a2
    } else {
        let (a3, e3) = windows_layer(a, 15790320u32, 0.0, 1.0, 0.0, 0.0, core[0usize])
        if e3 != ok { ret (zero, e3) }
        x3 = a3
        let (a2, e2) = windows_layer(a, 16777215u32, 1.0, 0.0, 0.0, 0.0, x3)
        if e2 != ok { ret (zero, e2) }
        x2 = a2
    }
    let (x1, e1) = windows_layer(a, dark, 0.0, 0.0, 0.0, 1.0, x2)
    if e1 != ok { ret (zero, e1) }
    let (x0, e0) = windows_layer(a, light, 0.0, 0.0, 0.0, 1.0, x1)
    if e0 != ok { ret (zero, e0) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 64usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    parts[n] = x0
    n += 1usize
    if menu {
        parts[n] = windows_rect(1.0, height - 2.0, 10.0, 2.0, 15790320u32)
        n += 1usize
        parts[n] = windows_rect(0.0, height - 2.0, 1.0, 2.0, 16777215u32)
        n += 1usize
    }
    if grip && !menu {
        n = windows_toolbar_grip(parts, n)
    }
    if grip && menu {
        var top: f32 = 1.0
        var rows: f32 = height - 3.0
        if menu {
            top = 2.0
            rows = height - 2.0
        }
        // Beside another bar the grip is fainter (measured: #F2F2F2 and #ABABAB).
        var bright = 16777215u32
        var shade = 10526880u32
        if lead != 16777215u32 {
            bright = 15921906u32
            shade = 11250603u32
        }
        parts[n] = windows_rect(4.0, top, 1.0, rows, bright)
        n += 1usize
        parts[n] = windows_rect(7.0, top, 1.0, rows, bright)
        n += 1usize
        var edge = 0usize
        while edge < 2usize {
            let x = 6.0 + 3.0 * f32(edge)
            if menu {
                parts[n] = windows_rect(x, top, 1.0, 1.0, 10526880u32)
                parts[n + 1usize] = windows_rect(x, top + 1.0, 1.0, rows - 1.0, shade)
                n += 2usize
            } else {
                parts[n] = windows_rect(x, top, 1.0, 1.0, 12434877u32)
                parts[n + 1usize] = windows_rect(x, top + 1.0, 1.0, rows - 2.0, shade)
                parts[n + 2usize] = windows_rect(x, top + rows - 1.0, 1.0, 1.0, 13816530u32)
                n += 3usize
            }
            edge += 1usize
        }
    }
    if menu && grip {
        // The main menu's grip: both white columns are two px wide on its first row (the 1:1 capture).
        parts[n] = windows_rect(4.0, 2.0, 2.0, 1.0, 16777215u32)
        parts[n + 1usize] = windows_rect(7.0, 2.0, 2.0, 1.0, 16777215u32)
        n += 2usize
    }
    if closed && width > 0.0 {
        n = windows_toolbar_edges(parts, n, width, height)
    }
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    var row_style = style.defaults()
    row_style.height = style.Length { Percent: 100.0 }
    row_style.width = style.Length { Percent: 100.0 }
    row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, row_style, nodes)
    var above: f32 = 2.0
    if menu { above = 2.0 }
    var inset = style.defaults()
    inset.height = style.Length { Percent: 100.0 }
    inset.width = style.Length { Percent: 100.0 }
    parts[n] = widget.padded(0u64, 11.0, above, 0.0, 2.0, inset, row[0usize..1usize])
    n += 1usize
    var outer = style.defaults()
    outer.height = style.Length { Px: height }
    if width > 0.0 { outer.width = style.Length { Px: width } } else { outer.width = style.Length { Percent: 100.0 } }
    ret (widget.stack(0u64, outer, parts[0usize..n]), ok)
}

// (round 7) The dxBar strip under the Windows dark palette: a flat #2B2B2B toolbar (#202020 for the main menu, which sits
// on the window face) with a #3D3D3D line below, a grip of two doubled columns (#5A5A5A beside #3D3D3D) from x 5, the
// closed bar's #3D3D3D right edge and, beside another bar, a #3D3D3D line at its left. The items start 11 in, as in
// the light strip.
fn windows_bar_strip_dark(a: *mem.Arena, nodes: []const widget.Node, height: f32, grip: bool, width: f32, menu: bool, lead: u32, closed: bool) -> (widget.Node, err) {
    var face = 0x2B2B2Bu32
    if menu { face = 0x202020u32 }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 16usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    var fill = windows_flat_raw(face)
    fill.width = style.Length { Percent: 100.0 }
    fill.height = style.Length { Percent: 100.0 }
    parts[n] = widget.box(0u64, fill, zero)
    n += 1usize
    parts[n] = windows_rect_raw(0.0, height - 1.0, 4096.0, 1.0, 0x353535u32)
    n += 1usize
    if lead != 16777215u32 {
        parts[n] = windows_rect_raw(0.0, 0.0, 1.0, height - 1.0, 0x353535u32)
        n += 1usize
    }
    if grip {
        var top: f32 = 3.0
        if menu { top = 2.0 }
        let rows = height - top - 3.0
        parts[n] = windows_rect_raw(4.0, top, 1.0, rows, 0x5A5A5Au32)
        parts[n + 1usize] = windows_rect_raw(5.0, top, 1.0, rows, 0x353535u32)
        parts[n + 2usize] = windows_rect_raw(7.0, top, 1.0, rows, 0x5A5A5Au32)
        parts[n + 3usize] = windows_rect_raw(8.0, top, 1.0, rows, 0x353535u32)
        n += 4usize
    }
    if closed && width > 0.0 {
        parts[n] = windows_rect_raw(width - 1.0, 0.0, 1.0, height - 1.0, 0x353535u32)
        n += 1usize
    }
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    var row_style = style.defaults()
    row_style.height = style.Length { Percent: 100.0 }
    row_style.width = style.Length { Percent: 100.0 }
    row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, row_style, nodes)
    var inset = style.defaults()
    inset.height = style.Length { Percent: 100.0 }
    inset.width = style.Length { Percent: 100.0 }
    parts[n] = widget.padded(0u64, 11.0, 2.0, 0.0, 2.0, inset, row[0usize..1usize])
    n += 1usize
    var outer = style.defaults()
    outer.height = style.Length { Px: height }
    if width > 0.0 { outer.width = style.Length { Px: width } } else { outer.width = style.Length { Percent: 100.0 } }
    outer.overflow = .Clip
    ret (widget.stack(0u64, outer, parts[0usize..n]), ok)
}

// A bar separator: a vertical #A3A3A3 line with a #FCFCFC one beside it, `height` tall, 2 px of
// air at each side (so 6 wide).
fn windows_bar_separator(a: *mem.Arena, height: f32) -> (widget.Node, err) {
    if style.windows_dark_on() {
        // (round 7) one #5A5A5A line, #3D3D3D beside it
        let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
        if pair_error != ok { ret (zero, TooLarge) }
        pair[0usize] = windows_rule_raw(1.0, height, 0x5A5A5Au32)
        pair[1usize] = windows_rule_raw(1.0, height, 0x353535u32)
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), pair[0usize..2usize])
        ret (widget.padded(0u64, 2.0, 0.0, 2.0, 0.0, style.defaults(), held[0usize..1usize]), ok)
    }
    let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
    if pair_error != ok { ret (zero, TooLarge) }
    pair[0usize] = windows_rule(1.0, height, 10724259u32)
    pair[1usize] = windows_rule(1.0, height, 16579836u32)
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), pair[0usize..2usize])
    ret (widget.padded(0u64, 2.0, 0.0, 2.0, 0.0, style.defaults(), held[0usize..1usize]), ok)
}

// A toolbar of Actions in the Windows look: flat captioned buttons on the strip; an action
// with no label, no icon and not enabled is a separator.
fn windows_toolbar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const Action) -> (widget.Node, err) {
    let (nodes, nodes_error) = mem.alloc[widget.Node](a, items.len)
    if nodes_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < items.len {
        if items[i].label.len == 0usize && !items[i].enabled && items[i].icon.slot == 0u32 {
            let (rule, rule_error) = windows_bar_separator(a, 21.0)
            if rule_error != ok { ret (zero, rule_error) }
            nodes[i] = rule
        } else {
            let (button, button_error) = control.windows_bar_button(a, key + 1u64 + u64(i), t, items[i].label, &items[i].action, items[i].enabled, false)
            if button_error != ok { ret (zero, button_error) }
            nodes[i] = button
        }
        i += 1usize
    }
    let (strip, strip_error) = windows_bar_strip(a, nodes[0usize..items.len], 26.0, true, 0.0, false, 16777215u32, false)
    if strip_error != ok { ret (zero, strip_error) }
    let (sheet, sheet_error) = mem.alloc[widget.Node](a, 1usize)
    if sheet_error != ok { ret (zero, TooLarge) }
    sheet[0usize] = strip
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    ret (widget.semantics(key, sem, style.defaults(), sheet[0usize..1usize]), ok)
}

// The index of the `&` that marks a title's mnemonic (the letter after it is underlined), or
// the length when there is none.
fn windows_mnemonic_at(label: str) -> usize {
    var i = 0usize
    while i < label.len {
        // An `&` before a space is a literal ampersand ("Find & Replace"), not a mnemonic.
        if label[i] == 38u8 && i + 1usize < label.len && label[i + 1usize] != 32u8 { ret i }
        i += 1usize
    }
    ret label.len
}

// A menu title: `File`, `Card &Art` (v3 underlines the letter after the `&`; with no `&` the
// first letter, DevExpress's own default). Answers the node and the label without the `&`.
// The letter carries a rule 1 under the baseline: a full row and a softer one (measured);
// trailing spaces before the letter become air (a text node trims them).
fn windows_title(a: *mem.Arena, t: *const control.Theme, label: str, caption: control.TextOptions, ink: paint.Color) -> (widget.Node, str, err) {
    var amp = windows_mnemonic_at(label)
    var skip = 1usize
    if amp + 1usize >= label.len {
        amp = 0usize
        skip = 0usize
    }
    let (_, letter_bytes) = unicode.read_utf8(label, amp + skip)
    var before = label[0usize..amp]
    var gap: f32 = 0.0
    if before.len > 0usize && before[before.len - 1usize] == 32u8 {
        let (spaced, _, _, spaced_error) = control.run_metrics(a, t, caption.role, "n n")
        if spaced_error != ok { ret (zero, label, spaced_error) }
        let (tight, _, _, tight_error) = control.run_metrics(a, t, caption.role, "nn")
        if tight_error != ok { ret (zero, label, tight_error) }
        gap = spaced - tight
        before = before[0usize..before.len - 1usize]
    }
    let letter = label[amp + skip..amp + skip + letter_bytes]
    let after = label[amp + skip + letter_bytes..label.len]
    let (advance, fit, baseline, metrics_error) = control.run_metrics(a, t, caption.role, letter)
    if metrics_error != ok { ret (zero, label, metrics_error) }
    let (text_look, style_error) = control.text_style(a, t, caption.role)
    if style_error != ok { ret (zero, label, style_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, label, TooLarge) }
    var n = 0usize
    if before.len > 0usize {
        let (head, head_error) = control.colored_text(a, 0u64, before, t, caption, ink)
        if head_error != ok { ret (zero, label, head_error) }
        parts[n] = head
        n += 1usize
    }
    if gap > 0.0 {
        parts[n] = widget.box(0u64, control.sized_style(gap, 1.0), zero)
        n += 1usize
    }
    let (first, first_error) = control.colored_text(a, 0u64, letter, t, caption, ink)
    if first_error != ok { ret (zero, label, first_error) }
    let (pair, pair_error) = mem.alloc[widget.Node](a, 3usize)
    if pair_error != ok { ret (zero, label, TooLarge) }
    pair[0usize] = first
    var rule = control.sized_style(fit, 1.0)
    rule.background = paint.Brush { Solid: ink }
    pair[1usize] = widget.positioned(0u64, 0.0, baseline + 1.0, rule, zero)
    var soft = control.sized_style(fit, 1.0)
    soft.background = paint.Brush { Solid: style.mix(ink, style.hex(15790320u32), 0.65) }
    pair[2usize] = widget.positioned(0u64, 0.0, baseline + 2.0, soft, zero)
    parts[n] = widget.stack(0u64, control.sized_style(advance, text_look.line_height), pair[0usize..3usize])
    n += 1usize
    if after.len > 0usize {
        let (tail, tail_error) = control.colored_text(a, 0u64, after, t, caption, ink)
        if tail_error != ok { ret (zero, label, tail_error) }
        parts[n] = tail
        n += 1usize
    }
    var plain = label
    if skip == 1usize {
        let pieces = [2]str{ label[0usize..amp], label[amp + 1usize..label.len] }
        let (merged, merged_error) = string.join(a, pieces[0usize..2usize], "")
        if merged_error != ok { ret (zero, label, merged_error) }
        plain = merged
    }
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, label, TooLarge) }
    row[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), parts[0usize..n])
    // v3's text sits 2 px lower in its 22 rows than the line box centres it.
    ret (widget.padded(0u64, 0.0, 2.0, 0.0, 0.0, style.defaults(), row[0usize..1usize]), plain, ok)
}

// The main menu: titles 20 tall, 6 at their sides, Tahoma 12 (the DFM's -12), on a 26 strip with
// the grip (v3 draws the dock line above it).
fn windows_menu_bar_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, menus: []const BarMenu, open: usize, toggles: []const widget.Submit) -> (widget.Node, err) {
    let (bt, bt_error) = control.windows_bar_theme(a, t)
    if bt_error != ok { ret (zero, bt_error) }
    let (heads, heads_error) = mem.alloc[widget.Node](a, 2usize * menus.len)
    if heads_error != ok { ret (zero, TooLarge) }
    style.windows_dark_enter(t.tokens)
    let ink = style.hex(0u32)
    var bar_x: f32 = 0.0
    var i = 0usize
    while i < menus.len {
        if menus[i].commands.len > 40usize { ret (zero, TooLarge) }
        let title_key = key + 1u64 + 256u64 * u64(i)
        let opened = i == open
        let state = control.control_state(t, title_key, true, false)
        var look = control.windows_bar_look(state, ink)
        look.background = paint.rgba(0.0, 0.0, 0.0, 0.0)
        look.border = paint.rgba(0.0, 0.0, 0.0, 0.0)
        look.padding = 0.0
        look.padding_start = 0.0
        look.padding_y = 0.0
        look.min_width = 0.0
        look.min_height = 22.0
        var caption = control.text_options()
        caption.role = .BodyMedium
        caption.wrap = .None
        // (looks4-f) A title is its text in GDI's Tahoma 12 advances plus 6 each side (measured on
        // all ten titles); hot it has a raised 2 px box, open (pressed) a sunken one with the
        // text 1 px down and right, both read from the live captures.
        let bw = windows_gdi_width(menus[i].label, 0u8, true) + 12.0
        let title_x = bar_x
        bar_x += bw
        let sunk = opened || state.pressed
        let lit = state.hovered && !sunk
        var shift: f32 = 0.0
        if sunk { shift = 1.0 }
        let (text_node, plain_label, _, text_error) = windows_gdi_run(a, &bt, caption, menus[i].label, ink, 0u8, windows_menu_under(), true)
        if text_error != ok { ret (zero, text_error) }
        let (parts, parts_error) = mem.alloc[widget.Node](a, 24usize)
        if parts_error != ok { ret (zero, TooLarge) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        var p = 0usize
        if lit {
            p = windows_title_box_hot(parts, bw, title_x)
        }
        if sunk {
            p = windows_title_box_open(parts, bw, title_x)
        }
        if style.windows_dark_on() && (lit || sunk) {
            // (round 7) a flat wash: #3C3C3C under the pointer, #454545 with the menu open (no bevel box)
            var wash = 0x3C3C3Cu32
            if sunk { wash = 0x454545u32 }
            parts[0usize] = windows_rect_raw(0.0, 0.0, bw, 21.0, wash)
            // round 84: the wash alone is 1.5 : 1 on the bar; a 1 px #828790 outline (4.5 : 1) makes the state visible
            parts[1usize] = windows_rect_raw(0.0, 0.0, bw, 1.0, 0x828790u32)
            parts[2usize] = windows_rect_raw(0.0, 20.0, bw, 1.0, 0x828790u32)
            parts[3usize] = windows_rect_raw(0.0, 1.0, 1.0, 19.0, 0x828790u32)
            parts[4usize] = windows_rect_raw(bw - 1.0, 1.0, 1.0, 19.0, 0x828790u32)
            p = 5usize
        }
        held[0usize] = text_node
        parts[p] = widget.positioned(0u64, 6.0 + shift, 2.0 + shift, style.defaults(), held[0usize..1usize])
        p += 1usize
        // the box's column past its right edge (the open title's #F0 to #F4 line) lies on the next title's cell, so the
        // stack is a pixel wider than its cell
        var label_style = control.sized_style(bw + 1.0, 22.0)
        label_style.margin.right = style.Length { Px: -1.0 }
        let label_node = widget.stack(0u64, label_style, parts[0usize..p])
        var states = 0u32
        if opened { states = accessibility.STATE_EXPANDED }
        let (head, head_error) = control.pressable_states(a, title_key, t, 3u8, plain_label, look, true, false, states, accessibility.ACTION_SHOW_MENU, title_key + 1u64, &toggles[i], label_node)
        if head_error != ok { ret (zero, head_error) }
        heads[2usize * i] = head
        let (hung, hung_error) = bar_menu(a, title_key + 1u64, t, title_key, plain_label, menus[i].commands, opened, &toggles[i])
        if hung_error != ok { ret (zero, hung_error) }
        heads[2usize * i + 1usize] = hung
        i += 1usize
    }
    let (strip, strip_error) = windows_bar_strip(a, heads[0usize..2usize * menus.len], 26.0, true, 0.0, true, 16777215u32, false)
    if strip_error != ok { ret (zero, strip_error) }
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    row[0usize] = strip
    var sem: widget.Semantics = zero
    sem.role = accessibility.ROLE_MENU_BAR
    sem.label = label
    ret (widget.semantics(key, sem, style.defaults(), row[0usize..1usize]), ok)
}

// A one-pixel-wide filled box of a given height, positioned in a small stack (the arrow
// triangles are columns of such boxes: v3 draws them as pixel art, 4 columns 7, 5, 3, 1 tall).
fn windows_menu_arrow_right(a: *mem.Arena, ink: paint.Color) -> (widget.Node, err) {
    let (cols, cols_error) = mem.alloc[widget.Node](a, 4usize)
    if cols_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < 4usize {
        var s = style.defaults()
        s.background = paint.Brush { Solid: ink }
        s.width = style.Length { Px: 1.0 }
        s.height = style.Length { Px: 7.0 - 2.0 * f32(i) }
        cols[i] = widget.positioned(0u64, f32(i), 6.0 + f32(i), s, zero)
        i += 1usize
    }
    // A 20 px row's height, the triangle 6 below its top (whole pixels).
    ret (widget.stack(0u64, control.sized_style(4.0, 20.0), cols[0usize..4usize]), ok)
}

// The scroll arrow of a menu taller than the screen: 9, 7, 5, 3, 1 px rows pointing down.
fn windows_menu_arrow_down(a: *mem.Arena, ink: paint.Color) -> (widget.Node, err) {
    let (rows, rows_error) = mem.alloc[widget.Node](a, 5usize)
    if rows_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < 5usize {
        var s = style.defaults()
        s.background = paint.Brush { Solid: ink }
        s.width = style.Length { Px: 9.0 - 2.0 * f32(i) }
        s.height = style.Length { Px: 1.0 }
        rows[i] = widget.positioned(0u64, f32(i), 7.0 + f32(i), s, zero)
        i += 1usize
    }
    // The 20 px strip's height, the arrow 7 below its top.
    ret (widget.stack(0u64, control.sized_style(9.0, 20.0), rows[0usize..5usize]), ok)
}

// One word of a menu label, its `&` letter (if any) underlined as the bar titles are: a full
// rule 1 under the baseline and a softer one below it.
fn windows_word(a: *mem.Arena, t: *const control.Theme, word: str, caption: control.TextOptions, ink: paint.Color) -> (widget.Node, err) {
    let amp = windows_mnemonic_at(word)
    if amp + 1usize >= word.len {
        let (plain, plain_error) = control.colored_text(a, 0u64, word, t, caption, ink)
        ret (plain, plain_error)
    }
    let (_, letter_bytes) = unicode.read_utf8(word, amp + 1usize)
    let letter = word[amp + 1usize..amp + 1usize + letter_bytes]
    let before = word[0usize..amp]
    let after = word[amp + 1usize + letter_bytes..word.len]
    let (advance, fit, baseline, metrics_error) = control.run_metrics_faced(a, t, caption, letter)
    if metrics_error != ok { ret (zero, metrics_error) }
    let (text_look, style_error) = control.text_style_faced(a, t, caption)
    if style_error != ok { ret (zero, style_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if before.len > 0usize {
        let (head, head_error) = control.colored_text(a, 0u64, before, t, caption, ink)
        if head_error != ok { ret (zero, head_error) }
        parts[n] = head
        n += 1usize
    }
    let (first, first_error) = control.colored_text(a, 0u64, letter, t, caption, ink)
    if first_error != ok { ret (zero, first_error) }
    let (pair, pair_error) = mem.alloc[widget.Node](a, 3usize)
    if pair_error != ok { ret (zero, TooLarge) }
    pair[0usize] = first
    var rule = control.sized_style(fit, 1.0)
    rule.background = paint.Brush { Solid: ink }
    pair[1usize] = widget.positioned(0u64, 0.0, baseline + 1.0, rule, zero)
    var soft = control.sized_style(fit, 1.0)
    soft.background = paint.Brush { Solid: style.mix(ink, style.hex(15790320u32), 0.65) }
    pair[2usize] = widget.positioned(0u64, 0.0, baseline + 2.0, soft, zero)
    parts[n] = widget.stack(0u64, control.sized_style(advance, text_look.line_height), pair[0usize..3usize])
    n += 1usize
    if after.len > 0usize {
        let (tail, tail_error) = control.colored_text(a, 0u64, after, t, caption, ink)
        if tail_error != ok { ret (zero, tail_error) }
        parts[n] = tail
        n += 1usize
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), parts[0usize..n]), ok)
}

// `word` without its `&`.
fn windows_without_amp(a: *mem.Arena, word: str) -> (str, err) {
    let amp = windows_mnemonic_at(word)
    if amp + 1usize >= word.len { ret (word, ok) }
    let pieces = [2]str{ word[0usize..amp], word[amp + 1usize..word.len] }
    let (merged, merged_error) = string.join(a, pieces[0usize..2usize], "")
    ret (merged, merged_error)
}

// A menu label: its words one by one with v3's wider word gap (GDI's hinted Tahoma 12 spaces are
// 2 px wider than the unhinted advance), a `&` letter underlined (v3's bar menus show the
// mnemonics always). Answers the node and the label without the `&`.
fn windows_item_label(a: *mem.Arena, t: *const control.Theme, label: str, caption: control.TextOptions, ink: paint.Color) -> (widget.Node, str, f32, err) {
    var plain = label
    let amp = windows_mnemonic_at(label)
    if amp + 1usize < label.len {
        let pieces = [2]str{ label[0usize..amp], label[amp + 1usize..label.len] }
        let (merged, merged_error) = string.join(a, pieces[0usize..2usize], "")
        if merged_error != ok { ret (zero, label, 0.0, merged_error) }
        plain = merged
    }
    let (spaced, _, _, spaced_error) = control.run_metrics_faced(a, t, caption, "n n")
    if spaced_error != ok { ret (zero, plain, 0.0, spaced_error) }
    let (tight, _, _, tight_error) = control.run_metrics_faced(a, t, caption, "nn")
    if tight_error != ok { ret (zero, plain, 0.0, tight_error) }
    let gap = spaced - tight + 2.0
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize * label.len + 1usize)
    if parts_error != ok { ret (zero, plain, 0.0, TooLarge) }
    var n = 0usize
    var start = 0usize
    var total: f32 = 0.0
    var i = 0usize
    while i <= label.len {
        if i == label.len || label[i] == 32u8 {
            if i > start {
                let (word, word_error) = windows_word(a, t, label[start..i], caption, ink)
                if word_error != ok { ret (zero, plain, 0.0, word_error) }
                let (bare, bare_error) = windows_without_amp(a, label[start..i])
                if bare_error != ok { ret (zero, plain, 0.0, bare_error) }
                let (advance, _, _, advance_error) = control.run_metrics_faced(a, t, caption, bare)
                if advance_error != ok { ret (zero, plain, 0.0, advance_error) }
                total += advance
                parts[n] = word
                n += 1usize
            }
            if i < label.len {
                parts[n] = widget.box(0u64, control.sized_style(gap, 1.0), zero)
                n += 1usize
                total += gap
            }
            start = i + 1usize
        }
        i += 1usize
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), parts[0usize..n]), plain, total, ok)
}

// v3's menu check mark, pixel for pixel (a 7 x 7 bitmap in a 16 px picture: black pixels and the
// lighter edge pixels, coded x * 16 + y).
fn windows_menu_check(a: *mem.Arena, ink: paint.Color) -> (widget.Node, err) {
    let solid = [14]u8{ 165u8, 150u8, 166u8, 71u8, 135u8, 151u8, 72u8, 88u8, 120u8, 136u8, 89u8, 105u8, 121u8, 106u8 }
    let edge = [7]u8{ 164u8, 149u8, 70u8, 134u8, 87u8, 119u8, 104u8 }
    let (codes, codes_error) = mem.alloc[u8](a, 23usize)
    if codes_error != ok { ret (zero, TooLarge) }
    let (colors, colors_error) = mem.alloc[paint.Color](a, 23usize)
    if colors_error != ok { ret (zero, TooLarge) }
    let soft = style.mix(ink, style.hex(15790320u32), 0.8)
    var i = 0usize
    while i < 23usize {
        if i < 14usize {
            codes[i] = solid[i]
            colors[i] = ink
        } else if i < 21usize {
            codes[i] = edge[i - 14usize]
            colors[i] = soft
        } else {
            // Two white pixels of the bitmap, where the dither would leave the face.
            codes[i] = [2]u8{ 181u8, 55u8 }[i - 21usize]
            colors[i] = style.hex(16777215u32)
        }
        i += 1usize
    }
    // One node painting whole device pixels, so that the check is as crisp at 150 % as at 100 %.
    let (sprite, sprite_error) = winpx.sprite(a, codes[0usize..23usize], colors[0usize..23usize], 16.0, 16.0)
    ret (sprite, sprite_error)
}

// Table and Sigma are v3 menu bitmaps drawn only by the Windows light menu; every other menu shows the picture glyph.
fn menu_base_glyph(g: control.GlyphKind) -> control.GlyphKind {
    if g == .Table || g == .Sigma { ret .Picture }
    ret g
}

// (round 20) v3's 14 x 14 menu bitmaps drawn as pixels: `rows` holds 14 strings of 14 marks, 0 ink, c the grey #C6C6C6, f white.
fn windows_menu_pixmap(a: *mem.Arena, rows: [14]str, ink: paint.Color, shift: usize) -> (widget.Node, err) {
    let (codes, codes_error) = mem.alloc[u8](a, 196usize)
    if codes_error != ok { ret (zero, TooLarge) }
    let (colors, colors_error) = mem.alloc[paint.Color](a, 196usize)
    if colors_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    var y = 0usize
    while y < 14usize {
        var x = 0usize
        while x < 14usize {
            codes[n] = u8((x + shift) * 16usize + y + shift)
            var color = ink
            if rows[y][x] == 99u8 { color = style.hex(13027014u32) }
            if rows[y][x] == 102u8 { color = style.hex(16777215u32) }
            colors[n] = color
            n += 1usize
            x += 1usize
        }
        y += 1usize
    }
    let (sprite, sprite_error) = winpx.sprite(a, codes[0usize..196usize], colors[0usize..196usize], 16.0, 16.0)
    ret (sprite, sprite_error)
}

fn windows_menu_table(a: *mem.Arena, ink: paint.Color, shift: usize) -> (widget.Node, err) {
    let (node, node_error) = windows_menu_pixmap(a, [14]str{ "00000000000000", "0cccccccccccc0", "0cccccccccccc0", "00000000000000", "0ffffffffffff0", "0cccccccccccc0", "0ffffffffffff0", "0cccccccccccc0", "0ffffffffffff0", "0cccccccccccc0", "0ffffffffffff0", "0cccccccccccc0", "0ffffffffffff0", "00000000000000" }, ink, shift)
    ret (node, node_error)
}

fn windows_menu_sigma(a: *mem.Arena, ink: paint.Color, shift: usize) -> (widget.Node, err) {
    let (node, node_error) = windows_menu_pixmap(a, [14]str{ "00000000000000", "0cccccccccccc0", "0ff0000000fff0", "0ccc00ccc0ccc0", "0ffff00ffffff0", "0ccccc00ccccc0", "0ffff00ffffff0", "0ccc00ccc0ccc0", "0ff0000000fff0", "0cccccccccccc0", "00000000000000", "0cccccccccccc0", "0cccccccccccc0", "00000000000000" }, ink, shift)
    ret (node, node_error)
}

// The ground of a checked item's slot, 18 x 18: v3 dithers white pixels (every other one, where x + y
// is odd) over the face, and the 16 px `picture` sits 1 in.
fn windows_menu_checked_ground(a: *mem.Arena, picture: widget.Node, flip: bool, plain: bool) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize + 1usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    // (looks4-f) the dither follows the window's screen position: `flip` takes the other phase. A disabled or
    // highlighted checked slot has no dither (search All Cards, toolbars Standard). One node of whole device pixels.
    if !plain {
        var parity = 1u32
        if flip { parity = 0u32 }
        let (dither, dither_error) = winpx.dither(a, 18u32, 18u32, parity, style.hex(16777215u32))
        if dither_error != ok { ret (zero, dither_error) }
        parts[n] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), mem_one(a, dither))
        n += 1usize
    }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = picture
    parts[n] = widget.positioned(0u64, 1.0, 1.0, control.sized_style(16.0, 16.0), held[0usize..1usize])
    n += 1usize
    var ground = windows_flat(15790320u32)
    ground.width = style.Length { Px: 18.0 }
    ground.height = style.Length { Px: 18.0 }
    ret (widget.stack(0u64, ground, parts[0usize..n]), ok)
}

// Disabled text as v3 draws it: the grey text over a white copy 1 px right and below.
fn windows_embossed(a: *mem.Arena, top: widget.Node, under: widget.Node, width: f32) -> (widget.Node, err) {
    let (pair, pair_error) = mem.alloc[widget.Node](a, 4usize)
    if pair_error != ok { ret (zero, TooLarge) }
    pair[2usize] = under
    pair[3usize] = top
    pair[0usize] = widget.positioned(0u64, 1.0, 1.0, style.defaults(), pair[2usize..3usize])
    pair[1usize] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), pair[3usize..4usize])
    ret (widget.stack(0u64, control.sized_style(width, 15.0), pair[0usize..2usize]), ok)
}

// The two-line group rule of a popup menu (#A0A0A0 over white), the full width of the column.
fn windows_menu_rule(a: *mem.Arena) -> (widget.Node, err) {
    let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
    if pair_error != ok { ret (zero, TooLarge) }
    pair[0usize] = windows_rule(0.0, 1.0, 10526880u32)
    pair[1usize] = windows_rule(0.0, 1.0, 16777215u32)
    if style.windows_dark_on() {
        pair[0usize] = windows_rule_raw(0.0, 1.0, 0x3E3E3Eu32)
        pair[1usize] = windows_rule_raw(0.0, 1.0, 0x2C2C2Cu32)
    }
    var line_style = style.defaults()
    line_style.width = style.Length { Percent: 100.0 }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, line_style, pair[0usize..2usize]), ok)
}

// A popup menu as v3's TdxBarSubMenuControl draws it at 100 % (measured from the live captures,
// docs/ui/looks/ref/windows/dialogs/menu-*): a 3 px frame (outer #F0F0F0 / #696969, inner
// white / #A0A0A0) on #F0F0F0, 20 px rows from x 3, a 20 x 20 picture slot (a checked one framed
// #A0A0A0 above and left, white below and right, on a #F8F8F8 dither), the label at 25.5 and
// the shortcut right-aligned ending 29 from the right, Tahoma 12 px black (#A0A0A0 disabled),
// 4 x 7 triangles for submenus (6 from the column's right), a 10 px separator (#A0A0A0 and white
// lines 2 in from the sides), group headers (bold, on the full-width two-line rule), and, past
// `max_height` (0: none), a clipped column over a bottom scroll arrow.
fn windows_bar_menu_at(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, commands: []const BarCommand, dismiss: *const widget.Submit, placement: widget.Placement, offset: geometry.Point, depth: u8, max_height: f32) -> (widget.Node, err) {
    style.windows_dark_enter(t.tokens)
    let dark = style.windows_dark_on()
    if dark {
        let (native_menu, native_menu_error) = windows_dark_menu_at(a, key, t, anchor, label, commands, dismiss, placement, offset, depth)
        ret (native_menu, native_menu_error)
    }
    let (bt, bt_error) = control.windows_bar_theme(a, t)
    if bt_error != ok { ret (zero, bt_error) }
    let (bold_theme, bold_error) = control.windows_bar_theme_bold(a, t)
    if bold_error != ok { ret (zero, bold_error) }
    let (rows, rows_error) = mem.alloc[widget.Node](a, 4usize * commands.len)
    if rows_error != ok { ret (zero, TooLarge) }
    // (looks4-f) The column width v3 gives a menu, found by fitting the ten captured menus (exact
    // for all ten): the frame, the picture slot and the paddings add 46 to the widest row, a row
    // being its label in GDI's Tahoma 12 advances plus, with a shortcut, 14 and the shortcut's width.
    var widest: f32 = 0.0
    var sized = 0usize
    while sized < commands.len {
        let c = &commands[sized]
        if c.header {
            let head_width = 6.5 + windows_gdi_width(c.label, 1u8, true) + 6.0
            if head_width > widest { widest = head_width }
        } else {
            var row_width = 46.0 + windows_gdi_width(c.label, 0u8, true)
            if c.shortcut.len > 0usize { row_width += 14.0 + windows_gdi_width(c.shortcut, 0u8, false) }
            if row_width > widest { widest = row_width }
        }
        sized += 1usize
    }
    var content_height: f32 = 0.0
    var n = 0usize
    var i = 0usize
    while i < commands.len {
        let c = &commands[i]
        let has_submenu = c.submenu.len != 0usize
        if c.header {
            if i > 0usize {
                let (rule_above, above_error) = windows_menu_rule(a)
                if above_error != ok { ret (zero, above_error) }
                rows[n] = rule_above
                n += 1usize
                content_height += 2.0
            }
            var head_caption = control.text_options()
            head_caption.role = .BodyMedium
            head_caption.wrap = .None
            head_caption.weight = 700u32
            let (head_text, _, _, head_error) = windows_gdi_run(a, &bold_theme, head_caption, c.label, style.hex(0u32), 1u8, windows_menu_under(), false)
            if head_error != ok { ret (zero, head_error) }
            let (head_held, head_held_error) = mem.alloc[widget.Node](a, 1usize)
            if head_held_error != ok { ret (zero, TooLarge) }
            head_held[0usize] = head_text
            var head_row = style.defaults()
            var head_lift: f32 = 0.0
            if i == 0usize { head_lift = 1.0 }
            head_row.height = style.Length { Px: 20.0 - 2.0 * head_lift }
            let (head_aligned, head_aligned_error) = mem.alloc[widget.Node](a, 1usize)
            if head_aligned_error != ok { ret (zero, TooLarge) }
            head_aligned[0usize] = widget.aligned(0u64, .Start, .Center, head_row, head_held[0usize..1usize])
            // round 31: a menu's first bold group header (no rule above it) stands one pixel lower than the centred line (live captures)
            rows[n] = widget.padded(0u64, 4.5, 2.0 * head_lift, 0.0, 0.0, style.defaults(), head_aligned[0usize..1usize])
            n += 1usize
            content_height += 20.0
            let (rule_below, below_error) = windows_menu_rule(a)
            if below_error != ok { ret (zero, below_error) }
            rows[n] = rule_below
            n += 1usize
            content_height += 2.0
            i += 1usize
            continue
        }
        if c.separated && i > 0usize && !(commands[i - 1usize].header) {
            let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
            if pair_error != ok { ret (zero, TooLarge) }
            pair[0usize] = windows_rule(0.0, 1.0, 10526880u32)
            pair[1usize] = windows_rule(0.0, 1.0, 16777215u32)
            if dark {
                pair[0usize] = windows_rule_raw(0.0, 1.0, 0x3E3E3Eu32)
                pair[1usize] = windows_rule_raw(0.0, 1.0, 0x2C2C2Cu32)
            }
            var line_style = style.defaults()
            line_style.width = style.Length { Percent: 100.0 }
            let (lines, lines_error) = mem.alloc[widget.Node](a, 1usize)
            if lines_error != ok { ret (zero, TooLarge) }
            lines[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, line_style, pair[0usize..2usize])
            rows[n] = widget.padded(0u64, 2.0, 4.0, 2.0, 4.0, style.defaults(), lines[0usize..1usize])
            n += 1usize
            content_height += 10.0
        }
        let item_key = key + 1u64 + u64(i)
        let state = control.control_state(t, item_key, c.enabled, false)
        // The highlighted row (the pointer's, a keyboard's, or the one whose submenu is open) is
        // #0078D7 with white text from the label's slot on; a row with a picture or a check keeps
        // its 20 px slot (raised, on the face) and the blue starts 1 px after it.
        let highlighted = c.selected || c.submenu_open || state.hovered
        let slotted = c.pictured || c.checked
        // Pictures and checks keep their own ink on a highlighted row (the face shows round them).
        var picture_ink = style.hex(0u32)
        if !c.enabled { picture_ink = style.hex(10526880u32) }
        var ink = style.hex(0u32)
        if !c.enabled { ink = style.hex(10526880u32) }
        // round 13: the native dark menu's disabled text is #6D6D6D (menu-popup-rest, Save)
        if dark && !c.enabled {
            picture_ink = style.hex_raw(0x6D6D6Du32)
            ink = style.hex_raw(0x6D6D6Du32)
        }
        if highlighted {
            ink = style.hex_raw(16777215u32)
            if !c.enabled { ink = style.hex(7171437u32) }
        }
        var look = control.windows_bar_look(state, ink)
        look.background = paint.rgba(0.0, 0.0, 0.0, 0.0)
        look.border_width = 0.0
        look.padding_start = 0.0
        look.padding = 0.0
        look.padding_y = 0.0
        look.min_width = 0.0
        look.min_height = 20.0
        let (parts, parts_error) = mem.alloc[widget.Node](a, 12usize)
        if parts_error != ok { ret (zero, TooLarge) }
        let (held, held_error) = mem.alloc[widget.Node](a, 12usize)
        if held_error != ok { ret (zero, TooLarge) }
        var p = 0usize
        if highlighted {
            var from: f32 = 0.0
            if slotted { from = 21.0 }
            var blue_w = widest - from
            // A highlighted drop-down row keeps its button as a sunken 16 x 20 box on the face.
            if c.split { blue_w = widest - 16.0 - from }
            if dark {
                // (round 7) Windows 11 dark: a neutral #3D3D3D row, the slot included
                parts[p] = windows_rect_raw(0.0, 0.0, widest, 20.0, 0x353535u32)
            } else {
                parts[p] = windows_rect(from, 0.0, blue_w, 20.0, 30935u32)
            }
            p += 1usize
        }
        // The picture slot: a drawn glyph (v3 draws bitmaps), a check or a radio dot; a checked
        // one sits in a sunken frame, a highlighted picture in a raised one.
        var picture = widget.box(0u64, control.sized_style(16.0, 16.0), zero)
        if c.checked && !c.radio && !c.pictured {
            let (tick, tick_error) = windows_menu_check(a, picture_ink)
            if tick_error != ok { ret (zero, tick_error) }
            picture = tick
        }
        if c.pictured && !c.radio && !c.checkable {
            var base_glyph = c.glyph
            var shift_checked = 0usize
            if c.checked { shift_checked = 1usize }
            if c.glyph == .Table || c.glyph == .Sigma { base_glyph = .Picture }
            let (glyph, glyph_error) = control.icon_square(a, picture_ink, base_glyph, 16.0)
            if glyph_error != ok { ret (zero, glyph_error) }
            picture = glyph
            if c.art.len == 256usize && !dark {
                // the application's own picture of the item (BarCommand.art), a 16 x 16 tile of 0xAARRGGBB
                let (tile, tile_error) = wintile.tile_node(a, 16usize, 16usize, c.art)
                if tile_error != ok { ret (zero, tile_error) }
                picture = tile
            }
            if c.glyph == .Table && !dark {
                let (table, table_error) = windows_menu_table(a, picture_ink, 1usize + shift_checked)
                if table_error != ok { ret (zero, table_error) }
                picture = table
            }
            if c.glyph == .Sigma && !dark {
                let (sigma, sigma_error) = windows_menu_sigma(a, picture_ink, 1usize + shift_checked)
                if sigma_error != ok { ret (zero, sigma_error) }
                picture = sigma
            }
        }
        if c.radio && c.checked {
            let (dot, dot_error) = overlay.menu_radio_dot(a, picture_ink, 16.0)
            if dot_error != ok { ret (zero, dot_error) }
            picture = dot
        }
        if slotted {
            let (slot_held, slot_error) = mem.alloc[widget.Node](a, 1usize)
            if slot_error != ok { ret (zero, TooLarge) }
            slot_held[0usize] = picture
            var slot = widget.padded(0u64, 2.0, 2.0, 0.0, 0.0, control.sized_style(20.0, 20.0), slot_held[0usize..1usize])
            if c.checked && dark {
                // (round 7) the check slot: a #383838 square framed #5A5A5A (no dither, no bevel)
                var boxed = windows_flat_raw(0x383838u32)
                boxed.width = style.Length { Px: 20.0 }
                boxed.height = style.Length { Px: 20.0 }
                boxed.border = style.Border { width: 1.0, color: style.hex_raw(0x5A5A5Au32) }
                let (boxed_held, boxed_held_error) = mem.alloc[widget.Node](a, 1usize)
                if boxed_held_error != ok { ret (zero, TooLarge) }
                boxed_held[0usize] = picture
                slot = widget.padded(0u64, 1.0, 1.0, 0.0, 0.0, boxed, boxed_held[0usize..1usize])
            } else if c.checked {
                let (inner, inner_error) = windows_menu_checked_ground(a, picture, c.dither_flip, !c.enabled || highlighted)
                if inner_error != ok { ret (zero, inner_error) }
                let (framed_slot, framed_slot_error) = windows_bevel(a, 10526880u32, 16777215u32, inner, 20.0, 20.0)
                if framed_slot_error != ok { ret (zero, framed_slot_error) }
                slot = framed_slot
            } else if highlighted && !dark {
                let (lifted_held, lifted_held_error) = mem.alloc[widget.Node](a, 1usize)
                if lifted_held_error != ok { ret (zero, TooLarge) }
                lifted_held[0usize] = picture
                var ground = windows_menu_flat()
                ground.width = style.Length { Px: 18.0 }
                ground.height = style.Length { Px: 18.0 }
                let (raised_inner, raised_inner_error) = mem.alloc[widget.Node](a, 1usize)
                if raised_inner_error != ok { ret (zero, TooLarge) }
                raised_inner[0usize] = widget.padded(0u64, 1.0, 1.0, 0.0, 0.0, ground, lifted_held[0usize..1usize])
                let (raised, raised_error) = windows_bevel(a, 16777215u32, 10526880u32, raised_inner[0usize], 20.0, 20.0)
                if raised_error != ok { ret (zero, raised_error) }
                slot = raised
            }
            held[p] = slot
            parts[p] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), held[p..p + 1usize])
            p += 1usize
        }
        var caption = control.text_options()
        caption.role = .BodyMedium
        caption.wrap = .None
        let (said, plain_label, said_width, said_error) = windows_gdi_run(a, &bt, caption, c.label, ink, 0u8, windows_menu_under(), false)
        if said_error != ok { ret (zero, said_error) }
        var said_node = said
        if !c.enabled && !highlighted && !dark {
            let (white_label, _, _, white_error) = windows_gdi_run(a, &bt, caption, c.label, style.hex(16777215u32), 0u8, windows_menu_under(), false)
            if white_error != ok { ret (zero, white_error) }
            let (lifted_label, lifted_error) = windows_embossed(a, said, white_label, said_width)
            if lifted_error != ok { ret (zero, lifted_error) }
            said_node = lifted_label
        }
        held[p] = said_node
        parts[p] = widget.positioned(0u64, windows_menu_label_x(), windows_menu_text_y(), style.defaults(), held[p..p + 1usize])
        p += 1usize
        if c.shortcut.len > 0usize {
            let (keys_node, _, keys_width, keys_error) = windows_gdi_run(a, &bt, caption, c.shortcut, ink, 0u8, 0.0, false)
            if keys_error != ok { ret (zero, keys_error) }
            var keys_held = keys_node
            if !c.enabled && !highlighted && !dark {
                let (white_keys, _, _, white_keys_error) = windows_gdi_run(a, &bt, caption, c.shortcut, style.hex(16777215u32), 0u8, 0.0, false)
                if white_keys_error != ok { ret (zero, white_keys_error) }
                let (lifted_keys, lifted_keys_error) = windows_embossed(a, keys_node, white_keys, keys_width)
                if lifted_keys_error != ok { ret (zero, lifted_keys_error) }
                keys_held = lifted_keys
            }
            held[p] = keys_held
            parts[p] = widget.positioned(0u64, widest - windows_menu_shortcut_gap() - keys_width, windows_menu_text_y(), style.defaults(), held[p..p + 1usize])
            p += 1usize
        }
        if c.split && !highlighted {
            // The drop-down button: a #A0A0A0 and a white line, 17 and 16 in from the right.
            parts[p] = windows_rect(widest - 17.0, 0.0, 1.0, 20.0, 10526880u32)
            p += 1usize
            parts[p] = windows_rect(widest - 16.0, 0.0, 1.0, 20.0, 16777215u32)
            p += 1usize
        }
        if c.split && highlighted {
            var face = windows_menu_flat()
            face.width = style.Length { Px: 14.0 }
            face.height = style.Length { Px: 18.0 }
            let (face_held, face_held_error) = mem.alloc[widget.Node](a, 1usize)
            if face_held_error != ok { ret (zero, TooLarge) }
            face_held[0usize] = widget.box(0u64, face, zero)
            let (sunk, sunk_error) = windows_bevel(a, 10526880u32, 16777215u32, face_held[0usize], 16.0, 20.0)
            if sunk_error != ok { ret (zero, sunk_error) }
            held[p] = sunk
            parts[p] = widget.positioned(0u64, widest - 16.0, 0.0, style.defaults(), held[p..p + 1usize])
            p += 1usize
        }
        if has_submenu || c.split {
            var arrow_ink = ink
            if c.split && highlighted { arrow_ink = style.hex(0u32) }
            let (arrow, arrow_error) = windows_menu_arrow_right(a, arrow_ink)
            if arrow_error != ok { ret (zero, arrow_error) }
            if !c.enabled && !highlighted && !dark {
                // A disabled arrow, like disabled text, has a white copy 1 px right and below.
                let (white_arrow, white_arrow_error) = windows_menu_arrow_right(a, style.hex(16777215u32))
                if white_arrow_error != ok { ret (zero, white_arrow_error) }
                held[p] = white_arrow
                parts[p] = widget.positioned(0u64, widest - 9.0, 1.0, style.defaults(), held[p..p + 1usize])
                p += 1usize
            }
            held[p] = arrow
            parts[p] = widget.positioned(0u64, widest - 10.0, 0.0, style.defaults(), held[p..p + 1usize])
            p += 1usize
        }
        let content = widget.stack(0u64, control.sized_style(widest, 20.0), parts[0usize..p])
        var sem_states = 0u32
        if c.checked { sem_states = accessibility.STATE_CHECKED }
        var semantic_role = 22u8
        if c.checkable || c.checked { semantic_role = accessibility.ROLE_MENU_ITEM_CHECKBOX }
        if c.radio { semantic_role = accessibility.ROLE_MENU_ITEM_RADIO }
        var sem_actions = 0u32
        var controls = 0u64
        var chosen = &c.action
        let submenu_key = key * 32u64 + 16u64 + u64(i)
        if has_submenu {
            sem_actions = accessibility.ACTION_SHOW_MENU
            controls = submenu_key
            chosen = &c.submenu_toggle
            if c.submenu_open { sem_states = sem_states | accessibility.STATE_EXPANDED }
        }
        let (made, made_error) = control.pressable_states_fill(a, item_key, t, semantic_role, plain_label, look, c.enabled, false, sem_states, sem_actions, controls, chosen, true, content)
        if made_error != ok { ret (zero, made_error) }
        rows[n] = made
        n += 1usize
        content_height += 20.0
        if has_submenu {
            let (nested, nested_error) = bar_menu_at(a, submenu_key, t, item_key, c.label, c.submenu, c.submenu_open, &c.submenu_toggle, .Right, geometry.Point { x: -2.0, y: -3.0 }, depth + 1u8)
            if nested_error != ok { ret (zero, nested_error) }
            rows[n] = nested
            n += 1usize
        }
        i += 1usize
    }
    widest = f32(usize(widest + 0.5))
    var column_style = windows_menu_flat()
    column_style.width = style.Length { Px: widest }
    column_style.height = style.Length { Px: content_height }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, column_style, rows[0usize..n])
    var body = column[0usize]
    let tail: f32 = 1.0
    if max_height > 0.0 && content_height > max_height - 26.0 {
        // Clipped to the room the screen leaves, over the scroll arrow strip (20 tall, centred).
        var view = windows_menu_flat()
        view.width = style.Length { Px: widest }
        view.height = style.Length { Px: max_height - 26.0 }
        view.overflow = .Clip
        let (arrow_down, arrow_down_error) = windows_menu_arrow_down(a, style.hex(0u32))
        if arrow_down_error != ok { ret (zero, arrow_down_error) }
        let (strip_held, strip_held_error) = mem.alloc[widget.Node](a, 1usize)
        if strip_held_error != ok { ret (zero, TooLarge) }
        strip_held[0usize] = arrow_down
        var strip_style = windows_menu_flat()
        strip_style.width = style.Length { Px: widest }
        strip_style.height = style.Length { Px: 20.0 }
        let (viewport, viewport_error) = mem.alloc[widget.Node](a, 2usize)
        if viewport_error != ok { ret (zero, TooLarge) }
        let hidden_thumb = paint.rgba(0.0, 0.0, 0.0, 0.0)
        viewport[0usize] = widget.scroll(0u64, widget.Scroll { axis: .Vertical, offset: 0.0, overscroll: .Clamp, momentum: false, scrollbar: false, thumb: hidden_thumb, change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: zero }, view, column[0usize..1usize])
        // Left of the arrow: the middle of the strip, down to a whole pixel.
        viewport[1usize] = widget.padded(0u64, f32(usize((widest - 9.0) * 0.5)), 0.0, 0.0, 0.0, strip_style, strip_held[0usize..1usize])
        body = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, windows_menu_flat(), viewport[0usize..2usize])
    }
    let (padded_column, padded_error) = mem.alloc[widget.Node](a, 1usize)
    if padded_error != ok { ret (zero, TooLarge) }
    let (body_held, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body_held[0usize] = body
    padded_column[0usize] = widget.padded(0u64, 1.0, 1.0, 1.0, tail, windows_menu_flat(), body_held[0usize..1usize])
    var framed: widget.Node = zero
    if dark {
        // (round 7) Windows 11 dark flyout: one #808080 line (native dark #32768) round the #2C2C2C face
        let (ring_held, ring_held_error) = mem.alloc[widget.Node](a, 1usize)
        if ring_held_error != ok { ret (zero, TooLarge) }
        ring_held[0usize] = widget.padded(0u64, 1.0, 1.0, 1.0, 1.0, windows_menu_flat(), padded_column[0usize..1usize])
        framed = widget.padded(0u64, 1.0, 1.0, 1.0, 1.0, windows_flat_raw(0x808080u32), ring_held[0usize..1usize])
    } else {
        let (inner_ring, inner_ring_error) = windows_bevel(a, 16777215u32, 10526880u32, padded_column[0usize], 0.0, 0.0)
        if inner_ring_error != ok { ret (zero, inner_ring_error) }
        let (outer, outer_error) = windows_bevel(a, 15790320u32, 6908265u32, inner_ring, 0.0, 0.0)
        if outer_error != ok { ret (zero, outer_error) }
        framed = outer
    }
    var shadowed = style.defaults()
    // (looks4-f) no drop shadow: the captures are the popup window alone and show none.
    let (shadow_held, shadow_error) = mem.alloc[widget.Node](a, 1usize)
    if shadow_error != ok { ret (zero, TooLarge) }
    shadow_held[0usize] = framed
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: zero, cancel_action: *dismiss, keys: zero }, shadowed, shadow_held[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 21u8
    sem.label = label
    let (lifted, lifted_error) = mem.alloc[widget.Node](a, 1usize)
    if lifted_error != ok { ret (zero, TooLarge) }
    lifted[0usize] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    ret (widget.overlay(key, widget.Overlay { anchor: anchor, placement: placement, offset: offset, modal: true, dismiss: *dismiss }, style.defaults(), lifted[0usize..1usize]), ok)
}

// A status panel (`width` x 17), sunken as v3 draws it at 100 %: a #BBBBBB line above, a dark
// line at its left (`tone`: #A0A0A0 at the bar's left, fading to #B5B5B5 along it) with a soft
// #E3E3E3 beside it on every panel but the first, a #F5F5F5 line below and a #FCFCFC and
// #F3F3F3 pair at its right. The text sits 3 in (the first panel centres it).
fn windows_status_panel(a: *mem.Arena, content: widget.Node, width: f32, last: bool, first: bool, centered: bool) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if style.windows_dark_on() {
        // round 84: the light panel's sunken bevel through the dark map (v3's #A0A0A0 line above and at the left, the #FFFFFF column inside the
        // right edge): the dark control frame #828790 (3.8 : 1 on the #2B2B2B bar) above and at the left, #3A3A3A inside the right edge
        var top_line = width - 2.0
        if last { top_line = width - 1.0 }
        parts[n] = windows_rect_raw(0.0, 0.0, top_line, 1.0, 0x828790u32)
        n += 1usize
        parts[n] = windows_rect_raw(0.0, 0.0, 1.0, 17.0, 0x828790u32)
        n += 1usize
        if !last {
            parts[n] = windows_rect_raw(width - 2.0, 0.0, 1.0, 17.0, 0x3A3A3Au32)
            n += 1usize
        }
    } else {
    parts[n] = windows_rect(0.0, 0.0, width, 17.0, 15790320u32)
    n += 1usize
    // The 1:1 capture: #A0A0A0 above and at the left, a #FFFFFF column inside the right edge (the last panel has none and its top
    // line runs to its edge), the top line stopping before that column.
    var top_line = width - 2.0
    if last { top_line = width - 1.0 }
    parts[n] = windows_rect(0.0, 0.0, top_line, 1.0, 10526880u32)
    n += 1usize
    parts[n] = windows_rect(0.0, 0.0, 1.0, 17.0, 10526880u32)
    n += 1usize
    if !last {
        parts[n] = windows_rect(width - 2.0, 0.0, 1.0, 17.0, 16777215u32)
        n += 1usize
    }
    }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = content
    var box = style.defaults()
    box.width = style.Length { Px: width }
    box.height = style.Length { Px: 17.0 }
    if centered {
        parts[n] = widget.aligned(0u64, .Center, .Center, box, held[0usize..1usize])
    } else {
        let (nudged, nudged_error) = mem.alloc[widget.Node](a, 1usize)
        if nudged_error != ok { ret (zero, TooLarge) }
        nudged[0usize] = widget.padded(0u64, 3.0, 0.0, 0.0, 0.0, style.defaults(), held[0usize..1usize])
        parts[n] = widget.aligned(0u64, .Start, .Center, box, nudged[0usize..1usize])
    }
    n += 1usize
    ret (widget.stack(0u64, control.sized_style(width, 17.0), parts[0usize..n]), ok)
}

// The size grip: three diagonal strokes (#E9E9E9 #BDBDBD #AEAEAE #DADADA after a #F3F3F3 lead)
// climbing from the bottom-right corner, 12 rows, 13 wide; measured pixel by pixel from
// the live capture (bar rows 6 to 17). One row of pixels per stack (a node holds at most 64
// children), the rows in one 13 x 12 stack to place at the corner.
fn windows_status_grip(a: *mem.Arena) -> (widget.Node, err) {
    if style.windows_dark_on() {
        // (round 7) three diagonal strokes of 2 px dots, #6E6E6E to #4A4A4A, climbing from the corner
        let (dots, dots_error) = mem.alloc[widget.Node](a, 6usize)
        if dots_error != ok { ret (zero, TooLarge) }
        var n = 0usize
        var r = 0usize
        while r < 3usize {
            var c = 0usize
            while c <= r {
                if n < 6usize {
                    dots[n] = windows_rect_raw(10.0 - 4.0 * f32(c), 10.0 - 4.0 * f32(r - c), 2.0, 2.0, 0x6E6E6Eu32)
                    n += 1usize
                }
                c += 1usize
            }
            r += 1usize
        }
        ret (widget.stack(0u64, control.sized_style(13.0, 12.0), dots[0usize..n]), ok)
    }
    // Three diagonal strokes (1:1 capture): along a pixel's distance d from the corner diagonal (x + y), 0 is #FFFFFF, 1 and 2 are
    // #A0A0A0 and 3 is the face, repeating; tile x 12 is the bar's white edge column, drawn by the bar.
    let (rows, rows_error) = mem.alloc[widget.Node](a, 12usize)
    if rows_error != ok { ret (zero, TooLarge) }
    var ty = 0usize
    while ty < 12usize {
        let (dots, dots_error) = mem.alloc[widget.Node](a, 12usize)
        if dots_error != ok { ret (zero, TooLarge) }
        var count = 0usize
        var tx = 11usize - ty
        while tx < 12usize {
            let d = (tx + ty - 11usize) % 4usize
            if d < 3usize {
                var shade = 16777215u32
                if d > 0usize { shade = 10526880u32 }
                dots[count] = windows_rect(f32(tx), 0.0, 1.0, 1.0, shade)
                count += 1usize
            }
            tx += 1usize
        }
        let (line, line_error) = mem.alloc[widget.Node](a, 1usize)
        if line_error != ok { ret (zero, TooLarge) }
        line[0usize] = widget.stack(0u64, control.sized_style(13.0, 1.0), dots[0usize..count])
        rows[ty] = widget.positioned(0u64, 0.0, f32(ty), control.sized_style(13.0, 1.0), line[0usize..1usize])
        ty += 1usize
    }
    ret (widget.stack(0u64, control.sized_style(13.0, 12.0), rows[0usize..12usize]), ok)
}

// The status bar: 19 tall (v3 at 100 %: #D4D4D4 above, #FFFFFF below, panels of 17 between),
// Tahoma 11, the panels one px apart, in order and then the end group at the right, a panel
// with `fills` takes the rest, and the size grip at the far corner.
fn windows_status_bar_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, items: []const StatusItem, width: f32) -> (widget.Node, err) {
    style.windows_dark_enter(t.tokens)
    let dark = style.windows_dark_on()
    let (bt, bt_error) = control.windows_bar_theme(a, t)
    if bt_error != ok { ret (zero, bt_error) }
    let (contents, contents_error) = mem.alloc[widget.Node](a, items.len)
    if contents_error != ok { ret (zero, TooLarge) }
    let (sizes, sizes_error) = mem.alloc[f32](a, items.len)
    if sizes_error != ok { ret (zero, TooLarge) }
    var total: f32 = 0.0
    var fill_at = items.len
    var i = 0usize
    while i < items.len {
        let item = &items[i]
        var caption = control.text_options()
        caption.role = .BodyMedium
        caption.wrap = .None
        caption.size = 11.0
        var ink = style.hex(0u32)
        if item.tone == .Error { ink = style.color(t.tokens, .Error) }
        var content: widget.Node = zero
        var panel_width: f32 = 24.0
        if item.progress >= 0.0 {
            // The container panel's progress bar: grey track, native green fill (guessed).
            var share = item.progress
            if share > 1.0 { share = 1.0 }
            let (fills, fills_error) = mem.alloc[widget.Node](a, 1usize)
            if fills_error != ok { ret (zero, TooLarge) }
            fills[0usize] = windows_rule(128.0 * share, 9.0, 441381u32)
            var track = windows_flat(15132390u32)
            track.width = style.Length { Px: 130.0 }
            track.height = style.Length { Px: 11.0 }
            track.border = style.Border { width: 1.0, color: style.hex(12303291u32) }
            let (track_held, track_error) = mem.alloc[widget.Node](a, 1usize)
            if track_error != ok { ret (zero, TooLarge) }
            track_held[0usize] = widget.box(0u64, track, fills[0usize..1usize])
            content = widget.padded(0u64, 3.0, 0.0, 0.0, 0.0, style.defaults(), track_held[0usize..1usize])
            panel_width = 140.0
        } else {
            // (looks4-f) glyph by glyph at GDI's Tahoma 11 advances, as v3's status text is set
            let (said, _, said_run_width, said_error) = windows_gdi_run(a, &bt, caption, item.text, ink, 2u8, 2.0, false)
            if said_error != ok { ret (zero, said_error) }
            let (said_held, said_held_error) = mem.alloc[widget.Node](a, 1usize)
            if said_held_error != ok { ret (zero, TooLarge) }
            said_held[0usize] = said
            // GDI centres on whole pixels (the odd pixel goes right): 1 px of air on the right
            // when the slack is odd.
            var air: f32 = 0.0
            if item.centered && item.panel_width > said_run_width && usize(item.panel_width - said_run_width) % 2usize == 1usize { air = 1.0 }
            content = widget.padded(0u64, 0.0, 0.0, air, 0.0, style.defaults(), said_held[0usize..1usize])
            panel_width = said_run_width + 20.0
            if panel_width < 24.0 { panel_width = 24.0 }
        }
        var shown = content
        if widget.submit_set(item.action.invoke) {
            let state = control.control_state(t, key + 1u64 + u64(i), true, false)
            var look = control.windows_bar_look(state, ink)
            // (looks5-f) a status panel has no hover look in v3 (the four hover grabs are pixel-identical to rest)
            look.background = paint.rgba(0.0, 0.0, 0.0, 0.0)
            look.border = paint.rgba(0.0, 0.0, 0.0, 0.0)
            look.padding = 0.0
            look.padding_y = 0.0
            look.min_width = 0.0
            look.min_height = 15.0
            let (pressed, pressed_error) = control.pressable(a, key + 1u64 + u64(i), t, 3u8, item.text, look, true, false, &item.action, content)
            if pressed_error != ok { ret (zero, pressed_error) }
            shown = pressed
        } else if i == 0usize {
            let (lives, lives_error) = mem.alloc[widget.Node](a, 1usize)
            if lives_error != ok { ret (zero, TooLarge) }
            lives[0usize] = content
            var live: widget.Semantics = zero
            live.role = 26u8
            live.label = item.text
            live.live = 1u8
            shown = widget.semantics(0u64, live, style.defaults(), lives[0usize..1usize])
        }
        contents[i] = shown
        if item.panel_width > 0.0 { panel_width = item.panel_width }
        sizes[i] = panel_width
        if item.fills {
            fill_at = i
        } else {
            total += panel_width
        }
        i += 1usize
    }
    if fill_at < items.len {
        var rest = width - total - f32(items.len - 1usize)
        if rest < 24.0 { rest = 24.0 }
        sizes[fill_at] = rest
        total += rest
    }
    // Starts in order from the left, ends in order to the right edge, one px apart.
    var end_total: f32 = 0.0
    var ends = 0usize
    i = 0usize
    while i < items.len {
        if items[i].end {
            end_total += sizes[i] + 1.0
            ends += 1usize
        }
        i += 1usize
    }
    let (row, row_error) = mem.alloc[widget.Node](a, items.len + 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    var made = 0usize
    var at: f32 = 0.0
    var end_at = width - end_total + 1.0
    // The white line below the panels is cut for the 2 px at each joint between two panels.
    let (joints, joints_error) = mem.alloc[widget.Node](a, items.len + 1usize)
    if joints_error != ok { ret (zero, TooLarge) }
    var jn = 0usize
    var pass = 0usize
    while pass < 2usize {
        i = 0usize
        while i < items.len {
            if items[i].end == (pass == 1usize) {
                var left = at
                if pass == 1usize { left = end_at }
                let (panel, panel_error) = windows_status_panel(a, contents[i], sizes[i], left + sizes[i] >= width - 1.0, left < 1.0, items[i].centered)
                if panel_error != ok { ret (zero, panel_error) }
                row[made] = panel
                made += 1usize
                if left >= 1.0 {
                    joints[jn] = windows_rect(left - 2.0, 18.0, 2.0, 1.0, 15790320u32)
                    jn += 1usize
                }
                if pass == 1usize { end_at += sizes[i] + 1.0 } else { at += sizes[i] + 1.0 }
            }
            i += 1usize
        }
        if pass == 0usize && fill_at == items.len {
            row[made] = widget.spacer(0u64, 1.0)
            made += 1usize
        }
        pass += 1usize
    }
    var line = style.defaults()
    line.width = style.Length { Px: width }
    line.height = style.Length { Px: 17.0 }
    let (panels, panels_error) = mem.alloc[widget.Node](a, 1usize)
    if panels_error != ok { ret (zero, TooLarge) }
    panels[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 1.0 }, line, row[0usize..made])
    let (parts, parts_error) = mem.alloc[widget.Node](a, 220usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if dark {
        // (round 7) a flat #2B2B2B bar under a #3D3D3D line
        parts[n] = windows_rect_raw(0.0, 0.0, width, 19.0, 0x2B2B2Bu32)
        n += 1usize
        parts[n] = windows_rect_raw(0.0, 0.0, width, 1.0, 0x353535u32)
        n += 1usize
    } else {
        parts[n] = windows_rect(0.0, 0.0, width, 19.0, 15790320u32)
        n += 1usize
        parts[n] = windows_rect(0.0, 18.0, width, 1.0, 16777215u32)
        n += 1usize
        parts[n] = widget.stack(0u64, control.sized_style(width, 19.0), joints[0usize..jn])
        n += 1usize
    }
    parts[n] = widget.positioned(0u64, 0.0, 1.0, line, panels[0usize..1usize])
    n += 1usize
    let (grip, grip_error) = windows_status_grip(a)
    if grip_error != ok { ret (zero, grip_error) }
    let (grip_held, grip_held_error) = mem.alloc[widget.Node](a, 1usize)
    if grip_held_error != ok { ret (zero, TooLarge) }
    grip_held[0usize] = grip
    parts[n] = widget.positioned(0u64, width - 13.0, 6.0, control.sized_style(13.0, 12.0), grip_held[0usize..1usize])
    n += 1usize
    if !dark {
        // the bar's last column is white from the panels' top to the white line
        parts[n] = windows_rect(width - 1.0, 1.0, 1.0, 18.0, 16777215u32)
        n += 1usize
    }
    ret (widget.stack(0u64, control.sized_style(width, 19.0), parts[0usize..n]), ok)
}

// ---- (looks4-f) v3's menu text as GDI sets it. Tahoma 12 px at 100 % has hinted whole-pixel
// advances (the sum of the glyphs' advances, no kerning); a popup menu is sized from them (see
// windows_menu_column_width) and the glyphs are drawn one by one at those pitches so the ink
// lands where v3's does. One char per glyph from space (32) to tilde (126), 48 + the advance.
fn windows_gdi_regular() -> str { ret "44597<83557844457777777777449996;8778768845769897977888<787555977676774772362:777745576:6656569" }
fn windows_gdi_bold() -> str { ret "45698>93558:4547888888888844:::7:988976895687;898998788<877575:87786875883473;888856687;776777:" }

fn windows_gdi_advance(b: u8, face: u8) -> f32 {
    if b < 32u8 || b > 126u8 { ret 7.0 }
    var table = windows_gdi_regular()
    if face == 1u8 { table = windows_gdi_bold() }
    if face == 2u8 { table = windows_gdi_regular_11() }
    ret f32(u32(table[usize(b - 32u8)]) - 48u32)
}

// The width of `text` (with its `&` mnemonic marker dropped when `marked`) in GDI's advances.
fn windows_gdi_width(text: str, face: u8, marked: bool) -> f32 {
    var amp = text.len
    if marked { amp = windows_mnemonic_at(text) }
    var total: f32 = 0.0
    var i = 0usize
    while i < text.len {
        if i != amp { total += windows_gdi_advance(text[i], face) }
        i += 1usize
    }
    ret total
}

// A label drawn glyph by glyph at GDI's pitch (see above). Answers the node, the label without its
// `&` and the width. The `&` letter gets v3's underline: one row of the letter's advance, `under`
// below the baseline. `t` is the bar theme (Tahoma 12 leading, bold when `bold`).
fn windows_gdi_run(a: *mem.Arena, t: *const control.Theme, caption: control.TextOptions, label: str, ink: paint.Color, face: u8, under: f32, soft: bool) -> (widget.Node, str, f32, err) {
    let amp = windows_mnemonic_at(label)
    let (plain, plain_error) = windows_without_amp(a, label)
    if plain_error != ok { ret (zero, label, 0.0, plain_error) }
    let (_, _, baseline, metrics_error) = control.run_metrics_faced(a, t, caption, "x")
    if metrics_error != ok { ret (zero, plain, 0.0, metrics_error) }
    let (text_look, style_error) = control.text_style_faced(a, t, caption)
    if style_error != ok { ret (zero, plain, 0.0, style_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, plain.len + 2usize)
    if parts_error != ok { ret (zero, plain, 0.0, TooLarge) }
    let (held, held_error) = mem.alloc[widget.Node](a, plain.len + 2usize)
    if held_error != ok { ret (zero, plain, 0.0, TooLarge) }
    var n = 0usize
    var x: f32 = 0.0
    var i = 0usize
    while i < plain.len {
        let advance = windows_gdi_advance(plain[i], face)
        if plain[i] != 32u8 {
            let (glyph, glyph_error) = control.colored_text(a, 0u64, plain[i..i + 1usize], t, caption, ink)
            if glyph_error != ok { ret (zero, plain, 0.0, glyph_error) }
            held[n] = glyph
            parts[n] = widget.positioned(0u64, x, 0.0, style.defaults(), held[n..n + 1usize])
            n += 1usize
        }
        if i == amp && amp < label.len {
            var rule = control.sized_style(advance, 1.0)
            rule.background = paint.Brush { Solid: ink }
            parts[n] = widget.positioned(0u64, x, f32(usize(baseline + under + 0.5)), rule, zero)
            n += 1usize
            if soft {
                // The bar's titles carry a second, fainter row (35 % ink).
                var faint = control.sized_style(advance, 1.0)
                faint.background = paint.Brush { Solid: style.mix(ink, style.hex(15790320u32), 0.65) }
                parts[n] = widget.positioned(0u64, x, baseline + under + 1.0, faint, zero)
                n += 1usize
            }
        }
        x += advance
        i += 1usize
    }
    ret (widget.stack(0u64, control.sized_style(x, text_look.line_height), parts[0usize..n]), plain, x, ok)
}

// (looks4-f) Where v3 puts a menu row's parts, in the row's own coordinates (column x 0 is the
// frame's inner edge, outer x 3): the label's origin, the shortcut's gap to the right edge, the
// text's top inside the 20 px row and the mnemonic underline's row below the baseline.
fn windows_menu_label_x() -> f32 { ret 23.0 }
fn windows_menu_shortcut_gap() -> f32 { ret 25.0 }
fn windows_menu_text_y() -> f32 { ret 2.0 }
fn windows_menu_under() -> f32 { ret 2.0 }

// (looks4-f) The box of a hot bar title (raised) and of an open one (sunken), pixel rows read from
// the live captures (states/main-window-rest, where the pointer rested on View, and
// states/menu-bar-open-title-*). `bw` is the title's width; each fills `parts` and answers how many.
fn windows_title_box_hot(parts: []widget.Node, bw: f32, along: f32) -> usize {
    // The raised box of the 1:1 captures: #FFFFFF top and left, #A0A0A0 right and bottom, one px, nothing around it.
    parts[0usize] = windows_rect(0.0, 0.0, bw - 1.0, 1.0, 16777215u32)
    parts[1usize] = windows_rect(0.0, 1.0, 1.0, 18.0, 16777215u32)
    parts[2usize] = windows_rect(bw - 1.0, 0.0, 1.0, 20.0, 10526880u32)
    parts[3usize] = windows_rect(0.0, 19.0, bw - 1.0, 1.0, 10526880u32)
    ret 4usize
}

// The open (sunken) title's box (states/menu-bar-open-title-*, 1:1).
fn windows_title_box_open(parts: []widget.Node, bw: f32, along: f32) -> usize {
    // The sunken box of the 1:1 captures: #A0A0A0 top and left, #FFFFFF right and bottom, one px, nothing around it.
    parts[0usize] = windows_rect(0.0, 0.0, bw - 1.0, 1.0, 10526880u32)
    parts[1usize] = windows_rect(0.0, 1.0, 1.0, 18.0, 10526880u32)
    parts[2usize] = windows_rect(bw - 1.0, 0.0, 1.0, 20.0, 16777215u32)
    parts[3usize] = windows_rect(0.0, 19.0, bw - 1.0, 1.0, 16777215u32)
    ret 4usize
}

// (looks4-f) A bar separator as the live toolbar draws it: 6 x 22 (2 air, a dark and a light
// column, 2 air), 21 full rows and a faded last one; the greys drift lighter / darker along the
// window (#A3 / #FC at the left to #B2 / #EA at x 372, measured), so the caller names them.
fn windows_bar_separator_tone(a: *mem.Arena) -> (widget.Node, err) {
    if style.windows_dark_on() {
        let (flat, flat_error) = windows_bar_separator(a, 21.0)
        ret (flat, flat_error)
    }
    // The 1:1 capture: a #A0A0A0 and a #FFFFFF column, 22 rows from the bar's row 1, the same in every bar.
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = windows_rect(2.0, -1.0, 1.0, 22.0, 10526880u32)
    parts[1usize] = windows_rect(3.0, -1.0, 1.0, 22.0, 16777215u32)
    ret (widget.stack(0u64, control.sized_style(6.0, 22.0), parts[0usize..2usize]), ok)
}

// (looks4-f) Tahoma 11 px (8 pt, v3's status bar text): GDI's whole-pixel advances, face 2.
fn windows_gdi_regular_11() -> str { ret "34486;72446844446666666666448885:7677667745658786876676:666444866665664662352866664546686655458" }


// ---- looks4-e: the status bar of the report preview window (live capture dialogs/reports-*@1x.png), a flat bar without
// the main window's panel edges, joints or grip: a #DFDFDF line on top, #F5F5F5 at the foot, the first panel's text 1 px in
// and 3 down, a two pixel separator (#D9D9D9, #EEEEEE) at the end of each panel but the last. An item whose `drop_order` is
// 77 in first place selects it; `panel_width` is the width up to the separator's first pixel.
fn windows_status_bar_report(a: *mem.Arena, key: widget.Key, t: *const control.Theme, items: []const StatusItem, width: f32) -> (widget.Node, err) {
    style.windows_dark_enter(t.tokens)
    if style.windows_dark_on() {
        let (shown, shown_error) = windows_status_bar_report_dark(a, key, t, items, width)
        ret (shown, shown_error)
    }
    let (bt, bt_error) = control.windows_bar_theme(a, t)
    if bt_error != ok { ret (zero, bt_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize * items.len + 6usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    parts[n] = windows_rect(0.0, 0.0, width, 19.0, 15790320u32)
    n += 1usize
    parts[n] = windows_rect(0.0, 18.0, width, 1.0, 16119285u32)
    n += 1usize
    var at: f32 = 0.0
    var i = 0usize
    while i < items.len {
        var caption = control.text_options()
        caption.role = .BodyMedium
        caption.wrap = .None
        caption.size = 12.0
        if items[i].text.len != 0usize {
            // the preview form's TStatusBar draws Segoe UI 9 pt (12 px; the 57 px ink of "Page 1 of 1"), not Tahoma
            let (said, said_error) = control.colored_text(a, 0u64, items[i].text, t, caption, style.hex(0u32))
            if said_error != ok { ret (zero, said_error) }
            let (said_run_width, _, _, said_metrics_error) = control.run_metrics_faced(a, t, caption, items[i].text)
            if said_metrics_error != ok { ret (zero, said_metrics_error) }
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = said
            parts[n] = widget.positioned(0u64, at + 2.0, 1.0, control.sized_style(said_run_width, 15.0), held[0usize..1usize])
            n += 1usize
        }
        if items[i].panel_width > 0.0 && !items[i].fills {
            at += items[i].panel_width
            // a one pixel #D7D7D7 separator (the 1:1 capture)
            parts[n] = windows_rect(at, 1.0, 1.0, 16.0, 14145495u32)
            n += 1usize
            at += 2.0
        }
        i += 1usize
    }
    // the bar's last column is a separator too
    parts[n] = windows_rect(width - 1.0, 1.0, 1.0, 16.0, 14145495u32)
    n += 1usize
    ret (widget.stack(0u64, control.sized_style(width, 19.0), parts[0usize..n]), ok)
}

// The report bar under the Windows dark palette (no capture in that palette): the earlier drawing.
fn windows_status_bar_report_dark(a: *mem.Arena, key: widget.Key, t: *const control.Theme, items: []const StatusItem, width: f32) -> (widget.Node, err) {
    style.windows_dark_enter(t.tokens)
    let (bt, bt_error) = control.windows_bar_theme(a, t)
    if bt_error != ok { ret (zero, bt_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize * items.len + 6usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    parts[n] = windows_rect(0.0, 0.0, width, 19.0, 15790320u32)
    n += 1usize
    parts[n] = windows_rect(0.0, 0.0, width, 1.0, 14671839u32)
    n += 1usize
    parts[n] = windows_rect(0.0, 18.0, width, 1.0, 16119285u32)
    n += 1usize
    var at: f32 = 0.0
    var i = 0usize
    while i < items.len {
        var caption = control.text_options()
        caption.role = .BodyMedium
        caption.wrap = .None
        caption.size = 12.0
        if items[i].text.len != 0usize {
            // the preview form's TStatusBar draws Segoe UI 9 pt (12 px; the 57 px ink of "Page 1 of 1"), not Tahoma
            let (said, said_error) = control.colored_text(a, 0u64, items[i].text, t, caption, style.hex(0u32))
            if said_error != ok { ret (zero, said_error) }
            let (said_run_width, _, _, said_metrics_error) = control.run_metrics_faced(a, t, caption, items[i].text)
            if said_metrics_error != ok { ret (zero, said_metrics_error) }
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = said
            parts[n] = widget.positioned(0u64, at + 1.0, 1.0, control.sized_style(said_run_width, 15.0), held[0usize..1usize])
            n += 1usize
        }
        if items[i].panel_width > 0.0 && !items[i].fills {
            at += items[i].panel_width
            // the separators fade with their distance from the left edge (measured: #D9D9D9 / #EEEEEE, then #DFDFDF / #E7E7E7)
            var dark = 14277081u32
            var light = 15658734u32
            if i == 1usize {
                dark = 14671839u32
                light = 15198183u32
            }
            parts[n] = windows_rect(at, 2.0, 1.0, 15.0, dark)
            n += 1usize
            parts[n] = windows_rect(at + 1.0, 2.0, 1.0, 15.0, light)
            n += 1usize
            // the end pixels (measured on five report windows): #E8 / #EF above and #E1 / #EE below the first
            // separator, #EA / #ED and #E5 / #EA the second
            var top_dark = 15263976u32
            var top_light = 15724527u32
            var foot_dark = 14803425u32
            var foot_light = 15658734u32
            if i == 1usize {
                top_dark = 15395562u32
                top_light = 15592941u32
                foot_dark = 15066597u32
                foot_light = 15395562u32
            }
            parts[n] = windows_rect(at, 1.0, 1.0, 1.0, top_dark)
            n += 1usize
            parts[n] = windows_rect(at + 1.0, 1.0, 1.0, 1.0, top_light)
            n += 1usize
            parts[n] = windows_rect(at, 17.0, 1.0, 1.0, foot_dark)
            n += 1usize
            parts[n] = windows_rect(at + 1.0, 17.0, 1.0, 1.0, foot_light)
            n += 1usize
            at += 2.0
        }
        i += 1usize
    }
    // the bar's last column (#E6E6E6, lighter at both ends)
    parts[n] = windows_rect(width - 1.0, 2.0, 1.0, 15.0, 15132390u32)
    n += 1usize
    parts[n] = windows_rect(width - 1.0, 1.0, 1.0, 1.0, 15461356u32)
    n += 1usize
    parts[n] = windows_rect(width - 1.0, 17.0, 1.0, 1.0, 15329769u32)
    n += 1usize
    ret (widget.stack(0u64, control.sized_style(width, 19.0), parts[0usize..n]), ok)
}

// ---- the Cupertino navigation bar (docs/ui/looks/cupertino) ----------------------------------------------
// UINavigationBar: 44 tall, transparent at rest and the bar face over a hairline once scrolled, the title centred in 17 semibold, a back button
// (chevron and the previous title in the accent) or the leading actions at the start, the trailing actions at the end
// as accent text buttons; the Large size adds the 34 bold title under the row (no hairline until content scrolls).
fn cupertino_nav_bar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, leading: []const Action, trailing: []const Action, options: AppBarOptions, width: f32) -> (widget.Node, err) {
    if leading.len > 8usize || trailing.len > 8usize { ret (zero, TooLarge) }
    let dark = t.tokens.palette == .Dark
    var face = style.hex(0xF9F9F9u32)
    if dark { face = style.hex(0x1D1D1Du32) }
    let large = options.size == .Large || options.size == .Medium
    let accent = style.color(t.tokens, .Primary)
    let ink = style.color(t.tokens, .Text)
    let (held, held_error) = mem.alloc[widget.Submit](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = options.back
    let (fronts, fronts_error) = mem.alloc[widget.Node](a, leading.len + 1usize)
    if fronts_error != ok { ret (zero, TooLarge) }
    var lead_count = 0usize
    if options.back_label.len > 0usize {
        let state = control.control_state(t, key + 1u64, !options.back_disabled, false)
        var look = style.cupertino_resolve(t.tokens, .Plain, state, 44.0)
        look.min_width = 44.0
        look.padding = 8.0
        look.padding_start = 8.0
        look.radius = 8.0
        let (chevron, chevron_error) = control.cup_mark(a, 6u32, look.foreground, look.foreground, 2.6, 0.0, 13.0, 21.0)
        if chevron_error != ok { ret (zero, chevron_error) }
        let (word, word_error) = control.cup_label(a, t, options.back_label, 17.0, 400u32, look.foreground)
        if word_error != ok { ret (zero, word_error) }
        let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
        if pair_error != ok { ret (zero, TooLarge) }
        pair[0usize] = chevron
        pair[1usize] = word
        let row = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 5.0 }, style.defaults(), pair[0usize..2usize])
        let (held_row, held_row_error) = mem.alloc[widget.Node](a, 1usize)
        if held_row_error != ok { ret (zero, TooLarge) }
        held_row[0usize] = row
        var tall_row = style.defaults()
        tall_row.min_height = style.Length { Px: 44.0 }
        let content = widget.aligned(0u64, .Start, .Center, tall_row, held_row[0usize..1usize])
        let (back_node, back_error) = control.pressable(a, key + 1u64, t, 3u8, options.back_label, look, !options.back_disabled, false, &held[0usize], content)
        if back_error != ok { ret (zero, back_error) }
        fronts[0usize] = back_node
        lead_count = 1usize
    }
    if options.back_label.len == 0usize {
        var i = 0usize
        while i < leading.len {
            let (made, made_error) = bar_action(a, key + 1u64 + u64(i), t, &leading[i], accent)
            if made_error != ok { ret (zero, made_error) }
            fronts[i] = made
            i += 1usize
        }
        lead_count = leading.len
    }
    let (backs, backs_error) = mem.alloc[widget.Node](a, trailing.len + 1usize)
    if backs_error != ok { ret (zero, TooLarge) }
    var j = 0usize
    while j < trailing.len {
        let (made, made_error) = bar_action(a, key + 9u64 + u64(j), t, &trailing[j], accent)
        if made_error != ok { ret (zero, made_error) }
        backs[j] = made
        j += 1usize
    }
    // The centred title of the row (small bars), or, on a large-title bar, only once the large title has scrolled away.
    let row_title_shown = !large || options.offset > 40.0
    let (row_title, row_title_error) = control.cup_label(a, t, title, 17.0, 600u32, ink)
    if row_title_error != ok { ret (zero, row_title_error) }
    var title_sem: widget.Semantics = zero
    title_sem.role = 25u8
    title_sem.label = title
    title_sem.level = 1u8
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
    if layers_error != ok { ret (zero, TooLarge) }
    var centred = style.defaults()
    centred.width = style.Length { Percent: 100.0 }
    centred.height = style.Length { Px: 44.0 }
    let (title_holder, title_holder_error) = mem.alloc[widget.Node](a, 1usize)
    if title_holder_error != ok { ret (zero, TooLarge) }
    title_holder[0usize] = row_title
    if row_title_shown { layers[0usize] = widget.aligned(0u64, .Center, .Center, centred, title_holder[0usize..1usize]) }
    if !row_title_shown { layers[0usize] = widget.box(0u64, centred, zero) }
    let (sides, sides_error) = mem.alloc[widget.Node](a, 3usize)
    if sides_error != ok { ret (zero, TooLarge) }
    sides[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), fronts[0usize..lead_count])
    sides[1usize] = widget.spacer(0u64, 1.0)
    sides[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), backs[0usize..trailing.len])
    var row_style = control.sized_style(width, 44.0)
    row_style.padding = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 8.0 }, bottom: style.Length { Px: 0.0 } }
    layers[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, row_style, sides[0usize..3usize])
    let row_box = control.sized_style(width, 44.0)
    let (column, column_error) = mem.alloc[widget.Node](a, 3usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.stack(0u64, row_box, layers[0usize..2usize])
    var column_count = 1usize
    if large {
        var big = control.text_options()
        big.role = .DisplayLarge
        big.wrap = .None
        big.size = 34.0
        big.weight = 700u32
        let (big_node, big_error) = control.colored_text(a, 0u64, title, t, big, ink)
        if big_error != ok { ret (zero, big_error) }
        let (big_held, big_held_error) = mem.alloc[widget.Node](a, 1usize)
        if big_held_error != ok { ret (zero, TooLarge) }
        big_held[0usize] = big_node
        var big_style = style.defaults()
        big_style.width = style.Length { Percent: 100.0 }
        big_style.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 8.0 } }
        column[1usize] = widget.semantics(0u64, title_sem, big_style, big_held[0usize..1usize])
        column_count = 2usize
    }
    var hairline = control.sized_style(width, 0.5)
    hairline.background = paint.Brush { Solid: style.cupertino_separator(t.tokens) }
    var line_count = column_count
    // Scroll edge appearance (iOS 15, Flutter's automaticBackgroundVisibility): the bar is transparent with no hairline until content scrolls under it.
    let raised = options.scrolled || options.offset > 0.0
    if raised {
        column[column_count] = widget.box(0u64, hairline, zero)
        line_count = column_count + 1usize
    }
    var bar = style.defaults()
    bar.width = style.Length { Px: width }
    if raised { bar.background = paint.Brush { Solid: face } }
    let body = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, bar, column[0usize..line_count])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = title
    let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
    if framed_error != ok { ret (zero, TooLarge) }
    framed[0usize] = body
    ret (widget.semantics(key, sem, style.defaults(), framed[0usize..1usize]), ok)
}

// ---- round 15 (looks15-w3): the native Windows 11 dark popup menu ---------------------------------------------------------------
// menu-popup-* of docs/ui/looks/ref/windows-native/dark: a 1 px #808080 line round a #2B2B2B face, 22 px rows 5 px in from the line
// (#2C2C2C, the item rect), a 9 px band with a #3E3E3E line for a separator, Segoe UI 12 px white text 32 in from the row's edge,
// the shortcut ending 20 from its right edge, a 10 x 7 check at (6, 8), a 5 x 9 chevron at (175, 7); the keyboard row (and the row
// whose submenu is open) has a 1 px white rounded outline (the capture's own corner pixels). v3 has no dark menu: this look
// follows the native one. A menu is `32 + the widest label + 34 + the widest shortcut + 20` (cut to whole pixels) plus 12.
fn dark_menu_tl() -> str { ret "2C2C2C474747CACACAF2F2F2FFFFFFFFFFFF474747F2F2F29595953939392C2C2C2C2C2CBDBDBD8888882C2C2C2C2C2C2C2C2C2C2C2CFFFFFF3939392C2C2C2C2C2C2C2C2C2C2C2CFFFFFF2C2C2C2C2C2C2C2C2C2C2C2C2C2C2CFFFFFF2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C" }
fn dark_menu_tr() -> str { ret "FFFFFFFFFFFFFFFFFFBDBDBD4747472C2C2C2C2C2C2C2C2C393939888888F2F2F24747472C2C2C2C2C2C2C2C2C2C2C2C969696CACACA2C2C2C2C2C2C2C2C2C2C2C2C393939F2F2F22C2C2C2C2C2C2C2C2C2C2C2C2C2C2CFFFFFF2C2C2C2C2C2C2C2C2C2C2C2C2C2C2CFFFFFF" }
fn dark_menu_bl() -> str { ret "FFFFFF2C2C2C2C2C2C2C2C2C2C2C2C2C2C2CFFFFFF2C2C2C2C2C2C2C2C2C2C2C2C2C2C2CF2F2F23939392C2C2C2C2C2C2C2C2C2C2C2CCACACA9595952C2C2C2C2C2C2C2C2C2C2C2C464646F2F2F28888883939392C2C2C2C2C2C2C2C2C464646BDBDBDFFFFFFFFFFFFFFFFFF" }
fn dark_menu_br() -> str { ret "2C2C2C2C2C2C2C2C2C2C2C2C2C2C2CFFFFFF2C2C2C2C2C2C2C2C2C2C2C2C2C2C2CFFFFFF2C2C2C2C2C2C2C2C2C2C2C2C393939FFFFFF2C2C2C2C2C2C2C2C2C2C2C2C888888BDBDBD2C2C2C2C2C2C393939969696F2F2F2464646FFFFFFFFFFFFF2F2F2CACACA4646462C2C2C" }
fn dark_menu_check() -> str { ret "2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C7B7B7B3939392C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C969696D7D7D72C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C969696D7D7D73939392C2C2C464646E5E5E54646462C2C2C2C2C2C969696D7D7D73939392C2C2C2C2C2C2C2C2C7B7B7BE5E5E5464646969696D7D7D73939392C2C2C2C2C2C2C2C2C2C2C2C2C2C2C7B7B7BF2F2F2D7D7D73939392C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C2C5454543939392C2C2C2C2C2C2C2C2C2C2C2C2C2C2C" }
fn dark_menu_chevron() -> str { ret "6161615454542C2C2C2C2C2C2C2C2C898989F2F2F25454542C2C2C2C2C2C2C2C2C959595F2F2F25454542C2C2C2C2C2C2C2C2C959595F2F2F25454542C2C2C2C2C2C2C2C2CCACACAE5E5E52C2C2C2C2C2C969696F2F2F25454542C2C2C969696F2F2F25454542C2C2C898989F2F2F25454542C2C2C2C2C2C6E6E6E5454542C2C2C2C2C2C2C2C2C" }

fn dark_menu_outline(a: *mem.Arena, width: f32) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 10usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (tl, tl_error) = control.raw_pixels(a, dark_menu_tl(), 6.0, 6.0)
    if tl_error != ok { ret (zero, tl_error) }
    let (tr, tr_error) = control.raw_pixels(a, dark_menu_tr(), 6.0, 6.0)
    if tr_error != ok { ret (zero, tr_error) }
    let (bl, bl_error) = control.raw_pixels(a, dark_menu_bl(), 6.0, 6.0)
    if bl_error != ok { ret (zero, bl_error) }
    let (br, br_error) = control.raw_pixels(a, dark_menu_br(), 6.0, 6.0)
    if br_error != ok { ret (zero, br_error) }
    parts[0usize] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), mem_one(a, tl))
    parts[1usize] = widget.positioned(0u64, width - 6.0, 0.0, style.defaults(), mem_one(a, tr))
    parts[2usize] = widget.positioned(0u64, 0.0, 16.0, style.defaults(), mem_one(a, bl))
    parts[3usize] = widget.positioned(0u64, width - 6.0, 16.0, style.defaults(), mem_one(a, br))
    parts[4usize] = windows_rect_raw(6.0, 0.0, width - 12.0, 1.0, 0xFFFFFFu32)
    parts[5usize] = windows_rect_raw(6.0, 21.0, width - 12.0, 1.0, 0xFFFFFFu32)
    parts[6usize] = windows_rect_raw(0.0, 6.0, 1.0, 10.0, 0xFFFFFFu32)
    parts[7usize] = windows_rect_raw(width - 1.0, 6.0, 1.0, 10.0, 0xFFFFFFu32)
    ret (widget.stack(0u64, control.sized_style(width, 22.0), parts[0usize..8usize]), ok)
}

// The hovered row of the native dark menu is a #353535 fill whose four corners are rounded (menu-popup-submenu): three pixels of antialiasing each.
fn dark_hover_corners(a: *mem.Arena, width: f32) -> (widget.Node, err) {
    let (tl, tl_error) = control.raw_pixels(a, "2C2C2C2D2D2D3333332D2D2D343434353535323232353535353535", 3.0, 3.0)
    if tl_error != ok { ret (zero, tl_error) }
    let (tr, tr_error) = control.raw_pixels(a, "3232322D2D2D2C2C2C3535353434342D2D2D353535353535333333", 3.0, 3.0)
    if tr_error != ok { ret (zero, tr_error) }
    let (bl, bl_error) = control.raw_pixels(a, "3333333535353535352D2D2D3434343535352C2C2C2D2D2D323232", 3.0, 3.0)
    if bl_error != ok { ret (zero, bl_error) }
    let (br, br_error) = control.raw_pixels(a, "3535353535353131313535353434342D2D2D3232322D2D2D2C2C2C", 3.0, 3.0)
    if br_error != ok { ret (zero, br_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), mem_one(a, tl))
    parts[1usize] = widget.positioned(0u64, width - 3.0, 0.0, style.defaults(), mem_one(a, tr))
    parts[2usize] = widget.positioned(0u64, 0.0, 19.0, style.defaults(), mem_one(a, bl))
    parts[3usize] = widget.positioned(0u64, width - 3.0, 19.0, style.defaults(), mem_one(a, br))
    ret (widget.stack(0u64, control.sized_style(width, 22.0), parts[0usize..4usize]), ok)
}

// A dark menu label without its accelerator mark; an `&` before a space is a literal ampersand ("Find & Replace").
fn windows_dark_mnemonic(a: *mem.Arena, label: str) -> (str, usize, err) {
    if windows_mnemonic_at(label) >= label.len { ret (label, label.len, ok) }
    let (shown, at, shown_error) = winbutton.mnemonic(a, label[windows_mnemonic_at(label)..label.len])
    if shown_error != ok { ret ("", 0usize, shown_error) }
    let head = label[0usize..windows_mnemonic_at(label)]
    let (merged, join_error) = string.concat(a, head, shown)
    if join_error != ok { ret ("", 0usize, join_error) }
    ret (merged, head.len + at, ok)
}

fn windows_dark_menu_at(a: *mem.Arena, key: widget.Key, t: *const control.Theme, anchor: widget.Key, label: str, commands: []const BarCommand, dismiss: *const widget.Submit, placement: widget.Placement, offset: geometry.Point, depth: u8) -> (widget.Node, err) {
    var caption = control.text_options()
    caption.size = 12.0
    caption.wrap = .None
    var widest_label: f32 = 0.0
    var widest_keys: f32 = 0.0
    var sized = 0usize
    while sized < commands.len {
        let (plain_size, _, plain_size_error) = windows_dark_mnemonic(a, commands[sized].label)
        if plain_size_error != ok { ret (zero, plain_size_error) }
        let (label_adv, _, _, label_adv_error) = control.run_metrics_faced(a, t, caption, plain_size)
        if label_adv_error != ok { ret (zero, label_adv_error) }
        if label_adv > widest_label { widest_label = label_adv }
        if commands[sized].shortcut.len > 0usize {
            let (keys_adv, _, _, keys_adv_error) = control.run_metrics_faced(a, t, caption, commands[sized].shortcut)
            if keys_adv_error != ok { ret (zero, keys_adv_error) }
            if keys_adv > widest_keys { widest_keys = keys_adv }
        }
        sized += 1usize
    }
    let item_w = f32(usize(32.0 + widest_label + 34.0 + widest_keys + 20.0))
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize * commands.len)
    if rows_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    var body_h: f32 = 0.0
    var i = 0usize
    while i < commands.len {
        let c = &commands[i]
        let has_submenu = c.submenu.len != 0usize
        if c.separated && i > 0usize {
            let (band, band_error) = mem.alloc[widget.Node](a, 1usize)
            if band_error != ok { ret (zero, TooLarge) }
            band[0usize] = windows_rect_raw(3.0, 4.0, item_w - 6.0, 1.0, 0x3E3E3Eu32)
            rows[n] = widget.stack(0u64, control.sized_style(item_w, 9.0), band[0usize..1usize])
            n += 1usize
            body_h += 9.0
        }
        let item_key = key + 1u64 + u64(i)
        let state = control.control_state(t, item_key, c.enabled, false)
        let keyed = c.selected || c.submenu_open
        var ink = style.hex_raw(0xFFFFFFu32)
        if !c.enabled { ink = style.hex_raw(0x6D6D6Du32) }
        let (plain, mark_at, plain_error) = windows_dark_mnemonic(a, c.label)
        if plain_error != ok { ret (zero, plain_error) }
        let (said, said_error) = control.colored_text(a, 0u64, plain, t, caption, ink)
        if said_error != ok { ret (zero, said_error) }
        let (parts, parts_error) = mem.alloc[widget.Node](a, 14usize)
        if parts_error != ok { ret (zero, TooLarge) }
        var p = 0usize
        parts[p] = windows_rect_raw(0.0, 0.0, item_w, 22.0, 0x2C2C2Cu32)
        p += 1usize
        if state.hovered && c.enabled && !keyed {
            parts[p] = windows_rect_raw(0.0, 0.0, item_w, 22.0, 0x353535u32)
            p += 1usize
            let (round, round_error) = dark_hover_corners(a, item_w)
            if round_error != ok { ret (zero, round_error) }
            parts[p] = round
            p += 1usize
        }
        if keyed {
            let (ring, ring_error) = dark_menu_outline(a, item_w)
            if ring_error != ok { ret (zero, ring_error) }
            parts[p] = ring
            p += 1usize
        }
        if c.checked && !c.radio {
            let (tick, tick_error) = control.raw_pixels(a, dark_menu_check(), 10.0, 7.0)
            if tick_error != ok { ret (zero, tick_error) }
            parts[p] = widget.positioned(0u64, 6.0, 8.0, style.defaults(), mem_one(a, tick))
            p += 1usize
        }
        // a picture or a radio dot sits in the check column (no capture: the native menu has none)
        if c.pictured && !c.radio && !c.checkable {
            let (glyph, glyph_error) = control.icon_square(a, ink, menu_base_glyph(c.glyph), 16.0)
            if glyph_error != ok { ret (zero, glyph_error) }
            parts[p] = widget.positioned(0u64, 4.0, 3.0, style.defaults(), mem_one(a, glyph))
            p += 1usize
        }
        if c.radio && c.checked {
            let (dot, dot_error) = overlay.menu_radio_dot(a, ink, 16.0)
            if dot_error != ok { ret (zero, dot_error) }
            parts[p] = widget.positioned(0u64, 4.0, 3.0, style.defaults(), mem_one(a, dot))
            p += 1usize
        }
        // the label sits at 32 under ClearType; the greyscale path keeps its older 31
        var label_x = 31.0f32
        if scene.text_aa_mode() == .ClearType { label_x = 32.0f32 }
        parts[p] = widget.positioned(0u64, label_x, 2.0, style.defaults(), mem_one(a, said))
        p += 1usize
        if mark_at < plain.len {
            let (before, _, _, before_error) = control.run_metrics_faced(a, t, caption, plain[0usize..mark_at])
            if before_error != ok { ret (zero, before_error) }
            let (mark_adv, _, _, mark_error) = control.run_metrics_faced(a, t, caption, plain[mark_at..mark_at + 1usize])
            if mark_error != ok { ret (zero, mark_error) }
            var under_ink: u32 = 0xFFFFFFu32
            if !c.enabled { under_ink = 0x6D6D6Du32 }
            parts[p] = windows_rect_raw(32.0 + f32(usize(before + 0.5)), 16.0, f32(usize(mark_adv + 0.5)), 1.0, under_ink)
            p += 1usize
        }
        if c.shortcut.len > 0usize {
            let (keys_node, keys_error) = control.colored_text(a, 0u64, c.shortcut, t, caption, ink)
            if keys_error != ok { ret (zero, keys_error) }
            let (keys_adv, _, _, keys_adv_error) = control.run_metrics_faced(a, t, caption, c.shortcut)
            if keys_adv_error != ok { ret (zero, keys_adv_error) }
            parts[p] = widget.positioned(0u64, item_w - 20.0 - keys_adv, 2.0, style.defaults(), mem_one(a, keys_node))
            p += 1usize
        }
        if has_submenu {
            let (chev, chev_error) = control.raw_pixels(a, dark_menu_chevron(), 5.0, 9.0)
            if chev_error != ok { ret (zero, chev_error) }
            parts[p] = widget.positioned(0u64, item_w - 15.0, 7.0, style.defaults(), mem_one(a, chev))
            p += 1usize
        }
        let content = widget.stack(0u64, control.sized_style(item_w, 22.0), parts[0usize..p])
        var look = control.windows_bar_look(state, ink)
        look.background = paint.rgba(0.0, 0.0, 0.0, 0.0)
        look.border_width = 0.0
        look.padding_start = 0.0
        look.padding = 0.0
        look.padding_y = 0.0
        look.min_width = 0.0
        look.min_height = 22.0
        var sem_states = 0u32
        if c.checked { sem_states = accessibility.STATE_CHECKED }
        var semantic_role = 22u8
        if c.checkable || c.checked { semantic_role = accessibility.ROLE_MENU_ITEM_CHECKBOX }
        if c.radio { semantic_role = accessibility.ROLE_MENU_ITEM_RADIO }
        var sem_actions = 0u32
        var controls = 0u64
        var chosen = &c.action
        let submenu_key = key * 32u64 + 16u64 + u64(i)
        if has_submenu {
            sem_actions = accessibility.ACTION_SHOW_MENU
            controls = submenu_key
            chosen = &c.submenu_toggle
            if c.submenu_open { sem_states = sem_states | accessibility.STATE_EXPANDED }
        }
        let (made, made_error) = control.pressable_states_fill(a, item_key, t, semantic_role, plain, look, c.enabled, false, sem_states, sem_actions, controls, chosen, true, content)
        if made_error != ok { ret (zero, made_error) }
        rows[n] = made
        n += 1usize
        body_h += 22.0
        if has_submenu {
            let (nested, nested_error) = bar_menu_at(a, submenu_key, t, item_key, c.label, c.submenu, c.submenu_open, &c.submenu_toggle, .Right, geometry.Point { x: 6.0, y: -3.0 }, depth + 1u8)
            if nested_error != ok { ret (zero, nested_error) }
            rows[n] = nested
            n += 1usize
        }
        i += 1usize
    }
    var column_style = style.defaults()
    column_style.width = style.Length { Px: item_w }
    column_style.height = style.Length { Px: body_h }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, column_style, rows[0usize..n])
    var face = windows_flat_raw(0x2B2B2Bu32)
    face.border = style.Border { width: 1.0, color: style.hex_raw(0x808080u32) }
    let (shadow_held, shadow_error) = mem.alloc[widget.Node](a, 1usize)
    if shadow_error != ok { ret (zero, TooLarge) }
    shadow_held[0usize] = widget.padded(0u64, 6.0, 3.0, 6.0, 3.0, face, held[0usize..1usize])
    if depth > 0u8 {
        // a cascade lies under its parent: the first 6 columns (its line and the overlap) are not drawn, so the overlay starts 6 right
        // of the parent's row and the menu sits 6 left in a clip box
        var clip = style.defaults()
        clip.width = style.Length { Px: item_w + 12.0 - 6.0 }
        clip.height = style.Length { Px: body_h + 6.0 }
        clip.overflow = .Clip
        face.margin = style.EdgeLengths { left: style.Length { Px: -6.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
        let (clipped, clipped_error) = mem.alloc[widget.Node](a, 1usize)
        if clipped_error != ok { ret (zero, TooLarge) }
        clipped[0usize] = widget.padded(0u64, 6.0, 3.0, 6.0, 3.0, face, held[0usize..1usize])
        shadow_held[0usize] = widget.box(0u64, clip, clipped[0usize..1usize])
    }
    var none: []const widget.Shortcut = zero
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: true, shortcuts: none, default_action: zero, cancel_action: *dismiss, keys: zero }, style.defaults(), shadow_held[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 21u8
    sem.label = label
    let (lifted, lifted_error) = mem.alloc[widget.Node](a, 1usize)
    if lifted_error != ok { ret (zero, TooLarge) }
    lifted[0usize] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
    ret (widget.overlay(key, widget.Overlay { anchor: anchor, placement: placement, offset: offset, modal: true, dismiss: *dismiss }, style.defaults(), lifted[0usize..1usize]), ok)
}

// The Android look holds a destination's badge 2 dp further out than the badge sheet's anchored icon.
fn nav_badge_along(t: *const control.Theme) -> f32 {
    if t.tokens.profile == .MaterialLike { ret 2.0 }
    ret 0.0
}
