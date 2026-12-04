"""Generate stimulus/expected files for sim/tb_mt_engine.sv.

Scenarios
  func    : functional regression. Each tenant runs epochs of random mode/key
            with random block counts, plus FIPS-197 C.1-C.3; counters cross
            the 2^64 and 2^128 boundaries.
  single  : one tenant, one epoch per mode, 64 back-to-back blocks each
            (service-gap measurement).
  attack  : tenant 0 = attacker (fixed AES-128 key, continuous requests);
            tenant 1 = victim, epochs with uniformly random secret mode.
            The mode sequence is written to <dir>/victim_modes.txt.
"""
import argparse
import os
import random
import sys

sys.path.insert(0, os.path.dirname(__file__))
from aes_ref import encrypt_block, key_container  # noqa: E402

M128 = (1 << 128) - 1
KEYLEN = {0: 16, 1: 24, 2: 32}


class Tenant:
    def __init__(self):
        self.stim, self.exp = [], []
        self.key = None

    def load(self, mode, key):
        self.key = key
        self.stim.append(f'K {mode} {key_container(key):064x}')

    def blocks(self, n, ctr):
        self.stim.append(f'B {n} {ctr:032x}')
        for i in range(n):
            c = ((ctr + i) & M128).to_bytes(16, 'big')
            self.exp.append(encrypt_block(self.key, c).hex())

    def wait(self, c):
        self.stim.append(f'W {c}')

    def write(self, d, t):
        with open(os.path.join(d, f'stim_t{t}.txt'), 'w', newline='\n') as f:
            f.write('\n'.join(self.stim) + '\n')
        with open(os.path.join(d, f'exp_t{t}.txt'), 'w', newline='\n') as f:
            f.write('\n'.join(self.exp) + ('\n' if self.exp else ''))


def rnd_bytes(rng, n):
    return bytes(rng.getrandbits(8) for _ in range(n))


def scen_func(rng, nt):
    ts = [Tenant() for _ in range(nt)]
    fips = bytes(range(32))
    pt = int('00112233445566778899aabbccddeeff', 16)
    for m in range(3):
        ts[0].load(m, fips[:KEYLEN[m]])
        ts[0].blocks(1, pt)
    for t in ts:
        for e in range(12):
            m = rng.randrange(3)
            t.load(m, rnd_bytes(rng, KEYLEN[m]))
            ctr = rng.choice([rng.getrandbits(128), (1 << 128) - 3,
                              ((rng.getrandbits(64)) << 64) | ((1 << 64) - 2)])
            t.blocks(rng.randint(1, 20), ctr)
            if rng.random() < 0.3:
                t.wait(rng.randint(1, 30))
    return ts


def scen_single(rng, nt):
    ts = [Tenant() for _ in range(nt)]
    for m in range(3):
        ts[0].load(m, rnd_bytes(rng, KEYLEN[m]))
        ts[0].blocks(64, rng.getrandbits(128))
        ts[0].wait(40)
    return ts


def scen_attack(rng, nt, epochs, blocks, d):
    assert nt >= 2
    att, vic = Tenant(), Tenant()
    att.load(0, rnd_bytes(rng, 16))
    # Enough attacker work to cover the whole victim schedule.
    att.wait(200)
    att.blocks(epochs * blocks * 3 + 2000, rng.getrandbits(128))
    vic.wait(200)
    modes = []
    for _ in range(epochs):
        m = rng.randrange(3)
        modes.append(m)
        vic.load(m, rnd_bytes(rng, KEYLEN[m]))
        vic.blocks(blocks, rng.getrandbits(128))
    with open(os.path.join(d, 'victim_modes.txt'), 'w', newline='\n') as f:
        f.write('\n'.join(map(str, modes)) + '\n')
    # Background tenants (nt > 2): own random modes, random bursts and gaps.
    bg = []
    for _ in range(nt - 2):
        t = Tenant()
        t.wait(rng.randint(0, 100))
        for _ in range(epochs * 2):
            m = rng.randrange(3)
            t.load(m, rnd_bytes(rng, KEYLEN[m]))
            for _ in range(rng.randint(1, 3)):
                t.blocks(rng.randint(1, 8), rng.getrandbits(128))
                t.wait(rng.randint(0, 60))
        bg.append(t)
    return [att, vic] + bg


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('scenario', choices=['func', 'single', 'attack'])
    ap.add_argument('dir')
    ap.add_argument('--nt', type=int, default=2)
    ap.add_argument('--seed', type=int, default=20260926)
    ap.add_argument('--epochs', type=int, default=300)
    ap.add_argument('--blocks', type=int, default=8)
    ap.add_argument('--attacker-last', action='store_true',
                    help='attack: victim is tenant 0 and the attacker is the '
                         'highest-index (lowest fixed-priority) tenant')
    a = ap.parse_args()
    os.makedirs(a.dir, exist_ok=True)
    rng = random.Random(a.seed)
    if a.scenario == 'func':
        ts = scen_func(rng, a.nt)
    elif a.scenario == 'single':
        ts = scen_single(rng, a.nt)
    else:
        ts = scen_attack(rng, a.nt, a.epochs, a.blocks, a.dir)
        att, vic = 0, 1
        if a.attacker_last:
            ts = [ts[1]] + ts[2:] + [ts[0]]
            att, vic = a.nt - 1, 0
        with open(os.path.join(a.dir, 'roles.txt'), 'w', newline='') as f:
            f.write(f'{att} {vic}' + chr(10))
    for t, ten in enumerate(ts):
        ten.write(a.dir, t)
    print(a.scenario, 'tenants', len(ts), 'expected',
          [len(t.exp) for t in ts])


if __name__ == '__main__':
    main()
