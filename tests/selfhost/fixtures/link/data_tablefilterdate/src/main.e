// `e.data.tableview` filter: the relative-date operators, a custom-function leaf and the
// chunked parallel evaluation. Dates are 64-bit microseconds in a Date column; the
// reference works on day numbers through civil dates and week indexes, a different route
// from the range arithmetic the view uses. Every check has its own exit code.
use e.os
use e.mem
use e.time
use e.data.table as table
use e.data.tableview as view

const N: usize = 40000usize
const DAY: i64 = 86400000000i64
const C_WHEN: usize = 0usize
const C_LEVEL: usize = 1usize
const SPAN: usize = 1700usize

fn mix(x: u64) -> u64 {
    var v = x *% 6364136223846793005u64 +% 1442695040888963407u64
    v = v ^ (v >> 29u64)
    v = v *% 6364136223846793005u64
    ret v ^ (v >> 32u64)
}

fn floor_div(x: i64, y: i64) -> i64 {
    var q = x / y
    if x % y != 0i64 && ((x < 0i64) != (y < 0i64)) { q -= 1i64 }
    ret q
}

fn month_index(d: i64) -> i64 {
    let (y, m, dd) = time.civil_from_days(d)
    ret y * 12i64 + m - 1i64
}

fn year_of(d: i64) -> i64 {
    let (y, m, dd) = time.civil_from_days(d)
    ret y
}

fn week_index(d: i64, week_start: i64) -> i64 { ret floor_div(d + 4i64 - week_start, 7i64) }

// the reference: does the day `d` satisfy `rel` (with count `n`) when today is `t`?
fn ref_rel(rel: view.Rel, n: i64, d: i64, t: i64, ws: i64) -> bool {
    let wd = week_index(d, ws)
    let wt = week_index(t, ws)
    if rel == view.Rel.Yesterday { ret d == t - 1i64 }
    if rel == view.Rel.Today { ret d == t }
    if rel == view.Rel.Tomorrow { ret d == t + 1i64 }
    if rel == view.Rel.LastNDays { ret d >= t - n && d < t }
    if rel == view.Rel.Last7Days { ret d >= t - 7i64 && d < t }
    if rel == view.Rel.Last14Days { ret d >= t - 14i64 && d < t }
    if rel == view.Rel.Last30Days { ret d >= t - 30i64 && d < t }
    if rel == view.Rel.LastWeek { ret wd == wt - 1i64 }
    if rel == view.Rel.LastTwoWeeks { ret wd == wt - 1i64 || wd == wt - 2i64 }
    if rel == view.Rel.LastMonth { ret month_index(d) == month_index(t) - 1i64 }
    if rel == view.Rel.LastYear { ret year_of(d) == year_of(t) - 1i64 }
    if rel == view.Rel.InPast { ret d < t }
    if rel == view.Rel.ThisWeek { ret wd == wt }
    if rel == view.Rel.ThisMonth { ret month_index(d) == month_index(t) }
    if rel == view.Rel.ThisYear { ret year_of(d) == year_of(t) }
    if rel == view.Rel.NextNDays { ret d > t && d <= t + n }
    if rel == view.Rel.Next7Days { ret d > t && d <= t + 7i64 }
    if rel == view.Rel.Next14Days { ret d > t && d <= t + 14i64 }
    if rel == view.Rel.Next30Days { ret d > t && d <= t + 30i64 }
    if rel == view.Rel.NextWeek { ret wd == wt + 1i64 }
    if rel == view.Rel.NextTwoWeeks { ret wd == wt + 1i64 || wd == wt + 2i64 }
    if rel == view.Rel.NextMonth { ret month_index(d) == month_index(t) + 1i64 }
    if rel == view.Rel.NextYear { ret year_of(d) == year_of(t) + 1i64 }
    ret d > t
}

fn day_of_row(t: *const table.Table, row: usize) -> i64 { ret floor_div(table.get_i64(t, C_WHEN, row), DAY) }

fn is_null_row(r: usize) -> bool { ret r % 23usize == 5usize }

fn day_for(r: usize, today: i64) -> i64 { ret today - i64(SPAN / 2usize) + i64(mix(u64(r)) % u64(SPAN)) }

fn micros_for(r: usize, today: i64) -> i64 {
    ret day_for(r, today) * DAY + i64(mix(u64(r) + 99u64) % u64(DAY))
}

fn every_seventh(ctx: *void, row: usize) -> bool { ret row % 7usize == 0usize }

type Count = struct { calls: usize }

fn counting(ctx: *void, row: usize) -> bool {
    let c = mem.cast[*Count](ctx)
    c.calls += 1usize
    ret row % 3usize == 1usize
}

