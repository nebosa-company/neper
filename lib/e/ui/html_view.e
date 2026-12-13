// `e.ui.html_view` (tracker 3.3, M1): a static HTML/CSS page as an `e.ui` widget. `open` parses a document, resolves
// its style (the user agent sheet, the caller's author sheets in cascade order, then the document's own `<style>`
// elements) and lays it out against the fonts of an `e.text.fontset`; `custom` is the canvas that paints the visible part
// into the widget scene (`e.fmt.css.paint`), `region` the wheel scrolling and link taps over it. Nothing is executed or
// fetched: images come from the host's `Images` callbacks, links are reported through `activated`, never followed.
//
// The view keeps its scroll offset; the layout is redone when the canvas gets a different size. Bump of `revision`
// (scroll, resize, load) is the canvas state, so an unchanged frame replays its last paint.
//
// Memory: `open` allocates the document, styles and layout in the arena it is given and keeps one frame mark after
// them: every paint, and every relayout, first rewinds the arena to its mark, so the arena must not be used by
// anything else after `open` returns (give the view its own arena).

use e.fmt.css.geom as geom
use e.fmt.css.layout as layout
use e.fmt.css.measure as measure
use e.fmt.css.paint as css_paint
use e.fmt.css.style as style
use e.fmt.dom as dom
use e.fmt.html as html
use e.fmt.html.accessible as accessible
use e.gfx.geometry as geometry
use e.gfx.paint
use e.gfx.scene as scene
use e.mem
use e.str
use e.text.fontset as fontset
use e.ui.accessibility
use e.ui.input
use e.ui.layout as ui_layout
use e.ui.widget

// Host callbacks for replaced content; `intrinsic` sizes an element (layout), `image` supplies its texture (paint).
type Images = struct {
    ctx: *void,
    intrinsic: fn(*void, html.NodeId, *const style.Style) -> layout.Intrinsic,
    image: fn(*void, html.NodeId) -> css_paint.ImageRef,
    url_image: fn(*void, str) -> css_paint.ImageRef
}

type View = struct {
    arena: *mem.Arena, fonts: *fontset.Set, source: str, sheets: []const str,
    complete_sheets: bool, tree: dom.Dom, styles: []style.Style, lay: layout.Layout, host: measure.Host,
    width: f32, height: f32, scroll_x: f32, scroll_y: f32, origin_x: f32, origin_y: f32,
    revision: u64, layout_mark: usize, frame_mark: usize,
    activated: str, activated_target: str, has_activated: bool, hover_link: str, has_hover: bool, opened: bool,
    tap_x: f32, tap_y: f32, has_tap: bool, dark: bool, reduced_motion: bool, track_y: f32, track_h: f32,
    // The element under the pointer, its `title` and where the pointer was when it got there, in viewport pixels.
    hover_node: html.NodeId, restyle: bool, tip: str, tip_x: f32, tip_y: f32,
    // The selection, as byte offsets into the page's text: where it was started and where it goes to.
    sel_from: usize, sel_to: usize, copy_asked: bool
}

// A laid-out piece of text: where it starts in the page's text and where on the page.
type Run = struct { frag: u32, start: usize, x: f64, y: f64 }
type PageText = struct { text: str, runs: []const Run }

error EmptyFontSet

// The canvas state handed to `custom`: a view's own revision is not enough across page loads,
// because a fresh view starts its revision at the same small number every time (open_tree sets
// 1, do_layout bumps to 2). Two different pages then hash as the same widget, and e.ui.widget
// replays the previous page's scene instead of repainting -- which renders freed layout data.
// A process-wide counter keeps every view's canvas state distinct, so a page transition always
// repaints.
var next_revision: u64 = 1u64

fn none_intrinsic(ctx: *void, node: html.NodeId, s: *const style.Style) -> layout.Intrinsic { ret zero }

fn none_image(ctx: *void, node: html.NodeId) -> css_paint.ImageRef { ret zero }

// No pictures: replaced elements get the 300x150 default and paint nothing.
fn none_url_image(ctx: *void, url: str) -> css_paint.ImageRef { ret zero }

fn no_images() -> Images {
    ret Images { ctx: zero, intrinsic: none_intrinsic, image: none_image, url_image: none_url_image }
}

fn parse_options() -> html.Options {
    ret html.Options { max_bytes: 16777216usize, max_nodes: 400000usize, max_attributes: 256usize, max_depth: 512u16, preserve_comments: false }
}

fn do_layout(v: *View, width: f32, height: f32) -> err {
    mem.reset(v.arena, v.layout_mark)
    var ctx = style.new_context(v.arena, f64(width), f64(height))
    ctx.dark = v.dark
    ctx.reduced_motion = v.reduced_motion
    ctx.has_hover = v.hover_node != html.NONE
    ctx.hover = v.hover_node
    // `ch` and `ex` follow the default font: the advance of its `0` and its x-height.
    let m0 = measure.measure_of(&v.host)
    var probe = style.initial_style()
    probe.font_size = 16.0f64
    let zero_w = m0.width(m0.ctx, &probe, "0")
    if zero_w > 0.0f64 { ctx.ch = zero_w / 16.0f64 }
    let probe_fm = m0.metrics(m0.ctx, &probe)
    if probe_fm.x_height > 0.0f64 { ctx.ex = probe_fm.x_height / 16.0f64 }
    // `lh` is the used line height, so a document whose line height is `normal` needs the font's own line height.
    let probe_line = probe_fm.ascent + probe_fm.descent + probe_fm.line_gap
    if probe_line > 0.0f64 { ctx.lh = probe_line }
    let (styles, se) = mem.alloc[style.Style](v.arena, v.tree.used)
    if se != ok { ret se }
    v.styles = styles
    if v.complete_sheets { try style.compute_document_sheets(&ctx, &v.tree, v.sheets, v.styles) } else { try style.compute_document(&ctx, &v.tree, v.sheets, v.styles) }
    let m = measure.measure_of(&v.host)
    let (lay, le) = layout.layout_document(v.arena, &v.tree, v.styles, m, f64(width), f64(height))
    if le != ok { ret le }
    v.lay = lay
    v.width = width
    v.height = height
    v.frame_mark = mem.mark(v.arena)
    v.revision += 1u64
    ret ok
}

