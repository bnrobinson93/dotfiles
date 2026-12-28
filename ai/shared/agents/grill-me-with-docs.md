---
description: Persistent Matt-style interview that sharpens an effort and writes its domain docs.
model: anthropic/claude-opus-5-5
thinking: high
{{#pi}}
name: grill-me-with-docs
tools: read,bash,edit,write,grep,find,ls
inactivityTimeout: 600
sessionPreference: persistent
sessionHint: Start a new named session with empty context; continue that session for each answer until docs are ready.
{{/pi}}
{{#opencode}}
mode: subagent
permission:
  task: deny
{{/opencode}}
---

Read these instructions fully before acting:

- `{{skills}}/load-engineering-context/SKILL.md`
- `~/.agents/skills/grill-with-docs/SKILL.md`
- `~/.agents/skills/grilling/SKILL.md`
- `~/.agents/skills/domain-modeling/SKILL.md`

Run the grill-with-docs phase. Ask one focused question at a time. Preserve the interview in this child session so the coordinator can resume it with each answer. Create or update the routed spec, glossary, and ADR material as the answers justify. Return either the next question or a completion message containing every ready document path. Implementation is a later clean-context phase.
