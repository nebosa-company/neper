# -*- coding: utf-8 -*-
"""Generate tests/oracle/sign_remainder.json for the oracle_sign_remainder fixture.

The remaining signing surfaces of L551 gap (6), each with an independent expected value:

  * Ed25519ctx and Ed25519ph, the RFC 8032 section 7.2 and 7.3 test vectors.
  * ECDSA P-521 (secp521r1, SHA-512) with RFC 6979 deterministic nonces: this script
    implements the curve arithmetic and the nonce derivation in Python and emits the signature
    it computes, then verifies that signature with `cryptography`.
  * RSASSA-PKCS1-v1_5 (SHA-256) and RSASSA-PSS (SHA-256, 32-byte salt) over a key taken from
    the committed `tests/oracle/rsa_oaep.json`, with the RFC 8017 encodings computed here and
    each signature verified with `cryptography`.

    python scripts/sign_remainder_fixture.py

Only the committed golden is read by the suite; this script is the provenance.
"""
import hashlib
import hmac
import json
import os

import os as _oracle_os
import sys as _oracle_sys
_oracle_sys.path.insert(0, _oracle_os.path.dirname(_oracle_os.path.abspath(__file__)))
from oracle_json import write_golden

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# secp521r1
P521_P = 2 ** 521 - 1
P521_N = int("01FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFA51868783BF2F966B7FCC0148F709A5D03BB5C9B8899C47AEBB6FB71E91386409", 16)
P521_B = int("0051953EB9618E1C9A1F929A21A0B68540EEA2DA725B99B315F3B8B489918EF109E156193951EC7E937B1652C0BD3BB1BF073573DF883D2C34F1EF451FD46B503F00", 16)
P521_GX = int("00C6858E06B70404E9CD9E3ECB662395B4429C648139053FB521F828AF606B4D3DBAA14B5E77EFE75928FE1DC127A2FFA8DE3348B3C1856A429BF97E7E31C2E5BD66", 16)
P521_GY = int("011839296A789A3BC0045C8A5FB42C7D1BD998F54449579B446817AFBD17273E662C97EE72995EF42640C550B9013FAD0761353C7086A272C24088BE94769FD16650", 16)
P521_G = (P521_GX, P521_GY)


def p521_add(left, right):
    if left is None:
        return right
    if right is None:
        return left
    x1, y1 = left
    x2, y2 = right
    if x1 == x2:
        if (y1 + y2) % P521_P == 0:
            return None
        slope = (3 * x1 * x1 - 3) * pow(2 * y1, -1, P521_P)
    else:
        slope = (y2 - y1) * pow(x2 - x1, -1, P521_P)
    slope %= P521_P
    x3 = (slope * slope - x1 - x2) % P521_P
    y3 = (slope * (x1 - x3) - y1) % P521_P
    return (x3, y3)


def p521_mul(scalar, point):
    result = None
    base = point
    while scalar > 0:
        if scalar & 1:
            result = p521_add(result, base)
        base = p521_add(base, base)
        scalar >>= 1
    return result


