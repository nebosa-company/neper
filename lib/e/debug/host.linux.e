// e.debug.host on x86-64 Linux: memory through process_vm_readv, so a broken chain faults
// nothing; the `.nepersym` table found in the loaded image; and signals. An access violation
// arrives as SIGSEGV; a trap is announced by the runtime as a queued SIGURG, which a program
// with no handler ignores (D7913). Other architectures answer as host.e does.
// ponytail: this owns SIGURG once a trace or a handler is asked for, and SIGSEGV once a handler
// is; a program using either for itself would need them chained.

use e.mem
use e.os

const SYS_GETPID: usize = 39usize
const SYS_EXIT_GROUP: usize = 231usize
const SYS_GETTID: usize = 186usize
const SYS_TGKILL: usize = 234usize
const SYS_READV: usize = 310usize
const SIGSEGV: usize = 11usize
const SIGURG: usize = 23usize
const SA_SIGINFO: u64 = 4u64
const SA_RESTORER: u64 = 67108864u64
const SA_RESETHAND: u64 = 2147483648u64
// The text segment starts here in every x86-64 image this compiler links.
const IMAGE: usize = 4194304usize
// "NEPS", version 1 and two zero bytes, read as a number.
const MAGIC: usize = 5692736846usize

type Notify = union { function: fn(usize, usize, u32), bits: usize }
type Segment = struct { base: usize, length: usize }

var notify: Notify
var found_table: usize
var captured_site: usize
var captured_frame: usize
var capturing: u8
var hearing: u8

fn call(number: usize, first: usize, second: usize, third: usize) -> isize {
    ret os.syscall(number, first, second, third, 0usize, 0usize, 0usize)
}

fn read(address: usize, buffer: *u8, size: usize) -> bool {
    when target.arch == .X64 {
        var local = Segment { base: mem.address_of(buffer), length: size }
        var remote = Segment { base: address, length: size }
        let process = usize(call(SYS_GETPID, 0usize, 0usize, 0usize))
        let got = os.syscall(SYS_READV, process, mem.address_of(&local), 1usize, mem.address_of(&remote), 1usize, 0usize)
        ret got == isize(size)
    }
    ret false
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

// A table's signature is followed by a count and entries whose first function lies in the
// image below it; the signature's own appearance as a constant in this code does not.
fn is_table(at: usize) -> bool {
    let (head, head_ok) = word(at + 8usize)
    let (start, start_ok) = word(at + 12usize)
    let (end, end_ok) = word(at + 20usize)
    let count = head % 4294967296usize
    ret head_ok && start_ok && end_ok && count != 0usize && count < 1048576usize && start >= IMAGE && start < end && end <= at
}

// The table follows the code, eight-aligned, and `--strip` leaves no section header for it, so
// the image is read a page at a time until it turns up.
fn table() -> usize {
    if found_table != 0usize { ret found_table }
    var page: [4096]u8 = zero
    var at = IMAGE
    while read(at, &page[0usize], 4096usize) {
        var offset = 0usize
        while offset < 4096usize {
            if page[offset] == 78u8 && page[offset + 1usize] == 69u8 {
                let (value, value_ok) = word(at + offset)
                if value_ok && value == MAGIC && is_table(at + offset) {
                    found_table = at + offset
                    ret found_table
                }
            }
            offset += 8usize
        }
        at += 4096usize
    }
    ret 0usize
}

// The kernel's ucontext keeps rbp 120 bytes in and rip 168; a siginfo keeps its code at 8 and
// a queued value at 24.
@cc(c)
fn entry(number: i32, information: usize, state: usize) {
    let (first, first_ok) = word(information + 8usize)
    let code = first % 4294967296usize
    let (frame, frame_ok) = word(state + 120usize)
    let (site, site_ok) = word(state + 168usize)
    if !first_ok || !frame_ok || !site_ok { ret }
    if number == 23i32 {
        // SI_QUEUE: the runtime's notice of a trap.
        if code == 4294967295usize {
            let (block, block_ok) = word(information + 24usize)
            let (trap_site, a) = word(block)
            let (trap_frame, b) = word(block + 8usize)
            let (status, c) = word(block + 16usize)
            if block_ok && a && b && c && notify.bits != 0usize { notify.function(trap_site, trap_frame, u32(status)) }
            ret
        }
        if capturing != 0u8 {
            captured_site = site
            captured_frame = frame
        }
        ret
    }
    // A real fault. Returning repeats it, and the handler is already gone, so the process
    // ends as it would have.
    if number == 11i32 && notify.bits != 0usize { notify.function(site + 1usize, frame, 139u32) }
}

fn install(number: usize, flags: u64) -> bool {
    when target.arch == .X64 {
        let (restorer, restorer_error) = os.signal_restorer()
        if restorer_error != ok { ret false }
        var trampoline: os.SignalEntry = zero
        trampoline.function = entry
        var action: os.KernelSigAction = zero
        action.handler = trampoline.bits
        action.flags = flags
        action.restorer = restorer
        action.mask = 0u64
        ret os.syscall(13usize, number, mem.address_of(&action), 0usize, 8usize, 0usize, 0usize) == 0isize
    }
    ret false
}

fn hear() -> bool {
    if hearing == 0u8 {
        if !install(SIGURG, SA_SIGINFO | SA_RESTORER) { ret false }
        hearing = 1u8
    }
    ret true
}

// The caller's frame and the return address into the caller, taken by signalling this thread.
fn caller() -> (usize, usize, bool) {
    when target.arch == .X64 {
        if !hear() { ret (0usize, 0usize, false) }
        capturing = 1u8
        let process = usize(call(SYS_GETPID, 0usize, 0usize, 0usize))
        let thread = usize(call(SYS_GETTID, 0usize, 0usize, 0usize))
        // Called from this function, not through `call`: the frame the signal sees must be
        // one that is still live afterwards.
        let sent = os.syscall(SYS_TGKILL, process, thread, SIGURG, 0usize, 0usize, 0usize)
        capturing = 0u8
        // The caller's frame and the site in it: this one is gone once it returns.
        let (site, site_ok) = word(captured_frame + 8usize)
        let (frame, frame_ok) = word(captured_frame)
        ret (site, frame, sent == 0isize && site_ok && frame_ok)
    }
    ret (0usize, 0usize, false)
}

fn listen(handler: fn(usize, usize, u32)) -> bool {
    notify.function = handler
    ret hear() && install(SIGSEGV, SA_SIGINFO | SA_RESTORER | SA_RESETHAND)
}
