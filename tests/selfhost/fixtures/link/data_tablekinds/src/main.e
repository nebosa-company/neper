// `e.data.table` Date (microseconds since the epoch, 64-bit) and Enum (ordinal, 32-bit) columns
// through the view: sort ascending and descending with nulls, a two-key sort, a filter, a
// single-row reposition after an edit, and the boxed accessor. Each ordering is checked against
// a naive stable reference.
use e.os
use e.mem
use e.data.table as table
use e.data.tableview as view

const N: usize = 60usize
const DAY: i64 = 86400000000i64
const C_WHEN: usize = 0usize
const C_LEVEL: usize = 1usize

fn when_of(r: usize) -> i64 { ret (i64((r * 7usize) % 13usize) - 6i64) * DAY }
fn level_of(r: usize) -> i32 { ret i32((r * 5usize) % 4usize) }
fn when_null(r: usize) -> bool { ret r % 10usize == 3usize }
fn level_null(r: usize) -> bool { ret r % 9usize == 4usize }

// reference order: nulls first ascending / last descending, stable by row
fn before(t: *const table.Table, col: usize, desc: bool, x: usize, y: usize) -> bool {
    let xn = table.is_null(t, col, x)
    let yn = table.is_null(t, col, y)
    if xn != yn { ret xn != desc }
    if xn { ret false }
    var xv = 0i64
    var yv = 0i64
    if col == C_WHEN {
        xv = table.get_i64(t, col, x)
        yv = table.get_i64(t, col, y)
    } else {
        xv = i64(table.get_i32(t, col, x))
        yv = i64(table.get_i32(t, col, y))
    }
    if xv == yv { ret false }
    if desc { ret xv > yv }
    ret xv < yv
}

fn reference(t: *const table.Table, out: []u32, col: usize, desc: bool) {
    var i = 0usize
    while i < N {
        out[i] = u32(i)
        i += 1usize
    }
    // insertion sort: stable
    i = 1usize
    while i < N {
        let item = out[i]
        var j = i
        while j > 0usize && before(t, col, desc, usize(item), usize(out[j - 1usize])) {
            out[j] = out[j - 1usize]
            j -= 1usize
        }
        out[j] = item
        i += 1usize
    }
}

fn same_order(v: *const view.View, want: []const u32, code: i32) {
    let got = view.rows(v)
    if got.len != want.len { os.exit(code) }
    var i = 0usize
    while i < want.len {
        if got[i] != want[i] { os.exit(code) }
        i += 1usize
    }
}

