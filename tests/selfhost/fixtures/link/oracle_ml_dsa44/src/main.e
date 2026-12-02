// ML-DSA-44, ML-DSA-65 and ML-DSA-87 (FIPS 204) against `tests/oracle/ml_dsa_acvp.json`: the
// 75 keyGen cases (seed -> pk, sk), the 45 deterministic external pure sigGen cases
// (sk, message, context -> signature) and the 45 randomized external pure cases
// (sk, message, context, rnd -> signature) of ACVP-Server
// `gen-val/json-files/ML-DSA-{keyGen,sigGen}-FIPS204`, for all three parameter sets. pk, sk and
// signatures are compared byte for byte through SHA-256, so a difference in one byte fails.
// Each parameter set also round-trips a seeded message, checks that rnd = 0 reproduces the
// deterministic signature and another rnd does not, and refuses a flipped bit, a changed
// message and a changed context.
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

fn parse_set(s: str) -> usize {
    let (value, e) = str.parse_u64(s)
    if e != ok { os.exit(91i32) }
    ret usize(value)
}

// One seeded round trip at `set`: sign with the key from `seed`, verify, then force each refusal.
fn roundtrip(a: *mem.Arena, set: usize, seed: [32]u8) -> bool {
    let (message, e) = mem.alloc[u8](a, 300usize)
    if e != ok { ret false }
    var i = 0usize
    while i < 17usize {
        message[i] = seed[i]
        i += 1usize
    }
    while i < 300usize {
        message[i] = u8((i * 7usize + usize(seed[0]) + set) & 255usize)
        i += 1usize
    }
    let (ctx, ce) = mem.alloc[u8](a, 255usize)
    if ce != ok { ret false }
    i = 0usize
    while i < 255usize {
        ctx[i] = u8((255usize - i) & 255usize)
        i += 1usize
    }
    var pk: [2592]u8 = zero
    var sk: [4896]u8 = zero
    if sign.ml_dsa_keygen_set(set, seed, pk[0..], sk[0..]) != ok { ret false }
    let pk_len = sign.ml_dsa_pk_len_set(set)
    let sk_len = sign.ml_dsa_sk_len_set(set)
    var sig: [4627]u8 = zero
    if sign.ml_dsa_sign_with_rnd_set(set, sk[0..sk_len], message[0..0], "", zero_rnd(), sig[0..]) != ok { ret false }
    if !sign.ml_dsa_verify_set(set, pk[0..pk_len], message[0..0], "", sig[0..]) { ret false }
    if sign.ml_dsa_sign_with_rnd_set(set, sk[0..sk_len], message[0..177], ctx[0..], zero_rnd(), sig[0..]) != ok { ret false }
    if !sign.ml_dsa_verify_set(set, pk[0..pk_len], message[0..177], ctx[0..], sig[0..]) { ret false }
    var again: [4627]u8 = zero
    if sign.ml_dsa_sign_with_rnd_set(set, sk[0..sk_len], message[0..177], ctx[0..], zero_rnd(), again[0..]) != ok { ret false }
    if !same(sig[0..], again[0..]) { ret false }
    var rnd: [32]u8 = zero
    i = 0usize
    while i < 32usize {
        rnd[i] = seed[i]
        i += 1usize
    }
    if sign.ml_dsa_sign_with_rnd_set(set, sk[0..sk_len], message[0..177], ctx[0..], rnd, again[0..]) != ok { ret false }
    if !sign.ml_dsa_verify_set(set, pk[0..pk_len], message[0..177], ctx[0..], again[0..]) { ret false }
    if same(sig[0..], again[0..]) { ret false }
    sig[17] = sig[17] ^ 1u8
    if sign.ml_dsa_verify_set(set, pk[0..pk_len], message[0..177], ctx[0..], sig[0..]) { ret false }
    sig[17] = sig[17] ^ 1u8
    if sign.ml_dsa_verify_set(set, pk[0..pk_len], message[0..178], ctx[0..], sig[0..]) { ret false }
    if sign.ml_dsa_verify_set(set, pk[0..pk_len], message[0..177], ctx[0..254], sig[0..]) { ret false }
    ret true
}

