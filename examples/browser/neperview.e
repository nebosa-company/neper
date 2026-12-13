// A window that shows one page and nothing else, for a host application: `neperview PAGE [--res DIR] [--width N]
// [--height N]`. PAGE is an absolute path or a `file:`/`data:` URL, `res://HOST/NAME` reads DIR/HOST/NAME, and a tapped
// link is printed as `navigate URL`, or `open URL` when it has `target=_blank`, and never followed. When the host
// rewrites the PAGE file the page is loaded again. A host asks for the selection through a file beside it, PAGE.cmd,
// holding `selectall`, `copy` or `find TEXT`; the viewer deletes it, and prints `notfound` for a find that found nothing.
// Build with `--arena 4g`.
use e.fs
use e.gfx.paint
use e.io
use e.mem
use e.net.fetch as fetch
use e.os
use e.str
use e.text.fontset as fontset
use e.text.shape
use e.time
use e.ui.app
use e.ui.browser as browser
use e.ui.html_view
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.widget
use e.ui.window
use e.web.shell as shell

type Face = struct { file: str, family: str, weight: u32, italic: bool }
type Model = struct { frame: mem.Arena, frame_mark: usize, sh: *shell.Shell, start_ms: f64 }

fn face(file: str, family: str, weight: u32, italic: bool) -> Face {
    ret Face { file: file, family: family, weight: weight, italic: italic }
}

fn now_ms() -> f64 {
    let (t, e) = time.monotonic()
    ret f64(t.nanos) / 1000000.0f64
}

fn file_url(a: *mem.Arena, page: str) -> str {
    if str.starts_with(page, "file:") || str.starts_with(page, "data:") { ret page }
    let (slashed, se) = mem.alloc[u8](a, page.len)
    if se != ok { ret page }
    var i = 0usize
    while i < page.len {
        if page[i] == 92u8 { slashed[i] = 47u8 } else { slashed[i] = page[i] }
        i += 1usize
    }
    let text: str = slashed
    let (url, ue) = str.concat(a, "file:///", text)
    if ue != ok { ret page }
    ret url
}

fn build(m: *Model, ctx: *widget.BuildContext) -> (widget.Node, err) {
    mem.reset(&m.frame, m.frame_mark)
    let f = &m.frame
    var b = browser.attach(m.sh, shell.active_tab(m.sh))
    let (changed, link, asked, blank) = browser.pump_external(&b, now_ms() - m.start_ms)
    if asked {
        if blank {
            let printed = io.printf["open {}\n"](link)
        } else {
            let printed = io.printf["navigate {}\n"](link)
        }
    }
    browser.ensure_renderer(&b, widget.renderer_of(ctx.runtime))
    widget.request_cursor(ctx.runtime, browser.cursor_shape(&b))
    var fill = style.defaults()
    fill.width = style.Length { Percent: 100.0 }
    fill.height = style.Length { Percent: 100.0 }
    fill.background = paint.Brush { Solid: paint.rgba(1.0, 1.0, 1.0, 1.0) }
    let (nodes, ne) = mem.alloc[widget.Node](f, 5usize)
    if ne != ok { ret (zero, ne) }
    var page_style = fill
    page_style.width = style.Length { Flex: 1.0 }
    nodes[0usize] = widget.Node { key: 5u64, kind: widget.Kind { Custom: browser.canvas(&b) }, style: fill, children: zero }
    nodes[1usize] = widget.region(4u64, browser.region(&b), fill, nodes[0usize..1usize])
    nodes[2usize] = widget.scope(3u64, widget.Scope { traps_focus: false, shortcuts: zero, default_action: zero, cancel_action: zero, keys: browser.keys(&b) }, page_style, nodes[1usize..2usize])
    var bar_style = fill
    bar_style.width = style.Length { Px: 10.0 }
    let (bar, be) = mem.alloc[widget.Node](f, 1usize)
    if be != ok { ret (zero, be) }
    bar[0usize] = widget.Node { key: 7u64, kind: widget.Kind { Custom: browser.scrollbar(&b) }, style: bar_style, children: zero }
    nodes[3usize] = widget.region(6u64, browser.scrollbar_region(&b), bar_style, bar[0usize..1usize])
    ret (widget.flex(1u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, fill, nodes[2usize..4usize]), ok)
}

