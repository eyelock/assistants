---
"@eyelock-assistants/wheelhouse": minor
---

The wake block is now kept small, because every new session reads all of it. Each section shows a few short entries (the desk's reports: the newest 5, headline only), a new "How much you are seeing" section says "5 of 184" wherever something was left out, and the whole block is cut at 10,000 characters. The wake and `ask.sh show` now count up to 200 shared facts and reports (ynm returns no more; a count that reaches it shows as `200+`) instead of stopping at 10 and 100, and the wake's JSON gains `totals`. Seat conduct now says to send a report only when the human or the desk has to decide something, act on something or know about a risk; everything else goes on the bead.
