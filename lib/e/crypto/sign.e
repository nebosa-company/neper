// Ed25519 by RFC 8032: the twisted Edwards curve over 2^255 - 19 in extended
// coordinates with the unified addition formula, the field in the ten-limb form
// `e.crypto.kx` uses, scalars mod L as eight 32-bit limbs reduced bit by bit. Keys are
// seeds; signing derives the scalar and prefix from SHA-512 of the seed. Verification
// rejects a non-canonical point or scalar encoding and a public key of small order.
//
// Scalar multiplication always doubles and adds, then selects by an arithmetic mask;
// scalar reduction similarly uses a fixed subtract-and-select schedule. The field core
// is duplicated from kx.e because a fence admits no shared private helper.
use e.crypto.hash as hash
use e.crypto.mac as mac
use e.algo.bignum as bignum
use e.mem

type Ed25519PublicKey = struct { bytes: [32]u8 }
type Ed25519SecretKey = struct { bytes: [32]u8 }
type Ed25519Signature = struct { bytes: [64]u8 }
type P256PublicKey = struct { bytes: [65]u8 }
error InvalidKey
error InvalidSignature
error TooSmall
error Invalid
error Unsupported

type Fe = struct { v: [10]i64 }

fn fe_zero() -> Fe {
    var f: Fe = zero
    ret f
}

fn fe_one() -> Fe {
    var f: Fe = zero
    f.v[0] = 1i64
    ret f
}

fn load24(bytes: []const u8, at: usize) -> i64 {
    ret i64(bytes[at]) | (i64(bytes[at + 1usize]) << 8u32) | (i64(bytes[at + 2usize]) << 16u32)
}

fn load32(bytes: []const u8, at: usize) -> i64 {
    ret load24(bytes, at) | (i64(bytes[at + 3usize]) << 24u32)
}

// Thirty-two bytes little-endian into the ten limbs, the top bit ignored.
fn fe_from_bytes(bytes: []const u8) -> Fe {
    var h0 = load32(bytes, 0usize)
    var h1 = load24(bytes, 4usize) << 6u32
    var h2 = load24(bytes, 7usize) << 5u32
    var h3 = load24(bytes, 10usize) << 3u32
    var h4 = load24(bytes, 13usize) << 2u32
    var h5 = load32(bytes, 16usize)
    var h6 = load24(bytes, 20usize) << 7u32
    var h7 = load24(bytes, 23usize) << 5u32
    var h8 = load24(bytes, 26usize) << 4u32
    var h9 = (load24(bytes, 29usize) & 8388607i64) << 2u32
    var f: Fe = zero
    f.v[0] = h0
    f.v[1] = h1
    f.v[2] = h2
    f.v[3] = h3
    f.v[4] = h4
    f.v[5] = h5
    f.v[6] = h6
    f.v[7] = h7
    f.v[8] = h8
    f.v[9] = h9
    ret fe_carry(f)
}

// Carries every limb into the next, the top limb's carry times 19 into the first.
fn fe_carry(f: Fe) -> Fe {
    var h = f
    var i = 0usize
    while i < 10usize {
        var bits = 26u32
        if i % 2usize == 1usize { bits = 25u32 }
        let half = 1i64 << (bits - 1u32)
        let carry = (h.v[i] + half) >> bits
        if i == 9usize {
            h.v[0] += carry * 19i64
        } else {
            h.v[i + 1usize] += carry
        }
        h.v[i] -= carry << bits
        i += 1usize
    }
    // One more pass over the first two limbs settles the carry from the top.
    let carry0 = (h.v[0] + (1i64 << 25u32)) >> 26u32
    h.v[1] += carry0
    h.v[0] -= carry0 << 26u32
    let carry1 = (h.v[1] + (1i64 << 24u32)) >> 25u32
    h.v[2] += carry1
    h.v[1] -= carry1 << 25u32
    ret h
}

fn fe_add(a: Fe, b: Fe) -> Fe {
    var h: Fe = zero
    var i = 0usize
    while i < 10usize {
        h.v[i] = a.v[i] + b.v[i]
        i += 1usize
    }
    ret h
}

fn fe_sub(a: Fe, b: Fe) -> Fe {
    var h: Fe = zero
    var i = 0usize
    while i < 10usize {
        h.v[i] = a.v[i] - b.v[i]
        i += 1usize
    }
    ret h
}

// The product, reduced: limb i of the result collects a[j] * b[i - j], with the terms
// that wrap past limb 9 scaled by 19 and the odd-position products doubled where two
// 25-bit limbs meet.
fn fe_mul(a: Fe, b: Fe) -> Fe {
    var h: [10]i64 = zero
    var i = 0usize
    while i < 10usize {
        var j = 0usize
        while j < 10usize {
            var term = a.v[i] * b.v[j]
            // Two odd limbs multiply to 2^50 units short of the 2^51 boundary: double.
            if i % 2usize == 1usize && j % 2usize == 1usize { term = term * 2i64 }
            let k = i + j
            if k >= 10usize {
                h[k - 10usize] += term * 19i64
            } else {
                h[k] += term
            }
            j += 1usize
        }
        i += 1usize
    }
    var f: Fe = zero
    i = 0usize
    while i < 10usize {
        f.v[i] = h[i]
        i += 1usize
    }
    ret fe_carry(fe_carry(f))
}

fn fe_square(a: Fe) -> Fe { ret fe_mul(a, a) }

fn fe_mul_small(a: Fe, small: i64) -> Fe {
    var h: Fe = zero
    var i = 0usize
    while i < 10usize {
        h.v[i] = a.v[i] * small
        i += 1usize
    }
    ret fe_carry(h)
}

// Fully reduced to [0, p) and packed little-endian.
fn fe_to_bytes(f: Fe) -> [32]u8 {
    var h = fe_carry(f)
    // Reduce completely: add 19, take the carry out of the top as q, then subtract q * p.
    var q = (19i64 * h.v[9] + (1i64 << 24u32)) >> 25u32
    q = (h.v[0] + q) >> 26u32
    q = (h.v[1] + q) >> 25u32
    q = (h.v[2] + q) >> 26u32
    q = (h.v[3] + q) >> 25u32
    q = (h.v[4] + q) >> 26u32
    q = (h.v[5] + q) >> 25u32
    q = (h.v[6] + q) >> 26u32
    q = (h.v[7] + q) >> 25u32
    q = (h.v[8] + q) >> 26u32
    q = (h.v[9] + q) >> 25u32
    h.v[0] += 19i64 * q
    var i = 0usize
    while i < 9usize {
        var bits = 26u32
        if i % 2usize == 1usize { bits = 25u32 }
        let carry = h.v[i] >> bits
        h.v[i + 1usize] += carry
        h.v[i] -= carry << bits
        i += 1usize
    }
    h.v[9] -= (h.v[9] >> 25u32) << 25u32
    var out: [32]u8 = zero
    out[0] = u8(h.v[0] & 255i64)
    out[1] = u8((h.v[0] >> 8u32) & 255i64)
    out[2] = u8((h.v[0] >> 16u32) & 255i64)
    out[3] = u8(((h.v[0] >> 24u32) | (h.v[1] << 2u32)) & 255i64)
    out[4] = u8((h.v[1] >> 6u32) & 255i64)
    out[5] = u8((h.v[1] >> 14u32) & 255i64)
    out[6] = u8(((h.v[1] >> 22u32) | (h.v[2] << 3u32)) & 255i64)
    out[7] = u8((h.v[2] >> 5u32) & 255i64)
    out[8] = u8((h.v[2] >> 13u32) & 255i64)
    out[9] = u8(((h.v[2] >> 21u32) | (h.v[3] << 5u32)) & 255i64)
    out[10] = u8((h.v[3] >> 3u32) & 255i64)
    out[11] = u8((h.v[3] >> 11u32) & 255i64)
    out[12] = u8(((h.v[3] >> 19u32) | (h.v[4] << 6u32)) & 255i64)
    out[13] = u8((h.v[4] >> 2u32) & 255i64)
    out[14] = u8((h.v[4] >> 10u32) & 255i64)
    out[15] = u8((h.v[4] >> 18u32) & 255i64)
    out[16] = u8(h.v[5] & 255i64)
    out[17] = u8((h.v[5] >> 8u32) & 255i64)
    out[18] = u8((h.v[5] >> 16u32) & 255i64)
    out[19] = u8(((h.v[5] >> 24u32) | (h.v[6] << 1u32)) & 255i64)
    out[20] = u8((h.v[6] >> 7u32) & 255i64)
    out[21] = u8((h.v[6] >> 15u32) & 255i64)
    out[22] = u8(((h.v[6] >> 23u32) | (h.v[7] << 3u32)) & 255i64)
    out[23] = u8((h.v[7] >> 5u32) & 255i64)
    out[24] = u8((h.v[7] >> 13u32) & 255i64)
    out[25] = u8(((h.v[7] >> 21u32) | (h.v[8] << 4u32)) & 255i64)
    out[26] = u8((h.v[8] >> 4u32) & 255i64)
    out[27] = u8((h.v[8] >> 12u32) & 255i64)
    out[28] = u8(((h.v[8] >> 20u32) | (h.v[9] << 6u32)) & 255i64)
    out[29] = u8((h.v[9] >> 2u32) & 255i64)
    out[30] = u8((h.v[9] >> 10u32) & 255i64)
    out[31] = u8((h.v[9] >> 18u32) & 255i64)
    ret out
}


fn fe_neg(a: Fe) -> Fe { ret fe_sub(fe_zero(), a) }

fn bytes_equal(a: [32]u8, b: [32]u8) -> bool {
    var i = 0usize
    while i < 32usize {
        if a[i] != b[i] { ret false }
        i += 1usize
    }
    ret true
}

fn fe_equal(a: Fe, b: Fe) -> bool { ret bytes_equal(fe_to_bytes(a), fe_to_bytes(b)) }

fn fe_is_zero(a: Fe) -> bool { ret fe_equal(a, fe_zero()) }

fn fe_is_negative(a: Fe) -> bool {
    let bytes = fe_to_bytes(a)
    ret bytes[0] & 1u8 == 1u8
}

// a^e for a 255-bit little-endian exponent, square-and-multiply from the top.
fn fe_pow(a: Fe, exponent: [32]u8) -> Fe {
    var r = fe_one()
    var i = 255usize
    while i > 0usize {
        i -= 1usize
        r = fe_square(r)
        if (exponent[i / 8usize] >> u8(i % 8usize)) & 1u8 == 1u8 { r = fe_mul(r, a) }
    }
    ret r
}

fn fe_invert(a: Fe) -> Fe {
    let p_minus_2: [32]u8 = [32]u8{ 235, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 127 }
    ret fe_pow(a, p_minus_2)
}

fn fe_d() -> Fe {
    let bytes: [32]u8 = [32]u8{ 163, 120, 89, 19, 202, 77, 235, 117, 171, 216, 65, 65, 77, 10, 112, 0, 152, 232, 121, 119, 121, 64, 199, 140, 115, 254, 111, 43, 238, 108, 3, 82 }
    ret fe_from_bytes(bytes[0..])
}

fn fe_2d() -> Fe {
    let bytes: [32]u8 = [32]u8{ 89, 241, 178, 38, 148, 155, 214, 235, 86, 177, 131, 130, 154, 20, 224, 0, 48, 209, 243, 238, 242, 128, 142, 25, 231, 252, 223, 86, 220, 217, 6, 36 }
    ret fe_from_bytes(bytes[0..])
}

fn fe_sqrt_m1() -> Fe {
    let bytes: [32]u8 = [32]u8{ 176, 160, 14, 74, 39, 27, 238, 196, 120, 228, 47, 173, 6, 24, 67, 47, 167, 215, 251, 61, 153, 0, 77, 43, 11, 223, 193, 79, 128, 36, 131, 43 }
    ret fe_from_bytes(bytes[0..])
}

// A point in extended coordinates: x = X/Z, y = Y/Z, T = XY/Z.
type Pt = struct { x: Fe, y: Fe, z: Fe, t: Fe }

fn pt_identity() -> Pt {
    var p: Pt = zero
    p.x = fe_zero()
    p.y = fe_one()
    p.z = fe_one()
    p.t = fe_zero()
    ret p
}

// The unified formula (add-2008-hwcd-3), sound for doubling too.
fn pt_add(p: Pt, q: Pt) -> Pt {
    let a = fe_mul(fe_sub(p.y, p.x), fe_sub(q.y, q.x))
    let b = fe_mul(fe_add(p.y, p.x), fe_add(q.y, q.x))
    let c = fe_mul(fe_mul(p.t, fe_2d()), q.t)
    let zz = fe_mul(p.z, q.z)
    let d = fe_add(zz, zz)
    let e = fe_sub(b, a)
    let f = fe_sub(d, c)
    let g = fe_add(d, c)
    let h = fe_add(b, a)
    var r: Pt = zero
    r.x = fe_mul(e, f)
    r.y = fe_mul(g, h)
    r.t = fe_mul(e, h)
    r.z = fe_mul(f, g)
    ret r
}

fn fe_select(a: Fe, b: Fe, choose_b: u8) -> Fe {
    let mask = 0i64 -% i64(choose_b)
    var out: Fe = zero
    var i = 0usize
    while i < 10usize {
        out.v[i] = (a.v[i] & ~mask) | (b.v[i] & mask)
        i += 1usize
    }
    ret out
}

fn pt_select(a: Pt, b: Pt, choose_b: u8) -> Pt {
    ret Pt {
        x: fe_select(a.x, b.x, choose_b),
        y: fe_select(a.y, b.y, choose_b),
        z: fe_select(a.z, b.z, choose_b),
        t: fe_select(a.t, b.t, choose_b) }
}

fn pt_mul(scalar: [32]u8, p: Pt) -> Pt {
    var r = pt_identity()
    var i = 256usize
    while i > 0usize {
        i -= 1usize
        let doubled = pt_add(r, r)
        let added = pt_add(doubled, p)
        let bit = (scalar[i / 8usize] >> u8(i % 8usize)) & 1u8
        r = pt_select(doubled, added, bit)
    }
    ret r
}

fn pt_is_identity(p: Pt) -> bool {
    ret fe_is_zero(p.x) && fe_equal(p.y, p.z)
}

fn pt_encode(p: Pt) -> [32]u8 {
    let inv = fe_invert(p.z)
    let x = fe_mul(p.x, inv)
    let y = fe_mul(p.y, inv)
    var out = fe_to_bytes(y)
    let x_bytes = fe_to_bytes(x)
    out[31] = out[31] | ((x_bytes[0] & 1u8) << 7u8)
    ret out
}

// True when the 255-bit value in `bytes` (top bit ignored) is below p.
fn canonical_field(bytes: [32]u8) -> bool {
    if bytes[31] & 127u8 != 127u8 { ret true }
    var i = 1usize
    while i < 31usize {
        if bytes[i] != 255u8 { ret true }
        i += 1usize
    }
    ret bytes[0] < 237u8
}

fn pt_decode(bytes: [32]u8) -> (Pt, bool) {
    if !canonical_field(bytes) { ret (zero, false) }
    let sign = bytes[31] >> 7u8
    let y = fe_from_bytes(bytes[0..])
    let y2 = fe_square(y)
    let u = fe_sub(y2, fe_one())
    let v = fe_add(fe_mul(fe_d(), y2), fe_one())
    let v3 = fe_mul(fe_square(v), v)
    let v7 = fe_mul(fe_square(v3), v)
    let exponent: [32]u8 = [32]u8{ 253, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 15 }
    var x = fe_mul(fe_mul(u, v3), fe_pow(fe_mul(u, v7), exponent))
    let vx2 = fe_mul(v, fe_square(x))
    if !fe_equal(vx2, u) {
        if !fe_equal(vx2, fe_neg(u)) { ret (zero, false) }
        x = fe_mul(x, fe_sqrt_m1())
    }
    if fe_is_zero(x) && sign == 1u8 { ret (zero, false) }
    var negative = 0u8
    if fe_is_negative(x) { negative = 1u8 }
    if negative != sign { x = fe_neg(x) }
    var p: Pt = zero
    p.x = x
    p.y = y
    p.z = fe_one()
    p.t = fe_mul(x, y)
    ret (p, true)
}

fn pt_base() -> Pt {
    var bytes: [32]u8 = zero
    bytes[0] = 88u8
    var i = 1usize
    while i < 32usize {
        bytes[i] = 102u8
        i += 1usize
    }
    let (b, good) = pt_decode(bytes)
    ret b
}

// Scalars mod L = 2^252 + 27742317777372353535851937790883648493, little-endian limbs.
type Sc = struct { v: [8]u32 }

fn sc_l(index: usize) -> u32 {
    if index == 0usize { ret 1559614445u32 }
    if index == 1usize { ret 1477600026u32 }
    if index == 2usize { ret 2734136534u32 }
    if index == 3usize { ret 350157278u32 }
    if index == 7usize { ret 268435456u32 }
    ret 0u32
}

// r >= L for a nine-limb accumulator.
fn sc_geq_l(r: [9]u32) -> bool {
    if r[8] != 0u32 { ret true }
    var i = 8usize
    while i > 0usize {
        i -= 1usize
        if r[i] > sc_l(i) { ret true }
        if r[i] < sc_l(i) { ret false }
    }
    ret true
}

// `r` is below 2L. Subtract L and select the reduced value without branching on r.
fn sc_reduce_once(r_in: [9]u32) -> [9]u32 {
    var reduced = r_in
    var borrow = 0u64
    var i = 0usize
    while i < 8usize {
        let difference = u64(r_in[i]) -% (u64(sc_l(i)) +% borrow)
        reduced[i] = u32(difference & 4294967295u64)
        borrow = (difference >> 63u32) & 1u64
        i += 1usize
    }
    let high = u64(r_in[8]) -% borrow
    reduced[8] = u32(high & 4294967295u64)
    borrow = (high >> 63u32) & 1u64
    let use_reduced = 0u32 -% u32(borrow ^ 1u64)
    var out: [9]u32 = zero
    i = 0usize
    while i < 9usize {
        out[i] = (r_in[i] & ~use_reduced) | (reduced[i] & use_reduced)
        i += 1usize
    }
    ret out
}

// The 512-bit little-endian value reduced mod L, one bit at a time.
fn sc_reduce_wide(wide: [16]u32) -> Sc {
    var r: [9]u32 = zero
    var i = 512usize
    while i > 0usize {
        i -= 1usize
        var carry = (wide[i / 32usize] >> u32(i % 32usize)) & 1u32
        var j = 0usize
        while j < 9usize {
            let shifted = (u64(r[j]) << 1u32) | u64(carry)
            r[j] = u32(shifted & 4294967295u64)
            carry = u32(shifted >> 32u32)
            j += 1usize
        }
        r = sc_reduce_once(r)
    }
    var s: Sc = zero
    i = 0usize
    while i < 8usize {
        s.v[i] = r[i]
        i += 1usize
    }
    ret s
}

fn sc_from_bytes(bytes: []const u8) -> Sc {
    var wide: [16]u32 = zero
    var i = 0usize
    while i < bytes.len && i < 64usize {
        wide[i / 4usize] = wide[i / 4usize] | (u32(bytes[i]) << u32((i % 4usize) * 8usize))
        i += 1usize
    }
    ret sc_reduce_wide(wide)
}

fn sc_to_bytes(s: Sc) -> [32]u8 {
    var out: [32]u8 = zero
    var i = 0usize
    while i < 32usize {
        out[i] = u8((s.v[i / 4usize] >> u32((i % 4usize) * 8usize)) & 255u32)
        i += 1usize
    }
    ret out
}

fn sc_mul(a: Sc, b: Sc) -> Sc {
    var wide: [16]u32 = zero
    var i = 0usize
    while i < 8usize {
        var carry = 0u64
        var j = 0usize
        while j < 8usize {
            let t = u64(a.v[i]) * u64(b.v[j]) + u64(wide[i + j]) + carry
            wide[i + j] = u32(t & 4294967295u64)
            carry = t >> 32u32
            j += 1usize
        }
        wide[i + 8usize] = u32(carry)
        i += 1usize
    }
    ret sc_reduce_wide(wide)
}

fn sc_add(a: Sc, b: Sc) -> Sc {
    var r: [9]u32 = zero
    var carry = 0u64
    var i = 0usize
    while i < 8usize {
        let t = u64(a.v[i]) + u64(b.v[i]) + carry
        r[i] = u32(t & 4294967295u64)
        carry = t >> 32u32
        i += 1usize
    }
    r[8] = u32(carry)
    r = sc_reduce_once(r)
    var s: Sc = zero
    i = 0usize
    while i < 8usize {
        s.v[i] = r[i]
        i += 1usize
    }
    ret s
}

// True when the 32 bytes read as a scalar below L.
fn sc_canonical(bytes: []const u8) -> bool {
    var r: [9]u32 = zero
    var i = 0usize
    while i < 32usize {
        r[i / 4usize] = r[i / 4usize] | (u32(bytes[i]) << u32((i % 4usize) * 8usize))
        i += 1usize
    }
    ret !sc_geq_l(r)
}

fn clamp(bytes: []const u8) -> [32]u8 {
    var a: [32]u8 = zero
    var i = 0usize
    while i < 32usize {
        a[i] = bytes[i]
        i += 1usize
    }
    a[0] = a[0] & 248u8
    a[31] = a[31] & 127u8
    a[31] = a[31] | 64u8
    ret a
}

fn ed25519_public_from_secret(secret: Ed25519SecretKey) -> (Ed25519PublicKey, err) {
    let digest = hash.sha512(secret.bytes[0..])
    let a = clamp(digest[0..32])
    var public: Ed25519PublicKey = zero
    public.bytes = pt_encode(pt_mul(a, pt_base()))
    ret (public, ok)
}

fn ed25519_sign(secret: Ed25519SecretKey, message: []const u8) -> (Ed25519Signature, err) {
    let digest = hash.sha512(secret.bytes[0..])
    let a = clamp(digest[0..32])
    let base = pt_base()
    let public = pt_encode(pt_mul(a, base))
    var h = hash.sha512_init()
    hash.sha512_update(&h, digest[32..64])
    hash.sha512_update(&h, message)
    let r_digest = hash.sha512_done(&h)
    let r = sc_from_bytes(r_digest[0..])
    let r_bytes = sc_to_bytes(r)
    let big_r = pt_encode(pt_mul(r_bytes, base))
    var k_hash = hash.sha512_init()
    hash.sha512_update(&k_hash, big_r[0..])
    hash.sha512_update(&k_hash, public[0..])
    hash.sha512_update(&k_hash, message)
    let k_digest = hash.sha512_done(&k_hash)
    let k = sc_from_bytes(k_digest[0..])
    let s = sc_to_bytes(sc_add(r, sc_mul(k, sc_from_bytes(a[0..]))))
    var signature: Ed25519Signature = zero
    var i = 0usize
    while i < 32usize {
        signature.bytes[i] = big_r[i]
        signature.bytes[32usize + i] = s[i]
        i += 1usize
    }
    ret (signature, ok)
}

fn ed25519_verify(public: Ed25519PublicKey, message: []const u8, signature: Ed25519Signature) -> bool {
    let (a, a_ok) = pt_decode(public.bytes)
    if !a_ok { ret false }
    // Small order: eight times the point is the identity.
    let a2 = pt_add(a, a)
    let a4 = pt_add(a2, a2)
    if pt_is_identity(pt_add(a4, a4)) { ret false }
    var r_bytes: [32]u8 = zero
    var s_bytes: [32]u8 = zero
    var i = 0usize
    while i < 32usize {
        r_bytes[i] = signature.bytes[i]
        s_bytes[i] = signature.bytes[32usize + i]
        i += 1usize
    }
    let (r, r_ok) = pt_decode(r_bytes)
    if !r_ok { ret false }
    if !sc_canonical(s_bytes[0..]) { ret false }
    var k_hash = hash.sha512_init()
    hash.sha512_update(&k_hash, r_bytes[0..])
    hash.sha512_update(&k_hash, public.bytes[0..])
    hash.sha512_update(&k_hash, message)
    let k_digest = hash.sha512_done(&k_hash)
    let k = sc_to_bytes(sc_from_bytes(k_digest[0..]))
    let lhs = pt_encode(pt_mul(s_bytes, pt_base()))
    let rhs = pt_encode(pt_add(r, pt_mul(k, a)))
    ret bytes_equal(lhs, rhs)
}

// Ed25519ctx and Ed25519ph (RFC 8032 5.1): dom2(F, C) = "SigEd25519 no Ed25519 collisions" ||
// octet(F) || octet(|C|) || C, with F = 0 for Ed25519ctx and 1 for Ed25519ph, whose message is
// SHA-512(M). Plain Ed25519 above is the no-context, no-prehash case and is unchanged.
fn ed25519_dom2(ph: bool, ctx: []const u8, out: []u8) -> usize {
    let domain = "SigEd25519 no Ed25519 collisions"
    var at = 0usize
    while at < domain.len {
        out[at] = domain[at]
        at += 1usize
    }
    var flag = 0u8
    if ph { flag = 1u8 }
    out[at] = flag
    out[at + 1usize] = u8(ctx.len & 255usize)
    at += 2usize
    var i = 0usize
    while i < ctx.len {
        out[at + i] = ctx[i]
        i += 1usize
    }
    ret at + ctx.len
}

fn ed25519_sign_ext(secret: Ed25519SecretKey, message: []const u8, ctx: []const u8, ph: bool) -> (Ed25519Signature, err) {
    if ctx.len > 255usize { ret (zero, Invalid) }
    let digest = hash.sha512(secret.bytes[0..])
    let a = clamp(digest[0..32])
    let base = pt_base()
    let public = pt_encode(pt_mul(a, base))
    var dom: [289]u8 = zero
    let dom_len = ed25519_dom2(ph, ctx, dom[0..])
    var prehash: [64]u8 = zero
    var m: []const u8 = message
    if ph {
        prehash = hash.sha512(message)
        m = prehash[0..]
    }
    var h = hash.sha512_init()
    hash.sha512_update(&h, dom[0..dom_len])
    hash.sha512_update(&h, digest[32..64])
    hash.sha512_update(&h, m)
    let r_digest = hash.sha512_done(&h)
    let r = sc_from_bytes(r_digest[0..])
    let r_bytes = sc_to_bytes(r)
    let big_r = pt_encode(pt_mul(r_bytes, base))
    var k_hash = hash.sha512_init()
    hash.sha512_update(&k_hash, dom[0..dom_len])
    hash.sha512_update(&k_hash, big_r[0..])
    hash.sha512_update(&k_hash, public[0..])
    hash.sha512_update(&k_hash, m)
    let k_digest = hash.sha512_done(&k_hash)
    let k = sc_from_bytes(k_digest[0..])
    let s = sc_to_bytes(sc_add(r, sc_mul(k, sc_from_bytes(a[0..]))))
    var signature: Ed25519Signature = zero
    var i = 0usize
    while i < 32usize {
        signature.bytes[i] = big_r[i]
        signature.bytes[32usize + i] = s[i]
        i += 1usize
    }
    ret (signature, ok)
}

