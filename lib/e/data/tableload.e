// Feeds an `e.db` row reader into an `e.data.table`: the bulk loader of the grid. Columns
// pair by position; a value is converted to its column's kind where that is lossless:
//   Null -> null cell; Bool -> Bool; I64 -> I32 (range checked), I64, F64 or Bool (non-zero);
//   U64 -> I64 (range checked); F64 -> F64; Text -> Str or Dict; Time -> I64 (nanoseconds).
// Anything else is `BadKind`.
use e.db
use e.data.table as table

fn put(t: *table.Table, col: usize, row: usize, v: db.Value) -> err {
    let kind = table.column_kind(t, col)
    switch v {
    case .Null:
        table.set_null(t, col, row)
    case .Bool as b:
        if kind != table.Kind.Bool { ret table.BadKind }
        table.set_bool(t, col, row, b)
    case .I64 as i:
        if kind == table.Kind.I64 {
            table.set_i64(t, col, row, i)
        } else if kind == table.Kind.I32 {
            if i < -2147483648i64 || i > 2147483647i64 { ret table.Full }
            table.set_i32(t, col, row, i32(i))
        } else if kind == table.Kind.F64 {
            table.set_f64(t, col, row, f64(i))
        } else if kind == table.Kind.Bool {
            table.set_bool(t, col, row, i != 0i64)
        } else { ret table.BadKind }
    case .U64 as u:
        if kind != table.Kind.I64 { ret table.BadKind }
        if u > 9223372036854775807u64 { ret table.Full }
        table.set_i64(t, col, row, i64(u))
    case .F64 as f:
        if kind != table.Kind.F64 { ret table.BadKind }
        table.set_f64(t, col, row, f)
    case .Text as s:
        if kind != table.Kind.Str && kind != table.Kind.Dict { ret table.BadKind }
        ret table.set_str(t, col, row, s)
    case .Time as stamp:
        if kind != table.Kind.I64 { ret table.BadKind }
        table.set_i64(t, col, row, stamp.nanos)
    default:
        ret table.BadKind
    }
    ret ok
}

// Replaces the table's rows with the reader's. `scratch` is one `db.Value` per column
// (at least). Returns the rows loaded; on an error the row being read is dropped, the rows
// before it stay, and the error is returned (`Full` when capacity or a heap or a range ends it).
fn load(t: *table.Table, rows: *db.Rows, scratch: []db.Value) -> (usize, err) {
    let width = table.column_count(t)
    if db.columns(rows).len != width || scratch.len < width { ret (0usize, table.BadKind) }
    table.begin_load(t)
    var count = 0usize
    var failure: err = ok
    while true {
        let (more, next_error) = db.reader_next_borrowed(rows, scratch[0usize..width])
        if next_error != ok { failure = next_error }
        if next_error != ok || !more { break }
        let (row, append_error) = table.append_row(t)
        if append_error != ok { failure = append_error }
        if append_error != ok { break }
        var col = 0usize
        while col < width && failure == ok {
            failure = put(t, col, row, scratch[col])
            col += 1usize
        }
        if failure != ok {
            let dropped = table.delete_row(t, row)
            let removed = table.compact(t)
            break
        }
        count += 1usize
    }
    table.end_load(t)
    ret (count, failure)
}
