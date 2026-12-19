// The popup menu (TdxBarPopupMenu) in its states under every look: docs/ui/looks/<look>/popup_menu.png
// (static menus) and popup_menu-hover.png (a hovered row, which needs a pointer, and an open menu
// is modal, so each sheet of pointer-driven cells holds only that cell). Run from the repository
// root; see docs/ui/looks-howto.md. The commands are v3's Cards menu and grid context menu.

use e.mem
use e.str as strs
use e.ui.control
use e.ui.looks
use e.ui.navigation
use e.ui.style
use mtg.winmenuicon
use e.ui.widget

fn noop_submit(ctx: *void) -> err { ret ok }

fn actions_of(a: *mem.Arena) -> (*widget.Submit, err) {
    let (actions, actions_error) = mem.alloc[widget.Submit](a, 1usize)
    if actions_error != ok { ret (zero, actions_error) }
    actions[0usize] = widget.Submit { ctx: zero, invoke: noop_submit }
    ret (&actions[0usize], ok)
}

fn command(action: widget.Submit, label: str, shortcut: str, enabled: bool, separated: bool) -> navigation.BarCommand {
    var c: navigation.BarCommand = zero
    c.label = label
    c.shortcut = shortcut
    c.enabled = enabled
    c.separated = separated
    c.action = action
    ret c
}

fn picture(c: navigation.BarCommand, glyph: control.GlyphKind) -> navigation.BarCommand {
    var out = c
    out.pictured = true
    out.glyph = glyph
    ret out
}

// The grid's context menu: pictured commands, disabled ones, separators and shortcuts (C1).
fn plain(a: *mem.Arena, action: widget.Submit) -> ([]navigation.BarCommand, err) {
    let (list, list_error) = mem.alloc[navigation.BarCommand](a, 9usize)
    if list_error != ok { ret (zero, list_error) }
    list[0usize] = picture(command(action, "Add to Deck", "", false, false), .Add)
    list[1usize] = picture(command(action, "Add to Sideboard", "", false, false), .Add)
    list[2usize] = picture(command(action, "Add to Collection", "", true, true), .Add)
    list[3usize] = picture(command(action, "Add Foil to Collection", "", true, false), .Add)
    list[4usize] = picture(command(action, "Search...", "Ctrl+F", true, true), .Search)
    list[5usize] = picture(command(action, "Advanced Filter...", "Ctrl+Alt+F", true, false), .Filter)
    list[6usize] = picture(command(action, "Show Columns...", "Ctrl+Alt+C", true, true), .Settings)
    ret (list[0usize..7usize], ok)
}

// Checked and radio entries, a command with no picture, submenu arrows (EX1, AL1).
fn mixed(a: *mem.Arena, action: widget.Submit) -> ([]navigation.BarCommand, err) {
    let (list, list_error) = mem.alloc[navigation.BarCommand](a, 8usize)
    if list_error != ok { ret (zero, list_error) }
    list[0usize] = command(action, "Cut", "Ctrl+X", false, false)
    list[1usize] = command(action, "Paste", "Ctrl+V", true, false)
    list[2usize] = command(action, "Print", "", true, true)
    list[3usize] = command(action, "Export", "", true, false)
    list[3usize].submenu = list[2usize..3usize]
    list[2usize].submenu = list[2usize..3usize]
    list[4usize] = picture(command(action, "Footer", "", true, true), .Menu)
    list[4usize].checked = true
    list[5usize] = command(action, "Group Footers", "", false, false)
    list[6usize] = command(action, "Show Grid Lines", "", true, false)
    list[6usize].checkable = true
    list[6usize].checked = true
    list[7usize] = command(action, "Delete All", "Ctrl+Alt+Shift+Del", true, true)
    ret (list[0usize..8usize], ok)
}

// The menu hanging 2 below an anchor at (x, y) in a w x h cell.
fn hung(a: *mem.Arena, t: *const control.Theme, base: widget.Key, commands: []const navigation.BarCommand, x: f32, y: f32, w: f32, h: f32, action: *const widget.Submit) -> (widget.Node, err) {
    let (menu, menu_error) = navigation.bar_menu(a, base + 1u64, t, base, "Menu", commands, true, action)
    if menu_error != ok { ret (zero, menu_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, parts_error) }
    parts[0usize] = widget.box(base, control.sized_style(1.0, 1.0), zero)
    parts[1usize] = menu
    let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
    if row_error != ok { ret (zero, row_error) }
    row[0usize] = widget.stack(0u64, control.sized_style(1.0, 1.0), parts[0usize..2usize])
    ret (widget.padded(0u64, x, y, 0.0, 0.0, control.sized_style(w, h), row[0usize..1usize]), ok)
}

// Static sheet: the context menu, then the mixed one, then a cascade (the Export row open).
fn build(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    let (action, action_error) = actions_of(a)
    if action_error != ok { ret (0usize, action_error) }
    let (first, first_error) = plain(a, *action)
    if first_error != ok { ret (0usize, first_error) }
    let (second, second_error) = mixed(a, *action)
    if second_error != ok { ret (0usize, second_error) }
    var grow: f32 = 1.0
    if t.tokens.profile == .Neper { grow = looks.neper_scale() }
    let (node_a, node_a_error) = hung(a, t, 100u64, first, 4.0, 0.0, 300.0 * grow, 250.0 * grow, action)
    if node_a_error != ok { ret (0usize, node_a_error) }
    let (node_b, node_b_error) = hung(a, t, 20000u64, second, 4.0, 0.0, 300.0 * grow, 250.0 * grow, action)
    if node_b_error != ok { ret (0usize, node_b_error) }
    var drive: looks.Drive = .None
    // Neper: the menu fades in over frames, so a resting cell shows none. Settled (the pointer parked in the cell's corner, off
    // the menu), the frames run and the menu is drawn.
    if t.tokens.profile == .Neper {
        drive = .Settle
        looks.aim(0usize, 3000.0, 0.0)
        looks.aim(1usize, 3000.0, 0.0)
    }
    cells[0usize] = looks.Cell { caption: "Commands, disabled, separators, shortcuts", node: node_a, drive: drive }
    cells[1usize] = looks.Cell { caption: "Checked, arrows, narrow", node: node_b, drive: drive }
    ret (2usize, ok)
}

// A hovered row (Add Foil to Collection, the fourth) under the pointer at the cell's centre.
fn build_hover(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    let (action, action_error) = actions_of(a)
    if action_error != ok { ret (0usize, action_error) }
    let (first, first_error) = plain(a, *action)
    if first_error != ok { ret (0usize, first_error) }
    var drive: looks.Drive = .Hover
    var grow: f32 = 1.0
    if t.tokens.profile == .Neper {
        // Neper: the menu fades in, so the pointer is parked off the sheet while it settles, and the fourth row is the highlighted
        // one by itself (a hovered row is the selected row's look); the cell is as roomy as the static sheet's.
        first[3usize].selected = true
        drive = .Settle
        grow = looks.neper_scale()
        looks.aim(0usize, 3000.0, 0.0)
    }
    let (node, node_error) = hung(a, t, 100u64, first, 150.0 - 100.0, 125.0 - 85.0, 300.0 * grow, 250.0 * grow, action)
    if node_error != ok { ret (0usize, node_error) }
    cells[0usize] = looks.Cell { caption: "Hover", node: node, drive: drive }
    ret (1usize, ok)
}

// ---- The main-menu popups as captured from v3 (docs/ui/looks/ref/windows/dialogs/menu-*): each menu is
// one string, items split by `|`, an item `flags;label;shortcut`. Flags: d disabled, s separator
// before, h group header, c checked, a submenu, p picture, u drop-down button. A `&` marks the
// mnemonic. One sheet per menu named popup_menu_<name>, the capture beside it as ref/windows/<name>.png.
type Spec = struct { name: str, items: str, limit: f32, w: f32, h: f32 }

fn max_f(a: f32, b: f32) -> f32 {
    if a > b { ret a }
    ret b
}

fn has_flag(flags: str, flag: u8) -> bool {
    var i = 0usize
    while i < flags.len {
        if flags[i] == flag { ret true }
        i += 1usize
    }
    ret false
}

