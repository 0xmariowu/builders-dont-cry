# PROJECT_GOAL

Use this optional file at a project root when a project needs a stable north star across sessions.

## current_phase

<one short sentence>

## exit_criteria

- <observable condition>
- <observable condition>

## out_of_scope

- <thing this project should not do now>
- <thing this project should not do now>

## owner_notes

- <constraints, deadlines, or preferences the agent should know>

## update_policy

The AI should read this file at `/idea`, `/plan`, `/execute`, `/verify`, and `/ship` entry points when present.

The AI must not edit this file automatically. If the user request conflicts with `current_phase`, `exit_criteria`, or `out_of_scope`, stop and ask the owner whether to update the goal or narrow the request.
