# L382 — VGAM: vector generalized linear and additive models

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.18 of 1 |
| queue position | 54 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Started (D7625 to D7644: cumulative logit, probit and cloglog links with parallel slopes, the multinomial logit, the adjacent categories model (acat, parallel), the continuation-ratio models (sratio and cratio with three links, parallel),, zero-inflated Poisson regression (zipoissonff), Tobit regression (left censoring) and beta-binomial regression, and the non-parallel cumulative model (log-likelihood only), coefficients, log-likelihood and standard errors equal to vglm on Windows; oracle_vgam_cum, oracle_vgam_multinom, oracle_vgam_cum_np, oracle_vgam_acat, oracle_vgam_cr, oracle_vgam_zip, oracle_vgam_tobit and oracle_vgam_bb; Linux pending). Open: the other families and links, non-parallel odds, factors, weights, vgam smoothers. Very large (about 150k lines upstream). Acceptance, equal to VGAM: vglm and vgam for the multinomial, cumulative, acat, sratio, zero-inflated, beta-binomial, Tobit and extreme-value families with their link functions.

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
