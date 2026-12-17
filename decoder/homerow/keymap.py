# The ten home-row keys and the characters each one stands for, on QWERTY or Norman.
import os
QWERTY = {'a': 'qaz', 's': 'wsx', 'e': 'edc', 't': 'rfv', 'g': 'tgb', 'y': 'yhn', 'n': 'ujm', 'i': 'ik,', 'o': 'ol.', 'h': "p;/'"}
NORMAN = {'a': 'qaz', 's': 'wsx', 'e': 'dec', 't': 'ftv', 'g': 'kgb', 'y': 'jyp', 'n': 'unm', 'i': 'ri,', 'o': 'lo.', 'h': ";h/'"}

def _layout():
    v = os.environ.get('HOMEROW_LAYOUT', '').strip().lower()
    if not v:
        try:
            p = os.path.join(os.path.expanduser(os.environ.get('NAIMER_SUPPORT') or '~/Library/Application Support/Naimer Keyboard'), 'layout')
            v = open(p, encoding='utf-8').read().strip().lower()
        except OSError:
            v = ''
    return 'norman' if v == 'norman' else 'qwerty'
LAYOUT = _layout()
COLUMNS = dict(NORMAN if LAYOUT == 'norman' else QWERTY)
SHIFTED = {':': ';', '?': '/', '"': "'", '<': ',', '>': '.'}
HOME_KEYS = 'asetgynioh'
KEY_OF = {}
for _key, _chars in COLUMNS.items():
    for _c in _chars:
        KEY_OF[_c] = _key
        if _c.isalpha():
            KEY_OF[_c.upper()] = _key
for _shifted, _base in SHIFTED.items():
    KEY_OF[_shifted] = KEY_OF[_base]
CANDIDATES = {k: '' for k in HOME_KEYS}
for _c, _key in KEY_OF.items():
    CANDIDATES[_key] += _c

def encode(text: str) -> str:
    return ''.join((KEY_OF.get(c, c) for c in text))

def is_valid_decoding(typed: str, decoded: str) -> bool:
    return len(typed) == len(decoded) and encode(decoded) == typed
