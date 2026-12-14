// `e.crypto.twofish`: the Twofish paper's vectors at 128, 192 and 256 bits, its
// `ecb_ival.txt` chain to I=49 at each size and LockBox's self-test, each block both
// ways; other key lengths refused. One exit code each.
use e.os
use e.mem
use e.crypto.twofish as twofish

fn same(a: []const u8, b: []const u8) -> bool {
    if a.len != b.len { ret false }
    var i = 0usize
    while i < a.len {
        if a[i] != b[i] { ret false }
        i += 1usize
    }
    ret true
}

fn kat(key: []const u8, plain: [16]u8, expected: [16]u8) -> bool {
    let (k, e) = twofish.twofish_key(key)
    if e != ok { ret false }
    var block = plain
    twofish.encrypt_block(&k, block[0..])
    if !same(block[0..], expected[0..]) { ret false }
    twofish.decrypt_block(&k, block[0..])
    ret same(block[0..], plain[0..])
}

// Each round's key is the last plaintext followed by the previous key; its plaintext is
// the last ciphertext.
fn chain(n: usize, expected: [16]u8) -> bool {
    var key: [32]u8 = zero
    var plain: [16]u8 = zero
    var block: [16]u8 = zero
    var round = 1usize
    while round <= 49usize {
        if round >= 2usize {
            var i = n
            while i > 16usize {
                i -= 1usize
                key[i] = key[i - 16usize]
            }
            i = 0usize
            while i < 16usize {
                key[i] = plain[i]
                i += 1usize
            }
            plain = block
        }
        let (k, e) = twofish.twofish_key(key[..n])
        if e != ok { ret false }
        block = plain
        twofish.encrypt_block(&k, block[0..])
        var back = block
        twofish.decrypt_block(&k, back[0..])
        if !same(back[0..], plain[0..]) { ret false }
        round += 1usize
    }
    ret same(block[0..], expected[0..])
}

fn main(a: *mem.Arena, args: []str) -> err {
    let key0: [16]u8 = [16]u8{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }
    if !kat(key0[0..], [16]u8{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, [16]u8{ 159, 88, 159, 92, 246, 18, 44, 50, 182, 191, 236, 47, 42, 232, 195, 90 }) { os.exit(1i32) }
    let key1: [24]u8 = [24]u8{ 1, 35, 69, 103, 137, 171, 205, 239, 254, 220, 186, 152, 118, 84, 50, 16, 0, 17, 34, 51, 68, 85, 102, 119 }
    if !kat(key1[0..], [16]u8{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, [16]u8{ 207, 209, 210, 229, 169, 190, 156, 223, 80, 31, 19, 184, 146, 189, 34, 72 }) { os.exit(2i32) }
    let key2: [32]u8 = [32]u8{ 1, 35, 69, 103, 137, 171, 205, 239, 254, 220, 186, 152, 118, 84, 50, 16, 0, 17, 34, 51, 68, 85, 102, 119, 136, 153, 170, 187, 204, 221, 238, 255 }
    if !kat(key2[0..], [16]u8{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }, [16]u8{ 55, 82, 123, 224, 5, 35, 52, 184, 159, 12, 252, 202, 232, 124, 250, 32 }) { os.exit(3i32) }
    let key3: [24]u8 = [24]u8{ 174, 129, 9, 191, 218, 133, 193, 242, 197, 3, 139, 52, 237, 105, 27, 255, 58, 246, 247, 206, 91, 211, 94, 241 }
    if !kat(key3[0..], [16]u8{ 137, 63, 214, 123, 152, 197, 80, 7, 53, 113, 189, 99, 18, 99, 252, 120 }, [16]u8{ 22, 67, 79, 201, 200, 132, 26, 99, 213, 135, 0, 181, 87, 142, 143, 103 }) { os.exit(4i32) }
    if !chain(16usize, [16]u8{ 93, 157, 78, 239, 250, 145, 81, 87, 85, 36, 241, 21, 129, 90, 18, 224 }) { os.exit(10i32) }
    if !chain(24usize, [16]u8{ 231, 84, 73, 33, 43, 238, 249, 244, 163, 144, 189, 134, 10, 100, 9, 65 }) { os.exit(11i32) }
    if !chain(32usize, [16]u8{ 55, 254, 38, 255, 28, 246, 97, 117, 245, 221, 244, 195, 59, 151, 162, 5 }) { os.exit(12i32) }
    let big: [33]u8 = zero
    let (none, none_error) = twofish.twofish_key(big[..0])
    if none_error != twofish.Invalid { os.exit(20i32) }
    let (short, short_error) = twofish.twofish_key(big[..15])
    if short_error != twofish.Invalid { os.exit(21i32) }
    let (odd, odd_error) = twofish.twofish_key(big[..17])
    if odd_error != twofish.Invalid { os.exit(22i32) }
    let (over, over_error) = twofish.twofish_key(big[0..])
    if over_error != twofish.Invalid { os.exit(23i32) }
    ret ok
}
