// The `e.gpu` runtime over its CPU backend (spec section 10, D778): the one device
// that always exists, at `.Cpu` index 0. `open` takes one bookkeeping block from the
// caller's arena -- the device, its queues and a handle table of MAX_BUFFERS slots --
// and every `Buf[T]` is storage from that same arena, allocated once by `alloc` or
// `upload`; `upload`, `write` and `download` are memcpys, `sync` and the waits answer
// at once because a launch has run to completion before `gpu.launch` returns.
//
// A launch is the compiler's: `gpu.launch[K](q, grid, args...)` expands into a
// generated function that turns every `Buf` argument into the slice over its
// storage (`launch_view`), packs the kernel's arguments into a block, and hands
// `launch_run` the grid, the kernel's workgroup size and frame size, and a step
// function that calls the kernel's CPU build once for one invocation. That build
// is the CPU execution model of section 10 (D780): every local lives in a frame of
// the invocation's own, the body is cut at every `gpu.barrier()`, and a step runs
// an invocation from where it stopped to its next barrier or its return, leaving
// the barrier's number -- or the done mark -- in the frame's first eight bytes.
// `launch_run` is the scheduler: workgroups in workgroup-id order, and within one,
// every runnable invocation stepped in local-id order until all have returned; before
// each step the ids are set -- this module's `gid`, `lid` and `wgid`, which a kernel
// reads as `gpu.gid.x`. Workgroup barriers wait for the group; subgroup collectives
// wait for their configured subgroup. Divergence within either scope traps here as
// `barrier`, the CPU form of the hang it causes on a device.
// The ids are set for the calling thread's launch only, so launches on two threads
// at once are the caller's race, as is every other use of a queue from two threads
// (section 10: a queue is one thread at a time). ponytail: no lock on the device
// block either; add one when a second thread opens a queue. Launch scratch is
// returned to the arena when the launch finishes (D1744).
//
// A kernel's `shared var`s live in one block per launch, handed to every step,
// filled with 0xCD before each workgroup (D781).
//
// Subgroup identity and collectives use hardware inputs and operations on Vulkan and
// the selected 8/16/32/64-lane model on the CPU. A barrier in a helper is not here yet (only the
// kernel's own body is cut). `.Cuda` and a build
// without Vulkan answer `Unsupported`.
//
// The fault buffer (contract section 1.3, D785): a check failing in a kernel's CPU
// build calls `fault`, which writes the queue's one record if none is written yet
// and counts; the invocation is marked faulted and gone. The next `sync` or
// `download` on the queue answers `Fault` once, keeps the record for `last_fault`,
// and clears the count, so the queue keeps accepting work. On the CPU the buffer is
// the queue's own state reached through `launch_queue`, since a launch runs on the
// calling thread; a device gets it as one more argument slot. The CPU build keeps
// its traps for overflow, divide, shift, narrow and slice bounds -- the checks a
// release device build has no record for either.

use e.algo.hash
use e.fs
use e.math
use e.mem
use e.os
use e.str
use e.sync as locks
use e.atomic
use e.gpu.vulkan
use e.gpu.cuda
use e.gpu.metal as mtl

type Backend = enum u8 { Cpu, Vulkan, Cuda, Metal, Gl }
type DeviceKind = enum u8 { Unknown, Cpu, Integrated, Discrete, Virtual, Other }
type DeviceKey = struct { backend: Backend, uuid: [16]u8 }
type DeviceInfo = struct { key: DeviceKey, key_valid: bool, index: u32, name: str, kind: DeviceKind, memory_bytes: u64, memory_known: bool, capabilities: []const Cap, supported: bool }
type Device = struct { state: *void }
type Queue = struct { state: *void }
type StagingLimits = struct { blocks: u32, block_bytes: usize }
type Buf[T: type] = struct { owner: u32, slot: u32, generation: u32, len: usize }
type Token = struct { owner: u32, queue: u32, serial: u64 }
type Grid = struct { x: usize, y: usize, z: usize }
type Id = struct { x: u32, y: u32, z: u32 }
type FaultKind = enum u8 { Bounds, Null, Tag, Alignment, Overflow, DivideByZero }
type FaultRecord = struct { kernel: u32, kind: FaultKind, site: u32, gid: Id }
type Cap = enum u8 { Int8, Int16, Int64, Float16, Float64, Atomic64, Subgroup, Ftz, DenormPreserve }
// Presentation (spec section 10, D791): an image is a device buffer of packed
// 32-bit pixels with a width, a height and a channel order; a target is what a
// frame is presented to -- an offscreen pair of images on every backend, a native
// surface on a driver backend -- and a frame is the image the next present shows.
type Format = enum u8 { Rgba8, Bgra8 }
type Image = struct { data: Buf[u32], width: u32, height: u32, format: Format }
type SurfaceKind = enum u8 { Offscreen, Win32, X11, Wayland, Cocoa }
type Surface = struct { kind: SurfaceKind, handle: *void, context: *void }
type Target = struct { state: *void }
type Frame = struct { image: Image, serial: u64, acquire_id: u64, target: u64 }
type Scope = enum u8 { Workgroup, Device }
error NoDevice
error AmbiguousDevice
error Unsupported
error OutOfMemory
error TooLarge
error Lost
error WrongDevice
error InvalidHandle
error Fault
error Outdated

const MAX_BUFFERS: usize = 4096usize
const MAX_DEVICES: usize = 16usize
const MAX_QUEUES: usize = 64usize
const MAX_AXIS: usize = 4294967295usize
const SUBGROUP_PC: usize = 1073741824usize
const CPU_CAPABILITIES: usize = 511usize

// One buffer slot: the storage's bytes, the element count and size, and the
// generation a handle has to carry.
// A Vulkan device's buffer is mapped host memory (D1611): `bytes` is the mapping, so a
// write, an upload and a download are the CPU's copies, and `device` is what frees it.
type Buffer = struct { bytes: []u8, count: usize, elem: usize, generation: u32, live: bool, device: vulkan.Buffer, heap_offset: usize, heap_index: usize }

// A device's state: the CPU's, or a Vulkan device's context and its pipelines, one per
// kernel module and entry it has launched (D1611).
type DeviceState = struct { arena: *mem.Arena, lock: locks.Mutex, lock_owner: Atomic[usize], lock_depth: usize, owner: u32, closed: bool, lost: bool, buffers: []Buffer, queues: u32, queue_states: [MAX_QUEUES]*QueueState, staging: [MAX_QUEUES][]vulkan.Buffer, backend: Backend, context: vulkan.Context, physical: vulkan.Physical, ordinal: u32, pipeline_modules: [16]usize, pipeline_entries: [16]str, pipelines: [16]vulkan.Pipeline, pipeline_count: usize, mock: DeviceInfo, has_mock: bool, metal: mtl.Context, heap: mtl.Buffer, heap_ends: usize, metal_pipelines: [16]mtl.Pipeline, pending_commands: [4]usize, pending_blocks: [4]mtl.Buffer, pending_queues: [4]*QueueState, pending_checks: [4]bool, pending_count: usize, more_heaps: [3]mtl.Buffer, heap_count: usize, lenient: bool, target_ids: u64 }

// A Metal device's buffers are carved from one shared heap (D5838): a kernel may not use a buffer's own address there, so an
// address is a byte offset into the heap. Its first 64 bytes are the launch's fault block.
const METAL_HEAP_BYTES: usize = 268435456usize
const METAL_HEAP_FIRST: usize = 256usize
// Up to this many heaps of METAL_HEAP_BYTES, made as the buffers need them (D5877): an address is the heap's number in its top byte
// and the offset in the rest, and a buffer lives whole in one heap.
const METAL_HEAPS: usize = 4usize
// Launches kept in flight on a Metal device (D5879): each has a fault block of 32 bytes in heap 0's first 128.
const METAL_PENDING: usize = 4usize
const METAL_CAPABILITIES: usize = 199usize

// A heap device's driver (D5889): the device, its heap and per-launch argument buffers (host-visible, mapped while they live),
// kernels compiled from the module's text by entry, a launch begun and later waited for. `e.gpu.metal` is Metal's. OpenGL's
// (GLSL 4.30 over one persistently mapped SSBO) is `x.khronos.compute`'s, which `install_gl` takes, since `e.*` cannot import
// `x.*`; until then `.Gl` has no devices.
type HeapDriver = struct {
    available: fn() -> bool,
    name: fn(mtl.Context, []u8) -> usize,
    open: fn(*mem.Arena) -> (mtl.Context, err),
    close: fn(mtl.Context),
    buffer: fn(mtl.Context, usize) -> (mtl.Buffer, err),
    free: fn(mtl.Buffer),
    compile: fn(mtl.Context, str, str) -> (mtl.Pipeline, err),
    destroy: fn(mtl.Pipeline),
    dispatch_begin: fn(mtl.Context, mtl.Pipeline, []const mtl.Buffer, mtl.Size, mtl.Size, usize) -> (usize, err),
    dispatch_wait: fn(usize) -> err,
    // `Cap` bits for this open context: a driver may learn them from its device.
    capabilities: fn(mtl.Context) -> usize,
}

var gl_driver: HeapDriver = zero
var gl_installed: bool = false

fn install_gl(driver: HeapDriver) {
    gl_driver = driver
    gl_installed = true
}

fn heap_backend(backend: Backend) -> bool { ret backend == .Metal || backend == .Gl }

fn metal_capabilities(context: mtl.Context) -> usize { ret METAL_CAPABILITIES }

fn metal_driver() -> HeapDriver {
    ret HeapDriver { available: mtl.available, name: mtl.name, open: mtl.open, close: mtl.close, buffer: mtl.buffer, free: mtl.free, compile: mtl.compile, destroy: mtl.destroy, dispatch_begin: mtl.dispatch_begin, dispatch_wait: mtl.dispatch_wait, capabilities: metal_capabilities }
}

fn driver_of(backend: Backend) -> HeapDriver {
    if backend == .Gl { ret gl_driver }
    ret metal_driver()
}

fn heap_available(backend: Backend) -> bool {
    if backend == .Gl && !gl_installed { ret false }
    let driver = driver_of(backend)
    ret driver.available()
}

type QueueState = struct { device: *DeviceState, index: u32, staging_blocks: u32, staging_bytes: usize, serial: u64, fault_count: u32, fault: FaultRecord, last: FaultRecord, has_last: bool }

// An offscreen target: two images, the front one presented, the back one acquired.
// `native` is set while a swapchain presents the target (D5928): the frame images stay the renderer's, and `present` copies the
// newest one into the swapchain image. `stale[i]` is the box of the frame that swapchain image `i` lacks (it holds a frame from
// up to `swap.count` presents ago, so a changed-box present copies the union of the boxes since it was last written).
type Damage = struct { x0: u32, y0: u32, x1: u32, y1: u32 }
type TargetState = struct { queue: *QueueState, images: [2]Image, front: usize, width: u32, height: u32, format: Format, serial: u64, acquire_id: u64, identity: u64, acquired: bool, closed: bool, native: bool, surface: usize, swap: vulkan.Swapchain, swap_mode: u32, swap_stale: bool, swap_empty: bool, stale: [8]Damage, damage: Damage, has_damage: bool, native_presents: u64, native_skips: u64, blocks: [2][]u8 }

// The invocation ids of the launch on the calling thread.
var gid: Id = zero
var lid: Id = zero
var wgid: Id = zero
var sid: u32 = zero
var subgroup_width: u32 = 32u32

var next_owner: u32 = 1u32
var open_devices: [16]*DeviceState = zero
var open_count: usize = 0usize
var registry_locks: [1]locks.Mutex = zero
var cpu_launch_locks: [1]locks.Mutex = zero

// A device operation may call another GPU operation on the same thread.
fn lock_state(state: *DeviceState) {
    let thread = os.current_thread_id()
    if thread != 0usize && atomic.load(&state.lock_owner, .Acquire) == thread {
        state.lock_depth += 1usize
        ret
    }
    locks.mutex_lock(&state.lock)
    state.lock_depth = 1usize
    atomic.store(&state.lock_owner, thread, .Release)
}

fn unlock_state(state: *DeviceState) {
    state.lock_depth -= 1usize
    if state.lock_depth == 0usize {
        atomic.store(&state.lock_owner, 0usize, .Release)
        locks.mutex_unlock(&state.lock)
    }
}

// The launch in progress: workgroup size, workgroup counts, and whether one is on.
var launch_size: [3]usize = zero
var launch_groups: [3]usize = zero
var launch_active: bool = zero
var launch_queue: *QueueState = zero
var launch_local: usize = 0usize
var subgroup_values: [1024]bool = zero
var subgroup_snapshot: [1024]bool = zero
var subgroup_active: [1024]bool = zero
var subgroup_words: [1024]u64 = zero
var subgroup_word_snapshot: [1024]u64 = zero
var subgroup_lanes: [1024]u32 = zero
var subgroup_lane_snapshot: [1024]u32 = zero

fn subgroup_record(value: bool) { subgroup_values[launch_local] = value }

fn subgroup_record32(value: u32, lane: u32) {
    subgroup_words[launch_local] = u64(value)
    subgroup_lanes[launch_local] = lane
}

fn subgroup_record64(value: u64, lane: u32) {
    subgroup_words[launch_local] = value
    subgroup_lanes[launch_local] = lane
}

fn subgroup_failure(bounds: bool) {
    var line: [80]u8 = zero
    var at = 0usize
    if bounds {
        at = write_text(line[0..], at, "trap[bounds]: subgroup source lane is not active\n")
    } else {
        at = write_text(line[0..], at, "trap[barrier]: subgroup broadcast lane is not uniform\n")
    }
    let error_output = os.stderr()
    let (written, write_error) = os.write(error_output, line[..at])
    os.exit(134i32)
}

fn subgroup_exchange(kind: u32) -> u64 {
    let first = subgroup_begin()
    var end = first + usize(subgroup_width)
    let count = launch_size[0usize] * launch_size[1usize] * launch_size[2usize]
    if end > count { end = count }
    let lane = subgroup_lane_snapshot[launch_local]
    if kind == 0u32 {
        var at = first
        while at < end {
            if subgroup_active[at] && subgroup_lane_snapshot[at] != lane { subgroup_failure(false) }
            at += 1usize
        }
    }
    if usize(lane) >= end - first || !subgroup_active[first + usize(lane)] { subgroup_failure(true) }
    ret subgroup_word_snapshot[first + usize(lane)]
}

fn subgroup_exchange32(kind: u32) -> u32 { ret u32(subgroup_exchange(kind)) }
fn subgroup_exchange64(kind: u32) -> u64 { ret subgroup_exchange(kind) }

fn subgroup_begin() -> usize { ret launch_local / usize(subgroup_width) * usize(subgroup_width) }

fn subgroup_end(first: usize) -> usize {
    var end = first + usize(subgroup_width)
    let count = launch_size[0usize] * launch_size[1usize] * launch_size[2usize]
    if end > count { end = count }
    ret end
}

fn subgroup_add_u64(a: u64, b: u64) -> u64 {
    var left = a
    var right = b
    while right != 0u64 {
        let carry = (left & right) << 1u32
        left = left ^ right
        right = carry
    }
    ret left
}

fn subgroup_reduce_u32(kind: u32) -> u32 {
    let first = subgroup_begin()
    let end = subgroup_end(first)
    var result = 0u32
    var seen = false
    var at = first
    while at < end {
        if subgroup_active[at] {
            let value = u32(subgroup_word_snapshot[at] & 4294967295u64)
            if !seen {
                result = value
                seen = true
            } else {
                if kind == 0u32 { result = u32((u64(result) + u64(value)) & 4294967295u64) }
                if kind == 1u32 && value < result { result = value }
                if kind == 2u32 && value > result { result = value }
                if kind == 3u32 { result = result & value }
                if kind == 4u32 { result = result | value }
                if kind == 5u32 { result = result ^ value }
            }
        }
        at += 1usize
    }
    ret result
}

fn subgroup_reduce_i32(kind: u32) -> i32 {
    let first = subgroup_begin()
    let end = subgroup_end(first)
    var bits = 0u32
    var result = 0i32
    var seen = false
    var at = first
    while at < end {
        if subgroup_active[at] {
            let word = u32(subgroup_word_snapshot[at] & 4294967295u64)
            let value = mem.bitcast[i32](word)
            if !seen {
                bits = word
                result = value
                seen = true
            } else {
                if kind == 0u32 { bits = u32((u64(bits) + u64(word)) & 4294967295u64) }
                if kind == 1u32 && value < result { result = value }
                if kind == 2u32 && value > result { result = value }
                if kind == 3u32 { bits = bits & word }
                if kind == 4u32 { bits = bits | word }
                if kind == 5u32 { bits = bits ^ word }
            }
        }
        at += 1usize
    }
    if kind == 1u32 || kind == 2u32 { ret result }
    ret mem.bitcast[i32](bits)
}

fn subgroup_reduce_u64(kind: u32) -> u64 {
    let first = subgroup_begin()
    let end = subgroup_end(first)
    var result = 0u64
    var seen = false
    var at = first
    while at < end {
        if subgroup_active[at] {
            let value = subgroup_word_snapshot[at]
            if !seen {
                result = value
                seen = true
            } else {
                if kind == 0u32 { result = subgroup_add_u64(result, value) }
                if kind == 1u32 && value < result { result = value }
                if kind == 2u32 && value > result { result = value }
                if kind == 3u32 { result = result & value }
                if kind == 4u32 { result = result | value }
                if kind == 5u32 { result = result ^ value }
            }
        }
        at += 1usize
    }
    ret result
}

fn subgroup_reduce_i64(kind: u32) -> i64 {
    let first = subgroup_begin()
    let end = subgroup_end(first)
    var bits = 0u64
    var result = 0i64
    var seen = false
    var at = first
    while at < end {
        if subgroup_active[at] {
            let word = subgroup_word_snapshot[at]
            let value = mem.bitcast[i64](word)
            if !seen {
                bits = word
                result = value
                seen = true
            } else {
                if kind == 0u32 { bits = subgroup_add_u64(bits, word) }
                if kind == 1u32 && value < result { result = value }
                if kind == 2u32 && value > result { result = value }
                if kind == 3u32 { bits = bits & word }
                if kind == 4u32 { bits = bits | word }
                if kind == 5u32 { bits = bits ^ word }
            }
        }
        at += 1usize
    }
    if kind == 1u32 || kind == 2u32 { ret result }
    ret mem.bitcast[i64](bits)
}

fn subgroup_reduce_f32(kind: u32) -> f32 {
    let first = subgroup_begin()
    let end = subgroup_end(first)
    var values: [64]f32 = zero
    var count = 0usize
    var at = first
    while at < end {
        if subgroup_active[at] {
            values[count] = mem.bitcast[f32](u32(subgroup_word_snapshot[at] & 4294967295u64))
            count += 1usize
        }
        at += 1usize
    }
    while count > 1usize {
        var source_at = 0usize
        var out_at = 0usize
        while source_at + 1usize < count {
            var value = values[source_at] + values[source_at + 1usize]
            if kind == 1u32 { value = math.min[f32](values[source_at], values[source_at + 1usize]) }
            if kind == 2u32 { value = math.max[f32](values[source_at], values[source_at + 1usize]) }
            values[out_at] = value
            source_at += 2usize
            out_at += 1usize
        }
        if source_at < count {
            values[out_at] = values[source_at]
            out_at += 1usize
        }
        count = out_at
    }
    ret values[0usize]
}

