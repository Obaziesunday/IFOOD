#!/usr/bin/env python3
"""Photos v2, step 1 — gather SEVERAL Wikimedia Commons photo candidates per dish (not just the
first Wikipedia image), with the metadata needed to rank them:
  - the matched article's images, the dish's Commons category, and a Commons file-name search
  - size, licence, author, and whether Commons rates it a Quality / Featured / Valued image
Writes tool/photos_v2/candidates_commons.json  {dishId: [ {file, width, height, license, artist,
filePage, quality, thumb} ... ]}. Uses only the Wikimedia API (no image downloads).
"""
import json, os, re, sys, time
from concurrent.futures import ThreadPoolExecutor, as_completed

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..'))
import match_photos as m

COMMONS = 'https://commons.wikimedia.org/w/api.php'
OUT = os.path.join(HERE, 'candidates_commons.json')
BAD = re.compile(r'(?<![a-z])(map|flag|logo|coat[_ ]of|icon|diagram|locator|seal|emblem|banner|poster|stamp|coin|sign|menu|stall|vendor|seller|'
                 r'market|shop|store|restaurant|street|festival|people|man|woman|girl|boy|child|cooking|preparation|preparing|making|'
                 r'kitchen|chef|recipe[_ ]card|collage|montage|screenshot|packaging|package|carton|label|plant|tree|field|farm|animal|'
                 r'svg|gif|tif|tiff|pdf)(?![a-z])', re.I)
GOODCAT = re.compile(r'(Quality images|Featured pictures|Valued images)', re.I)


def file_meta(files):
    out = {}
    for i in range(0, len(files), 40):
        chunk = files[i:i + 40]
        try:
            data = m.get({'action': 'query', 'titles': '|'.join('File:' + f for f in chunk), 'prop': 'imageinfo|categories',
                          'iiprop': 'url|size|mime|extmetadata', 'iiurlwidth': '330', 'cllimit': 'max',
                          'iiextmetadatafilter': 'LicenseShortName|Artist|NonFree'}, api=COMMONS)
        except RuntimeError:
            continue
        for p in data.get('query', {}).get('pages', []):
            ii = (p.get('imageinfo') or [None])[0]
            if not ii or not str(ii.get('mime', '')).startswith('image/jpeg') and not str(ii.get('mime', '')).startswith('image/png'):
                continue
            md = ii.get('extmetadata', {})
            lic = (md.get('LicenseShortName') or {}).get('value', '')
            if not lic or (md.get('NonFree') or {}).get('value') not in (None, '', 'false', False):
                continue
            w, h = ii.get('width', 0), ii.get('height', 0)
            if w < 800 or h < 500 or not (0.6 <= w / max(h, 1) <= 2.0):
                continue
            cats = ' '.join(c['title'] for c in p.get('categories', []))
            name = p['title'].split(':', 1)[1]
            out[name] = {
                'file': name, 'width': w, 'height': h, 'license': lic,
                'artist': re.sub(r'<[^>]+>', '', (md.get('Artist') or {}).get('value', '')).strip()[:120],
                'filePage': ii.get('descriptionurl', ''), 'quality': bool(GOODCAT.search(cats)),
                'thumb': re.sub(r'\?.*$', '', ii.get('thumburl') or '').replace('://thumb.wikimedia.org/', '://upload.wikimedia.org/'),
                'original': ii.get('url', ''),
            }
        time.sleep(0.3)
    return out


def candidates_for(d, cache):
    did, cid, name, aliases = d
    files = []
    v = cache.get(did)
    try:
        if v and not v.get('commons') and v.get('title'):
            # every image used in the dish's own Wikipedia article
            data = m.get({'action': 'query', 'titles': v['title'], 'prop': 'images', 'imlimit': '50'})
            for p in data.get('query', {}).get('pages', []):
                files += [i['title'].split(':', 1)[1] for i in p.get('images', [])]
        # the dish's Commons category (named after the article or the dish)
        for cat in dict.fromkeys([v.get('title') if v else None, re.sub(r'\s*\(.*?\)', '', name).strip()]):
            if not cat:
                continue
            data = m.get({'action': 'query', 'list': 'categorymembers', 'cmtitle': 'Category:' + cat, 'cmtype': 'file', 'cmlimit': '40'}, api=COMMONS)
            files += [x['title'].split(':', 1)[1] for x in data.get('query', {}).get('categorymembers', [])]
        if v and v.get('file'):
            files.append(v['file'])
    except RuntimeError:
        pass
    files = [f for f in dict.fromkeys(files) if not BAD.search(m.norm(f)) and re.search(r'\.(jpe?g|png)$', f, re.I)]
    return did, files[:30]


def main():
    cache = json.load(open(m.CACHE))
    items, _ = m.dishes()
    done = json.load(open(OUT)) if os.path.exists(OUT) else {}
    todo = [d for d in items if d[0] not in done]
    print(f'{len(todo)} dishes to gather', flush=True)
    n = 0
    with ThreadPoolExecutor(3) as ex:
        for f in as_completed([ex.submit(candidates_for, d, cache) for d in todo]):
            did, files = f.result()
            meta = file_meta(files) if files else {}
            done[did] = sorted(meta.values(), key=lambda x: (not x['quality'], -x['width']))[:10]
            n += 1
            if n % 100 == 0:
                json.dump(done, open(OUT, 'w'), ensure_ascii=False)
                print(f'gathered {n}/{len(todo)}', flush=True)
    json.dump(done, open(OUT, 'w'), ensure_ascii=False)
    print(f'done: {sum(1 for v in done.values() if v)} dishes have Commons candidates', flush=True)


if __name__ == '__main__':
    main()
