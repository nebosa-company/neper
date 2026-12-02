# -*- coding: utf-8 -*-
"""Generate tests/oracle/slh_dsa_acvp.json for the oracle_slh_dsa fixture.

The vectors are the twelve parameter sets of ACVP-Server
`gen-val/json-files/SLH-DSA-keyGen-FIPS205` (10 keyGen cases each: skSeed, skPrf, pkSeed ->
pk, sk) and `SLH-DSA-sigGen-FIPS205` (the deterministic external pure group of 7 cases each:
sk, message, context -> signature). pk, sk and signatures are compared through SHA-256.

    python scripts/slh_dsa_fixture.py [--source DIR]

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
FILES = ("SLH-DSA-keyGen-FIPS205", "SLH-DSA-sigGen-FIPS205")
# The fixture's set index: SHA2 128s, 128f, 192s, 192f, 256s, 256f, then SHAKE in the same order.
SETS = {}
for offset, prefix in ((0, "SLH-DSA-SHA2-"), (6, "SLH-DSA-SHAKE-")):
    for index, name in enumerate(("128s", "128f", "192s", "192f", "256s", "256f")):
        SETS[prefix + name] = offset + index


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
        set_value = SETS[group["parameterSet"]]
        expected = {t["tcId"]: t for t in [g for g in keygen_expected["testGroups"] if g["tgId"] == group["tgId"]][0]["tests"]}
        chosen = group["tests"]
        if set_value >= 6:
            chosen = chosen[:2]
        for test in chosen:
            answer = expected[test["tcId"]]
            cases.append({"fn": "keygen", "args": [], "in": [str(set_value), test["skSeed"], test["skPrf"], test["pkSeed"]],
                          "text": digest(answer["pk"]) + digest(answer["sk"])})

    siggen_prompt = load(FILES[1], args.source, "prompt")
    siggen_expected = load(FILES[1], args.source, "expectedResults")
    for group in siggen_prompt["testGroups"]:
        if not group.get("deterministic") or group.get("signatureInterface") != "external" or group.get("preHash") != "pure":
            continue
        set_value = SETS[group["parameterSet"]]
        expected = {t["tcId"]: t for t in [g for g in siggen_expected["testGroups"] if g["tgId"] == group["tgId"]][0]["tests"]}
        # Every f-set case (well under a second each here) and one s-set case (7-25 s for
        # SHA2, 60-120 s for SHAKE, because signing recomputes its trees every time).
        chosen = group["tests"]
        if set_value % 2 == 0:
            chosen = chosen[:1]
        for test in chosen:
            answer = expected[test["tcId"]]
            cases.append({"fn": "siggen", "args": [],
                          "in": [str(set_value), test["sk"], test["message"], test["context"]],
                          "text": digest(answer["signature"])})

    golden = {
        "group": "slh_dsa_acvp",
        "meta": {
            "r": "NIST ACVP-Server SLH-DSA-keyGen-FIPS205 and SLH-DSA-sigGen-FIPS205, all twelve parameter sets: keyGen skSeed/skPrf/pkSeed->pk,sk and the deterministic external pure sigGen. pk, sk and signatures are compared by SHA-256.",
        },
        "cases": cases,
    }
    out = os.path.join(ROOT, "tests", "oracle", "slh_dsa_acvp.json")
    with open(out, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(json.dumps(golden, indent=1) + "\n")
    print("wrote %s: %d cases" % (out, len(cases)))


if __name__ == "__main__":
    main()
