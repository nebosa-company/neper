// The Filter Card Pool window (v3's TFilterForm), its first page: Blocks / Formats / Editions. The page control's three tabs, the three
// radio buttons that pick what the list shows, the block list (`mtg.filtertree`) with All, None and Invert under it, the splitter, the
// sunken page on the right (v3 shows the chosen block's text in an embedded browser; `e.ui.html_view` draws the page the application
// hands in), and Clear, Help, OK, Cancel and Apply.
use e.mem
use mtg.delphiimg
use e.ui.wintile
use e.gfx.paint
use e.text.fontset as fontset
use e.ui.control
use e.ui.datagrid as dg
use e.ui.gridlook as gl
use e.ui.html_view as view
use e.ui.layout as ui_layout
use e.ui.style
use mtg.apptheme
use e.ui.widget
use mtg.filtertree as ft

// What the window shows: the radio button chosen (0 Blocks, 1 Formats, 2 Editions) and the page on the right.
type Filter = struct { mode: u8, page: *view.View, collection: bool, tab: u8, checks: u32, pick: u8, words: [192]u8, word_len: [3]usize, sub: u8, kinds: u64, values: [12]u8, open: u8 }

fn width() -> f32 { ret 692.0 }
fn body_h() -> f32 { ret 454.0 }
fn page_w() -> f32 { ret 344.0 }
fn page_h() -> f32 { ret 366.0 }

// The page of the first block: its name in bold.
fn open_page(a: *mem.Arena, f: *Filter, fonts: *fontset.Set) -> err {
    let html = "<html><body style=\"margin:0;padding:12px 10px;font:bold 14px Segoe UI,Arial,sans-serif;color:#000\">Expansions</body></html>"
    let no_sheets = apptheme.sheets()
    let (v, open_error) = view.open(a, html, no_sheets, fonts, view.no_images(), page_w(), page_h())
    if open_error != ok { ret open_error }
    f.page = v
    ret ok
}

fn placed(a: *mem.Arena, x: f32, y: f32, node: widget.Node) -> widget.Node {
    ret dg.st_place(a, x, y, node)
}

// One of the three texts typed into: its length kept with its bytes, which the edit writes in place.
type WordSink = struct { f: *Filter, at: usize }
fn on_word(ctx: *void, value: str) -> err {
    let sink = mem.cast[*WordSink](ctx)
    sink.f.word_len[sink.at] = value.len
    ret ok
}
fn on_word_done(ctx: *void) -> err { ret ok }

// The Additional group's other tabs (tsRarity, tsCardType, tsCastingCost, tsPT, tsAbilities of filter.vcl.form.dfm): the sheet's controls stand at
// (19, 258) plus their design positions. The checks are the bits of `kinds` in the tables' order, the pictures mtg.delphiimg 217 to 245.
fn check_label(i: usize) -> str {
    let names: [33]str = [33]str{ "Co&mmon", "&Uncommon", "&Rare", "&Timeshifted", "&Mythic Rare", "&Bonus", "&Special", "Artifact", "Artifact Creature", "Artifact Land", "Character", "Creature", "Aura", "Enchantment", "Enchantment Creature", "Instant", "Land", "Legendary", "Plane", "Planeswalker", "Sorcery", "Token", "Conspiracy", "Basic", "Snow", "Tribal", "World", "Search in Converted Mana Cost (X is treated as 0)", "Invert", "&Power (ie. 1 <= X < 6)", "Invert", "&Toughness", "Invert" }
    ret names[i]
}

