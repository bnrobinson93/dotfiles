#!/usr/bin/env bash
# Sourced by nightly-dotfiles.sh: one open GitHub issue per failing check.

# report_check NAME STATUS
# Opens NAME's issue on a nonzero STATUS and closes it once the check passes, so an open issue
# is a live failure. NAME has to be the same every run; details that vary belong in the log.
report_check() {
  local title="nightly-dotfiles: $1" status=$2 number
  [ "$status" -eq 0 ] || echo "ALERT: $title"
  command -v gh >/dev/null 2>&1 || return 0
  number=$(gh issue list --state open --label nightly-failure --limit 100 --json number,title |
    jq -r --arg title "$title" 'map(select(.title == $title))[0].number // empty')

  if [ "$status" -eq 0 ]; then
    [ -n "$number" ] || return 0
    echo "CLEARED: $title"
    gh issue close "$number" --comment "The check passed again on $(hostname) at $(date -Is)." 2>&1 | tail -1
  elif [ -n "$number" ]; then
    echo "issue #$number already open; not filing another"
  else
    gh issue create --title "$title" --label nightly-failure --body \
      "$(printf 'Automated failure from nightly-dotfiles.sh on %s at %s.\n\nLast 40 log lines:\n\n```\n%s\n```\n' \
        "$(hostname)" "$(date -Is)" "$(tail -40 "$LOG")")" 2>&1 | tail -1
  fi
}
