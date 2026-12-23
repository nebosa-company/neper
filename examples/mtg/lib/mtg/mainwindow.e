// MTG Studio's main window (v3's TMainForm): the title bar, the dxBar main menu and, below it, the toolbars, the card panel,
// the two grids and the status bar. This module builds it region by region from the library's controls; what follows the menu
// bar is not built yet.
use e.mem
use e.gfx.paint
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.layout as ui_layout
use e.ui.navigation
use e.ui.overlay
use e.ui.style
use mtg.apptheme
use e.ui.widget
use e.gfx.scene
use mtg.delphiimg
use mtg.maingrids
use mtg.mainmenu
use e.str
use e.text.fontset as fontset
use e.ui.html_view as view
use mtg.reportview

// The main window's state: the title the form shows.
type MainWindow = struct { title: str, card: scene.TextureId, have_card: bool, rules: *view.View, grids: *maingrids.Main, open: usize, deck: bool, page_w: f32, submenu: u8, run: fn(*MainWindow, *dg.Grid, usize), can_run: bool }

fn width() -> f32 { ret 784.0 }

// The Rules page under the counters (v3's TChromium, 277 x 129): the card's name, its details, the rules and the notes, on the
// face colour #D4D0C8, Verdana 11 / 13 px.
// the page's opening: the style (face colour #D4D0C8, Verdana) and the body tag
fn rules_head() -> str { ret "<html><head><style>body{margin:0;padding:0 0 0 4px;font:11.5px/13px Verdana,sans-serif;color:#222;background:#d4d0c8}b{color:#000}b.g{color:#008000;font-size:12.5px}span.r{color:#800000}p{margin:0}</style></head><body>" }

fn open_rules(a: *mem.Arena, mw: *MainWindow, fonts: *fontset.Set) -> err {
    let (html, html_error) = str.concat(a, rules_head(), "<p><b class=g>\"Ancestral Recall\"</b></p><p style=\"margin-top:11px\"><b>Color</b> = Blue <b>Type</b> = Instant <b>Cost</b> = <br><b>Edition</b> = Vintage Masters (VMA) <b>Rarity</b> = Bonus</p><p style=\"margin-top:13px\"><b>CARD RULES:</b><br><span class=r>Target player draws</span> three cards.</p><p style=\"margin-top:13px\"><b>CARD NOTES:</b></p></body></html>")
    if html_error != ok { ret html_error }
    ret open_rules_html(a, mw, fonts, html, 262.0)
}

// The same page for another card: the capture of the empty pool shows Gargantos, the Endbringer.
fn open_rules_html(a: *mem.Arena, mw: *MainWindow, fonts: *fontset.Set, html: str, page_w: f32) -> err {
    mw.page_w = page_w
    let no_sheets = apptheme.sheets()
    let (v, open_error) = view.open(a, html, no_sheets, fonts, view.no_images(), page_w + 15.0, 129.0)
    if open_error != ok { ret open_error }
    mw.rules = v
    ret ok
}
fn body_h() -> f32 { ret 561.0 }

fn nothing(ctx: *void) -> err { ret ok }

fn windows_theme(a: *mem.Arena, grid: *dg.Grid) -> (control.Theme, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    ret (control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }, ok)
}

// The main menu: v3's ten titles, the letter after the & is the mnemonic.
type MenuTap = struct { mw: *MainWindow, at: usize }

fn on_menu_title(ctx: *void) -> err {
    let tap = mem.cast[*MenuTap](ctx)
    if tap.mw.open == tap.at { tap.mw.open = 99usize } else { tap.mw.open = tap.at }
    tap.mw.submenu = 0u8
    ret ok
}

// The row's tap opens its submenu and, open, closes it: the runtime sends both as the pointer rests on rows.
fn on_menu_submenu(ctx: *void) -> err {
    let tap = mem.cast[*MenuTap](ctx)
    if usize(tap.mw.submenu) == tap.at { tap.mw.submenu = 0u8 } else { tap.mw.submenu = u8(tap.at) }
    ret ok
}

// A menu item's tap: `run` (screens) does action `id`; the library closes the menus itself, through the title's toggle.
type MenuPick = struct { mw: *MainWindow, grid: *dg.Grid, id: usize }

fn on_menu_pick(ctx: *void) -> err {
    let pick = mem.cast[*MenuPick](ctx)
    if pick.mw.can_run { pick.mw.run(pick.mw, pick.grid, pick.id) }
    ret ok
}

