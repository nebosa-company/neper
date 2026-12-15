// The edition names of the Missing Set Cards list keep v3's colours in the light palette and read at 4.5:1 or
// better on the dark list face #222222 in the Windows Dark palette (they stood at 2.3 to 2.9:1).
use e.gfx.paint
use e.mem
use e.os
use e.ui.dlggrid as dlg
use e.ui.gridlook as gl
use e.ui.style

fn check(holds: bool, code: i32) {
    if !holds { os.exit(code) }
}

fn main(a: *mem.Arena, args: []str) -> err {
    var row = 0usize
    style.set_windark(false)
    while row < 13usize {
        let (ink, has) = dlg.miss_ink(zero, row)
        check(has, 1)
        check(style.contrast_ratio(ink, style.hex_raw(0xFFFFFFu32)) >= 1.0, 2)
        row += 1usize
    }
    let (light_red, light_has) = dlg.miss_ink(zero, 1usize)
    let want = gl.rgb(0xFF0000u32)
    check(light_has && light_red.red == want.red && light_red.green == want.green && light_red.blue == want.blue, 3)
    style.set_windark(true)
    row = 0usize
    while row < 13usize {
        let (ink, has) = dlg.miss_ink(zero, row)
        check(has, 10)
        check(style.contrast_ratio(ink, style.hex_raw(0x222222u32)) >= 4.5, 20 + i32(row))
        row += 1usize
    }
    style.set_windark(false)
    os.exit(0)
    ret ok
}
