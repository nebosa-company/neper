# L543 — One kernel per numerical primitive: Cholesky, eigen, SVD, inverse and Kalman defined once

| field | value |
|---|---|
| category | library / Library |
| score | 0.00 of 1 |
| queue position | 409 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-19 from the improvement review (D7718). Acceptance: dense Cholesky, LU, QR, SVD, symmetric and general eigen, matrix inverse and the Kalman predict and update steps each have one implementation, in e.algo.linalg or e.math.filter, that the other modules call; the sparse Cholesky stays separate; a check lists functions named for a primitive outside its home module and fails on a new one; every oracle fixture of a changed caller still passes with its values unchanged. Size L. Checked open: a function named cholesky* is defined in 6 modules (algo/linalg/matrix, algo/linalg/sparse, algo/rand/dist, math/filter, ml/multivariate, robot/map), eigen in 3, kalman* in 3 and svd in 2; these are floors, since generic functions were not matched.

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
