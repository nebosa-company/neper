// `x.microsoft.desktop`: what a Windows desktop program asks of the system and no portable module
// offers -- its window's place, staying on top and its window-menu items; a program's version, the
// file properties dialog and the program a file type opens with; machine-wide registry values,
// system sounds, the other running copies of itself, and whether it runs under Wine. A window is
// an `os.Window`; `e.ui.window.host_window` gives a UI window's. Windows only.

use e.mem
use e.os
use e.os.shell

error NotFound
error Denied
error Failed

// ------------------------------------------------------------------ the window

// Where a window stands when it is neither maximised nor minimised, in the desktop's workspace
// coordinates, and whether it was maximised: the five numbers to keep between runs.
type Placement = struct { left: i32, top: i32, right: i32, bottom: i32, maximized: bool }
type PlacementData = struct { length: u32, flags: u32, show: u32, min_x: i32, min_y: i32, max_x: i32, max_y: i32, left: i32, top: i32, right: i32, bottom: i32 }

@import("user32.dll", "GetWindowPlacement")
extern fn raw_get_placement(window: usize, data: *PlacementData) -> i32

@import("user32.dll", "SetWindowPlacement")
extern fn raw_set_placement(window: usize, data: *const PlacementData) -> i32

@import("user32.dll", "SetWindowPos")
extern fn raw_position(window: usize, after: usize, x: i32, y: i32, width: i32, height: i32, flags: u32) -> i32

fn placement(w: os.Window) -> (Placement, err) {
    var none: Placement = zero
    var data: PlacementData = zero
    data.length = 44u32
    if raw_get_placement(w.raw, &data) == 0i32 { ret (none, Failed) }
    // SW_SHOWMAXIMIZED (3); a minimised window that was maximised says so in WPF_RESTORETOMAXIMIZED (2).
    ret (Placement { left: data.left, top: data.top, right: data.right, bottom: data.bottom, maximized: data.show == 3u32 || (data.show == 2u32 && (data.flags & 2u32) != 0u32) }, ok)
}

// Puts the window back; the system brings a place that is off every monitor back onto one. A
// hidden window stays hidden unless the place is maximised, which only a shown window can be.
fn restore_placement(w: os.Window, place: Placement) -> err {
    if place.right <= place.left || place.bottom <= place.top { ret Failed }
    let (current, current_error) = os.window_metrics(w)
    if current_error != ok { ret current_error }
    var data: PlacementData = zero
    data.length = 44u32
    data.left = place.left
    data.top = place.top
    data.right = place.right
    data.bottom = place.bottom
    // SW_HIDE (0), SW_SHOWNORMAL (1), SW_SHOWMAXIMIZED (3).
    if current.visible { data.show = 1u32 }
    if place.maximized { data.show = 3u32 }
    if raw_set_placement(w.raw, &data) == 0i32 { ret Failed }
    ret ok
}

// Keeps the window above the others that are not on top, or stops.
fn set_topmost(w: os.Window, on: bool) -> err {
    // HWND_TOPMOST (-1), HWND_NOTOPMOST (-2); SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE.
    var after = 18446744073709551615usize
    if !on { after = 18446744073709551614usize }
    if raw_position(w.raw, after, 0i32, 0i32, 0i32, 0i32, 19u32) == 0i32 { ret Failed }
    ret ok
}

// ------------------------------------------------------------------ window menu

@import("user32.dll", "GetSystemMenu")
extern fn raw_system_menu(window: usize, revert: i32) -> usize

@import("user32.dll", "AppendMenuW")
extern fn raw_append_menu(menu: usize, flags: u32, id: usize, text: *const u16) -> i32

@import("user32.dll", "SetWindowLongPtrW")
extern fn raw_replace_procedure(window: usize, index: i32, value: usize) -> usize

@import("user32.dll", "CallWindowProcW")
extern fn raw_call_procedure(procedure: usize, window: usize, message: u32, wparam: usize, lparam: isize) -> isize

type ProcedureBits = union { function: fn(usize, u32, usize, isize) -> isize, bits: usize }

var menu_windows: [16]usize = zero
var menu_procedures: [16]usize = zero
var choice_windows: [16]usize = zero
var choice_ids: [16]u32 = zero
var choice_count: usize = 0usize

fn menu_slot(window: usize) -> usize {
    var at = 0usize
    while at < 16usize && menu_windows[at] != window { at += 1usize }
    ret at
}

