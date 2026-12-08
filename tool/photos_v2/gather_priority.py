#!/usr/bin/env python3
"""Priority photo candidates for the 10 core countries (Home country cards, signature recipes, drinks).

For each dish: Commons search (originals >= 1200 px wide, JPEG) + the Openverse candidates already gathered
(>= 1000 px). Downloads small thumbnails, runs the automatic rules (image_rules.analyze) and writes one
numbered contact sheet per dish for the by-eye pick:
  tool/photos_v2/priority/sheets/<dishId>.jpg  and  tool/photos_v2/priority/manifest.json
"""
import glob, io, json, os, sys, time, urllib.parse, urllib.request

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, HERE)
import audit_images as au
import image_rules

OUT = os.path.join(HERE, 'priority')
CORE = ('nigeria', 'ghana', 'jamaica', 'india', 'italy', 'japan', 'mexico', 'morocco', 'turkey', 'uk')
SKIP_WORDS = ('menu', 'logo', 'restaurant', 'market', 'cooking', 'chef', 'kitchen', 'stall', 'vendor', 'woman', 'man ', 'people', 'festival', 'sign', 'shop', 'store', 'street', 'packag', 'label', 'map', 'drawing', 'illustration', 'stamp')


def dishes():
    sc = json.load(open(os.path.join(HERE, 'showcase.json')))
    cat = {d['id']: d for d in json.load(open(os.path.join(ROOT, 'assets/data/dishes.json')))}
    out = {}
    for c in CORE:
        recipes = json.load(open(os.path.join(ROOT, f'assets/data/recipes/{c}.json')))
        drinks = json.load(open(os.path.join(ROOT, f'assets/data/drinks/{c}.json')))
        byid = {r['id']: r for r in recipes + drinks}
        for i in sc.get(c, []) + [r['id'] for r in recipes + drinks]:
            r = byid.get(i) or cat.get(i) or {}
            name = r.get('title') or r.get('name') or i
            out[i] = {'name': name, 'aliases': r.get('aliases') or [], 'country': c}
    return out


def openverse_search(q):
    """Openverse search across Flickr AND Wikimedia Commons (Commons' own API throttles this workspace)."""
    import gather_openverse as gov
    url = gov.API + '?' + urllib.parse.urlencode({'q': q, 'page_size': 40, 'license_type': 'commercial,modification', 'mature': 'false'})
    for i in range(4):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={**gov.UA, **gov.auth()}), timeout=40) as r:
                results = json.load(r).get('results', [])
            break
        except Exception:
            time.sleep(15 * (i + 1))
    else:
        return []
    res = []
    for x in results:
        w, h = x.get('width') or 0, x.get('height') or 0
        title = (x.get('title') or '').lower()
        if any(word in title for word in SKIP_WORDS):
            continue
        lic = f"{(x.get('license') or '').upper().replace('PDM', 'Public domain mark').replace('CC0', 'CC0')} {x.get('license_version') or ''}".strip()
        lic = lic if lic.startswith(('CC0', 'Public')) else 'CC ' + lic
        if 'wikimedia' in (x.get('provider') or x.get('source') or ''):
            if w < 1200:
                continue
            res.append({'source': 'commons', 'ref': x['id'], 'w': w, 'h': h, 'thumb': x['url'], 'original': x['url'],
                        'filePage': x.get('foreign_landing_url', ''), 'license': lic, 'artist': (x.get('creator') or '')[:80], 'title': x.get('title')})
        else:
            u = x.get('url') or ''
            if w < 1000 or 'staticflickr' not in u:
                continue
            res.append({'source': 'openverse', 'ref': x['id'], 'w': w, 'h': h, 'thumb': u.replace('_b.jpg', '_n.jpg'), 'url': u,
                        'landing': x.get('foreign_landing_url', ''), 'creator': x.get('creator') or '', 'license': lic,
                        'provider': x.get('provider') or 'flickr', 'title': x.get('title')})
    return res


