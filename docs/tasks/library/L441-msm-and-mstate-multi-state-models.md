# L441 — msm and mstate: multi-state models

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.35 of 1 |
| queue position | 44 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (D7352). mstate probtrans forward without variance (the Aalen-Johansen product of I + dA after predt) equals R on Windows (oracle_mstate, 496 values, hand-built msfit; Linux pending). msprep (the long format of acyclic multi-state data from time and status matrices, one subject at a time through the engine's rule: smallest status-1 time, censored when none) equals R (oracle_mstate_msprep). msfit for the covariate-free model (Nelson-Aalen per transition at the unique event times plus the largest follow-up time, as coxph and survfit give) equals R (oracle_mstate_msfit). probtrans direction = fixedhorizon without variance equals R (oracle_mstate_fixed). Open: msm, the variance forms, msfit with covariates, keep and start arguments, the variance and fixedhorizon forms, competing-risks utilities. Was: Open (CRAN ranks 642, 679). Large. Needs L311. Acceptance, equal to R: msm for continuous-time Markov models with misclassification and hidden Markov outcomes, pmatrix.msm, qmatrix.msm, sojourn times, covariate effects, pearson.msm; mstate msprep, msfit, probtrans, and the competing-risks utilities.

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
