# L489 — osqp and clarabel: quadratic and conic solvers

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.80 of 1 |
| queue position | 16 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 731d89a22; Windows fixtures pass, score from the agent report): Reset to current master (a89a5fe00) and cherry-picked the two earlier commits from worktree-wf_04691a93-1f6-5. A merge of that branch was aborted because its base is stale and it deletes unrelated docs. In the cherry-pick, the new osqppkg port replaces master's older D6643 version. Fixtures oracle_osqp and oracle_clarabel both pass on x64-windows with the existing tolerances; no code or tolerance was changed this round. osqp (lib/e/algo/stat/osqppkg.e): step-for-step OSQP 1.0.0 port with scaling, iteration-based adaptive rho, polish, certificates, warm start and data updates. Values agree with Remaining: (1) clarabel: iteration counts and near-boundary rounding do not match, because the port is not Clarabel's homogeneous-embedding interior-point algorithm. Fixing this needs a full port of that a | (2) clarabel: x, s and objective agree only at 1e-6 (1e-5 on status 5) against the 1e-9 target; the port itself is accurate to about 1e-10, so the limit is on the clarabel side. | (3) clarabel: primal infeasibility certificates for exponential and power cone programs are not detected, so no oracle case covers them. | (4) osqp: values at 5e-8 / 2e-8 and residuals at 1e-6 / 5e-9 instead of 1e-9. Matching exactly needs QDLDL with the AMD ordering. | (5) osqp: no oracle case reaches status_polish 2 or -1, or non-convex status 9. | (6) Linux closed 2026-11-22: oracle_osqp (1 s) and oracle_clarabel (2 s) both run on x64-linux under WSL Ubuntu-24.04 via the stage-1 build/linux/neper-try and exit 0.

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
