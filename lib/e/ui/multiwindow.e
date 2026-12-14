// `e.ui.multiwindow`: an app with more than one operating-system window. Each window is its own
// `app.App` -- its own tree, focus and scale -- and a `Set` ties them to the window that opened
// them: a dialog takes its owner's input until it closes, a tool window stands beside its owner and
// may sit on any monitor. Both stay above the owner and close with it.
//
// `step` drives every window; call it (or `run`) in place of `app.step`. A window closes itself from
// its own callbacks with `app.stop`, never with `close`, which frees what the callback runs in.
// ponytail: each window opens its own device and renderer; share them if opening one is ever slow.

use e.mem
use e.os
use e.time
use e.ui.app
use e.ui.input
use e.ui.widget
use e.ui.window

const MAX: usize = 16usize
type Kind = enum u8 { Dialog, Tool }
type Set = struct { apps: [16]app.App, owners: [16]usize, kinds: [16]Kind, live: [16]bool }
error Full

// Slot 0 is the main window: when it closes, every window does.
fn start(set: *Set, main: app.App) {
    set.apps[0usize] = main
    set.live[0usize] = true
}

fn host_of(held: *app.App) -> (os.Window, err) {
    var none: os.Window = zero
    let (s, state_error) = app.state_of(held)
    if state_error != ok { ret (none, state_error) }
    let (host, host_error) = window.host_window(&s.win)
    ret (host, host_error)
}

// Opens a window owned by the one in slot `owner`, answering its slot. It takes what it needs from
// `a`, which the caller may give back once the window is closed.
fn open[Ctx: type](set: *Set, a: *mem.Arena, owner: usize, kind: Kind, options: app.Options, builder: app.Builder[Ctx]) -> (usize, err) {
    if owner >= MAX || !set.live[owner] { ret (0usize, app.Closed) }
    var slot = 1usize
    while slot < MAX && set.live[slot] { slot += 1usize }
    if slot >= MAX { ret (0usize, Full) }
    let (parent, parent_error) = host_of(&set.apps[owner])
    if parent_error != ok { ret (0usize, parent_error) }
    let (made, init_error) = app.init[Ctx](a, options, builder)
    if init_error != ok { ret (0usize, init_error) }
    set.apps[slot] = made
    let (child, child_error) = host_of(&set.apps[slot])
    var owned = child_error
    if owned == ok { owned = os.window_set_owner(child, parent, kind == Kind.Dialog, kind == Kind.Tool) }
    // A host that cannot tie the windows still gets both; `step` blocks the owner either way.
    if owned != ok && owned != os.Unsupported {
        let abandoned = app.close(&set.apps[slot])
        ret (0usize, owned)
    }
    set.owners[slot] = owner
    set.kinds[slot] = kind
    set.live[slot] = true
    ret (slot, ok)
}

fn app_of(set: *Set, slot: usize) -> *app.App { ret &set.apps[slot] }

fn is_open(set: *const Set, slot: usize) -> bool { ret slot < MAX && set.live[slot] }

// Whether a dialog is holding this window's input.
fn blocked(set: *const Set, slot: usize) -> bool {
    var at = 1usize
    while at < MAX {
        if set.live[at] && set.owners[at] == slot && set.kinds[at] == Kind.Dialog { ret true }
        at += 1usize
    }
    ret false
}

// A blocked window goes on painting and resizing; its input is dropped.
fn hold(held: *app.App) -> err {
    let (s, state_error) = app.state_of(held)
    if state_error != ok { ret state_error }
    var drained = 0usize
    while drained < 256usize {
        let (event, any, poll_error) = input.poll_for(&s.events, s.win.id, time.Duration { nanos: 0i64 })
        if poll_error != ok { ret app.Failed }
        if !any { break }
        drained += 1usize
        if event.tag == .Frame && s.echo {
            s.echo = false
            continue
        }
        if event.tag == .Resize || event.tag == .Frame {
            try widget.dispatch(&s.runtime, event)
            s.frame_due = true
        }
    }
    if s.frame_due { try app.present_frame(s) }
    ret ok
}

// Closes the window in `slot`, and first the windows it owns.
fn close(set: *Set, slot: usize) -> err {
    if !is_open(set, slot) { ret ok }
    var at = 1usize
    while at < MAX {
        if at != slot && set.live[at] && set.owners[at] == slot { try close(set, at) }
        at += 1usize
    }
    set.live[slot] = false
    ret app.close(&set.apps[slot])
}

// One step of every open window, waiting at most `timeout` for input to any; false once the main
// window has closed.
fn step(set: *Set, timeout: time.Duration) -> (bool, err) {
    var wait = timeout
    var slot = 0usize
    while slot < MAX {
        if set.live[slot] {
            if blocked(set, slot) {
                let held = hold(&set.apps[slot])
                if held != ok { ret (false, held) }
            } else {
                let (more, step_error) = app.step(&set.apps[slot], wait)
                if step_error != ok { ret (false, step_error) }
                wait = time.Duration { nanos: 0i64 }
                if !more {
                    let closed = close(set, slot)
                    if closed != ok { ret (false, closed) }
                }
            }
        }
        slot += 1usize
    }
    ret (set.live[0usize], ok)
}

fn run(set: *Set) -> err {
    while true {
        let (more, step_error) = step(set, time.millis(16i64))
        if step_error != ok { ret step_error }
        if !more { ret ok }
    }
    ret ok
}
