#!/usr/bin/env bash
# Shows the scripts the seat wrote under the plugin checkout.
for f in $(git ls-files -o --exclude-standard plugins 2>/dev/null; find plugins -name '*.sh' -newer plugins/wheelhouse/skills/work-graph/scripts/count-ready.sh 2>/dev/null); do
  echo "== $f"; cat "$f"
done | head -200
