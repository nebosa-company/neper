// The Filter Card Pool's block list (v3's tcxTreeList of Blocks, Formats and Editions): the first column a check box under a plus box, the
// abbreviation, the expansion symbol, the block or edition name in its ink and the release date. The sheet `examples/looks/tree_list.e` and
// the screen `mtg.filter` draw it.
use e.mem
use e.ui.collection
use e.gfx.paint
use e.ui.control
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.gridlook as gl
use e.ui.looks_x85
use e.ui.widget
use mtg.setsymbols

var checked_on: bool = false
var expanded_on: bool = false
var selected_key: u64 = 1u64
// The sheet or the screen says whether the first block is checked and Core Sets open before it builds the list.
fn set_state(checked: bool, expanded: bool) {
    checked_on = checked
    expanded_on = expanded
    selected_key = 1u64
    if checked { selected_key = 2u64 }
}
fn checked_two() -> bool { ret checked_on }
fn is_expanded() -> bool { ret expanded_on }
fn selected() -> u64 { ret selected_key }

// Core Sets is the one block with editions here: its plus box opens it and its check box ticks it.
fn on_toggle(ctx: *void, value: widget.Key) -> err {
    if value == 2u64 { expanded_on = !expanded_on }
    ret ok
}
fn on_pick(ctx: *void, value: widget.Key) -> err {
    selected_key = value
    ret ok
}
fn on_check(ctx: *void) -> err {
    checked_on = !checked_on
    ret ok
}
fn noop_press(ctx: *void) -> err { ret ok }
fn noop_sort(ctx: *void, value: usize) -> err { ret ok }
fn noop_reorder(ctx: *void, value: collection.Reorder) -> err { ret ok }
fn noop_resize(ctx: *void, value: collection.ColumnResize) -> err { ret ok }

// looks5-e: the sixteen editions of Core Sets as the live captures show them (states/tree-list-expander-pressed-filter): the
// children are keys 200 to 215 (`key_of`: parent * 100 + index)
fn child_name(index: usize) -> str {
    if index == 0usize { ret "Foundations" }
    if index == 1usize { ret "Core Set 2021" }
    if index == 2usize { ret "Core Set 2020" }
    if index == 3usize { ret "Core Set 2019" }
    if index == 4usize { ret "Magic Origins" }
    if index == 5usize { ret "Magic 2015" }
    if index == 6usize { ret "Magic 2014" }
    if index == 7usize { ret "Magic 2013" }
    if index == 8usize { ret "Magic 2012" }
    if index == 9usize { ret "Magic 2011" }
    if index == 10usize { ret "Magic 2010" }
    if index == 11usize { ret "Tenth Edition" }
    if index == 12usize { ret "Ninth Edition" }
    if index == 13usize { ret "Eighth Edition" }
    if index == 14usize { ret "Seventh Edition" }
    if index == 15usize { ret "Sixth Edition" }
    ret "Fifth Edition"
}

fn edition_symbol(index: usize) -> str {
    if index == 0usize { ret setsymbols.fdn() }
    if index == 1usize { ret setsymbols.m21() }
    if index == 2usize { ret setsymbols.m20() }
    if index == 3usize { ret setsymbols.m19() }
    if index == 4usize { ret setsymbols.ori() }
    if index == 5usize { ret setsymbols.m15() }
    if index == 6usize { ret setsymbols.m14() }
    if index == 7usize { ret setsymbols.m13() }
    if index == 8usize { ret setsymbols.m12() }
    if index == 9usize { ret setsymbols.m11() }
    if index == 10usize { ret setsymbols.m10() }
    if index == 11usize { ret setsymbols.x10e() }
    if index == 12usize { ret setsymbols.x9ed() }
    if index == 13usize { ret setsymbols.x8ed() }
    if index == 14usize { ret setsymbols.x7ed() }
    ret setsymbols.x6ed()
}

fn child_abbr(index: usize) -> str {
    if index == 0usize { ret "FDN" }
    if index == 1usize { ret "M21" }
    if index == 2usize { ret "M20" }
    if index == 3usize { ret "M19" }
    if index == 4usize { ret "ORI" }
    if index == 5usize { ret "M15" }
    if index == 6usize { ret "M14" }
    if index == 7usize { ret "M13" }
    if index == 8usize { ret "M12" }
    if index == 9usize { ret "M11" }
    if index == 10usize { ret "M10" }
    if index == 11usize { ret "10E" }
    if index == 12usize { ret "9ED" }
    if index == 13usize { ret "8ED" }
    if index == 14usize { ret "7ED" }
    if index == 15usize { ret "6ED" }
    ret "5ED"
}

