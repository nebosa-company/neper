# L393 — ordinal: cumulative link models

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.70 of 1 |
| queue position | 18 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 0de9a3a3a; Windows fixtures pass, score from the agent report): Reset to master (739703fb9) and fast-forward merged worktree-wf_39512f68-14c-18 (6 ordinal commits; no conflicts, extra-fixtures already lists the 4 fixtures). Then: (1) tests/oracle/ordinal.json cut from 7.7 MB to 1.8 MB by rounding covariates and weights to multiples of 1/32 (short exact decimals), n ranges x0.6, and one pr case per fit instead of one per class; ordinal4.json 674 KB, ordinal3 1.3 MB, ordinal2 510 KB. (2) predict (pr) and anova (anst/anp) now run links 0-4 (logit, probit, cloglog, loglog, cauchit), 25 reps each, tolerance rel 1e-9 abs 1e-10. (3) Found a real bug: clm_predict_ Remaining: (1) Loosened tolerances kept (documented, R optimiser path forces them): clmm fitted parameters 5e-5 relative, ranef 1e-3 (abs 1e-6), clmm anova 1e-6; clm flexible-link (Aranda-Ordaz, log-gamma) | (2) No clmm predict case: ordinal exports no predict.clmm, so there is no R value to compare | (3) scale (sc*), nominal (nm*), symmetric (sy*), equidistant (eq*) and weighted (w*) cases still run links 0-2 only (not extended to loglog/cauchit; the predict/anova request was met) | (4) Linux runs 2026-11-22 (WSL Ubuntu-24.04, stage-1 build/linux/neper-try): oracle_ordinal (20 s), oracle_ordinal2 (21 s) and oracle_ordinal4 (11 s) pass; oracle_ordinal3 was killed at a 300 s timeout, so it is a known-slow fixture on Linux rather than a missing run and needs its own longer run or a split | (5) Out of Acceptance scope, not started: clmm with weights, several random effects, random slopes, nominal/scale effects, flexible links, nAGQ other than 1, 5, 10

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
