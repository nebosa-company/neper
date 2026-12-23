// The look of the data grid as measured from the reference application (docs/grid-parity/tokens.json):
// metrics in logical pixels (physical at 100 % DPI) and colours. `e.ui.datagrid` reads one
// `Look` through `set_look`; `e.ui.collection` draws a table with its `TableLook` part. Both
// are plain data: a different application look is another `Look`, not another widget.
//
// Measured at 150 % DPI from the reference application, version 3.234 (the recordings are in docs/grid-parity):
// a row is 28.5 physical px (19), the header 32 (21), rows alternate #FFFFFF / #EFEFEF with no
// line between them, the selected row is #A6D2FF with a 1 px #83878B edge, a group row is
// #F0F0F0, the footer a #FFFFDD band with #E7EAEA summary cells, the frame #828790.
//
// ponytail: only what the recordings give is here; hover and pressed rows, the focus
// rectangle and unfocused-window selection colours wait for their recordings.

use e.fs
use e.io
use e.mem
use e.str
use e.fmt.png as png
use e.gfx.image
use e.gfx.geometry
use e.gfx.paint
use e.gfx.scene
use e.gfx.svg
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.looks_x85
use e.ui.winpx
use e.ui.widget

type Look = struct {
    on: bool,
    row_height: f32,
    header_height: f32,
    pad: f32,
    text_size: f32,
    header: paint.Color,
    header_hover: paint.Color,
    header_line: paint.Color,
    even: paint.Color,
    odd: paint.Color,
    selected: paint.Color,
    selected_line: paint.Color,
    line: paint.Color,
    group_row: paint.Color,
    footer_band: paint.Color,
    footer_cell: paint.Color,
    frame: paint.Color,
    track: paint.Color,
    thumb: paint.Color,
    scroll_width: f32,
    // looks2-grid2 (live 100 % capture, docs/ui/looks/ref/windows/main-window@1x.png): a group row's
    // label starts in the first column after the indicator, and carries no "(Count: n)"
    group_flat: bool,
    // looks4-e: no frame of its own (a dialog draws the grid's frame round it)
    frame_none: bool,
    // looks5-e: a dialog grid's lines (one crisp column line, its own row-foot pixels)
    dialog_lines: bool,
    // looks5-e: the two pixels at the foot of a grey and of a white row, when set
    foot_set: bool,
    // looks5-e: the foot pixels drift with the row's place down the grid (levels per 100 px, 1.0 as measured on the Shortcuts and top grids)
    foot_drift: f32,
    // looks5-e: a grid without the focus paints its selected row in this fill and edge (the Options grids), else as focused
    // looks5-e: a group row carries "(Count: n)" (the View > Group by captures; the main window's groups do not)
    group_counts: bool,
    // round 12: the group row focus rectangle drawn over the whole row (the pool grid of the main window shows no counts)
    group_rect: bool,
    // round 12: the current group row's focus rectangle is the solid one of the pointer states (hover grabs), not the dotted one
    group_solid: bool,
    // round 13: the vertical bar's track starts this far above the header (the main window's pool grid: over its group box) and its thumb is this long (0 = from the rows)
    bar_up: f32,
    thumb_len: f32,
    thumb_top: f32,
    // round 13: more one pixel marks (as `ring_marks`) stamped over the grid: the bar's part over the group box
    bar_marks: str,
    // round 13: the navigator row's horizontal thumb: its width and its start differ from the computed ones by these (px)
    hthumb_adj: f32,
    hthumb_dx: f32,
    hthumb_flat: bool,
    idle_on: bool,
    idle_fill: paint.Color,
    idle_edge: paint.Color,
    idle_top: paint.Color,
    foot_g1: paint.Color,
    foot_g2: paint.Color,
    foot_w1: paint.Color,
    foot_w2: paint.Color,
    // looks5-e: the TcxGrid's own 2 px frame (live capture, top grid of the main window): outer and inner line of the
    // top and left sides, one line at the bottom and the right; the lines differ a little with the grid's content
    ring: bool,
    ring_top_o: paint.Color,
    ring_top_i: paint.Color,
    ring_left_o: paint.Color,
    ring_left_i: paint.Color,
    ring_bottom: paint.Color,
    ring_right: paint.Color,
    // looks9-w1: the live footer's cells carry their own edge pixels (the green collection footer)
    footer_edges: bool,
    nav_rule: bool,
    // round 40: the pale edge pixels of the footer's first picture column and the indicator rule as the main window capture has them
    // (#BF, #E8EBEF, #C9E1CB; the grid capture of data_grid_bottom has #BC, #EBEEF2, #C7E0C8)
    foot_pale: bool,
    // looks9-w1: the column (1-based) whose cells never take the selection's fill (the collection grid's picture column)
    plain_col: usize,
    // looks9-w1: the column lines are a 1 px DCDCDC line at a fractional place: coverage soft_a0 at x = soft_x0 of the row, falling soft_slope per px (0 = the old ramp)
    soft_a0: f32,
    soft_x0: f32,
    soft_slope: f32,
    // looks9-w1: one pixel marks over the frame ring (the live ring's colours change along its length): "x y h rrggbb;...", from the grid's top-left
    ring_marks: str,
    // round 31: the Windows light frame drawn from the window's own gradient (not stamped): 0 off, 1 the top-grid palette of the live captures, 2 the main window's; ring_gy is the grid's top in window y (0 the pool grid, 221 the collection grid), ring_w and ring_h its size
    ring_model: u8,
    ring_gy: f32,
    ring_w: f32,
    ring_h: f32,
    // round 31: the frame's inner left line over the group box and header (rows 2 to ring_head_end, 0 none) and over a green footer band (ring_foot)
    ring_head_end: f32,
    ring_foot: bool,
    // round 31: the vertical bar's end over the frame: 1 the top grids' (rule rows under the bar, light top line), 2 the main window's; ring_thumb draws the thumb's part over the group box (1 the whole 17 px thumb, 2 a longer one)
    ring_bar: u8,
    ring_thumb: u8,
    // round 31: the right edge line over alternate rows (the collection grid has no bar: white rows lift it)
    ring_rows: bool,
    // round 43: the light grid as the true 1:1 capture of v3 draws it (one pixel rules, an inverting focus rectangle, no soft pairs); the
    // fits of the older knobs were made to the resampled captures and are not used when this is set
    crisp: bool,
    // round 46: pixels the crisp cell text stands lower (v3's dialog grids)
    cell_down: f32,
    // round 46: v3's dialog grid under the 1:1 look (the dialog bar with a white first pixel)
    dialog_grid: bool,
    // the application draws the indicator column's cells (a row picture beside the current-row arrow's place): custom_cell is asked for them
    indicator_custom: bool,
    // round 46: the hot header as the 1:1 capture draws it (its filter button's crisp bitmap, the caption placed from the capture)
    hot_crisp: bool,
    // round 46: the crisp navigator thumb's offset from the buttons' row (the collection grid's capture has it one pixel lower)
    hthumb_dy: f32
}

// A colour from 0xRRGGBB; under the Windows dark map (`style.set_windark`) the dark counterpart of a light literal.
fn rgb(value: u32) -> paint.Color {
    let r = (value >> 16u32) & 255u32
    let g = (value >> 8u32) & 255u32
    let b = value & 255u32
    if style.neperdark_active() {
        // a light fill or rule of the v3 grid (white, greys, pale tints) is a dark tint of itself on the Neper dark page
        if (r + g + b) / 3u32 >= 200u32 { ret style.hex_raw(((14u32 + r / 10u32) * 65536u32) + ((15u32 + g / 10u32) * 256u32) + (20u32 + b / 10u32)) }
        ret style.hex_raw(value)
    }
    if !style.windark_active() { ret style.hex_raw(value) }
    if r == g && g == b { ret style.hex(value) }
    if value == 0x0078D7u32 || value == 0xA6D2FFu32 { ret style.hex_raw(0x264F78u32) }
    if value == 0xD9EBF9u32 { ret style.hex_raw(0x3A3A3Au32) }
    if value == 0x99D1FFu32 { ret style.hex_raw(0x1F4668u32) }
    let mean = (r + g + b) / 3u32
    // a light tint (footer band, hover blues): the face's dark with a trace of the hue; a dark ink hue (blue, red, green
    // of a card's colour): the same hue lifted towards white so that it reads on #2B2B2B
    if mean >= 200u32 { ret style.hex_raw(((24u32 + r / 8u32) * 65536u32) + ((24u32 + g / 8u32) * 256u32) + (24u32 + b / 8u32)) }
    if mean <= 110u32 {
        let lift = 128u32
        ret style.hex_raw(((r + lift * 2u32) / 3u32) * 65536u32 + ((g + lift * 2u32) / 3u32) * 256u32 + (b + lift * 2u32) / 3u32)
    }
    ret style.hex_raw(value)
}

// A colour from 0xRRGGBB, exactly (a Windows dark value).
fn raw(value: u32) -> paint.Color {
    ret style.hex_raw(value)
}

// The reference application's grid.
fn v3() -> Look {
    ret Look {
        on: true,
        row_height: 19.0,
        header_height: 19.0,
        pad: 2.0,
        text_size: 11.0,
        header: rgb(0xFFFFFFu32),
        header_hover: rgb(0xD9EBF9u32),
        header_line: rgb(0xF7F7F7u32),
        even: rgb(0xFFFFFFu32),
        odd: rgb(0xEFEFEFu32),
        selected: rgb(0xA6D2FFu32),
        selected_line: rgb(0x83878Bu32),
        line: rgb(0xE5E5E5u32),
        group_row: rgb(0xF0F0F0u32),
        footer_band: rgb(0xFFFFDDu32),
        footer_cell: rgb(0xE7EAEAu32),
        frame: rgb(0x9599A0u32),
        track: rgb(0xF0F0F0u32),
        thumb: rgb(0x858585u32),
        scroll_width: 16.0,
        group_flat: true,
        frame_none: false,
        dialog_lines: false,
        foot_set: false,
        foot_drift: 0.0,
        group_counts: false,
        group_rect: false,
        group_solid: false,
        bar_up: 0.0,
        thumb_len: 0.0,
        thumb_top: 0.0 - 1.0,
        bar_marks: "",
        hthumb_adj: 0.0,
        hthumb_dx: 0.0,
        hthumb_flat: false,
        idle_on: false,
        idle_fill: rgb(0xD5E4EEu32),
        idle_edge: rgb(0xD9DFE3u32),
        idle_top: rgb(0xE5EEF4u32),
        foot_g1: rgb(0xE7E7E7u32),
        foot_g2: rgb(0xEBEBEBu32),
        foot_w1: rgb(0xF0F0F0u32),
        foot_w2: rgb(0xE5E5E5u32),
        ring: true,
        ring_top_o: rgb(0x8D9096u32),
        ring_top_i: rgb(0xC6C8CCu32),
        ring_left_o: rgb(0x9599A0u32),
        ring_left_i: rgb(0xDDDEDFu32),
        ring_bottom: rgb(0xB9BCC0u32),
        ring_right: rgb(0xB5B8BDu32),
        footer_edges: false,
        nav_rule: false,
        foot_pale: false,
        plain_col: 0usize,
        soft_a0: 0.0,
        soft_x0: 0.0,
        soft_slope: 0.0,
        ring_marks: "",
        ring_model: 0u8,
        ring_gy: 0.0,
        ring_w: 0.0,
        ring_h: 0.0,
        ring_head_end: 0.0,
        ring_foot: false,
        ring_bar: 0u8,
        ring_thumb: 0u8,
        ring_rows: false,
        crisp: false,
        cell_down: 0.0,
        dialog_grid: false,
        indicator_custom: false,
        hot_crisp: false,
        hthumb_dy: 0.0
    }
}

// The v3 grid under the Neper look's Dark palette: the same metrics, the surfaces and lines in the Neper dark
// tokens (page #12131A, header #1E2027, selection #34435F with the accent #B3C5FF as its edge, text from the theme).
// A footer band the application coloured itself keeps its hue, darkened; the stock yellow becomes a dark olive.
fn neper_dark_of(current: Look, base: Look) -> Look {
    var look = current
    look.header = rgb(0x1E2027u32)
    look.header_hover = rgb(0x2C3A4Fu32)
    look.header_line = rgb(0x32343Bu32)
    look.even = rgb(0x12131Au32)
    look.odd = rgb(0x1A1C23u32)
    look.selected = rgb(0x34435Fu32)
    look.selected_line = raw(0xB3C5FFu32)
    look.line = rgb(0x363840u32)
    look.group_row = rgb(0x22242Bu32)
    look.footer_cell = rgb(0x24262Du32)
    look.frame = rgb(0x6B6F7Au32)
    look.track = rgb(0x1E2027u32)
    look.thumb = rgb(0x7D818Cu32)
    look.footer_band = rgb(0x3A3920u32)
    let stock = rgb(0xFFFFDDu32)
    let off = base.footer_band.red - stock.red + base.footer_band.green - stock.green + base.footer_band.blue - stock.blue
    if off > 0.01 || off < 0.0 - 0.01 {
        look.footer_band = style.mix(base.footer_band, rgb(0x12131Au32), 0.65)
    }
    ret look
}

// (round 7) The Windows 11 dark grid: the same metrics, rows #2B2B2B / #262626, header #333333, selection #264F78,
// group rows #2F2F2F, a footer of dark panels, the scroll bar's #2B2B2B track with a #8A8A8A thumb.
fn v3_dark() -> Look {
    var look = v3()
    // (round 10) the native Windows 11 dark list view (ref/windows-native/dark/listview-*): header #191919 with a #636363
    // separator, frame #828790, selected focused row #1A364D under a #0078D4 dotted edge, unfocused selection #1B1B1B
    // (edge #131313), body column lines #414141, track #171717 with a #858585 thumb. Rows: the gallery's list is #202020
    // and its alternating notify-customdraw rows #2B2B2B (app-chosen colours, not the theme's), which v3's stripes take.
    // Hover over a header is pixel-identical to rest in the capture, so header_hover is a guess; the pressed header
    // (#838383) is drawn in collection.e.
    look.header = raw(0x191919u32)
    look.header_hover = raw(0x2B2B2Bu32)
    look.header_line = raw(0x636363u32)
    look.even = raw(0x202020u32)
    look.odd = raw(0x2B2B2Bu32)
    look.selected = raw(0x1A364Du32)
    look.selected_line = raw(0x0078D4u32)
    look.line = raw(0x414141u32)
    look.group_row = raw(0x2F2F2Fu32)
    look.footer_band = raw(0x2F2F2Fu32)
    look.footer_cell = raw(0x383838u32)
    look.frame = raw(0x828790u32)
    look.track = raw(0x171717u32)
    look.thumb = raw(0x858585u32)
    look.idle_fill = raw(0x1B1B1Bu32)
    look.idle_edge = raw(0x131313u32)
    look.idle_top = raw(0x1B1B1Bu32)
    ret look
}