// The document height in pixels (at least the viewport's).
fn document_height(v: *const View) -> f32 { ret f32(v.lay.doc_height) }

fn clamp_scroll(v: *View) {
    let limit_y = document_height(v) - v.height
    if v.scroll_y > limit_y { v.scroll_y = limit_y }
    if v.scroll_y < 0.0 { v.scroll_y = 0.0 }
    let limit_x = f32(v.lay.doc_width) - v.width
    if v.scroll_x > limit_x { v.scroll_x = limit_x }
    if v.scroll_x < 0.0 { v.scroll_x = 0.0 }
}

// Parses `source`, styles and lays it out for a `width` x `height` viewport. `sheets` are author style sheets as text
// in cascade order (fetched `<link>`s); `fonts` must hold at least one face and outlive the view.
fn open(a: *mem.Arena, source: str, sheets: []const str, fonts: *fontset.Set, images: Images, width: f32, height: f32) -> (*View, err) {
    let (tree, pe) = dom.parse(a, source, parse_options(), 1024usize)
    if pe != ok { ret (zero, pe) }
    let (v, e) = open_tree(a, tree, source, sheets, false, fonts, images, width, height)
    ret (v, e)
}

// As `open`, for a document already parsed. With `complete_sheets` the `sheets` hold every style sheet in document order
// (the `<style>` elements are not read again).
fn open_tree(a: *mem.Arena, tree: dom.Dom, source: str, sheets: []const str, complete: bool, fonts: *fontset.Set, images: Images, width: f32, height: f32) -> (*View, err) {
    if fonts.faces.len == 0usize { ret (zero, EmptyFontSet) }
    let (cell, ce) = mem.alloc[View](a, 1usize)
    if ce != ok { ret (zero, ce) }
    let v = &cell[0usize]
    v.complete_sheets = complete
    v.arena = a
    v.fonts = fonts
    v.source = source
    v.sheets = sheets
    v.tree = tree
    v.host = measure.Host { fonts: fonts, arena: a, ctx: images.ctx, intrinsic: images.intrinsic, image: images.image, url_image: images.url_image }
    v.scroll_x = 0.0
    v.scroll_y = 0.0
    v.revision = next_revision
    // A view bumps its own revision on every layout, resize and scroll, so each gets a range no other view reaches.
    next_revision += 4294967296u64
    v.has_activated = false
    v.has_tap = false
    v.sel_from = 0usize
    v.sel_to = 0usize
    v.copy_asked = false
    v.origin_x = 0.0
    v.origin_y = 0.0
    v.has_hover = false
    v.hover_node = html.NONE
    v.restyle = false
    v.tip = ""
    v.track_y = 0.0
    v.track_h = 0.0
    v.layout_mark = mem.mark(a)
    v.frame_mark = mem.mark(a)
    v.dark = false
    v.reduced_motion = false
    try do_layout(v, width, height)
    v.opened = true
    ret (v, ok)
}

// Lays the page out again for another viewport size, keeping the scroll position within the new bounds.
fn resize(v: *View, width: f32, height: f32) -> err {
    try do_layout(v, width, height)
    clamp_scroll(v)
    ret ok
}

// Applies the host's media preferences and lays the document out again, so a `prefers-color-scheme` or
// `prefers-reduced-motion` rule (and `light-dark()`) takes effect on the next paint. Unchanged preferences cost nothing.
fn set_preferences(v: *View, dark: bool, reduced_motion: bool) -> err {
    if v.dark == dark && v.reduced_motion == reduced_motion { ret ok }
    v.dark = dark
    v.reduced_motion = reduced_motion
    ret resize(v, v.width, v.height)
}

fn scroll_to(v: *View, x: f32, y: f32) {
    let ox = v.scroll_x
    let oy = v.scroll_y
    v.scroll_x = x
    v.scroll_y = y
    clamp_scroll(v)
    if v.scroll_x != ox || v.scroll_y != oy {
        v.tip = ""
        v.revision += 1u64
    }
}

fn scroll_by(v: *View, dx: f32, dy: f32) {
    scroll_to(v, v.scroll_x + dx, v.scroll_y + dy)
}

// --- Links.

// The `href` of the link under a viewport point, if any.
fn link_at(v: *View, x: f32, y: f32) -> (str, bool, str) {
    let hit = geom.hit_test(v.arena, &v.lay, v.lay.root, f64(x + v.scroll_x), f64(y + v.scroll_y))
    if hit == layout.NONE { ret ("", false, "") }
    var node = v.lay.boxes.items[usize(hit)].node
    while node != html.NONE {
        let n = &v.tree.nodes[usize(node)]
        if n.kind == .Element && str.eq(n.name, "a") {
            let (href, has) = dom.get_attribute(&v.tree, node, "href")
            if has {
                let (dest, has_dest) = dom.get_attribute(&v.tree, node, "target")
                if has_dest { ret (href, true, dest) }
                ret (href, true, "")
            }
        }
        node = n.parent
    }
    ret ("", false, "")
}

