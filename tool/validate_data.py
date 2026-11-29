#!/usr/bin/env python3
"""Validate IFOOD content JSON against docs/DATA_SCHEMA.md.

Usage: python3 tool/validate_data.py [countryId ...]   (no args = all countries)
Exit code 1 if any error.
"""
import json, os, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'data')
COUNTRIES = ['nigeria', 'ghana', 'jamaica', 'india', 'italy', 'japan', 'mexico', 'turkey', 'morocco', 'uk']
SIGS = {
    'nigeria': (['jollof-rice', 'egusi-soup', 'suya', 'pepper-soup', 'ofada-rice-ayamase'], ['chapman', 'zobo']),
    'ghana': (['jollof-rice-ghana-style', 'waakye', 'groundnut-stew', 'kelewele', 'banku-tilapia'], ['sobolo', 'asana']),
    'jamaica': (['jerk-chicken', 'curry-goat', 'ackee-saltfish', 'rice-and-peas', 'oxtail'], ['sorrel', 'ginger-beer']),
    'india': (['butter-chicken', 'biryani', 'chana-masala', 'palak-paneer', 'tandoori-chicken'], ['mango-lassi', 'masala-chai']),
    'italy': (['spaghetti-carbonara', 'margherita-pizza', 'lasagna', 'risotto', 'tiramisu'], ['espresso', 'aperol-spritz-zero']),
    'japan': (['tonkotsu-ramen', 'sushi-rolls', 'chicken-katsu-curry', 'gyoza', 'miso-soup'], ['matcha-latte', 'ramune']),
    'mexico': (['birria-tacos', 'chicken-enchiladas', 'guacamole-chips', 'pozole', 'chiles-rellenos'], ['horchata', 'agua-fresca']),
    'turkey': (['adana-kebab', 'lahmacun', 'menemen', 'baklava', 'iskender-kebab'], ['turkish-coffee', 'ayran']),
    'morocco': (['chicken-tagine', 'couscous', 'harira-soup', 'lamb-pastilla', 'moroccan-salad'], ['mint-tea', 'avocado-smoothie']),
    'uk': (['sunday-roast', 'full-english', 'fish-and-chips', 'shepherds-pie', 'chicken-tikka-masala'], ['builders-tea', 'pimms-zero']),
}
UNITS = {'g', 'kg', 'ml', 'l', 'tsp', 'tbsp', 'cup', 'piece', 'clove', 'bunch', 'pinch', 'can', 'slice', 'sprig', 'handful', 'to taste'}
AISLES = {'produce', 'meat', 'fish', 'spices', 'pantry', 'dairy', 'drinks', 'bakery', 'frozen'}
DIFF = {'beginner', 'intermediate', 'chef'}
CATS = {'main', 'soup', 'stew', 'rice', 'side', 'snack', 'street', 'breakfast', 'dessert', 'salad', 'bread', 'drink'}
TAGS = set('spicy vegetarian vegan quick sweet comfort street-food healthy impressive party gluten-free seafood chicken beef goat lamb pork fish breakfast dessert soup rice grill fried baked refreshing hot-drink cold-drink caffeinated dairy festive'.split())
LANGS = ['fr', 'es', 'pt', 'pcm', 'hi']
LOCS = {'uk', 'us', 'ng', 'gh'}
PANTRY_MIN = {'nigeria': 100, 'ghana': 100, 'jamaica': 100, 'india': 100, 'morocco': 100}

errors = []


def err(where, msg):
    errors.append(f'{where}: {msg}')


def load(path):
    if not os.path.exists(path):
        err(path, 'missing file')
        return None
    try:
        with open(path, encoding='utf-8') as f:
            return json.load(f)
    except Exception as e:  # noqa
        err(path, f'invalid JSON: {e}')
        return None


