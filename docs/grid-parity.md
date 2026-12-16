# Grid parity ledger (G012, docs/grid.md section 1.1)

Reference: `mtgstudio.exe` v3.234 (Debug build, db3 of 120,254 cards, 120,239 in the pool) recorded with
`docs/grid-parity/capture.ps1` (DPI-aware, topmost, `GetWindowRect` + `CopyFromScreen`) next to the Neper sample
`v5/cardgrid` on the same machine. This machine runs at **150 % (144 dpi)**, so every number below is in physical
pixels at 150 % with the logical (100 %) value after the slash; the 100 % and 125 % recordings are still to be
made (change the display scale, rerun the capture).

## Recorded states

| State | v3 recording | v5 recording | Comparison |
|---|---|---|---|
| S01 card pool, header + first rows, first row selected (current), nothing filtered | `S01-v3-cardpool-150pct.png` | `S01-v5-cardgrid-150pct.png` | `S01-compare-v3-over-v5.png` (v3 above, v5 below, same scale) |

| S02 header hover (Edition) | `s02_header_hover.png` | | light-blue cell, sort triangle and filter drop-down glyph at the right edge |
| S03 / S04 sorted ascending / descending | `s03_sorted_edition_asc.png`, `s04_sorted_edition_desc.png` | | triangle up / down right-aligned in the cell, header text left |
| G3 grouped by Rarity (group box shown) | `g3_group_rows.png` | | `[+]` rows "Rarity : B (Count: 10)" on #F0F0F0, group box chip |
| F1 footer on | `f1_footer.png` | | #FFFFDD band, "Count: 120239" in a #E7EAEA cell under Name |
| M1 / M2 menus | `m_header_menu.png`, `m_header_menu2.png`, `m_view_menu.png` | | header context menu and View menu (sort order, group by) |

The metrics of these states are in `docs/grid-parity/tokens.json`. The card pool view has no filter row (its filter
is the "Filter Card Pool" dialog from the toolbar funnel); the filter row, preview row, editors, scrollbar states,
no-data, drag, conditional formatting and the deck and collection views are still to be recorded, as are the
100 % and 125 % scales.

## Measured metrics (S01)