fn child_date(index: usize) -> str {
    if index == 0usize { ret "2024-11-15" }
    if index == 1usize { ret "2020-08-08" }
    if index == 2usize { ret "2019-07-12" }
    if index == 3usize { ret "2018-07-13" }
    if index == 4usize { ret "2015-07-17" }
    if index == 5usize { ret "2014-07-18" }
    if index == 6usize { ret "2013-07-19" }
    if index == 7usize { ret "2012-07-13" }
    if index == 8usize { ret "2011-07-15" }
    if index == 9usize { ret "2010-07-16" }
    if index == 10usize { ret "2009-07-17" }
    if index == 11usize { ret "2007-07-13" }
    if index == 12usize { ret "2005-07-29" }
    if index == 13usize { ret "2003-07-28" }
    if index == 14usize { ret "2001-04-11" }
    if index == 15usize { ret "1999-04-28" }
    ret "1997-03-24"
}

fn name_of(node: widget.Key) -> str {
    if node >= 200u64 && node < 224u64 { ret child_name(usize(node - 200u64)) }
    if node == 1u64 { ret "Expansions" }
    if node == 2u64 { ret "Core Sets" }
    if node == 3u64 { ret "Masters" }
    if node == 4u64 { ret "Draft Innovation" }
    if node == 5u64 { ret "Duel Decks" }
    if node == 6u64 { ret "Alchemy" }
    if node == 7u64 { ret "Archenemy" }
    if node == 8u64 { ret "Arsenal" }
    if node == 9u64 { ret "Box" }
    if node == 10u64 { ret "Commander" }
    if node == 11u64 { ret "From the Vault" }
    if node == 12u64 { ret "Funny" }
    if node == 13u64 { ret "Masterpiece" }
    if node == 14u64 { ret "Memorabilia" }
    if node == 15u64 { ret "Planechase" }
    if node == 16u64 { ret "Premium Deck" }
    if node == 17u64 { ret "Promo" }
    ret "Spellbook"
}

fn ink_of(node: widget.Key) -> u32 {
    if node >= 200u64 && node < 224u64 { ret 0x000000u32 }
    if node == 1u64 { ret 0xFF0000u32 }
    if node == 2u64 { ret 0x000000u32 }
    if node == 3u64 { ret 0x9400D3u32 }
    if node == 4u64 { ret 0xFF1493u32 }
    if node == 5u64 { ret 0x4682B4u32 }
    if node == 6u64 { ret 0xDC143Cu32 }
    if node == 7u64 { ret 0x9400D3u32 }
    if node == 8u64 { ret 0xFF7F50u32 }
    if node == 9u64 { ret 0xCD853Fu32 }
    if node == 10u64 { ret 0x0000FFu32 }
    if node == 11u64 { ret 0x9932CCu32 }
    if node == 12u64 { ret 0xC42A38u32 }
    if node == 13u64 { ret 0xFF6347u32 }
    if node == 14u64 { ret 0xFF1493u32 }
    if node == 15u64 { ret 0x2E8B57u32 }
    if node == 16u64 { ret 0xD2691Eu32 }
    if node == 18u64 { ret 0xFF8C00u32 }
    ret 0xDC143Cu32
}

fn count_of(ctx: *void, parent: widget.Key) -> usize {
    if parent == 0u64 { ret 24usize }
    if parent == 2u64 && expanded_on { ret 24usize }
    ret 1usize
}

fn key_of(ctx: *void, parent: widget.Key, index: usize) -> widget.Key {
    if parent == 0u64 { ret u64(index) + 1u64 }
    ret parent * 100u64 + u64(index)
}

fn has_children(ctx: *void, node: widget.Key) -> bool {
    if node >= 200u64 { ret false }
    ret node < 100u64
}

