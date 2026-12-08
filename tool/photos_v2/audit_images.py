#!/usr/bin/env python3
"""Global image audit: every photo in assets/data/photos.json against the 7 IFOOD photo rules.

  python3 tool/photos_v2/audit_images.py            # resumable; writes tool/photos_v2/audit/audit.json
Step 1: original size of each Commons file (imageinfo API, 50 files per request) -> rule 1.
Step 2: download the served thumbnail (cached in $IFOOD_IMG_CACHE) and run image_rules.analyze -> rules 2-6.
"""
import io, json, os, sys, time, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, HERE)
import image_rules

OUT = os.path.join(HERE, 'audit', 'audit.json')
CACHE = os.environ.get('IFOOD_IMG_CACHE', '/tmp/claude-0/-home-user-ifood/4c9e7fc8-a8f4-552c-a431-d2ca629db73c/scratchpad/imgcache')
UA = {'User-Agent': 'IFOOD-photo-audit/1.0 (image quality audit)'}


class Throttled(Exception):
    pass


def get(url, tries=3, pace=1.0):
    """Wikimedia's servers throttle this workspace (HTTP 429, about half the requests at one per second).
    A 429 is retried after a short pause, then reported as Throttled — never as a broken image.
    Only 400/403/404/410 mean the image really does not load."""
    for i in range(tries):
        time.sleep(pace)
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=40) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code in (400, 403, 404, 410):
                return None
            time.sleep(5)
        except Exception:
            time.sleep(2 * (i + 1))
    raise Throttled(url)


def commons_sizes(titles):
    out = {}
    for i in range(0, len(titles), 50):
        chunk = titles[i:i + 50]
        q = urllib.parse.urlencode({'action': 'query', 'format': 'json', 'prop': 'imageinfo', 'iiprop': 'size|url',
                                    'iiurlwidth': 1280, 'titles': '|'.join(chunk)})
        try:
            raw = get('https://en.wikipedia.org/w/api.php?' + q, tries=3)  # Commons files via Wikipedia's API (Commons' own API throttles this workspace)
        except Throttled:
            print('Wikipedia API throttled: using the photo cache for sizes', flush=True)
            break
        if not raw:
            continue
        d = json.loads(raw)
        norm = {n['to']: n['from'] for n in d['query'].get('normalized', [])}
        for p in d['query']['pages'].values():
            ii = (p.get('imageinfo') or [{}])[0]
            t = norm.get(p['title'], p['title'])
            out[t] = {'w': ii.get('width', 0), 'h': ii.get('height', 0), 'thumb1280': ii.get('thumburl', ''), 'original': ii.get('url', '')}
        time.sleep(1)
    return out


def via_commons(url):
    """upload.wikimedia.org throttles this workspace hard; the same thumbnail from commons.wikimedia.org's
    thumb.php is not throttled."""
    if 'upload.wikimedia.org/wikipedia/commons/' not in url:
        return url
    path = url.split('?')[0].split('/wikipedia/commons/', 1)[1]
    parts = path.split('/')
    if parts[0] == 'thumb':
        name, last = parts[3], parts[4]
        w = int(last.split('px-')[0]) if 'px-' in last and last.split('px-')[0].isdigit() else 500
    else:
        name, w = parts[2], 500
    return 'https://commons.wikimedia.org/w/thumb.php?' + urllib.parse.urlencode({'f': urllib.parse.unquote(name), 'w': min(w, 500)})


_pc = {}


def cached_size(k):
    """Fallback when Wikipedia's API is throttled: tool/photo_cache.json holds the 960 px thumbnail URL that
    matched each photo. Commons only returns the unscaled original when it is narrower than 960 px."""
    if not _pc:
        _pc.update(json.load(open(os.path.join(ROOT, 'tool', 'photo_cache.json'))))
    u = (_pc.get(k) or {}).get('url', '')
    if not u:
        return {}
    return {'w': 960 if '/thumb/' in u else 959, 'approx': True}


def cached_image(key, url, pace=1.0):
    url = via_commons(url)
    os.makedirs(CACHE, exist_ok=True)
    f = os.path.join(CACHE, key + '.jpg')
    if not os.path.exists(f):
        raw = get(url, pace=pace)
        if not raw:
            return None
        try:
            Image.open(io.BytesIO(raw)).convert('RGB').save(f, quality=90)
        except Exception:
            return None
    return Image.open(f).convert('RGB')


def main():
    photos = json.load(open(os.path.join(ROOT, 'assets/data/photos.json')))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    audit = json.load(open(OUT)) if os.path.exists(OUT) else {}
    need = [k for k, v in photos.items() if k not in audit or audit[k].get('url') != v['url']]
    titles = sorted({urllib.parse.unquote(photos[k]['file'].rsplit('/wiki/', 1)[-1]).replace('_', ' ') for k in need if '/wiki/File:' in photos[k]['file']})
    print(f'{len(photos)} photos, {len(need)} to audit, {len(titles)} Commons files', flush=True)
    sp = os.path.join(os.path.dirname(OUT), 'sizes.json')
    sizes = json.load(open(sp)) if os.path.exists(sp) else {}
    sizes.update(commons_sizes([t for t in titles if t not in sizes]))
    json.dump(sizes, open(sp, 'w'), ensure_ascii=False)
    print(f'sizes: {len(sizes)}', flush=True)

    # The 10 core countries (Home cards, signature recipes, drinks) first.
    core = ('nigeria', 'ghana', 'jamaica', 'india', 'italy', 'japan', 'mexico', 'morocco', 'turkey', 'uk')
    need.sort(key=lambda k: (k.split('-')[0] not in core, '-c-' in k, k))

    done = 0
    for rnd in range(8):  # passes: throttled images are tried again on the next pass
        later = []
        for k in need:
            try:
                img = cached_image(k, photos[k]['url'])
            except Throttled:
                later.append(k)
                continue
            v = photos[k]
            t = urllib.parse.unquote(v['file'].rsplit('/wiki/', 1)[-1]).replace('_', ' ')
            s = sizes.get(t) or cached_size(k)
            r = {'url': v['url'], 'file': v['file'], 'w': s.get('w', 0), 'h': s.get('h', 0), 'thumb1280': s.get('thumb1280', ''), 'w_approx': bool(s.get('approx'))}
            if img is None:
                r['fails'] = ['0 broken (does not load)']
            else:
                r.update(image_rules.analyze(img))
            if r['w'] and r['w'] < (960 if r['w_approx'] else 1000):
                r['fails'] = ['1 resolution'] + r['fails']
            audit[k] = r
            done += 1
            if done % 25 == 0:
                json.dump(audit, open(OUT, 'w'), ensure_ascii=False, indent=0)
                print(f'{done}/{len(need)} (pass {rnd + 1}, {len(later)} throttled so far)', flush=True)
        need = later
        json.dump(audit, open(OUT, 'w'), ensure_ascii=False, indent=0)
        if not need:
            break
    json.dump(audit, open(OUT, 'w'), ensure_ascii=False, indent=0)
    print('done', len(audit))


if __name__ == '__main__':
    main()
