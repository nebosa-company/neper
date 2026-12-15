// Instruction-count harness for the view sort (run under cachegrind by scripts/cg-tableview.sh,
// not by the suite): 150,000 rows, then three sorts. With the argument `load` it stops after
// loading, so the sort cost is the difference of the two counts.
use e.os
use e.mem
use e.data.table as table
use e.data.tableview as view

const ROWS: usize = 150000usize

fn main(a: *mem.Arena, args: []str) -> err {
    var specs: [3]table.Spec = zero
    specs[0] = table.Spec { name: "cmc", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    specs[1] = table.Spec { name: "id", kind: table.Kind.I64, heap_bytes: 0usize, dict_cap: 0usize }
    specs[2] = table.Spec { name: "rarity", kind: table.Kind.Dict, heap_bytes: 64usize, dict_cap: 8usize }
    var (t, made) = table.create(a, specs[0usize..3usize], ROWS)
    if made != ok { os.exit(1) }
    var names: [4]str = zero
    names[0] = "Common"
    names[1] = "Uncommon"
    names[2] = "Rare"
    names[3] = "Mythic"
    var state = 1442695040888963407u64
    var row = 0usize
    while row < ROWS {
        let (r, appended) = table.append_row(&t)
        if appended != ok || r != row { os.exit(2) }
        state = state *% 6364136223846793005u64 +% 1442695040888963407u64
        table.set_i32(&t, 0usize, row, i32((state >> 40u64) % 20u64))
        table.set_i64(&t, 1usize, row, i64((state >> 20u64) % 1000003u64))
        if table.set_str(&t, 2usize, row, names[usize((state >> 33u64) % 4u64)]) != ok { os.exit(3) }
        row += 1usize
    }
    if args.len == 2usize { os.exit(0) }
    let (vv, ve) = view.create(a, &t)
    if ve != ok { os.exit(4) }
    var v = vv
    var keys: [2]view.Key = zero
    keys[0] = view.column_key(0usize, false, true)
    if view.apply_sort(&v, keys[0usize..1usize], a) != ok { os.exit(5) }
    if args.len == 3usize { os.exit(0) }
    keys[0] = view.column_key(1usize, true, true)
    if view.apply_sort(&v, keys[0usize..1usize], a) != ok { os.exit(6) }
    if args.len == 4usize { os.exit(0) }
    keys[0] = view.column_key(2usize, false, true)
    keys[1] = view.column_key(0usize, true, true)
    if view.apply_sort(&v, keys[0usize..2usize], a) != ok { os.exit(7) }
    os.exit(0)
    ret ok
}
