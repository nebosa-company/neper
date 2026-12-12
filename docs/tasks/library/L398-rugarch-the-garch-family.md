# L398 — rugarch: the GARCH family

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.20 of 1 |
| queue position | 51 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> FAST RE-VERIFICATION 2026-11-23 (D7850): after rugarchpkg moved its 23 exp and 31 log sites to the fast 1-ulp variants, oracle_rugarch passes ALL 493 cases in 1337 s - about 2.7 s a case, against roughly 80 s a case before, when the golden needed eight shards and hours per third. One previously expensive case went from 548.1 s to 20.3 s. WINDOWS COVERAGE 2026-11-23 (D7847): oracle_rugarch is verified for ALL 493 cases on x64-windows - the chunk logs cover 493 of 493 with no gap, measured by scripts/check-sliced-coverage.py - after the golden was sharded across eight runs (0-124, 124-248, 248-372, 372-493, then 424-447, 447-470, 470-493 and five single-case runs for the tail). It is the most expensive golden of the fifteen in total cost (about 80 s per case, 493 cases), and it is the last one that was still unverified on Windows. Started (D7645 to D7698: sGARCH(1,1), gjrGARCH(1,1), eGARCH(1,1) (all with standard errors), iGARCH(1,1) and sGARCH of orders up to (2, 2) and sGARCH(1,1) with AR(1), AR(2), MA(1) and ARMA(1,1) means with a constant mean and normal innovations, and sGARCH(1,1) with Student t innovations, parameters to 1 percent and the log-likelihood to 1e-6 of ugarchfit on Windows; oracle_rugarch, 493 values; Linux pending). Open: robust (sandwich) errors (tried in D7693: H^-1 times the outer product of observation scores times H^-1 came out 10 to 30 percent from vcov(fit, robust = TRUE) in both directions), boundary optima (R's hybrid solver stops at a lower likelihood than ours there, so those series are not compared), higher orders of the other models and the other variance models (apARCH, fGARCH, csGARCH), MA(2) and fractional means, the other innovations (snorm, sstd, ged, sged, nig, jsu), standard errors, filter, forecast, simulate, bootstrap. Was: Open (CRAN rank 497). Large. e.algo.timeseries has a plain GARCH. Acceptance, equal to rugarch within the optimizer tolerance: ugarchspec for sGARCH, eGARCH, gjrGARCH, apARCH, fGARCH, IGARCH and csGARCH with ARFIMA means, external regressors and the norm, snorm, std, sstd, ged, sged, nig and jsu innovations; ugarchfit, ugarchfilter, ugarchforecast, ugarchsim and ugarchboot under set.seed, news-impact curves, information criteria and the tests.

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
