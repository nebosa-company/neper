#!/usr/bin/env python3
"""Check that docs/cran-gaps.tsv and the work queue are one backlog.

`docs/cran-gaps.tsv` carries a `queue` column: a row id (`L304`) for every unit whose
work is tracked by docs/work-queue.json or docs/work-done.jsonl, `covered` for a unit
that predates the queue and has no row of its own, or `out-of-scope: <reason>` for a
unit declared out of scope. The contract this checks:

  - every unit names a queue row, `covered`, or an out-of-scope reason;
  - a gap or partial unit names an *open* row (a closed row means the inventory should
    have been refreshed to covered);
  - out-of-scope and skip units carry an explicit reason;
  - every open CRAN row is referenced by at least one unit, so a row cannot sit in the
    backlog with no inventory evidence behind it.

Exit status is 1 when any rule breaks.
"""
import collections
import csv
import io
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INVENTORY = os.path.join(ROOT, 'docs', 'cran-gaps.tsv')
QUEUE = os.path.join(ROOT, 'docs', 'work-queue.json')
DONE = os.path.join(ROOT, 'docs', 'work-done.jsonl')
KNOWN = {'covered', 'covered-by-other-item', 'covered-by-stringi', 'partial', 'gap', 'out-of-scope', 'skip'}
OPEN_END = ('partial', 'gap')
OUT_OF_SCOPE = ('out-of-scope', 'skip')


def main():
    rows = list(csv.DictReader(io.open(INVENTORY, encoding='utf-8'), delimiter='\t'))
    open_items = json.load(io.open(QUEUE, encoding='utf-8'))['items']
    done_items = [json.loads(line) for line in io.open(DONE, encoding='utf-8') if line.strip()]
    open_ids = {item['id'] for item in open_items}
    all_ids = open_ids | {item['id'] for item in done_items}
    cran_rows = {item['id'] for item in open_items if item['group'] == 'CRAN parity'}

    errors = []
    referenced = collections.Counter()
    statuses = collections.Counter()
    for row in rows:
        where = '%s | %s' % (row['pkg'], row['unit'])
        status = row['status']
        queue = (row.get('queue') or '').strip()
        statuses[status] += 1
        if status not in KNOWN:
            errors.append('%s: unknown status %r' % (where, status))
        if not queue:
            errors.append('%s: has no queue value' % where)
            continue
        if queue in all_ids:
            referenced[queue] += 1
        if status in OPEN_END:
            if queue not in open_ids:
                errors.append('%s: %s unit must name an open row, not %r' % (where, status, queue))
        elif status in OUT_OF_SCOPE:
            if not queue.startswith('out-of-scope:'):
                errors.append('%s: %s unit must carry an out-of-scope reason, not %r' % (where, status, queue))
        else:
            if queue == 'covered':
                continue
            if queue.startswith('out-of-scope:'):
                continue
            if queue not in all_ids:
                errors.append('%s: covered unit names %r, which is no row' % (where, queue))

    unreferenced = sorted(cran_rows - set(referenced))
    for row_id in unreferenced:
        errors.append('open CRAN row %s is not referenced by any inventory unit' % row_id)

    open_units = sum(statuses[s] for s in OPEN_END)
    print('%d units, %d open (gap/partial), %d queue rows referenced, %d open CRAN rows'
          % (len(rows), open_units, len(referenced), len(cran_rows)))
    if errors:
        for error in errors[:25]:
            print('  ' + error, file=sys.stderr)
        if len(errors) > 25:
            print('  ... and %d more' % (len(errors) - 25), file=sys.stderr)
        return 1
    print('the inventory and the work queue are one backlog')
    return 0


if __name__ == '__main__':
    sys.exit(main())