| Metric | v3 | v5 | Ledger |
|---|---|---|---|
| Row pitch | 28-29 px / 19 (28.5: rows alternate 28 and 29) | 42 px / 28 | P001 |
| Header cell height | 32 px / 21 (166..197, bottom line #C6C6C6) | ~42 px / 28 plus a 18 px band row | P002 |
| Selected row | fill #A6D2FF, 1 px border #83878B, light gradient on the top and bottom 2 px | secondary-container tint, no border | P006 |
| Row backgrounds | zebra: #FFFFFF / #EFEFEF, no horizontal line | all rows the same, 2 px line (#D6D8E4 / #CACDDB) | P004, P005 |
| Grid frame | 1 px #BBBDC2 around the grid | none | P011 |

## Differences (open until closed by a recording-backed fixture)

| Id | Difference | Measure | State |
|---|---|---|---|
| P001 | Row height is 1.5x v3's | 42 vs 28.5 px | closed by D3919 (pixel-probed, ui_datagrid s15) |
| P002 | Header (and band) taller than v3's | 42+18 vs 32 px | closed by D3919 (pixel-probed, ui_datagrid s15) |
| P003 | Text is larger than v3's (Segoe UI 9 pt in v3) | v5 glyphs ~1.35x taller | closed by D3921: size 10.35 logical, header ink widths equal v3 ("Name" 38, "Edition" 44); body strings to be re-checked on the deck/collection views |
| P004 | v3 stripes rows (#FFFFFF / #EFEFEF); v5 does not | | closed by D3919 (pixel-probed, ui_datagrid s15) |
| P005 | v5 draws 2 px row separators; v3 has none between rows | | closed by D3919 (pixel-probed, ui_datagrid s15) |
| P006 | Selected row: v3 #A6D2FF with a dark 1 px border and gradient ends; v5 flat tint, no border | | closed by D7947 for the focused row: the recording (S01-v3-cardpool-150pct.png) has the #A6D2FF fill, a darker foot pixel (126, 125, 123) and a lighter top pixel (160, 198, 236); `ui_datagrid_inset` finds all three in the measured look (fill exact, the others within 10) and fails if the fill or the foot colour changes. The D7946 note that no edge exists was wrong: v3 draws no border round the row, the edge is the foot pixel |
| P007 | v3 has full-height vertical column lines in header and body; v5 only short header dividers | | closed by D3931 (pixel-probed: #DEDEDE column lines in body rows, ui_datagrid s15) |
| P008 | Header look: v3 white cell with the sort triangle right-aligned in the cell; v5 tinted header with the arrow after the text | | header fill (white) pixel-probed by D3931; the right-aligned triangle closed by D7947: the Windows-profile header's ink is 7 px from the column line against v3's 6, 7 wide and 9 high (faint edge pixels included) against 8 x 9 (`ui_datagrid_inset`, mutation moving it 10 px left caught) |
| P009 | Left columns: v3 has the customization glyph, favourite star, "ES" icon and the row indicator arrow, each ~18-20 px / 13 logical; v5 has one 28 px indicator | | closed by D3925: indicator 11.3, Favorite 23, ES 21 (v3 edition symbols fitted to their ink) |
| P010 | Cell text inset: v3 ~6 px / 4; v5 ~16 px | | closed by D7946: v3's "C" in the Type column starts 6 physical px (4 logical) from its column line (S01-v3-cardpool-150pct.png, x 1060 to 1066); the grid's first dark pixel is 3 logical px in with its own font, inside the one-pixel tolerance (ui_datagrid_inset, mutation pad 6 caught) |
| P011 | v3 frames the grid with a 1 px border; v5 has none | | closed by D3920: 1 px #828790 frame, parts touch (screenshot S01-compare-after-text-frame.png) |
| P012 | Navigator: v3 flat glyph buttons (|< << < "1 of 120239" > >> >| filter) and a grey scroll bar; v5 text buttons | | closed by D3925: first, previous page, previous, "n of m", next, next page, last, funnel |
| P013 | Footer: v3 shows summaries in a tinted band only when the footer is on ("Rows: 8" in the collection grid); v5 "Total" row styled differently | | closed by D3948: "Count: n" (pool) / "Rows: n" (collection) centred in a #E7EAEA cell under the first text column |
| P014 | Row ink by rarity: v3 orange (mythic) and red (rare) with the exact palette of the app; v5 uses theme data colours | | closed by D3928: rows in the card colour palette of card_color.pas (S01-v5-card-ink.png) |
| P015 | Scrollbar: v3 native thin vertical bar; v5 draws none in the capture | | closed by D3923: 16 dp #F0F0F0 track, slim #858585 thumb 16 dp in from each end (S01-compare-scrollbar.png) |
| P017 | Header hover: v3 turns the cell #D9EBF9 and shows a filter drop-down glyph; v5 has no hover look | | closed by D3939: the hovered header cell is #D9EBF9 (pixel-probed, ui_datagrid s29); the filter drop-down glyph is not drawn |
| P018 | Group rows: v3 `[+]` box, "Field : value (Count: n)" on #F0F0F0 with a dotted focus rectangle; v5 `[+]` text prefix | | closed by D3923: drawn +/- box, "Field : value (Count: n)", label runs over the neighbouring cells, no column lines |
| P019 | Group box: v3 shows a panel with a draggable chip (field name + sort triangle) above the header; v5 has a button row | | closed by D3923: #F0F0F0 panel with a white chip (field, triangle) per grouping level (S01-compare-group-box-rows.png) |
| P020 | Footer: v3 #FFFFDD band with #E7EAEA summary cells under their columns ("Count: 120239"); v5 plain row | | closed by D3939: #FFFFDD band with #E7EAEA summary cells (pixel-probed, ui_datagrid s29) |
| P021 | Text advances: v3 draws with GDI-hinted, integer advances ("Ach! Hans, Run!" ~133 px ink at 16 px em; linear advance 124 px); Neper shapes with linear advances, so strings are 0-8 % narrower | measured on S01 | withdrawn (D3921): the hinted-advance theory came from a mismeasured string; linear advances at the right size match within 1 px |
| P016 | Legality cell: v3 paints five coloured "S M E L V" badges; v5 shows no legality column | | closed in the sample by D3923: v3 legality letters (bmp/legality/letters) in a Legal column |
| P022 | Deck view, row being edited: v3 swaps the row-indicator arrow for a pencil while a cell is edited and back to the arrow on Enter | E2-deck-qty-edit-v3.png frames 2 and 3 | closed by D7971: `indicator_glyph` answers the pencil while the row is edited (ui_datagrid_navundo, mutation caught); the pencil is cut from the 150 % recording and reduced to 1:1, so it is close, not a 1:1 cut |
| P023 | Deck view, Qty editor: v3 opens a spin box (arrows left and right of the number, number selected) at once on a click in the current row's cell | E2 frame 1 | closed by D7971: the spin editor already had its arrows; it now opens with the whole number selected so a typed digit replaces it (ui_datagrid_navundo, mutation caught) |
| P024 | Deck view, Tab: after Enter and Down, Tab moves a grey focus cell Qty, SB, Edition without opening an editor | E2 frames 4 to 6 | closed by D7971 as an option: `set_tab_focus` makes Tab move a #EFEFEF focus cell and open no editor (ui_datagrid_navundo, mutation caught); the application turns it on for its deck view. Whether v3's collection view differs (E1 opens an editor) is not settled, so the default stays as E1 |

The metrics must move into the single token table the grid reads (grid.md 1.1) and every row above gets a
fixture comparing a Neper render with its recording; none is closed yet.

## Columns and behaviour (D3925)

The sample uses v3's own card pool columns and widths in logical pixels, read from `main.vcl.form.pas` and
confirmed against the recording at 150 % (each column boundary / 1.5): Favorite 23, ES 21, Legal 75, Name 150,
Edition 70, Color 60, Type 150, Rarity 50, Cost 126, P/T 50, Text 255, CMC 50. Behaviour traces are in
`docs/grid-parity/traces.json`; the 100 % and 125 % recordings need the display scale changed on the machine
and were made with the owner's permission on 2026-10-13: the display scale was set to 100 % and 125 % through
`SystemParametersInfo(SPI_SETLOGICALDPIOVERRIDE)` (relative steps -2 and -1, then 0 again to the machine's own
150 %) and both programs recorded whole-screen: `S100-v3-card-pool-grouped.png`, `S100-v5-cardgrid.png`,
`S125-v3-card-pool-grouped.png`, `S125-v5-cardgrid.png` (crops `S125-*-crop.png`). The row pitch is 19 px at 100 %
and 23.75 px at 125 % in both programs (v3's lower grid; the sample's rows).
