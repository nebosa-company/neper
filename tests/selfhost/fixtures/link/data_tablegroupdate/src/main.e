// `e.data.tablegroup`: grouping by a part of a Date column (day, month, year, month of
// year, day of week), the summaries filled by several threads, and the summaries of the
// groups holding an edited row recomputed on their own. The reference counts rows per part
// value in plain arrays through civil dates; every check has its own exit code.
use e.os
use e.mem
use e.time
use e.data.table as table
use e.data.tableview as view
use e.data.tablegroup as grp

const N: usize = 30000usize
const DAY: i64 = 86400000000i64
const TODAY: i64 = 20802i64
const SPAN: usize = 1500usize
const C_WHEN: usize = 0usize
const C_AMT: usize = 1usize
const C_CAT: usize = 2usize
const DOMAIN: usize = 4096usize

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

fn is_null_when(r: usize) -> bool { ret r % 31usize == 7usize }

fn micros_for(r: usize) -> i64 {
    ret (TODAY - i64(SPAN / 2usize) + i64(mix(u64(r)) % u64(SPAN))) * DAY + i64(mix(u64(r) + 5u64) % u64(DAY))
}

fn amount_of(r: usize) -> f64 { ret f64(r % 17usize) }

// the part value of a day number, by a route different from the library's
fn ref_part(part: grp.DatePart, d: i64) -> i64 {
    let (year, month, day) = time.civil_from_days(d)
    if part == grp.DatePart.Day { ret d }
    if part == grp.DatePart.Month { ret year * 12i64 + month - 1i64 }
    if part == grp.DatePart.Year { ret year }
    if part == grp.DatePart.MonthOfYear { ret month }
    ret ((d - TODAY) % 7i64 + 7i64 + 2i64) % 7i64
}

fn part_of_row(t: *const table.Table, part: grp.DatePart, row: usize) -> i64 {
    ret ref_part(part, floor_div(table.get_i64(t, C_WHEN, row), DAY))
}

fn level_for(part: grp.DatePart, descending: bool) -> grp.GroupLevel {
    ret grp.GroupLevel { column: C_WHEN, descending: descending, fold: true }
}

