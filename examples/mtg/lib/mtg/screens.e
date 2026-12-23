// MTG Studio's Messages, Options (Shortcuts) and Statistics windows, hosted by the data grid through its
// application-window hook (G014): the grid knows none of them, `install` hands it the panel and tap handlers.
use e.mem
use e.math
use e.str
use e.time
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as tview
use e.data.tablesearch as tsearch
use e.ui.collection
use e.fmt.xlsx as xlsx
use e.fmt.xlsx.book as book
use e.fmt.pdf.write as pdfw
use e.ui.control
use e.ui.gridrules as rules
use e.ui.gridlook as gl
use e.ui.input
use e.gfx.paint
use e.gfx.geometry
use e.gfx.scene
use e.ui.layout as ui_layout
use e.text.layout as text_layout
use e.ui.overlay
use e.ui.undo
use e.ui.style
use mtg.apptheme
use mtg.cardartlist
use mtg.delphiimg
use e.ui.winedit
use e.ui.wintile
use e.ui.looks_x85
use e.ui.looks_x86
use e.ui.looks_x87
use e.ui.widget
use e.ui.datagrid as dg
use mtg.legality
use mtg.filter
use mtg.maingrids
use mtg.missingsets
use mtg.price
use mtg.searchcard
use mtg.cardartpreview
use mtg.mainwindow
use mtg.about
use mtg.deckprops
use mtg.reportview

type Screens = struct { sw_tab: u8, sw_page: u8, opt_row: u8, opt_check: u8, opt_focus: u8, opt_pend: u32, opt_code: [18]u32, opt_saved: [18]u32, opt_flags: [4]u8, opt_max_same: i64, opt_rules: [18]u8, opt_prices: [5]u8, opt_grid: [6]u8, opt_art: [2]u8, opt_morph: [4]u8, opt_drop: u8, opt_auth: u8, opt_cond: u8, opt_row_color: u8, opt_font: u8, stat_level: u8, stat_pick: [2]u8, opt_speed: [2]i64, deck_stats: DeckStats, messages: MessageList, legality: *legality.Legality, filter: *filter.Filter, about: *about.About, deckprops: *deckprops.DeckProps, reportview: *reportview.ReportView, missing: *missingsets.MissingSets, search: *searchcard.SearchCard, preview: *cardartpreview.Preview, main: *mainwindow.MainWindow, price: *price.Price }

fn st(grid: *dg.Grid) -> *Screens { ret mem.cast[*Screens](grid.app_ctx) }

fn install(grid: *dg.Grid, screens: *Screens) {
    grid.app_ctx = mem.cast[*void](screens)
    grid.app_panel = sw_panel
    grid.app_tap = builtin_app_tap
    grid.document_title = "MTG Studio"
    // the Interface page's boxes as a fresh v3 installation has them: only the splash screen is not hidden by default
    screens.opt_flags = [4]u8{ 0u8, 1u8, 1u8, 1u8 }
    screens.opt_max_same = 4i64
    screens.opt_prices = [5]u8{ 1u8, 1u8, 1u8, 1u8, 1u8 }
    screens.opt_grid = [6]u8{ 1u8, 1u8, 1u8, 1u8, 0u8, 0u8 }
    screens.opt_art = [2]u8{ 1u8, 1u8 }
    screens.opt_row_color = 1u8
    screens.opt_font = 1u8
    screens.opt_morph = [4]u8{ 1u8, 1u8, 1u8, 0u8 }
    screens.opt_speed = [2]i64{ 650i64, 500i64 }
    screens.opt_rules = [18]u8{ 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8, 1u8 }
    dg.set_navigator_pictures(grid, maingrids.navigator_pictures(), delphiimg.img_w(127usize))
    dg.set_sort_pictures(grid, maingrids.sort_pictures(), delphiimg.img_w(6usize))
    maingrids.set_star(grid)
}

// The header row: column titles, the sort glyph at the right of column `sort_col`.
// The sort mark of a header: v3's hollow triangle, 7 x 7 px of #A0A0A0 (the test font has no glyph for it).
fn stat_sort_glyph(a: *mem.Arena) -> (widget.Node, err) {
    let (dots, dots_error) = mem.alloc[widget.Node](a, 16usize)
    if dots_error != ok { ret (zero, control.TooLarge) }
    let (top, top_error) = dg.st_rect(a, 0.0, 0.0, 7.0, 1.0, 0xA0A0A0u32, 0xA0A0A0u32, 0.0)
    if top_error != ok { ret (zero, top_error) }
    dots[0usize] = top
    var n = 1usize
    var row = 1usize
    while row <= 7usize {
        var lean = f32(row / 2usize)
        if row > 5usize { lean = 3.0 }
        let (left, left_error) = dg.st_rect(a, lean, f32(row), 1.0, 1.0, 0xA0A0A0u32, 0xA0A0A0u32, 0.0)
        if left_error != ok { ret (zero, left_error) }
        dots[n] = left
        n += 1usize
        if row <= 5usize {
            let (right, right_error) = dg.st_rect(a, 6.0 - lean, f32(row), 1.0, 1.0, 0xA0A0A0u32, 0xA0A0A0u32, 0.0)
            if right_error != ok { ret (zero, right_error) }
            dots[n] = right
            n += 1usize
        }
        row += 1usize
    }
    ret (widget.stack(0u64, control.sized_style(7.0, 8.0), dots[0usize..n]), ok)
}

fn st_header(a: *mem.Arena, grid: *dg.Grid, titles: []const str, widths: []const f32, aligns: []const u8, sort_col: usize) -> (widget.Node, err) {
    let (cells, cells_error) = mem.alloc[widget.Node](a, titles.len + 1usize)
    if cells_error != ok { ret (zero, control.TooLarge) }
    // v3's column titles are set a size smaller than the cells
    let body_size = grid.look.text_size
    grid.look.text_size = 10.0
    var c = 0usize
    while c < titles.len {
        var title_align = aligns[c]
        if title_align == 3u8 || title_align >= 16u8 { title_align = 0u8 }
        if title_align == 5u8 { title_align = 4u8 }
        let (cell, cell_error) = dg.st_text_cell(a, grid, titles[c], widths[c], grid.look.header_height, title_align, 0x000000u32, grid.look.header)
        if cell_error != ok { ret (zero, cell_error) }
        cells[c] = cell
        if c == sort_col {
            let (glyph, glyph_error) = stat_sort_glyph(a)
            if glyph_error != ok { ret (zero, glyph_error) }
            let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
            if pair_error != ok { ret (zero, control.TooLarge) }
            pair[0usize] = cell
            pair[1usize] = widget.positioned(0u64, widths[c] - 13.0, 6.0, style.defaults(), dg.one(a, glyph))
            cells[c] = widget.stack(0u64, control.sized_style(widths[c], grid.look.header_height), pair[0usize..2usize])
        }
        c += 1usize
    }
    grid.look.text_size = body_size
    var line = style.defaults()
    line.border = style.Border { width: 1.0, color: grid.look.header_line }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, line, cells[0usize..titles.len]), ok)
}

// One data row of a table: its cells (row-major in `cells`), striped (the first row grey), `ink` its text colour.
fn st_row(a: *mem.Arena, grid: *dg.Grid, cells: []const str, widths: []const f32, aligns: []const u8, row: usize, ink: u32, picked: bool, fixed: bool) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, widths.len + 1usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var fill = grid.look.odd
    if row % 2usize == 1usize { fill = grid.look.even }
    if picked { fill = grid.look.selected }
    var c = 0usize
    while c < widths.len {
        var cell_fill = fill
        if fixed && c == 0usize { cell_fill = gl.rgb(0xC0C0C0u32) }
        let (cell, cell_error) = dg.st_text_cell(a, grid, cells[row * widths.len + c], widths[c], grid.look.row_height, aligns[c], ink, cell_fill)
        if cell_error != ok { ret (zero, cell_error) }
        parts[c] = cell
        c += 1usize
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), parts[0usize..widths.len]), ok)
}

type StRows = struct { grid: *dg.Grid, cells: []const str, widths: []const f32, aligns: []const u8, inks: []const u32, rows: usize, picked: usize, fixed: bool }

fn on_st_pick(ctx: *void, key: widget.Key) -> err { ret ok }

fn st_count(ctx: *void) -> usize {
    let t = mem.cast[*StRows](ctx)
    ret t.rows
}

fn st_key(ctx: *void, row: usize) -> widget.Key {
    let t = mem.cast[*StRows](ctx)
    ret t.grid.key + dg.MENU_KEY + 2100000u64 + u64(t.widths.len) * 100000u64 + u64(t.rows) * 1000u64 + u64(row)
}

fn st_cell(ctx: *void, a: *mem.Arena, row: usize, column: usize, out: *widget.Node) -> err {
    let t = mem.cast[*StRows](ctx)
    var fill = t.grid.look.odd
    if row % 2usize == 1usize { fill = t.grid.look.even }
    if row == t.picked { fill = t.grid.look.selected }
    if t.fixed && column == 0usize { fill = gl.rgb(0xC0C0C0u32) }
    var ink: u32 = 0x000000u32
    if row < t.inks.len { ink = t.inks[row] }
    let (cell, cell_error) = dg.st_text_cell(a, t.grid, t.cells[row * t.widths.len + column], t.widths[column], t.grid.look.row_height, t.aligns[column], ink, fill)
    if cell_error != ok { ret cell_error }
    *out = cell
    ret ok
}

// A read-only table `width` x `height` in the library's table: header, striped rows (`picked` is the highlighted row, 255
// for none), and `empty` centred when there are no rows. `inks` holds a text colour per row, or is empty.
fn st_table(a: *mem.Arena, grid: *dg.Grid, titles: []const str, widths: []const f32, aligns: []const u8, cells: []const str, inks: []const u32, sort_col: usize, picked: usize, fixed: bool, empty: str, width: f32, height: f32) -> (widget.Node, err) {
    var nrows = 0usize
    if titles.len > 0usize { nrows = cells.len / titles.len }
    var shown = usize((height - grid.look.header_height) / grid.look.row_height)
    if nrows < shown { shown = nrows }
    let (ctx, ctx_error) = mem.alloc[StRows](a, 1usize)
    if ctx_error != ok { ret (zero, control.TooLarge) }
    ctx[0usize] = StRows { grid: grid, cells: cells, widths: widths, aligns: aligns, inks: inks, rows: shown, picked: picked, fixed: fixed }
    let (columns, columns_error) = mem.alloc[collection.Column](a, titles.len)
    if columns_error != ok { ret (zero, control.TooLarge) }
    var c = 0usize
    while c < titles.len {
        // v3 sets its titles 6 px in, as the cells: two spaces stand for that while the table pads nothing
        var lead = 1usize
        if c == 0usize { lead = 2usize }
        let (words, words_error) = mem.alloc[u8](a, titles[c].len + lead)
        if words_error != ok { ret (zero, control.TooLarge) }
        words[0usize] = 32u8
        if lead == 2usize { words[1usize] = 32u8 }
        var k = 0usize
        while k < titles[c].len {
            words[k + lead] = titles[c][k]
            k += 1usize
        }
        var wide = widths[c]
        if c == 0usize { wide = wide + 1.0 }
        columns[c] = collection.Column { title: words[0usize..titles[c].len + lead], width: wide }
        c += 1usize
    }
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = style.windows(.Light)
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    var options: collection.TableOptions = zero
    options.look = collection.windows_table_look()
    options.look.header_height = grid.look.header_height
    options.look.pad = 0.0
    options.look.head_text = 11.0
    options.look.scroll_width = 0.0
    options.look.vertical_off = true
    let source = collection.TableSource { ctx: mem.cast[*void](&ctx[0usize]), count: st_count, key: st_key, cell: st_cell }
    var none: []const widget.Key = zero
    var sort: widget.Change[usize] = zero
    var reorder: widget.Change[collection.Reorder] = zero
    var resize: widget.Change[collection.ColumnResize] = zero
    let pick = widget.Change[widget.Key] { ctx: mem.cast[*void](&ctx[0usize]), invoke: on_st_pick }
    var scroll: widget.Change[f32] = zero
    var by = sort_col
    if by > titles.len { by = titles.len }
    let key = grid.key + dg.MENU_KEY + 2050000u64 + u64(width) * 1000u64 + u64(height)
    let (made, made_error) = collection.table_with(a, key, &wt, "List", columns[0usize..titles.len], source, none, by, false, sort, reorder, resize, pick, grid.look.row_height, 0.0, scroll, grid.look.header_height + f32(shown) * grid.look.row_height + 1.0, options)
    if made_error != ok { ret (zero, made_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var used = 1usize
    parts[0usize] = made
    if nrows == 0usize {
        let (words, words_error) = dg.flat_text(a, grid, empty, gl.rgb(0x808080u32))
        if words_error != ok { ret (zero, words_error) }
        var blank = control.sized_style(width, height - grid.look.header_height)
        parts[1usize] = widget.positioned(0u64, 0.0, grid.look.header_height, style.defaults(), dg.one(a, widget.aligned(0u64, .Center, .Center, blank, dg.one(a, words))))
        used = 2usize
    }
    var frame = control.sized_style(width, height)
    frame.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    frame.border = style.Border { width: 1.0, color: grid.look.frame }
    frame.overflow = .Clip
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame, dg.one(a, widget.stack(0u64, style.defaults(), parts[0usize..used]))), ok)
}

// ---- the windows: 1 Messages (View > Messages), 2 Options > Shortcuts, 3 Statistics (File > Statistics) ----

fn show_messages(grid: *dg.Grid) { dg.show_app_window(grid, 1u8) }

fn show_options(grid: *dg.Grid) {
    dg.show_app_window(grid, 2u8)
    st(grid).sw_page = 2u8
    st(grid).opt_saved = st(grid).opt_code
    st(grid).opt_focus = 0u8
}

fn show_statistics(grid: *dg.Grid) {
    dg.show_app_window(grid, 3u8)
    st(grid).sw_tab = 3u8
}

fn builtin_app_tap(ctx: *void, grid: *dg.Grid, kind: u8, value: usize) -> bool {
    if kind == 20u8 { st(grid).sw_tab = u8(value) }
    if kind == 21u8 {
        st(grid).sw_page = u8(value)
        st(grid).opt_check = 0u8
        st(grid).opt_focus = 0u8
    }
    if kind == 23u8 {
        st(grid).opt_row = u8(value)
        st(grid).opt_focus = 1u8
    }
    // a check list's current row follows the row picked
    if kind == 31u8 || kind == 32u8 || kind == 36u8 { st(grid).opt_check = u8(value) }
    if kind == 30u8 { st(grid).opt_flags[value] = st(grid).opt_flags[value] ^ 1u8 }
    if kind == 31u8 { st(grid).opt_rules[value] = st(grid).opt_rules[value] ^ 1u8 }
    if kind == 32u8 { st(grid).opt_prices[value] = st(grid).opt_prices[value] ^ 1u8 }
    if kind == 33u8 { st(grid).opt_grid[value] = st(grid).opt_grid[value] ^ 1u8 }
    if kind == 34u8 { st(grid).opt_grid[4usize] = u8(value) }
    if kind == 35u8 { st(grid).opt_grid[5usize] = u8(value) }
    if kind == 36u8 { st(grid).opt_art[value] = st(grid).opt_art[value] ^ 1u8 }
    if kind == 37u8 { st(grid).opt_morph[value] = st(grid).opt_morph[value] ^ 1u8 }
    if kind == 46u8 {
        if st(grid).opt_drop == u8(value) { st(grid).opt_drop = 0u8 } else { st(grid).opt_drop = u8(value) }
    }
    if kind == 47u8 {
        let id = value / 16usize
        let pick = u8(value % 16usize)
        if id == 1usize { st(grid).opt_auth = pick }
        if id == 2usize { st(grid).opt_cond = pick }
        if id == 3usize { st(grid).opt_morph[3usize] = pick }
        if id == 4usize { st(grid).opt_row_color = pick }
        if id == 5usize { st(grid).opt_font = pick }
        if id == 6usize { st(grid).stat_level = pick }
        st(grid).opt_drop = 0u8
    }
    if kind == 49u8 { st(grid).filter.mode = u8(value) }
    if kind == 48u8 { st(grid).filter.tab = u8(value) }
    if kind == 52u8 { st(grid).filter.checks = st(grid).filter.checks ^ (1u32 << u32(value)) }
    if kind == 53u8 { st(grid).filter.pick = u8(value) }
    if kind == 55u8 { st(grid).filter.sub = u8(value) }
    if kind == 56u8 { st(grid).filter.kinds = st(grid).filter.kinds ^ (1u64 << u32(value)) }
    if kind == 57u8 {
        if usize(st(grid).filter.open) == value + 1usize { st(grid).filter.open = 0u8 } else { st(grid).filter.open = u8(value + 1usize) }
    }
    if kind == 58u8 {
        st(grid).filter.values[value / 32usize] = u8(value % 32usize)
        st(grid).filter.open = 0u8
    }
    if kind == 41u8 { st(grid).missing.row = value }
    if kind == 42u8 { st(grid).missing.mode = value }
    if kind == 43u8 { st(grid).search.mode = value }
    if kind == 44u8 { st(grid).price.rule = value }
    if kind == 24u8 && st(grid).opt_pend != 0u32 {
        st(grid).opt_code[usize(st(grid).opt_row)] = st(grid).opt_pend
        st(grid).opt_pend = 0u32
    }
    if kind == 25u8 {
        st(grid).opt_code[usize(st(grid).opt_row)] = 0u32
        st(grid).opt_pend = 0u32
    }
    if kind == 26u8 { st(grid).opt_saved = st(grid).opt_code }
    if kind == 27u8 {
        st(grid).opt_code = st(grid).opt_saved
        st(grid).opt_pend = 0u32
    }
    ret kind == 22u8 || kind == 27u8 || (kind == 51u8 && value >= 2usize && value <= 3usize)
}

fn show_legality(grid: *dg.Grid) { dg.show_app_window(grid, 4u8) }

fn show_about(grid: *dg.Grid) { dg.show_app_window(grid, 5u8) }

fn show_deck_properties(grid: *dg.Grid) { dg.show_app_window(grid, 6u8) }

fn show_report_view(grid: *dg.Grid) { dg.show_app_window(grid, 7u8) }

fn show_missing_sets(grid: *dg.Grid) { dg.show_app_window(grid, 8u8) }

fn show_search_card(grid: *dg.Grid) { dg.show_app_window(grid, 9u8) }

fn show_cardart_preview(grid: *dg.Grid) { dg.show_app_window(grid, 10u8) }

// The main menu's actions, by mainmenu.action_of's ids. The grid ones act on the card pool.
fn menu_command(mw: *mainwindow.MainWindow, grid: *dg.Grid, id: usize) {
    let pool = &mw.grids.pool_grid
    if id == 1usize { show_deck_properties(grid) }
    if id == 2usize { show_legality(grid) }
    if id == 3usize { show_statistics(grid) }
    if id == 4usize || id == 5usize { mw.deck = !mw.deck }
    if id == 6usize { show_price(grid) }
    if id == 7usize || id == 8usize {
        st(grid).filter.collection = id == 8usize
        show_filter(grid)
    }
    if id == 9usize { show_search_card(grid) }
    if id == 10usize { show_missing_sets(grid) }
    if id == 11usize { show_options(grid) }
    if id == 12usize { show_about(grid) }
    if id == 13usize { show_messages(grid) }
    if id == 14usize { show_cardart_preview(grid) }
    if id == 15usize { dg.open_sort_dialog(pool) }
    if id == 16usize { dg.clear_sort(pool) }
    if id == 17usize || id == 18usize { dg.set_all_groups(pool, id == 17usize) }
    if id == 19usize {
        let fitted = dg.best_fit_all(mw.grids.a, pool)
        if fitted != ok { ret }
    }
    if id == 20usize { dg.open_rules_manager(pool) }
    if id == 21usize { dg.set_grid_lines(pool, dg.GridLines.Both) }
    if id == 22usize { dg.set_grid_lines(pool, dg.GridLines.Horizontal) }
    if id == 23usize { dg.set_grid_lines(pool, dg.GridLines.Vertical) }
    if id == 24usize { dg.set_grid_lines(pool, dg.GridLines.None) }
    var move = dg.Nav.First
    if id == 26usize { move = dg.Nav.Last }
    if id == 27usize { move = dg.Nav.PrevPage }
    if id == 28usize { move = dg.Nav.NextPage }
    if id == 29usize { move = dg.Nav.Prev }
    if id == 30usize { move = dg.Nav.Next }
    if id >= 25usize && id <= 30usize {
        let moved = dg.navigate(pool, move)
        if moved != ok { ret }
    }
}

fn show_main_window(grid: *dg.Grid) {
    dg.set_app_home(grid, 11u8)
    st(grid).main.run = menu_command
    st(grid).main.can_run = true
    dg.show_app_window(grid, 11u8)
}

fn show_price(grid: *dg.Grid) { dg.show_app_window(grid, 12u8) }

fn show_filter(grid: *dg.Grid) { dg.show_app_window(grid, 13u8) }

