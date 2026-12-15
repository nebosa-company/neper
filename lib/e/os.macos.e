// `e.os` on macOS (aarch64): `project.select_source` picks this file for a target whose os is
// `macos`, the way it picks os.linux.e / os.windows.e / os.neperos.e for those. One module is one
// file, so the type block is a copy of the one in os.e and the other variants.
//
// The primitives the compiler seeds into `e.os` -- open, read, write, close, seek, stdout, stderr,
// exit, args, clock -- are lowered to calls into runtime_macos_a64.s, raw BSD system calls, and
// resolve unqualified inside this module. This file adds the thin surface the portable library
// modules reach for on top of them: the `_detail` wrappers e.io wants. The errors (NotFound,
// Denied, ...) are seeded by the compiler and must not be declared again here. The path and
// process surface (e.fs, e.proc, sockets) lands once libSystem calls back it.

use e.mem
use e.os.window_helpers

// The separator this target's paths are written with.
const NATIVE_SEPARATOR: u8 = 47u8

type File = struct { raw: usize }
type Proc = struct { raw: usize }
type Thread = struct { raw: usize }
type Clock = enum u8 { Wall, Monotonic }
type SeekWhence = enum u8 { Start, Current, End }
type EntryKind = enum u8 { File, Dir, Symlink, Other }
type DirEntry = struct { name: str, kind: EntryKind }
type OpenFlags = struct { read: bool, write: bool, create: bool, truncate: bool, append: bool }
type Handle = struct { raw: usize }
type Stdio = struct { stdin: File, stdout: File, stderr: File, inherit: []const Handle }

// The same error shapes the other os variants expose, so a portable module's `*os.ErrorDetail`
// compiles unchanged. A failed primitive is `Other` for now.
type ErrorKind = enum u8 { NotFound, Denied, Exists, Interrupted, OutOfMemory, Timeout, WouldBlock, Unsupported, Invalid, Other }
type ErrorDetail = struct { kind: ErrorKind, native_code: i32, operation: str, subject: str }
// The same shapes the other os variants expose, so e.fs's `os.FileInfo`/`os.Dir`/`os.ResolvePolicy`
// compile unchanged.
type FileInfo = struct { kind: EntryKind, size: u64, modified_ns: i64, accessed_ns: i64, created_ns: i64, mode: u32, file_id: u64, file_volume: u64, link_count: u64 }


// BSD system call numbers (xnu's syscalls.master), reached through `syscall`.
const SYS_UNLINK: usize = 10usize
const SYS_CHDIR: usize = 12usize
const SYS_CHMOD: usize = 15usize
const SYS_OPEN: usize = 5usize
const SYS_RENAME: usize = 128usize
const SYS_MKDIR: usize = 136usize
const SYS_RMDIR: usize = 137usize
const SYS_UTIMES: usize = 138usize
const SYS_SYMLINK: usize = 57usize
const SYS_READLINK: usize = 58usize
const SYS_FCNTL: usize = 92usize
const SYS_CLOSE: usize = 6usize
const SYS_STAT64: usize = 338usize
const SYS_LSTAT64: usize = 340usize
const SYS_GETDIRENTRIES64: usize = 344usize
const SYS_GETENTROPY: usize = 500usize

const O_RDONLY: usize = 0usize
const O_RDWR: usize = 2usize
const O_CREAT: usize = 512usize
const O_EXCL: usize = 2048usize
const O_DIRECTORY: usize = 1048576usize
const O_CLOEXEC: usize = 16777216usize
const F_GETFD: usize = 1usize
const FD_CLOEXEC: usize = 1usize
const F_GETPATH: usize = 50usize
const DIRECTORY_MODE: usize = 511usize
const PERMISSION_MASK: u32 = 4095u32
const FORMAT_MASK: u32 = 61440u32
const FORMAT_FILE: u32 = 32768u32
const FORMAT_DIRECTORY: u32 = 16384u32
const FORMAT_SYMLINK: u32 = 40960u32
const NANOSECONDS_PER_SECOND: i64 = 1000000000i64
const PATH_MAX: usize = 1024usize

// The kernel's `struct stat` with 64-bit inodes, field for field: stat64 writes 144 bytes.
type StatBuffer = struct { device: i32, mode: u16, link_count: u16, inode: u64, user: u32, group: u32, represented_device: i32, padding: i32, accessed: i64, accessed_ns: i64, modified: i64, modified_ns: i64, changed: i64, changed_ns: i64, born: i64, born_ns: i64, size: i64, blocks: i64, block_size: i32, flags: u32, generation: u32, spare: i32, reserved0: i64, reserved1: i64 }

// The last failed call's errno, a slot per thread keyed by the thread's own identifier. Without
// atomics two threads whose identifiers land on the same slot overwrite each other, which is why a
// read requires the identifier to match exactly and answers `Other` with no code when it does not:
// a missing detail costs a diagnostic, another thread's would cost the truth.
// ponytail: sixty-four slots, no eviction; real thread-local storage would replace the whole of it.
const ERROR_SLOTS: usize = 64usize
var error_slot_thread: [64]usize
var error_slot_code: [64]i32
var error_slot_used: [64]u8
// Set when a failure was recorded and not yet read: a failing cleanup then leaves the slot alone,
// so the primary failure's detail is what `last_error_detail` finds after the cleanup.
var error_slot_fresh: [64]u8

// The code is written first and the identifier last, so a reader that sees its own identifier is
// looking at a slot whose code was already stored.
fn record_error_detail(code: i32) {
    let thread = current_thread_id()
    let slot = thread % ERROR_SLOTS
    error_slot_code[slot] = code
    error_slot_used[slot] = 1u8
    error_slot_thread[slot] = thread
    error_slot_fresh[slot] = 1u8
}

fn record_cleanup_error_detail(code: i32) {
    let thread = current_thread_id()
    let slot = thread % ERROR_SLOTS
    if error_slot_fresh[slot] == 1u8 && error_slot_used[slot] != 0u8 && error_slot_thread[slot] == thread { ret }
    record_error_detail(code)
}

// The kernel's errno comes back negated by the runtime's `sys` shim.
fn error_of_result(result: isize) -> err {
    if result == -1isize { ret Denied }
    if result == -2isize { ret NotFound }
    if result == -4isize { ret Interrupted }
    if result == -35isize { ret WouldBlock }
    if result == -12isize { ret OutOfMemory }
    if result == -13isize { ret Denied }
    if result == -17isize { ret Exists }
    // EADDRINUSE: a socket name already belongs to another endpoint.
    if result == -48isize { ret Exists }
    if result == -20isize { ret NotFound }
    if result == -60isize { ret Timeout }
    if result == -18isize { ret Unsupported }
    if result == -22isize { ret Unsupported }
    if result == -45isize { ret Unsupported }
    if result == -78isize { ret Unsupported }
    // ELOOP: a symlink refused or a cycle.
    if result == -62isize { ret Denied }
    // ENOTCAPABLE: a path that left the directory under O_RESOLVE_BENEATH.
    if result == -93isize { ret Denied }
    ret Failed
}

fn error_kind_of(code: i32) -> ErrorKind {
    if code == 1i32 || code == 13i32 || code == 62i32 { ret .Denied }
    if code == 2i32 || code == 20i32 { ret .NotFound }
    if code == 4i32 { ret .Interrupted }
    if code == 35i32 { ret .WouldBlock }
    if code == 12i32 { ret .OutOfMemory }
    if code == 17i32 || code == 48i32 { ret .Exists }
    if code == 22i32 || code == 45i32 || code == 78i32 || code == 18i32 { ret .Unsupported }
    if code == 60i32 { ret .Timeout }
    ret .Other
}

fn kind_of_error(e: err) -> ErrorKind {
    if e == Denied { ret .Denied }
    if e == NotFound { ret .NotFound }
    if e == Interrupted { ret .Interrupted }
    if e == WouldBlock { ret .WouldBlock }
    if e == OutOfMemory { ret .OutOfMemory }
    if e == Exists { ret .Exists }
    if e == Timeout { ret .Timeout }
    if e == Unsupported { ret .Unsupported }
    ret .Other
}

// Every failing call in this file is classified here, which is why the detail is kept here
// and not at each call site.
fn from_errno(result: isize) -> err {
    if result >= 0isize { ret ok }
    record_error_detail(i32(0isize - result))
    ret error_of_result(result)
}

// A cleanup's failure -- a close after the real work -- is classified the same but recorded only
// over no unread primary failure, so closing a handle cannot overwrite the detail of the call
// that failed first and has not yet been asked about.
fn from_errno_cleanup(result: isize) -> err {
    if result >= 0isize { ret ok }
    record_cleanup_error_detail(i32(0isize - result))
    ret error_of_result(result)
}

fn detail_from_code(code: i32, operation: str, subject: str) -> ErrorDetail {
    ret ErrorDetail { kind: error_kind_of(code), native_code: code, operation: operation, subject: subject }
}

// The checked wrappers must not reuse an already-consumed native code. An
// allocation or validation failure can occur before a syscall records one, so
// its portable `err` supplies the detail in that case.
fn detail_for_error(failure: err, operation: str, subject: str) -> ErrorDetail {
    let thread = current_thread_id()
    let slot = thread % ERROR_SLOTS
    if error_slot_used[slot] != 0u8 && error_slot_thread[slot] == thread && error_slot_fresh[slot] == 1u8 && error_kind_of(error_slot_code[slot]) == kind_of_error(failure) {
        error_slot_fresh[slot] = 0u8
        ret detail_from_code(error_slot_code[slot], operation, subject)
    }
    ret failed_detail(failure, operation, subject)
}

fn last_error_detail(operation: str, subject: str) -> ErrorDetail {
    var detail: ErrorDetail = zero
    detail.kind = .Other
    detail.operation = operation
    detail.subject = subject
    let thread = current_thread_id()
    let slot = thread % ERROR_SLOTS
    if error_slot_used[slot] == 0u8 || error_slot_thread[slot] != thread || error_slot_fresh[slot] != 1u8 { ret detail }
    error_slot_fresh[slot] = 0u8
    ret detail_from_code(error_slot_code[slot], operation, subject)
}

// The runtime's primitives answer an `err`, not the errno, so their detail names only the kind.
fn failed_detail(failure: err, operation: str, subject: str) -> ErrorDetail {
    ret ErrorDetail { kind: kind_of_error(failure), native_code: 0i32, operation: operation, subject: subject }
}

// A read, write or open whose failure carries its errno: the runtime primitives answer an `err`
// and lose it, so these make the call themselves.
fn read_detail(f: File, buffer: []u8, detail: *ErrorDetail) -> (usize, err) {
    if buffer.len == 0usize { ret (0usize, ok) }
    let taken = syscall(3usize, f.raw, mem.address_of(&buffer[0usize]), buffer.len, 0usize, 0usize, 0usize)
    if taken < 0isize {
        let failure = from_errno(taken)
        *detail = detail_from_code(i32(0isize - taken), "read", "")
        ret (0usize, failure)
    }
    ret (usize(taken), ok)
}

fn write_detail(f: File, buffer: []const u8, detail: *ErrorDetail) -> (usize, err) {
    if buffer.len == 0usize { ret (0usize, ok) }
    let sent = syscall(4usize, f.raw, mem.address_of(&buffer[0usize]), buffer.len, 0usize, 0usize, 0usize)
    if sent < 0isize {
        let failure = from_errno(sent)
        *detail = detail_from_code(i32(0isize - sent), "write", "")
        ret (0usize, failure)
    }
    ret (usize(sent), ok)
}

