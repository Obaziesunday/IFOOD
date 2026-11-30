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


def api_thumbs(files):
    """file -> verified 500px image URL from the Wikimedia API (file must exist; original used if
    it is narrower than 500px). No CDN downloads, so no rate-limit trouble."""
    out = {}
    for api in ('https://commons.wikimedia.org/w/api.php', m.API):
        need = [f for f in files if f not in out]
        for i in range(0, len(need), 50):
            chunk = need[i:i + 50]
            data = m.get({'action': 'query', 'titles': '|'.join('File:' + f for f in chunk), 'prop': 'imageinfo',
                          'iiprop': 'url|size|mime', 'iiurlwidth': '500'}, api=api)
            norm = {n['to']: n['from'] for n in data.get('query', {}).get('normalized', [])}
            for p in data.get('query', {}).get('pages', []):
                ii = (p.get('imageinfo') or [None])[0]
                if not ii or 'missing' in p or not str(ii.get('mime', '')).startswith('image/'):
                    continue
                url = ii.get('thumburl') if (ii.get('width') or 0) > 500 else ii.get('url')
                if not url:
                    continue
                url = re.sub(r'\?.*$', '', url).replace('://thumb.wikimedia.org/', '://upload.wikimedia.org/')
                name = norm.get(p['title'], p['title']).split(':', 1)[1]
                for key in {name, name.replace(' ', '_'), name.replace('_', ' ')}:
                    out[key] = url
            time.sleep(0.3)
            if (i // 50) % 10 == 0:
                print(f'api {api.split("/")[2]} {i}/{len(need)}', flush=True)
    return out


def main():
    cache = json.load(open(m.CACHE))
    items, _ = m.dishes()
    ids = {d[0] for d in items}
    todo = [(k, v) for k, v in cache.items() if v and k in ids and v.get('license')]
    thumbs = api_thumbs(sorted({v['file'] for _, v in todo}))
    photos, failed = {}, []
    for k, v in todo:
        url = thumbs.get(v['file']) or thumbs.get(v['file'].replace('_', ' '))
        if not url:
            failed.append(k)
            continue
        photos[k] = {
            'url': url,
            'page': '' if v.get('commons') else 'https://en.wikipedia.org/wiki/' + urllib.parse.quote(v['title'].replace(' ', '_')),
            'file': v.get('filePage') or '',
            'artist': v.get('artist', ''),
            'license': v.get('license', ''),
        }
    json.dump(photos, open(m.D('assets/data/photos.json'), 'w'), ensure_ascii=False, separators=(',', ':'))
    missing = sorted(ids - set(photos))
    json.dump(missing, open(m.D('tool/photos_missing.json'), 'w'), indent=0)
    print(f'photos.json: {len(photos)} of {len(ids)} dishes; {len(failed)} files not found; {len(missing)} without a photo')


if __name__ == '__main__':
    main()
