# e.crypto.sign — 3 of 228 declarations missing

| field | value |
|---|---|
| file to create | `lib/e/crypto/sign.e` |
| plan row | layer 2, surface `partial`, milestone none, schedule `later` |
| blocked by | nothing recorded in `modules.json` |
| unmet dependencies | none — every dependency has source |

## Definition of done

Implement **exactly** the public fence below in `lib/e/crypto/sign.e`; nothing more, nothing less, same spelling, same order. A module is delivered only when `python scripts/check_module_surfaces.py` finds every declaration, its `modules.json` row moves to `surface:"source"` in the same commit, and a `link/<module>` fixture proves the behaviour on both hosts (README §Fixture template).

Roadmap wave (`docs/roadmap.md`, 'Later toolchain-library waves'):

> **Extended pure algorithms, text and cryptography:** `e.algo.stat`, `e.algo.complex`, `e.algo.decimal`, `e.algo.bignum`, `e.algo.deflate`, `e.algo.linalg.matrix`, `e.algo.linalg.tensor`, `e.text.unicode`, `e.text.encoding`, `e.text.normalize`, `e.text.collate`, `e.text.regex`, `e.text.locale`, `e.crypto.hash`, `e.crypto.mac`, `e.crypto.kdf`, `e.crypto.aead`, `e.crypto.sign`, `e.crypto.kx`, `e.crypto.random` and `e.crypto.x509`. Preserve caller-owned allocation, caller-supplied entropy and the declared dependency edges. Cryptographic delivery requires published standard vectors, malformed-input cases and verification of every API that explicitly promises constant-time behavior.

## Dependencies

| dependency | surface | source file | layer |
|---|---|---|---|
| `e.algo.bignum` | partial | `lib/e/algo/bignum.e` | 2 |
| `e.crypto.hash` | partial | `lib/e/crypto/hash.e` | 2 |
| `e.crypto.mac` | source | `lib/e/crypto/mac.e` | 2 |
| `e.mem` | spec | `lib/e/mem.e` | 0 |

The module may `use` only these (`scripts/check_module_plan.py` enforces it). Layer 2 may depend on layers [0, 1, 2].

## Public API fence (verbatim from `docs/module-apis.md`)

