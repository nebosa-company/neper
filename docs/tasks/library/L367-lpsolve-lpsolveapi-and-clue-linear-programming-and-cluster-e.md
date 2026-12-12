# L367 — lpSolve, lpSolveAPI and clue: linear programming and cluster ensembles

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.80 of 1 |
| queue position | 15 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 9e1b3e122; Windows fixtures pass, score from agent reports not re-audited): Merged worktree-wf_3d9b6b36-bf7-37 (conflicts only in unrelated files layout.e and HANDOVER-BROWSER.md; kept master's side; extra-fixtures.txt auto-merged with oracle_clue_ultra and oracle_lpsolve_sensint registered). Re-ran oracle_lpsolve_sensint and oracle_clue_gv3 after merge: both pass on x64-windows. New: (1) clue GV3 gap closed. The 1.2e-9 CG difference was in the shaken start of the second run: cluegv3.e computed sd(m) with plain double sums, while R's var() accumulates in long double. It now uses armld.var_ld. The oracle_clue_gv3 consensus cases pass at rel 1e-12 / abs 1e-12 (was 1e-8) Remaining: (1) lp.assign with compute.sens=TRUE has no oracle case (lpsolve_more.R covers compute.sens only for lp.transport); add one that matches R's reshaped, truncated sensitivity vector. | (2) Sensitivity for equality rows and degenerate programs is not checked against lpSolve; lpsolve_sens.R covers only bounded non-degenerate programs with all-<= max or all->= min rows, so add equality-row | (3) IP/binary sensitivity (oracle_lpsolve_sensint) uses <= rows only and checks only duals and objval. Add duals.from/to and sens.coef.from/to, plus >= rows and min binary programs. Changing the >= row si | (4) lpSolveAPI make.lp coverage lacks oracle cases for get.basis, set.basis, guess.basis, get.sensitivity.objex, get.constr.value, get.row, get.column and lp.control options beyond sense; integer and bina | (5) clue cl_consensus on hierarchies with euclidean and manhattan (HE/SM/HM ultrametric and additive-tree) has no oracle case; port clue's ultrametric SUMT and add one. | (6) Acceptance names cl_membership; no clue oracle fixture visibly targets it, so add an oracle case for cl_membership. | (7) lp.assign(compute.sens=TRUE): no oracle case. Constraint duals, ranges and coefficient ranges depend on lp_solve's pivot path on a degenerate LP, and R's basis padding differs between programs with th | (8) lp IP and binary sensitivity: integer or binary variable own-value ranges (duals.from/to at index > m), all-integer programs with a nonbasic positive integer variable, min binary programs with an equa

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
