# Run sweep and respond

`sweep` asks several platform harnesses what is waiting on you and merges the answers. `respond`
drafts replies for you to send. Both live in `harnesses/`, and both work by delegating: each delegate is
a [platform harness](harnesses.md) that reads one platform.

## What you need

- **Claude Code.** ynh carries a delegate's MCP servers on Claude Code only, so neither harness
  works on another vendor.
- **ynh 0.18.2 or later.**
- **The platforms connected,** for the ones you use: GitHub, Slack, Gmail, Google Calendar and
  Google Drive. Set each one's variables in the shell you run from, as in
  [Connect a platform](connect-a-platform.md). A platform that cannot be read is named in the
  answer, not left out silently.

## Install and accept

```bash
ynh install github.com/eyelock/assistants --path harnesses/sweep
ynh trust show github.com/eyelock/assistants/sweep
ynh trust accept github.com/eyelock/assistants/sweep
```

`trust show` lists what `sweep` and each delegate will run, and the level each opens at. Accepting
`sweep` also installs and accepts its delegates. For `respond`, use `respond` in place of `sweep`.

## Run

```bash
ynh run github.com/eyelock/assistants/sweep --focus now
ynh run github.com/eyelock/assistants/respond "reply to <link> as direct + warm"
```

| Harness | Focus | Does |
|---|---|---|
| `sweep` | `now` | One action-now table from every platform |
| `sweep` | `today` | action-now, action-soon and waiting-on-them |
| `sweep` | `chasing` | What others owe you, longest wait first |
| `respond` | `draft-now` | A draft for everything that needs answering today |
| `respond` | `new-voice` | Writes a new voice with you. Add `--interactive` |

`respond` cannot write files. After `new-voice`, save the skill it shows you as
`voice-<name>/SKILL.md` in a skills folder your sessions load.

## What keeps them from writing

Each parent has a `before_tool` hook that blocks every tool except reading local files, loading
skills and asking its delegates. It holds on Claude Code only: do not run either with `-v` and
another vendor, where the parent's barrier is instructions only (Codex drops the hook and runs
anyway). The hook does not reach into a delegate's session either. Read
[Safety](../harnesses/safety.md#composed-harnesses-sweep-and-respond) before running either
unattended.

> Not run: these commands against the published repository and live platforms. The harnesses have
> been run from a checkout, with mock delegates, by the evals.
