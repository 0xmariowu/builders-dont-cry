# LFG TDD Cycle

> Attribution/copy policy: examples in this file are local harness examples inspired by public TDD skill patterns; do not paste third-party prose wholesale. Keep copied material short, credited, and rewritten in execute voice.

This reference controls the test/implementation loop inside one `/execute` coding step.

## Rule 1: vertical slice

Do one behavior at a time:

1. Choose one externally justified behavior.
2. Write one failing test for that behavior.
3. See assertion-level RED.
4. Write the smallest implementation.
5. See GREEN.
6. Refactor only after GREEN stays GREEN.

Do not write all tests first and all implementation later. Because: that is horizontal slicing, and it lets tests verify imagined shapes instead of real behavior.

## Rule 2: oracle_source is mandatory

Every RED assertion must carry an `oracle_source`.

`oracle_source` is the external source for the expected behavior. It cannot be "the implementing agent thinks so." If there is no external source, stop before implementation and ask for the missing behavior source.

Good assertion note:

```text
oracle_source: bug report 2026-04-28, "bare S1 must fail because scope packet cannot map expected_files"
```

Bad assertion note:

```text
oracle_source: inferred from new implementation
```

## Rule 3: mock only system boundaries

Mock system boundaries:

- external APIs
- databases
- clocks
- randomness
- network calls
- filesystem calls when the filesystem is not the behavior under test

Do not mock internal collaborators or your own domain objects. Because: if a refactor breaks many tests that never cross a public interface, the tests are too coupled to implementation.

## Rule 4: prefer SDK-style mocks

SDK-style mocks have one function per behavior. They are easier to assert and harder to overfit.

```typescript
const api = {
  getUser: (id) => fetch(`/users/${id}`),
  getOrders: (userId) => fetch(`/users/${userId}/orders`),
  createOrder: (data) => fetch("/orders", { method: "POST", body: data }),
};
```

Avoid generic fetcher mocks that need conditional logic inside the mock to decide what shape to return.

Python pytest equivalent:

```python
class Api:
    def get_user(self, user_id): ...
    def get_orders(self, user_id): ...
    def create_order(self, data): ...
```

Each test should mock the specific method it exercises.

## Rule 5: deep modules

Prefer deep modules: small interface, substantial hidden implementation.

```text
Deep module:   small interface -> complex implementation hidden behind it
Shallow module: large interface -> thin pass-through implementation
```

Tests should verify the small public interface. Do not reach through the interface to assert private implementation details.

## Rule 6: verify through the interface

BAD:

```typescript
test("createUser saves to database", async () => {
  await createUser({ name: "Alice" });
  const row = await db.query("SELECT * FROM users WHERE name = ?", ["Alice"]);
  expect(row).toBeDefined();
});
```

GOOD:

```typescript
test("createUser makes user retrievable", async () => {
  const user = await createUser({ name: "Alice" });
  const retrieved = await getUser(user.id);
  expect(retrieved.name).toBe("Alice");
});
```

Python pytest equivalent:

```python
def test_create_user_makes_user_retrievable():
    user = create_user({"name": "Alice"})
    retrieved = get_user(user.id)
    assert retrieved.name == "Alice"
```

## Rule 7: assertion-level RED

The first run must fail for the intended assertion.

Valid RED:

```text
FAILED test_step_packet_rejects_bare_step_id - expected exit code 2, got 0
```

Invalid RED:

```text
ImportError: No module named pytest
SyntaxError: invalid syntax
```

Import, collection, fixture, and environment failures do not count. Fix the test harness first, then rerun until the failure proves the assertion.

## Rule 8: GREEN

After implementation, rerun the same test command. GREEN means:

- exit code 0
- the assertion that was RED is now passing
- no expectation was weakened after implementation

If implementation exists and the assertion fails, fix the implementation. Do not change the expected behavior unless the `oracle_source` was wrong and a new external source is recorded.

## Rule 9: anti-adaptation-loop

The anti-adaptation-loop rule is simple: after implementation exists, do not edit a test expectation just to make it pass.

Allowed test edits after implementation:

- fix syntax or fixture setup that prevented assertion-level RED from running
- add a missing `oracle_source`
- replace an assertion only when the old oracle was proven wrong by a newer external source

Forbidden test edits after implementation:

- changing `expected == 2` to `expected == 1` because the implementation returned 1
- removing an assertion that exposes the bug
- broadening an exact assertion into "not null" without a new external source

## Python pytest equivalents

Minimal pattern:

```python
def test_rejects_bare_step_id(tmp_path):
    # oracle_source: execute-step-packet contract, combined step id must be FNNN.Sn
    result = run_step_packet("--step", "S1")

    assert result.returncode == 2
    assert "F<NNN>.S<n>" in result.stderr
```

The RED run must fail on one of the assertions above, not on import or collection.

## Evidence convention

For every TDD mini-cycle, write evidence through `/execute`:

- RED command
- RED exit code
- last 5 lines of RED output
- `oracle_source`
- GREEN command
- GREEN exit code
- last 5 lines of GREEN output

Use `execute-evidence.sh` where a packet exists. Chat prose is not enough.
