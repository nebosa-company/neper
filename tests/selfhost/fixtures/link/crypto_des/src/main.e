// `e.crypto.des`: FIPS 81 ECB blocks and the classic walk-through block for DES, the
// SP 800-67 B.1 and keying-option-2 vectors for Triple DES, all both ways; 500 chained
// key/block rounds at each key size against Python cryptography; refused key lengths.
// One exit code each.
use e.os
use e.mem
use e.crypto.des as des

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
    var block = plain
    if key.len == 8usize {
        let (k, e) = des.des_key(key)
        if e != ok { ret false }
        des.des_encrypt_block(&k, block[0..])
        if !same(block[0..], expected[0..]) { ret false }
        des.des_decrypt_block(&k, block[0..])
    } else {
        let (k3, e3) = des.triple_des_key(key)
        if e3 != ok { ret false }
        des.triple_des_encrypt_block(&k3, block[0..])
        if !same(block[0..], expected[0..]) { ret false }
        des.triple_des_decrypt_block(&k3, block[0..])
    }
    ret same(block[0..], plain[0..])
}

// The key is 1, 2, .. n; each round encrypts the block and xors it into the key.
fn chain(n: usize, expected: [8]u8) -> bool {
    var key: [24]u8 = zero
    var i = 0usize
    while i < n {
        key[i] = u8(i + 1usize)
        i += 1usize
    }
    var block: [8]u8 = zero
    var round = 0usize
    while round < 500usize {
        if n == 8usize {
            let (k, e) = des.des_key(key[..n])
            if e != ok { ret false }
            des.des_encrypt_block(&k, block[0..])
        } else {
            let (k3, e3) = des.triple_des_key(key[..n])
            if e3 != ok { ret false }
            des.triple_des_encrypt_block(&k3, block[0..])
        }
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
    let fips_key: [8]u8 = [8]u8{ 1, 35, 69, 103, 137, 171, 205, 239 }
    if !kat(fips_key[0..], [8]u8{ 78, 111, 119, 32, 105, 115, 32, 116 }, [8]u8{ 63, 164, 14, 138, 152, 77, 72, 21 }) { os.exit(1i32) }
    if !kat(fips_key[0..], [8]u8{ 104, 101, 32, 116, 105, 109, 101, 32 }, [8]u8{ 106, 39, 23, 135, 171, 136, 131, 249 }) { os.exit(2i32) }
    if !kat(fips_key[0..], [8]u8{ 102, 111, 114, 32, 97, 108, 108, 32 }, [8]u8{ 137, 61, 81, 236, 75, 86, 59, 83 }) { os.exit(3i32) }
    let walk_key: [8]u8 = [8]u8{ 19, 52, 87, 121, 155, 188, 223, 241 }
    if !kat(walk_key[0..], [8]u8{ 1, 35, 69, 103, 137, 171, 205, 239 }, [8]u8{ 133, 232, 19, 84, 15, 10, 180, 5 }) { os.exit(4i32) }
    let two_key: [16]u8 = [16]u8{ 230, 44, 171, 185, 61, 31, 59, 220, 82, 79, 223, 145, 162, 121, 194, 151 }
    if !kat(two_key[0..], [8]u8{ 221, 22, 179, 208, 4, 6, 154, 179 }, [8]u8{ 138, 221, 189, 34, 144, 229, 101, 206 }) { os.exit(5i32) }
    let three_key: [24]u8 = [24]u8{ 1, 35, 69, 103, 137, 171, 205, 239, 35, 69, 103, 137, 171, 205, 239, 1, 69, 103, 137, 171, 205, 239, 1, 35 }
    if !kat(three_key[0..], [8]u8{ 84, 104, 101, 32, 113, 117, 102, 99 }, [8]u8{ 168, 38, 253, 140, 229, 59, 133, 95 }) { os.exit(6i32) }
    if !chain(8usize, [8]u8{ 201, 179, 84, 201, 163, 45, 66, 74 }) { os.exit(7i32) }
    if !chain(16usize, [8]u8{ 210, 175, 244, 213, 93, 161, 17, 58 }) { os.exit(8i32) }
    if !chain(24usize, [8]u8{ 225, 42, 52, 117, 105, 213, 17, 48 }) { os.exit(9i32) }
    let (short_key, short_error) = des.des_key(three_key[..7])
    if short_error != des.Invalid { os.exit(10i32) }
    let (long_key, long_error) = des.des_key(three_key[0..])
    if long_error != des.Invalid { os.exit(11i32) }
    let (odd_key, odd_error) = des.triple_des_key(three_key[..8])
    if odd_error != des.Invalid { os.exit(12i32) }
    ret ok
}
