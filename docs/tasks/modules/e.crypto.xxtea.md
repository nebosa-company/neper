# e.crypto.xxtea — 7 of 7 declarations missing

| field | value |
|---|---|
| file to create | `lib/e/crypto/xxtea.e` |
| plan row | layer 2, surface `source`, milestone none, schedule `later` |
| blocked by | nothing recorded in `modules.json` |
| unmet dependencies | none — every dependency has source |

## Definition of done

Implement **exactly** the public fence below in `lib/e/crypto/xxtea.e`; nothing more, nothing less, same spelling, same order. A module is delivered only when `python scripts/check_module_surfaces.py` finds every declaration, its `modules.json` row moves to `surface:"source"` in the same commit, and a `link/<module>` fixture proves the behaviour on both hosts (README §Fixture template).

## Dependencies

| dependency | surface | source file | layer |
|---|---|---|---|

The module may `use` only these (`scripts/check_module_plan.py` enforces it). Layer 2 may depend on layers [0, 1, 2].

## Public API fence (verbatim from `docs/module-apis.md`)

```neper
error Invalid
const DELTA: u32 = 0x9e3779b9u32
fn encrypt(key: []const u8, block: []u8) -> err
fn decrypt(key: []const u8, block: []u8) -> err
fn mix(key: []const u8, sum: u32, y: u32, z: u32, p: usize) -> u32
fn load(data: []const u8, word: usize) -> u32
fn store(data: []u8, word: usize, value: u32)
```

XXTEA over one block of two or more little-endian words with a 16-byte key, in place.
Legacy: broken, and for existing data only.

## Missing declarations

- [ ] `Invalid`
- [ ] `DELTA`
- [ ] `encrypt`
- [ ] `decrypt`
- [ ] `mix`
- [ ] `load`
- [ ] `store`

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

- `build/windows/tests/selfhost/neper-self.exe parse-file lib/e/crypto/xxtea.e` prints `parse file ok`.
- A fixture `tests/selfhost/fixtures/link/crypto_xxtea/src/main.e` that prints one fixed line on success, registered in both runners.
- `python scripts/check_module_surfaces.py --compiler <neper-self> --arch x64 --os <host>` and `python tests/test_module_plan.py` pass.
- Both suites green; `python scripts/render_progress.py` shows the module declaration count rising by 7.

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
