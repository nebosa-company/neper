"""Generates lib/e/ui/delphiimg.e: images of MTG Studio v3 itself, read from the Delphi sources (read-only), as 0xAARRGGBB tiles.

`python scripts/gen_delphiimg.py [MTG_STUDIO_V3_DIR]` (default D:/repos/mtg.studio.src/version-3). Sources: bin/data/png/symbols/*_Symbol.png
(the mana coins, loaded as resources) and the TcxImageList `ilDecker` of src/mtgstudio/ui/vcl/main.vcl.data.dfm (Image.Data is a
length-prefixed BMP, or a bare PNG). Add an image by appending to PICKS."""
import io
import os
import re
import sys
from PIL import Image

ROOT = sys.argv[1] if len(sys.argv) > 1 else "D:/repos/mtg.studio.src/version-3"
DFM = ROOT + "/src/mtgstudio/ui/vcl/main.vcl.data.dfm"
HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
APP_OUT = os.path.join(HERE, "examples", "mtg", "lib", "mtg", "delphiimg.e")
LIB_OUT = os.path.join(HERE, "lib", "e", "ui", "gridpics.e")
# the pictures the grid's own dialogs draw (DevExpress's Rules Manager buttons) go to the library
# (e.ui.gridpics, ids in this order); every other picture is the application's (mtg.delphiimg, ids keep their PICKS index, the library's are left empty)
LIB = ["RuleNew", "RuleEdit", "RuleDelete", "RuleUp", "RuleDown", "RuleEditOff", "RuleDeleteOff", "RuleUpOff", "RuleDownOff"]
# (name, kind, source): kind "symbol" = bin/data/png/symbols/<source>.png, "decker" = ilDecker image index
PICKS = [
    ("White", "symbol", "White_Symbol"), ("Blue", "symbol", "Blue_Symbol"), ("Black", "symbol", "Black_Symbol"),
    ("Red", "symbol", "Red_Symbol"), ("Green", "symbol", "Green_Symbol"), ("Colorless", "symbol", "Colorless_Symbol"),
    ("SortZA", "decker", 162), ("SortAZ", "decker", 163),
    ("ArrowsRightOff", "off", 49), ("ArrowsLeftOff", "off", 50),
    ("ImportanceLow", "decker", 68), ("ImportanceAverage", "decker", 69), ("ImportanceHigh", "decker", 70),
    ("TabColors", "decker", 224), ("TabEditions", "decker", 223), ("TabAnalyser", "decker", 225), ("TabProduct", "decker", 112),
    ("TabPower", "decker", 111), ("TabProbability", "decker", 226), ("TabSlots", "decker", 24), ("TabHand", "decker", 213), ("TabAdvanced", "decker", 104),
    ("MsgWarning", "decker", 205),
    # the Options page list (the ilDecker index of each page, options.vcl.form.dfm; Decks, Rules, Prices, Defaults and Morph were found by matching the 100 % Options capture)
    ("OptInterface", "decker", 198), ("OptDecks", "decker", 199), ("OptShortcuts", "decker", 200), ("OptPasswords", "decker", 201), ("OptInternet", "decker", 102),
    ("OptRules", "decker", 222), ("OptPrices", "decker", 228), ("OptGrids", "decker", 158), ("OptDefaults", "decker", 115), ("OptCardArt", "decker", 149), ("OptMorph", "decker", 40),
    # the Options shortcut table's row pictures: the ilDecker image of each row's action (the capture shows them resampled by its DPI scale)
    ("OptRow0", "decker", 0), ("OptRow1", "decker", 1), ("OptRow2", "decker", 2), ("OptRow3", "decker", 4), ("OptRow4", "decker", 5), ("OptRow5", "decker", 6), ("OptRow6", "decker", 7),
    ("OptRow7", "decker", 148), ("OptRow8", "decker", 62), ("OptRow9", "decker", 59), ("OptRow10", "decker", 223), ("OptRow14", "decker", 57), ("OptRow16", "decker", 65),
    # the application icon of the dialogs' title bars (the 16 px icon of mtgstudio.exe, which no .ico in the sources carries)
    ("AppIcon", "exeicon", "bin/mtgstudio.exe"),
    # the Conditional Formatting Rules Manager's buttons: ilImages of DevExpress's own dialog (create, edit, delete, move up, move down), the three that can be disabled also greyed
    ("RuleNew", "dxlist", 0), ("RuleEdit", "dxlist", 1), ("RuleDelete", "dxlist", 2), ("RuleUp", "dxlist", 3), ("RuleDown", "dxlist", 4),
    ("RuleEditOff", "dxlistoff", 1), ("RuleDeleteOff", "dxlistoff", 2), ("RuleUpOff", "dxlistoff", 3), ("RuleDownOff", "dxlistoff", 4),
    # the Options Card Art page's move buttons (the glyphs of btnUp and btnDown: normal, then disabled)
    ("MoveUp", "glyph", ("options/card_art.vcl.form.dfm", "btnUp", 0)), ("MoveUpOff", "glyph", ("options/card_art.vcl.form.dfm", "btnUp", 1)),
    ("MoveDown", "glyph", ("options/card_art.vcl.form.dfm", "btnDown", 0)), ("MoveDownOff", "glyph", ("options/card_art.vcl.form.dfm", "btnDown", 1)),
    # the Deck Properties grid's Land, Crea and Spell headers (ImageIndex 116 to 118 of erTypeBreakdown, ilDecker)
    ("TypeLand", "decker", 116), ("TypeCrea", "decker", 117), ("TypeSpell", "decker", 118),
]
# the legality letters of the Deck Properties grid and the data grid's legality column: bin/data/bmp/legality/letters/<format>_<state>.bmp (15 x 18, the
# LEGALITY_LETTERS_* resources), in the order format (Standard, Modern, Extended, Legacy, Vintage) then state (legal, banned, restricted, has_legal_reprint)
for _format in ("standard", "modern", "extended", "legacy", "vintage"):
    for _state in ("legal", "banned", "restricted", "has_legal_reprint"):
        PICKS.append(("Leg_%s_%s" % (_format, _state), "legality", "%s_%s" % (_format, _state)))
