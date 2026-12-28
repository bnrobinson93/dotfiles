---
name: matt-flow-design
description: Run the Matt workflow for frontend changes with optional Figma-assisted planning and browser screenshot QA before code review. Use for UI changes (with or without a Figma design reference) that must be visually and interactively checked in a browser.
---

# Matt flow with design QA

Read `../matt-workflow/SKILL.md` and `{{skills}}/simplify/SKILL.md` before starting (and `~/.agents/skills/figma/SKILL.md` only when a Figma URL is supplied). The existing Matt workflow is the baseline; this skill adds optional Figma evidence to the grill and replaces `verify` with a `design-qa` visual + interactive fix loop before `simplify` and two-axis code review.

The prompt supplies the effort name and, when available, a Figma file, frame, or layer URL. Exact node links, states, and viewports are useful but not required: discover them through Figma MCP when they are absent. Do not treat a file-level URL or an omitted Figma URL as a blocker.

## 1. Pin the work

Record the effort name and pre-work fixed point before dispatching a child. In a JJ repo, use `jj workspace root`, `jj status`, and the fixed point required by `matt-workflow`.

Completion criterion: the fixed point, effort, available Figma URL (or explicit "none"), requested UI scope, and target discovery requirements are explicit.

## 2. Add optional Figma evidence to the grill

{{#pi}}
1. If a Figma URL or node ID was supplied, use Codex (running Luna, since its Figma MCP server is connected) to gather a design brief: create a temporary request file containing the supplied Figma links, requested states, and viewport sizes; tell the worker to follow `~/.agents/skills/figma/SKILL.md`, record selected node IDs, states, and dimensions in a second temporary file, and make no repository edits; run `~/.pi/agent/scripts/design-task.sh` with that file. Treat Figma output as design evidence, not production code. If no Figma URL was supplied, skip Codex/Figma MCP and rely on the existing design system and any supplied reference screenshots.
2. Start `grill-me-with-docs` in a fresh named session exactly as `matt-workflow` does. Include the design brief (or "no Figma target") in its initial handoff. Relay one question at a time. If a question needs more Figma evidence, run another focused request through `~/.pi/agent/scripts/design-task.sh` before answering and add the decision to the routed docs.
{{/pi}}
{{#opencode}}
1. If a Figma URL or node ID was supplied, use OpenCode's native Figma MCP tools directly (following `~/.agents/skills/figma/SKILL.md`; fall back to Codex via `~/.pi/agent/scripts/design-task.sh` only when native Figma MCP is unavailable or fails) to gather a design brief: selected node IDs, states, dimensions, tokens, existing component mappings, behavior, visual acceptance criteria, and screenshot observations. Make no repository edits. Treat Figma output as design evidence, not production code. If no Figma URL was supplied, skip Figma MCP and rely on the existing design system and any supplied reference screenshots.
2. Start `grill-me-with-docs` in a fresh child session via `task`, exactly as `matt-workflow` does. Include the design brief (or "no Figma target") in its initial handoff. Relay one question at a time, resuming that same child session with each answer. If a question needs more Figma evidence, fetch it before answering and add the decision to the routed docs.
{{/opencode}}

{{#pi}}
If a Figma URL was supplied and Codex or its Figma MCP server fails, stop with the command output. Do not silently fall back to guessed design values.
{{/pi}}
{{#opencode}}
If a Figma URL was supplied and both native Figma MCP and the `design-task.sh` fallback fail, stop with the error output. Do not silently fall back to guessed design values.
{{/opencode}}

Completion criterion: the user has approved ready document paths, and those documents contain the Figma target (or "none"), visual acceptance criteria, token and component decisions, responsive states, and any intentional deviations.

## 3. Implement normally

Run the existing `matt-workflow` implementation handoff with the approved documents, fixed point, acceptance criteria, exclusions, and design decisions. Use a fresh {{#pi}}ephemeral `implement` context{{/pi}}{{#opencode}}`implement` child session{{/opencode}}. Wait to run `simplify` and `code-review` until visual QA finishes.

Completion criterion: implementation and the repository's canonical checks are complete, with the changed routes or UI entry points identified for visual QA.

## 4. Run visual QA

Dispatch the `design-qa` agent in a fresh {{#pi}}named session for the effort{{/pi}}{{#opencode}}child session via `task`{{/opencode}}. Pass it the fixed point, approved document paths, supplied Figma links and/or selected node IDs (or "none"), target states and viewports, changed UI scope, route or dev-server URL, and the design acceptance criteria. `design-qa` owns the browser preflight, workspace handoff, interactive + screenshot comparison, and up to 3 visual fix passes{{#pi}} through `~/.pi/agent/scripts/design-task.sh`{{/pi}}.

The visual gate is a screenshot gate, not source inspection. Every requested state must be reached through normal user interaction and compared at matching dimensions. If `design-qa` returns `BLOCKED`, stop and surface the exact prerequisite to the user.

Completion criterion: `design-qa` returns `ALIGNED` with every requested state and viewport captured and compared, no material visual discrepancy remaining, and any unavoidable or intentional deviation named.

## 5. Simplify and gate

Run `simplify` over the final diff. If `simplify` changes CSS, layout, or rendered markup, resume the existing {{#pi}}named `design-qa` session{{/pi}}{{#opencode}}`design-qa` child session (`sessionID`){{/opencode}} once to re-verify only the affected screenshots and repeat `simplify` until clean; skip the visual re-check for state-only or test-only edits. Then run the repository's canonical checks. For interactive changes, include a focused test of the ordinary user gesture (such as pressing Enter to submit when that is the supported path).

Completion criterion: `simplify` and the repository's canonical checks pass with no unresolved visual or test failures.

## 6. Two-axis code review

{{#pi}}
Run `matt-workflow`'s two-axis `code-review` (skip `verify` since `design-qa` already verified the UI interactively in a browser). Pass `code-review` the original fixed point, approved spec paths, visual QA results, and intentional deviations.
{{/pi}}
{{#opencode}}
Run `matt-workflow`'s two-axis `code-review` (`review-axis` Standards and `review-axis` Spec in parallel; skip `verify` since `design-qa` already verified the UI interactively in a browser). Pass the Spec `review-axis` child the approved spec paths, visual QA results, and intentional deviations alongside the diff command and commits, and pass the Standards `review-axis` child the repo standards sources and smell baseline.
{{/opencode}}

Return implementation verification, visual QA status and evidence, the two review axes, any `Friction` notes, and every unresolved finding or blocker.