def num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def check_full(item, where, cid, is_drink, pantry_ids):
    for k in ['id', 'countryId', 'title', 'slug', 'emoji', 'difficulty', 'prepMin', 'cookMin', 'servings', 'story',
              'type', 'category', 'tags', 'ingredients', 'steps', 'nutrition', 'translations']:
        if k not in item:
            err(where, f'missing {k}')
    if item.get('countryId') != cid:
        err(where, 'countryId mismatch')
    if item.get('id') != f"{cid}-{item.get('slug')}":
        err(where, 'id must be <countryId>-<slug>')
    if item.get('difficulty') not in DIFF:
        err(where, 'bad difficulty')
    if item.get('category') not in CATS:
        err(where, f"bad category {item.get('category')}")
    for t in item.get('tags', []):
        if t not in TAGS:
            err(where, f'unknown tag {t}')
    if is_drink:
        for k in ['isHot', 'isAlcoholFree']:
            if not isinstance(item.get(k), bool):
                err(where, f'{k} must be bool')
    if item.get('verifiedBy') not in (None,):
        err(where, 'verifiedBy must be null')
    for k in ['kcal', 'protein', 'carbs', 'fat']:
        if not num(item.get('nutrition', {}).get(k)):
            err(where, f'nutrition.{k} missing')
    for lang in LANGS:
        tr = item.get('translations', {}).get(lang)
        if not tr or not tr.get('title') or not tr.get('storySummary'):
            err(where, f'translations.{lang} title/storySummary missing')
    ings = item.get('ingredients', [])
    if len(ings) < 2:
        err(where, 'too few ingredients')
    tot = {'kcal': 0, 'protein': 0, 'carbs': 0, 'fat': 0}
    for i, ing in enumerate(ings):
        w = f'{where}.ingredients[{i}]'
        for k in ['key', 'name', 'amount', 'unit', 'aisle', 'nutrition', 'cost', 'nameTranslations']:
            if k not in ing:
                err(w, f'missing {k}')
        if ing.get('unit') not in UNITS:
            err(w, f"bad unit {ing.get('unit')}")
        if ing.get('aisle') not in AISLES:
            err(w, f"bad aisle {ing.get('aisle')}")
        if not num(ing.get('amount')):
            err(w, 'amount must be number')
        pid = ing.get('pantryId')
        if pid and pantry_ids is not None and pid not in pantry_ids:
            err(w, f'pantryId {pid} not found in any pantry file')
        for k in ['kcal', 'protein', 'carbs', 'fat']:
            v = ing.get('nutrition', {}).get(k)
            if not num(v):
                err(w, f'nutrition.{k}')
            else:
                tot[k] += v
        for loc in LOCS:
            if not num(ing.get('cost', {}).get(loc)):
                err(w, f'cost.{loc}')
        for lang in LANGS:
            if not ing.get('nameTranslations', {}).get(lang):
                err(w, f'nameTranslations.{lang}')
    sv = item.get('servings') or 1
    per = tot['kcal'] / sv
    nk = item.get('nutrition', {}).get('kcal')
    if num(nk) and nk > 0 and per > 0 and not (0.6 <= per / nk <= 1.6):
        err(where, f'nutrition.kcal {nk} far from ingredient sum/servings {per:.0f}')
    steps = item.get('steps', [])
    if len(steps) < (3 if is_drink else 6):
        err(where, f'too few steps ({len(steps)})')
    for i, st in enumerate(steps):
        w = f'{where}.steps[{i}]'
        if st.get('order') != i + 1:
            err(w, 'order must be sequential from 1')
        for k in ['instruction', 'chefInstruction', 'tip']:
            if not st.get(k):
                err(w, f'missing {k}')
        if not num(st.get('timerSec')):
            err(w, 'timerSec')
        for a in st.get('alerts', []) or []:
            if not num(a.get('atSec')) or a['atSec'] >= (st.get('timerSec') or 0):
                err(w, 'alert atSec must be < timerSec')
        for lang in LANGS:
            tr = (st.get('translations') or {}).get(lang)
            if not tr or not tr.get('instruction') or not tr.get('chefInstruction') or not tr.get('tip'):
                err(w, f'translations.{lang}')
            elif len(tr.get('alerts') or []) != len(st.get('alerts') or []):
                err(w, f'translations.{lang}.alerts length')


def all_pantry_ids():
    ids = set()
    for c in COUNTRIES:
        p = os.path.join(ROOT, 'pantry', f'{c}.json')
        if os.path.exists(p):
            try:
                ids |= {x.get('id') for x in json.load(open(p, encoding='utf-8'))}
            except Exception:
                pass
    return ids


