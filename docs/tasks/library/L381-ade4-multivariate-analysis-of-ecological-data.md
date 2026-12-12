# L381 — ade4: multivariate analysis of ecological data

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.60 of 1 |
| queue position | 31 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial (D7148 to D7152, D7158, D7160, D7161: as.dudi, dudi.pca, dudi.coa, dudi.acm with its correlation ratios, bca, wca, coinertia (main branch), procuste with rotations, dudi.fca, rlq and dudi.mix (quantitative and unordered factors) equal to ade4 including axis signs on Windows; oracle_ade4_dudi; Linux pending). Open: dudi.mix polynomial coding of ordered factors and add.square, coinertia when both tables have more columns than rows, the fuzzy-variable preparation helpers (prep.fuzzy.var and friends), and the other ade4 analyses. Very large upstream; overlaps FactoMineR and vegan. Round 3 (2026-11-20, merged 91c202806; Windows only; item stays open): Equal to R by oracle_ade4_dudi: as.dudi, dudi.pca, dudi.coa, dudi.acm, bca, wca, coinertia (both branches), procuste, dudi.fca, rlq, dudi.mix (ordered factors and add.square), prep.fuzzy.var with dudi.fpca, dudi.pco, dudi.hillsmith, prep.binary and prep.circular; not covered: statis, mfa, pcaiv, cca, discrimin, dpcoa, niche, ktab and the dist.* family, and Linux is unverified. Remaining: (1) The queue item and docs/tasks/library/L381 file contain no Acceptance list and no 'Workflow round 2026-11-19 ... Remaining' or 'Re-scored 2026-11-20' evidence (score 0.42, evidence ends at 'Open: ...' | (2) tests/oracle/ade4_dudi.json is 2.33 MB (3769 cases), over the 2 MB limit; split it (for example prep/fuzzy/binary/circular and pco/hillsmith into a second oracle file) or reduce case counts. | (3) Still open per the evidence: dudi.mix polynomial coding of ordered factors and add.square, coinertia when both tables have more columns than rows, and the other ade4 analyses; the score 0.42 reflects  | (4) Linux closed 2026-11-22: oracle_ade4_dudi runs on x64-linux (2 s) and exits 0. | (5) closed with (4): the Linux run is the one recorded there. | (6) I only used about 6 fresh seeds' worth of draws (seeds 4242 and 99, plus 12 unquantised mix draws), so sign matches on other data are not proven, but nothing is known to fail. | (7) Not ported, exotic extras outside the cran-gaps list, skipped on purpose: dudi.nsc, dudi.dec, dudi.dist, discrimin, pcaiv, mcoa, statis, niche tools, witness, the other prep.fuzzy.* variants, and the  | (8) oracle_ade4_dudi.json is about 2.3 MB, above the roughly 1.5 MB guideline; the cases repeat each table in their args.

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