// Items of the spec text as commands (at most `room`); a submenu item gets a one-command submenu.
fn parse_items(a: *mem.Arena, action: widget.Submit, text: str, room: usize, sub: str) -> ([]navigation.BarCommand, err) {
    let (list, list_error) = mem.alloc[navigation.BarCommand](a, room + 1usize)
    if list_error != ok { ret (zero, list_error) }
    var rest = text
    var n = 0usize
    while rest.len > 0usize && n < room {
        let (item, tail, more) = strs.split_once(rest, "|")
        rest = tail
        if !more { rest = "" }
        let (flags, after_flags, _) = strs.split_once(item, ";")
        let (label, shortcut, _) = strs.split_once(after_flags, ";")
        var c = command(action, label, shortcut, !has_flag(flags, 100u8), has_flag(flags, 115u8))
        c.header = has_flag(flags, 104u8)
        c.checked = has_flag(flags, 99u8)
        c.split = has_flag(flags, 117u8)
        if has_flag(flags, 112u8) {
            c.pictured = true
            c.glyph = .Picture
            if has_flag(flags, 116u8) { c.glyph = .Table }
            if has_flag(flags, 109u8) { c.glyph = .Sigma }
            var id = winmenuicon.find(label, !c.enabled, c.checked || has_flag(flags, 120u8))
            if id >= 1000usize {
                // the baked pictures are keyed by the spelling v3's menus had when they were cut: try the label without its marks
                let (bare, bare_error) = unmark(a, label)
                if bare_error != ok { ret (zero, bare_error) }
                id = winmenuicon.find(bare, !c.enabled, c.checked || has_flag(flags, 120u8))
            }
            if id < 1000usize {
                let (art, art_error) = mem.alloc[u32](a, 256usize)
                if art_error != ok { ret (zero, art_error) }
                let atlas = winmenuicon.atlas()
                var k = 0usize
                while k < 256usize {
                    art[k] = atlas[id * 256usize + k]
                    k += 1usize
                }
                c.art = art[0usize..256usize]
            }
        }
        // x: the highlighted row (a keyboard's selection in the captures).
        c.selected = has_flag(flags, 120u8)
        // k: the checked slot's dither takes the other phase (it follows the window's screen position).
        c.dither_flip = has_flag(flags, 107u8)
        if has_flag(flags, 97u8) { c.submenu = list[room..room + 1usize] }
        if has_flag(flags, 97u8) && sub.len > 0usize && c.selected {
            let (inner, inner_error) = parse_items(a, action, sub, 12usize, "")
            if inner_error != ok { ret (zero, inner_error) }
            c.submenu = inner
        }
        list[n] = c
        n += 1usize
    }
    list[room] = command(action, "Sub", "", true, false)
    ret (list[0usize..n], ok)
}

// The sheet's menus: one for a menu sheet, two for the composite `popup_menu_dialog`.
type Group = struct { specs: []Spec, sub: str }

// The label without its `&` accelerator marks (an `&` before a letter or digit), in a command list.
fn unmark(a: *mem.Arena, label: str) -> (str, err) {
    var text = label
    var i = 0usize
    while i + 1usize < text.len {
        let next = text[i + 1usize]
        if text[i] == 38u8 && (next >= 65u8 && next <= 90u8 || next >= 97u8 && next <= 122u8 || next >= 48u8 && next <= 57u8) {
            let (joined, join_error) = strs.concat(a, text[0usize..i], text[i + 1usize..text.len])
            if join_error != ok { ret (text, join_error) }
            text = joined
            continue
        }
        i += 1usize
    }
    ret (text, ok)
}

fn unmark_all(a: *mem.Arena, commands: []navigation.BarCommand) -> err {
    var i = 0usize
    while i < commands.len {
        let (bare, plain_error) = unmark(a, commands[i].label)
        if plain_error != ok { ret plain_error }
        commands[i].label = bare
        i += 1usize
    }
    ret ok
}

fn build_menu(ctx: *void, a: *mem.Arena, t: *const control.Theme, cells: []looks.Cell) -> (usize, err) {
    let group = mem.cast[*Group](ctx)
    let room = 64usize
    var i = 0usize
    while i < group.specs.len {
        let spec = &group.specs[i]
        let (action, action_error) = actions_of(a)
        if action_error != ok { ret (0usize, action_error) }
        // The Exit item is the 1:1 capture's; the dark sheets keep their blank last item (no capture in that palette).
        var items_text = spec.items
        let exit_item = "|ps;Exit;Alt+X"
        if t.tokens.profile == .Windows && t.tokens.palette == .Dark && strs.ends_with(items_text, exit_item) {
            let (kept, kept_error) = strs.concat(a, items_text[0usize..items_text.len - exit_item.len], "|s; ;")
            if kept_error != ok { ret (0usize, kept_error) }
            items_text = kept
        }
        let (commands, commands_error) = parse_items(a, *action, items_text, room, group.sub)
        if commands_error != ok { ret (0usize, commands_error) }
        // Only the Windows menus draw v3's accelerator marks; the other looks show the plain label.
        if t.tokens.profile != .Windows { try unmark_all(a, commands) }
        let anchor = 20u64 + 100u64 * u64(i)
        // Every sheet shows its whole menu (the Windows capture of View is 626 px tall and whole), so no profile is clipped.
        let (menu, menu_error) = navigation.bar_menu_limited(a, anchor + 1u64, t, anchor, "Menu", commands, true, action, 0.0)
        if menu_error != ok { ret (0usize, menu_error) }
        let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
        if parts_error != ok { ret (0usize, parts_error) }
        parts[0usize] = widget.box(anchor, control.sized_style(1.0, 1.0), zero)
        parts[1usize] = menu
        let (row, row_error) = mem.alloc[widget.Node](a, 1usize)
        if row_error != ok { ret (0usize, row_error) }
        row[0usize] = widget.stack(0u64, control.sized_style(1.0, 1.0), parts[0usize..2usize])
        var box_w = spec.w + 20.0
        var box_h = spec.h + 20.0
        // The composite sheet: the cells sit 227 apart and 618 tall, as the captures are pasted in the reference.
        if group.specs.len > 1usize {
            box_w = 217.0
            box_h = 618.0
        }
        if t.tokens.profile == .Neper {
            box_w *= looks.neper_scale()
            box_h *= looks.neper_scale()
        }
        if t.tokens.profile == .Windows && t.tokens.palette == .Dark {
            box_w *= looks.dark_scale()
            box_h *= looks.dark_scale()
        }
        // Neper: settled with the pointer far off the sheet (the menu fades in over frames and fills its cell).
        var drive: looks.Drive = .None
        if t.tokens.profile == .Neper {
            drive = .Settle
            looks.aim(i, 3000.0, 0.0)
        }
        cells[i] = looks.Cell { caption: spec.name, node: widget.padded(0u64, 4.0, 0.0, 0.0, 0.0, control.sized_style(box_w, box_h), row[0usize..1usize]), drive: drive }
        i += 1usize
    }
    ret (group.specs.len, ok)
}