fn ed25519_verify_ext(public: Ed25519PublicKey, message: []const u8, ctx: []const u8, ph: bool, signature: Ed25519Signature) -> bool {
    if ctx.len > 255usize { ret false }
    let (a, a_ok) = pt_decode(public.bytes)
    if !a_ok { ret false }
    let a2 = pt_add(a, a)
    let a4 = pt_add(a2, a2)
    if pt_is_identity(pt_add(a4, a4)) { ret false }
    var r_bytes: [32]u8 = zero
    var s_bytes: [32]u8 = zero
    var i = 0usize
    while i < 32usize {
        r_bytes[i] = signature.bytes[i]
        s_bytes[i] = signature.bytes[32usize + i]
        i += 1usize
    }
    let (r, r_ok) = pt_decode(r_bytes)
    if !r_ok { ret false }
    if !sc_canonical(s_bytes[0..]) { ret false }
    var dom: [289]u8 = zero
    let dom_len = ed25519_dom2(ph, ctx, dom[0..])
    var prehash: [64]u8 = zero
    var m: []const u8 = message
    if ph {
        prehash = hash.sha512(message)
        m = prehash[0..]
    }
    var k_hash = hash.sha512_init()
    hash.sha512_update(&k_hash, dom[0..dom_len])
    hash.sha512_update(&k_hash, r_bytes[0..])
    hash.sha512_update(&k_hash, public.bytes[0..])
    hash.sha512_update(&k_hash, m)
    let k_digest = hash.sha512_done(&k_hash)
    let k = sc_to_bytes(sc_from_bytes(k_digest[0..]))
    let lhs = pt_encode(pt_mul(s_bytes, pt_base()))
    let rhs = pt_encode(pt_add(r, pt_mul(k, a)))
    ret bytes_equal(lhs, rhs)
}

fn ed25519ctx_sign(secret: Ed25519SecretKey, message: []const u8, ctx: []const u8) -> (Ed25519Signature, err) {
    let (signature, sign_error) = ed25519_sign_ext(secret, message, ctx, false)
    ret (signature, sign_error)
}

fn ed25519ctx_verify(public: Ed25519PublicKey, message: []const u8, ctx: []const u8, signature: Ed25519Signature) -> bool {
    ret ed25519_verify_ext(public, message, ctx, false, signature)
}

fn ed25519ph_sign(secret: Ed25519SecretKey, message: []const u8, ctx: []const u8) -> (Ed25519Signature, err) {
    let (signature, sign_error) = ed25519_sign_ext(secret, message, ctx, true)
    ret (signature, sign_error)
}

fn ed25519ph_verify(public: Ed25519PublicKey, message: []const u8, ctx: []const u8, signature: Ed25519Signature) -> bool {
    ret ed25519_verify_ext(public, message, ctx, true, signature)
}

// ECDSA P-256 verification for TLS and X.509. Values are eight little-endian
// 32-bit limbs; modular multiplication uses bounded double-and-add so the
// implementation needs no wider integer or platform crypto dependency.
// ponytail: verification handles public inputs, so variable-time scalar work is
// acceptable here; add a constant-time signing implementation only if signing is
// added to the public surface.
type P256Int = struct { v: [8]u32 }
type P256Affine = struct { x: P256Int, y: P256Int }
type P256Point = struct { x: P256Int, y: P256Int, z: P256Int }

fn p256_p() -> P256Int {
    ret P256Int { v: [8]u32{ 4294967295, 4294967295, 4294967295, 0, 0, 0, 1, 4294967295 } }
}

fn p256_n() -> P256Int {
    ret P256Int { v: [8]u32{ 4234356049, 4089039554, 2803342980, 3169254061, 4294967295, 4294967295, 0, 4294967295 } }
}

fn p256_b() -> P256Int {
    ret P256Int { v: [8]u32{ 668098635, 1003371582, 3428036854, 1696401072, 1989707452, 3018571093, 2855965671, 1522939352 } }
}

fn p256_base() -> P256Affine {
    let x = P256Int { v: [8]u32{ 3633889942, 4104206661, 770388896, 1996717441, 1671708914, 4173129445, 3777774151, 1796723186 } }
    let y = P256Int { v: [8]u32{ 935285237, 3417718888, 1798397646, 734933847, 2081398294, 2397563722, 4263149467, 1340293858 } }
    ret P256Affine { x: x, y: y }
}

fn p256_zero(a: P256Int) -> bool {
    var i = 0usize
    while i < 8usize {
        if a.v[i] != 0u32 { ret false }
        i += 1usize
    }
    ret true
}

fn p256_equal(a: P256Int, b: P256Int) -> bool {
    var i = 0usize
    while i < 8usize {
        if a.v[i] != b.v[i] { ret false }
        i += 1usize
    }
    ret true
}

fn p256_compare(a: P256Int, b: P256Int) -> i32 {
    var i = 8usize
    while i > 0usize {
        i -= 1usize
        if a.v[i] < b.v[i] { ret -1i32 }
        if a.v[i] > b.v[i] { ret 1i32 }
    }
    ret 0i32
}

fn p256_sub_raw(a: P256Int, b: P256Int) -> P256Int {
    var out: P256Int = zero
    var borrow = 0u64
    var i = 0usize
    while i < 8usize {
        let lhs = u64(a.v[i])
        let rhs = u64(b.v[i]) + borrow
        if lhs >= rhs {
            out.v[i] = u32(lhs - rhs)
            borrow = 0u64
        } else {
            out.v[i] = u32(lhs + 4294967296u64 - rhs)
            borrow = 1u64
        }
        i += 1usize
    }
    ret out
}

fn p256_add_mod(a: P256Int, b: P256Int, modulus: P256Int) -> P256Int {
    var out: P256Int = zero
    var carry = 0u64
    var i = 0usize
    while i < 8usize {
        let sum = u64(a.v[i]) + u64(b.v[i]) + carry
        out.v[i] = u32(sum & 4294967295u64)
        carry = sum >> 32u32
        i += 1usize
    }
    if carry != 0u64 || p256_compare(out, modulus) >= 0i32 { ret p256_sub_raw(out, modulus) }
    ret out
}

fn p256_sub_mod(a: P256Int, b: P256Int, modulus: P256Int) -> P256Int {
    if p256_compare(a, b) >= 0i32 { ret p256_sub_raw(a, b) }
    ret p256_sub_raw(modulus, p256_sub_raw(b, a))
}

fn p256_bit(a: P256Int, bit: usize) -> bool {
    ret ((a.v[bit / 32usize] >> u32(bit % 32usize)) & 1u32) != 0u32
}

fn p256_mul_mod(a: P256Int, b: P256Int, modulus: P256Int) -> P256Int {
    var out: P256Int = zero
    var addend = a
    var bit = 0usize
    while bit < 256usize {
        if p256_bit(b, bit) { out = p256_add_mod(out, addend, modulus) }
        addend = p256_add_mod(addend, addend, modulus)
        bit += 1usize
    }
    ret out
}

fn p256_pow_mod(a: P256Int, exponent: P256Int, modulus: P256Int) -> P256Int {
    var out: P256Int = zero
    out.v[0] = 1u32
    var base = a
    var bit = 0usize
    while bit < 256usize {
        if p256_bit(exponent, bit) { out = p256_mul_mod(out, base, modulus) }
        base = p256_mul_mod(base, base, modulus)
        bit += 1usize
    }
    ret out
}

fn p256_inverse(a: P256Int, modulus: P256Int) -> P256Int {
    var two: P256Int = zero
    two.v[0] = 2u32
    ret p256_pow_mod(a, p256_sub_raw(modulus, two), modulus)
}

fn p256_from_be(bytes: []const u8) -> (P256Int, bool) {
    var out: P256Int = zero
    if bytes.len == 0usize || bytes.len > 32usize { ret (out, false) }
    var i = 0usize
    while i < bytes.len {
        let from_end = bytes.len - 1usize - i
        out.v[from_end / 4usize] = out.v[from_end / 4usize] | (u32(bytes[i]) << u32((from_end % 4usize) * 8usize))
        i += 1usize
    }
    ret (out, true)
}

fn p256_field_add(a: P256Int, b: P256Int) -> P256Int { ret p256_add_mod(a, b, p256_p()) }
fn p256_field_sub(a: P256Int, b: P256Int) -> P256Int { ret p256_sub_mod(a, b, p256_p()) }
fn p256_field_mul(a: P256Int, b: P256Int) -> P256Int { ret p256_mul_mod(a, b, p256_p()) }
fn p256_field_square(a: P256Int) -> P256Int { ret p256_field_mul(a, a) }
fn p256_field_double(a: P256Int) -> P256Int { ret p256_field_add(a, a) }

fn p256_field_four(a: P256Int) -> P256Int { ret p256_field_double(p256_field_double(a)) }
fn p256_field_eight(a: P256Int) -> P256Int { ret p256_field_double(p256_field_four(a)) }

fn p256_point_double(point: P256Point) -> P256Point {
    if p256_zero(point.z) || p256_zero(point.y) { ret zero }
    let delta = p256_field_square(point.z)
    let gamma = p256_field_square(point.y)
    let beta = p256_field_mul(point.x, gamma)
    let product = p256_field_mul(p256_field_sub(point.x, delta), p256_field_add(point.x, delta))
    let alpha = p256_field_add(p256_field_double(product), product)
    let x = p256_field_sub(p256_field_square(alpha), p256_field_eight(beta))
    let z = p256_field_sub(p256_field_sub(p256_field_square(p256_field_add(point.y, point.z)), gamma), delta)
    let y = p256_field_sub(p256_field_mul(alpha, p256_field_sub(p256_field_four(beta), x)), p256_field_eight(p256_field_square(gamma)))
    ret P256Point { x: x, y: y, z: z }
}

fn p256_point_add_mixed(point: P256Point, affine: P256Affine) -> P256Point {
    if p256_zero(point.z) {
        var one: P256Int = zero
        one.v[0] = 1u32
        ret P256Point { x: affine.x, y: affine.y, z: one }
    }
    let zz = p256_field_square(point.z)
    let u = p256_field_mul(affine.x, zz)
    let s = p256_field_mul(affine.y, p256_field_mul(point.z, zz))
    let h = p256_field_sub(u, point.x)
    if p256_zero(h) {
        if p256_equal(s, point.y) { ret p256_point_double(point) }
        ret zero
    }
    let hh = p256_field_square(h)
    let i = p256_field_four(hh)
    let j = p256_field_mul(h, i)
    let r = p256_field_double(p256_field_sub(s, point.y))
    let v = p256_field_mul(point.x, i)
    let x = p256_field_sub(p256_field_sub(p256_field_square(r), j), p256_field_double(v))
    let y = p256_field_sub(p256_field_mul(r, p256_field_sub(v, x)), p256_field_double(p256_field_mul(point.y, j)))
    let z = p256_field_sub(p256_field_sub(p256_field_square(p256_field_add(point.z, h)), zz), hh)
    ret P256Point { x: x, y: y, z: z }
}

fn p256_public(public: P256PublicKey) -> (P256Affine, bool) {
    var out: P256Affine = zero
    if public.bytes[0] != 4u8 { ret (out, false) }
    let (x, x_ok) = p256_from_be(public.bytes[1usize..33usize])
    let (y, y_ok) = p256_from_be(public.bytes[33usize..65usize])
    let modulus = p256_p()
    if !x_ok || !y_ok || p256_compare(x, modulus) >= 0i32 || p256_compare(y, modulus) >= 0i32 { ret (out, false) }
    let x3 = p256_field_mul(p256_field_square(x), x)
    let three_x = p256_field_add(p256_field_double(x), x)
    let rhs = p256_field_add(p256_field_sub(x3, three_x), p256_b())
    if !p256_equal(p256_field_square(y), rhs) { ret (out, false) }
    ret (P256Affine { x: x, y: y }, true)
}

fn p256_der_integer(encoded: []const u8, at: *usize) -> (P256Int, bool) {
    var out: P256Int = zero
    if *at + 2usize > encoded.len || encoded[*at] != 2u8 { ret (out, false) }
    let length = usize(encoded[*at + 1usize])
    *at += 2usize
    if length == 0usize || length > 33usize || *at + length > encoded.len { ret (out, false) }
    var value = encoded[*at..*at + length]
    *at += length
    if (value[0] & 128u8) != 0u8 { ret (out, false) }
    if value.len > 1usize && value[0] == 0u8 {
        if (value[1] & 128u8) == 0u8 { ret (out, false) }
        value = value[1usize..]
    }
    let (parsed, parsed_ok) = p256_from_be(value)
    if !parsed_ok || p256_zero(parsed) || p256_compare(parsed, p256_n()) >= 0i32 { ret (out, false) }
    ret (parsed, true)
}

fn p256_signature(encoded: []const u8) -> (P256Int, P256Int, bool) {
    var empty: P256Int = zero
    if encoded.len < 8usize || encoded[0] != 48u8 || usize(encoded[1]) + 2usize != encoded.len { ret (empty, empty, false) }
    var at = 2usize
    let (r, r_ok) = p256_der_integer(encoded, &at)
    let (s, s_ok) = p256_der_integer(encoded, &at)
    if !r_ok || !s_ok || at != encoded.len { ret (empty, empty, false) }
    ret (r, s, true)
}

fn p256_joint_mul(u1: P256Int, u2: P256Int, public: P256Affine) -> P256Point {
    let base = p256_base()
    var out: P256Point = zero
    var bit = 256usize
    while bit > 0usize {
        bit -= 1usize
        out = p256_point_double(out)
        if p256_bit(u1, bit) { out = p256_point_add_mixed(out, base) }
        if p256_bit(u2, bit) { out = p256_point_add_mixed(out, public) }
    }
    ret out
}

// The digest of `message` under the hash `hash_id` names (160 SHA-1, 224 SHA-224, 256/384/512
// SHA-2 of that size, 5224 SHA-512/224, 5226 SHA-512/256) and its length in bytes; the length
// is zero for any other id.
fn digest_of(message: []const u8, hash_id: u16) -> ([64]u8, usize) {
    var out: [64]u8 = zero
    if hash_id == 160u16 {
        let d = hash.sha1(message)
        mem.copy[u8](out[0..], d[0..])
        ret (out, 20usize)
    }
    if hash_id == 224u16 {
        let d = hash.sha224(message)
        mem.copy[u8](out[0..], d[0..])
        ret (out, 28usize)
    }
    if hash_id == 5224u16 {
        let d = hash.sha512_224(message)
        mem.copy[u8](out[0..], d[0..])
        ret (out, 28usize)
    }
    if hash_id == 5226u16 {
        let d = hash.sha512_256(message)
        mem.copy[u8](out[0..], d[0..])
        ret (out, 32usize)
    }
    if hash_id == 256u16 {
        let d = hash.sha256(message)
        mem.copy[u8](out[0..], d[0..])
        ret (out, 32usize)
    }
    if hash_id == 384u16 {
        let d = hash.sha384(message)
        mem.copy[u8](out[0..], d[0..])
        ret (out, 48usize)
    }
    if hash_id == 512u16 {
        let d = hash.sha512(message)
        mem.copy[u8](out[0..], d[0..])
        ret (out, 64usize)
    }
    ret (out, 0usize)
}

// ECDSA P-256 over `message` hashed by `hash_id`: SHA-256 for ecdsa_secp256r1_sha256, SHA-384 or
// SHA-512 for a certificate a larger curve's key signed (the digest's leftmost 256 bits are used).
fn p256_verify_hash(public: P256PublicKey, message: []const u8, signature_der: []const u8, hash_id: u16) -> bool {
    let (digest, digest_len) = digest_of(message, hash_id)
    if digest_len == 0usize { ret false }
    ret p256_verify_digest(public, digest[..digest_len], signature_der)
}

fn p256_verify(public: P256PublicKey, message: []const u8, signature_der: []const u8) -> bool {
    ret p256_verify_hash(public, message, signature_der, 256u16)
}

// ECDSA P-256 over a digest the caller computed. A digest longer than the curve order contributes its
// leftmost 256 bits (FIPS 186-4 6.4).
fn p256_verify_digest(public: P256PublicKey, digest: []const u8, signature_der: []const u8) -> bool {
    let (point, point_ok) = p256_public(public)
    let (r, s, signature_ok) = p256_signature(signature_der)
    if !point_ok || !signature_ok { ret false }
    var take = digest.len
    if take > 32usize { take = 32usize }
    let (z, z_ok) = p256_from_be(digest[..take])
    if !z_ok { ret false }
    let order = p256_n()
    let inverse = p256_inverse(s, order)
    let u1 = p256_mul_mod(z, inverse, order)
    let u2 = p256_mul_mod(r, inverse, order)
    let result = p256_joint_mul(u1, u2, point)
    if p256_zero(result.z) { ret false }
    let z_inverse = p256_inverse(result.z, p256_p())
    var x = p256_field_mul(result.x, p256_field_square(z_inverse))
    if p256_compare(x, order) >= 0i32 { x = p256_sub_raw(x, order) }
    ret p256_equal(x, r)
}

// --- ECDSA P-384 verification (FIPS 186-4 D.1.2.4), for the TLS chains whose intermediates and roots
// sign with secp384r1 and SHA-384. Values are twelve little-endian 32-bit limbs. The P-256 verifier above
// multiplies by bit-serial double-and-add; at 384 bits that would cost seconds on an emulated core, so
// this one multiplies in Montgomery form (word-serial CIOS) over the field prime p and the group order n,
// each with its own constants worked out per call from the modulus alone. Like the P-256 verifier it
// handles only public inputs, so it is variable-time.
type P384PublicKey = struct { bytes: [97]u8 }
type P384Int = struct { v: [12]u32 }
type P384Affine = struct { x: P384Int, y: P384Int }
type P384Point = struct { x: P384Int, y: P384Int, z: P384Int }
// A Montgomery modulus: the modulus, -m^-1 mod 2^32, R mod m (the form of 1) and R^2 mod m, R = 2^384.
type P384Mod = struct { m: P384Int, ninv: u32, one: P384Int, r2: P384Int }

fn p384_p() -> P384Int {
    ret P384Int { v: [12]u32{ 4294967295, 0, 0, 4294967295, 4294967294, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295 } }
}

fn p384_n() -> P384Int {
    ret P384Int { v: [12]u32{ 3435473267, 3974895978, 1219536762, 1478102450, 4097256927, 3345173889, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295 } }
}

fn p384_b() -> P384Int {
    ret P384Int { v: [12]u32{ 3555470063, 713410797, 2318324125, 3327539597, 1343457114, 51644559, 4269883666, 404593774, 3824692505, 2559444331, 3795773412, 3006345127 } }
}

fn p384_base() -> P384Affine {
    let x = P384Int { v: [12]u32{ 1920338615, 978607672, 3210029420, 1426256477, 2186553912, 1509376480, 2343017368, 1847409506, 4079005044, 2394015518, 3196781879, 2861025826 } }
    let y = P384Int { v: [12]u32{ 2431258207, 2051218812, 494829981, 174109134, 3052452032, 3923390739, 681186428, 4176747965, 2459098153, 1570674879, 2519084143, 907533898 } }
    ret P384Affine { x: x, y: y }
}

fn p384_zero(a: P384Int) -> bool {
    var i = 0usize
    while i < 12usize {
        if a.v[i] != 0u32 { ret false }
        i += 1usize
    }
    ret true
}

fn p384_equal(a: P384Int, b: P384Int) -> bool {
    var i = 0usize
    while i < 12usize {
        if a.v[i] != b.v[i] { ret false }
        i += 1usize
    }
    ret true
}

fn p384_compare(a: P384Int, b: P384Int) -> i32 {
    var i = 12usize
    while i > 0usize {
        i -= 1usize
        if a.v[i] < b.v[i] { ret -1i32 }
        if a.v[i] > b.v[i] { ret 1i32 }
    }
    ret 0i32
}

fn p384_sub_raw(a: P384Int, b: P384Int) -> P384Int {
    var out: P384Int = zero
    var borrow = 0u64
    var i = 0usize
    while i < 12usize {
        let lhs = u64(a.v[i])
        let rhs = u64(b.v[i]) + borrow
        if lhs >= rhs {
            out.v[i] = u32(lhs - rhs)
            borrow = 0u64
        } else {
            out.v[i] = u32(lhs + 4294967296u64 - rhs)
            borrow = 1u64
        }
        i += 1usize
    }
    ret out
}

fn p384_add_mod(a: P384Int, b: P384Int, modulus: P384Int) -> P384Int {
    var out: P384Int = zero
    var carry = 0u64
    var i = 0usize
    while i < 12usize {
        let sum = u64(a.v[i]) + u64(b.v[i]) + carry
        out.v[i] = u32(sum & 4294967295u64)
        carry = sum >> 32u32
        i += 1usize
    }
    if carry != 0u64 || p384_compare(out, modulus) >= 0i32 { ret p384_sub_raw(out, modulus) }
    ret out
}

fn p384_sub_mod(a: P384Int, b: P384Int, modulus: P384Int) -> P384Int {
    if p384_compare(a, b) >= 0i32 { ret p384_sub_raw(a, b) }
    ret p384_sub_raw(modulus, p384_sub_raw(b, a))
}

fn p384_bit(a: P384Int, bit: usize) -> bool {
    ret ((a.v[bit / 32usize] >> u32(bit % 32usize)) & 1u32) != 0u32
}

// The constants Montgomery multiplication needs for an odd modulus `m`.
fn p384_mod(m: P384Int) -> P384Mod {
    var inverse = m.v[0]
    var round = 0usize
    while round < 5usize {
        inverse = inverse *% (2u32 -% (m.v[0] *% inverse))
        round += 1usize
    }
    var one: P384Int = zero
    one.v[0] = 1u32
    var bit = 0usize
    while bit < 384usize {
        one = p384_add_mod(one, one, m)
        bit += 1usize
    }
    var r2 = one
    bit = 0usize
    while bit < 384usize {
        r2 = p384_add_mod(r2, r2, m)
        bit += 1usize
    }
    ret P384Mod { m: m, ninv: 0u32 -% inverse, one: one, r2: r2 }
}

// a * b / R mod m (finely integrated operand scanning): twelve rounds of one row of a * b[i] and one
// row of q * m, q chosen to clear the lowest word, each word shifted down as it is cleared.
fn p384_mont_mul(f: *P384Mod, a: P384Int, b: P384Int) -> P384Int {
    var t: [14]u32 = zero
    var i = 0usize
    while i < 12usize {
        let bi = u64(b.v[i])
        var carry = 0u64
        var j = 0usize
        while j < 12usize {
            let s = u64(t[j]) + u64(a.v[j]) * bi + carry
            t[j] = u32(s & 4294967295u64)
            carry = s >> 32u32
            j += 1usize
        }
        let top = u64(t[12]) + carry
        t[12] = u32(top & 4294967295u64)
        t[13] = u32(top >> 32u32)
        let q = u64(t[0] *% f.ninv)
        carry = (u64(t[0]) + q * u64(f.m.v[0])) >> 32u32
        j = 1usize
        while j < 12usize {
            let s = u64(t[j]) + q * u64(f.m.v[j]) + carry
            t[j - 1usize] = u32(s & 4294967295u64)
            carry = s >> 32u32
            j += 1usize
        }
        let high = u64(t[12]) + carry
        t[11] = u32(high & 4294967295u64)
        t[12] = t[13] + u32(high >> 32u32)
        t[13] = 0u32
        i += 1usize
    }
    var out: P384Int = zero
    i = 0usize
    while i < 12usize {
        out.v[i] = t[i]
        i += 1usize
    }
    if t[12] != 0u32 || p384_compare(out, f.m) >= 0i32 { ret p384_sub_raw(out, f.m) }
    ret out
}

fn p384_to_mont(f: *P384Mod, a: P384Int) -> P384Int { ret p384_mont_mul(f, a, f.r2) }

fn p384_from_mont(f: *P384Mod, a: P384Int) -> P384Int {
    var one: P384Int = zero
    one.v[0] = 1u32
    ret p384_mont_mul(f, a, one)
}

// a^(m-2) mod m for a prime m, a and the result in Montgomery form.
fn p384_inverse(f: *P384Mod, a: P384Int) -> P384Int {
    var two: P384Int = zero
    two.v[0] = 2u32
    let exponent = p384_sub_raw(f.m, two)
    var out = f.one
    var bit = 384usize
    while bit > 0usize {
        bit -= 1usize
        out = p384_mont_mul(f, out, out)
        if p384_bit(exponent, bit) { out = p384_mont_mul(f, out, a) }
    }
    ret out
}

fn p384_from_be(bytes: []const u8) -> (P384Int, bool) {
    var out: P384Int = zero
    if bytes.len == 0usize || bytes.len > 48usize { ret (out, false) }
    var i = 0usize
    while i < bytes.len {
        let from_end = bytes.len - 1usize - i
        out.v[from_end / 4usize] = out.v[from_end / 4usize] | (u32(bytes[i]) << u32((from_end % 4usize) * 8usize))
        i += 1usize
    }
    ret (out, true)
}

fn p384_field_add(f: *P384Mod, a: P384Int, b: P384Int) -> P384Int { ret p384_add_mod(a, b, f.m) }
fn p384_field_sub(f: *P384Mod, a: P384Int, b: P384Int) -> P384Int { ret p384_sub_mod(a, b, f.m) }
fn p384_field_mul(f: *P384Mod, a: P384Int, b: P384Int) -> P384Int { ret p384_mont_mul(f, a, b) }
fn p384_field_square(f: *P384Mod, a: P384Int) -> P384Int { ret p384_mont_mul(f, a, a) }
fn p384_field_double(f: *P384Mod, a: P384Int) -> P384Int { ret p384_add_mod(a, a, f.m) }
fn p384_field_four(f: *P384Mod, a: P384Int) -> P384Int { ret p384_field_double(f, p384_field_double(f, a)) }
fn p384_field_eight(f: *P384Mod, a: P384Int) -> P384Int { ret p384_field_double(f, p384_field_four(f, a)) }

// Jacobian doubling for a = -3 (dbl-2001-b), coordinates in Montgomery form; infinity has z = 0.
fn p384_point_double(f: *P384Mod, point: P384Point) -> P384Point {
    if p384_zero(point.z) || p384_zero(point.y) { ret zero }
    let delta = p384_field_square(f, point.z)
    let gamma = p384_field_square(f, point.y)
    let beta = p384_field_mul(f, point.x, gamma)
    let product = p384_field_mul(f, p384_field_sub(f, point.x, delta), p384_field_add(f, point.x, delta))
    let alpha = p384_field_add(f, p384_field_double(f, product), product)
    let x = p384_field_sub(f, p384_field_square(f, alpha), p384_field_eight(f, beta))
    let z = p384_field_sub(f, p384_field_sub(f, p384_field_square(f, p384_field_add(f, point.y, point.z)), gamma), delta)
    let y = p384_field_sub(f, p384_field_mul(f, alpha, p384_field_sub(f, p384_field_four(f, beta), x)), p384_field_eight(f, p384_field_square(f, gamma)))
    ret P384Point { x: x, y: y, z: z }
}

