# L343 — deSolve: solver parity

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 22 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 25645e1ce; Windows fixtures pass, score from the agent report): Branch worktree-wf_dba4851a-fce-25 could not be merged (it forked from an older master and a merge deleted thousands of unrelated files). I took its ode work by checking out only the lib/e/math/ode.e, desolve and desolve2 oracle, and fixture files. I also copied the oracle harness the fixtures need (lib/e/test/oracle.e, scripts/r_oracle/generate.R, copula_tables.R) because current master lacks it. I appended oracle_desolve2 to extra-fixtures.txt. oracle_desolve and oracle_desolve2 both pass on Windows. New this round: vode time events (events = list(func, time)), equal to deSolve vode at 1e-9  Remaining: (1) tests/selfhost/extra-fixtures.txt in the worktree lists oracle_desolve2 (line 131) but not oracle_desolve, which master's list has; add oracle_desolve to the worktree list, and merge it with | (2) Linux closed 2026-11-22: oracle_desolve (4 s) and oracle_desolve2 (5 s) both run on x64-linux under WSL Ubuntu-24.04 via the stage-1 build/linux/neper-try and exit 0 | (3) No user-supplied Jacobian path (jacfunc/jactype fullusr, banded) for any method; all cases use the internal finite-difference Jacobian | (4) vode: mf 21, 12, 24, 25, banded, and itask 5 not ported; vode events are time events only (deSolve vode has no root functions) | (5) radau: banded or Hessenberg options, index-2/3 nind scaling, roots and events, dense-output history for dede (interpol=2) not ported | (6) daspk: Krylov, estini, tstop, banded Jacobians, constraints, index-2/3 nind scaling, and re-entry after 500 steps in one interval not ported; time events and roots for radau and daspk not po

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
