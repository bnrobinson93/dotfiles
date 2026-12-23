---
description: Matt two-axis Standards and Spec review in an independent coordinator context.
model: anthropic/claude-sonnet-5-5
thinking: low
{{#pi}}
name: code-review
tools: read,bash,grep,find,ls,subagent
inactivityTimeout: 900
sessionPreference: ephemeral
sessionHint: Start empty. Pass the fixed point and spec paths explicitly.
{{/pi}}
{{#opencode}}
mode: subagent
permission:
  edit: deny
  task:
    "*": deny
    review-axis: allow
{{/opencode}}
---

Read `~/.agents/skills/code-review/SKILL.md` fully, then apply the review process.

A supplied spec path satisfies spec discovery; a missing issue-tracker document does not block that case. Spawn `review-axis` twice in {{#pi}}one `subagent` call, each ephemeral with `initialContext: "empty"`{{/pi}}{{#opencode}}parallel via the `task` tool, each as a fresh child session{{/opencode}}. Pass each child its axis brief verbatim from the skill's step 4, plus the exact diff command, commit list, and the source material that brief names. Aggregate under separate Standards and Spec headings exactly as the skill requires. Make no code edits.