// In front of the window's own procedure: takes the added items' choices.
fn menu_procedure(window: usize, message: u32, wparam: usize, lparam: isize) -> isize {
    let slot = menu_slot(window)
    if slot >= 16usize { ret 0isize }
    let next = menu_procedures[slot]
    // WM_SYSCOMMAND; the system's own commands are 0xF000 and up, and its low four bits are its own.
    if message == 274u32 && (wparam & 65535usize) < 61440usize {
        if choice_count < 16usize {
            choice_windows[choice_count] = window
            choice_ids[choice_count] = u32((wparam & 65520usize) >> 4usize)
            choice_count += 1usize
        }
        ret 0isize
    }
    // WM_NCDESTROY: the last message a window gets.
    if message == 130u32 { menu_windows[slot] = 0usize }
    ret raw_call_procedure(next, window, message, wparam, lparam)
}

fn append(a: *mem.Arena, w: os.Window, flags: u32, id: usize, label: str) -> err {
    let menu = raw_system_menu(w.raw, 0i32)
    if menu == 0usize { ret NotFound }
    let mark = mem.mark(a)
    let (text, text_error) = shell.widen(a, label)
    if text_error != ok { ret text_error }
    let added = raw_append_menu(menu, flags, id, &text[0usize])
    mem.reset(a, mark)
    if added == 0i32 { ret Failed }
    ret ok
}

// Adds an item to the menu behind the window's icon. `id` is 1 to 3839; `menu_poll` answers it.
fn add_menu_item(a: *mem.Arena, w: os.Window, id: u32, label: str) -> err {
    if id == 0u32 || id > 3839u32 { ret Failed }
    if menu_slot(w.raw) >= 16usize {
        let free = menu_slot(0usize)
        if free >= 16usize { ret Failed }
        var pun: ProcedureBits = zero
        pun.function = menu_procedure
        menu_windows[free] = w.raw
        // GWLP_WNDPROC (-4).
        menu_procedures[free] = raw_replace_procedure(w.raw, 0i32 - 4i32, pun.bits)
        if menu_procedures[free] == 0usize {
            menu_windows[free] = 0usize
            ret Failed
        }
    }
    ret append(a, w, 0u32, usize(id) * 16usize, label)
}

fn add_menu_separator(a: *mem.Arena, w: os.Window) -> err {
    // MF_SEPARATOR.
    ret append(a, w, 2048u32, 0usize, "")
}

// The oldest item chosen and not yet answered; the choices arrive as the window's events are polled.
fn menu_poll() -> (os.Window, u32, bool) {
    var none: os.Window = zero
    if choice_count == 0usize { ret (none, 0u32, false) }
    let window = os.Window { raw: choice_windows[0usize] }
    let id = choice_ids[0usize]
    var at = 1usize
    while at < choice_count {
        choice_windows[at - 1usize] = choice_windows[at]
        choice_ids[at - 1usize] = choice_ids[at]
        at += 1usize
    }
    choice_count -= 1usize
    ret (window, id, true)
}

// ------------------------------------------------------------------ files and programs

type Version = struct { major: u16, minor: u16, build: u16, revision: u16 }
type FixedInfo = struct { signature: u32, struct_version: u32, high: u32, low: u32 }
type FixedPun = union { bits: usize, pointer: *const FixedInfo }

@import("version.dll", "GetFileVersionInfoSizeW")
extern fn raw_version_size(path: *const u16, handle: *u32) -> u32

@import("version.dll", "GetFileVersionInfoW")
extern fn raw_version_info(path: *const u16, handle: u32, size: u32, data: *u8) -> i32

@import("version.dll", "VerQueryValueW")
extern fn raw_version_value(block: *const u8, path: *const u16, value: *usize, length: *u32) -> i32

