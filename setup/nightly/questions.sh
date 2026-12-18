#!/usr/bin/env bash
# Sourced by nightly-dotfiles.sh after reply.sh: the GitHub Discussions the review asks Brad
# in, from asked to closed.
#
# A thread is finished once the PR that acted on it merges. Until then Brad's reply stands,
# even in a thread he closed himself ("Close with comment") or one whose PR was rejected.
# A thread he closed without replying is declined: never shown, never asked again.

QUESTION_CATEGORY="q-a"
# The script posts as Brad, so this prefix is all that tells its comments from his answers.
NIGHTLY_MARK="🤖 nightly:"
questions_json=""

# Closes finished threads and loads the rest; fails, leaving none loaded, if GitHub does.
questions_load() {
  local response threads acted_on id closed pr_url state finished=()
  questions_json=""
  response=$(gh api graphql -f owner="${GH_REPO%/*}" -f name="${GH_REPO#*/}" -f slug="$QUESTION_CATEGORY" -f query='
    query($owner: String!, $name: String!, $slug: String!) {
      repository(owner: $owner, name: $name) {
        id
        discussionCategory(slug: $slug) { id }
        discussions(first: 50, orderBy: {field: CREATED_AT, direction: DESC}) {
          nodes { id title body url closed category { slug } comments(first: 50) { nodes { body } } }
        }
      }
    }') || return 1
  # The capture regex is a PR URL: everything up to a space or ")", then /pull/<number>.
  threads=$(jq --arg slug "$QUESTION_CATEGORY" --arg mark "$NIGHTLY_MARK" '.data.repository
    | .discussions = [.discussions.nodes[] | select(.category.slug == $slug)
        | [.comments.nodes[].body] as $comments
        | {id, title, body, url, closed,
           replies: [$comments[] | select(startswith($mark) | not)],
           pr: ([$comments[] | select(startswith($mark))
                 | capture("(?<url>https://github\\.com/[^ )]+/pull/[0-9]+)").url] | last)}]' <<<"$response") || return 1
  acted_on=$(jq -r '.discussions[] | select(.pr) | [.id, .closed, .pr] | @tsv' <<<"$threads") || return 1

  while IFS=$'\t' read -r id closed pr_url; do
    [ -n "$id" ] || continue
    state=$(gh pr view "$pr_url" --json state --jq .state) || return 1
    [ "$state" = MERGED ] || continue
    finished+=("$id")
    [ "$closed" = true ] && continue
    gh api graphql -f id="$id" --jq '"closed question: " + .data.closeDiscussion.discussion.url' -f query='
      mutation($id: ID!) { closeDiscussion(input: {discussionId: $id, reason: RESOLVED}) { discussion { url } } }'
  done <<<"$acted_on"

  questions_json=$(jq '.discussions |= map(select(.id | IN($ARGS.positional[]) | not))' \
    --args "${finished[@]}" <<<"$threads")
}

# The loaded threads as the review prompt shows them.
questions_for_review() {
  if [ -z "$questions_json" ]; then
    echo "unavailable: GitHub could not be read, so earlier questions and replies are unknown. Ask nothing tonight."
    return
  fi
  jq -r '[.discussions[] | select((.closed | not) or (.replies | length > 0))
    | "### \(.title)\(if .closed then " (closed by Brad with his answer)" else "" end)\n\(.url)\n\n\(.body)\n\nBrad'\''s replies:\n"
      + (if .replies == [] then "none yet" else .replies | map("- " + .) | join("\n") end) + "\n"]
    | if . == [] then "none" else join("\n") end' <<<"$questions_json"
}

# Reads the review's reply, posts each new question, and prints a markdown link per thread.
questions_ask() {
  local reply title body url n=0
  reply=$(cat)
  while IFS= read -r title; do
    n=$((n + 1))
    if [ -z "$questions_json" ]; then
      echo "not asked, threads unavailable: $title" >&2
      continue
    fi
    if jq -e --arg title "$title" 'any(.discussions[]; .title == $title)' <<<"$questions_json" >/dev/null; then
      echo "already open: $title" >&2
      continue
    fi
    body=$(reply_question_body "$n" <<<"$reply")
    url=$(gh api graphql --jq .data.createDiscussion.discussion.url \
      -f repo="$(jq -r .id <<<"$questions_json")" \
      -f category="$(jq -r .discussionCategory.id <<<"$questions_json")" \
      -f title="$title" \
      -f body="$(printf '%s\n\n---\nAsked by nightly-dotfiles.sh on %s. Reply here: the next run reads every comment that does not start with `%s`.\n' \
        "$body" "$(hostname)" "$NIGHTLY_MARK")" \
      -f query='mutation($repo: ID!, $category: ID!, $title: String!, $body: String!) {
        createDiscussion(input: {repositoryId: $repo, categoryId: $category, title: $title, body: $body}) { discussion { url } } }') || url=""
    echo "asked: ${url:-FAILED} $title" >&2
    [ -z "$url" ] || printf -- '- [%s](%s)\n' "$title" "$url"
  done < <(reply_question_titles <<<"$reply")
}

# questions_link PR_URL
# Reads the PR notes and marks each question under "## Decisions" as acted on in that PR.
questions_link() {
  local pr_url=$1 url id
  [ -n "$questions_json" ] || return 0
  reply_section "## Decisions" | grep -oE "https://github\.com/$GH_REPO/discussions/[0-9]+" | sort -u |
    while IFS= read -r url; do
      id=$(jq -r --arg url "$url" '.discussions[] | select(.url == $url) | .id' <<<"$questions_json")
      [ -n "$id" ] || continue
      gh api graphql -f id="$id" -f body="$NIGHTLY_MARK acted on in $pr_url; this closes once it merges." \
        --jq '"linked: " + .data.addDiscussionComment.comment.url' -f query='
        mutation($id: ID!, $body: String!) { addDiscussionComment(input: {discussionId: $id, body: $body}) { comment { url } } }'
    done
}