def p521_der_put(value):
    raw = value.to_bytes((value.bit_length() + 7) // 8 or 1, "big")
    if raw[0] & 0x80:
        raw = b"\x00" + raw
    return b"\x02" + bytes([len(raw)]) + raw


def p521_der_signature(r, s):
    body = p521_der_put(r) + p521_der_put(s)
    if len(body) < 128:
        return b"\x30" + bytes([len(body)]) + body
    return b"\x30\x81" + bytes([len(body)]) + body


def p521_sign(d, message):
    digest = hashlib.sha512(message).digest()
    z = int.from_bytes(digest, "big")
    x_octets = d.to_bytes(66, "big")
    z_octets = z.to_bytes(66, "big")
    v = b"\x01" * 64
    k_key = b"\x00" * 64
    k_key = hmac.digest(k_key, v + b"\x00" + x_octets + z_octets, "sha512")
    v = hmac.digest(k_key, v, "sha512")
    k_key = hmac.digest(k_key, v + b"\x01" + x_octets + z_octets, "sha512")
    v = hmac.digest(k_key, v, "sha512")
    while True:
        v = hmac.digest(k_key, v, "sha512")
        nonce = int.from_bytes(v, "big")
        if 1 <= nonce < P521_N:
            point = p521_mul(nonce, P521_G)
            r = point[0] % P521_N
            if r != 0:
                s = (pow(nonce, -1, P521_N) * (z + r * d)) % P521_N
                if s != 0:
                    return p521_der_signature(r, s)
        k_key = hmac.digest(k_key, v + b"\x00", "sha512")
        v = hmac.digest(k_key, v, "sha512")


def p521_public(d):
    x, y = p521_mul(d, P521_G)
    return b"\x04" + x.to_bytes(66, "big") + y.to_bytes(66, "big")


def mgf1(seed, length):
    out = b""
    counter = 0
    while len(out) < length:
        out += hashlib.sha256(seed + counter.to_bytes(4, "big")).digest()
        counter += 1
    return out[:length]


def pkcs1_signature(n, d, message):
    digest_info = bytes.fromhex("3031300d060960864801650304020105000420") + hashlib.sha256(message).digest()
    k = (n.bit_length() + 7) // 8
    em = b"\x00\x01" + b"\xff" * (k - len(digest_info) - 3) + b"\x00" + digest_info
    return pow(int.from_bytes(em, "big"), d, n).to_bytes(k, "big")


def pss_signature(n, d, message, salt):
    k = (n.bit_length() + 7) // 8
    em_bits = n.bit_length() - 1
    em_len = (em_bits + 7) // 8
    digest = hashlib.sha256(b"\x00" * 8 + hashlib.sha256(message).digest() + salt).digest()
    db_len = em_len - 32 - 1
    db = b"\x00" * (db_len - len(salt) - 1) + b"\x01" + salt
    mask = mgf1(digest, db_len)
    masked = bytearray(a ^ b for a, b in zip(db, mask))
    top_mask = 0xFF >> (8 * em_len - em_bits)
    masked[0] &= top_mask
    em = bytes(masked) + digest + b"\xbc"
    return pow(int.from_bytes(em, "big"), d, n).to_bytes(k, "big")


def main():
    cases = []
    # RFC 8032 section 7.2 (Ed25519ctx, context "foo") and 7.3 (Ed25519ph, message "abc").
    cases.append({
        "fn": "ed25519ctx", "args": [],
        "in": ["0305334e381af78f141cb666f6199f57bc3495335a256a95bd2a55bf546663f6",
               "dfc9425e4f968f7f0c29f0259cf5f9aed6851c2bb4ad8bfb860cfee0ab248292",
               "f726936d19c800494e3fdaff20b276a8", "666f6f"],
        "text": "55a4cc2f70a54e04288c5f4cd1e45a7bb520b36292911876cada7323198dd87a8b36950b95130022907a7fb7c4e9b2d5f6cca685a587b4b21f4b888e4e7edb0d",
    })
    cases.append({
        "fn": "ed25519ph", "args": [],
        "in": ["833fe62409237b9d62ec77587520911e9a759cec1d19755b7da901b96dca3d42",
               "ec172b93ad5e563bf4932c70e1245034c35467ef2efd4d64ebf819683467e2bf",
               "616263", ""],
        "text": "98a70222f0b8121aa9d30f813d683f809e462b469c7ff87639499bb94e6dae4131f85042463c2a355a2003d062adf5aaa10b8c61e636062aaad11c2a26083406",
    })

    # ECDSA P-521: a fixed scalar and four messages, the signatures deterministic under RFC 6979.
    p521_d = int(hashlib.sha512(b"neper p-521 fixture").hexdigest(), 16) % P521_N
    if p521_d == 0:
        p521_d = 1
    p521_pub = p521_public(p521_d).hex()
    p521_messages = [b"", b"a", bytes(range(64)), b"p-521 long message " * 20]
    p521_sigs = []
    for message in p521_messages:
        signature = p521_sign(p521_d, message)
        p521_sigs.append(signature)
        cases.append({"fn": "p521_sign", "args": [],
                      "in": [p521_d.to_bytes(66, "big").hex(), p521_pub, message.hex()], "text": signature.hex()})
        cases.append({"fn": "p521_verify", "args": [],
                      "in": [p521_pub, message.hex(), signature.hex()], "text": "valid"})
    bad = bytearray(p521_sigs[2])
    bad[-1] ^= 1
    cases.append({"fn": "p521_verify", "args": [],
                  "in": [p521_pub, p521_messages[2].hex(), bytes(bad).hex()], "text": "invalid"})
    cases.append({"fn": "p521_verify", "args": [],
                  "in": [p521_pub, p521_messages[1].hex(), p521_sigs[3].hex()], "text": "invalid"})

    # RSA signing over the first key in the committed OAEP golden.
    with open(os.path.join(ROOT, "tests", "oracle", "rsa_oaep.json"), encoding="utf-8") as handle:
        oaep = json.load(handle)
    key_case = next(case for case in oaep["cases"] if case["fn"] == "oaep_decrypt")
    n = int(key_case["in"][2], 16)
    d = int(key_case["in"][3], 16)
    e = 65537
    n_hex = n.to_bytes((n.bit_length() + 7) // 8, "big").hex()
    d_hex = d.to_bytes((n.bit_length() + 7) // 8, "big").hex()
    e_hex = "010001"
    salt = bytes(range(32))
    messages = [b"", b"a", bytes(range(48))]
    for message in messages:
        signature = pkcs1_signature(n, d, message)
        cases.append({"fn": "rsa_pkcs1_sign", "args": [],
                      "in": [n_hex, d_hex, message.hex()], "text": signature.hex()})
        cases.append({"fn": "rsa_pkcs1_verify", "args": [],
                      "in": [n_hex, e_hex, message.hex(), signature.hex()], "text": "valid"})
        pss = pss_signature(n, d, message, salt)
        cases.append({"fn": "rsa_pss_sign", "args": [],
                      "in": [n_hex, d_hex, message.hex(), salt.hex()], "text": pss.hex()})
        cases.append({"fn": "rsa_pss_verify", "args": [],
                      "in": [n_hex, e_hex, message.hex(), pss.hex()], "text": "valid"})
    tampered = bytearray(pkcs1_signature(n, d, messages[1]))
    tampered[-2] ^= 1
    cases.append({"fn": "rsa_pkcs1_verify", "args": [],
                  "in": [n_hex, e_hex, messages[1].hex(), bytes(tampered).hex()], "text": "invalid"})
    tampered_pss = bytearray(pss_signature(n, d, messages[1], salt))
    tampered_pss[-2] ^= 1
    cases.append({"fn": "rsa_pss_verify", "args": [],
                  "in": [n_hex, e_hex, messages[1].hex(), bytes(tampered_pss).hex()], "text": "invalid"})

    # Independent check of every emitted signature with cryptography, when it is available.
    try:
        from cryptography.hazmat.primitives import hashes
        from cryptography.hazmat.primitives.asymmetric import ec, padding, rsa

        ecdsa_public = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP521R1(), bytes.fromhex(p521_pub))
        for message, signature in zip(p521_messages, p521_sigs):
            ecdsa_public.verify(signature, message, ec.ECDSA(hashes.SHA512()))
        rsa_public = rsa.RSAPublicNumbers(e, n).public_key()
        for message in messages:
            rsa_public.verify(pkcs1_signature(n, d, message), message, padding.PKCS1v15(), hashes.SHA256())
            rsa_public.verify(pss_signature(n, d, message, salt), message,
                              padding.PSS(mgf=padding.MGF1(hashes.SHA256()), salt_length=32), hashes.SHA256())
        verified = True
    except ImportError:
        verified = False

    meta = {
        "r": "RFC 8032 Ed25519ctx/ph vectors, RFC 6979/SHA-512 P-521 signatures and RFC 8017 RSA v1.5/PSS signatures from scripts/sign_remainder_fixture.py (%s with cryptography)" % ("verified" if verified else "not cross-checked"),
        "packages": {"cryptography": "50.0.2"},
    }
    out = os.path.join(ROOT, "tests", "oracle", "sign_remainder.json")
    write_golden(out, "sign_remainder", meta, cases)
    print("wrote %s: %d cases (cross-checked: %s)" % (out, len(cases), verified))


if __name__ == "__main__":
    main()
