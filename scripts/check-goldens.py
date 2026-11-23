#!/usr/bin/env python3
"""Check the committed R-oracle goldens for shape and provenance.

The goldens in tests/oracle/*.json are the only durable record of what R answered - some groups
cannot be regenerated on this machine at all, because their R package is no longer installed
(D7802) - so a malformed or under-attributed golden is a silent loss of evidence. This checks,
without needing R:

  * the file parses, has no duplicate keys, and carries "group", "meta" and "cases";
  * "meta" names the R version and the R packages, so an answer can be attributed (D7831);
  * every case has a "fn", an "args" list, and either a numeric "want" with "rel"/"abs" or a "text";
  * tolerances are non-negative, and "rel" is below 1 (a golden asking for a 100% window measures
    nothing);
  * a case count that does not match the raw text is reported, because a golden rewritten onto one
    line hides every future diff (the copula incident, D7812).

Exit status 0 when every file passes, 1 when any has an error. Warnings do not fail the run.

    scripts/check-goldens.py                  # every golden
    scripts/check-goldens.py copula fieldskrig
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ORACLE = os.path.join(ROOT, "tests", "oracle")


def no_duplicate_keys(pairs):
    seen = set()
    for key, _ in pairs:
        if key in seen:
            raise ValueError("duplicate key %r" % key)
        seen.add(key)
    return dict(pairs)


def check_file(path):
    errors = []
    warnings = []
    name = os.path.basename(path)
    try:
        with open(path, encoding="utf-8") as handle:
            raw = handle.read()
        data = json.loads(raw, object_pairs_hook=no_duplicate_keys)
    except Exception as problem:  # a malformed golden is an error, never a crash
        return ["%s: %s" % (name, problem)], []
    if not isinstance(data, dict):
        return ["%s: top level is not an object" % name], []
    for key in ("group", "meta", "cases"):
        if key not in data:
            errors.append("%s: no %r" % (name, key))
    meta = data.get("meta") or {}
    if not isinstance(meta, dict):
        errors.append("%s: meta is not an object" % name)
    else:
        if "r" not in meta:
            errors.append("%s: meta has no R version" % name)
        if "packages" not in meta:
            errors.append("%s: meta has no package versions" % name)
    cases = data.get("cases")
    if not isinstance(cases, list):
        errors.append("%s: cases is not a list" % name)
        return errors, warnings
    if not cases:
        warnings.append("%s: no cases" % name)
    for index, case in enumerate(cases):
        where = "%s case %d" % (name, index)
        if not isinstance(case, dict):
            errors.append("%s: not an object" % where)
            continue
        if not isinstance(case.get("fn"), str):
            errors.append("%s: no string fn" % where)
        if not isinstance(case.get("args"), list):
            errors.append("%s: no args list" % where)
        if "text" in case:
            if not isinstance(case["text"], str):
                errors.append("%s: text is not a string" % where)
            continue
        # A number may also be spelled the way JSON cannot: the names of the non-finite values.
        # `e.test.oracle` reads "NA", "NaN", "Inf" and "-Inf", and a JSON null for a missing answer.
        want = case.get("want")
        if isinstance(want, str) and want in ("NA", "NaN", "Inf", "-Inf", "nan", "inf", "-inf"):
            pass
        elif want is None and "want" in case:
            pass
        elif not isinstance(want, (int, float)):
            errors.append("%s: want is neither a number, a non-finite name nor text" % where)
        for tolerance in ("rel", "abs"):
            if tolerance not in case:
                warnings.append("%s: no %r (exact compare)" % (where, tolerance))
                continue
            value = case[tolerance]
            if not isinstance(value, (int, float)):
                errors.append("%s: %s is not a number" % (where, tolerance))
            elif value < 0:
                errors.append("%s: %s is negative" % (where, tolerance))
            elif tolerance == "rel" and value >= 1:
                errors.append("%s: rel %r is a window that measures nothing" % (where, value))
    # one case per line keeps goldens reviewable; a count mismatch is a warning because a
    # legitimate regeneration may reformat, but a reviewer should be told.
    written = raw.count('{"fn":')
    if written != len(cases):
        warnings.append("%s: %d case markers in the text but %d cases (reformatted golden?)" % (name, written, len(cases)))
    return errors, warnings


def main():
    wanted = sys.argv[1:]
    paths = []
    if wanted:
        for name in wanted:
            path = os.path.join(ORACLE, name if name.endswith(".json") else name + ".json")
            if not os.path.exists(path):
                print("%s: no such golden" % name, file=sys.stderr)
                return 2
            paths.append(path)
    else:
        paths = sorted(os.path.join(ORACLE, entry) for entry in os.listdir(ORACLE) if entry.endswith(".json"))

    errors = []
    warnings = []
    cases = 0
    for path in paths:
        found, noted = check_file(path)
        errors.extend(found)
        warnings.extend(noted)
        if not found:
            with open(path, encoding="utf-8") as handle:
                cases += len(json.load(handle).get("cases") or [])

    for warning in warnings:
        print("WARN " + warning)
    for error in errors:
        print("FAIL " + error)
    print("%d goldens, %d cases, %d errors, %d warnings" % (len(paths), cases, len(errors), len(warnings)))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
