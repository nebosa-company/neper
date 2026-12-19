// The Neper browser: a window with a tab strip, back / forward / reload buttons, an omnibox, a bookmark toggle and the page. The
// chrome is this file; the page is `e.ui.browser` (one browsing context as a control) over `e.web.shell` (tabs, session history,
// omnibox rules, about: pages, bookmarks) and `e.web.page` (the engine). `browser [URL]`
// opens URL (default about:blank). The profile (bookmarks and visit log) is `neper-browser.profile` in the working directory,
// read at start and written on exit. Build with `--arena 4g`: each tab reserves 256 MB and the TLS chain check allocates from
// the same arena, so the default one fails every https page as "not private" or "could not be loaded".
use e.fs
use e.gfx.paint
use e.gfx.geometry
use e.gfx.scene
use e.text.layout as text_layout
use e.gpu
use e.io
use e.mem
use e.net.fetch as fetch
use e.net.policy as policy
use e.net.tls.hoststore as hoststore
use e.os
use e.os.shell as os_shell
use e.str
use e.text.fontset as fontset
use e.text.shape
use e.time
use e.ui.app
use e.ui.browser as browser
use e.ui.control
use e.ui.layout as ui_layout
use e.ui.style
use e.ui.widget
use e.ui.window
use e.web.shell as shell

const MAX_SLOTS: usize = 16usize
// The address field holds at most this many bytes. The renderer flattens one text into at most 65,536 edges (about 40 per
// glyph; measured: 700 bytes of "a" fit, 900 do not), so a longer field would stop the window with "the scene was too large"; a longer address is shown clipped (Enter
// still uses the whole address) and a longer typed or pasted one is cut.
const OMNI_BYTES: usize = 512usize

type FaceSpec = struct { file: str, family: str, weight: u32, italic: bool }
type Slot = struct { model: *Model, index: usize }
type ScrollSlot = struct { model: *Model }
type BarState = struct { model: *Model, height: f32 }
type Model = struct {
    a: *mem.Arena, frame: mem.Arena, frame_mark: usize, sh: *shell.Shell, shapes: []shape.Font, tokens: style.ThemeTokens,
    omni: []u8, omni_len: usize, shown_url: str, omni_real: str, omni_clipped: bool, slots: [16]Slot, labels: [16]str, picks: [16]widget.Submit,
    start_ms: f64, profile_path: str, scroll_slot: ScrollSlot, bar_state: BarState
}

fn url_text(m: *Model) -> str { ret m.omni[0usize..m.omni_len] }

fn set_omni(m: *Model, text: str) {
    var n = text.len
    if n > OMNI_BYTES { n = OMNI_BYTES }
    var i = 0usize
    while i < n {
        m.omni[i] = text[i]
        i += 1usize
    }
    m.omni_len = n
}

fn sync_omni(m: *Model) {
    let t = shell.active_tab(m.sh)
    let u = shell.current_entry(t).url
    if !str.eq(u, m.shown_url) {
        m.shown_url = u
        m.omni_clipped = false
        if str.starts_with(u, "about:blank") {
            set_omni(m, "")
        } else if u.len > OMNI_BYTES {
            // Shown clipped; the field stands for the whole address until it is edited.
            m.omni_real = u
            m.omni_clipped = true
            set_omni(m, clip_label(&m.frame, u, OMNI_BYTES - 3usize))
        } else {
            set_omni(m, u)
        }
    }
}

fn on_omni_change(ctx: *void, text: str) -> err {
    let m = mem.cast[*Model](ctx)
    m.omni_clipped = false
    set_omni(m, text)
    ret ok
}

fn on_omni_submit(ctx: *void) -> err {
    let m = mem.cast[*Model](ctx)
    var go_to = url_text(m)
    if m.omni_clipped { go_to = m.omni_real }
    var b = browser.attach(m.sh, shell.active_tab(m.sh))
    let e = browser.navigate(&b, go_to)
    m.shown_url = ""
    ret ok
}

