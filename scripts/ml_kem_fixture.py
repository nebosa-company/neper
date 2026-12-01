# -*- coding: utf-8 -*-
"""Generate tests/oracle/ml_kem_acvp.json for the oracle_ml_kem fixture.

The vectors are the ML-KEM-512, -768 and -1024 groups of ACVP-Server
`gen-val/json-files/ML-KEM-keyGen-FIPS203` and `ML-KEM-encapDecap-FIPS203`:
keyGen (d, z -> ek, dk), encapsulation (ek, m -> c, k), decapsulation (dk, c -> k) and
the two key checks (ek / dk -> accepted). Long outputs are compared through SHA-256, which
is the whole byte string; the 32-byte shared secrets are carried as hex.

    python scripts/ml_kem_fixture.py [--source DIR]

Only the committed golden is read by the suite; this script is the provenance.
"""
import argparse
import hashlib
import json
import os
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASE = "https://raw.githubusercontent.com/usnistgov/ACVP-Server/master/gen-val/json-files/"
FILES = ("ML-KEM-keyGen-FIPS203", "ML-KEM-encapDecap-FIPS203")
K = {"ML-KEM-512": 2, "ML-KEM-768": 3, "ML-KEM-1024": 4}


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
        k = K[group["parameterSet"]]
        expected = {t["tcId"]: t for t in [g for g in keygen_expected["testGroups"] if g["tgId"] == group["tgId"]][0]["tests"]}
        for test in group["tests"]:
            answer = expected[test["tcId"]]
            cases.append({"fn": "keygen", "args": [], "in": [str(k), test["d"], test["z"]],
                          "text": digest(answer["ek"]) + digest(answer["dk"])})

    encap_prompt = load(FILES[1], args.source, "prompt")
    encap_expected = load(FILES[1], args.source, "expectedResults")
    for group in encap_prompt["testGroups"]:
        k = K[group["parameterSet"]]
        expected = {t["tcId"]: t for t in [g for g in encap_expected["testGroups"] if g["tgId"] == group["tgId"]][0]["tests"]}
        function = group["function"]
        for test in group["tests"]:
            answer = expected[test["tcId"]]
            if function == "encapsulation":
                cases.append({"fn": "encaps", "args": [], "in": [str(k), test["ek"], test["m"]],
                              "text": digest(answer["c"]) + answer["k"]})
            elif function == "decapsulation":
                cases.append({"fn": "decaps", "args": [], "in": [str(k), test["dk"], test["c"]],
                              "text": answer["k"]})
            elif function == "encapsulationKeyCheck":
                cases.append({"fn": "ek_check", "args": [], "in": [str(k), test["ek"]],
                              "text": "valid" if answer["testPassed"] else "invalid"})
            elif function == "decapsulationKeyCheck":
                cases.append({"fn": "dk_check", "args": [], "in": [str(k), test["dk"]],
                              "text": "valid" if answer["testPassed"] else "invalid"})

    golden = {
        "group": "ml_kem_acvp",
        "meta": {
            "r": "NIST ACVP-Server ML-KEM-keyGen-FIPS203 and ML-KEM-encapDecap-FIPS203, ML-KEM-512/768/1024: keyGen d,z->ek,dk; encapsulation ek,m->c,k; decapsulation dk,c->k; encapsulationKeyCheck and decapsulationKeyCheck. Long outputs are compared by SHA-256.",
        },
        "cases": cases,
    }
    out = os.path.join(ROOT, "tests", "oracle", "ml_kem_acvp.json")
    with open(out, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(json.dumps(golden, indent=1) + "\n")
    print("wrote %s: %d cases" % (out, len(cases)))


if __name__ == "__main__":
    main()
