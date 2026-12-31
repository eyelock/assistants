# Reaching another seat

A seat that needs something from another seat opens an ask (the work-graph skill's `<skills>/work-graph/scripts/ask.sh`),
never asks the human which session is which, and never guesses at one.

- **Nudge interactive sessions only.** A message to a headless run (a delegate or a one-shot) is held
  for approval and not delivered, so what it needs to know goes on the ask.
- **A delegated run sends no message at all** (your session was started with `delegate_to_<seat>`;
  `YNH_DELEGATION_RECORD` is set). What it sends is held and not delivered, so it records the ask with
  `ask.sh` and names it in its final report. The sending rules below are for every other run.
- **A `delegate_to_<seat>` task is not a nudge.** A queued task waits to be taken, and with no live
  session it starts a headless run of that seat. A seat with that call still messages a live
  interactive target.
- **A seat's live session address is its `ynh:<uuid>`**, found in `ynh ps`; `ask.sh open` prints it as
  `session`. It is empty when the seat has no live interactive session, a headless run live or not. Only where `ynh ps` is unavailable does
  `ask.sh open` fall back to `<wheelhouse>-<command>` (the desk, whose command is the Wheelhouse's own
  name, is just `<wheelhouse>`), a name a session has only if it was launched with it.
- **Which address reaches a session.** A `ynh:<uuid>` reaches a session over A2A (the delegate tools
  or `a2a`). A Claude SendMessage nudge needs the session's name from ListAgents (for example
  `Wake block startup [669ae3]`), not a `ynh:<uuid>`.
- **When `session` is empty**, there is no live interactive session: don't nudge. Say so in a comment on the ask
  (`bd comments add <ask> "no live interactive session for <seat>; left for its check-in"`); the seat finds the ask
  at its next check-in.
- **Nudge where the vendor can message a session** (Claude's SendMessage): after `ask.sh open`, send
  the answering seat's interactive session (by its ListAgents name) one line saying the ask is waiting, naming its bead id and synopsis. If
  you couldn't (no matching ListAgents name, or the send failed), say so in a comment on the ask:
  `bd comments add <ask> "could not nudge <seat>; left for its check-in"`. The script can't
  nudge, because that is a tool of the agent, not of the shell.
- **Where the vendor can't message a session**, the ask is still recorded, and the answering seat finds
  it at its next check-in (`ask.sh show`, at each natural break). Nothing more is needed.
- **Never ask the human which session is which.** If you don't know who answers, address the ask to
  the desk (`--to desk`) and it routes it. A human is asked only through the inbox, for what only a human can do.
