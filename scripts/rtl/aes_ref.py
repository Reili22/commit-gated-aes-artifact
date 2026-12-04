"""Pure-Python AES reference used to generate RTL test vectors.

Byte convention matches the RTL: a 128-bit word holds FIPS-197 byte 0 in
bits [127:120]; a 256-bit key container holds key word 0 in bits [255:224],
so AES-128/192 keys are top-aligned.
"""

SBOX = [0] * 256


def _gen_sbox():
    p = q = 1
    while True:
        p = p ^ ((p << 1) & 0xFF) ^ (0x1B if p & 0x80 else 0)
        q ^= q << 1
        q ^= q << 2
        q ^= q << 4
        q &= 0xFF
        if q & 0x80:
            q ^= 0x09
        x = q ^ ((q << 1) | (q >> 7)) ^ ((q << 2) | (q >> 6)) ^ \
            ((q << 3) | (q >> 5)) ^ ((q << 4) | (q >> 4))
        SBOX[p] = (x ^ 0x63) & 0xFF
        if p == 1:
            break
    SBOX[0] = 0x63


_gen_sbox()

NK = {0: 4, 1: 6, 2: 8}


def xtime(b):
    return ((b << 1) ^ 0x1B) & 0xFF if b & 0x80 else b << 1


def key_expand(key_bytes):
    nk = len(key_bytes) // 4
    nr = nk + 6
    w = [list(key_bytes[4 * i:4 * i + 4]) for i in range(nk)]
    rcon = 1
    for i in range(nk, 4 * (nr + 1)):
        t = list(w[i - 1])
        if i % nk == 0:
            t = t[1:] + t[:1]
            t = [SBOX[b] for b in t]
            t[0] ^= rcon
            rcon = xtime(rcon)
        elif nk > 6 and i % nk == 4:
            t = [SBOX[b] for b in t]
        w.append([a ^ b for a, b in zip(w[i - nk], t)])
    return w, nr


def encrypt_block(key_bytes, pt):
    w, nr = key_expand(key_bytes)
    s = [a ^ b for a, b in zip(pt, sum(w[0:4], []))]
    for r in range(1, nr + 1):
        s = [SBOX[b] for b in s]
        s = [s[(i + 4 * (i % 4)) % 16] for i in range(16)]
        if r != nr:
            m = []
            for c in range(4):
                a = s[4 * c:4 * c + 4]
                m += [xtime(a[0]) ^ xtime(a[1]) ^ a[1] ^ a[2] ^ a[3],
                      a[0] ^ xtime(a[1]) ^ xtime(a[2]) ^ a[2] ^ a[3],
                      a[0] ^ a[1] ^ xtime(a[2]) ^ xtime(a[3]) ^ a[3],
                      xtime(a[0]) ^ a[0] ^ a[1] ^ a[2] ^ xtime(a[3])]
            s = m
        s = [a ^ b for a, b in zip(s, sum(w[4 * r:4 * r + 4], []))]
    return bytes(s)


def key_container(key_bytes):
    """Top-align a 16/24/32-byte key in a 256-bit integer."""
    return int.from_bytes(key_bytes + bytes(32 - len(key_bytes)), 'big')


if __name__ == '__main__':
    import os
    from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
    k = bytes(range(32))
    pt = bytes.fromhex('00112233445566778899aabbccddeeff')
    exp = ['69c4e0d86a7b0430d8cdb78070b4c55a', 'dda97ca4864cdfe06eaf70a0ec0d7191',
           '8ea2b7ca516745bfeafc49904b496089']
    for m, n in enumerate((16, 24, 32)):
        assert encrypt_block(k[:n], pt).hex() == exp[m], m
    for _ in range(300):
        n = (16, 24, 32)[os.urandom(1)[0] % 3]
        k = os.urandom(n)
        p = os.urandom(16)
        e = Cipher(algorithms.AES(k), modes.ECB()).encryptor()
        assert encrypt_block(k, p) == e.update(p) + e.finalize()
    print('aes_ref self-test PASS (FIPS-197 C.1-C.3 + 300 random vs cryptography)')
