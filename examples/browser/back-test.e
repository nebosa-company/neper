// Verifies session history: index -> rules -> about, then Back twice to land on rules and index.
// Run with --arena 4g.
use e.fs
use e.io
use e.mem
use e.net.fetch as fetch
use e.os
use e.text.fontset as fontset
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
    let said0 = io.printf["after open: title={} can_back={}\n"](shell.tab_title(t0), shell.can_go_back(t0))

    let n1 = shell.navigate(sh, t0, "http://127.0.0.1:8766/rules.html")
    let said1 = io.printf["after rules: title={} can_back={}\n"](shell.tab_title(t0), shell.can_go_back(t0))

    let n2 = shell.navigate(sh, t0, "http://127.0.0.1:8766/about.html")
    let said2 = io.printf["after about: title={} can_back={}\n"](shell.tab_title(t0), shell.can_go_back(t0))

    let b1 = shell.go_back(sh, t0)
    let said3 = io.printf["back 1: moved={} title={} can_back={}\n"](b1, shell.tab_title(t0), shell.can_go_back(t0))

    let b2 = shell.go_back(sh, t0)
    let said4 = io.printf["back 2: moved={} title={} can_back={}\n"](b2, shell.tab_title(t0), shell.can_go_back(t0))

    let fwd = shell.go_forward(sh, t0)
    let said5 = io.printf["forward: moved={} title={}\n"](fwd, shell.tab_title(t0))

    ret ok
}
