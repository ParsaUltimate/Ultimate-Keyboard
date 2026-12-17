# Your own slip rates, learned as you type: a multiplier on each of the public table's rates, its Gamma-Poisson
# posterior mean.
import copy
import os
import zlib
from array import array
import numpy as np
from homerow.sentence.sliptab import KINDS, ctx_at
from homerow.sentence.slipcount import one_slip
from homerow.sentence.slipctxtab import rel
KC = {k: str(i) for i, k in enumerate(KINDS)}
COLLECTED = {'near': '0', 'far': '1', 'missed': '2', 'double': '3', 'doubled': '4', 'stray': '5', 'strayfar': '6', 'swapped': '7'}
HOME = 'asetgynioh'
COL = {k: i for i, k in enumerate(HOME)}
START = 's'
OTHER = 'o'
LEVELS = 6
VERSION = 1
STILL = 100000.0

def letters_sym(keys):
    return ''.join((str(COL[c]) if c in COL else OTHER for c in keys))

def chain(kc, ctx):
    return ['', kc[0]] + [kc + ctx[:j] for j in range(len(ctx) + 1)]

class Person:
    A = (2.69, (2.35, 1.68, 4.5, 11.8, 3.19, 2.98, 570000.0, 4.85), 1.22, 950000.0, 950000.0, 950000.0)
    E = 0.277

    def __init__(self, tab, a=None, half=10000.0, weights=None, eps=0.0, etab=None):
        self.tab = tab
        if isinstance(etab, str) and etab == 'decoder':
            etab = tab
        elif etab is None or isinstance(etab, (int, float)):
            sc = self.E if etab is None else float(etab)
            if not sc > 0:
                raise ValueError('the scale E is counted at must be above 0')
            etab = copy.copy(tab)
            etab.scale = sc
            etab.table_id = tab.id_at(sc) if hasattr(tab, 'id_at') else '%s x%g far%d' % (tab.T.get('version', '?'), sc, int(tab.far))
        self.etab = etab
        self.rule = 'ctx' if getattr(tab, 'ctxd', False) else None
        a = list(a or self.A)
        self.a0 = float(a[0])
        self.a1 = tuple((float(x) for x in a[1])) if isinstance(a[1], (tuple, list)) else (float(a[1]),) * len(KINDS)
        self.aL = tuple((float(x) for x in a[2:]))
        if min((self.a0,) + self.a1 + self.aL) <= 0 or len(self.aL) != LEVELS - 2:
            raise ValueError('a prior strength for each level, each above 0')
        self.depth = next((L for L in range(2, LEVELS) if self.aL[L - 2] >= STILL), LEVELS)
        self.half = float(half or 0)
        self.d = 0.5 ** (1.0 / self.half) if self.half > 0 else 1.0
        self.w = dict(retyped=1.0, kept=1.0, mid=0.0)
        self.w.update(weights or {})
        self.eps = float(eps)
        self.idx, self.lev, self.keys_ = ({}, [[] for _ in range(LEVELS)], [])
        self.S = np.zeros(256)
        self.O = np.zeros(256)
        self.par = np.zeros(256, np.int64)
        self.n = 0
        self.k = 1.0
        self.words = 0
        self.slips = 0.0
        self.M = [1.0]
        self.ver = 0
        self.tag = ' p%x.0' % id(self)
        self.memo = {}
        self.ledger = []
        self.frozen = False
        self._at = None
        self._deep = False
        self._lv = [(np.zeros(0, np.int64), np.zeros(0, np.int64), np.zeros(0)) for _ in range(LEVELS)]
        self._key('')
        self.M = [1.0]

    def _key(self, key):
        i = self.idx.get(key)
        if i is None:
            i = self.n
            if i >= len(self.S):
                m = 2 * len(self.S)
                self.S = np.concatenate([self.S, np.zeros(m - len(self.S))])
                self.O = np.concatenate([self.O, np.zeros(m - len(self.O))])
                self.par = np.concatenate([self.par, np.zeros(m - len(self.par), np.int64)])
            self.idx[key] = i
            self.keys_.append(key)
            if len(key) > 2:
                self._deep = True
            self.par[i] = self.idx[key[:-1]] if key else -1
            self.lev[len(key)].append(i)
            self.n = i + 1
        return i

    def _add(self, arr, acc):
        k = self.k
        for key in sorted(acc, key=len):
            i = self._key(key)
            (self.S if arr == 'S' else self.O)[i] += acc[key] * k

    def tick(self):
        self.words += 1
        if self.d < 1.0:
            self.k /= self.d
            if self.k > 1e+100:
                self.S[:self.n] /= self.k
                self.O[:self.n] /= self.k
                self.ledger = [(g, x / self.k) for g, x in self.ledger]
                self.k = 1.0

    def events(self, sym, pre=None, tau=None):
        T = self.etab
        if hasattr(T, 'person_events'):
            return T.person_events(sym, pre, tau)
        kid = [int(c) if c.isdigit() else -1 for c in sym]
        n, out = (len(kid), {})

        def put(kc, ctx, p):
            if p > 0:
                out[kc, ctx] = out.get((kc, ctx), 0.0) + p
        for i, a in enumerate(kid):
            if a < 0:
                continue
            pl = T._place(i, n)
            c = ctx_at(sym, i)
            r = i
            while r and kid[r - 1] == a:
                r -= 1
            cr = ctx_at(sym, r)
            near = far = 0.0
            for b in range(10):
                if b != a and (T.far or abs(a - b) == 1):
                    if abs(a - b) == 1:
                        near += T.sub[a][b]
                    else:
                        far += T.sub[a][b]
            put('0%d' % a, c, near * T.subpl[pl])
            put('1%d' % a, c, far * T.subpl[pl])
            put('4%d' % a, cr, T.dbl)
            two = i and kid[i - 1] == a or (i + 1 < n and kid[i + 1] == a)
            if n > 1 and (not two):
                put('2%d' % a, c, T.dl[a] * T.delpl[pl])
            if i + 1 < n and kid[i + 1] >= 0:
                if kid[i + 1] == a:
                    put('3%d' % a, cr, T.del_double)
                else:
                    put('7%d' % a, c, T.swap[a][kid[i + 1]])
        for j in range(n + 1):
            p = kid[j - 1] if j else None
            q = kid[j] if j < n else None
            if (p is not None and p < 0) and (q is not None and q < 0):
                continue
            near, far = T._gap_keys(p if p is None or p >= 0 else None, q if q is None or q >= 0 else None)
            c = ctx_at(sym, j)
            for b in near:
                put('5%d' % b, c, T.near / len(near))
            for b in far:
                put('6%d' % b, c, T.farr / len(far))
        return out

    def chances(self, sym, pre=None, tau=None):
        acc, sc, dp = ({}, self.etab.scale, self.depth)
        for (kc, ctx), p in self.events(sym, pre, tau).items():
            p *= sc
            for g in chain(kc, ctx)[:dp]:
                acc[g] = acc.get(g, 0.0) + p
        self._add('S', acc)

    def slip(self, kc, ctx, w=1.0, provisional=False):
        if w <= 0:
            return
        g = chain(kc, ctx)[:self.depth]
        self._add('O', {x: w for x in g})
        if provisional:
            self.ledger.append((g, w * self.k))
        else:
            self.slips += w

    def settle(self):
        for g, x in self.ledger:
            for key in g:
                i = self.idx[key]
                self.O[i] = max(0.0, self.O[i] - x)
        self.ledger = []

    def word(self, meant, slip=None, w=1.0, provisional=False, pre=None, tau=None):
        self.tick()
        if meant:
            self.chances(meant, pre, tau)
        if slip is not None:
            self.slip(slip[0], slip[1], w, provisional)

    def refresh(self):
        n, k = (self.n, self.k)
        S, O = (self.S[:n] / k, self.O[:n] / k)
        M = np.ones(n)
        m = np.ones(n)
        m[0] = (O[0] + self.a0) / (S[0] + self.a0)
        M[0] = m[0]
        for L in range(1, self.depth):
            ii, pp, a = self._lv[L]
            if len(ii) < len(self.lev[L]):
                new = np.asarray(self.lev[L][len(ii):], np.int64)
                na = [self.a1[int(self.keys_[i][0])] for i in new.tolist()] if L == 1 else [self.aL[L - 2]] * len(new)
                ii, pp, a = (np.concatenate([ii, new]), np.concatenate([pp, self.par[new]]), np.concatenate([a, na]))
                self._lv[L] = (ii, pp, a)
            if not len(ii):
                continue
            mp = M[pp]
            mm = (O[ii] + a) / (S[ii] * mp + a)
            m[ii] = mm
            M[ii] = mp * mm
        self.m = m
        moved = True
        if self.eps > 0 and self._at is not None and (len(self._at) <= n):
            old, k0 = (self._at, len(self._at))
            used = []
            for i in range(k0, n):
                j = i
                while j >= k0:
                    j = int(self.par[j])
                used.append(old[j])
            moved = bool(np.any(np.abs(np.log(M[:k0] / old)) > self.eps)) or (k0 < n and bool(np.any(np.abs(np.log(M[k0:] / np.asarray(used))) > self.eps)))
        if moved:
            self.M = M.tolist()
            self._at = M.copy()
            self.ver += 1
            self.tag = ' p%x.%d' % (id(self), self.ver)
            self.memo = {}
        return moved

    def factor(self, kc, ctx):
        if not self._deep:
            ctx = ''
        key = kc + ctx
        v = self.memo.get(key)
        if v is None:
            idx, M = (self.idx, self.M)
            for j in range(len(ctx), -1, -1):
                i = idx.get(kc + ctx[:j])
                if i is not None and i < len(M):
                    v = M[i]
                    break
            else:
                i = idx.get(kc[0])
                v = M[i] if i is not None and i < len(M) else M[0]
            self.memo[key] = v
        return v

    @property
    def m0(self):
        return self.M[0]

    def path(self):
        n, k = (self.n, self.k)
        S, O = (self.S[:n] / k, self.O[:n] / k)
        M = np.asarray(self.M + [1.0] * (n - len(self.M)))
        out = {}
        for key, i in self.idx.items():
            if len(key) <= 2:
                par = self.par[i]
                E = S[i] * (M[par] if par >= 0 else 1.0)
                name = 'all' if not key else KINDS[int(key[0])] + ('' if len(key) == 1 else ' col%s' % key[1])
                out[name] = (float(M[i] / (M[par] if par >= 0 else 1.0)), float(O[i]), float(E))
        return out

    def table(self):
        return zlib.crc32(str(getattr(self.etab, 'table_id', '')).encode())

    def dump(self):
        n, k = (self.n, self.k)
        S, O = ((self.S[:n] / k).tolist(), (self.O[:n] / k).tolist())
        keys = [None] * n
        for key, i in self.idx.items():
            keys[i] = key
        return {'version': VERSION, 'table': self.table(), 'words': self.words, 'slipped': round(self.slips, 3), 'half': self.half, 'e': {keys[i]: float('%.6g' % S[i]) for i in range(n) if S[i] > 0 or O[i] > 0}, 'o': {keys[i]: float('%.6g' % O[i]) for i in range(n) if O[i] > 0}}

    def load(self, d):
        try:
            if isinstance(d, dict) and d.get('version') == VERSION and isinstance(d.get('fixed'), dict):
                fx = {str(k): float(v) for k, v in d['fixed'].items() if float(v) > 0}
                for key in sorted(fx, key=len):
                    for j in range(len(key) + 1):
                        self._key(key[:j])
                M = [1.0] * self.n
                for i in sorted(range(self.n), key=lambda i: len(self.keys_[i])):
                    key = self.keys_[i]
                    M[i] = fx.get(key, M[self.par[i]] if key else 1.0)
                self.M, self.memo = (M, {})
                self.ver += 1
                self.tag = ' p%x.%d' % (id(self), self.ver)
                return True
            if not isinstance(d, dict) or d.get('version') != VERSION or d.get('table') != self.table():
                return False
            S, O = (d.get('e') or {}, d.get('o') or {})
            ok = lambda key: isinstance(key, str) and len(key) < self.depth and (not key or (key[0] in '01234567' and (len(key) < 2 or key[1].isdigit()) and all((c.isdigit() or c in 'so' for c in key[2:]))))

            def num(v):
                v = float(v)
                if not np.isfinite(v) or v < 0:
                    raise ValueError('a damaged count')
                return v
            es = {key: num(v) for key, v in S.items() if ok(key)}
            os_ = {key: num(v) for key, v in O.items() if ok(key)}
            words, slips = (int(d.get('words', 0) or 0), num(d.get('slipped', 0) or 0))
            for key in sorted(set(es) | set(os_), key=len):
                for j in range(len(key)):
                    self._key(key[:j])
            self._add('S', {key: v for key, v in es.items() if v > 0})
            self._add('O', {key: v for key, v in os_.items() if v > 0})
            self.words, self.slips = (words, slips)
            self.refresh()
            return True
        except Exception:
            return False

