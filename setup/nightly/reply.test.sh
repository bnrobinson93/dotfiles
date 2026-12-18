#!/usr/bin/env bash
set -euo pipefail
here=$(dirname "${BASH_SOURCE[0]}")
source "$here/reply.sh"
source "$here/check.sh"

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
