# Neper browser in MTG Studio: test and embedding plan

Goal: the Neper browser shows MTG Studio's HTML screens with every behaviour they rely on, then replaces
`TWebBrowser` in the Delphi application.

Facts below come from reading both source trees; nothing about MTG Studio was run. "Unverified" means it needs a
render or a test before any work is planned on it.

## 1. What constrains the design

| Fact | Consequence |
|---|---|
| MTG Studio is Win32 only (Delphi 12, VCL) | An in-process DLL must be 32-bit |
| Neper generates x64 and arm64, no 32-bit x86 | No in-process DLL for this application today |
| `emit-shared-library` is Linux and Android only | No Windows DLL even for a 64-bit host |
| A Neper trap ends the process | In-process, a browser bug would close MTG Studio |
| The app now uses `TWebBrowser`, not CEF | That is what gets replaced |

## 2. Architecture: a separate process behind a Delphi component

Decided (D7902). `neperview.exe` (x64) is a chrome-less window holding one page. A Delphi component, `TNeperBrowser`, starts it,
parents its window into the form's panel and talks to it over a named pipe. To the forms it looks like a control.
It works from a 32-bit host and a crash cannot take the application down.

A real DLL would need a 32-bit x86 back end plus a PE DLL writer, or MTG Studio moved to Win64 plus the DLL writer.
The protocol below is the same either way, so the component could later switch without touching the forms.

The contract is only what the application uses:

| Direction | Message | Replaces |
|---|---|---|
| host → view | `load(html)` | the `about:blank` + `IPersistStreamInit` loader in `browser.helper.pas` |
| host → view | `copy`, `selectAll`, `find(text)`, `getText`, `getHtml` | `execCommand`, `body.innerText`, `outerHTML` |
| host → view | `resize`, `focus`, `scroll(key)` | VCL alignment, PgUp/PgDn on the license form |
| view → host | `navigate(url)`; the page never navigates itself | `OnBeforeNavigate2` |
| view → host | `resource(url)` → bytes | the `res://` handler CEF had |

The host keeps the link policy (`card:`, `rule:`, `mtgs://url:`, `mtgs://mailto:`, `open:`, `navigate:`,
`mailto:`, http) and `IsSafeLink`. The view never opens anything on its own.

## 3. Test input

1. Run MTG Studio with `MTGSTUDIO_HTML_DUMP_DIR` set and open each screen. It writes `license`, `about`,
   `abilities`, `deck_legality`, `rules`, `rules_blank`, `filter_blocks`, `filter_editions`, `filter_format`.
2. For the rules panel pick a card with at least 4 combos, so "show more" appears, with mana symbols and an artist
   that has web links.
3. Export the images the pages name: `bin\data\png\*` for `res://PNG/…`; the set symbols for `res://svg/ED_…`
   (they live in a DevExpress image collection, not in the exe resources).
4. Keep dumps and images in the MTG Studio repository, not in Neper: they hold product text and card data, and Neper
   is public.

The pages in `examples/browser/pages` are stand-ins and prove nothing about these screens.

## 4. Features, state and test

