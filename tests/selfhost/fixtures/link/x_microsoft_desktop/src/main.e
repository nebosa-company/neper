// `x.microsoft.desktop` against the real desktop: a hidden window's place, its topmost style and
// menu items; a system library's version; the program for a file type; machine registry reads (a
// write needs administrator rights and is accepted either way); a sound; a second copy of this
// program found and asked to close. With `dialog` and a path it also opens that file's
// Properties dialog and waits ten seconds. Every check has its own exit code.
use e.io
use e.mem
use e.os
use e.proc
use e.str
use e.time
use x.microsoft.desktop as desk

@import("user32.dll", "GetWindowLongPtrW")
extern fn window_long(window: usize, index: i32) -> usize

@import("user32.dll", "SendMessageW")
extern fn send_message(window: usize, message: u32, wparam: usize, lparam: isize) -> isize

@import("user32.dll", "GetSystemMenu")
extern fn system_menu(window: usize, revert: i32) -> usize

@import("user32.dll", "GetMenuItemCount")
extern fn menu_items(menu: usize) -> i32

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn hidden_window(a: *mem.Arena, title: str) -> os.Window {
    let (w, open_error) = os.window_open(a, os.WindowOptions { title: title, width: 320u32, height: 200u32, resizable: true, visible: false, mode: .Windowed })
    if open_error != ok { os.exit(2i32) }
    ret w
}

// The second copy: a hidden window, gone when it is asked to close.
fn child(a: *mem.Arena) {
    let w = hidden_window(a, "neper desktop child")
    var rounds = 0usize
    while rounds < 500usize {
        let (event, any, poll_error) = os.window_poll(20000000i64)
        check(poll_error == ok, 90)
        if any && event.kind == .Close { os.exit(0i32) }
        rounds += 1usize
    }
    os.exit(91i32)
}

