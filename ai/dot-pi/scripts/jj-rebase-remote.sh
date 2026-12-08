#!/usr/bin/env bash
set -euo pipefail

# Rebase a local JJ bookmark (or revision) onto a remote bookmark's GitHub ref
# so stacked work stays aligned with the published upstream base.
#
# Usage:
#   jj-rebase-remote.sh <dest-bookmark> [source-bookmark-or-rev] [remote]
#
# Examples:
#   jj-rebase-remote.sh main
#   jj-rebase-remote.sh feat/PEP-6925-rename-workspace-file feat/PEP-6925-frontend

if [[ $# -lt 1 || $# -gt 3 ]]; then
  echo "usage: $(basename "$0") <dest-bookmark> [source-bookmark-or-rev] [remote]" >&2
  exit 2
fi

dest_bookmark="$1"
source_ref="${2:-}"
remote="${3:-origin}"
dest_ref="${dest_bookmark}@${remote}"

jj git fetch --remote "$remote"

if ! jj log --no-graph -r "$dest_ref" -T 'commit_id.short()' >/dev/null 2>&1; then
  echo "error: remote bookmark '${dest_ref}' not found after fetch" >&2
  exit 1
fi

if [[ -n "$source_ref" ]]; then
  jj rebase -b "$source_ref" -d "$dest_ref"
else
  jj rebase -d "$dest_ref"
fi
