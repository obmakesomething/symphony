---
scope: repo
applies_to:
  - .
owner: unassigned
status: active
last_reviewed: 2026-04-10
runtime_entrypoint: elixir/WORKFLOW.md
---

# symphony Runner

## Trigger Source

- Linear-driven unattended execution for the Elixir reference implementation

## Workspace Bootstrap

- Workspace root: `~/code/symphony-workspaces`
- Clone source: `https://github.com/openai/symphony`
- Preferred bootstrap: `cd elixir && mise trust && mise exec -- mix deps.get`
- Preferred cleanup: `cd elixir && mise exec -- mix workspace.before_remove`

## Execution Entry Point

- Codex command:
  `codex --config shell_environment_policy.inherit=all --config model_reasoning_effort=xhigh --model gpt-5.3-codex app-server`
- Approval policy: `never`
- Thread sandbox: `workspace-write`
- Max concurrent agents: `10`

## Issue And State Mapping

- `Todo` -> move to `In Progress`, then bootstrap the workpad
- `In Progress` -> active implementation
- `Human Review` -> waiting on human approval
- `Merging` -> use the `land` skill flow
- `Rework` -> reviewer feedback implementation loop
- `Done` -> terminal

## Evidence Rules

- Maintain one persistent `## Codex Workpad` comment per issue
- Record pull/sync evidence before edits
- Resolve actionable PR comments before returning to review
- Keep validation and acceptance criteria current in the workpad

## Detailed Runtime Appendix

The full Elixir-specific runner procedure remains in `elixir/WORKFLOW.md` for now.
Treat that file as the runtime appendix, not the root workflow contract.
