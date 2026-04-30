# Prompt Passing

## Contract

Prompt text is data. It must not be interpolated into shell code.

## Rules

- Pass prompt text as an argument, stdin, or a file.
- Do not use `eval` with prompt text.
- Do not build shell commands by concatenating untrusted prompt text.
- Quote variables when invoking shell commands.
