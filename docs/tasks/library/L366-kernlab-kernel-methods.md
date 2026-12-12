# L366 — kernlab: kernel methods

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 27 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 41f86e864; Windows fixtures pass, score from the agent report): Base: the worktree's own base had no oracle infrastructure, so I reset it onto worktree-wf_be05e973-86c-14 (the earlier kernlab work); extra-fixtures.txt needed no merge. On Windows 13 kernlab fixtures pass (oracle_kernlab, svm, bsvm, qp, mmd, gp, ml, specc, class, sig, cv, gpc, cvgp); the full suites were not run. Equal to R now. Tolerance is rel 1e-9, abs 1e-11 unless stated; integers are exact; seeded draws follow R's stream. - ksvm C-bsvc (kernlabbsvm: Solver_B with TRON, Solver_B_linear for vanilladot, one-against-one voting): equal for every kernel except one 4-class vanilladot fit (see  Remaining: (1) Acceptance says ksvm eps-bsvr 'with every kernel', but kernlabbsvm.R's eps-bsvr loop uses kinds c(1,2,3,5,7,8) and has no vanilladot (ktype 0) or besseldot (ktype 6) case; add those two kern | (2) Stringdot kernels and ksvm on string data are not tested by any oracle case (kernlab.json 'kmat' covers only vector kernels plus Bessel); the item evidence still lists string kernels as open | (3) Multi-class C-svc/nu-svc with probability outputs (kernlabclass.R) uses kernels 0,1,2,3,5,7 only, so besseldot and splinedot are not covered there; add kinds 6 and 8 to the multi-class proba | (4) One C-bsvc vanilladot 4-class fit (n==48) is skipped in kernlabbsvm.R because the port reaches objective -23.65 vs kernlab -22.04 (uninitialised old_working_set); this is an acknowledged mis | (6) ksvm C-bsvc with vanilladot (Solver_B_linear), one 4-class fit (48 rows, 4 features): the sixth pair stops at objective -22.04 in kernlab where the port reaches -23.65; the other five pairs 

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
