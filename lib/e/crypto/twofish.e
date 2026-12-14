// Twofish (Schneier et al., 1998): 16-byte blocks in place, both directions, keys of 16,
// 24 or 32 bytes. The S-boxes depend on the key and are indexed by secret bytes, so it is
// not constant-time. Modes are in `e.crypto.modes`.

error Invalid

// `k` holds the 40 whitening and round words, `s` the four key-dependent S-boxes already
// multiplied through the MDS matrix.
type Twofish = struct { k: [40]u32, s: [1024]u32 }

fn q0_table() -> str { ret "\xa9\x67\xb3\xe8\x04\xfd\xa3\x76\x9a\x92\x80\x78\xe4\xdd\xd1\x38\x0d\xc6\x35\x98\x18\xf7\xec\x6c\x43\x75\x37\x26\xfa\x13\x94\x48\xf2\xd0\x8b\x30\x84\x54\xdf\x23\x19\x5b\x3d\x59\xf3\xae\xa2\x82\x63\x01\x83\x2e\xd9\x51\x9b\x7c\xa6\xeb\xa5\xbe\x16\x0c\xe3\x61\xc0\x8c\x3a\xf5\x73\x2c\x25\x0b\xbb\x4e\x89\x6b\x53\x6a\xb4\xf1\xe1\xe6\xbd\x45\xe2\xf4\xb6\x66\xcc\x95\x03\x56\xd4\x1c\x1e\xd7\xfb\xc3\x8e\xb5\xe9\xcf\xbf\xba\xea\x77\x39\xaf\x33\xc9\x62\x71\x81\x79\x09\xad\x24\xcd\xf9\xd8\xe5\xc5\xb9\x4d\x44\x08\x86\xe7\xa1\x1d\xaa\xed\x06\x70\xb2\xd2\x41\x7b\xa0\x11\x31\xc2\x27\x90\x20\xf6\x60\xff\x96\x5c\xb1\xab\x9e\x9c\x52\x1b\x5f\x93\x0a\xef\x91\x85\x49\xee\x2d\x4f\x8f\x3b\x47\x87\x6d\x46\xd6\x3e\x69\x64\x2a\xce\xcb\x2f\xfc\x97\x05\x7a\xac\x7f\xd5\x1a\x4b\x0e\xa7\x5a\x28\x14\x3f\x29\x88\x3c\x4c\x02\xb8\xda\xb0\x17\x55\x1f\x8a\x7d\x57\xc7\x8d\x74\xb7\xc4\x9f\x72\x7e\x15\x22\x12\x58\x07\x99\x34\x6e\x50\xde\x68\x65\xbc\xdb\xf8\xc8\xa8\x2b\x40\xdc\xfe\x32\xa4\xca\x10\x21\xf0\xd3\x5d\x0f\x00\x6f\x9d\x36\x42\x4a\x5e\xc1\xe0" }

fn q1_table() -> str { ret "\x75\xf3\xc6\xf4\xdb\x7b\xfb\xc8\x4a\xd3\xe6\x6b\x45\x7d\xe8\x4b\xd6\x32\xd8\xfd\x37\x71\xf1\xe1\x30\x0f\xf8\x1b\x87\xfa\x06\x3f\x5e\xba\xae\x5b\x8a\x00\xbc\x9d\x6d\xc1\xb1\x0e\x80\x5d\xd2\xd5\xa0\x84\x07\x14\xb5\x90\x2c\xa3\xb2\x73\x4c\x54\x92\x74\x36\x51\x38\xb0\xbd\x5a\xfc\x60\x62\x96\x6c\x42\xf7\x10\x7c\x28\x27\x8c\x13\x95\x9c\xc7\x24\x46\x3b\x70\xca\xe3\x85\xcb\x11\xd0\x93\xb8\xa6\x83\x20\xff\x9f\x77\xc3\xcc\x03\x6f\x08\xbf\x40\xe7\x2b\xe2\x79\x0c\xaa\x82\x41\x3a\xea\xb9\xe4\x9a\xa4\x97\x7e\xda\x7a\x17\x66\x94\xa1\x1d\x3d\xf0\xde\xb3\x0b\x72\xa7\x1c\xef\xd1\x53\x3e\x8f\x33\x26\x5f\xec\x76\x2a\x49\x81\x88\xee\x21\xc4\x1a\xeb\xd9\xc5\x39\x99\xcd\xad\x31\x8b\x01\x18\x23\xdd\x1f\x4e\x2d\xf9\x48\x4f\xf2\x65\x8e\x78\x5c\x58\x19\x8d\xe5\x98\x57\x67\x7f\x05\x64\xaf\x63\xb6\xfe\xf5\xb7\x3c\xa5\xce\xe9\x68\x44\xe0\x4d\x43\x69\x29\x2e\xac\x15\x59\xa8\x0a\x9e\x6e\x47\xdf\x34\x35\x6a\xcf\xdc\x22\xc9\xc0\x9b\x89\xd4\xed\xab\x12\xa2\x0d\x52\xbb\x02\x2f\xa9\xd7\x61\x1e\xb4\x50\x04\xf6\xc2\x16\x25\x86\x56\x55\x09\xbe\x91" }

