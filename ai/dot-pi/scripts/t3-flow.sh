#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf 'usage: t3-flow.sh pi|opencode EFFORT FIXED_POINT HANDOFF_FILE\n'
  printf '  Run implement, simplify, then verify and both review axes as T3 Code threads here.\n'
  printf '  Prints every reply. Exits 0 when verify passes.\n'
}

if [[ "${1:-}" == '-h' || "${1:-}" == '--help' ]]; then
  usage
  exit 0
fi
if [[ $# -ne 4 ]]; then
  usage >&2
  exit 2
fi

provider=$1 effort=$2 fixed_point=$3 handoff=$4
case "$provider" in
  pi) agents="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/agents" ;;
  opencode) agents="${XDG_CONFIG_HOME:-$HOME/.config}/opencode/agents" ;;
  *) usage >&2; exit 2 ;;
esac
[[ -f "$handoff" ]] || {
  printf 'handoff file not found: %s\n' "$handoff" >&2
  exit 2
}
root=$(jj workspace root 2>/dev/null || git rev-parse --show-toplevel)
replies=$(mktemp -d)
trap 'rm -rf "$replies"' EXIT

role() {
  awk 'fences >= 2 { print } /^---$/ { fences++ }' "$agents/$1.md"
}

model_of() {
  local model
  model=$(sed -n 's/^model: //p' "$agents/$1.md" | head -n 1)
  printf '%s\n' "${model%%#*}"
}

# A thread that asks something keeps its phase open until it is answered in T3 Code.
wait_for_answer() {
  local id=$1 result
  while result=$(t3 thread show "$id" --messages 1 --json); do
    case "$(jq -r '.thread.status' <<<"$result")" in
      completed)
        jq '{reply: .messages[-1].text}' <<<"$result"
        return
        ;;
      failed | cancelled | interrupted | rolled_back) break ;;
    esac
    sleep 15
  done
  return 1
}

# phase LABEL AGENT: runs the instructions on stdin with AGENT's model.
phase() {
  local label=$1 agent=$2 result id code=0
  result=$({
    cat
    printf '\n## Handoff\n\nWork in %s. The fixed point is %s. This is one phase of "%s"; ' "$root" "$fixed_point" "$effort"
    printf 'the other phases run in their own threads and share only the repository.\n\n'
    cat "$handoff"
  } | t3 thread start "$root" - --title "$effort: $label" --provider "$provider" \
    --model "$(model_of "$agent")" --wait --json) || code=$?
  id=$(jq -r '.threadId // empty' <<<"$result")
  if [[ $code -eq 2 && -n "$id" ]]; then
    code=0
    result=$(wait_for_answer "$id") || code=$?
  fi
  {
    printf '# %s (thread %s)\n\n' "$label" "${id:-not started}"
    jq -r '.reply // .error // "No reply."' <<<"$result"
    printf '\n'
  } >"$replies/$label"
  return "$code"
}

# Each axis is its own thread, so a review never depends on the provider's subagents.
review_axis() {
  role review-axis
  printf '\nYour axis is %s, and you are your own coordinator. Read `~/.agents/skills/code-review/SKILL.md`, gather this axis\x27s inputs from its steps 1 to 3, and apply the %s brief from step 4 yourself, without subagents. Skip the other axis.\n' "$1" "$1"
}

stop() {
  printf 'Stopped: %s\n' "$1"
  exit 1
}

# run_round SUFFIX [FAILED_VERIFY]: sets verdict.
run_round() {
  local suffix=$1 failed_verify=${2:-} pid code=0
  local -a pids

  {
    role implement
    if [[ -n "$failed_verify" ]]; then
      printf '\n## Fix these verification failures\n\n'
      cat "$failed_verify"
    fi
  } | phase "implement$suffix" implement || code=$?
  cat "$replies/implement$suffix"
  [[ $code -eq 0 ]] || stop "implement$suffix did not complete"

  printf '%s\n' "Run the \`simplify\` skill over the diff since the fixed point. If it edits code, rerun the repository's canonical checks. Leave committing to the user." |
    phase "simplify$suffix" implement || code=$?
  cat "$replies/simplify$suffix"
  [[ $code -eq 0 ]] || stop "simplify$suffix did not complete"

  {
    role verify
    printf '\nEnd your reply with exactly one line: `Verdict: PASS`, `Verdict: FAIL`, or `Verdict: BLOCKED`.\n'
  } | phase "verify$suffix" verify &
  pids=($!)
  review_axis Standards | phase "review-standards$suffix" review-axis &
  pids+=($!)
  review_axis Spec | phase "review-spec$suffix" review-axis &
  pids+=($!)
  for pid in "${pids[@]}"; do
    wait "$pid" || code=$?
  done
  cat "$replies/verify$suffix" "$replies/review-standards$suffix" "$replies/review-spec$suffix"
  [[ $code -eq 0 ]] || stop "verify$suffix or a review$suffix did not complete"

  verdict=$(sed -nE 's/^[*`]*Verdict: (PASS|FAIL|BLOCKED)[*`]*$/\1/p' "$replies/verify$suffix" | tail -n 1)
}

run_round ''
if [[ "$verdict" == FAIL ]]; then
  run_round '-2' "$replies/verify"
fi
[[ "$verdict" == PASS ]] || stop "verify returned ${verdict:-no verdict}"
printf 'Verify passed.\n'
