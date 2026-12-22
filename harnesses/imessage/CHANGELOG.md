# @eyelock-assistants/imessage

## 0.2.1

### Patch Changes

- [#321](https://github.com/eyelock/assistants/pull/321) [`72b80b7`](https://github.com/eyelock/assistants/commit/72b80b7244e7e9d07f76560d5f5a44571e860a86) Thanks [@eyelock](https://github.com/eyelock)! - Same-repository includes name a release tag, not `develop`. The add-seat and create-wheelhouse templates write `"ref": "@eyelock-assistants/wheelhouse@<version>"` (copied from the desk's own include), the add-seat eval checks it, the refresh skill says how a pin is moved ("Moving a pin"), and every `ynh/*` persona pins each include to its package's latest release tag, checked by `scripts/harness-picks.test.mjs`.

- Updated dependencies [[`42594a2`](https://github.com/eyelock/assistants/commit/42594a221fb31558ef80eca2049d84355669486e)]:
  - @eyelock-assistants/triage-skills@0.2.1

## 0.2.0

### Minor Changes

- [#56](https://github.com/eyelock/assistants/pull/56) [`4afa5a5`](https://github.com/eyelock/assistants/commit/4afa5a56f87b4f60cc5fa9cc9bd36d9a889acc49) Thanks [@eyelock](https://github.com/eyelock)! - The `imessage` harness now reads message text by default (`--privacy full`), because triage cannot tell a question from a thank-you or a reply without it. Profile `redacted` hides the text, and `counts` is unchanged. The profile named `full` is gone, and `commitments`, `catch-up` and `find` no longer need to select it. The skill's notes say that in `redacted` mode every chat you spoke last in looks alike, so those are candidates, not confirmed waits.

- [#53](https://github.com/eyelock/assistants/pull/53) [`1c21850`](https://github.com/eyelock/assistants/commit/1c21850acf60c4ee0d631f581ea65a1c585a04e7) Thanks [@eyelock](https://github.com/eyelock)! - Add an `imessage` platform skill and a read-only `imessage` harness. The harness runs `imessage-mcp` with full message text by default, with `redacted` and `counts` profiles for less.

- [#57](https://github.com/eyelock/assistants/pull/57) [`8b544e4`](https://github.com/eyelock/assistants/commit/8b544e403c1d861d63ae4c8d29b6fb380376d66f) Thanks [@eyelock](https://github.com/eyelock)! - The common triage list grows by three questions, `my-commitments` (what I promised and have not done), `catch-up` (where a conversation, thread or topic stands) and `find` (where something was said), and `add-triage-question` says when a new question belongs on the list and when it does not, keeps every platform harness in step with the list (`scripts/triage-questions.mjs check` and `sync`), and is checked by `pnpm test`. The iMessage harness is the first to answer all of them; the others are marked `todo` in the list and follow in their own changes. The iMessage `commitments` focus is renamed `my-commitments`.

### Patch Changes

- Updated dependencies [[`e41695c`](https://github.com/eyelock/assistants/commit/e41695c7c61341880ae7985c14c1e71ee8fae23b), [`4afa5a5`](https://github.com/eyelock/assistants/commit/4afa5a56f87b4f60cc5fa9cc9bd36d9a889acc49), [`1c21850`](https://github.com/eyelock/assistants/commit/1c21850acf60c4ee0d631f581ea65a1c585a04e7), [`a53c455`](https://github.com/eyelock/assistants/commit/a53c45508ade5ea6e88517b9f54b0d8c0353164a), [`703ed70`](https://github.com/eyelock/assistants/commit/703ed70461c362591cd3b388bff6f6efaf480bf0), [`645c494`](https://github.com/eyelock/assistants/commit/645c4949c5f5b0b5ef13a6fb3af9be63acfa507e), [`b18b930`](https://github.com/eyelock/assistants/commit/b18b930433c55e6798cb503f250911edd0dd40c4), [`24d4db6`](https://github.com/eyelock/assistants/commit/24d4db6de765c95c190f0ed98cd49fbcf7966c6d), [`401b88b`](https://github.com/eyelock/assistants/commit/401b88b16e5ab0c00ffa6ce7fa1b2626103b0ab5), [`29f247e`](https://github.com/eyelock/assistants/commit/29f247e88b896dc74b342ce5a4690a9dcc167ef8), [`23d95fc`](https://github.com/eyelock/assistants/commit/23d95fc2f86875b7913f314f77c0ccbe3a8c3fc9), [`c8d2704`](https://github.com/eyelock/assistants/commit/c8d27045cf2ca1439a5091a29689bcf48428eadd), [`183edc7`](https://github.com/eyelock/assistants/commit/183edc7bf7030ca570083eaa96b22bca46a09720), [`ba67239`](https://github.com/eyelock/assistants/commit/ba67239cb5114cef9f043817aeeb7028f6fbfd02), [`41b5f61`](https://github.com/eyelock/assistants/commit/41b5f61412d2212077df8acec11d4dc74c1ed971), [`8b544e4`](https://github.com/eyelock/assistants/commit/8b544e403c1d861d63ae4c8d29b6fb380376d66f), [`32d58a0`](https://github.com/eyelock/assistants/commit/32d58a05c35dd79dcc09c319f935eb7ca5701d5d)]:
  - @eyelock-assistants/platform-skills@0.2.0
  - @eyelock-assistants/triage-skills@0.2.0
