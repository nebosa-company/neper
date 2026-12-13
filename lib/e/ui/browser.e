// `e.ui.browser` (browser tracker 7.1, 7.2): one browsing context as an `e.ui` control. It is the windowed layer over
// `e.web.shell` (session history, the omnibox rules, error pages) and `e.web.page` (fetch, parse, style, layout, paint,
// scripts): `attach` binds the control to a shell tab, `pump` is the tab's frame of work (timers, a navigation the
// scripts asked for, a tap reaching the page and then its link), `state` is what a caller's chrome reads, and `canvas`
// / `region` are the widgets it composes into its own tree. Chrome (tabs, omnibox, bookmarks, downloads) is not here.
//
// The control keeps no state of its own: a `Browser` is two pointers, so a caller may make one wherever it needs it (a
// frame, an event handler) and never has to keep it in step with a tab. The page and its history live in the tab,
// which is what lets a reload, a back or a forward replace the page without the caller re-binding anything.
use e.gfx.scene as scene
use e.mem
use e.str
use e.ui.accessibility
use e.ui.html_view as view
use e.ui.input
use e.ui.widget
use e.web.page as page
use e.web.shell as shell

// What the caller's chrome shows: the address, the page's title, whether a page is loaded, why it failed, and whether
// the tab's session history has an entry in each direction.
type State = struct { url: str, title: str, ready: bool, error_text: str, can_back: bool, can_forward: bool }

type Browser = struct { sh: *shell.Shell, tab: *shell.Tab }

// Binds the control to a shell tab; the same tab gives the same browsing context.
fn attach(sh: *shell.Shell, t: *shell.Tab) -> Browser {
    ret Browser { sh: sh, tab: t }
}

fn has_page(b: *const Browser) -> bool { ret b.tab.loaded }

fn state(b: *const Browser) -> State {
    let t = b.tab
    ret State {
        url: shell.current_entry(t).url,
        title: shell.tab_title(t),
        ready: t.loaded,
        error_text: t.error_text,
        can_back: shell.can_go_back(t),
        can_forward: shell.can_go_forward(t)
    }
}

// Navigates to what the omnibox makes of `address` (an address, a host name, or a search for the text). A load that
// fails leaves the error page, so `state().error_text` says why while `ready` stays true.
fn navigate(b: *Browser, address: str) -> err {
    ret shell.navigate(b.sh, b.tab, address)
}

// Moves through the tab's session history; false when there is no entry in that direction.
fn back(b: *Browser) -> bool {
    ret shell.go_back(b.sh, b.tab)
}

fn forward(b: *Browser) -> bool {
    ret shell.go_forward(b.sh, b.tab)
}

// Loads the current entry again into the tab's arena, which gives the tab a new page object.
fn reload(b: *Browser) {
    shell.reload(b.sh, b.tab)
}

// --- Driving the page. The control's scriptable surface: run JavaScript in the page's own realm, and read back what it
// did. A host that embeds the browser uses these to automate a page (fill a field, click a control, wait for a node), to
// which `pump` then delivers the resulting microtasks and timers.

// Whether a page is loaded and has a scripting context to drive.
fn scriptable(b: *const Browser) -> bool {
    ret b.tab.loaded && b.tab.pg.scripted
}

// Evaluates `source` in the page's realm and runs the jobs it queued, then lays the page out again if the DOM changed.
// Answers false when there is nothing to evaluate in, or the script threw; `eval_error` then names the exception.
// CSP's `script-src` applies exactly as it does to the page's own scripts.
fn eval_js(b: *Browser, source: str) -> bool {
    if !scriptable(b) { ret false }
    ret page.eval_js(b.tab.pg, source)
}

// The exception the last `eval_js` threw, or the empty string.
fn eval_error(b: *const Browser) -> str {
    if !b.tab.loaded { ret "" }
    ret page.eval_error(b.tab.pg)
}