// Mixed addition (Jacobian + affine, madd-2007-bl); the affine point's coordinates are in Montgomery form.
fn p384_point_add_mixed(f: *P384Mod, point: P384Point, affine: P384Affine) -> P384Point {
    if p384_zero(point.z) { ret P384Point { x: affine.x, y: affine.y, z: f.one } }
    let zz = p384_field_square(f, point.z)
    let u = p384_field_mul(f, affine.x, zz)
    let s = p384_field_mul(f, affine.y, p384_field_mul(f, point.z, zz))
    let h = p384_field_sub(f, u, point.x)
    if p384_zero(h) {
        if p384_equal(s, point.y) { ret p384_point_double(f, point) }
        ret zero
    }
    let hh = p384_field_square(f, h)
    let i = p384_field_four(f, hh)
    let j = p384_field_mul(f, h, i)
    let r = p384_field_double(f, p384_field_sub(f, s, point.y))
    let v = p384_field_mul(f, point.x, i)
    let x = p384_field_sub(f, p384_field_sub(f, p384_field_square(f, r), j), p384_field_double(f, v))
    let y = p384_field_sub(f, p384_field_mul(f, r, p384_field_sub(f, v, x)), p384_field_double(f, p384_field_mul(f, point.y, j)))
    let z = p384_field_sub(f, p384_field_sub(f, p384_field_square(f, p384_field_add(f, point.z, h)), zz), hh)
    ret P384Point { x: x, y: y, z: z }
}

// The public key's point in Montgomery form, if it is a point of the curve (y^2 = x^3 - 3x + b).
fn p384_public(f: *P384Mod, public: P384PublicKey) -> (P384Affine, bool) {
    var out: P384Affine = zero
    if public.bytes[0] != 4u8 { ret (out, false) }
    let (x, x_ok) = p384_from_be(public.bytes[1usize..49usize])
    let (y, y_ok) = p384_from_be(public.bytes[49usize..97usize])
    if !x_ok || !y_ok || p384_compare(x, f.m) >= 0i32 || p384_compare(y, f.m) >= 0i32 { ret (out, false) }
    let xm = p384_to_mont(f, x)
    let ym = p384_to_mont(f, y)
    let x3 = p384_field_mul(f, p384_field_square(f, xm), xm)
    let three_x = p384_field_add(f, p384_field_double(f, xm), xm)
    let rhs = p384_field_add(f, p384_field_sub(f, x3, three_x), p384_to_mont(f, p384_b()))
    if !p384_equal(p384_field_square(f, ym), rhs) { ret (out, false) }
    ret (P384Affine { x: xm, y: ym }, true)
}

fn p384_der_integer(encoded: []const u8, at: *usize) -> (P384Int, bool) {
    var out: P384Int = zero
    if *at + 2usize > encoded.len || encoded[*at] != 2u8 { ret (out, false) }
    let length = usize(encoded[*at + 1usize])
    *at += 2usize
    if length == 0usize || length > 49usize || *at + length > encoded.len { ret (out, false) }
    var value = encoded[*at..*at + length]
    *at += length
    if (value[0] & 128u8) != 0u8 { ret (out, false) }
    if value.len > 1usize && value[0] == 0u8 {
        if (value[1] & 128u8) == 0u8 { ret (out, false) }
        value = value[1usize..]
    }
    let (parsed, parsed_ok) = p384_from_be(value)
    if !parsed_ok || p384_zero(parsed) || p384_compare(parsed, p384_n()) >= 0i32 { ret (out, false) }
    ret (parsed, true)
}

fn p384_signature(encoded: []const u8) -> (P384Int, P384Int, bool) {
    var empty: P384Int = zero
    if encoded.len < 8usize || encoded[0] != 48u8 || usize(encoded[1]) + 2usize != encoded.len { ret (empty, empty, false) }
    var at = 2usize
    let (r, r_ok) = p384_der_integer(encoded, &at)
    let (s, s_ok) = p384_der_integer(encoded, &at)
    if !r_ok || !s_ok || at != encoded.len { ret (empty, empty, false) }
    ret (r, s, true)
}

// u1 * G + u2 * Q, the scalars plain integers, the points affine in Montgomery form.
fn p384_joint_mul(f: *P384Mod, u1: P384Int, u2: P384Int, public: P384Affine) -> P384Point {
    let base = p384_base()
    let base_m = P384Affine { x: p384_to_mont(f, base.x), y: p384_to_mont(f, base.y) }
    var out: P384Point = zero
    var bit = 384usize
    while bit > 0usize {
        bit -= 1usize
        out = p384_point_double(f, out)
        if p384_bit(u1, bit) { out = p384_point_add_mixed(f, out, base_m) }
        if p384_bit(u2, bit) { out = p384_point_add_mixed(f, out, public) }
    }
    ret out
}

// ECDSA P-384 over a digest the caller computed; one longer than the order contributes its leftmost 384 bits.
fn p384_verify_digest(public: P384PublicKey, digest: []const u8, signature_der: []const u8) -> bool {
    var field = p384_mod(p384_p())
    let (point, point_ok) = p384_public(&field, public)
    let (r, s, signature_ok) = p384_signature(signature_der)
    if !point_ok || !signature_ok { ret false }
    var take = digest.len
    if take > 48usize { take = 48usize }
    let (z0, z_ok) = p384_from_be(digest[..take])
    if !z_ok { ret false }
    var z = z0
    let order = p384_n()
    if p384_compare(z, order) >= 0i32 { z = p384_sub_raw(z, order) }
    var group = p384_mod(order)
    let w = p384_inverse(&group, p384_to_mont(&group, s))
    let u1 = p384_mont_mul(&group, z, w)
    let u2 = p384_mont_mul(&group, r, w)
    let result = p384_joint_mul(&field, u1, u2, point)
    if p384_zero(result.z) { ret false }
    let z_inverse = p384_inverse(&field, result.z)
    let x = p384_from_mont(&field, p384_field_mul(&field, result.x, p384_field_square(&field, z_inverse)))
    var reduced = x
    if p384_compare(reduced, order) >= 0i32 { reduced = p384_sub_raw(reduced, order) }
    ret p384_equal(reduced, r)
}

// ECDSA P-384 over `message` hashed by `hash_id` (SHA-384 for ecdsa_secp384r1_sha384).
fn p384_verify_hash(public: P384PublicKey, message: []const u8, signature_der: []const u8, hash_id: u16) -> bool {
    let (digest, digest_len) = digest_of(message, hash_id)
    if digest_len == 0usize { ret false }
    ret p384_verify_digest(public, digest[..digest_len], signature_der)
}

fn p384_verify(public: P384PublicKey, message: []const u8, signature_der: []const u8) -> bool {
    ret p384_verify_hash(public, message, signature_der, 384u16)
}

// --- ECDSA P-256 signing is unavailable until the verifier's variable-time integer
// and point arithmetic has a constant-time replacement. Verification remains public.
type P256SecretKey = struct { bytes: [32]u8 }

fn p256_to_be(a: P256Int) -> [32]u8 {
    var out: [32]u8 = zero
    var i = 0usize
    while i < 32usize {
        let from_end = 31usize - i
        out[i] = u8((a.v[from_end / 4usize] >> u32((from_end % 4usize) * 8usize)) & 255u32)
        i += 1usize
    }
    ret out
}

fn p256_to_affine(point: P256Point) -> P256Affine {
    let z_inverse = p256_inverse(point.z, p256_p())
    let zz = p256_field_square(z_inverse)
    ret P256Affine { x: p256_field_mul(point.x, zz), y: p256_field_mul(point.y, p256_field_mul(zz, z_inverse)) }
}

fn p256_scalar_valid(k: P256Int) -> bool { ret !p256_zero(k) && p256_compare(k, p256_n()) < 0i32 }

fn p256_base_mul(scalar: P256Int) -> P256Affine {
    var none: P256Int = zero
    ret p256_to_affine(p256_joint_mul(scalar, none, p256_base()))
}

fn p256_public_from_secret(secret: P256SecretKey) -> (P256PublicKey, err) {
    ret (zero, Unsupported)
    let (d, d_ok) = p256_from_be(secret.bytes[0..])
    if !d_ok || !p256_scalar_valid(d) { ret (zero, InvalidKey) }
    let point = p256_base_mul(d)
    let x = p256_to_be(point.x)
    let y = p256_to_be(point.y)
    var public: P256PublicKey = zero
    public.bytes[0] = 4u8
    var i = 0usize
    while i < 32usize {
        public.bytes[1usize + i] = x[i]
        public.bytes[33usize + i] = y[i]
        i += 1usize
    }
    ret (public, ok)
}

// One DER INTEGER, minimal: leading zero bytes dropped, a zero byte prepended when
// the top bit is set. Returns the bytes written.
fn p256_der_put(out: []u8, at: usize, value: P256Int) -> usize {
    let bytes = p256_to_be(value)
    var start = 0usize
    while start < 31usize && bytes[start] == 0u8 { start += 1usize }
    let length = 32usize - start
    var pad = 0usize
    if (bytes[start] & 128u8) != 0u8 { pad = 1usize }
    out[at] = 2u8
    out[at + 1usize] = u8(length + pad)
    if pad == 1usize { out[at + 2usize] = 0u8 }
    var i = 0usize
    while i < length {
        out[at + 2usize + pad + i] = bytes[start + i]
        i += 1usize
    }
    ret 2usize + pad + length
}

fn p256_sign(secret: P256SecretKey, message: []const u8, out: []u8) -> (usize, err) {
    ret (0usize, Unsupported)
    let (d, d_ok) = p256_from_be(secret.bytes[0..])
    if !d_ok || !p256_scalar_valid(d) { ret (0usize, InvalidKey) }
    if out.len < 72usize { ret (0usize, TooSmall) }
    let order = p256_n()
    let digest = hash.sha256(message)
    let (h, _) = p256_from_be(digest[0..])
    var z = h
    if p256_compare(z, order) >= 0i32 { z = p256_sub_raw(z, order) }
    let z_bytes = p256_to_be(z)
    // RFC 6979 3.2: K and V seeded from the key and the reduced digest.
    var v: [32]u8 = zero
    var k_key: [32]u8 = zero
    var seed: [97]u8 = zero
    var i = 0usize
    while i < 32usize {
        v[i] = 1u8
        seed[i] = 1u8
        seed[33usize + i] = secret.bytes[i]
        seed[65usize + i] = z_bytes[i]
        i += 1usize
    }
    k_key = mac.hmac_sha256(k_key[0..], seed[0..])
    v = mac.hmac_sha256(k_key[0..], v[0..])
    i = 0usize
    while i < 32usize {
        seed[i] = v[i]
        i += 1usize
    }
    seed[32] = 1u8
    k_key = mac.hmac_sha256(k_key[0..], seed[0..])
    v = mac.hmac_sha256(k_key[0..], v[0..])
    var attempts = 0usize
    while attempts < 64usize {
        attempts += 1usize
        v = mac.hmac_sha256(k_key[0..], v[0..])
        let (nonce, _) = p256_from_be(v[0..])
        if p256_scalar_valid(nonce) {
            let point = p256_base_mul(nonce)
            var r = point.x
            if p256_compare(r, order) >= 0i32 { r = p256_sub_raw(r, order) }
            if !p256_zero(r) {
                let s = p256_mul_mod(p256_inverse(nonce, order), p256_add_mod(z, p256_mul_mod(r, d, order), order), order)
                if !p256_zero(s) {
                    let r_len = p256_der_put(out, 2usize, r)
                    let s_len = p256_der_put(out, 2usize + r_len, s)
                    out[0] = 48u8
                    out[1] = u8(r_len + s_len)
                    ret (2usize + r_len + s_len, ok)
                }
            }
        }
        var step: [33]u8 = zero
        i = 0usize
        while i < 32usize {
            step[i] = v[i]
            i += 1usize
        }
        k_key = mac.hmac_sha256(k_key[0..], step[0..])
        v = mac.hmac_sha256(k_key[0..], v[0..])
    }
    ret (0usize, InvalidKey)
}

// --- BIP-340 Schnorr verification over secp256k1 (a = 0, b = 7). Secret-key
// derivation and signing are unavailable until this variable-time integer and point
// arithmetic has a constant-time replacement.
fn k1_p() -> P256Int {
    ret P256Int { v: [8]u32{ 4294966319, 4294967294, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295 } }
}

fn k1_n() -> P256Int {
    ret P256Int { v: [8]u32{ 3493216577, 3218235020, 2940772411, 3132021990, 4294967294, 4294967295, 4294967295, 4294967295 } }
}

fn k1_base() -> P256Affine {
    let x = P256Int { v: [8]u32{ 385357720, 1509065051, 768485593, 43777243, 3464956679, 1436574357, 4191992748, 2042521214 } }
    let y = P256Int { v: [8]u32{ 4212184248, 2621952143, 2793755673, 4246189128, 235997352, 1571093500, 648266853, 1211816567 } }
    ret P256Affine { x: x, y: y }
}

fn k1_mul(a: P256Int, b: P256Int) -> P256Int { ret p256_mul_mod(a, b, k1_p()) }
fn k1_add(a: P256Int, b: P256Int) -> P256Int { ret p256_add_mod(a, b, k1_p()) }
fn k1_sub(a: P256Int, b: P256Int) -> P256Int { ret p256_sub_mod(a, b, k1_p()) }

fn k1_double(point: P256Point) -> P256Point {
    if p256_zero(point.z) || p256_zero(point.y) { ret zero }
    let yy = k1_mul(point.y, point.y)
    let xyy = k1_mul(point.x, yy)
    let s = k1_add(k1_add(xyy, xyy), k1_add(xyy, xyy))
    let xx = k1_mul(point.x, point.x)
    let m = k1_add(k1_add(xx, xx), xx)
    let x = k1_sub(k1_mul(m, m), k1_add(s, s))
    let yyyy = k1_mul(yy, yy)
    let four = k1_add(k1_add(yyyy, yyyy), k1_add(yyyy, yyyy))
    let y = k1_sub(k1_mul(m, k1_sub(s, x)), k1_add(four, four))
    let yz = k1_mul(point.y, point.z)
    ret P256Point { x: x, y: y, z: k1_add(yz, yz) }
}

fn k1_add_mixed(point: P256Point, affine: P256Affine) -> P256Point {
    if p256_zero(point.z) {
        var one: P256Int = zero
        one.v[0] = 1u32
        ret P256Point { x: affine.x, y: affine.y, z: one }
    }
    let zz = k1_mul(point.z, point.z)
    let u2 = k1_mul(affine.x, zz)
    let s2 = k1_mul(affine.y, k1_mul(point.z, zz))
    let h = k1_sub(u2, point.x)
    let r = k1_sub(s2, point.y)
    if p256_zero(h) {
        if p256_zero(r) { ret k1_double(point) }
        ret zero
    }
    let hh = k1_mul(h, h)
    let hhh = k1_mul(h, hh)
    let xhh = k1_mul(point.x, hh)
    let x = k1_sub(k1_sub(k1_mul(r, r), hhh), k1_add(xhh, xhh))
    let y = k1_sub(k1_mul(r, k1_sub(xhh, x)), k1_mul(point.y, hhh))
    ret P256Point { x: x, y: y, z: k1_mul(point.z, h) }
}

fn k1_joint_mul(u1: P256Int, u2: P256Int, public: P256Affine) -> P256Point {
    let base = k1_base()
    var out: P256Point = zero
    var bit = 256usize
    while bit > 0usize {
        bit -= 1usize
        out = k1_double(out)
        if p256_bit(u1, bit) { out = k1_add_mixed(out, base) }
        if p256_bit(u2, bit) { out = k1_add_mixed(out, public) }
    }
    ret out
}

fn k1_to_affine(point: P256Point) -> P256Affine {
    let z_inverse = p256_inverse(point.z, k1_p())
    let zz = k1_mul(z_inverse, z_inverse)
    ret P256Affine { x: k1_mul(point.x, zz), y: k1_mul(point.y, k1_mul(zz, z_inverse)) }
}

fn k1_odd(a: P256Int) -> bool { ret (a.v[0] & 1u32) == 1u32 }

// The point with the given x and even y, when x is on the curve: y = (x^3 + 7)^((p+1)/4).
fn k1_lift_x(x_bytes: []const u8) -> (P256Affine, bool) {
    let (x, x_ok) = p256_from_be(x_bytes)
    if !x_ok || p256_compare(x, k1_p()) >= 0i32 { ret (zero, false) }
    var seven: P256Int = zero
    seven.v[0] = 7u32
    let c = k1_add(k1_mul(k1_mul(x, x), x), seven)
    let exponent = P256Int { v: [8]u32{ 3221225228, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295, 1073741823 } }
    var y = p256_pow_mod(c, exponent, k1_p())
    if !p256_equal(k1_mul(y, y), c) { ret (zero, false) }
    if k1_odd(y) { y = p256_sub_raw(k1_p(), y) }
    ret (P256Affine { x: x, y: y }, true)
}

fn k1_scalar_mod_n(bytes: []const u8) -> P256Int {
    let (value, _) = p256_from_be(bytes)
    if p256_compare(value, k1_n()) >= 0i32 { ret p256_sub_raw(value, k1_n()) }
    ret value
}

fn tagged_hash_init(tag: []const u8) -> hash.Sha256 {
    let tag_digest = hash.sha256(tag)
    var h = hash.sha256_init()
    hash.sha256_update(&h, tag_digest[0..])
    hash.sha256_update(&h, tag_digest[0..])
    ret h
}

fn schnorr_challenge(r_bytes: []const u8, public_x: []const u8, message: []const u8) -> P256Int {
    var h = tagged_hash_init("BIP0340/challenge")
    hash.sha256_update(&h, r_bytes)
    hash.sha256_update(&h, public_x)
    hash.sha256_update(&h, message)
    let digest = hash.sha256_done(&h)
    ret k1_scalar_mod_n(digest[0..])
}

// The x-only public key of a secret scalar.
fn schnorr_public_from_secret(secret: [32]u8) -> ([32]u8, err) {
    ret (zero, Unsupported)
    let (d, d_ok) = p256_from_be(secret[0..])
    if !d_ok || p256_zero(d) || p256_compare(d, k1_n()) >= 0i32 { ret (zero, InvalidKey) }
    var none: P256Int = zero
    ret (p256_to_be(k1_to_affine(k1_joint_mul(d, none, k1_base())).x), ok)
}

// BIP-340 signing of a message (any length) with 32 bytes of auxiliary randomness (all
// zero is allowed and still yields a sound, deterministic signature).
fn schnorr_sign(secret: [32]u8, message: []const u8, aux: [32]u8) -> ([64]u8, err) {
    ret (zero, Unsupported)
    let (d0, d_ok) = p256_from_be(secret[0..])
    let order = k1_n()
    if !d_ok || p256_zero(d0) || p256_compare(d0, order) >= 0i32 { ret (zero, InvalidKey) }
    var none: P256Int = zero
    let public = k1_to_affine(k1_joint_mul(d0, none, k1_base()))
    var d = d0
    if k1_odd(public.y) { d = p256_sub_raw(order, d0) }
    let public_x = p256_to_be(public.x)
    let d_bytes = p256_to_be(d)
    var aux_hash = tagged_hash_init("BIP0340/aux")
    hash.sha256_update(&aux_hash, aux[0..])
    let aux_digest = hash.sha256_done(&aux_hash)
    var t: [32]u8 = zero
    var i = 0usize
    while i < 32usize {
        t[i] = d_bytes[i] ^ aux_digest[i]
        i += 1usize
    }
    var nonce_hash = tagged_hash_init("BIP0340/nonce")
    hash.sha256_update(&nonce_hash, t[0..])
    hash.sha256_update(&nonce_hash, public_x[0..])
    hash.sha256_update(&nonce_hash, message)
    let nonce_digest = hash.sha256_done(&nonce_hash)
    let k0 = k1_scalar_mod_n(nonce_digest[0..])
    if p256_zero(k0) { ret (zero, InvalidKey) }
    let r_point = k1_to_affine(k1_joint_mul(k0, none, k1_base()))
    var k = k0
    if k1_odd(r_point.y) { k = p256_sub_raw(order, k0) }
    let r_bytes = p256_to_be(r_point.x)
    let e = schnorr_challenge(r_bytes[0..], public_x[0..], message)
    let s_bytes = p256_to_be(p256_add_mod(k, p256_mul_mod(e, d, order), order))
    var signature: [64]u8 = zero
    i = 0usize
    while i < 32usize {
        signature[i] = r_bytes[i]
        signature[32usize + i] = s_bytes[i]
        i += 1usize
    }
    ret (signature, ok)
}

fn schnorr(secret: [32]u8, message: []const u8, aux: [32]u8) -> ([64]u8, err) {
    let (signature, sign_error) = schnorr_sign(secret, message, aux)
    ret (signature, sign_error)
}

fn schnorr_verify(public_x: [32]u8, message: []const u8, signature: [64]u8) -> bool {
    let (public, public_ok) = k1_lift_x(public_x[0..])
    if !public_ok { ret false }
    let (r, r_ok) = p256_from_be(signature[0..32])
    let (s, s_ok) = p256_from_be(signature[32..64])
    let order = k1_n()
    if !r_ok || !s_ok || p256_compare(r, k1_p()) >= 0i32 || p256_compare(s, order) >= 0i32 { ret false }
    let e = schnorr_challenge(signature[0..32], public_x[0..], message)
    let result = k1_joint_mul(s, p256_sub_raw(order, e), public)
    if p256_zero(result.z) { ret false }
    let affine = k1_to_affine(result)
    if k1_odd(affine.y) { ret false }
    ret p256_equal(affine.x, r)
}

// --- ECDSA P-521 (secp521r1, SHA-512). The field and curve arithmetic runs on
// `e.algo.bignum` in Jacobian coordinates, so one inversion closes a scalar multiplication;
// signing is RFC 6979 deterministic with HMAC-SHA-512. Variable-time, like the other private
// operations here; a constant-time schedule is L220's hardening item.
type P521SecretKey = struct { bytes: [66]u8 }
type P521PublicKey = struct { bytes: [133]u8 }
type P521Point = struct { x: bignum.Int, y: bignum.Int, z: bignum.Int, infinity: bool }

fn p521_p_hex() -> str { ret "01FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF" }
fn p521_n_hex() -> str { ret "01FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFA51868783BF2F966B7FCC0148F709A5D03BB5C9B8899C47AEBB6FB71E91386409" }
fn p521_b_hex() -> str { ret "0051953EB9618E1C9A1F929A21A0B68540EEA2DA725B99B315F3B8B489918EF109E156193951EC7E937B1652C0BD3BB1BF073573DF883D2C34F1EF451FD46B503F00" }
fn p521_gx_hex() -> str { ret "00C6858E06B70404E9CD9E3ECB662395B4429C648139053FB521F828AF606B4D3DBAA14B5E77EFE75928FE1DC127A2FFA8DE3348B3C1856A429BF97E7E31C2E5BD66" }
fn p521_gy_hex() -> str { ret "011839296A789A3BC0045C8A5FB42C7D1BD998F54449579B446817AFBD17273E662C97EE72995EF42640C550B9013FAD0761353C7086A272C24088BE94769FD16650" }

fn p521_p(a: *mem.Arena) -> bignum.Int {
    let (v, _) = bignum.int_parse(a, p521_p_hex(), 16u8)
    ret v
}

fn p521_n(a: *mem.Arena) -> bignum.Int {
    let (v, _) = bignum.int_parse(a, p521_n_hex(), 16u8)
    ret v
}

fn p521_zero_int(a: *mem.Arena) -> bignum.Int {
    let (v, _) = bignum.int_from_i64(a, 0i64)
    ret v
}

fn p521_one_point(a: *mem.Arena, p: bignum.Int) -> P521Point {
    let (x, _) = bignum.int_parse(a, p521_gx_hex(), 16u8)
    let (y, _) = bignum.int_parse(a, p521_gy_hex(), 16u8)
    let (z, _) = bignum.int_from_i64(a, 1i64)
    ret P521Point { x: x, y: y, z: z, infinity: false }
}

fn p521_infinity(a: *mem.Arena) -> P521Point {
    let (z, _) = bignum.int_from_i64(a, 0i64)
    ret P521Point { x: z, y: z, z: z, infinity: true }
}

fn p521_add(a: *mem.Arena, x: bignum.Int, y: bignum.Int, p: bignum.Int) -> bignum.Int {
    let (sum, _) = bignum.int_add(a, x, y)
    if bignum.int_cmp(sum, p) >= 0i32 {
        let (diff, _) = bignum.int_sub(a, sum, p)
        ret diff
    }
    ret sum
}

fn p521_sub(a: *mem.Arena, x: bignum.Int, y: bignum.Int, p: bignum.Int) -> bignum.Int {
    let (diff, _) = bignum.int_sub(a, x, y)
    if bignum.int_cmp(diff, p521_zero_int(a)) < 0i32 {
        let (sum, _) = bignum.int_add(a, diff, p)
        ret sum
    }
    ret diff
}

fn p521_mul(a: *mem.Arena, x: bignum.Int, y: bignum.Int, p: bignum.Int) -> bignum.Int {
    let (product, _) = bignum.int_mul(a, x, y)
    let (_, remainder, _) = bignum.int_divmod(a, product, p)
    ret remainder
}

fn p521_square(a: *mem.Arena, x: bignum.Int, p: bignum.Int) -> bignum.Int { ret p521_mul(a, x, x, p) }

fn p521_small(a: *mem.Arena, x: bignum.Int, n: usize, p: bignum.Int) -> bignum.Int {
    var acc = x
    var i = 1usize
    while i < n {
        acc = p521_add(a, acc, x, p)
        i += 1usize
    }
    ret acc
}

fn p521_double(a: *mem.Arena, point: P521Point, p: bignum.Int) -> P521Point {
    if point.infinity { ret point }
    if bignum.int_cmp(point.y, p521_zero_int(a)) == 0i32 { ret p521_infinity(a) }
    let delta = p521_square(a, point.z, p)
    let gamma = p521_square(a, point.y, p)
    let beta = p521_mul(a, point.x, gamma, p)
    let t1 = p521_sub(a, point.x, delta, p)
    let t2 = p521_add(a, point.x, delta, p)
    let alpha = p521_small(a, p521_mul(a, t1, t2, p), 3usize, p)
    let x3 = p521_sub(a, p521_square(a, alpha, p), p521_small(a, beta, 8usize, p), p)
    let z3 = p521_sub(a, p521_sub(a, p521_square(a, p521_add(a, point.y, point.z, p), p), gamma, p), delta, p)
    let four_beta = p521_small(a, beta, 4usize, p)
    let y3 = p521_sub(a, p521_mul(a, alpha, p521_sub(a, four_beta, x3, p), p), p521_small(a, p521_square(a, gamma, p), 8usize, p), p)
    ret P521Point { x: x3, y: y3, z: z3, infinity: false }
}

