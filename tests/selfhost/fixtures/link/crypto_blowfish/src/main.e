// `e.crypto.blowfish`: Eric Young's ECB vectors, LockBox's self-test and keys of 8 to 56
// bytes, both ways; 100 chained key/block rounds at 4, 16 and 56 bytes against Python
// cryptography; a key shorter than four bytes equal to its repetition; refused key lengths.
// One exit code each.
use e.os
use e.mem
use e.crypto.blowfish as blowfish

fn same(a: []const u8, b: []const u8) -> bool {
    if a.len != b.len { ret false }
    var i = 0usize
    while i < a.len {
        if a[i] != b[i] { ret false }
        i += 1usize
    }
    ret true
}

fn kat(key: []const u8, plain: [8]u8, expected: [8]u8) -> bool {
    let (bf, e) = blowfish.blowfish_key(key)
    if e != ok { ret false }
    var block = plain
    blowfish.encrypt_block(&bf, block[0..])
    if !same(block[0..], expected[0..]) { ret false }
    blowfish.decrypt_block(&bf, block[0..])
    ret same(block[0..], plain[0..])
}

// The key is 1, 2, .. n; each round encrypts the block and xors it into the key.
fn chain(n: usize, expected: [8]u8) -> bool {
    var key: [56]u8 = zero
    var i = 0usize
    while i < n {
        key[i] = u8(i + 1usize)
        i += 1usize
    }
    var block: [8]u8 = zero
    var round = 0usize
    while round < 100usize {
        let (bf, e) = blowfish.blowfish_key(key[..n])
        if e != ok { ret false }
        blowfish.encrypt_block(&bf, block[0..])
        i = 0usize
        while i < n {
            key[i] = key[i] ^ block[i % 8usize]
            i += 1usize
        }
        round += 1usize
    }
    ret same(block[0..], expected[0..])
}

fn main(a: *mem.Arena, args: []str) -> err {
    let key0: [8]u8 = [8]u8{ 0, 0, 0, 0, 0, 0, 0, 0 }
    if !kat(key0[0..], [8]u8{ 0, 0, 0, 0, 0, 0, 0, 0 }, [8]u8{ 78, 249, 151, 69, 97, 152, 221, 120 }) { os.exit(1i32) }
    let key1: [8]u8 = [8]u8{ 255, 255, 255, 255, 255, 255, 255, 255 }
    if !kat(key1[0..], [8]u8{ 255, 255, 255, 255, 255, 255, 255, 255 }, [8]u8{ 81, 134, 111, 213, 184, 94, 203, 138 }) { os.exit(2i32) }
    let key2: [8]u8 = [8]u8{ 48, 0, 0, 0, 0, 0, 0, 0 }
    if !kat(key2[0..], [8]u8{ 16, 0, 0, 0, 0, 0, 0, 1 }, [8]u8{ 125, 133, 111, 154, 97, 48, 99, 242 }) { os.exit(3i32) }
    let key3: [8]u8 = [8]u8{ 254, 220, 186, 152, 118, 84, 50, 16 }
    if !kat(key3[0..], [8]u8{ 1, 35, 69, 103, 137, 171, 205, 239 }, [8]u8{ 10, 206, 171, 15, 198, 160, 162, 141 }) { os.exit(4i32) }
    let key4: [8]u8 = [8]u8{ 124, 161, 16, 69, 74, 26, 110, 87 }
    if !kat(key4[0..], [8]u8{ 1, 161, 214, 208, 57, 119, 103, 66 }, [8]u8{ 89, 198, 130, 69, 235, 5, 40, 43 }) { os.exit(5i32) }
    let key5: [8]u8 = [8]u8{ 97, 98, 99, 100, 101, 102, 103, 104 }
    if !kat(key5[0..], [8]u8{ 49, 50, 51, 52, 53, 54, 55, 56 }, [8]u8{ 238, 105, 162, 38, 237, 28, 9, 57 }) { os.exit(6i32) }
    let key6: [17]u8 = [17]u8{ 87, 104, 111, 32, 105, 115, 32, 74, 111, 104, 110, 32, 71, 97, 108, 116, 63 }
    if !kat(key6[0..], [8]u8{ 0, 1, 2, 3, 4, 5, 6, 7 }, [8]u8{ 60, 30, 87, 100, 1, 52, 121, 210 }) { os.exit(7i32) }
    let key7: [56]u8 = [56]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56 }
    if !kat(key7[0..], [8]u8{ 254, 220, 186, 152, 118, 84, 50, 16 }, [8]u8{ 230, 78, 34, 234, 51, 90, 205, 97 }) { os.exit(8i32) }
    if !chain(4usize, [8]u8{ 70, 197, 254, 240, 208, 250, 40, 95 }) { os.exit(20i32) }
    if !chain(16usize, [8]u8{ 116, 99, 57, 53, 43, 116, 106, 221 }) { os.exit(21i32) }
    if !chain(56usize, [8]u8{ 130, 155, 6, 183, 104, 34, 183, 60 }) { os.exit(22i32) }
    let one: [1]u8 = [1]u8{ 97 }
    let four: [4]u8 = [4]u8{ 97, 97, 97, 97 }
    let (short, short_error) = blowfish.blowfish_key(one[0..])
    let (long, long_error) = blowfish.blowfish_key(four[0..])
    if short_error != ok || long_error != ok { os.exit(30i32) }
    var left: [8]u8 = zero
    var right: [8]u8 = zero
    blowfish.encrypt_block(&short, left[0..])
    blowfish.encrypt_block(&long, right[0..])
    if !same(left[0..], right[0..]) { os.exit(31i32) }
    var big: [57]u8 = zero
    let (none, none_error) = blowfish.blowfish_key(big[..0])
    if none_error != blowfish.Invalid { os.exit(32i32) }
    let (over, over_error) = blowfish.blowfish_key(big[0..])
    if over_error != blowfish.Invalid { os.exit(33i32) }
    ret ok
}
