// ML-KEM-512, -768 and -1024 (FIPS 203) against `tests/oracle/ml_kem_acvp.json`: the 75
// keyGen cases (d, z -> ek, dk), the 75 encapsulation cases (ek, m -> c, k), the 30
// decapsulation cases (dk, c -> k) and the 60 key-check cases of ACVP-Server
// `ML-KEM-keyGen-FIPS203` and `ML-KEM-encapDecap-FIPS203`, for every parameter set. ek, dk and
// c are compared by SHA-256, so a difference in one byte fails. Each parameter set also
// round-trips a seeded (d, z, m), checks its key sizes and both key checks, and refuses a
// ciphertext whose decapsulation falls to the implicit-rejection key and a decapsulation key
// whose stored hash was changed.
use e.crypto.hash as hash
use e.crypto.kx as kx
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

fn parse_k(s: str) -> usize {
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

fn roundtrip(a: *mem.Arena, k: usize) -> bool {
    var d: [32]u8 = zero
    var z: [32]u8 = zero
    var m: [32]u8 = zero
    var i = 0usize
    while i < 32usize {
        d[i] = u8((i * 3usize + k) & 255usize)
        z[i] = u8((i * 5usize + 7usize + k) & 255usize)
        m[i] = u8((i * 11usize + 13usize) & 255usize)
        i += 1usize
    }
    var ek: [1600]u8 = zero
    var dk: [3200]u8 = zero
    var c: [1600]u8 = zero
    let (sent, received, e) = kx.ml_kem_k(k, d, z, m, ek[0..], dk[0..], c[0..])
    if e != ok || !same(sent[0..], received[0..]) { ret false }
    let ek_len = kx.ml_kem_ek_len_k(k)
    let dk_len = kx.ml_kem_dk_len_k(k)
    let ct_len = kx.ml_kem_ct_len_k(k)
    var expected_du = 10usize
    var expected_dv = 4usize
    if k == 4usize {
        expected_du = 11usize
        expected_dv = 5usize
    }
    if ek_len != 384usize * k + 32usize || dk_len != 768usize * k + 96usize || ct_len != 32usize * (expected_du * k + expected_dv) { ret false }
    if !kx.ml_kem_encapsulation_key_check(k, ek[0..ek_len]) { ret false }
    if !kx.ml_kem_decapsulation_key_check(k, dk[0..dk_len]) { ret false }
    c[0] = c[0] ^ 1u8
    let (rejected, reject_error) = kx.ml_kem_decaps_k(k, dk[0..dk_len], c[0..ct_len])
    if reject_error != ok || same(rejected[0..], sent[0..]) { ret false }
    c[0] = c[0] ^ 1u8
    dk[384usize * k + ek_len] = dk[384usize * k + ek_len] ^ 1u8
    if kx.ml_kem_decapsulation_key_check(k, dk[0..dk_len]) { ret false }
    let (_, bad_error) = kx.ml_kem_decaps_k(k, dk[0..dk_len], c[0..ct_len])
    ret bad_error == kx.InvalidKey
}

fn run_case(a: *mem.Arena, c: *const oracle.Case) -> bool {
    let k = parse_k(c.inputs[0])
    if str.eq(c.name, "keygen") {
        let d = bytes32(a, c.inputs[1])
        let z = bytes32(a, c.inputs[2])
        var ek: [1600]u8 = zero
        var dk: [3200]u8 = zero
        if kx.ml_kem_keygen_k(k, d, z, ek[0..], dk[0..]) != ok { ret false }
        let ek_len = kx.ml_kem_ek_len_k(k)
        let dk_len = kx.ml_kem_dk_len_k(k)
        var got: [64]u8 = zero
        let h_ek = hash.sha256(ek[0..ek_len])
        let h_dk = hash.sha256(dk[0..dk_len])
        var i = 0usize
        while i < 32usize {
            got[i] = h_ek[i]
            got[32usize + i] = h_dk[i]
            i += 1usize
        }
        ret same(got[0..], unhex(a, c.text))
    }
    if str.eq(c.name, "encaps") {
        let ek = unhex(a, c.inputs[1])
        let m = bytes32(a, c.inputs[2])
        var ct: [1600]u8 = zero
        let (key, e) = kx.ml_kem_encaps_k(k, ek, m, ct[0..])
        if e != ok { ret false }
        var got: [64]u8 = zero
        let h_ct = hash.sha256(ct[0..kx.ml_kem_ct_len_k(k)])
        var i = 0usize
        while i < 32usize {
            got[i] = h_ct[i]
            got[32usize + i] = key[i]
            i += 1usize
        }
        ret same(got[0..], unhex(a, c.text))
    }
    if str.eq(c.name, "decaps") {
        let dk = unhex(a, c.inputs[1])
        let ct = unhex(a, c.inputs[2])
        let (key, e) = kx.ml_kem_decaps_k(k, dk, ct)
        if e != ok { ret false }
        ret same(key[0..], unhex(a, c.text))
    }
    if str.eq(c.name, "ek_check") {
        let ek = unhex(a, c.inputs[1])
        let valid = kx.ml_kem_encapsulation_key_check(k, ek)
        if str.eq(c.text, "valid") { ret valid }
        ret !valid
    }
    if str.eq(c.name, "dk_check") {
        let dk = unhex(a, c.inputs[1])
        let valid = kx.ml_kem_decapsulation_key_check(k, dk)
        if str.eq(c.text, "valid") { ret valid }
        ret !valid
    }
    ret false
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (golden, load_error) = oracle.load(a, "tests/oracle/ml_kem_acvp.json")
    if load_error != ok { os.exit(80i32) }
    if kx.ml_kem_ek_len_k(1usize) != 0usize || kx.ml_kem_ek_len_k(5usize) != 0usize { os.exit(81i32) }
    if kx.ml_kem_ek_len() != 1184usize || kx.ml_kem_dk_len() != 2400usize || kx.ml_kem_ct_len() != 1088usize { os.exit(82i32) }
    var k = 2usize
    while k <= 4usize {
        if !roundtrip(a, k) { os.exit(83i32) }
        k += 1usize
    }
    let (first, last) = oracle.slice(args, golden.cases.len)
    var at = first
    while at < last {
        let mark = mem.mark(a)
        if !run_case(a, &golden.cases[at]) {
            let _ = io.print(golden.cases[at].name)
            os.exit(84i32)
        }
        mem.reset(a, mark)
        at += 1usize
    }
    let _ = io.print("ml kem acvp ok\n")
    ret ok
}
