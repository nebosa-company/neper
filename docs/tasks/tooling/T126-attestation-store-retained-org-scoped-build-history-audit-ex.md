# T126 — Attestation store: retained org-scoped build history, audit export, metered ingest

| field | value |
|---|---|
| category | tooling / Tooling |
| score | 0.00 of 1 |
| queue position | 129 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened by D7823 after the commercial review of docs/gtm/strategy.md: the first paid surface is the retained record, not the agent, so this row sits above T032's MCP share token and audit trail. Acceptance: a service that ingests one `x.agent.receipt` per verified build (D2327) and stores it append-only, keyed by the `.em` hash and the change contract hash; queries by artifact hash, by contract, by org and by time range; a per-org retention policy (default 90 days, max 7 years) with a documented deletion that is itself recorded; an export an auditor accepts (the signed release-provenance envelope T066 produces, plus a CSV/JSONL index) and a verification URL that resolves a stored build to its receipt without needing the toolchain; org scoping with RBAC over who may ingest, read and export, and the per-org metering the invoice is computed from; ingest is a POST over e.net.http with an API token, storage is e.db (Postgres), the retention sweep is an e.task. Size L. Checked open 2026-11-23: `lib/x/agent/receipt.e` is a value type with no server; `tools/neper-agent-host/` (T042's reference host, score 0.6) does not exist; T042's trusted host and T066's envelope export (score 0, order 340) are the only adjacent rows; T032 (score 0) is the share-token and audit taxonomy, not retention; `git grep -n 'attestation store'` finds nothing outside this row. Not to be gated on the free export: T066 stays free and local, this row sells retention, org scoping and audit evidence (strategy §8).

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Code anchors

Files that mention each identifier from the evidence, with hit counts (`git grep -n -F IDENT FILE` to jump). † = over 40 KB, read by region; ‡ = over 120 KB, never read whole.

- `x.agent.receipt`: `scripts/receipt_fixture_template.e`×2, `scripts/receipt_reference.py`×1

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