// A fixed-list combo of the cost and power pages: the values 0 to 21, or the comparison signs. A tap opens it, a pick closes it.
fn value_combo(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, f: *Filter, slot: usize, sign: bool) -> (widget.Node, err) {
    let signs: [7]str = [7]str{ "", "=", "<", ">", "<=", ">=", "<>" }
    let numbers: [22]str = [22]str{ "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21" }
    var count = 22usize
    if sign { count = 7usize }
    let (held, held_error) = mem.alloc[str](a, count)
    if held_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < count {
        if sign { held[i] = signs[i] } else { held[i] = numbers[i] }
        i += 1usize
    }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 1usize + count)
    if taps_error != ok { ret (zero, control.TooLarge) }
    let (acts, acts_error) = mem.alloc[widget.Submit](a, 1usize + count)
    if acts_error != ok { ret (zero, control.TooLarge) }
    taps[0usize] = dg.DesignTap { grid: grid, kind: 57u8, value: slot }
    acts[0usize] = widget.Submit { ctx: mem.cast[*void](&taps[0usize]), invoke: dg.on_design_press }
    i = 0usize
    while i < count {
        taps[1usize + i] = dg.DesignTap { grid: grid, kind: 58u8, value: slot * 32usize + i }
        acts[1usize + i] = widget.Submit { ctx: mem.cast[*void](&taps[1usize + i]), invoke: dg.on_design_press }
        i += 1usize
    }
    let (buffer, buffer_error) = mem.alloc[u8](a, 8usize)
    if buffer_error != ok { ret (zero, control.TooLarge) }
    let selected = usize(f.values[slot])
    let len = control.copy_text(buffer, held[selected])
    var options = control.field_options()
    options.width = 61.0
    options.read_only = true
    let (combo, combo_error) = control.combo_box(a, grid.key + dg.MENU_KEY + 853710u64 + u64(slot), wt, "Value", buffer, len, widget.Change[str] { ctx: zero, invoke: on_word_typed }, held[0usize..count], selected, usize(f.open) == slot + 1usize, acts[1usize..1usize + count], widget.Change[usize] { ctx: zero, invoke: on_word_at }, &acts[0usize], options)
    ret (combo, combo_error)
}
fn on_word_typed(ctx: *void, value: str) -> err { ret ok }
fn on_word_at(ctx: *void, value: usize) -> err { ret ok }

