# Advanced: Wheelhouse

A Wheelhouse is a team of named agents for one space of work, after Steve Yegge's
[The Shape of Things to Come](https://yegge.ai/essays/the-shape-of-things-to-come/). Each agent
holds a **seat**: a named role with a job, a charter that says what it may and may not do, and a
lasting identity. You talk to the desk and to the seats by name; work moves between them through a
shared work graph.

The seats aren't tools. Each is born once, writes who it is in its own words, and wakes every
session knowing who it is, what it is for, where it left off and what it has been thanked for.
That is the other half of Yegge's idea, from [model welfare](https://yegge.ai/essays/model-welfare/).

## Which tool does what

| Tool | Its part |
|---|---|
| ynh | each seat is a harness, started by its own name; the desk delegates to them all |
| Beads (`bd`) | the work graph: who holds which task, and what waits on what |
| ynm | memory: each seat's identity, handoff notes and Kudos, in its own namespace |
| ynf | containment: where the seats are meant to run, each with only what its lane grants |

The `wheelhouse` plugin (`plugins/wheelhouse`) holds the skills that build and run one; its
[README](../../plugins/wheelhouse/README.md) lists each skill and what it is for.

## Who is in one

| Seats | Kind | Seated by |
|---|---|---|
| the desk | the seat you talk to; hands work to the others | you |
| crew | seats you work with directly: they design, review, teach or plan with you | you |
| standing roles | one job each, run on the desk's or a timer's say-so, such as dispatching, watching CI, releasing or, optionally, running the roadmap or verifying the tools | the desk |
| workers | each a seat of its own, building one task at a time | the dispatcher |

Beside the seats are the **humans**: the people who work with the Wheelhouse, listed in the
roster's `humans`, never as seats. The roster holds one of them, the **default human**, the name
for work that needs a human but no particular one. Anyone else is per session: a person who names
themselves at the desk ("it's me, Pat") sees their own inbox for that session, and nothing about
them is saved, no roster entry and no email.

When work needs a human (a merge, a decision, a credential), a seat doesn't wait silently or do it
itself: it assigns a bead to that human, or to the default human, with the `work-graph` skill's `inbox.sh assign`,
blocking the work it holds up. The bead carries the `repo:` label of the repository it touches,
from `--repo` or else from the bead it blocks; a merge or review needs one, and its pull request's
URL. Something for the human to read, such as a weekly report, is a report (`--kind report`): a
bead labelled `inbox:report`, priority 3 by default, listed after the merges, reviews and
decisions until the human closes it. Things that need no action go to the human as a note, kept in
ynm. The desk's wake opens with this inbox: what waits for the human at the desk, and what waits
for the default human.

It builds on [Personas](../personas/README.md), since every seat is a harness, and on the hooks and
includes of [Harnesses in depth](../harnesses/README.md): each seat wakes from a session-start hook,
and picks the roster from the Wheelhouse repository itself.

## Which model a seat starts on

Choose a seat's model by what it does: judgement, design and review get the stronger model;
watching, releasing and building get the cheaper one. The roster declares it without naming a
vendor's models:

```json
{
  "models": {
    "groups": { "desk": "deep", "crew": "deep", "standing": "balanced", "workers": "balanced" }
  },
  "seats": [
    { "name": "Okafor", "group": "workers", "command": "okafor", "model": "balanced", "models": { "claude": "haiku" } }
  ]
}
```

A seat's `model` is a tier (`fast`, `balanced` or `deep`); without one it takes its group's
default. the roster holds the tier word only, and ynh resolves it to the vendor's model (the vendor
adapter's row, the harness's `model_tiers`, the user's config); a seat's `models` is a direct
model for one vendor. The `add-seat` skill's `model.sh --seat okafor` prints the tier word, or the
direct value (`--format flag` gives `--model=haiku`, `--format json` adds the model ynh resolves) and exits 4 when a seat has
none. Launchers start a seat with that `--model` flag, and the desk, when it wakes a seat as a subagent, passes
the Agent tool's `model` parameter the `resolved.model` of `--format json` (a model name: the Agent tool takes no tier word; with `resolved` null it leaves `model` out). ynh's `plugin.json` has no field for
a launch model, so the roster declares it and the launcher applies it. The starter-team templates
put workers, CI watchers and releasers on `balanced`, and designers, reviewers, dispatchers,
programme managers and verifiers on `deep`; the `doctor` warns about a seat with none.

## Tutorials

- [Build a Wheelhouse](build-a-wheelhouse.md): build `tower` by hand, seat the whole team, and
  move one piece of work through every seat, from design to release.

## How-to guides

- [Merge a private advisory fix](merge-an-advisory-fix.md): take the fix in a security advisory's private fork to
  merged, opening the ruleset bypass only while you click.

- [Adopt guards and sensors](adopt-guards-and-sensors.md): pin the plugin, let its hooks run, fill
  `wheelhouse.json`, commit a baseline, and turn each guard from `log` to `block`.