// Scroll state exposed to hosts that draw their own scrollbar.
fn scroll_y(v: *const View) -> f32 { ret v.scroll_y }
fn view_height(v: *const View) -> f32 { ret v.height }
fn scroll_extent(v: *const View) -> f32 { ret document_height(v) - v.height }
fn scroll_page_to(v: *View, y: f32) { scroll_to(v, v.scroll_x, y) }

// --- The vertical scrollbar: `widget.region(key, scrollbar_region(v), style, canvas of scrollbar(v))` beside the page.

// The thumb's top and length in a track `v.track_h` tall; a length of 0 when the page fits.
fn thumb(v: *const View) -> (f32, f32) {
    let extent = scroll_extent(v)
    if extent <= 0.0 || v.track_h <= 0.0 { ret (0.0, 0.0) }
    var len = v.track_h * v.height / (v.height + extent)
    if len < 24.0 { len = 24.0 }
    if len > v.track_h { len = v.track_h }
    ret ((v.track_h - len) * v.scroll_y / extent, len)
}

fn measure_scrollbar(ctx: *void, limits: ui_layout.Constraints) -> geometry.Size {
    var h = limits.max_height
    if !(h < 100000000.0) { h = 0.0 }
    ret geometry.Size { width: 10.0, height: h }
}

fn paint_scrollbar(ctx: *void, builder: *scene.Builder, area: geometry.Rect) -> err {
    let v = mem.cast[*View](ctx)
    v.track_y = area.y
    v.track_h = area.height
    let (top, len) = thumb(v)
    if len <= 0.0 { ret ok }
    let rect = geometry.rect(area.x + 1.0, area.y + top, area.width - 2.0, len)
    ret scene.push(builder, scene.Command { FillRect: scene.FillRect { rect: rect, brush: paint.Brush { Solid: paint.rgba(0.35, 0.35, 0.40, 0.55) } } })
}

// Puts the thumb's middle under the pointer, `y` in window coordinates.
fn drag_to(v: *View, y: f32) {
    let (top, len) = thumb(v)
    if len <= 0.0 || v.track_h <= len { ret }
    scroll_page_to(v, scroll_extent(v) * (y - v.track_y - len * 0.5) / (v.track_h - len))
}

fn gesture_scrollbar(ctx: *void, g: widget.Gesture) -> err {
    let v = mem.cast[*View](ctx)
    switch g {
    case .Tap as p:
        drag_to(v, p.y)
    case .DragStart as p:
        drag_to(v, p.y)
    case .DragMove as d:
        drag_to(v, d.position.y)
    default:
        ret ok
    }
    ret ok
}

fn scrollbar(v: *View) -> widget.Custom {
    ret widget.Custom { ctx: mem.cast[*void](v), measure: measure_scrollbar, paint: paint_scrollbar, state: widget.bytes_of[u64](&v.revision) }
}

fn scrollbar_region(v: *View) -> widget.Region {
    ret widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](v), invoke: gesture_scrollbar }, gestures: widget.GESTURE_TAP | widget.GESTURE_DRAG, enabled: true, focusable: false }
}

// Whether the pointer is currently over a link.
fn link_hovered(v: *const View) -> bool { ret v.has_hover }

// --- Hover: `:hover` styles, the cursor and `title` tooltips.

// The element under a viewport point, or html.NONE.
fn element_at(v: *View, x: f32, y: f32) -> html.NodeId {
    var node = node_at(v, x, y)
    while node != html.NONE && v.tree.nodes[usize(node)].kind != .Element {
        node = v.tree.nodes[usize(node)].parent
    }
    ret node
}

// The `title` of the nearest element that has one; an empty one hides an ancestor's.
fn title_of(v: *const View, from: html.NodeId) -> str {
    var node = from
    while node != html.NONE {
        if v.tree.nodes[usize(node)].kind == .Element {
            let (title, has) = dom.get_attribute(&v.tree, node, "title")
            if has { ret title }
        }
        node = v.tree.nodes[usize(node)].parent
    }
    ret ""
}

fn hover_at(v: *View, x: f32, y: f32) {
    let node = element_at(v, x, y)
    if node == v.hover_node { ret }
    v.hover_node = node
    v.restyle = true
    v.tip = title_of(v, node)
    v.tip_x = x
    v.tip_y = y
    v.revision += 1u64
}

fn styles_hover(v: *const View) -> bool {
    let (in_source, found) = str.find(v.source, ":hover")
    if found { ret true }
    var i = 0usize
    while i < v.sheets.len {
        let (in_sheet, in_one) = str.find(v.sheets[i], ":hover")
        if in_one { ret true }
        i += 1usize
    }
    ret false
}

// Restyles the document for a new hovered element; the host calls it between events, never while one is delivered.
// Answers whether it laid the page out again.
// ponytail: the whole document is restyled; restyle only the hovered chains when a large page makes that slow.
fn apply_hover(v: *View) -> bool {
    if !v.restyle { ret false }
    v.restyle = false
    if !styles_hover(v) { ret false }
    if do_layout(v, v.width, v.height) != ok { ret false }
    clamp_scroll(v)
    ret true
}

