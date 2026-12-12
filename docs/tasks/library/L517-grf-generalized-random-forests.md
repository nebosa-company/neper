# L517 — grf: generalized random forests

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.88 of 1 |
| queue position | 9 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 6ddc62d0b; fixtures pass on Windows, Linux pending): The branch holds the earlier round-1 work plus one new commit (3d35bc1c4) and its oracle_grf fixture passes on Windows. The earlier work is branch ...-20 (Eigen-order local linear split, multi-arm relabelling, weight-penalty cases at lambda 0.3, 0.8, 2 and 5). The new commit makes the multi-arm predict path invert with pplu_inverse, the PartialPivLU port, in place of the Gauss-Jordan lu_inverse, which is deleted. Everything oracle_grf checks, including multi-arm predictions, is compared to R elementwise at relative 1e-9 and absolute 1e-10, and that holds with the new inverse. The branch is not a merge of ...-20: this worktree's history had diverged from master (76 commits ahead, 2049 behind) Remaining: (1) Linux run of oracle_grf is deferred to the bulk Linux batch, per the project rule. | (2) pplu_inverse does not model Eigen's panels of 4 in its triangular solves. Exact order is therefore only claimed for 4 or fewer treatment columns (5 or fewer arms), which covers every oracle case. The  | (3) L517 has no acceptance field on this master, so I could not check an acceptance list. I did not re-verify the evidence text and left the queue score and docs alone, as instructed. | (4) Skipped as outside the acceptance list: missing values in X, tune.parameters, fast.logrank, causal survival, merge_forests.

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