fn sw_panel(ctx: *void, a: *mem.Arena, grid: *dg.Grid, which: u8) -> (widget.Node, err) {
    if which == 13u8 {
        // Search | Filter Collection is the same form under its own title
        var filter_title: str = "Filter Card Pool"
        if st(grid).filter.collection { filter_title = "Filter Collection" }
        let (node, node_error) = filter.filter_panel(a, grid, st(grid).filter, filter_title)
        ret (node, node_error)
    }
    if which == 12u8 {
        let (node, node_error) = price.price_panel(a, grid, st(grid).price)
        ret (node, node_error)
    }
    if which == 11u8 {
        let (node, node_error) = mainwindow.mainwindow_panel(a, grid, st(grid).main)
        ret (node, node_error)
    }
    if which == 10u8 {
        let (node, node_error) = cardartpreview.cardartpreview_panel(a, grid, st(grid).preview)
        ret (node, node_error)
    }
    if which == 9u8 {
        let (node, node_error) = searchcard.searchcard_panel(a, grid, st(grid).search)
        ret (node, node_error)
    }
    if which == 8u8 {
        let (node, node_error) = missingsets.missingsets_panel(a, grid, st(grid).missing)
        ret (node, node_error)
    }
    if which == 7u8 {
        let (node, node_error) = reportview.reportview_panel(a, grid, st(grid).reportview)
        ret (node, node_error)
    }
    if which == 6u8 {
        let (node, node_error) = deckprops.deckprops_panel(a, grid, st(grid).deckprops)
        ret (node, node_error)
    }
    if which == 5u8 {
        let (node, node_error) = about.about_panel(a, grid, st(grid).about)
        ret (node, node_error)
    }
    if which == 4u8 {
        let (node, node_error) = legality.legality_panel(a, grid, st(grid).legality)
        ret (node, node_error)
    }
    if which == 1u8 {
        let (node, node_error) = messages_panel(a, grid)
        if node_error != ok { ret (zero, node_error) }
        var no_submit: widget.Submit = zero
        ret (widget.scope(grid.key + dg.MENU_KEY + 852195u64, widget.Scope { traps_focus: false, shortcuts: zero, default_action: no_submit, cancel_action: widget.Submit { ctx: mem.cast[*void](grid), invoke: on_stat_escape }, keys: zero }, style.defaults(), dg.one(a, node)), ok)
    }
    if which == 2u8 {
        let (node, node_error) = options_panel(a, grid)
        ret (node, node_error)
    }
    let (node, node_error) = statistics_panel(a, grid)
    ret (node, node_error)
}

fn sw_frame(width: f32, height: f32) -> style.Style {
    var panel = control.sized_style(width, height)
    panel.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    panel.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    ret panel
}

// The lines of the Messages window (View > Messages): at most 16, each an event, a timestamp and a text.
type MessageList = struct { n: usize, event: [16]str, time: [16]str, text: [16]str }

fn set_messages(grid: *dg.Grid, list: MessageList) {
    st(grid).messages = list
}

type MessageRows = struct { grid: *dg.Grid }

fn on_message_pick(ctx: *void, key: widget.Key) -> err { ret ok }

fn message_count(ctx: *void) -> usize {
    let rows = mem.cast[*MessageRows](ctx)
    ret st(rows.grid).messages.n
}

fn message_key(ctx: *void, row: usize) -> widget.Key { ret 852200u64 + u64(row) }

fn message_cell(ctx: *void, a: *mem.Arena, row: usize, column: usize, out: *widget.Node) -> err {
    let rows = mem.cast[*MessageRows](ctx)
    if column == 0usize {
        var px = delphiimg.img(22usize)
        let (tile, tile_error) = wintile.tile_node(a, delphiimg.img_w(22usize), delphiimg.img_h(22usize), px[0usize..delphiimg.img_w(22usize) * delphiimg.img_h(22usize)])
        if tile_error != ok { ret tile_error }
        *out = tile
        ret ok
    }
    var words = ""
    if column == 1usize { words = st(rows.grid).messages.event[row] }
    if column == 2usize { words = st(rows.grid).messages.time[row] }
    if column == 3usize { words = st(rows.grid).messages.text[row] }
    let (node, node_error) = dg.flat_text(a, rows.grid, words, gl.rgb(0x000000u32))
    if node_error != ok { ret node_error }
    *out = node
    ret ok
}

// The messages in the library's table, under v3's tree-list look.
fn messages_table(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (ctx, ctx_error) = mem.alloc[MessageRows](a, 1usize)
    if ctx_error != ok { ret (zero, control.TooLarge) }
    ctx[0usize] = MessageRows { grid: grid }
    let (columns, columns_error) = mem.alloc[collection.Column](a, 4usize)
    if columns_error != ok { ret (zero, control.TooLarge) }
    columns[0usize] = collection.Column { title: "", width: 22.0 }
    columns[1usize] = collection.Column { title: "Event", width: 100.0 }
    columns[2usize] = collection.Column { title: "Timestamp", width: 150.0 }
    columns[3usize] = collection.Column { title: "Message", width: 162.0 }
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = style.windows(.Light)
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    var options: collection.TableOptions = zero
    options.look = collection.windows_table_look()
    options.look.horizontal_on = true
    options.look.vertical_off = false
    options.look.line = gl.rgb(0xDCDCDCu32)
    let source = collection.TableSource { ctx: mem.cast[*void](&ctx[0usize]), count: message_count, key: message_key, cell: message_cell }
    var none: []const widget.Key = zero
    var sort: widget.Change[usize] = zero
    var reorder: widget.Change[collection.Reorder] = zero
    var resize: widget.Change[collection.ColumnResize] = zero
    let pick = widget.Change[widget.Key] { ctx: mem.cast[*void](&ctx[0usize]), invoke: on_message_pick }
    var scroll: widget.Change[f32] = zero
    let (made, made_error) = collection.table_with(a, grid.key + dg.MENU_KEY + 852195u64, &wt, "Messages", columns[0usize..4usize], source, none, 2usize, true, sort, reorder, resize, pick, 19.0, 0.0, scroll, 181.0, options)
    ret (made, made_error)
}

fn messages_panel(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    let (title, title_error) = dg.window_title(a, grid, 2u8, "Messages", 455.0, 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    rows[0usize] = title
    let (list, list_error) = messages_table(a, grid)
    if list_error != ok { ret (zero, list_error) }
    // the list keeps the window's keyboard focus, so Escape closes it
    let (nothing, nothing_error) = mem.alloc[dg.DesignTap](a, 1usize)
    if nothing_error != ok { ret (zero, control.TooLarge) }
    nothing[0usize] = dg.DesignTap { grid: grid, kind: 255u8, value: 0usize }
    let held = widget.region(grid.key + dg.MENU_KEY + 852194u64, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&nothing[0usize]), invoke: dg.on_design_tap }, gestures: 1u8, enabled: true, focusable: true }, style.defaults(), dg.one(a, list))
    var frame = control.sized_style(455.0, 183.0)
    frame.border = style.Border { width: 1.0, color: gl.rgb(0x828790u32) }
    frame.padding = style.EdgeLengths { left: style.Length { Px: 1.0 }, top: style.Length { Px: 1.0 }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
    frame.overflow = .Clip
    rows[1usize] = widget.padded(0u64, 1.0, 1.0, 0.0, 0.0, style.defaults(), dg.one(a, widget.box(0u64, frame, dg.one(a, held))))
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, sw_frame(457.0, 216.0), rows[0usize..2usize]), ok)
}

fn opt_page_name(i: usize) -> str {
    if i == 0usize { ret "Interface (F2)" }
    if i == 1usize { ret "Decks (F3)" }
    if i == 2usize { ret "Shortcuts (F4)" }
    if i == 3usize { ret "Passwords (F5)" }
    if i == 4usize { ret "Internet Authentication (F6)" }
    if i == 5usize { ret "Rules (F7)" }
    if i == 6usize { ret "Prices (F8)" }
    if i == 7usize { ret "Grids (F9)" }
    if i == 8usize { ret "Defaults (F10)" }
    if i == 9usize { ret "Card Art (F11)" }
    ret "Morph (F12)"
}

// The page list at the left of Options: the library's picture list, in v3's colours.
fn opt_pages(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (names, names_error) = mem.alloc[str](a, 11usize)
    if names_error != ok { ret (zero, control.TooLarge) }
    let (pictures, pictures_error) = mem.alloc[widget.Node](a, 11usize)
    if pictures_error != ok { ret (zero, control.TooLarge) }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 11usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (picks, picks_error) = mem.alloc[widget.Submit](a, 11usize)
    if picks_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 11usize {
        names[i] = opt_page_name(i)
        var px = delphiimg.img(23usize + i)
        let (tile, tile_error) = wintile.tile_node(a, delphiimg.img_w(23usize + i), delphiimg.img_h(23usize + i), px[0usize..delphiimg.img_w(23usize + i) * delphiimg.img_h(23usize + i)])
        if tile_error != ok { ret (zero, tile_error) }
        pictures[i] = tile
        taps[i] = dg.DesignTap { grid: grid, kind: 21u8, value: i }
        picks[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: dg.on_design_press }
        i += 1usize
    }
    let (ends, ends_error) = mem.alloc[dg.DesignTap](a, 2usize)
    if ends_error != ok { ret (zero, control.TooLarge) }
    ends[0usize] = dg.DesignTap { grid: grid, kind: 255u8, value: 0usize }
    ends[1usize] = dg.DesignTap { grid: grid, kind: 255u8, value: 1usize }
    let (steps, steps_error) = mem.alloc[widget.Submit](a, 2usize)
    if steps_error != ok { ret (zero, control.TooLarge) }
    steps[0usize] = widget.Submit { ctx: mem.cast[*void](&ends[0usize]), invoke: on_opt_page_step }
    steps[1usize] = widget.Submit { ctx: mem.cast[*void](&ends[1usize]), invoke: on_opt_page_step }
    let colors = control.PictureListColors { face: gl.rgb(0xFFFFFFu32), edge: gl.rgb(0xD7D7D7u32), chosen: gl.rgb(0xACBFE8u32), chosen_edge: gl.rgb(0x5B81D1u32), ink: gl.rgb(0x000000u32) }
    let (list, list_error) = control.picture_list(a, grid.key + dg.MENU_KEY + 852100u64, grid.theme, "Options pages", names[0usize..11usize], pictures[0usize..11usize], usize(st(grid).sw_page), picks[0usize..11usize], steps[0usize..2usize], colors, grid.look.text_size, 197.0, 416.0)
    ret (list, list_error)
}

// The grey section bar of a page: the page's name in bold, "General" at the right.
fn opt_header(a: *mem.Arena, grid: *dg.Grid, name: str) -> (widget.Node, err) {
    let (title, title_error) = dg.flat_text(a, grid, name, style.hex_raw(0xFFFFFFu32))
    if title_error != ok { ret (zero, title_error) }
    let (shadow, shadow_error) = dg.flat_text(a, grid, name, style.hex_raw(0xFFFFFFu32))
    if shadow_error != ok { ret (zero, shadow_error) }
    let (general, general_error) = dg.flat_text(a, grid, "General", style.hex_raw(0x202020u32))
    if general_error != ok { ret (zero, general_error) }
    let (layers, layers_error) = mem.alloc[widget.Node](a, 3usize)
    if layers_error != ok { ret (zero, control.TooLarge) }
    layers[0usize] = widget.positioned(0u64, 6.0, 5.0, style.defaults(), dg.one(a, title))
    layers[1usize] = widget.positioned(0u64, 6.8, 5.0, style.defaults(), dg.one(a, shadow))
    layers[2usize] = widget.positioned(0u64, 442.0, 5.0, style.defaults(), dg.one(a, general))
    // v3's bar is 505 x 24 with a left-to-right grey ramp (#808080 to #C0C0C0), a light top row and a dark bottom row, on the page's grey
    let (ramp, ramp_error) = mem.alloc[paint.Stop](a, 2usize)
    if ramp_error != ok { ret (zero, control.TooLarge) }
    ramp[0usize] = paint.Stop { offset: 0.0, color: style.hex_raw(0x808080u32) }
    ramp[1usize] = paint.Stop { offset: 1.0, color: style.hex_raw(0xC0C0C0u32) }
    var face = control.sized_style(505.0, 24.0)
    face.background = paint.Brush { Linear: paint.LinearGradient { start: geometry.Point { x: 211.0, y: 0.0 }, end: geometry.Point { x: 716.0, y: 0.0 }, stops: ramp[0usize..2usize] } }
    let (hdr, hdr_error) = mem.alloc[widget.Node](a, 4usize)
    if hdr_error != ok { ret (zero, control.TooLarge) }
    var no_kids: []const widget.Node = zero
    hdr[0usize] = widget.positioned(0u64, 5.0, 5.0, style.defaults(), dg.one(a, widget.box(0u64, face, no_kids)))
    let (hdr_top, hdr_top_error) = dg.st_rect(a, 5.0, 5.0, 505.0, 1.0, 0xA6A6A6u32, 0xA6A6A6u32, 0.0)
    let (hdr_bottom, hdr_bottom_error) = dg.st_rect(a, 5.0, 28.0, 505.0, 1.0, 0x919191u32, 0x919191u32, 0.0)
    if hdr_top_error != ok || hdr_bottom_error != ok { ret (zero, control.TooLarge) }
    hdr[1usize] = hdr_top
    hdr[2usize] = hdr_bottom
    hdr[3usize] = widget.stack(0u64, control.sized_style(511.0, 30.0), layers[0usize..3usize])
    var bar = control.sized_style(511.0, 30.0)
    bar.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    ret (widget.stack(0u64, bar, hdr[0usize..4usize]), ok)
}

