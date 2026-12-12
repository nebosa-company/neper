# T112 — Agent-route adoption is scored on the measured numbers, not on what the docs mention

| field | value |
|---|---|
| category | tooling / Tooling |
| score | 0.00 of 1 |
| queue position | 90 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-19 from the tooling and LLM-integration review (D7719). Acceptance: scripts/lang-stats.py writes the adoption measures for a window (context at a landing turn, reads per edit, script share, repeated-code share) in a machine-readable form; T026 and T036 state a target for each and are scored against it; the route check prints the trend. Size S. Checked open: for the 14 days to 2026-11-19 Neper's context at a landing turn was 430 K tokens (Dart 320, Python 198, JS 122), reads per edit 4.5, repeated codes 56.2% and script share 8%; T026 stands at 0.85 on evidence that quotes 515 K from September, and check_agent_routes.py tests only that the routes are written down. Measured 2026-11-19 over every log (D7720): the average context per request is about 413 K tokens for Claude, 419 K for the DeepSeek harness and 135 K for Codex; lang-stats reads no Codex session until T115 lands.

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