fn menu_specs(a: *mem.Arena) -> ([]Spec, err) {
    let (specs, specs_error) = mem.alloc[Spec](a, 10usize)
    if specs_error != ok { ret (zero, specs_error) }
    specs[0usize] = Spec { name: "popup_menu_file", limit: 0.0, w: 251.0, h: 580.0, items: "dp;&New...;Ctrl+N|dp;&Open...;Ctrl+O|dpa;&Reopen;|dps;&Save;Ctrl+S|dp;Save &As...;|dp;Sav&e All;Ctrl+Shift+S|dp;&Close;|dp;C&lose All;Ctrl+Shift+F4|dp;&Delete Deck;|dps;&Properties...;Ctrl+I|dp;Deck &Legality...;F6|dp;&Statistics...;F7|dp;Print Proxies...;|h;Mode;|;Deck from Card Pool;Ctrl+F2|c;Collection from Card Pool;Ctrl+F3|;Deck from Collection;Ctrl+F4|p;To&ggle Mode;F12|;To&ggle Mode in Reverse;Shift+F12|ps;&Import...;|p;Update Prices...;|ps;Full Screen;Shift+F11|p;&Minimize;Ctrl+Alt+M|p;Minimize and &Lock;Ctrl+Alt+L|p;Stay on Top;|ps;Exit;Alt+X" }
    specs[1usize] = Spec { name: "popup_menu_cards", limit: 0.0, w: 217.0, h: 496.0, items: "dp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|dp;&Remove from Deck;Del|ps;&Add to Collection;|p;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|p;S&elect All;Ctrl+A|sa;&Print;|a;&Export;|a;Copy as &Text;|p;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left" }
    specs[2usize] = Spec { name: "popup_menu_search", limit: 0.0, w: 227.0, h: 488.0, items: "p;&Filter Top...;F3|p;&Filter Bottom...;Shift+F3|p;&Advanced Filter...;Ctrl+Alt+F|p;Reset All Filters;|h;General Filter;|p;&Show Latest Reprints Only;|dpck;All Cards;|p;MTG Online Only;|;Wa&gic the Homebrew Only;|h;Search;|p;&Search...;Ctrl+F|dp;&Next;Ctrl+Down|dp;&Previous;Ctrl+Up|dp;&Cancel;Ctrl+Shift+F|h;Go to;|p;&First;|p;Pre&vious Page;|p;&Previous Card;|p;&Next Card;|p;Ne&xt Page;|p;&Last;|ps;To&ggle Bookmark;Ctrl+Shift+1|dp;Go to Bookmark;Ctrl+1" }
    specs[3usize] = Spec { name: "popup_menu_view", limit: 618.0, w: 214.0, h: 618.0, items: "h;Sort Order;|p;Sort by Edition & Card Name;|p;Sort by Card Name & Edition;|p;Sort...;|p;Clear Sort Order;|h;Group By;|;Group by Edition;|;Group by Type;|;Group by Color;|;Group by Rarity;|;Remove Grouping;|h;Cards;|p;&Legality;Ctrl+L|p;&Card Rules;Ctrl+T|p;Show Columns...;Ctrl+Alt+C|p;Best &Fit (all columns);|p;Columns Auto &Width;|p;Show &Group Box;|p;Full &Expand;|p;Full &Collapse;|ptc;Show &Header;|pc;Show &Indicator;|pu;Show Grid &Lines;|;Conditional Formatting...;|pm;Show Summary &Footer;|pc;Show &Navigator;|sa;&Toolbars;|c;&Status Bar;|p;Legend;|p;&Messages;Ctrl+M" }
    specs[4usize] = Spec { name: "popup_menu_cardart", limit: 0.0, w: 189.0, h: 332.0, items: "h;Card Art;|p;Preview...;|;Open Containing Folder;|p;&Export...;|;Copy to Clipboard;|h;Size;|;480 x 680 Pixels;|;312 x 445 Pixels;|c;200 x 285 Pixels;|;&Resize to Fit;Ctrl+Alt+A|spc;Ali&gn Left;|p;Ali&gn Right;|p;&Top;|pc;&Bottom;|s;Download All Art...;" }
    specs[5usize] = Spec { name: "popup_menu_online", limit: 0.0, w: 162.0, h: 86.0, items: "p;&Gatherer...;Ctrl+G|p;&Boardgames Rules...;|p;eBay Sales...;|p;Google Images...;" }
    specs[6usize] = Spec { name: "popup_menu_reports", limit: 0.0, w: 228.0, h: 206.0, items: "dp;Deck &Registration Sheet 2021...;|dp;Deck Registration Sheet 1999...;|dp;Deck &Availability...;|dp;Deck Combos...;|ps;&Missing Set Cards...;|p;&Combos from Collection...;|p;&Edition Availability...;|p;Card &Quantities...;|ps;Scorepad...;" }
    specs[7usize] = Spec { name: "popup_menu_tools", limit: 0.0, w: 255.0, h: 166.0, items: ";&Locate My Collection...;|;Check Collection Inte&grity;|;&Backup Collection...;|s;Open Installation Folder...;|;Open Configuration Folder...;|;Open My Decks Folder...;Ctrl+Alt+F|ps;Options;F10" }
    specs[8usize] = Spec { name: "popup_menu_admin", limit: 0.0, w: 100.0, h: 26.0, items: "p;&Debug...;" }
    specs[9usize] = Spec { name: "popup_menu_help", limit: 0.0, w: 191.0, h: 216.0, items: "p;MTG Studio &Help...;F1|p;&Discord Channel...;|p;&Game Rules...;|p;&Version History...;|p;Check for Update...;|ps;MTG Studio H&omepage...;|p;&Bug Report...;|p;&Request a Feature...;|;Report Missing Card...;|p;&About MTG Studio;" }
    ret (specs, ok)
}

// The captured interaction states (docs/ui/looks/ref/windows/states/menu-*, copied as ref/windows/popup_menu_sel_*,
// popup_menu_sub_*): one sheet per line of `state_data`, fields name@w@h@limit@items@sub. A flag x is the
// highlighted row; in a parent the highlighted `a` row carries the items of `sub`.
fn run_states(a: *mem.Arena, only: str) -> err {
    var rest = state_data()
    while rest.len > 0usize {
        let (line, tail, more) = strs.split_once(rest, "#")
        rest = tail
        if !more { rest = "" }
        let (name, r1, _) = strs.split_once(line, "@")
        let (ws, r2, _) = strs.split_once(r1, "@")
        let (hs, r3, _) = strs.split_once(r2, "@")
        let (limit_text, r4, _) = strs.split_once(r3, "@")
        let (items, sub, _) = strs.split_once(r4, "@")
        if only.len > 0usize && !strs.eq(only, name) { continue }
        let (w, _) = strs.parse_u64(ws)
        let (h, _) = strs.parse_u64(hs)
        let (limit, _) = strs.parse_u64(limit_text)
        let (specs, specs_error) = mem.alloc[Spec](a, 1usize)
        if specs_error != ok { ret specs_error }
        specs[0usize] = Spec { name: name, items: items, limit: f32(limit), w: f32(w), h: f32(h) }
        let (group, group_error) = mem.alloc[Group](a, 1usize)
        if group_error != ok { ret group_error }
        group[0usize].specs = specs
        group[0usize].sub = sub
        let sheet = looks.Sheet { name: name, cells: 1usize, columns: 1usize, cell_w: f32(w) + 20.0, cell_h: f32(h) + 20.0, ctx: mem.cast[*void](&group[0usize]), build: build_menu }
        let (need_w, need_h) = neper_need(items, "")
        try run_roomy(a, &sheet, 1.3, need_w, need_h)
    }
    ret ok
}

// The height of a Neper menu of these items (rim 8 each end, rows 32, a separator 17, a header 20 and its gap) and the top of its
// highlighted submenu row.
fn neper_rows(items: str) -> (f32, f32) {
    var rest = items
    var y: f32 = 8.0
    var row_y: f32 = 0.0
    var first = true
    while rest.len > 0usize {
        let (item, tail, more) = strs.split_once(rest, "|")
        rest = tail
        if !more { rest = "" }
        let (flags, _, _) = strs.split_once(item, ";")
        if has_flag(flags, 104u8) {
            if first { y += 6.0 + 4.0 + 20.0 } else { y += 10.0 + 4.0 + 20.0 }
        } else {
            if has_flag(flags, 115u8) && !first { y += 17.0 }
            if has_flag(flags, 120u8) && has_flag(flags, 97u8) { row_y = y }
            y += 32.0
        }
        first = false
    }
    ret (y + 8.0, row_y)
}

// The room a Neper menu needs in its cell: the 2 px drop under the anchor, the 4 px pad, the widest menu (320) and its shadow,
// and a submenu's 320 beside it, hung 8 above its row (none of the sheets opens one yet, so they pass none).
fn neper_need(items: str, sub: str) -> (f32, f32) {
    let (parent, row_y) = neper_rows(items)
    var w: f32 = 4.0 + 320.0 + 28.0
    var h = parent + 2.0 + 28.0
    if sub.len > 0usize {
        let (child, _) = neper_rows(sub)
        w += 316.0
        if row_y - 8.0 + child + 28.0 > h { h = row_y - 8.0 + child + 28.0 }
    }
    ret (w, h)
}