// The Interface page: four check boxes, 27 px apart from page (8, 11), each a library Windows check box phased as the Options
// captures draw it (window x 215, y 74 + 27 i). The fifth of v3's form (large toolbar icons) is not shown in the capture.
fn opt_interface(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let labels: [4]str = [4]str{ "Hide splash screen on start", "Show card image while dragging", "Show card preview tooltip", "Show tooltips" }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 4usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (acts, acts_error) = mem.alloc[widget.Submit](a, 4usize)
    if acts_error != ok { ret (zero, control.TooLarge) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 4usize {
        taps[i] = dg.DesignTap { grid: grid, kind: 30u8, value: i }
        acts[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: dg.on_design_press }
        let (box, box_error) = control.windows_checkbox_phase(a, grid.key + dg.MENU_KEY + 852500u64 + u64(i), &wt, labels[i], st(grid).opt_flags[i] != 0u8, false, &acts[i], true, 21.0, false, 0u32, 215.0, 74.0 + 27.0 * f32(i))
        if box_error != ok { ret (zero, box_error) }
        parts[i] = dg.st_place(a, 12.0, 12.0 + 27.0 * f32(i), box)
        i += 1usize
    }
    ret (widget.stack(0u64, control.sized_style(515.0, 384.0), parts[0usize..4usize]), ok)
}

fn on_opt_max_same(ctx: *void, value: i64) -> err {
    st(mem.cast[*dg.Grid](ctx)).opt_max_same = value
    ret ok
}

fn on_opt_text(ctx: *void, value: str) -> err { ret ok }
fn on_opt_nothing(ctx: *void) -> err { ret ok }

// The Decks page (decks.vcl.form.dfm): the deck folder in a button edit and the most copies of one card a deck may hold in a spin edit
// with fast buttons. Positions are the capture's minus the body's origin (the same 12 and 12 as the check boxes of Interface).
fn opt_decks(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (path_label, path_label_error) = control.windows_label_faced(a, &wt, "&Path to deck files:", 13.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if path_label_error != ok { ret (zero, path_label_error) }
    parts[0usize] = dg.st_place(a, 10.0, 9.0, path_label)
    let words = "C:\\Users\\gaddl\\AppData\\Roaming\\MTG Studio\\My Decks"
    let (path_buffer, path_buffer_error) = mem.alloc[u8](a, 128usize)
    if path_buffer_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    while n < words.len {
        path_buffer[n] = words[n]
        n += 1usize
    }
    var options = control.field_options()
    options.width = 495.0
    options.window_y = 94.0
    let action = widget.Submit { ctx: zero, invoke: on_opt_nothing }
    let actions = [1]widget.Submit{ action }
    let (path_edit, path_edit_error) = control.button_edit(a, grid.key + dg.MENU_KEY + 852510u64, &wt, "Path", path_buffer, n, widget.Change[str] { ctx: zero, invoke: on_opt_text }, action, &actions[0usize], "Browse", options)
    if path_edit_error != ok { ret (zero, path_edit_error) }
    parts[1usize] = dg.st_place(a, 11.0, 32.0, path_edit)
    let (max_label, max_label_error) = control.windows_label_faced(a, &wt, "&Max Same Cards in Deck:", 13.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if max_label_error != ok { ret (zero, max_label_error) }
    parts[2usize] = dg.st_place(a, 9.0, 74.0, max_label)
    let (spin_buffer, spin_buffer_error) = mem.alloc[u8](a, 16usize)
    if spin_buffer_error != ok { ret (zero, control.TooLarge) }
    let (spin, spin_error) = control.windows_spin_with(a, grid.key + dg.MENU_KEY + 852511u64, &wt, "Max Same Cards in Deck", spin_buffer, st(grid).opt_max_same, 1i64, 999i64, 1i64, widget.Change[i64] { ctx: mem.cast[*void](grid), invoke: on_opt_max_same }, widget.Change[str] { ctx: zero, invoke: on_opt_text }, 121.0, true, 159.0)
    if spin_error != ok { ret (zero, spin_error) }
    parts[3usize] = dg.st_place(a, 11.0, 97.0, spin)
    ret (widget.stack(0u64, control.sized_style(515.0, 384.0), parts[0usize..4usize]), ok)
}

fn on_opt_nothing_str(ctx: *void, value: str) -> err { ret ok }

// The Passwords page (passwords.vcl.form.dfm): three masked edits under their labels, the Change button and the note on what the
// password unlocks. The positions are the capture's minus the body origin, as for Decks.
fn opt_passwords(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let names = [3]str{ "&Old Password:", "&New Password:", "&Confirm Password:" }
    let label_y = [3]f32{ 9.0, 59.0, 113.0 }
    let edit_y = [3]f32{ 27.0, 82.0, 136.0 }
    let window_y = [3]f32{ 89.0, 144.0, 198.0 }
    var i = 0usize
    while i < 3usize {
        let (label, label_error) = control.windows_label_faced(a, &wt, names[i], 13.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
        if label_error != ok { ret (zero, label_error) }
        parts[2usize * i] = dg.st_place(a, 10.0, label_y[i], label)
        let (buffer, buffer_error) = mem.alloc[u8](a, 32usize)
        if buffer_error != ok { ret (zero, control.TooLarge) }
        var options = control.field_options()
        options.width = 495.0
        options.window_y = window_y[i]
        let (edit, edit_error) = control.password_field(a, grid.key + dg.MENU_KEY + 852520u64 + u64(i), &wt, names[i], buffer, 0usize, widget.Change[str] { ctx: zero, invoke: on_opt_nothing_str }, widget.Submit { ctx: zero, invoke: on_opt_nothing }, options)
        if edit_error != ok { ret (zero, edit_error) }
        parts[2usize * i + 1usize] = dg.st_place(a, 11.0, edit_y[i], edit)
        i += 1usize
    }
    let (tap, tap_error) = mem.alloc[dg.DesignTap](a, 1usize)
    if tap_error != ok { ret (zero, control.TooLarge) }
    tap[0usize] = dg.DesignTap { grid: grid, kind: 255u8, value: 0usize }
    let (change, change_error) = opt_button(a, grid, "C&hange", grid.key + dg.MENU_KEY + 852530u64, &tap[0usize], 215.0, 232.0, false, false)
    if change_error != ok { ret (zero, change_error) }
    parts[6usize] = dg.st_place(a, 12.0, 171.0, change)
    let (note, note_error) = control.windows_label_faced(a, &wt, "The password is used to unlock you MTG Studio after being locked from  File \xE2\x96\xBA Minimize and Lock menu. The default password is \"1234\".", 11.0, 400u32, style.hex(0x808080u32), false, 495.0, 7u32, 0.0, 0.0, true)
    if note_error != ok { ret (zero, note_error) }
    parts[7usize] = dg.st_place(a, 11.0, 202.0, note)
    ret (widget.stack(0u64, control.sized_style(515.0, 384.0), parts[0usize..8usize]), ok)
}

// An image combo box that opens: tapping it (kind 46) toggles its list, tapping an item (kind 47, value id * 16 + item) picks it and closes it.
fn opt_drop_combo(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, id: u8, key: u64, label: str, names: []const str, selected: usize, width: f32, edge_y: f32, edge_x: f32) -> (widget.Node, err) {
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 1usize + names.len)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (acts, acts_error) = mem.alloc[widget.Submit](a, 1usize + names.len)
    if acts_error != ok { ret (zero, control.TooLarge) }
    taps[0usize] = dg.DesignTap { grid: grid, kind: 46u8, value: usize(id) }
    acts[0usize] = widget.Submit { ctx: mem.cast[*void](&taps[0usize]), invoke: dg.on_design_press }
    var i = 0usize
    while i < names.len {
        taps[1usize + i] = dg.DesignTap { grid: grid, kind: 47u8, value: usize(id) * 16usize + i }
        acts[1usize + i] = widget.Submit { ctx: mem.cast[*void](&taps[1usize + i]), invoke: dg.on_design_press }
        i += 1usize
    }
    var no_icons: []const widget.Node = zero
    let (combo, combo_error) = control.image_select_at(a, key, wt, label, names, no_icons, selected, st(grid).opt_drop == id, true, &acts[0usize], acts[1usize..1usize + names.len], width, edge_y, edge_x)
    ret (combo, combo_error)
}

// The Internet Authentication page (internet_authentication.vcl.form.dfm): the authentication type in an image combo box. The
// username and password edits of the Basic type, which the dfm hides under No Authentication, are not drawn; the box does not open yet.
fn opt_internet(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (label, label_error) = control.windows_label_faced(a, &wt, "&Authentication Type:", 13.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if label_error != ok { ret (zero, label_error) }
    parts[0usize] = dg.st_place(a, 10.0, 9.0, label)
    var n = 1usize
    // v3 shows the Basic panel (pnlBasicAuthentication) only under Basic Authentication: the username and password edits and what the credentials are for
    if st(grid).opt_auth == 1u8 {
        let texts = [2]str{ "&Username:", "&Password:" }
        let label_y = [2]f32{ 53.0, 107.0 }
        let edit_y = [2]f32{ 76.0, 130.0 }
        var k = 0usize
        while k < 2usize {
            let (field_label, field_label_error) = control.windows_label_faced(a, &wt, texts[k], 13.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
            if field_label_error != ok { ret (zero, field_label_error) }
            parts[n] = dg.st_place(a, 11.0, label_y[k], field_label)
            n += 1usize
            let (buffer, buffer_error) = mem.alloc[u8](a, 64usize)
            if buffer_error != ok { ret (zero, control.TooLarge) }
            var options = control.field_options()
            options.width = 345.0
            var edit: widget.Node = zero
            var edit_error: err = ok
            if k == 0usize {
                let (made, made_error) = control.text_field(a, grid.key + dg.MENU_KEY + 852545u64, &wt, texts[k], buffer, 0usize, widget.Change[str] { ctx: zero, invoke: on_opt_nothing_str }, widget.Submit { ctx: zero, invoke: on_opt_nothing }, options)
                edit = made
                edit_error = made_error
            } else {
                let (made, made_error) = control.password_field(a, grid.key + dg.MENU_KEY + 852546u64, &wt, texts[k], buffer, 0usize, widget.Change[str] { ctx: zero, invoke: on_opt_nothing_str }, widget.Submit { ctx: zero, invoke: on_opt_nothing }, options)
                edit = made
                edit_error = made_error
            }
            if edit_error != ok { ret (zero, edit_error) }
            parts[n] = dg.st_place(a, 11.0, edit_y[k], edit)
            n += 1usize
            k += 1usize
        }
        let (note, note_error) = control.windows_label_faced(a, &wt, "Those credentials are used to authenticate you during Internet connections being established to either download card art, prices, or software updates.", 13.0, 400u32, style.hex(0u32), false, 345.0, 8u32, 0.0, 0.0, true)
        if note_error != ok { ret (zero, note_error) }
        parts[n] = dg.st_place(a, 11.0, 163.0, note)
        n += 1usize
    }
    let names = [2]str{ "No Authentication", "Basic Authentication" }
    let (combo, combo_error) = opt_drop_combo(a, grid, &wt, 1u8, grid.key + dg.MENU_KEY + 852540u64, "Authentication Type", names[0usize..2usize], usize(st(grid).opt_auth), 189.0, 71.0, 371.0)
    if combo_error != ok { ret (zero, combo_error) }
    parts[n] = dg.st_place(a, 167.0, 9.0, combo)
    n += 1usize
    ret (widget.stack(0u64, control.sized_style(515.0, 384.0), parts[0usize..n]), ok)
}

// The Rules page (rules_options.vcl.form.dfm): the details of the Rules panel in a check list box, 495 x 343. The capture's list has
// two more items than the dfm of this tree (User Card Notes, and Card Notes reworded), so the items are the capture's.
fn opt_check_page(a: *mem.Arena, grid: *dg.Grid, heading: str, labels: []const str, state: []const u8, kind: u8, key: u64) -> (widget.Node, err) {
    let count = labels.len
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (head, head_error) = control.windows_label_faced(a, &wt, heading, 13.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if head_error != ok { ret (zero, head_error) }
    parts[0usize] = dg.st_place(a, 10.0, 9.0, head)
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, count)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (picks, picks_error) = mem.alloc[widget.Submit](a, count)
    if picks_error != ok { ret (zero, control.TooLarge) }
    let (chosen, chosen_error) = mem.alloc[bool](a, count)
    if chosen_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < count {
        taps[i] = dg.DesignTap { grid: grid, kind: kind, value: i }
        picks[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: dg.on_design_press }
        chosen[i] = state[i] != 0u8
        i += 1usize
    }
    let (list, list_error) = control.windows_check_list_at(a, grid.key + dg.MENU_KEY + key, &wt, "Card details", labels, chosen[0usize..count], picks[0usize..count], 495.0, 343.0, usize(st(grid).opt_check), 215.0, 94.0)
    if list_error != ok { ret (zero, list_error) }
    parts[1usize] = dg.st_place(a, 11.0, 32.0, list)
    ret (widget.stack(0u64, control.sized_style(515.0, 384.0), parts[0usize..2usize]), ok)
}

fn opt_rules(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let labels: [18]str = [18]str{ "Card Details (Cost, Type, Rarity, Set, etc.)", "Rules Printed on Card", "Flavor Text", "User Card Notes", "Oracle\xE2\x84\xA2 Rules (latest card rules)", "Card Notes (Official FAQ, Card of the Day, Lexicon, Ask Wizards, etc.)", "Reprint Notes (promos and digital cards details)", "Cycles", "Similar Cards", "Lexicon", "Abilities", "Converted Mana Cost", "Legality", "Collector No", "Artist Details", "Combos", "Online Tools", "Copies in the collection and in the opened decks" }
    let (page, page_error) = opt_check_page(a, grid, "&Card details to display in Rules panel:", labels[0usize..18usize], st(grid).opt_rules[0usize..18usize], 31u8, 852550u64)
    ret (page, page_error)
}

// The Prices page (prices.vcl.form.dfm): the online prices of the Prices panel in the same check list box.
fn opt_prices(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let labels: [5]str = [5]str{ "TCG Player (Aggregated)", "TCG Player", "Magic Traders", "Find Magic Cards", "Wizards Cupboard" }
    let (page, page_error) = opt_check_page(a, grid, "Online prices to display in the Prices panel:", labels[0usize..5usize], st(grid).opt_prices[0usize..5usize], 32u8, 852560u64)
    ret (page, page_error)
}

// The Defaults page (collection_defaults.vcl.form.dfm): the note and the Condition image combo box (335 wide, edge 371 by 99, the
// fit the image_combo_box looks sheet has for this capture). The condition names are filled in by v3's code, not its dfm: they are those of
// v3's open list (states/combo-box-open-list-options-condition).
fn opt_defaults(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (note, note_error) = control.windows_label_faced(a, &wt, "Define default values for cards added to collection.", 13.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if note_error != ok { ret (zero, note_error) }
    parts[0usize] = dg.st_place(a, 10.0, 9.0, note)
    let (label, label_error) = control.windows_label_faced(a, &wt, "&Condition", 13.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if label_error != ok { ret (zero, label_error) }
    parts[1usize] = dg.st_place(a, 10.0, 39.0, label)
    let names = [15]str{ "Unknown", "Sealed", "Brand New", "Mint", "Near Mint", "Fine", "Good", "Fair", "Poor", "Misprint", "Signed", "Foreign", "Graded", "Laminated", "Proof" }
    let (combo, combo_error) = opt_drop_combo(a, grid, &wt, 2u8, grid.key + dg.MENU_KEY + 852590u64, "Condition", names[0usize..15usize], usize(st(grid).opt_cond), 335.0, 99.0, 371.0)
    if combo_error != ok { ret (zero, combo_error) }
    parts[2usize] = dg.st_place(a, 167.0, 37.0, combo)
    ret (widget.stack(0u64, control.sized_style(515.0, 384.0), parts[0usize..3usize]), ok)
}

fn on_opt_morph_speed(ctx: *void, value: i64) -> err {
    st(mem.cast[*dg.Grid](ctx)).opt_speed[0usize] = value
    ret ok
}

fn on_opt_update_speed(ctx: *void, value: i64) -> err {
    st(mem.cast[*dg.Grid](ctx)).opt_speed[1usize] = value
    ret ok
}

// A label of the Morph page: the form's own Tahoma 13 label, or (hint = true) the grey wrapped Segoe 11 text under a spin edit.
fn opt_morph_label(a: *mem.Arena, wt: *const control.Theme, text: str, hint: bool) -> (widget.Node, err) {
    if hint {
        let (note, note_error) = control.windows_label_faced(a, wt, text, 11.0, 400u32, style.hex(0x808080u32), false, 488.0, 7u32, 0.0, 0.0, true)
        ret (note, note_error)
    }
    let (label, label_error) = control.windows_label_faced(a, wt, text, 13.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    ret (label, label_error)
}

// The Morph page (morph.vcl.form.dfm): the Use Morph effect check box, the Morph Speed and Update Speed spin edits each with its grey hint,
// the Flip and Back check boxes and the Card Art Position image combo box. Positions are the capture's minus the body's origin.
fn opt_morph(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 12usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 3usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (acts, acts_error) = mem.alloc[widget.Submit](a, 3usize)
    if acts_error != ok { ret (zero, control.TooLarge) }
    let box_labels = [3]str{ "&Use Morph effect", "Show '&Flip' button", "Show '&Back' button" }
    let box_x = [3]f32{ 215.0, 215.0, 342.0 }
    let box_y = [3]f32{ 71.0, 247.0, 247.0 }
    var i = 0usize
    while i < 3usize {
        taps[i] = dg.DesignTap { grid: grid, kind: 37u8, value: i }
        acts[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: dg.on_design_press }
        let (box, box_error) = control.windows_checkbox_phase(a, grid.key + dg.MENU_KEY + 852620u64 + u64(i), &wt, box_labels[i], st(grid).opt_morph[i] != 0u8, false, &acts[i], true, 21.0, false, 0u32, box_x[i], box_y[i])
        if box_error != ok { ret (zero, box_error) }
        var shift_x: f32 = 0.0
        var shift_y: f32 = 0.0
        if i == 2usize {
            shift_x = 0.0 - 3.0
            shift_y = 0.0 - 2.0
        }
        parts[i] = dg.st_place(a, box_x[i] - 203.0 + shift_x, box_y[i] - 62.0 + shift_y, box)
        i += 1usize
    }
    let texts = [4]str{ "Morph &Speed:", "Defines the duration of the effect in milliseconds. 37 - very fast; 3000 - very slow. Default values is 650.", "&Update Speed:", "Defines the number of milliseconds before update of the card image and rulings is triggered. Default value is 500." }
    let text_x = [4]f32{ 14.0, 17.0, 14.0, 17.0 }
    let text_y = [4]f32{ 46.0, 70.0, 109.0, 136.0 }
    var t = 0usize
    while t < 4usize {
        let (label, label_error) = opt_morph_label(a, &wt, texts[t], t % 2usize == 1usize)
        if label_error != ok { ret (zero, label_error) }
        parts[3usize + t] = dg.st_place(a, text_x[t], text_y[t], label)
        t += 1usize
    }
    let spin_y = [2]f32{ 105.0, 169.0 }
    var s = 0usize
    while s < 2usize {
        let (buffer, buffer_error) = mem.alloc[u8](a, 16usize)
        if buffer_error != ok { ret (zero, control.TooLarge) }
        var low = 37i64
        var high = 3000i64
        var change = widget.Change[i64] { ctx: mem.cast[*void](grid), invoke: on_opt_morph_speed }
        if s == 1usize {
            low = 200i64
            high = 2000i64
            change = widget.Change[i64] { ctx: mem.cast[*void](grid), invoke: on_opt_update_speed }
        }
        let (spin, spin_error) = control.windows_spin_with(a, grid.key + dg.MENU_KEY + 852630u64 + u64(s), &wt, "Speed", buffer, st(grid).opt_speed[s], low, high, 1i64, change, widget.Change[str] { ctx: zero, invoke: on_opt_text }, 67.0, false, spin_y[s])
        if spin_error != ok { ret (zero, spin_error) }
        parts[7usize + s] = dg.st_place(a, 202.0, spin_y[s] - 62.0, spin)
        s += 1usize
    }
    let (position_label, position_label_error) = opt_morph_label(a, &wt, "Card Art &Position:", false)
    if position_label_error != ok { ret (zero, position_label_error) }
    parts[9usize] = dg.st_place(a, 10.0, 217.0, position_label)
    let names = [3]str{ "Stretch", "Fit", "Center" }
    let (combo, combo_error) = opt_drop_combo(a, grid, &wt, 3u8, grid.key + dg.MENU_KEY + 852635u64, "Position", names[0usize..3usize], usize(st(grid).opt_morph[3usize]), 151.0, 278.0, 406.0)
    if combo_error != ok { ret (zero, combo_error) }
    parts[10usize] = dg.st_place(a, 202.0, 216.0, combo)
    ret (widget.stack(0u64, control.sized_style(515.0, 384.0), parts[0usize..11usize]), ok)
}

// The Card Art page (card_art.vcl.form.dfm): the art folders in a check list box with a picture before each row (the folder and the
// application's own icon), the path of the current one in a button edit, Add / Replace / Delete / Validate under it, and the two
// move buttons beside the list. The capture has the first row current: Add and Replace and the up button disabled.
fn opt_card_art(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 10usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let labels = [2]str{ "C:\\Users\\gaddl\\AppData\\Roaming\\MTG Studio\\Card Art", "MTG Studio Download (all editions + promos)" }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 8usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (picks, picks_error) = mem.alloc[widget.Submit](a, 2usize)
    if picks_error != ok { ret (zero, control.TooLarge) }
    let (chosen, chosen_error) = mem.alloc[bool](a, 2usize)
    if chosen_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 2usize {
        taps[i] = dg.DesignTap { grid: grid, kind: 36u8, value: i }
        picks[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: dg.on_design_press }
        chosen[i] = st(grid).opt_art[i] != 0u8
        i += 1usize
    }
    let (art_pictures, art_pictures_error) = cardartlist.pictures(a)
    if art_pictures_error != ok { ret (zero, art_pictures_error) }
    let (list, list_error) = control.windows_check_list_art(a, grid.key + dg.MENU_KEY + 852600u64, &wt, "Card Art", labels[0usize..2usize], chosen[0usize..2usize], picks[0usize..2usize], 464.0, 308.0, usize(st(grid).opt_check), art_pictures, 215.0, 71.0)
    if list_error != ok { ret (zero, list_error) }
    parts[0usize] = dg.st_place(a, 11.0, 9.0, list)
    let (folder, folder_error) = stat_picture(a, 15.0, 12.0, 32usize)
    if folder_error != ok { ret (zero, folder_error) }
    parts[1usize] = folder
    let (app, app_error) = stat_picture(a, 15.0, 30.0, 47usize)
    if app_error != ok { ret (zero, app_error) }
    parts[2usize] = app
    var options = control.field_options()
    options.width = 464.0
    options.window_y = 385.0
    let action = widget.Submit { ctx: zero, invoke: on_opt_nothing }
    let actions = [1]widget.Submit{ action }
    let words = labels[0usize]
    let (path_buffer, path_buffer_error) = mem.alloc[u8](a, 128usize)
    if path_buffer_error != ok { ret (zero, control.TooLarge) }
    let n = control.copy_text(path_buffer, words)
    let (path_edit, path_edit_error) = control.button_edit(a, grid.key + dg.MENU_KEY + 852605u64, &wt, "Path", path_buffer, n, widget.Change[str] { ctx: zero, invoke: on_opt_text }, action, &actions[0usize], "Browse", options)
    if path_edit_error != ok { ret (zero, path_edit_error) }
    parts[3usize] = dg.st_place(a, 11.0, 323.0, path_edit)
    let names = [4]str{ "&Add...", "&Replace...", "&Delete", "&Validate" }
    let xs = [4]f32{ 215.0, 296.0, 377.0, 458.0 }
    var b = 0usize
    while b < 4usize {
        taps[2usize + b] = dg.DesignTap { grid: grid, kind: 40u8, value: b }
        let (button, button_error) = opt_button_state(a, grid, names[b], grid.key + dg.MENU_KEY + 852606u64 + u64(b), &taps[2usize + b], xs[b], 416.0, false, false, b >= 2usize)
        if button_error != ok { ret (zero, button_error) }
        parts[4usize + b] = dg.st_place(a, xs[b] - 203.0, 355.0, button)
        b += 1usize
    }
    let none = style.Corners { top_left: 0.0, top_right: 0.0, bottom_right: 0.0, bottom_left: 0.0 }
    var m = 0usize
    while m < 2usize {
        var move = control.button_options()
        move.width = 25.0
        move.height = 28.0
        move.scaled = true
        move.enabled = m == 1usize
        var id = 58usize
        if m == 1usize { id = 59usize }
        var px = delphiimg.img(id)
        let (tile, tile_error) = wintile.tile_node(a, delphiimg.img_w(id), delphiimg.img_h(id), px[0usize..delphiimg.img_w(id) * delphiimg.img_h(id)])
        if tile_error != ok { ret (zero, tile_error) }
        taps[6usize + m] = dg.DesignTap { grid: grid, kind: 40u8, value: 4usize + m }
        let (move_act, move_act_error) = mem.alloc[widget.Submit](a, 1usize)
        if move_act_error != ok { ret (zero, control.TooLarge) }
        move_act[0usize] = widget.Submit { ctx: mem.cast[*void](&taps[6usize + m]), invoke: dg.on_design_press }
        let (move_button, move_error) = control.windows_button(a, grid.key + dg.MENU_KEY + 852610u64 + u64(m), &wt, "", tile, true, false, false, none, &move_act[0usize], move)
        if move_error != ok { ret (zero, move_error) }
        parts[8usize + m] = dg.st_place(a, 482.0, 28.0 + 34.0 * f32(m), move_button)
        m += 1usize
    }
    ret (widget.stack(0u64, control.sized_style(515.0, 384.0), parts[0usize..10usize]), ok)
}

// A list-style combo box of the Options form: the value shown, its list opening on a tap (kind 46) and picking an item (kind 47, id * 16 + item).
fn opt_combo(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, id: u8, key: u64, selected: usize, choices: []const str, edge_y: f32) -> (widget.Node, err) {
    let (buffer, buffer_error) = mem.alloc[u8](a, 64usize)
    if buffer_error != ok { ret (zero, control.TooLarge) }
    let n = control.copy_text(buffer, choices[selected])
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 1usize + choices.len)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (acts, acts_error) = mem.alloc[widget.Submit](a, 1usize + choices.len)
    if acts_error != ok { ret (zero, control.TooLarge) }
    taps[0usize] = dg.DesignTap { grid: grid, kind: 46u8, value: usize(id) }
    acts[0usize] = widget.Submit { ctx: mem.cast[*void](&taps[0usize]), invoke: dg.on_design_press }
    var i = 0usize
    while i < choices.len {
        taps[1usize + i] = dg.DesignTap { grid: grid, kind: 47u8, value: usize(id) * 16usize + i }
        acts[1usize + i] = widget.Submit { ctx: mem.cast[*void](&taps[1usize + i]), invoke: dg.on_design_press }
        i += 1usize
    }
    var options = control.field_options()
    options.width = 389.0
    options.edge_y = edge_y
    options.edge_x = 321.0
    options.read_only = true
    let (combo, combo_error) = control.combo_box(a, key, wt, "Combo", buffer, n, widget.Change[str] { ctx: zero, invoke: on_opt_nothing_str }, choices, selected, st(grid).opt_drop == id, acts[1usize..1usize + choices.len], widget.Change[usize] { ctx: zero, invoke: on_opt_nothing_at }, &acts[0usize], options)
    ret (combo, combo_error)
}

fn on_opt_nothing_at(ctx: *void, value: usize) -> err { ret ok }

// The Grids page (grids.vcl.form.dfm): Row Color and Font Size combo boxes, the Foil Symbol and Filter Row check boxes, and the
// Incremental Search and Enter Key Action radio groups (486 x 105). Positions are the capture's minus the body origin of Decks.
fn opt_grids(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let colors = [3]str{ "Not Colored", "Against Card Color", "Against Card Rarity" }
    let sizes = [4]str{ "Small", "Medium", "Large", "Extra Large" }
    let (color_label, color_label_error) = control.windows_label_faced(a, &wt, "Row &Color: ", 13.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if color_label_error != ok { ret (zero, color_label_error) }
    parts[0usize] = dg.st_place(a, 19.0, 11.0, color_label)
    let (color, color_error) = opt_combo(a, grid, &wt, 4u8, grid.key + dg.MENU_KEY + 852700u64, usize(st(grid).opt_row_color), colors[0usize..3usize], 71.0)
    if color_error != ok { ret (zero, color_error) }
    parts[1usize] = dg.st_place(a, 117.0, 9.0, color)
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 6usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (acts, acts_error) = mem.alloc[widget.Submit](a, 6usize)
    if acts_error != ok { ret (zero, control.TooLarge) }
    let box_labels = [2]str{ "Show Foil &Symbol", "Show Filter &Row" }
    let box_y = [2]f32{ 40.0, 70.0 }
    let box_window_y = [2]f32{ 102.0, 132.0 }
    var i = 0usize
    while i < 2usize {
        taps[i] = dg.DesignTap { grid: grid, kind: 33u8, value: 1usize + i }
        acts[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: dg.on_design_press }
        let (box, box_error) = control.windows_checkbox_phase(a, grid.key + dg.MENU_KEY + 852571u64 + u64(i), &wt, box_labels[i], st(grid).opt_grid[1usize + i] != 0u8, false, &acts[i], true, 21.0, false, 0u32, 224.0, box_window_y[i])
        if box_error != ok { ret (zero, box_error) }
        parts[2usize + i] = dg.st_place(a, 21.0, box_y[i], box)
        i += 1usize
    }
    let (size_label, size_label_error) = control.windows_label_faced(a, &wt, "&Font Size: ", 13.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if size_label_error != ok { ret (zero, size_label_error) }
    parts[4usize] = dg.st_place(a, 19.0, 99.0, size_label)
    let (size, size_error) = opt_combo(a, grid, &wt, 5u8, grid.key + dg.MENU_KEY + 852710u64, usize(st(grid).opt_font), sizes[0usize..4usize], 159.0)
    if size_error != ok { ret (zero, size_error) }
    parts[5usize] = dg.st_place(a, 117.0, 97.0, size)
    let incremental = [2]str{ "Search from start (typing \"War\" would not find \"Fog of War\")", "Search within (typing \"War\" would find \"Fog of War\")" }
    let enter = [2]str{ "Move to next column", "Move to next row" }
    var g = 0usize
    while g < 2usize {
        var k = 0usize
        while k < 2usize {
            taps[2usize + 2usize * g + k] = dg.DesignTap { grid: grid, kind: 34u8 + u8(g), value: k }
            acts[2usize + 2usize * g + k] = widget.Submit { ctx: mem.cast[*void](&taps[2usize + 2usize * g + k]), invoke: dg.on_design_press }
            k += 1usize
        }
        g += 1usize
    }
    let (g0, g0_error) = control.windows_radio_group_at(a, grid.key + dg.MENU_KEY + 852575u64, &wt, "Incremental Search: ", incremental[0usize..2usize], usize(st(grid).opt_grid[4usize]), acts[2usize..4usize], true, 486.0, 105.0, false, 224.0, 194.0)
    if g0_error != ok { ret (zero, g0_error) }
    parts[6usize] = dg.st_place(a, 20.0, 132.0, g0)
    let (g1, g1_error) = control.windows_radio_group_at(a, grid.key + dg.MENU_KEY + 852580u64, &wt, "Enter Key Action: ", enter[0usize..2usize], usize(st(grid).opt_grid[5usize]), acts[4usize..6usize], true, 486.0, 105.0, false, 224.0, 305.0)
    if g1_error != ok { ret (zero, g1_error) }
    parts[7usize] = dg.st_place(a, 20.0, 244.0, g1)
    ret (widget.stack(0u64, control.sized_style(515.0, 384.0), parts[0usize..8usize]), ok)
}

// The Shortcuts page: the commands in a read-only table, then the shortcut box with Set and Reset.
fn on_opt_chord(ctx: *void) -> err {
    let t = mem.cast[*dg.DesignTap](ctx)
    st(t.grid).opt_pend = u32(t.value)
    ret ok
}

// The edit box records a chord through shortcuts, not a key-taking scope (that took Tab too and trapped the focus in the box):
// F1 to F12, 0 to 9 and A to Z in each of the eight Ctrl, Shift and Alt combinations.
fn opt_record_shortcuts(a: *mem.Arena, grid: *dg.Grid) -> ([]widget.Shortcut, err) {
    let total = 58usize * 8usize
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, total)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (list, list_error) = mem.alloc[widget.Shortcut](a, total)
    if list_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    var combo = 0usize
    while combo < 8usize {
        var m: input.Modifiers = zero
        m.control = (combo & 1usize) != 0usize
        m.shift = (combo & 2usize) != 0usize
        m.alt = (combo & 4usize) != 0usize
        var k = 0usize
        while k < 58usize {
            var code = 0u32
            if k < 12usize { code = 112u32 + u32(k) } else if k < 22usize { code = 48u32 + u32(k - 12usize) } else { code = 65u32 + u32(k - 22usize) }
            var chord = code
            if m.control { chord = chord | 65536u32 }
            if m.shift { chord = chord | 131072u32 }
            if m.alt { chord = chord | 262144u32 }
            taps[i] = dg.DesignTap { grid: grid, kind: 26u8, value: usize(chord) }
            list[i] = widget.Shortcut { key: code, modifiers: m, action: widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: on_opt_chord } }
            i += 1usize
            k += 1usize
        }
        combo += 1usize
    }
    ret (list[0usize..total], ok)
}

// A chord is its key in the low 16 bits and Ctrl, Shift, Alt in bits 16 to 18; 0 is none.
fn on_opt_key(ctx: *void, ev: input.KeyEvent) -> err {
    let grid = mem.cast[*dg.Grid](ctx)
    var k = ev.key.logical
    if k == 0u32 { k = ev.key.physical }
    if k == 16u32 || k == 17u32 || k == 18u32 { ret ok }
    var code = k
    if ev.modifiers.control { code = code | 65536u32 }
    if ev.modifiers.shift { code = code | 131072u32 }
    if ev.modifiers.alt { code = code | 262144u32 }
    st(grid).opt_pend = code
    ret ok
}

fn opt_key_name(k: u32) -> str {
    let f: [12]str = [12]str{ "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12" }
    let c: [36]str = [36]str{ "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z" }
    if k >= 112u32 && k <= 123u32 { ret f[usize(k - 112u32)] }
    if k >= 48u32 && k <= 57u32 { ret c[usize(k - 48u32)] }
    if k >= 65u32 && k <= 90u32 { ret c[usize(k - 65u32) + 10usize] }
    ret "?"
}

fn opt_chord_text(a: *mem.Arena, code: u32, sep: str) -> (str, err) {
    let parts: [4]str = [4]str{ "Ctrl", "Shift", "Alt", opt_key_name(code & 65535u32) }
    let (p, p_error) = mem.alloc[str](a, 4usize)
    if p_error != ok { ret ("", p_error) }
    var n = 0usize
    if (code & 65536u32) != 0u32 { p[n] = parts[0usize]
        n += 1usize }
    if (code & 131072u32) != 0u32 { p[n] = parts[1usize]
        n += 1usize }
    if (code & 262144u32) != 0u32 { p[n] = parts[2usize]
        n += 1usize }
    p[n] = parts[3usize]
    let (joined, joined_error) = str.join(a, p[0usize..n + 1usize], sep)
    ret (joined, joined_error)
}

fn opt_edit_text(row: u8) -> str {
    let t: [18]str = [18]str{ "Ctrl + N", "Ctrl + O", "Ctrl + S", "", "Ctrl + Shift + S", "", "Ctrl + Shift + F4", "", "Ctrl + I", "F6", "F7", "Ctrl + F2", "Ctrl + F3", "Ctrl + F4", "F12", "Shift + F12", "", "" }
    ret t[usize(row)]
}

fn opt_shortcuts(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let titles: [4]str = [4]str{ "", "Group", "Command", "Shortcut" }
    let widths: [4]f32 = [4]f32{ 22.0, 130.0, 195.0, 147.0 }
    let aligns: [4]u8 = [4]u8{ 0u8, 4u8, 4u8, 4u8 }
    var cells: [72]str = [72]str{ "", "File", "New", "Ctrl+N", "", "File", "Open", "Ctrl+O", "", "File", "Save", "Ctrl+S", "", "File", "Save As", "", "", "File", "Save All", "Ctrl+Shift+S", "", "File", "Close", "", "", "File", "Close All", "Ctrl+Shift+F4", "", "File", "Delete Deck", "", "", "File", "Properties", "Ctrl+I", "", "File", "Legality", "F6", "", "File", "Statistics", "F7", "", "File", "Deck from Card Pool", "Ctrl+F2", "", "File", "Collection from Card Pool", "Ctrl+F3", "", "File", "Deck from Collection", "Ctrl+F4", "", "File", "Toggle Mode", "F12", "", "File", "Toggle Mode in Reverse", "Shift+F12", "", "File", "Import", "", "", "File", "Update Prices", "" }
    var fill_row = 0usize
    while fill_row < 18usize {
        let assigned = st(grid).opt_code[fill_row]
        if assigned != 0u32 {
            let (chord_cell, chord_cell_error) = opt_chord_text(a, assigned, "+")
            if chord_cell_error != ok { ret (zero, chord_cell_error) }
            cells[fill_row * 4usize + 3usize] = chord_cell
        }
        fill_row += 1usize
    }
    let no_inks: [0]u32 = zero
    // v3's list: a 21 px header and 18 px rows
    let held_row = grid.look.row_height
    let held_head = grid.look.header_height
    let held_pick = grid.look.selected
    grid.look.row_height = 18.0
    grid.look.header_height = 21.0
    grid.look.selected = gl.rgb(0xD5E4EEu32)
    // a row that was clicked holds the focus: the stronger blue, maroon text and the dotted box
    var row_inks: [18]u32 = zero
    var ink_count = 0usize
    if st(grid).opt_focus != 0u8 {
        grid.look.selected = gl.rgb(0xA6D2FFu32)
        ink_count = 18usize
        row_inks[usize(st(grid).opt_row)] = 0x800000u32
    }
    let (grid_node, grid_error) = st_table(a, grid, titles[0usize..4usize], widths[0usize..4usize], aligns[0usize..4usize], cells[0usize..72usize], row_inks[0usize..ink_count], 255usize, usize(st(grid).opt_row), false, "", 494.0, 332.0)
    grid.look.selected = held_pick
    grid.look.row_height = held_row
    grid.look.header_height = held_head
    if grid_error != ok { ret (zero, grid_error) }
    // the row pictures of v3's list (read off the capture): rows 0 to 10, 14 and 16 of the first column
    let (marks, marks_error) = mem.alloc[widget.Node](a, 48usize)
    if marks_error != ok { ret (zero, control.TooLarge) }
    marks[0usize] = dg.st_place(a, 0.0, 0.0, grid_node)
    var mark_count = 1usize
    if st(grid).opt_focus != 0u8 {
        let (dots, dots_error) = control.dotted_focus(a, gl.rgb(0x000000u32), 494.0, 18.0, control.DotGeom { s: 0.0, line: 0.0, lw: 0.0 - 1.0, tw: 0.0 - 1.0, face: 166.0, whole: true })
        if dots_error != ok { ret (zero, dots_error) }
        marks[mark_count] = dg.st_place(a, 0.0, 22.0 + 18.0 * f32(st(grid).opt_row), dots)
        mark_count += 1usize
    }
    var mark_row = 0usize
    while mark_row < 17usize {
        var mark_id = 1000usize
        if mark_row <= 10usize { mark_id = 34usize + mark_row }
        if mark_row == 14usize { mark_id = 45usize }
        if mark_row == 16usize { mark_id = 46usize }
        if mark_id < 1000usize {
            let (mark_pic, mark_error) = stat_picture(a, 4.0, 21.0 + 18.0 * f32(mark_row), mark_id)
            if mark_error != ok { ret (zero, mark_error) }
            marks[mark_count] = mark_pic
            mark_count += 1usize
        }
        mark_row += 1usize
    }
    // a tap on a row selects it
    let (row_taps, row_taps_error) = mem.alloc[dg.DesignTap](a, 18usize)
    if row_taps_error != ok { ret (zero, control.TooLarge) }
    var tap_row = 0usize
    while tap_row < 18usize {
        row_taps[tap_row] = dg.DesignTap { grid: grid, kind: 23u8, value: tap_row }
        let row_face = control.sized_style(480.0, 18.0)
        marks[mark_count] = dg.st_place(a, 0.0, 21.0 + 18.0 * f32(tap_row), widget.region(grid.key + dg.MENU_KEY + 852410u64 + u64(tap_row), widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&row_taps[tap_row]), invoke: dg.on_design_tap }, gestures: 1u8, enabled: true, focusable: true }, row_face, zero))
        mark_count += 1usize
        tap_row += 1usize
    }
    // the list's slim scroll bar as v3 draws it: a 15 px #F0F0F0 track at x 694 of the window and a 3 px thumb at its top
    let (sb, sb_error) = st_scroll(a, grid, 480.0, 1.0, 332.0, 34.0, 298.0, true)
    if sb_error != ok { ret (zero, sb_error) }
    marks[mark_count] = sb
    mark_count += 1usize
    let (edge_top, edge_top_error) = dg.st_rect(a, 0.0, 0.0, 496.0, 1.0, 0xAAADB3u32, 0xAAADB3u32, 0.0)
    let (edge_bottom, edge_bottom_error) = dg.st_rect(a, 0.0, 333.0, 496.0, 1.0, 0xCED0D4u32, 0xCED0D4u32, 0.0)
    let (edge_left, edge_left_error) = dg.st_rect(a, 0.0, 0.0, 1.0, 334.0, 0x93979Fu32, 0x93979Fu32, 0.0)
    let (edge_right, edge_right_error) = dg.st_rect(a, 495.0, 0.0, 1.0, 334.0, 0xBBBDC1u32, 0xBBBDC1u32, 0.0)
    let (inner_top, inner_top_error) = dg.st_rect(a, 1.0, 1.0, 494.0, 1.0, 0xD2D3D7u32, 0xD2D3D7u32, 0.0)
    let (inner_left, inner_left_error) = dg.st_rect(a, 1.0, 2.0, 1.0, 331.0, 0xECEDEEu32, 0xECEDEEu32, 0.0)
    if edge_top_error != ok || edge_bottom_error != ok || edge_left_error != ok || edge_right_error != ok || inner_top_error != ok || inner_left_error != ok { ret (zero, control.TooLarge) }
    marks[mark_count + 4usize] = inner_top
    marks[mark_count + 5usize] = inner_left
    marks[mark_count] = edge_top
    marks[mark_count + 1usize] = edge_bottom
    marks[mark_count + 2usize] = edge_left
    marks[mark_count + 3usize] = edge_right
    let table_stack = widget.stack(0u64, control.sized_style(496.0, 334.0), marks[0usize..mark_count + 6usize])
    let (rsteps, rsteps_error) = mem.alloc[dg.DesignTap](a, 2usize)
    if rsteps_error != ok { ret (zero, control.TooLarge) }
    rsteps[0usize] = dg.DesignTap { grid: grid, kind: 255u8, value: 0usize }
    rsteps[1usize] = dg.DesignTap { grid: grid, kind: 255u8, value: 1usize }
    let (rkeys, rkeys_error) = mem.alloc[widget.Shortcut](a, 3usize)
    if rkeys_error != ok { ret (zero, control.TooLarge) }
    var rplain: input.Modifiers = zero
    var rno_submit: widget.Submit = zero
    rkeys[0usize] = widget.Shortcut { key: 38u32, modifiers: rplain, action: widget.Submit { ctx: mem.cast[*void](&rsteps[0usize]), invoke: on_opt_row_step } }
    rkeys[1usize] = widget.Shortcut { key: 40u32, modifiers: rplain, action: widget.Submit { ctx: mem.cast[*void](&rsteps[1usize]), invoke: on_opt_row_step } }
    rkeys[2usize] = widget.Shortcut { key: 13u32, modifiers: rplain, action: widget.Submit { ctx: mem.cast[*void](grid), invoke: on_stat_escape } }
    let table_scoped = widget.scope(grid.key + dg.MENU_KEY + 852442u64, widget.Scope { traps_focus: false, shortcuts: rkeys[0usize..3usize], default_action: rno_submit, cancel_action: rno_submit, keys: zero }, style.defaults(), dg.one(a, table_stack))
    var shown = opt_edit_text(st(grid).opt_row)
    var shown_code = st(grid).opt_code[usize(st(grid).opt_row)]
    if st(grid).opt_pend != 0u32 { shown_code = st(grid).opt_pend }
    if shown_code != 0u32 {
        let (chord, chord_error) = opt_chord_text(a, shown_code, " + ")
        if chord_error != ok { ret (zero, chord_error) }
        shown = chord
    }
    let (edit, box_error) = dg.v3_edit(a, grid, shown, 329.0)
    if box_error != ok { ret (zero, box_error) }
    let (kdata, kdata_error) = mem.alloc[dg.DesignTap](a, 2usize)
    if kdata_error != ok { ret (zero, control.TooLarge) }
    var no_submit2: widget.Submit = zero
    let focus_edit = widget.region(grid.key + dg.MENU_KEY + 852440u64, widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&kdata[0usize]), invoke: dg.on_design_tap }, gestures: 1u8, enabled: true, focusable: true }, style.defaults(), dg.one(a, edit))
    kdata[0usize] = dg.DesignTap { grid: grid, kind: 255u8, value: 0usize }
    let (rec_keys, rec_error) = opt_record_shortcuts(a, grid)
    if rec_error != ok { ret (zero, rec_error) }
    let recorder = widget.scope(grid.key + dg.MENU_KEY + 852441u64, widget.Scope { traps_focus: false, shortcuts: rec_keys, default_action: no_submit2, cancel_action: no_submit2, keys: zero }, style.defaults(), dg.one(a, focus_edit))
    let box = widget.padded(0u64, 0.0, 0.0, 3.0, 0.0, style.defaults(), dg.one(a, recorder))
    let (idle, idle_error) = mem.alloc[dg.DesignTap](a, 2usize)
    if idle_error != ok { ret (zero, control.TooLarge) }
    idle[0usize] = dg.DesignTap { grid: grid, kind: 24u8, value: 0usize }
    idle[1usize] = dg.DesignTap { grid: grid, kind: 25u8, value: 0usize }
    let (set_button, set_error) = dg.v3_button_edge(a, grid, "Set", 0.0, grid.key + dg.MENU_KEY + 852403u64, &idle[0usize], true, 0.0, 0xADADADu32)
    if set_error != ok { ret (zero, set_error) }
    let (reset_button, reset_error) = dg.v3_button_edge(a, grid, "Reset", 0.0, grid.key + dg.MENU_KEY + 852404u64, &idle[1usize], true, 0.0, 0xADADADu32)
    if reset_error != ok { ret (zero, reset_error) }
    let (foot, foot_error) = mem.alloc[widget.Node](a, 3usize)
    if foot_error != ok { ret (zero, control.TooLarge) }
    foot[0usize] = box
    foot[1usize] = set_button
    foot[2usize] = reset_button
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var framed = control.sized_style(496.0, 334.0)
    framed.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    parts[0usize] = widget.padded(0u64, 10.0, 9.0, 0.0, 0.0, style.defaults(), dg.one(a, widget.box(0u64, framed, dg.one(a, table_scoped))))
    let row = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 0.0 }, control.sized_style(496.0, 23.0), foot[0usize..3usize])
    parts[1usize] = widget.padded(0u64, 2.0, 7.0, 0.0, 0.0, style.defaults(), dg.one(a, row))
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, control.sized_style(515.0, 384.0), parts[0usize..2usize]), ok)
}

