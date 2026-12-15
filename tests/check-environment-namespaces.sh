#!/usr/bin/env bash
# Staging and production each run in one shared namespace (fawkes#3053): overlays/beta in `staging`,
# overlays/prod in `prod`. Every namespaced object lands there, and the Rollout's analysis queries it.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail=0
for pair in beta:staging prod:prod; do
  overlay="${pair%%:*}"
  want="${pair##*:}"
  out=$(kubectl kustomize "overlays/$overlay")
  if python3 -c "
import sys, yaml
want = sys.argv[1]
docs = [d for d in yaml.safe_load_all(sys.stdin) if d]
wrong = [f\"{d['kind']}/{d['metadata']['name']} in {d['metadata'].get('namespace')}\"
         for d in docs if d['metadata'].get('namespace') != want]
for r in docs:
    if r['kind'] == 'Rollout':
        args = {a['name']: a['value'] for a in r['spec']['strategy']['canary']['analysis']['args']}
        if args.get('namespace') != want:
            wrong.append(f\"Rollout analysis namespace arg {args.get('namespace')}\")
print('\n'.join(wrong))
sys.exit(1 if wrong else 0)" "$want" <<< "$out"; then
    echo "PASS [overlays/$overlay] every object and the analysis query use namespace $want"
  else
    echo "FAIL [overlays/$overlay] expected everything in namespace $want"
    fail=1
  fi
done
exit $fail
