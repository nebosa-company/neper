// MTG Studio as a window: the main window of examples/mtg with its menus and dialogs, over sample data.
// Windows only, run from the repository root: it reads fonts from Windows and pictures from the repository.
use e.fmt.bmp
use e.fmt.jpeg
use e.fmt.png
use e.fs
use e.gfx.image
use e.gfx.scene
use e.io
use e.mem
use e.os
use e.str
use e.text.fontset as fontset
use e.text.shape
use e.time
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.ui.app
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.style
use e.ui.widget
use e.ui.window
use mtg.about
use mtg.cardartpreview
use mtg.deckprops
use mtg.filter
use mtg.legality
use mtg.maingrids
use mtg.mainwindow
use mtg.missingsets
use mtg.price
use mtg.screens as mtg
use mtg.searchcard

error Missing

// Windows reports 100% until the process says it draws in device pixels, which e.os only does when the first window opens.
@import("user32.dll", "SetProcessDpiAwarenessContext")
extern fn set_dpi_awareness(context: isize) -> i32

type Model = struct {
    grid: dg.Grid,
    screens: mtg.Screens,
    main: mainwindow.MainWindow,
    grids: maingrids.Main,
    about: about.About,
    legality: legality.Legality,
    filter: filter.Filter,
    deckprops: deckprops.DeckProps,
    missing: missingsets.MissingSets,
    search: searchcard.SearchCard,
    price: price.Price,
    preview: cardartpreview.Preview,
    fonts: []shape.Font,
    page_fonts: fontset.Set,
    tokens: style.ThemeTokens,
    theme: control.Theme,
    keep: *mem.Arena,
    frame: mem.Arena,
    frame_bytes: []u8,
    loaded: bool,
}

fn file(a: *mem.Arena, path: str) -> ([]u8, err) {
    let (data, read_error) = fs.read_file(a, path, 16777216usize)
    if read_error != ok { ret (zero, Missing) }
    ret (data, ok)
}

// A picture uploaded for drawing; `ok` is false when the file is not there, and the window does without it.
fn picture(a: *mem.Arena, renderer: *scene.Renderer, path: str, kind: u8) -> (scene.TextureId, f32, f32, bool) {
    let (data, data_error) = file(a, path)
    if data_error != ok { ret (zero, 0.0, 0.0, false) }
    var source = io.SliceReader { data: data, off: 0usize }
    var made: image.ConstImage = zero
    if kind == 0u8 {
        let (p, p_error) = png.decode(a, io.slice_reader(&source), png.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64, verify_crc: false })
        if p_error != ok { ret (zero, 0.0, 0.0, false) }
        let (v, v_error) = image.make_const(p.pixels, p.width, p.height, p.stride, .Rgba8, .Straight)
        if v_error != ok { ret (zero, 0.0, 0.0, false) }
        made = v
    } else if kind == 1u8 {
        let (p, p_error) = jpeg.decode(a, io.slice_reader(&source), jpeg.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64 })
        if p_error != ok { ret (zero, 0.0, 0.0, false) }
        let (v, v_error) = image.make_const(p.pixels, p.width, p.height, p.stride, .Rgba8, .Straight)
        if v_error != ok { ret (zero, 0.0, 0.0, false) }
        made = v
    } else {
        let (p, p_error) = bmp.decode(a, io.slice_reader(&source), bmp.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64 })
        if p_error != ok { ret (zero, 0.0, 0.0, false) }
        let (v, v_error) = image.make_const(p.pixels, p.width, p.height, p.stride, .Rgba8, .Straight)
        if v_error != ok { ret (zero, 0.0, 0.0, false) }
        made = v
    }
    let (texture, texture_error) = scene.upload_image(renderer, made)
    if texture_error != ok { ret (zero, 0.0, 0.0, false) }
    ret (texture, f32(made.width), f32(made.height), true)
}

