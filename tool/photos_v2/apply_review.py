#!/usr/bin/env python3
"""Photos v2, step 5 — turn the review decisions into assets/data/photos.json.

Reads tool/photos_v2/review/decisions/*.json, each {dishId: {"pick": n|null, "closest": "search term"|null}}
written by the review agents (pick = tile number on the dish's contact sheet).
For "closest" dishes, step 4b (gather_closest) searches that term and they are reviewed again.
Dishes without an approved photo keep no image URL (the app shows the name card).
"""
import glob, json, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..'))
import match_photos as m


def main():
    load = lambda f: json.load(open(os.path.join(HERE, f))) if os.path.exists(os.path.join(HERE, f)) else {}
    pex, com = load('candidates_pexels.json'), load('candidates_commons.json')
    manifest = load('review/manifest.json')
    decisions = {}
    for f in sorted(glob.glob(os.path.join(HERE, 'review', 'decisions', '*.json'))):
        decisions.update(json.load(open(f)))
    photos = {}
    for did, dec in decisions.items():
        n = dec.get('pick')
        if not n:
            continue
        tile = next((t for t in manifest.get(did, {}).get('tiles', []) if t['n'] == n), None)
        if not tile:
            continue
        if tile['source'] == 'pexels':
            p = next((x for x in pex.get(did, []) if x['id'] == tile['ref']), None)
            if p:
                photos[did] = {'url': p['url'], 'page': p['page'], 'file': p['page'], 'artist': p['photographer'], 'license': 'Pexels License'}
        else:
            c = next((x for x in com.get(did, []) if x['file'] == tile['ref']), None)
            if c:
                last = c['original'].rsplit('/', 1)[1]
                url = c['original'].replace('/commons/', '/commons/thumb/', 1) + '/960px-' + last if c['width'] > 960 else c['original']
                photos[did] = {'url': url, 'page': '', 'file': c['filePage'], 'artist': c['artist'], 'license': c['license']}
    json.dump(photos, open(m.D('assets/data/photos.json'), 'w'), ensure_ascii=False, separators=(',', ':'))
    print(f'photos.json: {len(photos)} approved photos ({sum(1 for v in photos.values() if v["license"] == "Pexels License")} Pexels)')


if __name__ == '__main__':
    main()
