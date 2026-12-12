# L436 — MatchIt: matching for causal inference

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 26 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 731d89a22; Windows fixtures pass, score from the agent report): The branch was behind master, so I reset it to master and cherry-picked the five earlier MatchIt commits from worktree-wf_04691a93-1f6-2 instead of merging (a merge pulled in unrelated deletions and conflicts). That brings back nearest, exact, subclass, cem, the distance variants and the balance statistics, checked at 1e-9 in oracle_matchit. After this round's changes the oracle has 718 cases, and the fixture passed on Windows. I added two things: 1. match.data equivalent: `match_data` returns the matched rows, weights and subclass. It is covered by oracle cases `smdrows`, `smdw` and `smdsub`  Remaining: (1) Acceptance method 'full' (full matching) is not implemented in lib/e/algo/stat/matchitpkg.e and has no oracle case: add a full-matching function (optmatch-style subclass assignment and weigh | (2) Acceptance method 'genetic' is not implemented in matchitpkg.e and has no oracle case: add genetic matching (or a deterministic fixed-weights path checkable against R's Matching/MatchIt outp | (3) Optimal matching only covers ratio 1, ATT, glm distance (ow1/ow2/onmatched cases); the acceptance method is otherwise unchecked, so add ratio>1 and ATC/other-distance optimal cases if MatchI | (4) tests/oracle/matchit.json is 2.6 MB, over the 2 MB limit: reduce case count or sizes (e.g. fewer rows per case or fewer cases for nearest/balance). | (5) Run results: oracle_matchit passes on Windows (tolerances are 1e-9 and the name is in tests/selfhost/extra-fixtures.txt at line 375), but I did not run mutation checks, so vacuity is unconfi | (6) Acceptance 'full' matching: not implemented and no oracle case. It needs optmatch fullmatch (min/max controls, omit.fraction, subproblem flipping) plus a port of the LEMON cycle-cancelling s

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Code anchors

Files that mention each identifier from the evidence, with hit counts (`git grep -n -F IDENT FILE` to jump). † = over 40 KB, read by region; ‡ = over 120 KB, never read whole.

- `match_data`: `lib/e/algo/stat/matchitpkg.e`×1†
- `smdrows`: `scripts/r_oracle/groups/matchit.R`×1
- `smdw`: `scripts/r_oracle/groups/matchit.R`×1
- `smdsub`: `scripts/r_oracle/groups/matchit.R`×1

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
