#!/usr/bin/env python3
"""Second pass for dishes match_photos.py found no Wikipedia photo for: search Wikimedia Commons
files directly. A file is accepted only when its name contains EVERY word of the dish name (or of
one alias) — e.g. "Tuwo shinkafa with miyan kuka.jpg" for "Tuwo Shinkafa" — it is a photo
(jpg/png/webp), and its licence is free. Updates tool/photo_cache.json and assets/data/photos.json.
"""
import json, os, re, sys, time, urllib.parse

sys.path.insert(0, os.path.dirname(__file__))
import match_photos as m

API = 'https://commons.wikimedia.org/w/api.php'
STOP = {'the', 'a', 'an', 'and', 'with', 'of', 'de', 'la', 'le', 'al', 'el', 'style', 'n', 'in', 'on', 'en'}
NOT_FOOD = re.compile(r'(map|flag|logo|coat[_ ]of|icon|diagram|locator|seal|emblem|banner|poster|stamp|coin|sign|menu|restaurant[_ ]front|street[_ ]view|\.svg$|\.pdf$|\.tif)', re.I)


def words(s):
    return [w for w in m.norm(s).split() if w not in STOP and len(w) > 1]


def commons(params):
    old = m.API
    m.API = API
    try:
        return m.get(params)
    finally:
        m.API = old


def search_file(name, aliases):
    names = [n for n in dict.fromkeys([re.sub(r'\s*\(.*?\)', '', name).strip(), *aliases]) if n]
    for n in names:
        ws = words(n)
        if not ws or (len(ws) == 1 and len(ws[0]) < 5):
            continue  # too generic to trust a file-name match ("tea", "rice")
        data = commons({'action': 'query', 'generator': 'search', 'gsrsearch': f'intitle:"{n}" filetype:bitmap', 'gsrnamespace': '6',
                        'gsrlimit': '10', 'prop': 'imageinfo', 'iiprop': 'url|extmetadata|size', 'iiurlwidth': '500',
                        'iiextmetadatafilter': 'LicenseShortName|Artist|NonFree'})
        time.sleep(0.6)
        for p in sorted(data.get('query', {}).get('pages', []), key=lambda p: p.get('index', 99)):
            title = p['title'].split(':', 1)[1]
            if NOT_FOOD.search(title) or not re.search(r'\.(jpe?g|png|webp)$', title, re.I):
                continue
            fw = set(words(title.rsplit('.', 1)[0]))
            if not set(ws) <= fw:
                continue
            ii = (p.get('imageinfo') or [{}])[0]
            md = ii.get('extmetadata', {})
            lic = (md.get('LicenseShortName') or {}).get('value', '')
            if not lic or (md.get('NonFree') or {}).get('value') not in (None, '', 'false', False):
                continue
            if (ii.get('width') or 0) < 300:
                continue
            return {
                'title': name, 'file': title, 'url': ii.get('thumburl') or ii.get('url'),
                'license': lic, 'artist': re.sub(r'<[^>]+>', '', (md.get('Artist') or {}).get('value', '')).strip()[:120],
                'filePage': ii.get('descriptionurl', ''), 'commons': True,
            }
    return None


def main():
    cache = json.load(open(m.CACHE))
    items, _ = m.dishes()
    todo = [d for d in items if cache.get(d[0]) is None and not (cache.get(d[0]) or {}).get('commonsTried')]
    print(f'{len(todo)} dishes without a Wikipedia photo', flush=True)
    found = 0
    for n, (did, cid, name, aliases) in enumerate(todo):
        r = search_file(name, aliases)
        if r:
            cache[did] = r
            found += 1
        if n % 100 == 0:
            json.dump(cache, open(m.CACHE, 'w'), ensure_ascii=False)
            print(f'commons {n}/{len(todo)} found {found}', flush=True)
    json.dump(cache, open(m.CACHE, 'w'), ensure_ascii=False)
    print(f'commons found {found}', flush=True)


if __name__ == '__main__':
    main()
