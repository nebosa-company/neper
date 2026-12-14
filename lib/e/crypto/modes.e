// Block cipher modes (NIST SP 800-38A, plus PCBC) in place over any block cipher of 1 to 16
// bytes: fill a `BlockCipher` with an expanded key and its two block functions. ECB, CBC and
// PCBC take whole blocks (pad first); CFB, CFB-8, OFB and CTR take any length, and a partial
// last block uses the front of the keystream. `iv` is exactly one block. Each call starts
// from the IV; there is no streaming state. Nothing here authenticates.

error Invalid

type BlockCipher[K: type] = struct { key: *const K, encrypt: fn(*const K, []u8), decrypt: fn(*const K, []u8), size: usize }

fn valid(size: usize, iv_len: usize) -> bool {
    ret size > 0usize && size <= 16usize && iv_len == size
}

fn whole(size: usize, length: usize) -> bool {
    ret size > 0usize && size <= 16usize && length % size == 0usize
}

fn ecb_encrypt[K: type](c: *const BlockCipher[K], data: []u8) -> err {
    if !whole(c.size, data.len) { ret Invalid }
    var off = 0usize
    while off < data.len {
        c.encrypt(c.key, data[off..off + c.size])
        off += c.size
    }
    ret ok
}

fn ecb_decrypt[K: type](c: *const BlockCipher[K], data: []u8) -> err {
    if !whole(c.size, data.len) { ret Invalid }
    var off = 0usize
    while off < data.len {
        c.decrypt(c.key, data[off..off + c.size])
        off += c.size
    }
    ret ok
}

fn cbc_encrypt[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8) -> err {
    if !valid(c.size, iv.len) || !whole(c.size, data.len) { ret Invalid }
    var chain: [16]u8 = zero
    var i = 0usize
    while i < c.size {
        chain[i] = iv[i]
        i += 1usize
    }
    var off = 0usize
    while off < data.len {
        i = 0usize
        while i < c.size {
            data[off + i] = data[off + i] ^ chain[i]
            i += 1usize
        }
        c.encrypt(c.key, data[off..off + c.size])
        i = 0usize
        while i < c.size {
            chain[i] = data[off + i]
            i += 1usize
        }
        off += c.size
    }
    ret ok
}

fn cbc_decrypt[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8) -> err {
    if !valid(c.size, iv.len) || !whole(c.size, data.len) { ret Invalid }
    var chain: [16]u8 = zero
    var i = 0usize
    while i < c.size {
        chain[i] = iv[i]
        i += 1usize
    }
    var off = 0usize
    while off < data.len {
        var seen: [16]u8 = zero
        i = 0usize
        while i < c.size {
            seen[i] = data[off + i]
            i += 1usize
        }
        c.decrypt(c.key, data[off..off + c.size])
        i = 0usize
        while i < c.size {
            data[off + i] = data[off + i] ^ chain[i]
            i += 1usize
        }
        chain = seen
        off += c.size
    }
    ret ok
}

// CFB with a full-block segment (CFB-128 for AES, CFB-64 for DES).
fn cfb_crypt[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8, decrypt: bool) -> err {
    if !valid(c.size, iv.len) { ret Invalid }
    var feedback: [16]u8 = zero
    var i = 0usize
    while i < c.size {
        feedback[i] = iv[i]
        i += 1usize
    }
    var off = 0usize
    while off < data.len {
        c.encrypt(c.key, feedback[..c.size])
        i = 0usize
        while i < c.size && off + i < data.len {
            let input = data[off + i]
            data[off + i] = input ^ feedback[i]
            // The feedback is the ciphertext byte, whichever side of the xor it is on.
            if decrypt {
                feedback[i] = input
            } else {
                feedback[i] = data[off + i]
            }
            i += 1usize
        }
        off += c.size
    }
    ret ok
}

fn cfb_encrypt[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8) -> err {
    ret cfb_crypt[K](c, iv, data, false)
}