fn sub_page(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, f: *Filter, parts: []widget.Node, start: usize) -> (usize, err) {
    var n = start
    let check_x: [33]f32 = [33]f32{ 26.0, 27.0, 26.0, 173.0, 177.0, 177.0, 177.0, 27.0, 27.0, 27.0, 27.0, 27.0, 194.0, 194.0, 194.0, 194.0, 194.0, 368.0, 368.0, 368.0, 368.0, 368.0, 514.0, 514.0, 514.0, 514.0, 514.0, 9.0, 368.0, 34.0, 368.0, 34.0, 368.0 }
    let check_y: [33]f32 = [33]f32{ 11.0, 35.0, 59.0, 11.0, 35.0, 59.0, 86.0, 11.0, 35.0, 59.0, 83.0, 107.0, 11.0, 35.0, 59.0, 83.0, 107.0, 11.0, 35.0, 59.0, 83.0, 107.0, 11.0, 35.0, 59.0, 83.0, 110.0, 13.0, 40.0, 13.0, 40.0, 76.0, 103.0 }
    let pic_x: [29]f32 = [29]f32{ 6.0, 6.0, 6.0, 153.0, 153.0, 153.0, 153.0, 6.0, 6.0, 6.0, 6.0, 6.0, 174.0, 174.0, 174.0, 174.0, 174.0, 348.0, 348.0, 348.0, 348.0, 348.0, 490.0, 490.0, 490.0, 490.0, 490.0, 10.0, 10.0 }
    let pic_y: [29]f32 = [29]f32{ 14.0, 38.0, 62.0, 14.0, 38.0, 62.0, 86.0, 14.0, 38.0, 62.0, 86.0, 110.0, 14.0, 38.0, 62.0, 86.0, 110.0, 14.0, 38.0, 62.0, 86.0, 110.0, 14.0, 35.0, 62.0, 86.0, 107.0, 16.0, 80.0 }
    // each tab's first check, check count, first picture and picture count
    let first: [6]usize = [6]usize{ 0usize, 0usize, 7usize, 27usize, 29usize, 33usize }
    let count: [6]usize = [6]usize{ 0usize, 7usize, 20usize, 2usize, 4usize, 0usize }
    let pic_first: [6]usize = [6]usize{ 0usize, 0usize, 7usize, 0usize, 27usize, 0usize }
    let pic_count: [6]usize = [6]usize{ 0usize, 7usize, 20usize, 0usize, 2usize, 0usize }
    let tab = usize(f.sub)
    var i = 0usize
    while i < pic_count[tab] {
        let id = 217usize + pic_first[tab] + i
        var px = delphiimg.img(id)
        let w = delphiimg.img_w(id)
        let h = delphiimg.img_h(id)
        let (tile, tile_error) = wintile.tile_node(a, w, h, px[0usize..w * h])
        if tile_error != ok { ret (n, tile_error) }
        parts[n] = placed(a, 19.0 + pic_x[pic_first[tab] + i], 258.0 + pic_y[pic_first[tab] + i], tile)
        n += 1usize
        i += 1usize
    }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 20usize)
    if taps_error != ok { ret (n, control.TooLarge) }
    let (acts, acts_error) = mem.alloc[widget.Submit](a, 20usize)
    if acts_error != ok { ret (n, control.TooLarge) }
    i = 0usize
    while i < count[tab] {
        let bit = first[tab] + i
        taps[i] = dg.DesignTap { grid: grid, kind: 56u8, value: bit }
        acts[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: dg.on_design_press }
        let on = (f.kinds & (1u64 << u32(bit))) != 0u64
        let (made, made_error) = control.windows_checkbox_phase(a, grid.key + dg.MENU_KEY + 853660u64 + u64(bit), wt, check_label(bit), on, false, &acts[i], true, 21.0, false, 1u32, 0.0 - 1.0, 0.0 - 1.0)
        if made_error != ok { ret (n, made_error) }
        parts[n] = placed(a, 19.0 + check_x[bit], 258.0 + check_y[bit], made)
        n += 1usize
        i += 1usize
    }
    if tab == 3usize || tab == 4usize {
        // a row of from, sign, the value's name, sign, to: one for the cost, two for power and toughness
        let words: [3]str = [3]str{ "CMC", "Pow", "Tou" }
        var rows = 1usize
        if tab == 4usize { rows = 2usize }
        let at_x: [4]f32 = [4]f32{ 8.0, 80.0, 212.0, 284.0 }
        var row = 0usize
        while row < rows {
            var which = 0usize
            if tab == 4usize { which = 1usize + row }
            let y = 298.0 + 64.0 * f32(row)
            var c = 0usize
            while c < 4usize {
                let (combo, combo_error) = value_combo(a, grid, wt, f, which * 4usize + c, c == 1usize || c == 2usize)
                if combo_error != ok { ret (n, combo_error) }
                parts[n] = placed(a, 19.0 + at_x[c], y, combo)
                n += 1usize
                c += 1usize
            }
            let (word, word_error) = control.windows_label_faced(a, wt, words[which], 11.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
            if word_error != ok { ret (n, word_error) }
            parts[n] = placed(a, 183.0, y + 3.0, word)
            n += 1usize
            row += 1usize
        }
    }
    if tab == 5usize {
        let names: [2]str = [2]str{ "C&hoose...", "&Remove" }
        var b = 0usize
        while b < 2usize {
            taps[b] = dg.DesignTap { grid: grid, kind: 59u8, value: b }
            let (button, button_error) = dg.v3_library_button(a, grid, names[b], grid.key + dg.MENU_KEY + 853700u64 + u64(b), &taps[b], 0.0, 0.0, 0.0)
            if button_error != ok { ret (n, button_error) }
            parts[n] = placed(a, 25.0, 264.0 + 33.0 * f32(b), button)
            n += 1usize
            b += 1usize
        }
        // the chosen abilities' list, empty until one is chosen
        var no_names: []const str = zero
        var no_picks: []const widget.Submit = zero
        let (list, list_error) = control.list_box(a, grid.key + dg.MENU_KEY + 853720u64, wt, "Chosen abilities", no_names, 0usize, no_picks, 6u32, 559.0)
        if list_error != ok { ret (n, list_error) }
        parts[n] = placed(a, 106.0, 261.0, list)
        n += 1usize
    }
    ret (n, ok)
}

