# L283 — CommonMark and GFM conformance with xml, latex and man renderers (commonmark)

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.90 of 1 |
| queue position | 7 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Nearly complete (2026-11-23, D7811). The acceptance is conformance, and the conformance corpus passes in full on both hosts: oracle_commonmark runs 5192 cases - every CommonMark spec example, the GFM extension examples (tables, strikethrough, autolink, tasklist, tagfilter), the smart-punctuation examples and the cmark-gfm regression corpus - through all four renderers (markdown_html, markdown_xml, markdown_latex, markdown_man) with the options fixed per case (hardbreaks, smart, normalize, sourcepos, footnotes, width, extension mask), and reports 0 failures on x64-windows and on x64-linux (1 s). The implementation behind it is e.fmt.commonmark (commonmark.e, commonmark_block.e, commonmark_inline.e, commonmark_punct.e, commonmark_tree.e and commonmark_text.e, about 140 KB), not the older e.fmt.markdown, whose documented limits (reference links, entities and raw HTML read as text) are a separate module used by ui/markdown_view and are outside this acceptance. Remaining: a fuzz pass over inputs outside the spec corpus, and an explicit check that sourcepos and width are exercised outside the spec cases. RESUMED 2026-11-23 by user decision after the earlier agent left it deferred without noticing that the work had landed (D7810). Acceptance: all CommonMark spec examples and the GFM extension examples render to the html that commonmark gives; markdown_xml, markdown_latex and markdown_man equal commonmark on the same corpus; source positions and smart punctuation options match.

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
