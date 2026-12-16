// A user's arrangement of toolbar buttons: which are hidden, which bar each stands on and in what
// order. The program lists its buttons once (a label each, the key that saved arrangements are
// matched by) and builds each bar from `visible_count` and `visible_item`, in the order the user
// left them. `save` writes the arrangement as text and `load` reads it back onto the program's
// current list: a button the program no longer has is dropped, a new one keeps its own bar and
// stands last on it.

use e.mem
use e.gfx.paint
use e.str
use e.ui.control
use e.ui.layout as ui_layout
use e.ui.navigation
use e.ui.style
use e.ui.widget

const MAX_ITEMS: usize = 64usize
const MAX_BARS: u8 = 8u8
const EDGE_TOP: u8 = 0u8
const EDGE_BOTTOM: u8 = 1u8
const EDGE_LEFT: u8 = 2u8
const EDGE_RIGHT: u8 = 3u8

error TooMany
error BadLayout

type Layout = struct {
    count: usize,
    labels: [64]str,
    bar: [64]u8,
    hidden: [64]bool,
    order: [64]usize,
    edge: [8]u8,
}

// The arrangement the program starts with: its buttons in the order given, each on its bar.
fn create(labels: []const str, bars: []const u8) -> (Layout, err) {
    var l: Layout = zero
    if labels.len > MAX_ITEMS || bars.len != labels.len { ret (l, TooMany) }
    var i = 0usize
    while i < labels.len {
        if bars[i] >= MAX_BARS { ret (l, TooMany) }
        l.labels[i] = labels[i]
        l.bar[i] = bars[i]
        l.order[i] = i
        i += 1usize
    }
    l.count = labels.len
    ret (l, ok)
}

fn set_hidden(l: *Layout, item: usize, hidden: bool) {
    if item < l.count { l.hidden[item] = hidden }
}

// Where an item stands in the display order.
fn position_of(l: *const Layout, item: usize) -> usize {
    var p = 0usize
    while p < l.count {
        if l.order[p] == item { ret p }
        p += 1usize
    }
    ret l.count
}

// Moves a button to `bar`, to stand `pos`-th among that bar's buttons (hidden ones count); past the
// end puts it last.
fn move_to(l: *Layout, item: usize, bar: u8, pos: usize) {
    if item >= l.count || bar >= MAX_BARS { ret }
    let from = position_of(l, item)
    var p = from
    while p + 1usize < l.count {
        l.order[p] = l.order[p + 1usize]
        p += 1usize
    }
    l.bar[item] = bar
    var seen = 0usize
    var at = 0usize
    while at + 1usize < l.count {
        if l.bar[l.order[at]] == bar {
            if seen == pos { break }
            seen += 1usize
        }
        at += 1usize
    }
    p = l.count - 1usize
    while p > at {
        l.order[p] = l.order[p - 1usize]
        p -= 1usize
    }
    l.order[at] = item
}

fn visible_count(l: *const Layout, bar: u8) -> usize {
    var n = 0usize
    var p = 0usize
    while p < l.count {
        let item = l.order[p]
        if l.bar[item] == bar && !l.hidden[item] { n += 1usize }
        p += 1usize
    }
    ret n
}

// The n-th visible button of a bar, as an index into the list the program gave `create`.
fn visible_item(l: *const Layout, bar: u8, n: usize) -> usize {
    var seen = 0usize
    var p = 0usize
    while p < l.count {
        let item = l.order[p]
        if l.bar[item] == bar && !l.hidden[item] {
            if seen == n { ret item }
            seen += 1usize
        }
        p += 1usize
    }
    ret l.count
}

fn push_label(sb: *str.Builder, s: str) -> err {
    var c = 0usize
    while c < s.len {
        let b = s[c]
        if b == 10u8 {
            try str.push(sb, "\\n")
        } else if b == 9u8 {
            try str.push(sb, "\\t")
        } else if b == 92u8 {
            try str.push(sb, "\\\\")
        } else {
            try str.push_byte(sb, b)
        }
        c += 1usize
    }
    ret ok
}