fn subgroup_reduce_f64(kind: u32) -> f64 {
    let first = subgroup_begin()
    let end = subgroup_end(first)
    var values: [64]f64 = zero
    var count = 0usize
    var at = first
    while at < end {
        if subgroup_active[at] {
            values[count] = mem.bitcast[f64](subgroup_word_snapshot[at])
            count += 1usize
        }
        at += 1usize
    }
    while count > 1usize {
        var source_at = 0usize
        var out_at = 0usize
        while source_at + 1usize < count {
            var value = values[source_at] + values[source_at + 1usize]
            if kind == 1u32 { value = math.min[f64](values[source_at], values[source_at + 1usize]) }
            if kind == 2u32 { value = math.max[f64](values[source_at], values[source_at + 1usize]) }
            values[out_at] = value
            source_at += 2usize
            out_at += 1usize
        }
        if source_at < count {
            values[out_at] = values[source_at]
            out_at += 1usize
        }
        count = out_at
    }
    ret values[0usize]
}

fn subgroup_vote(kind: u32) -> u64 {
    let first = subgroup_begin()
    var end = first + usize(subgroup_width)
    let count = launch_size[0usize] * launch_size[1usize] * launch_size[2usize]
    if end > count { end = count }
    var result = 0u64
    if kind == 0u32 { result = 1u64 }
    var at = first
    while at < end {
        if subgroup_active[at] {
            if kind == 0u32 && !subgroup_snapshot[at] { result = 0u64 }
            if kind == 1u32 && subgroup_snapshot[at] { result = 1u64 }
            if kind == 2u32 && subgroup_snapshot[at] { result = result | (1u64 << u32(at - first)) }
        }
        at += 1usize
    }
    ret result
}

fn capability_bit(capability: Cap) -> usize {
    if capability == .Int8 { ret 1usize }
    if capability == .Int16 { ret 2usize }
    if capability == .Int64 { ret 4usize }
    if capability == .Float16 { ret 8usize }
    if capability == .Float64 { ret 16usize }
    if capability == .Atomic64 { ret 32usize }
    if capability == .Subgroup { ret 64usize }
    if capability == .Ftz { ret 128usize }
    ret 256usize
}

fn capability_list(a: *mem.Arena, bits: usize) -> ([]const Cap, err) {
    var count = 0usize
    var bit = 1usize
    while bit <= 256usize {
        if (bits & bit) != 0usize { count += 1usize }
        bit = bit * 2usize
    }
    let (caps, caps_error) = mem.alloc[Cap](a, count)
    if caps_error != ok { ret (zero, caps_error) }
    var at = 0usize
    if (bits & 1usize) != 0usize {
        caps[at] = .Int8
        at += 1usize
    }
    if (bits & 2usize) != 0usize {
        caps[at] = .Int16
        at += 1usize
    }
    if (bits & 4usize) != 0usize {
        caps[at] = .Int64
        at += 1usize
    }
    if (bits & 8usize) != 0usize {
        caps[at] = .Float16
        at += 1usize
    }
    if (bits & 16usize) != 0usize {
        caps[at] = .Float64
        at += 1usize
    }
    if (bits & 32usize) != 0usize {
        caps[at] = .Atomic64
        at += 1usize
    }
    if (bits & 64usize) != 0usize {
        caps[at] = .Subgroup
        at += 1usize
    }
    if (bits & 128usize) != 0usize {
        caps[at] = .Ftz
        at += 1usize
    }
    if (bits & 256usize) != 0usize { caps[at] = .DenormPreserve }
    ret (caps, ok)
}

fn cpu_capabilities(a: *mem.Arena) -> ([]const Cap, err) {
    let (caps, caps_error) = capability_list(a, CPU_CAPABILITIES)
    ret (caps, caps_error)
}

fn cpu_info(a: *mem.Arena) -> (DeviceInfo, err) {
    let (caps, caps_error) = cpu_capabilities(a)
    if caps_error != ok { ret (zero, caps_error) }
    var record: DeviceInfo = zero
    // The CPU's key selects this process's CPU backend: all-zero bytes, valid (D4200).
    record.key.backend = .Cpu
    record.key_valid = true
    record.index = 0u32
    record.name = "Neper CPU"
    record.kind = .Cpu
    record.memory_bytes = 0u64
    record.memory_known = false
    record.capabilities = caps
    record.supported = true
    ret (record, ok)
}

// A Vulkan device as `devices` and `info` report it (D1611): its name, kind, memory and
// whether section 10's floor holds on it. Its key is the one D83 defers to C093.
fn vulkan_info(a: *mem.Arena, physical: vulkan.Physical, index: u32) -> (DeviceInfo, err) {
    var record: DeviceInfo = zero
    let (caps, caps_error) = capability_list(a, physical.caps)
    if caps_error != ok { ret (record, caps_error) }
    // deviceUUID when the driver reports one; otherwise no key (D4200), never a name or an
    // index dressed up as an identity.
    record.key.backend = .Vulkan
    record.key_valid = physical.device_uuid_valid
    if physical.device_uuid_valid { record.key.uuid = physical.device_uuid }
    record.index = index
    record.name = physical.name
    record.kind = .Other
    if physical.device_type == 1u32 { record.kind = .Integrated }
    if physical.device_type == 2u32 { record.kind = .Discrete }
    if physical.device_type == 3u32 { record.kind = .Virtual }
    if physical.device_type == 4u32 { record.kind = .Cpu }
    record.memory_bytes = physical.memory_bytes
    record.memory_known = true
    record.capabilities = caps
    record.supported = physical.floor
    ret (record, ok)
}

// The Mac's Metal device as `devices` and `info` report it (D5838). It has no UUID to key it by.
fn metal_info(a: *mem.Arena, backend: Backend) -> (DeviceInfo, err) {
    var record: DeviceInfo = zero
    let driver = driver_of(backend)
    let (context, context_error) = driver.open(a)
    if context_error != ok { ret (record, NoDevice) }
    let (text, text_error) = mem.alloc[u8](a, 128usize)
    if text_error != ok {
        driver.close(context)
        ret (record, text_error)
    }
    let length = driver.name(context, text)
    let capability_bits = driver.capabilities(context)
    driver.close(context)
    let (caps, caps_error) = capability_list(a, capability_bits)
    if caps_error != ok { ret (record, caps_error) }
    record.key.backend = backend
    record.key_valid = false
    record.index = 0u32
    record.name = text[0usize..length]
    record.kind = .Other
    record.memory_known = false
    record.capabilities = caps
    record.supported = true
    ret (record, ok)
}

// A Metal device opened, with its heap (D5838).
fn open_metal(a: *mem.Arena, index: u32, backend: Backend) -> (*Device, err) {
    if index != 0u32 { ret (zero, NoDevice) }
    if !heap_available(backend) { ret (zero, NoDevice) }
    let driver = driver_of(backend)
    let (context, context_error) = driver.open(a)
    if context_error != ok { ret (zero, NoDevice) }
    let (heap, heap_error) = driver.buffer(context, METAL_HEAP_BYTES)
    if heap_error != ok {
        driver.close(context)
        ret (zero, OutOfMemory)
    }
    let (device, device_error) = open_state(a, backend)
    if device_error != ok {
        driver.free(heap)
        driver.close(context)
        ret (zero, device_error)
    }
    let (state, state_error) = state_of(device)
    if state_error != ok { ret (zero, state_error) }
    defer unlock_state(state)
    state.metal = context
    state.heap = heap
    ret (device, ok)
}

// The mapping of heap `index` (0 is `heap`, the rest `more_heaps`).
fn metal_heap(state: *DeviceState, index: usize) -> mtl.Buffer {
    if index == 0usize { ret state.heap }
    ret state.more_heaps[index - 1usize]
}

// Room for `bytes`: the heap number and the offset of the first gap in an existing heap that holds them, 256-byte aligned (heap 0's
// first bytes are the launch's fault block), else in a heap made for them, or `OutOfMemory`. Every live buffer is a candidate's
// neighbour, so the search is the buffers squared.
fn metal_carve(state: *DeviceState, bytes: usize) -> (usize, usize, err) {
    let need = (bytes + 255usize) / 256usize * 256usize
    var heap_at = 0usize
    while heap_at < METAL_HEAPS {
        if heap_at == state.heap_count {
            // OpenGL's one SSBO is its whole heap: its shaders address it without a heap number (D5889).
            if state.backend != .Metal { ret (0usize, 0usize, OutOfMemory) }
            let (made, made_error) = driver_of(state.backend).buffer(state.metal, METAL_HEAP_BYTES)
            if made_error != ok { ret (0usize, 0usize, OutOfMemory) }
            state.more_heaps[heap_at - 1usize] = made
            state.heap_count += 1usize
        }
        var candidate = METAL_HEAP_FIRST
        var settled = false
        var fits = true
        while !settled {
            if candidate + need > metal_heap(state, heap_at).bytes.len {
                fits = false
                break
            }
            settled = true
            var at = 0usize
            while at < state.buffers.len {
                let held = state.buffers[at]
                if held.live && held.count != 0usize && held.heap_index == heap_at {
                    let start = state.buffers[at].heap_offset
                    let end = start + (held.count * held.elem + 255usize) / 256usize * 256usize
                    if candidate < end && start < candidate + need {
                        candidate = end
                        settled = false
                    }
                }
                at += 1usize
            }
        }
        if fits { ret (heap_at, candidate, ok) }
        heap_at += 1usize
    }
    ret (0usize, 0usize, OutOfMemory)
}

// The mock inventory (C093, the contract's `--gpu-inventory FILE`, which `neper run` hands the
// program as NEPER_GPU_INVENTORY): a text file, one device per line,
//     <vulkan|cuda> <1|0: key valid> <32 hex digits, or - for no key> <name>
// Blank lines and `#` lines are skipped. When the variable names a file it REPLACES the
// Vulkan and CUDA enumeration (`.Cpu` is untouched); a record is `Other`, supported, with no
// capabilities and no known memory, and opening one yields a CPU-backed device whose `info`
// is the record. A file that cannot be read or has a malformed line is `Unsupported`, never
// a partial list.
fn inventory_hex(byte: u8) -> u32 {
    if byte >= 48u8 && byte <= 57u8 { ret u32(byte) - 48u32 }
    if byte >= 97u8 && byte <= 102u8 { ret u32(byte) - 87u32 }
    if byte >= 65u8 && byte <= 70u8 { ret u32(byte) - 55u32 }
    ret 16u32
}

fn inventory_same(left: []const u8, right: str) -> bool {
    if left.len != right.len { ret false }
    var at = 0usize
    while at < left.len {
        if left[at] != right[at] { ret false }
        at += 1usize
    }
    ret true
}

// One inventory line: 0 a record for `wanted`, 1 a record of the other backend, 2 malformed.
fn inventory_line(a: *mem.Arena, line: []const u8, wanted: Backend) -> (u32, DeviceInfo, err) {
    var record: DeviceInfo = zero
    var first = 0usize
    while first < line.len && line[first] != 32u8 { first += 1usize }
    var named: Backend = .Cpu
    var known = false
    if inventory_same(line[0usize..first], "vulkan") {
        named = .Vulkan
        known = true
    }
    if inventory_same(line[0usize..first], "cuda") {
        named = .Cuda
        known = true
    }
    if !known { ret (2u32, record, ok) }
    var at = first + 1usize
    if at + 2usize >= line.len || line[at + 1usize] != 32u8 { ret (2u32, record, ok) }
    let valid_byte = line[at]
    if valid_byte != 48u8 && valid_byte != 49u8 { ret (2u32, record, ok) }
    at += 2usize
    var key_width = 32usize
    if line[at] == 45u8 { key_width = 1usize }
    if valid_byte == 49u8 && key_width == 1usize { ret (2u32, record, ok) }
    if at + key_width + 1usize >= line.len || line[at + key_width] != 32u8 { ret (2u32, record, ok) }
    var uuid: [16]u8 = zero
    if key_width == 32usize {
        var pair = 0usize
        while pair < 16usize {
            let high = inventory_hex(line[at + 2usize * pair])
            let low = inventory_hex(line[at + 2usize * pair + 1usize])
            if high > 15u32 || low > 15u32 { ret (2u32, record, ok) }
            uuid[pair] = u8(high * 16u32 + low)
            pair += 1usize
        }
    }
    let text = line[at + key_width + 1usize..]
    if named != wanted { ret (1u32, record, ok) }
    var (name, builder_error) = str.builder(a, text.len)
    if builder_error != ok { ret (2u32, record, builder_error) }
    var copied = 0usize
    while copied < text.len {
        let pushed = str.push_byte(&name, text[copied])
        if pushed != ok { ret (2u32, record, pushed) }
        copied += 1usize
    }
    record.key.backend = named
    record.key.uuid = uuid
    record.key_valid = valid_byte == 49u8
    record.name = str.done(&name)
    record.kind = .Other
    record.memory_known = false
    record.supported = true
    ret (0u32, record, ok)
}

// The mock records of `wanted` and whether the variable configured a mock at all.
fn inventory_records(a: *mem.Arena, wanted: Backend) -> ([]DeviceInfo, bool, err) {
    var none: []DeviceInfo = zero
    let (path, env_error) = os.env(a, "NEPER_GPU_INVENTORY")
    if env_error != ok || path.len == 0usize { ret (none, false, ok) }
    let (file, file_error) = fs.read_file(a, path, 65536usize)
    if file_error != ok { ret (none, true, Unsupported) }
    var newlines = 1usize
    var scan = 0usize
    while scan < file.len {
        if file[scan] == 10u8 { newlines += 1usize }
        scan += 1usize
    }
    let (records, records_error) = mem.alloc[DeviceInfo](a, newlines)
    if records_error != ok { ret (none, true, records_error) }
    var used = 0usize
    var start = 0usize
    var at = 0usize
    while at <= file.len {
        if at == file.len || file[at] == 10u8 {
            var stop = at
            if stop > start && file[stop - 1usize] == 13u8 { stop = stop - 1usize }
            let line = file[start..stop]
            start = at + 1usize
            if line.len > 0usize && line[0usize] != 35u8 {
                let (outcome, record, line_error) = inventory_line(a, line, wanted)
                if line_error != ok { ret (none, true, line_error) }
                if outcome == 2u32 { ret (none, true, Unsupported) }
                if outcome == 0u32 {
                    var numbered = record
                    numbered.index = u32(used)
                    records[used] = numbered
                    used += 1usize
                }
            }
        }
        at += 1usize
    }
    ret (records[0usize..used], true, ok)
}

// A CUDA device as `devices` reports it (D4705): its name, identity and memory, `supported`
// false because there is no CUDA compute backend to open it with (M4).
fn cuda_info(physical: cuda.Physical, index: u32) -> DeviceInfo {
    var record: DeviceInfo = zero
    record.key.backend = .Cuda
    record.key_valid = physical.uuid_valid
    if physical.uuid_valid { record.key.uuid = physical.uuid }
    record.index = index
    record.name = physical.name
    record.kind = .Discrete
    if physical.integrated { record.kind = .Integrated }
    record.memory_bytes = physical.memory_bytes
    record.memory_known = true
    record.supported = false
    ret record
}

// A mock record opened: the CPU device with the record as its `info`.
fn open_mock(a: *mem.Arena, record: DeviceInfo) -> (*Device, err) {
    let (device, device_error) = open(a, .Cpu, 0u32)
    if device_error != ok { ret (zero, device_error) }
    let (state, state_error) = state_of(device)
    if state_error != ok { ret (zero, state_error) }
    state.mock = record
    state.has_mock = true
    unlock_state(state)
    ret (device, ok)
}

fn devices(a: *mem.Arena, backend: Backend, limit: usize) -> ([]const DeviceInfo, err) {
    if backend != .Cpu {
        let (mocked, configured, mock_error) = inventory_records(a, backend)
        if mock_error != ok { ret (zero, mock_error) }
        if configured {
            if mocked.len > limit { ret (zero, TooLarge) }
            ret (mocked, ok)
        }
    }
    if backend == .Vulkan {
        // One past the limit shows whether the snapshot fits: past it is `TooLarge`, never a
        // truncated list presented as complete (D4200). A missing loader is a backend that
        // is absent (`Unsupported`); a loader with no device is a successful empty list.
        let checkpoint = mem.mark(a)
        let (found, found_error) = vulkan.devices(a, limit + 1usize)
        if found_error == vulkan.NoLoader {
            mem.reset(a, checkpoint)
            ret (zero, Unsupported)
        }
        if found_error == vulkan.NoDevice {
            mem.reset(a, checkpoint)
            var empty: []const DeviceInfo = zero
            ret (empty, ok)
        }
        if found_error != ok {
            mem.reset(a, checkpoint)
            if found_error == mem.Exhausted { ret (zero, found_error) }
            ret (zero, Lost)
        }
        if found.len > limit {
            mem.reset(a, checkpoint)
            ret (zero, TooLarge)
        }
        let (records, records_error) = mem.alloc[DeviceInfo](a, found.len)
        if records_error != ok { ret (zero, records_error) }
        var at = 0usize
        while at < found.len {
            let (record, record_error) = vulkan_info(a, found[at], u32(at))
            if record_error != ok { ret (zero, record_error) }
            records[at] = record
            at += 1usize
        }
        ret (records, ok)
    }
    if heap_backend(backend) {
        if !heap_available(backend) { ret (zero, Unsupported) }
        if limit < 1usize { ret (zero, TooLarge) }
        let (records, records_error) = mem.alloc[DeviceInfo](a, 1usize)
        if records_error != ok { ret (zero, records_error) }
        let (record, record_error) = metal_info(a, backend)
        if record_error != ok { ret (zero, record_error) }
        records[0usize] = record
        ret (records, ok)
    }
    if backend == .Cuda {
        // The driver's devices (D4705), reported and not openable: there is no CUDA compute
        // backend yet. The same bounded, complete snapshot as Vulkan's.
        let checkpoint = mem.mark(a)
        let (found, found_error) = cuda.devices(a, limit + 1usize)
        if found_error == cuda.NoLoader {
            mem.reset(a, checkpoint)
            ret (zero, Unsupported)
        }
        if found_error == cuda.NoDevice {
            mem.reset(a, checkpoint)
            var empty: []const DeviceInfo = zero
            ret (empty, ok)
        }
        if found_error != ok {
            mem.reset(a, checkpoint)
            if found_error == mem.Exhausted { ret (zero, found_error) }
            ret (zero, Lost)
        }
        if found.len > limit {
            mem.reset(a, checkpoint)
            ret (zero, TooLarge)
        }
        let (records, records_error) = mem.alloc[DeviceInfo](a, found.len)
        if records_error != ok { ret (zero, records_error) }
        var at = 0usize
        while at < found.len {
            records[at] = cuda_info(found[at], u32(at))
            at += 1usize
        }
        ret (records, ok)
    }
    if backend != .Cpu { ret (zero, Unsupported) }
    if limit < 1usize { ret (zero, TooLarge) }
    let (records, records_error) = mem.alloc[DeviceInfo](a, 1usize)
    if records_error != ok { ret (zero, records_error) }
    let (record, record_error) = cpu_info(a)
    if record_error != ok { ret (zero, record_error) }
    records[0usize] = record
    ret (records, ok)
}

