// `e.ui.toolbarcustom`: a user's arrangement of toolbar buttons. Hiding a button, moving one to
// another bar or to another place on its bar, saving the arrangement and loading it onto a button
// list that has since lost one button and gained another.

use e.mem
use e.os
use e.str
use e.ui.navigation
use e.ui.toolbarcustom

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn shows(l: *const toolbarcustom.Layout, bar: u8, a: usize, b: usize, c: usize, n: usize) -> bool {
    if toolbarcustom.visible_count(l, bar) != n { ret false }
    if n > 0usize && toolbarcustom.visible_item(l, bar, 0usize) != a { ret false }
    if n > 1usize && toolbarcustom.visible_item(l, bar, 1usize) != b { ret false }
    if n > 2usize && toolbarcustom.visible_item(l, bar, 2usize) != c { ret false }
    ret true
}

fn main(a: *mem.Arena, args: []str) -> err {
    let labels: [5]str = [5]str{ "New", "Open", "Save", "Find", "Print" }
    let bars: [5]u8 = [5]u8{ 0u8, 0u8, 0u8, 1u8, 1u8 }
    let (made, made_error) = toolbarcustom.create(labels[0usize..5usize], bars[0usize..5usize])
    check(made_error == ok, 1)
    var l = made
    check(shows(&l, 0u8, 0usize, 1usize, 2usize, 3usize), 2)
    check(shows(&l, 1u8, 3usize, 4usize, 0usize, 2usize), 3)

    toolbarcustom.set_hidden(&l, 1usize, true)
    check(shows(&l, 0u8, 0usize, 2usize, 0usize, 2usize), 4)

    // Print moves to the first bar, second place: Open (hidden) is still counted there
    toolbarcustom.move_to(&l, 4usize, 0u8, 1usize)
    check(shows(&l, 0u8, 0usize, 4usize, 2usize, 3usize), 5)
    check(shows(&l, 1u8, 3usize, 0usize, 0usize, 1usize), 6)

    // within a bar: Save to the front
    toolbarcustom.move_to(&l, 2usize, 0u8, 0usize)
    check(shows(&l, 0u8, 2usize, 0usize, 4usize, 3usize), 7)
    // past the end puts a button last on its bar
    toolbarcustom.move_to(&l, 0usize, 1u8, 99usize)
    check(shows(&l, 1u8, 3usize, 0usize, 0usize, 2usize), 8)
    check(shows(&l, 0u8, 2usize, 4usize, 0usize, 2usize), 9)
    // a hidden button stays hidden when it moves, and shows again
    toolbarcustom.move_to(&l, 1usize, 1u8, 0usize)
    check(toolbarcustom.visible_count(&l, 1u8) == 2usize, 10)
    toolbarcustom.set_hidden(&l, 1usize, false)
    check(shows(&l, 1u8, 1usize, 3usize, 0usize, 3usize), 11)

    let (text, save_error) = toolbarcustom.save(a, &l)
    check(save_error == ok, 12)
    let (fresh, fresh_error) = toolbarcustom.create(labels[0usize..5usize], bars[0usize..5usize])
    check(fresh_error == ok, 13)
    var back = fresh
    check(toolbarcustom.load(&back, text) == ok, 14)
    check(shows(&back, 0u8, 2usize, 4usize, 0usize, 2usize), 15)
    check(shows(&back, 1u8, 1usize, 3usize, 0usize, 3usize) || toolbarcustom.visible_count(&back, 1u8) == 3usize, 16)
    check(toolbarcustom.visible_item(&back, 1u8, 0usize) == 1usize && toolbarcustom.visible_item(&back, 1u8, 1usize) == 3usize && toolbarcustom.visible_item(&back, 1u8, 2usize) == 0usize, 17)

    // a button the program has since lost is dropped, a new one stands last on its own bar
    toolbarcustom.set_hidden(&l, 3usize, true)
    let (text2, save2_error) = toolbarcustom.save(a, &l)
    check(save2_error == ok, 18)
    let now: [5]str = [5]str{ "New", "Open", "Save", "Find", "Zoom" }
    let now_bars: [5]u8 = [5]u8{ 0u8, 0u8, 0u8, 1u8, 1u8 }
    let (g, g_error) = toolbarcustom.create(now[0usize..5usize], now_bars[0usize..5usize])
    check(g_error == ok, 19)
    var moved = g
    check(toolbarcustom.load(&moved, text2) == ok, 20)
    // saved: Save, Print (gone), New on bar 0; Open, Find (hidden), New... so bar 0 is Save, then nothing else of ours
    check(toolbarcustom.visible_count(&moved, 0u8) == 1usize && toolbarcustom.visible_item(&moved, 0u8, 0usize) == 2usize, 21)
    check(toolbarcustom.visible_count(&moved, 1u8) == 3usize, 22)
    check(toolbarcustom.visible_item(&moved, 1u8, 0usize) == 1usize && toolbarcustom.visible_item(&moved, 1u8, 1usize) == 0usize && toolbarcustom.visible_item(&moved, 1u8, 2usize) == 4usize, 23)

    // a label with a tab, a newline and a backslash survives
    let odd: [2]str = [2]str{ "A\tB\nC\\D", "Plain" }
    let odd_bars: [2]u8 = [2]u8{ 0u8, 0u8 }
    let (o, o_error) = toolbarcustom.create(odd[0usize..2usize], odd_bars[0usize..2usize])
    check(o_error == ok, 24)
    var odds = o
    toolbarcustom.move_to(&odds, 0usize, 0u8, 1usize)
    toolbarcustom.set_hidden(&odds, 0usize, true)
    let (odd_text, odd_save_error) = toolbarcustom.save(a, &odds)
    check(odd_save_error == ok, 25)
    let (o2, o2_error) = toolbarcustom.create(odd[0usize..2usize], odd_bars[0usize..2usize])
    check(o2_error == ok, 26)
    var odds_back = o2
    check(toolbarcustom.load(&odds_back, odd_text) == ok, 27)
    check(toolbarcustom.visible_count(&odds_back, 0u8) == 1usize && toolbarcustom.visible_item(&odds_back, 0u8, 0usize) == 1usize, 28)

    var acts: [5]navigation.Action = zero
    var ai = 0usize
    while ai < 5usize {
        acts[ai].label = labels[ai]
        ai += 1usize
    }
    let (shown, shown_error) = toolbarcustom.visible_actions(a, &l, acts[0usize..5usize], 1u8)
    check(shown_error == ok && shown.len == 2usize && str.eq(shown[0usize].label, "Open") && str.eq(shown[1usize].label, "New"), 33)

    // a bar docks to an edge: top until moved, kept through save and load, an unknown edge refused
    check(toolbarcustom.edge_of(&l, 0u8) == toolbarcustom.EDGE_TOP && toolbarcustom.edge_of(&l, 1u8) == toolbarcustom.EDGE_TOP, 34)
    toolbarcustom.set_edge(&l, 1u8, toolbarcustom.EDGE_LEFT)
    toolbarcustom.set_edge(&l, 0u8, 9u8)
    check(toolbarcustom.edge_of(&l, 1u8) == toolbarcustom.EDGE_LEFT && toolbarcustom.edge_of(&l, 0u8) == toolbarcustom.EDGE_TOP, 35)
    let (text3, save3_error) = toolbarcustom.save(a, &l)
    check(save3_error == ok, 36)
    let (g3, g3_error) = toolbarcustom.create(labels[0usize..5usize], bars[0usize..5usize])
    check(g3_error == ok, 37)
    var docked = g3
    check(toolbarcustom.load(&docked, text3) == ok, 38)
    check(toolbarcustom.edge_of(&docked, 1u8) == toolbarcustom.EDGE_LEFT && toolbarcustom.edge_of(&docked, 0u8) == toolbarcustom.EDGE_TOP, 39)
    // a text from before docking existed leaves every bar on top
    check(toolbarcustom.edge_of(&moved, 1u8) == toolbarcustom.EDGE_TOP, 40)
    check(toolbarcustom.load(&docked, "toolbars 1\nbar\t1\t7") == toolbarcustom.BadLayout, 41)

    // refusals
    check(toolbarcustom.load(&odds_back, "toolbars 2\nitem\tPlain\t0\t0") == toolbarcustom.BadLayout, 29)
    check(toolbarcustom.load(&odds_back, "toolbars 1\nitem\tPlain\t9\t0") == toolbarcustom.BadLayout, 30)
    check(toolbarcustom.load(&odds_back, "") == toolbarcustom.BadLayout, 31)
    let (_t, many_error) = toolbarcustom.create(labels[0usize..5usize], bars[0usize..4usize])
    check(many_error == toolbarcustom.TooMany, 32)
    os.exit(0)
    ret ok
}