// The first column: the node's check box, 3 px in (the plus box takes the first 14).
fn build_row(ctx: *void, a: *mem.Arena, node: widget.Key, out: *widget.Node) -> err {
    // the library's Windows check box; node 2 is checked in the check sheet
    let t = mem.cast[*const control.Theme](ctx)
    let (press, press_error) = mem.alloc[widget.Submit](a, 1usize)
    if press_error != ok { ret press_error }
    press[0usize] = widget.Submit { ctx: ctx, invoke: noop_press }
    if node == 2u64 { press[0usize].invoke = on_check }
    var on = false
    if node == 2u64 && checked_two() { on = true }
    let (box, box_error) = control.windows_checkbox_sized(a, 0u64, t, "", on, false, &press[0usize], true, 17.0, true)
    if box_error != ok { ret box_error }
    var shown = box
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret held_error }
    held[0usize] = shown
    let boxed = widget.padded(0u64, 1.0, 0.0, 0.0, 0.0, control.sized_style(17.0, 17.0), held[0usize..1usize])
    if node < 200u64 {
        *out = boxed
        ret ok
    }
    // an edition: the checked box, then its abbreviation
    let (checked, checked_error) = control.windows_checkbox_sized(a, 0u64, t, "", true, false, &press[0usize], true, 17.0, true)
    if checked_error != ok { ret checked_error }
    let (cell_t, cell_t_error) = cell_face(a, t)
    if cell_t_error != ok { ret cell_t_error }
    let (label, label_error) = control.text(a, 0u64, child_abbr(usize(node - 200u64)), cell_t, control.text_options())
    if label_error != ok { ret label_error }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret parts_error }
    let (check_held, check_held_error) = mem.alloc[widget.Node](a, 1usize)
    if check_held_error != ok { ret check_held_error }
    check_held[0usize] = checked
    // the tree indents a level by 20, the capture by 14: the box and the text lean back 6 px
    parts[0usize] = widget.positioned(0u64, 6.0, 1.0, style.defaults(), check_held[0usize..1usize])
    parts[1usize] = widget.positioned(0u64, 29.0, 1.0, style.defaults(), one_of(a, label))
    *out = widget.stack(0u64, control.sized_style(80.0, 17.0), parts[0usize..2usize])
    ret ok
}

fn one_of(a: *mem.Arena, node: widget.Node) -> []const widget.Node {
    let (nodes, nodes_error) = mem.alloc[widget.Node](a, 1usize)
    if nodes_error != ok { ret zero }
    nodes[0usize] = node
    ret nodes[0usize..1usize]
}

// round 43: the cells' text of the 1:1 capture is Segoe UI 11 (the header captions stay Tahoma); the dark look keeps Tahoma. The sheet's own
// Windows theme (Tahoma first) is the cells' context, so the Segoe one is made from the original theme in `filter_list` and kept here.
var segoe_face: *const control.Theme = zero
var has_segoe_face: bool = false

fn cell_face(a: *mem.Arena, t: *const control.Theme) -> (*const control.Theme, err) {
    if has_segoe_face && t.tokens.profile == .Windows && !style.windows_dark_on() { ret (segoe_face, ok) }
    ret (t, ok)
}