fn on_back(ctx: *void) -> err {
    let m = mem.cast[*Model](ctx)
    let t = shell.active_tab(m.sh)
    if !shell.can_go_back(t) { ret ok }
    var b = browser.attach(m.sh, t)
    let moved = browser.back(&b)
    m.shown_url = ""
    ret ok
}

fn on_forward(ctx: *void) -> err {
    let m = mem.cast[*Model](ctx)
    let t = shell.active_tab(m.sh)
    if !shell.can_go_forward(t) { ret ok }
    var b = browser.attach(m.sh, t)
    let moved = browser.forward(&b)
    m.shown_url = ""
    ret ok
}

fn on_reload(ctx: *void) -> err {
    let m = mem.cast[*Model](ctx)
    var b = browser.attach(m.sh, shell.active_tab(m.sh))
    browser.reload(&b)
    ret ok
}

fn on_new_tab(ctx: *void) -> err {
    let m = mem.cast[*Model](ctx)
    let (t, e) = shell.open_tab(m.sh, "about:blank")
    m.shown_url = ""
    ret ok
}

fn on_close_tab(ctx: *void) -> err {
    let m = mem.cast[*Model](ctx)
    if shell.tab_count(m.sh) > 1usize {
        let e = shell.close_tab(m.sh, m.sh.active)
    }
    m.shown_url = ""
    ret ok
}

fn on_bookmark(ctx: *void) -> err {
    let m = mem.cast[*Model](ctx)
    let added = shell.toggle_bookmark(m.sh, shell.active_tab(m.sh))
    ret ok
}

fn on_pick(ctx: *void) -> err {
    let s = mem.cast[*Slot](ctx)
    let e = shell.select_tab(s.model.sh, s.index)
    s.model.shown_url = ""
    ret ok
}

fn on_scroll(ctx: *void, value: f32) -> err {
    let s = mem.cast[*ScrollSlot](ctx)
    var b = browser.attach(s.model.sh, shell.active_tab(s.model.sh))
    browser.scroll_to(&b, browser.scroll_extent(&b) - value)
    s.model.shown_url = ""
    ret ok
}

fn bar_measure(ctx: *void, c: ui_layout.Constraints) -> geometry.Size {
    let s = mem.cast[*BarState](ctx)
    var h = c.max_height
    if h > 10000.0f32 { h = 10000.0f32 }
    s.height = h
    ret geometry.Size { width: 8.0, height: h }
}
fn bar_thumb(s: *BarState) -> (f32, f32) {
    var b = browser.attach(s.model.sh, shell.active_tab(s.model.sh))
    let extent = browser.scroll_extent(&b)
    let view = browser.view_height(&b)
    if extent <= 0.0 || view <= 0.0 || s.height <= 0.0 { ret (0.0, 0.0) }
    var h = s.height * view / (view + extent)
    if h < 24.0 { h = 24.0 }
    if h > s.height { h = s.height }
    var y = 0.0f32
    if extent > 0.0 { y = (s.height - h) * browser.scroll_y(&b) / extent }
    ret (y, h)
}
fn bar_paint(ctx: *void, b: *scene.Builder, area: geometry.Rect) -> err {
    let s = mem.cast[*BarState](ctx)
    s.height = area.height
    let (y, h) = bar_thumb(s)
    if h <= 0.0 { ret ok }
    ret scene.push(b, scene.Command { FillRect: scene.FillRect { rect: geometry.Rect { x: area.x, y: area.y + y, width: area.width, height: h }, brush: paint.Brush { Solid: paint.rgba(0.35, 0.35, 0.40, 0.55) } } })
}
fn bar_set(s: *BarState, y: f32) {
    var b = browser.attach(s.model.sh, shell.active_tab(s.model.sh))
    let extent = browser.scroll_extent(&b)
    let (top, h) = bar_thumb(s)
    if extent <= 0.0 || s.height <= h { ret }
    var f = (y - h * 0.5) / (s.height - h)
    if f < 0.0 { f = 0.0f32 }
    if f > 1.0 { f = 1.0f32 }
    browser.scroll_to(&b, extent * f)
    s.model.shown_url = ""
}
fn bar_gesture(ctx: *void, g: widget.Gesture) -> err {
    let s = mem.cast[*BarState](ctx)
    switch g {
    case .Tap as p:
        bar_set(s, p.y)
    case .DragStart as p:
        bar_set(s, p.y)
    case .DragMove as d:
        bar_set(s, d.position.y)
    default:
        ret ok
    }
    ret ok
}

