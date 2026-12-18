#!/usr/bin/env bash
# Sourced by nightly-dotfiles.sh: the reply format its review prompt asks for, and the
# parsers that read that reply back.

# WARN: reply_notes takes its section list from the "  - `## Name`" bullets in this text; a
# bullet in another shape is dropped from the PR.
REPLY_FORMAT=$(cat <<'FORMAT'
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
FORMAT
)

reply_sections() {
  printf '%s\n' "$REPLY_FORMAT" | sed -nE 's/^  - `(## [^`]+)`.*/\1/p'
}

# Without a PR NOTES: line, known sections anywhere in the reply still count.
reply_notes() {
  awk -v sections="|$(reply_sections | paste -sd '|' -)|" '
    /^ *[*_]*PR NOTES:[*_]* *$/ { notes = ""; keep = 0; next }
    /^ *[*_]*QUESTION:/ { keep = 0 }
    /^## / { keep = index(sections, "|" $0 "|") }
    keep { notes = notes $0 "\n" }
    END { printf "%s", notes }'
}

# reply_section HEADING
reply_section() {
  awk -v heading="$1" '/^## / { keep = ($0 == heading); next } keep'
}

reply_question_titles() {
  sed -nE 's/^ *[*_]*QUESTION:[*_]* *//p'
}

# reply_question_body N
# Strips the QUESTION: line's own indentation, which GitHub would render as a code block.
reply_question_body() {
  awk -v n="$1" '
    /^ *[*_]*QUESTION:/ { inside = (++seen == n); match($0, /^ */); indent = RLENGTH; next }
    /^ *[*_]*(END QUESTION|PR NOTES:)[*_]* *$/ { inside = 0 }
    inside { match($0, /^ */); print substr($0, (RLENGTH < indent ? RLENGTH : indent) + 1) }'
}