# FastReport's preview toolbar (PREVIEWBUTTONS of frxPreview.res, a gzipped 448 x 32 strip of 16 x 16 cells, 192,192,192 transparent), by ImageList index:
# Save, Print, Find, page settings, First, Prior, Next, Last, Zoom in, Zoom out, Edit
for _name, _at in (("Save", 1), ("Print", 2), ("Find", 4), ("Margins", 7), ("First", 8), ("Prior", 9), ("Next", 10), ("Last", 11), ("ZoomIn", 15), ("ZoomOut", 16), ("Edit", 21)):
    PICKS.append(("Frx_" + _name, "frx", _at))
# the main window's toolbars (bmStandard, bmCards, bmSearch, bmHelp of main.vcl.form.dfm, the ilDecker index of each button's action): the enabled ones as they are, the
# disabled ones through DevExpress's disabled picture ("off"); the order is the bars', and `Bar<n>` / `Bar<n>Off` is the ilDecker index n
BAR_ON = (127, 74, 30, 3, 110)
BAR_OFF = (0, 1, 2, 5, 6, 62, 59, 223, 38, 66, 41, 42, 53, 45, 208, 217, 209, 31, 32, 33)
for _n in BAR_ON:
    PICKS.append(("Bar%d" % _n, "decker", _n))
for _n in BAR_OFF:
    PICKS.append(("Bar%dOff" % _n, "baroff", _n))
# the main menu's second row: Reset All Filters (acSearchResetAllFilters, ilDecker 89), enabled
PICKS.append(("Bar89", "decker", 89))
# the pictures of the left panel's two bottom tabs (pcDecks of main.vcl.form.dfm, matched against the capture)
PICKS.append(("Tab212", "decker", 212))
PICKS.append(("Tab228", "decker", 228))
# the picture of a saved deck's tab in the decks page control (IMG_DECK_SAVED, ilDecker 0)
PICKS.append(("DeckSaved", "decker", 0))
# the red dot of the deck grid's indicator column: TIndicatorPainter draws THintType.Error = ilDecker 206 for a banned card
PICKS.append(("IndicatorError", "decker", 206))
# the Cards bar's Up and Down buttons enabled (ilDecker 208 and 217; the bar shows them greyed, ids 114 and 115, until a card is selected)
PICKS.append(("Bar208", "decker", 208))
PICKS.append(("Bar217", "decker", 217))
# the grid navigator's arrows (cxGrid's navigator in v3 draws ilDecker 52, 50, 51, 47, 49, 48 for First, Previous page, Previous, Next, Next page and Last; matched against
# the 1:1 captures' buttons to 0.1 to 0.2 levels), enabled as they are and disabled through DevExpress's disabled picture ("off", 2.7 to 3.3 levels off the captured tiles)
NAV = (52, 50, 51, 47, 49, 48)
for _n in NAV:
    PICKS.append(("Nav%d" % _n, "decker", _n))
