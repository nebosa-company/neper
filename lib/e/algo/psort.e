// A parallel stable sort of `u32` items under a caller comparer: the items are cut into one
// chunk per worker, each chunk is sorted on its own thread with `sort.stable_in_place_by`, and
// the sorted runs are merged pairwise, a level at a time, each merge on its own thread. The
// answer is identical to the sequential stable sort, whatever the worker count.
//
// The comparer runs on several threads at once, so it may only read. Each worker sorts out of
// a private arena carved from the caller's, and the caller's arena is not touched while the
// workers run.
//
// ponytail: threads are started per level (log2(workers) + 1 spawns of up to `workers`
// threads), not pooled; below `MIN_PARALLEL` items the sequential sort runs.

use e.mem
use e.thread
use e.algo.sort

error Failed

const MIN_PARALLEL: usize = 4096usize
const MAX_WORKERS: usize = 64usize
const STACK: usize = 262144usize

type Wrap = struct { ctx: *void, cmp: fn(*void, u32, u32) -> i32 }

type Job = struct {
    items: []u32,
    out: []u32,
    ctx: *void,
    cmp: fn(*void, u32, u32) -> i32,
    low: usize,
    mid: usize,
    high: usize,
    chunk: bool,
    bytes: []u8,
    failed: bool
}

fn through(w: *Wrap, x: u32, y: u32) -> i32 { ret w.cmp(w.ctx, x, y) }

fn work(j: *Job) {
    if j.chunk {
        var arena = mem.arena_from(j.bytes)
        var w = Wrap { ctx: j.ctx, cmp: j.cmp }
        if sort.stable_in_place_by[u32, Wrap](&arena, j.items[j.low..j.high], &w, through) != ok { j.failed = true }
        ret
    }
    var left = j.low
    var right = j.mid
    var at = j.low
    while at < j.high {
        var take_left = left < j.mid
        if take_left && right < j.high {
            if j.cmp(j.ctx, j.items[right], j.items[left]) < 0i32 { take_left = false }
        }
        if take_left {
            j.out[at] = j.items[left]
            left += 1usize
        } else {
            j.out[at] = j.items[right]
            right += 1usize
        }
        at += 1usize
    }
}

fn run_jobs(a: *mem.Arena, jobs: []Job) -> err {
    let (group, start_error) = thread.spawn_all[Job](a, work, jobs, STACK)
    if start_error != ok { ret start_error }
    let joined = thread.join_all(group)
    if joined != ok { ret joined }
    var at = 0usize
    while at < jobs.len {
        if jobs[at].failed { ret Failed }
        at += 1usize
    }
    ret ok
}

// Sorts `items` stably under `cmp(ctx, x, y)`; `workers` below 2 or a short input sorts on
// the calling thread. Arena use: one scratch copy of the items, per-worker merge scratch.
fn sort_u32(a: *mem.Arena, items: []u32, ctx: *void, cmp: fn(*void, u32, u32) -> i32, workers: usize) -> err {
    let n = items.len
    var count = workers
    if count > MAX_WORKERS { count = MAX_WORKERS }
    if n < MIN_PARALLEL || count < 2usize {
        var w = Wrap { ctx: ctx, cmp: cmp }
        ret sort.stable_in_place_by[u32, Wrap](a, items, &w, through)
    }
    let marker = mem.mark(a)
    let (spare, spare_error) = mem.alloc[u32](a, n)
    if spare_error != ok { ret spare_error }
    let chunk = (n + count - 1usize) / count
    let (jobs, jobs_error) = mem.alloc[Job](a, count)
    if jobs_error != ok { ret jobs_error }
    var made = 0usize
    var low = 0usize
    while low < n {
        var high = low + chunk
        if high > n { high = n }
        let (bytes, bytes_error) = mem.alloc[u8](a, (high - low) * 4usize + 512usize)
        if bytes_error != ok { ret bytes_error }
        jobs[made] = Job { items: items, out: spare, ctx: ctx, cmp: cmp, low: low, mid: high, high: high, chunk: true, bytes: bytes, failed: false }
        made += 1usize
        low = high
    }
    let first_error = run_jobs(a, jobs[0usize..made])
    if first_error != ok { ret first_error }
    // merge levels, ping-ponging between items and spare
    var in_items = true
    var width = chunk
    while width < n {
        var level = 0usize
        low = 0usize
        while low < n {
            var mid = low + width
            if mid > n { mid = n }
            var high = low + width * 2usize
            if high > n { high = n }
            var job = Job { items: items, out: spare, ctx: ctx, cmp: cmp, low: low, mid: mid, high: high, chunk: false, bytes: zero, failed: false }
            if !in_items { job = Job { items: spare, out: items, ctx: ctx, cmp: cmp, low: low, mid: mid, high: high, chunk: false, bytes: zero, failed: false } }
            jobs[level] = job
            level += 1usize
            low = high
        }
        let level_error = run_jobs(a, jobs[0usize..level])
        if level_error != ok { ret level_error }
        in_items = !in_items
        width = width * 2usize
    }
    if !in_items { mem.copy[u32](items, spare) }
    mem.reset(a, marker)
    ret ok
}
