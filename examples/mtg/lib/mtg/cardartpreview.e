// The Card Art preview (v3's TPreviewForm): a black full-screen canvas with the card's picture scaled to the height of the screen
// and centred, the picture's path and its place in the list in green above it, the counters below left and the clock below right.
// The application supplies the picture's texture and the texts.
use e.mem
use e.gfx.paint
use e.gfx.scene
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.style
use mtg.apptheme
use e.ui.widget

type Preview = struct { picture: scene.TextureId, path: str, place: str, counters: str, clock: str }

fn width() -> f32 { ret 1280.0 }
fn height() -> f32 { ret 800.0 }

fn text(a: *mem.Arena, grid: *dg.Grid, value: str, ink: u32) -> (widget.Node, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (node, node_error) = control.windows_label_faced(a, &wt, value, 11.0, 400u32, style.hex(ink), false, 0.0, 8u32, 0.0, 0.0, false)
    ret (node, node_error)
}

fn cardartpreview_panel(a: *mem.Arena, grid: *dg.Grid, pv: *Preview) -> (widget.Node, err) {
    let (node, node_error) = cardartpreview_canvas(a, grid, pv, width(), height())
    ret (node, node_error)
}

// The canvas at a screen's size: v3's covers the whole screen.
fn cardartpreview_canvas(a: *mem.Arena, grid: *dg.Grid, pv: *Preview, wide: f32, tall: f32) -> (widget.Node, err) {
    let (parts, parts_error) = mem.alloc[widget.Node](a, 5usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    // the picture: scaled to the screen's height, centred
    let across = tall * 574.0 / 800.0
    let (picture, picture_error) = control.image(a, 7201u64, pv.picture, across, tall, .Fill, "")
    if picture_error != ok { ret (zero, picture_error) }
    parts[n] = dg.st_place(a, (wide - across) / 2.0, 0.0, picture)
    n += 1usize
    let (path, path_error) = text(a, grid, pv.path, 0x00FF00u32)
    if path_error != ok { ret (zero, path_error) }
    parts[n] = dg.st_place(a, 7.0, 5.0, path)
    n += 1usize
    let (place, place_error) = text(a, grid, pv.place, 0x00FF00u32)
    if place_error != ok { ret (zero, place_error) }
    parts[n] = dg.st_place(a, 7.0, 20.0, place)
    n += 1usize
    let (counters, counters_error) = text(a, grid, pv.counters, 0xA0A0A0u32)
    if counters_error != ok { ret (zero, counters_error) }
    parts[n] = dg.st_place(a, 7.0, tall - 18.0, counters)
    n += 1usize
    let (clock, clock_error) = text(a, grid, pv.clock, 0xA0A0A0u32)
    if clock_error != ok { ret (zero, clock_error) }
    parts[n] = dg.st_place(a, wide - 33.0, tall - 18.0, clock)
    n += 1usize
    var box = control.sized_style(wide, tall)
    box.background = paint.Brush { Solid: gl.rgb(0x000000u32) }
    ret (widget.stack(0u64, box, parts[0usize..n]), ok)
}
