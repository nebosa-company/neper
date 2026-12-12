# L488 — drc: dose-response models

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.50 of 1 |
| queue position | 35 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 686357d41; Windows fixtures pass, score from the agent report): The earlier branch worktree-wf_d8339e9a-9e9-15 was already contained in this branch, so the merge was a no-op. Added the Cedergreen U-shaped family UCRS.5a (kind 6 in lib/e/algo/stat/drc.e). Neper now has the model function, drc's start values (identical to drc's ssfct, checked in R), fit, ED and EDcomp selectivity for it. drc's UCRS.4a and UCRS.4c fail inside drm itself because their ssfct returns the wrong length, so only UCRS.5a can be compared. oracle_drc passes on Windows after regeneration (2681 cases, 1.8 MB, committed). New cases: two single-curve UCRS.5a fits at 1e-9 (parameters, logL Remaining: (1) Robust fits for trimmed, tukey, winsor, lms and lts are still compared only at R's optimum (criterion, scale, residual variance, Hessian se); Neper's own BFGS coefficients and fitted values  | (2) Loosened tolerances remain: se, covariance, compParm/selectivity t and p, ED intervals and robust-case se at 1e-5 (finite-difference optHess); mselect lack of fit at 1e-7; UCRS two-curve cas | (3) Absolute-response ED is not implemented (relative only). Skipped as outside the Acceptance list: pmodels shared parameters, lack of fit for several curves, negative-binomial, binomial and ev | (4) Linux closed 2026-11-22: oracle_drc runs on x64-linux under WSL Ubuntu-24.04 via the stage-1 build/linux/neper-try, exit 0 in 198 s. | (5) tests/oracle/drc.json is now 1.8 MB, over the 1.5 MB target. | (6) Datasets needing many BFGS gradients (over 100; over 40 for BC, CRS; over 25 for UCRS; over 60 per mselect model) or with an unidentified parameter are redrawn rather than matched.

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
