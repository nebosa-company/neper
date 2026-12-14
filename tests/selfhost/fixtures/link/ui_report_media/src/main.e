// `e.ui.report` with pictures, colours, turned text, columns, conditional styles and a second
// source, drawn by `e.ui.reportdraw` to PDF and to pixels, and a cross-tab laid out and written as
// CSV. With a path the report's PDF is written there; with `print` and a path it is also printed
// to Windows' "Microsoft Print to PDF". Every check has its own exit code.
use e.fmt.pdf as pdf
use e.fmt.png
use e.fs
use e.gfx.image
use e.io
use e.mem
use e.os
use e.os.shell
use e.str
use e.ui.report as rp
use e.ui.reportdraw as draw

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn text(value: str) -> rp.Cell {
    ret rp.Cell { text: value, number: 0.0, numeric: false }
}

fn number(value: str, amount: f64) -> rp.Cell {
    ret rp.Cell { text: value, number: amount, numeric: true }
}

fn label(x: f32, y: f32, width: f32, height: f32, body: str, look: rp.Look, rules: []const rp.Rule) -> rp.Element {
    ret rp.Element { kind: .Text, x: x, y: y, width: width, height: height, text: body, size: 8.0, bold: false, align: .Left, border: false, grow: false, look: look, rules: rules }
}

fn band(kind: rp.BandKind, height: f32, elements: []const rp.Element, columns: usize) -> rp.Band {
    ret rp.Band { kind: kind, height: height, elements: elements, level: 0usize, page_break_before: false, columns: columns }
}