fn check_part(t: *table.Table, g: *grp.Grouping, a: *mem.Arena, part: grp.DatePart, descending: bool, code: i32) {
    var levels: [1]grp.GroupLevel = zero
    var parts: [1]grp.DatePart = zero
    var none: [1]view.Key = zero
    levels[0usize] = level_for(part, descending)
    parts[0usize] = part
    if grp.date_group_by(g, levels[0usize..1usize], parts[0usize..1usize], none[0usize..0usize], a) != ok { os.exit(code) }
    var specs: [1]grp.SummarySpec = zero
    specs[0usize] = grp.SummarySpec { column: C_AMT }
    if grp.apply_summaries(g, specs[0usize..1usize], a) != ok { os.exit(code + 1) }
    // reference: counts and sums per part value, nulls apart
    var least = 9223372036854775807i64
    var r = 0usize
    while r < N {
        if !table.is_null(t, C_WHEN, r) {
            let p = part_of_row(t, part, r)
            if p < least { least = p }
        }
        r += 1usize
    }
    let (counts, counts_error) = mem.alloc[usize](a, DOMAIN)
    let (sums, sums_error) = mem.alloc[f64](a, DOMAIN)
    if counts_error != ok || sums_error != ok { os.exit(code + 2) }
    var i = 0usize
    while i < DOMAIN {
        counts[i] = 0usize
        sums[i] = 0.0f64
        i += 1usize
    }
    var null_count = 0usize
    var null_sum = 0.0f64
    var distinct = 0usize
    r = 0usize
    while r < N {
        if table.is_null(t, C_WHEN, r) {
            null_count += 1usize
            null_sum += amount_of(r)
        } else {
            let slot = usize(part_of_row(t, part, r) - least)
            if slot >= DOMAIN { os.exit(code + 2) }
            if counts[slot] == 0usize { distinct += 1usize }
            counts[slot] += 1usize
            sums[slot] += amount_of(r)
        }
        r += 1usize
    }
    if grp.group_len(g) != distinct + 1usize { os.exit(code + 3) }
    // groups in order: nulls first ascending, last descending
    var gi = 0usize
    var slot = 0usize
    if descending { slot = DOMAIN - 1usize }
    var seen_null = false
    while gi < grp.group_len(g) {
        let key_row = grp.group_key_row(g, gi)
        let s = grp.group_summary(g, gi, 0usize)
        if table.is_null(t, C_WHEN, key_row) {
            if seen_null || s.rows != null_count || s.sum != null_sum { os.exit(code + 4) }
            if descending && gi + 1usize != grp.group_len(g) { os.exit(code + 5) }
            if !descending && gi != 0usize { os.exit(code + 5) }
            seen_null = true
        } else {
            while counts[slot] == 0usize {
                if descending { slot -= 1usize } else { slot += 1usize }
            }
            if part_of_row(t, part, key_row) - least != i64(slot) || grp.group_part_value(g, gi) != part_of_row(t, part, key_row) { os.exit(code + 6) }
            if grp.group_count(g, gi) != counts[slot] || s.rows != counts[slot] || s.sum != sums[slot] { os.exit(code + 7) }
            if descending { if slot > 0usize { slot -= 1usize } } else { slot += 1usize }
        }
        gi += 1usize
    }
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [3]table.Spec = zero
    spec[0usize] = table.Spec { name: "when", kind: table.Kind.Date, heap_bytes: 0usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "amount", kind: table.Kind.F64, heap_bytes: 0usize, dict_cap: 0usize }
    spec[2usize] = table.Spec { name: "cat", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    var (t, made) = table.create(a, spec[0usize..3usize], N)
    if made != ok { os.exit(1) }
    var r = 0usize
    while r < N {
        let (row, appended) = table.append_row(&t)
        if appended != ok || row != r { os.exit(2) }
        if !is_null_when(r) { table.set_i64(&t, C_WHEN, r, micros_for(r)) }
        table.set_f64(&t, C_AMT, r, amount_of(r))
        table.set_i32(&t, C_CAT, r, i32(r % 5usize))
        r += 1usize
    }
    let (vv, ve) = view.create(a, &t)
    if ve != ok { os.exit(3) }
    var v = vv
    let (gg, ge) = grp.create(a, &v, 4000usize)
    if ge != ok { os.exit(4) }
    var g = gg

    // every part, both directions
    let parts_all = 5i32
    var p = 0i32
    while p < parts_all {
        var part = grp.DatePart.Day
        if p == 1i32 { part = grp.DatePart.Month }
        if p == 2i32 { part = grp.DatePart.Year }
        if p == 3i32 { part = grp.DatePart.MonthOfYear }
        if p == 4i32 { part = grp.DatePart.DayOfWeek }
        check_part(&t, &g, a, part, false, 10 + 16 * p)
        check_part(&t, &g, a, part, true, 18 + 16 * p)
        p += 1i32
    }

    // a part of a column that is not a Date is refused and leaves the grouping alone
    var bad: [1]grp.GroupLevel = zero
    var bad_parts: [1]grp.DatePart = zero
    var none: [1]view.Key = zero
    bad[0usize] = grp.GroupLevel { column: C_CAT, descending: false, fold: true }
    bad_parts[0usize] = grp.DatePart.Year
    if grp.date_group_by(&g, bad[0usize..1usize], bad_parts[0usize..1usize], none[0usize..0usize], a) == ok { os.exit(100) }

    // two levels: year, then month of year
    var two: [2]grp.GroupLevel = zero
    var two_parts: [2]grp.DatePart = zero
    two[0usize] = level_for(grp.DatePart.Year, false)
    two[1usize] = level_for(grp.DatePart.MonthOfYear, false)
    two_parts[0usize] = grp.DatePart.Year
    two_parts[1usize] = grp.DatePart.MonthOfYear
    if grp.date_group_by(&g, two[0usize..2usize], two_parts[0usize..2usize], none[0usize..0usize], a) != ok { os.exit(101) }
    var pairs: [64][13]bool = zero
    var years: [64]bool = zero
    var pair_total = 0usize
    var year_total = 0usize
    var year_nulls = false
    r = 0usize
    while r < N {
        if table.is_null(&t, C_WHEN, r) {
            year_nulls = true
        } else {
            let day = floor_div(table.get_i64(&t, C_WHEN, r), DAY)
            let year = usize(ref_part(grp.DatePart.Year, day) - 2020i64)
            let moy = usize(ref_part(grp.DatePart.MonthOfYear, day))
            if !years[year] {
                years[year] = true
                year_total += 1usize
            }
            if !pairs[year][moy] {
                pairs[year][moy] = true
                pair_total += 1usize
            }
        }
        r += 1usize
    }
    var want_groups = year_total + pair_total
    if year_nulls { want_groups += 2usize }
    if grp.group_len(&g) != want_groups { os.exit(102) }
    var level_zero = 0usize
    var gi = 0usize
    while gi < grp.group_len(&g) {
        if grp.group_level(&g, gi) == 0usize { level_zero += 1usize }
        gi += 1usize
    }
    var want_top = year_total
    if year_nulls { want_top += 1usize }
    if level_zero != want_top { os.exit(103) }

    // summaries by several threads equal the sequential ones
    var day_level: [1]grp.GroupLevel = zero
    var day_part: [1]grp.DatePart = zero
    day_level[0usize] = level_for(grp.DatePart.Day, false)
    day_part[0usize] = grp.DatePart.Day
    if grp.date_group_by(&g, day_level[0usize..1usize], day_part[0usize..1usize], none[0usize..0usize], a) != ok { os.exit(110) }
    var sum_specs: [2]grp.SummarySpec = zero
    sum_specs[0usize] = grp.SummarySpec { column: C_AMT }
    sum_specs[1usize] = grp.SummarySpec { column: C_CAT }
    view.set_workers(&v, 1usize)
    if grp.apply_summaries(&g, sum_specs[0usize..2usize], a) != ok { os.exit(111) }
    let groups = grp.group_len(&g)
    if groups < 1000usize { os.exit(112) }
    let (seq, seq_error) = mem.alloc[grp.Summary](a, (groups + 1usize) * 2usize)
    if seq_error != ok { os.exit(113) }
    snapshot(&g, seq)
    var workers = 2usize
    while workers <= 7usize {
        view.set_workers(&v, workers)
        if grp.apply_summaries(&g, sum_specs[0usize..2usize], a) != ok { os.exit(114) }
        if !same_sums(&g, seq) { os.exit(115) }
        workers += 1usize
    }

    // an edited amount: only the groups holding the row are recomputed, with the same result
    view.set_workers(&v, 1usize)
    if grp.apply_summaries(&g, sum_specs[0usize..2usize], a) != ok { os.exit(120) }
    var edits = 0usize
    while edits < 300usize {
        let row = (edits * 97usize) % N
        table.set_f64(&t, C_AMT, row, f64(1000usize + edits))
        if !grp.row_value_changed(&g, row) { os.exit(121) }
        edits += 1usize
    }
    if grp.row_value_changed(&g, N + 5usize) { os.exit(122) }
    let (inc, inc_error) = mem.alloc[grp.Summary](a, (groups + 1usize) * 2usize)
    if inc_error != ok { os.exit(123) }
    snapshot(&g, inc)
    if grp.apply_summaries(&g, sum_specs[0usize..2usize], a) != ok { os.exit(124) }
    if !same_sums(&g, inc) { os.exit(125) }
    os.exit(0)
    ret ok
}

fn snapshot(g: *const grp.Grouping, out: []grp.Summary) {
    let groups = grp.group_len(g)
    var gi = 0usize
    while gi < groups {
        out[gi * 2usize] = grp.group_summary(g, gi, 0usize)
        out[gi * 2usize + 1usize] = grp.group_summary(g, gi, 1usize)
        gi += 1usize
    }
    out[groups * 2usize] = grp.footer_summary(g, 0usize)
    out[groups * 2usize + 1usize] = grp.footer_summary(g, 1usize)
}

fn equal_summary(x: grp.Summary, y: grp.Summary) -> bool {
    ret x.rows == y.rows && x.values == y.values && x.sum == y.sum && x.min == y.min && x.max == y.max
}

fn same_sums(g: *const grp.Grouping, want: []const grp.Summary) -> bool {
    let groups = grp.group_len(g)
    var gi = 0usize
    while gi < groups {
        if !equal_summary(grp.group_summary(g, gi, 0usize), want[gi * 2usize]) { ret false }
        if !equal_summary(grp.group_summary(g, gi, 1usize), want[gi * 2usize + 1usize]) { ret false }
        gi += 1usize
    }
    ret equal_summary(grp.footer_summary(g, 0usize), want[groups * 2usize]) && equal_summary(grp.footer_summary(g, 1usize), want[groups * 2usize + 1usize])
}
