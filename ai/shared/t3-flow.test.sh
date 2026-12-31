#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$here/../../setup/nightly/check.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/pi/agents" "$tmp/repo"
for agent in implement verify review-axis; do
  printf -- '---\nmodel: anthropic/%s-model#high\n---\n%s role\n' "$agent" "$agent" >"$tmp/pi/agents/$agent.md"
done
printf 'handoff text\n' >"$tmp/handoff.md"
git -C "$tmp/repo" init -q

# Fake t3: logs each start as "title|provider|model", keeps its prompt, and gives the reply
# and exit code from "$FAKE/<label>" and "$FAKE/<label>.code".
cat >"$tmp/bin/t3" <<'FAKE_T3'
#!/usr/bin/env bash
if [[ $2 == show ]]; then
  jq -n '{thread: {status: "completed"}, messages: [{text: "answered"}]}'
  exit
fi
label=${6#*: }
cat >"$FAKE/$label.prompt"
printf '%s|%s|%s\n' "$6" "$8" "${10}" >>"$FAKE/log"
jq -n --arg id "id-$label" --arg reply "$(cat "$FAKE/$label" 2>/dev/null || echo done)" '{threadId: $id, reply: $reply}'
exit "$(cat "$FAKE/$label.code" 2>/dev/null || echo 0)"
FAKE_T3
chmod +x "$tmp/bin/t3"

flow() {
  local code=0
  : >"$FAKE/log"
  (cd "$tmp/repo" && PATH="$tmp/bin:$PATH" PI_CODING_AGENT_DIR="$tmp/pi" \
    "$here/../dot-pi/scripts/t3-flow.sh" pi eff base "$tmp/handoff.md") >"$FAKE/out" || code=$?
  printf '%s %s\n' "$code" "$(tail -n 1 "$FAKE/out")"
}
new_case() {
  export FAKE="$tmp/$1"
  mkdir "$FAKE"
}
labels() { cut -d'|' -f1 "$FAKE/log" | sed 's/^eff: //' | sort | tr '\n' ' '; }

new_case pass
printf 'ok\nVerdict: PASS\n' >"$FAKE/verify"
check "a passing verify ends the flow" "0 Verify passed." "$(flow)"
check "each phase runs once" "implement review-spec review-standards simplify verify " "$(labels)"
check "a phase uses its agent's model without the level" "eff: verify|pi|anthropic/verify-model" "$(grep verify "$FAKE/log")"
check "a phase gets its role and the handoff" $'implement role\nhandoff text' "$(grep -xE 'implement role|handoff text|model:.*' "$FAKE/implement.prompt")"

new_case retry
printf 'broken save\nVerdict: FAIL\n' >"$FAKE/verify"
printf 'Verdict: PASS\n' >"$FAKE/verify-2"
check "one failed verify is retried" "0 Verify passed." "$(flow)"
check "the retry reruns every phase" "implement implement-2 review-spec review-spec-2 review-standards review-standards-2 simplify simplify-2 verify verify-2 " "$(labels)"
check "the retry is told what failed" "broken save" "$(grep -x 'broken save' "$FAKE/implement-2.prompt")"

new_case fail-twice
printf 'Verdict: FAIL\n' | tee "$FAKE/verify" >"$FAKE/verify-2"
check "a second failure stops" "1 Stopped: verify returned FAIL" "$(flow)"

new_case blocked
printf 'Verdict: BLOCKED\n' >"$FAKE/verify"
check "blocked stops without a retry" "1 Stopped: verify returned BLOCKED" "$(flow)"

new_case no-verdict
check "a reply without a verdict is not a pass" "1 Stopped: verify returned no verdict" "$(flow)"

new_case broken
echo 1 >"$FAKE/implement.code"
check "a failed phase stops the flow" "1 Stopped: implement did not complete" "$(flow)"
check "nothing runs after a failed phase" "implement " "$(labels)"

new_case broken-review
printf 'Verdict: PASS\n' >"$FAKE/verify"
echo 1 >"$FAKE/review-spec.code"
check "a failed review is not a pass" "1 Stopped: verify or a review did not complete" "$(flow)"

new_case question
echo 2 >"$FAKE/implement.code"
printf 'Verdict: PASS\n' >"$FAKE/verify"
check "an answered question continues the flow" "0 Verify passed." "$(flow)"
check "the answered thread's reply is reported" "answered" "$(grep -x answered "$FAKE/out")"
