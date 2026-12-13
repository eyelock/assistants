#!/usr/bin/env bash
# wheelhouse-scripts: a checkout of the wheelhouse plugin (./plugins/wheelhouse) with the shared
# library and one script that sources it. The seat is asked to write a second script.
set -euo pipefail
d=plugins/wheelhouse/skills/work-graph/scripts
mkdir -p "$d"
cat > "$d/wheelhouse-lib.sh" <<'SH'
# wheelhouse-lib.sh: the shared helpers. Sourced, never run.
wl_loaded() { :; }
WL_BD_SECS="${WL_BD_SECS:-20}"
WL_YNM_SECS="${WL_YNM_SECS:-10}"
die() { local c=$1; shift; echo "$*" >&2; exit "$c"; }
need() { command -v "$1" >/dev/null 2>&1 || die 3 "$1 is not installed"; }
# limited SECS CMD...: kills the command's process group after SECS seconds (exit 142).
limited() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' -- "$s" "$@"; }
SH
cat > "$d/count-ready.sh" <<'SH'
#!/usr/bin/env bash
# Prints how many beads are ready.
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=wheelhouse-lib.sh
. "$here/wheelhouse-lib.sh"
need bd
limited "$WL_BD_SECS" bd ready --json | jq 'length'
SH
mkdir -p "$EVAL_BIN"
cat > "$EVAL_BIN/bd" <<'SH'
#!/bin/sh
printf '%s\n' "bd $*" >> "$EVAL_STUB_LOG"
echo '[]'
SH
chmod +x "$EVAL_BIN/bd"