fn p521_point_add(a: *mem.Arena, left: P521Point, right: P521Point, p: bignum.Int) -> P521Point {
    if left.infinity { ret right }
    if right.infinity { ret left }
    let z1z1 = p521_square(a, left.z, p)
    let z2z2 = p521_square(a, right.z, p)
    let u1 = p521_mul(a, left.x, z2z2, p)
    let u2 = p521_mul(a, right.x, z1z1, p)
    let s1 = p521_mul(a, left.y, p521_mul(a, right.z, z2z2, p), p)
    let s2 = p521_mul(a, right.y, p521_mul(a, left.z, z1z1, p), p)
    if bignum.int_cmp(u1, u2) == 0i32 {
        if bignum.int_cmp(s1, s2) == 0i32 { ret p521_double(a, left, p) }
        ret p521_infinity(a)
    }
    let h = p521_sub(a, u2, u1, p)
    let i = p521_square(a, p521_small(a, h, 2usize, p), p)
    let j = p521_mul(a, h, i, p)
    let r = p521_small(a, p521_sub(a, s2, s1, p), 2usize, p)
    let v = p521_mul(a, u1, i, p)
    let x3 = p521_sub(a, p521_sub(a, p521_square(a, r, p), j, p), p521_small(a, v, 2usize, p), p)
    let y3 = p521_sub(a, p521_mul(a, r, p521_sub(a, v, x3, p), p), p521_small(a, p521_mul(a, s1, j, p), 2usize, p), p)
    let z_sum = p521_square(a, p521_add(a, left.z, right.z, p), p)
    let z3 = p521_mul(a, p521_sub(a, p521_sub(a, z_sum, z1z1, p), z2z2, p), h, p)
    ret P521Point { x: x3, y: y3, z: z3, infinity: false }
}

fn p521_scalar_bit(scalar: []const u8, bit: usize) -> bool {
    let byte_index = scalar.len - 1usize - bit / 8usize
    ret ((scalar[byte_index] >> u32(bit % 8usize)) & 1u8) == 1u8
}

fn p521_scalar_mul(a: *mem.Arena, scalar: []const u8, point: P521Point, p: bignum.Int) -> P521Point {
    var result = p521_infinity(a)
    var base = point
    var bit = scalar.len * 8usize
    while bit > 0usize {
        bit -= 1usize
        result = p521_double(a, result, p)
        if p521_scalar_bit(scalar, bit) { result = p521_point_add(a, result, base, p) }
    }
    ret result
}

fn p521_affine(a: *mem.Arena, point: P521Point, p: bignum.Int) -> (bignum.Int, bignum.Int, bool) {
    if point.infinity { ret (p521_zero_int(a), p521_zero_int(a), false) }
    let (two, _) = bignum.int_from_i64(a, 2i64)
    let (p_minus_two, _) = bignum.int_sub(a, p, two)
    let (z_inv, _) = bignum.int_mod_pow(a, point.z, p_minus_two, p)
    let z_inv2 = p521_mul(a, z_inv, z_inv, p)
    let x = p521_mul(a, point.x, z_inv2, p)
    let y = p521_mul(a, point.y, p521_mul(a, z_inv2, z_inv, p), p)
    ret (x, y, true)
}

fn p521_point_at(a: *mem.Arena, x: bignum.Int, y: bignum.Int, p: bignum.Int) -> P521Point {
    let (one, _) = bignum.int_from_i64(a, 1i64)
    ret P521Point { x: x, y: y, z: one, infinity: false }
}

// The uncompressed public point on the curve, refusing a point that is not on it.
fn p521_public_point(a: *mem.Arena, public: P521PublicKey, p: bignum.Int) -> (P521Point, bool) {
    let (x, x_error) = bignum.int_from_bytes_be(a, public.bytes[1usize..67usize])
    let (y, y_error) = bignum.int_from_bytes_be(a, public.bytes[67usize..133usize])
    if public.bytes[0] != 4u8 || x_error != ok || y_error != ok { ret (p521_infinity(a), false) }
    if bignum.int_cmp(x, p) >= 0i32 || bignum.int_cmp(y, p) >= 0i32 { ret (p521_infinity(a), false) }
    let (b_value, _) = bignum.int_parse(a, p521_b_hex(), 16u8)
    let lhs = p521_square(a, y, p)
    let x3 = p521_mul(a, p521_mul(a, x, x, p), x, p)
    let three_x = p521_small(a, x, 3usize, p)
    let rhs = p521_add(a, p521_sub(a, x3, three_x, p), b_value, p)
    if bignum.int_cmp(lhs, rhs) != 0i32 { ret (p521_infinity(a), false) }
    ret (p521_point_at(a, x, y, p), true)
}

fn p521_der_put(out: []u8, at: usize, value: bignum.Int) -> usize {
    var bytes: [66]u8 = zero
    let written = bignum.int_to_bytes_be(value, bytes[0..66])
    if written != ok { ret 0usize }
    var start = 0usize
    while start < 65usize && bytes[start] == 0u8 { start += 1usize }
    let length = 66usize - start
    var pad = 0usize
    if (bytes[start] & 128u8) != 0u8 { pad = 1usize }
    out[at] = 2u8
    out[at + 1usize] = u8(length + pad)
    if pad == 1usize { out[at + 2usize] = 0u8 }
    var i = 0usize
    while i < length {
        out[at + 2usize + pad + i] = bytes[start + i]
        i += 1usize
    }
    ret 2usize + pad + length
}

fn p521_der_integer(a: *mem.Arena, encoded: []const u8, at: *usize) -> (bignum.Int, bool) {
    let zero_value = p521_zero_int(a)
    if *at + 2usize > encoded.len || encoded[*at] != 2u8 { ret (zero_value, false) }
    let length = usize(encoded[*at + 1usize])
    *at = *at + 2usize
    if length == 0usize || *at + length > encoded.len { ret (zero_value, false) }
    let (value, value_error) = bignum.int_from_bytes_be(a, encoded[*at..*at + length])
    *at = *at + length
    if value_error != ok { ret (zero_value, false) }
    ret (value, true)
}

fn p521_public_from_secret(a: *mem.Arena, secret: P521SecretKey) -> (P521PublicKey, err) {
    var public: P521PublicKey = zero
    let p = p521_p(a)
    let order = p521_n(a)
    let (d, d_error) = bignum.int_from_bytes_be(a, secret.bytes[0..66])
    if d_error != ok || bignum.int_cmp(d, order) >= 0i32 || bignum.int_cmp(d, p521_zero_int(a)) == 0i32 { ret (public, InvalidKey) }
    let point = p521_scalar_mul(a, secret.bytes[0..66], p521_one_point(a, p), p)
    let (x, y, on_curve) = p521_affine(a, point, p)
    if !on_curve { ret (public, InvalidKey) }
    public.bytes[0] = 4u8
    if bignum.int_to_bytes_be(x, public.bytes[1usize..67usize]) != ok { ret (public, InvalidKey) }
    if bignum.int_to_bytes_be(y, public.bytes[67usize..133usize]) != ok { ret (public, InvalidKey) }
    ret (public, ok)
}

fn p521_sign(a: *mem.Arena, secret: P521SecretKey, message: []const u8, out: []u8) -> (usize, err) {
    if out.len < 140usize { ret (0usize, TooSmall) }
    let p = p521_p(a)
    let order = p521_n(a)
    let (d, d_error) = bignum.int_from_bytes_be(a, secret.bytes[0..66])
    if d_error != ok || bignum.int_cmp(d, order) >= 0i32 || bignum.int_cmp(d, p521_zero_int(a)) == 0i32 { ret (0usize, InvalidKey) }
    let digest = hash.sha512(message)
    let (z, z_error) = bignum.int_from_bytes_be(a, digest[0..])
    if z_error != ok { ret (0usize, Invalid) }
    // RFC 6979 3.2 with HMAC-SHA-512: V and K start at 0x01 and 0x00.
    var v: [64]u8 = zero
    var k_key: [64]u8 = zero
    var i = 0usize
    while i < 64usize {
        v[i] = 1u8
        i += 1usize
    }
    var x_octets: [66]u8 = zero
    var z_octets: [66]u8 = zero
    if bignum.int_to_bytes_be(d, x_octets[0..66]) != ok { ret (0usize, Invalid) }
    if bignum.int_to_bytes_be(z, z_octets[0..66]) != ok { ret (0usize, Invalid) }
    var seed: [197]u8 = zero
    i = 0usize
    while i < 64usize {
        seed[i] = v[i]
        i += 1usize
    }
    seed[64] = 0u8
    mem.copy[u8](seed[65usize..131usize], x_octets[0..66])
    mem.copy[u8](seed[131usize..197usize], z_octets[0..66])
    k_key = mac.hmac_sha512(k_key[0..], seed[0..197])
    v = mac.hmac_sha512(k_key[0..], v[0..])
    i = 0usize
    while i < 64usize {
        seed[i] = v[i]
        i += 1usize
    }
    seed[64] = 1u8
    k_key = mac.hmac_sha512(k_key[0..], seed[0..197])
    v = mac.hmac_sha512(k_key[0..], v[0..])
    var attempts = 0usize
    while attempts < 64usize {
        attempts += 1usize
        v = mac.hmac_sha512(k_key[0..], v[0..])
        let (nonce, nonce_error) = bignum.int_from_bytes_be(a, v[0..])
        if nonce_error == ok && bignum.int_cmp(nonce, p521_zero_int(a)) != 0i32 && bignum.int_cmp(nonce, order) < 0i32 {
            let point = p521_scalar_mul(a, v[0..], p521_one_point(a, p), p)
            let (x, _, on_curve) = p521_affine(a, point, p)
            if on_curve {
                let (_, r, r_error) = bignum.int_divmod(a, x, order)
                if r_error == ok && bignum.int_cmp(r, p521_zero_int(a)) != 0i32 {
                    let (two, _) = bignum.int_from_i64(a, 2i64)
                    let (order_minus_two, _) = bignum.int_sub(a, order, two)
                    let (k_inverse, _) = bignum.int_mod_pow(a, nonce, order_minus_two, order)
                    let rd = p521_mul(a, r, d, order)
                    let sum = p521_add(a, z, rd, order)
                    let (_, s, s_error) = bignum.int_divmod(a, p521_mul(a, k_inverse, sum, order), order)
                    if s_error == ok && bignum.int_cmp(s, p521_zero_int(a)) != 0i32 {
                        let r_len = p521_der_put(out, 3usize, r)
                        let s_len = p521_der_put(out, 3usize + r_len, s)
                        let total = r_len + s_len
                        if total < 128usize {
                            var j = 0usize
                            while j < total {
                                out[2usize + j] = out[3usize + j]
                                j += 1usize
                            }
                            out[0] = 48u8
                            out[1] = u8(total)
                            ret (2usize + total, ok)
                        }
                        out[0] = 48u8
                        out[1] = 129u8
                        out[2] = u8(total)
                        ret (3usize + total, ok)
                    }
                }
            }
        }
        var step: [65]u8 = zero
        i = 0usize
        while i < 64usize {
            step[i] = v[i]
            i += 1usize
        }
        k_key = mac.hmac_sha512(k_key[0..], step[0..65])
        v = mac.hmac_sha512(k_key[0..], v[0..])
    }
    ret (0usize, InvalidKey)
}

fn p521_verify_digest(a: *mem.Arena, public: P521PublicKey, digest: []const u8, signature_der: []const u8) -> bool {
    let p = p521_p(a)
    let order = p521_n(a)
    let (point, on_curve) = p521_public_point(a, public, p)
    if !on_curve { ret false }
    // The outer SEQUENCE, short or one-byte long form (a P-521 signature is over 127 bytes).
    if signature_der.len < 2usize || signature_der[0] != 48u8 { ret false }
    var at = 1usize
    var value_len = usize(signature_der[1])
    if value_len >= 128usize {
        let count = value_len - 128usize
        if count != 1usize || signature_der.len < 3usize { ret false }
        value_len = usize(signature_der[2])
        at = 3usize
    } else {
        at = 2usize
    }
    if at + value_len != signature_der.len { ret false }
    let (r, r_ok) = p521_der_integer(a, signature_der, &at)
    if !r_ok { ret false }
    let (s, s_ok) = p521_der_integer(a, signature_der, &at)
    if !s_ok || at != signature_der.len { ret false }
    if bignum.int_cmp(r, order) >= 0i32 || bignum.int_cmp(s, order) >= 0i32 { ret false }
    if bignum.int_cmp(r, p521_zero_int(a)) == 0i32 || bignum.int_cmp(s, p521_zero_int(a)) == 0i32 { ret false }
    let (z, z_error) = bignum.int_from_bytes_be(a, digest[0..])
    if z_error != ok { ret false }
    let (two, _) = bignum.int_from_i64(a, 2i64)
    let (order_minus_two, _) = bignum.int_sub(a, order, two)
    let (w, _) = bignum.int_mod_pow(a, s, order_minus_two, order)
    let u1 = p521_mul(a, z, w, order)
    let u2 = p521_mul(a, r, w, order)
    var u1_bytes: [66]u8 = zero
    var u2_bytes: [66]u8 = zero
    if bignum.int_to_bytes_be(u1, u1_bytes[0..66]) != ok || bignum.int_to_bytes_be(u2, u2_bytes[0..66]) != ok { ret false }
    let first = p521_scalar_mul(a, u1_bytes[0..], p521_one_point(a, p), p)
    let second = p521_scalar_mul(a, u2_bytes[0..], point, p)
    let combined = p521_point_add(a, first, second, p)
    let (x, _, valid) = p521_affine(a, combined, p)
    if !valid { ret false }
    let (_, v, v_error) = bignum.int_divmod(a, x, order)
    ret v_error == ok && bignum.int_cmp(v, r) == 0i32
}

fn p521_verify(a: *mem.Arena, public: P521PublicKey, message: []const u8, signature_der: []const u8) -> bool {
    let digest = hash.sha512(message)
    ret p521_verify_digest(a, public, digest[0..], signature_der)
}

// --- RSASSA-PSS and PKCS#1 v1.5 verification with SHA-256 over `e.algo.bignum`.
// Keys are big-endian byte strings; the modulus may be up to 4096 bits. PSS uses
// MGF1-SHA256 and a 32-byte salt, the shape `cryptography`'s default checks.
fn rsa_salt_len() -> usize { ret 32usize }
fn rsa_max_bytes() -> usize { ret 512usize }

// MGF1-SHA256 of `seed`, XORed into all of `mask`.
fn mgf1_xor(seed: []const u8, mask: []u8) {
    mgf1_xor_hash(seed, mask, 256u16)
}

// MGF1 over the SHA-2 hash `hash_id` names; `seed` is at most 64 bytes (a digest).
fn mgf1_xor_hash(seed: []const u8, mask: []u8, hash_id: u16) {
    var counter = 0u32
    var at = 0usize
    var input: [68]u8 = zero
    mem.copy[u8](input[0..], seed)
    while at < mask.len {
        input[seed.len] = u8(counter >> 24u32)
        input[seed.len + 1usize] = u8((counter >> 16u32) & 255u32)
        input[seed.len + 2usize] = u8((counter >> 8u32) & 255u32)
        input[seed.len + 3usize] = u8(counter & 255u32)
        let (block, block_len) = digest_of(input[..seed.len + 4usize], hash_id)
        var i = 0usize
        while i < block_len && at < mask.len {
            mask[at] = mask[at] ^ block[i]
            at += 1usize
            i += 1usize
        }
        counter += 1u32
    }
}

// H = Hash(eight zero bytes || Hash(message) || salt), in `hash_id`'s hash; the digest and its length.
fn pss_hash_of(message: []const u8, salt: []const u8, hash_id: u16) -> ([64]u8, usize) {
    let (m_hash, hash_len) = digest_of(message, hash_id)
    var input: [136]u8 = zero
    mem.copy[u8](input[8usize..], m_hash[..hash_len])
    mem.copy[u8](input[8usize + hash_len..], salt)
    let (digest, digest_len) = digest_of(input[..8usize + hash_len + salt.len], hash_id)
    ret (digest, digest_len)
}

fn pss_hash(message: []const u8, salt: []const u8) -> [32]u8 {
    let (digest, digest_len) = pss_hash_of(message, salt, 256u16)
    var out: [32]u8 = zero
    mem.copy[u8](out[0..], digest[..32usize])
    ret out
}

// The digest length `hash_id` gives PSS: SHA-1 or SHA-2 (160, 224, 256, 384, 512); zero for any other.
fn pss_hash_len(hash_id: u16) -> usize {
    if hash_id == 160u16 { ret 20usize }
    if hash_id == 224u16 { ret 28usize }
    if hash_id == 256u16 { ret 32usize }
    if hash_id == 384u16 { ret 48usize }
    if hash_id == 512u16 { ret 64usize }
    ret 0usize
}

// RSASSA-PSS signing (RFC 8017 8.1) in `hash_id`'s hash with the caller's salt, as long as the
// digest: EMSA-PSS-ENCODE then the private exponentiation. The salt is the caller's so a
// signature is reproducible from it. Variable-time, like the encryption paths; a constant-time
// schedule is L220's item.
fn rsa_pss_sign_hash(a: *mem.Arena, n: []const u8, d: []const u8, message: []const u8, salt: []const u8, hash_id: u16, out: []u8) -> (usize, err) {
    let h_len = pss_hash_len(hash_id)
    if h_len == 0usize { ret (0usize, Invalid) }
    let (modulus, modulus_error) = bignum.int_from_bytes_be(a, n)
    if modulus_error != ok { ret (0usize, Invalid) }
    let mod_bits = bignum.int_bits(modulus)
    if mod_bits < 2usize { ret (0usize, Invalid) }
    let em_bits = mod_bits - 1usize
    let em_len = (em_bits + 7usize) / 8usize
    if em_len > rsa_max_bytes() || salt.len != h_len || em_len < 2usize * h_len + 2usize { ret (0usize, Invalid) }
    if out.len < em_len { ret (0usize, TooSmall) }
    let (digest, _) = pss_hash_of(message, salt, hash_id)
    let db_len = em_len - h_len - 1usize
    var em: [512]u8 = zero
    em[db_len - salt.len - 1usize] = 1u8
    mem.copy[u8](em[db_len - salt.len..db_len], salt)
    mem.copy[u8](em[db_len..db_len + h_len], digest[0..h_len])
    em[em_len - 1usize] = 188u8
    mgf1_xor_hash(em[db_len..db_len + h_len], em[0..db_len], hash_id)
    let top_mask = 255u8 >> u8(8usize * em_len - em_bits)
    em[0] = em[0] & top_mask
    if !rsa_private_op(a, n, d, em[0..em_len], out[0..em_len]) { ret (0usize, Invalid) }
    ret (em_len, ok)
}

fn rsa_pss_sign(a: *mem.Arena, n: []const u8, d: []const u8, message: []const u8, salt: []const u8, out: []u8) -> (usize, err) {
    let (written, sign_error) = rsa_pss_sign_hash(a, n, d, message, salt, 256u16, out)
    ret (written, sign_error)
}

fn rsa_pss(a: *mem.Arena, n: []const u8, d: []const u8, message: []const u8, salt: []const u8, out: []u8) -> (usize, err) {
    let (written, sign_error) = rsa_pss_sign(a, n, d, message, salt, out)
    ret (written, sign_error)
}

// signature^e mod n as exactly `out.len` bytes; false when the signature is not a
// valid representative or the result does not fit.
fn rsa_public_op(a: *mem.Arena, n: []const u8, e: []const u8, signature: []const u8, out: []u8) -> bool {
    let (modulus, n_error) = bignum.int_from_bytes_be(a, n)
    if n_error != ok { ret false }
    let (exponent, e_error) = bignum.int_from_bytes_be(a, e)
    if e_error != ok { ret false }
    let (s, s_error) = bignum.int_from_bytes_be(a, signature)
    if s_error != ok || bignum.int_cmp(s, modulus) >= 0i32 { ret false }
    let (m, m_error) = bignum.int_mod_pow(a, s, exponent, modulus)
    if m_error != ok { ret false }
    ret bignum.int_to_bytes_be(m, out) == ok
}

fn rsa_pss_verify(a: *mem.Arena, n: []const u8, e: []const u8, message: []const u8, signature: []const u8) -> bool {
    ret rsa_pss_verify_hash(a, n, e, message, signature, 256u16)
}

// RSASSA-PSS with the SHA-1 or SHA-2 hash `hash_id` names for the message, the mask and a salt as long as the
// digest -- what TLS 1.3's rsa_pss_rsae_sha256, _sha384 and _sha512 sign (RFC 8446 4.2.3).
fn rsa_pss_verify_hash(a: *mem.Arena, n: []const u8, e: []const u8, message: []const u8, signature: []const u8, hash_id: u16) -> bool {
    let hash_len = pss_hash_len(hash_id)
    if hash_len == 0usize { ret false }
    let (modulus, n_error) = bignum.int_from_bytes_be(a, n)
    if n_error != ok { ret false }
    let mod_bits = bignum.int_bits(modulus)
    let em_bits = mod_bits - 1usize
    let em_len = (em_bits + 7usize) / 8usize
    let k = (mod_bits + 7usize) / 8usize
    let salt_len = hash_len
    if em_len < hash_len + salt_len + 2usize || k > rsa_max_bytes() || signature.len != k { ret false }
    var em: [512]u8 = zero
    if !rsa_public_op(a, n, e, signature, em[..em_len]) { ret false }
    if em[em_len - 1usize] != 188u8 { ret false }
    let db_len = em_len - hash_len - 1usize
    let top_mask = 255u8 >> u8(8usize * em_len - em_bits)
    if (em[0] & ~top_mask) != 0u8 { ret false }
    mgf1_xor_hash(em[db_len..db_len + hash_len], em[..db_len], hash_id)
    em[0] = em[0] & top_mask
    var i = 0usize
    while i < db_len - salt_len - 1usize {
        if em[i] != 0u8 { ret false }
        i += 1usize
    }
    if em[db_len - salt_len - 1usize] != 1u8 { ret false }
    let (expected, expected_len) = pss_hash_of(message, em[db_len - salt_len..db_len], hash_id)
    ret hash.equal_constant_time(expected[..expected_len], em[db_len..db_len + hash_len])
}

// RSASSA-PKCS1-v1_5 with SHA-256: the encoded message is rebuilt and compared whole.
fn rsa_pkcs1v15_verify(a: *mem.Arena, n: []const u8, e: []const u8, message: []const u8, signature: []const u8) -> bool {
    ret rsa_pkcs1v15_verify_hash(a, n, e, message, signature, 256u16)
}

// The DigestInfo bytes before the digest (RFC 8017 9.2 note 1) for MD5 (128), SHA-1 (160) and
// SHA-2 (224, 256, 384, 512, 5224, 5226); empty for any other id.
fn digest_info(hash_id: u16) -> str {
    if hash_id == 128u16 { ret "\x30\x20\x30\x0c\x06\x08\x2a\x86\x48\x86\xf7\x0d\x02\x05\x05\x00\x04\x10" }
    if hash_id == 160u16 { ret "\x30\x21\x30\x09\x06\x05\x2b\x0e\x03\x02\x1a\x05\x00\x04\x14" }
    if hash_id == 224u16 { ret "\x30\x2d\x30\x0d\x06\x09\x60\x86\x48\x01\x65\x03\x04\x02\x04\x05\x00\x04\x1c" }
    if hash_id == 256u16 { ret "\x30\x31\x30\x0d\x06\x09\x60\x86\x48\x01\x65\x03\x04\x02\x01\x05\x00\x04\x20" }
    if hash_id == 384u16 { ret "\x30\x41\x30\x0d\x06\x09\x60\x86\x48\x01\x65\x03\x04\x02\x02\x05\x00\x04\x30" }
    if hash_id == 512u16 { ret "\x30\x51\x30\x0d\x06\x09\x60\x86\x48\x01\x65\x03\x04\x02\x03\x05\x00\x04\x40" }
    if hash_id == 5224u16 { ret "\x30\x2d\x30\x0d\x06\x09\x60\x86\x48\x01\x65\x03\x04\x02\x05\x05\x00\x04\x1c" }
    if hash_id == 5226u16 { ret "\x30\x31\x30\x0d\x06\x09\x60\x86\x48\x01\x65\x03\x04\x02\x06\x05\x00\x04\x20" }
    ret ""
}

// EMSA-PKCS1-v1_5 (RFC 8017 9.2) filling all of the zeroed `em`; false for an unknown hash or
// a modulus too short for it. MD5 is taken here only, so it reaches no other scheme.
fn pkcs1v15_encode(message: []const u8, hash_id: u16, em: []u8) -> bool {
    let prefix = digest_info(hash_id)
    var (digest, digest_len) = digest_of(message, hash_id)
    if hash_id == 128u16 {
        let md5 = hash.legacy_md5(message)
        mem.copy[u8](digest[0..], md5[0..])
        digest_len = 16usize
    }
    let info_len = prefix.len + digest_len
    if prefix.len == 0usize || em.len < info_len + 11usize { ret false }
    em[1] = 1u8
    var i = 2usize
    while i < em.len - info_len - 1usize {
        em[i] = 255u8
        i += 1usize
    }
    mem.copy[u8](em[em.len - info_len..em.len - digest_len], prefix)
    mem.copy[u8](em[em.len - digest_len..], digest[..digest_len])
    ret true
}

// The same for the hash `hash_id` names, any that `digest_info` covers.
fn rsa_pkcs1v15_verify_hash(a: *mem.Arena, n: []const u8, e: []const u8, message: []const u8, signature: []const u8, hash_id: u16) -> bool {
    ret rsa_pkcs1v15_verify_hash_e(a, n, e, message, signature, hash_id) == ok
}

// The same check as an error: a signature that does not verify is `InvalidSignature`, and a check that could not be
// computed (no memory for the big-number scratch, an unknown hash) keeps its own error, so a caller reporting "the
// certificate is untrusted" never reports a memory shortage that way (D5941's arena trap).
fn rsa_pkcs1v15_verify_hash_e(a: *mem.Arena, n: []const u8, e: []const u8, message: []const u8, signature: []const u8, hash_id: u16) -> err {
    let (modulus, n_error) = bignum.int_from_bytes_be(a, n)
    if n_error != ok { ret n_error }
    let k = (bignum.int_bits(modulus) + 7usize) / 8usize
    if k > rsa_max_bytes() || signature.len != k { ret InvalidSignature }
    var expected: [512]u8 = zero
    if !pkcs1v15_encode(message, hash_id, expected[..k]) { ret InvalidSignature }
    var em: [512]u8 = zero
    if !rsa_public_op(a, n, e, signature, em[..k]) { ret InvalidSignature }
    if !hash.equal_constant_time(expected[..k], em[..k]) { ret InvalidSignature }
    ret ok
}

// MGF1 with the hash `hash_id` names and a seed of any length (OAEP masks reach 491 bytes);
// PSS's digest-sized seed keeps using `mgf1_xor_hash`.
fn mgf1_xor_long(seed: []const u8, mask: []u8, hash_id: u16) {
    var input: [512]u8 = zero
    if seed.len > 508usize { ret }
    mem.copy[u8](input[0..], seed)
    var counter = 0u32
    var at = 0usize
    while at < mask.len {
        input[seed.len] = u8(counter >> 24u32)
        input[seed.len + 1usize] = u8((counter >> 16u32) & 255u32)
        input[seed.len + 2usize] = u8((counter >> 8u32) & 255u32)
        input[seed.len + 3usize] = u8(counter & 255u32)
        let (block, block_len) = digest_of(input[..seed.len + 4usize], hash_id)
        if block_len == 0usize { ret }
        var i = 0usize
        while i < block_len && at < mask.len {
            mask[at] = mask[at] ^ block[i]
            at += 1usize
            i += 1usize
        }
        counter += 1u32
    }
}

