# Regenerating the R-oracle goldens

The goldens in `tests/oracle/*.json` are **serialized R answers**. The test suite never runs R: a
fixture loads the JSON and compares our numbers with R's. R is needed only to create or refresh a
golden, which is why this document exists — on this machine most goldens can no longer be
regenerated (see the inventory below), so the committed JSON is the only record of what R said.

## Recipe

```sh
# 1. the group's script holds the inputs and the R call per case
$EDITOR scripts/r_oracle/groups/<group>.R

# 2. install the R version and the packages the golden's meta names, into one library
Rscript -e 'install.packages(c("GeneralizedHyperbolic", "DistributionUtils"), lib="D:/tools/R/library")'

# 3. generate: R_ORACLE_LIB points at that library, the group name is the argument
R_ORACLE_LIB=D:/tools/R/library Rscript scripts/r_oracle/generate.R <group>

# 4. validate the result without R, then run the fixture
python scripts/check_oracle_goldens.py <group>
scripts/check-fixture.sh oracle_<group>
```

`generate.R` sources the group script with `local = new.env(parent = globalenv())`, so a group file
assigns with `<-` and never `<<-`; `case(fn, args, want, rel, abs, input)` is the constructor, and
`rel = 0, abs = 0` means bit-exact.

## Inventory (2026-11-23)

- **872 goldens**, 1 356 691 cases.
- **291 distinct R packages** are named in their `meta` blocks.
- **234 of those packages are missing** from `D:/tools/R/library`, so **668 goldens cannot be
  regenerated here**; 204 can.
- Two R versions are in play: `4.6.1 (2026-06-24 ucrt)` for 839 goldens and `4.6.2 (2026-10-29
  ucrt)` for 33. A regeneration necessarily mixes versions unless the older one is reinstalled -
  record which version produced a golden rather than assuming.

`python scripts/check_oracle_goldens.py` recomputes the provenance half of this (it fails a golden whose
`meta` lacks the R version or the package versions).

## Rules for touching a golden

1. **Keep one case per line.** A golden rewritten onto a single line hides every future diff; the
   `copula` incident (D7812) is the cautionary tale, and the checker warns when the raw text and the
   case count disagree.
2. **Never widen a tolerance to hide a mismatch.** Measure the gap, decide whether it is our
   arithmetic or the reference's, and record the number and the reason in `docs/decisions.md`
   (D7812-D7817 are six examples, each a single case at the 1e-9 edge).
3. **Delete a case that cannot fail.** A relative tolerance of 1 accepts any answer; `gslhyp` had
   162 of them and the checker now rejects the shape (D7832). Fewer cases and more proof beats the
   reverse.
4. **Do not "fix" a quirk.** Some goldens encode a quirk of the reference rather than the truth
   (libxml2's non-correctly-rounded `number('1e23')`, D7818). Document the deviation; do not weaken
   the code to reproduce it.
5. **Run the checker before committing.** It needs no R and takes a second.

## When a golden cannot be regenerated

That is the normal state for two thirds of them. Treat the JSON as read-only evidence: you may fix a
documented tolerance for a measured reason, and you may remove a case that cannot fail, but a case
whose answer is wrong cannot be re-derived without the package. If a package is genuinely needed
again, installing it and regenerating is a one-line recipe, not a rewrite.
