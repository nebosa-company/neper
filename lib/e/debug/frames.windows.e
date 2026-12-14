// What e.debug reads on Windows: the frame-pointer chain, the `.nepsym` table of the running
// image (D1586) and the runtime's crash notice. Every read goes through ReadProcessMemory, so a
// broken chain in a crashing program ends a walk and faults nothing.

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
const LIMIT: usize = 32usize
const NAMES: usize = 16384usize

// The same function type as e.debug's relay, held as bits so that zero can be asked about.
type Hook = union { function: fn(u32, []const usize), bits: usize }

var hook: Hook
var listening: u8
var entered: u8
var crash_frames: [32]usize

// Names and paths copied out of the table, kept for the life of the program: each is stored
// once, under the table offset it came from. A full store answers "" for what is new.
var store: [16384]u8
var store_used: usize
var known_at: [512]u32
var known_start: [512]u32
var known_length: [512]u32
var known_count: usize

fn read(address: usize, buffer: *u8, size: usize) -> bool {
    var got = 0usize
    // -1 is the process's own handle.
    let done = raw_read(18446744073709551615usize, address, buffer, size, &got)
    ret done != 0i32 && got == size
}

fn number(address: usize, width: usize) -> (usize, bool) {
    var bytes: [8]u8 = zero
    if width > 8usize || !read(address, &bytes[0usize], width) { ret (0usize, false) }
    var value = 0usize
    var at = width
    while at > 0usize {
        at = at - 1usize
        value = value * 256usize + usize(bytes[at])
    }
    ret (value, true)
}

// The return addresses from `(site, frame)` outward.
fn walk(site: usize, frame: usize, dst: []usize) -> usize {
    var count = 0usize
    var at = site
    var base = frame
    while count < dst.len && at != 0usize {
        dst[count] = at
        count += 1usize
        if base == 0usize { ret count }
        let (next, next_ok) = number(base + 8usize, 8usize)
        let (parent, parent_ok) = number(base, 8usize)
        if !next_ok || !parent_ok { ret count }
        at = next
        // A chain goes up the stack; one that does not is not a chain.
        if parent <= base { base = 0usize } else { base = parent }
    }
    ret count
}

// The callers of whoever called this: the first address is in this function's caller.
fn capture(dst: []usize) -> usize {
    // CONTEXT is 1232 bytes on a 16-byte boundary; Rbp is at 160 and Rip at 248.
    var storage: [1248]u8 = zero
    let base = mem.address_of(&storage[0usize])
    let skew = (16usize - base % 16usize) % 16usize
    raw_capture(&storage[skew])
    let (frame, frame_ok) = number(base + skew + 160usize, 8usize)
    let (site, site_ok) = number(base + skew + 248usize, 8usize)
    if !frame_ok || !site_ok { ret 0usize }
    // This function's own entry is left out.
    var raw: [33]usize = zero
    let found = walk(site, frame, raw[..])
    var count = 0usize
    while count + 1usize < found && count < dst.len {
        dst[count] = raw[count + 1usize]
        count += 1usize
    }
    ret count
}

// The `.nepsym` section of the image this program is, or zero.
fn table() -> usize {
    let image = raw_module_handle(0usize)
    let (header, header_ok) = number(image + 60usize, 4usize)
    if !header_ok { ret 0usize }
    let (sections, sections_ok) = number(image + header + 6usize, 2usize)
    let (optional, optional_ok) = number(image + header + 20usize, 2usize)
    if !sections_ok || !optional_ok { ret 0usize }
    var at = 0usize
    while at < sections {
        let entry = image + header + 24usize + optional + at * 40usize
        // ".nepsym\0" read as a number.
        let (name, name_ok) = number(entry, 8usize)
        let (address, address_ok) = number(entry + 12usize, 4usize)
        if name_ok && address_ok && name == 30814309175356974usize { ret image + address }
        at += 1usize
    }
    ret 0usize
}