fn save(a: *mem.Arena, l: *const Layout) -> (str, err) {
    var cap = 64usize
    var k = 0usize
    while k < l.count {
        cap += l.labels[k].len * 2usize + 16usize
        k += 1usize
    }
    let (b, b_error) = str.builder(a, cap)
    if b_error != ok { ret ("", b_error) }
    var sb = b
    try str.push(&sb, "toolbars 1")
    var docked = 0usize
    while docked < usize(MAX_BARS) {
        if l.edge[docked] != EDGE_TOP {
            try str.push(&sb, "\nbar\t")
            try str.push_usize(&sb, usize(docked))
            try str.push(&sb, "\t")
            try str.push_usize(&sb, usize(l.edge[docked]))
        }
        docked += 1usize
    }
    var p = 0usize
    while p < l.count {
        let item = l.order[p]
        try str.push(&sb, "\nitem\t")
        try push_label(&sb, l.labels[item])
        try str.push(&sb, "\t")
        try str.push_usize(&sb, usize(l.bar[item]))
        if l.hidden[item] { try str.push(&sb, "\t1") } else { try str.push(&sb, "\t0") }
        p += 1usize
    }
    ret (str.done(&sb), ok)
}

fn unescaped_equals(field: str, label: str) -> bool {
    var i = 0usize
    var j = 0usize
    while i < field.len {
        var b = field[i]
        if b == 92u8 && i + 1usize < field.len {
            i += 1usize
            if field[i] == 110u8 { b = 10u8 } else if field[i] == 116u8 { b = 9u8 } else { b = field[i] }
        }
        if j >= label.len || label[j] != b { ret false }
        i += 1usize
        j += 1usize
    }
    ret j == label.len
}

fn tab_at(line: str, from: usize) -> usize {
    var at = from
    while at < line.len && line[at] != 9u8 { at += 1usize }
    ret at
}

// Reads a saved arrangement onto the buttons the program has now.
fn load(l: *Layout, text: str) -> err {
    var order: [64]usize = zero
    var edges: [8]u8 = zero
    var listed: [64]bool = zero
    var n = 0usize
    var rest = text
    var first = true
    while rest.len > 0usize {
        var end = 0usize
        while end < rest.len && rest[end] != 10u8 { end += 1usize }
        let line = rest[0usize..end]
        if end < rest.len { rest = rest[end + 1usize..] } else { rest = rest[rest.len..] }
        if first {
            first = false
            if !(line.len == 10usize && str.starts_with(line, "toolbars 1")) { ret BadLayout }
            continue
        }
        if str.starts_with(line, "bar\t") {
            if line.len != 7usize || line[5usize] != 9u8 || line[4usize] < 48u8 || line[4usize] >= 48u8 + MAX_BARS || line[6usize] < 48u8 || line[6usize] > 48u8 + EDGE_RIGHT { ret BadLayout }
            edges[usize(line[4usize] - 48u8)] = line[6usize] - 48u8
            continue
        }
        if !str.starts_with(line, "item\t") { ret BadLayout }
        let label_end = tab_at(line, 5usize)
        let bar_end = tab_at(line, label_end + 1usize)
        if label_end >= line.len || bar_end >= line.len || bar_end + 2usize != line.len { ret BadLayout }
        let field = line[5usize..label_end]
        var bar: usize = 0usize
        var d = label_end + 1usize
        if d == bar_end { ret BadLayout }
        while d < bar_end {
            if line[d] < 48u8 || line[d] > 57u8 { ret BadLayout }
            bar = bar * 10usize + usize(line[d] - 48u8)
            d += 1usize
        }
        if bar >= usize(MAX_BARS) { ret BadLayout }
        var item = 0usize
        while item < l.count && !(unescaped_equals(field, l.labels[item]) && !listed[item]) { item += 1usize }
        if item == l.count { continue }
        listed[item] = true
        l.bar[item] = u8(bar)
        l.hidden[item] = line[bar_end + 1usize] == 49u8
        order[n] = item
        n += 1usize
    }
    if first { ret BadLayout }
    // a button the saved text does not know stands last on its own bar
    var k = 0usize
    while k < l.count {
        if !listed[k] {
            order[n] = k
            n += 1usize
        }
        k += 1usize
    }
    var p = 0usize
    while p < l.count {
        l.order[p] = order[p]
        p += 1usize
    }
    var e = 0usize
    while e < usize(MAX_BARS) {
        l.edge[e] = edges[e]
        e += 1usize
    }
    ret ok
}

