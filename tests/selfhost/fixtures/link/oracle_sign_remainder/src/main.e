// The remaining signing surfaces of L551 gap (6), against `tests/oracle/sign_remainder.json`:
// the RFC 8032 Ed25519ctx and Ed25519ph vectors, ECDSA P-521 (RFC 6979, SHA-512) signatures
// computed by an independent Python implementation, and RSASSA-PKCS1-v1_5 / RSASSA-PSS
// (SHA-256) signatures over a key from the committed OAEP golden. Every signature is also
// verified after it is produced, and each "invalid" verify case must be refused.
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

fn fixed32(raw: []const u8) -> [32]u8 {
    var out: [32]u8 = zero
    var i = 0usize
    while i < 32usize && i < raw.len {
        out[i] = raw[i]
        i += 1usize
    }
    ret out
}

fn fixed66(raw: []const u8) -> [66]u8 {
    var out: [66]u8 = zero
    var i = 0usize
    while i < 66usize && i < raw.len {
        out[i] = raw[i]
        i += 1usize
    }
    ret out
}

fn fixed133(raw: []const u8) -> [133]u8 {
    var out: [133]u8 = zero
    var i = 0usize
    while i < 133usize && i < raw.len {
        out[i] = raw[i]
        i += 1usize
    }
    ret out
}

fn rsa_e() -> [3]u8 { ret [3]u8{ 1, 0, 1 } }

fn run_case(a: *mem.Arena, c: *const oracle.Case) -> bool {
    if str.eq(c.name, "ed25519ctx") {
        var secret: sign.Ed25519SecretKey = zero
        secret.bytes = fixed32(unhex(a, c.inputs[0]))
        var public: sign.Ed25519PublicKey = zero
        public.bytes = fixed32(unhex(a, c.inputs[1]))
        let message = unhex(a, c.inputs[2])
        let ctx = unhex(a, c.inputs[3])
        let (signature, e) = sign.ed25519ctx_sign(secret, message, ctx)
        if e != ok || !same(signature.bytes[0..], unhex(a, c.text)) { ret false }
        ret sign.ed25519ctx_verify(public, message, ctx, signature)
    }
    if str.eq(c.name, "ed25519ph") {
        var secret: sign.Ed25519SecretKey = zero
        secret.bytes = fixed32(unhex(a, c.inputs[0]))
        var public: sign.Ed25519PublicKey = zero
        public.bytes = fixed32(unhex(a, c.inputs[1]))
        let message = unhex(a, c.inputs[2])
        let ctx = unhex(a, c.inputs[3])
        let (signature, e) = sign.ed25519ph_sign(secret, message, ctx)
        if e != ok || !same(signature.bytes[0..], unhex(a, c.text)) { ret false }
        ret sign.ed25519ph_verify(public, message, ctx, signature)
    }
    if str.eq(c.name, "p521_sign") {
        var secret: sign.P521SecretKey = zero
        secret.bytes = fixed66(unhex(a, c.inputs[0]))
        var public: sign.P521PublicKey = zero
        public.bytes = fixed133(unhex(a, c.inputs[1]))
        let message = unhex(a, c.inputs[2])
        var signature: [140]u8 = zero
        let (length, e) = sign.p521_sign(a, secret, message, signature[0..])
        if e != ok || !same(signature[0..length], unhex(a, c.text)) { ret false }
        ret sign.p521_verify(a, public, message, signature[0..length])
    }
    if str.eq(c.name, "p521_verify") {
        var public: sign.P521PublicKey = zero
        public.bytes = fixed133(unhex(a, c.inputs[0]))
        let message = unhex(a, c.inputs[1])
        let signature = unhex(a, c.inputs[2])
        let got = sign.p521_verify(a, public, message, signature)
        if str.eq(c.text, "valid") { ret got }
        ret !got
    }
    if str.eq(c.name, "rsa_pkcs1_sign") {
        let n = unhex(a, c.inputs[0])
        let d = unhex(a, c.inputs[1])
        let message = unhex(a, c.inputs[2])
        var signature: [512]u8 = zero
        let (length, e) = sign.rsa_pkcs1v15_sign(a, n, d, message, signature[0..])
        if e != ok || !same(signature[0..length], unhex(a, c.text)) { ret false }
        let public_exp = rsa_e()
        ret sign.rsa_pkcs1v15_verify(a, n, public_exp[0..], message, signature[0..length])
    }
    if str.eq(c.name, "rsa_pkcs1_verify") {
        let n = unhex(a, c.inputs[0])
        let e = unhex(a, c.inputs[1])
        let message = unhex(a, c.inputs[2])
        let signature = unhex(a, c.inputs[3])
        let got = sign.rsa_pkcs1v15_verify(a, n, e, message, signature)
        if str.eq(c.text, "valid") { ret got }
        ret !got
    }
    if str.eq(c.name, "rsa_pss_sign") {
        let n = unhex(a, c.inputs[0])
        let d = unhex(a, c.inputs[1])
        let message = unhex(a, c.inputs[2])
        let salt = unhex(a, c.inputs[3])
        var signature: [512]u8 = zero
        let (length, e) = sign.rsa_pss_sign(a, n, d, message, salt, signature[0..])
        if e != ok || !same(signature[0..length], unhex(a, c.text)) { ret false }
        let public_exp = rsa_e()
        ret sign.rsa_pss_verify(a, n, public_exp[0..], message, signature[0..length])
    }
    if str.eq(c.name, "rsa_pss_verify") {
        let n = unhex(a, c.inputs[0])
        let e = unhex(a, c.inputs[1])
        let message = unhex(a, c.inputs[2])
        let signature = unhex(a, c.inputs[3])
        let got = sign.rsa_pss_verify(a, n, e, message, signature)
        if str.eq(c.text, "valid") { ret got }
        ret !got
    }
    ret false
}

fn main(a: *mem.Arena, args: []str) -> err {
    let (golden, load_error) = oracle.load(a, "tests/oracle/sign_remainder.json")
    if load_error != ok { os.exit(80i32) }
    let (first, last) = oracle.slice(args, golden.cases.len)
    var at = first
    while at < last {
        let mark = mem.mark(a)
        if !run_case(a, &golden.cases[at]) {
            let _ = io.print(golden.cases[at].name)
            os.exit(81i32)
        }
        mem.reset(a, mark)
        at += 1usize
    }
    let _ = io.print("sign remainder ok\n")
    ret ok
}
