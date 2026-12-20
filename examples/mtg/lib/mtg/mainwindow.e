// MTG Studio's main window (v3's TMainForm): the title bar, the dxBar main menu and, below it, the toolbars, the card panel,
// the two grids and the status bar. This module builds it region by region from the library's controls; what follows the menu
// bar is not built yet.
use e.mem
use e.gfx.paint
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.layout as ui_layout
use e.ui.navigation
use e.ui.style
use e.ui.widget

// The main window's state: the title the form shows.
type MainWindow = struct { title: str }

fn width() -> f32 { ret 784.0 }
fn body_h() -> f32 { ret 561.0 }

fn nothing(ctx: *void) -> err { ret ok }

fn windows_theme(a: *mem.Arena, grid: *dg.Grid) -> (control.Theme, err) {
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = style.windows(.Light)
    ret (control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }, ok)
}

// The main menu: v3's ten titles, the letter after the & is the mnemonic.
fn main_menu(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme) -> (widget.Node, err) {
    let titles = [10]str{ "&File", "&Cards", "&Search", "&View", "Card &Art", "&Online", "&Reports", "&Tools", "A&dmin", "&Help" }
    let (menus, menus_error) = mem.alloc[navigation.BarMenu](a, 10usize)
    if menus_error != ok { ret (zero, control.TooLarge) }
    let (toggles, toggles_error) = mem.alloc[widget.Submit](a, 10usize)
    if toggles_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 10usize {
        toggles[i] = widget.Submit { ctx: zero, invoke: nothing }
        menus[i] = navigation.BarMenu { label: titles[i], commands: zero }
        i += 1usize
    }
    let (bar, bar_error) = navigation.menu_bar_of(a, grid.key + dg.MENU_KEY + 853700u64, wt, "Main menu", menus[0usize..10usize], 99usize, toggles[0usize..10usize])
    ret (bar, bar_error)
}

fn mainwindow_panel(a: *mem.Arena, grid: *dg.Grid, mw: *MainWindow) -> (widget.Node, err) {
    let (title, title_error) = dg.window_title(a, grid, 2u8, mw.title, width(), 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    let (wt, wt_error) = windows_theme(a, grid)
    if wt_error != ok { ret (zero, wt_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 4usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    let (menu, menu_error) = main_menu(a, grid, &wt)
    if menu_error != ok { ret (zero, menu_error) }
    parts[n] = dg.st_place(a, 0.0, 0.0, menu)
    n += 1usize
    var body_box = control.sized_style(width(), body_h())
    body_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    let body = widget.stack(0u64, body_box, parts[0usize..n])
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    rows[0usize] = title
    rows[1usize] = body
    var frame_box = control.sized_style(width() + 2.0, 595.0)
    frame_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    frame_box.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    frame_box.padding = style.EdgeLengths { left: style.Length { Px: 2.0 }, top: style.Length { Px: 2.0 }, right: style.Length { Px: 1.0 }, bottom: style.Length { Px: 1.0 } }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame_box, rows[0usize..2usize]), ok)
}
