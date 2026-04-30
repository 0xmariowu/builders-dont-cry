# Brand Story

Builders Don't Cry exists because AI coding is fast, but shipping is still hard.

AI builders do not usually fail because the model cannot write code. They fail because the work is not bounded, verified, resumable, or safe to release.

BDC is for the moment after the demo works and the real product begins.

## The Pain

- AI writes fast, but it drifts from the goal.
- If you do not read code, you cannot tell whether the AI actually did it right.
- AI often says "done" without tests or evidence.
- Session context breaks when you come back tomorrow.
- PRs, CI, reviews, and async state go unattended.
- Small bugs turn into large rewrites.
- Halfway through a plan, AI starts reinventing the architecture.
- When it is time to ship, you are not sure whether you can trust the result.

## The Promise

**Cry less. Ship more.**

Turn AI-written code into shippable products.

BDC gives agents a product workflow:

- shape the idea
- freeze an atomic plan
- execute bounded steps
- require evidence
- verify against the current HEAD
- watch PRs and CI
- hand off context
- make a GO/NO-GO ship decision

## The Division of Labor

The builder owns intent, approval, and acceptance.

The agent owns implementation, testing, repair, and reporting.

BDC owns the operating boundaries: plans, stop conditions, evidence, review freshness, runtime state, privacy gates, and continuity.

## What BDC Is Not

BDC is not a prompt pack.

BDC is not a private dotfiles export.

BDC is not a claim that every host supports the same native primitives.

BDC is a public, proof-driven harness that can be installed, checked, and improved without carrying private data.