// The MDS and Reed-Solomon matrices, row by row.
fn mds_rows() -> str { ret "\x01\xef\x5b\x5b\x5b\xef\xef\x01\xef\x5b\x01\xef\xef\x01\xef\x5b" }

fn rs_rows() -> str { ret "\x01\xa4\x55\x87\x5a\x58\xdb\x9e\xa4\x56\x82\xf3\x1e\xc6\x68\xe5\x02\xa1\xfc\xc1\x47\xae\x3d\x19\xa4\x55\x87\x5a\x58\xdb\x9e\x03" }

// Multiplication in GF(2^8) modulo the degree-8 polynomial `poly`.
fn gf_mul(a: u32, b: u32, poly: u32) -> u32 {
    var x = a
    var y = b
    var r = 0u32
    while y != 0u32 {
        if (y & 1u32) != 0u32 { r = r ^ x }
        x = x << 1u32
        if (x & 256u32) != 0u32 { x = x ^ poly }
        y = y >> 1u32
    }
    ret r
}

fn byte_of(word: u32, i: usize) -> u32 { ret (word >> u32(8usize * i)) & 255u32 }

fn permute(which: u32, x: u32) -> u32 {
    if which == 0u32 { ret u32(q0_table()[usize(x)]) }
    ret u32(q1_table()[usize(x)])
}

// Byte `lane` of the paper's h before the matrix: q permutations alternated with the key
// bytes of `l[0..n]`, `n` being 2, 3 or 4. Bit `lane` of each mask picks q1.
fn h_byte(x: u32, lane: usize, l: [4]u32, n: usize) -> u32 {
    let bit = u32(lane)
    var y = x
    if n == 4usize { y = permute((9u32 >> bit) & 1u32, y) ^ byte_of(l[3usize], lane) }
    if n >= 3usize { y = permute((3u32 >> bit) & 1u32, y) ^ byte_of(l[2usize], lane) }
    y = permute((10u32 >> bit) & 1u32, y) ^ byte_of(l[1usize], lane)
    y = permute((12u32 >> bit) & 1u32, y) ^ byte_of(l[0usize], lane)
    ret permute((5u32 >> bit) & 1u32, y)
}

// The MDS matrix's column `lane` times `y`, as a little-endian word.
fn mds_column(lane: usize, y: u32) -> u32 {
    var word = 0u32
    var row = 0usize
    while row < 4usize {
        word = word | (gf_mul(u32(mds_rows()[row * 4usize + lane]), y, 0x169u32) << u32(8usize * row))
        row += 1usize
    }
    ret word
}

fn h(x: u32, l: [4]u32, n: usize) -> u32 {
    var word = 0u32
    var lane = 0usize
    while lane < 4usize {
        word = word ^ mds_column(lane, h_byte(byte_of(x, lane), lane, l, n))
        lane += 1usize
    }
    ret word
}

fn load(data: []const u8, at: usize) -> u32 {
    ret u32(data[at]) | (u32(data[at + 1usize]) << 8u32) | (u32(data[at + 2usize]) << 16u32) | (u32(data[at + 3usize]) << 24u32)
}

fn store(data: []u8, at: usize, word: u32) {
    var i = 0usize
    while i < 4usize {
        data[at + i] = u8(byte_of(word, i))
        i += 1usize
    }
}

