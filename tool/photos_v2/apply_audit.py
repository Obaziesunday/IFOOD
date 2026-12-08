#!/usr/bin/env python3
"""Turn the image audit + reviews into assets/data/photos.json.

Inputs (all in tool/photos_v2/):
  audit/audit.json        automatic checks per photo (audit_images.py)
  audit/review.json       by-eye verdicts for photos that passed the automatic checks: {dishId: true|false}
  priority/manifest.json  candidate tiles per priority dish (gather_priority.py)
  priority/picks.json     by-eye picks: {dishId: tile number | null}   (null = no professional photo exists)

Rules applied:
  - a photo that fails any automatic rule, or the by-eye review, is removed (the app shows the dish card:
    country-colour gradient, emoji and name) — a clean placeholder is better than a bad photo;
  - every photo that stays is served at >= 1000 px wide (1280 px Commons thumbnail when the original is
    wider, otherwise the original; Flickr "_b" = 1024 px).
Writes audit/summary.json with the counts for the report.
"""
import json, os, sys, urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
P = os.path.join(ROOT, 'assets/data/photos.json')


def load(rel, default):
    f = os.path.join(HERE, rel)
    return json.load(open(f)) if os.path.exists(f) else default


def commons_url(original, width):
    original = original.split('?')[0]
    if width > 1280:
        last = original.rsplit('/', 1)[1]
        return original.replace('/commons/', '/commons/thumb/', 1) + '/1280px-' + last
    return original


def main():
    # always start from the pre-audit list so re-running after more of the audit is done is safe
    photos = load('audit/photos_before.json', None) or json.load(open(P))
    audit, review = load('audit/audit.json', {}), load('audit/review.json', {})
    import glob
    manifest = {}
    for f in sorted(glob.glob(os.path.join(HERE, 'priority', 'manifest*.json'))):
        manifest.update(json.load(open(f)))
    picks = load('priority/picks.json', {})
    total = len(photos)
    removed, upgraded, replaced, added = [], 0, [], []

    for k in list(photos):
        if k in picks:
            continue  # decided below
        a = audit.get(k)
        if a is None:
            continue  # not audited yet: unchanged
        if a.get('fails') or review.get(k) is False:
            removed.append((k, (a.get('fails') or ['by-eye review'])[0]))
            del photos[k]
            continue
        if a.get('w_approx') and '/500px-' in photos[k]['url']:
            photos[k]['url'] = photos[k]['url'].replace('/500px-', '/960px-')  # original is >= 960 px (exact width unknown)
            upgraded += 1
        elif a.get('w', 0) >= 1000 and a.get('thumb1280'):
            t = a['thumb1280'].split('?')[0]
            orig = ('https://upload.wikimedia.org/wikipedia/commons/' + t.split('/commons/thumb/', 1)[1].rsplit('/', 1)[0]) if '/commons/thumb/' in t \
                else 'https://upload.wikimedia.org/wikipedia/commons/' + t.split('/commons/', 1)[1]
            photos[k]['url'] = commons_url(orig, a['w'])
            upgraded += 1

    for did, n in picks.items():
        tiles = manifest.get(did, {}).get('tiles', [])
        t = next((x for x in tiles if x['n'] == n), None) if n else None
        had = did in photos
        if t is not None and t['source'] == 'current':
            a = audit.get(did, {})
            if any(f.startswith('1 ') for f in a.get('fails', [])):
                removed.append((did, '1 resolution'))
                del photos[did]
            elif had and '/500px-' in photos[did]['url']:
                photos[did]['url'] = photos[did]['url'].replace('/500px-', '/1280px-' if a.get('w', 0) >= 1280 and not a.get('w_approx') else '/960px-')
                upgraded += 1
            continue
        if t is None:
            if had:
                removed.append((did, 'priority review: no professional photo'))
                del photos[did]
            continue
        if t['source'] == 'commons':
            photos[did] = {'url': commons_url(t['original'], t['w']), 'page': '', 'file': t['filePage'], 'artist': t['artist'], 'license': t['license']}
        else:
            photos[did] = {'url': t['url'], 'page': t['landing'], 'file': t['landing'], 'artist': t['creator'], 'license': t['license'], 'site': t['provider'].title()}
        (replaced if had else added).append(did)

    json.dump(photos, open(P, 'w'), ensure_ascii=False, separators=(',', ':'))
    summary = {'audited': len(audit), 'total_before': total, 'removed': len(removed), 'replaced': len(replaced),
               'added': len(added), 'upgraded_to_1280': upgraded, 'total_after': len(photos),
               'removed_by_reason': {}}
    for _, why in removed:
        r = why.split(':')[0]
        summary['removed_by_reason'][r] = summary['removed_by_reason'].get(r, 0) + 1
    json.dump(summary, open(os.path.join(HERE, 'audit', 'summary.json'), 'w'), indent=1)
    print(json.dumps(summary, indent=1))


if __name__ == '__main__':
    main()
