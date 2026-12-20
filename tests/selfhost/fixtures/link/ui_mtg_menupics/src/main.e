// The popup menu's pictures are v3's own ilDecker images, not tiles cut from captures: the six items whose pictures once stayed baked
// (Both, Bottom, Align Left, All Cards, Show Indicator, Show Navigator) now resolve through delphiimg.menu_find, an enabled item
// draws its image unchanged, a disabled one draws it faded (grey, a quarter of the opacity).
use e.mem
use e.os
use mtg.delphiimg
use mtg.menupics

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn same_picture(a: *mem.Arena, label: str, code: i32) {
    let id = delphiimg.menu_find(label)
    check(id < 1000usize, code)
    let (art, art_error) = menupics.item_art(a, label, label, true, false)
    check(art_error == ok && art.len == 256usize, code + 1)
    let picture = delphiimg.img(id)
    var k = 0usize
    while k < 256usize {
        check(art[k] == picture[k], code + 2)
        k += 1usize
    }
}

fn main(a: *mem.Arena, args: []str) -> err {
    same_picture(a, "&Both", 10)
    same_picture(a, "&Bottom", 20)
    same_picture(a, "Ali&gn Left", 30)
    same_picture(a, "All Cards", 40)
    same_picture(a, "Show &Indicator", 50)
    same_picture(a, "Show &Navigator", 60)
    let (off, off_error) = menupics.item_art(a, "All Cards", "All Cards", false, false)
    check(off_error == ok && off.len == 256usize, 70)
    var k = 0usize
    var grey = true
    var opaque = false
    while k < 256usize {
        let r = (off[k] >> 16u32) & 255u32
        let g = (off[k] >> 8u32) & 255u32
        let b = off[k] & 255u32
        if r != g || g != b { grey = false }
        if (off[k] >> 24u32) > 64u32 { opaque = true }
        k += 1usize
    }
    check(grey, 71)
    check(!opaque, 72)
    let (none, none_error) = menupics.item_art(a, "No Such Item", "No Such Item", true, false)
    check(none_error == ok && none.len == 0usize, 73)
    ret ok
}
