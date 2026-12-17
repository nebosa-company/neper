"""1:1 compare of the older Windows dialog bodies: `python -I scripts/looks_1to1.py [--png]`.

Each v3 dialog capture in ref/windows-1to1/dialogs is a whole window with an 8 px invisible frame; its client area (31 px
under the top, 8 px inside the other edges) is searched in the sheet `windows/dialog.png` by least squares on luminance and
compared pixel for pixel: pixels differing by more than 2 levels in any channel, split into `flat` (the reference pixel lies
in a run of 11 or more equal pixels, the structural count of looks_struct) and `other` (glyphs, edges). Prints one line per
body: where it sits in the sheet, the size, the flat and other counts. --png writes <body>-1to1.png (reference, ours, diff) next to the capture sheet in $TMP.
"""
import os
import sys
import tempfile
import numpy as np
from PIL import Image
from scipy.signal import fftconvolve

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import looks_struct  # noqa: E402

LOOKS = os.path.join(HERE, "..", "docs", "ui", "looks")
# Ratchet: `--check` exits 1 when a body's (flat, other) count passes its ceiling here; lower a ceiling when a body is fitted.
CEILING = {"search-search": (510, 261), "view-sort": (2994, 357), "reports-missing-set-cards": (1534, 4701), "help-about": (2278, 52155)}
BODIES = ["search-search", "view-sort", "reports-missing-set-cards", "help-about"]


def locate(sheet, patch):
    h, w = patch.shape
    c = fftconvolve(sheet, patch[::-1, ::-1], mode="valid")
    s2 = fftconvolve(sheet ** 2, np.ones_like(patch), mode="valid")
    ssd = s2 - 2 * c + (patch ** 2).sum()
    y, x = np.unravel_index(ssd.argmin(), ssd.shape)
    return int(x), int(y), float(ssd.min() / patch.size)


COUNTS = {}


def compare(name, sheet_img, write):
    ref = np.asarray(Image.open(os.path.join(LOOKS, "ref", "windows-1to1", "dialogs", name + "@1x.png")).convert("RGB"))
    h, w = ref.shape[:2]
    client = ref[31:h - 8, 8:w - 8]
    sheet = np.asarray(sheet_img.convert("RGB"))
    lum = lambda a: a.astype(float) @ np.array([0.299, 0.587, 0.114])
    x, y, err = locate(lum(sheet), lum(client)[: min(client.shape[0], 220), : min(client.shape[1], 300)])
    ours = sheet[y:y + client.shape[0], x:x + client.shape[1]]
    if ours.shape != client.shape:
        return "%-28s not placed (best at %d,%d)" % (name, x, y)
    off = (np.abs(ours.astype(int) - client.astype(int)).max(axis=2) > 2)
    flat = looks_struct.run_mask(client)
    n_flat, n_other = int((off & flat).sum()), int((off & ~flat).sum())
    if write:
        d = np.zeros_like(client)
        d[off] = (255, 0, 0)
        Image.fromarray(np.concatenate([client, ours, d], axis=1)).save(os.path.join(tempfile.gettempdir(), name + "-1to1.png"))
    COUNTS[name] = (n_flat, n_other)
    return "%-28s at %4d,%4d  %3dx%3d  match err %7.1f  flat off %5d  other off %5d" % (name, x, y, client.shape[1], client.shape[0], err, n_flat, n_other)


if __name__ == "__main__":
    sheets = {"search-search": "dialog", "view-sort": "dialog", "reports-missing-set-cards": "dialog", "deck-properties": "dialog", "help-about": "dialog"}
    img = Image.open(os.path.join(LOOKS, "windows", "dialog.png"))
    for b in BODIES:
        print(compare(b, img, "--png" in sys.argv))
    bad = [b for b in BODIES if b in COUNTS and (COUNTS[b][0] > CEILING[b][0] or COUNTS[b][1] > CEILING[b][1])]
    if "--check" in sys.argv and bad:
        print("over the ceiling:", ", ".join(bad))
        sys.exit(1)