// When the page file was last written; 0 for a URL, or a file that cannot be asked.
fn written(a: *mem.Arena, page: str) -> i64 {
    let mark = mem.mark(a)
    let (info, e) = fs.metadata(a, page, true)
    mem.reset(a, mark)
    if e != ok { ret 0i64 }
    ret info.modified_ns
}

fn copy(v: *html_view.View) {
    let text = html_view.selected_text(v)
    if text.len > 0usize { let copied = os.set_clipboard_text(text) }
}

// Carries out what the host left in the command file, if anything is there.
fn command(a: *mem.Arena, path: str, v: *html_view.View) -> bool {
    let mark = mem.mark(a)
    defer mem.reset(a, mark)
    let (bytes, e) = fs.read_file(a, path, 4096usize)
    if e != ok { ret false }
    let removed = fs.remove_file(a, path)
    let text: str = bytes
    if str.eq(text, "selectall") {
        html_view.select_all(v)
    } else if str.eq(text, "copy") {
        copy(v)
    } else if str.starts_with(text, "find ") {
        if !html_view.find(v, text[5usize..text.len]) { let printed = io.print("notfound\n") }
    }
    ret true
}

fn number(text: str, fallback: u32) -> u32 {
    let (n, e) = str.parse_i64(text)
    if e != ok || n < 100i64 || n > 8192i64 { ret fallback }
    ret u32(n)
}

