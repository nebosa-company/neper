# -*- coding: utf-8 -*-
"""The committed golden layout, shared by the crypto fixture generators.

`tests/oracle/*.json` is checked by `scripts/check_oracle_goldens.py`: every file needs a
`group`, a `meta` with provenance (`r` and `packages`) and a `cases` list, and keeping one case
per line is what makes a regeneration diff reviewable. This writes that shape.
"""
import json


def write_golden(path, group, meta, cases):
    body = ",\n".join(json.dumps(case) for case in cases)
    text = ('{"group": %s,\n "meta": %s,\n "cases": [\n' % (json.dumps(group), json.dumps(meta))) + body + "\n]}\n"
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)
