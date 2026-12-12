# T110 — A query subject resolves as the source spells it, and an unknown subject names its nearest matches

| field | value |
|---|---|
| category | tooling / Tooling |
| score | 0.00 of 1 |
| queue position | 82 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-19 from the tooling and LLM-integration review (D7719). Acceptance: context-file and uses-file accept the qualifier the operand file binds (`mem.Arena` under `use e.mem`) as well as the full module path, with identical streams; an unknown subject is refused with its own registered code and up to three nearest names from the program's index. Size S. Checked open: `--symbol mem.Arena` is refused and `--symbol e.mem.Arena` answers; the refusal is E-CLI-9999, the subject names no function, type, constant or global of the program, with no fixes and no candidates.

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Code anchors

Files that mention each identifier from the evidence, with hit counts (`git grep -n -F IDENT FILE` to jump). † = over 40 KB, read by region; ‡ = over 120 KB, never read whole.

- `mem.Arena`: `lib/e/ui/control.e`×460‡, `lib/e/ui/datagrid.e`×197‡, `src/main.e`×184‡, `lib/e/ui/overlay.e`×168‡, `lib/e/ui/navigation.e`×158‡, `lib/e/ui/collection.e`×113‡, `lib/e/os/shell.windows.e`×89‡, `lib/e/os/shell.macos.e`×77‡

## Verification

- Every named fixture above must keep passing; add one fixture per checklist line (README §Fixture template).
- Both suites: `tests/selfhost/run.ps1` on Windows, `tests/selfhost/run.sh` on Linux through WSL (README §Build and verify).
- Every emitted record must validate: `python scripts/validate_stream.py`.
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
