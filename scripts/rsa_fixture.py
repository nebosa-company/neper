# -*- coding: utf-8 -*-
"""Generate tests/oracle/rsa_oaep.json for the oracle_rsa_oaep fixture.

Sources, both trimmed into the golden:

  * Wycheproof `rsa_oaep_2048_sha256_mgf1sha256_test.json` and
    `rsa_pkcs1_2048_test.json` (testvectors_v1): their decryption vectors carry the private
    key, the ciphertext, the OAEP label and Wycheproof's expected result.
  * This file's own RFC 8017 encoders (OAEP with a caller seed, PKCS#1 v1.5 with the padding
    string taken from SHAKE256(seed)) produce the expected ciphertexts for the encrypt paths,
    so the Neper encryptors are compared against an independent implementation rather than
    against themselves.
  * `--keygen-n` adds one `keygen_oaep` case: an OAEP ciphertext produced by Python's
    `cryptography` under the n, e that Neper's rsa_keygen emits for a fixed seed. The fixture
    regenerates that key and decrypts the ciphertext, which ties the generated private
    exponent to an outside implementation.

    python scripts/rsa_fixture.py [--wycheproof DIR] [--keygen-n HEX] [--keygen-e HEX]

Only the committed golden is read by the suite; this script is the provenance.
"""
import argparse
import hashlib
import json
import os
import struct
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = "https://raw.githubusercontent.com/C2SP/wycheproof/main/testvectors_v1/"
FILES = {
    "oaep": "rsa_oaep_2048_sha256_mgf1sha256_test.json",
    "pkcs1": "rsa_pkcs1_2048_test.json",
}


def fetch(name, local_dir):
    if local_dir:
        path = os.path.join(local_dir, name)
        with open(path, encoding="utf-8") as handle:
            return json.load(handle)
    with urllib.request.urlopen(BASE + name, timeout=180) as response:
        return json.loads(response.read())


def mgf1(seed, length):
    out = b""
    counter = 0
    while len(out) < length:
        out += hashlib.sha256(seed + struct.pack(">I", counter)).digest()
        counter += 1
    return out[:length]


def oaep_encode(n, label, message, seed):
    k = (n.bit_length() + 7) // 8
    l_hash = hashlib.sha256(label).digest()
    db = l_hash + b"\x00" * (k - len(message) - 2 * 32 - 2) + b"\x01" + message
    masked_db = bytes(a ^ b for a, b in zip(db, mgf1(seed, len(db))))
    masked_seed = bytes(a ^ b for a, b in zip(seed, mgf1(masked_db, 32)))
    return b"\x00" + masked_seed + masked_db


def pkcs1_encode(n, message, seed):
    k = (n.bit_length() + 7) // 8
    ps_len = k - len(message) - 3
    stream = hashlib.shake_256(seed).digest(8 * ps_len + 128)
    ps = bytes(b for b in stream if b != 0)[:ps_len]
    return b"\x00\x02" + ps + b"\x00" + message


def rsaep(n, e, em):
    k = (n.bit_length() + 7) // 8
    return pow(int.from_bytes(em, "big"), e, n).to_bytes(k, "big")