fn zero_rnd() -> [32]u8 {
    var rnd: [32]u8 = zero
    ret rnd
}

fn run_case(a: *mem.Arena, c: *const oracle.Case) -> bool {
    let set = parse_set(c.inputs[0])
    if str.eq(c.name, "keygen") {
        let seed = unhex(a, c.inputs[1])
        if seed.len != 32usize { ret false }
        var seed_array: [32]u8 = zero
        var i = 0usize
        while i < 32usize {
            seed_array[i] = seed[i]
            i += 1usize
        }
        var pk: [2592]u8 = zero
        var sk: [4896]u8 = zero
        if sign.ml_dsa_keygen_set(set, seed_array, pk[0..], sk[0..]) != ok { ret false }
        let pk_len = sign.ml_dsa_pk_len_set(set)
        let sk_len = sign.ml_dsa_sk_len_set(set)
        var got: [64]u8 = zero
        let h_pk = hash.sha256(pk[0..pk_len])
        let h_sk = hash.sha256(sk[0..sk_len])
        i = 0usize
        while i < 32usize {
            got[i] = h_pk[i]
            got[32usize + i] = h_sk[i]
            i += 1usize
        }
        ret same(got[0..], unhex(a, c.text))
    }
    if str.eq(c.name, "siggen") {
        let sk = unhex(a, c.inputs[1])
        let message = unhex(a, c.inputs[2])
        let ctx = unhex(a, c.inputs[3])
        if sk.len != sign.ml_dsa_sk_len_set(set) { ret false }
        var sig: [4627]u8 = zero
        if sign.ml_dsa_sign_with_rnd_set(set, sk, message, ctx, zero_rnd(), sig[0..]) != ok { ret false }
        let sig_len = sign.ml_dsa_sig_len_set(set)
        let got = hash.sha256(sig[0..sig_len])
        ret same(got[0..], unhex(a, c.text))
    }
    if str.eq(c.name, "siggen_rnd") {
        let sk = unhex(a, c.inputs[1])
        let message = unhex(a, c.inputs[2])
        let ctx = unhex(a, c.inputs[3])
        let rnd = unhex(a, c.inputs[4])
        if sk.len != sign.ml_dsa_sk_len_set(set) || rnd.len != 32usize { ret false }
        var rnd_array: [32]u8 = zero
        var i = 0usize
        while i < 32usize {
            rnd_array[i] = rnd[i]
            i += 1usize
        }
        var sig: [4627]u8 = zero
        if sign.ml_dsa_sign_with_rnd_set(set, sk, message, ctx, rnd_array, sig[0..]) != ok { ret false }
        let sig_len = sign.ml_dsa_sig_len_set(set)
        let got = hash.sha256(sig[0..sig_len])
        ret same(got[0..], unhex(a, c.text))
    }
    ret false
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (golden, load_error) = oracle.load(a, "tests/oracle/ml_dsa_acvp.json")
    if load_error != ok { os.exit(80i32) }
    let sets: [3]usize = [3]usize{ 2, 3, 5 }
    var i = 0usize
    var at = 0usize
    while i < 3usize {
        var seed: [32]u8 = zero
        at = 0usize
        while at < 32usize {
            seed[at] = u8((at * 13usize + sets[i] * 7usize) & 255usize)
            at += 1usize
        }
        if !roundtrip(a, sets[i], seed) { os.exit(82i32) }
        i += 1usize
    }
    let (first, last) = oracle.slice(args, golden.cases.len)
    at = first
    while at < last {
        let mark = mem.mark(a)
        if !run_case(a, &golden.cases[at]) {
            let _ = io.print(golden.cases[at].name)
            os.exit(84i32)
        }
        mem.reset(a, mark)
        at += 1usize
    }
    let _ = io.print("ml dsa acvp ok\n")
    ret ok
}
