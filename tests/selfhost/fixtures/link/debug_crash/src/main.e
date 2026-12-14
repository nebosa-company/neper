// (L584) Stack traces from e.debug. With no argument: `backtrace` names the callers, with file
// and line. With `trap` or `fault`: the handler `on_crash` installed prints the frames of a
// bounds trap or an access violation, and the process still ends as it would have.

use e.debug
use e.io
use e.mem
use e.os

type Cell = struct { value: u32 }

// memmove of nothing answers its destination: a pointer to an address no page is at.
@import("msvcrt", "memmove")
extern fn pointer_to(destination: usize, source: usize, count: usize) -> *Cell

fn same(left: str, right: str) -> bool {
    if left.len != right.len { ret false }
    var at = 0usize
    while at < left.len {
        if left[at] != right[at] { ret false }
        at += 1usize
    }
    ret true
}

fn has_arg(a: *mem.Arena, name: str) -> bool {
    let (arguments, arguments_error) = os.args(a)
    if arguments_error != ok { ret false }
    var at = 0usize
    while at < arguments.len {
        if same(arguments[at], name) { ret true }
        at += 1usize
    }
    ret false
}

fn ends_with(text: str, tail: str) -> bool {
    if tail.len > text.len { ret false }
    ret same(text[text.len - tail.len..text.len], tail)
}

fn inner() -> i32 {
    var frames: [16]debug.Frame = zero
    let found = debug.backtrace(frames[..])
    if found.len < 3usize { ret 1i32 }
    if !same(found[0usize].function, "main.inner") { ret 2i32 }
    if !same(found[1usize].function, "main.outer") { ret 3i32 }
    if !same(found[2usize].function, "main.main") { ret 4i32 }
    if !ends_with(found[0usize].file, "main.e") || found[0usize].line == 0u32 || found[1usize].line == 0u32 { ret 5i32 }
    let again = debug.symbolize(found[1usize].address - 1usize)
    if !same(again.function, "main.outer") || again.line != found[1usize].line { ret 6i32 }
    let nowhere = debug.symbolize(16usize)
    if nowhere.function.len != 0usize || nowhere.line != 0u32 { ret 7i32 }
    ret 0i32
}

fn outer() -> i32 { ret inner() }

fn say(text: str) {
    let wrote = io.print(text)
    if wrote != ok { ret }
}

fn report(status: u32, frames: []debug.Frame) {
    if status == 134u32 { say("trap\n") }
    if status == 139u32 { say("fault\n") }
    for frame in frames {
        say(frame.function)
        say("\n")
    }
}

fn overrun(index: usize) -> u8 {
    var bytes: [4]u8 = zero
    ret bytes[index]
}

fn poke() {
    let cell = pointer_to(16usize, 0usize, 0usize)
    cell.value = 1u32
}

fn main(a: *mem.Arena) -> err {
    if has_arg(a, "trap") {
        try debug.on_crash(report)
        let byte = overrun(9usize)
        os.exit(i32(byte))
    }
    if has_arg(a, "fault") {
        try debug.on_crash(report)
        poke()
        os.exit(1i32)
    }
    os.exit(outer())
    ret ok
}
