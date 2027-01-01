#!/usr/bin/env bash
# The doctor's memory checks that depend on the backend, so check.sh stays small. The backend is
# wheelhouse.json's "memory" key (ynm when there is none), read through memory.sh: the work-graph skill's,
# beside the doctor in the plugin (a Wheelhouse keeps no copy of it). Read-only.
#
#   memory-checks.sh backend [--dir D]            print ynm or beads; exit 1 with the reason if it can't be told
#   memory-checks.sh beads   [--dir D]            print JSON check entries for Beads memory (readable, shared)
#   memory-checks.sh born    [--dir D] --seat C   print yes or no: C has a pinned identity; exit 1 if memory can't say
#   memory-checks.sh human   [--dir D] --name C   print yes or no: memory holds notes for human C
set -uo pipefail
cmd="${1:-}"; [ $# -eq 0 ] || shift
dir="." seat="" name=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) dir="${2-}"; shift 2 || exit 1 ;;
    --seat) seat="${2-}"; shift 2 || exit 1 ;;
    --name) name="${2-}"; shift 2 || exit 1 ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
done
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
for lib in "$here/wheelhouse-lib.sh" "$here/../../work-graph/scripts/wheelhouse-lib.sh"; do
  # shellcheck source=../../work-graph/scripts/wheelhouse-lib.sh
  [ -f "$lib" ] && { . "$lib"; break; }
done
type wl_loaded >/dev/null 2>&1 || { echo "wheelhouse-lib.sh not found beside $0 or in the work-graph skill's scripts folder" >&2; exit 3; }
memsh=""
[ -f "$here/../../work-graph/scripts/memory.sh" ] && memsh="$here/../../work-graph/scripts/memory.sh"
backend=ynm
if [ -n "$memsh" ]; then
  backend=$(bash "$memsh" backend --dir "$dir" 2>&1) || { printf '%s\n' "$backend" | head -c 200; exit 1; }
elif [ -f "$dir/wheelhouse.json" ] && [ "$(jq -r '.memory // "ynm"' "$dir/wheelhouse.json" 2>/dev/null)" != ynm ]; then
  echo "wheelhouse.json names a memory backend but there is no memory.sh"; exit 1
fi
yesno() { if [ "$(jq 'length' 2>/dev/null)" -gt 0 ] 2>/dev/null; then echo yes; else echo no; fi; }

case "$cmd" in
  backend) echo "$backend" ;;
  beads)
    out="[]"
    command -v bd >/dev/null 2>&1 && [ -d "$dir/.beads" ] || { echo "$out"; exit 0; }
    mem=$(cd "$dir" && limited "$WL_BD_SECS" bd --readonly memories --json 2>/dev/null)
    if jq -e 'type == "object"' >/dev/null 2>&1 <<<"$mem"; then
      out=$(jq -c '. as $m | [{name: "beads memory readable", ok: true, level: "info", detail: "\([$m | keys[] | select(. != "schema_version")] | length) memories", fix: null}]' <<<"$mem")
    else
      out=$(jq -nc --arg f "cd $dir && bd memories, and read the error" '[{name: "beads memory readable", ok: false, level: "error", detail: "bd --readonly memories --json gave no memory map", fix: $f}]')
    fi
    remote=$(cd "$dir" && wl_dolt_remote "$WL_BD_SECS")
    # Proxied-server mode: bd refuses the remote check, so the server's own table is read instead.
    [ "$remote" != server ] || remote=$(cd "$dir" && wl_server_remote "$WL_BD_SECS")
    if [ "$remote" = yes ]; then
      jq -c '. + [{name: "beads memory shared", ok: true, level: "info", detail: "the work graph has a Dolt remote", fix: null}]' <<<"$out"
    elif [ "$remote" = busy ]; then
      # bd gave up or failed: the remote is unknown, so don't advise adding one.
      jq -c --arg fix "cd $dir && bd dolt remote list (or, in proxied-server mode, bd sql \"select * from dolt_remotes\"), and read the error" '. + [{name: "beads memory shared", ok: false, level: "warn", detail: "the work graph'"'"'s Dolt remote could not be read (bd gave up or failed)", fix: $fix}]' <<<"$out"
    else
      fix="bd dolt remote add origin <git URL> --allow-git-origin, then bd dolt push"
      # Proxied-server mode refuses both: the remote is added and pushed through the server.
      wl_proxied "$dir" && fix="bd sql \"call dolt_remote('add','origin','git+<git URL>')\", then schedule bd sql \"call dolt_push('origin','main')\""
      jq -c --arg fix "$fix" '. + [{name: "beads memory shared", ok: false, level: "warn", detail: "no Dolt remote, so memory stays on this machine", fix: $fix}]' <<<"$out"
    fi ;;
  born)
    # ynm: read from the project mount only, so a slow remote can't hold it up.
    wl_identity_pinned "$backend" "$dir" "$seat" "$memsh" || exit 1 ;;
  human)
    if [ "$backend" = beads ]; then bash "$memsh" recall --dir "$dir" --human "$name" --limit 1 2>/dev/null | yesno
    else
      [ -n "$memsh" ] || exit 1
      found=$(bash "$memsh" recall --dir "$dir" --human "$name" --limit 1 2>/dev/null) || exit 1
      yesno <<<"$found"
    fi ;;
  *) echo "usage: memory-checks.sh backend|beads|born|human [--dir D] [--seat C|--name C]" >&2; exit 1 ;;
esac