// Evaluates `source` as an expression in the page's realm and answers its result as a string (`String(result)`), plus
// whether it succeeded. This is the read half of driving a page: `eval_js` answers whether a script ran, this answers
// what it produced, so a host can do `(text, ok) = eval_value(b, "document.title")`.
fn eval_value(b: *Browser, source: str) -> (str, bool) {
    if !scriptable(b) { ret ("", false) }
    let (text, usable) = page.eval_value(b.tab.pg, source)
    ret (text, usable)
}

// Answers whether an expression in the page's realm is truthy, for polling a condition.
fn eval_truthy(b: *Browser, source: str) -> bool {
    let (text, usable) = eval_value(b, source)
    if !usable { ret false }
    if str.eq(text, "true") { ret true }
    if str.eq(text, "false") || str.eq(text, "") || str.eq(text, "0") || str.eq(text, "null") || str.eq(text, "undefined") { ret false }
    // Anything else that is not the empty string is truthy in JavaScript.
    ret true
}

// Answers the number an expression evaluates to, plus whether it was a number. A `NaN` answer is a number, so a caller
// that needs a finite value checks it; `usable` is false when there is no realm or the script threw.
fn eval_number(b: *Browser, source: str) -> (f64, bool) {
    if !scriptable(b) { ret (0.0f64, false) }
    let (value, usable) = page.eval_number(b.tab.pg, source)
    ret (value, usable)
}

// The text of the first element matching a CSS selector, or "" when nothing matches. `usable` is false when the page
// has no realm, the selector is invalid, or the script threw. This is the shape most automation wants.
fn query(b: *Browser, selector: str) -> (str, bool) {
    if !scriptable(b) { ret ("", false) }
    let (text, found) = page.query_text(b.tab.pg, selector)
    ret (text, found)
}

// The value of an attribute on the first element matching a CSS selector; `usable` is false when nothing matches or the
// element has no such attribute.
fn query_attr(b: *Browser, selector: str, name: str) -> (str, bool) {
    if !scriptable(b) { ret ("", false) }
    let (value, found) = page.query_attr(b.tab.pg, selector, name)
    ret (value, found)
}

// The text of every element matching a selector, separated by `separator` (use "\n" for one per line). Answers "" plus
// false when nothing matches. For a host that reads a list of rows or items in one call.
fn query_all(b: *Browser, selector: str, separator: str) -> (str, bool) {
    if !scriptable(b) { ret ("", false) }
    let (text, found) = page.query_all_text(b.tab.pg, selector, separator)
    ret (text, found)
}

// Puts `value` into the input, textarea or select matching `selector`, the way a user typing into it would: the element's
// `value` is set and `input` and `change` events are dispatched, so the page's own handlers run as they would for real
// input. Answers false when nothing matches or the page has no realm.
fn set_value(b: *Browser, selector: str, value: str) -> bool {
    if !scriptable(b) { ret false }
    ret page.set_value(b.tab.pg, selector, value)
}

// Runs the page's event loop until `source` is truthy or `timeout_ms` have passed, answering whether the condition
// held. This is what an automating host needs after any action: after `eval_js` that starts a timer, after a click, or
// after a navigation. The clock starts at `start_ms` - the same monotonic millisecond clock `pump` takes - and each step
// jumps to the next due timer, so a page waiting on `setTimeout` or a promise chain is driven rather than starved.
//
// A navigation the page asked for is a load in progress, not an idle page: `pump` follows it and the tab comes back with
// a new page whose realm and condition names differ, so `eval_truthy` answers false until the reload has settled. The
// loop therefore keeps going while the address changes, and only gives up when nothing is scheduled, nothing changed,
// and no load is pending.
fn wait_for(b: *Browser, source: str, start_ms: f64, timeout_ms: f64) -> bool {
    if eval_truthy(b, source) { ret true }
    var now = start_ms
    let deadline = start_ms + timeout_ms
    var address = b.tab.pg.url
    while now < deadline {
        let due = page.next_wakeup(b.tab.pg)
        var step = 1.0f64
        if due > now { step = due - now }
        if due < 0.0f64 { step = 1.0f64 }
        now = now + step
        let next_address = b.tab.pg.url
        let changed = pump(b, now)
        // A navigation replaced the document: the condition must be re-evaluated in the new realm, and the deadline keeps
        // running so a redirect loop cannot spin forever.
        let navigated = !str.eq(address, next_address) || !str.eq(address, b.tab.pg.url)
        address = b.tab.pg.url
        if eval_truthy(b, source) { ret true }
        // Nothing scheduled, nothing changed and no load in flight: no further pump can make the condition true.
        if due < 0.0f64 && !changed && !navigated { break }
    }
    ret eval_truthy(b, source)
}

