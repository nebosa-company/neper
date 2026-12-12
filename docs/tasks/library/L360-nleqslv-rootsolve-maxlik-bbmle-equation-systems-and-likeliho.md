# L360 — nleqslv, rootSolve, maxLik, bbmle: equation systems and likelihood maximisation

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 23 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 686357d41; Windows fixtures pass, score from the agent report): The earlier L360 work is now on this branch, on top of current master. A plain merge of worktree-wf_d8339e9a-9e9-12 was unusable because that branch is about 2000 commits behind master and would have reverted unrelated files. So I aborted it and cherry-picked the five L360 commits (nleqslvfull, rootsolvefull, maxlikpkg, bbmlepkg and the multiroot commit) onto master. They applied cleanly, and extra-fixtures.txt lists each of the four fixtures once. I reran all four fixtures on x64-windows and all pass: oracle_nleqslvfull, oracle_rootsolvefull, oracle_maxlikpkg, oracle_bbmlepkg. Tolerances are  Remaining: (1) Linux closed 2026-11-22: oracle_nleqslvfull, oracle_rootsolvefull, oracle_maxlikpkg and oracle_bbmlepkg all run on x64-linux under WSL Ubuntu-24.04 via the stage-1 `build/linux/neper-try` and exit 0 | (2) nleqslv: hook strategy, a supplied Jacobian, banded Jacobian and jacobian=TRUE are not ported | (3) rootSolve: steady with a user Jacobian (jactype fullusr), banded Jacobian (bandint) and steady.1D are not ported; gradient and hessian beyond the two fixed polynomial functions and uniroot.a | (4) maxLik: constraints, fixed parameters, Marquardt qac, numeric gradient and Hessian, BFGSR, CG and SANN are not ported; the qr rank test of the NR step is replaced by Gaussian elimination | (5) bbmle: bounds, other optimizers, the uniroot confint, formula/vecpar interfaces, continuation and try_harder profiling, and qAIC/qAICc are not ported; vcov uses a plain inverse where R uses  | (6) BFGS estimates in maxLik and bbmle are checked at 1e-6, looser than the 1e-8 target; a bit-exact match needs a bit-matching libm and long-double accumulation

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
