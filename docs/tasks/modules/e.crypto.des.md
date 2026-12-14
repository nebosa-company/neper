# e.crypto.des — 22 of 22 declarations missing

| field | value |
|---|---|
| file to create | `lib/e/crypto/des.e` |
| plan row | layer 2, surface `source`, milestone none, schedule `later` |
| blocked by | nothing recorded in `modules.json` |
| unmet dependencies | none — every dependency has source |

## Definition of done

Implement **exactly** the public fence below in `lib/e/crypto/des.e`; nothing more, nothing less, same spelling, same order. A module is delivered only when `python scripts/check_module_surfaces.py` finds every declaration, its `modules.json` row moves to `surface:"source"` in the same commit, and a `link/<module>` fixture proves the behaviour on both hosts (README §Fixture template).

## Dependencies

| dependency | surface | source file | layer |
|---|---|---|---|

The module may `use` only these (`scripts/check_module_plan.py` enforces it). Layer 2 may depend on layers [0, 1, 2].

## Public API fence (verbatim from `docs/module-apis.md`)

```neper
error Invalid
type Des = struct { k: [16]u64 }
type TripleDes = struct { first: Des, second: Des, third: Des }
fn permute(v: u64, table: str, width: u64) -> u64
fn load(block: []const u8) -> u64
fn store(block: []u8, v: u64)
fn schedule(key: []const u8) -> Des
fn des_key(key: []const u8) -> (Des, err)
fn triple_des_key(key: []const u8) -> (TripleDes, err)
fn feistel(half: u64, round_key: u64) -> u64
fn crypt(k: *const Des, v: u64, decrypt: bool) -> u64
fn des_encrypt_block(k: *const Des, block: []u8)
fn des_decrypt_block(k: *const Des, block: []u8)
fn triple_des_encrypt_block(k: *const TripleDes, block: []u8)
fn triple_des_decrypt_block(k: *const TripleDes, block: []u8)
fn pc1_table() -> str
fn pc2_table() -> str
fn ip_table() -> str
fn fp_table() -> str
fn e_table() -> str
fn p_table() -> str
fn s_boxes() -> str
```

DES and Triple DES (FIPS 46-3, SP 800-67) on one 8-byte block, in place, both
directions; keys of 8, 16 or 24 bytes with parity bits ignored. Legacy, for reading
old data, and not constant-time.

## Missing declarations

- [ ] `Invalid`
- [ ] `Des`
- [ ] `TripleDes`
- [ ] `permute`
- [ ] `load`
- [ ] `store`
- [ ] `schedule`
- [ ] `des_key`
- [ ] `triple_des_key`
- [ ] `feistel`
- [ ] `crypt`
- [ ] `des_encrypt_block`
- [ ] `des_decrypt_block`
- [ ] `triple_des_encrypt_block`
- [ ] `triple_des_decrypt_block`
- [ ] `pc1_table`
- [ ] `pc2_table`
- [ ] `ip_table`
- [ ] `fp_table`
- [ ] `e_table`
- [ ] `p_table`
- [ ] `s_boxes`

## Style references

Delivered modules beside this one — copy their idioms (arena parameter first, `(value, err)` returns, no hidden allocation, `error` names as declared):

- `lib/e/crypto/aead.e`†
- `lib/e/crypto/cipher.e`
- `lib/e/crypto/classic.e`
- `lib/e/crypto/cms.e`
- `lib/e/crypto/hash.e`†
- `lib/e/crypto/jks.e`
- `lib/e/crypto/kdf.e`†
- `lib/e/crypto/kx.e`

## Verification

- `build/windows/tests/selfhost/neper-self.exe parse-file lib/e/crypto/des.e` prints `parse file ok`.
- A fixture `tests/selfhost/fixtures/link/crypto_des/src/main.e` that prints one fixed line on success, registered in both runners.
- `python scripts/check_module_surfaces.py --compiler <neper-self> --arch x64 --os <host>` and `python tests/test_module_plan.py` pass.
- Both suites green; `python scripts/render_progress.py` shows the module declaration count rising by 22.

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
