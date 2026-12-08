#!/usr/bin/env python3
"""By-eye review sheets for the photos that PASSED the automatic checks (rules 4 and 7 — kitchen/outdoor
scene, wrong dish — and the overall "professional food-magazine photo" bar need eyes).

Writes tool/photos_v2/audit/sheets/NNN.jpg (20 numbered tiles, dish name under each) and NNN.json
  [{"n": 1, "id": dishId, "name": dish name}, ...]
Reviewers write tool/photos_v2/audit/verdicts/NNN.json = {"fail": [tile numbers]}; then
  python3 tool/photos_v2/collect_review.py  -> audit/review.json
"""
import glob, json, os, sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, HERE)
import audit_images as au

OUT = os.path.join(HERE, 'audit', 'sheets')


def names():
    n = {d['id']: d['name'] for d in json.load(open(os.path.join(ROOT, 'assets/data/dishes.json')))}
    for f in glob.glob(os.path.join(ROOT, 'assets/data/recipes/*.json')) + glob.glob(os.path.join(ROOT, 'assets/data/drinks/*.json')):
        for r in json.load(open(f)):
            n[r['id']] = r['title']
    return n


def main():
    audit = json.load(open(os.path.join(HERE, 'audit', 'audit.json')))
    os.makedirs(OUT, exist_ok=True)
    nm = names()
    # Incremental: photos already on a sheet keep their sheet; new ones go on new sheets.
    have = set()
    for f in glob.glob(os.path.join(OUT, '*.json')):
        have |= {t['id'] for t in json.load(open(f))}
    start = len(glob.glob(os.path.join(OUT, '*.json')))
    ids = sorted(k for k, a in audit.items() if k not in have and not a.get('fails') and os.path.exists(os.path.join(au.CACHE, k + '.jpg')))
    ids = ids[:len(ids) - len(ids) % 20] if not os.environ.get('FINAL') else ids  # full sheets only until the last run
    try:
        font = ImageFont.truetype(os.path.join(ROOT, 'assets/fonts/Inter.ttf'), 15)
    except Exception:
        font = None
    cols, W, H, per = 5, 300, 225, 20
    for s in range(0, len(ids), per):
        chunk = ids[s:s + per]
        no = f'{start + s // per + 1:03d}'
        S = Image.new('RGB', (cols * W, ((len(chunk) + cols - 1) // cols) * (H + 22)), 'white')
        d = ImageDraw.Draw(S)
        index = []
        for i, k in enumerate(chunk):
            im = Image.open(os.path.join(au.CACHE, k + '.jpg')).convert('RGB')
            im.thumbnail((W - 6, H - 4))
            x, y = (i % cols) * W, (i // cols) * (H + 22)
            S.paste(im, (x + 3, y + 2))
            label = f'{i + 1}. {nm.get(k, k)} ({k.split("-")[0]})'
            d.text((x + 4, y + H), label[:38], fill='black', font=font)
            index.append({'n': i + 1, 'id': k, 'name': nm.get(k, k)})
        S.save(os.path.join(OUT, no + '.jpg'), quality=80)
        json.dump(index, open(os.path.join(OUT, no + '.json'), 'w'), ensure_ascii=False)
    print(len(ids), 'new photos on', (len(ids) + per - 1) // per, 'new sheets; total sheets', start + (len(ids) + per - 1) // per)


if __name__ == '__main__':
    main()
