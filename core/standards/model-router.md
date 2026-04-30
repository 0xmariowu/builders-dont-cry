# Model Router

Plans use roles, not concrete model names.

Core roles:

- orchestration
- coding
- review
- docs
- research
- batch

Host adapters map roles to available executors.

Concrete model names belong in user or adapter configuration, not in the core plan format.

If two attempts fail on the same task, stop and summarize instead of model-hopping.