class View:
    __slots__ = ('idx', 'M', 'n', 'ver', 'tag', 'memo', '_deep')

    def __init__(self, P):
        self.idx, self.M, self.n, self.ver, self._deep = (P.idx, array('d', P.M), P.n, P.ver, P._deep)
        self.tag = ' v%x.%d' % (id(P), P.words)
        self.memo = {}
    factor = Person.factor

def settings(env=None):
    env = os.environ if env is None else env
    out = {}
    a = env.get('HOMEROW_SLIPS_ONLINE_A', '').strip()
    if a:
        x = a.split(',')
        if len(x) != LEVELS:
            raise ValueError('HOMEROW_SLIPS_ONLINE_A needs %d numbers' % LEVELS)
        out['a'] = [float(v) if '/' not in v else tuple((float(y) for y in v.split('/'))) for v in x]
        if isinstance(out['a'][1], tuple) and len(out['a'][1]) != len(KINDS):
            raise ValueError('HOMEROW_SLIPS_ONLINE_A: %d kinds' % len(KINDS))
    h = env.get('HOMEROW_SLIPS_ONLINE_HALF', '').strip()
    if h:
        out['half'] = float(h)
    w = env.get('HOMEROW_SLIPS_ONLINE_W', '').strip()
    if w:
        out['weights'] = {k.strip(): float(v) for k, _, v in (x.partition('=') for x in w.split(',')) if k.strip()}
    e = env.get('HOMEROW_SLIPS_ONLINE_EPS', '').strip()
    if e:
        out['eps'] = float(e)
    p = env.get('HOMEROW_SLIPS_ONLINE_E', '').strip()
    if p == 'decoder':
        out['etab'] = 'decoder'
    elif p and _number(p):
        out['etab'] = float(p)
    elif p:
        import json
        from homerow.sentence.sliptab import Tab
        with open(os.path.expanduser(p), encoding='utf-8') as f:
            out['etab'] = Tab(json.load(f), scale=1.0)
    return out