// A button of the Options form: the library Windows button, placed where the dfm puts it (`x`, 456 of the form). The form is DPI scaled,
// so the button and its focus ring sit at sub-pixel phases that grow with the position: the factors of the looks sheet's Options row.
fn opt_button(a: *mem.Arena, grid: *dg.Grid, text: str, key: u64, tap: *dg.DesignTap, x: f32, y: f32, is_default: bool, focused: bool) -> (widget.Node, err) {
    let (button, button_error) = opt_button_state(a, grid, text, key, tap, x, y, is_default, focused, true)
    ret (button, button_error)
}

fn opt_button_state(a: *mem.Arena, grid: *dg.Grid, text: str, key: u64, tap: *dg.DesignTap, x: f32, y: f32, is_default: bool, focused: bool, enabled: bool) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (act, act_error) = mem.alloc[widget.Submit](a, 1usize)
    if act_error != ok { ret (zero, control.TooLarge) }
    act[0usize] = widget.Submit { ctx: mem.cast[*void](tap), invoke: dg.on_design_press }
    var o = control.button_options()
    if is_default { o.variant = .Default }
    o.scaled = true
    o.enabled = enabled
    o.focused = focused
    o.shift_x = 0.03 + x * 0.000714
    o.shift_y = 0.03 + y * 0.000990
    o.ring_x = 0.0 - 0.005 + x * 0.000738
    o.ring_y = 0.0 - 0.0243 + y * 0.000742
    let none = style.Corners { top_left: 0.0, top_right: 0.0, bottom_right: 0.0, bottom_left: 0.0 }
    let (button, button_error) = control.windows_button(a, key, &wt, text, zero, false, true, false, none, &act[0usize], o)
    ret (button, button_error)
}

// The foot of the form, 712 x 39: OK (the default button), Cancel and Apply at x 468, 552 and 636 (460, 544, 628 of the client), 9 px down.
fn opt_footer(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 3usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    taps[0usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 0usize }
    taps[1usize] = dg.DesignTap { grid: grid, kind: 27u8, value: 0usize }
    taps[2usize] = dg.DesignTap { grid: grid, kind: 26u8, value: 0usize }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let cancel_key = grid.key + dg.MENU_KEY + 852402u64
    let cancel_focused = control.control_state(grid.theme, cancel_key, true, false).focus_visible
    let (ok_button, ok_error) = opt_button(a, grid, "OK", grid.key + dg.MENU_KEY + 852401u64, &taps[0usize], 468.0, 456.0, true, false)
    if ok_error != ok { ret (zero, ok_error) }
    let (cancel_button, cancel_error) = opt_button(a, grid, "Cancel", cancel_key, &taps[1usize], 552.0, 456.0, false, cancel_focused)
    if cancel_error != ok { ret (zero, cancel_error) }
    let (apply_button, apply_error) = opt_button(a, grid, "&Apply", grid.key + dg.MENU_KEY + 852407u64, &taps[2usize], 636.0, 456.0, false, false)
    if apply_error != ok { ret (zero, apply_error) }
    parts[0usize] = dg.st_place(a, 462.0, 11.0, ok_button)
    parts[1usize] = dg.st_place(a, 546.0, 11.0, cancel_button)
    parts[2usize] = dg.st_place(a, 630.0, 11.0, apply_button)
    ret (widget.stack(0u64, control.sized_style(712.0, 39.0), parts[0usize..3usize]), ok)
}

