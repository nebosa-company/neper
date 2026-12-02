# -*- coding: utf-8 -*-
"""Generate tests/oracle/rsa_oaep.json for the oracle_rsa_oaep fixture.

Sources, all trimmed into the golden:

  * Wycheproof `rsa_oaep_2048_<sha>_mgf1<mgf>_test.json` (testvectors_v1), seven hash/MGF1
    combinations from SHA-1 to SHA-512, and `rsa_pkcs1_2048_test.json`; their decryption
    vectors carry the private key, the ciphertext, the OAEP label and Wycheproof's result.
  * This file's own RFC 8017 encoders (OAEP with a caller seed, PKCS#1 v1.5 with the padding
    string from SHAKE256(seed)) produce the expected ciphertexts for the encrypt paths, so
    the Neper encryptors are compared against an independent implementation.
  * `--keygen-n` adds one `keygen_oaep` case: an OAEP ciphertext produced by Python's
    `cryptography` under the n, e that Neper's rsa_keygen emits for a fixed seed.

    python scripts/rsa_fixture.py [--wycheproof DIR] [--keygen-n HEX] [--keygen-e HEX]

Only the committed golden is read by the suite; this script is the provenance.
"""
import argparse
import hashlib
import json
import os
import struct
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = "https://raw.githubusercontent.com/C2SP/wycheproof/main/testvectors_v1/"

# (file stem, label hash, MGF1 hash) for the OAEP sets, and the PKCS#1 v1.5 set.
OAEP_FILES = (
    ("rsa_oaep_2048_sha1_mgf1sha1", 160, 160),
    ("rsa_oaep_2048_sha224_mgf1sha1", 224, 160),
    ("rsa_oaep_2048_sha224_mgf1sha224", 224, 224),
    ("rsa_oaep_2048_sha256_mgf1sha1", 256, 160),
    ("rsa_oaep_2048_sha256_mgf1sha256", 256, 256),
    ("rsa_oaep_2048_sha384_mgf1sha384", 384, 384),
    ("rsa_oaep_2048_sha384_mgf1sha1", 384, 160),
    ("rsa_oaep_2048_sha512_mgf1sha512", 512, 512),
    ("rsa_oaep_2048_sha512_mgf1sha1", 512, 160),
    ("rsa_oaep_2048_sha512_224_mgf1sha1", 5224, 160),
    ("rsa_oaep_2048_sha512_224_mgf1sha512_224", 5224, 5224),
    ("rsa_oaep_3072_sha512_256_mgf1sha1", 5226, 160),
    ("rsa_oaep_3072_sha512_256_mgf1sha512_256", 5226, 5226),
)
PKCS1_FILE = "rsa_pkcs1_2048_test.json"
HASHES = {
    160: hashlib.sha1,
    224: hashlib.sha224,
    256: hashlib.sha256,
    384: hashlib.sha384,
    512: hashlib.sha512,
    5224: lambda data=b"": hashlib.new("sha512_224", data),
    5226: lambda data=b"": hashlib.new("sha512_256", data),
}


def load(name, local_dir):
    if local_dir:
        with open(os.path.join(local_dir, name), encoding="utf-8") as handle:
            return json.load(handle)
    with urllib.request.urlopen(BASE + name, timeout=300) as response:
        return json.loads(response.read())


def mgf1(seed, length, hash_id):
    out = b""
    counter = 0
    while len(out) < length:
        out += HASHES[hash_id](seed + struct.pack(">I", counter)).digest()
        counter += 1
    return out[:length]


def oaep_encode(n, label, message, seed, hash_id, mgf_hash_id):
    k = (n.bit_length() + 7) // 8
    h_len = HASHES[hash_id]().digest_size
    l_hash = HASHES[hash_id](label).digest()
    db = l_hash + b"\x00" * (k - len(message) - 2 * h_len - 2) + b"\x01" + message
    masked_db = bytes(a ^ b for a, b in zip(db, mgf1(seed, len(db), mgf_hash_id)))
    masked_seed = bytes(a ^ b for a, b in zip(seed, mgf1(masked_db, h_len, mgf_hash_id)))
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


