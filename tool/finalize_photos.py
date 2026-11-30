#!/usr/bin/env python3
"""Turn tool/photo_cache.json into assets/data/photos.json.

Every photo URL is normalised to a standard 500px Wikimedia thumbnail on upload.wikimedia.org
(which browsers can load cross-origin) and CHECKED: it must return 200 with an image content type.
If the 500px thumbnail doesn't exist (small original), the original file is used when it is
under 2 MB. Anything that doesn't load is dropped and reported.
"""
import json, os, re, sys, time, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(__file__))
import match_photos as m

UA = m.UA


def candidates(url):
    u = re.sub(r'\?.*$', '', url)
    u = u.replace('://thumb.wikimedia.org/', '://upload.wikimedia.org/')
    mt = re.match(r'(https://upload\.wikimedia\.org/wikipedia/[^/]+)/thumb/(\w/\w\w)/([^/]+)/[^/]+$', u)
    if mt:
        base, h, f = mt.groups()
        return [f'{base}/thumb/{h}/{f}/500px-{f}', f'{base}/{h}/{f}']
    return [u]


def ok(url, original=False):
    for i in range(3):
        try:
            req = urllib.request.Request(url, method='GET', headers={'User-Agent': UA, 'Range': 'bytes=0-1023'})
            with urllib.request.urlopen(req, timeout=30) as r:
                ct = r.headers.get('Content-Type', '')
                size = int((r.headers.get('Content-Range') or '/0').split('/')[-1] or 0)
                return ct.startswith('image/') and (not original or size < 2_000_000)
        except urllib.error.HTTPError as e:
            if e.code in (404, 400, 403):
                return False
            time.sleep(2 * (i + 1))
        except Exception:
            time.sleep(2 * (i + 1))
    return False


def resolve(item):
    k, v = item
    cs = candidates(v['url'])
    for i, c in enumerate(cs):
        if ok(c, original=i > 0):
            return k, c
    return k, None


def main():
    cache = json.load(open(m.CACHE))
    items, _ = m.dishes()
    ids = {d[0] for d in items}
    todo = [(k, v) for k, v in cache.items() if v and k in ids and v.get('license')]
    # Wikipedia-pass entries got their licence in match_photos step 3; Commons-pass entries carry one.
    res = {}
    with ThreadPoolExecutor(12) as ex:
        for n, (k, url) in enumerate(ex.map(resolve, todo)):
            res[k] = url
            if n % 250 == 0:
                print(f'checked {n}/{len(todo)}', flush=True)
    photos, failed = {}, []
    for k, v in todo:
        url = res.get(k)
        if not url:
            failed.append(k)
            continue
        page = v.get('filePage') or ''
        photos[k] = {
            'url': url,
            'page': '' if v.get('commons') else 'https://en.wikipedia.org/wiki/' + urllib.parse.quote(v['title'].replace(' ', '_')),
            'file': page,
            'artist': v.get('artist', ''),
            'license': v.get('license', ''),
        }
    json.dump(photos, open(m.D('assets/data/photos.json'), 'w'), ensure_ascii=False, separators=(',', ':'))
    missing = sorted(ids - set(photos))
    json.dump(missing, open(m.D('tool/photos_missing.json'), 'w'), indent=0)
    print(f'photos.json: {len(photos)} of {len(ids)} dishes; {len(failed)} URLs failed to load; {len(missing)} without a photo')


if __name__ == '__main__':
    main()