fn state_of(device: *Device) -> (*DeviceState, err) {
    let (found, found_error) = state_lookup(device)
    if found_error != ok { ret (found, found_error) }
    if metal_finish(found) {
        unlock_state(found)
        ret (found, Lost)
    }
    ret (found, ok)
}

// The device locked, whatever its health: `close` comes through here so a device that failed still releases its resources.
fn state_lookup(device: *Device) -> (*DeviceState, err) {
    let pointer = mem.cast[*DeviceState](device.state)
    let wanted = mem.address_of(pointer)
    locks.mutex_lock(&registry_locks[0usize])
    var found: *DeviceState = zero
    var i = 0usize
    while i < open_count {
        let candidate = open_devices[i]
        if mem.address_of(candidate) == wanted {
            found = candidate
            break
        }
        i += 1usize
    }
    locks.mutex_unlock(&registry_locks[0usize])
    if mem.address_of(found) == 0usize { ret (zero, InvalidHandle) }
    lock_state(found)
    if found.closed {
        unlock_state(found)
        ret (found, InvalidHandle)
    }
    ret (found, ok)
}

fn open(a: *mem.Arena, backend: Backend, index: u32) -> (*Device, err) {
    if backend != .Cpu {
        let (mocked, configured, mock_error) = inventory_records(a, backend)
        if mock_error != ok { ret (zero, mock_error) }
        if configured {
            if usize(index) >= mocked.len { ret (zero, NoDevice) }
            let (device, device_error) = open_mock(a, mocked[usize(index)])
            ret (device, device_error)
        }
    }
    if backend == .Vulkan {
        let (device, device_error) = open_vulkan(a, index)
        ret (device, device_error)
    }
    if heap_backend(backend) {
        let (device, device_error) = open_metal(a, index, backend)
        ret (device, device_error)
    }
    if backend != .Cpu { ret (zero, Unsupported) }
    if index != 0u32 { ret (zero, NoDevice) }
    locks.mutex_lock(&cpu_launch_locks[0usize])
    defer locks.mutex_unlock(&cpu_launch_locks[0usize])
    subgroup_width = 32u32
    let checkpoint = mem.mark(a)
    let (configured, env_error) = os.env(a, "NEPER_SUBGROUP_WIDTH")
    if env_error == ok {
        var width = 0u32
        if configured.len == 1usize && configured[0usize] == 56u8 { width = 8u32 }
        if configured.len == 2usize && configured[0usize] == 49u8 {
            if configured[1usize] == 54u8 { width = 16u32 }
        }
        if configured.len == 2usize && configured[0usize] == 51u8 {
            if configured[1usize] == 50u8 { width = 32u32 }
        }
        if configured.len == 2usize && configured[0usize] == 54u8 {
            if configured[1usize] == 52u8 { width = 64u32 }
        }
        mem.reset(a, checkpoint)
        if width == 0u32 { ret (zero, Unsupported) }
        subgroup_width = width
    } else {
        // (D5910) An environment the process may not read (an Android app's /proc/self/environ) configures nothing either.
        mem.reset(a, checkpoint)
    }
    let (device, device_error) = open_state(a, .Cpu)
    ret (device, device_error)
}

// The `index`th Vulkan device (D1611): `NoDevice` without a loader or with fewer devices,
// `Unsupported` below section 10's floor.
fn open_vulkan(a: *mem.Arena, index: u32) -> (*Device, err) {
    let (found, found_error) = vulkan.devices(a, MAX_DEVICES)
    if found_error == vulkan.NoLoader || found_error == vulkan.NoDevice { ret (zero, NoDevice) }
    if found_error != ok { ret (zero, Lost) }
    if usize(index) >= found.len { ret (zero, NoDevice) }
    let (device, device_error) = open_physical(a, found[usize(index)], index)
    ret (device, device_error)
}


// Which Vulkan device `open_with` picks (D5925). `Default` prefers a supported discrete GPU and otherwise index 0:
// on an Optimus laptop the discrete RTX 3080 (index 1) renders and the Intel iGPU (index 0) drives the screen.
type DeviceChoice = enum u8 { Default, Index, Discrete, Integrated }
type OpenOptions = struct { choice: DeviceChoice, index: u32 }

// `NEPER_VK_DEVICE=<index>|discrete|integrated` as options; unset or unreadable is `Default`, an unknown word is
// `Default` as well (a typo must not take a window down).
fn open_options_from_env(a: *mem.Arena) -> OpenOptions {
    var options = OpenOptions { choice: .Default, index: 0u32 }
    let checkpoint = mem.mark(a)
    let (text, text_error) = os.env(a, "NEPER_VK_DEVICE")
    if text_error == ok {
        if str.eq(text, "discrete") { options.choice = .Discrete }
        if str.eq(text, "integrated") { options.choice = .Integrated }
        let (n, n_error) = str.parse_u64(text)
        if n_error == ok && n < 16u64 {
            options.choice = .Index
            options.index = u32(n)
        }
    }
    mem.reset(a, checkpoint)
    ret options
}

// The index of the device `options` names among `records` (supported ones only): `Default` the first discrete one else
// the first supported one, `Discrete`/`Integrated` the first of that kind, `Index` that index. False when none fits.
fn choose_device(records: []const DeviceInfo, options: OpenOptions) -> (u32, bool) {
    var first_supported = 0usize
    var has_supported = false
    var discrete = 0usize
    var has_discrete = false
    var integrated = 0usize
    var has_integrated = false
    var at = 0usize
    while at < records.len {
        if records[at].supported {
            if !has_supported {
                first_supported = at
                has_supported = true
            }
            if records[at].kind == .Discrete && !has_discrete {
                discrete = at
                has_discrete = true
            }
            if records[at].kind == .Integrated && !has_integrated {
                integrated = at
                has_integrated = true
            }
        }
        at += 1usize
    }
    if options.choice == .Index {
        if usize(options.index) < records.len && records[usize(options.index)].supported { ret (options.index, true) }
        ret (0u32, false)
    }
    if options.choice == .Discrete {
        if has_discrete { ret (u32(discrete), true) }
        ret (0u32, false)
    }
    if options.choice == .Integrated {
        if has_integrated { ret (u32(integrated), true) }
        ret (0u32, false)
    }
    if has_discrete { ret (u32(discrete), true) }
    if has_supported { ret (u32(first_supported), true) }
    ret (0u32, false)
}

// `open` of the device `options` chooses. Anything but Vulkan is `open(a, backend, 0)`. A named device that is absent is
// `NoDevice`; `Default` never fails for want of a discrete GPU, and falls back to index 0 if opening the discrete one fails.
fn open_with(a: *mem.Arena, backend: Backend, options: OpenOptions) -> (*Device, err) {
    if backend != .Vulkan {
        let (device, device_error) = open(a, backend, 0u32)
        ret (device, device_error)
    }
    let checkpoint = mem.mark(a)
    let (records, records_error) = devices(a, .Vulkan, MAX_DEVICES)
    if records_error != ok {
        mem.reset(a, checkpoint)
        // No inventory to choose from: index 0 keeps the old behaviour, including its error.
        let (device, device_error) = open(a, backend, 0u32)
        ret (device, device_error)
    }
    let (chosen, found) = choose_device(records, options)
    mem.reset(a, checkpoint)
    if !found && options.choice == .Default {
        let (device, device_error) = open(a, backend, 0u32)
        ret (device, device_error)
    }
    if !found { ret (zero, NoDevice) }
    let (device, device_error) = open(a, backend, chosen)
    if device_error != ok && options.choice == .Default && chosen != 0u32 {
        let (fallback, fallback_error) = open(a, backend, 0u32)
        ret (fallback, fallback_error)
    }
    ret (device, device_error)
}

// `open_with` under the environment's choice (`NEPER_VK_DEVICE`): what `e.ui.app` opens.
fn open_preferred(a: *mem.Arena, backend: Backend) -> (*Device, err) {
    let (device, device_error) = open_with(a, backend, open_options_from_env(a))
    ret (device, device_error)
}
// One enumerated physical device opened: below the floor is `Unsupported`.
fn open_physical(a: *mem.Arena, physical: vulkan.Physical, index: u32) -> (*Device, err) {
    if !physical.floor { ret (zero, Unsupported) }
    let (context, context_error) = vulkan.open(a, physical)
    if context_error != ok {
        // open may already have created the VkDevice before a later allocation or the
        // memory-type probe fails; release it on every error path (#34).
        vulkan.close(context)
        if context_error == vulkan.Unsupported { ret (zero, Unsupported) }
        ret (zero, Lost)
    }
    let (device, device_error) = open_state(a, .Vulkan)
    if device_error != ok {
        vulkan.close(context)
        ret (zero, device_error)
    }
    let (state, state_error) = state_of(device)
    if state_error != ok {
        vulkan.close(context)
        let closed = close(device)
        ret (zero, state_error)
    }
    defer unlock_state(state)
    state.context = context
    state.physical = physical
    state.ordinal = index
    ret (device, ok)
}

fn open_state(a: *mem.Arena, backend: Backend) -> (*Device, err) {
    // Reserve capacity before any caller-arena allocation; keeping the registry
    // lock through publication makes simultaneous opens observe the reservation.
    locks.mutex_lock(&registry_locks[0usize])
    defer locks.mutex_unlock(&registry_locks[0usize])
    if open_count >= MAX_DEVICES { ret (zero, TooLarge) }
    let (states, states_error) = mem.alloc[DeviceState](a, 1usize)
    if states_error != ok { ret (zero, states_error) }
    let (buffers, buffers_error) = mem.alloc[Buffer](a, MAX_BUFFERS)
    if buffers_error != ok { ret (zero, buffers_error) }
    var empty: []u8 = zero
    var i = 0usize
    while i < MAX_BUFFERS {
        buffers[i] = Buffer { bytes: empty, count: 0usize, elem: 0usize, generation: 1u32, live: false, device: zero, heap_offset: 0usize, heap_index: 0usize }
        i += 1usize
    }
    let state = &states[0usize]
    var empty_stage: []vulkan.Buffer = zero
    var empty_queue: *QueueState = zero
    var stage_at = 0usize
    while stage_at < MAX_QUEUES {
        state.queue_states[stage_at] = empty_queue
        state.staging[stage_at] = empty_stage
        stage_at += 1usize
    }
    state.arena = a
    state.target_ids = 0u64
    state.lock = locks.mutex()
    state.lock_owner = atomic.init(0usize)
    state.lock_depth = 0usize
    state.closed = false
    state.lost = false
    state.buffers = buffers
    state.queues = 0u32
    state.backend = backend
    var no_context: vulkan.Context = zero
    var no_physical: vulkan.Physical = zero
    state.context = no_context
    state.physical = no_physical
    state.pipeline_count = 0usize
    var no_mock: DeviceInfo = zero
    state.mock = no_mock
    state.has_mock = false
    var no_metal: mtl.Context = zero
    var no_heap: mtl.Buffer = zero
    state.metal = no_metal
    state.heap = no_heap
    state.heap_ends = 0usize
    state.pending_count = 0usize
    state.heap_count = 1usize
    state.lenient = false
    let (handles, handles_error) = mem.alloc[Device](a, 1usize)
    if handles_error != ok { ret (zero, handles_error) }
    handles[0usize] = Device { state: mem.cast[*void](state) }
    state.owner = next_owner
    next_owner += 1u32
    open_devices[open_count] = state
    open_count += 1usize
    ret (&handles[0usize], ok)
}

// The one record of `records` whose key is exactly `key` (D4200): backend and all 16 UUID
// bytes, a record without a valid key never matching. No match is `NoDevice`, several are
// `AmbiguousDevice`; an index, a name or another backend never stands in.
fn resolve_key(records: []const DeviceInfo, key: DeviceKey) -> (usize, err) {
    var found = 0usize
    var count = 0usize
    var at = 0usize
    while at < records.len {
        let record = records[at]
        if record.key_valid && record.key.backend == key.backend {
            var same = true
            var byte = 0usize
            while byte < 16usize {
                if record.key.uuid[byte] != key.uuid[byte] { same = false }
                byte += 1usize
            }
            if same {
                found = at
                count += 1usize
            }
        }
        at += 1usize
    }
    if count == 0usize { ret (0usize, NoDevice) }
    if count > 1usize { ret (0usize, AmbiguousDevice) }
    ret (found, ok)
}

fn open_id(a: *mem.Arena, key: DeviceKey) -> (*Device, err) {
    if key.backend == .Cpu {
        // The CPU's key is all zero bytes; anything else names no CPU device.
        var byte = 0usize
        while byte < 16usize {
            if key.uuid[byte] != 0u8 { ret (zero, NoDevice) }
            byte += 1usize
        }
        let (device, device_error) = open(a, .Cpu, 0u32)
        ret (device, device_error)
    }
    let (mocked, configured, mock_error) = inventory_records(a, key.backend)
    if mock_error != ok { ret (zero, mock_error) }
    if configured {
        let (picked, picked_error) = resolve_key(mocked, key)
        if picked_error != ok { ret (zero, picked_error) }
        let (device, device_error) = open_mock(a, mocked[picked])
        ret (device, device_error)
    }
    if key.backend == .Cuda {
        // A CUDA key resolves against the driver's devices exactly as a Vulkan one does, so
        // an absent or duplicated identity says so; a device that is there has no backend to
        // open it with, which is `Unsupported`.
        let checkpoint = mem.mark(a)
        let (found, found_error) = cuda.devices(a, MAX_DEVICES)
        if found_error == cuda.NoLoader {
            mem.reset(a, checkpoint)
            ret (zero, Unsupported)
        }
        if found_error == cuda.NoDevice {
            mem.reset(a, checkpoint)
            ret (zero, NoDevice)
        }
        if found_error != ok {
            mem.reset(a, checkpoint)
            ret (zero, Lost)
        }
        var cuda_records: [16]DeviceInfo = zero
        var cuda_at = 0usize
        while cuda_at < found.len && cuda_at < 16usize {
            cuda_records[cuda_at] = cuda_info(found[cuda_at], u32(cuda_at))
            cuda_at += 1usize
        }
        let (cuda_chosen, cuda_chosen_error) = resolve_key(cuda_records[..cuda_at], key)
        if cuda_chosen_error != ok { ret (zero, cuda_chosen_error) }
        ret (zero, Unsupported)
    }
    // (D5906) A heap device's record carries no key, so a key names none of them where the backend is there at all.
    if heap_backend(key.backend) {
        if heap_available(key.backend) { ret (zero, NoDevice) }
        ret (zero, Unsupported)
    }
    if key.backend != .Vulkan { ret (zero, Unsupported) }
    // Enumerate the full set so a duplicate is seen, match, then open that very handle:
    // removal or a changed identity fails instead of opening a replacement at the ordinal.
    let checkpoint = mem.mark(a)
    let (found, found_error) = vulkan.devices(a, MAX_DEVICES)
    if found_error == vulkan.NoLoader {
        mem.reset(a, checkpoint)
        ret (zero, Unsupported)
    }
    if found_error == vulkan.NoDevice {
        mem.reset(a, checkpoint)
        ret (zero, NoDevice)
    }
    if found_error != ok {
        mem.reset(a, checkpoint)
        ret (zero, Lost)
    }
    var records: [16]DeviceInfo = zero
    var at = 0usize
    while at < found.len && at < 16usize {
        let (record, record_error) = vulkan_info(a, found[at], u32(at))
        if record_error != ok { ret (zero, record_error) }
        records[at] = record
        at += 1usize
    }
    let (chosen, chosen_error) = resolve_key(records[..at], key)
    if chosen_error != ok { ret (zero, chosen_error) }
    let (device, device_error) = open_physical(a, found[chosen], u32(chosen))
    ret (device, device_error)
}

fn info(a: *mem.Arena, device: *Device) -> (DeviceInfo, err) {
    let (state, state_error) = state_of(device)
    if state_error != ok { ret (zero, state_error) }
    defer unlock_state(state)
    if state.has_mock { ret (state.mock, ok) }
    if state.backend == .Vulkan {
        let (record, record_error) = vulkan_info(a, state.physical, state.ordinal)
        ret (record, record_error)
    }
    if heap_backend(state.backend) {
        let (record, record_error) = metal_info(a, state.backend)
        ret (record, record_error)
    }
    let (record, record_error) = cpu_info(a)
    ret (record, record_error)
}

fn close(device: *Device) -> err {
    let (state, state_error) = state_lookup(device)
    if state_error != ok { ret state_error }
    defer unlock_state(state)
    let drained = metal_finish(state)
    state.closed = true
    var i = 0usize
    while i < state.buffers.len {
        if state.buffers[i].live {
            if state.backend == .Vulkan { vulkan.free(state.context, state.buffers[i].device) }
            state.buffers[i].live = false
            state.buffers[i].generation += 1u32
        }
        i += 1usize
    }
    if heap_backend(state.backend) {
        // A GL launch still in flight is waited for before its buffers go.
        if state.backend == .Gl { let finished = metal_finish(state) }
        let driver = driver_of(state.backend)
        var made_metal = 0usize
        while made_metal < state.pipeline_count {
            driver.destroy(state.metal_pipelines[made_metal])
            made_metal += 1usize
        }
        var freed_heap = 1usize
        while freed_heap < state.heap_count {
            driver.free(state.more_heaps[freed_heap - 1usize])
            freed_heap += 1usize
        }
        driver.free(state.heap)
        driver.close(state.metal)
    }
    if state.backend == .Vulkan {
        var made = 0usize
        while made < state.pipeline_count {
            vulkan.destroy(state.context, state.pipelines[made])
            made += 1usize
        }
        var stage_at = 0usize
        while stage_at < usize(state.queues) {
            let stages = state.staging[stage_at]
            var block_at = 0usize
            while block_at < stages.len {
                if stages[block_at].handle != 0usize { vulkan.free(state.context, stages[block_at]) }
                block_at += 1usize
            }
            stage_at += 1usize
        }
        vulkan.close(state.context)
    }
    // Free the registry slot: a closed device answers InvalidHandle either way (its handle and
    // tokens no longer resolve), and a process that opens and closes devices in turn (the looks
    // harness opens one per rig) must not run into MAX_DEVICES.
    locks.mutex_lock(&registry_locks[0usize])
    var at = 0usize
    while at < open_count {
        if mem.address_of(open_devices[at]) == mem.address_of(state) {
            open_devices[at] = open_devices[open_count - 1usize]
            open_count -= 1usize
            break
        }
        at += 1usize
    }
    locks.mutex_unlock(&registry_locks[0usize])
    ret ok
}

fn has(device: *Device, capability: Cap) -> bool {
    let (state, state_error) = state_of(device)
    if state_error != ok { ret false }
    defer unlock_state(state)
    var available = CPU_CAPABILITIES
    if state.backend == .Vulkan { available = state.physical.caps }
    if heap_backend(state.backend) {
        let driver = driver_of(state.backend)
        available = driver.capabilities(state.metal)
    }
    ret (available & capability_bit(capability)) != 0usize
}

fn queue(device: *Device) -> (*Queue, err) {
    let (q, queue_error) = queue_with(device, StagingLimits { blocks: 4u32, block_bytes: 16777216usize })
    ret (q, queue_error)
}

