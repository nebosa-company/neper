// The two grids of MTG Studio's main window (v3's TcxGrids): the card pool (grouped by rarity, filter row, group box, count footer, record
// navigator) and the collection (Name, Edition, Qty, Used, Buy at, the green Rows footer). Built from the library data grid with the look
// fitted to the live main window; the data is the capture's sample (120,283 pool rows, eight collection rows).
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.gfx.paint
use e.ui.gridlook as gl
use e.ui.layout as ui_layout
use e.mem
use e.ui.control
use e.ui.datagrid as dg
use e.ui.looks
use e.ui.style
use e.ui.widget
use mtg.setsymbols
use mtg.delphiimg
use e.ui.wintile

// The favourite star a star column's header shows: v3's ilDecker image.
fn set_star(grid: *dg.Grid) {
    dg.set_star(grid, delphiimg.img(delphiimg.fav_star()), delphiimg.img_w(delphiimg.fav_star()))
}

// The grid navigator's arrows (ilDecker 52, 50, 51, 47, 49, 48 enabled, then greyed, then the funnel: delphiimg ids 127 to 139), 324 words each.
fn navigator_pictures() -> [4212]u32 {
    var out: [4212]u32 = zero
    var k = 0usize
    while k < 13usize {
        let one = delphiimg.img(127usize + k)
        var j = 0usize
        while j < 324usize {
            out[k * 324usize + j] = one[j]
            j += 1usize
        }
        k += 1usize
    }
    ret out
}

fn mix(x: u64) -> u64 {
    var v = x *% 6364136223846793005u64 +% 1442695040888963407u64
    v = v ^ (v >> 29u64)
    v = v *% 6364136223846793005u64
    ret v ^ (v >> 32u64)
}

const POOL_ROWS: usize = 120283usize
const PC_RARITY: usize = 0usize
const PC_KEY: usize = 1usize
const PC_FAVORITE: usize = 2usize
const PC_NAME: usize = 3usize
const PC_EDITION: usize = 4usize
const PC_COLOR: usize = 5usize
const PC_TYPE: usize = 6usize
const CC_NAME: usize = 0usize
const CC_EDITION: usize = 1usize
const CC_QTY: usize = 2usize
const CC_USED: usize = 3usize
const CC_BUY: usize = 4usize
const DC_NAME: usize = 0usize
const DC_QTY: usize = 1usize
const DC_SB: usize = 2usize
const DC_EDITION: usize = 3usize
const DC_COLOR: usize = 4usize
const DC_TYPE: usize = 5usize

type Main = struct {
    a: *mem.Arena,
    ready: bool,
    windows: bool,
    pool_empty: bool,
    deck_empty: bool,
    // a new deck is open and holds nothing: its tab and its count footer stay
    deck_new: bool,
    // the pool as v3 lists it ungrouped: the capture's first nine cards instead of the rarity groups
    pool_flat: bool,
    // how far v3's upright splitter has been dragged left of its place in the main captures: the grids are this much wider
    extra_w: f32,
    // the pool pane's content is built this much shorter, so the filter panel and the navigator rise to v3's rows
    lift: f32,
    pool: table.Table,
    pool_view: view.View,
    pool_group: grp.Grouping,
    coll: table.Table,
    coll_view: view.View,
    coll_group: grp.Grouping,
    deck: table.Table,
    deck_view: view.View,
    deck_group: grp.Grouping,
    scratch: mem.Arena,
    store: mem.Arena,
    pool_grid: dg.Grid,
    coll_grid: dg.Grid,
    deck_grid: dg.Grid,
    light: bool
}

fn rarity_letter(row: usize) -> str {
    let p = mix(u64(row) + 3u64) % 7u64
    if p == 0u64 { ret "B" }
    if p == 1u64 { ret "C" }
    if p == 2u64 { ret "M" }
    if p == 3u64 { ret "R" }
    if p == 4u64 { ret "S" }
    if p == 5u64 { ret "T" }
    ret "U"
}

fn card_name(row: usize) -> str {
    if row == 0usize { ret "Gargantos, the Endbringer" }
    if row == 1usize { ret "Temple of Khonshu" }
    if row == 2usize { ret "Magik, Illyana Rasputin/Darkchilde" }
    if row == 3usize { ret "Rise from the Nether" }
    if row == 4usize { ret "Hela's Arcanum" }
    if row == 5usize { ret "Hela, Mistress of Darkness" }
    if row == 6usize { ret "The Darkhold" }
    if row == 7usize { ret "Penance Stare" }
    ret "Mindless-One"
}