def _number(x):
    try:
        float(x)
        return True
    except ValueError:
        return False

def pre_letters(line, s):
    from homerow.sentence.slipctxtab import OTHER, SPACE, START
    out = []
    for c in reversed(line[max(0, s - 3):s]):
        if c == '\n':
            out.append(START)
            break
        out.append(COL[c] if c in COL else SPACE if c == ' ' else OTHER)
    if len(out) < 3 and (not out or out[-1] != START) and (s - len(out) <= 0):
        out.append(START)
    return tuple(reversed(out[:3]))

def slip_of(typed, meant, rule=None):
    s = one_slip(typed, meant)
    if s is None:
        return None
    kind, a, b, i = s
    if rule == 'ctx':
        if kind in ('near', 'far'):
            kind = 'near' if rel(a, b) == 0 else 'far'
        elif kind in ('doubled', 'stray', 'strayfar'):
            nb = {COL[c] for c in (typed[i - 1] if i else '', typed[i + 1] if i + 1 < len(typed) else '') if c in COL}
            kind = 'doubled' if b in nb else 'stray' if any((rel(b, q) == 0 for q in nb)) else 'strayfar'
    col = b if kind in ('doubled', 'stray', 'strayfar') else a
    return (COLLECTED[kind] + str(col), ctx_at(letters_sym(typed), i))
