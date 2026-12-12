# T111 — Claude Code integration: a project skill and hooks that enforce the agent routes

| field | value |
|---|---|
| category | tooling / Tooling |
| score | 0.00 of 1 |
| queue position | 88 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-19 from the tooling and LLM-integration review (D7719). Acceptance: one skill source renders both .opencode/skills/neper/SKILL.md and .claude/skills/neper/SKILL.md; project hooks refuse a shell heredoc or script that carries old/new replacement strings, refuse a whole-file read of docs/decisions.md with a pointer to the digest, and answer a read of a large .e file with the context-file line for it; scripts/check_agent_routes.py checks the Claude skill and the hook file as it checks the OpenCode skill. Size M. Checked open: .claude holds settings.local.json and worktrees only; the skill and the route check cover OpenCode alone (T036), so the rules in AGENTS.md are prose for Claude Code sessions. Measured 2026-11-19 (D7720), tool calls in the Claude logs from 2026-08-24, all projects: 17,194 shell commands with sed -i, 12,292 Python patch scripts and 14,559 heredoc file writes against 6,762 Edit calls and 49 patch.exe calls; in November 8,374 sed -i against 2,181 Edit; context-file was called 9 times.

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
