# L453 — cubature: adaptive multidimensional integration

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.95 of 1 |
| queue position | 1 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 9e1b3e122; Windows fixtures pass, score from agent reports not re-audited): Reset to master and brought in the earlier round (d93cb8fb0: user integrands, set_user, oracle meta). I could not merge branch -19 as-is because it branches from older history; its single commit sits on master, and the head commit is ed2684885. oracle_cubaturepkg (5271 cases) passes on x64-windows. It also passes on x64-linux, cross-compiled with the Windows compiler and run in WSL. The full suite and the linux-suite workflow were not run. Verifier gaps closed: 1. Linux run: recorded, as above. 2. 'ch' chi-square probability: the abs 0.4 cases are gone. The probability is checked only where R' Remaining: (2) oracle_cubaturepkg has been run only on x64-windows; run it on Linux (WSL or the linux-suite.yml workflow) and record the result, since the evidence still says 'Windows only'. | (3) About 104 divonne (dv) cases are loosened (rel 1e-5, or an evaluation-count allowance of 0.2 percent up to abs 374702) and 4 ch cases carry abs about 1e-6; the meta 'loose' note gives an R-side reason | (4) Divonne non-default features (cubature-rule keys 7, 9, 11, 13, Sobol and Mersenne-Twister samples, extra options) are not covered; skipped as outside the Acceptance list. | (5) 38 unstable Divonne cases are still loosened, because R's own result moves under 1e-15 perturbations. | (6) Full selfhost suite and linux-suite workflow not run; Linux was checked by cross-compile plus WSL run only. oracle_cubaturepkg has now also been run directly on x64-linux (WSL, stage-1 build/linux/neper-try), exit 0 in 70 s, so that fixture is verified on both hosts. | (7) The generator script was edited once with a Python heredoc carrying old/new strings, against the repo rule; the result is a normal diff, but note it. Linux re-run 2026-11-22 (D7742 route): oracle_cubaturepkg exits 0 on x64-linux under WSL Ubuntu-24.04 in 17 s, emitted by the Linux stage-1 that `scripts/build-bootstrap.sh` builds from the C bootstrap, so gap (2) is closed and gap (6) is narrowed to the full suite and the CI workflow, which were still not run. Gaps (3), (4) and (5) stand as documented: loose tolerances carry their measured R-side reason and the Divonne features are outside the Acceptance list.

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Code anchors

Files that mention each identifier from the evidence, with hit counts (`git grep -n -F IDENT FILE` to jump). † = over 40 KB, read by region; ‡ = over 120 KB, never read whole.

- `scripts/build-bootstrap.sh`: `benchmarks/scale/profile.sh`×1, `scripts/build-selfhost.sh`×1, `scripts/check-fixture.sh`×1, `scripts/neper`×1, `scripts/run-sliced-fixtures.py`×1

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
