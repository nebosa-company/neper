# L369 — plm and AER: panel data and applied econometrics

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.50 of 1 |
| queue position | 37 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 41f86e864; Windows fixtures pass, score from the agent report): The worktree HEAD was behind master, so I reset it to master and then merged worktree-wf_be05e973-86c-21. The merge was clean. Because the worktree was reset to master first, the earlier plm_panel, plm_pgmm, aer and aer_tobit work is already in this branch. oracle_plm_panel passes on Windows with these additions: - pdwtest p-value: ported lmtest's pan.f (Farebrother AS 153, with the 1996 fix) as `pan` in plmpanel.e. `pdwtest_p` takes the n - k leading eigenvalues of M*A for n < 100. For n >= 100 it uses carlmtest's `dw_approx`, which is R's normal approximation. It falls back to the approximat Remaining: (1) Linux closed 2026-11-22 and the administrative gap removed: oracle_plm, oracle_plm_panel, oracle_plm_pgmm, oracle_aer and oracle_aer_tobit all run on x64-linux under WSL Ubuntu-24.04 via the stage-1 `build/linux/neper-try` and exit 0, and the row carries the 0.5 score the agent report set, so nothing was left for a caller to rescore | (2) Two-way effects (effect=twoways) are not implemented in plm_panel; only individual and time effects are. Not required by the Acceptance list. | (3) Tobit still equals R only at 1e-8 relative, not 1e-9. Exact agreement needs a port of survreg's Newton path and start values. Not attempted. | (4) pgmm: the generalised-inverse fallback for singular A1/A2 is not ported (the call returns an error); lost.ts above 2 for the system estimator, instrument lags reaching before period 1, and m | (5) Linux runs of oracle_plm_pgmm, oracle_plm_panel, oracle_aer and oracle_aer_tobit are still pending; only Windows was run. | (6) plm_pgmm.json is 1.67 MB, above the ~1.5 MB guideline (N=32 or 36 makes R's m-test denominator negative).

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Code anchors

Files that mention each identifier from the evidence, with hit counts (`git grep -n -F IDENT FILE` to jump). † = over 40 KB, read by region; ‡ = over 120 KB, never read whole.

- `pdwtest_p`: `lib/e/algo/stat/plmpanel.e`×1†
- `dw_approx`: `lib/e/algo/stat/plmpanel.e`×2†, `lib/e/algo/stat/carlmtest.e`×1†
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
