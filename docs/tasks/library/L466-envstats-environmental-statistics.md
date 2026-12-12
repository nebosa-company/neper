# L466 — EnvStats: environmental statistics

| field | value |
|---|---|
| category | library / CRAN parity |
| score | 0.30 of 1 |
| queue position | 46 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> D6723: e.algo.stat.envstats has rosnerTest, tolIntNormK (one-sided content, Wald-Wolfowitz, expectation) and predIntNormK (one future mean, Bonferroni), equal to EnvStats on 1852 values on Windows (oracle_envstats); Linux pending. D6738: kendallTrendTest (S, tau, Theil-Sen slope and intercept, tie-corrected variance, z, p, slope interval) equals EnvStats on 600 values. D6739: kendallSeasonalTrendTest with independent observations equals EnvStats on 650 values. D6740: gofTest for the normal and lognormal distributions (sw, sf, ad, cvm, lillie, skew, ppcc) equals EnvStats on 280 values. D6751: tTestPower, tTestN, ciNormHalfWidth and ciNormN equal EnvStats on 480 values. D6760: propTestPower (one-sample approximate and exact, two-sample) and propTestN (approximate) equal EnvStats on 314 values. D6761: ciBinomHalfWidth (score, exact, adjusted Wald and Wald, one and two samples) equals EnvStats on 200 values. D6762: ciBinomN equals EnvStats on 120 sizes. D6763: the exact one-sample propTestN equals EnvStats on 28 sizes. D6764: predIntNormN (Bonferroni) equals EnvStats on 62 sizes. D6765: tolIntNormN equals EnvStats on 75 sizes. D6766: predIntNormTestPower for one future mean equals EnvStats on 100 values. D6767: linearTrendTestPower and linearTrendTestN equal EnvStats on 240 values. D6768: aovPower and aovN equal EnvStats on about 200 values, then on 1100 more (about 500 aovN sizes and 500 linearTrendTestN sizes agree, so the step-function side rule holds). D6769: ciNparConfLevel and ciNparN equal EnvStats on 300 values. D6770: tolIntNparConfLevel, tolIntNparN, predIntNparConfLevel and predIntNparN equal EnvStats on 600 values. D6771: gofTest for the exponential and gamma distributions (sw, sf, ad, cvm, ppcc) equals EnvStats on 240 values. D6772: kendallSeasonalTrendTest with serial correlation (chi-square, z, p, S, var.S, tau, slope, intercept) equals EnvStats on 60 tables. D6787: gofGroupTest (normal, sw/sf/ad/cvm, both ws scores) equals EnvStats at 1e-4 on 40 draws. D7391: enorm (mean and variance intervals), eexp and epois (exact chi-square intervals), two-sided, lower and upper, equal EnvStats on 60 samples. D7392: egamma (mle, bcmle, mme) equals EnvStats on 30 samples. D7393: eweibull (mle) and elnorm (mvue, mle) equal EnvStats on 30 samples. D7394: eqnorm and eqlnorm with exact non-central t limits (two-sided, lower, upper) equal EnvStats on 40 samples. D7395: tolIntNorm and predIntNorm on data (content and expectation, k and n.mean, all three interval types) equal EnvStats. Open: the other power and sample-size functions, its serial-correlation interval, exact two-sided tolerance and multiple-prediction factors, estimation for the supported distributions with Kaplan-Meier, ROS and MLE censored methods, other confidence intervals, gofTest and gofGroupTest, trend tests including kendallSeasonalTrendTest, power and sample-size functions. Original: Open (CRAN rank 708). Large.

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
