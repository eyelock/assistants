---
"@eyelock-assistants/wheelhouse": patch
---

The work-graph skill's `bd-push.sh` works in bd's proxied-server mode. There bd refuses `bd dolt push`, so every patrol tick's push failed; the script now pushes with `bd sql "call dolt_push('origin','main')"` when `.beads/metadata.json` says `dolt_mode: proxied-server`, and then, after a push that succeeded and at most once an hour (`--gc-every`, 0 is off; `--gc-secs` bounds it), runs `bd gc --skip-decay --force` to keep the store from regrowing. A failed GC never fails the push; its result is the `gc` field of the JSON line. A Wheelhouse in any other mode keeps `bd dolt push` and the old output.