fn rotl(x: u32, n: u32) -> u32 { ret (x << n) | (x >> (32u32 - n)) }

fn twofish_key(key: []const u8) -> (Twofish, err) {
    var out: Twofish = zero
    if key.len != 16usize && key.len != 24usize && key.len != 32usize { ret (out, Invalid) }
    let n = key.len / 8usize
    var even: [4]u32 = zero
    var odd: [4]u32 = zero
    // The S-box key words, one per 8 key bytes, last first.
    var s: [4]u32 = zero
    var i = 0usize
    while i < n {
        even[i] = load(key, 8usize * i)
        odd[i] = load(key, 8usize * i + 4usize)
        var word = 0u32
        var row = 0usize
        while row < 4usize {
            var sum = 0u32
            var col = 0usize
            while col < 8usize {
                sum = sum ^ gf_mul(u32(rs_rows()[row * 8usize + col]), u32(key[8usize * i + col]), 0x14du32)
                col += 1usize
            }
            word = word | (sum << u32(8usize * row))
            row += 1usize
        }
        s[n - 1usize - i] = word
        i += 1usize
    }
    i = 0usize
    while i < 20usize {
        let a = h(u32(2usize * i) *% 0x01010101u32, even, n)
        let b = rotl(h(u32(2usize * i + 1usize) *% 0x01010101u32, odd, n), 8u32)
        out.k[2usize * i] = a +% b
        out.k[2usize * i + 1usize] = rotl(a +% b +% b, 9u32)
        i += 1usize
    }
    var lane = 0usize
    while lane < 4usize {
        var x = 0usize
        while x < 256usize {
            out.s[lane * 256usize + x] = mds_column(lane, h_byte(u32(x), lane, s, n))
            x += 1usize
        }
        lane += 1usize
    }
    ret (out, ok)
}

fn g(k: *const Twofish, x: u32) -> u32 {
    ret k.s[usize(x & 255u32)] ^ k.s[256usize + usize((x >> 8u32) & 255u32)] ^ k.s[512usize + usize((x >> 16u32) & 255u32)] ^ k.s[768usize + usize(x >> 24u32)]
}

fn encrypt_block(k: *const Twofish, block: []u8) {
    var a = load(block, 0usize) ^ k.k[0usize]
    var b = load(block, 4usize) ^ k.k[1usize]
    var c = load(block, 8usize) ^ k.k[2usize]
    var d = load(block, 12usize) ^ k.k[3usize]
    var round = 0usize
    while round < 16usize {
        let t0 = g(k, a)
        let t1 = g(k, rotl(b, 8u32))
        let next_a = rotl(c ^ (t0 +% t1 +% k.k[2usize * round + 8usize]), 31u32)
        let next_b = rotl(d, 1u32) ^ (t0 +% t1 +% t1 +% k.k[2usize * round + 9usize])
        c = a
        d = b
        a = next_a
        b = next_b
        round += 1usize
    }
    store(block, 0usize, c ^ k.k[4usize])
    store(block, 4usize, d ^ k.k[5usize])
    store(block, 8usize, a ^ k.k[6usize])
    store(block, 12usize, b ^ k.k[7usize])
}

fn decrypt_block(k: *const Twofish, block: []u8) {
    var c = load(block, 0usize) ^ k.k[4usize]
    var d = load(block, 4usize) ^ k.k[5usize]
    var a = load(block, 8usize) ^ k.k[6usize]
    var b = load(block, 12usize) ^ k.k[7usize]
    var round = 16usize
    while round > 0usize {
        round -= 1usize
        let t0 = g(k, c)
        let t1 = g(k, rotl(d, 8u32))
        let old_c = rotl(a, 1u32) ^ (t0 +% t1 +% k.k[2usize * round + 8usize])
        let old_d = rotl(b ^ (t0 +% t1 +% t1 +% k.k[2usize * round + 9usize]), 31u32)
        a = c
        b = d
        c = old_c
        d = old_d
    }
    store(block, 0usize, a ^ k.k[0usize])
    store(block, 4usize, b ^ k.k[1usize])
    store(block, 8usize, c ^ k.k[2usize])
    store(block, 12usize, d ^ k.k[3usize])
}
