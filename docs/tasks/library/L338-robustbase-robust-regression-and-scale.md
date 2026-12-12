# L338 — robustbase: robust regression and scale

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.85 of 1 |
| queue position | 10 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 686357d41; Windows fixtures pass, score from the agent report): The branch worktree-wf_d8339e9a-9e9-10 was already merged, so there was nothing to merge. Every Acceptance entry now has a passing oracle fixture, but nlrob's exp-based models are still checked at 1e-4. I made no edits to docs/ or the queue. Passing oracle fixtures (the new ones fail when the code is mutated, which I checked for lmrob): - **ltsReg, new, 1e-9 relative:** raw and reweighted coefficients, raw and reweighted scale, crit, rsquared, quan, raw weights, lts weights, reweighted residuals and the `best` subset indices (exact integers), over 470 cases. This ports rfltsreg.f literally: rf Remaining: (2) nlrob exp-based models (a*exp(b*x), a+b*exp(-c*x)) were re-timed on 2026-11-22 after exp became correctly rounded (D7788): at 1e-4 they pass, at 1e-7 twelve of 1126 cases fail, at 1e-6 two, and at 1e-5 none, so the tolerance is now 1e-5 rather than 1e-4. The residual is the forward-difference gradient (step 1.5e-8) amplifying last-bit differences in exp, which stays true whatever the runtime side does - the exp-free models 2 and 4 still agree at 1e-9. | (3) ltsReg gaps: alpha = 1, the univariate location case, adjust = TRUE (intercept adjustment), the partitioned algorithm for n >= 600, and the mcd = TRUE robust distances (RD) are not ported; t | (4) lmrob gaps: only the 'MM' (bisquare) and 'SMDM' (lqq) defaults are covered. Not ported: other psi functions, large-n fast S, the M-S estimator, k.fast.s or best.r.s variants, covariance (.vc | (5) glmrob beyond Mqle for binomial and poisson with weights.on.x none and hat (no Gaussian, Gamma, robCov, covMcd, BY, WBY, MT or offsets); nlrob methods MM, tau, CM, mtl, bounds and user formu | (6) covMcd p>=2 still lacks the partitioned algorithm (n >= 600), nsamp 'best' and 'exact', the exact-fit and singular paths, and the tabulated tiny-n factors. Its Mahalanobis step still uses Ga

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