fn main(a: *mem.Arena, args: []str) -> err {
    var page = ""
    var res_root = ""
    var width = 420u32
    var height = 700u32
    var i = 1usize
    while i < args.len {
        if str.eq(args[i], "--res") && i + 1usize < args.len {
            i += 1usize
            res_root = args[i]
        } else if str.eq(args[i], "--width") && i + 1usize < args.len {
            i += 1usize
            width = number(args[i], width)
        } else if str.eq(args[i], "--height") && i + 1usize < args.len {
            i += 1usize
            height = number(args[i], height)
        } else {
            page = args[i]
        }
        i += 1usize
    }
    if page.len == 0usize {
        let printed = io.print("usage: neperview PAGE [--res DIR] [--width N] [--height N]\n")
        os.exit(2i32)
    }
    let (made, made_error) = fontset.new(a)
    if made_error != ok { os.exit(3i32) }
    var fonts = made
    let faces = [18]Face {
        face("C:/Windows/Fonts/arial.ttf", "Arial", 400u32, false), face("C:/Windows/Fonts/arialbd.ttf", "Arial", 700u32, false),
        face("C:/Windows/Fonts/ariali.ttf", "Arial", 400u32, true), face("C:/Windows/Fonts/arialbi.ttf", "Arial", 700u32, true),
        face("C:/Windows/Fonts/verdana.ttf", "Verdana", 400u32, false), face("C:/Windows/Fonts/verdanab.ttf", "Verdana", 700u32, false),
        face("C:/Windows/Fonts/verdanai.ttf", "Verdana", 400u32, true), face("C:/Windows/Fonts/verdanaz.ttf", "Verdana", 700u32, true),
        face("C:/Windows/Fonts/times.ttf", "Times New Roman", 400u32, false), face("C:/Windows/Fonts/timesbd.ttf", "Times New Roman", 700u32, false),
        face("C:/Windows/Fonts/timesi.ttf", "Times New Roman", 400u32, true), face("C:/Windows/Fonts/timesbi.ttf", "Times New Roman", 700u32, true),
        face("C:/Windows/Fonts/cour.ttf", "Courier New", 400u32, false), face("C:/Windows/Fonts/courbd.ttf", "Courier New", 700u32, false),
        face("C:/Windows/Fonts/segoeui.ttf", "Segoe UI", 400u32, false), face("C:/Windows/Fonts/segoeuib.ttf", "Segoe UI", 700u32, false),
        face("C:/Windows/Fonts/tahoma.ttf", "Tahoma", 400u32, false), face("C:/Windows/Fonts/tahomabd.ttf", "Tahoma", 700u32, false)
    }
    var fi = 0usize
    while fi < 18usize {
        let (bytes, fe) = fs.read_file(a, faces[fi].file, 33554432usize)
        if fe == ok { let added = fontset.add(&fonts, faces[fi].family, faces[fi].weight, faces[fi].italic, bytes, 0u32) }
        fi += 1usize
    }
    if fonts.faces.len == 0usize { os.exit(4i32) }
    fontset.set_generic(&fonts, "sans-serif", "Arial")
    fontset.set_generic(&fonts, "serif", "Times New Roman")
    fontset.set_generic(&fonts, "monospace", "Courier New")
    fontset.set_generic(&fonts, "system-ui", "Segoe UI")
    // No trust roots are loaded: the host's pages are local, and an https resource fails as untrusted.
    var net = fetch.default_config("")
    net.allow_file = true
    net.res_root = res_root
    let (made_client, client_error) = fetch.client(a, net, 16usize)
    if client_error != ok { os.exit(5i32) }
    var client = made_client
    let (sh, shell_error) = shell.new(a, &client, &fonts, f32(width), f32(height))
    if shell_error != ok { os.exit(6i32) }
    var seen = written(a, page)
    let (command_path, path_error) = str.concat(a, page, ".cmd")
    if path_error != ok { os.exit(11i32) }
    let (tab, open_error) = shell.open_tab(sh, file_url(a, page))
    if open_error != ok { os.exit(7i32) }
    let (frame_storage, frame_error) = mem.alloc[u8](a, 4194304usize)
    if frame_error != ok { os.exit(8i32) }
    let (store, store_error) = mem.alloc[Model](a, 1usize)
    if store_error != ok { os.exit(9i32) }
    let model = &store[0usize]
    model.frame = mem.arena_from(frame_storage)
    model.frame_mark = mem.mark(&model.frame)
    model.sh = sh
    model.start_ms = now_ms()
    let options = app.Options {
        window: window.Options { title: "neperview", width: width, height: height, min_width: 100u32, min_height: 80u32, resizable: true, transparent: false, mode: .Windowed },
        widget_limits: widget.Limits { max_elements: 64usize, max_states: 16usize, state_bytes: 1024usize, state_classes: 4u16, max_depth: 16u16, max_commands: 65536usize },
        frame_arena_bytes: 16777216usize,
        event_capacity: 256usize,
        backend: .Cpu,
    }
    let (application, init_error) = app.init[Model](a, options, app.Builder[Model] { ctx: model, build: build })
    if init_error != ok { os.exit(10i32) }
    var running = application
    var go = true
    var stopped_by: err = ok
    while go {
        let (more, step_error) = app.step(&running, time.millis(16i64))
        if step_error != ok {
            stopped_by = step_error
            go = false
        } else if !more {
            go = false
        }
        if go {
            var b = browser.attach(sh, shell.active_tab(sh))
            let now_written = written(a, page)
            if now_written != 0i64 && now_written != seen {
                seen = now_written
                browser.reload(&b)
                let asked = app.request_frame(&running)
            }
            if browser.timer_due(&b, now_ms() - model.start_ms) { let asked = app.request_frame(&running) }
            let open_now = shell.active_tab(sh)
            if open_now.loaded {
                let v = open_now.pg.view
                if command(a, command_path, v) { let asked = app.request_frame(&running) }
                if html_view.take_copy(v) { copy(v) }
            }
        }
    }
    let closed = app.close(&running)
    if stopped_by != ok {
        let printed = io.printf["neperview: {}\n"](stopped_by)
        os.exit(14i32)
    }
    ret ok
}
