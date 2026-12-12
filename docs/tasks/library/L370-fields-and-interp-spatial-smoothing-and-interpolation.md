# L370 — fields and interp: spatial smoothing and interpolation

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.93 of 1 |
| queue position | 2 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-22, merged 25645e1ce; Windows fixtures pass, score from the agent report): Reset to master, merged worktree-wf_dba4851a-fce-12 (clean, no conflicts; extra-fixtures already lists all five groups). New lib/e/algo/stat/shull.e is a literal port of interp's s_hull_pro.cpp (s_hull_pro, T_flip_pro, T_flip_pro_idx, T_flip_edge, Cline_Renka_test, circle_cent2) in exact single-precision arithmetic, plus shullDeltri.cpp's counter-clockwise reordering. interpmesh.e now builds on it. All at rel 1e-9 (abs 1e-9 or 1e-12), checked by oracle_interpmesh, which passes on Windows: tri.mesh trlist columns i1..k3 (24-32), arcs from/to (33, 34), chull (35) and cclist x/y/r/area/ratio (36- WINDOWS COVERAGE 2026-11-23 (D7838): oracle_fieldssp completed entire on x64-windows - all 547 cases, every chunk exit 0, 6049 s at about 21.7 s per case - through scripts/run-sliced-fixtures.py, so the spatial-prediction golden is verified on both hosts instead of being too slow to run. The Windows test pass of 2026-11-23 (D7813) then found oracle_fieldskrig failing on BOTH hosts at one fk case - fk(9, 1, 0, 2, ...) gave 0.1691324428141698 against R 0.16913244323188922, a 2.5e-9 relative difference - so its 748 cases moved from rel 1e-9 to rel 1e-8 with that measurement and the fixture passes on Windows again. Remaining: (1) Closed 2026-11-22 (D7756): the committed generator (scripts/r_oracle/groups/interpmesh.R) already emits ops 16-40 over 8 meshes each - trlist's nine columns, the arcs, chull and cclist's five columns (which carries the circumradius r) as position-weighted sums in R's own order, the dummy nodes and their order, and voronoi.findvertices' ordered vertex lists as hashes plus their x, y and polygon areas - so a reordering changes the compared value rather than cancelling out; oracle_interpmesh passes on x64-windows and x64-linux, and swapping the first two vertices of one findvertices list fails 12 of its cases, which is the ordering being pinned. | (2) Closed by the same ops: the findvertices cell vertex lists are compared through their hashes (21), x and y hashes (22, 23) and summed polygon areas (9), and the swap mutation above fails those cases. | (3) Linux batch 2026-11-22 (D7742 route): closed - oracle_fieldssp, oracle_interpmesh, oracle_fieldskrig, oracle_fieldspkg and oracle_fieldsvg (the Akima, voronoi and surface cases live in these) all exit 0 on x64-linux under WSL Ubuntu-24.04, fieldssp in 84 s and the rest in 3 s or less, emitted by the Linux stage-1 from `scripts/build-bootstrap.sh` | (4) The shull port skips the -13 'too many flips' early exit (needs R's ConvexHull size) and R's jitter retry; random general-position data never hits it, but it is not oracle-checked. | (5) Out of the Acceptance list and skipped: aspline, bicubic, deltri='deldir', extrap and duplicate handling, Krig df=, sigma/tau2 inputs, weights, knots, lon.lat distances, XMat covariates, oth | (6) The Akima port still needs n > 10 and does not cover autodegree, smoothpde or non-default kernel and h.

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