fn options_panel(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (rows, rows_error) = mem.alloc[widget.Node](a, 3usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    let (title, title_error) = dg.window_title(a, grid, 2u8, "Options", 712.0, 31.0, true)
    if title_error != ok { ret (zero, title_error) }
    rows[0usize] = title
    let (pages, pages_error) = opt_pages(a, grid)
    if pages_error != ok { ret (zero, pages_error) }
    let (head, head_error) = opt_header(a, grid, opt_page_name(usize(st(grid).sw_page)))
    if head_error != ok { ret (zero, head_error) }
    var body: widget.Node = zero
    var body_error: err = ok
    if st(grid).sw_page == 0u8 {
        let (page, page_error) = opt_interface(a, grid)
        body = page
        body_error = page_error
    } else if st(grid).sw_page == 1u8 {
        let (page, page_error) = opt_decks(a, grid)
        body = page
        body_error = page_error
    } else if st(grid).sw_page == 3u8 {
        let (page, page_error) = opt_passwords(a, grid)
        body = page
        body_error = page_error
    } else if st(grid).sw_page == 4u8 {
        let (page, page_error) = opt_internet(a, grid)
        body = page
        body_error = page_error
    } else if st(grid).sw_page == 5u8 {
        let (page, page_error) = opt_rules(a, grid)
        body = page
        body_error = page_error
    } else if st(grid).sw_page == 6u8 {
        let (page, page_error) = opt_prices(a, grid)
        body = page
        body_error = page_error
    } else if st(grid).sw_page == 7u8 {
        let (page, page_error) = opt_grids(a, grid)
        body = page
        body_error = page_error
    } else if st(grid).sw_page == 8u8 {
        let (page, page_error) = opt_defaults(a, grid)
        body = page
        body_error = page_error
    } else if st(grid).sw_page == 9u8 {
        let (page, page_error) = opt_card_art(a, grid)
        body = page
        body_error = page_error
    } else if st(grid).sw_page == 10u8 {
        let (page, page_error) = opt_morph(a, grid)
        body = page
        body_error = page_error
    } else {
        let (page, page_error) = opt_shortcuts(a, grid)
        body = page
        body_error = page_error
    }
    if body_error != ok { ret (zero, body_error) }
    let (right, right_error) = mem.alloc[widget.Node](a, 2usize)
    if right_error != ok { ret (zero, control.TooLarge) }
    right[0usize] = widget.padded(0u64, 2.0, 1.0, 0.0, 1.0, style.defaults(), dg.one(a, head))
    right[1usize] = body
    let (halves, halves_error) = mem.alloc[widget.Node](a, 2usize)
    if halves_error != ok { ret (zero, control.TooLarge) }
    let (bar_line, bar_error) = dg.st_rect(a, 198.0, 1.0, 1.0, 414.0, 0xACACACu32, 0xACACACu32, 0.0)
    if bar_error != ok { ret (zero, bar_error) }
    let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
    if pair_error != ok { ret (zero, control.TooLarge) }
    pair[0usize] = dg.st_place(a, -1.0, 1.0, pages)
    pair[1usize] = bar_line
    halves[0usize] = widget.stack(0u64, control.sized_style(197.0, 416.0), pair[0usize..2usize])
    halves[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, control.sized_style(515.0, 416.0), right[0usize..2usize])
    rows[1usize] = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, control.sized_style(712.0, 416.0), halves[0usize..2usize])
    let (foot, foot_error) = opt_footer(a, grid)
    if foot_error != ok { ret (zero, foot_error) }
    rows[2usize] = foot
    var no_submit: widget.Submit = zero
    let panel = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, sw_frame(714.0, 488.0), rows[0usize..3usize])
    ret (widget.scope(grid.key + dg.MENU_KEY + 852197u64, widget.Scope { traps_focus: true, shortcuts: zero, default_action: widget.Submit { ctx: mem.cast[*void](grid), invoke: on_stat_escape }, cancel_action: widget.Submit { ctx: mem.cast[*void](grid), invoke: on_stat_escape }, keys: zero }, style.defaults(), dg.one(a, panel)), ok)
}

fn stat_tab_name(i: usize) -> str {
    if i == 0usize { ret "Colors" }
    if i == 1usize { ret "Rarity" }
    if i == 2usize { ret "Card Type" }
    if i == 3usize { ret "Editions" }
    if i == 4usize { ret "Mana Analyser" }
    if i == 5usize { ret "Mana Product" }
    if i == 6usize { ret "Power Analyser" }
    if i == 7usize { ret "Probability" }
    if i == 8usize { ret "Mana Slots" }
    if i == 9usize { ret "Start Hand" }
    ret "Advanced"
}

fn stat_banner_text(i: usize) -> str {
    if i == 0usize { ret "Card breakdown by card colors." }
    if i == 1usize { ret "Card breakdown by card rarity." }
    if i == 2usize { ret "Card breakdown by card types." }
    if i == 3usize { ret "Card breakdown by editions." }
    if i == 4usize { ret "Detailed mana breakdown by colors and turns." }
    if i == 5usize { ret "Mana production by turns." }
    if i == 6usize { ret "Power and Toughness by turns." }
    if i == 7usize { ret "Detailed turn breakdown by drawing cards probability." }
    if i == 8usize { ret "Mana Slots analysis (known as George Baxter Analysis) allows you to evaluate the actual mana required to play the cards." }
    ret "Descriptive statistics on main deck card characteristics."
}

// The tab caption with v3's mnemonic marked ('&'), read off the captures' underlines.
fn stat_tab_caption(i: usize) -> str {
    if i == 0usize { ret "&Colors" }
    if i == 1usize { ret "&Rarity" }
    if i == 2usize { ret "Card &Type" }
    if i == 3usize { ret "&Editions" }
    if i == 4usize { ret "&Mana Analyser" }
    if i == 7usize { ret "&Probability" }
    if i == 8usize { ret "Mana &Slots" }
    if i == 9usize { ret "Start &Hand" }
    ret stat_tab_name(i)
}

// The width of a tab's caption in v3's GDI advances (whole pixels; the captured tab width less 30), 0 where the layout's own rounds the same.
fn stat_tab_ink(i: usize, chosen: bool) -> f32 {
    if i == 0usize && !chosen { ret 31.0 }
    if i == 10usize && chosen { ret 48.0 }
    if i == 1usize { ret 29.0 }
    if i == 2usize { ret 50.0 }
    if i == 3usize { ret 37.0 }
    if i == 4usize { ret 71.0 }
    if i == 5usize { ret 66.0 }
    if i == 6usize { ret 75.0 }
    if i == 7usize { ret 50.0 }
    if i == 8usize { ret 52.0 }
    if i == 9usize { ret 52.0 }
    ret 0.0
}

fn stat_tab_pick(ctx: *void) -> err {
    let t = mem.cast[*dg.DesignTap](ctx)
    st(t.grid).sw_tab = u8(t.value)
    ret ok
}

// The tab strip: the library's Windows page-control tabs (control.tabs_of) on the eleven Statistics tabs.
fn stat_tabs(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (labels, labels_error) = mem.alloc[str](a, 11usize)
    if labels_error != ok { ret (zero, control.TooLarge) }
    let (picks, picks_error) = mem.alloc[widget.Submit](a, 11usize)
    if picks_error != ok { ret (zero, control.TooLarge) }
    let (icons, icons_error) = mem.alloc[control.GlyphKind](a, 11usize)
    if icons_error != ok { ret (zero, control.TooLarge) }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 11usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 11usize {
        labels[i] = stat_tab_caption(i)
        taps[i] = dg.DesignTap { grid: grid, kind: 20u8, value: i }
        picks[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: stat_tab_pick }
        icons[i] = .Picture
        i += 1usize
    }
    // v3's own image-list bitmaps of the tabs (ilDecker ids 13, then 14 to 21 for the tabs after Card Type)
    let (pictures, pictures_error) = mem.alloc[control.TabPicture](a, 11usize)
    if pictures_error != ok { ret (zero, control.TooLarge) }
    i = 0usize
    while i < 11usize {
        var id = 13usize
        if i > 2usize { id = 11usize + i }
        let (pixels, pixels_error) = mem.alloc[u32](a, 324usize)
        if pixels_error != ok { ret (zero, control.TooLarge) }
        let art = delphiimg.img(id)
        var k = 0usize
        while k < 324usize {
            pixels[k] = art[k]
            k += 1usize
        }
        var ink = stat_tab_ink(i, false)
        var ink_chosen = stat_tab_ink(i, true)
        pictures[i] = control.TabPicture { size: delphiimg.img_w(id), pixels: pixels[0usize..324usize], ink: ink, ink_chosen: ink_chosen }
        i += 1usize
    }
    var options = control.tabs_options()
    options.icons = icons[0usize..11usize]
    options.pictures = pictures[0usize..11usize]
    let (strip, strip_error) = control.tabs_of(a, grid.key + dg.MENU_KEY + 852199u64, &wt, labels[0usize..11usize], usize(st(grid).sw_tab), picks[0usize..11usize], options)
    if strip_error != ok { ret (zero, strip_error) }
    var outer = control.sized_style(941.0, 24.0)
    outer.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    ret (widget.stack(0u64, outer, dg.one(a, dg.st_place(a, 1.0, 1.0, strip))), ok)
}

// The grey banner under the tabs, 40 high; the Probability one has a second line.
type TickInk = struct { arena: *mem.Arena, color: u32 }

// A legend swatch: 20 x 16 px, a quarter of an ellipse (centre at the bottom left) on the pie tabs, a plain block on the others.
fn stat_quarter_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let t = mem.cast[*TickInk](ctx)
    let (made, made_error) = geometry.path_builder(t.arena, 4usize, 8usize)
    if made_error != ok { ret made_error }
    var path = made
    let k = 0.5523f32
    try geometry.move_to(&path, geometry.Point { x: area.x, y: area.y + 16.0 })
    try geometry.line_to(&path, geometry.Point { x: area.x, y: area.y })
    try geometry.cubic_to(&path, geometry.Point { x: area.x + 20.0 * k, y: area.y }, geometry.Point { x: area.x + 20.0, y: area.y + 16.0 * (1.0 - k) }, geometry.Point { x: area.x + 20.0, y: area.y + 16.0 })
    try geometry.close_path(&path)
    ret scene.push(b, scene.Command { FillPath: scene.FillPath { path: geometry.finish(&path), brush: paint.Brush { Solid: gl.rgb(t.color) } } })
}

fn stat_swatch(a: *mem.Arena, x: f32, y: f32, color: u32, pie: bool) -> (widget.Node, err) {
    if !pie {
        let (block, block_error) = dg.st_rect(a, x, y, 20.0, 16.0, color, color, 0.0)
        ret (block, block_error)
    }
    let (inks, inks_error) = mem.alloc[TickInk](a, 1usize)
    if inks_error != ok { ret (zero, control.TooLarge) }
    inks[0usize] = TickInk { arena: a, color: color }
    var none: []const widget.Node = zero
    let part = widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&inks[0usize]), measure: control.ring_measure, paint: stat_quarter_paint, state: widget.bytes_of[TickInk](&inks[0usize]) } }, style: control.sized_style(20.0, 16.0), children: none }
    ret (dg.st_place(a, x, y, part), ok)
}

// The check mark of a legend box: v3's 7 x 7 px mark as the coverage (0 to 255) of the box's own colour, read off the capture
// (the box's cyan, 96 on white); it sits 3 px in and 4 px down.
fn stat_tick_node(a: *mem.Arena, x: f32, y: f32, color: u32) -> (widget.Node, err) {
    let cover: [49]u32 = [49]u32{
        0u32, 0u32, 0u32, 0u32, 16u32, 196u32, 207u32,
        16u32, 0u32, 0u32, 16u32, 196u32, 207u32, 204u32,
        196u32, 16u32, 16u32, 196u32, 207u32, 204u32, 48u32,
        207u32, 196u32, 196u32, 207u32, 204u32, 48u32, 0u32,
        204u32, 207u32, 207u32, 204u32, 48u32, 0u32, 0u32,
        48u32, 204u32, 204u32, 48u32, 0u32, 0u32, 0u32,
        0u32, 48u32, 48u32, 0u32, 0u32, 0u32, 0u32 }
    let (px, px_error) = mem.alloc[u32](a, 49usize)
    if px_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 49usize {
        px[i] = (cover[i] << 24u32) | (color & 0xFFFFFFu32)
        i += 1usize
    }
    let (tile, tile_error) = wintile.tile_node(a, 7usize, 7usize, px[0usize..49usize])
    if tile_error != ok { ret (zero, tile_error) }
    ret (dg.st_place(a, x + 3.0, y + 4.0, tile), ok)
}

// Card Type's banner: v3 puts the Details Level list where the other tabs put their words.
fn stat_details_banner(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (bar, bar_error) = dg.st_rect(a, 0.0, 0.0, 941.0, 39.0, 0xF0F0F0u32, 0xF0F0F0u32, 0.0)
    if bar_error != ok { ret (zero, bar_error) }
    let (label, label_error) = dg.caption_node(a, grid, "&Details Level:", gl.rgb(0x000000u32))
    if label_error != ok { ret (zero, label_error) }
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = style.windows(.Light)
    let (wt, wt_error) = mem.alloc[control.Theme](a, 1usize)
    if wt_error != ok { ret (zero, control.TooLarge) }
    wt[0usize] = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let levels = [4]str{ "General", "Main", "Detailed", "Tribes (creature types)" }
    let (box, box_error) = opt_drop_combo(a, grid, &wt[0usize], 6u8, grid.key + dg.MENU_KEY + 852640u64, "Details Level", levels[0usize..4usize], usize(st(grid).stat_level), 196.0, 0.0, 0.0)
    if box_error != ok { ret (zero, box_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    parts[0usize] = bar
    parts[1usize] = dg.st_place(a, 11.0, 13.0, label)
    parts[2usize] = dg.st_place(a, 166.0, 10.0, box)
    let (top, top_error) = dg.st_rect(a, 0.0, 2.0, 940.0, 1.0, 0xA0A0A0u32, 0xA0A0A0u32, 0.0)
    if top_error != ok { ret (zero, top_error) }
    let (left, left_error) = dg.st_rect(a, 0.0, 2.0, 1.0, 37.0, 0xA0A0A0u32, 0xA0A0A0u32, 0.0)
    if left_error != ok { ret (zero, left_error) }
    parts[3usize] = top
    parts[4usize] = left
    ret (widget.stack(0u64, control.sized_style(941.0, 39.0), parts[0usize..5usize]), ok)
}

fn stat_banner(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    if st(grid).sw_tab == 2u8 {
        let (details, details_error) = stat_details_banner(a, grid)
        ret (details, details_error)
    }
    let size_was = grid.look.text_size
    grid.look.text_size = 10.0f32
    let (words, words_error) = dg.flat_text(a, grid, stat_banner_text(usize(st(grid).sw_tab)), gl.rgb(0x000000u32))
    let (more, more_error) = dg.flat_text(a, grid, "Probability is the measure of how likely an event is.", gl.rgb(0x000000u32))
    grid.look.text_size = size_was
    if words_error != ok { ret (zero, words_error) }
    if more_error != ok { ret (zero, more_error) }
    var lines = dg.one(a, words)
    if st(grid).sw_tab == 7u8 {
        let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
        if pair_error != ok { ret (zero, control.TooLarge) }
        pair[0usize] = words
        pair[1usize] = more
        lines = pair[0usize..2usize]
    }
    // v3's banner: a #A0A0A0 line along its top (row 25 of the window) and down its left side, none below
    let (top, top_error) = dg.st_rect(a, 0.0, 2.0, 940.0, 1.0, 0xA0A0A0u32, 0xA0A0A0u32, 0.0)
    if top_error != ok { ret (zero, top_error) }
    let (left, left_error) = dg.st_rect(a, 0.0, 2.0, 1.0, 37.0, 0xA0A0A0u32, 0xA0A0A0u32, 0.0)
    if left_error != ok { ret (zero, left_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    parts[0usize] = top
    parts[1usize] = left
    parts[2usize] = dg.st_place(a, 0.0, 3.0, widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Center, cross: .Center, gap: 0.0 }, control.sized_style(941.0, 36.0), lines))
    var bar = control.sized_style(941.0, 39.0)
    bar.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    ret (widget.stack(0u64, bar, parts[0usize..3usize]), ok)
}

fn stat_editions(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    var stats = st(grid).deck_stats
    if !stats.set { stats = stat_sample() }
    var n = stats.editions
    if n > 19usize { n = 19usize }
    let titles: [3]str = [3]str{ "Edition", "Abbreviation", "Quantity" }
    let widths: [3]f32 = [3]f32{ 313.0, 313.0, 314.0 }
    let aligns: [3]u8 = [3]u8{ 13u8, 9u8, 9u8 }
    let (cells, cells_error) = mem.alloc[str](a, 3usize * n + 1usize)
    if cells_error != ok { ret (zero, control.TooLarge) }
    let (inks, inks_error) = mem.alloc[u32](a, n + 1usize)
    if inks_error != ok { ret (zero, control.TooLarge) }
    var r = 0usize
    while r < n {
        cells[3usize * r] = stats.edition_names[r]
        cells[3usize * r + 1usize] = stats.edition_codes[r]
        let (b, b_error) = str.builder(a, 12usize)
        if b_error != ok { ret (zero, b_error) }
        var sb = b
        if str.push_usize(&sb, usize(stats.edition_counts[r])) != ok { ret (zero, control.TooLarge) }
        cells[3usize * r + 2usize] = str.done(&sb)
        inks[r] = stats.edition_inks[r]
        r += 1usize
    }
    let held_row = grid.look.row_height
    grid.look.row_height = 18.0
    let held_head = grid.look.header_height
    grid.look.header_height = 19.0f32
    let (tbl, tbl_error) = st_table(a, grid, titles[0usize..3usize], widths[0usize..3usize], aligns[0usize..3usize], cells[0usize..3usize * n], inks[0usize..n], 2usize, 255usize, false, "", 941.0, 368.0)
    grid.look.row_height = held_row
    grid.look.header_height = held_head
    if tbl_error != ok { ret (zero, tbl_error) }
    // v3's list rules: a #DCDCDC line under each 18 px row and one between the columns
    let (parts, parts_error) = mem.alloc[widget.Node](a, n + 3usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    parts[0usize] = tbl
    var k = 0usize
    while k < n {
        let (line, line_error) = dg.st_rect(a, 1.0, 37.0 + 18.0 * f32(k), 939.0, 1.0, 0xDCDCDCu32, 0xDCDCDCu32, 0.0)
        if line_error != ok { ret (zero, line_error) }
        parts[1usize + k] = line
        k += 1usize
    }
    var c = 0usize
    while c < 2usize {
        let (line, line_error) = dg.st_rect(a, 313.0 + 313.0 * f32(c), 1.0, 1.0, 18.0 * f32(n) + 18.0, 0xDCDCDCu32, 0xDCDCDCu32, 0.0)
        if line_error != ok { ret (zero, line_error) }
        parts[1usize + n + c] = line
        c += 1usize
    }
    let (outer, outer_error) = mem.alloc[widget.Node](a, 5usize)
    if outer_error != ok { ret (zero, control.TooLarge) }
    outer[0usize] = dg.st_place(a, 1.0, 1.0, widget.stack(0u64, control.sized_style(941.0, 368.0), parts[0usize..n + 3usize]))
    let (top, top_error) = dg.st_rect(a, 1.0, 1.0, 941.0, 1.0, 0x828790u32, 0x828790u32, 0.0)
    let (bottom, bottom_error) = dg.st_rect(a, 1.0, 368.0, 941.0, 1.0, 0x828790u32, 0x828790u32, 0.0)
    let (left, left_error) = dg.st_rect(a, 1.0, 1.0, 1.0, 368.0, 0x828790u32, 0x828790u32, 0.0)
    let (right, right_error) = dg.st_rect(a, 941.0, 1.0, 1.0, 368.0, 0x828790u32, 0x828790u32, 0.0)
    if top_error != ok || bottom_error != ok || left_error != ok || right_error != ok { ret (zero, control.TooLarge) }
    outer[1usize] = top
    outer[2usize] = bottom
    outer[3usize] = left
    outer[4usize] = right
    ret (widget.stack(0u64, control.sized_style(941.0, 368.0), outer[0usize..5usize]), ok)
}

fn stat_advanced(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let titles: [6]str = [6]str{ "Characteristic", "Power", "Toughness", "CMC", "Mana Product", "# of Rules" }
    let widths: [6]f32 = [6]f32{ 175.0, 150.0, 150.0, 150.0, 150.0, 150.0 }
    let aligns: [6]u8 = [6]u8{ 5u8, 16u8, 16u8, 17u8, 17u8, 18u8 }
    let cells: [114]str = [114]str{ "Count (N)", "2", "2", "9", "3", "10", "Missing (N*)", "8", "8", "1", "7", "0", "Arithmetic Mean", "2.500", "2.500", "2.556", "5.000", "1.000", "Trimmed Mean (5%)", "2.500", "2.500", "2.556", "5.000", "1.000", "Harmonic Mean", "2.400", "2.400", "2.400", "5.000", "1.000", "Geometric Mean", "2.449", "2.449", "2.473", "5.000", "1.000", "MSSD", "0.500", "0.500", "0.500", "0.000", "0.000", "Mode", "-INF", "-INF", "2", "5", "1", "Mode Frequency", "0", "0", "5", "3", "10", "Standard Deviation", "0.707", "0.707", "0.726", "0.000", "0.000", "Population Std Dev", "0.500", "0.500", "0.685", "0.000", "0.000", "Sum", "5", "5", "23", "15", "10", "Sum of Squares", "13", "13", "63", "75", "10", "Variance", "0.500", "0.500", "0.528", "0.000", "0.000", "Total Variance", "0.500", "0.500", "4.222", "0.000", "0.000", "Population Variance", "0.250", "0.250", "0.469", "0.000", "0.000", "Minimum", "2", "2", "2", "5", "1", "Quartile 1 (Q1)", "2.000", "2.000", "2.000", "5.000", "1.000", "Median", "2.500", "2.500", "2.000", "5.000", "1.000" }
    let no_inks: [0]u32 = zero
    // v3's list: 18 px rows, a 1 px frame, and a 15 px scroll bar (a 2 px thumb) at the right
    let held_row = grid.look.row_height
    grid.look.row_height = 18.0
    let (tbl, tbl_error) = st_table(a, grid, titles[0usize..6usize], widths[0usize..6usize], aligns[0usize..6usize], cells[0usize..114usize], no_inks[0usize..0usize], 255usize, 255usize, true, "", 925.0, 366.0)
    grid.look.row_height = held_row
    if tbl_error != ok { ret (zero, tbl_error) }
    let (side, side_error) = st_scroll(a, grid, 0.0, 0.0, 366.0, 235.0, 332.0, true)
    if side_error != ok { ret (zero, side_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    // the column lines of v3's list, the first pixel after each column
    let (lines, lines_error) = mem.alloc[widget.Node](a, 33usize)
    if lines_error != ok { ret (zero, control.TooLarge) }
    lines[0usize] = tbl
    // v3 draws a #DCDCDC line under each 18 px row, across the first column too
    var rr = 0usize
    while rr < 20usize {
        let (hl, hl_error) = dg.st_rect(a, 0.0, 36.0 + 18.0 * f32(rr), 925.0, 1.0, 0xDCDCDCu32, 0xDCDCDCu32, 0.0)
        if hl_error != ok { ret (zero, hl_error) }
        lines[7usize + rr] = hl
        rr += 1usize
    }
    var k = 0usize
    while k < 6usize {
        var edge = 175.0f32
        if k == 1usize { edge = 324.0 }
        if k == 2usize { edge = 474.0 }
        if k == 3usize { edge = 623.0 }
        if k == 4usize { edge = 773.0 }
        if k == 5usize { edge = 922.0 }
        // the header's column lines are the lighter #E5E5E5 (white at the last edge), the body's #DCDCDC from row 19
        var head_ink = 0xE5E5E5u32
        if k == 5usize { head_ink = 0xFFFFFFu32 }
        let (head_line, head_error) = dg.st_rect(a, edge, 0.0, 1.0, 19.0, head_ink, head_ink, 0.0)
        if head_error != ok { ret (zero, head_error) }
        lines[27usize + k] = head_line
        let (line, line_error) = dg.st_rect(a, edge, 19.0, 1.0, 347.0, 0xDCDCDCu32, 0xDCDCDCu32, 0.0)
        if line_error != ok { ret (zero, line_error) }
        lines[1usize + k] = line
        k += 1usize
    }
    parts[0usize] = widget.stack(0u64, control.sized_style(925.0, 366.0), lines[0usize..33usize])
    parts[1usize] = widget.stack(0u64, control.sized_style(15.0, 366.0), dg.one(a, side))
    var frame = control.sized_style(941.0, 368.0)
    let grid_row = widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, frame, parts[0usize..2usize])
    let (fl, fl_error) = mem.alloc[widget.Node](a, 5usize)
    if fl_error != ok { ret (zero, control.TooLarge) }
    fl[0usize] = dg.st_place(a, 1.0, 2.0, grid_row)
    let (ft, ft_error) = dg.st_rect(a, 1.0, 1.0, 941.0, 1.0, 0x828790u32, 0x828790u32, 0.0)
    let (fb, fb_error) = dg.st_rect(a, 1.0, 368.0, 941.0, 1.0, 0x828790u32, 0x828790u32, 0.0)
    let (fv, fv_error) = dg.st_rect(a, 1.0, 1.0, 1.0, 368.0, 0x828790u32, 0x828790u32, 0.0)
    let (fr, fr_error) = dg.st_rect(a, 941.0, 1.0, 1.0, 368.0, 0x828790u32, 0x828790u32, 0.0)
    if ft_error != ok || fb_error != ok || fv_error != ok || fr_error != ok { ret (zero, control.TooLarge) }
    fl[1usize] = ft
    fl[2usize] = fb
    fl[3usize] = fv
    fl[4usize] = fr
    ret (widget.stack(0u64, control.sized_style(943.0, 368.0), fl[0usize..5usize]), ok)
}

// ---- small absolute-layout pieces for the controls on the Statistics tabs ----

// Words at (x, y); bold is the faux-bold of the Designer.
// `y` is the top of the 15 high line box: GDI's 13 high Segoe UI text (ascent 11) sits a half leading, 1 px, inside it (the `+ 1.0`)
fn st_words(a: *mem.Arena, grid: *dg.Grid, x: f32, y: f32, text: str, ink: u32, bold: bool) -> (widget.Node, err) {
    let (first, first_error) = dg.flat_text(a, grid, text, gl.rgb(ink))
    if first_error != ok { ret (zero, first_error) }
    if bold {
        let (heavy, heavy_error) = dg.faux_bold(a, grid, text, first)
        if heavy_error != ok { ret (zero, heavy_error) }
        ret (dg.st_place(a, x, y + 1.0, heavy), ok)
    }
    ret (dg.st_place(a, x, y + 1.0, first), ok)
}

// A group box: a 1 px #DCDCDC frame with its caption over the top edge.
fn st_group(a: *mem.Arena, grid: *dg.Grid, x: f32, y: f32, w: f32, h: f32, caption: str) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = style.windows(.Light)
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    var o = control.group_options()
    o.width = w
    var fill = style.defaults()
    fill.height = style.Length { Px: h - 24.0 }
    let (body, body_error) = mem.alloc[widget.Node](a, 1usize)
    if body_error != ok { ret (zero, control.TooLarge) }
    body[0usize] = widget.padded(0u64, 0.0, 0.0, 0.0, 0.0, fill, zero)
    let key = grid.key + dg.MENU_KEY + 1950000u64 + u64(y) * 1000u64 + u64(x)
    let (box, box_error) = control.windows_group_box(a, key, &wt, caption, o, body[0usize..1usize])
    if box_error != ok { ret (zero, box_error) }
    ret (dg.st_place(a, x, y, box), ok)
}

// The library's vertical scroll bar at (x, y) of its parent; `thin` is v3's slim one.
fn st_scroll(a: *mem.Arena, grid: *dg.Grid, x: f32, y: f32, length: f32, view: f32, content: f32, thin: bool) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = style.windows(.Light)
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let key = grid.key + dg.MENU_KEY + 2000000u64 + u64(length)
    control.set_scroll_bar_thin(thin)
    let (bar, bar_error) = control.windows_scroll_bar(a, key, &wt, true, length, view, content, 0.0)
    control.set_scroll_bar_thin(false)
    if bar_error != ok { ret (zero, bar_error) }
    ret (dg.st_place(a, x, y, bar), ok)
}

type StatPick = struct { grid: *dg.Grid, slot: usize, value: u8 }

fn on_stat_pick(ctx: *void) -> err {
    let pick = mem.cast[*StatPick](ctx)
    st(pick.grid).stat_pick[pick.slot] = pick.value
    ret ok
}

// The library's radio button at (x, y); picking it writes `value` into `slot`.
fn st_radio(a: *mem.Arena, grid: *dg.Grid, x: f32, y: f32, slot: usize, value: u8, text: str) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = style.windows(.Light)
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (picks, picks_error) = mem.alloc[StatPick](a, 1usize)
    if picks_error != ok { ret (zero, control.TooLarge) }
    picks[0usize] = StatPick { grid: grid, slot: slot, value: value }
    let (press, press_error) = mem.alloc[widget.Submit](a, 1usize)
    if press_error != ok { ret (zero, control.TooLarge) }
    press[0usize] = widget.Submit { ctx: mem.cast[*void](&picks[0usize]), invoke: on_stat_pick }
    let key = grid.key + dg.MENU_KEY + 1900000u64 + u64(slot) * 4u64 + u64(value)
    let (radio, radio_error) = control.windows_radio_sized(a, key, &wt, text, st(grid).stat_pick[slot] == value, &press[0usize], true, 17.0)
    if radio_error != ok { ret (zero, radio_error) }
    ret (dg.st_place(a, x, y, radio), ok)
}

// A spin box at (x, y): the value in a 21 high edit, two small arrows in a strip at its right.
// The two black triangles of a spin box's buttons: `back` is the lower one, pointing down.
fn stat_spin_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let t = mem.cast[*ArrowInk](ctx)
    let (made, made_error) = geometry.path_builder(t.arena, 4usize, 4usize)
    if made_error != ok { ret made_error }
    var path = made
    var base = area.y + 8.5
    var tip = area.y + 5.0
    if t.back {
        base = area.y + 13.0
        tip = area.y + 16.5
    }
    try geometry.move_to(&path, geometry.Point { x: area.x + 55.0, y: base })
    try geometry.line_to(&path, geometry.Point { x: area.x + 58.5, y: tip })
    try geometry.line_to(&path, geometry.Point { x: area.x + 62.0, y: base })
    try geometry.close_path(&path)
    ret scene.push(b, scene.Command { FillPath: scene.FillPath { path: geometry.finish(&path), brush: paint.Brush { Solid: gl.rgb(0x000000u32) } } })
}

