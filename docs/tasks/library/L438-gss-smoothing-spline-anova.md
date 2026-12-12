# L438 — gss: smoothing spline ANOVA

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.85 of 1 |
| queue position | 12 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 6ddc62d0b; fixtures pass on Windows, Linux pending): Reset to master (1f8e543ad) and merged worktree-wf_a7e66f25-8a9-10 (6 commits, fast-forward, no conflicts; extra-fixtures.txt already holds oracle_gssfix). Nothing new committed this round. Re-ran on Windows: oracle_gssfix, oracle_gssapx, oracle_gssden, oracle_gsscv, oracle_gssapxglm, oracle_sshzd all pass. The merged state has gssapx.json at 777 KB (all gss*.json are under 2 MB) and the GML and multi-theta cases compared with R's converged theta/nlambda fed in as fixed inputs (gssfix, gssskip, plus the fixed-input paths in gssden/gsscv/gssapxglm/sshzd), per the earlier branch work (stated 1e-9 for the spfix GML and multi-theta fits). Remaining: (1) Linux batch 2026-11-22 (D7742 route): closed - all eight gss fixtures (oracle_gss, oracle_gssapx, oracle_gssapxglm, oracle_gsscv, oracle_gssden, oracle_gssfix, oracle_gssglm and oracle_sshzd, not just the six named above) exit 0 on x64-linux under WSL Ubuntu-24.04, each in 4 s or less, emitted by the Linux stage-1 from `scripts/build-bootstrap.sh`. | (2) Single-theta nlm0 nlambda still compared at abs 1e-4 (gssapx, gssskip, gsscv, gssapxglm) or 1e-3 (gssden, sshzd): nlm0 brackets to 1e-7 in log10 lambda; not an Acceptance entry, skipped | (3) gss.json (83 cases, rel 1e-5) and gssglm.json (rel 3e-6) tolerances not re-examined for exact equality; not re-attempted this round | (4) ssden and sshzd fixed-input cv at 5e-6 and c/d at 1e-6: depend on where R's Newton iteration stopped (prec 1e-7); not bit-identical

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
