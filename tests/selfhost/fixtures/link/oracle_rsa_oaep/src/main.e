// RSAES-OAEP and RSAES-PKCS1-v1_5 (RFC 8017) and seeded RSA key generation against
// `tests/oracle/rsa_oaep.json`: the Wycheproof decryption vectors of
// `rsa_oaep_2048_sha256_mgf1sha256_test.json` and `rsa_pkcs1_2048_test.json` (valid and
// invalid, the invalid ones must answer `Invalid`), RFC 8017 ciphertexts computed by
// `scripts/rsa_fixture.py` for the encrypt paths, and one OAEP ciphertext from Python's
// `cryptography` under the key `rsa_keygen` emits for a fixed seed. The key generation check
// is structural on top of that: n = p*q has exactly 2048 bits, e = 65537 and e*d = 1 mod
// lcm(p-1, q-1), and the generated key round-trips OAEP and PKCS#1 v1.5 with its refusals.
use e.algo.bignum as bignum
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

fn keygen_seed() -> [32]u8 {
    var seed: [32]u8 = zero
    var i = 0usize
    while i < 32usize {
        seed[i] = u8((i * 11usize + 3usize) & 255usize)
        i += 1usize
    }
    ret seed
}

// n = p*q, e = 65537, e*d = 1 mod lcm(p-1, q-1), p and q distinct and 1024 bits each.
fn key_shape_ok(a: *mem.Arena, key: sign.RsaKey) -> bool {
    if key.n.len != 256usize || key.p.len != 128usize || key.q.len != 128usize { ret false }
    if key.e[0] != 1u8 || key.e[1] != 0u8 || key.e[2] != 1u8 { ret false }
    if same(key.p, key.q) { ret false }
    let (one, one_error) = bignum.int_from_i64(a, 1i64)
    if one_error != ok { ret false }
    let (n_int, n_error) = bignum.int_from_bytes_be(a, key.n)
    let (p_int, p_error) = bignum.int_from_bytes_be(a, key.p)
    let (q_int, q_error) = bignum.int_from_bytes_be(a, key.q)
    if n_error != ok || p_error != ok || q_error != ok { ret false }
    let (product, product_error) = bignum.int_mul(a, p_int, q_int)
    if product_error != ok || bignum.int_cmp(product, n_int) != 0i32 { ret false }
    let (p_minus_one, pe) = bignum.int_sub(a, p_int, one)
    let (q_minus_one, qe) = bignum.int_sub(a, q_int, one)
    if pe != ok || qe != ok { ret false }
    let (g, ge) = bignum.int_gcd(a, p_minus_one, q_minus_one)
    let (both, be) = bignum.int_mul(a, p_minus_one, q_minus_one)
    if ge != ok || be != ok { ret false }
    let (lambda, remainder, le) = bignum.int_divmod(a, both, g)
    if le != ok || bignum.int_bits(remainder) != 0usize { ret false }
    let (e_int, ee) = bignum.int_from_i64(a, 65537i64)
    let (d_int, de) = bignum.int_from_bytes_be(a, key.d)
    if ee != ok || de != ok { ret false }
    let (ed, me) = bignum.int_mul(a, e_int, d_int)
    if me != ok { ret false }
    let (_, rest, re) = bignum.int_divmod(a, ed, lambda)
    ret re == ok && bignum.int_cmp(rest, one) == 0i32
}

fn round_trip(a: *mem.Arena, key: sign.RsaKey) -> bool {
    let seed: [32]u8 = [32]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32 }
    let message = "rsa oaep and pkcs1 round trip"
    let oaep = sign.rsa_oaep_sha256()
    var ciphertext: [512]u8 = zero
    var plain: [512]u8 = zero
    let (ct_len, enc_error) = sign.rsa_oaep_encrypt(a, key.n, key.e[0..], "ctx", message, seed[0..], oaep, ciphertext[0..])
    if enc_error != ok { ret false }
    let (pt_len, dec_error) = sign.rsa_oaep_decrypt(a, key.n, key.d, "ctx", ciphertext[0..ct_len], oaep, plain[0..])
    if dec_error != ok || !str.eq(plain[0..pt_len], message) { ret false }
    ciphertext[0] = ciphertext[0] ^ 1u8
    let (_, bad_oaep) = sign.rsa_oaep_decrypt(a, key.n, key.d, "ctx", ciphertext[0..ct_len], oaep, plain[0..])
    if bad_oaep != sign.Invalid { ret false }
    ciphertext[0] = ciphertext[0] ^ 1u8
    let (_, wrong_label) = sign.rsa_oaep_decrypt(a, key.n, key.d, "other", ciphertext[0..ct_len], oaep, plain[0..])
    if wrong_label != sign.Invalid { ret false }
    let (pk_len, pk_error) = sign.rsa_pkcs1v15_encrypt(a, key.n, key.e[0..], message, seed, ciphertext[0..])
    if pk_error != ok { ret false }
    let (pd_len, pd_error) = sign.rsa_pkcs1v15_decrypt(a, key.n, key.d, ciphertext[0..pk_len], plain[0..])
    if pd_error != ok || !str.eq(plain[0..pd_len], message) { ret false }
    ciphertext[5] = ciphertext[5] ^ 1u8
    let (_, bad_pkcs1) = sign.rsa_pkcs1v15_decrypt(a, key.n, key.d, ciphertext[0..pk_len], plain[0..])
    ret bad_pkcs1 == sign.Invalid
}

