---
description: Split a wide change into tickets and implement them in parallel jj workspaces, without a grill
argument-hint: "<change>"
---

Run this wide change without a grill: $@

1. Pin the fixed point: run `jj status` to snapshot the working copy, then record the revision from `jj log -r @`.
2. Write the spec and tickets yourself, in a directory from `mktemp -d`: a one-paragraph `spec.md`, and one `NN-<slug>.md` per ticket listing the files it owns, its done condition, the tickets blocking it, and `Status: open`. Dispatch `explore` first when you need the map of call sites, and have it save `notes.md` in that directory.
   Completion criterion: every file the change touches is owned by exactly one ticket, and every done condition is checkable by a command.
3. Show the user the tickets with their ownership and dependencies. Wait for approval.
4. Read `~/.agents/skills/implement-spec/SKILL.md` and run it on that directory, mapped onto this setup:
   - **Issue tracker**: the ticket files. Close a ticket by setting `Status: done`. Open no PR.
   - **Integration branch**: a bookmark named `<type>/<short-kebab-summary>` on a new change over the fixed point.
   - **Worktree and branch**: one jj workspace per ticket, `jj workspace add ../<repo>-ai<N> -r <bookmark>`; the `-ai<N>` suffix is what the shell's workspace git-env sync recognizes.
   - **Implementer subagent**: `implement`, dispatched through `subagent` in parallel, with the ticket path, spec path, and notes path.
   - **Merger**: in the default workspace, describe the ticket's finished change, `jj rebase -r <change> -d <bookmark>`, then move the bookmark onto it. Resolve conflicts with `jj resolve`, keeping both sides' intent.
   - **Exploration subagent**: `explore`, writing to the same notes directory.
   - **Cleanup**: `jj workspace forget <name>`, then delete its directory.
5. Return the bookmark, each ticket's result, and the code review findings. Pushing waits for the user.