// The host's media preferences for every page of this browser: `dark` answers `prefers-color-scheme` (and
// `light-dark()`), `reduced_motion` answers `prefers-reduced-motion`. A page whose answer changes is laid out again,
// so the next frame paints it; a page loaded later is laid out with them from the start.
fn set_preferences(b: *Browser, dark: bool, reduced_motion: bool) {
    shell.set_preferences(b.sh, dark, reduced_motion)
}

// Binds the page's images and web fonts to the frame's renderer. Meant to be called every frame: a page loaded since
// the last one (reload, back, forward, a link) has no renderer yet, and an unchanged one costs two field reads.
fn ensure_renderer(b: *Browser, r: *scene.Renderer) {
    let t = b.tab
    if !t.loaded { ret }
    if t.pg.has_renderer && mem.address_of(t.pg.renderer) == mem.address_of(r) { ret }
    page.attach_renderer(t.pg, r)
}

// Scroll state for a host-drawn scrollbar.
fn scroll_y(b: *const Browser) -> f32 {
    if !b.tab.loaded { ret 0.0 }
    ret b.tab.pg.view.scroll_y
}
fn view_height(b: *const Browser) -> f32 {
    if !b.tab.loaded { ret 0.0 }
    ret b.tab.pg.view.height
}
fn scroll_extent(b: *const Browser) -> f32 {
    if !b.tab.loaded { ret 0.0 }
    ret f32(b.tab.pg.view.lay.doc_height) - b.tab.pg.view.height
}
fn scroll_to(b: *Browser, y: f32) {
    if !b.tab.loaded { ret }
    view.scroll_page_to(b.tab.pg.view, y)
}

// Whether the page's pointer is over a link, for the host's hand cursor.
fn link_hovered(b: *const Browser) -> bool {
    if !b.tab.loaded { ret false }
    ret b.tab.pg.view.has_hover
}

// One frame of the tab's work: timers and promise jobs, a navigation its scripts asked for, a tap that reaches the
// page's click handlers, and a link tap those handlers did not cancel. True when the page changed and must be painted.
fn pump(b: *Browser, now_ms: f64) -> bool {
    let t = b.tab
    if !t.loaded { ret false }
    var changed = page.tick(t.pg, now_ms)
    if view.apply_hover(t.pg.view) { changed = true }
    if shell.follow_pending(b.sh, t) { changed = true }
    let (tx, ty, tapped) = view.take_tap(t.pg.view)
    var allowed = true
    if tapped { allowed = page.click(t.pg, tx, ty) }
    let (link, hit) = view.take_activated(t.pg.view)
    if hit && allowed {
        let (abs, good) = page.resolve_against(b.sh.a, &t.pg.base, link)
        if good {
            if shell.navigate(b.sh, t, abs) == ok { changed = true }
        }
    }
    ret changed
}

// One frame like `pump`, but the page never navigates itself: every link the user activates, and every navigation its
// scripts ask for, is returned for the host to decide what `card:`, `mailto:` or a web address means. The last result
// is true for a `target=_blank` link, which asks to be opened outside the application.
fn pump_external(b: *Browser, now_ms: f64) -> (bool, str, bool, bool) {
    let t = b.tab
    if !t.loaded { ret (false, "", false, false) }
    var changed = page.tick(t.pg, now_ms)
    if view.apply_hover(t.pg.view) { changed = true }
    let (tx, ty, tapped) = view.take_tap(t.pg.view)
    var allowed = true
    if tapped { allowed = page.click(t.pg, tx, ty) }
    var (link, hit) = view.take_activated(t.pg.view)
    if !allowed { hit = false }
    let blank = hit && str.eq(view.activated_target(t.pg.view), "_blank")
    // Taken even when a link was: an anchor's default action asks for the same address again.
    let (dest, asked) = page.take_navigation(t.pg)
    if !hit {
        link = dest
        hit = asked
    }
    if !hit { ret (changed, "", false, false) }
    let (abs, good) = page.resolve_against(b.sh.a, &t.pg.base, link)
    if good { ret (changed, abs, true, blank) }
    ret (changed, link, true, blank)
}