// The file version a program or library carries in its resources; `NotFound` when it has none.
fn file_version(a: *mem.Arena, path: str) -> (Version, err) {
    var none: Version = zero
    let (wide, wide_error) = shell.widen(a, path)
    if wide_error != ok { ret (none, wide_error) }
    var handle: u32 = 0u32
    let size = raw_version_size(&wide[0usize], &handle)
    if size == 0u32 { ret (none, NotFound) }
    let (data, data_error) = mem.alloc[u8](a, usize(size))
    if data_error != ok { ret (none, data_error) }
    if raw_version_info(&wide[0usize], 0u32, size, &data[0usize]) == 0i32 { ret (none, NotFound) }
    let (root, root_error) = shell.widen(a, "\\")
    if root_error != ok { ret (none, root_error) }
    var pun: FixedPun = zero
    var address = 0usize
    var length: u32 = 0u32
    if raw_version_value(&data[0usize], &root[0usize], &address, &length) == 0i32 || length < 16u32 { ret (none, NotFound) }
    pun.bits = address
    let high = pun.pointer.high
    let low = pun.pointer.low
    ret (Version { major: u16(high >> 16u32), minor: u16(high & 65535u32), build: u16(low >> 16u32), revision: u16(low & 65535u32) }, ok)
}

@import("shell32.dll", "SHObjectProperties")
extern fn raw_properties(window: usize, kind: u32, name: *const u16, page: usize) -> i32

// Opens the system's Properties dialog for a file or folder, over `owner` (zero for none). The
// dialog lives while the program does and its events are polled.
fn show_properties(a: *mem.Arena, owner: os.Window, path: str) -> err {
    let (wide, wide_error) = shell.widen(a, path)
    if wide_error != ok { ret wide_error }
    // SHOP_FILEPATH (2).
    if raw_properties(owner.raw, 2u32, &wide[0usize], 0usize) == 0i32 { ret NotFound }
    ret ok
}

@import("shlwapi.dll", "AssocQueryStringW")
extern fn raw_association(flags: u32, what: u32, association: *const u16, extra: usize, out: *u16, size: *u32) -> i32

fn narrow(a: *mem.Arena, units: []const u16) -> (str, err) {
    if units.len == 0usize { ret ("", ok) }
    let (text, text_error) = mem.alloc[u8](a, units.len * 3usize)
    if text_error != ok { ret ("", text_error) }
    let written = shell.raw_narrow(shell.CP_UTF8, 0u32, &units[0usize], i32(units.len), &text[0usize], i32(text.len), 0usize, 0usize)
    if written <= 0i32 { ret ("", Failed) }
    ret (text[0usize..usize(written)], ok)
}

// The program that opens files of `extension` (".txt"), as the user has it set; `NotFound` when
// the type has none.
fn program_for(a: *mem.Arena, extension: str) -> (str, err) {
    let (wide, wide_error) = shell.widen(a, extension)
    if wide_error != ok { ret ("", wide_error) }
    let (out, out_error) = mem.alloc[u16](a, 4096usize)
    if out_error != ok { ret ("", out_error) }
    var size = 4096u32
    // ASSOCF_INIT_IGNOREUNKNOWN (0x400), so an unknown type is not answered with the "open with"
    // picker; ASSOCSTR_EXECUTABLE (2).
    if raw_association(1024u32, 2u32, &wide[0usize], 0usize, &out[0usize], &size) != 0i32 || size < 2u32 { ret ("", NotFound) }
    let (found, found_error) = narrow(a, out[0usize..usize(size) - 1usize])
    ret (found, found_error)
}

// ------------------------------------------------------------------ machine-wide registry

// HKEY_LOCAL_MACHINE, its sign-extended predefined handle.
const MACHINE: usize = 18446744071562067970usize

@import("advapi32.dll", "RegGetValueW")
extern fn raw_get_value(root: usize, subkey: *const u16, name: *const u16, flags: u32, kind: usize, data: *u8, size: *u32) -> i32

fn registry_error(code: i32) -> err {
    if code == 0i32 { ret ok }
    if code == 2i32 { ret NotFound }
    if code == 5i32 { ret Denied }
    ret Failed
}

fn read_machine(a: *mem.Arena, subkey: str, name: str, flags: u32, data: []u8) -> (usize, err) {
    let (key, key_error) = shell.widen(a, subkey)
    if key_error != ok { ret (0usize, key_error) }
    let (value, value_error) = shell.widen(a, name)
    if value_error != ok { ret (0usize, value_error) }
    var size = u32(data.len)
    // RRF_SUBKEY_WOW6464KEY: the one 64-bit view.
    let code = raw_get_value(MACHINE, &key[0usize], &value[0usize], flags | 65536u32, 0usize, &data[0usize], &size)
    if code != 0i32 { ret (0usize, registry_error(code)) }
    ret (usize(size), ok)
}

