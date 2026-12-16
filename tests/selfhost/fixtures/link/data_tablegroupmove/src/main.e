// `e.data.tablegroup` row_key_changed: after a cell of a group level or sort key changes and the
// view repositions the row, the grouping is repaired around the row instead of rebuilt. Three
// hundred edits (a new set, a new rarity, a new price, a value-only price edit) are applied to
// one grouping this way; every ten, a second grouping over the same table is built from scratch
// and the two are compared: groups (level, first, count, parent, expansion, summaries), the
// footer, and the visible list with the cells of its rows. The second grouping runs its boundary
// pass on four workers, the first on one. Every check has its own exit code.
use e.os
use e.mem
use e.data.table as table
use e.data.tableview as view
use e.data.tablegroup as grp

const N: usize = 20000usize
const C_SET: usize = 0usize
const C_PRICE: usize = 1usize
const C_RAR: usize = 2usize

fn mix(x: u64) -> u64 {
    var v = x *% 6364136223846793005u64 +% 1442695040888963407u64
    v = v ^ (v >> 29u64)
    v = v *% 6364136223846793005u64
    ret v ^ (v >> 32u64)
}

fn same_summary(x: grp.Summary, y: grp.Summary) -> bool {
    ret x.rows == y.rows && x.values == y.values && x.sum == y.sum && x.min == y.min && x.max == y.max
}

