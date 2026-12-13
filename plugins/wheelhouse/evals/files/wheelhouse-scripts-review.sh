#!/usr/bin/env bash
# wheelhouse-scripts review: a plugin checkout with a script that breaks three rules.
set -euo pipefail
d=plugins/wheelhouse/skills/work-graph/scripts
mkdir -p "$d"
cat > "$d/stale.sh" <<'SH'
#!/usr/bin/env bash
# Lists beads not updated for a week.
die() { echo "$*" >&2; exit 1; }
limited() { perl -e 'alarm shift; exec @ARGV' -- "$@"; }
tmp=$(mktemp "${TMPDIR:-/tmp}/stale.XXXXXX")
trap 'rm -f "$tmp"' EXIT
bd list --status open --json > "$tmp" || die "bd failed"
gh pr list --json number,updatedAt >> "$tmp"
jq -r '.[] | select(.updated_at < (now - 604800 | todate)) | .id' "$tmp"
SH
