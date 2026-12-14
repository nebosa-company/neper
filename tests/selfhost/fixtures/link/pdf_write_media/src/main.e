// `e.fmt.pdf.write` with pictures, an embedded font and a link: text outside WinAnsi comes
// back out of the file, a PNG with alpha and a JPEG are placed, a rectangle opens a URL, and
// a word wider than its column is cut. Ghostscript and pdffonts accepted the file when the
// fixture was written. With a second argument the file is also written there. Every check has
// its own exit code.
use e.fmt.jpeg
use e.fmt.pdf as pdf
use e.fmt.pdf.write as w
use e.fmt.png
use e.fs
use e.gfx.image
use e.io
use e.mem
use e.os
use e.str

// "Zazolc gesla jazn" in its Polish letters.
fn polish() -> str { ret "Za\xc5\xbc\xc3\xb3\xc5\x82\xc4\x87 g\xc4\x99\xc5\x9bl\xc4\x85 ja\xc5\xba\xc5\x84" }

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (regular, regular_error) = fs.read_file(a, "docs/ui/looks/ref/linux/fonts/Cantarell-Regular.ttf", 4194304usize)
    check(regular_error == ok, 1)
    let (bold, bold_error) = fs.read_file(a, "docs/ui/looks/ref/linux/fonts/Cantarell-Bold.ttf", 4194304usize)
    check(bold_error == ok, 2)

    // A 4x4 picture, half of it see-through.
    var pixels: [64]u8 = zero
    var i = 0usize
    while i < 16usize {
        pixels[4usize * i] = 200u8
        pixels[4usize * i + 2usize] = u8(i * 16usize)
        pixels[4usize * i + 3usize] = 255u8
        if i >= 8usize { pixels[4usize * i + 3usize] = 80u8 }
        i += 1usize
    }
    let (picture, picture_error) = image.make_const(pixels[0..], 4u32, 4u32, 16usize, .Rgba8, .Straight)
    check(picture_error == ok, 3)
    let (png_room, png_room_error) = mem.alloc[u8](a, 4096usize)
    check(png_room_error == ok, 4)
    var png_state = io.SliceWriter { data: png_room, off: 0usize }
    var png_writer = io.slice_writer(&png_state)
    var png_options: png.EncodeOptions = zero
    check(png.encode(&png_writer, picture, png_options) == ok, 5)
    let (jpeg_room, jpeg_room_error) = mem.alloc[u8](a, 8192usize)
    check(jpeg_room_error == ok, 6)
    var jpeg_state = io.SliceWriter { data: jpeg_room, off: 0usize }
    var jpeg_writer = io.slice_writer(&jpeg_state)
    check(jpeg.encode(&jpeg_writer, picture, jpeg.EncodeOptions { quality: 90u8, progressive: false }) == ok, 7)

    var (d, d_error) = w.document(a, 4usize, 65536usize, 595.0, 842.0, polish())
    if d_error != ok { os.exit(8) }
    check(w.embed_font(a, &d, .Regular, "not a font at all") == w.Invalid, 9)
    check(w.embed_font(a, &d, .Regular, regular) == ok, 10)
    check(w.embed_font(a, &d, .Bold, bold) == ok, 11)
    let (first, first_error) = w.add_image(a, &d, png_room[0usize..png_state.off])
    check(first_error == ok && first == 0usize, 12)
    let (second, second_error) = w.add_image(a, &d, jpeg_room[0usize..jpeg_state.off])
    check(second_error == ok && second == 1usize, 13)
    let (_none, none_error) = w.add_image(a, &d, "neither a PNG nor a JPEG")
    check(none_error != ok, 14)

    check(w.begin_page(&d) == ok, 15)
    check(w.embed_font(a, &d, .Regular, regular) == w.Invalid, 16)
    check(w.put_text(&d, 72.0, 90.0, 18.0, .Bold, w.black(), polish()) == ok, 17)
    check(w.put_text(&d, 72.0, 120.0, 11.0, .Regular, w.black(), "office (fi) \\ 12.50") == ok, 18)
    // A character the font has no glyph for.
    check(w.put_text(&d, 72.0, 130.0, 11.0, .Regular, w.black(), "\xe4\xb8\xad") == w.Unsupported, 19)
    let (wide, wide_error) = w.measure(&d, "iiii", 10.0, .Regular)
    let (wider, wider_error) = w.measure(&d, "WWWW", 10.0, .Regular)
    check(wide_error == ok && wider_error == ok && wide > 0.0 && wider > wide, 20)

    let long_word = [1]str{ "Unbrokenunbrokenunbrokenunbrokenunbrokenunbroken" }
    let widths = [1]f64{ 80.0 }
    check(w.row_height(&d, widths[0..], long_word[0..], 10.0, 12.0, 4.0, false) > 40.0, 21)
    let rows = [2][]const str{ long_word[0..], long_word[0..] }
    let (bottom, table_error) = w.put_table(&d, 72.0, 150.0, widths[0..], rows[0..], 10.0, 12.0, 4.0, true, w.black(), w.black())
    check(table_error == ok && bottom > 230.0, 22)

    check(w.put_image(&d, 0usize, 300.0, 150.0, 80.0, 80.0) == ok, 23)
    check(w.put_image(&d, 1usize, 400.0, 150.0, 80.0, 80.0) == ok, 24)
    check(w.put_image(&d, 2usize, 400.0, 150.0, 80.0, 80.0) == w.Invalid, 25)
    check(w.put_link(&d, 72.0, 78.0, 200.0, 16.0, "https://example.com/a_(b)") == ok, 26)
    check(w.put_link(&d, 72.0, 78.0, 200.0, 16.0, "has a space") == w.Invalid, 27)
    check(w.end_page(&d) == ok, 28)
    check(w.begin_page(&d) == ok, 29)
    check(w.put_text(&d, 72.0, 72.0, 10.0, .Regular, w.black(), polish()) == ok, 30)
    check(w.end_page(&d) == ok, 31)
    let (bytes, bytes_error) = w.finish(a, &d)
    check(bytes_error == ok, 32)
    if args.len > 1usize { check(fs.write_file(a, args[1usize], bytes) == ok, 33) }

    check(str.contains(bytes, "/Subtype /Link") && str.contains(bytes, "/URI (https://example.com/a_\\(b\\))"), 34)
    check(str.contains(bytes, "/DCTDecode") && str.contains(bytes, "/SMask") && str.contains(bytes, "/FontFile2"), 35)
    // The subset, not the whole fonts, went in.
    check(bytes.len < regular.len / 2usize + bold.len / 2usize, 36)
    let (pages, read_error) = pdf.pages(a, bytes)
    check(read_error == ok && pages.len == 2usize, 37)
    check(str.contains(pages[0usize], polish()) && str.contains(pages[0usize], "office (fi)") && str.contains(pages[1usize], polish()), 38)
    ret ok
}
