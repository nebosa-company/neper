// The data grid's edit history and paste helper: every committed edit can be undone and redone
// (typed, empty and boolean cells), a new edit drops the redo tail, and a paste of tab-separated
// text is one undo step that skips locked, read-only and unparsable cells. Every check has its own
// exit code.
use e.data.table as table
use e.data.tablegroup as grp
use e.data.tableview as view
use e.mem
use e.os
use e.ui.datagrid as dg

const GRID_KEY: u64 = 1000u64

type App = struct { changes: usize, batches: usize, batch_cells: usize, locked_row: usize, last_old: [16]u8, last_old_len: usize, last_new: [16]u8, last_new_len: usize }

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn keep(into: []u8, text: str) -> usize {
    var at = 0usize
    while at < text.len && at < into.len {
        into[at] = text[at]
        at += 1usize
    }
    ret at
}

fn on_value_changed(ctx: *void, row: usize, spec: usize, old: str, new: str) -> err {
    let app = mem.cast[*App](ctx)
    app.changes += 1usize
    app.last_old_len = keep(app.last_old[0..], old)
    app.last_new_len = keep(app.last_new[0..], new)
    ret ok
}

fn on_batch(ctx: *void, count: usize) -> err {
    let app = mem.cast[*App](ctx)
    app.batches += 1usize
    app.batch_cells = count
    ret ok
}

fn on_can_edit(ctx: *void, row: usize, spec: usize) -> bool {
    let app = mem.cast[*App](ctx)
    ret row != app.locked_row
}

fn typed(grid: *dg.Grid, text: str) -> bool {
    dg.copy_edit(grid, text)
    ret true
}

fn same(x: str, y: str) -> bool {
    if x.len != y.len { ret false }
    var at = 0usize
    while at < x.len {
        if x[at] != y[at] { ret false }
        at += 1usize
    }
    ret true
}

