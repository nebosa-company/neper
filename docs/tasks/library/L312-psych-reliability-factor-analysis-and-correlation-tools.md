# L312 — psych: reliability, factor analysis and correlation tools

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.40 of 1 |
| queue position | 42 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> D7342: fa.parallel (principal components, resampled and simulated eigenvalues under set.seed) equal to psych. D7341: describeBy of a column equal to psych. D7321: scoreItems (scores, alpha, average r, G6, scale correlations) equal to psych. D7320: fa with principal axis factoring (unrotated) equal to psych. D7319: principal with varimax rotation equal to psych. D7318: principal (unrotated components, loadings, eigenvalues, communalities) equal to psych. D7317: tetrachoric and polychoric correlations of a pair of columns (global thresholds) equal to psych. D7316: Yule (Q, Y), phi, biserial and the 2 by 2 tetrachoric correlation equal to psych. Partly done (D6057): e.algo.stat.psych has alpha, KMO, cortest.bartlett, ICC, cohen.kappa and mardia, equal to psych on 220 cases on Windows (oracle_psych); Linux pending. D7273: describe of a column (n, mean, sd, median, trimmed, mad, min, max, range, skew, kurtosis, se) equals psych on 300 values. D7274: corr.test (r, t, p, the Fisher-z interval and the Holm-adjusted p) equals psych on 726 values. D7706: splitHalf (the maximum, minimum and mean split-half lambda4, the median inter-item correlation and lambda6) equal to psych. D7661 to D7685: fa with fm = minres, uls and ols (uniquenesses and loadings, and the minres fit rotated by varimax, Promax and oblimin) and fm = ml, unrotated, varimax-, Promax- and oblimin-rotated (with the factor correlations of oblimin) (uniquenesses and loadings of the maximum likelihood factor model, values as in oracle_psychfa (D7664)). Open: omega, the RMSEA limits, fa wls and gls (psych stops near the minres solution there; see D7680), the kaiser-normalised promax and the other oblique rotations of the ml fit, principal, polychoric, tetrachoric, biserial, fa.parallel, VSS, corr.test, describe, scoreItems. Original: Open (CRAN rank 168). Large. e.ml.multivariate has factor_analysis and varimax. Acceptance, equal to psych: alpha, omega and omegaH, fa for minres, ml, pa, wls and gls with rotations (needs L302), principal, KMO, cortest.bartlett, polychoric, tetrachoric, biserial, ICC (six forms), cohen.kappa, fa.parallel with seeded resampling, VSS, corr.test, mardia, describe and describeBy, scoreItems.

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