fn open_detail(a: *mem.Arena, path: str, flags: OpenFlags, detail: *ErrorDetail) -> (File, err) {
    var file: File = zero
    let checkpoint = mem.mark(a)
    let (path_address, path_error) = c_string(a, path)
    if path_error != ok {
        mem.reset(a, checkpoint)
        ret (file, path_error)
    }
    let descriptor = syscall(SYS_OPEN, path_address, open_bits(flags), FILE_MODE, 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    if descriptor < 0isize {
        let failure = from_errno(descriptor)
        *detail = detail_from_code(i32(0isize - descriptor), "open", path)
        ret (file, failure)
    }
    file.raw = usize(descriptor)
    ret (file, ok)
}

fn stdin() -> File { ret File { raw: 0usize } }

fn c_string(a: *mem.Arena, text: str) -> (usize, err) {
    var scan = 0usize
    while scan < text.len {
        // Passing an interior NUL would make the kernel act on only the prefix.
        if text[scan] == 0u8 { ret (0usize, Unsupported) }
        scan += 1usize
    }
    let (bytes, allocation_error) = mem.alloc[u8](a, text.len + 1usize)
    if allocation_error != ok { ret (0usize, OutOfMemory) }
    var at = 0usize
    while at < text.len {
        bytes[at] = text[at]
        at += 1usize
    }
    bytes[text.len] = 0u8
    ret (mem.address_of(&bytes[0usize]), ok)
}

fn kind_from_mode(mode: u32) -> EntryKind {
    let format = mode & FORMAT_MASK
    if format == FORMAT_FILE { ret .File }
    if format == FORMAT_DIRECTORY { ret .Dir }
    if format == FORMAT_SYMLINK { ret .Symlink }
    ret .Other
}

fn stat_with(a: *mem.Arena, path: str, number: usize) -> (FileInfo, err) {
    var info: FileInfo = zero
    let checkpoint = mem.mark(a)
    let (path_address, path_error) = c_string(a, path)
    if path_error != ok {
        mem.reset(a, checkpoint)
        ret (info, path_error)
    }
    var buffer: StatBuffer = zero
    let result = syscall(number, path_address, mem.address_of(&buffer), 0usize, 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    if result < 0isize { ret (info, from_errno(result)) }
    let mode = u32(buffer.mode)
    info.kind = kind_from_mode(mode)
    info.size = u64(buffer.size)
    info.modified_ns = buffer.modified * NANOSECONDS_PER_SECOND + buffer.modified_ns
    info.accessed_ns = buffer.accessed * NANOSECONDS_PER_SECOND + buffer.accessed_ns
    info.created_ns = buffer.born * NANOSECONDS_PER_SECOND + buffer.born_ns
    info.mode = mode & PERMISSION_MASK
    info.file_id = buffer.inode
    info.file_volume = u64(buffer.device)
    info.link_count = u64(buffer.link_count)
    ret (info, ok)
}

fn stat(a: *mem.Arena, path: str) -> (FileInfo, err) {
    let (info, stat_error) = stat_with(a, path, SYS_STAT64)
    ret (info, stat_error)
}

fn lstat(a: *mem.Arena, path: str) -> (FileInfo, err) {
    let (info, stat_error) = stat_with(a, path, SYS_LSTAT64)
    ret (info, stat_error)
}

fn stat_detail(a: *mem.Arena, path: str, detail: *ErrorDetail) -> (FileInfo, err) {
    let (info, stat_error) = stat(a, path)
    if stat_error != ok { *detail = detail_for_error(stat_error, "stat", path) }
    ret (info, stat_error)
}

fn lstat_detail(a: *mem.Arena, path: str, detail: *ErrorDetail) -> (FileInfo, err) {
    let (info, stat_error) = lstat(a, path)
    if stat_error != ok { *detail = detail_for_error(stat_error, "lstat", path) }
    ret (info, stat_error)
}

// One path and one modifier: a mode for mkdir and chmod, nothing for unlink and rmdir.
fn path_syscall(a: *mem.Arena, number: usize, path: str, modifier: usize) -> err {
    let checkpoint = mem.mark(a)
    let (path_address, path_error) = c_string(a, path)
    if path_error != ok {
        mem.reset(a, checkpoint)
        ret path_error
    }
    let result = syscall(number, path_address, modifier, 0usize, 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    ret from_errno(result)
}

fn mkdir(a: *mem.Arena, path: str) -> err { ret path_syscall(a, SYS_MKDIR, path, DIRECTORY_MODE) }
fn remove_file(a: *mem.Arena, path: str) -> err { ret path_syscall(a, SYS_UNLINK, path, 0usize) }
fn remove_dir(a: *mem.Arena, path: str) -> err { ret path_syscall(a, SYS_RMDIR, path, 0usize) }
fn set_mode(a: *mem.Arena, path: str, mode: u32) -> err { ret path_syscall(a, SYS_CHMOD, path, usize(mode & PERMISSION_MASK)) }
fn set_current_dir(a: *mem.Arena, path: str) -> err { ret path_syscall(a, SYS_CHDIR, path, 0usize) }

fn mkdir_detail(a: *mem.Arena, path: str, detail: *ErrorDetail) -> err {
    let failure = mkdir(a, path)
    if failure != ok { *detail = detail_for_error(failure, "mkdir", path) }
    ret failure
}

fn remove_file_detail(a: *mem.Arena, path: str, detail: *ErrorDetail) -> err {
    let failure = remove_file(a, path)
    if failure != ok { *detail = detail_for_error(failure, "remove_file", path) }
    ret failure
}

fn remove_dir_detail(a: *mem.Arena, path: str, detail: *ErrorDetail) -> err {
    let failure = remove_dir(a, path)
    if failure != ok { *detail = detail_for_error(failure, "remove_dir", path) }
    ret failure
}

fn rename(a: *mem.Arena, src: str, dst: str) -> err {
    let checkpoint = mem.mark(a)
    let (source_address, source_error) = c_string(a, src)
    if source_error != ok {
        mem.reset(a, checkpoint)
        ret source_error
    }
    let (destination_address, destination_error) = c_string(a, dst)
    if destination_error != ok {
        mem.reset(a, checkpoint)
        ret destination_error
    }
    let result = syscall(SYS_RENAME, source_address, destination_address, 0usize, 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    ret from_errno(result)
}

fn rename_detail(a: *mem.Arena, src: str, dst: str, detail: *ErrorDetail) -> err {
    let failure = rename(a, src, dst)
    if failure != ok { *detail = detail_for_error(failure, "rename", src) }
    ret failure
}

// `renameatx_np(RENAME_EXCL)` decides whether the destination is free as part of
// the rename. Checking it first then calling rename(2) races a creator of `dst`.
// ponytail: `durable` is not honoured (no fsync of the directory).
fn replace(a: *mem.Arena, src: str, dst: str, overwrite: bool, durable: bool) -> err {
    if overwrite { ret rename(a, src, dst) }
    let checkpoint = mem.mark(a)
    let (source_address, source_error) = c_string(a, src)
    if source_error != ok {
        mem.reset(a, checkpoint)
        ret source_error
    }
    let (destination_address, destination_error) = c_string(a, dst)
    if destination_error != ok {
        mem.reset(a, checkpoint)
        ret destination_error
    }
    let result = syscall(SYS_RENAMEATX, AT_FDCWD, source_address, AT_FDCWD, destination_address, RENAME_EXCL, 0usize)
    mem.reset(a, checkpoint)
    ret from_errno(result)
}

fn symlink(a: *mem.Arena, target_path: str, link: str) -> err {
    let checkpoint = mem.mark(a)
    let (target_address, target_error) = c_string(a, target_path)
    if target_error != ok {
        mem.reset(a, checkpoint)
        ret target_error
    }
    let (link_address, link_error) = c_string(a, link)
    if link_error != ok {
        mem.reset(a, checkpoint)
        ret link_error
    }
    let result = syscall(SYS_SYMLINK, target_address, link_address, 0usize, 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    ret from_errno(result)
}

fn read_link(a: *mem.Arena, path: str) -> (str, err) {
    let checkpoint = mem.mark(a)
    let (path_address, path_error) = c_string(a, path)
    if path_error != ok {
        mem.reset(a, checkpoint)
        ret ("", path_error)
    }
    var capacity = 256usize
    while capacity <= 65536usize {
        let (buffer, allocation_error) = mem.alloc[u8](a, capacity)
        if allocation_error != ok {
            mem.reset(a, checkpoint)
            ret ("", OutOfMemory)
        }
        let written = syscall(SYS_READLINK, path_address, mem.address_of(&buffer[0usize]), capacity, 0usize, 0usize, 0usize)
        if written < 0isize {
            let call_error = from_errno(written)
            mem.reset(a, checkpoint)
            ret ("", call_error)
        }
        if usize(written) < capacity { ret (buffer[0usize..usize(written)], ok) }
        capacity = capacity * 2usize
    }
    mem.reset(a, checkpoint)
    ret ("", Failed)
}

fn read_link_detail(a: *mem.Arena, path: str, detail: *ErrorDetail) -> (str, err) {
    let (link_target, link_error) = read_link(a, path)
    if link_error != ok { *detail = detail_for_error(link_error, "read_link", path) }
    ret (link_target, link_error)
}

// utimes(2) takes microsecond timevals; a negative stamp keeps the file's own.
fn set_times(a: *mem.Arena, path: str, accessed_ns: i64, modified_ns: i64) -> err {
    var accessed = accessed_ns
    var modified = modified_ns
    if accessed < 0i64 || modified < 0i64 {
        let (current, current_error) = stat(a, path)
        if current_error != ok { ret current_error }
        if accessed < 0i64 { accessed = current.accessed_ns }
        if modified < 0i64 { modified = current.modified_ns }
    }
    var times: [4]i64 = zero
    times[0usize] = accessed / NANOSECONDS_PER_SECOND
    times[1usize] = (accessed % NANOSECONDS_PER_SECOND) / 1000i64
    times[2usize] = modified / NANOSECONDS_PER_SECOND
    times[3usize] = (modified % NANOSECONDS_PER_SECOND) / 1000i64
    let checkpoint = mem.mark(a)
    let (path_address, path_error) = c_string(a, path)
    if path_error != ok {
        mem.reset(a, checkpoint)
        ret path_error
    }
    let result = syscall(SYS_UTIMES, path_address, mem.address_of(&times[0usize]), 0usize, 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    ret from_errno(result)
}

// A file's path from its descriptor, which is how the kernel names a directory: F_GETPATH on
// an event-only open `.` is getcwd, and on any path is realpath. The descriptor does not need
// permission to read the object's bytes.
fn path_of(a: *mem.Arena, path: str) -> (str, err) {
    let checkpoint = mem.mark(a)
    let (path_address, path_error) = c_string(a, path)
    if path_error != ok {
        mem.reset(a, checkpoint)
        ret ("", path_error)
    }
    let descriptor = syscall(SYS_OPEN, path_address, O_EVTONLY | O_CLOEXEC, 0usize, 0usize, 0usize, 0usize)
    if descriptor < 0isize {
        let open_error = from_errno(descriptor)
        mem.reset(a, checkpoint)
        ret ("", open_error)
    }
    let (buffer, allocation_error) = mem.alloc[u8](a, PATH_MAX)
    if allocation_error != ok {
        let ignored = syscall(SYS_CLOSE, usize(descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
        mem.reset(a, checkpoint)
        ret ("", OutOfMemory)
    }
    let result = syscall(SYS_FCNTL, usize(descriptor), F_GETPATH, mem.address_of(&buffer[0usize]), 0usize, 0usize, 0usize)
    let ignored_close = syscall(SYS_CLOSE, usize(descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
    if result < 0isize {
        let call_error = from_errno(result)
        mem.reset(a, checkpoint)
        ret ("", call_error)
    }
    var length = 0usize
    while length < PATH_MAX && buffer[length] != 0u8 { length += 1usize }
    ret (buffer[0usize..length], ok)
}

fn current_dir(a: *mem.Arena) -> (str, err) {
    let (directory, directory_error) = path_of(a, ".")
    ret (directory, directory_error)
}

fn canonical(a: *mem.Arena, path: str) -> (str, err) {
    let (resolved, resolve_error) = path_of(a, path)
    ret (resolved, resolve_error)
}

fn canonical_detail(a: *mem.Arena, path: str, detail: *ErrorDetail) -> (str, err) {
    let (resolved, resolve_error) = canonical(a, path)
    if resolve_error != ok { *detail = detail_for_error(resolve_error, "canonical", path) }
    ret (resolved, resolve_error)
}

fn create_new_with_mode(a: *mem.Arena, path: str, mode: u32) -> (File, err) {
    var file: File = zero
    let checkpoint = mem.mark(a)
    let (path_address, path_error) = c_string(a, path)
    if path_error != ok {
        mem.reset(a, checkpoint)
        ret (file, path_error)
    }
    let descriptor = syscall(SYS_OPEN, path_address, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, usize(mode & PERMISSION_MASK), 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    if descriptor < 0isize { ret (file, from_errno(descriptor)) }
    file.raw = usize(descriptor)
    ret (file, ok)
}

fn create_new(a: *mem.Arena, path: str) -> (File, err) {
    let (file, create_error) = create_new_with_mode(a, path, 420u32)
    ret (file, create_error)
}

fn create_new_detail(a: *mem.Arena, path: str, detail: *ErrorDetail) -> (File, err) {
    let (file, create_error) = create_new(a, path)
    if create_error != ok {
        *detail = detail_for_error(create_error, "create_new", path)
        ret (file, create_error)
    }
    ret (file, ok)
}

// getentropy(2) fills at most 256 bytes a call.
fn random(buffer: []u8) -> err {
    var filled = 0usize
    while filled < buffer.len {
        var chunk = buffer.len - filled
        if chunk > 256usize { chunk = 256usize }
        let result = syscall(SYS_GETENTROPY, mem.address_of(&buffer[filled]), chunk, 0usize, 0usize, 0usize, 0usize)
        if result < 0isize { ret from_errno(result) }
        filled += chunk
    }
    ret ok
}


// Every entry but `.` and `..`, its name copied into the arena and its kind from d_type,
// read a block at a time with getdirentries64: d_ino, d_seekoff, d_reclen, d_namlen, d_type,
// then the name.
fn readdir(a: *mem.Arena, path: str) -> ([]DirEntry, err) {
    var none: []DirEntry = zero
    let checkpoint = mem.mark(a)
    let (path_address, path_error) = c_string(a, path)
    if path_error != ok {
        mem.reset(a, checkpoint)
        ret (none, path_error)
    }
    let descriptor = syscall(SYS_OPEN, path_address, O_RDONLY | O_DIRECTORY | O_CLOEXEC, 0usize, 0usize, 0usize, 0usize)
    if descriptor < 0isize {
        let open_error = from_errno(descriptor)
        mem.reset(a, checkpoint)
        ret (none, open_error)
    }
    var capacity = 16usize
    let (first, first_error) = mem.alloc[DirEntry](a, capacity)
    if first_error != ok {
        let ignored = syscall(SYS_CLOSE, usize(descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
        mem.reset(a, checkpoint)
        ret (none, OutOfMemory)
    }
    var entries = first
    var count = 0usize
    var block: [8192]u8 = zero
    var base: i64 = 0i64
    while true {
        let got = syscall(SYS_GETDIRENTRIES64, usize(descriptor), mem.address_of(&block[0usize]), 8192usize, mem.address_of(&base), 0usize, 0usize)
        if got < 0isize {
            let read_error = from_errno(got)
            let ignored = syscall(SYS_CLOSE, usize(descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
            mem.reset(a, checkpoint)
            ret (none, read_error)
        }
        if got == 0isize { break }
        var at = 0usize
        while at < usize(got) {
            let record_length = usize(block[at + 16usize]) | (usize(block[at + 17usize]) << 8usize)
            let name_length = usize(block[at + 18usize]) | (usize(block[at + 19usize]) << 8usize)
            let type_byte = block[at + 20usize]
            let name_at = at + 21usize
            var skip = false
            if name_length == 1usize && block[name_at] == 46u8 { skip = true }
            if name_length == 2usize && block[name_at] == 46u8 && block[name_at + 1usize] == 46u8 { skip = true }
            if !skip {
                if count == capacity {
                    let (grown, grown_error) = mem.alloc[DirEntry](a, capacity * 2usize)
                    if grown_error != ok {
                        let ignored = syscall(SYS_CLOSE, usize(descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
                        mem.reset(a, checkpoint)
                        ret (none, OutOfMemory)
                    }
                    var copy = 0usize
                    while copy < count {
                        grown[copy] = entries[copy]
                        copy += 1usize
                    }
                    entries = grown
                    capacity = capacity * 2usize
                }
                let (name_bytes, name_error) = mem.alloc[u8](a, name_length)
                if name_error != ok {
                    let ignored = syscall(SYS_CLOSE, usize(descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
                    mem.reset(a, checkpoint)
                    ret (none, OutOfMemory)
                }
                var letter = 0usize
                while letter < name_length {
                    name_bytes[letter] = block[name_at + letter]
                    letter += 1usize
                }
                var kind = EntryKind.Other
                if type_byte == 8u8 { kind = .File }
                if type_byte == 4u8 { kind = .Dir }
                if type_byte == 10u8 { kind = .Symlink }
                entries[count] = DirEntry { name: name_bytes[0usize..name_length], kind: kind }
                count += 1usize
            }
            if record_length == 0usize { break }
            at += record_length
        }
    }
    let ignored_close = syscall(SYS_CLOSE, usize(descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
    ret (entries[0usize..count], ok)
}

// Directory handles: a descriptor, with the openat family relative to it. The Linux variant
// resolves under RESOLVE_BENEATH with openat2; macOS has no such call, so a path that is
// absolute or climbs with `..` is refused here and links are refused with O_NOFOLLOW_ANY.
type Dir = resource(dir_close) struct { raw: usize }
type ResolvePolicy = enum u8 { NoSymlinks, Beneath }

const SYS_OPENAT: usize = 463usize
const SYS_RENAMEAT: usize = 465usize
const SYS_FSTATAT64: usize = 470usize
const SYS_UNLINKAT: usize = 472usize
const SYS_MKDIRAT: usize = 475usize
const SYS_RENAMEATX: usize = 488usize
const SYS_FSYNC: usize = 95usize
const AT_FDCWD: usize = 18446744073709551516usize
const AT_REMOVEDIR: usize = 128usize
const AT_SYMLINK_NOFOLLOW: usize = 32usize
const O_WRONLY: usize = 1usize
const O_TRUNC: usize = 1024usize
const O_APPEND: usize = 8usize
const O_NOFOLLOW_ANY: usize = 536870912usize
const RENAME_EXCL: usize = 4usize
const FILE_MODE: usize = 438usize

fn relative_path_ok(path: str) -> bool {
    if path.len == 0usize { ret false }
    if path[0usize] == 47u8 { ret false }
    var start = 0usize
    var at = 0usize
    while at < path.len {
        if path[at] == 0u8 { ret false }
        if path[at] == 47u8 {
            if at == start + 2usize && path[start] == 46u8 && path[start + 1usize] == 46u8 { ret false }
            start = at + 1usize
        }
        at += 1usize
    }
    if at == start + 2usize && path[start] == 46u8 && path[start + 1usize] == 46u8 { ret false }
    ret true
}

fn open_bits(flags: OpenFlags) -> usize {
    var bits = O_RDONLY
    if flags.read && flags.write { bits = O_RDWR }
    if !flags.read && flags.write { bits = O_WRONLY }
    if flags.create { bits = bits | O_CREAT }
    if flags.truncate { bits = bits | O_TRUNC }
    if flags.append { bits = bits | O_APPEND }
    ret bits | O_CLOEXEC
}

fn dir_open(a: *mem.Arena, path: str) -> (Dir, err) {
    var dir: Dir = zero
    let checkpoint = mem.mark(a)
    let (path_address, path_error) = c_string(a, path)
    if path_error != ok {
        mem.reset(a, checkpoint)
        ret (dir, path_error)
    }
    let descriptor = syscall(SYS_OPEN, path_address, O_RDONLY | O_DIRECTORY | O_CLOEXEC, 0usize, 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    if descriptor < 0isize { ret (dir, from_errno(descriptor)) }
    dir.raw = usize(descriptor)
    ret (dir, ok)
}

fn dir_close(dir: own Dir) -> err {
    let result = syscall(SYS_CLOSE, dir.raw, 0usize, 0usize, 0usize, 0usize, 0usize)
    ret from_errno_cleanup(result)
}

fn dir_open_detail(a: *mem.Arena, path: str, detail: *ErrorDetail) -> (Dir, err) {
    let (dir, open_error) = dir_open(a, path)
    if open_error != ok {
        *detail = detail_for_error(open_error, "dir_open", path)
        ret (dir, open_error)
    }
    ret (dir, ok)
}

fn open_at(a: *mem.Arena, dir: Dir, relative_path: str, flags: OpenFlags, policy: ResolvePolicy) -> (File, err) {
    var file: File = zero
    if !relative_path_ok(relative_path) { ret (file, Denied) }
    let checkpoint = mem.mark(a)
    let (path_address, path_error) = c_string(a, relative_path)
    if path_error != ok {
        mem.reset(a, checkpoint)
        ret (file, path_error)
    }
    var bits = open_bits(flags)
    // Nothing may resolve outside the directory. Darwin has no kernel walk that allows a link only
    // while it stays beneath, so both policies refuse every link: a link that leaves the directory
    // is refused, as `Beneath` requires, and so is one that would have stayed.
    // ponytail: an in-tree link cannot be opened through `open_at`; a manual resolver would allow it.
    bits = bits | O_NOFOLLOW_ANY
    var mode = 0usize
    if flags.create { mode = FILE_MODE }
    let descriptor = syscall(SYS_OPENAT, dir.raw, path_address, bits, mode, 0usize, 0usize)
    mem.reset(a, checkpoint)
    if descriptor < 0isize { ret (file, from_errno(descriptor)) }
    file.raw = usize(descriptor)
    ret (file, ok)
}

// The parent of the final component, opened with links refused, so the last name is acted
// on relative to it. The returned handle is the caller's to close only when it is not the
// one passed in.
fn open_parent(a: *mem.Arena, dir: Dir, relative_path: str) -> (Dir, str, err) {
    var parent: Dir = zero
    parent.raw = dir.raw
    var cut = 0usize
    var found = false
    var at = 0usize
    while at < relative_path.len {
        if relative_path[at] == 47u8 {
            cut = at
            found = true
        }
        at += 1usize
    }
    if !found { ret (parent, relative_path, ok) }
    let head = relative_path[0usize..cut]
    let tail = relative_path[cut + 1usize..relative_path.len]
    if tail.len == 0usize { ret (parent, "", Denied) }
    let checkpoint = mem.mark(a)
    let (head_address, head_error) = c_string(a, head)
    if head_error != ok {
        mem.reset(a, checkpoint)
        ret (parent, "", head_error)
    }
    let descriptor = syscall(SYS_OPENAT, dir.raw, head_address, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY, 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    if descriptor < 0isize { ret (parent, "", from_errno(descriptor)) }
    parent.raw = usize(descriptor)
    ret (parent, tail, ok)
}

@unsafe
fn release_parent(parent: own Dir, dir: Dir) {
    if parent.raw != dir.raw {
        let closed = syscall(SYS_CLOSE, parent.raw, 0usize, 0usize, 0usize, 0usize, 0usize)
    }
}

fn stat_at(a: *mem.Arena, dir: Dir, relative_path: str) -> (FileInfo, err) {
    var info: FileInfo = zero
    if !relative_path_ok(relative_path) { ret (info, Denied) }
    let (parent, name, parent_error) = open_parent(a, dir, relative_path)
    if parent_error != ok { ret (info, parent_error) }
    let checkpoint = mem.mark(a)
    let (name_address, name_error) = c_string(a, name)
    if name_error != ok {
        mem.reset(a, checkpoint)
        release_parent(parent, dir)
        ret (info, name_error)
    }
    var buffer: StatBuffer = zero
    let result = syscall(SYS_FSTATAT64, parent.raw, name_address, mem.address_of(&buffer), AT_SYMLINK_NOFOLLOW, 0usize, 0usize)
    mem.reset(a, checkpoint)
    release_parent(parent, dir)
    if result < 0isize { ret (info, from_errno(result)) }
    let mode = u32(buffer.mode)
    info.kind = kind_from_mode(mode)
    info.size = u64(buffer.size)
    info.modified_ns = buffer.modified * NANOSECONDS_PER_SECOND + buffer.modified_ns
    info.accessed_ns = buffer.accessed * NANOSECONDS_PER_SECOND + buffer.accessed_ns
    info.created_ns = buffer.born * NANOSECONDS_PER_SECOND + buffer.born_ns
    info.mode = mode & PERMISSION_MASK
    info.file_id = buffer.inode
    info.file_volume = u64(buffer.device)
    info.link_count = u64(buffer.link_count)
    ret (info, ok)
}

fn mkdir_at(a: *mem.Arena, dir: Dir, relative_path: str) -> err {
    if !relative_path_ok(relative_path) { ret Denied }
    let (parent, name, parent_error) = open_parent(a, dir, relative_path)
    if parent_error != ok { ret parent_error }
    let checkpoint = mem.mark(a)
    let (name_address, name_error) = c_string(a, name)
    if name_error != ok {
        mem.reset(a, checkpoint)
        release_parent(parent, dir)
        ret name_error
    }
    let result = syscall(SYS_MKDIRAT, parent.raw, name_address, DIRECTORY_MODE, 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    release_parent(parent, dir)
    ret from_errno(result)
}

fn remove_at(a: *mem.Arena, dir: Dir, relative_path: str, directory: bool) -> err {
    if !relative_path_ok(relative_path) { ret Denied }
    let (parent, name, parent_error) = open_parent(a, dir, relative_path)
    if parent_error != ok { ret parent_error }
    let checkpoint = mem.mark(a)
    let (name_address, name_error) = c_string(a, name)
    if name_error != ok {
        mem.reset(a, checkpoint)
        release_parent(parent, dir)
        ret name_error
    }
    var modifier = 0usize
    if directory { modifier = AT_REMOVEDIR }
    let result = syscall(SYS_UNLINKAT, parent.raw, name_address, modifier, 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    release_parent(parent, dir)
    ret from_errno(result)
}

fn rename_at(a: *mem.Arena, src_dir: Dir, src_path: str, dst_dir: Dir, dst_path: str, overwrite: bool, durable: bool) -> err {
    if !relative_path_ok(src_path) { ret Denied }
    if !relative_path_ok(dst_path) { ret Denied }
    let (src_parent, src_name, src_parent_error) = open_parent(a, src_dir, src_path)
    if src_parent_error != ok { ret src_parent_error }
    let (dst_parent, dst_name, dst_parent_error) = open_parent(a, dst_dir, dst_path)
    if dst_parent_error != ok {
        release_parent(src_parent, src_dir)
        ret dst_parent_error
    }
    let checkpoint = mem.mark(a)
    let (from_address, from_error) = c_string(a, src_name)
    if from_error != ok {
        mem.reset(a, checkpoint)
        release_parent(src_parent, src_dir)
        release_parent(dst_parent, dst_dir)
        ret from_error
    }
    let (to_address, to_error) = c_string(a, dst_name)
    if to_error != ok {
        mem.reset(a, checkpoint)
        release_parent(src_parent, src_dir)
        release_parent(dst_parent, dst_dir)
        ret to_error
    }
    var result = 0isize
    if overwrite {
        result = syscall(SYS_RENAMEAT, src_parent.raw, from_address, dst_parent.raw, to_address, 0usize, 0usize)
    } else {
        result = syscall(SYS_RENAMEATX, src_parent.raw, from_address, dst_parent.raw, to_address, RENAME_EXCL, 0usize)
    }
    var answer = ok
    if result < 0isize { answer = from_errno(result) }
    if answer == ok && durable {
        let flushed = syscall(SYS_FSYNC, dst_parent.raw, 0usize, 0usize, 0usize, 0usize, 0usize)
        if flushed < 0isize { answer = from_errno(flushed) }
        // A cross-directory rename removes an entry from the source parent as
        // well as adding one to the destination parent. Both changes must be
        // persisted before reporting a durable success.
        if answer == ok && src_parent.raw != dst_parent.raw {
            let source_flushed = syscall(SYS_FSYNC, src_parent.raw, 0usize, 0usize, 0usize, 0usize, 0usize)
            if source_flushed < 0isize { answer = from_errno(source_flushed) }
        }
    }
    mem.reset(a, checkpoint)
    release_parent(src_parent, src_dir)
    release_parent(dst_parent, dst_dir)
    ret answer
}

// File mappings (mmap over address space set aside first) and change watches (kqueue) are
// implemented below; e.fs compiles against these types.
type Mapping = resource(mapping_close) struct { raw: usize, address: *u8, len: usize }
type Watch = resource(watch_close) struct { state: *void }
type WatchAction = enum u8 { Added, Removed, Modified, Renamed, Overflow }
type WatchEvent = struct { action: WatchAction, path: str, old_path: str }

const SYS_MMAP: usize = 197usize
const SYS_MUNMAP: usize = 73usize
const SYS_MSYNC: usize = 65usize
const PROT_READ: usize = 1usize
const PROT_WRITE: usize = 2usize
const MAP_SHARED: usize = 1usize
const MAP_FIXED: usize = 16usize
const MS_SYNC: usize = 16usize
const MAPPING_READ_ONLY: usize = 0usize
const MAPPING_WRITABLE: usize = 1usize

// A file mapped shared over address space `reserve` set aside; `offset` must be a multiple of the page
// size (16 KB on Apple Silicon). `raw` records whether it may be written.
fn map_file(f: File, offset: u64, len: usize, writable: bool) -> (Mapping, err) {
    var mapping: Mapping = zero
    if len == 0usize { ret (mapping, Failed) }
    var protection = PROT_READ
    if writable { protection = PROT_READ | PROT_WRITE }
    let (address, reserve_error) = reserve(len)
    if reserve_error != ok { ret (mapping, reserve_error) }
    let placed = syscall(SYS_MMAP, mem.address_of(address), len, protection, MAP_SHARED | MAP_FIXED, f.raw, usize(offset))
    if placed < 0isize {
        let unused = syscall(SYS_MUNMAP, mem.address_of(address), len, 0usize, 0usize, 0usize, 0usize)
        ret (mapping, from_errno(placed))
    }
    mapping.raw = MAPPING_READ_ONLY
    if writable { mapping.raw = MAPPING_WRITABLE }
    mapping.address = address
    mapping.len = len
    ret (mapping, ok)
}

// The other half of `reserve`: the pages given back.
fn release(p: *u8, n: usize) -> err {
    ret from_errno(syscall(SYS_MUNMAP, mem.address_of(p), n, 0usize, 0usize, 0usize, 0usize))
}

fn mapping_region(m: Mapping) -> []u8 {
    var region: mem.Arena = zero
    region.base = m.address
    region.cap = m.len
    region.off = 0usize
    ret mem.view(&region, 0usize, m.len)
}

fn mapping_bytes(m: Mapping) -> []const u8 {
    ret mapping_region(m)
}

// A mapping opened for reading refuses rather than handing back a slice whose first write
// would fault.
fn mapping_bytes_mut(m: Mapping) -> ([]u8, err) {
    var nothing: []u8 = zero
    if m.raw != MAPPING_WRITABLE { ret (nothing, Unsupported) }
    ret (mapping_region(m), ok)
}

fn mapping_flush(m: Mapping) -> err {
    ret from_errno(syscall(SYS_MSYNC, mem.address_of(m.address), m.len, MS_SYNC, 0usize, 0usize, 0usize))
}

fn mapping_close(m: own Mapping) -> err {
    ret from_errno_cleanup(syscall(SYS_MUNMAP, mem.address_of(m.address), m.len, 0usize, 0usize, 0usize, 0usize))
}

// Change watches are kqueue's. A vnode event wakes the wait but names nothing, so a watch keeps
// a snapshot of the directory -- each entry's name, inode, size and modification time -- and a
// wake is a rescan and a diff against it: a new name is Added, a missing one Removed, a changed
// size or time Modified. Every entry, and the directory, is registered for vnode events so a
// change to a file's contents wakes the wait too, not only a change to the listing.
// ponytail: at most WATCH_ENTRIES (and 64 directories to descend into) are tracked; a larger
// tree is watched for its first ones, breadth first.
const SYS_KQUEUE: usize = 362usize
const SYS_KEVENT: usize = 363usize
const EVFILT_VNODE: i16 = -4i16
const EV_ADD_CLEAR: u16 = 33u16
const NOTE_ALL_VNODE: u32 = 63u32
const O_EVTONLY: usize = 32768usize
const O_SYMLINK: usize = 2097152usize
const WATCH_ENTRIES: usize = 256usize
const WATCH_NAME: usize = 256usize

// `struct kevent`, 32 bytes: the identifier (a descriptor), the filter, the flags, the filter's
// flags, its data, and the caller's word.
type Kevent = struct { ident: u64, filter: i16, flags: u16, fflags: u32, data: i64, udata: u64 }
type Snapshot = struct { name: [256]u8, name_length: usize, inode: u64, size: u64, modified_ns: i64, descriptor: isize, live: bool, directory: bool }
type WatchState = struct { queue: usize, directory: usize, base: str, recursive: bool, entries: [256]Snapshot, found: [256]bool }

fn snapshot_has(entry: *const Snapshot, name: str) -> bool {
    if !entry.live || entry.name_length != name.len { ret false }
    var at = 0usize
    while at < name.len {
        if entry.name[at] != name[at] { ret false }
        at += 1usize
    }
    ret true
}

fn snapshot_find(state: *WatchState, name: str) -> isize {
    var at = 0usize
    while at < WATCH_ENTRIES {
        if snapshot_has(&state.entries[at], name) { ret isize(at) }
        at += 1usize
    }
    ret -1isize
}

fn snapshot_free(state: *WatchState) -> isize {
    var at = 0usize
    while at < WATCH_ENTRIES {
        if !state.entries[at].live { ret isize(at) }
        at += 1usize
    }
    ret -1isize
}

// A descriptor opened only to be watched, registered on the queue for every vnode event;
// -1 when it could not be had, in which case the entry is still diffed but cannot wake a wait.
fn watch_register(a: *mem.Arena, state: *WatchState, full: str) -> isize {
    let checkpoint = mem.mark(a)
    let (path_address, path_error) = c_string(a, full)
    if path_error != ok {
        mem.reset(a, checkpoint)
        ret -1isize
    }
    let descriptor = syscall(SYS_OPEN, path_address, O_RDONLY | O_EVTONLY | O_SYMLINK | O_CLOEXEC, 0usize, 0usize, 0usize, 0usize)
    mem.reset(a, checkpoint)
    if descriptor < 0isize { ret -1isize }
    var change: Kevent = zero
    change.ident = u64(descriptor)
    change.filter = EVFILT_VNODE
    change.flags = EV_ADD_CLEAR
    change.fflags = NOTE_ALL_VNODE
    let added = syscall(SYS_KEVENT, state.queue, mem.address_of(&change), 1usize, 0usize, 0usize, 0usize)
    if added < 0isize {
        let closed = syscall(SYS_CLOSE, usize(descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret -1isize
    }
    ret descriptor
}

// The watched directory and a name joined, in the arena.
fn watch_path(a: *mem.Arena, base: str, name: str) -> (str, err) {
    let (bytes, allocation_error) = mem.alloc[u8](a, base.len + 1usize + name.len)
    if allocation_error != ok { ret ("", OutOfMemory) }
    var at = 0usize
    while at < base.len {
        bytes[at] = base[at]
        at += 1usize
    }
    if at != 0usize && bytes[at - 1usize] != 47u8 {
        bytes[at] = 47u8
        at += 1usize
    }
    var offset = 0usize
    while offset < name.len {
        bytes[at + offset] = name[offset]
        offset += 1usize
    }
    ret (bytes[0usize..at + name.len], ok)
}

// The entries to watch, each by its path relative to the watched directory: its direct children,
// and with `recursive` the children of every directory found, breadth first, up to WATCH_ENTRIES
// entries and WATCH_QUEUE directories. A directory that goes away between being found and
// being read is skipped; the top one failing is the caller's error.
const WATCH_QUEUE: usize = 64usize

fn watch_collect(a: *mem.Arena, base: str, recursive: bool) -> ([]DirEntry, bool, err) {
    var none: []DirEntry = zero
    let (out, out_error) = mem.alloc[DirEntry](a, WATCH_ENTRIES)
    if out_error != ok { ret (none, false, OutOfMemory) }
    let (queue, queue_error) = mem.alloc[str](a, WATCH_QUEUE)
    if queue_error != ok { ret (none, false, OutOfMemory) }
    queue[0usize] = ""
    var head = 0usize
    var tail = 1usize
    var count = 0usize
    var truncated = false
    while head < tail && count < WATCH_ENTRIES {
        let relative = queue[head]
        head += 1usize
        var directory = base
        if relative.len != 0usize {
            let (joined, join_error) = watch_path(a, base, relative)
            if join_error != ok { ret (none, false, join_error) }
            directory = joined
        }
        let (listing, listing_error) = readdir(a, directory)
        if listing_error != ok {
            if head == 1usize { ret (none, false, listing_error) }
            // A nested directory that vanished (ENOENT) is skipped, as the rescan drops
            // it; any other failure (permission, I/O) is reported so the incomplete
            // listing is not diffed into false Removed events for live descendants.
            if listing_error == NotFound { continue }
            ret (none, false, listing_error)
        }
        var at = 0usize
        while at < listing.len && count < WATCH_ENTRIES {
            var name = listing[at].name
            if relative.len != 0usize {
                let (nested, nested_error) = watch_path(a, relative, name)
                if nested_error != ok { ret (none, false, nested_error) }
                name = nested
            }
            out[count] = DirEntry { name: name, kind: listing[at].kind }
            count += 1usize
            if recursive && listing[at].kind == .Dir {
                if tail < WATCH_QUEUE {
                    queue[tail] = name
                    tail += 1usize
                } else {
                    truncated = true
                }
            }
            at += 1usize
        }
        if at < listing.len { truncated = true }
    }
    if head < tail { truncated = true }
    ret (out[0usize..count], truncated, ok)
}

fn watch_open(a: *mem.Arena, path: str, recursive: bool) -> (Watch, err) {
    var watch: Watch = zero
    let queue = syscall(SYS_KQUEUE, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize)
    if queue < 0isize { ret (watch, from_errno(queue)) }
    let (holder, holder_error) = mem.alloc[WatchState](a, 1usize)
    if holder_error != ok {
        let closed = syscall(SYS_CLOSE, usize(queue), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret (watch, OutOfMemory)
    }
    let state = &holder[0usize]
    // `mem.alloc` hands back memory as it was, so the snapshot is cleared here.
    var clear = 0usize
    while clear < WATCH_ENTRIES {
        state.entries[clear].live = false
        state.entries[clear].name_length = 0usize
        state.entries[clear].descriptor = -1isize
        state.found[clear] = false
        clear += 1usize
    }
    // A directory that is not there, or is not one, is the caller's answer and not a failed registration.
    let (probe, probe_error) = readdir(a, path)
    if probe_error != ok {
        let closed = syscall(SYS_CLOSE, usize(queue), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret (watch, probe_error)
    }
    state.queue = usize(queue)
    state.base = path
    state.recursive = recursive
    // The directory itself, so a name added or removed wakes the wait.
    let directory = watch_register(a, state, path)
    if directory < 0isize {
        let closed = syscall(SYS_CLOSE, usize(queue), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret (watch, Failed)
    }
    state.directory = usize(directory)
    // The first snapshot: what is there now is not news.
    let (listing, truncated_first, listing_error) = watch_collect(a, path, recursive)
    let _ = truncated_first
    if listing_error != ok {
        let closed = syscall(SYS_CLOSE, usize(queue), 0usize, 0usize, 0usize, 0usize, 0usize)
        let closed_directory = syscall(SYS_CLOSE, usize(directory), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret (watch, listing_error)
    }
    var at = 0usize
    while at < listing.len {
        let slot = snapshot_free(state)
        if slot < 0isize { break }
        let name = listing[at].name
        if name.len < WATCH_NAME {
            let (full, full_error) = watch_path(a, path, name)
            if full_error == ok {
                let (info, info_error) = lstat(a, full)
                if info_error == ok {
                    var entry = &state.entries[usize(slot)]
                    var letter = 0usize
                    while letter < name.len {
                        entry.name[letter] = name[letter]
                        letter += 1usize
                    }
                    entry.name_length = name.len
                    entry.inode = info.file_id
                    entry.size = info.size
                    entry.modified_ns = info.modified_ns
                    entry.directory = info.kind == .Dir
                    entry.descriptor = watch_register(a, state, full)
                    entry.live = true
                }
            }
        }
        at += 1usize
    }
    watch.state = mem.cast[*void](state)
    ret (watch, ok)
}

// The next changes, waiting for one if there are none: a rescan first, since a change may have
// landed since the last, then the kqueue until something moves. At most `events.len` are
// reported at a time; the snapshot is updated only for those, so the rest are found again.
fn watch_read(a: *mem.Arena, w: Watch, events: []WatchEvent) -> (usize, err) {
    let state = mem.cast[*WatchState](w.state)
    if events.len == 0usize { ret (0usize, ok) }
    while true {
        let checkpoint = mem.mark(a)
        let (listing, truncated, listing_error) = watch_collect(a, state.base, state.recursive)
        if listing_error != ok {
            mem.reset(a, checkpoint)
            ret (0usize, listing_error)
        }
        // Names seen this scan are marked; whatever stays unmarked in the snapshot is gone.
        var mark = 0usize
        while mark < WATCH_ENTRIES {
            state.found[mark] = false
            mark += 1usize
        }
        var produced = 0usize
        var at = 0usize
        while at < listing.len && produced < events.len {
            let name = listing[at].name
            at += 1usize
            if name.len >= WATCH_NAME { continue }
            let slot = snapshot_find(state, name)
            let (full, full_error) = watch_path(a, state.base, name)
            if full_error != ok { ret (produced, full_error) }
            let (info, info_error) = lstat(a, full)
            if info_error != ok { continue }
            if slot < 0isize {
                let free = snapshot_free(state)
                if free < 0isize { continue }
                var entry = &state.entries[usize(free)]
                var letter = 0usize
                while letter < name.len {
                    entry.name[letter] = name[letter]
                    letter += 1usize
                }
                entry.name_length = name.len
                entry.inode = info.file_id
                entry.size = info.size
                entry.modified_ns = info.modified_ns
                entry.directory = info.kind == .Dir
                entry.descriptor = watch_register(a, state, full)
                entry.live = true
                state.found[usize(free)] = true
                var added: WatchEvent = zero
                added.action = .Added
                added.path = full
                events[produced] = added
                produced += 1usize
            } else {
                state.found[usize(slot)] = true
                var entry = &state.entries[usize(slot)]
                if entry.inode != info.file_id || entry.size != info.size || entry.modified_ns != info.modified_ns {
                    if entry.inode != info.file_id {
                        // A rename-over changes what this name denotes. The old descriptor
                        // remains attached to the removed vnode, so replace its registration
                        // before relying on later content writes to wake this watch.
                        if entry.descriptor >= 0isize {
                            let closed = syscall(SYS_CLOSE, usize(entry.descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
                        }
                        entry.descriptor = watch_register(a, state, full)
                    }
                    entry.inode = info.file_id
                    entry.size = info.size
                    entry.modified_ns = info.modified_ns
                    entry.directory = info.kind == .Dir
                    // A directory's own time moves with its listing, which is reported as the
                    // names that came and went and not as the directory changing.
                    if !entry.directory {
                        var changed: WatchEvent = zero
                        changed.action = .Modified
                        changed.path = full
                        events[produced] = changed
                        produced += 1usize
                    }
                }
            }
        }
        // The names that are gone, when every name has been looked at and room is left.
        if at >= listing.len {
            var gone = 0usize
            while gone < WATCH_ENTRIES && produced < events.len {
                var entry = &state.entries[gone]
                if entry.live && !state.found[gone] {
                    let (full, full_error) = watch_path(a, state.base, entry.name[0usize..entry.name_length])
                    if full_error != ok { ret (produced, full_error) }
                    if entry.descriptor >= 0isize {
                        let closed = syscall(SYS_CLOSE, usize(entry.descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
                    }
                    entry.live = false
                    var removed: WatchEvent = zero
                    removed.action = .Removed
                    removed.path = full
                    events[produced] = removed
                    produced += 1usize
                }
                gone += 1usize
            }
        }
        // The snapshot cannot cover everything: say so instead of blocking on an untracked path (#1585).
        if truncated && produced < events.len {
            var overflow: WatchEvent = zero
            overflow.action = .Overflow
            overflow.path = state.base
            events[produced] = overflow
            produced += 1usize
        }
        if produced != 0usize { ret (produced, ok) }
        mem.reset(a, checkpoint)
        // Nothing changed: wait for the kernel to say something did.
        var arrived: Kevent = zero
        let waited = syscall(SYS_KEVENT, state.queue, 0usize, 0usize, mem.address_of(&arrived), 1usize, 0usize)
        if waited < 0isize && waited != -4isize { ret (0usize, from_errno(waited)) }
    }
    ret (0usize, ok)
}

fn watch_close(w: own Watch) -> err {
    let state = mem.cast[*WatchState](w.state)
    var at = 0usize
    while at < WATCH_ENTRIES {
        if state.entries[at].live && state.entries[at].descriptor >= 0isize {
            let closed = syscall(SYS_CLOSE, usize(state.entries[at].descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
        }
        at += 1usize
    }
    let closed_directory = syscall(SYS_CLOSE, state.directory, 0usize, 0usize, 0usize, 0usize, 0usize)
    ret from_errno_cleanup(syscall(SYS_CLOSE, state.queue, 0usize, 0usize, 0usize, 0usize, 0usize))
}

// ---------------------------------------------------------------- environment and processes

const SYS_PIPE: usize = 42usize
const SYS_DUP: usize = 41usize
const SYS_KILL: usize = 37usize
const SYS_WAIT4: usize = 7usize
const SYS_POLL: usize = 230usize
const SIGKILL: usize = 9usize
const SIGTERM: usize = 15usize
const SPAWN_LIST_MAX: usize = 1024usize
const EXEC_FAILED: usize = 127usize
const POSIX_SPAWN_SETPGROUP: i16 = 2i16
const POSIX_SPAWN_CLOEXEC_DEFAULT: i16 = 16384i16

type ProcUsage = struct { exit_code: i32, peak_memory: usize }
type SpawnOptions = struct { argv: []const str, env: []const str, inherit_env: bool, cwd: str, stdio: Stdio }
type ProcGroup = resource(proc_group_close) struct { raw: usize }
// `struct rusage`: two `timeval`s and then fourteen longs, of which `ru_maxrss` is the first
// -- bytes on macOS.
type Rusage = struct { words: [18]i64 }

// One NAME=VALUE record at a time. The name has to match to its whole length and end at the
// `=`, or a lookup of `PAT` would be answered by `PATH`.
fn environment_value(block: str, name: str) -> (str, bool) {
    var at = 0usize
    while at < block.len {
        var end = at
        while end < block.len && block[end] != 0u8 { end = end + 1usize }
        if end > at + name.len && block[at + name.len] == 61u8 {
            var matched = true
            var offset = 0usize
            while offset < name.len {
                if block[at + offset] != name[offset] { matched = false }
                offset += 1usize
            }
            if matched { ret (block[at + name.len + 1usize..end], true) }
        }
        at = end + 1usize
    }
    ret ("", false)
}

// The environment the process was started with. Nothing in this language changes an
// environment, so the block the entry saved is the whole truth.
fn env(a: *mem.Arena, name: str) -> (str, err) {
    let (block, block_error) = env_block(a)
    if block_error != ok { ret ("", block_error) }
    let (value, found) = environment_value(block, name)
    if !found { ret ("", NotFound) }
    ret (value, ok)
}

fn c_string_vector(a: *mem.Arena, items: []const str) -> (usize, err) {
    if items.len >= SPAWN_LIST_MAX { ret (0usize, Failed) }
    let (vector, vector_error) = mem.alloc[usize](a, items.len + 1usize)
    if vector_error != ok { ret (0usize, OutOfMemory) }
    var at = 0usize
    while at < items.len {
        let (address, address_error) = c_string(a, items[at])
        if address_error != ok { ret (0usize, address_error) }
        vector[at] = address
        at += 1usize
    }
    vector[items.len] = 0usize
    ret (mem.address_of(&vector[0usize]), ok)
}

fn entry_name(entry: str) -> str {
    var at = 0usize
    while at < entry.len {
        if entry[at] == 61u8 { ret entry[0usize..at] }
        at += 1usize
    }
    ret entry
}

fn same_bytes(left: str, right: str) -> bool {
    if left.len != right.len { ret false }
    var at = 0usize
    while at < left.len {
        if left[at] != right[at] { ret false }
        at += 1usize
    }
    ret true
}

fn overridden(entry: str, additions: []const str) -> bool {
    let name = entry_name(entry)
    var at = 0usize
    while at < additions.len {
        if same_bytes(name, entry_name(additions[at])) { ret true }
        at += 1usize
    }
    ret false
}

// The parent's environment with the caller's entries laid over it: a record the caller also
// sets is dropped in favour of theirs.
fn environment_vector(a: *mem.Arena, additions: []const str) -> (usize, err) {
    if additions.len >= SPAWN_LIST_MAX { ret (0usize, Failed) }
    let (block, block_error) = env_block(a)
    if block_error != ok { ret (0usize, block_error) }
    let (vector, vector_error) = mem.alloc[usize](a, SPAWN_LIST_MAX)
    if vector_error != ok { ret (0usize, OutOfMemory) }
    var count = 0usize
    var at = 0usize
    while at < block.len {
        var end = at
        while end < block.len && block[end] != 0u8 { end = end + 1usize }
        if end > at && !overridden(block[at..end], additions) {
            // Leave one pointer for the terminator. Refusing a too-large inherited
            // environment is safer than silently dropping its trailing variables.
            if count + additions.len + 1usize >= SPAWN_LIST_MAX { ret (0usize, Failed) }
            vector[count] = mem.address_of(&block[at])
            count += 1usize
        }
        at = end + 1usize
    }
    var added = 0usize
    while added < additions.len {
        let (address, address_error) = c_string(a, additions[added])
        if address_error != ok { ret (0usize, address_error) }
        vector[count] = address
        count += 1usize
        added += 1usize
    }
    vector[count] = 0usize
    ret (mem.address_of(&vector[0usize]), ok)
}

// `posix_spawn_file_actions_t` and `posix_spawnattr_t` are both `void *` in spawn.h, so a
// word is their opaque storage. The file actions run in the child between creation and exec;
// neither the caller's cwd nor its descriptors have to be changed while another thread starts.
@import("c", "posix_spawn")
extern fn raw_posix_spawn(pid: *i32, program: usize, actions: *const usize, attributes: *const usize, argv: usize, envp: usize) -> i32

@import("c", "posix_spawn_file_actions_init")
extern fn raw_spawn_actions_init(actions: *usize) -> i32

@import("c", "posix_spawn_file_actions_destroy")
extern fn raw_spawn_actions_destroy(actions: *usize) -> i32

@import("c", "posix_spawn_file_actions_adddup2")
extern fn raw_spawn_actions_dup2(actions: *usize, source: i32, destination: i32) -> i32

@import("c", "posix_spawn_file_actions_addinherit_np")
extern fn raw_spawn_actions_inherit(actions: *usize, descriptor: i32) -> i32

// `addchdir_np` has been in macOS since 10.15, before this target's 11.0 deployment floor.
@import("c", "posix_spawn_file_actions_addchdir_np")
extern fn raw_spawn_actions_chdir(actions: *usize, directory: usize) -> i32

@import("c", "posix_spawnattr_init")
extern fn raw_spawn_attributes_init(attributes: *usize) -> i32

@import("c", "posix_spawnattr_destroy")
extern fn raw_spawn_attributes_destroy(attributes: *usize) -> i32

@import("c", "posix_spawnattr_setflags")
extern fn raw_spawn_attributes_flags(attributes: *usize, flags: i16) -> i32

@import("c", "posix_spawnattr_setpgroup")
extern fn raw_spawn_attributes_pgroup(attributes: *usize, group: i32) -> i32

// libSystem's posix_spawn family returns a positive errno directly, unlike the syscall shim.
fn from_spawn_status(status: i32) -> err {
    if status == 0i32 { ret ok }
    ret from_errno(0isize - isize(status))
}

fn spawn_with_options(a: *mem.Arena, options: SpawnOptions) -> (Proc, err) {
    let (child, spawn_error) = spawn_inner(a, options, false)
    ret (child, spawn_error)
}

fn spawn_inner(a: *mem.Arena, options: SpawnOptions, grouped: bool) -> (Proc, err) {
    var child: Proc = zero
    if options.argv.len == 0usize { ret (child, Failed) }
    let (program, program_error) = c_string(a, options.argv[0usize])
    if program_error != ok { ret (child, program_error) }
    let (argv, argv_error) = c_string_vector(a, options.argv)
    if argv_error != ok { ret (child, argv_error) }
    var envp = 0usize
    if options.inherit_env {
        let (inherited, inherited_error) = environment_vector(a, options.env)
        if inherited_error != ok { ret (child, inherited_error) }
        envp = inherited
    } else {
        let (own_vector, own_error) = c_string_vector(a, options.env)
        if own_error != ok { ret (child, own_error) }
        envp = own_vector
    }
    var directory = 0usize
    if options.cwd.len != 0usize {
        let (directory_address, directory_error) = c_string(a, options.cwd)
        if directory_error != ok { ret (child, directory_error) }
        directory = directory_address
    }

    var actions = 0usize
    let actions_init = raw_spawn_actions_init(&actions)
    if actions_init != 0i32 { ret (child, from_spawn_status(actions_init)) }
    if directory != 0usize {
        let changed = raw_spawn_actions_chdir(&actions, directory)
        if changed != 0i32 {
            let failure = from_spawn_status(changed)
            let ignored = raw_spawn_actions_destroy(&actions)
            ret (child, failure)
        }
    }
    var slot = 0usize
    while slot < 3usize {
        let wanted = stdio_raw(options.stdio, slot)
        // CLOEXEC_DEFAULT makes file actions the child's descriptor allowlist. Preserve an
        // untouched standard descriptor only when it was inheritable before this spawn.
        if wanted != 0usize && wanted != slot {
            let bound = raw_spawn_actions_dup2(&actions, i32(wanted), i32(slot))
            if bound != 0i32 {
                let failure = from_spawn_status(bound)
                let ignored = raw_spawn_actions_destroy(&actions)
                ret (child, failure)
            }
        } else {
            let descriptor_flags = syscall(SYS_FCNTL, slot, F_GETFD, 0usize, 0usize, 0usize, 0usize)
            if descriptor_flags < 0isize {
                // A closed standard descriptor stays closed, as it did before CLOEXEC_DEFAULT.
                if descriptor_flags != -9isize {
                    let failure = from_errno(descriptor_flags)
                    let ignored = raw_spawn_actions_destroy(&actions)
                    ret (child, failure)
                }
            } else if usize(descriptor_flags) & FD_CLOEXEC == 0usize {
                let inherit_result = raw_spawn_actions_inherit(&actions, i32(slot))
                if inherit_result != 0i32 {
                    let failure = from_spawn_status(inherit_result)
                    let ignored = raw_spawn_actions_destroy(&actions)
                    ret (child, failure)
                }
            }
        }
        slot += 1usize
    }

    var inherit_at = 0usize
    while inherit_at < options.stdio.inherit.len {
        let handle = options.stdio.inherit[inherit_at]
        let inherit_result = raw_spawn_actions_inherit(&actions, i32(handle.raw))
        if inherit_result != 0i32 {
            let failure = from_spawn_status(inherit_result)
            let ignored = raw_spawn_actions_destroy(&actions)
            ret (child, failure)
        }
        inherit_at += 1usize
    }

    var attributes = 0usize
    let attributes_init = raw_spawn_attributes_init(&attributes)
    if attributes_init != 0i32 {
        let failure = from_spawn_status(attributes_init)
        let ignored = raw_spawn_actions_destroy(&actions)
        ret (child, failure)
    }
    var spawn_flags = POSIX_SPAWN_CLOEXEC_DEFAULT
    if grouped { spawn_flags = spawn_flags | POSIX_SPAWN_SETPGROUP }
    let flags = raw_spawn_attributes_flags(&attributes, spawn_flags)
    if flags != 0i32 {
        let failure = from_spawn_status(flags)
        let ignored_attributes = raw_spawn_attributes_destroy(&attributes)
        let ignored_actions = raw_spawn_actions_destroy(&actions)
        ret (child, failure)
    }
    if grouped {
        let group = raw_spawn_attributes_pgroup(&attributes, 0i32)
        if group != 0i32 {
            let failure = from_spawn_status(group)
            let ignored_attributes = raw_spawn_attributes_destroy(&attributes)
            let ignored_actions = raw_spawn_actions_destroy(&actions)
            ret (child, failure)
        }
    }

    var pid: i32 = 0i32
    let result = raw_posix_spawn(&pid, program, &actions, &attributes, argv, envp)
    let ignored_attributes = raw_spawn_attributes_destroy(&attributes)
    let ignored_actions = raw_spawn_actions_destroy(&actions)
    if result != 0i32 { ret (child, from_spawn_status(result)) }
    child.raw = usize(pid)
    ret (child, ok)
}

fn stdio_raw(stdio: Stdio, slot: usize) -> usize {
    if slot == 0usize { ret stdio.stdin.raw }
    if slot == 1usize { ret stdio.stdout.raw }
    ret stdio.stderr.raw
}

// `wait`, and what the child's peak was: `wait4` hands both back at once.
@unsafe
fn wait_usage(p: own Proc) -> (ProcUsage, err) {
    var usage: ProcUsage = zero
    usage.exit_code = -1i32
    var status = 0u32
    var used: Rusage = zero
    let result = syscall(SYS_WAIT4, p.raw, mem.address_of(&status), 0usize, mem.address_of(&used), 0usize, 0usize)
    if result < 0isize { ret (usage, from_errno(result)) }
    if status & 127u32 == 0u32 {
        usage.exit_code = i32((status >> 8u32) & 255u32)
    } else {
        usage.exit_code = i32(128u32 + (status & 127u32))
    }
    usage.peak_memory = usize(used.words[4usize])
    ret (usage, ok)
}

// getrusage(RUSAGE_SELF): `ru_maxrss` is the fifth word, and bytes here where Linux counts kilobytes.
fn peak_memory() -> (usize, err) {
    var usage: Rusage = zero
    let result = syscall(117usize, 0usize, mem.address_of(&usage), 0usize, 0usize, 0usize, 0usize)
    if result < 0isize { ret (0usize, from_errno(result)) }
    ret (usize(usage.words[4usize]), ok)
}

// SIGKILL, so this is not a request.
fn kill(p: Proc) -> err {
    ret from_errno(syscall(SYS_KILL, p.raw, SIGKILL, 0usize, 0usize, 0usize, 0usize))
}

// pipe(2) answers with two descriptors; the runtime's syscall stores them to the slots the
// first argument names. macOS has no pipe2, so fcntl marks them after creation. Spawn attributes
// use CLOEXEC_DEFAULT so a concurrent posix_spawn cannot inherit either descriptor in that window.
fn pipe() -> (File, File, err) {
    var reading: File = zero
    var writing: File = zero
    var pair: [2]i32 = zero
    let result = syscall(SYS_PIPE, mem.address_of(&pair[0usize]), 0usize, 0usize, 0usize, 0usize, 0usize)
    if result < 0isize { ret (reading, writing, from_errno(result)) }
    reading.raw = usize(pair[0usize])
    writing.raw = usize(pair[1usize])
    let marked_read = syscall(SYS_FCNTL, reading.raw, F_SETFD, 1usize, 0usize, 0usize, 0usize)
    if marked_read < 0isize {
        let failure = from_errno(marked_read)
        let ignored_read = syscall(SYS_CLOSE, reading.raw, 0usize, 0usize, 0usize, 0usize, 0usize)
        let ignored_write = syscall(SYS_CLOSE, writing.raw, 0usize, 0usize, 0usize, 0usize, 0usize)
        reading.raw = 0usize
        writing.raw = 0usize
        ret (reading, writing, failure)
    }
    let marked_write = syscall(SYS_FCNTL, writing.raw, F_SETFD, 1usize, 0usize, 0usize, 0usize)
    if marked_write < 0isize {
        let failure = from_errno(marked_write)
        let ignored_read = syscall(SYS_CLOSE, reading.raw, 0usize, 0usize, 0usize, 0usize, 0usize)
        let ignored_write = syscall(SYS_CLOSE, writing.raw, 0usize, 0usize, 0usize, 0usize, 0usize)
        reading.raw = 0usize
        writing.raw = 0usize
        ret (reading, writing, failure)
    }
    ret (reading, writing, ok)
}

// A read that does not wait: poll for zero time, then read.
fn pipe_read(f: File, buffer: []u8) -> (usize, err) {
    if buffer.len == 0usize { ret (0usize, ok) }
    var descriptor: [2]u32 = zero
    descriptor[0usize] = u32(f.raw)
    descriptor[1usize] = 1u32
    let ready = syscall(SYS_POLL, mem.address_of(&descriptor[0usize]), 1usize, 0usize, 0usize, 0usize, 0usize)
    if ready < 0isize { ret (0usize, from_errno(ready)) }
    if ready == 0isize { ret (0usize, WouldBlock) }
    let taken = syscall(3usize, f.raw, mem.address_of(&buffer[0usize]), buffer.len, 0usize, 0usize, 0usize)
    if taken < 0isize { ret (0usize, from_errno(taken)) }
    ret (usize(taken), ok)
}

fn dup(f: File) -> (File, err) {
    var second: File = zero
    let result = syscall(SYS_DUP, f.raw, 0usize, 0usize, 0usize, 0usize, 0usize)
    if result < 0isize { ret (second, from_errno(result)) }
    second.raw = usize(result)
    ret (second, ok)
}

// The group is the child's own and its identifier is the child's pid. Containment is what the
// host gives and no more: a descendant that starts a group of its own leaves it.
fn proc_group_spawn(a: *mem.Arena, options: SpawnOptions) -> (ProcGroup, Proc, err) {
    var group: ProcGroup = zero
    let (child, spawn_error) = spawn_inner(a, options, true)
    if spawn_error != ok { ret (group, child, spawn_error) }
    group.raw = child.raw
    ret (group, child, ok)
}

// A negative pid is the whole group, which is what killpg is.
fn proc_group_terminate(group: ProcGroup, force: bool) -> err {
    var number = SIGTERM
    if force { number = SIGKILL }
    let negated = 0usize -% group.raw
    let result = syscall(SYS_KILL, negated, number, 0usize, 0usize, 0usize, 0usize)
    // ESRCH: the group is already empty, which is what termination was after.
    if result == -3isize { ret ok }
    ret from_errno(result)
}

// A group identifier is not a handle here, so there is nothing to give back.
fn proc_group_close(group: own ProcGroup) -> err { ret ok }

// ---------------------------------------------------------------- libraries, signals, the executable

// libSystem's loader. The name is passed as it was given, as `@import` takes one: nothing is
// added to it, so "libvulkan.dylib" and "/usr/lib/libz.dylib" both work.
type Lib = resource(dlclose) struct { raw: usize }

@import("c", "dlopen")
extern fn raw_dlopen(name: usize, flags: i32) -> usize

@import("c", "dlsym")
extern fn raw_dlsym(handle: usize, symbol: usize) -> usize

@import("c", "dlclose")
extern fn raw_dlclose(handle: usize) -> i32

@import("c", "_NSGetExecutablePath")
extern fn raw_executable_path(buffer: usize, size: usize) -> i32

@import("c", "sigaction")
extern fn raw_sigaction(number: i32, action: usize, previous: usize) -> i32

const RTLD_NOW: i32 = 2i32

fn c_string_bytes(a: *mem.Arena, text: str) -> ([]u8, err) {
    var nothing: []u8 = zero
    let (buffer, allocation_error) = mem.alloc[u8](a, text.len + 1usize)
    if allocation_error != ok { ret (nothing, OutOfMemory) }
    var at = 0usize
    while at < text.len {
        buffer[at] = text[at]
        at += 1usize
    }
    buffer[text.len] = 0u8
    ret (buffer, ok)
}

fn dlopen(a: *mem.Arena, name: str) -> (Lib, err) {
    var library: Lib = zero
    if name.len == 0usize { ret (library, NotFound) }
    let (bytes, bytes_error) = c_string_bytes(a, name)
    if bytes_error != ok { ret (library, bytes_error) }
    let handle = raw_dlopen(mem.address_of(&bytes[0usize]), RTLD_NOW)
    // `dlerror` says why, and there is nowhere to keep it: a name that will not load is
    // reported as one that was not found.
    if handle == 0usize { ret (library, NotFound) }
    library.raw = handle
    ret (library, ok)
}

fn dl_lookup(a: *mem.Arena, l: Lib, sym: str) -> (usize, err) {
    if sym.len == 0usize { ret (0usize, NotFound) }
    let (bytes, bytes_error) = c_string_bytes(a, sym)
    if bytes_error != ok { ret (0usize, bytes_error) }
    let address = raw_dlsym(l.raw, mem.address_of(&bytes[0usize]))
    if address == 0usize { ret (0usize, NotFound) }
    ret (address, ok)
}

fn dlclose(l: own Lib) -> err {
    if raw_dlclose(l.raw) != 0i32 { ret Failed }
    ret ok
}

// The path of the running image, from dyld, made canonical: `_NSGetExecutablePath` answers
// the path the process was started by, which may be relative or run through a link.
fn executable_path(a: *mem.Arena) -> (str, err) {
    var capacity = 1024usize
    while capacity <= 65536usize {
        let (buffer, allocation_error) = mem.alloc[u8](a, capacity)
        if allocation_error != ok { ret ("", OutOfMemory) }
        var size = u32(capacity)
        let answer = raw_executable_path(mem.address_of(&buffer[0usize]), mem.address_of(&size))
        if answer == 0i32 {
            var length = 0usize
            while length < capacity && buffer[length] != 0u8 { length += 1usize }
            let (resolved, resolve_error) = canonical(a, buffer[0usize..length])
            ret (resolved, resolve_error)
        }
        // A negative answer is the size it needed.
        capacity = capacity * 2usize
    }
    ret ("", Failed)
}

// The six signals the fence names, handled through libSystem's sigaction (which brings its own
// return trampoline, unlike the raw call). The numbers are the same on Darwin as on Linux for
// these six.
type Signal = enum u8 { Interrupt, Terminate, Abort, SegmentFault, FloatingPoint, Illegal }

// The caller's handler as bits, which is the only way to keep one in a table: a slot is a
// `usize` and a function is not.
type SignalHandler = union { function: fn(Signal), bits: usize }
type SignalEntry = union { function: fn(i32, usize, usize), bits: usize }

// `struct sigaction` on Darwin: the handler, the mask (32 bits) and the flags.
type DarwinSigAction = struct { handler: usize, mask: u32, flags: i32 }

const SA_SIGINFO: i32 = 64i32
const SIGINT: usize = 2usize
const SIGILL: usize = 4usize
const SIGABRT: usize = 6usize
const SIGFPE: usize = 8usize
const SIGSEGV: usize = 11usize
const SYS_GETPID: usize = 20usize

var signal_slot: [6]usize

fn signal_number(which: Signal) -> usize {
    if which == .Interrupt { ret SIGINT }
    if which == .Terminate { ret SIGTERM }
    if which == .Abort { ret SIGABRT }
    if which == .SegmentFault { ret SIGSEGV }
    if which == .FloatingPoint { ret SIGFPE }
    ret SIGILL
}

fn signal_index(which: Signal) -> usize {
    if which == .Interrupt { ret 0usize }
    if which == .Terminate { ret 1usize }
    if which == .Abort { ret 2usize }
    if which == .SegmentFault { ret 3usize }
    if which == .FloatingPoint { ret 4usize }
    ret 5usize
}

fn signal_of_number(number: i32) -> (Signal, bool) {
    var which: Signal = .Interrupt
    if number == 2i32 { ret (which, true) }
    which = .Terminate
    if number == 15i32 { ret (which, true) }
    which = .Abort
    if number == 6i32 { ret (which, true) }
    which = .SegmentFault
    if number == 11i32 { ret (which, true) }
    which = .FloatingPoint
    if number == 8i32 { ret (which, true) }
    which = .Illegal
    if number == 4i32 { ret (which, true) }
    ret (which, false)
}

fn signal_dispatch(which: Signal) {
    let bits = signal_slot[signal_index(which)]
    if bits == 0usize { ret }
    var entry: SignalHandler = zero
    entry.bits = bits
    entry.function(which)
}

// What the system enters, in the C convention it calls with; SA_SIGINFO makes it three
// arguments, of which only the number is read.
@cc(c)
fn signal_entry(number: i32, information: usize, context: usize) {
    let (which, known) = signal_of_number(number)
    if !known { ret }
    signal_dispatch(which)
}

fn signal_install(which: Signal, handler: usize, flags: i32) -> err {
    var action: DarwinSigAction = zero
    action.handler = handler
    action.mask = 0u32
    action.flags = flags
    if raw_sigaction(i32(signal_number(which)), mem.address_of(&action), 0usize) != 0i32 { ret Failed }
    ret ok
}

// The slot is written before the system is told, so a signal that arrives between the two
// finds a handler rather than a zero; a failed install takes it back.
fn signal(which: Signal, handler: fn(Signal)) -> err {
    var entry: SignalHandler = zero
    entry.function = handler
    if entry.bits == 0usize { ret Failed }
    var trampoline: SignalEntry = zero
    trampoline.function = signal_entry
    let slot = signal_index(which)
    let previous = signal_slot[slot]
    signal_slot[slot] = entry.bits
    let install_error = signal_install(which, trampoline.bits, SA_SIGINFO)
    if install_error != ok {
        signal_slot[slot] = previous
        ret install_error
    }
    ret ok
}

// SIG_DFL is a handler of zero.
fn signal_default(which: Signal) -> err {
    signal_slot[signal_index(which)] = 0usize
    ret signal_install(which, 0usize, 0i32)
}

// A real signal to this process, so it takes the same path as one the system decided to send.
fn signal_raise(which: Signal) -> err {
    let identity = syscall(SYS_GETPID, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize)
    if identity < 0isize { ret from_errno(identity) }
    ret from_errno(syscall(SYS_KILL, usize(identity), signal_number(which), 0usize, 0usize, 0usize, 0usize))
}

// ---------------------------------------------------------------- sockets and pollers

type Socket = resource(socket_close) struct { raw: usize }
type SocketFamily = enum u8 { Ip4, Ip6 }
type SocketKind = enum u8 { Stream, Datagram }
type SocketShutdown = enum u8 { Read, Write, Both }
type SocketAddress = struct { family: SocketFamily, bytes: [16]u8, scope: u32, port: u16 }
type Poller = resource(poller_close) struct { state: *void }
type PollInterest = struct { readable: bool, writable: bool }
type PollEvent = struct { token: usize, readable: bool, writable: bool, closed: bool, failed: bool }

// Darwin's sockaddr_in and sockaddr_in6 lead with a length byte and then the family byte;
// the port is big-endian on the wire. One buffer holds either and the length passed beside it
// says which, written by index so the byte order of each field stays visible.
type RawAddress = struct { bytes: [28]u8 }

const SYS_SOCKET: usize = 97usize
const SYS_BIND: usize = 104usize
const SYS_LISTEN: usize = 106usize
const SYS_ACCEPT: usize = 30usize
const SYS_CONNECT: usize = 98usize
const SYS_SENDTO: usize = 133usize
const SYS_RECVFROM: usize = 29usize
const SYS_SHUTDOWN: usize = 134usize
const SYS_GETSOCKNAME: usize = 32usize
const SYS_SETSOCKOPT: usize = 105usize
const SYS_SENDFILE: usize = 337usize
const AF_INET: usize = 2usize
const AF_INET6: usize = 30usize
const SOCK_STREAM: usize = 1usize
const SOCK_DGRAM: usize = 2usize
const SOL_SOCKET: usize = 65535usize
const SO_NOSIGPIPE: usize = 4130usize
const F_GETFL: usize = 3usize
const F_SETFL: usize = 4usize
const F_SETFD: usize = 2usize
const O_NONBLOCK: usize = 4usize
const RAW_IP4_SIZE: usize = 16usize
const RAW_IP6_SIZE: usize = 28usize
const RESOLVE_ADDRESS_MAX: usize = 8usize

fn family_value(family: SocketFamily) -> usize {
    if family == .Ip6 { ret AF_INET6 }
    ret AF_INET
}

fn encode_address(address: SocketAddress) -> (RawAddress, usize) {
    var raw: RawAddress = zero
    raw.bytes[1usize] = u8(family_value(address.family))
    raw.bytes[2usize] = u8(usize(address.port) / 256usize)
    raw.bytes[3usize] = u8(usize(address.port) % 256usize)
    if address.family == .Ip6 {
        raw.bytes[0usize] = u8(RAW_IP6_SIZE)
        var at = 0usize
        while at < 16usize {
            raw.bytes[8usize + at] = address.bytes[at]
            at += 1usize
        }
        raw.bytes[24usize] = u8(address.scope % 256u32)
        raw.bytes[25usize] = u8(address.scope / 256u32 % 256u32)
        raw.bytes[26usize] = u8(address.scope / 65536u32 % 256u32)
        raw.bytes[27usize] = u8(address.scope / 16777216u32)
        ret (raw, RAW_IP6_SIZE)
    }
    raw.bytes[0usize] = u8(RAW_IP4_SIZE)
    var at = 0usize
    while at < 4usize {
        raw.bytes[4usize + at] = address.bytes[at]
        at += 1usize
    }
    ret (raw, RAW_IP4_SIZE)
}

fn decode_address(raw: RawAddress) -> SocketAddress {
    var address: SocketAddress = zero
    address.port = u16(usize(raw.bytes[2usize]) * 256usize + usize(raw.bytes[3usize]))
    if usize(raw.bytes[1usize]) == AF_INET6 {
        address.family = .Ip6
        var at = 0usize
        while at < 16usize {
            address.bytes[at] = raw.bytes[8usize + at]
            at += 1usize
        }
        address.scope = u32(raw.bytes[24usize]) + u32(raw.bytes[25usize]) * 256u32 + u32(raw.bytes[26usize]) * 65536u32 + u32(raw.bytes[27usize]) * 16777216u32
        ret address
    }
    address.family = .Ip4
    var at = 0usize
    while at < 4usize {
        address.bytes[at] = raw.bytes[4usize + at]
        at += 1usize
    }
    ret address
}

// A descriptor that is close-on-exec and never raises SIGPIPE: Darwin's socket and accept take
// no flags for either, so both are set after the fact.
fn socket_prepare(descriptor: usize) -> err {
    let marked = syscall(SYS_FCNTL, descriptor, F_SETFD, 1usize, 0usize, 0usize, 0usize)
    if marked < 0isize { ret from_errno(marked) }
    var on: i32 = 1i32
    let quiet = syscall(SYS_SETSOCKOPT, descriptor, SOL_SOCKET, SO_NOSIGPIPE, mem.address_of(&on), 4usize, 0usize)
    if quiet < 0isize { ret from_errno(quiet) }
    ret ok
}

fn socket_open(family: SocketFamily, kind: SocketKind) -> (Socket, err) {
    var socket: Socket = zero
    var type_bits = SOCK_STREAM
    if kind == .Datagram { type_bits = SOCK_DGRAM }
    let descriptor = syscall(SYS_SOCKET, family_value(family), type_bits, 0usize, 0usize, 0usize, 0usize)
    if descriptor < 0isize { ret (socket, from_errno(descriptor)) }
    let prepare_error = socket_prepare(usize(descriptor))
    if prepare_error != ok {
        let ignored = syscall(SYS_CLOSE, usize(descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret (socket, prepare_error)
    }
    socket.raw = usize(descriptor)
    ret (socket, ok)
}

fn socket_close(s: own Socket) -> err {
    ret from_errno_cleanup(syscall(SYS_CLOSE, s.raw, 0usize, 0usize, 0usize, 0usize, 0usize))
}

fn socket_handle(s: Socket) -> Handle {
    var handle: Handle = zero
    handle.raw = s.raw
    ret handle
}

fn file_handle(f: File) -> Handle {
    var handle: Handle = zero
    handle.raw = f.raw
    ret handle
}

// Read the flags before changing them: setting the whole word would drop whatever else the
// descriptor carries.
fn socket_set_nonblocking(s: Socket, enabled: bool) -> err {
    let current = syscall(SYS_FCNTL, s.raw, F_GETFL, 0usize, 0usize, 0usize, 0usize)
    if current < 0isize { ret from_errno(current) }
    var wanted = usize(current) | O_NONBLOCK
    if !enabled {
        wanted = usize(current)
        if usize(current) & O_NONBLOCK != 0usize { wanted = usize(current) - O_NONBLOCK }
    }
    ret from_errno(syscall(SYS_FCNTL, s.raw, F_SETFL, wanted, 0usize, 0usize, 0usize))
}

fn socket_bind(s: Socket, address: SocketAddress) -> err {
    var (raw, length) = encode_address(address)
    ret from_errno(syscall(SYS_BIND, s.raw, mem.address_of(&raw), length, 0usize, 0usize, 0usize))
}

fn socket_local_address(s: Socket) -> (SocketAddress, err) {
    var address: SocketAddress = zero
    var raw: RawAddress = zero
    var length = u32(RAW_IP6_SIZE)
    let result = syscall(SYS_GETSOCKNAME, s.raw, mem.address_of(&raw), mem.address_of(&length), 0usize, 0usize, 0usize)
    if result < 0isize { ret (address, from_errno(result)) }
    ret (decode_address(raw), ok)
}

fn socket_listen(s: Socket, backlog: u32) -> err {
    ret from_errno(syscall(SYS_LISTEN, s.raw, usize(backlog), 0usize, 0usize, 0usize, 0usize))
}

fn socket_connect(s: Socket, address: SocketAddress) -> err {
    var (raw, length) = encode_address(address)
    let result = syscall(SYS_CONNECT, s.raw, mem.address_of(&raw), length, 0usize, 0usize, 0usize)
    // EINPROGRESS on a socket made non-blocking is the connect having started, which is what
    // `WouldBlock` means for every other call here.
    if result == -36isize { ret WouldBlock }
    ret from_errno(result)
}

fn socket_accept(s: Socket) -> (Socket, SocketAddress, err) {
    var accepted: Socket = zero
    var peer: SocketAddress = zero
    var raw: RawAddress = zero
    var length = u32(RAW_IP6_SIZE)
    let descriptor = syscall(SYS_ACCEPT, s.raw, mem.address_of(&raw), mem.address_of(&length), 0usize, 0usize, 0usize)
    if descriptor < 0isize { ret (accepted, peer, from_errno(descriptor)) }
    let prepare_error = socket_prepare(usize(descriptor))
    if prepare_error != ok {
        let ignored = syscall(SYS_CLOSE, usize(descriptor), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret (accepted, peer, prepare_error)
    }
    accepted.raw = usize(descriptor)
    ret (accepted, decode_address(raw), ok)
}

fn socket_send(s: Socket, src: []const u8) -> (usize, err) {
    if src.len == 0usize { ret (0usize, ok) }
    let sent = syscall(SYS_SENDTO, s.raw, mem.address_of(&src[0usize]), src.len, 0usize, 0usize, 0usize)
    if sent < 0isize { ret (0usize, from_errno(sent)) }
    ret (usize(sent), ok)
}

fn socket_receive(s: Socket, dst: []u8) -> (usize, err) {
    if dst.len == 0usize { ret (0usize, ok) }
    let taken = syscall(SYS_RECVFROM, s.raw, mem.address_of(&dst[0usize]), dst.len, 0usize, 0usize, 0usize)
    if taken < 0isize { ret (0usize, from_errno(taken)) }
    ret (usize(taken), ok)
}

fn socket_send_to(s: Socket, dst: SocketAddress, src: []const u8) -> (usize, err) {
    var (raw, length) = encode_address(dst)
    var source_address = 0usize
    if src.len != 0usize { source_address = mem.address_of(&src[0usize]) }
    let sent = syscall(SYS_SENDTO, s.raw, source_address, src.len, 0usize, mem.address_of(&raw), length)
    if sent < 0isize { ret (0usize, from_errno(sent)) }
    ret (usize(sent), ok)
}

fn socket_receive_from(s: Socket, dst: []u8) -> (usize, SocketAddress, err) {
    var peer: SocketAddress = zero
    if dst.len == 0usize { ret (0usize, peer, ok) }
    var raw: RawAddress = zero
    var length = u32(RAW_IP6_SIZE)
    let taken = syscall(SYS_RECVFROM, s.raw, mem.address_of(&dst[0usize]), dst.len, 0usize, mem.address_of(&raw), mem.address_of(&length))
    if taken < 0isize { ret (0usize, peer, from_errno(taken)) }
    ret (usize(taken), decode_address(raw), ok)
}

fn socket_shutdown(s: Socket, how: SocketShutdown) -> err {
    var value = 2usize
    if how == .Read { value = 0usize }
    if how == .Write { value = 1usize }
    ret from_errno(syscall(SYS_SHUTDOWN, s.raw, value, 0usize, 0usize, 0usize, 0usize))
}

// sendfile(2) on Darwin takes the file first, the socket second and the count by address, where
// it answers with the bytes moved -- also when it stops short with EAGAIN on a non-blocking
// socket, which is progress and not a failure.
fn send_file(destination: Socket, source: File, offset: u64, count: usize) -> (usize, err) {
    if count == 0usize { ret (0usize, ok) }
    var moved = mem.bitcast[i64](u64(count))
    let result = syscall(SYS_SENDFILE, source.raw, destination.raw, usize(offset), mem.address_of(&moved), 0usize, 0usize)
    if result < 0isize && result != -35isize { ret (0usize, from_errno(result)) }
    ret (usize(moved), ok)
}

// ---------------------------------------------------------------- name resolution

// getaddrinfo's `struct addrinfo` on Darwin: four ints, the address length, the canonical name,
// the address and the next entry. The answer is a list libSystem owns until freeaddrinfo.
type AddrInfo = struct { flags: i32, family: i32, socktype: i32, protocol: i32, length: u32, padding: u32, canonical: usize, address: usize, next: usize }

@import("c", "getaddrinfo")
extern fn raw_getaddrinfo(node: usize, service: usize, hints: usize, result: usize) -> i32

@import("c", "freeaddrinfo")
extern fn raw_freeaddrinfo(info: usize)

// C memory cannot be read through a pointer made from an address, so what libSystem hands back
// is copied out with its own memcpy.
@import("c", "memcpy")
extern fn raw_memcpy(destination: usize, source: usize, length: usize) -> usize

// A literal address needs no lookup and a name goes to the system's resolver, which is what
// getaddrinfo is; at most RESOLVE_ADDRESS_MAX answers are kept, in the order given.
fn socket_resolve(a: *mem.Arena, host: str, port: u16, family: SocketFamily) -> ([]SocketAddress, err) {
    var nothing: []SocketAddress = zero
    if host.len == 0usize { ret (nothing, NotFound) }
    let (results, results_error) = mem.alloc[SocketAddress](a, RESOLVE_ADDRESS_MAX)
    if results_error != ok { ret (nothing, OutOfMemory) }
    let (name, name_error) = c_string_bytes(a, host)
    if name_error != ok { ret (nothing, name_error) }
    var hints: AddrInfo = zero
    hints.family = i32(family_value(family))
    hints.socktype = i32(SOCK_STREAM)
    var list: usize = 0usize
    let answer = raw_getaddrinfo(mem.address_of(&name[0usize]), 0usize, mem.address_of(&hints), mem.address_of(&list))
    if answer != 0i32 || list == 0usize { ret (nothing, NotFound) }
    var count = 0usize
    var cursor = list
    while cursor != 0usize && count < RESOLVE_ADDRESS_MAX {
        var entry: AddrInfo = zero
        let copied = raw_memcpy(mem.address_of(&entry), cursor, 48usize)
        if entry.address != 0usize && (entry.length == u32(RAW_IP4_SIZE) || entry.length == u32(RAW_IP6_SIZE)) {
            var source: RawAddress = zero
            let copied_address = raw_memcpy(mem.address_of(&source), entry.address, usize(entry.length))
            var found = decode_address(source)
            found.port = port
            results[count] = found
            count += 1usize
        }
        cursor = entry.next
    }
    raw_freeaddrinfo(list)
    if count == 0usize { ret (nothing, NotFound) }
    ret (results[0usize..count], ok)
}

// ---------------------------------------------------------------- the poller (kqueue)

const EVFILT_READ: i16 = -1i16
const EVFILT_WRITE: i16 = -2i16
const EVFILT_USER: i16 = -10i16
const EV_ADD: u16 = 1u16
const EV_DELETE: u16 = 2u16
const EV_CLEAR: u16 = 32u16
const EV_ERROR: u16 = 16384u16
const EV_EOF: u16 = 32768u16
const NOTE_TRIGGER: u32 = 16777216u32
const WAKE_IDENT: u64 = 1u64
const POLL_BATCH: usize = 64usize

const POLL_TRACKED: usize = 32usize

// What this poller registered, so a second registration of a handle answers Exists as epoll does
// (EV_ADD silently replaces). flags: 1 read, 2 write, 0 a free slot. The table grows by doubling
// in the poller's arena, so duplicate detection is not limited to the initial 32 handles (#359).
type PollerState = struct { queue: usize, a: *mem.Arena, fds: []u64, tokens: []usize, flags: []u8 }

// One change to the queue; an error from a delete (the filter was never added) is the caller's
// to ignore, so the result is returned as it came.
fn poller_change(queue: usize, ident: u64, filter: i16, flags: u16, fflags: u32, token: usize) -> isize {
    var change: Kevent = zero
    change.ident = ident
    change.filter = filter
    change.flags = flags
    change.fflags = fflags
    change.udata = u64(token)
    ret syscall(SYS_KEVENT, queue, mem.address_of(&change), 1usize, 0usize, 0usize, 0usize)
}

fn poller_open(a: *mem.Arena) -> (Poller, err) {
    var poller: Poller = zero
    let queue = syscall(SYS_KQUEUE, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize)
    if queue < 0isize { ret (poller, from_errno(queue)) }
    let (holder, holder_error) = mem.alloc[PollerState](a, 1usize)
    if holder_error != ok {
        let closed = syscall(SYS_CLOSE, usize(queue), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret (poller, OutOfMemory)
    }
    holder[0usize].queue = usize(queue)
    let (fds, fds_error) = mem.alloc[u64](a, POLL_TRACKED)
    if fds_error != ok {
        let closed = syscall(SYS_CLOSE, usize(queue), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret (poller, OutOfMemory)
    }
    let (tokens, tokens_error) = mem.alloc[usize](a, POLL_TRACKED)
    if tokens_error != ok {
        let closed = syscall(SYS_CLOSE, usize(queue), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret (poller, OutOfMemory)
    }
    let (flags, flags_error) = mem.alloc[u8](a, POLL_TRACKED)
    if flags_error != ok {
        let closed = syscall(SYS_CLOSE, usize(queue), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret (poller, OutOfMemory)
    }
    holder[0usize].a = a
    holder[0usize].fds = fds
    holder[0usize].tokens = tokens
    holder[0usize].flags = flags
    var clear = 0usize
    while clear < flags.len {
        holder[0usize].flags[clear] = 0u8
        clear += 1usize
    }
    // The wake is a user event, cleared as it is delivered.
    let added = poller_change(usize(queue), WAKE_IDENT, EVFILT_USER, EV_ADD | EV_CLEAR, 0u32, 0usize)
    if added < 0isize {
        let closed = syscall(SYS_CLOSE, usize(queue), 0usize, 0usize, 0usize, 0usize, 0usize)
        ret (poller, from_errno(added))
    }
    poller.state = mem.cast[*void](&holder[0usize])
    ret (poller, ok)
}

fn poller_slot(state: *PollerState, fd: u64) -> usize {
    var at = 0usize
    while at < state.flags.len {
        if state.flags[at] != 0u8 && state.fds[at] == fd { ret at }
        at += 1usize
    }
    ret state.flags.len
}

fn poller_register(p: Poller, handle: Handle, token: usize, interest: PollInterest) -> err {
    let state = mem.cast[*PollerState](p.state)
    let fd = u64(handle.raw)
    let known = poller_slot(state, fd)
    if known < state.flags.len {
        // A closed descriptor leaves the kernel's table without telling this one, so the entry is
        // only believed if the kernel still has the filter: deleting it proves that, and it goes
        // straight back as it was.
        var live = false
        let had = state.flags[known]
        let kept = state.tokens[known]
        if had & 1u8 != 0u8 && poller_change(state.queue, fd, EVFILT_READ, EV_DELETE, 0u32, 0usize) >= 0isize {
            live = true
            let restored = poller_change(state.queue, fd, EVFILT_READ, EV_ADD, 0u32, kept)
        }
        if had & 2u8 != 0u8 && poller_change(state.queue, fd, EVFILT_WRITE, EV_DELETE, 0u32, 0usize) >= 0isize {
            live = true
            let restored = poller_change(state.queue, fd, EVFILT_WRITE, EV_ADD, 0u32, kept)
        }
        if live { ret Exists }
        state.flags[known] = 0u8
    }
    var mark = 0u8
    // Level-triggered, as epoll is without EPOLLET: no EV_CLEAR.
    if interest.readable {
        let added = poller_change(state.queue, fd, EVFILT_READ, EV_ADD, 0u32, token)
        if added < 0isize { ret from_errno(added) }
        mark = mark | 1u8
    }
    if interest.writable {
        let added = poller_change(state.queue, fd, EVFILT_WRITE, EV_ADD, 0u32, token)
        if added < 0isize {
            // A failed second filter must not leave an untracked read filter behind.
            if mark & 1u8 != 0u8 { let removed = poller_change(state.queue, fd, EVFILT_READ, EV_DELETE, 0u32, 0usize) }
            ret from_errno(added)
        }
        mark = mark | 2u8
    }
    if mark != 0u8 {
        var free = poller_slot_free(state)
        if free == state.flags.len {
            let grown = poller_grow(state)
            if grown != ok {
                if mark & 1u8 != 0u8 { let removed = poller_change(state.queue, fd, EVFILT_READ, EV_DELETE, 0u32, 0usize) }
                if mark & 2u8 != 0u8 { let removed = poller_change(state.queue, fd, EVFILT_WRITE, EV_DELETE, 0u32, 0usize) }
                ret grown
            }
            free = poller_slot_free(state)
        }
        state.fds[free] = fd
        state.tokens[free] = token
        state.flags[free] = mark
    }
    ret ok
}

// Doubles the tracked table, copying the live entries; the poller's arena owns it (#359).
fn poller_grow(state: *PollerState) -> err {
    let capacity = state.flags.len * 2usize
    let (fds, fds_error) = mem.alloc[u64](state.a, capacity)
    if fds_error != ok { ret OutOfMemory }
    let (tokens, tokens_error) = mem.alloc[usize](state.a, capacity)
    if tokens_error != ok { ret OutOfMemory }
    let (flags, flags_error) = mem.alloc[u8](state.a, capacity)
    if flags_error != ok { ret OutOfMemory }
    var at = 0usize
    while at < state.flags.len {
        fds[at] = state.fds[at]
        tokens[at] = state.tokens[at]
        flags[at] = state.flags[at]
        at += 1usize
    }
    while at < capacity {
        flags[at] = 0u8
        at += 1usize
    }
    state.fds = fds
    state.tokens = tokens
    state.flags = flags
    ret ok
}

fn poller_slot_free(state: *PollerState) -> usize {
    var at = 0usize
    while at < state.flags.len {
        if state.flags[at] == 0u8 { ret at }
        at += 1usize
    }
    ret state.flags.len
}

fn poller_unregister(p: Poller, handle: Handle) -> err {
    let state = mem.cast[*PollerState](p.state)
    let known = poller_slot(state, u64(handle.raw))
    var had = 0u8
    if known < state.flags.len { had = state.flags[known] }
    // Either filter may never have been added, so ENOENT (-2) is the expected absent case;
    // any other failure leaves that filter installed and must be reported (#400).
    let read_removed = poller_change(state.queue, u64(handle.raw), EVFILT_READ, EV_DELETE, 0u32, 0usize)
    let write_removed = poller_change(state.queue, u64(handle.raw), EVFILT_WRITE, EV_DELETE, 0u32, 0usize)
    let read_failed = read_removed < 0isize && read_removed != -2isize
    let write_failed = write_removed < 0isize && write_removed != -2isize
    if known < state.flags.len {
        var kept = 0u8
        if had & 1u8 != 0u8 && read_failed { kept = kept | 1u8 }
        if had & 2u8 != 0u8 && write_failed { kept = kept | 2u8 }
        state.flags[known] = kept
    }
    if read_failed { ret from_errno(read_removed) }
    if write_failed { ret from_errno(write_removed) }
    ret ok
}

fn poller_modify(p: Poller, handle: Handle, token: usize, interest: PollInterest) -> err {
    let state = mem.cast[*PollerState](p.state)
    let known = poller_slot(state, u64(handle.raw))
    if known >= state.flags.len { ret NotFound }
    let removed = poller_unregister(p, handle)
    if removed != ok { ret removed }
    ret poller_register(p, handle, token, interest)
}

fn poller_wake(p: Poller) -> err {
    let state = mem.cast[*PollerState](p.state)
    let triggered = poller_change(state.queue, WAKE_IDENT, EVFILT_USER, 0u16, NOTE_TRIGGER, 0usize)
    if triggered < 0isize { ret from_errno(triggered) }
    ret ok
}

// A negative timeout waits for ever; a positive one shorter than a nanosecond tick is still
// a wait. One descriptor ready for both reading and writing arrives as two kernel events and
// is reported as one.
fn poller_wait(p: Poller, events: []PollEvent, timeout_ns: i64) -> (usize, err) {
    let state = mem.cast[*PollerState](p.state)
    if events.len == 0usize { ret (0usize, ok) }
    var capacity = events.len
    if capacity > POLL_BATCH { capacity = POLL_BATCH }
    var raw: [64]Kevent = zero
    var limit: [2]i64 = zero
    var limit_address = 0usize
    if timeout_ns >= 0i64 {
        limit[0usize] = timeout_ns / 1000000000i64
        limit[1usize] = timeout_ns % 1000000000i64
        limit_address = mem.address_of(&limit[0usize])
    }
    let ready = syscall(SYS_KEVENT, state.queue, 0usize, 0usize, mem.address_of(&raw[0usize]), capacity, limit_address)
    if ready < 0isize {
        if ready == -4isize { ret (0usize, ok) }
        ret (0usize, from_errno(ready))
    }
    var produced = 0usize
    var idents: [64]u64 = zero
    var at = 0usize
    while at < usize(ready) {
        if raw[at].filter == EVFILT_USER {
            at += 1usize
            continue
        }
        let token = usize(raw[at].udata)
        // Coalesce the read and write filters of one descriptor, not equal tokens of
        // different descriptors (#1569).
        var slot = produced
        var found = false
        var k = 0usize
        while k < produced {
            if idents[k] == raw[at].ident {
                slot = k
                found = true
                break
            }
            k += 1usize
        }
        if !found {
            events[slot].token = token
            events[slot].readable = false
            events[slot].writable = false
            events[slot].closed = false
            events[slot].failed = false
            idents[slot] = raw[at].ident
            produced += 1usize
        }
        if raw[at].filter == EVFILT_READ { events[slot].readable = true }
        if raw[at].filter == EVFILT_WRITE { events[slot].writable = true }
        if raw[at].flags & EV_EOF != 0u16 { events[slot].closed = true }
        if raw[at].flags & EV_ERROR != 0u16 { events[slot].failed = true }
        at += 1usize
    }
    ret (produced, ok)
}

fn poller_close(p: own Poller) -> err {
    let state = mem.cast[*PollerState](p.state)
    ret from_errno_cleanup(syscall(SYS_CLOSE, state.queue, 0usize, 0usize, 0usize, 0usize, 0usize))
}

// The calling thread's identifier, the system's own (thread_selfid), for the code that keys a
// table by thread.
const SYS_THREAD_SELFID: usize = 372usize

fn current_thread_id() -> usize {
    let answer = syscall(SYS_THREAD_SELFID, 0usize, 0usize, 0usize, 0usize, 0usize, 0usize)
    if answer < 0isize { ret 0usize }
    ret usize(answer)
}

// ---------------------------------------------------------------- small members

@import("c", "getpagesize")
extern fn raw_getpagesize() -> i32

@import("c", "strerror")
extern fn raw_strerror(code: i32) -> *u8

@import("c", "usleep")
extern fn raw_usleep(microseconds: u32) -> i32

// 16 KB on Apple Silicon and 4 KB on Intel, which only the system knows.
fn page_size() -> usize { ret usize(raw_getpagesize()) }

const MESSAGE_MAX: usize = 512usize

// The system's own wording for an errno, which is the one thing a table here could not keep in
// step with.
fn error_message(a: *mem.Arena, detail: ErrorDetail) -> (str, err) {
    let text = raw_strerror(detail.native_code)
    if mem.address_of(text) == 0usize { ret ("", Failed) }
    var region: mem.Arena = zero
    region.base = text
    region.cap = MESSAGE_MAX
    region.off = 0usize
    let bytes = mem.view(&region, 0usize, MESSAGE_MAX)
    var length = 0usize
    while length < MESSAGE_MAX && bytes[length] != 0u8 { length += 1usize }
    if length == 0usize { ret ("", NotFound) }
    let (copy, copy_error) = mem.alloc[u8](a, length)
    if copy_error != ok { ret ("", OutOfMemory) }
    var at = 0usize
    while at < length {
        copy[at] = bytes[at]
        at += 1usize
    }
    ret (copy[0usize..length], ok)
}

// flock(2): a whole-file advisory lock, shared or exclusive. A negative timeout waits; zero is
// one attempt, answered `WouldBlock`; a positive one polls every few milliseconds until it runs
// out, answered `Timeout`.
type FileLock = resource(file_unlock) struct { raw: usize }

const SYS_FLOCK: usize = 131usize
const LOCK_SH: usize = 1usize
const LOCK_EX: usize = 2usize
const LOCK_NB: usize = 4usize
const LOCK_UN: usize = 8usize
const LOCK_POLL_NS: i64 = 5000000i64

fn file_lock(file: File, exclusive: bool, timeout_ns: i64) -> (FileLock, err) {
    var lock: FileLock = zero
    var operation = LOCK_SH
    if exclusive { operation = LOCK_EX }
    if timeout_ns < 0i64 {
        let waited = syscall(SYS_FLOCK, file.raw, operation, 0usize, 0usize, 0usize, 0usize)
        if waited < 0isize { ret (lock, from_errno(waited)) }
        lock.raw = file.raw
        ret (lock, ok)
    }
    var remaining = timeout_ns
    while true {
        let result = syscall(SYS_FLOCK, file.raw, operation | LOCK_NB, 0usize, 0usize, 0usize, 0usize)
        if result >= 0isize {
            lock.raw = file.raw
            ret (lock, ok)
        }
        // EWOULDBLOCK is someone else holding it; anything else is the caller's answer.
        if result != -35isize { ret (lock, from_errno(result)) }
        if remaining <= 0i64 {
            // The contention is a primary failure with an errno of its own: EWOULDBLOCK for the one
            // attempt, ETIMEDOUT for a deadline that ran out.
            if timeout_ns == 0i64 {
                record_error_detail(35i32)
                ret (lock, WouldBlock)
            }
            record_error_detail(60i32)
            ret (lock, Timeout)
        }
        var slice = LOCK_POLL_NS
        if remaining < slice { slice = remaining }
        let slept = raw_usleep(u32(slice / 1000i64))
        remaining = remaining - slice
    }
    ret (lock, Failed)
}

fn file_unlock(lock: own FileLock) -> err {
    ret from_errno_cleanup(syscall(SYS_FLOCK, lock.raw, LOCK_UN, 0usize, 0usize, 0usize, 0usize))
}

// What a process gives up for the rest of its life. Seatbelt through `sandbox_init`, whose profile is text (SBPL):
// deprecated since 10.8 and not a public interface, but what every browser's sandbox calls and what ships on every Mac.
// A list of system calls is `(allow syscall-unix (syscall-number ...))` after a `(deny syscall-unix)`, the child
// processes `process-fork` and `process-exec*`. Dynamic code has no profile rule (it is a hardened-runtime flag set
// at signing), so a policy that asks for it applies the rest and then answers `Unsupported`; Linux refuses such a
// policy before applying anything.
type SandboxPolicy = struct { allow_syscalls: []const u32, deny_child_processes: bool, deny_dynamic_code: bool, kill_on_violation: bool }

@import("c", "sandbox_init")
extern fn raw_sandbox_init(profile: usize, flags: u64, error_text: usize) -> i32

const SANDBOX_ALLOW_MAX: usize = 200usize

fn sandbox_text(profile: []u8, at: *usize, text: str) {
    var i = 0usize
    while i < text.len && *at + 1usize < profile.len {
        profile[*at] = text[i]
        *at = *at + 1usize
        i += 1usize
    }
}

fn sandbox_number(profile: []u8, at: *usize, value: u32) {
    var digits: [10]u8 = zero
    var count = 0usize
    var rest = value
    if rest == 0u32 {
        digits[0usize] = 48u8
        count = 1usize
    }
    while rest > 0u32 {
        digits[count] = u8(48u32 + rest % 10u32)
        rest = rest / 10u32
        count += 1usize
    }
    while count > 0usize {
        count -= 1usize
        if *at + 1usize < profile.len {
            profile[*at] = digits[count]
            *at = *at + 1usize
        }
    }
}

fn sandbox(policy: *const SandboxPolicy) -> err {
    let allowed = policy.allow_syscalls
    if allowed.len > SANDBOX_ALLOW_MAX { ret Unsupported }
    if policy.deny_child_processes || allowed.len != 0usize {
        var profile: [4096]u8 = zero
        var at = 0usize
        sandbox_text(profile[..], &at, "(version 1)(allow default)")
        if policy.deny_child_processes { sandbox_text(profile[..], &at, "(deny process-fork)(deny process-exec*)") }
        if allowed.len != 0usize {
            if policy.kill_on_violation {
                sandbox_text(profile[..], &at, "(deny syscall-unix (with send-signal SIGKILL))")
            } else {
                sandbox_text(profile[..], &at, "(deny syscall-unix)")
            }
            sandbox_text(profile[..], &at, "(allow syscall-unix (syscall-number")
            var which = 0usize
            while which < allowed.len {
                sandbox_text(profile[..], &at, " ")
                sandbox_number(profile[..], &at, allowed[which])
                which += 1usize
            }
            sandbox_text(profile[..], &at, "))")
        }
        let applied = raw_sandbox_init(mem.address_of(&profile[0usize]), 0u64, 0usize)
        if applied != 0i32 { ret Failed }
    }
    if policy.deny_dynamic_code { ret Unsupported }
    ret ok
}

// ---- Windows (D5202): the types the fence names. The verbs follow, over AppKit.
type Window = struct { raw: usize }
type WindowMode = enum u8 { Windowed, Maximized, Fullscreen }
type WindowOptions = struct { title: str, width: u32, height: u32, resizable: bool, visible: bool, mode: WindowMode }
type WindowMetrics = struct { width: u32, height: u32, scale_percent: u32, focused: bool, visible: bool }
type CursorShape = enum u8 { Arrow, Text, Hand, Crosshair, ResizeHorizontal, ResizeVertical, Hidden }
type MonitorInfo = struct { x: i32, y: i32, width: u32, height: u32, work_x: i32, work_y: i32, work_width: u32, work_height: u32, scale_percent: u32, primary: bool }
type AccessibleNode = struct { id: u32, generation: u32, parent: u32, parent_generation: u32, has_parent: bool, role: u8, label: str, value: str, hint: str, flags: u16, actions: u32, sort: u8, live: u8, row: u32, column: u32, row_count: u32, column_count: u32, level: u8, selection_start: usize, selection_end: usize, labelled_by: u32, labelled_by_generation: u32, described_by: u32, described_by_generation: u32, error_by: u32, error_by_generation: u32, controls: u32, controls_generation: u32, active: u32, active_generation: u32, relation_flags: u8, x: f32, y: f32, width: f32, height: f32 }
type WindowEventKind = enum u8 { Close, Resize, Focus, Blur, PointerMove, PointerDown, PointerUp, Scroll, KeyDown, KeyUp, Text, Paint }
type WindowEvent = struct { kind: WindowEventKind, window: Window, x: i32, y: i32, width: u32, height: u32, button: u8, key: u32, modifiers: u8, delta: i32, codepoint: u32, repeat: bool }
type AccessibleRequest = struct { id: u32, generation: u32, action: u8, value: str }

// ---- Cocoa: Objective-C through libobjc, AppKit by dlopen (D5202). Every message goes through `objc_msgSend`, declared
// once per signature (a symbol named twice is one import). A window is an NSWindow whose content view's layer takes
// the pixels as a CGImage; events are pumped from NSApplication and translated to the Linux and Windows shape (the
// X11 keysyms for keys, pixels for positions, 120 a wheel notch). A rectangle comes back through KVC and
// `NSValue getValue:`, since a four-double return is not yet a thing the aarch64 back end can take (queue item C178).
type CgRect = struct { x: f64, y: f64, w: f64, h: f64 }
type CgPoint = struct { x: f64, y: f64 }
type CgSize = struct { w: f64, h: f64 }

@import("/usr/lib/libobjc.A.dylib", "objc_getClass")
extern fn objc_get_class(name: *const u8) -> usize

@import("/usr/lib/libobjc.A.dylib", "sel_registerName")
extern fn objc_sel_register(name: *const u8) -> usize

@import("/usr/lib/libobjc.A.dylib", "objc_autoreleasePoolPush")
extern fn objc_pool_push() -> usize

@import("/usr/lib/libobjc.A.dylib", "objc_autoreleasePoolPop")
extern fn objc_pool_pop(pool: usize)

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg0(receiver: usize, selector: usize) -> usize

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg1(receiver: usize, selector: usize, a: usize) -> usize

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg2(receiver: usize, selector: usize, a: usize, b: usize) -> usize

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg4(receiver: usize, selector: usize, a: usize, b: usize, c: usize, d: usize) -> usize

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg_flag(receiver: usize, selector: usize, a: i32) -> usize

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg_double(receiver: usize, selector: usize, a: f64) -> usize

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg_size(receiver: usize, selector: usize, size: CgSize) -> usize

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg_window(receiver: usize, selector: usize, rect: CgRect, style: usize, backing: usize, deferred: i32) -> usize

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg_double_ret(receiver: usize, selector: usize) -> f64

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg_point_ret(receiver: usize, selector: usize) -> CgPoint

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg_bool_ret(receiver: usize, selector: usize) -> u8

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg_short_ret(receiver: usize, selector: usize) -> u16

@import("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", "CFStringCreateWithBytes")
extern fn cf_string_create(allocator: usize, bytes: *const u8, count: usize, encoding: u32, external: i32) -> usize

@import("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", "CFDataCreate")
extern fn cf_data_create(allocator: usize, bytes: usize, length: usize) -> usize

@import("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", "CFRelease")
extern fn cf_release(object: usize)

@import("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", "CGColorSpaceCreateDeviceRGB")
extern fn cg_color_space() -> usize

@import("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", "CGDataProviderCreateWithCFData")
extern fn cg_provider_with_data(data: usize) -> usize

@import("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", "CGImageCreate")
extern fn cg_image_create(width: usize, height: usize, bits: usize, bits_pixel: usize, row: usize, space: usize, info: u32, provider: usize, decode: usize, interpolate: i32, intent: i32) -> usize

@import("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", "CGImageRelease")
extern fn cg_image_release(image: usize)

@import("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", "CGDataProviderRelease")
extern fn cg_provider_release(provider: usize)

@import("c", "strlen")
extern fn raw_strlen(text: usize) -> usize

const COCOA_TABLE: usize = 16usize
const COCOA_RING: usize = 256usize
const CF_UTF8: u32 = 134217984u32

var cocoa_ready: bool = zero
var cocoa_failed: bool = zero
var cocoa_app: usize = 0usize
var cocoa_space: usize = 0usize
var cocoa_mode: usize = 0usize
var cocoa_cursor_hidden: bool = zero
var cocoa_windows: [16]usize = zero
var cocoa_layers: [16]usize = zero
var cocoa_widths: [16]u32 = zero
var cocoa_heights: [16]u32 = zero
var cocoa_scales: [16]u32 = zero
var cocoa_focused: [16]bool = zero
var cocoa_shown: [16]bool = zero
var cocoa_paint: [16]bool = zero
var cocoa_events: [256]WindowEvent = zero
var cocoa_head: usize = 0usize
var cocoa_count: usize = 0usize
var cocoa_flags: usize = 0usize

fn cocoa_sel(name: str) -> usize { ret objc_sel_register(&name[0usize]) }

fn cocoa_class(name: str) -> usize { ret objc_get_class(&name[0usize]) }

// A CFString (toll-free with NSString) made from the bytes, which the caller releases.
fn cocoa_text(text: str) -> usize {
    if text.len == 0usize {
        let nothing = "\x00"
        ret cf_string_create(0usize, &nothing[0usize], 0usize, CF_UTF8, 0i32)
    }
    ret cf_string_create(0usize, &text[0usize], text.len, CF_UTF8, 0i32)
}

// Up to `out.len` bytes of an NSString's UTF-8 starting at byte `offset`, as (copied, total): a
// caller decoding a longer string walks it a chunk at a time rather than truncating at a fixed cap (#516).
fn cocoa_read_text(string: usize, offset: usize, out: []u8) -> (usize, usize) {
    if string == 0usize { ret (0usize, 0usize) }
    let pointer = msg0(string, cocoa_sel("UTF8String\x00"))
    if pointer == 0usize { ret (0usize, 0usize) }
    let length = raw_strlen(pointer)
    if offset >= length { ret (0usize, length) }
    var count = length - offset
    if count > out.len { count = out.len }
    if count != 0usize {
        let copied = raw_memcpy(mem.address_of(&out[0usize]), pointer + offset, count)
    }
    ret (count, length)
}

// A rect an AppKit object answers for the selector `key` (`frame`, `bounds`, ...): called directly, it comes back in v0 to v3 on
// arm64 (C178) and through memory, by `objc_msgSend_stret`, on x86-64.
@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg_rect_a64(receiver: usize, selector: usize) -> CgRect

@import("/usr/lib/libobjc.A.dylib", "objc_msgSend_stret")
extern fn msg_rect_x64(receiver: usize, selector: usize) -> CgRect

fn cocoa_rect(object: usize, key: str) -> CgRect {
    var rect: CgRect = zero
    if object == 0usize || key.len > 30usize { ret rect }
    var name: [32]u8 = zero
    var at = 0usize
    while at < key.len {
        name[at] = key[at]
        at += 1usize
    }
    let selector = objc_sel_register(&name[0usize])
    when target.arch == .Aarch64 {
        ret msg_rect_a64(object, selector)
    }
    ret msg_rect_x64(object, selector)
}

fn cocoa_start() -> err {
    if cocoa_ready { ret ok }
    if cocoa_failed { ret Unsupported }
    let foundation = "/System/Library/Frameworks/Foundation.framework/Foundation\x00"
    let appkit = "/System/Library/Frameworks/AppKit.framework/AppKit\x00"
    if raw_dlopen(mem.address_of(&foundation[0usize]), RTLD_NOW) == 0usize {
        cocoa_failed = true
        ret Unsupported
    }
    if raw_dlopen(mem.address_of(&appkit[0usize]), RTLD_NOW) == 0usize {
        cocoa_failed = true
        ret Unsupported
    }
    let pool = objc_pool_push()
    cocoa_app = msg0(cocoa_class("NSApplication\x00"), cocoa_sel("sharedApplication\x00"))
    if cocoa_app == 0usize {
        cocoa_failed = true
        objc_pool_pop(pool)
        ret Unsupported
    }
    let policy = msg1(cocoa_app, cocoa_sel("setActivationPolicy:\x00"), 0usize)
    let launched = msg0(cocoa_app, cocoa_sel("finishLaunching\x00"))
    cocoa_space = cg_color_space()
    let mode = "kCFRunLoopDefaultMode"
    cocoa_mode = cocoa_text(mode)
    objc_pool_pop(pool)
    cocoa_ready = true
    ret ok
}

fn cocoa_push(event: WindowEvent) {
    // A full ring must not silently starve the newest state: drop the OLDEST queued event
    // so a close/resize/focus behind a pointer-move burst still arrives.
    if cocoa_count >= COCOA_RING {
        cocoa_head = (cocoa_head + 1usize) % COCOA_RING
        cocoa_count = cocoa_count - 1usize
        cocoa_dropped += 1usize
    }
    cocoa_events[(cocoa_head + cocoa_count) % COCOA_RING] = event
    cocoa_count += 1usize
}

var cocoa_dropped: usize = 0usize

// Puts an event into the queue `window_poll` answers from, as the other hosts allow.
fn window_push(event: WindowEvent) {
    cocoa_push(event)
}

// How many window events have been dropped because the ring was full. Cumulative
// for the process, so a caller compares it against its own last reading.
fn window_events_dropped() -> usize {
    ret cocoa_dropped
}

// A window's handle is its NSWindow, as an HWND is a Windows program's, so `window_native` can answer the handle the
// caller already holds.
fn cocoa_slot(w: Window) -> usize {
    ret cocoa_slot_of(w.raw)
}

fn cocoa_slot_of(window: usize) -> usize {
    var at = 0usize
    while at < COCOA_TABLE {
        if cocoa_windows[at] == window && window != 0usize { ret at }
        at += 1usize
    }
    ret COCOA_TABLE
}

fn cocoa_scale_percent(window: usize) -> u32 {
    let scale = msg_double_ret(window, cocoa_sel("backingScaleFactor\x00"))
    if scale < 1.0f64 { ret 100u32 }
    ret u32(scale * 100.0f64 + 0.5f64)
}

// The content area in pixels at a particular backing scale.
fn cocoa_content_pixels_at_scale(slot: usize, scale_percent: u32) -> (u32, u32) {
    let view = msg0(cocoa_windows[slot], cocoa_sel("contentView\x00"))
    let bounds = cocoa_rect(view, "bounds")
    let scale = f64(scale_percent) / 100.0f64
    var width = 0u32
    var height = 0u32
    if bounds.w > 0.0f64 { width = u32(bounds.w * scale + 0.5f64) }
    if bounds.h > 0.0f64 { height = u32(bounds.h * scale + 0.5f64) }
    ret (width, height)
}

// The content area in pixels at the scale last observed by the state poll.
fn cocoa_content_pixels(slot: usize) -> (u32, u32) {
    let (width, height) = cocoa_content_pixels_at_scale(slot, cocoa_scales[slot])
    ret (width, height)
}

// The modifier bits the Linux and Windows hosts report: shift 1, control 2, alt 4, meta 8, caps lock 16.
fn cocoa_modifiers(flags: usize) -> u8 {
    var bits = 0u8
    if flags & 131072usize != 0usize { bits = bits | 1u8 }
    if flags & 262144usize != 0usize { bits = bits | 2u8 }
    if flags & 524288usize != 0usize { bits = bits | 4u8 }
    if flags & 1048576usize != 0usize { bits = bits | 8u8 }
    if flags & 65536usize != 0usize { bits = bits | 16u8 }
    ret bits
}

// A macOS virtual key code as the X11 keysym the other hosts send (ANSI layout; the letters and digits are their
// unshifted ASCII).
fn cocoa_keysym(code: u32) -> u32 {
    if code == 0u32 { ret 97u32 }
    if code == 1u32 { ret 115u32 }
    if code == 2u32 { ret 100u32 }
    if code == 3u32 { ret 102u32 }
    if code == 4u32 { ret 104u32 }
    if code == 5u32 { ret 103u32 }
    if code == 6u32 { ret 122u32 }
    if code == 7u32 { ret 120u32 }
    if code == 8u32 { ret 99u32 }
    if code == 9u32 { ret 118u32 }
    if code == 11u32 { ret 98u32 }
    if code == 12u32 { ret 113u32 }
    if code == 13u32 { ret 119u32 }
    if code == 14u32 { ret 101u32 }
    if code == 15u32 { ret 114u32 }
    if code == 16u32 { ret 121u32 }
    if code == 17u32 { ret 116u32 }
    if code == 18u32 { ret 49u32 }
    if code == 19u32 { ret 50u32 }
    if code == 20u32 { ret 51u32 }
    if code == 21u32 { ret 52u32 }
    if code == 22u32 { ret 54u32 }
    if code == 23u32 { ret 53u32 }
    if code == 24u32 { ret 61u32 }
    if code == 25u32 { ret 57u32 }
    if code == 26u32 { ret 55u32 }
    if code == 27u32 { ret 45u32 }
    if code == 28u32 { ret 56u32 }
    if code == 29u32 { ret 48u32 }
    if code == 30u32 { ret 93u32 }
    if code == 31u32 { ret 111u32 }
    if code == 32u32 { ret 117u32 }
    if code == 33u32 { ret 91u32 }
    if code == 34u32 { ret 105u32 }
    if code == 35u32 { ret 112u32 }
    if code == 36u32 { ret 65293u32 }
    if code == 37u32 { ret 108u32 }
    if code == 38u32 { ret 106u32 }
    if code == 39u32 { ret 39u32 }
    if code == 40u32 { ret 107u32 }
    if code == 41u32 { ret 59u32 }
    if code == 42u32 { ret 92u32 }
    if code == 43u32 { ret 44u32 }
    if code == 44u32 { ret 47u32 }
    if code == 45u32 { ret 110u32 }
    if code == 46u32 { ret 109u32 }
    if code == 47u32 { ret 46u32 }
    if code == 48u32 { ret 65289u32 }
    if code == 49u32 { ret 32u32 }
    if code == 50u32 { ret 96u32 }
    if code == 51u32 { ret 65288u32 }
    if code == 53u32 { ret 65307u32 }
    if code == 54u32 { ret 65516u32 }
    if code == 55u32 { ret 65515u32 }
    if code == 56u32 { ret 65505u32 }
    if code == 57u32 { ret 65509u32 }
    if code == 58u32 { ret 65513u32 }
    if code == 59u32 { ret 65507u32 }
    if code == 60u32 { ret 65506u32 }
    if code == 61u32 { ret 65514u32 }
    if code == 62u32 { ret 65508u32 }
    if code == 65u32 { ret 65454u32 }
    if code == 67u32 { ret 65450u32 }
    if code == 69u32 { ret 65451u32 }
    if code == 71u32 { ret 65407u32 }
    if code == 75u32 { ret 65455u32 }
    if code == 76u32 { ret 65421u32 }
    if code == 78u32 { ret 65453u32 }
    if code == 81u32 { ret 65469u32 }
    if code == 82u32 { ret 65456u32 }
    if code == 83u32 { ret 65457u32 }
    if code == 84u32 { ret 65458u32 }
    if code == 85u32 { ret 65459u32 }
    if code == 86u32 { ret 65460u32 }
    if code == 87u32 { ret 65461u32 }
    if code == 88u32 { ret 65462u32 }
    if code == 89u32 { ret 65463u32 }
    if code == 91u32 { ret 65464u32 }
    if code == 92u32 { ret 65465u32 }
    if code == 96u32 { ret 65474u32 }
    if code == 97u32 { ret 65475u32 }
    if code == 98u32 { ret 65476u32 }
    if code == 99u32 { ret 65472u32 }
    if code == 100u32 { ret 65477u32 }
    if code == 101u32 { ret 65478u32 }
    if code == 103u32 { ret 65480u32 }
    if code == 105u32 { ret 65482u32 }
    if code == 107u32 { ret 65483u32 }
    if code == 109u32 { ret 65479u32 }
    if code == 111u32 { ret 65481u32 }
    if code == 113u32 { ret 65484u32 }
    if code == 114u32 { ret 65379u32 }
    if code == 115u32 { ret 65360u32 }
    if code == 116u32 { ret 65365u32 }
    if code == 117u32 { ret 65535u32 }
    if code == 118u32 { ret 65473u32 }
    if code == 119u32 { ret 65367u32 }
    if code == 120u32 { ret 65471u32 }
    if code == 121u32 { ret 65366u32 }
    if code == 122u32 { ret 65470u32 }
    if code == 123u32 { ret 65361u32 }
    if code == 124u32 { ret 65363u32 }
    if code == 125u32 { ret 65364u32 }
    if code == 126u32 { ret 65362u32 }
    ret 0u32
}

// The modifier flag a modifier key sets, so a flags-changed event is a press or a release of that key.
fn cocoa_modifier_flag(code: u32) -> usize {
    if code == 56u32 || code == 60u32 { ret 131072usize }
    if code == 59u32 || code == 62u32 { ret 262144usize }
    if code == 58u32 || code == 61u32 { ret 524288usize }
    if code == 55u32 || code == 54u32 { ret 1048576usize }
    if code == 57u32 { ret 65536usize }
    ret 0usize
}

// Each code point of an NSString's UTF-8, as Text events. Function keys come as private-use scalars, and control and
// command chords as control characters: neither is text.
fn cocoa_text_events(window: Window, modifiers: u8, string: usize) {
    if modifiers & 10u8 != 0u8 { ret }
    var bytes: [32]u8 = zero
    var at = 0usize
    var total = raw_strlen(msg0(string, cocoa_sel("UTF8String\x00")))
    // Decode the whole string a chunk at a time; a scalar straddling the chunk boundary is left
    // for the next chunk, so its bytes are read again rather than cut in half (#516).
    while at < total {
        let (got, ignored_total) = cocoa_read_text(string, at, bytes[0usize..32usize])
        if got == 0usize { ret }
        var pos = 0usize
        var consumed = 0usize
        while pos < got {
            let lead = u32(bytes[pos])
            var width = 1usize
            if lead >= 240u32 { width = 4usize } else {
                if lead >= 224u32 { width = 3usize } else {
                    if lead >= 192u32 { width = 2usize }
                }
            }
            // An incomplete trailing scalar: stop this chunk, resume at its first byte.
            if pos + width > got { break }
            var point = u32(bytes[pos])
            if width == 4usize {
                point = ((lead & 7u32) << 18u32) | ((u32(bytes[pos + 1usize]) & 63u32) << 12u32) | ((u32(bytes[pos + 2usize]) & 63u32) << 6u32) | (u32(bytes[pos + 3usize]) & 63u32)
            } else {
                if width == 3usize {
                    point = ((lead & 15u32) << 12u32) | ((u32(bytes[pos + 1usize]) & 63u32) << 6u32) | (u32(bytes[pos + 2usize]) & 63u32)
                } else {
                    if width == 2usize {
                        point = ((lead & 31u32) << 6u32) | (u32(bytes[pos + 1usize]) & 63u32)
                    }
                }
            }
            if point >= 32u32 && point != 127u32 && (point < 63232u32 || point > 63743u32) {
                var event: WindowEvent = zero
                event.kind = .Text
                event.window = window
                event.modifiers = modifiers
                event.codepoint = point
                cocoa_push(event)
            }
            pos += width
            consumed = pos
        }
        if consumed == 0usize { ret }
        at = at + consumed
    }
}

// What an input event means to the program; true when nothing else should see it. The rest go on to AppKit, so the
// title bar, the window buttons and dragging keep working.
fn cocoa_translate(event: usize) -> bool {
    let kind = msg0(event, cocoa_sel("type\x00"))
    let slot = cocoa_slot_of(msg0(event, cocoa_sel("window\x00")))
    if slot >= COCOA_TABLE { ret false }
    var window: Window = zero
    window.raw = cocoa_windows[slot]
    let flags = msg0(event, cocoa_sel("modifierFlags\x00"))
    let modifiers = cocoa_modifiers(flags)
    let is_down = kind == 1usize || kind == 3usize || kind == 25usize
    let is_up = kind == 2usize || kind == 4usize || kind == 26usize
    let is_move = kind == 5usize || kind == 6usize || kind == 7usize || kind == 27usize
    if is_down || is_up || is_move || kind == 22usize {
        // A resize or display transition can already be reflected in AppKit's event queue while cocoa_poll_state still
        // owes its Resize event. Read the event window directly, without mutating that post-drain state cache.
        let scale_percent = cocoa_scale_percent(cocoa_windows[slot])
        let (_, height) = cocoa_content_pixels_at_scale(slot, scale_percent)
        let at = msg_point_ret(event, cocoa_sel("locationInWindow\x00"))
        let (pointer_x, pointer_y) = window_helpers.pointer_pixels(at.x, at.y, height, scale_percent)
        var pointer: WindowEvent = zero
        pointer.window = window
        pointer.x = pointer_x
        pointer.y = pointer_y
        pointer.modifiers = modifiers
        // The title bar is above the content: AppKit's, not the program's.
        if pointer.y < 0i32 || at.x < 0.0f64 { ret false }
        if is_move {
            pointer.kind = .PointerMove
            cocoa_push(pointer)
            ret false
        }
        if kind == 22usize {
            var rows = msg_double_ret(event, cocoa_sel("scrollingDeltaY\x00"))
            if msg_bool_ret(event, cocoa_sel("hasPreciseScrollingDeltas\x00")) != 0u8 { rows = rows * 12.0f64 } else { rows = rows * 120.0f64 }
            pointer.kind = .Scroll
            pointer.delta = i32(rows)
            if pointer.delta != 0i32 { cocoa_push(pointer) }
            ret true
        }
        pointer.kind = .PointerDown
        if is_up { pointer.kind = .PointerUp }
        var button = 0u8
        if kind == 3usize || kind == 4usize { button = 1u8 }
        if kind == 25usize || kind == 26usize {
            let number = msg0(event, cocoa_sel("buttonNumber\x00"))
            if number == 2usize { button = 2u8 }
            if number == 3usize { button = 3u8 }
            if number == 4usize { button = 4u8 }
        }
        pointer.button = button
        cocoa_push(pointer)
        ret false
    }
    if kind == 10usize || kind == 11usize {
        let code = u32(msg_short_ret(event, cocoa_sel("keyCode\x00")))
        var key: WindowEvent = zero
        key.window = window
        key.modifiers = modifiers
        key.key = cocoa_keysym(code)
        key.kind = .KeyDown
        if kind == 11usize { key.kind = .KeyUp }
        if kind == 10usize { key.repeat = msg_bool_ret(event, cocoa_sel("isARepeat\x00")) != 0u8 }
        cocoa_push(key)
        if kind == 10usize { cocoa_interpret(window, modifiers, event) }
        ret true
    }
    if kind == 12usize {
        let code = u32(msg_short_ret(event, cocoa_sel("keyCode\x00")))
        let flag = cocoa_modifier_flag(code)
        if flag != 0usize {
            var key: WindowEvent = zero
            key.window = window
            key.modifiers = modifiers
            key.key = cocoa_keysym(code)
            key.kind = .KeyUp
            if flags & flag != 0usize { key.kind = .KeyDown }
            cocoa_push(key)
        }
        ret true
    }
    ret false
}

// What changed without an event: a window the user closed, focus, size and scale, and the frames owed.
fn cocoa_poll_state() {
    var at = 0usize
    while at < COCOA_TABLE {
        let handle = cocoa_windows[at]
        if handle != 0usize {
            var window: Window = zero
            window.raw = handle
            var event: WindowEvent = zero
            event.window = window
            let visible = msg_bool_ret(handle, cocoa_sel("isVisible\x00")) != 0u8
            let miniaturized = msg_bool_ret(handle, cocoa_sel("isMiniaturized\x00")) != 0u8
            if cocoa_shown[at] && !visible && !miniaturized {
                cocoa_shown[at] = false
                event.kind = .Close
                cocoa_push(event)
            }
            let key = msg_bool_ret(handle, cocoa_sel("isKeyWindow\x00")) != 0u8
            if key != cocoa_focused[at] {
                cocoa_focused[at] = key
                event.kind = .Focus
                if !key { event.kind = .Blur }
                cocoa_push(event)
            }
            cocoa_scales[at] = cocoa_scale_percent(handle)
            let (width, height) = cocoa_content_pixels(at)
            if (width != cocoa_widths[at] || height != cocoa_heights[at]) && width != 0u32 && height != 0u32 {
                cocoa_widths[at] = width
                cocoa_heights[at] = height
                event.kind = .Resize
                event.width = width
                event.height = height
                cocoa_push(event)
                cocoa_paint[at] = true
            }
            if cocoa_paint[at] && cocoa_shown[at] {
                cocoa_paint[at] = false
                var paint: WindowEvent = zero
                paint.kind = .Paint
                paint.window = window
                cocoa_push(paint)
            }
        }
        at += 1usize
    }
}

fn cocoa_pump(timeout_ns: i64) {
    let pool = objc_pool_push()
    let dates = cocoa_class("NSDate\x00")
    var date = msg0(dates, cocoa_sel("distantPast\x00"))
    if timeout_ns > 0i64 { date = msg_double(dates, cocoa_sel("dateWithTimeIntervalSinceNow:\x00"), f64(timeout_ns) / 1000000000.0f64) }
    var waiting = true
    while waiting {
        let event = msg4(cocoa_app, cocoa_sel("nextEventMatchingMask:untilDate:inMode:dequeue:\x00"), 18446744073709551615usize, date, cocoa_mode, 1usize)
        if event == 0usize {
            waiting = false
        } else {
            if !cocoa_translate(event) {
                let sent = msg1(cocoa_app, cocoa_sel("sendEvent:\x00"), event)
            }
            date = msg0(dates, cocoa_sel("distantPast\x00"))
        }
    }
    cocoa_poll_state()
    objc_pool_pop(pool)
}

// Text input (D5229). A key is handed to the window's content view through `interpretKeyEvents:` and the view answers the
// text input protocol, so the system's input methods work: a Japanese, Chinese or Korean composition ends in `insertText:` with
// the committed text, which becomes Text events, where the raw keystrokes of the composition used to. The view's class,
// `NeperTextView`, is made at run time over the content view's own class and set on every window. What the composition looks
// like while it is going (the marked text) is not shown, since a window event has no such kind (a preedit event is an API change
// for every host), and the candidate window is placed at the window's top left.
type CocoaRange = struct { location: usize, length: usize }
type CocoaTextImp = union { function: fn(usize, usize, usize, usize, usize) -> usize, bits: usize }
type CocoaTextImp7 = union { function: fn(usize, usize, usize, usize, usize, usize, usize), bits: usize }
type CocoaTextImp2 = union { function: fn(usize, usize) -> usize, bits: usize }
type CocoaRangeImp = union { function: extern fn(usize, usize) -> CocoaRange, bits: usize }
type CocoaRectImp = union { function: extern fn(usize, usize, usize, usize, usize) -> CgRect, bits: usize }

@import("/usr/lib/libobjc.A.dylib", "object_getClass")
extern fn cocoa_get_class(object: usize) -> usize

@import("/usr/lib/libobjc.A.dylib", "object_setClass")
extern fn cocoa_set_class(object: usize, class: usize) -> usize

var cocoa_text_class: usize = zero
var cocoa_marked: [16]bool = zero
var cocoa_marked_ranges: [16]CocoaRange = zero

fn cocoa_view_slot(view: usize) -> usize {
    var at = 0usize
    while at < COCOA_TABLE {
        if cocoa_windows[at] != 0usize && msg0(cocoa_windows[at], cocoa_sel("contentView\x00")) == view { ret at }
        at += 1usize
    }
    ret COCOA_TABLE
}

// Committed text, from an NSString or an NSAttributedString.
@cc(c)
fn view_insert_text(this: usize, command: usize, string: usize, location: usize, length: usize) -> usize {
    let slot = cocoa_view_slot(this)
    if slot >= COCOA_TABLE { ret 0usize }
    cocoa_marked[slot] = false
    cocoa_marked_ranges[slot] = CocoaRange { location: 0usize, length: 0usize }
    var plain = string
    let attributed = msg1(string, cocoa_sel("respondsToSelector:\x00"), cocoa_sel("string\x00"))
    if attributed & 255usize != 0usize { plain = msg0(string, cocoa_sel("string\x00")) }
    var window: Window = zero
    window.raw = cocoa_windows[slot]
    cocoa_text_events(window, 0u8, plain)
    ret 0usize
}

@cc(c)
fn view_set_marked(this: usize, command: usize, string: usize, selected: usize, length: usize, replaced: usize, replaced_length: usize) {
    let slot = cocoa_view_slot(this)
    if slot < COCOA_TABLE {
        var plain = string
        let attributed = msg1(string, cocoa_sel("respondsToSelector:\x00"), cocoa_sel("string\x00"))
        if attributed & 255usize != 0usize { plain = msg0(string, cocoa_sel("string\x00")) }
        // The view has no persistent text storage. Its marked text is the transient
        // input-method string, whose range starts at its synthetic storage origin.
        let marked_length = msg0(plain, cocoa_sel("length\x00"))
        cocoa_marked[slot] = marked_length != 0usize
        cocoa_marked_ranges[slot] = CocoaRange { location: 0usize, length: marked_length }
    }
}

@cc(c)
fn view_unmark(this: usize, command: usize) -> usize {
    let slot = cocoa_view_slot(this)
    if slot < COCOA_TABLE {
        cocoa_marked[slot] = false
        cocoa_marked_ranges[slot] = CocoaRange { location: 0usize, length: 0usize }
    }
    ret 0usize
}

@cc(c)
fn view_has_marked(this: usize, command: usize) -> usize {
    let slot = cocoa_view_slot(this)
    if slot < COCOA_TABLE && cocoa_marked[slot] { ret 1usize }
    ret 0usize
}

@cc(c)
fn view_marked_range(this: usize, command: usize) -> CocoaRange {
    let slot = cocoa_view_slot(this)
    if slot < COCOA_TABLE && cocoa_marked[slot] { ret cocoa_marked_ranges[slot] }
    // NSNotFound when nothing is marked.
    ret CocoaRange { location: 9223372036854775807usize, length: 0usize }
}

@cc(c)
fn view_selected_range(this: usize, command: usize) -> CocoaRange {
    ret CocoaRange { location: 0usize, length: 0usize }
}

@cc(c)
fn view_nothing(this: usize, command: usize) -> usize { ret 0usize }

@cc(c)
fn view_accepts_first(this: usize, command: usize) -> usize { ret 1usize }

@cc(c)
fn view_not_found(this: usize, command: usize, a: usize, b: usize, c: usize) -> usize { ret 9223372036854775807usize }

@cc(c)
fn view_substring(this: usize, command: usize, location: usize, length: usize, actual: usize) -> usize { ret 0usize }

@cc(c)
fn view_first_rect(this: usize, command: usize, location: usize, length: usize, actual: usize) -> CgRect {
    // The candidate window goes at the screen's lower left corner of the window's content: a point in the window's frame.
    let slot = cocoa_view_slot(this)
    var rect: CgRect = zero
    if slot < COCOA_TABLE {
        let frame = cocoa_rect(cocoa_windows[slot], "frame")
        rect = CgRect { x: frame.x + 20.0f64, y: frame.y + frame.h - 40.0f64, w: 1.0f64, h: 20.0f64 }
    }
    ret rect
}

fn cocoa_make_text_class(view: usize) -> usize {
    if cocoa_text_class != 0usize { ret cocoa_text_class }
    let name = "NeperTextView\x00"
    let class = cocoa_class_pair(cocoa_get_class(view), &name[0usize], 0usize)
    if class == 0usize { ret 0usize }
    var insert: CocoaTextImp = zero
    insert.function = view_insert_text
    var marked: CocoaTextImp7 = zero
    marked.function = view_set_marked
    var unmark: CocoaTextImp2 = zero
    unmark.function = view_unmark
    var has: CocoaTextImp2 = zero
    has.function = view_has_marked
    var marked_range: CocoaRangeImp = zero
    marked_range.function = view_marked_range
    var selected_range: CocoaRangeImp = zero
    selected_range.function = view_selected_range
    var nothing: CocoaTextImp2 = zero
    nothing.function = view_nothing
    var not_found: CocoaTextImp = zero
    not_found.function = view_not_found
    var substring: CocoaTextImp = zero
    substring.function = view_substring
    var first: CocoaRectImp = zero
    first.function = view_first_rect
    let object_types = "v@:@\x00"
    let one = cocoa_class_method(class, cocoa_sel("insertText:replacementRange:\x00"), insert.bits, &object_types[0usize])
    let two = cocoa_class_method(class, cocoa_sel("setMarkedText:selectedRange:replacementRange:\x00"), marked.bits, &object_types[0usize])
    let three = cocoa_class_method(class, cocoa_sel("unmarkText\x00"), unmark.bits, &object_types[0usize])
    let four = cocoa_class_method(class, cocoa_sel("hasMarkedText\x00"), has.bits, &object_types[0usize])
    let five = cocoa_class_method(class, cocoa_sel("markedRange\x00"), marked_range.bits, &object_types[0usize])
    let six = cocoa_class_method(class, cocoa_sel("selectedRange\x00"), selected_range.bits, &object_types[0usize])
    let seven = cocoa_class_method(class, cocoa_sel("validAttributesForMarkedText\x00"), nothing.bits, &object_types[0usize])
    let eight = cocoa_class_method(class, cocoa_sel("attributedSubstringForProposedRange:actualRange:\x00"), substring.bits, &object_types[0usize])
    let nine = cocoa_class_method(class, cocoa_sel("characterIndexForPoint:\x00"), not_found.bits, &object_types[0usize])
    let ten = cocoa_class_method(class, cocoa_sel("firstRectForCharacterRange:actualRange:\x00"), first.bits, &object_types[0usize])
    let eleven = cocoa_class_method(class, cocoa_sel("doCommandBySelector:\x00"), nothing.bits, &object_types[0usize])
    var accepts: CocoaTextImp2 = zero
    accepts.function = view_accepts_first
    let twelve = cocoa_class_method(class, cocoa_sel("acceptsFirstResponder\x00"), accepts.bits, &object_types[0usize])
    cocoa_class_register(class)
    cocoa_text_class = class
    ret class
}

// A key down. With an input method selected (its source id has "inputmethod" in it, as com.apple.inputmethod.Kotoeri.Japanese does)
// the key goes to the view's input context through `interpretKeyEvents:`, which commits text with insertText:; with a plain keyboard
// layout the key's own characters are the text, as before. Keys with a control or command modifier are shortcuts and carry no text.
// ponytail: the layout path is not routed through the input context because synthetic key events (a runner has no one typing) do not
// come back from it synchronously.
fn cocoa_interpret(window: Window, modifiers: u8, event: usize) {
    if modifiers & 10u8 != 0u8 { ret }
    var use_input_method = false
    let context = msg0(cocoa_class("NSTextInputContext\x00"), cocoa_sel("currentInputContext\x00"))
    if context != 0usize {
        let source = msg0(context, cocoa_sel("selectedKeyboardInputSource\x00"))
        if source != 0usize {
            var name: [96]u8 = zero
            let (length, ignored_total) = cocoa_read_text(source, 0usize, name[0usize..95usize])
            var at = 0usize
            while at + 11usize < length && at < 85usize {
                if name[at] == 105u8 && name[at + 1usize] == 110u8 && name[at + 2usize] == 112u8 && name[at + 3usize] == 117u8 && name[at + 4usize] == 116u8 && name[at + 5usize] == 109u8 && name[at + 6usize] == 101u8 && name[at + 7usize] == 116u8 && name[at + 8usize] == 104u8 && name[at + 9usize] == 111u8 && name[at + 10usize] == 100u8 { use_input_method = true }
                at += 1usize
            }
        }
    }
    if use_input_method {
        let view = msg0(window.raw, cocoa_sel("contentView\x00"))
        var one = event
        let list = msg2(cocoa_class("NSArray\x00"), cocoa_sel("arrayWithObjects:count:\x00"), mem.address_of(&one), 1usize)
        let interpreted = msg1(view, cocoa_sel("interpretKeyEvents:\x00"), list)
    } else {
        cocoa_text_events(window, modifiers, msg0(event, cocoa_sel("characters\x00")))
    }
}

// The close button asks the window's delegate, and this delegate answers no and tells the program: a Close event is a request,
// as it is on the other hosts, and the window stays until the program calls `window_close`. `[window close]` does not ask.
@import("/usr/lib/libobjc.A.dylib", "objc_allocateClassPair")
extern fn cocoa_class_pair(superclass: usize, name: *const u8, extra: usize) -> usize

@import("/usr/lib/libobjc.A.dylib", "class_addMethod")
extern fn cocoa_class_method(class: usize, selector: usize, implementation: usize, types: *const u8) -> u8

@import("/usr/lib/libobjc.A.dylib", "objc_registerClassPair")
extern fn cocoa_class_register(class: usize)

type CocoaShould = union { function: fn(usize, usize, usize) -> usize, bits: usize }

var cocoa_delegate: usize = zero

@cc(c)
fn cocoa_should_close(this: usize, command: usize, sender: usize) -> usize {
    var at = 0usize
    while at < COCOA_TABLE {
        if cocoa_windows[at] == sender {
            var window: Window = zero
            window.raw = sender
            var event: WindowEvent = zero
            event.window = window
            event.kind = .Close
            cocoa_push(event)
        }
        at += 1usize
    }
    ret 0usize
}

// The handlers `window_on_resize` registered, one a window; AppKit calls `windowDidResize:` from inside its tracking loop while
// an edge is dragged, where the poll model gets no turn, so the handler is where a program repaints live (D5856).
type CocoaResizeHandler = union { function: fn(Window, u32, u32), bits: usize }
type CocoaDidResize = union { function: fn(usize, usize, usize), bits: usize }
var cocoa_resize_handlers: [16]usize = zero

@cc(c)
fn cocoa_did_resize(this: usize, command: usize, notification: usize) {
    let window = msg0(notification, cocoa_sel("object\x00"))
    let slot = cocoa_slot_of(window)
    if slot >= COCOA_TABLE || cocoa_resize_handlers[slot] == 0usize { ret }
    cocoa_scales[slot] = cocoa_scale_percent(window)
    let (width, height) = cocoa_content_pixels(slot)
    if width == 0u32 || height == 0u32 { ret }
    var handler: CocoaResizeHandler = zero
    handler.bits = cocoa_resize_handlers[slot]
    var handle: Window = zero
    handle.raw = window
    handler.function(handle, width, height)
}

fn cocoa_make_delegate() -> usize {
    if cocoa_delegate != 0usize { ret cocoa_delegate }
    let name = "NeperWindowDelegate\x00"
    let class = cocoa_class_pair(cocoa_class("NSObject\x00"), &name[0usize], 0usize)
    if class == 0usize { ret 0usize }
    var should: CocoaShould = zero
    should.function = cocoa_should_close
    let types = "c@:@\x00"
    let added = cocoa_class_method(class, cocoa_sel("windowShouldClose:\x00"), should.bits, &types[0usize])
    var resized: CocoaDidResize = zero
    resized.function = cocoa_did_resize
    let resize_types = "v@:@\x00"
    let added_resize = cocoa_class_method(class, cocoa_sel("windowDidResize:\x00"), resized.bits, &resize_types[0usize])
    cocoa_class_register(class)
    cocoa_delegate = msg0(msg0(class, cocoa_sel("alloc\x00")), cocoa_sel("init\x00"))
    ret cocoa_delegate
}

fn window_open(a: *mem.Arena, options: WindowOptions) -> (Window, err) {
    var none: Window = zero
    // Match the portable window contract before starting AppKit or allocating an NSWindow.
    if options.width == 0u32 || options.height == 0u32 || options.width > 16384u32 || options.height > 16384u32 { ret (none, Unsupported) }
    let started = cocoa_start()
    if started != ok { ret (none, started) }
    var slot = 0usize
    while slot < COCOA_TABLE && cocoa_windows[slot] != 0usize { slot += 1usize }
    if slot == COCOA_TABLE { ret (none, OutOfMemory) }
    let pool = objc_pool_push()
    let screen = msg0(cocoa_class("NSScreen\x00"), cocoa_sel("mainScreen\x00"))
    var scale_percent = 100u32
    if screen != 0usize {
        let factor = msg_double_ret(screen, cocoa_sel("backingScaleFactor\x00"))
        if factor >= 1.0f64 { scale_percent = u32(factor * 100.0f64 + 0.5f64) }
    }
    let scale = f64(scale_percent) / 100.0f64
    var frame: CgRect = zero
    frame.x = 100.0f64 + f64(slot) * 24.0f64
    frame.y = 100.0f64 + f64(slot) * 24.0f64
    frame.w = f64(options.width) / scale
    frame.h = f64(options.height) / scale
    var style = 7usize
    if options.resizable { style = 15usize }
    let allocated = msg0(cocoa_class("NSWindow\x00"), cocoa_sel("alloc\x00"))
    let window = msg_window(allocated, cocoa_sel("initWithContentRect:styleMask:backing:defer:\x00"), frame, style, 2usize, 0i32)
    if window == 0usize {
        objc_pool_pop(pool)
        ret (none, Failed)
    }
    let kept = msg_flag(window, cocoa_sel("setReleasedWhenClosed:\x00"), 0i32)
    let moving = msg_flag(window, cocoa_sel("setAcceptsMouseMovedEvents:\x00"), 1i32)
    let title = cocoa_text(options.title)
    let titled = msg1(window, cocoa_sel("setTitle:\x00"), title)
    cf_release(title)
    let view = msg0(window, cocoa_sel("contentView\x00"))
    let wanted = msg_flag(view, cocoa_sel("setWantsLayer:\x00"), 1i32)
    let layer = msg0(view, cocoa_sel("layer\x00"))
    if layer != 0usize {
        let gravity = cocoa_text("topLeft")
        let placed = msg1(layer, cocoa_sel("setContentsGravity:\x00"), gravity)
        cf_release(gravity)
        let scaled = msg_double(layer, cocoa_sel("setContentsScale:\x00"), scale)
        let opaque = msg_flag(layer, cocoa_sel("setOpaque:\x00"), 1i32)
    }
    cocoa_windows[slot] = window
    cocoa_marked[slot] = false
    cocoa_marked_ranges[slot] = CocoaRange { location: 0usize, length: 0usize }
    let delegate = cocoa_make_delegate()
    if delegate != 0usize { let delegated = msg1(window, cocoa_sel("setDelegate:\x00"), delegate) }
    let text_class = cocoa_make_text_class(msg0(window, cocoa_sel("contentView\x00")))
    if text_class != 0usize {
        let swapped = cocoa_set_class(msg0(window, cocoa_sel("contentView\x00")), text_class)
        // The view takes the keys, so the system has a text input context for the window.
        let responder = msg1(window, cocoa_sel("makeFirstResponder:\x00"), msg0(window, cocoa_sel("contentView\x00")))
    }
    cocoa_layers[slot] = layer
    cocoa_scales[slot] = scale_percent
    cocoa_widths[slot] = options.width
    cocoa_heights[slot] = options.height
    cocoa_focused[slot] = false
    cocoa_shown[slot] = false
    cocoa_paint[slot] = false
    var handle: Window = zero
    handle.raw = window
    if options.visible {
        let ordered = msg1(window, cocoa_sel("makeKeyAndOrderFront:\x00"), 0usize)
        let active = msg_flag(cocoa_app, cocoa_sel("activateIgnoringOtherApps:\x00"), 1i32)
        cocoa_shown[slot] = true
        cocoa_paint[slot] = true
        if options.mode == .Maximized { let zoomed = msg1(window, cocoa_sel("zoom:\x00"), 0usize) }
        if options.mode == .Fullscreen { let full = msg1(window, cocoa_sel("toggleFullScreen:\x00"), 0usize) }
    }
    objc_pool_pop(pool)
    ret (handle, ok)
}

fn window_close(w: Window) -> err {
    let slot = cocoa_slot(w)
    if slot >= COCOA_TABLE { ret NotFound }
    let pool = objc_pool_push()
    let window = cocoa_windows[slot]
    ax_forget(slot)
    cocoa_shown[slot] = false
    let parent = msg0(window, cocoa_sel("parentWindow\x00"))
    if parent != 0usize { let untied = msg1(parent, cocoa_sel("removeChildWindow:\x00"), window) }
    let closed = msg0(window, cocoa_sel("close\x00"))
    let released = msg0(window, cocoa_sel("release\x00"))
    cocoa_windows[slot] = 0usize
    cocoa_marked[slot] = false
    cocoa_marked_ranges[slot] = CocoaRange { location: 0usize, length: 0usize }
    cocoa_layers[slot] = 0usize
    cocoa_resize_handlers[slot] = 0usize
    // `[window close]` may synchronously queue its Close request, and the pump may
    // already have translated other input for this window. Drop all of it before
    // the handle can be reused, preserving the ring order of other windows.
    cocoa_count = window_helpers.purge_closed_window[WindowEvent](cocoa_events[..], cocoa_head, cocoa_count, w.raw)
    objc_pool_pop(pool)
    ret ok
}

fn window_metrics(w: Window) -> (WindowMetrics, err) {
    var metrics: WindowMetrics = zero
    let slot = cocoa_slot(w)
    if slot >= COCOA_TABLE { ret (metrics, NotFound) }
    let pool = objc_pool_push()
    let window = cocoa_windows[slot]
    cocoa_scales[slot] = cocoa_scale_percent(window)
    let (width, height) = cocoa_content_pixels(slot)
    metrics.width = width
    metrics.height = height
    metrics.scale_percent = cocoa_scales[slot]
    metrics.focused = msg_bool_ret(window, cocoa_sel("isKeyWindow\x00")) != 0u8
    metrics.visible = msg_bool_ret(window, cocoa_sel("isVisible\x00")) != 0u8
    objc_pool_pop(pool)
    ret (metrics, ok)
}

fn window_title(w: Window, value: str) -> err {
    let slot = cocoa_slot(w)
    if slot >= COCOA_TABLE { ret NotFound }
    let pool = objc_pool_push()
    let title = cocoa_text(value)
    let set = msg1(cocoa_windows[slot], cocoa_sel("setTitle:\x00"), title)
    cf_release(title)
    objc_pool_pop(pool)
    ret ok
}

fn window_visible(w: Window, value: bool) -> err {
    let slot = cocoa_slot(w)
    if slot >= COCOA_TABLE { ret NotFound }
    let pool = objc_pool_push()
    if value {
        let ordered = msg1(cocoa_windows[slot], cocoa_sel("makeKeyAndOrderFront:\x00"), 0usize)
        let active = msg_flag(cocoa_app, cocoa_sel("activateIgnoringOtherApps:\x00"), 1i32)
        cocoa_shown[slot] = true
        cocoa_paint[slot] = true
    } else {
        cocoa_shown[slot] = false
        let hidden = msg1(cocoa_windows[slot], cocoa_sel("orderOut:\x00"), 0usize)
    }
    objc_pool_pop(pool)
    ret ok
}

fn window_cursor(w: Window, shape: CursorShape) -> err {
    let slot = cocoa_slot(w)
    if slot >= COCOA_TABLE { ret NotFound }
    let pool = objc_pool_push()
    let cursors = cocoa_class("NSCursor\x00")
    if shape == .Hidden {
        if !cocoa_cursor_hidden {
            cocoa_cursor_hidden = true
            let hidden = msg0(cursors, cocoa_sel("hide\x00"))
        }
        objc_pool_pop(pool)
        ret ok
    }
    if cocoa_cursor_hidden {
        cocoa_cursor_hidden = false
        let shown = msg0(cursors, cocoa_sel("unhide\x00"))
    }
    var name = "arrowCursor\x00"
    if shape == .Text { name = "IBeamCursor\x00" }
    if shape == .Hand { name = "pointingHandCursor\x00" }
    if shape == .Crosshair { name = "crosshairCursor\x00" }
    if shape == .ResizeHorizontal { name = "resizeLeftRightCursor\x00" }
    if shape == .ResizeVertical { name = "resizeUpDownCursor\x00" }
    let cursor = msg0(cursors, cocoa_sel(name))
    if cursor != 0usize {
        let applied = msg0(cursor, cocoa_sel("set\x00"))
    }
    objc_pool_pop(pool)
    ret ok
}

// A drag that starts in a window keeps going to it on macOS, so there is nothing to capture.
fn window_capture(w: Window, on: bool) -> err {
    if cocoa_slot(w) >= COCOA_TABLE { ret NotFound }
    ret ok
}

// Bgra8 packed into u32, drawn at the content's origin: a CFData copy of the pixels, a CGImage over it, and the
// layer's contents.
fn window_present(w: Window, pixels: []const u32, width: u32, height: u32) -> err {
    let slot = cocoa_slot(w)
    if slot >= COCOA_TABLE { ret NotFound }
    if width == 0u32 || height == 0u32 { ret Failed }
    let count = usize(width) * usize(height)
    if pixels.len < count { ret Failed }
    let pool = objc_pool_push()
    let data = cf_data_create(0usize, mem.address_of(&pixels[0usize]), count * 4usize)
    if data == 0usize {
        objc_pool_pop(pool)
        ret OutOfMemory
    }
    let provider = cg_provider_with_data(data)
    if provider == 0usize {
        cf_release(data)
        objc_pool_pop(pool)
        ret OutOfMemory
    }
    // 8194: little-endian 32-bit, alpha first and premultiplied, which is Bgra8 in a u32.
    let image = cg_image_create(usize(width), usize(height), 8usize, 32usize, usize(width) * 4usize, cocoa_space, 8194u32, provider, 0usize, 0i32, 0i32)
    var result = ok
    if image == 0usize || cocoa_layers[slot] == 0usize {
        result = Failed
    } else {
        let set = msg1(cocoa_layers[slot], cocoa_sel("setContents:\x00"), image)
    }
    if image != 0usize { cg_image_release(image) }
    cg_provider_release(provider)
    cf_release(data)
    objc_pool_pop(pool)
    ret result
}

// The view and the window, for a gpu surface of kind Cocoa.
// Calls `handler` with the new client size in physical pixels each time the window is resized, including while an edge is dragged.
// A dialog is a child window, which stays above its owner and moves with it. A tool window
// floats at its own place, on any screen, and hides while the program is not in front.
fn window_set_owner(w: Window, owner: Window, modal: bool, tool: bool) -> err {
    let slot = cocoa_slot(w)
    let owner_slot = cocoa_slot(owner)
    if slot >= COCOA_TABLE || owner_slot >= COCOA_TABLE || slot == owner_slot { ret NotFound }
    let pool = objc_pool_push()
    let window = cocoa_windows[slot]
    if modal {
        // Without NSWindowStyleMaskMiniaturizable (4): a minimised dialog would strand its
        // owner. The zoom button (NSWindowZoomButton, 2) goes dead with it.
        let style = msg0(window, cocoa_sel("styleMask\x00"))
        let styled = msg1(window, cocoa_sel("setStyleMask:\x00"), style - (style & 4usize))
        let zoom = msg1(window, cocoa_sel("standardWindowButton:\x00"), 2usize)
        if zoom != 0usize { let dead = msg_flag(zoom, cocoa_sel("setEnabled:\x00"), 0i32) }
    }
    if tool {
        // NSFloatingWindowLevel (3).
        let raised = msg1(window, cocoa_sel("setLevel:\x00"), 3usize)
        let hides = msg_flag(window, cocoa_sel("setHidesOnDeactivate:\x00"), 1i32)
    } else {
        // NSWindowAbove (1).
        let tied = msg2(cocoa_windows[owner_slot], cocoa_sel("addChildWindow:ordered:\x00"), window, 1usize)
    }
    objc_pool_pop(pool)
    ret ok
}

fn window_on_resize(w: Window, handler: fn(Window, u32, u32)) -> err {
    let slot = cocoa_slot(w)
    if slot >= COCOA_TABLE { ret NotFound }
    var holder: CocoaResizeHandler = zero
    holder.function = handler
    cocoa_resize_handlers[slot] = holder.bits
    ret ok
}

// (D5910) Only the Linux variant takes another host's windows.
fn window_hosted() -> bool { ret false }

fn window_native(w: Window) -> (usize, usize, err) {
    let slot = cocoa_slot(w)
    if slot >= COCOA_TABLE { ret (0usize, 0usize, NotFound) }
    let view = msg0(cocoa_windows[slot], cocoa_sel("contentView\x00"))
    ret (cocoa_windows[slot], view, ok)
}

fn window_poll(timeout_ns: i64) -> (WindowEvent, bool, err) {
    var none: WindowEvent = zero
    if !cocoa_ready { ret (none, false, Unsupported) }
    if cocoa_count == 0usize { cocoa_pump(timeout_ns) }
    if cocoa_count == 0usize { ret (none, false, ok) }
    let event = cocoa_events[cocoa_head]
    cocoa_head = (cocoa_head + 1usize) % COCOA_RING
    cocoa_count = cocoa_count - 1usize
    ret (event, true, ok)
}

// The screens, the main one (the menu bar's) first; sizes in pixels and a position from the primary's top left.
fn monitors(a: *mem.Arena, limit: usize) -> ([]const MonitorInfo, err) {
    var none: []const MonitorInfo = zero
    if limit == 0usize { ret (none, Unsupported) }
    let started = cocoa_start()
    if started != ok { ret (none, started) }
    let pool = objc_pool_push()
    let screens = msg0(cocoa_class("NSScreen\x00"), cocoa_sel("screens\x00"))
    var total = 0usize
    if screens != 0usize { total = msg0(screens, cocoa_sel("count\x00")) }
    if total > limit { total = limit }
    if total == 0usize {
        objc_pool_pop(pool)
        ret (none, NotFound)
    }
    let (list, list_error) = mem.alloc[MonitorInfo](a, total)
    if list_error != ok {
        objc_pool_pop(pool)
        ret (none, OutOfMemory)
    }
    let first = msg1(screens, cocoa_sel("objectAtIndex:\x00"), 0usize)
    let primary = cocoa_rect(first, "frame")
    var at = 0usize
    while at < total {
        let screen = msg1(screens, cocoa_sel("objectAtIndex:\x00"), at)
        let frame = cocoa_rect(screen, "frame")
        let work = cocoa_rect(screen, "visibleFrame")
        var factor = msg_double_ret(screen, cocoa_sel("backingScaleFactor\x00"))
        if factor < 1.0f64 { factor = 1.0f64 }
        var info: MonitorInfo = zero
        info.x = i32(frame.x * factor)
        info.y = i32((primary.h - frame.y - frame.h) * factor)
        info.width = u32(frame.w * factor)
        info.height = u32(frame.h * factor)
        info.work_x = i32(work.x * factor)
        info.work_y = i32((primary.h - work.y - work.h) * factor)
        info.work_width = u32(work.w * factor)
        info.work_height = u32(work.h * factor)
        info.scale_percent = u32(factor * 100.0f64 + 0.5f64)
        info.primary = at == 0usize
        list[at] = info
        at += 1usize
    }
    objc_pool_pop(pool)
    ret (list[0usize..total], ok)
}

fn clipboard_text(a: *mem.Arena) -> (str, err) {
    let started = cocoa_start()
    if started != ok { ret ("", started) }
    let pool = objc_pool_push()
    let board = msg0(cocoa_class("NSPasteboard\x00"), cocoa_sel("generalPasteboard\x00"))
    let kind = cocoa_text("public.utf8-plain-text")
    let string = msg1(board, cocoa_sel("stringForType:\x00"), kind)
    cf_release(kind)
    var text = ""
    var result = ok
    if string != 0usize {
        let pointer = msg0(string, cocoa_sel("UTF8String\x00"))
        let length = raw_strlen(pointer)
        if length != 0usize {
            let (bytes, bytes_error) = mem.alloc[u8](a, length)
            if bytes_error != ok {
                result = OutOfMemory
            } else {
                let copied = raw_memcpy(mem.address_of(&bytes[0usize]), pointer, length)
                text = bytes[0usize..length]
            }
        }
    }
    objc_pool_pop(pool)
    ret (text, result)
}

fn set_clipboard_text(value: str) -> err {
    let started = cocoa_start()
    if started != ok { ret started }
    let pool = objc_pool_push()
    let board = msg0(cocoa_class("NSPasteboard\x00"), cocoa_sel("generalPasteboard\x00"))
    let cleared = msg0(board, cocoa_sel("clearContents\x00"))
    let kind = cocoa_text("public.utf8-plain-text")
    let string = cocoa_text(value)
    let stored = msg2(board, cocoa_sel("setString:forType:\x00"), string, kind)
    cf_release(string)
    cf_release(kind)
    objc_pool_pop(pool)
    if stored & 255usize == 0usize { ret Failed }
    ret ok
}

// Accessibility (D5223): the published tree becomes NSAccessibilityElements, which VoiceOver and the other assistive tools read
// through the window's content view. The nodes arrive flat with parent ids, as on the other hosts; each becomes an element of
// `NeperAXElement` (a subclass of NSAccessibilityElement made at run time, so that a press or a step can be answered) with its role
// mapped to the NSAccessibility role, its label, value, hint, enabled and focused state and its frame in screen coordinates
// (`bounds` are in the window's points from the top left; the screen's origin is the bottom left). The elements with no parent are
// the view's accessibility children. What a tool asks for -- press, increment, decrement, focus -- is queued for
// `accessibility_take`. `accessibility_listening` is whether VoiceOver is on, so nothing is built until someone is reading.
const AX_NODES: usize = 256usize
const AX_QUEUE: usize = 16usize
type AxShould = union { function: fn(usize, usize) -> usize, bits: usize }
// An element method receives only its Objective-C object. Keep every window's published tree and request queue apart,
// then ax_push finds the element's owner instead of routing actions to whichever window published most recently.
type AxStore = struct { elements: [256]usize, ids: [256]u32, generations: [256]u32, count: usize, requests: [16]AccessibleRequest, head: usize, tail: usize }
@import("/usr/lib/libobjc.A.dylib", "objc_msgSend")
extern fn msg_frame(receiver: usize, selector: usize, rect: CgRect) -> usize

var ax_class: usize = zero
var ax_stores: [16]AxStore = zero

fn ax_release(slot: usize) {
    let store = &ax_stores[slot]
    var at = 0usize
    while at < store.count {
        let dropped = msg0(store.elements[at], cocoa_sel("release\x00"))
        store.elements[at] = 0usize
        at += 1usize
    }
    store.count = 0usize
}

// Closing a window must also drop actions that belonged to its former tree before the Cocoa slot is reused.
fn ax_forget(slot: usize) {
    ax_release(slot)
    let store = &ax_stores[slot]
    store.head = 0usize
    store.tail = 0usize
}

// Answers false when the request could not be queued (ring full or the element no
// longer published): AppKit then sees the action fail instead of a silent success.
fn ax_push(element: usize, action: u8) -> bool {
    var slot = 0usize
    while slot < COCOA_TABLE {
        let store = &ax_stores[slot]
        var at = 0usize
        while at < store.count && store.elements[at] != element { at += 1usize }
        if at < store.count {
            let next = (store.tail + 1usize) % AX_QUEUE
            if next == store.head { ret false }
            store.requests[store.tail] = AccessibleRequest { id: store.ids[at], generation: store.generations[at], action: action, value: "" }
            store.tail = next
            ret true
        }
        slot += 1usize
    }
    ret false
}

@cc(c)
fn ax_press(this: usize, command: usize) -> usize {
    if ax_push(this, 1u8) { ret 1usize }
    ret 0usize
}

@cc(c)
fn ax_increment(this: usize, command: usize) -> usize {
    if ax_push(this, 2u8) { ret 1usize }
    ret 0usize
}

@cc(c)
fn ax_decrement(this: usize, command: usize) -> usize {
    if ax_push(this, 3u8) { ret 1usize }
    ret 0usize
}

fn ax_make_class() -> usize {
    if ax_class != 0usize { ret ax_class }
    let name = "NeperAXElement\x00"
    let class = cocoa_class_pair(cocoa_class("NSAccessibilityElement\x00"), &name[0usize], 0usize)
    if class == 0usize { ret 0usize }
    var press: AxShould = zero
    press.function = ax_press
    var up: AxShould = zero
    up.function = ax_increment
    var down: AxShould = zero
    down.function = ax_decrement
    let types = "c@:\x00"
    let one = cocoa_class_method(class, cocoa_sel("accessibilityPerformPress\x00"), press.bits, &types[0usize])
    let two = cocoa_class_method(class, cocoa_sel("accessibilityPerformIncrement\x00"), up.bits, &types[0usize])
    let three = cocoa_class_method(class, cocoa_sel("accessibilityPerformDecrement\x00"), down.bits, &types[0usize])
    cocoa_class_register(class)
    ax_class = class
    ret class
}

// The NSAccessibility role of a node's role number (the order of `e.ui.accessibility.Role`).
fn ax_role(role: u8) -> str {
    if role == 3u8 { ret "AXButton" }
    if role == 4u8 || role == 18u8 { ret "AXCheckBox" }
    if role == 5u8 || role == 19u8 { ret "AXRadioButton" }
    if role == 6u8 || role == 26u8 || role == 36u8 { ret "AXStaticText" }
    if role == 7u8 { ret "AXTextField" }
    if role == 8u8 { ret "AXImage" }
    if role == 9u8 { ret "AXLink" }
    if role == 10u8 || role == 35u8 { ret "AXList" }
    if role == 12u8 { ret "AXTable" }
    if role == 13u8 || role == 11u8 || role == 29u8 { ret "AXRow" }
    if role == 14u8 || role == 31u8 || role == 32u8 { ret "AXCell" }
    if role == 15u8 { ret "AXSlider" }
    if role == 16u8 { ret "AXProgressIndicator" }
    if role == 17u8 { ret "AXScrollBar" }
    if role == 20u8 { ret "AXTabGroup" }
    if role == 21u8 { ret "AXMenu" }
    if role == 22u8 || role == 37u8 || role == 42u8 { ret "AXMenuItem" }
    if role == 25u8 { ret "AXHeading" }
    if role == 27u8 { ret "AXHelpTag" }
    if role == 28u8 || role == 43u8 { ret "AXOutline" }
    if role == 30u8 { ret "AXGrid" }
    if role == 33u8 { ret "AXSplitter" }
    if role == 38u8 { ret "AXComboBox" }
    if role == 41u8 { ret "AXMenuBar" }
    if role == 44u8 { ret "AXIncrementor" }
    ret "AXGroup"
}

fn ax_text(text: str) -> usize {
    ret cocoa_text(text)
}

fn accessibility_listening(w: Window) -> bool {
    if cocoa_slot(w) >= COCOA_TABLE { ret false }
    if cocoa_start() != ok { ret false }
    let workspace = msg0(cocoa_class("NSWorkspace\x00"), cocoa_sel("sharedWorkspace\x00"))
    ret msg_bool_ret(workspace, cocoa_sel("isVoiceOverEnabled\x00")) != 0u8
}

fn accessibility_publish(w: Window, nodes: []const AccessibleNode) -> err {
    let slot = cocoa_slot(w)
    if slot >= COCOA_TABLE { ret NotFound }
    let started = cocoa_start()
    if started != ok { ret started }
    let class = ax_make_class()
    if class == 0usize { ret Failed }
    let pool = objc_pool_push()
    let window = cocoa_windows[slot]
    let view = msg0(window, cocoa_sel("contentView\x00"))
    // A tree larger than the store is refused: silently dropping tail nodes loses them
    // from VoiceOver while publish still says ok.
    if nodes.len > AX_NODES { ret OutOfMemory }
    // The last tree is let go of; the new one is built whole.
    ax_release(slot)
    let store = &ax_stores[slot]
    let frame = cocoa_rect(window, "frame")
    let content = cocoa_rect(view, "frame")
    var count = 0usize
    while count < nodes.len && count < AX_NODES {
        let node = nodes[count]
        let element = msg0(msg0(class, cocoa_sel("alloc\x00")), cocoa_sel("init\x00"))
        store.elements[count] = element
        store.ids[count] = node.id
        store.generations[count] = node.generation
        let role = ax_text(ax_role(node.role))
        let set_role = msg1(element, cocoa_sel("setAccessibilityRole:\x00"), role)
        cf_release(role)
        if node.label.len != 0usize {
            let label = ax_text(node.label)
            let set_label = msg1(element, cocoa_sel("setAccessibilityLabel:\x00"), label)
            cf_release(label)
        }
        if node.value.len != 0usize {
            let value = ax_text(node.value)
            let set_value = msg1(element, cocoa_sel("setAccessibilityValue:\x00"), value)
            cf_release(value)
        }
        if node.hint.len != 0usize {
            let hint = ax_text(node.hint)
            let set_hint = msg1(element, cocoa_sel("setAccessibilityHelp:\x00"), hint)
            cf_release(hint)
        }
        var enabled = 1i32
        if node.flags & 1u16 != 0u16 { enabled = 0i32 }
        let set_enabled = msg_flag(element, cocoa_sel("setAccessibilityEnabled:\x00"), enabled)
        var focused = 0i32
        if node.flags & 2u16 != 0u16 { focused = 1i32 }
        let set_focused = msg_flag(element, cocoa_sel("setAccessibilityFocused:\x00"), focused)
        let area = CgRect { x: frame.x + content.x + f64(node.x), y: frame.y + content.y + content.h - f64(node.y) - f64(node.height), w: f64(node.width), h: f64(node.height) }
        let set_frame = msg_frame(element, cocoa_sel("setAccessibilityFrame:\x00"), area)
        count += 1usize
    }
    store.count = count
    // Parents and children: a node whose parent is published hangs from it, any other from the view.
    var index = 0usize
    while index < count {
        let node = nodes[index]
        var parent_at = 0usize
        var found = false
        if node.has_parent {
            while parent_at < count && !found {
                if nodes[parent_at].id == node.parent && nodes[parent_at].generation == node.parent_generation { found = true } else { parent_at += 1usize }
            }
        }
        if found {
            let set_parent = msg1(store.elements[index], cocoa_sel("setAccessibilityParent:\x00"), store.elements[parent_at])
        } else {
            let set_parent = msg1(store.elements[index], cocoa_sel("setAccessibilityParent:\x00"), view)
        }
        index += 1usize
    }
    // Each element's children, in the published order, as an array; the roots become the view's.
    index = 0usize
    while index < count {
        var kids: [256]usize = zero
        var kid_count = 0usize
        var scan = 0usize
        while scan < count {
            if nodes[scan].has_parent && nodes[scan].parent == nodes[index].id && nodes[scan].parent_generation == nodes[index].generation {
                kids[kid_count] = store.elements[scan]
                kid_count += 1usize
            }
            scan += 1usize
        }
        if kid_count != 0usize {
            let list = msg2(cocoa_class("NSArray\x00"), cocoa_sel("arrayWithObjects:count:\x00"), mem.address_of(&kids[0usize]), kid_count)
            let set_children = msg1(store.elements[index], cocoa_sel("setAccessibilityChildren:\x00"), list)
        }
        index += 1usize
    }
    var tops: [256]usize = zero
    var top_count = 0usize
    index = 0usize
    while index < count {
        var has_parent_published = false
        var scan = 0usize
        if nodes[index].has_parent {
            while scan < count && !has_parent_published {
                if nodes[scan].id == nodes[index].parent && nodes[scan].generation == nodes[index].parent_generation { has_parent_published = true }
                scan += 1usize
            }
        }
        if !has_parent_published {
            tops[top_count] = store.elements[index]
            top_count += 1usize
        }
        index += 1usize
    }
    let list = msg2(cocoa_class("NSArray\x00"), cocoa_sel("arrayWithObjects:count:\x00"), mem.address_of(&tops[0usize]), top_count)
    let set_children = msg1(view, cocoa_sel("setAccessibilityChildren:\x00"), list)
    objc_pool_pop(pool)
    ret ok
}

fn accessibility_take(w: Window) -> (AccessibleRequest, bool) {
    var request: AccessibleRequest = zero
    let slot = cocoa_slot(w)
    if slot >= COCOA_TABLE { ret (request, false) }
    let store = &ax_stores[slot]
    if store.count != 0usize { cocoa_pump(0i64) }
    if store.head == store.tail { ret (request, false) }
    request = store.requests[store.head]
    store.head = (store.head + 1usize) % AX_QUEUE
    ret (request, true)
}

// A rectangle of a frame shown on its own (`e.ui.window` reads back and blits only the changed box). This host has no
// such blit; Unsupported sends `e.ui.window` back to `window_present` with the whole frame.
fn window_present_rect(w: Window, pixels: []const u32, x: u32, y: u32, width: u32, height: u32) -> err { ret Unsupported }