// The ink v3 draws a card's row in, by the card's colour letter (`card_color.pas`, GetForegroundColor):
// W dirty white, U blue, B black, R red, G green, M multicolour orange, N colourless grey.
fn card_ink(letter: u8) -> (paint.Color, bool) {
    if letter == 87u8 { ret (looks_x85.lift_dark(rgb(0x646464u32)), true) }
    if letter == 85u8 { ret (looks_x85.lift_dark(rgb(0x0000FFu32)), true) }
    if letter == 66u8 { ret (looks_x85.lift_dark(rgb(0x000000u32)), true) }
    if letter == 82u8 { ret (looks_x85.lift_dark(rgb(0xFF0000u32)), true) }
    if letter == 71u8 { ret (looks_x85.lift_dark(rgb(0x008000u32)), true) }
    if letter == 77u8 { ret (looks_x85.lift_dark(rgb(0xFF5F11u32)), true) }
    if letter == 78u8 { ret (looks_x85.lift_dark(rgb(0x858585u32)), true) }
    ret (rgb(0x000000u32), false)
}

// The theme's own look: `on` false, nothing overridden.
fn theme() -> Look {
    var look: Look = zero
    ret look
}

// ---- small marks the grid draws itself (the favourite star, the navigator's arrows) --------

type Shape = enum u8 { StarOutline, StarFilled, Left, Right, FirstBar, LastBar, UpOutline, PlusBox, MinusBox, DoubleLeft, DoubleRight, ArrowDown, ArrowUp, Check, ListGlyph, Minus, ArrowLong, DotLine, DotEdges, TreePlus, TreeMinus, TreeBox, Pixels, DotsSoft, DotsSoftLeft, SelDots, GroupRect, ChipRing, TreeFocus, FocusInvert, PixelsA, TreeLines, PixelsRaw, Expander, SortArrow, Equals, RowArrow, CheckBox, Poly, Triangle, Radio }

type Mark = struct { arena: *mem.Arena, color: paint.Color, inner: paint.Color, shape: Shape, pix: str, cols: usize, skip: usize }

fn mark_measure(ctx: *void, limits: ui_layout.Constraints) -> geometry.Size {
    ret geometry.Size { width: 0.0, height: 0.0 }
}

// A five-point star about (cx, cy): outer radius `r`, the inner one 0.382 of it.
fn star_path(a: *mem.Arena, cx: f32, cy: f32, r: f32) -> (geometry.Path, err) {
    let (pb, pb_error) = geometry.path_builder(a, 12usize, 12usize)
    if pb_error != ok { ret (zero, pb_error) }
    var builder = pb
    let ri = r * 0.382
    try geometry.move_to(&builder, geometry.Point { x: cx, y: cy - r })
    try geometry.line_to(&builder, geometry.Point { x: cx + ri * 0.5878, y: cy - ri * 0.8090 })
    try geometry.line_to(&builder, geometry.Point { x: cx + r * 0.9511, y: cy - r * 0.3090 })
    try geometry.line_to(&builder, geometry.Point { x: cx + ri * 0.9511, y: cy + ri * 0.3090 })
    try geometry.line_to(&builder, geometry.Point { x: cx + r * 0.5878, y: cy + r * 0.8090 })
    try geometry.line_to(&builder, geometry.Point { x: cx, y: cy + ri })
    try geometry.line_to(&builder, geometry.Point { x: cx - r * 0.5878, y: cy + r * 0.8090 })
    try geometry.line_to(&builder, geometry.Point { x: cx - ri * 0.9511, y: cy + ri * 0.3090 })
    try geometry.line_to(&builder, geometry.Point { x: cx - r * 0.9511, y: cy - r * 0.3090 })
    try geometry.line_to(&builder, geometry.Point { x: cx - ri * 0.5878, y: cy - ri * 0.8090 })
    try geometry.close_path(&builder)
    ret (geometry.finish(&builder), ok)
}

fn triangle_path(a: *mem.Arena, x0: f32, y0: f32, x1: f32, y1: f32, left: bool) -> (geometry.Path, err) {
    let (pb, pb_error) = geometry.path_builder(a, 4usize, 4usize)
    if pb_error != ok { ret (zero, pb_error) }
    var builder = pb
    let ym = (y0 + y1) * 0.5
    if left {
        try geometry.move_to(&builder, geometry.Point { x: x1, y: y0 })
        try geometry.line_to(&builder, geometry.Point { x: x0, y: ym })
        try geometry.line_to(&builder, geometry.Point { x: x1, y: y1 })
    } else {
        try geometry.move_to(&builder, geometry.Point { x: x0, y: y0 })
        try geometry.line_to(&builder, geometry.Point { x: x1, y: ym })
        try geometry.line_to(&builder, geometry.Point { x: x0, y: y1 })
    }
    try geometry.close_path(&builder)
    ret (geometry.finish(&builder), ok)
}

fn bar_path(a: *mem.Arena, x0: f32, y0: f32, x1: f32, y1: f32) -> (geometry.Path, err) {
    let (pb, pb_error) = geometry.path_builder(a, 5usize, 5usize)
    if pb_error != ok { ret (zero, pb_error) }
    var builder = pb
    try geometry.move_to(&builder, geometry.Point { x: x0, y: y0 })
    try geometry.line_to(&builder, geometry.Point { x: x1, y: y0 })
    try geometry.line_to(&builder, geometry.Point { x: x1, y: y1 })
    try geometry.line_to(&builder, geometry.Point { x: x0, y: y1 })
    try geometry.close_path(&builder)
    ret (geometry.finish(&builder), ok)
}

fn mark_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let m = mem.cast[*Mark](ctx)
    let cx = area.x + area.width * 0.5
    let cy = area.y + area.height * 0.5
    var side = area.width
    if area.height < side { side = area.height }
    if m.shape == Shape.TreePlus || m.shape == Shape.TreeMinus || m.shape == Shape.TreeBox { ret tree_mark_paint(m, b, area) }
    if m.shape == Shape.Pixels || m.shape == Shape.PixelsA || m.shape == Shape.PixelsRaw { ret pixels_paint(m, b, area) }
    if m.shape == Shape.Expander { ret expander_paint(m, b, area) }
    if m.shape == Shape.SortArrow { ret sort_arrow_paint(m, b, area) }
    if m.shape == Shape.Equals { ret equals_paint(m, b, area) }
    if m.shape == Shape.Triangle { ret scroll_arrow_paint(m, b, area) }
    if m.shape == Shape.Radio { ret radio_paint(m, b, area) }
    if m.shape == Shape.CheckBox { ret check_box_paint(m, b, area) }
    if m.shape == Shape.RowArrow { ret row_arrow_paint(m, b, area) }
    if m.shape == Shape.Poly { ret poly_paint(m, b, area) }
    if m.shape == Shape.TreeLines { ret tree_lines_paint(m, b, area) }
    if m.shape == Shape.DotsSoft || m.shape == Shape.DotsSoftLeft { ret dots_soft_paint(m, b, area) }
    if m.shape == Shape.SelDots { ret sel_dots_paint(m, b, area) }
    if m.shape == Shape.TreeFocus { ret tree_focus_paint(m, b, area) }
    if m.shape == Shape.FocusInvert { ret focus_invert_paint(m, b, area) }
    if m.shape == Shape.GroupRect { ret group_rect_paint(m, b, area) }
    if m.shape == Shape.ChipRing { ret chip_ring_paint(m, b, area) }
    if m.shape == Shape.StarOutline || m.shape == Shape.StarFilled {
        let (outer, outer_error) = star_path(m.arena, cx, cy, side * 0.5)
        if outer_error != ok { ret outer_error }
        try scene.push(b, scene.Command { FillPath: scene.FillPath { path: outer, brush: paint.Brush { Solid: m.color } } })
        if m.shape == Shape.StarOutline {
            let (hole, hole_error) = star_path(m.arena, cx, cy, side * 0.5 * 0.6)
            if hole_error != ok { ret hole_error }
            try scene.push(b, scene.Command { FillPath: scene.FillPath { path: hole, brush: paint.Brush { Solid: m.inner } } })
        }
        ret ok
    }
    if m.shape == Shape.ListGlyph {
        // v3's customization glyph: four short rows, a dot and a line each, in the header's blue-grey
        var row_at: f32 = 0.0
        while row_at < 4.0 {
            let ry = area.y + area.height * (0.14 + 0.24 * row_at)
            try winpx.fill(b, area.x, ry, area.width * 0.2, area.height * 0.12, m.color)
            try winpx.fill(b, area.x + area.width * 0.35, ry, area.width * 0.65, area.height * 0.12, m.inner)
            row_at += 1.0
        }
        ret ok
    }
    if m.shape == Shape.ArrowLong {
        // v3's editing indicator: a shaft with a solid head, pointing right
        try winpx.fill(b, area.x, area.y + area.height * 0.38, area.width * 0.62, area.height * 0.24, m.color)
        let (apb, apb_error) = geometry.path_builder(m.arena, 4usize, 4usize)
        if apb_error != ok { ret apb_error }
        var ab = apb
        try geometry.move_to(&ab, geometry.Point { x: area.x + area.width * 0.55, y: area.y })
        try geometry.line_to(&ab, geometry.Point { x: area.x + area.width, y: area.y + area.height * 0.5 })
        try geometry.line_to(&ab, geometry.Point { x: area.x + area.width * 0.55, y: area.y + area.height })
        try geometry.close_path(&ab)
        try scene.push(b, scene.Command { FillPath: scene.FillPath { path: geometry.finish(&ab), brush: paint.Brush { Solid: m.color } } })
        ret ok
    }
    if m.shape == Shape.DotLine || m.shape == Shape.DotEdges {
        // v3's dotted focus rectangle of a group row: 1 px dots every 2 px along the top and bottom
        // edges (DotEdges also its left and right ends)
        var dx: f32 = 0.0
        while dx < area.width {
            try winpx.fill(b, area.x + dx, area.y, 1.0, 1.0, m.color)
            try winpx.fill(b, area.x + dx, area.y + area.height - 1.0, 1.0, 1.0, m.color)
            dx += 2.0
        }
        if m.shape == Shape.DotEdges {
            var dy: f32 = 0.0
            while dy < area.height {
                try winpx.fill(b, area.x, area.y + dy, 1.0, 1.0, m.color)
                dy += 2.0
            }
        }
        ret ok
    }
    if m.shape == Shape.Minus {
        try winpx.fill(b, area.x, area.y + area.height * 0.4, area.width, area.height * 0.2, m.color)
        ret ok
    }
    if m.shape == Shape.Check {
        let (cpb, cpb_error) = geometry.path_builder(m.arena, 8usize, 8usize)
        if cpb_error != ok { ret cpb_error }
        var cb = cpb
        let cx0 = area.x
        let cy0 = area.y
        let cw = area.width
        let ch = area.height
        try geometry.move_to(&cb, geometry.Point { x: cx0, y: cy0 + ch * 0.55 })
        try geometry.line_to(&cb, geometry.Point { x: cx0 + cw * 0.18, y: cy0 + ch * 0.4 })
        try geometry.line_to(&cb, geometry.Point { x: cx0 + cw * 0.4, y: cy0 + ch * 0.62 })
        try geometry.line_to(&cb, geometry.Point { x: cx0 + cw * 0.82, y: cy0 + ch * 0.1 })
        try geometry.line_to(&cb, geometry.Point { x: cx0 + cw, y: cy0 + ch * 0.28 })
        try geometry.line_to(&cb, geometry.Point { x: cx0 + cw * 0.4, y: cy0 + ch })
        try geometry.close_path(&cb)
        try scene.push(b, scene.Command { FillPath: scene.FillPath { path: geometry.finish(&cb), brush: paint.Brush { Solid: m.color } } })
        ret ok
    }
    if m.shape == Shape.ArrowDown || m.shape == Shape.ArrowUp {
        // v3's drop marker: a fat arrow, black outline, `color` fill (bright green)
        var pass = 0usize
        while pass < 2usize {
            var inset: f32 = 0.0
            var brush = paint.rgba(0.0, 0.0, 0.0, 1.0)
            if pass == 1usize {
                inset = 1.0
                brush = m.color
            }
            let w = area.width - 2.0 * inset
            let h = area.height - 2.0 * inset
            let left = area.x + inset
            var top = area.y + inset
            var tip = top + h
            var neck = top + h * 0.5
            if m.shape == Shape.ArrowUp {
                tip = top
                top = top + h
                neck = tip + h * 0.5
            }
            let (pb, pb_error) = geometry.path_builder(m.arena, 8usize, 8usize)
            if pb_error != ok { ret pb_error }
            var builder = pb
            try geometry.move_to(&builder, geometry.Point { x: left + w * 0.3, y: top })
            try geometry.line_to(&builder, geometry.Point { x: left + w * 0.7, y: top })
            try geometry.line_to(&builder, geometry.Point { x: left + w * 0.7, y: neck })
            try geometry.line_to(&builder, geometry.Point { x: left + w, y: neck })
            try geometry.line_to(&builder, geometry.Point { x: left + w * 0.5, y: tip })
            try geometry.line_to(&builder, geometry.Point { x: left, y: neck })
            try geometry.line_to(&builder, geometry.Point { x: left + w * 0.3, y: neck })
            try geometry.close_path(&builder)
            try scene.push(b, scene.Command { FillPath: scene.FillPath { path: geometry.finish(&builder), brush: paint.Brush { Solid: brush } } })
            pass += 1usize
        }
        ret ok
    }
    let x0 = area.x
    let x1 = area.x + area.width
    let y0 = area.y
    let y1 = area.y + area.height
    let bar = area.width * 0.18
    if m.shape == Shape.PlusBox || m.shape == Shape.MinusBox {
        // the group row's expander: a framed square with a plus (collapsed) or a minus (open)
        let (frame, frame_error) = bar_path(m.arena, x0, y0, x1, y1)
        if frame_error != ok { ret frame_error }
        try scene.push(b, scene.Command { FillPath: scene.FillPath { path: frame, brush: paint.Brush { Solid: m.color } } })
        let (fill, fill_error) = bar_path(m.arena, x0 + 1.0, y0 + 1.0, x1 - 1.0, y1 - 1.0)
        if fill_error != ok { ret fill_error }
        try scene.push(b, scene.Command { FillPath: scene.FillPath { path: fill, brush: paint.Brush { Solid: m.inner } } })
        let (dash, dash_error) = bar_path(m.arena, x0 + 2.5, cy - 0.5, x1 - 2.5, cy + 0.5)
        if dash_error != ok { ret dash_error }
        try scene.push(b, scene.Command { FillPath: scene.FillPath { path: dash, brush: paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 1.0) } } })
        if m.shape == Shape.MinusBox { ret ok }
        let (upright, upright_error) = bar_path(m.arena, cx - 0.5, y0 + 2.5, cx + 0.5, y1 - 2.5)
        if upright_error != ok { ret upright_error }
        ret scene.push(b, scene.Command { FillPath: scene.FillPath { path: upright, brush: paint.Brush { Solid: paint.rgba(0.0, 0.0, 0.0, 1.0) } } })
    }
    if m.shape == Shape.UpOutline {
        // an outlined triangle, the sort direction mark of a group chip
        let (pb, pb_error) = geometry.path_builder(m.arena, 4usize, 4usize)
        if pb_error != ok { ret pb_error }
        var outer = pb
        try geometry.move_to(&outer, geometry.Point { x: cx, y: y0 })
        try geometry.line_to(&outer, geometry.Point { x: x1, y: y1 })
        try geometry.line_to(&outer, geometry.Point { x: x0, y: y1 })
        try geometry.close_path(&outer)
        try scene.push(b, scene.Command { FillPath: scene.FillPath { path: geometry.finish(&outer), brush: paint.Brush { Solid: m.color } } })
        let (qb, qb_error) = geometry.path_builder(m.arena, 4usize, 4usize)
        if qb_error != ok { ret qb_error }
        var hole = qb
        let w = area.width * 0.22
        let h = area.height * 0.26
        try geometry.move_to(&hole, geometry.Point { x: cx, y: y0 + h })
        try geometry.line_to(&hole, geometry.Point { x: x1 - w, y: y1 - h * 0.45 })
        try geometry.line_to(&hole, geometry.Point { x: x0 + w, y: y1 - h * 0.45 })
        try geometry.close_path(&hole)
        ret scene.push(b, scene.Command { FillPath: scene.FillPath { path: geometry.finish(&hole), brush: paint.Brush { Solid: m.inner } } })
    }
    if m.shape == Shape.DoubleLeft || m.shape == Shape.DoubleRight {
        let half = area.width * 0.5
        let left_side = m.shape == Shape.DoubleLeft
        let (first_tri, first_error) = triangle_path(m.arena, x0, y0, x0 + half, y1, left_side)
        if first_error != ok { ret first_error }
        try scene.push(b, scene.Command { FillPath: scene.FillPath { path: first_tri, brush: paint.Brush { Solid: m.color } } })
        let (second_tri, second_error) = triangle_path(m.arena, x0 + half, y0, x1, y1, left_side)
        if second_error != ok { ret second_error }
        ret scene.push(b, scene.Command { FillPath: scene.FillPath { path: second_tri, brush: paint.Brush { Solid: m.color } } })
    }
    if m.shape == Shape.Left || m.shape == Shape.Right {
        let (tri, tri_error) = triangle_path(m.arena, x0, y0, x1, y1, m.shape == Shape.Left)
        if tri_error != ok { ret tri_error }
        ret scene.push(b, scene.Command { FillPath: scene.FillPath { path: tri, brush: paint.Brush { Solid: m.color } } })
    }
    if m.shape == Shape.FirstBar {
        let (stem, stem_error) = bar_path(m.arena, x0, y0, x0 + bar, y1)
        if stem_error != ok { ret stem_error }
        try scene.push(b, scene.Command { FillPath: scene.FillPath { path: stem, brush: paint.Brush { Solid: m.color } } })
        let (tri, tri_error) = triangle_path(m.arena, x0 + bar * 1.6, y0, x1, y1, true)
        if tri_error != ok { ret tri_error }
        ret scene.push(b, scene.Command { FillPath: scene.FillPath { path: tri, brush: paint.Brush { Solid: m.color } } })
    }
    let (stem, stem_error) = bar_path(m.arena, x1 - bar, y0, x1, y1)
    if stem_error != ok { ret stem_error }
    try scene.push(b, scene.Command { FillPath: scene.FillPath { path: stem, brush: paint.Brush { Solid: m.color } } })
    let (tri, tri_error) = triangle_path(m.arena, x0, y0, x1 - bar * 1.6, y1, false)
    if tri_error != ok { ret tri_error }
    ret scene.push(b, scene.Command { FillPath: scene.FillPath { path: tri, brush: paint.Brush { Solid: m.color } } })
}

