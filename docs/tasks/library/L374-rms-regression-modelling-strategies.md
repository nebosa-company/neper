# L374 — rms: regression modelling strategies

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.20 of 1 |
| queue position | 50 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (D6629). e.algo.stat.rmspkg equals rms on Windows: rcspline.eval restricted cubic spline basis with explicit knots (norm 2), ols (coefficients, standard errors, R2, sigma) and unpenalised binary lrm (coefficients, LR chi-square, C, Dxy, Nagelkerke R2, Brier) with a spline term plus a linear covariate (oracle_rms, 264 values; Linux pending). Open: datadist knot placement, penalised and ordinal lrm, cph and psm, validate and calibrate, anova, Predict, robust covariance, other bases (pol, lsp). Was: Open (CRAN rank 395). Large. Needs L305 and L311. Acceptance, equal to rms: lrm, orm, ols and cph with rcs, pol and strat terms, summary and anova, contrast, validate and calibrate under set.seed, predict, Predict and nomogram data, bootcov, robcov.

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
