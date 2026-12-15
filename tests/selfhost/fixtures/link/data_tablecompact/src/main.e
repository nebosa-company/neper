// `e.data.table` row compaction and the boxed `Value` accessor (G001). Ten rows over six
// column kinds, three tombstoned, compacted: survivors keep their order and every cell, null
// and string; a Value round-trips every kind and a mismatched kind is refused.
use e.os
use e.mem
use e.data.table as table

fn same(a: str, b: str) -> bool {
    if a.len != b.len { ret false }
    var i = 0usize
    while i < a.len {
        if a[i] != b[i] { ret false }
        i += 1usize
    }
    ret true
}

fn main() {
    var storage: [65536]u8 = zero
    var arena = mem.arena_from(storage[..])
    var specs: [6]table.Spec = zero
    specs[0] = table.Spec { name: "a", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    specs[1] = table.Spec { name: "b", kind: table.Kind.I64, heap_bytes: 0usize, dict_cap: 0usize }
    specs[2] = table.Spec { name: "c", kind: table.Kind.F64, heap_bytes: 0usize, dict_cap: 0usize }
    specs[3] = table.Spec { name: "d", kind: table.Kind.Bool, heap_bytes: 0usize, dict_cap: 0usize }
    specs[4] = table.Spec { name: "e", kind: table.Kind.Str, heap_bytes: 4096usize, dict_cap: 0usize }
    specs[5] = table.Spec { name: "f", kind: table.Kind.Dict, heap_bytes: 4096usize, dict_cap: 16usize }
    var (t, made) = table.create(&arena, specs[0usize..6usize], 10usize)
    if made != ok { os.exit(1) }

    var WORDS: [3]str = zero
    WORDS[0] = "red"
    WORDS[1] = "green"
    WORDS[2] = "blue"
    var row = 0usize
    while row < 10usize {
        let (r, e) = table.append_row(&t)
        if e != ok || r != row { os.exit(2) }
        if row != 3usize { table.set_i32(&t, 0usize, row, i32(row) * 10i32) }
        table.set_i64(&t, 1usize, row, i64(row) * 1000i64)
        table.set_f64(&t, 2usize, row, f64(row) + 0.5)
        table.set_bool(&t, 3usize, row, row % 2usize == 0usize)
        if table.set_str(&t, 4usize, row, WORDS[row % 3usize]) != ok { os.exit(3) }
        if table.set_str(&t, 5usize, row, WORDS[row % 3usize]) != ok { os.exit(4) }
        row += 1usize
    }
    table.set_null(&t, 4usize, 6usize)

    // boxed accessor
    let v0 = table.get_value(&t, 0usize, 2usize)
    if v0.null || v0.kind != table.Kind.I32 || v0.i != 20i64 { os.exit(10) }
    if !table.get_value(&t, 0usize, 3usize).null { os.exit(11) }
    if table.get_value(&t, 1usize, 2usize).i != 2000i64 { os.exit(12) }
    if table.get_value(&t, 2usize, 2usize).f != 2.5 { os.exit(13) }
    if !table.get_value(&t, 3usize, 2usize).b { os.exit(14) }
    if !same(table.get_value(&t, 4usize, 1usize).s, "green") { os.exit(15) }
    if !same(table.get_value(&t, 5usize, 2usize).s, "blue") { os.exit(16) }
    if table.set_value(&t, 0usize, 2usize, table.Value { kind: table.Kind.I32, null: false, i: 77i64, f: 0.0, b: false, s: "" }) != ok { os.exit(17) }
    if table.get_i32(&t, 0usize, 2usize) != 77i32 { os.exit(18) }
    if table.set_value(&t, 0usize, 2usize, table.Value { kind: table.Kind.F64, null: false, i: 0i64, f: 1.0, b: false, s: "" }) != table.BadKind { os.exit(19) }
    if table.set_value(&t, 0usize, 2usize, table.Value { kind: table.Kind.I32, null: true, i: 0i64, f: 0.0, b: false, s: "" }) != ok { os.exit(20) }
    if !table.is_null(&t, 0usize, 2usize) { os.exit(21) }
    table.set_i32(&t, 0usize, 2usize, 20i32)

    // compaction
    if !table.delete_row(&t, 1usize) { os.exit(30) }
    if !table.delete_row(&t, 4usize) { os.exit(31) }
    if !table.delete_row(&t, 5usize) { os.exit(32) }
    let before = table.structure_version(&t)
    if table.compact(&t) != 3usize { os.exit(33) }
    if table.structure_version(&t) == before { os.exit(34) }
    if table.row_count(&t) != 7usize || table.live_count(&t) != 7usize { os.exit(35) }
    var keep: [7]usize = zero
    keep[0] = 0usize
    keep[1] = 2usize
    keep[2] = 3usize
    keep[3] = 6usize
    keep[4] = 7usize
    keep[5] = 8usize
    keep[6] = 9usize
    var n = 0usize
    while n < 7usize {
        let old = keep[n]
        if !table.is_live(&t, n) { os.exit(40) }
        if old == 3usize {
            if !table.is_null(&t, 0usize, n) { os.exit(41) }
        } else if table.get_i32(&t, 0usize, n) != i32(old) * 10i32 { os.exit(42) }
        if table.get_i64(&t, 1usize, n) != i64(old) * 1000i64 { os.exit(43) }
        if table.get_f64(&t, 2usize, n) != f64(old) + 0.5 { os.exit(44) }
        if table.get_bool(&t, 3usize, n) != (old % 2usize == 0usize) { os.exit(45) }
        if old == 6usize {
            if !table.is_null(&t, 4usize, n) { os.exit(46) }
        } else if !same(table.get_str(&t, 4usize, n), WORDS[old % 3usize]) { os.exit(47) }
        if !same(table.get_str(&t, 5usize, n), WORDS[old % 3usize]) { os.exit(48) }
        n += 1usize
    }
    if table.is_live(&t, 7usize) { os.exit(49) }
    let (again, e2) = table.append_row(&t)
    if e2 != ok || again != 7usize { os.exit(50) }
    if table.compact(&t) != 0usize { os.exit(51) }
    os.exit(0)

}