fn main(a: *mem.Arena, args: []str) -> err {
    if args.len == 2usize && str.eq(args[1usize], "child") { child(a) }
    let w = hidden_window(a, "neper desktop")

    // Place: what is restored is what is read back, and it stays hidden.
    let wanted = desk.Placement { left: 40i32, top: 60i32, right: 540i32, bottom: 420i32, maximized: false }
    check(desk.restore_placement(w, wanted) == ok, 10)
    let (read, read_error) = desk.placement(w)
    check(read_error == ok && read.left == 40i32 && read.top == 60i32 && read.right == 540i32 && read.bottom == 420i32 && !read.maximized, 11)
    var large = wanted
    large.maximized = true
    check(desk.restore_placement(w, large) == ok, 12)
    let (kept, kept_error) = desk.placement(w)
    let (metrics, metrics_error) = os.window_metrics(w)
    check(kept_error == ok && kept.maximized && metrics_error == ok && metrics.visible, 13)
    check(os.window_visible(w, false) == ok, 15)
    var empty: desk.Placement = zero
    check(desk.restore_placement(w, empty) == desk.Failed, 14)

    // On top: WS_EX_TOPMOST (8) of GWL_EXSTYLE (-20).
    check(desk.set_topmost(w, true) == ok && (window_long(w.raw, 0i32 - 20i32) & 8usize) != 0usize, 20)
    check(desk.set_topmost(w, false) == ok && (window_long(w.raw, 0i32 - 20i32) & 8usize) == 0usize, 21)

    // The window menu: two entries more, a choice answered once, the system's own left alone.
    let before = menu_items(system_menu(w.raw, 0i32))
    check(desk.add_menu_separator(a, w) == ok && desk.add_menu_item(a, w, 7u32, "Neper item") == ok, 30)
    check(menu_items(system_menu(w.raw, 0i32)) == before + 2i32, 31)
    check(desk.add_menu_item(a, w, 0u32, "none") == desk.Failed, 32)
    let sent = send_message(w.raw, 274u32, 112usize, 0isize)
    let (chosen, id, has_choice) = desk.menu_poll()
    check(has_choice && id == 7u32 && chosen.raw == w.raw, 33)
    let (again, again_id, again_has) = desk.menu_poll()
    check(!again_has, 34)

    // Files and programs.
    let (version, version_error) = desk.file_version(a, "C:\\Windows\\System32\\kernel32.dll")
    check(version_error == ok && version.major >= 6u16 && version.build > 0u16, 40)
    let (no_version, no_version_error) = desk.file_version(a, "C:\\Windows\\win.ini")
    check(no_version_error == desk.NotFound, 41)
    let (opener, opener_error) = desk.program_for(a, ".txt")
    check(opener_error == ok && opener.len > 4usize, 42)
    let (no_opener, no_opener_error) = desk.program_for(a, ".nepernosuchtype")
    check(no_opener_error == desk.NotFound, 43)
    var nobody: os.Window = zero
    check(desk.show_properties(a, nobody, "C:\\neper\\no\\such\\file") == desk.NotFound, 44)

    // The machine registry.
    let key = "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion"
    let (product, product_error) = desk.machine_text(a, key, "ProductName")
    check(product_error == ok && str.starts_with(product, "Windows"), 50)
    let (major, major_error) = desk.machine_number(a, key, "CurrentMajorVersionNumber")
    check(major_error == ok && major >= 10u32, 51)
    let (absent, absent_error) = desk.machine_text(a, key, "NeperNoSuchValue")
    check(absent_error == desk.NotFound, 52)
    let written = desk.set_machine_number(a, "SOFTWARE\\Neper\\desktop-test", "n", 4000000000u32)
    check(written == ok || written == desk.Denied, 53)
    if written == ok {
        let (n, n_error) = desk.machine_number(a, "SOFTWARE\\Neper\\desktop-test", "n")
        check(n_error == ok && n == 4000000000u32, 54)
        check(desk.set_machine_text(a, "SOFTWARE\\Neper\\desktop-test", "t", "text") == ok, 55)
        let (t, t_error) = desk.machine_text(a, "SOFTWARE\\Neper\\desktop-test", "t")
        check(t_error == ok && str.eq(t, "text"), 56)
        check(desk.delete_machine_value(a, "SOFTWARE\\Neper\\desktop-test", "n") == ok && desk.delete_machine_value(a, "SOFTWARE\\Neper\\desktop-test", "t") == ok, 57)
    }

    check(desk.play(.Default) == ok, 60)
    check(!desk.under_wine(a), 61)

    // The other copy: none, then the one started, which closes when asked.
    var found: [8]os.Window = zero
    let (none_count, none_error) = desk.other_instances(a, found[0..])
    check(none_error == ok && none_count == 0usize, 70)
    let (image, image_error) = os.executable_path(a)
    if image_error != ok { os.exit(71i32) }
    var command: proc.Command = zero
    command.program = image
    command.inherit_env = true
    var child_args: [1]str = zero
    child_args[0usize] = "child"
    command.args = child_args[0..]
    var streams: proc.Streams = zero
    let (started, spawn_error) = proc.spawn(a, command, streams)
    if spawn_error != ok { os.exit(72i32) }
    var running = started
    var count = 0usize
    var rounds = 0usize
    while count == 0usize && rounds < 250usize {
        let (event, any, poll_error) = os.window_poll(20000000i64)
        let (seen, seen_error) = desk.other_instances(a, found[0..])
        check(seen_error == ok, 73)
        count = seen
        rounds += 1usize
    }
    check(count == 1usize && found[0usize].raw != w.raw, 74)
    check(desk.ask_to_close(found[0usize]) == ok, 75)
    let (status, wait_error) = proc.wait(&running)
    check(wait_error == ok && status == 0i32, 76)

    if args.len == 3usize && str.eq(args[1usize], "dialog") {
        check(desk.show_properties(a, nobody, args[2usize]) == ok, 80)
        var waited = 0usize
        while waited < 500usize {
            let (event, any, poll_error) = os.window_poll(20000000i64)
            waited += 1usize
        }
    }
    check(os.window_close(w) == ok, 99)
    try io.print("x microsoft desktop ok\n")
    ret ok
}
