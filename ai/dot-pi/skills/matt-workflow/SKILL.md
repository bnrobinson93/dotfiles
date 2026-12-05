---
name: matt-workflow
description: Run a Matt Pocock grill-with-docs, implement, user-level verify, and two-axis code-review flow with a clean context per phase.
---

# Matt workflow

Coordinate four explicit handoffs through `subagent`; use `initialContext: "empty"` whenever a child session is first created.

1. Pin the pre-work VCS fixed point and effort name.
2. Start `grill-me-with-docs` in a new named session such as `matt-grill-<effort>`. Relay its single question to the user, then continue the same child session with each answer. This phase completes only when it returns ready document paths and the user approves them.
3. Run `implement` ephemerally. Pass the approved document paths, fixed point, acceptance criteria, exclusions, and relevant user decisions. Do not clone parent history. Before implementation is complete, run the repository's canonical checks. For Data Harbor, the gate is `make web-test` (one-shot frontend lint, typecheck, and tests) plus the documented `pnpm --dir web build`.
4. Run `verify` ephemerally. Pass the approved document paths, acceptance criteria, how a user reaches the feature, and the implementation workspace; never the implementation history. On `FAIL`, rerun `implement` once with the failures, then `verify` again. A second `FAIL` or any `BLOCKED` stops the flow and goes to the user.
5. Run `code-review` ephemerally. Pass the same fixed point and spec paths. It performs Standards and Spec reviews in further fresh contexts.
6. Return implementation verification, the `verify` result, and the two review axes. Keep unresolved findings explicit.

Each phase learns only from repository state and its explicit handoff. Never reuse the grill session for implementation or review.