for _n in NAV:
    PICKS.append(("Nav%dOff" % _n, "off", _n))
PICKS.append(("NavFunnel", "decker", 127))
# the popup menus' pictures: each item's label to the ilDecker image it shows (scripts/menu_pictures.tsv, matched exactly against the pictures cut from the menu
# captures, a disabled item's picture being the same image faded to 25 % grey: gen_delphiimg's `faded`); the application's menus read them through menu_find
MENU = {}
for _line in open("scripts/menu_pictures.tsv", encoding="utf-8"):
    _label, _k = _line.rstrip("\n").split("\t")
    MENU[_label] = int(_k)
# the eBay Sales item's picture: the eBay logo, which is v3's favicon (matched exactly against the cut menu tile)
PICKS.append(("EbayLogo", "ico", "graphics/favicon.ico"))
# the grid header's favourite star (the Favorite column): ilDecker 91
PICKS.append(("FavStar", "decker", 91))
_have = {p[2]: i for i, p in enumerate(PICKS) if p[1] == "decker"}
for _k in sorted(set(MENU.values())):
    if _k not in _have:
        PICKS.append(("Menu%d" % _k, "decker", _k))
        _have[_k] = len(PICKS) - 1
# the Card Art list's MTG Studio Download picture (ilDecker 188, a bitmap keyed on magenta); the local folder is OptCardArt (149)
PICKS.append(("CardArtDownload", "keyed", 188))
FRX_RES = "D:/tools/FastReport 2023-2 VCL Enterprise D12/Sources/FastReport/VCL/Sources/frxPreview.res"


# the Filter dialog's Cards page: the multicolour coin (the other coins are ids 0 to 5)
PICKS.append(("Multicolor", "symbol", "Multicolor"))

# the Filter dialog's Rarity, Card Type and Power/Toughness pictures: the Picture.Data of the TImages of filter.vcl.form.dfm
for _n in ("Common", "Uncommon", "Rare", "Timeshifted", "MythicRare", "Bonus", "Special", "Artifact2", "ArtifactCreature", "ArtifactLand", "Character2", "Creature", "EnchantSomething", "Enchantment", "EnchantmentCreature", "Instant", "Land2", "LegendaryArtifact", "Plane", "Planeswalker", "Sorcery", "Token", "Conspiracy", "Basic", "Snow", "Tribal", "World", "Power", "Toughness"):
    PICKS.append(("Filter_" + _n, "timage", "img" + _n))

def frx_strip():
    import gzip, struct
    b = open(FRX_RES, "rb").read()
    o = 0
    while o < len(b):
        ds, hs = struct.unpack_from("<II", b, o)
        p = o + 8
        for _ in range(2):
            if struct.unpack_from("<H", b, p)[0] == 0xFFFF:
                p += 4
            else:
                while struct.unpack_from("<H", b, p)[0] != 0:
                    p += 2
                p += 2
        if b[p - 4:p].startswith(b"\x00") or True:
            name_end = o + 8
        data = b[o + hs:o + hs + ds]
        if data[:2] == b"\x1f\x8b":
            return Image.open(io.BytesIO(gzip.decompress(data))).convert("RGB")
        o = (o + hs + ds + 3) & ~3
    raise SystemExit("no PREVIEWBUTTONS")


def disabled(im):
    """DevExpress's disabled picture: grey 0.0419 r + 0.4237 g + 0.1220 b + 103 (fitted on the captured Start Hand buttons, at most 0.7 level off), alpha kept."""
    out = Image.new("RGBA", im.size)
    for y in range(im.size[1]):
        for x in range(im.size[0]):
            r, g, b, a = im.getpixel((x, y))
            v = max(0, min(255, int(round(0.0419 * r + 0.4237 * g + 0.1220 * b + 103))))
            out.putpixel((x, y), (v, v, v, a))
    return out


