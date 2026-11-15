#!/usr/bin/env bash
# List DJ-mix recordings (WAV + optional CUE) in a recordings folder.
# Usage: find-mixes.sh <recordings_folder>
# Output: JSON to stdout, newest recording first
# Exit codes: 0=success, 1=bad args, 2=folder not found

set -euo pipefail

show_help() {
  cat <<'HELP'
Usage: find-mixes.sh <recordings_folder>

List the WAV recordings under a DJ-software recordings folder (searched
recursively, since recorders usually nest them as Artist/Album/). For each,
read the mix id and track count from the CUE sheet beside it when there is one.

The mix id is the CUE sheet's top-level TITLE; without a CUE it is the WAV's
file name with its extension and any leading "NN " track number removed.

Arguments:
  recordings_folder   Folder the recording software saves to
  --help              Show this help

Output: JSON to stdout
  {
    "recordings_folder": "/path",
    "count": 1,
    "mixes": [
      {"id": "202601.01", "wav": "/path/01 202601.01.wav",
       "cue": "/path/01 202601.01.cue", "size_bytes": 123,
       "tracks": 14, "recorded": "2026-01-02T20:00:00Z"}
    ]
  }
  "cue" is null when there is no CUE sheet, and "tracks" is then null too.

Exit codes:
  0  Success (count may be 0)
  1  Bad arguments
  2  Folder not found
HELP
}

DIR=""
for arg in "$@"; do
  case "$arg" in
    --help) show_help; exit 0 ;;
    *) [[ -z "$DIR" ]] && DIR="$arg" ;;
  esac
done

if [[ -z "$DIR" ]]; then
  echo "Error: recordings_folder argument required" >&2
  show_help >&2
  exit 1
fi
if [[ ! -d "$DIR" ]]; then
  echo "Error: recordings folder not found: $DIR" >&2
  exit 2
fi

file_size() { stat -f%z "$1" 2>/dev/null || stat -c%s "$1"; }
file_mtime() { stat -f%m "$1" 2>/dev/null || stat -c%Y "$1"; }
iso_utc() { date -u -r "$1" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }

mixes="[]"
while IFS= read -r -d '' wav; do
  base="$(basename "$wav")"
  stem="${base%.*}"
  cue="${wav%.*}.cue"
  id=""
  tracks="null"
  cue_json="null"

  if [[ -f "$cue" ]]; then
    cue_json=$(jq -n --arg p "$cue" '$p')
    # Top-level TITLE: the first TITLE before the first TRACK
    id=$(awk '/^[[:space:]]*TRACK[[:space:]]/{exit} /^[[:space:]]*TITLE[[:space:]]+"/{sub(/^[[:space:]]*TITLE[[:space:]]+"/,""); sub(/"[[:space:]]*\r?$/,""); print; exit}' "$cue")
    tracks=$(grep -c -E '^[[:space:]]*TRACK[[:space:]]' "$cue" || true)
  fi
  if [[ -z "$id" ]]; then
    id=$(printf '%s' "$stem" | sed -E 's/^[0-9]{1,2}[[:space:]]+//')
  fi

  mtime=$(file_mtime "$wav")
  mixes=$(jq --arg id "$id" --arg wav "$wav" --argjson cue "$cue_json" \
    --argjson size "$(file_size "$wav")" --argjson tracks "$tracks" \
    --arg recorded "$(iso_utc "$mtime")" --argjson mtime "$mtime" \
    '. + [{id: $id, wav: $wav, cue: $cue, size_bytes: $size, tracks: $tracks, recorded: $recorded, _m: $mtime}]' <<<"$mixes")
done < <(find "$DIR" -type f -iname '*.wav' -print0)

jq -n --arg dir "$DIR" --argjson mixes "$mixes" \
  '($mixes | sort_by(-._m) | map(del(._m))) as $m
   | {recordings_folder: $dir, count: ($m | length), mixes: $m}'
