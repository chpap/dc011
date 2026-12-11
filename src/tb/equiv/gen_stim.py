# Random stimulus for the i8251_async SV-vs-VHDL equivalence check.
# One line per clock: reset cs a0 wr rd din(hex) txc rxc rxd cts_n dsr_n
import random, sys
seed, n = int(sys.argv[1]), int(sys.argv[2])
r = random.Random(seed)
out = []
st = dict(reset=1, cs=0, a0=0, wr=0, rd=0, din=0, rxd=1, cts=0, dsr=1)
bus = []          # queued bus cycles
rxd_hold = 0
for t in range(n):
    if t < 4 or r.random() < 1e-5:
        st['reset'] = 1
    else:
        st['reset'] = 0
    if not bus and r.random() < 0.02:
        kind = r.random()
        if kind < 0.15:      # internal reset + new mode + command
            seq = [(1, 0x40), (1, r.choice([0x4E, 0x4D, 0xCF, 0x7A, 0x5E, 0x8E, 0xFE, 0x41, 0x7D, r.randrange(256)])),
                   (1, r.choice([0x37, 0x27, 0x25, 0x15, 0x05, r.randrange(256) & 0xBF]))]
        elif kind < 0.25:
            seq = [(1, r.choice([0x37, 0x27, 0x25, 0x15, 0x05, 0x2D, r.randrange(256) & 0xBF]))]
        elif kind < 0.6:
            seq = [(0, r.randrange(256))]
        else:
            seq = []
            bus += [('rd', r.randrange(2))]
        for a0, d in seq:
            bus += [('wr', a0, d)]
    if bus:
        op = bus[0]
        if not hasattr(st, 'cnt'):
            pass
    out_line = None
    # each bus op: 1 idle, 3 active, 1 idle
    if bus:
        op = bus[0]
        st.setdefault('phase', 0)
        ph = st['phase']
        active = 1 <= ph <= 3
        st['cs'] = 1 if active else 0
        st['a0'] = op[1]
        st['wr'] = 1 if (op[0] == 'wr' and active) else 0
        st['rd'] = 1 if (op[0] == 'rd' and active) else 0
        if op[0] == 'wr':
            st['din'] = op[2]
        st['phase'] = ph + 1
        if st['phase'] == 5:
            st['phase'] = 0
            bus.pop(0)
    else:
        st['cs'] = st['wr'] = st['rd'] = 0
        st['a0'] = r.randrange(2)
    if rxd_hold == 0:
        st['rxd'] = r.randrange(2) if r.random() < 0.7 else 1
        rxd_hold = r.choice([1, 2, 3, 4, 8, 16, 30, 64, 100, 200])
    rxd_hold -= 1
    if r.random() < 0.0005:
        st['cts'] ^= 1
    if r.random() < 0.001:
        st['dsr'] ^= 1
    txc = 1 if r.random() < 0.3 else 0
    rxc = 1 if r.random() < 0.3 else 0
    print(st['reset'], st['cs'], st['a0'], st['wr'], st['rd'], '%02x' % st['din'],
          txc, rxc, st['rxd'], st['cts'], st['dsr'])
