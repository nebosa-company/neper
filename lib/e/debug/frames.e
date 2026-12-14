// The walk and the names behind e.debug: the frame-pointer chain and the NEPS table (D1586),
// read through e.debug.host, which is where the systems differ.

use e.debug.host

const NAMES: usize = 16384usize

// The same function type as e.debug's relay, held as bits so that zero can be asked about.
type Hook = union { function: fn(u32, []const usize), bits: usize }

var hook: Hook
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

fn number(address: usize, width: usize) -> (usize, bool) {
    var bytes: [8]u8 = zero
    if width > 8usize || !host.read(address, &bytes[0usize], width) { ret (0usize, false) }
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

// The addresses from here outward; e.debug drops the ones that are its own.
fn capture(dst: []usize) -> usize {
    let (site, frame, here) = host.caller()
    if !here { ret 0usize }
    ret walk(site, frame, dst)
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
    if !host.read(base + offset + 4usize, &store[store_used], length) { ret "" }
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
    let base = host.table()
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

fn notice(site: usize, frame: usize, status: u32) {
    // A crash inside the handler is reported by the runtime and not handed back here.
    if hook.bits == 0usize || entered != 0u8 { ret }
    entered = 1u8
    let count = walk(site, frame, crash_frames[..])
    hook.function(status, crash_frames[0usize..count])
}

fn install(handler: fn(u32, []const usize)) -> bool {
    hook.function = handler
    ret host.listen(notice)
}
