# T117 — The agent routes bound tool output and rule out polling loops

| field | value |
|---|---|
| category | tooling / Project tools |
| score | 0.00 of 1 |
| queue position | 420 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-19 from the harness log analysis (D7720). Acceptance: AGENTS.md and the skills state an output bound for search and dump commands (a match cap or a line cap) and that a listing is fetched once in a session, not polled; the hooks of T111 enforce the bound where a harness has hooks; the average result size and the repeated-command count of T116 are the measure, each with a stated target. Size S. Needs T116. Checked open: Codex's average tool result is 3.4 KB against 1.2 KB for Claude and 1.1 KB for the DeepSeek harness, with 5,172 results over 30 KB, mostly rg with context lines and PowerShell dumps; one gh issue list command recurs about 1,030 times and one emit command 1,272 times in the Codex logs. The Codex counts include history replayed into forked sessions (T115).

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
