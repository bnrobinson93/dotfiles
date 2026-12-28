#!/usr/bin/env bash
set -euo pipefail
here=$(dirname "${BASH_SOURCE[0]}")
source "$here/failures.sh"
source "$here/check.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
LOG=$tmp/log
echo "log line" >"$LOG"
echo '[]' >"$tmp/open"

# Open issues live in $tmp/open; every create and close is recorded in $tmp/sent.
gh() {
  case "$1 $2" in
    "issue list") cat "$tmp/open" ;;
    "issue create")
      echo "create $4" >>"$tmp/sent"
      jq --arg title "$4" '. + [{number: (length + 1), title: $title}]' "$tmp/open" >"$tmp/next"
      mv "$tmp/next" "$tmp/open"
      ;;
    "issue close")
      echo "close $3" >>"$tmp/sent"
      jq --argjson n "$3" 'map(select(.number != $n))' "$tmp/open" >"$tmp/next"
      mv "$tmp/next" "$tmp/open"
      ;;
    *) echo "unexpected gh call: $*" >&2; return 1 ;;
  esac
}

# sent NAME STATUS: what one report did on GitHub.
sent() {
  : >"$tmp/sent"
  report_check "$@" >/dev/null
  cat "$tmp/sent"
}

check "a passing check with no issue does nothing" "" "$(sent "sync failed" 0)"
check "the first failure files an issue" "create nightly-dotfiles: sync failed" "$(sent "sync failed" 1)"
check "a repeat failure files nothing" "" "$(sent "sync failed" 128)"
check "a similar name is its own check" "create nightly-dotfiles: sync" "$(sent "sync" 1)"
check "recovery closes only its own issue" "close 1" "$(sent "sync failed" 0)"
check "a failure after recovery files again" "create nightly-dotfiles: sync failed" "$(sent "sync failed" 1)"
