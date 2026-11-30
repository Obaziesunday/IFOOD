#!/usr/bin/env python3
"""Validate world-country files written for PRD v3.0.

Usage: python3 tool/validate_world.py <batch.json>   (list of [iso2, name, id])
Checks tool/world_meta/<id>.json and tool/dishes_src/world/<id>.json for each country.
"""
import json, os, re, sys
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
UNITS = {'g','kg','ml','l','tsp','tbsp','cup','piece','clove','bunch','pinch','can','slice','sprig','handful','to taste'}
AISLES = {'produce','meat','fish','spices','pantry','dairy','drinks','bakery','frozen'}
CATS = {'main','soup','stew','rice','side','snack','street','breakfast','dessert','salad','bread'}
TAGS = set('spicy vegetarian vegan quick sweet comfort street-food healthy impressive party gluten-free seafood chicken beef goat lamb pork fish breakfast dessert soup rice grill fried baked refreshing hot-drink cold-drink caffeinated dairy festive'.split())
HEX = re.compile(r'^#[0-9A-Fa-f]{6}$')
LANGS = ['fr','es','pt','pcm','hi']
errors = []
def err(w, m): errors.append(f'{w}: {m}')
def num(v): return isinstance(v,(int,float)) and not isinstance(v,bool)

def check(iso, name, cid):
    mp = os.path.join(ROOT,'tool','world_meta',f'{cid}.json')
    cp = os.path.join(ROOT,'tool','dishes_src','world',f'{cid}.json')
    for p in (mp,cp):
        if not os.path.exists(p): err(cid, f'missing {os.path.relpath(p, ROOT)}'); return
    try: m = json.load(open(mp,encoding='utf-8')); c = json.load(open(cp,encoding='utf-8'))
    except Exception as e: err(cid, f'bad json {e}'); return
    if m.get('id') != cid or m.get('iso2') != iso: err(cid,'meta id/iso2 mismatch')
    for k in ['name','adjective','greeting','greetingMeaning','heroEmoji','region']:
        if not isinstance(m.get(k),str) or not m.get(k): err(cid,f'meta.{k}')
    for k in ['primaryColor','secondaryColor','accentColor']:
        if not HEX.match(str(m.get(k,''))): err(cid,f'meta.{k} must be #RRGGBB')
    if m.get('measurementDefault') not in ('cups','grams','grams_spoons'): err(cid,'meta.measurementDefault')
    nt = m.get('nameTranslations') or {}
    for l in LANGS:
        if not nt.get(l): err(cid,f'meta.nameTranslations.{l}')
    sig=[f for f in c.get('foods',[]) if f.get('signature') is True]
    if len(sig)!=1: err(cid,f'exactly one food needs "signature": true (found {len(sig)})')
    for kind, mn in (('foods',1),('drinks',0)):
        lst = c.get(kind) or []
        if len(lst) < mn: err(cid, f'{kind}: {len(lst)} < {mn}')
        names=set()
        for i,d in enumerate(lst):
            w=f'{cid}/{kind}[{i}] {d.get("name")}'
            if (d.get('name') or '').lower() in names: err(w,'duplicate')
            names.add((d.get('name') or '').lower())
            for k in ['name','category','tags','description','prepMin','cookMin','servings','ingredients','steps','kcalPerServing']:
                if k not in d: err(w,f'missing {k}')
            for t in d.get('tags',[]):
                if t not in TAGS: err(w,f'unknown tag {t}')
            if kind=='foods' and d.get('category') not in CATS: err(w,'bad category')
            if kind=='drinks' and not isinstance(d.get('isHot'),bool): err(w,'isHot bool')
            ings=d.get('ingredients',[])
            if not (2<=len(ings)<=12): err(w,'ingredients 2-12')
            for ing in ings:
                if ing.get('unit') not in UNITS or ing.get('aisle') not in AISLES or not num(ing.get('amount')) or not ing.get('name'):
                    err(w,f'bad ingredient {ing}')
            st=d.get('steps',[])
            if not ((1 if kind=='drinks' else 2)<=len(st)<=8) or not all(isinstance(s,str) and s for s in st): err(w,'steps: foods 2-8, drinks 1-8')

batch = json.load(open(sys.argv[1]))
for iso,name,cid in batch: check(iso,name,cid)
for e in errors[:150]: print('ERROR',e)
print(f'{len(errors)} error(s)' if errors else f'OK {len(batch)} countries')
sys.exit(1 if errors else 0)
