# @eyelock-assistants/dev-skills

## 0.2.1

### Patch Changes

- [#323](https://github.com/eyelock/assistants/pull/323) [`42594a2`](https://github.com/eyelock/assistants/commit/42594a221fb31558ef80eca2049d84355669486e) Thanks [@eyelock](https://github.com/eyelock)! - CI now lints every `.mjs` file with Biome, runs shellcheck at `warning` across the repository, and runs media-management's tests. The two shipped files that tripped the stricter gates changed without changing behaviour: `doc-candidates.sh` drops two `case` patterns an earlier one already covered, and `triage-questions.mjs` and its test are reformatted.

- [#356](https://github.com/eyelock/assistants/pull/356) [`90d6f6a`](https://github.com/eyelock/assistants/commit/90d6f6a94d8a521e061e05b68d9b7bbac78e7bc3) Thanks [@eyelock](https://github.com/eyelock)! - CI pins shellcheck to v0.12.0 in the Check job, so a newer "stable" release cannot turn that job red on scripts no pull request touched. The plugin scripts jobs are not pinned: ubuntu runs the runner's shellcheck (0.11.0) and macOS runs whatever brew installs (latest). The scripts are fixed for the SC2337 and SC2115 findings 0.12.0 brought.

- [#359](https://github.com/eyelock/assistants/pull/359) [`00af536`](https://github.com/eyelock/assistants/commit/00af53670020fe2b55edcdaf77169ed4c52cc320) Thanks [@eyelock](https://github.com/eyelock)! - Scripts no longer feed `grep -q` from a pipe (shellcheck 0.12 SC2337: under pipefail the writer can take SIGPIPE and flip the status); they read it with `<<<` or `< <(cmd)` instead (assistants [#357](https://github.com/eyelock/assistants/issues/357)).

## 0.2.0

### Minor Changes

- [#93](https://github.com/eyelock/assistants/pull/93) [`1086997`](https://github.com/eyelock/assistants/commit/1086997ce2ecb7e6233c39f44fd94f83db41f57b) Thanks [@eyelock](https://github.com/eyelock)! - A `docs-sync` skill: given a branch, pull request or diff, it lists every doc the change should touch (user docs, reference tables, tutorials, help text, skills, `AGENTS.md`, behaviour comments and the pull request description), checks each against the code, including prose about a defect since fixed, and reports what is missing, stale or wrong before editing anything. Its read-only helper, `scripts/doc-candidates.sh`, collects the flags, environment variables, exported Go and TypeScript names, Cobra commands and make targets a diff touched, and finds the docs and help text that mention them, for Go layouts (`cmd/`, `internal/`) as well as TypeScript. It never reads `.env` files.

### Patch Changes

- [#50](https://github.com/eyelock/assistants/pull/50) [`c3f171c`](https://github.com/eyelock/assistants/commit/c3f171cb7488dc42188d8d53dd9d9bad6ff9b33e) Thanks [@eyelock](https://github.com/eyelock)! - Add evals for every dev skill and fix what they exposed: dev-review gets a severity scale, finding format and verdict; dev-security an absent-controls checklist; dev-debug triggers on its symptoms; dev-project drops the mandatory empty pkg/; skill-creator pushes back on an oversized SKILL.md; gh-cli sections.
