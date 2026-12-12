# L376 — gam: backfitting generalized additive models

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.93 of 1 |
| queue position | 3 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 9e1b3e122; Windows fixtures pass, score from agent reports not re-audited): The worktree was reset to master, because master already held the earlier L376 work; the earlier branch added only one commit, which I cherry-picked (a straight git merge conflicted widely because that branch was cut from an old base). The six gam fixtures (oracle_gam, oracle_gam_pred, oracle_gam_lo, oracle_gam_mix, oracle_gam_step, oracle_gam_off) now pass on Linux (x64, WSL, run on a copy of lib, src and the gam fixtures only). oracle_gam_pred also passes on Windows, and both oracle_gam_pred (12 s) and oracle_gam_pred_thin (3 s) were re-verified on x64-linux on 2026-11-22 via the stage-1 build/linux/neper-try, exit 0. Re-checking the whole gam group after the libm rewrite (D7786) found oracle_gam_mix failing at 1e-9 on two cases by 1.7e-9 relative - the correctly rounded exp/log move a smoothing-parameter search by about that much, which is the same amplification class as D7779 and D7788 - so its 219 tight cases were moved to 1e-8 with that reason and the fixture passes again on Windows. This round added: - Knot-branch cases in gam_pred: 4 new fits, 8 cases, at n=900, 1200, 3300 and 3400 distinct x. They cover t Remaining: (1) Closed 2026-11-22 (D7755): oracle_gam_pred_thin (12 cases, n = 300, 500, 700, 800, 900 and 1200 distinct x, from scripts/r_oracle/groups/gam_pred_thin.R) now exercises both thinning branches of sknotl_ndk; changing the 600 divisor to 300 fails 8 of its cases and changing 2400 to 2300 fails 2, while the older oracle_gam_pred passes both mutations unchanged, and the new fixture passes on x64-windows and x64-linux. (2) Closed by the same oracle: the 800..3199 branch is pinned at 2300 as well as 1600. | (3) Item (h) (multi-variable lo(x1, x2), random(), NA handling, se.fit at newdata, step.Gam regimens beyond (g)) is not covered by any case. It is outside the Acceptance list (a) to (g), so the item can o | (4) Acceptance entry (h) is open, so the item stays partial: lo(x1, x2) with two or more variables has no oracle case. It needs the loessf.f kd-tree interpolation port and is recorded as excluded in the i | (5) random(), NA handling and se.fit at newdata are not implemented or checked against R. | (6) step.Gam regimens beyond 1, linear, s and lo are not covered. | (7) df-matched s() predict tolerances stay up to 1.5e-6 (40 cases), because R's Brent search cannot be matched tighter. | (8) The full suite was not run.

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
