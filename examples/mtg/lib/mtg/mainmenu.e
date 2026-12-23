// The ten drop-down menus of MTG Studio's main window (v3's TdxBarSubItems): each command's label, shortcut and flags as the live menus show them
// (d disabled, p pictured, s separator before, a submenu, c checked, h header, u split, t table picture, m sigma picture, x highlighted), the pictures
// from mtg.menupics. The text is the captures'; `commands` makes the library's BarCommands of one menu.
use e.mem
use e.str as strs
use e.ui.control
use e.ui.navigation
use e.ui.widget
use mtg.menupics

fn command(action: widget.Submit, label: str, shortcut: str, enabled: bool, separated: bool) -> navigation.BarCommand {
    var c: navigation.BarCommand = zero
    c.label = label
    c.shortcut = shortcut
    c.enabled = enabled
    c.separated = separated
    c.action = action
    ret c
}

fn has_flag(flags: str, flag: u8) -> bool {
    var i = 0usize
    while i < flags.len {
        if flags[i] == flag { ret true }
        i += 1usize
    }
    ret false
}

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

// What a command does, by its label (0: nothing yet). screens.menu_command runs them.
fn action_of(label: str) -> usize {
    let labels = [30]str{ "&Properties...", "Deck &Legality...", "&Statistics...", "To&ggle Mode", "To&ggle Mode in Reverse", "Update Prices...", "&Filter Top...", "&Filter Bottom...", "&Search...", "&Missing Set Cards...", "Options", "&About MTG Studio", "&Messages", "Preview...", "Sort...", "Clear Sort Order", "Full &Expand", "Full &Collapse", "Best &Fit (all columns)", "Conditional Formatting...", "&Both", "&Horizontal", "&Vertical", "&None", "&First", "&Last", "Pre&vious Page", "Ne&xt Page", "&Previous Card", "&Next Card" }
    var i = 0usize
    while i < 30usize {
        if strs.eq(label, labels[i]) { ret i + 1usize }
        i += 1usize
    }
    ret 0usize
}

// The rows with a submenu: 1 View > Toolbars, 2 Cards > Print, 3 Cards > Export, 4 View > Show Grid Lines, and their items.
fn submenu_of(label: str) -> (usize, str) {
    if strs.eq(label, "&Toolbars") { ret (1usize, "cx;&Standard;|c;&Cards;|c;&Search;|;&Edit;|;E&xtended;|;&View;|;&Actions;|;&Navigator;|;Deck;|s;C&ustomize...;") }
    if strs.eq(label, "&Print") { ret (2usize, "px;&Print;Ctrl+P|p;&Page Setup...;|p;Print Pre&view...;Ctrl+Shift+P|p;&Designer...;Alt+P") }
    if strs.eq(label, "&Export") { ret (3usize, "px;&HTML;Ctrl+E|p;&PDF;|p;E&xcel;|p;&CSV;|p;Plain &Text;|p;X&ml;") }
    if strs.eq(label, "Show Grid &Lines") { ret (4usize, "px;&Both;|p;&Horizontal;|p;&Vertical;|p;&None;") }
    ret (0usize, "")
}

fn parse_items(a: *mem.Arena, picks: []const widget.Submit, text: str, room: usize, opened: u8, subs: []const widget.Submit) -> ([]navigation.BarCommand, err) {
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
        var c = command(picks[action_of(label)], label, shortcut, !has_flag(flags, 100u8), has_flag(flags, 115u8))
        c.header = has_flag(flags, 104u8)
        c.checked = has_flag(flags, 99u8)
        c.split = has_flag(flags, 117u8)
        if has_flag(flags, 112u8) {
            c.pictured = true
            c.glyph = .Picture
            if has_flag(flags, 116u8) { c.glyph = .Table }
            if has_flag(flags, 109u8) { c.glyph = .Sigma }
            let framed = c.checked || has_flag(flags, 120u8)
            let (bare, bare_error) = unmark(a, label)
            if bare_error != ok { ret (zero, bare_error) }
            let (art, art_error) = menupics.item_art(a, label, bare, c.enabled, framed)
            if art_error != ok { ret (zero, art_error) }
            if art.len == 256usize { c.art = art }
        }
        // x: the highlighted row (a keyboard's selection in the captures).
        c.selected = has_flag(flags, 120u8)
        // k: the checked slot's dither takes the other phase (it follows the window's screen position).
        c.dither_flip = has_flag(flags, 107u8)
        if has_flag(flags, 97u8) { c.submenu = list[room..room + 1usize] }
        // a row with a submenu has its items; the one open is highlighted
        let (id, items) = submenu_of(label)
        if id != 0usize && subs.len >= id {
            let (inner, inner_error) = parse_items(a, picks, items, 12usize, 0u8, subs[0usize..0usize])
            if inner_error != ok { ret (zero, inner_error) }
            c.submenu = inner
            c.submenu_toggle = subs[id - 1usize]
            if usize(opened) == id {
                c.selected = true
                c.submenu_open = true
            }
        }
        list[n] = c
        n += 1usize
    }
    list[room] = command(picks[0usize], "Sub", "", true, false)
    ret (list[0usize..n], ok)
}

