#!/usr/bin/env python3
"""Parallel version of the photo search (same rules as match_photos.py + match_photos_commons.py):
for every dish not yet decided, search Wikipedia (name + cuisine, then name) and, if no article
photo matches, search Wikimedia Commons file names. Then fetch licences for new matches.
"""
import json, os, sys, threading, time
from concurrent.futures import ThreadPoolExecutor, as_completed

sys.path.insert(0, os.path.dirname(__file__))
import match_photos as m
import match_photos_commons as mc

lock = threading.Lock()


def one(d, countries):
    did, cid, name, aliases = d
    import re
    base = re.sub(r'\s*\(.*?\)', '', name).strip()
    names = list(dict.fromkeys([name, base, *aliases]))
    adj = countries.get(cid, {}).get('adjective', '')
    for q in (f'{name} {adj} food', name):
        for p in m.search(q):
            if m.usable(p, names):
                return did, {'title': p['title'], 'file': p['pageimage'], 'url': p['thumbnail']['source']}
    return did, mc.search_file(name, aliases)


def main():
    cache = json.load(open(m.CACHE))
    items, countries = m.dishes()
    todo = [d for d in items if d[0] not in cache]
    # Searched earlier with no Wikipedia photo: still need the Commons file search.
    commons_only = [d for d in items if d[0] in cache and cache[d[0]] is None]
    print(f'{len(todo)} dishes to search, {len(commons_only)} to try on Commons', flush=True)
    done = found = 0
    with ThreadPoolExecutor(4) as ex:
        futs = [ex.submit(one, d, countries) for d in todo]
        futs += [ex.submit(lambda d: (d[0], mc.search_file(d[2], d[3])), d) for d in commons_only]
        todo = todo + commons_only
        for f in as_completed(futs):
            did, r = f.result()
            with lock:
                cache[did] = r
                done += 1
                found += 1 if r else 0
                if done % 100 == 0:
                    json.dump(cache, open(m.CACHE, 'w'), ensure_ascii=False)
                    print(f'searched {done}/{len(todo)} found {found}', flush=True)
    json.dump(cache, open(m.CACHE, 'w'), ensure_ascii=False)
    print(f'search done: found {found} of {len(todo)}', flush=True)

    # Licences for Wikipedia-article matches that don't have one yet (Commons matches carry theirs).
    files = sorted({v['file'] for v in cache.values() if v and 'license' not in v})
    lic = m.licences(files)
    for k, v in list(cache.items()):
        if v and 'license' not in v:
            l = lic.get(v['file']) or lic.get(v['file'].replace('_', ' '))
            if not l or l['nonfree'] or not l['license']:
                cache[k] = None
                continue
            v.update(license=l['license'], artist=l['artist'][:120], filePage=l['page'])
    json.dump(cache, open(m.CACHE, 'w'), ensure_ascii=False)
    print(f'licences checked for {len(files)} files', flush=True)


if __name__ == '__main__':
    main()
