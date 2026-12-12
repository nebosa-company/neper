# L368 — fixest: high-dimensional fixed-effects estimation

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.50 of 1 |
| queue position | 36 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 41f86e864; Windows fixtures pass, score from the agent report): The branch worktree-wf_be05e973-86c-10 was based on an old history, and a git merge conflicted across thousands of files. I reset this worktree to master and copied the fixest files from that branch instead: lib/e/algo/stat/fixestpkg.e, scripts/r_oracle/groups/fixest.R, tests/oracle/fixest.json and the oracle_fixest fixture main.e. tests/selfhost/extra-fixtures.txt already lists oracle_fixest on master. The oracle_fixest fixture passes on x64-windows. Every item in the Acceptance text has a case in the oracle: feols, fepois, feglm and femlm with multiple fixed effects, IV, clustered, two-way,  Remaining: (1) Linux closed 2026-11-22: oracle_fixest runs on x64-linux under WSL Ubuntu-24.04 via the stage-1 `build/linux/neper-try` and exits 0 | (2) femlm is checked at rel 1e-6, not 1e-9. R's optimiser tolerance forces this; matching it exactly would mean porting R's femlm optimiser path. Negative-binomial femlm (theta estimation) is no | (3) feglm covers only binomial/logit and Poisson; probit, Gamma, gaussian, and quasi families are not implemented. Twoway-clustered GLM variance is not in the oracle because fixest gives non-PSD | (4) No step-halving in the IRLS iteration, no collinear-variable removal (rank-deficient designs return Singular), no weights or offsets. sunab assumes a full-rank design with a never-treated co | (5) Skipped as outside the Acceptance list: varying slopes, fixef() estimates as a returned result, first-stage F / Sargan / Wu-Hausman statistics, IV with GLM, Wald with arbitrary restrictions 

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Code anchors

Files that mention each identifier from the evidence, with hit counts (`git grep -n -F IDENT FILE` to jump). † = over 40 KB, read by region; ‡ = over 120 KB, never read whole.

- `build/linux/neper-try`: `benchmarks/scale/profile.sh`×2, `scripts/check-fixture.sh`×1, `scripts/neper`×1, `scripts/run-sliced-fixtures.py`×1, `scripts/wasm-compiler.sh`×1, `scripts/wasm-sweep.sh`×1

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