// The cursor the hovered element's style asks for, as `widget.request_cursor` numbers it.
fn cursor_shape(v: *const View) -> u8 {
    if v.hover_node == html.NONE || usize(v.hover_node) >= v.styles.len { ret 0u8 }
    let wanted = v.styles[usize(v.hover_node)].cursor
    if str.eq(wanted, "pointer") { ret 2u8 }
    if str.eq(wanted, "text") { ret 1u8 }
    if str.eq(wanted, "crosshair") { ret 3u8 }
    ret 0u8
}

// The tooltip to show now, empty when there is none.
fn tooltip(v: *const View) -> str { ret v.tip }

// The tooltip is a page of its own, so it wraps and breaks lines the way the document does. It is drawn over the page,
// below the pointer, or above it when there is no room below.
fn paint_tooltip(v: *View, builder: *scene.Builder) -> err {
    let (b0, be) = str.builder(v.arena, v.tip.len * 6usize + 256usize)
    if be != ok { ret be }
    var b = b0
    try str.push(&b, "<body style=margin:0><div style='display:inline-block;background:#ffffe1;border:1px solid #767676;padding:2px 6px;font:12px sans-serif;color:black;white-space:pre-wrap'>")
    var i = 0usize
    while i < v.tip.len {
        let ch = v.tip[i]
        if ch == 60u8 {
            try str.push(&b, "&lt;")
        } else if ch == 38u8 {
            try str.push(&b, "&amp;")
        } else {
            try str.push_byte(&b, ch)
        }
        i += 1usize
    }
    try str.push(&b, "</div>")
    let (tree, pe) = dom.parse(v.arena, str.done(&b), parse_options(), 16usize)
    if pe != ok { ret pe }
    var ctx = style.new_context(v.arena, 320.0f64, f64(v.height))
    let (styles, se) = mem.alloc[style.Style](v.arena, tree.used)
    if se != ok { ret se }
    var none = [1]str { "" }
    try style.compute_document(&ctx, &tree, none[0usize..1usize], styles)
    let (lay, le) = layout.layout_document(v.arena, &tree, styles, measure.measure_of(&v.host), 320.0f64, f64(v.height))
    if le != ok { ret le }
    var w = 0.0f32
    var h = 0.0f32
    var n = 0usize
    while n < lay.boxes.len {
        let item = &lay.boxes.items[n]
        if item.node != html.NONE && dom.is_html_named(&tree, item.node, "div") {
            w = f32(item.w)
            h = f32(item.h)
        }
        n += 1usize
    }
    var x = v.tip_x
    var y = v.tip_y + 20.0
    if x + w > v.width { x = v.width - w }
    if x < 0.0 { x = 0.0 }
    if y + h > v.height { y = v.tip_y - h - 4.0 }
    if y < 0.0 { y = 0.0 }
    let save: scene.Command = .Save
    let restore: scene.Command = .Restore
    try scene.push(builder, save)
    try scene.push(builder, scene.Command { Transform: geometry.transform_translate(x, y) })
    // Without the clip its own white canvas would cover the page around it.
    try scene.push(builder, scene.Command { Clip: scene.Clip { Rect: geometry.rect(0.0, 0.0, w, h) } })
    let env = measure.paint_env_of(&v.host)
    try css_paint.paint(v.arena, &lay, env, builder, geometry.rect(0.0, 0.0, 320.0, v.height), 0.0f64, 0.0f64)
    try scene.push(builder, restore)
    ret ok
}

// The node under a viewport point, or html.NONE.
fn node_at(v: *View, x: f32, y: f32) -> html.NodeId {
    let hit = geom.hit_test(v.arena, &v.lay, v.lay.root, f64(x + v.scroll_x), f64(y + v.scroll_y))
    if hit == layout.NONE { ret html.NONE }
    ret v.lay.boxes.items[usize(hit)].node
}

// --- The widget.

fn measure_view(ctx: *void, limits: ui_layout.Constraints) -> geometry.Size {
    let v = mem.cast[*View](ctx)
    var w = limits.max_width
    var h = limits.max_height
    if !(w < 100000000.0) { w = v.width }
    if !(h < 100000000.0) { h = v.height }
    ret geometry.Size { width: w, height: h }
}

fn paint_view(ctx: *void, builder: *scene.Builder, area: geometry.Rect) -> err {
    let v = mem.cast[*View](ctx)
    if area.width <= 0.0 || area.height <= 0.0 { ret ok }
    if area.width != v.width || area.height != v.height { try resize(v, area.width, area.height) }
    v.origin_x = area.x
    v.origin_y = area.y
    mem.reset(v.arena, v.frame_mark)
    let save: scene.Command = .Save
    let restore: scene.Command = .Restore
    try scene.push(builder, save)
    try scene.push(builder, scene.Command { Transform: geometry.transform_translate(area.x, area.y) })
    try scene.push(builder, scene.Command { Clip: scene.Clip { Rect: geometry.rect(0.0, 0.0, area.width, area.height) } })
    let env = measure.paint_env_of(&v.host)
    try css_paint.paint(v.arena, &v.lay, env, builder, geometry.rect(v.scroll_x, v.scroll_y, area.width, area.height), f64(v.scroll_x), f64(v.scroll_y))
    try paint_selection(v, builder)
    if v.tip.len > 0usize { try paint_tooltip(v, builder) }
    try scene.push(builder, restore)
    ret ok
}

// --- Selecting and finding text.
//
// The page's text is read off the layout, so it is what is on screen: hidden content has none. A wrapped line is a
// space, a `<br>` and a new block are line ends. ponytail: transforms and scrolled boxes are not followed, and only
// ASCII letters are matched without regard to case.

