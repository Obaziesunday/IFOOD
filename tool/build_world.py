#!/usr/bin/env python3
"""Merge world-country sources into the app's bundled data.

- tool/world_meta/<id>.json      -> assets/data/countries.json (after the 10 Signature countries)
- assets/data/catalog/<id>.json  (non-Signature, as written by contributors) is moved to
  tool/world_catalog/<id>.json, and all of tool/world_catalog/*.json is merged into
  assets/data/world_catalog.json  ({id: {foods, drinks}})
Re-run after adding or editing any world country.
"""
import json, os, shutil, sys
sys.path.insert(0, os.path.dirname(__file__))
from world_countries import WORLD, LEGACY, cid as make_id, flag

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
D = lambda *p: os.path.join(ROOT, *p)
SIG = set(LEGACY.values())
REGIONS = {'nigeria': 'Africa', 'ghana': 'Africa', 'morocco': 'Africa', 'jamaica': 'Caribbean', 'india': 'Asia',
           'japan': 'Asia', 'italy': 'Europe', 'uk': 'Europe', 'turkey': 'Middle East', 'mexico': 'Americas'}
ISO = {v: k for k, v in LEGACY.items()}

countries = [c for c in json.load(open(D('assets/data/countries.json'), encoding='utf-8')) if c['id'] in SIG]
for c in countries:
    c['signature'] = True
    c['iso2'] = ISO[c['id']]
    c['region'] = REGIONS[c['id']]
countries.sort(key=lambda c: c['order'])

os.makedirs(D('tool/world_catalog'), exist_ok=True)
missing = []
world = []
for iso, name in WORLD:
    i = make_id(iso, name)
    if i in SIG:
        continue
    src = D('assets/data/catalog', f'{i}.json')
    if os.path.exists(src):
        shutil.move(src, D('tool/world_catalog', f'{i}.json'))
    mp = D('tool/world_meta', f'{i}.json')
    if not os.path.exists(mp):
        missing.append(i)
        continue
    m = json.load(open(mp, encoding='utf-8'))
    m.update({'id': i, 'iso2': iso, 'flagEmoji': flag(iso), 'signature': False})
    world.append(m)

world.sort(key=lambda c: c['name'])
for n, c in enumerate(world):
    c['order'] = 100 + n
json.dump(countries + world, open(D('assets/data/countries.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)

merged = {}
for f in sorted(os.listdir(D('tool/world_catalog'))):
    if f.endswith('.json'):
        merged[f[:-5]] = json.load(open(D('tool/world_catalog', f), encoding='utf-8'))
json.dump(merged, open(D('assets/data/world_catalog.json'), 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
print(f'countries: {len(countries)} signature + {len(world)} world; catalogs merged: {len(merged)}; missing meta: {missing[:10]}{"…" if len(missing) > 10 else ""} ({len(missing)})')