fn count_items(laid: rp.Layout, wanted: str) -> usize {
    var found = 0usize
    var p = 0usize
    while p < laid.pages.len {
        var i = 0usize
        while i < laid.pages[p].items.len {
            if str.contains(laid.pages[p].items[i].text, wanted) { found += 1usize }
            i += 1usize
        }
        p += 1usize
    }
    ret found
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (regular, regular_error) = fs.read_file(a, "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf", 4194304usize)
    check(regular_error == ok, 1)
    let (bold, bold_error) = fs.read_file(a, "docs/ui/looks/ref/linux/fonts/Cantarell-Bold.ttf", 4194304usize)
    check(bold_error == ok, 2)

    // A blue 4x4 picture.
    var pixels: [64]u8 = zero
    var i = 0usize
    while i < 16usize {
        pixels[4usize * i + 2usize] = 255u8
        pixels[4usize * i + 3usize] = 255u8
        i += 1usize
    }
    let (blue, blue_error) = image.make_const(pixels[0..], 4u32, 4u32, 16usize, .Rgba8, .Straight)
    check(blue_error == ok, 3)
    let (png_room, png_room_error) = mem.alloc[u8](a, 4096usize)
    check(png_room_error == ok, 4)
    var png_state = io.SliceWriter { data: png_room, off: 0usize }
    var png_writer = io.slice_writer(&png_state)
    var png_options: png.EncodeOptions = zero
    check(png.encode(&png_writer, blue, png_options) == ok, 5)

    let faces = [2][]const u8{ regular, bold }
    let pictures = [1]draw.Picture{ draw.Picture { name: "blue", data: png_room[0usize..png_state.off] } }
    let assets = draw.Assets { faces: faces[0..], pictures: pictures[0..] }

    let columns = [3]str{ "Name", "Amount", "Photo" }
    let (cells, cells_error) = mem.alloc[rp.Cell](a, 36usize)
    check(cells_error == ok, 6)
    let names = [4]str{ "Ada", "Brno", "Cleo", "Dag" }
    var r = 0usize
    while r < 12usize {
        cells[3usize * r] = text(names[r % 4usize])
        if r == 5usize { cells[3usize * r + 1usize] = number("90", 90.0) } else { cells[3usize * r + 1usize] = number("10", 10.0) }
        cells[3usize * r + 2usize] = text("blue")
        r += 1usize
    }
    let note_columns = [2]str{ "Name", "Note" }
    let notes = [4]rp.Cell{ text("Cleo"), text("first note"), text("Cleo"), text("second note") }

    var red: rp.Look = zero
    red.ink = 16711680u32
    red.fill = 16776960u32
    red.filled = true
    var upright: rp.Look = zero
    upright.turn = 90u32
    let rules = [1]rp.Rule{ rp.Rule { field: "Amount", compare: .Greater, value: "50", look: red } }
    let header = [1]rp.Element{ label(0.0, 0.0, 180.0, 12.0, "Za\xc5\xbc\xc3\xb3\xc5\x82\xc4\x87 [PAGE]/[PAGES]", zero, zero) }
    var picture_element = label(40.0, 0.0, 16.0, 16.0, "[Photo]", zero, zero)
    picture_element.kind = .Image
    let detail = [3]rp.Element{ label(0.0, 0.0, 38.0, 10.0, "[Name] [Amount]", zero, rules[0..]), picture_element, label(60.0, 0.0, 10.0, 30.0, "turned", upright, zero) }
    let sub = [1]rp.Element{ label(10.0, 0.0, 120.0, 10.0, "[Name]: [Note]", zero, zero) }
    let bands = [3]rp.Band{ band(.PageHeader, 14.0, header[0..], 1usize), band(.Detail, 32.0, detail[0..], 2usize), band(.SubDetail, 10.0, sub[0..], 1usize) }
    let source = rp.Source { columns: columns[0..], cells: cells, rows: 12usize }
    let second = rp.Source { columns: note_columns[0..], cells: notes[0..], rows: 2usize }
    var report = rp.Report { page_width: 200.0, page_height: 120.0, margin_left: 10.0, margin_top: 10.0, margin_right: 10.0, margin_bottom: 10.0, bands: bands[0..], groups: zero, source: source, sort: false, second: second, link: "Name" }

    let (fonts, fonts_error) = draw.metrics(a, assets)
    check(fonts_error == ok, 7)
    let (laid, layout_error) = rp.layout(a, &report, draw.measure(fonts))
    check(layout_error == ok, 8)
    check(laid.pages.len >= 2usize, 9)
    check(count_items(laid, "/") == laid.pages.len, 10)
    // Cleo stands on three rows, each followed by both notes.
    check(count_items(laid, "first note") == 3usize && count_items(laid, "second note") == 3usize, 11)
    check(count_items(laid, "turned") == 12usize, 12)
    var reds = 0usize
    var yellow = 0usize
    var right_column = 0usize
    var turned = 0usize
    var k = 0usize
    while k < laid.pages[0usize].items.len {
        let item = laid.pages[0usize].items[k]
        if item.kind == .Text && item.look.ink == 16711680u32 { reds += 1usize }
        if item.kind == .Fill && item.look.fill == 16776960u32 { yellow += 1usize }
        if item.kind == .Image && item.x > 100.0 { right_column += 1usize }
        if item.look.turn == 90u32 { turned += 1usize }
        k += 1usize
    }
    check(right_column >= 1usize && turned >= 2usize, 13)
    check(count_items(laid, "90") == 1usize, 14)

    let (bytes, bytes_error) = draw.to_pdf(a, laid, assets, 200.0, 120.0, "report")
    check(bytes_error == ok, 15)
    if args.len == 2usize { check(fs.write_file(a, args[1usize], bytes) == ok, 16) }
    let (read, read_error) = pdf.pages(a, bytes)
    check(read_error == ok && read.len == laid.pages.len, 17)
    check(str.contains(read[0usize], "Za\xc5\xbc\xc3\xb3\xc5\x82\xc4\x87") && str.contains(read[0usize], "turned"), 18)
    check(str.contains(bytes, "cm\n") && str.contains(bytes, "/Im0 Do"), 19)

    // Every page draws to pixels, and the first shows the picture, the paper and ink.
    var page = 0usize
    while page < laid.pages.len {
        let (view, view_error) = draw.render_page(a, assets, laid.pages[page], 200.0, 120.0, 2.0)
        check(view_error == ok && view.width == 400u32 && view.height == 240u32, 20)
        if page == 0usize {
            var blues = 0usize
            var whites = 0usize
            var darks = 0usize
            var yellows = 0usize
            var at = 0usize
            while at < 400usize * 240usize {
                let red_part = view.pixels[4usize * at]
                let green_part = view.pixels[4usize * at + 1usize]
                let blue_part = view.pixels[4usize * at + 2usize]
                if red_part < 40u8 && green_part < 40u8 && blue_part > 200u8 { blues += 1usize }
                if red_part > 250u8 && green_part > 250u8 && blue_part > 250u8 { whites += 1usize }
                if red_part < 100u8 && green_part < 100u8 && blue_part < 100u8 { darks += 1usize }
                if red_part > 250u8 && green_part > 250u8 && blue_part < 10u8 { yellows += 1usize }
                at += 1usize
            }
            check(blues > 500usize, 21)
            check(whites > 40000usize && darks > 200usize, 22)
        }
        page += 1usize
    }

    // A cross-tab: its CSV holds the cells the pages show, and its titles head every page.
    let sales_columns = [3]str{ "Region", "Quarter", "Sales" }
    let (sales, sales_error) = mem.alloc[rp.Cell](a, 3usize * 40usize)
    check(sales_error == ok, 23)
    let regions = [10]str{ "North", "South", "East", "West", "Up", "Down", "Left", "Right", "In", "Out, far" }
    r = 0usize
    while r < 40usize {
        sales[3usize * r] = text(regions[r % 10usize])
        if r % 4usize < 2usize { sales[3usize * r + 1usize] = text("Q1") } else { sales[3usize * r + 1usize] = text("Q2") }
        sales[3usize * r + 2usize] = number("5", 5.0)
        r += 1usize
    }
    let down = [1]str{ "Region" }
    let over = [1]str{ "Quarter" }
    let cross = rp.Cross { rows: down[0..], columns: over[0..], value: "Sales", aggregate: .Sum, decimals: 0usize, totals: true }
    let (table, table_error) = rp.crosstab(a, rp.Source { columns: sales_columns[0..], cells: sales, rows: 40usize }, cross)
    check(table_error == ok && table.columns.len == 4usize && table.rows == 11usize, 24)
    let (csv, csv_error) = rp.table_csv(a, table)
    check(csv_error == ok, 25)
    check(str.contains(csv, "Region,Q1,Q2,Total\r\n") && str.contains(csv, "\"Out, far\",10,10,20\r\n") && str.contains(csv, "Total,100,100,200\r\n"), 26)
    var (grid, grid_error) = rp.table_report(a, table, 200.0, 100.0, 10.0, 8.0)
    check(grid_error == ok, 27)
    let (pages, pages_error) = rp.layout(a, &grid, draw.measure(fonts))
    check(pages_error == ok && pages.pages.len >= 2usize, 28)
    check(count_items(pages, "Region") == pages.pages.len, 29)
    // Every row of the table is on exactly one page.
    r = 0usize
    while r < table.rows {
        check(count_items(pages, table.cells[r * 4usize].text) >= 1usize, 30)
        r += 1usize
    }

    // A matrix has two fields down the side. A cell too long for its column wraps and is not cut.
    let both = [2]str{ "Region", "Quarter" }
    let matrix = rp.Cross { rows: both[0..], columns: down[0..], value: "Sales", aggregate: .Count, decimals: 0usize, totals: false }
    let (wide_table, wide_error) = rp.crosstab(a, rp.Source { columns: sales_columns[0..], cells: sales, rows: 40usize }, matrix)
    check(wide_error == ok && wide_table.columns.len == 11usize, 37)
    let (wide_csv, wide_csv_error) = rp.table_csv(a, wide_table)
    check(wide_csv_error == ok && str.contains(wide_csv, "Region / Quarter,") && str.contains(wide_csv, "North / Q1,"), 38)
    var (narrow, narrow_error) = rp.table_report(a, wide_table, 200.0, 200.0, 10.0, 8.0)
    check(narrow_error == ok, 39)
    let (wrapped, wrapped_error) = rp.layout(a, &narrow, draw.measure(fonts))
    check(wrapped_error == ok, 40)
    var joined_room: [8192]u8 = zero
    var used = 0usize
    var k2 = 0usize
    while k2 < wrapped.pages[0usize].items.len {
        let part = wrapped.pages[0usize].items[k2].text
        check(used + part.len <= joined_room.len, 41)
        mem.copy[u8](joined_room[used..], part)
        used += part.len
        k2 += 1usize
    }
    // The first title is wider than its column; every letter of it is still on the page.
    check(str.contains(joined_room[0usize..used], "Region") && str.contains(joined_room[0usize..used], "Quarter"), 42)
    check(count_items(wrapped, "Quarter") == 0usize, 43)

    if args.len == 3usize {
        let (printer, printer_error) = shell.printer_open(a, "Microsoft Print to PDF")
        check(printer_error == ok, 31)
        var (job, job_error) = shell.print_job_start(a, printer, "report", args[2usize])
        check(job_error == ok, 32)
        check(draw.print(a, &job, laid, assets, 200.0, 120.0, 150u32) == ok, 33)
        check(job.pages == u32(laid.pages.len), 34)
        check(shell.print_job_end(a, &job) == ok, 35)
        check(shell.printer_close(a, printer) == ok, 36)
    }
    ret ok
}
