// `e.crypto.modes`: every mode both ways over AES-128 (16-byte blocks) and two-key Triple DES
// (8-byte blocks), 53 bytes for the stream modes (a partial last block) and whole blocks for
// ECB, CBC and PCBC. Expectations from Python cryptography; PCBC from its definition.
// Refusals leave the data untouched. One exit code each.
use e.os
use e.mem
use e.crypto.cipher as cipher
use e.crypto.des as des
use e.crypto.modes as modes

fn same(a: []const u8, b: []const u8) -> bool {
    if a.len != b.len { ret false }
    var i = 0usize
    while i < a.len {
        if a[i] != b[i] { ret false }
        i += 1usize
    }
    ret true
}

fn main(a: *mem.Arena, args: []str) -> err {
    let plain: [53]u8 = [53]u8{ 107, 193, 190, 226, 46, 64, 159, 150, 233, 61, 126, 17, 115, 147, 23, 42, 174, 45, 138, 87, 30, 3, 172, 156, 158, 183, 111, 172, 69, 175, 142, 81, 48, 200, 28, 70, 163, 92, 228, 17, 229, 251, 193, 25, 26, 10, 82, 239, 246, 159, 36, 69, 223 }
    let key_aes: [16]u8 = [16]u8{ 43, 126, 21, 22, 40, 174, 210, 166, 171, 247, 21, 136, 9, 207, 79, 60 }
    let iv_aes: [16]u8 = [16]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 }
    let key_des: [16]u8 = [16]u8{ 230, 44, 171, 185, 61, 31, 59, 220, 82, 79, 223, 145, 162, 121, 194, 151 }
    let iv_des: [8]u8 = [8]u8{ 1, 35, 69, 103, 137, 255, 255, 255 }
    let (aes_schedule, aes_error) = cipher.aes_key(key_aes[0..])
    let (des_schedule, des_error) = des.triple_des_key(key_des[0..])
    if aes_error != ok || des_error != ok { os.exit(1i32) }
    let c_aes = modes.BlockCipher[cipher.AesKey] { key: &aes_schedule, encrypt: cipher.aes_block, decrypt: cipher.aes_block_decrypt, size: 16usize }
    let c_des = modes.BlockCipher[des.TripleDes] { key: &des_schedule, encrypt: des.triple_des_encrypt_block, decrypt: des.triple_des_decrypt_block, size: 8usize }
    let aes_ecb: [48]u8 = [48]u8{ 58, 215, 123, 180, 13, 122, 54, 96, 168, 158, 202, 243, 36, 102, 239, 151, 245, 211, 213, 133, 3, 185, 105, 157, 231, 133, 137, 90, 150, 253, 186, 175, 67, 177, 205, 127, 89, 142, 206, 35, 136, 27, 0, 227, 237, 3, 6, 136 }
    var aes_ecb_data = plain
    if modes.ecb_encrypt[cipher.AesKey](&c_aes, aes_ecb_data[..48]) != ok { os.exit(10i32) }
    if !same(aes_ecb_data[..48], aes_ecb[0..]) { os.exit(11i32) }
    if modes.ecb_decrypt[cipher.AesKey](&c_aes, aes_ecb_data[..48]) != ok { os.exit(12i32) }
    if !same(aes_ecb_data[..48], plain[..48]) { os.exit(12i32) }
    let aes_cbc: [48]u8 = [48]u8{ 118, 73, 171, 172, 129, 25, 178, 70, 206, 233, 142, 155, 18, 233, 25, 125, 80, 134, 203, 155, 80, 114, 25, 238, 149, 219, 17, 58, 145, 118, 120, 178, 115, 190, 214, 184, 227, 193, 116, 59, 113, 22, 230, 158, 34, 34, 149, 22 }
    var aes_cbc_data = plain
    if modes.cbc_encrypt[cipher.AesKey](&c_aes, iv_aes[0..], aes_cbc_data[..48]) != ok { os.exit(13i32) }
    if !same(aes_cbc_data[..48], aes_cbc[0..]) { os.exit(14i32) }
    if modes.cbc_decrypt[cipher.AesKey](&c_aes, iv_aes[0..], aes_cbc_data[..48]) != ok { os.exit(15i32) }
    if !same(aes_cbc_data[..48], plain[..48]) { os.exit(15i32) }
    let aes_cfb: [53]u8 = [53]u8{ 59, 63, 217, 46, 183, 45, 173, 32, 51, 52, 73, 248, 232, 60, 251, 74, 200, 166, 69, 55, 160, 179, 169, 63, 205, 227, 205, 173, 159, 28, 229, 139, 38, 117, 31, 103, 163, 203, 177, 64, 177, 128, 140, 241, 135, 164, 244, 223, 192, 75, 5, 53, 124 }
    var aes_cfb_data = plain
    if modes.cfb_encrypt[cipher.AesKey](&c_aes, iv_aes[0..], aes_cfb_data[..53]) != ok { os.exit(16i32) }
    if !same(aes_cfb_data[..53], aes_cfb[0..]) { os.exit(17i32) }
    if modes.cfb_decrypt[cipher.AesKey](&c_aes, iv_aes[0..], aes_cfb_data[..53]) != ok { os.exit(18i32) }
    if !same(aes_cfb_data[..53], plain[..53]) { os.exit(18i32) }
    let aes_cfb8: [53]u8 = [53]u8{ 59, 121, 66, 76, 156, 13, 212, 54, 186, 206, 158, 14, 212, 88, 106, 79, 50, 185, 222, 213, 10, 227, 186, 105, 212, 114, 232, 130, 103, 251, 80, 82, 112, 203, 173, 30, 37, 118, 145, 247, 196, 124, 80, 56, 41, 126, 221, 163, 47, 242, 109, 14, 209 }
    var aes_cfb8_data = plain
    if modes.cfb8_encrypt[cipher.AesKey](&c_aes, iv_aes[0..], aes_cfb8_data[..53]) != ok { os.exit(19i32) }
    if !same(aes_cfb8_data[..53], aes_cfb8[0..]) { os.exit(20i32) }
    if modes.cfb8_decrypt[cipher.AesKey](&c_aes, iv_aes[0..], aes_cfb8_data[..53]) != ok { os.exit(21i32) }
    if !same(aes_cfb8_data[..53], plain[..53]) { os.exit(21i32) }
    let aes_ofb: [53]u8 = [53]u8{ 59, 63, 217, 46, 183, 45, 173, 32, 51, 52, 73, 248, 232, 60, 251, 74, 119, 137, 80, 141, 22, 145, 143, 3, 245, 60, 82, 218, 197, 78, 216, 37, 151, 64, 5, 30, 156, 95, 236, 246, 67, 68, 247, 168, 34, 96, 237, 204, 48, 76, 101, 40, 246 }
    var aes_ofb_data = plain
    if modes.ofb[cipher.AesKey](&c_aes, iv_aes[0..], aes_ofb_data[..53]) != ok { os.exit(22i32) }
    if !same(aes_ofb_data[..53], aes_ofb[0..]) { os.exit(23i32) }
    if modes.ofb[cipher.AesKey](&c_aes, iv_aes[0..], aes_ofb_data[..53]) != ok { os.exit(24i32) }
    if !same(aes_ofb_data[..53], plain[..53]) { os.exit(24i32) }
    let aes_ctr: [53]u8 = [53]u8{ 59, 63, 217, 46, 183, 45, 173, 32, 51, 52, 73, 248, 232, 60, 251, 74, 1, 12, 4, 25, 153, 224, 63, 54, 68, 134, 36, 72, 62, 88, 45, 14, 166, 34, 147, 207, 166, 223, 116, 83, 92, 53, 65, 129, 22, 135, 116, 223, 45, 85, 165, 71, 6 }
    var aes_ctr_data = plain
    if modes.ctr[cipher.AesKey](&c_aes, iv_aes[0..], aes_ctr_data[..53]) != ok { os.exit(25i32) }
    if !same(aes_ctr_data[..53], aes_ctr[0..]) { os.exit(26i32) }
    if modes.ctr[cipher.AesKey](&c_aes, iv_aes[0..], aes_ctr_data[..53]) != ok { os.exit(27i32) }
    if !same(aes_ctr_data[..53], plain[..53]) { os.exit(27i32) }
    let aes_pcbc: [48]u8 = [48]u8{ 118, 73, 171, 172, 129, 25, 178, 70, 206, 233, 142, 155, 18, 233, 25, 125, 158, 139, 175, 241, 42, 213, 39, 10, 13, 30, 239, 147, 215, 3, 121, 148, 87, 0, 179, 152, 3, 119, 159, 163, 90, 60, 96, 10, 73, 161, 99, 192 }
    var aes_pcbc_data = plain
    if modes.pcbc_encrypt[cipher.AesKey](&c_aes, iv_aes[0..], aes_pcbc_data[..48]) != ok { os.exit(28i32) }
    if !same(aes_pcbc_data[..48], aes_pcbc[0..]) { os.exit(29i32) }
    if modes.pcbc_decrypt[cipher.AesKey](&c_aes, iv_aes[0..], aes_pcbc_data[..48]) != ok { os.exit(30i32) }
    if !same(aes_pcbc_data[..48], plain[..48]) { os.exit(30i32) }
    let des_ecb: [48]u8 = [48]u8{ 92, 255, 165, 229, 112, 218, 103, 243, 182, 121, 88, 245, 118, 85, 101, 124, 99, 194, 129, 99, 14, 132, 116, 244, 181, 245, 36, 13, 134, 63, 158, 88, 187, 25, 94, 97, 83, 193, 27, 211, 227, 161, 167, 32, 131, 226, 201, 118 }
    var des_ecb_data = plain
    if modes.ecb_encrypt[des.TripleDes](&c_des, des_ecb_data[..48]) != ok { os.exit(40i32) }
    if !same(des_ecb_data[..48], des_ecb[0..]) { os.exit(41i32) }
    if modes.ecb_decrypt[des.TripleDes](&c_des, des_ecb_data[..48]) != ok { os.exit(42i32) }
    if !same(des_ecb_data[..48], plain[..48]) { os.exit(42i32) }
    let des_cbc: [48]u8 = [48]u8{ 230, 78, 213, 125, 91, 194, 229, 220, 81, 27, 236, 217, 172, 219, 243, 176, 171, 95, 83, 121, 64, 72, 151, 38, 182, 119, 125, 239, 20, 74, 112, 164, 232, 223, 199, 114, 3, 251, 49, 24, 242, 62, 47, 44, 36, 17, 11, 22 }
    var des_cbc_data = plain
    if modes.cbc_encrypt[des.TripleDes](&c_des, iv_des[0..], des_cbc_data[..48]) != ok { os.exit(43i32) }
    if !same(des_cbc_data[..48], des_cbc[0..]) { os.exit(44i32) }
    if modes.cbc_decrypt[des.TripleDes](&c_des, iv_des[0..], des_cbc_data[..48]) != ok { os.exit(45i32) }
    if !same(des_cbc_data[..48], plain[..48]) { os.exit(45i32) }
    let des_cfb: [53]u8 = [53]u8{ 111, 246, 137, 148, 9, 45, 114, 253, 151, 52, 81, 70, 153, 253, 175, 222, 123, 200, 223, 76, 88, 164, 156, 89, 34, 212, 151, 3, 212, 48, 244, 210, 69, 94, 228, 159, 206, 222, 247, 53, 180, 157, 228, 48, 131, 233, 167, 185, 236, 57, 37, 153, 30 }
    var des_cfb_data = plain
    if modes.cfb_encrypt[des.TripleDes](&c_des, iv_des[0..], des_cfb_data[..53]) != ok { os.exit(46i32) }
    if !same(des_cfb_data[..53], des_cfb[0..]) { os.exit(47i32) }
    if modes.cfb_decrypt[des.TripleDes](&c_des, iv_des[0..], des_cfb_data[..53]) != ok { os.exit(48i32) }
    if !same(des_cfb_data[..53], plain[..53]) { os.exit(48i32) }
    let des_cfb8: [53]u8 = [53]u8{ 111, 119, 14, 4, 75, 0, 85, 120, 235, 5, 179, 153, 30, 104, 109, 86, 220, 207, 186, 192, 136, 63, 213, 32, 81, 21, 135, 122, 94, 18, 249, 170, 215, 94, 42, 124, 83, 201, 47, 117, 87, 180, 40, 103, 143, 117, 223, 188, 56, 132, 241, 72, 112 }
    var des_cfb8_data = plain
    if modes.cfb8_encrypt[des.TripleDes](&c_des, iv_des[0..], des_cfb8_data[..53]) != ok { os.exit(49i32) }
    if !same(des_cfb8_data[..53], des_cfb8[0..]) { os.exit(50i32) }
    if modes.cfb8_decrypt[des.TripleDes](&c_des, iv_des[0..], des_cfb8_data[..53]) != ok { os.exit(51i32) }
    if !same(des_cfb8_data[..53], plain[..53]) { os.exit(51i32) }
    let des_ofb: [53]u8 = [53]u8{ 111, 246, 137, 148, 9, 45, 114, 253, 74, 192, 126, 46, 53, 10, 1, 219, 68, 10, 224, 84, 58, 13, 39, 32, 33, 196, 137, 152, 106, 166, 136, 238, 96, 72, 140, 250, 192, 235, 39, 63, 208, 61, 191, 202, 192, 161, 100, 181, 49, 73, 167, 133, 147 }
    var des_ofb_data = plain
    if modes.ofb[des.TripleDes](&c_des, iv_des[0..], des_ofb_data[..53]) != ok { os.exit(52i32) }
    if !same(des_ofb_data[..53], des_ofb[0..]) { os.exit(53i32) }
    if modes.ofb[des.TripleDes](&c_des, iv_des[0..], des_ofb_data[..53]) != ok { os.exit(54i32) }
    if !same(des_ofb_data[..53], plain[..53]) { os.exit(54i32) }
    let des_ctr: [53]u8 = [53]u8{ 111, 246, 137, 148, 9, 45, 114, 253, 186, 45, 150, 11, 143, 132, 223, 219, 41, 238, 40, 221, 144, 107, 139, 232, 188, 72, 243, 54, 144, 15, 255, 175, 29, 74, 230, 91, 235, 161, 136, 159, 166, 119, 186, 49, 97, 223, 207, 145, 24, 132, 127, 4, 159 }
    var des_ctr_data = plain
    if modes.ctr[des.TripleDes](&c_des, iv_des[0..], des_ctr_data[..53]) != ok { os.exit(55i32) }
    if !same(des_ctr_data[..53], des_ctr[0..]) { os.exit(56i32) }
    if modes.ctr[des.TripleDes](&c_des, iv_des[0..], des_ctr_data[..53]) != ok { os.exit(57i32) }
    if !same(des_ctr_data[..53], plain[..53]) { os.exit(57i32) }
    let des_pcbc: [48]u8 = [48]u8{ 230, 78, 213, 125, 91, 194, 229, 220, 201, 127, 76, 150, 67, 30, 48, 206, 32, 253, 177, 162, 101, 242, 56, 253, 130, 31, 148, 114, 219, 76, 234, 41, 153, 53, 111, 199, 188, 125, 172, 105, 247, 171, 89, 90, 95, 115, 115, 242 }
    var des_pcbc_data = plain
    if modes.pcbc_encrypt[des.TripleDes](&c_des, iv_des[0..], des_pcbc_data[..48]) != ok { os.exit(58i32) }
    if !same(des_pcbc_data[..48], des_pcbc[0..]) { os.exit(59i32) }
    if modes.pcbc_decrypt[des.TripleDes](&c_des, iv_des[0..], des_pcbc_data[..48]) != ok { os.exit(60i32) }
    if !same(des_pcbc_data[..48], plain[..48]) { os.exit(60i32) }
    var scratch = plain
    // Refusals: an IV of the wrong length, a partial block, a block size outside 1..16.
    if modes.cbc_encrypt[des.TripleDes](&c_des, iv_aes[0..], scratch[..16]) != modes.Invalid { os.exit(70i32) }
    if modes.cbc_encrypt[des.TripleDes](&c_des, iv_des[0..], scratch[..15]) != modes.Invalid { os.exit(71i32) }
    if modes.ecb_decrypt[des.TripleDes](&c_des, scratch[..15]) != modes.Invalid { os.exit(72i32) }
    if modes.pcbc_decrypt[des.TripleDes](&c_des, iv_des[0..], scratch[..9]) != modes.Invalid { os.exit(73i32) }
    var broken = c_des
    broken.size = 0usize
    if modes.ofb[des.TripleDes](&broken, iv_des[..0], scratch[..8]) != modes.Invalid { os.exit(74i32) }
    broken.size = 17usize
    if modes.ecb_encrypt[des.TripleDes](&broken, scratch[..17]) != modes.Invalid { os.exit(75i32) }
    if !same(scratch[0..], plain[0..]) { os.exit(76i32) }
    ret ok
}
