---
"@eyelock-assistants/wheelhouse": minor
---

Add the `charter-dupes` rule sensor (assistants #384, part 3): it fails when a rule sentence of 60 characters or more is held by two or more seat charters, or copied into a charter from a skill, so shrunk charters stay shrunk. The shared skills' names come from a new `conduct_skills` key in `wheelhouse.json` (default `seat-conduct` and `worker-conduct`). Declared as a blocking command sensor with a tripping fixture; the constitution is not compared.