fn submit_of(m: *Model, f: fn(*void) -> err) -> widget.Submit { ret widget.Submit { ctx: mem.cast[*void](m), invoke: f } }

fn now_ms() -> f64 {
    let (t, e) = time.monotonic()
    ret f64(t.nanos) / 1000000.0f64
}

// Whether the active page has a timer that is due: an idle window builds no frame, so the loop asks for one then (and only then,
// so a timer minutes away costs nothing).
fn timer_due(m: *Model) -> bool {
    var b = browser.attach(m.sh, shell.active_tab(m.sh))
    ret browser.timer_due(&b, now_ms() - m.start_ms)
}

// A tab's label cut to `most` bytes (on a character boundary) with "..." after it. A page without a title is labelled by its
// address, which can be thousands of bytes (a data: URL); laying such a text out in the tab strip took more than the frame's
// arena and stopped the window.
fn clip_label(a: *mem.Arena, label: str, most: usize) -> str {
    if label.len <= most { ret label }
    var cut = most
    while cut > 0usize && (label[cut] & 192u8) == 128u8 { cut -= 1usize }
    let (clipped, ce) = str.concat(a, label[0usize..cut], "...")
    if ce != ok { ret label[0usize..cut] }
    ret clipped
}

fn error_text(e: err) -> str {
    if e == mem.Exhausted { ret "ran out of memory in the frame (a text or layout was too large)" }
    if e == widget.InvalidTree { ret "the widget tree was invalid" }
    if e == widget.TooLarge { ret "the widget tree was too large" }
    if e == widget.TooDeep { ret "the widget tree was too deep" }
    if e == widget.DuplicateKey { ret "two widgets had the same key" }
    if e == app.Failed { ret "the window system failed" }
    if e == app.Closed { ret "the window was already closed" }
    if e == text_layout.TooLarge { ret "a text was too large to lay out" }
    if e == text_layout.Invalid { ret "a text could not be laid out" }
    if e == text_layout.TooSmall { ret "a shortened text did not fit its buffer" }
    if e == scene.TooLarge { ret "the scene was too large" }
    if e == scene.OutOfMemory { ret "the scene ran out of memory" }
    if e == scene.Invalid { ret "the scene was invalid" }
    ret "an unnamed error"
}

// Says on standard error why the window stopped.
fn report_stop(e: err) {
    var out = os.stderr()
    var w = io.file_writer(&out)
    let wrote = io.write_all(&w, "browser: the window stopped: ")
    let wrote2 = io.write_all(&w, error_text(e))
    let wrote3 = io.write_all(&w, ".")
    let wrote4 = io.write_all(&w, " Exit status 14.")
}

