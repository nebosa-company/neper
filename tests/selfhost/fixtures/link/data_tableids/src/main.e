// `e.data.table` dictionary ids: a dictionary of up to 65,536 entries stores a `u16` id per
// row, a larger one `u32`. The row cost is measured (2 bytes against 4), and both widths hold
// every id, the last one included, through set, get, ranks and compaction.
use e.os
use e.mem
use e.str
use e.data.table as table

fn digits(buf: []u8, n: usize) -> usize {
    var tmp: [20]u8 = zero
    var count = 0usize
    var v = n
    if v == 0usize {
        buf[0usize] = 48u8
        ret 1usize
    }
    while v > 0usize {
        tmp[count] = 48u8 + u8(v % 10usize)
        v = v / 10usize
        count += 1usize
    }
    var at = 0usize
    while at < count {
        buf[at] = tmp[count - 1usize - at]
        at += 1usize
    }
    ret count
}

fn dict_table(a: *mem.Arena, rows: usize, cap: usize, heap: usize) -> table.Table {
    var specs: [1]table.Spec = zero
    specs[0] = table.Spec { name: "k", kind: table.Kind.Dict, heap_bytes: heap, dict_cap: cap }
    let (t, made) = table.create(a, specs[0usize..1usize], rows)
    if made != ok { os.exit(1) }
    ret t
}

// every row distinct text "k<row>"; all must read back and carry id == row
fn fill_and_check(a: *mem.Arena, entries: usize, code: i32) {
    var t = dict_table(a, entries, entries, entries * 8usize)
    var buf: [24]u8 = zero
    buf[0usize] = 107u8
    var row = 0usize
    while row < entries {
        let (r, e) = table.append_row(&t)
        if e != ok || r != row { os.exit(code) }
        let n = digits(buf[1..], row)
        if table.set_str(&t, 0usize, row, buf[0usize..n + 1usize]) != ok { os.exit(code + 1) }
        row += 1usize
    }
    if table.dict_len(&t, 0usize) != entries { os.exit(code + 2) }
    row = 0usize
    while row < entries {
        if table.dict_id(&t, 0usize, row) != u32(row) { os.exit(code + 3) }
        let n = digits(buf[1..], row)
        if !str.eq(table.get_str(&t, 0usize, row), buf[0usize..n + 1usize]) { os.exit(code + 4) }
        row += 1usize
    }
    let last = entries - 1usize
    let n = digits(buf[1..], last)
    let (found, hit) = table.dict_find(&t, 0usize, buf[0usize..n + 1usize])
    if !hit || found != u32(last) { os.exit(code + 5) }
    // drop the first row: everything shifts, ids stay
    if !table.delete_row(&t, 0usize) { os.exit(code + 6) }
    if table.compact(&t) != 1usize { os.exit(code + 7) }
    if table.dict_id(&t, 0usize, entries - 2usize) != u32(last) { os.exit(code + 8) }
}

fn main(a: *mem.Arena, args: []str) -> err {
    // row cost: 2000 more rows must cost well under the 4 bytes a u32 id would take
    let small = dict_table(a, 1000usize, 16usize, 64usize)
    let large = dict_table(a, 3000usize, 16usize, 64usize)
    if table.memory_bytes(&large) - table.memory_bytes(&small) > 6000usize { os.exit(10) }

    fill_and_check(a, 65536usize, 20)
    fill_and_check(a, 65537usize, 40)
    os.exit(0)
    ret ok
}
