<!-- BEGIN BDC -->
# Builders Don't Cry

Use BDC when work needs plan-driven execution, evidence, handoff, pickup, PR watch, verify, or ship gates.

<!-- shared-anchor:intent -->
If the user asks to think, compare, inspect, or judge, stay in discussion mode. If the user asks to do, write, fix, execute, ship, resume, or watch, route to the matching BDC workflow.
<!-- /shared-anchor:intent -->

Prefer:

- `bdc plan lint <plan>`
- `bdc step-packet write --plan <plan> --step <F001.S1>`
- `bdc verify`
- `bdc ship`
- `bdc handoff write`
- `bdc pickup --list --human`
- `bdc watch-pr flush`

Evidence beats assurance. Do not claim completion without fresh evidence.

<!-- shared-anchor:evidence -->
Evidence beats assurance. Prefer commands, tests, logs, diffs, measurements, and source references over "should work."
<!-- /shared-anchor:evidence -->

<!-- shared-anchor:planning -->
Non-trivial work requires an atomic plan. Each step needs a verify command, oracle source when behavior matters, expected scope, and stop conditions.
<!-- /shared-anchor:planning -->

<!-- shared-anchor:safety -->
Push, publish, deploy, destructive operations, and public release require explicit approval and fresh gates.
<!-- /shared-anchor:safety -->

<!-- shared-anchor:privacy -->
Never copy private auth, MCP config, history, cache, transcripts, usage logs, real PR data, or private paths into public artifacts.
<!-- /shared-anchor:privacy -->
<!-- END BDC -->
