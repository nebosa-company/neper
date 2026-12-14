// PDF document generation (L145): a page model in points over the built-in Helvetica and
// Helvetica-Bold (WinAnsi), or embedded TrueType fonts for any other text, so a report is a
// handful of calls and the file is a plain PDF 1.4. Coordinates are points from the top left
// of the page, y growing down; a text's `y` is its baseline.
//
//   var d = document(a, max_pages, capacity, 595.0, 842.0, "Title")
//   begin_page(&d); put_text(...); put_paragraph(...); put_table(...); end_page(&d)
//   let (bytes, e) = finish(a, &d)
//
// `embed_font` puts a TrueType font in place of Helvetica (subset to the glyphs drawn, with a
// ToUnicode map so that text extraction answers the text); `add_image` and `put_image` place a
// PNG or JPEG; `put_link` makes a rectangle open a URL. Font bytes, JPEG bytes and URLs are
// kept by reference until `finish`.
//
// What is drawn: single-line text, word-wrapped paragraphs (greedy, at spaces and at `\n`;
// a word wider than the line is cut), tables (column widths, wrapped cells, a ruled
// grid, a shaded bold header row; the row height follows the tallest cell), rectangles,
// lines, polylines, polygons and circles in RGB. Text measures with the Adobe Helvetica
// metrics, so a line that fits here fits in the viewer.
//
// Not here: outlines, compression of the page content (streams are plain text, which is also
// what the byte-level fixtures compare), page breaking (the caller decides where a page ends;
// `put_table` reports where it stopped, `row_height` what a row takes), tagged or accessible
// PDF, OpenType fonts with CFF outlines, and shaping: one glyph per character, left to right,
// so no ligatures and no Arabic or Indic text.
//
// Memory: each page's content is built in a private region of `capacity` bytes taken from
// the arena at `document`, so the caller may allocate from the arena between drawing
// calls; `finish` writes the file into the arena as one allocation.
use e.algo.deflate
use e.fmt.png
use e.fmt.zlib
use e.gfx.image
use e.io
use e.mem
use e.str
use e.text.shape

error Invalid
error Unsupported
error TooLarge
error NoPage
error PageOpen

// `Third` and `Fourth` draw only once a font is embedded in them; before that they are Regular.
type Font = enum u8 { Regular, Bold, Third, Fourth }
type Color = struct { red: u8, green: u8, blue: u8 }
// An embedded font; `used` holds, per glyph, the first character drawn with it.
type Embedded = struct { data: []const u8, sub: usize, units: u32, hmtx: usize, metrics: usize, used: []u32 }
type Picture = struct { width: u32, height: u32, colors: u32, jpeg: bool, data: str, mask: str }
type Link = struct { page: usize, x: f64, y: f64, w: f64, h: f64, url: str }
type Document = struct { store: mem.Arena, pages: []str, count: usize, open: bool, content: str.Builder, width: f64, height: f64, title: str, faces: [4]Embedded, images: []Picture, image_count: usize, links: []Link, link_count: usize }

fn black() -> Color {
    ret Color { red: 0u8, green: 0u8, blue: 0u8 }
}

fn rgb(red: u8, green: u8, blue: u8) -> Color {
    ret Color { red: red, green: green, blue: blue }
}

// The WinAnsi byte for one code point, or 0 when the encoding has none (the typographic
// marks Windows-1252 keeps in 128-159).
fn winansi(code: u32) -> u8 {
    if (code >= 32u32 && code <= 126u32) || (code >= 160u32 && code <= 255u32) { ret u8(code) }
    let codes = [27]u32{ 8364u32, 8218u32, 402u32, 8222u32, 8230u32, 8224u32, 8225u32, 710u32, 8240u32, 352u32, 8249u32, 338u32, 381u32, 8216u32, 8217u32, 8220u32, 8221u32, 8226u32, 8211u32, 8212u32, 732u32, 8482u32, 353u32, 8250u32, 339u32, 382u32, 376u32 }
    let bytes = [27]u8{ 128u8, 130u8, 131u8, 132u8, 133u8, 134u8, 135u8, 136u8, 137u8, 138u8, 139u8, 140u8, 142u8, 145u8, 146u8, 147u8, 148u8, 149u8, 150u8, 151u8, 152u8, 153u8, 154u8, 155u8, 156u8, 158u8, 159u8 }
    var i = 0usize
    while i < codes.len {
        if codes[i] == code { ret bytes[i] }
        i += 1usize
    }
    ret 0u8
}

// The code point of the UTF-8 sequence at `at` and its length; length 0 when malformed.
fn decode_at(s: str, at: usize) -> (u32, usize) {
    let b = u32(s[at])
    if b < 128u32 { ret (b, 1usize) }
    var need = 0usize
    var code = 0u32
    if b >= 194u32 && b < 224u32 {
        need = 2usize
        code = b & 31u32
    } else if b >= 224u32 && b < 240u32 {
        need = 3usize
        code = b & 15u32
    } else if b >= 240u32 && b < 245u32 {
        need = 4usize
        code = b & 7u32
    } else {
        ret (0u32, 0usize)
    }
    if at + need > s.len { ret (0u32, 0usize) }
    var k = 1usize
    while k < need {
        let c = u32(s[at + k])
        if (c & 192u32) != 128u32 { ret (0u32, 0usize) }
        code = (code << 6u32) | (c & 63u32)
        k += 1usize
    }
    if (need == 3usize && code < 2048u32) || (need == 4usize && code < 65536u32) || (code >= 55296u32 && code <= 57343u32) || code > 1114111u32 { ret (0u32, 0usize) }
    ret (code, need)
}

