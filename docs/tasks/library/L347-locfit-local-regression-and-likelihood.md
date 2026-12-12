# L347 — locfit: local regression and likelihood

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.85 of 1 |
| queue position | 11 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 41f86e864; Windows fixtures pass, score from the agent report): Reset to master (the old HEAD lacked the CRAN oracle tree), then merged worktree-wf_be05e973-86c-30 cleanly with no conflicts in extra-fixtures.txt. oracle_locfit and oracle_locfit_band both pass on Windows after the merge. I rewrote the L347 queue evidence and set the score to 0.85, then ran render_progress.py and render_tasks.py. I committed docs/progress.html, docs/work-queue.json, docs/work-evidence.md and docs/charts.html. I reverted the untracked churn from render_tasks. The evidence now states one predictor only, so the unchecked d>=2 critical values are not claimed. I did not port or a Remaining: (1) Family coverage is incomplete: the density, rate and hazard families (dens_odi.c, Dawson function) are not ported and have no oracle case, yet locfit's flagship density fit locfit(~x) falls  | (2) The quasi huber/cauchy fits lack gcv/cp/aic summaries because the global robust scale (rsc) is not ported; port rsc and add summary oracle cases (lk, df0, df1, rv, gcv, cp, aic) for those fa | (3) Only one predictor is verified, with no multi-predictor (d>=2) fit, predict, crit or scb case in any oracle JSON; either add d=2 cases or narrow the Acceptance text to one predictor. | (4) Density, rate and hazard families are not ported (dens_odi.c, Dawson function, ptail, mut_pnorm, density.c). L347 cannot be marked complete if these count as 'others' in the Acceptance list. | (5) Quasi huber and cauchy summaries (lk, df0, df1, rv, gcv, cp, aic) are not compared, because the global robust scale rsc is not ported. | (6) Several predictors are unsupported, so d>=2 crit/scb values are untested. This is outside the Acceptance list.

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
