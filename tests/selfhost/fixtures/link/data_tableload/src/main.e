// `e.data.tableload`: an `e.db` row reader fed straight into an `e.data.table`. A fake driver
// serves 5 rows over six columns (every value kind the adapter maps, nulls included); cells
// are read back, a width mismatch, a kind mismatch and an out-of-range I32 are refused, and a
// full table stops the load.
use e.os
use e.mem
use e.str
use e.db
use e.time
use e.data.table as table
use e.data.tableload as tableload

type Src = struct { cols: [6]db.Column, cursor: usize, limit: usize, bad_kind: bool, big: bool }

fn src_of(ctx: *void) -> *Src { ret mem.cast[*Src](ctx) }
fn d_close(ctx: *void) -> err { ret ok }
fn d_prepare(ctx: *void, sql: str) -> (db.Statement, err) { ret (zero, db.Unsupported) }
fn d_execute(ctx: *void, sql: str, params: []const db.Parameter) -> (u64, err) { ret (0u64, db.Unsupported) }
fn d_query(ctx: *void, sql: str, params: []const db.Parameter) -> (db.Rows, err) { ret (zero, db.Unsupported) }
fn d_begin(ctx: *void) -> (db.Transaction, err) { ret (zero, db.Unsupported) }
fn d_statement_close(ctx: *void) -> err { ret ok }
fn d_statement_execute(ctx: *void, params: []const db.Parameter) -> (u64, err) { ret (0u64, db.Unsupported) }
fn d_statement_query(ctx: *void, params: []const db.Parameter) -> (db.Rows, err) { ret (zero, db.Unsupported) }
fn d_rows_columns(ctx: *void) -> []const db.Column { ret src_of(ctx).cols[0..] }
fn d_rows_close(ctx: *void) -> err { ret ok }
fn d_transaction_execute(ctx: *void, sql: str, params: []const db.Parameter) -> (u64, err) { ret (0u64, db.Unsupported) }
fn d_transaction_query(ctx: *void, sql: str, params: []const db.Parameter) -> (db.Rows, err) { ret (zero, db.Unsupported) }
fn d_transaction_commit(ctx: *void) -> err { ret ok }
fn d_transaction_rollback(ctx: *void) -> err { ret ok }

fn d_rows_next(ctx: *void, dst: []db.Value) -> (bool, err) {
    let s = src_of(ctx)
    if s.cursor >= s.limit { ret (false, ok) }
    let r = s.cursor
    s.cursor += 1usize
    dst[0] = db.Value{ I64: i64(r) * 10i64 }
    dst[1] = db.Value{ I64: i64(r) * 1000000000000i64 }
    dst[2] = db.Value{ F64: f64(r) + 0.25 }
    dst[3] = db.Value{ Bool: r % 2usize == 0usize }
    dst[4] = db.Value{ Text: "alpha" }
    dst[5] = db.Value{ Text: "beta" }
    if r == 2usize {
        dst[0] = .Null
        dst[4] = .Null
    }
    if r == 3usize { dst[5] = .Null }
    if s.big && r == 4usize { dst[0] = db.Value{ I64: 4294967296i64 } }
    if s.bad_kind && r == 4usize { dst[2] = db.Value{ Text: "x" } }
    ret (true, ok)
}