// The cursor over the page, for `widget.request_cursor`.
fn cursor_shape(b: *const Browser) -> u8 {
    if !b.tab.loaded { ret 0u8 }
    ret view.cursor_shape(b.tab.pg.view)
}

// The `title` tooltip the page is showing, empty when there is none.
fn tooltip(b: *const Browser) -> str {
    if !b.tab.loaded { ret "" }
    ret view.tooltip(b.tab.pg.view)
}

// Whether a timer is due by `now_ms`, the same clock `pump` is given: an idle window asks for no frame, so a timer
// minutes away costs nothing while the caller still wakes for one that is due.
fn timer_due(b: *const Browser, now_ms: f64) -> bool {
    if !b.tab.loaded { ret false }
    let due = page.next_wakeup(b.tab.pg)
    ret due >= 0.0f64 && due <= now_ms
}

// The page's canvas: wrap it in `region` and put both in the caller's tree. A tab with no page has an empty canvas,
// where the caller draws its own start page.
fn canvas(b: *Browser) -> widget.Custom {
    if !b.tab.loaded { ret zero }
    ret view.custom(b.tab.pg.view)
}

// Wheel scrolling, taps (links) and hover over the canvas.
fn region(b: *Browser) -> widget.Region {
    if !b.tab.loaded { ret zero }
    ret view.region(b.tab.pg.view)
}

// The page's vertical scrollbar, to stand beside the region: `widget.region(key, scrollbar_region(b), ..)` over a
// custom of `scrollbar(b)`.
fn scrollbar(b: *Browser) -> widget.Custom {
    if !b.tab.loaded { ret zero }
    ret view.scrollbar(b.tab.pg.view)
}

fn scrollbar_region(b: *Browser) -> widget.Region {
    if !b.tab.loaded { ret zero }
    ret view.scrollbar_region(b.tab.pg.view)
}

// The page's scroll keys, for a `widget.scope` around the region: a tap inside the region focuses it, so arrows,
// PageUp/PageDown, Home/End and Space scroll the document.
fn keys(b: *Browser) -> widget.Change[input.KeyEvent] {
    if !b.tab.loaded { ret zero }
    ret view.keys(b.tab.pg.view)
}

// --- Accessibility -----------------------------------------------------------------------------------------------------
//
// The page's document tree as an `e.ui.accessibility` tree, for a host that publishes or inspects it. The roles and
// names come from `e.fmt.html.accessible` by way of `e.ui.html_view.a11y`; `semantics` is what puts the same tree into
// the widget tree under the canvas, so `e.ui.app` publishes it when a screen reader is listening. Bounds, actions,
// relations and live regions are not filled yet.

// The page's accessibility tree on its own; a tab with no page answers an empty tree.
fn a11y_tree(b: *Browser, a: *mem.Arena) -> (accessibility.Tree, err) {
    var empty = accessibility.Tree { root: zero, nodes: zero }
    if !b.tab.loaded { ret (empty, ok) }
    let (content, content_error) = view.a11y(b.tab.pg.view, a)
    if content_error != ok { ret (empty, content_error) }
    let (tree, tree_error) = accessibility.content_tree(a, &content)
    ret (tree, tree_error)
}

// The semantics that carries the page's content into the widget tree: the caller wraps `canvas(b)` in
// `widget.semantics(key, semantics(b), style, [the canvas])`.
fn semantics(b: *Browser) -> widget.Semantics {
    if !b.tab.loaded { ret zero }
    ret view.semantics(b.tab.pg.view)
}
