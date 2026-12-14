// What os.window_set_owner leaves on the NSWindows: a dialog is its owner's child window and cannot be minimised or
// zoomed, a tool window floats at its own level, and closing a dialog unties it. Exits with the number of the check
// that failed. Run by the macos-probe workflow.
use e.mem
use e.os

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn open(a: *mem.Arena, title: str) -> os.Window {
    let (window, open_error) = os.window_open(a, os.WindowOptions { title: title, width: 240u32, height: 160u32, resizable: true, visible: true, mode: .Windowed })
    check(open_error == ok, 2)
    ret window
}

fn native(window: os.Window) -> usize {
    ret os.cocoa_windows[os.cocoa_slot(window)]
}

fn main(a: *mem.Arena) -> err {
    let owner = open(a, "owner")
    let dialog = open(a, "dialog")
    let tool = open(a, "tool")
    check(os.window_set_owner(dialog, owner, true, false) == ok, 3)
    check(os.window_set_owner(tool, owner, false, true) == ok, 4)
    check(os.window_set_owner(dialog, dialog, true, false) != ok, 5)

    let parent = os.cocoa_sel("parentWindow\x00")
    let children = os.cocoa_sel("childWindows\x00")
    let count = os.cocoa_sel("count\x00")
    check(os.msg0(native(dialog), parent) == native(owner), 10)
    check(os.msg0(os.msg0(native(owner), children), count) == 1usize, 11)
    check(os.msg0(native(dialog), os.cocoa_sel("styleMask\x00")) & 4usize == 0usize, 12)
    let zoom = os.msg1(native(dialog), os.cocoa_sel("standardWindowButton:\x00"), 2usize)
    check(zoom != 0usize && os.msg0(zoom, os.cocoa_sel("isEnabled\x00")) & 255usize == 0usize, 13)
    check(os.msg0(native(owner), os.cocoa_sel("styleMask\x00")) & 4usize == 4usize, 14)

    check(os.msg0(native(tool), parent) == 0usize, 20)
    check(os.msg0(native(tool), os.cocoa_sel("level\x00")) == 3usize, 21)
    check(os.msg0(native(tool), os.cocoa_sel("hidesOnDeactivate\x00")) & 255usize == 1usize, 22)

    check(os.window_close(dialog) == ok, 30)
    check(os.msg0(os.msg0(native(owner), children), count) == 0usize, 31)
    check(os.window_close(tool) == ok && os.window_close(owner) == ok, 32)

    let said = "window ownership ok\n"
    let (written, write_error) = os.write(os.stdout(), said[..])
    ret ok
}
