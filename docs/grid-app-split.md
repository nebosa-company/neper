# Splitting the MTG Studio screens out of e.ui.datagrid (G014)

`lib/e/ui/datagrid.e` is meant to be a generic grid, the equivalent of DevExpress's TcxGrid (the VCL source is at
`D:\tools\DevExpress VCL 23.2.6\VCL`). MTG Studio is an application built on that grid. Today the file also holds
three MTG Studio windows and the data they show. They move to the application, which uses the grid only through
its public API.

## Target

`D:\repos\mtg.studio.src\version-5\mtg.e` (the owner's choice, 2026-12-19, confirmed as a new folder next to `v5/`
and `version-3/`). It does not exist yet and is created by G014's step 3. `mtg.studio.src` is the owner's
repository, so the folder is created there only when the move starts, and committed by the owner; the module is
developed and tested under `examples/mtg/` in this repository and copied over.

## What stays (generic, TcxGrid has an equivalent)

Grid core, columns and bands, group rows and summaries, the filter row, find panel and incremental search, the
column chooser, editing and edit history, layout and filter persistence, export and copy as text, and the
dialogs DevExpress ships with the grid: Sort, Conditional Formatting Rules Manager and rule wizard, Advanced
Filter, Print Preview, Page Setup, the report Designer and its title, footnote, font and colour windows. The v3-look
drawing helpers they share (`v3_edit`, `flat_text`, `v3_button`, popup menus, the focus ring) are library
look code, not application code; they stay and become public where the app needs them.

## What moves (application)

| Group | Functions and types (names, not lines: the file is being edited by other sessions) |
|---|---|
| Messages window | `show_messages`, `set_messages`, `messages_panel`, `MessageList` |
| Options window (Shortcuts page) | `show_options`, `options_panel`, `opt_shortcuts`, `opt_record_shortcuts`, the `opt_*` helpers |
| Statistics window | `show_statistics`, `statistics_panel`, the `stat_*` and `st_*` functions (about 60: tab strip, banners, chart tabs, Start Hand, Card Type, Editions), `DeckStats`, `PieStat`, `set_deck_stats`, `stat_sample` |
| Grid fields | `sw_open`, `sw_tab`, `sw_page`, `opt_row`, `opt_pend`, `opt_code`, `opt_saved`, `deck_stats`, `messages` |

The block is the span from the "read-only v3 tables for the Messages, Options > Shortcuts and Statistics windows"
comment to the end of `statistics_panel`, about 2,500 lines.

## What else in lib/e/ui is application code (survey 2026-12-19, by grep and file headers)

G014 covers the whole of `lib/e/ui`, not only `datagrid.e`. Classes: **move** (application), **split** (generic
file with application strings or constants inside), **keep** (generic or a look of generic controls; the
v3 captures are only its measuring stick).

| File | Class | What it holds |
|---|---|---|
| `gridcards.e` (94) | move | legality letter chips and the foil symbol of MTG Studio cards |
| `delphiimg.e` (generated, 47 images) | move | coins, importance hearts, tab pictures from MTG Studio v3's resources; the generator `scripts/gen_delphiimg.py` moves with it |
| `dlggrid.e` (309) | move | a dialog grid whose rows are editions ("Mystery Booster Commander Edition") |
| `windlg88.e` (1,374) | move | dialog captions: "Edition Name", "&Rarity", "&Mana Analyser" |
| `winmenuicon.e` (3,031) | move | menu label to icon table: "&About MTG Studio", "&Edition Availability...", "Deck &Availability..." |
| `winpageicon.e` (22) | move | Statistics tab names to icons |
| `winsetpic.e`, `wintreeicon.e`, `wintreeicon1.e` | move | v3's collection set pictures and the edition pictures of the Filter tree |
| `winedpic.e` (generated, 20) | keep | spin arrows, the ellipsis button, the picture header, the sort glyph and `fav_hot`, the hot header of a Star column (star and filter button on the hot fill, baked from `data_grid_hover3.png`). The star column is a generic boolean column kind of the grid (`collection.e` and `datagrid.e` draw it for any boolean), so the picture is look data, drawn like v3, with no MTG knowledge; only the `Favorite` wording in comments and the generator is reworded to "star column" |
| `windlg.e` (generated, 49) | move | the artwork of v3's Options dialog, baked by `scripts/gen_windlg.py` from `options-01-interface@1x.png`: tiles 0-10 are the 16 x 16 category icons in the nav list (Interface, Decks, Shortcuts, Passwords, Internet Authentication, Rules, Prices, Grids, Defaults, Card Art, Morph, in the order of the `options-01` to `options-11` captures; confirm against the nav list at the move) and tile 11 is the 16 x 16 check icon of the Options header. Only `examples/looks/dialog.e` uses them. They belong with the Options window and the generator moves too |
| `control.e` | split | `if strs.eq(label, "Rarity") { ret 29.0 }` (a caption width), an ink-width case for "MTG Studio Download (all editions + promos)", and comments naming Options, Deck Properties and Deck Legality |
| `gridlook.e` (1,899) | split | the v3 look (tokens from `docs/grid-parity/tokens.json`) stays; rules about "the collection grid's Edition column" and "the main window's Rarity groups" move |
| `datagrid.e` | split | the three windows and their data and fields (the main part of this document) |
| `winbutton.e`, `winedit.e`, `winmark.e`, `winring.e`, `winnative.e`, `winpx.e`, `wintile.e`, `winchrome.e`, `winhint.e`, `winradio.e`, `vgridlook.e`, `toolbarcustom.e` | keep | the Windows look of generic controls (button, edit, check mark, vertical grid, toolbar arrangement); `winchrome.e` holds v3's program icon, which moves |
| `style.e`, `navigation.e`, `collection.e` | keep, reword comments | comments only: the Windows look is described as "MTG Studio v3's look", `navigation.e` uses "Edition & Card" as the example of a literal ampersand, `collection.e` mentions Deck Properties' Computed rows. No code knows MTG Studio |
| `looks.e` and the `looks_*`, `linux_*`, `matglyph*`, `matshade` files (about 50) | keep | grep for deck, edition, rarity, mana, legality, card and foil finds nothing in them except the cases below; they draw generic controls in ten looks |
| `looks_x87.e` | keep, reword comments | the group box chip pictures come from the "Edition" chip of the v3 capture; the code is a generic group-box chip |
| `looks_x84.e`, `looks_h.e`, `looks_z85.e` | keep | a comment names the Deck Properties capture as the measuring source; `looks_h` and `looks_z85` are about generic collection sheets |

