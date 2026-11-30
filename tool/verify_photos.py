#!/usr/bin/env python3
"""Stricter second check of every photo match in tool/photo_cache.json (drops wrong photos):

A. The photo's FILE NAME must mention the dish: share a distinctive word with the dish name, an
   alias or the matched article title (non-Latin file names are allowed for article matches).
B. No other country's version: if the file name or the article description names another country
   (or its adjective, e.g. "Uzbek salad" for a Kyrgyz dish) and not ours, the photo is dropped.
C. Commons file-name matches must be filed in a food category on Commons.
Rejected entries become null (no photo). Prints what was dropped.
"""
import json, os, re, sys, time

sys.path.insert(0, os.path.dirname(__file__))
import match_photos as m

GENERIC = set('food foods dish dishes soup soups stew stews rice salad cake cakes bread sauce chicken beef fish fried grilled with recipe '
              'traditional homemade plate bowl served style the and of de la le del con a an in on at from for jpg jpeg png webp img dsc '
              'photo image cooking cooked kitchen restaurant market street day sweet hot cold fresh drink juice tea coffee'.split())
NON_FOOD = re.compile(r'\b(moisi|mold|mould|mouldy|moldy|rotten|mosque|minaret|church|cathedral|temple|award|awards|stadium|portrait|museum|'
                      r'station|school|hotel|building|tower|statue|monument|bridge|castle|palace|actor|actress|singer|band|concert|'
                      r'festival poster|car|bus|train|ship|aircraft|map|flag)\b')
AMBIGUOUS_NAMES = {'turkey', 'chad', 'georgia', 'jordan', 'china', 'guinea', 'niger', 'togo', 'cuba', 'mali', 'oman', 'peru', 'chile'}


def words(s):
    s = re.sub(r'(\d+)', r' \1 ', re.sub(r'([a-z])([A-Z])', r'\1 \2', s))
    return {w for w in m.norm(s).split() if len(w) >= 3 and w not in GENERIC and not w.isdigit()}


def mentions(fname, names):
    """Does the file name mention one of the names? Tolerates glued words ("Spaghettiallanerano"),
    plurals and spelling variants ("Bammies"/"Bammy", "Ayiyal"/"Avial", "Gyuu-don"/"Gyudon")."""
    import difflib
    flat = re.sub(r'[^a-z]', '', m.norm(fname))
    fw = words(fname)
    for n in names:
        nflat = re.sub(r'[^a-z]', '', m.norm(n))
        if len(nflat) >= 4 and nflat in flat:
            return True
        for w in words(n):
            if len(w) >= 4 and (w in flat or w[:-1] in flat and len(w) >= 6):
                return True
            if any(difflib.SequenceMatcher(None, w, x).ratio() >= 0.75 for x in fw if len(x) >= 4):
                return True
    return False


def main():
    cache = json.load(open(m.CACHE))
    items, countries = m.dishes()
    info = {d[0]: d for d in items}

    # Country words: adjectives always; names unless ambiguous ("turkey", "chad"…).
    cwords = {}
    for c in countries.values():
        ws = {m.norm(c.get('adjective', ''))} | ({m.norm(c['name'])} if m.norm(c['name']) not in AMBIGUOUS_NAMES else set())
        cwords[c['id']] = {w for w in ws if w}

    region = {c['id']: c.get('region', '') for c in countries.values()}

    def other_country(text, cid):
        t = ' ' + m.norm(text) + ' '
        mine = any(f' {w} ' in t for w in cwords.get(cid, ()))
        if mine:
            return None
        for oid, ws in cwords.items():
            if oid != cid and any(f' {w} ' in t for w in ws):
                return oid
        return None

    # Article descriptions for article matches; categories for Commons matches.
    titles = sorted({v['title'] for v in cache.values() if v and not v.get('commons')})
    pages = m.pages_for_titles(titles)
    files = sorted({v['file'] for v in cache.values() if v and v.get('commons')})
    cats = {}
    for i in range(0, len(files), 40):
        chunk = files[i:i + 40]
        data = m.get({'action': 'query', 'titles': '|'.join('File:' + f for f in chunk), 'prop': 'categories', 'cllimit': 'max',
                      'clshow': '!hidden'}, api='https://commons.wikimedia.org/w/api.php')
        for p in data.get('query', {}).get('pages', []):
            cats[p['title'].split(':', 1)[1]] = ' '.join(c['title'] for c in p.get('categories', []))
        time.sleep(0.5)

    dropped = {'A': 0, 'B': 0, 'C': 0, 'D': 0, 'E': 0}
    examples = []
    for k, v in list(cache.items()):
        if not v or k not in info:
            continue
        _, cid, name, aliases = info[k]
        fname = v['file'].rsplit('.', 1)[0]
        fw = words(fname)
        allowed = set().union(*(words(n) for n in [name, *aliases, v.get('title', '')]))
        reason = None
        latin = bool(re.search(r'[A-Za-z]{3}', fname))
        # Exact article match: the article's lead photo was chosen by Wikipedia editors for this very dish.
        exact = v.get('redirect') or not v.get('commons') and any(m.same_name(re.sub(r'\s*\(.*?\)\s*$', '', v.get('title', '')), n) for n in [name, *aliases])
        low = m.norm(fname)
        dish_words = m.norm(' '.join([name, *aliases]))
        if NON_FOOD.search(low) or ('cheese' in low and 'cheese' not in dish_words and 'fromage' not in dish_words and 'queso' not in dish_words):
            reason = 'D'
        elif latin and not exact and not mentions(v['file'].rsplit('.', 1)[0], [name, *aliases, v.get('title', '')]):
            reason = 'A'
        desc = '' if v.get('commons') else (pages.get(v['title'], {}) or {}).get('description', '') or ''
        if not reason:
            if exact:
                # The article IS this dish; only reject a same-named dish from another part of the world
                # (Peru's butifarra vs the Catalan sausage), not a shared regional dish (Pupusas, Thieboudienne).
                o = other_country(desc, cid)
                if o and region.get(o) != region.get(cid):
                    reason = 'B'
            elif other_country(fname, cid) or other_country(desc, cid):
                reason = 'B'
        if not reason and not exact and not v.get('commons') and not any(m.general_of(v.get('title', ''), n) or m.same_name(v.get('title', ''), n) for n in [name, *aliases]):
            reason = 'E'
        if not reason and v.get('commons'):
            c = cats.get(v['file']) or cats.get(v['file'].replace('_', ' ')) or ''
            cat_names = [x.strip() for x in re.split(r'Category:', c) if x.strip()]
            if not m.FOOD.search(c) and 'cuisine' not in c.lower() and not any(m.same_name(x, n) for x in cat_names for n in [name, *aliases]):
                reason = 'C'
        if reason:
            dropped[reason] += 1
            if len(examples) < 400:
                examples.append(f'{reason} {cid:12} {name[:28]:28} x {v["file"][:60]}')
            cache[k] = None
    json.dump(cache, open(m.CACHE, 'w'), ensure_ascii=False)
    print('\n'.join(examples))
    print(f'dropped {dropped}; photos left: {sum(1 for v in cache.values() if v)}')


if __name__ == '__main__':
    main()