fn main_menu(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, mw: *MainWindow) -> (widget.Node, err) {
    let titles = [10]str{ "&File", "&Cards", "&Search", "&View", "Card &Art", "&Online", "&Reports", "&Tools", "A&dmin", "&Help" }
    let (menus, menus_error) = mem.alloc[navigation.BarMenu](a, 10usize)
    if menus_error != ok { ret (zero, control.TooLarge) }
    let (toggles, toggles_error) = mem.alloc[widget.Submit](a, 10usize)
    if toggles_error != ok { ret (zero, control.TooLarge) }
    // ten title taps, then the four submenu rows'
    let (taps, taps_error) = mem.alloc[MenuTap](a, 14usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (subs, subs_error) = mem.alloc[widget.Submit](a, 4usize)
    if subs_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 4usize {
        taps[10usize + i] = MenuTap { mw: mw, at: i + 1usize }
        subs[i] = widget.Submit { ctx: mem.cast[*void](&taps[10usize + i]), invoke: on_menu_submenu }
        i += 1usize
    }
    // one action per id (mainmenu.action_of), 0 for the items with nothing to do yet
    let (picks, picks_error) = mem.alloc[widget.Submit](a, 31usize)
    if picks_error != ok { ret (zero, control.TooLarge) }
    let (chosen, chosen_error) = mem.alloc[MenuPick](a, 31usize)
    if chosen_error != ok { ret (zero, control.TooLarge) }
    picks[0usize] = widget.Submit { ctx: zero, invoke: nothing }
    i = 1usize
    while i < 31usize {
        chosen[i] = MenuPick { mw: mw, grid: grid, id: i }
        picks[i] = widget.Submit { ctx: mem.cast[*void](&chosen[i]), invoke: on_menu_pick }
        i += 1usize
    }
    i = 0usize
    while i < 10usize {
        taps[i] = MenuTap { mw: mw, at: i }
        toggles[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: on_menu_title }
        let (commands, commands_error) = mainmenu.commands(a, i, picks[0usize..31usize], mw.submenu, subs[0usize..4usize])
        if commands_error != ok { ret (zero, commands_error) }
        menus[i] = navigation.BarMenu { label: titles[i], commands: commands }
        i += 1usize
    }
    let (bar, bar_error) = navigation.menu_bar_of(a, grid.key + dg.MENU_KEY + 853700u64, wt, "Main menu", menus[0usize..10usize], mw.open, toggles[0usize..10usize])
    ret (bar, bar_error)
}

// One dxBar of picture buttons: `ids` are mtg.delphiimg pictures (from 100 up the disabled ones, bar the two Add to Collection
// buttons, which v3 enables with a card current), `rules` mark the
// buttons that begin a group (a separator before them).
fn toolbar(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, base: u64, ids: []const usize, rules: []const bool, grip: bool) -> (widget.Node, err) {
    let (nodes, nodes_error) = mem.alloc[widget.Node](a, 2usize * ids.len)
    if nodes_error != ok { ret (zero, control.TooLarge) }
    let (action, action_error) = mem.alloc[widget.Submit](a, 1usize)
    if action_error != ok { ret (zero, control.TooLarge) }
    action[0usize] = widget.Submit { ctx: zero, invoke: nothing }
    var n = 0usize
    var i = 0usize
    while i < ids.len {
        if rules[i] {
            let (rule, rule_error) = navigation.windows_bar_separator(a, 21.0)
            if rule_error != ok { ret (zero, rule_error) }
            nodes[n] = rule
            n += 1usize
        }
        let (pic, pic_error) = reportview.picture(a, ids[i])
        if pic_error != ok { ret (zero, pic_error) }
        let (button, button_error) = control.windows_glyph_toggle_picture(a, grid.key + dg.MENU_KEY + base + u64(i), wt, .Add, "", &action[0usize], ids[i] < 100usize || ids[i] == 125usize || ids[i] == 126usize, false, 0.0, pic, true)
        if button_error != ok { ret (zero, button_error) }
        nodes[n] = button
        n += 1usize
        i += 1usize
    }
    let (strip, strip_error) = navigation.windows_bar_strip(a, nodes[0usize..n], 26.0, grip, 0.0, false, 16777215u32, false)
    ret (strip, strip_error)
}

// The four toolbars under the menu: Standard, Cards, Search and Help (v3's bmStandard, bmCards, bmSearch, bmHelp).
fn toolbars(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, out: []widget.Node, from: usize) -> (usize, err) {
    var n = from
    let std_ids = [8]usize{ 100usize, 101usize, 102usize, 103usize, 104usize, 105usize, 106usize, 107usize }
    let std_rules = [8]bool{ false, false, true, false, true, true, false, false }
    let (std, std_error) = toolbar(a, grid, wt, 853710u64, std_ids[0usize..8usize], std_rules[0usize..8usize], true)
    if std_error != ok { ret (0usize, std_error) }
    out[n] = dg.st_place(a, 1.0, 52.0, std)
    n += 1usize
    let cards_ids = [9]usize{ 108usize, 109usize, 110usize, 111usize, 112usize, 113usize, 125usize, 126usize, 116usize }
    let cards_rules = [9]bool{ false, false, false, false, true, false, true, false, false }
    let (cards, cards_error) = toolbar(a, grid, wt, 853730u64, cards_ids[0usize..9usize], cards_rules[0usize..9usize], true)
    if cards_error != ok { ret (0usize, cards_error) }
    out[n] = dg.st_place(a, 216.0, 52.0, cards)
    n += 1usize
    let search_ids = [6]usize{ 95usize, 96usize, 97usize, 117usize, 118usize, 119usize }
    let search_rules = [6]bool{ false, false, false, false, false, false }
    let (search, search_error) = toolbar(a, grid, wt, 853750u64, search_ids[0usize..6usize], search_rules[0usize..6usize], true)
    if search_error != ok { ret (0usize, search_error) }
    out[n] = dg.st_place(a, 448.0, 52.0, search)
    n += 1usize
    let help_ids = [2]usize{ 98usize, 99usize }
    let help_rules = [2]bool{ false, false }
    let (help, help_error) = toolbar(a, grid, wt, 853770u64, help_ids[0usize..2usize], help_rules[0usize..2usize], true)
    if help_error != ok { ret (0usize, help_error) }
    out[n] = dg.st_place(a, 599.0, 52.0, help)
    n += 1usize
    ret (n, ok)
}

// v3's hint under the toolbar button the pointer rests on (the Cards bar's Add to Collection pair, the two first Search
// buttons and Home are the ones captured).
fn toolbar_hint(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, out: []widget.Node, from: usize) -> (usize, err) {
    let buttons = [5]u64{ 853736u64, 853737u64, 853750u64, 853752u64, 853770u64 }
    let hints = [5]str{ "Add cards to your collection (Ins / +)", "Add Foil cards to your collection", "Filter top grid cards by various properties (F3)", "Start incremental search (Ctrl+F)", "Visit MTG Studio online resources" }
    var i = 0usize
    while i < 5usize {
        let anchor = grid.key + dg.MENU_KEY + buttons[i]
        if overlay.tooltip_wanted(wt, anchor) {
            let (tip, tip_error) = overlay.tooltip(a, grid.key + dg.MENU_KEY + 853820u64, wt, anchor, hints[i], true)
            if tip_error != ok { ret (0usize, tip_error) }
            out[from] = tip
            ret (from + 1usize, ok)
        }
        i += 1usize
    }
    ret (from, ok)
}

// The main menu's second row: the quick-search combo, Next and Reset All Filters, and the Mode label and combo at the right.
fn menu_row(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, out: []widget.Node, from: usize, deck: bool) -> (usize, err) {
    var n = from
    let (search, search_error) = control.windows_bar_combo(a, grid.key + dg.MENU_KEY + 853810u64, wt, "", 134.0)
    if search_error != ok { ret (0usize, search_error) }
    let ids = [2]usize{ 117usize, 120usize }
    let rules = [2]bool{ false, false }
    let (pair, pair_error) = toolbar(a, grid, wt, 853800u64, ids[0usize..2usize], rules[0usize..2usize], false)
    if pair_error != ok { ret (0usize, pair_error) }
    out[n] = dg.st_place(a, 151.0, 27.0, pair)
    n += 1usize
    // drawn after the pair, whose strip would cover the drop button
    out[n] = dg.st_place(a, 11.0, 28.0, search)
    n += 1usize
    var mode_text = "Collection from Pool"
    if deck { mode_text = "Deck from Pool" }
    let (mode, mode_error) = control.windows_bar_combo(a, grid.key + dg.MENU_KEY + 853811u64, wt, mode_text, 113.0)
    if mode_error != ok { ret (0usize, mode_error) }
    out[n] = dg.st_place(a, 653.0, 28.0, mode)
    n += 1usize
    let (said, said_error) = control.windows_label_faced(a, wt, "Mode:", 11.0, 400u32, gl.rgb(0x000000u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if said_error != ok { ret (0usize, said_error) }
    out[n] = dg.st_place(a, 615.0, 31.0, said)
    n += 1usize
    ret (n, ok)
}

// The card panel on the left: the card's picture (200 x 285 at the panel's top, from the application's texture) and the four
// counters under it (v3's TGridPanel of TPanels: info yellow, money green, salmon, sky blue; Tahoma 11, "-" centred).
fn card_panel(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, mw: *MainWindow, out: []widget.Node, from: usize) -> (usize, err) {
    var n = from
    if mw.have_card {
        let (picture, picture_error) = control.image(a, 0u64, mw.card, 200.0, 285.0, .Fill, "")
        if picture_error != ok { ret (0usize, picture_error) }
        out[n] = dg.st_place(a, 1.0, 79.0, picture)
        n += 1usize
    }
    if mem.address_of(mw.rules) != 0usize {
        var page_box = control.sized_style(mw.page_w, 129.0)
        var bar_box = control.sized_style(15.0, 129.0)
        let (canvas, canvas_error) = mem.alloc[widget.Node](a, 1usize)
        if canvas_error != ok { ret (0usize, control.TooLarge) }
        canvas[0usize] = widget.Node { key: 0u64, kind: widget.Kind { Custom: view.custom(mw.rules) }, style: page_box, children: zero }
        out[n] = dg.st_place(a, 1.0, 386.0, widget.region(grid.key + dg.MENU_KEY + 854200u64, view.region(mw.rules), page_box, canvas[0usize..1usize]))
        n += 1usize
        let (bar, bar_error) = mem.alloc[widget.Node](a, 1usize)
        if bar_error != ok { ret (0usize, control.TooLarge) }
        bar[0usize] = widget.Node { key: 0u64, kind: widget.Kind { Custom: view.scrollbar(mw.rules) }, style: bar_box, children: zero }
        out[n] = dg.st_place(a, mw.page_w + 1.0, 386.0, widget.region(grid.key + dg.MENU_KEY + 854201u64, view.scrollbar_region(mw.rules), bar_box, bar[0usize..1usize]))
        n += 1usize
    }
    let xs = [4]f32{ 0.0, 70.0, 140.0, 209.0 }
    let ws = [4]f32{ 70.0, 70.0, 69.0, 70.0 }
    let fills = [4]u32{ 0xFFFFE1u32, 0xC0DCC0u32, 0xFA8072u32, 0xA6CAF0u32 }
    var i = 0usize
    while i < 4usize {
        var box = control.sized_style(ws[i], 17.0)
        box.background = paint.Brush { Solid: gl.rgb(fills[i]) }
        out[n] = dg.st_place(a, xs[i], 368.0, widget.stack(0u64, box, zero))
        n += 1usize
        let (dash, dash_error) = control.windows_label_faced(a, wt, "-", 11.0, 400u32, gl.rgb(0x000000u32), false, 0.0, 8u32, ws[i], 0.0, false)
        if dash_error != ok { ret (0usize, dash_error) }
        out[n] = dg.st_place(a, xs[i], 369.0, dash)
        n += 1usize
        i += 1usize
    }
    ret (n, ok)
}

// The two grids on the right: the card pool above and the collection below (v3's TcxGrids, 497 wide; the collection's content is 576 wide).
fn grid_panes(a: *mem.Arena, wt: *const control.Theme, mw: *MainWindow, out: []widget.Node, from: usize) -> (usize, err) {
    var n = from
    if mem.address_of(mw.grids) == 0usize { ret (n, ok) }
    let d = mw.grids.extra_w
    let (upper, upper_error) = maingrids.boxed(a, wt, &mw.grids.pool_grid, 497.0 + d, 214.0 - mw.grids.lift)
    if upper_error != ok { ret (0usize, upper_error) }
    out[n] = dg.st_place(a, 287.0 - d, 78.0, upper)
    n += 1usize
    // deck mode: the open deck takes the lower grid's place and 27 px of its height go to the decks page control under it
    var lower_h = 243.0f32
    var lower_grid = &mw.grids.coll_grid
    if mw.deck {
        lower_h = 218.0f32
        lower_grid = &mw.grids.deck_grid
    }
    let (lower, lower_error) = maingrids.boxed(a, wt, lower_grid, 576.0, lower_h)
    if lower_error != ok { ret (0usize, lower_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (0usize, control.TooLarge) }
    held[0usize] = lower
    var clip = control.sized_style(497.0 + d, lower_h)
    clip.overflow = .Clip
    out[n] = dg.st_place(a, 287.0 - d, 299.0, widget.stack(0u64, clip, held[0usize..1usize]))
    n += 1usize
    // v3's two TcxSplitters (8 thick): the upright one between the left panel and the grids, the lying one between the grids.
    let (upright, upright_error) = control.windows_splitter(a, wt, false, 8.0, 463.0)
    if upright_error != ok { ret (0usize, upright_error) }
    out[n] = dg.st_place(a, 279.0 - d, 77.0, upright)
    n += 1usize
    let (lying, lying_error) = control.windows_splitter(a, wt, true, 497.0 + d, 8.0)
    if lying_error != ok { ret (0usize, lying_error) }
    out[n] = dg.st_place(a, 287.0 - d, 290.0, lying)
    n += 1usize
    ret (n, ok)
}

fn strip_rule(x: f32, y: f32, w: f32, rgb: u32) -> widget.Node {
    var line = control.sized_style(w, 1.0)
    line.background = paint.Brush { Solid: gl.rgb(rgb) }
    ret widget.positioned(0u64, x, y, line, zero)
}

// The decks page control under the grids (v3's pcDecks, tabs at the bottom, 496 of its 626 shown): one tab per open deck, here the new
// deck "New Deck" with the saved-deck picture (ilDecker 0, IMG_DECK_SAVED), on the library's bottom strip.
fn deck_pages(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme) -> (widget.Node, err) {
    let (picks, picks_error) = mem.alloc[widget.Submit](a, 1usize)
    if picks_error != ok { ret (zero, control.TooLarge) }
    picks[0usize] = widget.Submit { ctx: zero, invoke: nothing }
    let (pictures, pictures_error) = mem.alloc[control.TabPicture](a, 1usize)
    if pictures_error != ok { ret (zero, control.TooLarge) }
    let (pixels, pixels_error) = mem.alloc[u32](a, 324usize)
    if pixels_error != ok { ret (zero, control.TooLarge) }
    let art = delphiimg.img(123usize)
    var k = 0usize
    while k < 324usize {
        pixels[k] = art[k]
        k += 1usize
    }
    pictures[0usize] = control.TabPicture { size: delphiimg.img_w(123usize), pixels: pixels[0usize..324usize], ink: 0.0, ink_chosen: 0.0 }
    let icons = [1]control.GlyphKind{ .Picture }
    let names = [1]str{ "New Deck" }
    var options = control.tabs_options()
    options.bottom = true
    options.width = 496.0
    options.icons = icons[0usize..1usize]
    options.pictures = pictures[0usize..1usize]
    let (bar, bar_error) = control.tabs_of(a, grid.key + dg.MENU_KEY + 855200u64, wt, names[0usize..1usize], 0usize, picks[0usize..1usize], options)
    if bar_error != ok { ret (zero, bar_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, control.TooLarge) }
    held[0usize] = bar
    // the rows of the frame round it (measured down the capture's right side), the tab list button at the right end
    let (parts, parts_error) = mem.alloc[widget.Node](a, 18usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    parts[0usize] = strip_rule(0.0, 0.0, 496.0, 13159117u32)
    parts[1usize] = strip_rule(0.0, 1.0, 496.0, 11185586u32)
    parts[2usize] = strip_rule(0.0, 3.0, 496.0, 10131098u32)
    parts[3usize] = strip_rule(0.0, 4.0, 496.0, 5987163u32)
    var body = control.sized_style(496.0, 21.0)
    body.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    parts[4usize] = widget.positioned(0u64, 0.0, 5.0, body, zero)
    parts[6usize] = strip_rule(0.0, 26.0, 496.0, 16448250u32)
    parts[7usize] = strip_rule(0.0, 28.0, 496.0, 13948116u32)
    parts[8usize] = strip_rule(0.0, 29.0, 496.0, 12303291u32)
    parts[9usize] = strip_rule(484.0, 8.0, 11.0, 13421772u32)
    parts[10usize] = strip_rule(484.0, 23.0, 11.0, 13421772u32)
    var side = control.sized_style(1.0, 16.0)
    side.background = paint.Brush { Solid: gl.rgb(0xCCCCCCu32) }
    parts[11usize] = widget.positioned(0u64, 484.0, 8.0, side, zero)
    parts[12usize] = widget.positioned(0u64, 494.0, 8.0, side, zero)
    parts[13usize] = strip_rule(486.0, 14.0, 8.0, 0u32)
    parts[14usize] = strip_rule(487.0, 15.0, 6.0, 0u32)
    parts[15usize] = strip_rule(488.0, 16.0, 4.0, 0u32)
    parts[16usize] = strip_rule(489.0, 17.0, 2.0, 0u32)
    parts[5usize] = widget.positioned(0u64, -2.0, 3.0, style.defaults(), held[0usize..1usize])
    var strip = control.sized_style(496.0, 30.0)
    strip.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    ret (widget.stack(0u64, strip, parts[0usize..17usize]), ok)
}

// The status bar (v3's TdxStatusBar, 20 tall): the counts panel, the progress container and the state panel, as the looks sheet fitted them.
fn status_bar(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme) -> (widget.Node, err) {
    let (items, items_error) = mem.alloc[navigation.StatusItem](a, 3usize)
    if items_error != ok { ret (zero, control.TooLarge) }
    items[0usize] = navigation.status_item("Sel: 0 Fil: 120 283 Shown: 120 283 All: 120 283 Rec: 1")
    items[1usize] = navigation.status_item("")
    items[2usize] = navigation.status_item("Idle")
    items[0usize].panel_width = 282.0
    items[0usize].centered = true
    items[1usize].panel_width = 153.0
    items[2usize].fills = true
    let (bar, bar_error) = navigation.status_bar_of(a, grid.key + dg.MENU_KEY + 854100u64, wt, items[0usize..3usize], false, width())
    ret (bar, bar_error)
}

fn mainwindow_panel(a: *mem.Arena, grid: *dg.Grid, mw: *MainWindow) -> (widget.Node, err) {
    let (title, title_error) = dg.window_title(a, grid, 2u8, mw.title, width(), 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    let (wt, wt_error) = windows_theme(a, grid)
    if wt_error != ok { ret (zero, wt_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 31usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    let (menu, menu_error) = main_menu(a, grid, &wt, mw)
    if menu_error != ok { ret (zero, menu_error) }
    parts[n] = dg.st_place(a, 0.0, 0.0, menu)
    n += 1usize
    let (bars_n, bars_error) = toolbars(a, grid, &wt, parts[0usize..30usize], n)
    if bars_error != ok { ret (zero, bars_error) }
    n = bars_n
    let (row_n, row_error) = menu_row(a, grid, &wt, parts[0usize..30usize], n, mw.deck)
    if row_error != ok { ret (zero, row_error) }
    n = row_n
    let (card_n, card_error) = card_panel(a, grid, &wt, mw, parts[0usize..30usize], n)
    if card_error != ok { ret (zero, card_error) }
    n = card_n
    let (grids_n, grids_error) = grid_panes(a, &wt, mw, parts[0usize..30usize], n)
    if grids_error != ok { ret (zero, grids_error) }
    n = grids_n
    if mw.deck && (!mw.grids.deck_empty || mw.grids.deck_new) {
        let (pages, pages_error) = deck_pages(a, grid, &wt)
        if pages_error != ok { ret (zero, pages_error) }
        parts[n] = dg.st_place(a, 288.0, 515.0, pages)
        n += 1usize
    }
    let (status, status_error) = status_bar(a, grid, &wt)
    if status_error != ok { ret (zero, status_error) }
    parts[n] = dg.st_place(a, 0.0, 542.0, status)
    n += 1usize
    var body_box = control.sized_style(width(), body_h())
    body_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    let (hint_n, hint_error) = toolbar_hint(a, grid, &wt, parts[0usize..31usize], n)
    if hint_error != ok { ret (zero, hint_error) }
    n = hint_n
    let body = widget.stack(0u64, body_box, parts[0usize..n])
    // an application's own OS window has a title bar and a border already
    if grid.hosted { ret (body, ok) }
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    rows[0usize] = title
    rows[1usize] = body
    var frame_box = control.sized_style(width() + 2.0, 595.0)
    frame_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    frame_box.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    frame_box.padding = style.EdgeLengths { left: style.Length { Px: 2.0 }, top: style.Length { Px: 2.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame_box, rows[0usize..2usize]), ok)
}
