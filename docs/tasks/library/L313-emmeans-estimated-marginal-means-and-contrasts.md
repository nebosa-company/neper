# L313 — emmeans: estimated marginal means and contrasts

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.25 of 1 |
| queue position | 47 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

>  WINDOWS COVERAGE 2026-11-23 (D7835): oracle_emmeanscontr completed entire on x64-windows - all 16365 cases, every chunk exit 0, 3241 s - through scripts/run-sliced-fixtures.py, after being a >700 s timeout in the single-process pass. This says nothing new about correctness (the fixture was already green on Windows) but it means the contrasts row no longer has an unverified corner hidden behind a timeout. D7364: Tukey-adjusted odds ratios and Poisson rate ratios equal to emmeans. D7363: pairwise odds ratios of a logistic glm (estimate, SE, z ratio, p value) equal to emmeans. D7362: emmeans of a Poisson glm (link and response scales) equal to emmeans. D7361: emmeans of a logistic glm (link-scale means with z-based standard errors and the response-scale probabilities, delta-method SE and intervals) equal to emmeans. D7360: response-scale means for sqrt and log10 response transformations equal to emmeans. D7359: response-scale means of a log-response lm (type = response: estimate, delta-method SE, interval) equal to emmeans. D7340: eff_size of the pairwise contrasts (d, SE and t interval) equal to emmeans. D7339: joint_tests of an additive lm (F ratio and p value per term) equal to emmeans. D7338: the scheffe adjustment for pairwise contrasts equal to emmeans. Partly done (D6058): e.algo.stat.emmeans gives lm EMMs, SEs, pairwise contrasts and Tukey, Holm, Bonferroni, Sidak adjustments equal to emmeans on 8 models on Windows (oracle_emmeans); Linux pending. D7272: the trt.vs.ctrl, revpairwise, consec, eff and poly contrast families (estimates and standard errors, adjust none) equal emmeans on 8 more models (424 values). D7280: emtrends of lm(y ~ A * x) (the slope within each level and the pairwise slope differences, estimates and standard errors) equals emmeans on 152 values. D7667 to D7688: the coefficient matrices of the pairwise, revpairwise, trt.vs.ctrl, trt.vs.ctrlk, consec, eff, del.eff, poly, mean_chg and identity contrast methods for 3 to 7 levels, and their estimates, standard errors, t ratios, p values and Tukey, Scheffe, Bonferroni, Sidak and Holm p values for a one-way lm with covariates, an additive second factor or an interaction (Scheffe not compared for eff and del.eff there), equal emmeans (10044 values, oracle_emmeanscontr). Open: model-frame grid, mixed models, glm contrasts beyond a one-way logistic model, D7671: the many-to-one Dunnett adjusted p, both the dunnettx approximation (exact to 1e-9) and the mvt integral (to 2e-3 of emmeans' simulated value), 82 values in oracle_emmeansdunnett. Open: mvt for other contrast families, joint_tests, eff_size, regrid. Original: Open (CRAN rank 192). Large. Needs L300 for Anova machinery and L301 for the mvt adjustment. Acceptance, equal to emmeans for lm and glm fits (and lmer once L274 lands): ref_grid, emmeans, emmip data, pairs, contrast methods (pairwise, revpairwise, trt.vs.ctrl, dunnett, poly, consec, eff), adjustments (tukey, sidak, bonferroni, holm, scheffe, mvt), joint_tests, emtrends, eff_size, regrid and the response-scale transforms.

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
