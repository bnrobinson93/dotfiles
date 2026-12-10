---
name: matt-flow-design
description: Run the Matt workflow with Figma-assisted planning, browser screenshot QA, and user-level verify. Use when a task has a Figma design reference and the implemented UI must be visually checked before code review.
---

# Matt flow with design QA

Read `../matt-workflow/SKILL.md`, `~/.agents/skills/figma/SKILL.md`, and `~/.pi/agent/skills/simplify/SKILL.md` before starting. The existing Matt workflow is the baseline; this skill adds Figma evidence to the grill and a visual QA fix loop before `simplify`.

`$@` contains the effort name and, when available, a Figma file, frame, or layer URL. Exact node links, states, and viewports are useful but not required: discover them through Figma MCP when they are absent. Do not treat a file-level URL as a blocker.

## 1. Pin the work

Record the effort name and pre-work fixed point before dispatching a child. In a JJ repo, use `jj workspace root`, `jj status`, and the fixed point required by `matt-workflow`.

Completion criterion: the fixed point, effort, available Figma URL, requested UI scope, and target discovery requirements are explicit.

## 2. Add Figma evidence to the grill

Use Codex (running Luna) for this phase because its Figma MCP server is connected, while Pi has no configured Figma MCP server.

1. Create a temporary request file containing any supplied Figma links, the requested states and viewport sizes, and the request for a design brief. Tell the worker to follow `~/.agents/skills/figma/SKILL.md`, record selected node IDs, states, and dimensions in a second temporary file, and make no repository edits. Run `~/.pi/agent/scripts/design-task.sh` with that file.
2. Read the design brief and pass it to `grill-me-with-docs`: supplied and selected links/node IDs, states, viewport sizes, relevant tokens, existing component mappings, behavior, visual acceptance criteria, and screenshot observations. Treat Figma output as design evidence, not production code.
3. Start `grill-me-with-docs` in a fresh named session exactly as `matt-workflow` does. Include the design brief in its initial handoff. Relay one question at a time. If a question needs more Figma evidence, run another focused request through `~/.pi/agent/scripts/design-task.sh` before answering and add the decision to the routed docs.

If Codex or its Figma MCP server fails, stop with the command output. Do not silently fall back to guessed design values.

Completion criterion: the user has approved ready document paths, and those documents contain the Figma target, visual acceptance criteria, token and component decisions, responsive states, and any intentional deviations.

## 3. Implement normally

Run the existing `matt-workflow` implementation handoff with the approved documents, fixed point, acceptance criteria, exclusions, and design decisions. Use a fresh ephemeral `implement` context. Wait to run `simplify`, `verify`, and `code-review` until visual QA finishes.

Completion criterion: implementation and the repository's canonical checks are complete, with the changed routes or UI entry points identified for visual QA.

## 4. Run visual QA

Dispatch the `design-qa` agent ephemerally with `initialContext: "empty"`. Pass it the fixed point, approved document paths, supplied Figma links and/or selected node IDs, target states and viewports, changed UI scope, route or dev-server URL, and the design acceptance criteria. `design-qa` owns the browser preflight, workspace handoff, side-by-side Figma/browser screenshot comparison, and up to 3 visual fix passes through `~/.pi/agent/scripts/design-task.sh`.

The visual gate is a screenshot gate, not source inspection. Every requested state must be reached through normal user interaction and compared at matching dimensions. If `design-qa` returns `BLOCKED`, stop and surface the exact prerequisite to the user.

Completion criterion: `design-qa` returns `ALIGNED` with every requested state and viewport captured and compared, no material visual discrepancy remaining, and any unavoidable or intentional deviation named.

## 5. Simplify and gate

Run `simplify` over the final diff. If it edits the visual scope, rerun the affected screenshot comparisons once and repeat `simplify` until clean. Then run the repository's canonical checks. For interactive changes, include a focused test of the ordinary user gesture (such as pressing Enter to submit when that is the supported path).

Completion criterion: `simplify` and the repository's canonical checks pass with no unresolved visual or test failures.

## 6. Verify and review in parallel

Run `matt-workflow`'s parallel `verify` and `code-review` dispatch. Pass `verify` the route or dev-server URL and the browser state `design-qa` used so it reuses that Helium page (`design-qa` proved each state looks right; `verify` proves each acceptance criterion works, failure paths included). Pass `code-review` the original fixed point, approved spec paths, visual QA results, and intentional deviations. On `verify` `FAIL`, use `matt-workflow`'s single `implement` retry, then rerun `simplify`, canonical checks, and `verify` + `code-review`.

Return implementation verification, visual QA status and evidence, the `verify` result, the two review axes, any `Friction` notes, and every unresolved finding or blocker.
