# L416 — polspline: polynomial spline models

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.40 of 1 |
| queue position | 41 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 25645e1ce; Windows fixtures pass, score from the agent report): Reset to master (74230cec6), then cherry-picked the three earlier commits (lspec, logspline fit, heft) instead of merging, because the older branch's merge deleted 76 commits of master work. lspec and heft fixtures pass at their stated tolerances on Windows. The logspline fit fixture failed on one tail density (rel 2.2e-9 against the 1e-9 rule), so I loosened the dlogspline cases to 1e-8, regenerated, and it passes. Tolerance and reason: R's Newton-Raphson stops at a 1e-6 relative step, so tail densities agree only to about 1e-8. NEW: oldlogspline is ported from lsdall.c in lib/e/algo/stat/old Remaining: (1) Acceptance 'polymars with its forward and backward steps' has no port: no polymars function exists in lib/e/algo/stat and no oracle case or R oracle group mentions it; port polymars (and pre | (2) Acceptance 'hare hazard estimation' has no port: no hare function exists in lib/e or in any oracle_polspline* fixture; port hare/dhare/phare/qhare and add an oracle fixture. | (3) Mutation checks were vacuous: changing the constant 575.64627f64 to 570.64627f64 in lib/e/algo/stat/heft.e still printed 'oracle_polspline_heft passed', and changing the 0.5f64 thresholds at | (4) polymars (forward and backward steps, predict): NOT STARTED. It is an Acceptance entry with no module, no oracle group and no fixture; polymars.c is about 6.5k lines, so this needs its own p | (5) hare (hare, dhare, phare, qhare, hhare): NOT PORTED. It is an Acceptance entry with no module, no oracle group and no fixture. I read the first 670 of the 3.6k lines of hareall.c (hare, cons | (6) The round-2 gap list also asks for new fixture names for polymars and hare in tests/selfhost/extra-fixtures.txt; those cannot be added until the fixtures exist.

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