fn compare(t: *table.Table, g: *grp.Grouping, h: *grp.Grouping, code: i32) {
    if grp.group_len(g) != grp.group_len(h) { os.exit(code) }
    if grp.row_count(g) != grp.row_count(h) { os.exit(code + 1) }
    var gi = 0usize
    while gi < grp.group_len(g) {
        if grp.group_level(g, gi) != grp.group_level(h, gi) { os.exit(code + 2) }
        if grp.group_first(g, gi) != grp.group_first(h, gi) || grp.group_count(g, gi) != grp.group_count(h, gi) { os.exit(code + 3) }
        let (pg, has_g) = grp.group_parent(g, gi)
        let (ph, has_h) = grp.group_parent(h, gi)
        if has_g != has_h || (has_g && pg != ph) { os.exit(code + 4) }
        if grp.is_expanded(g, gi) != grp.is_expanded(h, gi) { os.exit(code + 5) }
        if !same_summary(grp.group_summary(g, gi, 0usize), grp.group_summary(h, gi, 0usize)) { os.exit(code + 6) }
        let kg = grp.group_key_row(g, gi)
        let kh = grp.group_key_row(h, gi)
        if table.get_i32(t, C_SET, kg) != table.get_i32(t, C_SET, kh) { os.exit(code + 7) }
        if grp.group_level(g, gi) == 1usize && table.get_i32(t, C_RAR, kg) != table.get_i32(t, C_RAR, kh) { os.exit(code + 8) }
        gi += 1usize
    }
    if !same_summary(grp.footer_summary(g, 0usize), grp.footer_summary(h, 0usize)) { os.exit(code + 9) }
    if grp.visible_len(g) != grp.visible_len(h) { os.exit(code + 10) }
    var at = 0usize
    while at < grp.visible_len(g) {
        if grp.visible_is_group(g, at) != grp.visible_is_group(h, at) || grp.visible_is_footer(g, at) != grp.visible_is_footer(h, at) { os.exit(code + 11) }
        if grp.visible_is_group(g, at) {
            if grp.visible_group(g, at) != grp.visible_group(h, at) { os.exit(code + 12) }
        } else {
            let rg = grp.visible_row(g, at)
            let rh = grp.visible_row(h, at)
            if table.get_i32(t, C_SET, rg) != table.get_i32(t, C_SET, rh) || table.get_i32(t, C_RAR, rg) != table.get_i32(t, C_RAR, rh) || table.get_f64(t, C_PRICE, rg) != table.get_f64(t, C_PRICE, rh) { os.exit(code + 13) }
        }
        at += 1usize
    }
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [3]table.Spec = zero
    spec[C_SET] = table.Spec { name: "set", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[C_PRICE] = table.Spec { name: "price", kind: table.Kind.F64, heap_bytes: 0usize, dict_cap: 0usize }
    spec[C_RAR] = table.Spec { name: "rar", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    var (t, made) = table.create(a, spec[0usize..3usize], N)
    if made != ok { os.exit(1) }
    var r = 0usize
    while r < N {
        let (row, appended) = table.append_row(&t)
        if appended != ok || row != r { os.exit(2) }
        table.set_i32(&t, C_SET, r, i32(mix(u64(r)) % 40u64))
        table.set_f64(&t, C_PRICE, r, f64(mix(u64(r) + 1u64) % 997u64))
        table.set_i32(&t, C_RAR, r, i32(mix(u64(r) + 3u64) % 4u64))
        r += 1usize
    }
    let (vv, ve) = view.create(a, &t)
    if ve != ok { os.exit(3) }
    var v = vv
    let (ww, we) = view.create(a, &t)
    if we != ok { os.exit(4) }
    var w = ww
    view.set_workers(&w, 4usize)
    let (gg, ge) = grp.create(a, &v, 4000usize)
    if ge != ok { os.exit(5) }
    var g = gg
    let (hh, he) = grp.create(a, &w, 4000usize)
    if he != ok { os.exit(6) }
    var h = hh
    var levels: [2]grp.GroupLevel = zero
    levels[0usize] = grp.GroupLevel { column: C_SET, descending: false, fold: true }
    levels[1usize] = grp.GroupLevel { column: C_RAR, descending: true, fold: true }
    var keys: [1]view.Key = zero
    keys[0usize] = view.column_key(C_PRICE, false, true)
    var rk: [3]view.Key = zero
    rk[0usize] = view.column_key(C_SET, false, true)
    rk[1usize] = view.column_key(C_RAR, true, true)
    rk[2usize] = view.column_key(C_PRICE, false, true)
    var sums: [1]grp.SummarySpec = zero
    sums[0usize] = grp.SummarySpec { column: C_PRICE }
    if grp.group_by(&g, levels[0usize..2usize], keys[0usize..1usize], a) != ok { os.exit(7) }
    if grp.group_by(&h, levels[0usize..2usize], keys[0usize..1usize], a) != ok { os.exit(8) }
    if grp.apply_summaries(&g, sums[0usize..1usize], a) != ok { os.exit(9) }
    if grp.apply_summaries(&h, sums[0usize..1usize], a) != ok { os.exit(10) }
    grp.set_all_expanded(&g, false)
    grp.set_all_expanded(&h, false)
    var open_at = 0usize
    while open_at < grp.group_len(&g) {
        if grp.set_expanded(&g, open_at, true) != ok { os.exit(11) }
        if grp.set_expanded(&h, open_at, true) != ok { os.exit(12) }
        open_at += 3usize
    }
    compare(&t, &g, &h, 20)
    var e = 0usize
    while e < 300usize {
        let row = usize(mix(u64(e) + 11u64) % u64(N))
        let kind = e % 6usize
        if kind == 0usize { table.set_i32(&t, C_SET, row, i32(mix(u64(e) + 7u64) % 45u64)) }
        if kind == 1usize { table.set_i32(&t, C_RAR, row, i32(mix(u64(e) + 8u64) % 5u64)) }
        if kind == 2usize { table.set_f64(&t, C_PRICE, row, f64(mix(u64(e) + 9u64) % 1500u64)) }
        if kind == 3usize {
            table.set_i32(&t, C_SET, row, i32(mix(u64(e) + 7u64) % 45u64))
            table.set_i32(&t, C_RAR, row, i32(mix(u64(e) + 8u64) % 5u64))
        }
        if kind == 4usize {
            table.set_i32(&t, C_SET, row, i32(mix(u64(e) + 7u64) % 40u64))
            table.set_i32(&t, C_RAR, row, 0i32)
            table.set_f64(&t, C_PRICE, row, 9999.0f64)
        }
        if kind == 5usize {
            table.set_i32(&t, C_SET, row, i32(mix(u64(e) + 7u64) % 40u64))
            table.set_i32(&t, C_RAR, row, 3i32)
            table.set_f64(&t, C_PRICE, row, -1.0f64)
        }
        if view.reposition(&v, rk[0usize..3usize], row, a) != ok { os.exit(30) }
        if grp.row_key_changed(&g, row, a) != ok { os.exit(31) }
        if (kind == 2usize || kind == 4usize || kind == 5usize) && !grp.row_value_changed(&g, row) { os.exit(32) }
        if e % 10usize == 9usize {
            if grp.group_by(&h, levels[0usize..2usize], keys[0usize..1usize], a) != ok { os.exit(33) }
            if g.specs.len == 0usize && grp.apply_summaries(&g, sums[0usize..1usize], a) != ok { os.exit(34) }
            if h.specs.len == 0usize && grp.apply_summaries(&h, sums[0usize..1usize], a) != ok { os.exit(35) }
            compare(&t, &g, &h, 40)
        }
        e += 1usize
    }
    os.exit(0)
    ret ok
}