// A mark `width` by `height` in `color` (a star's hole in `inner`).
fn mark(a: *mem.Arena, shape: Shape, color: paint.Color, inner: paint.Color, width: f32, height: f32) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: color, inner: inner, shape: shape, pix: "", cols: 0usize, skip: 0usize }
    var size = style.defaults()
    size.width = style.Length { Px: width }
    size.height = style.Length { Px: height }
    size.min_width = style.Length { Px: width }
    size.min_height = style.Length { Px: height }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// ---- pictures from the reference application's data folder ---------------------------------------------

error BadPicture

fn ends_with_bmp(path: str) -> bool {
    if path.len < 4usize { ret false }
    let n = path.len
    ret (path[n - 3usize] == 98u8 || path[n - 3usize] == 66u8) && (path[n - 2usize] == 109u8 || path[n - 2usize] == 77u8) && (path[n - 1usize] == 112u8 || path[n - 1usize] == 80u8)
}

fn le32(b: []const u8, at: usize) -> u32 {
    ret u32(b[at]) | (u32(b[at + 1usize]) << 8u32) | (u32(b[at + 2usize]) << 16u32) | (u32(b[at + 3usize]) << 24u32)
}

// An uncompressed 24-bit Windows bitmap (what v3's legality letters are) as straight RGBA.
fn bmp24(a: *mem.Arena, bytes: []const u8) -> (image.ConstImage, err) {
    if bytes.len < 54usize || bytes[0usize] != 66u8 || bytes[1usize] != 77u8 { ret (zero, BadPicture) }
    let data_at = usize(le32(bytes, 10usize))
    let width = usize(le32(bytes, 18usize))
    let height_raw = le32(bytes, 22usize)
    var height = usize(height_raw)
    var bottom_up = true
    if height_raw >= 2147483648u32 {
        height = usize(0u32 - height_raw)
        bottom_up = false
    }
    let bits = u32(bytes[28usize]) | (u32(bytes[29usize]) << 8u32)
    if bits != 24u32 || le32(bytes, 30usize) != 0u32 || width == 0usize || height == 0usize || width > 4096usize || height > 4096usize { ret (zero, BadPicture) }
    let stride_in = ((width * 3usize + 3usize) / 4usize) * 4usize
    if data_at + stride_in * height > bytes.len { ret (zero, BadPicture) }
    let (px, px_error) = mem.alloc[u8](a, width * height * 4usize)
    if px_error != ok { ret (zero, px_error) }
    var y = 0usize
    while y < height {
        var src_row = y
        if bottom_up { src_row = height - 1usize - y }
        var x = 0usize
        while x < width {
            let from = data_at + src_row * stride_in + x * 3usize
            let to = (y * width + x) * 4usize
            px[to] = bytes[from + 2usize]
            px[to + 1usize] = bytes[from + 1usize]
            px[to + 2usize] = bytes[from]
            px[to + 3usize] = 255u8
            x += 1usize
        }
        y += 1usize
    }
    let (view, view_error) = image.make_const(px, u32(width), u32(height), width * 4usize, .Rgba8, .Straight)
    if view_error != ok { ret (zero, BadPicture) }
    ret (view, ok)
}

// One .png or .bmp file decoded and uploaded to the renderer (`a` may be reset afterwards).
fn load_picture(a: *mem.Arena, r: *scene.Renderer, path: str) -> (scene.TextureId, err) {
    let (bytes, read_error) = fs.read_file(a, path, 1048576usize)
    if read_error != ok { ret (zero, read_error) }
    if ends_with_bmp(path) {
        let (bitmap, bitmap_error) = bmp24(a, bytes)
        if bitmap_error != ok { ret (zero, BadPicture) }
        let (bitmap_texture, bitmap_upload_error) = scene.upload_image(r, bitmap)
        ret (bitmap_texture, bitmap_upload_error)
    }
    var state: io.SliceReader = zero
    state.data = bytes
    state.off = 0usize
    let (decoded, decode_error) = png.decode(a, io.slice_reader(&state), png.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64, verify_crc: true })
    if decode_error != ok { ret (zero, BadPicture) }
    let (view, view_error) = image.make_const(decoded.pixels, decoded.width, decoded.height, decoded.stride, decoded.format, decoded.alpha)
    if view_error != ok { ret (zero, BadPicture) }
    let (texture, upload_error) = scene.upload_image(r, view)
    ret (texture, upload_error)
}

// ---- vector pictures (the reference application's symbols are SVG) -------------------------------------------

type SvgMark = struct { arena: *mem.Arena, text: str, color: paint.Color }

fn svg_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let m = mem.cast[*SvgMark](ctx)
    ret svg.draw(m.arena, b, m.text, area, m.color)
}