fn card_edition(row: usize) -> str {
    if row == 0usize { ret "MDC" }
    ret "MDD"
}

fn card_color(row: usize) -> str {
    if row == 0usize || row == 2usize { ret "M" }
    if row == 1usize { ret "N" }
    if row == 3usize { ret "R" }
    if row == 7usize { ret "W" }
    ret "B"
}

fn card_type(row: usize) -> str {
    if row == 0usize { ret "Legendary Creature — Elder God Horror" }
    if row == 1usize { ret "Land" }
    if row == 2usize { ret "Legendary Creature — Mutant" }
    if row == 3usize { ret "Sorcery — Arcane" }
    if row == 4usize { ret "Instant — Arcane" }
    if row == 5usize { ret "Legendary Creature — God" }
    if row == 6usize { ret "Legendary Artifact — Book" }
    if row == 7usize { ret "Instant" }
    ret "Token Creature — Mindless"
}

// v3 writes a card's row in its colour
fn pool_ink(ctx: *void, row: usize) -> (paint.Color, bool) {
    if row == 0usize || row == 2usize { ret (gl.rgb(0xF07030u32), true) }
    if row == 1usize || row == 7usize { ret (gl.rgb(0x808080u32), true) }
    if row == 3usize { ret (gl.rgb(0xFF2020u32), true) }
    ret (gl.rgb(0x000000u32), true)
}

fn load_pool(a: *mem.Arena, m: *Main) -> err {
    var spec: [7]table.Spec = zero
    spec[PC_FAVORITE] = table.Spec { name: "Favorite", kind: table.Kind.Bool, heap_bytes: 0usize, dict_cap: 0usize }
    spec[PC_NAME] = table.Spec { name: "Name", kind: table.Kind.Dict, heap_bytes: 512usize, dict_cap: 16usize }
    spec[PC_EDITION] = table.Spec { name: "Edition", kind: table.Kind.Dict, heap_bytes: 64usize, dict_cap: 8usize }
    spec[PC_COLOR] = table.Spec { name: "Color", kind: table.Kind.Dict, heap_bytes: 64usize, dict_cap: 8usize }
    spec[PC_TYPE] = table.Spec { name: "Type", kind: table.Kind.Dict, heap_bytes: 512usize, dict_cap: 16usize }
    spec[PC_RARITY] = table.Spec { name: "Rarity", kind: table.Kind.Dict, heap_bytes: 256usize, dict_cap: 8usize }
    spec[PC_KEY] = table.Spec { name: "Key", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], POOL_ROWS)
    if made_error != ok { ret made_error }
    m.pool = made
    table.begin_load(&m.pool)
    var row = 0usize
    var wanted = POOL_ROWS
    if m.pool_empty { wanted = 0usize }
    while row < wanted {
        let (got, append_error) = table.append_row(&m.pool)
        if append_error != ok { ret append_error }
        try table.set_str(&m.pool, PC_RARITY, got, rarity_letter(row))
        table.set_i32(&m.pool, PC_KEY, got, i32(row))
        // only the flat view's first rows are ever on screen, so only they are named
        if m.pool_flat && row < 9usize {
            table.set_bool(&m.pool, PC_FAVORITE, got, false)
            try table.set_str(&m.pool, PC_NAME, got, card_name(row))
            try table.set_str(&m.pool, PC_EDITION, got, card_edition(row))
            try table.set_str(&m.pool, PC_COLOR, got, card_color(row))
            try table.set_str(&m.pool, PC_TYPE, got, card_type(row))
        }
        row += 1usize
    }
    table.end_load(&m.pool)
    ret ok
}

fn coll_name(row: usize) -> str {
    if row == 0usize { ret "Forest [Default Frame]" }
    if row == 1usize { ret "Terminate" }
    if row == 2usize { ret "Tangle" }
    if row == 3usize { ret "Silkguard" }
    if row == 4usize { ret "Parallel Lives" }
    if row == 5usize { ret "Hunter's Insight" }
    if row == 6usize { ret "Heroic Intervention" }
    ret "Beast Within"
}

