# L545 — Scope decision: a PDE and finite-element kernel and a quantum state-vector simulator

| field | value |
|---|---|
| category | library / Library |
| score | 0.00 of 1 |
| queue position | 416 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-19 from the improvement review (D7718). Acceptance: one decision row for each of the two; if in scope, rows are opened (finite-element assembly for Poisson and linear elasticity on triangle and tetrahedral meshes equal to scikit-fem, finite differences for heat and wave equations; a state-vector simulator with a gate set and measurement equal to Qiskit Aer, running the algorithms docs/algos.md section 16 skips), and if out of scope the reason is recorded and docs/algos.md keeps its skips. Size S for the decision. Checked open: docs/algos.md marks FEM, FDTD and lattice Boltzmann as domain simulation outside a general library and 24 quantum entries as needing hardware or a simulator; D7717 left both undecided.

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
