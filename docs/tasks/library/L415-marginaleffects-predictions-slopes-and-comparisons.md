# L415 — marginaleffects: predictions, slopes and comparisons

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 25 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged b1d65869c; Windows fixtures pass, score from the agent report): Branch was behind master: reset to master, then merged worktree-wf_ec4afcb0-368-22 (clean, no conflicts); oracle_margeff still passes. New in lib/e/algo/stat/margeff.e: mm_design (five model matrices: ~x+w, ~f+x, ~f*x, ~x+I(x^2)+f, ~x*w+f) with treatment, sum and Helmert coding; glm_pair (average of any counterfactual pair of model matrices with a row mask for by=, difference/ratio/lnratio/lift/prediction, delta-method se, gradient out); hyp_weights (~pairwise, ~revpairwise, ~sequential, ~reference, with marginaleffects 1.0.0 row order and signs); hyp_est (hypotheses over estimates); lin_joint Remaining: (1) Linux closed 2026-11-22: oracle_margeff runs on x64-linux under WSL Ubuntu-24.04 via the stage-1 `build/linux/neper-try` and exits 0 | (2) Not covered: negative binomial, ordinal, multinomial, mixed and survival families (outside the Acceptance 'lm, glm and the families already fitted'); Gamma inverse is covered by the older or | (3) Not covered: poly() factor coding (contr.poly); designs are the five fixed model shapes in mm_design, not a general formula parser. | (4) Conditional effects as plot_predictions/plot_slopes curves over datagrid() grids are only covered through glm_pred (mpred) and glm_margin (mtab) rows and by= groups, not as a dedicated grid 

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Code anchors

Files that mention each identifier from the evidence, with hit counts (`git grep -n -F IDENT FILE` to jump). † = over 40 KB, read by region; ‡ = over 120 KB, never read whole.

- `build/linux/neper-try`: `benchmarks/scale/profile.sh`×2, `scripts/check-fixture.sh`×1, `scripts/neper`×1, `scripts/run-sliced-fixtures.py`×1, `scripts/wasm-compiler.sh`×1, `scripts/wasm-sweep.sh`×1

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
