# L439 — MCMCpack: Bayesian MCMC for common models

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.75 of 1 |
| queue position | 17 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 6ddc62d0b; fixtures pass on Windows, Linux pending): Reset to master (1f8e543ad) and merged branch worktree-wf_a7e66f25-8a9-12 cleanly. A plain merge of the old branch conflicted because it was based on an older tree. oracle_mcmcpackirt passes on Windows after the merge. Added 'glm1' oracle cases (60 of 106 cases in the group) that call glm_probit1 directly and compare with R's coef(glm(y~t, binomial(probit))) at 1e-9 relative, 1e-11 absolute. Each fit has eps set 0.3 percent either side of one of the first three deviance criteria, so the stop test decides the result. Four separated-data cases (maxit 12 and 25, eps 1e-14) push |eta| past the mu.eta floor. Mutation checks, each run against the fixture: deps 2.22e-12 now fails (it failed in the  Remaining: (1) The L439 item has no explicit Acceptance list (its task file says 'no gap clause'); the evidence's remaining items (1) MCMCoprobit AC long chains only at 1e-4/1e-6 rather than 1e-9, (2) MCMCirtKd/MCMC | (3) MCMCoprobit AC long chains are still checked at 1e-4 (4-draw) and 1e-6 (tiny tune) because R's output depends on its libm; not attempted | (4) MCMCirtKd, MCMCordfactanal and MCMCoprobit default starts are still at 1e-5 to 1e-7 relative (R's glm and polr stop at their own optimiser tolerance); glm_probit1 and the x87 mean in mcmcpackirtstart. | (5) MCMCirt1d default-start chains are checked at 1e-9 only for burn-in of 8 or less and up to 20 draws; longer chains drift to about 1e-6 from last-bit libm differences, so default starts are not shown e | (6) Linux run done 2026-11-22: oracle_mcmcpackirt runs on x64-linux (WSL, stage-1 build/linux/neper-try) in 4 s and reports ONE failing case, irt1d: got -12492.157118640476 where R says -12492.157229896482, a 8.9e-9 relative difference - the same last-bit-amplification class as oracle_nlmeext on L319, characterised rather than closed | (7) MCMCpanel Acceptance entry not checked for an oracle case | (8) Step halving inside glm.fit for an invalid eta or mu is not ported; it does not occur in the oracle data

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
