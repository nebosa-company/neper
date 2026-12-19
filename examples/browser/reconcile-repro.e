// Drives the real widget reconcile loop headlessly over three page transitions (index -> rules ->
// back), mirroring e.ui.app's present_frame but with the CPU renderer and no window. This is the
// path the windowed app takes; the shell-only fixtures do not exercise it. Run with --arena 4g.
use e.fs
use e.gfx.geometry as geo
use e.gfx.scene as scene
use e.gpu
use e.io
use e.mem
use e.net.fetch as fetch
use e.os
use e.text.fontset as fontset
use e.time
use e.ui.browser as browser
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.widget
use e.web.shell as shell

type Face = struct { file: str, family: str, weight: u32, italic: bool }

type Model = struct { sh: *shell.Shell, frame: mem.Arena, frame_mark: usize, frames: u64 }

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

fn build(m: *Model, bc: *widget.BuildContext) -> (widget.Node, err) {
    mem.reset(&m.frame, m.frame_mark)
    let f = &m.frame
    let sh = m.sh
    var b = browser.attach(sh, shell.active_tab(sh))
    let pumped = browser.pump(&b, 0.0)
    browser.ensure_renderer(&b, widget.renderer_of(bc.runtime))
    var content_style = style.defaults()
    content_style.width = style.Length { Percent: 100.0 }
    content_style.height = style.Length { Percent: 100.0 }
    var content: widget.Node = zero
    let tab = shell.active_tab(sh)
    if tab.loaded {
        let (canvas, ce) = mem.alloc[widget.Node](f, 1usize)
        if ce != ok { ret (zero, ce) }
        canvas[0usize] = widget.Node { key: 22u64, kind: widget.Kind { Custom: browser.canvas(&b) }, style: content_style, children: zero }
        let (inner, ie) = mem.alloc[widget.Node](f, 1usize)
        if ie != ok { ret (zero, ie) }
        inner[0usize] = widget.semantics(21u64, browser.semantics(&b), content_style, canvas[0usize..1usize])
        let (scrolling, sre) = mem.alloc[widget.Node](f, 1usize)
        if sre != ok { ret (zero, sre) }
        scrolling[0usize] = widget.region(20u64, browser.region(&b), content_style, inner[0usize..1usize])
        content = widget.scope(23u64, widget.Scope { traps_focus: false, shortcuts: zero, default_action: zero, cancel_action: zero, keys: browser.keys(&b) }, content_style, scrolling[0usize..1usize])
    } else {
        content = widget.box(20u64, content_style, zero)
    }
    ret (content, ok)
}

fn frame(a: *mem.Arena, renderer: *scene.Renderer, runtime: *widget.Runtime, m: *Model, canvas: scene.Target, storage: []u8) -> err {
    widget.begin_frame(runtime, time.Instant { nanos: 0i64 })
    var frame_arena = mem.arena_from(storage)
    let (root, has_root) = widget.root_of(runtime)
    var bc = widget.BuildContext { runtime: runtime, element: root, frame: m.frames }
    let (tree, build_error) = build(m, &bc)
    if build_error != ok {
        let p = io.printf["build error: {}\n"](build_error)
        ret build_error
    }
    let limits = ui_layout.Constraints { min_width: 0.0, max_width: 1100.0f32, min_height: 0.0, max_height: 700.0f32 }
    let (compiled, reconcile_error) = widget.reconcile(runtime, &frame_arena, tree, limits)
    if reconcile_error != ok {
        let p = io.printf["reconcile error: {}\n"](reconcile_error)
        ret reconcile_error
    }
    let render_error = scene.render(renderer, compiled, canvas, geo.Size { width: 1100.0f32, height: 700.0f32 })
    if render_error != ok {
        let p = io.printf["render error: {}\n"](render_error)
        ret render_error
    }
    m.frames += 1u64
    ret ok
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

    let (device, device_error) = gpu.open(a, gpu.Backend.Cpu, 0u32)
    if device_error != ok { os.exit(9i32) }
    let (q, queue_error) = gpu.queue(device)
    if queue_error != ok { os.exit(10i32) }
    let (frames, frames_error) = gpu.open_target(q, gpu.Surface { kind: gpu.SurfaceKind.Offscreen, handle: zero, context: zero }, 1100u32, 700u32, gpu.Format.Bgra8)
    if frames_error != ok { os.exit(11i32) }
    let (canvas, canvas_error) = scene.target_of(a, frames)
    if canvas_error != ok { os.exit(12i32) }
    let (renderer_value, renderer_error) = scene.renderer(a, device, q, 4u32, 256u32)
    if renderer_error != ok { os.exit(13i32) }
    var renderer = renderer_value

    let limits = widget.Limits { max_elements: 4096usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 16u16, max_depth: 48u16, max_commands: 65536usize }
    var runtime: widget.Runtime = zero
    let (rt_value, rt_error) = widget.runtime(a, &renderer, limits)
    if rt_error != ok { os.exit(14i32) }
    runtime = rt_value

    let (frame_storage, fs_error) = mem.alloc[u8](a, 16777216usize)
    if fs_error != ok { os.exit(15i32) }
    let (mstore, mstore_error) = mem.alloc[Model](a, 1usize)
    if mstore_error != ok { os.exit(16i32) }
    let m = &mstore[0usize]
    m.sh = sh
    m.frame = mem.arena_from(frame_storage)
    m.frame_mark = mem.mark(&m.frame)
    m.frames = 0u64

    let (t0, open_error) = shell.open_tab(sh, "http://127.0.0.1:8766/index.html")
    if open_error != ok { os.exit(17i32) }
    let said0 = io.print("FRAME1 index\n")
    let e1 = frame(a, &renderer, &runtime, m, canvas, frame_storage)
    if e1 != ok { os.exit(20i32) }

    let nav = shell.navigate(sh, t0, "http://127.0.0.1:8766/rules.html")
    let said1 = io.print("FRAME2 rules\n")
    let e2 = frame(a, &renderer, &runtime, m, canvas, frame_storage)
    if e2 != ok { os.exit(21i32) }

    let back = shell.go_back(sh, t0)
    let said2 = io.print("FRAME3 back\n")
    let e3 = frame(a, &renderer, &runtime, m, canvas, frame_storage)
    if e3 != ok { os.exit(22i32) }

    let said3 = io.print("DONE ok\n")
    ret ok
}
