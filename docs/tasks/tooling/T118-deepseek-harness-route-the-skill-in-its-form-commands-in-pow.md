# T118 — DeepSeek harness route: the skill in its form, commands in PowerShell, and a route check

| field | value |
|---|---|
| category | tooling / Tooling |
| score | 0.00 of 1 |
| queue position | 421 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-19 from the harness log analysis (D7721). Acceptance: the one skill source of T111 also renders the DeepSeek harness's skill; AGENTS.md and the skills give each routed command in PowerShell form beside the POSIX one, through the PowerShell entry point of T108; scripts/check_agent_routes.py checks the harness's skill as it checks the others; the harness's context-file calls and failing compiles per 1,000 calls in T116 are the measure, each with a target. Size S. Needs T108, T111 and T116. Checked open: the harness reads the workspace AGENTS.md and its shell tool is pwsh, while AGENTS.md and the skill name no PowerShell command; in its 50 sessions of 2026-11-03 to 2026-11-08 it never called context-file, read files through the shell 2,267 times and had 595 failing results carrying a diagnostic in 40,032 calls, about 15 per 1,000 against about 4 for Claude.

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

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
