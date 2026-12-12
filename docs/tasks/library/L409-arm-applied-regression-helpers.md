# L409 — arm: applied regression helpers

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.82 of 1 |
| queue position | 14 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 9e1b3e122; Windows fixtures pass, score from agent reports not re-audited): Merged worktree-wf_3d9b6b36-bf7-18 (clean, no conflicts). Fixed the bayesglm inverse.gaussian seed 21804 gap: the 3-ulp IRLS drift started at iteration 9 because pow15 (eta^1.5, 1/mu^2 link) was correctly rounded while R on Windows rounds the x87 extended result a second time. pow15 now uses armx87.r64 (same model as exp_r/log_r). Seed 21804 now matches R to the last bit (coef, dispersion, draws), and its draws are in the oracle at rel 1e-9 / abs 1e-11 (exclusion removed in armglm.R, armglmsim.json regenerated). Also found that glm/bayesglm sim draws are already checked coefficient by coeffici Remaining: (1) sim() for merMod from Neper's own lmer fit (simmer, 99 cases) and se.fixef/se.ranef (semer, 34 cases) are only checked at rel 2e-3 with abs 1e-4 to 1e-6 in tests/oracle/armmer.json; only the R-theta v | (2) sim for glmer (80 simglmer cases) is fed R's theta, beta, u and working weights because Neper has no glmer fit, so only the draw path is verified; either add a glmer fit or state in the Acceptance tha | (3) armglmsim covers glm/bayesglm sim coefficient by coefficient only on fits where V.beta matches R's bit for bit (scripts/r_oracle/groups/armglm.R line 62 filters out the roughly one third where LAPACK  | (4) dicmer is checked at rel/abs 1e-5 (17 cases) with no R-side reason recorded; tighten to 1e-8 or document why in scripts/r_oracle/groups/armmer.R. | (5) Linux has not been run and the notes say oracle_armpolr fails against the Windows-generated oracle; run all eight fixtures on Linux and make oracle_armpolr pass or regenerate it platform-independently | (6) sim for merMod: simmer/semer (sim, se.fixef, se.ranef from Neper's own lmer fit) still at rel 2e-3 / abs 1e-4 to 1e-6 because lmer's bobyqa stops about 1e-4 from the optimum; needs a port of NLopt BOB | (7) sim for glmer (simglmer) is driven by R's theta, beta, u and working weights; Neper has no glmer fit (PIRLS plus optimiser), so only the draw path is checked (1e-9), not a Neper-made fit. Not started. | (8) Linux batch 2026-11-22 (WSL Ubuntu-24.04, a Linux stage-1 built by the C bootstrap, and re-run with a Linux release stage-2): six of the eight fixtures pass - oracle_arm, oracle_armextra, oracle_armglm, oracle_armglmsim, oracle_armmer and oracle_armsim all exit 0 - and all eight pass on x64-windows with a release stage-2. Two fail on Linux only. oracle_armnum fails its 323 exact qcauchy_r cases (rel 0, abs 0) by one ulp, for example libm(9, 0.31300409603863955) answers -0.6658903459214698 against R's -0.6658903459214697, so qcauchy_r (through armtan.cr_tan_pos) is not bit-identical across hosts even though it is pure double-double arithmetic. oracle_armpolr fails several simpolr cases by a wide margin (seed 91662, p=0.20757602830417454 answers -15.765400253161364 against R's -5.427186422321726), so the simulated-draw path diverges on glibc as well. Both failures reproduce with the Linux release stage-2, so they are not a debug/release difference, and they are the remaining Linux gap. Narrowing later the same day (D7743): the same release compiler cross-emitting x64-linux (`neper-rel.exe emit-executable ... x64 linux`) reproduces both failures byte for byte, so they are decided by the target, not by the compiler that built the fixture. For oracle_armnum the cause is by design: `lib/e/algo/stat/armtan.linux.e` calls libm's own tan and atan (and the Windows variant calls ucrtbase's), so qcauchy_r, atan_c and pcauchy_c track each host's R, while tests/oracle/armnum.json records Windows R's doubles at rel 0 and abs 0. For oracle_armpolr the bpolr fit cases pass on Linux and only simpolr fails, so the fit path is portable and the draw path (`ag.sim_draws` through polr_vcov's SVD) is what still diverges.

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Code anchors

Files that mention each identifier from the evidence, with hit counts (`git grep -n -F IDENT FILE` to jump). † = over 40 KB, read by region; ‡ = over 120 KB, never read whole.

- `ag.sim_draws`: `lib/e/algo/stat/armpolr.e`×1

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
