# G002 — e.data.tableview sort: key derivation, stable radix, multi-key, comparer slow path

| field | value |
|---|---|
| category | library / Library |
| score | 0.60 of 1 |
| queue position | 177 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Proposed by docs/grid.md section 9 (MTG Studio v3 migration grid, 150k records, DevExpress TcxGrid parity; measured Delphi baselines in section 6.1). Design: grid.md section 5, mapping and acceptance rows: section 7. Acceptance: stable tie-break by row; null first; case-insensitive parity; ≤ budget at 150k (cachegrind). PART (D3906): lib/e/data/tableview.e: View over an e.data.table, stable LSD multi-key sort (numeric/bool/dict-rank/heap-string-rank keys, key function, comparer slow path, nulls first asc / last desc, row tie-break); tests/selfhost/fixtures/link/data_tableview: 22 sorts over 150,000 rows each checked against an independent reference ordering, mutation-checked; measured 8 ms (rarity) to 92 ms (35k-entry dictionary), heap-string rank build 644 ms then 16 ms cached. NOT DONE: the parallel driver, cachegrind budget check, Date/Enum kinds, single-row repositioning, a Linux run.

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Existing fixtures

- `tests/selfhost/fixtures/link/data_tableview`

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