```neper
type Ed25519PublicKey = struct { bytes: [32]u8 }
type Ed25519SecretKey = struct { bytes: [32]u8 }
type Ed25519Signature = struct { bytes: [64]u8 }
type P256PublicKey = struct { bytes: [65]u8 }
type Fe = struct { v: [10]i64 }
type Pt = struct { x: Fe, y: Fe, z: Fe, t: Fe }
type Sc = struct { v: [8]u32 }
type P256Int = struct { v: [8]u32 }
type P256Affine = struct { x: P256Int, y: P256Int }
type P256Point = struct { x: P256Int, y: P256Int, z: P256Int }
type P256SecretKey = struct { bytes: [32]u8 }
type XmssSecretKey = struct { index: u32, height: usize, sk_seed: [32]u8, sk_prf: [32]u8, pub_seed: [32]u8, root: [32]u8 }
type XmssPublicKey = struct { height: usize, root: [32]u8, pub_seed: [32]u8 }
error InvalidKey
error InvalidSignature
error TooSmall
error Invalid

fn fe_zero() -> Fe
fn fe_one() -> Fe
fn load24(bytes: []const u8, at: usize) -> i64
fn load32(bytes: []const u8, at: usize) -> i64
fn fe_from_bytes(bytes: []const u8) -> Fe
fn fe_carry(f: Fe) -> Fe
fn fe_add(a: Fe, b: Fe) -> Fe
fn fe_sub(a: Fe, b: Fe) -> Fe
fn fe_mul(a: Fe, b: Fe) -> Fe
fn fe_square(a: Fe) -> Fe
fn fe_mul_small(a: Fe, small: i64) -> Fe
fn fe_to_bytes(f: Fe) -> [32]u8
fn fe_neg(a: Fe) -> Fe
fn bytes_equal(a: [32]u8, b: [32]u8) -> bool
fn fe_equal(a: Fe, b: Fe) -> bool
fn fe_is_zero(a: Fe) -> bool
fn fe_is_negative(a: Fe) -> bool
fn fe_pow(a: Fe, exponent: [32]u8) -> Fe
fn fe_invert(a: Fe) -> Fe
fn fe_d() -> Fe
fn fe_2d() -> Fe
fn fe_sqrt_m1() -> Fe
fn pt_identity() -> Pt
fn pt_add(p: Pt, q: Pt) -> Pt
fn fe_select(a: Fe, b: Fe, choose_b: u8) -> Fe
fn pt_select(a: Pt, b: Pt, choose_b: u8) -> Pt
fn pt_mul(scalar: [32]u8, p: Pt) -> Pt
fn pt_is_identity(p: Pt) -> bool
fn pt_encode(p: Pt) -> [32]u8
fn canonical_field(bytes: [32]u8) -> bool
fn pt_decode(bytes: [32]u8) -> (Pt, bool)
fn pt_base() -> Pt
fn sc_l(index: usize) -> u32
fn sc_geq_l(r: [9]u32) -> bool
fn sc_reduce_once(r_in: [9]u32) -> [9]u32
fn sc_reduce_wide(wide: [16]u32) -> Sc
fn sc_from_bytes(bytes: []const u8) -> Sc
fn sc_to_bytes(s: Sc) -> [32]u8
fn sc_mul(a: Sc, b: Sc) -> Sc
fn sc_add(a: Sc, b: Sc) -> Sc
fn sc_canonical(bytes: []const u8) -> bool
fn clamp(bytes: []const u8) -> [32]u8
fn ed25519_public_from_secret(secret: Ed25519SecretKey) -> (Ed25519PublicKey, err)
fn ed25519_sign(secret: Ed25519SecretKey, message: []const u8) -> (Ed25519Signature, err)
fn ed25519_verify(public: Ed25519PublicKey, message: []const u8, signature: Ed25519Signature) -> bool
fn p256_p() -> P256Int
fn p256_n() -> P256Int
fn p256_b() -> P256Int
fn p256_base() -> P256Affine
fn p256_zero(a: P256Int) -> bool
fn p256_equal(a: P256Int, b: P256Int) -> bool
fn p256_compare(a: P256Int, b: P256Int) -> i32
fn p256_sub_raw(a: P256Int, b: P256Int) -> P256Int
fn p256_add_mod(a: P256Int, b: P256Int, modulus: P256Int) -> P256Int
fn p256_sub_mod(a: P256Int, b: P256Int, modulus: P256Int) -> P256Int
fn p256_bit(a: P256Int, bit: usize) -> bool
fn p256_mul_mod(a: P256Int, b: P256Int, modulus: P256Int) -> P256Int
fn p256_pow_mod(a: P256Int, exponent: P256Int, modulus: P256Int) -> P256Int
fn p256_inverse(a: P256Int, modulus: P256Int) -> P256Int
fn p256_from_be(bytes: []const u8) -> (P256Int, bool)
fn p256_field_add(a: P256Int, b: P256Int) -> P256Int
fn p256_field_sub(a: P256Int, b: P256Int) -> P256Int
fn p256_field_mul(a: P256Int, b: P256Int) -> P256Int
fn p256_field_square(a: P256Int) -> P256Int
fn p256_field_double(a: P256Int) -> P256Int
fn p256_field_four(a: P256Int) -> P256Int
fn p256_field_eight(a: P256Int) -> P256Int
fn p256_point_double(point: P256Point) -> P256Point
fn p256_point_add_mixed(point: P256Point, affine: P256Affine) -> P256Point
fn p256_public(public: P256PublicKey) -> (P256Affine, bool)
fn p256_der_integer(encoded: []const u8, at: *usize) -> (P256Int, bool)
fn p256_signature(encoded: []const u8) -> (P256Int, P256Int, bool)
fn p256_joint_mul(u1: P256Int, u2: P256Int, public: P256Affine) -> P256Point
fn p256_verify(public: P256PublicKey, message: []const u8, signature_der: []const u8) -> bool
fn digest_of(message: []const u8, hash_id: u16) -> ([64]u8, usize)
fn p256_verify_hash(public: P256PublicKey, message: []const u8, signature_der: []const u8, hash_id: u16) -> bool
fn p256_verify_digest(public: P256PublicKey, digest: []const u8, signature_der: []const u8) -> bool
type P384PublicKey = struct { bytes: [97]u8 }
type P384Int = struct { v: [12]u32 }
type P384Affine = struct { x: P384Int, y: P384Int }
type P384Point = struct { x: P384Int, y: P384Int, z: P384Int }
type P384Mod = struct { m: P384Int, ninv: u32, one: P384Int, r2: P384Int }
fn p384_p() -> P384Int
fn p384_n() -> P384Int
fn p384_b() -> P384Int
fn p384_base() -> P384Affine
fn p384_zero(a: P384Int) -> bool
fn p384_equal(a: P384Int, b: P384Int) -> bool
fn p384_compare(a: P384Int, b: P384Int) -> i32
fn p384_sub_raw(a: P384Int, b: P384Int) -> P384Int
fn p384_add_mod(a: P384Int, b: P384Int, modulus: P384Int) -> P384Int
fn p384_sub_mod(a: P384Int, b: P384Int, modulus: P384Int) -> P384Int
fn p384_bit(a: P384Int, bit: usize) -> bool
fn p384_mod(m: P384Int) -> P384Mod
fn p384_mont_mul(f: *P384Mod, a: P384Int, b: P384Int) -> P384Int
fn p384_to_mont(f: *P384Mod, a: P384Int) -> P384Int { ret p384_mont_mul(f, a, f.r2) }
fn p384_from_mont(f: *P384Mod, a: P384Int) -> P384Int
fn p384_inverse(f: *P384Mod, a: P384Int) -> P384Int
fn p384_from_be(bytes: []const u8) -> (P384Int, bool)
fn p384_field_add(f: *P384Mod, a: P384Int, b: P384Int) -> P384Int { ret p384_add_mod(a, b, f.m) }
fn p384_field_sub(f: *P384Mod, a: P384Int, b: P384Int) -> P384Int { ret p384_sub_mod(a, b, f.m) }
fn p384_field_mul(f: *P384Mod, a: P384Int, b: P384Int) -> P384Int { ret p384_mont_mul(f, a, b) }
fn p384_field_square(f: *P384Mod, a: P384Int) -> P384Int { ret p384_mont_mul(f, a, a) }
fn p384_field_double(f: *P384Mod, a: P384Int) -> P384Int { ret p384_add_mod(a, a, f.m) }
fn p384_field_four(f: *P384Mod, a: P384Int) -> P384Int { ret p384_field_double(f, p384_field_double(f, a)) }
fn p384_field_eight(f: *P384Mod, a: P384Int) -> P384Int { ret p384_field_double(f, p384_field_four(f, a)) }
fn p384_point_double(f: *P384Mod, point: P384Point) -> P384Point
fn p384_point_add_mixed(f: *P384Mod, point: P384Point, affine: P384Affine) -> P384Point
fn p384_public(f: *P384Mod, public: P384PublicKey) -> (P384Affine, bool)
fn p384_der_integer(encoded: []const u8, at: *usize) -> (P384Int, bool)
fn p384_signature(encoded: []const u8) -> (P384Int, P384Int, bool)
fn p384_joint_mul(f: *P384Mod, u1: P384Int, u2: P384Int, public: P384Affine) -> P384Point
fn p384_verify_digest(public: P384PublicKey, digest: []const u8, signature_der: []const u8) -> bool
fn p384_verify_hash(public: P384PublicKey, message: []const u8, signature_der: []const u8, hash_id: u16) -> bool
fn p384_verify(public: P384PublicKey, message: []const u8, signature_der: []const u8) -> bool
fn mgf1_xor_hash(seed: []const u8, mask: []u8, hash_id: u16)
fn pss_hash_of(message: []const u8, salt: []const u8, hash_id: u16) -> ([64]u8, usize)
fn rsa_pss_verify_hash(a: *mem.Arena, n: []const u8, e: []const u8, message: []const u8, signature: []const u8, hash_id: u16) -> bool
fn rsa_pkcs1v15_verify_hash(a: *mem.Arena, n: []const u8, e: []const u8, message: []const u8, signature: []const u8, hash_id: u16) -> bool
fn p256_to_be(a: P256Int) -> [32]u8
fn p256_to_affine(point: P256Point) -> P256Affine
fn p256_scalar_valid(k: P256Int) -> bool
fn p256_base_mul(scalar: P256Int) -> P256Affine
fn p256_public_from_secret(secret: P256SecretKey) -> (P256PublicKey, err)
fn p256_der_put(out: []u8, at: usize, value: P256Int) -> usize
fn p256_sign(secret: P256SecretKey, message: []const u8, out: []u8) -> (usize, err)
fn k1_p() -> P256Int
fn k1_n() -> P256Int
fn k1_base() -> P256Affine
fn k1_mul(a: P256Int, b: P256Int) -> P256Int
fn k1_add(a: P256Int, b: P256Int) -> P256Int
fn k1_sub(a: P256Int, b: P256Int) -> P256Int
fn k1_double(point: P256Point) -> P256Point
fn k1_add_mixed(point: P256Point, affine: P256Affine) -> P256Point
fn k1_joint_mul(u1: P256Int, u2: P256Int, public: P256Affine) -> P256Point
fn k1_to_affine(point: P256Point) -> P256Affine
fn k1_odd(a: P256Int) -> bool
fn k1_lift_x(x_bytes: []const u8) -> (P256Affine, bool)
fn k1_scalar_mod_n(bytes: []const u8) -> P256Int
fn tagged_hash_init(tag: []const u8) -> hash.Sha256
fn schnorr_challenge(r_bytes: []const u8, public_x: []const u8, message: []const u8) -> P256Int
fn schnorr_public_from_secret(secret: [32]u8) -> ([32]u8, err)
fn schnorr_sign(secret: [32]u8, message: []const u8, aux: [32]u8) -> ([64]u8, err)
fn schnorr(secret: [32]u8, message: []const u8, aux: [32]u8) -> ([64]u8, err)
fn schnorr_verify(public_x: [32]u8, message: []const u8, signature: [64]u8) -> bool
fn rsa_salt_len() -> usize
fn rsa_max_bytes() -> usize
fn mgf1_xor(seed: []const u8, mask: []u8)
fn pss_hash(message: []const u8, salt: []const u8) -> [32]u8
fn rsa_pss_sign(a: *mem.Arena, n: []const u8, d: []const u8, message: []const u8, salt: []const u8, out: []u8) -> (usize, err)
fn rsa_pss(a: *mem.Arena, n: []const u8, d: []const u8, message: []const u8, salt: []const u8, out: []u8) -> (usize, err)
fn rsa_public_op(a: *mem.Arena, n: []const u8, e: []const u8, signature: []const u8, out: []u8) -> bool
fn rsa_pss_verify(a: *mem.Arena, n: []const u8, e: []const u8, message: []const u8, signature: []const u8) -> bool
fn rsa_pkcs1v15_verify(a: *mem.Arena, n: []const u8, e: []const u8, message: []const u8, signature: []const u8) -> bool
fn dsa_q() -> i64
fn dsa_gamma1() -> i64
fn dsa_gamma2() -> i64
fn dsa_beta() -> i64
fn dsa_bitrev8(i: usize) -> usize
fn dsa_zetas() -> [256]i64
fn dsa_ntt(w: []i64)
fn dsa_intt(w: []i64)
fn dsa_mul_acc(h: []i64, f: []const i64, g: []const i64)
fn dsa_add(f: []i64, g: []const i64)
fn dsa_sub(f: []i64, g: []const i64)
fn dsa_center(x: i64) -> i64
fn dsa_abs(x: i64) -> i64
fn dsa_norm_reaches(f: []const i64, bound: i64) -> bool
fn dsa_pack(values: []const i64, bits: usize, out: []u8)
fn dsa_unpack(bytes: []const u8, bits: usize, out: []i64)
fn dsa_pack_centered(f: []const i64, b: i64, bits: usize, out: []u8)
fn dsa_unpack_centered(bytes: []const u8, b: i64, bits: usize, out: []i64)
fn dsa_rej_ntt_poly(rho: []const u8, s: u8, r: u8, out: []i64)
fn dsa_rej_bounded_poly(rho: []const u8, nonce: usize, out: []i64)
fn dsa_expand_a(rho: []const u8, a: []i64)
fn dsa_expand_mask(rho: []const u8, kappa: usize, y: []i64)
fn dsa_sample_in_ball(c_tilde: []const u8, c: []i64)
fn dsa_power2round(r: i64) -> (i64, i64)
fn dsa_decompose(r: i64) -> (i64, i64)
fn dsa_high_bits(r: i64) -> i64
fn dsa_make_hint(z: i64, r: i64) -> u8
fn dsa_use_hint(h: u8, r: i64) -> i64
fn ml_dsa_pk_len() -> usize
fn ml_dsa_sk_len() -> usize
fn ml_dsa_sig_len() -> usize
fn ml_dsa_keygen(seed: [32]u8, pk: []u8, sk: []u8) -> err
fn dsa_mu(tr: []const u8, message: []const u8, ctx: []const u8) -> [64]u8
fn dsa_absorb_w1(xof: *hash.Shake, w1: []const i64)
fn ml_dsa_sign(sk: []const u8, message: []const u8, ctx: []const u8, sig: []u8) -> err
fn ml_dsa_verify(pk: []const u8, message: []const u8, ctx: []const u8, sig: []const u8) -> bool
fn ml_dsa(seed: [32]u8, message: []const u8, ctx: []const u8, pk: []u8, sk: []u8, sig: []u8) -> (bool, err)
fn xmss_sha2_10_256_height() -> usize
fn xmss_nodes_len(height: usize) -> usize
fn xmss_sig_len(height: usize) -> usize
fn xmss_hash(prefix: u8, key: []const u8, m: []const u8) -> [32]u8
fn xmss_adrs_set(adrs: []u8, word: usize, value: u32)
fn xmss_adrs_get(adrs: []const u8, word: usize) -> u32
fn xmss_adrs_type(adrs: []u8, kind: u32)
fn xmss_chain(x: []u8, start: usize, steps: usize, adrs: []u8, seed: []const u8)
fn xmss_wots_sk(sk_seed: []const u8, seed: []const u8, adrs: []u8, out: []u8)
fn xmss_digits(msg: []const u8) -> [67]u8
fn xmss_rand_hash(left: []const u8, right: []const u8, seed: []const u8, adrs: []u8) -> [32]u8
fn xmss_ltree(pk: []u8, seed: []const u8, adrs: []u8) -> [32]u8
fn xmss_leaf(sk_seed: []const u8, seed: []const u8, index: u32) -> [32]u8
fn xmss_node_at(height: usize, level: usize, j: usize) -> usize
fn xmss_keygen(height: usize, sk_seed: [32]u8, sk_prf: [32]u8, pub_seed: [32]u8, nodes: []u8) -> (XmssSecretKey, err)
fn xmss_public(sk: XmssSecretKey) -> XmssPublicKey
fn xmss_message_digest(r: []const u8, root: []const u8, index: u32, message: []const u8) -> [32]u8
fn xmss_sign(sk: *XmssSecretKey, nodes: []const u8, message: []const u8, sig: []u8) -> err
fn xmss_verify(pk: XmssPublicKey, message: []const u8, sig: []const u8) -> bool
fn xmss(height: usize, sk_seed: [32]u8, sk_prf: [32]u8, pub_seed: [32]u8, nodes: []u8, message: []const u8, sig: []u8) -> (bool, err)
```

`Ed25519SecretKey.bytes` is the 32-byte seed form. Verification rejects non-canonical
encodings and small-order public keys. `P256PublicKey` is the uncompressed SEC1 point;
P-256 verification hashes with SHA-256 and accepts strict DER ECDSA signatures.
RSA-PSS, P-256, BIP-340, and ML-DSA signing return `Unsupported` until a
constant-time secret-key implementation is available; their public verification
APIs remain usable. Ed25519 uses fixed-schedule scalar operations and masked
selection; focused emitted-code inspection is not formal side-channel certification.

## Missing declarations

- [ ] `dsa_gamma1`
- [ ] `dsa_gamma2`
- [ ] `dsa_beta`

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

- `build/windows/tests/selfhost/neper-self.exe parse-file lib/e/crypto/sign.e` prints `parse file ok`.
- A fixture `tests/selfhost/fixtures/link/crypto_sign/src/main.e` that prints one fixed line on success, registered in both runners.
- `python scripts/check_module_surfaces.py --compiler <neper-self> --arch x64 --os <host>` and `python tests/test_module_plan.py` pass.
- Both suites green; `python scripts/render_progress.py` shows the module declaration count rising by 3.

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