// A bar's visible buttons as the actions `navigation.toolbar` draws, in the user's order. `items` is the
// list the program gave `create`.
fn visible_actions(a: *mem.Arena, l: *const Layout, items: []const navigation.Action, bar: u8) -> ([]navigation.Action, err) {
    let n = visible_count(l, bar)
    let (out, out_error) = mem.alloc[navigation.Action](a, n + 1usize)
    if out_error != ok { ret (out[0usize..0usize], out_error) }
    var i = 0usize
    while i < n {
        out[i] = items[visible_item(l, bar, i)]
        i += 1usize
    }
    ret (out[0usize..n], ok)
}

// ---- customise mode: a bar whose buttons the user drags into place or taps to hide and show ----

const PAYLOAD_TAG: u64 = 6000000u64

// Where an item stands among its own bar's buttons, hidden ones counted.
fn place_in_bar(l: *const Layout, item: usize) -> usize {
    var seen = 0usize
    var p = 0usize
    while p < l.count {
        let other = l.order[p]
        if other == item { ret seen }
        if l.bar[other] == l.bar[item] { seen += 1usize }
        p += 1usize
    }
    ret seen
}

type Slot = struct { layout: *Layout, runtime: *widget.Runtime, item: usize }

fn slot_gesture(ctx: *void, g: widget.Gesture) -> err {
    let s = mem.cast[*Slot](ctx)
    switch g {
    case .DragStart as at:
        ret widget.begin_drag(s.runtime, PAYLOAD_TAG + u64(s.item) + 1u64)
    case .Drop as dropped:
        if dropped.payload <= PAYLOAD_TAG || dropped.payload > PAYLOAD_TAG + u64(s.layout.count) { ret ok }
        let moved = usize(dropped.payload - PAYLOAD_TAG - 1u64)
        if moved == s.item { ret ok }
        move_to(s.layout, moved, s.layout.bar[s.item], place_in_bar(s.layout, s.item))
        ret ok
    case .Tap as at:
        s.layout.hidden[s.item] = !s.layout.hidden[s.item]
        ret ok
    default:
        ret ok
    }
    ret ok
}

// The bar as the user customises it: every button of the bar, hidden ones greyed, in the user's order,
// each keyed `key + 1 + item`. Pressing and dragging one onto another puts it in that one's place; a tap
// hides or shows it. The layout and the runtime must outlive the frame.
fn customise_bar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, l: *Layout, bar: u8) -> (widget.Node, err) {
    var shown = 0usize
    var p = 0usize
    while p < l.count {
        if l.bar[l.order[p]] == bar { shown += 1usize }
        p += 1usize
    }
    let (parts, parts_error) = mem.alloc[widget.Node](a, shown + 1usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (slots, slots_error) = mem.alloc[Slot](a, l.count + 1usize)
    if slots_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    p = 0usize
    while p < l.count {
        let item = l.order[p]
        p += 1usize
        if l.bar[item] != bar { continue }
        slots[item] = Slot { layout: l, runtime: t.runtime, item: item }
        var look = control.text_options()
        look.wrap = .None
        var ink = style.color(t.tokens, .OnSurface)
        if l.hidden[item] { ink = style.color(t.tokens, .OnSurfaceVariant) }
        let (words, words_error) = control.colored_text(a, 0u64, l.labels[item], t, look, ink)
        if words_error != ok { ret (zero, words_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, control.TooLarge) }
        held[0usize] = words
        var face = style.defaults()
        face.padding = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: style.Length { Px: 4.0 }, right: style.Length { Px: 8.0 }, bottom: style.Length { Px: 4.0 } }
        parts[n] = widget.region(key + 1u64 + u64(item), widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&slots[item]), invoke: slot_gesture }, gestures: widget.GESTURE_TAP | widget.GESTURE_DRAG | widget.GESTURE_DROP, enabled: true, focusable: false }, face, held[0usize..1usize])
        n += 1usize
    }
    ret (widget.flex(key, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), parts[0usize..n]), ok)
}

