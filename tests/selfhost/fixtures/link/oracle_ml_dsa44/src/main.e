// ML-DSA-44 (FIPS 204) against the NIST ACVP vectors: `tests/oracle/ml_dsa44_acvp.json` holds
// the 25 ML-DSA-44 keyGen cases (seed -> pk, sk), the 15 sigGen cases of the deterministic
// external pure group (sk, message, context -> signature) and the 15 of the randomized external
// pure group (sk, message, context, rnd -> signature), from ACVP-Server
// `gen-val/json-files/ML-DSA-{keyGen,sigGen}-FIPS204`. Each expected answer is compared byte for
// byte through SHA-256, so a signature that differs in one bit fails. Every keyGen case also
// signs a message seeded from its own seed and verifies it, both deterministically and with
// caller randomness, and the refusals are checked: a flipped signature bit, a changed message
// and a changed context must not verify.
use e.crypto.hash as hash
use e.crypto.sign as sign
use e.io
use e.mem
use e.os
use e.str
use e.test.oracle as oracle

fn same(a: []const u8, b: []const u8) -> bool {
    if a.len != b.len { ret false }
    var i = 0usize
    while i < a.len {
        if a[i] != b[i] { ret false }
        i += 1usize
    }
    ret true
}

fn nibble(c: u8) -> u8 {
    if c >= 97u8 { ret c - 87u8 }
    if c >= 65u8 { ret c - 55u8 }
    ret c - 48u8
}

fn unhex(a: *mem.Arena, h: str) -> []u8 {
    let (out, e) = mem.alloc[u8](a, h.len / 2usize + 1usize)
    if e != ok { os.exit(90i32) }
    var i = 0usize
    while i + 1usize < h.len {
        out[i / 2usize] = (nibble(h[i]) << 4u8) | nibble(h[i + 1usize])
        i += 2usize
    }
    ret out[0usize..h.len / 2usize]
}

// One seeded round trip: sign with the key from `seed`, verify, then force each refusal.
fn roundtrip(a: *mem.Arena, seed: [32]u8, pk: []const u8, sk: []const u8) -> bool {
    let (message, e) = mem.alloc[u8](a, 300usize)
    if e != ok { ret false }
    var i = 0usize
    while i < 17usize {
        message[i] = seed[i]
        i += 1usize
    }
    while i < 300usize {
        message[i] = u8((i * 7usize + usize(seed[0])) & 255usize)
        i += 1usize
    }
    let (ctx, ce) = mem.alloc[u8](a, 255usize)
    if ce != ok { ret false }
    i = 0usize
    while i < 255usize {
        ctx[i] = u8((255usize - i) & 255usize)
        i += 1usize
    }
    var sig: [2420]u8 = zero
    if sign.ml_dsa_sign(sk, message[0..0], "", sig[0..]) != ok { ret false }
    if !sign.ml_dsa_verify(pk, message[0..0], "", sig[0..]) { ret false }
    if sign.ml_dsa_sign(sk, message[0..177], ctx[0..], sig[0..]) != ok { ret false }
    if !sign.ml_dsa_verify(pk, message[0..177], ctx[0..], sig[0..]) { ret false }
    var again: [2420]u8 = zero
    if sign.ml_dsa_sign(sk, message[0..177], ctx[0..], again[0..]) != ok { ret false }
    if !same(sig[0..], again[0..]) { ret false }
    var rnd: [32]u8 = zero
    i = 0usize
    while i < 32usize {
        rnd[i] = seed[i]
        i += 1usize
    }
    if sign.ml_dsa_sign_with_rnd(sk, message[0..177], ctx[0..], rnd, again[0..]) != ok { ret false }
    if !sign.ml_dsa_verify(pk, message[0..177], ctx[0..], again[0..]) { ret false }
    if same(sig[0..], again[0..]) { ret false }
    var no_rnd: [32]u8 = zero
    if sign.ml_dsa_sign_with_rnd(sk, message[0..177], ctx[0..], no_rnd, again[0..]) != ok { ret false }
    if !same(sig[0..], again[0..]) { ret false }
    sig[17] = sig[17] ^ 1u8
    if sign.ml_dsa_verify(pk, message[0..177], ctx[0..], sig[0..]) { ret false }
    sig[17] = sig[17] ^ 1u8
    if sign.ml_dsa_verify(pk, message[0..178], ctx[0..], sig[0..]) { ret false }
    if sign.ml_dsa_verify(pk, message[0..177], ctx[0..254], sig[0..]) { ret false }
    ret true
}

fn run_case(a: *mem.Arena, c: *const oracle.Case) -> bool {
    if str.eq(c.name, "keygen") {
        let seed = unhex(a, c.inputs[0])
        if seed.len != 32usize { ret false }
        var seed_array: [32]u8 = zero
        var i = 0usize
        while i < 32usize {
            seed_array[i] = seed[i]
            i += 1usize
        }
        var pk: [1312]u8 = zero
        var sk: [2560]u8 = zero
        if sign.ml_dsa_keygen(seed_array, pk[0..], sk[0..]) != ok { ret false }
        var got: [64]u8 = zero
        let h_pk = hash.sha256(pk[0..])
        let h_sk = hash.sha256(sk[0..])
        i = 0usize
        while i < 32usize {
            got[i] = h_pk[i]
            got[32usize + i] = h_sk[i]
            i += 1usize
        }
        let want = unhex(a, c.text)
        if !same(got[0..], want) { ret false }
        if !roundtrip(a, seed_array, pk[0..], sk[0..]) { ret false }
        ret true
    }
    if str.eq(c.name, "siggen") {
        let sk = unhex(a, c.inputs[0])
        let message = unhex(a, c.inputs[1])
        let ctx = unhex(a, c.inputs[2])
        if sk.len != 2560usize { ret false }
        var sig: [2420]u8 = zero
        if sign.ml_dsa_sign(sk, message, ctx, sig[0..]) != ok { ret false }
        let got = hash.sha256(sig[0..])
        let want = unhex(a, c.text)
        if !same(got[0..], want) { ret false }
        ret true
    }
    if str.eq(c.name, "siggen_rnd") {
        let sk = unhex(a, c.inputs[0])
        let message = unhex(a, c.inputs[1])
        let ctx = unhex(a, c.inputs[2])
        let rnd = unhex(a, c.inputs[3])
        if sk.len != 2560usize || rnd.len != 32usize { ret false }
        var rnd_array: [32]u8 = zero
        var i = 0usize
        while i < 32usize {
            rnd_array[i] = rnd[i]
            i += 1usize
        }
        var sig: [2420]u8 = zero
        if sign.ml_dsa_sign_with_rnd(sk, message, ctx, rnd_array, sig[0..]) != ok { ret false }
        let got = hash.sha256(sig[0..])
        let want = unhex(a, c.text)
        if !same(got[0..], want) { ret false }
        ret true
    }
    ret false
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (golden, load_error) = oracle.load(a, "tests/oracle/ml_dsa44_acvp.json")
    if load_error != ok { os.exit(80i32) }
    let (first, last) = oracle.slice(args, golden.cases.len)
    var at = first
    while at < last {
        let mark = mem.mark(a)
        if !run_case(a, &golden.cases[at]) {
            let shown = io.print(golden.cases[at].name)
            os.exit(81i32)
        }
        mem.reset(a, mark)
        at += 1usize
    }
    let shown = io.print("ml dsa44 acvp ok\n")
    ret ok
}
