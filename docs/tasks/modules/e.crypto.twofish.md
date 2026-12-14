# e.crypto.twofish — 19 of 19 declarations missing

| field | value |
|---|---|
| file to create | `lib/e/crypto/twofish.e` |
| plan row | layer 2, surface `source`, milestone none, schedule `later` |
| blocked by | nothing recorded in `modules.json` |
| unmet dependencies | none — every dependency has source |

## Definition of done

Implement **exactly** the public fence below in `lib/e/crypto/twofish.e`; nothing more, nothing less, same spelling, same order. A module is delivered only when `python scripts/check_module_surfaces.py` finds every declaration, its `modules.json` row moves to `surface:"source"` in the same commit, and a `link/<module>` fixture proves the behaviour on both hosts (README §Fixture template).

## Dependencies

| dependency | surface | source file | layer |
|---|---|---|---|

The module may `use` only these (`scripts/check_module_plan.py` enforces it). Layer 2 may depend on layers [0, 1, 2].

## Public API fence (verbatim from `docs/module-apis.md`)

```neper
error Invalid
type Twofish = struct { k: [40]u32, s: [1024]u32 }
fn q0_table() -> str
fn q1_table() -> str
fn mds_rows() -> str
fn rs_rows() -> str
fn gf_mul(a: u32, b: u32, poly: u32) -> u32
fn byte_of(word: u32, i: usize) -> u32
fn permute(which: u32, x: u32) -> u32
fn h_byte(x: u32, lane: usize, l: [4]u32, n: usize) -> u32
fn mds_column(lane: usize, y: u32) -> u32
fn h(x: u32, l: [4]u32, n: usize) -> u32
fn load(data: []const u8, at: usize) -> u32
fn store(data: []u8, at: usize, word: u32)
fn rotl(x: u32, n: u32) -> u32
fn twofish_key(key: []const u8) -> (Twofish, err)
fn g(k: *const Twofish, x: u32) -> u32
fn encrypt_block(k: *const Twofish, block: []u8)
fn decrypt_block(k: *const Twofish, block: []u8)
```

Twofish on 16-byte blocks, both directions, with 16, 24 or 32 byte keys. Not
constant-time.

## Missing declarations

- [ ] `Invalid`
- [ ] `Twofish`
- [ ] `q0_table`
- [ ] `q1_table`
- [ ] `mds_rows`
- [ ] `rs_rows`
- [ ] `gf_mul`
- [ ] `byte_of`
- [ ] `permute`
- [ ] `h_byte`
- [ ] `mds_column`
- [ ] `h`
- [ ] `load`
- [ ] `store`
- [ ] `rotl`
- [ ] `twofish_key`
- [ ] `g`
- [ ] `encrypt_block`
- [ ] `decrypt_block`

## Style references

Delivered modules beside this one — copy their idioms (arena parameter first, `(value, err)` returns, no hidden allocation, `error` names as declared):

- `lib/e/crypto/aead.e`†
- `lib/e/crypto/blowfish.e`
- `lib/e/crypto/cipher.e`
- `lib/e/crypto/classic.e`
- `lib/e/crypto/cms.e`
- `lib/e/crypto/des.e`
- `lib/e/crypto/hash.e`†
- `lib/e/crypto/jks.e`

## Verification

- `build/windows/tests/selfhost/neper-self.exe parse-file lib/e/crypto/twofish.e` prints `parse file ok`.
- A fixture `tests/selfhost/fixtures/link/crypto_twofish/src/main.e` that prints one fixed line on success, registered in both runners.
- `python scripts/check_module_surfaces.py --compiler <neper-self> --arch x64 --os <host>` and `python tests/test_module_plan.py` pass.
- Both suites green; `python scripts/render_progress.py` shows the module declaration count rising by 19.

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