fn stat_spin_arrow(a: *mem.Arena, x: f32, y: f32, back: bool) -> (widget.Node, err) {
    let (inks, inks_error) = mem.alloc[ArrowInk](a, 1usize)
    if inks_error != ok { ret (zero, control.TooLarge) }
    inks[0usize] = ArrowInk { arena: a, back: back }
    var none: []const widget.Node = zero
    let mark = widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&inks[0usize]), measure: control.ring_measure, paint: stat_spin_paint, state: widget.bytes_of[ArrowInk](&inks[0usize]) } }, style: control.sized_style(18.0, 18.0), children: none }
    ret (dg.st_place(a, x, y, mark), ok)
}

fn st_spin_noop(ctx: *void, value: i64) -> err { ret ok }

fn st_spin_text_noop(ctx: *void, value: str) -> err { ret ok }

fn st_spin(a: *mem.Arena, grid: *dg.Grid, x: f32, y: f32, w: f32, text: str) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (buffer, buffer_error) = mem.alloc[u8](a, 24usize)
    if buffer_error != ok { ret (zero, control.TooLarge) }
    var number = 0i64
    if text.len > 0usize { number = i64(text[0usize]) - 48i64 }
    let change = widget.Change[i64] { ctx: mem.cast[*void](grid), invoke: st_spin_noop }
    let typed = widget.Change[str] { ctx: mem.cast[*void](grid), invoke: st_spin_text_noop }
    let (spin, spin_error) = control.windows_spin(a, grid.key + dg.MENU_KEY + 852500u64 + u64(x), &wt, "value", buffer, number, 0i64, 99i64, 1i64, change, typed, w)
    if spin_error != ok { ret (zero, spin_error) }
    ret (dg.st_place(a, x, y, spin), ok)
}

fn on_st_press(ctx: *void) -> err { ret ok }

// A library button at (x, y), 23 high; `picture` under 1000 is v3's picture shown in place of the label, 1001 the default button.
fn st_push(a: *mem.Arena, grid: *dg.Grid, x: f32, y: f32, w: f32, text: str, enabled: bool, picture: usize) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = style.windows(.Light)
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (press, press_error) = mem.alloc[widget.Submit](a, 1usize)
    if press_error != ok { ret (zero, control.TooLarge) }
    press[0usize] = widget.Submit { ctx: mem.cast[*void](grid), invoke: on_st_press }
    var icon: widget.Node = zero
    if picture < 1000usize {
        var px = delphiimg.img(picture)
        let (tile, tile_error) = wintile.tile_node(a, delphiimg.img_w(picture), delphiimg.img_h(picture), px[0usize..delphiimg.img_w(picture) * delphiimg.img_h(picture)])
        if tile_error != ok { ret (zero, tile_error) }
        icon = tile
    }
    var o = control.button_options()
    o.enabled = enabled
    if picture == 1001usize { o.variant = .Default }
    o.width = w
    o.height = 23.0
    let key = grid.key + dg.MENU_KEY + 1500000u64 + u64(y) * 1000u64 + u64(x)
    let (button, button_error) = control.windows_button(a, key, &wt, text, icon, picture < 1000usize, picture >= 1000usize, false, style.Corners { top_left: 0.0, top_right: 0.0, bottom_right: 0.0, bottom_left: 0.0 }, &press[0usize], o)
    if button_error != ok { ret (zero, button_error) }
    ret (dg.st_place(a, x, y, button), ok)
}

// A flat v3 button at (x, y); a grey `ink` is the idle, disabled one.
fn st_button(a: *mem.Arena, grid: *dg.Grid, x: f32, y: f32, w: f32, text: str, ink: u32) -> (widget.Node, err) {
    let (button, button_error) = st_push(a, grid, x, y, w, text, ink != 0xA0A0A0u32, 1000usize)
    ret (button, button_error)
}

// ---- Probability: the card list, Operator and Mode, the turn bars ----

// A list as v3 draws it: the table (inside a 1 px frame), a #DCDCDC line under each of `rows` rows from `first`
// at `pitch`, and a line `col_h` high at each x of `cols`; `w` by `h` with the frame in #828790.
fn st_ruled(a: *mem.Arena, tbl: widget.Node, w: f32, h: f32, rows: usize, first: f32, pitch: f32, cols: []const f32, col_h: f32) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 1usize + rows + cols.len)
    if parts_error != ok { ret (zero, control.TooLarge) }
    parts[0usize] = tbl
    var used = 1usize
    var k = 0usize
    while k < rows {
        let (line, line_error) = dg.st_rect(a, 1.0, first + pitch * f32(k), w - 2.0, 1.0, 0xDCDCDCu32, 0xDCDCDCu32, 0.0)
        if line_error != ok { ret (zero, line_error) }
        parts[used] = line
        used += 1usize
        k += 1usize
    }
    var c = 0usize
    while c < cols.len {
        let (line, line_error) = dg.st_rect(a, cols[c], 1.0, 1.0, col_h, 0xDCDCDCu32, 0xDCDCDCu32, 0.0)
        if line_error != ok { ret (zero, line_error) }
        parts[used] = line
        used += 1usize
        c += 1usize
    }
    let (outer, outer_error) = mem.alloc[widget.Node](a, 5usize)
    if outer_error != ok { ret (zero, control.TooLarge) }
    outer[0usize] = dg.st_place(a, 1.0, 1.0, widget.stack(0u64, control.sized_style(w, h), parts[0usize..used]))
    let (top, top_error) = dg.st_rect(a, 0.0, 0.0, w, 1.0, 0x828790u32, 0x828790u32, 0.0)
    let (bottom, bottom_error) = dg.st_rect(a, 0.0, h - 1.0, w, 1.0, 0x828790u32, 0x828790u32, 0.0)
    let (left, left_error) = dg.st_rect(a, 0.0, 0.0, 1.0, h, 0x828790u32, 0x828790u32, 0.0)
    let (right, right_error) = dg.st_rect(a, w - 1.0, 0.0, 1.0, h, 0x828790u32, 0x828790u32, 0.0)
    if top_error != ok || bottom_error != ok || left_error != ok || right_error != ok { ret (zero, control.TooLarge) }
    outer[1usize] = top
    outer[2usize] = bottom
    outer[3usize] = left
    outer[4usize] = right
    ret (widget.stack(0u64, control.sized_style(w, h), outer[0usize..5usize]), ok)
}

fn stat_prob_table(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let titles: [3]str = [3]str{ "Card Name", "Deck Qty", "Desired Qty" }
    let widths: [3]f32 = [3]f32{ 426.0, 195.0, 195.0 }
    let aligns: [3]u8 = [3]u8{ 0u8, 1u8, 1u8 }
    let cells: [30]str = [30]str{ "Jeweled Amulet", "1", "0", "Fellwar Stone", "1", "0", "Mind Stone", "1", "0", "Dust to Dust", "1", "0", "Chaos Warp", "1", "0", "Swiftfoot Boots", "1", "0", "Chromatic Lantern", "1", "0", "Thought Vessel", "1", "0", "Jet Collector", "1", "0", "Euru, Acorn Scrounger", "1", "0" }
    let no_inks: [0]u32 = zero
    let (tbl, tbl_error) = st_table(a, grid, titles[0usize..3usize], widths[0usize..3usize], aligns[0usize..3usize], cells[0usize..30usize], no_inks[0usize..0usize], 255usize, 255usize, false, "", 814.0, 216.0)
    if tbl_error != ok { ret (zero, tbl_error) }
    let cols: [2]f32 = [2]f32{ 424.0, 619.0 }
    let (ruled, ruled_error) = st_ruled(a, tbl, 816.0, 218.0, 10usize, 37.0, 19.0, cols[0usize..2usize], 216.0)
    ret (dg.st_place(a, 6.0, 8.0, ruled), ruled_error)
}

fn stat_prob_bars(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 36usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    let names: [11]str = [11]str{ "T0", "T1", "T2", "T3", "T4", "T5", "T6", "T7", "T8", "T9", "T3" }
    var t = 0usize
    while t < 11usize {
        var x = 15.0 + 30.0 * f32(t)
        if t == 10usize { x = 330.0 }
        let name = names[t]
        let (bar, bar_error) = dg.st_rect(a, x, 254.0, 25.0, 82.0, 0xE8E8E8u32, 0xA0A0A0u32, 0.0)
        if bar_error != ok { ret (zero, bar_error) }
        parts[n] = bar
        let (pct_text, pct_error) = st_words(a, grid, 0.5, 2.5, "0%", 0x000000u32, false)
        if pct_error != ok { ret (zero, pct_error) }
        let turned = widget.transformed(0u64, widget.VisualTransform { scale: 1.0, rotation: 0.0 - 1.5708, skew: 0.0, offset: geometry.Point { x: 0.0, y: 0.0 } }, control.sized_style(20.0, 20.0), dg.one(a, pct_text))
        parts[n + 1usize] = dg.st_place(a, x + 1.0, 258.5, turned)
        let (label, label_error) = st_words(a, grid, x + 1.0, 339.0, name, 0x000000u32, true)
        if label_error != ok { ret (zero, label_error) }
        parts[n + 2usize] = label
        n += 3usize
        t += 1usize
    }
    ret (widget.stack(0u64, style.defaults(), parts[0usize..n]), ok)
}

fn stat_probability(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 16usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (tbl, tbl_error) = stat_prob_table(a, grid)
    if tbl_error != ok { ret (zero, tbl_error) }
    parts[0usize] = tbl
    let (op, op_error) = st_group(a, grid, 827.0, 7.0, 109.0, 73.0, "Operator:")
    if op_error != ok { ret (zero, op_error) }
    parts[1usize] = op
    let (and_radio, and_error) = st_radio(a, grid, 836.0, 28.0, 0usize, 0u8, "And")
    if and_error != ok { ret (zero, and_error) }
    parts[2usize] = and_radio
    let (or_radio, or_error) = st_radio(a, grid, 836.0, 55.0, 0usize, 1u8, "Or")
    if or_error != ok { ret (zero, or_error) }
    parts[3usize] = or_radio
    let (mode, mode_error) = st_group(a, grid, 827.0, 88.0, 109.0, 73.0, "Mode:")
    if mode_error != ok { ret (zero, mode_error) }
    parts[4usize] = mode
    let (least, least_error) = st_radio(a, grid, 836.0, 109.0, 1usize, 0u8, "At Least")
    if least_error != ok { ret (zero, least_error) }
    parts[5usize] = least
    let (exactly, exactly_error) = st_radio(a, grid, 836.0, 136.0, 1usize, 1u8, "Exactly")
    if exactly_error != ok { ret (zero, exactly_error) }
    parts[6usize] = exactly
    let (combo, combo_error) = st_group(a, grid, 6.0, 234.0, 930.0, 127.0, "Probability of drawing current combo:")
    if combo_error != ok { ret (zero, combo_error) }
    parts[7usize] = combo
    let (bars, bars_error) = stat_prob_bars(a, grid)
    if bars_error != ok { ret (zero, bars_error) }
    parts[8usize] = bars
    let (rule, rule_error) = dg.st_rect(a, 320.0, 248.0, 1.0, 105.0, 0xA0A0A0u32, 0xA0A0A0u32, 0.0)
    if rule_error != ok { ret (zero, rule_error) }
    parts[9usize] = rule
    let (turn, turn_error) = st_words(a, grid, 363.0, 252.0, "Turn", 0x000000u32, false)
    if turn_error != ok { ret (zero, turn_error) }
    parts[10usize] = turn
    let (spin, spin_error) = st_spin(a, grid, 363.0, 274.0, 43.0, "3")
    if spin_error != ok { ret (zero, spin_error) }
    parts[11usize] = spin
    let (describe, describe_error) = st_button(a, grid, 849.0, 252.0, 75.0, "Describe", 0xA0A0A0u32)
    if describe_error != ok { ret (zero, describe_error) }
    parts[12usize] = describe
    let (clear, clear_error) = st_button(a, grid, 849.0, 284.0, 75.0, "Clear", 0x000000u32)
    if clear_error != ok { ret (zero, clear_error) }
    parts[13usize] = clear
    let shifted = dg.st_place(a, 1.0, 1.0, widget.stack(0u64, control.sized_style(941.0, 368.0), parts[0usize..14usize]))
    ret (widget.stack(0u64, control.sized_style(941.0, 368.0), dg.one(a, shifted)), ok)
}

// ---- Mana Slots: the card list and the needed-slots panel ----

fn stat_slots_table(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let titles: [4]str = [4]str{ "Card", "Qty", "Cost", "Importance" }
    let widths: [4]f32 = [4]f32{ 305.0, 139.0, 139.0, 176.0 }
    let aligns: [4]u8 = [4]u8{ 0u8, 1u8, 1u8, 0u8 }
    let cells: [40]str = [40]str{ "Chaos Warp", "1", "RCC", "        Average", "Chromatic Lantern", "1", "CCC", "        Average", "Dust to Dust", "1", "WWC", "        Average", "Euru, Acorn Scrounger", "1", "BGCC", "        Average", "Fellwar Stone", "1", "CC", "        Average", "Jet Collector", "1", "GC", "        Average", "Jeweled Amulet", "1", "", "        Average", "Mind Stone", "1", "CC", "        Average", "Swiftfoot Boots", "1", "CC", "        Average", "Thought Vessel", "1", "CC", "        Average" }
    let inks: [10]u32 = [10]u32{ 0xFF2020u32, 0x808080u32, 0x606060u32, 0xFF6A2Au32, 0x808080u32, 0x1E9A1Eu32, 0x808080u32, 0x808080u32, 0x808080u32, 0x808080u32 }
    let (tbl, tbl_error) = st_table(a, grid, titles[0usize..4usize], widths[0usize..4usize], aligns[0usize..4usize], cells[0usize..40usize], inks[0usize..10usize], 0usize, 255usize, false, "", 757.0, 346.0)
    if tbl_error != ok { ret (zero, tbl_error) }
    let cols: [3]f32 = [3]f32{ 304.0, 443.0, 582.0 }
    let (ruled, ruled_error) = st_ruled(a, tbl, 759.0, 348.0, 10usize, 37.0, 19.0, cols[0usize..3usize], 209.0)
    ret (dg.st_place(a, 6.0, 8.0, ruled), ruled_error)
}

// One line of the needed-slots panel: a coloured disc and "4.00 (17.73%)".
fn stat_slot_line(a: *mem.Arena, grid: *dg.Grid, y: f32, kind: usize, text: str, ink: u32) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (ball, ball_error) = stat_picture(a, 786.0, y, kind)
    if ball_error != ok { ret (zero, ball_error) }
    parts[0usize] = ball
    let (words, words_error) = st_words(a, grid, 810.0, y + 1.0, text, ink, false)
    if words_error != ok { ret (zero, words_error) }
    parts[1usize] = words
    ret (widget.stack(0u64, style.defaults(), parts[0usize..2usize]), ok)
}

