# L442 — phangorn: phylogenetic inference

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.20 of 1 |
| queue position | 52 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

>  FULL GOLDEN VERIFIED ON WINDOWS 2026-11-23 (D7829): oracle_phangorn ran to completion in chunks - all 1791 cases, every chunk exit 0, 1358 s total - through scripts/run-sliced-fixtures.py, so the phangorn row is no longer a Windows timeout but a verified cross-host golden. Started (D7630 to D7639: the Robinson-Foulds distance of two trees, optimised edge lengths under Jukes-Cantor (optim.pml optEdge), the Jukes-Cantor and general time-reversible (with discrete gamma rates and invariant sites) (F81, K80, HKY, GTR by their rates and frequencies) log-likelihood of a tree (pml), Fitch parsimony score of a binary tree on a DNA alignment with ambiguity codes, Sankoff parsimony with a cost matrix on any tree, upgma and wpgma merge heights and tree length, and dist.hamming and the Jukes-Cantor dist.ml of unambiguous DNA, equal to phangorn on Windows; oracle_phangorn, 1791 values; Linux pending). Open: pratchet and the search, estimating the substitution model parameters, optim.pml, modelTest, bootstrap. Was: Open (CRAN rank 666). Large. Needs L350. Acceptance, equal to phangorn: parsimony and pratchet, pml with JC, F81, K80, HKY, GTR and Gamma and invariant-site rate models, optim.pml, bootstrap.pml, modelTest, NJ and UPGMA from distances, tree and network operations.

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
