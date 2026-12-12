# L354 — lavaan: structural equation models

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.15 of 1 |
| queue position | 64 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> WINDOWS COVERAGE 2026-11-23 (D7840): oracle_lavaan_cfa completed entire on x64-windows - all 974 cases, every chunk exit 0, 2678 s - through scripts/run-sliced-fixtures.py with four-case chunks, so the CFA golden is no longer hidden behind a timeout. It is the only sliced fixture owned by another session and was sliced at the user instruction; the fixture itself was not otherwise modified. D7375: path analysis of an observed outcome on observed predictors (slopes, residual variance, standard errors) equal to lavaan. D7374: the regression between two latent variables (sem: slope, variance of the predictor factor, residual variance, with delta-method standard errors) equal to lavaan. D7373: standard errors of the correlated-factor models equal to lavaan. D7372: fit measures of the factor models (baseline chi-square and df, CFI, TLI, RMSEA, SRMR, log-likelihood, AIC, BIC) equal to lavaan. D7371: correlated factors of simple structure (loadings, residual variances, factor variances and covariances, chi-square, df, p value) equal to lavaan. D7370: standard errors of the one-factor fit from the expected information equal to lavaan (146 values). Partial (D7369): e.algo.stat.lavaanpkg.cfa_one_factor (maximum-likelihood one-factor confirmatory factor analysis from the sample covariance: loadings, residual variances, factor variance, chi-square, degrees of freedom, p value) equals lavaan::cfa on 202 values on Windows (oracle_lavaan_cfa, 14 models; Linux pending). Open: standard errors, several factors, structural paths, means, other estimators, fit indices, syntax. Open (CRAN rank 275). Very large (about 120k lines upstream); ask the user whether it is still relevant before starting. Acceptance, equal to lavaan: cfa, sem and growth with ML, GLS, ULS and DWLS estimators, fit indices, modification indices, standardized solutions, multigroup models.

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