// A string value under HKEY_LOCAL_MACHINE, of at most 8 KiB.
fn machine_text(a: *mem.Arena, subkey: str, name: str) -> (str, err) {
    let (units, units_error) = mem.alloc[u16](a, 4096usize)
    if units_error != ok { ret ("", units_error) }
    var bytes: [8192]u8 = zero
    // RRF_RT_REG_SZ.
    let (size, read_error) = read_machine(a, subkey, name, 2u32, bytes[0..])
    if read_error != ok { ret ("", read_error) }
    var count = 0usize
    while count * 2usize + 1usize < size {
        let unit = u16(bytes[count * 2usize]) | (u16(bytes[count * 2usize + 1usize]) << 8u16)
        if unit == 0u16 { break }
        units[count] = unit
        count += 1usize
    }
    let (text, text_error) = narrow(a, units[0usize..count])
    ret (text, text_error)
}

// A 32-bit number under HKEY_LOCAL_MACHINE.
fn machine_number(a: *mem.Arena, subkey: str, name: str) -> (u32, err) {
    var bytes: [4]u8 = zero
    // RRF_RT_REG_DWORD.
    let (size, read_error) = read_machine(a, subkey, name, 16u32, bytes[0..])
    if read_error != ok { ret (0u32, read_error) }
    ret (u32(bytes[0usize]) | (u32(bytes[1usize]) << 8u32) | (u32(bytes[2usize]) << 16u32) | (u32(bytes[3usize]) << 24u32), ok)
}

fn write_machine(a: *mem.Arena, subkey: str, name: str, kind: u32, data: []const u8) -> err {
    let (path, path_error) = shell.widen(a, subkey)
    if path_error != ok { ret path_error }
    let (value, value_error) = shell.widen(a, name)
    if value_error != ok { ret value_error }
    var key: shell.KeyHandle = zero
    // KEY_SET_VALUE | KEY_WOW64_64KEY.
    let opened = shell.raw_reg_create(MACHINE, &path[0usize], 0u32, 0usize, 0u32, 258u32, 0usize, &key, 0usize)
    if opened != 0i32 { ret registry_error(opened) }
    let written = shell.raw_reg_set_value(key.value, mem.address_of(&value[0usize]), 0u32, kind, &data[0usize], u32(data.len))
    let closed = shell.raw_reg_close(key.value)
    ret registry_error(written)
}

// Writes need administrator rights and answer `Denied` without them; the key is made on the way.
fn set_machine_text(a: *mem.Arena, subkey: str, name: str, text: str) -> err {
    let (units, units_error) = shell.widen(a, text)
    if units_error != ok { ret units_error }
    let (bytes, bytes_error) = mem.alloc[u8](a, units.len * 2usize)
    if bytes_error != ok { ret bytes_error }
    var count = 0usize
    while count < units.len {
        bytes[count * 2usize] = u8(units[count] & 255u16)
        bytes[count * 2usize + 1usize] = u8(units[count] >> 8u16)
        count += 1usize
        if units[count - 1usize] == 0u16 { break }
    }
    // REG_SZ.
    ret write_machine(a, subkey, name, 1u32, bytes[0usize..count * 2usize])
}

fn set_machine_number(a: *mem.Arena, subkey: str, name: str, number: u32) -> err {
    var bytes: [4]u8 = zero
    bytes[0usize] = u8(number & 255u32)
    bytes[1usize] = u8((number >> 8u32) & 255u32)
    bytes[2usize] = u8((number >> 16u32) & 255u32)
    bytes[3usize] = u8(number >> 24u32)
    // REG_DWORD.
    ret write_machine(a, subkey, name, 4u32, bytes[0..])
}

fn delete_machine_value(a: *mem.Arena, subkey: str, name: str) -> err {
    let (path, path_error) = shell.widen(a, subkey)
    if path_error != ok { ret path_error }
    let (value, value_error) = shell.widen(a, name)
    if value_error != ok { ret value_error }
    var key: shell.KeyHandle = zero
    let opened = shell.raw_reg_open(MACHINE, &path[0usize], 0u32, 258u32, &key)
    if opened != 0i32 { ret registry_error(opened) }
    let removed = shell.raw_reg_delete_value(key.value, &value[0usize])
    let closed = shell.raw_reg_close(key.value)
    ret registry_error(removed)
}

