#!/usr/bin/env bash
# Refuse text that holds a local machine path (/Users/..., /home/..., ~/..., /tmp/..., /private/...,
# /var/folders/...), which must never reach GitHub. Reads stdin; prints each offending line as
# "line N: <text>" on stderr and exits 1; exits 0 when clean. The path must not follow a letter,
# digit, dot, hyphen or slash, so a path inside a URL (https://github.com/x/tmp/y) or a
# relative one (a/Users/b) is not matched; any other character (a colon, pipe, asterisk,
# underscore, brace) may precede it. A file:// URL is matched too.
# Usage: printf '%s' "$text" | no-local-paths.sh [label]
set -uo pipefail
label="${1:-text}"
paths='(/Users/|/home/|/private/|/tmp/|/var/folders/|~/)'
re="(^|[^[:alnum:]./-])${paths}|file://${paths}"
hits=$(grep -nE -- "$re" || true)
[ -z "$hits" ] && exit 0
{
  echo "refused: the $label holds a local machine path, which must not be posted to GitHub (use a repository-relative path):"
  printf '%s\n' "$hits" | sed 's/^\([0-9]*\):/  line \1: /'
} >&2
exit 1
