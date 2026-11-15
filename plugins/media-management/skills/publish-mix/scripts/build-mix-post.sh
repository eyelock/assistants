#!/usr/bin/env bash
# Build a markdown post for a DJ mix from its CUE sheet.
# Usage: build-mix-post.sh <cue> --id ID --date ISO --title-prefix P --out FILE [options]
# Output: JSON to stdout describing the file written
# Exit codes: 0=success, 1=bad args, 2=CUE not found, 4=output exists

set -euo pipefail

show_help() {
  cat <<'HELP'
Usage: build-mix-post.sh <cue> --id ID --date ISO --out FILE [options]

Write a markdown post for a mix: front matter, a subtitle heading, an intro
line and a numbered tracklist with start times, all read from the CUE sheet.
It needs no particular site generator; the output is plain markdown with
YAML front matter.

Required:
  <cue>             The mix's CUE sheet
  --id ID           Mix id, e.g. 202601.01
  --date ISO        Publication date-time, e.g. 2026-01-02T20:00:00Z
  --out FILE        Where to write the post (never overwritten)

Optional:
  --title-prefix P  The title is "<P> <id>". Default: just the id
  --subtitle S      The heading under the front matter. Default: the id
  --intro TEXT      One paragraph under the heading
  --tags a,b        Front-matter tags
  --genres a,b      Front-matter genres (lower-cased)
  --category C      Front-matter category. Default: audio
  --force           Overwrite FILE
  --help            Show this help

Times: the CUE sheets these recorders write put the start of each track as
HH:MM:SS (not the CD-standard MM:SS:FF). They are shown as MM:SS, or H:MM:SS
from the first hour on.

Output: JSON to stdout
  {"out": "FILE", "id": "...", "title": "...", "tracks": 14}

Exit codes:
  0  Success
  1  Bad arguments
  2  CUE not found
  4  Output file already exists
HELP
}

CUE="" ID="" DATE="" OUT="" PREFIX="" SUBTITLE="" INTRO="" TAGS="" GENRES="" CATEGORY="audio" FORCE=false
need() { [[ $# -ge 2 && -n "${2:-}" ]] || { echo "Error: $1 needs a value" >&2; exit 1; }; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --help) show_help; exit 0 ;;
    --id) need "$@"; ID="$2"; shift 2 ;;
    --date) need "$@"; DATE="$2"; shift 2 ;;
    --out) need "$@"; OUT="$2"; shift 2 ;;
    --title-prefix) need "$@"; PREFIX="$2"; shift 2 ;;
    --subtitle) need "$@"; SUBTITLE="$2"; shift 2 ;;
    --intro) need "$@"; INTRO="$2"; shift 2 ;;
    --tags) need "$@"; TAGS="$2"; shift 2 ;;
    --genres) need "$@"; GENRES="$2"; shift 2 ;;
    --category) need "$@"; CATEGORY="$2"; shift 2 ;;
    --force) FORCE=true; shift ;;
    -*) echo "Error: unknown option: $1" >&2; exit 1 ;;
    *) [[ -z "$CUE" ]] && CUE="$1"; shift ;;
  esac
done

for pair in "cue:$CUE" "--id:$ID" "--date:$DATE" "--out:$OUT"; do
  [[ -n "${pair#*:}" ]] || { echo "Error: ${pair%%:*} is required" >&2; show_help >&2; exit 1; }
done
[[ "$DATE" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z?$ ]] || { echo "Error: --date must be an ISO date-time like 2026-01-02T20:00:00Z" >&2; exit 1; }
[[ -f "$CUE" ]] || { echo "Error: CUE not found: $CUE" >&2; exit 2; }
if [[ -e "$OUT" && "$FORCE" != true ]]; then
  echo "Error: output already exists, not overwriting: $OUT" >&2
  exit 4
fi

yaml_str() { printf '"%s"' "$(printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"; }
yaml_list() { # <comma list> [lower]
  local item
  IFS=',' read -ra items <<<"$1"
  for item in "${items[@]}"; do
    item="$(printf '%s' "$item" | sed -E 's/^[[:space:]]+|[[:space:]]+$//g')"
    [[ -z "$item" ]] && continue
    [[ "${2:-}" == lower ]] && item="$(printf '%s' "$item" | tr '[:upper:]' '[:lower:]')"
    printf '  - %s\n' "$(yaml_str "$item")"
  done
}

# One "Performer - Title (time)" line per TRACK block.
tracklist=$(tr -d '\r' <"$CUE" | awk '
  function flush() {
    if (intrack && title != "") {
      who = (performer != "") ? performer : "Unknown Artist"
      printf "%s - %s (%s)\n", who, title, when
    }
    title = ""; performer = ""; when = ""
  }
  function quoted(s) { sub(/^[^"]*"/, "", s); sub(/"[^"]*$/, "", s); return s }
  /^[[:space:]]*TRACK[[:space:]]+[0-9]+/ { flush(); intrack = 1; next }
  intrack && /^[[:space:]]*TITLE[[:space:]]+"/ { title = quoted($0); sub(/^[0-9]{1,2}[[:space:]]+/, "", title); next }
  intrack && /^[[:space:]]*PERFORMER[[:space:]]+"/ { performer = quoted($0); next }
  intrack && /^[[:space:]]*INDEX[[:space:]]+01[[:space:]]+/ {
    split($3, t, ":")
    h = t[1] + 0
    when = (h > 0) ? sprintf("%d:%s:%s", h, t[2], t[3]) : sprintf("%s:%s", t[2], t[3])
    next
  }
  END { flush() }
')
tracks=0
[[ -n "$tracklist" ]] && tracks=$(printf '%s\n' "$tracklist" | wc -l | tr -d ' ')
[[ "$tracks" -gt 0 ]] || echo "Warning: no tracks found in the CUE sheet; the post has no tracklist" >&2

title="$ID"
[[ -n "$PREFIX" ]] && title="$PREFIX $ID"
[[ -n "$SUBTITLE" ]] || SUBTITLE="$ID"

mkdir -p "$(dirname "$OUT")"
{
  printf -- '---\n'
  printf 'title: %s\n' "$(yaml_str "$title")"
  printf 'date: %s\n' "$DATE"
  printf 'categories:\n  - %s\n' "$(yaml_str "$CATEGORY")"
  if [[ -n "$TAGS" ]]; then printf 'tags:\n'; yaml_list "$TAGS"; fi
  if [[ -n "$GENRES" ]]; then printf 'genres:\n'; yaml_list "$GENRES" lower; fi
  printf -- '---\n\n'
  printf '## %s\n\n' "$SUBTITLE"
  [[ -n "$INTRO" ]] && printf '%s\n\n' "$INTRO"
  if [[ "$tracks" -gt 0 ]]; then
    printf '%s\n' "$tracklist" | awk '{ printf "%d. %s\n", NR, $0 }'
  fi
} >"$OUT"

jq -n --arg out "$OUT" --arg id "$ID" --arg title "$title" --argjson tracks "$tracks" \
  '{out: $out, id: $id, title: $title, tracks: $tracks}'
