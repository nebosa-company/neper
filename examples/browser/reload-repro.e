// Headless reproduction of the second-page-load access violation: loads index.html, paints it
// through the CPU renderer the app uses, navigates to rules.html (which rewinds the tab arena),
// then paints rules.html and releases the first frame's scene, mirroring e.ui.app's reconcile.
// Run with --arena 4g.
use e.fs
use e.gfx.geometry as geo
use e.gfx.scene as scene
use e.gpu
use e.io
use e.mem
use e.net.fetch as fetch
use e.os
use e.text.fontset as fontset
use e.ui.html_view as view
use e.web.page as page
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

    // Renderer (CPU), the same backend the app uses.
    let (device, device_error) = gpu.open(a, gpu.Backend.Cpu, 0u32)
    if device_error != ok { os.exit(9i32) }
    let (q, queue_error) = gpu.queue(device)
    if queue_error != ok { os.exit(10i32) }
    let (frames, frames_error) = gpu.open_target(q, gpu.Surface { kind: gpu.SurfaceKind.Offscreen, handle: zero, context: zero }, 1100u32, 700u32, gpu.Format.Bgra8)
    if frames_error != ok { os.exit(11i32) }
    let (canvas, canvas_error) = scene.target_of(a, frames)
    if canvas_error != ok { os.exit(12i32) }
    let (renderer_value, renderer_error) = scene.renderer(a, device, q, 2u32, 256u32)
    if renderer_error != ok { os.exit(13i32) }
    var renderer = renderer_value

    // Load 1: index.html.
    let (t0, open_error) = shell.open_tab(sh, "http://127.0.0.1:8766/index.html")
    if open_error != ok {
        let p = io.print("open failed\n")
        os.exit(14i32)
    }
    let said1 = io.printf["LOADED index rev={}\n"](t0.pg.view.revision)

    // Frame 1: paint index through the renderer.
    page.attach_renderer(t0.pg, &renderer)
    let (b0, be0) = scene.builder(a, 200000usize)
    if be0 != ok { os.exit(15i32) }
    var cb0 = b0
    let custom0 = view.custom(t0.pg.view)
    let paint0 = custom0.paint(custom0.ctx, &cb0, geo.rect(0.0, 0.0, 1100.0f32, 700.0f32))
    if paint0 != ok {
        let p0 = io.print("paint index failed\n")
        os.exit(16i32)
    }
    let (scene0, compile0) = scene.compile(&renderer, scene.finish(&cb0))
    if compile0 != ok { os.exit(17i32) }
    let render0 = scene.render(&renderer, scene0, canvas, geo.Size { width: 1100.0f32, height: 700.0f32 })
    let said2 = io.print("FRAME1 rendered\n")

    // Load 2: rules.html (rewinds the tab arena, freeing index's view and layout).
    let nav = shell.navigate(sh, t0, "http://127.0.0.1:8766/rules.html")
    let said3 = io.printf["NAVIGATED rules rev={}\n"](t0.pg.view.revision)

    // Frame 2: paint rules, releasing frame 1's scene the way e.ui.app does.
    page.attach_renderer(t0.pg, &renderer)
    let (b1, be1) = scene.builder(a, 200000usize)
    if be1 != ok { os.exit(18i32) }
    var cb1 = b1
    let custom1 = view.custom(t0.pg.view)
    let paint1 = custom1.paint(custom1.ctx, &cb1, geo.rect(0.0, 0.0, 1100.0f32, 700.0f32))
    if paint1 != ok {
        let p1 = io.print("paint rules failed\n")
        os.exit(19i32)
    }
    let (scene1, compile1) = scene.compile(&renderer, scene.finish(&cb1))
    if compile1 != ok { os.exit(20i32) }
    let released = scene.release_scene(&renderer, scene0)
    let said4 = io.print("FRAME2 compiled+released\n")
    let render1 = scene.render(&renderer, scene1, canvas, geo.Size { width: 1100.0f32, height: 700.0f32 })
    let said5 = io.print("FRAME2 rendered\n")

    let said6 = io.print("DONE ok\n")
    ret ok
}