// The string at `offset` of the table: a u32 length and its bytes.
fn name_at(base: usize, offset: usize) -> str {
    var at = 0usize
    while at < known_count {
        if usize(known_at[at]) == offset { ret store[usize(known_start[at])..usize(known_start[at]) + usize(known_length[at])] }
        at += 1usize
    }
    let (length, length_ok) = number(base + offset, 4usize)
    if !length_ok || length == 0usize || known_count == 512usize || length > NAMES - store_used { ret "" }
    if !read(base + offset + 4usize, &store[store_used], length) { ret "" }
    let start = store_used
    store_used += length
    known_at[known_count] = u32(offset)
    known_start[known_count] = u32(start)
    known_length[known_count] = u32(length)
    known_count += 1usize
    ret store[start..start + length]
}

// The value at `at` and where the next one starts.
fn uleb(at: usize) -> (usize, usize) {
    var value = 0usize
    var shift = 1usize
    var cursor = at
    var more = true
    while more {
        let (byte, byte_ok) = number(cursor, 1usize)
        if !byte_ok { ret (value, cursor) }
        cursor += 1usize
        value += (byte % 128usize) * shift
        shift = shift * 128usize
        more = byte >= 128usize && shift < 72057594037927936usize
    }
    ret (value, cursor)
}

// The function whose code holds `address`, its file and the line of the last row at or below
// it; empty names and line zero when nothing does.
fn resolve(address: usize) -> (str, str, u32) {
    let base = table()
    if base == 0usize { ret ("", "", 0u32) }
    let (total, total_ok) = number(base + 8usize, 4usize)
    if !total_ok { ret ("", "", 0u32) }
    var low = 0usize
    var high = total
    while low < high {
        let middle = (low + high) / 2usize
        let entry = base + 12usize + middle * 32usize
        let (start, start_ok) = number(entry, 8usize)
        let (end, end_ok) = number(entry + 8usize, 8usize)
        if !start_ok || !end_ok { ret ("", "", 0u32) }
        if address < start {
            high = middle
        } else {
            if address >= end {
                low = middle + 1usize
            } else {
                let (name, name_ok) = number(entry + 16usize, 4usize)
                let (file, file_ok) = number(entry + 20usize, 4usize)
                let (program, program_ok) = number(entry + 24usize, 4usize)
                if !name_ok || !file_ok || !program_ok { ret ("", "", 0u32) }
                let (rows, rows_ok) = number(base + program, 4usize)
                if !rows_ok { ret (name_at(base, name), "", 0u32) }
                var cursor = base + program + 4usize
                var offset = 0usize
                var line = 0usize
                var path = file
                var found_line = 0usize
                var found_path = 0usize
                var row = 0usize
                while row < rows {
                    let (step, after_step) = uleb(cursor)
                    offset += step
                    let (coded, after_coded) = uleb(after_step)
                    cursor = after_coded
                    // The zigzag line delta times two, plus one for a change of file.
                    let zigzag = coded / 2usize
                    if zigzag % 2usize == 0usize { line += zigzag / 2usize } else { line = line - (zigzag + 1usize) / 2usize }
                    if coded % 2usize == 1usize {
                        let (named, after_named) = uleb(cursor)
                        path = named
                        cursor = after_named
                    }
                    if offset > address - start {
                        row = rows
                    } else {
                        found_line = line
                        found_path = path
                        row += 1usize
                    }
                }
                if found_line == 0usize { ret (name_at(base, name), "", 0u32) }
                ret (name_at(base, name), name_at(base, found_path), u32(found_line))
            }
        }
    }
    ret ("", "", 0u32)
}

@cc(c)
fn notice(pointers: *CrashPointers) -> i32 {
    if pointers.record.code != NOTICE || pointers.record.count != 3u32 || hook.bits == 0usize || entered != 0u8 { ret 0i32 }
    // A crash inside the handler is reported by the runtime and not handed back here.
    entered = 1u8
    let count = walk(pointers.record.site, pointers.record.frame, crash_frames[..])
    hook.function(u32(pointers.record.status), crash_frames[0usize..count])
    // The runtime's own handler resumes the notice.
    ret 0i32
}

fn install(handler: fn(u32, []const usize)) -> bool {
    hook.function = handler
    if listening == 0u8 {
        if raw_add_vectored(1u32, notice) == 0usize { ret false }
        listening = 1u8
    }
    ret true
}
