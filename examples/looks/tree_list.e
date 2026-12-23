// The tree list (TcxTreeList) under every look: docs/ui/looks/<look>/tree_list.png.
// Run from the repository root; see docs/ui/looks-howto.md.
//
// Left: v3's Filter dialog list (tlAbilities in the Blocks / Formats / Editions page) as the live
// 100 % capture shows it: columns Abbr., ES, Block/Edition, Released, a plus box and an unchecked
// check box on every top-level node, rows 17 px, node names in their own colours, the first row
// selected (the control is not focused: the inactive cream selection). Reference:
// ref/windows/tree_list.png, cropped from dialogs/search-filter-top@1x.png at (21, 88), 305 x 319
// (the capture's 16 px scroll bar column is not part of the table here). Right: a three level tree
// with one column, branches open and shut, for the other looks.

use e.mem
use e.ui.collection
use e.gfx.paint
use e.ui.control
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.gridlook as gl
use e.ui.looks
use e.ui.looks_x85
use e.ui.widget
use e.ui.wintile
use mtg.filtertree as ft
use mtg.setsymbols

type Flags = struct { checked: bool, expanded: bool, part: usize }
var flags: Flags = zero

fn filter_with(a: *mem.Arena, t: *const control.Theme, key: widget.Key, focus_two: bool) -> (widget.Node, err) {
    ft.set_state(flags.checked, flags.expanded)
    let (node, node_error) = ft.filter_list(a, t, key, focus_two)
    ret (node, node_error)
}

fn none_of(ctx: *void, parent: widget.Key) -> usize { ret 0usize }

