#!/usr/bin/env python3
"""For dishes still without a photo: look up the dish's own name (and aliases); when Wikipedia
redirects it to another article (its own statement that they are the same dish, e.g. "Plov" ->
"Pilaf"), use that article's photo — unless the article is about an ingredient."""
import json, os, re, sys
sys.path.insert(0, os.path.dirname(__file__))
import match_photos as m


def main():
    cache = json.load(open(m.CACHE))
    items, _ = m.dishes()
    todo = [d for d in items if not cache.get(d[0])]
    names = {d[0]: list(dict.fromkeys([d[2], re.sub(r'\s*\(.*?\)', '', d[2]).strip(), m.main_dish(d[2]), *d[3]])) for d in todo}
    pages = m.pages_for_titles(sorted({t for ns in names.values() for t in ns if t}))
    hit = 0
    for did, *_ in todo:
        for t in names[did]:
            p = pages.get(t)
            if not p or 'thumbnail' not in p or 'pageimage' not in p or 'disambiguation' in (p.get('pageprops') or {}):
                continue
            if m.BAD_FILE.search(p['pageimage']) or not re.search(r'\.(jpe?g|png|webp)$', p['pageimage'], re.I):
                continue
            desc = p.get('description', '') or ''
            if m.INGREDIENT.search(desc) or not (m.FOOD.search(desc) or m.FOOD.search(p['title'])):
                continue
            if m.usable(p, names[did]) or p['title'] != t:  # direct match, or Wikipedia's redirect for this name
                cache[did] = {'title': p['title'], 'file': p['pageimage'], 'url': p['thumbnail']['source'], 'redirect': p['title'] != t}
                hit += 1
                break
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
    print(f'redirect/main-dish matches: {hit}', flush=True)


if __name__ == '__main__':
    main()
