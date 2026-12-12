# Self-host suite environment (Windows)

What the Windows suite needs beyond a plain shell, measured on 2026-12-06 during the
L306/L407 work. Without these, fixtures fail with misleading codes rather than at the
gate that would name the cause.

## PATH additions

| directory | why |
|---|---|
| `C:\Program Files\Git\bin` | `run.sh`'s parity and parsing helpers (`sh`, `sed`) when a POSIX shell is used for the Linux side or parity checks |
| `D:\tools\duckdb` | `x_duckdb` loads `duckdb.dll` at run time; without it the fixture exits `-1073741515` (DLL not found) |
| `D:\tools\python312` and `D:\tools\python312\Scripts` | the suite shells out to bare `python` for the checker scripts and `library_fixtures.py` |

## Writable temp

`build/bootstrap.ps1` builds the C bootstrap with MSVC `cl`, which needs a writable
`TEMP`/`TMP`. Point both at `build\tmp-link` (create it first). `TEMP` is also the
directory `scripts/run-sliced-fixtures.py` defaults to.

## Fixture write confinement

The fixture processes are denied writes outside the workspace. `fs_basics` exits 143
when it expects `fs.Invalid` from a cross-volume `replace` and gets `Denied` instead;
the runner takes its "one volume" skip when `LOCALAPPDATA` points at a directory on the
workspace volume (for example `build\localappdata`). That is a sandbox artifact, not a
Neper behaviour change.

## Invocation

```powershell
$env:Path = "C:\Program Files\Git\bin;D:\tools\duckdb;D:\tools\python312;D:\tools\python312\Scripts;$env:Path"
$env:TEMP = "$PWD\build\tmp-link"; $env:TMP = $env:TEMP
$env:LOCALAPPDATA = "$PWD\build\localappdata"
$env:NEPER_JOBS = 2
Remove-Item -Recurse -Force build/windows/tests/selfhost/fs-scratch -ErrorAction SilentlyContinue
pwsh -File tests/selfhost/run.ps1
```

`run.ps1` gates, in order: suite parity, oracle goldens, the CRAN backlog, the C
bootstrap, the compiler build, module surfaces, library fixtures, then the fixtures.
The compiler for a single fixture can be built with
`build/windows/tests/selfhost/neper-self.exe emit-executable <fixture>/src/main.e . x64 windows <out>.exe`
(add `--release` for timings); a self-hosted compiler build needs `--arena 12g`.

The slow R-oracle goldens are not suite fixtures: `scripts/run-sliced-fixtures.py`
walks them in bounded chunks (see `docs/sliced-fixtures.md`, including the per-fixture
`CHUNK`/`SPANS` sizing and the measured ghyp costs).
