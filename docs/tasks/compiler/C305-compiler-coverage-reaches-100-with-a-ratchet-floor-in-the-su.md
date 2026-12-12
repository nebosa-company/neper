# C305 — compiler coverage reaches 100% with a ratchet floor in the suite

| field | value |
|---|---|
| category | compiler / Hardening |
| score | 0.00 of 1 |
| queue position | 312 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Open, after C304. Baseline 2026-11-11 (C303, docs/coverage-floor.txt = 65.0): check.e 87.2% (13,248/15,197), lower.e 91.5%, codegen_x64.e 91.1%, em.e 67.2%, parse.e 75%, lex.e 69.6%, resolve.e 71.3%, nir.e 75.8%, graph.e 82.7%. Close gaps by phase (front end, check, lower/nir/graph/regalloc, em and codegen and linkers), one negative and one positive fixture per diagnostic code from the error table, golden-byte checks for emit_*.e encoders, @test unit tests where fixtures are awkward (first verify src modules are importable from a test). Then the suite fails when coverage drops below the committed floor, the floor rising per merged item until it is 100% with only docs/coverage-exempt.tsv entries uncovered. Keep run.sh and run.ps1 in parity. Wire the floor as: tests/selfhost/run.sh and run.ps1 run coverage_report.py --floor $(cat docs/coverage-floor.txt); add docs/coverage-exempt.tsv (file, line, reason); keep scripts/check_suite_parity.py green.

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