// ------------------------------------------------------------------ sounds

type Sound = enum u8 { Default, Information, Question, Warning, Error }

@import("user32.dll", "MessageBeep")
extern fn raw_beep(kind: u32) -> i32

// The sound the user has set for that kind of message.
fn play(sound: Sound) -> err {
    var kind = 0u32
    if sound == .Information { kind = 64u32 }
    if sound == .Question { kind = 32u32 }
    if sound == .Warning { kind = 48u32 }
    if sound == .Error { kind = 16u32 }
    if raw_beep(kind) == 0i32 { ret Failed }
    ret ok
}

// ------------------------------------------------------------------ other instances

@import("user32.dll", "FindWindowExW")
extern fn raw_next_window(parent: usize, after: usize, class_name: *const u16, title: usize) -> usize

@import("user32.dll", "GetWindowThreadProcessId")
extern fn raw_window_process(window: usize, process: *u32) -> u32

@import("user32.dll", "PostMessageW")
extern fn raw_post(window: usize, message: u32, wparam: usize, lparam: isize) -> i32

@import("kernel32.dll", "GetCurrentProcessId")
extern fn raw_own_process() -> u32

@import("kernel32.dll", "OpenProcess")
extern fn raw_open_process(access: u32, inherit: i32, process: u32) -> usize

@import("kernel32.dll", "QueryFullProcessImageNameW")
extern fn raw_process_image(process: usize, flags: u32, name: *u16, size: *u32) -> i32

@import("kernel32.dll", "CloseHandle")
extern fn raw_close_handle(handle: usize) -> i32

// The image path of `process` into `out`; its length, zero when it cannot be asked.
fn image_of(process: u32, out: []u16) -> usize {
    // PROCESS_QUERY_LIMITED_INFORMATION.
    let handle = raw_open_process(4096u32, 0i32, process)
    if handle == 0usize { ret 0usize }
    var size = u32(out.len)
    let asked = raw_process_image(handle, 0u32, &out[0usize], &size)
    let closed = raw_close_handle(handle)
    if asked == 0i32 { ret 0usize }
    ret usize(size)
}

// The windows of other running copies of this program, hidden ones included, into `into`; how many.
fn other_instances(a: *mem.Arena, into: []os.Window) -> (usize, err) {
    let (class_name, class_error) = shell.widen(a, "neper.window")
    if class_error != ok { ret (0usize, class_error) }
    let (own, own_error) = mem.alloc[u16](a, 32768usize)
    if own_error != ok { ret (0usize, own_error) }
    let (other, other_error) = mem.alloc[u16](a, 32768usize)
    if other_error != ok { ret (0usize, other_error) }
    let self_id = raw_own_process()
    let own_length = image_of(self_id, own)
    if own_length == 0usize { ret (0usize, Failed) }
    var count = 0usize
    var window = raw_next_window(0usize, 0usize, &class_name[0usize], 0usize)
    while window != 0usize && count < into.len {
        var process: u32 = 0u32
        let thread = raw_window_process(window, &process)
        if process != self_id && image_of(process, other) == own_length {
            var at = 0usize
            while at < own_length && own[at] == other[at] { at += 1usize }
            if at == own_length {
                into[count] = os.Window { raw: window }
                count += 1usize
            }
        }
        window = raw_next_window(0usize, window, &class_name[0usize], 0usize)
    }
    ret (count, ok)
}

// Asks a window to close, as its close button does; its program decides what to do.
fn ask_to_close(w: os.Window) -> err {
    // WM_CLOSE.
    if raw_post(w.raw, 16u32, 0usize, 0isize) == 0i32 { ret Failed }
    ret ok
}

// ------------------------------------------------------------------ Wine

@import("kernel32.dll", "GetModuleHandleW")
extern fn raw_loaded_module(name: *const u16) -> usize

@import("kernel32.dll", "GetProcAddress")
extern fn raw_symbol(module: usize, name: *const u8) -> usize

// Whether the program runs under Wine, which names itself by an export Windows does not have.
fn under_wine(a: *mem.Arena) -> bool {
    let (library, library_error) = shell.widen(a, "ntdll.dll")
    if library_error != ok { ret false }
    let name = "wine_get_version\0"
    ret raw_symbol(raw_loaded_module(&library[0usize]), &name[0usize]) != 0usize
}
