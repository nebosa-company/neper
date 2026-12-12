# L365 — ks: multivariate kernel density estimation

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 24 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 41f86e864; Windows fixtures pass, score from the agent report): Branch is the earlier ks work (worktree-wf_be05e973-86c-26, all 16 ks commits) plus one new commit. The master merge was unusable (master lacks ~600 lib files and untracked generate.R/oracle.e), so I reset to the -26 head instead. New oracle_ksndtest passes (78 cases, rel 1e-9, abs 1e-13): kde.test in 3-d with H given and var.fhat default (Hns order-1 gradient grid 51^3 interpolated at the mean), 3-d with var.fhat given, and 4-d with var.fhat given (R's kdde errors above 3-d, so 4-d needs var.fhat given: R-side limit). rkde in 3-d and 4-d under set.seed (equal weights, rmvnorm(I) %*% sqrt(H))  Remaining: (1) Binned 1-d hscv carries rel 1e-2 (needs bit-exact port of R's fft/Singleton); 2-d Hscv 1e-6, Hscv d=3..4 1e-6 (BFGS path), Hpi.diag d=3 nstage 2 n=56 3e-2, Hpi 3e-2 case in kspi.R: not tight | (3) kde.test 4-d with default var.fhat is impossible in R (kdde needs eval.points above 3-d); 3-d/4-d default Hpi.kfe bandwidths in kde.test not covered | (4) ksupp hull vertices not compared (2-d chull only count and area; d>=3 convhulln not ported) | (5) Not covered: binned selectors above 500 observations, Hlscv/Hscv binned and binned Hpi in 3-4 d, amse/unconstr/dunconstr pilots, deriv.order above 0, kde weights/positive support/non-linear  | (6) Linux run 2026-11-22 (WSL Ubuntu-24.04, stage-1 build/linux/neper-try) over the 21 ks fixtures: twelve pass - oracle_ks (3 s), ks1d (34 s), ks2dkde (33 s), ks2dsupp (9 s), ks2dtest (76 s), ksamples (3 s), ksamples_ci (32 s), ksamples_sim (8 s), ksamples_steel (8 s), ksroc (22 s), kssmooth (2 s) and kstseries (1 s) - and nine exceed a 90 s per-fixture timeout (ks2d, ks2ddiag, ks2dscv, kscurv, kslocal, kslscv, ksnd, ksndtest, kspi). The nine are runtime, not correctness: they pass on x64-windows, so they are known-slow on Linux in the same way oracle_ghyp2 and oracle_ordinal3 are (D7804), and need longer runs or a split rather than a code change; no full suite run has been attempted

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
