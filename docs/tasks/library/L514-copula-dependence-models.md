# L514 — copula: dependence models

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.50 of 1 |
| queue position | 39 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 41f86e864; Windows fixtures pass, score from the agent report): The worktree HEAD was on a different history, so I reset it to master and merged worktree-wf_be05e973-86c-12 (fast-forward, no conflicts). It now carries the earlier copula work. oracle_copula passes on Windows (x64) and on Linux. For Linux I cross-emitted the fixture with the Windows compiler (x64 linux) and ran it in WSL Ubuntu-24.04: exit 0. I did not run the Linux host compiler. Every Acceptance entry has an oracle case that passes: normal/t/Clayton/Frank/Gumbel/Joe density, distribution and rCopula; fitCopula mpl/ml/itau/irho; gofCopula; pobs; empirical copulas; tail dependence; mvdc. The Remaining: (1) Loosened tolerances are now measured per family after the Windows/Linux pass of 2026-11-23: the mv_fit cases ran at rel 1e-8 and failed on BOTH hosts at one case - mv_fit(0, 4, 0.6160853111273691) gave 0.11102347808996815 against R 0.11102347569314494, a 2.2e-8 relative difference from the optimiser path - so the 96 mv_fit cases moved to rel 1e-7 (D7812) and the fixture passes again on Windows. Clayton ml is rel 1e-5 (a 4e-6 gap on one case). Other ml/mpl fits are rel 1e-7, the irho Frank fit is rel 1e-7, and the gof statistic and estimate are rel 1e-6. Th | (2) gofCopula SnB, SnC, Rn and the multiplier bootstrap are not implemented. They are outside the Acceptance list, which only asks for gofCopula. Sn with the parametric bootstrap is done. | (3) Not done and outside Acceptance: Gumbel, Joe and Frank density in d>2, normal and t distribution in d>2 (randomised Genz), Spearman rho for Clayton/Gumbel/Joe/AMH (needs R's smoothing-spline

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