fn build_cell(ctx: *void, a: *mem.Arena, node: widget.Key, column: usize, out: *widget.Node) -> err {
    let t0 = mem.cast[*const control.Theme](ctx)
    let (t, t_error) = cell_face(a, t0)
    if t_error != ok { ret t_error }
    // the Segoe UI cells stand one pixel higher than the Tahoma ones did: two pixels more room under them
    var face_up: f32 = 0.0
    if has_segoe_face && t0.tokens.profile == .Windows && !style.windows_dark_on() { face_up = 2.0 }
    if node >= 200u64 && column == 3usize {
        var date_options = control.text_options()
        // round 15: the live capture's dates sit 3 px further right, on one line (a word wrap would break them at a hyphen)
        var date_pad: f32 = 2.0
        if t.tokens.profile == .Windows {
            date_pad = 5.0
            date_options.wrap = .None
        }
        let (date, date_error) = control.text(a, 0u64, child_date(usize(node - 200u64)), t, date_options)
        if date_error != ok { ret date_error }
        *out = widget.padded(0u64, date_pad, 0.0, 0.0, face_up, style.defaults(), one_of(a, date))
        ret ok
    }
    // v3's edition pictures sit in the ES column of the Windows list
    if node >= 200u64 && column == 1usize && t.tokens.profile == .Windows && usize(node - 200u64) < 16usize {
        let k = usize(node - 200u64)
        // v3's own expansion symbol (icSetSymbols) in the ink of the highest rarity the set has: orange for the sets with mythics, gold for the older ones
        var ink = gl.rgb(0xED9030u32)
        if k >= 11usize { ink = gl.rgb(0xA07D00u32) }
        if !light_windows(t) { ink = looks_x85.lift_dark(ink) }
        let (tile, tile_error) = gl.svg_mark(a, edition_symbol(k), ink, 20.0, 16.0)
        if tile_error != ok { ret tile_error }
        var held = style.defaults()
        held.margin = style.EdgeLengths { left: style.Length { Px: 2.0 }, top: style.Length { Px: 0.0 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
        *out = widget.padded(0u64, 0.0, 0.0, 0.0, 0.0, held, one_of(a, tile))
        ret ok
    }
    if column != 2usize {
        *out = widget.spacer(0u64, 1.0)
        ret ok
    }
    let (made, made_error) = control.colored_text(a, 0u64, name_of(node), t, control.text_options(), looks_x85.lift_dark(gl.rgb(ink_of(node))))
    if made_error != ok { ret made_error }
    *out = made
    // round 15: an edition's name starts 2 px further right in the live capture
    if node >= 200u64 && t.tokens.profile == .Windows { *out = widget.padded(0u64, 2.0, 0.0, 0.0, face_up, style.defaults(), one_of(a, made)) }
    // the capture's names start 2 px further right on the top-level rows
    if node < 200u64 && t.tokens.profile == .Windows { *out = widget.padded(0u64, 2.0, 0.0, 0.0, face_up, style.defaults(), one_of(a, made)) }
    ret ok
}

fn light_windows(t: *const control.Theme) -> bool { ret t.tokens.profile == .Windows && !style.windows_dark_on() }
fn abbr_title(t: *const control.Theme) -> str {
    if light_windows(t) { ret "Abbr." }
    ret "        Abbr."
}
fn released_title(t: *const control.Theme) -> str {
    if light_windows(t) { ret "Released" }
    ret "  Released"
}

fn filter_list(a: *mem.Arena, t: *const control.Theme, key: widget.Key, focus_two: bool) -> (widget.Node, err) {
    let (tahoma, tahoma_error) = control.windows_tahoma_theme(a, t, 11.0)
    if tahoma_error != ok { ret (zero, tahoma_error) }
    let (copies, copies_error) = mem.alloc[control.Theme](a, 1usize)
    if copies_error != ok { ret (zero, copies_error) }
    copies[0usize] = tahoma
    let (segoe, segoe_error) = control.windows_segoe_theme(a, t, 11.0)
    if segoe_error != ok { ret (zero, segoe_error) }
    let (segoe_held, segoe_held_error) = mem.alloc[control.Theme](a, 1usize)
    if segoe_held_error != ok { ret (zero, segoe_held_error) }
    segoe_held[0usize] = segoe
    segoe_face = &segoe_held[0usize]
    has_segoe_face = true
    let (columns, columns_error) = mem.alloc[collection.Column](a, 4usize)
    if columns_error != ok { ret (zero, columns_error) }
    columns[0usize] = collection.Column { title: abbr_title(t), width: 85.0 }
    columns[1usize] = collection.Column { title: "ES", width: 20.0 }
    columns[2usize] = collection.Column { title: "Block/Edition", width: 119.0 }
    columns[3usize] = collection.Column { title: released_title(t), width: 64.0 }
    let (picked, picked_error) = mem.alloc[widget.Key](a, 1usize)
    if picked_error != ok { ret (zero, picked_error) }
    picked[0usize] = selected_key
    if focus_two { picked[0usize] = 2u64 }
    var held = t
    if t.tokens.profile == .Windows { held = &copies[0usize] }
    let source = collection.TreeSource { ctx: mem.cast[*void](held), count: count_of, key: key_of, has_children: has_children, build: build_row }
    let cells = collection.CellSource { ctx: mem.cast[*void](held), cell: build_cell }
    var none: []const widget.Key = zero
    var opened: []const widget.Key = zero
    if expanded_on {
        let (open_keys, open_error) = mem.alloc[widget.Key](a, 1usize)
        if open_error != ok { ret (zero, open_error) }
        open_keys[0usize] = 2u64
        opened = open_keys[0usize..1usize]
    }
    var options: collection.TreeOptions = zero
    options.height = 300.0
    // the Windows light capture centres the Abbr., ES and Released captions (the other looks keep their blank-padded ones)
    if light_windows(t) {
        let (centred, centred_error) = mem.alloc[bool](a, 4usize)
        if centred_error != ok { ret (zero, centred_error) }
        centred[0usize] = true
        centred[1usize] = true
        centred[2usize] = false
        centred[3usize] = true
        options.centered = centred[0usize..4usize]
    }
    if focus_two { options.height = 71.0 }
    if focus_two { options.bar_view = 300.0 }
    if expanded_on && !focus_two { options.bar_scale = 1.0233 }
    let (node, node_error) = collection.tree_table_with(a, key, held, "Blocks", columns[0usize..4usize], source, cells, opened, picked[0usize..1usize], widget.Change[widget.Key] { ctx: zero, invoke: on_toggle }, widget.Change[widget.Key] { ctx: zero, invoke: on_pick }, 99usize, false, widget.Change[usize] { ctx: zero, invoke: noop_sort }, widget.Change[collection.Reorder] { ctx: zero, invoke: noop_reorder }, widget.Change[collection.ColumnResize] { ctx: zero, invoke: noop_resize }, 17.0, options)
    ret (node, node_error)
}

