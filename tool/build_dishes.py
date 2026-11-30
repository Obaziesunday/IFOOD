#!/usr/bin/env python3
"""Build the app's dish list from tool/dishes_src.

Sources
- tool/dishes_src/<id>.json        dishes of the 10 launch countries (their 5 curated Signature
                                   recipes stay in assets/data/recipes/<id>.json)
- tool/dishes_src/world/<id>.json  dishes of the other 185 countries; exactly one food per
                                   country has "signature": true

Outputs
- assets/data/dishes.json      every dish and drink (no cap), with id, countryId, difficulty
- assets/data/countries.json   adds language, dishCount, signatureDishId, signatureDishName

Run after tool/build_world.py whenever a dish file changes.
"""
import json, os, re, sys, unicodedata
sys.path.insert(0, os.path.dirname(__file__))
from world_countries import LEGACY

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
D = lambda *p: os.path.join(ROOT, *p)
SIG = set(LEGACY.values())


def norm(s):
    s = unicodedata.normalize('NFKD', s.lower().replace('&', ' and '))
    s = ''.join(ch for ch in s if not unicodedata.combining(ch))
    s = s.replace('ı', 'i')
    return re.sub(r'\s+', ' ', re.sub(r'[^a-z0-9ऀ-ॿ ]+', ' ', s)).strip()


def slug(s):
    return norm(s).replace(' ', '-')


def difficulty(d):
    total = (d.get('prepMin') or 0) + (d.get('cookMin') or 0)
    steps, ings = len(d.get('steps') or []), len(d.get('ingredients') or [])
    if total >= 150 or (steps >= 7 and ings >= 10):
        return 'chef'
    if total <= 40 and steps <= 4 and ings <= 8:
        return 'beginner'
    return 'intermediate'


def language(meaning):
    m = re.search(r'\(([^)]+)\)', meaning or '')
    return m.group(1).strip() if m else ''


countries = json.load(open(D('assets/data/countries.json'), encoding='utf-8'))
dishes = []
problems = []
for c in countries:
    cid = c['id']
    curated_titles = set()
    sig_id = sig_name = None
    curated_count = 0
    if cid in SIG:
        recs = json.load(open(D('assets/data/recipes', f'{cid}.json'), encoding='utf-8'))
        drinks = json.load(open(D('assets/data/drinks', f'{cid}.json'), encoding='utf-8'))
        curated_titles = {norm(r['title']) for r in recs + drinks}
        curated_count = len(recs) + len(drinks)
        sig_id, sig_name = recs[0]['id'], recs[0]['title']
        src = D('tool/dishes_src', f'{cid}.json')
    else:
        src = D('tool/dishes_src/world', f'{cid}.json')
    data = json.load(open(src, encoding='utf-8')) if os.path.exists(src) else {'foods': [], 'drinks': []}
    seen = set(curated_titles)
    n = 0
    for kind in ('foods', 'drinks'):
        drink = kind == 'drinks'
        for d in data.get(kind) or []:
            key = norm(d.get('name', ''))
            if not key or key in seen:
                continue
            seen.add(key)
            e = {k: v for k, v in d.items() if k != 'signature'}
            e['id'] = f"{cid}-{'cd' if drink else 'c'}-{slug(d['name'])}"
            e['countryId'] = cid
            e['drink'] = drink
            e['difficulty'] = difficulty(d)
            if not drink and d.get('signature') is True and cid not in SIG:
                if sig_id:
                    problems.append(f'{cid}: more than one signature')
                else:
                    e['signature'] = True
                    sig_id, sig_name = e['id'], d['name']
            dishes.append(e)
            n += 1
    if not sig_id:
        foods = [e for e in dishes if e['countryId'] == cid and not e['drink']]
        if foods:  # fall back to the first listed dish so every country has one Signature
            foods[0]['signature'] = True
            sig_id, sig_name = foods[0]['id'], foods[0]['name']
            problems.append(f'{cid}: no signature marked, used {sig_name}')
        else:
            problems.append(f'{cid}: NO DISHES')
    c['language'] = language(c.get('greetingMeaning', ''))
    c['dishCount'] = n + curated_count
    c['signatureDishId'] = sig_id
    c['signatureDishName'] = sig_name

json.dump(dishes, open(D('assets/data/dishes.json'), 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
json.dump(countries, open(D('assets/data/countries.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
total = sum(c['dishCount'] for c in countries)
print(f'{len(dishes)} catalog dishes, {total} dishes in total across {len(countries)} countries')
print(f"smallest: {sorted((c['dishCount'], c['name']) for c in countries)[:5]}")
for p in problems[:40]:
    print('NOTE', p)