// The Conditional Formatting Rules Manager's list (view-conditional-formatting@1x.png): no rules,
// five columns, a TcxGrid-style frame (1 px #828790, #A7AAB0 over #D5D7DA at the top). Reference:
// ref/windows/tree_list_rules.png, 664 x 257.
fn rules_list(a: *mem.Arena, t: *const control.Theme, key: widget.Key) -> (widget.Node, err) {
    let (tahoma, tahoma_error) = control.windows_tahoma_theme(a, t, 11.0)
    if tahoma_error != ok { ret (zero, tahoma_error) }
    let (copies, copies_error) = mem.alloc[control.Theme](a, 1usize)
    if copies_error != ok { ret (zero, copies_error) }
    copies[0usize] = tahoma
    let (columns, columns_error) = mem.alloc[collection.Column](a, 5usize)
    if columns_error != ok { ret (zero, columns_error) }
    columns[0usize] = collection.Column { title: "Rule (applied in order shown)", width: rules_w(t, 257.0, 256.0) }
    columns[1usize] = collection.Column { title: "Format", width: 105.0 }
    columns[2usize] = collection.Column { title: "Applies to", width: 103.0 }
    columns[3usize] = collection.Column { title: "Apply to the record", width: 112.0 }
    columns[4usize] = collection.Column { title: "Stop If True", width: rules_w(t, 85.0, 86.0) }
    var held = t
    if t.tokens.profile == .Windows { held = &copies[0usize] }
    let source = collection.TreeSource { ctx: mem.cast[*void](held), count: none_of, key: ft.key_of, has_children: ft.has_children, build: ft.build_row }
    let cells = collection.CellSource { ctx: mem.cast[*void](held), cell: ft.build_cell }
    var none: []const widget.Key = zero
    var options: collection.TreeOptions = zero
    options.height = 237.0
    let (node, node_error) = collection.tree_table_with(a, key, held, "Rules", columns[0usize..5usize], source, cells, none, none, widget.Change[widget.Key] { ctx: zero, invoke: noop_key }, widget.Change[widget.Key] { ctx: zero, invoke: noop_key }, 99usize, false, widget.Change[usize] { ctx: zero, invoke: ft.noop_sort }, widget.Change[collection.Reorder] { ctx: zero, invoke: ft.noop_reorder }, widget.Change[collection.ColumnResize] { ctx: zero, invoke: ft.noop_resize }, 17.0, options)
    if node_error != ok { ret (zero, node_error) }
    // the frame
    if t.tokens.profile == .Windows {
        let (held_nodes, held_error) = mem.alloc[widget.Node](a, 3usize)
        if held_error != ok { ret (zero, held_error) }
        var top_b = looks.size_style(662.0, 1.0)
        top_b.background = paint.Brush { Solid: gl.rgb(0xD5D7DAu32) }
        held_nodes[0usize] = widget.box(0u64, top_b, zero)
        held_nodes[1usize] = node
        var inner = looks.size_style(662.0, 255.0)
        inner.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
        let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
        if column_error != ok { ret (zero, column_error) }
        let (stacked, stacked_error) = mem.alloc[widget.Node](a, 2usize)
        if stacked_error != ok { ret (zero, stacked_error) }
        stacked[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, inner, held_nodes[0usize..2usize])
        // the live list draws no line at the last column's right edge: a white pixel column over ours
        var cover = looks.size_style(1.0, 253.0)
        cover.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
        cover.margin = style.EdgeLengths { left: style.Length { Px: 661.0 }, top: style.Length { Px: 2.0 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
        stacked[1usize] = widget.box(0u64, cover, zero)
        column[0usize] = widget.stack(0u64, style.defaults(), stacked[0usize..2usize])
        // looks11-g1: the live frame: a #A7AAB0 top row over the corners, #828790 sides, #ABAFB5 foot
        var wrap = looks.size_style(664.0, 255.0)
        wrap.background = paint.Brush { Solid: gl.rgb(0x828790u32) }
        wrap.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 0.0 } }
        let (sides, sides_error) = mem.alloc[widget.Node](a, 3usize)
        if sides_error != ok { ret (zero, sides_error) }
        var top_row = looks.size_style(664.0, 1.0)
        top_row.background = paint.Brush { Solid: gl.rgb(0xA7AAB0u32) }
        sides[0usize] = widget.box(0u64, top_row, zero)
        sides[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, wrap, column[0usize..1usize])
        var foot = looks.size_style(664.0, 257.0)
        foot.background = paint.Brush { Solid: gl.rgb(0xABAFB5u32) }
        ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, foot, sides[0usize..2usize]), ok)
    }
    // the frame
    let (held_nodes, held_error) = mem.alloc[widget.Node](a, 3usize)
    if held_error != ok { ret (zero, held_error) }
    var top_a = looks.size_style(662.0, 1.0)
    top_a.background = paint.Brush { Solid: gl.rgb(0xA7AAB0u32) }
    var top_b = looks.size_style(662.0, 1.0)
    top_b.background = paint.Brush { Solid: gl.rgb(0xD5D7DAu32) }
    // Neper dark: the frame is the palette's frame ink, not the Windows greys
    if t.tokens.profile == .Neper && t.tokens.palette == .Dark { top_a.background = paint.Brush { Solid: style.frame_ink(t.tokens) } }
    held_nodes[0usize] = widget.box(0u64, top_a, zero)
    held_nodes[1usize] = widget.box(0u64, top_b, zero)
    held_nodes[2usize] = node
    var inner = looks.size_style(662.0, 256.0)
    inner.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    let (column, column_error) = mem.alloc[widget.Node](a, 1usize)
    if column_error != ok { ret (zero, column_error) }
    column[0usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, inner, held_nodes[0usize..3usize])
    var wrap = looks.size_style(664.0, 257.0)
    wrap.background = paint.Brush { Solid: gl.rgb(0x828790u32) }
    if t.tokens.profile == .Neper && t.tokens.palette == .Dark { wrap.background = paint.Brush { Solid: style.frame_ink(t.tokens) } }
    wrap.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, wrap, column[0usize..1usize]), ok)
}

fn noop_key(ctx: *void, value: widget.Key) -> err { ret ok }

fn build(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    let (left, left_error) = filter_with(a, t, 1000u64, false)
    if left_error != ok { ret (0usize, left_error) }
    cells[0usize] = looks.Cell { caption: "Filter dialog list: Abbr., ES, Block/Edition, Released", node: left, drive: .None }
    ret (1usize, ok)
}

fn build_rules(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    let (right, right_error) = rules_list(a, t, 2000u64)
    if right_error != ok { ret (0usize, right_error) }
    cells[0usize] = looks.Cell { caption: "Conditional Formatting Rules list (empty)", node: right, drive: .None }
    ret (1usize, ok)
}

// looks5-e: Core Sets open (its sixteen editions, checked) and selected, with the expander pressed and with the bar's thumb
// pressed (states/tree-list-expander-pressed-filter and scroll-bar-thumb-pressed-filter-tree, 305 x 319 at (21, 88))
fn build_expanded(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    var k = 0usize
    while k < 2usize {
        let (node, node_error) = filter_with(a, t, u64(1000 + k * 10000), false)
        if node_error != ok { ret (0usize, node_error) }
        var drive: looks.Drive = .Focus
        var caption = "Expander pressed (Core Sets)"
        looks.aim(k, 0.0, 45.0 - 159.5)
        if k == 1usize {
            caption = "Scroll thumb pressed"
            drive = .Press
            looks.aim(k, 297.0 - 152.5, 70.0 - 159.5)
        }
        cells[k] = looks.Cell { caption: caption, node: node, drive: drive }
        k += 1usize
    }
    ret (2usize, ok)
}

