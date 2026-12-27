#!/usr/bin/env bash
# Check all tracked text, including new workflows, manifests and docs. Report
# filenames only. The character classes keep the rules from matching themselves.
set -euo pipefail
if git grep -IlEi \
  -e 'crvouga-organization[/](personal|app-starter)' \
  -e 'secret/(data/)?(platform|apps)' \
  -e 'platform[/]deployer|crvouga-application[-]state' \
  -e 'auth[.]chrisvouga[.]dev|app-(ci|release|deploy)\b' \
  -- .; then
  echo 'Remove shared workflow, schema, state, identity or secret references from the files above.' >&2
  exit 1
else
  status=$?
  if [[ $status != 1 ]]; then exit "$status"; fi
fi
