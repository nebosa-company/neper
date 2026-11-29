"""Render the delivered (`surface:"source"`) catalogue sections from the source.

L263: `docs/module-apis.md` used to be two documents at once -- the plan for what is
not delivered, and a hand-synced copy of what is. A delivered module's section is now
generated from its source instead: adding a declaration to `lib/e` needs no catalogue
edit, and this script is the only writer of those fences. A `surface:"partial"` or
`"spec"` module keeps its hand-written fence, because that fence is the plan.

The rendered fence keeps the section's existing line order and rewrites each line from
the compiler's semantic index, appends declarations it does not have yet, drops ones the
source no longer declares, and leaves compiler seeds the index does not spell untouched.
Running it twice changes nothing.

Usage:
  python scripts/render_module_surfaces.py --compiler BUILD/neper.exe --check
  python scripts/render_module_surfaces.py --compiler BUILD/neper.exe --write
Exit 0 when the catalogue is current (`--check`) or after writing it (`--write`).
"""
import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'scripts'))
import check_module_surfaces as surfaces  # noqa: E402

CATALOGUE = ROOT / 'docs' / 'module-apis.md'


def declared(line):
    match = surfaces.DECLARATION_LINE.match(line)
    return (match.group(1), match.group(2)) if match else None


def render_body(old, compiled, seeds):
    """The fence body from the existing lines, the index and the existing order."""
    seen = set()
    out = []
    changed = dropped = added = 0
    for line in old:
        key = declared(line)
        if key is None:
            out.append(line)
            continue
        signature = compiled.get(key)
        if signature is not None:
            if signature != line:
                changed += 1
            out.append(signature)
            seen.add(key)
        elif key[1] in seeds:
            out.append(line)
        else:
            dropped += 1
    for key, signature in compiled.items():
        if key not in seen:
            out.append(signature)
            added += 1
    while len(out) > 1 and not out[-1].strip() and not out[-2].strip():
        out.pop()
    return out, added, changed, dropped


def edit_for(lines, heading, module, compiled, seeds):
    """(fence_open, fence_close, new_body, summary) for one module's section."""
    fence = heading + 1
    while fence < len(lines):
        if lines[fence].strip() == '```neper':
            break
        if lines[fence].startswith('### ') or lines[fence].startswith('## '):
            return None, '%s: no neper fence' % module
        fence += 1
    if fence >= len(lines):
        return None, '%s: no neper fence' % module
    close = fence + 1
    while close < len(lines) and lines[close].strip() != '```':
        if lines[close].startswith('### ') or lines[close].startswith('## '):
            return None, '%s: unclosed neper fence' % module
        close += 1
    body, added, changed, dropped = render_body(lines[fence + 1:close], compiled, seeds)
    summary = None
    if body != lines[fence + 1:close]:
        summary = '%s: +%d ~%d -%d' % (module, added, changed, dropped)
    return (fence, close, body), summary


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, required=True)
    parser.add_argument('--arch', default='x64')
    parser.add_argument('--os', dest='target_os', default='windows',
                        choices=('windows', 'linux'))
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--write', action='store_true')
    mode.add_argument('--check', action='store_true')
    args = parser.parse_args(argv)

    plan = json.loads((ROOT / 'docs' / 'modules.json').read_text(encoding='utf-8'))
    seeds = surfaces.seeded_intrinsics()
    lines = CATALOGUE.read_text(encoding='utf-8').splitlines()

    headings = {}
    for number, line in enumerate(lines):
        if line.startswith('### `') and line.endswith('`'):
            headings[line[5:-1]] = number

    edits, problems, notes, rendered = [], [], [], 0
    for entry in plan['modules']:
        if entry.get('surface') != 'source':
            continue
        module = entry['name']
        heading = headings.get(module)
        if heading is None:
            # A delivered module no longer needs a catalogue entry (L263).
            notes.append('%s: no section, nothing to render' % module)
            continue
        compiled, failure = surfaces.compiler_declarations(
            args.compiler, module, args.arch, args.target_os)
        if failure:
            problems.append(failure)
            continue
        edit, summary = edit_for(lines, heading, module, compiled,
                                 seeds.get(module, set()))
        if edit is None:
            problems.append(summary)
            continue
        rendered += 1
        if summary:
            edits.append((edit, summary))

    if args.write:
        for (fence, close, body), _summary in sorted(edits, key=lambda e: e[0][0], reverse=True):
            lines[fence + 1:close] = body
        CATALOGUE.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')

    for problem in problems:
        print('FAIL: %s' % problem)
    for note in notes:
        print('note: %s' % note)
    for _edit, summary in edits:
        print(('stale: ' if args.check else 'updated: ') + summary)
    if problems or (args.check and edits):
        return 1
    print('PASS: %d generated source surfaces (%s-%s)%s' %
          (rendered, args.arch, args.target_os,
           ' current' if args.check else ' written'))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
