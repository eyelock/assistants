---
"@eyelock-assistants/wheelhouse": patch
---

The report skill's `report-build.jq` parses under jq 1.7.1, the jq macOS ships at `/usr/bin/jq`. An object value built with `+` (the idle line's `text`) now has parentheses, so `report.sh` builds the board there as well as under jq 1.8. No other filter in the plugin has the form. CI also runs the plugin script tests under the system jq on macOS.

The plugin README's Needs line now names `jq` and the 1.7.1 floor for its filters.
