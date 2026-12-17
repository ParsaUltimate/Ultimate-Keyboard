# Where a request's time goes, for speed checks only (HOMEROW_SENT_TIMES=1, which nothing sets).
import json
import sys
import time
PARTS = ('ae', 'ev', 'dl')

class Times:

    def __init__(self):
        import mlx.core as mx
        import numpy as np
        self.s = dict.fromkeys(PARTS, 0.0)
        self.n = dict.fromkeys(PARTS, 0)
        self.i = dict(steps=0, ms=0.0, **dict.fromkeys(PARTS, 0.0))
        self.orig = [(mx, 'async_eval', mx.async_eval), (mx, 'eval', mx.eval), (np, 'array', np.array)]
        mx.async_eval = self.wrap(mx.async_eval, 'ae')
        mx.eval = self.wrap(mx.eval, 'ev')
        np.array = self.wrap(np.array, 'dl', lambda a: bool(a) and isinstance(a[0], mx.array))

    def close(self):
        for m, name, f in self.orig:
            setattr(m, name, f)

    def wrap(self, f, part, only=None):
        s, n = (self.s, self.n)

        def timed(*a, **k):
            if only is not None and (not only(a)):
                return f(*a, **k)
            t = time.perf_counter()
            try:
                return f(*a, **k)
            finally:
                s[part] += time.perf_counter() - t
                n[part] += 1
        return timed

    def request(self, kind, f, *a, **k):
        s0, n0, t = (dict(self.s), dict(self.n), time.perf_counter())
        try:
            return f(*a, **k)
        finally:
            ms = (time.perf_counter() - t) * 1000
            row = dict(k=kind, ms=round(ms, 3))
            for p in PARTS:
                row[p] = round((self.s[p] - s0[p]) * 1000, 3)
                row['n' + p] = self.n[p] - n0[p]
            row['idle'] = {x: round(v * 1000, 3) if x in PARTS else round(v, 3) for x, v in self.i.items()}
            self.i = dict(steps=0, ms=0.0, **dict.fromkeys(PARTS, 0.0))
            print('SENT_TIMES ' + json.dumps(row), file=sys.stderr, flush=True)

    def idle(self, f):
        s0, t = (dict(self.s), time.perf_counter())
        r = f()
        if r:
            self.i['steps'] += 1
        self.i['ms'] += (time.perf_counter() - t) * 1000
        for p in PARTS:
            self.i[p] += self.s[p] - s0[p]
        return r