// The Cards page (v3's tsCards, at its design positions): the search fields, the AND, OR and NOT texts and the Color tab of the
// Additional group. The other five tabs of that group are not built.
fn cards_page(a: *mem.Arena, grid: *dg.Grid, wt: *const control.Theme, f: *Filter, parts: []widget.Node, start: usize) -> (usize, err) {
    var n = start
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 18usize)
    if taps_error != ok { ret (n, control.TooLarge) }
    let (acts, acts_error) = mem.alloc[widget.Submit](a, 18usize)
    if acts_error != ok { ret (n, control.TooLarge) }
    var i = 0usize
    while i < 18usize {
        var kind = 52u8
        var value = i
        if i >= 15usize {
            kind = 53u8
            value = i - 15usize
        }
        taps[i] = dg.DesignTap { grid: grid, kind: kind, value: value }
        acts[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: dg.on_design_press }
        i += 1usize
    }
    let group_names: [3]str = [3]str{ "Search Fields", "Search for Text", "Additional" }
    let group_x: [3]f32 = [3]f32{ 16.0, 202.0, 13.0 }
    let group_y: [3]f32 = [3]f32{ 37.0, 37.0, 217.0 }
    let group_w: [3]f32 = [3]f32{ 175.0, 477.0, 665.0 }
    let group_h: [3]f32 = [3]f32{ 174.0, 174.0, 183.0 }
    i = 0usize
    while i < 3usize {
        var none: []const widget.Node = zero
        let (framed, framed_error) = control.windows_group_on(a, grid.key + dg.MENU_KEY + 853600u64 + u64(i), wt, group_names[i], true, group_w[i], group_h[i], 0.0, 6.35, group_w[i], group_h[i] - 0.65, gl.rgb(0xF9F9F9u32), none)
        if framed_error != ok { ret (n, framed_error) }
        parts[n] = placed(a, group_x[i], group_y[i], framed)
        n += 1usize
        i += 1usize
    }
    let (sheet, sheet_error) = dg.st_rect(a, 0.0, 0.0, 661.0, 141.0, 0xF9F9F9u32, 0xD9D9D9u32, 0.0)
    if sheet_error != ok { ret (n, sheet_error) }
    parts[n] = placed(a, 15.0, 256.0, sheet)
    n += 1usize
    let sub_names: [6]str = [6]str{ "Co&lor", "&Rarity", "Card &Type", "Casting Cost", "&Power/Toughness", "&Abilities" }
    let (subs, subs_error) = mem.alloc[widget.Submit](a, 6usize)
    if subs_error != ok { ret (n, control.TooLarge) }
    let (still, still_error) = mem.alloc[dg.DesignTap](a, 6usize)
    if still_error != ok { ret (n, control.TooLarge) }
    i = 0usize
    while i < 6usize {
        still[i] = dg.DesignTap { grid: grid, kind: 55u8, value: i }
        subs[i] = widget.Submit { ctx: mem.cast[*void](&still[i]), invoke: dg.on_design_press }
        i += 1usize
    }
    let (strip, strip_error) = control.tabs_of(a, grid.key + dg.MENU_KEY + 853610u64, wt, sub_names[0usize..6usize], usize(f.sub), subs[0usize..6usize], control.tabs_options())
    if strip_error != ok { ret (n, strip_error) }
    parts[n] = placed(a, 15.0, 234.0, strip)
    n += 1usize
    // checks 0..4 the search fields, 5..7 Whole Words, 8..14 the colours
    let check_names: [15]str = [15]str{ "Te&xt", "Card &Name", "&Type", "&Flavor", "&Artist", "&Whole Words", "Whole Words", "Whole Words", "&White", "Bl&ue", "&Black", "&Red", "&Green", "&Multicolor (Gold)", "&Colorless" }
    let check_x: [15]f32 = [15]f32{ 24.0, 24.0, 24.0, 24.0, 24.0, 590.0, 590.0, 590.0, 45.0, 45.0, 45.0, 45.0, 45.0, 213.0, 213.0 }
    let check_y: [15]f32 = [15]f32{ 57.0, 81.0, 105.0, 129.0, 153.0, 57.0, 105.0, 158.0, 269.0, 293.0, 317.0, 341.0, 365.0, 269.0, 293.0 }
    i = 0usize
    var shown = 15usize
    if f.sub != 0u8 { shown = 8usize }
    while i < shown {
        let on = (f.checks & (1u32 << u32(i))) != 0u32
        let (made, made_error) = control.windows_checkbox_phase(a, grid.key + dg.MENU_KEY + 853620u64 + u64(i), wt, check_names[i], on, false, &acts[i], true, 21.0, false, 1u32, 0.0 - 1.0, 0.0 - 1.0)
        if made_error != ok { ret (n, made_error) }
        parts[n] = placed(a, check_x[i], check_y[i], made)
        n += 1usize
        i += 1usize
    }
    if f.sub == 0u8 {
    let (frame, frame_error) = dg.st_rect(a, 0.0, 0.0, 203.0, 93.0, 0xF9F9F9u32, 0xD9D9D9u32, 0.0)
    if frame_error != ok { ret (n, frame_error) }
    parts[n] = placed(a, 460.0, 277.0, frame)
    n += 1usize
    let (caption, caption_error) = control.windows_label_faced(a, wt, "&Match", 11.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if caption_error != ok { ret (n, caption_error) }
    parts[n] = placed(a, 468.0, 270.0, caption)
    n += 1usize
    let radio_names: [3]str = [3]str{ "All Selected", "Any of the Selected", "Exactly the Selected" }
    i = 0usize
    while i < 3usize {
        let (made, made_error) = control.windows_radio_phase(a, grid.key + dg.MENU_KEY + 853640u64 + u64(i), wt, radio_names[i], usize(f.pick) == i, &acts[15usize + i], true, 17.0, 1005u32, 0.0 - 1.0, 0.0 - 1.0)
        if made_error != ok { ret (n, made_error) }
        parts[n] = placed(a, 469.0, 293.0 + 27.0 * f32(i), made)
        n += 1usize
        i += 1usize
    }
    }
    let word_names: [3]str = [3]str{ "AN&D", "O&R", "NOT" }
    let word_y: [3]f32 = [3]f32{ 56.0, 107.0, 158.0 }
    let word_h: [3]f32 = [3]f32{ 45.0, 45.0, 26.0 }
    i = 0usize
    while i < 3usize {
        let (word, word_error) = control.windows_label_faced(a, wt, word_names[i], 11.0, 700u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
        if word_error != ok { ret (n, word_error) }
        parts[n] = placed(a, 215.0, word_y[i] + 1.0, word)
        n += 1usize
        let (sinks, sinks_error) = mem.alloc[WordSink](a, 1usize)
        if sinks_error != ok { ret (n, control.TooLarge) }
        sinks[0usize] = WordSink { f: f, at: i }
        var options = control.field_options()
        options.width = 315.0
        options.height = word_h[i]
        if i < 2usize { options.rows = 3u32 }
        let (field, field_error) = control.windows_field(a, grid.key + dg.MENU_KEY + 853650u64 + u64(i), wt, word_names[i], f.words[i * 64usize..(i + 1usize) * 64usize], f.word_len[i], widget.Change[str] { ctx: mem.cast[*void](&sinks[0usize]), invoke: on_word }, widget.Submit { ctx: mem.cast[*void](&sinks[0usize]), invoke: on_word_done }, options, false)
        if field_error != ok { ret (n, field_error) }
        parts[n] = placed(a, 269.0, word_y[i], field)
        n += 1usize
        i += 1usize
    }
    let (note, note_error) = control.windows_label_faced(a, wt, "(You can enter as many parameters a you wish. Use comma to separate values)", 11.0, 400u32, style.hex(0u32), false, 0.0, 8u32, 0.0, 0.0, false)
    if note_error != ok { ret (n, note_error) }
    parts[n] = placed(a, 247.0, 192.0, note)
    n += 1usize
    if f.sub != 0u8 {
        let (after, sub_error) = sub_page(a, grid, wt, f, parts, n)
        ret (after, sub_error)
    }
    // the mana coins beside the colour boxes: white, blue, black, red, green, multicolour, colourless
    let coin_ids: [7]usize = [7]usize{ 0usize, 1usize, 2usize, 3usize, 4usize, 216usize, 5usize }
    let coin_x: [7]f32 = [7]f32{ 25.0, 25.0, 25.0, 25.0, 25.0, 193.0, 193.0 }
    let coin_y: [7]f32 = [7]f32{ 272.0, 296.0, 320.0, 344.0, 368.0, 272.0, 296.0 }
    i = 0usize
    while i < 7usize {
        var px = delphiimg.img(coin_ids[i])
        let w = delphiimg.img_w(coin_ids[i])
        let h = delphiimg.img_h(coin_ids[i])
        let (coin, coin_error) = wintile.tile_node(a, w, h, px[0usize..w * h])
        if coin_error != ok { ret (n, coin_error) }
        parts[n] = placed(a, coin_x[i], coin_y[i], coin)
        n += 1usize
        i += 1usize
    }
    ret (n, ok)
}

// The window: the title bar and the page control (its tab strip, then the page), the foot's five buttons, at v3's design positions.
fn filter_panel(a: *mem.Arena, grid: *dg.Grid, f: *Filter, title_text: str) -> (widget.Node, err) {
    let (title, title_error) = dg.window_title(a, grid, 2u8, title_text, width(), 31.0, false)
    if title_error != ok { ret (zero, title_error) }
    let (parts, parts_error) = mem.alloc[widget.Node](a, 96usize)
    if parts_error != ok { ret (zero, control.TooLarge) }
    var n = 0usize
    let (tok, tok_error) = mem.alloc[style.ThemeTokens](a, 1usize)
    if tok_error != ok { ret (zero, control.TooLarge) }
    tok[0usize] = apptheme.tokens()
    let wt = control.Theme { tokens: &tok[0usize], fonts: grid.theme.fonts, language: grid.theme.language, runtime: grid.theme.runtime }
    let (picks, picks_error) = mem.alloc[widget.Submit](a, 6usize)
    if picks_error != ok { ret (zero, control.TooLarge) }
    let (taps, taps_error) = mem.alloc[dg.DesignTap](a, 15usize)
    if taps_error != ok { ret (zero, control.TooLarge) }
    var i = 0usize
    while i < 3usize {
        taps[i] = dg.DesignTap { grid: grid, kind: 48u8, value: i }
        picks[i] = widget.Submit { ctx: mem.cast[*void](&taps[i]), invoke: dg.on_design_press }
        i += 1usize
    }
    // the page control's tabs
    let tab_names: [3]str = [3]str{ "Blocks / Formats / Editions", "&Cards", "&Options" }
    let (strip, strip_error) = control.tabs_of(a, grid.key + dg.MENU_KEY + 853500u64, &wt, tab_names[0usize..3usize], usize(f.tab), picks[0usize..3usize], control.tabs_options())
    if strip_error != ok { ret (zero, strip_error) }
    parts[n] = placed(a, 4.0, 0.0, strip)
    n += 1usize
    // the sheet: its frame, then the radio buttons
    let (sheet, sheet_error) = dg.st_rect(a, 0.0, 0.0, 684.0, 387.0, 0xFFFFFFu32, 0xD9D9D9u32, 0.0)
    if sheet_error != ok { ret (zero, sheet_error) }
    parts[n] = placed(a, 4.0, 24.0, sheet)
    n += 1usize
    if f.tab == 1u8 {
        let (after, cards_error) = cards_page(a, grid, &wt, f, parts, n)
        if cards_error != ok { ret (zero, cards_error) }
        n = after
    }
    if f.tab == 2u8 {
        taps[14usize] = dg.DesignTap { grid: grid, kind: 52u8, value: 15usize }
        picks[5usize] = widget.Submit { ctx: mem.cast[*void](&taps[14usize]), invoke: dg.on_design_press }
        let (insensitive, insensitive_error) = control.windows_checkbox_phase(a, grid.key + dg.MENU_KEY + 853635u64, &wt, "Case Insensitive", (f.checks & (1u32 << 15u32)) != 0u32, false, &picks[5usize], true, 21.0, false, 1u32, 0.0 - 1.0, 0.0 - 1.0)
        if insensitive_error != ok { ret (zero, insensitive_error) }
        parts[n] = placed(a, 13.0, 33.0, insensitive)
        n += 1usize
    }
    if f.tab == 0u8 {
    let mode_names: [3]str = [3]str{ "Blocks", "Formats", "Editions" }
    let mode_x: [3]f32 = [3]f32{ 13.0, 101.0, 196.0 }
    let mode_w: [3]f32 = [3]f32{ 82.0, 89.0, 72.0 }
    i = 0usize
    while i < 3usize {
        taps[3usize + i] = dg.DesignTap { grid: grid, kind: 49u8, value: i }
        picks[3usize + i] = widget.Submit { ctx: mem.cast[*void](&taps[3usize + i]), invoke: dg.on_design_press }
        let (radio, radio_error) = control.windows_radio_sized(a, grid.key + dg.MENU_KEY + 853510u64 + u64(i), &wt, mode_names[i], usize(f.mode) == i, &picks[3usize + i], true, 17.0)
        if radio_error != ok { ret (zero, radio_error) }
        parts[n] = placed(a, mode_x[i], 34.0, radio)
        n += 1usize
        i += 1usize
    }
    // the list
    let (list, list_error) = ft.filter_list(a, &wt, grid.key + dg.MENU_KEY + 853520u64, false)
    if list_error != ok { ret (zero, list_error) }
    parts[n] = placed(a, 13.0, 57.0, list)
    n += 1usize
    // All, None, Invert
    let sel_names: [3]str = [3]str{ "All", "None", "Invert" }
    let sel_x: [3]f32 = [3]f32{ 20.0, 101.0, 187.0 }
    i = 0usize
    while i < 3usize {
        taps[6usize + i] = dg.DesignTap { grid: grid, kind: 50u8, value: i }
        let (button, button_error) = dg.v3_library_button(a, grid, sel_names[i], grid.key + dg.MENU_KEY + 853530u64 + u64(i), &taps[6usize + i], 0.0, 0.0, 0.0)
        if button_error != ok { ret (zero, button_error) }
        parts[n] = placed(a, sel_x[i], 382.0, button)
        n += 1usize
        i += 1usize
    }
    // the splitter and the page
    let (split, split_error) = control.windows_splitter(a, &wt, false, 8.0, 387.0)
    if split_error != ok { ret (zero, split_error) }
    parts[n] = placed(a, 324.0, 24.0, split)
    n += 1usize
    let (bevel, bevel_error) = dg.st_rect(a, 0.0, 0.0, 346.0, 368.0, 0xFFFFFFu32, 0xA0A0A0u32, 0.0)
    if bevel_error != ok { ret (zero, bevel_error) }
    parts[n] = placed(a, 338.0, 37.0, bevel)
    n += 1usize
    if mem.address_of(f.page) != 0usize {
        var page_box = control.sized_style(page_w(), page_h())
        let (canvas, canvas_error) = mem.alloc[widget.Node](a, 1usize)
        if canvas_error != ok { ret (zero, control.TooLarge) }
        canvas[0usize] = widget.Node { key: 0u64, kind: widget.Kind { Custom: view.custom(f.page) }, style: page_box, children: zero }
        parts[n] = placed(a, 339.0, 38.0, widget.region(grid.key + dg.MENU_KEY + 853540u64, view.region(f.page), page_box, canvas[0usize..1usize]))
        n += 1usize
    }
    }
    // the foot
    let foot_names: [5]str = [5]str{ "C&lear", "&Help", "OK", "Cancel", "&Apply" }
    let foot_x: [5]f32 = [5]f32{ 15.0, 96.0, 443.0, 524.0, 608.0 }
    i = 0usize
    while i < 5usize {
        taps[9usize + i] = dg.DesignTap { grid: grid, kind: 51u8, value: i }
        let (button, button_error) = dg.v3_library_button(a, grid, foot_names[i], grid.key + dg.MENU_KEY + 853550u64 + u64(i), &taps[9usize + i], 0.0, 0.0, 0.0)
        if button_error != ok { ret (zero, button_error) }
        parts[n] = placed(a, foot_x[i], 424.0, button)
        n += 1usize
        i += 1usize
    }
    var body_box = control.sized_style(width(), body_h())
    body_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    let body = widget.stack(0u64, body_box, parts[0usize..n])
    let (rows, rows_error) = mem.alloc[widget.Node](a, 2usize)
    if rows_error != ok { ret (zero, control.TooLarge) }
    rows[0usize] = title
    rows[1usize] = body
    var frame_box = control.sized_style(width() + 2.0, 487.0)
    frame_box.background = paint.Brush { Solid: gl.rgb(0xF0F0F0u32) }
    frame_box.border = style.Border { width: 1.0, color: gl.rgb(0x8E9092u32) }
    ret (widget.flex(0u64, ui_layout.Flex { axis: .Vertical, main: .Start, cross: .Start, gap: 0.0 }, frame_box, rows[0usize..2usize]), ok)
}
