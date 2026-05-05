# Debugging Stop-the-Line

Use this standard after a verify failure, build failure, test failure, or repeated tool failure.

## Rule

Do not keep changing code after a failure without first reducing the problem. Instead, follow this reduction loop. Because: repeated guessing produces accidental fixes and hides the real fault.

1. Reproduce the failure.
2. Localize the failing component.
3. Reduce to the smallest failing case.
4. Fix the root cause.
5. Add or update a regression guard.
6. Run the full relevant verify command.

## Two-Failure Stop

If two materially different fixes fail, stop and summarize:

- command run
- observed failure
- hypothesis tried
- evidence that the hypothesis was wrong
- next recommended diagnostic

Then ask for direction or escalate to review.

## Regression Guard

For code behavior bugs, prefer a test that fails before the fix and passes after it.

For BDC scripts, prefer:

- shell self-test
- fixture test
- dry-run mode
- health baseline V-test

## Anti-patterns

- Do not rerun the same failing command repeatedly without changing evidence. Because: it wastes time and may hide flaky behavior.
- Do not fix unrelated files while debugging. Because: scope drift makes root cause unclear.
- Do not delete the failing test to get green. Because: that removes the evidence.
