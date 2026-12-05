#!/usr/bin/env python3
"""Photos v2, step 3 — download small thumbnails of each dish's candidates (Pexels first, then the
best Commons ones), auto-score them, drop the obviously bad ones, and make ONE contact sheet per dish
(numbered tiles) for the by-eye review.

Auto-checks (photos failing these never reach review):
  - too dark (mean brightness < 70) or blown out (> 225)
  - blurry (variance of the Laplacian below a threshold relative to the image)
  - washed out / grey (very low colourfulness)
Writes tool/photos_v2/review/sheets/<dishId>.jpg and tool/photos_v2/review/manifest.json
  {dishId: {dish, country, tiles: [ {n, source, id/file, alt} ]}}
Then split the manifest into batches (batches/NN.json) for the review agents (see PHOTOS_V2.md).
"""
import io, json, os, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..'))
import match_photos as m
import gather_openverse as gov

REV = os.path.join(HERE, 'review')
SHEETS = os.path.join(REV, 'sheets')
UA = {'User-Agent': 'IFOOD-photo-tool/1.0 (review thumbnails)'}


def fetch(url):
    for i in range(6):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={**UA, **(gov.auth() if 'openverse' in url else {})}), timeout=30) as r:
                return Image.open(io.BytesIO(r.read())).convert('RGB')
        except urllib.error.HTTPError as e:
            if e.code in (404, 400, 403):
                return None
            time.sleep(10 * (i + 1))  # 429: slow down
        except Exception:
            time.sleep(3 * (i + 1))
    return None


def score(img):
    g = np.asarray(img.convert('L').resize((256, 192)), dtype=np.float32)
    bright = float(g.mean())
    lap = g[1:-1, 1:-1] * 4 - g[:-2, 1:-1] - g[2:, 1:-1] - g[1:-1, :-2] - g[1:-1, 2:]
    sharp = float(lap.var())
    a = np.asarray(img.resize((128, 96)), dtype=np.float32)
    rg, yb = a[..., 0] - a[..., 1], 0.5 * (a[..., 0] + a[..., 1]) - a[..., 2]
    colour = float(np.sqrt(rg.std() ** 2 + yb.std() ** 2) + 0.3 * np.sqrt(rg.mean() ** 2 + yb.mean() ** 2))
    return bright, sharp, colour


def ok(img):
    b, s, c = score(img)
    return 70 <= b <= 225 and s >= 60 and c >= 18


def sheet(tiles, path):
    W, H, cols = 300, 225, 3
    rows = (len(tiles) + cols - 1) // cols
    out = Image.new('RGB', (cols * W, rows * H), 'white')
    d = ImageDraw.Draw(out)
    try:
        font = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 34)
    except Exception:
        font = ImageFont.load_default()
    for i, img in enumerate(tiles):
        t = img.copy()
        t.thumbnail((W * 2, H * 2))
        # centre-crop to 4:3 like the app's cards
        w, h = t.size
        tw, th = (w, int(w * 3 / 4)) if w * 3 / 4 <= h else (int(h * 4 / 3), h)
        t = t.crop(((w - tw) // 2, (h - th) // 2, (w + tw) // 2, (h + th) // 2)).resize((W - 6, H - 6))
        x, y = (i % cols) * W, (i // cols) * H
        out.paste(t, (x + 3, y + 3))
        d.rectangle([x + 6, y + 6, x + 52, y + 50], fill='black')
        d.text((x + 16, y + 9), str(i + 1), fill='white', font=font)
    out.save(path, quality=80)


def prepare(d, pex, com):
    did, cid, name, aliases = d
    cands = [('openverse', p) for p in (pex.get(did) or [])[:8]]
    tiles, meta = [], []
    for src, c in cands:
        img = fetch(c['thumb'])
        if img is None or not ok(img):
            continue
        tiles.append(img)
        meta.append({'n': len(tiles), 'source': src, 'ref': c.get('id') or c.get('file'), 'alt': c.get('alt') or (c.get('title', '') + ' | ' + ', '.join(c.get('tags', [])))})
        if len(tiles) == 9:
            break
    if tiles:
        sheet(tiles, os.path.join(SHEETS, f'{did}.jpg'))
    return did, name, cid, meta


def main():
    os.makedirs(SHEETS, exist_ok=True)
    items, countries = m.dishes()
    load = lambda f: json.load(open(os.path.join(HERE, f))) if os.path.exists(os.path.join(HERE, f)) else {}
    pex, com = load('candidates_openverse.json'), {}
    man_path = os.path.join(REV, 'manifest.json')
    manifest = json.load(open(man_path)) if os.path.exists(man_path) else {}
    todo = [d for d in items if d[0] not in manifest and (pex.get(d[0]) or com.get(d[0]))]
    print(f'{len(todo)} dishes to prepare', flush=True)
    with ThreadPoolExecutor(4) as ex:
        for n, (did, name, cid, meta) in enumerate(ex.map(lambda d: prepare(d, pex, com), todo)):
            manifest[did] = {'dish': name, 'country': countries.get(cid, {}).get('name', cid), 'tiles': meta}
            if n % 50 == 0:
                json.dump(manifest, open(man_path, 'w'), ensure_ascii=False)
                print(f'prepared {n}/{len(todo)}', flush=True)
    json.dump(manifest, open(man_path, 'w'), ensure_ascii=False)
    # Review batches of 80 dishes each (only dishes with at least one tile).
    ids = [k for k, v in manifest.items() if v['tiles']]
    os.makedirs(os.path.join(REV, 'batches'), exist_ok=True)
    for i in range(0, len(ids), 80):
        json.dump({k: manifest[k] for k in ids[i:i + 80]}, open(os.path.join(REV, 'batches', f'{i // 80:03d}.json'), 'w'), ensure_ascii=False, indent=1)
    print(f'{len(ids)} dishes in {(len(ids) + 79) // 80} review batches', flush=True)


if __name__ == '__main__':
    main()