fn build(m: *Model, ctx: *widget.BuildContext) -> (widget.Node, err) {
    mem.reset(&m.frame, m.frame_mark)
    let f = &m.frame
    let sh = m.sh
    // The tab's frame of work runs before the chrome is laid out, so a navigation it starts is what this frame shows.
    var b = browser.attach(sh, shell.active_tab(sh))
    let pumped = browser.pump(&b, now_ms() - m.start_ms)
    browser.ensure_renderer(&b, widget.renderer_of(ctx.runtime))
    sync_omni(m)
    let theme = control.Theme { tokens: &m.tokens, fonts: m.shapes, language: "", runtime: ctx.runtime }
    // Tab strip.
    var n = shell.tab_count(sh)
    if n > MAX_SLOTS { n = MAX_SLOTS }
    var i = 0usize
    while i < n {
        m.slots[i] = Slot { model: m, index: i }
        m.picks[i] = widget.Submit { ctx: mem.cast[*void](&m.slots[i]), invoke: on_pick }
        m.labels[i] = clip_label(f, shell.tab_title(sh.tabs.items[i]), 48usize)
        i += 1usize
    }
    let (strip, strip_error) = control.tabs(f, 10u64, &theme, m.labels[0usize..n], sh.active, m.picks[0usize..n])
    if strip_error != ok { ret (zero, strip_error) }
    let tab = shell.active_tab(m.sh)
    // Toolbar.
    let back = submit_of(m, on_back)
    let forward = submit_of(m, on_forward)
    let reload_a = submit_of(m, on_reload)
    let newtab = submit_of(m, on_new_tab)
    let closetab = submit_of(m, on_close_tab)
    let mark = submit_of(m, on_bookmark)
    let (bn, be) = mem.alloc[widget.Node](f, 10usize)
    if be != ok { ret (zero, be) }
    var opts = control.button_options()
    opts.enabled = shell.can_go_back(tab)
    let (b1, e1) = control.button(f, 11u64, &theme, "<", &back, opts)
    if e1 != ok { ret (zero, e1) }
    bn[0usize] = b1
    opts.enabled = shell.can_go_forward(tab)
    let (b2, e2) = control.button(f, 12u64, &theme, ">", &forward, opts)
    if e2 != ok { ret (zero, e2) }
    bn[1usize] = b2
    opts.enabled = true
    let (b3, e3) = control.button(f, 13u64, &theme, "Reload", &reload_a, opts)
    if e3 != ok { ret (zero, e3) }
    bn[2usize] = b3
    var fo = control.field_options()
    fo.placeholder = "Search or enter address"
    fo.fill = true
    var field_style = style.defaults()
    field_style.width = style.Length { Flex: 1.0 }
    field_style.min_width = style.Length { Px: 0.0 }
    let (omni_field, oe) = control.text_field(f, 14u64, &theme, "Address", m.omni, m.omni_len, widget.Change[str] { ctx: mem.cast[*void](m), invoke: on_omni_change }, submit_of(m, on_omni_submit), fo)
    if oe != ok { ret (zero, oe) }
    let (wrap_nodes, we) = mem.alloc[widget.Node](f, 1usize)
    if we != ok { ret (zero, we) }
    wrap_nodes[0usize] = omni_field
    bn[3usize] = widget.box(15u64, field_style, wrap_nodes[0usize..1usize])
    var star = "Star"
    if shell.is_bookmarked(m.sh, tab) { star = "Starred" }
    let (b4, e4) = control.button(f, 16u64, &theme, star, &mark, opts)
    if e4 != ok { ret (zero, e4) }
    bn[4usize] = b4
    let (b5, e5) = control.button(f, 17u64, &theme, "+", &newtab, opts)
    if e5 != ok { ret (zero, e5) }
    bn[5usize] = b5
    opts.enabled = shell.tab_count(m.sh) > 1usize
    let (b6, e6) = control.button(f, 18u64, &theme, "x", &closetab, opts)
    if e6 != ok { ret (zero, e6) }
    bn[6usize] = b6
    var toolbar_style = style.defaults()
    toolbar_style.width = style.Length { Percent: 100.0 }
    let toolbar = widget.flex(19u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Center, gap: 6.0 }, toolbar_style, bn[0usize..7usize])
    // The page.
    var content_style = style.defaults()
    content_style.width = style.Length { Percent: 100.0 }
    content_style.height = style.Length { Flex: 1.0 }
    var content: widget.Node = zero
    if tab.loaded {
        // The canvas in the semantics that publishes the page to assistive technology, in the focusable scroll region,
        // in the scope that gives the page its keys: a tap focuses the region and the scope above it hears the keys.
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
    let (rows, re) = mem.alloc[widget.Node](f, 3usize)
    if re != ok { ret (zero, re) }
    rows[0usize] = strip
    rows[1usize] = toolbar
    m.scroll_slot = ScrollSlot { model: m }
    let extent = browser.scroll_extent(&b)
    if extent > 0.0 {
        m.bar_state = BarState { model: m, height: 600.0f32 }
        let (thumb_y, thumb_h) = bar_thumb(&m.bar_state)
        var bar_style = style.defaults()
        bar_style.width = style.Length { Px: 8.0 }
        bar_style.height = style.Length { Px: 600.0 }
        var thumb_style = style.defaults()
        thumb_style.width = style.Length { Px: 8.0 }
        thumb_style.height = style.Length { Px: thumb_h }
        thumb_style.margin = style.EdgeLengths { left: style.Length { Px: 0.0 }, top: style.Length { Px: thumb_y }, right: style.Length { Px: 0.0 }, bottom: style.Length { Px: 0.0 } }
        thumb_style.background = paint.Brush { Solid: paint.rgba(0.35, 0.35, 0.40, 0.55) }
        var none_nodes: []const widget.Node = zero
        let thumb = widget.box(32u64, thumb_style, none_nodes)
        let thumbs = [1]widget.Node { thumb }
        let bar = widget.box(30u64, bar_style, thumbs[0usize..1usize])
        let region = widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](&m.bar_state), invoke: bar_gesture }, gestures: widget.GESTURE_TAP | widget.GESTURE_DRAG, enabled: true, focusable: false }
        let regions = [1]widget.Node { bar }
        let bar_hit = widget.region(31u64, region, bar_style, regions[0usize..1usize])
        let (side, se) = mem.alloc[widget.Node](f, 2usize)
        if se != ok { ret (zero, se) }
        var c = content
        c.style.width = style.Length { Flex: 1.0 }
        side[0usize] = c
        side[1usize] = bar_hit
        var row_style = style.defaults()
        row_style.width = style.Length { Percent: 100.0 }
        row_style.height = style.Length { Percent: 100.0 }
        rows[2usize] = widget.flex(33u64, ui_layout.Flex { axis: .Horizontal, main: .Start, cross: .Stretch, gap: 0.0 }, row_style, side[0usize..2usize])
    } else {
        rows[2usize] = content
    }
    var root_style = style.defaults()
    root_style.width = style.Length { Percent: 100.0 }
    root_style.height = style.Length { Percent: 100.0 }
    root_style.background = paint.Brush { Solid: paint.rgba(0.96, 0.96, 0.97, 1.0) }
    ret (widget.flex(1u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Stretch, gap: 4.0 }, root_style, rows[0usize..3usize]), ok)
}

