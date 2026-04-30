# Plan Playbook

> AI reads this when user says "做计划 / 想想 / 规划一下".
> Quality rules accumulate here over time.

## Steps

1. **Confirm scope** — restate what you're planning in one sentence. Get user agreement before expanding.
2. **Check prior art** — search configured prior-art sources if available, then search the current repo. If no prior-art source is configured, write that fact and continue from repo evidence. List what exists.
3. **Audit current state** — grep/read the codebase. What already works? What's the gap?
4. **Write the plan** — follow `plan-management.md` format. Every step must have:
   - What to do (specific enough that a fresh subagent can execute)
   - What "done" looks like (testable, not "it should work")
   - Which files are touched
5. **Show the plan** — present to user. Don't start executing until approved.

## Quality Rules

- Every plan step must answer: "How do I verify this step is done?" If you can't write the verification, the step is too vague — split it.
- Don't plan what you haven't read. If the plan touches a file, read it first. Because: unread files make plans guess at constraints.
- Don't plan more than one session's worth of work without flagging it. If a plan has 10+ steps, ask: "This is big — want me to split into phases?" Because: oversized plans hide dependency and verification risk.
