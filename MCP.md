---
scope: repo
applies_to:
  - /Users/daeyounglee/Projects/symphony
inherits_from: /Users/daeyounglee/Projects/MCP.md
owner: unassigned
status: active
last_reviewed: 2026-03-13
---

# symphony MCP

## Repo Role

Symphony depends on the portfolio MCP baseline for filesystem and Linear-backed
execution, but the repo does not define a verified repo-local MCP server in the tree.

## Local MCP Inventory

| Server | Purpose | Actual config location | Required or optional | Approval | Status |
| --- | --- | --- | --- | --- | --- |
| `filesystem`, `linear`, `github` | workspace setup, issue coordination, and repo inspection | portfolio registry plus client config | required | portfolio default | configured |
| repo-local server definitions | none verified in root repo tree | none | n/a | n/a | candidate |

## Known Limits

- `elixir/WORKFLOW.md` assumes Linear-backed orchestration, but client auth is external to this repo.
- No repo-local config file overrides the portfolio MCP baseline today.

## Failure Handling

- If Linear or filesystem access is missing, stop the execution flow and record the blocker in the issue or workpad.