fn parse_id(s: str) -> u16 {
    let (value, e) = str.parse_u64(s)
    if e != ok { os.exit(92i32) }
    ret u16(value)
}

fn decrypt_case(a: *mem.Arena, c: *const oracle.Case, oaep: bool) -> bool {
    var at = 0usize
    var oaep_config = sign.rsa_oaep_sha256()
    if oaep {
        let hash_id = parse_id(c.inputs[0])
        let mgf_hash_id = parse_id(c.inputs[1])
        oaep_config = sign.RsaOaep { hash_id: hash_id, mgf_hash_id: mgf_hash_id }
        at = 2usize
    }
    let n = unhex(a, c.inputs[at])
    let d = unhex(a, c.inputs[at + 1usize])
    var label: []const u8 = ""
    var ciphertext: []const u8 = zero
    if oaep {
        label = unhex(a, c.inputs[at + 2usize])
        ciphertext = unhex(a, c.inputs[at + 3usize])
    } else {
        ciphertext = unhex(a, c.inputs[at + 2usize])
    }
    var plain: [512]u8 = zero
    if str.eq(c.text, "invalid") {
        if oaep {
            let (_, failure) = sign.rsa_oaep_decrypt(a, n, d, label, ciphertext, oaep_config, plain[0..])
            ret failure == sign.Invalid
        }
        let (_, pk) = sign.rsa_pkcs1v15_decrypt(a, n, d, ciphertext, plain[0..])
        ret pk == sign.Invalid
    }
    let want = unhex(a, c.text)
    if oaep {
        let (len, failure) = sign.rsa_oaep_decrypt(a, n, d, label, ciphertext, oaep_config, plain[0..])
        ret failure == ok && same(plain[0..len], want)
    }
    let (len, pk) = sign.rsa_pkcs1v15_decrypt(a, n, d, ciphertext, plain[0..])
    ret pk == ok && same(plain[0..len], want)
}

fn encrypt_case(a: *mem.Arena, c: *const oracle.Case, oaep: bool) -> bool {
    var at = 0usize
    var oaep_config = sign.rsa_oaep_sha256()
    if oaep {
        let hash_id = parse_id(c.inputs[0])
        let mgf_hash_id = parse_id(c.inputs[1])
        oaep_config = sign.RsaOaep { hash_id: hash_id, mgf_hash_id: mgf_hash_id }
        at = 2usize
    }
    let n = unhex(a, c.inputs[at])
    let e = unhex(a, c.inputs[at + 1usize])
    let want = unhex(a, c.text)
    var ciphertext: [512]u8 = zero
    if oaep {
        let label = unhex(a, c.inputs[at + 2usize])
        let message = unhex(a, c.inputs[at + 3usize])
        let seed = unhex(a, c.inputs[at + 4usize])
        let (len, enc_failure) = sign.rsa_oaep_encrypt(a, n, e, label, message, seed, oaep_config, ciphertext[0..])
        ret enc_failure == ok && same(ciphertext[0..len], want)
    }
    let message = unhex(a, c.inputs[at + 2usize])
    let seed = unhex(a, c.inputs[at + 3usize])
    if seed.len != 32usize { ret false }
    var seed_array: [32]u8 = zero
    var i = 0usize
    while i < 32usize {
        seed_array[i] = seed[i]
        i += 1usize
    }
    let (len, pk_failure) = sign.rsa_pkcs1v15_encrypt(a, n, e, message, seed_array, ciphertext[0..])
    ret pk_failure == ok && same(ciphertext[0..len], want)
}

fn run_case(a: *mem.Arena, c: *const oracle.Case, key: sign.RsaKey) -> bool {
    if str.eq(c.name, "oaep_decrypt") { ret decrypt_case(a, c, true) }
    if str.eq(c.name, "pkcs1_decrypt") { ret decrypt_case(a, c, false) }
    if str.eq(c.name, "oaep_encrypt") { ret encrypt_case(a, c, true) }
    if str.eq(c.name, "pkcs1_encrypt") { ret encrypt_case(a, c, false) }
    if str.eq(c.name, "keygen_oaep") {
        let want_n = unhex(a, c.inputs[0])
        if !same(key.n, want_n) { ret false }
        let label = unhex(a, c.inputs[2])
        let want = unhex(a, c.inputs[3])
        let ciphertext = unhex(a, c.text)
        var plain: [512]u8 = zero
        let (len, dec_failure) = sign.rsa_oaep_decrypt(a, key.n, key.d, label, ciphertext, sign.rsa_oaep_sha256(), plain[0..])
        ret dec_failure == ok && same(plain[0..len], want)
    }
    ret false
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (golden, load_error) = oracle.load(a, "tests/oracle/rsa_oaep.json")
    if load_error != ok { os.exit(80i32) }
    let (key, key_error) = sign.rsa_keygen(a, 2048usize, keygen_seed())
    if key_error != ok { os.exit(81i32) }
    if !key_shape_ok(a, key) { os.exit(82i32) }
    if !round_trip(a, key) { os.exit(83i32) }
    let (first, last) = oracle.slice(args, golden.cases.len)
    var at = first
    while at < last {
        if !run_case(a, &golden.cases[at], key) {
            let _ = io.print(golden.cases[at].name)
            os.exit(84i32)
        }
        at += 1usize
    }
    let _ = io.print("rsa oaep ok\n")
    ret ok
}