Surveyed 2026-12-19 (grep for the terms above plus a read of each hit). No decision is left open; every file in the survey is classed. The rule for every file: a generic control may be
*drawn like* v3; it may not *know* a deck, an edition, a rarity or a menu command of MTG Studio.

## The seam

The grid reaches the three windows from `wiz_panel` (the panel dispatcher), `sw_panel` (`sw_open` 1 Messages, 2
Options, 3 Statistics), `on_window_close` (closing window slot 2) and the tap handler that dispatches the windows'
taps by `t.kind`: 20 tab (`sw_tab`), 21 page (`sw_page`), 23 option row (`opt_row`), 24 set shortcut, 26 Apply,
Cancel, and the reset (`opt_pend`, `opt_code`, `opt_saved`). That handler is the part easiest to miss: the hook
carries the tap too, as `app_tap(ctx, grid, kind, value)`. The grid gets one generic application-window hook in
place of all of them:

- `Grid.app_panel`: `fn(*void, *mem.Arena, *Grid, u8) -> (widget.Node, err)`, with `app_ctx: *void` and `app_open: u8`
  (0 = none). `wiz_panel` calls it when `app_open != 0`; `on_window_close` sets `app_open = 0`.
- The three fields the app owns (`sw_*`, `opt_*`, stats, messages) live in an app struct reached through `app_ctx`.
- The grid keeps no knowledge of decks, messages, shortcuts or statistics.

## Steps

1. Grep every user of the
   files that move (`examples/looks/*`, fixtures, the generators in `scripts/`). List every grid helper the
   moved code calls and make those `pub`.
2. Add the hook and route the three windows through it with the code still in `datagrid.e`. The pixel fixtures
   must give the same counts.
3. Move the code and the fields to the app module. The hook's context carries the app struct.
4. Repoint `ui_datagrid_pixels`, `ui_datagrid_windows` and the examples that open these windows at the app
   module, and `ui_datagrid_deckcount` (it calls `dg.count_deck_stats`). Generic fixtures (`ui_datagrid`,
   `_editors`, `_export`, `_find`, `_inset`, `_layout`, `_navundo`, `_rules_manager`, `_scale`) use only the grid
   API and are not repointed.
5. Run on Windows x64: the four datagrid fixtures, `ui_windows_looks`, `ui_winpx`, `ui_tabs_rtl`. Linux and macOS
   go in the bulk batch.

## Step 1 result (2026-12-19; counted from the source, nothing changed)

- **No `pub` to add.** Neper has no visibility: every top-level name of `datagrid.e` is already reachable as `dg.<name>`.
  The moved code calls these 18 names of the rest of the grid: `DesignTap`, `Grid`, `MENU_KEY`, `caption_node`,
  `faux_bold`, `flat_text`, `on_design_tap`, `one`, `show_print_preview`, `v3_button`, `v3_button_edge`,
  `v3_button_h`, `v3_button_label`, `v3_button_sized`, `v3_button_w`, `v3_edit`, `v3_library_button`, `window_title`.