fn main(a: *mem.Arena, args: []str) -> err {
    var src: Src = zero
    src.cols[0] = db.Column { name: "a", kind: .I64, nullable: true }
    src.cols[1] = db.Column { name: "b", kind: .I64, nullable: false }
    src.cols[2] = db.Column { name: "c", kind: .F64, nullable: false }
    src.cols[3] = db.Column { name: "d", kind: .Bool, nullable: false }
    src.cols[4] = db.Column { name: "e", kind: .Text, nullable: true }
    src.cols[5] = db.Column { name: "f", kind: .Text, nullable: true }
    let driver = db.Driver { close: d_close, prepare: d_prepare, execute: d_execute, query: d_query, begin: d_begin, statement_close: d_statement_close, statement_execute: d_statement_execute, statement_query: d_statement_query, rows_columns: d_rows_columns, rows_next: d_rows_next, rows_next_borrowed: d_rows_next, rows_close: d_rows_close, transaction_execute: d_transaction_execute, transaction_query: d_transaction_query, transaction_commit: d_transaction_commit, transaction_rollback: d_transaction_rollback }
    var specs: [6]table.Spec = zero
    specs[0] = table.Spec { name: "a", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    specs[1] = table.Spec { name: "b", kind: table.Kind.I64, heap_bytes: 0usize, dict_cap: 0usize }
    specs[2] = table.Spec { name: "c", kind: table.Kind.F64, heap_bytes: 0usize, dict_cap: 0usize }
    specs[3] = table.Spec { name: "d", kind: table.Kind.Bool, heap_bytes: 0usize, dict_cap: 0usize }
    specs[4] = table.Spec { name: "e", kind: table.Kind.Str, heap_bytes: 256usize, dict_cap: 0usize }
    specs[5] = table.Spec { name: "f", kind: table.Kind.Dict, heap_bytes: 256usize, dict_cap: 8usize }
    var scratch: [6]db.Value = zero

    var (t, made) = table.create(a, specs[0usize..6usize], 8usize)
    if made != ok { os.exit(1) }

    src.limit = 5usize
    var rows = db.Rows { ctx: mem.cast[*void](&src), driver: &driver }
    let (n, le) = tableload.load(&t, &rows, scratch[0usize..6usize])
    if le != ok || n != 5usize || table.row_count(&t) != 5usize { os.exit(2) }
    if table.get_i32(&t, 0usize, 4usize) != 40i32 || !table.is_null(&t, 0usize, 2usize) { os.exit(3) }
    if table.get_i64(&t, 1usize, 3usize) != 3000000000000i64 { os.exit(4) }
    if table.get_f64(&t, 2usize, 1usize) != 1.25 { os.exit(5) }
    if !table.get_bool(&t, 3usize, 2usize) || table.get_bool(&t, 3usize, 1usize) { os.exit(6) }
    if !str.eq(table.get_str(&t, 4usize, 0usize), "alpha") || !table.is_null(&t, 4usize, 2usize) { os.exit(7) }
    if !str.eq(table.get_str(&t, 5usize, 4usize), "beta") || !table.is_null(&t, 5usize, 3usize) { os.exit(8) }
    if table.dict_len(&t, 5usize) != 1usize { os.exit(9) }

    // a second load replaces the first
    src.cursor = 0usize
    src.limit = 2usize
    let (n2, e2) = tableload.load(&t, &rows, scratch[0usize..6usize])
    if e2 != ok || n2 != 2usize || table.row_count(&t) != 2usize { os.exit(10) }

    // refusals
    src.cursor = 0usize
    src.limit = 5usize
    src.big = true
    let (n3, e3) = tableload.load(&t, &rows, scratch[0usize..6usize])
    if e3 != table.Full || n3 != 4usize { os.exit(11) }
    src.big = false
    src.bad_kind = true
    src.cursor = 0usize
    let (n4, e4) = tableload.load(&t, &rows, scratch[0usize..6usize])
    if e4 != table.BadKind || n4 != 4usize { os.exit(12) }
    src.bad_kind = false
    src.cursor = 0usize
    src.limit = 9usize
    let (n5, e5) = tableload.load(&t, &rows, scratch[0usize..6usize])
    if e5 != table.Full || n5 != 8usize { os.exit(13) }
    src.cursor = 0usize
    src.limit = 1usize
    let (n6, e6) = tableload.load(&t, &rows, scratch[0usize..5usize])
    if e6 != table.BadKind || n6 != 0usize { os.exit(14) }
    os.exit(0)
    ret ok
}