fn stat_mana_slots(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 20usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (tbl, tbl_error) = stat_slots_table(a, grid)
    if tbl_error != ok { ret (zero, tbl_error) }
    parts[0usize] = tbl
    let (panel, panel_error) = st_group(a, grid, 777.0, 6.0, 156.0, 197.0, "Needed Mana Slots:")
    if panel_error != ok { ret (zero, panel_error) }
    parts[1usize] = panel
    let texts: [6]str = [6]str{ "4.00 (17.73%)", "0.00 (0.00%)", "3.00 (13.30%)", "3.00 (13.30%)", "4.24 (18.81%)", "8.32 (36.86%)" }
    var i = 0usize
    while i < 6usize {
        var ink: u32 = 0x000000u32
        if i == 1usize { ink = 0xA0A0A0u32 }
        let (line, line_error) = stat_slot_line(a, grid, 27.0 + 24.0 * f32(i), i, texts[i], ink)
        if line_error != ok { ret (zero, line_error) }
        parts[2usize + i] = line
        i += 1usize
    }
    let (total, total_error) = st_words(a, grid, 812.0, 182.0, "Total slots: 22.56", 0x000000u32, true)
    if total_error != ok { ret (zero, total_error) }
    parts[8usize] = total
    let (help, help_error) = st_button(a, grid, 780.0, 209.0, 75.0, "Help", 0x000000u32)
    if help_error != ok { ret (zero, help_error) }
    parts[9usize] = help
    var row = 0usize
    while row < 10usize {
        let (heart, heart_error) = stat_picture(a, 593.0, 29.0 + 19.0 * f32(row), 11usize)
        if heart_error != ok { ret (zero, heart_error) }
        parts[10usize + row] = heart
        row += 1usize
    }
    let shifted = dg.st_place(a, 1.0, 1.0, widget.stack(0u64, control.sized_style(941.0, 368.0), parts[0usize..20usize]))
    ret (widget.stack(0u64, control.sized_style(941.0, 368.0), dg.one(a, shifted)), ok)
}

// ---- Start Hand: the deck, the hand, the cards in play and the discard pile ----

fn stat_hand_deck(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let titles: [2]str = [2]str{ "No", "Card" }
    let widths: [2]f32 = [2]f32{ 28.0, 168.0 }
    let aligns: [2]u8 = [2]u8{ 1u8, 4u8 }
    let cells: [6]str = [6]str{ "1", "Swiftfoot Boots (2)", "2", "Jet Collector (2)", "3", "Mind Stone (2)" }
    let inks: [3]u32 = [3]u32{ 0x808080u32, 0x1E9A1Eu32, 0x808080u32 }
    let row_was = grid.look.row_height
    grid.look.row_height = 18.0f32
    let (tbl, tbl_error) = st_table(a, grid, titles[0usize..2usize], widths[0usize..2usize], aligns[0usize..2usize], cells[0usize..6usize], inks[0usize..3usize], 255usize, 255usize, false, "", 196.0, 321.0)
    grid.look.row_height = row_was
    if tbl_error != ok { ret (zero, tbl_error) }
    let cols: [1]f32 = [1]f32{ 29.0 }
    let (ruled, ruled_error) = st_ruled(a, tbl, 198.0, 323.0, 3usize, 36.0, 18.0, cols[0usize..1usize], 76.0)
    ret (dg.st_place(a, 3.0, 77.0, ruled), ruled_error)
}

fn stat_hand_hand(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let titles: [2]str = [2]str{ "No", "Card (CMC)" }
    let widths: [2]f32 = [2]f32{ 39.0, 408.0 }
    let aligns: [2]u8 = [2]u8{ 1u8, 4u8 }
    let cells: [14]str = [14]str{ "1", "Thought Vessel (2)", "2", "Chromatic Lantern (3)", "3", "Euru, Acorn Scrounger (4)", "4", "Chaos Warp (3)", "5", "Dust to Dust (3)", "6", "Fellwar Stone (2)", "7", "Jeweled Amulet (0)" }
    let inks: [7]u32 = [7]u32{ 0x808080u32, 0x808080u32, 0xFF6A2Au32, 0xFF2020u32, 0x606060u32, 0x808080u32, 0x808080u32 }
    let row_was = grid.look.row_height
    grid.look.row_height = 18.0f32
    let (tbl, tbl_error) = st_table(a, grid, titles[0usize..2usize], widths[0usize..2usize], aligns[0usize..2usize], cells[0usize..14usize], inks[0usize..7usize], 255usize, 255usize, false, "", 447.0, 321.0)
    grid.look.row_height = row_was
    if tbl_error != ok { ret (zero, tbl_error) }
    let cols: [1]f32 = [1]f32{ 40.0 }
    let (ruled, ruled_error) = st_ruled(a, tbl, 449.0, 323.0, 7usize, 36.0, 18.0, cols[0usize..1usize], 152.0)
    ret (dg.st_place(a, 244.0, 77.0, ruled), ruled_error)
}

fn stat_hand_pile(a: *mem.Arena, grid: *dg.Grid, y: f32, h: f32) -> (widget.Node, err) {
    let titles: [2]str = [2]str{ "No", "Card" }
    let widths: [2]f32 = [2]f32{ 28.0, 168.0 }
    let aligns: [2]u8 = [2]u8{ 1u8, 4u8 }
    let none: [0]str = zero
    let no_inks: [0]u32 = zero
    let row_was = grid.look.row_height
    grid.look.row_height = 18.0f32
    let (tbl, tbl_error) = st_table(a, grid, titles[0usize..2usize], widths[0usize..2usize], aligns[0usize..2usize], none[0usize..0usize], no_inks[0usize..0usize], 255usize, 255usize, false, "<No cards were found in the deck>", 196.0, h - 2.0)
    grid.look.row_height = row_was
    if tbl_error != ok { ret (zero, tbl_error) }
    let cols: [1]f32 = [1]f32{ 24.0 }
    let (ruled, ruled_error) = st_ruled(a, tbl, 198.0, h, 0usize, 36.0, 18.0, cols[0usize..1usize], 18.0)
    ret (dg.st_place(a, 736.0, y, ruled), ruled_error)
}

// What a spin box's triangle painter needs: the arena for its path, and whether it is the lower (back) one.
type ArrowInk = struct { arena: *mem.Arena, back: bool }

// A picture of v3 (mtg.delphiimg) at `x`, `y` of its parent.
fn stat_picture(a: *mem.Arena, x: f32, y: f32, id: usize) -> (widget.Node, err) {
    var px = delphiimg.img(id)
    let (tile, tile_error) = wintile.tile_node(a, delphiimg.img_w(id), delphiimg.img_h(id), px[0usize..delphiimg.img_w(id) * delphiimg.img_h(id)])
    if tile_error != ok { ret (zero, tile_error) }
    ret (dg.st_place(a, x, y, tile), ok)
}

fn stat_hand_arrows(a: *mem.Arena, grid: *dg.Grid, x: f32, y: f32) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 2usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (forward, forward_error) = st_push(a, grid, x, y, 31.0, "Forward", false, 8usize)
    if forward_error != ok { ret (zero, forward_error) }
    parts[0usize] = forward
    let (back, back_error) = st_push(a, grid, x, y + 29.0, 31.0, "Back", false, 9usize)
    if back_error != ok { ret (zero, back_error) }
    parts[1usize] = back
    ret (widget.stack(0u64, style.defaults(), parts[0usize..2usize]), ok)
}

fn stat_hand_top(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 8usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (size, size_error) = st_words(a, grid, 167.0, 3.0, "Hand Size", 0x000000u32, false)
    if size_error != ok { ret (zero, size_error) }
    parts[0usize] = size
    let (spin, spin_error) = st_spin(a, grid, 167.0, 26.0, 69.0, "7")
    if spin_error != ok { ret (zero, spin_error) }
    parts[1usize] = spin
    let names: [5]str = [5]str{ "&New Hand", "&Mulligan", "Draw &Card", "Draw &All", "&Setup..." }
    let lefts: [5]f32 = [5]f32{ 242.0, 323.0, 404.0, 485.0, 857.0 }
    var i = 0usize
    while i < 5usize {
        var kind = 1000usize
        if i == 0usize { kind = 1001usize }
        let (button, button_error) = st_push(a, grid, lefts[i], 25.0, 75.0, names[i], true, kind)
        if button_error != ok { ret (zero, button_error) }
        parts[2usize + i] = button
        i += 1usize
    }
    ret (widget.stack(0u64, style.defaults(), parts[0usize..7usize]), ok)
}

fn stat_hand_labels(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let names: [4]str = [4]str{ "Cards in Deck", "Cards in Hand", "Cards in Play", "Cards in Discard Pile" }
    let xs: [4]f32 = [4]f32{ 3.0, 240.0, 736.0, 736.0 }
    let ys: [4]f32 = [4]f32{ 54.0, 54.0, 54.0, 287.0 }
    var i = 0usize
    while i < 4usize {
        let (words, words_error) = st_words(a, grid, xs[i], ys[i], names[i], 0x000000u32, false)
        if words_error != ok { ret (zero, words_error) }
        parts[i] = words
        i += 1usize
    }
    ret (widget.stack(0u64, style.defaults(), parts[0usize..4usize]), ok)
}

fn stat_start_hand(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 10usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    let (top, top_error) = stat_hand_top(a, grid)
    if top_error != ok { ret (zero, top_error) }
    parts[0usize] = top
    let (labels, labels_error) = stat_hand_labels(a, grid)
    if labels_error != ok { ret (zero, labels_error) }
    parts[1usize] = labels
    let (deck, deck_error) = stat_hand_deck(a, grid)
    if deck_error != ok { ret (zero, deck_error) }
    parts[2usize] = deck
    let (hand, hand_error) = stat_hand_hand(a, grid)
    if hand_error != ok { ret (zero, hand_error) }
    parts[3usize] = hand
    let (play, play_error) = stat_hand_pile(a, grid, 77.0, 204.0)
    if play_error != ok { ret (zero, play_error) }
    parts[4usize] = play
    let (discard, discard_error) = stat_hand_pile(a, grid, 310.0, 90.0)
    if discard_error != ok { ret (zero, discard_error) }
    parts[5usize] = discard
    let (left_arrows, left_error) = stat_hand_arrows(a, grid, 207.0, 202.0)
    if left_error != ok { ret (zero, left_error) }
    parts[6usize] = left_arrows
    let (play_arrows, play_arrows_error) = stat_hand_arrows(a, grid, 699.0, 149.0)
    if play_arrows_error != ok { ret (zero, play_arrows_error) }
    parts[7usize] = play_arrows
    let (discard_arrows, discard_arrows_error) = stat_hand_arrows(a, grid, 699.0, 333.0)
    if discard_arrows_error != ok { ret (zero, discard_arrows_error) }
    parts[8usize] = discard_arrows
    let shifted = dg.st_place(a, 1.0, 1.0, widget.stack(0u64, control.sized_style(941.0, 406.0), parts[0usize..9usize]))
    ret (widget.stack(0u64, control.sized_style(941.0, 406.0), dg.one(a, shifted)), ok)
}

// The tab's content: the grid tabs are built; the chart tabs say so.
type StatChart = struct { arena: *mem.Arena, kind: u8, n: usize, vals: [66]f32, cx: f32, right: f32, unit: f32, bar_w: f32, series: usize, step: f32 }

fn stat_palette(i: usize) -> u32 {
    if i == 0usize { ret 0x60B5CCu32 }
    if i == 1usize { ret 0xE66C7Du32 }
    if i == 2usize { ret 0x6BB76Du32 }
    if i == 3usize { ret 0xF0AD00u32 }
    if i == 4usize { ret 0xE88651u32 }
    ret 0xC84040u32
}

fn sc_rect(b: *scene.Builder, x: f32, y: f32, w: f32, h: f32, color: u32) -> err {
    ret scene.push(b, scene.Command { FillRect: scene.FillRect { rect: geometry.rect(x, y, w, h), brush: paint.Brush { Solid: gl.rgb(color) } } })
}

fn sc_slice(a: *mem.Arena, b: *scene.Builder, cx: f32, cy: f32, r: f32, from: f64, span: f64, color: u32) -> err {
    let steps = usize(span / 0.03f64) + 2usize
    let (made, made_error) = geometry.path_builder(a, steps + 3usize, steps + 3usize)
    if made_error != ok { ret made_error }
    var path = made
    try geometry.move_to(&path, geometry.Point { x: cx, y: cy })
    var k = 0usize
    while k <= steps {
        let t = from + span * f64(k) / f64(steps)
        try geometry.line_to(&path, geometry.Point { x: cx + r * f32(math.sin64(t)), y: cy - r * f32(math.cos64(t)) })
        k += 1usize
    }
    try geometry.close_path(&path)
    ret scene.push(b, scene.Command { FillPath: scene.FillPath { path: geometry.finish(&path), brush: paint.Brush { Solid: gl.rgb(color) } } })
}

// v3's chart area: a 1 px frame; a pie of 141.5 px radius with the first legend entry last clockwise from the top,
// or bars over a 1 px grid every half unit in 11 slots (turns 0 to 10).
fn stat_chart_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let c = mem.cast[*StatChart](ctx)
    try sc_rect(b, area.x, area.y, 941.0, 1.0, 0x828790u32)
    try sc_rect(b, area.x, area.y + 367.0, 941.0, 1.0, 0x828790u32)
    try sc_rect(b, area.x, area.y, 1.0, 368.0, 0x828790u32)
    try sc_rect(b, area.x + 940.0, area.y, 1.0, 368.0, 0x828790u32)
    if c.kind == 0u8 {
        var total = 0.0f64
        var i = 0usize
        while i < c.n {
            total += f64(c.vals[i])
            i += 1usize
        }
        var angle = 0.0f64
        i = c.n
        while i > 0usize {
            i -= 1usize
            let span = 6.283185307179586f64 * f64(c.vals[i]) / total
            try sc_slice(c.arena, b, area.x + c.cx, area.y + 159.5, 141.5, angle, span, stat_palette(i))
            angle += span
        }
        ret ok
    }
    let left = area.x + 41.0
    let base = area.y + 331.0
    let top = area.y + 10.0
    try sc_rect(b, left, top, c.right - 41.0 + 1.0, 1.0, 0xC8C8C8u32)
    try sc_rect(b, left, base + 1.0, c.right - 41.0 + 1.0, 1.0, 0xC8C8C8u32)
    try sc_rect(b, left + c.right - 41.0, top, 1.0, 323.0, 0xC8C8C8u32)
    var k = 1usize
    while base - c.unit * c.step * f32(k) > top {
        try sc_rect(b, left, base - c.unit * c.step * f32(k), c.right - 41.0, 1.0, 0xC8C8C8u32)
        k += 1usize
    }
    try sc_rect(b, left, top, 1.0, 323.0, 0xC8C8C8u32)
    // v3's value axis: a 5 px tick on each gridline and two 3 px ones between (a third of a step apart), on whole pixels
    let third = c.unit * c.step / 3.0
    var mark = 1usize
    while base - third * f32(mark) >= top {
        let at = f32(i32(base - third * f32(mark) + 0.5))
        if mark % 3usize == 0usize { try sc_rect(b, left - 5.0, at, 5.0, 1.0, 0xC8C8C8u32) } else { try sc_rect(b, left - 2.0, at, 3.0, 1.0, 0xC8C8C8u32) }
        mark += 1usize
    }
    let slot = (c.right - 41.0) / 11.0
    var tick = 0usize
    while tick < 11usize {
        try sc_rect(b, f32(i32(left + 1.0 + slot * (f32(tick) + 0.5))), base + 2.0, 1.0, 5.0, 0xC8C8C8u32)
        tick += 1usize
    }
    var cat = 0usize
    while cat < 11usize {
        let x0 = left + 1.0 + slot * f32(cat)
        var rise = 0.0f32
        var s = 0usize
        while s < c.series {
            let v = c.vals[s * 11usize + cat]
            if v > 0.0 {
                if c.kind == 3u8 { try sc_rect(b, x0 + (slot - 2.0 * c.bar_w - 1.0) * 0.5 + (c.bar_w + 1.0) * f32(s), base - v * c.unit, c.bar_w, v * c.unit, stat_palette(s)) } else {
                    try sc_rect(b, x0 + (slot - c.bar_w) * 0.5, base - rise - v * c.unit, c.bar_w, v * c.unit, stat_palette(s))
                }
            }
            if c.kind == 2u8 { rise += v * c.unit }
            s += 1usize
        }
        cat += 1usize
    }
    if c.kind == 1u8 {
        let (made, made_error) = geometry.path_builder(c.arena, 12usize, 12usize)
        if made_error != ok { ret made_error }
        var path = made
        var last = 0usize
        cat = 0usize
        while cat < 11usize {
            if c.vals[cat] > 0.0 { last = cat + 1usize }
            cat += 1usize
        }
        cat = 0usize
        while cat <= last && cat < 11usize {
            let p = geometry.Point { x: left + 1.0 + slot * (f32(cat) + 0.5), y: base - c.vals[cat] * c.unit }
            if cat == 0usize { try geometry.move_to(&path, p) } else { try geometry.line_to(&path, p) }
            cat += 1usize
        }
        try scene.push(b, scene.Command { StrokePath: scene.StrokePath { path: geometry.finish(&path), brush: paint.Brush { Solid: gl.rgb(0xE66C7Du32) }, stroke: paint.Stroke { width: 1.0, cap: .Round, join: .Round, miter_limit: 4.0 } } })
    }
    ret ok
}

// The deck's numbers for the chart tabs: pie slices in legend order, the mana curve, the mana
// produced per colour (Red, White, Blue, Black, Green, Colorless) and the power and toughness
// counts, each by turn 0 to 10. A host fills it with `set_deck_stats`; without one the captured sample shows.
type PieStat = struct { n: usize, names: [8]str, counts: [8]f32 }

type DeckStats = struct { set: bool, total: u32, pies: [3]PieStat, curve: [11]f32, product: [66]f32, power: [11]f32, toughness: [11]f32, editions: usize, edition_names: [19]str, edition_codes: [19]str, edition_inks: [19]u32, edition_counts: [19]u32 }

fn set_deck_stats(grid: *dg.Grid, stats: DeckStats) {
    st(grid).deck_stats = stats
    st(grid).deck_stats.set = true
}

fn stat_sample() -> DeckStats {
    var s: DeckStats = zero
    s.total = 10u32
    s.editions = 8usize
    s.edition_names[0usize] = "Commander 2015"
    s.edition_names[1usize] = "Return to Ravnica"
    s.edition_names[2usize] = "Magic 2012"
    s.edition_names[3usize] = "Commander 2011"
    s.edition_names[4usize] = "Weatherlight"
    s.edition_names[5usize] = "Ice Age"
    s.edition_names[6usize] = "Mystery Booster Commander Edition"
    s.edition_names[7usize] = "The Dark"
    s.edition_codes[0usize] = "C15"
    s.edition_codes[1usize] = "RTR"
    s.edition_codes[2usize] = "M12"
    s.edition_codes[3usize] = "CMD"
    s.edition_codes[4usize] = "WTH"
    s.edition_codes[5usize] = "ICE"
    s.edition_codes[6usize] = "MBC"
    s.edition_codes[7usize] = "DRK"
    s.edition_inks[0usize] = edition_ink(10i64)
    s.edition_inks[1usize] = edition_ink(1i64)
    s.edition_inks[2usize] = edition_ink(2i64)
    s.edition_inks[3usize] = edition_ink(10i64)
    s.edition_inks[4usize] = edition_ink(1i64)
    s.edition_inks[5usize] = edition_ink(1i64)
    s.edition_inks[6usize] = edition_ink(4i64)
    s.edition_inks[7usize] = edition_ink(1i64)
    s.edition_counts[0usize] = 1u32
    s.edition_counts[1usize] = 1u32
    s.edition_counts[2usize] = 1u32
    s.edition_counts[3usize] = 1u32
    s.edition_counts[4usize] = 1u32
    s.edition_counts[5usize] = 1u32
    s.edition_counts[6usize] = 2u32
    s.edition_counts[7usize] = 2u32
    s.pies[0usize].n = 5usize
    s.pies[0usize].names[0usize] = "Green"
    s.pies[0usize].names[1usize] = "Multicolor"
    s.pies[0usize].names[2usize] = "Colorless"
    s.pies[0usize].names[3usize] = "Red"
    s.pies[0usize].names[4usize] = "White"
    s.pies[0usize].counts[0usize] = 1.0
    s.pies[0usize].counts[1usize] = 1.0
    s.pies[0usize].counts[2usize] = 6.0
    s.pies[0usize].counts[3usize] = 1.0
    s.pies[0usize].counts[4usize] = 1.0
    s.pies[1usize].n = 3usize
    s.pies[1usize].names[0usize] = "Common"
    s.pies[1usize].names[1usize] = "Rare"
    s.pies[1usize].names[2usize] = "Uncommon"
    s.pies[1usize].counts[0usize] = 3.0
    s.pies[1usize].counts[1usize] = 2.0
    s.pies[1usize].counts[2usize] = 5.0
    s.pies[2usize].n = 2usize
    s.pies[2usize].names[0usize] = "Creature"
    s.pies[2usize].names[1usize] = "Spell"
    s.pies[2usize].counts[0usize] = 2.0
    s.pies[2usize].counts[1usize] = 8.0
    s.curve[0usize] = 1.0
    s.curve[2usize] = 5.0
    s.curve[3usize] = 3.0
    s.curve[4usize] = 1.0
    var k = 0usize
    while k < 5usize {
        s.product[k * 11usize] = 1.0
        s.product[k * 11usize + 2usize] = 1.0
        s.product[k * 11usize + 3usize] = 1.0
        k += 1usize
    }
    s.power[2usize] = 2.0
    s.power[4usize] = 3.0
    s.toughness[2usize] = 2.0
    s.toughness[4usize] = 3.0
    ret s
}