fn queue_with(device: *Device, limits: StagingLimits) -> (*Queue, err) {
    if limits.blocks == 0u32 || limits.block_bytes == 0usize || limits.block_bytes > MAX_AXIS / usize(limits.blocks) { ret (zero, TooLarge) }
    let (state, state_error) = state_of(device)
    if state_error != ok { ret (zero, state_error) }
    defer unlock_state(state)
    if usize(state.queues) >= MAX_QUEUES { ret (zero, TooLarge) }
    let (states, states_error) = mem.alloc[QueueState](state.arena, 1usize)
    if states_error != ok { ret (zero, states_error) }
    states[0usize] = QueueState { device: state, index: state.queues, staging_blocks: limits.blocks, staging_bytes: limits.block_bytes, serial: 0u64, fault_count: 0u32, fault: zero, last: zero, has_last: false }
    let (handles, handles_error) = mem.alloc[Queue](state.arena, 1usize)
    if handles_error != ok { ret (zero, handles_error) }
    handles[0usize] = Queue { state: mem.cast[*void](&states[0usize]) }
    state.queue_states[usize(state.queues)] = &states[0usize]
    state.queues += 1u32
    ret (&handles[0usize], ok)
}

fn queue_state(q: *Queue) -> (*QueueState, err) {
    let state = mem.cast[*QueueState](q.state)
    if mem.address_of(state) == 0usize { ret (zero, InvalidHandle) }
    lock_state(state.device)
    if state.device.closed {
        unlock_state(state.device)
        ret (state, InvalidHandle)
    }
    if metal_finish(state.device) {
        unlock_state(state.device)
        ret (state, Lost)
    }
    ret (state, ok)
}

// The live slot a handle names on this queue's device.
fn slot_of(state: *QueueState, owner: u32, slot: u32, generation: u32) -> (usize, err) {
    if owner != state.device.owner { ret (0usize, WrongDevice) }
    if usize(slot) >= state.device.buffers.len { ret (0usize, InvalidHandle) }
    let buffer = state.device.buffers[usize(slot)]
    if !buffer.live || buffer.generation != generation { ret (0usize, InvalidHandle) }
    ret (usize(slot), ok)
}

fn alloc[T: type](q: *Queue, n: usize) -> (Buf[T], err) {
    let (made, made_error) = alloc_in[T](q, n, false)
    ret (made, made_error)
}

// `host` marks a buffer the host reads back or fills in bulk (a frame image): on Vulkan it comes from the
// host-cached memory type, see `vulkan.Context.host_type`. Every other backend ignores it.
fn alloc_in[T: type](q: *Queue, n: usize, host: bool) -> (Buf[T], err) {
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret (zero, state_error) }
    defer unlock_state(state.device)
    let elem = mem.size_of[T]()
    if elem == 0usize || n > MAX_AXIS / elem { ret (zero, TooLarge) }
    var slot = 0usize
    while slot < state.device.buffers.len && state.device.buffers[slot].live { slot += 1usize }
    if slot >= state.device.buffers.len { ret (zero, TooLarge) }
    let a = state.device.arena
    let generation = state.device.buffers[slot].generation
    // A Vulkan buffer's bytes are its mapping (D1611).
    if state.device.backend == .Vulkan {
        var made: vulkan.Buffer = zero
        var made_error = ok
        if host { (made, made_error) = vulkan.host_buffer(a, state.device.context, n * elem) } else { (made, made_error) = vulkan.buffer(a, state.device.context, n * elem) }
        if made_error != ok { ret (zero, OutOfMemory) }
        state.device.buffers[slot] = Buffer { bytes: made.bytes, count: n, elem: elem, generation: generation, live: true, device: made, heap_offset: 0usize, heap_index: 0usize }
        ret (Buf[T] { owner: state.device.owner, slot: u32(slot), generation: generation, len: n }, ok)
    }
    // A Metal buffer is a piece of the device's heap: its bytes are the heap's mapping there (D5838).
    if heap_backend(state.device.backend) {
        let (heap_at, offset, carve_error) = metal_carve(state.device, n * elem)
        if carve_error != ok { ret (zero, OutOfMemory) }
        var held: []u8 = zero
        if n > 0usize {
            held = metal_heap(state.device, heap_at).bytes[offset..offset + n * elem]
            var clear_at = 0usize
            while clear_at < held.len {
                held[clear_at] = 0u8
                clear_at += 1usize
            }
        }
        state.device.buffers[slot] = Buffer { bytes: held, count: n, elem: elem, generation: generation, live: true, device: zero, heap_offset: offset, heap_index: heap_at }
        ret (Buf[T] { owner: state.device.owner, slot: u32(slot), generation: generation, len: n }, ok)
    }
    let (storage, storage_error) = mem.alloc[T](a, n)
    if storage_error != ok { ret (zero, storage_error) }
    // The storage is the arena's top: its bytes are the last `n * elem` allocated.
    var bytes: []u8 = zero
    if n > 0usize { bytes = mem.view(a, a.off - n * elem, n * elem) }
    state.device.buffers[slot] = Buffer { bytes: bytes, count: n, elem: elem, generation: generation, live: true, device: zero, heap_offset: 0usize, heap_index: 0usize }
    ret (Buf[T] { owner: state.device.owner, slot: u32(slot), generation: generation, len: n }, ok)
}

// The bytes of a host slice, through an arena laid over its storage.
fn host_bytes[T: type](src: []const T) -> []u8 {
    if src.len == 0usize { ret zero }
    let elem = mem.size_of[T]()
    var over: mem.Arena = zero
    over.base = mem.cast[*u8](&src[0usize])
    over.cap = src.len * elem
    over.off = src.len * elem
    ret mem.view(&over, 0usize, src.len * elem)
}

fn upload[T: type](q: *Queue, src: []const T) -> (Buf[T], err) {
    let (buf, alloc_error) = alloc[T](q, src.len)
    if alloc_error != ok { ret (zero, alloc_error) }
    let write_error = write[T](q, buf, 0usize, src)
    if write_error != ok {
        let (state, state_error) = queue_state(q)
        if state_error == ok {
            defer unlock_state(state.device)
            let slot = &state.device.buffers[usize(buf.slot)]
            if slot.live && slot.generation == buf.generation {
                if state.device.backend == .Vulkan { vulkan.free(state.device.context, slot.device) }
                slot.live = false
                slot.generation += 1u32
            }
        }
        ret (zero, write_error)
    }
    ret (buf, ok)
}

fn len[T: type](buf: Buf[T]) -> usize {
    ret buf.len
}

// Allocate every configured driver block together, so an upload cannot grow a
// queue's staging pool after first use. The queue lock keeps this pool exclusive.
fn staging_pool(state: *QueueState) -> err {
    let staging = state.device.staging[usize(state.index)]
    if staging.len != 0usize { ret ok }
    let (blocks, blocks_error) = mem.alloc[vulkan.Buffer](state.device.arena, usize(state.staging_blocks))
    if blocks_error != ok { ret OutOfMemory }
    var made = 0usize
    while made < blocks.len {
        let (made_block, make_error) = vulkan.host_buffer(state.device.arena, state.device.context, state.staging_bytes)
        if make_error != ok {
            var cleanup = 0usize
            while cleanup < made {
                vulkan.free(state.device.context, blocks[cleanup])
                cleanup += 1usize
            }
            ret OutOfMemory
        }
        blocks[made] = made_block
        made += 1usize
    }
    state.device.staging[usize(state.index)] = blocks
    ret ok
}

fn write[T: type](q: *Queue, dst: Buf[T], off: usize, src: []const T) -> err {
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret state_error }
    defer unlock_state(state.device)
    let (slot, slot_error) = slot_of(state, dst.owner, dst.slot, dst.generation)
    if slot_error != ok { ret slot_error }
    let buffer = state.device.buffers[slot]
    if off > buffer.count || src.len > buffer.count - off { ret TooLarge }
    if src.len == 0usize { ret ok }
    let elem = buffer.elem
    let input = host_bytes[T](src)
    if state.device.backend == .Vulkan {
        let block_count = usize(state.staging_blocks)
        if input.len > state.staging_bytes * block_count { ret TooLarge }
        let pool_error = staging_pool(state)
        if pool_error != ok { ret pool_error }
        var copied = 0usize
        var block_at = 0usize
        while copied < input.len {
            var chunk = input.len - copied
            if chunk > state.staging_bytes { chunk = state.staging_bytes }
            let stage = state.device.staging[usize(state.index)][block_at]
            copy_bytes(stage.bytes[..chunk], input[copied..copied + chunk])
            let at = off * elem + copied
            copy_bytes(buffer.bytes[at..at + chunk], stage.bytes[..chunk])
            copied += chunk
            block_at += 1usize
        }
        ret ok
    }
    copy_bytes(buffer.bytes[off * elem..(off + src.len) * elem], input)
    ret ok
}

fn token(q: *Queue) -> (Token, err) {
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret (zero, state_error) }
    defer unlock_state(state.device)
    ret (Token { owner: state.device.owner, queue: state.index, serial: state.serial }, ok)
}

// Resolves a token's issuing queue while keeping its device locked.
fn token_queue(token_value: Token) -> (*QueueState, err) {
    locks.mutex_lock(&registry_locks[0usize])
    var found: *DeviceState = zero
    var i = 0usize
    while i < open_count {
        if open_devices[i].owner == token_value.owner {
            found = open_devices[i]
            break
        }
        i += 1usize
    }
    locks.mutex_unlock(&registry_locks[0usize])
    if mem.address_of(found) == 0usize { ret (zero, InvalidHandle) }
    lock_state(found)
    if found.closed {
        unlock_state(found)
        ret (zero, InvalidHandle)
    }
    if metal_finish(found) {
        unlock_state(found)
        ret (zero, Lost)
    }
    if usize(token_value.queue) >= usize(found.queues) {
        unlock_state(found)
        ret (zero, InvalidHandle)
    }
    let state = found.queue_states[usize(token_value.queue)]
    // Serial 0 is the point before a queue's first submission. It names something only while the
    // queue is still there: `token()` on a queue that has launched nothing answers exactly that,
    // and gpu_cpu pins that its waits then find the dependency already satisfied. Once the queue
    // has advanced, a serial-0 token is stale work that never existed, which gpu_present pins as
    // InvalidHandle (#642). Anything past the queue's latest serial is refused either way, since
    // it would name work that has not happened yet.
    let stale_zero = token_value.serial == 0u64 && state.serial != 0u64
    if mem.address_of(state) == 0usize || stale_zero || token_value.serial > state.serial {
        unlock_state(found)
        ret (zero, InvalidHandle)
    }
    ret (state, ok)
}

fn wait_for(q: *Queue, dependency: Token) -> err {
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret state_error }
    defer unlock_state(state.device)
    if dependency.owner != state.device.owner { ret WrongDevice }
    let (dependency_state, dependency_error) = token_queue(dependency)
    if dependency_error != ok { ret dependency_error }
    defer unlock_state(dependency_state.device)
    ret ok
}

fn done(token_value: Token) -> (bool, err) {
    let (state, state_error) = token_queue(token_value)
    if state_error != ok { ret (false, state_error) }
    defer unlock_state(state.device)
    // Every submission on the CPU backend has completed before its launch returned.
    ret (true, ok)
}

fn wait(token_value: Token) -> err {
    let (finished, done_error) = done(token_value)
    if done_error != ok { ret done_error }
    if !finished { ret Lost }
    ret ok
}

// The queue's fault, reported once: `Fault`, the record kept for `last_fault`.
fn report_fault(state: *QueueState) -> err {
    if state.fault_count == 0u32 { ret ok }
    state.last = state.fault
    state.has_last = true
    state.fault_count = 0u32
    ret Fault
}

// The record behind the last `Fault` this queue answered; `false` before one.
fn last_fault(q: *Queue) -> (FaultRecord, bool) {
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret (zero, false) }
    defer unlock_state(state.device)
    if !state.has_last { ret (zero, false) }
    ret (state.last, true)
}

// Called from a kernel's fault path (D785): `kind` is the `FaultKind` value.
fn fault(kind: u32, site: u32) {
    if !launch_active { ret }
    let state = launch_queue
    state.fault_count += 1u32
    if state.fault_count != 1u32 { ret }
    var fault_kind: FaultKind = .Bounds
    if kind == 1u32 { fault_kind = .Null }
    if kind == 2u32 { fault_kind = .Tag }
    if kind == 3u32 { fault_kind = .Alignment }
    if kind == 4u32 { fault_kind = .Overflow }
    if kind == 5u32 { fault_kind = .DivideByZero }
    state.fault = FaultRecord { kernel: u32(state.serial), kind: fault_kind, site: site, gid: gid }
}

// A byte copy eight at a time: `mem.copy[u8]` moves a byte per iteration, and a
// frame's download through it was a quarter of the frame (D914).
fn copy_bytes(dst: []u8, src: []const u8) {
    var count = src.len
    if dst.len < count { count = dst.len }
    var at = 0usize
    // A u64 dereference needs both addresses aligned. The byte loop takes the prefix
    // that makes them so (and a tail a multiple of eight leaves); callers pass arbitrary
    // slices, such as write[u8] with a source starting at byte 1 (#645).
    while at < count && (mem.address_of(&dst[at]) % 8usize != 0usize || mem.address_of(&src[at]) % 8usize != 0usize) {
        dst[at] = src[at]
        at += 1usize
    }
    while at + 8usize <= count {
        let to = mem.cast[*u64](&dst[at])
        let from = mem.cast[*const u64](&src[at])
        *to = *from
        at += 8usize
    }
    while at < count {
        dst[at] = src[at]
        at += 1usize
    }
}

fn download[T: type](q: *Queue, src: Buf[T], dst: []T) -> err {
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret state_error }
    defer unlock_state(state.device)
    try report_fault(state)
    let (slot, slot_error) = slot_of(state, src.owner, src.slot, src.generation)
    if slot_error != ok { ret slot_error }
    let buffer = state.device.buffers[slot]
    if dst.len < buffer.count { ret TooLarge }
    if buffer.count == 0usize { ret ok }
    copy_bytes(host_bytes[T](dst[..buffer.count]), buffer.bytes)
    ret ok
}

fn sync(q: *Queue) -> err {
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret state_error }
    defer unlock_state(state.device)
    ret report_fault(state)
}

fn release[T: type](q: *Queue, buf: Buf[T]) -> err {
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret state_error }
    defer unlock_state(state.device)
    let (slot, slot_error) = slot_of(state, buf.owner, buf.slot, buf.generation)
    if slot_error != ok { ret slot_error }
    var empty: []u8 = zero
    if state.device.backend == .Vulkan { vulkan.free(state.device.context, state.device.buffers[slot].device) }
    state.device.buffers[slot].live = false
    state.device.buffers[slot].generation += 1u32
    state.device.buffers[slot].bytes = empty
    state.device.buffers[slot].count = 0usize
    ret ok
}

fn grid1(x: usize) -> Grid {
    ret Grid { x: x, y: 1usize, z: 1usize }
}

fn grid2(x: usize, y: usize) -> Grid {
    ret Grid { x: x, y: y, z: 1usize }
}

fn grid3(x: usize, y: usize, z: usize) -> Grid {
    ret Grid { x: x, y: y, z: z }
}

// ------------------------------------------------------------ presentation

const MAX_IMAGE_SIDE: u32 = 16384u32

fn image(q: *Queue, width: u32, height: u32, format: Format) -> (Image, err) {
    if width == 0u32 || height == 0u32 || width > MAX_IMAGE_SIDE || height > MAX_IMAGE_SIDE { ret (zero, TooLarge) }
    let (data, data_error) = alloc_in[u32](q, usize(width) * usize(height), true)
    if data_error != ok { ret (zero, data_error) }
    ret (Image { data: data, width: width, height: height, format: format }, ok)
}

// `src` is `width * height` pixels, row-major and tightly packed, written at (x, y).
// An image is a host-visible mapped buffer on every backend, so the pixels are copied straight into it.
// The generic `write` stages each row through a second mapped block first; that second copy reads the
// staging memory back, which cost 106 ms for a 6.4 MB frame on Intel Iris Xe (the old uncached type) and
// is pure overhead for a buffer the host owns anyway. Staging limits therefore do not apply to images.
fn write_image(q: *Queue, dst: Image, x: u32, y: u32, width: u32, height: u32, src: []const u32) -> err {
    if x > dst.width || width > dst.width - x || y > dst.height || height > dst.height - y { ret TooLarge }
    if src.len != usize(width) * usize(height) { ret TooLarge }
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret state_error }
    defer unlock_state(state.device)
    let (slot, slot_error) = slot_of(state, dst.data.owner, dst.data.slot, dst.data.generation)
    if slot_error != ok { ret slot_error }
    let bytes = state.device.buffers[slot].bytes
    if src.len == 0usize { ret ok }
    let from = host_bytes[u32](src)
    let row_bytes = usize(width) * 4usize
    if width == dst.width {
        let at = usize(y) * row_bytes
        copy_bytes(bytes[at..at + from.len], from)
        ret ok
    }
    var row = 0usize
    while row < usize(height) {
        let at = ((usize(y) + row) * usize(dst.width) + usize(x)) * 4usize
        copy_bytes(bytes[at..at + row_bytes], from[row * row_bytes..(row + 1usize) * row_bytes])
        row += 1usize
    }
    ret ok
}

// The rectangle (x, y, width, height) of `src` into `dst`, tightly packed (`width * height` pixels), so a
// presenter reads back only what changed instead of the whole frame.
fn read_image_rect(q: *Queue, src: Image, x: u32, y: u32, width: u32, height: u32, dst: []u32) -> err {
    if x > src.width || width > src.width - x || y > src.height || height > src.height - y { ret TooLarge }
    if dst.len < usize(width) * usize(height) { ret TooLarge }
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret state_error }
    defer unlock_state(state.device)
    try report_fault(state)
    let (slot, slot_error) = slot_of(state, src.data.owner, src.data.slot, src.data.generation)
    if slot_error != ok { ret slot_error }
    let bytes = state.device.buffers[slot].bytes
    if width == 0u32 || height == 0u32 { ret ok }
    let into = host_bytes[u32](dst[..usize(width) * usize(height)])
    let row_bytes = usize(width) * 4usize
    var row = 0usize
    while row < usize(height) {
        let at = ((usize(y) + row) * usize(src.width) + usize(x)) * 4usize
        copy_bytes(into[row * row_bytes..(row + 1usize) * row_bytes], bytes[at..at + row_bytes])
        row += 1usize
    }
    ret ok
}

fn read_image(q: *Queue, src: Image, dst: []u32) -> err {
    ret download[u32](q, src.data, dst)
}

fn release_image(q: *Queue, img: Image) -> err {
    ret release[u32](q, img.data)
}

fn target_state(t: *Target) -> (*TargetState, err) {
    let state = mem.cast[*TargetState](t.state)
    if mem.address_of(state) == 0usize { ret (zero, InvalidHandle) }
    let (_, queue_error) = queue_state_of(state.queue)
    if queue_error != ok { ret (state, queue_error) }
    if state.closed {
        unlock_state(state.queue.device)
        ret (state, InvalidHandle)
    }
    ret (state, ok)
}

fn queue_state_launch(q: *Queue) -> (*QueueState, err) {
    let state = mem.cast[*QueueState](q.state)
    if mem.address_of(state) == 0usize { ret (zero, InvalidHandle) }
    lock_state(state.device)
    if state.device.closed {
        unlock_state(state.device)
        ret (state, InvalidHandle)
    }
    ret (state, ok)
}

