# L339 — bayestestR, performance and parameters: model summary indices

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.24 of 1 |
| queue position | 48 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> D7705: performance check_outliers by the iqr method (the row flags) equal to performance. D7703, D7704: bayestestR p_map, p_significance and the bias-corrected and accelerated interval bci equal to bayestestR (100 values added to oracle_bayestestr). D7357: performance_score of a Poisson regression equal to performance. D7356: performance_score (logarithmic, quadratic, spherical) of a logistic regression equal to performance. D7355: r2_kullback (adjusted and not) of a logistic regression equal to performance. D7354: performance_pcp (Herron, with Wald limits and the likelihood-ratio test) and r2_mckelvey of a logistic regression equal to performance. D7332: bayestestR map_estimate (kernel, Sheather-Jones) equal to bayestestR. D7331: parameters standardize_parameters of an lm (slopes and t intervals) equal to parameters. Partial (D6473 bayestestR hdi, eti, p_direction, rope, D7247 rope with a ci and equivalence_test, D6474 performance lm indices, D7248 check_heteroscedasticity and check_collinearity (VIF), D7249 the Tjur, Cox-Snell, Nagelkerke and McFadden R2 of a logistic regression, D7250 check_normality, D7251 check_outliers distances (zscore robust and classic, mahalanobis, cook), D7252 performance_hosmer, r2_efron and performance_logloss, D7281 check_overdispersion and check_zeroinflation of a Poisson regression equal R on Windows, D7629 r2_xu; oracle_bayestestr; Linux pending). Open: the rest of bayestestR, performance, parameters. Was: Open (CRAN ranks 254, 251, 272). Mid. Needs the fitted models of earlier items. Acceptance, equal to R: hdi, eti, map_estimate, p_direction, rope, equivalence_test, bayesfactor_savagedickey, si; r2 (Nakagawa, Tjur, Cox-Snell, McFadden), icc, check_collinearity, check_heteroscedasticity, check_normality, check_outliers (zscore, cook, mahalanobis, mcd, ics, optics), model_performance; parameters standardize_parameters and ci methods.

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