// Advance widths in thousandths of the font size for WinAnsi bytes 32..255, generated from
// the Adobe Helvetica and Helvetica-Bold metrics (scripts/gen_pdf_write_test.py --metrics).
fn width_units(font: Font, byte: u8) -> u32 {
    let regular = [224]u16{
        278u16, 278u16, 355u16, 556u16, 556u16, 889u16, 667u16, 191u16, 333u16, 333u16, 389u16, 584u16, 278u16, 333u16, 278u16, 278u16,
        556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 278u16, 278u16, 584u16, 584u16, 584u16, 556u16,
        1015u16, 667u16, 667u16, 722u16, 722u16, 667u16, 611u16, 778u16, 722u16, 278u16, 500u16, 667u16, 556u16, 833u16, 722u16, 778u16,
        667u16, 778u16, 722u16, 667u16, 611u16, 722u16, 667u16, 944u16, 667u16, 667u16, 611u16, 278u16, 278u16, 278u16, 469u16, 556u16,
        333u16, 556u16, 556u16, 500u16, 556u16, 556u16, 278u16, 556u16, 556u16, 222u16, 222u16, 500u16, 222u16, 833u16, 556u16, 556u16,
        556u16, 556u16, 333u16, 500u16, 278u16, 556u16, 500u16, 722u16, 500u16, 500u16, 500u16, 334u16, 260u16, 334u16, 584u16, 761u16,
        556u16, 0u16, 222u16, 556u16, 333u16, 1000u16, 556u16, 556u16, 333u16, 1000u16, 667u16, 333u16, 1000u16, 0u16, 611u16, 0u16,
        0u16, 222u16, 222u16, 333u16, 333u16, 350u16, 556u16, 1000u16, 333u16, 1000u16, 500u16, 333u16, 944u16, 0u16, 500u16, 667u16,
        278u16, 333u16, 556u16, 556u16, 556u16, 556u16, 260u16, 556u16, 333u16, 737u16, 370u16, 556u16, 584u16, 333u16, 737u16, 333u16,
        400u16, 584u16, 333u16, 333u16, 333u16, 556u16, 537u16, 278u16, 333u16, 333u16, 365u16, 556u16, 834u16, 834u16, 834u16, 611u16,
        667u16, 667u16, 667u16, 667u16, 667u16, 667u16, 1000u16, 722u16, 667u16, 667u16, 667u16, 667u16, 278u16, 278u16, 278u16, 278u16,
        722u16, 722u16, 778u16, 778u16, 778u16, 778u16, 778u16, 584u16, 778u16, 722u16, 722u16, 722u16, 722u16, 667u16, 667u16, 611u16,
        556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 889u16, 500u16, 556u16, 556u16, 556u16, 556u16, 278u16, 278u16, 278u16, 278u16,
        556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 584u16, 611u16, 556u16, 556u16, 556u16, 556u16, 500u16, 556u16, 500u16,
    }
    let bold = [224]u16{
        278u16, 333u16, 474u16, 556u16, 556u16, 889u16, 722u16, 238u16, 333u16, 333u16, 389u16, 584u16, 278u16, 333u16, 278u16, 278u16,
        556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 333u16, 333u16, 584u16, 584u16, 584u16, 611u16,
        975u16, 722u16, 722u16, 722u16, 722u16, 667u16, 611u16, 778u16, 722u16, 278u16, 556u16, 722u16, 611u16, 833u16, 722u16, 778u16,
        667u16, 778u16, 722u16, 667u16, 611u16, 722u16, 667u16, 944u16, 667u16, 667u16, 611u16, 333u16, 278u16, 333u16, 584u16, 556u16,
        333u16, 556u16, 611u16, 556u16, 611u16, 556u16, 333u16, 611u16, 611u16, 278u16, 278u16, 556u16, 278u16, 889u16, 611u16, 611u16,
        611u16, 611u16, 389u16, 556u16, 333u16, 611u16, 556u16, 778u16, 556u16, 556u16, 500u16, 389u16, 280u16, 389u16, 584u16, 761u16,
        556u16, 0u16, 278u16, 556u16, 500u16, 1000u16, 556u16, 556u16, 333u16, 1000u16, 667u16, 333u16, 1000u16, 0u16, 611u16, 0u16,
        0u16, 278u16, 278u16, 500u16, 500u16, 350u16, 556u16, 1000u16, 333u16, 1000u16, 556u16, 333u16, 944u16, 0u16, 500u16, 667u16,
        278u16, 333u16, 556u16, 556u16, 556u16, 556u16, 280u16, 556u16, 333u16, 737u16, 370u16, 556u16, 584u16, 333u16, 737u16, 333u16,
        400u16, 584u16, 333u16, 333u16, 333u16, 611u16, 556u16, 278u16, 333u16, 333u16, 365u16, 556u16, 834u16, 834u16, 834u16, 611u16,
        722u16, 722u16, 722u16, 722u16, 722u16, 722u16, 1000u16, 722u16, 667u16, 667u16, 667u16, 667u16, 278u16, 278u16, 278u16, 278u16,
        722u16, 722u16, 778u16, 778u16, 778u16, 778u16, 778u16, 584u16, 778u16, 722u16, 722u16, 722u16, 722u16, 667u16, 667u16, 611u16,
        556u16, 556u16, 556u16, 556u16, 556u16, 556u16, 889u16, 556u16, 556u16, 556u16, 556u16, 556u16, 278u16, 278u16, 278u16, 278u16,
        611u16, 611u16, 611u16, 611u16, 611u16, 611u16, 611u16, 584u16, 611u16, 611u16, 611u16, 611u16, 611u16, 556u16, 611u16, 556u16,
    }
    if byte < 32u8 { ret 0u32 }
    if font == .Bold { ret u32(bold[usize(byte) - 32usize]) }
    ret u32(regular[usize(byte) - 32usize])
}

// The embedded face `font` draws with, if any: bold falls back to the regular one.
fn face_of(d: *const Document, font: Font) -> (usize, bool) {
    let slot = slot_of(font)
    if d.faces[slot].data.len != 0usize { ret (slot, true) }
    ret (0usize, d.faces[0usize].data.len != 0usize)
}

fn slot_of(font: Font) -> usize {
    if font == .Bold { ret 1usize }
    if font == .Third { ret 2usize }
    if font == .Fourth { ret 3usize }
    ret 0usize
}

fn glyph(d: *const Document, face: usize, code: u32) -> u32 {
    let id = shape.glyph_of(d.faces[face].data, d.faces[face].sub, code)
    if usize(id) >= d.faces[face].used.len { ret 0u32 }
    ret id
}

// The advance of a glyph in thousandths of the font size.
fn advance(d: *const Document, face: usize, id: u32) -> u32 {
    var entry = usize(id)
    if entry >= d.faces[face].metrics { entry = d.faces[face].metrics - 1usize }
    ret u32(u64(shape.u16_at(d.faces[face].data, d.faces[face].hmtx + 4usize * entry)) * 1000u64 / u64(d.faces[face].units))
}

// Whether `font` can draw every character of `s`, none being a control character other than
// the newline `put_paragraph` and `put_table` break on.
fn supported(d: *const Document, s: str, font: Font) -> bool {
    let (face, embedded) = face_of(d, font)
    var at = 0usize
    while at < s.len {
        let (code, length) = decode_at(s, at)
        if length == 0usize { ret false }
        if code == 10u32 {
            at += 1usize
            continue
        }
        if embedded {
            if code < 32u32 || glyph(d, face, code) == 0u32 { ret false }
        } else {
            if winansi(code) == 0u8 { ret false }
        }
        at += length
    }
    ret true
}

// Width in thousandths of the font size of s[from..to], which must be `supported`.
fn span_units(d: *const Document, s: str, from: usize, to: usize, font: Font) -> u64 {
    let (face, embedded) = face_of(d, font)
    var total = 0u64
    var at = from
    while at < to {
        let (code, length) = decode_at(s, at)
        if embedded {
            total += u64(advance(d, face, glyph(d, face, code)))
        } else {
            total += u64(width_units(font, winansi(code)))
        }
        at += length
    }
    ret total
}

// The width of `s` in points as `d` would draw it.
fn measure(d: *const Document, s: str, size: f64, font: Font) -> (f64, err) {
    if !(size > 0.0 && size < 1000.0) { ret (0.0, Invalid) }
    if !supported(d, s, font) { ret (0.0, Unsupported) }
    ret (f64(span_units(d, s, 0usize, s.len, font)) * size / 1000.0, ok)
}

// The width of `s` in points in the built-in Helvetica.
fn text_width(s: str, size: f64, font: Font) -> (f64, err) {
    var plain: Document = zero
    let (wide, wide_error) = measure(&plain, s, size, font)
    ret (wide, wide_error)
}

// ---- output primitives -------------------------------------------------------------------

// A PDF real: fixed point with `decimals` places, trailing zeros trimmed, no exponent.
fn push_real(b: *str.Builder, v: f64, decimals: u32) -> err {
    var scale = 1.0f64
    var d = 0u32
    while d < decimals {
        scale *= 10.0
        d += 1u32
    }
    var m = v
    if v < 0.0 { m = 0.0 - v }
    let n = u64(m * scale + 0.5)
    let divisor = u64(scale)
    var whole = n / divisor
    var frac = n % divisor
    if v < 0.0 && n != 0u64 { try str.push(b, "-") }
    try str.push_u64(b, whole)
    if frac > 0u64 {
        var digits = decimals
        while frac % 10u64 == 0u64 {
            frac /= 10u64
            digits -= 1u32
        }
        var buffer: [12]u8 = zero
        var i = usize(digits)
        while i > 0usize {
            buffer[i - 1usize] = 48u8 + u8(frac % 10u64)
            frac /= 10u64
            i -= 1usize
        }
        try str.push(b, ".")
        try str.push(b, buffer[0usize..usize(digits)])
    }
    ret ok
}

fn real(b: *str.Builder, v: f64) -> err {
    try push_real(b, v, 2u32)
    ret str.push(b, " ")
}

fn finite(v: f64) -> bool {
    ret v == v && v < 1.0e12 && v > -1.0e12
}

fn color_op(b: *str.Builder, c: Color, stroke: bool) -> err {
    try push_real(b, f64(c.red) / 255.0, 4u32)
    try str.push(b, " ")
    try push_real(b, f64(c.green) / 255.0, 4u32)
    try str.push(b, " ")
    try push_real(b, f64(c.blue) / 255.0, 4u32)
    if stroke { ret str.push(b, " RG ") }
    ret str.push(b, " rg ")
}

fn push_unit(b: *str.Builder, unit: u32) -> err {
    let hex = "0123456789ABCDEF"
    let digits = [4]u8{ hex[usize((unit >> 12u32) & 15u32)], hex[usize((unit >> 8u32) & 15u32)], hex[usize((unit >> 4u32) & 15u32)], hex[usize(unit & 15u32)] }
    ret str.push(b, digits[0usize..4usize])
}