| # | Feature (screens) | Neper today | Test that proves it | Size |
|---|---|---|---|---|
| F1 | Layout, fonts, colours, quirks mode, legacy tags (all) | All nine dumps render offscreen. Open: deck legality (340 KB) does not show in `neperview` (the 32 MB view buffer is too small to load it, and with 128 MB drawing still runs out of memory; the error page wrongly blames a certificate); no horizontal scroll, so `width:100%` pages lose a few letters at the right; it takes 2.2 s against 0.6 s for a small page | Pin the Neper image of each dump; time the large one | M |
| F2 | Scroller, wheel, keys (all) | Done on Windows | Windowed drag, wheel, PgUp/PgDn | done |
| F3 | `res://` images (rules, abilities, editions) | Done from a folder (`res_root`); asking the host for the bytes is phase 3 | `ui_browser` fixture | done |
| F4 | `data:` SVG and inline `<svg>` icons | `data:` supported; inline unverified | Render and pixel check | S |
| F5 | `title` tooltips, multi-line, on any element | Done, shown at once; a newline in the text is unverified | `ui_browser`; assert the lines of a two-line title | S |
| F6 | `a:hover` colour | Done; the whole page is restyled on each new hovered element, unmeasured on the large pages | `ui_browser`; time it on the rules page | S |
| F7 | `cursor: pointer / help / hand` | `pointer`, `text`, `crosshair` done; `help` and the legacy `hand` show the arrow | `ui_browser` | S |
| F8 | Combo expand/collapse (`combo.js`) | Works on the real rules page in `neperview`: one combo both ways, "Show 6 more" | Add "collapse all"; a fixture for the toggle | S |
| F9 | `onload` script: no context menu, no selection | Unverified | Script runs without error | S |
| F10 | Links handed to the host | Done: `pump_external` returns links and script navigations and never follows them; card, website, Facebook and mail links seen on the real page | `ui_browser` fixture; add the other schemes of §2 | S |
| F11 | Artist sites open in the OS browser | Host job (F10) | Delphi test: the URL reaches `ShellExecute` only if `IsSafeLink` | S |
| F12 | Select, copy, select all (rules panel menu) | Missing | Select by drag, copy, read the clipboard | L |
| F13 | Find, save as text/HTML | Missing / partial | Find scrolls to a match; saved text equals `getText` | M |

Not needed, from the survey: flex, grid, tables, web fonts, zoom, printing, JavaScript called from Delphi,
`window.external`, popups.

## 5. How each feature is tested

- **Headless fixtures** (`tests/browser`): load a small page that reproduces one behaviour, feed pointer events,
  assert DOM state, boxes or the host message. One failing test before each fix. These run in the suite.
- **Render comparison**: every real dump, rendered by `tests/browser/tools/render.e` and by Chromium with `res://`
  rewritten to files. Review differences by eye once, then pin the Neper image.
- **Windowed smoke** (`docs/grid-parity/drive.ps1`): tooltips, hover, drag, combos, a link click, on the real dumps.
- **Delphi harness**: a one-form app with `TNeperBrowser` and a log of `navigate` and `resource` messages, then the
  MTG Studio forms one at a time.

## 6. Phases

| Phase | Work | Done when |
|---|---|---|
| 0 | Real dumps and images; render them all (F1, F4, F9) | A gap list per screen; sizes above corrected |
| 1 | `neperview` viewer: load a file, resource folder for `res://` (F3), links printed not followed (F10) | All dumps show with images |
| 2 | Interaction: F5–F8 | Windowed smoke passes on the rules page with combos |
| 3 | Pipe protocol, child window, `TNeperBrowser`; License, About, Filter screens | Those screens run on the component inside MTG Studio |
| 4 | Selection and clipboard, find, save (F12, F13); Rules, Abilities, Deck legality | No `TWebBrowser` left |
| 5 | Packaging, restart after a crash, DPI, focus, several views at once; in-process DLL only if still wanted | Release build ships |

Phase 3 so far: `TNeperBrowser` (MTG Studio, `version-3/src/shared/neper.browser.pas`) needs no pipe protocol for a
page that is loaded once: it writes the HTML to a file, starts `neperview`, moves its window into the control and reads
the `navigate` and `open` lines (D7903); `tests/neperbrowser` checks this. The License and About screens use it when `neperview.exe` is there. The
page file goes to `AppData\LocalLow`, because a low-integrity application cannot write to `%TEMP%`.

Risks, to settle early: keyboard focus across two processes (the app already works around the browser stealing
focus), DPI when a per-monitor window sits in a form that is not, and HTML stored in the database, which is injected
unescaped and may use more tags than the templates.

## 7. Seen in MTG Studio while surveying (inferred, not run)

- Rules and Abilities link handling looks inverted against the CEF version: `rules.vcl.form.pas:858`,
  `abilities.vcl.form.pas:877`.
- `res://` images look broken since the CEF handler left the project (`res_scheme_handler.pas` is not in the `.dpr`).

Both matter for step 1 of §3: a screen that looks wrong today is not a reference.
