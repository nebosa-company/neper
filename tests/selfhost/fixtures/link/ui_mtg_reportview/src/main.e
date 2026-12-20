// MTG Studio's Game Rules window (examples/mtg, mtg.reportview: FastReport's preview form) against the v3 capture: the structural pixels off
// and a tap on Close.
use e.fmt.png
use e.gfx.image
use e.io
// own exit code.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.fs
use e.gfx.geometry
use e.gfx.scene
use e.gpu
use e.mem
use e.os
use e.str
use e.text.shape
use e.time
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.style
use e.ui.testing
use e.ui.input
use e.ui.gridrules as gr
use e.gfx.paint

use e.ui.widget

use mtg.screens as mtg
use mtg.reportview
use e.text.fontset as fontset
fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn say(label: str, n: usize) {
    var buf: [48]u8 = zero
    var len = 0usize
    var k = 0usize
    while k < label.len {
        buf[len] = label[k]
        len += 1usize
        k += 1usize
    }
    var digits: [20]u8 = zero
    var count = 0usize
    var v = n
    if v == 0usize {
        digits[0usize] = 48u8
        count = 1usize
    }
    while v > 0usize {
        digits[count] = u8(48usize + v % 10usize)
        count += 1usize
        v = v / 10usize
    }
    while count > 0usize {
        count -= 1usize
        buf[len] = digits[count]
        len += 1usize
    }
    buf[len] = 10u8
    len += 1usize
    let (_w, _e) = os.write(os.stdout(), buf[0..len])
}

// the structural pixels of the capture below its title bar (x0, y0) against the window's client at (ax, ay)
fn measure(h: *testing.Harness, a: *mem.Arena, path: str, x0: usize, y0: usize, ax: usize, ay: usize, name: str, ceiling: usize) -> bool {
    let (shot, shot_error) = testing.snapshot(h, a)
    if shot_error != ok { ret false }
    let (actual, actual_error) = image.make_const(shot.pixels, shot.width, shot.height, shot.stride, .Rgba8, .Premultiplied)
    if actual_error != ok { ret false }
    let (data, read_error) = fs.read_file(a, path, 4194304usize)
    if read_error != ok { ret false }
    var source = io.SliceReader { data: data, off: 0usize }
    let (decoded, decode_error) = png.decode(a, io.slice_reader(&source), png.DecodeOptions { max_width: 0u32, max_height: 0u32, max_pixels: 0u64, verify_crc: true })
    if decode_error != ok { ret false }
    let (expected, expected_error) = image.make_const(decoded.pixels, decoded.width, decoded.height, decoded.stride, .Rgba8, .Straight)
    if expected_error != ok { ret false }
    let (off, total, cmp_error) = testing.structural_off(a, actual, expected, x0, y0, usize(decoded.width) - x0 - 1usize, usize(decoded.height) - y0 - 1usize, ax - x0, ay - y0, 2u8)
    if cmp_error != ok { ret false }
    say(name, off)
    say("  of ", total)
    ret off <= ceiling
}

const REPORTVIEW_CEILING: usize = 62650usize
const QUANTITIES_CEILING: usize = 46500usize
const COMBOS_CEILING: usize = 42300usize
const EDITIONS_CEILING: usize = 63700usize
const SCOREPAD_CEILING: usize = 47650usize

fn put(items: []reportview.PageItem, n: usize, it: reportview.PageItem) -> usize {
    items[n] = it
    ret n + 1usize
}

// The report title band every FastReport report of v3 starts with: the title memo and, under it, the framed summary box
fn title_band(items: []reportview.PageItem, from: usize, title: str) -> usize {
    var n = from
    n = put(items, n, pitem(7.559, 3.78, 702.993, 45.354, title, 29.0, 12u32, 0u32, 1u8, true))
    var box = pitem(7.559, 56.693, 702.993, 45.354, "", 15.0, 11u32, 0u32, 0u8, false)
    box.frame = 1.5
    n = put(items, n, box)
    ret n
}