// The columns of a deck table the counting reads, each as column index + 1 (0: the table has none).
// `qty` weights a row (one card a row when absent); `color` holds the letters W U B R G; `kind` the type line;
// `cmc` and `power`/`toughness` are numbers or text of numbers (`*` and the like are skipped).
// Where the six production columns (White, Blue, Black, Red, Green, Colorless) stack in the Mana Product chart: v3 adds the
// series Red, White, Blue, Black, Green, Colorless.
fn product_series(k: usize) -> usize {
    if k == 0usize { ret 1usize }
    if k == 1usize { ret 2usize }
    if k == 2usize { ret 3usize }
    if k == 3usize { ret 0usize }
    ret k
}

// The ink v3 gives an edition's row by its block (`SetBlockColor`, custom_draw.pas): the normal sets follow the release
// pattern, special blocks take other colours; a block it does not name keeps the table's black.
fn edition_ink(block: i64) -> u32 {
    if block == 1i64 { ret 0xFF0000u32 }
    if block == 3i64 || block == 7i64 { ret 0x9400D3u32 }
    if block == 4i64 || block == 14i64 { ret 0xFF1493u32 }
    if block == 5i64 { ret 0x4682B4u32 }
    if block == 6i64 { ret 0xB22222u32 }
    if block == 8i64 { ret 0xFF7F50u32 }
    if block == 9i64 { ret 0xCD853Fu32 }
    if block == 10i64 { ret 0x0000FFu32 }
    if block == 11i64 { ret 0x9932CCu32 }
    if block == 12i64 { ret 0xA52A2Au32 }
    if block == 13i64 { ret 0xFF6347u32 }
    if block == 15i64 { ret 0xE9967Au32 }
    if block == 16i64 { ret 0x2E8B57u32 }
    if block == 17i64 { ret 0xD2691Eu32 }
    if block == 18i64 { ret 0xDC143Cu32 }
    if block == 19i64 { ret 0xFF8C00u32 }
    if block == 20i64 { ret 0x008000u32 }
    if block == 21i64 { ret 0xDEB887u32 }
    if block == 22i64 { ret 0x8A2BE2u32 }
    if block == 23i64 { ret 0x556B2Fu32 }
    if block == 100i64 { ret 0xFF4500u32 }
    ret 0x000000u32
}

type StatColumns = struct { qty: usize, color: usize, rarity: usize, kind: usize, cmc: usize, power: usize, toughness: usize, edition: usize, code: usize, block: usize, produce: usize }

fn stat_cell(t: *const table.Table, col: usize, row: usize) -> str {
    if col == 0usize || col > table.column_count(t) { ret "" }
    let v = table.get_value(t, col - 1usize, row)
    if v.null { ret "" }
    if v.kind == table.Kind.Str || v.kind == table.Kind.Dict { ret v.s }
    ret ""
}

// A number cell: the value and whether the cell holds one.
fn stat_number(t: *const table.Table, col: usize, row: usize) -> (i64, bool) {
    if col == 0usize || col > table.column_count(t) { ret (0i64, false) }
    let v = table.get_value(t, col - 1usize, row)
    if v.null { ret (0i64, false) }
    if v.kind == table.Kind.I32 || v.kind == table.Kind.I64 { ret (v.i, true) }
    if v.kind == table.Kind.Str || v.kind == table.Kind.Dict {
        let (n, parse_error) = str.parse_i64(v.s)
        if parse_error == ok { ret (n, true) }
    }
    ret (0i64, false)
}

fn stat_slice(p: *PieStat, name: str, weight: f32) {
    var i = 0usize
    while i < p.n {
        if str.eq(p.names[i], name) {
            p.counts[i] += weight
            ret
        }
        i += 1usize
    }
    if p.n < 8usize {
        p.names[p.n] = name
        p.counts[p.n] = weight
        p.n += 1usize
    }
}

fn stat_color_name(text: str) -> str {
    var found = 0usize
    var name = "Colorless"
    var seen: [5]bool = zero
    var i = 0usize
    while i < text.len {
        var which = 9usize
        let ch = text[i]
        if ch == 87u8 || ch == 119u8 { which = 0usize }
        if ch == 85u8 || ch == 117u8 { which = 1usize }
        if ch == 66u8 || ch == 98u8 { which = 2usize }
        if ch == 82u8 || ch == 114u8 { which = 3usize }
        if ch == 71u8 || ch == 103u8 { which = 4usize }
        if which < 5usize && !seen[which] {
            seen[which] = true
            found += 1usize
            if which == 0usize { name = "White" }
            if which == 1usize { name = "Blue" }
            if which == 2usize { name = "Black" }
            if which == 3usize { name = "Red" }
            if which == 4usize { name = "Green" }
        }
        i += 1usize
    }
    if found > 1usize { ret "Multicolor" }
    ret name
}

// Counts a deck table into what the chart and Editions tabs draw. Pie slices come in order of first
// appearance and borrow their names from the table; the mana-produced chart reads card rules, which a
// host counts itself.
fn count_deck_stats(t: *const table.Table, c: StatColumns) -> DeckStats {
    var s: DeckStats = zero
    var row = 0usize
    while row < table.row_count(t) {
        var weight = 1.0f32
        let (q, has_q) = stat_number(t, c.qty, row)
        if has_q {
            if q <= 0i64 {
                row += 1usize
                continue
            }
            weight = f32(q)
        }
        s.total += u32(weight)
        stat_slice(&s.pies[0usize], stat_color_name(stat_cell(t, c.color, row)), weight)
        stat_slice(&s.pies[1usize], stat_cell(t, c.rarity, row), weight)
        var type_name = "Spell"
        if str.contains(stat_cell(t, c.kind, row), "Creature") { type_name = "Creature" }
        stat_slice(&s.pies[2usize], type_name, weight)
        var turn = 0usize
        let (cmc, has_cmc) = stat_number(t, c.cmc, row)
        if has_cmc && cmc > 0i64 { turn = usize(cmc) }
        if turn > 10usize { turn = 10usize }
        s.curve[turn] += weight
        let (power, has_power) = stat_number(t, c.power, row)
        if has_power && power > 0i64 { s.power[turn] += f32(power) * weight }
        let (tough, has_tough) = stat_number(t, c.toughness, row)
        if has_tough && tough > 0i64 { s.toughness[turn] += f32(tough) * weight }
        var k = 0usize
        while k < 6usize && c.produce != 0usize {
            let (made, has_made) = stat_number(t, c.produce + k, row)
            if has_made && made > 0i64 { s.product[product_series(k) * 11usize + turn] += f32(made) * weight }
            k += 1usize
        }
        let edition = stat_cell(t, c.edition, row)
        if edition.len > 0usize {
            var e = 0usize
            while e < s.editions && !str.eq(s.edition_names[e], edition) { e += 1usize }
            if e == s.editions && e < 19usize {
                s.edition_names[e] = edition
                s.edition_codes[e] = stat_cell(t, c.code, row)
                let (block, has_block) = stat_number(t, c.block, row)
                if has_block { s.edition_inks[e] = edition_ink(block) }
                s.editions += 1usize
            }
            if e < s.editions { s.edition_counts[e] += u32(weight) }
        }
        row += 1usize
    }
    ret s
}

fn stat_legend_name(s: *const DeckStats, tab: u8, i: usize) -> str {
    if tab <= 2u8 { ret s.pies[usize(tab)].names[i] }
    if tab == 4u8 {
        if i == 0usize { ret "Cards" }
        ret "Curve"
    }
    if tab == 5u8 {
        if i == 0usize { ret "Red" }
        if i == 1usize { ret "White" }
        if i == 2usize { ret "Blue" }
        if i == 3usize { ret "Black" }
        if i == 4usize { ret "Green" }
        ret "Colorless"
    }
    if i == 0usize { ret "Power" }
    ret "Toughness"
}

fn stat_legend_count(s: *const DeckStats, tab: u8) -> usize {
    if tab <= 2u8 { ret s.pies[usize(tab)].n }
    if tab == 5u8 { ret 6usize }
    ret 2usize
}

fn stat_legend_left(tab: u8) -> f32 {
    if tab == 0u8 { ret 817.0 }
    if tab == 1u8 { ret 811.0 }
    if tab == 2u8 { ret 826.0 }
    if tab == 4u8 { ret 841.0 }
    if tab == 5u8 { ret 823.0 }
    ret 814.0
}

// The legend's left edge follows its widest name: 58.5 px of box, swatch and padding plus the letters
// (narrow ones 3.5 px, m and w 10, the rest 6.2), fitted to the three captured pie legends.
fn stat_legend_edge(s: *const DeckStats, tab: u8) -> f32 {
    if tab > 2u8 { ret stat_legend_left(tab) }
    var widest = 0.0f32
    var i = 0usize
    while i < s.pies[usize(tab)].n {
        let name = s.pies[usize(tab)].names[i]
        var w = 0.0f32
        var k = 0usize
        while k < name.len {
            let ch = name[k]
            if ch == 105u8 || ch == 108u8 || ch == 106u8 || ch == 116u8 || ch == 102u8 || ch == 114u8 || ch == 73u8 {
                w += 3.5
            } else if ch == 109u8 || ch == 119u8 || ch == 77u8 || ch == 87u8 {
                w += 10.0
            } else {
                w += 6.2
            }
            k += 1usize
        }
        if w > widest { widest = w }
        i += 1usize
    }
    ret f32(usize(928.0 - 58.5 - widest))
}

// A tick's text: the value k * step, a half step ("2.5") or a whole number.
fn stat_tick_text(a: *mem.Arena, k: usize, step: f32) -> (str, err) {
    let (b, b_error) = str.builder(a, 12usize)
    if b_error != ok { ret ("", b_error) }
    var sb = b
    if step < 1.0 {
        if str.push_usize(&sb, k / 2usize) != ok { ret ("", control.TooLarge) }
        if k % 2usize == 1usize && str.push(&sb, ".5") != ok { ret ("", control.TooLarge) }
    } else if str.push_usize(&sb, k * usize(step)) != ok {
        ret ("", control.TooLarge)
    }
    ret (str.done(&sb), ok)
}

fn stat_peak(vals: []const f32) -> f32 {
    var peak = 1.0f32
    var i = 0usize
    while i < vals.len {
        if vals[i] > peak { peak = vals[i] }
        i += 1usize
    }
    ret peak
}

fn stat_chart_node(a: *mem.Arena, grid: *dg.Grid, tab: u8) -> (widget.Node, err) {
    let (cells, cells_error) = mem.alloc[StatChart](a, 1usize)
    if cells_error != ok { ret (zero, control.TooLarge) }
    var stats = st(grid).deck_stats
    if !stats.set { stats = stat_sample() }
    var ch: StatChart = zero
    ch.arena = a
    ch.step = 0.5
    let legend_x = stat_legend_edge(&stats, tab)
    var peak = 1.0f32
    if tab <= 2u8 {
        ch.n = stats.pies[usize(tab)].n
        var i = 0usize
        while i < ch.n {
            ch.vals[i] = stats.pies[usize(tab)].counts[i]
            i += 1usize
        }
        ch.cx = legend_x * 0.5 - 4.0
    }
    if tab == 4u8 {
        ch.kind = 1u8
        ch.series = 1usize
        ch.right = 823.0
        ch.bar_w = 62.0
        var i = 0usize
        while i < 11usize {
            ch.vals[i] = stats.curve[i]
            i += 1usize
        }
        peak = stat_peak(stats.curve[0usize..11usize])
    }
    if tab == 5u8 {
        ch.kind = 2u8
        ch.series = 6usize
        ch.right = 805.0
        ch.bar_w = 41.0
        var i = 0usize
        while i < 66usize {
            ch.vals[i] = stats.product[i]
            i += 1usize
        }
        var cat = 0usize
        while cat < 11usize {
            var sum = 0.0f32
            var s = 0usize
            while s < 6usize {
                sum += stats.product[s * 11usize + cat]
                s += 1usize
            }
            if sum > peak { peak = sum }
            cat += 1usize
        }
    }
    if tab == 6u8 {
        ch.kind = 3u8
        ch.series = 2usize
        ch.right = 796.0
        ch.bar_w = 30.0
        var i = 0usize
        while i < 11usize {
            ch.vals[i] = stats.power[i]
            ch.vals[11usize + i] = stats.toughness[i]
            i += 1usize
        }
        peak = stat_peak(stats.power[0usize..11usize])
        let other = stat_peak(stats.toughness[0usize..11usize])
        if other > peak { peak = other }
    }
    // v3 rounds the top of the scale up: five or fewer by halves, ten or fewer by ones, else by tens
    var top = peak
    if peak < 5.0 {
        top = 5.0
        if tab == 6u8 { top = f32(usize(peak + 0.999)) }
    } else if peak <= 10.0 {
        ch.step = 1.0
    } else {
        ch.step = f32(usize(peak / 10.0 + 0.999))
    }
    if tab == 6u8 { ch.unit = 297.0 / top } else { ch.unit = 306.0 / top }
    cells[0usize] = ch
    var none: []const widget.Node = zero
    let canvas = widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&cells[0usize]), measure: control.ring_measure, paint: stat_chart_paint, state: widget.bytes_of[StatChart](&cells[0usize]) } }, style: control.sized_style(941.0, 368.0), children: none }
    let n = stat_legend_count(&stats, tab)
    let (parts, parts_error) = mem.alloc[widget.Node](a, 80usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var used = 0usize
    parts[used] = canvas
    used += 1usize
    let (frame, frame_error) = dg.st_rect(a, legend_x, 13.0, 928.0 - legend_x, 14.0 + 18.0 * f32(n), 0xFFFFFFu32, 0xC8C8C8u32, 0.0)
    if frame_error != ok { ret (zero, frame_error) }
    parts[used] = frame
    used += 1usize
    var i = 0usize
    while i < n {
        let y = 21.0 + 18.0 * f32(i)
        let color = stat_palette(i)
        let (box, box_error) = dg.st_rect(a, legend_x + 8.0, y + 1.0, 13.0, 13.0, 0xFFFFFFu32, color, 0.0)
        if box_error != ok { ret (zero, box_error) }
        let (swatch, swatch_error) = stat_swatch(a, legend_x + 26.0, y, color, tab < 3u8)
        if swatch_error != ok { ret (zero, swatch_error) }
        let (name, name_error) = st_words(a, grid, legend_x + 50.0, y, stat_legend_name(&stats, tab, i), 0x000000u32, false)
        if name_error != ok { ret (zero, name_error) }
        let (tick, tick_error) = stat_tick_node(a, legend_x + 8.0, y + 1.0, color)
        if tick_error != ok { ret (zero, tick_error) }
        parts[used] = box
        parts[used + 1usize] = swatch
        parts[used + 2usize] = name
        parts[used + 3usize] = tick
        used += 4usize
        i += 1usize
    }
    if tab <= 2u8 {
        let (b, b_error) = str.builder(a, 24usize)
        if b_error != ok { ret (zero, b_error) }
        var sb = b
        if str.push(&sb, "Total: ") != ok || str.push_usize(&sb, usize(stats.total)) != ok { ret (zero, control.TooLarge) }
        let size_was = grid.look.text_size
        grid.look.text_size = 16.0f32
        let (total, total_error) = st_words(a, grid, ch.cx - 29.0, 317.0, str.done(&sb), 0x787878u32, false)
        grid.look.text_size = size_was
        if total_error != ok { ret (zero, total_error) }
        parts[used] = total
        used += 1usize
    } else {
        var k = 1usize
        while 331.0 - ch.unit * ch.step * f32(k) > 10.0 && used < 60usize {
            let (text, text_error) = stat_tick_text(a, k, ch.step)
            if text_error != ok { ret (zero, text_error) }
            let (tick, tick_error) = st_words(a, grid, 25.0 - 3.0 * f32(text.len - 1usize), 331.0 - ch.unit * ch.step * f32(k) - 7.0, text, 0x000000u32, false)
            if tick_error != ok { ret (zero, tick_error) }
            parts[used] = tick
            used += 1usize
            k += 1usize
        }
        let slot = (ch.right - 41.0) / 11.0
        let digits: [11]str = [11]str{ "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10" }
        var d = 0usize
        while d < 11usize {
            let (label, label_error) = st_words(a, grid, 42.0 + slot * (f32(d) + 0.5) - 3.0 * f32(digits[d].len), 342.0, digits[d], 0x000000u32, false)
            if label_error != ok { ret (zero, label_error) }
            parts[used] = label
            used += 1usize
            d += 1usize
        }
    }
    var area = control.sized_style(941.0, 368.0)
    area.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    let shifted = dg.st_place(a, 1.0, 1.0, widget.stack(0u64, area, parts[0usize..used]))
    ret (widget.stack(0u64, control.sized_style(941.0, 368.0), dg.one(a, shifted)), ok)
}

fn stat_content(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    if st(grid).sw_tab != 3u8 && st(grid).sw_tab <= 6u8 {
        let (node, node_error) = stat_chart_node(a, grid, st(grid).sw_tab)
        ret (node, node_error)
    }
    if st(grid).sw_tab == 3u8 {
        let (node, node_error) = stat_editions(a, grid)
        ret (node, node_error)
    }
    if st(grid).sw_tab == 7u8 {
        let (node, node_error) = stat_probability(a, grid)
        ret (node, node_error)
    }
    if st(grid).sw_tab == 8u8 {
        let (node, node_error) = stat_mana_slots(a, grid)
        ret (node, node_error)
    }
    if st(grid).sw_tab == 9u8 {
        let (node, node_error) = stat_start_hand(a, grid)
        ret (node, node_error)
    }
    if st(grid).sw_tab == 10u8 {
        let (node, node_error) = stat_advanced(a, grid)
        ret (node, node_error)
    }
    let (note, note_error) = dg.flat_text(a, grid, "(this tab is not built yet)", gl.rgb(0x808080u32))
    if note_error != ok { ret (zero, note_error) }
    var blank = control.sized_style(941.0, 368.0)
    blank.background = paint.Brush { Solid: gl.rgb(0xFFFFFFu32) }
    ret (widget.aligned(0u64, .Center, .Center, blank, dg.one(a, note)), ok)
}

fn on_opt_row_step(ctx: *void) -> err {
    let t = mem.cast[*dg.DesignTap](ctx)
    if t.value == 1usize {
        if st(t.grid).opt_row < 17u8 { st(t.grid).opt_row = st(t.grid).opt_row + 1u8 }
    } else if st(t.grid).opt_row > 0u8 {
        st(t.grid).opt_row = st(t.grid).opt_row - 1u8
    }
    ret ok
}

// Up and Down on the Options category list move the page one, stopping at the ends.
fn on_opt_page_step(ctx: *void) -> err {
    let t = mem.cast[*dg.DesignTap](ctx)
    if t.value == 1usize {
        if st(t.grid).sw_page < 10u8 { st(t.grid).sw_page = st(t.grid).sw_page + 1u8 }
    } else if st(t.grid).sw_page > 0u8 {
        st(t.grid).sw_page = st(t.grid).sw_page - 1u8
    }
    ret ok
}

fn on_stat_escape(ctx: *void) -> err {
    let grid = mem.cast[*dg.Grid](ctx)
    dg.close_app_window(grid)
    ret ok
}

fn statistics_panel(a: *mem.Arena, grid: *dg.Grid) -> (widget.Node, err) {
    let (rows, rows_error) = mem.alloc[widget.Node](a, 6usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    let (close, close_error) = mem.alloc[dg.DesignTap](a, 1usize)
    if close_error != ok { ret (zero, control.TooLarge) }
    close[0usize] = dg.DesignTap { grid: grid, kind: 22u8, value: 0usize }
    let (title, title_error) = dg.window_title(a, grid, 2u8, "Statistics", 941.0, 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    rows[0usize] = title
    let (tabs, tabs_error) = stat_tabs(a, grid)
    if tabs_error != ok { ret (zero, tabs_error) }
    rows[1usize] = tabs
    var n = 2usize
    if st(grid).sw_tab != 9u8 {
        let (banner, banner_error) = stat_banner(a, grid)
        if banner_error != ok { ret (zero, banner_error) }
        rows[n] = banner
        n += 1usize
    } else {
        var gap = control.sized_style(941.0, 1.0)
        gap.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
        var no_children: []const widget.Node = zero
        rows[n] = widget.box(0u64, gap, no_children)
        n += 1usize
    }
    let (content, content_error) = stat_content(a, grid)
    if content_error != ok { ret (zero, content_error) }
    rows[n] = content
    if st(grid).sw_tab != 9u8 {
        // v3's tab page starts with a white row above the frames of its list or chart (row 62 of the window)
        let (white, white_error) = dg.st_rect(a, 0.0, 0.0, 941.0, 1.0, 0xFFFFFFu32, 0xFFFFFFu32, 0.0)
        if white_error != ok { ret (zero, white_error) }
        let (pair, pair_error) = mem.alloc[widget.Node](a, 2usize)
        if pair_error != ok { ret (zero, control.TooLarge) }
        pair[0usize] = content
        pair[1usize] = white
        rows[n] = widget.stack(0u64, style.defaults(), pair[0usize..2usize])
    }
    n += 1usize
    let (button, button_error) = dg.v3_button_sized(a, grid, "Close", 73.0, 21.0, grid.key + dg.MENU_KEY + 852300u64, &close[0usize], true, 6.0, 0x0078D4u32)
    if button_error != ok { ret (zero, button_error) }
    rows[n] = widget.padded(0u64, 851.0, 5.0, 0.0, 0.0, style.defaults(), dg.one(a, button))
    n += 1usize
    var no_submit: widget.Submit = zero
    let panel = widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, sw_frame(943.0, 503.0), rows[0usize..n])
    ret (widget.scope(grid.key + dg.MENU_KEY + 852198u64, widget.Scope { traps_focus: false, shortcuts: zero, default_action: no_submit, cancel_action: widget.Submit { ctx: mem.cast[*void](grid), invoke: on_stat_escape }, keys: zero }, style.defaults(), dg.one(a, panel)), ok)
}
