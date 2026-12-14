// e.debug.host on Windows: memory through ReadProcessMemory, so a broken chain faults nothing;
// the `.nepsym` section of the running image (D1586); and the runtime's crash notice (D7913).

use e.mem

@import("kernel32.dll", "ReadProcessMemory")
extern fn raw_read(process: usize, address: usize, buffer: *u8, size: usize, got: *usize) -> i32

@import("kernel32.dll", "GetModuleHandleW")
extern fn raw_module_handle(name: usize) -> usize

@import("kernel32.dll", "RtlCaptureContext")
extern fn raw_capture(context: *u8)

// The record of the runtime's notice: an EXCEPTION_RECORD whose parameters are the site, its
// frame and the status.
type CrashRecord = struct { code: u32, flags: u32, chained: usize, address: usize, count: u32, pad: u32, site: usize, frame: usize, status: usize }
type CrashPointers = struct { record: *CrashRecord, context: usize }

@import("kernel32.dll", "AddVectoredExceptionHandler")
extern fn raw_add_vectored(first: u32, handler: fn(*CrashPointers) -> i32) -> usize

const NOTICE: u32 = 3758116419u32

// The relay's function type, held as bits so that zero can be asked about.
type Notify = union { function: fn(usize, usize, u32), bits: usize }

var notify: Notify
var listening: u8

fn read(address: usize, buffer: *u8, size: usize) -> bool {
    var got = 0usize
    // -1 is the process's own handle.
    let done = raw_read(18446744073709551615usize, address, buffer, size, &got)
    ret done != 0i32 && got == size
}

// The `.nepsym` section of the image this program is, or zero.
fn table() -> usize {
    let image = raw_module_handle(0usize)
    var bytes: [4]u8 = zero
    if !read(image + 60usize, &bytes[0usize], 4usize) { ret 0usize }
    let header = usize(bytes[0usize]) + usize(bytes[1usize]) * 256usize
    if !read(image + header + 6usize, &bytes[0usize], 2usize) { ret 0usize }
    let sections = usize(bytes[0usize]) + usize(bytes[1usize]) * 256usize
    if !read(image + header + 20usize, &bytes[0usize], 2usize) { ret 0usize }
    let optional = usize(bytes[0usize]) + usize(bytes[1usize]) * 256usize
    var at = 0usize
    while at < sections {
        let entry = image + header + 24usize + optional + at * 40usize
        var name: [8]u8 = zero
        if !read(entry, &name[0usize], 8usize) || !read(entry + 12usize, &bytes[0usize], 4usize) { ret 0usize }
        if name[0usize] == 46u8 && name[1usize] == 110u8 && name[2usize] == 101u8 && name[3usize] == 112u8 && name[4usize] == 115u8 && name[5usize] == 121u8 && name[6usize] == 109u8 && name[7usize] == 0u8 {
            ret image + usize(bytes[0usize]) + usize(bytes[1usize]) * 256usize + usize(bytes[2usize]) * 65536usize + usize(bytes[3usize]) * 16777216usize
        }
        at += 1usize
    }
    ret 0usize
}

fn word(at: usize) -> (usize, bool) {
    var bytes: [8]u8 = zero
    if !read(at, &bytes[0usize], 8usize) { ret (0usize, false) }
    var value = 0usize
    var left = 8usize
    while left > 0usize {
        left = left - 1usize
        value = value * 256usize + usize(bytes[left])
    }
    ret (value, true)
}

// The caller's frame, and the return address into the caller.
fn caller() -> (usize, usize, bool) {
    // CONTEXT is 1232 bytes on a 16-byte boundary; Rbp is at 160 and Rip at 248.
    var storage: [1248]u8 = zero
    let base = mem.address_of(&storage[0usize])
    let skew = (16usize - base % 16usize) % 16usize
    raw_capture(&storage[skew])
    let (own, own_ok) = word(base + skew + 160usize)
    if !own_ok { ret (0usize, 0usize, false) }
    // The caller's frame and the site in it: this one is gone once it returns.
    let (site, site_ok) = word(own + 8usize)
    let (frame, frame_ok) = word(own)
    ret (site, frame, frame_ok && site_ok)
}

@cc(c)
fn notice(pointers: *CrashPointers) -> i32 {
    if pointers.record.code != NOTICE || pointers.record.count != 3u32 || notify.bits == 0usize { ret 0i32 }
    notify.function(pointers.record.site, pointers.record.frame, u32(pointers.record.status))
    // The runtime's own handler resumes the notice.
    ret 0i32
}

fn listen(handler: fn(usize, usize, u32)) -> bool {
    notify.function = handler
    if listening == 0u8 {
        if raw_add_vectored(1u32, notice) == 0usize { ret false }
        listening = 1u8
    }
    ret true
}
