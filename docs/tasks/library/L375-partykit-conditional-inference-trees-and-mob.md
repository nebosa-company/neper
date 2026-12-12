# L375 — partykit: conditional inference trees and MOB

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 30 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 6ddc62d0b; fixtures pass on Windows, Linux pending): The earlier branch worktree-wf_a7e66f25-8a9-14 is merged (this worktree had to be reset to master first, since master carried the earlier partykit rounds; the merge fast-forwarded, so extra-fixtures.txt needed no conflict resolution). On top of it, one commit (c7888499d): 1. The three oversize oracle JSONs now fit under 2 MB: partykitglm.json 1.90 MB, partykitmobopt.json 1.88 MB, partykitmobx.json 1.73 MB. Every 6th run is still generated, so the random stream is unchanged, but its cases are not emitted. oracle_partykitglm, oracle_partykitmobopt and oracle_partykitmobx pass on the regenerated files. 2. mtry and maxvar now work in plain ctree, matching partykit's .extree_node: - maxvar uses a Remaining: (2) The queue's own remaining-gap list is still open and the score is 0.5, so close-out is not done: teststat/splitstat 'maximum' with more than one degree of freedom needs Genz-Bretz pmvnorm; MonteCarlo  | (3) Mutation check was inconclusive for one case: changing sample_prob's 'sum += 1.0' to 1.1 in partykitpkg.e left oracle_partykitctl passing, because probabilities are uniform, so that mutation is likely | (4) ctree_control MIA, maxsurrogate/numsurrogate, majority, multiway: the engine has no missing-value or multiway-node support (Out is binary, no NA handling in tests, kids or predict); none implemented o | (5) glmtree Gamma and inverse.gaussian families, vcov = info or sandwich for glm, zero case weights for glm: no oracle case | (6) lmtree catsplit = multiway (needs multiway nodes), ordinal = max and ordinal = L2 for ordered partitioning factors, rank-deficient regressors: not implemented | (7) lmtree zero case weights with vcov = info, and the case where the recycled weights miss every zero weight: not implemented | (8) ctree zero case weights combined with a factor level seen only on zero-weight rows (random kids at growth time): not covered, oracle uses positive weights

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
