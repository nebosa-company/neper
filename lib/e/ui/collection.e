// Collections over the widget tree (D833, widget plan P2-05): lists and grids of
// items a caller's source builds, only the visible ones plus overscan ever made
// into elements (§3.6 of the proposal). A source is bounded and callback-based --
// a count, a stable key an item keeps as the model moves, and a build into the
// frame arena -- never a slice of prebuilt nodes; selection is the caller's set of
// keys; the scroll offset follows D807's rule and every move is reported.

use e.mem
use e.algo.hash as hash
use e.gfx.geometry
use e.gfx.paint
use e.ui.accessibility
use e.ui.adwicon_l2 as adwicon
use e.ui.animation
use e.ui.control
use e.ui.gridlook as gl
use e.ui.input
use e.ui.layout as ui_layout
use e.ui.linux_card
use e.ui.looks_x84
use e.ui.looks_x85
use e.ui.looks_x86
use e.ui.looks_x87
use e.ui.overlay
use e.ui.looks_z84_edge
use e.ui.looks_z85
use e.ui.looks_z88
use e.ui.style
use e.ui.vgridlook as vg
use e.ui.widget
use e.ui.wintile

error TooLarge

// Accessibility positions use u32 fields, including their one-based values.
const MAX_A11Y_COUNT: usize = 4294967295usize

fn a11y_count_fits(value: usize) -> bool { ret value <= MAX_A11Y_COUNT }

// `value / divisor`, rounded up without forming `value + divisor - 1`.
// Callers pass the at-least-one column count from `columns_across`.
fn ceil_count(value: usize, divisor: usize) -> usize {
    let whole = value / divisor
    if value % divisor == 0usize { ret whole }
    ret whole + 1usize
}

// A bounded data source: how many items, the stable key of one, and one built
// into the arena as a node (written to `out`).
type Source = struct { ctx: *void, count: fn(*void) -> usize, key: fn(*void, usize) -> widget.Key, build: fn(*void, *mem.Arena, usize, *widget.Node) -> err }

// Whether `key` is among the selected.
fn is_selected(selected: []const widget.Key, key: widget.Key) -> bool {
    var i = 0usize
    while i < selected.len {
        if selected[i] == key { ret true }
        i += 1usize
    }
    ret false
}

// A row of a list: the item over a hairline separator (when asked), `extent` tall
// and `width` wide, a list item in the tree at `index` of `count`, selected when
// its key is.
fn row_noop_gesture(ctx: *void, g: widget.Gesture) -> err { ret ok }

fn row(a: *mem.Arena, t: *const control.Theme, item: widget.Node, key: widget.Key, index: usize, count: usize, extent: f32, width: f32, separator: bool, selected: bool) -> (widget.Node, err) {
    if index >= count || !a11y_count_fits(count) { ret (zero, TooLarge) }
    var parts_count = 1usize
    if separator { parts_count = 2usize }
    let (parts, parts_error) = mem.alloc[widget.Node](a, parts_count)
    if parts_error != ok { ret (zero, TooLarge) }
    // The item fills a fixed extent; with none the row is as tall as the item, since a
    // flex share under an unbounded height (a list in a scroll view) is no height at all.
    var grown = item
    if extent > 0.0 { grown.style.height = style.Length { Flex: 1.0 } }
    parts[0usize] = grown
    if separator {
        let (line, line_error) = control.divider(a, 0u64, t, .Horizontal, 0.0)
        if line_error != ok { ret (zero, line_error) }
        parts[1usize] = line
    }
    var row_style = style.defaults()
    row_style.width = style.Length { Px: width }
    if extent > 0.0 { row_style.height = style.Length { Px: extent } }
    // v2 (D979, docs/ux/components/Row): selected is `secondary-container`.
    if selected { row_style.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) } }
    // Android (looks_z85): the pointer over a row lays on-surface at the hover opacity over it.
    if looks_z85.hover_rows && t.tokens.profile == .MaterialLike {
        let over = control.control_state(t, key, true, selected)
        if over.hovered {
            var ground = paint.rgba(0.0, 0.0, 0.0, 0.0)
            if selected { ground = style.color(t.tokens, .SecondaryContainer) }
            row_style.background = paint.Brush { Solid: style.layer(ground, style.color(t.tokens, .OnSurface), t.tokens.states.hover) }
        }
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(key, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, row_style, parts[0usize..parts_count])
    if looks_z85.hover_rows && t.tokens.profile == .MaterialLike {
        // A region carries the key so the pointer can hover the row (a plain flex is no pointer target).
        let none_gesture = widget.GestureAction { ctx: zero, invoke: row_noop_gesture }
        var region_style = style.defaults()
        region_style.width = style.Length { Px: width }
        if extent > 0.0 { region_style.height = style.Length { Px: extent } }
        column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, row_style, parts[0usize..parts_count])
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = column[0usize]
        column[0usize] = widget.region(key, widget.Region { gesture: none_gesture, gestures: 4u8, enabled: true, focusable: false }, region_style, held[0usize..1usize])
    }
    var sem: widget.Semantics = zero
    sem.role = 11u8
    sem.row = u32(index + 1usize)
    sem.row_count = u32(count)
    if selected { sem.states = accessibility.STATE_SELECTED }
    ret (widget.semantics(0u64, sem, style.defaults(), column[0usize..1usize]), ok)
}

// A list of static rows for a small collection: the caller's items, each a list
// item over a separator, in a column `width` wide; `keys` name them (for the
// selection) and `selected` says which are. A list in the tree named `label`.
fn list(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const widget.Node, keys: []const widget.Key, selected: []const widget.Key, separators: bool, width: f32) -> (widget.Node, err) {
    if keys.len != items.len || !a11y_count_fits(items.len) { ret (zero, TooLarge) }
    let (rows, rows_error) = mem.alloc[widget.Node](a, items.len)
    if rows_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < items.len {
        let (made, made_error) = row(a, t, items[i], keys[i], i, items.len, 0.0, width, separators && i + 1usize < items.len, is_selected(selected, keys[i]))
        if made_error != ok { ret (zero, made_error) }
        rows[i] = made
        i += 1usize
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), rows[0usize..items.len])
    var sem: widget.Semantics = zero
    sem.role = 10u8
    sem.label = label
    sem.row_count = u32(items.len)
    ret (widget.semantics(key, sem, style.defaults(), column[0usize..1usize]), ok)
}

// A virtual list: the source's items as rows of `extent` each in a lazy viewport
// (keyed `key`) `width` by `height`, only those `widget.visible_range` names at
// `offset` built, keyed by the source so the reconciler recycles the rest; every
// move of the offset reaches `change`. The viewport is the list in the tree; the
// group above it is named `label`.
fn virtual_list(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: Source, selected: []const widget.Key, extent: f32, offset: f32, change: widget.Change[f32], separators: bool, width: f32, height: f32) -> (widget.Node, err) {
    if extent <= 0.0 { ret (zero, TooLarge) }
    let total = source.count(source.ctx)
    if !a11y_count_fits(total) { ret (zero, TooLarge) }
    let (first, count) = widget.visible_range(offset, height, total, extent)
    let (rows, rows_error) = mem.alloc[widget.Node](a, count)
    if rows_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < count {
        let index = first + i
        let item_key = source.key(source.ctx, index)
        var built: widget.Node = zero
        let built_error = source.build(source.ctx, a, index, &built)
        if built_error != ok { ret (zero, built_error) }
        // v2 (D979): no separator under the last row.
        let (made, made_error) = row(a, t, built, item_key, index, total, extent, width, separators && index + 1usize < total, is_selected(selected, item_key))
        if made_error != ok { ret (zero, made_error) }
        rows[i] = made
        i += 1usize
    }
    var view_style = style.defaults()
    view_style.width = style.Length { Px: width }
    view_style.height = style.Length { Px: height }
    view_style.overflow = .Clip
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = widget.scroll(key, widget.Scroll { axis: .Vertical, offset: offset, overscroll: .Clamp, momentum: true, scrollbar: true, thumb: control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.5), change: change, virtual_first: first, virtual_count: total, virtual_extent: extent, fades: false, virtual_extras: zero }, view_style, rows[0usize..count])
    // v2 (D979, docs/ux/components/VirtualList): a list with the full count.
    var sem: widget.Semantics = zero
    sem.role = 10u8
    sem.label = label
    sem.row_count = u32(total)
    ret (widget.semantics(0u64, sem, style.defaults(), body[0usize..1usize]), ok)
}

// How many cells of `cell_width` fit across `width`, at least one.
fn columns_across(width: f32, cell_width: f32, gap: f32) -> usize {
    if cell_width <= 0.0 { ret 1usize }
    var fit = usize((width + gap) / (cell_width + gap))
    if fit < 1usize { fit = 1usize }
    ret fit
}

// A cell of a grid: the item sized to the cell, a cell in the tree at its row and
// column, selected when its key is.
fn cell(a: *mem.Arena, t: *const control.Theme, item: widget.Node, key: widget.Key, row_index: usize, column_index: usize, size: geometry.Size, selected: bool) -> (widget.Node, err) {
    if row_index >= MAX_A11Y_COUNT || column_index >= MAX_A11Y_COUNT { ret (zero, TooLarge) }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = item
    var cell_style = control.sized_style(size.width, size.height)
    cell_style.overflow = .Clip
    // v2 (D979, docs/ux/components/GridView): a tile is `surface-container-low`
    // with `radius-md`, `secondary-container` when selected.
    cell_style.radius = t.tokens.radii.md
    cell_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
    if selected { cell_style.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) } }
    let (boxed, boxed_error) = mem.alloc[widget.Node](a, 1usize)
    if boxed_error != ok { ret (zero, TooLarge) }
    boxed[0usize] = widget.box(key, cell_style, body[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 14u8
    sem.row = u32(row_index + 1usize)
    sem.column = u32(column_index + 1usize)
    if selected { sem.states = accessibility.STATE_SELECTED }
    ret (widget.semantics(0u64, sem, style.defaults(), boxed[0usize..1usize]), ok)
}

// A grid view of static cells: the caller's items as cells of `cell_size`,
// wrapped across `width` -- as many columns as fit, so the count adapts to the
// width -- with `gap` between; `keys` name them and `selected` says which are. A
// grid in the tree named `label` with the row and column counts.
fn grid_view(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const widget.Node, keys: []const widget.Key, selected: []const widget.Key, cell_size: geometry.Size, gap: f32, width: f32) -> (widget.Node, err) {
    if keys.len != items.len || !a11y_count_fits(items.len) { ret (zero, TooLarge) }
    let columns = columns_across(width, cell_size.width, gap)
    if !a11y_count_fits(columns) { ret (zero, TooLarge) }
    let (cells, cells_error) = mem.alloc[widget.Node](a, items.len)
    if cells_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < items.len {
        let (made, made_error) = cell(a, t, items[i], keys[i], i / columns, i % columns, cell_size, is_selected(selected, keys[i]))
        if made_error != ok { ret (zero, made_error) }
        cells[i] = made
        i += 1usize
    }
    var flow_style = style.defaults()
    flow_style.width = style.Length { Px: width }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = widget.wrap(0u64, ui_layout.Wrap { axis: .Horizontal, main_gap: gap, cross_gap: gap }, flow_style, cells[0usize..items.len])
    var sem: widget.Semantics = zero
    sem.role = 30u8
    sem.label = label
    sem.column_count = u32(columns)
    sem.row_count = u32(ceil_count(items.len, columns))
    ret (widget.semantics(key, sem, style.defaults(), body[0usize..1usize]), ok)
}

// A virtual grid: the source's items as cells of `cell_size` in rows of as many
// as fit across `width`, the rows in a lazy viewport (keyed `key`) `height` tall
// -- only the visible rows' cells built, each row keyed `key + 1 + row` for the
// reconciler -- every move of `offset` reaching `change`. A grid in the tree
// named `label`, the viewport inside it.
fn virtual_grid(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: Source, selected: []const widget.Key, cell_size: geometry.Size, gap: f32, offset: f32, change: widget.Change[f32], width: f32, height: f32) -> (widget.Node, err) {
    if cell_size.height <= 0.0 { ret (zero, TooLarge) }
    let total = source.count(source.ctx)
    let columns = columns_across(width, cell_size.width, gap)
    if !a11y_count_fits(columns) { ret (zero, TooLarge) }
    let row_total = ceil_count(total, columns)
    if !a11y_count_fits(row_total) { ret (zero, TooLarge) }
    let extent = cell_size.height + gap
    let (first, count) = widget.visible_range(offset, height, row_total, extent)
    let (rows, rows_error) = mem.alloc[widget.Node](a, count)
    if rows_error != ok { ret (zero, TooLarge) }
    var r = 0usize
    while r < count {
        let row_index = first + r
        let row_start = row_index * columns
        var across = columns
        if total - row_start < across { across = total - row_start }
        let (cells, cells_error) = mem.alloc[widget.Node](a, across)
        if cells_error != ok { ret (zero, TooLarge) }
        var c = 0usize
        while c < across {
            let index = row_start + c
            let item_key = source.key(source.ctx, index)
            var built: widget.Node = zero
            let built_error = source.build(source.ctx, a, index, &built)
            if built_error != ok { ret (zero, built_error) }
            let (made, made_error) = cell(a, t, built, item_key, row_index, c, cell_size, is_selected(selected, item_key))
            if made_error != ok { ret (zero, made_error) }
            cells[c] = made
            c += 1usize
        }
        var row_style = style.defaults()
        row_style.width = style.Length { Px: width }
        row_style.height = style.Length { Px: extent }
        rows[r] = widget.flex(key + 1u64 + u64(row_index), ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: gap }, row_style, cells[0usize..across])
        r += 1usize
    }
    var view_style = style.defaults()
    view_style.width = style.Length { Px: width }
    view_style.height = style.Length { Px: height }
    view_style.overflow = .Clip
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = widget.scroll(key, widget.Scroll { axis: .Vertical, offset: offset, overscroll: .Clamp, momentum: true, scrollbar: true, thumb: control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.5), change: change, virtual_first: first, virtual_count: row_total, virtual_extent: extent, fades: false, virtual_extras: zero }, view_style, rows[0usize..count])
    var sem: widget.Semantics = zero
    sem.role = 30u8
    sem.label = label
    sem.column_count = u32(columns)
    sem.row_count = u32(row_total)
    ret (widget.semantics(0u64, sem, style.defaults(), body[0usize..1usize]), ok)
}

// --------------------------------------------------- paged collections (D835, P2-06)

// A turn of the page to a given index, for a dot, a button or a key.
type Turn = struct { index: usize, turn: widget.Change[usize] }

fn turn_fire(ctx: *void) -> err {
    let t = mem.cast[*Turn](ctx)
    ret widget.fire_change[usize](t.turn, t.index)
}

// What a page's swipe keeps across the frames of one drag: whether it turned,
// and (D982) how far the drag has moved, for a view that follows it. Reordering
// also keeps the item and one pending live-region notice in the same cell, and
// (D1196) whether the row's Move menu is open.
type ReorderNotice = enum u8 { None, Picked, Moved, Dropped, Cancelled }
type Swipe = struct { turned: bool, moved: f32, target: usize, item: widget.Key, notice: ReorderNotice, menu: bool }

// (D1377) A swipe row's settle, kept beside its `Swipe`: `step` is the last
// move's travel (a fling's speed, as the runtime's scroll momentum reads it),
// `residue` how far a released row still stands from its rest and `since` when
// that settle began (0: not yet stamped).
type SwipeSettle = struct { step: f32, residue: f32, since: i64 }

fn swipe_settle_cell(t: *const control.Theme, key: widget.Key) -> (*SwipeSettle, bool) {
    var none: *SwipeSettle = zero
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (none, false) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (none, false) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    let (kept, _, kept_error) = widget.state[SwipeSettle](&build, key ^ hash.fnv1a64("swipe-settle"), SwipeSettle { step: 0.0, residue: 0.0, since: 0i64 })
    if kept_error != ok { ret (none, false) }
    ret (kept, true)
}

// A page view's drag: the cell the swipe keeps (none on the view's first frame),
// where the pages stand, and whom to tell; (D982) settling, the drag only moves
// the strip and the release turns past the threshold.
// (D1378) `settling` keeps the last move's travel for a fling.
// (D1548) With a `pitch` (a carousel item and its gap; 0 for a page view) a
// release steps as many items as the strip was dragged, rounded (one at least),
// held to the ends.
// ponytail: a fling steps one item past its distance at most; a multi-item
// fling waits on a velocity kept over time rather than the last move's travel.
type Paging = struct { cell: *Swipe, has_cell: bool, current: usize, count: usize, threshold: f32, turn: widget.Change[usize], settle: bool, rtl: bool, settling: *SwipeSettle, has_settling: bool, pitch: f32 }

// (D1548) How many items a release past the threshold (or a fling) steps.
fn paging_steps(p: *const Paging, moved: f32) -> usize {
    if !(p.pitch > 0.0) { ret 1usize }
    var far = moved
    if far < 0.0 { far = 0.0 - far }
    var steps = usize(far / p.pitch + 0.5)
    if steps == 0usize { steps = 1usize }
    ret steps
}

fn page_drag(ctx: *void, g: widget.Gesture) -> err {
    let p = mem.cast[*Paging](ctx)
    switch g {
    case .DragStart as at:
        if p.has_cell {
            p.cell.turned = false
            p.cell.moved = 0.0
        }
        ret ok
    case .DragMove as d:
        if !p.has_cell { ret ok }
        if p.settle {
            let now_moved = d.position.x - d.start.x
            if p.has_settling { p.settling.step = now_moved - p.cell.moved }
            p.cell.moved = now_moved
            ret ok
        }
        if p.cell.turned { ret ok }
        // The drag's delta is since the last move; the distance is from the start.
        var moved = d.position.x - d.start.x
        if p.rtl { moved = 0.0 - moved }
        if moved < 0.0 - p.threshold && p.current + 1usize < p.count {
            p.cell.turned = true
            ret widget.fire_change[usize](p.turn, p.current + 1usize)
        }
        if moved > p.threshold && p.current > 0usize {
            p.cell.turned = true
            ret widget.fire_change[usize](p.turn, p.current - 1usize)
        }
        ret ok
    case .DragEnd as at:
        if !p.has_cell { ret ok }
        p.cell.turned = false
        var moved = p.cell.moved
        p.cell.moved = 0.0
        if !p.settle { ret ok }
        // (D1378, docs/ux/components/PageView, swipe threshold) A fling faster
        // than 1000 px/s (16 a frame at 60) in the drag's direction turns the page
        // whatever the distance.
        var step: f32 = 0.0
        if p.has_settling {
            step = p.settling.step
            p.settling.step = 0.0
        }
        if p.rtl {
            moved = 0.0 - moved
            step = 0.0 - step
        }
        let fling_on = step < -16.0 && moved < 0.0
        let fling_back = step > 16.0 && moved > 0.0
        let steps = paging_steps(p, moved)
        if (moved < 0.0 - p.threshold || fling_on) && p.current + 1usize < p.count {
            var ahead = p.current + steps
            if ahead >= p.count { ahead = p.count - 1usize }
            ret widget.fire_change[usize](p.turn, ahead)
        }
        if (moved > p.threshold || fling_back) && p.current > 0usize {
            var behind = 0usize
            if p.current > steps { behind = p.current - steps }
            ret widget.fire_change[usize](p.turn, behind)
        }
        ret ok
    default:
        ret ok
    }
}

// A page view: the page at `current` alone in a clipped box `width` by `height`
// (keyed `key`), a horizontal drag past a quarter of the width turning to the
// next or the previous page once per drag, Left and Right turning from the
// focused view by the theme's reading direction; every turn reaches `turn` with
// the index and the caller keeps `current`. A group in the tree with the page's
// position.
fn page_view(a: *mem.Arena, key: widget.Key, t: *const control.Theme, pages: []const widget.Node, current: usize, turn: widget.Change[usize], width: f32, height: f32) -> (widget.Node, err) {
    if pages.len == 0usize || current >= pages.len { ret (zero, TooLarge) }
    let (pagings, pagings_error) = mem.alloc[Paging](a, 1usize)
    if pagings_error != ok { ret (zero, TooLarge) }
    var none_cell: *Swipe = zero
    let rtl = t.tokens.direction == .RightToLeft
    var no_settle: *SwipeSettle = zero
    pagings[0usize] = Paging { cell: none_cell, has_cell: false, current: current, count: pages.len, threshold: width * 0.25, turn: turn, settle: false, rtl: rtl, settling: no_settle, has_settling: false, pitch: 0.0 }
    // The swipe's cell lives on the view's element from the frame before; on the
    // first frame there is none and a drag that frame turns nothing.
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error == ok {
        let (id, found) = widget.find_by_key(s, key)
        if found == 1usize {
            var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
            let (kept, _, kept_error) = widget.state[Swipe](&build, key, Swipe { turned: false, moved: 0.0, target: 0usize, item: 0u64, notice: .None, menu: false })
            if kept_error == ok {
                pagings[0usize].cell = kept
                pagings[0usize].has_cell = true
            }
        }
    }
    let (turns, turns_error) = mem.alloc[Turn](a, 2usize)
    if turns_error != ok { ret (zero, TooLarge) }
    var previous = current
    if current > 0usize { previous = current - 1usize }
    var next = current
    if current + 1usize < pages.len { next = current + 1usize }
    turns[0usize] = Turn { index: previous, turn: turn }
    turns[1usize] = Turn { index: next, turn: turn }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 2usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    var previous_key = 37u32
    var next_key = 39u32
    if rtl {
        previous_key = 39u32
        next_key = 37u32
    }
    shortcuts[0usize] = widget.Shortcut { key: previous_key, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&turns[0usize]), invoke: turn_fire } }
    shortcuts[1usize] = widget.Shortcut { key: next_key, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&turns[1usize]), invoke: turn_fire } }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = pages[current]
    var view_style = control.sized_style(width, height)
    view_style.overflow = .Clip
    let (hit, hit_error) = mem.alloc[widget.Node](a, 1usize)
    if hit_error != ok { ret (zero, TooLarge) }
    control.focus_look(t)
    hit[0usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&pagings[0usize]), invoke: page_drag }, gestures: 2u8, enabled: true, focusable: true }, view_style, body[0usize..1usize])
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..2usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), hit[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.row = u32(current + 1usize)
    sem.row_count = u32(pages.len)
    ret (widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

// A page indicator: a dot a page, keyed `key + 1 + index`, each a tap turning to
// its page; a tab list of tabs in the tree, the current selected. v2 (D973): the
// dots are 8 in `outline`, the current a 24 x 8 `primary` pill; the one control
// of the specification is `page_indicator_of`.
fn page_indicator(a: *mem.Arena, key: widget.Key, t: *const control.Theme, count: usize, current: usize, turn: widget.Change[usize]) -> (widget.Node, err) {
    if count == 0usize { ret (zero, TooLarge) }
    let (turns, turns_error) = mem.alloc[Turn](a, count)
    if turns_error != ok { ret (zero, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, count)
    if actions_error != ok { ret (zero, TooLarge) }
    let (dots, dots_error) = mem.alloc[widget.Node](a, count)
    if dots_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < count {
        turns[i] = Turn { index: i, turn: turn }
        actions[i] = widget.Submit { ctx: mem.cast[*void](&turns[i]), invoke: turn_fire }
        var dot = control.sized_style(8.0, 8.0)
        dot.radius = 4.0
        var tone: style.ColorRole = .Outline
        if i == current {
            tone = .Primary
            dot.width = style.Length { Px: 24.0 }
        }
        dot.background = paint.Brush { Solid: style.color(t.tokens, tone) }
        let (mark, mark_error) = mem.alloc[widget.Node](a, 1usize)
        if mark_error != ok { ret (zero, TooLarge) }
        mark[0usize] = widget.box(0u64, dot, zero)
        // The dot sits in the middle of a hit target 24 square, WCAG 2.5.8's
        // minimum (D1598; a large space, 16, was under it and the dots touch).
        let (centred, centred_error) = mem.alloc[widget.Node](a, 1usize)
        if centred_error != ok { ret (zero, TooLarge) }
        centred[0usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(24.0, 24.0), mark[0usize..1usize])
        let (region, region_error) = mem.alloc[widget.Node](a, 1usize)
        if region_error != ok { ret (zero, TooLarge) }
        control.focus_look(t)
        region[0usize] = widget.region(key + 1u64 + u64(i), widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&actions[i]), invoke: control.press_tap }, gestures: 1u8 | 4u8, enabled: true, focusable: true }, style.defaults(), centred[0usize..1usize])
        // Named "Page 3"; its place, "of 9", is the column and the count.
        let (named, named_error) = mem.alloc[u8](a, 24usize)
        if named_error != ok { ret (zero, TooLarge) }
        mem.copy[u8](named[0usize..5usize], "Page ")
        let digits = control.write_i64(named[5usize..24usize], i64(i + 1usize))
        var sem: widget.Semantics = zero
        sem.role = 19u8
        sem.label = named[0usize..5usize + digits]
        sem.column = u32(i + 1usize)
        sem.column_count = u32(count)
        sem.actions = accessibility.ACTION_PRESS
        if i == current { sem.states = accessibility.STATE_SELECTED }
        dots[i] = widget.semantics(0u64, sem, style.defaults(), region[0usize..1usize])
        i += 1usize
    }
    let (row_node, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    row_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, style.defaults(), dots[0usize..count])
    var sem: widget.Semantics = zero
    sem.role = 20u8
    sem.column_count = u32(count)
    ret (widget.semantics(key, sem, style.defaults(), row_node[0usize..1usize]), ok)
}

// A page indicator's form (D973): on media (the dots on a 32 tall
// `surface-container-high` pill) and whether it may turn.
type IndicatorOptions = struct { on_media: bool, disabled: bool }

fn indicator_options() -> IndicatorOptions {
    var out: IndicatorOptions = zero
    ret out
}

// What a tap on the track knows (D973): where the track is, the current page,
// the count and where the current pill's middle stands from the track's start.
type Scrub = struct { runtime: *widget.Runtime, key: widget.Key, current: usize, drawn: usize, count: usize, first: usize, shown: usize, start: f32, middle: f32, rtl: bool, turn: widget.Change[usize] }

fn indicator_dot_size(first: usize, shown: usize, count: usize, logical: usize, current: usize) -> f32 {
    if first + logical == current { ret 24.0 }
    if first > 0usize && logical == 0usize { ret 4.0 }
    if first > 0usize && logical == 1usize { ret 6.0 }
    if first + shown < count && logical + 1usize == shown { ret 4.0 }
    if first + shown < count && logical + 2usize == shown { ret 6.0 }
    ret 8.0
}

fn scrub_at(s: *Scrub, x: f32) -> err {
    let (area, found) = control.keyed_bounds(s.runtime, s.key)
    if !found { ret ok }
    var cursor = area.x + s.start
    var nearest = s.current
    var distance: f32 = 1000000.0
    var v = 0usize
    while v < s.shown {
        var logical = v
        if s.rtl { logical = s.shown - 1usize - v }
        let page = s.first + logical
        let size = indicator_dot_size(s.first, s.shown, s.count, logical, s.drawn)
        var d = x - (cursor + size * 0.5)
        if d < 0.0 { d = 0.0 - d }
        if d < distance {
            distance = d
            nearest = page
        }
        cursor += size + 8.0
        v += 1usize
    }
    if nearest == s.current { ret ok }
    while s.current != nearest {
        var next = s.current + 1usize
        if nearest < s.current { next = s.current - 1usize }
        let changed = widget.fire_change[usize](s.turn, next)
        if changed != ok { ret changed }
        s.current = next
    }
    ret ok
}

fn scrub_gesture(ctx: *void, g: widget.Gesture) -> err {
    let s = mem.cast[*Scrub](ctx)
    switch g {
    case .Tap as at:
        let (area, found) = control.keyed_bounds(s.runtime, s.key)
        if !found { ret ok }
        var before = at.x < area.x + s.middle
        if s.rtl { before = !before }
        if before {
            if s.current > 0usize { ret widget.fire_change[usize](s.turn, s.current - 1usize) }
            ret ok
        }
        if s.current + 1usize < s.count { ret widget.fire_change[usize](s.turn, s.current + 1usize) }
        ret ok
    case .DragMove as moved:
        ret scrub_at(s, moved.position.x)
    case .DragEnd as at:
        ret scrub_at(s, at.x)
    default:
        ret ok
    }
}

// v2 (D973, docs/ux/components/PageIndicator): one control, a fully rounded track
// (keyed `key + 1`) 32 tall at pointer density (48 touch), 12 in at the sides
// (16 touch), under the `on-surface` state layer. Its dots are 8 circles in
// `outline` 8 apart, the current page a 24 x 8 `primary` pill; past seven pages
// seven show, the window sliding with the pill, the outermost dots 4 and 6
// where the set continues. On media the dots stand on a 32 tall
// `surface-container-high` pill 12 in. A tap before the pill steps back one
// page, after it forward one; Left, Right, Page Up and Page Down step, Home and
// End go to the ends. A slider named "Page", its value "Page 2 of 5", said
// politely. Disabled, the dots and pill are `on-surface` at 38% and the track
// takes no focus.
// (D1474) The pill is 24 x 8, and a change slides it: each dot's width, height
// and colour ease between dot and pill over `duration-medium-2` on
// `ease-standard` (kept on the track, slot `key + 1 + 2097152 + visible index`),
// so the old pill shrinks as the new one stretches. A dot is keyed `key + 2 +
// visible index`.
// (D1489) Under reduced motion the pill moves without the stretch, the dots
// cross-fading between dot and pill colours over `duration-short-2`.
// ponytail: no touch haptics; the focus ring is the runtime's.
fn page_indicator_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, count: usize, current: usize, turn: widget.Change[usize], options: IndicatorOptions) -> (widget.Node, err) {
    if count == 0usize || current >= count { ret (zero, TooLarge) }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var h: f32 = 32.0
    var pad: f32 = 12.0
    if touch {
        h = 48.0
        pad = 16.0
    }
    let enabled = !options.disabled
    let rtl = t.tokens.direction == .RightToLeft
    var shown = count
    var first = 0usize
    if count > 7usize {
        shown = 7usize
        if current > 3usize { first = current - 3usize }
        if first + 7usize > count { first = count - 7usize }
    }
    var dot_ink = style.color(t.tokens, .Outline)
    var pill_ink = style.color(t.tokens, .Primary)
    if !enabled {
        dot_ink = control.with_alpha(style.color(t.tokens, .OnSurface), t.tokens.states.disabled_content)
        pill_ink = dot_ink
    }
    var inner: f32 = 0.0
    if options.on_media { inner = 12.0 }
    let (dots, dots_error) = mem.alloc[widget.Node](a, shown)
    if dots_error != ok { ret (zero, TooLarge) }
    var middle = pad + inner
    var v = 0usize
    while v < shown {
        var logical = v
        if rtl { logical = shown - 1usize - v }
        let page = first + logical
        let size = indicator_dot_size(first, shown, count, logical, current)
        // (D1474, docs/ux/components/PageIndicator, changing) The dot eases to
        // the 24 x 8 pill and back.
        let rest = indicator_dot_size(first, shown, count, logical, count)
        var pill_goal: f32 = 0.0
        if page == current { pill_goal = 1.0 }
        let pill_share = control.eased_on(t, key + 1u64, key + 1u64 + 2097152u64 + u64(v), pill_goal, false, t.tokens.durations.medium2)
        let dot_height = rest + (8.0 - rest) * pill_share
        var dot = control.sized_style(rest + (24.0 - rest) * pill_share, dot_height)
        dot.radius = dot_height * 0.5
        var ink_share = pill_share
        if t.tokens.motion.reduced { ink_share = control.faded_on(t, key + 1u64, key + 1u64 + 2097160u64 + u64(v), pill_goal, t.tokens.durations.short2) }
        dot.background = paint.Brush { Solid: style.mix(dot_ink, pill_ink, ink_share) }
        if page == current { middle += 12.0 }
        if (!rtl && page < current) || (rtl && page > current) { middle += size + 8.0 }
        dots[v] = widget.box(key + 2u64 + u64(v), dot, zero)
        v += 1usize
    }
    var row_style = style.defaults()
    row_style.height = style.Length { Px: h }
    if options.on_media {
        row_style.height = style.Length { Px: 32.0 }
        row_style.radius = 16.0
        row_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
        let sides = style.Length { Px: inner }
        let flat = style.Length { Px: 0.0 }
        row_style.padding = style.EdgeLengths { left: sides, top: flat, right: sides, bottom: flat }
    }
    let (rows, rows_error) = mem.alloc[widget.Node](a, 1usize)
    if rows_error != ok { ret (zero, TooLarge) }
    rows[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, row_style, dots[0usize..shown])
    if options.on_media {
        let (lifted, lifted_error) = mem.alloc[widget.Node](a, 1usize)
        if lifted_error != ok { ret (zero, TooLarge) }
        lifted[0usize] = rows[0usize]
        var band = style.defaults()
        band.height = style.Length { Px: h }
        rows[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, band, lifted[0usize..1usize])
    }
    let track_key = key + 1u64
    let state = control.control_state(t, track_key, enabled, false)
    var track = style.defaults()
    track.min_height = style.Length { Px: h }
    track.radius = h * 0.5
    track.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .OnSurface), control.state_opacity(t, state)) }
    let sides = style.Length { Px: pad }
    let flat = style.Length { Px: 0.0 }
    track.padding = style.EdgeLengths { left: sides, top: flat, right: sides, bottom: flat }
    let (scrubs, scrubs_error) = mem.alloc[Scrub](a, 1usize)
    if scrubs_error != ok { ret (zero, TooLarge) }
    scrubs[0usize] = Scrub { runtime: t.runtime, key: track_key, current: current, drawn: current, count: count, first: first, shown: shown, start: pad + inner, middle: middle, rtl: rtl, turn: turn }
    control.focus_look(t)
    let (regions, regions_error) = mem.alloc[widget.Node](a, 1usize)
    if regions_error != ok { ret (zero, TooLarge) }
    regions[0usize] = widget.region(track_key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&scrubs[0usize]), invoke: scrub_gesture }, gestures: 1u8 | 2u8, enabled: enabled, focusable: enabled }, track, rows[0usize..1usize])
    // The keys: Left, Right, Page Up and Page Down step, Home and End go to the
    // ends.
    let (turns, turns_error) = mem.alloc[Turn](a, 4usize)
    if turns_error != ok { ret (zero, TooLarge) }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 6usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    var back_key = 37u32
    var on_key = 39u32
    if t.tokens.direction == .RightToLeft {
        back_key = 39u32
        on_key = 37u32
    }
    var bound = 0usize
    if enabled && current > 0usize {
        turns[0usize] = Turn { index: current - 1usize, turn: turn }
        turns[1usize] = Turn { index: 0usize, turn: turn }
        let back = widget.Submit { ctx: mem.cast[*void](&turns[0usize]), invoke: turn_fire }
        shortcuts[bound] = widget.Shortcut { key: back_key, modifiers: zero, action: back }
        shortcuts[bound + 1usize] = widget.Shortcut { key: 33u32, modifiers: zero, action: back }
        shortcuts[bound + 2usize] = widget.Shortcut { key: 36u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&turns[1usize]), invoke: turn_fire } }
        bound += 3usize
    }
    if enabled && current + 1usize < count {
        turns[2usize] = Turn { index: current + 1usize, turn: turn }
        turns[3usize] = Turn { index: count - 1usize, turn: turn }
        let on = widget.Submit { ctx: mem.cast[*void](&turns[2usize]), invoke: turn_fire }
        shortcuts[bound] = widget.Shortcut { key: on_key, modifiers: zero, action: on }
        shortcuts[bound + 1usize] = widget.Shortcut { key: 34u32, modifiers: zero, action: on }
        shortcuts[bound + 2usize] = widget.Shortcut { key: 35u32, modifiers: zero, action: widget.Submit { ctx: mem.cast[*void](&turns[3usize]), invoke: turn_fire } }
        bound += 3usize
    }
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..bound], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), regions[0usize..1usize])
    // "Page 2 of 5".
    let (said, said_error) = mem.alloc[u8](a, 56usize)
    if said_error != ok { ret (zero, TooLarge) }
    var n = control.copy_text(said, "Page ")
    n += control.write_i64(said[n..56usize], i64(current + 1usize))
    n += control.copy_text(said[n..56usize], " of ")
    n += control.write_i64(said[n..56usize], i64(count))
    var sem: widget.Semantics = zero
    sem.role = 15u8
    sem.label = "Page"
    sem.value = said[0usize..n]
    sem.live = 1u8
    sem.actions = accessibility.ACTION_INCREMENT | accessibility.ACTION_DECREMENT
    if !enabled { sem.states = accessibility.STATE_DISABLED }
    ret (widget.semantics(key, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

// Pagination: a Previous button (keyed `key + 1`), the page numbers around
// `current` -- `window` of them, as digits, the current selected -- keyed
// `key + 3 + index` by page index, and a Next button (`key + 2`), the two disabled
// at the ends; each turns through `turn`. A group in the tree named `label`. v2
// (D973): drawn as `paged` below, the pages named by their digits and the ends
// "Previous" and "Next"; the seven fixed slots of the specification are
// `pagination_of`.
fn pagination(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, count: usize, current: usize, window: usize, turn: widget.Change[usize]) -> (widget.Node, err) {
    if count == 0usize || current >= count || window == 0usize { ret (zero, TooLarge) }
    var first = 0usize
    if current > window / 2usize { first = current - window / 2usize }
    if first + window > count {
        if count > window { first = count - window } else { first = 0usize }
    }
    var shown = window
    if first + shown > count { shown = count - first }
    let (slots, slots_error) = mem.alloc[usize](a, shown)
    if slots_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < shown {
        slots[i] = first + i
        i += 1usize
    }
    let (made, made_error) = paged(a, key, t, label, count, current, slots[0usize..shown], turn, "Previous", "Next", false, false)
    ret (made, made_error)
}

// A pagination's form (D973): the Previous and Next names (empty: "Previous
// page" and "Next page"), and compact (Previous, "Page 12 of 24", Next).
type PaginationOptions = struct { previous_label: str, next_label: str, compact: bool }

fn pagination_options() -> PaginationOptions {
    var out: PaginationOptions = zero
    ret out
}

// v2 (D973, docs/ux/components/Pagination): seven fixed slots -- the first page,
// the last, the current and its two neighbours, an ellipsis for each gap, a page
// standing in for an ellipsis that would hide only one -- so the control keeps
// its width as the page moves; every page is named "Page 12".
fn pagination_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, count: usize, current: usize, turn: widget.Change[usize], options: PaginationOptions) -> (widget.Node, err) {
    if count == 0usize || current >= count { ret (zero, TooLarge) }
    var shown = count
    if count > 7usize { shown = 7usize }
    let (slots, slots_error) = mem.alloc[usize](a, shown)
    if slots_error != ok { ret (zero, TooLarge) }
    if count <= 7usize {
        var i = 0usize
        while i < count {
            slots[i] = i
            i += 1usize
        }
    } else {
        // An ellipsis is `count`, which no page is.
        slots[0usize] = 0usize
        slots[6usize] = count - 1usize
        if current <= 3usize {
            slots[1usize] = 1usize
            slots[2usize] = 2usize
            slots[3usize] = 3usize
            slots[4usize] = 4usize
            slots[5usize] = count
        } else {
            if current + 4usize >= count {
                slots[1usize] = count
                slots[2usize] = count - 5usize
                slots[3usize] = count - 4usize
                slots[4usize] = count - 3usize
                slots[5usize] = count - 2usize
            } else {
                slots[1usize] = count
                slots[2usize] = current - 1usize
                slots[3usize] = current
                slots[4usize] = current + 1usize
                slots[5usize] = count
            }
        }
    }
    var back = options.previous_label
    if back.len == 0usize { back = "Previous page" }
    var forward = options.next_label
    if forward.len == 0usize { forward = "Next page" }
    if options.compact && options.previous_label.len == 0usize { back = "Previous" }
    if options.compact && options.next_label.len == 0usize { forward = "Next" }
    let (made, made_error) = paged(a, key, t, label, count, current, slots[0usize..shown], turn, back, forward, true, options.compact)
    ret (made, made_error)
}

// v2 (D973, docs/ux/components/Pagination): Previous (keyed `key + 1`) and Next
// (`key + 2`) are start-facing and end-facing icon buttons in
// `on-surface-variant`, `on-surface` at 38% and out of the Tab order at the ends;
// between them, 4 apart, the pages (keyed `key + 3 + index`) as round buttons 32
// across at pointer density (40 touch), 8 at the sides from three digits, their
// `label-large` numerals in `on-surface-variant` under the state layer, the
// current one `secondary-container` with `on-secondary-container` numerals,
// Selected and Current, and doing nothing when pressed; an ellipsis (a slot of
// `count`) is "…" 20 wide (24 touch) out of the tree. Compact, "Page 12 of 24" in
// `label-large` stands between the buttons. A group named `label` saying the
// current page of the count.
// (D1239) The table footer is `pagination_footer`.
// ponytail: the focus ring is
// the runtime's.
// (D1239) `value` written with `separator` between each group of three digits
// ("1,284"); the length.
fn write_grouped(out: []u8, value: usize, separator: u8) -> usize {
    var digits: [24]u8 = zero
    var count = 0usize
    var rest = value
    while true {
        digits[count] = u8(48usize + rest % 10usize)
        count += 1usize
        rest = rest / 10usize
        if rest == 0usize { break }
    }
    var at = 0usize
    while count > 0usize {
        count -= 1usize
        if at < out.len { out[at] = digits[count] }
        at += 1usize
        if count > 0usize && count % 3usize == 0usize {
            if at < out.len { out[at] = separator }
            at += 1usize
        }
    }
    ret at
}

// (D1239) The first record a table shows after its page size becomes `size`:
// the start of the page that still holds the old first record (index `first`),
// so it stays in view -- 21-40 at 20 per page becomes 1-50 at 50.
fn page_first_after_resize(first: usize, size: usize) -> usize {
    if size == 0usize { ret 0usize }
    ret first / size * size
}

// (D1239, docs/ux/components/Pagination, table footer) Under a table: a row
// `control-lg` 48 tall, end-aligned, 16 between groups: "Rows per page" in
// `body-medium` `on-surface-variant` before a select (keyed `key + 1`) of `sizes`
// with `size` chosen, opened by `size_toggle` and picking through `size_picks`;
// the range "21-40 of 1,284" (an en dash, the digits grouped with ',' or, for a
// `separator` of '.', a dot) in `on-surface`; then Previous and Next icon buttons
// (`key + 2`, `key + 3`), disabled at the ends, turning to the first record of the
// neighbouring page through `turn`. A group in the tree named `label`.
fn pagination_footer(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, total: usize, first: usize, size: usize, sizes: []const usize, size_open: bool, size_toggle: *const widget.Submit, size_picks: []const widget.Submit, turn: widget.Change[usize], separator: u8, width: f32) -> (widget.Node, err) {
    if sizes.len == 0usize || size_picks.len != sizes.len || size == 0usize { ret (zero, TooLarge) }
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    var caption = control.text_options()
    caption.role = .BodyMedium
    caption.wrap = .None
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (per_page, per_page_error) = control.colored_text(a, 0u64, "Rows per page", t, caption, muted)
    if per_page_error != ok { ret (zero, per_page_error) }
    parts[0usize] = per_page
    // The select of sizes, its options written once into the arena.
    let (options, options_error) = mem.alloc[str](a, sizes.len)
    if options_error != ok { ret (zero, TooLarge) }
    var chosen = 0usize
    var o = 0usize
    while o < sizes.len {
        let (digits, digits_error) = mem.alloc[u8](a, 24usize)
        if digits_error != ok { ret (zero, TooLarge) }
        let n = control.write_i64(digits, i64(sizes[o]))
        options[o] = digits[0usize..n]
        if sizes[o] == size { chosen = o }
        o += 1usize
    }
    let (picker, picker_error) = control.select(a, key + 1u64, t, "Rows per page", options, chosen, size_open, size_toggle, size_picks)
    if picker_error != ok { ret (zero, picker_error) }
    parts[1usize] = picker
    // The range.
    var last = first + size
    if last > total { last = total }
    let (range_bytes, range_error) = mem.alloc[u8](a, 96usize)
    if range_error != ok { ret (zero, TooLarge) }
    var r = 0usize
    if total == 0usize {
        r = write_grouped(range_bytes, 0usize, separator)
    } else {
        r = write_grouped(range_bytes, first + 1usize, separator)
        r += control.copy_text(range_bytes[r..96usize], "–")
        r += write_grouped(range_bytes[r..96usize], last, separator)
    }
    r += control.copy_text(range_bytes[r..96usize], " of ")
    r += write_grouped(range_bytes[r..96usize], total, separator)
    let (range_node, range_node_error) = control.colored_text(a, 0u64, range_bytes[0usize..r], t, caption, style.color(t.tokens, .OnSurface))
    if range_node_error != ok { ret (zero, range_node_error) }
    parts[2usize] = range_node
    // Previous and Next.
    var side = t.tokens.sizes.control_sm
    var glyph = t.tokens.sizes.icon_sm
    if touch {
        side = t.tokens.sizes.control_md
        glyph = t.tokens.sizes.icon_md
    }
    let (turns, turns_error) = mem.alloc[Turn](a, 2usize)
    if turns_error != ok { ret (zero, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, 2usize)
    if actions_error != ok { ret (zero, TooLarge) }
    var back = 0usize
    if first > size { back = first - size }
    turns[0usize] = Turn { index: back, turn: turn }
    turns[1usize] = Turn { index: first + size, turn: turn }
    actions[0usize] = widget.Submit { ctx: mem.cast[*void](&turns[0usize]), invoke: turn_fire }
    actions[1usize] = widget.Submit { ctx: mem.cast[*void](&turns[1usize]), invoke: turn_fire }
    let (back_button, back_error) = control.glyph_action(a, key + 2u64, t, .ChevronLeft, "Previous", &actions[0usize], side, glyph, muted, first > 0usize, 0u32, 0u32, 0u64)
    if back_error != ok { ret (zero, back_error) }
    let (next_button, next_error) = control.glyph_action(a, key + 3u64, t, .ChevronRight, "Next", &actions[1usize], side, glyph, muted, first + size < total, 0u32, 0u32, 0u64)
    if next_error != ok { ret (zero, next_error) }
    parts[3usize] = back_button
    parts[4usize] = next_button
    var footer_row = control.sized_style(width, t.tokens.sizes.control_lg)
    let (row_node, row_node_error) = mem.alloc[widget.Node](a, 1usize)
    if row_node_error != ok { ret (zero, TooLarge) }
    row_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .End, cross: .Center, gap: 16.0 }, footer_row, parts[0usize..5usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    ret (widget.semantics(key, sem, style.defaults(), row_node[0usize..1usize]), ok)
}

fn paged(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, count: usize, current: usize, slots: []const usize, turn: widget.Change[usize], previous_label: str, next_label: str, named: bool, compact: bool) -> (widget.Node, err) {
    let touch = t.tokens.metrics.control_height > t.tokens.sizes.control_sm
    var side = t.tokens.sizes.control_sm
    var glyph = t.tokens.sizes.icon_sm
    var gap_width: f32 = 20.0
    if touch {
        side = t.tokens.sizes.control_md
        glyph = t.tokens.sizes.icon_md
        gap_width = 24.0
    }
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    var idle: widget.Submit = zero
    let (turns, turns_error) = mem.alloc[Turn](a, slots.len + 2usize)
    if turns_error != ok { ret (zero, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, slots.len + 2usize)
    if actions_error != ok { ret (zero, TooLarge) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, slots.len + 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var previous = current
    if current > 0usize { previous = current - 1usize }
    var next = current
    if current + 1usize < count { next = current + 1usize }
    turns[0usize] = Turn { index: previous, turn: turn }
    turns[1usize] = Turn { index: next, turn: turn }
    actions[0usize] = widget.Submit { ctx: mem.cast[*void](&turns[0usize]), invoke: turn_fire }
    actions[1usize] = widget.Submit { ctx: mem.cast[*void](&turns[1usize]), invoke: turn_fire }
    var back_glyph: control.GlyphKind = .ChevronLeft
    var next_glyph: control.GlyphKind = .ChevronRight
    if t.tokens.direction == .RightToLeft {
        back_glyph = .ChevronRight
        next_glyph = .ChevronLeft
    }
    if compact {
        var button_options = control.button_options()
        button_options.variant = .Plain
        button_options.enabled = current > 0usize
        let (back_button, back_error) = control.button(a, key + 1u64, t, previous_label, &actions[0usize], button_options)
        if back_error != ok { ret (zero, back_error) }
        parts[0usize] = back_button
    } else {
        let (back_button, back_error) = control.glyph_action(a, key + 1u64, t, back_glyph, previous_label, &actions[0usize], side, glyph, muted, current > 0usize, 0u32, 0u32, 0u64)
        if back_error != ok { ret (zero, back_error) }
        parts[0usize] = back_button
    }
    var n = 1usize
    var caption = control.text_options()
    caption.role = .LabelLarge
    caption.wrap = .None
    if compact {
        let (said, said_error) = mem.alloc[u8](a, 56usize)
        if said_error != ok { ret (zero, TooLarge) }
        var m = control.copy_text(said, "Page ")
        m += control.write_i64(said[m..56usize], i64(current + 1usize))
        m += control.copy_text(said[m..56usize], " of ")
        m += control.write_i64(said[m..56usize], i64(count))
        let (words, words_error) = control.colored_text(a, 0u64, said[0usize..m], t, caption, muted)
        if words_error != ok { ret (zero, words_error) }
        parts[n] = words
        n += 1usize
    } else {
        var i = 0usize
        while i < slots.len {
            let page = slots[i]
            if page >= count {
                let (dots, dots_error) = control.colored_text(a, 0u64, "…", t, caption, muted)
                if dots_error != ok { ret (zero, dots_error) }
                let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
                if held_error != ok { ret (zero, TooLarge) }
                held[0usize] = dots
                let (hidden, hidden_error) = mem.alloc[widget.Node](a, 1usize)
                if hidden_error != ok { ret (zero, TooLarge) }
                hidden[0usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(gap_width, side), held[0usize..1usize])
                var quiet: widget.Semantics = zero
                quiet.hidden = true
                parts[n] = widget.semantics(0u64, quiet, style.defaults(), hidden[0usize..1usize])
                n += 1usize
                i += 1usize
                continue
            }
            turns[2usize + i] = Turn { index: page, turn: turn }
            actions[2usize + i] = widget.Submit { ctx: mem.cast[*void](&turns[2usize + i]), invoke: turn_fire }
            let is_current = page == current
            if is_current { actions[2usize + i] = idle }
            let (digits, digits_error) = mem.alloc[u8](a, 26usize)
            if digits_error != ok { ret (zero, TooLarge) }
            let digit_count = control.write_i64(digits, i64(page + 1usize))
            var name = digits[0usize..digit_count]
            if named {
                let (words, words_error) = mem.alloc[u8](a, 26usize)
                if words_error != ok { ret (zero, TooLarge) }
                var m = control.copy_text(words, "Page ")
                m += control.copy_text(words[m..26usize], digits[0usize..digit_count])
                name = words[0usize..m]
            }
            let page_key = key + 3u64 + u64(page)
            let state = control.control_state(t, page_key, true, is_current)
            // (D1439, docs/ux/components/Pagination, motion) The current fill and
            // numerals cross-fade over `duration-short-2` on `ease-standard` (kept
            // on the page, slot `+ 1048598`); reduced motion changes at once.
            var current_goal: f32 = 0.0
            if is_current { current_goal = 1.0 }
            let filled = control.eased_on(t, page_key, page_key + 1048598u64, current_goal, false, t.tokens.durations.short2)
            let fill = style.color(t.tokens, .SecondaryContainer)
            let ink = style.mix(muted, style.color(t.tokens, .OnSecondaryContainer), filled)
            var look = style.resolve(t.tokens, .Plain, state)
            look.background = style.layer(control.with_alpha(fill, fill.alpha * filled), ink, control.state_opacity(t, state))
            look.foreground = ink
            look.border_width = 0.0
            look.opacity = 1.0
            look.radius = side * 0.5
            look.custom_padding = true
            var sides: f32 = 0.0
            if digit_count >= 3usize { sides = 8.0 }
            look.padding = sides
            look.padding_y = 0.0
            look.min_width = side
            look.min_height = side
            let (numeral, numeral_error) = control.colored_text(a, 0u64, digits[0usize..digit_count], t, caption, ink)
            if numeral_error != ok { ret (zero, numeral_error) }
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = numeral
            var centre = style.defaults()
            centre.min_width = style.Length { Px: control.max_zero(side - 2.0 * sides) }
            centre.height = style.Length { Px: side }
            let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, centre, held[0usize..1usize])
            var states = 0u32
            if is_current { states = accessibility.STATE_CURRENT }
            let (numbered, numbered_error) = control.pressable_states(a, page_key, t, 3u8, name, look, true, is_current, states, 0u32, 0u64, &actions[2usize + i], content)
            if numbered_error != ok { ret (zero, numbered_error) }
            parts[n] = numbered
            n += 1usize
            i += 1usize
        }
    }
    if compact {
        var button_options = control.button_options()
        button_options.variant = .Plain
        button_options.enabled = current + 1usize < count
        let (next_button, next_error) = control.button(a, key + 2u64, t, next_label, &actions[1usize], button_options)
        if next_error != ok { ret (zero, next_error) }
        parts[n] = next_button
    } else {
        let (next_button, next_error) = control.glyph_action(a, key + 2u64, t, next_glyph, next_label, &actions[1usize], side, glyph, muted, current + 1usize < count, 0u32, 0u32, 0u64)
        if next_error != ok { ret (zero, next_error) }
        parts[n] = next_button
    }
    n += 1usize
    let (row_node, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    row_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), parts[0usize..n])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    sem.row = u32(current + 1usize)
    sem.row_count = u32(count)
    ret (widget.semantics(key, sem, style.defaults(), row_node[0usize..1usize]), ok)
}

// A carousel: a page view (keyed `key`) between a Previous button (`key + 1`)
// and a Next button (`key + 2`), the page indicator (`key + 3`, its dots
// `key + 4 + index`) below; every way of turning reaches the one `turn`.
fn carousel(a: *mem.Arena, key: widget.Key, t: *const control.Theme, pages: []const widget.Node, current: usize, turn: widget.Change[usize], width: f32, height: f32) -> (widget.Node, err) {
    if pages.len == 0usize || current >= pages.len { ret (zero, TooLarge) }
    let (view, view_error) = page_view(a, key, t, pages, current, turn, width, height)
    if view_error != ok { ret (zero, view_error) }
    let (turns, turns_error) = mem.alloc[Turn](a, 2usize)
    if turns_error != ok { ret (zero, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, 2usize)
    if actions_error != ok { ret (zero, TooLarge) }
    var previous = current
    if current > 0usize { previous = current - 1usize }
    var next = current
    if current + 1usize < pages.len { next = current + 1usize }
    turns[0usize] = Turn { index: previous, turn: turn }
    turns[1usize] = Turn { index: next, turn: turn }
    actions[0usize] = widget.Submit { ctx: mem.cast[*void](&turns[0usize]), invoke: turn_fire }
    actions[1usize] = widget.Submit { ctx: mem.cast[*void](&turns[1usize]), invoke: turn_fire }
    var back = control.button_options()
    back.variant = .Plain
    back.enabled = current > 0usize
    var (back_button, back_error) = control.button(a, key + 1u64, t, "<", &actions[0usize], back)
    // Android: the pager arrows are 40 dp icon buttons with the M3 chevrons (the text glyphs read as stray marks)
    if t.tokens.profile == .MaterialLike {
        let (icon_back, icon_back_error) = control.material_icon_button(a, key + 1u64, t, .ChevronLeft, "Previous", &actions[0usize], .Plain, current > 0usize, false)
        back_button = icon_back
        back_error = icon_back_error
    }
    if back_error != ok { ret (zero, back_error) }
    var forward = control.button_options()
    forward.variant = .Plain
    forward.enabled = current + 1usize < pages.len
    var (next_button, next_error) = control.button(a, key + 2u64, t, ">", &actions[1usize], forward)
    if t.tokens.profile == .MaterialLike {
        let (icon_next, icon_next_error) = control.material_icon_button(a, key + 2u64, t, .ChevronRight, "Next", &actions[1usize], .Plain, current + 1usize < pages.len, false)
        next_button = icon_next
        next_error = icon_next_error
    }
    if next_error != ok { ret (zero, next_error) }
    let (across, across_error) = mem.alloc[widget.Node](a, 3usize)
    if across_error != ok { ret (zero, TooLarge) }
    across[0usize] = back_button
    across[1usize] = view
    across[2usize] = next_button
    let (dots, dots_error) = page_indicator(a, key + 3u64, t, pages.len, current, turn)
    if dots_error != ok { ret (zero, dots_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: t.tokens.spacing.xs }, style.defaults(), across[0usize..3usize])
    parts[1usize] = dots
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Center, gap: t.tokens.spacing.xs }, style.defaults(), parts[0usize..2usize]), ok)
}

// ------------------------------------------------ collection interaction (D839, P2-07)

// The swipe cell of the element under `key` from the frame before, if there is one
// (D835): what a drag that must act once keeps across the frames it lasts.
fn swipe_cell(t: *const control.Theme, key: widget.Key) -> (*Swipe, bool) {
    var none: *Swipe = zero
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (none, false) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (none, false) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    let (kept, _, kept_error) = widget.state[Swipe](&build, key, Swipe { turned: false, moved: 0.0, target: 0usize, item: 0u64, notice: .None, menu: false })
    if kept_error != ok { ret (none, false) }
    ret (kept, true)
}

// A move of a row from one index to another, the explicit action a reorder is.
type Reorder = struct { from: usize, to: usize }

// A row's drag in a reorderable list: which row, how many, how tall each, where
// the list is (by key), and whom to tell on the drop.
// (D982) The cell keeps how far the row has been dragged, so the list can draw
// it lifted where the pointer holds it.
type Dragging = struct { runtime: *widget.Runtime, list: widget.Key, item: widget.Key, index: usize, count: usize, extent: f32, move: widget.Change[Reorder], cell: *Swipe, has_cell: bool }

fn reorder_drag(ctx: *void, g: widget.Gesture) -> err {
    let d = mem.cast[*Dragging](ctx)
    switch g {
    case .DragStart as at:
        if d.has_cell {
            d.cell.turned = false
            d.cell.moved = 0.0
            d.cell.target = d.index
            d.cell.item = d.item
            d.cell.notice = .Picked
        }
        ret ok
    case .DragMove as dm:
        if d.has_cell {
            d.cell.moved = dm.position.y - dm.start.y
            var spot = f32(d.index) + d.cell.moved / d.extent
            if spot < 0.0 { spot = 0.0 }
            var to = usize(spot + 0.5)
            if to >= d.count { to = d.count - 1usize }
            if to != d.cell.target {
                d.cell.target = to
                d.cell.notice = .Moved
            }
        }
        ret ok
    case .DragEnd as at:
        if d.has_cell { d.cell.moved = 0.0 }
        let (area, has_area) = keyed_bounds_of(d.runtime, d.list)
        if !has_area || d.extent <= 0.0 || at.x < area.x || at.x >= area.x + area.width || at.y < area.y || at.y >= area.y + area.height {
            if d.has_cell { d.cell.notice = .Cancelled }
            ret ok
        }
        var to = 0usize
        if at.y > area.y { to = usize((at.y - area.y) / d.extent) }
        if to >= d.count { to = d.count - 1usize }
        if d.has_cell {
            d.cell.target = to
            d.cell.notice = .Dropped
        }
        if to == d.index { ret ok }
        ret widget.fire_change[Reorder](d.move, Reorder { from: d.index, to: to })
    default:
        ret ok
    }
}

// A keyboard move of a row by one.
type Nudging = struct { item: widget.Key, index: usize, count: usize, up: bool, move: widget.Change[Reorder], cell: *Swipe, has_cell: bool }

fn reorder_nudge(ctx: *void) -> err {
    let n = mem.cast[*Nudging](ctx)
    if n.up {
        if n.index == 0usize { ret ok }
        if n.has_cell {
            n.cell.item = n.item
            n.cell.target = n.index - 1usize
            n.cell.notice = .Moved
        }
        ret widget.fire_change[Reorder](n.move, Reorder { from: n.index, to: n.index - 1usize })
    }
    if n.index + 1usize >= n.count { ret ok }
    if n.has_cell {
        n.cell.item = n.item
        n.cell.target = n.index + 1usize
        n.cell.notice = .Moved
    }
    ret widget.fire_change[Reorder](n.move, Reorder { from: n.index, to: n.index + 1usize })
}

// (D1196) A reorderable row's semantic actions: Press is the row's own, and
// Show menu opens its Move menu in the row's cell. (D1197) Its named actions
// are the moves it can make, in Move up, Move down, Move to top, Move to bottom
// order: the first row names only the downward pair, the last the upward one.
type ReorderRow = struct { runtime: *widget.Runtime, action: widget.Submit, cell: *Swipe, has_cell: bool, item: widget.Key, index: usize, count: usize, move: widget.Change[Reorder] }

fn reorder_row_names(index: usize, count: usize) -> str {
    if count < 2usize { ret "" }
    if index == 0usize { ret "Move down\nMove to bottom" }
    if index + 1usize == count { ret "Move up\nMove to top" }
    ret "Move up\nMove down\nMove to top\nMove to bottom"
}

fn reorder_row_action(ctx: *void, action: u32) -> err {
    let r = back_of[ReorderRow](ctx)
    if action == accessibility.ACTION_PRESS { ret widget.fire_submit(r.action) }
    if action == accessibility.ACTION_SHOW_MENU && r.has_cell {
        r.cell.menu = true
        widget.request_animation_frame(r.runtime)
    }
    if action >= widget.ACTION_NAMED && r.has_cell && r.count >= 2usize {
        var command = usize(action - widget.ACTION_NAMED)
        if r.index == 0usize { command = 2usize * command + 1usize } else if r.index + 1usize == r.count { command = 2usize * command }
        var pick = ReorderPick { runtime: r.runtime, cell: r.cell, item: r.item, from: r.index, to: r.index, move: r.move }
        if command == 0usize { pick.to = r.index - 1usize }
        if command == 1usize { pick.to = r.index + 1usize }
        if command == 2usize { pick.to = 0usize }
        if command == 3usize { pick.to = r.count - 1usize }
        ret reorder_pick(ctx_of(&pick))
    }
    ret ok
}

// (D1196) A Move menu command: it closes the menu and reports the move unless
// it lands where it started, which is also how the menu is dismissed.
type ReorderPick = struct { runtime: *widget.Runtime, cell: *Swipe, item: widget.Key, from: usize, to: usize, move: widget.Change[Reorder] }

fn reorder_pick(ctx: *void) -> err {
    let p = back_of[ReorderPick](ctx)
    p.cell.menu = false
    widget.request_animation_frame(p.runtime)
    if p.to == p.from { ret ok }
    p.cell.item = p.item
    p.cell.target = p.to
    p.cell.notice = .Moved
    ret widget.fire_change[Reorder](p.move, Reorder { from: p.from, to: p.to })
}

// (D1210) A touch hold on a row opens its Move menu.
fn reorder_row_hold(ctx: *void) -> err {
    ret reorder_row_action(ctx, accessibility.ACTION_SHOW_MENU)
}

type ReorderKeyCommand = enum u8 { Toggle, Drop, Cancel, Previous, Next, First, Last }
type ReorderKeyboard = struct { runtime: *widget.Runtime, item: widget.Key, index: usize, count: usize, move: widget.Change[Reorder], cell: *Swipe, has_cell: bool, command: ReorderKeyCommand }

fn reorder_keyboard_fire(ctx: *void) -> err {
    let k = mem.cast[*ReorderKeyboard](ctx)
    if !k.has_cell { ret ok }
    if k.command == .Toggle && !k.cell.turned {
        k.cell.turned = true
        k.cell.moved = f32(k.index)
        k.cell.target = k.index
        k.cell.item = k.item
        k.cell.notice = .Picked
        widget.request_animation_frame(k.runtime)
        ret ok
    }
    if k.command == .Cancel {
        k.cell.turned = false
        k.cell.moved = 0.0
        k.cell.notice = .Cancelled
        widget.request_animation_frame(k.runtime)
        ret ok
    }
    if k.command == .Drop || k.command == .Toggle {
        if !k.cell.turned { ret ok }
        var to = usize(k.cell.moved)
        if to >= k.count { to = k.count - 1usize }
        k.cell.turned = false
        k.cell.moved = 0.0
        k.cell.target = to
        k.cell.notice = .Dropped
        widget.request_animation_frame(k.runtime)
        if to == k.index { ret ok }
        ret widget.fire_change[Reorder](k.move, Reorder { from: k.index, to: to })
    }
    if !k.cell.turned { ret ok }
    var to = usize(k.cell.moved)
    if k.command == .Previous && to > 0usize { to -= 1usize }
    if k.command == .Next && to + 1usize < k.count { to += 1usize }
    if k.command == .First { to = 0usize }
    if k.command == .Last { to = k.count - 1usize }
    k.cell.moved = f32(to)
    if to != k.cell.target {
        k.cell.target = to
        k.cell.notice = .Moved
    }
    widget.request_animation_frame(k.runtime)
    ret ok
}

fn keyed_bounds_of(runtime: *widget.Runtime, key: widget.Key) -> (geometry.Rect, bool) {
    let (s, state_error) = widget.state_of(runtime)
    if state_error != ok { ret (zero, false) }
    let (id, count) = widget.find_by_key(s, key)
    if count == 0usize { ret (zero, false) }
    let (area, has_area) = widget.bounds_of(runtime, id)
    ret (area, has_area)
}

// A reorderable list: the caller's rows, `extent` tall each, in a column `width`
// wide (keyed `key`); a row (keyed by its key) is a focusable drag region whose
// drop reports the move from its index to the row under the pointer, and Alt+Up
// and Alt+Down from the focused row report a move by one; the caller reorders
// its model and rebuilds. A list of list items in the tree named `label`.
fn reorderable_list(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const widget.Node, keys: []const widget.Key, extent: f32, move: widget.Change[Reorder], width: f32) -> (widget.Node, err) {
    if keys.len != items.len || extent <= 0.0 { ret (zero, TooLarge) }
    let (rows, rows_error) = mem.alloc[widget.Node](a, items.len)
    if rows_error != ok { ret (zero, TooLarge) }
    let (drags, drags_error) = mem.alloc[Dragging](a, items.len)
    if drags_error != ok { ret (zero, TooLarge) }
    let (nudges, nudges_error) = mem.alloc[Nudging](a, 2usize * items.len)
    if nudges_error != ok { ret (zero, TooLarge) }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 2usize * items.len)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    var held: input.Modifiers = zero
    held.alt = true
    var i = 0usize
    while i < items.len {
        var no_cell_yet: *Swipe = zero
        drags[i] = Dragging { runtime: t.runtime, list: key, item: keys[i], index: i, count: items.len, extent: extent, move: move, cell: no_cell_yet, has_cell: false }
        nudges[2usize * i] = Nudging { item: keys[i], index: i, count: items.len, up: true, move: move, cell: no_cell_yet, has_cell: false }
        nudges[2usize * i + 1usize] = Nudging { item: keys[i], index: i, count: items.len, up: false, move: move, cell: no_cell_yet, has_cell: false }
        shortcuts[2usize * i] = widget.Shortcut { key: 38u32, modifiers: held, action: widget.Submit { ctx: mem.cast[*void](&nudges[2usize * i]), invoke: reorder_nudge } }
        shortcuts[2usize * i + 1usize] = widget.Shortcut { key: 40u32, modifiers: held, action: widget.Submit { ctx: mem.cast[*void](&nudges[2usize * i + 1usize]), invoke: reorder_nudge } }
        let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
        if body_error != ok { ret (zero, TooLarge) }
        body[0usize] = items[i]
        var row_style = style.defaults()
        row_style.width = style.Length { Px: width }
        row_style.height = style.Length { Px: extent }
        // Android (round 88): a 24 dp drag handle leads the row, and the row takes the list item's state layers (on-surface 8 % hover, 10 % focus and pressed).
        if t.tokens.profile == .MaterialLike {
            let state = control.control_state(t, keys[i], true, false)
            row_style.background = paint.Brush { Solid: style.layer(paint.rgba(0.0, 0.0, 0.0, 0.0), style.color(t.tokens, .OnSurface), control.state_opacity(t, state)) }
            let (handle, handle_error) = control.icon_square(a, style.color(t.tokens, .OnSurfaceVariant), .DragHandle, 24.0)
            if handle_error != ok { ret (zero, handle_error) }
            let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
            if pair_error != ok { ret (zero, TooLarge) }
            pair[0usize] = handle
            pair[1usize] = items[i]
            var inset = style.defaults()
            inset.width = style.Length { Px: width }
            inset.height = style.Length { Px: extent }
            inset.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 0.0 } }
            body[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 16.0 }, inset, pair[0usize..2usize])
        }
        let (region, region_error) = mem.alloc[widget.Node](a, 1usize)
        if region_error != ok { ret (zero, TooLarge) }
        control.focus_look(t)
        region[0usize] = widget.region(keys[i], widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&drags[i]), invoke: reorder_drag }, gestures: 2u8 | 4u8, enabled: true, focusable: true }, row_style, body[0usize..1usize])
        let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
        if scoped_error != ok { ret (zero, TooLarge) }
        scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[2usize * i..2usize * i + 2usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), region[0usize..1usize])
        var sem: widget.Semantics = zero
        sem.role = 11u8
        sem.row = u32(i + 1usize)
        sem.row_count = u32(items.len)
        rows[i] = widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize])
        i += 1usize
    }
    var column_style = style.defaults()
    column_style.width = style.Length { Px: width }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(key, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, column_style, rows[0usize..items.len])
    var sem: widget.Semantics = zero
    sem.role = 10u8
    sem.label = label
    sem.row_count = u32(items.len)
    ret (widget.semantics(0u64, sem, style.defaults(), column[0usize..1usize]), ok)
}

// A pull's drag: the swipe cell, how far down counts, and whom to tell; (D982)
// settling, the drag records the damped pull and the release past the threshold
// refreshes.
type Pulling = struct { cell: *Swipe, has_cell: bool, threshold: f32, refresh: widget.Submit, settle: bool }

// The pull the content shows for a finger's travel (D982): one for one to 40,
// half past it, no more than 120.
fn damped_pull(travel: f32) -> f32 {
    if travel <= 0.0 { ret 0.0 }
    var out = travel
    if out > 40.0 { out = 40.0 + (out - 40.0) * 0.5 }
    if out > 120.0 { out = 120.0 }
    ret out
}

fn pull_drag(ctx: *void, g: widget.Gesture) -> err {
    let p = mem.cast[*Pulling](ctx)
    switch g {
    case .DragStart as at:
        if p.has_cell {
            p.cell.turned = false
            p.cell.moved = 0.0
        }
        ret ok
    case .DragMove as d:
        if !p.has_cell { ret ok }
        if p.settle {
            p.cell.moved = damped_pull(d.position.y - d.start.y)
            ret ok
        }
        if p.cell.turned { ret ok }
        if d.position.y - d.start.y > p.threshold {
            p.cell.turned = true
            ret widget.fire_submit(p.refresh)
        }
        ret ok
    case .DragEnd as at:
        if !p.has_cell { ret ok }
        p.cell.turned = false
        let pulled = p.cell.moved
        p.cell.moved = 0.0
        if p.settle && pulled >= p.threshold { ret widget.fire_submit(p.refresh) }
        ret ok
    default:
        ret ok
    }
}

// Pull to refresh: the content in a box `width` by `height` (keyed `key`) that a
// drag down past a third of the height refreshes, once per pull; while
// `refreshing`, an indeterminate progress ring stands over the top of it; a
// Refresh button (keyed `key + 1`) is the same action for a keyboard or a
// pointer. A group in the tree, busy while refreshing.
fn pull_to_refresh(a: *mem.Arena, key: widget.Key, t: *const control.Theme, content: widget.Node, refreshing: bool, refresh: *const widget.Submit, width: f32, height: f32) -> (widget.Node, err) {
    let (pulls, pulls_error) = mem.alloc[Pulling](a, 1usize)
    if pulls_error != ok { ret (zero, TooLarge) }
    let (kept, has_cell) = swipe_cell(t, key)
    pulls[0usize] = Pulling { cell: kept, has_cell: has_cell, threshold: height / 3.0, refresh: *refresh, settle: false }
    var count = 2usize
    if refreshing { count = 3usize }
    let (parts, parts_error) = mem.alloc[widget.Node](a, count)
    if parts_error != ok { ret (zero, TooLarge) }
    var plain = control.button_options()
    plain.variant = .Plain
    let (again, again_error) = control.button(a, key + 1u64, t, "Refresh", refresh, plain)
    if again_error != ok { ret (zero, again_error) }
    parts[0usize] = again
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = content
    var view_style = control.sized_style(width, height)
    view_style.overflow = .Clip
    parts[1usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&pulls[0usize]), invoke: pull_drag }, gestures: 2u8, enabled: true, focusable: false }, view_style, body[0usize..1usize])
    if refreshing {
        var ring_value: f32 = 0.0
        var ring_sweeps = true
        if looks_z84_edge.ring() >= 0.0 {
            ring_value = looks_z84_edge.ring()
            ring_sweeps = false
        }
        // Android: the M3 circular indicator is 40 dp across (a 48 dp container); the other looks keep the control height.
        var ring_size = t.tokens.metrics.control_height
        if t.tokens.profile == .MaterialLike { ring_size = 48.0 }
        let (ring, ring_error) = control.progress_ring(a, key + 2u64, t, "Refreshing", ring_value, ring_sweeps, ring_size)
        if ring_error != ok { ret (zero, ring_error) }
        let (lifted, lifted_error) = mem.alloc[widget.Node](a, 1usize)
        if lifted_error != ok { ret (zero, TooLarge) }
        lifted[0usize] = ring
        parts[2usize] = widget.overlay(key + 3u64, widget.Overlay { anchor: key, placement: .Below, offset: geometry.Point { x: (width - ring_size) * 0.5, y: 0.0 - height }, modal: false, dismiss: zero }, style.defaults(), lifted[0usize..1usize])
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..count])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    if refreshing { sem.states = accessibility.STATE_BUSY }
    ret (widget.semantics(0u64, sem, style.defaults(), column[0usize..1usize]), ok)
}

// A row's horizontal swipe: the cell, how far counts, and whom to tell whether
// the actions are revealed; (D982) settling, the drag moves the row and the
// release opens past `threshold`, closes, runs the leading action past it the
// other way, or runs the outermost action past `full`.
type Revealing = struct { cell: *Swipe, has_cell: bool, threshold: f32, reveal: widget.Change[bool], settle: bool, revealed: bool, full: f32, outer: widget.Submit, has_outer: bool, lead: widget.Submit, has_lead: bool, stop: f32, settling: *SwipeSettle, has_settling: bool }

fn reveal_drag(ctx: *void, g: widget.Gesture) -> err {
    let r = mem.cast[*Revealing](ctx)
    switch g {
    case .DragStart as at:
        if r.has_cell {
            r.cell.turned = false
            r.cell.moved = 0.0
        }
        ret ok
    case .DragMove as d:
        if !r.has_cell { ret ok }
        if r.settle {
            let now_moved = d.position.x - d.start.x
            if r.has_settling { r.settling.step = now_moved - r.cell.moved }
            r.cell.moved = now_moved
            ret ok
        }
        if r.cell.turned { ret ok }
        let moved = d.position.x - d.start.x
        if moved < 0.0 - r.threshold {
            r.cell.turned = true
            ret widget.fire_change[bool](r.reveal, true)
        }
        if moved > r.threshold {
            r.cell.turned = true
            ret widget.fire_change[bool](r.reveal, false)
        }
        ret ok
    case .DragEnd as at:
        if !r.has_cell { ret ok }
        r.cell.turned = false
        let moved = r.cell.moved
        r.cell.moved = 0.0
        if !r.settle { ret ok }
        var step: f32 = 0.0
        var parked = SwipeSettle { step: 0.0, residue: 0.0, since: 0i64 }
        var settling = &parked
        if r.has_settling {
            step = r.settling.step
            settling = r.settling
        }
        settling.step = 0.0
        // (D1377) The row settles from where it was let go: the residue is that
        // place less the rest it is headed for.
        var rest: f32 = 0.0
        if r.revealed { rest = 0.0 - r.stop }
        let let_go = rest + moved
        if r.has_outer && moved < 0.0 - r.full {
            settling.residue = let_go
            settling.since = 0i64
            let ran = widget.fire_submit(r.outer)
            if ran != ok { ret ran }
            ret widget.fire_change[bool](r.reveal, false)
        }
        // (D1377, docs/ux/components/SwipeActions, open threshold) A fling faster
        // than 500 px/s (8 a frame at 60) opens or closes whatever the distance.
        let flung_open = step < -8.0
        let flung_shut = step > 8.0
        if !r.revealed && (moved < 0.0 - r.threshold || (flung_open && moved < 0.0)) {
            settling.residue = let_go + r.stop
            settling.since = 0i64
            ret widget.fire_change[bool](r.reveal, true)
        }
        if r.revealed && (moved > r.threshold || (flung_shut && moved > 0.0)) {
            settling.residue = let_go
            settling.since = 0i64
            ret widget.fire_change[bool](r.reveal, false)
        }
        settling.residue = let_go - rest
        settling.since = 0i64
        if !r.revealed && r.has_lead && moved > 32.0 { ret widget.fire_submit(r.lead) }
        ret ok
    default:
        ret ok
    }
}

// Swipe actions: a row's content (keyed `key`, a drag region) with `labels`'
// actions revealed at its end while `revealed`: a swipe left past a quarter of
// the width reveals, a swipe right hides, once per swipe, through `reveal`; a
// More button (keyed `key + 1`) reveals for a keyboard or a pointer; the actions
// are buttons keyed `key + 2 + index`. A list item in the tree.
fn swipe_actions(a: *mem.Arena, key: widget.Key, t: *const control.Theme, content: widget.Node, labels: []const str, actions: []const widget.Submit, revealed: bool, reveal: widget.Change[bool], width: f32, height: f32) -> (widget.Node, err) {
    if labels.len != actions.len { ret (zero, TooLarge) }
    let (reveals, reveals_error) = mem.alloc[Revealing](a, 1usize)
    if reveals_error != ok { ret (zero, TooLarge) }
    let (kept, has_cell) = swipe_cell(t, key)
    reveals[0usize] = Revealing { cell: kept, has_cell: has_cell, threshold: width * 0.25, reveal: reveal, settle: false, revealed: revealed, full: 0.0, outer: zero, has_outer: false, lead: zero, has_lead: false, stop: 0.0, settling: zero, has_settling: false }
    var count = 2usize
    if revealed { count = 1usize + labels.len }
    let (parts, parts_error) = mem.alloc[widget.Node](a, count)
    if parts_error != ok { ret (zero, TooLarge) }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = content
    var row_style = style.defaults()
    row_style.width = style.Length { Flex: 1.0 }
    row_style.height = style.Length { Px: height }
    row_style.overflow = .Clip
    parts[0usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&reveals[0usize]), invoke: reveal_drag }, gestures: 2u8, enabled: true, focusable: false }, row_style, body[0usize..1usize])
    if revealed {
        let (runs, runs_error) = mem.alloc[SwipeTileRun](a, actions.len)
        if runs_error != ok { ret (zero, TooLarge) }
        let (closed, closed_error) = mem.alloc[widget.Submit](a, actions.len)
        if closed_error != ok { ret (zero, TooLarge) }
        var i = 0usize
        while i < labels.len {
            runs[i] = SwipeTileRun { action: actions[i], reveal: reveal }
            closed[i] = widget.Submit { ctx: ctx_of(&runs[i]), invoke: swipe_tile_run }
            var chosen = control.button_options()
            // Android: Delete is the destructive action, in the error colour (the others stay primary)
            if t.tokens.profile == .MaterialLike && control.same_text(labels[i], "Delete") { chosen.variant = .Danger }
            let (act, act_error) = control.button(a, key + 2u64 + u64(i), t, labels[i], &closed[i], chosen)
            if act_error != ok { ret (zero, act_error) }
            parts[1usize + i] = act
            i += 1usize
        }
    } else {
        let (more_actions, more_error) = mem.alloc[widget.Submit](a, 1usize)
        if more_error != ok { ret (zero, TooLarge) }
        let (opens, opens_error) = mem.alloc[RevealSet](a, 1usize)
        if opens_error != ok { ret (zero, TooLarge) }
        opens[0usize] = RevealSet { value: true, reveal: reveal }
        more_actions[0usize] = widget.Submit { ctx: ctx_of(&opens[0usize]), invoke: reveal_set_fire }
        var plain = control.button_options()
        plain.variant = .Plain
        let (more, more_button_error) = control.button(a, key + 1u64, t, "More", &more_actions[0usize], plain)
        if more_button_error != ok { ret (zero, more_button_error) }
        parts[1usize] = more
    }
    let (row_node, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    var strip = style.defaults()
    strip.width = style.Length { Px: width }
    row_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, strip, parts[0usize..count])
    var sem: widget.Semantics = zero
    sem.role = 11u8
    if revealed { sem.states = accessibility.STATE_EXPANDED }
    ret (widget.semantics(0u64, sem, style.defaults(), row_node[0usize..1usize]), ok)
}


// ------------------------------------------------------ rich tabular data (D845, P3-01)

// A column of a table: its title and its width.
type Column = struct { title: str, width: f32 }

// A table's source: the row count, a row's stable key, and one cell built into
// the arena (the row by index, the column by index).
type TableSource = struct { ctx: *void, count: fn(*void) -> usize, key: fn(*void, usize) -> widget.Key, cell: fn(*void, *mem.Arena, usize, usize, *widget.Node) -> err }

// A column resized: which and to what.
type ColumnResize = struct { column: usize, width: f32 }

// A header's gestures: a tap asks to sort by its column, a drag begins a reorder
// carrying the column (D844), a drop of another's ends one.
type HeaderDrag = struct { runtime: *widget.Runtime, column: usize, sort: widget.Change[usize], reorder: widget.Change[Reorder] }

fn header_gesture(ctx: *void, g: widget.Gesture) -> err {
    let h = mem.cast[*HeaderDrag](ctx)
    switch g {
    case .Tap as at:
        ret widget.fire_change[usize](h.sort, h.column)
    case .DragStart as at:
        ret widget.begin_drag(h.runtime, header_payload_tag() + u64(h.column) + 1u64)
    case .Drop as d:
        // A hidden column dragged out of a field chooser: `from` is CHOOSER_FROM + its index.
        if d.payload > chooser_payload_tag() && d.payload < chooser_payload_tag() + 1073741824u64 {
            // the owner (its grid's key) and the column ride in the payload
            ret widget.fire_change[Reorder](h.reorder, Reorder { from: CHOOSER_FROM + usize(d.payload - chooser_payload_tag() - 1u64), to: h.column })
        }
        // (D1345) Only a header's drag reorders: its payload carries the tag.
        if d.payload <= header_payload_tag() || d.payload > header_payload_tag() + 4096u64 { ret ok }
        let from = usize(d.payload - header_payload_tag() - 1u64)
        if from == h.column { ret ok }
        ret widget.fire_change[Reorder](h.reorder, Reorder { from: from, to: h.column })
    default:
        ret ok
    }
}

// (D1345) A header drag's payload: this tag plus the column plus one, so a
// document tab's drag (its index plus one) neither lifts nor reorders a header.
fn header_payload_tag() -> u64 {
    ret 1099511627776u64
}

// A hidden column dragged out of a field chooser: its payload is this tag plus the column plus one,
// and a drop on a header reports a Reorder whose `from` is CHOOSER_FROM plus the column.
const CHOOSER_FROM: usize = 1000000usize

fn chooser_payload_tag() -> u64 {
    ret 2199023255552u64
}

// The hidden column being dragged out of a chooser, if one is.
fn chooser_dragged(t: *const control.Theme) -> (usize, bool) {
    if mem.address_of(t.runtime) == 0usize { ret (0usize, false) }
    let (payload, has_payload) = widget.dragging(t.runtime)
    if !has_payload || payload <= chooser_payload_tag() || payload >= chooser_payload_tag() + 1073741824u64 { ret (0usize, false) }
    ret (usize(payload - chooser_payload_tag() - 1u64), true)
}

// (D1345) The column whose header is being dragged, if one is.
fn lifted_column(t: *const control.Theme) -> (usize, bool) {
    if mem.address_of(t.runtime) == 0usize { ret (0usize, false) }
    let (payload, has_payload) = widget.dragging(t.runtime)
    // a hidden column dragged out of a chooser lands like a header lifted from past the last column
    if has_payload && payload > chooser_payload_tag() && payload < chooser_payload_tag() + 1073741824u64 { ret (4000usize, true) }
    if !has_payload || payload <= header_payload_tag() || payload > header_payload_tag() + 4096u64 { ret (0usize, false) }
    ret (usize(payload - header_payload_tag() - 1u64), true)
}

// (D1357) While a header is dragged, the column whose header (keyed
// `key + 1 + 2 * index`) the pointer stands over, when it is not the dragged one.
fn landing_column(t: *const control.Theme, key: widget.Key, count: usize) -> (usize, bool) {
    let (lifted, has_lifted) = lifted_column(t)
    if !has_lifted { ret (0usize, false) }
    if mem.address_of(t.runtime) == 0usize { ret (0usize, false) }
    let at = widget.pointer_position(t.runtime)
    let (cell_row, column, rect, has_cell) = widget.cell_rect_at(t.runtime, at)
    if !has_cell || cell_row != 0u32 || column < 1u32 || usize(column) > count { ret (0usize, false) }
    let index = usize(column) - 1usize
    if index == lifted { ret (0usize, false) }
    ret (index, true)
}

// The header cell under the pointer: its column and bounds.
fn header_under_pointer(t: *const control.Theme, count: usize) -> (usize, geometry.Rect, bool) {
    if mem.address_of(t.runtime) == 0usize { ret (0usize, zero, false) }
    let at = widget.pointer_position(t.runtime)
    let (cell_row, column, rect, has_cell) = widget.cell_rect_at(t.runtime, at)
    if !has_cell || cell_row != 0u32 || column < 1u32 || usize(column) > count { ret (0usize, zero, false) }
    ret (usize(column) - 1usize, rect, true)
}

fn header_sort(ctx: *void) -> err {
    let h = mem.cast[*HeaderDrag](ctx)
    ret widget.fire_change[usize](h.sort, h.column)
}

fn header_action(ctx: *void, action: u32) -> err {
    if action == accessibility.ACTION_PRESS { ret header_sort(ctx) }
    ret ok
}

type ReorderKey = struct { value: Reorder, reorder: widget.Change[Reorder] }

fn reorder_key(ctx: *void) -> err {
    let r = mem.cast[*ReorderKey](ctx)
    ret widget.fire_change[Reorder](r.reorder, r.value)
}

type Resizing = struct { runtime: *widget.Runtime, header: widget.Key, column: usize, width: f32, low: f32, resize: widget.Change[ColumnResize] }

fn resize_action(ctx: *void, action: u32) -> err {
    let r = mem.cast[*Resizing](ctx)
    var width = r.width
    if action == accessibility.ACTION_INCREMENT { width += 16.0 } else if action == accessibility.ACTION_DECREMENT {
        width -= 16.0
        if width < r.low { width = r.low }
    } else { ret ok }
    ret widget.fire_change[ColumnResize](r.resize, ColumnResize { column: r.column, width: width })
}

type ResizeKey = struct { value: ColumnResize, resize: widget.Change[ColumnResize] }

fn resize_key(ctx: *void) -> err {
    let r = mem.cast[*ResizeKey](ctx)
    ret widget.fire_change[ColumnResize](r.resize, r.value)
}

fn resize_drag(ctx: *void, g: widget.Gesture) -> err {
    let r = mem.cast[*Resizing](ctx)
    switch g {
    case .DragStart as down:
        // The travel that made the press a drag arrives with the start, not as a
        // move's delta.
        var started = r.width + widget.pointer_position(r.runtime).x - down.x
        if started < r.low { started = r.low }
        r.width = started
        ret widget.fire_change[ColumnResize](r.resize, ColumnResize { column: r.column, width: started })
    case .DragMove as d:
        let (_, has_area) = keyed_bounds_of(r.runtime, r.header)
        if !has_area { ret ok }
        // (D1598) The width moves by the pointer's travel, not to the pointer: the
        // handle takes input 24 across, so where in it the pointer lands must not
        // count. The width is kept as it goes, for the next move before a rebuild.
        var width = r.width + d.delta.x
        if width < r.low { width = r.low }
        r.width = width
        ret widget.fire_change[ColumnResize](r.resize, ColumnResize { column: r.column, width: width })
    case .DoubleTap as at:
        // a double tap on the handle asks for the column's best fit (width -1)
        ret widget.fire_change[ColumnResize](r.resize, ColumnResize { column: r.column, width: -1.0 })
    default:
        ret ok
    }
}

// The header row: a column header a column (keyed `key + 1 + index`), a tap
// reporting the column through `sort` and a drag of one dropped on another
// reporting a `Reorder`; the sorted column marked with its direction; a resize
// handle after each (keyed `key + 64 + index`) whose drag reports the width.
fn header_row(a: *mem.Arena, key: widget.Key, t: *const control.Theme, columns: []const Column, sort_column: usize, descending: bool, sort: widget.Change[usize], reorder: widget.Change[Reorder], resize: widget.Change[ColumnResize]) -> (widget.Node, err) {
    let (made, made_error) = header_cells(a, key, t, columns, sort_column, descending, sort, reorder, resize, header_height(t), cell_padding(t), 0.0, 0u64)
    ret (made, made_error)
}

// A table's header height (D980): 56 on touch, 48 with a pointer, 40 dense.
fn header_height(t: *const control.Theme) -> f32 {
    let d = density_of(t)
    if d == 2usize { ret 56.0 }
    if d == 0usize { ret 40.0 }
    ret 48.0
}

// A table's row height (D980): 48 on touch, 40 with a pointer, 32 dense.
fn table_row_height(t: *const control.Theme) -> f32 {
    let d = density_of(t)
    if d == 2usize { ret 48.0 }
    if d == 0usize { ret 32.0 }
    ret 40.0
}

// A table cell's side padding (D980): 16, 12 dense.
fn cell_padding(t: *const control.Theme) -> f32 {
    if density_of(t) == 0usize { ret 12.0 }
    ret 16.0
}

// v2 (D980, docs/ux/components/HeaderRow): a `surface-container` row `height`
// tall over a 1px `outline-variant` line, `lead` blank on
// `surface-container-low` first (a data grid's row numbers); a header cell a
// column, `pad` in at the sides, its `title-small` title in
// `on-surface-variant` (`on-surface` when sorted) with an 18 `arrow-up` or
// `arrow-down` 4 after it when sorted (a faint one at 50% on hover), under the
// `on-surface` state layer; after each an 8 wide resize handle drawing a 1px
// `outline-variant` line inset 12 top and bottom (8 when `height` is 40), a
// full-height 3px `primary` bar while hovered or dragged.
// (D1246) A selectable table's select-all checkbox stands before these cells.
// (D1328) A numeric column's title stands at the end, its sort arrow before it.
// (D1340) A filtered column's header carries the filter mark.
// (D1341) `TableOptions.groups` adds the grouped tier (`header_groups`).
// (D1345) A dragged header lifts.
// (D1357) A landing line stands where the dragged header would land.
// (D1478) A ghost of the lifted header follows the pointer (an overlay keyed
// `key + 1048600`), the landing line repeated over it (`key + 1048601`).
// (D1484) Landing before the first column, the line stands at its start.
fn header_cells(a: *mem.Arena, key: widget.Key, t: *const control.Theme, columns: []const Column, sort_column: usize, descending: bool, sort: widget.Change[usize], reorder: widget.Change[Reorder], resize: widget.Change[ColumnResize], height: f32, pad: f32, lead: f32, below: widget.Key) -> (widget.Node, err) {
    var plain: []const bool = zero
    var no_funnels: []const widget.Submit = zero
    let (made, made_error) = header_cells_numeric(a, key, t, columns, sort_column, descending, sort, reorder, resize, height, pad, lead, below, plain, plain, zero_look(), no_funnels, 0u64)
    ret (made, made_error)
}

// (D1340) A filtered column's header shows the 18 `filter` mark 4 after its title
// (and arrow) and says "filtered" as its hint.
fn header_cells_numeric(a: *mem.Arena, key: widget.Key, t: *const control.Theme, columns: []const Column, sort_column: usize, descending: bool, sort: widget.Change[usize], reorder: widget.Change[Reorder], resize: widget.Change[ColumnResize], height: f32, pad: f32, lead: f32, below: widget.Key, numeric: []const bool, filtered: []const bool, look: TableLook, funnels: []const widget.Submit, funnel_key: widget.Key) -> (widget.Node, err) {
    let (cells, cells_error) = mem.alloc[widget.Node](a, 2usize * columns.len + 1usize)
    if cells_error != ok { ret (zero, TooLarge) }
    let (drags, drags_error) = mem.alloc[HeaderDrag](a, columns.len)
    if drags_error != ok { ret (zero, TooLarge) }
    let (resizes, resizes_error) = mem.alloc[Resizing](a, columns.len)
    if resizes_error != ok { ret (zero, TooLarge) }
    let (resize_keys, resize_keys_error) = mem.alloc[ResizeKey](a, 2usize * columns.len)
    if resize_keys_error != ok { ret (zero, TooLarge) }
    let (reorder_keys, reorder_keys_error) = mem.alloc[ReorderKey](a, 2usize * columns.len)
    if reorder_keys_error != ok { ret (zero, TooLarge) }
    let (moves, moves_error) = mem.alloc[control.FocusTo](a, 8usize * columns.len)
    if moves_error != ok { ret (zero, TooLarge) }
    let (header_keys, header_keys_error) = mem.alloc[widget.Shortcut](a, 8usize * columns.len)
    if header_keys_error != ok { ret (zero, TooLarge) }
    let grip: f32 = 8.0
    // round 43: the 1:1 capture's header has no rule under it, so its `height` is all content (see `crisp_head` below)
    let crisp_head = look.on && look.crisp && t.tokens.profile == .Windows && !style.windows_dark_on() && !look.dialog_lines
    var inner = height - t.tokens.sizes.divider
    if crisp_head { inner = height }
    let inset = control.if_else(height <= 40.0, 8.0, 12.0)
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let strong = style.color(t.tokens, .OnSurface)
    var n = 0usize
    if lead > 0.0 {
        var corner = control.sized_style(lead, inner)
        corner.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
        cells[n] = widget.box(0u64, corner, zero)
        n += 1usize
    }
    // (D1357) Which header is dragged and where it would land.
    let (lifted_at, lifted_present) = lifted_column(t)
    // another grid's chooser drag is not this grid's: only the owner draws its arrows and name
    let from_chooser = lifted_present && lifted_at == 4000usize && look.drag_label.len != 0usize
    var has_lifted_column = lifted_present
    if lifted_present && lifted_at == 4000usize && !from_chooser { has_lifted_column = false }
    let (landing, has_landing) = landing_column(t, key, columns.len)
    var landing_grip: widget.Key = 0u64
    var hot_at = 0usize
    var hot_has = false
    var hot_pressed = false
    var i = 0usize
    while i < columns.len {
        let header_key = key + 1u64 + 2u64 * u64(i)
        drags[i] = HeaderDrag { runtime: t.runtime, column: i, sort: sort, reorder: reorder }
        resizes[i] = Resizing { runtime: t.runtime, header: header_key, column: i, width: columns[i].width, low: 2.0 * t.tokens.spacing.lg, resize: resize }
        var state = control.control_state(t, header_key, true, false)
        // round 12: the chip of the grouped column pressed in the group box presses its header too
        if look.head_press == i + 1usize { state.pressed = true }
        if look.on && look.soft_lines && t.tokens.profile == .Windows && !look.dialog_lines && (state.hovered || state.pressed) {
            hot_at = i
            hot_has = true
            hot_pressed = state.pressed
        }
        var also_mark = 0u8
        if look.on && i < look.also_sorted.len { also_mark = look.also_sorted[i] }
        let sorted = i == sort_column || also_mark != 0u8
        var column_descending = descending
        if i != sort_column && also_mark != 0u8 { column_descending = also_mark == 2u8 }
        var caption = control.text_options()
        caption.role = .TitleSmall
        caption.wrap = .None
        caption.ellipsis = "…"
        caption.max_lines = 1u32
        var ink = muted
        if sorted { ink = strong }
        if t.tokens.profile == .CupertinoLike && !look.on {
            // NSTableHeaderView: 11 pt in the secondary label colour (the label colour once sorted).
            caption.role = .BodySmall
            caption.size = 11.0
            caption.weight = 400u32
            ink = style.color(t.tokens, .TextMuted)
            if sorted { ink = style.color(t.tokens, .Text) }
        }
        if look.on {
            caption.size = look.text_size
            // v3 does not grow the header captions with the grid font size
            if look.head_text > 0.0 { caption.size = look.head_text }
            caption.weight = 400u32
            ink = strong
        }
        let (title_node, title_node_error) = control.colored_text(a, 0u64, columns[i].title, t, caption, ink)
        if title_node_error != ok { ret (zero, title_node_error) }
        let (body, body_error) = mem.alloc[widget.Node](a, 3usize)
        if body_error != ok { ret (zero, TooLarge) }
        body[0usize] = title_node
        var glyph_header = false
        var fav_hot = false
        // a picture column (2) has no side padding; a star column (1) shows the star as its title
        // round 15: a dialog grid's picture column (the Sort dialog's Sort Order) keeps its left aligned title
        if look.on && !look.dialog_lines && !look.dialog_grid && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, i) == 2u8 { glyph_header = true }
        if look.on && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, i) == 1u8 {
            glyph_header = true
            // a column marked with the favourite star shows the application's picture in place of a title
            var star_side = 0usize
            while star_side * star_side < look.star.len { star_side += 1usize }
            let (star, star_error) = wintile.tile_node(a, star_side, star_side, look.star)
            if star_error != ok { ret (zero, star_error) }
            // looks4-e: the live capture's faint star, 2 px below the top of the header row
            body[0usize] = widget.padded(0u64, 0.0, 3.0, 0.0, 0.0, style.defaults(), one_node(a, star))
            if crisp_head && state.hovered && !state.pressed && t.tokens.profile == .Windows && !style.windows_dark_on() {
                // round 86: the hot Favorite header of the 1:1 capture (star and filter button on the hot fill), as it is
                let (hot_fav, hot_fav_error) = looks_x86.fav_hot(a, look.star)
                if hot_fav_error != ok { ret (zero, hot_fav_error) }
                body[0usize] = hot_fav
                fav_hot = true
            }
        }
        if look.on && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, i) == 3u8 {
            glyph_header = true
            // the customization glyph of the row indicator: five lines of dots and bars, drawn by the library, one pixel higher than the centred cell puts it
            let (list_node, list_error) = looks_x86.list_glyph(a)
            if list_error != ok { ret (zero, list_error) }
            body[0usize] = widget.padded(0u64, 0.0, 0.0, 0.0, 2.0, style.defaults(), one_node(a, list_node))
        }
        var b = 1usize
        // round 15: the Options Shortcuts grid's hot header shows no filter button (live hover grabs)
        var hot_glyph = state.hovered
        if look.on && look.top_edge_on && t.tokens.profile == .Windows { hot_glyph = false }
        if fav_hot { hot_glyph = false }
        if look.crisp && look.dialog_grid && t.tokens.profile == .Windows { hot_glyph = false }
        if sorted || hot_glyph {
            if !sorted { ink = control.with_alpha(muted, 0.5) }
            let (arrow, arrow_error) = control.icon_square(a, ink, .ArrowUp, t.tokens.sizes.icon_sm)
            if arrow_error != ok { ret (zero, arrow_error) }
            var cup_chevron: widget.Node = zero
            var has_cup_chevron = false
            if t.tokens.profile == .CupertinoLike && !look.on {
                // The sort chevron: up for ascending, down for descending, 9 wide, in the header's ink.
                var kind = 4u32
                if sorted && column_descending { kind = 3u32 }
                let (chev, chev_error) = control.cup_mark(a, kind, ink, ink, 1.4, 0.0, 9.0, 9.0)
                if chev_error != ok { ret (zero, chev_error) }
                cup_chevron = chev
                has_cup_chevron = true
            }
            // (D1436, docs/ux/components/HeaderRow, motion) The arrow flips by
            // turning half a turn over `duration-short-3` on `ease-standard` (kept
            // on the header, slot `header_key + 1048595`); reduced motion flips
            // at once.
            var down_goal: f32 = 0.0
            if sorted && column_descending { down_goal = 1.0 }
            let flipped = control.eased_on(t, header_key, header_key + 1048595u64, down_goal, false, t.tokens.durations.short3)
            let (turning, turning_error) = mem.alloc[widget.Node](a, 1usize)
            if turning_error != ok { ret (zero, TooLarge) }
            turning[0usize] = arrow
            body[1usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 3.1415927 * flipped, skew: 0.0, offset: zero }, control.sized_style(t.tokens.sizes.icon_sm, t.tokens.sizes.icon_sm), turning[0usize..1usize])
            if has_cup_chevron { body[1usize] = cup_chevron }
            b = 2usize
            if look.on {
                // v3 marks the sort with DevExpress's triangle (up ascending, down descending)
                var tri: widget.Node = zero
                var tri_error: err = ok
                if sorted {
                    let (sort_mark, sort_mark_error) = gl.sort_arrow(a, !column_descending, gl.rgb(0xA0A0A0u32))
                    tri = sort_mark
                    tri_error = sort_mark_error
                } else {
                    // a hot header that is not the sort shows its filter button (captured pressed)
                    let (filter_node, filter_error) = gl.filter_button(a, 11.0, 11.0, gl.rgb(0xBCDCF4u32), gl.rgb(0x808080u32), 7.0, 1.0, 1.0)
                    tri = filter_node
                    tri_error = filter_error
                }
                if tri_error != ok { ret (zero, tri_error) }
                body[1usize] = tri
            }
        }
        // round 12: the marked picture column's header is the capture's own bitmap
        if sorted && look.on && look.soft_lines && t.tokens.profile == .Windows && !look.dialog_lines && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, i) == 2u8 {
            let (picture_node, picture_error) = looks_x86.pic_head(a, 21.0, 1.0)
            if picture_error != ok { ret (zero, picture_error) }
            body[0usize] = picture_node
            if crisp_head {
                let (head_node, head_error) = looks_x86.pic_head(a, 19.0, 0.0)
                if head_error != ok { ret (zero, head_error) }
                body[0usize] = head_node
            }
            b = 1usize
        }
        var line_style = style.defaults()
        line_style.height = style.Length { Flex: 1.0 }
        let (content, content_error) = mem.alloc[widget.Node](a, 1usize)
        if content_error != ok { ret (zero, TooLarge) }
        let column_filtered = numeric_column(filtered, i)
        // a column with a funnel action shows the mark as a button, dim until the column is filtered
        let has_funnel = i < funnels.len && mem.address_of(funnels[i].ctx) != 0usize
        if column_filtered || has_funnel {
            var mark_ink = muted
            if column_filtered && has_funnel { mark_ink = style.color(t.tokens, .Primary) }
            let (funnel, funnel_error) = control.icon_square(a, mark_ink, .Filter, t.tokens.sizes.icon_sm)
            if funnel_error != ok { ret (zero, funnel_error) }
            body[b] = funnel
            if has_funnel {
                let (funnel_held, funnel_held_error) = mem.alloc[widget.Node](a, 1usize)
                if funnel_held_error != ok { ret (zero, TooLarge) }
                funnel_held[0usize] = funnel
                body[b] = widget.region(funnel_key + u64(i), widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&funnels[i]), invoke: control.press_tap }, gestures: 1u8 | 4u8, enabled: true, focusable: true }, style.defaults(), funnel_held[0usize..1usize])
            }
            b += 1usize
        }
        var line_main: ui_layout.MainAlign = .Start
        if look.on && !numeric_column(numeric, i) {
            // the sort triangle stands at the cell's right edge
            line_main = .SpaceBetween
            line_style.width = style.Length { Percent: 100.0 }
            if glyph_header || numeric_column(look.center_head, i) { line_main = .Center }
        }
        if numeric_column(numeric, i) {
            // (D1328) At the end, the arrow before the title.
            line_main = .End
            line_style.width = style.Length { Flex: 1.0 }
            if b == 2usize {
                let arrow_first = body[1usize]
                body[1usize] = body[0usize]
                body[0usize] = arrow_first
            }
        }
        // round 12: the Windows grid's header glyphs stand at fixed places from the column's right edge (live hover, pressed and sorted
        // headers): the filter button 14 from it (hot, or pressed unsorted), the sort triangle there or 24 from it with the filter beside;
        // a centred caption is centred before the 23 px they reserve once there is a glyph
        let win_glyphs = look.on && look.soft_lines && t.tokens.profile == .Windows && !look.dialog_lines && !glyph_header && !numeric_column(numeric, i)
        var win_hot = state.hovered || state.pressed
        // round 15: the Shortcuts grid's hot header has no filter button
        if look.top_edge_on { win_hot = false }
        // a filtered column keeps its filter button shown, as v3 does
        if column_filtered && look.crisp && !look.dialog_lines { win_hot = true }
        if look.crisp && look.dialog_grid { win_hot = false }
        // round 43: a centred caption of the 1:1 grid is placed from the left (see the padding below), not centred by the flex
        let crisp_text = control.choices_hinted_width(columns[i].title)
        let crisp_centred = crisp_head && numeric_column(look.center_head, i) && !glyph_header && !(win_glyphs && (sorted || win_hot)) && crisp_text > 0.0
        if win_glyphs {
            if b == 2usize { b = 1usize }
            if (sorted || win_hot) && numeric_column(look.center_head, i) {
                line_main = .Center
                line_style.width = style.Length { Px: columns[i].width - 23.0 }
                // round 46: the 1:1 capture's hot caption stands two pixels further right
                if look.hot_crisp || (crisp_head && state.hovered && !sorted && !state.pressed) { line_style.width = style.Length { Px: columns[i].width - 19.0 } }
                // round 87: a hot sorted caption of the 1:1 capture stands from the left (the group box sheets), not centred
                if crisp_head && sorted && state.hovered && !state.pressed { line_main = .Start }
            } else if crisp_centred {
                line_main = .Start
            } else if numeric_column(look.center_head, i) {
                line_main = .Center
                line_style.width = style.Length { Percent: 100.0 }
            } else {
                line_main = .Start
            }
        }
        content[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: line_main, cross: .Center, gap: 4.0 }, line_style, body[0usize..b])
        if win_glyphs && (sorted || win_hot) {
            let (layers, layers_error) = mem.alloc[widget.Node](a, 3usize)
            if layers_error != ok { ret (zero, TooLarge) }
            var layer_n = 1usize
            layers[0usize] = content[0usize]
            var filter_shown = false
            if state.hovered && !state.pressed { filter_shown = true }
            if state.pressed && !sorted { filter_shown = true }
            if column_filtered && look.crisp { filter_shown = true }
            var tri_at: f32 = columns[i].width - 15.0
            if filter_shown && sorted { tri_at = columns[i].width - 25.0 }
            if sorted {
                var tri_top: f32 = 4.0
                if crisp_head { tri_top = 5.0 }
                let (tri_node, tri_error) = gl.sort_arrow(a, !column_descending, gl.rgb(0xA0A0A0u32))
                if tri_error != ok { ret (zero, tri_error) }
                var tri_dx: f32 = 0.0
                if crisp_head && filter_shown { tri_dx = 0.0 - 2.0 }
                layers[layer_n] = widget.positioned(0u64, tri_at - pad + tri_dx, tri_top, style.defaults(), one_node(a, tri_node))
                layer_n += 1usize
            }
            if filter_shown {
                var filter_fill = gl.rgb(0xD9EBF9u32)
                var filter_shade: f32 = 0.262
                if state.pressed {
                    filter_fill = gl.rgb(0xBCDCF4u32)
                    filter_shade = 0.23
                }
                var filter_top: f32 = 0.0
                var filter_left: f32 = 1.0
                if look.dialog_lines && state.pressed { filter_top = 0.0 - 1.0 }
                var filter_flat = look.hot_crisp && !state.pressed
                var filter_node: widget.Node = zero
                var filter_error: err = ok
                if crisp_head && !look.hot_crisp {
                    // round 87: the 1:1 capture's filter button, 10 x 10, hot or pressed
                    filter_flat = true
                    filter_top = 1.0
                    filter_left = 0.0 - 1.0
                    if !sorted { filter_left = 1.0 }
                } else if filter_flat {
                    filter_top = filter_top + 1.0
                    filter_left = 2.0
                }
                if filter_flat {
                    let (flat_node, flat_error) = gl.flat_filter_button(a, 10.0, 10.0, filter_fill, filter_shade, gl.rgb(0xA0A0A0u32), 7.0, 1.0, 1.0)
                    filter_node = flat_node
                    filter_error = flat_error
                } else {
                    let (themed_node, themed_error) = gl.filter_button(a, 11.0, 11.0, filter_fill, gl.rgb(0x808080u32), 7.0, 1.0, 1.0)
                    filter_node = themed_node
                    filter_error = themed_error
                }
                if filter_error != ok { ret (zero, filter_error) }
                layers[layer_n] = widget.positioned(0u64, columns[i].width - 15.0 - pad + filter_left, filter_top, style.defaults(), one_node(a, filter_node))
                layer_n += 1usize
            }
            var layer_style = style.defaults()
            layer_style.width = style.Length { Percent: 100.0 }
            layer_style.height = style.Length { Percent: 100.0 }
            content[0usize] = widget.stack(0u64, layer_style, layers[0usize..layer_n])
        }
        // A tap sorts; a drag begins a reorder; a drop on it ends one.
        // the row indicator's header is a button: no handle, the cell takes the whole column
        var grip_here = grip
        // round 12: the Windows grid's header fills its whole column up to the two-pixel line (hot and pressed colours reach it)
        if look.on && look.soft_lines && t.tokens.profile == .Windows { grip_here = 2.0 }
        // round 43: the 1:1 capture's header column line is one pixel, the cell fills the rest of its column
        if crisp_head { grip_here = 1.0 }
        if look.on && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, i) == 3u8 {
            grip_here = 0.0
            // looks4-e: the indicator's header still ends in the two-pixel line
            if look.soft_lines { grip_here = 2.0 }
            if crisp_head { grip_here = 1.0 }
        }
        var head_style = control.sized_style(control.max_zero(columns[i].width - grip_here), inner)
        head_style.background = paint.Brush { Solid: control.with_alpha(strong, control.state_opacity(t, state)) }
        if t.tokens.profile == .CupertinoLike && !look.on {
            var head_face = style.cup_alpha(style.color(t.tokens, .Text), 0.0)
            if state.hovered { head_face = style.cup_fill(t.tokens, 0.7) }
            if state.pressed { head_face = style.cup_fill(t.tokens, 1.4) }
            head_style.background = paint.Brush { Solid: head_face }
        }
        if look.on {
            var head_fill = look.header
            if state.hovered { head_fill = look.header_hover }
            // looks4-e: a pressed header is #BCDCF4 (live capture, states/grid-header-pressed-main)
            if state.pressed && look.soft_lines { head_fill = dk(t, 0xBCDCF4u32) }
            // (round 10) the native Windows 11 dark list view's pressed header is #838383 (ref/windows-native/dark/listview-header-pressed)
            if state.pressed && look.soft_lines && style.windark_active() { head_fill = style.hex_raw(0x838383u32) }
            head_style.background = paint.Brush { Solid: head_fill }
        }
        // (D1345) The dragged header lifts: `surface-container-highest` at elevation 4.
        let (lifted, has_lifted) = lifted_column(t)
        if has_lifted && lifted == i {
            head_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHighest) }
            head_style.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 4.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[4usize]) }
            // v3: the dragged header stays in place, pressed, in light blue
            if look.on {
                head_style.background = paint.Brush { Solid: paint.rgba(0.737, 0.863, 0.957, 1.0) }
                head_style.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 0.0 }, color: paint.rgba(0.0, 0.0, 0.0, 0.0) }
            }
        }
        var sides = style.Length { Px: pad }
        if t.tokens.profile == .CupertinoLike && !look.on && b == 2usize {
            // a sorted header too narrow for caption, gap and chevron gives up side padding (down to 2) before the two overlap
            let (said, fit, said_base, said_error) = control.run_metrics_faced(a, t, caption, columns[i].title)
            if said_error != ok { ret (zero, said_error) }
            var shown = said
            if fit > shown { shown = fit }
            let need = shown + 4.0 + 9.0
            let avail = columns[i].width - grip_here
            if need + 2.0 * pad > avail {
                var room = (avail - need) / 2.0
                if room < 2.0 { room = 2.0 }
                sides = style.Length { Px: room }
            }
        }
        let flat = style.Length { Px: 0.0 }
        head_style.padding = style.EdgeLengths { left: sides, top: flat, right: sides, bottom: flat }
        // looks4-e: the live capture's header captions stand a pixel lower
        if look.on && look.soft_lines && !look.dialog_lines { head_style.padding = style.EdgeLengths { left: sides, top: style.Length { Px: 2.0 }, right: sides, bottom: flat } }
        // a hot or sorted header's caption sits in a stack, whose first line the padding moves by the whole; a plain one is centred, which
        // takes half: the capture has them on one line, one pixel above the centre
        if crisp_head {
            // the capture's captions start 3 in (pad and the line's pixel); a centred one, in Tahoma's GDI advances, floor((column - 2 - width) / 2) in
            var crisp_left = style.Length { Px: pad + 1.0 }
            // (a tree's header has no filter glyphs: its flex centres the caption itself)
            if crisp_centred && win_glyphs { crisp_left = style.Length { Px: f32(i64(columns[i].width - 2.0 - crisp_text) / 2i64) + 1.0 } }
            if win_glyphs && (sorted || win_hot) {
                var hot_top: f32 = 2.0
                if look.hot_crisp { hot_top = 1.0 }
                // round 87: a pressed sorted header's caption stands one pixel right and down (the 1:1 capture, group box sheets)
                if sorted && state.hovered && !state.pressed && numeric_column(look.center_head, i) { crisp_left = style.Length { Px: pad + 3.0 } }
                if state.pressed {
                    crisp_left = style.Length { Px: pad + 2.0 }
                    hot_top += 1.0
                }
                head_style.padding = style.EdgeLengths { left: crisp_left, top: style.Length { Px: hot_top }, right: sides, bottom: flat }
            } else {
                // round 44: the capture's caption stands six rows below the header's top in the 22 and the 19 pixel headers alike
                var crisp_down: f32 = 2.0
                if height < 20.0 { crisp_down = 0.0 }
                head_style.padding = style.EdgeLengths { left: crisp_left, top: flat, right: sides, bottom: style.Length { Px: crisp_down } }
            }
        }
        if look.on && look.dialog_lines { head_style.padding = style.EdgeLengths { left: sides, top: flat, right: sides, bottom: style.Length { Px: 2.0 } } }
        if glyph_header { head_style.padding = style.EdgeLengths { left: flat, top: flat, right: flat, bottom: flat } }
        head_style.overflow = .Clip
        let (tapped, tapped_error) = mem.alloc[widget.Node](a, 1usize)
        if tapped_error != ok { ret (zero, TooLarge) }
        control.focus_look(t)
        tapped[0usize] = widget.region(header_key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&drags[i]), invoke: header_gesture }, gestures: 1u8 | 2u8 | 4u8 | 8u8, enabled: true, focusable: true }, head_style, content[0usize..1usize])
        let sort_action = widget.Submit { ctx: ctx_of(&drags[i]), invoke: header_sort }
        var previous = i
        if previous > 0usize { previous -= 1usize }
        var next = i
        if next + 1usize < columns.len { next += 1usize }
        let shortcut = 8usize * i
        bind_move(moves, header_keys, shortcut, t.runtime, key + 1u64 + 2u64 * u64(previous), 37u32)
        bind_move(moves, header_keys, shortcut + 1usize, t.runtime, key + 1u64 + 2u64 * u64(next), 39u32)
        var bound = shortcut + 2usize
        if below != 0u64 {
            bind_move(moves, header_keys, bound, t.runtime, below, 40u32)
            bound += 1usize
        }
        header_keys[bound] = widget.Shortcut { key: 32u32, modifiers: zero, action: sort_action }
        bound += 1usize
        var narrower = columns[i].width - 16.0
        if narrower < resizes[i].low { narrower = resizes[i].low }
        let resize_at = 2usize * i
        resize_keys[resize_at] = ResizeKey { value: ColumnResize { column: i, width: narrower }, resize: resize }
        resize_keys[resize_at + 1usize] = ResizeKey { value: ColumnResize { column: i, width: columns[i].width + 16.0 }, resize: resize }
        var alt: input.Modifiers = zero
        alt.alt = true
        header_keys[bound] = widget.Shortcut { key: 37u32, modifiers: alt, action: widget.Submit { ctx: ctx_of(&resize_keys[resize_at]), invoke: resize_key } }
        header_keys[bound + 1usize] = widget.Shortcut { key: 39u32, modifiers: alt, action: widget.Submit { ctx: ctx_of(&resize_keys[resize_at + 1usize]), invoke: resize_key } }
        bound += 2usize
        var move_modifiers: input.Modifiers = zero
        move_modifiers.control = true
        move_modifiers.shift = true
        let reorder_at = 2usize * i
        if i > 0usize {
            reorder_keys[reorder_at] = ReorderKey { value: Reorder { from: i, to: i - 1usize }, reorder: reorder }
            header_keys[bound] = widget.Shortcut { key: 37u32, modifiers: move_modifiers, action: widget.Submit { ctx: ctx_of(&reorder_keys[reorder_at]), invoke: reorder_key } }
            bound += 1usize
        }
        if i + 1usize < columns.len {
            reorder_keys[reorder_at + 1usize] = ReorderKey { value: Reorder { from: i, to: i + 1usize }, reorder: reorder }
            header_keys[bound] = widget.Shortcut { key: 39u32, modifiers: move_modifiers, action: widget.Submit { ctx: ctx_of(&reorder_keys[reorder_at + 1usize]), invoke: reorder_key } }
            bound += 1usize
        }
        let (keyboard, keyboard_error) = mem.alloc[widget.Node](a, 1usize)
        if keyboard_error != ok { ret (zero, TooLarge) }
        keyboard[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: header_keys[shortcut..bound], default_action: sort_action, cancel_action: zero, keys: zero }, style.defaults(), tapped[0usize..1usize])
        var sem: widget.Semantics = zero
        sem.role = 32u8
        sem.label = columns[i].title
        if column_filtered { sem.hint = "filtered" }
        sem.column = u32(i + 1usize)
        sem.column_count = u32(columns.len)
        sem.actions = accessibility.ACTION_PRESS
        sem.on_action = widget.Change[u32] { ctx: ctx_of(&drags[i]), invoke: header_action }
        if sorted {
            sem.states = accessibility.STATE_SELECTED
            sem.sort = 1u8
            if descending { sem.sort = 2u8 }
        }
        cells[n] = widget.semantics(0u64, sem, style.defaults(), keyboard[0usize..1usize])
        n += 1usize
        // The resize handle: a 1px line, or the 3px `primary` bar while hovered
        // or dragged.
        let grip_key = key + 2u64 + 2u64 * u64(i)
        let grip_state = control.control_state(t, grip_key, true, false)
        let active = grip_state.hovered || grip_state.pressed
        // (D1357, docs/ux/components/HeaderRow, reorder) The landing line: the
        // handle on the side the dragged header would land, a full-height 2px
        // `primary` line -- after the column under the pointer when moving right,
        // before it when moving left.
        var lands_here = false
        if has_landing && has_lifted_column {
            lands_here = (landing > lifted_at && i == landing) || (landing < lifted_at && landing > 0usize && i + 1usize == landing)
        }
        var mark = control.sized_style(1.0, control.max_zero(inner - 2.0 * inset))
        mark.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
        mark.margin = style.EdgeLengths { left: style.Length { Px: 3.0 }, top: style.Length { Px: inset }, right: flat, bottom: flat }
        if look.on {
            // a full-height 1 px column line in the look's colour
            mark = control.sized_style(1.0, inner)
            mark.background = paint.Brush { Solid: look.line }
            mark.margin = style.EdgeLengths { left: style.Length { Px: 7.0 }, top: flat, right: flat, bottom: flat }
            if look.soft_lines && !crisp_head { mark.margin = style.EdgeLengths { left: style.Length { Px: grip_here - 2.0 }, top: flat, right: flat, bottom: flat } }
            if crisp_head { mark.margin = style.EdgeLengths { left: flat, top: flat, right: flat, bottom: flat } }
            // looks13-r2: the tree list's last column has no line at its right edge (live capture)
            if look.tree_dots && i + 1usize == columns.len { mark.background = paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 0.0) } }
        }
        if active && !(look.on && has_lifted_column) {
            mark = control.sized_style(3.0, inner)
            mark.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
            mark.margin = style.EdgeLengths { left: style.Length { Px: 2.0 }, top: flat, right: flat, bottom: flat }
        }
        if lands_here {
            landing_grip = grip_key
        }
        if lands_here && !look.on {
            mark = control.sized_style(2.0, inner)
            mark.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
            mark.margin = style.EdgeLengths { left: style.Length { Px: 3.0 }, top: flat, right: flat, bottom: flat }
        }
        let (drawn, drawn_error) = mem.alloc[widget.Node](a, 1usize)
        if drawn_error != ok { ret (zero, TooLarge) }
        drawn[0usize] = widget.box(0u64, mark, zero)
        if look.on && look.soft_lines && !active && !lands_here {
            // looks4-e: the header's column line is two pixels wide (#EBEBEB, #F8F8F8), as the grid's
            var first_line = control.sized_style(1.0, inner)
            first_line.background = paint.Brush { Solid: dk(t, 0xEAEAEAu32) }
            if look.dialog_lines { first_line.background = paint.Brush { Solid: dk(t, 0xFFFFFFu32) } }
            var second_line = control.sized_style(1.0, inner)
            second_line.background = paint.Brush { Solid: dk(t, 0xFAFAFAu32) }
            // round 43: one #E5E5E5 pixel (the hot or pressed header's own colour runs through it), nothing beside it
            if crisp_head {
                first_line.background = paint.Brush { Solid: gl.rgb(0xE5E5E5u32) }
                second_line = control.sized_style(0.0, inner)
                if state.hovered { first_line.background = paint.Brush { Solid: look.header_hover } }
                if state.pressed { first_line.background = paint.Brush { Solid: gl.rgb(0xBCDCF4u32) } }
                // round 46: the dialog grids' last header runs on into the bar with no line
                if look.dialog_grid && i + 1usize == columns.len && !state.hovered && !state.pressed { first_line.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) } }
            }
            // round 15: a dialog grid's header line (live Sort dialog): #E5E5E5 after a white pixel, none at the last column, and the hot
            // or pressed header's colour runs through both
            if look.dialog_lines && t.tokens.profile == .Windows {
                second_line.background = paint.Brush { Solid: dk(t, 0xE5E5E5u32) }
                if i + 1usize == columns.len { second_line.background = paint.Brush { Solid: dk(t, 0xFFFFFFu32) } }
                if state.hovered || state.pressed {
                    var dialog_hot = look.header_hover
                    if state.pressed { dialog_hot = gl.rgb(0xBCDCF4u32) }
                    first_line.background = paint.Brush { Solid: dialog_hot }
                    second_line.background = paint.Brush { Solid: dialog_hot }
                }
            }
            // looks9-w1: the live header's two line pixels drift together along the row (#E8 #FC at the first line to #F1 #F3 at x = 563)
            if look.soft_a0 > 0.0 && !look.dialog_lines && !crisp_head && t.tokens.profile == .Windows {
                var line_sum: f32 = 0.0
                var upto = 0usize
                while upto <= i {
                    line_sum += columns[upto].width
                    upto += 1usize
                }
                var drift = (line_sum - 12.0) * 0.01633
                // looks33: the Shortcuts list's header lines run from #E9 at x = 22 to #F0 at x = 347 (live capture)
                if look.top_edge_on { drift = 1.0 + (line_sum - 22.0) * 0.0212 }
                if drift < 0.0 { drift = 0.0 }
                first_line.background = paint.Brush { Solid: dk(t, 0xE8E8E8u32 + u32(drift + 0.5) * 65793u32) }
                second_line.background = paint.Brush { Solid: dk(t, 0xFCFCFCu32 - u32(drift + 0.5) * 65793u32) }
                // round 13: the indicator column's line is #EAEAEA over #FAFAFA (live main window)
                if i == 0usize && look.top_fit {
                    first_line.background = paint.Brush { Solid: dk(t, 0xEAEAEAu32) }
                    second_line.background = paint.Brush { Solid: dk(t, 0xFAFAFAu32) }
                }
            }
            // round 12: a hot or pressed header's own column takes the hot colour over its first line pixel and a faint tint on its second;
            // the column after it has its previous neighbour's second pixel blended with the hot colour (live hover and pressed grabs)
            if t.tokens.profile == .Windows && !look.dialog_lines {
                var next_hot = false
                var next_pressed = false
                if i + 1usize < columns.len {
                    let next_state = control.control_state(t, key + 1u64 + 2u64 * u64(i + 1usize), true, false)
                    next_hot = next_state.hovered || next_state.pressed
                    next_pressed = next_state.pressed
                    if look.head_press == i + 2usize {
                        next_hot = true
                        next_pressed = true
                    }
                }
                if state.hovered || state.pressed {
                    var hot_color = look.header_hover
                    var tint = gl.rgb(0xF5FAFDu32)
                    if state.pressed {
                        hot_color = gl.rgb(0xBCDCF4u32)
                        tint = gl.rgb(0xEFF6FCu32)
                    }
                    first_line.background = paint.Brush { Solid: hot_color }
                    second_line.background = paint.Brush { Solid: tint }
                } else if next_hot {
                    var blend = gl.rgb(0xDBEAF6u32)
                    if next_pressed { blend = gl.rgb(0xC0DDF4u32) }
                    second_line.background = paint.Brush { Solid: blend }
                }
            }
            let (two_lines, two_lines_error) = mem.alloc[widget.Node](a, 2usize)
            if two_lines_error != ok { ret (zero, TooLarge) }
            two_lines[0usize] = widget.box(0u64, first_line, zero)
            two_lines[1usize] = widget.box(0u64, second_line, zero)
            var pair_style = style.defaults()
            pair_style.margin = mark.margin
            drawn[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, pair_style, two_lines[0usize..2usize])
        }
        let (grip_node, grip_node_error) = mem.alloc[widget.Node](a, 1usize)
        if grip_node_error != ok { ret (zero, TooLarge) }
        // (D1598) The handle stands `grip` (8) in the header but takes input 24
        // across, WCAG 2.5.8's minimum: its outermost node (the hit test looks only
        // inside a node's own bounds) reaches 16 back over its column's header,
        // which is placed before it and so yields; the region fills it, the marks
        // where they were.
        // (the row indicator's header is a button of its own: its grip keeps no reach over it)
        var reach: f32 = 16.0
        if look.on && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, i) == 3u8 { reach = 0.0 }
        // a narrow header keeps most of itself: the handle reaches back over at most a third of it
        if look.on && columns[i].width < 48.0 { reach = columns[i].width / 3.0 }
        var grip_outer = control.sized_style(grip_here + reach, inner)
        grip_outer.margin = style.EdgeLengths { left: style.Length { Px: 0.0 - reach }, top: flat, right: flat, bottom: flat }
        var grip_style = style.defaults()
        grip_style.width = style.Length { Percent: 100.0 }
        grip_style.height = style.Length { Percent: 100.0 }
        grip_style.padding = style.EdgeLengths { left: style.Length { Px: reach }, top: flat, right: flat, bottom: flat }
        grip_node[0usize] = widget.region(grip_key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&resizes[i]), invoke: resize_drag }, gestures: 1u8 | 2u8 | 4u8, enabled: true, focusable: false }, grip_style, drawn[0usize..1usize])
        let (grip_label, grip_label_error) = mem.alloc[u8](a, columns[i].title.len + 7usize)
        if grip_label_error != ok { ret (zero, TooLarge) }
        var grip_label_len = control.copy_text(grip_label, "Resize ")
        grip_label_len += control.copy_text(grip_label[grip_label_len..], columns[i].title)
        let (grip_value, grip_value_error) = mem.alloc[u8](a, 24usize)
        if grip_value_error != ok { ret (zero, TooLarge) }
        var grip_value_len = control.write_i64(grip_value, i64(columns[i].width))
        grip_value_len += control.copy_text(grip_value[grip_value_len..24usize], " px")
        var grip_sem: widget.Semantics = zero
        grip_sem.role = accessibility.ROLE_SEPARATOR
        grip_sem.label = grip_label[0usize..grip_label_len]
        grip_sem.value = grip_value[0usize..grip_value_len]
        grip_sem.actions = accessibility.ACTION_INCREMENT | accessibility.ACTION_DECREMENT
        grip_sem.controls = header_key
        grip_sem.on_action = widget.Change[u32] { ctx: ctx_of(&resizes[i]), invoke: resize_action }
        cells[n] = widget.semantics(0u64, grip_sem, grip_outer, grip_node[0usize..1usize])
        n += 1usize
        i += 1usize
    }
    var band = style.defaults()
    band.height = style.Length { Px: inner }
    band.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
    if look.on { band.background = paint.Brush { Solid: look.header } }
    // Android (looks_z88): the header is the surface, as Flutter's DataTable header.
    if looks_z88.head_is_flat() && t.tokens.profile == .MaterialLike && !look.on { band.background = paint.Brush { Solid: style.color(t.tokens, .Surface) } }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, band, cells[0usize..n])
    var rule = style.defaults()
    rule.height = style.Length { Px: t.tokens.sizes.divider }
    rule.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
    if look.on { rule.background = paint.Brush { Solid: look.header_line } }
    // round 43: the 1:1 capture has no rule under the header: its 22 rows are the header and the first data row follows
    if crisp_head { rule.height = style.Length { Px: 0.0 } }
    parts[1usize] = widget.box(0u64, rule, zero)
    // round 17: the live grid's rule under the header stops short of the row indicator's header cell (it stays white there)
    if !crisp_head && look.on && look.soft_lines && t.tokens.profile == .Windows && t.tokens.palette != .Dark && columns.len > 0usize && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 && columns[0usize].width > 2.0 {
        let (white_rule, white_rule_error) = mem.alloc[widget.Node](a, 2usize)
        if white_rule_error != ok { ret (zero, TooLarge) }
        var white_cell = control.sized_style(columns[0usize].width - 2.0, t.tokens.sizes.divider)
        white_cell.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
        var full_rule = rule
        full_rule.width = style.Length { Percent: 100.0 }
        white_rule[0usize] = widget.box(0u64, full_rule, zero)
        white_rule[1usize] = widget.positioned(0u64, lead, 0.0, style.defaults(), one_node(a, widget.box(0u64, white_cell, zero)))
        parts[1usize] = widget.stack(0u64, style.defaults(), white_rule[0usize..2usize])
    }
    // round 12: under a hot or pressed header the rule takes its tint over that column (live hover and pressed grabs)
    if hot_has && !crisp_head {
        var from_x = lead
        var before = 0usize
        while before < hot_at {
            from_x += columns[before].width
            before += 1usize
        }
        var blend = gl.rgb(0xE7EEF2u32)
        var main = gl.rgb(0xE6EEF4u32)
        var tint = gl.rgb(0xF2F4F6u32)
        if hot_pressed {
            blend = gl.rgb(0xDFE9F0u32)
            main = gl.rgb(0xDAE8F2u32)
            tint = gl.rgb(0xEEF2F5u32)
        }
        parts[1usize] = gl.ring_row(a, rule.background, from_x, columns[hot_at].width, blend, main, tint)
    }
    var part_count = 2usize
    // (D1478) The ghost: the lifted header's `surface-container-highest` at
    // elevation 4, its width last frame, its title, moved by the pointer's travel.
    if has_lifted_column && (lifted_at < columns.len || from_chooser) && mem.address_of(t.runtime) != 0usize {
        var lifted_key = key + 1u64 + 2u64 * u64(lifted_at)
        var lifted_title = ""
        if lifted_at < columns.len { lifted_title = columns[lifted_at].title }
        var lifted_box: geometry.Rect = zero
        var has_lifted_box = false
        if from_chooser {
            // the hidden column's name follows the pointer, over the header it would land on
            lifted_title = look.drag_label
            let (landing_column_at, landing_box, has_landing_box) = header_under_pointer(t, columns.len)
            lifted_box = landing_box
            has_lifted_box = has_landing && has_landing_box
            let _ = landing_column_at
        } else {
            let (own_box, has_own_box) = control.keyed_bounds(t.runtime, lifted_key)
            lifted_box = own_box
            has_lifted_box = has_own_box
        }
        if has_lifted_box {
            var ghost_look = control.sized_style(lifted_box.width, lifted_box.height)
            ghost_look.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHighest) }
            ghost_look.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 4.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[4usize]) }
            // v3: a see-through white copy of the header that follows the pointer
            if look.on {
                ghost_look.background = paint.Brush { Solid: paint.rgba(1.0, 1.0, 1.0, 0.7) }
                ghost_look.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 0.0 }, color: paint.rgba(0.0, 0.0, 0.0, 0.0) }
            }
            var ghost_words = control.text_options()
            ghost_words.role = .TitleSmall
            ghost_words.wrap = .None
            let (ghost_title, ghost_title_error) = control.colored_text(a, 0u64, lifted_title, t, ghost_words, style.color(t.tokens, .OnSurface))
            if ghost_title_error != ok { ret (zero, ghost_title_error) }
            let (ghost, ghost_error) = mem.alloc[widget.Node](a, 2usize)
            if ghost_error != ok { ret (zero, TooLarge) }
            ghost[0usize] = ghost_title
            ghost[1usize] = widget.aligned(0u64, .Center, .Center, ghost_look, ghost[0usize..1usize])
            var travel = widget.pointer_position(t.runtime).x - widget.pointer_origin(t.runtime).x
            if from_chooser { travel = widget.pointer_position(t.runtime).x - lifted_box.x }
            if from_chooser {
                parts[2usize] = widget.overlay(key + 1048600u64, widget.Overlay { anchor: 0u64, placement: .At, offset: geometry.Point { x: widget.pointer_position(t.runtime).x + 10.0, y: lifted_box.y }, modal: false, dismiss: zero }, style.defaults(), ghost[1usize..2usize])
            } else {
    parts[2usize] = widget.overlay(key + 1048600u64, widget.Overlay { anchor: lifted_key, placement: .Below, offset: geometry.Point { x: travel, y: 0.0 - lifted_box.height }, modal: false, dismiss: zero }, style.defaults(), ghost[1usize..2usize])
            }
            part_count = 3usize
            // The landing line stands over the ghost; (D1484) landing before the
            // first column, where no handle stands, it stands at that header's
            // start.
            var line_anchor = landing_grip
            var line_x: f32 = 3.0
            if line_anchor == 0u64 && has_landing && landing == 0usize && (lifted_at > 0usize || from_chooser) {
                line_anchor = key + 1u64
                line_x = 0.0
            }
            let (arrow_column, arrow_rect, has_arrow_rect) = header_under_pointer(t, columns.len)
            if has_landing && has_arrow_rect && look.on {
                // v3: a green arrow above the header row and one below it, at the edge it lands on
                var edge_x = arrow_rect.x - 4.0
                if !from_chooser && landing > lifted_at { edge_x = arrow_rect.x + arrow_rect.width - 4.0 }
                let (down_arrow, down_error) = gl.mark(a, .ArrowDown, gl.rgb(0x00FF00u32), gl.rgb(0x00FF00u32), 9.0, 11.0)
                if down_error != ok { ret (zero, down_error) }
                let (up_arrow, up_error) = gl.mark(a, .ArrowUp, gl.rgb(0x00FF00u32), gl.rgb(0x00FF00u32), 9.0, 11.0)
                if up_error != ok { ret (zero, up_error) }
                let (arrow_nodes, arrow_nodes_error) = mem.alloc[widget.Node](a, 2usize)
                if arrow_nodes_error != ok { ret (zero, TooLarge) }
                arrow_nodes[0usize] = down_arrow
                arrow_nodes[1usize] = up_arrow
                parts[3usize] = widget.overlay(key + 1048601u64, widget.Overlay { anchor: 0u64, placement: .At, offset: geometry.Point { x: edge_x, y: arrow_rect.y - 11.0 }, modal: false, dismiss: zero }, style.defaults(), arrow_nodes[0usize..1usize])
                parts[4usize] = widget.overlay(key + 1048602u64, widget.Overlay { anchor: 0u64, placement: .At, offset: geometry.Point { x: edge_x, y: arrow_rect.y + arrow_rect.height }, modal: false, dismiss: zero }, style.defaults(), arrow_nodes[1usize..2usize])
                part_count = 5usize
                let _ = arrow_column
            } else if line_anchor != 0u64 {
                var over_mark = control.sized_style(2.0, inner)
                over_mark.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
                let (line_node, line_node_error) = mem.alloc[widget.Node](a, 1usize)
                if line_node_error != ok { ret (zero, TooLarge) }
                line_node[0usize] = widget.box(0u64, over_mark, zero)
                parts[3usize] = widget.overlay(key + 1048601u64, widget.Overlay { anchor: line_anchor, placement: .Below, offset: geometry.Point { x: line_x, y: 0.0 - inner }, modal: false, dismiss: zero }, style.defaults(), line_node[0usize..1usize])
                part_count = 4usize
            }
        }
    }
    let (row_node, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, TooLarge) }
    row_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), parts[0usize..part_count])
    var sem: widget.Semantics = zero
    sem.role = 13u8
    ret (widget.semantics(0u64, sem, style.defaults(), row_node[0usize..1usize]), ok)
}

// A row's tap reporting its key; a caller may add one double-tap command.
type RowPick = struct { key: widget.Key, pick: widget.Change[widget.Key], double: widget.Change[widget.Key], has_double: bool, runtime: *widget.Runtime, drag: u64, dropped: widget.Change[u64], has_drop: bool }

// A row dragged out of a data grid carries this tag plus its key (v3 drags cards between its grids).
fn row_drag_tag() -> u64 { ret 4398046511104u64 }

fn submit_semantic_action(ctx: *void, action: u32) -> err {
    if action != accessibility.ACTION_PRESS { ret ok }
    ret widget.fire_submit(*mem.cast[*const widget.Submit](ctx))
}

fn row_pick_action(ctx: *void, action: u32) -> err {
    if action != accessibility.ACTION_PRESS { ret ok }
    let r = mem.cast[*RowPick](ctx)
    ret widget.fire_change[widget.Key](r.pick, r.key)
}

fn row_pick_gesture(ctx: *void, g: widget.Gesture) -> err {
    let r = mem.cast[*RowPick](ctx)
    if g.tag == .Tap { ret widget.fire_change[widget.Key](r.pick, r.key) }
    if g.tag == .DoubleTap && r.has_double { ret widget.fire_change[widget.Key](r.double, r.key) }
    if g.tag == .DragStart && r.drag != 0u64 { ret widget.begin_drag(r.runtime, r.drag) }
    switch g {
    case .Drop as d:
        if r.has_drop && d.payload > row_drag_tag() && d.payload < 2u64 * row_drag_tag() && d.payload != r.drag { ret widget.fire_change[u64](r.dropped, d.payload - row_drag_tag()) }
        ret ok
    default:
        ret ok
    }
}

// One row of cells `extent` tall: the cells sized by their columns in a row, the
// row a focusable tap region keyed by the row's key reporting it through `pick`,
// selected in the selection colour; a row of cells in the tree at `index`.
fn table_row(a: *mem.Arena, t: *const control.Theme, columns: []const Column, cells: []const widget.Node, row_key: widget.Key, index: usize, count: usize, extent: f32, selected: bool, pick: widget.Change[widget.Key], role: u8) -> (widget.Node, err) {
    let (made, made_error) = table_row_of(a, t, columns, cells, row_key, index, count, extent, selected, pick, zero, false, role, cell_padding(t), false, false, zero, false)
    ret (made, made_error)
}

// v2 (D980, docs/ux/components/TableRow): the cells at their columns' widths,
// `pad` in at the sides with their content centred in the height, under the
// `on-surface` state layer over the whole row; selected, the row is
// `secondary-container` (its layer `on-secondary-container`). A data grid's row
// (`grid`) starts with its 40 wide row number in `label-medium`
// `on-surface-variant` on `surface-container-low`, end-aligned 8 in, and has a
// 1px `outline-variant` line after every cell. The focus ring is the runtime's,
// inset where the viewport clips it.
// (D1246) `check`, when given, is the row's selection cell, first.
// (D1312) A table's row actions come from `TableOptions.row_actions`.
// (D1313) Its disclosure and detail rows from `TableOptions.expandable`.
// (D1500) `table_row_full` adds the disabled look; (D1501) and a loading row's
// Busy state.
// ponytail: an open row's detail is not counted by the virtual range (it scrolls
// as part of its row); no dragged look; the caller's cells keep their own
// colours when the row is selected.
// (D1246) `has_check` puts `check` (a selection cell) first.
fn table_row_of(a: *mem.Arena, t: *const control.Theme, columns: []const Column, cells: []const widget.Node, row_key: widget.Key, index: usize, count: usize, extent: f32, selected: bool, pick: widget.Change[widget.Key], double: widget.Change[widget.Key], has_double: bool, role: u8, pad: f32, grid: bool, owned: bool, check: widget.Node, has_check: bool) -> (widget.Node, err) {
    let (made, made_error) = table_row_full(a, t, columns, cells, row_key, index, count, extent, selected, pick, double, has_double, role, pad, grid, owned, check, has_check, 0u32, zero_look())
    ret (made, made_error)
}

// (D1500, D1501) A table row's conditions: disabled, and loading (its cells are
// skeletons and it is Busy in the tree).
const ROW_DISABLED: u32 = 1u32
const ROW_LOADING: u32 = 2u32

// (D1500, docs/ux/components/TableRow, disabled) A `disabled` row: its content
// (and its selection cell) at 38%, under no state layer, taking no pick, still
// focusable so its words can be read, and Disabled in the tree.
fn table_row_full(a: *mem.Arena, t: *const control.Theme, columns: []const Column, cells: []const widget.Node, row_key: widget.Key, index: usize, count: usize, extent: f32, selected: bool, pick: widget.Change[widget.Key], double: widget.Change[widget.Key], has_double: bool, role: u8, pad: f32, grid: bool, owned: bool, check: widget.Node, has_check: bool, conditions: u32, look: TableLook) -> (widget.Node, err) {
    // round 43: the light grid as the true 1:1 capture draws it (one pixel rules; see gridlook.Look.crisp)
    let crisp_on = look.on && look.crisp && !look.tree_dots && t.tokens.profile == .Windows && !style.windows_dark_on() && !look.dialog_lines
    let disabled = (conditions & ROW_DISABLED) != 0u32
    let (boxed, boxed_error) = mem.alloc[widget.Node](a, 3usize * columns.len + 2usize)
    if boxed_error != ok { ret (zero, TooLarge) }
    let sides = style.Length { Px: pad }
    let flat = style.Length { Px: 0.0 }
    let rule = style.color(t.tokens, .OutlineVariant)
    var n = 0usize
    if has_check {
        boxed[n] = check
        n += 1usize
    }
    if grid {
        let (digits, digits_error) = mem.alloc[u8](a, 24usize)
        if digits_error != ok { ret (zero, TooLarge) }
        let digit_count = control.write_i64(digits, i64(index + 1usize))
        var caption = control.text_options()
        caption.role = .LabelMedium
        caption.wrap = .None
        let (number, number_error) = control.colored_text(a, 0u64, digits[0usize..digit_count], t, caption, style.color(t.tokens, .OnSurfaceVariant))
        if number_error != ok { ret (zero, number_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = number
        var numbered = control.sized_style(40.0, extent)
        numbered.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
        numbered.padding = style.EdgeLengths { left: flat, top: flat, right: style.Length { Px: 8.0 }, bottom: flat }
        boxed[n] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .End, cross: .Center, gap: 0.0 }, numbered, held[0usize..1usize])
        n += 1usize
    }
    var c = 0usize
    while c < columns.len {
        let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
        if body_error != ok { ret (zero, TooLarge) }
        body[0usize] = cells[c]
        var width = columns[c].width
        // a group row has no column lines (its cells run on)
        let is_group_row = look.on && mem.address_of(look.kind_ctx) != 0usize && look.kind(look.kind_ctx, index) != 0u8
        if (grid || look.on) && !(look.soft_lines && is_group_row) { width -= t.tokens.sizes.divider }
        // looks4-e: v3 draws its grid lines two pixels wide: a line and a lighter one beside it
        if look.on && look.soft_lines && !look.vertical_off && !is_group_row && !look.dialog_lines && !crisp_on { width -= 1.0 }
        // round 45: a tree list draws no column lines, so its cells (each one pixel short above) end at the table's edge: the last takes what the others gave up
        if look.on && look.vertical_off && look.crisp && !style.windows_dark_on() && c + 1usize == columns.len && columns.len > 1usize { width += f32(columns.len) * t.tokens.sizes.divider }
        // round 12: the top grid's group rows (ref/windows/data_grid_group*): the indicator column is 11 wide with its #E8E8E8 line
        // as the last pixel, the group fill starts right after it
        var group_edge = false
        if is_group_row && c == 0usize && look.top_fit && t.tokens.profile == .Windows && look.kind(look.kind_ctx, index) == 1u8 && look.glyph(look.kind_ctx, 0usize) == 3u8 {
            group_edge = true
            width = columns[0usize].width - 1.0
            // round 44: the 1:1 capture's indicator column keeps its width and its #E5E5E5 line is the column's last pixel
            if crisp_on { width = columns[0usize].width }
        }
        var cell_style = control.sized_style(control.max_zero(width), extent)
        cell_style.overflow = .Clip
        // a group row's label runs on over the cells beside it, with no column lines
        let group_row = look.on && mem.address_of(look.kind_ctx) != 0usize && look.kind(look.kind_ctx, index) != 0u8
        if group_row { cell_style.overflow = .Visible }
        var group_top = flat
        if group_row && look.soft_lines { group_top = style.Length { Px: 2.0 } }
        cell_style.padding = style.EdgeLengths { left: sides, top: group_top, right: sides, bottom: flat }
        // round 43: Segoe UI 11 in the 18 px rows, ink from the sixth line (the 1:1 capture): two pixels above the centre of the line box
        if crisp_on && !group_row { cell_style.padding = style.EdgeLengths { left: sides, top: flat, right: sides, bottom: style.Length { Px: 4.0 - look.cell_down } } }
        // looks5-e: a dialog grid's captions stand a pixel higher than the centre (measured, Sort dialog)
        if look.on && look.dialog_lines { cell_style.padding = style.EdgeLengths { left: sides, top: group_top, right: sides, bottom: style.Length { Px: 2.0 } } }
        // a picture column's cells have no side padding
        if look.on && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, c) != 0u8 {
            cell_style.padding = style.EdgeLengths { left: flat, top: flat, right: flat, bottom: flat }
        }
        // looks4-e: a grid that selects cells fills the focused cell only (the Sort dialog's, captured)
        if look.on && look.cell_select != 0usize && selected && c == look.cell_select - 1usize {
            cell_style.background = paint.Brush { Solid: look.selected }
        }
        // looks9-w1: a column the selection leaves alone shows the row's zebra colour
        if look.on && t.tokens.profile == .Windows && look.plain_col != 0usize && selected && c == look.plain_col - 1usize {
            var plain = look.even
            if index % 2usize == 1usize { plain = look.odd }
            cell_style.background = paint.Brush { Solid: plain }
        }
        // looks4-e: the row indicator's cells are white whatever the row's fill
        if look.on && look.soft_lines && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, c) == 3u8 {
            cell_style.background = paint.Brush { Solid: dk(t, 0xFFFFFFu32) }
            // looks9-w1: under the Windows dark map the indicator's cells are the dark rows' colour, not white
            if t.tokens.profile == .Windows { cell_style.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) } }
        }
        let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
        if framed_error != ok { ret (zero, TooLarge) }
        framed[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Center, cross: .Start, gap: 0.0 }, cell_style, body[0usize..1usize])
        var cell_sem: widget.Semantics = zero
        cell_sem.role = 14u8
        cell_sem.label = columns[c].title
        cell_sem.row = u32(index + 1usize)
        cell_sem.column = u32(c + 1usize)
        if group_edge {
            let (edged, edged_error) = mem.alloc[widget.Node](a, 2usize)
            if edged_error != ok { ret (zero, TooLarge) }
            var edge_line = control.sized_style(1.0, extent)
            edge_line.background = paint.Brush { Solid: gl.rgb(0xE8E8E8u32) }
            if crisp_on { edge_line.background = paint.Brush { Solid: gl.rgb(0xE5E5E5u32) } }
            edged[0usize] = framed[0usize]
            edged[1usize] = widget.positioned(0u64, width - 1.0, 0.0, style.defaults(), one_node(a, widget.box(0u64, edge_line, zero)))
            framed[0usize] = widget.stack(0u64, style.defaults(), edged[0usize..2usize])
        }
        boxed[n] = widget.semantics(0u64, cell_sem, style.defaults(), framed[0usize..1usize])
        n += 1usize
        if (grid || look.on) && !group_row && !(look.on && look.vertical_off) {
            var line = control.sized_style(t.tokens.sizes.divider, extent)
            line.background = paint.Brush { Solid: rule }
            if look.on { line.background = paint.Brush { Solid: look.line } }
            // looks5-e: a dialog's grid draws one crisp #DCDCDC column line
            if look.on && look.dialog_lines { line.background = paint.Brush { Solid: gl.rgb(0xDCDCDCu32) } }
            // looks5-e: the main window's column lines grow lighter to the right (live capture: #E3E3E3 and #F8F8F8 at x 36 to
            // #ECECEC and #EFEFEF at x 486), a linear ramp over the row
            var ramp: f32 = 0.0
            var soft_cover: f32 = 0.0
            if look.on && look.soft_lines && !look.dialog_lines {
                var line_x: f32 = 0.0
                var before = 0usize
                while before <= c && before < columns.len {
                    line_x += columns[before].width
                    before += 1usize
                }
                ramp = (line_x - 36.0) / 450.0
                if ramp < 0.0 { ramp = 0.0 }
                if ramp > 1.0 { ramp = 1.0 }
                var first_level = (227.0 + ramp * 9.0) / 255.0
                // the indicator column's line is #EAEAEA over #FAFAFA
                if c == 0usize && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 {
                    first_level = 234.0 / 255.0
                    ramp = 0.0 - 2.0 / 9.0
                }
                line.background = paint.Brush { Solid: paint.rgba(first_level, first_level, first_level, 1.0) }
                if c == 0usize && t.tokens.profile == .Windows && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 {
                    line.background = paint.Brush { Solid: gl.rgb(0xEAEAEAu32) }
                    // looks11-g1: the top grid's indicator line is a solid #E8E8E8 and a faint second pixel
                    if look.top_fit { line.background = paint.Brush { Solid: gl.rgb(0xE8E8E8u32) } }
                }
                // looks9-w1: the live collection grid's lines are alpha blends of one #DCDCDC pixel straddling two pixels
                if look.soft_a0 > 0.0 && t.tokens.profile == .Windows && !(c == 0usize && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8) {
                    var cover = look.soft_a0 + (line_x - look.soft_x0) * look.soft_slope
                    if cover < 0.05 { cover = 0.05 }
                    if cover > 0.95 { cover = 0.95 }
                    soft_cover = 1.0 - cover
                    line.background = paint.Brush { Solid: paint.rgba(soft_base(t), soft_base(t), soft_base(t), cover) }
                }
            }
            // round 17: the Windows dark look draws the native list view's one #414141 column line, not the light ramp
            if look.on && look.soft_lines && !look.dialog_lines && style.windows_dark_on() { line.background = paint.Brush { Solid: look.line } }
            // round 43: the 1:1 capture's column line is one #DCDCDC pixel (the indicator column's #E5E5E5), with no second pixel beside it
            let crisp_lines = crisp_on
            if crisp_lines {
                line.background = paint.Brush { Solid: gl.rgb(0xDCDCDCu32) }
                if c == 0usize && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 { line.background = paint.Brush { Solid: gl.rgb(0xE5E5E5u32) } }
            }
            boxed[n] = widget.box(0u64, line, zero)
            n += 1usize
            if look.on && look.soft_lines && !look.dialog_lines && !crisp_lines {
                var soft = control.sized_style(1.0, extent)
                soft.background = paint.Brush { Solid: dk(t, 0xF8F8F8u32) }
                if !(t.tokens.profile == .Neper && t.tokens.palette == .Dark) {
                    let second_level = (248.0 - ramp * 9.0) / 255.0
                    soft.background = paint.Brush { Solid: paint.rgba(second_level, second_level, second_level, 1.0) }
                    if c == 0usize && t.tokens.profile == .Windows && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 { soft.background = paint.Brush { Solid: gl.rgb(0xFAFAFAu32) } }
                    // looks33: the bottom grids' indicator line is the themed line at 8.6 % over the row (#FCFCFC on white, #EEEEEE on grey), not an opaque pixel
                    if c == 0usize && t.tokens.profile == .Windows && !look.top_fit && look.foot_set == false && look.soft_a0 > 0.0 && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 { soft.background = paint.Brush { Solid: paint.rgba(0.8627, 0.8627, 0.8627, 0.0865) } }
                    if look.top_fit && c == 0usize && t.tokens.profile == .Windows && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 { soft.background = paint.Brush { Solid: paint.rgba(soft_base(t) + 0.043, soft_base(t) + 0.043, soft_base(t) + 0.043, 0.125) } }
                    if soft_cover > 0.0 { soft.background = paint.Brush { Solid: paint.rgba(soft_base(t), soft_base(t), soft_base(t), soft_cover) } }
                    if style.windows_dark_on() { soft.background = paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 0.0) } }
                }
                boxed[n] = widget.box(0u64, soft, zero)
                n += 1usize
            }
        }
        c += 1usize
    }
    let (picks, picks_error) = mem.alloc[RowPick](a, 1usize)
    if picks_error != ok { ret (zero, TooLarge) }
    picks[0usize] = RowPick { key: row_key, pick: pick, double: double, has_double: has_double, runtime: zero, drag: 0u64, dropped: zero, has_drop: false }
    if disabled {
        var inert: widget.Change[widget.Key] = zero
        picks[0usize] = RowPick { key: row_key, pick: inert, double: inert, has_double: false, runtime: zero, drag: 0u64, dropped: zero, has_drop: false }
    }
    let state = control.control_state(t, row_key, !disabled, selected)
    var fill = control.with_alpha(style.color(t.tokens, .OnSurface), control.state_opacity(t, state))
    if selected { fill = style.layer(style.color(t.tokens, .SecondaryContainer), style.color(t.tokens, .OnSecondaryContainer), control.state_opacity(t, state)) }
    if disabled && !selected { fill = control.with_alpha(style.color(t.tokens, .OnSurface), 0.0) }
    if t.tokens.profile == .CupertinoLike && !look.on {
        // The macOS table view: alternating rows (the label colour at 4 %), the tertiary fill under the pointer, the selection in the
        // accent (#0A60FF; #0B57D0 Dark) while the row holds the keyboard focus and in a neutral grey (#DCDCDC; #464649) otherwise.
        fill = style.cup_alpha(style.color(t.tokens, .Text), 0.0)
        if index % 2usize == 1usize { fill = style.cup_alpha(style.color(t.tokens, .Text), 0.04) }
        if state.hovered { fill = style.cup_fill(t.tokens, 0.9) }
        if state.pressed { fill = style.cup_fill(t.tokens, 1.8) }
        if selected {
            fill = style.hex(0xDCDCDCu32)
            if t.tokens.palette == .Dark { fill = style.hex(0x464649u32) }
            if mem.address_of(t.runtime) != 0usize {
                let (held, has_held) = widget.focused_key(t.runtime)
                if has_held && held == row_key {
                    fill = style.hex(0x0A60FFu32)
                    if t.tokens.palette == .Dark { fill = style.hex(0x0B57D0u32) }
                }
            }
        }
    }
    if look.on {
        // the measured zebra and selection, no state layer
        fill = look.even
        if index % 2usize == 1usize { fill = look.odd }
        if mem.address_of(look.kind_ctx) != 0usize && look.kind(look.kind_ctx, index) == 1u8 { fill = look.group }
        // a group footer: the footer band's yellow
        if mem.address_of(look.kind_ctx) != 0usize && look.kind(look.kind_ctx, index) == 2u8 { fill = look.footer_fill }
        if selected && look.cell_select == 0usize { fill = look.selected }
        if selected && look.cell_select == 0usize && look.focus_aware && mem.address_of(t.runtime) != 0usize {
            let (held, has_held) = widget.focused_key(t.runtime)
            if has_held && held == row_key { fill = look.selected_focus }
        }
    }
    var row_style = style.defaults()
    row_style.height = style.Length { Px: extent }
    // a group footer is taller than a row (v3's 29 px)
    if look.on && mem.address_of(look.kind_ctx) != 0usize && look.kind(look.kind_ctx, index) == 2u8 { row_style.height = style.Length { Px: extent + look.footer_extra } }
    // looks4-e: a group row is one pixel shorter than a data row
    var soft_group = false
    if look.on && look.soft_lines && mem.address_of(look.kind_ctx) != 0usize && look.kind(look.kind_ctx, index) == 1u8 {
        soft_group = true
        row_style.height = style.Length { Px: extent - 1.0 }
        // looks5-e: directly under the header (no filter row) the first group row has no two-pixel top and is 16 tall (live capture)
        if index == 0usize && !look.has_head_extra && !crisp_on { row_style.height = style.Length { Px: extent - 3.0 } }
        // round 12: the current group row has the pixel under it that its focus rectangle's foot line uses
        if look.group_current == index + 1usize && look.top_fit && !crisp_on { row_style.height = style.Length { Px: extent } }
    }
    row_style.background = paint.Brush { Solid: fill }
    let tree_selected = look.on && selected && look.tree_dots
    if tree_selected {
        // the cells before the selection's fill keep the row's zebra colour
        var plain = look.even
        if index % 2usize == 1usize { plain = look.odd }
        row_style.background = paint.Brush { Solid: plain }
    }
    // the current row carries the line (with several rows selected it is the one with the focus)
    var lined_row = selected
    if look.focus_on { lined_row = row_key == look.focus_key }
    let dotted_row = look.on && lined_row && (look.soft_lines || (look.crisp && look.dialog_grid)) && look.dotted_focus
    // looks5-e: the idle selected row has no frame: its top edge is the line above it and its foot pair the edge colour and #F1F1F1
    if look.on && lined_row && !dotted_row && !look.top_edge_on && !look.tree_dots { row_style.border = style.Border { width: 1.0, color: look.selected_line } }
    let (lined, lined_error) = mem.alloc[widget.Node](a, 1usize)
    if lined_error != ok { ret (zero, TooLarge) }
    var content_look = style.defaults()
    if disabled { content_look.opacity = t.tokens.states.disabled_content }
    lined[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, content_look, boxed[0usize..n])
    var crisp_rows = false
    var crisp_edged = false
    if look.on && look.horizontal_on && !(mem.address_of(look.kind_ctx) != 0usize && look.kind(look.kind_ctx, index) != 0u8) {
        // v3's horizontal grid lines: a 1 px line along the bottom of the row
        let (with_line, with_line_error) = mem.alloc[widget.Node](a, 4usize)
        if with_line_error != ok { ret (zero, TooLarge) }
        var rule_style = control.sized_style(4000.0, 1.0)
        rule_style.background = paint.Brush { Solid: look.line }
        with_line[0usize] = lined[0usize]
        with_line[2usize] = widget.box(0u64, rule_style, zero)
        with_line[1usize] = widget.positioned(0u64, 0.0, extent - 1.0, style.defaults(), with_line[2usize..3usize])
        if look.soft_lines {
            // looks4-e: two pixels at the foot of a row, the dark one last under a white row, first under a grey one
            // (measured on the live capture: grey rows #E7E7E7 then #EBEBEB, white rows #F0F0F0 then #E5E5E5)
            let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
            if pair_error != ok { ret (zero, TooLarge) }
            var first_px = dk(t, 0xE7E7E7u32)
            var second_px = dk(t, 0xEBEBEBu32)
            if fill_is_light(look, index) {
                first_px = dk(t, 0xF0F0F0u32)
                second_px = dk(t, 0xE5E5E5u32)
            }
            // looks5-e: a grid with its own row-foot pixels (measured: the Sort and Missing Set Cards dialogs, the Options grids)
            if look.top_edge_on && selected {
                first_px = look.selected_line
                second_px = gl.rgb(0xF1F1F1u32)
            } else if look.foot_set {
                first_px = look.foot_g1
                second_px = look.foot_g2
                if fill_is_light(look, index) {
                    first_px = look.foot_w1
                    second_px = look.foot_w2
                }
                if look.foot_drift != 0.0 {
                    // the capture's pixels drift: white rows #EA/#E7 to #F1/#E4, grey rows #E4/#F0 to #E7/#EA over 250 px
                    let place = f32(index) * extent * 0.01 * look.foot_drift
                    var drift_first = look.foot_g1
                    var drift_second = look.foot_g2
                    var first_rate: f32 = 1.19
                    var second_rate: f32 = 0.0 - 2.38
                    if fill_is_light(look, index) {
                        drift_first = look.foot_w1
                        drift_second = look.foot_w2
                        first_rate = 2.8
                        second_rate = 0.0 - 1.2
                    }
                    first_px = paint.rgba(drift_first.red + place * first_rate / 255.0, drift_first.green + place * first_rate / 255.0, drift_first.blue + place * first_rate / 255.0, 1.0)
                    second_px = paint.rgba(drift_second.red + place * second_rate / 255.0, drift_second.green + place * second_rate / 255.0, drift_second.blue + place * second_rate / 255.0, 1.0)
                }
            }
            var one_style = control.sized_style(4000.0, 1.0)
            one_style.background = paint.Brush { Solid: first_px }
            var two_style = control.sized_style(4000.0, 1.0)
            two_style.background = paint.Brush { Solid: second_px }
            // the indicator column stays white (no line across it)
            var pair_x: f32 = 0.0
            if columns.len > 0usize && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 { pair_x = columns[0usize].width }
            pair[0usize] = widget.positioned(0u64, pair_x, extent - 2.0, style.defaults(), one_node(a, widget.box(0u64, one_style, zero)))
            pair[1usize] = widget.positioned(0u64, pair_x, extent - 1.0, style.defaults(), one_node(a, widget.box(0u64, two_style, zero)))
            with_line[1usize] = pair[0usize]
            with_line[2usize] = pair[1usize]
            // round 43: the 1:1 capture has one #DCDCDC pixel at the foot of every row, from the end of the indicator column
            if crisp_on {
                var crisp_foot = control.sized_style(4000.0, 1.0)
                crisp_foot.background = paint.Brush { Solid: gl.rgb(0xDCDCDCu32) }
                with_line[1usize] = widget.positioned(0u64, pair_x, extent - 1.0, style.defaults(), one_node(a, widget.box(0u64, crisp_foot, zero)))
                crisp_rows = true
                // round 85: the 1:1 capture's idle current row ends in its edge colour one pixel above that foot pixel
                if lined_row && !dotted_row && !look.top_edge_on && !look.tree_dots && !style.windows_dark_on() {
                    var crisp_edge = control.sized_style(4000.0, 1.0)
                    crisp_edge.background = paint.Brush { Solid: look.selected_line }
                    with_line[2usize] = widget.positioned(0u64, pair_x, extent - 2.0, style.defaults(), one_node(a, widget.box(0u64, crisp_edge, zero)))
                    // round 87: and down its left side, from the end of the indicator column (the capture's frame is closed; the cell fill covered it)
                    var crisp_side = control.sized_style(1.0, extent - 1.0)
                    crisp_side.background = paint.Brush { Solid: look.selected_line }
                    with_line[3usize] = widget.positioned(0u64, pair_x, 0.0, style.defaults(), one_node(a, widget.box(0u64, crisp_side, zero)))
                    crisp_edged = true
                }
            }
        }
        var stacked_count = 2usize
        if look.soft_lines && !crisp_rows { stacked_count = 3usize }
        if crisp_edged { stacked_count = 4usize }
        lined[0usize] = widget.stack(0u64, style.defaults(), with_line[0usize..stacked_count])
        if look.dialog_lines && look.soft_lines && !look.vertical_off && !style.windows_dark_on() {
            // round 31: a dialog grid's column lines run through the two foot pixels of a row (live Sort dialog), not under them
            let (over, over_error) = mem.alloc[widget.Node](a, columns.len + 1usize)
            if over_error != ok { ret (zero, TooLarge) }
            over[0usize] = lined[0usize]
            var over_x: f32 = 0.0
            var over_at = 0usize
            while over_at < columns.len {
                over_x += columns[over_at].width
                var over_style = control.sized_style(1.0, 2.0)
                over_style.background = paint.Brush { Solid: gl.rgb(0xDCDCDCu32) }
                over[over_at + 1usize] = widget.positioned(0u64, over_x - 1.0, extent - 2.0, style.defaults(), one_node(a, widget.box(0u64, over_style, zero)))
                over_at += 1usize
            }
            lined[0usize] = widget.stack(0u64, style.defaults(), over[0usize..columns.len + 1usize])
        }
    }
    if look.on && !selected && look.tree_dots && !look.crisp {
        // looks5-e: one pixel at the foot of a tree row, #FAFAFA under a grey one and #F4F4F4 under a white one (live captures)
        var foot_px = gl.rgb(0xF4F4F4u32)
        if index % 2usize == 0usize { foot_px = gl.rgb(0xFAFAFAu32) }
        var foot_box = control.sized_style(4000.0, 1.0)
        foot_box.background = paint.Brush { Solid: foot_px }
        let (with_foot, with_foot_error) = mem.alloc[widget.Node](a, 2usize)
        if with_foot_error != ok { ret (zero, TooLarge) }
        with_foot[0usize] = lined[0usize]
        with_foot[1usize] = widget.positioned(0u64, 0.0, extent - 1.0, style.defaults(), one_node(a, widget.box(0u64, foot_box, zero)))
        lined[0usize] = widget.stack(0u64, style.defaults(), with_foot[0usize..2usize])
    }
    if look.on && selected && look.top_edge_on {
        // looks5-e: the idle selected row's top edge lies one pixel above its row, over the foot of the one before (live capture)
        var edge_box = control.sized_style(4000.0, 1.0)
        edge_box.background = paint.Brush { Solid: look.top_edge }
        let (with_edge, with_edge_error) = mem.alloc[widget.Node](a, 2usize)
        if with_edge_error != ok { ret (zero, TooLarge) }
        with_edge[0usize] = lined[0usize]
        with_edge[1usize] = widget.positioned(0u64, 0.0, 0.0 - 1.0, style.defaults(), one_node(a, widget.box(0u64, edge_box, zero)))
        lined[0usize] = widget.stack(0u64, style.defaults(), with_edge[0usize..2usize])
    }
    if look.on && selected && look.tree_dots {
        // looks4-e: the tree list's selected row has a dotted rectangle from x = 32 (measured, tree_list.png)
        // looks13-r2: the capture's two-pixel focus rectangle, 256 px wide (the table's 288 less the 32 before it), blue on the focused selection
        var blue_focus = false
        if fill.red == look.selected_focus.red && fill.green == look.selected_focus.green && fill.blue == look.selected_focus.blue { blue_focus = true }
        var tree_total: f32 = 0.0
        var tree_at = 0usize
        while tree_at < columns.len {
            tree_total += columns[tree_at].width
            tree_at += 1usize
        }
        var tree_wide = tree_total - 32.0
        if tree_wide < 8.0 || tree_wide > 4000.0 { tree_wide = 4000.0 }
        var tree_dots: widget.Node = zero
        var tree_dots_error: err = ok
        // round 45: the 1:1 capture's focus rectangle: the row's own 17 rows, every second rim pixel inverted, counted from the tree
        if look.crisp {
            let (crisp_dots, crisp_dots_error) = gl.focus_invert_local(a, tree_wide, extent, paint.rgba(1.0 - fill.red, 1.0 - fill.green, 1.0 - fill.blue, 1.0), 32usize + index)
            tree_dots = crisp_dots
            tree_dots_error = crisp_dots_error
        } else {
            let (old_dots, old_dots_error) = gl.tree_focus(a, blue_focus, tree_wide, 18.0)
            tree_dots = old_dots
            tree_dots_error = old_dots_error
        }
        if tree_dots_error != ok { ret (zero, tree_dots_error) }
        // the selection's fill starts at x = 32, under the cells; the cells before it stay white
        var band = control.sized_style(4000.0, extent)
        band.background = paint.Brush { Solid: fill }
        let (with_band, with_band_error) = mem.alloc[widget.Node](a, 4usize)
        if with_band_error != ok { ret (zero, TooLarge) }
        with_band[0usize] = widget.positioned(0u64, 32.0, 0.0, style.defaults(), one_node(a, widget.box(0u64, band, zero)))
        with_band[1usize] = lined[0usize]
        var tree_dots_y: f32 = 0.0 - 1.0
        if look.crisp { tree_dots_y = 0.0 }
        with_band[2usize] = widget.positioned(0u64, 32.0, tree_dots_y, style.defaults(), one_node(a, tree_dots))
        // looks13-r2: the row's foot pixel under the cells before the selection (live capture: #F4F4F4 under a white row, #FAFAFA under a grey one)
        var foot_px = gl.rgb(0xF4F4F4u32)
        if index % 2usize == 0usize { foot_px = gl.rgb(0xFAFAFAu32) }
        var foot_box = control.sized_style(32.0, 1.0)
        foot_box.background = paint.Brush { Solid: foot_px }
        // the 1:1 capture has no foot pixel: the cells before the selection stay the row's own
        var band_parts = 4usize
        if look.crisp { band_parts = 3usize }
        if !look.crisp { with_band[3usize] = widget.positioned(0u64, 0.0, extent - 1.0, style.defaults(), one_node(a, widget.box(0u64, foot_box, zero))) }
        lined[0usize] = widget.stack(0u64, style.defaults(), with_band[0usize..band_parts])
    }
    let crisp_sel = crisp_on
    if dotted_row && crisp_sel {
        // round 43: the 1:1 capture's focus rectangle: the row's 18 content rows from the end of the indicator column to the last
        // pixel of the row, every second border pixel inverted (#592D00 over the selection's #A6D2FF)
        var dots_left: f32 = 0.0
        if columns.len > 0usize && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 { dots_left = columns[0usize].width }
        var dots_total: f32 = 0.0
        var dots_at = 0usize
        while dots_at < columns.len {
            dots_total += columns[dots_at].width
            dots_at += 1usize
        }
        if look.cell_select != 0usize && look.cell_select <= columns.len {
            var dots_before: f32 = 0.0
            var dots_scan = 0usize
            while dots_scan + 1usize < look.cell_select {
                dots_before += columns[dots_scan].width
                dots_scan += 1usize
            }
            dots_left = dots_before
            dots_total = dots_before + columns[look.cell_select - 1usize].width
        }
        if dots_total > 700.0 { dots_total = 700.0 }
        var dots_fill = fill
        var dots_phase = 0usize
        // round 46: the dialog grids' rectangle counts its dots from its own corner, over the selected cell's colour
        if look.dialog_grid {
            dots_phase = 2usize
            if look.cell_select != 0usize { dots_fill = look.selected }
        }
        let (invert, invert_error) = gl.focus_invert_local(a, dots_total - dots_left, extent - 1.0, paint.rgba(1.0 - dots_fill.red, 1.0 - dots_fill.green, 1.0 - dots_fill.blue, 1.0), dots_phase)
        if invert_error != ok { ret (zero, invert_error) }
        let (with_invert, with_invert_error) = mem.alloc[widget.Node](a, 5usize)
        if with_invert_error != ok { ret (zero, TooLarge) }
        with_invert[0usize] = lined[0usize]
        with_invert[1usize] = widget.positioned(0u64, dots_left, 0.0, style.defaults(), one_node(a, invert))
        var invert_n = 2usize
        // round 46: a dialog grid that selects one cell holds the focus rectangle on the whole row: the cells before it carry their own
        // dots, the inverse of the row's plain fill
        if look.dialog_grid && look.cell_select > 1usize && dots_left > 0.0 {
            var plain_fill = look.even
            if index % 2usize == 1usize { plain_fill = look.odd }
            let (before_dots, before_error) = gl.focus_invert_local(a, dots_left, extent - 1.0, paint.rgba(1.0 - plain_fill.red, 1.0 - plain_fill.green, 1.0 - plain_fill.blue, 1.0), 2usize)
            if before_error != ok { ret (zero, before_error) }
            with_invert[2usize] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), one_node(a, before_dots))
            invert_n = 3usize
            if !style.windows_dark_on() {
                // round 86: the capture's rectangle is one piece: its left edge at the selected cell is the column line and the fill
                with_invert[3usize] = looks_x86.one_box(a, dots_left - 1.0, 1.0, 1.0, extent - 2.0, gl.rgb(0xDCDCDCu32))
                with_invert[4usize] = looks_x86.one_box(a, dots_left, 1.0, 1.0, extent - 3.0, look.selected)
                invert_n = 5usize
            }
        }
        lined[0usize] = widget.stack(0u64, style.defaults(), with_invert[0usize..invert_n])
        if look.dialog_grid && !style.windows_dark_on() && look.cell_select == 0usize {
            // round 86: the column lines run over the rectangle's top and bottom dots (ref/windows-1to1 shortcuts and sort states)
            let (joins, joins_error) = mem.alloc[widget.Node](a, columns.len * 2usize + 1usize)
            if joins_error != ok { ret (zero, TooLarge) }
            joins[0usize] = lined[0usize]
            var join_n = 1usize
            var join_x: f32 = 0.0
            var join_at = 0usize
            while join_at < columns.len {
                join_x += columns[join_at].width
                if join_x > dots_left && join_x <= dots_total {
                    joins[join_n] = looks_x86.one_px(a, join_x - 1.0, 0.0, gl.rgb(0xDCDCDCu32))
                    joins[join_n + 1usize] = looks_x86.one_px(a, join_x - 1.0, extent - 2.0, gl.rgb(0xDCDCDCu32))
                    join_n += 2usize
                }
                join_at += 1usize
            }
            lined[0usize] = widget.stack(0u64, style.defaults(), joins[0usize..join_n])
        }
    }
    if dotted_row && !crisp_sel {
        // looks4-e: a focused selected row carries v3's dotted focus rectangle, not a line
        var edge_left: usize = 0usize
        if columns.len > 0usize && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 { edge_left = usize(columns[0usize].width - 1.0) }
        var dotted_width: f32 = 0.0
        var dotted_at = 0usize
        while dotted_at < columns.len {
            dotted_width += columns[dotted_at].width
            dotted_at += 1usize
        }
        if look.cell_select != 0usize && look.cell_select <= columns.len && !look.dialog_lines {
            // the rectangle round the focused cell only
            var before: f32 = 0.0
            var scan = 0usize
            while scan + 1usize < look.cell_select {
                before += columns[scan].width
                scan += 1usize
            }
            edge_left = usize(before)
            dotted_width = before + columns[look.cell_select - 1usize].width
        }
        if dotted_width > 700.0 { dotted_width = 700.0 }
        var dotted: widget.Node = zero
        var dotted_error: err = ok
        var dotted_y: f32 = 0.0
        if look.dialog_lines && t.tokens.profile == .Windows && t.tokens.palette != .Dark && columns.len > 1usize {
            // round 40: the dialog grids' own rectangle, one row higher, its blue part from the second column
            let (dialog_dots, dialog_dots_error) = gl.sel_dots_split(a, dotted_width, extent + 1.0, 0usize, usize(columns[0usize].width) + 1usize)
            dotted = dialog_dots
            dotted_error = dialog_dots_error
            dotted_y = 0.0 - 1.0
        } else {
            let (plain_dots, plain_dots_error) = gl.sel_dots(a, dotted_width, extent, edge_left)
            dotted = plain_dots
            dotted_error = plain_dots_error
        }
        if dotted_error != ok { ret (zero, dotted_error) }
        let (with_dots, with_dots_error) = mem.alloc[widget.Node](a, 2usize)
        if with_dots_error != ok { ret (zero, TooLarge) }
        with_dots[0usize] = lined[0usize]
        with_dots[1usize] = widget.positioned(0u64, 0.0, dotted_y, style.defaults(), one_node(a, dotted))
        lined[0usize] = widget.stack(0u64, style.defaults(), with_dots[0usize..2usize])
    }
    if soft_group && crisp_on {
        // round 43: the 1:1 capture's group row is its #F0F0F0 fill over one #DCDCDC pixel at its foot, from the end of the indicator column, and the
        // current one carries the inverting focus rectangle (solid in the pointer states) over its 17 rows
        var group_x: f32 = 0.0
        if columns.len > 0usize && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 { group_x = columns[0usize].width }
        var group_foot = control.sized_style(4000.0, 1.0)
        group_foot.background = paint.Brush { Solid: gl.rgb(0xDCDCDCu32) }
        let (with_foot, with_foot_error) = mem.alloc[widget.Node](a, 3usize)
        if with_foot_error != ok { ret (zero, TooLarge) }
        with_foot[0usize] = lined[0usize]
        with_foot[1usize] = widget.positioned(0u64, group_x, extent - 2.0, style.defaults(), one_node(a, widget.box(0u64, group_foot, zero)))
        var foot_count = 2usize
        if look.group_current == index + 1usize && group_x > 0.0 {
            var group_total: f32 = 0.0
            var group_at = 0usize
            while group_at < columns.len {
                group_total += columns[group_at].width
                group_at += 1usize
            }
            if group_total > 700.0 { group_total = 700.0 }
            var group_rect_node: widget.Node = zero
            if look.group_solid {
                var solid = control.sized_style(group_total - group_x, extent - 2.0)
                solid.border = style.Border { width: 1.0, color: gl.rgb(0x0F0F0Fu32) }
                group_rect_node = widget.box(0u64, solid, zero)
            } else {
                let (dots, dots_error) = gl.focus_invert(a, group_total - group_x, extent - 2.0, gl.rgb(0x0F0F0Fu32))
                if dots_error != ok { ret (zero, dots_error) }
                group_rect_node = dots
            }
            with_foot[2usize] = widget.positioned(0u64, group_x, 0.0, style.defaults(), one_node(a, group_rect_node))
            foot_count = 3usize
        }
        lined[0usize] = widget.stack(0u64, style.defaults(), with_foot[0usize..foot_count])
    }
    if soft_group && !crisp_on && !(index == 0usize && !look.has_head_extra) {
        // two pixels at the top of a group row (measured: #E5E5E5 then #E7E7E7), the cells below them
        let (with_top, with_top_error) = mem.alloc[widget.Node](a, 3usize)
        if with_top_error != ok { ret (zero, TooLarge) }
        var top_a = control.sized_style(4000.0, 1.0)
        top_a.background = paint.Brush { Solid: dk(t, 0xE5E5E5u32) }
        var top_b = control.sized_style(4000.0, 1.0)
        top_b.background = paint.Brush { Solid: dk(t, 0xE7E7E7u32) }
        with_top[0usize] = lined[0usize]
        // round 12: the pair starts after the indicator column (it stays white across the top grid's group rows)
        var top_x: f32 = 0.0
        if look.top_fit && t.tokens.profile == .Windows && columns.len > 0usize && mem.address_of(look.kind_ctx) != 0usize && look.glyph(look.kind_ctx, 0usize) == 3u8 { top_x = columns[0usize].width - 1.0 }
        with_top[1usize] = widget.positioned(0u64, top_x, 0.0, style.defaults(), one_node(a, widget.box(0u64, top_a, zero)))
        with_top[2usize] = widget.positioned(0u64, top_x, 1.0, style.defaults(), one_node(a, widget.box(0u64, top_b, zero)))
        lined[0usize] = widget.stack(0u64, style.defaults(), with_top[0usize..3usize])
        // round 12: the current group row's two pixel focus rectangle over the row (dotted, or solid in the pointer states), from the
        // end of the indicator column; it reaches one pixel above and below the row's content
        if look.group_current == index + 1usize && top_x > 0.0 {
            var across: f32 = 0.0
            var at_column = 0usize
            while at_column < columns.len {
                across += columns[at_column].width
                at_column += 1usize
            }
            var rect_flags = 2usize
            if look.group_solid { rect_flags = 3usize }
            let (rect, rect_error) = gl.group_rect(a, rect_flags, 0usize, across - top_x, 18.0)
            if rect_error != ok { ret (zero, rect_error) }
            let (with_rect, with_rect_error) = mem.alloc[widget.Node](a, 2usize)
            if with_rect_error != ok { ret (zero, TooLarge) }
            with_rect[0usize] = lined[0usize]
            with_rect[1usize] = widget.positioned(0u64, top_x, 1.0, style.defaults(), one_node(a, rect))
            lined[0usize] = widget.stack(0u64, style.defaults(), with_rect[0usize..2usize])
        }
    }
    let (region, region_error) = mem.alloc[widget.Node](a, 1usize)
    if region_error != ok { ret (zero, TooLarge) }
    control.focus_look(t)
    var gestures = 5u8
    if owned { gestures = 4u8 }
    // v3 drags cards between its grids: a data row of the measured look is a drag source and a drop target
    var data_row = false
    if look.on && look.row_drag && !owned {
        data_row = true
        if mem.address_of(look.kind_ctx) != 0usize && look.kind(look.kind_ctx, index) != 0u8 { data_row = false }
    }
    if data_row {
        picks[0usize].runtime = t.runtime
        picks[0usize].drag = row_drag_tag() + row_key
        gestures = gestures | 2u8
        if look.has_row_drop {
            picks[0usize].dropped = look.row_drop
            picks[0usize].has_drop = true
            gestures = gestures | 8u8
        }
    }
    region[0usize] = widget.region(row_key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&picks[0usize]), invoke: row_pick_gesture }, gestures: gestures, enabled: true, focusable: !owned }, row_style, lined[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = role
    sem.row = u32(index + 1usize)
    sem.row_count = u32(count)
    // (D1598) As a group (role 2) the row is a tree table's cells inside the tree
    // row that owns it and its press: pressable too, it stood in the tree as a
    // second, nameless control over the named row.
    if !owned && !disabled && role != 2u8 {
        sem.actions = accessibility.ACTION_PRESS
        sem.on_action = widget.Change[u32] { ctx: ctx_of(&picks[0usize]), invoke: row_pick_action }
    }
    if selected { sem.states = accessibility.STATE_SELECTED }
    if disabled { sem.states = sem.states | accessibility.STATE_DISABLED }
    if (conditions & ROW_LOADING) != 0u32 { sem.states = sem.states | accessibility.STATE_BUSY }
    ret (widget.semantics(0u64, sem, style.defaults(), region[0usize..1usize]), ok)
}

// A table: the header row over the source's rows in a lazy viewport (keyed
// `key`), `extent` each, only those in view built; a header tap reports the
// column to sort by (the caller sorts its model), a header dragged onto another
// reports a `Reorder` of columns, a handle dragged reports a `ColumnResize` (the
// caller keeps the columns); a row tap reports the row's key through `pick` and
// `selected` marks rows. A table in the tree named `label`.
fn table(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, columns: []const Column, source: TableSource, selected: []const widget.Key, sort_column: usize, descending: bool, sort: widget.Change[usize], reorder: widget.Change[Reorder], resize: widget.Change[ColumnResize], pick: widget.Change[widget.Key], extent: f32, offset: f32, change: widget.Change[f32], height: f32) -> (widget.Node, err) {
    var selection: TableOptions = zero
    let (made, made_error) = tabulated(a, key, t, label, columns, source, selected, sort_column, descending, sort, reorder, resize, pick, extent, offset, change, height, 12u8, false, selection)
    ret (made, made_error)
}

// (D1246) A table's options: whom to tell of each selection gesture, and the
// selection bar's actions; (D1248) whether the first page is loading, and the
// empty state's words for a table with no rows.
// (D1283) `view_width`, when narrower than the columns, scrolls the table
// sideways, header and body together.
// (D1312) `row_actions` are the per-row icon buttons (at most three) shown on a
// hovered or focused row, reported through `act`.
// (D1313) `expandable` leads each row's first cell with a disclosure reporting the
// row's key through `expand`; a row in `expanded` is followed by its `detail`.
// (D1328) `numeric` marks the columns (by index) that hold numbers: their headers
// and cells stand at the end.
// (D1340) `filtered` marks the columns (by index) a filter applies to.
// (D1341) `groups` spans titles over runs of columns: the header's upper tier.
// (D1500) `disabled` marks rows (by key) that take no action: drawn at 38%,
// their selection cell inert, still focusable and Disabled in the tree.
// (D1501) `pending` marks rows (by key) whose data has not come: each cell is a
// skeleton line (60% of the cell, 12 tall) and the row is Busy in the tree.
type TableOptions = struct { select: widget.Change[ListSelect], bulk: []const overlay.MenuCommand, loading: bool, empty_title: str, empty_message: str, view_width: f32, row_actions: []const TableAction, act: widget.Change[TableActionAsk], expandable: bool, expanded: []const widget.Key, expand: widget.Change[widget.Key], detail: TableDetail, numeric: []const bool, centered: []const bool, extras: []const widget.VirtualExtra, filtered: []const bool, funnels: []const widget.Submit, funnel_key: widget.Key, groups: []const HeaderGroup, failed: str, retry: widget.Submit, disabled: []const widget.Key, pending: []const widget.Key, look: TableLook, double: widget.Change[widget.Key], has_double: bool, empty_width: f32 , fill_width: f32, empty_picture: []const widget.Node}

// Neper dark: the v3 table's light pixel-lines (white and light greys, the pressed header's blue) as dark ones;
// under every other look and palette the colour is the plain one.
// looks9-w1: the grey of the live column lines (#DCDCDC; the Windows dark grid's line #3A3A3A)
fn soft_base(t: *const control.Theme) -> f32 {
    if t.tokens.palette == .Dark { ret 0.2275 }
    ret 0.8627
}

fn dk(t: *const control.Theme, value: u32) -> paint.Color {
    if t.tokens.profile == .Neper && t.tokens.palette == .Dark {
        if value == 0xFFFFFFu32 { ret gl.rgb(0x12131Au32) }
        if value == 0xF8F8F8u32 { ret gl.rgb(0x181A20u32) }
        if value == 0xF0F0F0u32 { ret gl.rgb(0x1C1D24u32) }
        if value == 0xEBEBEBu32 { ret gl.rgb(0x24262Du32) }
        if value == 0xE7E7E7u32 { ret gl.rgb(0x272930u32) }
        if value == 0xE5E5E5u32 { ret gl.rgb(0x2A2C33u32) }
        if value == 0xBCDCF4u32 { ret gl.rgb(0x3B4C66u32) }
    }
    ret gl.rgb(value)
}

// The Windows look's table look (docs/ui/looks): `gridlook.v3()` as a `TableLook` without the grid's
// callbacks, for the tree list: no vertical or horizontal lines, the measured stripes and selection.
fn windows_table_look() -> TableLook {
    var look: TableLook = zero
    var lk = gl.v3()
    if style.windows_dark_on() { lk = gl.v3_dark() }
    look.on = true
    // round 43: the light tree is drawn as the 1:1 capture has it: flat 17 px rows, no foot pixels
    look.crisp = !style.windows_dark_on()
    // looks5-e: 20 rows with the #F4F4F4 line last (live captures of the Filter dialog's list)
    look.header_height = 20.0
    // the 1:1 capture's header is 19 rows with no rule under it
    if look.crisp { look.header_height = 19.0 }
    look.pad = 2.0
    look.text_size = lk.text_size
    look.header = lk.header
    look.header_hover = lk.header_hover
    look.header_line = gl.rgb(0xFFFFFFu32)
    look.even = gl.rgb(0xEFEFEFu32)
    look.odd = gl.rgb(0xFFFFFFu32)
    look.selected = gl.rgb(0xECE9D8u32)
    look.selected_line = gl.rgb(0xECE9D8u32)
    // looks4-e: focused, the selected row is #A6D2FF (states/tree-list-row-selected-focused-filter); both carry a dotted rectangle
    look.focus_aware = true
    look.selected_focus = gl.rgb(0xA6D2FFu32)
    look.tree_dots = true
    look.line = gl.rgb(0xE5E5E5u32)
    look.group = lk.group_row
    look.track = lk.track
    look.thumb = lk.thumb
    look.scroll_width = lk.scroll_width
    look.vertical_off = true
    look.head_text = lk.text_size
    look.footer_fill = lk.footer_band
    if style.windows_dark_on() {
        // (round 10) the native Windows 11 dark tree view (ref/windows-native/dark/tree-*): selected focused row #626262,
        // unfocused / hot row #333333, rows #202020 (the gallery's colour; v3's stripes take #2B2B2B), column lines #414141,
        // header separator #636363 as in the dark list view
        look.header_line = gl.raw(0x636363u32)
        look.even = gl.raw(0x202020u32)
        look.odd = gl.raw(0x2B2B2Bu32)
        look.selected = gl.raw(0x333333u32)
        look.selected_line = gl.raw(0x2F2F2Fu32)
        look.selected_focus = gl.raw(0x626262u32)
        look.line = gl.raw(0x414141u32)
    }
    ret look
}

fn zero_look() -> TableLook {
    var look: TableLook = zero
    ret look
}

// A table's measured look (G012, `e.ui.gridlook`): with `on` set the header height and cell
// padding, the header and row colours, the row zebra, the selected row and the lines are these
// values and not the theme's; a zero value leaves the theme's look.
type TableLook = struct { on: bool, header_height: f32, pad: f32, text_size: f32, header: paint.Color, header_hover: paint.Color, header_line: paint.Color, even: paint.Color, odd: paint.Color, selected: paint.Color, selected_line: paint.Color, line: paint.Color, group: paint.Color, kind_ctx: *void, kind: fn(*void, usize) -> u8, glyph: fn(*void, usize) -> u8, track: paint.Color, thumb: paint.Color, scroll_width: f32, focus_on: bool, focus_key: widget.Key, header_hidden: bool, vertical_off: bool, horizontal_on: bool, drag_label: str, center_head: []const bool, footer_fill: paint.Color, footer_extra: f32, also_sorted: []const u8, detail_height: f32, head_text: f32, row_drag: bool, row_drop: widget.Change[u64], has_row_drop: bool, has_head_extra: bool, head_extra: widget.Node, head_extra_height: f32, bar_margin: f32, soft_lines: bool, bar_top: f32, dotted_focus: bool, focus_aware: bool, selected_focus: paint.Color, tree_dots: bool, cell_select: usize, dialog_lines: bool, foot_set: bool, foot_drift: f32, foot_g1: paint.Color, foot_g2: paint.Color, foot_w1: paint.Color, foot_w2: paint.Color, top_edge_on: bool, top_edge: paint.Color, plain_col: usize, soft_a0: f32, soft_x0: f32, soft_slope: f32, top_fit: bool, head_press: usize, group_current: usize, group_solid: bool, thumb_len: f32, thumb_top: f32, crisp: bool, cell_down: f32, dialog_grid: bool, hot_crisp: bool, star: []const u32 }

// (D1341) A header group: its title over `span` columns from `first`.
type HeaderGroup = struct { title: str, first: usize, span: usize }

// (D1341, docs/ux/components/HeaderRow, grouped) The upper tier: a 40 row on
// `surface-container` over a 1px `outline-variant` line, `before` blank first
// (row numbers, the check column), then each group's `title-small`
// `on-surface-variant` title across its columns, `pad` in, columns in no group
// blank; a group of column headers in the tree named by each title.
fn header_groups(a: *mem.Arena, t: *const control.Theme, columns: []const Column, groups: []const HeaderGroup, before: f32, pad: f32) -> (widget.Node, err) {
    let (cells, cells_error) = mem.alloc[widget.Node](a, 2usize * columns.len + 1usize)
    if cells_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    let inner = 40.0 - t.tokens.sizes.divider
    if before > 0.0 {
        cells[n] = widget.box(0u64, control.sized_style(before, inner), zero)
        n += 1usize
    }
    var c = 0usize
    while c < columns.len {
        var spanned = 0usize
        var title = ""
        var g = 0usize
        while g < groups.len {
            if groups[g].first == c && groups[g].span > 0usize {
                spanned = groups[g].span
                title = groups[g].title
            }
            g += 1usize
        }
        if c + spanned > columns.len { spanned = columns.len - c }
        if spanned == 0usize {
            cells[n] = widget.box(0u64, control.sized_style(columns[c].width, inner), zero)
            n += 1usize
            c += 1usize
            continue
        }
        var across: f32 = 0.0
        var k = 0usize
        while k < spanned {
            across += columns[c + k].width
            k += 1usize
        }
        var caption = control.text_options()
        caption.role = .TitleSmall
        caption.wrap = .None
        caption.ellipsis = "…"
        caption.max_lines = 1u32
        let (said, said_error) = control.colored_text(a, 0u64, title, t, caption, style.color(t.tokens, .OnSurfaceVariant))
        if said_error != ok { ret (zero, said_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 2usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = said
        var cell_style = control.sized_style(across, inner)
        let sides = style.Length { Px: pad }
        let flat = style.Length { Px: 0.0 }
        cell_style.padding = style.EdgeLengths { left: sides, top: flat, right: sides, bottom: flat }
        cell_style.overflow = .Clip
        held[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, cell_style, held[0usize..1usize])
        var sem: widget.Semantics = zero
        sem.role = 32u8
        sem.label = title
        cells[n] = widget.semantics(0u64, sem, style.defaults(), held[1usize..2usize])
        n += 1usize
        c += spanned
    }
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, TooLarge) }
    var tier = style.defaults()
    tier.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
    rows[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, tier, cells[0usize..n])
    var rule = style.defaults()
    rule.height = style.Length { Px: t.tokens.sizes.divider }
    rule.width = style.Length { Percent: 100.0 }
    rule.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
    rows[1usize] = widget.box(0u64, rule, zero)
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), rows[0usize..2usize]), ok)
}

// (D1328) Whether column `c` is numeric.
fn numeric_column(numeric: []const bool, c: usize) -> bool {
    ret c < numeric.len && numeric[c]
}

// (D1313) A table's detail rows: `build` makes row `index`'s detail.
type TableDetail = struct { ctx: *void, build: fn(*void, *mem.Arena, usize, *widget.Node) -> err }
type TableExpandPress = struct { key: widget.Key, expand: widget.Change[widget.Key] }

fn table_expand_fire(ctx: *void) -> err {
    let p = mem.cast[*TableExpandPress](ctx)
    ret widget.fire_change[widget.Key](p.expand, p.key)
}

// (D1312) A table row action: its name and glyph; and what a press on one asks:
// the row (by key and index) and which action.
type TableAction = struct { label: str, glyph: control.GlyphKind }
type TableActionAsk = struct { row: widget.Key, index: usize, action: usize }
type TableActionPress = struct { ask: TableActionAsk, act: widget.Change[TableActionAsk] }

fn table_action_fire(ctx: *void) -> err {
    let p = mem.cast[*TableActionPress](ctx)
    ret widget.fire_change[TableActionAsk](p.act, p.ask)
}

// (D1312, docs/ux/components/TableRow, row actions) While the row keyed
// `row_key` or one of its actions is hovered or focused, with a pointer, its
// actions as 32 icon buttons with 18 glyphs 4 apart and 8 from the end (keyed
// `row_key ^ fnv1a64("row-action") + i`), end-aligned in place of the last
// cell; else nothing (the cell keeps its content).
fn row_actions_cell(a: *mem.Arena, t: *const control.Theme, row_key: widget.Key, index: usize, actions: []const TableAction, act: widget.Change[TableActionAsk]) -> (widget.Node, bool, err) {
    if actions.len == 0usize || density_of(t) == 2usize || mem.address_of(t.runtime) == 0usize { ret (zero, false, ok) }
    let base = row_key ^ hash.fnv1a64("row-action")
    var shown = control.control_state(t, row_key, true, false).hovered || widget.focus_within(t.runtime, row_key)
    var j = 0usize
    while j < actions.len && j < 3usize {
        let button_state = control.control_state(t, base + u64(j), true, false)
        if button_state.hovered || button_state.focused { shown = true }
        j += 1usize
    }
    if !shown { ret (zero, false, ok) }
    var n = actions.len
    if n > 3usize { n = 3usize }
    let (presses, presses_error) = mem.alloc[TableActionPress](a, n)
    let (submits, submits_error) = mem.alloc[widget.Submit](a, n)
    let (buttons, buttons_error) = mem.alloc[widget.Node](a, n)
    if presses_error != ok || submits_error != ok || buttons_error != ok { ret (zero, false, TooLarge) }
    j = 0usize
    while j < n {
        presses[j] = TableActionPress { ask: TableActionAsk { row: row_key, index: index, action: j }, act: act }
        submits[j] = widget.Submit { ctx: mem.cast[*void](&presses[j]), invoke: table_action_fire }
        let (button, button_error) = control.glyph_button(a, base + u64(j), t, actions[j].glyph, actions[j].label, &submits[j], 32.0, 18.0)
        if button_error != ok { ret (zero, false, button_error) }
        buttons[j] = button
        j += 1usize
    }
    var line = style.defaults()
    line.width = style.Length { Percent: 100.0 }
    line.padding = style.EdgeLengths { left: style.Length { Px: 0.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 8.0 }, bottom: style.Length { Px: 0.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .End, cross: .Center, gap: 4.0 }, line, buttons[0usize..n]), true, ok)
}

// (D1246, docs/ux/components/Table, TableRow, HeaderRow) `table` made selectable
// by `selection`: a 52 first column (40 dense) holds each row's checkbox in its
// circle, checked when selected, and the header's select-all checkbox, checked
// when every row is selected and mixed when some are, named "Select all" and
// the table's label. A checkbox click toggles its row. While any row is selected
// the selection bar stands above the header (`selection_bar`, tabular) and a row
// click toggles; otherwise Ctrl-click toggles, Shift-click extends and a plain
// click is `pick`. A focused row takes Space, Shift+Up/Down, Ctrl+A and Escape as
// a list's does (`selection_scopes`). The caller keeps `selected`.
// (D1383) On touch, holding a row starts selection with it.
// (D1495) Shift+Up/Down at the built rows' edge extend past it and scroll.
fn table_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, columns: []const Column, source: TableSource, selected: []const widget.Key, sort_column: usize, descending: bool, sort: widget.Change[usize], reorder: widget.Change[Reorder], resize: widget.Change[ColumnResize], pick: widget.Change[widget.Key], extent: f32, offset: f32, change: widget.Change[f32], height: f32, selection: TableOptions) -> (widget.Node, err) {
    let (made, made_error) = tabulated(a, key, t, label, columns, source, selected, sort_column, descending, sort, reorder, resize, pick, extent, offset, change, height, 12u8, false, selection)
    ret (made, made_error)
}

// (D1248, docs/ux/components/Table) A table body with no rows, `width` by
// `height`: loading, an indeterminate linear progress (keyed
// `key ^ fnv1a64("table-progress")`) over skeleton rows `extent` tall -- a bar
// 12 tall across 60% of the row, `pad` in -- as many as fit, 3 to 8, in a busy
// group named "Loading"; otherwise the compact empty state, centred.
// (D1413) `failed` puts an error banner with Retry in the body.
fn table_state(a: *mem.Arena, key: widget.Key, t: *const control.Theme, options: TableOptions, width: f32, height: f32, extent: f32, pad: f32) -> (widget.Node, err) {
    var area = control.sized_style(width, height)
    area.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    // (D1413, docs/ux/components/Table, error) A failed load: an `error` banner
    // (keyed `key + 2`) at the body's top with the caller's message and, when
    // `retry` is set, a Retry action; the header stays.
    if options.failed.len > 0usize {
        var labels: []const str = zero
        var actions: []const widget.Submit = zero
        let (retry_labels, retry_labels_error) = mem.alloc[str](a, 1usize)
        let (retry_actions, retry_actions_error) = mem.alloc[widget.Submit](a, 1usize)
        if retry_labels_error != ok || retry_actions_error != ok { ret (zero, TooLarge) }
        if widget.submit_set(options.retry.invoke) {
            retry_labels[0usize] = "Retry"
            retry_actions[0usize] = options.retry
            labels = retry_labels[0usize..1usize]
            actions = retry_actions[0usize..1usize]
        }
        let (failed_banner, failed_banner_error) = control.banner(a, key + 2u64, t, .Error, options.failed, labels, actions, width)
        if failed_banner_error != ok { ret (zero, failed_banner_error) }
        held[0usize] = failed_banner
        ret (widget.box(0u64, area, held[0usize..1usize]), ok)
    }
    if !options.loading {
        var empty = control.empty_options()
        empty.compact = true
        empty.width = width
        // a measured-look grid says it in plain text, as v3 does, with no picture
        if options.look.on { empty.art = false }
        if options.look.on {
            // v3: the text is plain grey at the grid's own size, centred in the visible pane
            var words = control.text_options()
            words.wrap = .None
            words.size = options.look.text_size
            let (plain, plain_error) = control.colored_text(a, key + 1u64, options.empty_title, t, words, paint.rgba(0.5, 0.5, 0.5, 1.0))
            if plain_error != ok { ret (zero, plain_error) }
            held[0usize] = plain
            var pane = control.sized_style(width, height)
            if options.empty_width > 0.0 && options.empty_width < width { pane = control.sized_style(options.empty_width, height) }
            pane.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
            if options.empty_picture.len > 0usize {
                // a picture behind the words (v3's GRID_BACK), clipped to the pane
                let count = options.empty_picture.len
                let (layers, layers_error) = mem.alloc[widget.Node](a, count + 1usize)
                if layers_error != ok { ret (zero, TooLarge) }
                var at = 0usize
                while at < count {
                    layers[at] = options.empty_picture[at]
                    at += 1usize
                }
                var front = pane
                front.background = paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 0.0) }
                layers[count] = widget.aligned(0u64, .Center, .Center, front, held[0usize..1usize])
                // a scroll pane lays its child out unbounded, so the picture keeps its height and is clipped
                let (tall, tall_error) = mem.alloc[widget.Node](a, 1usize)
                if tall_error != ok { ret (zero, TooLarge) }
                var inner = control.sized_style(width, 600.0)
                tall[0usize] = widget.stack(0u64, inner, layers[0usize..count + 1usize])
                ret (widget.scroll(key + 7u64, widget.Scroll { axis: .Vertical, offset: 0.0, overscroll: .Clamp, momentum: false, scrollbar: false, thumb: paint.rgba(0.0, 0.0, 0.0, 0.0), change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: zero }, pane, tall[0usize..1usize]), ok)
            }
            ret (widget.aligned(0u64, .Center, .Center, pane, held[0usize..1usize]), ok)
        }
        let (said, said_error) = control.empty_state_of(a, key + 1u64, t, options.empty_title, options.empty_message, empty)
        if said_error != ok { ret (zero, said_error) }
        held[0usize] = said
        ret (widget.aligned(0u64, .Center, .Center, area, held[0usize..1usize]), ok)
    }
    var n = 3usize
    if extent > 0.0 { n = usize(height / extent) }
    if n < 3usize { n = 3usize }
    if n > 8usize { n = 8usize }
    let (sweep, sweep_error) = control.placeholder_sweep(a, t, 0.0, width, 0.4)
    if sweep_error != ok { ret (zero, sweep_error) }
    var bar = control.skeleton_options()
    bar.shape = .Line
    bar.sweep = sweep
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize * n + 1usize)
    if parts_error != ok { ret (zero, TooLarge) }
    let (progress, progress_error) = control.progress_bar(a, key ^ hash.fnv1a64("table-progress"), t, "Loading", 0.0, true, width)
    if progress_error != ok { ret (zero, progress_error) }
    parts[0usize] = progress
    var i = 0usize
    while i < n {
        let (line, line_error) = control.skeleton_of(a, 0u64, t, control.max_zero(width - 2.0 * pad) * 0.6, 12.0, bar)
        if line_error != ok { ret (zero, line_error) }
        parts[n + 1usize + i] = line
        var bone_style = control.sized_style(width, extent)
        let sides = style.Length { Px: pad }
        let flat = style.Length { Px: 0.0 }
        bone_style.padding = style.EdgeLengths { left: sides, top: flat, right: sides, bottom: flat }
        parts[1usize + i] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bone_style, parts[n + 1usize + i..n + 2usize + i])
        i += 1usize
    }
    let column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..n + 1usize])
    let (region, region_error) = control.placeholder_region(a, key + 1u64, t, "Loading", sweep, column)
    if region_error != ok { ret (zero, region_error) }
    held[0usize] = region
    ret (widget.box(0u64, area, held[0usize..1usize]), ok)
}

// (D1246) A selectable table row's press: a toggle in selection mode, Ctrl
// (Meta) toggling and Shift extending otherwise, else the table's `pick`.
type TableClick = struct { runtime: *widget.Runtime, select: widget.Change[ListSelect], index: usize, pick: widget.Change[widget.Key], toggles: bool }

fn table_click_fire(ctx: *void, row_key: widget.Key) -> err {
    let c = back_of[TableClick](ctx)
    let held = widget.modifiers(c.runtime)
    if c.toggles || held.control || held.meta { ret widget.fire_change[ListSelect](c.select, ListSelect { kind: .Toggle, index: c.index }) }
    if held.shift { ret widget.fire_change[ListSelect](c.select, ListSelect { kind: .Extend, index: c.index }) }
    ret widget.fire_change[widget.Key](c.pick, row_key)
}

// (D1246) A selection checkbox in a column `side` wide and `tall`: the mark in
// its circle, a tap region (keyed `key`) firing `press`; a checkbox in the tree
// named `label`.
fn selection_check(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, checked: bool, mixed: bool, press: *const widget.Submit, side: f32, tall: f32) -> (widget.Node, err) {
    let state = control.control_state(t, key, true, false)
    let (mark, mark_error) = control.choice_mark(a, t, state, checked, mixed, false, true)
    if mark_error != ok { ret (zero, mark_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 2usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = mark
    // Android (looks_z88): the mark stands in the middle of the cell, as Flutter's DataTable checkbox, not at its top.
    if looks_z88.head_is_flat() && t.tokens.profile == .MaterialLike {
        let (middle, middle_error) = mem.alloc[widget.Node](a, 1usize)
        if middle_error != ok { ret (zero, TooLarge) }
        middle[0usize] = mark
        held[0usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(side, tall), middle[0usize..1usize])
    }
    held[1usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](press), invoke: control.press_tap }, gestures: 1u8, enabled: true, focusable: false }, control.sized_style(side, tall), held[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 4u8
    sem.label = label
    sem.actions = accessibility.ACTION_PRESS
    sem.on_action = widget.Change[u32] { ctx: mem.cast[*void](press), invoke: submit_semantic_action }
    if checked { sem.states = accessibility.STATE_CHECKED }
    if mixed { sem.states = sem.states | accessibility.STATE_MIXED }
    let (centred, centred_error) = mem.alloc[widget.Node](a, 1usize)
    if centred_error != ok { ret (zero, TooLarge) }
    centred[0usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(side, tall), held[1usize..2usize])
    ret (widget.semantics(0u64, sem, style.defaults(), centred[0usize..1usize]), ok)
}

// A data grid: the table as a grid in the tree, whose cells the source may build
// as fields, so the caller edits in place; the same contract otherwise.
fn data_grid(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, columns: []const Column, source: TableSource, selected: []const widget.Key, sort_column: usize, descending: bool, sort: widget.Change[usize], reorder: widget.Change[Reorder], resize: widget.Change[ColumnResize], pick: widget.Change[widget.Key], extent: f32, offset: f32, change: widget.Change[f32], height: f32) -> (widget.Node, err) {
    var selection: TableOptions = zero
    let (made, made_error) = tabulated(a, key, t, label, columns, source, selected, sort_column, descending, sort, reorder, resize, pick, extent, offset, change, height, 30u8, false, selection)
    ret (made, made_error)
}

// v2 (D984, docs/ux/components/DataGrid): the editable grid's core over
// caller-owned state. A cell is what the source says of it: its display kind
// and value, an error message (invalid when not empty), whether it is edited and
// unsaved (dirty), read only, or currently saving.
type GridCellKind = enum u8 { Text, Checkbox, Select, Date }
type GridCell = struct { text: str, message: str, kind: GridCellKind, checked: bool, dirty: bool, read_only: bool, saving: bool }
type GridSource = struct { ctx: *void, count: fn(*void) -> usize, cell: fn(*void, usize, usize) -> GridCell }

// The grid's state, which the caller keeps: the active cell, the range's anchor
// (the active cell when there is no range), edit mode, whether the whole grid is
// disabled, the number of changes saving, an open column menu, and the draft's
// length in the caller's buffer.
type GridState = struct { row: usize, column: usize, anchor_row: usize, anchor_column: usize, editing: bool, disabled: bool, saving: usize, menu_open: bool, menu_column: usize, len: usize }

// What a key, tap or editor asks: Move and Extend select, Edit/Type/Commit/Cancel
// drive text, Toggle changes a checkbox and Open presents a select or date. The
// caller owns every value; `next` is its next interaction state.
// (D1402) `EditRow`: on touch, a tapped row asks to be edited in a sheet.
type GridEventKind = enum u8 { Move, Extend, Edit, Replace, Type, Commit, Cancel, Toggle, Open, Menu, Paste, Clear, Undo, FillDown, EditRow }

// (D1402) One field of a row being edited in a sheet: the caller's text buffer
// and its length.
type RowDraft = struct { buffer: []u8, len: usize }

// (D1402) A sheet field's typing: which column and its text.
type RowFieldEdit = struct { column: usize, text: str }
type RowFieldRelay = struct { column: usize, typed: widget.Change[RowFieldEdit] }

fn row_field_fire(ctx: *void, value: str) -> err {
    let r = back_of[RowFieldRelay](ctx)
    ret widget.fire_change[RowFieldEdit](r.typed, RowFieldEdit { column: r.column, text: value })
}

// (D1402, docs/ux/components/DataGrid, sheet editing) A row's fields in a modal
// bottom sheet titled `title` (keyed `key`): a text field for each column,
// labelled by its title, over the caller's `drafts` (keyed `key + 16 +
// column`), then Cancel and Save; typing reaches `typed` with the column. The
// caller fills the drafts from the row when it opens and validates on Save.
fn grid_row_sheet(a: *mem.Arena, key: widget.Key, t: *const control.Theme, title: str, columns: []const Column, drafts: []const RowDraft, typed: widget.Change[RowFieldEdit], save: widget.Submit, cancel: *const widget.Submit, open: bool, width: f32) -> (widget.Node, err) {
    if drafts.len != columns.len { ret (zero, TooLarge) }
    let (fields, fields_error) = mem.alloc[widget.Node](a, columns.len)
    let (relays, relays_error) = mem.alloc[RowFieldRelay](a, columns.len)
    if fields_error != ok || relays_error != ok { ret (zero, TooLarge) }
    var c = 0usize
    while c < columns.len {
        relays[c] = RowFieldRelay { column: c, typed: typed }
        var look = control.field_options()
        look.width = width
        let (field, field_error) = control.text_field(a, key + 16u64 + u64(c), t, columns[c].title, drafts[c].buffer, drafts[c].len, widget.Change[str] { ctx: ctx_of(&relays[c]), invoke: row_field_fire }, zero, look)
        if field_error != ok { ret (zero, field_error) }
        fields[c] = field
        c += 1usize
    }
    let (buttons, buttons_error) = mem.alloc[overlay.DialogButton](a, 2usize)
    if buttons_error != ok { ret (zero, TooLarge) }
    buttons[0usize] = overlay.DialogButton { label: "Cancel", action: *cancel, kind: .Cancel }
    buttons[1usize] = overlay.DialogButton { label: "Save", action: save, kind: .Default }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 16.0 }, style.defaults(), fields[0usize..columns.len])
    let (made, made_error) = overlay.bottom_sheet_with_actions(a, key, t, title, content, buttons[0usize..2usize], open, cancel, 0.0)
    ret (made, made_error)
}
type GridEvent = struct { kind: GridEventKind, row: usize, column: usize, next: GridState, text: str }

// (D1284, docs/ux/components/DataGrid, paste) Pasted text as the grid reads it:
// rows end at LF or CRLF (a trailing one ends nothing), cells split at tabs, and
// a cell that starts with a quote runs to its closing quote -- holding tabs and
// line ends -- with a doubled quote standing for one. How many rows and, at
// most, columns the text holds.
fn grid_paste_size(text: str) -> (usize, usize) {
    var rows = 0usize
    var widest = 0usize
    var at = 0usize
    while at < text.len {
        var cells = 0usize
        var done = false
        while !done {
            let (_, next, row_end) = paste_cell_span(text, at)
            cells += 1usize
            at = next
            done = row_end
            // A trailing tab terminates one more empty cell, unlike a trailing
            // line ending which only terminates the row.
            if !done && at >= text.len {
                cells += 1usize
                done = true
            }
        }
        rows += 1usize
        if cells > widest { widest = cells }
    }
    ret (rows, widest)
}

// (D1284) The text of the pasted cell at `at_row` and `at_column`, unquoted into
// `out`; false when the text has no such cell.
fn grid_paste_cell(text: str, at_row: usize, at_column: usize, out: []u8) -> (str, bool) {
    var r = 0usize
    var c = 0usize
    var at = 0usize
    while at < text.len {
        let (span, next, row_end) = paste_cell_span(text, at)
        if r == at_row && c == at_column { ret (unquote_cell(span, out), true) }
        at = next
        c += 1usize
        if row_end {
            r += 1usize
            c = 0usize
        }
    }
    // `at` reaches the end immediately after a trailing tab, before its empty
    // final cell can enter the loop above.
    if text.len > 0usize && text[text.len - 1usize] == 9u8 && r == at_row && c == at_column { ret ("", true) }
    ret ("", false)
}

// A cell's raw span from `at`: the span, where the next cell starts, and whether
// a row ended with it.
fn paste_cell_span(text: str, at: usize) -> (str, usize, bool) {
    var i = at
    if i < text.len && text[i] == 34u8 {
        i += 1usize
        while i < text.len {
            if text[i] == 34u8 {
                if i + 1usize < text.len && text[i + 1usize] == 34u8 {
                    i += 2usize
                    continue
                }
                i += 1usize
                break
            }
            i += 1usize
        }
    }
    while i < text.len && text[i] != 9u8 && text[i] != 10u8 && text[i] != 13u8 { i += 1usize }
    let span = text[at..i]
    if i >= text.len { ret (span, i, true) }
    if text[i] == 9u8 { ret (span, i + 1usize, false) }
    if text[i] == 13u8 && i + 1usize < text.len && text[i + 1usize] == 10u8 { ret (span, i + 2usize, true) }
    ret (span, i + 1usize, true)
}

fn unquote_cell(span: str, out: []u8) -> str {
    if span.len < 2usize || span[0usize] != 34u8 { ret span }
    var n = 0usize
    var i = 1usize
    while i < span.len && n < out.len {
        if span[i] == 34u8 {
            if i + 1usize < span.len && span[i + 1usize] == 34u8 {
                out[n] = 34u8
                n += 1usize
                i += 2usize
                continue
            }
            break
        }
        out[n] = span[i]
        n += 1usize
        i += 1usize
    }
    ret out[0usize..n]
}

// An event fired, then the focus to the element keyed `to.key` (a tapped cell
// takes the grid's focus with it).
type GridFire = struct { event: GridEvent, change: widget.Change[GridEvent], to: control.FocusTo }

// A leaf menu item is followed by the menu's dismiss callback in the same
// frame. Remember that sequence so the close event cannot overwrite selection.
type GridMenuActions = struct { selected: bool, select: GridFire, dismiss: GridFire }

fn grid_menu_select(ctx: *void) -> err {
    let m = back_of[GridMenuActions](ctx)
    m.selected = true
    ret grid_fire(ctx_of(&m.select))
}

fn grid_menu_dismiss(ctx: *void) -> err {
    let m = back_of[GridMenuActions](ctx)
    if m.selected { ret ok }
    ret grid_fire(ctx_of(&m.dismiss))
}

type GridColumnMenu = struct { state: GridState, change: widget.Change[GridEvent] }

fn grid_column_menu(ctx: *void, column: usize) -> err {
    let m = back_of[GridColumnMenu](ctx)
    if m.state.disabled { ret ok }
    var next = m.state
    next.editing = false
    next.menu_open = true
    next.menu_column = column
    ret widget.fire_change[GridEvent](m.change, GridEvent { kind: .Menu, row: m.state.row, column: m.state.column, next: next, text: "" })
}

type GridPress = struct { move: GridFire, extend: GridFire, edit: GridFire, editable: bool }

fn grid_fire(ctx: *void) -> err {
    let f = back_of[GridFire](ctx)
    let fired = widget.fire_change[GridEvent](f.change, f.event)
    if fired != ok || f.to.key == 0u64 || mem.address_of(f.to.runtime) == 0usize { ret fired }
    ret control.focus_to_fire(ctx_of(&f.to))
}

fn grid_press(ctx: *void, gesture: widget.Gesture) -> err {
    let p = back_of[GridPress](ctx)
    switch gesture {
    case .Tap as at:
        if widget.modifiers(p.move.to.runtime).shift { ret grid_fire(ctx_of(&p.extend)) }
        ret grid_fire(ctx_of(&p.move))
    case .DoubleTap as at:
        if p.editable { ret grid_fire(ctx_of(&p.edit)) }
        ret ok
    default:
        ret ok
    }
}

fn grid_typed(ctx: *void, value: str) -> err {
    let f = back_of[GridFire](ctx)
    var event = f.event
    event.next.len = value.len
    event.text = value
    ret widget.fire_change[GridEvent](f.change, event)
}

type GridInput = struct { state: GridState, source: GridSource, change: widget.Change[GridEvent] }

fn grid_input(ctx: *void, event: input.Event) -> err {
    let g = back_of[GridInput](ctx)
    if g.state.disabled { ret ok }
    switch event {
    case .Text as t:
        if t.text.len == 0usize { ret ok }
        let value = g.source.cell(g.source.ctx, g.state.row, g.state.column)
        if value.kind != .Text || value.read_only { ret ok }
        var next = g.state
        next.editing = true
        next.len = t.text.len
        ret widget.fire_change[GridEvent](g.change, GridEvent { kind: .Replace, row: g.state.row, column: g.state.column, next: next, text: t.text })
    default:
        ret ok
    }
}

// The grid's keys: in navigation mode the arrows, Home and End (with Ctrl, the
// grid's first and last cell), Page Up and Page Down (`page` rows) move the
// active cell, with Shift extending the range; Tab wraps by cell; Ctrl+A selects
// all; F8 visits the next invalid cell; Enter or F2 edits; Escape drops the
// range. In edit mode the editor keeps the arrows; Enter and Tab commit and move,
// Escape cancels.
type GridKeys = struct { state: GridState, rows: usize, columns: usize, page: usize, source: GridSource, arena: *mem.Arena, runtime: *widget.Runtime, change: widget.Change[GridEvent], offset: f32, row_extent: f32, body_height: f32, scrolled: widget.Change[f32] }

// Fire one grid event, then reveal its active row with the smallest scroll.
fn grid_key_event(g: *GridKeys, event: GridEvent) -> err {
    let fired = widget.fire_change[GridEvent](g.change, event)
    if fired != ok || !(g.body_height > 0.0) || !(g.row_extent > 0.0) { ret fired }
    let top = f32(event.next.row) * g.row_extent
    let bottom = top + g.row_extent
    var next = g.offset
    if top < next { next = top }
    if bottom > next + g.body_height { next = bottom - g.body_height }
    var high = f32(g.rows) * g.row_extent - g.body_height
    if high < 0.0 { high = 0.0 }
    if next < 0.0 { next = 0.0 }
    if next > high { next = high }
    if next == g.offset { ret ok }
    ret widget.fire_change[f32](g.scrolled, next)
}

fn grid_copy_text(a: *mem.Arena, source: GridSource, s: GridState) -> (str, err) {
    var row_lo = s.row
    var row_hi = s.anchor_row
    var column_lo = s.column
    var column_hi = s.anchor_column
    if row_lo > row_hi {
        row_lo = s.anchor_row
        row_hi = s.row
    }
    if column_lo > column_hi {
        column_lo = s.anchor_column
        column_hi = s.column
    }
    var size = row_hi - row_lo
    size += (row_hi - row_lo + 1usize) * (column_hi - column_lo)
    var r = row_lo
    while r <= row_hi {
        var c = column_lo
        while c <= column_hi {
            size += source.cell(source.ctx, r, c).text.len
            c += 1usize
        }
        r += 1usize
    }
    if size == 0usize { ret ("", ok) }
    let (out, out_error) = mem.alloc[u8](a, size)
    if out_error != ok { ret ("", TooLarge) }
    var n = 0usize
    r = row_lo
    while r <= row_hi {
        if r > row_lo {
            out[n] = 10u8
            n += 1usize
        }
        var c = column_lo
        while c <= column_hi {
            if c > column_lo {
                out[n] = 9u8
                n += 1usize
            }
            let value = source.cell(source.ctx, r, c).text
            var i = 0usize
            while i < value.len {
                out[n] = value[i]
                n += 1usize
                i += 1usize
            }
            c += 1usize
        }
        r += 1usize
    }
    ret (out[0usize..n], ok)
}

fn grid_key(ctx: *void, k: input.KeyEvent) -> err {
    let g = back_of[GridKeys](ctx)
    if g.rows == 0usize || g.state.disabled { ret ok }
    let code = widget.key_code(k.key.physical)
    let s = g.state
    var next = s
    var kind: GridEventKind = .Move
    if s.editing {
        if code == 27u32 {
            kind = .Cancel
        } else if code == 13u32 {
            kind = .Commit
            if k.modifiers.shift {
                if s.row > 0usize { next.row = s.row - 1usize }
            } else if s.row + 1usize < g.rows { next.row = s.row + 1usize }
        } else if code == 9u32 {
            kind = .Commit
            var flat = s.row * g.columns + s.column
            let count = g.rows * g.columns
            if k.modifiers.shift { flat = (flat + count - 1usize) % count } else { flat = (flat + 1usize) % count }
            next.row = flat / g.columns
            next.column = flat % g.columns
        } else {
            ret ok
        }
        next.editing = false
        next.anchor_row = next.row
        next.anchor_column = next.column
        ret grid_key_event(g, GridEvent { kind: kind, row: s.row, column: s.column, next: next, text: "" })
    }
    let command = k.modifiers.control || k.modifiers.meta
    let value = g.source.cell(g.source.ctx, s.row, s.column)
    if command && code == 67u32 {
        let (text, text_error) = grid_copy_text(g.arena, g.source, s)
        if text_error != ok { ret text_error }
        ret widget.clipboard_set(g.runtime, text)
    }
    if command && code == 86u32 {
        let (text, text_error) = widget.clipboard_get(g.runtime, g.arena)
        if text_error != ok { ret text_error }
        ret grid_key_event(g, GridEvent { kind: .Paste, row: s.row, column: s.column, next: next, text: text })
    }
    if command && code == 90u32 { ret grid_key_event(g, GridEvent { kind: .Undo, row: s.row, column: s.column, next: next, text: "" }) }
    if command && (code == 68u32 || code == 13u32) { ret grid_key_event(g, GridEvent { kind: .FillDown, row: s.row, column: s.column, next: next, text: "" }) }
    if code == 46u32 { ret grid_key_event(g, GridEvent { kind: .Clear, row: s.row, column: s.column, next: next, text: "" }) }
    if code == 13u32 || code == 113u32 {
        if value.read_only { ret ok }
        if value.kind == .Select || value.kind == .Date { ret grid_key_event(g, GridEvent { kind: .Open, row: s.row, column: s.column, next: next, text: "" }) }
        if value.kind != .Text { ret ok }
        next.editing = true
        ret grid_key_event(g, GridEvent { kind: .Edit, row: s.row, column: s.column, next: next, text: "" })
    }
    var r = s.row
    var c = s.column
    if code == 9u32 {
        var flat = r * g.columns + c
        let count = g.rows * g.columns
        if k.modifiers.shift { flat = (flat + count - 1usize) % count } else { flat = (flat + 1usize) % count }
        r = flat / g.columns
        c = flat % g.columns
    }
    if code == 65u32 && (k.modifiers.control || k.modifiers.meta) {
        next.row = g.rows - 1usize
        next.column = g.columns - 1usize
        next.anchor_row = 0usize
        next.anchor_column = 0usize
        ret grid_key_event(g, GridEvent { kind: .Extend, row: s.row, column: s.column, next: next, text: "" })
    }
    if code == 32u32 && k.modifiers.shift {
        next.column = g.columns - 1usize
        next.anchor_row = s.row
        next.anchor_column = 0usize
        ret grid_key_event(g, GridEvent { kind: .Extend, row: s.row, column: s.column, next: next, text: "" })
    }
    if code == 32u32 && command {
        next.row = g.rows - 1usize
        next.anchor_row = 0usize
        next.anchor_column = s.column
        ret grid_key_event(g, GridEvent { kind: .Extend, row: s.row, column: s.column, next: next, text: "" })
    }
    if code == 32u32 && value.kind == .Checkbox && !value.read_only { ret grid_key_event(g, GridEvent { kind: .Toggle, row: s.row, column: s.column, next: next, text: "" }) }
    if code == 40u32 && k.modifiers.alt && (value.kind == .Select || value.kind == .Date) && !value.read_only { ret grid_key_event(g, GridEvent { kind: .Open, row: s.row, column: s.column, next: next, text: "" }) }
    if code == 119u32 {
        let count = g.rows * g.columns
        var i = 1usize
        while i <= count {
            let flat = (s.row * g.columns + s.column + i) % count
            let target_row = flat / g.columns
            let target_column = flat % g.columns
            if g.source.cell(g.source.ctx, target_row, target_column).message.len > 0usize {
                next.row = target_row
                next.column = target_column
                next.anchor_row = target_row
                next.anchor_column = target_column
                ret grid_key_event(g, GridEvent { kind: .Move, row: s.row, column: s.column, next: next, text: "" })
            }
            i += 1usize
        }
        ret ok
    }
    if code == 38u32 && r > 0usize { r -= 1usize }
    if code == 40u32 && r + 1usize < g.rows { r += 1usize }
    if code == 37u32 && c > 0usize { c -= 1usize }
    if code == 39u32 && c + 1usize < g.columns { c += 1usize }
    if code == 36u32 {
        c = 0usize
        if k.modifiers.control { r = 0usize }
    }
    if code == 35u32 {
        c = g.columns - 1usize
        if k.modifiers.control { r = g.rows - 1usize }
    }
    if code == 33u32 {
        if r > g.page { r -= g.page } else { r = 0usize }
    }
    if code == 34u32 {
        r += g.page
        if r + 1usize > g.rows { r = g.rows - 1usize }
    }
    let moving = code == 9u32 || code == 27u32 || (code >= 33u32 && code <= 40u32)
    if !moving { ret ok }
    next.row = r
    next.column = c
    if k.modifiers.shift && code != 27u32 {
        kind = .Extend
    } else {
        next.anchor_row = r
        next.anchor_column = c
    }
    ret grid_key_event(g, GridEvent { kind: kind, row: s.row, column: s.column, next: next, text: "" })
}

fn span_of(a: usize, b: usize) -> usize {
    if a > b { ret a - b + 1usize }
    ret b - a + 1usize
}

fn within(v: usize, a: usize, b: usize) -> bool {
    ret (v >= a && v <= b) || (v >= b && v <= a)
}

// What `data_grid_of` hands its table: the caller's source, state and change.
// (D1505) `fade_row` and `fade_column` name the cell whose value is fading in
// at `fade_share` (1: none).
type GridBuild = struct { source: GridSource, t: *const control.Theme, state: GridState, change: widget.Change[GridEvent], holder: widget.Key, key: widget.Key, columns: usize, fade_row: usize, fade_column: usize, fade_share: f32 }

// (D1505) A grid's edit, kept on the grid: whether it was editing last frame,
// which cell, its text then (64 bytes at most), and the fade of a changed value.
type GridFade = struct { editing: bool, row: usize, column: usize, text: [64]u8, text_len: usize, fading: bool, fade_row: usize, fade_column: usize, since: i64 }

// (D1505, docs/ux/components/DataGrid, motion) The cell whose edit just ended
// with a new value fades it in over `duration-short-2`; reduced motion shows it
// at once. Answers the cell and the share.
fn grid_fade(t: *const control.Theme, key: widget.Key, source: GridSource, state: GridState) -> (usize, usize, f32) {
    if mem.address_of(t.runtime) == 0usize { ret (0usize, 0usize, 1.0) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (0usize, 0usize, 1.0) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (0usize, 0usize, 1.0) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: GridFade = zero
    let (fade, _, fade_error) = widget.state[GridFade](&build, key + 1048613u64, fresh)
    if fade_error != ok { ret (0usize, 0usize, 1.0) }
    let now = widget.frame_time(t.runtime).nanos
    if fade.editing && !state.editing && fade.row < source.count(source.ctx) {
        let after = source.cell(source.ctx, fade.row, fade.column).text
        let before = fade.text[0usize..fade.text_len]
        var same = after.len == before.len
        var k = 0usize
        while same && k < after.len {
            if after[k] != before[k] { same = false }
            k += 1usize
        }
        if !same && !t.tokens.motion.reduced {
            fade.fading = true
            fade.fade_row = fade.row
            fade.fade_column = fade.column
            fade.since = now
        }
    }
    if state.editing && !fade.editing && state.row < source.count(source.ctx) {
        let was = source.cell(source.ctx, state.row, state.column).text
        var n = 0usize
        while n < was.len && n < 64usize {
            fade.text[n] = was[n]
            n += 1usize
        }
        fade.text_len = n
        fade.row = state.row
        fade.column = state.column
    }
    fade.editing = state.editing
    if !fade.fading { ret (0usize, 0usize, 1.0) }
    let span = i64(t.tokens.durations.short2) * 1000000i64
    if span <= 0i64 || now - fade.since >= span {
        fade.fading = false
        ret (0usize, 0usize, 1.0)
    }
    widget.request_animation_frame(t.runtime)
    ret (fade.fade_row, fade.fade_column, animation.ease(.EaseInOut, f32(now - fade.since) / f32(span)))
}

fn grid_count(ctx: *void) -> usize {
    let b = back_of[GridBuild](ctx)
    ret b.source.count(b.source.ctx)
}

fn grid_row_key(ctx: *void, index: usize) -> widget.Key {
    ret 0u64
}

// One cell: filling it, a 2 wide bar at its start (`primary` when dirty), then
// 10 in an 18 `error` icon when invalid and the `body-medium` value in
// `on-surface` (`on-surface-variant` read only), under a 2px `error` inset
// outline when invalid; in a range of more than one cell it is
// `primary-container` with `on-primary-container` content. A tap moves the
// active cell here and takes the grid's focus.
fn grid_cell(ctx: *void, a: *mem.Arena, index: usize, at: usize, out: *widget.Node) -> err {
    let b = back_of[GridBuild](ctx)
    let t = b.t
    let s = b.state
    let value = b.source.cell(b.source.ctx, index, at)
    let cell_key = b.key + 1024u64 + u64(index * b.columns + at)
    let cell_state = control.control_state(t, cell_key, true, false)
    let ranged = span_of(s.row, s.anchor_row) * span_of(s.column, s.anchor_column) > 1usize && within(index, s.row, s.anchor_row) && within(at, s.column, s.anchor_column)
    let invalid = value.message.len > 0usize
    var ink = style.color(t.tokens, .OnSurface)
    if value.read_only { ink = style.color(t.tokens, .OnSurfaceVariant) }
    if ranged { ink = style.color(t.tokens, .OnPrimaryContainer) }
    if s.disabled { ink = control.with_alpha(style.color(t.tokens, .OnSurface), t.tokens.states.disabled_content) }
    // (D1505) An edited value fades in.
    if b.fade_share < 1.0 && index == b.fade_row && at == b.fade_column { ink = control.with_alpha(ink, ink.alpha * b.fade_share) }
    let (inner, inner_error) = mem.alloc[widget.Node](a, 6usize)
    if inner_error != ok { ret TooLarge }
    var n = 0usize
    if invalid {
        var mark = control.icon_options()
        mark.size = t.tokens.sizes.icon_sm
        mark.color = .Error
        let (icon, icon_error) = control.icon_of(a, 0u64, t, .Alert, mark)
        if icon_error != ok { ret icon_error }
        inner[n] = icon
        n += 1usize
    }
    if value.kind == .Checkbox {
        var box_style = control.sized_style(18.0, 18.0)
        box_style.radius = 2.0
        var edge = style.color(t.tokens, .OnSurfaceVariant)
        if value.checked { edge = style.color(t.tokens, .Primary) }
        if s.disabled || value.read_only { edge = control.with_alpha(style.color(t.tokens, .OnSurface), t.tokens.states.disabled_content) }
        box_style.border = style.Border { width: 2.0, color: edge }
        let (ticks, ticks_error) = mem.alloc[widget.Node](a, 1usize)
        if ticks_error != ok { ret TooLarge }
        var tick_count = 0usize
        if value.checked {
            box_style.background = paint.Brush { Solid: edge }
            var tick_ink = style.color(t.tokens, .OnPrimary)
            if s.disabled || value.read_only { tick_ink = style.color(t.tokens, .Background) }
            let (mark, mark_error) = control.mark_glyph(a, tick_ink, .Check, 14.0)
            if mark_error != ok { ret mark_error }
            ticks[0usize] = mark
            tick_count = 1usize
        }
        inner[n] = widget.aligned(0u64, .Center, .Center, box_style, ticks[0usize..tick_count])
        n += 1usize
    } else {
        var caption = control.text_options()
        caption.role = .BodyMedium
        caption.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, value.text, t, caption, ink)
        if said_error != ok { ret said_error }
        inner[n] = said
        n += 1usize
        if value.kind == .Select || value.kind == .Date {
            var spacer = style.defaults()
            spacer.width = style.Length { Flex: 1.0 }
            inner[n] = widget.box(0u64, spacer, zero)
            n += 1usize
            let (icon, icon_error) = control.icon_square(a, ink, .ChevronDown, 16.0)
            if icon_error != ok { ret icon_error }
            inner[n] = icon
            n += 1usize
        }
    }
    if value.saving {
        var spacer = style.defaults()
        spacer.width = style.Length { Flex: 1.0 }
        inner[n] = widget.box(0u64, spacer, zero)
        n += 1usize
        let (ring, ring_error) = control.progress_ring(a, cell_key + 2000000u64, t, "Saving", 0.0, true, t.tokens.sizes.icon_sm)
        if ring_error != ok { ret ring_error }
        inner[n] = ring
        n += 1usize
    }
    let flat = style.Length { Px: 0.0 }
    var body_style = style.defaults()
    body_style.width = style.Length { Flex: 1.0 }
    body_style.padding = style.EdgeLengths { left: style.Length { Px: 10.0 }, top: flat, right: style.Length { Px: 12.0 }, bottom: flat }
    var body_main: ui_layout.MainAlign = .Start
    if value.kind == .Checkbox { body_main = .Center }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret TooLarge }
    var bar = style.defaults()
    bar.width = style.Length { Px: t.tokens.sizes.outline_focused }
    if value.dirty { bar.background = paint.Brush { Solid: style.color(t.tokens, .Primary) } }
    parts[0usize] = widget.box(0u64, bar, zero)
    parts[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: body_main, cross: .Center, gap: 4.0 }, body_style, inner[0usize..n])
    var cell_style = style.defaults()
    cell_style.width = style.Length { Percent: 100.0 }
    cell_style.height = style.Length { Percent: 100.0 }
    if ranged { cell_style.background = paint.Brush { Solid: style.color(t.tokens, .PrimaryContainer) } }
    if !ranged && cell_state.hovered { cell_style.background = paint.Brush { Solid: style.layer(style.color(t.tokens, .Surface), style.color(t.tokens, .OnSurface), control.state_opacity(t, cell_state)) } }
    if invalid { cell_style.border = style.Border { width: t.tokens.sizes.outline_focused, color: style.color(t.tokens, .Error) } }
    let (lined, lined_error) = mem.alloc[widget.Node](a, 1usize)
    if lined_error != ok { ret TooLarge }
    lined[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, cell_style, parts[0usize..2usize])
    var next = s
    next.row = index
    next.column = at
    next.anchor_row = index
    next.anchor_column = at
    next.editing = false
    let (presses, presses_error) = mem.alloc[GridPress](a, 1usize)
    if presses_error != ok { ret TooLarge }
    var editing = next
    editing.editing = true
    var extended = s
    extended.row = index
    extended.column = at
    extended.editing = false
    let focus = control.FocusTo { runtime: t.runtime, key: b.holder }
    var tap_kind: GridEventKind = .Move
    if value.kind == .Checkbox && !value.read_only { tap_kind = .Toggle }
    // (D1402) On touch a tap asks to edit the row in a sheet.
    if density_of(t) == 2usize && tap_kind == .Move && !s.disabled { tap_kind = .EditRow }
    presses[0usize] = GridPress {
        move: GridFire { event: GridEvent { kind: tap_kind, row: index, column: at, next: next, text: "" }, change: b.change, to: focus },
        extend: GridFire { event: GridEvent { kind: .Extend, row: s.row, column: s.column, next: extended, text: "" }, change: b.change, to: focus },
        edit: GridFire { event: GridEvent { kind: .Edit, row: index, column: at, next: editing, text: "" }, change: b.change, to: focus },
        editable: value.kind == .Text && !value.read_only && !s.disabled
    }
    let (tapped, tapped_error) = mem.alloc[widget.Node](a, 1usize)
    if tapped_error != ok { ret TooLarge }
    var fill = style.defaults()
    fill.width = style.Length { Percent: 100.0 }
    fill.height = style.Length { Percent: 100.0 }
    tapped[0usize] = widget.region(cell_key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&presses[0usize]), invoke: grid_press }, gestures: 1u8 | 4u8, enabled: !s.disabled, focusable: false }, fill, lined[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.value = value.text
    if value.kind == .Checkbox {
        sem.role = 4u8
        sem.actions = accessibility.ACTION_PRESS
        if value.checked {
            sem.states = sem.states | accessibility.STATE_CHECKED
            sem.value = "Checked"
        } else { sem.value = "Not checked" }
    }
    if value.read_only {
        sem.states = accessibility.STATE_READ_ONLY
        sem.hint = "Read only"
    }
    if value.dirty { sem.hint = "Edited" }
    if invalid {
        sem.states = sem.states | accessibility.STATE_INVALID
        sem.hint = value.message
    }
    if ranged { sem.states = sem.states | accessibility.STATE_SELECTED }
    let made = widget.semantics(0u64, sem, fill, tapped[0usize..1usize])
    if !invalid {
        *out = made
        ret ok
    }
    let active = index == s.row && at == s.column
    let active_state = control.control_state(t, b.holder, true, false)
    let shown = overlay.tooltip_wanted(t, cell_key) || (active && active_state.focused)
    let (tip, tip_error) = overlay.tooltip(a, cell_key + 1000000u64, t, cell_key, value.message, shown)
    if tip_error != ok { ret tip_error }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
    if layers_error != ok { ret TooLarge }
    layers[0usize] = made
    layers[1usize] = tip
    *out = widget.stack(0u64, style.defaults(), layers[0usize..2usize])
    ret ok
}

// (D1382) The sum of a grid's selected range when every filled cell in it reads
// as a number ("1,234", "-5", "2.5"), with at least one; whether all were whole.
fn grid_sum(source: GridSource, state: GridState) -> (f64, bool, bool) {
    var at_row = state.row
    var last_row = state.anchor_row
    if at_row > last_row {
        at_row = state.anchor_row
        last_row = state.row
    }
    var first_column = state.column
    var last_column = state.anchor_column
    if first_column > last_column {
        first_column = state.anchor_column
        last_column = state.column
    }
    var total: f64 = 0.0
    var any = false
    var whole = true
    while at_row <= last_row {
        var column = first_column
        while column <= last_column {
            let text = source.cell(source.ctx, at_row, column).text
            if text.len > 0usize {
                let (value, integral, read) = read_number(text)
                if !read { ret (0.0, false, false) }
                total += value
                if !integral { whole = false }
                any = true
            }
            column += 1usize
        }
        at_row += 1usize
    }
    ret (total, any, whole)
}

// (D1382) A plain number: an optional minus, digits with optional thousands
// commas, and an optional fraction after a point; whether it had no fraction.
fn read_number(text: str) -> (f64, bool, bool) {
    var at = 0usize
    var negative = false
    if at < text.len && text[at] == 45u8 {
        negative = true
        at += 1usize
    }
    var value: f64 = 0.0
    var digits = 0usize
    while at < text.len && ((text[at] >= 48u8 && text[at] <= 57u8) || (text[at] == 44u8 && digits > 0usize)) {
        if text[at] != 44u8 {
            value = value * 10.0 + f64(text[at] - 48u8)
            digits += 1usize
        }
        at += 1usize
    }
    var integral = true
    if at < text.len && text[at] == 46u8 {
        integral = false
        at += 1usize
        var scale: f64 = 0.1
        while at < text.len && text[at] >= 48u8 && text[at] <= 57u8 {
            value += scale * f64(text[at] - 48u8)
            scale = scale * 0.1
            digits += 1usize
            at += 1usize
        }
    }
    if digits == 0usize || at != text.len { ret (0.0, false, false) }
    if negative { value = 0.0 - value }
    ret (value, integral, true)
}

// (D1382) A sum with thousands commas (`write_grouped`): whole, or to two places.
fn write_sum(out: []u8, value: f64, whole: bool) -> usize {
    var n = 0usize
    var v = value
    if v < 0.0 && out.len > 0usize {
        out[0usize] = 45u8
        n = 1usize
        v = 0.0 - v
    }
    var cents = u64(v * 100.0 + 0.5)
    if whole { cents = u64(v + 0.5) * 100u64 }
    n += write_grouped(out[n..out.len], usize(cents / 100u64), 44u8)
    if !whole && n + 3usize <= out.len {
        let part = cents % 100u64
        out[n] = 46u8
        out[n + 1usize] = 48u8 + u8(part / 10u64)
        out[n + 2usize] = 48u8 + u8(part % 10u64)
        n += 3usize
    }
    ret n
}

// "1 error", "3 errors", "2 cells selected": a count and its noun.
fn count_words(a: *mem.Arena, count: usize, one: str, many: str) -> (str, err) {
    let (said, said_error) = mem.alloc[u8](a, 48usize)
    if said_error != ok { ret ("", TooLarge) }
    var n = control.write_i64(said, i64(count))
    var noun = many
    if count == 1usize { noun = one }
    n += control.copy_text(said[n..48usize], noun)
    ret (said[0usize..n], ok)
}

fn saving_words(a: *mem.Arena, count: usize) -> (str, err) {
    let (said, said_error) = mem.alloc[u8](a, 56usize)
    if said_error != ok { ret ("", TooLarge) }
    var n = control.copy_text(said, "Saving ")
    n += control.write_i64(said[n..56usize], i64(count))
    var noun = " changes"
    if count == 1usize { noun = " change" }
    n += control.copy_text(said[n..56usize], noun)
    ret (said[0usize..n], ok)
}

// v2 (D984, docs/ux/components/DataGrid): the data grid's core over the
// caller's `state` (see `GridState`, `GridEvent`). The D980 dense frame (40
// header, `extent` rows -- 32 at 0 -- with the 40 wide row numbers and grid lines
// both ways) holds the source's cells, drawn by `grid_cell`. One active cell,
// ringed with an inset 3px `focus-ring`, is the grid's one focusable element
// (keyed `key + 1`), so the focus stays with it as it moves; the grid's scope
// takes every key (`grid_key`). In edit mode the active cell's editor (keyed
// `key + 2`) stands over it in a modal layer that takes the focus: a
// `body-medium` field on `surface-container-highest` inside a 2px `primary`
// inset outline, caret `primary`, 12 in, editing the caller's `draft` (its
// first `state.len` bytes); a press outside commits. Under the grid a 40
// status bar, 12 in, says the error count in `error` after an 18 `error` icon
// and, for a range, "N cells selected" in `body-medium` `on-surface-variant`.
// Every change reaches `change` as a `GridEvent` carrying the next state.
// (D1284) `grid_paste_size` and `grid_paste_cell` read a Paste's text.
// (D1402) On touch a tapped row reports `EditRow`, and `grid_row_sheet` edits it.
// (D1505) An edited value fades in (`grid_fade`).
// ponytail: the model's mutation and undo are the caller's.
fn data_grid_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, columns: []const Column, source: GridSource, state: GridState, draft: []u8, change: widget.Change[GridEvent], extent: f32, offset: f32, scrolled: widget.Change[f32], height: f32) -> (widget.Node, err) {
    if columns.len == 0usize || columns.len > 60usize { ret (zero, TooLarge) }
    var row_extent = extent
    if !(row_extent > 0.0) { row_extent = 32.0 }
    let total = source.count(source.ctx)
    let (builds, builds_error) = mem.alloc[GridBuild](a, 1usize)
    if builds_error != ok { ret (zero, TooLarge) }
    let (fade_row, fade_column, fade_share) = grid_fade(t, key, source, state)
    builds[0usize] = GridBuild { source: source, t: t, state: state, change: change, holder: key + 1u64, key: key, columns: columns.len, fade_row: fade_row, fade_column: fade_column, fade_share: fade_share }
    let table_source = TableSource { ctx: ctx_of(&builds[0usize]), count: grid_count, key: grid_row_key, cell: grid_cell }
    let (column_menus, column_menus_error) = mem.alloc[GridColumnMenu](a, 1usize)
    if column_menus_error != ok { ret (zero, TooLarge) }
    column_menus[0usize] = GridColumnMenu { state: state, change: change }
    var none: [1]widget.Key = zero
    var no_selection: TableOptions = zero
    let (table_node, table_error) = tabulated(a, key + 16u64, t, label, columns, table_source, none[0usize..0usize], columns.len, false, widget.Change[usize] { ctx: ctx_of(&column_menus[0usize]), invoke: grid_column_menu }, zero, zero, zero, row_extent, offset, scrolled, height - 40.0, 30u8, true, no_selection)
    if table_error != ok { ret (zero, table_error) }
    var width: f32 = 40.0
    var x: f32 = 40.0
    var c = 0usize
    while c < columns.len {
        if c < state.column { x += columns[c].width }
        width += columns[c].width
        c += 1usize
    }
    let active_w = control.max_zero(columns[state.column].width - t.tokens.sizes.divider)
    let active_h = row_extent - t.tokens.sizes.divider
    let grid_height = height - 40.0
    var y = 40.0 + f32(state.row) * row_extent - offset
    if y > grid_height - active_h { y = grid_height - active_h }
    if y < 40.0 { y = 40.0 }
    // The active cell: its ring, and the focusable holder inside a clip its
    // size, so the runtime's ring lies inside it too.
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    var fill = style.defaults()
    fill.width = style.Length { Percent: 100.0 }
    fill.height = style.Length { Percent: 100.0 }
    control.focus_look(t)
    let (inputs, inputs_error) = mem.alloc[GridInput](a, 1usize)
    if inputs_error != ok { ret (zero, TooLarge) }
    inputs[0usize] = GridInput { state: state, source: source, change: change }
    held[0usize] = widget.button(key + 1u64, widget.Button { action: widget.Action { ctx: ctx_of(&inputs[0usize]), invoke: grid_input }, enabled: !state.disabled }, fill, zero)
    var ring = control.sized_style(active_w, active_h)
    ring.overflow = .Clip
    if !state.disabled { ring.border = style.Border { width: t.tokens.metrics.focus_ring, color: style.color(t.tokens, .FocusRing) } }
    let (ringed, ringed_error) = mem.alloc[widget.Node](a, 1usize)
    if ringed_error != ok { ret (zero, TooLarge) }
    ringed[0usize] = widget.box(0u64, ring, held[0usize..1usize])
    let (layers, layers_error) = mem.alloc[widget.Node](a, 5usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = table_node
    layers[1usize] = widget.positioned(0u64, x, y, style.defaults(), ringed[0usize..1usize])
    // Row numbers are direct selection targets. Keep their hit layer clipped to
    // the scrolling body so a partial first row never covers the sticky header.
    let body_height = control.max_zero(grid_height - 40.0)
    let (first_row, visible_rows) = widget.visible_range(offset, body_height, total, row_extent)
    let (row_fires, row_fires_error) = mem.alloc[GridFire](a, visible_rows)
    if row_fires_error != ok { ret (zero, TooLarge) }
    let (row_taps, row_taps_error) = mem.alloc[widget.Submit](a, visible_rows)
    if row_taps_error != ok { ret (zero, TooLarge) }
    let (row_regions, row_regions_error) = mem.alloc[widget.Node](a, visible_rows)
    if row_regions_error != ok { ret (zero, TooLarge) }
    let (row_hits, row_hits_error) = mem.alloc[widget.Node](a, visible_rows)
    if row_hits_error != ok { ret (zero, TooLarge) }
    var visible = 0usize
    while visible < visible_rows {
        let row_index = first_row + visible
        var selected = state
        selected.row = row_index
        selected.column = columns.len - 1usize
        selected.anchor_row = row_index
        selected.anchor_column = 0usize
        selected.editing = false
        row_fires[visible] = GridFire { event: GridEvent { kind: .Extend, row: state.row, column: state.column, next: selected, text: "" }, change: change, to: control.FocusTo { runtime: t.runtime, key: key + 1u64 } }
        row_taps[visible] = widget.Submit { ctx: ctx_of(&row_fires[visible]), invoke: grid_fire }
        var hit_style = control.sized_style(40.0, row_extent)
        row_regions[visible] = widget.region(0u64, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&row_taps[visible]), invoke: control.press_tap }, gestures: 1u8, enabled: !state.disabled, focusable: false }, hit_style, zero)
        row_hits[visible] = widget.positioned(0u64, 0.0, f32(row_index) * row_extent - offset, style.defaults(), row_regions[visible..visible + 1usize])
        visible += 1usize
    }
    var row_hit_style = control.sized_style(40.0, body_height)
    row_hit_style.overflow = .Clip
    let (row_hit_stack, row_hit_stack_error) = mem.alloc[widget.Node](a, 1usize)
    if row_hit_stack_error != ok { ret (zero, TooLarge) }
    row_hit_stack[0usize] = widget.stack(0u64, row_hit_style, row_hits)
    layers[2usize] = widget.positioned(0u64, 0.0, 40.0, style.defaults(), row_hit_stack[0usize..1usize])
    var layer_count = 3usize
    if state.menu_open && state.menu_column < columns.len && !state.disabled {
        let (menu_actions, menu_actions_error) = mem.alloc[GridMenuActions](a, 1usize)
        if menu_actions_error != ok { ret (zero, TooLarge) }
        var closed = state
        closed.menu_open = false
        var selected = closed
        if total > 0usize {
            selected.row = total - 1usize
            selected.column = state.menu_column
            selected.anchor_row = 0usize
            selected.anchor_column = state.menu_column
            selected.editing = false
        }
        let focus = control.FocusTo { runtime: t.runtime, key: key + 1u64 }
        menu_actions[0usize] = GridMenuActions {
            selected: false,
            select: GridFire { event: GridEvent { kind: .Extend, row: state.row, column: state.column, next: selected, text: "" }, change: change, to: focus },
            dismiss: GridFire { event: GridEvent { kind: .Menu, row: state.row, column: state.column, next: closed, text: "" }, change: change, to: focus }
        }
        let select_action = widget.Submit { ctx: ctx_of(&menu_actions[0usize]), invoke: grid_menu_select }
        let dismiss_action = widget.Submit { ctx: ctx_of(&menu_actions[0usize]), invoke: grid_menu_dismiss }
        let (commands, commands_error) = mem.alloc[overlay.MenuCommand](a, 1usize)
        if commands_error != ok { ret (zero, TooLarge) }
        commands[0usize] = overlay.menu_command("Select column", select_action)
        commands[0usize].enabled = total > 0usize
        let (menu_node, menu_error) = overlay.menu_of(a, key + 8u64, t, key + 17u64 + u64(state.menu_column), "Column options", commands, true, &dismiss_action)
        if menu_error != ok { ret (zero, menu_error) }
        layers[layer_count] = menu_node
        layer_count += 1usize
    }
    if state.editing && !state.disabled {
        let (fires, fires_error) = mem.alloc[GridFire](a, 6usize)
        if fires_error != ok { ret (zero, TooLarge) }
        var committed = state
        committed.editing = false
        if state.row + 1usize < total { committed.row = state.row + 1usize }
        committed.anchor_row = committed.row
        committed.anchor_column = committed.column
        let no_focus = control.FocusTo { runtime: t.runtime, key: 0u64 }
        fires[0usize] = GridFire { event: GridEvent { kind: .Commit, row: state.row, column: state.column, next: committed, text: "" }, change: change, to: no_focus }
        fires[1usize] = GridFire { event: GridEvent { kind: .Type, row: state.row, column: state.column, next: state, text: "" }, change: change, to: no_focus }
        // The modal overlay's own Escape is its dismiss, a commit; the editor's scope takes Enter and Escape first (commit, cancel).
        var cancelled = state
        cancelled.editing = false
        cancelled.anchor_row = state.row
        cancelled.anchor_column = state.column
        fires[2usize] = GridFire { event: GridEvent { kind: .Cancel, row: state.row, column: state.column, next: cancelled, text: "" }, change: change, to: no_focus }
        // Tab and Shift+Tab commit and walk the cells in reading order, wrapping; Shift+Enter commits and goes up a row.
        var forward = committed
        var backward = committed
        var upward = committed
        if columns.len > 0usize && total > 0usize {
            let flat = state.row * columns.len + state.column
            let count = total * columns.len
            let after = (flat + 1usize) % count
            let before = (flat + count - 1usize) % count
            forward.row = after / columns.len
            forward.column = after % columns.len
            backward.row = before / columns.len
            backward.column = before % columns.len
        }
        upward.row = state.row
        if state.row > 0usize { upward.row = state.row - 1usize }
        forward.anchor_row = forward.row
        forward.anchor_column = forward.column
        backward.anchor_row = backward.row
        backward.anchor_column = backward.column
        upward.anchor_row = upward.row
        upward.anchor_column = upward.column
        fires[3usize] = GridFire { event: GridEvent { kind: .Commit, row: state.row, column: state.column, next: forward, text: "" }, change: change, to: no_focus }
        fires[4usize] = GridFire { event: GridEvent { kind: .Commit, row: state.row, column: state.column, next: backward, text: "" }, change: change, to: no_focus }
        fires[5usize] = GridFire { event: GridEvent { kind: .Commit, row: state.row, column: state.column, next: upward, text: "" }, change: change, to: no_focus }
        let (editor_keys, editor_keys_error) = mem.alloc[widget.Shortcut](a, 3usize)
        if editor_keys_error != ok { ret (zero, TooLarge) }
        var shifted: input.Modifiers = zero
        shifted.shift = true
        editor_keys[0usize] = widget.Shortcut { key: 9u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&fires[3usize]), invoke: grid_fire } }
        editor_keys[1usize] = widget.Shortcut { key: 9u32, modifiers: shifted, action: widget.Submit { ctx: ctx_of(&fires[4usize]), invoke: grid_fire } }
        editor_keys[2usize] = widget.Shortcut { key: 13u32, modifiers: shifted, action: widget.Submit { ctx: ctx_of(&fires[5usize]), invoke: grid_fire } }
        let (look, look_error) = control.text_style(a, t, .BodyMedium)
        if look_error != ok { ret (zero, look_error) }
        let line = style.text_style(t.tokens, .BodyMedium).line_height
        var editor_style = control.sized_style(active_w, active_h)
        editor_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHighest) }
        editor_style.border = style.Border { width: t.tokens.sizes.outline_focused, color: style.color(t.tokens, .Primary) }
        let sides = style.Length { Px: 12.0 }
        let ends = style.Length { Px: control.max_zero((active_h - line) * 0.5) }
        editor_style.padding = style.EdgeLengths { left: sides, top: ends, right: sides, bottom: ends }
        let (edits, edits_error) = mem.alloc[widget.Node](a, 1usize)
        if edits_error != ok { ret (zero, TooLarge) }
        edits[0usize] = widget.edit(key + 2u64, widget.Edit { buffer: draft, len: state.len, style: look, color: style.color(t.tokens, .OnSurface), selection: style.color(t.tokens, .TextSelection), change: widget.Change[str] { ctx: ctx_of(&fires[1usize]), invoke: grid_typed }, submit: zero, enabled: true, read_only: false, multiline: false, secret: false, marked: zero, caret: style.color(t.tokens, .Primary), untabbed: false, ringed: false }, editor_style)
        let (named_cell, named_cell_error) = control.named_editor(a, key + 2u64, label, "", false, editor_style, edits[0usize])
        if named_cell_error != ok { ret (zero, named_cell_error) }
        let (named, named_error) = mem.alloc[widget.Node](a, 1usize)
        if named_error != ok { ret (zero, TooLarge) }
        named[0usize] = named_cell
        edits[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: editor_keys[0usize..3usize], default_action: widget.Submit { ctx: ctx_of(&fires[0usize]), invoke: grid_fire }, cancel_action: widget.Submit { ctx: ctx_of(&fires[2usize]), invoke: grid_fire }, keys: zero }, style.defaults(), named[0usize..1usize])
        layers[layer_count] = widget.overlay(0u64, widget.Overlay { anchor: key + 1u64, placement: .TopCenter, offset: zero, modal: true, dismiss: widget.Submit { ctx: ctx_of(&fires[0usize]), invoke: grid_fire } }, style.defaults(), edits[0usize..1usize])
        layer_count += 1usize
    }
    var stack_style = control.sized_style(width, grid_height)
    stack_style.overflow = .Clip
    // The status bar.
    var errors = 0usize
    var i = 0usize
    while i < total {
        c = 0usize
        while c < columns.len {
            if source.cell(source.ctx, i, c).message.len > 0usize { errors += 1usize }
            c += 1usize
        }
        i += 1usize
    }
    let chosen = span_of(state.row, state.anchor_row) * span_of(state.column, state.anchor_column)
    let (said, said_error) = mem.alloc[widget.Node](a, 4usize)
    if said_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    var caption = control.text_options()
    caption.role = .BodyMedium
    caption.wrap = .None
    if state.saving > 0usize {
        let (words, words_error) = saving_words(a, state.saving)
        if words_error != ok { ret (zero, words_error) }
        let (saving_node, saving_error) = control.colored_text(a, key + 7u64, words, t, caption, style.color(t.tokens, .OnSurfaceVariant))
        if saving_error != ok { ret (zero, saving_error) }
        said[n] = saving_node
        n += 1usize
    }
    if errors > 0usize {
        var mark = control.icon_options()
        mark.size = t.tokens.sizes.icon_sm
        mark.color = .Error
        let (icon, icon_error) = control.icon_of(a, 0u64, t, .Alert, mark)
        if icon_error != ok { ret (zero, icon_error) }
        let (words, words_error) = count_words(a, errors, " error", " errors")
        if words_error != ok { ret (zero, words_error) }
        let (count_node, count_error) = control.colored_text(a, key + 4u64, words, t, caption, style.color(t.tokens, .Error))
        if count_error != ok { ret (zero, count_error) }
        said[n] = icon
        said[n + 1usize] = count_node
        n += 2usize
    }
    if chosen > 1usize {
        let (counted, counted_error) = count_words(a, chosen, " cell selected", " cells selected")
        if counted_error != ok { ret (zero, counted_error) }
        // (D1382, docs/ux/components/DataGrid, status bar) A range of numbers
        // adds its sum: "2 cells selected · Sum 11,244".
        var words = counted
        let (total_sum, all_numbers, whole) = grid_sum(source, state)
        if all_numbers {
            let (summed, summed_error) = mem.alloc[u8](a, counted.len + 48usize)
            if summed_error != ok { ret (zero, TooLarge) }
            var w = control.copy_text(summed, counted)
            w += control.copy_text(summed[w..summed.len], " · Sum ")
            w += write_sum(summed[w..summed.len], total_sum, whole)
            words = summed[0usize..w]
        }
        let (chosen_node, chosen_error) = control.colored_text(a, key + 5u64, words, t, caption, style.color(t.tokens, .OnSurfaceVariant))
        if chosen_error != ok { ret (zero, chosen_error) }
        said[n] = chosen_node
        n += 1usize
    }
    var bar_style = control.sized_style(width, 40.0)
    let flat = style.Length { Px: 0.0 }
    let sides = style.Length { Px: 12.0 }
    bar_style.padding = style.EdgeLengths { left: sides, top: flat, right: sides, bottom: flat }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = widget.stack(0u64, stack_style, layers[0usize..layer_count])
    var status_sem: widget.Semantics = zero
    status_sem.live = 1u8
    let (bar_nodes, bar_error) = mem.alloc[widget.Node](a, 1usize)
    if bar_error != ok { ret (zero, TooLarge) }
    bar_nodes[0usize] = widget.flex(key + 6u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, bar_style, said[0usize..n])
    parts[1usize] = widget.semantics(0u64, status_sem, style.defaults(), bar_nodes[0usize..1usize])
    let (column_node, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column_node[0usize] = widget.flex(key, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..2usize])
    let (keyed, keyed_error) = mem.alloc[GridKeys](a, 1usize)
    if keyed_error != ok { ret (zero, TooLarge) }
    var page = 1usize
    if row_extent > 0.0 && grid_height - 40.0 > row_extent { page = usize((grid_height - 40.0) / row_extent) }
    keyed[0usize] = GridKeys { state: state, rows: total, columns: columns.len, page: page, source: source, arena: a, runtime: t.runtime, change: change, offset: offset, row_extent: row_extent, body_height: body_height, scrolled: scrolled }
    ret (widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: zero, default_action: zero, cancel_action: zero, keys: widget.Change[input.KeyEvent] { ctx: ctx_of(&keyed[0usize]), invoke: grid_key } }, style.defaults(), column_node[0usize..1usize]), ok)
}

// (D1539, docs/ux/components/Table, toolbar) What a table's toolbar holds: its
// title; the search's buffer, length and change; the active filters' names, each
// removed through `unfilter` with its index, and the Clear filters action; and the
// Columns action (opening the caller's menu) when `has_columns`.
type TableToolbar = struct { title: str, query: []u8, query_len: usize, searching: widget.Change[str], filters: []const str, unfilter: widget.Change[usize], clear: widget.Submit, columns: widget.Submit, has_columns: bool }

// (D1539) Over a table, `width` wide and `control-xl` 56 tall (48 on touch), 16 in
// and 8 between: the title in `title-medium` `on-surface`, then at the end each
// active filter as an input chip (keyed `key + 16 + 2j`, its remove one above),
// a "Clear filters" text button (`key + 2`) while any stands, a 32 outlined
// "Search" field 200 wide (`key + 1`) and a "Columns" text button (`key + 3`). In
// selection mode the table's selection bar stands instead; that is the caller's
// choice of which to place.
fn table_toolbar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, bar: TableToolbar, width: f32) -> (widget.Node, err) {
    if bar.filters.len > 8usize { ret (zero, TooLarge) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, bar.filters.len + 5usize)
    let (drops, drops_error) = mem.alloc[PairRemove](a, bar.filters.len + 1usize)
    let (presses, presses_error) = mem.alloc[widget.Submit](a, bar.filters.len + 3usize)
    if parts_error != ok || drops_error != ok || presses_error != ok { ret (zero, TooLarge) }
    var heading = control.text_options()
    heading.role = .TitleMedium
    heading.wrap = .None
    let (title, title_error) = control.colored_text(a, 0u64, bar.title, t, heading, style.color(t.tokens, .OnSurface))
    if title_error != ok { ret (zero, title_error) }
    var grown = title
    grown.style.width = style.Length { Flex: 1.0 }
    parts[0usize] = grown
    var n = 1usize
    var inert: widget.Submit = zero
    presses[0usize] = inert
    var j = 0usize
    while j < bar.filters.len {
        drops[j] = PairRemove { index: j, remove: bar.unfilter }
        presses[j + 3usize] = widget.Submit { ctx: ctx_of(&drops[j]), invoke: pair_remove_fire }
        let (filter_chip, filter_chip_error) = control.chip(a, key + 16u64 + 2u64 * u64(j), t, bar.filters[j], .Input, false, &presses[0usize], &presses[j + 3usize])
        if filter_chip_error != ok { ret (zero, filter_chip_error) }
        parts[n] = filter_chip
        n += 1usize
        j += 1usize
    }
    var plain = control.button_options()
    plain.variant = .Plain
    if bar.filters.len > 0usize {
        presses[1usize] = bar.clear
        let (clear, clear_error) = control.button(a, key + 2u64, t, "Clear filters", &presses[1usize], plain)
        if clear_error != ok { ret (zero, clear_error) }
        parts[n] = clear
        n += 1usize
    }
    var field = control.field_options()
    field.width = 200.0
    field.height = 32.0
    field.placeholder = "Search"
    let (search, search_error) = control.text_field(a, key + 1u64, t, "Search", bar.query, bar.query_len, bar.searching, zero, field)
    if search_error != ok { ret (zero, search_error) }
    parts[n] = search
    n += 1usize
    if bar.has_columns {
        presses[2usize] = bar.columns
        let (columns, columns_error) = control.button(a, key + 3u64, t, "Columns", &presses[2usize], plain)
        if columns_error != ok { ret (zero, columns_error) }
        parts[n] = columns
        n += 1usize
    }
    var band = control.sized_style(width, control.if_else(density_of(t) == 2usize, 48.0, 56.0))
    let flat = style.Length { Px: 0.0 }
    band.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: flat, right: style.Length { Px: 8.0 }, bottom: flat }
    ret (widget.flex(key, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, band, parts[0usize..n]), ok)
}

// v2 (D980, docs/ux/components/Table, DataGrid): the header (`header_cells`)
// over the rows (`table_row_of`) in a clipped viewport on `surface`, each row
// but the last over a 1px `outline-variant` divider, the runtime's rounded
// thumb in `on-surface-variant` at 50%; an `extent` of 0 takes the density's
// row height (48 / 40 / 32). A table's header and padding follow the density; a
// data grid (`role` 30) is dense whatever the theme: a 40 header, 32 rows
// (unless `extent` says otherwise), 12 padding, the row-number column and grid
// lines both ways. Up, Down, viewport Page Up/Down, Home and End move by stable
// source key and request the minimum revealing offset.
// (D984) `owned` rows (`data_grid_of`'s) are neither focusable nor tapped and
// hold their cells unpadded: the cells draw their own looks.
// (D1246) `selection` (from `table_with`) adds the check column and bar;
// (D1248) with no rows, its loading or empty state (`table_state`).
// (D1283) `view_width` scrolls a wide table sideways.
// (D1413) `failed` stands an error banner in the body.
// (D1539) The toolbar is `table_toolbar` and the footer `pagination_footer`
// (D1239), both the caller's to stack round the table.
// (D1545) Scrolled sideways, the first column stays pinned (`pinned_column`).
// ponytail: `data_grid` keeps the caller's cells
// as its editors -- `data_grid_of` is the one with the DataGrid's core.
fn tabulated(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, columns: []const Column, source: TableSource, selected: []const widget.Key, sort_column: usize, descending: bool, sort: widget.Change[usize], reorder: widget.Change[Reorder], resize: widget.Change[ColumnResize], pick: widget.Change[widget.Key], extent: f32, offset: f32, change: widget.Change[f32], height: f32, role: u8, owned: bool, selection: TableOptions) -> (widget.Node, err) {
    if columns.len == 0usize || columns.len > 60usize { ret (zero, TooLarge) }
    let grid = role == 30u8
    var row_extent = extent
    if !(row_extent > 0.0) { row_extent = control.if_else(grid, 32.0, table_row_height(t)) }
    var head_height = control.if_else(grid, 40.0, header_height(t))
    var pad = control.if_else(grid, 12.0, cell_padding(t))
    if selection.look.on {
        head_height = selection.look.header_height
        pad = selection.look.pad
    }
    // the Linux look (libadwaita 1.5 column view): a 30 high header with no rule, rows of 35, a 1 px frame
    let lin = t.tokens.profile == .Linux && !selection.look.on
    if lin {
        head_height = 30.0
        pad = 6.0
        if !(extent > 0.0) { row_extent = 35.0 }
    }
    let lead = control.if_else(grid, 40.0, 0.0)
    var width: f32 = lead
    var c = 0usize
    while c < columns.len {
        width += columns[c].width
        c += 1usize
    }
    let total = source.count(source.ctx)
    var below: widget.Key = 0u64
    if total > 0usize { below = source.key(source.ctx, 0usize) }
    var header: widget.Node = zero
    if lin && selection.funnels.len == 0usize {
        let (linux_header, linux_header_error) = linux_tree_header(a, key, t, columns, sort_column, sort, reorder, false, pad)
        if linux_header_error != ok { ret (zero, linux_header_error) }
        header = linux_header
    } else {
        let (generic_header, generic_header_error) = header_cells_numeric(a, key, t, columns, sort_column, descending, sort, reorder, resize, head_height, pad, lead, below, selection.numeric, selection.filtered, selection.look, selection.funnels, selection.funnel_key)
        if generic_header_error != ok { ret (zero, generic_header_error) }
        header = generic_header
    }
    var head = header
    if selection.look.on && selection.look.header_hidden {
        // v3's Show Header off: no header row, the body takes its height
        head = widget.box(0u64, control.sized_style(1.0, 0.0), zero)
        head_height = 0.0
    }
    // (D1246) A selectable table's check column and select-all checkbox.
    let selecting = !owned && widget.change_set[ListSelect](selection.select.invoke) && mem.address_of(t.runtime) != 0usize
    let in_mode = selecting && selected.len > 0usize
    let check_side = control.if_else(density_of(t) == 0usize, 40.0, 52.0)
    if selecting {
        width += check_side
        let everything = total > 0usize && selected.len >= total
        let (alls, alls_error) = mem.alloc[ListPick](a, 1usize)
        if alls_error != ok { ret (zero, TooLarge) }
        let (all_press, all_press_error) = mem.alloc[widget.Submit](a, 1usize)
        if all_press_error != ok { ret (zero, TooLarge) }
        var all_kind: ListSelectKind = .All
        if everything { all_kind = .Clear }
        alls[0usize] = ListPick { runtime: t.runtime, select: selection.select, kind: all_kind, index: 0usize, focus: 0u64, has_focus: false }
        all_press[0usize] = widget.Submit { ctx: ctx_of(&alls[0usize]), invoke: list_pick_fire }
        let (all_name, all_name_error) = mem.alloc[u8](a, label.len + 11usize)
        if all_name_error != ok { ret (zero, TooLarge) }
        var all_len = control.copy_text(all_name, "Select all ")
        all_len += control.copy_text(all_name[all_len..all_name.len], label)
        let (all_check, all_check_error) = selection_check(a, key ^ hash.fnv1a64("select-all"), t, all_name[0usize..all_len], everything, in_mode && !everything, &all_press[0usize], check_side, head_height - t.tokens.sizes.divider)
        if all_check_error != ok { ret (zero, all_check_error) }
        let (head_parts, head_parts_error) = mem.alloc[widget.Node](a, 2usize)
        if head_parts_error != ok { ret (zero, TooLarge) }
        head_parts[0usize] = all_check
        head_parts[1usize] = header
        head = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), head_parts[0usize..2usize])
    }
    // (G012) A row under the header that is not part of the scrolling rows: v3's filter row.
    if selection.look.has_head_extra && !(selection.look.on && selection.look.header_hidden) {
        let (extra_parts, extra_parts_error) = mem.alloc[widget.Node](a, 2usize)
        if extra_parts_error != ok { ret (zero, TooLarge) }
        extra_parts[0usize] = head
        extra_parts[1usize] = selection.look.head_extra
        head = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), extra_parts[0usize..2usize])
        head_height += selection.look.head_extra_height
    }
    // (D1341) A grouped tier takes its 40 from the body too.
    var body_height = height - head_height
    if selection.groups.len > 0usize { body_height -= 40.0 }
    let (first, count) = virtual_range_extras(offset, body_height, total, row_extent, selection.extras)
    let (rows, rows_error) = mem.alloc[widget.Node](a, count)
    if rows_error != ok { ret (zero, TooLarge) }
    let (row_keys, row_keys_error) = mem.alloc[widget.Key](a, count)
    if row_keys_error != ok { ret (zero, TooLarge) }
    let (toggles, toggles_error) = mem.alloc[ListPick](a, count)
    if toggles_error != ok { ret (zero, TooLarge) }
    let (toggle_presses, toggle_presses_error) = mem.alloc[widget.Submit](a, count)
    if toggle_presses_error != ok { ret (zero, TooLarge) }
    let (clicks, clicks_error) = mem.alloc[TableClick](a, count)
    if clicks_error != ok { ret (zero, TooLarge) }
    let (expand_presses, expand_presses_error) = mem.alloc[TableExpandPress](a, count)
    let (expand_submits, expand_submits_error) = mem.alloc[widget.Submit](a, count)
    if expand_presses_error != ok || expand_submits_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < count {
        let index = first + i
        let row_key = source.key(source.ctx, index)
        row_keys[i] = row_key
        let (cells, cells_error) = mem.alloc[widget.Node](a, columns.len)
        if cells_error != ok { ret (zero, TooLarge) }
        c = 0usize
        while c < columns.len {
            var built: widget.Node = zero
            let built_error = source.cell(source.ctx, a, index, c, &built)
            if built_error != ok { ret (zero, built_error) }
            cells[c] = built
            // (D1328) A numeric column's cell stands at the end.
            if numeric_column(selection.numeric, c) {
                let (ended, ended_error) = mem.alloc[widget.Node](a, 1usize)
                if ended_error != ok { ret (zero, TooLarge) }
                ended[0usize] = built
                var ended_style = style.defaults()
                ended_style.width = style.Length { Percent: 100.0 }
                cells[c] = widget.aligned(0u64, .End, .Center, ended_style, ended[0usize..1usize])
            } else if numeric_column(selection.centered, c) {
                let (middled, middled_error) = mem.alloc[widget.Node](a, 1usize)
                if middled_error != ok { ret (zero, TooLarge) }
                middled[0usize] = built
                var middled_style = style.defaults()
                middled_style.width = style.Length { Percent: 100.0 }
                cells[c] = widget.aligned(0u64, .Center, .Center, middled_style, middled[0usize..1usize])
            }
            c += 1usize
        }
        // (D1313, docs/ux/components/TableRow, expandable) The first cell leads with
        // a 24 disclosure (keyed `row_key ^ fnv1a64("row-disclose")`): an 18
        // `chevron-right` in `on-surface-variant`, down while the row is open.
        if selection.expandable && columns.len > 0usize && !(selection.look.on && selection.look.detail_height > 0.0) {
            let open = is_selected(selection.expanded, row_key)
            expand_presses[i] = TableExpandPress { key: row_key, expand: selection.expand }
            expand_submits[i] = widget.Submit { ctx: ctx_of(&expand_presses[i]), invoke: table_expand_fire }
            var turn: control.GlyphKind = .ChevronRight
            if t.tokens.direction == .RightToLeft { turn = .ChevronLeft }
            var twisty_states = 0u32
            var twisty_actions = accessibility.ACTION_EXPAND
            if open {
                twisty_states = accessibility.STATE_EXPANDED
                twisty_actions = accessibility.ACTION_COLLAPSE
            }
            let disclose_key = row_key ^ hash.fnv1a64("row-disclose")
            let (twisty, twisty_error) = control.glyph_action(a, disclose_key, t, turn, "Details", &expand_submits[i], 24.0, 18.0, style.color(t.tokens, .OnSurfaceVariant), true, twisty_states, twisty_actions, row_key ^ hash.fnv1a64("row-detail"))
            if twisty_error != ok { ret (zero, twisty_error) }
            // (D1438, docs/ux/components/TableRow, motion) The chevron turns a
            // quarter to point down over `duration-short-3` on `ease-standard` as
            // the row opens (kept on the disclosure, slot `+ 1048597`; the other
            // way round right to left); reduced motion turns at once.
            var open_goal: f32 = 0.0
            if open { open_goal = 1.0 }
            var quarter: f32 = 1.5707963 * control.eased_on(t, disclose_key, disclose_key + 1048597u64, open_goal, false, t.tokens.durations.short3)
            if t.tokens.direction == .RightToLeft { quarter = 0.0 - quarter }
            let (turning, turning_error) = mem.alloc[widget.Node](a, 1usize)
            if turning_error != ok { ret (zero, TooLarge) }
            turning[0usize] = twisty
            let (led, led_error) = mem.alloc[widget.Node](a, 2usize)
            if led_error != ok { ret (zero, TooLarge) }
            led[0usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: quarter, skew: 0.0, offset: zero }, control.sized_style(24.0, 24.0), turning[0usize..1usize])
            led[1usize] = cells[0usize]
            cells[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), led[0usize..2usize])
        }
        // (D1312) Row actions stand in the last cell while the row is hovered or focused.
        if columns.len > 0usize {
            let (acted, has_acted, acted_error) = row_actions_cell(a, t, row_key, index, selection.row_actions, selection.act)
            if acted_error != ok { ret (zero, acted_error) }
            if has_acted { cells[columns.len - 1usize] = acted }
        }
        let lined = index + 1usize < total && !selection.look.on && !lin
        let row_tall = row_extent - control.if_else(lined, t.tokens.sizes.divider, 0.0)
        let chosen = is_selected(selected, row_key)
        let row_disabled = is_selected(selection.disabled, row_key)
        let row_pending = is_selected(selection.pending, row_key)
        // (D1501, docs/ux/components/TableRow, loading) A pending row's cells are
        // skeleton lines.
        if row_pending {
            var pc = 0usize
            while pc < columns.len {
                var line_options = control.skeleton_options()
                line_options.shape = .Line
                let line_width = control.max_zero(columns[pc].width - 2.0 * pad) * 0.6
                let (line_node, line_error) = control.skeleton_of(a, 0u64, t, line_width, 12.0, line_options)
                if line_error != ok { ret (zero, line_error) }
                cells[pc] = line_node
                pc += 1usize
            }
        }
        var row_conditions = 0u32
        if row_disabled { row_conditions = row_conditions | ROW_DISABLED }
        if row_pending { row_conditions = row_conditions | ROW_LOADING }
        var row_pick = pick
        var check: widget.Node = zero
        if selecting {
            toggles[i] = ListPick { runtime: t.runtime, select: selection.select, kind: .Toggle, index: index, focus: 0u64, has_focus: false }
            toggle_presses[i] = widget.Submit { ctx: ctx_of(&toggles[i]), invoke: list_pick_fire }
            if row_disabled {
                var no_toggle: widget.Submit = zero
                toggle_presses[i] = no_toggle
            }
            let (row_check, row_check_error) = selection_check(a, row_key ^ hash.fnv1a64("row-check"), t, "Select", chosen, false, &toggle_presses[i], check_side, row_tall)
            if row_check_error != ok { ret (zero, row_check_error) }
            check = row_check
            clicks[i] = TableClick { runtime: t.runtime, select: selection.select, index: index, pick: pick, toggles: in_mode }
            row_pick = widget.Change[widget.Key] { ctx: ctx_of(&clicks[i]), invoke: table_click_fire }
            // (D1383, docs/ux/components/List, Android) Out of selection mode, a
            // touch held on a row 500 ms selects it, starting the mode.
            if !in_mode && mem.address_of(t.runtime) != 0usize {
                let hold_error = widget.long_press_touch(t.runtime, row_key, &toggle_presses[i])
                if hold_error != ok { ret (zero, hold_error) }
            }
        }
        var made: widget.Node = zero
        var made_error: err = ok
        if lin {
            let (linux_made, linux_made_error) = linux_tree_row(a, t, columns, cells, row_key, row_tall, chosen, row_pick, selection.double, selection.has_double, pad, pad - 1.0, 0.0)
            made = linux_made
            made_error = linux_made_error
        } else {
            let (full_made, full_made_error) = table_row_full(a, t, columns, cells, row_key, index, total, row_tall, chosen, row_pick, selection.double, selection.has_double, 13u8, control.if_else(owned, 0.0, pad), grid, owned, check, selecting, row_conditions, selection.look)
            made = full_made
            made_error = full_made_error
        }
        if made_error != ok { ret (zero, made_error) }
        rows[i] = made
        i += 1usize
    }
    if !owned {
        let page = usize(body_height / row_extent)
        let rove_error = virtual_roving(a, t, rows, KeySource { ctx: source.ctx, key: source.key }, first, total, page, offset, body_height, row_extent, change, key + 1u64)
        if rove_error != ok { ret (zero, rove_error) }
    }
    if selecting {
        var edges: SelectionEdges = zero
        if !owned {
            edges = SelectionEdges { active: true, total: total, source: KeySource { ctx: source.ctx, key: source.key }, offset: offset, height: body_height, extent: row_extent, change: change }
        }
        let scoped_error = selection_scopes_edged(a, t, rows[0usize..count], row_keys[0usize..count], selection.select, 1usize, first, edges)
        if scoped_error != ok { ret (zero, scoped_error) }
    }
    i = 0usize
    while i < count {
        // (D1313) An open row's detail follows it: full width on
        // `surface-container-low`, 12 over and under, 16 at the end, 68 in.
        var detail_always = false
        if selection.look.on && selection.look.detail_height > 0.0 { detail_always = true }
        if selection.expandable && mem.address_of(selection.detail.ctx) != 0usize && (detail_always || is_selected(selection.expanded, row_keys[i])) {
            var built: widget.Node = zero
            let built_error = selection.detail.build(selection.detail.ctx, a, first + i, &built)
            if built_error != ok { ret (zero, built_error) }
            let (inner, inner_error) = mem.alloc[widget.Node](a, 3usize)
            if inner_error != ok { ret (zero, TooLarge) }
            inner[2usize] = built
            var detail_style = style.defaults()
            detail_style.width = style.Length { Percent: 100.0 }
            detail_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
            detail_style.padding = style.EdgeLengths { left: style.Length { Px: 68.0 }, top: style.Length { Px: 12.0 }, right: style.Length { Px: 16.0 }, bottom: style.Length { Px: 12.0 } }
            if detail_always {
                // v3's Card Rules: the text under its row, in the row's own fill, 27 px tall
                var detail_fill = selection.look.even
                if (first + i) % 2usize == 1usize { detail_fill = selection.look.odd }
                if is_selected(selected, row_keys[i]) { detail_fill = selection.look.selected }
                detail_style.background = paint.Brush { Solid: detail_fill }
                detail_style.height = style.Length { Px: selection.look.detail_height }
                detail_style.padding = style.EdgeLengths { left: style.Length { Px: 0.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
            }
            inner[0usize] = rows[i]
            inner[1usize] = widget.box(row_keys[i] ^ hash.fnv1a64("row-detail"), detail_style, inner[2usize..3usize])
            rows[i] = widget.flex(row_derived(row_keys[i], "row-with-detail"), ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), inner[0usize..2usize])
        }
        if first + i + 1usize < total && !selection.look.on && !lin {
            let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
            if pair_error != ok { ret (zero, TooLarge) }
            pair[0usize] = rows[i]
            var rule = style.defaults()
            rule.height = style.Length { Px: t.tokens.sizes.divider }
            rule.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
            pair[1usize] = widget.box(0u64, rule, zero)
            // (D1598) Keyed by its row, as every wrapper of a virtual row must be:
            // matched by position, it held another row once the window scrolled,
            // and the focused row was made afresh.
            rows[i] = widget.flex(row_derived(row_keys[i], "row-rule"), ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), pair[0usize..2usize])
        }
        i += 1usize
    }
    var view_style = style.defaults()
    view_style.width = style.Length { Px: width }
    view_style.height = style.Length { Px: body_height }
    view_style.overflow = .Clip
    view_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    if lin { view_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLowest) } }
    // looks9-w1: below the last row the live grids show the grid's own white (the collection grid's backdrop picture lies over it)
    if selection.look.on && selection.look.soft_lines && t.tokens.profile == .Windows { view_style.background = paint.Brush { Solid: selection.look.odd } }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var p = 0usize
    if in_mode {
        let (bar, bar_error) = selection_bar_of(a, key ^ hash.fnv1a64("selection-bar"), t, selected.len, selection.select, selection.bulk, width, true)
        if bar_error != ok { ret (zero, bar_error) }
        parts[p] = bar
        p += 1usize
    }
    // (D1341) The grouped tier over the header.
    if selection.groups.len > 0usize {
        var before = lead
        if selecting { before += check_side }
        let (tier, tier_error) = header_groups(a, t, columns, selection.groups, before, pad)
        if tier_error != ok { ret (zero, tier_error) }
        let (tiers, tiers_error) = mem.alloc[widget.Node](a, 2usize)
        if tiers_error != ok { ret (zero, TooLarge) }
        tiers[0usize] = tier
        tiers[1usize] = head
        head = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), tiers[0usize..2usize])
    }
    parts[p] = head
    // with a look the drawn bar below replaces the overlay thumb, which stays to be dragged
    var scroll_thumb = control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.5)
    if selection.look.on && selection.look.scroll_width > 0.0 { scroll_thumb = control.with_alpha(scroll_thumb, 0.0) }
    // libadwaita draws its overlay indicator as a picture (below), not as the runtime's thumb
    if lin { scroll_thumb = control.with_alpha(scroll_thumb, 0.0) }
    parts[p + 1usize] = widget.scroll(key, widget.Scroll { axis: .Vertical, offset: offset, overscroll: .Clamp, momentum: true, scrollbar: true, thumb: scroll_thumb, change: change, virtual_first: first, virtual_count: total, virtual_extent: row_extent, virtual_extras: selection.extras, fades: false }, view_style, rows[0usize..count])
    // (D1248) With no rows the body is the loading or empty state; the header stays.
    // (D1413) A failed load (`failed`) stands in the body whatever the rows.
    if selection.failed.len > 0usize || (total == 0usize && (selection.loading || selection.empty_title.len > 0usize)) {
        let (state_node, state_error) = table_state(a, key, t, selection, width, body_height, row_extent, pad)
        if state_error != ok { ret (zero, state_error) }
        parts[p + 1usize] = state_node
    }
    p += 2usize
    var column_style = style.defaults()
    column_style.width = style.Length { Px: width }
    let (column_node, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, column_style, parts[0usize..p])
    var live_content = f32(total) * row_extent
    var extra_at = 0usize
    while extra_at < selection.extras.len {
        live_content += selection.extras[extra_at].extra
        extra_at += 1usize
    }
    // looks4-e: the live capture draws no bar while the rows fit
    var bar_wanted = true
    if selection.look.soft_lines && !(live_content > body_height) { bar_wanted = false }
    if selection.look.on && selection.look.scroll_width > 0.0 && bar_wanted {
        // the measured bar: a light track the height of header and body with a slim thumb,
        // 16 in from each end (where v3 has its arrow buttons)
        let lk = selection.look
        let track_h = head_height + body_height + lk.bar_top
        let content = live_content
        let room = track_h - 32.0
        var thumb_h = room
        if content > body_height && content > 0.0 { thumb_h = room * body_height / content }
        if lk.thumb_len > 0.0 { thumb_h = lk.thumb_len }
        if thumb_h < 17.0 { thumb_h = 17.0 }
        if thumb_h > room { thumb_h = room }
        var thumb_y: f32 = 0.0
        let span = content - body_height
        if span > 0.0 {
            var share = offset / span
            if share < 0.0 { share = 0.0 }
            if share > 1.0 { share = 1.0 }
            thumb_y = (room - thumb_h) * share
        }
        if lk.thumb_len > 0.0 && lk.thumb_top >= 0.0 { thumb_y = lk.thumb_top }
        // the thumb thickens under the pointer (the track keeps its width, so nothing moves)
        let track_key = key + 3300u64
        var thumb_w: f32 = 2.7
        var thumb_nudge: f32 = 0.0
        if lk.soft_lines {
            // looks4-e: 2 wide, 0.4 right of the track's middle (measured), a pill 6 wide when pressed
            thumb_w = 2.0
            thumb_nudge = 0.5
            if control.control_state(t, track_key, true, false).pressed { thumb_w = 6.0 }
        }
        // looks5-e: the main window's bar widens its thumb only under the pointer, and shows the arrow the pointer is on
        var arrow_hot: u8 = 0
        if lk.soft_lines {
            if control.control_state(t, track_key, true, false).hovered && mem.address_of(t.runtime) != 0usize {
                let (hot_box, has_hot_box) = control.keyed_bounds(t.runtime, track_key)
                let hot_pointer = widget.pointer_position(t.runtime)
                if has_hot_box {
                    let hot_y = hot_pointer.y - hot_box.y
                    if hot_y < 16.0 { arrow_hot = 1u8 } else if hot_y > track_h - 16.0 { arrow_hot = 2u8 } else if hot_y >= 16.0 + thumb_y && hot_y <= 16.0 + thumb_y + thumb_h { thumb_w = 6.0 }
                }
            }
        } else if control.control_state(t, track_key, true, false).hovered { thumb_w = 6.0 }
        // looks5-e: a dialog's bar: a white first pixel, then a crisp 2 px thumb 8 px in (measured, Sort dialog)
        var track_w = lk.scroll_width
        var thumb_left = (lk.scroll_width - thumb_w) * 0.5 + thumb_nudge
        // the main window's bar likewise starts with a #F7F7F7 pixel (live capture)
        if lk.soft_lines && !lk.dialog_lines {
            track_w = lk.scroll_width - 1.0
            thumb_left -= 1.0
        }
        // round 46: the 1:1 dialog grids (`cell_down`) keep the dialog bar: a white first pixel and the crisp 2 px thumb
        let dialog_bar = lk.dialog_lines || (lk.crisp && lk.dialog_grid)
        if dialog_bar {
            // pressed or under the pointer: a 6 px pill (live captures, Sort and Shortcuts)
            let widened = thumb_w > 5.0
            thumb_w = 2.0
            track_w = lk.scroll_width - 1.0
            thumb_left = 7.0
            if widened || control.control_state(t, track_key, true, false).pressed {
                thumb_w = 6.0
                thumb_left = 5.0
            }
            // round 46: the 1:1 capture's thumb stands one pixel further left
            if lk.dialog_grid { thumb_left -= 1.0 }
        }
        var thumb_style = control.sized_style(thumb_w, thumb_h)
        thumb_style.background = paint.Brush { Solid: lk.thumb }
        thumb_style.radius = thumb_w * 0.5
        thumb_style.margin = style.EdgeLengths { left: style.Length { Px: thumb_left }, top: style.Length { Px: 16.0 + thumb_y }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
        let (thumb_holder, thumb_error) = mem.alloc[widget.Node](a, 1usize)
        if thumb_error != ok { ret (zero, TooLarge) }
        thumb_holder[0usize] = widget.box(0u64, thumb_style, zero)
        if lk.top_fit && lk.soft_lines && !lk.dialog_lines && t.tokens.profile == .Windows && thumb_w < 3.0 && thumb_h >= 6.0 {
            // looks11-g1: the live top grid's resting thumb is three pixel columns (#B6 #85 #BF) with soft ends (live capture, Name column)
            let (win_thumb, win_thumb_error) = control.windows_thumb(a, thumb_h)
            if win_thumb_error != ok { ret (zero, win_thumb_error) }
            var win_style = control.sized_style(3.0, thumb_h)
            win_style.margin = thumb_style.margin
            win_style.margin.left = style.Length { Px: thumb_left - 0.5 }
            thumb_holder[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, win_style, one_node(a, win_thumb))
        }
        if lk.top_fit && lk.crisp && lk.soft_lines && !lk.dialog_lines && t.tokens.profile == .Windows && !style.windows_dark_on() && thumb_w < 3.0 && thumb_h >= 6.0 {
            // round 85: the 1:1 capture's thumb: two crisp columns on whole pixels, 16 rows
            let (crisp_node, crisp_error) = looks_x85.crisp_thumb(a, thumb_h - 1.0)
            if crisp_error != ok { ret (zero, crisp_error) }
            var crisp_style = control.sized_style(2.0, thumb_h - 1.0)
            crisp_style.margin = thumb_style.margin
            crisp_style.margin.left = style.Length { Px: 6.0 }
            crisp_style.margin.top = style.Length { Px: 17.0 + thumb_y }
            thumb_holder[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, crisp_style, one_node(a, crisp_node))
        }
        if lk.top_fit && lk.crisp && lk.soft_lines && !lk.dialog_lines && t.tokens.profile == .Windows && !style.windows_dark_on() && thumb_w > 5.0 && thumb_h >= 9.0 {
            // round 87: the 1:1 capture's pressed thumb is a pill of 6 whole columns, 16 rows (the rounded box blurred its sides)
            let (pill_node, pill_error) = looks_x87.pill(a, thumb_h - 1.0)
            if pill_error != ok { ret (zero, pill_error) }
            var pill_style = control.sized_style(6.0, thumb_h - 1.0)
            pill_style.margin = thumb_style.margin
            pill_style.margin.left = style.Length { Px: thumb_left - 0.5 }
            pill_style.margin.top = style.Length { Px: 17.0 + thumb_y }
            thumb_holder[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, pill_style, one_node(a, pill_node))
        }
        if lk.crisp && lk.dialog_grid && !lk.dialog_lines && t.tokens.profile == .Windows && !style.windows_dark_on() && thumb_w > 5.0 && thumb_h >= 9.0 {
            // round 87: the same pill in the 1:1 dialog grids (Sort, Shortcuts), one row lower than the rounded box stood
            let (dialog_pill, dialog_pill_error) = looks_x87.pill(a, thumb_h)
            if dialog_pill_error != ok { ret (zero, dialog_pill_error) }
            var dialog_pill_style = control.sized_style(6.0, thumb_h)
            dialog_pill_style.margin = thumb_style.margin
            dialog_pill_style.margin.top = style.Length { Px: 17.0 + thumb_y }
            thumb_holder[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, dialog_pill_style, one_node(a, dialog_pill))
        }
        if lk.crisp && lk.dialog_grid && !lk.dialog_lines && t.tokens.profile == .Windows && !style.windows_dark_on() && thumb_w < 3.0 && thumb_h >= 9.0 {
            // round 86: the 1:1 dialog grids' resting thumb is the same two crisp columns with the end rows
            let dialog_h = f32(i64(thumb_h + 0.5))
            let (dialog_node, dialog_error) = looks_x85.crisp_thumb(a, dialog_h)
            if dialog_error != ok { ret (zero, dialog_error) }
            var dialog_style = control.sized_style(2.0, dialog_h)
            dialog_style.margin = thumb_style.margin
            dialog_style.margin.top = style.Length { Px: 17.0 + thumb_y }
            thumb_holder[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, dialog_style, one_node(a, dialog_node))
        }
        // looks5-e: the lower end of the track pressed shows the down arrow (live capture, main window)
        if lk.soft_lines && control.control_state(t, track_key, true, false).pressed && mem.address_of(t.runtime) != 0usize {
            let (track_box, has_track_box) = control.keyed_bounds(t.runtime, track_key)
            let pointer_now = widget.pointer_position(t.runtime)
            if has_track_box && pointer_now.y > track_box.y + track_box.height * 0.5 {
                let (arrow, arrow_error) = gl.scroll_arrow(a, true, gl.rgb(0x666666u32))
                if arrow_error != ok { ret (zero, arrow_error) }
                let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
                if pair_error != ok { ret (zero, TooLarge) }
                pair[0usize] = thumb_holder[0usize]
                pair[1usize] = widget.positioned(0u64, 4.0, track_h - 11.0, style.defaults(), one_node(a, arrow))
                thumb_holder[0usize] = widget.stack(0u64, style.defaults(), pair[0usize..2usize])
            }
        }
        // round 87: the 1:1 dialog grids (Shortcuts) show no arrow under the pointer
        if arrow_hot != 0u8 && !control.control_state(t, track_key, true, false).pressed && !(lk.crisp && lk.dialog_grid) {
            var hot_top: f32 = 6.0
            if arrow_hot == 2u8 { hot_top = track_h - 11.0 }
            let (hot, hot_error) = gl.scroll_arrow(a, arrow_hot == 2u8, gl.rgb(0x666666u32))
            if hot_error != ok { ret (zero, hot_error) }
            let (hot_pair, hot_pair_error) = mem.alloc[widget.Node](a, 2usize)
            if hot_pair_error != ok { ret (zero, TooLarge) }
            hot_pair[0usize] = thumb_holder[0usize]
            var hot_left: f32 = 4.0
            if lk.dialog_lines { hot_left = 3.0 }
            hot_pair[1usize] = widget.positioned(0u64, hot_left, hot_top, style.defaults(), one_node(a, hot))
            thumb_holder[0usize] = widget.stack(0u64, style.defaults(), hot_pair[0usize..2usize])
        }
        var track_style = control.sized_style(track_w, track_h)
        track_style.background = paint.Brush { Solid: lk.track }
        let (bar_parts, bar_error) = mem.alloc[widget.Node](a, 3usize)
        if bar_error != ok { ret (zero, TooLarge) }
        bar_parts[0usize] = column_node[0usize]
        bar_parts[1usize] = widget.region(track_key, widget.Region { gesture: widget.GestureAction { ctx: zero, invoke: control.scroll_bar_gesture }, gestures: 5u8, enabled: true, focusable: false }, track_style, thumb_holder[0usize..1usize])
        if lk.soft_lines && !lk.dialog_lines {
            // the main window's bar: its first pixel is #F7F7F7 (live capture), then the track
            var edge_strip = control.sized_style(1.0, track_h)
            edge_strip.background = paint.Brush { Solid: gl.rgb(0xF7F7F7u32) }
            // round 44: the 1:1 capture's bar has no lighter first pixel; its track starts at once and the rows end in one white pixel
            if lk.crisp && t.tokens.profile == .Windows && !style.windows_dark_on() { edge_strip.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) } }
            let (edged, edged_error) = mem.alloc[widget.Node](a, 2usize)
            if edged_error != ok { ret (zero, TooLarge) }
            edged[0usize] = widget.box(0u64, edge_strip, zero)
            edged[1usize] = bar_parts[1usize]
            bar_parts[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), edged[0usize..2usize])
        }
        if lk.bar_margin != 0.0 || lk.bar_top != 0.0 {
            // a table shifted sideways keeps its bar at the view's right edge: the track stands over the
            // table (out of the row, which would be shortened by a negative margin) at the offset's place
            let (over_held, over_error) = mem.alloc[widget.Node](a, 1usize)
            if over_error != ok { ret (zero, TooLarge) }
            over_held[0usize] = bar_parts[1usize]
            bar_parts[1usize] = widget.positioned(0u64, width + lk.bar_margin, 0.0 - lk.bar_top, style.defaults(), over_held[0usize..1usize])
            var over_style = style.defaults()
            over_style.width = style.Length { Px: width + lk.scroll_width + 18.0 }
            // round 12: the top grid's rows end in a #F8F8F8 pixel before the bar's #F7F7F7 one (live captures, every state)
            if lk.top_fit && t.tokens.profile == .Windows && lk.soft_lines {
                var pre_strip = control.sized_style(1.0, track_h - head_height)
                pre_strip.background = paint.Brush { Solid: paint.rgba(1.0, 1.0, 1.0, 0.55) }
                if lk.crisp && !style.windows_dark_on() { pre_strip.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) } }
                let (with_pre, with_pre_error) = mem.alloc[widget.Node](a, 3usize)
                if with_pre_error != ok { ret (zero, TooLarge) }
                with_pre[0usize] = bar_parts[0usize]
                with_pre[1usize] = bar_parts[1usize]
                with_pre[2usize] = widget.positioned(0u64, width + lk.bar_margin - 1.0, head_height - lk.bar_top, style.defaults(), one_node(a, widget.box(0u64, pre_strip, zero)))
                column_node[0usize] = widget.stack(0u64, over_style, with_pre[0usize..3usize])
            } else {
                column_node[0usize] = widget.stack(0u64, over_style, bar_parts[0usize..2usize])
            }
        } else if dialog_bar {
            var strip = control.sized_style(1.0, track_h)
            strip.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
            bar_parts[2usize] = bar_parts[1usize]
            bar_parts[1usize] = widget.box(0u64, strip, zero)
            column_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), bar_parts[0usize..3usize])
        } else {
            column_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), bar_parts[0usize..2usize])
        }
    }
    if lin {
        // the scrolled window: a 1 px frame round the header and rows, `fill_width` wide when the caller says so, and, while the rows
        // overflow, the overlay scroll bar's indicator with the soft shade round it
        var inner_width = width
        if selection.fill_width > width + 2.0 { inner_width = selection.fill_width - 2.0 }
        var frame = control.sized_style(inner_width + 2.0, head_height + body_height + 2.0)
        frame.border = style.Border { width: 1.0, color: control.linux_frame_for(t) }
        frame.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: 1.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
        frame.overflow = .Clip
        frame.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLowest) }
        var layers_count = 1usize
        let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
        if layers_error != ok { ret (zero, TooLarge) }
        layers[0usize] = column_node[0usize]
        if f32(total) * row_extent > body_height && inner_width > 60.0 {
            let (glow, glow_error) = linux_card.scroll_glow_node(a, t.tokens.palette == .Dark, body_height)
            if glow_error != ok { ret (zero, glow_error) }
            layers[1usize] = widget.positioned(0u64, inner_width - 53.0, head_height, style.defaults(), one_node(a, glow))
            layers_count = 2usize
        }
        column_node[0usize] = widget.box(0u64, frame, one_node(a, widget.stack(0u64, control.sized_style(inner_width, head_height + body_height), layers[0usize..layers_count])))
    }
    // (D1283) Wider than its view, the table scrolls sideways (keyed
    // `key + 2097152`), its overlay thumb under the body.
    if selection.view_width > 0.0 && width > selection.view_width {
        let (wide, wide_error) = mem.alloc[widget.Node](a, 1usize)
        if wide_error != ok { ret (zero, TooLarge) }
        wide[0usize] = column_node[0usize]
        var view = style.defaults()
        view.width = style.Length { Px: selection.view_width }
        view.overflow = .Clip
        column_node[0usize] = widget.scroll(key + 2097152u64, widget.Scroll { axis: .Horizontal, offset: 0.0, overscroll: .Clamp, momentum: true, scrollbar: true, thumb: control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.5), change: zero, virtual_first: 0usize, virtual_count: 0usize, virtual_extent: 0.0, fades: false, virtual_extras: zero }, view, wide[0usize..1usize])
        // (D1545) Scrolled sideways, the first column stays pinned.
        if !grid && !selecting && !selection.expandable && selection.groups.len == 0usize {
            let (pinned, has_pinned, pinned_error) = pinned_column(a, key, t, columns, source, sort_column, descending, sort, reorder, resize, head_height, pad, below, selection, first, count, offset, row_extent, body_height)
            if pinned_error != ok { ret (zero, pinned_error) }
            if has_pinned {
                let (layered, layered_error) = mem.alloc[widget.Node](a, 2usize)
                if layered_error != ok { ret (zero, TooLarge) }
                layered[0usize] = column_node[0usize]
                layered[1usize] = pinned
                column_node[0usize] = widget.stack(0u64, style.defaults(), layered[0usize..2usize])
            }
        }
    }
    var sem: widget.Semantics = zero
    sem.role = role
    sem.label = label
    sem.row_count = u32(total)
    sem.column_count = u32(columns.len)
    ret (widget.semantics(0u64, sem, style.defaults(), column_node[0usize..1usize]), ok)
}

// (D1545, docs/ux/components/Table, pinned column) Once a wide table (its
// sideways viewport keyed `key + 2097152`) has scrolled sideways, as last laid
// out, a copy of its first column stands over the viewport's start: the column's
// header (keyed from `key ^ fnv1a64("pinned-head")`) and the built rows' first
// cells on `surface` at the rows' heights, each over a 1px `outline-variant`
// divider, clipped to the body; at the seam a 1px `outline-variant` line and a
// 4 wide `shadow` fade. The copy (keyed `key ^ fnv1a64("pinned-column")`) is out
// of the tree.
// ponytail: a grid's row numbers, a selectable table's checks, expandable rows
// and grouped headers are not pinned; the copy's cells are plain (no selected or
// hovered look) and trail a sideways scroll by a frame.
fn pinned_column(a: *mem.Arena, key: widget.Key, t: *const control.Theme, columns: []const Column, source: TableSource, sort_column: usize, descending: bool, sort: widget.Change[usize], reorder: widget.Change[Reorder], resize: widget.Change[ColumnResize], head_height: f32, pad: f32, below: widget.Key, selection: TableOptions, first: usize, count: usize, offset: f32, row_extent: f32, body_height: f32) -> (widget.Node, bool, err) {
    if mem.address_of(t.runtime) == 0usize { ret (zero, false, ok) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (zero, false, ok) }
    let (side_id, side_found) = widget.find_by_key(s, key + 2097152u64)
    if side_found != 1usize { ret (zero, false, ok) }
    let (sideways, has_sideways) = widget.scroll_offset_of(t.runtime, side_id)
    if !has_sideways || !(sideways > 0.0) { ret (zero, false, ok) }
    let lane = columns[0usize].width
    let (head, head_error) = header_cells_numeric(a, key ^ hash.fnv1a64("pinned-head"), t, columns[0usize..1usize], sort_column, descending, sort, reorder, resize, head_height, pad, 0.0, below, selection.numeric, selection.filtered, selection.look, selection.funnels, selection.funnel_key)
    if head_error != ok { ret (zero, false, head_error) }
    let ground = paint.Brush { Solid: style.color(t.tokens, .Background) }
    let rule = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize * count + 1usize)
    let (cells, cells_error) = mem.alloc[widget.Node](a, count + 1usize)
    let (parts, parts_error) = mem.alloc[widget.Node](a, 7usize)
    if layers_error != ok || cells_error != ok || parts_error != ok { ret (zero, false, TooLarge) }
    var n = 0usize
    var i = 0usize
    while i < count {
        let index = first + i
        var built: widget.Node = zero
        let built_error = source.cell(source.ctx, a, index, 0usize, &built)
        if built_error != ok { ret (zero, false, built_error) }
        cells[i] = built
        var cell_style = control.sized_style(lane, row_extent)
        cell_style.background = ground
        cell_style.padding = style.EdgeLengths { left: style.Length { Px: pad }, top: style.Length { Px: 0.0 }, right: style.Length { Px: pad }, bottom: style.Length { Px: 0.0 } }
        let (held, held_error) = mem.alloc[widget.Node](a, 2usize)
        if held_error != ok { ret (zero, false, TooLarge) }
        held[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, cell_style, cells[i..i + 1usize])
        var line = control.sized_style(lane, t.tokens.sizes.divider)
        line.background = rule
        held[1usize] = widget.box(0u64, line, zero)
        let y = f32(index) * row_extent - offset
        layers[n] = widget.positioned(0u64, 0.0, y, style.defaults(), held[0usize..1usize])
        layers[n + 1usize] = widget.positioned(0u64, 0.0, y + row_extent - t.tokens.sizes.divider, style.defaults(), held[1usize..2usize])
        n += 2usize
        i += 1usize
    }
    var body_style = control.sized_style(lane, body_height)
    body_style.overflow = .Clip
    parts[3usize] = head
    var head_style = control.sized_style(lane, head_height)
    head_style.background = ground
    head_style.overflow = .Clip
    parts[0usize] = widget.box(0u64, head_style, parts[3usize..4usize])
    parts[1usize] = widget.stack(0u64, body_style, layers[0usize..n])
    parts[4usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..2usize])
    // The seam: a 1px line and a 4 wide fade from `shadow`.
    var seam = control.sized_style(1.0, head_height + body_height)
    seam.background = rule
    var fade = control.sized_style(4.0, head_height + body_height)
    fade.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .Shadow), 0.12) }
    let (edges, edges_error) = mem.alloc[widget.Node](a, 5usize)
    if edges_error != ok { ret (zero, false, TooLarge) }
    edges[0usize] = parts[4usize]
    edges[3usize] = widget.box(0u64, seam, zero)
    edges[4usize] = widget.box(0u64, fade, zero)
    edges[1usize] = widget.positioned(0u64, lane, 0.0, style.defaults(), edges[3usize..4usize])
    edges[2usize] = widget.positioned(0u64, lane + 1.0, 0.0, style.defaults(), edges[4usize..5usize])
    parts[5usize] = widget.stack(key ^ hash.fnv1a64("pinned-column"), style.defaults(), edges[0usize..3usize])
    var quiet: widget.Semantics = zero
    quiet.hidden = true
    ret (widget.semantics(0u64, quiet, style.defaults(), parts[5usize..6usize]), true, ok)
}

// A cell builder for a tree table's columns past the first: one cell into the
// arena for a row's key and a column.
type CellSource = struct { ctx: *void, cell: fn(*void, *mem.Arena, widget.Key, usize, *widget.Node) -> err }

// A tree's source: a parent's child count (the root under key 0), a child's
// stable key, whether a node has children, and a node's row built into the arena.
type TreeSource = struct { ctx: *void, count: fn(*void, widget.Key) -> usize, key: fn(*void, widget.Key, usize) -> widget.Key, has_children: fn(*void, widget.Key) -> bool, build: fn(*void, *mem.Arena, widget.Key, *widget.Node) -> err }

// A visible tree row: its key and parent, its depth, its index among its siblings
// and their count, and whether it is a branch and currently open.
type TreeRow = struct { key: widget.Key, parent: widget.Key, depth: usize, index: usize, siblings: usize, branch: bool, open: bool }

// The visible rows of a tree, depth first, only the expanded nodes' children
// asked for; the count (at most `out.len`).
fn flatten(source: TreeSource, expanded: []const widget.Key, parent: widget.Key, depth: usize, out: []TreeRow, at: usize) -> usize {
    var n = at
    let count = source.count(source.ctx, parent)
    var i = 0usize
    while i < count && n < out.len {
        let child = source.key(source.ctx, parent, i)
        let branch = source.has_children(source.ctx, child)
        let open = branch && is_selected(expanded, child)
        out[n] = TreeRow { key: child, parent: parent, depth: depth, index: i, siblings: count, branch: branch, open: open }
        n += 1usize
        if open { n = flatten(source, expanded, child, depth + 1usize, out, n) }
        i += 1usize
    }
    ret n
}

fn visible_tree_count(source: TreeSource, expanded: []const widget.Key, parent: widget.Key) -> usize {
    let count = source.count(source.ctx, parent)
    var total = count
    var i = 0usize
    while i < count {
        let child = source.key(source.ctx, parent, i)
        if is_selected(expanded, child) { total += visible_tree_count(source, expanded, child) }
        i += 1usize
    }
    ret total
}

// A tree row's keys: Left collapses or moves to its parent; Right expands or
// moves to its first child. The visible keys already carry both targets.
type TreeKeys = struct { key: widget.Key, open: bool, branch: bool, has_parent: bool, has_child: bool, parent: control.FocusTo, child: control.FocusTo, toggle: widget.Change[widget.Key], pick: widget.Change[widget.Key] }

fn tree_expand(ctx: *void) -> err {
    let k = mem.cast[*TreeKeys](ctx)
    if k.branch && !k.open { ret widget.fire_change[widget.Key](k.toggle, k.key) }
    if k.open && k.has_child { ret control.focus_to_fire(ctx_of(&k.child)) }
    ret ok
}

fn tree_collapse(ctx: *void) -> err {
    let k = mem.cast[*TreeKeys](ctx)
    if k.open { ret widget.fire_change[widget.Key](k.toggle, k.key) }
    if k.has_parent { ret control.focus_to_fire(ctx_of(&k.parent)) }
    ret ok
}

fn tree_action(ctx: *void, action: u32) -> err {
    let k = mem.cast[*TreeKeys](ctx)
    if action == accessibility.ACTION_PRESS { ret widget.fire_change[widget.Key](k.pick, k.key) }
    if action == accessibility.ACTION_EXPAND && k.branch && !k.open { ret widget.fire_change[widget.Key](k.toggle, k.key) }
    if action == accessibility.ACTION_COLLAPSE && k.open { ret widget.fire_change[widget.Key](k.toggle, k.key) }
    ret ok
}

type TreeSiblings = struct { visible: []const TreeRow, parent: widget.Key, toggle: widget.Change[widget.Key] }

fn tree_expand_siblings(ctx: *void) -> err {
    let s = mem.cast[*TreeSiblings](ctx)
    var i = 0usize
    while i < s.visible.len {
        let sibling = s.visible[i]
        if sibling.parent == s.parent && sibling.branch && !sibling.open {
            let fired = widget.fire_change[widget.Key](s.toggle, sibling.key)
            if fired != ok { ret fired }
        }
        i += 1usize
    }
    ret ok
}

// The rows of a tree or a tree table: each indented by its depth with a
// disclosure mark (keyed `key + 1 + 2 * position`, a tap reporting the node through
// `toggle`) before the content, the row itself (keyed by the node) a focusable tap
// region reporting the node through `pick`, a branch's double tap through
// `toggle`, Left and Right collapsing and expanding; a tree item in the tree
// with its level, expanded state and position.
// v2 (D981, docs/ux/components/Tree, Outline, TreeTable): the indent is 20 a
// level (24 on touch); the twisty an 18 `chevron-right` (`chevron-down` when
// open) in `on-surface-variant` in a 24 box, an empty 24 box on a leaf, 8
// before the content. A tree's row (no `columns`) is inset 8 at the sides with
// `radius-sm`, 4 before the first twisty, `extent` tall (0: 32 with a pointer,
// the trees' dense default, 48 on touch), under the `on-surface` state layer,
// `secondary-container` when selected; with `guides`, a 1px `outline-variant`
// line the row's height through the middle of each ancestor level's twisty, so
// the lines run on from row to row; the `current` node's row (0: none) carries
// a 3px `primary` bar at its start, inset 8 top and bottom. A tree table's row
// is a table row (`table_row_of`: 40 with a pointer, 48 touch, 32 dense, 16 in)
// over a full-width 1px `outline-variant` divider, the last excepted. Up, Down,
// Home and End move among visible rows; Right expands or enters the first child,
// Left collapses or returns to the parent, and `*` expands siblings.
// (D1330) Disabled and loading nodes from `tree_with`; the icon and meta are the
// caller's content (`build`).
// (D1342) F2 and the rename field from `TreeOptions`.
// (D1372) Drag and drop from `TreeOptions.move`: a row drags away lifted
// (`surface-container-high`, elevation 4); a branch under the pointer takes the
// drop look (a 2px `primary` outline over `primary` at 8%) and a drop on it
// reports a `TreeMove`.
// (D1373) A drag held 700 ms over a shut branch opens it (`toggle`).
// (D1503) `TreeOptions.height` virtualises the rows.
// (D1506) A tree table's rows drag too.
// ponytail: a virtual tree assumes one row height (a loading child row makes its
// row taller).
// (D1330) A tree's per-node states, by key: `disabled` nodes are drawn at 38%,
// take focus but no pick and say Disabled; an open node in `loading` is Busy and
// its children wait under a "Loading" row.
// (D1342) F2 on a node asks, through `rename`, to rename it; while `renaming`
// names a node (0: none) its content is a 24 tall outlined field over the
// caller's `name` (`name_len` long, told through `typed`), Enter firing
// `commit` and Escape `cancel`.
// (D1372) `move`, when set, lets a tree's rows be dragged onto its branches.
// (D1503) With `height` above 0 the tree stands in a virtual viewport that tall,
// scrolled to `offset` (reported through `scrolled`): only the rows in view (and
// one either side) are built, and the arrows reveal the rows they move to.
// (D1533) A tree table sorts within each parent when `sorts`: `sort_text` gives a
// row's text in a column (by the row's key), siblings ordered by it, folded, in
// the header's direction -- branches first with `folders_first` -- and the
// hierarchy never flattens. With `footer` a counts line closes the table.
// (D1534) With `numbered` each row leads with its section number ("2.1.3", its
// place among its siblings at every level) in `body-medium` `on-surface-variant`,
// at least 28 wide; the current row's number is `primary` at weight 600.
// (D1538) An outline with `has_filter` stands a filter field over its rows
// (`filter`, `filter_len`, reported through `filtering`) that narrows them by
// `sort_text` (column 0).
type TreeOptions = struct { disabled: []const widget.Key, loading: []const widget.Key, rename: widget.Change[widget.Key], renaming: widget.Key, name: []u8, name_len: usize, typed: widget.Change[str], commit: widget.Submit, cancel: widget.Submit, move: widget.Change[TreeMove], height: f32, offset: f32, scrolled: widget.Change[f32], sorts: bool, sort_ctx: *void, sort_text: fn(*void, widget.Key, usize) -> str, folders_first: bool, footer: bool, numbered: bool, filter: []u8, filter_len: usize, filtering: widget.Change[str], has_filter: bool, bar_view: f32, bar_scale: f32, centered: []const bool }

// (D1534) Row `at`'s section number into `out`: its place among its siblings,
// then its parent's, up to the root, written root first ("2.1.3").
fn section_number(visible: []const TreeRow, at: usize, out: []u8) -> usize {
    var places: [32]usize = zero
    var depth = 0usize
    var walk = at
    var want = visible[at].depth
    var walking = true
    while walking && depth < places.len {
        places[depth] = visible[walk].index + 1usize
        depth += 1usize
        if want == 0usize {
            walking = false
        } else {
            want = want - 1usize
            while walk > 0usize && visible[walk].depth != want { walk = walk - 1usize }
        }
    }
    var n = 0usize
    while depth > 0usize {
        depth = depth - 1usize
        n = footer_decimal(out, n, places[depth])
        if depth > 0usize && n < out.len {
            out[n] = 46u8
            n += 1usize
        }
    }
    ret n
}

// (D1534, docs/ux/components/Outline, follow mode) The heading current for a
// document scrolled so: of the headings' tops (in the document, in order), the
// last whose top has crossed 25% of the viewport's height from its top; the
// first when none has.
fn outline_follow(tops: []const f32, scrolled: f32, viewport: f32) -> usize {
    let line = scrolled + viewport * 0.25
    var current = 0usize
    var i = 0usize
    while i < tops.len {
        if tops[i] <= line { current = i }
        i += 1usize
    }
    ret current
}

// (D1533) A tree source whose siblings come in sorted order: each parent's order
// is worked out once, when its first child is asked for, and kept on a stack as
// deep as the walk goes, since `flatten` visits a parent's children depth first.
type SortedTree = struct { inner: TreeSource, ctx: *void, text: fn(*void, widget.Key, usize) -> str, column: usize, descending: bool, folders_first: bool, arena: *mem.Arena, parents: [32]widget.Key, orders: [32][]usize, depth: usize }

fn sorted_count(ctx: *void, parent: widget.Key) -> usize {
    let s = mem.cast[*SortedTree](ctx)
    ret s.inner.count(s.inner.ctx, parent)
}

fn sorted_has_children(ctx: *void, node: widget.Key) -> bool {
    let s = mem.cast[*SortedTree](ctx)
    ret s.inner.has_children(s.inner.ctx, node)
}

fn sorted_build(ctx: *void, a: *mem.Arena, node: widget.Key, out: *widget.Node) -> err {
    let s = mem.cast[*SortedTree](ctx)
    ret s.inner.build(s.inner.ctx, a, node, out)
}

// Whether sibling `left` (by its source index) goes before `right`.
fn sorted_before(s: *SortedTree, parent: widget.Key, left: usize, right: usize) -> bool {
    let left_key = s.inner.key(s.inner.ctx, parent, left)
    let right_key = s.inner.key(s.inner.ctx, parent, right)
    if s.folders_first {
        let left_branch = s.inner.has_children(s.inner.ctx, left_key)
        let right_branch = s.inner.has_children(s.inner.ctx, right_key)
        if left_branch != right_branch { ret left_branch }
    }
    let left_text = s.text(s.ctx, left_key, s.column)
    let right_text = s.text(s.ctx, right_key, s.column)
    var at = 0usize
    while at < left_text.len && at < right_text.len {
        let x = folded(left_text[at])
        let y = folded(right_text[at])
        if x != y {
            if s.descending { ret x > y }
            ret x < y
        }
        at += 1usize
    }
    if left_text.len == right_text.len { ret left < right }
    if s.descending { ret left_text.len > right_text.len }
    ret left_text.len < right_text.len
}

fn sorted_key(ctx: *void, parent: widget.Key, index: usize) -> widget.Key {
    let s = mem.cast[*SortedTree](ctx)
    var slot = 0usize
    var found = false
    while slot < s.depth {
        if s.parents[slot] == parent {
            found = true
            break
        }
        slot += 1usize
    }
    if !found {
        let count = s.inner.count(s.inner.ctx, parent)
        let (order, order_error) = mem.alloc[usize](s.arena, count + 1usize)
        if order_error != ok || s.depth == s.parents.len { ret s.inner.key(s.inner.ctx, parent, index) }
        // Insertion into a sorted prefix, stable for equal texts.
        var placed = 0usize
        while placed < count {
            var at = placed
            while at > 0usize && sorted_before(s, parent, placed, order[at - 1usize]) {
                order[at] = order[at - 1usize]
                at = at - 1usize
            }
            order[at] = placed
            placed += 1usize
        }
        slot = s.depth
        s.parents[slot] = parent
        s.orders[slot] = order[0usize..count]
        s.depth += 1usize
    }
    let order = s.orders[slot]
    if index >= order.len { ret s.inner.key(s.inner.ctx, parent, index) }
    ret s.inner.key(s.inner.ctx, parent, order[index])
}

// (D1538, docs/ux/components/Outline, filter) A source narrowed to the nodes
// whose text holds `needle` (folded) and their ancestors.
// ponytail: each count and key walks the subtree again, O(nodes * depth) a row;
// keep the kept children per parent if outlines grow past a few hundred headings.
type FilteredTree = struct { inner: TreeSource, ctx: *void, text: fn(*void, widget.Key, usize) -> str, needle: []const u8 }

fn filter_keeps(f: *FilteredTree, node: widget.Key) -> bool {
    if contains_folded(f.text(f.ctx, node, 0usize), f.needle) { ret true }
    ret filtered_count(mem.cast[*void](f), node) > 0usize
}

fn filtered_count(ctx: *void, parent: widget.Key) -> usize {
    let f = mem.cast[*FilteredTree](ctx)
    if !f.inner.has_children(f.inner.ctx, parent) && parent != 0u64 { ret 0usize }
    let count = f.inner.count(f.inner.ctx, parent)
    var kept = 0usize
    var i = 0usize
    while i < count {
        if filter_keeps(f, f.inner.key(f.inner.ctx, parent, i)) { kept += 1usize }
        i += 1usize
    }
    ret kept
}

fn filtered_key(ctx: *void, parent: widget.Key, index: usize) -> widget.Key {
    let f = mem.cast[*FilteredTree](ctx)
    let count = f.inner.count(f.inner.ctx, parent)
    var kept = 0usize
    var i = 0usize
    while i < count {
        let node = f.inner.key(f.inner.ctx, parent, i)
        if filter_keeps(f, node) {
            if kept == index { ret node }
            kept += 1usize
        }
        i += 1usize
    }
    ret 0u64
}

fn filtered_has_children(ctx: *void, node: widget.Key) -> bool {
    ret filtered_count(ctx, node) > 0usize
}

fn filtered_build(ctx: *void, a: *mem.Arena, node: widget.Key, out: *widget.Node) -> err {
    let f = mem.cast[*FilteredTree](ctx)
    ret f.inner.build(f.inner.ctx, a, node, out)
}

// (D1538) Under `parent`: every node counted into `all`, the matches into `hits`,
// and each kept branch into `open` (so the results stand expanded).
fn filter_walk(f: *FilteredTree, parent: widget.Key, open: []widget.Key, opened: *usize, hits: *usize, all: *usize) {
    let count = f.inner.count(f.inner.ctx, parent)
    var i = 0usize
    while i < count {
        let node = f.inner.key(f.inner.ctx, parent, i)
        *all = *all + 1usize
        if contains_folded(f.text(f.ctx, node, 0usize), f.needle) { *hits = *hits + 1usize }
        if f.inner.has_children(f.inner.ctx, node) {
            if *opened < open.len && filtered_count(mem.cast[*void](f), node) > 0usize {
                open[*opened] = node
                *opened = *opened + 1usize
            }
            filter_walk(f, node, open, opened, hits, all)
        }
        i += 1usize
    }
}

// (D1538) The Clear under "No headings match": the filter emptied.
type FilterClear = struct { filtering: widget.Change[str] }

fn filter_clear_fire(ctx: *void) -> err {
    let c = back_of[FilterClear](ctx)
    ret widget.fire_change[str](c.filtering, "")
}

// The source in sorted form, when the options ask for it.
fn sorted_source(a: *mem.Arena, source: TreeSource, column: usize, descending: bool, options: TreeOptions) -> (TreeSource, err) {
    if !options.sorts { ret (source, ok) }
    let (held, held_error) = mem.alloc[SortedTree](a, 1usize)
    if held_error != ok { ret (source, TooLarge) }
    var s: SortedTree = zero
    s.inner = source
    s.ctx = options.sort_ctx
    s.text = options.sort_text
    s.column = column
    s.descending = descending
    s.folders_first = options.folders_first
    s.arena = a
    held[0usize] = s
    ret (TreeSource { ctx: mem.cast[*void](&held[0usize]), count: sorted_count, key: sorted_key, has_children: sorted_has_children, build: sorted_build }, ok)
}

// (D1372) A row dropped on a branch: the dragged node and the branch it goes into.
type TreeMove = struct { node: widget.Key, into: widget.Key }

// (D1372) A tree drag's payload: this tag plus the visible row plus one.
fn tree_payload_tag() -> u64 {
    ret 8796093022208u64
}

// (D1372) Which visible row a drag carries, when it is this tree's.
fn tree_lifted(t: *const control.Theme, count: usize) -> (usize, bool) {
    if mem.address_of(t.runtime) == 0usize { ret (0usize, false) }
    let (payload, has_payload) = widget.dragging(t.runtime)
    if !has_payload || payload <= tree_payload_tag() || payload > tree_payload_tag() + u64(count) { ret (0usize, false) }
    ret (usize(payload - tree_payload_tag() - 1u64), true)
}

// (D1372) A tree row's gestures with moving: taps as before, a drag carrying the
// row, and a drop of another row on a branch.
type TreeRowDrag = struct { pick: *RowPick, runtime: *widget.Runtime, index: usize, key: widget.Key, rows: []const TreeRow, move: widget.Change[TreeMove] }

fn tree_row_gesture(ctx: *void, g: widget.Gesture) -> err {
    let d = mem.cast[*TreeRowDrag](ctx)
    switch g {
    case .DragStart as began:
        ret widget.begin_drag(d.runtime, tree_payload_tag() + u64(d.index) + 1u64)
    case .Drop as dropped:
        if dropped.payload <= tree_payload_tag() || dropped.payload > tree_payload_tag() + u64(d.rows.len) { ret ok }
        let from = usize(dropped.payload - tree_payload_tag() - 1u64)
        if from == d.index { ret ok }
        ret widget.fire_change[TreeMove](d.move, TreeMove { node: d.rows[from].key, into: d.key })
    default:
        ret row_pick_gesture(mem.cast[*void](d.pick), g)
    }
}

// (D1342) F2's report: the node.
fn tree_rename_fire(ctx: *void) -> err {
    let r = mem.cast[*RowPick](ctx)
    ret widget.fire_change[widget.Key](r.pick, r.key)
}

fn tree_rows(a: *mem.Arena, key: widget.Key, t: *const control.Theme, source: TreeSource, expanded: []const widget.Key, selected: []const widget.Key, toggle: widget.Change[widget.Key], pick: widget.Change[widget.Key], guides: bool, columns: []const Column, cells_of: CellSource, extent: f32, width: f32, current: widget.Key, options: TreeOptions, window_first: *usize, window_total: *usize) -> ([]widget.Node, err) {
    var none: []widget.Node = zero
    let count = visible_tree_count(source, expanded, 0u64)
    *window_total = count
    *window_first = 0usize
    let (visible, visible_error) = mem.alloc[TreeRow](a, count)
    if visible_error != ok { ret (none, TooLarge) }
    if flatten(source, expanded, 0u64, 0usize, visible, 0usize) != count { ret (none, TooLarge) }
    let (rows, rows_error) = mem.alloc[widget.Node](a, count)
    if rows_error != ok { ret (none, TooLarge) }
    let (toggles, toggles_error) = mem.alloc[RowPick](a, count)
    if toggles_error != ok { ret (none, TooLarge) }
    let (picks, picks_error) = mem.alloc[RowPick](a, count)
    if picks_error != ok { ret (none, TooLarge) }
    let (keys, keys_error) = mem.alloc[TreeKeys](a, count)
    if keys_error != ok { ret (none, TooLarge) }
    let (siblings, siblings_error) = mem.alloc[TreeSiblings](a, count)
    if siblings_error != ok { ret (none, TooLarge) }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 9usize * count)
    if shortcuts_error != ok { ret (none, TooLarge) }
    let (renames, renames_error) = mem.alloc[RowPick](a, count)
    if renames_error != ok { ret (none, TooLarge) }
    let (moves, moves_error) = mem.alloc[control.FocusTo](a, 9usize * count)
    if moves_error != ok { ret (none, TooLarge) }
    let tabled = columns.len > 0usize
    // looks (docs/ui/looks): the Windows tree list is v3's TcxTreeList, drawn with the measured
    // table look (rows of 19, stripes, the #A6D2FF selection) and +/- boxes for twisties.
    let win = tabled && t.tokens.profile == .Windows
    let lin = tabled && t.tokens.profile == .Linux
    var win_look = zero_look()
    if win {
        style.windows_dark_enter(t.tokens)
        win_look = windows_table_look()
    }
    // looks5-e: a list with rows has the #F4F4F4 line under its header, an empty one none (live captures)
    if win && count > 0usize && !win_look.crisp { win_look.header_line = gl.rgb(0xF4F4F4u32) }
    // (D1372) Moving: the row a drag carries, and the gestures a row takes.
    let moving = widget.change_set[TreeMove](options.move.invoke)
    let (lifted_row, has_lifted_row) = tree_lifted(t, count)
    let (drags, drags_error) = mem.alloc[TreeRowDrag](a, count)
    if drags_error != ok { ret (none, TooLarge) }
    let touch = density_of(t) == 2usize
    var step = control.if_else(touch, 24.0, 20.0)
    // the Linux look (libadwaita 1.5 tree view): 17 px a level, rows of 23
    if lin { step = 18.0 }
    var row_extent = extent
    if !(row_extent > 0.0) {
        row_extent = control.if_else(touch, 48.0, 32.0)
        if tabled { row_extent = table_row_height(t) }
        if win { row_extent = gl.v3().row_height }
    }
    let start = control.if_else(tabled, 0.0, 4.0)
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let flat = style.Length { Px: 0.0 }
    // (D1452, docs/ux/components/Outline, motion) The current marker slides
    // between rows over `duration-medium-2` on `ease-standard`: the current row's
    // place eases on the outline (slot `key + 1048611`) and the bar stands the
    // part still to come away from its row; reduced motion moves it at once.
    var current_at = 0usize
    var has_current = false
    var seek = 0usize
    while current != 0u64 && seek < count {
        if visible[seek].key == current {
            current_at = seek
            has_current = true
        }
        seek += 1usize
    }
    var marker_at = f32(current_at)
    if has_current { marker_at = control.eased_on(t, key, key + 1048611u64, f32(current_at), false, t.tokens.durations.medium2) }
    // (D1503) A virtual tree builds the rows in view only.
    let virtual = options.height > 0.0
    var first = 0usize
    var stop = count
    if virtual {
        let (view_first, view_count) = widget.visible_range(options.offset, options.height, count, row_extent)
        first = view_first
        stop = view_first + view_count
        if stop > count { stop = count }
        *window_first = first
    }
    let (reveals, reveals_error) = mem.alloc[VirtualMove](a, 4usize * count)
    if reveals_error != ok { ret (none, TooLarge) }
    let (reveal_keys, reveal_keys_error) = mem.alloc[widget.Shortcut](a, 4usize * count)
    if reveal_keys_error != ok { ret (none, TooLarge) }
    var i = first
    while i < stop {
        let entry = visible[i]
        let open = entry.open
        let chosen = is_selected(selected, entry.key)
        let lined = tabled && !win && !lin && i + 1usize < count
        let tall = row_extent - control.if_else(lined, t.tokens.sizes.divider, 0.0)
        // The twisty, or its blank for a leaf.
        var twisty = widget.box(0u64, control.sized_style(24.0, 24.0), zero)
        if win { twisty = widget.box(0u64, control.sized_style(14.0, tall), zero) }
        if lin { twisty = widget.box(0u64, control.sized_style(22.0, tall), zero) }
        if lin && entry.branch {
            toggles[i] = RowPick { key: entry.key, pick: toggle, double: zero, has_double: false, runtime: zero, drag: 0u64, dropped: zero, has_drop: false }
            let (arrow, arrow_error) = linux_expander(a, t, open, tall)
            if arrow_error != ok { ret (none, arrow_error) }
            twisty = widget.region(key + 1u64 + 2u64 * u64(i), widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&toggles[i]), invoke: row_pick_gesture }, gestures: 1u8, enabled: true, focusable: false }, control.sized_style(22.0, tall), one_node(a, arrow))
        }
        if win && entry.branch {
            toggles[i] = RowPick { key: entry.key, pick: toggle, double: zero, has_double: false, runtime: zero, drag: 0u64, dropped: zero, has_drop: false }
            // DevExpress's expander box, drawn by the library in the light and the dark look
            let (box, box_error) = gl.expander_box(a, open)
            if box_error != ok { ret (none, box_error) }
            let (box_held, box_held_error) = mem.alloc[widget.Node](a, 1usize)
            if box_held_error != ok { ret (none, TooLarge) }
            box_held[0usize] = box
            var hit = control.sized_style(14.0, tall)
            hit.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: 2.0 }, right: flat, bottom: flat }
            if !style.windows_dark_on() { hit.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: 4.0 }, right: flat, bottom: flat } }
            twisty = widget.region(key + 1u64 + 2u64 * u64(i), widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&toggles[i]), invoke: row_pick_gesture }, gestures: 1u8, enabled: true, focusable: false }, hit, box_held[0usize..1usize])
        }
        if entry.branch && !win && !lin {
            toggles[i] = RowPick { key: entry.key, pick: toggle, double: zero, has_double: false, runtime: zero, drag: 0u64, dropped: zero, has_drop: false }
            var kind: control.GlyphKind = .ChevronRight
            if open && t.tokens.motion.reduced { kind = .ChevronDown }
            // The 18 icon (its 1.5 inset kept) centred in the 24 box.
            let (chevron, chevron_error) = control.stroked_glyph(a, muted, kind, 15.0, 18.0 * 1.75 / 24.0)
            if chevron_error != ok { ret (none, chevron_error) }
            let (drawn, drawn_error) = mem.alloc[widget.Node](a, 2usize)
            if drawn_error != ok { ret (none, TooLarge) }
            drawn[1usize] = chevron
            // (D1437, docs/ux/components/TreeTable, motion) The twisty turns a
            // quarter over `duration-short-3` on `ease-standard` as its branch
            // opens or closes (kept on the twisty, slot `+ 1048596`).
            var open_goal: f32 = 0.0
            if open && !t.tokens.motion.reduced { open_goal = 1.0 }
            let twisty_key = key + 1u64 + 2u64 * u64(i)
            let rotation = 1.5707963 * control.eased_on(t, twisty_key, twisty_key + 1048596u64, open_goal, false, t.tokens.durations.short3)
            drawn[0usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: rotation, skew: 0.0, offset: zero }, style.defaults(), drawn[1usize..2usize])
            var box_style = control.sized_style(24.0, 24.0)
            let around = style.Length { Px: 4.5 }
            box_style.padding = style.EdgeLengths { left: around, top: around, right: around, bottom: around }
            twisty = widget.region(key + 1u64 + 2u64 * u64(i), widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&toggles[i]), invoke: row_pick_gesture }, gestures: 1u8, enabled: true, focusable: false }, box_style, drawn[0usize..1usize])
        }
        var built: widget.Node = zero
        let built_error = source.build(source.ctx, a, entry.key, &built)
        if built_error != ok { ret (none, built_error) }
        // (D1342) The node being renamed shows the rename field in its content's place.
        if options.renaming != 0u64 && entry.key == options.renaming {
            var rename_field = control.field_options()
            rename_field.height = 24.0
            rename_field.width = control.max_zero(width - 16.0 - start - f32(entry.depth + 1usize) * step - 40.0)
            let (field_node, field_error) = control.text_field(a, entry.key ^ hash.fnv1a64("tree-rename"), t, "Name", options.name, options.name_len, options.typed, options.commit, rename_field)
            if field_error != ok { ret (none, field_error) }
            let (field_held, field_held_error) = mem.alloc[widget.Node](a, 1usize)
            if field_held_error != ok { ret (none, TooLarge) }
            field_held[0usize] = field_node
            built = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: zero, default_action: zero, cancel_action: options.cancel, keys: zero }, style.defaults(), field_held[0usize..1usize])
        }
        // The indent, with an outline's guides through each ancestor's twisty.
        let indent_width = start + f32(entry.depth) * step
        var indent = widget.box(0u64, control.sized_style(indent_width, tall), zero)
        if guides && !tabled && entry.depth > 0usize {
            let (lines, lines_error) = mem.alloc[widget.Node](a, entry.depth)
            if lines_error != ok { ret (none, TooLarge) }
            var l = 0usize
            while l < entry.depth {
                var line = control.sized_style(t.tokens.sizes.divider, tall)
                line.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
                lines[l] = widget.positioned(0u64, start + 12.0 + f32(l) * step, 0.0, line, zero)
                l += 1usize
            }
            indent = widget.stack(0u64, control.sized_style(indent_width, tall), lines[0usize..entry.depth])
        }
        // round 45: the Windows light tree's dotted lines (gridlook.tree_lines), behind the twisty
        if win && !style.windows_dark_on() {
            var flags = (i & 1usize) << 12usize
            if entry.index + 1usize == entry.siblings { flags = flags | 256usize }
            if entry.depth == 0usize && entry.index == 0usize { flags = flags | 512usize }
            if entry.branch { flags = flags | 1024usize }
            if entry.open { flags = flags | 2048usize }
            var up = i
            var level = entry.depth
            while level > 0usize && up > 0usize {
                up -= 1usize
                if visible[up].depth + 1usize == level {
                    level -= 1usize
                    if visible[up].index + 1usize < visible[up].siblings && level < 8usize { flags = flags | (1usize << level) }
                }
            }
            let (dots, dots_error) = gl.tree_lines(a, entry.depth, flags, 14.0, tall)
            if dots_error != ok { ret (none, dots_error) }
            let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
            if layers_error != ok { ret (none, TooLarge) }
            layers[0usize] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), one_node(a, dots))
            layers[1usize] = twisty
            twisty = widget.stack(0u64, control.sized_style(14.0, tall), layers[0usize..2usize])
        }
        let (lead, lead_error) = mem.alloc[widget.Node](a, 5usize)
        if lead_error != ok { ret (none, TooLarge) }
        lead[0usize] = indent
        lead[1usize] = twisty
        lead[2usize] = widget.box(0u64, control.sized_style(control.if_else(win || lin, 0.0, 8.0), 0.0), zero)
        var lead_count = 3usize
        if options.numbered {
            let (digits, digits_error) = mem.alloc[u8](a, 48usize)
            if digits_error != ok { ret (none, TooLarge) }
            let written = section_number(visible[0usize..count], i, digits)
            var number_text = control.text_options()
            number_text.role = .BodyMedium
            number_text.wrap = .None
            var number_ink = muted
            if has_current && entry.key == current {
                number_ink = style.color(t.tokens, .Primary)
                number_text.weight = 600u32
            }
            let (number, number_error) = control.colored_text(a, 0u64, digits[0usize..written], t, number_text, number_ink)
            if number_error != ok { ret (none, number_error) }
            let (number_held, number_held_error) = mem.alloc[widget.Node](a, 1usize)
            if number_held_error != ok { ret (none, TooLarge) }
            number_held[0usize] = number
            var number_box = style.defaults()
            number_box.min_width = style.Length { Px: 28.0 }
            number_box.padding = style.EdgeLengths { left: flat, top: flat, right: style.Length { Px: 8.0 }, bottom: flat }
            lead[lead_count] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, number_box, number_held[0usize..1usize])
            lead_count += 1usize
        }
        lead[lead_count] = built
        lead_count += 1usize
        var lead_style = style.defaults()
        lead_style.height = style.Length { Px: tall }
        let first_cell = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, lead_style, lead[0usize..lead_count])
        // (D1330) A disabled node takes no pick.
        let off = is_selected(options.disabled, entry.key)
        var row_pick = pick
        if off {
            var no_pick: widget.Change[widget.Key] = zero
            row_pick = no_pick
        }
        picks[i] = RowPick { key: entry.key, pick: row_pick, double: toggle, has_double: entry.branch, runtime: zero, drag: 0u64, dropped: zero, has_drop: false }
        var made: widget.Node = zero
        if tabled {
            let (cells, cells_error) = mem.alloc[widget.Node](a, columns.len)
            if cells_error != ok { ret (none, TooLarge) }
            cells[0usize] = first_cell
            var c = 1usize
            while c < columns.len {
                var extra: widget.Node = zero
                let extra_error = cells_of.cell(cells_of.ctx, a, entry.key, c, &extra)
                if extra_error != ok { ret (none, extra_error) }
                cells[c] = extra
                c += 1usize
            }
            var row_pad = cell_padding(t)
            var row_index = entry.index
            if win { row_index = i }
            if win { row_pad = win_look.pad }
            var tabled_row: widget.Node = zero
            var tabled_error: err = ok
            if lin {
                let (linux_row, linux_error) = linux_tree_row(a, t, columns, cells, entry.key, tall, chosen, pick, toggle, entry.branch, 0.0, 4.0, 0.0)
                tabled_row = linux_row
                tabled_error = linux_error
            } else {
                let (full_row, full_error) = table_row_full(a, t, columns, cells, entry.key, row_index, entry.siblings, tall, chosen, pick, toggle, entry.branch, 2u8, row_pad, false, false, zero, false, 0u32, win_look)
                tabled_row = full_row
                tabled_error = full_error
            }
            if tabled_error != ok { ret (none, tabled_error) }
            made = tabled_row
            // (D1506) A tree table's row drags as a tree's does: an outer region
            // (keyed by the row's key and "tree-drag") takes the drag, and a
            // branch the drop, while the row inside keeps its taps.
            if moving {
                drags[i] = TreeRowDrag { pick: &picks[i], runtime: t.runtime, index: i, key: entry.key, rows: visible[0usize..count], move: options.move }
                var drag_gestures = widget.GESTURE_DRAG
                if entry.branch { drag_gestures = drag_gestures | widget.GESTURE_DROP }
                let (carried, carried_error) = mem.alloc[widget.Node](a, 1usize)
                if carried_error != ok { ret (none, TooLarge) }
                carried[0usize] = tabled_row
                var carried_style = style.defaults()
                if has_lifted_row && lifted_row == i {
                    carried_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
                    carried_style.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 4.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[4usize]) }
                }
                made = widget.region(entry.key ^ hash.fnv1a64("tree-drag"), widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&drags[i]), invoke: tree_row_gesture }, gestures: drag_gestures, enabled: true, focusable: false }, carried_style, carried[0usize..1usize])
            }
        } else {
            let state = control.control_state(t, entry.key, true, chosen)
            var fill = control.with_alpha(style.color(t.tokens, .OnSurface), control.state_opacity(t, state))
            if chosen { fill = style.layer(style.color(t.tokens, .SecondaryContainer), style.color(t.tokens, .OnSecondaryContainer), control.state_opacity(t, state)) }
            if t.tokens.profile == .CupertinoLike {
                // The macOS outline view: no fill at rest, the tertiary fill under the pointer or finger, a grey selection that takes
                // the accent tint while the list holds the keyboard focus.
                fill = style.cup_alpha(style.color(t.tokens, .Text), 0.0)
                if state.hovered { fill = style.cup_fill(t.tokens, 0.9) }
                if state.pressed { fill = style.cup_fill(t.tokens, 1.8) }
                if chosen { fill = style.cup_fill(t.tokens, 2.0) }
                if chosen && state.focused {
                    fill = style.cup_alpha(style.color(t.tokens, .Primary), 0.22)
                    if t.tokens.palette == .Dark { fill = style.cup_alpha(style.color(t.tokens, .Primary), 0.45) }
                }
            }
            var row_style = control.sized_style(control.max_zero(width - 16.0), tall)
            row_style.margin = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: flat, right: style.Length { Px: 8.0 }, bottom: flat }
            row_style.radius = t.tokens.radii.sm
            if t.tokens.profile == .CupertinoLike { row_style.radius = 5.0 }
            // (D1372) Lifted while dragged; the drop look on a branch under it.
            if moving && has_lifted_row && lifted_row == i {
                fill = style.color(t.tokens, .SurfaceContainerHigh)
                row_style.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 4.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[4usize]) }
            }
            var drop_over = false
            if moving && has_lifted_row && lifted_row != i && entry.branch {
                let (row_box, has_row_box) = widget.bounds_for_key(t.runtime, entry.key)
                let at = widget.pointer_position(t.runtime)
                if has_row_box && at.x >= row_box.x && at.x < row_box.x + row_box.width && at.y >= row_box.y && at.y < row_box.y + row_box.height {
                    fill = control.with_alpha(style.color(t.tokens, .Primary), 0.08)
                    row_style.border = style.Border { width: 2.0, color: style.color(t.tokens, .Primary) }
                    drop_over = true
                }
            }
            // (D1373, docs/ux/components/Tree, dragged) Held there 700 ms, a shut
            // branch opens: the hold is an ease on the row (asked every frame a
            // tree moves, so it starts from rest) that fires `toggle` on arriving.
            if moving && entry.branch {
                var hold_goal: f32 = 0.0
                if drop_over && !open { hold_goal = 1.0 }
                let held = control.eased_on(t, entry.key, entry.key ^ hash.fnv1a64("tree-hold"), hold_goal, true, 700u32)
                if drop_over && !open && !(held < 1.0) {
                    let opened = widget.fire_change[widget.Key](toggle, entry.key)
                    if opened != ok { ret (none, opened) }
                }
            }
            row_style.background = paint.Brush { Solid: fill }
            if off { row_style.opacity = t.tokens.states.disabled_content }
            let (inside, inside_error) = mem.alloc[widget.Node](a, 2usize)
            if inside_error != ok { ret (none, TooLarge) }
            inside[0usize] = first_cell
            var parts = 1usize
            if current != 0u64 && entry.key == current {
                var bar = control.sized_style(3.0, control.max_zero(tall - 16.0))
                bar.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
                // (D1502, docs/ux/components/Outline, current) The bar stands at
                // the pane's leading edge: the row's 8 inset before it.
                var bar_x: f32 = 0.0
                if !tabled { bar_x = 0.0 - 8.0 }
                inside[1usize] = widget.positioned(0u64, bar_x, 8.0 + (marker_at - f32(i)) * row_extent, bar, zero)
                parts = 2usize
            }
            let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
            if body_error != ok { ret (none, TooLarge) }
            body[0usize] = widget.stack(0u64, control.sized_style(control.max_zero(width - 16.0), tall), inside[0usize..parts])
            control.focus_look(t)
            var row_gesture = widget.GestureAction { ctx: ctx_of(&picks[i]), invoke: row_pick_gesture }
            var row_gestures = 1u8 | 4u8
            if t.tokens.profile == .CupertinoLike { row_gestures = row_gestures | widget.GESTURE_HOVER }
            if moving {
                drags[i] = TreeRowDrag { pick: &picks[i], runtime: t.runtime, index: i, key: entry.key, rows: visible[0usize..count], move: options.move }
                row_gesture = widget.GestureAction { ctx: ctx_of(&drags[i]), invoke: tree_row_gesture }
                row_gestures = row_gestures | widget.GESTURE_DRAG
                if entry.branch { row_gestures = row_gestures | widget.GESTURE_DROP }
            }
            made = widget.region(entry.key, widget.Region { gesture: row_gesture, gestures: row_gestures, enabled: true, focusable: true }, row_style, body[0usize..1usize])
        }
        // The keyboard: Left collapses or finds the nearest visible parent;
        // Right expands or takes the immediately following first child.
        var parent_key: widget.Key = 0u64
        var has_parent = false
        if entry.depth > 0usize {
            var before = i
            while before > 0usize && !has_parent {
                before -= 1usize
                if visible[before].depth + 1usize == entry.depth {
                    parent_key = visible[before].key
                    has_parent = true
                }
            }
        }
        let has_child = open && i + 1usize < count && visible[i + 1usize].depth == entry.depth + 1usize
        var child_key: widget.Key = 0u64
        if has_child { child_key = visible[i + 1usize].key }
        keys[i] = TreeKeys { key: entry.key, open: open, branch: entry.branch, has_parent: has_parent, has_child: has_child, parent: control.FocusTo { runtime: t.runtime, key: parent_key }, child: control.FocusTo { runtime: t.runtime, key: child_key }, toggle: toggle, pick: pick }
        // (D1342) F2 asks to rename the node.
        renames[i] = RowPick { key: entry.key, pick: options.rename, double: zero, has_double: false, runtime: zero, drag: 0u64, dropped: zero, has_drop: false }
        let base = 9usize * i
        shortcuts[base] = widget.Shortcut { key: 37u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&keys[i]), invoke: tree_collapse } }
        shortcuts[base + 1usize] = widget.Shortcut { key: 39u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&keys[i]), invoke: tree_expand } }
        // Up, Down, Home and End in the same scope: a level fewer than `roving`.
        var bound = base + 2usize
        if mem.address_of(t.runtime) != 0usize && virtual {
            // (D1503) A virtual tree's arrows reveal the row they move to.
            let r = 4usize * i
            if i > 0usize {
                bind_virtual_move(reveals, reveal_keys, r, t.runtime, visible[i - 1usize].key, i - 1usize, count, options.offset, options.height, row_extent, 38u32, options.scrolled)
                shortcuts[bound] = reveal_keys[r]
                bound += 1usize
            }
            if i + 1usize < count {
                bind_virtual_move(reveals, reveal_keys, r + 1usize, t.runtime, visible[i + 1usize].key, i + 1usize, count, options.offset, options.height, row_extent, 40u32, options.scrolled)
                shortcuts[bound] = reveal_keys[r + 1usize]
                bound += 1usize
            }
            bind_virtual_move(reveals, reveal_keys, r + 2usize, t.runtime, visible[0usize].key, 0usize, count, options.offset, options.height, row_extent, 36u32, options.scrolled)
            shortcuts[bound] = reveal_keys[r + 2usize]
            bind_virtual_move(reveals, reveal_keys, r + 3usize, t.runtime, visible[count - 1usize].key, count - 1usize, count, options.offset, options.height, row_extent, 35u32, options.scrolled)
            shortcuts[bound + 1usize] = reveal_keys[r + 3usize]
            bound += 2usize
        } else if mem.address_of(t.runtime) != 0usize {
            if i > 0usize {
                bind_move(moves, shortcuts, bound, t.runtime, visible[i - 1usize].key, 38u32)
                bound += 1usize
            }
            if i + 1usize < count {
                bind_move(moves, shortcuts, bound, t.runtime, visible[i + 1usize].key, 40u32)
                bound += 1usize
            }
            bind_move(moves, shortcuts, bound, t.runtime, visible[0usize].key, 36u32)
            bind_move(moves, shortcuts, bound + 1usize, t.runtime, visible[count - 1usize].key, 35u32)
            bound += 2usize
        }
        siblings[i] = TreeSiblings { visible: visible[0usize..count], parent: entry.parent, toggle: toggle }
        var shifted: input.Modifiers = zero
        shifted.shift = true
        let expand_siblings = widget.Submit { ctx: ctx_of(&siblings[i]), invoke: tree_expand_siblings }
        shortcuts[bound] = widget.Shortcut { key: 56u32, modifiers: shifted, action: expand_siblings }
        shortcuts[bound + 1usize] = widget.Shortcut { key: 42u32, modifiers: shifted, action: expand_siblings }
        bound += 2usize
        // F2 as the hosts report it: X11's function-key range (the Windows host
        // maps VK_F2 there too), which `key_code` folds to 113.
        if widget.change_set[widget.Key](options.rename.invoke) {
            shortcuts[bound] = widget.Shortcut { key: 65471u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&renames[i]), invoke: tree_rename_fire } }
            bound += 1usize
        }
        let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
        if scoped_error != ok { ret (none, TooLarge) }
        scoped[0usize] = made
        var item_sem: widget.Semantics = zero
        item_sem.role = 29u8
        if tabled { item_sem.role = 13u8 }
        item_sem.level = u8(entry.depth + 1usize)
        item_sem.row = u32(entry.index + 1usize)
        item_sem.row_count = u32(entry.siblings)
        if open { item_sem.states = accessibility.STATE_EXPANDED }
        item_sem.actions = accessibility.ACTION_PRESS
        if entry.branch {
            item_sem.actions = item_sem.actions | accessibility.ACTION_EXPAND
            if open { item_sem.actions = accessibility.ACTION_PRESS | accessibility.ACTION_COLLAPSE }
        }
        item_sem.on_action = widget.Change[u32] { ctx: ctx_of(&keys[i]), invoke: tree_action }
        if chosen { item_sem.states = item_sem.states | accessibility.STATE_SELECTED }
        if current != 0u64 && entry.key == current { item_sem.states = item_sem.states | accessibility.STATE_CURRENT }
        if off { item_sem.states = item_sem.states | accessibility.STATE_DISABLED }
        let waiting = open && is_selected(options.loading, entry.key)
        if waiting { item_sem.states = item_sem.states | accessibility.STATE_BUSY }
        let (framed, framed_error) = mem.alloc[widget.Node](a, 1usize)
        if framed_error != ok { ret (none, TooLarge) }
        framed[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[base..bound], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), scoped[0usize..1usize])
        rows[i] = widget.semantics(0u64, item_sem, style.defaults(), framed[0usize..1usize])
        if waiting && !tabled {
            // (D1330, docs/ux/components/Tree, loading child) An 18 ring and
            // "Loading" in `on-surface-variant` one level in, under the node.
            let (ring, ring_error) = control.progress_ring(a, 0u64, t, "Loading", 0.0, true, 18.0)
            if ring_error != ok { ret (none, ring_error) }
            var said = control.text_options()
            said.role = .BodyMedium
            said.wrap = .None
            let (words, words_error) = control.colored_text(a, 0u64, "Loading", t, said, muted)
            if words_error != ok { ret (none, words_error) }
            let (waits, waits_error) = mem.alloc[widget.Node](a, 4usize)
            if waits_error != ok { ret (none, TooLarge) }
            waits[0usize] = widget.box(0u64, control.sized_style(8.0 + start + f32(entry.depth + 1usize) * step + 24.0 + 8.0, tall), zero)
            waits[1usize] = ring
            waits[2usize] = words
            waits[3usize] = widget.flex(entry.key ^ hash.fnv1a64("tree-loading"), ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, control.sized_style(control.max_zero(width), tall), waits[0usize..3usize])
            let (paired, paired_error) = mem.alloc[widget.Node](a, 2usize)
            if paired_error != ok { ret (none, TooLarge) }
            paired[0usize] = rows[i]
            paired[1usize] = waits[3usize]
            rows[i] = widget.flex(row_derived(entry.key, "tree-loading-pair"), ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), paired[0usize..2usize])
        }
        i += 1usize
    }
    if tabled && !win && !lin {
        i = first
        while i + 1usize < stop {
            let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
            if pair_error != ok { ret (none, TooLarge) }
            pair[0usize] = rows[i]
            var rule = style.defaults()
            rule.height = style.Length { Px: t.tokens.sizes.divider }
            rule.background = paint.Brush { Solid: style.color(t.tokens, .OutlineVariant) }
            pair[1usize] = widget.box(0u64, rule, zero)
            rows[i] = widget.flex(row_derived(visible[i].key, "row-rule"), ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), pair[0usize..2usize])
            i += 1usize
        }
    }
    ret (rows[first..stop], ok)
}

// A tree: the visible rows (the expanded nodes' children only) in a column
// `width` wide, each a tap region keyed by its node reporting it through `pick`,
// its disclosure mark and Left/Right reporting it through `toggle` (the caller
// keeps `expanded`), `selected` marking any number; a tree of tree items in the
// tree named `label`.
fn tree(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: TreeSource, expanded: []const widget.Key, selected: []const widget.Key, toggle: widget.Change[widget.Key], pick: widget.Change[widget.Key], extent: f32, width: f32) -> (widget.Node, err) {
    let (made, made_error) = treed(a, key, t, label, source, expanded, selected, toggle, pick, false, extent, width, 0u64)
    ret (made, made_error)
}

// An outline: a tree with a guide line down each level's indent.
fn outline(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: TreeSource, expanded: []const widget.Key, selected: []const widget.Key, toggle: widget.Change[widget.Key], pick: widget.Change[widget.Key], extent: f32, width: f32) -> (widget.Node, err) {
    let (made, made_error) = treed(a, key, t, label, source, expanded, selected, toggle, pick, true, extent, width, 0u64)
    ret (made, made_error)
}

// v2 (D981, docs/ux/components/Outline): the outline under its header -- 40
// tall (48 on touch), "Outline" in `title-small` `on-surface` 16 in, and a
// Collapse all text button (keyed `key + 2`) firing `collapse` at its end --
// with the `current` node, the heading whose section is in view, marked by its
// 3px `primary` bar and reported Current.
// (D1502) The bar stands at the pane's leading edge.
// (D1534) Numbers and follow mode: `outline_with` passes `TreeOptions`, whose
// `numbered` leads each heading with its section number, and `outline_follow`
// finds the current heading from the document's scroll.
// (D1538) The filter field and its count (`TreeOptions.has_filter`).
// ponytail: the label's own 600 weight is the caller's.
fn outline_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: TreeSource, expanded: []const widget.Key, selected: []const widget.Key, toggle: widget.Change[widget.Key], pick: widget.Change[widget.Key], current: widget.Key, collapse: *const widget.Submit, extent: f32, width: f32) -> (widget.Node, err) {
    let (made, made_error) = treed(a, key, t, label, source, expanded, selected, toggle, pick, true, extent, width, current)
    if made_error != ok { ret (zero, made_error) }
    var heading = control.text_options()
    heading.role = .TitleSmall
    heading.wrap = .None
    let (title, title_error) = control.colored_text(a, 0u64, "Outline", t, heading, style.color(t.tokens, .OnSurface))
    if title_error != ok { ret (zero, title_error) }
    var plain = control.button_options()
    plain.variant = .Plain
    let (fold, fold_error) = control.button(a, key + 2u64, t, "Collapse all", collapse, plain)
    if fold_error != ok { ret (zero, fold_error) }
    let (bar_parts, bar_parts_error) = mem.alloc[widget.Node](a, 3usize)
    if bar_parts_error != ok { ret (zero, TooLarge) }
    bar_parts[0usize] = title
    bar_parts[1usize] = widget.spacer(0u64, 1.0)
    bar_parts[2usize] = fold
    var band = control.sized_style(width, control.if_else(density_of(t) == 2usize, 48.0, 40.0))
    band.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    let flat = style.Length { Px: 0.0 }
    band.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: flat, right: style.Length { Px: 4.0 }, bottom: flat }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, band, bar_parts[0usize..3usize])
    parts[1usize] = made
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..2usize]), ok)
}

// (D1534) An outline with `TreeOptions` (numbers).
// (D1538, docs/ux/components/Outline, filter) With `has_filter` a 32 outlined
// "Filter headings" field (keyed `key + 4194304`, clear of the twisties' odd
// keys) stands under the header, 12 in. Typed into, the outline narrows to the
// matches and their ancestors, every kept branch open, and a `body-small`
// `on-surface-variant` count 40 tall closes it ("2 of 38 headings", a polite
// status); with no match, "No headings match" and a Clear (keyed
// `key + 4194305`) that empties the filter.
// ponytail: ancestors are not dimmed nor the matched text bold (the rows are the
// caller's); Down into the results and Enter to the first match are not wired.
fn outline_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: TreeSource, expanded: []const widget.Key, selected: []const widget.Key, toggle: widget.Change[widget.Key], pick: widget.Change[widget.Key], current: widget.Key, collapse: *const widget.Submit, extent: f32, width: f32, options: TreeOptions) -> (widget.Node, err) {
    let (lower, lower_count, lower_error) = outline_filter_parts(a, key, t, width, options)
    if lower_error != ok { ret (zero, lower_error) }
    var shown = source
    var opened = expanded
    var closing = lower_count + 1usize
    if options.has_filter && options.filter_len > 0usize {
        let (held, held_error) = mem.alloc[FilteredTree](a, 1usize)
        let (open, open_error) = mem.alloc[widget.Key](a, 256usize)
        if held_error != ok || open_error != ok { ret (zero, TooLarge) }
        held[0usize] = FilteredTree { inner: source, ctx: options.sort_ctx, text: options.sort_text, needle: options.filter[0usize..options.filter_len] }
        var open_n = 0usize
        var hits = 0usize
        var all = 0usize
        filter_walk(&held[0usize], 0u64, open, &open_n, &hits, &all)
        shown = TreeSource { ctx: mem.cast[*void](&held[0usize]), count: filtered_count, key: filtered_key, has_children: filtered_has_children, build: filtered_build }
        opened = open[0usize..open_n]
        let (counted, counted_error) = outline_filter_count(a, key, t, width, hits, all, options.filtering)
        if counted_error != ok { ret (zero, counted_error) }
        lower[closing] = counted
        closing += 1usize
    }
    let (made, made_error) = treed_with(a, key, t, label, shown, opened, selected, toggle, pick, true, extent, width, current, options)
    if made_error != ok { ret (zero, made_error) }
    var heading = control.text_options()
    heading.role = .TitleSmall
    heading.wrap = .None
    let (title, title_error) = control.colored_text(a, 0u64, "Outline", t, heading, style.color(t.tokens, .OnSurface))
    if title_error != ok { ret (zero, title_error) }
    var plain = control.button_options()
    plain.variant = .Plain
    let (fold, fold_error) = control.button(a, key + 2u64, t, "Collapse all", collapse, plain)
    if fold_error != ok { ret (zero, fold_error) }
    let (bar_parts, bar_parts_error) = mem.alloc[widget.Node](a, 3usize)
    if bar_parts_error != ok { ret (zero, TooLarge) }
    bar_parts[0usize] = title
    bar_parts[1usize] = widget.spacer(0u64, 1.0)
    bar_parts[2usize] = fold
    var band = control.sized_style(width, control.if_else(density_of(t) == 2usize, 48.0, 40.0))
    band.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    let flat = style.Length { Px: 0.0 }
    band.padding = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: flat, right: style.Length { Px: 4.0 }, bottom: flat }
    lower[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, band, bar_parts[0usize..3usize])
    lower[lower_count] = made
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), lower[0usize..closing]), ok)
}

// (D1538) The outline's column, its first slot left for the header: the filter
// field in the second when `has_filter`; the next free slot.
fn outline_filter_parts(a: *mem.Arena, key: widget.Key, t: *const control.Theme, width: f32, options: TreeOptions) -> ([]widget.Node, usize, err) {
    var none: []widget.Node = zero
    let (lower, lower_error) = mem.alloc[widget.Node](a, 5usize)
    if lower_error != ok { ret (none, 0usize, TooLarge) }
    if !options.has_filter { ret (lower, 1usize, ok) }
    var field = control.field_options()
    field.width = control.max_zero(width - 24.0)
    field.height = 32.0
    field.placeholder = "Filter headings"
    let (typed, typed_error) = control.text_field(a, key + 4194304u64, t, "Filter headings", options.filter, options.filter_len, options.filtering, zero, field)
    if typed_error != ok { ret (none, 0usize, typed_error) }
    lower[4usize] = typed
    lower[1usize] = widget.padded(0u64, 12.0, 4.0, 12.0, 4.0, style.defaults(), lower[4usize..5usize])
    ret (lower, 2usize, ok)
}

// (D1538) The filter's closing line, 40 tall and centred: "HITS of ALL headings",
// or "No headings match" and a Clear (`key + 4194305`) that empties the filter.
fn outline_filter_count(a: *mem.Arena, key: widget.Key, t: *const control.Theme, width: f32, hits: usize, all: usize, filtering: widget.Change[str]) -> (widget.Node, err) {
    let (said, said_error) = mem.alloc[u8](a, 48usize)
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    let (clears, clears_error) = mem.alloc[FilterClear](a, 1usize)
    let (presses, presses_error) = mem.alloc[widget.Submit](a, 1usize)
    if said_error != ok || parts_error != ok || clears_error != ok || presses_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if hits == 0usize {
        n = control.copy_text(said, "No headings match")
    } else {
        n = control.write_i64(said, i64(hits))
        n += control.copy_text(said[n..48usize], " of ")
        n += control.write_i64(said[n..48usize], i64(all))
        n += control.copy_text(said[n..48usize], " headings")
    }
    var small = control.text_options()
    small.role = .BodySmall
    small.wrap = .None
    let (words, words_error) = control.colored_text(a, 0u64, said[0usize..n], t, small, style.color(t.tokens, .OnSurfaceVariant))
    if words_error != ok { ret (zero, words_error) }
    parts[0usize] = words
    var at = 1usize
    if hits == 0usize {
        clears[0usize] = FilterClear { filtering: filtering }
        presses[0usize] = widget.Submit { ctx: ctx_of(&clears[0usize]), invoke: filter_clear_fire }
        var plain = control.button_options()
        plain.variant = .Plain
        let (clear, clear_error) = control.button(a, key + 4194305u64, t, "Clear", &presses[0usize], plain)
        if clear_error != ok { ret (zero, clear_error) }
        parts[1usize] = clear
        at = 2usize
    }
    parts[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 8.0 }, control.sized_style(width, 40.0), parts[0usize..at])
    var sem: widget.Semantics = zero
    sem.role = 26u8
    sem.label = said[0usize..n]
    sem.live = 1u8
    ret (widget.semantics(0u64, sem, style.defaults(), parts[2usize..3usize]), ok)
}

fn no_cell(ctx: *void, a: *mem.Arena, row_key: widget.Key, column: usize, out: *widget.Node) -> err {
    *out = widget.box(0u64, style.defaults(), zero)
    ret ok
}

// v2 (D981, docs/ux/components/Tree): the rows on `surface` with 4 above and
// below.
fn treed(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: TreeSource, expanded: []const widget.Key, selected: []const widget.Key, toggle: widget.Change[widget.Key], pick: widget.Change[widget.Key], guides: bool, extent: f32, width: f32, current: widget.Key) -> (widget.Node, err) {
    var plain: TreeOptions = zero
    let (made, made_error) = treed_with(a, key, t, label, source, expanded, selected, toggle, pick, guides, extent, width, current, plain)
    ret (made, made_error)
}

// (D1330) A tree with its disabled and loading nodes (`TreeOptions`).
fn tree_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: TreeSource, expanded: []const widget.Key, selected: []const widget.Key, toggle: widget.Change[widget.Key], pick: widget.Change[widget.Key], extent: f32, width: f32, options: TreeOptions) -> (widget.Node, err) {
    let (made, made_error) = treed_with(a, key, t, label, source, expanded, selected, toggle, pick, false, extent, width, 0u64, options)
    ret (made, made_error)
}

fn treed_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: TreeSource, expanded: []const widget.Key, selected: []const widget.Key, toggle: widget.Change[widget.Key], pick: widget.Change[widget.Key], guides: bool, extent: f32, width: f32, current: widget.Key, options: TreeOptions) -> (widget.Node, err) {
    var no_columns: []const Column = zero
    var none_ctx: *void = zero
    var window_first = 0usize
    var window_total = 0usize
    let (rows, rows_error) = tree_rows(a, key, t, source, expanded, selected, toggle, pick, guides, no_columns, CellSource { ctx: none_ctx, cell: no_cell }, extent, width, current, options, &window_first, &window_total)
    if rows_error != ok { ret (zero, rows_error) }
    // (D1503) A virtual tree: its built rows in a viewport `options.height` tall
    // that positions them among all the visible rows.
    if options.height > 0.0 {
        var row_extent = extent
        if !(row_extent > 0.0) { row_extent = control.if_else(density_of(t) == 2usize, 48.0, 32.0) }
        var view_style = style.defaults()
        view_style.width = style.Length { Px: width }
        view_style.height = style.Length { Px: options.height }
        view_style.overflow = .Clip
        view_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
        let (viewed, viewed_error) = mem.alloc[widget.Node](a, 1usize)
        if viewed_error != ok { ret (zero, TooLarge) }
        viewed[0usize] = widget.scroll(key, widget.Scroll { axis: .Vertical, offset: options.offset, overscroll: .Clamp, momentum: true, scrollbar: true, thumb: control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.5), change: options.scrolled, virtual_first: window_first, virtual_count: window_total, virtual_extent: row_extent, fades: false, virtual_extras: zero }, view_style, rows)
        var view_sem: widget.Semantics = zero
        view_sem.role = 28u8
        view_sem.label = label
        ret (widget.semantics(0u64, view_sem, style.defaults(), viewed[0usize..1usize]), ok)
    }
    var column_style = style.defaults()
    column_style.width = style.Length { Px: width }
    column_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    let four = style.Length { Px: 4.0 }
    let flat = style.Length { Px: 0.0 }
    column_style.padding = style.EdgeLengths { left: flat, top: four, right: flat, bottom: four }
    let (column_node, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column_node[0usize] = widget.flex(key, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, column_style, rows)
    var sem: widget.Semantics = zero
    sem.role = 28u8
    sem.label = label
    ret (widget.semantics(0u64, sem, style.defaults(), column_node[0usize..1usize]), ok)
}

// A tree table: the tree's rows under a header of `columns` (the first column
// holding the tree, the others' cells built by `cell` for a row's key), the header
// sorting, reordering and resizing as a table's; a tree in the tree named `label`
// whose items are rows of cells. v2 (D981, docs/ux/components/TreeTable): the
// v2 header row over table rows with full-width dividers on `surface`.
// (D1504) `tree_table_with` takes `TreeOptions`, `height` virtualising the rows.
// (D1533) `options.sorts` sorts within each parent and `options.footer` counts.
fn tree_table(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, columns: []const Column, source: TreeSource, cells_of: CellSource, expanded: []const widget.Key, selected: []const widget.Key, toggle: widget.Change[widget.Key], pick: widget.Change[widget.Key], sort_column: usize, descending: bool, sort: widget.Change[usize], reorder: widget.Change[Reorder], resize: widget.Change[ColumnResize], extent: f32) -> (widget.Node, err) {
    var plain_tree: TreeOptions = zero
    let (made, made_error) = tree_table_with(a, key, t, label, columns, source, cells_of, expanded, selected, toggle, pick, sort_column, descending, sort, reorder, resize, extent, plain_tree)
    ret (made, made_error)
}

// (D1504, docs/ux/components/TreeTable) A tree table with `options`: with
// `options.height` above 0 its rows stand under the header in a virtual viewport
// that tall (keyed `key + 2`), only those in view built, the arrows revealing
// their rows (as `TreeOptions` does for a tree, D1503).
fn tree_table_with(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, columns: []const Column, source: TreeSource, cells_of: CellSource, expanded: []const widget.Key, selected: []const widget.Key, toggle: widget.Change[widget.Key], pick: widget.Change[widget.Key], sort_column: usize, descending: bool, sort: widget.Change[usize], reorder: widget.Change[Reorder], resize: widget.Change[ColumnResize], extent: f32, options: TreeOptions) -> (widget.Node, err) {
    if columns.len == 0usize { ret (zero, TooLarge) }
    // looks (docs/ui/looks): under the Windows profile the header and rows take the measured v3 table look
    var head_look = zero_look()
    var no_flags: []const bool = zero
    var head_height = header_height(t)
    var head_pad = cell_padding(t)
    var row_height_of = extent
    let lin = t.tokens.profile == .Linux
    // the Linux look: a 30 high header under a 1 px rule (libadwaita 1.5 tree view), rows of 23
    if lin {
        head_height = 31.0
        if !(row_height_of > 0.0) { row_height_of = 23.0 }
    }
    if t.tokens.profile == .Windows {
        style.windows_dark_enter(t.tokens)
        head_look = windows_table_look()
        // round 45: captions the capture centres (`TreeOptions.centered`)
        head_look.center_head = options.centered
        // looks5-e: the #F4F4F4 line under the header of a list with rows (live captures); an empty list has none
        if source.count(source.ctx, 0u64) > 0usize && !head_look.crisp { head_look.header_line = gl.rgb(0xF4F4F4u32) }
        head_height = head_look.header_height
        head_pad = head_look.pad
        if !(row_height_of > 0.0) { row_height_of = gl.v3().row_height }
    }
    var head: widget.Node = zero
    if lin {
        let (linux_head, linux_head_error) = linux_tree_header(a, key, t, columns, sort_column, sort, reorder, true, 5.0)
        if linux_head_error != ok { ret (zero, linux_head_error) }
        head = linux_head
    } else {
        let (generic_head, generic_head_error) = header_cells_numeric(a, key, t, columns, sort_column, descending, sort, reorder, resize, head_height, head_pad, 0.0, 0u64, no_flags, no_flags, head_look, zero, 0u64)
        if generic_head_error != ok { ret (zero, generic_head_error) }
        head = generic_head
    }
    var width: f32 = 0.0
    var c = 0usize
    while c < columns.len {
        width += columns[c].width
        c += 1usize
    }
    var table_first = 0usize
    var table_total = 0usize
    let (ordered, ordered_error) = sorted_source(a, source, sort_column, descending, options)
    if ordered_error != ok { ret (zero, ordered_error) }
    let (rows, rows_error) = tree_rows(a, key + 128u64, t, ordered, expanded, selected, toggle, pick, false, columns, cells_of, row_height_of, width, 0u64, options, &table_first, &table_total)
    if rows_error != ok { ret (zero, rows_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, rows.len + 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = head
    var part_count = 1usize
    if options.height > 0.0 {
        var row_extent = row_height_of
        if !(row_extent > 0.0) { row_extent = table_row_height(t) }
        var view_style = style.defaults()
        view_style.width = style.Length { Px: width }
        view_style.height = style.Length { Px: options.height }
        view_style.overflow = .Clip
        var scroll_thumb = control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.5)
        // looks3-e: under the Windows profile v3's bar stands beside the table (below); the viewport's own thumb is invisible
        if t.tokens.profile == .Windows { scroll_thumb = control.with_alpha(scroll_thumb, 0.0) }
        // libadwaita's overlay scroll bar is not drawn until the pointer moves it
        if lin { scroll_thumb = control.with_alpha(scroll_thumb, 0.0) }
        parts[1usize] = widget.scroll(key + 2u64, widget.Scroll { axis: .Vertical, offset: options.offset, overscroll: .Clamp, momentum: true, scrollbar: true, thumb: scroll_thumb, change: options.scrolled, virtual_first: table_first, virtual_count: table_total, virtual_extent: row_extent, fades: false, virtual_extras: zero }, view_style, rows)
        part_count = 2usize
    } else {
        var r = 0usize
        while r < rows.len {
            parts[1usize + r] = rows[r]
            r += 1usize
        }
        part_count = rows.len + 1usize
    }
    if options.footer {
        let (footer, footer_error) = tree_table_footer(a, key + 3u64, t, table_total, selected.len, width)
        if footer_error != ok { ret (zero, footer_error) }
        parts[part_count] = footer
        part_count += 1usize
    }
    var column_style = style.defaults()
    column_style.width = style.Length { Px: width }
    column_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    // looks3-e: the empty part of a v3 tree list is the window colour
    if t.tokens.profile == .Windows { column_style.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) } }
    if lin { column_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLowest) } }
    let (column_node, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, column_style, parts[0usize..part_count])
    if t.tokens.profile == .Windows && options.height > 0.0 && f32(table_total) * control.if_else(row_height_of > 0.0, row_height_of, 19.0) > options.height {
        // looks3-e: v3's 16 wide bar beside header and rows, as tall as both
        var row_pitch = row_height_of
        if !(row_pitch > 0.0) { row_pitch = gl.v3().row_height }
        // round 17: a list shown as the top of a taller one (a clipped capture) keeps the taller list's bar
        var bar_view = options.height
        if options.bar_view > 0.0 { bar_view = options.bar_view }
        control.set_scroll_bar_crisp(true)
        let (bar, bar_error) = control.windows_scroll_bar(a, key + 3300u64, t, true, head_height + 1.0 + bar_view - 1.0, bar_view, f32(table_total) * row_pitch * control.if_else(options.bar_scale > 0.0 && t.tokens.palette != .Dark, options.bar_scale, 1.0), options.offset)
        control.set_scroll_bar_crisp(false)
        if bar_error != ok { ret (zero, bar_error) }
        let (beside, beside_error) = mem.alloc[widget.Node](a, 2usize)
        if beside_error != ok { ret (zero, TooLarge) }
        beside[0usize] = column_node[0usize]
        beside[1usize] = bar
        if t.tokens.palette != .Dark {
            // round 17: the live bar's top row is #F3F3F3 over the #F0F0F0 track (every tree list capture)
            let (lit, lit_error) = mem.alloc[widget.Node](a, 2usize)
            if lit_error != ok { ret (zero, TooLarge) }
            var lit_row = control.sized_style(16.0, 1.0)
            lit_row.background = paint.Brush { Solid: gl.rgb(0xF3F3F3u32) }
            lit[0usize] = bar
            lit[1usize] = widget.positioned(0u64, 1.0, 0.0, style.defaults(), one_node(a, widget.box(0u64, lit_row, zero)))
            beside[1usize] = widget.stack(0u64, style.defaults(), lit[0usize..2usize])
        }
        column_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), beside[0usize..2usize])
    }
    if lin {
        // the scrolled window's 1 px frame
        var frame = control.sized_style(width + 2.0, head_height + options.height + 2.0)
        if !(options.height > 0.0) { frame = style.defaults() }
        frame.border = style.Border { width: 1.0, color: control.linux_frame_for(t) }
        frame.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: 1.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
        frame.overflow = .Clip
        frame.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLowest) }
        column_node[0usize] = widget.box(0u64, frame, one_node(a, column_node[0usize]))
    }
    var sem: widget.Semantics = zero
    sem.role = accessibility.ROLE_TREE_GRID
    sem.label = label
    sem.row_count = u32(table_total)
    sem.column_count = u32(columns.len)
    ret (widget.semantics(0u64, sem, style.defaults(), column_node[0usize..1usize]), ok)
}

// (D1533, docs/ux/components/TreeTable) The footer: "11 items shown, 1 selected"
// in `body-small` `on-surface-variant`, 32 tall, 16 in; "1 item" in the
// singular, the selection left out when there is none.
fn tree_table_footer(a: *mem.Arena, key: widget.Key, t: *const control.Theme, shown: usize, chosen: usize, width: f32) -> (widget.Node, err) {
    let (words, words_error) = mem.alloc[u8](a, 64usize)
    if words_error != ok { ret (zero, TooLarge) }
    var n = footer_decimal(words, 0usize, shown)
    if shown == 1usize { n = footer_append(words, n, " item shown") } else { n = footer_append(words, n, " items shown") }
    if chosen != 0usize {
        n = footer_append(words, n, ", ")
        n = footer_decimal(words, n, chosen)
        n = footer_append(words, n, " selected")
    }
    var caption = control.text_options()
    caption.role = .BodySmall
    caption.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, words[0usize..n], t, caption, style.color(t.tokens, .OnSurfaceVariant))
    if said_error != ok { ret (zero, said_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = said
    var bar = style.defaults()
    bar.width = style.Length { Px: width }
    bar.height = style.Length { Px: 32.0 }
    let sixteen = style.Length { Px: 16.0 }
    let none = style.Length { Px: 0.0 }
    bar.padding = style.EdgeLengths { left: sixteen, top: none, right: sixteen, bottom: none }
    ret (widget.flex(key, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bar, held[0usize..1usize]), ok)
}

fn footer_append(out: []u8, at: usize, text: str) -> usize {
    var n = at
    var i = 0usize
    while i < text.len && n < out.len {
        out[n] = text[i]
        n += 1usize
        i += 1usize
    }
    ret n
}

fn footer_decimal(out: []u8, at: usize, value: usize) -> usize {
    var digits: [20]u8 = zero
    var count = 0usize
    var rest = value
    while true {
        digits[count] = u8(48usize + rest % 10usize)
        count += 1usize
        rest = rest / 10usize
        if rest == 0usize { break }
    }
    var n = at
    while count > 0usize && n < out.len {
        count = count - 1usize
        out[n] = digits[count]
        n += 1usize
    }
    ret n
}

// ------------------------------------------------------- property editing (D851, P3-02)

// A property of a property grid: its stable key, its name and its group.
type Property = struct { key: widget.Key, name: str, group: str }

// A property grid's source: the count, a property by index, and its editor built
// into the arena -- a field, a checkbox, a select, whatever the caller edits it
// with, keyed by the caller.
type PropertySource = struct { ctx: *void, count: fn(*void) -> usize, property: fn(*void, usize) -> Property, editor: fn(*void, *mem.Arena, usize, *widget.Node) -> err }

fn same_text(a: str, b: str) -> bool {
    if a.len != b.len { ret false }
    var i = 0usize
    while i < a.len {
        if a[i] != b[i] { ret false }
        i += 1usize
    }
    ret true
}

// A group's toggle reporting the group's key.
type GroupToggle = struct { key: widget.Key, toggle: widget.Change[widget.Key] }

fn group_toggle_fire(ctx: *void) -> err {
    let g = mem.cast[*GroupToggle](ctx)
    ret widget.fire_change[widget.Key](g.toggle, g.key)
}

// The stable public key for a property group.
fn property_group_key(group: str) -> widget.Key { ret hash.fnv1a64(group) }

// The stable widget key for a property group's heading in one grid.
fn property_group_heading_key(key: widget.Key, group: str) -> widget.Key { ret key ^ property_group_key(group) }

// A property grid: the properties in source order, a group heading (D826's
// disclosure, keyed by the grid and group name, its group key the stable hash
// of that name) wherever the group changes, shut while its key is in
// `collapsed`, its header reporting the key through `toggle`; under it a row a
// property, the name in the left column (`name_width` wide, a row header in the
// tree) and the editor in the right, `width` wide in all. A table of two columns
// in the tree named `label`. v2 (D983): drawn as `property_grid_of`.
fn property_grid(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: PropertySource, collapsed: []const widget.Key, toggle: widget.Change[widget.Key], name_width: f32, width: f32) -> (widget.Node, err) {
    let (made, made_error) = property_grid_of(a, key, t, label, source, collapsed, toggle, name_width, width, property_grid_options())
    ret (made, made_error)
}

// A property's standing (D983): whether it differs from its default, and the
// message saying what is wrong with it (empty when nothing is).
type PropertyStatus = struct { modified: bool, message: str }

// A property grid's form (D983): the object's kind and name for the header
// (none when both are empty); the filter field's buffer, length and change (no
// field unless `has_filter`); and each property's status with the reset that
// sets one back to its default by index (neither unless `has_status`).
// (D1544) `selected` is the property row (by key) picked for docs or binding;
// `divide` hears the name column's divider dragged: the new name width.
type PropertyGridOptions = struct { kind: str, name: str, filter: []u8, filter_len: usize, filtering: widget.Change[str], has_filter: bool, status: fn(*void, usize) -> PropertyStatus, has_status: bool, reset: widget.Change[usize], selected: widget.Key, divide: widget.Change[f32], height: f32, pick: widget.Change[widget.Key], has_pick: bool }

// A tap on a row's name picks the row: the application keeps the key and hands it back as `selected`.
type PropertyPick = struct { key: widget.Key, pick: widget.Change[widget.Key] }
fn property_pick_fire(ctx: *void) -> err {
    let p = mem.cast[*PropertyPick](ctx)
    ret widget.fire_change[widget.Key](p.pick, p.key)
}

// (D1544) A property grid's divider drag: the name width is the pointer's
// distance from the grid's (keyed `grid`) start, at least 96 and at most 60% of
// `width`.
type PropertyDivide = struct { runtime: *widget.Runtime, grid: widget.Key, width: f32, divide: widget.Change[f32] }

fn property_divide_drag(ctx: *void, g: widget.Gesture) -> err {
    let d = mem.cast[*PropertyDivide](ctx)
    switch g {
    case .DragMove as moved:
        let (area, has_area) = keyed_bounds_of(d.runtime, d.grid)
        if !has_area { ret ok }
        var named = moved.position.x - area.x
        if named > d.width * 0.6 { named = d.width * 0.6 }
        if named < 96.0 { named = 96.0 }
        ret widget.fire_change[f32](d.divide, named)
    default:
        ret ok
    }
}

fn property_grid_options() -> PropertyGridOptions {
    var out: PropertyGridOptions = zero
    ret out
}

fn folded(c: u8) -> u8 {
    if c >= 65u8 && c <= 90u8 { ret c + 32u8 }
    ret c
}

// Whether `needle` stands in `hay`, ASCII case folded; an empty needle does.
fn contains_folded(hay: str, needle: []const u8) -> bool {
    if needle.len == 0usize { ret true }
    if needle.len > hay.len { ret false }
    var at = 0usize
    while at + needle.len <= hay.len {
        var k = 0usize
        while k < needle.len && folded(hay[at + k]) == folded(needle[k]) { k += 1usize }
        if k == needle.len { ret true }
        at += 1usize
    }
    ret false
}

// v2 (D983, docs/ux/components/PropertyGrid): a header, when there is a kind or
// a name, of the kind in `title-medium` over the name in `body-medium`
// `on-surface-variant`, 8 in; a 32 filter field "Filter properties" (keyed
// `key + 300`) 8 in, the rows narrowed to names holding its text (case
// folded) and a group with none left out. A group heading (keyed by the grid
// and group name, with the stable hash of that name as its group key) is a
// button 32 tall (40 on touch) 8 below the one before: an 18 `chevron-right`
// (`chevron-down` open) in `on-surface-variant` in a 24 box, the `title-small`
// name in `on-surface` and, while shut, "6 properties" in `label-small`
// `on-surface-variant` at the end, under the `on-surface` layer. A property row
// is at least 40 tall (56 on touch), its `body-medium` `on-surface-variant`
// name ellipsised in the `name_width` column, 36 in when grouped (8 + the
// twisty's 24 + 4, under the group names) or 8, and the editor in the rest, 8
// from the end, so every row is `width` wide. With a status, the last 32 of
// the row are the reset slot: a modified property's name turns `on-surface`
// and its slot holds a 32 `refresh` icon button in `on-surface-variant`
// (keyed `key + 400 + index`, named "Reset NAME") reporting the index through
// `reset`; a message stands under the editor in `body-small` `error` after a
// 16 `error` icon, and the row grows.
// (D1453) A modified name asks for a 600 face.
// (D1544) `selected` marks its row `secondary-container`, and with `divide` each
// row's seam drags the name column's width.
// ponytail: read-only and Mixed values are the caller's editors; the divider
// has no resize cursor or keyboard path; no touch list form.
fn property_grid_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: PropertySource, collapsed: []const widget.Key, toggle: widget.Change[widget.Key], name_width: f32, width: f32, options: PropertyGridOptions) -> (widget.Node, err) {
    let total = source.count(source.ctx)
    if total > 256usize { ret (zero, TooLarge) }
    if t.tokens.profile == .Windows {
        let (windows_made, windows_error) = windows_property_grid(a, key, t, label, source, collapsed, toggle, name_width, width, options)
        ret (windows_made, windows_error)
    }
    let touch = density_of(t) == 2usize
    // looks (docs/ui/looks): the Windows property grid is v3's TcxVerticalGrid: 19 px rows, a #F0F0F0
    // row header column and white value cells split by 1 px #A0A0A4 lines, category rows with a +/- box.
    let win = t.tokens.profile == .Windows
    let rule_ink = gl.rgb(0xA0A0A4u32)
    let cup = t.tokens.profile == .CupertinoLike
    // Cupertino: an inset grouped list. Each category is a section: a 13 pt secondary header over a rounded cell block of 44 tall
    // rows (the name in the label colour at the start, the value in the secondary colour at the end) split by inset hairlines.
    var row_min = control.if_else(win, 19.0, control.if_else(touch, 56.0, 40.0))
    var head_h = control.if_else(win, 21.0, control.if_else(touch, 40.0, 32.0))
    var right_pad = control.if_else(win, 0.0, 8.0)
    var inset: f32 = 0.0
    if cup {
        row_min = 44.0
        head_h = 34.0
        right_pad = 16.0
        inset = 16.0
    }
    let needle = options.filter[0usize..options.filter_len]
    var grouped = false
    var g = 0usize
    while g < total {
        if source.property(source.ctx, g).group.len > 0usize { grouped = true }
        g += 1usize
    }
    var start = control.if_else(grouped, 36.0, 8.0)
    if win { start = 6.0 }
    if cup { start = 16.0 }
    let value_width = control.max_zero(width - 2.0 * inset - name_width - control.if_else(win, 1.0, 8.0))
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let flat = style.Length { Px: 0.0 }
    let (rows, rows_error) = mem.alloc[widget.Node](a, total)
    if rows_error != ok { ret (zero, TooLarge) }
    let (blocks, blocks_error) = mem.alloc[widget.Node](a, total + 2usize)
    if blocks_error != ok { ret (zero, TooLarge) }
    let (toggles, toggles_error) = mem.alloc[GroupToggle](a, total)
    if toggles_error != ok { ret (zero, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, total)
    if actions_error != ok { ret (zero, TooLarge) }
    let (resets, resets_error) = mem.alloc[Turn](a, total)
    if resets_error != ok { ret (zero, TooLarge) }
    let (reset_actions, reset_actions_error) = mem.alloc[widget.Submit](a, total)
    if reset_actions_error != ok { ret (zero, TooLarge) }
    var slot: f32 = 0.0
    if options.has_status { slot = 32.0 }
    var block_count = 0usize
    if options.kind.len > 0usize || options.name.len > 0usize {
        var heading = control.text_options()
        heading.wrap = .None
        heading.role = .TitleMedium
        let (kind_node, kind_error) = control.colored_text(a, 0u64, options.kind, t, heading, style.color(t.tokens, .OnSurface))
        if kind_error != ok { ret (zero, kind_error) }
        heading.role = .BodyMedium
        let (name_node, name_error) = control.colored_text(a, 0u64, options.name, t, heading, muted)
        if name_error != ok { ret (zero, name_error) }
        let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
        if pair_error != ok { ret (zero, TooLarge) }
        pair[0usize] = kind_node
        pair[1usize] = name_node
        var head_style = style.defaults()
        let eight = style.Length { Px: 8.0 }
        head_style.padding = style.EdgeLengths { left: eight, top: eight, right: eight, bottom: eight }
        blocks[block_count] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, head_style, pair[0usize..2usize])
        block_count += 1usize
    }
    if options.has_filter {
        var field = control.field_options()
        field.placeholder = "Filter properties"
        field.width = control.max_zero(width - 16.0)
        field.height = 32.0
        let (filter_node, filter_error) = control.text_field(a, key + 300u64, t, "Filter properties", options.filter, options.filter_len, options.filtering, zero, field)
        if filter_error != ok { ret (zero, filter_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = filter_node
        blocks[block_count] = widget.padded(0u64, 8.0, 4.0, 8.0, 4.0, style.defaults(), held[0usize..1usize])
        block_count += 1usize
    }
    var i = 0usize
    while i < total {
        // The group from `i` on: its matching rows into `rows`, then one block.
        let head = source.property(source.ctx, i)
        var end = i
        while end < total && same_text(source.property(source.ctx, end).group, head.group) { end += 1usize }
        let group_key = property_group_key(head.group)
        let open = head.group.len == 0usize || !is_selected(collapsed, group_key)
        var matched = 0usize
        var r = i
        while r < end {
            let p = source.property(source.ctx, r)
            if contains_folded(p.name, needle) {
                if open {
                    var standing: PropertyStatus = zero
                    if options.has_status { standing = options.status(source.ctx, r) }
                    var name_ink = muted
                    if standing.modified { name_ink = style.color(t.tokens, .OnSurface) }
                    if win { name_ink = gl.rgb(0x000000u32) }
                    if cup { name_ink = style.color(t.tokens, .Text) }
                    var caption = control.text_options()
                    caption.role = .BodyMedium
                    caption.wrap = .None
                    caption.ellipsis = "…"
                    caption.max_lines = 1u32
                    if cup { caption.role = .Body }
                    // (D1453) A modified property's name takes a 600 face where
                    // the theme has one.
                    if standing.modified { caption.weight = 600u32 }
                    let (name_node, name_error) = control.colored_text(a, 0u64, p.name, t, caption, name_ink)
                    if name_error != ok { ret (zero, name_error) }
                    let (named, named_error) = mem.alloc[widget.Node](a, 1usize)
                    if named_error != ok { ret (zero, TooLarge) }
                    named[0usize] = name_node
                    var name_sem: widget.Semantics = zero
                    name_sem.role = 31u8
                    name_sem.label = p.name
                    name_sem.row = u32(r + 1usize)
                    name_sem.column = 1u32
                    var name_style = style.defaults()
                    name_style.width = style.Length { Px: name_width }
                    name_style.overflow = .Clip
                    name_style.padding = style.EdgeLengths { left: style.Length { Px: start }, top: flat, right: style.Length { Px: 8.0 }, bottom: flat }
                    let (pair, pair_error) = mem.alloc[widget.Node](a, 3usize)
                    if pair_error != ok { ret (zero, TooLarge) }
                    pair[0usize] = widget.semantics(0u64, name_sem, name_style, named[0usize..1usize])
                    if widget.change_set[f32](options.divide.invoke) {
                        // (D1544) The divider: an 8 wide drag region over the seam
                        // (keyed `key + 600 + index`).
                        let (dividing, dividing_error) = mem.alloc[PropertyDivide](a, 1usize)
                        let (seam, seam_error) = mem.alloc[widget.Node](a, 3usize)
                        if dividing_error != ok || seam_error != ok { ret (zero, TooLarge) }
                        dividing[0usize] = PropertyDivide { runtime: t.runtime, grid: key, width: width, divide: options.divide }
                        seam[0usize] = pair[0usize]
                        seam[2usize] = widget.region(key + 600u64 + u64(r), widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&dividing[0usize]), invoke: property_divide_drag }, gestures: widget.GESTURE_DRAG, enabled: true, focusable: false }, control.sized_style(8.0, row_min), zero)
                        seam[1usize] = widget.positioned(0u64, name_width - 4.0, 0.0, style.defaults(), seam[2usize..3usize])
                        pair[0usize] = widget.stack(0u64, style.defaults(), seam[0usize..2usize])
                    }
                    var editor: widget.Node = zero
                    let editor_error = source.editor(source.ctx, a, r, &editor)
                    if editor_error != ok { ret (zero, editor_error) }
                    let (valued, valued_error) = mem.alloc[widget.Node](a, 1usize)
                    if valued_error != ok { ret (zero, TooLarge) }
                    valued[0usize] = editor
                    if cup {
                        // The value at the row's end.
                        var flush = style.defaults()
                        flush.width = style.Length { Px: control.max_zero(value_width - slot) }
                        valued[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .End, cross: .Center, gap: 0.0 }, flush, mem_one_of(a, editor))
                    }
                    if standing.message.len > 0usize {
                        // The message under the editor; the row grows.
                        let err_ink = style.color(t.tokens, .Error)
                        let (mark, mark_error) = control.icon_square(a, err_ink, .Alert, 16.0)
                        if mark_error != ok { ret (zero, mark_error) }
                        var small = control.text_options()
                        small.role = .BodySmall
                        small.wrap = .None
                        let (said, said_error) = control.colored_text(a, 0u64, standing.message, t, small, err_ink)
                        if said_error != ok { ret (zero, said_error) }
                        let (stacked, stacked_error) = mem.alloc[widget.Node](a, 4usize)
                        if stacked_error != ok { ret (zero, TooLarge) }
                        stacked[0usize] = mark
                        stacked[1usize] = said
                        stacked[2usize] = editor
                        stacked[3usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), stacked[0usize..2usize])
                        valued[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 4.0 }, style.defaults(), stacked[2usize..4usize])
                    }
                    var value_sem: widget.Semantics = zero
                    value_sem.role = 14u8
                    // (D1598) Named by its property, which names the editor in it.
                    value_sem.label = p.name
                    value_sem.row = u32(r + 1usize)
                    value_sem.column = 2u32
                    var value_style = style.defaults()
                    value_style.width = style.Length { Px: control.max_zero(value_width - slot) }
                    pair[1usize] = widget.semantics(0u64, value_sem, value_style, valued[0usize..1usize])
                    var parts_in_row = 2usize
                    if options.has_status {
                        pair[2usize] = widget.box(0u64, control.sized_style(32.0, 32.0), zero)
                        if standing.modified {
                            resets[r] = Turn { index: r, turn: options.reset }
                            reset_actions[r] = widget.Submit { ctx: ctx_of(&resets[r]), invoke: turn_fire }
                            let (named_reset, named_reset_error) = joined(a, "Reset", "", p.name)
                            if named_reset_error != ok { ret (zero, named_reset_error) }
                            let (again, again_error) = glyph_in(a, key + 400u64 + u64(r), t, .Refresh, named_reset, &reset_actions[r], 32.0, t.tokens.sizes.icon_sm, control.with_alpha(style.color(t.tokens, .OnSurface), 0.0), muted, false, true)
                            if again_error != ok { ret (zero, again_error) }
                            pair[2usize] = again
                        }
                        parts_in_row = 3usize
                    }
                    var line_style = style.defaults()
                    line_style.width = style.Length { Px: width - 2.0 * inset }
                    line_style.min_height = style.Length { Px: row_min }
                    // iOS: the 44 pt cell holds its separator, so a row under a hairline is 0.5 short and the pitch stays 44.
                    if cup && matched > 0usize { line_style.min_height = style.Length { Px: row_min - 0.5 } }
                    line_style.padding = style.EdgeLengths { left: flat, top: flat, right: style.Length { Px: right_pad }, bottom: flat }
                    // (D1544) The selected row on `secondary-container`.
                    if options.selected != 0u64 && p.key == options.selected { line_style.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) } }
                    if cup && options.selected != 0u64 && p.key == options.selected { line_style.background = paint.Brush { Solid: style.cup_fill(t.tokens, 1.6) } }
                    let (lined, lined_error) = mem.alloc[widget.Node](a, 1usize)
                    if lined_error != ok { ret (zero, TooLarge) }
                    lined[0usize] = widget.flex(p.key, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, line_style, pair[0usize..parts_in_row])
                    if win {
                        // the row header cell, the seam, the value cell; a 1 px line under the row
                        let (cells, cells_error) = mem.alloc[widget.Node](a, 3usize)
                        if cells_error != ok { ret (zero, TooLarge) }
                        var header_cell = style.defaults()
                        header_cell.width = style.Length { Px: name_width }
                        header_cell.min_height = style.Length { Px: row_min }
                        var header_fill = style.color(t.tokens, .Background)
                        if options.selected != 0u64 && p.key == options.selected { header_fill = gl.rgb(0xA6D2FFu32) }
                        header_cell.background = paint.Brush { Solid: header_fill }
                        var value_cell = style.defaults()
                        value_cell.width = style.Length { Px: value_width }
                        value_cell.min_height = style.Length { Px: row_min }
                        value_cell.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
                        cells[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, header_cell, pair[0usize..1usize])
                        var seam_line = style.defaults()
                        seam_line.width = style.Length { Px: 1.0 }
                        seam_line.background = paint.Brush { Solid: rule_ink }
                        cells[1usize] = widget.box(0u64, seam_line, zero)
                        cells[2usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, value_cell, pair[1usize..2usize])
                        var win_line = style.defaults()
                        win_line.width = style.Length { Px: width }
                        let (stack, stack_error) = mem.alloc[widget.Node](a, 2usize)
                        if stack_error != ok { ret (zero, TooLarge) }
                        stack[0usize] = widget.flex(p.key, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, win_line, cells[0usize..3usize])
                        var under = style.defaults()
                        under.width = style.Length { Px: width }
                        under.height = style.Length { Px: 1.0 }
                        under.background = paint.Brush { Solid: rule_ink }
                        stack[1usize] = widget.box(0u64, under, zero)
                        lined[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), stack[0usize..2usize])
                    }
                    var row_sem: widget.Semantics = zero
                    row_sem.role = 13u8
                    row_sem.row = u32(r + 1usize)
                    row_sem.row_count = u32(total)
                    rows[i + matched] = widget.semantics(0u64, row_sem, style.defaults(), lined[0usize..1usize])
                    if cup && matched > 0usize {
                        // The hairline above every row but the section's first, inset 16.
                        let (split, split_error) = mem.alloc[widget.Node](a, 2usize)
                        if split_error != ok { ret (zero, TooLarge) }
                        var hair = style.defaults()
                        hair.width = style.Length { Px: width - 2.0 * inset - 16.0 }
                        hair.height = style.Length { Px: 0.5 }
                        hair.margin = style.EdgeLengths { left: style.Length { Px: 16.0 }, top: flat, right: flat, bottom: flat }
                        hair.background = paint.Brush { Solid: style.cupertino_separator(t.tokens) }
                        split[0usize] = widget.box(0u64, hair, zero)
                        split[1usize] = rows[i + matched]
                        rows[i + matched] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), split[0usize..2usize])
                    }
                }
                matched += 1usize
            }
            r += 1usize
        }
        if matched == 0usize {
            i = end
            continue
        }
        var shown_rows = matched
        if !open { shown_rows = 0usize }
        var cell_block = style.defaults()
        if cup {
            cell_block.background = paint.Brush { Solid: style.color(t.tokens, .Surface) }
            cell_block.radius = 10.0
            cell_block.overflow = .Clip
            cell_block.margin = style.EdgeLengths { left: style.Length { Px: inset }, top: flat, right: style.Length { Px: inset }, bottom: flat }
        }
        let group_rows = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, cell_block, rows[i..i + shown_rows])
        if head.group.len == 0usize {
            blocks[block_count] = group_rows
        } else {
            toggles[block_count] = GroupToggle { key: group_key, toggle: toggle }
            actions[block_count] = widget.Submit { ctx: ctx_of(&toggles[block_count]), invoke: group_toggle_fire }
            let heading_key = property_group_heading_key(key, head.group)
            let state = control.control_state(t, heading_key, true, false)
            let (chevron, chevron_error) = control.stroked_glyph(a, muted, .ChevronRight, 15.0, 18.0 * 1.75 / 24.0)
            if chevron_error != ok { ret (zero, chevron_error) }
            let (drawn, drawn_error) = mem.alloc[widget.Node](a, 2usize)
            if drawn_error != ok { ret (zero, TooLarge) }
            // (D1438, docs/ux/components/PropertyGrid, motion) The group's chevron
            // turns a quarter over `duration-short-3` as it opens (kept on the
            // heading, slot `+ 1048597`); reduced motion turns at once.
            var open_goal: f32 = 0.0
            if open { open_goal = 1.0 }
            let quarter = 1.5707963 * control.eased_on(t, heading_key, heading_key + 1048597u64, open_goal, false, t.tokens.durations.short3)
            drawn[1usize] = chevron
            drawn[0usize] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: quarter, skew: 0.0, offset: zero }, style.defaults(), drawn[1usize..2usize])
            let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
            if parts_error != ok { ret (zero, TooLarge) }
            parts[0usize] = widget.padded(0u64, 4.5, 4.5, 4.5, 4.5, control.sized_style(24.0, 24.0), drawn[0usize..1usize])
            if win {
                // v3's category row: the grid's plus or minus box, then the caption in bold
                var box_shape = gl.Shape.PlusBox
                if open { box_shape = gl.Shape.MinusBox }
                let (box, box_error) = gl.mark(a, box_shape, gl.rgb(0x919191u32), gl.rgb(0xFFFFFFu32), 11.0, 11.0)
                if box_error != ok { ret (zero, box_error) }
                let (box_held, box_held_error) = mem.alloc[widget.Node](a, 1usize)
                if box_held_error != ok { ret (zero, TooLarge) }
                box_held[0usize] = box
                parts[0usize] = widget.padded(0u64, 5.0, 5.0, 4.0, 5.0, control.sized_style(20.0, 21.0), box_held[0usize..1usize])
            }
            var title = control.text_options()
            title.role = .TitleSmall
            if cup {
                title.role = .BodySmall
                title.size = 13.0
            }
            if win {
                title.role = .BodyMedium
                title.weight = 700u32
            }
            title.wrap = .None
            var group_ink = style.color(t.tokens, .OnSurface)
            if cup { group_ink = style.color(t.tokens, .TextMuted) }
            let (said, said_error) = control.colored_text(a, 0u64, head.group, t, title, group_ink)
            if said_error != ok { ret (zero, said_error) }
            parts[1usize] = said
            parts[2usize] = widget.spacer(0u64, 1.0)
            var p_count = 3usize
            if !open && !win {
                let (counted, counted_error) = mem.alloc[u8](a, 40usize)
                if counted_error != ok { ret (zero, TooLarge) }
                var m = control.write_i64(counted, i64(matched))
                if matched == 1usize { m += control.copy_text(counted[m..40usize], " property") } else { m += control.copy_text(counted[m..40usize], " properties") }
                var small = control.text_options()
                small.role = .LabelSmall
                small.wrap = .None
                let (count_node, count_error) = control.colored_text(a, 0u64, counted[0usize..m], t, small, muted)
                if count_error != ok { ret (zero, count_error) }
                parts[3usize] = count_node
                p_count = 4usize
            }
            var bar_style = style.defaults()
            bar_style.width = style.Length { Px: control.max_zero(width - control.if_else(win, 4.0, 16.0)) }
            let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, bar_style, parts[0usize..p_count])
            var look = style.resolve(t.tokens, .Plain, state)
            look.background = control.with_alpha(style.color(t.tokens, .OnSurface), control.state_opacity(t, state))
            if win { look.background = style.color(t.tokens, .Background) }
            look.foreground = style.color(t.tokens, .OnSurface)
            if win { look.foreground = gl.rgb(0x000000u32) }
            look.border_width = 0.0
            look.opacity = 1.0
            look.radius = 0.0
            look.custom_padding = true
            look.padding = control.if_else(win, 2.0, 8.0)
            look.padding_y = control.max_zero((head_h - 24.0) * 0.5)
            look.min_height = head_h
            look.min_width = width
            if cup {
                look.background = style.cup_alpha(style.color(t.tokens, .Text), 0.0)
                look.padding = 20.0
            }
            var states = 0u32
            if open { states = accessibility.STATE_EXPANDED }
            let (header, header_error) = control.pressable_states(a, heading_key, t, 3u8, head.group, look, true, false, states, 0u32, 0u64, &actions[block_count], content)
            if header_error != ok { ret (zero, header_error) }
            let (stacked, stacked_error) = mem.alloc[widget.Node](a, 2usize)
            if stacked_error != ok { ret (zero, TooLarge) }
            stacked[0usize] = header
            if win {
                // a 1 px line under the category row
                let (capped, capped_error) = mem.alloc[widget.Node](a, 2usize)
                if capped_error != ok { ret (zero, TooLarge) }
                var cap_line = style.defaults()
                cap_line.width = style.Length { Px: width }
                cap_line.height = style.Length { Px: 1.0 }
                cap_line.background = paint.Brush { Solid: rule_ink }
                capped[0usize] = header
                capped[1usize] = widget.box(0u64, cap_line, zero)
                stacked[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), capped[0usize..2usize])
            }
            stacked[1usize] = group_rows
            var group_style = style.defaults()
            if block_count > 0usize && !win { group_style.padding = style.EdgeLengths { left: flat, top: style.Length { Px: 8.0 }, right: flat, bottom: flat } }
            if cup { group_style.padding = style.EdgeLengths { left: flat, top: style.Length { Px: 12.0 }, right: flat, bottom: flat } }
            blocks[block_count] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, group_style, stacked[0usize..2usize])
        }
        block_count += 1usize
        i = end
    }
    var column_style = style.defaults()
    column_style.width = style.Length { Px: width }
    let (column_node, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column_node[0usize] = widget.flex(key, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, column_style, blocks[0usize..block_count])
    var sem: widget.Semantics = zero
    sem.role = 12u8
    sem.label = label
    sem.row_count = u32(total)
    sem.column_count = 2u32
    ret (widget.semantics(0u64, sem, style.defaults(), column_node[0usize..1usize]), ok)
}

// A pair of a key-value editor: the caller's two buffers and their lengths.
type Pair = struct { name: []u8, name_len: usize, value: []u8, value_len: usize }

// An edit of a pair: which, whether the value (else the name), the text typed.
type PairEdit = struct { index: usize, value: bool, text: str }

type PairChange = struct { index: usize, value: bool, edit: widget.Change[PairEdit] }

fn pair_change_fire(ctx: *void, text: str) -> err {
    let c = mem.cast[*PairChange](ctx)
    ret widget.fire_change[PairEdit](c.edit, PairEdit { index: c.index, value: c.value, text: text })
}

type PairRemove = struct { index: usize, remove: widget.Change[usize] }

fn pair_remove_fire(ctx: *void) -> err {
    let r = mem.cast[*PairRemove](ctx)
    ret widget.fire_change[usize](r.remove, r.index)
}

// A key-value editor: a row a pair -- a name field (keyed `key + 1 + 3 * index`),
// a value field (`key + 2 + 3 * index`) and a remove button (`key + 3 + 3 * index`)
// -- every keystroke reaching `edit` with the pair, the side and the text, a
// remove reaching `remove` with the index, and an Add button (keyed
// `key + 3 * pairs.len + 4`) firing `add`; the caller keeps the pairs. A table
// of two columns in the tree named `label`. v2 (D983): drawn as
// `key_value_editor_of`.
fn key_value_editor(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, pairs: []const Pair, edit: widget.Change[PairEdit], remove: widget.Change[usize], add: *const widget.Submit, width: f32) -> (widget.Node, err) {
    let (made, made_error) = key_value_editor_of(a, key, t, label, pairs, edit, remove, add, width, key_value_options())
    ret (made, made_error)
}

// A key-value editor's words (D983): the column labels, the Add button's
// label and the Remove buttons' verb, for localisation.
// (D1259) `secret` marks pairs whose values are masked; `empty_row` adds the
// trailing empty row over the caller's `spare` buffers; `empty_hint` stands
// above an empty list.
// (D1260) `shown` marks the secret values revealed, and `reveal` hears a pair's
// Show value toggle.
// (D1314) With `toggle_mode` set a Table / Text segmented button (keyed
// `key ^ fnv1a64("kv-mode")`) fires it from the other mode; `text_mode` shows the
// pairs as the caller's `text` (`text_len` long, told through `typed`), one
// NAME=value a line, with `text_error` (a line that did not parse) under it.
// (D1327) `ordered` leads each row with a drag handle and lets Alt+Up and
// Alt+Down move it, every move reaching `reorder`.
type KeyValueOptions = struct { name_label: str, value_label: str, add_label: str, remove_label: str, duplicate_message: str, secret: []const bool, empty_row: bool, spare: Pair, empty_name: str, empty_hint: str, shown: []const bool, reveal: widget.Change[usize], text_mode: bool, toggle_mode: widget.Submit, text: []u8, text_len: usize, typed: widget.Change[str], text_error: str, ordered: bool, reorder: widget.Change[Reorder] }

// (D1327) An ordered pair's handle drag: dropped, the row lands where the pointer
// stands among the rows, measured from the first row's top (keyed `first`) by the
// row pitch.
type PairDrag = struct { runtime: *widget.Runtime, first: widget.Key, index: usize, count: usize, pitch: f32, move: widget.Change[Reorder] }

fn pair_drag_gesture(ctx: *void, g: widget.Gesture) -> err {
    let d = mem.cast[*PairDrag](ctx)
    switch g {
    case .DragEnd as at:
        let (top, has_top) = keyed_bounds_of(d.runtime, d.first)
        if !has_top || !(d.pitch > 0.0) || d.count == 0usize { ret ok }
        var to = 0usize
        if at.y > top.y { to = usize((at.y - top.y) / d.pitch) }
        if to >= d.count { to = d.count - 1usize }
        if to == d.index { ret ok }
        ret widget.fire_change[Reorder](d.move, Reorder { from: d.index, to: to })
    default:
        ret ok
    }
}

// (D1314) The pairs as text, one NAME=value a line, into `out`; how many bytes.
fn pairs_text(out: []u8, pairs: []const Pair) -> usize {
    var no_notes: []const PairNote = zero
    ret pairs_text_noted(out, pairs, no_notes)
}

// (D1371) The comment and blank lines that stood before a pair, verbatim, each
// line ending in a newline, in the caller's buffer.
type PairNote = struct { text: []u8, len: usize }

// (D1371, docs/ux/components/KeyValueEditor, mode switch) `pairs_text` that
// writes each pair's note (when `notes` has one for it) before the pair, so
// comments `pairs_parse_noted` kept come back where they were.
fn pairs_text_noted(out: []u8, pairs: []const Pair, notes: []const PairNote) -> usize {
    var n = 0usize
    var i = 0usize
    while i < pairs.len {
        if i > 0usize && n < out.len {
            out[n] = 10u8
            n += 1usize
        }
        if i < notes.len {
            var c = 0usize
            while c < notes[i].len && n < out.len {
                out[n] = notes[i].text[c]
                n += 1usize
                c += 1usize
            }
        }
        var k = 0usize
        while k < pairs[i].name_len && n < out.len {
            out[n] = pairs[i].name[k]
            n += 1usize
            k += 1usize
        }
        if n < out.len {
            out[n] = 61u8
            n += 1usize
        }
        k = 0usize
        while k < pairs[i].value_len && n < out.len {
            out[n] = pairs[i].value[k]
            n += 1usize
            k += 1usize
        }
        i += 1usize
    }
    // (D1459) The note after the last pair: the lines that followed it.
    if pairs.len < notes.len && notes[pairs.len].len > 0usize {
        var tail = notes[pairs.len].len
        if notes[pairs.len].text[tail - 1usize] == 10u8 { tail -= 1usize }
        if pairs.len > 0usize && n < out.len {
            out[n] = 10u8
            n += 1usize
        }
        var c = 0usize
        while c < tail && n < out.len {
            out[n] = notes[pairs.len].text[c]
            n += 1usize
            c += 1usize
        }
    }
    ret n
}

// (D1314) Text back into `pairs` (their buffers): one NAME=value a line, blank
// lines and `#` comments passed over, the name trimmed of spaces. Answers how
// many pairs it filled and the first line (from 1) that did not parse -- no `=`,
// an empty name, a part longer than its buffer, or more pairs than `pairs` -- or
// 0 when every line did.
// (D1371) `pairs_parse_noted` keeps the comments.
fn pairs_parse(text: str, pairs: []Pair) -> (usize, usize) {
    var no_notes: []PairNote = zero
    let (count, bad) = pairs_parse_noted(text, pairs, no_notes)
    ret (count, bad)
}

// (D1460) Whether a pair's name is an identifier: letters, digits and `_`, not
// starting with a digit.
fn identifier_name(name: []const u8) -> bool {
    if name.len == 0usize || (name[0usize] >= 48u8 && name[0usize] <= 57u8) { ret false }
    var i = 0usize
    while i < name.len {
        let b = name[i]
        let letter = (b >= 65u8 && b <= 90u8) || (b >= 97u8 && b <= 122u8)
        let digit = b >= 48u8 && b <= 57u8
        if !letter && !digit && b != 95u8 { ret false }
        i += 1usize
    }
    ret true
}

// (D1371) `pairs_parse` that keeps the comment and blank lines before each pair
// in its note (`notes[index]`, as far as its buffer holds). (D1459) The lines
// after the last pair go to the note after it (`notes[count]`, when there is
// one); the empty remainder after a final line break is not a line.
fn pairs_parse_noted(text: str, pairs: []Pair, notes: []PairNote) -> (usize, usize) {
    var c = 0usize
    while c < notes.len {
        notes[c].len = 0usize
        c += 1usize
    }
    var count = 0usize
    var line = 1usize
    var start = 0usize
    while start <= text.len {
        var end = start
        while end < text.len && text[end] != 10u8 { end += 1usize }
        var from = start
        var upto = end
        if upto > from && text[upto - 1usize] == 13u8 { upto -= 1usize }
        while from < upto && text[from] == 32u8 { from += 1usize }
        let remainder = start == text.len && start > 0usize
        if (from >= upto || text[from] == 35u8) && count < notes.len && !remainder {
            // A comment or blank line: kept, with its newline, for the next pair.
            var k = start
            while k < upto && notes[count].len < notes[count].text.len {
                notes[count].text[notes[count].len] = text[k]
                notes[count].len += 1usize
                k += 1usize
            }
            if notes[count].len < notes[count].text.len {
                notes[count].text[notes[count].len] = 10u8
                notes[count].len += 1usize
            }
        }
        if from < upto && text[from] != 35u8 {
            var eq = from
            while eq < upto && text[eq] != 61u8 { eq += 1usize }
            var name_end = eq
            while name_end > from && text[name_end - 1usize] == 32u8 { name_end -= 1usize }
            if eq == upto || name_end == from || count >= pairs.len { ret (count, line) }
            let name_len = name_end - from
            let value_len = upto - eq - 1usize
            if name_len > pairs[count].name.len || value_len > pairs[count].value.len { ret (count, line) }
            var k = 0usize
            while k < name_len {
                pairs[count].name[k] = text[from + k]
                k += 1usize
            }
            k = 0usize
            while k < value_len {
                pairs[count].value[k] = text[eq + 1usize + k]
                k += 1usize
            }
            pairs[count].name_len = name_len
            pairs[count].value_len = value_len
            count += 1usize
        }
        if end >= text.len { ret (count, 0usize) }
        start = end + 1usize
        line += 1usize
    }
    ret (count, 0usize)
}

// (D1314) The Table / Text switch: the mode not shown fires `toggle`.
fn key_value_mode(a: *mem.Arena, key: widget.Key, t: *const control.Theme, text_mode: bool, toggle: widget.Submit) -> (widget.Node, err) {
    let (labels, labels_error) = mem.alloc[str](a, 2usize)
    let (presses, presses_error) = mem.alloc[widget.Submit](a, 2usize)
    if labels_error != ok || presses_error != ok { ret (zero, TooLarge) }
    labels[0usize] = "Table"
    labels[1usize] = "Text"
    var still: widget.Submit = zero
    presses[0usize] = still
    presses[1usize] = still
    var chosen = 0usize
    if text_mode {
        chosen = 1usize
        presses[0usize] = toggle
    } else {
        presses[1usize] = toggle
    }
    let (made, made_error) = control.segmented_control(a, key ^ hash.fnv1a64("kv-mode"), t, "Edit as", labels[0usize..2usize], chosen, presses[0usize..2usize], true)
    ret (made, made_error)
}

// (D1314, docs/ux/components/KeyValueEditor, text mode) The pairs as text: a
// text area `width` wide (keyed `key ^ fnv1a64("kv-text")`) as tall as the pairs
// and one more line (at least four), "One NAME=value per line" in `body-small`
// `on-surface-variant` under it (or `text_error` as its error), then the mode
// switch.
// (D1453) The area asks for the theme's fixed-pitch face.
fn key_value_text(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, pairs: []const Pair, width: f32, options: KeyValueOptions) -> (widget.Node, err) {
    let area_key = key ^ hash.fnv1a64("kv-text")
    var lines = u32(pairs.len + 1usize)
    if lines < 4u32 { lines = 4u32 }
    var field = control.field_options()
    field.mono = true
    field.width = width
    field.rows = lines
    field.invalid = options.text_error.len != 0usize
    var no_submit: widget.Submit = zero
    let (area, area_error) = control.text_field(a, area_key, t, label, options.text, options.text_len, options.typed, no_submit, field)
    if area_error != ok { ret (zero, area_error) }
    var line = control.Message { validity: .Valid, text: "One NAME=value per line" }
    if options.text_error.len != 0usize { line = control.Message { validity: .Invalid, text: options.text_error } }
    let (said, said_error) = control.field_message(a, area_key + 1u64, t, line, area_key)
    if said_error != ok { ret (zero, said_error) }
    let (mode, mode_error) = key_value_mode(a, key, t, true, options.toggle_mode)
    if mode_error != ok { ret (zero, mode_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = area
    parts[1usize] = said
    parts[2usize] = mode
    var column_style = style.defaults()
    column_style.width = style.Length { Px: width }
    ret (widget.flex(key, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 8.0 }, column_style, parts[0usize..3usize]), ok)
}

// (D1541, docs/ux/components/KeyValueEditor, removed) What an editor saw last
// frame: how many pairs and the first 16 names' hashes (64 overran the
// test harness's state storage), and the row leaving.
type PairsSeen = struct { count: usize, names: [16]u64, gone: usize, since: i64, leaving: bool }

// (D1541) A removed pair's row collapses where it stood: the index it stood at
// and the share of its height still standing (0 when none is leaving), over
// `duration-short-4` on `ease-emphasized-accelerate`. One pair fewer than last
// frame is a removal, at the first name that differs. Reduced motion removes it
// at once. Kept at the editor's column (`key`).
fn pair_leaving(t: *const control.Theme, key: widget.Key, pairs: []const Pair) -> (usize, f32) {
    if mem.address_of(t.runtime) == 0usize { ret (0usize, 0.0) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (0usize, 0.0) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (0usize, 0.0) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: PairsSeen = zero
    let (seen, _, seen_error) = widget.state[PairsSeen](&build, key + 1048610u64, fresh)
    if seen_error != ok { ret (0usize, 0.0) }
    let now = widget.frame_time(t.runtime).nanos
    if seen.count == pairs.len + 1usize && !t.tokens.motion.reduced {
        var at = 0usize
        while at < pairs.len && at < 16usize && hash.fnv1a64(pairs[at].name[0usize..pairs[at].name_len]) == seen.names[at] { at += 1usize }
        seen.gone = at
        seen.since = now
        seen.leaving = true
    }
    seen.count = pairs.len
    var i = 0usize
    while i < pairs.len && i < 16usize {
        seen.names[i] = hash.fnv1a64(pairs[i].name[0usize..pairs[i].name_len])
        i += 1usize
    }
    if !seen.leaving { ret (0usize, 0.0) }
    let p = f32(now - seen.since) / (f32(t.tokens.durations.short4) * 1000000.0)
    if p >= 1.0 {
        seen.leaving = false
        ret (0usize, 0.0)
    }
    widget.request_animation_frame(t.runtime)
    ret (seen.gone, 1.0 - animation.bezier(0.3, 0.0, 0.8, 0.15, p))
}

// (D1260) A pair's Show value press.
type PairReveal = struct { index: usize, reveal: widget.Change[usize] }

fn pair_reveal_fire(ctx: *void) -> err {
    let r = back_of[PairReveal](ctx)
    ret widget.fire_change[usize](r.reveal, r.index)
}

// (D1536, docs/ux/components/KeyValueEditor, secret) A shown secret stays shown
// while its value field (`field`) has focus, and for 30 s of the rest: then its
// reveal fires once with the pair so the caller hides it. The time is kept at the
// Show value toggle (`key`) and starts over when the value is hidden.
type RevealTimer = struct { shown: i64, last: i64, fired: bool }

fn reveal_timeout(t: *const control.Theme, key: widget.Key, field: widget.Key, index: usize, revealed: bool, reveal: widget.Change[usize]) -> err {
    if mem.address_of(t.runtime) == 0usize { ret ok }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret ok }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize {
        if revealed { widget.request_animation_frame(t.runtime) }
        ret ok
    }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: RevealTimer = zero
    let (timer, _, timer_error) = widget.state[RevealTimer](&build, key, fresh)
    if timer_error != ok { ret ok }
    let now = widget.frame_time(t.runtime).nanos
    if !revealed {
        timer.shown = 0i64
        timer.last = now
        timer.fired = false
        ret ok
    }
    if !widget.focus_within(t.runtime, field) && now > timer.last && timer.last != 0i64 { timer.shown += now - timer.last }
    timer.last = now
    if timer.fired { ret ok }
    if timer.shown >= 30000000000i64 {
        timer.fired = true
        ret widget.fire_change[usize](reveal, index)
    }
    widget.request_animation_frame(t.runtime)
    ret ok
}

// (D1353, docs/ux/components/KeyValueEditor, removed) The snackbar notice a
// removal raises: "NAME removed" ("Variable removed" when the name is empty)
// with an Undo action; the snackbar's live status reads it out. Putting the
// pair back is the caller's.
fn pair_removed_notice(a: *mem.Arena, name: str, undo: widget.Submit, dismiss: widget.Submit) -> (control.Notice, err) {
    var said = name
    if said.len == 0usize { said = "Variable" }
    let (text, text_error) = joined(a, said, "removed", "")
    if text_error != ok { ret (zero, text_error) }
    ret (control.Notice { text: text, action_label: "Undo", action: undo, dismiss: dismiss }, ok)
}

fn key_value_options() -> KeyValueOptions {
    var out: KeyValueOptions = zero
    out.name_label = "Name"
    out.value_label = "Value"
    out.add_label = "Add variable"
    out.remove_label = "Remove"
    out.duplicate_message = "Duplicate name"
    out.empty_name = "Add a name"
    ret out
}

// Two words and a third joined by spaces into the arena ("Remove API_URL").
fn joined(a: *mem.Arena, first: str, second: str, third: []const u8) -> (str, err) {
    let (bytes, bytes_error) = mem.alloc[u8](a, first.len + second.len + third.len + 2usize)
    if bytes_error != ok { ret ("", TooLarge) }
    var n = control.copy_text(bytes, first)
    if second.len > 0usize {
        bytes[n] = 32u8
        n += 1usize
        n += control.copy_text(bytes[n..bytes.len], second)
    }
    if third.len > 0usize {
        bytes[n] = 32u8
        n += 1usize
        var k = 0usize
        while k < third.len {
            bytes[n + k] = third[k]
            k += 1usize
        }
        n += third.len
    }
    ret (bytes[0usize..n], ok)
}

// v2 (D983, docs/ux/components/KeyValueEditor): the column labels once, "Name"
// and "Value" in `label-medium` `on-surface-variant` 8 in; a row a pair of an
// outlined 40 name field (32 dense) and value field, 2 to 3 of the width left
// by a 40 remove button (32 dense), 8 apart (4 dense), rows 8 apart: the
// fields named "Name" and "Value of NAME" with placeholders, the remove a
// `close` icon button in `on-surface-variant` named "Remove NAME". A name that
// repeats an earlier one marks its field invalid with "Duplicate name" in
// `body-small` `error` after a 16 `error` icon under the row. An "Add variable"
// text button 8 below (keyed as before). A table of three columns named
// `label`, its rows Rows of Cells.
// (D1259) Secret values are masked, an empty row adds pairs, and an empty
// list can carry a hint.
// (D1260) A secret value has its Show value toggle and the Add button its glyph.
// (D1314) Text mode and its switch (`KeyValueOptions.text_mode`, `pairs_text`,
// `pairs_parse`).
// (D1327) The ordered variant (`KeyValueOptions.ordered`).
// (D1353) Removal's Undo notice (`pair_removed_notice`).
// (D1460) Identifier names stand in the `code` face.
// (D1536) A shown secret hides after 30 s without focus in its value field.
// (D1541) A removed row collapses where it stood (`pair_leaving`).
// ponytail: the row's gap closes at the end of the collapse, not with it; a
// removal past the 16th pair collapses at the 16th; no touch list form.
fn key_value_editor_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, pairs: []const Pair, edit: widget.Change[PairEdit], remove: widget.Change[usize], add: *const widget.Submit, width: f32, options: KeyValueOptions) -> (widget.Node, err) {
    if pairs.len > 128usize { ret (zero, TooLarge) }
    if options.text_mode {
        let (texted, texted_error) = key_value_text(a, key, t, label, pairs, width, options)
        ret (texted, texted_error)
    }
    let dense = density_of(t) == 0usize
    var field_h = control.if_else(dense, 32.0, 40.0)
    // The Windows edit is its own 22 tall; in a taller box its text stood at the top.
    if t.tokens.profile == .Windows { field_h = 22.0 }
    let gap = control.if_else(dense, 4.0, 8.0)
    var remove_w = control.if_else(dense, 32.0, 40.0)
    if t.tokens.profile == .Windows { remove_w = 24.0 }
    // (D1327) An ordered editor's handle takes 24 and a gap from the fields.
    var handle_w: f32 = 0.0
    if options.ordered { handle_w = 24.0 + gap }
    let avail = control.max_zero(width - remove_w - 2.0 * gap - handle_w)
    let name_w = avail * 0.4
    let value_w = avail - name_w
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize * pairs.len + 6usize)
    if rows_error != ok { ret (zero, TooLarge) }
    // (D1541) The removed row's place, closing.
    let (gone_at, gone_share) = pair_leaving(t, key, pairs)
    let gone_height = control.max_zero((field_h + gap) * gone_share - gap)
    let (changes, changes_error) = mem.alloc[PairChange](a, 2usize * pairs.len + 2usize)
    if changes_error != ok { ret (zero, TooLarge) }
    let (removes, removes_error) = mem.alloc[PairRemove](a, pairs.len)
    if removes_error != ok { ret (zero, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, pairs.len)
    if actions_error != ok { ret (zero, TooLarge) }
    let (reveals, reveals_error) = mem.alloc[PairReveal](a, pairs.len)
    if reveals_error != ok { ret (zero, TooLarge) }
    let (reveal_presses, reveal_presses_error) = mem.alloc[widget.Submit](a, pairs.len)
    if reveal_presses_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    // The column labels, once.
    var caption = control.text_options()
    caption.role = .LabelMedium
    caption.wrap = .None
    let (name_head, name_head_error) = control.colored_text(a, 0u64, options.name_label, t, caption, muted)
    if name_head_error != ok { ret (zero, name_head_error) }
    let (value_head, value_head_error) = control.colored_text(a, 0u64, options.value_label, t, caption, muted)
    if value_head_error != ok { ret (zero, value_head_error) }
    let (heads, heads_error) = mem.alloc[widget.Node](a, 4usize)
    if heads_error != ok { ret (zero, TooLarge) }
    heads[0usize] = name_head
    heads[1usize] = value_head
    // The Neper and Material outlined fields carry their own label in the border; the other looks' fields have none, so their column
    // labels take a line of their own over the first row (they stood at zero height and painted over it).
    var head_h: f32 = 0.0
    if t.tokens.profile == .Windows || t.tokens.profile == .Linux || t.tokens.profile == .CupertinoLike { head_h = style.text_style(t.tokens, .LabelMedium).line_height }
    heads[2usize] = widget.padded(0u64, 8.0, 0.0, 0.0, 0.0, control.sized_style(name_w, head_h), heads[0usize..1usize])
    heads[3usize] = widget.padded(0u64, 8.0, 0.0, 0.0, 0.0, control.sized_style(value_w, head_h), heads[1usize..2usize])
    // A zero-height heading still paints its text, over the first field's label; those looks have no heading line at all.
    if head_h == 0.0 {
        heads[2usize] = widget.box(0u64, control.sized_style(name_w, 0.0), zero)
        heads[3usize] = widget.box(0u64, control.sized_style(value_w, 0.0), zero)
    }
    // No pairs, nothing to label: the headings would stand on the Add button.
    if pairs.len > 0usize {
        rows[n] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: gap }, style.defaults(), heads[2usize..4usize])
        n += 1usize
    }
    var i = 0usize
    while i < pairs.len {
        if gone_share > 0.0 && gone_at == i {
            rows[n] = widget.box(0u64, control.sized_style(width, gone_height), zero)
            n += 1usize
        }
        changes[2usize * i] = PairChange { index: i, value: false, edit: edit }
        changes[2usize * i + 1usize] = PairChange { index: i, value: true, edit: edit }
        removes[i] = PairRemove { index: i, remove: remove }
        actions[i] = widget.Submit { ctx: ctx_of(&removes[i]), invoke: pair_remove_fire }
        let name_text = pairs[i].name[0usize..pairs[i].name_len]
        var repeated = false
        var k = 0usize
        while k < i {
            if name_text.len > 0usize && same_text(pairs[k].name[0usize..pairs[k].name_len], name_text) { repeated = true }
            k += 1usize
        }
        let (cells, cells_error) = mem.alloc[widget.Node](a, 6usize)
        if cells_error != ok { ret (zero, TooLarge) }
        var field = control.field_options()
        field.width = name_w
        field.height = field_h
        field.placeholder = options.name_label
        field.invalid = repeated
        // (D1460, docs/ux/components/KeyValueEditor, fields) A name that is an
        // identifier stands in the theme's fixed-pitch (`code`) face.
        field.mono = identifier_name(pairs[i].name[0usize..pairs[i].name_len])
        let (name_field, name_error) = control.text_field(a, key + 1u64 + 3u64 * u64(i), t, options.name_label, pairs[i].name, pairs[i].name_len, widget.Change[str] { ctx: ctx_of(&changes[2usize * i]), invoke: pair_change_fire }, zero, field)
        if name_error != ok { ret (zero, name_error) }
        field.mono = false
        let (value_name, value_name_error) = joined(a, options.value_label, "of", name_text)
        if value_name_error != ok { ret (zero, value_name_error) }
        field.width = value_w
        field.placeholder = options.value_label
        field.invalid = false
        var value_field: widget.Node = zero
        let secret = i < options.secret.len && options.secret[i]
        let revealed = secret && i < options.shown.len && options.shown[i]
        let toggled = secret && widget.change_set[usize](options.reveal.invoke)
        if toggled { field.width = control.max_zero(value_w - field_h) }
        if secret && !revealed {
            // (D1259) A secret value is a password field, shown as bullets.
            let (masked, masked_error) = control.password_field(a, key + 2u64 + 3u64 * u64(i), t, value_name, pairs[i].value, pairs[i].value_len, widget.Change[str] { ctx: ctx_of(&changes[2usize * i + 1usize]), invoke: pair_change_fire }, zero, field)
            if masked_error != ok { ret (zero, masked_error) }
            value_field = masked
        } else {
            let (plain_value, value_error) = control.text_field(a, key + 2u64 + 3u64 * u64(i), t, value_name, pairs[i].value, pairs[i].value_len, widget.Change[str] { ctx: ctx_of(&changes[2usize * i + 1usize]), invoke: pair_change_fire }, zero, field)
            if value_error != ok { ret (zero, value_error) }
            value_field = plain_value
        }
        let (remove_name, remove_name_error) = joined(a, options.remove_label, "", name_text)
        if remove_name_error != ok { ret (zero, remove_name_error) }
        let (gone, gone_error) = glyph_in(a, key + 3u64 + 3u64 * u64(i), t, .Cross, remove_name, &actions[i], remove_w, control.if_else(dense, t.tokens.sizes.icon_sm, t.tokens.sizes.icon_md), control.with_alpha(style.color(t.tokens, .OnSurface), 0.0), muted, false, true)
        if gone_error != ok { ret (zero, gone_error) }
        // (D1260) A secret value's Show value toggle, a `visibility` icon button at
        // the field's end (keyed `key + 1048576 + i`), `visibility-off` while shown;
        // a toggle button reporting Checked while shown.
        if toggled {
            reveals[i] = PairReveal { index: i, reveal: options.reveal }
            reveal_presses[i] = widget.Submit { ctx: ctx_of(&reveals[i]), invoke: pair_reveal_fire }
            let timed_error = reveal_timeout(t, key + 1048576u64 + u64(i), key + 2u64 + 3u64 * u64(i), i, revealed, options.reveal)
            if timed_error != ok { ret (zero, timed_error) }
            var eye: control.GlyphKind = .Visibility
            if revealed { eye = .VisibilityOff }
            let (shower, shower_error) = glyph_in(a, key + 1048576u64 + u64(i), t, eye, "Show value", &reveal_presses[i], field_h, control.if_else(dense, t.tokens.sizes.icon_sm, t.tokens.sizes.icon_md), control.with_alpha(style.color(t.tokens, .OnSurface), 0.0), muted, false, true)
            if shower_error != ok { ret (zero, shower_error) }
            var pressed_shower = shower
            switch pressed_shower.kind {
            case .Semantics as shower_sem:
                var marked_sem = shower_sem
                if revealed { marked_sem.states = marked_sem.states | accessibility.STATE_CHECKED }
                pressed_shower.kind = widget.Kind { Semantics: marked_sem }
            default:
                pressed_shower = shower
            }
            let (valued, valued_error) = mem.alloc[widget.Node](a, 2usize)
            if valued_error != ok { ret (zero, TooLarge) }
            valued[0usize] = value_field
            valued[1usize] = pressed_shower
            value_field = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, style.defaults(), valued[0usize..2usize])
        }
        cells[0usize] = name_field
        cells[1usize] = value_field
        cells[2usize] = gone
        var c = 0usize
        while c < 3usize {
            var cell_sem: widget.Semantics = zero
            cell_sem.role = 14u8
            cell_sem.row = u32(i + 1usize)
            cell_sem.column = u32(c + 1usize)
            cells[3usize + c] = widget.semantics(0u64, cell_sem, style.defaults(), cells[c..c + 1usize])
            c += 1usize
        }
        let (lined, lined_error) = mem.alloc[widget.Node](a, 1usize)
        if lined_error != ok { ret (zero, TooLarge) }
        lined[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: gap }, style.defaults(), cells[3usize..6usize])
        if options.ordered {
            // (D1327) The handle before the fields, a drag moving the row, and
            // Alt+Up / Alt+Down on the row moving it by one; the row keyed
            // `key + 2097152 + i`.
            let (moves, moves_error) = mem.alloc[Nudging](a, 2usize)
            let (drags, drags_error) = mem.alloc[PairDrag](a, 1usize)
            let (keys, keys_error) = mem.alloc[widget.Shortcut](a, 2usize)
            let (handled, handled_error) = mem.alloc[widget.Node](a, 4usize)
            if moves_error != ok || drags_error != ok || keys_error != ok || handled_error != ok { ret (zero, TooLarge) }
            var no_swipe: *Swipe = zero
            moves[0usize] = Nudging { item: key + 2097152u64 + u64(i), index: i, count: pairs.len, up: true, move: options.reorder, cell: no_swipe, has_cell: false }
            moves[1usize] = Nudging { item: key + 2097152u64 + u64(i), index: i, count: pairs.len, up: false, move: options.reorder, cell: no_swipe, has_cell: false }
            drags[0usize] = PairDrag { runtime: t.runtime, first: key + 2097152u64, index: i, count: pairs.len, pitch: field_h + gap, move: options.reorder }
            var held_alt: input.Modifiers = zero
            held_alt.alt = true
            keys[0usize] = widget.Shortcut { key: 38u32, modifiers: held_alt, action: widget.Submit { ctx: ctx_of(&moves[0usize]), invoke: reorder_nudge } }
            keys[1usize] = widget.Shortcut { key: 40u32, modifiers: held_alt, action: widget.Submit { ctx: ctx_of(&moves[1usize]), invoke: reorder_nudge } }
            let (grip, grip_error) = control.icon_square(a, muted, .DragHandle, 24.0)
            if grip_error != ok { ret (zero, grip_error) }
            handled[3usize] = grip
            handled[0usize] = widget.region(key + 3145728u64 + u64(i), widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&drags[0usize]), invoke: pair_drag_gesture }, gestures: 2u8, enabled: true, focusable: false }, control.sized_style(24.0, field_h), handled[3usize..4usize])
            handled[1usize] = lined[0usize]
            handled[2usize] = widget.flex(key + 2097152u64 + u64(i), ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: gap }, style.defaults(), handled[0usize..2usize])
            lined[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: keys[0usize..2usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), handled[2usize..3usize])
        }
        var row_sem: widget.Semantics = zero
        row_sem.role = 13u8
        row_sem.label = name_text
        row_sem.row = u32(i + 1usize)
        row_sem.row_count = u32(pairs.len)
        rows[n] = widget.semantics(0u64, row_sem, style.defaults(), lined[0usize..1usize])
        n += 1usize
        if repeated {
            let err_ink = style.color(t.tokens, .Error)
            let (mark, mark_error) = control.icon_square(a, err_ink, .Alert, 16.0)
            if mark_error != ok { ret (zero, mark_error) }
            var small = control.text_options()
            small.role = .BodySmall
            small.wrap = .None
            let (said, said_error) = control.colored_text(a, 0u64, options.duplicate_message, t, small, err_ink)
            if said_error != ok { ret (zero, said_error) }
            let (note, note_error) = mem.alloc[widget.Node](a, 2usize)
            if note_error != ok { ret (zero, TooLarge) }
            note[0usize] = mark
            note[1usize] = said
            rows[n] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), note[0usize..2usize])
            n += 1usize
        }
        i += 1usize
    }
    if gone_share > 0.0 && gone_at >= pairs.len {
        rows[n] = widget.box(0u64, control.sized_style(width, gone_height), zero)
        n += 1usize
    }
    // (D1259) The empty row: "Add a name" and "Value" over the caller's spare
    // buffers (keyed `key + 1 + 3 * pairs.len` and one more), no Remove; typing
    // in it reports an edit at index `pairs.len`, which the caller turns into a
    // pair. Above an empty list, `empty_hint` in `body-small`.
    if pairs.len == 0usize && options.empty_hint.len > 0usize {
        var hinted = control.text_options()
        hinted.role = .BodySmall
        let (hint_node, hint_error) = control.colored_text(a, 0u64, options.empty_hint, t, hinted, muted)
        if hint_error != ok { ret (zero, hint_error) }
        rows[n] = hint_node
        n += 1usize
    }
    if options.empty_row && options.spare.name.len > 0usize && options.spare.value.len > 0usize {
        let last = pairs.len
        changes[2usize * last] = PairChange { index: last, value: false, edit: edit }
        changes[2usize * last + 1usize] = PairChange { index: last, value: true, edit: edit }
        var blank = control.field_options()
        blank.width = name_w
        blank.height = field_h
        blank.placeholder = options.empty_name
        let (blank_name, blank_name_error) = control.text_field(a, key + 1u64 + 3u64 * u64(last), t, options.empty_name, options.spare.name, options.spare.name_len, widget.Change[str] { ctx: ctx_of(&changes[2usize * last]), invoke: pair_change_fire }, zero, blank)
        if blank_name_error != ok { ret (zero, blank_name_error) }
        blank.width = value_w
        blank.placeholder = options.value_label
        let (blank_value, blank_value_error) = control.text_field(a, key + 2u64 + 3u64 * u64(last), t, options.value_label, options.spare.value, options.spare.value_len, widget.Change[str] { ctx: ctx_of(&changes[2usize * last + 1usize]), invoke: pair_change_fire }, zero, blank)
        if blank_value_error != ok { ret (zero, blank_value_error) }
        let (blanks, blanks_error) = mem.alloc[widget.Node](a, 2usize)
        if blanks_error != ok { ret (zero, TooLarge) }
        blanks[0usize] = blank_name
        blanks[1usize] = blank_value
        rows[n] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: gap }, style.defaults(), blanks[0usize..2usize])
        n += 1usize
    }
    // (D1260) The Add text button leads with an 18 `add` glyph in `primary`.
    let add_key = key + 3u64 * u64(pairs.len) + 4u64
    let add_state = control.control_state(t, add_key, true, false)
    var add_look = style.resolve(t.tokens, .Plain, add_state)
    let add_ink = style.color(t.tokens, .Primary)
    let (plus, plus_error) = control.icon_square(a, add_ink, .Add, t.tokens.sizes.icon_sm)
    if plus_error != ok { ret (zero, plus_error) }
    var add_caption = control.text_options()
    add_caption.role = .LabelLarge
    add_caption.wrap = .None
    let (add_words, add_words_error) = control.colored_text(a, 0u64, options.add_label, t, add_caption, add_ink)
    if add_words_error != ok { ret (zero, add_words_error) }
    let (add_parts, add_parts_error) = mem.alloc[widget.Node](a, 2usize)
    if add_parts_error != ok { ret (zero, TooLarge) }
    add_parts[0usize] = plus
    add_parts[1usize] = add_words
    let add_content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, style.defaults(), add_parts[0usize..2usize])
    let (more, more_error) = control.pressable(a, add_key, t, 3u8, options.add_label, add_look, true, false, add, add_content)
    if more_error != ok { ret (zero, more_error) }
    rows[n] = more
    n += 1usize
    if widget.submit_set(options.toggle_mode.invoke) {
        // (D1314) The mode switch under the Add button.
        let (mode, mode_error) = key_value_mode(a, key, t, false, options.toggle_mode)
        if mode_error != ok { ret (zero, mode_error) }
        rows[n] = mode
        n += 1usize
    }
    var column_style = style.defaults()
    column_style.width = style.Length { Px: width }
    let (column_node, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column_node[0usize] = widget.flex(key, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: gap }, column_style, rows[0usize..n])
    var sem: widget.Semantics = zero
    sem.role = 12u8
    sem.label = label
    sem.row_count = u32(pairs.len)
    sem.column_count = 3u32
    ret (widget.semantics(0u64, sem, style.defaults(), column_node[0usize..1usize]), ok)
}

// ------------------------------------------------------- v2 collections (D979, P5-12)

// A row's content (D979, docs/ux/components/Row): the headline, the supporting
// line and the overline (either may be empty), the meta at the end, a leading
// and a trailing glyph, whether it is selected (and then marked with a trailing
// check, for a single-select list), disabled, and its primary action. (D1236)
// `commands` (empty for none) are the row's context menu.
type RowItem = struct { headline: str, supporting: str, overline: str, meta: str, leading: control.GlyphKind, has_leading: bool, trailing: control.GlyphKind, has_trailing: bool, selected: bool, check: bool, disabled: bool, action: widget.Submit, commands: []const overlay.MenuCommand, has_checkbox: bool, control: RowControl, on: bool, media: widget.Node, media_kind: RowMedia }

// (D1265) A row's leading picture: the caller's `media` (an avatar or an image)
// held in a 40 circle (24 dense), or a 56 `radius-sm` thumbnail.
type RowMedia = enum u8 { None, Avatar, Thumbnail }

// (D1264) A control row's control: a leading checkbox or radio, or a trailing
// switch, `on` when checked; the whole row toggles it.
type RowControl = enum u8 { None, Checkbox, Radio, Switch }

// (D1236) A row's context menu, kept across frames on the row: whether it is open.
type RowMenu = struct { open: bool }
type RowMenuAsk = struct { runtime: *widget.Runtime, cell: *RowMenu, has_cell: bool, action: widget.Submit }

fn row_menu_cell(t: *const control.Theme, key: widget.Key) -> (*RowMenu, bool) {
    var none: *RowMenu = zero
    if mem.address_of(t.runtime) == 0usize { ret (none, false) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (none, false) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (none, false) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    let (kept, _, kept_error) = widget.state[RowMenu](&build, key, RowMenu { open: false })
    if kept_error != ok { ret (none, false) }
    ret (kept, true)
}

fn row_menu_action(ctx: *void, action: u32) -> err {
    let ask = back_of[RowMenuAsk](ctx)
    if action == accessibility.ACTION_PRESS { ret widget.fire_submit(ask.action) }
    if action == accessibility.ACTION_SHOW_MENU && ask.has_cell {
        ask.cell.open = true
        widget.request_animation_frame(ask.runtime)
    }
    ret ok
}

fn row_menu_hold(ctx: *void) -> err {
    ret row_menu_action(ctx, accessibility.ACTION_SHOW_MENU)
}

fn row_menu_close(ctx: *void) -> err {
    let ask = back_of[RowMenuAsk](ctx)
    if ask.has_cell { ask.cell.open = false }
    widget.request_animation_frame(ask.runtime)
    ret ok
}

fn row_item(headline: str) -> RowItem {
    var out: RowItem = zero
    out.headline = headline
    ret out
}

// The density a collection draws at: 2 touch, 1 pointer, 0 dense.
fn density_of(t: *const control.Theme) -> usize {
    if t.tokens.metrics.control_height > t.tokens.sizes.control_sm { ret 2usize }
    if t.tokens.metrics.control_height < t.tokens.sizes.control_sm { ret 0usize }
    ret 1usize
}

// A row's height for its line count: 56 / 72 / 88 on touch, 48 / 64 / 80 with a
// pointer, 32 / 48 dense.
fn row_height(t: *const control.Theme, lines: usize) -> f32 {
    let d = density_of(t)
    var base: f32 = 48.0
    if d == 2usize { base = 56.0 }
    if d == 0usize { base = 32.0 }
    var extra = lines
    if extra > 0usize { extra -= 1usize }
    if extra > 2usize { extra = 2usize }
    ret base + 16.0 * f32(extra)
}

fn row_lines(item: *const RowItem) -> usize {
    var lines = 1usize
    if item.supporting.len > 0usize { lines += 1usize }
    if item.overline.len > 0usize { lines += 1usize }
    ret lines
}

// v2 (D979, docs/ux/components/Row): a full-width square row (keyed `key`), its
// height by line count and density (`row_height`), 16 in at the start and 24 at
// the end (12 dense), 8 above and below (0 dense); a leading 24 glyph (18 dense)
// in `on-surface-variant` 16 before the text (12 dense); the `label-small`
// overline and `body-medium` supporting line in `on-surface-variant` round the
// `body-large` headline (`body-medium` dense, supporting `body-small`) in
// `on-surface`, one line each, ellipsised; the `label-small` meta and a 24
// trailing glyph at the end; the `on-surface` state layer over the whole row.
// Selected, the row is `secondary-container` and every part
// `on-secondary-container`, with a trailing check when asked. Disabled, every
// part is `on-surface` at 38%, under no layer and out of the Tab order. A tap
// runs the action; a list item in the tree named by the headline, described by
// the supporting line, at `index` of `count`.
// (D1236) With `commands` the row has a context menu (a secondary press, the Menu
// key, Shift+F10, or a touch hold).
// (D1241) `has_checkbox` leads with a checkbox in its circle (checked when
// selected) and the start padding drops to 4.
// (D1264) A control row (`control`) leads with its checkbox or radio mark or
// ends with its switch, is that control in the tree, Checked when `on`, and a
// press anywhere on it (or Space) runs its action, which toggles it.
// (D1265) `media_kind` leads with the caller's avatar or thumbnail, framed.
// (D1475) A selection change eases the fill and the text colours.
// ponytail: the focus ring is the runtime's, inset where the list clips it.
fn row_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, item: *const RowItem, index: usize, count: usize, width: f32) -> (widget.Node, err) {
    var tall = row_height(t, row_lines(item))
    // (D1265) A thumbnail row stands the 56 picture and its 8 above and below.
    if item.media_kind == .Thumbnail && density_of(t) != 0usize && tall < 72.0 { tall = 72.0 }
    let (made, made_error) = row_sized(a, key, t, item, index, count, width, tall)
    ret (made, made_error)
}

fn row_sized(a: *mem.Arena, key: widget.Key, t: *const control.Theme, item: *const RowItem, index: usize, count: usize, width: f32, height: f32) -> (widget.Node, err) {
    if item.commands.len == 0usize || item.disabled || mem.address_of(t.runtime) == 0usize {
        let (made, made_error) = row_acting(a, key, t, item, index, count, width, height, accessibility.ACTION_PRESS, widget.Change[u32] { ctx: ctx_of(&item.action), invoke: submit_semantic_action }, "")
        ret (made, made_error)
    }
    // (D1236) A row with commands offers Show menu (and, on touch, a 500 ms hold)
    // and stands beside its open context menu, keyed `key ^ fnv1a64("row-menu")`.
    let (menu_cell, has_cell) = row_menu_cell(t, key)
    let (asks, asks_error) = mem.alloc[RowMenuAsk](a, 1usize)
    if asks_error != ok { ret (zero, TooLarge) }
    asks[0usize] = RowMenuAsk { runtime: t.runtime, cell: menu_cell, has_cell: has_cell, action: item.action }
    let (made, made_error) = row_acting(a, key, t, item, index, count, width, height, accessibility.ACTION_PRESS | accessibility.ACTION_SHOW_MENU, widget.Change[u32] { ctx: ctx_of(&asks[0usize]), invoke: row_menu_action }, "")
    if made_error != ok { ret (zero, made_error) }
    let touch = density_of(t) == 2usize
    let (hooks, hooks_error) = mem.alloc[widget.Submit](a, 2usize)
    if hooks_error != ok { ret (zero, TooLarge) }
    hooks[0usize] = widget.Submit { ctx: ctx_of(&asks[0usize]), invoke: row_menu_hold }
    hooks[1usize] = widget.Submit { ctx: ctx_of(&asks[0usize]), invoke: row_menu_close }
    if touch {
        let hold_error = widget.long_press(t.runtime, key, &hooks[0usize])
        if hold_error != ok { ret (zero, hold_error) }
    }
    if !has_cell || !menu_cell.open { ret (made, ok) }
    let menu_key = key ^ hash.fnv1a64("row-menu")
    var menu: widget.Node = zero
    if touch {
        let (floating, floating_error) = overlay.context_menu_touch_of(a, menu_key, t, key, item.headline, item.commands, true, &hooks[1usize])
        if floating_error != ok { ret (zero, floating_error) }
        menu = floating
    } else {
        let (at, pointed) = widget.context_point(t.runtime)
        let (floating, floating_error) = overlay.context_menu_of(a, menu_key, t, key, item.headline, item.commands, true, &hooks[1usize], at, pointed)
        if floating_error != ok { ret (zero, floating_error) }
        menu = floating
    }
    let (both, both_error) = mem.alloc[widget.Node](a, 2usize)
    if both_error != ok { ret (zero, TooLarge) }
    both[0usize] = made
    both[1usize] = menu
    ret (widget.box(0u64, style.defaults(), both[0usize..2usize]), ok)
}

// (D1196) A row whose enabled semantics offer `actions` and (D1197) the named
// actions `names` through `on_action`.
fn row_acting(a: *mem.Arena, key: widget.Key, t: *const control.Theme, item: *const RowItem, index: usize, count: usize, width: f32, height: f32, actions: u32, on_action: widget.Change[u32], names: str) -> (widget.Node, err) {
    let dense = density_of(t) == 0usize
    let lines = row_lines(item)
    let enabled = !item.disabled
    let state = control.control_state(t, key, enabled, item.selected)
    let surface_ink = style.color(t.tokens, .OnSurface)
    var ink = surface_ink
    var muted = style.color(t.tokens, .OnSurfaceVariant)
    var fill = control.with_alpha(surface_ink, control.state_opacity(t, state))
    // (D1475, docs/ux/components/Row, motion) Selection changes ease the fill and
    // the text colours over `duration-short-3` on `ease-standard` (kept on the
    // row, slot `key + 1048599`); (D1490) reduced motion cross-fades over
    // `duration-short-2`.
    var picked_goal: f32 = 0.0
    if item.selected { picked_goal = 1.0 }
    var picked_share = control.eased_on(t, key, key + 1048599u64, picked_goal, false, t.tokens.durations.short3)
    if t.tokens.motion.reduced { picked_share = control.faded_on(t, key, key + 1048599u64, picked_goal, t.tokens.durations.short2) }
    if picked_share > 0.0 {
        let picked_ink = style.color(t.tokens, .OnSecondaryContainer)
        let picked_fill = style.layer(style.color(t.tokens, .SecondaryContainer), picked_ink, control.state_opacity(t, state))
        ink = style.mix(ink, picked_ink, picked_share)
        muted = style.mix(muted, picked_ink, picked_share)
        fill = style.mix(fill, picked_fill, picked_share)
    }
    // md-list-item (Android): the state layer is drawn over the text, so the text takes it on.
    if t.tokens.profile == .MaterialLike && enabled {
        ink = style.layer(ink, surface_ink, control.state_opacity(t, state))
        muted = style.layer(muted, surface_ink, control.state_opacity(t, state))
    }
    if !enabled {
        ink = control.with_alpha(surface_ink, t.tokens.states.disabled_content)
        muted = ink
        fill = control.with_alpha(surface_ink, 0.0)
        // md-list-item (Android): a disabled item's label and supporting text are 30 % opaque, each in its own colour.
        if t.tokens.profile == .MaterialLike {
            ink = control.with_alpha(surface_ink, 0.3)
            muted = control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.3)
        }
    }
    let glyph_side = control.if_else(dense, t.tokens.sizes.icon_sm, t.tokens.sizes.icon_md)
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var p = 0usize
    if item.control == .Checkbox || item.control == .Radio {
        let (mark, mark_error) = control.choice_mark(a, t, state, item.on, false, item.control == .Radio, enabled)
        if mark_error != ok { ret (zero, mark_error) }
        parts[p] = mark
        p += 1usize
    } else if item.has_checkbox {
        let (mark, mark_error) = control.choice_mark(a, t, state, item.selected, false, false, enabled)
        if mark_error != ok { ret (zero, mark_error) }
        parts[p] = mark
        p += 1usize
    } else if item.media_kind != .None {
        // (D1265) The picture's frame clips the caller's media; a dense row has
        // no thumbnail, so its picture is the 24 avatar circle.
        var side: f32 = 40.0
        var round: f32 = 20.0
        if item.media_kind == .Thumbnail && !dense {
            side = 56.0
            round = t.tokens.radii.sm
        }
        if dense {
            side = 24.0
            round = 12.0
        }
        var frame = control.sized_style(side, side)
        frame.radius = round
        frame.overflow = .Clip
        frame.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHighest) }
        if !enabled { frame.opacity = t.tokens.states.disabled_content }
        let (pictured, pictured_error) = mem.alloc[widget.Node](a, 1usize)
        if pictured_error != ok { ret (zero, TooLarge) }
        pictured[0usize] = item.media
        parts[p] = widget.box(0u64, frame, pictured[0usize..1usize])
        p += 1usize
    } else if item.has_leading {
        let (lead, lead_error) = control.icon_square(a, muted, item.leading, glyph_side)
        if lead_error != ok { ret (zero, lead_error) }
        parts[p] = lead
        p += 1usize
    }
    // The text: overline, headline and supporting line, one line each.
    let (words, words_error) = mem.alloc[widget.Node](a, 3usize)
    if words_error != ok { ret (zero, TooLarge) }
    var w = 0usize
    var caption = control.text_options()
    caption.wrap = .None
    caption.max_lines = 1u32
    caption.ellipsis = "…"
    if item.overline.len > 0usize {
        caption.role = .LabelSmall
        let (over, over_error) = control.colored_text(a, 0u64, item.overline, t, caption, muted)
        if over_error != ok { ret (zero, over_error) }
        words[w] = over
        w += 1usize
    }
    caption.role = .BodyLarge
    if dense { caption.role = .BodyMedium }
    let (head, head_error) = control.colored_text(a, 0u64, item.headline, t, caption, ink)
    if head_error != ok { ret (zero, head_error) }
    words[w] = head
    w += 1usize
    if item.supporting.len > 0usize {
        caption.role = .BodyMedium
        if dense { caption.role = .BodySmall }
        let (support, support_error) = control.colored_text(a, 0u64, item.supporting, t, caption, muted)
        if support_error != ok { ret (zero, support_error) }
        words[w] = support
        w += 1usize
    }
    var text_style = style.defaults()
    text_style.width = style.Length { Flex: 1.0 }
    parts[p] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Center, cross: .Start, gap: 0.0 }, text_style, words[0usize..w])
    p += 1usize
    if item.meta.len > 0usize {
        caption.role = .LabelSmall
        let (meta_node, meta_error) = control.colored_text(a, 0u64, item.meta, t, caption, muted)
        if meta_error != ok { ret (zero, meta_error) }
        parts[p] = meta_node
        p += 1usize
    }
    if item.control == .Switch {
        let (flip, flip_error) = control.switch_mark(a, t, state, item.on, enabled)
        if flip_error != ok { ret (zero, flip_error) }
        parts[p] = flip
        p += 1usize
    } else if item.check && item.selected {
        let (tick, tick_error) = control.icon_square(a, ink, .Check, t.tokens.sizes.icon_md)
        if tick_error != ok { ret (zero, tick_error) }
        parts[p] = tick
        p += 1usize
    } else if item.has_trailing {
        let (tail, tail_error) = control.icon_square(a, muted, item.trailing, glyph_side)
        if tail_error != ok { ret (zero, tail_error) }
        parts[p] = tail
        p += 1usize
    }
    // Three lines put the slots at the top of the text, 4 below the padding.
    var cross: ui_layout.CrossAlign = .Center
    if lines >= 3usize { cross = .Start }
    var line_style = style.defaults()
    line_style.width = style.Length { Percent: 100.0 }
    line_style.height = style.Length { Flex: 1.0 }
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: cross, gap: control.if_else(dense, 12.0, 16.0) }, line_style, parts[0usize..p])
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = content
    var row_style = style.defaults()
    row_style.width = style.Length { Percent: 100.0 }
    if width > 0.0 { row_style.width = style.Length { Px: width } }
    row_style.height = style.Length { Px: height }
    row_style.background = paint.Brush { Solid: fill }
    let side = style.Length { Px: control.if_else(dense, 0.0, 8.0) }
    let led = item.has_checkbox || item.control == .Checkbox || item.control == .Radio
    // md-list-item: 16 dp of trailing space in the Android look, 24 elsewhere.
    let trail = control.if_else(t.tokens.profile == .MaterialLike, 16.0, 24.0)
    row_style.padding = style.EdgeLengths { left: style.Length { Px: control.if_else(led, 4.0, 16.0) }, top: side, right: style.Length { Px: control.if_else(dense, 12.0, trail) }, bottom: side }
    let (region, region_error) = mem.alloc[widget.Node](a, 1usize)
    if region_error != ok { ret (zero, TooLarge) }
    control.focus_look(t)
    region[0usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&item.action), invoke: control.press_tap }, gestures: 1u8 | 4u8, enabled: enabled, focusable: enabled }, row_style, held[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 11u8
    // (D1264) A control row is its control in the tree, Checked when on.
    if item.control == .Checkbox { sem.role = 4u8 }
    if item.control == .Radio { sem.role = 5u8 }
    if item.control == .Switch { sem.role = 18u8 }
    sem.label = item.headline
    sem.hint = item.supporting
    sem.row = u32(index + 1usize)
    sem.row_count = u32(count)
    if enabled {
        sem.actions = actions
        sem.on_action = on_action
        sem.names = names
    }
    if item.selected { sem.states = accessibility.STATE_SELECTED }
    if item.has_checkbox && item.selected { sem.states = sem.states | accessibility.STATE_CHECKED }
    if item.control != .None && item.on { sem.states = sem.states | accessibility.STATE_CHECKED }
    if !enabled { sem.states = sem.states | accessibility.STATE_DISABLED }
    ret (widget.semantics(0u64, sem, style.defaults(), region[0usize..1usize]), ok)
}

// A typed pointer as a callback's context (D982): the one widening cast the
// v2 collections share. The build's unsafe inventory lists a function once per
// kind of unsafe operation, and the example app's build manifest (65536 bytes
// plus 512 a module, src/tool.e) had room for no more such functions.
// ponytail: a src/ fix sizing the manifest by its inventory would let each
// builder cast for itself again.
fn ctx_of[T: type](p: *const T) -> *void {
    ret mem.cast[*void](p)
}

// A callback's context back as its type (D984): the narrowing twin of `ctx_of`,
// so the data grid's callbacks hold no cast of their own.
fn back_of[T: type](ctx: *void) -> *T {
    ret mem.cast[*T](ctx)
}

type VirtualMove = struct { runtime: *widget.Runtime, key: widget.Key, offset: f32, previous: f32, change: widget.Change[f32] }

fn virtual_offset(row_index: usize, rows: usize, previous: f32, height: f32, extent: f32) -> f32 {
    let top = f32(row_index) * extent
    let bottom = top + extent
    var next_offset = previous
    if top < next_offset { next_offset = top }
    if bottom > next_offset + height { next_offset = bottom - height }
    var high = f32(rows) * extent - height
    if high < 0.0 { high = 0.0 }
    if next_offset < 0.0 { next_offset = 0.0 }
    if next_offset > high { next_offset = high }
    ret next_offset
}

// Ask for the minimum revealing offset, then focus now or after that rebuild.
fn virtual_move(ctx: *void) -> err {
    let move = back_of[VirtualMove](ctx)
    if move.offset != move.previous {
        let changed = widget.fire_change[f32](move.change, move.offset)
        if changed != ok { ret changed }
    }
    ret widget.focus_key(move.runtime, move.key)
}

fn bind_virtual_move(moves: []VirtualMove, shortcuts: []widget.Shortcut, at: usize, runtime: *widget.Runtime, key: widget.Key, row_index: usize, rows: usize, previous: f32, height: f32, extent: f32, code: u32, change: widget.Change[f32]) {
    moves[at] = VirtualMove { runtime: runtime, key: key, offset: virtual_offset(row_index, rows, previous, height, extent), previous: previous, change: change }
    shortcuts[at] = widget.Shortcut { key: code, modifiers: zero, action: widget.Submit { ctx: ctx_of(&moves[at]), invoke: virtual_move } }
}

type KeySource = struct { ctx: *void, key: fn(*void, usize) -> widget.Key }

// Vertical virtual focus: rows are addressed in the full source, not only the
// built window, and every target is revealed through the caller's offset.
// (D1598) The key of a node that wraps a row, derived from the row's so it follows
// the row as a virtual window scrolls; none for a row with no key of its own (a
// grid whose rows are all 0), whose wrappers would otherwise share one key.
fn row_derived(row_of_it: widget.Key, salt: str) -> widget.Key {
    if row_of_it == 0u64 { ret 0u64 }
    ret row_of_it ^ hash.fnv1a64(salt)
}

fn virtual_roving(a: *mem.Arena, t: *const control.Theme, nodes: []widget.Node, source: KeySource, first: usize, total: usize, page_size: usize, offset: f32, height: f32, extent: f32, change: widget.Change[f32], before: widget.Key) -> err {
    if nodes.len == 0usize || mem.address_of(t.runtime) == 0usize { ret ok }
    var page = page_size
    if page == 0usize { page = 1usize }
    let (moves, moves_error) = mem.alloc[VirtualMove](a, 6usize * nodes.len)
    if moves_error != ok { ret TooLarge }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 6usize * nodes.len)
    if shortcuts_error != ok { ret TooLarge }
    let (held, held_error) = mem.alloc[widget.Node](a, nodes.len)
    if held_error != ok { ret TooLarge }
    var i = 0usize
    while i < nodes.len {
        let index = first + i
        var previous = index
        if previous > 0usize { previous -= 1usize }
        var previous_key = source.key(source.ctx, previous)
        if index == 0usize && before != 0u64 { previous_key = before }
        var next = index
        if next + 1usize < total { next += 1usize }
        var page_up = index
        if page_up > page { page_up -= page } else { page_up = 0usize }
        var page_down = index + page
        if page_down >= total { page_down = total - 1usize }
        let base = 6usize * i
        bind_virtual_move(moves, shortcuts, base, t.runtime, previous_key, previous, total, offset, height, extent, 38u32, change)
        bind_virtual_move(moves, shortcuts, base + 1usize, t.runtime, source.key(source.ctx, next), next, total, offset, height, extent, 40u32, change)
        bind_virtual_move(moves, shortcuts, base + 2usize, t.runtime, source.key(source.ctx, page_up), page_up, total, offset, height, extent, 33u32, change)
        bind_virtual_move(moves, shortcuts, base + 3usize, t.runtime, source.key(source.ctx, page_down), page_down, total, offset, height, extent, 34u32, change)
        bind_virtual_move(moves, shortcuts, base + 4usize, t.runtime, source.key(source.ctx, 0usize), 0usize, total, offset, height, extent, 36u32, change)
        bind_virtual_move(moves, shortcuts, base + 5usize, t.runtime, source.key(source.ctx, total - 1usize), total - 1usize, total, offset, height, extent, 35u32, change)
        held[i] = nodes[i]
        // (D1598) Keyed by its row: an unkeyed scope matched by position, so once
        // the window scrolled a row's scope held another row, and the focused row
        // was made afresh -- a Tab that scrolled a focused row into view lost it.
        let rove_key = row_derived(source.key(source.ctx, index), "virtual-rove")
        nodes[i] = widget.scope(rove_key, widget.Scope { traps_focus: false, shortcuts: shortcuts[base..base + 6usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), held[i..i + 1usize])
        i += 1usize
    }
    ret ok
}

// One arrow of a roving focus (D979): the key moving it to the element keyed
// `key`, through the accordion's `control.FocusTo`.
fn bind_move(moves: []control.FocusTo, shortcuts: []widget.Shortcut, at: usize, runtime: *widget.Runtime, key: widget.Key, code: u32) {
    moves[at] = control.FocusTo { runtime: runtime, key: key }
    shortcuts[at] = widget.Shortcut { key: code, modifiers: zero, action: widget.Submit { ctx: ctx_of(&moves[at]), invoke: control.focus_to_fire } }
}

// Roving focus over `nodes` keyed `keys`, `across` to a row (1 for a list), each
// node wrapped in a scope (D979): Up and Down move a row (to the nearest item in
// a short last row), Left and Right one item when there are columns, Home and End
// to the row ends (Ctrl: the set ends), or the set ends for a one-column list.
fn roving(a: *mem.Arena, t: *const control.Theme, nodes: []widget.Node, keys: []const widget.Key, across: usize, page: usize) -> err {
    let n = nodes.len
    if n == 0usize || mem.address_of(t.runtime) == 0usize { ret ok }
    let (moves, moves_error) = mem.alloc[control.FocusTo](a, 8usize * n)
    if moves_error != ok { ret TooLarge }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 8usize * n)
    if shortcuts_error != ok { ret TooLarge }
    let (held, held_error) = mem.alloc[widget.Node](a, n)
    if held_error != ok { ret TooLarge }
    // (D1235) A grid's Page Up and Page Down stand in a scope of their own round
    // each cell's eight: `page` rows up or down in the same column, stopping at
    // the first and last rows.
    let paged_grid = page > 0usize && across > 1usize
    var page_moves: []control.FocusTo = zero
    var page_keys: []widget.Shortcut = zero
    var page_held: []widget.Node = zero
    if paged_grid {
        let (made_moves, made_moves_error) = mem.alloc[control.FocusTo](a, 2usize * n)
        if made_moves_error != ok { ret TooLarge }
        let (made_keys, made_keys_error) = mem.alloc[widget.Shortcut](a, 2usize * n)
        if made_keys_error != ok { ret TooLarge }
        let (made_held, made_held_error) = mem.alloc[widget.Node](a, n)
        if made_held_error != ok { ret TooLarge }
        page_moves = made_moves
        page_keys = made_keys
        page_held = made_held
    }
    var i = 0usize
    while i < n {
        let base = 8usize * i
        var k = base
        if i >= across {
            bind_move(moves, shortcuts, k, t.runtime, keys[i - across], 38u32)
            k += 1usize
        }
        if i + across < n {
            bind_move(moves, shortcuts, k, t.runtime, keys[i + across], 40u32)
            k += 1usize
        } else if across > 1usize && i / across < (n - 1usize) / across {
            bind_move(moves, shortcuts, k, t.runtime, keys[n - 1usize], 40u32)
            k += 1usize
        }
        if across > 1usize && i > 0usize {
            bind_move(moves, shortcuts, k, t.runtime, keys[i - 1usize], 37u32)
            k += 1usize
        }
        if across > 1usize && i + 1usize < n {
            bind_move(moves, shortcuts, k, t.runtime, keys[i + 1usize], 39u32)
            k += 1usize
        }
        if across > 1usize {
            let row_first = (i / across) * across
            var row_last = row_first + across - 1usize
            if row_last >= n { row_last = n - 1usize }
            bind_move(moves, shortcuts, k, t.runtime, keys[row_first], 36u32)
            bind_move(moves, shortcuts, k + 1usize, t.runtime, keys[row_last], 35u32)
            bind_move(moves, shortcuts, k + 2usize, t.runtime, keys[0usize], 36u32)
            shortcuts[k + 2usize].modifiers.control = true
            bind_move(moves, shortcuts, k + 3usize, t.runtime, keys[n - 1usize], 35u32)
            shortcuts[k + 3usize].modifiers.control = true
            k += 4usize
        } else {
            bind_move(moves, shortcuts, k, t.runtime, keys[0usize], 36u32)
            bind_move(moves, shortcuts, k + 1usize, t.runtime, keys[n - 1usize], 35u32)
            k += 2usize
            // (D1211) Page Up and Page Down move `page` rows, stopping at the ends.
            if page > 0usize {
                var up = 0usize
                if i > page { up = i - page }
                var down = i + page
                if down >= n { down = n - 1usize }
                bind_move(moves, shortcuts, k, t.runtime, keys[up], 33u32)
                bind_move(moves, shortcuts, k + 1usize, t.runtime, keys[down], 34u32)
                k += 2usize
            }
        }
        held[i] = nodes[i]
        nodes[i] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[base..k], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), held[i..i + 1usize])
        if paged_grid {
            let step = page * across
            var up = i % across
            if i >= step { up = i - step }
            var down = i
            while down + across < n && down + across <= i + step { down += across }
            bind_move(page_moves, page_keys, 2usize * i, t.runtime, keys[up], 33u32)
            bind_move(page_moves, page_keys, 2usize * i + 1usize, t.runtime, keys[down], 34u32)
            page_held[i] = nodes[i]
            nodes[i] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: page_keys[2usize * i..2usize * i + 2usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), page_held[i..i + 1usize])
        }
        i += 1usize
    }
    ret ok
}

// A list's form (D979): grouped (`surface-container-low`, `radius-md`) or full
// bleed; dividers between rows inset by `inset` (16 when grouped and 0); a
// subheader over the rows; a group title above and a footnote below (grouped);
// the width (0: the parent's); and the empty state's statement and suggestion.
// (D1240) `select`, when set, makes the list multi-select: it hears each
// selection gesture as a `ListSelect` and the caller keeps the selected set.
// (D1241) `bulk` are the selection bar's actions. (D1247) `loading`, with no
// items, is how many skeleton rows (3 to 8) stand in their place.
// (D1415) `loading_height` is the real rows' height the skeleton rows match (72
// when unset).
type ListOptions = struct { grouped: bool, dividers: bool, inset: f32, subheader: str, title: str, footnote: str, width: f32, empty_title: str, empty_message: str, select: widget.Change[ListSelect], bulk: []const overlay.MenuCommand, loading: usize, loading_height: f32 }

// (D1240) A multi-select list's selection gesture: toggle the row at `index`,
// extend the selection from the anchor to it, select all, or clear.
type ListSelectKind = enum u8 { Toggle, Extend, All, Clear }
type ListSelect = struct { kind: ListSelectKind, index: usize }

// A selection gesture bound to a key, moving the focus to `focus` when set.
type ListPick = struct { runtime: *widget.Runtime, select: widget.Change[ListSelect], kind: ListSelectKind, index: usize, focus: widget.Key, has_focus: bool }

fn list_pick_fire(ctx: *void) -> err {
    let p = back_of[ListPick](ctx)
    if p.has_focus { try widget.focus_key(p.runtime, p.focus) }
    ret widget.fire_change[ListSelect](p.select, ListSelect { kind: p.kind, index: p.index })
}

// A row press in a multi-select list: Ctrl (or Meta) toggles it and Shift
// extends to it; a plain press is the row's own action.
// (D1241) On touch in selection mode a plain tap toggles too.
type ListClick = struct { runtime: *widget.Runtime, select: widget.Change[ListSelect], index: usize, action: widget.Submit, toggles: bool }

fn list_click_fire(ctx: *void) -> err {
    let c = back_of[ListClick](ctx)
    let held = widget.modifiers(c.runtime)
    if c.toggles || held.control || held.meta { ret widget.fire_change[ListSelect](c.select, ListSelect { kind: .Toggle, index: c.index }) }
    if held.shift { ret widget.fire_change[ListSelect](c.select, ListSelect { kind: .Extend, index: c.index }) }
    ret widget.fire_submit(c.action)
}

// (D1240, D1245) Wraps each of `nodes` in a scope of selection keys: Space
// toggles it; Shift+Up and Shift+Down extend to the item `across` before or after
// and move there (and, in a grid, where `across` is its column count, Shift+Left
// and Shift+Right to the item before or after in reading order); Ctrl+A selects
// all and Escape clears.
fn selection_scopes(a: *mem.Arena, t: *const control.Theme, nodes: []widget.Node, keys: []const widget.Key, select: widget.Change[ListSelect], across: usize) -> err {
    ret selection_scopes_from(a, t, nodes, keys, select, across, 0usize)
}

// (D1246) The same over built items that start at item `base` of the whole set:
// the gestures report whole-set indices.
fn selection_scopes_from(a: *mem.Arena, t: *const control.Theme, nodes: []widget.Node, keys: []const widget.Key, select: widget.Change[ListSelect], across: usize, base: usize) -> err {
    var none: SelectionEdges = zero
    ret selection_scopes_edged(a, t, nodes, keys, select, across, base, none)
}

// (D1495) A virtual set's rows beyond the built ones: how many there are, their
// keys, and the viewport that reveals them (as `virtual_roving` has them).
type SelectionEdges = struct { active: bool, total: usize, source: KeySource, offset: f32, height: f32, extent: f32, change: widget.Change[f32] }

// (D1495) Shift+Up or Shift+Down past the built rows: extend the selection to
// the row, then reveal and focus it.
type EdgeExtend = struct { pick: ListPick, move: VirtualMove }

fn edge_extend_fire(ctx: *void) -> err {
    let e = back_of[EdgeExtend](ctx)
    try widget.fire_change[ListSelect](e.pick.select, ListSelect { kind: .Extend, index: e.pick.index })
    ret virtual_move(ctx_of(&e.move))
}

fn selection_scopes_edged(a: *mem.Arena, t: *const control.Theme, nodes: []widget.Node, keys: []const widget.Key, select: widget.Change[ListSelect], across: usize, base: usize, edges: SelectionEdges) -> err {
    let count = nodes.len
    if count == 0usize { ret ok }
    let (picks, picks_error) = mem.alloc[ListPick](a, 7usize * count)
    if picks_error != ok { ret TooLarge }
    let (keyed, keyed_error) = mem.alloc[widget.Shortcut](a, 7usize * count)
    if keyed_error != ok { ret TooLarge }
    let (held, held_error) = mem.alloc[widget.Node](a, count)
    if held_error != ok { ret TooLarge }
    var shifted: input.Modifiers = zero
    shifted.shift = true
    var controlled: input.Modifiers = zero
    controlled.control = true
    var i = 0usize
    while i < count {
        let b = 7usize * i
        var up = i
        if i >= across { up = i - across }
        var down = i
        if i + across < count { down = i + across }
        var before = i
        if i > 0usize { before = i - 1usize }
        var after = i
        if i + 1usize < count { after = i + 1usize }
        picks[b] = ListPick { runtime: t.runtime, select: select, kind: .Toggle, index: base + i, focus: 0u64, has_focus: false }
        picks[b + 1usize] = ListPick { runtime: t.runtime, select: select, kind: .Extend, index: base + up, focus: keys[up], has_focus: true }
        picks[b + 2usize] = ListPick { runtime: t.runtime, select: select, kind: .Extend, index: base + down, focus: keys[down], has_focus: true }
        picks[b + 3usize] = ListPick { runtime: t.runtime, select: select, kind: .All, index: base + i, focus: 0u64, has_focus: false }
        picks[b + 4usize] = ListPick { runtime: t.runtime, select: select, kind: .Clear, index: base + i, focus: 0u64, has_focus: false }
        picks[b + 5usize] = ListPick { runtime: t.runtime, select: select, kind: .Extend, index: base + before, focus: keys[before], has_focus: true }
        picks[b + 6usize] = ListPick { runtime: t.runtime, select: select, kind: .Extend, index: base + after, focus: keys[after], has_focus: true }
        keyed[b] = widget.Shortcut { key: 32u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&picks[b]), invoke: list_pick_fire } }
        keyed[b + 1usize] = widget.Shortcut { key: 38u32, modifiers: shifted, action: widget.Submit { ctx: ctx_of(&picks[b + 1usize]), invoke: list_pick_fire } }
        keyed[b + 2usize] = widget.Shortcut { key: 40u32, modifiers: shifted, action: widget.Submit { ctx: ctx_of(&picks[b + 2usize]), invoke: list_pick_fire } }
        keyed[b + 3usize] = widget.Shortcut { key: 65u32, modifiers: controlled, action: widget.Submit { ctx: ctx_of(&picks[b + 3usize]), invoke: list_pick_fire } }
        keyed[b + 4usize] = widget.Shortcut { key: 27u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&picks[b + 4usize]), invoke: list_pick_fire } }
        keyed[b + 5usize] = widget.Shortcut { key: 37u32, modifiers: shifted, action: widget.Submit { ctx: ctx_of(&picks[b + 5usize]), invoke: list_pick_fire } }
        keyed[b + 6usize] = widget.Shortcut { key: 39u32, modifiers: shifted, action: widget.Submit { ctx: ctx_of(&picks[b + 6usize]), invoke: list_pick_fire } }
        // (D1495) At the built rows' edges of a virtual set, Shift+Up and
        // Shift+Down reach the rows beyond.
        if edges.active && across == 1usize && mem.address_of(t.runtime) != 0usize {
            var beyond = 0usize
            var has_beyond = false
            var code = 38u32
            if i == 0usize && base > 0usize {
                beyond = base - 1usize
                has_beyond = true
            }
            if i + 1usize == count && base + count < edges.total && !(i == 0usize && base > 0usize) {
                beyond = base + count
                has_beyond = true
                code = 40u32
            }
            if has_beyond {
                let (hops, hops_error) = mem.alloc[EdgeExtend](a, 1usize)
                if hops_error != ok { ret TooLarge }
                let beyond_key = edges.source.key(edges.source.ctx, beyond)
                hops[0usize] = EdgeExtend { pick: ListPick { runtime: t.runtime, select: select, kind: .Extend, index: beyond, focus: beyond_key, has_focus: true }, move: VirtualMove { runtime: t.runtime, key: beyond_key, offset: virtual_offset(beyond, edges.total, edges.offset, edges.height, edges.extent), previous: edges.offset, change: edges.change } }
                var slot = b + 1usize
                if code == 40u32 { slot = b + 2usize }
                keyed[slot] = widget.Shortcut { key: code, modifiers: shifted, action: widget.Submit { ctx: ctx_of(&hops[0usize]), invoke: edge_extend_fire } }
            }
        }
        var bound = 5usize
        if across > 1usize { bound = 7usize }
        held[i] = nodes[i]
        nodes[i] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: keyed[b..b + bound], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), held[i..i + 1usize])
        i += 1usize
    }
    ret ok
}

fn list_options() -> ListOptions {
    var out: ListOptions = zero
    ret out
}

// v2 (D979, docs/ux/components/List): the rows (`row_of`, keyed by `keys`) on
// `surface` with 8 above and below, or grouped on `surface-container-low` with
// `radius-md`, no padding, its `label-medium` `on-surface-variant` title 16 in
// and 8 above and its `body-small` footnote 16 in and 8 below; 1px
// `outline-variant` dividers between rows, inset `inset` (16 grouped); a
// `title-small` `primary` subheader 16 in, 16 above and 8 below. One Tab stop a
// row with Up, Down, Home and End moving the focus, and (D1211) Page Up and
// Page Down moving it by the window's height in rows. With no rows and an
// `empty_title`, the compact empty state stands in their place. A list named
// `label` with its count. (D1240) With `options.select` set the list is
// multi-select: Ctrl-click or Space toggles a row, Shift-click or Shift+Up/Down
// extends to it, Ctrl+A selects all and Escape clears; the caller keeps the set.
// (D1241) While any row is selected every row leads with its checkbox and the
// `selection_bar` stands above the rows; on touch a hold or, once in the mode,
// a tap toggles.
// (D1247) `loading` skeleton rows stand in for no rows.
// (D1542) A removed row collapses where it stood (`list_leaving`).
// (D1543) The subheader sticks at its viewport's top (`list_sticky`).
// ponytail: the caller sets `selected` from the gestures; reduced motion drops a removed row rather than cross-fading it; a removal
// past the 12th row is not seen. (D1507) Rows that arrive grow in. (D1497) A page is the enclosing viewport's
// height over the first row's (the window's outside one).
// (D1507) A list's rows that arrived after it stood: up to eight keys and when
// each first appeared.
type ListArrivals = struct { keys: [8]widget.Key, since: [8]i64, count: usize }

// (D1507, docs/ux/components/List, motion) How far a row keyed `row_key` of the
// list keyed `key` has come in: a row that first appears in a list already
// standing grows to its height and fades in over `duration-medium-1` on
// `ease-emphasized-decelerate` (kept on the list, slot `key + 1048614`); the
// list's own first rows, and reduced motion, stand at once.
fn list_arrival(t: *const control.Theme, key: widget.Key, row_key: widget.Key) -> f32 {
    if mem.address_of(t.runtime) == 0usize || t.tokens.motion.reduced { ret 1.0 }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret 1.0 }
    let (list_id, list_found) = widget.find_by_key(s, key)
    if list_found != 1usize { ret 1.0 }
    var build = widget.BuildContext { runtime: t.runtime, element: list_id, frame: 0u64 }
    var fresh: ListArrivals = zero
    let (arrivals, _, arrivals_error) = widget.state[ListArrivals](&build, key + 1048614u64, fresh)
    if arrivals_error != ok { ret 1.0 }
    let now = widget.frame_time(t.runtime).nanos
    let span = i64(t.tokens.durations.medium1) * 1000000i64
    var k = 0usize
    while k < arrivals.count {
        if arrivals.keys[k] == row_key {
            let gone = now - arrivals.since[k]
            if span <= 0i64 || gone >= span { ret 1.0 }
            widget.request_animation_frame(t.runtime)
            if gone < 0i64 { ret 0.0 }
            ret animation.ease(.EmphasizedDecelerate, f32(gone) / f32(span))
        }
        k += 1usize
    }
    let (_, row_found) = widget.find_by_key(s, row_key)
    if row_found != 0usize { ret 1.0 }
    // A new row: remembered in the oldest slot once eight are held.
    var slot = arrivals.count
    if slot == 8usize {
        slot = 0usize
        var oldest = 1usize
        while oldest < 8usize {
            if arrivals.since[oldest] < arrivals.since[slot] { slot = oldest }
            oldest += 1usize
        }
    } else {
        arrivals.count += 1usize
    }
    arrivals.keys[slot] = row_key
    arrivals.since[slot] = now
    widget.request_animation_frame(t.runtime)
    ret 0.0
}

// (D1542) What a list saw last frame: its first 12 row keys and their count,
// and the row leaving: where it stood, how tall, and since when.
type ListSeen = struct { keys: [12]widget.Key, count: usize, gone: usize, height: f32, since: i64, leaving: bool }

// (D1542, docs/ux/components/List, motion) A removed row collapses where it
// stood: its index and the height still standing (0 when none leaves). One
// row fewer than last frame is a removal, at the first key that differs; its
// height is its row's last bounds, and it falls to nothing over
// `duration-short-4` on `ease-emphasized-accelerate` (kept on the list, slot
// `key + 1048615`). Reduced motion removes it at once.
fn list_leaving(t: *const control.Theme, key: widget.Key, keys: []const widget.Key) -> (usize, f32) {
    if mem.address_of(t.runtime) == 0usize { ret (0usize, 0.0) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (0usize, 0.0) }
    let (list_id, list_found) = widget.find_by_key(s, key)
    if list_found != 1usize { ret (0usize, 0.0) }
    var build = widget.BuildContext { runtime: t.runtime, element: list_id, frame: 0u64 }
    var fresh: ListSeen = zero
    let (seen, _, seen_error) = widget.state[ListSeen](&build, key + 1048615u64, fresh)
    if seen_error != ok { ret (0usize, 0.0) }
    let now = widget.frame_time(t.runtime).nanos
    if seen.count == keys.len + 1usize && !t.tokens.motion.reduced {
        var at = 0usize
        while at < keys.len && at < 12usize && keys[at] == seen.keys[at] { at += 1usize }
        seen.gone = at
        seen.height = 0.0
        if at < 12usize {
            let (row_id, row_found) = widget.find_by_key(s, seen.keys[at])
            if row_found == 1usize {
                let (was, had) = widget.bounds_of(t.runtime, row_id)
                if had { seen.height = was.height }
            }
        }
        seen.since = now
        seen.leaving = seen.height > 0.0
    }
    seen.count = keys.len
    var i = 0usize
    while i < keys.len && i < 12usize {
        seen.keys[i] = keys[i]
        i += 1usize
    }
    if !seen.leaving { ret (0usize, 0.0) }
    let p = f32(now - seen.since) / (f32(t.tokens.durations.short4) * 1000000.0)
    if p >= 1.0 {
        seen.leaving = false
        ret (0usize, 0.0)
    }
    widget.request_animation_frame(t.runtime)
    ret (seen.gone, seen.height * (1.0 - animation.bezier(0.3, 0.0, 0.8, 0.15, p)))
}

fn list_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const RowItem, keys: []const widget.Key, options: ListOptions) -> (widget.Node, err) {
    if keys.len != items.len { ret (zero, TooLarge) }
    let (rows, rows_error) = mem.alloc[widget.Node](a, items.len)
    if rows_error != ok { ret (zero, TooLarge) }
    var width = options.width
    let selecting = widget.change_set[ListSelect](options.select.invoke) && mem.address_of(t.runtime) != 0usize
    // (D1241) Selection mode: while any row is selected every row leads with its
    // checkbox and the selection bar stands above the rows.
    var chosen_count = 0usize
    var c = 0usize
    while c < items.len {
        if items[c].selected { chosen_count += 1usize }
        c += 1usize
    }
    let touch = density_of(t) == 2usize
    let in_mode = selecting && chosen_count > 0usize
    let (holds, holds_error) = mem.alloc[ListPick](a, items.len)
    if holds_error != ok { ret (zero, TooLarge) }
    let (hold_fires, hold_fires_error) = mem.alloc[widget.Submit](a, items.len)
    if hold_fires_error != ok { ret (zero, TooLarge) }
    let (shown, shown_error) = mem.alloc[RowItem](a, items.len)
    if shown_error != ok { ret (zero, TooLarge) }
    let (clicks, clicks_error) = mem.alloc[ListClick](a, items.len)
    if clicks_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < items.len {
        shown[i] = items[i]
        if selecting {
            clicks[i] = ListClick { runtime: t.runtime, select: options.select, index: i, action: items[i].action, toggles: in_mode && touch }
            shown[i].action = widget.Submit { ctx: ctx_of(&clicks[i]), invoke: list_click_fire }
            shown[i].has_checkbox = in_mode
        }
        let (made, made_error) = row_of(a, keys[i], t, &shown[i], i, items.len, width)
        if made_error != ok { ret (zero, made_error) }
        rows[i] = made
        // (D1507) A row arriving grows to its height and fades in; every row
        // stands in its (clipping) arrival box, so none is remade when it lands.
        let arrived = list_arrival(t, key, keys[i])
        let (arriving, arriving_error) = mem.alloc[widget.Node](a, 1usize)
        if arriving_error != ok { ret (zero, TooLarge) }
        arriving[0usize] = made
        var arrival_look = style.defaults()
        if arrived < 1.0 {
            arrival_look.height = style.Length { Px: row_height(t, row_lines(&items[i])) * arrived }
            arrival_look.overflow = .Clip
            arrival_look.opacity = arrived
        }
        rows[i] = widget.box(0u64, arrival_look, arriving[0usize..1usize])
        if selecting && touch && items[i].commands.len == 0usize && !items[i].disabled {
            holds[i] = ListPick { runtime: t.runtime, select: options.select, kind: .Toggle, index: i, focus: 0u64, has_focus: false }
            hold_fires[i] = widget.Submit { ctx: ctx_of(&holds[i]), invoke: list_pick_fire }
            let hold_error = widget.long_press(t.runtime, keys[i], &hold_fires[i])
            if hold_error != ok { ret (zero, hold_error) }
        }
        i += 1usize
    }
    var page = 0usize
    if items.len > 0usize && mem.address_of(t.runtime) != 0usize {
        let tall = row_height(t, row_lines(&items[0usize]))
        let window = widget.surface_size(t.runtime)
        var room = window.height
        let (around, has_around) = widget.viewport_extent_around(t.runtime, keys[0usize])
        if has_around { room = around }
        if tall > 0.0 && room > tall { page = usize(room / tall) }
        // Before the first layout the window is unknown: a page is the list.
        if page == 0usize { page = items.len }
    }
    let rove_error = roving(a, t, rows, keys, 1usize, page)
    if rove_error != ok { ret (zero, rove_error) }
    // (D1240) A multi-select row's keys, in a scope of their own round the roving
    // one (`selection_scopes`).
    if selecting {
        let scoped_error = selection_scopes(a, t, rows, keys, options.select, 1usize)
        if scoped_error != ok { ret (zero, scoped_error) }
    }
    var inset = options.inset
    if options.grouped && !(inset > 0.0) { inset = 16.0 }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize * items.len + 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var p = 0usize
    // (D1542) The removed row's place, closing.
    let (gone_at, gone_height) = list_leaving(t, key, keys)
    if options.subheader.len > 0usize {
        var heading = control.text_options()
        heading.role = .TitleSmall
        heading.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, options.subheader, t, heading, style.color(t.tokens, .Primary))
        if said_error != ok { ret (zero, said_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = said
        parts[p] = widget.padded(0u64, 16.0, 16.0, 16.0, 8.0, style.defaults(), held[0usize..1usize])
        p += 1usize
    }
    i = 0usize
    while i < items.len {
        if gone_height > 0.0 && gone_at == i {
            parts[p] = widget.box(0u64, control.sized_style(width, gone_height), zero)
            p += 1usize
        }
        if options.dividers && i > 0usize {
            var line = control.divider_options()
            line.start = inset
            let (drawn, drawn_error) = control.divider_of(a, 0u64, t, line)
            if drawn_error != ok { ret (zero, drawn_error) }
            parts[p] = drawn
            p += 1usize
        }
        parts[p] = rows[i]
        p += 1usize
        i += 1usize
    }
    if gone_height > 0.0 && gone_at >= items.len {
        parts[p] = widget.box(0u64, control.sized_style(width, gone_height), zero)
        p += 1usize
    }
    if items.len == 0usize && options.loading > 0usize {
        let (loading_node, loading_error) = loading_rows_sized(a, key + 1u64, t, options.loading, width, options.loading_height)
        if loading_error != ok { ret (zero, loading_error) }
        parts[p] = loading_node
        p += 1usize
    } else if items.len == 0usize && options.empty_title.len > 0usize {
        var empty = control.empty_options()
        empty.compact = true
        empty.width = width
        let (said, said_error) = control.empty_state_of(a, key + 1u64, t, options.empty_title, options.empty_message, empty)
        if said_error != ok { ret (zero, said_error) }
        parts[p] = said
        p += 1usize
    }
    var box_style = style.defaults()
    if width > 0.0 { box_style.width = style.Length { Px: width } }
    if options.grouped {
        box_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
        box_style.radius = t.tokens.radii.md
        box_style.overflow = .Clip
    } else {
        box_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
        let eight = style.Length { Px: 8.0 }
        let none = style.Length { Px: 0.0 }
        box_style.padding = style.EdgeLengths { left: none, top: eight, right: none, bottom: eight }
    }
    let body = widget.flex(key, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, box_style, parts[0usize..p])
    let (outer, outer_error) = mem.alloc[widget.Node](a, 3usize)
    if outer_error != ok { ret (zero, TooLarge) }
    var o = 0usize
    var note = control.text_options()
    note.wrap = .None
    let muted = style.color(t.tokens, .OnSurfaceVariant)
    if in_mode {
        let (bar, bar_error) = selection_bar(a, key ^ hash.fnv1a64("selection-bar"), t, chosen_count, options.select, options.bulk, width)
        if bar_error != ok { ret (zero, bar_error) }
        outer[o] = bar
        o += 1usize
    } else if options.grouped && options.title.len > 0usize {
        note.role = .LabelMedium
        let (said, said_error) = control.colored_text(a, 0u64, options.title, t, note, muted)
        if said_error != ok { ret (zero, said_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = said
        outer[o] = widget.padded(0u64, 16.0, 0.0, 16.0, 8.0, style.defaults(), held[0usize..1usize])
        o += 1usize
    }
    outer[o] = body
    if options.subheader.len > 0usize {
        let (sticking, sticking_error) = list_sticky(a, key, t, options.subheader, width, body)
        if sticking_error != ok { ret (zero, sticking_error) }
        outer[o] = sticking
    }
    o += 1usize
    if options.grouped && options.footnote.len > 0usize {
        note.role = .BodySmall
        let (said, said_error) = control.colored_text(a, 0u64, options.footnote, t, note, muted)
        if said_error != ok { ret (zero, said_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = said
        outer[o] = widget.padded(0u64, 16.0, 8.0, 16.0, 0.0, style.defaults(), held[0usize..1usize])
        o += 1usize
    }
    var sem: widget.Semantics = zero
    sem.role = 10u8
    sem.label = label
    sem.row_count = u32(items.len)
    ret (widget.semantics(0u64, sem, style.defaults(), outer[0usize..o]), ok)
}

// (D1543, docs/ux/components/List, subheader) A list with a subheader stands in a
// stack of its own; once the list's top has scrolled above its viewport's (as
// last laid out) and more than a subheader of it is still in view, a copy of the
// subheader -- `title-small` `primary`, 16 in, 16 above and 8 below -- stands
// stuck at the viewport's top on `surface-container` (keyed
// `key ^ fnv1a64("stuck-subheader")`, out of the tree), pushed up by the list's
// end.
fn list_sticky(a: *mem.Arena, key: widget.Key, t: *const control.Theme, subheader: str, width: f32, body: widget.Node) -> (widget.Node, err) {
    let (layers, layers_error) = mem.alloc[widget.Node](a, 5usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = body
    var count = 1usize
    if mem.address_of(t.runtime) != 0usize {
        let (own, has_own) = widget.bounds_for_key(t.runtime, key)
        let (view, has_view) = widget.viewport_around(t.runtime, key)
        var heading = control.text_options()
        heading.role = .TitleSmall
        heading.wrap = .None
        let tall = 24.0 + style.text_style(t.tokens, .TitleSmall).line_height
        if has_own && has_view && own.y < view.y && own.y + own.height > view.y + tall {
            var stuck_y = view.y - own.y
            if stuck_y > own.height - tall { stuck_y = own.height - tall }
            let (said, said_error) = control.colored_text(a, 0u64, subheader, t, heading, style.color(t.tokens, .Primary))
            if said_error != ok { ret (zero, said_error) }
            layers[4usize] = said
            var band = style.defaults()
            if width > 0.0 { band.width = style.Length { Px: width } } else { band.width = style.Length { Px: own.width } }
            band.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
            layers[3usize] = widget.padded(key ^ hash.fnv1a64("stuck-subheader"), 16.0, 16.0, 16.0, 8.0, band, layers[4usize..5usize])
            var quiet: widget.Semantics = zero
            quiet.hidden = true
            layers[2usize] = widget.semantics(0u64, quiet, style.defaults(), layers[3usize..4usize])
            layers[1usize] = widget.positioned(0u64, 0.0, stuck_y, style.defaults(), layers[2usize..3usize])
            count = 2usize
        }
    }
    ret (widget.stack(0u64, style.defaults(), layers[0usize..count]), ok)
}

// (D1241, docs/ux/components/List, selection bar) In place of the list's header
// while rows are selected (a list keys it `key ^ fnv1a64("selection-bar")`): a
// `surface-container` bar `control-lg` 48 tall (64 on touch), 4 in at the start
// and 8 at the end: a Clear button (keyed `key + 1`) firing `Clear`, "`count`
// selected" in `title-medium` `on-surface`, and each of `bulk` as an icon button
// named by its label (`key + 2 + i`). A group in the tree named by the count.
fn selection_bar(a: *mem.Arena, key: widget.Key, t: *const control.Theme, count: usize, select: widget.Change[ListSelect], bulk: []const overlay.MenuCommand, width: f32) -> (widget.Node, err) {
    let (made, made_error) = selection_bar_of(a, key, t, count, select, bulk, width, false)
    ret (made, made_error)
}

// (D1246) A table's selection bar (`tabular`) is `secondary-container` with its
// count in `title-small` and everything in `on-secondary-container`.
// (D1304) A table's bulk actions are text buttons in `on-secondary-container`,
// a destructive one in `error`.
fn selection_bar_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, count: usize, select: widget.Change[ListSelect], bulk: []const overlay.MenuCommand, width: f32, tabular: bool) -> (widget.Node, err) {
    let touch = density_of(t) == 2usize
    var ink = style.color(t.tokens, .OnSurface)
    var muted = style.color(t.tokens, .OnSurfaceVariant)
    if tabular {
        ink = style.color(t.tokens, .OnSecondaryContainer)
        muted = ink
    }
    var side = t.tokens.sizes.control_md
    if touch { side = t.tokens.sizes.target_touch }
    let glyph = t.tokens.sizes.icon_md
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize + bulk.len)
    if parts_error != ok { ret (zero, TooLarge) }
    let (picks, picks_error) = mem.alloc[ListPick](a, 1usize)
    if picks_error != ok { ret (zero, TooLarge) }
    let (clear, clear_error) = mem.alloc[widget.Submit](a, 1usize)
    if clear_error != ok { ret (zero, TooLarge) }
    picks[0usize] = ListPick { runtime: t.runtime, select: select, kind: .Clear, index: 0usize, focus: 0u64, has_focus: false }
    clear[0usize] = widget.Submit { ctx: ctx_of(&picks[0usize]), invoke: list_pick_fire }
    let (clear_button, clear_button_error) = control.glyph_action(a, key + 1u64, t, .Cross, "Clear selection", &clear[0usize], side, glyph, muted, true, 0u32, 0u32, 0u64)
    if clear_button_error != ok { ret (zero, clear_button_error) }
    parts[0usize] = clear_button
    let (said_bytes, said_bytes_error) = mem.alloc[u8](a, 40usize)
    if said_bytes_error != ok { ret (zero, TooLarge) }
    var n = control.write_i64(said_bytes, i64(count))
    n += control.copy_text(said_bytes[n..40usize], " selected")
    var caption = control.text_options()
    caption.role = .TitleMedium
    if tabular { caption.role = .TitleSmall }
    caption.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, said_bytes[0usize..n], t, caption, ink)
    if said_error != ok { ret (zero, said_error) }
    let (said_held, said_held_error) = mem.alloc[widget.Node](a, 1usize)
    if said_held_error != ok { ret (zero, TooLarge) }
    said_held[0usize] = said
    var grow = style.defaults()
    grow.width = style.Length { Flex: 1.0 }
    // (D1300) The count is a polite status, so a change of selection is said.
    let (counted, counted_error) = mem.alloc[widget.Node](a, 1usize)
    if counted_error != ok { ret (zero, TooLarge) }
    counted[0usize] = widget.box(0u64, grow, said_held[0usize..1usize])
    var count_sem: widget.Semantics = zero
    count_sem.role = 26u8
    count_sem.label = said_bytes[0usize..n]
    count_sem.live = 1u8
    parts[1usize] = widget.semantics(0u64, count_sem, grow, counted[0usize..1usize])
    var b = 0usize
    while b < bulk.len && tabular {
        let bulk_key = key + 2u64 + u64(b)
        var look = control.button_look(t, style.resolve(t.tokens, .Plain, control.control_state(t, bulk_key, bulk[b].enabled, false)), bulk[b].enabled)
        if bulk[b].enabled {
            look.foreground = ink
            if bulk[b].destructive { look.foreground = style.color(t.tokens, .Error) }
        }
        var worded = control.text_options()
        worded.role = .Label
        worded.wrap = .None
        let (word_node, word_error) = control.colored_text(a, 0u64, bulk[b].label, t, worded, look.foreground)
        if word_error != ok { ret (zero, word_error) }
        let (acted, acted_error) = control.pressable(a, bulk_key, t, 3u8, bulk[b].label, look, bulk[b].enabled, false, &bulk[b].action, word_node)
        if acted_error != ok { ret (zero, acted_error) }
        parts[2usize + b] = acted
        b += 1usize
    }
    while b < bulk.len {
        let (acted, acted_error) = control.glyph_action(a, key + 2u64 + u64(b), t, bulk[b].glyph, bulk[b].label, &bulk[b].action, side, glyph, muted, bulk[b].enabled, 0u32, 0u32, 0u64)
        if acted_error != ok { ret (zero, acted_error) }
        parts[2usize + b] = acted
        b += 1usize
    }
    var height = t.tokens.sizes.control_lg
    if touch { height = 64.0 }
    var bar_style = control.sized_style(width, height)
    if width <= 0.0 { bar_style.width = style.Length { Percent: 100.0 } }
    bar_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
    if tabular { bar_style.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) } }
    let none = style.Length { Px: 0.0 }
    bar_style.padding = style.EdgeLengths { left: style.Length { Px: 4.0 }, top: none, right: style.Length { Px: 8.0 }, bottom: none }
    let (row_node, row_node_error) = mem.alloc[widget.Node](a, 1usize)
    if row_node_error != ok { ret (zero, TooLarge) }
    row_node[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, bar_style, parts[0usize..2usize + bulk.len])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = said_bytes[0usize..n]
    ret (widget.semantics(key, sem, style.defaults(), row_node[0usize..1usize]), ok)
}

// (D1247, docs/ux/components/List, loading) `count` skeleton rows (held to 3..8)
// `width` wide (360 when unset) in a busy group named "Loading" (keyed `key`),
// the rows themselves out of the tree.
// (D1386) Past 10 seconds, "Still loading" under them.
// (D1415) `loading_rows_sized` matches the real rows' height.
fn loading_rows(a: *mem.Arena, key: widget.Key, t: *const control.Theme, count: usize, width: f32) -> (widget.Node, err) {
    let (made, made_error) = loading_rows_sized(a, key, t, count, width, 72.0)
    ret (made, made_error)
}

fn loading_rows_sized(a: *mem.Arena, key: widget.Key, t: *const control.Theme, count: usize, width: f32, height: f32) -> (widget.Node, err) {
    var tall = height
    if !(tall > 0.0) { tall = 72.0 }
    var n = count
    if n < 3usize { n = 3usize }
    if n > 8usize { n = 8usize }
    var wide = width
    if !(wide > 0.0) { wide = 360.0 }
    let (sweep, sweep_error) = control.placeholder_sweep(a, t, 0.0, wide, 0.4)
    if sweep_error != ok { ret (zero, sweep_error) }
    let (bones, bones_error) = mem.alloc[widget.Node](a, n)
    if bones_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < n {
        let (bone, bone_error) = control.skeleton_row_sized(a, 0u64, t, wide, tall, sweep)
        if bone_error != ok { ret (zero, bone_error) }
        bones[i] = bone
        i += 1usize
    }
    // (D1386, docs/ux/components/List, loading) Loading for more than 10 seconds,
    // a `body-medium` `on-surface-variant` "Still loading" (keyed `key + 2`), 16 in
    // and 12 down, under the rows; the wait is timed on the loading group.
    var shown_rows = bones[0usize..n]
    if loading_for(t, key) > 10000000000i64 {
        let (longer, longer_error) = mem.alloc[widget.Node](a, n + 1usize)
        if longer_error != ok { ret (zero, TooLarge) }
        var b = 0usize
        while b < n {
            longer[b] = bones[b]
            b += 1usize
        }
        var said = control.text_options()
        said.role = .BodyMedium
        let (still, still_error) = control.colored_text(a, key + 2u64, "Still loading", t, said, style.color(t.tokens, .OnSurfaceVariant))
        if still_error != ok { ret (zero, still_error) }
        let (padded_still, padded_still_error) = mem.alloc[widget.Node](a, 1usize)
        if padded_still_error != ok { ret (zero, TooLarge) }
        padded_still[0usize] = still
        longer[n] = widget.padded(0u64, 16.0, 12.0, 16.0, 0.0, style.defaults(), padded_still[0usize..1usize])
        shown_rows = longer[0usize..n + 1usize]
    }
    let column = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), shown_rows)
    let (made, made_error) = control.placeholder_region(a, key, t, "Loading", sweep, column)
    ret (made, made_error)
}

// (D1386) How long the element keyed `key` has been built without a break, from
// a cell on it (0 before its second frame); asks for a frame while under 10 s.
type LoadingSince = struct { set: bool, since: i64 }

fn loading_for(t: *const control.Theme, key: widget.Key) -> i64 {
    if mem.address_of(t.runtime) == 0usize { ret 0i64 }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret 0i64 }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret 0i64 }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: LoadingSince = zero
    let (kept, _, kept_error) = widget.state[LoadingSince](&build, key ^ hash.fnv1a64("loading-since"), fresh)
    if kept_error != ok { ret 0i64 }
    let now = widget.frame_time(t.runtime).nanos
    if !kept.set {
        kept.set = true
        kept.since = now
    }
    let spent = now - kept.since
    if spent <= 10000000000i64 { widget.request_animation_frame(t.runtime) }
    ret spent
}

// A source of rows (D979): the count, a row's stable key and its content.
type RowSource = struct { ctx: *void, count: fn(*void) -> usize, key: fn(*void, usize) -> widget.Key, item: fn(*void, usize) -> RowItem }

// A virtual list's form (D979): the rows' line count (one height a list),
// dividers and their inset, the viewport's size, the offset and whom to tell.
// (D1315) `pending_from` (with `has_pending`): rows from that index show as
// placeholders; `cap` is the end cap after the last row (`cap_text` its words,
// `retry` its Retry); `anchored` keeps the list at its end, `offset` and
// `change` then measuring up from the end.
// (D1324) `headers` are the source's section-header rows (ascending indices):
// the one over the rows at the top pins there.
type VirtualListOptions = struct { lines: usize, dividers: bool, inset: f32, width: f32, height: f32, offset: f32, change: widget.Change[f32], pending_from: usize, has_pending: bool, cap: EndCap, cap_text: str, retry: widget.Submit, anchored: bool, headers: []const usize }

// (D1315) A virtual list's end cap: none, loading the next page, the count at the
// true end, or a failed page.
type EndCap = enum u8 { None, Loading, Count, Failed }

// (D1315) An anchored list's scroll: the runtime's top offset back to a distance
// from the end.
type AnchorChange = struct { end: f32, change: widget.Change[f32] }

fn anchor_change_fire(ctx: *void, value: f32) -> err {
    let c = mem.cast[*AnchorChange](ctx)
    var from_end = c.end - value
    if from_end < 0.0 { from_end = 0.0 }
    ret widget.fire_change[f32](c.change, from_end)
}

// (D1315, docs/ux/components/VirtualList, placeholder row) A row whose data has
// not arrived: two skeleton lines 12 and 10 tall, 70% and 30% of the text's
// width, 16 in, keyed `key`, `height` tall, out of the tree.
fn placeholder_row(a: *mem.Arena, key: widget.Key, t: *const control.Theme, width: f32, height: f32) -> (widget.Node, err) {
    let text_width = control.max_zero(width - 32.0)
    let (sweep, sweep_error) = control.placeholder_sweep(a, t, 0.0, width, 0.4)
    if sweep_error != ok { ret (zero, sweep_error) }
    var line = control.skeleton_options()
    line.shape = .Line
    line.sweep = sweep
    let (first, e1) = control.skeleton_of(a, 0u64, t, text_width * 0.7, 12.0, line)
    let (second, e2) = control.skeleton_of(a, 0u64, t, text_width * 0.3, 10.0, line)
    if e1 != ok || e2 != ok { ret (zero, TooLarge) }
    let (bars, bars_error) = mem.alloc[widget.Node](a, 2usize)
    if bars_error != ok { ret (zero, TooLarge) }
    bars[0usize] = first
    bars[1usize] = second
    var row_style = control.sized_style(width, height)
    let side = style.Length { Px: 16.0 }
    let flat = style.Length { Px: 0.0 }
    row_style.padding = style.EdgeLengths { left: side, top: flat, right: side, bottom: flat }
    ret (widget.flex(key, ui_layout.Flex { axis: .Vertical, main: .Center, cross: .Start, gap: 8.0 }, row_style, bars[0usize..2usize]), ok)
}

// (D1315, docs/ux/components/VirtualList, end cap) The row after the last:
// loading, a 24 ring before `text`; the count, `text` alone; failed, `text` and a
// Retry text button (`key ^ fnv1a64("end-retry")`); `body-medium`
// `on-surface-variant`, centred, `height` tall, keyed `key ^ fnv1a64("end-cap")`,
// a polite status.
fn end_cap_row(a: *mem.Arena, key: widget.Key, t: *const control.Theme, cap: EndCap, text: str, retry: *const widget.Submit, width: f32, height: f32) -> (widget.Node, err) {
    let (bits, bits_error) = mem.alloc[widget.Node](a, 3usize)
    if bits_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if cap == .Loading {
        let (ring, ring_error) = control.progress_ring(a, 0u64, t, text, 0.0, true, 24.0)
        if ring_error != ok { ret (zero, ring_error) }
        bits[n] = ring
        n += 1usize
    }
    var said_look = control.text_options()
    said_look.role = .BodyMedium
    said_look.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, text, t, said_look, style.color(t.tokens, .OnSurfaceVariant))
    if said_error != ok { ret (zero, said_error) }
    bits[n] = said
    n += 1usize
    if cap == .Failed {
        var plain = control.button_options()
        plain.variant = .Plain
        let (again, again_error) = control.button(a, key ^ hash.fnv1a64("end-retry"), t, "Retry", retry, plain)
        if again_error != ok { ret (zero, again_error) }
        bits[n] = again
        n += 1usize
    }
    let (cap_line, cap_line_error) = mem.alloc[widget.Node](a, 1usize)
    if cap_line_error != ok { ret (zero, TooLarge) }
    cap_line[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 12.0 }, control.sized_style(width, height), bits[0usize..n])
    var sem: widget.Semantics = zero
    sem.role = 26u8
    sem.label = text
    sem.live = 1u8
    ret (widget.semantics(key ^ hash.fnv1a64("end-cap"), sem, style.defaults(), cap_line[0usize..1usize]), ok)
}

fn virtual_list_options() -> VirtualListOptions {
    var out: VirtualListOptions = zero
    out.lines = 1usize
    ret out
}

// Visible rows plus one viewport before and after, clipped to the source.
// `virtual_range` for entries some of which are taller (`extras`, by index): the first and the count
// of the entries the viewport and one viewport either side touch.
fn virtual_range_extras(offset: f32, viewport: f32, total: usize, extent: f32, extras: []const widget.VirtualExtra) -> (usize, usize) {
    if extras.len == 0usize {
        let (first, count) = virtual_range(offset, viewport, total, extent)
        ret (first, count)
    }
    var shown = offset
    if shown < 0.0 { shown = 0.0 }
    var start = shown - viewport
    if start < 0.0 { start = 0.0 }
    let finish = shown + 2.0 * viewport
    var top: f32 = 0.0
    var at = 0usize
    var first = total
    var end = total
    var k = 0usize
    while at < total {
        var h = extent
        if k < extras.len && extras[k].index == at {
            h += extras[k].extra
            k += 1usize
        }
        if first == total && top + h > start { first = at }
        if top >= finish {
            end = at
            break
        }
        top += h
        at += 1usize
    }
    if first >= end { ret (first, 0usize) }
    ret (first, end - first)
}

fn virtual_range(offset: f32, viewport: f32, total: usize, extent: f32) -> (usize, usize) {
    if total == 0usize || extent <= 0.0 || viewport <= 0.0 {
        let (first, count) = widget.visible_range(offset, viewport, total, extent)
        ret (first, count)
    }
    var shown = offset
    if shown < 0.0 { shown = 0.0 }
    var start = shown - viewport
    if start < 0.0 { start = 0.0 }
    let first = usize(start / extent)
    let finish = shown + 2.0 * viewport
    var end = usize(finish / extent)
    if f32(end) * extent < finish { end += 1usize }
    if end > total { end = total }
    if first >= end { ret (first, 0usize) }
    ret (first, end - first)
}

// v2 (D979, docs/ux/components/VirtualList): the source's rows as `row_of`
// rows of one height for `lines` in a clipped viewport (keyed `key`) on
// `surface`, those in view plus one viewport above and below built and keyed by the
// source; a 1px `outline-variant` divider inset `inset` under every row but the
// last; the runtime's rounded thumb in `on-surface-variant` at 50%; Up, Down,
// Page Up, Page Down, Home and End moving the focus by stable key and requesting
// the minimum caller-owned offset that reveals it. A list named `label` with the
// full count, each row at its true position.
// (D1315) Placeholder rows, the end cap and the end-anchored mode
// (`VirtualListOptions`); the cap is a row of the list's height counted after the
// last, so paging is the caller's from the offset it keeps.
// (D1324, docs/ux/components/VirtualList, sticky section header) With `headers`,
// a copy of the section header over the top row stands pinned at the viewport's
// top on `surface-container` (keyed `key ^ fnv1a64("pinned")`, out of the tree),
// pushed up by the next header as it arrives; none while the header itself is
// at the top.
fn virtual_list_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: RowSource, options: VirtualListOptions) -> (widget.Node, err) {
    let extent = row_height(t, options.lines)
    let total = source.count(source.ctx)
    var capped = 0usize
    if options.cap != .None { capped = 1usize }
    let places = total + capped
    // (D1315) Anchored, the offset counts up from the end.
    var offset = options.offset
    var change = options.change
    if options.anchored {
        var end = f32(places) * extent - options.height
        if end < 0.0 { end = 0.0 }
        offset = end - options.offset
        if offset < 0.0 { offset = 0.0 }
        let (anchors, anchors_error) = mem.alloc[AnchorChange](a, 1usize)
        if anchors_error != ok { ret (zero, TooLarge) }
        anchors[0usize] = AnchorChange { end: end, change: options.change }
        change = widget.Change[f32] { ctx: mem.cast[*void](&anchors[0usize]), invoke: anchor_change_fire }
    }
    let (first, count) = virtual_range(offset, options.height, places, extent)
    let (items, items_error) = mem.alloc[RowItem](a, count)
    if items_error != ok { ret (zero, TooLarge) }
    let (rows, rows_error) = mem.alloc[widget.Node](a, count)
    if rows_error != ok { ret (zero, TooLarge) }
    let (retries, retries_error) = mem.alloc[widget.Submit](a, 1usize)
    if retries_error != ok { ret (zero, TooLarge) }
    retries[0usize] = options.retry
    var i = 0usize
    while i < count {
        let index = first + i
        if index >= total {
            let (cap_node, cap_error) = end_cap_row(a, key, t, options.cap, options.cap_text, &retries[0usize], options.width, extent)
            if cap_error != ok { ret (zero, cap_error) }
            rows[i] = cap_node
            i += 1usize
            continue
        }
        let row_key = source.key(source.ctx, index)
        let lined = options.dividers && index + 1usize < total
        let row_extent = extent - control.if_else(lined, t.tokens.sizes.divider, 0.0)
        if options.has_pending && index >= options.pending_from {
            let (held, held_error) = placeholder_row(a, row_key, t, options.width, row_extent)
            if held_error != ok { ret (zero, held_error) }
            rows[i] = held
            i += 1usize
            continue
        }
        items[i] = source.item(source.ctx, index)
        let (made, made_error) = row_sized(a, row_key, t, &items[i], index, total, options.width, row_extent)
        if made_error != ok { ret (zero, made_error) }
        rows[i] = made
        i += 1usize
    }
    var page = usize(options.height / extent)
    if page > 1usize { page -= 1usize } else { page = 1usize }
    var roved = count
    if first >= total {
        roved = 0usize
    } else if first + count > total {
        roved = total - first
    }
    let rove_error = virtual_roving(a, t, rows[0usize..roved], KeySource { ctx: source.ctx, key: source.key }, first, total, page, offset, options.height, extent, change, 0u64)
    if rove_error != ok { ret (zero, rove_error) }
    i = 0usize
    while i < count {
        if options.dividers && first + i + 1usize < total {
            let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
            if pair_error != ok { ret (zero, TooLarge) }
            pair[0usize] = rows[i]
            var line = control.divider_options()
            line.start = options.inset
            let (drawn, drawn_error) = control.divider_of(a, 0u64, t, line)
            if drawn_error != ok { ret (zero, drawn_error) }
            pair[1usize] = drawn
            rows[i] = widget.flex(row_derived(source.key(source.ctx, first + i), "row-rule"), ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), pair[0usize..2usize])
        }
        i += 1usize
    }
    var view_style = control.sized_style(options.width, options.height)
    view_style.overflow = .Clip
    view_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    // (D1400) On touch its thumb fades after 1.5 s idle (an overlay scrollbar).
    body[0usize] = widget.scroll(key, widget.Scroll { axis: .Vertical, offset: offset, overscroll: .Clamp, momentum: true, scrollbar: true, thumb: control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.5), change: change, virtual_first: first, virtual_count: places, virtual_extent: extent, fades: density_of(t) == 2usize, virtual_extras: zero }, view_style, rows[0usize..count])
    // (D1324) The pinned section header.
    let (shown_body, shown_body_error) = pinned_header(a, key, t, source, options, total, offset, extent, body[0usize])
    if shown_body_error != ok { ret (zero, shown_body_error) }
    body[0usize] = shown_body
    var sem: widget.Semantics = zero
    sem.role = 10u8
    sem.label = label
    sem.row_count = u32(total)
    ret (widget.semantics(0u64, sem, style.defaults(), body[0usize..1usize]), ok)
}

// (D1324) `view` with the section header over its top row pinned above it.
fn pinned_header(a: *mem.Arena, key: widget.Key, t: *const control.Theme, source: RowSource, options: VirtualListOptions, total: usize, offset: f32, extent: f32, view: widget.Node) -> (widget.Node, err) {
    if options.headers.len == 0usize || total == 0usize || !(extent > 0.0) { ret (view, ok) }
    var top_row = usize(offset / extent)
    if top_row >= total { top_row = total - 1usize }
    var found = false
    var current = 0usize
    var h = 0usize
    while h < options.headers.len && options.headers[h] <= top_row {
        current = h
        found = true
        h += 1usize
    }
    if !found { ret (view, ok) }
    let header_index = options.headers[current]
    // At rest on its own row, the header needs no copy.
    if !(offset - f32(header_index) * extent > 0.0) { ret (view, ok) }
    var pinned_y: f32 = 0.0
    if current + 1usize < options.headers.len {
        let next_at = f32(options.headers[current + 1usize]) * extent - offset
        if next_at < extent { pinned_y = next_at - extent }
    }
    let (items, items_error) = mem.alloc[RowItem](a, 1usize)
    if items_error != ok { ret (zero, TooLarge) }
    items[0usize] = source.item(source.ctx, header_index)
    let (copy, copy_error) = row_sized(a, key ^ hash.fnv1a64("pinned-row"), t, &items[0usize], header_index, total, options.width, extent)
    if copy_error != ok { ret (zero, copy_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[4usize] = copy
    var quiet: widget.Semantics = zero
    quiet.hidden = true
    parts[3usize] = widget.semantics(0u64, quiet, style.defaults(), parts[4usize..5usize])
    var pinned_style = control.sized_style(options.width, extent)
    pinned_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainer) }
    parts[2usize] = widget.box(key ^ hash.fnv1a64("pinned"), pinned_style, parts[3usize..4usize])
    parts[1usize] = widget.positioned(0u64, 0.0, pinned_y, style.defaults(), parts[2usize..3usize])
    parts[0usize] = view
    var framed = control.sized_style(options.width, options.height)
    framed.overflow = .Clip
    ret (widget.stack(0u64, framed, parts[0usize..2usize]), ok)
}

// A tile of a grid (D979, docs/ux/components/GridView): its name and meta, its
// media (or none, for the placeholder), whether it is selected or disabled, and
// its action.
// (D1237) With `has_icon` the tile is an icon tile of `icon`.
type Tile = struct { name: str, meta: str, media: widget.Node, has_media: bool, selected: bool, disabled: bool, action: widget.Submit, icon: control.GlyphKind, has_icon: bool }

fn tile_of_name(name: str) -> Tile {
    var out: Tile = zero
    out.name = name
    ret out
}

// v2 (D979, docs/ux/components/GridView, VirtualGrid): a tile `side` wide
// (keyed `key`). A media tile is `surface-container-low` with `radius-md`: its
// 4:3 media edge to edge at the top, then its `title-small` `on-surface` name
// and `body-small` `on-surface-variant` meta 8 below the media and 12 in. A
// photo tile is its 1:1 media alone with `radius-sm`. Media is
// `surface-container-highest` with a 36 picture glyph in `on-surface-variant`
// when there is none. Selected, the tile is `secondary-container`, its content
// `on-secondary-container`, the media inset 8 with `radius-xs`, and the check
// filled: a 24 `primary` circle with an `on-primary` tick, 12 from the corner;
// while selecting, an unselected tile shows the check as a 2px
// `on-surface-variant` ring 8 from the corner. The `on-surface` state layer lies
// on the tile. Disabled, content at 38% and media at 38% opacity, out of the Tab
// order. A cell in the tree named by the name, described by the meta.
// (D1316) The state layer lies over the media, and the check's tick strokes 2.5.
// (D1384) With a `TileDrag` it drags, lifts, and takes drops as a folder.
// (D1237) An icon tile (`has_icon`)
// is a 64 icon area and a centred name with no container until hovered.
fn tile_node(a: *mem.Arena, key: widget.Key, t: *const control.Theme, item: *const Tile, row_index: usize, column_index: usize, side: f32, photo: bool, selecting: bool, drag: *const TileDrag) -> (widget.Node, err) {
    let enabled = !item.disabled
    let state = control.control_state(t, key, enabled, item.selected)
    let surface_ink = style.color(t.tokens, .OnSurface)
    var ink = surface_ink
    var muted = style.color(t.tokens, .OnSurfaceVariant)
    var base = style.color(t.tokens, .SurfaceContainerLow)
    if photo { base = control.with_alpha(surface_ink, 0.0) }
    // (D1237, docs/ux/components/GridView, icon tile) No container until hovered.
    let iconic = item.has_icon && !photo
    if iconic && !state.hovered { base = control.with_alpha(surface_ink, 0.0) }
    if item.selected {
        base = style.color(t.tokens, .SecondaryContainer)
        ink = style.color(t.tokens, .OnSecondaryContainer)
        muted = ink
    }
    if !enabled {
        ink = control.with_alpha(surface_ink, t.tokens.states.disabled_content)
        muted = ink
    }
    let layer_share = control.state_opacity(t, state)
    let fill = style.layer(base, ink, layer_share)
    var tile_radius = t.tokens.radii.md
    if photo { tile_radius = t.tokens.radii.sm }
    var inset: f32 = 0.0
    if item.selected { inset = 8.0 }
    var media_width = control.max_zero(side - 2.0 * inset)
    var media_height = media_width * 0.75
    if photo { media_height = media_width }
    if iconic {
        media_width = 64.0
        media_height = 64.0
        inset = 8.0
    }
    var media_style = control.sized_style(media_width, media_height)
    media_style.overflow = .Clip
    if item.selected { media_style.radius = t.tokens.radii.xs } else if photo { media_style.radius = tile_radius }
    media_style.margin = style.EdgeLengths { left: style.Length { Px: inset }, top: style.Length { Px: inset }, right: style.Length { Px: inset }, bottom: style.Length { Px: 0.0 } }
    if !enabled { media_style.opacity = t.tokens.states.disabled_content }
    let (shown, shown_error) = mem.alloc[widget.Node](a, 1usize)
    if shown_error != ok { ret (zero, TooLarge) }
    if iconic {
        let (glyph, glyph_error) = control.icon_square(a, muted, item.icon, t.tokens.sizes.icon_lg)
        if glyph_error != ok { ret (zero, glyph_error) }
        shown[0usize] = glyph
    } else if item.has_media {
        shown[0usize] = item.media
    } else {
        media_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHighest) }
        let (art, art_error) = control.icon_square(a, style.color(t.tokens, .OnSurfaceVariant), .Picture, 36.0)
        if art_error != ok { ret (zero, art_error) }
        shown[0usize] = art
    }
    let (column_parts, column_error) = mem.alloc[widget.Node](a, 2usize)
    if column_error != ok { ret (zero, TooLarge) }
    column_parts[0usize] = widget.aligned(0u64, .Center, .Center, media_style, shown[0usize..1usize])
    if layer_share > 0.0 && !iconic {
        // (D1316) The state layer lies over the media too, in its shape.
        let (veiled, veiled_error) = mem.alloc[widget.Node](a, 2usize)
        if veiled_error != ok { ret (zero, TooLarge) }
        var bare = media_style
        bare.margin = style.EdgeLengths { left: style.Length { Px: 0.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
        veiled[0usize] = widget.aligned(0u64, .Center, .Center, bare, shown[0usize..1usize])
        var veil = control.sized_style(media_width, media_height)
        veil.radius = media_style.radius
        veil.background = paint.Brush { Solid: control.with_alpha(ink, layer_share) }
        veiled[1usize] = widget.box(0u64, veil, zero)
        var held_media = style.defaults()
        held_media.margin = media_style.margin
        column_parts[0usize] = widget.stack(0u64, held_media, veiled[0usize..2usize])
    }
    var c = 1usize
    if !photo {
        let (words, words_error) = mem.alloc[widget.Node](a, 2usize)
        if words_error != ok { ret (zero, TooLarge) }
        var caption = control.text_options()
        caption.wrap = .None
        caption.max_lines = 1u32
        caption.ellipsis = "…"
        caption.role = .TitleSmall
        if iconic {
            caption.role = .BodyMedium
            caption.align = .Center
        }
        let (named, named_error) = control.colored_text(a, 0u64, item.name, t, caption, ink)
        if named_error != ok { ret (zero, named_error) }
        words[0usize] = named
        var w = 1usize
        if item.meta.len > 0usize && !iconic {
            caption.role = .BodySmall
            let (meta_node, meta_error) = control.colored_text(a, 0u64, item.meta, t, caption, muted)
            if meta_error != ok { ret (zero, meta_error) }
            words[1usize] = meta_node
            w = 2usize
        }
        var caption_style = style.defaults()
        caption_style.padding = style.EdgeLengths { left: style.Length { Px: 12.0 }, top: style.Length { Px: 8.0 }, right: style.Length { Px: 12.0 }, bottom: style.Length { Px: 12.0 } }
        var caption_cross: ui_layout.CrossAlign = .Start
        if iconic {
            caption_cross = .Center
            caption_style.width = style.Length { Px: side }
            caption_style.padding = style.EdgeLengths { left: style.Length { Px: 8.0 }, top: style.Length { Px: 4.0 }, right: style.Length { Px: 8.0 }, bottom: style.Length { Px: 8.0 } }
        }
        column_parts[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: caption_cross, gap: 0.0 }, caption_style, words[0usize..w])
        c = 2usize
    }
    let (stacked, stacked_error) = mem.alloc[widget.Node](a, 3usize)
    if stacked_error != ok { ret (zero, TooLarge) }
    var column_cross: ui_layout.CrossAlign = .Start
    var column_style = style.defaults()
    if iconic {
        column_cross = .Center
        column_style.width = style.Length { Px: side }
    }
    stacked[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: column_cross, gap: 0.0 }, column_style, column_parts[0usize..c])
    var s_count = 1usize
    if item.selected || selecting {
        var mark = control.sized_style(24.0, 24.0)
        mark.radius = 12.0
        var corner: f32 = 8.0
        let (tick, tick_error) = mem.alloc[widget.Node](a, 1usize)
        if tick_error != ok { ret (zero, TooLarge) }
        var ticks = 0usize
        if item.selected {
            corner = 12.0
            mark.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
            let (drawn, drawn_error) = control.stroked_glyph(a, style.color(t.tokens, .OnPrimary), .Check, 16.0, 2.5)
            if drawn_error != ok { ret (zero, drawn_error) }
            tick[0usize] = drawn
            ticks = 1usize
        } else {
            mark.border = style.Border { width: 2.0, color: style.color(t.tokens, .OnSurfaceVariant) }
        }
        let (centred, centred_error) = mem.alloc[widget.Node](a, 1usize)
        if centred_error != ok { ret (zero, TooLarge) }
        centred[0usize] = widget.aligned(0u64, .Center, .Center, mark, tick[0usize..ticks])
        stacked[1usize] = widget.positioned(0u64, corner, corner, style.defaults(), centred[0usize..1usize])
        s_count = 2usize
    }
    // (D1384) A folder under a drag: the 2px `primary` inset outline over the
    // tile's content, media included.
    if mem.address_of(drag) != 0usize && drag.over && s_count < 3usize {
        var drop_ring = style.defaults()
        drop_ring.width = style.Length { Percent: 100.0 }
        drop_ring.height = style.Length { Percent: 100.0 }
        drop_ring.radius = tile_radius
        drop_ring.border = style.Border { width: 2.0, color: style.color(t.tokens, .Primary) }
        stacked[s_count] = widget.box(0u64, drop_ring, zero)
        s_count += 1usize
    }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = widget.stack(0u64, style.defaults(), stacked[0usize..s_count])
    var tile_style = style.defaults()
    tile_style.width = style.Length { Px: side }
    tile_style.radius = tile_radius
    tile_style.overflow = .Clip
    tile_style.background = paint.Brush { Solid: fill }
    if photo { tile_style.height = style.Length { Px: side } }
    let (region, region_error) = mem.alloc[widget.Node](a, 1usize)
    if region_error != ok { ret (zero, TooLarge) }
    control.focus_look(t)
    var tile_gesture = widget.GestureAction { ctx: ctx_of(&item.action), invoke: control.press_tap }
    var tile_gestures = 1u8 | 4u8
    if mem.address_of(drag) != 0usize && enabled {
        // (D1384, docs/ux/components/GridView, drag and drop) Lifted while dragged
        // (elevation 4 under the dragged layer); a folder under a drag takes the
        // drop look, a 2px `primary` inset outline.
        tile_gesture = widget.GestureAction { ctx: mem.cast[*void](drag), invoke: tile_drag_gesture }
        tile_gestures = tile_gestures | widget.GESTURE_DRAG
        if drag.folder { tile_gestures = tile_gestures | widget.GESTURE_DROP }
        if drag.lifted {
            tile_style.background = paint.Brush { Solid: style.layer(style.color(t.tokens, .SurfaceContainerHigh), ink, t.tokens.states.dragged) }
            tile_style.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 4.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[4usize]) }
        }
    }
    region[0usize] = widget.region(key, widget.Region { gesture: tile_gesture, gestures: tile_gestures, enabled: enabled, focusable: enabled }, tile_style, held[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 14u8
    sem.label = item.name
    sem.hint = item.meta
    sem.row = u32(row_index + 1usize)
    sem.column = u32(column_index + 1usize)
    if enabled {
        sem.actions = accessibility.ACTION_PRESS
        sem.on_action = widget.Change[u32] { ctx: ctx_of(&item.action), invoke: submit_semantic_action }
    }
    if item.selected { sem.states = accessibility.STATE_SELECTED }
    if !enabled { sem.states = sem.states | accessibility.STATE_DISABLED }
    ret (widget.semantics(0u64, sem, style.defaults(), region[0usize..1usize]), ok)
}

// A grid's form (D979): the least tile width (0: 144 with a pointer, 160 on
// touch), whether it is selecting (every tile shows its check), and the width.
// (D1245) `select`, when set, makes the grid multi-select as a list is (D1240).
// (D1247) With no tiles, `loading` skeleton tiles or the empty state (`empty_title`).
// (D1384) `move`, when set, lets tiles be dragged onto the tiles `folders`
// marks (one flag a tile).
type GridOptions = struct { min_width: f32, selecting: bool, width: f32, select: widget.Change[ListSelect], loading: usize, empty_title: str, empty_message: str, move: widget.Change[GridMove], folders: []const bool }

// (D1384) A tile dropped on a folder tile: the dragged tile's index and the folder's.
type GridMove = struct { from: usize, into: usize }

// (D1401) A grid's reflow, kept on it: the column count it last had, the count
// before a change and when the change began.
type ReflowCell = struct { set: bool, columns: usize, from: usize, since: i64 }

// (D1401) The column count the tiles are moving from and the share of the move
// still to come (0 when settled), asking for frames while it runs.
fn reflow_share(t: *const control.Theme, key: widget.Key, columns: usize) -> (usize, f32) {
    let (from, left) = reflow_share_over(t, key, columns, t.tokens.durations.medium1)
    ret (from, left)
}

// (D1448) `reflow_share` over `millis`.
fn reflow_share_over(t: *const control.Theme, key: widget.Key, columns: usize, millis: u32) -> (usize, f32) {
    if mem.address_of(t.runtime) == 0usize || t.tokens.motion.reduced { ret (columns, 0.0) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (columns, 0.0) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (columns, 0.0) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: ReflowCell = zero
    let (reflow, _, cell_error) = widget.state[ReflowCell](&build, key ^ hash.fnv1a64("grid-reflow"), fresh)
    if cell_error != ok { ret (columns, 0.0) }
    let now = widget.frame_time(t.runtime).nanos
    if !reflow.set {
        reflow.set = true
        reflow.columns = columns
        reflow.from = columns
        ret (columns, 0.0)
    }
    if reflow.columns != columns {
        reflow.from = reflow.columns
        reflow.columns = columns
        reflow.since = now
    }
    if reflow.from == columns { ret (columns, 0.0) }
    let span = i64(millis) * 1000000i64
    var gone: f32 = 1.0
    if span > 0i64 && now >= reflow.since { gone = f32(now - reflow.since) / f32(span) }
    if gone >= 1.0 {
        reflow.from = columns
        ret (columns, 0.0)
    }
    widget.request_animation_frame(t.runtime)
    ret (reflow.from, 1.0 - animation.ease(.EaseInOut, gone))
}

// (D1385) A rubber band in progress, kept on its region: whether it is drawn,
// and its corners in window points.
type BandCell = struct { active: bool, from: geometry.Point, to: geometry.Point }
type GridBand = struct { cell: *BandCell, has_cell: bool, runtime: *widget.Runtime, keys: []const widget.Key, select: widget.Change[ListSelect] }

fn band_state(t: *const control.Theme, key: widget.Key) -> (*BandCell, bool) {
    var none: *BandCell = zero
    if mem.address_of(t.runtime) == 0usize { ret (none, false) }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (none, false) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (none, false) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: BandCell = zero
    let (kept, _, kept_error) = widget.state[BandCell](&build, key, fresh)
    if kept_error != ok { ret (none, false) }
    ret (kept, true)
}

fn grid_band_gesture(ctx: *void, g: widget.Gesture) -> err {
    let b = mem.cast[*GridBand](ctx)
    if !b.has_cell { ret ok }
    switch g {
    case .DragStart as began:
        // (D1512, docs/ux/components/GridView, selection) The band starts on the
        // empty area only: a drag from a tile is the tile's.
        var on_tile = false
        var k = 0usize
        while k < b.keys.len && !on_tile {
            let (start_box, has_start_box) = widget.bounds_for_key(b.runtime, b.keys[k])
            if has_start_box && geometry.contains(start_box, began) { on_tile = true }
            k += 1usize
        }
        b.cell.active = !on_tile
        b.cell.from = began
        b.cell.to = began
        ret ok
    case .DragMove as moved:
        if b.cell.active { b.cell.to = moved.position }
        ret ok
    case .DragEnd as ended:
        if !b.cell.active { ret ok }
        b.cell.active = false
        let left = widget.min_f(b.cell.from.x, b.cell.to.x)
        let right = widget.max_f(b.cell.from.x, b.cell.to.x)
        let top = widget.min_f(b.cell.from.y, b.cell.to.y)
        let bottom = widget.max_f(b.cell.from.y, b.cell.to.y)
        let cleared = widget.fire_change[ListSelect](b.select, ListSelect { kind: .Clear, index: 0usize })
        if cleared != ok { ret cleared }
        var i = 0usize
        while i < b.keys.len {
            let (tile_box, has_tile_box) = widget.bounds_for_key(b.runtime, b.keys[i])
            if has_tile_box && tile_box.x < right && tile_box.x + tile_box.width > left && tile_box.y < bottom && tile_box.y + tile_box.height > top {
                let picked = widget.fire_change[ListSelect](b.select, ListSelect { kind: .Toggle, index: i })
                if picked != ok { ret picked }
            }
            i += 1usize
        }
        ret ok
    default:
        ret ok
    }
}

// (D1384) A grid drag's payload: this tag plus the tile's index plus one.
fn grid_payload_tag() -> u64 {
    ret 17592186044416u64
}

// (D1384) A tile's part in a drag: its index, whether it is a folder, whether it
// is the dragged one or the folder under the pointer, and whom a drop tells.
type TileDrag = struct { runtime: *widget.Runtime, index: usize, count: usize, folder: bool, lifted: bool, over: bool, action: widget.Submit, move: widget.Change[GridMove] }

fn tile_drag_gesture(ctx: *void, g: widget.Gesture) -> err {
    let d = mem.cast[*TileDrag](ctx)
    switch g {
    case .Tap as at:
        ret widget.fire_submit(d.action)
    case .DragStart as began:
        ret widget.begin_drag(d.runtime, grid_payload_tag() + u64(d.index) + 1u64)
    case .Drop as dropped:
        if dropped.payload <= grid_payload_tag() || dropped.payload > grid_payload_tag() + u64(d.count) { ret ok }
        let from = usize(dropped.payload - grid_payload_tag() - 1u64)
        if from == d.index { ret ok }
        ret widget.fire_change[GridMove](d.move, GridMove { from: from, into: d.index })
    default:
        ret ok
    }
}

fn grid_options() -> GridOptions {
    var out: GridOptions = zero
    ret out
}

// v2 (D979, docs/ux/components/GridView): media tiles (`tile_node`, keyed by
// `keys`) in `floor((width + 8) / (min + 8))` equal columns 8 apart both ways,
// stretched to fill the width; arrows move the focus in two dimensions (Down
// clamps into a short last row), Home and End to the row ends, and Ctrl+Home and
// Ctrl+End to the set ends. A grid named `label` with its counts.
// (D1235) Page Up and Page Down move a window's height of tile rows in the column.
// (D1245) With `options.select` the grid is multi-select (`selection_scopes`, a
// grid's column count across); the caller keeps the set and its app bar.
// (D1247) With no tiles, `loading` skeleton tiles or the empty state.
// (D1385) A pointer drag rubber-bands a selection.
// (D1401) A change of column count moves the tiles to their new places.
// (D1512) The band starts on the empty area only.
// ponytail: the
// caller keeps the page margins.
fn grid_view_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, tiles: []const Tile, keys: []const widget.Key, options: GridOptions) -> (widget.Node, err) {
    if keys.len != tiles.len { ret (zero, TooLarge) }
    var least = options.min_width
    if !(least > 0.0) { least = control.if_else(density_of(t) == 2usize, 160.0, 144.0) }
    let columns = columns_across(options.width, least, 8.0)
    let side = (options.width - 8.0 * f32(columns - 1usize)) / f32(columns)
    // (D1247) With no tiles: skeleton tiles, a `radius-md` square over a caption
    // bar 60% wide, in a busy group named "Loading"; or the compact empty state
    // centred in the width.
    if tiles.len == 0usize && (options.loading > 0usize || options.empty_title.len > 0usize) {
        if options.loading == 0usize {
            var empty = control.empty_options()
            empty.compact = true
            empty.width = options.width
            let (said, said_error) = control.empty_state_of(a, key + 1u64, t, options.empty_title, options.empty_message, empty)
            ret (said, said_error)
        }
        let (sweep, sweep_error) = control.placeholder_sweep(a, t, 0.0, options.width, 0.4)
        if sweep_error != ok { ret (zero, sweep_error) }
        var square = control.skeleton_options()
        square.radius = t.tokens.radii.md
        square.sweep = sweep
        var caption_bar = control.skeleton_options()
        caption_bar.shape = .Line
        caption_bar.sweep = sweep
        let (bones, bones_error) = mem.alloc[widget.Node](a, 3usize * options.loading)
        if bones_error != ok { ret (zero, TooLarge) }
        var b = 0usize
        while b < options.loading {
            let (media, media_error) = control.skeleton_of(a, 0u64, t, side, side, square)
            let (words, words_error) = control.skeleton_of(a, 0u64, t, side * 0.6, 12.0, caption_bar)
            if media_error != ok || words_error != ok { ret (zero, TooLarge) }
            bones[options.loading + 2usize * b] = media
            bones[options.loading + 2usize * b + 1usize] = words
            bones[b] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 8.0 }, control.sized_style(side, side + 20.0), bones[options.loading + 2usize * b..options.loading + 2usize * b + 2usize])
            b += 1usize
        }
        var bone_flow = style.defaults()
        bone_flow.width = style.Length { Px: options.width }
        let flowed = widget.wrap(0u64, ui_layout.Wrap { axis: .Horizontal, main_gap: 8.0, cross_gap: 8.0 }, bone_flow, bones[0usize..options.loading])
        let (loading_node, loading_error) = control.placeholder_region(a, key + 1u64, t, "Loading", sweep, flowed)
        ret (loading_node, loading_error)
    }
    let (cells, cells_error) = mem.alloc[widget.Node](a, tiles.len)
    if cells_error != ok { ret (zero, TooLarge) }
    // (D1245) A multi-select grid: in selection mode (any tile selected) every tile
    // shows its check; Ctrl-click toggles and Shift-click extends, on touch a hold
    // toggles and in the mode a tap does too.
    let multi = widget.change_set[ListSelect](options.select.invoke) && mem.address_of(t.runtime) != 0usize
    var any_selected = false
    var c = 0usize
    while c < tiles.len {
        if tiles[c].selected { any_selected = true }
        c += 1usize
    }
    let touch = density_of(t) == 2usize
    let in_mode = multi && any_selected
    let (shown, shown_error) = mem.alloc[Tile](a, tiles.len)
    if shown_error != ok { ret (zero, TooLarge) }
    let (clicks, clicks_error) = mem.alloc[ListClick](a, tiles.len)
    if clicks_error != ok { ret (zero, TooLarge) }
    let (holds, holds_error) = mem.alloc[ListPick](a, tiles.len)
    if holds_error != ok { ret (zero, TooLarge) }
    let (hold_fires, hold_fires_error) = mem.alloc[widget.Submit](a, tiles.len)
    if hold_fires_error != ok { ret (zero, TooLarge) }
    // (D1384) Moving: which tile a drag carries.
    let moving = widget.change_set[GridMove](options.move.invoke) && mem.address_of(t.runtime) != 0usize
    let (drags, drags_error) = mem.alloc[TileDrag](a, tiles.len)
    if drags_error != ok { ret (zero, TooLarge) }
    var lifted_tile = tiles.len
    if moving {
        let (payload, has_payload) = widget.dragging(t.runtime)
        if has_payload && payload > grid_payload_tag() && payload <= grid_payload_tag() + u64(tiles.len) { lifted_tile = usize(payload - grid_payload_tag() - 1u64) }
    }
    var i = 0usize
    while i < tiles.len {
        shown[i] = tiles[i]
        if multi {
            clicks[i] = ListClick { runtime: t.runtime, select: options.select, index: i, action: tiles[i].action, toggles: in_mode && touch }
            shown[i].action = widget.Submit { ctx: ctx_of(&clicks[i]), invoke: list_click_fire }
        }
        var tile_drag: *const TileDrag = zero
        if moving {
            let folder = i < options.folders.len && options.folders[i]
            var over = false
            if folder && lifted_tile < tiles.len && lifted_tile != i {
                let (tile_box, has_tile_box) = widget.bounds_for_key(t.runtime, keys[i])
                let at = widget.pointer_position(t.runtime)
                over = has_tile_box && at.x >= tile_box.x && at.x < tile_box.x + tile_box.width && at.y >= tile_box.y && at.y < tile_box.y + tile_box.height
            }
            drags[i] = TileDrag { runtime: t.runtime, index: i, count: tiles.len, folder: folder, lifted: lifted_tile == i, over: over, action: shown[i].action, move: options.move }
            tile_drag = &drags[i]
        }
        let (made, made_error) = tile_node(a, keys[i], t, &shown[i], i / columns, i % columns, side, false, options.selecting || in_mode, tile_drag)
        if made_error != ok { ret (zero, made_error) }
        cells[i] = made
        if multi && touch && !tiles[i].disabled {
            holds[i] = ListPick { runtime: t.runtime, select: options.select, kind: .Toggle, index: i, focus: 0u64, has_focus: false }
            hold_fires[i] = widget.Submit { ctx: ctx_of(&holds[i]), invoke: list_pick_fire }
            let hold_error = widget.long_press(t.runtime, keys[i], &hold_fires[i])
            if hold_error != ok { ret (zero, hold_error) }
        }
        i += 1usize
    }
    // (D1235) A page is the window's height in tile rows, from the first tile's
    // laid-out height and the 8 between rows; before the first layout, the grid.
    var page_rows = 0usize
    if tiles.len > 0usize && mem.address_of(t.runtime) != 0usize {
        let (first_tile, has_first_tile) = keyed_bounds_of(t.runtime, keys[0usize])
        let window = widget.surface_size(t.runtime)
        if has_first_tile && first_tile.height > 0.0 && window.height > first_tile.height + 8.0 { page_rows = usize(window.height / (first_tile.height + 8.0)) }
        if page_rows == 0usize { page_rows = (tiles.len + columns - 1usize) / columns }
    }
    let rove_error = roving(a, t, cells, keys, columns, page_rows)
    if rove_error != ok { ret (zero, rove_error) }
    if multi {
        let scoped_error = selection_scopes(a, t, cells, keys, options.select, columns)
        if scoped_error != ok { ret (zero, scoped_error) }
    }
    var flow_style = style.defaults()
    flow_style.width = style.Length { Px: options.width }
    // (D1401, docs/ux/components/GridView, reflow) When the column count changes,
    // each tile starts where it stood in the old grid and eases to its new place
    // over `duration-medium-1` (standard curve, paint only); reduced motion snaps.
    // Every tile always stands in its transform, so the tree keeps its shape.
    var tile_high = side
    if tiles.len > 0usize && mem.address_of(t.runtime) != 0usize {
        let (first_tile, has_first_tile) = keyed_bounds_of(t.runtime, keys[0usize])
        if has_first_tile && first_tile.height > 0.0 { tile_high = first_tile.height }
    }
    let (old_columns, reflow_left) = reflow_share(t, key, columns)
    let (moved_cells, moved_cells_error) = mem.alloc[widget.Node](a, tiles.len)
    if moved_cells_error != ok { ret (zero, TooLarge) }
    var r = 0usize
    while r < tiles.len {
        var shift: geometry.Point = zero
        if reflow_left > 0.0 && old_columns > 0usize {
            shift = geometry.Point { x: (f32(r % old_columns) - f32(r % columns)) * (side + 8.0) * reflow_left, y: (f32(r / old_columns) - f32(r / columns)) * (tile_high + 8.0) * reflow_left }
        }
        moved_cells[r] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: shift }, style.defaults(), cells[r..r + 1usize])
        r += 1usize
    }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = widget.wrap(key, ui_layout.Wrap { axis: .Horizontal, main_gap: 8.0, cross_gap: 8.0 }, flow_style, moved_cells[0usize..tiles.len])
    // (D1385, docs/ux/components/GridView, selection) With a pointer, a drag on a
    // multi-select grid draws a band (`primary` at 12% inside a 1px `primary`
    // edge) and on release selects the tiles it touches: `Clear`, then a
    // `Toggle` for each. The band's region is keyed `key ^ fnv1a64("grid-band")`.
    if multi && !touch {
        let band_key = key ^ hash.fnv1a64("grid-band")
        let (band_cell, has_band_cell) = band_state(t, band_key)
        let (banding, banding_error) = mem.alloc[GridBand](a, 1usize)
        let (band_layers, band_layers_error) = mem.alloc[widget.Node](a, 3usize)
        if banding_error != ok || band_layers_error != ok { ret (zero, TooLarge) }
        banding[0usize] = GridBand { cell: band_cell, has_cell: has_band_cell, runtime: t.runtime, keys: keys, select: options.select }
        band_layers[0usize] = body[0usize]
        var band_count = 1usize
        if has_band_cell && band_cell.active {
            let (region_box, has_region_box) = widget.bounds_for_key(t.runtime, band_key)
            if has_region_box {
                let x0 = widget.min_f(band_cell.from.x, band_cell.to.x) - region_box.x
                let y0 = widget.min_f(band_cell.from.y, band_cell.to.y) - region_box.y
                var band = control.sized_style(widget.max_f(band_cell.from.x, band_cell.to.x) - widget.min_f(band_cell.from.x, band_cell.to.x), widget.max_f(band_cell.from.y, band_cell.to.y) - widget.min_f(band_cell.from.y, band_cell.to.y))
                band.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .Primary), 0.12) }
                band.border = style.Border { width: 1.0, color: style.color(t.tokens, .Primary) }
                band_layers[2usize] = widget.box(0u64, band, zero)
                band_layers[1usize] = widget.positioned(0u64, x0, y0, style.defaults(), band_layers[2usize..3usize])
                band_count = 2usize
            }
        }
        let (banded, banded_error) = mem.alloc[widget.Node](a, 1usize)
        if banded_error != ok { ret (zero, TooLarge) }
        banded[0usize] = widget.stack(0u64, style.defaults(), band_layers[0usize..band_count])
        body[0usize] = widget.region(band_key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&banding[0usize]), invoke: grid_band_gesture }, gestures: widget.GESTURE_DRAG, enabled: true, focusable: false }, style.defaults(), banded[0usize..1usize])
    }
    var sem: widget.Semantics = zero
    sem.role = 30u8
    sem.label = label
    sem.column_count = u32(columns)
    sem.row_count = u32((tiles.len + columns - 1usize) / columns)
    ret (widget.semantics(0u64, sem, style.defaults(), body[0usize..1usize]), ok)
}

// A source of tiles (D979): the count, a tile's stable key and its content.
type TileSource = struct { ctx: *void, count: fn(*void) -> usize, key: fn(*void, usize) -> widget.Key, tile: fn(*void, usize) -> Tile }

// A virtual grid's form (D979): the least tile width (0: 112 with a pointer, 96
// on touch), selecting, the viewport's size, the offset and whom to tell.
// (D1540) `levels` are the tile sizes (least widths, smallest first) that
// `level` picks from, stepped through `zoom`; `near_end` asks for the next page.
type VirtualGridOptions = struct { min_width: f32, selecting: bool, width: f32, height: f32, offset: f32, change: widget.Change[f32], levels: []const f32, level: usize, zoom: widget.Change[usize], near_end: widget.Submit }

// (D1540) The tile count a grid last asked the next page at.
type PageAsk = struct { total: usize }

fn virtual_grid_options() -> VirtualGridOptions {
    var out: VirtualGridOptions = zero
    ret out
}

// v2 (D979, docs/ux/components/VirtualGrid): photo tiles (`tile_node`, 1:1,
// `radius-sm`) in `floor((width - 24 + 4) / (min + 4))` columns 4 apart, 12 in
// at the sides, stretched to fill, in a clipped viewport (keyed `key`) on
// `surface`; the visible rows plus one viewport above and below built, each tile
// keyed by the source; the
// runtime's rounded thumb in `on-surface-variant` at 50%; arrows, Page Up,
// Page Down, Home and End move by stable source key and request the minimum
// revealing offset. A grid named `label` with its counts.
// (D1540, docs/ux/components/VirtualGrid) 12 above the first row; with `levels`,
// Ctrl+plus and Ctrl+minus (either key row's) report the next larger or smaller
// level through `zoom`; a build window that reaches the last row fires
// `near_end` once for each count of tiles. A tile with no media is the
// placeholder (`tile_node`).
// ponytail: rows are keyed by position, not by the tiles they hold; no sticky
// section headers, scrub label, pinch or Ctrl+wheel zoom (the host's plus and
// minus keys are not mapped on Linux).
fn virtual_grid_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: TileSource, options: VirtualGridOptions) -> (widget.Node, err) {
    var least = options.min_width
    if options.level < options.levels.len { least = options.levels[options.level] }
    if !(least > 0.0) { least = control.if_else(density_of(t) == 2usize, 96.0, 112.0) }
    let total = source.count(source.ctx)
    let usable = control.max_zero(options.width - 24.0)
    let columns = columns_across(usable, least, 4.0)
    let side = (usable - 4.0 * f32(columns - 1usize)) / f32(columns)
    let row_total = (total + columns - 1usize) / columns
    let extent = side + 4.0
    let (first, count) = virtual_range(options.offset, options.height, row_total, extent)
    let asked_error = grid_page_ask(t, key, first + count >= row_total, total, options.near_end)
    if asked_error != ok { ret (zero, asked_error) }
    var built_first = first * columns
    var built = count * columns
    if built_first > total { built_first = total }
    if built_first + built > total { built = total - built_first }
    let (tiles, tiles_error) = mem.alloc[Tile](a, built)
    if tiles_error != ok { ret (zero, TooLarge) }
    let (cells, cells_error) = mem.alloc[widget.Node](a, built)
    if cells_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < built {
        let index = built_first + i
        tiles[i] = source.tile(source.ctx, index)
        let tile_key = source.key(source.ctx, index)
        let (made, made_error) = tile_node(a, tile_key, t, &tiles[i], index / columns, index % columns, side, true, options.selecting, zero)
        if made_error != ok { ret (zero, made_error) }
        cells[i] = made
        i += 1usize
    }
    let (moves, moves_error) = mem.alloc[VirtualMove](a, 8usize * built)
    if moves_error != ok { ret (zero, TooLarge) }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 8usize * built)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    let (held, held_error) = mem.alloc[widget.Node](a, built)
    if held_error != ok { ret (zero, TooLarge) }
    var page_rows = usize(options.height / extent)
    if page_rows == 0usize { page_rows = 1usize }
    i = 0usize
    while i < built {
        let index = built_first + i
        let current_row = index / columns
        let column = index % columns
        var left = index
        if left > 0usize { left -= 1usize }
        var right = index
        if right + 1usize < total { right += 1usize }
        var up = index
        if up >= columns { up -= columns }
        var down = index
        if current_row + 1usize < row_total {
            down += columns
            if down >= total { down = total - 1usize }
        }
        var page_up_row = current_row
        if page_up_row > page_rows { page_up_row -= page_rows } else { page_up_row = 0usize }
        var page_down_row = current_row + page_rows
        if page_down_row >= row_total { page_down_row = row_total - 1usize }
        var page_up = page_up_row * columns + column
        if page_up >= total { page_up = total - 1usize }
        var page_down = page_down_row * columns + column
        if page_down >= total { page_down = total - 1usize }
        let base = 8usize * i
        bind_virtual_move(moves, shortcuts, base, t.runtime, source.key(source.ctx, up), up / columns, row_total, options.offset, options.height, extent, 38u32, options.change)
        bind_virtual_move(moves, shortcuts, base + 1usize, t.runtime, source.key(source.ctx, down), down / columns, row_total, options.offset, options.height, extent, 40u32, options.change)
        bind_virtual_move(moves, shortcuts, base + 2usize, t.runtime, source.key(source.ctx, left), left / columns, row_total, options.offset, options.height, extent, 37u32, options.change)
        bind_virtual_move(moves, shortcuts, base + 3usize, t.runtime, source.key(source.ctx, right), right / columns, row_total, options.offset, options.height, extent, 39u32, options.change)
        bind_virtual_move(moves, shortcuts, base + 4usize, t.runtime, source.key(source.ctx, page_up), page_up / columns, row_total, options.offset, options.height, extent, 33u32, options.change)
        bind_virtual_move(moves, shortcuts, base + 5usize, t.runtime, source.key(source.ctx, page_down), page_down / columns, row_total, options.offset, options.height, extent, 34u32, options.change)
        bind_virtual_move(moves, shortcuts, base + 6usize, t.runtime, source.key(source.ctx, 0usize), 0usize, row_total, options.offset, options.height, extent, 36u32, options.change)
        bind_virtual_move(moves, shortcuts, base + 7usize, t.runtime, source.key(source.ctx, total - 1usize), row_total - 1usize, row_total, options.offset, options.height, extent, 35u32, options.change)
        held[i] = cells[i]
        cells[i] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[base..base + 8usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), held[i..i + 1usize])
        i += 1usize
    }
    // (D1448, docs/ux/components/VirtualGrid, motion) A change of width that
    // changes the columns moves each built tile from where it stood to its new
    // place over `duration-medium-2` on `ease-standard` (`reflow_share_over`,
    // kept on the grid); every tile stands in its moving wrapper, and reduced
    // motion moves them at once.
    let (old_columns, reflow_left) = reflow_share_over(t, key, columns, t.tokens.durations.medium2)
    let (moved_cells, moved_cells_error) = mem.alloc[widget.Node](a, built)
    if moved_cells_error != ok { ret (zero, TooLarge) }
    var m = 0usize
    while m < built {
        let index = built_first + m
        var shift: geometry.Point = zero
        if reflow_left > 0.0 && old_columns > 0usize {
            shift = geometry.Point { x: (f32(index % old_columns) - f32(index % columns)) * (side + 4.0) * reflow_left, y: (f32(index / old_columns) - f32(index / columns)) * extent * reflow_left }
        }
        moved_cells[m] = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: shift }, style.defaults(), cells[m..m + 1usize])
        m += 1usize
    }
    let (rows, rows_error) = mem.alloc[widget.Node](a, count)
    if rows_error != ok { ret (zero, TooLarge) }
    var r = 0usize
    var made_rows = 0usize
    while r < count {
        let from = r * columns
        if from >= built { break }
        var to = from + columns
        if to > built { to = built }
        var line = style.defaults()
        line.width = style.Length { Px: options.width }
        line.height = style.Length { Px: extent }
        line.padding = style.EdgeLengths { left: style.Length { Px: 12.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 12.0 }, bottom: style.Length { Px: 0.0 } }
        rows[r] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 4.0 }, line, moved_cells[from..to])
        made_rows += 1usize
        r += 1usize
    }
    var view_style = control.sized_style(options.width, options.height)
    view_style.overflow = .Clip
    view_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    let flat = style.Length { Px: 0.0 }
    view_style.padding = style.EdgeLengths { left: flat, top: style.Length { Px: 12.0 }, right: flat, bottom: flat }
    let (body, body_error) = mem.alloc[widget.Node](a, 2usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = widget.scroll(key, widget.Scroll { axis: .Vertical, offset: options.offset, overscroll: .Clamp, momentum: true, scrollbar: true, thumb: control.with_alpha(style.color(t.tokens, .OnSurfaceVariant), 0.5), change: options.change, virtual_first: first, virtual_count: row_total, virtual_extent: extent, fades: false, virtual_extras: zero }, view_style, rows[0usize..made_rows])
    if options.levels.len > 1usize {
        let (steps, steps_error) = mem.alloc[PairRemove](a, 2usize)
        let (presses, presses_error) = mem.alloc[widget.Submit](a, 2usize)
        let (zooms, zooms_error) = mem.alloc[widget.Shortcut](a, 4usize)
        if steps_error != ok || presses_error != ok || zooms_error != ok { ret (zero, TooLarge) }
        var larger = options.level
        if larger + 1usize < options.levels.len { larger += 1usize }
        var smaller = options.level
        if smaller > 0usize { smaller -= 1usize }
        steps[0usize] = PairRemove { index: larger, remove: options.zoom }
        steps[1usize] = PairRemove { index: smaller, remove: options.zoom }
        presses[0usize] = widget.Submit { ctx: ctx_of(&steps[0usize]), invoke: pair_remove_fire }
        presses[1usize] = widget.Submit { ctx: ctx_of(&steps[1usize]), invoke: pair_remove_fire }
        var ctrl: input.Modifiers = zero
        ctrl.control = true
        zooms[0usize] = widget.Shortcut { key: 187u32, modifiers: ctrl, action: presses[0usize] }
        zooms[1usize] = widget.Shortcut { key: 107u32, modifiers: ctrl, action: presses[0usize] }
        zooms[2usize] = widget.Shortcut { key: 189u32, modifiers: ctrl, action: presses[1usize] }
        zooms[3usize] = widget.Shortcut { key: 109u32, modifiers: ctrl, action: presses[1usize] }
        body[1usize] = body[0usize]
        body[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: zooms[0usize..4usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), body[1usize..2usize])
    }
    var sem: widget.Semantics = zero
    sem.role = 30u8
    sem.label = label
    sem.column_count = u32(columns)
    sem.row_count = u32(row_total)
    ret (widget.semantics(0u64, sem, style.defaults(), body[0usize..1usize]), ok)
}

// (D1540) A grid whose build window reaches its last row asks for the next page,
// once for each count of tiles (kept at the grid's own element).
fn grid_page_ask(t: *const control.Theme, key: widget.Key, at_end: bool, total: usize, near_end: widget.Submit) -> err {
    if !at_end || !widget.submit_set(near_end.invoke) || mem.address_of(t.runtime) == 0usize { ret ok }
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret ok }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret ok }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: PageAsk = zero
    let (asked, _, asked_error) = widget.state[PageAsk](&build, key, fresh)
    if asked_error != ok || asked.total == total + 1usize { ret ok }
    asked.total = total + 1usize
    ret widget.fire_submit(near_end)
}

// --------------------------------------------- v2 paged and gestured collections (D982)

// A glyph button on a given container (D982): a `side` circle of `container`
// (transparent for none), a 1px `outline` ring when `outlined`, its `glyph` in
// `ink` under the ink's state layer; disabled, the glyph `on-surface` at 38%
// and the container `on-surface` at 12%, under no layer.
fn glyph_in(a: *mem.Arena, key: widget.Key, t: *const control.Theme, kind: control.GlyphKind, label: str, action: *const widget.Submit, side: f32, glyph: f32, container: paint.Color, ink: paint.Color, outlined: bool, enabled: bool) -> (widget.Node, err) {
    let state = control.control_state(t, key, enabled, false)
    let surface_ink = style.color(t.tokens, .OnSurface)
    var shown = ink
    var ground = style.layer(container, ink, control.state_opacity(t, state))
    if !enabled {
        shown = control.with_alpha(surface_ink, t.tokens.states.disabled_content)
        ground = container
        if container.alpha > 0.0 { ground = control.with_alpha(surface_ink, t.tokens.states.disabled_container) }
    }
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = ground
    look.foreground = shown
    look.border_width = 0.0
    if outlined {
        look.border_width = 1.0
        look.border = style.color(t.tokens, .Outline)
        if !enabled { look.border = control.with_alpha(surface_ink, t.tokens.states.disabled_container) }
    }
    look.opacity = 1.0
    look.radius = side * 0.5
    look.custom_padding = true
    look.padding = (side - glyph) * 0.5
    look.padding_y = (side - glyph) * 0.5
    look.min_width = side
    look.min_height = side
    let (mark, mark_error) = control.icon_square(a, shown, kind, glyph)
    if mark_error != ok { ret (zero, mark_error) }
    let (node, node_error) = control.pressable_states(a, key, t, 3u8, label, look, enabled, false, 0u32, 0u32, 0u64, action, mark)
    ret (node, node_error)
}

// Whether the pointer or the keyboard is on the element under `key`.
fn engaged(t: *const control.Theme, key: widget.Key) -> bool {
    let state = control.control_state(t, key, true, false)
    ret state.hovered || state.focus_visible
}

// A page view's form (D982): its name, full bleed (square, the indicator
// overlaid) or inset, whether it shows the page indicator, and its size.
type PageViewOptions = struct { label: str, full_bleed: bool, indicator: bool, width: f32, height: f32 }

fn page_view_options() -> PageViewOptions {
    var out: PageViewOptions = zero
    out.indicator = true
    ret out
}

// v2 (D982, docs/ux/components/PageView): the viewport (keyed `key`) `width` by
// `height` on `surface-container-low`, `radius-md` inset (square full bleed),
// clipping a strip of the pages side by side: the drag moves the strip with the
// finger (a third as far past either end) and the release turns past half the
// width. With a pointer, while the viewport or a button is hovered or focused,
// tonal 40 icon buttons (`secondary-container` / `on-secondary-container`, 24
// chevrons) stand 12 in from the reading-direction sides, vertically centred:
// Previous (keyed `key + 1`) and Next (`key + 2`), each gone at its end. Left
// and Right mirror with the theme; Page Up and Page Down step, Home and End go
// to the ends. The page indicator
// (`page_indicator_of`, keyed `key + 3`) stands 12 below, or, full bleed, on its
// media pill 16 above the bottom edge. A group named `label` saying "2 of 4",
// said politely.
// (D1288) A change of page slides the strip there (`page_settle`).
// (D1378) A fling past 1000 px/s turns the page short of half its width.
// (D1379) The settle is `duration-medium-4` on the emphasized curve; reduced
// motion fades the new page in instead.
// (D1485) Under reduced motion the old page fades out beneath the new.
// ponytail: the neighbours are built only while the strip is dragged or
// settling.
// (D1288) A page view's settle, kept across frames: the page shown last frame,
// the strip offset the settle began at, and when; (D1485) the page it left.
type PageSettle = struct { last: usize, from: f32, since: i64, set: bool, prior: usize }

// (D1288) The strip's offset this frame: on a change of page it starts where the
// old page stood (a page per step, mirrored right to left) and eases to 0,
// asking for frames. (D1379) Over `duration-medium-4` on
// `ease-emphasized-decelerate`; under reduced motion no slide, and the new page
// fades in over `duration-short-2` instead -- the second answer, its opacity;
// the third is the page it left (fading out beneath it).
fn page_settle(t: *const control.Theme, key: widget.Key, current: usize, w: f32, rtl: bool) -> (f32, f32, usize) {
    if mem.address_of(t.runtime) == 0usize { ret (0.0, 1.0, current) }
    let reduced = t.tokens.motion.reduced
    let (s, state_error) = widget.state_of(t.runtime)
    if state_error != ok { ret (0.0, 1.0, current) }
    let (id, found) = widget.find_by_key(s, key)
    if found != 1usize { ret (0.0, 1.0, current) }
    var build = widget.BuildContext { runtime: t.runtime, element: id, frame: 0u64 }
    var fresh: PageSettle = zero
    let (settle, _, cell_error) = widget.state[PageSettle](&build, key + 1048576u64, fresh)
    if cell_error != ok { ret (0.0, 1.0, current) }
    let now = widget.frame_time(t.runtime).nanos
    if !settle.set {
        settle.set = true
        settle.last = current
        ret (0.0, 1.0, current)
    }
    if settle.last != current {
        var from = (f32(current) - f32(settle.last)) * w
        if rtl { from = 0.0 - from }
        settle.from = from
        settle.since = now
        settle.prior = settle.last
        settle.last = current
    }
    if settle.from == 0.0 { ret (0.0, 1.0, current) }
    var millis = t.tokens.durations.medium4
    if reduced { millis = t.tokens.durations.short2 }
    let span = i64(millis) * 1000000i64
    var progress: f32 = 1.0
    if span > 0i64 && now >= settle.since { progress = f32(now - settle.since) / f32(span) }
    if progress >= 1.0 {
        settle.from = 0.0
        ret (0.0, 1.0, current)
    }
    widget.request_animation_frame(t.runtime)
    if reduced { ret (0.0, progress, settle.prior) }
    ret (settle.from * (1.0 - animation.ease(.EmphasizedDecelerate, progress)), 1.0, current)
}

fn page_view_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, pages: []const widget.Node, current: usize, turn: widget.Change[usize], options: PageViewOptions) -> (widget.Node, err) {
    if pages.len == 0usize || current >= pages.len { ret (zero, TooLarge) }
    let w = options.width
    let h = options.height
    let (kept, has_cell) = swipe_cell(t, key)
    let rtl = t.tokens.direction == .RightToLeft
    var moved: f32 = 0.0
    if has_cell { moved = kept.moved }
    var logical_moved = moved
    if rtl { logical_moved = 0.0 - logical_moved }
    if logical_moved > 0.0 && current == 0usize { moved = moved / 3.0 }
    if logical_moved < 0.0 && current + 1usize == pages.len { moved = moved / 3.0 }
    // (D1288) After a change of page the strip settles from where it stood.
    var page_shown: f32 = 1.0
    var page_left = current
    if moved == 0.0 {
        let (settled, faded, left_page) = page_settle(t, key, current, w, rtl)
        moved = settled
        page_shown = faded
        page_left = left_page
    }
    let (pagings, pagings_error) = mem.alloc[Paging](a, 1usize)
    if pagings_error != ok { ret (zero, TooLarge) }
    let (page_step, has_page_step) = swipe_settle_cell(t, key)
    pagings[0usize] = Paging { cell: kept, has_cell: has_cell, current: current, count: pages.len, threshold: w * 0.5, turn: turn, settle: true, rtl: rtl, settling: page_step, has_settling: has_page_step, pitch: 0.0 }
    // The strip: the current page and, while dragged, its neighbours.
    let (strip, strip_error) = mem.alloc[widget.Node](a, 4usize)
    if strip_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    // (D1485, docs/ux/components/PageView, reduced motion) The page left fades
    // out beneath the new one as it fades in (a cross-fade, no slide).
    if page_shown < 1.0 && page_left != current && page_left < pages.len {
        let (leaving, leaving_error) = mem.alloc[widget.Node](a, 1usize)
        if leaving_error != ok { ret (zero, TooLarge) }
        leaving[0usize] = pages[page_left]
        var leaving_look = control.sized_style(w, h)
        leaving_look.opacity = 1.0 - page_shown
        strip[n] = widget.positioned(key + 1048577u64, 0.0, 0.0, leaving_look, leaving[0usize..1usize])
        n += 1usize
    }
    var from = current
    if current > 0usize { from = current - 1usize }
    var page = from
    while page < pages.len && page <= current + 1usize {
        if page == current || moved != 0.0 {
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = pages[page]
            var page_x = (f32(page) - f32(current)) * w
            if rtl { page_x = 0.0 - page_x }
            var page_look = control.sized_style(w, h)
            if page == current { page_look.opacity = page_shown }
            strip[n] = widget.positioned(0u64, page_x + moved, 0.0, page_look, held[0usize..1usize])
            n += 1usize
        }
        page += 1usize
    }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = widget.stack(0u64, control.sized_style(w, h), strip[0usize..n])
    var view_style = control.sized_style(w, h)
    view_style.overflow = .Clip
    view_style.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
    if !options.full_bleed { view_style.radius = t.tokens.radii.md }
    control.focus_look(t)
    let (layers, layers_error) = mem.alloc[widget.Node](a, 4usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&pagings[0usize]), invoke: page_drag }, gestures: 2u8 | 4u8, enabled: true, focusable: true }, view_style, body[0usize..1usize])
    var l = 1usize
    // The keys and the buttons turn through the same `Turn`s.
    let (turns, turns_error) = mem.alloc[Turn](a, 4usize)
    if turns_error != ok { ret (zero, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, 4usize)
    if actions_error != ok { ret (zero, TooLarge) }
    var previous = current
    if current > 0usize { previous = current - 1usize }
    var next = current
    if current + 1usize < pages.len { next = current + 1usize }
    turns[0usize] = Turn { index: previous, turn: turn }
    turns[1usize] = Turn { index: next, turn: turn }
    turns[2usize] = Turn { index: 0usize, turn: turn }
    turns[3usize] = Turn { index: pages.len - 1usize, turn: turn }
    var k = 0usize
    while k < 4usize {
        actions[k] = widget.Submit { ctx: ctx_of(&turns[k]), invoke: turn_fire }
        k += 1usize
    }
    let touch = density_of(t) == 2usize
    let shown = !touch && (engaged(t, key) || engaged(t, key + 1u64) || engaged(t, key + 2u64))
    let tonal = style.color(t.tokens, .SecondaryContainer)
    let tonal_ink = style.color(t.tokens, .OnSecondaryContainer)
    var previous_glyph: control.GlyphKind = .ChevronLeft
    var next_glyph: control.GlyphKind = .ChevronRight
    var previous_x: f32 = 12.0
    var next_x = w - 52.0
    if rtl {
        previous_glyph = .ChevronRight
        next_glyph = .ChevronLeft
        previous_x = w - 52.0
        next_x = 12.0
    }
    if shown && current > 0usize {
        let (back, back_error) = glyph_in(a, key + 1u64, t, previous_glyph, "Previous page", &actions[0usize], 40.0, 24.0, tonal, tonal_ink, false, true)
        if back_error != ok { ret (zero, back_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = back
        layers[l] = widget.positioned(0u64, previous_x, (h - 40.0) * 0.5, style.defaults(), held[0usize..1usize])
        l += 1usize
    }
    if shown && current + 1usize < pages.len {
        let (forward, forward_error) = glyph_in(a, key + 2u64, t, next_glyph, "Next page", &actions[1usize], 40.0, 24.0, tonal, tonal_ink, false, true)
        if forward_error != ok { ret (zero, forward_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = forward
        layers[l] = widget.positioned(0u64, next_x, (h - 40.0) * 0.5, style.defaults(), held[0usize..1usize])
        l += 1usize
    }
    var total_h = h
    if options.indicator {
        var dots_options = indicator_options()
        dots_options.on_media = options.full_bleed
        let (dots, dots_error) = page_indicator_of(a, key + 3u64, t, pages.len, current, turn, dots_options)
        if dots_error != ok { ret (zero, dots_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = dots
        let band = control.if_else(touch, 48.0, 32.0)
        var y = h + 12.0
        if options.full_bleed { y = h - 16.0 - band } else { total_h = h + 12.0 + band }
        let (centred, centred_error) = mem.alloc[widget.Node](a, 1usize)
        if centred_error != ok { ret (zero, TooLarge) }
        centred[0usize] = widget.aligned(0u64, .Center, .Center, control.sized_style(w, band), held[0usize..1usize])
        layers[l] = widget.positioned(0u64, 0.0, y, style.defaults(), centred[0usize..1usize])
        l += 1usize
    }
    let (stacked, stacked_error) = mem.alloc[widget.Node](a, 1usize)
    if stacked_error != ok { ret (zero, TooLarge) }
    stacked[0usize] = widget.stack(0u64, control.sized_style(w, total_h), layers[0usize..l])
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 6usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    var previous_key = 37u32
    var next_key = 39u32
    if rtl {
        previous_key = 39u32
        next_key = 37u32
    }
    shortcuts[0usize] = widget.Shortcut { key: previous_key, modifiers: zero, action: actions[0usize] }
    shortcuts[1usize] = widget.Shortcut { key: 33u32, modifiers: zero, action: actions[0usize] }
    shortcuts[2usize] = widget.Shortcut { key: next_key, modifiers: zero, action: actions[1usize] }
    shortcuts[3usize] = widget.Shortcut { key: 34u32, modifiers: zero, action: actions[1usize] }
    shortcuts[4usize] = widget.Shortcut { key: 36u32, modifiers: zero, action: actions[2usize] }
    shortcuts[5usize] = widget.Shortcut { key: 35u32, modifiers: zero, action: actions[3usize] }
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..6usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), stacked[0usize..1usize])
    let (said, said_error) = mem.alloc[u8](a, 48usize)
    if said_error != ok { ret (zero, TooLarge) }
    var m = control.write_i64(said, i64(current + 1usize))
    m += control.copy_text(said[m..48usize], " of ")
    m += control.write_i64(said[m..48usize], i64(pages.len))
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = options.label
    sem.value = said[0usize..m]
    sem.live = 1u8
    sem.row = u32(current + 1usize)
    sem.row_count = u32(pages.len)
    ret (widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

// A carousel item's container colours (D982).
type CarouselTone = enum u8 { Surface, Primary, Secondary, Tertiary }

// A carousel item: its title and meta, its container, its media (or none) and
// its action.
type CarouselItem = struct { title: str, meta: str, tone: CarouselTone, media: widget.Node, has_media: bool, action: widget.Submit }

fn carousel_item(title: str) -> CarouselItem {
    var out: CarouselItem = zero
    out.title = title
    ret out
}

// How a carousel lays its items out (D982).
type CarouselLayout = enum u8 { MultiBrowse, Hero, Uncontained }

// A carousel's form (D982): the layout, the header's title, the width, the item
// height (0: 200, 160 uncontained, 280 hero from 600 wide) and the uncontained
// item width (0: 180).
// (D1348) `show_all`, when set, is the touch header's Show all text button.
type CarouselOptions = struct { layout: CarouselLayout, title: str, width: f32, height: f32, item_width: f32, show_all: widget.Submit }

fn carousel_options() -> CarouselOptions {
    var out: CarouselOptions = zero
    ret out
}

// v2 (D982, docs/ux/components/Carousel): a strip of the items from `current`,
// 8 apart, 16 in from the sides (24 from 600 wide), clipped at the end. A
// multi-browse strip shows a large item (what is left after a 200 medium and a
// 56 small one), the medium and the small; a hero strip (and a multi-browse one
// too narrow for three) a large item and the small peek; an uncontained strip
// items `item_width` wide until the edge. An item (keyed by `keys`) is
// `radius-md`, filled with its tone's container (`surface-container-highest`,
// `primary-container`, `secondary-container`, `tertiary-container`) under the
// state layer of its `on-` colour, 16 in, its media at the top and its
// `title-medium` title and `body-small` meta, one line each, at the bottom; a
// small item shows its media alone. With a pointer, a header over the strip:
// the `title-medium` title in `on-surface` and outlined 40 icon buttons (32
// dense) 8 apart at the end, Previous (`key + 1`) and Next (`key + 2`),
// disabled at the ends; Left and Right step from the strip. A group named
// `label`, each item a group named by its title.
// (D1380) On any host the strip drags: it follows the finger and a release
// steps an item (`current`), settling from where it stood.
// (D1548) A release steps as many items as the drag and fling carried
// (`paging_steps`).
// ponytail: the strip steps on release rather than scrolling freely while
// dragged; the item before `current` is not built while dragging back; items do
// not grow and shrink as they pass the leading edge. (D1348) On touch, `show_all` puts a Show all button in the
// header.
fn carousel_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const CarouselItem, keys: []const widget.Key, current: usize, turn: widget.Change[usize], options: CarouselOptions) -> (widget.Node, err) {
    if items.len == 0usize || keys.len != items.len || current >= items.len { ret (zero, TooLarge) }
    let inset = control.if_else(options.width < 600.0, 16.0, 24.0)
    let span = control.max_zero(options.width - 2.0 * inset)
    var item_h = options.height
    if !(item_h > 0.0) {
        item_h = 200.0
        if options.layout == .Uncontained { item_h = 160.0 }
        if options.layout == .Hero && options.width >= 600.0 { item_h = 280.0 }
    }
    var fixed = options.item_width
    if !(fixed > 0.0) { fixed = 180.0 }
    // The widths of the items from `current`: large, medium, small, or fixed.
    var large = span - 200.0 - 56.0 - 16.0
    var hero = options.layout == .Hero
    if options.layout == .MultiBrowse && large < 200.0 { hero = true }
    if hero { large = span - 56.0 - 8.0 }
    let (cells, cells_error) = mem.alloc[widget.Node](a, items.len)
    if cells_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    var x: f32 = 0.0
    var i = current
    while i < items.len && x < span {
        var wide = fixed
        var small = false
        if options.layout != .Uncontained {
            let slot = i - current
            if slot == 0usize { wide = large }
            if slot == 1usize && !hero { wide = 200.0 }
            if (slot == 1usize && hero) || slot == 2usize {
                wide = 56.0
                small = true
            }
            if (hero && slot > 1usize) || slot > 2usize { break }
        }
        let (made, made_error) = carousel_item_node(a, keys[i], t, &items[i], wide, item_h, small)
        if made_error != ok { ret (zero, made_error) }
        cells[n] = made
        n += 1usize
        x += wide + 8.0
        i += 1usize
    }
    // Left and Right step from the strip.
    let (turns, turns_error) = mem.alloc[Turn](a, 2usize)
    if turns_error != ok { ret (zero, TooLarge) }
    let (actions, actions_error) = mem.alloc[widget.Submit](a, 2usize)
    if actions_error != ok { ret (zero, TooLarge) }
    var previous = current
    if current > 0usize { previous = current - 1usize }
    var next = current
    if current + 1usize < items.len { next = current + 1usize }
    turns[0usize] = Turn { index: previous, turn: turn }
    turns[1usize] = Turn { index: next, turn: turn }
    actions[0usize] = widget.Submit { ctx: ctx_of(&turns[0usize]), invoke: turn_fire }
    actions[1usize] = widget.Submit { ctx: ctx_of(&turns[1usize]), invoke: turn_fire }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 2usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    shortcuts[0usize] = widget.Shortcut { key: 37u32, modifiers: zero, action: actions[0usize] }
    shortcuts[1usize] = widget.Shortcut { key: 39u32, modifiers: zero, action: actions[1usize] }
    var strip_style = control.sized_style(options.width, item_h)
    strip_style.overflow = .Clip
    let flat = style.Length { Px: 0.0 }
    strip_style.padding = style.EdgeLengths { left: style.Length { Px: inset }, top: flat, right: flat, bottom: flat }
    // (D1380, docs/ux/components/Carousel, touch) The strip is a drag region
    // (keyed `key + 4`): the items follow the finger (a third as far past either
    // end), a release past half the first item's width -- or a fling past 1000
    // px/s -- steps one item, and a step settles from where the strip stood.
    let (strip_kept, has_strip_kept) = swipe_cell(t, key + 4u64)
    let (strip_step, has_strip_step) = swipe_settle_cell(t, key + 4u64)
    let (strip_pagings, strip_pagings_error) = mem.alloc[Paging](a, 1usize)
    if strip_pagings_error != ok { ret (zero, TooLarge) }
    let pitch = large + 8.0
    strip_pagings[0usize] = Paging { cell: strip_kept, has_cell: has_strip_kept, current: current, count: items.len, threshold: pitch * 0.5, turn: turn, settle: true, rtl: false, settling: strip_step, has_settling: has_strip_step, pitch: pitch }
    var dragged: f32 = 0.0
    if has_strip_kept { dragged = strip_kept.moved }
    if dragged > 0.0 && current == 0usize { dragged = dragged / 3.0 }
    if dragged < 0.0 && current + 1usize == items.len { dragged = dragged / 3.0 }
    if dragged == 0.0 {
        let (settled, _, _) = page_settle(t, key + 4u64, current, pitch, false)
        dragged = settled
    }
    var shifted = style.defaults()
    shifted.margin = style.EdgeLengths { left: style.Length { Px: dragged }, top: flat, right: flat, bottom: flat }
    let (strip, strip_error) = mem.alloc[widget.Node](a, 2usize)
    if strip_error != ok { ret (zero, TooLarge) }
    strip[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 8.0 }, shifted, cells[0usize..n])
    strip[0usize] = widget.region(key + 4u64, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&strip_pagings[0usize]), invoke: page_drag }, gestures: widget.GESTURE_DRAG, enabled: true, focusable: false }, strip_style, strip[1usize..2usize])
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var p = 0usize
    let touch = density_of(t) == 2usize
    if !touch {
        let side = control.if_else(density_of(t) == 0usize, 32.0, 40.0)
        let glyph = control.if_else(density_of(t) == 0usize, t.tokens.sizes.icon_sm, t.tokens.sizes.icon_md)
        let clear = control.with_alpha(style.color(t.tokens, .OnSurface), 0.0)
        let ink = style.color(t.tokens, .OnSurfaceVariant)
        let (back, back_error) = glyph_in(a, key + 1u64, t, .ChevronLeft, "Previous", &actions[0usize], side, glyph, clear, ink, true, current > 0usize)
        if back_error != ok { ret (zero, back_error) }
        let (forward, forward_error) = glyph_in(a, key + 2u64, t, .ChevronRight, "Next", &actions[1usize], side, glyph, clear, ink, true, current + 1usize < items.len)
        if forward_error != ok { ret (zero, forward_error) }
        var heading = control.text_options()
        heading.role = .TitleMedium
        heading.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, options.title, t, heading, style.color(t.tokens, .OnSurface))
        if said_error != ok { ret (zero, said_error) }
        let (head_parts, head_parts_error) = mem.alloc[widget.Node](a, 4usize)
        if head_parts_error != ok { ret (zero, TooLarge) }
        head_parts[0usize] = said
        head_parts[1usize] = widget.spacer(0u64, 1.0)
        head_parts[2usize] = back
        head_parts[3usize] = forward
        var head_style = style.defaults()
        head_style.width = style.Length { Px: options.width }
        head_style.padding = style.EdgeLengths { left: style.Length { Px: inset }, top: flat, right: style.Length { Px: inset }, bottom: style.Length { Px: 8.0 } }
        parts[p] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, head_style, head_parts[0usize..4usize])
        p += 1usize
    } else if widget.submit_set(options.show_all.invoke) {
        // (D1348, docs/ux/components/Carousel, touch header) The title and a Show
        // all text button (keyed `key + 3`) at the end.
        let (alls, alls_error) = mem.alloc[widget.Submit](a, 1usize)
        if alls_error != ok { ret (zero, TooLarge) }
        alls[0usize] = options.show_all
        var plain = control.button_options()
        plain.variant = .Plain
        let (all_button, all_button_error) = control.button(a, key + 3u64, t, "Show all", &alls[0usize], plain)
        if all_button_error != ok { ret (zero, all_button_error) }
        var heading = control.text_options()
        heading.role = .TitleMedium
        heading.wrap = .None
        let (said, said_error) = control.colored_text(a, 0u64, options.title, t, heading, style.color(t.tokens, .OnSurface))
        if said_error != ok { ret (zero, said_error) }
        let (head_parts, head_parts_error) = mem.alloc[widget.Node](a, 3usize)
        if head_parts_error != ok { ret (zero, TooLarge) }
        head_parts[0usize] = said
        head_parts[1usize] = widget.spacer(0u64, 1.0)
        head_parts[2usize] = all_button
        var head_style = style.defaults()
        head_style.width = style.Length { Px: options.width }
        head_style.padding = style.EdgeLengths { left: style.Length { Px: inset }, top: flat, right: style.Length { Px: inset }, bottom: style.Length { Px: 8.0 } }
        parts[p] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, head_style, head_parts[0usize..3usize])
        p += 1usize
    }
    parts[p] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..2usize], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), strip[0usize..1usize])
    p += 1usize
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = label
    sem.row = u32(current + 1usize)
    sem.row_count = u32(items.len)
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.flex(key, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..p])
    ret (widget.semantics(0u64, sem, style.defaults(), column[0usize..1usize]), ok)
}

fn carousel_item_node(a: *mem.Arena, key: widget.Key, t: *const control.Theme, item: *const CarouselItem, wide: f32, tall: f32, small: bool) -> (widget.Node, err) {
    var fill = style.color(t.tokens, .SurfaceContainerHighest)
    var ink = style.color(t.tokens, .OnSurface)
    if item.tone == .Primary {
        fill = style.color(t.tokens, .PrimaryContainer)
        ink = style.color(t.tokens, .OnPrimaryContainer)
    }
    if item.tone == .Secondary {
        fill = style.color(t.tokens, .SecondaryContainer)
        ink = style.color(t.tokens, .OnSecondaryContainer)
    }
    if item.tone == .Tertiary {
        fill = style.color(t.tokens, .TertiaryContainer)
        ink = style.color(t.tokens, .OnTertiaryContainer)
    }
    let state = control.control_state(t, key, true, false)
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, TooLarge) }
    var n = 0usize
    if item.has_media {
        parts[n] = item.media
        n += 1usize
    }
    if !small {
        parts[n] = widget.spacer(0u64, 1.0)
        n += 1usize
        var caption = control.text_options()
        caption.wrap = .None
        caption.max_lines = 1u32
        caption.ellipsis = "…"
        caption.role = .TitleMedium
        let (named, named_error) = control.colored_text(a, 0u64, item.title, t, caption, ink)
        if named_error != ok { ret (zero, named_error) }
        parts[n] = named
        n += 1usize
        if item.meta.len > 0usize {
            caption.role = .BodySmall
            let (meta_node, meta_error) = control.colored_text(a, 0u64, item.meta, t, caption, ink)
            if meta_error != ok { ret (zero, meta_error) }
            parts[n] = meta_node
            n += 1usize
        }
    }
    var item_style = control.sized_style(wide, tall)
    item_style.radius = t.tokens.radii.md
    item_style.overflow = .Clip
    item_style.background = paint.Brush { Solid: style.layer(fill, ink, control.state_opacity(t, state)) }
    let sixteen = style.Length { Px: control.if_else(small, 0.0, 16.0) }
    item_style.padding = style.EdgeLengths { left: sixteen, top: sixteen, right: sixteen, bottom: sixteen }
    var cross: ui_layout.CrossAlign = .Start
    var main: ui_layout.MainAlign = .Start
    if small {
        cross = .Center
        main = .Center
    }
    let (content, content_error) = mem.alloc[widget.Node](a, 1usize)
    if content_error != ok { ret (zero, TooLarge) }
    var column_style = style.defaults()
    column_style.width = style.Length { Percent: 100.0 }
    column_style.height = style.Length { Percent: 100.0 }
    content[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: main, cross: cross, gap: 0.0 }, column_style, parts[0usize..n])
    control.focus_look(t)
    let (region, region_error) = mem.alloc[widget.Node](a, 1usize)
    if region_error != ok { ret (zero, TooLarge) }
    region[0usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&item.action), invoke: control.press_tap }, gestures: 1u8 | 4u8, enabled: true, focusable: true }, item_style, content[0usize..1usize])
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = item.title
    sem.hint = item.meta
    sem.actions = accessibility.ACTION_PRESS
    ret (widget.semantics(0u64, sem, style.defaults(), region[0usize..1usize]), ok)
}

// A pull to refresh's form (D982): the refresh command's name and the size;
// `at_top` says whether its caller-owned scroll is at its leading edge.
type PullOptions = struct { label: str, width: f32, height: f32, at_top: bool }

fn pull_options() -> PullOptions {
    var out: PullOptions = zero
    out.label = "Refresh"
    out.at_top = true
    ret out
}

// (D1537, docs/ux/components/PullToRefresh, done / nothing new / failed) The
// snackbar a finished refresh raises, and whether it raises one: failed, "Couldn't
// refresh. Check your connection" with Retry; new rows above the viewport, their
// count ("1 new build", "12 new builds", from `one` and `many`); nothing new, "Up
// to date" only when the refresh took over 2 s (`took`, nanoseconds); else none.
// The new rows' tag is `control.status_label(.., "New", .Neutral, false)`, and
// clearing it is the caller's.
fn refresh_outcome_notice(a: *mem.Arena, added: usize, above: bool, took: i64, failed: bool, one: str, many: str, retry: widget.Submit, dismiss: widget.Submit) -> (control.Notice, bool, err) {
    if failed { ret (control.Notice { text: "Couldn't refresh. Check your connection", action_label: "Retry", action: retry, dismiss: dismiss }, true, ok) }
    if added == 0usize {
        if took <= 2000000000i64 { ret (zero, false, ok) }
        ret (control.Notice { text: "Up to date", action_label: "", action: zero, dismiss: dismiss }, true, ok)
    }
    if !above { ret (zero, false, ok) }
    var noun = many
    if added == 1usize { noun = one }
    let (bytes, bytes_error) = mem.alloc[u8](a, noun.len + 26usize)
    if bytes_error != ok { ret (zero, false, TooLarge) }
    var n = control.write_i64(bytes, i64(added))
    n += control.copy_text(bytes[n..bytes.len], " new ")
    n += control.copy_text(bytes[n..bytes.len], noun)
    ret (control.Notice { text: bytes[0usize..n], action_label: "", action: zero, dismiss: dismiss }, true, ok)
}

// v2 (D982, docs/ux/components/PullToRefresh). On touch: the content (keyed
// `key`) follows a downward pull, one for one to 40 and half past it (120 at
// most), and the release past 80 refreshes; the indicator, a 40
// `surface-container-high` circle at elevation 2, centred, slides down with
// the pull (12 below the top at 80), its 2.5 `primary` arc (60% until half the
// threshold) growing to 80% of the ring at 80; armed past 80 it is
// `primary-container` with an `on-primary-container` arc. While `refreshing`
// the indicator rests 12 down, its arc a spinning quarter, and the content
// stands 64 down. With a pointer: a toolbar row with a 40 `refresh` icon button
// (32 dense, keyed `key + 1`, named `label`, disabled while refreshing), F5
// and Ctrl+R refreshing from within, and an indeterminate linear progress
// under it while refreshing. A group named `label`, busy while refreshing.
// (D1289) The refreshing arc spins from the frame clock.
// (D1414) Released, the content and indicator settle back.
// (D1537) The outcome snackbar is `refresh_outcome_notice`.
// ponytail: a failure is announced politely like any snackbar, not assertively.
fn pull_to_refresh_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, content: widget.Node, refreshing: bool, refresh: *const widget.Submit, options: PullOptions) -> (widget.Node, err) {
    let w = options.width
    let h = options.height
    let touch = density_of(t) == 2usize
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, TooLarge) }
    held[0usize] = content
    var sem: widget.Semantics = zero
    sem.role = 2u8
    sem.label = options.label
    if refreshing { sem.states = accessibility.STATE_BUSY }
    if !touch {
        let side = control.if_else(density_of(t) == 0usize, 32.0, 40.0)
        let glyph = control.if_else(density_of(t) == 0usize, t.tokens.sizes.icon_sm, t.tokens.sizes.icon_md)
        let (again, again_error) = glyph_in(a, key + 1u64, t, .Refresh, options.label, refresh, side, glyph, control.with_alpha(style.color(t.tokens, .OnSurface), 0.0), style.color(t.tokens, .OnSurfaceVariant), false, !refreshing)
        if again_error != ok { ret (zero, again_error) }
        let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
        if parts_error != ok { ret (zero, TooLarge) }
        let (bar_parts, bar_parts_error) = mem.alloc[widget.Node](a, 2usize)
        if bar_parts_error != ok { ret (zero, TooLarge) }
        bar_parts[0usize] = widget.spacer(0u64, 1.0)
        bar_parts[1usize] = again
        var bar_style = style.defaults()
        bar_style.width = style.Length { Px: w }
        parts[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, bar_style, bar_parts[0usize..2usize])
        var n = 1usize
        var used = side
        if refreshing {
            let (busy, busy_error) = control.progress_bar(a, key + 3u64, t, options.label, 0.0, true, w)
            if busy_error != ok { ret (zero, busy_error) }
            parts[n] = busy
            n += 1usize
            used += 4.0
        }
        var view_style = control.sized_style(w, control.max_zero(h - used))
        view_style.overflow = .Clip
        parts[n] = widget.box(key, view_style, held[0usize..1usize])
        n += 1usize
        let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 2usize)
        if shortcuts_error != ok { ret (zero, TooLarge) }
        var bound = 0usize
        if !refreshing {
            var ctrl: input.Modifiers = zero
            ctrl.control = true
            shortcuts[0usize] = widget.Shortcut { key: 116u32, modifiers: zero, action: *refresh }
            shortcuts[1usize] = widget.Shortcut { key: 82u32, modifiers: ctrl, action: *refresh }
            bound = 2usize
        }
        let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
        if column_error != ok { ret (zero, TooLarge) }
        column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..n])
        let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
        if scoped_error != ok { ret (zero, TooLarge) }
        scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..bound], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), column[0usize..1usize])
        ret (widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize]), ok)
    }
    let (kept, has_cell) = swipe_cell(t, key)
    var pulled: f32 = 0.0
    if has_cell && !refreshing && options.at_top { pulled = kept.moved }
    let (pulls, pulls_error) = mem.alloc[Pulling](a, 1usize)
    if pulls_error != ok { ret (zero, TooLarge) }
    var quiet: widget.Submit = zero
    pulls[0usize] = Pulling { cell: kept, has_cell: has_cell, threshold: 80.0, refresh: *refresh, settle: true }
    if refreshing { pulls[0usize].refresh = quiet }
    // (D1414, docs/ux/components/PullToRefresh, motion) The content follows the
    // finger at once, and otherwise settles to its rest (64 while refreshing, 0
    // after) over `duration-short-4` on `ease-standard`, the indicator riding
    // with it; reduced motion does not animate the offset.
    var goal = pulled
    if refreshing { goal = 64.0 }
    var settle_millis = t.tokens.durations.short4
    if pulled > 0.0 { settle_millis = 0u32 }
    let offset = control.eased_on(t, key, key ^ hash.fnv1a64("pull-settle"), goal, false, settle_millis)
    if !refreshing && pulled == 0.0 { pulled = offset }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 2usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = widget.positioned(0u64, 0.0, offset, control.sized_style(w, h), held[0usize..1usize])
    var l = 1usize
    if refreshing || pulled > 0.0 {
        let armed = !refreshing && pulled >= 80.0
        var disc = control.sized_style(40.0, 40.0)
        disc.radius = 20.0
        disc.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerHigh) }
        disc.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 2.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[2usize]) }
        var arc_ink = style.color(t.tokens, .Primary)
        if armed {
            disc.background = paint.Brush { Solid: style.color(t.tokens, .PrimaryContainer) }
            arc_ink = style.color(t.tokens, .OnPrimaryContainer)
        }
        if !refreshing && pulled < 40.0 { arc_ink = control.with_alpha(arc_ink, 0.6) }
        var share: f32 = 0.25
        if !refreshing {
            share = pulled / 80.0
            if share > 1.0 { share = 1.0 }
            share = share * 0.8
        }
        // (D1289) While refreshing the quarter arc spins a turn every 1.333 s from
        // the frame clock, asking for frames; reduced motion holds it still.
        var spin: f32 = 0.0
        if refreshing && mem.address_of(t.runtime) != 0usize && !t.tokens.motion.reduced {
            let turn_nanos = 1333000000i64
            let now = widget.frame_time(t.runtime).nanos
            var into = now % turn_nanos
            if into < 0i64 { into += turn_nanos }
            spin = f32(into) / f32(turn_nanos) * 6.2831855
            widget.request_animation_frame(t.runtime)
        }
        let ring = control.Ring { track: control.with_alpha(arc_ink, 0.0), fill: arc_ink, share: share, thickness: 2.5, arena: a, start: spin, sweep: 6.2831855, gap: 0.0, band: zero, band_from: 2.0 }
        let (arc, arc_error) = control.ring_node(a, key + 2u64, ring, 18.5)
        if arc_error != ok { ret (zero, arc_error) }
        let (drawn, drawn_error) = mem.alloc[widget.Node](a, 1usize)
        if drawn_error != ok { ret (zero, TooLarge) }
        drawn[0usize] = arc
        let around = style.Length { Px: 10.75 }
        disc.padding = style.EdgeLengths { left: around, top: around, right: around, bottom: around }
        let (discs, discs_error) = mem.alloc[widget.Node](a, 1usize)
        if discs_error != ok { ret (zero, TooLarge) }
        discs[0usize] = widget.box(0u64, disc, drawn[0usize..1usize])
        var y: f32 = 12.0
        if !refreshing { y = control.max_zero(pulled * 52.0 / 80.0 - 40.0) }
        layers[1usize] = widget.positioned(0u64, (w - 40.0) * 0.5, y, style.defaults(), discs[0usize..1usize])
        l = 2usize
    }
    let (stacked, stacked_error) = mem.alloc[widget.Node](a, 1usize)
    if stacked_error != ok { ret (zero, TooLarge) }
    stacked[0usize] = widget.stack(0u64, control.sized_style(w, h), layers[0usize..l])
    var view_style = control.sized_style(w, h)
    view_style.overflow = .Clip
    let (region, region_error) = mem.alloc[widget.Node](a, 1usize)
    if region_error != ok { ret (zero, TooLarge) }
    region[0usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&pulls[0usize]), invoke: pull_drag }, gestures: 2u8, enabled: options.at_top && !refreshing, focusable: false }, view_style, stacked[0usize..1usize])
    ret (widget.semantics(0u64, sem, style.defaults(), region[0usize..1usize]), ok)
}

// A swipe action's colours (D982).
type SwipeTone = enum u8 { Neutral, Accent, Destructive }

// An action behind a row: its label, glyph, colours and action.
type SwipeAction = struct { label: str, glyph: control.GlyphKind, tone: SwipeTone, action: widget.Submit }

// A swipe row's form (D982): the leading action (none when empty), its size.
type SwipeOptions = struct { leading: []const SwipeAction, width: f32, height: f32 }

fn swipe_options() -> SwipeOptions {
    var out: SwipeOptions = zero
    ret out
}

// A setting of whether the actions are revealed, for Escape (D982).
type RevealSet = struct { value: bool, reveal: widget.Change[bool] }

fn reveal_set_fire(ctx: *void) -> err {
    let r = mem.cast[*RevealSet](ctx)
    ret widget.fire_change[bool](r.reveal, r.value)
}

// A revealed tile runs its action, then closes its row.
type SwipeTileRun = struct { action: widget.Submit, reveal: widget.Change[bool] }

fn swipe_tile_run(ctx: *void) -> err {
    let r = mem.cast[*SwipeTileRun](ctx)
    let action_error = widget.fire_submit(r.action)
    if action_error != ok { ret action_error }
    ret widget.fire_change[bool](r.reveal, false)
}

// (D1200) The row's named actions are its tiles, trailing then leading; one
// performed runs as its tile would, then closes the row.
type SwipeNames = struct { runs: []SwipeTileRun }

fn swipe_named_action(ctx: *void, action: u32) -> err {
    let named = back_of[SwipeNames](ctx)
    if action < widget.ACTION_NAMED { ret ok }
    let j = usize(action - widget.ACTION_NAMED)
    if j >= named.runs.len { ret ok }
    ret swipe_tile_run(ctx_of(&named.runs[j]))
}

// One 80 wide action tile (D982), `wide` across: its container and `on-`
// colour by tone, the 24 glyph 4 above the `label-medium` label, centred.
fn swipe_tile(a: *mem.Arena, key: widget.Key, t: *const control.Theme, act: *const SwipeAction, wide: f32, tall: f32) -> (widget.Node, err) {
    var fill = style.color(t.tokens, .SecondaryContainer)
    var ink = style.color(t.tokens, .OnSecondaryContainer)
    if act.tone == .Accent {
        fill = style.color(t.tokens, .Primary)
        ink = style.color(t.tokens, .OnPrimary)
    }
    if act.tone == .Destructive {
        fill = style.color(t.tokens, .Error)
        ink = style.color(t.tokens, .OnError)
    }
    // Cupertino: the label is white 12 px, so the tiles take the darker accent and red that hold 4.5:1 (the system tints are 3.4 to 4.0:1).
    if t.tokens.profile == .CupertinoLike {
        let dark = t.tokens.palette == .Dark
        if act.tone == .Accent {
            fill = style.hex(0x0062CCu32)
            if dark { fill = style.hex(0x0A68D6u32) }
            ink = style.hex(0xFFFFFFu32)
        }
        if act.tone == .Destructive {
            fill = style.hex(0xD70015u32)
            if dark { fill = style.hex(0xC4281Cu32) }
            ink = style.hex(0xFFFFFFu32)
        }
    }
    let state = control.control_state(t, key, true, false)
    let (mark, mark_error) = control.icon_square(a, ink, act.glyph, t.tokens.sizes.icon_md)
    if mark_error != ok { ret (zero, mark_error) }
    var caption = control.text_options()
    caption.role = .LabelMedium
    caption.wrap = .None
    let (said, said_error) = control.colored_text(a, 0u64, act.label, t, caption, ink)
    if said_error != ok { ret (zero, said_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = mark
    parts[1usize] = said
    var look = style.resolve(t.tokens, .Plain, state)
    look.background = style.layer(fill, ink, control.state_opacity(t, state))
    look.foreground = ink
    look.border_width = 0.0
    look.opacity = 1.0
    look.radius = 0.0
    look.custom_padding = true
    look.padding = 0.0
    look.padding_y = 0.0
    look.min_width = wide
    look.min_height = tall
    var column_style = control.sized_style(wide, tall)
    let content = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Center, cross: .Center, gap: 4.0 }, column_style, parts[0usize..2usize])
    let (made, made_error) = control.pressable(a, key, t, 3u8, act.label, look, true, false, &act.action, content)
    ret (made, made_error)
}

// v2 (D982, docs/ux/components/SwipeActions): the row (keyed `key`, focusable)
// on `surface` slides over its actions, following the finger: the trailing
// actions (keyed `key + 2 + index`) are 80 wide tiles the row's height at its
// end, each its tone's container (`secondary-container`, `primary`, `error`)
// with a 24 glyph over a `label-medium` label; the one leading action (`key +
// 16`) a tile at its start. Revealed, the row stands the tiles' width to the
// start; the release opens past 40% of that, closes the other way, runs the
// leading action past 32, and past 60% of the width runs the outermost trailing
// action, its tile stretched to the row's end. With a pointer, while the row
// or one of them is hovered or focused, the actions are also 32 icon buttons
// (`key + 8 + index`) in `on-surface-variant` 4 apart at the row's end; Escape
// closes. Pressing a revealed tile runs it, then closes the row. A list item in
// the tree, Expanded while revealed; (D1200) its named accessibility actions
// are the tiles' labels, trailing then leading.
// (D1377) A fling opens or closes, the row rubber-bands past its leading stop,
// and a released row settles from where it was let go.
// (D1476) Closing settles on `ease-standard`.
// ponytail: the actions reach the keyboard as the hover buttons.
fn swipe_actions_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, content: widget.Node, actions: []const SwipeAction, revealed: bool, reveal: widget.Change[bool], options: SwipeOptions) -> (widget.Node, err) {
    if actions.len == 0usize || actions.len > 3usize || options.leading.len > 1usize { ret (zero, TooLarge) }
    let tile_count = actions.len + options.leading.len
    let (shown, shown_error) = mem.alloc[SwipeAction](a, tile_count)
    if shown_error != ok { ret (zero, TooLarge) }
    let (tile_runs, tile_runs_error) = mem.alloc[SwipeTileRun](a, tile_count)
    if tile_runs_error != ok { ret (zero, TooLarge) }
    var tile_at = 0usize
    while tile_at < actions.len {
        tile_runs[tile_at] = SwipeTileRun { action: actions[tile_at].action, reveal: reveal }
        shown[tile_at] = actions[tile_at]
        shown[tile_at].action = widget.Submit { ctx: ctx_of(&tile_runs[tile_at]), invoke: swipe_tile_run }
        tile_at += 1usize
    }
    if options.leading.len == 1usize {
        tile_runs[tile_at] = SwipeTileRun { action: options.leading[0usize].action, reveal: reveal }
        shown[tile_at] = options.leading[0usize]
        shown[tile_at].action = widget.Submit { ctx: ctx_of(&tile_runs[tile_at]), invoke: swipe_tile_run }
    }
    let w = options.width
    let h = options.height
    let stop = 80.0 * f32(actions.len)
    let (kept, has_cell) = swipe_cell(t, key)
    let (settle_kept, has_settle_kept) = swipe_settle_cell(t, key)
    let (reveals, reveals_error) = mem.alloc[Revealing](a, 1usize)
    if reveals_error != ok { ret (zero, TooLarge) }
    reveals[0usize] = Revealing { cell: kept, has_cell: has_cell, threshold: stop * 0.4, reveal: reveal, settle: true, revealed: revealed, full: w * 0.6, outer: actions[actions.len - 1usize].action, has_outer: true, lead: zero, has_lead: options.leading.len == 1usize, stop: stop, settling: settle_kept, has_settling: has_settle_kept }
    if options.leading.len == 1usize { reveals[0usize].lead = options.leading[0usize].action }
    var offset: f32 = 0.0
    if revealed { offset = 0.0 - stop }
    if has_cell { offset += kept.moved }
    // (D1377, docs/ux/components/SwipeActions, settle) Let go, the row settles
    // the rest of the way over `duration-medium-1` on
    // `ease-emphasized-decelerate`; reduced motion puts it there at once.
    if has_settle_kept && settle_kept.residue != 0.0 {
        let now = widget.frame_time(t.runtime).nanos
        if settle_kept.since == 0i64 { settle_kept.since = now }
        let span = i64(t.tokens.durations.medium1) * 1000000i64
        var gone: f32 = 1.0
        if span > 0i64 && !t.tokens.motion.reduced && now >= settle_kept.since { gone = f32(now - settle_kept.since) / f32(span) }
        if gone >= 1.0 {
            settle_kept.residue = 0.0
            settle_kept.since = 0i64
        } else {
            // (D1476, docs/ux/components/SwipeActions, settle) A close settles on
            // `ease-standard`.
            var settle_curve: animation.Curve = .EmphasizedDecelerate
            if !revealed { settle_curve = .EaseInOut }
            offset += settle_kept.residue * (1.0 - animation.ease(settle_curve, gone))
            widget.request_animation_frame(t.runtime)
        }
    }
    if offset < 0.0 - w { offset = 0.0 - w }
    var most: f32 = 0.0
    if options.leading.len == 1usize { most = 80.0 }
    // (D1377) Past the leading stop the row follows at 0.3 (a rubber band).
    if offset > most { offset = most + (offset - most) * 0.3 }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 6usize)
    if layers_error != ok { ret (zero, TooLarge) }
    var l = 0usize
    if offset < 0.0 - w * 0.6 {
        // The full swipe: the outermost tile alone, stretched.
        let (tile, tile_error) = swipe_tile(a, key + 2u64 + u64(actions.len - 1usize), t, &shown[actions.len - 1usize], 0.0 - offset, h)
        if tile_error != ok { ret (zero, tile_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = tile
        layers[l] = widget.positioned(0u64, w + offset, 0.0, style.defaults(), held[0usize..1usize])
        l += 1usize
    } else {
        var i = 0usize
        while i < actions.len {
            let (tile, tile_error) = swipe_tile(a, key + 2u64 + u64(i), t, &shown[i], 80.0, h)
            if tile_error != ok { ret (zero, tile_error) }
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = tile
            layers[l] = widget.positioned(0u64, w - stop + 80.0 * f32(i), 0.0, style.defaults(), held[0usize..1usize])
            l += 1usize
            i += 1usize
        }
    }
    if options.leading.len == 1usize {
        let (tile, tile_error) = swipe_tile(a, key + 16u64, t, &shown[actions.len], 80.0, h)
        if tile_error != ok { ret (zero, tile_error) }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = tile
        layers[l] = widget.positioned(0u64, 0.0, 0.0, style.defaults(), held[0usize..1usize])
        l += 1usize
    }
    // The row over them, on `surface`.
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, TooLarge) }
    body[0usize] = content
    var row_style = control.sized_style(w, h)
    row_style.overflow = .Clip
    row_style.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    control.focus_look(t)
    let (region, region_error) = mem.alloc[widget.Node](a, 1usize)
    if region_error != ok { ret (zero, TooLarge) }
    region[0usize] = widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&reveals[0usize]), invoke: reveal_drag }, gestures: 2u8 | 4u8, enabled: true, focusable: true }, row_style, body[0usize..1usize])
    layers[l] = widget.positioned(0u64, offset, 0.0, style.defaults(), region[0usize..1usize])
    l += 1usize
    // With a pointer, the actions as hover buttons at the row's end.
    let touch = density_of(t) == 2usize
    var hovering = engaged(t, key)
    var b = 0usize
    while b < actions.len {
        if engaged(t, key + 8u64 + u64(b)) { hovering = true }
        b += 1usize
    }
    if !touch && hovering && offset == 0.0 {
        let (buttons, buttons_error) = mem.alloc[widget.Node](a, actions.len)
        if buttons_error != ok { ret (zero, TooLarge) }
        let clear = control.with_alpha(style.color(t.tokens, .OnSurface), 0.0)
        b = 0usize
        while b < actions.len {
            let (made, made_error) = glyph_in(a, key + 8u64 + u64(b), t, actions[b].glyph, actions[b].label, &actions[b].action, 32.0, t.tokens.sizes.icon_sm, clear, style.color(t.tokens, .OnSurfaceVariant), false, true)
            if made_error != ok { ret (zero, made_error) }
            buttons[b] = made
            b += 1usize
        }
        let across = 32.0 * f32(actions.len) + 4.0 * f32(actions.len - 1usize)
        let (strip, strip_error) = mem.alloc[widget.Node](a, 1usize)
        if strip_error != ok { ret (zero, TooLarge) }
        strip[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), buttons[0usize..actions.len])
        layers[l] = widget.positioned(0u64, w - 8.0 - across, (h - 32.0) * 0.5, style.defaults(), strip[0usize..1usize])
        l += 1usize
    }
    var frame = control.sized_style(w, h)
    frame.overflow = .Clip
    let (stacked, stacked_error) = mem.alloc[widget.Node](a, 1usize)
    if stacked_error != ok { ret (zero, TooLarge) }
    stacked[0usize] = widget.stack(0u64, frame, layers[0usize..l])
    let (sets, sets_error) = mem.alloc[RevealSet](a, 1usize)
    if sets_error != ok { ret (zero, TooLarge) }
    sets[0usize] = RevealSet { value: false, reveal: reveal }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 1usize)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    shortcuts[0usize] = widget.Shortcut { key: 27u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&sets[0usize]), invoke: reveal_set_fire } }
    var bound = 0usize
    if revealed { bound = 1usize }
    let (scoped, scoped_error) = mem.alloc[widget.Node](a, 1usize)
    if scoped_error != ok { ret (zero, TooLarge) }
    scoped[0usize] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[0usize..bound], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), stacked[0usize..1usize])
    var spelled = 0usize
    var n = 0usize
    while n < tile_count {
        spelled += shown[n].label.len + 1usize
        n += 1usize
    }
    let (names, names_error) = mem.alloc[u8](a, spelled)
    if names_error != ok { ret (zero, TooLarge) }
    var m = 0usize
    n = 0usize
    while n < tile_count {
        if n > 0usize {
            names[m] = 10u8
            m += 1usize
        }
        m += control.copy_text(names[m..names.len], shown[n].label)
        n += 1usize
    }
    let (named, named_error) = mem.alloc[SwipeNames](a, 1usize)
    if named_error != ok { ret (zero, TooLarge) }
    named[0usize] = SwipeNames { runs: tile_runs }
    var sem: widget.Semantics = zero
    sem.role = 11u8
    if revealed { sem.states = accessibility.STATE_EXPANDED }
    sem.names = names[0usize..m]
    sem.on_action = widget.Change[u32] { ctx: ctx_of(&named[0usize]), invoke: swipe_named_action }
    ret (widget.semantics(0u64, sem, style.defaults(), scoped[0usize..1usize]), ok)
}

// v2 (D982, docs/ux/components/ReorderableList): `row_of` rows (keyed by `keys`)
// of one height, each with its drag handle, a 24 `drag-handle` glyph in
// `on-surface-variant`: leading in a 32 target with a pointer, trailing in a 48
// target on touch, the target keyed `key + 1 + index`. While a handle is
// dragged its row lifts where the pointer holds it: `surface-container-high`
// under the `on-surface` layer at 16% (`state-dragged`), elevation 4,
// `radius-sm`, inset 8 from the sides; the rows between it and where it would
// land make room, and that gap is `surface-container-low`. The drop reports
// the move; a pointer handle appears on row hover or focus and a pointer drag
// shows the primary drop line. Space picks up a focused row, arrows/Home/End
// move its gap under a "Moving" tag, Space/Enter drops and Escape cancels. The
// lifecycle is announced politely; Alt or Ctrl with Up or Down moves directly.
// (D1196) Every row offers Show menu: a secondary press, the Menu key or
// Shift+F10 opens its context menu (keyed `key ^ fnv1a64("reorder-menu")`) of
// Move up, Move down, Move to top and Move to bottom, the impossible ones
// disabled. Each row stands in a holder keyed `key + 1 + count + index`, so the
// lifted one keeps its elements -- and the drag its handle -- at the top of the
// stack. A list named `label`.
// (D1197) The same moves are the row's named accessibility actions.
// (D1199) A drag near the edge of the viewport it sits in auto-scrolls it.
// (D1210) On touch a 500 ms hold on a row opens the menu 8 below the row under
// the target-preserving scrim.
fn reorderable_list_of(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, items: []const RowItem, keys: []const widget.Key, move: widget.Change[Reorder], width: f32) -> (widget.Node, err) {
    if keys.len != items.len || items.len == 0usize { ret (zero, TooLarge) }
    let n = items.len
    let touch = density_of(t) == 2usize
    let tall = row_height(t, row_lines(&items[0usize]))
    // Who is being dragged, and where it would land.
    var lifted = n
    var moved: f32 = 0.0
    var noticed: *Swipe = zero
    let (cells, cells_error) = mem.alloc[*Swipe](a, n)
    if cells_error != ok { ret (zero, TooLarge) }
    let (has, has_error) = mem.alloc[bool](a, n)
    if has_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < n {
        let (kept, has_cell) = swipe_cell(t, key + 1u64 + u64(i))
        cells[i] = kept
        has[i] = has_cell
        if has_cell && kept.notice != .None { noticed = kept }
        if has_cell && kept.turned {
            lifted = i
            moved = (kept.moved - f32(i)) * tall
        } else if has_cell && kept.moved != 0.0 {
            lifted = i
            moved = kept.moved
        }
        i += 1usize
    }
    var landing = lifted
    if lifted < n {
        var spot = f32(lifted) + moved / tall
        if spot < 0.0 { spot = 0.0 }
        landing = usize(spot + 0.5)
        if landing >= n { landing = n - 1usize }
    }
    let (shown, shown_error) = mem.alloc[RowItem](a, n)
    if shown_error != ok { ret (zero, TooLarge) }
    let (drags, drags_error) = mem.alloc[Dragging](a, n)
    if drags_error != ok { ret (zero, TooLarge) }
    let (nudges, nudges_error) = mem.alloc[Nudging](a, 2usize * n)
    if nudges_error != ok { ret (zero, TooLarge) }
    let (key_moves, key_moves_error) = mem.alloc[ReorderKeyboard](a, 7usize * n)
    if key_moves_error != ok { ret (zero, TooLarge) }
    let (shortcuts, shortcuts_error) = mem.alloc[widget.Shortcut](a, 11usize * n)
    if shortcuts_error != ok { ret (zero, TooLarge) }
    let (rows, rows_error) = mem.alloc[widget.Node](a, n)
    if rows_error != ok { ret (zero, TooLarge) }
    let (layers, layers_error) = mem.alloc[widget.Node](a, n + 5usize)
    if layers_error != ok { ret (zero, TooLarge) }
    let (acting, acting_error) = mem.alloc[ReorderRow](a, n)
    if acting_error != ok { ret (zero, TooLarge) }
    let (holds, holds_error) = mem.alloc[widget.Submit](a, n)
    if holds_error != ok { ret (zero, TooLarge) }
    var alt: input.Modifiers = zero
    alt.alt = true
    var ctrl: input.Modifiers = zero
    ctrl.control = true
    let grab = control.if_else(touch, 48.0, 32.0)
    i = 0usize
    while i < n {
        shown[i] = items[i]
        if touch {
            shown[i].has_trailing = true
            shown[i].trailing = .DragHandle
            shown[i].check = false
        } else {
            shown[i].has_leading = false
            if i == lifted || engaged(t, keys[i]) || engaged(t, key + 1u64 + u64(i)) {
                shown[i].has_leading = true
                shown[i].leading = .DragHandle
            }
        }
        var wide = width
        if i == lifted { wide = control.max_zero(width - 16.0) }
        acting[i] = ReorderRow { runtime: t.runtime, action: items[i].action, cell: cells[i], has_cell: has[i], item: keys[i], index: i, count: n, move: move }
        let (made, made_error) = row_acting(a, keys[i], t, &shown[i], i, n, wide, tall, accessibility.ACTION_PRESS | accessibility.ACTION_SHOW_MENU, widget.Change[u32] { ctx: ctx_of(&acting[i]), invoke: reorder_row_action }, reorder_row_names(i, n))
        if made_error != ok { ret (zero, made_error) }
        if touch && mem.address_of(t.runtime) != 0usize {
            holds[i] = widget.Submit { ctx: ctx_of(&acting[i]), invoke: reorder_row_hold }
            let hold_error = widget.long_press(t.runtime, keys[i], &holds[i])
            if hold_error != ok { ret (zero, hold_error) }
        }
        // The handle's target over the glyph.
        drags[i] = Dragging { runtime: t.runtime, list: key, item: keys[i], index: i, count: n, extent: tall, move: move, cell: cells[i], has_cell: has[i] }
        var grip_x: f32 = 12.0
        if touch { grip_x = wide - 24.0 - 12.0 - grab }
        let (grip, grip_error) = mem.alloc[widget.Node](a, 1usize)
        if grip_error != ok { ret (zero, TooLarge) }
        grip[0usize] = widget.region(key + 1u64 + u64(i), widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&drags[i]), invoke: reorder_drag }, gestures: 2u8 | 4u8, enabled: true, focusable: false }, control.sized_style(grab, grab), zero)
        let (pair, pair_error) = mem.alloc[widget.Node](a, 3usize)
        if pair_error != ok { ret (zero, TooLarge) }
        pair[0usize] = made
        pair[1usize] = widget.positioned(0u64, grip_x, (tall - grab) * 0.5, style.defaults(), grip[0usize..1usize])
        var pair_count = 2usize
        if has[i] && cells[i].turned {
            var caption = control.text_options()
            caption.role = .LabelSmall
            caption.wrap = .None
            let tag_ink = style.color(t.tokens, .OnSecondaryContainer)
            let (words, words_error) = control.colored_text(a, 0u64, "Moving", t, caption, tag_ink)
            if words_error != ok { ret (zero, words_error) }
            let (tag_words, tag_words_error) = mem.alloc[widget.Node](a, 1usize)
            if tag_words_error != ok { ret (zero, TooLarge) }
            tag_words[0usize] = words
            var tag_style = control.sized_style(56.0, 24.0)
            tag_style.background = paint.Brush { Solid: style.color(t.tokens, .SecondaryContainer) }
            tag_style.radius = t.tokens.radii.xs
            let tag = widget.aligned(0u64, .Center, .Center, tag_style, tag_words[0usize..1usize])
            var tag_end: f32 = 24.0
            if touch { tag_end += grab }
            let (tagged, tagged_error) = mem.alloc[widget.Node](a, 1usize)
            if tagged_error != ok { ret (zero, TooLarge) }
            tagged[0usize] = tag
            pair[pair_count] = widget.positioned(0u64, wide - tag_end - 56.0, (tall - 24.0) * 0.5, style.defaults(), tagged[0usize..1usize])
            pair_count += 1usize
        }
        var row_style = control.sized_style(wide, tall)
        if i == lifted {
            row_style.background = paint.Brush { Solid: style.layer(style.color(t.tokens, .SurfaceContainerHigh), style.color(t.tokens, .OnSurface), 0.16) }
            row_style.radius = t.tokens.radii.sm
            row_style.shadow = style.Shadow { offset: geometry.Point { x: 0.0, y: 4.0 }, color: paint.rgba(0.0, 0.0, 0.0, t.tokens.elevation[4usize]) }
        }
        rows[i] = widget.stack(0u64, row_style, pair[0usize..pair_count])
        if touch && !t.tokens.motion.reduced {
            let (lifted_row, lifted_error) = mem.alloc[widget.Node](a, 1usize)
            if lifted_error != ok { ret (zero, TooLarge) }
            lifted_row[0usize] = rows[i]
            var lift = widget.VisualTransform { scale: 1.0, rotation: 0.0, skew: 0.0, offset: zero }
            if i == lifted { lift = widget.VisualTransform { scale: 1.02, rotation: 0.0, skew: 0.0, offset: geometry.Point { x: 0.0, y: -4.0 } } }
            rows[i] = widget.transformed(0u64, lift, style.defaults(), lifted_row[0usize..1usize])
        }
        nudges[2usize * i] = Nudging { item: keys[i], index: i, count: n, up: true, move: move, cell: cells[i], has_cell: has[i] }
        nudges[2usize * i + 1usize] = Nudging { item: keys[i], index: i, count: n, up: false, move: move, cell: cells[i], has_cell: has[i] }
        let up = widget.Submit { ctx: ctx_of(&nudges[2usize * i]), invoke: reorder_nudge }
        let down = widget.Submit { ctx: ctx_of(&nudges[2usize * i + 1usize]), invoke: reorder_nudge }
        let shortcut_base = 11usize * i
        shortcuts[shortcut_base] = widget.Shortcut { key: 38u32, modifiers: alt, action: up }
        shortcuts[shortcut_base + 1usize] = widget.Shortcut { key: 40u32, modifiers: alt, action: down }
        shortcuts[shortcut_base + 2usize] = widget.Shortcut { key: 38u32, modifiers: ctrl, action: up }
        shortcuts[shortcut_base + 3usize] = widget.Shortcut { key: 40u32, modifiers: ctrl, action: down }
        let key_base = 7usize * i
        key_moves[key_base] = ReorderKeyboard { runtime: t.runtime, item: keys[i], index: i, count: n, move: move, cell: cells[i], has_cell: has[i], command: .Toggle }
        shortcuts[shortcut_base + 4usize] = widget.Shortcut { key: 32u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&key_moves[key_base]), invoke: reorder_keyboard_fire } }
        var shortcut_count = 5usize
        if has[i] && cells[i].turned {
            key_moves[key_base + 1usize] = ReorderKeyboard { runtime: t.runtime, item: keys[i], index: i, count: n, move: move, cell: cells[i], has_cell: true, command: .Drop }
            key_moves[key_base + 2usize] = ReorderKeyboard { runtime: t.runtime, item: keys[i], index: i, count: n, move: move, cell: cells[i], has_cell: true, command: .Cancel }
            key_moves[key_base + 3usize] = ReorderKeyboard { runtime: t.runtime, item: keys[i], index: i, count: n, move: move, cell: cells[i], has_cell: true, command: .Previous }
            key_moves[key_base + 4usize] = ReorderKeyboard { runtime: t.runtime, item: keys[i], index: i, count: n, move: move, cell: cells[i], has_cell: true, command: .Next }
            key_moves[key_base + 5usize] = ReorderKeyboard { runtime: t.runtime, item: keys[i], index: i, count: n, move: move, cell: cells[i], has_cell: true, command: .First }
            key_moves[key_base + 6usize] = ReorderKeyboard { runtime: t.runtime, item: keys[i], index: i, count: n, move: move, cell: cells[i], has_cell: true, command: .Last }
            shortcuts[shortcut_base + 5usize] = widget.Shortcut { key: 13u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&key_moves[key_base + 1usize]), invoke: reorder_keyboard_fire } }
            shortcuts[shortcut_base + 6usize] = widget.Shortcut { key: 27u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&key_moves[key_base + 2usize]), invoke: reorder_keyboard_fire } }
            shortcuts[shortcut_base + 7usize] = widget.Shortcut { key: 38u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&key_moves[key_base + 3usize]), invoke: reorder_keyboard_fire } }
            shortcuts[shortcut_base + 8usize] = widget.Shortcut { key: 40u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&key_moves[key_base + 4usize]), invoke: reorder_keyboard_fire } }
            shortcuts[shortcut_base + 9usize] = widget.Shortcut { key: 36u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&key_moves[key_base + 5usize]), invoke: reorder_keyboard_fire } }
            shortcuts[shortcut_base + 10usize] = widget.Shortcut { key: 35u32, modifiers: zero, action: widget.Submit { ctx: ctx_of(&key_moves[key_base + 6usize]), invoke: reorder_keyboard_fire } }
            shortcut_count = 11usize
        }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = rows[i]
        rows[i] = widget.scope(0u64, widget.Scope { traps_focus: false, shortcuts: shortcuts[shortcut_base..shortcut_base + shortcut_count], default_action: zero, cancel_action: zero, keys: zero }, style.defaults(), held[0usize..1usize])
        i += 1usize
    }
    let rove_error = roving(a, t, rows, keys, 1usize, 0usize)
    if rove_error != ok { ret (zero, rove_error) }
    // Place the rows: the gap first, the others round it, the lifted one last.
    var l = 0usize
    if lifted < n {
        var gap = control.sized_style(width, tall)
        gap.background = paint.Brush { Solid: style.color(t.tokens, .SurfaceContainerLow) }
        layers[l] = widget.positioned(0u64, 0.0, f32(landing) * tall, gap, zero)
        l += 1usize
        if !touch && !cells[lifted].turned {
            var rule = control.sized_style(width - 32.0, 2.0)
            rule.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
            layers[l] = widget.positioned(0u64, 16.0, f32(landing) * tall - 1.0, rule, zero)
            l += 1usize
            var ring = control.sized_style(8.0, 8.0)
            ring.background = paint.Brush { Solid: style.color(t.tokens, .Surface) }
            ring.border = style.Border { width: 2.0, color: style.color(t.tokens, .Primary) }
            ring.radius = 4.0
            layers[l] = widget.positioned(0u64, 12.0, f32(landing) * tall - 4.0, ring, zero)
            l += 1usize
        }
    }
    i = 0usize
    while i < n {
        if i != lifted {
            var slot = i
            if lifted < n && lifted < i && i <= landing { slot = i - 1usize }
            if lifted < n && landing <= i && i < lifted { slot = i + 1usize }
            let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
            if held_error != ok { ret (zero, TooLarge) }
            held[0usize] = rows[i]
            layers[l] = widget.positioned(key + 1u64 + u64(n + i), 0.0, f32(slot) * tall, style.defaults(), held[0usize..1usize])
            l += 1usize
        }
        i += 1usize
    }
    if lifted < n {
        var y = f32(lifted) * tall + moved
        if y < 0.0 { y = 0.0 }
        if y > f32(n - 1usize) * tall { y = f32(n - 1usize) * tall }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret (zero, TooLarge) }
        held[0usize] = rows[lifted]
        layers[l] = widget.positioned(key + 1u64 + u64(n + lifted), 8.0, y, style.defaults(), held[0usize..1usize])
        l += 1usize
    }
    // (D1196) The open Move menu, at the pointer or below its row.
    var menu_row = n
    i = 0usize
    while i < n {
        if has[i] && cells[i].menu { menu_row = i }
        i += 1usize
    }
    if menu_row < n {
        let (picks, picks_error) = mem.alloc[ReorderPick](a, 5usize)
        if picks_error != ok { ret (zero, TooLarge) }
        let (commands, commands_error) = mem.alloc[overlay.MenuCommand](a, 4usize)
        if commands_error != ok { ret (zero, TooLarge) }
        let (closer, closer_error) = mem.alloc[widget.Submit](a, 1usize)
        if closer_error != ok { ret (zero, TooLarge) }
        var p = 0usize
        while p < 5usize {
            picks[p] = ReorderPick { runtime: t.runtime, cell: cells[menu_row], item: keys[menu_row], from: menu_row, to: menu_row, move: move }
            p += 1usize
        }
        if menu_row > 0usize { picks[0usize].to = menu_row - 1usize }
        if menu_row + 1usize < n { picks[1usize].to = menu_row + 1usize }
        picks[2usize].to = 0usize
        picks[3usize].to = n - 1usize
        commands[0usize] = overlay.menu_command("Move up", widget.Submit { ctx: ctx_of(&picks[0usize]), invoke: reorder_pick })
        commands[1usize] = overlay.menu_command("Move down", widget.Submit { ctx: ctx_of(&picks[1usize]), invoke: reorder_pick })
        commands[2usize] = overlay.menu_command("Move to top", widget.Submit { ctx: ctx_of(&picks[2usize]), invoke: reorder_pick })
        commands[3usize] = overlay.menu_command("Move to bottom", widget.Submit { ctx: ctx_of(&picks[3usize]), invoke: reorder_pick })
        commands[0usize].enabled = menu_row > 0usize
        commands[2usize].enabled = menu_row > 0usize
        commands[1usize].enabled = menu_row + 1usize < n
        commands[3usize].enabled = menu_row + 1usize < n
        closer[0usize] = widget.Submit { ctx: ctx_of(&picks[4usize]), invoke: reorder_pick }
        let menu_key = key ^ hash.fnv1a64("reorder-menu")
        var menu: widget.Node = zero
        if touch {
            let (made, made_error) = overlay.context_menu_touch_of(a, menu_key, t, keys[menu_row], items[menu_row].headline, commands[0usize..4usize], true, &closer[0usize])
            if made_error != ok { ret (zero, made_error) }
            menu = made
        } else {
            let (at, pointed) = widget.context_point(t.runtime)
            let (made, made_error) = overlay.context_menu_of(a, menu_key, t, keys[menu_row], items[menu_row].headline, commands[0usize..4usize], true, &closer[0usize], at, pointed)
            if made_error != ok { ret (zero, made_error) }
            menu = made
        }
        layers[l] = menu
        l += 1usize
    }
    if mem.address_of(noticed) != 0usize {
        var item_index = 0usize
        i = 0usize
        while i < n {
            if keys[i] == noticed.item { item_index = i }
            i += 1usize
        }
        let (message, message_error) = mem.alloc[u8](a, items[item_index].headline.len + 56usize)
        if message_error != ok { ret (zero, TooLarge) }
        var m = 0usize
        if noticed.notice == .Cancelled {
            m = control.copy_text(message, "Move cancelled")
        } else {
            m = control.copy_text(message, items[item_index].headline)
            if noticed.notice == .Picked { m += control.copy_text(message[m..message.len], ", picked up, position ") }
            if noticed.notice == .Moved { m += control.copy_text(message[m..message.len], ", moved to position ") }
            if noticed.notice == .Dropped { m += control.copy_text(message[m..message.len], ", dropped at position ") }
            m += control.write_i64(message[m..message.len], i64(noticed.target + 1usize))
            m += control.copy_text(message[m..message.len], " of ")
            m += control.write_i64(message[m..message.len], i64(n))
        }
        var live: widget.Semantics = zero
        live.role = 26u8
        live.label = message[0usize..m]
        live.live = 1u8
        let (quiet, quiet_error) = mem.alloc[widget.Node](a, 1usize)
        if quiet_error != ok { ret (zero, TooLarge) }
        quiet[0usize] = widget.box(0u64, control.sized_style(0.0, 0.0), zero)
        layers[l] = widget.semantics(0u64, live, style.defaults(), quiet[0usize..1usize])
        l += 1usize
        noticed.notice = .None
    }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, TooLarge) }
    column[0usize] = widget.stack(key, control.sized_style(width, f32(n) * tall), layers[0usize..l])
    var sem: widget.Semantics = zero
    sem.role = 10u8
    sem.label = label
    sem.row_count = u32(n)
    ret (widget.semantics(0u64, sem, style.defaults(), column[0usize..1usize]), ok)
}

// ---- looks3-e: the Windows property grid (v3's TcxVerticalGrid), measured from the live capture ----
// See e.ui.vgridlook for the geometry. Rows are 19 px (17 + two hairlines), category bands 22 px,
// names in Tahoma 11 px at the header's x + 16, values at the value cell's x + 1; the editors the
// source returns are laid over the painted cells (a plain text node draws the idle v3 cell). The
// selected row is the grid's focused one: blue header, white name, a dotted rectangle round its
// value cell. `options.height` (when larger than the content) is the grid's whole height.
// looks5-e: the shape of a row of the Windows property grid when it is not the plain 17 px one: its content height, up to two extra
// lines in its header cell and in its value cell (x from the grid's left edge, 0 for none) and the captions of its header cells
// (centred between the lines). An application sets the shapes before it builds the grid (a properties dialog's computed rows).
type PropertyShape = struct { height: f32, hs1: f32, hs2: f32, vs1: f32, vs2: f32, l1: str, l2: str, l3: str, tx1: f32, tx2: f32, tx3: f32, px1: f32, px2: f32, px3: f32, tile1: []const u32, tile2: []const u32, tile3: []const u32, tile_size: usize, tile_dy: f32 }
var property_shapes: [64]PropertyShape = zero

fn property_row_shape(index: usize, height: f32, hs1: f32, hs2: f32, vs1: f32, vs2: f32, l1: str, l2: str, l3: str) {
    if index < 64usize { property_shapes[index] = PropertyShape { height: height, hs1: hs1, hs2: hs2, vs1: vs1, vs2: vs2, l1: l1, l2: l2, l3: l3, tx1: 0.0, tx2: 0.0, tx3: 0.0, px1: 0.0, px2: 0.0, px3: 0.0, tile1: zero, tile2: zero, tile3: zero, tile_size: 0usize, tile_dy: 0.0 } }
}

// The application's own pictures (`size` square ARGB tiles, e.g. an image list's bitmaps) at the three header positions of a shaped row, in
// place of pixel strings: they draw over whatever the row's background is, `dy` below the row's top.
fn property_row_tiles(index: usize, x1: f32, t1: []const u32, x2: f32, t2: []const u32, x3: f32, t3: []const u32, size: usize, dy: f32) {
    if index < 64usize {
        property_shapes[index].tile_dy = dy
        property_shapes[index].px1 = x1
        property_shapes[index].px2 = x2
        property_shapes[index].px3 = x3
        property_shapes[index].tile1 = t1
        property_shapes[index].tile2 = t2
        property_shapes[index].tile3 = t3
        property_shapes[index].tile_size = size
    }
}

// looks13-r2: the left edges of the three header captions of a shaped row, where v3 draws them left-aligned after a picture (0 = centred)
fn property_row_text_x(index: usize, x1: f32, x2: f32, x3: f32) {
    if index < 64usize {
        property_shapes[index].tx1 = x1
        property_shapes[index].tx2 = x2
        property_shapes[index].tx3 = x3
    }
}

fn property_shapes_clear() {
    var at = 0usize
    while at < 64usize {
        property_shapes[at] = PropertyShape { height: 0.0, hs1: 0.0, hs2: 0.0, vs1: 0.0, vs2: 0.0, l1: "", l2: "", l3: "", tx1: 0.0, tx2: 0.0, tx3: 0.0, px1: 0.0, px2: 0.0, px3: 0.0, tile1: zero, tile2: zero, tile3: zero, tile_size: 0usize, tile_dy: 0.0 }
        at += 1usize
    }
}

fn windows_property_grid(a: *mem.Arena, key: widget.Key, t: *const control.Theme, label: str, source: PropertySource, collapsed: []const widget.Key, toggle: widget.Change[widget.Key], name_width: f32, width: f32, options: PropertyGridOptions) -> (widget.Node, err) {
    let total = source.count(source.ctx)
    if total > 256usize { ret (zero, TooLarge) }
    style.windows_dark_enter(t.tokens)
    let (tahoma, tahoma_error) = control.windows_tahoma_theme(a, t, 11.0)
    if tahoma_error != ok { ret (zero, tahoma_error) }
    let (segoe, segoe_error) = control.windows_segoe_theme(a, t, 11.0)
    if segoe_error != ok { ret (zero, segoe_error) }
    let needle = options.filter[0usize..options.filter_len]
    let (band_y, band_y_error) = mem.alloc[f32](a, total + 1usize)
    let (band_first, band_first_error) = mem.alloc[bool](a, total + 1usize)
    let (band_open, band_open_error) = mem.alloc[bool](a, total + 1usize)
    let (row_y, row_y_error) = mem.alloc[f32](a, total + 1usize)
    let (row_sel, row_sel_error) = mem.alloc[bool](a, total + 1usize)
    let (row_top, row_top_error) = mem.alloc[bool](a, total + 1usize)
    let (row_last, row_last_error) = mem.alloc[bool](a, total + 1usize)
    let (toggles, toggles_error) = mem.alloc[GroupToggle](a, total + 1usize)
    let (actions, actions_error) = mem.alloc[widget.Submit](a, total + 1usize)
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize * total + 2usize)
    let (row_h, row_h_error) = mem.alloc[f32](a, total + 1usize)
    let (row_hs1, row_hs1_error) = mem.alloc[f32](a, total + 1usize)
    let (row_hs2, row_hs2_error) = mem.alloc[f32](a, total + 1usize)
    let (row_vs1, row_vs1_error) = mem.alloc[f32](a, total + 1usize)
    let (row_vs2, row_vs2_error) = mem.alloc[f32](a, total + 1usize)
    if row_h_error != ok || row_hs1_error != ok || row_hs2_error != ok || row_vs1_error != ok || row_vs2_error != ok { ret (zero, TooLarge) }
    if band_y_error != ok || band_first_error != ok || band_open_error != ok || row_y_error != ok || row_sel_error != ok || row_top_error != ok || row_last_error != ok || toggles_error != ok || actions_error != ok || parts_error != ok { ret (zero, TooLarge) }
    var bands = 0usize
    var rows = 0usize
    var n = 1usize
    var cursor: f32 = 1.0
    let value_x = name_width + 3.0
    var i = 0usize
    while i < total {
        let head = source.property(source.ctx, i)
        var end = i
        while end < total && same_text(source.property(source.ctx, end).group, head.group) { end += 1usize }
        var matched = 0usize
        var r = i
        while r < end {
            if contains_folded(source.property(source.ctx, r).name, needle) { matched += 1usize }
            r += 1usize
        }
        if matched == 0usize {
            i = end
            continue
        }
        let group_key = property_group_key(head.group)
        let open = head.group.len == 0usize || !is_selected(collapsed, group_key)
        if head.group.len > 0usize {
            band_y[bands] = cursor
            band_first[bands] = bands == 0usize
            band_open[bands] = open
            // the band: a transparent press target over the painted one, then its caption
            toggles[bands] = GroupToggle { key: group_key, toggle: toggle }
            actions[bands] = widget.Submit { ctx: ctx_of(&toggles[bands]), invoke: group_toggle_fire }
            let heading_key = property_group_heading_key(key, head.group)
            let state = control.control_state(t, heading_key, true, false)
            var look = style.resolve(t.tokens, .Plain, state)
            look.background = paint.rgba(0.0, 0.0, 0.0, 0.0)
            look.border_width = 0.0
            look.opacity = 1.0
            look.radius = 0.0
            look.custom_padding = true
            look.padding = 0.0
            look.padding_y = 0.0
            look.min_height = 22.0
            look.min_width = width - 2.0
            var states = 0u32
            if open { states = accessibility.STATE_EXPANDED }
            let (header, header_error) = control.pressable_states(a, heading_key, t, 3u8, head.group, look, true, false, states, 0u32, 0u64, &actions[bands], widget.spacer(0u64, 1.0))
            if header_error != ok { ret (zero, header_error) }
            let (header_held, header_held_error) = mem.alloc[widget.Node](a, 1usize)
            if header_held_error != ok { ret (zero, TooLarge) }
            header_held[0usize] = header
            // the press area is the band alone: unbounded it reaches down over the rows
            var band_box = control.sized_style(width - 2.0, 22.0)
            band_box.overflow = .Clip
            let (banded, banded_error) = mem.alloc[widget.Node](a, 1usize)
            if banded_error != ok { ret (zero, TooLarge) }
            banded[0usize] = widget.box(0u64, band_box, header_held[0usize..1usize])
            parts[n] = widget.positioned(0u64, 1.0, cursor, style.defaults(), banded[0usize..1usize])
            n += 1usize
            var caption = control.text_options()
            caption.role = .BodyMedium
            caption.wrap = .None
            var band_ink = style.hex(0x6D6D6Du32)
            if style.windark_active() { band_ink = style.hex_raw(0xE0E0E0u32) }
            var band_face = &tahoma
            // round 43: the 1:1 capture's category captions are Segoe UI 11 (#6D6D6D), pixel for pixel
            if !style.windark_active() { band_face = &segoe }
            let (said, said_error) = control.colored_text(a, 0u64, head.group, band_face, caption, band_ink)
            if said_error != ok { ret (zero, said_error) }
            let (said_held, said_held_error) = mem.alloc[widget.Node](a, 1usize)
            if said_held_error != ok { ret (zero, TooLarge) }
            said_held[0usize] = said
            var said_y = cursor + 4.0
            var band_x: f32 = 19.0
            if !style.windark_active() { band_x = 18.0 }
            if !style.windark_active() { said_y = cursor + 3.0 }
            parts[n] = widget.positioned(0u64, band_x, said_y, control.sized_style(280.0, 15.0), said_held[0usize..1usize])
            n += 1usize
            // round 84: the focus rectangle on the chosen category's caption (Windows light, as the General pressed capture shows it)
            if !style.windark_active() && options.selected != 0u64 && options.selected == group_key {
                let (adv, fit, base, metrics_error) = control.run_metrics_faced(a, band_face, caption, head.group)
                if metrics_error != ok { ret (zero, metrics_error) }
                let (rect, rect_error) = looks_x84.dots_node(a, f32(i32(fit + 0.5)) + looks_x84.dots_pad_w(), 15.0)
                if rect_error != ok { ret (zero, rect_error) }
                parts[n] = widget.positioned(0u64, band_x + looks_x84.dots_dx(), said_y + looks_x84.dots_dy(), style.defaults(), control.mem_one_node(a, rect))
                n += 1usize
            }
            bands += 1usize
            cursor += 22.0
        }
        if open {
            cursor += 1.0
            var first_row = true
            var k = i
            while k < end {
                let p = source.property(source.ctx, k)
                if contains_folded(p.name, needle) {
                    var last = true
                    var later = k + 1usize
                    while later < end {
                        if contains_folded(source.property(source.ctx, later).name, needle) { last = false }
                        later += 1usize
                    }
                    let chosen = options.selected != 0u64 && p.key == options.selected
                    row_y[rows] = cursor
                    var rh: f32 = 17.0
                    var shape: PropertyShape = zero
                    if k < 64usize {
                        shape = property_shapes[k]
                        if shape.height > 0.0 { rh = shape.height }
                    }
                    row_h[rows] = rh
                    row_hs1[rows] = shape.hs1
                    row_hs2[rows] = shape.hs2
                    row_vs1[rows] = shape.vs1
                    row_vs2[rows] = shape.vs2
                    row_sel[rows] = chosen
                    row_top[rows] = first_row
                    row_last[rows] = last
                    var ink = style.hex(0x000000u32)
                    var nudge: f32 = 0.0
                    if chosen {
                        ink = style.hex_raw(0xFFFFFFu32)
                        nudge = 0.0
                    }
                    var line = control.text_options()
                    line.role = .BodyMedium
                    line.wrap = .None
                    line.max_lines = 1u32
                    line.ellipsis = "…"
                    // round 43: the focused row's caption is Segoe UI 11 in the 1:1 capture, the others' Tahoma
                    var name_face = &tahoma
                    if chosen && !style.windark_active() { name_face = &segoe }
                    let (name_node, name_error) = control.colored_text(a, 0u64, p.name, name_face, line, ink)
                    if name_error != ok { ret (zero, name_error) }
                    let (named, named_error) = mem.alloc[widget.Node](a, 1usize)
                    if named_error != ok { ret (zero, TooLarge) }
                    named[0usize] = name_node
                    var name_sem: widget.Semantics = zero
                    name_sem.role = 31u8
                    name_sem.label = p.name
                    name_sem.row = u32(k + 1usize)
                    name_sem.column = 1u32
                    var name_box = control.sized_style(name_width - 17.0, rh)
                    name_box.overflow = .Clip
                    let (name_flex, name_flex_error) = mem.alloc[widget.Node](a, 1usize)
                    if name_flex_error != ok { ret (zero, TooLarge) }
                    name_flex[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, name_box, named[0usize..1usize])
                    let (name_holder, name_holder_error) = mem.alloc[widget.Node](a, 1usize)
                    if name_holder_error != ok { ret (zero, TooLarge) }
                    name_holder[0usize] = widget.semantics(0u64, name_sem, style.defaults(), name_flex[0usize..1usize])
                    // the light grid's captions sit one pixel higher than the rows' fill: the 1:1 capture has them in the row's 18 px, ink from its second line
                    var name_y = cursor + nudge
                    if !style.windark_active() { name_y -= 1.0 }
                    let name_x = 31.0 + nudge
                    // the focused row's Segoe caption stands one pixel higher than the Tahoma ones
                    if chosen && !style.windark_active() { name_y -= 1.0 }
                    parts[n] = widget.positioned(0u64, name_x, name_y, style.defaults(), name_holder[0usize..1usize])
                    n += 1usize
                    if options.has_pick {
                        let (picking, picking_error) = mem.alloc[PropertyPick](a, 1usize)
                        if picking_error != ok { ret (zero, TooLarge) }
                        picking[0usize] = PropertyPick { key: p.key, pick: options.pick }
                        let (presses, presses_error) = mem.alloc[widget.Submit](a, 1usize)
                        if presses_error != ok { ret (zero, TooLarge) }
                        presses[0usize] = widget.Submit { ctx: mem.cast[*void](&picking[0usize]), invoke: property_pick_fire }
                        var over = control.sized_style(name_width, rh)
                        let (blank, blank_error) = mem.alloc[widget.Node](a, 1usize)
                        if blank_error != ok { ret (zero, TooLarge) }
                        blank[0usize] = widget.box(0u64, over, zero)
                        let hit_row = widget.region(key + 5000u64 + u64(k), widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&presses[0usize]), invoke: control.press_tap }, gestures: 1u8, enabled: true, focusable: false }, over, blank[0usize..1usize])
                        let (targets, targets_error) = mem.alloc[widget.Node](a, 1usize)
                        if targets_error != ok { ret (zero, TooLarge) }
                        targets[0usize] = hit_row
                        parts[n] = widget.positioned(0u64, 14.0, cursor, style.defaults(), targets[0usize..1usize])
                        n += 1usize
                    }
                    var editor: widget.Node = zero
                    let editor_error = source.editor(source.ctx, a, k, &editor)
                    if editor_error != ok { ret (zero, editor_error) }
                    let (valued, valued_error) = mem.alloc[widget.Node](a, 1usize)
                    if valued_error != ok { ret (zero, TooLarge) }
                    valued[0usize] = editor
                    var value_sem: widget.Semantics = zero
                    value_sem.role = 14u8
                    value_sem.label = p.name
                    value_sem.row = u32(k + 1usize)
                    value_sem.column = 2u32
                    var value_box = control.sized_style(control.max_zero(width - value_x - 2.0), rh)
                    // looks13-r2: the shaped Computed rows carry v3 bitmaps that cover the row's hairlines
                    if shape.height <= 0.0 { value_box.overflow = .Clip }
                    let (value_flex, value_flex_error) = mem.alloc[widget.Node](a, 1usize)
                    if value_flex_error != ok { ret (zero, TooLarge) }
                    value_flex[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, value_box, valued[0usize..1usize])
                    let (value_holder, value_holder_error) = mem.alloc[widget.Node](a, 1usize)
                    if value_holder_error != ok { ret (zero, TooLarge) }
                    value_holder[0usize] = widget.semantics(0u64, value_sem, style.defaults(), value_flex[0usize..1usize])
                    // round 43: the light grid's Segoe UI 11 value starts at the cell's second pixel and one line higher (the 1:1 capture)
                    var value_at_x = value_x + 2.0
                    var value_at_y = cursor - 1.0
                    if !style.windark_active() {
                        value_at_x = value_x + 1.0
                        value_at_y = cursor - 2.0
                    }
                    parts[n] = widget.positioned(0u64, value_at_x, value_at_y, style.defaults(), value_holder[0usize..1usize])
                    n += 1usize
                    // the captions of the header cells, each centred between the lines
                    var seg_from: f32 = 15.0
                    var seg_at = 0usize
                    while seg_at < 3usize {
                        var seg_to: f32 = name_width + 1.0
                        var seg_text = shape.l1
                        if seg_at == 0usize && shape.hs1 > 0.0 { seg_to = shape.hs1 }
                        if seg_at == 1usize {
                            seg_text = shape.l2
                            if shape.hs2 > 0.0 { seg_to = shape.hs2 }
                        }
                        if seg_at == 2usize { seg_text = shape.l3 }
                        if seg_text.len > 0usize {
                            let (seg_node, seg_error) = control.colored_text(a, 0u64, seg_text, &tahoma, line, ink)
                            if seg_error != ok { ret (zero, seg_error) }
                            let (seg_held, seg_held_error) = mem.alloc[widget.Node](a, 1usize)
                            if seg_held_error != ok { ret (zero, TooLarge) }
                            seg_held[0usize] = seg_node
                            var seg_box = control.sized_style(seg_to - seg_from, rh)
                            seg_box.overflow = .Clip
                            var tx = shape.tx1
                            if seg_at == 1usize { tx = shape.tx2 }
                            if seg_at == 2usize { tx = shape.tx3 }
                            if tx > 0.0 {
                                seg_box = control.sized_style(seg_to - tx, rh)
                                seg_box.overflow = .Clip
                                parts[n] = widget.positioned(0u64, tx, cursor, style.defaults(), one_node(a, widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, seg_box, seg_held[0usize..1usize])))
                            } else {
                                parts[n] = widget.positioned(0u64, seg_from, cursor, style.defaults(), one_node(a, widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, seg_box, seg_held[0usize..1usize])))
                            }
                            n += 1usize
                        }
                        seg_from = seg_to + 2.0
                        seg_at += 1usize
                    }
                    if shape.tile_size > 0usize {
                        var tile_at = 0usize
                        while tile_at < 3usize {
                            var tile = shape.tile1
                            var tile_x = shape.px1
                            if tile_at == 1usize {
                                tile = shape.tile2
                                tile_x = shape.px2
                            }
                            if tile_at == 2usize {
                                tile = shape.tile3
                                tile_x = shape.px3
                            }
                            if tile.len >= shape.tile_size * shape.tile_size {
                                let (tile_view, tile_error) = wintile.tile_node(a, shape.tile_size, shape.tile_size, tile[0usize..shape.tile_size * shape.tile_size])
                                if tile_error != ok { ret (zero, tile_error) }
                                parts[n] = widget.positioned(0u64, tile_x, cursor + shape.tile_dy, style.defaults(), one_node(a, tile_view))
                                n += 1usize
                            }
                            tile_at += 1usize
                        }
                    }
                    rows += 1usize
                    cursor += rh + 2.0
                    first_row = false
                }
                k += 1usize
            }
            if !first_row { cursor -= 1.0 }
        }
        i = end
    }
    var height = cursor + 1.0
    if options.height > height { height = options.height }
    let (frame, frame_error) = vg.node(a, vg.Frame { width: width, height: height, bands: band_y[0usize..bands], firsts: band_first[0usize..bands], opens: band_open[0usize..bands], rows: row_y[0usize..rows], selected: row_sel[0usize..rows], tops: row_top[0usize..rows], lasts: row_last[0usize..rows], name_width: name_width, stops: zero, heights: row_h[0usize..rows], hs1: row_hs1[0usize..rows], hs2: row_hs2[0usize..rows], vs1: row_vs1[0usize..rows], vs2: row_vs2[0usize..rows] })
    if frame_error != ok { ret (zero, frame_error) }
    parts[0usize] = frame
    let (root, root_error) = mem.alloc[widget.Node](a, 1usize)
    if root_error != ok { ret (zero, TooLarge) }
    root[0usize] = widget.stack(key, control.sized_style(width, height), parts[0usize..n])
    var sem: widget.Semantics = zero
    sem.role = 12u8
    sem.label = label
    sem.row_count = u32(total)
    sem.column_count = 2u32
    ret (widget.semantics(0u64, sem, style.defaults(), root[0usize..1usize]), ok)
}
// ---- end looks3-e ------------------------------------------------------------------------------

// looks4-e: one node as a slice.
fn one_node(a: *mem.Arena, node: widget.Node) -> []widget.Node {
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret zero }
    held[0usize] = node
    ret held[0usize..1usize]
}

// looks4-e: whether row `index` of a measured-look table is a white one (the zebra's odd rows).
fn fill_is_light(look: TableLook, index: usize) -> bool { ret index % 2usize == 1usize }

// One node as a slice, in the arena.
fn mem_one_of(a: *mem.Arena, node: widget.Node) -> []const widget.Node {
    let (nodes, nodes_error) = mem.alloc[widget.Node](a, 1usize)
    if nodes_error != ok { ret zero }
    nodes[0usize] = node
    ret nodes[0usize..1usize]
}

// ---- the Linux look, tree view and column view (worker l4, round 20) -------------------------------------------------------
// libadwaita 1.5 / GTK 4.14 tree view in a framed scrolled window: a 30 high header (the titles at 40 % of the foreground)
// over a 1 px rule that skips the pixel where the second column starts, rows 23 high, the disclosure arrow 12 wide at 4 px.
fn linux_dim(t: *const control.Theme) -> paint.Color {
    let ink = style.color(t.tokens, .OnSurface)
    ret paint.Color { red: ink.red, green: ink.green, blue: ink.blue, alpha: ink.alpha * 0.4 }
}

// The disclosure arrow in a 23 wide holder: the icon theme's pan-down (pan-end when shut) at 17 px, 2 px from the holder's start and
// centred on the row, as GTK sizes its expander (fitted: the capture's triangle spans 12.7 x 6.3 px), the foreground at 70 %.
fn linux_expander(a: *mem.Arena, t: *const control.Theme, open: bool, tall: f32) -> (widget.Node, err) {
    let ink = style.color(t.tokens, .OnSurface)
    let tint = paint.Color { red: ink.red, green: ink.green, blue: ink.blue, alpha: ink.alpha * 0.7 }
    var svg = adwicon.pan_down()
    if !open { svg = adwicon.pan_end() }
    let (tri, tri_error) = adwicon.icon(a, svg, tint, 17.0)
    if tri_error != ok { ret (zero, tri_error) }
    var holder = control.sized_style(22.0, tall)
    holder.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: (tall - 17.0) * 0.5 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
    ret (widget.box(0u64, holder, one_node(a, tri)), ok)
}

// The header: a cell per column (a tap sorts, a drag reorders, as the generic header does) and the rule under them.
fn linux_tree_header(a: *mem.Arena, key: widget.Key, t: *const control.Theme, columns: []const Column, sort_column: usize, sort: widget.Change[usize], reorder: widget.Change[Reorder], ruled: bool, pad: f32) -> (widget.Node, err) {
    let (cells, cells_error) = mem.alloc[widget.Node](a, columns.len)
    if cells_error != ok { ret (zero, TooLarge) }
    let (drags, drags_error) = mem.alloc[HeaderDrag](a, columns.len)
    if drags_error != ok { ret (zero, TooLarge) }
    let (rules, rules_error) = mem.alloc[widget.Node](a, 2usize * columns.len)
    if rules_error != ok { ret (zero, TooLarge) }
    var rule_n = 0usize
    var i = 0usize
    while i < columns.len {
        let header_key = key + 1u64 + 2u64 * u64(i)
        drags[i] = HeaderDrag { runtime: t.runtime, column: i, sort: sort, reorder: reorder }
        var caption = control.text_options()
        caption.role = .Label
        caption.size = 12.0
        caption.wrap = .None
        caption.max_lines = 1u32
        // GTK sets a column header a fraction of a pixel off the grid (round 24)
        var off_grid = control.Theme { tokens: t.tokens, fonts: t.fonts, language: "pnfr", runtime: t.runtime }
        let (title, title_error) = control.colored_text(a, 0u64, columns[i].title, &off_grid, caption, linux_dim(t))
        if title_error != ok { ret (zero, title_error) }
        var head_style = control.sized_style(columns[i].width, 30.0)
        head_style.padding = style.EdgeLengths { left: style.Length { Px: pad + control.if_else(ruled, -1.0, 0.0) + control.if_else(i > 0usize, control.if_else(ruled, 1.0, -1.0), 0.0) }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 4.0 }, bottom: style.Length { Px: control.if_else(ruled, 1.7, 1.4) } }
        head_style.overflow = .Clip
        control.focus_look(t)
        let inside = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, control.sized_style(control.max_zero(columns[i].width - pad - 4.0), control.if_else(ruled, 30.0, 28.3)), one_node(a, title))
        let tapped = widget.region(header_key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&drags[i]), invoke: header_gesture }, gestures: 1u8 | 2u8 | 4u8 | 8u8, enabled: true, focusable: true }, head_style, one_node(a, inside))
        var sem: widget.Semantics = zero
        sem.role = 32u8
        sem.label = columns[i].title
        sem.column = u32(i + 1usize)
        sem.column_count = u32(columns.len)
        sem.actions = accessibility.ACTION_PRESS
        sem.on_action = widget.Change[u32] { ctx: ctx_of(&drags[i]), invoke: header_action }
        if i == sort_column { sem.states = accessibility.STATE_SELECTED }
        cells[i] = widget.semantics(0u64, sem, style.defaults(), one_node(a, tapped))
        // the rule under the cell; a column after the first starts it one pixel late
        var rule_width = columns[i].width
        if i > 0usize {
            rules[rule_n] = widget.box(0u64, control.sized_style(1.0, 1.0), zero)
            rule_n += 1usize
            rule_width -= 1.0
        }
        var line = control.sized_style(rule_width, 1.0)
        line.background = paint.Brush { Solid: control.linux_rule_edge_for(t) }
        rules[rule_n] = widget.box(0u64, line, zero)
        rule_n += 1usize
        i += 1usize
    }
    let head_row = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), cells[0usize..columns.len])
    if !ruled { ret (head_row, ok) }
    let under = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), rules[0usize..rule_n])
    let (both, both_error) = mem.alloc[widget.Node](a, 2usize)
    if both_error != ok { ret (zero, TooLarge) }
    both[0usize] = head_row
    both[1usize] = under
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), both[0usize..2usize]), ok)
}

// A row of the Linux tree: the cells at their columns' widths (the first runs its own indent, the others start 4 px in), the fill of
// a chosen or hovered boxed-list row over all of it.
fn linux_tree_row(a: *mem.Arena, t: *const control.Theme, columns: []const Column, cells: []const widget.Node, row_key: widget.Key, extent: f32, selected: bool, pick: widget.Change[widget.Key], double: widget.Change[widget.Key], has_double: bool, first_pad: f32, other_pad: f32, lift: f32) -> (widget.Node, err) {
    let (boxed, boxed_error) = mem.alloc[widget.Node](a, columns.len)
    if boxed_error != ok { ret (zero, TooLarge) }
    var total: f32 = 0.0
    var c = 0usize
    while c < columns.len {
        var cell_style = control.sized_style(columns[c].width, extent)
        cell_style.overflow = .Clip
        var side = first_pad
        if c > 0usize { side = other_pad }
        if side > 0.0 || lift > 0.0 { cell_style.padding = style.EdgeLengths { left: style.Length { Px: side }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 4.0 }, bottom: style.Length { Px: 2.0 * lift } } }
        var sem: widget.Semantics = zero
        sem.role = 14u8
        sem.label = columns[c].title
        sem.column = u32(c + 1usize)
        boxed[c] = widget.semantics(0u64, sem, style.defaults(), one_node(a, widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Center, cross: .Start, gap: 0.0 }, cell_style, one_node(a, cells[c]))))
        total += columns[c].width
        c += 1usize
    }
    let (picks, picks_error) = mem.alloc[RowPick](a, 1usize)
    if picks_error != ok { ret (zero, TooLarge) }
    picks[0usize] = RowPick { key: row_key, pick: pick, double: double, has_double: has_double, runtime: zero, drag: 0u64, dropped: zero, has_drop: false }
    let state = control.control_state(t, row_key, true, selected)
    var row_style = control.sized_style(total, extent)
    row_style.background = paint.Brush { Solid: control.linux_row_fill(t, state, selected) }
    control.focus_look(t)
    let line = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, style.defaults(), boxed[0usize..columns.len])
    ret (widget.region(row_key, widget.Region { gesture: widget.GestureAction { ctx: ctx_of(&picks[0usize]), invoke: row_pick_gesture }, gestures: 5u8, enabled: true, focusable: true }, row_style, one_node(a, line)), ok)
}
// ---- end the Linux look, tree view (worker l4) -------------------------------------------------------------------------

// ---- the Linux look, preferences group and action rows (worker l4, round 20) ------------------------------------------------------
// libadwaita 1.5 AdwPreferencesGroup / AdwActionRow: an optional heading (bold) and description (dim) over a boxed list card of 54 px
// rows under 1 px rules. A row is its title (and subtitle, 12 px at 55 % of the foreground) 14 px in; a switch row ends in the
// switch (46 x 26, 14 from the edge), an entry row shows its placeholder in the dim ink and an edit pencil, a combo row its value
// and a down arrow. Kinds: 0 action row, 1 switch (on), 2 switch (off), 3 entry row, 4 combo row.
type LinuxRow = struct { title: str, subtitle: str, kind: u8, value: str }

fn linux_dim_for(t: *const control.Theme, share: f32) -> paint.Color {
    let ink = style.color(t.tokens, .OnSurface)
    ret paint.Color { red: ink.red, green: ink.green, blue: ink.blue, alpha: ink.alpha * share }
}

fn linux_row_text(a: *mem.Arena, t: *const control.Theme, words: str, size: f32, ink: paint.Color) -> (widget.Node, err) {
    var caption = control.text_options()
    caption.role = .BodyMedium
    caption.wrap = .None
    caption.size = size
    let (node, node_error) = control.colored_text(a, 0u64, words, t, caption, ink)
    ret (node, node_error)
}

// The same set a fraction of a pixel off the grid (an entry row's floating title, round 24).
fn linux_row_text_off_grid(a: *mem.Arena, t: *const control.Theme, words: str, size: f32, ink: paint.Color) -> (widget.Node, err) {
    let off_grid = control.Theme { tokens: t.tokens, fonts: t.fonts, language: "pnfr", runtime: t.runtime }
    let (node, node_error) = linux_row_text(a, &off_grid, words, size, ink)
    ret (node, node_error)
}

fn linux_rows_row(a: *mem.Arena, key: widget.Key, t: *const control.Theme, spec: LinuxRow, width: f32, action: *const widget.Submit) -> (widget.Node, err) {
    let dark = t.tokens.palette == .Dark
    let state = control.control_state(t, key, true, false)
    var fill = control.linux_row_fill(t, state, false)
    let ink = style.color(t.tokens, .OnSurface)
    var title_ink = ink
    if spec.kind == 3u8 { title_ink = linux_dim_for(t, 0.55) }
    var title: widget.Node = zero
    var title_error: err = ok
    if spec.kind == 3u8 {
        let (floating, floating_error) = linux_row_text_off_grid(a, t, spec.title, 14.667, title_ink)
        title = floating
        title_error = floating_error
    } else {
        let (plain, plain_error) = linux_row_text(a, t, spec.title, 14.667, title_ink)
        title = plain
        title_error = plain_error
    }
    if title_error != ok { ret (zero, title_error) }
    let flat = style.Length { Px: 0.0 }
    var left = style.defaults()
    left.padding = style.EdgeLengths { left: style.Length { Px: 14.0 }, top: flat, right: flat, bottom: flat }
    left.width = style.Length { Px: width - 70.0 }
    left.height = style.Length { Px: 54.0 }
    var texts = title
    if spec.subtitle.len > 0usize {
        let (sub, sub_error) = linux_row_text(a, t, spec.subtitle, 12.223, linux_dim_for(t, 0.55))
        if sub_error != ok { ret (zero, sub_error) }
        let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
        if pair_error != ok { ret (zero, TooLarge) }
        pair[0usize] = widget.padded(0u64, 0.0, 8.0, 0.0, 0.0, style.defaults(), one_node(a, title))
        pair[1usize] = widget.padded(0u64, 0.0, 3.0, 0.0, 0.0, style.defaults(), one_node(a, sub))
        texts = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), pair[0usize..2usize])
    }
    var lead_main: ui_layout.MainAlign = .Start
    var lead_cross: ui_layout.CrossAlign = .Start
    if spec.subtitle.len == 0usize { lead_cross = .Center }
    if spec.kind >= 1u8 { left.padding.bottom = style.Length { Px: control.if_else(spec.kind == 3u8, 0.2, 2.0) } }
    let lead = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: lead_main, cross: lead_cross, gap: 0.0 }, left, one_node(a, texts))
    // the trailing part
    var trail: widget.Node = widget.box(0u64, control.sized_style(0.0, 0.0), zero)
    if spec.kind == 1u8 || spec.kind == 2u8 {
        let (track, track_error) = linux_switch(a, t, spec.kind == 1u8)
        if track_error != ok { ret (zero, track_error) }
        trail = track
    }
    if spec.kind == 3u8 {
        let (pencil, pencil_error) = adwicon.icon(a, adwicon.document_edit(), ink, 16.0)
        if pencil_error != ok { ret (zero, pencil_error) }
        trail = pencil
    }
    if spec.kind == 4u8 {
        let (value, value_error) = linux_row_text(a, t, spec.value, 14.667, ink)
        if value_error != ok { ret (zero, value_error) }
        let (arrow, arrow_error) = adwicon.icon(a, adwicon.pan_down(), ink, 16.0)
        if arrow_error != ok { ret (zero, arrow_error) }
        let (both, both_error) = mem.alloc[widget.Node](a, 2usize)
        if both_error != ok { ret (zero, TooLarge) }
        both[0usize] = value
        both[1usize] = widget.padded(0u64, 0.0, 2.0, 0.0, 0.0, style.defaults(), one_node(a, arrow))
        trail = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 8.0 }, style.defaults(), both[0usize..2usize])
    }
    var trail_style = style.defaults()
    trail_style.height = style.Length { Px: 54.0 }
    trail_style.padding = style.EdgeLengths { left: flat, top: style.Length { Px: control.if_else(spec.kind == 1u8, 2.0, 0.0) }, right: style.Length { Px: control.if_else(spec.kind == 3u8, 23.0, 14.0) }, bottom: style.Length { Px: control.if_else(spec.kind == 4u8, 2.0, 0.0) } }
    let ends = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, trail_style, one_node(a, trail))
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, TooLarge) }
    parts[0usize] = lead
    parts[1usize] = widget.spacer(0u64, 1.0)
    parts[2usize] = ends
    var line_style = control.sized_style(width, 54.0)
    line_style.background = paint.Brush { Solid: fill }
    let line = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, line_style, parts[0usize..3usize])
    let _ = dark
    ret (widget.region(key, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](action), invoke: control.press_tap }, gestures: 1u8 | 4u8, enabled: true, focusable: true }, control.sized_style(width, 54.0), one_node(a, line)), ok)
}

// An AdwSwitch, 46 x 28 with its shadow: a track and a knob, with the knob's shade between them when on.
fn linux_switch(a: *mem.Arena, t: *const control.Theme, on: bool) -> (widget.Node, err) {
    var track = control.sized_style(46.0, 26.0)
    track.radius = 13.0
    var knob = control.sized_style(20.0, 20.0)
    knob.radius = 10.0
    knob.background = paint.Brush { Solid: style.hex_raw(0xFFFFFFu32) }
    var knob_x: f32 = 3.0
    if on {
        track.background = paint.Brush { Solid: style.color(t.tokens, .Primary) }
        knob_x = 23.0
    } else {
        track.background = paint.Brush { Solid: control.with_alpha(style.color(t.tokens, .OnSurface), 0.15) }
        if t.tokens.palette == .Dark { knob.background = paint.Brush { Solid: style.hex_raw(0xFFFFFFu32) } }
    }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 3usize)
    if layers_error != ok { ret (zero, TooLarge) }
    layers[0usize] = widget.box(0u64, track, zero)
    if !on {
        layers[1usize] = widget.positioned(0u64, knob_x, 3.0, style.defaults(), one_node(a, widget.box(0u64, knob, zero)))
        ret (widget.stack(0u64, control.sized_style(46.0, 26.0), layers[0usize..2usize]), ok)
    }
    let (shade, shade_error) = linux_card.switch_shade_node(a)
    if shade_error != ok { ret (zero, shade_error) }
    layers[1usize] = shade
    layers[2usize] = widget.positioned(0u64, knob_x, 3.0, style.defaults(), one_node(a, widget.box(0u64, knob, zero)))
    ret (widget.stack(0u64, control.sized_style(46.0, 28.0), layers[0usize..3usize]), ok)
}

// The group: heading and description (when given) over the card of `rows`; each row keyed `key + 1 + index`, firing its action.
fn linux_rows(a: *mem.Arena, key: widget.Key, t: *const control.Theme, heading: str, description: str, rows: []const LinuxRow, actions: []const widget.Submit, width: f32) -> (widget.Node, err) {
    if actions.len != rows.len { ret (zero, TooLarge) }
    let (items, items_error) = mem.alloc[widget.Node](a, rows.len)
    if items_error != ok { ret (zero, TooLarge) }
    var i = 0usize
    while i < rows.len {
        let (row_node, row_error) = linux_rows_row(a, key + 1u64 + u64(i), t, rows[i], width, &actions[i])
        if row_error != ok { ret (zero, row_error) }
        if i == 0usize {
            items[i] = row_node
        } else {
            var rule = control.sized_style(width, 1.0)
            rule.background = paint.Brush { Solid: control.linux_rule_for(t) }
            let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
            if pair_error != ok { ret (zero, TooLarge) }
            pair[0usize] = widget.box(0u64, rule, zero)
            pair[1usize] = row_node
            items[i] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, control.sized_style(width, 55.0), pair[0usize..2usize])
        }
        i += 1usize
    }
    var total: f32 = 54.0
    if rows.len > 0usize { total = f32(rows.len) * 54.0 + f32(rows.len - 1usize) }
    var face = control.sized_style(width, total)
    face.background = paint.Brush { Solid: control.linux_card_fill(t) }
    face.radius = 12.0
    face.overflow = .Clip
    let stacked = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, face, items[0usize..rows.len])
    let (corners, corners_error) = linux_card.corners_node(a, width, total, t.tokens.palette == .Dark)
    if corners_error != ok { ret (zero, corners_error) }
    let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
    if pair_error != ok { ret (zero, TooLarge) }
    pair[0usize] = stacked
    pair[1usize] = corners
    let boxed = widget.stack(0u64, control.sized_style(width, total), pair[0usize..2usize])
    if heading.len == 0usize { ret (boxed, ok) }
    var heavy = control.text_options()
    heavy.role = .Label
    heavy.wrap = .None
    let (bold, bold_error) = control.colored_text(a, 0u64, heading, t, heavy, style.color(t.tokens, .OnSurface))
    if bold_error != ok { ret (zero, bold_error) }
    let (blocks, blocks_error) = mem.alloc[widget.Node](a, 5usize)
    if blocks_error != ok { ret (zero, TooLarge) }
    var count = 0usize
    blocks[count] = widget.padded(0u64, 0.0, 0.0, 0.0, 0.0, control.sized_style(width, 21.0), one_node(a, bold))
    count += 1usize
    if description.len > 0usize {
        let (note, note_error) = linux_row_text(a, t, description, 14.667, linux_dim_for(t, 0.55))
        if note_error != ok { ret (zero, note_error) }
        blocks[count] = widget.padded(0u64, 0.0, 4.0, 0.0, 0.0, control.sized_style(width, 31.0), one_node(a, note))
        count += 1usize
    }
    let (glow, glow_error) = linux_card.top_glow_node(a, width, t.tokens.palette == .Dark)
    if glow_error != ok { ret (zero, glow_error) }
    blocks[count] = glow
    count += 1usize
    blocks[count] = boxed
    count += 1usize
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, width_only(width), blocks[0usize..count]), ok)
}
// ---- end the Linux look, rows (worker l4) ------------------------------------------------------------------------------------

fn width_only(width: f32) -> style.Style {
    var s = style.defaults()
    s.width = style.Length { Px: width }
    ret s
}