fn load_coll(a: *mem.Arena, m: *Main) -> err {
    var spec: [5]table.Spec = zero
    spec[CC_NAME] = table.Spec { name: "Name", kind: table.Kind.Dict, heap_bytes: 512usize, dict_cap: 16usize }
    spec[CC_EDITION] = table.Spec { name: "Edition", kind: table.Kind.Dict, heap_bytes: 64usize, dict_cap: 4usize }
    spec[CC_QTY] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[CC_USED] = table.Spec { name: "Used", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[CC_BUY] = table.Spec { name: "Buy at", kind: table.Kind.F64, heap_bytes: 0usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 8usize)
    if made_error != ok { ret made_error }
    m.coll = made
    let qty: [8]i32 = [8]i32{ 1, 104, 151, 82, 34, 43, 29, 6 }
    let used: [8]i32 = [8]i32{ 0, 4, 6, 1, 6, 0, 2, 0 }
    table.begin_load(&m.coll)
    var row = 0usize
    while row < 8usize {
        let (got, append_error) = table.append_row(&m.coll)
        if append_error != ok { ret append_error }
        try table.set_str(&m.coll, CC_NAME, got, coll_name(row))
        if row == 0usize { try table.set_str(&m.coll, CC_EDITION, got, "TMT") } else { try table.set_str(&m.coll, CC_EDITION, got, "MAR") }
        table.set_i32(&m.coll, CC_QTY, got, qty[row])
        if used[row] == 0 { table.set_null(&m.coll, CC_USED, got) } else { table.set_i32(&m.coll, CC_USED, got, used[row]) }
        table.set_null(&m.coll, CC_BUY, got)
        row += 1usize
    }
    table.end_load(&m.coll)
    ret ok
}

// The ink of a collection row (card colour: colourless, multicolour, green).
fn coll_ink(ctx: *void, row: usize) -> (paint.Color, bool) {
    var letter = 71u8
    if row == 0usize { letter = 78u8 }
    if row == 1usize { letter = 77u8 }
    if row == 2usize || row == 3usize { letter = 66u8 }
    let (ink, has_ink) = gl.card_ink(letter)
    ret (ink, has_ink)
}

// The icon column: v3's orange card-back disc (the real picture is not in this repo).
fn coll_cell(ctx: *void, a: *mem.Arena, t: *const control.Theme, row: usize, spec: usize, out: *widget.Node) -> err {
    if t.tokens.profile == .Windows {
        // v3's own set symbols (icSetSymbols): Time Spiral Timeshifted (ed_tmt) on row 0, the pool's other rows are set MAR (ed_mar)
        var symbol = setsymbols.mar()
        var ink = gl.rgb(0xE89232u32)
        if row == 0usize {
            symbol = setsymbols.tmt()
            ink = gl.rgb(0x3C2D2Du32)
        }
        let (mark, mark_error) = gl.svg_mark(a, symbol, ink, 16.0, 16.0)
        if mark_error != ok { ret mark_error }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret held_error }
        held[0usize] = dg.st_place(a, 2.0, 0.0, mark)
        *out = widget.stack(0u64, control.sized_style(20.0, 17.0), held[0usize..1usize])
        ret ok
    }
    var disc = style.defaults()
    disc.width = style.Length { Px: 15.0 }
    disc.height = style.Length { Px: 15.0 }
    disc.radius = 7.5
    disc.background = paint.Brush { Solid: gl.rgb(0xF9BA7Eu32) }
    if row == 0usize { disc.background = paint.Brush { Solid: gl.rgb(0x222222u32) } }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret held_error }
    held[0usize] = widget.spacer(0u64, 0.0)
    *out = widget.padded(0u64, 0.0, 0.0, 0.0, 0.0, disc, held[0usize..1usize])
    ret ok
}

// The open deck of the deck-mode capture (twelve cards of Mystery Booster, eight in view): name, type.
fn deck_name(row: usize) -> str {
    if row == 0usize { ret "Path of Ancestry" }
    if row == 1usize { ret "Exotic Orchard" }
    if row == 2usize { ret "Thought Vessel" }
    if row == 3usize { ret "Swiftfoot Boots" }
    if row == 4usize { ret "Mind Stone" }
    if row == 5usize { ret "Jeweled Amulet" }
    if row == 6usize { ret "Fellwar Stone" }
    if row == 7usize { ret "Chromatic Lantern" }
    if row == 8usize { ret "Sol Ring" }
    if row == 9usize { ret "Arcane Signet" }
    if row == 10usize { ret "Commander's Sphere" }
    ret "Gilded Lotus"
}

