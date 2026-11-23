#!/usr/bin/env python3
"""Report which cases of the sliced goldens have actually been verified.

The sweep logs one TSV line per finished chunk - `golden<TAB>first<TAB>count<TAB>status` - so a
golden's coverage is the union of the case indexes its status-0 lines cover, not the sum of the
"passed N cases" lines. The difference matters: `ghyp2` was verified across seven runs and its
counts happened to add up, while a golden verified across overlapping shards would look complete
from the counts and have a hole (D7843).

    scripts/check-sliced-coverage.py                     # every log in .dsh-tmp
    scripts/check-sliced-coverage.py --logs a.tsv b.tsv  # specific logs
    scripts/check-sliced-coverage.py --fail-on-gap       # exit 1 if any golden has a hole

Exit status is 0 by default (a partial sweep is normal), 1 with --fail-on-gap when a golden reports
some coverage but not all of it - a gap is different from "not started", and only the former is a
problem.
"""
import argparse
import glob
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ORACLE = os.path.join(ROOT, "tests", "oracle")
DEFAULT_LOGS = os.path.join(ROOT, ".dsh-tmp", "sweep*.tsv")


def case_total(golden):
    path = os.path.join(ORACLE, golden + ".json")
    if not os.path.exists(path):
        return None
    with open(path, encoding="utf-8") as handle:
        return len(json.load(handle)["cases"])


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--logs", nargs="*", help="chunk logs to read (default: .dsh-tmp/sweep*.tsv)")
    parser.add_argument("--fail-on-gap", action="store_true", help="exit 1 when a golden has partial coverage")
    args = parser.parse_args()

    paths = args.logs or sorted(glob.glob(DEFAULT_LOGS))
    if not paths:
        print("no chunk logs found", file=sys.stderr)
        return 2

    covered = {}
    failed_chunks = {}
    for path in paths:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                parts = line.rstrip("\n").split("\t")
                if len(parts) < 4:
                    continue
                golden, first, count, status = parts[0], int(parts[1]), int(parts[2]), parts[3]
                if status == "0":
                    covered.setdefault(golden, set()).update(range(first, first + count))
                else:
                    failed_chunks.setdefault(golden, []).append((first, count, status))

    gaps = []
    print("%-16s %7s %7s  %s" % ("golden", "cases", "verified", "state"))
    for golden in sorted(covered):
        total = case_total(golden)
        if total is None:
            print("%-16s %7s %7d  (no golden file)" % (golden, "?", len(covered[golden])))
            continue
        verified = len(covered[golden])
        if verified >= total:
            state = "complete"
        elif verified == 0:
            state = "not started"
        else:
            state = "PARTIAL: %d of %d" % (verified, total)
            gaps.append((golden, verified, total))
        print("%-16s %7d %7d  %s" % (golden, total, verified, state))
    if failed_chunks:
        print()
        print("chunks that did not pass (from the logs):")
        for golden in sorted(failed_chunks):
            for first, count, status in failed_chunks[golden][:6]:
                print("  %-16s [%d..%d) %s" % (golden, first, first + count, status))

    if args.fail_on_gap and gaps:
        print()
        print("partial coverage: %s" % ", ".join(g for g, _, _ in gaps), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
