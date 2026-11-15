#!/usr/bin/env bash
# Has a mix (by its id) already been imported? Looks in every place you point it at.
# Usage: check-mix-imported.sh <id> [--library DIR] [--archive DIR] [--site DIR] [--apple-music]
# Output: JSON to stdout
# Exit codes: 0=not found anywhere, 1=bad args, 3=already imported (JSON still printed)

set -euo pipefail

show_help() {
  cat <<'HELP'
Usage: check-mix-imported.sh <id> [--library DIR] [--archive DIR] [--site DIR] [--apple-music]

Decide whether a mix was already imported, by name, so it is never imported
twice. A file counts as the mix when its name is the id, optionally with a
leading track number ("01 <id>") or a duplicate suffix ("<id> 1"). Each place
only counts the file types it holds: the library mp3 and m4a (a recording
saved inside the music folder is not an import), the archive mp3, wav and cue,
the site md and mp3.

Arguments:
  id              The mix id, e.g. 202601.01
  --library DIR   Music library folder (library_storage)
  --archive DIR   NAS staging folder (archive_workdir), searched recursively
  --site DIR      Website project folder, searched for the post and MP3
                  (node_modules, dist and .git are skipped)
  --apple-music   Also ask Apple Music for a track of that name. Skipped, and
                  reported under "skipped", when Music is not running (asking
                  would launch it)
  --help          Show this help

Output: JSON to stdout
  {"id": "...", "imported": true,
   "found": [{"where": "library", "path": "..."}],
   "checked": ["library", "archive"], "skipped": ["apple-music: Music is not running"]}

Exit codes:
  0  Not found in anything that was checked
  1  Bad arguments
  3  Already imported
HELP
}

ID=""
LIBRARY=""
ARCHIVE=""
SITE=""
APPLE=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --help) show_help; exit 0 ;;
    --library) LIBRARY="${2:-}"; shift 2 ;;
    --archive) ARCHIVE="${2:-}"; shift 2 ;;
    --site) SITE="${2:-}"; shift 2 ;;
    --apple-music) APPLE=true; shift ;;
    -*) echo "Error: unknown option: $1" >&2; exit 1 ;;
    *) [[ -z "$ID" ]] && ID="$1"; shift ;;
  esac
done

if [[ -z "$ID" ]]; then
  echo "Error: id argument required" >&2
  show_help >&2
  exit 1
fi
# The id ends up in a regex and an AppleScript string: keep it to plain characters.
if [[ ! "$ID" =~ ^[A-Za-z0-9._\ -]+$ ]]; then
  echo "Error: id may only contain letters, digits, space, '.', '_' and '-': $ID" >&2
  exit 1
fi

# The id is limited to plain characters above, so '.' is the only regex special.
escaped="${ID//./\\.}"
# Each place only counts the file types it really holds. The library is checked
# for audio only: recording software often saves recordings inside the music
# folder, and the WAV/CUE sitting there is the source, not an import.
name_re() { printf '^([0-9]+ )?%s( [0-9]+)?\\.(%s)$' "$escaped" "$1"; }

found="[]"
checked="[]"
skipped="[]"

search() { # <label> <dir> <extensions, e.g. mp3|m4a>
  local label="$1" dir="$2" path NAME_RE
  NAME_RE="$(name_re "$3")"
  if [[ ! -d "$dir" ]]; then
    skipped=$(jq --arg s "$label: folder not found ($dir)" '. + [$s]' <<<"$skipped")
    return
  fi
  checked=$(jq --arg s "$label" '. + [$s]' <<<"$checked")
  while IFS= read -r path; do
    [[ -z "$path" ]] && continue
    found=$(jq --arg w "$label" --arg p "$path" '. + [{where: $w, path: $p}]' <<<"$found")
  done < <(find "$dir" \( -name node_modules -o -name dist -o -name .git \) -prune -o -type f -print 2>/dev/null |
    while IFS= read -r f; do
      printf '%s\n' "$(basename "$f")" | grep -Eq "$NAME_RE" && printf '%s\n' "$f"
    done || true)
}

[[ -n "$LIBRARY" ]] && search "library" "$LIBRARY" "mp3|m4a"
[[ -n "$ARCHIVE" ]] && search "archive" "$ARCHIVE" "mp3|wav|cue"
[[ -n "$SITE" ]] && search "site" "$SITE" "md|mp3"

if [[ "$APPLE" == true ]]; then
  if ! command -v osascript >/dev/null 2>&1; then
    skipped=$(jq '. + ["apple-music: osascript not available"]' <<<"$skipped")
  elif ! pgrep -x Music >/dev/null 2>&1; then
    skipped=$(jq '. + ["apple-music: Music is not running"]' <<<"$skipped")
  else
    checked=$(jq '. + ["apple-music"]' <<<"$checked")
    count=$(osascript -e "tell application \"Music\" to count (every track of library playlist 1 whose name is \"$ID\")" 2>/dev/null || echo 0)
    if [[ "${count:-0}" =~ ^[0-9]+$ && "$count" -gt 0 ]]; then
      found=$(jq --arg p "$count track(s) named $ID" '. + [{where: "apple-music", path: $p}]' <<<"$found")
    fi
  fi
fi

imported=$(jq 'length > 0' <<<"$found")
jq -n --arg id "$ID" --argjson imported "$imported" --argjson found "$found" \
  --argjson checked "$checked" --argjson skipped "$skipped" \
  '{id: $id, imported: $imported, found: $found, checked: $checked, skipped: $skipped}'

[[ "$imported" == "true" ]] && exit 3
exit 0