def disabled_bar(im):
    """The dxBar's disabled picture: v3 sets ImageOptions.MakeDisabledImagesFaded, so DevExpress draws idmFaded (cxGraphics.pas: btmFade, FadeMap = grey 0.299 r + 0.587 g
    + 0.114 b at constant alpha 64): the grey over the bar face at 64/255 of the pixel's own alpha. Fitted on the toolbar capture's disabled tiles with an rms of 0.28."""
    out = Image.new("RGBA", im.size)
    for y in range(im.size[1]):
        for x in range(im.size[0]):
            r, g, b, a = im.getpixel((x, y))
            v = max(0, min(255, int(round(0.299 * r + 0.587 * g + 0.114 * b))))
            out.putpixel((x, y), (v, v, v, int(round(a * 64 / 255))))
    return out


DX_RULES = "D:/tools/DevExpress VCL 23.2.6/VCL/ExpressSpreadSheet Core/Sources/dxSpreadSheetConditionalFormattingRulesManagerDialog.dfm"


def dxlist(path, index):
    """Image `index` of the TcxImageList `ilImages` of a DevExpress .dfm: its Bitmap is a TImageList stream (a short header) then one BMP of 16 px tiles, four a row."""
    t = open(path, encoding="latin-1").read()
    t = t[t.index("object ilImages: TcxImageList"):]
    h = "".join(x.strip() for x in t[t.index("Bitmap = {") + 10:t.index("}")].split("\n"))
    b = bytes.fromhex(h)
    sheet = bmp32(b[b.index(b"BM"):])
    c, r = index % 4, index // 4
    return sheet.crop((c * 16, r * 16, c * 16 + 16, r * 16 + 16))


def glyph(form, obj, frame):
    """Frame `frame` (16 px, side by side: normal, disabled, pressed) of the OptionsImage.Glyph of button `obj` in a v3 form .dfm."""
    t = open("%s/src/mtgstudio/ui/vcl/%s" % (ROOT, form), encoding="latin-1").read()
    i = t.index("object %s:" % obj)
    j = t.index("OptionsImage.Glyph.Data = {", i) + len("OptionsImage.Glyph.Data = {")
    h = "".join(x.strip() for x in t[j:t.index("}", j)].split("\n"))
    return bmp32(bytes.fromhex(h)).crop((frame * 16, 0, frame * 16 + 16, 16))


def timage(obj):
    """The Picture.Data of TImage `obj` of filter.vcl.form.dfm: a class name, then a PNG or a BMP."""
    t = open(ROOT + "/src/mtgstudio/ui/vcl/filter.vcl.form.dfm", encoding="latin-1").read()
    j = t.index("Picture.Data = {", t.index("object %s: TImage" % obj)) + len("Picture.Data = {")
    b = bytes.fromhex("".join(x.strip() for x in t[j:t.index("}", j)].split("\n")))
    at = b.find(bytes.fromhex("89504e47"))
    if at >= 0:
        return Image.open(io.BytesIO(b[at:])).convert("RGBA")
    return bmp32(b[b.index(b"BM"):])


def decker():
    lines = open(DFM, encoding="latin-1").read().split("\n")
    out, on, i = [], False, 0
    while i < len(lines):
        t = lines[i]
        if re.match(r"^\s*object (\w+): TcxImageList", t):
            on = "ilDecker" in t
        elif re.match(r"^  object ", t):
            on = False
        if on and t.strip() == "Image.Data = {":
            h = ""
            i += 1
            while True:
                s = lines[i].strip()
                h += s.rstrip("}")
                if s.endswith("}"):
                    break
                i += 1
            b = bytes.fromhex(h)
            out.append(b if b[:4] == bytes.fromhex("89504e47") else b[4:])
        i += 1
    return out


