---
name: ship
description: Use when deciding whether verified work is ready to release, merge, publish, or hand off.
---

# ship

## Contract

Return GO or NO-GO.

## Required Evidence

- latest verify verdict
- matching `Verified HEAD`
- risk summary
- rollback path
- privacy gate for public release

## Stop Conditions

- missing fresh verify verdict
- HEAD changed after verification
- unresolved security or privacy risk
