# L463 — actuar: actuarial science

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.50 of 1 |
| queue position | 38 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 41f86e864; Windows fixtures pass, score from the agent report): I reset the worktree to master and merged worktree-wf_be05e973-86c-20 cleanly (no extra-fixtures conflict). oracle_actuar, oracle_actuar2, oracle_actuar3 and oracle_actuar4 all pass on x64-windows after the merge and again after my changes. Two gaps are now closed, both committed as 85bade6d0 with no tolerance loosened. 1. hache.origin: fits that need 41 to 100 rounds were skipped; they are now compared with R at 1e-9 relative and 1e-12 absolute, the same as the fast fits. Singular fits and fits that never settle within 100 rounds (more than 100 iterations) are still skipped, because actuar ha Remaining: (1) Linux closed 2026-11-22: oracle_actuar, oracle_actuar2, oracle_actuar3 and oracle_actuar4 all run on x64-linux under WSL Ubuntu-24.04 via the stage-1 `build/linux/neper-try` and exit 0 | (2) hache.origin fits that never settle (more than 100 iterations) and singular fits are still skipped, so no oracle case covers them. The skipped nonconverged fits make up roughly 30% of the ra | (3) hache.barycenter has no oracle case for rank-deficient fits. I did not check how R behaves there. | (4) Out of scope for the Acceptance list, not compared with R: poisinvgauss quantile and generator, the lgompertz family, mde, coverage, rmixture, mgfinvgamma, and non-central chi-square. | (5) mgfgumbel has nothing to compare, since actuar's C returns NaN for scale*t < 1. | (6) Extra tie-probe quantile cases for recursive and convolution (exact cdf values) are unchecked because ulp differences make them unreliable.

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