fn cfb_decrypt[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8) -> err {
    ret cfb_crypt[K](c, iv, data, true)
}

// CFB with a one-byte segment: one block operation per byte, the register shifting by one.
fn cfb8_crypt[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8, decrypt: bool) -> err {
    if !valid(c.size, iv.len) { ret Invalid }
    var register: [16]u8 = zero
    var i = 0usize
    while i < c.size {
        register[i] = iv[i]
        i += 1usize
    }
    var at = 0usize
    while at < data.len {
        var stream = register
        c.encrypt(c.key, stream[..c.size])
        let input = data[at]
        data[at] = input ^ stream[0]
        i = 0usize
        while i + 1usize < c.size {
            register[i] = register[i + 1usize]
            i += 1usize
        }
        if decrypt {
            register[c.size - 1usize] = input
        } else {
            register[c.size - 1usize] = data[at]
        }
        at += 1usize
    }
    ret ok
}

fn cfb8_encrypt[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8) -> err {
    ret cfb8_crypt[K](c, iv, data, false)
}

fn cfb8_decrypt[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8) -> err {
    ret cfb8_crypt[K](c, iv, data, true)
}

// Encrypts and decrypts alike.
fn ofb[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8) -> err {
    if !valid(c.size, iv.len) { ret Invalid }
    var stream: [16]u8 = zero
    var i = 0usize
    while i < c.size {
        stream[i] = iv[i]
        i += 1usize
    }
    var off = 0usize
    while off < data.len {
        c.encrypt(c.key, stream[..c.size])
        i = 0usize
        while i < c.size && off + i < data.len {
            data[off + i] = data[off + i] ^ stream[i]
            i += 1usize
        }
        off += c.size
    }
    ret ok
}

// Encrypts and decrypts alike. The whole block is one big-endian counter and wraps at its
// top; a caller whose IV can come near that must refuse it, or keystream repeats.
fn ctr[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8) -> err {
    if !valid(c.size, iv.len) { ret Invalid }
    var counter: [16]u8 = zero
    var i = 0usize
    while i < c.size {
        counter[i] = iv[i]
        i += 1usize
    }
    var off = 0usize
    while off < data.len {
        var stream = counter
        c.encrypt(c.key, stream[..c.size])
        i = 0usize
        while i < c.size && off + i < data.len {
            data[off + i] = data[off + i] ^ stream[i]
            i += 1usize
        }
        i = c.size
        while i > 0usize {
            i -= 1usize
            counter[i] = counter[i] +% 1u8
            if counter[i] != 0u8 { i = 0usize }
        }
        off += c.size
    }
    ret ok
}

// PCBC: each block is chained with the plaintext xor the ciphertext of the one before.
fn pcbc_crypt[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8, decrypt: bool) -> err {
    if !valid(c.size, iv.len) || !whole(c.size, data.len) { ret Invalid }
    var chain: [16]u8 = zero
    var i = 0usize
    while i < c.size {
        chain[i] = iv[i]
        i += 1usize
    }
    var off = 0usize
    while off < data.len {
        var input: [16]u8 = zero
        i = 0usize
        while i < c.size {
            input[i] = data[off + i]
            if !decrypt { data[off + i] = data[off + i] ^ chain[i] }
            i += 1usize
        }
        if decrypt {
            c.decrypt(c.key, data[off..off + c.size])
        } else {
            c.encrypt(c.key, data[off..off + c.size])
        }
        i = 0usize
        while i < c.size {
            if decrypt { data[off + i] = data[off + i] ^ chain[i] }
            chain[i] = input[i] ^ data[off + i]
            i += 1usize
        }
        off += c.size
    }
    ret ok
}

fn pcbc_encrypt[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8) -> err {
    ret pcbc_crypt[K](c, iv, data, false)
}

fn pcbc_decrypt[K: type](c: *const BlockCipher[K], iv: []const u8, data: []u8) -> err {
    ret pcbc_crypt[K](c, iv, data, true)
}