fn items_of(menu: usize) -> str {
    if menu == 0usize { ret "dp;&New...;Ctrl+N|dp;&Open...;Ctrl+O|dpa;&Reopen;|dps;&Save;Ctrl+S|dp;Save &As...;|dp;Sav&e All;Ctrl+Shift+S|dp;&Close;|dp;C&lose All;Ctrl+Shift+F4|dp;&Delete Deck;|dps;&Properties...;Ctrl+I|dp;Deck &Legality...;F6|dp;&Statistics...;F7|dp;Print Proxies...;|h;Mode;|;Deck from Card Pool;Ctrl+F2|c;Collection from Card Pool;Ctrl+F3|;Deck from Collection;Ctrl+F4|p;To&ggle Mode;F12|;To&ggle Mode in Reverse;Shift+F12|ps;&Import...;|p;Update Prices...;|ps;Full Screen;Shift+F11|p;&Minimize;Ctrl+Alt+M|p;Minimize and &Lock;Ctrl+Alt+L|p;Stay on Top;|ps;Exit;Alt+X" }
    if menu == 1usize { ret "dp;&Add to Deck;|dp;Add &4 to Deck;Ctrl+Ins|dp;Add to Sideboard;|dp;&Remove from Deck;Del|ps;&Add to Collection;|p;Add &Foil to Collection;|dp;Remove from Collection;Del|dps;&Increase Quantity;Num +|dp;&Toggle Quantity;Ctrl+Alt+T|dp;&Decrease Quantity;Num -|d;Batch Update Selected...;|dp;Delete All;Ctrl+Alt+Shift+Del|dps;Cu&t;Ctrl+X|dp;&Copy;Ctrl+C|dp;&Paste;Ctrl+V|p;S&elect All;Ctrl+A|sa;&Print;|a;&Export;|a;Copy as &Text;|p;&Lock Collection;|dps;Next Deck;Ctrl+Right|dp;Previous Deck;Ctrl+Left" }
    if menu == 2usize { ret "p;&Filter Top...;F3|p;&Filter Bottom...;Shift+F3|p;&Advanced Filter...;Ctrl+Alt+F|p;Reset All Filters;|h;General Filter;|p;&Show Latest Reprints Only;|dpck;All Cards;|p;MTG Online Only;|;Wa&gic the Homebrew Only;|h;Search;|p;&Search...;Ctrl+F|dp;&Next;Ctrl+Down|dp;&Previous;Ctrl+Up|dp;&Cancel;Ctrl+Shift+F|h;Go to;|p;&First;|p;Pre&vious Page;|p;&Previous Card;|p;&Next Card;|p;Ne&xt Page;|p;&Last;|ps;To&ggle Bookmark;Ctrl+Shift+1|dp;Go to Bookmark;Ctrl+1" }
    if menu == 3usize { ret "h;Sort Order;|p;Sort by Edition & Card Name;|p;Sort by Card Name & Edition;|p;Sort...;|p;Clear Sort Order;|h;Group By;|;Group by Edition;|;Group by Type;|;Group by Color;|;Group by Rarity;|;Remove Grouping;|h;Cards;|p;&Legality;Ctrl+L|p;&Card Rules;Ctrl+T|p;Show Columns...;Ctrl+Alt+C|p;Best &Fit (all columns);|p;Columns Auto &Width;|p;Show &Group Box;|p;Full &Expand;|p;Full &Collapse;|ptc;Show &Header;|pc;Show &Indicator;|pu;Show Grid &Lines;|;Conditional Formatting...;|pm;Show Summary &Footer;|pc;Show &Navigator;|sa;&Toolbars;|c;&Status Bar;|p;Legend;|p;&Messages;Ctrl+M" }
    if menu == 4usize { ret "h;Card Art;|p;Preview...;|;Open Containing Folder;|p;&Export...;|;Copy to Clipboard;|h;Size;|;480 x 680 Pixels;|;312 x 445 Pixels;|c;200 x 285 Pixels;|;&Resize to Fit;Ctrl+Alt+A|spc;Ali&gn Left;|p;Ali&gn Right;|p;&Top;|pc;&Bottom;|s;Download All Art...;" }
    if menu == 5usize { ret "p;&Gatherer...;Ctrl+G|p;&Boardgames Rules...;|p;eBay Sales...;|p;Google Images...;" }
    if menu == 6usize { ret "dp;Deck &Registration Sheet 2021...;|dp;Deck Registration Sheet 1999...;|dp;Deck &Availability...;|dp;Deck Combos...;|ps;&Missing Set Cards...;|p;&Combos from Collection...;|p;&Edition Availability...;|p;Card &Quantities...;|ps;Scorepad...;" }
    if menu == 7usize { ret ";&Locate My Collection...;|;Check Collection Inte&grity;|;&Backup Collection...;|s;Open Installation Folder...;|;Open Configuration Folder...;|;Open My Decks Folder...;Ctrl+Alt+F|ps;Options;F10" }
    if menu == 8usize { ret "p;&Debug...;" }
    if menu == 9usize { ret "p;MTG Studio &Help...;F1|p;&Discord Channel...;|p;&Game Rules...;|p;&Version History...;|p;Check for Update...;|ps;MTG Studio H&omepage...;|p;&Bug Report...;|p;&Request a Feature...;|;Report Missing Card...;|p;&About MTG Studio;" }
    ret ""
}

// Menu `menu` (0 File .. 9 Help) as library commands, bound to `picks[action_of(label)]`. `opened` is the submenu shown (see
// submenu_of), `subs` what each of those rows' taps call.
fn commands(a: *mem.Arena, menu: usize, picks: []const widget.Submit, opened: u8, subs: []const widget.Submit) -> ([]navigation.BarCommand, err) {
    let (list, list_error) = parse_items(a, picks, items_of(menu), 64usize, opened, subs)
    ret (list, list_error)
}
