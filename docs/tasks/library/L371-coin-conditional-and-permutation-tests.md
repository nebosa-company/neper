# L371 — coin: conditional and permutation tests

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.15 of 1 |
| queue position | 61 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (D6625). e.algo.stat.coinpkg asymptotic conditional tests equal coin on Windows: wilcox_test, normal_test, median_test and oneway_test two-sample z with p, kruskal_test chi-square, spearman_test z (oracle_coin, 72 values; Linux pending). Open: exact and Monte Carlo distributions, strata, maxT, scale tests (Ansari, Mood, Fligner), Savage scores, general independence_test and symmetry tests, categorical tests. Was: Open (CRAN rank 372). Large. Also closes the L294 leftovers wilcox_effsize and pairwise_wilcox_test. Acceptance, equal to coin: independence_test with asymptotic, approximate (seeded) and exact distributions, wilcox_test with the exact and normal-approximation intervals, oneway_test, kruskal_test, symmetry_test, maxstat_test, chisq_test, mh_test, lbl_test, and wilcox.test equal to base R for every exact, correct and conf.int combination.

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
