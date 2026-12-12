# L287 — YAML 1.1 scalar rules and libxml2 recovery conformance (yaml, xml2)

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 32 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (2026-11-21, merged 080899ea1). This item was DEFERRED by the user and a workflow round ran on it without asking; confirm it is still wanted. Windows fixtures pass (oracle_xml2_html, oracle_xml2, oracle_xml2_xsd, oracle_yaml): Branch is master (99b84b853) plus the six commits cherry-picked from worktree-wf_2a4edd8a-889-10 (a plain merge conflicted, and my first base lagged master), plus five new commits. All verifier gaps below are closed except those under remaining. After the last change I re-ran oracle_xml2_html, oracle_xml2, oracle_xml2_xsd, oracle_yaml, fmt_xml, fmt_xsd_schema, fmt_xsd_types, fmt_yaml and fmt_encode, and they all pass on x64-windows; fmt_gaps_b, x_lint_scan and x_migrate passed once, before the l Remaining: (2) number() on a string is one case short of libxml2 in oracle_xml2, and it is recorded rather than tolerated silently (D7818): number('1e23') gives 44b52d02c7e14af7 where libxml2 and the correctly rounded value give 44b52d02c7e14af6, one ulp high, because e.fmt.xpath accumulates digits in a double. Substituting the correctly rounded str.parse_f64 was tried and measured: it fixes that case but then differs from libxml2 on twenty-one others (for example 0.1234567890123456789, where libxml2 returns ...f661 and the correctly rounded double is ...f65f), so libxml2's XPath number parser is not correctly rounded either and matching it exactly would mean reimplementing its limited-precision parser. The accumulator stays, and the single 1e23 case is the documented deviation. (3) xml_validate corpus still omits three libxml2 quirks: xs:time facets with a zone offset (libxml2 normalises them oddly), base64Binary '-_-_' (libxml2 accepts it), and a maxOccurs=0 element i | (3) e.fmt.xml still refuses a DOCTYPE that declares entities (R expands them; deliberate, XXE-safe). | (4) R yaml loader: multi-line plain/quoted scalars, an anchor on a mapping key, directives, multi-document streams and complex (non-scalar) `?` keys are still Unsupported or unchecked. as.yaml f | (5) XPath numbers with decimal exponent beyond 22 can differ in the last bit from R's MSVC pow; the as.yaml 1e-80 threshold case is unchanged.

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
