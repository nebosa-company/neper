# L311 — survival remainder: coxph, survfit, survreg, survdiff, cox.zph

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.14 of 1 |
| queue position | 65 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> D7366: tmerge event() equal to survival. D7365: tmerge for a time-dependent covariate (tdc) and a cumulative event count (cumevent) equal to survival. D7358: Schoenfeld residuals of Breslow counting-process fits (sums of squares per column) equal to survival. D7330: survdiff with strata equal to survival. D7329: robust variance of counting-process Breslow fits equal to survival. D7328: coxph exact ties (with counting-process data and strata) equal to survival. D7327: coxph with counting-process (start, stop] data and strata, Breslow and Efron ties, equal to survival. Partly done (D6056): e.algo.stat.cox.coxph (Breslow and Efron, one stratum) equals survival on 152 values on Windows (oracle_coxph); Linux pending. D7267, D7270: survdiff for two and for three or four groups with rho (the Fleming-Harrington G(rho, 0) chi-square and p value) equals survival on 80 values (oracle_survdiff). D7268: survfit for one sample (Kaplan-Meier, Greenwood standard error, log, plain and log-log intervals) equals survival on 828 values (oracle_survfit). D7269: the fleming-harrington and fh2 survival types equal survival on 560 more values. D7271: concordance pair counts and C for distinct event times equal survival (100 values). D7275: coxph with strata, an offset and the robust variance (Breslow) equals survival on 162 values (oracle_coxph). D7276: survreg for right-censored data (weibull, exponential, lognormal, loglogistic, gaussian, logistic) equals survival on 205 values (oracle_survreg). D7277: survSplit at cut points equals survival (500 values). D7278: cox.zph (identity, rank, log and km transforms; per-term and global chi-square and p) equals survival. D7279: the martingale and deviance residuals of a Breslow fit with strata and an offset equal survival (168 values). D7282: pyears by a factor (person-years, subjects, events) equals survival (129 values). D7659, D7660: survSplit at cut points with episodes (start-stop data too), and concordance counts and Harrell's C (concordant, discordant, tied in x, tied in time with and without equal x) equal to survival on 25 data sets with tied times and censoring, 3725 values in oracle_concordance. Exists (D7268 to D7282 survfit, Fleming-Harrington, concordance, survSplit, pyears by a factor; coxph_cp, cox_zph, cox_resid, survdiff by strata, tmerge; D7659 to D7660 the tied-time concordance and start-stop survSplit that replace the first two: one copy of each, D7707). Open: exact ties with counting process, frailty, the concordance variance, pyears with a rate table, Original: Open (CRAN rank 200). Large. Read e.algo.stat.survival and survival_trial first; they hold Nelson-Aalen, cumulative incidence, RMST and weighted log-rank tests. Acceptance, equal to survival: coxph (Breslow, Efron and exact ties, strata, offset, counting-process time-varying covariates, robust and cluster variance, frailty), survfit (Kaplan-Meier and Fleming-Harrington, log, plain and log-log intervals, left and interval censoring), survreg (weibull, exponential, lognormal, loglogistic, gaussian, logistic, extreme), survdiff with rho, cox.zph, concordance, survSplit, tmerge, pyears, residual types.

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
