# L490 — timereg: Aalen additive and Cox-Aalen hazard models

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 29 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 731d89a22; Windows fixtures pass, score from the agent report): The branch now holds the earlier round's timereg work (HEAD cef4de921). A `git merge` of worktree-wf_04691a93-1f6-10 failed because this worktree began on an unrelated lineage, not master. Branch -10 is master plus the timereg commits, so I ran `git reset --hard worktree-wf_04691a93-1f6-10`; nothing of mine was lost. I wrote no new code and made no new commits. extra-fixtures.txt already lists the four fixtures once each, so there was nothing to dedupe. Linux gap closed: oracle_timereg, oracle_timereg_coxaalen, oracle_timereg_propexcess and oracle_timereg_comprisk now pass on both platforms. - Remaining: (1) comp.risk: const() semi-parametric terms (the itfitsemi path) are not covered | (2) comp.risk: conservative = 0 censoring-variance terms, left truncation, cens.model other than KM, weights, and estimators 2 to 4 are not covered | (3) aalen: semi-parametric constant effects via semiaalen, weights, tied event times (R breaks ties with runif) and non-default clusters are not ported | (4) aalen_tests: needs at least p+1 subjects at risk through every kept event time; R's pseudo-inverse past that point is not ported | (5) cox.aalen: ties, left truncation, strata, offsets, weights, propodds, caseweight, multiple clusters per subject, more than 99 event times and a non-diagonal X'X with px > 1 are not ported | (6) prop.excess: the 50 simulated score processes (simScoreProp) and the goodness-of-fit test are not ported; the singular-inverse cutoff (rcond below 1e-7) uses the exact 1-norm condition numbe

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
