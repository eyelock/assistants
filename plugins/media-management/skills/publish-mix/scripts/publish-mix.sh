#!/usr/bin/env bash
# Put a mix's MP3 and post into a website project folder. Copies only.
# Usage: publish-mix.sh <mp3> <post> --site DIR --assets REL --content REL [--force] [--dry-run]
# Output: JSON to stdout
# Exit codes: 0=success, 1=bad args, 2=input or site not found, 4=destination exists, 5=copy failed, 6=dry run

set -euo pipefail

show_help() {
  cat <<'HELP'
Usage: publish-mix.sh <mp3> <post> --site DIR --assets REL --content REL [--force] [--dry-run]

Copy a mix's MP3 and its markdown post into a website project folder. It does
not build or deploy anything and knows nothing about a particular site
generator; it only places the two files where you say they go. Both sources are
copied, never moved.

Arguments:
  <mp3>           The MP3 (normally the archived copy, so what you listened to)
  <post>          The markdown post (see build-mix-post.sh)
  --site DIR      The website project folder
  --assets REL    Where the MP3 goes, relative to --site (e.g. public/audio/mixes)
  --content REL   Where the post goes, relative to --site (e.g. content/mixes)
  --force         Overwrite files already at the destinations
  --dry-run       Print what would be copied and write nothing (exit 6)
  --help          Show this help

The destination names are the source names, so name the MP3 and the post
after the mix id.

Output: JSON to stdout
  {"site": "...", "mp3": "<site>/<assets>/<name>.mp3", "post": "<site>/<content>/<name>.md"}

Exit codes:
  0  Success
  1  Bad arguments
  2  MP3, post or site folder not found
  4  A destination already exists (use --force)
  5  Copy failed or sizes differ
  6  Dry run: nothing was written
HELP
}

MP3="" POST="" SITE="" ASSETS="" CONTENT="" FORCE=false DRY=false
need() { [[ $# -ge 2 && -n "${2:-}" ]] || { echo "Error: $1 needs a value" >&2; exit 1; }; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --help) show_help; exit 0 ;;
    --site) need "$@"; SITE="$2"; shift 2 ;;
    --assets) need "$@"; ASSETS="$2"; shift 2 ;;
    --content) need "$@"; CONTENT="$2"; shift 2 ;;
    --force) FORCE=true; shift ;;
    --dry-run) DRY=true; shift ;;
    -*) echo "Error: unknown option: $1" >&2; exit 1 ;;
    *)
      if [[ -z "$MP3" ]]; then MP3="$1"; elif [[ -z "$POST" ]]; then POST="$1"; fi
      shift
      ;;
  esac
done

for pair in "mp3:$MP3" "post:$POST" "--site:$SITE" "--assets:$ASSETS" "--content:$CONTENT"; do
  [[ -n "${pair#*:}" ]] || { echo "Error: ${pair%%:*} is required" >&2; show_help >&2; exit 1; }
done
# Destinations stay inside the site folder.
for rel in "$ASSETS" "$CONTENT"; do
  case "$rel" in
    /* | *..*) echo "Error: --assets and --content must be relative paths without '..': $rel" >&2; exit 1 ;;
  esac
done

[[ -f "$MP3" ]] || { echo "Error: MP3 not found: $MP3" >&2; exit 2; }
[[ -f "$POST" ]] || { echo "Error: post not found: $POST" >&2; exit 2; }
[[ -d "$SITE" ]] || { echo "Error: site folder not found: $SITE" >&2; exit 2; }

dest_mp3="$SITE/$ASSETS/$(basename "$MP3")"
dest_post="$SITE/$CONTENT/$(basename "$POST")"

for d in "$dest_mp3" "$dest_post"; do
  if [[ -e "$d" && "$FORCE" != true ]]; then
    echo "Error: destination already exists, not overwriting: $d" >&2
    exit 4
  fi
done

if [[ "$DRY" == true ]]; then
  jq -n --arg site "$SITE" --arg mp3 "$dest_mp3" --arg post "$dest_post" \
    '{dry_run: true, site: $site, will_copy: [$mp3, $post]}'
  exit 6
fi

mkdir -p "$SITE/$ASSETS" "$SITE/$CONTENT"
cp "$MP3" "$dest_mp3" || { echo "Error: could not copy the MP3" >&2; exit 5; }
cp "$POST" "$dest_post" || { echo "Error: could not copy the post" >&2; exit 5; }
[[ "$(wc -c <"$MP3")" -eq "$(wc -c <"$dest_mp3")" ]] || { echo "Error: copied MP3 differs in size" >&2; exit 5; }

jq -n --arg site "$SITE" --arg mp3 "$dest_mp3" --arg post "$dest_post" \
  '{site: $site, mp3: $mp3, post: $post}'
