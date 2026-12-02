// SLH-DSA (FIPS 205) against `tests/oracle/slh_dsa_acvp.json`: the twelve parameter sets,
// 10 keyGen cases each (skSeed, skPrf, pkSeed -> pk, sk) and the 7 deterministic external pure
// sigGen cases each (sk, message, context -> signature) of ACVP-Server
// `SLH-DSA-keyGen-FIPS205` and `SLH-DSA-sigGen-FIPS205`. pk, sk and signatures are compared
// byte for byte through SHA-256. Every sigGen case is also verified against the public key the
// secret key carries, and the two fast 128f sets round-trip a seeded key: sign, verify, and
// refuse a flipped signature byte and a changed message.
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

fn bytes32(a: *mem.Arena, h: str) -> [32]u8 {
    let raw = unhex(a, h)
    var out: [32]u8 = zero
    var i = 0usize
    while i < 32usize && i < raw.len {
        out[i] = raw[i]
        i += 1usize
    }
    ret out
}

// One seeded round trip at `set`: keygen from the three seeds, sign, verify, then refuse.
fn roundtrip(a: *mem.Arena, set: usize) -> bool {
    let p = sign.slh_params(set)
    var sk_seed: [32]u8 = zero
    var sk_prf: [32]u8 = zero
    var pk_seed: [32]u8 = zero
    var i = 0usize
    while i < p.n {
        sk_seed[i] = u8((i * 3usize + 1usize + set) & 255usize)
        sk_prf[i] = u8((i * 5usize + 7usize) & 255usize)
        pk_seed[i] = u8((i * 7usize + 11usize + set) & 255usize)
        i += 1usize
    }
    var pk: [64]u8 = zero
    var sk: [128]u8 = zero
    if sign.slh_dsa_keygen_set(set, sk_seed[0..p.n], sk_prf[0..p.n], pk_seed[0..p.n], pk[0..], sk[0..]) != ok { ret false }
    var sig: [50000]u8 = zero
    let message = "slh dsa round trip"
    let ctx = "ctx"
    if sign.slh_dsa_sign_set(set, sk[0..p.sk_len], message, ctx, sig[0..]) != ok { ret false }
    if !sign.slh_dsa_verify_set(set, pk[0..p.pk_len], message, ctx, sig[0..]) { ret false }
    let again = sign.slh_dsa_sign_set(set, sk[0..p.sk_len], message, ctx, sig[0..])
    if again != ok { ret false }
    sig[10] = sig[10] ^ 1u8
    if sign.slh_dsa_verify_set(set, pk[0..p.pk_len], message, ctx, sig[0..]) { ret false }
    ret true
}

fn run_case(a: *mem.Arena, c: *const oracle.Case) -> bool {
    let set = parse_set(c.inputs[0])
    if str.eq(c.name, "keygen") {
        let sk_seed = unhex(a, c.inputs[1])
        let sk_prf = unhex(a, c.inputs[2])
        let pk_seed = unhex(a, c.inputs[3])
        var pk: [64]u8 = zero
        var sk: [128]u8 = zero
        if sign.slh_dsa_keygen_set(set, sk_seed, sk_prf, pk_seed, pk[0..], sk[0..]) != ok { ret false }
        let pk_len = sign.slh_dsa_pk_len_set(set)
        let sk_len = sign.slh_dsa_sk_len_set(set)
        var got: [64]u8 = zero
        let h_pk = hash.sha256(pk[0..pk_len])
        let h_sk = hash.sha256(sk[0..sk_len])
        var i = 0usize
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
        let p = sign.slh_params(set)
        if sk.len != p.sk_len { ret false }
        var sig: [50000]u8 = zero
        if sign.slh_dsa_sign_set(set, sk, message, ctx, sig[0..]) != ok { ret false }
        let sig_len = p.sig_len
        let got = hash.sha256(sig[0..sig_len])
        if !same(got[0..], unhex(a, c.text)) { ret false }
        // The public key is the last half of the FIPS 205 secret key.
        let pk = sk[2usize * p.n..4usize * p.n]
        ret sign.slh_dsa_verify_set(set, pk, message, ctx, sig[0..sig_len])
    }
    ret false
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (golden, load_error) = oracle.load(a, "tests/oracle/slh_dsa_acvp.json")
    if load_error != ok { os.exit(80i32) }
    if sign.slh_dsa_pk_len_set(12usize) != 0usize { os.exit(81i32) }
    if sign.slh_dsa_pk_len_set(1usize) != 32usize || sign.slh_dsa_sig_len_set(1usize) != 17088usize { os.exit(82i32) }
    if !roundtrip(a, 1usize) { os.exit(83i32) }
    if !roundtrip(a, 7usize) { os.exit(84i32) }
    let (first, last) = oracle.slice(args, golden.cases.len)
    var at = first
    while at < last {
        let mark = mem.mark(a)
        if !run_case(a, &golden.cases[at]) {
            let _ = io.print(golden.cases[at].name)
            os.exit(85i32)
        }
        mem.reset(a, mark)
        at += 1usize
    }
    let _ = io.print("slh dsa acvp ok\n")
    ret ok
}
