# L212 — Add classical MDS and Johnson-Lindenstrauss random projection to e.ml.reduce

| field | value |
|---|---|
| category | library / Algorithms |
| score | 0.30 of 1 |
| queue position | 252 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (D6649). e.ml.mds.cmdscale (classical MDS by double-centring and the Jacobi eigen decomposition) equals base R cmdscale on Windows: eigenvalues and coordinates up to sign (oracle_cmdscale, 46 values; Linux pending), and jl_dimension(n, eps) gives the Johnson-Lindenstrauss bound 4 ln n / (eps^2 / 2 - eps^3 / 3). Open: metric and non-metric MDS by stress majorisation (SMACOF) matching scikit-learn stress, Gaussian and sparse random projection preserving distances on a seeded set. Was: Opened 2026-11-03 from docs/algos-2.md:244 by the single-list audit; not previously a queue row. Acceptance: mds embeds a distance matrix with stress matching scikit-learn on fixtures; jl_dimension(n, eps) and Gaussian/sparse random_projection preserve pairwise distances within (1+-eps) on a seeded test set. Size S. Checked open: grep lib for multidimensional scaling, johnson-lindenstrauss, random_proj: only an LSH note in algo/sketch.e; e/ml/reduce.e fns are pca, tsne, umap, frequent_directions only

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