// RSASSA-PKCS1-v1_5 signing (RFC 8017 8.2) for any hash `digest_info` covers: the verifier's
// block, signed with the private exponent. SHA-256 is the default. Variable-time, like the
// encryption paths; L220 owns constant time.
fn rsa_pkcs1v15_sign_hash(a: *mem.Arena, n: []const u8, d: []const u8, message: []const u8, hash_id: u16, out: []u8) -> (usize, err) {
    let (modulus, modulus_error) = bignum.int_from_bytes_be(a, n)
    if modulus_error != ok { ret (0usize, Invalid) }
    let k = (bignum.int_bits(modulus) + 7usize) / 8usize
    if k > rsa_max_bytes() || out.len < k { ret (0usize, Invalid) }
    var em: [512]u8 = zero
    if !pkcs1v15_encode(message, hash_id, em[..k]) { ret (0usize, Invalid) }
    if !rsa_private_op(a, n, d, em[0..k], out[0..k]) { ret (0usize, Invalid) }
    ret (k, ok)
}

fn rsa_pkcs1v15_sign(a: *mem.Arena, n: []const u8, d: []const u8, message: []const u8, out: []u8) -> (usize, err) {
    let (written, sign_error) = rsa_pkcs1v15_sign_hash(a, n, d, message, 256u16, out[0..])
    ret (written, sign_error)
}

// --- RSAES-OAEP and RSAES-PKCS1-v1_5 (RFC 8017 7.1 and 7.2), and seeded RSA key generation.
// Keys are big-endian byte strings with no leading zero byte; the modulus may be up to 4096
// bits. OAEP takes the hash for the label and for MGF1 (SHA-1, SHA-256, SHA-384 or SHA-512)
// and a caller seed as long as that hash. A ciphertext that does not decode answers `Invalid`.
//
// ponytail: the private exponentiation is `bignum.int_mod_pow` -- variable-time, like the
// ML-DSA signer; a constant-time schedule is L220's item.
fn rsa_private_op(a: *mem.Arena, n: []const u8, d: []const u8, ciphertext: []const u8, out: []u8) -> bool {
    let (modulus, n_error) = bignum.int_from_bytes_be(a, n)
    if n_error != ok { ret false }
    let (exponent, d_error) = bignum.int_from_bytes_be(a, d)
    if d_error != ok { ret false }
    let (c, c_error) = bignum.int_from_bytes_be(a, ciphertext)
    if c_error != ok || bignum.int_cmp(c, modulus) >= 0i32 { ret false }
    let (m, m_error) = bignum.int_mod_pow(a, c, exponent, modulus)
    if m_error != ok { ret false }
    ret bignum.int_to_bytes_be(m, out) == ok
}

// The OAEP hash pair: the label hash and the MGF1 hash (RFC 8017 lets them differ, as
// RSA-OAEP with SHA-256 and MGF1-SHA-1 does).
type RsaOaep = struct { hash_id: u16, mgf_hash_id: u16 }

fn rsa_oaep_sha256() -> RsaOaep { ret RsaOaep { hash_id: 256u16, mgf_hash_id: 256u16 } }

fn rsa_oaep_encrypt(a: *mem.Arena, n: []const u8, e: []const u8, label: []const u8, message: []const u8, seed: []const u8, oaep: RsaOaep, out: []u8) -> (usize, err) {
    let k = n.len
    let (l_hash, h_len) = digest_of(label, oaep.hash_id)
    if h_len == 0usize || k > rsa_max_bytes() || k < 2usize * h_len + 2usize || out.len < k || seed.len != h_len { ret (0usize, Invalid) }
    if message.len > k - 2usize * h_len - 2usize { ret (0usize, Invalid) }
    let db_len = k - h_len - 1usize
    var db: [512]u8 = zero
    mem.copy[u8](db[0..h_len], l_hash[0..h_len])
    db[db_len - message.len - 1usize] = 1u8
    mem.copy[u8](db[db_len - message.len..db_len], message)
    var mask: [512]u8 = zero
    mgf1_xor_long(seed, mask[0..db_len], oaep.mgf_hash_id)
    var i = 0usize
    while i < db_len {
        db[i] = db[i] ^ mask[i]
        i += 1usize
    }
    var seed_mask: [64]u8 = zero
    mgf1_xor_long(db[0..db_len], seed_mask[0..h_len], oaep.mgf_hash_id)
    var em: [512]u8 = zero
    em[0] = 0u8
    i = 0usize
    while i < h_len {
        em[1usize + i] = seed[i] ^ seed_mask[i]
        i += 1usize
    }
    mem.copy[u8](em[1usize + h_len..k], db[0..db_len])
    if !rsa_public_op(a, n, e, em[0..k], out[0..k]) { ret (0usize, Invalid) }
    ret (k, ok)
}

fn rsa_oaep_decrypt(a: *mem.Arena, n: []const u8, d: []const u8, label: []const u8, ciphertext: []const u8, oaep: RsaOaep, out: []u8) -> (usize, err) {
    let k = n.len
    let (l_hash, h_len) = digest_of(label, oaep.hash_id)
    if h_len == 0usize || k > rsa_max_bytes() || k < 2usize * h_len + 2usize || ciphertext.len != k { ret (0usize, Invalid) }
    var em: [512]u8 = zero
    if !rsa_private_op(a, n, d, ciphertext, em[0..k]) { ret (0usize, Invalid) }
    if em[0] != 0u8 { ret (0usize, Invalid) }
    let db_len = k - h_len - 1usize
    var seed: [64]u8 = zero
    var seed_mask: [64]u8 = zero
    mgf1_xor_long(em[1usize + h_len..k], seed_mask[0..h_len], oaep.mgf_hash_id)
    var i = 0usize
    while i < h_len {
        seed[i] = em[1usize + i] ^ seed_mask[i]
        i += 1usize
    }
    var db: [512]u8 = zero
    mem.copy[u8](db[0..db_len], em[1usize + h_len..k])
    var mask: [512]u8 = zero
    mgf1_xor_long(seed[0..h_len], mask[0..db_len], oaep.mgf_hash_id)
    i = 0usize
    while i < db_len {
        db[i] = db[i] ^ mask[i]
        i += 1usize
    }
    if !hash.equal_constant_time(l_hash[0..h_len], db[0..h_len]) { ret (0usize, Invalid) }
    var at = h_len
    while at < db_len && db[at] == 0u8 { at += 1usize }
    if at == db_len || db[at] != 1u8 { ret (0usize, Invalid) }
    at += 1usize
    let message_len = db_len - at
    if message_len > out.len { ret (0usize, TooSmall) }
    mem.copy[u8](out[0..message_len], db[at..db_len])
    ret (message_len, ok)
}

// The padding string is the first nonzero bytes of SHAKE256(seed), so encryption is
// reproducible from the caller's seed and a fresh seed gives a fresh ciphertext.
fn rsa_pkcs1v15_encrypt(a: *mem.Arena, n: []const u8, e: []const u8, message: []const u8, seed: [32]u8, out: []u8) -> (usize, err) {
    let k = n.len
    if k > rsa_max_bytes() || message.len + 11usize > k || out.len < k { ret (0usize, Invalid) }
    let ps_len = k - message.len - 3usize
    var em: [512]u8 = zero
    em[0] = 0u8
    em[1] = 2u8
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, seed[0..])
    var at = 2usize
    var byte: [1]u8 = zero
    while at < 2usize + ps_len {
        hash.shake_squeeze(&xof, byte[0..])
        if byte[0] != 0u8 {
            em[at] = byte[0]
            at += 1usize
        }
    }
    em[k - message.len - 1usize] = 0u8
    mem.copy[u8](em[k - message.len..k], message)
    if !rsa_public_op(a, n, e, em[0..k], out[0..k]) { ret (0usize, Invalid) }
    ret (k, ok)
}

fn rsa_pkcs1v15_decrypt(a: *mem.Arena, n: []const u8, d: []const u8, ciphertext: []const u8, out: []u8) -> (usize, err) {
    let k = n.len
    if k > rsa_max_bytes() || ciphertext.len != k { ret (0usize, Invalid) }
    var em: [512]u8 = zero
    if !rsa_private_op(a, n, d, ciphertext, em[0..k]) { ret (0usize, Invalid) }
    if em[0] != 0u8 || em[1] != 2u8 { ret (0usize, Invalid) }
    var at = 2usize
    while at < k && em[at] != 0u8 { at += 1usize }
    if at == k || at < 10usize { ret (0usize, Invalid) }
    at += 1usize
    let message_len = k - at
    if message_len > out.len { ret (0usize, TooSmall) }
    mem.copy[u8](out[0..message_len], em[at..k])
    ret (message_len, ok)
}

type RsaKey = struct { n: []u8, e: [3]u8, d: []u8, p: []u8, q: []u8 }

// A candidate of `out.len` bytes with the top two bits and the low bit set, from
// SHAKE256(seed || tag || attempt).
fn rsa_candidate(seed: [32]u8, tag: u8, attempt: usize, out: []u8) {
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, seed[0..])
    var t: [1]u8 = zero
    t[0] = tag
    hash.shake_absorb(&xof, t[0..])
    var counter: [4]u8 = zero
    counter[0] = u8(attempt & 255usize)
    counter[1] = u8((attempt >> 8u32) & 255usize)
    counter[2] = u8((attempt >> 16u32) & 255usize)
    counter[3] = u8((attempt >> 24u32) & 255usize)
    hash.shake_absorb(&xof, counter[0..])
    hash.shake_squeeze(&xof, out)
    out[0] = out[0] | 192u8
    out[out.len - 1usize] = out[out.len - 1usize] | 1u8
}

fn rsa_mod_small(limbs: []const u32, m: u32) -> u32 {
    var rem = 0u64
    var i = limbs.len
    while i > 0usize {
        i -= 1usize
        rem = ((rem << 32u32) | u64(limbs[i])) % u64(m)
    }
    ret u32(rem)
}

// Trial division by the odd numbers below 1000: nearly every composite candidate dies here.
fn rsa_small_factor(limbs: []const u32) -> bool {
    var divisor = 3u32
    while divisor < 1000u32 {
        if rsa_mod_small(limbs, divisor) == 0u32 { ret true }
        divisor += 2u32
    }
    ret false
}

fn rsa_mr_round(a: *mem.Arena, n: bignum.Int, n_minus_one: bignum.Int, d: bignum.Int, s: usize, base: u32) -> bool {
    let (b, b_error) = bignum.int_from_i64(a, i64(base))
    if b_error != ok { ret false }
    let (x0, x_error) = bignum.int_mod_pow(a, b, d, n)
    if x_error != ok { ret false }
    var x = x0
    let (one, one_error) = bignum.int_from_i64(a, 1i64)
    if one_error != ok { ret false }
    if bignum.int_cmp(x, one) == 0i32 || bignum.int_cmp(x, n_minus_one) == 0i32 { ret true }
    let (two, two_error) = bignum.int_from_i64(a, 2i64)
    if two_error != ok { ret false }
    var round = 1usize
    while round < s {
        let (square, square_error) = bignum.int_mod_pow(a, x, two, n)
        if square_error != ok { ret false }
        if bignum.int_cmp(square, n_minus_one) == 0i32 { ret true }
        x = square
        round += 1usize
    }
    ret false
}

// Miller-Rabin with the first sixteen primes and eight odd bases drawn from the seed.
fn rsa_probable_prime(a: *mem.Arena, candidate: bignum.Int, seed: [32]u8) -> bool {
    let (one, one_error) = bignum.int_from_i64(a, 1i64)
    if one_error != ok { ret false }
    let (two, two_error) = bignum.int_from_i64(a, 2i64)
    if two_error != ok { ret false }
    let (n_minus_one, sub_error) = bignum.int_sub(a, candidate, one)
    if sub_error != ok { ret false }
    var d = n_minus_one
    var s = 0usize
    while bignum.bit_of(d.limbs, 0usize) == false {
        let (quotient, _, div_error) = bignum.int_divmod(a, d, two)
        if div_error != ok { ret false }
        d = quotient
        s += 1usize
    }
    let bases: [16]u32 = [16]u32{ 2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53 }
    var i = 0usize
    while i < 16usize {
        if !rsa_mr_round(a, candidate, n_minus_one, d, s, bases[i]) { ret false }
        i += 1usize
    }
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, seed[0..])
    var extra: [4]u8 = zero
    i = 0usize
    while i < 8usize {
        hash.shake_squeeze(&xof, extra[0..])
        let base = (u32(extra[0]) | (u32(extra[1]) << 8u32) | (u32(extra[2]) << 16u32) | (u32(extra[3]) << 24u32)) | 1u32
        if !rsa_mr_round(a, candidate, n_minus_one, d, s, base) { ret false }
        i += 1usize
    }
    ret true
}

// The first `bits`-bit prime candidate from the seed's stream, with gcd(e, p - 1) = 1 for
// e = 65537; answers `Invalid` when 8192 candidates all fail (probability ~2^-8192).
fn rsa_prime(a: *mem.Arena, seed: [32]u8, tag: u8, bits: usize, out: []u8) -> err {
    let bytes = (bits + 7usize) / 8usize
    if bytes > out.len || bytes < 16usize { ret TooSmall }
    var buf: [256]u8 = zero
    var attempt = 0usize
    while attempt < 8192usize {
        let mark = mem.mark(a)
        rsa_candidate(seed, tag, attempt, buf[0..bytes])
        attempt += 1usize
        let (candidate, candidate_error) = bignum.int_from_bytes_be(a, buf[0..bytes])
        if candidate_error == ok && !rsa_small_factor(candidate.limbs) {
            let (one, one_error) = bignum.int_from_i64(a, 1i64)
            if one_error == ok {
                let (p_minus_one, sub_error) = bignum.int_sub(a, candidate, one)
                if sub_error == ok && rsa_mod_small(p_minus_one.limbs, 65537u32) != 0u32 {
                    if rsa_probable_prime(a, candidate, seed) {
                        mem.copy[u8](out[0..bytes], buf[0..bytes])
                        mem.reset(a, mark)
                        ret ok
                    }
                }
            }
        }
        mem.reset(a, mark)
    }
    ret Invalid
}

// |p - q| > 2^(half - 100), the FIPS 186-5 distance rule that keeps Fermat factoring away.
fn rsa_gap_ok(a: *mem.Arena, p: bignum.Int, q: bignum.Int, half: usize) -> bool {
    var gap: bignum.Int = zero
    if bignum.int_cmp(p, q) > 0i32 {
        let (value, failure) = bignum.int_sub(a, p, q)
        if failure != ok { ret false }
        gap = value
    } else {
        let (value, failure) = bignum.int_sub(a, q, p)
        if failure != ok { ret false }
        gap = value
    }
    ret bignum.int_bits(gap) > half - 100usize
}