// What needs the window's renderer: the fonts, the pictures and the HTML pages of the dialogs.
fn load(m: *Model, renderer: *scene.Renderer) -> err {
    let a = m.keep
    var i = 0usize
    while i < m.fonts.len {
        try scene.register_font(renderer, m.fonts[i])
        i += 1usize
    }
    scene.set_text_aa(.ClearType)
    let (made_set, set_error) = fontset.new(a)
    if set_error != ok { ret set_error }
    m.page_fonts = made_set
    let (regular, regular_error) = file(a, "C:/Windows/Fonts/verdana.ttf")
    if regular_error != ok { ret regular_error }
    let (bold, bold_error) = file(a, "C:/Windows/Fonts/verdanab.ttf")
    if bold_error != ok { ret bold_error }
    try fontset.add(&m.page_fonts, "Verdana", 400u32, false, regular, 0u32)
    try fontset.add(&m.page_fonts, "Verdana", 700u32, false, bold, 0u32)
    fontset.set_generic(&m.page_fonts, "sans-serif", "Verdana")
    try scene.register_font(renderer, m.page_fonts.faces.items[0usize].font)
    try scene.register_font(renderer, m.page_fonts.faces.items[1usize].font)

    // the card is the user's own downloaded picture, as v3 shows it from its Card Art folder
    var card_path = ""
    let (roaming, roaming_error) = os.env(a, "APPDATA")
    if roaming_error == ok {
        let (joined, joined_error) = str.concat(a, roaming, "/MTG Studio/Card Art/MTG Studio/Vintage Masters/Ancestral Recall.full.jpg")
        if joined_error == ok { card_path = joined }
    }
    let (card, _, _, has_card) = picture(a, renderer, card_path, 1u8)
    if has_card {
        m.main.card = card
        m.main.have_card = true
        m.preview.picture = card
    }
    let (back, back_w, back_h, has_back) = picture(a, renderer, "D:/repos/mtg.studio.src/version-3/bin/data/bmp/other/grid_back.bmp", 2u8)
    if has_back { dg.set_backdrop_tiled(back, back_w, back_h) }
    let (logo, _, _, has_logo) = picture(a, renderer, "tests/selfhost/fixtures/link/ui_mtg_about/assets/logo.png", 0u8)
    if has_logo { m.about.logo = logo }

    // an HTML page lays itself out again in its arena, so each has one to itself
    let (pages, pages_error) = mem.alloc[mem.Arena](a, 3usize)
    if pages_error != ok { ret pages_error }
    var k = 0usize
    while k < 3usize {
        let (bytes, bytes_error) = mem.alloc[u8](a, 33554432usize)
        if bytes_error != ok { ret bytes_error }
        pages[k] = mem.arena_from(bytes)
        k += 1usize
    }
    try mainwindow.open_rules(&pages[0usize], &m.main, &m.page_fonts)
    try legality.open_page(&pages[1usize], &m.legality, &m.page_fonts)
    try filter.open_page(&pages[2usize], &m.filter, &m.page_fonts)
    m.loaded = true
    ret ok
}

fn build(m: *Model, ctx: *widget.BuildContext) -> (widget.Node, err) {
    if !m.loaded {
        let load_error = load(m, widget.renderer_of(ctx.runtime))
        if load_error != ok { ret (zero, load_error) }
        m.theme = control.Theme { tokens: &m.tokens, fonts: m.fonts, language: "", runtime: ctx.runtime }
        mtg.show_main_window(&m.grid)
    }
    m.frame = mem.arena_from(m.frame_bytes)
    // the grid's own build sets the theme its window is drawn with
    let (_, grid_error) = dg.build(&m.frame, &m.grid, &m.theme, 600.0)
    if grid_error != ok { ret (zero, grid_error) }
    if m.grid.app_open == 0u8 { os.exit(0i32) }
    let (node, node_error) = dg.wiz_panel(&m.frame, &m.grid)
    ret (node, node_error)
}

// A small table for the grid that hosts the application's windows.
fn host_grid(a: *mem.Arena, out: *dg.Grid) -> err {
    var spec: [1]table.Spec = zero
    spec[0usize] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 64usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 1usize)
    if made_error != ok { ret made_error }
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    if tables_error != ok { ret tables_error }
    tables[0usize] = made
    let (rows, rows_error) = view.create(a, &tables[0usize])
    if rows_error != ok { ret rows_error }
    let (views, views_error) = mem.alloc[view.View](a, 1usize)
    if views_error != ok { ret views_error }
    views[0usize] = rows
    let (grouping, grouping_error) = grp.create(a, &views[0usize], 1usize)
    if grouping_error != ok { ret grouping_error }
    let (groupings, groupings_error) = mem.alloc[grp.Grouping](a, 1usize)
    if groupings_error != ok { ret groupings_error }
    groupings[0usize] = grouping
    let (scratch_bytes, scratch_error) = mem.alloc[u8](a, 65536usize)
    if scratch_error != ok { ret scratch_error }
    var scratch = mem.arena_from(scratch_bytes)
    try grp.refresh(&groupings[0usize], &scratch)
    var specs: [1]dg.ColumnSpec = zero
    specs[0usize] = dg.ColumnSpec { title: "Name", width: 200.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: false, choice: false }
    let (grid, grid_error) = dg.create(a, &tables[0usize], &groupings[0usize], specs[0..], dg.no_events(), 1000u64)
    if grid_error != ok { ret grid_error }
    *out = grid
    ret ok
}

