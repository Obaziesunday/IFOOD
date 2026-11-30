#!/usr/bin/env python3
"""Photos v2, step 2 — search Pexels (free licence, no attribution required but we credit anyway)
for every dish. Needs env PEXELS_API_KEY and network access to api.pexels.com / images.pexels.com.

Queries per dish: "<dish name>", then "<dish name> <cuisine adjective> food". Keeps up to 8 photos
per dish with their alt text (Pexels' own description, used to check the photo IS that dish),
photographer, and size-consistent URLs (landscape 4:3 crop, 1200px).
Writes tool/photos_v2/candidates_pexels.json {dishId: [ {id, alt, photographer, url, thumb, avg_color, page} ]}.
Pexels limit: 200 requests/hour, 20,000/month -> run in the background; it resumes where it stopped.
"""
import json, os, sys, time, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..'))
import match_photos as m

OUT = os.path.join(HERE, 'candidates_pexels.json')
KEY = os.environ.get('PEXELS_API_KEY', '')


def search(q):
    url = 'https://api.pexels.com/v1/search?' + urllib.parse.urlencode({'query': q, 'per_page': 15, 'orientation': 'landscape'})
    for i in range(6):
        try:
            req = urllib.request.Request(url, headers={'Authorization': KEY, 'User-Agent': 'IFOOD-photo-tool/1.0'})
            with urllib.request.urlopen(req, timeout=30) as r:
                left = int(r.headers.get('X-Ratelimit-Remaining', '1') or 1)
                data = json.load(r)
            if left <= 1:
                reset = int(r.headers.get('X-Ratelimit-Reset', '0') or 0)
                time.sleep(max(60, reset - time.time()))
            return data.get('photos', [])
        except urllib.error.HTTPError as e:
            if e.code == 429:
                time.sleep(120)
                continue
            time.sleep(5 * (i + 1))
        except Exception:
            time.sleep(5 * (i + 1))
    return []


def main():
    if not KEY:
        sys.exit('PEXELS_API_KEY is not set (add it in the environment settings, then start a new session)')
    items, countries = m.dishes()
    done = json.load(open(OUT)) if os.path.exists(OUT) else {}
    # Most visible dishes first: Signature dishes, then each country's first dishes.
    sig = {c.get('signatureDishId') for c in countries.values()}
    items.sort(key=lambda d: (d[0] not in sig, not d[0].split('-')[0] in {c['id'] for c in countries.values() if c.get('signature')}))
    todo = [d for d in items if d[0] not in done]
    print(f'{len(todo)} dishes to search on Pexels', flush=True)
    for n, (did, cid, name, aliases) in enumerate(todo):
        adj = countries.get(cid, {}).get('adjective', '')
        found = {}
        for q in (name, f'{name} {adj} food'):
            for p in search(q):
                found.setdefault(p['id'], {
                    'id': p['id'], 'alt': p.get('alt') or '', 'photographer': p.get('photographer', ''),
                    'page': p.get('url', ''), 'avg_color': p.get('avg_color', ''),
                    'url': p['src']['original'] + '?auto=compress&cs=tinysrgb&fit=crop&w=1200&h=900',
                    'thumb': p['src']['medium'],
                })
            if len(found) >= 8:
                break
        done[did] = list(found.values())[:8]
        if n % 25 == 0:
            json.dump(done, open(OUT, 'w'), ensure_ascii=False)
            print(f'pexels {n}/{len(todo)}', flush=True)
    json.dump(done, open(OUT, 'w'), ensure_ascii=False)
    print('pexels done', flush=True)


if __name__ == '__main__':
    main()
