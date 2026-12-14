#!/usr/bin/env bash
# nightly-dotfiles.sh — unattended dotfiles upkeep, meant for cron on the always-on box.
#
#   1. jj sync                 (fetch + rebase the main checkout onto trunk; alert on conflicts)
#   2. mise install + upgrade  (land tools declared in mise/config.toml; move `latest` pins)
#   3. restart herdr           (picks up a new binary from step 2)
#   4. mise run stow           (redeploy symlinks from $DOTFILES; failures logged, not fatal)
#   5. verify Claude settings  (read-only; alerts if a hook/statusLine target is missing)
#   6. shell startup benchmark (fish vs zsh under hyperfine, fed into the review)
#   7. architecture scan       (/improve-codebase-architecture, read-only, fed into step 8)
#   8. claude -p               (review the tree in a throwaway workspace, make changes;
#                               Bash runs sandboxed, `live` tests the change for real)
#   9. jj git push + gh pr     (only when step 8 actually changed something; the PR body
#                               must follow the commit-and-pr skill plus a Why and a before/after)
#
# This script is tracked in the dotfiles repo (dot-local/bin/) and stowed to
# ~/.local/bin, which is on cron's PATH ahead of the system dirs. That means it can
# improve itself like any other file: a proposed edit to this script lands in the
# same PR as everything else, a human merges it, and the next run's `jj sync` pulls
# the new version in before re-executing — no unreviewed self-modification.
#
# The review runs in a disposable `jj workspace` so a dirty or behind main checkout
# never blocks it; the workspace is forgotten and deleted on exit. Opens at most one
# PR at a time: if an `ai/nightly-*` PR is already open, the review is skipped.
#
# Any hard failure opens a deduplicated GitHub issue (label: nightly-failure) so a
# broken run is visible without reading the log.
#
# Logs to ~/opt/log/nightly-dotfiles.log. Scratch prototypes the review builds to
# validate a tool/alignment suggestion live in ~/opt/nightly-scratch and are NOT
# cleaned up here — see the prototype skill note in the review prompt below.

set -uo pipefail

# Shims last: the names ahead of them must keep resolving to the same binary, and the
# review's --allowed-tools below assumes mise-managed hyperfine and shellcheck resolve.
export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:/home/linuxbrew/.linuxbrew/bin:$HOME/.local/share/mise/shims"
export GH_REPO="${GH_REPO:-bnrobinson93/dotfiles}"
# Cron skips the shell rc that exports this, and gh's keyring token is stale, so
# every gh call 401s without it.
[ -z "${GH_TOKEN:-}" ] && [ -f "$HOME/.config/gh/auth_token" ] && GH_TOKEN="$(cat "$HOME/.config/gh/auth_token")" && export GH_TOKEN
DOTFILES="${DOTFILES:-$HOME/.dotfiles}"
LOG_DIR="$HOME/opt/log"
LOG="$LOG_DIR/nightly-dotfiles.log"
LOCK="/tmp/nightly-dotfiles.lock"
WORKTREE="$HOME/opt/nightly-worktree"
WORKTREE_NAME="$(basename "$WORKTREE")"
SCRATCH="$HOME/opt/nightly-scratch"
BRANCH="ai/nightly-$(date +%Y-%m-%d-%H%M)"

# `nightly-dotfiles.sh live <cmd> [args]`: the review's way to run its change for real.
# Every stowed symlink on this box points into $DOTFILES, so pointing the main checkout at
# the review's commit makes the change live. Swaps back on exit; `jj edit` by commit id
# restores even an empty @ that jj abandoned when the checkout moved off it.
# WARN: keep this whole branch inside the `if` and ending in `exit`. The swap rewrites this
# very file; bash has already parsed the compound command, so it never reads the new bytes.
if [ "${1:-}" = live ]; then
  shift
  if [ -z "${NIGHTLY_REVIEW:-}" ] || flock -n "$LOCK" true; then
    echo "live: only the nightly review may swap the main checkout" >&2
    exit 2
  fi
  rev=$(cd "$WORKTREE" && jj log --no-graph -r @ -T commit_id) || exit 1
  cd "$DOTFILES" || exit 1
  prev=$(jj log --no-graph -r @ -T commit_id) || exit 1
  jj new "$rev" >/dev/null 2>&1 || { echo "live: could not check out $rev" >&2; exit 1; }
  trap 'jj edit "$prev" >/dev/null 2>&1 || echo "live: FAILED to restore $DOTFILES to $prev" >&2' EXIT
  "$@"
  exit
