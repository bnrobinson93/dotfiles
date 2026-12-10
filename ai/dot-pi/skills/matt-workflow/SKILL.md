---
name: matt-workflow
description: Run a Matt Pocock grill-with-docs, implement, user-level verify, and two-axis code-review flow with a clean context per phase.
---

# Matt workflow

Coordinate clean-context handoffs through `subagent`; use `initialContext: "empty"` whenever a child session is first created.

1. Pin the pre-work VCS fixed point and effort name.
2. Start `grill-me-with-docs` in a new named session such as `matt-grill-<effort>`. Relay its single question to the user, then continue the same child session with each answer. This phase completes only when it returns ready document paths and the user approves them.
3. Run `implement` ephemerally. Pass the approved document paths, fixed point, acceptance criteria, exclusions, and relevant user decisions. Do not clone parent history. Before implementation is complete, run the repository's canonical checks.
4. Run `simplify` over the diff. If it edits code, rerun the repository's canonical checks.
5. Dispatch `verify` and `code-review` together in one `subagent` call, both ephemeral with `initialContext: "empty"`. Pass `verify` the approved document paths, acceptance criteria, how a user reaches the feature, and the implementation workspace; never the implementation history. Pass `code-review` the same fixed point and spec paths; it performs Standards and Spec reviews in further fresh contexts.
   On `verify` `FAIL`, rerun `implement` once with the failures, run `simplify` and the canonical checks, then rerun `verify` and `code-review` together. A second `FAIL` or any `BLOCKED` stops the flow and goes to the user.
6. Return implementation verification, the `verify` result, the two review axes, and any `Friction` notes reported by subagents. Keep unresolved findings explicit.

Each phase learns only from repository state and its explicit handoff. Never reuse the grill session for implementation or review.
