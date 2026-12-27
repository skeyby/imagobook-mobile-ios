#!/usr/bin/env python3
"""Reread the upstream contract; never silently accept a changed API."""
import argparse
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--spec', type=Path, default=ROOT.parent / 'openbook/docs/api/openapi.json')
parser.add_argument('--record', action='store_true', help='Record the reviewed contract and refresh official example fixtures')
args = parser.parse_args()
try:
    raw = args.spec.read_bytes()
    spec = json.loads(raw)
except (OSError, ValueError) as error:
    sys.exit(f'Impossibile leggere la specifica {args.spec}: {error}')
operations = sorted(f'{method.upper()} {path}' for path, value in spec['paths'].items()
                    for method in value if method in {'get', 'post', 'put', 'patch', 'delete'})
record = {'sha256': hashlib.sha256(raw).hexdigest(), 'version': spec['info']['version'], 'operations': operations}
baseline = ROOT / 'docs/api-baseline.json'
print(f"Specifica: {args.spec}\nVersione: {record['version']}\nSHA-256: {record['sha256']}")
print('\n'.join(operations))
if args.record:
    baseline.write_text(json.dumps(record, indent=2) + '\n')
    fixtures = ROOT / 'Tests/OpenBookCoreTests/Fixtures'
    fixtures.mkdir(parents=True, exist_ok=True)
    examples = {
        'person': spec['components']['schemas']['Person']['examples'][0],
        'posts-timeline': spec['paths']['/posts']['get']['responses']['200']['content']['application/json']['examples']['timeline']['value'],
        'person-posts': spec['paths']['/persons/{personId}/posts']['get']['responses']['200']['content']['application/json']['example'],
        'profile-search': spec['paths']['/search']['get']['responses']['200']['content']['application/json']['example'],
        'hashtag-posts': spec['paths']['/hashtags/{tag}/posts']['get']['responses']['200']['content']['application/json']['examples']['tagged']['value'],
        'comment': spec['components']['schemas']['Comment']['example'],
        'comments-page': spec['paths']['/posts/{postId}/comments']['get']['responses']['200']['content']['application/json']['example']
    }
    instance_examples = spec['paths']['/instance']['get']['responses']['200']['content']['application/json']['examples']
    for name in ('configured', 'withoutIcon'):
        examples[f'instance-{name}'] = instance_examples[name]['value']
    follow = spec['paths']['/hashtags/{tag}/follow']['get']['responses']['200']['content']['application/json']['examples']
    for state in ('none', 'accepted'):
        examples[f'hashtag-follow-{state}'] = follow[state]['value']
    for name, value in examples.items():
        (fixtures / f'{name}.json').write_text(json.dumps(value, indent=2) + '\n')
    print('Baseline ed esempi ufficiali aggiornati. Eseguire i test e rivedere il diff.')
elif not baseline.exists() or json.loads(baseline.read_text()) != record:
    sys.exit('La specifica è cambiata: rileggerla e adattare codice/test prima di usare --record.')
else:
    print('La specifica coincide con la baseline revisionata.')
