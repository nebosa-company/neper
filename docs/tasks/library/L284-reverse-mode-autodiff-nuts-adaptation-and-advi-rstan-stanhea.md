# L284 — Reverse-mode autodiff, NUTS adaptation and ADVI (rstan, StanHeaders)

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.00 of 1 |
| queue position | 74 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Open. Its dependencies L264 and L265 are closed (both are in docs/work-done.jsonl), so nothing external blocks it: what remains is its own scope - reverse-mode autodiff, NUTS adaptation and ADVI. The blocker was stale, not missing (D7789). e.math.mcmc has sampler basics; no autodiff, no ADVI. Acceptance: reverse-mode gradients of a closed set of Stan math functions (distributions from L265, matrix ops, log-sum-exp) agree with R-computed numDeriv gradients to 1e-8; NUTS with dual-averaging step size and diagonal mass-matrix adaptation recovers posterior means and sds of a seeded hierarchical model within Monte Carlo error of rstan; ADVI meanfield and fullrank match rstan vb ELBO trajectory shape and final means within tolerance. Stan language compiler is out of scope.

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
