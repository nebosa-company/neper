// The pictures of MTG Studio's popup menu items: v3's own ilDecker image of each (mtg.delphiimg.menu_find), a disabled item's faded; the seven pictures that come
// from other image lists stay baked in mtg.winmenuicon.
use e.mem
use mtg.delphiimg
use mtg.winmenuicon

// DevExpress's faded picture: the pixel's luma at a quarter of its opacity.
fn faded(px: u32) -> u32 {
    let alpha = px >> 24u32
    let r = (px >> 16u32) & 255u32
    let g = (px >> 8u32) & 255u32
    let b = px & 255u32
    let luma = (r * 299u32 + g * 587u32 + b * 114u32 + 500u32) / 1000u32
    let quarter = (alpha + 2u32) / 4u32
    ret (quarter << 24u32) | (luma << 16u32) | (luma << 8u32) | luma
}

// The 16 x 16 picture (0xAARRGGBB, 256 words) of the item `label` (or `bare`, its spelling without the marks), none when v3 has none for it.
fn item_art(a: *mem.Arena, label: str, bare: str, enabled: bool, framed: bool) -> ([]const u32, err) {
    var id = delphiimg.menu_find(label)
    if id >= 1000usize { id = delphiimg.menu_find(bare) }
    var cut = winmenuicon.find(label, !enabled, framed)
    if cut >= 1000usize { cut = winmenuicon.find(bare, !enabled, framed) }
    if id >= 1000usize && cut >= 1000usize { ret (zero, ok) }
    let (art, art_error) = mem.alloc[u32](a, 256usize)
    if art_error != ok { ret (zero, art_error) }
    var k = 0usize
    if id < 1000usize {
        let picture = delphiimg.img(id)
        while k < 256usize {
            art[k] = picture[k]
            if !enabled { art[k] = faded(picture[k]) }
            k += 1usize
        }
    } else {
        let atlas = winmenuicon.atlas()
        while k < 256usize {
            art[k] = atlas[cut * 256usize + k]
            k += 1usize
        }
    }
    ret (art[0usize..256usize], ok)
}
