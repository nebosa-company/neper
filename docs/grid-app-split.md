# Splitting the MTG Studio screens out of e.ui.datagrid (G014)

`lib/e/ui/datagrid.e` is meant to be a generic grid, the equivalent of DevExpress's TcxGrid (the VCL source is at
`D:\tools\DevExpress VCL 23.2.6\VCL`). MTG Studio is an application built on that grid. Today the file also holds
three MTG Studio windows and the data they show. They move to the application, which uses the grid only through
its public API.

## Target

`D:\repos\mtg.studio.src\version-5\mtg.e` (the owner's choice, 2026-12-19). That folder does not exist yet: the
repository has `v5/` (the Flutter app and the `cardgrid` sample) and `version-3/` (the Delphi reference). G014
starts by confirming the folder name with the owner. `mtg.studio.src` is the owner's repository, so nothing is
written there until the name is confirmed; the module can be developed under `examples/mtg/` first and moved.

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

## The seam

The grid reaches the three windows from `wiz_panel` (the panel dispatcher), `on_window_close` (closing window
slot 2) and the Options handler that reads `opt_row`, `opt_pend` and `opt_code`. The grid gets one generic
application-window hook in place of them:

- `Grid.app_panel`: `fn(*void, *mem.Arena, *Grid, u8) -> (widget.Node, err)`, with `app_ctx: *void` and `app_open: u8`
  (0 = none). `wiz_panel` calls it when `app_open != 0`; `on_window_close` sets `app_open = 0`.
- The three fields the app owns (`sw_*`, `opt_*`, stats, messages) live in an app struct reached through `app_ctx`.
- The grid keeps no knowledge of decks, messages, shortcuts or statistics.

## Steps

1. Grep `lib/e/ui/dlggrid.e` and `examples/looks/*` for uses of the three windows, and list every grid helper the
   moved code calls. Make those `pub`.
2. Add the hook and route the three windows through it with the code still in `datagrid.e`. The pixel fixtures
   must give the same counts.
3. Move the code and the fields to the app module. The hook's context carries the app struct.
4. Repoint `ui_datagrid_pixels`, `ui_datagrid_windows` and the examples that open these windows at the app
   module. Generic fixtures (`ui_datagrid`, `_deckcount`, `_editors`, `_export`, `_find`, `_inset`, `_layout`,
   `_navundo`, `_rules_manager`, `_scale`) use only the grid API and are not repointed.
5. Run on Windows x64: the four datagrid fixtures, `ui_windows_looks`, `ui_winpx`, `ui_tabs_rtl`. Linux and macOS
   go in the bulk batch.

## Acceptance

- `datagrid.e` contains no `deck`, `message`, `shortcut` or `statistics` application type, and `Grid` has no field
  for them.
- `ui_datagrid_pixels` ceilings are unchanged: a changed count means the move changed pixels.
- A fixture builds a second, unrelated window through the hook (a regression test that the grid is generic).

## Risks

- Another session edits `datagrid.e` during G012. Do the move after G012 lands, or from a worktree on top of it.
- The fixtures live in this repository and the app module in `mtg.studio.src`: the link step needs the module on
  the import path. Until the folder is settled, the module sits under `examples/mtg/` in this repository.
- Bootstrap limits (MAX_LOCALS, token counts) when the 2,500-line block is split.
- The G012 and L165 rows describe the three windows as grid parity. Their evidence is rewritten when the move
  lands, so the pixel ceilings sit with the app and the grid rows keep only the generic checks.
