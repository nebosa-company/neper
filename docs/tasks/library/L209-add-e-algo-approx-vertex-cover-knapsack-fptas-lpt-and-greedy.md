# L209 — Add e.algo.approx: vertex cover, knapsack FPTAS, LPT and greedy makespan, half-approx max-cut

| field | value |
|---|---|
| category | library / Algorithms |
| score | 0.80 of 1 |
| queue position | 251 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (D6650). e.algo.approx has vertex_cover (maximal matching, ratio 2), list_schedule (2 - 1/m) and lpt (4/3 - 1/(3m)) for makespan, knapsack_fptas ((1 - eps) of the optimum) and max_cut (local search, half), each with a ratio function and checked against brute-force optima on 40 seeded small instances; set_cover and bin_pack wrap e.algo.combopt with their ratio bounds (fixture algo_approx passes on Windows; Linux pending). Open: a brute-force optimum check for the set-cover wrapper, bin packing against the true optimum instead of the size lower bound, and a Christofides wrapper. Was: Opened 2026-11-03 from docs/algos-2.md:86 by the single-list audit; not previously a queue row. Acceptance: Each routine returns a solution plus its proven ratio bound and is checked against a brute-force optimum on small instances (cost <= ratio * OPT). Set-cover and bin-pack wrappers reuse e.algo.combopt (set_cover_greedy, bin_pack_ffd, Christofides) instead of reimplementing. Size M. Checked open: grep lib for vertex_cover, fptas, lpt, makespan, longest processing: no hits; combopt only has set_cover_greedy/bin_pack_ffd/tsp_*; not in queue.tsv or work-done.jsonl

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