fn breaks_between(v: *const View, first: u32, last: u32) -> bool {
    var node = first
    while node != html.NONE && node < last {
        if dom.is_html_named(&v.tree, node, "br") { ret true }
        node += 1u32
    }
    ret false
}

fn page_text(v: *View) -> (PageText, err) {
    var none: PageText = zero
    var need = 1usize
    var i = 0usize
    while i < v.lay.frags.len {
        need += v.lay.frags.items[i].text.len + 1usize
        i += 1usize
    }
    let (runs, runs_error) = mem.alloc[Run](v.arena, v.lay.frags.len + 1usize)
    if runs_error != ok { ret (none, runs_error) }
    // the builder grows, so it is the last thing taken from the arena
    let (out, out_error) = str.builder(v.arena, need)
    if out_error != ok { ret (none, out_error) }
    var b = out
    var count = 0usize
    var length = 0usize
    var spaced = true
    var right = 0.0f64
    var box_of_line = layout.NONE
    var line_of_run = 0usize
    var node_of_run = html.NONE
    var box = v.lay.root
    while box != layout.NONE {
        let held = v.lay.boxes.items[usize(box)]
        if held.line_count > 0u32 {
            let (ox, oy) = layout.abs_origin(&v.lay, box)
            var at_line = usize(held.line_first)
            let end = at_line + usize(held.line_count)
            while at_line < end {
                let line = v.lay.lines.items[at_line]
                var f = usize(line.frag_first)
                while f < usize(line.frag_first) + usize(line.frag_count) {
                    let frag = v.lay.frags.items[f]
                    if frag.kind == .Text && frag.text.len > 0usize {
                        let node = v.lay.boxes.items[usize(frag.box)].node
                        var between: u8 = 0u8
                        if count > 0usize {
                            if box == box_of_line && at_line == line_of_run {
                                if !spaced && ox + frag.x - right > 1.0 { between = 32u8 }
                            } else if box != box_of_line || breaks_between(v, node_of_run, node) {
                                between = 10u8
                            } else if !spaced {
                                between = 32u8
                            }
                        }
                        if between != 0u8 {
                            let pushed = str.push_byte(&b, between)
                            if pushed != ok { ret (none, pushed) }
                            length += 1usize
                        }
                        runs[count] = Run { frag: u32(f), start: length, x: ox + frag.x, y: oy + frag.y }
                        count += 1usize
                        let pushed_text = str.push(&b, frag.text)
                        if pushed_text != ok { ret (none, pushed_text) }
                        length += frag.text.len
                        spaced = frag.text[frag.text.len - 1usize] == 32u8
                        right = ox + frag.x + frag.w
                        box_of_line = box
                        line_of_run = at_line
                        node_of_run = node
                    }
                    f += 1usize
                }
                at_line += 1usize
            }
        }
        // Depth first, which is the order of the document.
        if held.first != layout.NONE {
            box = held.first
        } else {
            while box != layout.NONE && v.lay.boxes.items[usize(box)].next == layout.NONE { box = v.lay.boxes.items[usize(box)].parent }
            if box != layout.NONE { box = v.lay.boxes.items[usize(box)].next }
        }
    }
    ret (PageText { text: str.done(&b), runs: runs[0usize..count] }, ok)
}

// How far into a piece of text its first `n` bytes reach.
fn prefix_width(v: *View, frag: layout.Frag, n: usize) -> f64 {
    if n == 0usize { ret 0.0 }
    if n >= frag.text.len { ret frag.w }
    let env = measure.paint_env_of(&v.host)
    let shaped = env.text(env.ctx, layout.st(&v.lay, v.lay.boxes.items[usize(frag.box)].style), frag.text[0usize..n])
    if mem.address_of(shaped) == 0usize { ret 0.0 }
    ret f64(shaped.bounds.width)
}

// The offset into the page's text of the place nearest to a point of the page.
fn offset_at(v: *View, page: PageText, x: f64, y: f64) -> usize {
    if page.runs.len == 0usize { ret 0usize }
    var best = 0usize
    var score = 1.0e30f64
    var i = 0usize
    while i < page.runs.len {
        let run = page.runs[i]
        let frag = v.lay.frags.items[usize(run.frag)]
        var dx = 0.0f64
        var dy = 0.0f64
        if x < run.x { dx = run.x - x }
        if x > run.x + frag.w { dx = x - run.x - frag.w }
        if y < run.y { dy = run.y - y }
        if y >= run.y + frag.h { dy = y - run.y - frag.h + 1.0 }
        // A line above or below counts for more than any distance along the line.
        if dy * 100000.0 + dx < score {
            score = dy * 100000.0 + dx
            best = i
        }
        i += 1usize
    }
    let run = page.runs[best]
    let frag = v.lay.frags.items[usize(run.frag)]
    var k = 0usize
    var reached = 0.0f64
    while k < frag.text.len {
        var next = k + 1usize
        while next < frag.text.len && (frag.text[next] & 192u8) == 128u8 { next += 1usize }
        let width = prefix_width(v, frag, next)
        if x - run.x < (reached + width) / 2.0 { ret run.start + k }
        reached = width
        k = next
    }
    ret run.start + frag.text.len
}

fn selected(v: *const View) -> (usize, usize) {
    if v.sel_from <= v.sel_to { ret (v.sel_from, v.sel_to) }
    ret (v.sel_to, v.sel_from)
}

fn select_range(v: *View, from: usize, to: usize) {
    v.sel_from = from
    v.sel_to = to
    v.revision += 1u64
}

