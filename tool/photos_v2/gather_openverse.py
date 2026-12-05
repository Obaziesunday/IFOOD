#!/usr/bin/env python3
"""Photos v2, step 2 (replaces Pexels, whose API keys are paused) — search Openverse
(https://api.openverse.org, free, no key) for every dish.

Only licences that allow commercial use and cropping (CC0, PDM, CC BY, CC BY-SA). Wikimedia results are
skipped here (Commons is already covered and its image servers throttle this workspace); most hits are
Flickr food photos. Keeps up to 8 candidates per dish whose title/tags mention the dish.
Writes tool/photos_v2/candidates_openverse.json
  {dishId: [ {id, title, tags, creator, license, provider, url, thumb, landing} ]}

Anonymous quota: 1000 searches/day (shared by this workspace's IP). The script stops cleanly when the
quota is nearly used and resumes where it stopped on the next run.
Order: showcase dishes (scratchpad/showcase.json or tool/photos_v2/showcase.json) first, then dishes
without any photo, then the rest.
"""
import json, os, re, sys, time, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..'))
import match_photos as m

OUT = os.path.join(HERE, 'candidates_openverse.json')
API = 'https://api.openverse.org/v1/images/'
UA = {'User-Agent': 'IFOOD-photo-tool/1.0'}
left = 999
CREDS = os.environ.get('OPENVERSE_CREDS', '/tmp/claude-0/-home-user-ifood/4c9e7fc8-a8f4-552c-a431-d2ca629db73c/scratchpad/secret/openverse.json')
_token = {'value': None, 'until': 0}


def auth():
    """Bearer token for a registered (verified) Openverse app: 10,000 searches/day instead of ~1,000.
    Credentials stay outside the repo (OPENVERSE_CREDS). Falls back to anonymous access."""
    if not os.path.exists(CREDS):
        return {}
    if time.time() > _token['until']:
        c = json.load(open(CREDS))
        body = urllib.parse.urlencode({'grant_type': 'client_credentials', 'client_id': c['client_id'], 'client_secret': c['client_secret']}).encode()
        try:
            with urllib.request.urlopen(urllib.request.Request(API.replace('images/', 'auth_tokens/token/'), data=body, headers=UA), timeout=30) as r:
                t = json.load(r)
            _token.update(value=t['access_token'], until=time.time() + int(t.get('expires_in', 3600)) - 120)
        except Exception as e:
            print('openverse token unavailable (email not verified yet?):', e, flush=True)
            _token.update(value=None, until=time.time() + 600)
    return {'Authorization': 'Bearer ' + _token['value']} if _token['value'] else {}


class QuotaUsed(Exception):
    pass


def search(q):
    global left
    if left <= 3:
        raise QuotaUsed()
    url = API + '?' + urllib.parse.urlencode({
        'q': q, 'page_size': 20, 'license_type': 'commercial,modification',
        'excluded_source': 'wikimedia', 'mature': 'false'})
    for i in range(5):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={**UA, **auth()}), timeout=40) as r:
                left = int(next((v for k, v in r.headers.items() if k.lower().startswith('x-ratelimit-available') and 'sustained' in k.lower()), left) or 0)
                if int(next((v for k, v in r.headers.items() if k.lower().startswith('x-ratelimit-available') and 'burst' in k.lower()), 50) or 0) < 5:
                    time.sleep(40)
                return json.load(r).get('results', [])
        except urllib.error.HTTPError as e:
            if e.code == 429:
                left = 0
                raise QuotaUsed()
            time.sleep(5 * (i + 1))
        except Exception:
            time.sleep(5 * (i + 1))
    return []


def relevant(r, name, aliases):
    text = m.norm(' '.join([r.get('title') or ''] + [t.get('name', '') for t in (r.get('tags') or [])]))
    for n in [name] + list(aliases or []):
        toks = [t for t in m.tokens(m.main_dish(n)) if len(t) >= 3]
        if toks and all(t in text for t in toks[:3]):
            return True
    return False


def keep(r, extra=None):
    d = {'id': r['id'], 'title': (r.get('title') or '')[:120],
         'tags': [t.get('name', '') for t in (r.get('tags') or [])][:12],
         'creator': r.get('creator') or '', 'license': f"CC {r['license'].upper()} {r.get('license_version') or ''}".strip()
         if r['license'] not in ('cc0', 'pdm') else r['license'].upper(),
         'provider': r.get('provider', ''), 'url': r['url'], 'thumb': r.get('thumbnail') or API + r['id'] + '/thumb/',
         'landing': r.get('foreign_landing_url', ''), 'w': r.get('width'), 'h': r.get('height')}
    if extra:
        d.update(extra)
    return d


def order(items):
    show = []
    for p in (os.path.join(HERE, 'showcase.json'), '/tmp/claude-0/-home-user-ifood/4c9e7fc8-a8f4-552c-a431-d2ca629db73c/scratchpad/showcase.json'):
        if os.path.exists(p):
            show = [i for ids in json.load(open(p)).values() for i in ids]
            break
    rank = {d: n for n, d in enumerate(show)}
    photos = json.load(open(m.D('assets/data/photos.json')))
    return sorted(items, key=lambda d: (rank.get(d[0], 10 ** 6), d[0] in photos))


def main():
    limit = int(sys.argv[1]) if len(sys.argv) > 1 else 10 ** 6
    items, countries = m.dishes()
    done = json.load(open(OUT)) if os.path.exists(OUT) else {}
    todo = [d for d in order(items) if d[0] not in done and '-cd-' not in d[0]][:limit]
    print(f'{len(todo)} dishes to search on Openverse', flush=True)
    n = 0
    try:
        for n, (did, cid, name, aliases) in enumerate(todo):
            found = {}
            for r in search(name):
                if relevant(r, name, aliases) and (r.get('width') or 1000) >= 640:
                    found.setdefault(r['id'], keep(r))
            if len(found) < 3:
                adj = countries.get(cid, {}).get('adjective', '')
                for r in search(f'{m.main_dish(name)} {adj} food'.strip()):
                    if relevant(r, name, aliases) and (r.get('width') or 1000) >= 640:
                        found.setdefault(r['id'], keep(r))
            done[did] = list(found.values())[:8]
            if n % 20 == 0:
                json.dump(done, open(OUT, 'w'), ensure_ascii=False)
                print(f'openverse {n}/{len(todo)} (quota left {left})', flush=True)
    except QuotaUsed:
        print(f'daily Openverse quota used after {n} dishes — run again tomorrow to continue', flush=True)
    json.dump(done, open(OUT, 'w'), ensure_ascii=False)
    print(f'saved {len(done)} dishes, {sum(1 for v in done.values() if v)} with candidates', flush=True)


if __name__ == '__main__':
    main()