fn queue_state_of(state: *QueueState) -> (*QueueState, err) {
    lock_state(state.device)
    if state.device.closed {
        unlock_state(state.device)
        ret (state, InvalidHandle)
    }
    if metal_finish(state.device) {
        unlock_state(state.device)
        ret (state, Lost)
    }
    ret (state, ok)
}

fn target_images(state: *TargetState, width: u32, height: u32) -> err {
    var handle = Queue { state: mem.cast[*void](state.queue) }
    let (front, front_error) = image(&handle, width, height, state.format)
    if front_error != ok { ret front_error }
    let (back, back_error) = image(&handle, width, height, state.format)
    if back_error != ok {
        let abandoned = release_image(&handle, front)
        ret back_error
    }
    state.images[0usize] = front
    state.images[1usize] = back
    state.width = width
    state.height = height
    ret ok
}

// A native surface needs a driver backend; the CPU device presents offscreen only.
fn open_target(q: *Queue, surface: Surface, width: u32, height: u32, format: Format) -> (*Target, err) {
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret (zero, state_error) }
    defer unlock_state(state.device)
    var wants_native = false
    if surface.kind != .Offscreen {
        // A Win32 surface (D5928): a Vulkan device whose queue can present to the window; anything else stays unsupported.
        if surface.kind != .Win32 || state.device.backend != .Vulkan || mem.address_of(surface.handle) == 0usize || format != .Bgra8 { ret (zero, Unsupported) }
        wants_native = true
    }
    let target_mark = mem.mark(state.device.arena)
    let (states, states_error) = mem.alloc[TargetState](state.device.arena, 1usize)
    if states_error != ok {
        mem.reset(state.device.arena, target_mark)
        ret (zero, states_error)
    }
    state.device.target_ids += 1u64
    let identity = state.device.target_ids
    states[0usize] = TargetState { queue: state, images: zero, front: 0usize, width: 0u32, height: 0u32, format: format, serial: 0u64, acquire_id: 0u64, identity: identity, acquired: false, closed: false, native: false, surface: 0usize, swap: zero, swap_mode: 4294967295u32, swap_stale: false, swap_empty: false, stale: zero, damage: zero, has_damage: false, native_presents: 0u64, native_skips: 0u64, blocks: zero }
    let images_error = target_images(&states[0usize], width, height)
    if images_error != ok {
        mem.reset(state.device.arena, target_mark)
        ret (zero, images_error)
    }
    if wants_native {
        let native_error = native_open(&states[0usize], surface, width, height, format)
        if native_error != ok {
            var image_handle = Queue { state: mem.cast[*void](state) }
            let dropped_front = release_image(&image_handle, states[0usize].images[0usize])
            let dropped_back = release_image(&image_handle, states[0usize].images[1usize])
            mem.reset(state.device.arena, target_mark)
            ret (zero, native_error)
        }
    }
    let (handles, handles_error) = mem.alloc[Target](state.device.arena, 1usize)
    if handles_error != ok {
        var handle = Queue { state: mem.cast[*void](state) }
        let abandoned_front = release_image(&handle, states[0usize].images[0usize])
        let abandoned_back = release_image(&handle, states[0usize].images[1usize])
        mem.reset(state.device.arena, target_mark)
        ret (zero, handles_error)
    }
    handles[0usize] = Target { state: mem.cast[*void](&states[0usize]) }
    ret (&handles[0usize], ok)
}

// ----------------------------------------------------------- swapchain presentation (D5928)

// NEPER_PRESENT_MODE=fifo|mailbox|immediate picks the swapchain's present mode for measuring; unset is the best of
// MAILBOX, IMMEDIATE, FIFO, which never paces a 15 fps interface to the display's refresh.
fn present_mode_from_env(a: *mem.Arena) -> u32 {
    var mode = 4294967295u32
    let checkpoint = mem.mark(a)
    let (text, text_error) = os.env(a, "NEPER_PRESENT_MODE")
    if text_error == ok {
        if str.eq(text, "immediate") { mode = 0u32 }
        if str.eq(text, "mailbox") { mode = 1u32 }
        if str.eq(text, "fifo") { mode = 2u32 }
    }
    mem.reset(a, checkpoint)
    ret mode
}

fn full_damage(state: *TargetState) -> Damage {
    ret Damage { x0: 0u32, y0: 0u32, x1: state.width, y1: state.height }
}

fn damage_union(left: Damage, right: Damage) -> Damage {
    if left.x1 <= left.x0 || left.y1 <= left.y0 { ret right }
    if right.x1 <= right.x0 || right.y1 <= right.y0 { ret left }
    var x0 = left.x0
    var y0 = left.y0
    var x1 = left.x1
    var y1 = left.y1
    if right.x0 < x0 { x0 = right.x0 }
    if right.y0 < y0 { y0 = right.y0 }
    if right.x1 > x1 { x1 = right.x1 }
    if right.y1 > y1 { y1 = right.y1 }
    ret Damage { x0: x0, y0: y0, x1: x1, y1: y1 }
}

// The surface and first swapchain of a target, every image owing the whole frame.
fn native_open(state: *TargetState, surface: Surface, width: u32, height: u32, format: Format) -> err {
    let device = state.queue.device
    let a = device.arena
    let (made_surface, surface_error) = vulkan.surface_open(a, device.context, mem.address_of(surface.handle), mem.address_of(surface.context))
    if surface_error != ok { ret Unsupported }
    state.swap_mode = present_mode_from_env(a)
    var no_swap: vulkan.Swapchain = zero
    let (made, swap_error) = vulkan.swapchain_make(a, device.context, made_surface, width, height, state.swap_mode, no_swap)
    if swap_error != ok {
        vulkan.surface_close(made_surface)
        ret Unsupported
    }
    state.surface = made_surface
    state.swap = made
    state.native = true
    state.swap_stale = false
    state.swap_empty = false
    native_all_stale(state)
    ret ok
}

fn native_all_stale(state: *TargetState) {
    var i = 0usize
    while i < 8usize {
        state.stale[i] = full_damage(state)
        i += 1usize
    }
}

// The swapchain and surface released (the queue idle first), the target back to a plain offscreen one. Safe to call twice.
fn native_close(state: *TargetState) {
    if !state.native { ret }
    let device = state.queue.device
    vulkan.swapchain_free(device.context, state.swap)
    var no_swap: vulkan.Swapchain = zero
    vulkan.surface_close(state.surface)
    state.swap = no_swap
    state.surface = 0usize
    state.native = false
}

// Whether a swapchain presents this target. False for an offscreen target and after the swapchain failed (the caller then
// shows the frames itself, as it does for an offscreen target).
fn native(t: *Target) -> bool {
    let (state, state_error) = target_state(t)
    if state_error != ok { ret false }
    defer unlock_state(state.queue.device)
    ret state.native
}

// Counters of a native target: (presents, skipped presents); skipped ones are acquire timeouts and minimised windows.
fn native_counts(t: *Target) -> (u64, u64) {
    let (state, state_error) = target_state(t)
    if state_error != ok { ret (0u64, 0u64) }
    defer unlock_state(state.queue.device)
    ret (state.native_presents, state.native_skips)
}

// The box of the next present that differs from the frame shown before it; unioned into every swapchain image's stale box.
// An empty box (x1 <= x0) is no change. Nothing happens for an offscreen target.
fn report_damage(t: *Target, x0: u32, y0: u32, x1: u32, y1: u32) {
    let (state, state_error) = target_state(t)
    if state_error != ok { ret }
    defer unlock_state(state.queue.device)
    var box = Damage { x0: x0, y0: y0, x1: x1, y1: y1 }
    if box.x1 > state.width { box.x1 = state.width }
    if box.y1 > state.height { box.y1 = state.height }
    state.damage = damage_union(state.damage, box)
    state.has_damage = true
}

// Copies the newest frame (or what changed of it) into a swapchain image and presents it. Any failure of the swapchain
// ends it and leaves the target offscreen (`native` false), so the caller's next `native` check shows the frame by hand.
fn native_present(state: *TargetState) {
    let device = state.queue.device
    let a = device.arena
    let ctx = device.context
    var box = state.damage
    if !state.has_damage { box = full_damage(state) }
    state.damage = Damage { x0: 0u32, y0: 0u32, x1: 0u32, y1: 0u32 }
    state.has_damage = false
    var i = 0usize
    while i < 8usize {
        state.stale[i] = damage_union(state.stale[i], box)
        i += 1usize
    }
    if vulkan.swapchain_wait(ctx, &state.swap) != ok {
        native_close(state)
        ret
    }
    if state.swap_stale || state.swap.width != state.width || state.swap.height != state.height || state.swap_empty {
        let (made, make_error) = vulkan.swapchain_make(a, ctx, state.surface, state.width, state.height, state.swap_mode, state.swap)
        if make_error == vulkan.Empty {
            // Minimised: nothing to show; the damage stays owed.
            state.swap_empty = true
            state.native_skips += 1u64
            ret
        }
        if make_error != ok {
            native_close(state)
            ret
        }
        vulkan.swapchain_retire(ctx, state.swap)
        state.swap = made
        state.swap_stale = false
        state.swap_empty = false
        native_all_stale(state)
    }
    var index = 0u32
    var attempts = 0u32
    var acquired = false
    while !acquired && attempts < 2u32 {
        let (got, status) = vulkan.swapchain_acquire(ctx, &state.swap)
        if status == vulkan.VK_SUCCESS || status == vulkan.VK_SUBOPTIMAL {
            index = got
            acquired = true
        } else if status == vulkan.VK_OUT_OF_DATE {
            let (made, make_error) = vulkan.swapchain_make(a, ctx, state.surface, state.width, state.height, state.swap_mode, state.swap)
            if make_error == vulkan.Empty {
                state.swap_empty = true
                state.native_skips += 1u64
                ret
            }
            if make_error != ok {
                native_close(state)
                ret
            }
            vulkan.swapchain_retire(ctx, state.swap)
            state.swap = made
            native_all_stale(state)
        } else if status == 1i32 || status == 2i32 {
            // Not ready / timed out: the window is not being shown; try again with the next frame.
            state.native_skips += 1u64
            ret
        } else {
            native_close(state)
            ret
        }
        attempts += 1u32
    }
    if !acquired {
        state.native_skips += 1u64
        ret
    }
    var region = state.stale[usize(index)]
    if region.x1 > state.swap.width { region.x1 = state.swap.width }
    if region.y1 > state.swap.height { region.y1 = state.swap.height }
    if region.x1 > state.width { region.x1 = state.width }
    if region.y1 > state.height { region.y1 = state.height }
    if region.x1 <= region.x0 || region.y1 <= region.y0 { region = Damage { x0: 0u32, y0: 0u32, x1: 1u32, y1: 1u32 } }
    let shown = state.images[state.front]
    let (slot, slot_error) = slot_of(state.queue, shown.data.owner, shown.data.slot, shown.data.generation)
    if slot_error != ok {
        native_close(state)
        ret
    }
    let status = vulkan.swapchain_present(a, ctx, &state.swap, index, device.buffers[slot].device.handle, state.width, region.x0, region.y0, region.x1 - region.x0, region.y1 - region.y0)
    state.stale[usize(index)] = Damage { x0: 0u32, y0: 0u32, x1: 0u32, y1: 0u32 }
    state.native_presents += 1u64
    if status == vulkan.VK_OUT_OF_DATE || status == vulkan.VK_SUBOPTIMAL {
        state.swap_stale = true
    } else if status != vulkan.VK_SUCCESS {
        native_close(state)
    }
}

fn extent(t: *Target) -> (u32, u32) {
    let (state, state_error) = target_state(t)
    if state_error != ok { ret (0u32, 0u32) }
    defer unlock_state(state.queue.device)
    ret (state.width, state.height)
}

// The images are remade at the new size; an acquired frame is dropped.
fn resize(t: *Target, width: u32, height: u32) -> err {
    let (state, state_error) = target_state(t)
    if state_error != ok { ret state_error }
    defer unlock_state(state.queue.device)
    if state.queue.device.backend == .Cpu { ret resize_cpu(state, width, height) }
    // Build the replacement independently so an invalid extent or allocation
    // failure cannot invalidate the target's currently acquired frame/images.
    var replacement: TargetState = zero
    replacement.queue = state.queue
    replacement.format = state.format
    let images_error = target_images(&replacement, width, height)
    if images_error != ok { ret images_error }
    // A copy of the old frame may still be reading it (D5928).
    if state.native { let waited = vulkan.swapchain_wait(state.queue.device.context, &state.swap) }
    var handle = Queue { state: mem.cast[*void](state.queue) }
    try release_image(&handle, state.images[0usize])
    try release_image(&handle, state.images[1usize])
    state.images = replacement.images
    state.width = replacement.width
    state.height = replacement.height
    if state.native {
        state.swap_stale = true
        state.damage = Damage { x0: 0u32, y0: 0u32, x1: 0u32, y1: 0u32 }
        state.has_damage = false
        native_all_stale(state)
    }
    state.acquired = false
    ret ok
}

// The CPU device's storage comes from an arena, which only grows, and a window being dragged resizes its target
// hundreds of times. So the target keeps two blocks, rounded up to a power of two of pixels, and every size that
// fits them is a new pair of images over the same storage; the old ones are stale like released ones.
fn resize_cpu(state: *TargetState, width: u32, height: u32) -> err {
    if width == 0u32 || height == 0u32 || width > MAX_IMAGE_SIDE || height > MAX_IMAGE_SIDE { ret TooLarge }
    let pixels = usize(width) * usize(height)
    var handle = Queue { state: mem.cast[*void](state.queue) }
    if pixels > state.blocks[0usize].len / 4usize {
        var capacity = 16384usize
        while capacity < pixels { capacity *= 2usize }
        var (front, front_error) = alloc_in[u32](&handle, capacity, true)
        var back: Buf[u32] = zero
        var back_error = front_error
        if front_error == ok { (back, back_error) = alloc_in[u32](&handle, capacity, true) }
        // Rounding up never makes a resize fail that would have fitted.
        if back_error != ok {
            if front_error == ok { try release[u32](&handle, front) }
            (front, front_error) = alloc_in[u32](&handle, pixels, true)
            if front_error != ok { ret front_error }
            (back, back_error) = alloc_in[u32](&handle, pixels, true)
            if back_error != ok {
                try release[u32](&handle, front)
                ret back_error
            }
        }
        try release_image(&handle, state.images[0usize])
        try release_image(&handle, state.images[1usize])
        state.images[0usize].data = front
        state.images[1usize].data = back
        state.blocks[0usize] = state.queue.device.buffers[usize(front.slot)].bytes
        state.blocks[1usize] = state.queue.device.buffers[usize(back.slot)].bytes
    }
    var i = 0usize
    while i < 2usize {
        let old = state.images[i].data
        let slot = &state.queue.device.buffers[usize(old.slot)]
        slot.bytes = state.blocks[i][0usize..pixels * 4usize]
        var at = 0usize
        while at < slot.bytes.len {
            slot.bytes[at] = 0u8
            at += 1usize
        }
        slot.count = pixels
        slot.live = true
        slot.generation += 1u32
        state.images[i] = Image { data: Buf[u32] { owner: old.owner, slot: old.slot, generation: slot.generation, len: pixels }, width: width, height: height, format: state.format }
        i += 1usize
    }
    state.width = width
    state.height = height
    state.acquired = false
    ret ok
}

// The back image, to draw the next frame into; one frame in flight, so a second
// acquire before its present or abandonment is `InvalidHandle`.
fn acquire(t: *Target) -> (Frame, err) {
    let (state, state_error) = target_state(t)
    if state_error != ok { ret (zero, state_error) }
    defer unlock_state(state.queue.device)
    if state.acquired { ret (zero, InvalidHandle) }
    state.acquire_id += 1u64
    state.acquired = true
    ret (Frame { image: state.images[1usize - state.front], serial: state.serial, acquire_id: state.acquire_id, target: state.identity }, ok)
}

fn frame_matches(state: *TargetState, frame: Frame) -> bool {
    let expected = state.images[1usize - state.front]
    ret state.acquired && frame.target == state.identity && frame.serial == state.serial && frame.acquire_id == state.acquire_id && frame.image.data.owner == expected.data.owner && frame.image.data.slot == expected.data.slot && frame.image.data.generation == expected.data.generation
}

// Retires a valid frame without changing the last presented image or serial.
fn abandon(t: *Target, frame: Frame) -> err {
    let (state, state_error) = target_state(t)
    if state_error != ok { ret state_error }
    defer unlock_state(state.queue.device)
    if !frame_matches(state, frame) { ret InvalidHandle }
    state.acquired = false
    ret ok
}

// Orders the present behind every submission on `q`, swaps the images, and answers
// the token of the work it waited for. A rejected valid frame is retired; an invalid
// or stale frame cannot retire the current acquisition.
fn present(q: *Queue, t: *Target, frame: Frame) -> (Token, err) {
    let (state, state_error) = target_state(t)
    if state_error != ok { ret (zero, state_error) }
    defer unlock_state(state.queue.device)
    if !frame_matches(state, frame) { ret (zero, InvalidHandle) }
    let raw_presenter = mem.cast[*QueueState](q.state)
    if mem.address_of(raw_presenter) == 0usize {
        state.acquired = false
        ret (zero, InvalidHandle)
    }
    if mem.address_of(raw_presenter.device) != mem.address_of(state.queue.device) {
        state.acquired = false
        ret (zero, WrongDevice)
    }
    let (presenter, presenter_error) = queue_state(q)
    if presenter_error != ok {
        state.acquired = false
        ret (zero, presenter_error)
    }
    defer unlock_state(presenter.device)
    if presenter.device.owner != state.queue.device.owner {
        state.acquired = false
        ret (zero, WrongDevice)
    }
    // The frame belongs to the target's own queue; presenting through another
    // queue would sync that queue instead of the one the frame was acquired from.
    // The queue is named by its device and index, not by the address of the `QueueState`:
    // a caller may hold its own `Queue` for the same queue, and comparing addresses
    // refused every present from one (which stopped the browser app at startup).
    if presenter.device != state.queue.device || presenter.index != state.queue.index {
        state.acquired = false
        ret (zero, WrongDevice)
    }
    let sync_error = sync(q)
    if sync_error != ok {
        state.acquired = false
        ret (zero, sync_error)
    }
    state.front = 1usize - state.front
    state.serial += 1u64
    state.acquired = false
    if state.native { native_present(state) }
    let (shown, token_error) = token(q)
    ret (shown, token_error)
}

// The last presented image, for a snapshot; a native surface has none to answer.
fn presented(t: *Target) -> (Image, err) {
    let (state, state_error) = target_state(t)
    if state_error != ok { ret (zero, state_error) }
    defer unlock_state(state.queue.device)
    if state.serial == 0u64 { ret (zero, InvalidHandle) }
    ret (state.images[state.front], ok)
}

fn close_target(t: *Target) -> err {
    let (state, state_error) = target_state(t)
    if state_error != ok { ret state_error }
    defer unlock_state(state.queue.device)
    native_close(state)
    var handle = Queue { state: mem.cast[*void](state.queue) }
    try release_image(&handle, state.images[0usize])
    try release_image(&handle, state.images[1usize])
    state.closed = true
    ret ok
}

// ------------------------------------------------------------------ the launch

const DONE: usize = 4294967295usize
// A faulted invocation's mark: gone, and not divergence.
const FAULTED: usize = 4294967294usize

