# Sliced fixture coverage

Fifteen R-oracle goldens cost seconds to minutes *per case*, so a single-process run of the whole file
cannot finish inside a suite budget (D7821 measured them at over 700 s each on x64-windows). Their
fixtures accept a case range - `<first> <count>` (D7823) - and `scripts/run-sliced-fixtures.py` walks
a golden in chunks, each chunk its own process with its own timeout:

```sh
python scripts/run-sliced-fixtures.py                      # every sliced golden, host target
python scripts/run-sliced-fixtures.py ghyp2 --from 1300 --chunk 16 --timeout 1200 --log chunks.tsv
```

A chunk fails if any case in it fails; `--log` records every finished chunk so an interrupted sweep
resumes instead of restarting (and only skips a chunk when *every* case in it passed, D7830).

## State on 2026-11-23 (x64-windows)

Verified means every listed case ran with exit 0 through this runner. The rest are in progress or
not yet started; nothing here is skipped permanently - every case stays reachable.

| golden | cases | verified | wall clock | remarks |
|---|---|---|---|---|
| `emmeanscontr` | 16365 | **16365** | 3241 s | whole golden, ~0.2 s per case |
| `ghypfit` | 2289 | **2289** | 5797 s + 544 earlier | whole golden, in two runs |
| `ghyp2` | 2570 | **2570** | 1392 s (cluster) | whole golden, verified case by case across seven runs |
| `phangorn` | 1791 | **1791** | 1358 s | whole golden |
| `lavaan_cfa` | 974 | **974** | 2678 s | whole golden |
| `fieldssp` | 547 | **547** | 6049 s | whole golden, ~21.7 s per case |
| `rugarch` | 493 | **493** | 1337 s | whole golden after the fast exp/log fix (D7849); was ~11.7 h for the first third |
| `ghyphess2` | 448 | **448** | 2890 s | whole golden |
| `ghyphess` | 420 | **420** | 2613 s | whole golden |
| `ghypcdf` | 300 | **300** | 1383 s | whole golden |
| `ordinal3` | 183 | **183** | 1102 s | whole golden (predates `--log`, evidence is the run's own line) |
| `mgcv_reml2` | 106 | **106** | 934 s | whole golden, ~9 s per case |
| `ghypnfit` | 30 | **30** | 5182 s | whole golden, ~170 s per case |
| `ghypnfit2` | 30 | **30** | 4207 s | whole golden, ~90 s per case |
| `mirt` | 112 | **112** | 1990 s | whole golden after the fast exp/log fix (D7848, D7849) |

**All fifteen goldens are verified whole on x64-windows** - 26 658 of 26 658 cases. `mirt` and `rugarch` were re-verified after the fast exp/log change (D7848, D7849): `mirt` 112/112 in 1990 s and `rugarch` 493/493 in 1337 s, the latter down from hours per shard.

Run `scripts/check-sliced-coverage.py` to recompute this table from the chunk logs, or with `--fail-on-gap` to make partial coverage an error.

## What the numbers say

- The "pathological" label is per *case*, not per golden. `phangorn` and `ghypcdf` walk their whole
  lists in about twenty minutes; `ghypcdf`'s cost is concentrated in a couple of chunks.
- Chunk size should follow the measured per-case cost: 16 for `ghypfit`-class goldens (5-9 s a case),
  4 for the 19-29 s class, 2 for the 90-121 s class. The 1200 s timeout leaves headroom either way.
- Total remaining work for the queued goldens is on the order of ten hours of CPU on one core; split
  across several concurrent runs (`--log` files are independent) the wall clock is a few hours.

## Regenerating this table

The verified counts come from the chunk logs: every `sweep*.tsv` line whose fourth field is `0` covers
`count` cases from `start`. `ordinal3`'s run predates `--log`, so its number is from the run's own log
line ("passed 183 cases in 1102s").