// A code point as UTF-16BE hex.
fn push_code(b: *str.Builder, code: u32) -> err {
    if code <= 65535u32 { ret push_unit(b, code) }
    try push_unit(b, 55296u32 + ((code - 65536u32) >> 10u32))
    ret push_unit(b, 56320u32 + ((code - 65536u32) & 1023u32))
}

// A string operand for s[from..to]: glyph ids in hex for an embedded font; else WinAnsi
// bytes, `( ) \` escaped, bytes past 126 octal.
fn literal(d: *Document, b: *str.Builder, s: str, from: usize, to: usize, font: Font) -> err {
    let (face, embedded) = face_of(d, font)
    if embedded {
        try str.push(b, "<")
        var next = from
        while next < to {
            let (code, length) = decode_at(s, next)
            let id = glyph(d, face, code)
            var used = d.faces[face].used
            if used[usize(id)] == 0u32 { used[usize(id)] = code }
            try push_unit(b, id)
            next += length
        }
        ret str.push(b, ">")
    }
    try str.push(b, "(")
    var at = from
    while at < to {
        let (code, length) = decode_at(s, at)
        let byte = winansi(code)
        if byte == 40u8 || byte == 41u8 || byte == 92u8 {
            let pair = [2]u8{ 92u8, byte }
            try str.push(b, pair[0usize..2usize])
        } else if byte > 126u8 {
            let octal = [4]u8{ 92u8, 48u8 + byte / 64u8, 48u8 + byte / 8u8 % 8u8, 48u8 + byte % 8u8 }
            try str.push(b, octal[0usize..4usize])
        } else {
            let one = [1]u8{ byte }
            try str.push(b, one[0usize..1usize])
        }
        at += length
    }
    ret str.push(b, ")")
}

fn font_name(d: *const Document, font: Font) -> str {
    if font == .Bold { ret "/F2 " }
    if font == .Third && d.faces[2usize].data.len != 0usize { ret "/F3 " }
    if font == .Fourth && d.faces[3usize].data.len != 0usize { ret "/F4 " }
    ret "/F1 "
}

// Turns what follows `quarter` degrees (90, 180 or 270) clockwise about (x, y), until `unturn`.
fn turn(d: *Document, x: f64, y: f64, quarter: u32) -> err {
    if !d.open { ret NoPage }
    if !finite(x) || !finite(y) || (quarter != 90u32 && quarter != 180u32 && quarter != 270u32) { ret Invalid }
    let start_at = d.content.len
    var done = false
    defer {
        if !done { d.content.len = start_at }
    }
    let b = &d.content
    let px = x
    let py = d.height - y
    var matrix = "q -1 0 0 -1 "
    var e = 2.0 * px
    var f = 2.0 * py
    if quarter == 90u32 {
        matrix = "q 0 -1 1 0 "
        e = px - py
        f = py + px
    }
    if quarter == 270u32 {
        matrix = "q 0 1 -1 0 "
        e = px + py
        f = py - px
    }
    try full(str.push(b, matrix))
    try full(real(b, e))
    try full(real(b, f))
    try full(str.push(b, "cm\n"))
    done = true
    ret ok
}

fn unturn(d: *Document) -> err {
    if !d.open { ret NoPage }
    ret full(str.push(&d.content, "Q\n"))
}

// ---- document ----------------------------------------------------------------------------

// A document of at most `max_pages` pages whose page content will fit `capacity` bytes in all.
fn document(a: *mem.Arena, max_pages: usize, capacity: usize, width: f64, height: f64, title: str) -> (Document, err) {
    if max_pages == 0usize || max_pages > 4096usize || capacity == 0usize { ret (zero, Invalid) }
    if !(width >= 1.0 && width <= 14400.0 && height >= 1.0 && height <= 14400.0) { ret (zero, Invalid) }
    if title.len > 256usize { ret (zero, Invalid) }
    var checked = 0usize
    while checked < title.len {
        let (code, length) = decode_at(title, checked)
        if length == 0usize || code < 32u32 { ret (zero, Invalid) }
        checked += length
    }
    let (region, region_error) = mem.alloc[u8](a, capacity)
    if region_error != ok { ret (zero, region_error) }
    let (pages, pages_error) = mem.alloc[str](a, max_pages)
    if pages_error != ok { ret (zero, pages_error) }
    var d: Document = zero
    d.store = mem.arena_from(region)
    d.pages = pages
    d.count = 0usize
    d.open = false
    d.width = width
    d.height = height
    d.title = title
    let (images, images_error) = mem.alloc[Picture](a, 256usize)
    if images_error != ok { ret (zero, images_error) }
    let (links, links_error) = mem.alloc[Link](a, 1024usize)
    if links_error != ok { ret (zero, links_error) }
    d.images = images
    d.links = links
    ret (d, ok)
}

// Draws `slot` in the TrueType font `data` from here on, in place of Helvetica; the bold slot
// falls back to the regular one. Before the first page; `data` must outlive `finish`.
fn embed_font(a: *mem.Arena, d: *Document, slot: Font, data: []const u8) -> err {
    if d.open || d.count != 0usize { ret Invalid }
    let font = shape.Font { id: 0u32, data: data, face_index: 0u32 }
    if shape.validate_font(font) != ok { ret Invalid }
    let (_glyf, has_glyf) = shape.find_table(font, 0x676C7966u32)
    let (_loca, has_loca) = shape.find_table(font, 0x6C6F6361u32)
    if !has_glyf || !has_loca { ret Unsupported }
    let (cmap, _has_cmap) = shape.find_table(font, shape.TAG_CMAP)
    let (sub, has_sub) = shape.cmap_subtable(data, cmap)
    if !has_sub { ret Unsupported }
    let (head, _has_head) = shape.find_table(font, shape.TAG_HEAD)
    let (hhea, _has_hhea) = shape.find_table(font, shape.TAG_HHEA)
    let (hmtx, _has_hmtx) = shape.find_table(font, shape.TAG_HMTX)
    let (maxp, _has_maxp) = shape.find_table(font, shape.TAG_MAXP)
    let glyphs = usize(shape.u16_at(data, maxp.at + 4usize))
    let metrics = usize(shape.u16_at(data, hhea.at + 34usize))
    if glyphs == 0usize || metrics == 0usize { ret Invalid }
    let (used, used_error) = mem.alloc[u32](a, glyphs)
    if used_error != ok { ret used_error }
    var at = 0usize
    while at < glyphs {
        used[at] = 0u32
        at += 1usize
    }
    let index = slot_of(slot)
    d.faces[index] = Embedded { data: data, sub: sub, units: shape.u16_at(data, head.at + 18usize), hmtx: hmtx.at, metrics: metrics, used: used }
    ret ok
}

// Width, height and component count of a baseline or progressive JPEG.
fn jpeg_header(data: []const u8) -> (u32, u32, u32, bool) {
    var at = 2usize
    while at + 4usize <= data.len {
        if data[at] != 255u8 { ret (0u32, 0u32, 0u32, false) }
        let marker = data[at + 1usize]
        if marker == 255u8 {
            at += 1usize
        } else if marker == 1u8 || (marker >= 208u8 && marker <= 216u8) {
            at += 2usize
        } else {
            if marker >= 192u8 && marker <= 194u8 {
                if at + 10usize > data.len { ret (0u32, 0u32, 0u32, false) }
                ret (shape.u16_at(data, at + 7usize), shape.u16_at(data, at + 5usize), u32(data[at + 9usize]), true)
            }
            at += 2usize + usize(shape.u16_at(data, at + 2usize))
        }
    }
    ret (0u32, 0u32, 0u32, false)
}

// `data` as a zlib stream.
fn deflated(a: *mem.Arena, data: []const u8) -> (str, err) {
    let (room, room_error) = mem.alloc[u8](a, zlib.storage_required(.Balanced) + 8usize)
    if room_error != ok { ret ("", room_error) }
    let skew = (8usize - mem.address_of(&room[0usize]) % 8usize) % 8usize
    let (out, out_error) = mem.alloc[u8](a, data.len + data.len / 8usize + 1024usize)
    if out_error != ok { ret ("", out_error) }
    var state = io.SliceWriter { data: out, off: 0usize }
    let (made, made_error) = zlib.writer(room[skew..], io.slice_writer(&state), .Balanced)
    if made_error != ok { ret ("", made_error) }
    var packer = made
    var at = 0usize
    while at < data.len {
        let (taken, write_error) = zlib.write(&packer, data[at..])
        if write_error != ok { ret ("", write_error) }
        at += taken
    }
    let end_error = zlib.finish(&packer)
    if end_error != ok { ret ("", end_error) }
    ret (out[0usize..state.off], ok)
}

