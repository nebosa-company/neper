# LockBox 3.5.0 algorithms in Neper: gaps and plan

Source: `mtg.studio.src/version-3/src/shared/third-party/lockbox-3.5.0` (87 files), compared with `lib/e`.
Findings come from reading the source; nothing was run.

**The mtg.studio app does not reference LockBox 3.5.0.** It uses `third-party/lockbox/unt_3Des.pas`
(LockBox 2 derived): two-key 3DES-ECB with an "LMD" key derivation. See phase 0.

## Already in Neper

| LockBox | Neper |
|---|---|
| AES-128/192/256 | `e.crypto.cipher`, `e.crypto.aead` |
| ECB, CBC, CTR (standard forms, AES only) | `e.crypto.cipher` |
| MD5, SHA-1 | `e.crypto.hash.legacy_md5`, `.sha1` |
| SHA-224/256/384/512, 512/224, 512/256 | `e.crypto.hash` |
| Base64 | `e.bytes.base64_*` |
| RSA keygen, OAEP (SHA-1 too), PSS verify, PKCS#1 v1.5 | `e.crypto.sign` |
| Bignum, Miller-Rabin, secure random | `e.algo.bignum`, `e.math.ntheory`, `e.crypto.random` |

## Missing

| # | Algorithm | State today |
|---|---|---|
| 1 | DES | none |
| 2 | 3DES, keying options 1 and 2 | none |
| 3 | Blowfish (public, both directions) | private encrypt-only core inside `e.crypto.kdf` (bcrypt) |
| 4 | Twofish 128/192/256 | none |
| 5 | XXTEA (block of any word count) | none |
| 6 | CFB (full block), CFB-8, OFB, PCBC | none |
| 7 | ECB/CBC/CTR over ciphers other than AES | modes take an AES key only |
| 8 | RSA PKCS#1 v1.5 signing with SHA-1 (and MD5) | signer builds SHA-2 DigestInfo only |
| 9 | RSA-PSS signing with SHA-1 | signer is SHA-256 only |

Check while doing 8: `rsa_pkcs1v15_sign_hash` accepts `hash_id` 160/224 through `digest_of`, but its
`(digest_len - 32)` arithmetic looks wrong for them. Unverified.

Used by LockBox only through `libeay32.dll` (not implemented in its own code): IDEA, SEED,
Camellia, RIPEMD-160. Neper has `x.openssl` for reach; native versions are optional phase 6.

## LockBox-only behaviour (needed only to read LockBox data)

These are not standard algorithms. They belong in `x.lockbox`, not in `e`.

- Passphrase to key: raw UTF-16LE bytes if the length equals the key size, else SHA-1 of the ANSI bytes, repeated to length. No salt.
- IV modes: output is `8-byte nonce || ciphertext`, IV = nonce then zeros.
- CTR counter is bytes 0..7, little-endian.
- CBC/PCBC: messages shorter than a block switch to CFB-8; partial final blocks use a non-standard ciphertext stealing.
- ECB padding is `0x80` then zeros, always added.
- XXTEA-Large framing (pad and random tail; 212-byte blocks from 200 bytes up).
- RSA: MGF1 is `SHA1(counter_LE32 || seed)`, so native OAEP and PSS do not interoperate with the standard.
- Hybrid RSA+AES-256-CBC stream layout, and the `LockBox3` key blob (little-endian numbers).
- OpenSSL codec: key and IV are shifted by one byte and may include out-of-bounds memory. Do not port.

Do not port the RNG: it is an unseeded LCG on every build (`SMWINDOWS` typo). Keys, nonces and
primes produced by LockBox 3.5.0 native code should be treated as predictable.

## Not queued

The work itself is in `docs/work-queue.json`. Left out: native IDEA, SEED, Camellia and RIPEMD-160,
the `x.lockbox` compatibility layer above (needs golden files from a Delphi build; none exist), and
the mtg.studio LMD/zone format (needs keys and a `.db3`/`.hfw` pair captured from Delphi). LockBox's
XXTEA bugs (large mode repeats the first 200 bytes, short decrypt returns ciphertext) should be
confirmed by running before anyone reproduces them.
