#!/usr/bin/env python3
"""Match every dish / drink to a real, freely licensed photo of THAT dish (Wikipedia /
Wikimedia Commons) and write assets/data/photos.json:

  { "<recipeId>": { "url": thumb (640px), "page": Wikipedia article, "file": Commons file page,
                    "artist": "...", "license": "CC BY-SA 4.0" } }

Rules (no generic or wrong photos):
- The Wikipedia article must be the dish itself: its title (after redirects) has to match the dish
  name or one of its aliases, and the article must describe a food or drink.
- Only free images (pilicense=free) that are photos (jpg/png/webp), never maps, flags, logos.
- Licence and author come from the file's metadata; non-free files are rejected.
Re-runnable: results are cached in tool/photo_cache.json.
"""
import difflib, json, os, re, sys, time, unicodedata, urllib.parse, urllib.request

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
D = lambda *p: os.path.join(ROOT, *p)
API = 'https://en.wikipedia.org/w/api.php'
UA = 'IFOOD-photo-matcher/1.0 (offline build tool; contact via repository)'
CACHE = D('tool/photo_cache.json')

FOOD = re.compile(r'\b(dish|dishes|food|soup|stew|bread|flatbread|drink|beverage|cuisine|dessert|cake|pastry|pastries|snack|sauce|rice|'
                  r'salad|porridge|tea|coffee|juice|meal|dumpling|dumplings|noodle|noodles|pie|sweet|confection|confectionery|condiment|'
                  r'sausage|cheese|curry|fritter|fritters|pancake|biscuit|cookie|pudding|stir|fried|grilled|roasted|skewer|kebab|'
                  r'sandwich|staple|paste|relish|chutney|pickle|beer|milk|yogurt|yoghurt|smoothie|cocktail|lemonade|syrup|jam|'
                  r'delicacy|specialty|speciality|street food|appetizer|breakfast|meatball|meatballs|pasta|cereal|flour|dough|'
                  r'omelette|egg|fish|meat|chicken|beef|lamb|goat|pork|vegetable|bean|beans|lentil|cassava|yam|plantain|maize|corn|'
                  r'sorghum|millet|tortilla|taco|wrap|roll|tart|bun|doughnut|cracker|crisps|chips|candy|halva|halwa|ice cream|'
                  r'sorbet|custard|jelly|stuffed|baked|steamed|boiled|cured|smoked|dried|fermented|spice|seasoning|marinade|dip|'
                  r'spread|filling|stuffing|garnish|side|accompaniment|preparation|recipe|cooked|cooking)\b', re.I)
INGREDIENT = re.compile(r'\b(fruit|plant|seed|seeds|species|tree|cultivar|vegetable|herb|spice|genus|crop|nut|legume|tuber|root|'
                        r'mollusc|mollusk|animal|bird|breed|ingredient|grain|cereal|flower|leaf|leaves|mushroom|fungus)\b', re.I)
BAD_FILE = re.compile(r'(map|flag|logo|coat[_ ]of[_ ]arms|\.svg$|icon|diagram|locator|seal|emblem|banner)', re.I)


def norm(s):
    s = unicodedata.normalize('NFKD', s.lower().replace('&', ' and '))
    s = ''.join(c for c in s if not unicodedata.combining(c))
    return re.sub(r'\s+', ' ', re.sub(r'[^a-z0-9 ]+', ' ', s)).strip()


def tokens(s):
    return [t for t in norm(s).split() if t not in {'the', 'a', 'an', 'and', 'with', 'of', 'de', 'la', 'le', 'al', 'el', 'style'}]


def same_name(a, b):
    """True when two names refer to the same dish (exact after normalising, or all tokens shared)."""
    na, nb = norm(a), norm(b)
    if not na or not nb:
        return False
    if na == nb or na.rstrip('s') == nb.rstrip('s'):
        return True
    # Spelling variants of the same name ("Tuwo shinkafa" / "Tuwon shinkafa", "Moi moi" / "Moin moin").
    if min(len(na), len(nb)) >= 5 and difflib.SequenceMatcher(None, na, nb).ratio() >= 0.82 and len(na.split()) == len(nb.split()):
        return True
    ta, tb = set(tokens(a)), set(tokens(b))
    if not ta or not tb:
        return False
    return ta == tb or (len(ta & tb) / len(ta | tb) >= 0.75 and min(len(ta), len(tb)) >= 2)


