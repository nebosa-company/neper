# L495 — mirt: item response theory

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.10 of 1 |
| queue position | 71 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> RESOLVED 2026-11-23 (D7849): oracle_mirt now passes ALL 112 cases - every chunk exit 0, 1990 s - after mirtpkg moved its hot-loop exp and log to the fast 1-ulp variants (math.exp64/math.log64); the graded cases that previously exceeded 1800 s each now take about 75 s. The pathology was the correctly rounded elementary functions, not the EM fit. WINDOWS COVERAGE 2026-11-23 (D7844): oracle_mirt is verified for cases 0-76 and PATHOLOGICAL for 76-111. The graded-model cases (n=419, 4 items, 3 categories) take more than 1200 s each on x64-windows and more than 600 s each on x64-linux - measured on both hosts - so they are not a platform problem and not a hang but a scaling defect in the graded EM fit: R answers the same cases in seconds. Thirty-six cases at that cost is many hours, so the sweep stops at 76 and this is the row to pick up: the fit needs acceleration (or a convergence bound) before its golden can be verified. Started (D7653 to D7655: the unidimensional 2PL, Rasch (free latent variance) and graded response models on mirt's 61-point quadrature, slopes, intercepts and log-likelihood equal to mirt on Windows; oracle_mirt, 112 values; Linux pending). Open: 3PL and 4PL, partial credit, generalized partial credit and nominal items, several factors, a free latent variance, missing data, standard errors, scores (EAP, MAP), item and person fit, DIF, multiple groups. Was: Open (CRAN rank 841). Large. Acceptance, equal to mirt: mirt for Rasch, 1PL to 4PL, graded response, generalized partial credit, nominal and multidimensional models by EM, itemfit, personfit, fscores, multipleGroup, DIF, anova and the fit statistics M2 and C2.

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