def bmp32(b):
    """A 32 bpp BMP whose fourth byte is a premultiplied alpha (PIL reads it as opaque); a PNG and other depths go through PIL."""
    if b[:2] != b"BM" or int.from_bytes(b[28:30], "little") != 32:
        return Image.open(io.BytesIO(b)).convert("RGBA")
    w, h = int.from_bytes(b[18:22], "little"), int.from_bytes(b[22:26], "little", signed=True)
    off = int.from_bytes(b[10:14], "little")
    im = Image.new("RGBA", (w, abs(h)))
    # a bitmap whose alpha bytes are all zero is a colour-keyed one (magenta = transparent), not an empty one
    keyed = not any(b[off + i * 4 + 3] for i in range(w * abs(h)))
    for y in range(abs(h)):
        row = (abs(h) - 1 - y) if h > 0 else y
        for x in range(w):
            o = off + (row * w + x) * 4
            bl, g, r, a = b[o], b[o + 1], b[o + 2], b[o + 3]
            if keyed:
                a = 0 if (r, g, bl) == (255, 0, 255) else 255
            if 0 < a < 255:
                r, g, bl = min(255, r * 255 // a), min(255, g * 255 // a), min(255, bl * 255 // a)
            im.putpixel((x, y), (r, g, bl, a))
    return im


def exe_icon(path, large=False):
    """The first small (or, `large`, 32 px) icon of a Windows executable (ExtractIconEx through PowerShell), as RGBA."""
    import subprocess
    import tempfile
    out = os.path.join(tempfile.gettempdir(), "delphiimg-exe-icon.png")
    ps = ("Add-Type -AssemblyName System.Drawing; Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; "
          "public class IX { [DllImport(\"shell32.dll\")] public static extern uint ExtractIconEx(string f,int i,IntPtr[] l,IntPtr[] s,uint n); }'; "
          "$l=New-Object IntPtr[] 1; $s=New-Object IntPtr[] 1; [void][IX]::ExtractIconEx('%s',0,$l,$s,1); "
          "[System.Drawing.Icon]::FromHandle($%s[0]).ToBitmap().Save('%s')") % (path.replace("/", "\\"), "l" if large else "s", out)
    subprocess.run(["powershell", "-NoProfile", "-Command", ps], check=True)
    return Image.open(out).convert("RGBA")


def main():
    dk = decker()
    ims = []
    for name, kind, src in PICKS:
        if kind == "symbol":
            im = Image.open("%s/bin/data/png/symbols/%s.png" % (ROOT, src)).convert("RGBA")
        elif kind == "dxlist":
            im = dxlist(DX_RULES, src)
        elif kind == "dxlistoff":
            im = disabled(dxlist(DX_RULES, src))
        elif kind == "glyph":
            im = glyph(src[0], src[1], src[2])
        elif kind == "legality":
            im = Image.open("%s/bin/data/bmp/legality/letters/%s.bmp" % (ROOT, src)).convert("RGBA")
        elif kind == "frx":
            strip = frx_strip()
            cell = strip.crop((16 * (src % 28), 16 * (src // 28), 16 * (src % 28) + 16, 16 * (src // 28) + 16))
            im = Image.new("RGBA", cell.size)
            for yy in range(16):
                for xx in range(16):
                    p = cell.getpixel((xx, yy))
                    im.putpixel((xx, yy), p + (0 if p == (192, 192, 192) else 255,))
        elif kind == "ico":
            ico = Image.open("%s/%s" % (ROOT, src))
            im = ico.ico.getimage((16, 16)).convert("RGBA")
        elif kind == "exeicon":
            im = exe_icon("%s/%s" % (ROOT, src))
        elif kind == "off":
            im = disabled(bmp32(dk[src]))
        elif kind == "timage":
            im = timage(src)
        elif kind == "keyed":
            im = bmp32(dk[src])
            for yy in range(im.height):
                for xx in range(im.width):
                    if im.getpixel((xx, yy))[:3] == (255, 0, 255):
                        im.putpixel((xx, yy), (255, 0, 255, 0))
        elif kind == "baroff":
            im = disabled_bar(bmp32(dk[src]))
        else:
            im = bmp32(dk[src])
        ims.append((name, im))
    by_name = dict(ims)
    app = [(i, name, im) for i, (name, im) in enumerate(ims) if name not in LIB]
    lib = [(i, name, by_name[name]) for i, name in enumerate(LIB)]
    emit(APP_OUT, "// Generated by scripts/gen_delphiimg.py from the MTG Studio v3 sources (bin/data/png/symbols, ilDecker of main.vcl.data.dfm, mtgstudio.exe); edit the script.\n"
         "// The ids are the PICKS indexes; the ones the grid's dialogs draw (the Sort pictures and DevExpress's Rules Manager buttons) are e.ui.gridpics and stand empty here.\n\nuse e.str as strs", len(ims), app, big=exe_icon("%s/bin/mtgstudio.exe" % ROOT, True), extra=menu_find_lines() + opt_page_lines() + star_lines())
    emit(LIB_OUT, "// Generated by scripts/gen_delphiimg.py: the pictures the grid's own dialogs draw,\n"
         "// the Conditional Formatting Rules Manager's buttons (ilImages of DevExpress's dialog, the greyed ones computed); edit the script.", len(lib), lib)


def menu_find_lines():
    out = ["", "// The picture of the popup menu item `label` (an ilDecker image: id for img), 1000 when v3 has none from there.", "fn menu_find(label: str) -> usize {"]
    for label in sorted(MENU):
        out.append('    if strs.eq(label, "%s") { ret %dusize }' % (label.replace('"', '\\"'), _have[MENU[label]]))
    out.append('    if strs.eq(label, "eBay Sales...") { ret %dusize }' % [i for i, p in enumerate(PICKS) if p[0] == "EbayLogo"][0])
    out.append("    ret 1000usize\n}")
    return out


OPT_PAGES = ["OptInterface", "OptDecks", "OptShortcuts", "OptPasswords", "OptInternet", "OptRules", "OptPrices", "OptGrids", "OptDefaults", "OptCardArt", "OptMorph"]


def opt_page_lines():
    ids = {p[0]: i for i, p in enumerate(PICKS)}
    out = ["", "// The picture of Options page n (0 Interface, 1 Decks, 2 Shortcuts, 3 Passwords, 4 Internet Authentication, 5 Rules, 6 Prices, 7 Grids, 8 Defaults, 9 Card Art, 10 Morph).", "fn opt_page(n: usize) -> usize {"]
    for n, name in enumerate(OPT_PAGES):
        out.append("    if n == %dusize { ret %dusize }" % (n, ids[name]))
    out.append("    ret 1000usize\n}")
    return out


def star_lines():
    ids = {p[0]: i for i, p in enumerate(PICKS)}
    return ["", "// The picture a star column's header shows (the Favorite column).", "fn fav_star() -> usize { ret %dusize }" % ids["FavStar"],
            "", "// The Card Art list's pictures: a local folder (OptCardArt) and the MTG Studio download.", "fn card_art_folder() -> usize { ret %dusize }" % ids["OptCardArt"],
            "fn card_art_download() -> usize { ret %dusize }" % ids["CardArtDownload"]]


def emit(path, header, count, items, big=None, extra=None):
    lines = [header, "", "fn img_count() -> usize { ret %dusize }" % count]
    for fn, key in (("img_w", 0), ("img_h", 1)):
        lines.append("fn %s(id: usize) -> usize {" % fn)
        for i, _, im in items:
            lines.append("    if id == %dusize { ret %dusize }" % (i, im.size[key]))
        lines.append("    ret 0usize\n}")
    lines.append("fn img(id: usize) -> [324]u32 {")
    for i, name, im in items:
        px = []
        for r, g, b, a in im.get_flattened_data() if hasattr(im, "get_flattened_data") else im.getdata():
            px.append("0x%02X%02X%02X%02Xu32" % (a, r, g, b))
        px += ["0u32"] * (324 - len(px))
        lines.append("    // %s" % name)
        lines.append("    if id == %dusize { ret [324]u32{ %s } }" % (i, ", ".join(px)))
    lines.append("    var none: [324]u32 = zero\n    ret none\n}")
    if big is not None:
        # the application's own 32 px icon (the Deck Properties form shows the .deck association's icon): too big for a 324 px tile
        bpx = ["0x%02X%02X%02X%02Xu32" % (a, r, g, b) for r, g, b, a in (big.get_flattened_data() if hasattr(big, "get_flattened_data") else big.getdata())]
        lines.append("fn big_w() -> usize { ret %dusize }" % big.size[0])
        lines.append("fn big_h() -> usize { ret %dusize }" % big.size[1])
        lines.append("fn big() -> [%d]u32 {\n    ret [%d]u32{ %s }\n}" % (len(bpx), len(bpx), ", ".join(bpx)))
    if extra:
        lines += extra
    open(path, "w", encoding="utf-8", newline="\n").write("\n".join(lines) + "\n")
    print(len(items), "images ->", os.path.relpath(path))


main()