// Takes a PNG or JPEG file and answers the number `put_image` places it by. An image is
// written once however many pages show it. A CMYK JPEG is `Unsupported`.
fn add_image(a: *mem.Arena, d: *Document, data: []const u8) -> (usize, err) {
    if d.image_count == d.images.len { ret (0usize, TooLarge) }
    var picture: Picture = zero
    if data.len > 4usize && data[0usize] == 255u8 && data[1usize] == 216u8 {
        let (wide, high, colors, found) = jpeg_header(data)
        if !found || wide == 0u32 || high == 0u32 { ret (0usize, Invalid) }
        if colors != 1u32 && colors != 3u32 { ret (0usize, Unsupported) }
        picture = Picture { width: wide, height: high, colors: colors, jpeg: true, data: data, mask: "" }
    } else {
        var source = io.SliceReader { data: data, off: 0usize }
        var options: png.DecodeOptions = zero
        options.verify_crc = true
        let (decoded, decode_error) = png.decode(a, io.slice_reader(&source), options)
        if decode_error != ok { ret (0usize, decode_error) }
        let gray = decoded.format == .R8
        var channels = 3usize
        if gray { channels = 1usize }
        let count = usize(decoded.width) * usize(decoded.height)
        let (samples, samples_error) = mem.alloc[u8](a, count * channels)
        if samples_error != ok { ret (0usize, samples_error) }
        let (alphas, alphas_error) = mem.alloc[u8](a, count)
        if alphas_error != ok { ret (0usize, alphas_error) }
        var clear = false
        var y = 0usize
        while y < usize(decoded.height) {
            var x = 0usize
            while x < usize(decoded.width) {
                let out = y * usize(decoded.width) + x
                if gray {
                    samples[out] = decoded.pixels[y * decoded.stride + x]
                } else {
                    let from = y * decoded.stride + 4usize * x
                    samples[3usize * out] = decoded.pixels[from]
                    samples[3usize * out + 1usize] = decoded.pixels[from + 1usize]
                    samples[3usize * out + 2usize] = decoded.pixels[from + 2usize]
                    alphas[out] = decoded.pixels[from + 3usize]
                    if alphas[out] != 255u8 { clear = true }
                }
                x += 1usize
            }
            y += 1usize
        }
        let (packed, packed_error) = deflated(a, samples)
        if packed_error != ok { ret (0usize, packed_error) }
        var mask: str = ""
        if clear {
            let (soft, soft_error) = deflated(a, alphas)
            if soft_error != ok { ret (0usize, soft_error) }
            mask = soft
        }
        picture = Picture { width: decoded.width, height: decoded.height, colors: u32(channels), jpeg: false, data: packed, mask: mask }
    }
    d.images[d.image_count] = picture
    d.image_count += 1usize
    ret (d.image_count - 1usize, ok)
}

// The image in the box whose top left is (x, y), stretched to `w` by `h` points.
fn put_image(d: *Document, number: usize, x: f64, y: f64, w: f64, h: f64) -> err {
    if !d.open { ret NoPage }
    if number >= d.image_count || !finite(x) || !finite(y) || !finite(w) || !finite(h) || w <= 0.0 || h <= 0.0 { ret Invalid }
    let start_at = d.content.len
    var done = false
    defer {
        if !done { d.content.len = start_at }
    }
    let b = &d.content
    try full(str.push(b, "q "))
    try full(real(b, w))
    try full(str.push(b, "0 0 "))
    try full(real(b, h))
    try full(real(b, x))
    try full(real(b, d.height - y - h))
    try full(str.push(b, "cm /Im"))
    try full(str.push_usize(b, number))
    try full(str.push(b, " Do Q\n"))
    done = true
    ret ok
}

// Makes the box on this page open `url`: printable ASCII, percent-encoded by the caller.
fn put_link(d: *Document, x: f64, y: f64, w: f64, h: f64, url: str) -> err {
    if !d.open { ret NoPage }
    if !finite(x) || !finite(y) || !finite(w) || !finite(h) || w <= 0.0 || h <= 0.0 || url.len == 0usize || url.len > 2048usize { ret Invalid }
    var at = 0usize
    while at < url.len {
        if url[at] < 33u8 || url[at] > 126u8 { ret Invalid }
        at += 1usize
    }
    if d.link_count == d.links.len { ret TooLarge }
    d.links[d.link_count] = Link { page: d.count, x: x, y: y, w: w, h: h, url: url }
    d.link_count += 1usize
    ret ok
}

fn begin_page(d: *Document) -> err {
    if d.open { ret PageOpen }
    if d.count == d.pages.len { ret TooLarge }
    let (b, b_error) = str.builder(&d.store, 0usize)
    if b_error != ok { ret TooLarge }
    d.content = b
    d.open = true
    ret ok
}

fn end_page(d: *Document) -> err {
    if !d.open { ret NoPage }
    d.pages[d.count] = str.done(&d.content)
    d.count += 1usize
    d.open = false
    ret ok
}

// One drawing call's emission: a failed push means the page region is full.
fn full(e: err) -> err {
    if e == ok { ret ok }
    ret TooLarge
}

// A line of text with its baseline at `y`, starting at `x`.
fn put_text(d: *Document, x: f64, y: f64, size: f64, font: Font, ink: Color, s: str) -> err {
    if !d.open { ret NoPage }
    if !finite(x) || !finite(y) || !(size > 0.0 && size < 1000.0) { ret Invalid }
    if !supported(d, s, font) { ret Unsupported }
    var i = 0usize
    while i < s.len {
        if s[i] == 10u8 { ret Invalid }
        i += 1usize
    }
    let start_at = d.content.len
    var done = false
    defer {
        if !done { d.content.len = start_at }
    }
    let b = &d.content
    try full(str.push(b, "q "))
    try full(color_op(b, ink, false))
    try full(str.push(b, "BT "))
    try full(str.push(b, font_name(d, font)))
    try full(push_real(b, size, 2u32))
    try full(str.push(b, " Tf "))
    try full(real(b, x))
    try full(real(b, d.height - y))
    try full(str.push(b, "Td "))
    try full(literal(d, b, s, 0usize, s.len, font))
    try full(str.push(b, " Tj ET Q\n"))
    done = true
    ret ok
}

// The end of the next line of `s` starting at `from`, where the following line starts, and
// the line's width in thousandths. A line breaks at a space once a further word would pass
// `limit`, or at a newline; the spaces at a soft break are dropped.
fn next_line(d: *const Document, s: str, from: usize, limit: f64, size: f64, font: Font) -> (usize, usize, u64) {
    var i = from
    var line_end = from
    var units = 0u64
    var empty = true
    while true {
        if i >= s.len { ret (line_end, s.len, units) }
        if s[i] == 10u8 { ret (line_end, i + 1usize, units) }
        var k = i
        while k < s.len && s[k] == 32u8 { k += 1usize }
        var j = k
        while j < s.len && s[j] != 32u8 && s[j] != 10u8 { j += 1usize }
        let token = span_units(d, s, i, j, font)
        if !empty && f64(units + token) * size / 1000.0 > limit {
            // Break here; the next line starts at the word, the spaces are dropped.
            ret (line_end, k, units)
        }
        if empty && f64(token) * size / 1000.0 > limit {
            // A word wider than the line is cut at the last character that fits.
            var cut = i
            var taken = 0u64
            while cut < j {
                let (_code, length) = decode_at(s, cut)
                let more = span_units(d, s, cut, cut + length, font)
                if cut > k && f64(taken + more) * size / 1000.0 > limit { ret (cut, cut, taken) }
                taken += more
                cut += length
            }
        }
        units += token
        line_end = j
        empty = false
        i = j
    }
    ret (line_end, s.len, units)
}

// How many lines `s` takes at `limit` points wide.
fn count_lines(d: *const Document, s: str, limit: f64, size: f64, font: Font) -> usize {
    var lines = 0usize
    var at = 0usize
    while true {
        let (end, next, units) = next_line(d, s, at, limit, size, font)
        lines += 1usize
        if next >= s.len { break }
        at = next
    }
    ret lines
}

