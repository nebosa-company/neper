# L316 — igraph: deterministic structure and community detection

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.10 of 1 |
| queue position | 70 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partly done (D6061, D7266: triad_census, which_mutual, bridges, edge_connectivity, vertex_connectivity, similarity invlogweighted, motifs of size 3 and dominator_tree equal igraph, 1612 values): e.algo.graph.metrics has transitivity (global, local, average), coreness, degree assortativity, jaccard and dice similarity, eccentricity, radius and diameter, equal to igraph on 585 values on Windows (oracle_igraph); Linux pending. Open: walktrap, fast_greedy, infomap, optimal, gomory_hu_tree, cohesive_blocks, directed motifs and weighted forms. Original: Open (CRAN rank 109). Mid to large. Louvain, Leiden, label propagation, Girvan-Newman, centralities, isomorphism and flows exist under e.algo.graph. Acceptance, equal to igraph: cluster_walktrap, cluster_fast_greedy, cluster_infomap, cluster_optimal; assortativity and assortativity_degree, transitivity (global, local, average), coreness, dominator_tree, motifs and triad_census, similarity (jaccard, dice, invlogweighted), eccentricity, radius, bridges, gomory_hu_tree, which_mutual, edge_connectivity, vertex_connectivity, cohesive_blocks.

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
