# L202 — Build the unbuilt TcxGrid parity grids on e.ui.datagrid (prices, editions, messages, shortcuts, statistics, import)

| field | value |
|---|---|
| category | library / UI |
| score | 0.00 of 1 |
| queue position | 236 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-03 from docs/grid-parity/tcxgrid-plan.md:7 by the single-list audit; not previously a queue row. Acceptance: Each grid marked 'not built' (dbgPrices x2, dbgAbilitiesPreview, dbgEditions, dbgPreview, dbgMessages, gdShortcuts, dbgSelectEdition and the eight statistics grids) exists on e.ui.datagrid with the v3 columns, read-only flags and widths, and is compared against its v3 capture. Size L. Checked open: grep dbgPrices/dbgMessages/gdShortcuts/dbgSelectEdition/dbgProbability in lib and examples: only docs; G011/G012 cover the pool/deck views and the metric ledger, not these grids Handover fold 2026-11-19: D4159/D4160 landed Messages, Shortcuts and Statistics Editions, Advanced, Probability, Mana Slots, Start Hand; remaining: Prices, Abilities, Filter, Import preview, Price dialog, Select Edition, and Statistics tabs Colors, Rarity, Card Type, Mana Analyser, Mana Product, Power Analyser (placeholder "not built yet"); Probability, Mana Slots, Start Hand controls are inert, compute from the deck. Capture Abilities, Price dialog and Import preview from v3 first. Statistics tab partials: tab pictures, rotated bar captions and the Importance icon are not drawn; panel width is 891 (v3 990 x 0.9, horizontal only); Probability, Mana Slots and Start Hand show v3 capture-sample data.

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Verification

- Every named fixture above must keep passing; add one fixture per checklist line (README §Fixture template).
- Both suites: `tests/selfhost/run.ps1` on Windows, `tests/selfhost/run.sh` on Linux through WSL (README §Build and verify).
- `python scripts/render_progress.py` must run clean after the queue edit.

## Session procedure

1. Read `docs/tasks/README.md` once: model limits, repository traps, the build and
   verification commands, the fixture template.
2. Pick **one** line of the remaining checklist above. Do not attempt the whole item.
3. Read the anchors listed here by line range (`git grep -n IDENT FILE`, then
   `sed -n 'A,Bp' FILE`), never a whole file over 120 KB.
4. Write the change, the fixture, and both runner entries (`tests/selfhost/run.ps1`
   and `run.sh`) in the same increment.
5. Build and run both suites (README). A green C-bootstrap build proves nothing on its
   own; the self-hosted stage must build and stage 2 must equal stage 3.
6. Append `## D<n> — <title>` to `docs/decisions.md` for any design choice.
7. Update this item's `score` and `evidence` in `docs/work-queue.json`: append the new sentence to the evidence and keep the `Not yet:` clause truthful. Run `python scripts/render_progress.py` and commit only the touched paths.
