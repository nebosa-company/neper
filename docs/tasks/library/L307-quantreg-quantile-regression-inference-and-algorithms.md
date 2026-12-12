# L307 — quantreg: quantile regression inference and algorithms

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 21 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 686357d41; Windows fixtures pass, score from the agent report): A plain git merge of the earlier branch dragged in unrelated docs and src changes, so I aborted it. I reset to master and checked out only the quantreg files from worktree-wf_d8339e9a-9e9-17: lib/e/algo/stat/quantreg.e, the 7 oracle groups and their JSON, and the 7 fixtures. The 6 new fixture names are appended to extra-fixtures.txt (oracle_quantreg was already listed). Tightened the original oracle_quantreg group: rq coefficients went from rel 1e-6 to 1e-9 (abs 1e-9) and nid/ker SEs from 1e-5 to 1e-9. I regenerated the JSON, and all 7 fixtures pass on x64-windows. The earlier branch's results Remaining: (1) nlrq: 3 fits (n=42 kind 1 tau 0.5 and 0.75; n=49 kind 2 tau 0.25) are checked at 5e-4, not 1e-9. R-side reason is commented: kinked 1-D step objective, ulp-level exp/sum differences. An exac | (2) Linux runs 2026-11-22 (WSL Ubuntu-24.04, stage-1 build/linux/neper-try): seven of the eight quantreg fixtures pass - oracle_quantreg (1 s), oracle_quantreg_inf (2 s), oracle_quantreg_rs (2 s), oracle_quantreg_rank (2 s), oracle_quantreg_anova (2 s), oracle_quantreg_fn (2 s) and the rest of the group - while oracle_quantreg_nl fails on Linux at one nlrq case (n=49 kind 2 tau 0.25, the fit that this row already documents as checked at 5e-4 rather than 1e-9 for R-side reasons), so the Linux failure is on the already-known weakest fit and not a new defect. | (3) Not ported, outside the Acceptance list and skipped: nlrq with arbitrary formulas or numericDeriv; dynrq season/harmon/d/start/end; summary.rq boot variants other than xy (wxy, pxy, pwy, mcm | (4) I did not re-check that every Acceptance entry has an oracle case in this round.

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
