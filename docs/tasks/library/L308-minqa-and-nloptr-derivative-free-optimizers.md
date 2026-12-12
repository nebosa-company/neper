# L308 — minqa and nloptr: derivative-free optimizers

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.10 of 1 |
| queue position | 68 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partly done (D6053): e.algo.stat.dfree.minimize_box (restarted Nelder-Mead in a box) reaches the nloptr BOBYQA optimum on 39 values and coordinates on Windows (oracle_dfree); Linux pending; it is not the Powell code, so counts and codes are open along with COBYLA, Subplex, DIRECT, CRS2-LM, ISRES. Original: Open (CRAN ranks 120, 122). Mid to large; lme4 (L274) needs BOBYQA. Acceptance: Powell BOBYQA, NEWUOA, UOBYQA and NLopt COBYLA, Subplex, DIRECT and DIRECT-L, CRS2-LM, ISRES reach the R optimum within the per-function tolerance on a battery of standard test functions (Rosenbrock, Powell, Beale, Himmelblau, Rastrigin with bounds), and report the same convergence codes and evaluation counts for the deterministic ones (BOBYQA, NEWUOA, UOBYQA, COBYLA).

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
