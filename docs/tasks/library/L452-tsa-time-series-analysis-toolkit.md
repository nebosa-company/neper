# L452 — TSA: time-series analysis toolkit

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.65 of 1 |
| queue position | 20 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 0de9a3a3a; Windows fixtures pass, score from the agent report): The earlier L452 work is in this branch. A plain merge of worktree-wf_39512f68-14c-20 conflicted: that branch is 2063 commits behind master, and the merge pulled in deletions of master's files. I aborted it, reset to master and cherry-picked its four L452 commits (armasubsets/BIC table, arimax, detectAO/IO, oracle size). tests/selfhost/extra-fixtures.txt came across without conflict. I did not re-audit the Acceptance list or the older gap list this round. Arimax tolerances were tightened by measuring each case at 1e-9 against R. Cases 1, 3, 6 (ML and CSS-ML), 7 and 8 now equal R at 1e-9; befor Remaining: (1) arimax case 2 (CSS-ML with a transfer term) is still only checked at 5e-6. Its ML twin agrees at 1e-8, so the CSS stage's stopping point differs from R's. I did not find which part; case 7 ( | (2) arimax case 4 is checked at 1e-8 and case 5 (airmiles) at 5e-7 for coefficients and 5e-6 for standard errors, not 1e-9. R's own optim BFGS stopping (reltol 1e-8, finite-difference gradient a | (3) Acceptance audit 2026-11-22 (D7742 route): every acceptance entry has passing Windows oracle cases. armasubsets and its BIC table are `asub` 428 cases (q 0..5; q=5 is summary.armasubsets' BIC column, q=1..4 rss, rsq, adjR2, Cp); McLeod.Li is `mcl` 14; detectAO is `ao` 36 and detectIO `io` 36; arimax is `arx` 162; periodogram `pgram` 20; cpgram `cp` 48; eacf `eacf` 225; tsdiag is `bl` 30 (the Box.test Ljung-Box p-values tsdiag draws); and ar()'s AIC order search is `aro` 325. The four fixtures exit 0 on x64-windows with the release stage-2 compiler: oracle_tsa (1042 cases), oracle_tsa_arimax (162), oracle_tsa_cpgram (48), oracle_tsa_detectao (72), each in about a second. Gaps (1) and (2) already carry their measured R-side reason in scripts/r_oracle/groups/tsa_arimax.R:27 (case 2 CSS-ML worst 2.2e-6 coefficient and 1.4e-6 standard error against a 5e-6 check; case 4 4.5e-9/2.8e-8 at 1e-8; airmiles 3.2e-8/4.8e-6 at 5e-7/5e-6), because R's own BFGS with a finite-difference gradient stops on libm's last bits on these flat likelihoods. The row's earlier gap list cannot be reconstructed: the stored evidence was itself truncated mid-sentence at 1292 bytes, so this audit covers the acceptance list, not that lost text.

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Code anchors

Files that mention each identifier from the evidence, with hit counts (`git grep -n -F IDENT FILE` to jump). † = over 40 KB, read by region; ‡ = over 120 KB, never read whole.

- `asub`: `lib/e/algo/stat/kernlabml.e`×7, `lib/e/algo/stat/tsa.e`×4, `scripts/r_oracle/groups/tsa.R`×4, `lib/e/fmt/brotli.e`×1‡, `lib/e/fmt/html.e`×1‡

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