fn select_all(v: *View) {
    let (page, e) = page_text(v)
    if e == ok { select_range(v, 0usize, page.text.len) }
}

// The selected text, empty when there is none; it lasts until the next paint.
fn selected_text(v: *View) -> str {
    let (lo, hi) = selected(v)
    if lo == hi { ret "" }
    let (page, e) = page_text(v)
    if e != ok || lo >= page.text.len { ret "" }
    if hi > page.text.len { ret page.text[lo..page.text.len] }
    ret page.text[lo..hi]
}

fn lower(c: u8) -> u8 {
    if c >= 65u8 && c <= 90u8 { ret c + 32u8 }
    ret c
}

fn matches_at(text: str, at: usize, query: str) -> bool {
    var i = 0usize
    while i < query.len {
        if lower(text[at + i]) != lower(query[i]) { ret false }
        i += 1usize
    }
    ret true
}

// Selects the next place the page says `query`, coming round to the top, and scrolls it into view.
fn find(v: *View, query: str) -> bool {
    let (page, e) = page_text(v)
    let (lo, hi) = selected(v)
    if e != ok || query.len == 0usize || query.len > page.text.len {
        select_range(v, 0usize, 0usize)
        ret false
    }
    var from = lo
    if hi - lo == query.len && hi <= page.text.len && matches_at(page.text, lo, query) { from = lo + 1usize }
    let places = page.text.len - query.len + 1usize
    if from >= places { from = 0usize }
    var tried = 0usize
    while tried < places {
        var at = from + tried
        if at >= places { at -= places }
        if matches_at(page.text, at, query) {
            select_range(v, at, at + query.len)
            var i = 0usize
            while i + 1usize < page.runs.len && page.runs[i + 1usize].start <= at { i += 1usize }
            let y = f32(page.runs[i].y)
            let h = f32(v.lay.frags.items[usize(page.runs[i].frag)].h)
            if y < v.scroll_y || y + h > v.scroll_y + v.height { scroll_to(v, v.scroll_x, y - v.height / 3.0) }
            ret true
        }
        tried += 1usize
    }
    select_range(v, 0usize, 0usize)
    ret false
}

// Whether Ctrl+C asked for the selection to be copied (cleared by reading it); the clipboard is the host's.
fn take_copy(v: *View) -> bool {
    let asked = v.copy_asked
    v.copy_asked = false
    ret asked
}

fn paint_selection(v: *View, builder: *scene.Builder) -> err {
    let (lo, hi) = selected(v)
    if lo == hi { ret ok }
    let (page, e) = page_text(v)
    if e != ok { ret e }
    var i = 0usize
    while i < page.runs.len {
        let run = page.runs[i]
        let frag = v.lay.frags.items[usize(run.frag)]
        let end = run.start + frag.text.len
        if run.start < hi && end > lo {
            var a = 0usize
            var b = frag.text.len
            if lo > run.start { a = lo - run.start }
            if hi < end { b = hi - run.start }
            let left = prefix_width(v, frag, a)
            let right = prefix_width(v, frag, b)
            let box = geometry.rect(f32(run.x + left) - v.scroll_x, f32(run.y) - v.scroll_y, f32(right - left), f32(frag.h))
            try scene.push(builder, scene.Command { FillRect: scene.FillRect { rect: box, brush: paint.Brush { Solid: paint.rgba(0.2, 0.45, 0.95, 0.35) } } })
        }
        i += 1usize
    }
    ret ok
}

// The canvas; the view must outlive the widget tree that refers to it.
fn custom(v: *View) -> widget.Custom {
    ret widget.Custom { ctx: mem.cast[*void](v), measure: measure_view, paint: paint_view, state: widget.bytes_of[u64](&v.revision) }
}

// The text of every laid-out fragment with its position (x,y), for the conformance runner's `--text`.
fn fragment_text(v: *View) -> str {
    var need = 16usize
    var i = 0usize
    while i < v.lay.frags.len {
        need += v.lay.frags.items[i].text.len + 48usize
        i += 1usize
    }
    let (b0, be) = str.builder(v.arena, need)
    if be != ok { ret "" }
    var b = b0
    i = 0usize
    while i < v.lay.frags.len {
        let t = v.lay.frags.items[i].text
        if t.len > 0usize {
            let e1 = str.push_i64(&b, i64(v.lay.frags.items[i].x))
            let e2 = str.push(&b, ",")
            let e3 = str.push_i64(&b, i64(v.lay.frags.items[i].y))
            let e4 = str.push(&b, ":")
            let e5 = str.push(&b, t)
            let e6 = str.push(&b, " | ")
        }
        i += 1usize
    }
    ret str.done(&b)
}

// Notches of the mouse wheel scroll this many pixels.
fn wheel_step() -> f32 { ret 48.0 }

