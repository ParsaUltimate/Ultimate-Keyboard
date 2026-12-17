# A typed word read as two words whose space was not pressed: how the shown text maps back onto the keys.
from homerow.keymap import encode

def split_at(typed_w, text_w):
    i = text_w.find(' ')
    if 0 < i < len(text_w) - 1 and ' ' not in text_w[i + 1:] and (encode(text_w[:i] + text_w[i + 1:]) == typed_w):
        return i
    return None

def counts(typed, shown):
    d = len(shown) - len(typed)
    if d == 0:
        return [1] * len(typed)
    if d < 0 or d > len(typed):
        return None
    best = {0: (0, ())}
    for j, k in enumerate(typed):
        new = {}
        for e, (miss, c) in best.items():
            i = j + e
            if i < len(shown):
                x = (miss + (encode(shown[i]) != k), c + (1,))
                new[e] = min(new.get(e, x), x)
            if e < d and i + 1 < len(shown) and (split_at(k, shown[i] + ' ' + shown[i + 1]) is not None):
                x = (miss, c + (2,))
                new[e + 1] = min(new.get(e + 1, x), x)
        best = new
    return list(best[d][1]) if d in best else None