fn same_rows(x: []const u32, y: []const u32) -> bool {
    if x.len != y.len { ret false }
    var i = 0usize
    while i < x.len {
        if x[i] != y[i] { ret false }
        i += 1usize
    }
    ret true
}

fn snapshot(v: *const view.View, out: []u32) -> usize {
    var at = 0usize
    while at < view.len(v) {
        out[at] = u32(view.row_at(v, at))
        at += 1usize
    }
    ret at
}

// the shown rows are exactly the rows of `before` the reference passes, in that order
fn verify(v: *const view.View, before: []const u32, want: []const bool, code: i32) -> usize {
    var expected = 0usize
    var at = 0usize
    while at < before.len {
        let row = usize(before[at])
        if want[row] {
            if expected >= view.len(v) || view.row_at(v, expected) != row { os.exit(code) }
            expected += 1usize
        }
        at += 1usize
    }
    if expected != view.len(v) { os.exit(code + 1) }
    ret expected
}

fn main(a: *mem.Arena, args: []str) -> err {
    let today = time.days_from_civil(2026i64, 12i64, 15i64)
    var specs: [2]table.Spec = zero
    specs[0] = table.Spec { name: "when", kind: table.Kind.Date, heap_bytes: 0usize, dict_cap: 0usize }
    specs[1] = table.Spec { name: "level", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    var (t, made) = table.create(a, specs[0usize..2usize], N)
    if made != ok { os.exit(1) }
    var r = 0usize
    while r < N {
        let (row, appended) = table.append_row(&t)
        if appended != ok || row != r { os.exit(2) }
        if !is_null_row(r) { table.set_i64(&t, C_WHEN, r, micros_for(r, today)) }
        table.set_i32(&t, C_LEVEL, r, i32(r % 10usize))
        r += 1usize
    }
    let (vv, ve) = view.create(a, &t)
    if ve != ok { os.exit(3) }
    var v = vv
    let (before, before_error) = mem.alloc[u32](a, N)
    let (first, first_error) = mem.alloc[u32](a, N)
    let (want, want_error) = mem.alloc[bool](a, N)
    if before_error != ok || first_error != ok || want_error != ok { os.exit(4) }

    // sorted by date descending, so the filter has an order to keep
    var keys: [1]view.Key = zero
    keys[0] = view.column_key(C_WHEN, true, true)
    if view.apply_sort(&v, keys[0usize..1usize], a) != ok { os.exit(5) }
    let total = snapshot(&v, before)
    if total != N { os.exit(6) }

    var rels: [24]view.Rel = zero
    rels[0usize] = view.Rel.Yesterday
    rels[1usize] = view.Rel.Today
    rels[2usize] = view.Rel.Tomorrow
    rels[3usize] = view.Rel.LastNDays
    rels[4usize] = view.Rel.Last7Days
    rels[5usize] = view.Rel.Last14Days
    rels[6usize] = view.Rel.Last30Days
    rels[7usize] = view.Rel.LastWeek
    rels[8usize] = view.Rel.LastTwoWeeks
    rels[9usize] = view.Rel.LastMonth
    rels[10usize] = view.Rel.LastYear
    rels[11usize] = view.Rel.InPast
    rels[12usize] = view.Rel.ThisWeek
    rels[13usize] = view.Rel.ThisMonth
    rels[14usize] = view.Rel.ThisYear
    rels[15usize] = view.Rel.NextNDays
    rels[16usize] = view.Rel.Next7Days
    rels[17usize] = view.Rel.Next14Days
    rels[18usize] = view.Rel.Next30Days
    rels[19usize] = view.Rel.NextWeek
    rels[20usize] = view.Rel.NextTwoWeeks
    rels[21usize] = view.Rel.NextMonth
    rels[22usize] = view.Rel.NextYear
    rels[23usize] = view.Rel.InFuture
    var nodes: [1]view.Node = zero
    var week_start = 0i64
    var round = 0i32
    while round < 2i32 {
        view.set_today(&v, today, week_start)
        var k = 0i64
        while k < 24i64 {
            let rel = rels[usize(k)]
            nodes[0usize] = view.relative_node(C_WHEN, rel, 10i64)
            view.clear_filter(&v)
            if view.apply_filter(&v, nodes[0usize..1usize], false, a) != ok { os.exit(10) }
            var any = 0usize
            r = 0usize
            while r < N {
                want[r] = !is_null_row(r) && ref_rel(rel, 10i64, day_of_row(&t, r), today, week_start)
                if want[r] { any += 1usize }
                r += 1usize
            }
            let got = verify(&v, before[0usize..N], want, 20i32 + 2i32 * i32(k) + 100i32 * round)
            if got != any { os.exit(11) }
            if rel == view.Rel.Today && got == 0usize { os.exit(12) }
            if rel == view.Rel.ThisYear && got == 0usize { os.exit(13) }
            k += 1i64
        }
        week_start = 1i64
        round += 1i32
    }

    // a relative operator on a non-date column is refused and leaves the filter alone
    nodes[0usize] = view.relative_node(C_LEVEL, view.Rel.Today, 0i64)
    if view.apply_filter(&v, nodes[0usize..1usize], false, a) == ok { os.exit(200) }

    // a custom predicate, alone and under an And with a relative leaf
    view.set_today(&v, today, 1i64)
    nodes[0usize] = view.custom_node(every_seventh, nil)
    view.clear_filter(&v)
    if view.apply_filter(&v, nodes[0usize..1usize], false, a) != ok { os.exit(205) }
    r = 0usize
    while r < N {
        want[r] = r % 7usize == 0usize
        r += 1usize
    }
    let sevens = verify(&v, before[0usize..N], want, 206)
    if sevens == 0usize { os.exit(208) }
    var tree: [3]view.Node = zero
    tree[0usize] = view.group_node(view.NodeKind.And, 1usize, 2usize)
    tree[1usize] = view.relative_node(C_WHEN, view.Rel.ThisMonth, 0i64)
    tree[2usize] = view.custom_node(every_seventh, nil)
    view.clear_filter(&v)
    if view.apply_filter(&v, tree[0usize..3usize], false, a) != ok { os.exit(210) }
    r = 0usize
    while r < N {
        want[r] = r % 7usize == 0usize && !is_null_row(r) && ref_rel(view.Rel.ThisMonth, 0i64, day_of_row(&t, r), today, 1i64)
        r += 1usize
    }
    if verify(&v, before[0usize..N], want, 211) == 0usize { os.exit(213) }

    // parallel evaluation answers exactly what one thread does
    tree[0usize] = view.group_node(view.NodeKind.Or, 1usize, 2usize)
    tree[1usize] = view.relative_node(C_WHEN, view.Rel.Last30Days, 0i64)
    tree[2usize] = view.leaf_node(C_LEVEL, view.Op.Ge, view.int_operand(8i64))
    view.set_workers(&v, 1usize)
    view.clear_filter(&v)
    if view.apply_filter(&v, tree[0usize..3usize], false, a) != ok { os.exit(215) }
    let one = snapshot(&v, first)
    if one == 0usize || one == N { os.exit(216) }
    var workers = 2usize
    while workers <= 7usize {
        view.set_workers(&v, workers)
        view.clear_filter(&v)
        if view.apply_filter(&v, tree[0usize..3usize], false, a) != ok { os.exit(217) }
        let (again, again_error) = mem.alloc[u32](a, N)
        if again_error != ok { os.exit(218) }
        let got = snapshot(&v, again)
        if got != one || !same_rows(first[0usize..one], again[0usize..got]) { os.exit(219) }
        workers += 1usize
    }
    // refining under parallel workers still evaluates only the rows the old filter passed
    view.set_workers(&v, 4usize)
    tree[2usize] = view.leaf_node(C_LEVEL, view.Op.Eq, view.int_operand(0i64))
    tree[1usize] = view.relative_node(C_WHEN, view.Rel.Last14Days, 0i64)
    if view.apply_filter(&v, tree[0usize..3usize], true, a) != ok { os.exit(225) }
    r = 0usize
    while r < N {
        let day = day_of_row(&t, r)
        let old_passes = (!is_null_row(r) && ref_rel(view.Rel.Last30Days, 0i64, day, today, 1i64)) || r % 10usize >= 8usize
        let new_passes = (!is_null_row(r) && ref_rel(view.Rel.Last14Days, 0i64, day, today, 1i64)) || r % 10usize == 0usize
        want[r] = old_passes && new_passes
        r += 1usize
    }
    if verify(&v, before[0usize..N], want, 226) == 0usize { os.exit(228) }

    // a custom leaf runs on the calling thread: one call per row, whatever the worker count
    var counter = Count { calls: 0usize }
    nodes[0usize] = view.custom_node(counting, mem.cast[*void](&counter))
    view.set_workers(&v, 4usize)
    view.clear_filter(&v)
    if view.apply_filter(&v, nodes[0usize..1usize], false, a) != ok { os.exit(230) }
    if counter.calls != N { os.exit(231) }
    os.exit(0)
    ret ok
}
