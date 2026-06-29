---
scope: repo
applies_to:
  - /Users/daeyounglee/Projects/symphony
inherits_from: /Users/daeyounglee/Projects/SKILLS.md
owner: unassigned
status: active
last_reviewed: 2026-03-13
---

# symphony Skills

| Skill name | Intent | Scope | Inputs | Outputs | Triggers | Owner role | Required tools/MCP | Native definition path | Limitations / failure modes | Example use | Status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `linear` | interact with Linear from repo-local workflows | repo execution issues | issue identifier, state, workpad content | issue/comment updates | runner-driven task execution | coordinator | Linear MCP | `/Users/daeyounglee/Projects/symphony/.codex/skills/linear/SKILL.md` | requires working Linear auth | update a Symphony-owned Linear issue | verified |
| `pull`, `push`, `commit`, `land`, `debug` | repo-local execution and landing helpers | repo execution flow | branch state, validation evidence | synced branch or landed change | implementation or merge flow | worker | git, repo toolchain | `/Users/daeyounglee/Projects/symphony/.codex/skills/*/SKILL.md` | workflow-specific, not general portfolio policy | sync and land a Symphony change | verified |
