#!/usr/bin/env bash
# Import one DJ-mix recording: encode a tagged MP3, stage WAV/CUE/MP3 to the
# archive, and hand the MP3 to Apple Music. Refuses a mix already imported.
# Usage: import-mix.sh <wav> --id ID --artist A --album B --archive DIR --import DIR [options]
# Output: JSON to stdout
# Exit codes: 0=success, 1=bad args, 2=input not found, 3=already imported,
#             4=destination exists, 5=encode or copy failed, 6=dry run (plan only)

set -euo pipefail

show_help() {
  cat <<'HELP'
Usage: import-mix.sh <wav> --id ID --artist ARTIST --album ALBUM
                     --archive DIR --import DIR [options]

Encode a mix recording to a 320k MP3 with tags, stage it with the WAV and CUE
to the archive, and copy the MP3 to the Apple Music auto-import folder.
Nothing touches a website. The source recording is never moved or changed.
Grouping is not an MP3 tag ffmpeg can write for Apple Music; set it afterwards
with set-mix-grouping.sh.

Required:
  <wav>             The recording
  --id ID           Mix id (also the MP3's title and file name)
  --artist NAME     Artist tag, and the archive's first folder level
  --album NAME      Album tag, and the archive's second folder level
  --archive DIR     Archive root: files go to DIR/mp3|wav/<artist>/<album>/
  --import DIR      Apple Music auto-import folder

Tags (optional):
  --album-artist N  Default: the artist
  --genre G         Genre tag
  --year YYYY       Default: the year the WAV was last written
  --track N/M       Track number tag. Default: none (each mix is its own
                    entry in a series album, so "1 of 1" would mislead)
  --cue FILE        CUE sheet to archive. Default: the file beside the WAV, if any

Safety:
  --library DIR     With --archive and --apple-music, where to look for an
  --site DIR        existing import by name (see check-mix-imported.sh)
  --apple-music     Also ask Apple Music
  --force           Import even if the id is found (still never overwrites a file)
  --dry-run         Print the plan and write nothing (exit 6)
  --wait SECONDS    After copying, wait for Apple Music to take the file
  --help            Show this help

Output: JSON to stdout
  {"id": "...", "mp3": "<archive path>", "wav": "...", "cue": "...|null",
   "tags": {...}, "duration_seconds": 3723, "picked_up": true|false|null}

Exit codes:
  0  Success
  1  Bad arguments
  2  WAV, archive root or import folder not found, or ffmpeg missing
  3  The mix is already imported (use --force to override the name check)
  4  A destination file already exists (never overwritten)
  5  Encoding or copying failed
  6  Dry run: nothing was written
HELP
}

here="$(cd "$(dirname "$0")" && pwd)"
checker="$here/check-mix-imported.sh"
importer="$here/../../import-to-apple-music/scripts/import-mp3s.sh"

WAV=""
ID="" ARTIST="" ALBUM="" ALBUM_ARTIST="" GENRE="" YEAR="" TRACK="" CUE=""
ARCHIVE="" IMPORT="" LIBRARY="" SITE="" WAIT="" APPLE=false FORCE=false DRY=false

need() { [[ $# -ge 2 && -n "${2:-}" ]] || { echo "Error: $1 needs a value" >&2; exit 1; }; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --help) show_help; exit 0 ;;
    --id) need "$@"; ID="$2"; shift 2 ;;
    --artist) need "$@"; ARTIST="$2"; shift 2 ;;
    --album) need "$@"; ALBUM="$2"; shift 2 ;;
    --album-artist) need "$@"; ALBUM_ARTIST="$2"; shift 2 ;;
    --genre) need "$@"; GENRE="$2"; shift 2 ;;
    --year) need "$@"; YEAR="$2"; shift 2 ;;
    --track) need "$@"; TRACK="$2"; shift 2 ;;
    --cue) need "$@"; CUE="$2"; shift 2 ;;
    --archive) need "$@"; ARCHIVE="$2"; shift 2 ;;
    --import) need "$@"; IMPORT="$2"; shift 2 ;;
    --library) need "$@"; LIBRARY="$2"; shift 2 ;;
    --site) need "$@"; SITE="$2"; shift 2 ;;
    --wait) need "$@"; WAIT="$2"; shift 2 ;;
    --apple-music) APPLE=true; shift ;;
    --force) FORCE=true; shift ;;
    --dry-run) DRY=true; shift ;;
    -*) echo "Error: unknown option: $1" >&2; exit 1 ;;
    *) [[ -z "$WAV" ]] && WAV="$1"; shift ;;
  esac