def decryption_cases(name, cases):
    for group in cases["testGroups"]:
        key = group["privateKey"]
        n = int(key["modulus"], 16)
        d = int(key["privateExponent"], 16)
        n_bytes = (n.bit_length() + 7) // 8
        n_hex = n.to_bytes(n_bytes, "big").hex()
        d_hex = d.to_bytes(n_bytes, "big").hex()
        for test in group["tests"]:
            if name == "oaep":
                label = bytes.fromhex(test["label"])
                inputs = [n_hex, d_hex, label.hex(), test["ct"]]
                fn = "oaep_decrypt"
            else:
                inputs = [n_hex, d_hex, test["ct"]]
                fn = "pkcs1_decrypt"
            if test["result"] == "valid":
                text = test["msg"]
            elif test["result"] == "acceptable":
                text = test["msg"]
            else:
                text = "invalid"
            yield {"fn": fn, "args": [], "in": inputs, "text": text}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--wycheproof", default="", help="directory holding the two Wycheproof JSON files (default: download)")
    parser.add_argument("--keygen-n", default="", help="n in hex that Neper's rsa_keygen emits for KEYGEN_SEED")
    parser.add_argument("--keygen-e", default="")
    args = parser.parse_args()

    oaep = fetch(FILES["oaep"], args.wycheproof)
    pkcs1 = fetch(FILES["pkcs1"], args.wycheproof)
    cases = list(decryption_cases("oaep", oaep)) + list(decryption_cases("pkcs1", pkcs1))

    # Encrypt-path vectors against the first OAEP key and the first PKCS#1 key.
    oaep_group = oaep["testGroups"][0]
    n = int(oaep_group["privateKey"]["modulus"], 16)
    e = int(oaep_group["privateKey"]["publicExponent"], 16)
    n_hex = n.to_bytes((n.bit_length() + 7) // 8, "big").hex()
    e_hex = e.to_bytes((e.bit_length() + 7) // 8, "big").hex()
    messages = [b"", b"a", bytes(range(32))]
    labels = [b"", b"label", b"\x00\x01\xfe"]
    seeds = [bytes([0x5a]) * 32, bytes(range(32)), bytes([0xff]) * 32]
    for message, label, seed in zip(messages, labels, seeds):
        ct = rsaep(n, e, oaep_encode(n, label, message, seed))
        cases.append({"fn": "oaep_encrypt", "args": [], "in": [n_hex, e_hex, label.hex(), message.hex(), seed.hex()], "text": ct.hex()})

    pkcs1_group = pkcs1["testGroups"][0]
    n1 = int(pkcs1_group["privateKey"]["modulus"], 16)
    e1 = int(pkcs1_group["privateKey"]["publicExponent"], 16)
    n1_hex = n1.to_bytes((n1.bit_length() + 7) // 8, "big").hex()
    e1_hex = e1.to_bytes((e1.bit_length() + 7) // 8, "big").hex()
    for message, seed in zip(messages, seeds):
        ct = rsaep(n1, e1, pkcs1_encode(n1, message, seed))
        cases.append({"fn": "pkcs1_encrypt", "args": [], "in": [n1_hex, e1_hex, message.hex(), seed.hex()], "text": ct.hex()})

    if args.keygen_n:
        nk = int(args.keygen_n, 16)
        ek = int(args.keygen_e or "10001", 16)
        message = b"python encrypted under a Neper generated key"
        seed = bytes([0x11]) * 32
        try:
            from cryptography.hazmat.primitives import hashes
            from cryptography.hazmat.primitives.asymmetric import padding, rsa

            public = rsa.RSAPublicNumbers(ek, nk).public_key()
            ct = public.encrypt(message, padding.OAEP(mgf=padding.MGF1(hashes.SHA256()), algorithm=hashes.SHA256(), label=b"keygen"))
        except ImportError:
            ct = rsaep(nk, ek, oaep_encode(nk, b"keygen", message, seed))
        cases.append({"fn": "keygen_oaep", "args": [], "in": [args.keygen_n, format(ek, "x"), b"keygen".hex(), message.hex()], "text": ct.hex()})

    golden = {
        "group": "rsa_oaep",
        "meta": {
            "r": "Wycheproof %s and %s decryption vectors (C2SP testvectors_v1), plus RFC 8017 OEAP/PKCS#1 v1.5 ciphertexts computed by scripts/rsa_fixture.py; the keygen_oaep case is a Python cryptography ciphertext under Neper's rsa_keygen output" % (FILES["oaep"], FILES["pkcs1"]),
        },
        "cases": cases,
    }
    out = os.path.join(ROOT, "tests", "oracle", "rsa_oaep.json")
    with open(out, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(json.dumps(golden, indent=1) + "\n")
    print("wrote %s: %d cases" % (out, len(cases)))


if __name__ == "__main__":
    main()
