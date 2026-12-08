#!/usr/bin/env python3
"""Collect the by-eye verdicts (audit/verdicts/NNN.json = {"fail": [tile numbers]}) into audit/review.json."""
import glob, json, os

HERE = os.path.dirname(os.path.abspath(__file__))
review = {}
for f in sorted(glob.glob(os.path.join(HERE, 'audit', 'verdicts', '*.json'))):
    no = os.path.basename(f)[:-5]
    index = json.load(open(os.path.join(HERE, 'audit', 'sheets', no + '.json')))
    fail = set(json.load(open(f)).get('fail', []))
    for t in index:
        review[t['id']] = t['n'] not in fail
json.dump(review, open(os.path.join(HERE, 'audit', 'review.json'), 'w'), indent=0)
print(len(review), 'reviewed,', sum(1 for v in review.values() if not v), 'failed by eye')