// looks5-e: the hover captures of the Filter tree (states/hover-scroll-bar-thumb-filter-tree, -track-filter-tree,
// hover-tree-list-checkbox-filter, -expander-filter, -row-filter; the last three are pixel-identical to rest in v3): the pointer
// over the bar's thumb, the bar's track, a node's check box, its expander and a row. `tree_list.exe h0` and `h1` (two sheets).
fn build_hover(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    var k = 0usize
    while k < 3usize {
        let which = flags.part * 3usize + k
        if which >= 5usize { break }
        let (node, node_error) = filter_with(a, t, u64(1000 + k * 10000), false)
        if node_error != ok { ret (0usize, node_error) }
        var px: f32 = 297.0
        var py: f32 = 100.0
        var caption = "Hover: scroll thumb"
        if which == 1usize {
            py = 270.0
            caption = "Hover: scroll track"
        }
        if which == 2usize {
            px = 23.0
            py = 28.0
            caption = "Hover: check box"
        }
        if which == 3usize {
            px = 7.0
            py = 28.0
            caption = "Hover: expander"
        }
        if which == 4usize {
            px = 150.0
            py = 100.0
            caption = "Hover: a row"
        }
        looks.aim(k, px - 152.5, py - 159.5)
        cells[k] = looks.Cell { caption: caption, node: node, drive: .Hover }
        k += 1usize
    }
    var count = 3usize
    if flags.part == 1usize { count = 2usize }
    ret (count, ok)
}

fn main(a: *mem.Arena, args: []str) -> err {
    if args.len > 1usize && args[1usize][0usize] == 104u8 {
        // `tree_list.exe h0` / `h1`: the hover sheets
        flags.part = usize(args[1usize][1usize] - 48u8)
        var name = "tree_list_hover"
        var count = 3usize
        if flags.part == 1usize {
            name = "tree_list_hover2"
            count = 2usize
        }
        let hover = looks.Sheet { name: name, cells: count, columns: 3usize, cell_w: 305.0, cell_h: 319.0, ctx: zero, build: build_hover }
        ret looks.run_all(a, &hover)
    }
    // `tree_list.exe states` renders the two state sheets (the arena holds only so many sheets)
    if args.len > 1usize && args[1usize][0usize] == 101u8 {
        flags.checked = true
        flags.expanded = true
        let expanded = looks.Sheet { name: "tree_list_expanded", cells: 2usize, columns: 2usize, cell_w: 305.0, cell_h: 319.0, ctx: zero, build: build_expanded }
        ret looks.run_all(a, &expanded)
    }
    if args.len > 1usize { ret main_states(a) }
    let sheet = looks.Sheet { name: "tree_list", cells: 1usize, columns: 1usize, cell_w: 305.0, cell_h: 319.0, ctx: zero, build: build }
    try looks.run_all(a, &sheet)
    let second = looks.Sheet { name: "tree_list_rules", cells: 1usize, columns: 1usize, cell_w: 664.0, cell_h: 257.0, ctx: zero, build: build_rules }
    ret looks.run_all(a, &second)
}

// The same list in the states of the captures: the second node selected with the keyboard focus (the harness taps the middle of
// a 305 x 90 cell, which is that row), and with its check box on (v3 sets the check on the button going down).
fn build_focus(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    let (node, node_error) = filter_with(a, t, 1000u64, true)
    if node_error != ok { ret (0usize, node_error) }
    var face = looks.size_style(305.0, 90.0)
    face.overflow = .Clip
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (0usize, held_error) }
    held[0usize] = node
    cells[0usize] = looks.Cell { caption: "Selected focused row", node: widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, face, held[0usize..1usize]), drive: .Focus }
    ret (1usize, ok)
}

fn main_states(a: *mem.Arena) -> err {
    let focus = looks.Sheet { name: "tree_list_focus", cells: 1usize, columns: 1usize, cell_w: 305.0, cell_h: 90.0, ctx: zero, build: build_focus }
    try looks.run_all(a, &focus)
    flags.checked = true
    let check = looks.Sheet { name: "tree_list_check", cells: 1usize, columns: 1usize, cell_w: 305.0, cell_h: 90.0, ctx: zero, build: build_focus }
    ret looks.run_all(a, &check)
}

// looks11-g1: the live Conditional Formatting list's column widths (the Windows look only)
fn rules_w(t: *const control.Theme, neper: f32, windows: f32) -> f32 {
    if t.tokens.profile == .Windows { ret windows }
    ret neper
}
