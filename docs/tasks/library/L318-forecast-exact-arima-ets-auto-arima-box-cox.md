# L318 — forecast: exact ARIMA, ETS, auto.arima, Box-Cox

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.40 of 1 |
| queue position | 43 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 080899ea1; Windows fixtures pass, score from the agent report): Branch is master 99b84b853 plus the 10 round-1 commits, cherry-picked instead of merged. A merge of worktree-wf_2a4edd8a-889-14 conflicted in unrelated files, because that branch was cut from an older master. Two new commits follow: 084e11ed0 (bats and tbats) and d18397798 (tolerance and Arima start changes). tbats and bats now have a port and an R forecast oracle group, in lib/e/algo/stat/batsfit.e. oracle_batsfit passes all 1205 cases on Windows in about 10 s. - Fit coverage: Box-Cox with Guerrero lambda, trend, damped trend, several periods (BATS mask/GCD seed cut), TBATS harmonic search (i Remaining: (1) Linux closed 2026-11-22: oracle_batsfit, oracle_etsfit, oracle_fcast, oracle_arimafc, oracle_autoarima, oracle_stlf and oracle_etsfc all run on x64-linux under WSL Ubuntu-24.04 via the stage-1 `build/linux/neper-try` and exit 0 (23 s, 23 s, 1 s, 3 s, 40 s, 6 s and 12 s) | (2) Looser-than-1e-8 tolerances remain: arimafc differenced ML coefficients at 2e-5 and autoarima differenced fits at 5e-6. R's own optim stopping rule explains it; making them tighter would nee | (4) Not ported, and outside the Acceptance list: HEGY and the individual and dummy CH variants (only the joint CH p-value nsdiffs uses is ported); ets edge cases (Fourier/tslm start for fewer th | (5) bats/tbats gaps: constant or missing-value series, refitting a given model (model =), simulate/bootstrap intervals, use.parallel (serial gives the same answer), non-default arguments passed  | (6) Fetched nothing: only existing sources under D:/Temp/claude/src were read (forecast 4.x R and C++ sources, R 4.6.1 stats arima.c).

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
