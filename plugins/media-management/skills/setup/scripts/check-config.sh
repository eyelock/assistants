#!/usr/bin/env bash
# Check which MEDIA_MGMT_* paths are resolvable (env var or config.json) and
# which required ones are still missing. Outputs JSON; never fails the caller.
set -euo pipefail

if [[ "${1:-}" == "--help" ]]; then
  cat <<'HELP'
Usage: check-config.sh

Check each MEDIA_MGMT_* path (downloads, library_import, library_storage,
archive_workdir, processed, rekordbox_mcp_path, cd_read_offset, work_dir, and the
optional DJ-mix keys mix_* and site_*) against its env var, then
against config.json at $MEDIA_MGMT_CONFIG_PATH (default
~/.config/media-management/config.json). Takes no arguments.

Output: JSON to stdout — config_path, config_exists, items (per-key value
and source), missing_required, ok.
Exit codes: always 0; missing config is reported in the JSON, not via exit code.
HELP
  exit 0
fi

if ! command -v jq &>/dev/null; then
  echo '{"error": "jq not installed", "ok": false}'
  exit 0
fi

CONFIG_PATH="${MEDIA_MGMT_CONFIG_PATH:-$HOME/.config/media-management/config.json}"

# key:env_var:required
KEYS=(
  "downloads:MEDIA_MGMT_DOWNLOADS:true"
  "library_import:MEDIA_MGMT_LIBRARY_IMPORT:true"
  "library_storage:MEDIA_MGMT_LIBRARY_STORAGE:true"
  "archive_workdir:MEDIA_MGMT_ARCHIVE_WORKDIR:true"
  "processed:MEDIA_MGMT_PROCESSED:false"
  "rekordbox_mcp_path:MEDIA_MGMT_REKORDBOX_MCP_PATH:false"
  "cd_read_offset:MEDIA_MGMT_CD_READ_OFFSET:false"
  "work_dir:MEDIA_MGMT_WORK_DIR:false"
  # DJ mixes (import-mix, publish-mix): all optional, only those skills read them
  "mix_recordings:MEDIA_MGMT_MIX_RECORDINGS:false"
  "mix_artist:MEDIA_MGMT_MIX_ARTIST:false"
  "mix_album:MEDIA_MGMT_MIX_ALBUM:false"
  "mix_genre:MEDIA_MGMT_MIX_GENRE:false"
  "mix_grouping:MEDIA_MGMT_MIX_GROUPING:false"
  "mix_title_prefix:MEDIA_MGMT_MIX_TITLE_PREFIX:false"
  "mix_post_tags:MEDIA_MGMT_MIX_POST_TAGS:false"
  "mix_post_intro:MEDIA_MGMT_MIX_POST_INTRO:false"
  "site_root:MEDIA_MGMT_SITE_ROOT:false"
  "site_assets_folder:MEDIA_MGMT_SITE_ASSETS_FOLDER:false"
  "site_content_folder:MEDIA_MGMT_SITE_CONTENT_FOLDER:false"
  "site_deploy_command:MEDIA_MGMT_SITE_DEPLOY_COMMAND:false"
)

ITEMS="[]"
MISSING="[]"

for entry in "${KEYS[@]}"; do
  IFS=':' read -r key env_var required <<<"$entry"

  value=""
  source="missing"

  env_value="${!env_var:-}"
  if [[ -n "$env_value" ]]; then
    value="$env_value"
    source="env"
  elif [[ -f "$CONFIG_PATH" ]]; then
    config_value=$(jq -r --arg k "$key" '.[$k] // empty' "$CONFIG_PATH" 2>/dev/null)
    if [[ -n "$config_value" ]]; then
      value="$config_value"
      source="config"
    fi
  fi

  ITEM=$(jq -n \
    --arg key "$key" --arg env_var "$env_var" --argjson required "$required" \
    --arg value "$value" --arg source "$source" \
    '{key: $key, env_var: $env_var, required: $required, value: (if $value == "" then null else $value end), source: $source}')
  ITEMS=$(echo "$ITEMS" | jq --argjson item "$ITEM" '. + [$item]')

  if [[ "$required" == "true" && "$source" == "missing" ]]; then
    MISSING=$(echo "$MISSING" | jq --arg k "$key" '. + [$k]')
  fi
done

OK=true
[[ "$(echo "$MISSING" | jq 'length')" -gt 0 ]] && OK=false

jq -n \
  --arg config_path "$CONFIG_PATH" \
  --argjson config_exists "$([[ -f "$CONFIG_PATH" ]] && echo true || echo false)" \
  --argjson items "$ITEMS" \
  --argjson missing_required "$MISSING" \
  --argjson ok "$OK" \
  '{config_path: $config_path, config_exists: $config_exists, items: $items, missing_required: $missing_required, ok: $ok}'