GENERIC_DISH = set('food dish soup stew rice fish chicken beef lamb goat pork meat grilled fried roasted baked boiled steamed '
                   'with and sauce salad bread curry cake tea juice drink coffee milk fruit vegetable vegetables spicy sweet hot cold '
                   'fresh homemade style traditional plate bowl'.split())


def main_dish(name):
    """"Chicken Tagine with Preserved Lemon & Olives" -> "Chicken Tagine"."""
    return re.split(r'\s+(?:with|and|&|served with|on|in)\s+', re.sub(r'\s*\(.*?\)', '', name), maxsplit=1, flags=re.I)[0].strip()


def general_of(article, dish):
    """Article title is the general dish our dish is a variant of: all its words are in our name and it has a
    distinctive (non-generic) word, e.g. "Carbonara" for "Spaghetti Carbonara", "Katsu curry" for "Chicken Katsu Curry"."""
    ta, td = set(tokens(article)), set(tokens(main_dish(dish)))
    return bool(ta) and ta <= td and any(t not in GENERIC_DISH and len(t) >= 4 for t in ta)


def get(params, tries=10, api=None):
    api = api or API
    params = {**params, 'format': 'json', 'formatversion': '2', 'maxlag': '5'}
    body = urllib.parse.urlencode(params).encode()
    for i in range(tries):
        try:
            req = urllib.request.Request(api, data=body, headers={'User-Agent': UA, 'Content-Type': 'application/x-www-form-urlencoded'})
            with urllib.request.urlopen(req, timeout=40) as r:
                data = json.load(r)
            if 'error' in data and data['error'].get('code') == 'maxlag':
                time.sleep(5 * (i + 1))
                continue
            return data
        except Exception as e:  # 429 / network: back off
            print('retry', i, type(e).__name__, str(e)[:80], flush=True)
            time.sleep(min(60, 6 * (i + 1)))
    raise RuntimeError('wikimedia request failed after retries')