// Workgroups along one axis: the invocation count divided by the workgroup size,
// rounded up; zero invocations is zero workgroups.
fn groups_along(invocations: usize, size: usize) -> (usize, err) {
    if invocations > MAX_AXIS { ret (0usize, TooLarge) }
    if size == 0usize { ret (0usize, TooLarge) }
    if invocations == 0usize { ret (0usize, ok) }
    var groups = invocations / size
    if invocations % size != 0usize { groups += 1usize }
    if groups > 65535usize { ret (0usize, TooLarge) }
    ret (groups, ok)
}

// The storage a Buf names, as an address and an element count.
fn launch_view(q: *Queue, owner: u32, slot: u32, generation: u32) -> (usize, usize, err) {
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret (0usize, 0usize, state_error) }
    defer unlock_state(state.device)
    let (index, slot_error) = slot_of(state, owner, slot, generation)
    if slot_error != ok { ret (0usize, 0usize, slot_error) }
    let buffer = state.device.buffers[index]
    // A Vulkan buffer crosses as its device address (D1611).
    if state.device.backend == .Vulkan { ret (usize(buffer.device.address), buffer.count, ok) }
    // A Metal buffer crosses as its offset in the heap (D5838).
    if heap_backend(state.device.backend) { ret (buffer.heap_index * 72057594037927936usize + buffer.heap_offset, buffer.count, ok) }
    if buffer.count == 0usize { ret (0usize, 0usize, ok) }
    ret (mem.address_of(&buffer.bytes[0usize]), buffer.count, ok)
}

// A launch on a Vulkan device (D1611): the launcher's block -- sixteen bytes a parameter,
// a scalar's bytes or a slice's device address and length -- laid out again as D1610's
// argument block in a buffer of its own. Checked embedded module text starts with `!`:
// its hidden first u64 is a mapped fault buffer's device address; the pipeline sees the
// hex after it.
// A kernel the emitter could not
// write has no module and is `Unsupported` here; the CPU still runs it.
fn launch_device(state: *QueueState, grid: Grid, x: usize, y: usize, z: usize, shared_bytes: usize, ctx: *void, module: str, entry: str, layout: str) -> err {
    if module.len == 0usize { ret Unsupported }
    let (gx, gx_error) = groups_along(grid.x, x)
    if gx_error != ok { ret gx_error }
    let (gy, gy_error) = groups_along(grid.y, y)
    if gy_error != ok { ret gy_error }
    let (gz, gz_error) = groups_along(grid.z, z)
    if gz_error != ok { ret gz_error }
    if gx > 65535usize || gy > 65535usize || gz > 65535usize { ret TooLarge }
    if gx == 0usize || gy == 0usize || gz == 0usize { ret ok }
    let device = state.device
    let a = device.arena
    let checked = module[0usize] == 33u8
    var module_at = 0usize
    if checked { module_at = 1usize }
    if module.len < module_at + 17usize || module[module_at + 16usize] != 58u8 { ret Unsupported }
    var compiler_identity = 0u64
    var identity_at = 0usize
    while identity_at < 16usize {
        let digit = hex_digit(module[module_at + identity_at])
        if digit > 15usize { ret Unsupported }
        compiler_identity = compiler_identity * 16u64 + u64(digit)
        identity_at += 1usize
    }
    // (D5888) A build under `--gpu glsl` puts `;` and the kernels' GLSL after the module; that text is a GL device's.
    var module_code = module[module_at + 17usize..]
    var glsl_code = module_code[module_code.len..]
    var split = 0usize
    while split < module_code.len {
        if module_code[split] == 59u8 {
            glsl_code = module_code[split + 1usize..]
            module_code = module_code[0usize..split]
            break
        }
        split += 1usize
    }
    if device.backend == .Gl {
        if glsl_code.len == 0usize { ret Unsupported }
        ret launch_metal(state, gx, gy, gz, x, y, z, shared_bytes, ctx, glsl_code, entry, layout, checked)
    }
    if module_code.len == 0usize { ret Unsupported }
    if device.backend == .Metal { ret launch_metal(state, gx, gy, gz, x, y, z, shared_bytes, ctx, module_code, entry, layout, checked) }
    let parameter_count = layout.len
    var over: mem.Arena = zero
    over.base = mem.cast[*u8](ctx)
    over.cap = 16usize * parameter_count
    over.off = 16usize * parameter_count
    let source = mem.view(&over, 0usize, 16usize * parameter_count)
    // The argument block of the launch (D5927): the context's persistent one when it fits (launches wait, so one serves them all),
    // else a buffer made and freed here. With the persistent pool, command buffer and fence of `vulkan.dispatch` a one-workgroup
    // launch went from 853 us to 379 us on Intel Iris Xe and from 1380 us to ~1000 us on the RTX 3080 Laptop GPU (whose floor for an empty
    // dispatch is ~700 us: Optimus submit latency), measured with D:/repos/slust_work/gw/vkb.e.
    var block: vulkan.Buffer = zero
    var block_error = ok
    if 16usize * parameter_count + 24usize <= vulkan.ARGS_BYTES && device.context.args.handle != 0usize { block = device.context.args } else { (block, block_error) = vulkan.buffer(a, device.context, 16usize * parameter_count + 24usize) }
    if block_error != ok { ret OutOfMemory }
    var offset = 0usize
    var fault_buffer: vulkan.Buffer = zero
    if checked {
        let (made_fault, fault_error) = vulkan.buffer(a, device.context, 32usize)
        if fault_error != ok {
            release_block(device, block)
            ret OutOfMemory
        }
        fault_buffer = made_fault
        var clear_at = 0usize
        while clear_at < fault_buffer.bytes.len {
            fault_buffer.bytes[clear_at] = 0u8
            clear_at += 1usize
        }
        *mem.cast[*u64](&block.bytes[0usize]) = fault_buffer.address
        *mem.cast[*u32](&fault_buffer.bytes[4usize]) = u32(state.serial)
        offset = 8usize
    }
    var at = 0usize
    var source_at = 0usize
    while at < layout.len {
        if layout[at] != 115u8 && (layout[at] < 49u8 || layout[at] > 56u8) {
            if checked { vulkan.free(device.context, fault_buffer) }
            release_block(device, block)
            ret Unsupported
        }
        let code = usize(layout[at]) - 48usize
        if layout[at] == 115u8 {
            offset = (offset + 7usize) / 8usize * 8usize
            copy_bytes(block.bytes[offset..offset + 8usize], source[16usize * source_at..16usize * source_at + 8usize])
            copy_bytes(block.bytes[offset + 8usize..offset + 12usize], source[16usize * source_at + 8usize..16usize * source_at + 12usize])
            offset += 16usize
        } else {
            offset = (offset + code - 1usize) / code * code
            copy_bytes(block.bytes[offset..offset + code], source[16usize * source_at..16usize * source_at + code])
            offset += code
        }
        at += 1usize
        source_at += 1usize
    }
    let (made, made_error) = device_pipeline(device, module_code, entry, compiler_identity)
    if made_error != ok {
        if checked { vulkan.free(device.context, fault_buffer) }
        release_block(device, block)
        ret made_error
    }
    let dispatch_error = vulkan.dispatch(a, device.context, made, block.address, u32(gx), u32(gy), u32(gz))
    release_block(device, block)
    if dispatch_error != ok {
        if checked { vulkan.free(device.context, fault_buffer) }
        ret Lost
    }
    if checked {
        let count = *mem.cast[*u32](&fault_buffer.bytes[0usize])
        if count != 0u32 {
            if state.fault_count == 0u32 {
                var kind: FaultKind = .Bounds
                let kind_value = fault_buffer.bytes[8usize]
                if kind_value == 1u8 { kind = .Null }
                if kind_value == 2u8 { kind = .Tag }
                if kind_value == 3u8 { kind = .Alignment }
                if kind_value == 4u8 { kind = .Overflow }
                if kind_value == 5u8 { kind = .DivideByZero }
                state.fault = FaultRecord {
                    kernel: *mem.cast[*u32](&fault_buffer.bytes[4usize]),
                    kind: kind,
                    site: *mem.cast[*u32](&fault_buffer.bytes[12usize]),
                    gid: Id {
                        x: *mem.cast[*u32](&fault_buffer.bytes[16usize]),
                        y: *mem.cast[*u32](&fault_buffer.bytes[20usize]),
                        z: *mem.cast[*u32](&fault_buffer.bytes[24usize]),
                    },
                }
            }
            state.fault_count += count
        }
        vulkan.free(device.context, fault_buffer)
    }
    state.serial += 1u64
    ret ok
}

// An argument block made for one launch is freed; the context's persistent one is not.
fn release_block(device: *DeviceState, block: vulkan.Buffer) {
    if block.handle != device.context.args.handle { vulkan.free(device.context, block) }
}

// A workgroup must have at least one thread, and each intermediate product must
// stay below the device limit before it is multiplied.
fn workgroup_fits(x: usize, y: usize, z: usize, max_threads: usize) -> bool {
    if x == 0usize || y == 0usize || z == 0usize { ret false }
    if x > max_threads / y { ret false }
    let xy = x * y
    if xy > max_threads / z { ret false }
    ret true
}

// These boundary checks are host-only: they cover the arithmetic without a GPU
// loader or a Metal-capable machine.
@test
fn workgroup_dimensions_do_not_wrap(a: *mem.Arena) -> err {
    if !workgroup_fits(4usize, 8usize, 8usize, 256usize) { ret TooLarge }
    if workgroup_fits(0usize, 1usize, 1usize, 256usize) { ret TooLarge }
    if workgroup_fits(257usize, 1usize, 1usize, 256usize) { ret TooLarge }
    if workgroup_fits(9223372036854775808usize, 2usize, 1usize, 256usize) { ret TooLarge }
    if workgroup_fits(1usize, 9223372036854775808usize, 2usize, 256usize) { ret TooLarge }
    let (zero_groups, zero_error) = groups_along(1usize, 0usize)
    if zero_error != TooLarge || zero_groups != 0usize { ret TooLarge }
    let (huge_groups, huge_error) = groups_along(MAX_AXIS, 18446744073709551615usize)
    if huge_error != ok || huge_groups != 1usize { ret TooLarge }
    ret ok
}

// A launch on a Metal device (D5838): the same argument block as a Vulkan launch, in a buffer of its own, over the device's
// heap, whose first 32 bytes are the checked build's fault block. The embedded text is MSL, as hex.
fn launch_metal(state: *QueueState, gx: usize, gy: usize, gz: usize, x: usize, y: usize, z: usize, shared_bytes: usize, ctx: *void, module_code: str, entry: str, layout: str, checked: bool) -> err {
    let device = state.device
    let a = device.arena
    // At most METAL_PENDING launches are in flight; a full set is finished before the next goes in.
    if device.pending_count == METAL_PENDING {
        if metal_finish(device) { ret Lost }
    }
    let slot = device.pending_count
    let fault_at = slot * 32usize
    let parameter_count = layout.len
    var over: mem.Arena = zero
    over.base = mem.cast[*u8](ctx)
    over.cap = 16usize * parameter_count
    over.off = 16usize * parameter_count
    let source = mem.view(&over, 0usize, 16usize * parameter_count)
    let driver = driver_of(device.backend)
    let (block, block_error) = driver.buffer(device.metal, 16usize * parameter_count + 24usize)
    if block_error != ok { ret OutOfMemory }
    var offset = 0usize
    if checked {
        var clear_at = 0usize
        while clear_at < 32usize {
            device.heap.bytes[fault_at + clear_at] = 0u8
            clear_at += 1usize
        }
        *mem.cast[*u64](&block.bytes[0usize]) = u64(fault_at)
        *mem.cast[*u32](&device.heap.bytes[fault_at + 4usize]) = u32(state.serial)
        offset = 8usize
    }
    var at = 0usize
    while at < layout.len {
        if layout[at] != 115u8 && (layout[at] < 49u8 || layout[at] > 56u8) {
            driver.free(block)
            ret Unsupported
        }
        let code = usize(layout[at]) - 48usize
        if layout[at] == 115u8 {
            offset = (offset + 7usize) / 8usize * 8usize
            copy_bytes(block.bytes[offset..offset + 8usize], source[16usize * at..16usize * at + 8usize])
            copy_bytes(block.bytes[offset + 8usize..offset + 12usize], source[16usize * at + 8usize..16usize * at + 12usize])
            offset += 16usize
        } else {
            offset = (offset + code - 1usize) / code * code
            copy_bytes(block.bytes[offset..offset + code], source[16usize * at..16usize * at + code])
            offset += code
        }
        at += 1usize
    }
    let (pipeline, pipeline_error) = metal_pipeline(device, module_code, entry)
    if pipeline_error != ok {
        driver.free(block)
        ret pipeline_error
    }
    if !workgroup_fits(x, y, z, pipeline.max_threads) {
        driver.free(block)
        ret TooLarge
    }
    // Buffer 0 is the argument block, 1 to 4 the heaps; a heap not made yet is heap 0 again, which no address names.
    var buffers: [5]mtl.Buffer = zero
    buffers[0usize] = block
    var bound = 0usize
    while bound < METAL_HEAPS {
        buffers[1usize + bound] = device.heap
        if bound < device.heap_count { buffers[1usize + bound] = metal_heap(device, bound) }
        bound += 1usize
    }
    // The launch is committed and not waited for (D5875): the host's next call into this device finishes it (`metal_finish`), so
    // the CPU can work while the GPU runs. The argument block lives until then.
    let (command, begin_error) = driver.dispatch_begin(device.metal, pipeline, buffers[0usize..5usize], mtl.Size { width: gx, height: gy, depth: gz }, mtl.Size { width: x, height: y, depth: z }, shared_bytes)
    if begin_error != ok {
        driver.free(block)
        ret Lost
    }
    device.pending_commands[slot] = command
    device.pending_blocks[slot] = block
    device.pending_queues[slot] = state
    device.pending_checks[slot] = checked
    device.pending_count = slot + 1usize
    state.serial += 1u64
    ret ok
}

// Waits for the launches `launch_metal` left running, in order, and reads each one's fault block as the Vulkan path reads its
// buffer; called with the device locked at every entry that could see their effects. True once the device has failed a
// command: the loss is kept, so whichever entry waits first, every later one reports it.
fn metal_finish(device: *DeviceState) -> bool {
    if !heap_backend(device.backend) || device.pending_count == 0usize { ret device.lost }
    let driver = driver_of(device.backend)
    var slot = 0usize
    while slot < device.pending_count {
        let waited = driver.dispatch_wait(device.pending_commands[slot])
        driver.free(device.pending_blocks[slot])
        if waited != ok { device.lost = true }
        if waited == ok && device.pending_checks[slot] { metal_fault(device, slot) }
        slot += 1usize
    }
    device.pending_count = 0usize
    ret device.lost
}

// One launch's fault block (32 bytes at slot * 32 in heap 0) into its queue's record; the first fault a queue sees is kept.
fn metal_fault(device: *DeviceState, slot: usize) {
    let state = device.pending_queues[slot]
    let fault_bytes = device.heap.bytes[slot * 32usize..slot * 32usize + 32usize]
    let count = *mem.cast[*u32](&fault_bytes[0usize])
    if count == 0u32 { ret }
    if state.fault_count == 0u32 {
        var kind: FaultKind = .Bounds
        let kind_value = fault_bytes[8usize]
        if kind_value == 1u8 { kind = .Null }
        if kind_value == 2u8 { kind = .Tag }
        if kind_value == 3u8 { kind = .Alignment }
        if kind_value == 4u8 { kind = .Overflow }
        if kind_value == 5u8 { kind = .DivideByZero }
        state.fault = FaultRecord {
            kernel: *mem.cast[*u32](&fault_bytes[4usize]),
            kind: kind,
            site: *mem.cast[*u32](&fault_bytes[12usize]),
            gid: Id {
                x: *mem.cast[*u32](&fault_bytes[16usize]),
                y: *mem.cast[*u32](&fault_bytes[20usize]),
                z: *mem.cast[*u32](&fault_bytes[24usize]),
            },
        }
    }
    state.fault_count += count
}

// The Metal pipeline for a kernel's module and entry, compiled the first time. The entry is `module.kernel`; the MSL
// emitter writes the dot as an underscore.
fn metal_pipeline(device: *DeviceState, module_code: str, entry: str) -> (mtl.Pipeline, err) {
    let key = mem.address_of(&module_code[0usize])
    var at = 0usize
    while at < device.pipeline_count {
        if device.pipeline_modules[at] == key && device.pipeline_entries[at].len == entry.len {
            var same = true
            var k = 0usize
            while k < entry.len {
                if device.pipeline_entries[at][k] != entry[k] { same = false }
                k += 1usize
            }
            if same { ret (device.metal_pipelines[at], ok) }
        }
        at += 1usize
    }
    var none: mtl.Pipeline = zero
    if device.pipeline_count >= 16usize { ret (none, TooLarge) }
    let (text, text_error) = hex_bytes(device.arena, module_code)
    if text_error != ok { ret (none, Unsupported) }
    let (name_bytes, name_error) = mem.alloc[u8](device.arena, entry.len)
    if name_error != ok { ret (none, name_error) }
    var copied = 0usize
    while copied < entry.len {
        name_bytes[copied] = entry[copied]
        if entry[copied] == 46u8 { name_bytes[copied] = 95u8 }
        copied += 1usize
    }
    let driver = driver_of(device.backend)
    let (made, made_error) = driver.compile(device.metal, text, name_bytes)
    if made_error != ok { ret (none, Unsupported) }
    device.pipeline_modules[device.pipeline_count] = key
    device.pipeline_entries[device.pipeline_count] = entry
    device.metal_pipelines[device.pipeline_count] = made
    device.pipeline_count += 1usize
    ret (made, ok)
}


// A device that reports neither `.Ftz` nor `.DenormPreserve` (D5950): the NVIDIA RTX 3080 Laptop GPU answers shaderDenormPreserveFloat32
// and shaderDenormFlushToZeroFloat32 as false (measured through vkGetPhysicalDeviceProperties2), so by section 10 no kernel that
// touches an `f32` may launch on it. For a kernel whose results do not depend on denormals (the tile rasteriser's: colours in [0, 1]
// rounded to bytes) the caller can accept the device's unspecified behaviour: the device then reports `.DenormPreserve`, and the
// execution mode and capability are removed from the SPIR-V of the kernels it launches, which the driver would refuse. A device that
// supports either mode is untouched. Nothing happens on a device that is not Vulkan.
fn accept_unspecified_denormals(device: *Device) -> err {
    let (state, state_error) = state_of(device)
    if state_error != ok { ret state_error }
    defer unlock_state(state)
    if state.backend != .Vulkan { ret ok }
    if (state.physical.caps & 384usize) != 0usize { ret ok }
    state.physical.caps = state.physical.caps | 256usize
    state.lenient = true
    ret ok
}