// An SVG document drawn into a `width` by `height` box; `text` must stay valid while the node
// is in the tree (a malformed document draws nothing).
fn svg_mark(a: *mem.Arena, text: str, color: paint.Color, width: f32, height: f32) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[SvgMark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = SvgMark { arena: a, text: text, color: color }
    var size = style.defaults()
    size.width = style.Length { Px: width }
    size.height = style.Length { Px: height }
    size.min_width = style.Length { Px: width }
    size.min_height = style.Length { Px: height }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: svg_paint, state: widget.bytes_of[SvgMark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// ---- vector pictures fitted to their ink ----------------------------------------------------
//
// A symbol's drawing sits inside a viewBox with a margin that differs from symbol to
// symbol, but v3 shows each at the size of its row. `svg_fit_mark` measures the drawing extent
// (the points of its path data, control points included) and scales it so that extent fills
// the box.

type Ink = struct { x0: f32, y0: f32, x1: f32, y1: f32, any: bool }

fn ink_add(b: *Ink, x: f32, y: f32) {
    if !b.any {
        b.x0 = x
        b.x1 = x
        b.y0 = y
        b.y1 = y
        b.any = true
        ret
    }
    if x < b.x0 { b.x0 = x }
    if x > b.x1 { b.x1 = x }
    if y < b.y0 { b.y0 = y }
    if y > b.y1 { b.y1 = y }
}

fn is_digit(c: u8) -> bool { ret c >= 48u8 && c <= 57u8 }

fn is_sep(c: u8) -> bool { ret c == 32u8 || c == 44u8 || c == 10u8 || c == 13u8 || c == 9u8 }

// SVG numbers feed geometry directly, so an infinity or NaN is not useful ink.
fn svg_finite(v: f32) -> bool { ret v - v == 0.0 }

// Skips separators, then reads one number; false when none follows.
fn num_at(d: str, at: *usize, out: *f32) -> bool {
    var i = *at
    while i < d.len && is_sep(d[i]) { i += 1usize }
    if i >= d.len { ret false }
    var negative = false
    if d[i] == 45u8 {
        negative = true
        i += 1usize
    } else if d[i] == 43u8 {
        i += 1usize
    }
    var whole: f32 = 0.0
    var any = false
    while i < d.len && is_digit(d[i]) {
        whole = whole * 10.0 + f32(d[i] - 48u8)
        if !svg_finite(whole) { ret false }
        i += 1usize
        any = true
    }
    if i < d.len && d[i] == 46u8 {
        i += 1usize
        var scale: f32 = 0.1
        while i < d.len && is_digit(d[i]) {
            whole += f32(d[i] - 48u8) * scale
            scale = scale * 0.1
            i += 1usize
            any = true
        }
    }
    if !any { ret false }
    if i < d.len && (d[i] == 101u8 || d[i] == 69u8) {
        var j = i + 1usize
        var exp_negative = false
        if j < d.len && (d[j] == 45u8 || d[j] == 43u8) {
            exp_negative = d[j] == 45u8
            j += 1usize
        }
        var e: i32 = 0
        var has_e = false
        while j < d.len && is_digit(d[j]) {
            let exp_digit = i32(d[j] - 48u8)
            // 400 is a fixed upper bound on subsequent f32 scaling work.
            if e > 40i32 || (e == 40i32 && exp_digit > 0i32) { ret false }
            e = e * 10i32 + exp_digit
            j += 1usize
            has_e = true
        }
        if has_e {
            var k: i32 = 0
            while k < e {
                if exp_negative { whole = whole * 0.1 } else { whole = whole * 10.0 }
                if !svg_finite(whole) { ret false }
                k += 1
            }
            i = j
        }
    }
    if negative { whole = 0.0 - whole }
    *at = i
    *out = whole
    ret true
}

fn flag_at(d: str, at: *usize) -> bool {
    var i = *at
    while i < d.len && is_sep(d[i]) { i += 1usize }
    if i >= d.len || (d[i] != 48u8 && d[i] != 49u8) { ret false }
    *at = i + 1usize
    ret true
}

// The extent of one path data string.
fn path_ink(d: str, b: *Ink) {
    var i = 0usize
    var cx: f32 = 0.0
    var cy: f32 = 0.0
    var sx: f32 = 0.0
    var sy: f32 = 0.0
    var cmd: u8 = 0u8
    var guard = 0usize
    while i < d.len && guard < 40000usize {
        guard += 1usize
        while i < d.len && is_sep(d[i]) { i += 1usize }
        if i >= d.len { break }
        let c = d[i]
        if (c >= 65u8 && c <= 90u8) || (c >= 97u8 && c <= 122u8) {
            cmd = c
            i += 1usize
            if c == 90u8 || c == 122u8 {
                cx = sx
                cy = sy
                continue
            }
        }
        let relative = cmd >= 97u8
        var upper = cmd
        if relative { upper = cmd - 32u8 }
        var p1: f32 = 0.0
        var p2: f32 = 0.0
        var p3: f32 = 0.0
        var p4: f32 = 0.0
        var p5: f32 = 0.0
        var p6: f32 = 0.0
        var ox: f32 = 0.0
        var oy: f32 = 0.0
        if relative {
            ox = cx
            oy = cy
        }
        if upper == 72u8 {
            if !num_at(d, &i, &p1) { break }
            cx = ox + p1
            ink_add(b, cx, cy)
        } else if upper == 86u8 {
            if !num_at(d, &i, &p1) { break }
            cy = oy + p1
            ink_add(b, cx, cy)
        } else if upper == 77u8 || upper == 76u8 || upper == 84u8 {
            if !num_at(d, &i, &p1) || !num_at(d, &i, &p2) { break }
            cx = ox + p1
            cy = oy + p2
            if upper == 77u8 {
                sx = cx
                sy = cy
                if relative { cmd = 108u8 } else { cmd = 76u8 }
            }
            ink_add(b, cx, cy)
        } else if upper == 67u8 {
            if !num_at(d, &i, &p1) || !num_at(d, &i, &p2) || !num_at(d, &i, &p3) || !num_at(d, &i, &p4) || !num_at(d, &i, &p5) || !num_at(d, &i, &p6) { break }
            ink_add(b, ox + p1, oy + p2)
            ink_add(b, ox + p3, oy + p4)
            cx = ox + p5
            cy = oy + p6
            ink_add(b, cx, cy)
        } else if upper == 83u8 || upper == 81u8 {
            if !num_at(d, &i, &p1) || !num_at(d, &i, &p2) || !num_at(d, &i, &p3) || !num_at(d, &i, &p4) { break }
            ink_add(b, ox + p1, oy + p2)
            cx = ox + p3
            cy = oy + p4
            ink_add(b, cx, cy)
        } else if upper == 65u8 {
            // rx ry rotation large-arc sweep x y
            if !num_at(d, &i, &p1) || !num_at(d, &i, &p2) || !num_at(d, &i, &p3) { break }
            if !flag_at(d, &i) || !flag_at(d, &i) { break }
            if !num_at(d, &i, &p5) || !num_at(d, &i, &p6) { break }
            cx = ox + p5
            cy = oy + p6
            ink_add(b, cx, cy)
        } else {
            break
        }
    }
}

// The value of the first ` name="..."` at or after `from` (and where it ended).
fn attr_value(text: str, name: str, from: usize) -> (str, usize, bool) {
    var i = from
    while i + name.len + 2usize < text.len {
        var hit = text[i] == 32u8
        var k = 0usize
        while hit && k < name.len {
            if text[i + 1usize + k] != name[k] { hit = false }
            k += 1usize
        }
        if hit && i + name.len + 2usize < text.len && text[i + 1usize + name.len] == 61u8 && text[i + 2usize + name.len] == 34u8 {
            let start = i + name.len + 3usize
            var end = start
            while end < text.len && text[end] != 34u8 { end += 1usize }
            ret (text[start..end], end, true)
        }
        i += 1usize
    }
    ret ("", from, false)
}

// The ink extent of a document's paths and its viewBox size (0 when it has none).
fn svg_ink(text: str) -> (Ink, f32, f32) {
    var ink: Ink = zero
    var at = 0usize
    var found = true
    while found {
        let (d, end, has) = attr_value(text, "d", at)
        found = has
        if has {
            path_ink(d, &ink)
            at = end
        }
    }
    let (view, view_end, has_view) = attr_value(text, "viewBox", 0usize)
    if has_view {
        var i = 0usize
        var skip: f32 = 0.0
        var vw: f32 = 0.0
        var vh: f32 = 0.0
        if num_at(view, &i, &skip) && num_at(view, &i, &skip) && num_at(view, &i, &vw) && num_at(view, &i, &vh) {
            ret (ink, vw, vh)
        }
    }
    ret (ink, 0.0, 0.0)
}

type FitMark = struct { arena: *mem.Arena, text: str, color: paint.Color, x0: f32, y0: f32, x1: f32, y1: f32, vw: f32, vh: f32 }

fn fit_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let m = mem.cast[*FitMark](ctx)
    let iw = m.x1 - m.x0
    let ih = m.y1 - m.y0
    if !(iw > 0.0) || !(ih > 0.0) || !(m.vw > 0.0) || !(m.vh > 0.0) { ret svg.draw(m.arena, b, m.text, area, m.color) }
    var k = area.width / iw
    if area.height / ih < k { k = area.height / ih }
    let dest = geometry.Rect { x: area.x + area.width * 0.5 - (m.x0 + m.x1) * 0.5 * k, y: area.y + area.height * 0.5 - (m.y0 + m.y1) * 0.5 * k, width: m.vw * k, height: m.vh * k }
    let save: scene.Command = .Save
    try scene.push(b, save)
    try scene.push(b, scene.Command { Clip: scene.Clip { Rect: area } })
    try svg.draw(m.arena, b, m.text, dest, m.color)
    let restore: scene.Command = .Restore
    ret scene.push(b, restore)
}

// An SVG document drawn so that its own extent fills `width` by `height`.
fn svg_fit_mark(a: *mem.Arena, text: str, color: paint.Color, width: f32, height: f32) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[FitMark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    let (ink, vw, vh) = svg_ink(text)
    marks[0usize] = FitMark { arena: a, text: text, color: color, x0: ink.x0, y0: ink.y0, x1: ink.x1, y1: ink.y1, vw: vw, vh: vh }
    var size = style.defaults()
    size.width = style.Length { Px: width }
    size.height = style.Length { Px: height }
    size.min_width = style.Length { Px: width }
    size.min_height = style.Length { Px: height }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: fit_paint, state: widget.bytes_of[FitMark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// ---- looks3-e: the tree list's marks, pixel for pixel from the live Filter dialog capture --------
// TreePlus / TreeMinus: the 9 x 10 expander (a #919191 frame, a light gradient, a navy cross);
// TreeBox: the 13 x 13 unchecked check box of the node (the capture's grey values, row by row).
fn tpx(b: *scene.Builder, x: f32, y: f32, w: f32, h: f32, value: u32) -> err {
    ret winpx.fill(b, x, y, w, h, rgb(value))
}

fn hex_digit(c: u8) -> u32 {
    if c >= 97u8 { ret u32(c) - 87u32 }
    ret u32(c) - 48u32
}

fn tree_mark_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x = area.x
    let y = area.y
    if m.shape == Shape.TreeBox {
        // a #626262 line round a #F3F3F3 face, 13 x 13, corners 2 px
        var r = 0usize
        while r < 13usize {
            var c = 0usize
            while c < 13usize {
                let outer = rrect_cover(0.0, 0.0, 13.0, 13.0, 2.0, 0.0, c, r)
                let inner = rrect_cover(0.0, 0.0, 13.0, 13.0, 2.0, 1.0, c, r)
                if outer > 0.0 {
                    let grey = (243.0 * inner + 98.0 * (outer - inner) + 255.0 * (1.0 - outer))
                    try tpx(b, x + f32(c), y + f32(r), 1.0, 1.0, u32(grey + 0.5) * 65793u32)
                }
                c += 1usize
            }
            r += 1usize
        }
        ret ok
    }
    // the expander: 9 wide, 10 tall
    try tpx(b, x, y, 9.0, 10.0, 0x919191u32)
    try tpx(b, x + 1.0, y, 7.0, 1.0, 0xB0B0B0u32)
    try tpx(b, x, y, 1.0, 1.0, 0xCCCCCDu32)
    try tpx(b, x + 8.0, y, 1.0, 1.0, 0xCCCCCDu32)
    try tpx(b, x + 1.0, y + 1.0, 7.0, 1.0, 0xD8D8D8u32)
    try tpx(b, x, y + 1.0, 1.0, 1.0, 0x9F9F9Fu32)
    try tpx(b, x + 8.0, y + 1.0, 1.0, 1.0, 0x9F9F9Fu32)
    // the light gradient between the frame's sides, rows 2..7
    try tpx(b, x + 1.0, y + 2.0, 7.0, 1.0, 0xFCFCFCu32)
    try tpx(b, x + 1.0, y + 3.0, 7.0, 1.0, 0xFBFBFBu32)
    try tpx(b, x + 1.0, y + 4.0, 7.0, 1.0, 0xFAFAFAu32)
    try tpx(b, x + 1.0, y + 5.0, 7.0, 1.0, 0xF1F1F1u32)
    try tpx(b, x + 1.0, y + 6.0, 7.0, 1.0, 0xE6E6E6u32)
    try tpx(b, x + 1.0, y + 7.0, 7.0, 1.0, 0xE3E3E3u32)
    try tpx(b, x, y + 8.0, 9.0, 1.0, 0xACACACu32)
    try tpx(b, x + 1.0, y + 9.0, 7.0, 1.0, 0xD0D0D0u32)
    try tpx(b, x, y + 9.0, 1.0, 1.0, 0xDDDEDEu32)
    try tpx(b, x + 8.0, y + 9.0, 1.0, 1.0, 0xDDDEDEu32)
    // the cross: a two-row bar and, for a plus, a one-wide stem
    try tpx(b, x + 2.0, y + 4.0, 5.0, 1.0, 0x8595C3u32)
    try tpx(b, x + 2.0, y + 5.0, 5.0, 1.0, 0xB7BFD5u32)
    try tpx(b, x + 4.0, y + 4.0, 1.0, 1.0, 0x405895u32)
    try tpx(b, x + 4.0, y + 5.0, 1.0, 1.0, 0x344D84u32)
    if m.shape == Shape.TreePlus {
        try tpx(b, x + 4.0, y + 2.0, 1.0, 1.0, 0x6F80A0u32)
        try tpx(b, x + 4.0, y + 3.0, 1.0, 1.0, 0x294272u32)
        try tpx(b, x + 4.0, y + 6.0, 1.0, 1.0, 0x294272u32)
        try tpx(b, x + 4.0, y + 7.0, 1.0, 1.0, 0xA5AEBDu32)
    }
    ret ok
}
// ---- end looks3-e ------------------------------------------------------------------------------

fn pix_digit(c: u8) -> f32 {
    if c >= 65u8 { ret f32(c - 55u8) }
    ret f32(c - 48u8)
}

// looks4-e: a bitmap glyph, one opaque pixel per six hex digits (RRGGBB), `cols` pixels to a row,
// drawn one logical pixel each from the top-left of the area.
fn pixels_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    var at = 0usize
    var n = 0usize
    // round 45: the RGBA form, eight digits a pixel (RRGGBBAA) for bitmaps with soft edges (the tree list's check boxes); the six digit form stays
    var step = 6usize
    if m.shape == Shape.PixelsA { step = 8usize }
    // looks13-r2: runs of equal pixels in a row are one rectangle (the same pixels, far fewer commands: v3's bitmaps are mostly flat)
    while at + step <= m.pix.len {
        let col = n % m.cols
        var run = 1usize
        if col >= m.skip {
            while col + run < m.cols && at + (run + 1usize) * step <= m.pix.len {
                var same = true
                var d = 0usize
                while d < step {
                    if m.pix[at + d] != m.pix[at + run * step + d] { same = false }
                    d += 1usize
                }
                if !same { break }
                run += 1usize
            }
        }
        let ri = u32(pix_digit(m.pix[at]) * 16.0 + pix_digit(m.pix[at + 1usize]))
        let gi = u32(pix_digit(m.pix[at + 2usize]) * 16.0 + pix_digit(m.pix[at + 3usize]))
        let bi = u32(pix_digit(m.pix[at + 4usize]) * 16.0 + pix_digit(m.pix[at + 5usize]))
        // (round 7) under the Windows dark map the bitmap's pixels take their dark counterpart (a no-op in light)
        var shown = rgb(ri * 65536u32 + gi * 256u32 + bi)
        // round 87: a bitmap whose pixels are already the dark counterpart (the Dark star): no second mapping
        if m.shape == Shape.PixelsRaw { shown = style.hex_raw(ri * 65536u32 + gi * 256u32 + bi) }
        // Neper dark: a dark glyph pixel of the bitmap (the row arrow, the star's outline) is drawn in light ink so that it reads on the dark tile
        if style.neperdark_active() && (ri + gi + bi) / 3u32 < 110u32 { shown = style.hex_raw((225u32 - ri / 2u32) * 65536u32 + (226u32 - gi / 2u32) * 256u32 + (233u32 - bi / 2u32)) }
        if m.shape == Shape.PixelsA {
            let ai = u32(pix_digit(m.pix[at + 6usize]) * 16.0 + pix_digit(m.pix[at + 7usize]))
            shown.alpha = f32(ai) / 255.0
        }
        let px = f32(col) - f32(m.skip)
        let py = f32(n / m.cols)
        // round 18: 'ZZZZZZ' is a transparent pixel
        if col >= m.skip && m.pix[at] != 90u8 && shown.alpha > 0.0 { try winpx.fill(b, f32(i64(area.x + 0.5)) + px, f32(i64(area.y + 0.5)) + py, f32(run), 1.0, shown) }
        at += step * run
        n += run
    }
    ret ok
}

// The Windows visual style's tree box, 9 x 9: a #919191 border with #BABBBC corners, a seven row fill that goes from near white to #E3E3E3 in
// steps (the open box's gradient is one row ahead of the closed one's), a #4B63A7 bar across the middle row, and for the closed box the
// #294272 upright through it.
fn expander_fill(open: bool, row: usize) -> u32 {
    if open {
        if row <= 3usize { ret 0xFAFBFBu32 }
        if row <= 5usize { ret 0xEDEDECu32 }
        ret 0xE3E3E3u32
    }
    if row <= 2usize { ret 0xFCFCFCu32 }
    if row <= 4usize { ret 0xFAFBFBu32 }
    if row == 5usize { ret 0xEDEDECu32 }
    ret 0xE3E3E3u32
}

// a tile's pixel under the dark looks: the same mapping `pixels_paint` gives a bitmap's pixels
fn tile_ink(v: u32) -> paint.Color {
    let r = (v >> 16u32) & 255u32
    let g = (v >> 8u32) & 255u32
    let bl = v & 255u32
    if style.neperdark_active() && (r + g + bl) / 3u32 < 110u32 { ret style.hex_raw((225u32 - r / 2u32) * 65536u32 + (226u32 - g / 2u32) * 256u32 + (233u32 - bl / 2u32)) }
    ret rgb(v)
}

fn expander_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x = f32(i64(area.x + 0.5))
    let y = f32(i64(area.y + 0.5))
    let open = m.skip == 1usize
    let edge = tile_ink(0x919191u32)
    let corner = tile_ink(0xBABBBCu32)
    var row = 0usize
    while row < 9usize {
        let top = row == 0usize || row == 8usize
        if top {
            try winpx.fill(b, x, y + f32(row), 1.0, 1.0, corner)
            try winpx.fill(b, x + 1.0, y + f32(row), 7.0, 1.0, edge)
            try winpx.fill(b, x + 8.0, y + f32(row), 1.0, 1.0, corner)
        } else {
            try winpx.fill(b, x, y + f32(row), 1.0, 1.0, edge)
            try winpx.fill(b, x + 1.0, y + f32(row), 7.0, 1.0, tile_ink(expander_fill(open, row)))
            try winpx.fill(b, x + 8.0, y + f32(row), 1.0, 1.0, edge)
        }
        row += 1usize
    }
    try winpx.fill(b, x + 2.0, y + 4.0, 5.0, 1.0, tile_ink(0x4B63A7u32))
    if !open {
        let upright = tile_ink(0x294272u32)
        try winpx.fill(b, x + 4.0, y + 2.0, 1.0, 2.0, upright)
        try winpx.fill(b, x + 4.0, y + 5.0, 1.0, 2.0, upright)
    }
    ret ok
}

// The tree box (closed, or open) the library draws, 9 x 9.
fn expander_box(a: *mem.Arena, open: bool) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    var flag = 0usize
    if open { flag = 1usize }
    marks[0usize] = Mark { arena: a, color: rgb(0u32), inner: rgb(0u32), shape: Shape.Expander, pix: "", cols: 9usize, skip: flag }
    var size = style.defaults()
    size.width = style.Length { Px: 9.0 }
    size.height = style.Length { Px: 9.0 }
    size.min_width = style.Length { Px: 9.0 }
    size.min_height = style.Length { Px: 9.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// DevExpress's DrawSortingArrow for a 7 x 8 mark (its WinXP and Office 2003 size): six vertices joined by GDI's line rule, one pixel wide.
// Ascending points up. `k` is the vertex.
fn sort_vertex(asc: bool, k: usize) -> (i64, i64) {
    var sign = -1i64
    var top = 7i64
    if asc {
        sign = 1i64
        top = 0i64
    }
    if k == 0usize { ret (6i64, top + sign * 6i64) }
    if k == 1usize || k == 4usize { ret (3i64, top) }
    if k == 2usize { ret (6i64, top + sign * 7i64) }
    ret (0i64, top + sign * 7i64)
}

// floor(a / b) for b > 0
fn floor_div(a: i64, b: i64) -> i64 {
    if a >= 0i64 { ret a / b }
    ret 0i64 - (((0i64 - a) + b - 1i64) / b)
}

fn sort_arrow_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x = f32(i64(area.x + 0.5))
    let y = f32(i64(area.y + 0.5))
    let asc = m.skip == 1usize
    var k = 0usize
    while k < 5usize {
        let (x0, y0) = sort_vertex(asc, k)
        let (x1, y1) = sort_vertex(asc, k + 1usize)
        let dx = x1 - x0
        let dy = y1 - y0
        var adx = dx
        if adx < 0i64 { adx = 0i64 - dx }
        var ady = dy
        if ady < 0i64 { ady = 0i64 - dy }
        var n = adx
        if ady > adx { n = ady }
        var i = 0i64
        while i < n {
            var px = 0i64
            var py = 0i64
            if ady >= adx {
                var step = 1i64
                if dy < 0i64 { step = -1i64 }
                py = y0 + step * i
                px = x0 + floor_div(2i64 * dx * i + n - 1i64, 2i64 * n)
            } else {
                var step = 1i64
                if dx < 0i64 { step = -1i64 }
                px = x0 + step * i
                py = y0 + floor_div(2i64 * dy * i + n - 1i64, 2i64 * n)
            }
            try winpx.fill(b, x + f32(px), y + f32(py), 1.0, 1.0, m.color)
            i += 1i64
        }
        k += 1usize
    }
    ret ok
}

