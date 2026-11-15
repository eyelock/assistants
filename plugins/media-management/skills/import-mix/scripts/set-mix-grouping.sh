#!/usr/bin/env bash
# Set the Grouping of an imported mix, in Apple Music itself.
# Usage: set-mix-grouping.sh <id> <album> <grouping>
# Output: JSON to stdout
# Exit codes: 0=success, 1=bad args, 2=Music not running or osascript missing,
#             3=not exactly one matching track, 5=could not set it

set -euo pipefail

show_help() {
  cat <<'HELP'
Usage: set-mix-grouping.sh <id> <album> <grouping>

Set the Grouping field of the one library track named <id> in album <album>.

Why this exists: an MP3 file cannot carry Apple Music's Grouping with ffmpeg.
The standard ID3 grouping frame (TIT1) shows up in Apple Music as "Work", and
Grouping lives in a different frame (GRP1) that ffmpeg cannot write. So it is
set in Apple Music after the import, the way this plugin retags in place.

Only the library entry changes; no file is touched, moved or deleted. It does
not launch Apple Music: it must already be running (it is, once it has taken
the import).

Arguments:
  id        The mix id, which is the track's title
  album     The track's album
  grouping  The Grouping text to set (no double quotes or backslashes)
  --help    Show this help

Output: JSON to stdout
  {"id": "...", "album": "...", "grouping": "...", "set": true}

Exit codes:
  0  Set (and read back)
  1  Bad arguments
  2  Apple Music is not running, or osascript is not available
  3  Zero or several tracks match (nothing was changed)
  5  The value did not take
HELP
}

if [[ "${1:-}" == "--help" ]]; then show_help; exit 0; fi
if [[ $# -ne 3 || -z "$1" || -z "$2" || -z "$3" ]]; then
  echo "Error: id, album and grouping are all required" >&2
  show_help >&2
  exit 1
fi
ID="$1" ALBUM="$2" GROUPING="$3"

# These go inside AppleScript strings: keep them to harmless characters.
if [[ ! "$ID" =~ ^[A-Za-z0-9._\ -]+$ ]]; then
  echo "Error: id may only contain letters, digits, space, '.', '_' and '-': $ID" >&2
  exit 1
fi
for v in "$ALBUM" "$GROUPING"; do
  if [[ "$v" == *\"* || "$v" == *\\* ]]; then
    echo "Error: album and grouping may not contain double quotes or backslashes" >&2
    exit 1
  fi
done

command -v osascript >/dev/null 2>&1 || { echo "Error: osascript not available" >&2; exit 2; }
pgrep -x Music >/dev/null 2>&1 || { echo "Error: Apple Music is not running (it is not launched for you)" >&2; exit 2; }

match="every track of library playlist 1 whose name is \"$ID\" and album is \"$ALBUM\""

count=$(osascript -e "tell application \"Music\" to count ($match)" 2>/dev/null || echo 0)
if [[ "$count" != "1" ]]; then
  echo "Error: expected exactly 1 track named $ID in album $ALBUM, found ${count:-0}; nothing was changed" >&2
  exit 3
fi

osascript -e "tell application \"Music\" to set grouping of item 1 of ($match) to \"$GROUPING\"" >/dev/null 2>&1 || {
  echo "Error: Apple Music would not set the grouping" >&2
  exit 5
}

back=$(osascript -e "tell application \"Music\" to grouping of item 1 of ($match)" 2>/dev/null || true)
if [[ "$back" != "$GROUPING" ]]; then
  echo "Error: grouping reads back as '$back', expected '$GROUPING'" >&2
  exit 5
fi

jq -n --arg id "$ID" --arg album "$ALBUM" --arg g "$GROUPING" '{id: $id, album: $album, grouping: $g, set: true}'