def main():
    os.makedirs(os.path.join(OUT, 'sheets'), exist_ok=True)
    ov = json.load(open(os.path.join(HERE, 'candidates_openverse.json')))
    photos = json.load(open(os.path.join(ROOT, 'assets/data/photos.json')))
    part = os.environ.get('PART', '')  # run several parts in parallel: PART=1/3, 2/3, 3/3
    mpath = os.path.join(OUT, f'manifest{"-" + part.replace("/", "of") if part else ""}.json')
    done_elsewhere = {}
    for f in glob.glob(os.path.join(OUT, 'manifest*.json')):
        done_elsewhere.update(json.load(open(f)))
    manifest = json.load(open(mpath)) if os.path.exists(mpath) else {}
    only = set(sys.argv[1:])
    for i, (did, d) in enumerate(dishes().items()):
        if (only and did not in only) or (not only and did in done_elsewhere):
            continue
        if part and i % int(part.split('/')[1]) != int(part.split('/')[0]) - 1:
            continue
        cands = []
        if did in photos:
            v = photos[did]
            cands.append({'source': 'current', 'ref': v['file'], 'thumb': v['url'], 'w': 0})
        for x in ov.get(did, []):
            if (x.get('w') or 0) >= 1000:
                cands.append({'source': 'openverse', 'ref': x['id'], 'w': x['w'], 'h': x.get('h'), 'thumb': x['url'].replace('_b.jpg', '_n.jpg'),
                              'url': x['url'], 'landing': x['landing'], 'creator': x['creator'], 'license': x['license'], 'provider': x['provider']})
        seen = {c['ref'] for c in cands}
        for q in [d['name'], d['name'] + ' food']:
            for c in openverse_search(q):
                if c['ref'] not in seen:
                    seen.add(c['ref'])
                    cands.append(c)
        tiles = []
        for c in cands[:40]:
            key = 'p_' + str(abs(hash(c['thumb'])))
            img = None
            for _ in range(3):
                try:
                    img = au.cached_image(key, c['thumb'], pace=0.2 if 'wikimedia' not in c['thumb'] else 1.0)
                    break
                except au.Throttled:
                    pass
            if img is None:
                continue
            r = image_rules.analyze(img)
            c['fails'] = r['fails']
            c['key'] = key
            if c['source'] == 'current' or not r['fails']:
                tiles.append(c)
            if len([t for t in tiles if t['source'] != 'current']) >= 15:
                break
        for n, t in enumerate(tiles, 1):
            t['n'] = n
        manifest[did] = {**d, 'tiles': tiles}
        sheet(did, d, tiles)
        json.dump(manifest, open(mpath, 'w'), ensure_ascii=False, indent=1)
        print(did, len(cands), 'candidates,', len(tiles), 'tiles', flush=True)


def sheet(did, d, tiles, cols=4, W=300, H=225):
    rows = max(1, (len(tiles) + cols - 1) // cols)
    S = Image.new('RGB', (cols * W, rows * (H + 16) + 22), 'white')
    dr = ImageDraw.Draw(S)
    dr.text((4, 4), f"{did}  —  {d['name']}", fill='black')
    for i, t in enumerate(tiles):
        im = Image.open(os.path.join(au.CACHE, t['key'] + '.jpg')).convert('RGB')
        im.thumbnail((W - 4, H - 4))
        x, y = (i % cols) * W, 22 + (i // cols) * (H + 16)
        S.paste(im, (x + 2, y + 2))
        label = f"{t['n']}. {t['source']} {t.get('w') or ''}" + (' CURRENT ' + ','.join(f[:1] for f in t['fails']) if t['source'] == 'current' else '')
        dr.text((x + 3, y + H), label, fill='red' if t['source'] == 'current' else 'black')
    S.save(os.path.join(OUT, 'sheets', did + '.jpg'), quality=82)


if __name__ == '__main__':
    main()