// The sort arrow (`asc` points up) in `ink`, 7 x 8.
fn sort_arrow(a: *mem.Arena, asc: bool, ink: paint.Color) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    var flag = 0usize
    if asc { flag = 1usize }
    marks[0usize] = Mark { arena: a, color: ink, inner: rgb(0u32), shape: Shape.SortArrow, pix: "", cols: 7usize, skip: flag }
    var size = style.defaults()
    size.width = style.Length { Px: 7.0 }
    size.height = style.Length { Px: 8.0 }
    size.min_width = style.Length { Px: 7.0 }
    size.min_height = style.Length { Px: 8.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// The filter row's equals sign: two 9 x 1 bars, rows 0 and 2 of a 10 x 4 box, in the mark's ink.
fn equals_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x = f32(i64(area.x + 0.5))
    let y = f32(i64(area.y + 0.5))
    try winpx.fill(b, x, y, 9.0, 1.0, m.color)
    try winpx.fill(b, x, y + 2.0, 9.0, 1.0, m.color)
    ret ok
}

// A scroll bar button's arrow as DevExpress computes it (CalculateArrowPoints): for a 17 px button the size is (17 - 1) div 4 + 1 = 5, a triangle 5 high
// and 2 * 5 - 1 = 9 wide, filled by the polygon fill rule as rows of 1, 3, 5, 7 and 9 pixels; `skip` 0 points it up, 1 down.
fn scroll_arrow_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x = f32(i64(area.x + 0.5))
    let y = f32(i64(area.y + 0.5))
    var row = 0usize
    while row < 5usize {
        var top = y + f32(row)
        if m.skip == 1usize { top = y + f32(4usize - row) }
        try winpx.fill(b, x + f32(4usize - row), top, f32(2usize * row + 1usize), 1.0, m.color)
        row += 1usize
    }
    ret ok
}

fn scroll_arrow(a: *mem.Arena, down: bool, ink: paint.Color) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    var side = 0usize
    if down { side = 1usize }
    marks[0usize] = Mark { arena: a, color: ink, inner: rgb(0u32), shape: Shape.Triangle, pix: "", cols: 9usize, skip: side }
    var size = style.defaults()
    size.width = style.Length { Px: 9.0 }
    size.height = style.Length { Px: 5.0 }
    size.min_width = style.Length { Px: 9.0 }
    size.min_height = style.Length { Px: 5.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

fn equals(a: *mem.Arena, ink: paint.Color) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: ink, inner: rgb(0u32), shape: Shape.Equals, pix: "", cols: 10usize, skip: 0usize }
    var size = style.defaults()
    size.width = style.Length { Px: 10.0 }
    size.height = style.Length { Px: 4.0 }
    size.min_width = style.Length { Px: 10.0 }
    size.min_height = style.Length { Px: 4.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// The row indicator's current-row arrow: DevExpress's CX_ARROWBITMAP, the triangle (2,0) (2,9) (7,5) of an 8 x 9 box, each pixel filled by
// its area coverage (4 x 4 samples) in the mark's ink.
fn row_arrow_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x = f32(i64(area.x + 0.5))
    let y = f32(i64(area.y + 0.5))
    var py = 0i64
    while py < 9i64 {
        var px = 0i64
        while px < 8i64 {
            var hits = 0i64
            var sy = 0i64
            while sy < 4i64 {
                var sx = 0i64
                while sx < 4i64 {
                    let fx = f32(px) + (f32(sx) + 0.5) / 4.0
                    let fy = f32(py) + (f32(sy) + 0.5) / 4.0
                    var edge = 2.0 + fy
                    if fy > 5.0 { edge = 7.0 - (fy - 5.0) * 1.25 }
                    if fx >= 2.0 && fx <= edge { hits += 1i64 }
                    sx += 1i64
                }
                sy += 1i64
            }
            if hits > 0i64 {
                var c = m.color
                c.alpha = c.alpha * f32(hits) / 16.0
                try winpx.fill(b, x + f32(px), y + f32(py), 1.0, 1.0, c)
            }
            px += 1i64
        }
        py += 1i64
    }
    ret ok
}

fn row_arrow(a: *mem.Arena, ink: paint.Color) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: ink, inner: rgb(0u32), shape: Shape.RowArrow, pix: "", cols: 8usize, skip: 0usize }
    var size = style.defaults()
    size.width = style.Length { Px: 8.0 }
    size.height = style.Length { Px: 9.0 }
    size.min_width = style.Length { Px: 8.0 }
    size.min_height = style.Length { Px: 9.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// DevExpress's vector indicator glyphs (cxLookAndFeelPainters_svg.res), each polygon with its SVG transform applied.
// kind 0: CX_FILTERBITMAP, the funnel (matrix 0.89 0 0 1 0 1), 6 points in a 9 x 9 box.
// kind 1: CX_MULTIARROWBITMAP, the arrow with a tail (matrix 0.958 0 0 0.958 -0.958 0.03, its rounded cap a square corner), 8 points, shifted by
// (1, 1) inside a 10 x 10 box.
// kind 2: CX_EDITBITMAP, the pencil of a row being edited (matrix 0.958 0 0 0.958 -0.958 0.03, its two rounded ends flattened to three segments each),
// two contours (the body, then the hollow in it) of 12 and 4 points, shifted by (0.75, 0.5) inside a 10 x 10 box.
fn poly_count(kind: usize) -> usize {
    if kind == 0usize { ret 6usize }
    if kind == 2usize { ret 16usize }
    ret 8usize
}

// The point before `i` on its own contour.
fn poly_prev(kind: usize, i: usize) -> usize {
    if kind == 2usize {
        if i == 0usize { ret 11usize }
        if i == 12usize { ret 15usize }
        ret i - 1usize
    }
    if i == 0usize { ret poly_count(kind) - 1usize }
    ret i - 1usize
}

fn pencil_raw(i: usize) -> (f32, f32) {
    var xs = [16]f32{ 8.9, 8.405, 7.9, 7.339, 6.9, 2.0, 1.0, 4.0, 8.9, 9.2375, 9.2, 9.2375, 7.0, 3.0, 3.0, 7.0 }
    var ys = [16]f32{ 1.0, 0.6625, 0.55, 0.6625, 1.0, 6.0, 9.0, 8.0, 3.0, 2.5187, 2.0, 1.4813, 3.0, 7.0, 6.0, 2.0 }
    ret (xs[i] * 0.958 - 0.958 + 0.75, ys[i] * 0.958 + 0.03 + 0.5)
}

fn poly_point(kind: usize, i: usize) -> (f32, f32) {
    if kind == 2usize {
        let (pencil_x, pencil_y) = pencil_raw(i)
        ret (pencil_x, pencil_y)
    }
    if kind == 0usize {
        if i == 0usize { ret (0.0, 1.0) }
        if i == 1usize { ret (3.56, 5.0) }
        if i == 2usize { ret (3.56, 9.0) }
        if i == 3usize { ret (4.45, 9.0) }
        if i == 4usize { ret (4.45, 5.0) }
        ret (8.01, 1.0)
    }
    if i == 0usize { ret (0.042, 5.82) }
    if i == 1usize { ret (1.0, 6.778) }
    if i == 2usize { ret (5.79, 6.778) }
    if i == 3usize { ret (5.79, 9.652) }
    if i == 4usize { ret (9.622, 5.82) }
    if i == 5usize { ret (5.79, 1.988) }
    if i == 6usize { ret (5.79, 4.862) }
    ret (1.0, 4.862)
}

// Even-odd point in polygon.
fn poly_inside(kind: usize, fx: f32, fy: f32) -> bool {
    // the arrow's image box starts at x 1 of the 10 x 10 tile, and DevExpress clips the cap that its transform pushes left of the box
    if kind == 1usize && fx < 1.0 { ret false }
    let n = poly_count(kind)
    var inside = false
    var i = 0usize
    while i < n {
        let (xi, yi) = poly_point(kind, i)
        let (xj, yj) = poly_point(kind, poly_prev(kind, i))
        if (yi > fy) != (yj > fy) {
            if fx < (xj - xi) * (fy - yi) / (yj - yi) + xi { inside = !inside }
        }
        i += 1usize
    }
    ret inside
}

fn poly_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x = f32(i64(area.x + 0.5))
    let y = f32(i64(area.y + 0.5))
    var py = 0i64
    while py < i64(m.cols) {
        var px = 0i64
        while px < i64(m.cols) {
            var hits = 0i64
            var sy = 0i64
            while sy < 4i64 {
                var sx = 0i64
                while sx < 4i64 {
                    if poly_inside(m.skip, f32(px) + (f32(sx) + 0.5) / 4.0, f32(py) + (f32(sy) + 0.5) / 4.0) { hits += 1i64 }
                    sx += 1i64
                }
                sy += 1i64
            }
            if hits > 0i64 {
                var c = m.color
                c.alpha = c.alpha * f32(hits) / 16.0
                try winpx.fill(b, x + f32(px), y + f32(py), 1.0, 1.0, c)
            }
            px += 1i64
        }
        py += 1i64
    }
    ret ok
}

// The filter funnel in `ink`, `w` x 9.
fn funnel(a: *mem.Arena, w: f32, ink: paint.Color) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: ink, inner: rgb(0u32), shape: Shape.Poly, pix: "", cols: usize(w), skip: 0usize }
    var size = style.defaults()
    size.width = style.Length { Px: w }
    size.height = style.Length { Px: 9.0 }
    size.min_width = style.Length { Px: w }
    size.min_height = style.Length { Px: 9.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

fn kid(a: *mem.Arena, node: widget.Node) -> []widget.Node {
    let (nodes, nodes_error) = mem.alloc[widget.Node](a, 1usize)
    if nodes_error != ok { ret zero }
    nodes[0usize] = node
    ret nodes[0usize..1usize]
}

// The share of the pixel (`px`, `py`) that a disc of radius `r` about (6.5, 6.5) covers, 8 x 8 samples.
fn disc_cover(r: f32, px: usize, py: usize) -> f32 {
    var hits = 0i64
    var sy = 0i64
    while sy < 8i64 {
        var sx = 0i64
        while sx < 8i64 {
            let dx = f32(px) + (f32(sx) + 0.5) / 8.0 - 6.5
            let dy = f32(py) + (f32(sy) + 0.5) / 8.0 - 6.5
            if dx * dx + dy * dy <= r * r { hits += 1i64 }
            sx += 1i64
        }
        sy += 1i64
    }
    ret f32(hits) / 64.0
}

// The Windows light radio mark, 13 x 13, from its geometry: off is a 1 px ring (outer radius 6.5) round the face (`inner`), on is the accent disc
// `color` with a white dot (radius 2.5, or 2.9 pressed) inside a ring of shade one pixel wide that darkens toward the bottom. `skip`: 0 off, 1 on,
// 2 on pressed. Each pixel is blended by the area its shapes cover, so the edge shows the page behind it.
fn radio_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x0 = f32(i64(area.x + 0.5))
    let y0 = f32(i64(area.y + 0.5))
    var dot: f32 = 2.5
    if m.skip == 2usize { dot = 2.9 }
    var py = 0usize
    while py < 13usize {
        var px = 0usize
        while px < 13usize {
            let outer = disc_cover(6.5, px, py)
            if outer > 0.0 {
                var c = m.color
                c.alpha = c.alpha * outer
                try winpx.fill(b, x0 + f32(px), y0 + f32(py), 1.0, 1.0, c)
                if m.skip == 0usize {
                    let face = disc_cover(5.5, px, py)
                    if face > 0.0 {
                        var f = m.inner
                        f.alpha = f.alpha * face
                        try winpx.fill(b, x0 + f32(px), y0 + f32(py), 1.0, 1.0, f)
                    }
                } else {
                    let ring = disc_cover(dot + 1.0, px, py) - disc_cover(dot, px, py)
                    if ring > 0.0 {
                        let down = (f32(py) + 0.5 - 6.5) / 13.0 + 0.5
                        var shade = style.mix(m.color, rgb(0x000000u32), 0.05 + 0.1 * down)
                        shade.alpha = ring
                        try winpx.fill(b, x0 + f32(px), y0 + f32(py), 1.0, 1.0, shade)
                    }
                    let center = disc_cover(dot, px, py)
                    if center > 0.0 {
                        var w = m.inner
                        w.alpha = w.alpha * center
                        try winpx.fill(b, x0 + f32(px), y0 + f32(py), 1.0, 1.0, w)
                    }
                }
            }
            px += 1usize
        }
        py += 1usize
    }
    ret ok
}

// Coverage of the pixel (`px`, `py`) by the rounded rectangle from (`x0`, `y0`) to (`x1`, `y1`) of corner radius `r`, inset by `inset` on every side
// (its radius shrinks with it), 8 x 8 samples.
fn rrect_cover(x0: f32, y0: f32, x1: f32, y1: f32, r: f32, inset: f32, px: usize, py: usize) -> f32 {
    let lo = x0 + inset
    let hi = x1 - inset
    let lo_y = y0 + inset
    let hi_y = y1 - inset
    let rr = r - inset
    var hits = 0i64
    var sy = 0i64
    while sy < 8i64 {
        var sx = 0i64
        while sx < 8i64 {
            let x = f32(px) + (f32(sx) + 0.5) / 8.0
            let y = f32(py) + (f32(sy) + 0.5) / 8.0
            if x >= lo && x <= hi && y >= lo_y && y <= hi_y {
                var dx: f32 = 0.0
                var dy: f32 = 0.0
                if x < lo + rr { dx = lo + rr - x } else if x > hi - rr { dx = x - (hi - rr) }
                if y < lo_y + rr { dy = lo_y + rr - y } else if y > hi_y - rr { dy = y - (hi_y - rr) }
                if dx * dx + dy * dy <= rr * rr { hits += 1i64 }
            }
            sx += 1i64
        }
        sy += 1i64
    }
    ret f32(hits) / 64.0
}

// The same for the box 13 wide that runs from y `top` to `bottom`.
fn box_cover(r: f32, inset: f32, top: f32, bottom: f32, px: usize, py: usize) -> f32 {
    ret rrect_cover(0.0, top, 13.0, bottom, r, inset, px, py)
}