fn main(a: *mem.Arena, args: []str) -> err {
    var specs: [2]table.Spec = zero
    specs[0] = table.Spec { name: "when", kind: table.Kind.Date, heap_bytes: 0usize, dict_cap: 0usize }
    specs[1] = table.Spec { name: "level", kind: table.Kind.Enum, heap_bytes: 0usize, dict_cap: 0usize }
    var (t, made) = table.create(a, specs[0usize..2usize], N)
    if made != ok { os.exit(1) }
    var r = 0usize
    while r < N {
        let (row, appended) = table.append_row(&t)
        if appended != ok || row != r { os.exit(2) }
        if !when_null(r) { table.set_i64(&t, C_WHEN, r, when_of(r)) }
        if !level_null(r) { table.set_i32(&t, C_LEVEL, r, level_of(r)) }
        r += 1usize
    }
    if table.column_kind(&t, C_WHEN) != table.Kind.Date || table.column_kind(&t, C_LEVEL) != table.Kind.Enum { os.exit(3) }

    let (vv, ve) = view.create(a, &t)
    if ve != ok { os.exit(4) }
    var v = vv
    var want: [60]u32 = zero
    var keys: [2]view.Key = zero

    keys[0] = view.column_key(C_WHEN, false, true)
    if view.apply_sort(&v, keys[0usize..1usize], a) != ok { os.exit(10) }
    reference(&t, want[0usize..N], C_WHEN, false)
    same_order(&v, want[0usize..N], 11)

    keys[0] = view.column_key(C_WHEN, true, true)
    if view.apply_sort(&v, keys[0usize..1usize], a) != ok { os.exit(12) }
    reference(&t, want[0usize..N], C_WHEN, true)
    same_order(&v, want[0usize..N], 13)

    keys[0] = view.column_key(C_LEVEL, false, true)
    if view.apply_sort(&v, keys[0usize..1usize], a) != ok { os.exit(14) }
    reference(&t, want[0usize..N], C_LEVEL, false)
    same_order(&v, want[0usize..N], 15)

    keys[0] = view.column_key(C_LEVEL, true, true)
    if view.apply_sort(&v, keys[0usize..1usize], a) != ok { os.exit(16) }
    reference(&t, want[0usize..N], C_LEVEL, true)
    same_order(&v, want[0usize..N], 17)

    // two keys: level, then date descending (reference: stable by date desc, then by level asc)
    keys[0] = view.column_key(C_LEVEL, false, true)
    keys[1] = view.column_key(C_WHEN, true, true)
    if view.apply_sort(&v, keys[0usize..2usize], a) != ok { os.exit(18) }
    var by_date: [60]u32 = zero
    reference(&t, by_date[0usize..N], C_WHEN, true)
    var at = 0usize
    var level = 0usize
    // nulls of level first, then ordinals 0..3, each bucket in date-desc order
    var fill = 0usize
    var pass = 0usize
    while pass < 5usize {
        at = 0usize
        while at < N {
            let row = usize(by_date[at])
            var take = false
            if pass == 0usize { take = table.is_null(&t, C_LEVEL, row) } else { take = !table.is_null(&t, C_LEVEL, row) && usize(table.get_i32(&t, C_LEVEL, row)) == pass - 1usize }
            if take {
                want[fill] = u32(row)
                fill += 1usize
            }
            at += 1usize
        }
        pass += 1usize
    }
    if fill != N { os.exit(19) }
    same_order(&v, want[0usize..N], 20)

    // filter: date between day -2 and day 2, and level == 1
    var nodes: [3]view.Node = zero
    nodes[0] = view.group_node(view.NodeKind.And, 1usize, 2usize)
    nodes[1] = view.between_node(C_WHEN, view.Op.Between, view.int_operand(0i64 - 2i64 * DAY), view.int_operand(2i64 * DAY))
    nodes[2] = view.leaf_node(C_LEVEL, view.Op.Eq, view.int_operand(1i64))
    if view.apply_filter(&v, nodes[0usize..3usize], false, a) != ok { os.exit(21) }
    var expect = 0usize
    r = 0usize
    while r < N {
        if !when_null(r) && !level_null(r) && when_of(r) >= 0i64 - 2i64 * DAY && when_of(r) <= 2i64 * DAY && level_of(r) == 1i32 { expect += 1usize }
        r += 1usize
    }
    if expect == 0usize || view.len(&v) != expect { os.exit(22) }
    view.clear_filter(&v)

    // reposition one edited row to match a full re-sort
    keys[0] = view.column_key(C_WHEN, false, true)
    if view.apply_sort(&v, keys[0usize..1usize], a) != ok { os.exit(30) }
    table.set_i64(&t, C_WHEN, 17usize, 100i64 * DAY)
    if view.reposition(&v, keys[0usize..1usize], 17usize, a) != ok { os.exit(31) }
    reference(&t, want[0usize..N], C_WHEN, false)
    same_order(&v, want[0usize..N], 32)

    // boxed accessor keeps the column kind
    let cell = table.get_value(&t, C_LEVEL, 1usize)
    if cell.kind != table.Kind.Enum || cell.i != i64(level_of(1usize)) { os.exit(40) }
    let day = table.get_value(&t, C_WHEN, 17usize)
    if day.kind != table.Kind.Date || day.i != 100i64 * DAY { os.exit(41) }
    if table.set_value(&t, C_WHEN, 18usize, day) != ok || table.get_i64(&t, C_WHEN, 18usize) != 100i64 * DAY { os.exit(42) }
    os.exit(0)
    ret ok
}
