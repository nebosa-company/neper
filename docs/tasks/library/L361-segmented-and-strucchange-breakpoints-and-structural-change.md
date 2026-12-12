# L361 — segmented and strucchange: breakpoints and structural change

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.20 of 1 |
| queue position | 49 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (D6613). e.algo.stat.strucpkg Fstats (single-break F statistics, from = 0.15) and breakpoints (Bai-Perron dynamic programming, h = 0.15, RSS and break positions for m breaks) equal strucchange on Windows (oracle_strucchange, 80 values; Linux pending). efp OLS-CUSUM (D7583) and Rec-CUSUM (D7584) with sctest and the Fstats supF, aveF, expF p values for k <= 40 (D7585, D7586) and OLS-MOSUM (D7587) and Rec-MOSUM (D7588) equal strucchange. The BIC of the segmented model (D7683) and segmented davies.test for a linear model (D7684) equal the packages. The pscore test for an lm (one break, two breaks, weighted; D7685 to D7687) and the Davies (D7697) and pscore (D7698) tests for a binomial or poisson glm equal segmented. segmented() for lm(y ~ x) with one breakpoint (Muggeo iteration from a start, its psi and standard error and coefficients; D7716) equals the package where its guards do not act. Open: the guards of segmented() (limits on psi, step halving, restarts), more breakpoints and variables, the Davies and pscore tests for other families, the other efp types, gefp, mefp, BIC choice, partial-change models. Was: Open (CRAN ranks 338, 344). Mid. Acceptance, equal to R: segmented with estimated breakpoints and its Davies and pscore tests; strucchange efp (CUSUM, MOSUM, recursive, OLS-based), Fstats, sctest, breakpoints (Bai-Perron dynamic programming, with BIC and RSS), gefp, mefp.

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
