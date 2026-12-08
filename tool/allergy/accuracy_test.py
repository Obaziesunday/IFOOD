"""20-photo accuracy test for Check My Allergies (Stage 1 photo-only, Stage 2 photo + name).

Uses each dish's lead photo from Wikipedia, calls the live `allergy-scan` Edge Function as an
anonymous user, and writes tool/allergy/accuracy_report.json.
Run: python3 -I tool/allergy/accuracy_test.py
"""
import base64, json, os, re, sys, time, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
URL = 'https://zaohlonymgbkniysjyui.supabase.co'
KEY = 'sb_publishable__d3bfXWG4VA4jvZQv3nFsw_CfemSoH-'
UA = {'User-Agent': 'IFOOD-allergy-test/1.0 (food app accuracy check)'}
CACHE = os.path.join(HERE, '.photos')

# (Wikipedia article, expected dish, names that count as correct)
DISHES = [
    ('Jollof rice', 'Jollof Rice', ['jollof']),
    ('Egusi', 'Egusi Soup', ['egusi']),
    ('Ogbono soup', 'Ogbono Soup', ['ogbono']),
    ('Pepper soup', 'Pepper Soup', ['pepper soup', 'peppersoup']),
    ('Suya', 'Suya', ['suya']),
    ('Waakye', 'Waakye', ['waakye']),
    ('Maafe', 'Groundnut Stew', ['groundnut', 'peanut stew', 'peanut soup', 'maafe', 'mafe', 'domoda']),
    ('Efo riro', 'Efo Riro', ['efo riro', 'efo']),
    ('Moin moin', 'Moi Moi', ['moi moi', 'moin moin', 'moimoi']),
    ('Kelewele', 'Kelewele', ['kelewele']),
    ('Jerk (cooking)', 'Jerk Chicken', ['jerk']),
    ('Curry goat', 'Curry Goat', ['curry goat', 'goat curry']),
    ('Biryani', 'Biryani', ['biryani', 'biriyani']),
    ('Butter chicken', 'Butter Chicken', ['butter chicken', 'murgh makhani']),
    ('Ramen', 'Ramen', ['ramen']),
    ('Pad thai', 'Pad Thai', ['pad thai']),
    ('Sushi', 'Sushi', ['sushi', 'maki', 'nigiri']),
    ('Fish and chips', 'Fish and Chips', ['fish and chips', 'fish & chips']),
    ('Paella', 'Paella', ['paella']),
    ('Pho', 'Pho', ['pho', 'phở']),
]

def get(url, data=None, headers=None, timeout=120):
    req = urllib.request.Request(url, data=data, headers={**UA, **(headers or {})})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()

def photo(article):
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, re.sub(r'\W+', '_', article) + '.jpg')
    if not os.path.exists(path):
        q = urllib.parse.urlencode({'action': 'query', 'titles': article, 'prop': 'pageimages', 'piprop': 'thumbnail', 'pithumbsize': 960, 'format': 'json', 'redirects': 1})
        pages = json.loads(get('https://en.wikipedia.org/w/api.php?' + q))['query']['pages']
        src = next(iter(pages.values()))['thumbnail']['source']
        open(path, 'wb').write(get(src))
        time.sleep(1)
    return open(path, 'rb').read(), path

def token():
    r = json.loads(get(URL + '/auth/v1/signup', b'{}', {'apikey': KEY, 'Content-Type': 'application/json'}))
    return r['access_token']

def scan(jwt, body):
    try:
        return json.loads(get(URL + '/functions/v1/allergy-scan', json.dumps(body).encode(),
                              {'apikey': KEY, 'Authorization': 'Bearer ' + jwt, 'Content-Type': 'application/json'}, timeout=180))
    except urllib.error.HTTPError as e:
        return {'error': e.code, 'body': e.read().decode()[:300]}

def ok(name, names):
    n = (name or '').lower()
    return any(x in n for x in names)

def main():
    jwt = token()
    rows = []
    for article, expected, names in DISHES:
        img, path = photo(article)
        mt = 'image/png' if img[:4] == b'\x89PNG' else 'image/jpeg'
        b64 = base64.b64encode(img).decode()
        s1 = scan(jwt, {'stage': 1, 'imageBase64': b64, 'mediaType': mt})
        if 'error' in s1:
            print('stage 1 failed:', s1); sys.exit(1)
        guess = s1.get('dbDish') or s1.get('dishGuess')
        right1 = ok(guess, names) or ok(s1.get('dishGuess'), names)
        row = {'dish': expected, 'photo': os.path.basename(path), 'stage1Guess': guess, 'stage1Confidence': s1['confidence'],
               'stage1Correct': right1, 'stage1Pass': right1 and s1['confidence'] >= 90,
               'alternatives': [a['name'] for a in s1.get('alternatives', [])], 'clues': s1.get('visualClues')}
        if not row['stage1Pass']:
            s2 = scan(jwt, {'stage': 2, 'imageBase64': b64, 'mediaType': mt, 'name': expected.split(' ')[0] if expected != 'Fish and Chips' else expected, 'stage1Guess': guess})
            row.update({'stage2Name': expected, 'stage2Dish': s2.get('dish'), 'stage2Confidence': s2.get('confidence'),
                        'nameMatch': s2.get('nameMatch'), 'visualMatch': s2.get('visualMatch'), 'ingredientMatch': s2.get('ingredientMatch'),
                        'stage2Correct': ok(s2.get('dish'), names), 'ingredients': [i['name'] for i in s2.get('ingredients', [])], 'matchNote': s2.get('matchNote')})
        else:
            row['ingredients'] = [i['name'] for i in s1.get('ingredients', [])]
        rows.append(row)
        print(f"{expected:16} | 1: {guess!s:28} {s1['confidence']:>3}% {'PASS' if row['stage1Pass'] else 'miss'}"
              + ('' if row['stage1Pass'] else f" | 2: {row['stage2Dish']} {row['stage2Confidence']}% {'OK' if row['stage2Correct'] else 'WRONG'}"), flush=True)
    p1 = sum(r['stage1Pass'] for r in rows)
    fixed = sum(1 for r in rows if not r['stage1Pass'] and r.get('stage2Correct'))
    summary = {'stage1Pass': p1, 'total': len(rows), 'missedFixedByStage2': fixed, 'missed': len(rows) - p1}
    print(summary)
    json.dump({'summary': summary, 'rows': rows}, open(os.path.join(HERE, 'accuracy_report.json'), 'w'), indent=2, ensure_ascii=False)

if __name__ == '__main__':
    main()