fn summary(items: []reportview.PageItem, from: usize, x: f32, w: f32, text: str, bold: bool, ink: u32) -> usize {
    var face = 11u32
    if bold { face = 12u32 }
    ret put(items, from, pitem(x, 64.252, w, 30.236, text, 21.0, face, ink, 0u8, true))
}

fn pitem(x: f32, y: f32, w: f32, h: f32, text: str, size: f32, face: u32, ink: u32, align: u8, vcenter: bool) -> reportview.PageItem {
    ret reportview.PageItem { x: x, y: y, w: w, h: h, text: text, size: size, face: face, ink: ink, fill: 0u32, filled: false, align: align, vcenter: vcenter, frame: 0.0, underline: false }
}

fn tap_key(h: *testing.Harness, runtime: *widget.Runtime, key: widget.Key) -> bool {
    let (b, found) = widget.bounds_of(runtime, testing.by_key(h, key).element)
    if !found { ret false }
    ret testing.tap(h, b.x + b.width * 0.5, b.y + b.height * 0.5) == ok
}

fn settle(h: *testing.Harness, root: widget.Node, start: i64) -> err {
    var step = 0i64
    while step < 6i64 {
        try testing.pump(h, root, time.Instant { nanos: start + step * 250000000i64 })
        step += 1i64
    }
    ret ok
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [2]table.Spec = zero
    spec[0usize] = table.Spec { name: "Name", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 8usize)
    check(made_error == ok, 1)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 2)
    tables[0usize] = made
    let t = &tables[0usize]
    table.begin_load(t)
    var row = 0usize
    while row < 4usize {
        let (got, append_error) = table.append_row(t)
        check(append_error == ok && got == row, 3)
        check(table.set_str(t, 0usize, row, "Card") == ok, 4)
        table.set_i32(t, 1usize, row, i32(row) + 1i32)
        row += 1usize
    }
    table.end_load(t)
    let (rows_view, view_error) = view.create(a, t)
    check(view_error == ok, 5)
    let (views, views_error) = mem.alloc[view.View](a, 1usize)
    check(views_error == ok, 6)
    views[0usize] = rows_view
    let (grouping, grouping_error) = grp.create(a, &views[0usize], 8usize)
    check(grouping_error == ok, 7)
    let (groupings, groupings_error) = mem.alloc[grp.Grouping](a, 1usize)
    check(groupings_error == ok, 8)
    groupings[0usize] = grouping
    let (scratch_bytes, scratch_error) = mem.alloc[u8](a, 65536usize)
    check(scratch_error == ok, 9)
    var scratch = mem.arena_from(scratch_bytes)
    check(grp.refresh(&groupings[0usize], &scratch) == ok, 10)
    var specs: [2]dg.ColumnSpec = zero
    specs[0usize] = dg.ColumnSpec { title: "Name", width: 200.0, column: 0usize, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    specs[1usize] = dg.ColumnSpec { title: "Qty", width: 120.0, column: 1usize, kind: dg.CellKind.Int, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
    let (made_grid, grid_error) = dg.create(a, t, &groupings[0usize], specs[0..], dg.no_events(), 1000u64)
    check(grid_error == ok, 11)
    var grid = made_grid
    var screens: mtg.Screens = zero
    mtg.install(&grid, &screens)
    dg.set_look(&grid, gl.v3())
    dg.set_immediate_edit(&grid, true)

    let (device, device_error) = gpu.open(a, .Cpu, 0u32)
    check(device_error == ok, 20)
    let (queue, queue_error) = gpu.queue(device)
    check(queue_error == ok, 21)
    let (made_renderer, renderer_error) = scene.renderer(a, device, queue, 4u32, 4u32)
    check(renderer_error == ok, 22)
    var renderer = made_renderer
    let tokens = style.reference(.Light)
    let (fonts, fonts_error) = mem.alloc[shape.Font](a, 7usize)
    check(fonts_error == ok, 23)
    var face_path: str = "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf"
    if os.NATIVE_SEPARATOR == 92u8 { face_path = "C:/Windows/Fonts/segoeui.ttf" }
    let (face, face_error) = fs.read_file(a, face_path, 16777216usize)
    check(face_error == ok, 24)
    fonts[0usize] = shape.Font { id: 7u32, data: face, face_index: 0u32 }
    check(scene.register_font(&renderer, fonts[0usize]) == ok, 25)
    // v3's dialog text is Tahoma 11 px: the library's Windows controls take font 1 (id 8) to the lead (control.win3_dialog_theme)
    var theme_fonts = fonts[0usize..1usize]
    if os.NATIVE_SEPARATOR == 92u8 {
        let (tahoma, tahoma_error) = fs.read_file(a, "C:/Windows/Fonts/tahoma.ttf", 16777216usize)
        check(tahoma_error == ok, 24)
        fonts[1usize] = shape.Font { id: 8u32, data: tahoma, face_index: 0u32 }
        check(scene.register_font(&renderer, fonts[1usize]) == ok, 25)
        // Tahoma Bold (id 10): the product and version labels
        let (tahoma_bold, tahoma_bold_error) = fs.read_file(a, "C:/Windows/Fonts/tahomabd.ttf", 16777216usize)
        check(tahoma_bold_error == ok, 24)
        fonts[2usize] = shape.Font { id: 10u32, data: tahoma_bold, face_index: 0u32 }
        check(scene.register_font(&renderer, fonts[2usize]) == ok, 25)
        let (verdana_bold, verdana_bold_error) = fs.read_file(a, "C:/Windows/Fonts/verdanab.ttf", 16777216usize)
        check(verdana_bold_error == ok, 24)
        fonts[3usize] = shape.Font { id: 12u32, data: verdana_bold, face_index: 0u32 }
        check(scene.register_font(&renderer, fonts[3usize]) == ok, 25)
        let (arial, arial_error) = fs.read_file(a, "C:/Windows/Fonts/arial.ttf", 16777216usize)
        check(arial_error == ok, 24)
        fonts[4usize] = shape.Font { id: 13u32, data: arial, face_index: 0u32 }
        check(scene.register_font(&renderer, fonts[4usize]) == ok, 25)
        let (arial_bold, arial_bold_error) = fs.read_file(a, "C:/Windows/Fonts/arialbd.ttf", 16777216usize)
        check(arial_bold_error == ok, 24)
        fonts[5usize] = shape.Font { id: 14u32, data: arial_bold, face_index: 0u32 }
        check(scene.register_font(&renderer, fonts[5usize]) == ok, 25)
        let (verdana, verdana_error) = fs.read_file(a, "C:/Windows/Fonts/verdana.ttf", 16777216usize)
        check(verdana_error == ok, 24)
        fonts[6usize] = shape.Font { id: 11u32, data: verdana, face_index: 0u32 }
        check(scene.register_font(&renderer, fonts[6usize]) == ok, 25)
        theme_fonts = fonts[0usize..7usize]
    }
    let (made_runtime, runtime_error) = widget.runtime(a, &renderer, widget.Limits { max_elements: 32768usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 8u16, max_depth: 48u16, max_commands: 16384usize })
    check(runtime_error == ok, 26)
    var runtime = made_runtime
    let theme = control.Theme { tokens: &tokens, fonts: theme_fonts, language: "", runtime: &runtime }
    let (made_harness, harness_error) = testing.harness(a, &runtime, 1400u32, 900u32, 1.0)
    check(harness_error == ok, 27)
    var harness = made_harness
    if os.NATIVE_SEPARATOR == 92u8 { scene.set_text_aa(.ClearType) }
    let (frame_bytes, frame_error) = mem.alloc[u8](a, 33554432usize)
    check(frame_error == ok, 28)
    var frame = mem.arena_from(frame_bytes)
    var now = 1000000000i64


    // the first page of the Comprehensive Rules
    var rv: reportview.ReportView = zero
    rv.title = "Comprehensive Rules"
    rv.heading = "Comprehensive Rules"
    rv.page = 1usize
    rv.pages = 167usize
    var lines: [14]reportview.PageLine = zero
    lines[0usize] = reportview.PageLine { number: "1.", text: "Game Concepts", head: true }
    lines[1usize] = reportview.PageLine { number: "100.", text: "General", head: false }
    lines[2usize] = reportview.PageLine { number: "100.1.", text: "These Magic rules apply to any Magic game with two or more players, including two-player games and multiplayer games.", head: false }
    lines[3usize] = reportview.PageLine { number: "100.1a", text: "A two-player game is a game that begins with only two players.", head: false }
    lines[4usize] = reportview.PageLine { number: "100.1b", text: "A multiplayer game is a game that begins with more than two players. See section 8, \"Multiplayer Rules.\"", head: false }
    lines[5usize] = reportview.PageLine { number: "100.2.", text: "To play, each player needs their own deck of traditional Magic cards, small items to represent any tokens and counters, and some way to clearly track life totals.", head: false }
    lines[6usize] = reportview.PageLine { number: "100.2a", text: "In constructed play (a way of playing in which each player creates their own deck ahead of time), each deck has a minimum deck size of 60 cards. A constructed deck may contain any number of basic land cards and no more than four of any card with a particular English name other than basic land cards. For the purposes of deck construction, cards with interchangeable names have the same English name (see rule 201.3).", head: false }
    lines[7usize] = reportview.PageLine { number: "100.2b", text: "In limited play (a way of playing in which each player gets the same quantity of unopened Magic product such as booster packs and creates their own deck using only this product and basic land cards), each deck has a minimum deck size of 40 cards. A limited deck may contain as many duplicates of a card as are included with the product.", head: false }
    lines[8usize] = reportview.PageLine { number: "100.2c", text: "Commander decks are subject to additional deckbuilding restrictions and requirements. See rule 903, \"Commander,\" for details.", head: false }
    lines[9usize] = reportview.PageLine { number: "100.2d", text: "Some formats and casual play variants allow players to use a supplementary deck of nontraditional Magic cards (see rule 108.2a). These supplementary decks have their own deck construction rules. See rule 717, \"Attraction Cards;\" rule 901, \"Planechase;\" and rule 904, \"Archenemy.\"", head: false }
    lines[10usize] = reportview.PageLine { number: "100.3.", text: "Some cards require coins or traditional dice. Some casual variants require additional items, such as specially designated cards, nontraditional Magic cards, and specialized dice.", head: false }
    lines[11usize] = reportview.PageLine { number: "100.4.", text: "Each player may also have a sideboard, which is a group of additional cards the player may use to modify their deck between games of a match. Sideboard rules and restrictions for some formats are modified by the Magic: The Gathering Tournament Rules (found at WPN.Wizards.com/en/rules-documents).", head: false }
    lines[12usize] = reportview.PageLine { number: "100.4a", text: "In constructed play, a sideboard may contain no more than fifteen cards. The four-card limit (see rule 100.2a) applies to the combined deck and sideboard.", head: false }
    lines[13usize] = reportview.PageLine { number: "100.4b", text: "In limited play involving individual players, all cards in a player's card pool not included in their deck are in that player's sideboard.", head: false }
    rv.lines = lines[0usize..14usize]
    screens.reportview = &rv
    mtg.show_report_view(&grid)
    mem.reset(&frame, 0usize)
    let (root, build_error) = dg.build(&frame, &grid, &theme, 1280.0)
    let settled = settle(&harness, root, now)
    check(build_error == ok && settled == ok, 98)
    // the counts are against a Windows ClearType capture
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/help-game-rules@1x.png", 8usize, 31usize, 32usize, 53usize, "reportview off ", REPORTVIEW_CEILING), 99) }
    // Close closes the window
    check(tap_key(&harness, &runtime, grid.key + dg.MENU_KEY + 853500u64), 103)
    check(grid.app_open == 0u8, 104)

    // Card Quantities (CardQuantities.fr3): a title, a framed summary, a header band and eight rows, the odd lines shaded, a quantity over 4 in red
    var qv: reportview.ReportView = zero
    qv.title = "Card Quantities"
    qv.page = 1usize
    qv.pages = 1usize
    var qi: [40]reportview.PageItem = zero
    var qn = 0usize
    qi[qn] = pitem(7.559, 3.78, 702.993, 45.354, "Card Quantities", 29.0, 12u32, 0u32, 1u8, true)
    qn += 1usize
    qi[qn] = pitem(7.559, 56.693, 702.993, 45.354, "", 15.0, 11u32, 0u32, 0u8, false)
    qi[qn].frame = 1.5
    qn += 1usize
    qi[qn] = pitem(15.118, 64.252, 117.165, 30.236, "Total:", 21.0, 12u32, 0u32, 0u8, true)
    qn += 1usize
    qi[qn] = pitem(132.283, 64.252, 109.606, 30.236, "450", 21.0, 11u32, 0x000080u32, 0u8, true)
    qn += 1usize
    qi[qn] = pitem(253.229, 64.252, 196.536, 30.236, "In Excess of 4:", 21.0, 12u32, 0u32, 0u8, true)
    qn += 1usize
    qi[qn] = pitem(457.512, 64.252, 90.709, 30.236, "421", 21.0, 11u32, 0x000080u32, 0u8, true)
    qn += 1usize
    qi[qn] = pitem(37.795, 113.386 + 7.559, 275.906, 18.898, "Card", 13.0, 12u32, 0u32, 0u8, false)
    qi[qn].underline = true
    qn += 1usize
    qi[qn] = pitem(313.701, 113.386 + 7.559, 41.575, 18.898, "Qty", 13.0, 12u32, 0u32, 1u8, false)
    qi[qn].underline = true
    qn += 1usize
    let names = [8]str{ "Beast Within", "Forest", "Heroic Intervention", "Hunter's Insight", "Parallel Lives", "Silkguard", "Tangle", "Terminate" }
    let counts = [8]str{ "6", "1", "29", "43", "34", "82", "151", "104" }
    let numbers = [8]str{ "1", "2", "3", "4", "5", "6", "7", "8" }
    var qrow = 0usize
    while qrow < 8usize {
        let top = 113.386 + 34.016 + 22.677 * f32(qrow)
        if qrow % 2usize == 0usize {
            qi[qn] = pitem(3.78, top, 351.496, 18.898, "", 13.0, 11u32, 0u32, 0u8, false)
            qi[qn].fill = 0xEBEBEBu32
            qi[qn].filled = true
            qn += 1usize
        }
        qi[qn] = pitem(3.78, top, 56.693, 18.898, numbers[qrow], 13.0, 11u32, 0x000080u32, 0u8, false)
        qn += 1usize
        qi[qn] = pitem(60.472, top, 253.229, 18.898, names[qrow], 13.0, 11u32, 0x000080u32, 0u8, false)
        qn += 1usize
        var ink = 0x000080u32
        if qrow != 1usize { ink = 0xFF3C3Cu32 }
        qi[qn] = pitem(313.701, top, 41.575, 18.898, counts[qrow], 13.0, 11u32, ink, 1u8, false)
        qn += 1usize
        qrow += 1usize
    }
    qv.items = qi[0usize..qn]
    screens.reportview = &qv
    mtg.show_report_view(&grid)
    mem.reset(&frame, 0usize)
    let (qroot, qbuild_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(qbuild_error == ok && settle(&harness, qroot, now) == ok, 108)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/reports-card-quantities@1x.png", 8usize, 31usize, 32usize, 53usize, "quantities off ", QUANTITIES_CEILING), 109) }

    // Combos from Collection: the title and the summary, no rows
    var cv: reportview.ReportView = zero
    cv.title = "Combos from Collection"
    cv.page = 1usize
    cv.pages = 1usize
    var ci: [8]reportview.PageItem = zero
    var cn = title_band(ci[0usize..8usize], 0usize, "Combos from Collection")
    cn = summary(ci[0usize..8usize], cn, 15.118, 117.165, "Combos:", true, 0u32)
    cn = summary(ci[0usize..8usize], cn, 132.283, 245.669, "0", false, 0x000080u32)
    cv.items = ci[0usize..cn]
    screens.reportview = &cv
    mem.reset(&frame, 0usize)
    let (croot, cbuild_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(cbuild_error == ok && settle(&harness, croot, now) == ok, 110)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/reports-combos-from-collection@1x.png", 8usize, 31usize, 32usize, 53usize, "combos off ", COMBOS_CEILING), 111) }

    // Edition Availability: the summary, the header band and the first 21 rows (shaded odd lines, a zero percentage in red)
    var ev: reportview.ReportView = zero
    ev.title = "Edition Availability"
    ev.page = 1usize
    ev.pages = 11usize
    var ei: [160]reportview.PageItem = zero
    var en = title_band(ei[0usize..160usize], 0usize, "Edition Availability")
    en = summary(ei[0usize..160usize], en, 15.118, 117.165, "Editions:", true, 0u32)
    en = summary(ei[0usize..160usize], en, 132.283, 109.606, "472", false, 0x000080u32)
    en = summary(ei[0usize..160usize], en, 253.229, 128.504, "Available:", true, 0u32)
    en = summary(ei[0usize..160usize], en, 385.512, 117.165, "8", false, 0x000080u32)
    en = summary(ei[0usize..160usize], en, 510.237, 75.591, "Total:", true, 0u32)
    en = summary(ei[0usize..160usize], en, 593.386, 117.165, "120283", false, 0x000080u32)
    var heads = [4]reportview.PageItem{ pitem(37.795, 121.0, 257.008, 18.898, "Edition", 13.0, 12u32, 0u32, 0u8, false), pitem(423.307, 121.0, 75.591, 18.898, "Available", 13.0, 12u32, 0u32, 1u8, false), pitem(506.457, 121.0, 75.591, 18.898, "Total", 13.0, 12u32, 0u32, 1u8, false), pitem(589.607, 121.0, 120.945, 18.898, "Available (%)", 13.0, 12u32, 0u32, 1u8, false) }
    var hk = 0usize
    while hk < 4usize {
        heads[hk].underline = true
        en = put(ei[0usize..160usize], en, heads[hk])
        hk += 1usize
    }
    let editions = [21]str{ "Mystery Booster Commander Edition", "Reality Fracture", "Reality Fracture Commander", "The Zeta Set", "The Hobbit", "The Hobbit Eternal", "Marvel Super Heroes", "Marvel Super Heroes Commander", "Secrets of Strixhaven", "Secrets of Strixhaven Commander", "Secrets of Strixhaven Mystical", "Teenage Mutant Ninja Turtles", "Teenage Mutant Ninja Turtles Eternal", "Year of the Horse", "Lorwyn Eclipsed", "Lorwyn Eclipsed Commander", "Avatar: The Last Airbender", "Avatar: The Last Airbender Eternal", "Marvel Universe", "Marvel's Spider-Man", "Marvel's Spider-Man Eternal" }
    let avail = [21]str{ "0", "0", "0", "0", "0", "0", "0", "0", "0", "0", "0", "1", "0", "0", "0", "0", "0", "0", "7", "0", "0" }
    let totals = [21]str{ "80", "570", "120", "363", "336", "158", "546", "959", "546", "456", "195", "350", "167", "4", "538", "189", "608", "329", "97", "436", "26" }
    let numbers21 = [21]str{ "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21" }
    var erow = 0usize
    while erow < 21usize {
        let top = 113.386 + 34.016 + 22.677 * f32(erow)
        if erow % 2usize == 0usize {
            var shade = pitem(3.78, top, 706.772, 18.898, "", 13.0, 11u32, 0u32, 0u8, false)
            shade.fill = 0xEBEBEBu32
            shade.filled = true
            en = put(ei[0usize..160usize], en, shade)
        }
        en = put(ei[0usize..160usize], en, pitem(3.78, top, 30.236, 18.898, numbers21[erow], 13.0, 11u32, 0x000080u32, 0u8, false))
        en = put(ei[0usize..160usize], en, pitem(37.795, top, 257.008, 18.898, editions[erow], 13.0, 11u32, 0x000080u32, 0u8, false))
        en = put(ei[0usize..160usize], en, pitem(423.307, top, 75.591, 18.898, avail[erow], 13.0, 11u32, 0x000080u32, 1u8, false))
        en = put(ei[0usize..160usize], en, pitem(506.457, top, 75.591, 18.898, totals[erow], 13.0, 11u32, 0x000080u32, 1u8, false))
        var pct = "0%"
        var pct_ink = 0xFF0000u32
        if erow == 18usize {
            pct = "7%"
            pct_ink = 0x000080u32
        }
        en = put(ei[0usize..160usize], en, pitem(589.607, top, 120.945, 18.898, pct, 13.0, 11u32, pct_ink, 1u8, false))
        erow += 1usize
    }
    ev.items = ei[0usize..en]
    screens.reportview = &ev
    mem.reset(&frame, 0usize)
    let (eroot, ebuild_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(ebuild_error == ok && settle(&harness, eroot, now) == ok, 112)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/reports-edition-availability@1x.png", 8usize, 31usize, 32usize, 53usize, "editions off ", EDITIONS_CEILING), 113) }

    // Scorepad: no page frame; the opponent, deck and round boxes with their small grey labels, the three game columns under grey headers
    var sv: reportview.ReportView = zero
    sv.title = "Scorepad"
    sv.page = 1usize
    sv.pages = 1usize
    sv.unframed = true
    var si: [20]reportview.PageItem = zero
    var sn = 0usize
    var boxes = [3]reportview.PageItem{ pitem(0.0, 0.0, 520.0, 34.0, "", 11.0, 11u32, 0u32, 0u8, false), pitem(0.0, 38.0, 520.0, 34.0, "", 11.0, 11u32, 0u32, 0u8, false), pitem(524.0, 0.0, 194.111, 72.0, "", 11.0, 11u32, 0u32, 0u8, false) }
    var bk = 0usize
    while bk < 3usize {
        boxes[bk].frame = 1.0
        sn = put(si[0usize..20usize], sn, boxes[bk])
        bk += 1usize
    }
    sn = put(si[0usize..20usize], sn, pitem(4.0, 2.0, 200.0, 14.0, "OPPONENT", 9.0, 12u32, 0x808080u32, 0u8, false))
    sn = put(si[0usize..20usize], sn, pitem(4.0, 40.0, 200.0, 14.0, "DECK", 9.0, 12u32, 0x808080u32, 0u8, false))
    sn = put(si[0usize..20usize], sn, pitem(528.0, 2.0, 100.0, 14.0, "ROUND", 9.0, 12u32, 0x808080u32, 0u8, false))
    sn = put(si[0usize..20usize], sn, pitem(0.0, 55.0, 520.0, 17.0, "New Deck", 13.0, 12u32, 0u32, 0u8, false))
    let game_names = [3]str{ "GAME 1", "GAME 2", "GAME 3" }
    var gk = 0usize
    while gk < 3usize {
        let gx = 239.370 * f32(gk)
        var head = pitem(gx, 82.0, 239.370, 28.0, game_names[gk], 16.0, 12u32, 0u32, 1u8, true)
        head.frame = 1.0
        head.fill = 0xD8D8D8u32
        head.filled = true
        sn = put(si[0usize..20usize], sn, head)
        var body = pitem(gx, 110.0, 239.370, 830.0, "", 11.0, 11u32, 0u32, 0u8, false)
        body.frame = 1.0
        sn = put(si[0usize..20usize], sn, body)
        gk += 1usize
    }
    sv.items = si[0usize..sn]
    screens.reportview = &sv
    mem.reset(&frame, 0usize)
    let (sroot, sbuild_error) = dg.build(&frame, &grid, &theme, 1280.0)
    check(sbuild_error == ok && settle(&harness, sroot, now) == ok, 114)
    if os.NATIVE_SEPARATOR == 92u8 { check(measure(&harness, a, "docs/ui/looks/ref/windows/dialogs/reports-scorepad@1x.png", 8usize, 31usize, 32usize, 53usize, "scorepad off ", SCOREPAD_CEILING), 115) }
    os.exit(0)
    ret ok
}