fn load_deck(a: *mem.Arena, m: *Main) -> err {
    var spec: [6]table.Spec = zero
    spec[DC_NAME] = table.Spec { name: "Name", kind: table.Kind.Dict, heap_bytes: 512usize, dict_cap: 16usize }
    spec[DC_QTY] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[DC_SB] = table.Spec { name: "SB", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[DC_EDITION] = table.Spec { name: "Edition", kind: table.Kind.Dict, heap_bytes: 64usize, dict_cap: 4usize }
    spec[DC_COLOR] = table.Spec { name: "Color", kind: table.Kind.Dict, heap_bytes: 64usize, dict_cap: 4usize }
    spec[DC_TYPE] = table.Spec { name: "Type", kind: table.Kind.Dict, heap_bytes: 128usize, dict_cap: 4usize }
    let (made, made_error) = table.create(a, spec[0..], 12usize)
    if made_error != ok { ret made_error }
    m.deck = made
    table.begin_load(&m.deck)
    var row = 0usize
    var deck_rows = 12usize
    if m.deck_empty { deck_rows = 0usize }
    while row < deck_rows {
        let (got, append_error) = table.append_row(&m.deck)
        if append_error != ok { ret append_error }
        try table.set_str(&m.deck, DC_NAME, got, deck_name(row))
        table.set_i32(&m.deck, DC_QTY, got, 1)
        table.set_i32(&m.deck, DC_SB, got, 0)
        try table.set_str(&m.deck, DC_EDITION, got, "MBC")
        try table.set_str(&m.deck, DC_COLOR, got, "N")
        if row < 2usize { try table.set_str(&m.deck, DC_TYPE, got, "Land") } else { try table.set_str(&m.deck, DC_TYPE, got, "Artifact") }
        row += 1usize
    }
    table.end_load(&m.deck)
    ret ok
}

// The deck's rows are greyed: v3 draws the cards the collection does not hold in clGrayText.
fn deck_ink(ctx: *void, row: usize) -> (paint.Color, bool) { ret (gl.rgb(0x808080u32), true) }


// The deck's picture columns: the red "!" dot (rows 0 to 6, v3's ilDecker 206) and the Mystery Booster shield (v3's SVG).
fn deck_cell(ctx: *void, a: *mem.Arena, t: *const control.Theme, row: usize, spec: usize, out: *widget.Node) -> err {
    if spec == 0usize && row > 6usize {
        *out = widget.spacer(0u64, 0.0)
        ret ok
    }
    // the indicator's red dot is v3's own Error picture (ilDecker 206, 16 x 16) in the 20 x 17 cell, as TIndicatorPainter draws it
    var px: [340]u32 = zero
    let dot = delphiimg.img(124usize)
    var y = 0usize
    while y < 16usize {
        var x = 0usize
        while x < 16usize {
            px[y * 20usize + x + 2usize] = dot[y * 16usize + x]
            x += 1usize
        }
        y += 1usize
    }
    if spec == 1usize {
        // the Mystery Booster Commander symbol is v3's own SVG (icSetSymbols ed_mbc) in its rarity's ink: common black, rare gold, uncommon silver
        var ink = 0x8C8C8Cu32
        if row == 0usize { ink = 0x000000u32 }
        if row == 1usize || row == 7usize { ink = 0xA07D00u32 }
        let (mark, mark_error) = gl.svg_mark(a, setsymbols.mbc(), gl.rgb(ink), 14.0, 17.0)
        if mark_error != ok { ret mark_error }
        let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
        if held_error != ok { ret held_error }
        held[0usize] = dg.st_place(a, 3.0, 0.0, mark)
        *out = widget.stack(0u64, control.sized_style(20.0, 17.0), held[0usize..1usize])
        ret ok
    }
    let (tile, tile_error) = wintile.tile_node(a, 20usize, 17usize, px[0usize..340usize])
    if tile_error != ok { ret tile_error }
    *out = tile
    ret ok
}

fn deck_specs(a: *mem.Arena) -> ([]dg.ColumnSpec, err) {
    let (specs, specs_error) = mem.alloc[dg.ColumnSpec](a, 9usize)
    if specs_error != ok { ret (zero, specs_error) }
    let sk = grp.SummaryKind.Rows
    specs[0usize] = dg.ColumnSpec { title: "", width: 20.0, column: DC_NAME, kind: dg.CellKind.Indicator, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[1usize] = dg.ColumnSpec { title: "", width: 21.0, column: DC_EDITION, kind: dg.CellKind.Picture, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[2usize] = dg.ColumnSpec { title: "Name", width: 150.0, column: DC_NAME, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[3usize] = dg.ColumnSpec { title: "Qty", width: 50.0, column: DC_QTY, kind: dg.CellKind.Int, decimals: 0u8, summary: 0, summary_kind: grp.SummaryKind.Sum, filter: false, editable: false, choice: false }
    specs[4usize] = dg.ColumnSpec { title: "SB", width: 50.0, column: DC_SB, kind: dg.CellKind.Int, decimals: 0u8, summary: 1, summary_kind: grp.SummaryKind.Sum, filter: false, editable: false, choice: false }
    specs[5usize] = dg.ColumnSpec { title: "Edition", width: 70.0, column: DC_EDITION, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[6usize] = dg.ColumnSpec { title: "Color", width: 60.0, column: DC_COLOR, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[7usize] = dg.ColumnSpec { title: "Type", width: 54.0, column: DC_TYPE, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[8usize] = dg.ColumnSpec { title: "Rarity", width: 900.0, column: DC_TYPE, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    ret (specs, ok)
}

fn pool_specs(a: *mem.Arena) -> ([]dg.ColumnSpec, err) {
    let (specs, specs_error) = mem.alloc[dg.ColumnSpec](a, 10usize)
    if specs_error != ok { ret (zero, specs_error) }
    let sk = grp.SummaryKind.Rows
    specs[0usize] = dg.ColumnSpec { title: "", width: 12.0, column: PC_KEY, kind: dg.CellKind.Indicator, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[1usize] = dg.ColumnSpec { title: "Favorite", width: 38.0, column: PC_FAVORITE, kind: dg.CellKind.Star, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[2usize] = dg.ColumnSpec { title: "ES", width: 21.0, column: PC_RARITY, kind: dg.CellKind.Picture, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[3usize] = dg.ColumnSpec { title: "Legal", width: 75.0, column: PC_RARITY, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: true, editable: false, choice: false }
    specs[4usize] = dg.ColumnSpec { title: "Name", width: 150.0, column: PC_NAME, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: true, editable: false, choice: false }
    specs[5usize] = dg.ColumnSpec { title: "Edition", width: 70.0, column: PC_EDITION, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: true, editable: false, choice: false }
    specs[6usize] = dg.ColumnSpec { title: "Color", width: 60.0, column: PC_COLOR, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: true, editable: false, choice: false }
    specs[7usize] = dg.ColumnSpec { title: "Type", width: 54.0, column: PC_TYPE, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: true, editable: false, choice: false }
    specs[8usize] = dg.ColumnSpec { title: "Rarity", width: 50.0, column: PC_RARITY, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: true, editable: false, choice: false }
    // the columns v3 has beyond the pane (the capture's scroll thumb says the content is about 1315 px wide)
    specs[9usize] = dg.ColumnSpec { title: "Power", width: 767.0, column: PC_RARITY, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: true, editable: false, choice: false }
    ret (specs, ok)
}

fn coll_specs(a: *mem.Arena) -> ([]dg.ColumnSpec, err) {
    let (specs, specs_error) = mem.alloc[dg.ColumnSpec](a, 10usize)
    if specs_error != ok { ret (zero, specs_error) }
    let sk = grp.SummaryKind.Rows
    specs[0usize] = dg.ColumnSpec { title: "", width: 12.0, column: CC_NAME, kind: dg.CellKind.Indicator, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[1usize] = dg.ColumnSpec { title: "", width: 21.0, column: CC_EDITION, kind: dg.CellKind.Picture, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[2usize] = dg.ColumnSpec { title: "Name", width: 150.0, column: CC_NAME, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[3usize] = dg.ColumnSpec { title: "Edition", width: 70.0, column: CC_EDITION, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[4usize] = dg.ColumnSpec { title: "Qty", width: 50.0, column: CC_QTY, kind: dg.CellKind.Int, decimals: 0u8, summary: 0, summary_kind: grp.SummaryKind.Sum, filter: false, editable: false, choice: false }
    specs[5usize] = dg.ColumnSpec { title: "Used", width: 50.0, column: CC_USED, kind: dg.CellKind.Int, decimals: 0u8, summary: 1, summary_kind: grp.SummaryKind.Sum, filter: false, editable: false, choice: false }
    specs[6usize] = dg.ColumnSpec { title: "Buy at", width: 65.0, column: CC_BUY, kind: dg.CellKind.Currency, decimals: 2u8, summary: 2, summary_kind: grp.SummaryKind.Sum, filter: false, editable: false, choice: false }
    specs[7usize] = dg.ColumnSpec { title: "Sell at", width: 65.0, column: CC_BUY, kind: dg.CellKind.Currency, decimals: 2u8, summary: 2, summary_kind: grp.SummaryKind.Sum, filter: false, editable: false, choice: false }
    specs[8usize] = dg.ColumnSpec { title: "Se", width: 12.0, column: CC_BUY, kind: dg.CellKind.Currency, decimals: 2u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    specs[9usize] = dg.ColumnSpec { title: "Set", width: 1595.0, column: CC_BUY, kind: dg.CellKind.Currency, decimals: 2u8, summary: -1, summary_kind: sk, filter: false, editable: false, choice: false }
    ret (specs, ok)
}

fn setup_main(m: *Main, windows: bool) -> err {
    let a = m.a
    try load_pool(a, m)
    try load_coll(a, m)
    try load_deck(a, m)
    let (scratch_bytes, scratch_error) = mem.alloc[u8](a, 16777216usize)
    if scratch_error != ok { ret scratch_error }
    m.scratch = mem.arena_from(scratch_bytes)
    let (store_bytes, store_error) = mem.alloc[u8](a, 65536usize)
    if store_error != ok { ret store_error }
    m.store = mem.arena_from(store_bytes)
    let (pv, pv_error) = view.create(a, &m.pool)
    if pv_error != ok { ret pv_error }
    m.pool_view = pv
    let (pg, pg_error) = grp.create(a, &m.pool_view, 16usize)
    if pg_error != ok { ret pg_error }
    m.pool_group = pg
    var levels: [1]grp.GroupLevel = zero
    levels[0usize] = grp.GroupLevel { column: PC_RARITY, descending: false, fold: true }
    var key: [1]view.Key = zero
    key[0usize] = view.column_key(PC_KEY, false, true)
    var depth = 1usize
    if m.pool_flat { depth = 0usize }
    try grp.group_by(&m.pool_group, levels[0usize..depth], key[0usize..1usize], &m.scratch)
    var pool_sum: [1]grp.SummarySpec = zero
    pool_sum[0usize] = grp.SummarySpec { column: PC_KEY }
    try grp.apply_summaries(&m.pool_group, pool_sum[0usize..1usize], &m.store)
    let (cv, cv_error) = view.create(a, &m.coll)
    if cv_error != ok { ret cv_error }
    m.coll_view = cv
    let (cg, cg_error) = grp.create(a, &m.coll_view, 8usize)
    if cg_error != ok { ret cg_error }
    m.coll_group = cg
    var none: [1]grp.GroupLevel = zero
    var order: [1]view.Key = zero
    order[0usize] = view.column_key(CC_QTY, false, true)
    try grp.group_by(&m.coll_group, none[0usize..0usize], order[0usize..0usize], &m.scratch)
    var sums: [3]grp.SummarySpec = zero
    sums[0usize] = grp.SummarySpec { column: CC_QTY }
    sums[1usize] = grp.SummarySpec { column: CC_USED }
    sums[2usize] = grp.SummarySpec { column: CC_BUY }
    try grp.apply_summaries(&m.coll_group, sums[0usize..3usize], &m.store)
    let (dv, dv_error) = view.create(a, &m.deck)
    if dv_error != ok { ret dv_error }
    m.deck_view = dv
    let (dgp, dgp_error) = grp.create(a, &m.deck_view, 12usize)
    if dgp_error != ok { ret dgp_error }
    m.deck_group = dgp
    var dnone: [1]grp.GroupLevel = zero
    var dorder: [1]view.Key = zero
    dorder[0usize] = view.column_key(DC_NAME, false, true)
    try grp.group_by(&m.deck_group, dnone[0usize..0usize], dorder[0usize..0usize], &m.scratch)
    var dsums: [2]grp.SummarySpec = zero
    dsums[0usize] = grp.SummarySpec { column: DC_QTY }
    dsums[1usize] = grp.SummarySpec { column: DC_SB }
    try grp.apply_summaries(&m.deck_group, dsums[0usize..2usize], &m.store)
    let (ps, ps_error) = pool_specs(a)
    if ps_error != ok { ret ps_error }
    let (g1, g1_error) = dg.create(a, &m.pool, &m.pool_group, ps, dg.no_events(), 100u64)
    if g1_error != ok { ret g1_error }
    m.pool_grid = g1
    // v3 btvCardsFavorite: FilteringPopupMultiSelect := false
    dg.set_column_options(&m.pool_grid, 1usize, dg.COL_SINGLE_PICK)
    var pool_look = gl.v3()
    // looks9-w1 (Windows only, in the grid): the live footer cells' edge pixels and the frame ring's colours along the left side
    pool_look.footer_edges = true
    pool_look.foot_pale = true
    pool_look.group_rect = true
    if windows {
        // round 13: the live pool grid's bar starts over the group box and its thumb is 88 px; the navigator thumb is 91 px of body
        pool_look.bar_up = 34.0
        pool_look.hthumb_adj = 0.0 - 2.0
        pool_look.hthumb_dx = 1.0
        pool_look.hthumb_flat = true
        pool_look.thumb_len = 88.0
    }
    pool_look.soft_a0 = 0.75
    pool_look.soft_x0 = 183.0
    pool_look.soft_slope = 0.0 - 0.0005
    pool_look.nav_rule = true
    if windows {
        pool_look.ring_model = 2u8
        pool_look.ring_gy = 0.0
        pool_look.ring_w = 497.0 + m.extra_w
        pool_look.ring_h = 213.0
        pool_look.ring_head_end = 35.0
        pool_look.ring_foot = true
        pool_look.ring_bar = 2u8
        pool_look.ring_thumb = 2u8
    }
    if windows && m.light { pool_look.crisp = true }
    dg.set_look(&m.pool_grid, pool_look)
    dg.show_filter_row(&m.pool_grid, true)
    if m.pool_flat { dg.set_row_ink(&m.pool_grid, mem.cast[*void](m), pool_ink) }
    dg.show_group_box(&m.pool_grid, true)
    dg.show_navigator(&m.pool_grid, true)
    dg.set_navigator_pictures(&m.pool_grid, navigator_pictures(), delphiimg.img_w(127usize))
    dg.set_sort_pictures(&m.pool_grid, sort_pictures(), delphiimg.img_w(6usize))
    dg.set_pane_hint(&m.pool_grid, 493.0 + m.extra_w)
    if windows { dg.set_pane_hint(&m.pool_grid, 494.0 + m.extra_w) }
    dg.set_count_column(&m.pool_grid, 4usize)
    dg.set_footer_label(&m.pool_grid, "Count")
    dg.show_sort(&m.pool_grid, 5usize, true)
    // round 15: the live pool grid centres its Edition and Color columns
    if windows {
        m.pool_grid.aligns[5usize] = 2u8
        m.pool_grid.aligns[6usize] = 2u8
        m.pool_grid.aligns[8usize] = 2u8
    }
    // v3 opens on the first group row: the arrow in the indicator, the dotted rectangle, "1 of n"
    m.pool_grid.has_position = true
    m.pool_grid.position = 0usize
    let (cs, cs_error) = coll_specs(a)
    if cs_error != ok { ret cs_error }
    // Windows light: v3's footer fills the 12 px column beyond Sell at (it has a sum, too narrow to draw)
    if windows && m.light {
        cs[8usize].summary = 2
        cs[8usize].summary_kind = grp.SummaryKind.Sum
    }
    var events = dg.no_events()
    events.custom_cell = coll_cell
    let (g2, g2_error) = dg.create(a, &m.coll, &m.coll_group, cs, events, 20000u64)
    if g2_error != ok { ret g2_error }
    m.coll_grid = g2
    var look = gl.v3()
    look.footer_band = gl.rgb(0xC0DCC0u32)
    // the collection grid's frame (live capture): lighter top, darker left, white rows inside
    look.ring_top_o = gl.rgb(0xBABDC1u32)
    look.ring_top_i = gl.rgb(0xBFC2C6u32)
    look.ring_left_o = gl.rgb(0x878B93u32)
    look.ring_left_i = gl.rgb(0xEAEAECu32)
    look.ring_bottom = gl.rgb(0xCACCCFu32)
    look.footer_edges = true
    look.foot_pale = true
    if windows { look.hthumb_adj = 0.0 - 1.0 }
    look.soft_a0 = 0.75
    look.soft_x0 = 183.0
    look.soft_slope = 0.0 - 0.0005
    // round 13: the position field's foot row (live main window)
    if windows {
        look.ring_model = 2u8
        look.ring_gy = 221.0
        look.ring_w = 497.0 + m.extra_w
        look.ring_h = 242.0
        look.ring_foot = true
        look.ring_rows = true
    }
    // round 43: the light grid is drawn as the true 1:1 captures of v3 have it
    if windows && m.light { look.crisp = true }
    dg.set_look(&m.coll_grid, look)
    dg.set_row_ink(&m.coll_grid, mem.cast[*void](m), coll_ink)
    dg.set_footer_label(&m.coll_grid, "Rows")
    dg.set_grid_lines(&m.coll_grid, dg.GridLines.Both)
    dg.set_immediate_edit(&m.coll_grid, true)
    dg.show_navigator(&m.coll_grid, true)
    dg.set_navigator_pictures(&m.coll_grid, navigator_pictures(), delphiimg.img_w(127usize))
    dg.set_sort_pictures(&m.coll_grid, sort_pictures(), delphiimg.img_w(6usize))
    dg.set_pane_hint(&m.coll_grid, 493.0 + m.extra_w)
    dg.show_sort(&m.coll_grid, 1usize, true)
    // v3 centres Edition, Qty and Used (the Alignment popup centre, aligns[origin] == 2)
    m.coll_grid.aligns[3usize] = 2u8
    m.coll_grid.aligns[4usize] = 2u8
    m.coll_grid.aligns[5usize] = 2u8
    let (ds, ds_error) = deck_specs(a)
    if ds_error != ok { ret ds_error }
    var deck_events = dg.no_events()
    deck_events.custom_cell = deck_cell
    let (g3, g3_error) = dg.create(a, &m.deck, &m.deck_group, ds, deck_events, 30000u64)
    if g3_error != ok { ret g3_error }
    m.deck_grid = g3
    var dlook = look
    if windows {
        dlook.ring_gy = 196.0
        dlook.ring_h = 217.0
    }
    dlook.footer_band = gl.rgb(0xFFFFDDu32)
    dlook.indicator_custom = true
    dg.set_look(&m.deck_grid, dlook)
    dg.set_row_ink(&m.deck_grid, mem.cast[*void](m), deck_ink)
    dg.set_footer_label(&m.deck_grid, "Lands: 2, Spells: 8, Creatures")
    if m.deck_empty {
        if !m.deck_new { dg.set_footer_label(&m.deck_grid, "(no decks opened)") }
        if m.deck_new { dg.set_footer_label(&m.deck_grid, "Lands: 0, Spells: 0, Creatures") }
        dg.set_empty_text(&m.deck_grid, "<No cards in deck. To create a new deck use File | Deck menu.>")
    }
    dg.set_grid_lines(&m.deck_grid, dg.GridLines.Both)
    dg.show_navigator(&m.deck_grid, true)
    dg.set_navigator_pictures(&m.deck_grid, navigator_pictures(), delphiimg.img_w(127usize))
    dg.set_sort_pictures(&m.deck_grid, sort_pictures(), delphiimg.img_w(6usize))
    dg.set_pane_hint(&m.deck_grid, 493.0 + m.extra_w)
    dg.show_sort(&m.deck_grid, 1usize, true)
    m.deck_grid.aligns[3usize] = 2u8
    m.deck_grid.aligns[4usize] = 2u8
    m.deck_grid.aligns[5usize] = 2u8
    m.deck_grid.aligns[6usize] = 2u8
    ret ok
}

// A grid at the width and height it has in the capture, on the form's face.
fn boxed(a: *mem.Arena, t: *const control.Theme, grid: *dg.Grid, w: f32, h: f32) -> (widget.Node, err) {
    let (body, body_error) = dg.build(a, grid, t, h + 25.0)
    if body_error != ok { ret (zero, body_error) }
    let (held, held_error) = mem.alloc[widget.Node](a, 1usize)
    if held_error != ok { ret (zero, held_error) }
    held[0usize] = body
    var wrap = looks.size_style(w, h)
    wrap.background = paint.Brush { Solid: style.color(t.tokens, .Background) }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, wrap, held[0usize..1usize]), ok)
}

// The Sort dialog's order pictures (ilDecker 162 and 163), Z to A then A to Z.
fn sort_pictures() -> [648]u32 {
    var out: [648]u32 = zero
    let za = delphiimg.img(6usize)
    let az = delphiimg.img(7usize)
    var j = 0usize
    while j < 324usize {
        out[j] = za[j]
        out[324usize + j] = az[j]
        j += 1usize
    }
    ret out
}
