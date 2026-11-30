#!/usr/bin/env python3
"""Re-run matching for every dish still without a photo (match_photos.usable now also accepts the
general dish article, and Wikimedia failures are retried instead of recorded as "no photo").
Then run verify_photos.py and finalize_photos.py."""
import json, os, re, sys
from concurrent.futures import ThreadPoolExecutor, as_completed

sys.path.insert(0, os.path.dirname(__file__))
import match_photos as m
import match_photos_commons as mc


def names_for(name, aliases):
    base = re.sub(r'\s*\(.*?\)', '', name).strip()
    return list(dict.fromkeys([name, base, *aliases]))


def main():
    cache = json.load(open(m.CACHE))
    items, countries = m.dishes()
    todo = [d for d in items if not cache.get(d[0])]
    print(f'{len(todo)} dishes without a photo', flush=True)

    # 1. Exact / redirect titles in batches.
    cand = {d[0]: names_for(d[2], d[3]) for d in todo}
    titles = sorted({t for d in todo for t in cand[d[0]] + [f'{re.sub(r"[(].*?[)]", "", d[2]).strip()} (food)', f'{re.sub(r"[(].*?[)]", "", d[2]).strip()} (dish)']})
    pages = m.pages_for_titles(titles)
    hit = 0
    for did, cid, name, aliases in todo:
        for t in cand[did] + [f'{name} (food)', f'{name} (dish)']:
            p = pages.get(t)
            if m.usable(p, cand[did]):
                cache[did] = {'title': p['title'], 'file': p['pageimage'], 'url': p['thumbnail']['source']}
                hit += 1
                break
    json.dump(cache, open(m.CACHE, 'w'), ensure_ascii=False)
    print(f'titles: {hit} new', flush=True)

    # 2. Search (Wikipedia, then Commons file names) for the rest, 4 at a time.
    rest = [d for d in todo if not cache.get(d[0])]

    def one(d):
        did, cid, name, aliases = d
        adj = countries.get(cid, {}).get('adjective', '')
        try:
            for q in (f'{name} {adj} food', name):
                for p in m.search(q):
                    if m.usable(p, cand[did]):
                        return did, {'title': p['title'], 'file': p['pageimage'], 'url': p['thumbnail']['source']}
            return did, mc.search_file(name, aliases)
        except RuntimeError:
            return did, None

    done = found = 0
    with ThreadPoolExecutor(4) as ex:
        for f in as_completed([ex.submit(one, d) for d in rest]):
            did, r = f.result()
            cache[did] = r
            done += 1
            found += bool(r)
            if done % 100 == 0:
                json.dump(cache, open(m.CACHE, 'w'), ensure_ascii=False)
                print(f'searched {done}/{len(rest)} found {found}', flush=True)
    json.dump(cache, open(m.CACHE, 'w'), ensure_ascii=False)
    print(f'search done: {found} more', flush=True)

    # 3. Licences for new article matches.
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
    print(f'licences: {len(files)} files', flush=True)


if __name__ == '__main__':
    main()