- **The block is not all application code.** Its span (14,768 to 17,240, 100 declarations) holds helpers the generic
  dialogs call, which must leave it (renamed, in the grid) before the move: `st_place` (33 call sites outside the
  block), `st_rect` (30), `st_text_cell` (4, the Sort list) with its `st_whole`, `stat_coin` (4: the Sort pictures and
  the title icon of Sort, Rules Manager and Advanced Filter), and the Page Setup and Designer handlers
  `on_setup_escape` and `on_designer_escape` (they stay in the grid). `v3_idle` and `v3_default_ring` are used only
  inside the block: classify them in step 3 (grid button look or Options only).
- **`delphiimg.e` is shared.** The grid's generic dialogs use its picture 47 (the application icon in their
  title bars), 6 and 7 (the sort pictures) and 48 to 56 (the Rules Manager's buttons, from DevExpress's own image
  list, not MTG Studio's). So the file cannot move whole: the title icon must come from the application
  (a Grid field), the sort pictures and Rules Manager pictures stay in the library, the coins, hearts and tab pictures
  move. Same split for `winsetpic.e`: the grid's navigator hot buttons call `winsetpic.nav_hot` (lines near 10822
  and 10988); only the set pictures are application code.
- **Seam sites in `datagrid.e`:** the `Grid` fields `sw_open` (and the other eight) at 178 to 186, `on_window_close`
  (2716), `wiz_panel` calling `sw_panel` (6138), the tap handler for kinds 20 to 26 (13505 to 13523), and the
  `DeckStats` and `MessageList` types in `Grid`.
- **Who uses what moves.** The three windows' API: `ui_datagrid_pixels`, `ui_datagrid_windows` and
  `ui_datagrid_deckcount`; no example opens them. Their fields are read by `ui_datagrid_pixels` (`sw_open`, `sw_page`,
  `opt_row`, `opt_pend`, `opt_saved` and the rest). The other files: `gridcards.e` by `ui_gridcards`; `dlggrid.e` by
  `examples/looks/data_grid_dialogs.e`, `examples/looks/dialog.e`, `ui_dlggrid_dark`; `windlg88.e` by `looks_x88.e` (generator
  `scripts/gen_x88.py`); `winmenuicon.e` by `navigation.e` and `examples/looks/popup_menu.e`; `winpageicon.e` by
  `control.e`; `winsetpic.e` by `datagrid.e` and three `examples/looks/data_grid*` files; `wintreeicon.e` and
  `wintreeicon1.e` by `examples/looks/tree_list.e`; `windlg.e` by `examples/looks/dialog.e`. Generators:
  `gen_delphiimg.py`, `gen_windlg.py`, `gen_winmenuicon.py`, `gen_winpageicon.py`, `gen_winsetpic.py`,
  `gen_wintreeicon.py`, `gen_x88.py`.
- **`navigation.e` and `control.e` import application tables** (`winmenuicon`, `winpageicon`, `delphiimg`): generic files
  depend on files that move, so step 3 needs a hook for them too (menu icon by label, page icon by name), or the
  tables stay as library data keyed by caption.

## Acceptance

- `datagrid.e` contains no `deck`, `message`, `shortcut` or `statistics` application type, and `Grid` has no field
  for them.
- No file under `lib/e` names MTG Studio, an edition, a rarity, a deck or one of its menu commands (a grep for
  those words finds only comments about measurement sources in the keep rows).
- `ui_datagrid_pixels` ceilings are unchanged: a changed count means the move changed pixels.
- A fixture builds a second, unrelated window through the hook (a regression test that the grid is generic).

## Risks

- Another session edits `datagrid.e` for G012. G014 runs first (D8088): that session stops adding or fitting the
  app screens and the files of the survey table in `lib/e/ui`. Its fits of the grid's own dialogs (Customization,
  Advanced Filter criteria editor, Rules Manager, Sort, Print, Designer: D8089-D8091 and after) are generic
  TcxGrid windows, stay in the grid and may continue; the move starts from its latest commit, in a worktree if it
  still has uncommitted edits in the same functions.
- The fixtures live in this repository and the app module in `mtg.studio.src`: the link step needs the module on
  the import path. Measured in step 3: a module resolves from the `src/` or `lib/` of the project it is compiled in
  (`--project DIR` adds one), so the module is `examples/mtg/lib/mtg/screens.e` (`use mtg.screens as mtg`) and the
  three fixtures that open the windows compile with `--project examples/mtg` (`tests/selfhost/run.ps1` and
  `run.sh`); `version-5` gets the same `lib/mtg/` folder.
- Bootstrap limits (MAX_LOCALS, token counts) when the 2,500-line block is split.
- The G012 and L165 rows describe the three windows as grid parity. Their evidence is rewritten when the move
  lands, so the pixel ceilings sit with the app and the grid rows keep only the generic checks.
