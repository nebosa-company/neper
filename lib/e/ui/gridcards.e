// Card cells for the data grid's custom painters (MTG Studio's legality letters and the foil symbol
// after a card name), built as widget nodes a grid's `custom_cell` event hands back. The grid draws
// them without a widget per cell of its own: the application builds one for each visible row.
//
// `legality_cell` is a strip of one letter chip per format; a chip's colour says whether the card is
// legal, has a legal reprint, is banned or is restricted there, and a format with no state leaves
// its place empty so the letters line up between rows. `foil_name_cell` is the card name, followed
// by the application's foil picture when the card is foil (an "F" chip when it has none).

use e.mem
use e.gfx.paint
use e.gfx.scene
use e.ui.control
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.widget

const NONE: u8 = 0u8
const LEGAL: u8 = 1u8
const REPRINT: u8 = 2u8
const BANNED: u8 = 3u8
const RESTRICTED: u8 = 4u8


// The fill of a state's chip (0 is no chip).
fn state_color(state: u8) -> paint.Color {
    if state == LEGAL { ret paint.rgba(0.18, 0.55, 0.34, 1.0) }
    if state == REPRINT { ret paint.rgba(0.80, 0.60, 0.10, 1.0) }
    if state == BANNED { ret paint.rgba(0.75, 0.15, 0.15, 1.0) }
    ret paint.rgba(0.20, 0.35, 0.75, 1.0)
}

fn chip(a: *mem.Arena, t: *const control.Theme, letter: str, fill: paint.Color) -> (widget.Node, err) {
    var options = control.text_options()
    options.color = .OnPrimary
    options.size = 11.0
    let (glyph, glyph_error) = control.text(a, 0u64, letter, t, options)
    if glyph_error != ok { ret (zero, glyph_error) }
    let (kids, kids_error) = mem.alloc[widget.Node](a, 1usize)
    if kids_error != ok { ret (zero, kids_error) }
    kids[0usize] = glyph
    var look = control.sized_style(14.0, 18.0)
    look.background = paint.Brush { Solid: fill }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Center, cross: .Center, gap: 0.0 }, look, kids[0usize..1usize]), ok)
}

fn gap(a: *mem.Arena) -> (widget.Node, err) {
    ret (widget.box(0u64, control.sized_style(14.0, 18.0), zero), ok)
}

// `letters` holds one byte per format and `states` the state of the card in each (0 none).
fn legality_cell(a: *mem.Arena, t: *const control.Theme, letters: str, states: []const u8) -> (widget.Node, err) {
    let count = letters.len
    let (cells, cells_error) = mem.alloc[widget.Node](a, count + 1usize)
    if cells_error != ok { ret (zero, cells_error) }
    var at = 0usize
    while at < count {
        var state = NONE
        if at < states.len { state = states[at] }
        if state == NONE {
            let (blank, blank_error) = gap(a)
            if blank_error != ok { ret (zero, blank_error) }
            cells[at] = blank
        } else {
            let (made, made_error) = chip(a, t, letters[at..at + 1usize], state_color(state))
            if made_error != ok { ret (zero, made_error) }
            cells[at] = made
        }
        at += 1usize
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 2.0 }, style.defaults(), cells[0usize..count]), ok)
}

fn foil_name_cell(a: *mem.Arena, t: *const control.Theme, name: str, foil: bool, symbol: scene.TextureId, has_symbol: bool) -> (widget.Node, err) {
    let (label, label_error) = control.text(a, 0u64, name, t, control.text_options())
    if label_error != ok { ret (zero, label_error) }
    let (cells, cells_error) = mem.alloc[widget.Node](a, 2usize)
    if cells_error != ok { ret (zero, cells_error) }
    cells[0usize] = label
    var count = 1usize
    if foil {
        if has_symbol {
            let (picture, picture_error) = control.image(a, 0u64, symbol, 14.0, 14.0, .Contain, "foil")
            if picture_error != ok { ret (zero, picture_error) }
            cells[1usize] = picture
        } else {
            let (mark, mark_error) = chip(a, t, "F", paint.rgba(0.45, 0.25, 0.70, 1.0))
            if mark_error != ok { ret (zero, mark_error) }
            cells[1usize] = mark
        }
        count = 2usize
    }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 4.0 }, style.defaults(), cells[0usize..count]), ok)
}