// Word-wrapped text in a column `width` wide, first baseline at `y`, lines `leading` apart.
// Returns the baseline the next line would take and the number of lines drawn.
fn put_paragraph(d: *Document, x: f64, y: f64, width: f64, size: f64, leading: f64, font: Font, ink: Color, s: str) -> (f64, usize, err) {
    if !d.open { ret (0.0, 0usize, NoPage) }
    if !finite(x) || !finite(y) || !(size > 0.0 && size < 1000.0) || !(width > 0.0 && width < 100000.0) || !(leading > 0.0 && leading < 10000.0) { ret (0.0, 0usize, Invalid) }
    if !supported(d, s, font) { ret (0.0, 0usize, Unsupported) }
    let start_at = d.content.len
    var done = false
    defer {
        if !done { d.content.len = start_at }
    }
    let b = &d.content
    var lines = 0usize
    var at = 0usize
    var baseline = y
    while true {
        let (end, next, units) = next_line(d, s, at, width, size, font)
        let e1 = full(str.push(b, "q "))
        if e1 != ok { ret (0.0, 0usize, e1) }
        let e2 = full(color_op(b, ink, false))
        if e2 != ok { ret (0.0, 0usize, e2) }
        let e3 = full(str.push(b, "BT "))
        if e3 != ok { ret (0.0, 0usize, e3) }
        let e4 = full(str.push(b, font_name(d, font)))
        if e4 != ok { ret (0.0, 0usize, e4) }
        let e5 = full(push_real(b, size, 2u32))
        if e5 != ok { ret (0.0, 0usize, e5) }
        let e6 = full(str.push(b, " Tf "))
        if e6 != ok { ret (0.0, 0usize, e6) }
        let e7 = full(real(b, x))
        if e7 != ok { ret (0.0, 0usize, e7) }
        let e8 = full(real(b, d.height - baseline))
        if e8 != ok { ret (0.0, 0usize, e8) }
        let e9 = full(str.push(b, "Td "))
        if e9 != ok { ret (0.0, 0usize, e9) }
        let e10 = full(literal(d, b, s, at, end, font))
        if e10 != ok { ret (0.0, 0usize, e10) }
        let e11 = full(str.push(b, " Tj ET Q\n"))
        if e11 != ok { ret (0.0, 0usize, e11) }
        lines += 1usize
        baseline += leading
        if next >= s.len { break }
        at = next
    }
    done = true
    ret (baseline, lines, ok)
}

fn fill_rect(d: *Document, x: f64, y: f64, w: f64, h: f64, ink: Color) -> err {
    if !d.open { ret NoPage }
    if !finite(x) || !finite(y) || !finite(w) || !finite(h) || w <= 0.0 || h <= 0.0 { ret Invalid }
    let start_at = d.content.len
    var done = false
    defer {
        if !done { d.content.len = start_at }
    }
    let b = &d.content
    try full(str.push(b, "q "))
    try full(color_op(b, ink, false))
    try full(real(b, x))
    try full(real(b, d.height - y - h))
    try full(real(b, w))
    try full(real(b, h))
    try full(str.push(b, "re f Q\n"))
    done = true
    ret ok
}

fn stroke_rect(d: *Document, x: f64, y: f64, w: f64, h: f64, line_width: f64, ink: Color) -> err {
    if !d.open { ret NoPage }
    if !finite(x) || !finite(y) || !finite(w) || !finite(h) || w <= 0.0 || h <= 0.0 || !(line_width > 0.0 && line_width < 1000.0) { ret Invalid }
    let start_at = d.content.len
    var done = false
    defer {
        if !done { d.content.len = start_at }
    }
    let b = &d.content
    try full(str.push(b, "q "))
    try full(color_op(b, ink, true))
    try full(real(b, line_width))
    try full(str.push(b, "w "))
    try full(real(b, x))
    try full(real(b, d.height - y - h))
    try full(real(b, w))
    try full(real(b, h))
    try full(str.push(b, "re S Q\n"))
    done = true
    ret ok
}

fn draw_line(d: *Document, x1: f64, y1: f64, x2: f64, y2: f64, line_width: f64, ink: Color) -> err {
    if !d.open { ret NoPage }
    if !finite(x1) || !finite(y1) || !finite(x2) || !finite(y2) || !(line_width > 0.0 && line_width < 1000.0) { ret Invalid }
    let start_at = d.content.len
    var done = false
    defer {
        if !done { d.content.len = start_at }
    }
    let b = &d.content
    try full(str.push(b, "q "))
    try full(color_op(b, ink, true))
    try full(real(b, line_width))
    try full(str.push(b, "w "))
    try full(real(b, x1))
    try full(real(b, d.height - y1))
    try full(str.push(b, "m "))
    try full(real(b, x2))
    try full(real(b, d.height - y2))
    try full(str.push(b, "l S Q\n"))
    done = true
    ret ok
}

// A path through the points: filled and closed, or stroked open.
fn draw_path(d: *Document, xs: []const f64, ys: []const f64, filled: bool, line_width: f64, ink: Color) -> err {
    if !d.open { ret NoPage }
    if xs.len != ys.len || xs.len < 2usize || (filled && xs.len < 3usize) { ret Invalid }
    if !(line_width > 0.0 && line_width < 1000.0) { ret Invalid }
    var point = 0usize
    while point < xs.len {
        if !finite(xs[point]) || !finite(ys[point]) { ret Invalid }
        point += 1usize
    }
    let start_at = d.content.len
    var done = false
    defer {
        if !done { d.content.len = start_at }
    }
    let b = &d.content
    try full(str.push(b, "q "))
    try full(color_op(b, ink, !filled))
    if !filled {
        try full(real(b, line_width))
        try full(str.push(b, "w "))
    }
    var i = 0usize
    while i < xs.len {
        try full(real(b, xs[i]))
        try full(real(b, d.height - ys[i]))
        if i == 0usize {
            try full(str.push(b, "m "))
        } else {
            try full(str.push(b, "l "))
        }
        i += 1usize
    }
    if filled {
        try full(str.push(b, "h f Q\n"))
    } else {
        try full(str.push(b, "S Q\n"))
    }
    done = true
    ret ok
}

// A filled circle as four cubic Beziers (control distance 0.5523 r).
fn fill_circle(d: *Document, cx: f64, cy: f64, r: f64, ink: Color) -> err {
    if !d.open { ret NoPage }
    if !finite(cx) || !finite(cy) || !(r > 0.0 && r < 100000.0) { ret Invalid }
    let k = r * 0.5523
    let xs = [12]f64{ cx + r, cx + r, cx + k, cx, cx - k, cx - r, cx - r, cx - r, cx - k, cx, cx + k, cx + r }
    let ys = [12]f64{ cy, cy - k, cy - r, cy - r, cy - r, cy - k, cy, cy + k, cy + r, cy + r, cy + r, cy + k }
    let start_at = d.content.len
    var done = false
    defer {
        if !done { d.content.len = start_at }
    }
    let b = &d.content
    try full(str.push(b, "q "))
    try full(color_op(b, ink, false))
    try full(real(b, xs[0usize]))
    try full(real(b, d.height - ys[0usize]))
    try full(str.push(b, "m "))
    var i = 1usize
    while i < 12usize {
        try full(real(b, xs[i]))
        try full(real(b, d.height - ys[i]))
        if i % 3usize == 0usize { try full(str.push(b, "c ")) }
        i += 1usize
    }
    // The last segment closes on the start point.
    try full(real(b, xs[0usize]))
    try full(real(b, d.height - ys[0usize]))
    try full(str.push(b, "c f Q\n"))
    done = true
    ret ok
}

// The height `put_table` gives a row: its tallest cell's lines at `leading` plus 2 * pad.
// The cells must be `supported` and no more than `widths`.
fn row_height(d: *const Document, widths: []const f64, row: []const str, size: f64, leading: f64, pad: f64, head: bool) -> f64 {
    var font: Font = .Regular
    if head { font = .Bold }
    var tallest = 1usize
    var c = 0usize
    while c < row.len {
        let n = count_lines(d, row[c], widths[c] - 2.0 * pad, size, font)
        if n > tallest { tallest = n }
        c += 1usize
    }
    ret f64(tallest) * leading + 2.0 * pad
}