def oaep_decryption_cases(name, hash_id, mgf_hash_id, data):
    for group in data["testGroups"]:
        key = group["privateKey"]
        n = int(key["modulus"], 16)
        d = int(key["privateExponent"], 16)
        n_bytes = (n.bit_length() + 7) // 8
        n_hex = n.to_bytes(n_bytes, "big").hex()
        d_hex = d.to_bytes(n_bytes, "big").hex()
        for test in group["tests"]:
            text = "invalid"
            if test["result"] in ("valid", "acceptable"):
                text = test["msg"]
            yield {"fn": "oaep_decrypt", "args": [],
                   "in": [str(hash_id), str(mgf_hash_id), n_hex, d_hex, bytes.fromhex(test["label"]).hex(), test["ct"]],
                   "text": text}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--wycheproof", default="", help="directory holding the Wycheproof JSON files (default: download)")
    parser.add_argument("--keygen-n", default="", help="n in hex that Neper's rsa_keygen emits for the fixture's seed")
    parser.add_argument("--keygen-e", default="")
    args = parser.parse_args()

    cases = []
    for stem, hash_id, mgf_hash_id in OAEP_FILES:
        data = load(stem + "_test.json", args.wycheproof)
        cases.extend(oaep_decryption_cases(stem, hash_id, mgf_hash_id, data))
    pkcs1 = load(PKCS1_FILE, args.wycheproof)
    for group in pkcs1["testGroups"]:
        key = group["privateKey"]
        n = int(key["modulus"], 16)
        d = int(key["privateExponent"], 16)
        n_bytes = (n.bit_length() + 7) // 8
        n_hex = n.to_bytes(n_bytes, "big").hex()
        d_hex = d.to_bytes(n_bytes, "big").hex()
        for test in group["tests"]:
            text = "invalid"
            if test["result"] in ("valid", "acceptable"):
                text = test["msg"]
            cases.append({"fn": "pkcs1_decrypt", "args": [], "in": [n_hex, d_hex, test["ct"]], "text": text})

    # Encrypt-path vectors, one per OAEP hash/MGF pair, against that set's own key.
    messages = [b"", b"a", bytes(range(32))]
    labels = [b"", b"label", b"\x00\x01\xfe"]
    for index, (stem, hash_id, mgf_hash_id) in enumerate(OAEP_FILES):
        data = load(stem + "_test.json", args.wycheproof)
        key = data["testGroups"][0]["privateKey"]
        n = int(key["modulus"], 16)
        e = int(key["publicExponent"], 16)
        n_hex = n.to_bytes((n.bit_length() + 7) // 8, "big").hex()
        e_hex = e.to_bytes((e.bit_length() + 7) // 8, "big").hex()
        seed = bytes([(0x40 + index)]) * HASHES[hash_id]().digest_size
        for message, label in zip(messages, labels):
            ct = rsaep(n, e, oaep_encode(n, label, message, seed, hash_id, mgf_hash_id))
            cases.append({"fn": "oaep_encrypt", "args": [],
                          "in": [str(hash_id), str(mgf_hash_id), n_hex, e_hex, label.hex(), message.hex(), seed.hex()],
                          "text": ct.hex()})

    key = pkcs1["testGroups"][0]["privateKey"]
    n = int(key["modulus"], 16)
    e = int(key["publicExponent"], 16)
    n_hex = n.to_bytes((n.bit_length() + 7) // 8, "big").hex()
    e_hex = e.to_bytes((e.bit_length() + 7) // 8, "big").hex()
    for message in messages:
        seed = bytes([0x5a]) * 32
        ct = rsaep(n, e, pkcs1_encode(n, message, seed))
        cases.append({"fn": "pkcs1_encrypt", "args": [], "in": [n_hex, e_hex, message.hex(), seed.hex()], "text": ct.hex()})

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
            ct = rsaep(nk, ek, oaep_encode(nk, b"keygen", message, seed, 256, 256))
        cases.append({"fn": "keygen_oaep", "args": [],
                      "in": [args.keygen_n, format(ek, "x"), b"keygen".hex(), message.hex()], "text": ct.hex()})

    sources = ", ".join(stem for stem, _, _ in OAEP_FILES) + " and " + PKCS1_FILE
    golden = {
        "group": "rsa_oaep",
        "meta": {
            "r": "Wycheproof %s decryption vectors (C2SP testvectors_v1), plus RFC 8017 OAEP/PKCS#1 v1.5 ciphertexts computed by scripts/rsa_fixture.py; the keygen_oaep case is a Python cryptography ciphertext under Neper's rsa_keygen output" % sources,
        },
        "cases": cases,
    }
    out = os.path.join(ROOT, "tests", "oracle", "rsa_oaep.json")
    with open(out, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(json.dumps(golden, indent=1) + "\n")
    print("wrote %s: %d cases" % (out, len(cases)))


if __name__ == "__main__":
    main()