// Neper menus and the derived Windows dark ones are taller and wider than the Windows captures' sheet cells, so they get a larger cell here
// (Neper: at least `need_w` by `need_h`, so that the whole menu, its shadow and its submenu fit and nothing touches the cell's edge).
fn run_roomy(a: *mem.Arena, s: *const looks.Sheet, dark: f32, need_w: f32, need_h: f32) -> err {
    var neper: f32 = 1.7
    if need_w / s.cell_w > neper { neper = need_w / s.cell_w }
    if need_h / s.cell_h > neper { neper = need_h / s.cell_h }
    looks.grow_sheets(neper, dark)
    try looks.run_all(a, s)
    looks.grow_sheets(0.0, 0.0)
    ret ok
}

fn main(a: *mem.Arena, args: []str) -> err {
    // An argument names one sheet to render.
    var only = ""
    if args.len > 1usize { only = args[1usize] }
    if only.len == 0usize || strs.eq(only, "popup_menu") {
        let states = looks.Sheet { name: "popup_menu", cells: 2usize, columns: 2usize, cell_w: 300.0, cell_h: 250.0, ctx: zero, build: build }
        try run_roomy(a, &states, 0.0, 0.0, 0.0)
        // the aim outlives the sheet: the hover sheet after it must find the pointer at its cell's centre
        looks.aim(0usize, 0.0, 0.0)
        looks.aim(1usize, 0.0, 0.0)
    }
    if only.len == 0usize || strs.eq(only, "popup_menu-hover") {
        let hover = looks.Sheet { name: "popup_menu-hover", cells: 1usize, columns: 1usize, cell_w: 300.0, cell_h: 250.0, ctx: zero, build: build_hover }
        try run_roomy(a, &hover, 0.0, 0.0, 0.0)
        looks.aim(0usize, 0.0, 0.0)
    }
    if only.len > 0usize && (strs.starts_with(only, "popup_menu_sel_") || strs.starts_with(only, "popup_menu_sub_")) || strs.eq(only, "popup_menu_reports_deck_mode") {
        try run_states(a, only)
        ret ok
    }
    let (specs, specs_error) = menu_specs(a)
    if specs_error != ok { ret specs_error }
    // The control's own sheet: the Cards and the View menu side by side (ref/windows/popup_menu_dialog.png
    // is those two captures pasted together).
    if only.len == 0usize || strs.eq(only, "popup_menu_dialog") {
        let (pair, pair_error) = mem.alloc[Spec](a, 2usize)
        if pair_error != ok { ret pair_error }
        pair[0usize] = specs[1usize]
        pair[1usize] = specs[3usize]
        let (group, group_error) = mem.alloc[Group](a, 1usize)
        if group_error != ok { ret group_error }
        group[0usize].specs = pair
        let both = looks.Sheet { name: "popup_menu_dialog", cells: 2usize, columns: 2usize, cell_w: 217.0, cell_h: 618.0, ctx: mem.cast[*void](&group[0usize]), build: build_menu }
        let (need_w_a, need_h_a) = neper_need(pair[0usize].items, "")
        let (need_w_b, need_h_b) = neper_need(pair[1usize].items, "")
        try run_roomy(a, &both, 1.3, max_f(need_w_a, need_w_b), max_f(need_h_a, need_h_b))
    }
    var i = 0usize
    while i < specs.len {
        if only.len == 0usize || strs.eq(only, specs[i].name) {
            let (group, group_error) = mem.alloc[Group](a, 1usize)
            if group_error != ok { ret group_error }
            group[0usize].specs = specs[i..i + 1usize]
            let menu = looks.Sheet { name: specs[i].name, cells: 1usize, columns: 1usize, cell_w: specs[i].w + 20.0, cell_h: specs[i].h + 20.0, ctx: mem.cast[*void](&group[0usize]), build: build_menu }
            let (need_w, need_h) = neper_need(specs[i].items, "")
            try run_roomy(a, &menu, 1.3, need_w, need_h)
        }
        i += 1usize
    }
    ret ok
}
// ---- generated states (see run_states): lines split by #, fields by @
// looks9: popup_menu_sel_<menu>_h<n> are the mouse-hot rows of the live hover grabs (states/hover-menu-<menu>-row<n>): the row the pointer
// is on is the x item (item tops 3, +10 before a separated item, a header 22 tall, 24 when not the first, other items 20).
fn state_data() -> str { ret "popup_menu_sel_cardart_1@189@332@0@h;Card Art;|xp;Preview...;|;Open Containing Folder;|p;&Export...;|;Copy to Clipboard;|h;Size;|;480 x 680 Pixels;|;312 x 445 Pixels;|c;200 x 285 Pixels;|;&Resize to Fit;Ctrl+Alt+A|spc;Ali&gn Left;|p;Ali&gn Right;|p;&Top;|pc;&Bottom;|s;Download All Art...;@#popup_menu_sel_cardart_3@189@332@0@h;Card Art;|p;Preview...;|;Open Containing Folder;|xp;&Export...;|;Copy to Clipboard;|h;Size;|;480 x 680 Pixels;|;312 x 445 Pixels;|c;200 x 285 Pixels;|;&Resize to Fit;Ctrl+Alt+A|spc;Ali&gn Left;|p;Ali&gn Right;|p;&Top;|pc;&Bottom;|s;Download All Art...;@#popup_menu_sel_cards_1@217@496@0@xdp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|dp;&Remove from Deck;Del|ps;&Add to Collection;|p;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|p;S&elect All;Ctrl+A|sa;&Print;|a;&Export;|a;Copy as &Text;|p;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left@#popup_menu_sel_cards_4@217@496@0@dp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|xdp;&Remove from Deck;Del|ps;&Add to Collection;|p;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|p;S&elect All;Ctrl+A|sa;&Print;|a;&Export;|a;Copy as &Text;|p;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left@#popup_menu_sel_file_1@251@580@0@xdp;&New...;Ctrl+N|dp;&Open...;Ctrl+O|dpa;&Reopen;|dps;&Save;Ctrl+S|dp;Save &As...;|dp;Sav&e All;Ctrl+Shift+S|dp;&Close;|dp;C&lose All;Ctrl+Shift+F4|dp;&Delete Deck;|dps;&Properties...;Ctrl+I|dp;Deck &Legality...;F6|dp;&Statistics...;F7|dp;Print Proxies...;|h;Mode;|;Deck from Card Pool;Ctrl+F2|c;Collection from Card Pool;Ctrl+F3|;Deck from Collection;Ctrl+F4|p;To&ggle Mode;F12|;To&ggle Mode in Reverse;Shift+F12|ps;&Import...;|p;Update Prices...;|ps;Full Screen;Shift+F11|p;&Minimize;Ctrl+Alt+M|p;Minimize and &Lock;Ctrl+Alt+L|p;Stay on Top;|sp;E&xit;Alt+X@#popup_menu_sel_file_24@251@580@0@dp;&New...;Ctrl+N|dp;&Open...;Ctrl+O|dpa;&Reopen;|dps;&Save;Ctrl+S|dp;Save &As...;|dp;Sav&e All;Ctrl+Shift+S|dp;&Close;|dp;C&lose All;Ctrl+Shift+F4|dp;&Delete Deck;|dps;&Properties...;Ctrl+I|dp;Deck &Legality...;F6|dp;&Statistics...;F7|dp;Print Proxies...;|h;Mode;|;Deck from Card Pool;Ctrl+F2|c;Collection from Card Pool;Ctrl+F3|;Deck from Collection;Ctrl+F4|p;To&ggle Mode;F12|;To&ggle Mode in Reverse;Shift+F12|ps;&Import...;|p;Update Prices...;|ps;Full Screen;Shift+F11|p;&Minimize;Ctrl+Alt+M|p;Minimize and &Lock;Ctrl+Alt+L|xp;Stay on Top;|sp;E&xit;Alt+X@#popup_menu_sel_help_1@191@216@0@xp;MTG Studio &Help...;F1|p;&Discord Channel...;|p;&Game Rules...;|p;&Version History...;|p;Check for Update...;|ps;MTG Studio H&omepage...;|p;&Bug Report...;|p;&Request a Feature...;|;Report Missing Card...;|p;&About MTG Studio;@#popup_menu_sel_help_4@191@216@0@p;MTG Studio &Help...;F1|p;&Discord Channel...;|p;&Game Rules...;|xp;&Version History...;|p;Check for Update...;|ps;MTG Studio H&omepage...;|p;&Bug Report...;|p;&Request a Feature...;|;Report Missing Card...;|p;&About MTG Studio;@#popup_menu_sel_online_1@162@86@0@xp;&Gatherer...;Ctrl+G|p;&Boardgames Rules...;|p;eBay Sales...;|p;Google Images...;@#popup_menu_sel_reports_1@228@206@0@xdp;Deck &Registration Sheet 2021...;|dp;Deck Registration Sheet 1999...;|dp;Deck &Availability...;|dp;Deck Combos...;|ps;&Missing Set Cards...;|p;&Combos from Collection...;|p;&Edition Availability...;|p;Card &Quantities...;|ps;Scorepad...;@#popup_menu_sel_reports_4@228@206@0@dp;Deck &Registration Sheet 2021...;|dp;Deck Registration Sheet 1999...;|dp;Deck &Availability...;|xdp;Deck Combos...;|ps;&Missing Set Cards...;|p;&Combos from Collection...;|p;&Edition Availability...;|p;Card &Quantities...;|ps;Scorepad...;@#popup_menu_sel_search_1@227@488@0@xp;&Filter Top...;F3|p;&Filter Bottom...;Shift+F3|p;&Advanced Filter...;Ctrl+Alt+F|p;Reset All Filters;|h;General Filter;|p;&Show Latest Reprints Only;|dpck;All Cards;|p;MTG Online Only;|;Wa&gic the Homebrew Only;|h;Search;|p;&Search...;Ctrl+F|dp;&Next;Ctrl+Down|dp;&Previous;Ctrl+Up|dp;&Cancel;Ctrl+Shift+F|h;Go to;|p;&First;|p;Pre&vious Page;|p;&Previous Card;|p;&Next Card;|p;Ne&xt Page;|p;&Last;|ps;To&ggle Bookmark;Ctrl+Shift+1|dp;Go to Bookmark;Ctrl+1@#popup_menu_sel_search_5@227@488@0@p;&Filter Top...;F3|p;&Filter Bottom...;Shift+F3|p;&Advanced Filter...;Ctrl+Alt+F|p;Reset All Filters;|h;General Filter;|xp;&Show Latest Reprints Only;|dpck;All Cards;|p;MTG Online Only;|;Wa&gic the Homebrew Only;|h;Search;|p;&Search...;Ctrl+F|dp;&Next;Ctrl+Down|dp;&Previous;Ctrl+Up|dp;&Cancel;Ctrl+Shift+F|h;Go to;|p;&First;|p;Pre&vious Page;|p;&Previous Card;|p;&Next Card;|p;Ne&xt Page;|p;&Last;|ps;To&ggle Bookmark;Ctrl+Shift+1|dp;Go to Bookmark;Ctrl+1@#popup_menu_sel_tools_1@255@166@0@x;&Locate My Collection...;|;Check Collection Inte&grity;|;&Backup Collection...;|s;Open Installation Folder...;|;Open Configuration Folder...;|;Open My Decks Folder...;Ctrl+Alt+F|ps;Options;F10@#popup_menu_sel_tools_3@255@166@0@;&Locate My Collection...;|;Check Collection Inte&grity;|x;&Backup Collection...;|s;Open Installation Folder...;|;Open Configuration Folder...;|;Open My Decks Folder...;Ctrl+Alt+F|ps;Options;F10@#popup_menu_sel_view_1@214@626@0@h;Sort Order;|xp;Sort by Edition & Card Name;|p;Sort by Card Name & Edition;|p;Sort...;|p;Clear Sort Order;|h;Group By;|;Group by Edition;|;Group by Type;|;Group by Color;|;Group by Rarity;|;Remove Grouping;|h;Cards;|p;&Legality;Ctrl+L|p;&Card Rules;Ctrl+T|p;Show Columns...;Ctrl+Alt+C|p;Best &Fit (all columns);|p;Columns Auto &Width;|p;Show &Group Box;|p;Full &Expand;|p;Full &Collapse;|ptc;Show &Header;|pc;Show &Indicator;|pu;Show Grid &Lines;|;Conditional Formatting...;|pm;Show Summary &Footer;|pc;Show &Navigator;|sa;&Toolbars;|c;&Status Bar;|p;Legend;|p;&Messages;Ctrl+M@#popup_menu_sel_view_5@214@626@0@h;Sort Order;|p;Sort by Edition & Card Name;|p;Sort by Card Name & Edition;|p;Sort...;|p;Clear Sort Order;|h;Group By;|x;Group by Edition;|;Group by Type;|;Group by Color;|;Group by Rarity;|;Remove Grouping;|h;Cards;|p;&Legality;Ctrl+L|p;&Card Rules;Ctrl+T|p;Show Columns...;Ctrl+Alt+C|p;Best &Fit (all columns);|p;Columns Auto &Width;|p;Show &Group Box;|p;Full &Expand;|p;Full &Collapse;|ptc;Show &Header;|pc;Show &Indicator;|pu;Show Grid &Lines;|;Conditional Formatting...;|pm;Show Summary &Footer;|pc;Show &Navigator;|sa;&Toolbars;|c;&Status Bar;|p;Legend;|p;&Messages;Ctrl+M@#popup_menu_reports_deck_mode@228@206@0@p;Deck &Registration Sheet 2021...;|p;Deck Registration Sheet 1999...;|p;Deck &Availability...;|p;Deck Combos...;|ps;&Missing Set Cards...;|p;&Combos from Collection...;|p;&Edition Availability...;|p;Card &Quantities...;|ps;Scorepad...;@#popup_menu_sub_cards_export_child@130@126@0@xp;&HTML;Ctrl+E|p;&PDF;|p;&Excel;|p;CSV;|p;&Plain Text;|p;&Xml;@#popup_menu_sub_cards_export_parent@217@496@0@dp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|dp;&Remove from Deck;Del|ps;&Add to Collection;|p;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|p;S&elect All;Ctrl+A|sa;&Print;|xa;&Export;|a;Copy as &Text;|p;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left@p;&HTML;Ctrl+E|p;&PDF;|p;&Excel;|p;CSV;|p;&Plain Text;|p;&Xml;#popup_menu_sub_cards_print_child@216@86@0@xp;&Print;Ctrl+P|p;Page &Setup...;|p;P&rint Preview...;Ctrl+Shift+P|p;&Designer...;Alt+P@#popup_menu_sub_cards_print_parent@217@496@0@dp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|dp;&Remove from Deck;Del|ps;&Add to Collection;|p;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|p;S&elect All;Ctrl+A|xsa;&Print;|a;&Export;|a;Copy as &Text;|p;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left@p;&Print;Ctrl+P|p;Page &Setup...;|p;P&rint Preview...;Ctrl+Shift+P|p;&Designer...;Alt+P#popup_menu_sub_view_show_grid_lines_child@105@86@0@kxpc;&Both;|p;&Horizontal;|p;&Vertical;|p;&None;@#popup_menu_sub_view_show_grid_lines_parent@214@626@0@h;Sort Order;|p;Sort by Edition & Card Name;|p;Sort by Card Name & Edition;|p;Sort...;|p;Clear Sort Order;|h;Group By;|;Group by Edition;|;Group by Type;|;Group by Color;|;Group by Rarity;|;Remove Grouping;|h;Cards;|p;&Legality;Ctrl+L|p;&Card Rules;Ctrl+T|p;Show Columns...;Ctrl+Alt+C|p;Best &Fit (all columns);|p;Columns Auto &Width;|p;Show &Group Box;|p;Full &Expand;|p;Full &Collapse;|ptc;Show &Header;|pc;Show &Indicator;|xpu;Show Grid &Lines;|;Conditional Formatting...;|pm;Show Summary &Footer;|pc;Show &Navigator;|sa;&Toolbars;|c;&Status Bar;|p;Legend;|p;&Messages;Ctrl+M@pc;&Both;|p;&Horizontal;|p;&Vertical;|p;&None;#popup_menu_sub_view_toolbars_child@119@216@0@kxc;&Standard;|c;&Cards;|c;&Search;|;&Edit;|;&Extended;|;&View;|;&Actions;|;&Navigator;|;&Deck;|s;&Customize...;@#popup_menu_sub_view_toolbars_parent@214@626@0@h;Sort Order;|p;Sort by Edition & Card Name;|p;Sort by Card Name & Edition;|p;Sort...;|p;Clear Sort Order;|h;Group By;|;Group by Edition;|;Group by Type;|;Group by Color;|;Group by Rarity;|;Remove Grouping;|h;Cards;|p;&Legality;Ctrl+L|p;&Card Rules;Ctrl+T|p;Show Columns...;Ctrl+Alt+C|p;Best &Fit (all columns);|p;Columns Auto &Width;|p;Show &Group Box;|p;Full &Expand;|p;Full &Collapse;|ptc;Show &Header;|pc;Show &Indicator;|pu;Show Grid &Lines;|;Conditional Formatting...;|pm;Show Summary &Footer;|pc;Show &Navigator;|xsa;&Toolbars;|c;&Status Bar;|p;Legend;|p;&Messages;Ctrl+M@c;&Standard;|c;&Cards;|c;&Search;|;&Edit;|;&Extended;|;&View;|;&Actions;|;&Navigator;|;&Deck;|s;&Customize...;#popup_menu_sel_file_h3@251@580@0@dp;&New...;Ctrl+N|dp;&Open...;Ctrl+O|dpa;&Reopen;|dps;&Save;Ctrl+S|dp;Save &As...;|dp;Sav&e All;Ctrl+Shift+S|dp;&Close;|dp;C&lose All;Ctrl+Shift+F4|dp;&Delete Deck;|dps;&Properties...;Ctrl+I|dp;Deck &Legality...;F6|dp;&Statistics...;F7|dp;Print Proxies...;|h;Mode;|x;Deck from Card Pool;Ctrl+F2|c;Collection from Card Pool;Ctrl+F3|;Deck from Collection;Ctrl+F4|p;To&ggle Mode;F12|;To&ggle Mode in Reverse;Shift+F12|ps;&Import...;|p;Update Prices...;|ps;Full Screen;Shift+F11|p;&Minimize;Ctrl+Alt+M|p;Minimize and &Lock;Ctrl+Alt+L|p;Stay on Top;|sp;E&xit;Alt+X@#popup_menu_sel_file_h4@251@580@0@dp;&New...;Ctrl+N|dp;&Open...;Ctrl+O|dpa;&Reopen;|dps;&Save;Ctrl+S|dp;Save &As...;|dp;Sav&e All;Ctrl+Shift+S|dp;&Close;|dp;C&lose All;Ctrl+Shift+F4|dp;&Delete Deck;|dps;&Properties...;Ctrl+I|dp;Deck &Legality...;F6|dp;&Statistics...;F7|dp;Print Proxies...;|h;Mode;|;Deck from Card Pool;Ctrl+F2|cx;Collection from Card Pool;Ctrl+F3|;Deck from Collection;Ctrl+F4|p;To&ggle Mode;F12|;To&ggle Mode in Reverse;Shift+F12|ps;&Import...;|p;Update Prices...;|ps;Full Screen;Shift+F11|p;&Minimize;Ctrl+Alt+M|p;Minimize and &Lock;Ctrl+Alt+L|p;Stay on Top;|sp;E&xit;Alt+X@#popup_menu_sel_file_h5@251@580@0@dp;&New...;Ctrl+N|dp;&Open...;Ctrl+O|dpa;&Reopen;|dps;&Save;Ctrl+S|dp;Save &As...;|dp;Sav&e All;Ctrl+Shift+S|dp;&Close;|dp;C&lose All;Ctrl+Shift+F4|dp;&Delete Deck;|dps;&Properties...;Ctrl+I|dp;Deck &Legality...;F6|dp;&Statistics...;F7|dp;Print Proxies...;|h;Mode;|;Deck from Card Pool;Ctrl+F2|c;Collection from Card Pool;Ctrl+F3|;Deck from Collection;Ctrl+F4|px;To&ggle Mode;F12|;To&ggle Mode in Reverse;Shift+F12|ps;&Import...;|p;Update Prices...;|ps;Full Screen;Shift+F11|p;&Minimize;Ctrl+Alt+M|p;Minimize and &Lock;Ctrl+Alt+L|p;Stay on Top;|sp;E&xit;Alt+X@#popup_menu_sel_file_h6@251@580@0@dp;&New...;Ctrl+N|dp;&Open...;Ctrl+O|dpa;&Reopen;|dps;&Save;Ctrl+S|dp;Save &As...;|dp;Sav&e All;Ctrl+Shift+S|dp;&Close;|dp;C&lose All;Ctrl+Shift+F4|dp;&Delete Deck;|dps;&Properties...;Ctrl+I|dp;Deck &Legality...;F6|dp;&Statistics...;F7|dp;Print Proxies...;|h;Mode;|;Deck from Card Pool;Ctrl+F2|c;Collection from Card Pool;Ctrl+F3|;Deck from Collection;Ctrl+F4|p;To&ggle Mode;F12|;To&ggle Mode in Reverse;Shift+F12|psx;&Import...;|p;Update Prices...;|ps;Full Screen;Shift+F11|p;&Minimize;Ctrl+Alt+M|p;Minimize and &Lock;Ctrl+Alt+L|p;Stay on Top;|sp;E&xit;Alt+X@#popup_menu_sel_file_h7@251@580@0@dp;&New...;Ctrl+N|dp;&Open...;Ctrl+O|dpa;&Reopen;|dps;&Save;Ctrl+S|dp;Save &As...;|dp;Sav&e All;Ctrl+Shift+S|dp;&Close;|dp;C&lose All;Ctrl+Shift+F4|dp;&Delete Deck;|dps;&Properties...;Ctrl+I|dp;Deck &Legality...;F6|dp;&Statistics...;F7|dp;Print Proxies...;|h;Mode;|;Deck from Card Pool;Ctrl+F2|c;Collection from Card Pool;Ctrl+F3|;Deck from Collection;Ctrl+F4|p;To&ggle Mode;F12|;To&ggle Mode in Reverse;Shift+F12|ps;&Import...;|p;Update Prices...;|psx;Full Screen;Shift+F11|p;&Minimize;Ctrl+Alt+M|p;Minimize and &Lock;Ctrl+Alt+L|p;Stay on Top;|sp;E&xit;Alt+X@#popup_menu_sel_file_h8@251@580@0@dp;&New...;Ctrl+N|dp;&Open...;Ctrl+O|dpa;&Reopen;|dps;&Save;Ctrl+S|dp;Save &As...;|dp;Sav&e All;Ctrl+Shift+S|dp;&Close;|dp;C&lose All;Ctrl+Shift+F4|dp;&Delete Deck;|dps;&Properties...;Ctrl+I|dp;Deck &Legality...;F6|dp;&Statistics...;F7|dp;Print Proxies...;|h;Mode;|;Deck from Card Pool;Ctrl+F2|c;Collection from Card Pool;Ctrl+F3|;Deck from Collection;Ctrl+F4|p;To&ggle Mode;F12|;To&ggle Mode in Reverse;Shift+F12|ps;&Import...;|p;Update Prices...;|ps;Full Screen;Shift+F11|px;&Minimize;Ctrl+Alt+M|p;Minimize and &Lock;Ctrl+Alt+L|p;Stay on Top;|sp;E&xit;Alt+X@#popup_menu_sel_file_h10@251@580@0@dp;&New...;Ctrl+N|dp;&Open...;Ctrl+O|dpa;&Reopen;|dps;&Save;Ctrl+S|dp;Save &As...;|dp;Sav&e All;Ctrl+Shift+S|dp;&Close;|dp;C&lose All;Ctrl+Shift+F4|dp;&Delete Deck;|dps;&Properties...;Ctrl+I|dp;Deck &Legality...;F6|dp;&Statistics...;F7|dp;Print Proxies...;|h;Mode;|;Deck from Card Pool;Ctrl+F2|c;Collection from Card Pool;Ctrl+F3|;Deck from Collection;Ctrl+F4|p;To&ggle Mode;F12|;To&ggle Mode in Reverse;Shift+F12|ps;&Import...;|p;Update Prices...;|ps;Full Screen;Shift+F11|p;&Minimize;Ctrl+Alt+M|p;Minimize and &Lock;Ctrl+Alt+L|p;Stay on Top;|sxp;E&xit;Alt+X@#popup_menu_sel_cards_h2@217@496@0@dp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|dp;&Remove from Deck;Del|psx;&Add to Collection;|p;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|p;S&elect All;Ctrl+A|sa;&Print;|a;&Export;|a;Copy as &Text;|p;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left@#popup_menu_sel_cards_h3@217@496@0@dp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|dp;&Remove from Deck;Del|ps;&Add to Collection;|px;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|p;S&elect All;Ctrl+A|sa;&Print;|a;&Export;|a;Copy as &Text;|p;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left@#popup_menu_sel_cards_h4@217@496@0@dp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|dp;&Remove from Deck;Del|ps;&Add to Collection;|p;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|px;S&elect All;Ctrl+A|sa;&Print;|a;&Export;|a;Copy as &Text;|p;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left@#popup_menu_sel_cards_h5@217@496@0@dp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|dp;&Remove from Deck;Del|ps;&Add to Collection;|p;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|p;S&elect All;Ctrl+A|sax;&Print;|a;&Export;|a;Copy as &Text;|p;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left@#popup_menu_sel_cards_h6@217@496@0@dp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|dp;&Remove from Deck;Del|ps;&Add to Collection;|p;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|p;S&elect All;Ctrl+A|sa;&Print;|ax;&Export;|a;Copy as &Text;|p;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left@#popup_menu_sel_cards_h7@217@496@0@dp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|dp;&Remove from Deck;Del|ps;&Add to Collection;|p;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|p;S&elect All;Ctrl+A|sa;&Print;|a;&Export;|a;Copy as &Text;|px;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left@#popup_menu_sel_search_h2@227@488@0@p;&Filter Top...;F3|p;&Filter Bottom...;Shift+F3|px;&Advanced Filter...;Ctrl+Alt+F|p;Reset All Filters;|h;General Filter;|p;&Show Latest Reprints Only;|dpck;All Cards;|p;MTG Online Only;|;Wa&gic the Homebrew Only;|h;Search;|p;&Search...;Ctrl+F|dp;&Next;Ctrl+Down|dp;&Previous;Ctrl+Up|dp;&Cancel;Ctrl+Shift+F|h;Go to;|p;&First;|p;Pre&vious Page;|p;&Previous Card;|p;&Next Card;|p;Ne&xt Page;|p;&Last;|ps;To&ggle Bookmark;Ctrl+Shift+1|dp;Go to Bookmark;Ctrl+1@#popup_menu_sel_search_h4@227@488@0@p;&Filter Top...;F3|p;&Filter Bottom...;Shift+F3|p;&Advanced Filter...;Ctrl+Alt+F|p;Reset All Filters;|h;General Filter;|p;&Show Latest Reprints Only;|dpck;All Cards;|px;MTG Online Only;|;Wa&gic the Homebrew Only;|h;Search;|p;&Search...;Ctrl+F|dp;&Next;Ctrl+Down|dp;&Previous;Ctrl+Up|dp;&Cancel;Ctrl+Shift+F|h;Go to;|p;&First;|p;Pre&vious Page;|p;&Previous Card;|p;&Next Card;|p;Ne&xt Page;|p;&Last;|ps;To&ggle Bookmark;Ctrl+Shift+1|dp;Go to Bookmark;Ctrl+1@#popup_menu_sel_search_h5@227@488@0@p;&Filter Top...;F3|p;&Filter Bottom...;Shift+F3|p;&Advanced Filter...;Ctrl+Alt+F|p;Reset All Filters;|h;General Filter;|p;&Show Latest Reprints Only;|dpck;All Cards;|p;MTG Online Only;|;Wa&gic the Homebrew Only;|h;Search;|px;&Search...;Ctrl+F|dp;&Next;Ctrl+Down|dp;&Previous;Ctrl+Up|dp;&Cancel;Ctrl+Shift+F|h;Go to;|p;&First;|p;Pre&vious Page;|p;&Previous Card;|p;&Next Card;|p;Ne&xt Page;|p;&Last;|ps;To&ggle Bookmark;Ctrl+Shift+1|dp;Go to Bookmark;Ctrl+1@#popup_menu_sel_search_h6@227@488@0@p;&Filter Top...;F3|p;&Filter Bottom...;Shift+F3|p;&Advanced Filter...;Ctrl+Alt+F|p;Reset All Filters;|h;General Filter;|p;&Show Latest Reprints Only;|dpck;All Cards;|p;MTG Online Only;|;Wa&gic the Homebrew Only;|h;Search;|p;&Search...;Ctrl+F|dp;&Next;Ctrl+Down|dp;&Previous;Ctrl+Up|dp;&Cancel;Ctrl+Shift+F|h;Go to;|px;&First;|p;Pre&vious Page;|p;&Previous Card;|p;&Next Card;|p;Ne&xt Page;|p;&Last;|ps;To&ggle Bookmark;Ctrl+Shift+1|dp;Go to Bookmark;Ctrl+1@#popup_menu_sel_search_h7@227@488@0@p;&Filter Top...;F3|p;&Filter Bottom...;Shift+F3|p;&Advanced Filter...;Ctrl+Alt+F|p;Reset All Filters;|h;General Filter;|p;&Show Latest Reprints Only;|dpck;All Cards;|p;MTG Online Only;|;Wa&gic the Homebrew Only;|h;Search;|p;&Search...;Ctrl+F|dp;&Next;Ctrl+Down|dp;&Previous;Ctrl+Up|dp;&Cancel;Ctrl+Shift+F|h;Go to;|p;&First;|p;Pre&vious Page;|p;&Previous Card;|px;&Next Card;|p;Ne&xt Page;|p;&Last;|ps;To&ggle Bookmark;Ctrl+Shift+1|dp;Go to Bookmark;Ctrl+1@#popup_menu_sel_search_h8@227@488@0@p;&Filter Top...;F3|p;&Filter Bottom...;Shift+F3|p;&Advanced Filter...;Ctrl+Alt+F|p;Reset All Filters;|h;General Filter;|p;&Show Latest Reprints Only;|dpck;All Cards;|p;MTG Online Only;|;Wa&gic the Homebrew Only;|h;Search;|p;&Search...;Ctrl+F|dp;&Next;Ctrl+Down|dp;&Previous;Ctrl+Up|dp;&Cancel;Ctrl+Shift+F|h;Go to;|p;&First;|p;Pre&vious Page;|p;&Previous Card;|p;&Next Card;|p;Ne&xt Page;|p;&Last;|psx;To&ggle Bookmark;Ctrl+Shift+1|dp;Go to Bookmark;Ctrl+1@#popup_menu_sel_view_h1@214@626@0@h;Sort Order;|p;Sort by Edition & Card Name;|p;Sort by Card Name & Edition;|px;Sort...;|p;Clear Sort Order;|h;Group By;|;Group by Edition;|;Group by Type;|;Group by Color;|;Group by Rarity;|;Remove Grouping;|h;Cards;|p;&Legality;Ctrl+L|p;&Card Rules;Ctrl+T|p;Show Columns...;Ctrl+Alt+C|p;Best &Fit (all columns);|p;Columns Auto &Width;|p;Show &Group Box;|p;Full &Expand;|p;Full &Collapse;|ptc;Show &Header;|pc;Show &Indicator;|pu;Show Grid &Lines;|;Conditional Formatting...;|pm;Show Summary &Footer;|pc;Show &Navigator;|sa;&Toolbars;|c;&Status Bar;|p;Legend;|p;&Messages;Ctrl+M@#popup_menu_sel_view_h3@214@626@0@h;Sort Order;|p;Sort by Edition & Card Name;|p;Sort by Card Name & Edition;|p;Sort...;|p;Clear Sort Order;|h;Group By;|;Group by Edition;|;Group by Type;|;Group by Color;|x;Group by Rarity;|;Remove Grouping;|h;Cards;|p;&Legality;Ctrl+L|p;&Card Rules;Ctrl+T|p;Show Columns...;Ctrl+Alt+C|p;Best &Fit (all columns);|p;Columns Auto &Width;|p;Show &Group Box;|p;Full &Expand;|p;Full &Collapse;|ptc;Show &Header;|pc;Show &Indicator;|pu;Show Grid &Lines;|;Conditional Formatting...;|pm;Show Summary &Footer;|pc;Show &Navigator;|sa;&Toolbars;|c;&Status Bar;|p;Legend;|p;&Messages;Ctrl+M@#popup_menu_sel_view_h4@214@626@0@h;Sort Order;|p;Sort by Edition & Card Name;|p;Sort by Card Name & Edition;|p;Sort...;|p;Clear Sort Order;|h;Group By;|;Group by Edition;|;Group by Type;|;Group by Color;|;Group by Rarity;|;Remove Grouping;|h;Cards;|p;&Legality;Ctrl+L|p;&Card Rules;Ctrl+T|px;Show Columns...;Ctrl+Alt+C|p;Best &Fit (all columns);|p;Columns Auto &Width;|p;Show &Group Box;|p;Full &Expand;|p;Full &Collapse;|ptc;Show &Header;|pc;Show &Indicator;|pu;Show Grid &Lines;|;Conditional Formatting...;|pm;Show Summary &Footer;|pc;Show &Navigator;|sa;&Toolbars;|c;&Status Bar;|p;Legend;|p;&Messages;Ctrl+M@#popup_menu_sel_view_h5@214@626@0@h;Sort Order;|p;Sort by Edition & Card Name;|p;Sort by Card Name & Edition;|p;Sort...;|p;Clear Sort Order;|h;Group By;|;Group by Edition;|;Group by Type;|;Group by Color;|;Group by Rarity;|;Remove Grouping;|h;Cards;|p;&Legality;Ctrl+L|p;&Card Rules;Ctrl+T|p;Show Columns...;Ctrl+Alt+C|p;Best &Fit (all columns);|p;Columns Auto &Width;|p;Show &Group Box;|p;Full &Expand;|p;Full &Collapse;|ptc;Show &Header;|pc;Show &Indicator;|pu;Show Grid &Lines;|x;Conditional Formatting...;|pm;Show Summary &Footer;|pc;Show &Navigator;|sa;&Toolbars;|c;&Status Bar;|p;Legend;|p;&Messages;Ctrl+M@#popup_menu_sel_view_h6@214@626@0@h;Sort Order;|p;Sort by Edition & Card Name;|p;Sort by Card Name & Edition;|p;Sort...;|p;Clear Sort Order;|h;Group By;|;Group by Edition;|;Group by Type;|;Group by Color;|;Group by Rarity;|;Remove Grouping;|h;Cards;|p;&Legality;Ctrl+L|p;&Card Rules;Ctrl+T|p;Show Columns...;Ctrl+Alt+C|p;Best &Fit (all columns);|p;Columns Auto &Width;|p;Show &Group Box;|p;Full &Expand;|p;Full &Collapse;|ptc;Show &Header;|pc;Show &Indicator;|pu;Show Grid &Lines;|;Conditional Formatting...;|pm;Show Summary &Footer;|pc;Show &Navigator;|sax;&Toolbars;|c;&Status Bar;|p;Legend;|p;&Messages;Ctrl+M@#popup_menu_sel_tools_h1@255@166@0@;&Locate My Collection...;|x;Check Collection Inte&grity;|;&Backup Collection...;|s;Open Installation Folder...;|;Open Configuration Folder...;|;Open My Decks Folder...;Ctrl+Alt+F|ps;Options;F10@#popup_menu_sel_tools_h2@255@166@0@;&Locate My Collection...;|;Check Collection Inte&grity;|;&Backup Collection...;|s;Open Installation Folder...;|x;Open Configuration Folder...;|;Open My Decks Folder...;Ctrl+Alt+F|ps;Options;F10@#popup_menu_sel_tools_h3@255@166@0@;&Locate My Collection...;|;Check Collection Inte&grity;|;&Backup Collection...;|s;Open Installation Folder...;|;Open Configuration Folder...;|;Open My Decks Folder...;Ctrl+Alt+F|psx;Options;F10@#popup_menu_sel_cardart_h2@189@332@0@h;Card Art;|p;Preview...;|;Open Containing Folder;|p;&Export...;|x;Copy to Clipboard;|h;Size;|;480 x 680 Pixels;|;312 x 445 Pixels;|c;200 x 285 Pixels;|;&Resize to Fit;Ctrl+Alt+A|spc;Ali&gn Left;|p;Ali&gn Right;|p;&Top;|pc;&Bottom;|s;Download All Art...;@#popup_menu_sel_cardart_h3@189@332@0@h;Card Art;|p;Preview...;|;Open Containing Folder;|p;&Export...;|;Copy to Clipboard;|h;Size;|;480 x 680 Pixels;|x;312 x 445 Pixels;|c;200 x 285 Pixels;|;&Resize to Fit;Ctrl+Alt+A|spc;Ali&gn Left;|p;Ali&gn Right;|p;&Top;|pc;&Bottom;|s;Download All Art...;@#popup_menu_sel_help_h1@191@216@0@p;MTG Studio &Help...;F1|px;&Discord Channel...;|p;&Game Rules...;|p;&Version History...;|p;Check for Update...;|ps;MTG Studio H&omepage...;|p;&Bug Report...;|p;&Request a Feature...;|;Report Missing Card...;|p;&About MTG Studio;@#popup_menu_sel_help_h2@191@216@0@p;MTG Studio &Help...;F1|p;&Discord Channel...;|p;&Game Rules...;|p;&Version History...;|px;Check for Update...;|ps;MTG Studio H&omepage...;|p;&Bug Report...;|p;&Request a Feature...;|;Report Missing Card...;|p;&About MTG Studio;@#popup_menu_sel_help_h3@191@216@0@p;MTG Studio &Help...;F1|p;&Discord Channel...;|p;&Game Rules...;|p;&Version History...;|p;Check for Update...;|ps;MTG Studio H&omepage...;|px;&Bug Report...;|p;&Request a Feature...;|;Report Missing Card...;|p;&About MTG Studio;@#popup_menu_sel_help_h4@191@216@0@p;MTG Studio &Help...;F1|p;&Discord Channel...;|p;&Game Rules...;|p;&Version History...;|p;Check for Update...;|ps;MTG Studio H&omepage...;|p;&Bug Report...;|p;&Request a Feature...;|;Report Missing Card...;|px;&About MTG Studio;@#popup_menu_sel_online_h1@162@86@0@p;&Gatherer...;Ctrl+G|px;&Boardgames Rules...;|p;eBay Sales...;|p;Google Images...;@#popup_menu_sel_online_h2@162@86@0@p;&Gatherer...;Ctrl+G|p;&Boardgames Rules...;|px;eBay Sales...;|p;Google Images...;@#popup_menu_sel_reports_h1@228@206@0@dp;Deck &Registration Sheet 2021...;|dp;Deck Registration Sheet 1999...;|dp;Deck &Availability...;|dp;Deck Combos...;|psx;&Missing Set Cards...;|p;&Combos from Collection...;|p;&Edition Availability...;|p;Card &Quantities...;|ps;Scorepad...;@#popup_menu_sel_reports_h2@228@206@0@dp;Deck &Registration Sheet 2021...;|dp;Deck Registration Sheet 1999...;|dp;Deck &Availability...;|dp;Deck Combos...;|ps;&Missing Set Cards...;|px;&Combos from Collection...;|p;&Edition Availability...;|p;Card &Quantities...;|ps;Scorepad...;@#popup_menu_sel_reports_h3@228@206@0@dp;Deck &Registration Sheet 2021...;|dp;Deck Registration Sheet 1999...;|dp;Deck &Availability...;|dp;Deck Combos...;|ps;&Missing Set Cards...;|p;&Combos from Collection...;|px;&Edition Availability...;|p;Card &Quantities...;|ps;Scorepad...;@#popup_menu_sel_reports_h4@228@206@0@dp;Deck &Registration Sheet 2021...;|dp;Deck Registration Sheet 1999...;|dp;Deck &Availability...;|dp;Deck Combos...;|ps;&Missing Set Cards...;|p;&Combos from Collection...;|p;&Edition Availability...;|px;Card &Quantities...;|ps;Scorepad...;@" }
