#!/usr/bin/env bash
set -euo pipefail
here=$(dirname "${BASH_SOURCE[0]}")
source "$here/reply.sh"
source "$here/questions.sh"
source "$here/check.sh"

GH_REPO=me/repo
pulls=https://github.com/me/repo/pull
threads=https://github.com/me/repo/discussions
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# PR 1 is merged, PR 2 was closed unmerged. Mutations are recorded in $tmp/sent.
gh() {
  case "$*" in
    *'discussions(first'*) [ -z "${outage:-}" ] && cat "$tmp/response" ;;
    "pr view $pulls/1 "*) echo MERGED ;;
    "pr view $pulls/2 "*) echo CLOSED ;;
    *closeDiscussion*) echo "close $4" >>"$tmp/sent" ;;
    *addDiscussionComment*) echo "link $4" >>"$tmp/sent" ;;
    *createDiscussion*) echo "ask ${10}" >>"$tmp/sent"; echo "$threads/99" ;;
    *) echo "unexpected gh call: $*" >&2; return 1 ;;
  esac
}

# thread NUMBER CLOSED [COMMENT...]
thread() {
  jq -n --arg n "$1" --argjson closed "$2" --arg url "$threads/$1" '{id: "D\($n)", title: "Q\($n)?",
    body: "Body.", url: $url, closed: $closed, category: {slug: "q-a"},
    comments: {nodes: [$ARGS.positional[] | {body: .}]}}' --args "${@:3}"
}

# load THREAD_JSON...
load() {
  : >"$tmp/sent"
  printf '%s\n' "$@" | jq -s '{data: {repository: {id: "R", discussionCategory: {id: "C"},
    discussions: {nodes: .}}}}' >"$tmp/response"
  questions_load >/dev/null
}
shown() { questions_for_review | sed -n 's/^### //p'; }

merged="$NIGHTLY_MARK acted on in $pulls/1; this closes once it merges."
rejected="$NIGHTLY_MARK acted on in $pulls/2; this closes once it merges."

load "$(thread 1 false)" "$(thread 2 true 'Do A.')" "$(thread 3 true)"
check "open and closed-with-answer threads show, declined ones do not" \
  $'Q1?\nQ2? (closed by Brad with his answer)' "$(shown)"

load "$(thread 1 false Yes. "$merged")" "$(thread 2 true Yes. "$merged")"
check "a merged PR finishes its threads" none "$(questions_for_review)"
check "only the thread still open gets closed" "close id=D1" "$(cat "$tmp/sent")"

load "$(thread 1 false Yes. "$rejected")" "$(thread 2 true Yes. "$rejected")"
check "an answer outlives a rejected PR" $'Q1?\nQ2? (closed by Brad with his answer)' "$(shown)"

load "$(thread 1 true)"
check "only a new question is asked" "- [New?]($threads/99)" \
  "$(printf 'QUESTION: Q1?\nold\nEND QUESTION\nQUESTION: New?\nbody\nEND QUESTION\n' | questions_ask 2>/dev/null)"
check "a declined question is not asked again" "ask title=New?" "$(cat "$tmp/sent")"

load "$(thread 1 false Yes.)" "$(thread 2 false Yes.)"
printf '## Decisions\n- %s/1: done\n## Not done\n- %s/2: waiting\n' "$threads" "$threads" |
  questions_link "$pulls/3" >/dev/null
check "only Decisions are marked acted on" "link id=D1" "$(cat "$tmp/sent")"

outage=1
check "an outage fails the load" failed "$(questions_load || echo failed)"
questions_load || true
check "an outage does not read as no questions" unavailable "$(questions_for_review | cut -d: -f1)"
check "nothing is asked during an outage" "" "$(printf 'QUESTION: New?\nbody\n' | questions_ask 2>/dev/null)"