fn gesture_view(ctx: *void, g: widget.Gesture) -> err {
    let v = mem.cast[*View](ctx)
    switch g {
    case .Wheel as w:
        scroll_by(v, 0.0, 0.0 - w.notches * wheel_step())
    case .DragMove as d:
        let (page, e) = page_text(v)
        if e != ok { ret e }
        // Dragged past an edge, the page follows.
        if d.position.y < v.origin_y { scroll_by(v, 0.0, 0.0 - 20.0) }
        if d.position.y > v.origin_y + v.height { scroll_by(v, 0.0, 20.0) }
        v.tip = ""
        let from = offset_at(v, page, f64(d.start.x - v.origin_x + v.scroll_x), f64(d.start.y - v.origin_y + v.scroll_y))
        let to = offset_at(v, page, f64(d.position.x - v.origin_x + v.scroll_x), f64(d.position.y - v.origin_y + v.scroll_y))
        select_range(v, from, to)
    case .Tap as p:
        v.sel_from = 0usize
        v.sel_to = 0usize
        v.tip = ""
        v.revision += 1u64
        v.tap_x = p.x - v.origin_x
        v.tap_y = p.y - v.origin_y
        v.has_tap = true
        let (href, has, dest) = link_at(v, p.x - v.origin_x, p.y - v.origin_y)
        if has {
            v.activated = href
            v.activated_target = dest
            v.has_activated = true
        }
    case .Hover as p:
        let (href, has, ignored_target) = link_at(v, p.x - v.origin_x, p.y - v.origin_y)
        v.hover_link = href
        v.has_hover = has
        hover_at(v, p.x - v.origin_x, p.y - v.origin_y)
    case .HoverEnd:
        v.has_hover = false
        if v.hover_node != html.NONE {
            v.hover_node = html.NONE
            v.restyle = true
            v.tip = ""
            v.revision += 1u64
        }
    default:
        ret ok
    }
    ret ok
}

// Wheel scrolling, taps (links) and hover over the canvas: wrap it in `widget.region(key, region(v), style, canvas)`.
// The region is focusable, so a tap gives the document the keyboard: an ancestor `widget.scope` with `keys(v)` then
// receives the keys and scrolls it.
fn region(v: *View) -> widget.Region {
    ret widget.Region { gesture: widget.GestureAction { ctx: mem.cast[*void](v), invoke: gesture_view }, gestures: widget.GESTURE_TAP | widget.GESTURE_DRAG | widget.GESTURE_HOVER | widget.GESTURE_WHEEL | widget.GESTURE_PRIMARY, enabled: true, focusable: true }
}

// Arrows scroll 40 px; PageDown/PageUp a viewport less a line; Home/End the top and bottom; Space pages down,
// Shift+Space pages up.
fn key_scroll(ctx: *void, k: input.KeyEvent) -> err {
    let v = mem.cast[*View](ctx)
    let code = k.key.physical
    if k.modifiers.control && code == 65u32 {
        select_all(v)
    } else if k.modifiers.control && code == 67u32 {
        v.copy_asked = true
    } else if code == 38u32 {
        scroll_by(v, 0.0, 0.0 - 40.0)
    } else if code == 40u32 {
        scroll_by(v, 0.0, 40.0)
    } else if code == 34u32 || (code == 32u32 && !k.modifiers.shift) {
        scroll_by(v, 0.0, v.height - 40.0)
    } else if code == 33u32 || (code == 32u32 && k.modifiers.shift) {
        scroll_by(v, 0.0, 0.0 - (v.height - 40.0))
    } else if code == 36u32 {
        scroll_to(v, v.scroll_x, 0.0)
    } else if code == 35u32 {
        scroll_to(v, v.scroll_x, document_height(v))
    } else if code == 37u32 {
        scroll_by(v, 0.0 - 40.0, 0.0)
    } else if code == 39u32 {
        scroll_by(v, 40.0, 0.0)
    }
    ret ok
}

// The scroll keys as a scope's handler: wrap the region in
// `widget.scope(key, widget.Scope { ..., keys: keys(v) }, style, [the region])`.
fn keys(v: *View) -> widget.Change[input.KeyEvent] {
    ret widget.Change[input.KeyEvent] { ctx: mem.cast[*void](v), invoke: key_scroll }
}

// The viewport position of the last tap (cleared by reading it), for the page's own click handlers.
fn take_tap(v: *View) -> (f32, f32, bool) {
    if !v.has_tap { ret (0.0, 0.0, false) }
    v.has_tap = false
    ret (v.tap_x, v.tap_y, true)
}

// The `target` of the link `take_activated` last returned, empty when it has none.
fn activated_target(v: *const View) -> str { ret v.activated_target }

// The link the last tap activated (cleared by reading it).
fn take_activated(v: *View) -> (str, bool) {
    if !v.has_activated { ret ("", false) }
    v.has_activated = false
    ret (v.activated, true)
}

// --- Accessibility -----------------------------------------------------------------------------------------------------
//
// The document as a widget content tree: `e.fmt.html.accessible` gives the roles and names (native and ARIA, accName
// precedence); this module numbers the nodes from A11Y_SLOT_BASE and hands them to the runtime through
// `semantics(v)`, so a host publishes them under the view's own node. Bounds, actions, relations and live regions are
// not filled yet.

const A11Y_SLOT_BASE: u32 = 2147483648u32

fn a11y_role(r: accessible.Role) -> accessibility.Role {
    switch r {
    case .Text:
        ret accessibility.Role.Text
    case .Heading:
        ret accessibility.Role.Heading
    case .Link:
        ret accessibility.Role.Link
    case .Button:
        ret accessibility.Role.Button
    case .Image:
        ret accessibility.Role.Image
    case .TextField:
        ret accessibility.Role.TextField
    case .Checkbox:
        ret accessibility.Role.Checkbox
    case .Radio:
        ret accessibility.Role.Radio
    case .Combobox:
        ret accessibility.Role.Combobox
    case .Listbox:
        ret accessibility.Role.Listbox
    case .Slider:
        ret accessibility.Role.Slider
    case .Progressbar:
        ret accessibility.Role.Progress
    case .List:
        ret accessibility.Role.List
    case .ListItem:
        ret accessibility.Role.ListItem
    case .Table:
        ret accessibility.Role.Table
    case .Row:
        ret accessibility.Role.Row
    case .Cell:
        ret accessibility.Role.Cell
    case .ColumnHeader:
        ret accessibility.Role.ColumnHeader
    case .RowHeader:
        ret accessibility.Role.RowHeader
    case .Main:
        ret accessibility.Role.Main
    case .Region:
        ret accessibility.Role.Region
    case .Dialog:
        ret accessibility.Role.Dialog
    case .Separator:
        ret accessibility.Role.Separator
    case .Figure:
        ret accessibility.Role.Image
    default:
        ret accessibility.Role.Group
    }
}