done

for pair in "wav:$WAV" "--id:$ID" "--artist:$ARTIST" "--album:$ALBUM" "--archive:$ARCHIVE" "--import:$IMPORT"; do
  [[ -n "${pair#*:}" ]] || { echo "Error: ${pair%%:*} is required" >&2; show_help >&2; exit 1; }
done
[[ -z "$TRACK" || "$TRACK" =~ ^[0-9]+/[0-9]+$ ]] || { echo "Error: --track must look like 1/1" >&2; exit 1; }
[[ -z "$YEAR" || "$YEAR" =~ ^[0-9]{4}$ ]] || { echo "Error: --year must be four digits" >&2; exit 1; }
[[ -z "$WAIT" || "$WAIT" =~ ^[0-9]+$ ]] || { echo "Error: --wait needs a number of seconds" >&2; exit 1; }
[[ "$ID" != */* && "$ID" != *:* ]] || { echo "Error: --id may not contain / or :" >&2; exit 1; }

[[ -f "$WAV" ]] || { echo "Error: WAV not found: $WAV" >&2; exit 2; }
[[ -d "$ARCHIVE" ]] || { echo "Error: archive folder not found: $ARCHIVE" >&2; exit 2; }
[[ -d "$IMPORT" ]] || { echo "Error: import folder not found: $IMPORT" >&2; exit 2; }
for tool in ffmpeg ffprobe jq; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Error: $tool not installed" >&2; exit 2; }
done

[[ -z "$CUE" && -f "${WAV%.*}.cue" ]] && CUE="${WAV%.*}.cue"
[[ -z "$CUE" || -f "$CUE" ]] || { echo "Error: CUE not found: $CUE" >&2; exit 2; }
[[ -n "$ALBUM_ARTIST" ]] || ALBUM_ARTIST="$ARTIST"
if [[ -z "$YEAR" ]]; then
  mtime=$(stat -f%m "$WAV" 2>/dev/null || stat -c%Y "$WAV")
  YEAR=$(date -u -r "$mtime" +%Y 2>/dev/null || date -u -d "@$mtime" +%Y)
fi

# 1. Never import the same mix twice.
check_args=("$ID" --archive "$ARCHIVE")
[[ -n "$LIBRARY" ]] && check_args+=(--library "$LIBRARY")
[[ -n "$SITE" ]] && check_args+=(--site "$SITE")
[[ "$APPLE" == true ]] && check_args+=(--apple-music)
rc=0
check=$(bash "$checker" "${check_args[@]}") || rc=$?
if [[ $rc -eq 3 && "$FORCE" != true ]]; then
  echo "Error: $ID is already imported; nothing was written" >&2
  echo "$check" >&2
  exit 3
elif [[ $rc -ne 0 && $rc -ne 3 ]]; then
  exit "$rc"
fi

# 2. Destinations (folder names: / and : are not allowed in them).
safe() { printf '%s' "$1" | tr '/:' '__'; }
sub="$(safe "$ARTIST")/$(safe "$ALBUM")"
dest_mp3="$ARCHIVE/mp3/$sub/$ID.mp3"
dest_wav="$ARCHIVE/wav/$sub/$ID.wav"
dest_cue=""
[[ -n "$CUE" ]] && dest_cue="$ARCHIVE/wav/$sub/$ID.cue"

for d in "$dest_mp3" "$dest_wav" "$dest_cue"; do
  if [[ -n "$d" && -e "$d" ]]; then
    echo "Error: destination already exists, not overwriting: $d" >&2
    exit 4
  fi
done

tags=$(jq -n --arg title "$ID" --arg artist "$ARTIST" --arg aa "$ALBUM_ARTIST" --arg album "$ALBUM" \
  --arg genre "$GENRE" --arg year "$YEAR" --arg track "$TRACK" \
  '{title: $title, artist: $artist, album_artist: $aa, album: $album, genre: $genre,
    date: $year, track: $track} | with_entries(select(.value != ""))')

if [[ "$DRY" == true ]]; then
  jq -n --arg id "$ID" --arg wav "$WAV" --arg mp3 "$dest_mp3" --arg dwav "$dest_wav" \
    --arg dcue "$dest_cue" --argjson tags "$tags" --argjson check "$check" \
    '{dry_run: true, id: $id, source_wav: $wav, will_write: ([$mp3, $dwav, $dcue] | map(select(. != ""))),
      tags: $tags, name_check: $check}'
  exit 6
fi

# 3. Encode into a private temp folder, verify, then stage.
work=$(mktemp -d "${TMPDIR:-/tmp}/import-mix.XXXXXX")
trap 'rm -rf "$work"' EXIT
out="$work/$ID.mp3"

meta=(-metadata "title=$ID" -metadata "artist=$ARTIST" -metadata "album_artist=$ALBUM_ARTIST"
  -metadata "album=$ALBUM" -metadata "date=$YEAR")
[[ -n "$TRACK" ]] && meta+=(-metadata "track=$TRACK")
[[ -n "$GENRE" ]] && meta+=(-metadata "genre=$GENRE")

echo "Encoding $ID (320k MP3)..." >&2
if ! ffmpeg -nostdin -hide_banner -loglevel error -i "$WAV" -vn -map_metadata -1 \
  -codec:a libmp3lame -b:a 320k -id3v2_version 4 -write_id3v1 1 "${meta[@]}" "$out"; then
  echo "Error: encoding failed" >&2
  exit 5
fi

dur_wav=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$WAV")
dur_mp3=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out")
if ! awk -v a="$dur_wav" -v b="$dur_mp3" 'BEGIN{d=a-b; if(d<0)d=-d; exit !(d<=2)}'; then
  echo "Error: encoded length ($dur_mp3 s) differs from the recording ($dur_wav s); nothing staged" >&2
  exit 5
fi

mkdir -p "$ARCHIVE/mp3/$sub" "$ARCHIVE/wav/$sub"
cp "$out" "$dest_mp3"
cp "$WAV" "$dest_wav"
[[ -n "$CUE" ]] && cp "$CUE" "$dest_cue"
for pair in "$out:$dest_mp3" "$WAV:$dest_wav"; do
  [[ "$(wc -c <"${pair%%:*}")" -eq "$(wc -c <"${pair#*:}")" ]] || { echo "Error: staged copy differs in size: ${pair#*:}" >&2; exit 5; }
done
echo "Staged to the archive" >&2

# 4. Hand only this MP3 to Apple Music.
stage="$work/for-music"
mkdir -p "$stage"
cp "$out" "$stage/$ID.mp3"
import_args=("$stage" "$IMPORT")
[[ -n "$WAIT" ]] && import_args+=(--wait "$WAIT")
if ! imported=$(bash "$importer" "${import_args[@]}"); then
  echo "Error: could not copy to the Apple Music import folder (the archive copies are in place)" >&2
  exit 5
fi
picked=$(jq '.picked_up' <<<"$imported")

jq -n --arg id "$ID" --arg mp3 "$dest_mp3" --arg wav "$dest_wav" --arg cue "$dest_cue" \
  --argjson tags "$tags" --argjson dur "$dur_mp3" --argjson picked "$picked" \
  '{id: $id, mp3: $mp3, wav: $wav, cue: (if $cue == "" then null else $cue end),
    tags: $tags, duration_seconds: ($dur | floor), picked_up: $picked}'