fi

mkdir -p "$LOG_DIR" "$SCRATCH"
exec >>"$LOG" 2>&1
echo "=== $(date -Is) start ==="

exec 9>"$LOCK"
flock -n 9 || { echo "another run holds the lock; exiting"; exit 0; }

cd "$DOTFILES" || exit 1

# One open issue per failure headline; a reopen or a second copy is just noise.
alert() {
  local title="nightly-dotfiles: $1"
  echo "ALERT: $title"
  command -v gh >/dev/null 2>&1 || return 0
  if [ -n "$(gh issue list --state open --search "$title in:title" --json number --jq '.[0].number' 2>/dev/null)" ]; then
    echo "issue already open; not filing another"
    return 0
  fi
  gh issue create --title "$title" --label nightly-failure --body \
    "$(printf 'Automated failure from nightly-dotfiles.sh on %s at %s.\n\nLast 40 log lines:\n\n```\n%s\n```\n' \
      "$(hostname)" "$(date -Is)" "$(tail -40 "$LOG")")" 2>&1 | tail -1
}

# Closes alert()'s issue once its check passes again, so an open issue is a live failure.
clear_alert() {
  local title="nightly-dotfiles: $1" number
  command -v gh >/dev/null 2>&1 || return 0
  number=$(gh issue list --state open --search "$title in:title" --json number --jq '.[0].number' 2>/dev/null)
  [ -n "$number" ] || return 0
  echo "CLEARED: $title"
  gh issue close "$number" --comment "The check passed again on $(hostname) at $(date -Is)." 2>&1 | tail -1
}

cleanup() {
  cd "$DOTFILES" || return
  if [ -e "$WORKTREE" ]; then
    jj workspace forget "$WORKTREE_NAME" 2>&1 | grep -v '^Hint:' || true
    rm -rf "$WORKTREE"
  fi
  echo "=== $(date -Is) done ==="
}
trap cleanup EXIT

echo "--- jj sync ---"
if ! jj sync 2>&1 | grep -v '^Hint:'; then
  alert "jj sync failed on the main checkout"
fi

# ai/ is stowed out of this working copy, so a conflicted SKILL.md or AGENTS.md reaches
# every agent on this box as raw conflict markers — the review passes below included.
# jj records a conflict in the commit and exits 0, so the sync above cannot see one;
# `resolve --list` is the inverted one, erroring when @ is clean.
conflict_alert="unresolved conflicts in the main checkout; stowed agent config is serving conflict markers"
if conflict_paths=$(jj resolve --list 2>/dev/null); then
  echo "$conflict_paths"
  alert "$conflict_alert"
else
  clear_alert "$conflict_alert"
fi

# Built-ins, not `mise run update`: that task shells out to topgrade, which comes from brew,
# so on a box without brew it exits 127 and nothing updates. Both are needed — `install`
# lands a tool whose pin is exact and missing, `upgrade` moves the `latest` pins.
echo "--- mise install ---"
if ! mise install -y 2>&1 | tail -20; then
  echo "mise install reported a failure (see above); continuing"
fi

echo "--- mise upgrade ---"
if ! mise upgrade -y 2>&1 | tail -20; then
  echo "mise upgrade reported a failure (see above); continuing"
fi

echo "--- restart herdr ---"
# cron has no session bus, so `systemctl --user` needs XDG_RUNTIME_DIR to reach the
# user manager. Scoped, not exported: without a user manager that directory is absent.
if ! XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" systemctl --user restart herdr 2>&1; then
  echo "herdr restart failed (see above); continuing"
fi

echo "--- mise run stow ---"
if ! mise run stow 2>&1 | grep -viE '^\s+(level|LINK|UNLINK|.* does not need|.* did not exist)' | tail -20; then
  echo "stow reported a failure (see above); continuing"
fi

echo "--- verify Claude settings ---"
settings_alert="Claude settings.json has a stale hook or statusLine entry"
if "$DOTFILES/update-skills.sh" --verify-claude-settings 2>&1; then
  clear_alert "$settings_alert"
else
  alert "$settings_alert"
fi