fn main(a: *mem.Arena, args: []str) -> err {
    var spec: [4]table.Spec = zero
    spec[0usize] = table.Spec { name: "Task", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    spec[1usize] = table.Spec { name: "Qty", kind: table.Kind.I32, heap_bytes: 0usize, dict_cap: 0usize }
    spec[2usize] = table.Spec { name: "Flag", kind: table.Kind.Bool, heap_bytes: 0usize, dict_cap: 0usize }
    spec[3usize] = table.Spec { name: "Note", kind: table.Kind.Str, heap_bytes: 1024usize, dict_cap: 0usize }
    let (made, made_error) = table.create(a, spec[0..], 8usize)
    check(made_error == ok, 1)
    let (tables, tables_error) = mem.alloc[table.Table](a, 1usize)
    check(tables_error == ok, 2)
    tables[0usize] = made
    let t = &tables[0usize]
    let tasks = [5]str{ "Paint", "Sand", "Ship", "Test", "Wash" }
    table.begin_load(t)
    var row = 0usize
    while row < 5usize {
        let (got, append_error) = table.append_row(t)
        check(append_error == ok && got == row, 3)
        check(table.set_str(t, 0usize, row, tasks[row]) == ok, 4)
        table.set_i32(t, 1usize, row, i32(row))
        table.set_bool(t, 2usize, row, false)
        check(table.set_str(t, 3usize, row, "-") == ok, 5)
        row += 1usize
    }
    table.end_load(t)

    let (rows_view, view_error) = view.create(a, t)
    check(view_error == ok, 6)
    let (views, views_error) = mem.alloc[view.View](a, 1usize)
    check(views_error == ok, 7)
    views[0usize] = rows_view
    let (grouping, grouping_error) = grp.create(a, &views[0usize], 8usize)
    check(grouping_error == ok, 8)
    let (groupings, groupings_error) = mem.alloc[grp.Grouping](a, 1usize)
    check(groupings_error == ok, 9)
    groupings[0usize] = grouping
    let (scratch_bytes, scratch_error) = mem.alloc[u8](a, 65536usize)
    check(scratch_error == ok, 10)
    var scratch = mem.arena_from(scratch_bytes)
    check(grp.refresh(&groupings[0usize], &scratch) == ok, 11)

    let titles = [4]str{ "Task", "Qty", "Flag", "Note" }
    var specs: [4]dg.ColumnSpec = zero
    var c = 0usize
    while c < 4usize {
        specs[c] = dg.ColumnSpec { title: titles[c], width: 120.0, column: c, kind: dg.CellKind.Text, decimals: 0u8, summary: -1, summary_kind: grp.SummaryKind.Rows, filter: false, editable: true, choice: false }
        c += 1usize
    }
    specs[1usize].kind = dg.CellKind.Int
    specs[3usize].editable = false
    let (apps, apps_error) = mem.alloc[App](a, 1usize)
    check(apps_error == ok, 12)
    let app = &apps[0usize]
    app.locked_row = 99usize
    var events = dg.no_events()
    events.ctx = mem.cast[*void](app)
    events.value_changed = on_value_changed
    events.batch_done = on_batch
    events.can_edit = on_can_edit
    let (grids, grids_error) = mem.alloc[dg.Grid](a, 1usize)
    check(grids_error == ok, 13)
    let (made_grid, grid_error) = dg.create(a, t, &groupings[0usize], specs[0..], events, GRID_KEY)
    check(grid_error == ok, 14)
    grids[0usize] = made_grid
    let grid = &grids[0usize]

    // History is off until the application asks for it.
    check(!dg.can_undo(grid) && !dg.can_redo(grid), 20)
    check(dg.enable_undo(grid, a, 16usize) == ok, 21)
    check(!dg.can_undo(grid), 22)
    let (nothing, nothing_error) = dg.undo_edit(grid)
    check(nothing_error == ok && !nothing, 23)

    // A typed edit: undo restores the old text and tells the application, redo writes the new one.
    check(dg.begin_edit(grid, 0usize, 0usize) == ok && typed(grid, "Prime") && dg.commit_edit(grid) == ok, 30)
    check(same(table.get_str(t, 0usize, 0usize), "Prime") && dg.can_undo(grid) && !dg.can_redo(grid), 31)
    let before = app.changes
    let (undone, undone_error) = dg.undo_edit(grid)
    check(undone_error == ok && undone && same(table.get_str(t, 0usize, 0usize), "Paint"), 32)
    check(app.changes == before + 1usize && same(app.last_old[0usize..app.last_old_len], "Prime") && same(app.last_new[0usize..app.last_new_len], "Paint"), 33)
    check(!dg.can_undo(grid) && dg.can_redo(grid), 34)
    let (redone, redone_error) = dg.redo_edit(grid)
    check(redone_error == ok && redone && same(table.get_str(t, 0usize, 0usize), "Prime") && dg.can_undo(grid) && !dg.can_redo(grid), 35)

    // A number, then its removal: undo brings the number and then the old one back.
    check(dg.begin_edit(grid, 1usize, 1usize) == ok && typed(grid, "70") && dg.commit_edit(grid) == ok, 40)
    check(table.get_i32(t, 1usize, 1usize) == 70i32, 41)
    check(dg.begin_edit(grid, 1usize, 1usize) == ok && typed(grid, "") && dg.commit_edit(grid) == ok, 42)
    check(table.is_null(t, 1usize, 1usize), 43)
    let (undo_null, undo_null_error) = dg.undo_edit(grid)
    check(undo_null_error == ok && undo_null && !table.is_null(t, 1usize, 1usize) && table.get_i32(t, 1usize, 1usize) == 70i32, 44)
    let (undo_number, undo_number_error) = dg.undo_edit(grid)
    check(undo_number_error == ok && undo_number && table.get_i32(t, 1usize, 1usize) == 1i32, 45)

    // A boolean flips and flips back.
    check(dg.begin_edit(grid, 2usize, 2usize) == ok && table.get_bool(t, 2usize, 2usize), 50)
    let (undo_bool, undo_bool_error) = dg.undo_edit(grid)
    check(undo_bool_error == ok && undo_bool && !table.get_bool(t, 2usize, 2usize), 51)

    // A new edit drops what was undone.
    check(dg.can_redo(grid), 52)
    check(dg.begin_edit(grid, 3usize, 0usize) == ok && typed(grid, "Try") && dg.commit_edit(grid) == ok, 53)
    check(!dg.can_redo(grid), 54)
    let (back, back_error) = dg.undo_edit(grid)
    check(back_error == ok && back && same(table.get_str(t, 0usize, 3usize), "Test"), 55)

    // Paste: one block of tab-separated text, one undo step.
    app.batches = 0usize
    let sheet = "A\t11\nB\t12\r\nC\t13"
    let (written, paste_error) = dg.paste_text(grid, 0usize, 0usize, sheet)
    check(paste_error == ok && written == 6usize, 60)
    check(same(table.get_str(t, 0usize, 0usize), "A") && table.get_i32(t, 1usize, 0usize) == 11i32, 61)
    check(same(table.get_str(t, 0usize, 1usize), "B") && table.get_i32(t, 1usize, 1usize) == 12i32, 62)
    check(same(table.get_str(t, 0usize, 2usize), "C") && table.get_i32(t, 1usize, 2usize) == 13i32, 63)
    check(app.batches == 1usize && app.batch_cells == 6usize, 64)
    let (paste_undone, paste_undone_error) = dg.undo_edit(grid)
    check(paste_undone_error == ok && paste_undone, 65)
    check(same(table.get_str(t, 0usize, 0usize), "Prime") && table.get_i32(t, 1usize, 0usize) == 0i32, 66)
    check(same(table.get_str(t, 0usize, 1usize), "Sand") && table.get_i32(t, 1usize, 1usize) == 1i32, 67)
    check(same(table.get_str(t, 0usize, 2usize), "Ship") && table.get_i32(t, 1usize, 2usize) == 2i32, 68)
    check(app.batches == 2usize && app.batch_cells == 6usize, 95)
    let (paste_redone, paste_redone_error) = dg.redo_edit(grid)
    check(paste_redone_error == ok && paste_redone && same(table.get_str(t, 0usize, 2usize), "C") && table.get_i32(t, 1usize, 2usize) == 13i32, 69)

    // A quoted cell may hold a tab and a line break; a boolean takes yes and no.
    let quoted = "\"x\ty\nz\"\tnope\n\t5"
    let (quoted_written, quoted_error) = dg.paste_text(grid, 0usize, 0usize, quoted)
    check(quoted_error == ok, 70)
    check(same(table.get_str(t, 0usize, 0usize), "x\ty\nz"), 71)
    // "nope" is no number: that cell keeps 11; the empty first cell of row 2 empties its text
    check(table.get_i32(t, 1usize, 1usize) == 5i32, 75)
    check(table.get_i32(t, 1usize, 0usize) == 11i32, 72)
    check(table.is_null(t, 0usize, 1usize), 73)
    check(quoted_written == 3usize, 74)

    // Pasting over read-only and locked cells, and past the last row, writes only what may be written.
    app.locked_row = 3usize
    let wide = "p\t5\tyes\tq\nr\t6\tno\ts\nu\t7\tyes\tv\nw\t8\tno\tx\ny\t9\tyes\tz\nextra\t10\tno\tz"
    let (wide_written, wide_error) = dg.paste_text(grid, 0usize, 0usize, wide)
    check(wide_error == ok, 80)
    // five rows, three editable columns, row 3 locked: 4 rows * 3 cells
    check(wide_written == 12usize, 81)
    check(same(table.get_str(t, 0usize, 3usize), "Test") && table.get_i32(t, 1usize, 3usize) == 3i32, 82)
    check(same(table.get_str(t, 3usize, 0usize), "-") && same(table.get_str(t, 3usize, 4usize), "-"), 83)
    check(same(table.get_str(t, 0usize, 4usize), "y") && table.get_i32(t, 1usize, 4usize) == 9i32, 84)
    check(table.get_bool(t, 2usize, 0usize) && !table.get_bool(t, 2usize, 1usize), 85)
    let (wide_undone, wide_undone_error) = dg.undo_edit(grid)
    check(wide_undone_error == ok && wide_undone && !table.get_bool(t, 2usize, 0usize), 86)

    // A column that is not editable refuses a paste that starts in it.
    let (refused, refused_error) = dg.paste_text(grid, 0usize, 3usize, "k")
    check(refused_error == ok && refused == 0usize, 90)
    os.exit(0)
    ret ok
}
