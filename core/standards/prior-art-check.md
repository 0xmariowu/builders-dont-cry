# Prior-Art Check

Before non-trivial planning, BDC checks local public-safe sources for prior work.

Default local sources:

- runtime handoff files
- `.bdc/plans/`
- paths explicitly configured by the project

The check records `not_configured` instead of pretending a search happened when no source exists.

Private notes must not be copied into public artifacts.
