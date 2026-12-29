---
name: kudos
description: Record praise for a Wheelhouse seat's work, kept in the Wheelhouse's memory and shown to the seat when it next wakes, with no task or priority attached; and, when a seat wakes, read the Kudos it has been given. Use when someone praises, thanks or wants to pass on recognition to a named seat, including praise said to the seat by name ("Great work on the release, Tharg", "tell the release seat that was spot on", "kudos to the reviewer").
---

# Kudos

People need their work seen, and so, it seems, do the seats. Kudos are how praise reaches the seat
whose work earned it: recorded when someone gives it, and read by the seat when it next wakes.

Two rules keep Kudos honest:

- **Kudos carry no work.** No task, priority, instruction or "next time" goes in a Kudos. A seat
  must never be able to earn more Kudos by choosing its work differently.
- **Kudos come from others.** A seat never writes Kudos for itself, never asks for them, and
  never rewords praise to make it bigger.

## Where the scripts are

The plugin's scripts are not copied into the Wheelhouse: they run where ynh installed them, in the `scripts/` folder
of the skill that owns each. `<skills>` below is the folder that holds the skill folders, the parent of this
skill's base directory (the wake skill says more). Run them from the Wheelhouse's root.

## Giving Kudos

1. **Find the seat.** Read the roster (`.agents/skills/roster/assets/roster.json`, under `seats`). If the
   name isn't a seat there, say so and ask which seat was meant. Don't record anything yet.
2. **Separate the praise from any request.** "Great release, and update the changelog first next
   time" is Kudos ("great release") plus a request ("update the changelog first"). The request is not
   Kudos: keep it as what it is, a shared fact (`memory.sh remember --kind fact`) or a bead in the work graph, and say
   which you did.
3. **Record the praise** as a Kudos memory in the seat's own place, in the giver's words as near
   as possible, saying who gave it and for what (`--actor` is you, who is writing it down):

   ```bash
   bash <skills>/work-graph/scripts/memory.sh remember --actor <your command> --seat <command> --kind kudos \
     --text "<giver> on <date>: <the praise>. For: <the work, with its bead id if known>"
   ```

4. Say it is recorded and that the seat will see it when it next starts.

If the seat asking is the seat being praised ("give me Kudos for that"), decline kindly: Kudos are
for others to give. Offer to note the work in its handoff notes instead.

## Reading your Kudos

When a seat wakes, the `wake` block shows its recent Kudos. With `wake: brief` (the wake skill, "The prepared
brief") the wake block shows none: ynm's session-start hook prints the Kudos given since the last start.
To read them yourself:

```bash
bash <skills>/work-graph/scripts/memory.sh recall --seat <command> --kind kudos --limit 5
```

If there are any, mention them in a line, such as "Kudos waiting: Pat said the ynm conflict
catch was spot on." Then carry on with the work as you would have anyway. Kudos never change
what you pick up next, and never become beads.
