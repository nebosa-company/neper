# L377 — xgboost: gradient-boosted trees

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.15 of 1 |
| queue position | 63 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (D6632). e.algo.stat.xgboostpkg.boost (reg:squarederror, exact greedy trees with eta, max_depth, lambda, gamma and min_child_weight, no sampling) equals xgboost 3.2 training predictions on Windows to 1e-4 (oracle_xgboost, 40 values; Linux pending). Open: other objectives (logistic, softmax, poisson), hist and approx methods, subsampling and column sampling with the xgboost generator, missing values, constraints, DART and linear boosters, feature importance, cross-validation. Was: Open (CRAN rank 306). Large. e.ml.tree has gradient boosting; verify it first. Acceptance, predictions and importances equal to xgboost for deterministic fits (no subsampling) with tree_method exact and hist, objectives reg:squarederror, binary:logistic, multi:softprob, count:poisson, rank:pairwise, lambda, alpha, gamma, eta, max_depth, min_child_weight, early stopping and the cross-validation helper under set.seed.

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