// The window edge a bar is docked to: top until the user moves it.
fn edge_of(l: *const Layout, bar: u8) -> u8 {
    if bar >= MAX_BARS { ret EDGE_TOP }
    ret l.edge[usize(bar)]
}

fn set_edge(l: *Layout, bar: u8, edge: u8) {
    if bar >= MAX_BARS || edge > EDGE_RIGHT { ret }
    l.edge[usize(bar)] = edge
}

// ---- docking by dragging: a grip at the start of a bar, and a target per window edge ----

const BAR_PAYLOAD_TAG: u64 = 6100000u64

type EdgeSlot = struct { layout: *Layout, runtime: *widget.Runtime, bar: u8, edge: u8 }

fn grip_gesture(ctx: *void, g: widget.Gesture) -> err {
    let s = mem.cast[*EdgeSlot](ctx)
    switch g {
    case .DragStart as at:
        ret widget.begin_drag(s.runtime, BAR_PAYLOAD_TAG + u64(s.bar) + 1u64)
    default:
        ret ok
    }
    ret ok
}

fn edge_gesture(ctx: *void, g: widget.Gesture) -> err {
    let s = mem.cast[*EdgeSlot](ctx)
    switch g {
    case .Drop as dropped:
        if dropped.payload <= BAR_PAYLOAD_TAG || dropped.payload > BAR_PAYLOAD_TAG + u64(MAX_BARS) { ret ok }
        set_edge(s.layout, u8(dropped.payload - BAR_PAYLOAD_TAG - 1u64), s.edge)
        ret ok
    default:
        ret ok
    }
    ret ok
}

// The handle a user presses and drags to dock a bar: a 12 wide strip keyed `key + 200 + bar`.
fn bar_grip(a: *mem.Arena, key: widget.Key, t: *const control.Theme, l: *Layout, bar: u8) -> (widget.Node, err) {
    let (slot, slot_error) = mem.alloc[EdgeSlot](a, 1usize)
    if slot_error != ok { ret (zero, control.TooLarge) }
    slot[0usize] = EdgeSlot { layout: l, runtime: t.runtime, bar: bar, edge: 0u8 }
    var face = control.sized_style(12.0, 24.0)
    face.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
    ret (widget.region(key + 200u64 + u64(bar), widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&slot[0usize]), invoke: grip_gesture }, gestures: widget.GESTURE_DRAG, enabled: true, focusable: false }, face, zero), ok)
}

// A place on one window edge where a dragged bar docks: a region of `width` by `height` keyed
// `key + 300 + edge`. The application puts it along the edge while a bar is being dragged.
fn edge_target(a: *mem.Arena, key: widget.Key, t: *const control.Theme, l: *Layout, edge: u8, width: f32, height: f32) -> (widget.Node, err) {
    let (slot, slot_error) = mem.alloc[EdgeSlot](a, 1usize)
    if slot_error != ok { ret (zero, control.TooLarge) }
    slot[0usize] = EdgeSlot { layout: l, runtime: t.runtime, bar: 0u8, edge: edge }
    ret (widget.region(key + 300u64 + u64(edge), widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&slot[0usize]), invoke: edge_gesture }, gestures: widget.GESTURE_DROP, enabled: true, focusable: false }, control.sized_style(width, height), zero), ok)
}