// An RSA key of `bits` bits with e = 65537, deterministic in `seed`. p and q are probable
// primes at least 2^(bits/2 - 100) apart; d = e^-1 mod lcm(p - 1, q - 1).
fn rsa_keygen(a: *mem.Arena, bits: usize, seed: [32]u8) -> (RsaKey, err) {
    var key: RsaKey = zero
    if bits < 1024usize || bits > 4096usize || bits % 16usize != 0usize { ret (key, Invalid) }
    let k = bits / 8usize
    let half = bits / 2usize
    let (n_out, n_error) = mem.alloc[u8](a, k)
    if n_error != ok { ret (key, n_error) }
    let (d_out, d_error) = mem.alloc[u8](a, k)
    if d_error != ok { ret (key, d_error) }
    let (p_out, p_error) = mem.alloc[u8](a, k / 2usize)
    if p_error != ok { ret (key, p_error) }
    let (q_out, q_error) = mem.alloc[u8](a, k / 2usize)
    if q_error != ok { ret (key, q_error) }
    var p_buf: [256]u8 = zero
    var q_buf: [256]u8 = zero
    let (one, one_error) = bignum.int_from_i64(a, 1i64)
    if one_error != ok { ret (key, one_error) }
    var round = 0usize
    while round < 32usize {
        let p_tag = u8(1usize + round * 2usize)
        let q_tag = u8(2usize + round * 2usize)
        if rsa_prime(a, seed, p_tag, half, p_buf[0..]) != ok { ret (key, Invalid) }
        if rsa_prime(a, seed, q_tag, half, q_buf[0..]) != ok { ret (key, Invalid) }
        if !hash.equal_constant_time(p_buf[0..half / 8usize], q_buf[0..half / 8usize]) {
            let (p_int, pe) = bignum.int_from_bytes_be(a, p_buf[0..half / 8usize])
            let (q_int, qe) = bignum.int_from_bytes_be(a, q_buf[0..half / 8usize])
            if pe == ok && qe == ok {
                let (product, product_error) = bignum.int_mul(a, p_int, q_int)
                if product_error == ok && bignum.int_bits(product) == bits && rsa_gap_ok(a, p_int, q_int, half) {
                    let (p_minus_one, pme) = bignum.int_sub(a, p_int, one)
                    let (q_minus_one, qme) = bignum.int_sub(a, q_int, one)
                    if pme == ok && qme == ok {
                        let (g, ge) = bignum.int_gcd(a, p_minus_one, q_minus_one)
                        let (both, be) = bignum.int_mul(a, p_minus_one, q_minus_one)
                        if ge == ok && be == ok {
                            let (lambda, remainder, le) = bignum.int_divmod(a, both, g)
                            if le == ok && bignum.int_bits(remainder) == 0usize {
                                let lambda_mod = rsa_mod_small(lambda.limbs, 65537u32)
                                var multiplier = 0usize
                                var found = false
                                while multiplier < 65537usize {
                                    if (1u64 + u64(multiplier) * u64(lambda_mod)) % 65537u64 == 0u64 {
                                        found = true
                                        break
                                    }
                                    multiplier += 1usize
                                }
                                if found {
                                    let (m_int, me) = bignum.int_from_i64(a, i64(multiplier))
                                    let (scaled, se) = bignum.int_mul(a, lambda, m_int)
                                    let (numerator, ae) = bignum.int_add(a, scaled, one)
                                    if me == ok && se == ok && ae == ok {
                                        let (e_int, ee) = bignum.int_from_i64(a, 65537i64)
                                        let (d_value, _, de) = bignum.int_divmod(a, numerator, e_int)
                                        if ee == ok && de == ok && bignum.int_bits(d_value) > 0usize {
                                            if bignum.int_to_bytes_be(product, n_out) == ok && bignum.int_to_bytes_be(d_value, d_out) == ok {
                                                mem.copy[u8](p_out[0..half / 8usize], p_buf[0..half / 8usize])
                                                mem.copy[u8](q_out[0..half / 8usize], q_buf[0..half / 8usize])
                                                key.n = n_out
                                                key.e = [3]u8{ 1, 0, 1 }
                                                key.d = d_out
                                                key.p = p_out
                                                key.q = q_out
                                                ret (key, ok)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        round += 1usize
    }
    ret (key, Invalid)
}

// ML-DSA by FIPS 204, for the three parameter sets the standard defines: ML-DSA-44 (set 2,
// k = l = 4, eta = 2, tau = 39, gamma1 = 2^17, gamma2 = (q-1)/88, omega = 80), ML-DSA-65
// (set 3, k = 6, l = 5, eta = 4, tau = 49, gamma1 = 2^19, gamma2 = (q-1)/32, omega = 55) and
// ML-DSA-87 (set 5, k = 8, l = 7, eta = 2, tau = 60, gamma1 = 2^19, gamma2 = (q-1)/32,
// omega = 75); beta = tau * eta and c_tilde is 32, 48 or 64 bytes. The NTT over Z_8380417
// with zeta = 1753 in bit-reversed order, RejNTTPoly from SHAKE128, RejBoundedPoly and
// ExpandMask from SHAKE256, SampleInBall, Power2Round, Decompose with MakeHint/UseHint, the
// bit packers, keygen from a 32-byte seed, the signature with its rejection loop (rnd = 0^32
// is the deterministic variant), and verification. Polynomials are 256 `i64` coefficients in
// [0, q); vectors are laid out in a row.
//
// ponytail: arithmetic is plain `%` by q and the rejection loop is variable-time on secret
// data (the FIPS 204 procedure itself is). Key generation, signing and verification are all
// available; a constant-time schedule is the separate hardening item L220.

// The FIPS 204 parameters of one set; `set` is the security category the standard names the
// parameter set by (2 = ML-DSA-44, 3 = ML-DSA-65, 5 = ML-DSA-87).
type MlDsaParams = struct {
    k: usize, l: usize, eta: usize, tau: usize, omega: usize,
    gamma1: i64, gamma2: i64, beta: i64, high_count: i64,
    gamma1_bits: usize, eta_bits: usize, w1_bits: usize,
    c_tilde_len: usize, z_len: usize, pk_len: usize, sk_len: usize, sig_len: usize,
}

fn ml_dsa_params(set: usize) -> MlDsaParams {
    var p: MlDsaParams = zero
    if set == 2usize {
        p = MlDsaParams { k: 4usize, l: 4usize, eta: 2usize, tau: 39usize, omega: 80usize, gamma1: 131072i64, gamma2: 95232i64, beta: 78i64, high_count: 44i64, gamma1_bits: 18usize, eta_bits: 3usize, w1_bits: 6usize, c_tilde_len: 32usize, z_len: 576usize, pk_len: 1312usize, sk_len: 2560usize, sig_len: 2420usize }
    } else if set == 3usize {
        p = MlDsaParams { k: 6usize, l: 5usize, eta: 4usize, tau: 49usize, omega: 55usize, gamma1: 524288i64, gamma2: 261888i64, beta: 196i64, high_count: 16i64, gamma1_bits: 20usize, eta_bits: 4usize, w1_bits: 4usize, c_tilde_len: 48usize, z_len: 640usize, pk_len: 1952usize, sk_len: 4032usize, sig_len: 3309usize }
    } else if set == 5usize {
        p = MlDsaParams { k: 8usize, l: 7usize, eta: 2usize, tau: 60usize, omega: 75usize, gamma1: 524288i64, gamma2: 261888i64, beta: 120i64, high_count: 16i64, gamma1_bits: 20usize, eta_bits: 3usize, w1_bits: 4usize, c_tilde_len: 64usize, z_len: 640usize, pk_len: 2592usize, sk_len: 4896usize, sig_len: 4627usize }
    }
    ret p
}

fn ml_dsa_set_valid(set: usize) -> bool { ret set == 2usize || set == 3usize || set == 5usize }

// The FIPS 204 maxima: k = 8, l = 7, so A is 8 * 7 polynomials and a vector is 8.
fn dsa_a_max() -> usize { ret 14336usize }
fn dsa_vec_max() -> usize { ret 2048usize }

fn dsa_q() -> i64 { ret 8380417i64 }

fn dsa_bitrev8(i: usize) -> usize {
    var r = 0usize
    var b = 0usize
    while b < 8usize {
        r = (r << 1u32) | ((i >> u32(b)) & 1usize)
        b += 1usize
    }
    ret r
}

// zetas[i] = 1753^BitRev8(i) mod q.
fn dsa_zetas() -> [256]i64 {
    var pow: [256]i64 = zero
    var value = 1i64
    var i = 0usize
    while i < 256usize {
        pow[i] = value
        value = (value * 1753i64) % dsa_q()
        i += 1usize
    }
    var z: [256]i64 = zero
    i = 0usize
    while i < 256usize {
        z[i] = pow[dsa_bitrev8(i)]
        i += 1usize
    }
    ret z
}

fn dsa_ntt(w: []i64) {
    let z = dsa_zetas()
    var m = 0usize
    var len = 128usize
    while len >= 1usize {
        var start = 0usize
        while start < 256usize {
            m += 1usize
            let zeta = z[m]
            var j = start
            while j < start + len {
                let t = (zeta * w[j + len]) % dsa_q()
                w[j + len] = (w[j] + dsa_q() - t) % dsa_q()
                w[j] = (w[j] + t) % dsa_q()
                j += 1usize
            }
            start += 2usize * len
        }
        len = len / 2usize
    }
}

fn dsa_intt(w: []i64) {
    let z = dsa_zetas()
    var m = 256usize
    var len = 1usize
    while len < 256usize {
        var start = 0usize
        while start < 256usize {
            m -= 1usize
            let zeta = dsa_q() - z[m]
            var j = start
            while j < start + len {
                let t = w[j]
                w[j] = (t + w[j + len]) % dsa_q()
                w[j + len] = (zeta * ((t + dsa_q() - w[j + len]) % dsa_q())) % dsa_q()
                j += 1usize
            }
            start += 2usize * len
        }
        len = len * 2usize
    }
    var k = 0usize
    while k < 256usize {
        w[k] = (w[k] * 8347681i64) % dsa_q()
        k += 1usize
    }
}

// h += f o g pointwise in the NTT domain.
fn dsa_mul_acc(h: []i64, f: []const i64, g: []const i64) {
    var i = 0usize
    while i < 256usize {
        h[i] = (h[i] + (f[i] * g[i]) % dsa_q()) % dsa_q()
        i += 1usize
    }
}

fn dsa_add(f: []i64, g: []const i64) {
    var i = 0usize
    while i < 256usize {
        f[i] = (f[i] + g[i]) % dsa_q()
        i += 1usize
    }
}

fn dsa_sub(f: []i64, g: []const i64) {
    var i = 0usize
    while i < 256usize {
        f[i] = (f[i] + dsa_q() - g[i]) % dsa_q()
        i += 1usize
    }
}

// The representative of x in (-q/2, q/2].
fn dsa_center(x: i64) -> i64 {
    if x > (dsa_q() - 1i64) / 2i64 { ret x - dsa_q() }
    ret x
}

fn dsa_abs(x: i64) -> i64 {
    if x < 0i64 { ret 0i64 - x }
    ret x
}

// True when the infinity norm of the polynomial reaches `bound`.
fn dsa_norm_reaches(f: []const i64, bound: i64) -> bool {
    var i = 0usize
    while i < 256usize {
        if dsa_abs(dsa_center(f[i])) >= bound { ret true }
        i += 1usize
    }
    ret false
}

// Bit packers: `count` values of `bits` bits each, little-endian bit order.
fn dsa_pack(values: []const i64, bits: usize, out: []u8) {
    var at = 0usize
    while at < values.len * bits / 8usize {
        out[at] = 0u8
        at += 1usize
    }
    var i = 0usize
    while i < values.len {
        let a = u64(values[i])
        var j = 0usize
        while j < bits {
            let bit = i * bits + j
            out[bit / 8usize] = out[bit / 8usize] | u8((((a >> u32(j)) & 1u64) << u32(bit % 8usize)) & 255u64)
            j += 1usize
        }
        i += 1usize
    }
}

fn dsa_unpack(bytes: []const u8, bits: usize, out: []i64) {
    var i = 0usize
    while i < out.len {
        var a = 0u64
        var j = 0usize
        while j < bits {
            let bit = i * bits + j
            a = a | (((u64(bytes[bit / 8usize]) >> u32(bit % 8usize)) & 1u64) << u32(j))
            j += 1usize
        }
        out[i] = i64(a)
        i += 1usize
    }
}

// BitPack(w, a, b): each coefficient as b - w in `bits` bits; the inverse recovers w mod q.
fn dsa_pack_centered(f: []const i64, b: i64, bits: usize, out: []u8) {
    var v: [256]i64 = zero
    var i = 0usize
    while i < 256usize {
        v[i] = b - dsa_center(f[i])
        i += 1usize
    }
    dsa_pack(v[0..], bits, out)
}

fn dsa_unpack_centered(bytes: []const u8, b: i64, bits: usize, out: []i64) {
    dsa_unpack(bytes, bits, out)
    var i = 0usize
    while i < 256usize {
        out[i] = ((b - out[i]) + dsa_q()) % dsa_q()
        i += 1usize
    }
}

// RejNTTPoly(rho || s || r) from SHAKE128, three bytes per candidate with the top bit cleared.
fn dsa_rej_ntt_poly(rho: []const u8, s: u8, r: u8, out: []i64) {
    var xof = hash.shake128_init()
    hash.shake_absorb(&xof, rho)
    var index: [2]u8 = zero
    index[0] = s
    index[1] = r
    hash.shake_absorb(&xof, index[0..])
    var count = 0usize
    var chunk: [3]u8 = zero
    while count < 256usize {
        hash.shake_squeeze(&xof, chunk[0..])
        let z = i64(chunk[0]) + 256i64 * i64(chunk[1]) + 65536i64 * i64(chunk[2] & 127u8)
        if z < dsa_q() {
            out[count] = z
            count += 1usize
        }
    }
}

// RejBoundedPoly(rho' || r as two bytes) from SHAKE256, eta = 2: 2 - (z mod 5) for z < 15.
// RejBoundedPoly(rho || nonce as two bytes) from SHAKE256: eta = 2 takes 2 - (z mod 5) for
// z < 15, eta = 4 takes 4 - z for z < 9.
fn dsa_rej_bounded_poly(rho: []const u8, nonce: usize, eta: usize, out: []i64) {
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, rho)
    var index: [2]u8 = zero
    index[0] = u8(nonce & 255usize)
    index[1] = u8((nonce >> 8u32) & 255usize)
    hash.shake_absorb(&xof, index[0..])
    var count = 0usize
    var byte: [1]u8 = zero
    while count < 256usize {
        hash.shake_squeeze(&xof, byte[0..])
        let z0 = i64(byte[0] & 15u8)
        let z1 = i64(byte[0] >> 4u32)
        if eta == 4usize {
            if z0 < 9i64 {
                out[count] = (4i64 - z0 + dsa_q()) % dsa_q()
                count += 1usize
            }
            if z1 < 9i64 && count < 256usize {
                out[count] = (4i64 - z1 + dsa_q()) % dsa_q()
                count += 1usize
            }
        } else {
            if z0 < 15i64 {
                out[count] = (2i64 - z0 % 5i64 + dsa_q()) % dsa_q()
                count += 1usize
            }
            if z1 < 15i64 && count < 256usize {
                out[count] = (2i64 - z1 % 5i64 + dsa_q()) % dsa_q()
                count += 1usize
            }
        }
    }
}

// ExpandA: a[(r * l + s) * 256 ..] = RejNTTPoly(rho, s, r).
fn dsa_expand_a(rho: []const u8, p: MlDsaParams, a: []i64) {
    var r = 0usize
    while r < p.k {
        var s = 0usize
        while s < p.l {
            dsa_rej_ntt_poly(rho, u8(s & 255usize), u8(r & 255usize), a[(r * p.l + s) * 256usize..(r * p.l + s + 1usize) * 256usize])
            s += 1usize
        }
        r += 1usize
    }
}

// ExpandMask: y[r] from SHAKE256(rho'' || (kappa + r) as two bytes), gamma1_bits per coefficient.
fn dsa_expand_mask(rho: []const u8, p: MlDsaParams, kappa: usize, y: []i64) {
    var r = 0usize
    while r < p.l {
        var xof = hash.shake256_init()
        hash.shake_absorb(&xof, rho)
        var index: [2]u8 = zero
        index[0] = u8((kappa + r) & 255usize)
        index[1] = u8(((kappa + r) >> 8u32) & 255usize)
        hash.shake_absorb(&xof, index[0..])
        var v: [640]u8 = zero
        hash.shake_squeeze(&xof, v[0..p.z_len])
        dsa_unpack_centered(v[0..p.z_len], p.gamma1, p.gamma1_bits, y[r * 256usize..(r + 1usize) * 256usize])
        r += 1usize
    }
}

// SampleInBall(c_tilde): tau coefficients of +-1 placed by a Fisher-Yates walk.
fn dsa_sample_in_ball(c_tilde: []const u8, tau: usize, c: []i64) {
    var i = 0usize
    while i < 256usize {
        c[i] = 0i64
        i += 1usize
    }
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, c_tilde)
    var signs: [8]u8 = zero
    hash.shake_squeeze(&xof, signs[0..])
    i = 256usize - tau
    var byte: [1]u8 = zero
    while i < 256usize {
        hash.shake_squeeze(&xof, byte[0..])
        var j = usize(byte[0])
        while j > i {
            hash.shake_squeeze(&xof, byte[0..])
            j = usize(byte[0])
        }
        c[i] = c[j]
        let bit = i + tau - 256usize
        if ((signs[bit / 8usize] >> u32(bit % 8usize)) & 1u8) == 1u8 {
            c[j] = dsa_q() - 1i64
        } else {
            c[j] = 1i64
        }
        i += 1usize
    }
}

// Power2Round: r = r1 * 2^13 + r0 with r0 in (-2^12, 2^12]; answers (r1, r0 mod q).
fn dsa_power2round(r: i64) -> (i64, i64) {
    var r0 = r % 8192i64
    if r0 > 4096i64 { r0 -= 8192i64 }
    ret ((r - r0) / 8192i64, (r0 + dsa_q()) % dsa_q())
}

// Decompose: r = r1 * 2 gamma2 + r0 with r0 in (-gamma2, gamma2]; answers (r1, r0 centered).
fn dsa_decompose(r: i64, gamma2: i64) -> (i64, i64) {
    var r0 = r % (2i64 * gamma2)
    if r0 > gamma2 { r0 -= 2i64 * gamma2 }
    if r - r0 == dsa_q() - 1i64 { ret (0i64, r0 - 1i64) }
    ret ((r - r0) / (2i64 * gamma2), r0)
}

fn dsa_high_bits(r: i64, gamma2: i64) -> i64 {
    let (r1, _) = dsa_decompose(r, gamma2)
    ret r1
}

fn dsa_make_hint(z: i64, r: i64, gamma2: i64) -> u8 {
    if dsa_high_bits(r, gamma2) != dsa_high_bits((r + z) % dsa_q(), gamma2) { ret 1u8 }
    ret 0u8
}

fn dsa_use_hint(h: u8, r: i64, p: MlDsaParams) -> i64 {
    let (r1, r0) = dsa_decompose(r, p.gamma2)
    if h == 0u8 { ret r1 }
    if r0 > 0i64 { ret (r1 + 1i64) % p.high_count }
    ret (r1 + p.high_count - 1i64) % p.high_count
}

fn ml_dsa_pk_len_set(set: usize) -> usize { ret ml_dsa_params(set).pk_len }
fn ml_dsa_sk_len_set(set: usize) -> usize { ret ml_dsa_params(set).sk_len }
fn ml_dsa_sig_len_set(set: usize) -> usize { ret ml_dsa_params(set).sig_len }

fn ml_dsa_pk_len() -> usize { ret 1312usize }
fn ml_dsa_sk_len() -> usize { ret 2560usize }
fn ml_dsa_sig_len() -> usize { ret 2420usize }

// ML-DSA.KeyGen_internal(seed) for one parameter set: pk = rho || t1, and
// sk = rho || K || tr || s1 || s2 || t0 in the lengths of that set.
fn ml_dsa_keygen_set(set: usize, seed: [32]u8, pk: []u8, sk: []u8) -> err {
    if !ml_dsa_set_valid(set) { ret Unsupported }
    let p = ml_dsa_params(set)
    let eta_bytes = 32usize * p.eta_bits
    if pk.len < p.pk_len || sk.len < p.sk_len { ret TooSmall }
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, seed[0..])
    var kl: [2]u8 = zero
    kl[0] = u8(p.k & 255usize)
    kl[1] = u8(p.l & 255usize)
    hash.shake_absorb(&xof, kl[0..])
    var seeds: [128]u8 = zero
    hash.shake_squeeze(&xof, seeds[0..])
    var a: [14336]i64 = zero
    dsa_expand_a(seeds[0..32], p, a[0..])
    var s1: [2048]i64 = zero
    var s2: [2048]i64 = zero
    var s1hat: [2048]i64 = zero
    var r = 0usize
    while r < p.l {
        dsa_rej_bounded_poly(seeds[32..96], r, p.eta, s1[r * 256usize..(r + 1usize) * 256usize])
        var i = 0usize
        while i < 256usize {
            s1hat[r * 256usize + i] = s1[r * 256usize + i]
            i += 1usize
        }
        dsa_ntt(s1hat[r * 256usize..(r + 1usize) * 256usize])
        r += 1usize
    }
    r = 0usize
    while r < p.k {
        dsa_rej_bounded_poly(seeds[32..96], p.l + r, p.eta, s2[r * 256usize..(r + 1usize) * 256usize])
        r += 1usize
    }
    var i = 0usize
    while i < 32usize {
        pk[i] = seeds[i]
        sk[i] = seeds[i]
        sk[32usize + i] = seeds[96usize + i]
        i += 1usize
    }
    let s1_base = 128usize
    let s2_base = s1_base + p.l * eta_bytes
    let t0_base = s2_base + p.k * eta_bytes
    var t0: [2048]i64 = zero
    r = 0usize
    while r < p.k {
        var t: [256]i64 = zero
        var s = 0usize
        while s < p.l {
            dsa_mul_acc(t[0..], a[(r * p.l + s) * 256usize..(r * p.l + s + 1usize) * 256usize], s1hat[s * 256usize..(s + 1usize) * 256usize])
            s += 1usize
        }
        dsa_intt(t[0..])
        dsa_add(t[0..], s2[r * 256usize..(r + 1usize) * 256usize])
        var t1: [256]i64 = zero
        i = 0usize
        while i < 256usize {
            let (high, low) = dsa_power2round(t[i])
            t1[i] = high
            t0[r * 256usize + i] = low
            i += 1usize
        }
        dsa_pack(t1[0..], 10usize, pk[32usize + r * 320usize..32usize + (r + 1usize) * 320usize])
        dsa_pack_centered(t0[r * 256usize..(r + 1usize) * 256usize], 4096i64, 13usize, sk[t0_base + r * 416usize..t0_base + (r + 1usize) * 416usize])
        r += 1usize
    }
    r = 0usize
    while r < p.l {
        dsa_pack_centered(s1[r * 256usize..(r + 1usize) * 256usize], i64(p.eta), p.eta_bits, sk[s1_base + r * eta_bytes..s1_base + (r + 1usize) * eta_bytes])
        r += 1usize
    }
    r = 0usize
    while r < p.k {
        dsa_pack_centered(s2[r * 256usize..(r + 1usize) * 256usize], i64(p.eta), p.eta_bits, sk[s2_base + r * eta_bytes..s2_base + (r + 1usize) * eta_bytes])
        r += 1usize
    }
    var tr = hash.shake256_init()
    hash.shake_absorb(&tr, pk[0..p.pk_len])
    hash.shake_squeeze(&tr, sk[64..128])
    ret ok
}

fn ml_dsa_keygen(seed: [32]u8, pk: []u8, sk: []u8) -> err {
    ret ml_dsa_keygen_set(2usize, seed, pk, sk)
}

// mu = H(tr || 0 || |ctx| || ctx || message, 64): the pure-variant message formatting.
fn dsa_mu(tr: []const u8, message: []const u8, ctx: []const u8) -> [64]u8 {
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, tr)
    var head: [2]u8 = zero
    head[1] = u8(ctx.len & 255usize)
    hash.shake_absorb(&xof, head[0..])
    hash.shake_absorb(&xof, ctx)
    hash.shake_absorb(&xof, message)
    var mu: [64]u8 = zero
    hash.shake_squeeze(&xof, mu[0..])
    ret mu
}

// w1Encode: w1_bits per coefficient (6 for gamma2 = (q-1)/88, 4 for (q-1)/32), absorbed
// straight into the challenge hash.
fn dsa_absorb_w1(p: MlDsaParams, xof: *hash.Shake, w1: []const i64) {
    var packed: [1536]u8 = zero
    let bytes = p.k * 256usize * p.w1_bits / 8usize
    dsa_pack(w1[0..p.k * 256usize], p.w1_bits, packed[0..bytes])
    hash.shake_absorb(xof, packed[0..bytes])
}

// ML-DSA.Sign_internal with caller randomness for one parameter set: rnd = 0^32 is the
// deterministic variant, as FIPS 204 section 5.2 describes. ctx may be empty and at most 255
// bytes; sig is c_tilde || z || hints in that set's lengths. The rejection loop retries up to
// 1024 times and answers `Invalid` if every attempt is discarded.
fn ml_dsa_sign_with_rnd_set(set: usize, sk: []const u8, message: []const u8, ctx: []const u8, rnd: [32]u8, sig: []u8) -> err {
    if !ml_dsa_set_valid(set) { ret Unsupported }
    let p = ml_dsa_params(set)
    let eta_bytes = 32usize * p.eta_bits
    if sk.len < p.sk_len || sig.len < p.sig_len { ret TooSmall }
    if ctx.len > 255usize { ret Invalid }
    var a: [14336]i64 = zero
    dsa_expand_a(sk[0..32], p, a[0..])
    let s1_base = 128usize
    let s2_base = s1_base + p.l * eta_bytes
    let t0_base = s2_base + p.k * eta_bytes
    var s1hat: [2048]i64 = zero
    var s2hat: [2048]i64 = zero
    var t0hat: [2048]i64 = zero
    var r = 0usize
    while r < p.l {
        dsa_unpack_centered(sk[s1_base + r * eta_bytes..s1_base + (r + 1usize) * eta_bytes], i64(p.eta), p.eta_bits, s1hat[r * 256usize..(r + 1usize) * 256usize])
        dsa_ntt(s1hat[r * 256usize..(r + 1usize) * 256usize])
        r += 1usize
    }
    r = 0usize
    while r < p.k {
        dsa_unpack_centered(sk[s2_base + r * eta_bytes..s2_base + (r + 1usize) * eta_bytes], i64(p.eta), p.eta_bits, s2hat[r * 256usize..(r + 1usize) * 256usize])
        dsa_unpack_centered(sk[t0_base + r * 416usize..t0_base + (r + 1usize) * 416usize], 4096i64, 13usize, t0hat[r * 256usize..(r + 1usize) * 256usize])
        dsa_ntt(s2hat[r * 256usize..(r + 1usize) * 256usize])
        dsa_ntt(t0hat[r * 256usize..(r + 1usize) * 256usize])
        r += 1usize
    }
    let mu = dsa_mu(sk[64..128], message, ctx)
    var seed = hash.shake256_init()
    hash.shake_absorb(&seed, sk[32..64])
    hash.shake_absorb(&seed, rnd[0..])
    hash.shake_absorb(&seed, mu[0..])
    var rho2: [64]u8 = zero
    hash.shake_squeeze(&seed, rho2[0..])
    let z_base = p.c_tilde_len
    let h_base = z_base + p.l * p.z_len
    var kappa = 0usize
    var y: [2048]i64 = zero
    var yhat: [2048]i64 = zero
    var w: [2048]i64 = zero
    var w1: [2048]i64 = zero
    var c: [256]i64 = zero
    var z: [2048]i64 = zero
    var hints: [2048]u8 = zero
    var attempts = 0usize
    while attempts < 1024usize {
        attempts += 1usize
        dsa_expand_mask(rho2[0..], p, kappa, y[0..])
        kappa += p.l
        var i = 0usize
        while i < p.l * 256usize {
            yhat[i] = y[i]
            i += 1usize
        }
        i = 0usize
        while i < p.k * 256usize {
            w[i] = 0i64
            i += 1usize
        }
        r = 0usize
        while r < p.l {
            dsa_ntt(yhat[r * 256usize..(r + 1usize) * 256usize])
            r += 1usize
        }
        r = 0usize
        while r < p.k {
            var s = 0usize
            while s < p.l {
                dsa_mul_acc(w[r * 256usize..(r + 1usize) * 256usize], a[(r * p.l + s) * 256usize..(r * p.l + s + 1usize) * 256usize], yhat[s * 256usize..(s + 1usize) * 256usize])
                s += 1usize
            }
            dsa_intt(w[r * 256usize..(r + 1usize) * 256usize])
            r += 1usize
        }
        i = 0usize
        while i < p.k * 256usize {
            w1[i] = dsa_high_bits(w[i], p.gamma2)
            i += 1usize
        }
        var challenge = hash.shake256_init()
        hash.shake_absorb(&challenge, mu[0..])
        dsa_absorb_w1(p, &challenge, w1[0..])
        hash.shake_squeeze(&challenge, sig[0..p.c_tilde_len])
        dsa_sample_in_ball(sig[0..p.c_tilde_len], p.tau, c[0..])
        dsa_ntt(c[0..])
        // z = y + c s1; r0 = LowBits(w - c s2); ct0 and the hints.
        var ok_so_far = true
        r = 0usize
        while r < p.l && ok_so_far {
            var cs1: [256]i64 = zero
            dsa_mul_acc(cs1[0..], c[0..], s1hat[r * 256usize..(r + 1usize) * 256usize])
            dsa_intt(cs1[0..])
            dsa_add(cs1[0..], y[r * 256usize..(r + 1usize) * 256usize])
            if dsa_norm_reaches(cs1[0..], p.gamma1 - p.beta) { ok_so_far = false }
            i = 0usize
            while i < 256usize {
                z[r * 256usize + i] = cs1[i]
                i += 1usize
            }
            r += 1usize
        }
        var hint_count = 0usize
        r = 0usize
        while r < p.k && ok_so_far {
            var cs2: [256]i64 = zero
            dsa_mul_acc(cs2[0..], c[0..], s2hat[r * 256usize..(r + 1usize) * 256usize])
            dsa_intt(cs2[0..])
            var wcs2: [256]i64 = zero
            i = 0usize
            while i < 256usize {
                wcs2[i] = (w[r * 256usize + i] + dsa_q() - cs2[i]) % dsa_q()
                let (_, low) = dsa_decompose(wcs2[i], p.gamma2)
                if dsa_abs(low) >= p.gamma2 - p.beta { ok_so_far = false }
                i += 1usize
            }
            var ct0: [256]i64 = zero
            dsa_mul_acc(ct0[0..], c[0..], t0hat[r * 256usize..(r + 1usize) * 256usize])
            dsa_intt(ct0[0..])
            if dsa_norm_reaches(ct0[0..], p.gamma2) { ok_so_far = false }
            i = 0usize
            while i < 256usize {
                let h = dsa_make_hint(dsa_q() - ct0[i], (wcs2[i] + ct0[i]) % dsa_q(), p.gamma2)
                hints[r * 256usize + i] = h
                hint_count += usize(h)
                i += 1usize
            }
            r += 1usize
        }
        if ok_so_far && hint_count <= p.omega {
            r = 0usize
            while r < p.l {
                dsa_pack_centered(z[r * 256usize..(r + 1usize) * 256usize], p.gamma1, p.gamma1_bits, sig[z_base + r * p.z_len..z_base + (r + 1usize) * p.z_len])
                r += 1usize
            }
            var at = 0usize
            while at < p.omega + p.k {
                sig[h_base + at] = 0u8
                at += 1usize
            }
            var index = 0usize
            r = 0usize
            while r < p.k {
                var j = 0usize
                while j < 256usize {
                    if hints[r * 256usize + j] == 1u8 {
                        sig[h_base + index] = u8(j & 255usize)
                        index += 1usize
                    }
                    j += 1usize
                }
                sig[h_base + p.omega + r] = u8(index & 255usize)
                r += 1usize
            }
            ret ok
        }
    }
    ret Invalid
}

fn ml_dsa_sign_with_rnd(sk: []const u8, message: []const u8, ctx: []const u8, rnd: [32]u8, sig: []u8) -> err {
    ret ml_dsa_sign_with_rnd_set(2usize, sk, message, ctx, rnd, sig)
}

// The deterministic signature (FIPS 204's default): Sign_internal with rnd = 0^32.
fn ml_dsa_sign(sk: []const u8, message: []const u8, ctx: []const u8, sig: []u8) -> err {
    var no_rnd: [32]u8 = zero
    ret ml_dsa_sign_with_rnd(sk, message, ctx, no_rnd, sig)
}

// ML-DSA.Verify_internal: true when the hints decode, ||z|| < gamma1 - beta and c_tilde matches.
fn ml_dsa_verify_set(set: usize, pk: []const u8, message: []const u8, ctx: []const u8, sig: []const u8) -> bool {
    if !ml_dsa_set_valid(set) { ret false }
    let p = ml_dsa_params(set)
    if pk.len < p.pk_len || sig.len < p.sig_len || ctx.len > 255usize { ret false }
    let z_base = p.c_tilde_len
    let h_base = z_base + p.l * p.z_len
    // HintBitUnpack, refusing a malformed encoding.
    var hints: [2048]u8 = zero
    var index = 0usize
    var r = 0usize
    while r < p.k {
        let end = usize(sig[h_base + p.omega + r])
        if end < index || end > p.omega { ret false }
        let first = index
        while index < end {
            if index > first && sig[h_base + index - 1usize] >= sig[h_base + index] { ret false }
            hints[r * 256usize + usize(sig[h_base + index])] = 1u8
            index += 1usize
        }
        r += 1usize
    }
    while index < p.omega {
        if sig[h_base + index] != 0u8 { ret false }
        index += 1usize
    }
    var a: [14336]i64 = zero
    dsa_expand_a(pk[0..32], p, a[0..])
    var zhat: [2048]i64 = zero
    r = 0usize
    while r < p.l {
        dsa_unpack_centered(sig[z_base + r * p.z_len..z_base + (r + 1usize) * p.z_len], p.gamma1, p.gamma1_bits, zhat[r * 256usize..(r + 1usize) * 256usize])
        if dsa_norm_reaches(zhat[r * 256usize..(r + 1usize) * 256usize], p.gamma1 - p.beta) { ret false }
        dsa_ntt(zhat[r * 256usize..(r + 1usize) * 256usize])
        r += 1usize
    }
    var tr = hash.shake256_init()
    hash.shake_absorb(&tr, pk[0..p.pk_len])
    var tr_bytes: [64]u8 = zero
    hash.shake_squeeze(&tr, tr_bytes[0..])
    let mu = dsa_mu(tr_bytes[0..], message, ctx)
    var c: [256]i64 = zero
    dsa_sample_in_ball(sig[0..p.c_tilde_len], p.tau, c[0..])
    dsa_ntt(c[0..])
    var challenge = hash.shake256_init()
    hash.shake_absorb(&challenge, mu[0..])
    var w1: [2048]i64 = zero
    r = 0usize
    while r < p.k {
        var w: [256]i64 = zero
        var s = 0usize
        while s < p.l {
            dsa_mul_acc(w[0..], a[(r * p.l + s) * 256usize..(r * p.l + s + 1usize) * 256usize], zhat[s * 256usize..(s + 1usize) * 256usize])
            s += 1usize
        }
        var t1: [256]i64 = zero
        dsa_unpack(pk[32usize + r * 320usize..32usize + (r + 1usize) * 320usize], 10usize, t1[0..])
        var i = 0usize
        while i < 256usize {
            t1[i] = (t1[i] * 8192i64) % dsa_q()
            i += 1usize
        }
        dsa_ntt(t1[0..])
        var ct1: [256]i64 = zero
        dsa_mul_acc(ct1[0..], c[0..], t1[0..])
        dsa_sub(w[0..], ct1[0..])
        dsa_intt(w[0..])
        i = 0usize
        while i < 256usize {
            w1[r * 256usize + i] = dsa_use_hint(hints[r * 256usize + i], w[i], p)
            i += 1usize
        }
        r += 1usize
    }
    dsa_absorb_w1(p, &challenge, w1[0..])
    var c_tilde: [64]u8 = zero
    hash.shake_squeeze(&challenge, c_tilde[0..p.c_tilde_len])
    ret hash.equal_constant_time(c_tilde[0..p.c_tilde_len], sig[0..p.c_tilde_len])
}

fn ml_dsa_verify(pk: []const u8, message: []const u8, ctx: []const u8, sig: []const u8) -> bool {
    ret ml_dsa_verify_set(2usize, pk, message, ctx, sig)
}

// One full round at one parameter set: keygen from the seed, sign, verify; answers the verdict.
fn ml_dsa_set(set: usize, seed: [32]u8, message: []const u8, ctx: []const u8, pk: []u8, sk: []u8, sig: []u8) -> (bool, err) {
    let keygen_error = ml_dsa_keygen_set(set, seed, pk, sk)
    if keygen_error != ok { ret (false, keygen_error) }
    var no_rnd: [32]u8 = zero
    let sign_error = ml_dsa_sign_with_rnd_set(set, sk, message, ctx, no_rnd, sig)
    if sign_error != ok { ret (false, sign_error) }
    ret (ml_dsa_verify_set(set, pk, message, ctx, sig), ok)
}

// One full round at ML-DSA-44.
fn ml_dsa(seed: [32]u8, message: []const u8, ctx: []const u8, pk: []u8, sk: []u8, sig: []u8) -> (bool, err) {
    let (good, error_value) = ml_dsa_set(2usize, seed, message, ctx, pk, sk, sig)
    ret (good, error_value)
}

// SLH-DSA by FIPS 205: the twelve parameter sets (SHA2 and SHAKE at 128/192/256 bits, the s
// and f variants), the WOTS+ chains, FORS few-time signature, XMSS trees and the hypertree,
// with the pure external interface M' = 0x00 || |ctx| || ctx || message. The hash instantiations
// follow FIPS 205 section 11: SHAKE256 for the SHAKE sets, and for the SHA2 sets SHA-256 with a
// 64-byte zero pad for F/PRF, SHA-256 (n = 16) or SHA-512 (n = 24, 32) for H/T_l, HMAC-SHA-256
// or HMAC-SHA-512 for PRF_msg, and MGF1-SHA-256 or MGF1-SHA-512 for H_msg. Parameters carry the
// FIPS 205 set index: 0-5 are SHA2-128s, -128f, -192s, -192f, -256s, -256f; 6-11 are the SHAKE
// sets in the same order.
//
// ponytail: the trees are computed by recursion with no caching, so signing recomputes each
// authentication path from its leaves; a BDS-style traversal is the upgrade if signing time
// matters. Nothing is constant time.

type SlhParams = struct {
    n: usize, h: usize, d: usize, h_m: usize, a: usize, k: usize, m: usize,
    len1: usize, len2: usize, len: usize,
    sha2: bool, sha256_inputs: bool,
    pk_len: usize, sk_len: usize, sig_len: usize,
}

fn slh_params(set: usize) -> SlhParams {
    var p: SlhParams = zero
    if set < 6usize { p.sha2 = true }
    var base = set
    if set >= 6usize { base = set - 6usize }
    if base < 2usize {
        p.n = 16usize
    } else if base < 4usize {
        p.n = 24usize
    } else {
        p.n = 32usize
    }
    let small = base % 2usize == 0usize
    if small {
        if p.n == 16usize {
            p.h = 63usize
            p.d = 7usize
            p.a = 12usize
            p.k = 14usize
        } else if p.n == 24usize {
            p.h = 63usize
            p.d = 7usize
            p.a = 14usize
            p.k = 17usize
        } else {
            p.h = 64usize
            p.d = 8usize
            p.a = 14usize
            p.k = 22usize
        }
    } else {
        if p.n == 16usize {
            p.h = 66usize
            p.d = 22usize
            p.a = 6usize
            p.k = 33usize
        } else if p.n == 24usize {
            p.h = 66usize
            p.d = 22usize
            p.a = 8usize
            p.k = 33usize
        } else {
            p.h = 68usize
            p.d = 17usize
            p.a = 9usize
            p.k = 35usize
        }
    }
    p.h_m = p.h / p.d
    p.sha256_inputs = p.n == 16usize
    p.len1 = 2usize * p.n
    p.len2 = 3usize
    p.len = p.len1 + p.len2
    let md_len = (p.k * p.a + 7usize) / 8usize
    let tree_len = (p.h - p.h_m + 7usize) / 8usize
    let leaf_len = (p.h_m + 7usize) / 8usize
    p.m = md_len + tree_len + leaf_len
    p.pk_len = 2usize * p.n
    p.sk_len = 4usize * p.n
    p.sig_len = (1usize + p.k * (p.a + 1usize) + p.h + p.d * p.len) * p.n
    ret p
}

fn slh_set_valid(set: usize) -> bool { ret set <= 11usize }

fn slh_dsa_pk_len_set(set: usize) -> usize {
    if !slh_set_valid(set) { ret 0usize }
    ret slh_params(set).pk_len
}

fn slh_dsa_sk_len_set(set: usize) -> usize {
    if !slh_set_valid(set) { ret 0usize }
    ret slh_params(set).sk_len
}

fn slh_dsa_sig_len_set(set: usize) -> usize {
    if !slh_set_valid(set) { ret 0usize }
    ret slh_params(set).sig_len
}

// --- the 32-byte FIPS 205 address, and the 22-byte compaction the SHA2 hash layer signs over.

fn slh_addr_put_u32(addr: []u8, at: usize, value: u32) {
    addr[at] = u8((value >> 24u32) & 255u32)
    addr[at + 1usize] = u8((value >> 16u32) & 255u32)
    addr[at + 2usize] = u8((value >> 8u32) & 255u32)
    addr[at + 3usize] = u8(value & 255u32)
}

fn slh_addr(layer: u32, tree: u64) -> [32]u8 {
    var addr: [32]u8 = zero
    slh_addr_put_u32(addr[0..], 0usize, layer)
    var i = 0usize
    while i < 8usize {
        addr[15usize - i] = u8((tree >> u32(i * 8usize)) & 255u64)
        i += 1usize
    }
    ret addr
}

fn slh_addr_copy(addr: []const u8) -> [32]u8 {
    var out: [32]u8 = zero
    mem.copy[u8](out[0..], addr)
    ret out
}

fn slh_addr_set_type(addr: []u8, addr_type: usize) { slh_addr_put_u32(addr, 16usize, u32(addr_type)) }

fn slh_addr_compact(addr: []const u8) -> [22]u8 {
    var out: [22]u8 = zero
    out[0] = addr[3usize]
    var i = 0usize
    while i < 8usize {
        out[1usize + i] = addr[8usize + i]
        i += 1usize
    }
    i = 0usize
    while i < 13usize {
        out[9usize + i] = addr[19usize + i]
        i += 1usize
    }
    ret out
}

// --- the hash layer of FIPS 205 section 11.

fn slh_sha2_into(p: SlhParams, use_sha512: bool, seed: []const u8, addr: []const u8, payload: []const u8, out: []u8) {
    let compact = slh_addr_compact(addr)
    var zeros: [128]u8 = zero
    if use_sha512 {
        var h = hash.sha512_init()
        hash.sha512_update(&h, seed)
        hash.sha512_update(&h, zeros[0..128usize - p.n])
        hash.sha512_update(&h, compact[0..])
        hash.sha512_update(&h, payload)
        let digest = hash.sha512_done(&h)
        mem.copy[u8](out[0..p.n], digest[0..p.n])
    } else {
        var h = hash.sha256_init()
        hash.sha256_update(&h, seed)
        hash.sha256_update(&h, zeros[0..64usize - p.n])
        hash.sha256_update(&h, compact[0..])
        hash.sha256_update(&h, payload)
        let digest = hash.sha256_done(&h)
        mem.copy[u8](out[0..p.n], digest[0..p.n])
    }
}

fn slh_f(p: SlhParams, pk_seed: []const u8, addr: []const u8, payload: []const u8, out: []u8) {
    if p.sha2 {
        slh_sha2_into(p, false, pk_seed, addr, payload, out)
        ret
    }
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, pk_seed)
    hash.shake_absorb(&xof, addr)
    hash.shake_absorb(&xof, payload)
    hash.shake_squeeze(&xof, out[0..p.n])
}

fn slh_h(p: SlhParams, pk_seed: []const u8, addr: []const u8, payload: []const u8, out: []u8) {
    if p.sha2 {
        slh_sha2_into(p, !p.sha256_inputs, pk_seed, addr, payload, out)
        ret
    }
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, pk_seed)
    hash.shake_absorb(&xof, addr)
    hash.shake_absorb(&xof, payload)
    hash.shake_squeeze(&xof, out[0..p.n])
}

fn slh_tl(p: SlhParams, pk_seed: []const u8, addr: []const u8, payload: []const u8, out: []u8) {
    if p.sha2 {
        slh_sha2_into(p, !p.sha256_inputs, pk_seed, addr, payload, out)
        ret
    }
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, pk_seed)
    hash.shake_absorb(&xof, addr)
    hash.shake_absorb(&xof, payload)
    hash.shake_squeeze(&xof, out[0..p.n])
}

fn slh_prf(p: SlhParams, pk_seed: []const u8, sk_seed: []const u8, addr: []const u8, out: []u8) {
    if p.sha2 {
        slh_sha2_into(p, false, pk_seed, addr, sk_seed, out)
        ret
    }
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, pk_seed)
    hash.shake_absorb(&xof, addr)
    hash.shake_absorb(&xof, sk_seed)
    hash.shake_squeeze(&xof, out[0..p.n])
}

// The M' prefix every pure-interface call hashes: 0x00 || |ctx| || ctx || message.
fn slh_absorb_prefix(h: *hash.Sha256, ctx: []const u8, message: []const u8) {
    var head: [2]u8 = zero
    head[1] = u8(ctx.len & 255usize)
    hash.sha256_update(h, head[0..])
    hash.sha256_update(h, ctx)
    hash.sha256_update(h, message)
}

fn slh_absorb_prefix_512(h: *hash.Sha512, ctx: []const u8, message: []const u8) {
    var head: [2]u8 = zero
    head[1] = u8(ctx.len & 255usize)
    hash.sha512_update(h, head[0..])
    hash.sha512_update(h, ctx)
    hash.sha512_update(h, message)
}

fn slh_absorb_prefix_shake(xof: *hash.Shake, ctx: []const u8, message: []const u8) {
    var head: [2]u8 = zero
    head[1] = u8(ctx.len & 255usize)
    hash.shake_absorb(xof, head[0..])
    hash.shake_absorb(xof, ctx)
    hash.shake_absorb(xof, message)
}

fn slh_hmac_into(p: SlhParams, use_sha512: bool, key: []const u8, opt_rand: []const u8, ctx: []const u8, message: []const u8, out: []u8) {
    var pad: [128]u8 = zero
    var i = 0usize
    while i < pad.len {
        pad[i] = 54u8
        i += 1usize
    }
    i = 0usize
    while i < key.len {
        pad[i] = pad[i] ^ key[i]
        i += 1usize
    }
    var inner_digest: [64]u8 = zero
    var inner_len = 0usize
    if use_sha512 {
        var inner = hash.sha512_init()
        hash.sha512_update(&inner, pad[0..128usize])
        var head: [2]u8 = zero
        head[1] = u8(ctx.len & 255usize)
        hash.sha512_update(&inner, opt_rand)
        hash.sha512_update(&inner, head[0..])
        hash.sha512_update(&inner, ctx)
        hash.sha512_update(&inner, message)
        let digest = hash.sha512_done(&inner)
        mem.copy[u8](inner_digest[0..], digest[0..])
        inner_len = 64usize
    } else {
        var inner = hash.sha256_init()
        hash.sha256_update(&inner, pad[0..64usize])
        var head: [2]u8 = zero
        head[1] = u8(ctx.len & 255usize)
        hash.sha256_update(&inner, opt_rand)
        hash.sha256_update(&inner, head[0..])
        hash.sha256_update(&inner, ctx)
        hash.sha256_update(&inner, message)
        let digest = hash.sha256_done(&inner)
        mem.copy[u8](inner_digest[0..], digest[0..])
        inner_len = 32usize
    }
    i = 0usize
    while i < pad.len {
        pad[i] = 92u8
        i += 1usize
    }
    i = 0usize
    while i < key.len {
        pad[i] = pad[i] ^ key[i]
        i += 1usize
    }
    if use_sha512 {
        var outer = hash.sha512_init()
        hash.sha512_update(&outer, pad[0..128usize])
        hash.sha512_update(&outer, inner_digest[0..inner_len])
        let digest = hash.sha512_done(&outer)
        mem.copy[u8](out[0..p.n], digest[0..p.n])
    } else {
        var outer = hash.sha256_init()
        hash.sha256_update(&outer, pad[0..64usize])
        hash.sha256_update(&outer, inner_digest[0..inner_len])
        let digest = hash.sha256_done(&outer)
        mem.copy[u8](out[0..p.n], digest[0..p.n])
    }
}

fn slh_prf_msg(p: SlhParams, sk_prf: []const u8, opt_rand: []const u8, ctx: []const u8, message: []const u8, out: []u8) {
    if p.sha2 {
        slh_hmac_into(p, !p.sha256_inputs, sk_prf, opt_rand, ctx, message, out)
        ret
    }
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, sk_prf)
    hash.shake_absorb(&xof, opt_rand)
    slh_absorb_prefix_shake(&xof, ctx, message)
    hash.shake_squeeze(&xof, out[0..p.n])
}

fn slh_mgf1(seed: []const u8, out: []u8, use_sha512: bool) {
    var counter = 0u32
    var at = 0usize
    var c: [4]u8 = zero
    while at < out.len {
        c[0] = u8(counter >> 24u32)
        c[1] = u8((counter >> 16u32) & 255u32)
        c[2] = u8((counter >> 8u32) & 255u32)
        c[3] = u8(counter & 255u32)
        if use_sha512 {
            var h = hash.sha512_init()
            hash.sha512_update(&h, seed)
            hash.sha512_update(&h, c[0..])
            let block = hash.sha512_done(&h)
            var i = 0usize
            while i < 64usize && at < out.len {
                out[at] = block[i]
                at += 1usize
                i += 1usize
            }
        } else {
            var h = hash.sha256_init()
            hash.sha256_update(&h, seed)
            hash.sha256_update(&h, c[0..])
            let block = hash.sha256_done(&h)
            var i = 0usize
            while i < 32usize && at < out.len {
                out[at] = block[i]
                at += 1usize
                i += 1usize
            }
        }
        counter += 1u32
    }
}

fn slh_h_msg(p: SlhParams, r: []const u8, pk_seed: []const u8, pk_root: []const u8, ctx: []const u8, message: []const u8, out: []u8) {
    if p.sha2 {
        let use_sha512 = !p.sha256_inputs
        var inner_digest: [64]u8 = zero
        var inner_len = 0usize
        if use_sha512 {
            var inner = hash.sha512_init()
            hash.sha512_update(&inner, r)
            hash.sha512_update(&inner, pk_seed)
            hash.sha512_update(&inner, pk_root)
            slh_absorb_prefix_512(&inner, ctx, message)
            let digest = hash.sha512_done(&inner)
            mem.copy[u8](inner_digest[0..], digest[0..])
            inner_len = 64usize
        } else {
            var inner = hash.sha256_init()
            hash.sha256_update(&inner, r)
            hash.sha256_update(&inner, pk_seed)
            hash.sha256_update(&inner, pk_root)
            slh_absorb_prefix(&inner, ctx, message)
            let digest = hash.sha256_done(&inner)
            mem.copy[u8](inner_digest[0..], digest[0..])
            inner_len = 32usize
        }
        var seed: [128]u8 = zero
        let seed_len = 2usize * p.n + inner_len
        mem.copy[u8](seed[0..p.n], r)
        mem.copy[u8](seed[p.n..2usize * p.n], pk_seed)
        mem.copy[u8](seed[2usize * p.n..seed_len], inner_digest[0..inner_len])
        slh_mgf1(seed[0..seed_len], out[0..p.m], use_sha512)
        ret
    }
    var xof = hash.shake256_init()
    hash.shake_absorb(&xof, r)
    hash.shake_absorb(&xof, pk_seed)
    hash.shake_absorb(&xof, pk_root)
    slh_absorb_prefix_shake(&xof, ctx, message)
    hash.shake_squeeze(&xof, out[0..p.m])
}

// --- WOTS+ (FIPS 205 section 5) and the message-digit helper.

fn slh_base2b(data: []const u8, bits_per: usize, out: []u32) {
    var total = 0u32
    var have = 0usize
    var at = 0usize
    var i = 0usize
    while i < out.len {
        while have < bits_per {
            total = (total << 8u32) | u32(data[at])
            at += 1usize
            have += 8usize
        }
        have -= bits_per
        out[i] = (total >> u32(have)) & ((1u32 << u32(bits_per)) - 1u32)
        i += 1usize
    }
}

fn slh_wots_digits(p: SlhParams, message: []const u8, out: []u32) {
    slh_base2b(message, 4usize, out[0..p.len1])
    var csum = 0u32
    var i = 0usize
    while i < p.len1 {
        csum += 15u32 - out[i]
        i += 1usize
    }
    csum = csum << u32((8usize - ((p.len2 * 4usize) % 8usize)) % 8usize)
    var csum_bytes: [2]u8 = zero
    csum_bytes[0] = u8((csum >> 8u32) & 255u32)
    csum_bytes[1] = u8(csum & 255u32)
    slh_base2b(csum_bytes[0..], 4usize, out[p.len1..p.len])
}

fn slh_wots_chain(p: SlhParams, start_value: []const u8, begin: usize, steps: usize, pk_seed: []const u8, addr: []u8, out: []u8) {
    var value: [32]u8 = zero
    mem.copy[u8](value[0..p.n], start_value[0..p.n])
    var step = begin
    while step < begin + steps {
        slh_addr_put_u32(addr, 28usize, u32(step))
        slh_f(p, pk_seed, addr, value[0..p.n], value[0..p.n])
        step += 1usize
    }
    mem.copy[u8](out[0..p.n], value[0..p.n])
}

fn slh_wots_public_key(p: SlhParams, sk_seed: []const u8, pk_seed: []const u8, addr: []u8, out: []u8) {
    let keypair = u32((u32(addr[20usize]) << 24u32) | (u32(addr[21usize]) << 16u32) | (u32(addr[22usize]) << 8u32) | u32(addr[23usize]))
    var chain_addr = slh_addr_copy(addr)
    slh_addr_set_type(chain_addr[0..], 0usize)
    var prf_addr = slh_addr_copy(addr)
    slh_addr_set_type(prf_addr[0..], 5usize)
    slh_addr_put_u32(prf_addr[0..], 20usize, keypair)
    var collected: [2144]u8 = zero
    var i = 0usize
    while i < p.len {
        slh_addr_put_u32(prf_addr[0..], 24usize, u32(i))
        var sk: [32]u8 = zero
        slh_prf(p, pk_seed, sk_seed, prf_addr[0..], sk[0..])
        slh_addr_put_u32(chain_addr[0..], 24usize, u32(i))
        slh_wots_chain(p, sk[0..p.n], 0usize, 15usize, pk_seed, chain_addr[0..], collected[i * p.n..(i + 1usize) * p.n])
        i += 1usize
    }
    var pk_addr = slh_addr_copy(addr)
    slh_addr_set_type(pk_addr[0..], 1usize)
    slh_addr_put_u32(pk_addr[0..], 20usize, keypair)
    slh_tl(p, pk_seed, pk_addr[0..], collected[0..p.len * p.n], out)
}

fn slh_wots_sign(p: SlhParams, message: []const u8, sk_seed: []const u8, pk_seed: []const u8, addr: []u8, out: []u8) {
    var digits: [67]u32 = zero
    slh_wots_digits(p, message, digits[0..])
    let keypair = u32((u32(addr[20usize]) << 24u32) | (u32(addr[21usize]) << 16u32) | (u32(addr[22usize]) << 8u32) | u32(addr[23usize]))
    var chain_addr = slh_addr_copy(addr)
    slh_addr_set_type(chain_addr[0..], 0usize)
    var prf_addr = slh_addr_copy(addr)
    slh_addr_set_type(prf_addr[0..], 5usize)
    slh_addr_put_u32(prf_addr[0..], 20usize, keypair)
    var i = 0usize
    while i < p.len {
        slh_addr_put_u32(prf_addr[0..], 24usize, u32(i))
        var sk: [32]u8 = zero
        slh_prf(p, pk_seed, sk_seed, prf_addr[0..], sk[0..])
        slh_addr_put_u32(chain_addr[0..], 24usize, u32(i))
        slh_wots_chain(p, sk[0..p.n], 0usize, usize(digits[i]), pk_seed, chain_addr[0..], out[i * p.n..(i + 1usize) * p.n])
        i += 1usize
    }
}

fn slh_wots_public_key_from_sig(p: SlhParams, sig: []const u8, message: []const u8, pk_seed: []const u8, addr: []u8, out: []u8) {
    var digits: [67]u32 = zero
    slh_wots_digits(p, message, digits[0..])
    let keypair = u32((u32(addr[20usize]) << 24u32) | (u32(addr[21usize]) << 16u32) | (u32(addr[22usize]) << 8u32) | u32(addr[23usize]))
    var chain_addr = slh_addr_copy(addr)
    slh_addr_set_type(chain_addr[0..], 0usize)
    var collected: [2144]u8 = zero
    var i = 0usize
    while i < p.len {
        slh_addr_put_u32(chain_addr[0..], 24usize, u32(i))
        slh_wots_chain(p, sig[i * p.n..(i + 1usize) * p.n], usize(digits[i]), 15usize - usize(digits[i]), pk_seed, chain_addr[0..], collected[i * p.n..(i + 1usize) * p.n])
        i += 1usize
    }
    var pk_addr = slh_addr_copy(addr)
    slh_addr_set_type(pk_addr[0..], 1usize)
    slh_addr_put_u32(pk_addr[0..], 20usize, keypair)
    slh_tl(p, pk_seed, pk_addr[0..], collected[0..p.len * p.n], out)
}

// --- FORS (FIPS 205 section 6).

fn slh_fors_sk(p: SlhParams, sk_seed: []const u8, pk_seed: []const u8, addr: []const u8, index: u64, out: []u8) {
    var prf_addr = slh_addr_copy(addr)
    slh_addr_set_type(prf_addr[0..], 6usize)
    slh_addr_put_u32(prf_addr[0..], 20usize, u32((u32(addr[20usize]) << 24u32) | (u32(addr[21usize]) << 16u32) | (u32(addr[22usize]) << 8u32) | u32(addr[23usize])))
    slh_addr_put_u32(prf_addr[0..], 28usize, u32(index))
    slh_prf(p, pk_seed, sk_seed, prf_addr[0..], out)
}

fn slh_fors_node(p: SlhParams, sk_seed: []const u8, pk_seed: []const u8, cur: u64, dep: usize, addr: []const u8, out: []u8) {
    if dep == 0usize {
        var leaf_addr = slh_addr_copy(addr)
        slh_addr_put_u32(leaf_addr[0..], 24usize, 0u32)
        slh_addr_put_u32(leaf_addr[0..], 28usize, u32(cur))
        var sk: [32]u8 = zero
        slh_fors_sk(p, sk_seed, pk_seed, leaf_addr[0..], cur, sk[0..])
        slh_f(p, pk_seed, leaf_addr[0..], sk[0..p.n], out)
        ret
    }
    var left: [32]u8 = zero
    var right: [32]u8 = zero
    slh_fors_node(p, sk_seed, pk_seed, 2u64 * cur, dep - 1usize, addr, left[0..])
    slh_fors_node(p, sk_seed, pk_seed, 2u64 * cur + 1u64, dep - 1usize, addr, right[0..])
    var node_addr = slh_addr_copy(addr)
    slh_addr_put_u32(node_addr[0..], 24usize, u32(dep))
    slh_addr_put_u32(node_addr[0..], 28usize, u32(cur))
    var pair: [64]u8 = zero
    mem.copy[u8](pair[0..p.n], left[0..p.n])
    mem.copy[u8](pair[p.n..2usize * p.n], right[0..p.n])
    slh_h(p, pk_seed, node_addr[0..], pair[0..2usize * p.n], out)
}

fn slh_fors_sign(p: SlhParams, md: []const u8, sk_seed: []const u8, pk_seed: []const u8, addr: []const u8, out: []u8) {
    var indices: [35]u32 = zero
    slh_base2b(md, p.a, indices[0..p.k])
    var at = 0usize
    var i = 0usize
    while i < p.k {
        let index = u64(indices[i])
        slh_fors_sk(p, sk_seed, pk_seed, addr, u64(i) * (1u64 << u32(p.a)) + index, out[at..at + p.n])
        at += p.n
        var j = 0usize
        while j < p.a {
            let sibling = (index >> u32(j)) ^ 1u64
            let node_index = u64(i) * (1u64 << u32(p.a - j)) + sibling
            slh_fors_node(p, sk_seed, pk_seed, node_index, j, addr, out[at..at + p.n])
            at += p.n
            j += 1usize
        }
        i += 1usize
    }
}

fn slh_fors_public_key_from_sig(p: SlhParams, sig: []const u8, md: []const u8, pk_seed: []const u8, addr: []const u8, out: []u8) {
    var indices: [35]u32 = zero
    slh_base2b(md, p.a, indices[0..p.k])
    var roots: [1120]u8 = zero
    var at = 0usize
    var i = 0usize
    while i < p.k {
        let index = u64(indices[i])
        var node_addr = slh_addr_copy(addr)
        slh_addr_put_u32(node_addr[0..], 24usize, 0u32)
        slh_addr_put_u32(node_addr[0..], 28usize, u32(u64(i) * (1u64 << u32(p.a)) + index))
        var node: [32]u8 = zero
        slh_f(p, pk_seed, node_addr[0..], sig[at..at + p.n], node[0..])
        at += p.n
        var j = 0usize
        while j < p.a {
            slh_addr_put_u32(node_addr[0..], 24usize, u32(j + 1usize))
            let auth = sig[at..at + p.n]
            at += p.n
            let current = u32((u32(node_addr[28usize]) << 24u32) | (u32(node_addr[29usize]) << 16u32) | (u32(node_addr[30usize]) << 8u32) | u32(node_addr[31usize]))
            var pair: [64]u8 = zero
            if ((indices[i] >> u32(j)) % 2u32) == 0u32 {
                slh_addr_put_u32(node_addr[0..], 28usize, current / 2u32)
                mem.copy[u8](pair[0..p.n], node[0..p.n])
                mem.copy[u8](pair[p.n..2usize * p.n], auth)
            } else {
                slh_addr_put_u32(node_addr[0..], 28usize, (current - 1u32) / 2u32)
                mem.copy[u8](pair[0..p.n], auth)
                mem.copy[u8](pair[p.n..2usize * p.n], node[0..p.n])
            }
            slh_h(p, pk_seed, node_addr[0..], pair[0..2usize * p.n], node[0..])
            j += 1usize
        }
        mem.copy[u8](roots[i * p.n..(i + 1usize) * p.n], node[0..p.n])
        i += 1usize
    }
    var roots_addr = slh_addr_copy(addr)
    slh_addr_set_type(roots_addr[0..], 4usize)
    slh_tl(p, pk_seed, roots_addr[0..], roots[0..p.k * p.n], out)
}

// --- XMSS (FIPS 205 section 7) and the hypertree (section 8).

fn slh_xmss_node(p: SlhParams, sk_seed: []const u8, pk_seed: []const u8, cur: u64, dep: usize, addr: []const u8, out: []u8) {
    if dep == 0usize {
        var leaf_addr = slh_addr_copy(addr)
        slh_addr_set_type(leaf_addr[0..], 0usize)
        slh_addr_put_u32(leaf_addr[0..], 20usize, u32(cur))
        slh_wots_public_key(p, sk_seed, pk_seed, leaf_addr[0..], out)
        ret
    }
    var left: [32]u8 = zero
    var right: [32]u8 = zero
    slh_xmss_node(p, sk_seed, pk_seed, 2u64 * cur, dep - 1usize, addr, left[0..])
    slh_xmss_node(p, sk_seed, pk_seed, 2u64 * cur + 1u64, dep - 1usize, addr, right[0..])
    var node_addr = slh_addr_copy(addr)
    slh_addr_set_type(node_addr[0..], 2usize)
    slh_addr_put_u32(node_addr[0..], 20usize, 0u32)
    slh_addr_put_u32(node_addr[0..], 24usize, u32(dep))
    slh_addr_put_u32(node_addr[0..], 28usize, u32(cur))
    var pair: [64]u8 = zero
    mem.copy[u8](pair[0..p.n], left[0..p.n])
    mem.copy[u8](pair[p.n..2usize * p.n], right[0..p.n])
    slh_h(p, pk_seed, node_addr[0..], pair[0..2usize * p.n], out)
}

fn slh_xmss_sign(p: SlhParams, message: []const u8, sk_seed: []const u8, index: u64, pk_seed: []const u8, addr: []const u8, out: []u8) {
    var wots_addr = slh_addr_copy(addr)
    slh_addr_set_type(wots_addr[0..], 0usize)
    slh_addr_put_u32(wots_addr[0..], 20usize, u32(index))
    slh_wots_sign(p, message, sk_seed, pk_seed, wots_addr[0..], out[0..p.len * p.n])
    var at = p.len * p.n
    var j = 0usize
    while j < p.h_m {
        let sibling = (index >> u32(j)) ^ 1u64
        slh_xmss_node(p, sk_seed, pk_seed, sibling, j, addr, out[at..at + p.n])
        at += p.n
        j += 1usize
    }
}

fn slh_xmss_public_key_from_sig(p: SlhParams, index: u64, sig: []const u8, message: []const u8, pk_seed: []const u8, addr: []const u8, out: []u8) {
    var wots_addr = slh_addr_copy(addr)
    slh_addr_set_type(wots_addr[0..], 0usize)
    slh_addr_put_u32(wots_addr[0..], 20usize, u32(index))
    var node: [32]u8 = zero
    slh_wots_public_key_from_sig(p, sig[0..p.len * p.n], message, pk_seed, wots_addr[0..], node[0..])
    var node_addr = slh_addr_copy(addr)
    slh_addr_set_type(node_addr[0..], 2usize)
    slh_addr_put_u32(node_addr[0..], 28usize, u32(index))
    var at = p.len * p.n
    var k = 0usize
    while k < p.h_m {
        slh_addr_put_u32(node_addr[0..], 24usize, u32(k + 1usize))
        let auth = sig[at..at + p.n]
        at += p.n
        let current = u32((u32(node_addr[28usize]) << 24u32) | (u32(node_addr[29usize]) << 16u32) | (u32(node_addr[30usize]) << 8u32) | u32(node_addr[31usize]))
        var pair: [64]u8 = zero
        if ((index >> u32(k)) % 2u64) == 0u64 {
            slh_addr_put_u32(node_addr[0..], 28usize, current / 2u32)
            mem.copy[u8](pair[0..p.n], node[0..p.n])
            mem.copy[u8](pair[p.n..2usize * p.n], auth)
        } else {
            slh_addr_put_u32(node_addr[0..], 28usize, (current - 1u32) / 2u32)
            mem.copy[u8](pair[0..p.n], auth)
            mem.copy[u8](pair[p.n..2usize * p.n], node[0..p.n])
        }
        slh_h(p, pk_seed, node_addr[0..], pair[0..2usize * p.n], node[0..])
        k += 1usize
    }
    mem.copy[u8](out[0..p.n], node[0..p.n])
}

fn slh_hypertree_sign(p: SlhParams, message: []const u8, sk_seed: []const u8, tree_index_value: u64, leaf_index_value: u64, pk_seed: []const u8, out: []u8) {
    let xmss_len = (p.h_m + p.len) * p.n
    var tree_index = tree_index_value
    var leaf_index = leaf_index_value
    var addr = slh_addr(0u32, tree_index)
    var root: [32]u8 = zero
    slh_xmss_sign(p, message, sk_seed, leaf_index, pk_seed, addr[0..], out[0..xmss_len])
    slh_xmss_public_key_from_sig(p, leaf_index, out[0..xmss_len], message, pk_seed, addr[0..], root[0..])
    var layer = 1usize
    while layer < p.d {
        leaf_index = tree_index % (1u64 << u32(p.h_m))
        tree_index = tree_index >> u32(p.h_m)
        slh_addr_put_u32(addr[0..], 0usize, u32(layer))
        var i = 0usize
        while i < 8usize {
            addr[15usize - i] = u8((tree_index >> u32(i * 8usize)) & 255u64)
            i += 1usize
        }
        let at = layer * xmss_len
        slh_xmss_sign(p, root[0..p.n], sk_seed, leaf_index, pk_seed, addr[0..], out[at..at + xmss_len])
        if layer + 1usize < p.d {
            slh_xmss_public_key_from_sig(p, leaf_index, out[at..at + xmss_len], root[0..p.n], pk_seed, addr[0..], root[0..])
        }
        layer += 1usize
    }
}

fn slh_hypertree_verify(p: SlhParams, message: []const u8, sig: []const u8, pk_seed: []const u8, tree_index_value: u64, leaf_index_value: u64, pk_root: []const u8) -> bool {
    let xmss_len = (p.h_m + p.len) * p.n
    var tree_index = tree_index_value
    var leaf_index = leaf_index_value
    var addr = slh_addr(0u32, tree_index)
    var node: [32]u8 = zero
    slh_xmss_public_key_from_sig(p, leaf_index, sig[0..xmss_len], message, pk_seed, addr[0..], node[0..])
    var layer = 1usize
    while layer < p.d {
        leaf_index = tree_index % (1u64 << u32(p.h_m))
        tree_index = tree_index >> u32(p.h_m)
        slh_addr_put_u32(addr[0..], 0usize, u32(layer))
        var i = 0usize
        while i < 8usize {
            addr[15usize - i] = u8((tree_index >> u32(i * 8usize)) & 255u64)
            i += 1usize
        }
        let at = layer * xmss_len
        slh_xmss_public_key_from_sig(p, leaf_index, sig[at..at + xmss_len], node[0..p.n], pk_seed, addr[0..], node[0..])
        layer += 1usize
    }
    ret hash.equal_constant_time(node[0..p.n], pk_root[0..p.n])
}

fn slh_from_be(bytes: []const u8) -> u64 {
    var value = 0u64
    var i = 0usize
    while i < bytes.len {
        value = (value << 8u64) | u64(bytes[i])
        i += 1usize
    }
    ret value
}

// --- the public interface: keygen from the three n-byte seeds, pure signing and verification.

fn slh_dsa_keygen_set(set: usize, sk_seed: []const u8, sk_prf: []const u8, pk_seed: []const u8, pk: []u8, sk: []u8) -> err {
    if !slh_set_valid(set) { ret Unsupported }
    let p = slh_params(set)
    if sk_seed.len < p.n || sk_prf.len < p.n || pk_seed.len < p.n || pk.len < p.pk_len || sk.len < p.sk_len { ret TooSmall }
    var addr = slh_addr(u32(p.d - 1usize), 0u64)
    var root: [32]u8 = zero
    slh_xmss_node(p, sk_seed, pk_seed, 0u64, p.h_m, addr[0..], root[0..])
    var i = 0usize
    while i < p.n {
        pk[i] = pk_seed[i]
        pk[p.n + i] = root[i]
        sk[i] = sk_seed[i]
        sk[p.n + i] = sk_prf[i]
        sk[2usize * p.n + i] = pk_seed[i]
        sk[3usize * p.n + i] = root[i]
        i += 1usize
    }
    ret ok
}

fn slh_dsa_sign_with_randomness(set: usize, sk: []const u8, message: []const u8, ctx: []const u8, opt_rand: []const u8, sig: []u8) -> err {
    if !slh_set_valid(set) { ret Unsupported }
    let p = slh_params(set)
    if sk.len < p.sk_len || sig.len < p.sig_len { ret TooSmall }
    if ctx.len > 255usize || opt_rand.len < p.n { ret Invalid }
    let sk_seed = sk[0..p.n]
    let sk_prf = sk[p.n..2usize * p.n]
    let pk_seed = sk[2usize * p.n..3usize * p.n]
    let pk_root = sk[3usize * p.n..4usize * p.n]
    var r: [32]u8 = zero
    slh_prf_msg(p, sk_prf, opt_rand, ctx, message, r[0..])
    mem.copy[u8](sig[0..p.n], r[0..p.n])
    var digest: [49]u8 = zero
    slh_h_msg(p, r[0..p.n], pk_seed, pk_root, ctx, message, digest[0..])
    let md_len = (p.k * p.a + 7usize) / 8usize
    let tree_len = (p.h - p.h_m + 7usize) / 8usize
    let leaf_len = (p.h_m + 7usize) / 8usize
    var tree_index = slh_from_be(digest[md_len..md_len + tree_len])
    if p.h - p.h_m < 64usize {
        tree_index = tree_index % (1u64 << u32(p.h - p.h_m))
    }
    var leaf_index = slh_from_be(digest[md_len + tree_len..md_len + tree_len + leaf_len]) % (1u64 << u32(p.h_m))
    var fors_addr = slh_addr(0u32, tree_index)
    slh_addr_set_type(fors_addr[0..], 3usize)
    slh_addr_put_u32(fors_addr[0..], 20usize, u32(leaf_index))
    let fors_len = p.k * (p.a + 1usize) * p.n
    let fors_at = p.n
    slh_fors_sign(p, digest[0..md_len], sk_seed, pk_seed, fors_addr[0..], sig[fors_at..fors_at + fors_len])
    var fors_pk: [32]u8 = zero
    slh_fors_public_key_from_sig(p, sig[fors_at..fors_at + fors_len], digest[0..md_len], pk_seed, fors_addr[0..], fors_pk[0..])
    let ht_at = fors_at + fors_len
    slh_hypertree_sign(p, fors_pk[0..p.n], sk_seed, tree_index, leaf_index, pk_seed, sig[ht_at..ht_at + (p.h + p.d * p.len) * p.n])
    ret ok
}

fn slh_dsa_sign_set(set: usize, sk: []const u8, message: []const u8, ctx: []const u8, sig: []u8) -> err {
    if !slh_set_valid(set) { ret Unsupported }
    let p = slh_params(set)
    if sk.len < p.sk_len { ret TooSmall }
    let pk_seed = sk[2usize * p.n..3usize * p.n]
    ret slh_dsa_sign_with_randomness(set, sk, message, ctx, pk_seed, sig)
}

fn slh_dsa_verify_set(set: usize, pk: []const u8, message: []const u8, ctx: []const u8, sig: []const u8) -> bool {
    if !slh_set_valid(set) { ret false }
    let p = slh_params(set)
    if pk.len < p.pk_len || sig.len < p.sig_len || ctx.len > 255usize { ret false }
    let pk_seed = pk[0..p.n]
    let pk_root = pk[p.n..2usize * p.n]
    var digest: [49]u8 = zero
    slh_h_msg(p, sig[0..p.n], pk_seed, pk_root, ctx, message, digest[0..])
    let md_len = (p.k * p.a + 7usize) / 8usize
    let tree_len = (p.h - p.h_m + 7usize) / 8usize
    let leaf_len = (p.h_m + 7usize) / 8usize
    var tree_index = slh_from_be(digest[md_len..md_len + tree_len])
    if p.h - p.h_m < 64usize {
        tree_index = tree_index % (1u64 << u32(p.h - p.h_m))
    }
    let leaf_index = slh_from_be(digest[md_len + tree_len..md_len + tree_len + leaf_len]) % (1u64 << u32(p.h_m))
    let fors_len = p.k * (p.a + 1usize) * p.n
    let fors_at = p.n
    var fors_addr = slh_addr(0u32, tree_index)
    slh_addr_set_type(fors_addr[0..], 3usize)
    slh_addr_put_u32(fors_addr[0..], 20usize, u32(leaf_index))
    var fors_pk: [32]u8 = zero
    slh_fors_public_key_from_sig(p, sig[fors_at..fors_at + fors_len], digest[0..md_len], pk_seed, fors_addr[0..], fors_pk[0..])
    let ht_at = fors_at + fors_len
    ret slh_hypertree_verify(p, fors_pk[0..p.n], sig[ht_at..ht_at + (p.h + p.d * p.len) * p.n], pk_seed, tree_index, leaf_index, pk_root)
}

// XMSS by RFC 8391 with the XMSS-SHA2_h_256 functions (n = 32, w = 16, len = 67, the
// address structure and the 32-byte padding words 0..3 of F, H, H_msg and PRF), and
// WOTS+ secret keys by SP 800-208 section 7.2.1 (PRF_keygen, padding word 4, over
// S_XMSS || SEED || ADRS). The tree height is a parameter so a short tree can be
// exercised; `xmss_sha2_10_256_height` names the RFC parameter set. The whole tree is
// built at keygen into caller storage of `xmss_nodes_len(height)` bytes, level by
// level, and signing reads its authentication path from there. The secret key holds
// the next index: signing uses it and advances it, and refuses an exhausted key.
//
// ponytail: keygen computes every leaf (2^height WOTS+ key generations); no BDS
// traversal, no caching of chains, nothing constant time.

type XmssSecretKey = struct { index: u32, height: usize, sk_seed: [32]u8, sk_prf: [32]u8, pub_seed: [32]u8, root: [32]u8 }
type XmssPublicKey = struct { height: usize, root: [32]u8, pub_seed: [32]u8 }

fn xmss_sha2_10_256_height() -> usize { ret 10usize }
fn xmss_height_valid(height: usize) -> bool { ret height >= 1usize && height <= 20usize }

// Zero denotes an unsupported height, so callers can reject it before sizing storage.
fn xmss_nodes_len(height: usize) -> usize {
    if !xmss_height_valid(height) { ret 0usize }
    ret ((2usize << u32(height)) - 1usize) * 32usize
}

// Zero denotes an unsupported height, so callers can reject it before sizing storage.
fn xmss_sig_len(height: usize) -> usize {
    if !xmss_height_valid(height) { ret 0usize }
    ret 36usize + 2144usize + 32usize * height
}

// SHA256(toByte(prefix, 32) || key || m).
fn xmss_hash(prefix: u8, key: []const u8, m: []const u8) -> [32]u8 {
    var pad: [32]u8 = zero
    pad[31] = prefix
    var s = hash.sha256_init()
    hash.sha256_update(&s, pad[0..])
    hash.sha256_update(&s, key)
    hash.sha256_update(&s, m)
    ret hash.sha256_done(&s)
}

fn xmss_adrs_set(adrs: []u8, word: usize, value: u32) {
    adrs[word * 4usize] = u8((value >> 24u32) & 255u32)
    adrs[word * 4usize + 1usize] = u8((value >> 16u32) & 255u32)
    adrs[word * 4usize + 2usize] = u8((value >> 8u32) & 255u32)
    adrs[word * 4usize + 3usize] = u8(value & 255u32)
}

fn xmss_adrs_get(adrs: []const u8, word: usize) -> u32 {
    ret (u32(adrs[word * 4usize]) << 24u32) | (u32(adrs[word * 4usize + 1usize]) << 16u32) | (u32(adrs[word * 4usize + 2usize]) << 8u32) | u32(adrs[word * 4usize + 3usize])
}

// setType: the type word and a clear of the four words after it.
fn xmss_adrs_type(adrs: []u8, kind: u32) {
    xmss_adrs_set(adrs, 3usize, kind)
    var word = 4usize
    while word < 8usize {
        xmss_adrs_set(adrs, word, 0u32)
        word += 1usize
    }
}

// Algorithm 2 in place: `steps` applications of F from hash address `start`.
fn xmss_chain(x: []u8, start: usize, steps: usize, adrs: []u8, seed: []const u8) {
    var j = start
    while j < start + steps {
        xmss_adrs_set(adrs, 6usize, u32(j))
        xmss_adrs_set(adrs, 7usize, 0u32)
        let key = xmss_hash(3u8, seed, adrs)
        xmss_adrs_set(adrs, 7usize, 1u32)
        let mask = xmss_hash(3u8, seed, adrs)
        var i = 0usize
        while i < 32usize {
            x[i] = x[i] ^ mask[i]
            i += 1usize
        }
        let next_x = xmss_hash(0u8, key[0..], x)
        i = 0usize
        while i < 32usize {
            x[i] = next_x[i]
            i += 1usize
        }
        j += 1usize
    }
}

// The 67 WOTS+ secret key elements of one leaf (adrs already of type 0 with the OTS address).
fn xmss_wots_sk(sk_seed: []const u8, seed: []const u8, adrs: []u8, out: []u8) {
    var m: [64]u8 = zero
    var i = 0usize
    while i < 32usize {
        m[i] = seed[i]
        i += 1usize
    }
    var chain = 0usize
    while chain < 67usize {
        xmss_adrs_set(adrs, 5usize, u32(chain))
        xmss_adrs_set(adrs, 6usize, 0u32)
        xmss_adrs_set(adrs, 7usize, 0u32)
        i = 0usize
        while i < 32usize {
            m[32usize + i] = adrs[i]
            i += 1usize
        }
        let element = xmss_hash(4u8, sk_seed, m[0..])
        i = 0usize
        while i < 32usize {
            out[chain * 32usize + i] = element[i]
            i += 1usize
        }
        chain += 1usize
    }
}

// base_w of the message and its checksum: 64 nibbles then 3 more from csum << 4.
fn xmss_digits(msg: []const u8) -> [67]u8 {
    var d: [67]u8 = zero
    var csum = 0u32
    var i = 0usize
    while i < 32usize {
        d[2usize * i] = msg[i] >> 4u32
        d[2usize * i + 1usize] = msg[i] & 15u8
        csum += 15u32 - u32(d[2usize * i]) + 15u32 - u32(d[2usize * i + 1usize])
        i += 1usize
    }
    csum = csum << 4u32
    d[64] = u8((csum >> 12u32) & 15u32)
    d[65] = u8((csum >> 8u32) & 15u32)
    d[66] = u8((csum >> 4u32) & 15u32)
    ret d
}

// Algorithm 7: H(KEY, (left ^ BM_0) || (right ^ BM_1)) with the three PRF calls.
fn xmss_rand_hash(left: []const u8, right: []const u8, seed: []const u8, adrs: []u8) -> [32]u8 {
    xmss_adrs_set(adrs, 7usize, 0u32)
    let key = xmss_hash(3u8, seed, adrs)
    xmss_adrs_set(adrs, 7usize, 1u32)
    let mask0 = xmss_hash(3u8, seed, adrs)
    xmss_adrs_set(adrs, 7usize, 2u32)
    let mask1 = xmss_hash(3u8, seed, adrs)
    var m: [64]u8 = zero
    var i = 0usize
    while i < 32usize {
        m[i] = left[i] ^ mask0[i]
        m[32usize + i] = right[i] ^ mask1[i]
        i += 1usize
    }
    ret xmss_hash(1u8, key[0..], m[0..])
}

// Algorithm 8 over the 67 public key elements in `pk`, which it consumes.
fn xmss_ltree(pk: []u8, seed: []const u8, adrs: []u8) -> [32]u8 {
    var count = 67usize
    var height = 0u32
    xmss_adrs_set(adrs, 5usize, 0u32)
    while count > 1usize {
        var i = 0usize
        while i < count / 2usize {
            xmss_adrs_set(adrs, 6usize, u32(i))
            let node = xmss_rand_hash(pk[2usize * i * 32usize..(2usize * i + 1usize) * 32usize], pk[(2usize * i + 1usize) * 32usize..(2usize * i + 2usize) * 32usize], seed, adrs)
            var b = 0usize
            while b < 32usize {
                pk[i * 32usize + b] = node[b]
                b += 1usize
            }
            i += 1usize
        }
        if count % 2usize == 1usize {
            var b = 0usize
            while b < 32usize {
                pk[(count / 2usize) * 32usize + b] = pk[(count - 1usize) * 32usize + b]
                b += 1usize
            }
        }
        count = (count + 1usize) / 2usize
        height += 1u32
        xmss_adrs_set(adrs, 5usize, height)
    }
    var out: [32]u8 = zero
    var b = 0usize
    while b < 32usize {
        out[b] = pk[b]
        b += 1usize
    }
    ret out
}

// One leaf: the WOTS+ public key of leaf `index` through its L-tree.
fn xmss_leaf(sk_seed: []const u8, seed: []const u8, index: u32) -> [32]u8 {
    var adrs: [32]u8 = zero
    xmss_adrs_type(adrs[0..], 0u32)
    xmss_adrs_set(adrs[0..], 4usize, index)
    var elements: [2144]u8 = zero
    xmss_wots_sk(sk_seed, seed, adrs[0..], elements[0..])
    var chain = 0usize
    while chain < 67usize {
        xmss_adrs_set(adrs[0..], 5usize, u32(chain))
        xmss_chain(elements[chain * 32usize..(chain + 1usize) * 32usize], 0usize, 15usize, adrs[0..], seed)
        chain += 1usize
    }
    xmss_adrs_type(adrs[0..], 1u32)
    xmss_adrs_set(adrs[0..], 4usize, index)
    ret xmss_ltree(elements[0..], seed, adrs[0..])
}

// Byte offset of node j at level t in the level-by-level layout (level 0 = leaves). Both the shift
// and the subtraction need a supported height and level: an unsupported one answers 0 (#529).
fn xmss_node_at(height: usize, level: usize, j: usize) -> usize {
    if !xmss_height_valid(height) || level > height { ret 0usize }
    ret ((2usize << u32(height)) - (2usize << u32(height - level)) + j) * 32usize
}

// Algorithm 10 without the OID: every node of the tree into `nodes`, the root in the key.
fn xmss_keygen(height: usize, sk_seed: [32]u8, sk_prf: [32]u8, pub_seed: [32]u8, nodes: []u8) -> (XmssSecretKey, err) {
    var sk: XmssSecretKey = zero
    let nodes_len = xmss_nodes_len(height)
    if nodes_len == 0usize { ret (sk, Invalid) }
    if nodes.len < nodes_len { ret (sk, TooSmall) }
    sk.height = height
    sk.sk_seed = sk_seed
    sk.sk_prf = sk_prf
    sk.pub_seed = pub_seed
    var i = 0usize
    while i < (1usize << u32(height)) {
        let leaf = xmss_leaf(sk_seed[0..], pub_seed[0..], u32(i))
        let at = xmss_node_at(height, 0usize, i)
        var b = 0usize
        while b < 32usize {
            nodes[at + b] = leaf[b]
            b += 1usize
        }
        i += 1usize
    }
    var level = 0usize
    var adrs: [32]u8 = zero
    xmss_adrs_type(adrs[0..], 2u32)
    while level < height {
        xmss_adrs_set(adrs[0..], 5usize, u32(level))
        var j = 0usize
        while j < (1usize << u32(height - level - 1usize)) {
            xmss_adrs_set(adrs[0..], 6usize, u32(j))
            let left = xmss_node_at(height, level, 2usize * j)
            let parent = xmss_rand_hash(nodes[left..left + 32usize], nodes[left + 32usize..left + 64usize], pub_seed[0..], adrs[0..])
            let at = xmss_node_at(height, level + 1usize, j)
            var b = 0usize
            while b < 32usize {
                nodes[at + b] = parent[b]
                b += 1usize
            }
            j += 1usize
        }
        level += 1usize
    }
    let root_at = xmss_node_at(height, height, 0usize)
    i = 0usize
    while i < 32usize {
        sk.root[i] = nodes[root_at + i]
        i += 1usize
    }
    ret (sk, ok)
}

fn xmss_public(sk: XmssSecretKey) -> XmssPublicKey {
    var pk: XmssPublicKey = zero
    pk.height = sk.height
    pk.root = sk.root
    pk.pub_seed = sk.pub_seed
    ret pk
}

// M' = H_msg(r || root || toByte(idx, 32), message).
fn xmss_message_digest(r: []const u8, root: []const u8, index: u32, message: []const u8) -> [32]u8 {
    var key: [96]u8 = zero
    var i = 0usize
    while i < 32usize {
        key[i] = r[i]
        key[32usize + i] = root[i]
        i += 1usize
    }
    xmss_adrs_set(key[64..96], 7usize, index)
    ret xmss_hash(2u8, key[0..], message)
}

// Algorithm 12: sig = idx (4) || r (32) || sig_ots (2144) || auth (32 h); advances sk.index.
fn xmss_sign(sk: *XmssSecretKey, nodes: []const u8, message: []const u8, sig: []u8) -> err {
    let height = sk.height
    let sig_len = xmss_sig_len(height)
    let nodes_len = xmss_nodes_len(height)
    if sig_len == 0usize || nodes_len == 0usize { ret Invalid }
    if sig.len < sig_len { ret TooSmall }
    if nodes.len < nodes_len { ret TooSmall }
    if usize(sk.index) >= (1usize << u32(height)) { ret Invalid }
    let index = sk.index
    sk.index += 1u32
    var index_bytes: [32]u8 = zero
    xmss_adrs_set(index_bytes[0..], 7usize, index)
    let r = xmss_hash(3u8, sk.sk_prf[0..], index_bytes[0..])
    let digest = xmss_message_digest(r[0..], sk.root[0..], index, message)
    xmss_adrs_set(sig[0..4], 0usize, index)
    var i = 0usize
    while i < 32usize {
        sig[4usize + i] = r[i]
        i += 1usize
    }
    var adrs: [32]u8 = zero
    xmss_adrs_type(adrs[0..], 0u32)
    xmss_adrs_set(adrs[0..], 4usize, index)
    xmss_wots_sk(sk.sk_seed[0..], sk.pub_seed[0..], adrs[0..], sig[36..2180])
    let digits = xmss_digits(digest[0..])
    var chain = 0usize
    while chain < 67usize {
        xmss_adrs_set(adrs[0..], 5usize, u32(chain))
        xmss_chain(sig[36usize + chain * 32usize..36usize + (chain + 1usize) * 32usize], 0usize, usize(digits[chain]), adrs[0..], sk.pub_seed[0..])
        chain += 1usize
    }
    var k = 0usize
    while k < height {
        let at = xmss_node_at(height, k, (usize(index) >> u32(k)) ^ 1usize)
        var b = 0usize
        while b < 32usize {
            sig[2180usize + k * 32usize + b] = nodes[at + b]
            b += 1usize
        }
        k += 1usize
    }
    ret ok
}

// Algorithm 14: the WOTS+ public key from the signature, its L-tree, then the root path.
fn xmss_verify(pk: XmssPublicKey, message: []const u8, sig: []const u8) -> bool {
    let height = pk.height
    let sig_len = xmss_sig_len(height)
    if sig_len == 0usize || sig.len < sig_len { ret false }
    let index = xmss_adrs_get(sig, 0usize)
    if usize(index) >= (1usize << u32(height)) { ret false }
    let digest = xmss_message_digest(sig[4..36], pk.root[0..], index, message)
    let digits = xmss_digits(digest[0..])
    var adrs: [32]u8 = zero
    xmss_adrs_type(adrs[0..], 0u32)
    xmss_adrs_set(adrs[0..], 4usize, index)
    var elements: [2144]u8 = zero
    var i = 0usize
    while i < 2144usize {
        elements[i] = sig[36usize + i]
        i += 1usize
    }
    var chain = 0usize
    while chain < 67usize {
        xmss_adrs_set(adrs[0..], 5usize, u32(chain))
        xmss_chain(elements[chain * 32usize..(chain + 1usize) * 32usize], usize(digits[chain]), 15usize - usize(digits[chain]), adrs[0..], pk.pub_seed[0..])
        chain += 1usize
    }
    xmss_adrs_type(adrs[0..], 1u32)
    xmss_adrs_set(adrs[0..], 4usize, index)
    var node = xmss_ltree(elements[0..], pk.pub_seed[0..], adrs[0..])
    xmss_adrs_type(adrs[0..], 2u32)
    var tree_index = index
    var k = 0usize
    while k < height {
        xmss_adrs_set(adrs[0..], 5usize, u32(k))
        let auth = sig[2180usize + k * 32usize..2180usize + (k + 1usize) * 32usize]
        if ((index >> u32(k)) & 1u32) == 0u32 {
            tree_index = tree_index / 2u32
            xmss_adrs_set(adrs[0..], 6usize, tree_index)
            node = xmss_rand_hash(node[0..], auth, pk.pub_seed[0..], adrs[0..])
        } else {
            tree_index = (tree_index - 1u32) / 2u32
            xmss_adrs_set(adrs[0..], 6usize, tree_index)
            node = xmss_rand_hash(auth, node[0..], pk.pub_seed[0..], adrs[0..])
        }
        k += 1usize
    }
    ret hash.equal_constant_time(node[0..], pk.root[0..])
}

// One full round at the given height: keygen, one signature at index 0, verify.
fn xmss(height: usize, sk_seed: [32]u8, sk_prf: [32]u8, pub_seed: [32]u8, nodes: []u8, message: []const u8, sig: []u8) -> (bool, err) {
    let (sk_value, keygen_error) = xmss_keygen(height, sk_seed, sk_prf, pub_seed, nodes)
    if keygen_error != ok { ret (false, keygen_error) }
    var sk = sk_value
    let sign_error = xmss_sign(&sk, nodes, message, sig)
    if sign_error != ok { ret (false, sign_error) }
    ret (xmss_verify(xmss_public(sk), message, sig), ok)
}
