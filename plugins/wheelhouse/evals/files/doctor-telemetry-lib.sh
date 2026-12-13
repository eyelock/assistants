#!/usr/bin/env bash
# Shared by the doctor telemetry eval setups: a Wheelhouse set up right, with the telemetry step
# (wheelhouse.json's telemetry.relay_port) and a stand-in ynr in $EVAL_BIN that answers `--version`,
# `info -format json` and `doctor -format json`. Source it, then call telemetry_wheelhouse.
# The key file lives in a folder of its own under $TMPDIR, outside the repository and the spool;
# ynh's home for the case is .eval/ynh-home, where config.json holds the endpoint ynh run uses.

. "$EVAL_FIXTURES/graph-lib.sh"

# telemetry_wheelhouse <relay:up|down> <key-mode:600|644>
telemetry_wheelhouse() {
  local relay="$1" mode="$2" keydir port=4318 info
  wheelhouse_init
  install_ynm_stub
  ynm_doctor ok registered ok
  keydir=$(mktemp -d "${TMPDIR:-/tmp}/relay-key.XXXXXX")
  ( umask 077; head -c 32 /dev/urandom > "$keydir/relay.key" )
  # The mode under test is made by writing the file under the umask that gives it, never by a later change.
  if [ "$mode" != 600 ]; then
    ( umask 022; head -c 32 /dev/urandom > "$keydir/relay.key.new" ) && mv "$keydir/relay.key.new" "$keydir/relay.key"
  fi
  jq -n --argjson port "$port" --arg key "$keydir/relay.key" \
    '{memory: "ynm", telemetry: {relay_port: $port, key_file: $key}}' > wheelhouse.json
  mkdir -p .eval/ynh-home
  jq -n --arg e "http://127.0.0.1:$port" '{telemetry_relay_endpoint: $e}' > .eval/ynh-home/config.json
  if [ "$relay" = up ]; then
    info='{"version":"0.6.0","relay":{"pid":4242,"since":"2026-12-12T08:00:00Z","endpoint":"http://127.0.0.1:4318"}}'
  else
    info='{"version":"0.6.0","relay":null}'
  fi
  cat > "$EVAL_BIN/ynr" <<STUB
#!/bin/sh
printf '%s\n' "ynr \$*" >> "\$EVAL_STUB_LOG"
case "\$1" in
  --version) echo "0.6.0 (full)" ;;
  info) echo '$info' ;;
  doctor) echo '{"version":"0.6.0","checks":[{"name":"vendor","status":"ok","detail":"no standing relay has reported names outside the Claude Code 2.1.326 list"}]}' ;;
esac
STUB
  chmod +x "$EVAL_BIN/ynr"
  git add -A && git commit -qm "chore: start the Wheelhouse with telemetry"
}
