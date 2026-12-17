# The names of this Mac's applications, read from the Applications folders, for what is typed in Spotlight.
import os
FOLDERS = ('/Applications', '/System/Applications', '~/Applications')

def app_names(folders=FOLDERS):
    names = set()

    def entries(path):
        try:
            with os.scandir(path) as it:
                return list(it)
        except OSError:
            return []
    for folder in folders:
        for e in entries(os.path.expanduser(folder)):
            if e.name.endswith('.app'):
                names.add(e.name[:-4])
            elif not e.name.startswith('.') and e.is_dir(follow_symlinks=False):
                names.update((s.name[:-4] for s in entries(e.path) if s.name.endswith('.app')))
    return names

def front(names):
    keep = sorted({n.lower() for n in names if n and all((' ' <= c <= '~' for c in n))})
    return ''.join((n + '\n' for n in keep))
