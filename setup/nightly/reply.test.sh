#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/reply.sh"

check() {
  if [ "$2" != "$3" ]; then
    printf 'FAIL %s\nwant:\n%s\ngot:\n%s\n' "$1" "$2" "$3"
    exit 1
  fi
  echo "ok   $1"
}

reply='Summary.

QUESTION: First?
Body one.
END QUESTION

    QUESTION: Second?
    Body two.
      - nested
PR NOTES:

## Summary
dropped
## Tested
ran it
## Decisions
did it'

check "notes keep only known sections" $'## Tested\nran it\n## Decisions\ndid it' \
  "$(printf '%s\n' "$reply" | reply_notes)"
check "notes survive a missing PR NOTES: line" $'## Tested\nran it' \
  "$(printf 'Done.\n## Tested\nran it\nQUESTION: Why?\nbody\n' | reply_notes)"
check "titles are found at any indentation" $'First?\nSecond?' \
  "$(printf '%s\n' "$reply" | reply_question_titles)"
check "a question body ends at END QUESTION" 'Body one.' \
  "$(printf '%s\n' "$reply" | reply_question_body 1)"
check "an unclosed, indented body ends at PR NOTES:" $'Body two.\n  - nested' \
  "$(printf '%s\n' "$reply" | reply_question_body 2)"
check "every bullet in the format yields a section" \
  "$(printf '%s\n' "$REPLY_FORMAT" | grep -c '^  - ')" "$(reply_sections | grep -c '^## ')"