echo "--- shell startup benchmark ---"
# WARN: --warmup is load-bearing. Every mise upgrade above reshims, __cache_gen stamps
# against that directory, so each shell's first start regenerates every cached tool init.
bench_cmds=()
for bin in fish zsh; do
  if command -v "$bin" >/dev/null 2>&1; then
    bench_cmds+=("$bin -i -c exit")
  else
    echo "$bin: not installed"
  fi
done
BENCH_RESULTS="unavailable"
if [ ${#bench_cmds[@]} -gt 0 ] && command -v hyperfine >/dev/null 2>&1; then
  BENCH_RESULTS="$(hyperfine --warmup 3 -N --style basic "${bench_cmds[@]}" 2>&1)"
fi
echo "$BENCH_RESULTS"
bench_alert="shell startup benchmark unavailable (hyperfine or the shells missing)"
if [ "$BENCH_RESULTS" = unavailable ]; then
  alert "$bench_alert"
else
  clear_alert "$bench_alert"
fi

echo "--- questions ---"
# The review asks Brad in Discussions when a candidate needs his decision; open threads and
# his replies go into its prompt. The script posts as Brad too, so its own comments start
# with NIGHTLY_MARK and never read as answers. Brad may answer with "Close with comment",
# so a closed thread stays a question until the review marks it acted on.
QUESTION_CATEGORY="q-a"
NIGHTLY_MARK="🤖 nightly:"
fetch_questions() {
  gh api graphql -f owner="${GH_REPO%/*}" -f name="${GH_REPO#*/}" -f slug="$QUESTION_CATEGORY" -f query='
    query($owner: String!, $name: String!, $slug: String!) {
      repository(owner: $owner, name: $name) {
        id
        discussionCategory(slug: $slug) { id }
        discussions(first: 50, orderBy: {field: CREATED_AT, direction: DESC}) {
          nodes { id title body url closed category { slug } comments(first: 50) { nodes { body } } }
        }
      }
    }' 2>/dev/null |
    jq --arg slug "$QUESTION_CATEGORY" --arg mark "$NIGHTLY_MARK" '.data.repository | .discussions =
      [.discussions.nodes[] | select(.category.slug == $slug)
        | .replies = [.comments.nodes[].body | select(startswith($mark) | not)]
        | select((.closed | not) or all(.comments.nodes[]; .body | startswith($mark) | not))]'
}

# A thread the review acted on carries a marked comment linking the PR; close it once that merged.
fetch_questions | jq -r --arg mark "$NIGHTLY_MARK" '.discussions[] | select(.closed | not)
  | [.id, ([.comments.nodes[].body | select(startswith($mark))
            | capture("(?<u>https://github\\.com/[^ )]+/pull/[0-9]+)").u] | last // empty)] | @tsv' |
  while IFS=$'\t' read -r id pr_url; do
    [ -n "$pr_url" ] && [ "$(gh pr view "$pr_url" --json state --jq .state 2>/dev/null)" = MERGED ] || continue
    gh api graphql -f id="$id" --jq '"closed question: " + .data.closeDiscussion.discussion.url' -f query='
      mutation($id: ID!) { closeDiscussion(input: {discussionId: $id, reason: RESOLVED}) { discussion { url } } }'
  done

questions_json=$(fetch_questions)
# A thread Brad closed without replying is declined: it stays in questions_json so it is not
# asked again, but it is not a question for the review.
OPEN_QUESTIONS=$(printf '%s' "$questions_json" | jq -r '.discussions[]
  | select((.closed | not) or (.replies | length > 0))
  | "### \(.title)\(if .closed then " (closed by Brad with his answer)" else "" end)\n\(.url)\n\n\(.body)\n\nBrad'\''s replies:\n"
    + ([.replies[] | "- " + .] | if length == 0 then "none yet" else join("\n") end) + "\n"')
echo "${OPEN_QUESTIONS:-none open}" | grep '^### ' || true

open_pr=$(gh pr list --state open --json number,headRefName \
  --jq '[.[] | select(.headRefName | startswith("ai/nightly-"))] | first | .number' 2>/dev/null)
if [ -n "$open_pr" ] && [ "$open_pr" != "null" ]; then
  echo "PR #$open_pr from a previous night is still open; skipping review"
  exit 0
fi

if ! command -v claude >/dev/null 2>&1; then
  echo "claude not installed; skipping review"
  exit 0
fi

# Without these the sandbox turns itself off and every Bash call waits on an approval.
for dep in bwrap socat; do
  command -v "$dep" >/dev/null 2>&1 && continue
  alert "review sandbox needs $dep; skipping review"
  exit 0
done

echo "--- workspace ---"
rm -rf "$WORKTREE"
if ! jj workspace add "$WORKTREE" 2>&1 | grep -v '^Hint:'; then
  alert "could not create jj workspace"
  exit 1
fi
cd "$WORKTREE" || { alert "jj workspace vanished after creation"; exit 1; }

# mise/config.toml has a [tasks] block, which mise's trust model treats as
# unsafe (unlike a plain [tools] list), and jj workspaces don't get the
# trust-sharing that git worktrees do. Without this, every `mise` subcommand
# that isn't `run`/`install`/`exec`/`watch` (e.g. `mise config`, completion
# regeneration) fails with an untrusted-config error in this fresh workspace.
mise trust -y "$WORKTREE" || true

# Before the architecture scan, so it reads the same tree the review edits.
jj new 'trunk()' -m "ai: nightly dotfiles review" 2>&1 | grep -v '^Hint:'

echo "--- architecture review ---"
# /improve-codebase-architecture sets disable-model-invocation: true, so it must be
# invoked as a leading slash command in its own pass rather than via the Skill tool.
ARCH_REVIEW="$(claude -p \
  "/improve-codebase-architecture Run headless in this JJ workspace: use \`jj log\` instead of \`git log\`, skip writing or opening an HTML file, and stop before the interactive grilling loop. Return the ranked candidates in plain markdown, with the #1 / Top recommendation first and clearly marked. In place of the HTML visuals, give each candidate its before/after diagram as one fenced mermaid flowchart that GitHub can render." \
  --allowed-tools 'Read,Grep,Glob,Skill,Agent,Bash(jj log:*),Bash(rg:*),Bash(fd:*)' || true)"
if [ -z "$ARCH_REVIEW" ]; then
  ARCH_REVIEW="unavailable"
fi
echo "$ARCH_REVIEW"

echo "--- claude review ---"
# Bash runs sandboxed: writes land only in the workspace, scratch, the shared jj store, and
# caches. `live` runs unsandboxed because it
# moves the main checkout. The deny list binds the agent only; this script pushes and opens
# the PR itself.
REVIEW_SETTINGS="$SCRATCH/.review-settings.json"
cat >"$REVIEW_SETTINGS" <<JSON
{
  "sandbox": {
    "enabled": true,
    "autoAllowBashIfSandboxed": true,
    "allowUnsandboxedCommands": false,
    "excludedCommands": ["nightly-dotfiles.sh live *"],
    "filesystem": {
      "allowWrite": ["$WORKTREE", "$SCRATCH", "$DOTFILES/.jj/repo", "$HOME/.cache"]
    },
    "network": {
      "allowedDomains": ["github.com", "api.github.com", "*.githubusercontent.com", "mise-versions.jdx.dev"]
    }
  },
  "permissions": {
    "allow": ["Bash(nightly-dotfiles.sh live:*)"],
    "deny": [
      "Bash(jj git push:*)", "Bash(git push:*)", "Bash(jj workspace:*)",
      "Bash(gh pr create:*)", "Bash(gh pr merge:*)", "Bash(gh issue:*)", "Bash(gh api:*)",
      "Bash(systemctl:*)"
    ]
  }
}
JSON
REVIEW_INSTRUCTIONS=$(cat <<'PROMPT'
If you change anything, end your final reply with a line reading exactly `PR NOTES:`. A
separate pass writes the PR's summary from the diff; the script appends only these `##`
sections from your notes, so write no files for them, and anything else there is dropped:
  - `## Tested`: each `live` check you ran and what it printed.
  - `## Not tested`: what you could not check, and the commands Brad runs to check it by
    hand, with the output he should see.
  - `## Not done`: a candidate you chose not to land tonight, and why. Ask Brad nothing
    here: when it waits on his answer, name the question's title, which the PR links.
  - `## Machine notes`: something wrong with this box rather than the repo (a missing shim,
    a stale install), with the command that fixes it. Leave the box as you found it.
  - `## Architecture`, when you implement an architecture candidate: one line naming it
    and its rank, then its mermaid before/after from the review above, corrected to match
    what you actually built.
  - `## Migrating an existing machine`, described under restructuring below.
  - `## Decisions`: each answered question you acted on, as its discussion URL and one line
    on what you did.
Leave out a section that does not apply.

Asking Brad: when the best candidate hinges on a choice only Brad can make (keep or remove
a feature, a UX trade-off, a convention), ask rather than choose. Put this block before
`PR NOTES:`, or last if you changed nothing; the script posts it as a GitHub Discussion:

    QUESTION: <one-line title naming the decision>
    <the candidate in full as the architecture review gave it, diagram included, then the
    options, what each costs, and the one you recommend>
    END QUESTION

Ask each such choice in its own block, never one already open below, and then pick other
work that does not depend on the answers.

Testing for real: `nightly-dotfiles.sh live <cmd> [args]` points the main checkout, which
every stowed symlink on this box resolves into, at your working copy, runs the command, and
points it back. Edited files go live; a new file goes live only inside a directory stow
folded into one symlink. Run every change through it before you hand back: `live fish -i -c
'…'`, `live zsh -i -c '…'`, `live hyperfine …`. Give `live` a Bash call of its own, with
no `;`, `&&`, or pipe around it: only a bare call runs outside the sandbox, and a chained
one fails on a read-only `.jj/working_copy`. Each call swaps back when it exits, so a
check starts and finishes inside one call. For a check that needs a real terminal (a key
binding, a prompt, a picker), write a driver script to __SCRATCH__ that opens a pane with
`herdr pane split`, drives it with `herdr pane send-text` / `send-keys` / `wait-output`,
reads it with `herdr pane read`, and closes the pane; run it as `live bash <script>`.

How to choose what to implement:
  - An open question above that Brad has replied to is his decision: act on it before
    anything else. Leave the candidate behind an unanswered question alone.
  - Treat the #1 / Top recommendation from /improve-codebase-architecture above as the
    default best candidate to implement tonight.
  - Still check the lenses below and weigh what they surface against that top suggestion.
    Prefer the architecture recommendation unless a lens finds something more urgent or
    higher-leverage (a real bug, a startup regression, a broken config), or the
    architecture recommendation fails the conservative guardrails below.

Review the repo with these lenses:
  - bugs: shell quoting, unguarded commands, wrong paths, config that silently no-ops
  - cleanup: dead files, configs for tools no longer installed, duplicated settings
  - simplification: hand-rolled logic a tool already does, redundant layers of indirection
  - stale items: pinned versions long past, references to renamed or removed upstreams
  - visual bugs or hard-to-use tools and shortcuts; prefer ergonomics
  - performance: compare the benchmark above against the baseline noted in AGENTS.md's
    Shell startup section. Meaningful drift (not run-to-run noise) is worth investigating — a
    newly-sourced tool init, a completion path added to fish_complete_path without
    caching, a lazy-load pattern in dot-zshrc that stopped being lazy. Update the noted
    baseline in AGENTS.md only when you've also fixed or explained the drift, never just
    to make the number match.
  - fish/zsh alignment: this user drives fish day-to-day and keeps zsh maintained as a
    fallback, and prefers POSIX-compliant shell constructs where the two must share
    logic. Check that abbreviations/functions in fish/conf.d/03-abbreviations.fish and
    fish/functions/ have a matching alias or function in dot-zshrc (and vice versa) —
    flag drift, don't silently pick one side. Prefer expressing shared logic (an alias
    body, a small helper) in POSIX sh once and sourcing it from both, over maintaining
    two hand-written copies, when doing so doesn't fight either shell's idioms.
  - new tools: worth adopting, judged the way DevOps Toolbox (the YouTube channel) judges
    them — practical daily-driver CLI ergonomics, not novelty. Prefer tools that are
    already installed via mise or on the system over ones you'd need to add a curl|sh
    install step for.

Validating a tool or alignment idea: when a candidate is concrete enough to sanity-check
in a few lines but you're not confident enough to land it as a real diff, use the
prototype skill and write the throwaway test to __SCRATCH__ (a fixed scratch directory
that survives between nightly runs — NOT the repo, and NOT cleaned up automatically).
Name it with today's date and the question it answers, e.g.
__SCRATCH__/YYYY-MM-DD-fish-abbr-vs-zsh-alias.sh, so a human skimming that directory
later understands what it was for. A prototype exercises the shipped file through `live`,
never a pasted copy of its logic. If the prototype validates the idea, fold the real
change into this tree as a normal diff. If it doesn't, or you're validating something you
can't safely automate (installing an unseen binary), leave the idea out of the diff and
describe it plus what you tried in the PR body instead of silently dropping it.

Be conservative. This lands as a pull request that a human reviews, but it also lands on
machines that must keep booting: prefer a small number of changes you are confident in
over a broad sweep. Do not bump pinned versions you cannot verify, and do not add a
dependency without wiring up its config. If a machine-specific path or credential is
involved, leave it alone.

Restructuring (moving, renaming, splitting, or merging files, packages, or top-level
directories) is allowed when it earns its place. Every machine deploys this repo with GNU
Stow and picks the change up on its own `jj sync` and `mise run stow`, so a restructure
must deploy cleanly there with no manual step, or it needs a migration guide. Dry-run the
new tree with `stow -n -v2` and check these:
  - The ~/.config package runs `stow -v2 .` without -R, so a file moved or deleted there
    leaves a dangling symlink in ~/.config on every machine until someone removes it. The
    dot-local, zsh, and dot-ssh packages restow with -R, which prunes it.
  - A new top-level entry is stowed into ~/.config unless .stowrc ignores it.
  - A target that is a real file or directory on another machine makes stow refuse the
    whole package.
  - Paths that name the moved file elsewhere (scripts, mise tasks, update-skills.sh,
    other configs) move with it.

When any machine needs more than `jj sync` and `mise run stow` (this one included, since
tonight's earlier stow ran before your change), write the migration section of PR NOTES.
Give it three parts, each runnable as pasted:
  1. A check that shows whether a machine needs it, e.g. `ls -ld <old target>` and what
     the output looks like when it does.
  2. The commands, in order, guarded so a second run or an unaffected machine is a no-op.
     Move untracked local files out of the way rather than deleting them.
  3. What a finished machine looks like, e.g. `stow -n -v2 .` printing no conflicts or
     `jj st` showing no untracked files under the moved path.

If nothing meets that bar tonight, change nothing and say so. An empty night is a fine
outcome and is preferred over churn.

Before finalizing, invoke the simplify skill and apply it to every diff you are leaving behind.
It is a gate, not a judgment call, and its comments pass matters most: these nightly PRs keep
arriving full of comments that narrate the change instead of earning their place.
PROMPT
)

review_reply=$({
  printf '%s\n\n' \
    'You are doing an unattended nightly review of this dotfiles repository. Follow AGENTS.md. The working copy is a fresh commit on top of trunk; make your changes directly in the tree.'
  printf 'Shell startup benchmark measured with hyperfine just before this run:\n%s\n\n' "$BENCH_RESULTS"
  printf 'Architecture review from /improve-codebase-architecture (read-only pass just before this run):\n%s\n\n' "$ARCH_REVIEW"
  printf 'Open questions to Brad in GitHub Discussions, with his replies:\n%s\n\n' "${OPEN_QUESTIONS:-none}"
  printf '%s\n' "${REVIEW_INSTRUCTIONS//__SCRATCH__/$SCRATCH}"
} | NIGHTLY_REVIEW=1 claude -p --permission-mode acceptEdits \
  --settings "$REVIEW_SETTINGS" --add-dir "$SCRATCH" \
  --allowed-tools 'Read,Edit,Write,Grep,Glob,Skill,WebSearch,WebFetch')

echo "$review_reply"
# Only the named sections: the review tends to restate the summary the describe pass writes.
pr_notes=$(printf '%s\n' "$review_reply" | sed -E '0,/^[*_]*PR NOTES:[*_]*$/d' |
  awk '/^## /{ keep = /^## (Tested|Not tested|Not done|Machine notes|Architecture|Migrating an existing machine|Decisions)$/ } keep')

echo "--- ask ---"
asked=""
n=0
while IFS= read -r question_title; do
  n=$((n + 1))
  if printf '%s' "$questions_json" | jq -e --arg t "$question_title" 'any(.discussions[]; .title == $t)' >/dev/null; then
    echo "already open: $question_title"
    continue
  fi
  question_body=$(printf '%s\n' "$review_reply" | awk -v n="$n" '
    /^[*_]*QUESTION:/ { inside = (++seen == n); next } /^[*_]*END QUESTION[*_]*$/ { inside = 0 } inside')
  url=$(gh api graphql --jq .data.createDiscussion.discussion.url \
    -f repo="$(printf '%s' "$questions_json" | jq -r .id)" \
    -f category="$(printf '%s' "$questions_json" | jq -r .discussionCategory.id)" \
    -f title="$question_title" \
    -f body="$(printf '%s\n\n---\nAsked by nightly-dotfiles.sh on %s. Reply here: the next run reads every comment that does not start with `%s`.\n' \
      "$question_body" "$(hostname)" "$NIGHTLY_MARK")" \
    -f query='mutation($repo: ID!, $category: ID!, $title: String!, $body: String!) {
      createDiscussion(input: {repositoryId: $repo, categoryId: $category, title: $title, body: $body}) { discussion { url } } }')
  echo "asked: ${url:-FAILED} $question_title"
  [ -n "$url" ] && asked+="- [$question_title]($url)"$'\n'
done < <(printf '%s\n' "$review_reply" | sed -nE 's/^[*_]*QUESTION:[*_]* *//p')

if [ -z "$(jj diff --no-pager -s)" ]; then
  echo "no changes proposed; abandoning empty commit"
  jj abandon @ 2>&1 | grep -v '^Hint:'
  exit 0
fi

echo "--- changes ---"
jj diff --no-pager -s

echo "--- describe ---"
# Same skills `ghpr` feeds its model, loaded by name so the two stay one voice.
summary=$(jj diff --no-pager --git | head -c 60000 | claude -p \
  "Read this diff to a dotfiles repo and write its PR description for the owner, who has not
   read the diff. Output a Conventional Commits title under 60 chars starting with 'ai: ', a
   blank line, then the description. First load the commit-and-pr and writing-voice skills
   with the Skill tool; the title and description follow them.

   Open the description with the problem in plain words, then the fix, then short
   behavior-level bullets. Then add a '## Why' section (1-3 plain sentences naming the
   concrete failure, cost, or confusion this removes) and a '## Before / after' section
   showing the change in real terms: a fenced before/after (path order, resolved command,
   line count, startup time) or a fenced mermaid flowchart when the point is ordering or control flow. Use only
   facts visible in the diff or in the reviewer's notes below, which the PR carries after
   your description: take measurements from them rather than restating them, and if the
   gain is not demonstrable, say so instead of inventing one. No preamble.

   Reviewer's notes:
   ${pr_notes:-none}" --allowed-tools Skill 2>/dev/null)
if [ -z "$summary" ]; then
  summary="ai: nightly dotfiles review"
fi
jj describe -m "$summary" 2>&1 | grep -v '^Hint:'

echo "--- push ---"
jj bookmark create "$BRANCH" -r @ 2>&1 | grep -v '^Hint:'
if ! jj git push -b "$BRANCH" 2>&1 | grep -v '^Hint:'; then
  alert "jj git push failed for $BRANCH"
  exit 1
fi

echo "--- pr ---"
pr_out=$(gh pr create --head "$BRANCH" --base main \
  --title "$(printf '%s' "$summary" | head -1)" \
  --body "$(
    printf '%s\n\n' "$(printf '%s' "$summary" | tail -n +2)"
    [ -n "$pr_notes" ] && printf '%s\n\n' "$pr_notes"
    [ -n "$asked" ] && printf '## Asked\n%s\n' "$asked"
    printf -- '---\nOpened unattended by nightly-dotfiles.sh on %s; review before merging.\n' "$(hostname)"
  )" \
  2>&1 | tail -3)
echo "$pr_out"
pr_url=$(printf '%s\n' "$pr_out" | grep -oE 'https://github\.com/[^ ]+/pull/[0-9]+' | tail -1)

# Links each answered question to the PR; the next run after it merges closes the thread.
[ -n "$pr_url" ] && printf '%s\n' "$pr_notes" | grep -oE "https://github\.com/$GH_REPO/discussions/[0-9]+" | sort -u |
  while read -r url; do
    id=$(printf '%s' "$questions_json" | jq -r --arg u "$url" '.discussions[] | select(.url == $u) | .id')
    [ -n "$id" ] || continue
    gh api graphql -f id="$id" -f body="$NIGHTLY_MARK acted on in $pr_url; this closes once it merges." \
      --jq '"linked: " + .data.addDiscussionComment.comment.url' -f query='
      mutation($id: ID!, $body: String!) { addDiscussionComment(input: {discussionId: $id, body: $body}) { comment { url } } }'
  done