// `code` (SPIR-V little-endian words) without `OpCapability DenormPreserve` (4464) and `OpExecutionMode ... DenormPreserve` (4459).
fn strip_denorm_preserve(a: *mem.Arena, code: []u8) -> ([]u8, err) {
    let (kept, kept_error) = mem.alloc[u8](a, code.len)
    if kept_error != ok { ret (code, kept_error) }
    var out = 0usize
    var at = 0usize
    while at < 20usize && at < code.len {
        kept[out] = code[at]
        out += 1usize
        at += 1usize
    }
    while at + 4usize <= code.len {
        let head = usize(code[at]) + usize(code[at + 1usize]) * 256usize + usize(code[at + 2usize]) * 65536usize + usize(code[at + 3usize]) * 16777216usize
        let words = head / 65536usize
        let opcode = head % 65536usize
        if words == 0usize || at + words * 4usize > code.len { ret (code, Unsupported) }
        var drop = false
        if opcode == 17usize && words >= 2usize {
            let operand = usize(code[at + 4usize]) + usize(code[at + 5usize]) * 256usize
            if operand == 4464usize { drop = true }
        }
        if opcode == 16usize && words >= 3usize {
            let mode = usize(code[at + 8usize]) + usize(code[at + 9usize]) * 256usize
            if mode == 4459usize { drop = true }
        }
        if !drop {
            var k = 0usize
            while k < words * 4usize {
                kept[out] = code[at + k]
                out += 1usize
                k += 1usize
            }
        }
        at += words * 4usize
    }
    ret (kept[0usize..out], ok)
}
// The pipeline for a kernel's module and entry on this device, made the first time.
fn device_pipeline(device: *DeviceState, module: str, entry: str, compiler_identity: u64) -> (vulkan.Pipeline, err) {
    let key = mem.address_of(&module[0usize])
    var at = 0usize
    while at < device.pipeline_count {
        if device.pipeline_modules[at] == key && device.pipeline_entries[at].len == entry.len {
            var same = true
            var k = 0usize
            while k < entry.len {
                if device.pipeline_entries[at][k] != entry[k] { same = false }
                k += 1usize
            }
            if same { ret (device.pipelines[at], ok) }
        }
        at += 1usize
    }
    if device.pipeline_count >= 16usize { ret (zero, TooLarge) }
    let (hexed, code_error) = hex_bytes(device.arena, module)
    if code_error != ok { ret (zero, code_error) }
    var code = hexed
    if device.lenient {
        let (stripped, strip_error) = strip_denorm_preserve(device.arena, hexed)
        if strip_error != ok { ret (zero, strip_error) }
        code = stripped
    }
    let cache_key = pipeline_cache_key(device.physical, code, entry, compiler_identity)
    var cached: []u8 = zero
    let (cache_path, path_error) = pipeline_cache_path(device.arena, cache_key)
    if path_error == ok { cached = pipeline_cache_read(device.arena, cache_path, cache_key) }
    let (made, refreshed, made_error) = vulkan.pipeline(device.arena, device.context, code, entry, cached)
    if made_error != ok { ret (made, Unsupported) }
    if path_error == ok { pipeline_cache_publish(device.arena, cache_path, cache_key, refreshed) }
    device.pipeline_modules[device.pipeline_count] = key
    device.pipeline_entries[device.pipeline_count] = entry
    device.pipelines[device.pipeline_count] = made
    device.pipeline_count += 1usize
    ret (made, ok)
}

// Vulkan's blob is local optimisation state. The embedded SPIR-V hash carries the
// launch specialisation, capability, numerical, safety and build-mode choices that
// changed its code; the remaining bytes distinguish the entry and driver device.
fn pipeline_cache_key(physical: vulkan.Physical, code: []const u8, entry: str, compiler_identity: u64) -> u64 {
    let kernel = hash.xxhash64(code, 0u64)
    var fields: [48]u8 = zero
    cache_put_u64(fields[..], 0usize, kernel)
    cache_put_u64(fields[..], 8usize, u64(entry.len))
    cache_put_u32(fields[..], 16usize, physical.driver_version)
    cache_put_u32(fields[..], 20usize, physical.api_version)
    cache_put_u32(fields[..], 24usize, physical.vendor)
    cache_put_u32(fields[..], 28usize, physical.device)
    cache_put_u64(fields[..], 32usize, u64(physical.caps))
    cache_put_u64(fields[..], 40usize, compiler_identity)
    var identity = hash.xxhash64_init(0u64)
    hash.xxhash64_update(&identity, "vulkan")
    hash.xxhash64_update(&identity, fields[..])
    hash.xxhash64_update(&identity, physical.uuid[..])
    hash.xxhash64_update(&identity, entry)
    ret hash.xxhash64_done(&identity)
}

fn pipeline_cache_path(a: *mem.Arena, key: u64) -> (str, err) {
    let (override_root, overridden) = fs.env_directory(a, "NEPER_GPU_CACHE")
    var base = override_root
    var suffix = "/v1"
    if !overridden {
        var variable = "XDG_CACHE_HOME"
        if os.NATIVE_SEPARATOR == 92u8 { variable = "LOCALAPPDATA" }
        let (platform_root, platform_found) = fs.env_directory(a, variable)
        base = platform_root
        suffix = "/neper/gpu/v1"
        if !platform_found {
            let (home, home_error) = fs.home_dir(a)
            if home_error != ok { ret ("", home_error) }
            base = home
            suffix = "/.cache/neper/gpu/v1"
        }
    }
    let (directory, directory_error) = str.concat(a, base, suffix)
    if directory_error != ok { ret ("", directory_error) }
    let made_error = fs.make_dirs(a, directory)
    if made_error != ok { ret ("", made_error) }
    var (path, builder_error) = str.builder(a, directory.len + 22usize)
    if builder_error != ok { ret ("", builder_error) }
    try str.push(&path, directory)
    try str.push(&path, "/")
    try str.push_hex_u64(&path, key)
    try str.push(&path, ".bin")
    ret (str.done(&path), ok)
}

fn pipeline_cache_read(a: *mem.Arena, path: str, key: u64) -> []u8 {
    var none: []u8 = zero
    let (file, file_error) = fs.read_file(a, path, 67108892usize)
    if file_error != ok || file.len < 28usize { ret none }
    let magic = "NEPGPU01"
    var at = 0usize
    while at < magic.len {
        if file[at] != magic[at] { ret none }
        at += 1usize
    }
    let blob = file[28usize..]
    if cache_u64(file, 8usize) != key || cache_u64(file, 16usize) != u64(blob.len) { ret none }
    if cache_u32(file, 24usize) != hash.crc32c(blob) { ret none }
    ret blob
}

fn pipeline_cache_publish(a: *mem.Arena, path: str, key: u64, blob: []const u8) {
    if blob.len == 0usize || blob.len > 67108864usize { ret }
    let (file, file_error) = mem.alloc[u8](a, 28usize + blob.len)
    if file_error != ok { ret }
    copy_bytes(file[0usize..8usize], "NEPGPU01")
    cache_put_u64(file, 8usize, key)
    cache_put_u64(file, 16usize, u64(blob.len))
    cache_put_u32(file, 24usize, hash.crc32c(blob))
    copy_bytes(file[28usize..], blob)
    var (temporary, temporary_error) = str.builder(a, path.len + 32usize)
    if temporary_error != ok { ret }
    if str.push(&temporary, path) != ok || str.push(&temporary, ".tmp-") != ok || str.push_usize(&temporary, os.current_thread_id()) != ok { ret }
    let temporary_path = str.done(&temporary)
    if fs.write_file(a, temporary_path, file) != ok {
        let removed = fs.remove_file(a, temporary_path)
        ret
    }
    var options: fs.ReplaceOptions = zero
    options.overwrite = true
    options.durable = true
    if fs.replace(a, temporary_path, path, options) != ok {
        let removed = fs.remove_file(a, temporary_path)
    }
}

fn cache_put_u32(bytes: []u8, at: usize, value: u32) {
    var rest = value
    var k = 0usize
    while k < 4usize {
        bytes[at + k] = u8(rest & 255u32)
        rest = rest >> 8u32
        k += 1usize
    }
}

fn cache_put_u64(bytes: []u8, at: usize, value: u64) {
    var rest = value
    var k = 0usize
    while k < 8usize {
        bytes[at + k] = u8(rest & 255u64)
        rest = rest >> 8u32
        k += 1usize
    }
}

fn cache_u32(bytes: []const u8, at: usize) -> u32 {
    ret u32(bytes[at]) | (u32(bytes[at + 1usize]) << 8u32) | (u32(bytes[at + 2usize]) << 16u32) | (u32(bytes[at + 3usize]) << 24u32)
}

fn cache_u64(bytes: []const u8, at: usize) -> u64 {
    ret u64(cache_u32(bytes, at)) | (u64(cache_u32(bytes, at + 4usize)) << 32u32)
}

// A kernel's module back from its hex digits (D1611).
fn hex_bytes(a: *mem.Arena, digits: str) -> ([]u8, err) {
    if digits.len % 2usize != 0usize { ret (zero, Unsupported) }
    let (bytes, bytes_error) = mem.alloc[u8](a, digits.len / 2usize)
    if bytes_error != ok { ret (zero, bytes_error) }
    var at = 0usize
    while at < bytes.len {
        let high = hex_digit(digits[2usize * at])
        let low = hex_digit(digits[2usize * at + 1usize])
        if high > 15usize || low > 15usize { ret (zero, Unsupported) }
        bytes[at] = u8(high * 16usize + low)
        at += 1usize
    }
    ret (bytes, ok)
}

fn hex_digit(digit: u8) -> usize {
    if digit >= 48u8 && digit <= 57u8 { ret usize(digit) - 48usize }
    if digit >= 97u8 && digit <= 102u8 { ret usize(digit) - 87usize }
    ret 16usize
}

fn set_ids(group: usize, local: usize) {
    let lx = local % launch_size[0usize]
    let ly = (local / launch_size[0usize]) % launch_size[1usize]
    let lz = local / (launch_size[0usize] * launch_size[1usize])
    let wx = group % launch_groups[0usize]
    let wy = (group / launch_groups[0usize]) % launch_groups[1usize]
    let wz = group / (launch_groups[0usize] * launch_groups[1usize])
    lid = Id { x: u32(lx), y: u32(ly), z: u32(lz) }
    wgid = Id { x: u32(wx), y: u32(wy), z: u32(wz) }
    gid = Id { x: u32(wx * launch_size[0usize] + lx), y: u32(wy * launch_size[1usize] + ly), z: u32(wz * launch_size[2usize] + lz) }
    sid = u32(local % usize(subgroup_width))
    launch_local = local
}

fn subgroup_wait(pc: usize) -> bool { ret pc >= SUBGROUP_PC && pc < FAULTED }

fn subgroup_ready(frames: []u8, base: usize, bytes_per_frame: usize, per_group: usize, local: usize, pc: usize) -> bool {
    let first = local / usize(subgroup_width) * usize(subgroup_width)
    var end = first + usize(subgroup_width)
    if end > per_group { end = per_group }
    var at = first
    while at < end {
        let peer = base + at * bytes_per_frame
        let reached = frame_pc(frames, peer)
        if reached != FAULTED && (reached != pc || !same_barrier(frames, base + local * bytes_per_frame, peer)) { ret false }
        at += 1usize
    }
    ret true
}

fn workgroup_ready(frames: []u8, base: usize, bytes_per_frame: usize, per_group: usize, local: usize, pc: usize) -> bool {
    var at = 0usize
    while at < per_group {
        let peer = base + at * bytes_per_frame
        let reached = frame_pc(frames, peer)
        if reached != FAULTED && (reached != pc || !same_barrier(frames, base + local * bytes_per_frame, peer)) { ret false }
        at += 1usize
    }
    ret true
}

fn barrier_number(pc: usize) -> usize {
    if subgroup_wait(pc) { ret pc - SUBGROUP_PC }
    ret pc
}

fn frame_pc(frames: []u8, at: usize) -> usize {
    var value = 0usize
    var i = 8usize
    while i > 0usize {
        i -= 1usize
        value = (value << 8usize) | usize(frames[at + i])
    }
    ret value
}

fn same_barrier(frames: []u8, left: usize, right: usize) -> bool {
    if frame_pc(frames, left) != frame_pc(frames, right) { ret false }
    let depth = frame_pc(frames, left + 8usize)
    if depth != frame_pc(frames, right + 8usize) { ret false }
    var at = 0usize
    while at < depth {
        if frame_pc(frames, left + 16usize + 8usize * at) != frame_pc(frames, right + 16usize + 8usize * at) { ret false }
        at += 1usize
    }
    ret true
}

fn write_decimal(out: []u8, at: usize, v: usize) -> usize {
    var digits: [20]u8 = zero
    var n = 0usize
    var rest = v
    if rest == 0usize {
        digits[0usize] = 48u8
        n = 1usize
    }
    while rest > 0usize {
        digits[n] = u8(48usize + rest % 10usize)
        rest = rest / 10usize
        n += 1usize
    }
    var i = 0usize
    while i < n {
        out[at + i] = digits[n - 1usize - i]
        i += 1usize
    }
    ret at + n
}

fn write_text(out: []u8, at: usize, text: str) -> usize {
    var i = 0usize
    while i < text.len {
        out[at + i] = text[i]
        i += 1usize
    }
    ret at + text.len
}

fn write_id(out: []u8, at0: usize, group: usize, local: usize) -> usize {
    set_ids(group, local)
    var at = write_text(out, at0, "invocation (")
    at = write_decimal(out, at, usize(gid.x))
    at = write_text(out, at, ", ")
    at = write_decimal(out, at, usize(gid.y))
    at = write_text(out, at, ", ")
    at = write_decimal(out, at, usize(gid.z))
    at = write_text(out, at, ") of workgroup (")
    at = write_decimal(out, at, usize(wgid.x))
    at = write_text(out, at, ", ")
    at = write_decimal(out, at, usize(wgid.y))
    at = write_text(out, at, ", ")
    at = write_decimal(out, at, usize(wgid.z))
    ret write_text(out, at, ")")
}

// The divergence trap (spec section 10): `trap[barrier]: invocation (7, 0, 0) of
// workgroup (3, 0, 0) returned before barrier 1 that invocation (0, 0, 0) reached`,
// or `... reached barrier 2 while invocation (0, 0, 0) reached barrier 1`, written
// to stderr; then the process ends as a trap does.
fn divergence(group: usize, stopped_local: usize, stopped_at: usize, other_local: usize, other_at: usize) {
    var line: [256]u8 = zero
    var at = write_text(line[0..], 0usize, "trap[barrier]: ")
    at = write_id(line[0..], at, group, stopped_local)
    if stopped_at == DONE {
        at = write_text(line[0..], at, " returned before barrier ")
        at = write_decimal(line[0..], at, barrier_number(other_at))
        at = write_text(line[0..], at, " that ")
        at = write_id(line[0..], at, group, other_local)
        at = write_text(line[0..], at, " reached")
    } else {
        at = write_text(line[0..], at, " reached barrier ")
        at = write_decimal(line[0..], at, barrier_number(stopped_at))
        at = write_text(line[0..], at, " while ")
        at = write_id(line[0..], at, group, other_local)
        at = write_text(line[0..], at, " reached barrier ")
        at = write_decimal(line[0..], at, barrier_number(other_at))
        if stopped_at == other_at && stopped_local != other_local { at = write_text(line[0..], at, " (different loop occurrence)") }
    }
    line[at] = 10u8
    at += 1usize
    let error_output = os.stderr()
    let (written, write_error) = os.write(error_output, line[..at])
    os.exit(134i32)
}

// A whole launch on the calling thread: the grid against the kernel's workgroup
// size `(x, y, z)`, one frame of `frame_bytes` per invocation of a workgroup, and
// `step(ctx, frame)` run for every invocation in local-id order, round after round,
// until all have returned -- each round ending at one barrier for all of them.
// `module`, `entry` and `layout` are the kernel's for a Vulkan device (D1611): its
// SPIR-V as hex digits, its entry point, and a character per parameter -- `s` a slice,
// `1` to `8` a scalar's size in bytes, `?` what the argument block cannot carry yet. The
// CPU ignores them.
fn launch_run(q: *Queue, grid: Grid, x: usize, y: usize, z: usize, frame_bytes: usize, shared_bytes: usize, step: fn(opaque: *void, frame: *u8, workgroup: *u8), ctx: *void, requirements: usize, module: str, entry: str, layout: str) -> err {
    // A launch does not finish the ones before it (D5879): on Metal they stay in flight, in order, on one command queue.
    let (state, state_error) = queue_state_launch(q)
    if state_error != ok { ret state_error }
    defer unlock_state(state.device)
    var available = CPU_CAPABILITIES
    if state.device.backend == .Vulkan { available = state.device.physical.caps }
    if heap_backend(state.device.backend) {
        let driver = driver_of(state.device.backend)
        available = driver.capabilities(state.device.metal)
    }
    if (requirements & available) != requirements { ret Unsupported }
    if state.device.backend == .Vulkan || heap_backend(state.device.backend) { ret launch_device(state, grid, x, y, z, shared_bytes, ctx, module, entry, layout) }
    // A CPU run under `ftz` sets MXCSR's FTZ and DAZ (D4203), which flush `f64` as well:
    // a kernel that is both `ftz` and `f64` cannot keep section 11's "`f64` is not
    // flushed" there, so it is refused rather than run flushed.
    if (requirements & 144usize) == 144usize { ret Unsupported }
    locks.mutex_lock(&cpu_launch_locks[0usize])
    defer locks.mutex_unlock(&cpu_launch_locks[0usize])
    if launch_active { ret Unsupported }
    if !workgroup_fits(x, y, z, 1024usize) { ret Unsupported }
    let (gx, gx_error) = groups_along(grid.x, x)
    if gx_error != ok { ret gx_error }
    let (gy, gy_error) = groups_along(grid.y, y)
    if gy_error != ok { ret gy_error }
    let (gz, gz_error) = groups_along(grid.z, z)
    if gz_error != ok { ret gz_error }
    let per_group = x * y * z
    var bytes_per_frame = frame_bytes
    if bytes_per_frame < 8usize { bytes_per_frame = 8usize }
    bytes_per_frame = (bytes_per_frame + 15usize) / 16usize * 16usize
    if shared_bytes > 49152usize { ret TooLarge }
    let arena = state.device.arena
    let scratch_top = mem.mark(arena)
    defer mem.reset(arena, scratch_top)
    let (frames, frames_error) = mem.alloc[u8](arena, per_group * bytes_per_frame + 16usize)
    if frames_error != ok { ret frames_error }
    // Frames start sixteen-aligned: the arena's cursor may not.
    var base = 0usize
    let misalign = mem.address_of(&frames[0usize]) % 16usize
    if misalign != 0usize { base = 16usize - misalign }
    // The workgroup's shared memory (section 10): 48 KB is every desktop part's
    // limit; filled with 0xCD before every workgroup, so a read before the barrier
    // that publishes it is recognisable.
    var shared_size = shared_bytes
    if shared_size < 16usize { shared_size = 16usize }
    let (shared_storage, shared_error) = mem.alloc[u8](arena, shared_size + 16usize)
    if shared_error != ok { ret shared_error }
    var shared_base = 0usize
    let shared_misalign = mem.address_of(&shared_storage[0usize]) % 16usize
    if shared_misalign != 0usize { shared_base = 16usize - shared_misalign }
    launch_size[0usize] = x
    launch_size[1usize] = y
    launch_size[2usize] = z
    launch_groups[0usize] = gx
    launch_groups[1usize] = gy
    launch_groups[2usize] = gz
    launch_active = true
    launch_queue = state
    var group = 0usize
    let group_count = gx * gy * gz
    while group < group_count {
        var i = 0usize
        while i < per_group * bytes_per_frame {
            frames[base + i] = 0u8
            i += 1usize
        }
        i = 0usize
        while i < shared_size {
            shared_storage[shared_base + i] = 205u8
            i += 1usize
        }
        var runnable: [1024]bool = zero
        while true {
            var any_active = false
            var any_runnable = false
            var local = 0usize
            while local < per_group {
                let pc = frame_pc(frames, base + local * bytes_per_frame)
                runnable[local] = false
                if pc != DONE && pc != FAULTED {
                    any_active = true
                    if pc == 0usize { runnable[local] = true }
                    if subgroup_wait(pc) { runnable[local] = subgroup_ready(frames, base, bytes_per_frame, per_group, local, pc) }
                    if pc != 0usize && !subgroup_wait(pc) { runnable[local] = workgroup_ready(frames, base, bytes_per_frame, per_group, local, pc) }
                    if runnable[local] { any_runnable = true }
                }
                local += 1usize
            }
            if !any_active { break }
            if !any_runnable {
                var waiting_at = DONE
                var waiting_local = 0usize
                local = 0usize
                while local < per_group {
                    let reached = frame_pc(frames, base + local * bytes_per_frame)
                    if reached != DONE && reached != FAULTED {
                        waiting_at = reached
                        waiting_local = local
                        break
                    }
                    local += 1usize
                }
                var first = 0usize
                var end = per_group
                if subgroup_wait(waiting_at) {
                    first = waiting_local / usize(subgroup_width) * usize(subgroup_width)
                    end = first + usize(subgroup_width)
                    if end > per_group { end = per_group }
                }
                local = first
                while local < end {
                    let reached = frame_pc(frames, base + local * bytes_per_frame)
                    if reached != FAULTED && !same_barrier(frames, base + local * bytes_per_frame, base + waiting_local * bytes_per_frame) { divergence(group, local, reached, waiting_local, waiting_at) }
                    local += 1usize
                }
                divergence(group, waiting_local, waiting_at, waiting_local, waiting_at)
            }
            local = 0usize
            while local < per_group {
                subgroup_snapshot[local] = subgroup_values[local]
                subgroup_word_snapshot[local] = subgroup_words[local]
                subgroup_lane_snapshot[local] = subgroup_lanes[local]
                let state_at = frame_pc(frames, base + local * bytes_per_frame)
                subgroup_active[local] = state_at != DONE && state_at != FAULTED
                local += 1usize
            }
            local = 0usize
            while local < per_group {
                if runnable[local] {
                    set_ids(group, local)
                    step(ctx, &frames[base + local * bytes_per_frame], &shared_storage[shared_base])
                }
                local += 1usize
            }
        }
        group += 1usize
    }
    launch_active = false
    state.serial += 1u64
    ret ok
}

