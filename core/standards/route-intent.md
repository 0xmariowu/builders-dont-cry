# Route Intent

Route intent is deterministic in v1. It does not call paid model eval.

Rules:

- Execution verbs beat nouns.
- Discussion verbs stay in discussion mode.
- Ship, verify, handoff, pickup, and PR watch are explicit BDC intents.
- Low confidence routes must be hints, not forced workflow changes.

The router must be fixture-tested with should-route and should-not-route prompts.
