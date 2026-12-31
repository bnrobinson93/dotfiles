---
name: t3-workflow
description: Run the Matt workflow inside T3 Code, with each phase as its own T3 thread instead of a subagent. Use when the user asks for the T3 workflow or wants to follow the phases as T3 chats.
---

# T3 workflow

`~/.pi/agent/scripts/t3-flow.sh` owns the phases after the grill: their order, their models, and the one retry when `verify` fails. Your part is the grill, the handoff file, and the report.

1. Pin the pre-work VCS fixed point and a short effort name.
2. Read `{{skills}}/../agents/grill-me-with-docs.md` and run that interview here, in this chat, one question at a time. This step completes only when every document is ready and the user approves them.
3. Write the handoff to a file from `mktemp`: the approved document paths, acceptance criteria, exclusions, relevant user decisions, and how a user reaches the feature. Every phase thread receives this file and nothing else from this chat.
4. Tell the user the phases are starting as T3 threads titled `<effort>: <phase>`, and that a thread waiting on an approval or question holds the flow until they answer it there. Then run this from the implementation workspace, in the foreground, with a {{#pi}}timeout of at least four hours if you set one{{/pi}}{{#opencode}}`timeout` of 14400000{{/opencode}}:

   ```bash
   ~/.pi/agent/scripts/t3-flow.sh {{#pi}}pi{{/pi}}{{#opencode}}opencode{{/opencode}} "<effort>" "<fixed point>" "<handoff file>"
   ```

5. Report the implementation verification, the `verify` result, the two review axes, any `Friction` notes, and the thread ID of each phase. Keep unresolved findings explicit. When the script stops early, report its `Stopped:` line and leave the next move to the user.
