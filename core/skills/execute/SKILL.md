---
name: execute
description: Use when the builder has approved a plan and wants the next step implemented with evidence.
---

# execute

## Contract

Execute one approved plan step at a time.

## Required Gates

- active plan resolution
- project gate preflight
- step packet
- scope snapshot
- role dispatch
- verify command
- evidence record
- scope check

## Stop Conditions

- no approved plan
- invalid step id
- missing oracle source for coding/test work
- scope drift
- failed verification
