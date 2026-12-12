# T116 — lang-stats reports tool failures per harness: rate by month, category, failing commands and repeats

| field | value |
|---|---|
| category | tooling / Project tools |
| score | 0.00 of 1 |
| queue position | 419 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-19 from the harness log analysis (D7720). Acceptance: a FAILURES table per harness gives the failed share of tool calls by month, the shell and edit-tool failure shares, a category for each failure (edit miss, missing path, shell syntax, timeout, compile diagnostic, test failure, denied, interrupted), the most frequent failing commands and diagnostic codes with the catch-all share, runs of three or more consecutive failures, repeated identical commands, and peak context and compactions per session; a failure is read from the harness's own error flag or exit code where it logs one; one fixture transcript per harness pins the table. Size M. Needs T115. Checked open: the figures of D7720 came from a one-off script outside the repository and cannot be rerun; lang-stats has cost, process, repair and delivery tables and no failure taxonomy. Baseline to 2026-11-19: Claude 6.4% of 92,362 calls failed, rising 3.7, 5.3, 5.9, 7.3% from August to November, shell 7.8%, Edit tool 1.6%; the DeepSeek harness 8.6% of 40,032 calls, PowerShell 10.4%, edit tool 8.2%.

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