def check_country(cid):
    pids = all_pantry_ids()
    recipes = load(os.path.join(ROOT, 'recipes', f'{cid}.json'))
    if recipes is not None:
        slugs = [r.get('slug') for r in recipes]
        for s in SIGS[cid][0]:
            if s not in slugs:
                err(f'recipes/{cid}', f'missing signature {s}')
        for r in recipes:
            check_full(r, f"recipes/{cid}/{r.get('slug')}", cid, False, pids)
    drinks = load(os.path.join(ROOT, 'drinks', f'{cid}.json'))
    if drinks is not None:
        slugs = [r.get('slug') for r in drinks]
        for s in SIGS[cid][1]:
            if s not in slugs:
                err(f'drinks/{cid}', f'missing signature drink {s}')
        for r in drinks:
            check_full(r, f"drinks/{cid}/{r.get('slug')}", cid, True, pids)
    # Community catalogs are no longer bundled (Signature-only rule, PRD v3.0 final).
    cat = None
    if cat is not None:
        for kind, mn in (('foods', 100), ('drinks', 15)):
            lst = cat.get(kind, [])
            if len(lst) < mn:
                err(f'catalog/{cid}', f'{kind}: {len(lst)} < {mn}')
            names = set()
            for i, d in enumerate(lst):
                w = f'catalog/{cid}/{kind}[{i}] {d.get("name")}'
                n = (d.get('name') or '').lower()
                if n in names:
                    err(w, 'duplicate name')
                names.add(n)
                for k in ['name', 'category', 'tags', 'description', 'prepMin', 'cookMin', 'servings', 'ingredients', 'steps', 'kcalPerServing']:
                    if k not in d:
                        err(w, f'missing {k}')
                for t in d.get('tags', []):
                    if t not in TAGS:
                        err(w, f'unknown tag {t}')
                if kind == 'foods' and d.get('category') not in CATS:
                    err(w, f"bad category {d.get('category')}")
                if kind == 'drinks' and not isinstance(d.get('isHot'), bool):
                    err(w, 'isHot must be bool')
                ings = d.get('ingredients', [])
                if not (3 <= len(ings) <= 12):
                    err(w, 'ingredients count')
                for ing in ings:
                    if ing.get('unit') not in UNITS or ing.get('aisle') not in AISLES or not num(ing.get('amount')) or not ing.get('name'):
                        err(w, f'bad ingredient {ing}')
                if not (2 <= len(d.get('steps', [])) <= 8) or not all(isinstance(s, str) and s for s in d.get('steps', [])):
                    err(w, 'steps must be 2-8 strings')
    pantry = load(os.path.join(ROOT, 'pantry', f'{cid}.json'))
    if pantry is not None:
        mn = PANTRY_MIN.get(cid, 20)
        if len(pantry) < mn:
            err(f'pantry/{cid}', f'{len(pantry)} items < {mn}')
        seen = set()
        for i, p in enumerate(pantry):
            w = f'pantry/{cid}[{i}] {p.get("id")}'
            if p.get('id') in seen:
                err(w, 'duplicate id')
            seen.add(p.get('id'))
            if not str(p.get('id', '')).startswith(cid + '-'):
                err(w, 'id must start with countryId-')
            for k in ['name', 'originCountry', 'aisle', 'nameTranslations', 'swaps']:
                if k not in p:
                    err(w, f'missing {k}')
            if p.get('aisle') not in AISLES:
                err(w, 'bad aisle')
            locs = {s.get('location') for s in p.get('swaps', [])}
            if not {'uk', 'us'} <= locs:
                err(w, 'needs uk and us swaps')
            for s in p.get('swaps', []):
                if s.get('location') not in LOCS:
                    err(w, f"bad location {s.get('location')}")
                for k in ['swapName', 'shop', 'aisle', 'price', 'currency', 'authenticity', 'note']:
                    if k not in s:
                        err(w, f'swap missing {k}')
                a = s.get('authenticity')
                if not num(a) or not (0 <= a <= 100):
                    err(w, 'authenticity 0-100')


def main():
    targets = sys.argv[1:] or COUNTRIES
    for c in targets:
        if c not in COUNTRIES:
            print('unknown country', c)
            sys.exit(2)
        check_country(c)
    vp = os.path.join(ROOT, 'videos.json')
    if os.path.exists(vp) and not sys.argv[1:]:
        v = load(vp) or {}
        for k, x in v.items():
            if x.get('youtubeVideoId') and len(x['youtubeVideoId']) != 11:
                err(f'videos/{k}', 'youtubeVideoId must be 11 chars')
    if errors:
        for e in errors[:200]:
            print('ERROR', e)
        print(f'{len(errors)} error(s)')
        sys.exit(1)
    print('OK', ', '.join(targets))


if __name__ == '__main__':
    main()