fn a11y_count(n: *const accessible.Node) -> usize {
    var total = 1usize
    var i = 0usize
    while i < n.children.len {
        total += a11y_count(&n.children[i])
        i += 1usize
    }
    ret total
}

// The state bits `e.ui.accessibility` uses for the flags a document exposes.
fn a11y_flags(n: *const accessible.Node) -> u32 {
    var bits = 0u32
    if n.disabled { bits = bits | 1u32 }
    if n.selected { bits = bits | 4u32 }
    if n.checked { bits = bits | 8u32 }
    if n.expanded { bits = bits | 16u32 }
    if n.checked_mixed { bits = bits | 64u32 }
    if n.invalid { bits = bits | 256u32 }
    if n.required { bits = bits | 512u32 }
    ret bits
}

fn a11y_fill(n: *const accessible.Node, v: *const View, boxes: []const u32, a: *mem.Arena, out: []widget.A11yNode, next: *usize) -> (u32, err) {
    var none: u32 = 0u32
    let at = *next
    *next += 1usize
    let (kids, kids_error) = mem.alloc[u32](a, n.children.len)
    if kids_error != ok { ret (none, kids_error) }
    var i = 0usize
    while i < n.children.len {
        let (child, child_error) = a11y_fill(&n.children[i], v, boxes, a, out, next)
        if child_error != ok { ret (none, child_error) }
        kids[i] = child
        i += 1usize
    }
    var bounds = geometry.rect(0.0, 0.0, 0.0, 0.0)
    if n.node_id >= 0i64 && usize(n.node_id) < boxes.len {
        let box_at = boxes[usize(n.node_id)]
        if box_at != layout.NONE {
            let r = geom.bounding_rect(a, &v.lay, box_at)
            bounds = geometry.rect(f32(r.x) - v.scroll_x + v.origin_x, f32(r.y) - v.scroll_y + v.origin_y, f32(r.w), f32(r.h))
        }
    }
    let role = a11y_role(n.role)
    var sem: widget.Semantics = zero
    sem.role = accessibility.role_code(role)
    sem.label = n.name
    if n.has_value { sem.value = n.value }
    if n.has_url { sem.hint = n.url }
    sem.states = a11y_flags(n)
    if role == accessibility.Role.Link || role == accessibility.Role.Button { sem.actions = accessibility.ACTION_PRESS }
    if n.has_level && n.level > 0i64 { sem.level = u8(n.level) }
    out[at] = widget.A11yNode { slot: A11Y_SLOT_BASE + u32(at), semantics: sem, bounds: bounds, children: kids[0usize..n.children.len] }
    ret (A11Y_SLOT_BASE + u32(at), ok)
}

// The document's content tree (node 0 is its root). Called by the accessibility builder through `semantics(v)`.
fn a11y(v: *View, a: *mem.Arena) -> (widget.A11yTree, err) {
    var empty = widget.A11yTree { nodes: zero }
    var doc = html.Document { nodes: v.tree.nodes, root: v.tree.root, quirks: v.tree.quirks }
    var root = v.tree.root
    var i = 0usize
    while i < v.tree.used {
        if str.eq(v.tree.nodes[i].name, "body") {
            root = u32(i)
            break
        }
        i += 1usize
    }
    let acc = accessible.build_tree(a, &doc, root)
    let (out, out_error) = mem.alloc[widget.A11yNode](a, a11y_count(&acc))
    if out_error != ok { ret (empty, out_error) }
    // One laid-out box per element, the way the page's own geometry hook finds them.
    let (boxes, boxes_error) = mem.alloc[u32](a, v.tree.used)
    if boxes_error != ok { ret (empty, boxes_error) }
    var bi = 0usize
    while bi < v.tree.used {
        boxes[bi] = layout.NONE
        bi += 1usize
    }
    var b = 0usize
    while b < v.lay.boxes.len {
        let bx = &v.lay.boxes.items[b]
        if !bx.anonymous && bx.node != html.NONE && usize(bx.node) < boxes.len && boxes[usize(bx.node)] == layout.NONE { boxes[usize(bx.node)] = u32(b) }
        b += 1usize
    }
    var next = 0usize
    let (root_slot, fill_error) = a11y_fill(&acc, v, boxes, a, out, &next)
    if fill_error != ok { ret (empty, fill_error) }
    ret (widget.A11yTree { nodes: out[0usize..next] }, ok)
}

fn a11y_build(ctx: *void, a: *mem.Arena) -> (widget.A11yTree, err) {
    let v = mem.cast[*View](ctx)
    let (tree, tree_error) = a11y(v, a)
    ret (tree, tree_error)
}

// The semantics a view's canvas carries so that its document reaches the accessibility tree: wrap `custom(v)` in
// `widget.semantics(key, semantics(v), style, [the canvas])`.
fn semantics(v: *View) -> widget.Semantics {
    var s: widget.Semantics = zero
    s.content = widget.A11y { ctx: mem.cast[*void](v), build: a11y_build }
    ret s
}
