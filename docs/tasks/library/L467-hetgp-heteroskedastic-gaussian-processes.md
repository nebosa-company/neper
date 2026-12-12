# L467 — hetGP: heteroskedastic Gaussian processes

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 28 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 25645e1ce; Windows fixtures pass, score from the agent report): Reset to current master (74230cec6), then merged worktree-wf_dba4851a-fce-22 cleanly (no extra-fixtures conflict). oracle_hetgp and oracle_hetgphet both pass on x64-windows (checked after the merge and the edit). The sd2var tolerance in hetgphet.R is no longer a flat 2e-2. It is now max(1e-8, 3e-10 x cond(Kg)) per model, and tests/oracle/hetgphet.json is regenerated. Reason: sd2var has a 1 - kg Kgi kg cancellation, and R itself disagrees with R by 1e-5 to 5e-4 when its chol2inv is swapped for solve() at cond 3e6 to 3e7. It is a calibration, not a proof. The 2e-2 cases pass against R at those t Remaining: (1) mleHetGP converged fit (maxit 100) is not equal to R. Neper's optimiser finds a different optimum, up to 10 log-likelihood units from R's, so R's solution is verified only when fed back as k | (2) update.hetGP with refit (maxit > 0) is not implemented. R's hom_ll comes from an mleHomGP call with a suspect duplicated positional upper argument that would need replicating. | (3) sd2var tolerance is looser than 1e-8 (up to 3e-10 x cond(Kg), about 9e-3 at the worst model) for ill-conditioned models. Whether that is acceptable is a judgement call. | (4) Linux closed 2026-11-22: oracle_hetgp (6 s) and oracle_hetgphet (12 s) both run on x64-linux under WSL Ubuntu-24.04 via the stage-1 build/linux/neper-try and exit 0. | (5) Sequential design criteria other than crit_EI and crit_logEI (IMSE, ALC and similar) are not ported. They are outside the Acceptance list and skipped on purpose.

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