// A table: `widths` are the column widths, each row a slice of cell texts (fewer than
// `widths.len` leaves the rest empty), the first row a shaded bold header when `header` is
// set. Cell text is wrapped inside `pad` points of its cell; the row height is the tallest
// cell's lines at `leading` plus 2 * pad. Returns the y of the table's bottom edge.
fn put_table(d: *Document, x: f64, y: f64, widths: []const f64, rows: []const []const str, size: f64, leading: f64, pad: f64, header: bool, ink: Color, rule: Color) -> (f64, err) {
    if !d.open { ret (0.0, NoPage) }
    if widths.len == 0usize || !finite(x) || !finite(y) || !(size > 0.0 && size < 1000.0) || !(leading > 0.0 && leading < 10000.0) || !(pad >= 0.0 && pad < 1000.0) { ret (0.0, Invalid) }
    var c = 0usize
    while c < widths.len {
        if !(widths[c] > 2.0 * pad && widths[c] < 100000.0) { ret (0.0, Invalid) }
        c += 1usize
    }
    var row_at = 0usize
    while row_at < rows.len {
        let row = rows[row_at]
        if row.len > widths.len { ret (0.0, Invalid) }
        var cell_at = 0usize
        var checked: Font = .Regular
        if header && row_at == 0usize { checked = .Bold }
        while cell_at < row.len {
            if !supported(d, row[cell_at], checked) { ret (0.0, Unsupported) }
            cell_at += 1usize
        }
        row_at += 1usize
    }
    let start_at = d.content.len
    var done = false
    defer {
        if !done { d.content.len = start_at }
    }
    var top = y
    var r = 0usize
    while r < rows.len {
        let row = rows[r]
        let head = header && r == 0usize
        var font: Font = .Regular
        if head { font = .Bold }
        let height = row_height(d, widths, row, size, leading, pad, head)
        var left = x
        c = 0usize
        while c < widths.len {
            if head {
                let shade_error = fill_rect(d, left, top, widths[c], height, rgb(238u8, 238u8, 238u8))
                if shade_error != ok { ret (0.0, shade_error) }
            }
            let box_error = stroke_rect(d, left, top, widths[c], height, 0.5, rule)
            if box_error != ok { ret (0.0, box_error) }
            if c < row.len && row[c].len > 0usize {
                let (next_baseline, drawn, text_error) = put_paragraph(d, left + pad, top + pad + size, widths[c] - 2.0 * pad, size, leading, font, ink, row[c])
                if text_error != ok { ret (0.0, text_error) }
            }
            left += widths[c]
            c += 1usize
        }
        top += height
        r += 1usize
    }
    done = true
    ret (top, ok)
}

// ---- the file ----------------------------------------------------------------------------

fn push_padded(b: *str.Builder, v: usize, digits: usize) -> err {
    var buffer: [10]u8 = zero
    var n = v
    var i = digits
    while i > 0usize {
        buffer[i - 1usize] = 48u8 + u8(n % 10usize)
        n /= 10usize
        i -= 1usize
    }
    ret str.push(b, buffer[0usize..digits])
}

fn push_utf16_hex(b: *str.Builder, s: str) -> err {
    try str.push(b, "<FEFF")
    var at = 0usize
    while at < s.len {
        let (code, length) = decode_at(s, at)
        try push_code(b, code)
        at += length
    }
    ret str.push(b, ">")
}

// ---- the font subset ---------------------------------------------------------------------

// Where glyph `id`'s outline lies in the file.
fn glyph_span(data: []const u8, loca: usize, glyf: usize, long: bool, id: usize) -> (usize, usize) {
    if long { ret (glyf + usize(shape.u32_at(data, loca + 4usize * id)), glyf + usize(shape.u32_at(data, loca + 4usize * id + 4usize))) }
    ret (glyf + 2usize * usize(shape.u16_at(data, loca + 2usize * id)), glyf + 2usize * usize(shape.u16_at(data, loca + 2usize * id + 2usize)))
}

fn put_be(out: []u8, at: usize, value: u32, width: usize) {
    var rest = value
    var left = width
    while left > 0usize {
        left = left - 1usize
        out[at + left] = u8(rest % 256u32)
        rest = rest / 256u32
    }
}

fn checksum(data: []const u8, from: usize, to: usize) -> u32 {
    var total = 0u64
    var at = from
    while at < to {
        total = (total + u64(shape.u32_at(data, at))) % 4294967296u64
        at += 4usize
    }
    ret u32(total)
}

// The font with only the drawn glyphs' outlines, and those their composites name. Glyph ids
// stay, so the text needs no map to them.
fn subset(a: *mem.Arena, f: *const Embedded) -> (str, err) {
    let font = shape.Font { id: 0u32, data: f.data, face_index: 0u32 }
    let (head, _a) = shape.find_table(font, shape.TAG_HEAD)
    let (glyf, _b) = shape.find_table(font, 0x676C7966u32)
    let (loca, _c) = shape.find_table(font, 0x6C6F6361u32)
    let long = shape.u16_at(f.data, head.at + 50usize) != 0u32
    let glyphs = f.used.len
    let (keep, keep_error) = mem.alloc[bool](a, glyphs)
    if keep_error != ok { ret ("", keep_error) }
    var id = 0usize
    while id < glyphs {
        keep[id] = id == 0usize || f.used[id] != 0u32
        id += 1usize
    }
    var added = true
    while added {
        added = false
        id = 0usize
        while id < glyphs {
            if keep[id] {
                let (from, to) = glyph_span(f.data, loca.at, glyf.at, long, id)
                // A negative contour count marks a composite.
                if to > from + 10usize && to <= f.data.len && shape.u16_at(f.data, from) >= 32768u32 {
                    var at = from + 10usize
                    var more = true
                    while more && at + 4usize <= to {
                        let flags = shape.u16_at(f.data, at)
                        let part = usize(shape.u16_at(f.data, at + 2usize))
                        if part < glyphs && !keep[part] {
                            keep[part] = true
                            added = true
                        }
                        at += 6usize
                        if (flags & 1u32) != 0u32 { at += 2usize }
                        if (flags & 8u32) != 0u32 { at += 2usize }
                        if (flags & 64u32) != 0u32 { at += 4usize }
                        if (flags & 128u32) != 0u32 { at += 8usize }
                        more = (flags & 32u32) != 0u32
                    }
                }
            }
            id += 1usize
        }
    }
    var outlines = 0usize
    id = 0usize
    while id < glyphs {
        let (from, to) = glyph_span(f.data, loca.at, glyf.at, long, id)
        if keep[id] && to > from && to <= f.data.len { outlines += (to - from + 3usize) / 4usize * 4usize }
        id += 1usize
    }
    // The tables in tag order: cvt, fpgm, glyf, head, hhea, hmtx, loca, maxp, prep.
    let tags = [9]u32{ 0x63767420u32, 0x6670676Du32, 0x676C7966u32, 0x68656164u32, 0x68686561u32, 0x686D7478u32, 0x6C6F6361u32, 0x6D617870u32, 0x70726570u32 }
    var lengths: [9]usize = zero
    var sources: [9]usize = zero
    var count = 0usize
    var total = 0usize
    var t = 0usize
    while t < 9usize {
        let (table, found) = shape.find_table(font, tags[t])
        if found {
            sources[t] = table.at
            lengths[t] = table.len
            if t == 2usize { lengths[t] = outlines }
            if t == 6usize { lengths[t] = 4usize * (glyphs + 1usize) }
            count += 1usize
            total += (lengths[t] + 3usize) / 4usize * 4usize
        }
        t += 1usize
    }
    let base = 12usize + 16usize * count
    let (out, out_error) = mem.alloc[u8](a, base + total)
    if out_error != ok { ret ("", out_error) }
    var clear = 0usize
    while clear < out.len {
        out[clear] = 0u8
        clear += 1usize
    }
    put_be(out, 0usize, 65536u32, 4usize)
    put_be(out, 4usize, u32(count), 2usize)
    var power = 1usize
    var log = 0usize
    while power * 2usize <= count {
        power = power * 2usize
        log += 1usize
    }
    put_be(out, 6usize, u32(16usize * power), 2usize)
    put_be(out, 8usize, u32(log), 2usize)
    put_be(out, 10usize, u32(16usize * (count - power)), 2usize)
    var offsets: [9]usize = zero
    var next = base
    t = 0usize
    while t < 9usize {
        if lengths[t] != 0usize {
            offsets[t] = next
            next += (lengths[t] + 3usize) / 4usize * 4usize
        }
        t += 1usize
    }
    t = 0usize
    while t < 9usize {
        if lengths[t] != 0usize && t != 2usize && t != 6usize {
            var i = 0usize
            while i < lengths[t] {
                out[offsets[t] + i] = f.data[sources[t] + i]
                i += 1usize
            }
        }
        t += 1usize
    }
    // head: no file checksum yet, and the loca written below is the long one.
    put_be(out, offsets[3usize] + 8usize, 0u32, 4usize)
    put_be(out, offsets[3usize] + 50usize, 1u32, 2usize)
    var written = 0usize
    id = 0usize
    while id < glyphs {
        put_be(out, offsets[6usize] + 4usize * id, u32(written), 4usize)
        let (from, to) = glyph_span(f.data, loca.at, glyf.at, long, id)
        if keep[id] && to > from && to <= f.data.len {
            var i = 0usize
            while i < to - from {
                out[offsets[2usize] + written + i] = f.data[from + i]
                i += 1usize
            }
            written += (to - from + 3usize) / 4usize * 4usize
        }
        id += 1usize
    }
    put_be(out, offsets[6usize] + 4usize * glyphs, u32(written), 4usize)
    var record = 12usize
    t = 0usize
    while t < 9usize {
        if lengths[t] != 0usize {
            put_be(out, record, tags[t], 4usize)
            put_be(out, record + 4usize, checksum(out, offsets[t], offsets[t] + lengths[t]), 4usize)
            put_be(out, record + 8usize, u32(offsets[t]), 4usize)
            put_be(out, record + 12usize, u32(lengths[t]), 4usize)
            record += 16usize
        }
        t += 1usize
    }
    let sum = u64(checksum(out, 0usize, out.len))
    put_be(out, offsets[3usize] + 8usize, u32((2981146554u64 + 4294967296u64 - sum) % 4294967296u64), 4usize)
    ret (out, ok)
}