// The data the dialogs show, until the application has a data layer.
fn sample(a: *mem.Arena, m: *Model) -> err {
    m.about.version = "version 3.235.0"
    m.legality.format = "Standard"
    m.legality.updated = "Last update on October 10, 2026"
    let cards: [9]str = [9]str{ "Jet Collector", "Euru, Acorn Scrounger", "Dust to Dust", "Chaos Warp", "Chromatic Lantern", "Fellwar Stone", "Jeweled Amulet", "Mind Stone", "Swiftfoot Boots" }
    var r = 0usize
    while r < 9usize {
        let (builder, builder_error) = str.builder(a, 256usize)
        if builder_error != ok { ret builder_error }
        var said = builder
        try str.push(&said, "Not more than 4 copies of ")
        try str.push(&said, cards[r])
        try str.push(&said, " are allowed in deck.")
        m.legality.rules[r] = legality.Rule { passed: true, text: str.done(&said) }
        r += 1usize
    }
    m.legality.n = 9usize
    m.deckprops.format = "MTG Studio"
    m.deckprops.path = "New Deck.deck"
    m.deckprops.general = [9]str{ "New Deck", "", "", "10/11/2026", "10/11/2026", "1.0", "", "New Deck.deck", "MTG Studio (Xml)" }
    m.deckprops.quantities = [5]i64{ 12i64, 0i64, 2i64, 8i64, 2i64 }
    m.deckprops.colors = 29u8
    m.deckprops.archetype = "Unspecified"
    m.deckprops.strategy = "Very Aggressive"
    m.deckprops.legality = [5]u8{ 1u8, 1u8, 1u8, 0u8, 0u8 }
    m.price.amount = [5]i64{ 100i64, 100i64, 100i64, 100i64, 100i64 }
    m.price.current = 1250i64
    m.price.replacement = 1500i64
    m.preview.path = "Ancestral Recall.full.jpg (672 x 936 px)"
    m.preview.place = "3/8"
    m.preview.counters = "Shown: 2 Copied: 0 Deleted: 0"
    m.preview.clock = "20:46"
    ret ok
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (fonts, fonts_error) = mem.alloc[shape.Font](a, 3usize)
    if fonts_error != ok { ret fonts_error }
    let paths: [3]str = [3]str{ "C:/Windows/Fonts/segoeui.ttf", "C:/Windows/Fonts/tahoma.ttf", "C:/Windows/Fonts/tahomabd.ttf" }
    let ids: [3]u32 = [3]u32{ 7u32, 8u32, 10u32 }
    var i = 0usize
    while i < 3usize {
        let (data, data_error) = file(a, paths[i])
        if data_error != ok { ret data_error }
        fonts[i] = shape.Font { id: ids[i], data: data, face_index: 0u32 }
        i += 1usize
    }
    let (models, models_error) = mem.alloc[Model](a, 1usize)
    if models_error != ok { ret models_error }
    let m = &models[0usize]
    var empty: Model = zero
    *m = empty
    m.keep = a
    m.fonts = fonts
    m.tokens = style.reference(.Light)
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 67108864usize)
    if frame_error != ok { ret frame_error }
    m.frame_bytes = frame_bytes
    try sample(a, m)
    try host_grid(a, &m.grid)
    mtg.install(&m.grid, &m.screens)
    dg.set_look(&m.grid, gl.v3())
    dg.set_immediate_edit(&m.grid, true)
    m.screens.main = &m.main
    m.screens.about = &m.about
    m.screens.legality = &m.legality
    m.screens.filter = &m.filter
    m.screens.deckprops = &m.deckprops
    m.screens.missing = &m.missing
    m.screens.search = &m.search
    m.screens.price = &m.price
    m.screens.preview = &m.preview
    m.main.title = "MTG Studio - Card Pool"
    m.main.open = 99usize
    m.grids.a = a
    m.grids.light = true
    try maingrids.setup_main(&m.grids, true)
    m.main.grids = &m.grids

    // the window is asked for in device pixels: v3's 786 x 595 at the primary screen's scale (-4 is per-monitor aware v2)
    let aware = set_dpi_awareness(0isize - 4isize)
    var scale: f32 = 1.0
    let (screens, screens_error) = window.screens(a, 8usize)
    if screens_error == ok {
        var k = 0usize
        while k < screens.len {
            if screens[k].primary { scale = screens[k].scale }
            k += 1usize
        }
    }
    let wide = u32(786.0 * scale)
    let tall = u32(595.0 * scale)

    let options = app.Options {
        window: window.Options { title: "MTG Studio", width: wide, height: tall, min_width: wide, min_height: tall, resizable: false, transparent: false, mode: .Windowed },
        widget_limits: widget.Limits { max_elements: 32768usize, max_states: 4096usize, state_bytes: 4096usize, state_classes: 16u16, max_depth: 96u16, max_commands: 524288usize },
        frame_arena_bytes: 67108864usize,
        event_capacity: 256usize,
        backend: .Cpu,
    }
    let (application, init_error) = app.init[Model](a, options, app.Builder[Model] { ctx: m, build: build })
    if init_error != ok { ret init_error }
    var running = application
    while true {
        let (more, step_error) = app.step(&running, time.millis(16i64))
        if step_error != ok { ret step_error }
        if !more { break }
    }
    ret app.close(&running)
}
