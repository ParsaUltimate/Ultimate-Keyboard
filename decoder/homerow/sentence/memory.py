# How often each piece of text followed the last few in your own earlier lines, mixed into the model's predictions.
import numpy as np
VECS = 100000

class Memory:

    def __init__(self, V, dev=None, order=3, uni=0.02, caps=(0.08, 0.25, 0.45), mus=(30.0, 3.0, 1.0)):
        self.V, self.dev, self.order = (V, dev, order)
        self.cnt = [dict() for _ in range(order)]
        self.u = np.zeros(V, np.float64)
        self.set(uni, caps, mus)

    def set(self, uni, caps, mus, tws=None):
        assert len(caps) <= self.order, 'the memory was built for fewer pieces before'
        self.uni, self.caps, self.mus, self.vecs, self.U = (uni, caps, mus, {}, None)
        self.tws = tws or (0.0,) * len(caps)

    def add(self, ids, start=1, weight=1.0):
        for i in range(start, len(ids)):
            t = ids[i]
            self.u[t] += weight
            for n in range(1, self.order + 1):
                if i - n < 0:
                    break
                d = self.cnt[n - 1].setdefault(tuple(ids[i - n:i]), {})
                d[t] = d.get(t, 0.0) + weight
        self.vecs, self.U = ({}, None)

    def vec(self, tail):
        if tail not in self.vecs:
            if len(self.vecs) >= VECS:
                self.vecs = {}
            keep, add = (1.0, {})
            for n in range(1, len(self.caps) + 1):
                d = self.cnt[n - 1].get(tail[-n:]) if len(tail) >= n else None
                if not d:
                    break
                N = sum(d.values())
                w = self.caps[n - 1] * N / (N + self.mus[n - 1] + self.tws[n - 1] * len(d))
                keep *= 1 - w
                for t in add:
                    add[t] *= 1 - w
                for t, c in d.items():
                    add[t] = add.get(t, 0.0) + w * c / N
            self.vecs[tail] = (np.fromiter(add.keys(), np.int64, len(add)), np.fromiter(add.values(), np.float32, len(add)), keep)
        return self.vecs[tail]
