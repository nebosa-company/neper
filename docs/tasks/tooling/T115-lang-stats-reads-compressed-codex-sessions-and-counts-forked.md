# T115 — lang-stats reads compressed Codex sessions and counts forked history once

| field | value |
|---|---|
| category | tooling / Project tools |
| score | 0.00 of 1 |
| queue position | 89 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-19 from the harness log analysis (D7720). Acceptance: scripts/lang-stats.py reads *.jsonl.zst under the Codex sessions and archived_sessions folders, through the Node zstd path it already uses for the DeepSeek harness; an item a forked session inherited is counted in the session that made it and nowhere else; a session with no call of its own lands nothing; the Codex columns carry numbers for the period the sessions cover, and a note prints when a store holds files the script cannot read. Size S. Checked open: all 2,128 Codex session files on this machine are .jsonl.zst and the all-time run prints a dash in every Codex column; 870 files are forks, 1,175 hold no tool call of their own, and 2,200 of 3,218 aborted-before-dispatch results are inherited. T112 needs this for Codex.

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
