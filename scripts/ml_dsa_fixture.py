# -*- coding: utf-8 -*-
"""Generate tests/oracle/ml_dsa_acvp.json for the oracle_ml_dsa44 fixture.

The vectors are the ML-DSA-44, -65 and -87 groups of ACVP-Server
`gen-val/json-files/ML-DSA-keyGen-FIPS204` and `ML-DSA-sigGen-FIPS204`: keyGen (seed -> pk, sk),
the deterministic external pure sigGen (sk, message, context -> signature) and the randomized
external pure sigGen (sk, message, context, rnd -> signature). Long outputs are compared
through SHA-256, which is the whole byte string: pk and sk are 64 hashed bytes per keyGen case,
a signature is 32 hashed bytes.

    python scripts/ml_dsa_fixture.py [--source DIR]

Only the committed golden is read by the suite; this script is the provenance.
"""
import argparse
import hashlib
import json
import os
import sys
import urllib.request

import os as _oracle_os
import sys as _oracle_sys
_oracle_sys.path.insert(0, _oracle_os.path.dirname(_oracle_os.path.abspath(__file__)))
from oracle_json import write_golden

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = "https://raw.githubusercontent.com/usnistgov/ACVP-Server/master/gen-val/json-files/"
FILES = ("ML-DSA-keyGen-FIPS204", "ML-DSA-sigGen-FIPS204")
SET = {"ML-DSA-44": 2, "ML-DSA-65": 3, "ML-DSA-87": 5}


def load(name, source, kind):
    if source:
        with open(os.path.join(source, "%s-%s.json" % (name, kind)), encoding="utf-8") as handle:
            return json.load(handle)
    return json.loads(urllib.request.urlopen(BASE + name + "/" + kind + ".json", timeout=300).read())


def digest(data):
    return hashlib.sha256(bytes.fromhex(data)).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--source", default="", help="directory holding the four ACVP JSON files (default: download)")
    args = parser.parse_args()

    cases = []
    keygen_prompt = load(FILES[0], args.source, "prompt")
    keygen_expected = load(FILES[0], args.source, "expectedResults")
    for group in keygen_prompt["testGroups"]:
        set_value = SET[group["parameterSet"]]
        expected = {t["tcId"]: t for t in [g for g in keygen_expected["testGroups"] if g["tgId"] == group["tgId"]][0]["tests"]}
        for test in group["tests"]:
            answer = expected[test["tcId"]]
            cases.append({"fn": "keygen", "args": [], "in": [str(set_value), test["seed"]],
                          "text": digest(answer["pk"]) + digest(answer["sk"])})

    siggen_prompt = load(FILES[1], args.source, "prompt")
    siggen_expected = load(FILES[1], args.source, "expectedResults")
    for group in siggen_prompt["testGroups"]:
        if group.get("signatureInterface") != "external" or group.get("preHash") != "pure":
            continue
        set_value = SET[group["parameterSet"]]
        expected = {t["tcId"]: t for t in [g for g in siggen_expected["testGroups"] if g["tgId"] == group["tgId"]][0]["tests"]}
        for test in group["tests"]:
            answer = expected[test["tcId"]]
            if group["deterministic"]:
                cases.append({"fn": "siggen", "args": [],
                              "in": [str(set_value), test["sk"], test["message"], test["context"]],
                              "text": digest(answer["signature"])})
            else:
                cases.append({"fn": "siggen_rnd", "args": [],
                              "in": [str(set_value), test["sk"], test["message"], test["context"], test["rnd"]],
                              "text": digest(answer["signature"])})

    meta = {
        "r": "NIST ACVP-Server gen-val ML-DSA-keyGen-FIPS204 and ML-DSA-sigGen-FIPS204 (ML-DSA-44/65/87, deterministic and randomized external pure groups)",
        "packages": {"nist-acvp-server": "master"},
    }
    out = os.path.join(ROOT, "tests", "oracle", "ml_dsa_acvp.json")
    write_golden(out, "ml_dsa_acvp", meta, cases)
    print("wrote %s: %d cases" % (out, len(cases)))


if __name__ == "__main__":
    main()
