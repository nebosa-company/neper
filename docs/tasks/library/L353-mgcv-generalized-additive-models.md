# L353 — mgcv: generalized additive models

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.34 of 1 |
| queue position | 45 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> WINDOWS COVERAGE 2026-11-23 (D7841): oracle_mgcv_reml2 completed entire on x64-windows - all 106 cases, every chunk exit 0, 934 s - through scripts/run-sliced-fixtures.py with two-case chunks, so this REML golden is verified on Windows instead of timing out. Partial (D7340). The cubic regression spline smooth (bs = cr): mgcv's place.knots, the basis matrix and the scaled penalty equal smoothCon on Windows (oracle_mgcv_cr, 4605 values; Linux pending). The sum-to-zero constraint absorbed as gam does (Householder, R's signs) equals smoothCon too (9383 values in all). The P-spline smooth (bs = ps: knots, B-spline basis of any order, difference penalty, scaled) equals smoothCon (oracle_mgcv_ps, 5944 values). Gaussian gam with one cr or ps smooth and a given smoothing parameter: coefficients, fitted values, edf, scale and GCV score equal gam (oracle_mgcv_gam, 850 values). GCV selection of the smoothing parameter (score to 1e-7, fits to 1e-3, the optimiser tolerance of gam; oracle_mgcv_gcv, 154 values). REML selection too (oracle_mgcv_reml, 133 values). Two additive smooths with given smoothing parameters equal gam (oracle_mgcv_add, 351 values). predict.gam with se.fit inside the knot range equals gam (oracle_mgcv_predict, 300 values). summary.gam's parametric table, scale, r.sq and dev.expl equal gam (oracle_mgcv_summary, 96 values). Open: the smooth-term significance test, ML selection (the score formula is not pinned down, see the decision log), GCV selection of two smoothing parameters equals gam's best score (oracle_mgcv_gcv2, 91 values; gam's own optimiser stopped at a worse score once in eight). The thin-plate regression spline (bs = tp, mgcv's order: eigen of the full E, k largest, constraint absorbed) with GCV selection equals gam on Windows (oracle_mgcv_tp, 109 values; gam stopped at a worse score once in ten). REML selection of two smoothing parameters (cr + ps) equals gam's total edf and fits (oracle_mgcv_reml2, 106 values; the score is not compared, gam stops at a score tolerance). Open: tensor smooths (te), penalised IRLS fitting, GCV and REML smoothing-parameter selection, gam, predict, summary and anova. Was: Open (CRAN rank 239). Very large (about 90k lines upstream); ask the user whether it is still relevant before starting. Acceptance, equal to mgcv: gam with tp, cr, ps, cc and te and ti smooths, REML, ML and GCV smoothing selection, families, predict, summary tests, gam.check and gamm.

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