fn main(a: *mem.Arena, args: []str) -> err {
    // Fonts for the page and for the chrome.
    let (made, made_error) = fontset.new(a)
    if made_error != ok { os.exit(3i32) }
    var fonts = made
    let faces = [36]FaceSpec { FaceSpec { file: "C:/Windows/Fonts/segoeui.ttf", family: "Segoe UI", weight: 400u32, italic: false }, FaceSpec { file: "C:/Windows/Fonts/segoeuib.ttf", family: "Segoe UI", weight: 700u32, italic: false }, FaceSpec { file: "C:/Windows/Fonts/arial.ttf", family: "Arial", weight: 400u32, italic: false }, FaceSpec { file: "C:/Windows/Fonts/arialbd.ttf", family: "Arial", weight: 700u32, italic: false }, FaceSpec { file: "C:/Windows/Fonts/ariali.ttf", family: "Arial", weight: 400u32, italic: true }, FaceSpec { file: "C:/Windows/Fonts/times.ttf", family: "Times New Roman", weight: 400u32, italic: false }, FaceSpec { file: "C:/Windows/Fonts/cour.ttf", family: "Courier New", weight: 400u32, italic: false }, FaceSpec { file: "C:/Windows/Fonts/verdana.ttf", family: "Verdana", weight: 400u32, italic: false }, FaceSpec { file: "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", family: "Segoe UI", weight: 400u32, italic: false }, FaceSpec { file: "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", family: "Segoe UI", weight: 700u32, italic: false }, FaceSpec { file: "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", family: "Arial", weight: 400u32, italic: false }, FaceSpec { file: "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", family: "Arial", weight: 700u32, italic: false }, FaceSpec { file: "/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf", family: "Times New Roman", weight: 400u32, italic: false }, FaceSpec { file: "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", family: "Courier New", weight: 400u32, italic: false }, FaceSpec { file: "C:/Windows/Fonts/arialbi.ttf", family: "Arial", weight: 700u32, italic: true }, FaceSpec { file: "C:/Windows/Fonts/timesbd.ttf", family: "Times New Roman", weight: 700u32, italic: false }, FaceSpec { file: "C:/Windows/Fonts/timesi.ttf", family: "Times New Roman", weight: 400u32, italic: true }, FaceSpec { file: "C:/Windows/Fonts/timesbi.ttf", family: "Times New Roman", weight: 700u32, italic: true }, FaceSpec { file: "C:/Windows/Fonts/courbd.ttf", family: "Courier New", weight: 700u32, italic: false }, FaceSpec { file: "C:/Windows/Fonts/couri.ttf", family: "Courier New", weight: 400u32, italic: true }, FaceSpec { file: "C:/Windows/Fonts/courbi.ttf", family: "Courier New", weight: 700u32, italic: true }, FaceSpec { file: "C:/Windows/Fonts/verdanab.ttf", family: "Verdana", weight: 700u32, italic: false }, FaceSpec { file: "C:/Windows/Fonts/verdanai.ttf", family: "Verdana", weight: 400u32, italic: true }, FaceSpec { file: "C:/Windows/Fonts/verdanaz.ttf", family: "Verdana", weight: 700u32, italic: true }, FaceSpec { file: "C:/Windows/Fonts/segoeuii.ttf", family: "Segoe UI", weight: 400u32, italic: true }, FaceSpec { file: "C:/Windows/Fonts/segoeuiz.ttf", family: "Segoe UI", weight: 700u32, italic: true }, FaceSpec { file: "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf", family: "Times New Roman", weight: 700u32, italic: false }, FaceSpec { file: "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf", family: "Courier New", weight: 700u32, italic: false }, FaceSpec { file: "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Oblique.ttf", family: "Courier New", weight: 400u32, italic: true }, FaceSpec { file: "/usr/share/fonts/truetype/dejavu/DejaVuSansMono-BoldOblique.ttf", family: "Courier New", weight: 700u32, italic: true }, FaceSpec { file: "/jost-regular.ttf", family: "Segoe UI", weight: 400u32, italic: false }, FaceSpec { file: "/jost-bold.ttf", family: "Segoe UI", weight: 700u32, italic: false }, FaceSpec { file: "/jost-regular.ttf", family: "Arial", weight: 400u32, italic: false }, FaceSpec { file: "/jost-bold.ttf", family: "Arial", weight: 700u32, italic: false }, FaceSpec { file: "/jost-regular.ttf", family: "Times New Roman", weight: 400u32, italic: false }, FaceSpec { file: "/jost-regular.ttf", family: "Courier New", weight: 400u32, italic: false } }
    var added = 0usize
    var fi = 0usize
    while fi < 36usize {
        let (bytes, fe) = fs.read_file(a, faces[fi].file, 33554432usize)
        if fe == ok && fontset.add(&fonts, faces[fi].family, faces[fi].weight, faces[fi].italic, bytes, 0u32) == ok { added += 1usize }
        fi += 1usize
    }
    if added == 0usize { os.exit(4i32) }
    fontset.set_generic(&fonts, "sans-serif", "Arial")
    fontset.set_generic(&fonts, "serif", "Times New Roman")
    fontset.set_generic(&fonts, "monospace", "Courier New")
    fontset.set_generic(&fonts, "system-ui", "Segoe UI")
    let (shapes, shapes_error) = mem.alloc[shape.Font](a, fonts.faces.len + 1usize)
    if shapes_error != ok { os.exit(5i32) }
    var si = 0usize
    while si < fonts.faces.len {
        shapes[si] = fonts.faces.items[si].font
        si += 1usize
    }
    // Network. The host's roots are not read here: this arena is the program's, not a tab's, and `fetch` reads the host
    // store into the client's arena on the first https request. Reading them here would only spend this program's memory.
    var net_config = fetch.default_config("")
    // An Adblock Plus list in `neper-browser.filters` (optional) names hosts no page may load from.
    let (filter_text, filter_error) = fs.read_file(a, "neper-browser.filters", 33554432usize)
    if filter_error == ok { 
        let rules = policy.parse_filter_list(a, filter_text)
        net_config.block_hosts = rules.domains
        net_config.allow_hosts = rules.allow
        net_config.third_hosts = rules.third
        net_config.typed_hosts = rules.typed
        net_config.typed_types = rules.types
    }
    let (cl, client_error) = fetch.client(a, net_config, 256usize)
    if client_error != ok { os.exit(7i32) }
    var client = cl
    // The shell, its profile and the first tab.
    let (sh, shell_error) = shell.new(a, &client, &fonts, 1100.0f32, 700.0f32)
    if shell_error != ok { os.exit(8i32) }
    let profile_path = "neper-browser.profile"
    let loaded_profile = shell.load_profile(sh, profile_path)
    var first = "http://127.0.0.1:8766/index.html"
    if args.len > 1usize { first = args[1usize] }
    let (t0, open_error) = shell.open_tab(sh, first)
    if open_error != ok { os.exit(9i32) }
    // The window.
    let (omni, omni_error) = mem.alloc[u8](a, OMNI_BYTES)
    if omni_error != ok { os.exit(10i32) }
    let (frame_storage, fs_error) = mem.alloc[u8](a, 4194304usize)
    if fs_error != ok { os.exit(11i32) }
    let (mstore, mstore_error) = mem.alloc[Model](a, 1usize)
    if mstore_error != ok { os.exit(12i32) }
    let model = &mstore[0usize]
    model.a = a
    model.frame = mem.arena_from(frame_storage)
    model.frame_mark = mem.mark(&model.frame)
    model.sh = sh
    model.shapes = shapes[0usize..fonts.faces.len]
    model.tokens = style.reference(.Light)
    model.omni = omni
    model.omni_len = 0usize
    model.shown_url = ""
    model.omni_real = ""
    model.omni_clipped = false
    model.start_ms = now_ms()
    model.profile_path = profile_path
    let options = app.Options {
        window: window.Options { title: "Neper", width: 1100u32, height: 700u32, min_width: 400u32, min_height: 300u32, resizable: true, transparent: false, mode: .Windowed },
        widget_limits: widget.Limits { max_elements: 4096usize, max_states: 256usize, state_bytes: 1024usize, state_classes: 16u16, max_depth: 48u16, max_commands: 65536usize },
        frame_arena_bytes: 16777216usize,
        event_capacity: 256usize,
        backend: .Cpu,
    }
    let (application, init_error) = app.init[Model](a, options, app.Builder[Model] { ctx: model, build: build })
    if init_error == app.Failed {
        let p = io.print("this host has no windows\n")
        ret ok
    }
    if init_error != ok { os.exit(13i32) }
    var running = application
    var go = true
    var stopped_by: err = ok
    while go {
        let (more, step_error) = app.step(&running, time.millis(16i64))
        // Closing the window ends the loop with `more` false; an error is something else and is said, not hidden.
        if step_error != ok {
            stopped_by = step_error
            go = false
        } else if !more {
            go = false
        }
        if go && timer_due(model) {
            let asked = app.request_frame(&running)
        }
    }
    let saved = shell.save_profile(sh, profile_path)
    let closed = app.close(&running)
    if stopped_by != ok {
        report_stop(stopped_by)
        os.exit(14i32)
    }
    ret ok
}

