// `e.data.tableview` filter over the real MTG card pool: every card's name and type line read from
// the MTG Studio v3 database (read-only, immutable), `*creature*` applied folded and with
// match_case, and each count compared with SQLite's own answer on the same rows (LIKE is ASCII
// case-insensitive, instr is exact). Skips with exit 0 when the database is not on this machine.
use e.os
use e.mem
use e.db
use e.data.table as table
use e.data.tableview as view
use x.sqlite.sqlite

const C_NAME: usize = 0usize
const C_TYPE: usize = 1usize

fn text_of(v: db.Value) -> (str, bool) {
    switch v {
    case .Text as s:
        ret (s, true)
    default:
        ret ("", false)
    }
}

fn scalar(c: *db.Connection, sql: str) -> i64 {
    let (rows0, query_error) = db.query(c, sql, zero)
    if query_error != ok { os.exit(20) }
    var rows = rows0
    var row: [1]db.Value = zero
    let (more, next_error) = db.reader_next_err(&rows, row[0..])
    let close_error = db.close_rows(&rows)
    if next_error != ok || !more { os.exit(21) }
    switch row[0usize] {
    case .I64 as n:
        ret n
    default:
        os.exit(22)
    }
    ret 0i64
}

fn count_with(v: *view.View, a: *mem.Arena, exact: bool) -> usize {
    var nodes: [1]view.Node = zero
    nodes[0usize] = view.leaf_node(C_TYPE, view.Op.Like, view.text_operand("*creature*"))
    if exact { nodes[0usize] = view.match_case(nodes[0usize]) }
    view.clear_filter(v)
    if view.apply_filter(v, nodes[0..], false, a) != ok { os.exit(40) }
    ret view.len(v)
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (conn0, open_error) = sqlite.open(a, "file:D:/repos/mtg.studio.src/version-3/bin/mtgstudio.db3?mode=ro&immutable=1")
    if open_error != ok { os.exit(0) }
    var c = conn0
    let total = usize(scalar(&c, "SELECT count(*) FROM Cards c LEFT JOIN CardTypes t ON t.CardTypeId = c.CardTypeId"))
    if total == 0usize { os.exit(1) }
    var spec: [2]table.Spec = zero
    spec[C_NAME] = table.Spec { name: "name", kind: table.Kind.Str, heap_bytes: 8000000usize, dict_cap: 0usize }
    spec[C_TYPE] = table.Spec { name: "type", kind: table.Kind.Dict, heap_bytes: 2000000usize, dict_cap: 16384usize }
    let (made, made_error) = table.create(a, spec[0..], total)
    if made_error != ok { os.exit(2) }
    var t = made
    table.begin_load(&t)
    let (rows0, query_error) = db.query(&c, "SELECT c.Name, t.Name FROM Cards c LEFT JOIN CardTypes t ON t.CardTypeId = c.CardTypeId", zero)
    if query_error != ok { os.exit(3) }
    var rows = rows0
    var cell: [2]db.Value = zero
    var row = 0usize
    while row < total {
        let (more, next_error) = db.reader_next_err(&rows, cell[0..])
        if next_error != ok { os.exit(4) }
        if !more { os.exit(5) }
        let (got, append_error) = table.append_row(&t)
        if append_error != ok || got != row { os.exit(6) }
        let (name, has_name) = text_of(cell[0usize])
        if has_name && table.set_str(&t, C_NAME, row, name) != ok { os.exit(7) }
        let (kind, has_kind) = text_of(cell[1usize])
        if has_kind && table.set_str(&t, C_TYPE, row, kind) != ok { os.exit(8) }
        row += 1usize
    }
    let close_error = db.close_rows(&rows)
    table.end_load(&t)
    let (v0, view_error) = view.create(a, &t)
    if view_error != ok { os.exit(9) }
    var v = v0
    let folded = count_with(&v, a, false)
    if i64(folded) != scalar(&c, "SELECT count(*) FROM Cards c LEFT JOIN CardTypes t ON t.CardTypeId = c.CardTypeId WHERE t.Name LIKE '%creature%'") { os.exit(10) }
    let exact = count_with(&v, a, true)
    if i64(exact) != scalar(&c, "SELECT count(*) FROM Cards c LEFT JOIN CardTypes t ON t.CardTypeId = c.CardTypeId WHERE instr(t.Name, 'creature') > 0") { os.exit(11) }
    if folded <= exact { os.exit(12) }
    os.exit(0)
    ret ok
}
