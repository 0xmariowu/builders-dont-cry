# Project Goal

This file is the project-level target BDC uses when deciding whether work is still aligned. Replace this template during project setup. Keep it short enough that an agent can read it before planning.

## Current Phase

Name the active product or engineering phase in one sentence. It should say what the project is trying to make true now, not the whole company vision.

## Builder Outcome

State the outcome the builder cares about in plain language. A good outcome is observable by a non-code-reading builder.

## Exit Criteria

- The main user path works end to end in the target environment.
- The approved plan's verification commands pass on the current working tree or commit.
- Known release blockers are either fixed or explicitly accepted by the builder.

## Out Of Scope

- Work that is not needed for the current phase.
- Architecture rewrites that are not required by the approved plan.
- Cosmetic polish that does not affect the current ship decision.

## Owner Decisions

- Product tradeoffs that change user behavior require builder approval.
- Security, privacy, payment, account, and publishing actions require explicit builder approval.
- Dependency or architecture changes require a plan update before execution.

## Current Risks

- Hidden failure: the result looks finished but has no fresh evidence.
- Scope drift: a small fix expands into an unapproved rewrite.
- Session loss: context disappears unless a handoff captures the current state.

## Evidence Expectations

Record the checks that matter for this project. Include commands, manual review surfaces, or external checks that prove the outcome above.
