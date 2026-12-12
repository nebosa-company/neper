# L253 — Declared ceilings become metadata

| field | value |
|---|---|
| category | library / Library |
| score | 0.60 of 1 |
| queue position | 369 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (D6669). docs/progress.html now carries a generated Declared ceilings table: scripts/ceilings.py reads every ponytail marker in lib/e (405 in 187 modules, continuation comment lines joined) and render_progress.py renders them grouped by module in source order, so two runs agree. tests/test_ceilings.py (4 python unittest cases) pins that every marker is listed, that the page carries the count, that two runs agree and that a continued marker is joined. Open: AV1 pool exhaustion still answers Unsupported (fmt/av1_recon.e near lines 386 and 779) where the acceptance wants TooLarge with a fixture; there is no AV1 fixture yet (L232 is the item for testing or removing AV1). Was: Opened from the 2026-11-13 library review. Acceptance: a generated table in docs/progress.html lists every ceiling declared by a source marker; AV1 pool exhaustion returns TooLarge, with a fixture. Notes: docs/library-hardening-plan.md.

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
