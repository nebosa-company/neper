# L533 — Tensor autograd, convolution and normalisation layers, ONNX inference and safetensors in e.ml

| field | value |
|---|---|
| category | library / Library |
| score | 0.00 of 1 |
| queue position | 397 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | very high — the queue rates this for a frontier model at maximum reasoning; a 27B model should take the smallest checklist line per session and expect several sessions per line |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-19 from the STEM gap sweep (D7717). Acceptance: reverse-mode gradients over n-d tensors with broadcasting equal to PyTorch on a corpus of operations; conv1d and conv2d, pooling, batch and layer normalisation, dropout, embedding and linear layers; a small convolutional network trained on a seeded set matches PyTorch's loss per step from the same initialisation under Adam; an ONNX opset subset reader runs an exported MLP, CNN and transformer block equal to ONNX Runtime within 1e-5; safetensors read and write. Needs L521; shares reverse mode with L284. Size L. Checked open: e.ml.nn has a scalar tape, attention and perceptrons, e.ml.recurrent has LSTM and GRU forward passes, e.gpu.tensor has add and matmul; no conv2d, max_pool, batch_norm, layer_norm, onnx or safetensors in lib.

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
