# L066 — Safe structured Markdown viewer over e.fmt.markdown and e.ui.control

| field | value |
|---|---|
| category | library / UI |
| score | 0.90 of 1 |
| queue position | 134 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Planning only (D1812). Reference: JustCode src/replytext.js and its unit cases. e.fmt.markdown already provides caller-storage block/inline parsing; e.ui.control has text/rich-text primitives. Reuse these for a generic native viewer with headings, paragraphs, lists, quotes, rules, fenced/inline code, emphasis and selectable text. Render source as data; no script execution, implicit network loads or hidden harness dependencies. P7 hover/docs and T034 may consume this viewer without duplicating parsers. PART (D2880): e.ui.markdown_view builds scene items, accessible nodes, links, selection text and control.RichSpans from a Markdown source (raw HTML and reference links literal, images alt text, link policy and scheme allowlist), 40 checks vs markdown-it-py. NOT DONE: a window-level check, shaped-text measurement (fixed one-advance grid), tables. PART (D3304): GFM pipe tables in e.ui.markdown_view (Table/Row/Cell nodes, alignment, selected_text, rich_spans); ui_markdown_view 12 documents match markdown-it-py. Missing: window-level check, shaped-text measurement, content-sized columns. PART (D3603): host text measurement callback and content-sized table columns; ui_markdown_view_fit 12 documents vs a markdown-it-py model. Missing: a real shaper behind the callback, window-level pointer/clipboard check. PART (D4607): ui_markdown_view_window drives the real widget runtime: safe link action once under HostActivated, DisplayOnly/javascript:/data: not pressable, selection to clipboard round trip. Missing: a real shaper, pointer-capturing draw region.

## Remaining work

The queue's own gap clause, split into checklist lines. Each line is one session's target.

- [ ] the integrated viewer, explicit display-only versus host-activated link policy, accessible structure, bounded parsing/layout, literal raw-HTML and unknown-syntax fallback
- [ ] deterministic layout/input checks for malicious markup, links and code containing Markdown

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