def pages_for_titles(titles):
    """title -> page info (after redirects) with pageimage, thumbnail, description."""
    out = {}
    for i in range(0, len(titles), 40):
        chunk = titles[i:i + 40]
        data = get({'action': 'query', 'titles': '|'.join(chunk), 'redirects': '1', 'prop': 'pageimages|description|pageprops',
                    'piprop': 'thumbnail|name', 'pithumbsize': '640', 'pilicense': 'free', 'ppprop': 'disambiguation'})
        q = data.get('query', {})
        mapping = {t: t for t in chunk}
        for n in q.get('normalized', []):
            for k, v in list(mapping.items()):
                if v == n['from']:
                    mapping[k] = n['to']
        for r in q.get('redirects', []):
            for k, v in list(mapping.items()):
                if v == r['from']:
                    mapping[k] = r['to']
        by_title = {p['title']: p for p in q.get('pages', []) if 'missing' not in p}
        for k, v in mapping.items():
            if v in by_title:
                out[k] = by_title[v]
        time.sleep(0.6)
        if (i // 40) % 25 == 0:
            print(f'titles {i}/{len(titles)}', flush=True)
    return out


def search(q, limit=4):
    data = get({'action': 'query', 'generator': 'search', 'gsrsearch': q, 'gsrlimit': str(limit), 'prop': 'pageimages|description|pageprops',
                'piprop': 'thumbnail|name', 'pithumbsize': '640', 'pilicense': 'free', 'ppprop': 'disambiguation'})
    time.sleep(0.6)
    return sorted(data.get('query', {}).get('pages', []), key=lambda p: p.get('index', 99))


def usable(page, names):
    if not page or 'thumbnail' not in page or 'pageimage' not in page:
        return False
    if 'disambiguation' in (page.get('pageprops') or {}):
        return False
    if BAD_FILE.search(page['pageimage']) or not re.search(r'\.(jpe?g|png|webp)$', page['pageimage'], re.I):
        return False
    title = re.sub(r'\s*\(.*?\)\s*$', '', page['title'])
    exact = any(same_name(title, re.sub(r'\s*\(.*?\)\s*$', '', n)) for n in names)
    if not exact:
        if not any(general_of(title, n) for n in names):
            return False
        # Looser "general dish" match: the article must be about a dish, never an ingredient.
        if INGREDIENT.search(page.get('description', '') or ''):
            return False
    return bool(FOOD.search(page.get('description', '') or '')) or bool(FOOD.search(page['title']))


def licences(files):
    out = {}
    for i in range(0, len(files), 40):
        chunk = files[i:i + 40]
        data = get({'action': 'query', 'titles': '|'.join('File:' + f for f in chunk), 'prop': 'imageinfo',
                    'iiprop': 'extmetadata|url', 'iiextmetadatafilter': 'LicenseShortName|Artist|NonFree|UsageTerms'})
        for p in data.get('query', {}).get('pages', []):
            ii = (p.get('imageinfo') or [{}])[0]
            md = ii.get('extmetadata', {})
            name = p['title'].split(':', 1)[1]
            out[name.replace(' ', '_')] = out[name] = {
                'license': (md.get('LicenseShortName') or {}).get('value', ''),
                'artist': re.sub(r'<[^>]+>', '', (md.get('Artist') or {}).get('value', '')).strip(),
                'nonfree': (md.get('NonFree') or {}).get('value', '') not in ('', 'false', False),
                'page': ii.get('descriptionurl', ''),
            }
        time.sleep(0.6)
    return out


def dishes():
    countries = {c['id']: c for c in json.load(open(D('assets/data/countries.json'), encoding='utf-8'))}
    out = []
    for e in json.load(open(D('assets/data/dishes.json'), encoding='utf-8')):
        out.append((e['id'], e['countryId'], e['name'], e.get('aliases') or []))
    for c in countries.values():
        if not c.get('signature'):
            continue
        for kind in ('recipes', 'drinks'):
            p = D('assets/data', kind, f"{c['id']}.json")
            if os.path.exists(p):
                for r in json.load(open(p, encoding='utf-8')):
                    out.append((r['id'], c['id'], r['title'], r.get('aliases') or []))
    return out, countries


def main():
    cache = json.load(open(CACHE)) if os.path.exists(CACHE) else {}
    items, countries = dishes()
    todo = [d for d in items if d[0] not in cache]
    print(f'{len(items)} dishes, {len(todo)} to match', flush=True)

    # 1. Exact titles (name, aliases, name without brackets) in batches.
    cand = {}
    for did, cid, name, aliases in todo:
        base = re.sub(r'\s*\(.*?\)', '', name).strip()
        names = list(dict.fromkeys([name, base, *aliases]))
        cand[did] = names + [f'{base} (food)', f'{base} (dish)']
    all_titles = sorted({t for ns in cand.values() for t in ns if t})
    pages = pages_for_titles(all_titles)
    matched = 0
    for did, cid, name, aliases in todo:
        for t in cand[did]:
            p = pages.get(t)
            if usable(p, cand[did]):
                cache[did] = {'title': p['title'], 'file': p['pageimage'], 'url': p['thumbnail']['source']}
                matched += 1
                break
    print(f'exact-title matches: {matched}', flush=True)
    json.dump(cache, open(CACHE, 'w'), ensure_ascii=False)

    # 2. Search (name + country adjective) for the rest; accept only same-name food articles.
    rest = [d for d in todo if d[0] not in cache]
    for n, (did, cid, name, aliases) in enumerate(rest):
        adj = countries.get(cid, {}).get('adjective', '')
        found = None
        for q in (f'{name} {adj} food', name):
            for p in search(q):
                if usable(p, cand[did]):
                    found = p
                    break
            if found:
                break
        cache[did] = {'title': found['title'], 'file': found['pageimage'], 'url': found['thumbnail']['source']} if found else None
        if n % 50 == 0:
            json.dump(cache, open(CACHE, 'w'), ensure_ascii=False)
            print(f'search {n}/{len(rest)}', flush=True)
    json.dump(cache, open(CACHE, 'w'), ensure_ascii=False)

    # 3. Licences for every matched file; drop anything not free.
    files = sorted({v['file'] for v in cache.values() if v and 'license' not in v})
    lic = licences(files)
    for k, v in cache.items():
        if v and 'license' not in v:
            l = lic.get(v['file']) or lic.get(v['file'].replace('_', ' '))
            if not l or l['nonfree'] or not l['license']:
                cache[k] = None
                continue
            v.update(license=l['license'], artist=l['artist'][:120], filePage=l['page'])
    json.dump(cache, open(CACHE, 'w'), ensure_ascii=False)

    photos = {k: {'url': v['url'], 'page': 'https://en.wikipedia.org/wiki/' + urllib.parse.quote(v['title'].replace(' ', '_')),
                  'file': v.get('filePage', ''), 'artist': v.get('artist', ''), 'license': v.get('license', '')}
              for k, v in cache.items() if v and k in {d[0] for d in items}}
    json.dump(photos, open(D('assets/data/photos.json'), 'w'), ensure_ascii=False, separators=(',', ':'))
    print(f'photos: {len(photos)} of {len(items)} dishes', flush=True)


if __name__ == '__main__':
    main()