// Coverage of the pixel by a stroke `w` wide along the segment (`ax`, `ay`) to (`bx`, `by`), round capped.
fn stroke_cover(ax: f32, ay: f32, bx: f32, by: f32, w: f32, px: usize, py: usize) -> f32 {
    let dx = bx - ax
    let dy = by - ay
    let len2 = dx * dx + dy * dy
    var hits = 0i64
    var sy = 0i64
    while sy < 8i64 {
        var sx = 0i64
        while sx < 8i64 {
            let x = f32(px) + (f32(sx) + 0.5) / 8.0
            let y = f32(py) + (f32(sy) + 0.5) / 8.0
            var t = ((x - ax) * dx + (y - ay) * dy) / len2
            if t < 0.0 { t = 0.0 }
            if t > 1.0 { t = 1.0 }
            let ex = x - (ax + t * dx)
            let ey = y - (ay + t * dy)
            if ex * ex + ey * ey <= w * w * 0.25 { hits += 1i64 }
            sx += 1i64
        }
        sy += 1i64
    }
    ret f32(hits) / 64.0
}

// The Windows light check box, 13 x 14, from its geometry: a rounded box (corner radius 3, 13.3 high from y 0.3, as the live captures stretch it) with a
// 1.2 px border `color` round the face `inner`, the empty box's border fading toward the bottom; `skip`
// 0 is the empty box, 1 and 2 the checked box (the accent fills it, border and all) with its white check, a polyline 1.4 px wide that is half
// transparent at rest and a third pressed. Each pixel is blended by the area its shapes cover, so the edge shows the page behind it.
fn check_box_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x0 = f32(i64(area.x + 0.5))
    let y0 = f32(i64(area.y + 0.5))
    var py = 0usize
    while py < 14usize {
        var px = 0usize
        while px < 13usize {
            let outer = box_cover(3.0, 0.0, 0.3, 13.6, px, py)
            if outer > 0.0 {
                var c = m.color
                if m.skip == 0usize { c = style.mix(m.color, rgb(0xFFFFFFu32), 0.2 * f32(py) / 13.0) }
                c.alpha = c.alpha * outer
                try winpx.fill(b, x0 + f32(px), y0 + f32(py), 1.0, 1.0, c)
                let face = box_cover(3.0, 1.2, 0.3, 13.6, px, py)
                if face > 0.0 {
                    var f = m.inner
                    f.alpha = f.alpha * face
                    try winpx.fill(b, x0 + f32(px), y0 + f32(py), 1.0, 1.0, f)
                }
                if m.skip != 0usize {
                    var share = stroke_cover(3.7, 7.3, 5.6, 9.3, 1.4, px, py)
                    let second = stroke_cover(5.6, 9.3, 9.6, 5.2, 1.4, px, py)
                    if second > share { share = second }
                    if share > 0.0 {
                        var ink = rgb(0xFFFFFFu32)
                        ink.alpha = share * 0.46
                        if m.skip == 2usize { ink.alpha = share * 0.34 }
                        try winpx.fill(b, x0 + f32(px), y0 + f32(py), 1.0, 1.0, ink)
                    }
                }
            }
            px += 1usize
        }
        py += 1usize
    }
    ret ok
}

fn check_box(a: *mem.Arena, color: paint.Color, inner: paint.Color, variant: usize) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: color, inner: inner, shape: Shape.CheckBox, pix: "", cols: 13usize, skip: variant }
    var size = style.defaults()
    size.width = style.Length { Px: 13.0 }
    size.height = style.Length { Px: 14.0 }
    size.min_width = style.Length { Px: 13.0 }
    size.min_height = style.Length { Px: 14.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

fn radio(a: *mem.Arena, color: paint.Color, inner: paint.Color, variant: usize) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: color, inner: inner, shape: Shape.Radio, pix: "", cols: 13usize, skip: variant }
    var size = style.defaults()
    size.width = style.Length { Px: 13.0 }
    size.height = style.Length { Px: 13.0 }
    size.min_width = style.Length { Px: 13.0 }
    size.min_height = style.Length { Px: 13.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// The native Windows 11 check box and radio marks (docs/ui/looks/ref/windows-native), 13 x 13, from their geometry. `slot` is theme * 15 +
// id * 3 + state: theme 0 light, 1 dark; id check box off 0, on 1, mixed 2, radio off 3, on 4; state rest 0, pressed 1, disabled 2. The box is a
// rounded square (corner radius 3) with a 1 px border round its face, the check a polyline 0.79 px wide and the mixed dash a pixel high; the
// radio is a 6.49 radius ring round a 5.5 radius face with a dot inside. The table holds each slot's border, face, ink and dot radius in tenths.
type NativeMark = struct { arena: *mem.Arena, border: paint.Color, face: paint.Color, ink: paint.Color, kind: u32, dot: f32 }

fn native_table() -> [120]u32 {
    ret [120]u32{
    0x626262u32, 0xF3F3F3u32, 0xF3F3F3u32, 0u32,  0xC3C3C3u32, 0xE2E2E2u32, 0xE2E2E2u32, 0u32,  0xC3C3C3u32, 0xF9F9F9u32, 0xF9F9F9u32, 0u32,
    0x005FB8u32, 0x005FB8u32, 0xF3F8FCu32, 0u32,  0x327EC5u32, 0x327EC5u32, 0xBAD3EBu32, 0u32,  0xC3C3C3u32, 0xC3C3C3u32, 0xFCFCFCu32, 0u32,
    0x005FB8u32, 0x005FB8u32, 0xBFD7EDu32, 0u32,  0x327EC5u32, 0x327EC5u32, 0x9DC2E3u32, 0u32,  0xC3C3C3u32, 0xC3C3C3u32, 0xF0F0F0u32, 0u32,
    0x626262u32, 0xF3F3F3u32, 0xF3F3F3u32, 0u32,  0xC3C3C3u32, 0xE2E2E2u32, 0xFFFFFFu32, 20u32,  0xC3C3C3u32, 0xF9F9F9u32, 0xF9F9F9u32, 0u32,
    0x005FB8u32, 0x005FB8u32, 0xFFFFFFu32, 25u32,  0x005FB8u32, 0x005FB8u32, 0xFFFFFFu32, 25u32,  0xC3C3C3u32, 0xC3C3C3u32, 0xFFFFFFu32, 25u32,
    0xAAAAAAu32, 0x242424u32, 0x242424u32, 0u32,  0x4A4A4Au32, 0x373737u32, 0x373737u32, 0u32,  0x4A4A4Au32, 0x282828u32, 0x282828u32, 0u32,
    0x60CDFFu32, 0x60CDFFu32, 0x04090Cu32, 0u32,  0x55ACD4u32, 0x55ACD4u32, 0x2C596Eu32, 0u32,  0x4A4A4Au32, 0x4A4A4Au32, 0xA6A6A6u32, 0u32,
    0x60CDFFu32, 0x60CDFFu32, 0x183340u32, 0u32,  0x55ACD4u32, 0x55ACD4u32, 0x356C84u32, 0u32,  0x4A4A4Au32, 0x4A4A4Au32, 0x929292u32, 0u32,
    0xAAAAAAu32, 0x242424u32, 0x242424u32, 0u32,  0x454545u32, 0x323232u32, 0x000000u32, 20u32,  0x4A4A4Au32, 0x373737u32, 0x373737u32, 0u32,
    0x60CDFFu32, 0x60CDFFu32, 0x000000u32, 25u32,  0x55ACD4u32, 0x55ACD4u32, 0x000000u32, 20u32,  0x4A4A4Au32, 0x4A4A4Au32, 0x000000u32, 25u32,
    }
}

fn dash_cover(px: usize, py: usize) -> f32 {
    if py != 6usize { ret 0.0 }
    var lo = f32(px)
    if lo < 3.92 { lo = 3.92 }
    var hi = f32(px) + 1.0
    if hi > 9.08 { hi = 9.08 }
    if hi <= lo { ret 0.0 }
    ret hi - lo
}

fn native_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let m = mem.cast[*NativeMark](ctx)
    let x0 = f32(i64(area.x + 0.5))
    let y0 = f32(i64(area.y + 0.5))
    var py = 0usize
    while py < 13usize {
        var px = 0usize
        while px < 13usize {
            var outer: f32 = 0.0
            var inner: f32 = 0.0
            if m.kind >= 3u32 {
                outer = disc_cover(6.49, px, py)
                inner = disc_cover(5.5, px, py)
            } else {
                outer = box_cover(3.0, 0.0, 0.0, 13.0, px, py)
                inner = box_cover(3.0, 1.0, 0.0, 13.0, px, py)
            }
            if outer > 0.0 {
                var c = m.border
                c.alpha = c.alpha * outer
                try winpx.fill(b, x0 + f32(px), y0 + f32(py), 1.0, 1.0, c)
                if inner > 0.0 {
                    var f = m.face
                    f.alpha = f.alpha * inner
                    try winpx.fill(b, x0 + f32(px), y0 + f32(py), 1.0, 1.0, f)
                    var share: f32 = 0.0
                    if m.kind == 1u32 {
                        share = stroke_cover(3.55, 6.97, 5.6, 8.78, 0.79, px, py)
                        let second = stroke_cover(5.6, 8.78, 9.5, 4.88, 0.79, px, py)
                        if second > share { share = second }
                    } else if m.kind == 2u32 {
                        share = dash_cover(px, py)
                    } else if m.kind >= 3u32 && m.dot > 0.0 {
                        share = disc_cover(m.dot, px, py)
                    }
                    if share > 0.0 {
                        var k = m.ink
                        k.alpha = k.alpha * share * inner
                        try winpx.fill(b, x0 + f32(px), y0 + f32(py), 1.0, 1.0, k)
                    }
                }
            }
            px += 1usize
        }
        py += 1usize
    }
    ret ok
}

fn native_mark(a: *mem.Arena, slot: u32) -> (widget.Node, err) {
    let table = native_table()
    let at = usize(slot % 30u32) * 4usize
    let (marks, marks_error) = mem.alloc[NativeMark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    // the dark theme's colours (slots 15 on) are final, so the dark look must not map them a second time
    var border = rgb(table[at])
    var face = rgb(table[at + 1usize])
    var ink = rgb(table[at + 2usize])
    if slot % 30u32 >= 15u32 {
        border = style.hex_raw(table[at])
        face = style.hex_raw(table[at + 1usize])
        ink = style.hex_raw(table[at + 2usize])
    }
    marks[0usize] = NativeMark { arena: a, border: border, face: face, ink: ink, kind: (slot % 15u32) / 3u32, dot: f32(table[at + 3usize]) / 10.0 }
    var size = style.defaults()
    size.width = style.Length { Px: 13.0 }
    size.height = style.Length { Px: 13.0 }
    size.min_width = style.Length { Px: 13.0 }
    size.min_height = style.Length { Px: 13.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: native_paint, state: widget.bytes_of[NativeMark](&marks[0usize]) } }, style: size, children: none }, ok)
}

fn flat_box(a: *mem.Arena, w: f32, h: f32, color: paint.Color) -> widget.Node {
    var s = style.defaults()
    s.width = style.Length { Px: w }
    s.height = style.Length { Px: h }
    s.background = paint.Brush { Solid: color }
    ret widget.box(0u64, s, zero)
}

// The filter button of a hot header or a chip, `w` x `h`: a themed header button (a frame a shade darker than its `fill`, a lighter ring inside it, the
// fill) one pixel short of the box on its right and bottom, where a lighter shadow of it shows, and the funnel `fw` wide at (`fx`, `fy`) in `ink`.
fn filter_button(a: *mem.Arena, w: f32, h: f32, fill: paint.Color, ink: paint.Color, fw: f32, fx: f32, fy: f32) -> (widget.Node, err) {
    let frame = style.mix(fill, rgb(0x000000u32), 0.17)
    let ring = style.mix(frame, fill, 0.4)
    let shadow = style.mix(frame, fill, 0.7)
    let (funnel_node, funnel_error) = funnel(a, fw, ink)
    if funnel_error != ok { ret (zero, funnel_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, parts_error) }
    parts[0usize] = flat_box(a, w, h, shadow)
    parts[1usize] = flat_box(a, w - 1.0, h - 1.0, frame)
    parts[2usize] = widget.positioned(0u64, 1.0, 1.0, style.defaults(), kid(a, flat_box(a, w - 3.0, h - 3.0, ring)))
    parts[3usize] = widget.positioned(0u64, 2.0, 2.0, style.defaults(), kid(a, flat_box(a, w - 5.0, h - 5.0, fill)))
    parts[4usize] = widget.positioned(0u64, fx, fy, style.defaults(), kid(a, funnel_node))
    var size = style.defaults()
    size.width = style.Length { Px: w }
    size.height = style.Length { Px: h }
    size.min_width = style.Length { Px: w }
    size.min_height = style.Length { Px: h }
    ret (widget.stack(0u64, size, parts[0usize..5usize]), ok)
}

// The same button on the 1:1 look's chip: a flat frame `shade` darker than its `fill`, no ring and no shadow, `w` x `h`.
fn flat_filter_button(a: *mem.Arena, w: f32, h: f32, fill: paint.Color, shade: f32, ink: paint.Color, fw: f32, fx: f32, fy: f32) -> (widget.Node, err) {
    let frame = style.mix(fill, rgb(0x000000u32), shade)
    let (funnel_node, funnel_error) = funnel(a, fw, ink)
    if funnel_error != ok { ret (zero, funnel_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 3usize)
    if parts_error != ok { ret (zero, parts_error) }
    parts[0usize] = flat_box(a, w, h, frame)
    parts[1usize] = widget.positioned(0u64, 1.0, 1.0, style.defaults(), kid(a, flat_box(a, w - 2.0, h - 2.0, fill)))
    parts[2usize] = widget.positioned(0u64, fx, fy, style.defaults(), kid(a, funnel_node))
    var size = style.defaults()
    size.width = style.Length { Px: w }
    size.height = style.Length { Px: h }
    size.min_width = style.Length { Px: w }
    size.min_height = style.Length { Px: h }
    ret (widget.stack(0u64, size, parts[0usize..3usize]), ok)
}

// The pencil of a row being edited in `ink`, 10 x 10.
fn pencil(a: *mem.Arena, ink: paint.Color) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: ink, inner: rgb(0u32), shape: Shape.Poly, pix: "", cols: 10usize, skip: 2usize }
    var size = style.defaults()
    size.width = style.Length { Px: 10.0 }
    size.height = style.Length { Px: 10.0 }
    size.min_width = style.Length { Px: 10.0 }
    size.min_height = style.Length { Px: 10.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// The arrow with a tail (the current row of a grid that edits in place) in `ink`, 10 x 10.
fn arrow_tail(a: *mem.Arena, ink: paint.Color) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: ink, inner: rgb(0u32), shape: Shape.Poly, pix: "", cols: 10usize, skip: 1usize }
    var size = style.defaults()
    size.width = style.Length { Px: 10.0 }
    size.height = style.Length { Px: 10.0 }
    size.min_width = style.Length { Px: 10.0 }
    size.min_height = style.Length { Px: 10.0 }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// A `w` x `h` pixel glyph from `pix` (see the gx_ functions).
fn pixels(a: *mem.Arena, pix: str, w: f32, h: f32) -> (widget.Node, err) {
    let (node, node_error) = pixels_with(a, pix, w, h, false)
    ret (node, node_error)
}

fn pixels_with(a: *mem.Arena, pix: str, w: f32, h: f32, final_colours: bool) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    var shape = Shape.Pixels
    if pix.len == usize(w) * usize(h) * 8usize { shape = Shape.PixelsA }
    if final_colours { shape = Shape.PixelsRaw }
    marks[0usize] = Mark { arena: a, color: rgb(0u32), inner: rgb(0u32), shape: shape, pix: pix, cols: usize(w), skip: 0usize }
    var size = style.defaults()
    size.width = style.Length { Px: w }
    size.height = style.Length { Px: h }
    size.min_width = style.Length { Px: w }
    size.min_height = style.Length { Px: h }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// round 87: a bitmap in final colours, not mapped by the dark look
