# Prompt Passing

## Contract

Prompt text is data. It must not be interpolated into executable shell, JSON, YAML, SQL, JavaScript, or template code in a way that changes control flow.

This rule applies to builder prompts, issue bodies, PR comments, CI logs, model output, browser text, and generated plans.

## Safe Patterns

Prefer these patterns:

- pass prompt text through stdin
- write prompt text to a temporary file and pass the file path
- pass prompt text as one quoted argv value
- encode structured payloads with a real JSON/YAML library
- use heredocs with a quoted delimiter when invoking agent CLIs

Example shell shape:

```bash
codex exec -m "$model" - <<'PROMPT_EOF'
prompt text goes here
PROMPT_EOF
```

The quoted delimiter prevents shell expansion inside the prompt body.

## Forbidden Patterns

Do not:

- use `eval` with prompt-derived text
- concatenate untrusted prompt text into shell commands
- place untrusted text inside unquoted command substitutions
- build JSON or YAML by hand when values may contain quotes or newlines
- pass secrets inside prompts when an environment variable reference is enough
- let a generated plan become a command without validation

## Shell Rules

When shell is unavoidable:

- quote every variable expansion unless intentional word splitting is required and documented
- use arrays for command arguments in bash
- prefer `printf '%s\n' "$value"` over `echo "$value"` for arbitrary text
- separate command selection from data values
- validate model names, paths, and flags against allowlists before execution

## Agent CLI Rules

Agent-to-agent dispatch must preserve:

- the requested role
- the selected model or tier
- reasoning effort when supported
- the original task text without shell expansion
- expected output schema
- evidence requirements

If any of those cannot be passed safely, stop and use a safer transport.

## Stop Conditions

Stop before execution when:

- prompt text contains shell metacharacters and the transport would expand them
- the command shape depends on model output
- the script cannot prove where code ends and data begins
- a secret value would be printed, logged, or embedded in the prompt
- a host adapter changes the prompt transport semantics

## Verification

Prompt-passing code should have fixtures that include quotes, newlines, backticks, `$()`, semicolons, pipes, unicode text, and markdown fences. A passing test must show that those inputs remain data.
