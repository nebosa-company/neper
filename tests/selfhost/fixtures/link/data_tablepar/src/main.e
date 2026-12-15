// The parallel stable sort of `e.algo.psort` and the view's parallel text-rank build. Every
// parallel answer must equal the sequential one: u32 items with heavy ties (stability shows in
// the payload), odd worker counts and sizes, and a 150,000-row heap-string column ranked and
// sorted with one and with four workers.
use e.os
use e.mem
use e.algo.psort as psort
use e.algo.sort
use e.data.table as table
use e.data.tableview as view

type Keys = struct { items: []u32 }

// items are indexes into `keys`; ordering is by keys[index] only, so ties expose instability
fn by_key(ctx: *void, x: u32, y: u32) -> i32 {
    let keys = mem.cast[*Keys](ctx)
    let kx = keys.items[usize(x)]
    let ky = keys.items[usize(y)]
    if kx < ky { ret -1i32 }
    if kx > ky { ret 1i32 }
    ret 0i32
}

fn by_key_seq(keys: *Keys, x: u32, y: u32) -> i32 { ret by_key(mem.cast[*void](keys), x, y) }

fn check_sizes(a: *mem.Arena, n: usize, workers: usize, code: i32) {
    let marker = mem.mark(a)
    let (keys, ke) = mem.alloc[u32](a, n)
    let (items, ie) = mem.alloc[u32](a, n)
    let (want, we) = mem.alloc[u32](a, n)
    if ke != ok || ie != ok || we != ok { os.exit(code) }
    var state = 88172645463325252u64
    var i = 0usize
    while i < n {
        state = state *% 6364136223846793005u64 +% 1442695040888963407u64
        keys[i] = u32((state >> 40u64) % 97u64)
        items[i] = u32(i)
        want[i] = u32(i)
        i += 1usize
    }
    var held = Keys { items: keys }
    if sort.stable_in_place_by[u32, Keys](a, want, &held, by_key_seq) != ok { os.exit(code + 1) }
    if psort.sort_u32(a, items, mem.cast[*void](&held), by_key, workers) != ok { os.exit(code + 2) }
    i = 0usize
    while i < n {
        if items[i] != want[i] { os.exit(code + 3) }
        i += 1usize
    }
    mem.reset(a, marker)
}


const ROWS: usize = 150000usize

// A heap-string column of 150,000 mixed-case texts and a dictionary column, sorted through a
// view with one worker and through a fresh one with four: the orders must be identical.
fn check_view(a: *mem.Arena) {
    var specs: [2]table.Spec = zero
    specs[0] = table.Spec { name: "s", kind: table.Kind.Str, heap_bytes: ROWS * 24usize, dict_cap: 0usize }
    specs[1] = table.Spec { name: "d", kind: table.Kind.Dict, heap_bytes: 600000usize, dict_cap: 40000usize }
    var (t, made) = table.create(a, specs[0usize..2usize], ROWS)
    if made != ok { os.exit(100) }
    var state = 1442695040888963407u64
    var buf: [24]u8 = zero
    var row = 0usize
    while row < ROWS {
        let (r, appended) = table.append_row(&t)
        if appended != ok || r != row { os.exit(101) }
        var len = 0usize
        while len < 16usize {
            state = state *% 6364136223846793005u64 +% 1442695040888963407u64
            let pick = u8((state >> 44u64) % 52u64)
            if pick < 26u8 { buf[len] = 65u8 + pick } else { buf[len] = 97u8 + pick - 26u8 }
            len += 1usize
        }
        if table.set_str(&t, 0usize, row, buf[0usize..len]) != ok { os.exit(102) }
        if table.set_str(&t, 1usize, row, buf[0usize..2usize]) != ok { os.exit(103) }
        row += 1usize
    }
    let (serial_made, serial_error) = view.create(a, &t)
    if serial_error != ok { os.exit(104) }
    var serial = serial_made
    let (wide_made, wide_error) = view.create(a, &t)
    if wide_error != ok { os.exit(105) }
    var wide = wide_made
    view.set_workers(&wide, 4usize)
    var keys: [2]view.Key = zero
    var column = 0usize
    while column < 2usize {
        keys[0] = view.column_key(column, false, true)
        if view.apply_sort(&serial, keys[0usize..1usize], a) != ok { os.exit(106) }
        if view.apply_sort(&wide, keys[0usize..1usize], a) != ok { os.exit(107) }
        let x = view.rows(&serial)
        let y = view.rows(&wide)
        if x.len != y.len || x.len != ROWS { os.exit(108) }
        var at = 0usize
        while at < ROWS {
            if x[at] != y[at] { os.exit(109) }
            at += 1usize
        }
        column += 1usize
    }
}

fn main(a: *mem.Arena, args: []str) -> err {
    check_sizes(a, 0usize, 4usize, 10)
    check_sizes(a, 1usize, 4usize, 10)
    check_sizes(a, 5000usize, 1usize, 20)
    check_sizes(a, 5000usize, 2usize, 30)
    check_sizes(a, 5001usize, 3usize, 40)
    check_sizes(a, 100003usize, 4usize, 50)
    check_sizes(a, 100003usize, 7usize, 60)
    check_view(a)
    os.exit(0)
    ret ok
}
