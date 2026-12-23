#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$here/../../setup/nightly/check.sh"

render() {
  local harness=$1 file=$2
  shift 2
  awk -v harness="$harness" -v skills="/$harness-skills" "$@" -f "$here/render.awk" "$file"
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat >"$tmp/agent.md" <<'AGENT'
---
description: d
model: base
thinking: low
{{#pi}}
name: agent
{{/pi}}
{{#opencode}}
mode: subagent
{{/opencode}}
---
Read {{skills}}/a and {{skills}}/b {{#pi}}through `subagent`{{/pi}}{{#opencode}}via `task`{{/opencode}}.
model: body text
AGENT

check "pi keeps its own sections" \
  $'---\ndescription: d\nmodel: base\nthinking: low\nname: agent\n---\nRead /pi-skills/a and /pi-skills/b through `subagent`.\nmodel: body text' \
  "$(render pi "$tmp/agent.md")"
check "opencode keeps its own sections and joins the level to the model" \
  $'---\ndescription: d\nmodel: base#low\nmode: subagent\n---\nRead /opencode-skills/a and /opencode-skills/b via `task`.\nmodel: body text' \
  "$(render opencode "$tmp/agent.md")"

models() { render "$@" | sed -n '3,4p' | grep -E '^(model|thinking):'; }
check "pi takes a model override" $'model: new\nthinking: high' "$(models pi "$tmp/agent.md" -v model=new -v thinking=high)"
check "pi keeps its level when the override has none" $'model: new\nthinking: low' "$(models pi "$tmp/agent.md" -v model=new)"
check "opencode takes a model override" "model: new#high" "$(models opencode "$tmp/agent.md" -v model=new -v thinking=high)"
check "opencode drops the level when the override has none" "model: new" "$(models opencode "$tmp/agent.md" -v model=new)"

while IFS= read -r file; do
  name=${file#"$here/"}
  for harness in pi opencode; do
    render "$harness" "$file" >"$tmp/out"
    check "$name leaves no markers for $harness" "" "$(grep -F '{{' "$tmp/out" || true)"
  done
  check "$name hard-codes no skills directory or home" "" \
    "$(grep -E '~/\.pi/agent/skills|~/\.config/opencode/skills|/Users/|/home/' "$file" || true)"
  case "$name" in
    agents/*)
      check "$name is named after its file" "name: $(basename "$name" .md)" "$(render pi "$file" | grep '^name: ')"
      check "$name sets an OpenCode model and level" 1 "$(render opencode "$file" | grep -cE '^model: [^#]+#[a-z]+$')"
      ;;
  esac
done < <(find "$here/agents" "$here/skills" -name '*.md' | sort)
