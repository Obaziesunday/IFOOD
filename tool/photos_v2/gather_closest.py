#!/usr/bin/env python3
"""Photos v2, step 4b — for dishes the review marked {"pick": null, "closest": "<term>"}, search Pexels
for the closest correct version of the dish (e.g. "pepper soup" for a regional pepper soup), replace
that dish's Pexels candidates, and drop it from the manifest so prepare_review.py makes a new sheet
for a second review round (reviewers then judge it as "the closest correct version")."""
import glob, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gather_pexels as gp

def main():
    pex = json.load(open(os.path.join(HERE, 'candidates_pexels.json')))
    man_path = os.path.join(HERE, 'review', 'manifest.json')
    manifest = json.load(open(man_path))
    dec = {}
    for f in glob.glob(os.path.join(HERE, 'review', 'decisions', '*.json')):
        dec.update(json.load(open(f)))
    closest = {k: v['closest'] for k, v in dec.items() if not v.get('pick') and v.get('closest')}
    for did, term in closest.items():
        found = {}
        for p in gp.search(term) + gp.search(term + ' food'):
            found.setdefault(p['id'], {'id': p['id'], 'alt': p.get('alt') or '', 'photographer': p.get('photographer', ''),
                                       'page': p.get('url', ''), 'avg_color': p.get('avg_color', ''),
                                       'url': p['src']['original'] + '?auto=compress&cs=tinysrgb&fit=crop&w=1200&h=900',
                                       'thumb': p['src']['medium'], 'closest': term})
        pex[did] = list(found.values())[:8]
        manifest.pop(did, None)
    json.dump(pex, open(os.path.join(HERE, 'candidates_pexels.json'), 'w'), ensure_ascii=False)
    json.dump(manifest, open(man_path, 'w'), ensure_ascii=False)
    print(f'{len(closest)} dishes re-searched with their closest correct version')

if __name__ == '__main__':
    main()
