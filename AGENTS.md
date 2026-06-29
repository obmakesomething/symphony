---
scope: repo
applies_to:
  - .
owner: unassigned
status: active
last_reviewed: 2026-04-10
---

# symphony AGENTS

## Collaboration Contract

- Root collaboration contract: this file
- Root workflow contract: `WORKFLOW.md`
- Unattended runner contract: `RUNNER.md`
- Runtime-specific details remain under `elixir/`

## Read First

1. `README.md`
2. `SPEC.md`
3. `WORKFLOW.md`
4. `RUNNER.md` for unattended Linear execution
5. `elixir/WORKFLOW.md` only when working on the current Elixir reference runtime

## Source Of Truth Order

1. Product code and tests
2. `README.md` and `SPEC.md`
3. This file
4. `WORKFLOW.md`
5. `RUNNER.md`
6. Runtime-local docs under `elixir/`

## Validation Entry Points

- `cd elixir && mix test`
- `cd elixir && mix lint`
- `cd elixir && mix build`

## Hard Constraints

- Keep root governance separate from runtime-specific runner behavior.
- Use `elixir/WORKFLOW.md` as the detailed runtime appendix until that content is
  fully migrated.
- Keep repo-local operational skills under `.codex/skills` or centralized canonicals,
  not in this file.

## GitNexus Required Checks

- Use the smallest relevant GitNexus query or impact check before shared-logic or
  schema work.
- Canonical reusable guidance lives at
  `/Users/daeyounglee/Projects/Workspace/codex-infra/agent-infra/skills/gitnexus-required-checks/SKILL.md`.

## Escalation

- Missing Elixir toolchain or deps block validation
- Workflow changes that alter unattended execution policy without a linked decision
  record
- Requests that target a non-Elixir runtime without corresponding root-doc updates