// ---- the objects -------------------------------------------------------------------------

fn open_object(b: *str.Builder, offsets: []usize, number: usize) -> err {
    offsets[number] = b.len
    try str.push_usize(b, number)
    ret str.push(b, " 0 obj\n")
}

fn push_ref(b: *str.Builder, number: usize) -> err {
    try str.push_usize(b, number)
    ret str.push(b, " 0 R")
}

// A font unit value in thousandths of the size, after a space.
fn push_metric(b: *str.Builder, value: i32, units: u32) -> err {
    var scaled = i64(value) * 1000i64 / i64(units)
    try str.push(b, " ")
    if scaled < 0i64 {
        try str.push(b, "-")
        scaled = 0i64 - scaled
    }
    ret str.push_u64(b, u64(scaled))
}

fn push_stream(b: *str.Builder, dictionary: str, data: str) -> err {
    try str.push(b, "<< /Length ")
    try str.push_usize(b, data.len)
    try str.push(b, dictionary)
    try str.push(b, " >>\nstream\n")
    try str.push(b, data)
    ret str.push(b, "\nendstream\nendobj\n")
}

fn face_name(b: *str.Builder, face: usize) -> err {
    try str.push(b, "/AAAAAA+NeperFont")
    ret str.push_usize(b, face)
}

// The ToUnicode map of a face: the character each drawn glyph came from.
fn to_unicode(a: *mem.Arena, d: *const Document, face: usize) -> (str, err) {
    let used = d.faces[face].used
    var mapped = 0usize
    var id = 1usize
    while id < used.len {
        if used[id] != 0u32 { mapped += 1usize }
        id += 1usize
    }
    let (made, made_error) = str.builder(a, 0usize)
    if made_error != ok { ret ("", made_error) }
    var map = made
    try str.push(&map, "/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n/CMapName /Adobe-Identity-UCS def\n/CMapType 2 def\n1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n")
    var left = mapped
    var room = 0usize
    id = 1usize
    while id < used.len {
        if used[id] != 0u32 {
            if room == 0usize {
                room = left
                if room > 100usize { room = 100usize }
                left = left - room
                try str.push_usize(&map, room)
                try str.push(&map, " beginbfchar\n")
            }
            try str.push(&map, "<")
            try push_unit(&map, u32(id))
            try str.push(&map, "> <")
            try push_code(&map, used[id])
            try str.push(&map, ">\n")
            room = room - 1usize
            if room == 0usize { try str.push(&map, "endbfchar\n") }
        }
        id += 1usize
    }
    try str.push(&map, "endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend")
    ret (str.done(&map), ok)
}

// The five objects of an embedded font, numbered from `first`: the Type0 font, its CIDFont,
// the descriptor, the compressed font file (`size` bytes uncompressed) and the ToUnicode map.
fn font_objects(b: *str.Builder, offsets: []usize, d: *const Document, face: usize, first: usize, program: str, size: usize, map: str) -> err {
    let data = d.faces[face].data
    let units = d.faces[face].units
    let used = d.faces[face].used
    try open_object(b, offsets, first)
    try str.push(b, "<< /Type /Font /Subtype /Type0 /BaseFont ")
    try face_name(b, face)
    try str.push(b, " /Encoding /Identity-H /DescendantFonts [")
    try push_ref(b, first + 1usize)
    try str.push(b, "] /ToUnicode ")
    try push_ref(b, first + 4usize)
    try str.push(b, " >>\nendobj\n")
    try open_object(b, offsets, first + 1usize)
    try str.push(b, "<< /Type /Font /Subtype /CIDFontType2 /BaseFont ")
    try face_name(b, face)
    try str.push(b, " /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /CIDToGIDMap /Identity /FontDescriptor ")
    try push_ref(b, first + 2usize)
    try str.push(b, " /DW 1000 /W [")
    var id = 1usize
    while id < used.len {
        if used[id] != 0u32 {
            try str.push(b, " ")
            try str.push_usize(b, id)
            try str.push(b, " [")
            try str.push_u64(b, u64(advance(d, face, u32(id))))
            try str.push(b, "]")
        }
        id += 1usize
    }
    try str.push(b, " ] >>\nendobj\n")
    let font = shape.Font { id: 0u32, data: data, face_index: 0u32 }
    let (head, _a) = shape.find_table(font, shape.TAG_HEAD)
    let (hhea, _b) = shape.find_table(font, shape.TAG_HHEA)
    try open_object(b, offsets, first + 2usize)
    try str.push(b, "<< /Type /FontDescriptor /FontName ")
    try face_name(b, face)
    try str.push(b, " /Flags 4 /ItalicAngle 0 /StemV 80 /FontBBox [")
    var corner = 0usize
    while corner < 4usize {
        try push_metric(b, shape.i16_at(data, head.at + 36usize + 2usize * corner), units)
        corner += 1usize
    }
    try str.push(b, " ] /Ascent")
    try push_metric(b, shape.i16_at(data, hhea.at + 4usize), units)
    try str.push(b, " /Descent")
    try push_metric(b, shape.i16_at(data, hhea.at + 6usize), units)
    try str.push(b, " /CapHeight")
    try push_metric(b, shape.i16_at(data, hhea.at + 4usize), units)
    try str.push(b, " /FontFile2 ")
    try push_ref(b, first + 3usize)
    try str.push(b, " >>\nendobj\n")
    try open_object(b, offsets, first + 3usize)
    try str.push(b, "<< /Filter /FlateDecode /Length1 ")
    try str.push_usize(b, size)
    try str.push(b, " /Length ")
    try str.push_usize(b, program.len)
    try str.push(b, " >>\nstream\n")
    try str.push(b, program)
    try str.push(b, "\nendstream\nendobj\n")
    try open_object(b, offsets, first + 4usize)
    ret push_stream(b, "", map)
}