// ------------------------------------------------------- sort and attention
//
// Two kernels the plan names on this module: `sort_bitonic` and `attention_flash`.
// `gpu.launch[K]` is a qualified spelling the checker matches on an import of
// `e.gpu`, which this module cannot be, so each launch here is the launcher's own
// shape written by hand: an argument block, a step that runs one invocation by
// `gid.x` and writes the done mark, and `launch_run` over the grid -- one
// submission per launch, the same scheduler and fault buffer as any kernel.

// A typed slice over a live buffer's storage: `mem.alloc` on an arena laid over its
// bytes, the one way source turns bytes into a `[]T`. The debug build's alloc
// fills what it hands out with 0xCD (D217), so the bytes are held in a copy at
// the device arena's top meanwhile and the top is given back. ponytail: one
// memcpy each way per view; a typed `mem.view` would make it free.
fn device_slice[T: type](state: *QueueState, buf: Buf[T]) -> ([]T, err) {
    let (slot, slot_error) = slot_of(state, buf.owner, buf.slot, buf.generation)
    if slot_error != ok { ret (zero, slot_error) }
    let buffer = state.device.buffers[slot]
    if buffer.count == 0usize { ret (zero, ok) }
    let a = state.device.arena
    let top = mem.mark(a)
    let (held, held_error) = mem.alloc[u8](a, buffer.bytes.len)
    if held_error != ok { ret (zero, held_error) }
    copy_bytes(held, buffer.bytes)
    var over: mem.Arena = zero
    over.base = &buffer.bytes[0usize]
    over.cap = buffer.bytes.len
    over.off = 0usize
    let (elements, elements_error) = mem.alloc[T](&over, buffer.count)
    if elements_error != ok { ret (zero, elements_error) }
    copy_bytes(buffer.bytes, held)
    mem.reset(a, top)
    ret (elements, ok)
}

// The done mark a returning invocation leaves in its frame.
fn mark_done(frame: *u8) {
    let pc = mem.cast[*usize](frame)
    *pc = DONE
}

// One compare-exchange of the bitonic network: invocation `i` against its partner
// `i ^ j` in the stage of size `k`, ascending where bit `k` of `i` is clear; the
// lower index of the pair does the exchange, the higher returns.
fn bitonic_step(keys: []u32, i: u32, j: u32, k: u32) {
    let partner = i ^ j
    if partner <= i || usize(partner) >= keys.len { ret }
    let x = keys[usize(i)]
    let y = keys[usize(partner)]
    let ascending = (i & k) == 0u32
    if (ascending && x > y) || (!ascending && x < y) {
        keys[usize(i)] = y
        keys[usize(partner)] = x
    }
}

type SortArgs = struct { keys: []u32, n: u32, j: u32, k: u32 }

fn sort_step(ctx: *void, frame: *u8, workgroup: *u8) {
    let args = mem.cast[*SortArgs](ctx)
    let i = gid.x
    if i < args.n { bitonic_step(args.keys, i, args.j, args.k) }
    mark_done(frame)
}

// A one-dimensional launch has at most 65,535 workgroups of 256 invocations.
const MAX_LAUNCH_INVOCATIONS: usize = 16776960usize
// Bitonic sort rounds its input up to a power of two. The next size after this
// limit is 16,777,216, which would need 65,536 workgroups.
const MAX_SORT: usize = 8388608usize

// The first `n` keys of `buffer` sorted ascending by a bitonic network: for every
// stage `k` (2, 4, ..., p) and pass `j` (k/2, ..., 1) one launch of `p` invocations,
// each one compare-exchange. `p` is `n` rounded up to a power of two; a shorter
// `n` is sorted through a padded device copy whose tail is `0xFFFFFFFF`, the
// largest key, and written back over the first `n`. `n` past the buffer's length,
// or past MAX_SORT (the largest power-of-two launch that fits the grid), is `TooLarge`.
fn sort_bitonic(device: *Device, q: *Queue, buffer: Buf[u32], n: usize) -> err {
    let (owner, owner_error) = state_of(device)
    if owner_error != ok { ret owner_error }
    // An owner id is immutable; do not hold two different device locks together.
    let owner_id = owner.owner
    unlock_state(owner)
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret state_error }
    defer unlock_state(state.device)
    if owner_id != state.device.owner || buffer.owner != owner_id { ret WrongDevice }
    if n > buffer.len || n > MAX_SORT { ret TooLarge }
    if n < 2usize { ret ok }
    var p = 1usize
    while p < n { p = p << 1u32 }
    let (keys, keys_error) = device_slice[u32](state, buffer)
    if keys_error != ok { ret keys_error }
    var work = keys[..n]
    var padded: Buf[u32] = zero
    if p != n {
        let (padded_buf, padded_error) = alloc[u32](q, p)
        if padded_error != ok { ret padded_error }
        padded = padded_buf
        let (scratch, scratch_error) = device_slice[u32](state, padded)
        if scratch_error != ok { ret scratch_error }
        mem.copy[u32](scratch, keys[..n])
        var fill = n
        while fill < p {
            scratch[fill] = 4294967295u32
            fill += 1usize
        }
        work = scratch
    }
    var args = SortArgs { keys: work, n: u32(p), j: 0u32, k: 0u32 }
    var k = 2usize
    while k <= p {
        var j = k >> 1u32
        while j > 0usize {
            args.j = u32(j)
            args.k = u32(k)
            try launch_run(q, grid1(p), 256usize, 1usize, 1usize, 16usize, 0usize, sort_step, mem.cast[*void](&args), 0usize, "", "", "")
            j = j >> 1u32
        }
        k = k << 1u32
    }
    if p != n {
        mem.copy[u32](keys[..n], work[..n])
        try release[u32](q, padded)
    }
    ret ok
}

const MAX_HEAD: usize = 256usize

type AttentionArgs = struct { query: []const f32, key: []const f32, value: []const f32, out: []f32, n: u32, d: u32, tile: u32, scale: f32 }

// One query row of FlashAttention: the key tiles in order, each scored against the
// row, and the running max, sum and accumulator rescaled by `exp(old - new)` when
// a tile raises the max -- the online softmax, so no second pass over the keys.
// `scores` holds one tile, `acc` one output row; both cap at MAX_HEAD.
fn attention_row(args: *AttentionArgs, row: usize) {
    let n = usize(args.n)
    let d = usize(args.d)
    let tile = usize(args.tile)
    var scores: [256]f32 = zero
    var acc: [256]f32 = zero
    var running_max: f32 = -3.0e38
    var running_sum: f32 = 0.0
    var start = 0usize
    while start < n {
        var stop = start + tile
        if stop > n { stop = n }
        var tile_max: f32 = -3.0e38
        var j = start
        while j < stop {
            var dot: f32 = 0.0
            var dim = 0usize
            while dim < d {
                dot = dot + args.query[row * d + dim] * args.key[j * d + dim]
                dim += 1usize
            }
            let s = dot * args.scale
            scores[j - start] = s
            if s > tile_max { tile_max = s }
            j += 1usize
        }
        var new_max = running_max
        if tile_max > new_max { new_max = tile_max }
        let correction = math.exp[f32](running_max - new_max)
        running_sum = running_sum * correction
        var col = 0usize
        while col < d {
            acc[col] = acc[col] * correction
            col += 1usize
        }
        j = start
        while j < stop {
            let weight = math.exp[f32](scores[j - start] - new_max)
            running_sum = running_sum + weight
            var lane = 0usize
            while lane < d {
                acc[lane] = acc[lane] + weight * args.value[j * d + lane]
                lane += 1usize
            }
            j += 1usize
        }
        running_max = new_max
        start = stop
    }
    var o = 0usize
    while o < d {
        args.out[row * d + o] = acc[o] / running_sum
        o += 1usize
    }
}

fn attention_step(ctx: *void, frame: *u8, workgroup: *u8) {
    let args = mem.cast[*AttentionArgs](ctx)
    let i = gid.x
    if i < args.n { attention_row(args, usize(i)) }
    mark_done(frame)
}

// FlashAttention over `query`, `key`, `value` of shape `(n, d)`, row-major, into
// `out` of the same shape: one launch of `n` invocations, each one query row over
// the keys in tiles of `tile` rows (`attention_row`), `scale` applied to every
// score (`1 / sqrt(d)` for the usual attention). Answers the tiles each row
// walked, `ceil(n / tile)`. `d` or `tile` past MAX_HEAD, a zero `tile`, or a
// buffer shorter than `n * d` is `TooLarge`.
fn attention_flash(device: *Device, q: *Queue, query: Buf[f32], key: Buf[f32], value: Buf[f32], out: Buf[f32], n: usize, d: usize, tile: usize, scale: f32) -> (usize, err) {
    let (owner, owner_error) = state_of(device)
    if owner_error != ok { ret (0usize, owner_error) }
    let owner_id = owner.owner
    unlock_state(owner)
    let (state, state_error) = queue_state(q)
    if state_error != ok { ret (0usize, state_error) }
    defer unlock_state(state.device)
    if owner_id != state.device.owner { ret (0usize, WrongDevice) }
    if query.owner != owner_id || key.owner != owner_id || value.owner != owner_id || out.owner != owner_id { ret (0usize, WrongDevice) }
    if d == 0usize || d > MAX_HEAD || tile == 0usize || tile > MAX_HEAD || n > MAX_LAUNCH_INVOCATIONS { ret (0usize, TooLarge) }
    let total = n * d
    if query.len < total || key.len < total || value.len < total || out.len < total { ret (0usize, TooLarge) }
    // Invocations write their own `out` row as they finish, so an `out` that is one of
    // the input buffers (same slot and generation) would overwrite rows later ones still
    // read. The buffers are the same allocation when both fields agree (owner is equal
    // above); refuse it rather than return a silently wrong result (#643).
    if (out.slot == query.slot && out.generation == query.generation) || (out.slot == key.slot && out.generation == key.generation) || (out.slot == value.slot && out.generation == value.generation) { ret (0usize, InvalidHandle) }
    let tiles = (n + tile - 1usize) / tile
    if n == 0usize { ret (0usize, ok) }
    let (query_view, query_error) = device_slice[f32](state, query)
    if query_error != ok { ret (0usize, query_error) }
    let (key_view, key_error) = device_slice[f32](state, key)
    if key_error != ok { ret (0usize, key_error) }
    let (value_view, value_error) = device_slice[f32](state, value)
    if value_error != ok { ret (0usize, value_error) }
    let (out_view, out_error) = device_slice[f32](state, out)
    if out_error != ok { ret (0usize, out_error) }
    var args = AttentionArgs { query: query_view, key: key_view, value: value_view, out: out_view, n: u32(n), d: u32(d), tile: u32(tile), scale: scale }
    let run_error = launch_run(q, grid1(n), 256usize, 1usize, 1usize, 16usize, 0usize, attention_step, mem.cast[*void](&args), 0usize, "", "", "")
    if run_error != ok { ret (0usize, run_error) }
    ret (tiles, ok)
}

// write_image copies straight into the image and read_image_rect reads a sub-rectangle back: a
// 3x2 patch written at (2, 1) of a 6x4 image, the rest untouched, read whole and as the patch alone.
@test
fn image_rectangles_round_trip(a: *mem.Arena) -> err {
    let (device, open_error) = open(a, .Cpu, 0u32)
    if open_error != ok { ret open_error }
    defer let _ = close(device)
    let (q, queue_error) = queue(device)
    if queue_error != ok { ret queue_error }
    let (img, image_error) = image(q, 6u32, 4u32, .Bgra8)
    if image_error != ok { ret image_error }
    var blank: [24]u32 = zero
    try write_image(q, img, 0u32, 0u32, 6u32, 4u32, blank[0..])
    let patch: [6]u32 = [6]u32 { 1u32, 2u32, 3u32, 4u32, 5u32, 6u32 }
    try write_image(q, img, 2u32, 1u32, 3u32, 2u32, patch[0..])
    var whole: [24]u32 = zero
    try read_image(q, img, whole[0..])
    if whole[0usize] != 0u32 { ret Unsupported }
    if whole[8usize] != 1u32 || whole[10usize] != 3u32 || whole[14usize] != 4u32 || whole[16usize] != 6u32 || whole[11usize] != 0u32 { ret InvalidHandle }
    var part: [6]u32 = zero
    try read_image_rect(q, img, 2u32, 1u32, 3u32, 2u32, part[0..])
    if part[0usize] != 1u32 { ret OutOfMemory }
    if part[2usize] != 3u32 || part[3usize] != 4u32 || part[5usize] != 6u32 { ret InvalidHandle }
    if write_image(q, img, 5u32, 0u32, 2u32, 1u32, patch[0..2]) != TooLarge { ret InvalidHandle }
    ret ok
}

// `choose_device` (D5925): a supported discrete GPU first by default, else index 0; the named kind or index otherwise; an
// unsupported device is never chosen.
@test
fn default_choice_prefers_a_supported_discrete_device(a: *mem.Arena) -> err {
    var records: [3]DeviceInfo = zero
    records[0usize].kind = .Integrated
    records[0usize].supported = true
    records[1usize].kind = .Discrete
    records[1usize].supported = true
    records[2usize].kind = .Discrete
    records[2usize].supported = true
    let (def, found) = choose_device(records[0usize..3usize], OpenOptions { choice: .Default, index: 0u32 })
    if !found || def != 1u32 { ret Unsupported }
    let (integrated, integrated_found) = choose_device(records[0usize..3usize], OpenOptions { choice: .Integrated, index: 0u32 })
    if !integrated_found || integrated != 0u32 { ret Unsupported }
    let (named, named_found) = choose_device(records[0usize..3usize], OpenOptions { choice: .Index, index: 2u32 })
    if !named_found || named != 2u32 { ret Unsupported }
    records[1usize].supported = false
    let (skipped, skipped_found) = choose_device(records[0usize..3usize], OpenOptions { choice: .Default, index: 0u32 })
    if !skipped_found || skipped != 2u32 { ret Unsupported }
    let (_, absent_found) = choose_device(records[0usize..3usize], OpenOptions { choice: .Index, index: 1u32 })
    if absent_found { ret Unsupported }
    records[0usize].kind = .Integrated
    records[2usize].supported = false
    let (only, only_found) = choose_device(records[0usize..3usize], OpenOptions { choice: .Default, index: 0u32 })
    if !only_found || only != 0u32 { ret Unsupported }
    ret ok
}

// A minimal SPIR-V module (header, OpCapability Shader, OpCapability DenormPreserve, OpExecutionMode DenormPreserve, OpMemoryModel)
// loses exactly the two denormal instructions (D5950).
@test
fn denorm_preserve_is_stripped_from_spirv(a: *mem.Arena) -> err {
    var words: [16]u32 = zero
    words[0usize] = 119734787u32
    words[5usize] = 17u32 | (2u32 << 16u32)
    words[6usize] = 1u32
    words[7usize] = 17u32 | (2u32 << 16u32)
    words[8usize] = 4464u32
    words[9usize] = 16u32 | (4u32 << 16u32)
    words[10usize] = 1u32
    words[11usize] = 4459u32
    words[12usize] = 32u32
    words[13usize] = 14u32 | (3u32 << 16u32)
    var bytes: [64]u8 = zero
    var i = 0usize
    while i < 16usize {
        bytes[i * 4usize] = u8(words[i] % 256u32)
        bytes[i * 4usize + 1usize] = u8((words[i] / 256u32) % 256u32)
        bytes[i * 4usize + 2usize] = u8((words[i] / 65536u32) % 256u32)
        bytes[i * 4usize + 3usize] = u8(words[i] / 16777216u32)
        i += 1usize
    }
    let (kept, kept_error) = strip_denorm_preserve(a, bytes[0usize..64usize])
    // 64 bytes less the capability (8) and the execution mode (16) is 40, and the Shader capability and memory model stay.
    if kept_error != ok || kept.len != 40usize { ret Unsupported }
    if kept[20usize] != 17u8 || kept[24usize] != 1u8 || kept[28usize] != 14u8 { ret Unsupported }
    ret ok
}

// A swapchain image lacks every frame since it was last shown: the boxes since then join (D5928).
@test
fn damage_boxes_join(a: *mem.Arena) -> err {
    var none = Damage { x0: 0u32, y0: 0u32, x1: 0u32, y1: 0u32 }
    let one = Damage { x0: 10u32, y0: 20u32, x1: 30u32, y1: 40u32 }
    let two = Damage { x0: 5u32, y0: 30u32, x1: 25u32, y1: 60u32 }
    let from_none = damage_union(none, one)
    if from_none.x0 != 10u32 || from_none.y1 != 40u32 { ret Unsupported }
    let joined = damage_union(one, two)
    if joined.x0 != 5u32 || joined.y0 != 20u32 || joined.x1 != 30u32 || joined.y1 != 60u32 { ret Unsupported }
    let kept = damage_union(one, none)
    if kept.x1 != 30u32 { ret Unsupported }
    ret ok
}