fn pixels_raw(a: *mem.Arena, pix: str, w: f32, h: f32) -> (widget.Node, err) {
    let (node, node_error) = pixels_with(a, pix, w, h, true)
    ret (node, node_error)
}

// looks9-w1: the same glyph without its first `skip` columns (the node is `w - skip` wide)
fn pixels_skip(a: *mem.Arena, pix: str, w: f32, h: f32, skip: usize) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: rgb(0u32), inner: rgb(0u32), shape: Shape.Pixels, pix: pix, cols: usize(w), skip: skip }
    var size = style.defaults()
    size.width = style.Length { Px: w - f32(skip) }
    size.height = style.Length { Px: h }
    size.min_width = style.Length { Px: w - f32(skip) }
    size.min_height = style.Length { Px: h }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// ---- looks4-e: pixel glyphs cut from the live 100 % main window capture (data_grid_main.png), colours as seen on the
// header (white) or group row (#F0F0F0) they stand on ----
// round 44: the group box chip's hollow sort triangle in the 1:1 capture, 7 x 8
// round 44: the 1:1 capture's collapsed group expander, 9 x 9 (a #919191 frame with softened corners, a light gradient, a navy plus)
// looks5-e: the scroll bar's pressed lower arrow, cut from states/scroll-bar-arrow-pressed-main-vertical (on #F0F0F0)
// the hot upper and lower arrow of the scroll bar, 11 x 9 on #F0F0F0 (states/hover-scroll-bar-vertical-arrow-up and -down)
// round 43: cut from the 1:1 capture (scripts/gen_gridglyphs.py)
// round 43: cut from the 1:1 capture (scripts/gen_gridglyphs.py)



// looks4-e: the live capture's focus rectangle of a group row: alternate dark (`color`) and light (`inner`) pixels along the
// top edge (1 px in from the row's top) and the bottom edge (1 px up from its foot); DotsSoftLeft also its left edge.
fn dots_soft_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let top = f32(i64(area.y + 0.5)) + 1.0
    let foot = f32(i64(area.y + 0.5)) + f32(i64(area.height + 0.5)) - 1.0
    let left = f32(i64(area.x + 0.5))
    var dx: f32 = 0.0
    while dx < area.width {
        var ink = m.color
        if i64(dx) % 2i64 == 1i64 { ink = m.inner }
        try winpx.fill(b, left + dx, top, 1.0, 1.0, ink)
        try winpx.fill(b, left + dx, foot, 1.0, 1.0, ink)
        dx += 1.0
    }
    if m.shape == Shape.DotsSoftLeft {
        var dy: f32 = 0.0
        while top + dy <= foot {
            var ink = m.color
            if i64(dy) % 2i64 == 1i64 { ink = m.inner }
            try winpx.fill(b, left, top + dy, 1.0, 1.0, ink)
            dy += 1.0
        }
    }
    ret ok
}

fn dot_px(b: *scene.Builder, x: f32, y: f32, c: u32) -> err {
    ret winpx.fill(b, x, y, 1.0, 1.0, rgb(c))
}

// looks4-e: the focus rectangle of a selected row, measured on the live capture (states/grid-row-selected-focused-main):
// two dotted lines along the top and the bottom and along the left edge `cols` px in, 1 px dots alternating dark and light.
// round 40: the dialog grids' focus rectangle (live Sort dialog): grey dots over the white and grey rows, tinted ones over the blue
// selection from column `skip - 1` on; dark dots on the even columns of the top rows and the odd ones of the bottom rows, a lighter
// pair of rows under the rectangle, the sides alternate by row
fn sel_dots_dialog_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x0 = f32(i64(area.x + 0.5))
    let y0 = f32(i64(area.y + 0.5))
    let h = f32(i64(area.height + 0.5))
    let last = i64(area.width + 0.5) - 1i64
    let split = i64(m.skip) - 1i64
    var dx: i64 = 0i64
    while dx <= last {
        let blue = dx >= split
        let even = dx % 2i64 == 0i64
        let fx = x0 + f32(dx)
        if even {
            if blue { try dot_px(b, fx, y0, 0x846749u32) } else { try dot_px(b, fx, y0, 0x545454u32) }
            if blue { try dot_px(b, fx, y0 + 1.0, 0x8C9BAAu32) } else { try dot_px(b, fx, y0 + 1.0, 0xA5A5A5u32) }
            if blue { try dot_px(b, fx, y0 + h - 1.0, 0xCAD9E8u32) } else { try dot_px(b, fx, y0 + h - 1.0, 0xE2E2E2u32) }
        } else {
            if blue { try dot_px(b, fx, y0, 0xB8D5F3u32) } else { try dot_px(b, fx, y0, 0xE9E9E9u32) }
            if blue { try dot_px(b, fx, y0 + h - 2.0, 0x736455u32) } else { try dot_px(b, fx, y0 + h - 2.0, 0x5A5A5Au32) }
            if blue { try dot_px(b, fx, y0 + h - 1.0, 0xB1A293u32) } else { try dot_px(b, fx, y0 + h - 1.0, 0x989898u32) }
        }
        dx += 1i64
    }
    var dy: f32 = 2.0
    while dy < h - 1.0 {
        let odd = i64(dy) % 2i64 == 1i64
        if odd { try dot_px(b, x0, y0 + dy, 0xA5A5A5u32) } else { try dot_px(b, x0, y0 + dy, 0x5A5A5Au32) }
        if odd { try dot_px(b, x0 + f32(last), y0 + dy, 0x8C9BAAu32) } else { try dot_px(b, x0 + f32(last), y0 + dy, 0x736455u32) }
        dy += 1.0
    }
    ret ok
}

fn sel_dots_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    if m.skip > 0usize { ret sel_dots_dialog_paint(m, b, area) }
    let x0 = f32(i64(area.x + 0.5)) + f32(m.cols)
    let y0 = f32(i64(area.y + 0.5))
    let h = f32(i64(area.height + 0.5))
    var dx: f32 = 0.0
    while dx < area.width - f32(m.cols) {
        let odd = i64(dx) % 2i64 == 1i64
        // top: the outer line (brown dark, very light), the inner (grey dark, light blue); phases as measured
        if odd { try dot_px(b, x0 + dx, y0, 0x9C8670u32) } else { try dot_px(b, x0 + dx, y0, 0xB7CADDu32) }
        if odd { try dot_px(b, x0 + dx, y0 + 1.0, 0x8A95A1u32) } else { try dot_px(b, x0 + dx, y0 + 1.0, 0xA2C9F1u32) }
        if odd { try dot_px(b, x0 + dx, y0 + h - 2.0, 0xA0C6ECu32) } else { try dot_px(b, x0 + dx, y0 + h - 2.0, 0x808283u32) }
        if odd { try dot_px(b, x0 + dx, y0 + h - 1.0, 0xC0CEDCu32) } else { try dot_px(b, x0 + dx, y0 + h - 1.0, 0xA7998Bu32) }
        dx += 1.0
    }
    var dy: f32 = 2.0
    while dy < h - 2.0 {
        let odd = i64(dy) % 2i64 == 1i64
        if odd { try dot_px(b, x0, y0 + dy, 0x91969Bu32) } else { try dot_px(b, x0, y0 + dy, 0x89837Eu32) }
        if odd { try dot_px(b, x0 + 1.0, y0 + dy, 0xA2C8F0u32) } else { try dot_px(b, x0 + 1.0, y0 + dy, 0xA0C6ECu32) }
        dy += 1.0
    }
    ret ok
}

// looks13-r2: the tree list's focus rectangle as the Filter dialog captures show it, two pixels thick along the top and the bottom (outer
// then inner rows) and one along the sides, dots of opposite phase on the two rows: `m.cols` 0 on the inactive cream selection, 1 on the
// focused blue one. The area is `height` rows from the outer top row; x counts from the rectangle's left edge (even x = the left edge).
fn tree_focus_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x0 = f32(i64(area.x + 0.5))
    let y0 = f32(i64(area.y + 0.5))
    let w = i64(area.width + 0.5)
    let h = i64(area.height + 0.5)
    var t_even: u32 = 0x61636Fu32
    var t_odd: u32 = 0xF2F0E5u32
    var i_even: u32 = 0xA4A39Du32
    var i_odd: u32 = 0xECE9D8u32
    var u_even: u32 = 0x5B5C62u32
    var u_odd: u32 = 0xECE9D8u32
    var o_even: u32 = 0xB1B2B7u32
    var o_odd: u32 = 0xF9F8F2u32
    var side_a: u32 = 0x5B5C62u32
    var side_b: u32 = 0xA4A39Du32
    var left_top: u32 = 0xA4A39Du32
    if m.cols == 1usize {
        t_even = 0xBEDCFAu32
        t_odd = 0x8B6D4Fu32
        i_even = 0xA6D2FFu32
        i_odd = 0x8C9BAAu32
        u_even = 0xA6D2FFu32
        u_odd = 0x736455u32
        o_even = 0xD7E5F4u32
        o_odd = 0xBDAFA0u32
        side_a = 0x736455u32
        side_b = 0x8C9BAAu32
        left_top = 0x736455u32
    }
    var dx: i64 = 0i64
    while dx < w {
        let even = dx % 2i64 == 0i64
        var tc = t_odd
        var ic = i_odd
        var uc = u_odd
        var oc = o_odd
        if even {
            tc = t_even
            ic = i_even
            uc = u_even
            oc = o_even
        }
        try winpx.fill(b, x0 + f32(dx), y0, 1.0, 1.0, rgb(tc))
        try winpx.fill(b, x0 + f32(dx), y0 + 1.0, 1.0, 1.0, rgb(ic))
        try winpx.fill(b, x0 + f32(dx), y0 + f32(h) - 2.0, 1.0, 1.0, rgb(uc))
        try winpx.fill(b, x0 + f32(dx), y0 + f32(h) - 1.0, 1.0, 1.0, rgb(oc))
        dx += 1i64
    }
    // the sides, from the inner top row down to the inner bottom row (rows are counted from the first inner row)
    var dy: i64 = 1i64
    while dy < h - 1i64 {
        let from_top = dy - 1i64
        var left_c = side_a
        var right_c = side_a
        if m.cols == 1usize {
            // blue: the left edge is #736455 on the first inner row and every other row after it, #8C9BAA between; the right edge the other way
            if from_top % 2i64 == 1i64 { left_c = side_b }
            right_c = side_b
            if from_top % 2i64 == 1i64 { right_c = side_a }
        } else {
            // cream: the left edge starts #A4A39D, then #5B5C62; the right edge starts #5B5C62
            left_c = left_top
            if from_top % 2i64 == 1i64 { left_c = side_a }
            right_c = side_a
            if from_top % 2i64 == 1i64 { right_c = side_b }
        }
        try winpx.fill(b, x0, y0 + f32(dy), 1.0, 1.0, rgb(left_c))
        try winpx.fill(b, x0 + f32(w) - 1.0, y0 + f32(dy), 1.0, 1.0, rgb(right_c))
        dy += 1i64
    }
    ret ok
}

// A tree list's focus rectangle (see `tree_focus_paint`), `width` x `height` from its outer top row.
fn tree_focus(a: *mem.Arena, blue: bool, width: f32, height: f32) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    var kind = 0usize
    if blue { kind = 1usize }
    marks[0usize] = Mark { arena: a, color: rgb(0u32), inner: rgb(0u32), shape: Shape.TreeFocus, pix: "", cols: kind, skip: 0usize }
    var size = style.defaults()
    size.width = style.Length { Px: width }
    size.height = style.Length { Px: height }
    size.min_width = style.Length { Px: width }
    size.min_height = style.Length { Px: height }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// round 43: a focus rectangle as Windows draws it with DrawFocusRect (PatBlt DSTINVERT on a dotted pattern): every second pixel of the border,
// the ones whose x + y is odd in the picture, is the inverse of the fill under it. `m.color` is that inverse (#592D00 over the selection's
// #A6D2FF, black over white).
fn focus_invert_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    var x0 = i64(area.x + 0.5)
    var y0 = i64(area.y + 0.5)
    let w = i64(area.width + 0.5)
    let h = i64(area.height + 0.5)
    // round 45: `skip` > 0 counts the parity from the rectangle's own corner (the tree's rows: the capture's dots are the odd pixels of its
    // window, which this sheet's cells do not share) instead of the picture's: `skip - 1` is the number to add to x + y there
    let from_corner = i64(m.skip)
    var shift = 0i64
    if from_corner > 0i64 {
        shift = from_corner - 1i64
        x0 = 0i64
        y0 = 0i64
    }
    let ox = i64(area.x + 0.5)
    let oy = i64(area.y + 0.5)
    var dx: i64 = 0i64
    while dx < w {
        if (x0 + dx + y0 + shift) % 2i64 == 1i64 { try winpx.fill(b, f32(ox + dx), f32(oy), 1.0, 1.0, m.color) }
        if (x0 + dx + y0 + h - 1i64 + shift) % 2i64 == 1i64 { try winpx.fill(b, f32(ox + dx), f32(oy + h - 1i64), 1.0, 1.0, m.color) }
        dx += 1i64
    }
    var dy: i64 = 1i64
    while dy < h - 1i64 {
        if (x0 + y0 + dy + shift) % 2i64 == 1i64 { try winpx.fill(b, f32(ox), f32(oy + dy), 1.0, 1.0, m.color) }
        if (x0 + w - 1i64 + y0 + dy + shift) % 2i64 == 1i64 { try winpx.fill(b, f32(ox + w - 1i64), f32(oy + dy), 1.0, 1.0, m.color) }
        dy += 1i64
    }
    ret ok
}

// A `width` x `height` focus rectangle whose dots are `ink` (the inverse of the fill it lies on).
fn focus_invert(a: *mem.Arena, width: f32, height: f32, ink: paint.Color) -> (widget.Node, err) {
    let (node, node_error) = focus_invert_local(a, width, height, ink, 0usize)
    ret (node, node_error)
}

// The same with its dots counted from its own corner: a dot stands where dx + dy + `phase` is odd (`phase` 0 is not this form; pass 1 or more:
// the number added is `phase - 1`).
fn focus_invert_local(a: *mem.Arena, width: f32, height: f32, ink: paint.Color, phase: usize) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: ink, inner: ink, shape: Shape.FocusInvert, pix: "", cols: 0usize, skip: phase }
    var size = style.defaults()
    size.width = style.Length { Px: width }
    size.height = style.Length { Px: height }
    size.min_width = style.Length { Px: width }
    size.min_height = style.Length { Px: height }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// A selected row's focus rectangle: `width` x `height`, its left edge `left` px in.
fn sel_dots(a: *mem.Arena, width: f32, height: f32, left: usize) -> (widget.Node, err) {
    let (plain, plain_error) = sel_dots_split(a, width, height, left, 0usize)
    ret (plain, plain_error)
}