// The file: catalog, page tree, the two Helveticas, the information dictionary, a page and
// its content stream per page, then the embedded fonts, the images and the links, the
// cross-reference table and the trailer.
fn finish(a: *mem.Arena, d: *Document) -> (str, err) {
    if d.open { ret (zero, PageOpen) }
    if d.count == 0usize { ret (zero, NoPage) }
    // The font programs first: the file's builder holds the arena's end from then on.
    var programs: [4]str = zero
    var sizes: [4]usize = zero
    var maps: [4]str = zero
    var fonts: [4]usize = zero
    var next_object = 6usize + 2usize * d.count
    var f = 0usize
    while f < 4usize {
        if d.faces[f].data.len != 0usize {
            let (whole, whole_error) = subset(a, &d.faces[f])
            if whole_error != ok { ret (zero, whole_error) }
            let (packed, packed_error) = deflated(a, whole)
            if packed_error != ok { ret (zero, packed_error) }
            programs[f] = packed
            let (map, map_error) = to_unicode(a, d, f)
            if map_error != ok { ret (zero, map_error) }
            maps[f] = map
            sizes[f] = whole.len
            fonts[f] = next_object
            next_object += 5usize
        }
        f += 1usize
    }
    let first_image = next_object
    var i = 0usize
    while i < d.image_count {
        next_object += 1usize
        if d.images[i].mask.len != 0usize { next_object += 1usize }
        i += 1usize
    }
    let first_link = next_object
    let objects = first_link + d.link_count - 1usize
    var regular = 3usize
    var bold = 4usize
    if fonts[0usize] != 0usize {
        regular = fonts[0usize]
        bold = fonts[0usize]
    }
    if fonts[1usize] != 0usize { bold = fonts[1usize] }
    let (offsets, offsets_error) = mem.alloc[usize](a, objects + 1usize)
    if offsets_error != ok { ret (zero, offsets_error) }
    var (b, b_error) = str.builder(a, 0usize)
    if b_error != ok { ret (zero, b_error) }
    try str.push(&b, "%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets[1usize] = b.len
    try str.push(&b, "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n")
    offsets[2usize] = b.len
    try str.push(&b, "2 0 obj\n<< /Type /Pages /Count ")
    try str.push_usize(&b, d.count)
    try str.push(&b, " /Kids [")
    var p = 0usize
    while p < d.count {
        if p > 0usize { try str.push(&b, " ") }
        try str.push_usize(&b, 6usize + 2usize * p)
        try str.push(&b, " 0 R")
        p += 1usize
    }
    try str.push(&b, "] >>\nendobj\n")
    offsets[3usize] = b.len
    try str.push(&b, "3 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>\nendobj\n")
    offsets[4usize] = b.len
    try str.push(&b, "4 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>\nendobj\n")
    offsets[5usize] = b.len
    try str.push(&b, "5 0 obj\n<< ")
    if d.title.len > 0usize {
        try str.push(&b, "/Title ")
        try push_utf16_hex(&b, d.title)
        try str.push(&b, " ")
    }
    try str.push(&b, "/Producer (Neper e.fmt.pdf.write) >>\nendobj\n")
    p = 0usize
    while p < d.count {
        let page_number = 6usize + 2usize * p
        offsets[page_number] = b.len
        try str.push_usize(&b, page_number)
        try str.push(&b, " 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ")
        try real(&b, d.width)
        try real(&b, d.height)
        try str.push(&b, "] /Resources << /Font << /F1 ")
        try push_ref(&b, regular)
        try str.push(&b, " /F2 ")
        try push_ref(&b, bold)
        if fonts[2usize] != 0usize {
            try str.push(&b, " /F3 ")
            try push_ref(&b, fonts[2usize])
        }
        if fonts[3usize] != 0usize {
            try str.push(&b, " /F4 ")
            try push_ref(&b, fonts[3usize])
        }
        try str.push(&b, " >>")
        if d.image_count != 0usize {
            try str.push(&b, " /XObject <<")
            var object = first_image
            i = 0usize
            while i < d.image_count {
                try str.push(&b, " /Im")
                try str.push_usize(&b, i)
                try str.push(&b, " ")
                try push_ref(&b, object)
                object += 1usize
                if d.images[i].mask.len != 0usize { object += 1usize }
                i += 1usize
            }
            try str.push(&b, " >>")
        }
        try str.push(&b, " >> /Contents ")
        try push_ref(&b, page_number + 1usize)
        var linked = false
        i = 0usize
        while i < d.link_count {
            if d.links[i].page == p {
                if !linked { try str.push(&b, " /Annots [") } else { try str.push(&b, " ") }
                linked = true
                try push_ref(&b, first_link + i)
            }
            i += 1usize
        }
        if linked { try str.push(&b, "]") }
        try str.push(&b, " >>\nendobj\n")
        offsets[page_number + 1usize] = b.len
        try str.push_usize(&b, page_number + 1usize)
        try str.push(&b, " 0 obj\n<< /Length ")
        try str.push_usize(&b, d.pages[p].len)
        try str.push(&b, " >>\nstream\n")
        try str.push(&b, d.pages[p])
        try str.push(&b, "endstream\nendobj\n")
        p += 1usize
    }
    f = 0usize
    while f < 4usize {
        if fonts[f] != 0usize { try font_objects(&b, offsets, d, f, fonts[f], programs[f], sizes[f], maps[f]) }
        f += 1usize
    }
    var object = first_image
    i = 0usize
    while i < d.image_count {
        let picture = d.images[i]
        try open_object(&b, offsets, object)
        try str.push(&b, "<< /Type /XObject /Subtype /Image /Width ")
        try str.push_u64(&b, u64(picture.width))
        try str.push(&b, " /Height ")
        try str.push_u64(&b, u64(picture.height))
        if picture.colors == 1u32 { try str.push(&b, " /ColorSpace /DeviceGray") } else { try str.push(&b, " /ColorSpace /DeviceRGB") }
        try str.push(&b, " /BitsPerComponent 8")
        if picture.jpeg { try str.push(&b, " /Filter /DCTDecode") } else { try str.push(&b, " /Filter /FlateDecode") }
        if picture.mask.len != 0usize {
            try str.push(&b, " /SMask ")
            try push_ref(&b, object + 1usize)
        }
        try str.push(&b, " /Length ")
        try str.push_usize(&b, picture.data.len)
        try str.push(&b, " >>\nstream\n")
        try str.push(&b, picture.data)
        try str.push(&b, "\nendstream\nendobj\n")
        object += 1usize
        if picture.mask.len != 0usize {
            try open_object(&b, offsets, object)
            try str.push(&b, "<< /Type /XObject /Subtype /Image /Width ")
            try str.push_u64(&b, u64(picture.width))
            try str.push(&b, " /Height ")
            try str.push_u64(&b, u64(picture.height))
            try str.push(&b, " /ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /FlateDecode /Length ")
            try str.push_usize(&b, picture.mask.len)
            try str.push(&b, " >>\nstream\n")
            try str.push(&b, picture.mask)
            try str.push(&b, "\nendstream\nendobj\n")
            object += 1usize
        }
        i += 1usize
    }
    i = 0usize
    while i < d.link_count {
        let link = d.links[i]
        try open_object(&b, offsets, first_link + i)
        try str.push(&b, "<< /Type /Annot /Subtype /Link /Border [0 0 0] /Rect [")
        try real(&b, link.x)
        try real(&b, d.height - link.y - link.h)
        try real(&b, link.x + link.w)
        try real(&b, d.height - link.y)
        try str.push(&b, "] /A << /S /URI /URI (")
        var at = 0usize
        while at < link.url.len {
            if link.url[at] == 40u8 || link.url[at] == 41u8 || link.url[at] == 92u8 { try str.push(&b, "\\") }
            try str.push(&b, link.url[at..at + 1usize])
            at += 1usize
        }
        try str.push(&b, ") >> >>\nendobj\n")
        i += 1usize
    }
    let xref = b.len
    try str.push(&b, "xref\n0 ")
    try str.push_usize(&b, objects + 1usize)
    try str.push(&b, "\n0000000000 65535 f \n")
    var n = 1usize
    while n <= objects {
        try push_padded(&b, offsets[n], 10usize)
        try str.push(&b, " 00000 n \n")
        n += 1usize
    }
    try str.push(&b, "trailer\n<< /Size ")
    try str.push_usize(&b, objects + 1usize)
    try str.push(&b, " /Root 1 0 R /Info 5 0 R >>\nstartxref\n")
    try str.push_usize(&b, xref)
    try str.push(&b, "\n%%EOF\n")
    let out = str.done(&b)
    ret (out, ok)
}
