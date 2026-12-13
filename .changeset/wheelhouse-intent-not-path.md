---
"@eyelock-assistants/wheelhouse": patch
---

`create-wheelhouse` and the doctor's `check.sh` say what is wanted, the model a seat starts on, instead of naming the `add-seat` skill's `model.sh`, so no text sends a reader to a script path that does not exist from the Wheelhouse root. The other two places assistants #379 listed, the doctor's "copy `inbox.sh` into `scripts/`" fix text and `create-wheelhouse`'s step that copied `wake.sh` and `inbox.sh`, were already gone: #266 removed them (the doctor checks the installed scripts, step 5 says "Copy no script"). Text only; no script behaviour changes (assistants #379).