// `blue_from` > 0: the dialog grids' rectangle, the selection's blue starting `blue_from - 1` columns in
fn sel_dots_split(a: *mem.Arena, width: f32, height: f32, left: usize, blue_from: usize) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: rgb(0u32), inner: rgb(0u32), shape: Shape.SelDots, pix: "", cols: left, skip: blue_from }
    var size = style.defaults()
    size.width = style.Length { Px: width }
    size.height = style.Length { Px: height }
    size.min_width = style.Length { Px: width }
    size.min_height = style.Length { Px: height }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// looks4-e: the current data row's arrow in the indicator column (live capture, states/grid-row-selected-focused-main), 9 x 10

// looks4-e: the tree list's plus and minus boxes and check box (unchecked, and checked), cut from the live Filter dialog captures
// round 45: the 1:1 capture's tree list check boxes as RGBA bitmaps (13 x 14, a clear top row, soft corners; the checked box's mark is white over #005FB8, the empty box a #626262 frame round #F3F3F3), solved from the same box over white and over #EFEFEF rows so they sit on either
// round 45: the 1:1 capture's expanded tree box, 9 x 9 (the collapsed one is the closed box)

// round 45: the Windows light tree list's dotted lines (v3 TcxTreeList), a #DCDCDC dot on every other pixel, drawn behind the boxes from the
// twisty's left edge. A dot stands where x + y + the row's index is even (x from the twisty's edge, y from the row's top): the capture's dots
// are the odd pixels of the tree's own grid and its rows are 17 high. `cols` is the node's depth and `skip` its flags: bits 0 to 7 the
// ancestor levels whose line goes on past this row, bit 8 this node is its parent's last child, bit 9 it is the first root, bit 10 it has an
// expander box, bit 11 it is open (its children's line starts under its check box), bit 12 the row's parity. The capture's levels are 15 px
// apart while the sheet's rows indent 14 (the first column is narrower than its content and shrinks), hence 5 + 15 * level - 14 * depth.
const TREE_LINE_MID: i64 = 7

fn tree_line_x(level: i64, depth: i64) -> i64 { ret 5i64 + 15i64 * level - 14i64 * depth }

fn tree_lines_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let ox = i64(area.x + 0.5)
    let oy = i64(area.y + 0.5)
    let tall = i64(area.height + 0.5)
    let depth = i64(m.cols)
    let flags = m.skip
    let row = i64((flags >> 12usize) & 1usize)
    var level = 0i64
    while level < depth && level < 8i64 {
        if ((flags >> usize(level)) & 1usize) == 1usize { try tree_vline(m, b, ox, oy, tree_line_x(level, depth), 0i64, tall - 1i64, row) }
        level += 1i64
    }
    let own = tree_line_x(depth, depth)
    let last = ((flags >> 8usize) & 1usize) == 1usize
    let first_root = ((flags >> 9usize) & 1usize) == 1usize
    let branch = ((flags >> 10usize) & 1usize) == 1usize
    var top = 0i64
    if first_root {
        top = 13i64
        if !branch { top = TREE_LINE_MID }
    }
    var bottom = tall - 1i64
    if last { bottom = TREE_LINE_MID }
    try tree_vline(m, b, ox, oy, own, top, bottom, row)
    var from = own + 1i64
    if depth == 0i64 && branch { from = own + 5i64 }
    var x = from
    while x <= own + 7i64 {
        try tree_dot(m, b, ox, oy, x, TREE_LINE_MID, row)
        x += 1i64
    }
    if ((flags >> 11usize) & 1usize) == 1usize { try tree_vline(m, b, ox, oy, tree_line_x(depth + 1i64, depth), 15i64, tall - 1i64, row) }
    ret ok
}

fn tree_dot(m: *Mark, b: *scene.Builder, ox: i64, oy: i64, x: i64, y: i64, row: i64) -> err {
    if ((x + y + row) & 1i64) != 0i64 { ret ok }
    ret winpx.fill(b, f32(ox + x), f32(oy + y), 1.0, 1.0, m.color)
}

fn tree_vline(m: *Mark, b: *scene.Builder, ox: i64, oy: i64, x: i64, top: i64, bottom: i64, row: i64) -> err {
    var y = top
    while y <= bottom {
        try tree_dot(m, b, ox, oy, x, y, row)
        y += 1i64
    }
    ret ok
}

// The dotted lines of one tree row, `w` x `h` (see tree_lines_paint for `depth` and `flags`).
fn tree_lines(a: *mem.Arena, depth: usize, flags: usize, w: f32, h: f32) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: rgb(0xDCDCDCu32), inner: rgb(0u32), shape: Shape.TreeLines, pix: "", cols: depth, skip: flags }
    var size = style.defaults()
    size.width = style.Length { Px: w }
    size.height = style.Length { Px: h }
    size.min_width = style.Length { Px: w }
    size.min_height = style.Length { Px: h }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}


// looks4-e: the filter button a hot header shows, 11 x 11 on the pressed header's #BCDCF4 (states/grid-header-pressed-main)

// looks4-e: the ellipsis button of an open text editor, cut from states/vertical-grid-editor-open-deck-properties-description (16 x 15)

// ---- round 12: the live capture's focus rectangle of a group row (ref/windows/data_grid_group*) ------------------------------
// Two pixels thick, from the row's top (one pixel above its content) to its foot (one pixel below). Dotted (flags bit 0 clear):
// alternate dark and light pixels along each line, the two tones drifting together along the row (end values measured at x = 542
// from the rect's left); solid (bit 0): one tone per line. Bit 1: this cell is the first the rectangle crosses, so it draws the left edge.
// `cols` is the cell's offset from the rectangle's left edge. Grays are written as one byte.
fn gx_gray(v: f32) -> paint.Color {
    let n = u32(v + 0.5)
    ret rgb(n * 65793u32)
}

fn gx_drift(v0: f32, v1: f32, at: f32) -> paint.Color { ret gx_gray(v0 + (v1 - v0) * at / 542.0) }

fn group_rect_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    // the node is 18 tall: the outer lines are its first and last rows, the content rows (16) between
    let top = f32(i64(area.y + 0.5)) + 1.0
    let h = f32(i64(area.height + 0.5)) - 2.0
    let left = f32(i64(area.x + 0.5))
    let solid = (m.skip & 1usize) != 0usize
    let edge = (m.skip & 2usize) != 0usize
    var dx: f32 = 0.0
    while dx < area.width {
        let at = f32(m.cols) + dx
        let odd = i64(at) % 2i64 == 1i64
        let x = left + dx
        if solid {
            var outer = gx_gray(113.0)
            var inner = gx_gray(132.0)
            var base = gx_gray(125.0)
            var foot = gx_gray(120.0)
            if at < 1.0 {
                outer = gx_gray(128.0)
                inner = gx_gray(43.0)
                base = gx_gray(43.0)
                foot = gx_gray(134.0)
            } else if at < 2.0 {
                inner = gx_gray(116.0)
                base = gx_gray(110.0)
            }
            try winpx.fill(b, x, top - 1.0, 1.0, 1.0, outer)
            try winpx.fill(b, x, top, 1.0, 1.0, inner)
            try winpx.fill(b, x, top + h - 1.0, 1.0, 1.0, base)
            try winpx.fill(b, x, top + h, 1.0, 1.0, foot)
        } else {
            var a0 = gx_drift(128.0, 166.0, at)
            var a1 = gx_drift(145.0, 181.0, at)
            var a2 = gx_drift(139.0, 177.0, at)
            var a3 = gx_drift(134.0, 170.0, at)
            if odd {
                a0 = gx_drift(215.0, 177.0, at)
                a1 = gx_drift(226.0, 191.0, at)
                a2 = gx_drift(225.0, 188.0, at)
                a3 = gx_drift(215.0, 180.0, at)
            }
            try winpx.fill(b, x, top - 1.0, 1.0, 1.0, a0)
            try winpx.fill(b, x, top, 1.0, 1.0, a1)
            try winpx.fill(b, x, top + h - 1.0, 1.0, 1.0, a2)
            try winpx.fill(b, x, top + h, 1.0, 1.0, a3)
        }
        dx += 1.0
    }
    if edge {
        var dy: f32 = 1.0
        while dy < h - 1.0 {
            let odd = i64(dy) % 2i64 == 1i64
            if solid {
                try winpx.fill(b, left, top + dy, 1.0, 1.0, gx_gray(43.0))
                try winpx.fill(b, left + 1.0, top + dy, 1.0, 1.0, gx_gray(210.0))
            } else {
                var dark = gx_gray(145.0)
                var light = gx_gray(226.0)
                if odd {
                    dark = gx_gray(137.0)
                    light = gx_gray(224.0)
                }
                try winpx.fill(b, left, top + dy, 1.0, 1.0, dark)
                try winpx.fill(b, left + 1.0, top + dy, 1.0, 1.0, light)
            }
            dy += 1.0
        }
    }
    ret ok
}

// A group row's focus rectangle for the cell `cols` px along it (flags as above).
fn group_rect(a: *mem.Arena, flags: usize, cols: usize, width: f32, height: f32) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: rgb(0u32), inner: rgb(0u32), shape: Shape.GroupRect, pix: "", cols: cols, skip: flags }
    var size = style.defaults()
    size.width = style.Length { Px: width }
    size.height = style.Length { Px: height }
    size.min_width = style.Length { Px: width }
    size.min_height = style.Length { Px: height }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// ---- round 12: the group box chip (ref/windows states hover-grid-grouped-rest, hover-grid-groupbox-chip, hover-grid-group-chip-pressed) ----
// A white chip with a one pixel soft ring (rest), or the hot / pressed chip with its filter button. The ring pixels (11: TL T TRa TRb L Ra Rb BL B BRa BRb)
// and the 8 x 9 sort triangles and 12 x 11 filter buttons of each state are cut from the live captures.
// round 46: the same button cut from the 1:1 capture (data_grid_bottom, the Used header under the pointer)

// One ring pixel of the group box chip: the theme's soft ring runs from the chip's `fill` (the left side, the top and bottom edges near it) out to the
// colour of the box behind it (the right side), by the share this table gives each of its eleven pixels.
fn ring_tone(fill: paint.Color, behind: paint.Color, i: usize) -> paint.Color {
    var share = [11]f32{ 0.47, 0.41, 0.9, 1.0, 0.13, 0.83, 1.0, 0.65, 0.6, 0.92, 1.0 }
    ret style.mix(fill, behind, share[i])
}

// The chip's fill (`color`) and ring, over the node's area: `cols` right ring columns (2 at rest, 1 hot), the box behind it `inner`.
fn chip_ring_paint(m: *Mark, b: *scene.Builder, area: geometry.Rect) -> err {
    let x0 = f32(i64(area.x + 0.5))
    let y0 = f32(i64(area.y + 0.5))
    let w = f32(i64(area.width + 0.5))
    let h = f32(i64(area.height + 0.5))
    let rr = f32(m.cols)
    let right = x0 + w - rr
    try winpx.fill(b, x0 + 1.0, y0 + 1.0, right - x0 - 1.0, h - 2.0, m.color)
    var x = x0 + 1.0
    while x < right {
        try winpx.fill(b, x, y0, 1.0, 1.0, ring_tone(m.color, m.inner, 1usize))
        try winpx.fill(b, x, y0 + h - 1.0, 1.0, 1.0, ring_tone(m.color, m.inner, 8usize))
        x += 1.0
    }
    var y = y0 + 1.0
    while y < y0 + h - 1.0 {
        try winpx.fill(b, x0, y, 1.0, 1.0, ring_tone(m.color, m.inner, 4usize))
        try winpx.fill(b, right, y, 1.0, 1.0, ring_tone(m.color, m.inner, 5usize))
        if m.cols == 2usize { try winpx.fill(b, right + 1.0, y, 1.0, 1.0, ring_tone(m.color, m.inner, 6usize)) }
        y += 1.0
    }
    try winpx.fill(b, x0, y0, 1.0, 1.0, ring_tone(m.color, m.inner, 0usize))
    try winpx.fill(b, right, y0, 1.0, 1.0, ring_tone(m.color, m.inner, 2usize))
    try winpx.fill(b, x0, y0 + h - 1.0, 1.0, 1.0, ring_tone(m.color, m.inner, 7usize))
    try winpx.fill(b, right, y0 + h - 1.0, 1.0, 1.0, ring_tone(m.color, m.inner, 9usize))
    if m.cols == 2usize {
        try winpx.fill(b, right + 1.0, y0, 1.0, 1.0, ring_tone(m.color, m.inner, 3usize))
        try winpx.fill(b, right + 1.0, y0 + h - 1.0, 1.0, 1.0, ring_tone(m.color, m.inner, 10usize))
    }
    ret ok
}

fn chip_ring(a: *mem.Arena, fill: paint.Color, behind: paint.Color, right_cols: usize, width: f32, height: f32) -> (widget.Node, err) {
    let (marks, marks_error) = mem.alloc[Mark](a, 1usize)
    if marks_error != ok { ret (zero, marks_error) }
    marks[0usize] = Mark { arena: a, color: fill, inner: behind, shape: Shape.ChipRing, pix: "", cols: right_cols, skip: 0usize }
    var size = style.defaults()
    size.width = style.Length { Px: width }
    size.height = style.Length { Px: height }
    size.min_width = style.Length { Px: width }
    size.min_height = style.Length { Px: height }
    var none: []const widget.Node = zero
    ret (widget.Node { key: 0u64, kind: widget.Kind { Custom: widget.Custom { ctx: mem.cast[*void](&marks[0usize]), measure: mark_measure, paint: mark_paint, state: widget.bytes_of[Mark](&marks[0usize]) } }, style: size, children: none }, ok)
}

// round 12: a one pixel row of `base` as wide as the grid with a hot header's tint over its column: `blend` the pixel before it (x - 1),
// `main` the column's w - 1 pixels from x, `tint` the pixel after
fn ring_row(a: *mem.Arena, base: paint.Brush, x: f32, w: f32, blend: paint.Color, main: paint.Color, tint: paint.Color) -> widget.Node {
    var kids: [6]widget.Node = zero
    var before = control_dummy_box(a, base, x - 1.0)
    kids[0usize] = before
    kids[1usize] = control_dummy_box(a, paint.Brush { Solid: blend }, 1.0)
    kids[2usize] = control_dummy_box(a, paint.Brush { Solid: main }, w - 1.0)
    kids[3usize] = control_dummy_box(a, paint.Brush { Solid: tint }, 1.0)
    kids[4usize] = control_dummy_box(a, base, 0.0)
    kids[4usize].style.width = style.Length { Flex: 1.0 }
    let (held, held_error) = mem.alloc[widget.Node](a, 5usize)
    if held_error != ok { ret kids[0usize] }
    var at = 0usize
    while at < 5usize {
        held[at] = kids[at]
        at += 1usize
    }
    ret widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Start, gap: 0.0 }, style.defaults(), held[0usize..5usize])
}

fn control_dummy_box(a: *mem.Arena, brush: paint.Brush, w: f32) -> widget.Node {
    var s = style.defaults()
    s.width = style.Length { Px: w }
    s.height = style.Length { Px: 1.0 }
    s.background = brush
    ret widget.box(0u64, s, zero)
}

// the editing pencil of v3's row indicator, cut from a 150% recording (docs/grid-parity/E2-deck-qty-edit-v3.png) and reduced to 1:1; RGBA, ink alpha
