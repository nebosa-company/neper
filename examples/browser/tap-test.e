// Exercises the link-tap path the windowed app takes: a tap records has_activated, then
// browser.pump runs page.click (dispatch_mouse) and take_activated -> navigate. Run with --arena 4g.
use e.fs
use e.io
use e.mem
use e.net.fetch as fetch
use e.os
use e.str
use e.text.fontset as fontset
use e.ui.browser as browser
use e.ui.html_view as view
use e.web.shell as shell

type Face = struct { file: str, family: str, weight: u32, italic: bool }

fn add_faces(a: *mem.Arena, set: *fontset.Set, faces: []const Face) -> usize {
    var added = 0usize
    var i = 0usize
    while i < faces.len {
        let (bytes, e) = fs.read_file(a, faces[i].file, 33554432usize)
        if e == ok {
            if fontset.add(set, faces[i].family, faces[i].weight, faces[i].italic, bytes, 0u32) == ok { added += 1usize }
        }
        i += 1usize
    }
    ret added
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (made, made_error) = fontset.new(a)
    if made_error != ok { os.exit(3i32) }
    var fonts = made
    let faces = [4]Face {
        Face { file: "C:/Windows/Fonts/arial.ttf", family: "Arial", weight: 400u32, italic: false },
        Face { file: "C:/Windows/Fonts/arialbd.ttf", family: "Arial", weight: 700u32, italic: false },
        Face { file: "C:/Windows/Fonts/times.ttf", family: "Times New Roman", weight: 400u32, italic: false },
        Face { file: "C:/Windows/Fonts/cour.ttf", family: "Courier New", weight: 400u32, italic: false }
    }
    if add_faces(a, &fonts, faces[0usize..4usize]) == 0usize { os.exit(4i32) }
    fontset.set_generic(&fonts, "sans-serif", "Arial")
    fontset.set_generic(&fonts, "serif", "Times New Roman")
    fontset.set_generic(&fonts, "monospace", "Courier New")
    fontset.set_generic(&fonts, "system-ui", "Arial")

    let (cl, client_error) = fetch.client(a, fetch.default_config(""), 256usize)
    if client_error != ok { os.exit(7i32) }
    var client = cl
    let (sh, shell_error) = shell.new(a, &client, &fonts, 1100.0f32, 700.0f32)
    if shell_error != ok { os.exit(8i32) }

    let (t0, open_error) = shell.open_tab(sh, "http://127.0.0.1:8766/index.html")
    if open_error != ok { os.exit(9i32) }

    // Find the "rules" link position via link_at (hit testing), like gesture_view's .Tap does.
    var link_x: f32 = 0.0
    var link_y: f32 = 0.0
    var found_link = false
    var sx: f32 = 0.0
    while sx < 1100.0f32 {
        var sy: f32 = 0.0
        while sy < 700.0f32 {
            let (href, has, dest) = view.link_at(t0.pg.view, sx, sy)
            if has && !str.eq(href, "") {
                link_x = sx
                link_y = sy
                found_link = true
                let said = io.printf["link_at({},{}) href={}\n"](sx, sy, href)
            }
            sy += 20.0f32
        }
        sx += 20.0f32
    }
    if !found_link {
        let said0 = io.print("no link found\n")
        os.exit(10i32)
    }

    // Simulate gesture_view .Tap: record the tap and the activated link.
    let v = t0.pg.view
    v.tap_x = link_x - v.origin_x
    v.tap_y = link_y - v.origin_y
    v.has_tap = true
    let (href0, has0, dest0) = view.link_at(t0.pg.view, link_x, link_y)
    v.activated = href0
    v.has_activated = true

    let said1 = io.printf["tap set: href={} at({},{})\n"](href0, link_x, link_y)
    var b = browser.attach(sh, t0)
    let changed = browser.pump(&b, 0.0)
    let said2 = io.printf["after pump: changed={} url={} title={}\n"](changed, t0.pg.url, shell.tab_title(t0))

    ret ok
}
