# L319 — nlme: gls, correlation structures and variance functions

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.88 of 1 |
| queue position | 8 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 6ddc62d0b; fixtures pass on Windows, Linux pending): Merged worktree-wf_a7e66f25-8a9-32 (extra-fixtures.txt kept both sides, deduped). Fixture runtime: the cause was gls.core inverting a full n x n covariance with an O(n^4) Gauss-Jordan on every objective call; it now inverts block by block over the groups (gls.block_inv, falls back to the full inverse when the groups do not tile n). Windows runtimes now: oracle_nlmenl 3 s (was 5-9 min), oracle_nlmecov 3 s (was 4-8 min), oracle_nlmecorr 4 s, oracle_nlmeext 54 s (was 1m32s). nlmecov again has all 6 fits (was cut to 6 of 9 planned fits for speed), and the earlier nlmenl exit-1 was not a hang here (12 fits finish in 2 s). Regression re-run and passing on Windows: gls, glsarma, nlmelist, nlmenest, Remaining: (1) Linux run 2026-11-22: five of the six nlme fixtures pass on x64-linux under WSL Ubuntu-24.04 (oracle_nlmecorr 18 s, oracle_nlmecov 7 s, oracle_nlmelist 11 s, oracle_nlmenest 26 s, oracle_nlmenl 6 s) and oracle_nlmeext FAILS there at case 175 (kind 1, output 9): got 0.43771372748891996 where R says 0.43771371696956235, a 2.4e-8 relative difference. The same fixture passes on x64-windows, so this is a platform-dependent last-bit amplification in a fit, not a missing feature; it is now characterised rather than unknown, and closing it is the next real work on this row. | (3) Tolerances still looser than 1e-8 (gls 1e-6, glsarma 1e-6/1e-4/1e-5, lmepd 2e-4/5e-4, nlmelist lme 5e-7, corSymm 1e-5, nls 1e-6): the R-side limit is measured and written in each group header, but a p | (4) nlme with REML plus correlation/variance structures is refused, not matched (nlme's REML fit differs from the ML fixed point there and stops ~3e-5 short of its own REML fixed point). | (5) Correlation/variance inside nlme() is only corAR1 and varPower(form = ~ x) in nlmenl.e; no corARMA/corCompSymm/varIdent/varExp, no varPower(~fitted), no combination with covariates on parameters (nlme | (6) Not done and outside the Acceptance list: SSasymp with a covariate on a parameter gives NaN lrc in the nlmelist.e self-start; factor covariates and covariates varying within a group untested; pd class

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
