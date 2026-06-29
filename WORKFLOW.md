---
scope: repo
applies_to:
  - /Users/daeyounglee/Projects/symphony
inherits_from: /Users/daeyounglee/Projects/WORKFLOW.md
owner: unassigned
status: active
last_reviewed: 2026-03-13
---

# symphony Workflow

## Objective

Define the root collaboration contract for the Symphony repo while treating
`elixir/WORKFLOW.md` as the current runner entrypoint for the reference implementation.

## Entry Points / Triggers

- reference implementation changes under `elixir/`
- Linear/Symphony execution model changes
- repo governance normalization

## Inputs / Dependencies

- `AGENTS.md`
- `README.md`, `SPEC.md`
- `elixir/WORKFLOW.md`
- repo-local operational skills under `.codex/skills`

## Standard Flow

1. Read root docs for repo intent.
2. Work inside the relevant runtime surface, currently `elixir/`.
3. Use `elixir/WORKFLOW.md` only for runner-entrypoint behavior.
4. Validate with Elixir build, lint, and test commands.
5. Persist state in files or Linear, not chat only.

## Done When

- Root docs distinguish repo intent from runtime entrypoint behavior.
- Validation commands for `elixir/` are explicit.
- Handoff identifies whether the next owner should touch root docs or the reference implementation.

## Validation Commands

```bash
cd elixir && mix test
cd elixir && mix lint
cd elixir && mix build
```

## Terminal States

- `planned`, `in_progress`, `needs_review`, `blocked`, `succeeded`, `failed_retryable`, `failed_human_needed`, `cancelled`

## Rollback / Recovery

- Revert only the touched root doc or `elixir/` path.
- Keep runner-workflow changes separate from product/spec changes whenever possible.

## Escalation / Human-Needed Cases

- runtime is not the Elixir reference implementation
- missing Elixir toolchain or deps block validation
- workflow changes would alter unattended execution policy without a linked decision record
