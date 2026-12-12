# C304 — every src file with no or little coverage has a fixture that reaches it

| field | value |
|---|---|
| category | compiler / Hardening |
| score | 0.70 of 1 |
| queue position | 311 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | high — rated for a frontier model; one checklist line per session, thinking budget unlimited |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Partial. Baseline now 82.8% (4,172 runs): main.e 69.2%, tool.e 88.2%; still unreached in main.e: hot-load paths, wasm and device commands, compare-manifests. Earlier 81.3% (3,863 runs): main.e 62.9%, tool.e 87.5%; earlier 79.7%: main.e 62.4%, tool.e 68.9%, emit_x64.e 84.7%, disasm_x64.e 46%; binary.e was a line-table artifact and is fixed in the report; platform.e keeps one line (platform.wasi.e is the wasm variant), a candidate for the exempt list; glsl.e and msl.e stay blocked by the valgrind gpu_* abort. Next: main.e and tool.e uncovered functions (query_file, apply_plan paths, write_check_message, explain_json, contract_facts, index_*), then disasm_x64 forms. Earlier: replaying the tooling corpus in coverage-run.sh (self-test, tokens/parse/fmt-file/index-file/explain-file/context-file/uses-file/plan-rename-file/build-manifest-file/query-batch/dis-file, eval, run, test-file, test-project, check-project, index-project) lifted the baseline to 76.3%: main.e 50.7%, tool.e 60.5%, emit_a64.e 88.7%. Still unreached in main.e: apply-plan, compare-manifests, fmt-project, test-impact-file, emit-shared-library, wasm run, hot-load paths and the CLI error paths. Entry points found and added to scripts/coverage-run.sh on a 5-run sample: emit-object x64/aarch64 linux (object_elf 79%), aarch64 none/neperos (link_image_a64 78%), wasm32 --threads --source-map (wasm_threads 100%, wasm_map 97%), dis-file --json (disasm_x64 45%). glsl.e stays 0%: every gpu_* fixture aborts valgrind with an aspacem out_of_memory on all targets, so it needs the D776 instrumented route. Still open: tool.e, emit_a64, main.e, platform, binary, msl, emit_x64 and the test/run/eval/index/fmt commands. Original baseline (2026-11-11, 3,702 runs, 65.5%) glsl.e, disasm_x64.e, object_elf.e, wasm_map.e and link_image_a64.e are 0%, wasm_threads.e 10%, tool.e 12.9%, emit_a64.e 25%, main.e 32%, platform.e 33%, binary.e 48%, msl.e 54%, emit_x64.e 56%. The --gpu glsl fixtures sampled never reached glsl.e, so find the entry point for each (a command, a flag, a target such as aarch64 none or neperos) and add a fixture or conformance case that fails if it breaks. Cover the neper test, run, eval, index and fmt commands and the CLI error paths in main.e and tool.e. State 2026-11-18 (from the coverage session's handover): committed floor 82.5 (8578284be), last committed measurement 82.8%, last measured 85.7% = 63,126/73,636 lines over 4,368 runs (before the c_* compare-manifests runs were fixed); local unpushed commits 526069ac9, 7927066ba, 7282a9667, 7f039f078, d3fd0c643, 8578284be; uncommitted scripts/coverage-run.sh (+44: dev_spv/msl/glsl, w_run, hot_*, c_* runs). Open instruction: re-run, merge, commit floor 85.0 only if the merged total supports it. Gaps: glsl.e 0% (check dev_glsl_* on wasm32 with --uncovered), main.e 73.2% (emit_diagnostic/print_*_diagnostic, load_wave_artifacts, apply_plan edges), disasm_x64 46.2%, msl 80.8%, wasm_code 76.9%, stats 77.1%, source 73.4%, artifact_hash 73%, resolve 81%, spirv 93.5%, tool 89.0%; platform.e last line is an exempt candidate.

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Decisions to read first

Read each row in full (`sed -n 'START,+60p' docs/decisions.md`). They record why the delivered shape is what it is; a change that contradicts one needs a new row that supersedes it.

- `D776` — `e.test.fuzz` and `e.test.coverage` deliver their runtime halves (`docs/decisions.md:14604`)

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
