# The public slip model by context (slipctx.npz): how likely each slip is given the key, its place and the keys before.
import os
import numpy as np
KINDS = ('subN', 'subM', 'subF', 'del', 'delD', 'swap', 'insD', 'insSC', 'insN', 'insM', 'insF')
END, SAME, SPACE, START, OTHER = (10, 10, 11, 12, 13)
ND, NC, NPL, NP, NT, NK = (2, 11, 5, 14, 7, 12)
UNKNOWN, CUT = (6, 7)
EDGES = (0.5, 0.8, 1.25, 2.0, 4.0)
HERE = os.path.dirname(os.path.abspath(__file__))

def bucket(gap, median):
    if gap is None or not median or gap < 0:
        return UNKNOWN
    r = gap / median
    for i, e in enumerate(EDGES):
        if r < e:
            return i
    return len(EDGES)

def place(i, n):
    return 3 if n == 1 else 0 if i == 0 else 2 if i == n - 1 else 1

def context(cols, i, before):
    p = [START] * max(0, 3 - len(before)) + list(before[-3:])
    p3, p2, p1 = (p[-3], p[-2], p[-1])
    if i >= len(cols):
        return (0, END, 4, p1, p2, p3)
    if p1 == cols[i]:
        p1 = SAME
    dn = 1 if i + 1 < len(cols) and cols[i + 1] == cols[i] else 0
    return (dn, cols[i], place(i, len(cols)), p1, p2, p3)

class Model:

    def __init__(self, path=os.path.join(HERE, 'slipctx.npz')):
        z = np.load(path)
        N4 = z['N4'].astype(np.float64)
        self.alpha = [float(x) for x in z['alpha']]
        self.g1 = z['g1'].astype(np.float64)
        self.g12 = z['g12'].astype(np.float64)
        up = lambda N: N.reshape(-1, NP, NK).sum(1)
        N3 = up(N4)
        N2 = up(N3)
        N1 = up(N2)
        d1 = np.arange(ND * NC * NPL)
        grp = d1 // (NC * NPL) * 2 + (d1 // NPL % NC == END)
        N0 = np.stack([N1[grp == r].sum(0) for r in range(4)])
        P0 = (N0 + 0.5) / (N0 + 0.5).sum(1, keepdims=True)
        a = self.alpha
        P1 = (N1 + a[1] * P0[grp]) / (N1.sum(1, keepdims=True) + a[1])
        P2 = (N2 + a[2] * np.repeat(P1, NP, 0)) / (N2.sum(1, keepdims=True) + a[2])
        P3 = (N3 + a[3] * np.repeat(P2, NP, 0)) / (N3.sum(1, keepdims=True) + a[3])
        P4 = (N4 + a[4] * np.repeat(P3, NP, 0)) / (N4.sum(1, keepdims=True) + a[4])
        self.P = P4[:, 1:].astype(np.float32)

    @staticmethod
    def index(dn, col, pl, p1, p2, p3):
        return ((((dn * NC + col) * NPL + pl) * NP + p1) * NP + p2) * NP + p3

    def rates(self, dn, col, pl, p1, p2, p3):
        return self.P[self.index(dn, col, pl, p1, p2, p3)]

    def factor(self, tau=UNKNOWN, tau2=None):
        if tau2 is None or tau2 == CUT:
            return self.g1[tau, 1:]
        return self.g12[tau, tau2, 1:]

    def chances(self, dn, col, pl, p1, p2, p3, tau=UNKNOWN, tau2=None):
        return self.rates(dn, col, pl, p1, p2, p3) * self.factor(tau, tau2)
