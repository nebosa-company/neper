// XXTEA, the corrected Block TEA (Wheeler and Needham, 1998): one variable block of two or
// more little-endian words, in place, with a 16-byte key. Legacy: published attacks break
// it, so use it only to read or write data that already is XXTEA. A changed block decrypts
// to noise without any error; there is no authentication.

error Invalid

const DELTA: u32 = 0x9e3779b9u32

fn encrypt(key: []const u8, block: []u8) -> err {
    if key.len != 16usize || block.len < 8usize || block.len % 4usize != 0usize { ret Invalid }
    let n = block.len / 4usize
    var sum = 0u32
    var z = load(block, n - 1usize)
    var round = 6usize + 52usize / n
    while round > 0usize {
        sum = sum +% DELTA
        var p = 0usize
        while p < n {
            var next = p + 1usize
            if next == n { next = 0usize }
            z = load(block, p) +% mix(key, sum, load(block, next), z, p)
            store(block, p, z)
            p += 1usize
        }
        round -= 1usize
    }
    ret ok
}

fn decrypt(key: []const u8, block: []u8) -> err {
    if key.len != 16usize || block.len < 8usize || block.len % 4usize != 0usize { ret Invalid }
    let n = block.len / 4usize
    var rounds = 6usize + 52usize / n
    var sum = u32(rounds) *% DELTA
    var y = load(block, 0usize)
    while rounds > 0usize {
        var p = n
        while p > 0usize {
            p -= 1usize
            var previous = n - 1usize
            if p > 0usize { previous = p - 1usize }
            y = load(block, p) -% mix(key, sum, y, load(block, previous), p)
            store(block, p, y)
        }
        sum = sum -% DELTA
        rounds -= 1usize
    }
    ret ok
}

// The paper's MX for word `p`, with the word after it in `y` and the one before in `z`.
fn mix(key: []const u8, sum: u32, y: u32, z: u32, p: usize) -> u32 {
    let e = (sum >> 2u32) & 3u32
    let k = load(key, usize((u32(p) & 3u32) ^ e))
    ret (((z >> 5u32) ^ (y << 2u32)) +% ((y >> 3u32) ^ (z << 4u32))) ^ ((sum ^ y) +% (k ^ z))
}

fn load(data: []const u8, word: usize) -> u32 {
    let at = 4usize * word
    ret u32(data[at]) | (u32(data[at + 1usize]) << 8u32) | (u32(data[at + 2usize]) << 16u32) | (u32(data[at + 3usize]) << 24u32)
}

fn store(data: []u8, word: usize, value: u32) {
    var i = 0usize
    while i < 4usize {
        data[4usize * word + i] = u8((value >> u32(8usize * i)) & 255u32)
        i += 1usize
    }
}
