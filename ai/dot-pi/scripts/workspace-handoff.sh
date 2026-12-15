#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)

usage() {
  printf 'usage: workspace-handoff.sh SOURCE_WORKSPACE [TARGET_WORKSPACE] [REVISION]\n'
  printf '  Dispatches to JJ workspace handoff when SOURCE_WORKSPACE is a JJ workspace,\n'
  printf '  otherwise hands off a Git worktree snapshot (detached) to the target worktree.\n'
  printf '  TARGET_WORKSPACE defaults to default (main worktree); target must be clean.\n'
}

if [[ $# -eq 1 && ( "$1" == '-h' || "$1" == '--help' ) ]]; then
  usage
  exit 0
fi

if [[ $# -lt 1 || $# -gt 3 ]]; then
  usage >&2
  exit 2
fi

source_input=$1
target_input=${2:-default}
revision_input=${3-}

is_jj_source() {
  if [[ -d "$source_input" ]]; then
    (cd "$source_input" && jj workspace root >/dev/null 2>&1)
  else
    jj workspace root >/dev/null 2>&1
  fi
}

if is_jj_source; then
  exec "$script_dir/jj-workspace-handoff.sh" "$@"
fi

git_common_dir() {
  local dir=$1
  local common
  common=$(git -C "$dir" rev-parse --git-common-dir 2>/dev/null) || return 1
  (cd "$dir" && realpath "$common")
}

resolve_git_worktree() {
  local input=$1
  local probe_dir=$2

  if [[ -d "$input" ]]; then
    git -C "$input" rev-parse --show-toplevel 2>/dev/null && return 0
    printf 'not a Git worktree: %s\n' "$input" >&2
    return 1
  fi

  local first_wt='' wt_path='' wt_branch='' line
  while IFS= read -r line || [[ -n "$line" ]]; do
    case "$line" in
      worktree\ *)
        wt_path=${line#worktree }
        wt_branch=''
        [[ -n "$first_wt" ]] || first_wt=$wt_path
        if [[ "$input" == "default" ]]; then
          printf '%s\n' "$first_wt"
          return 0
        fi
        if [[ "$(basename "$wt_path")" == "$input" ]]; then
          printf '%s\n' "$wt_path"
          return 0
        fi
        ;;
      branch\ refs/heads/*)
        wt_branch=${line#branch refs/heads/}
        if [[ "$wt_branch" == "$input" ]]; then
          printf '%s\n' "$wt_path"
          return 0
        fi
        ;;
    esac
  done < <(git -C "$probe_dir" worktree list --porcelain)

  printf 'Git worktree not found: %s\n' "$input" >&2
  return 1
}

probe_dir=$(pwd -P)
if [[ -d "$source_input" ]]; then
  probe_dir=$(cd "$source_input" && pwd -P)
fi

source_root=$(resolve_git_worktree "$source_input" "$probe_dir")
target_root=$(resolve_git_worktree "$target_input" "$source_root")

source_repo=$(git_common_dir "$source_root") || {
  printf 'not a Git repository: %s\n' "$source_root" >&2
  exit 1
}
target_repo=$(git_common_dir "$target_root") || {
  printf 'not a Git repository: %s\n' "$target_root" >&2
  exit 1
}

if [[ "$source_repo" != "$target_repo" ]]; then
  printf 'source and target must belong to the same Git repository\n' >&2
  exit 1
fi

if [[ "$source_root" == "$target_root" ]]; then
  head_commit=$(git -C "$target_root" rev-parse HEAD)
  printf 'No-op: source and target are the same worktree (%s).\n' "$source_root"
  printf 'Target: %s\nRevision: %s\n' "$target_root" "$head_commit"
  exit 0
fi

if [[ -n "$(git -C "$target_root" status --porcelain)" ]]; then
  printf 'target worktree has uncommitted changes; refusing handoff: %s\n' "$target_root" >&2
  exit 1
fi

tmp_index=''
cleanup() {
  [[ -n "$tmp_index" ]] && rm -f "$tmp_index"
}
trap cleanup EXIT

if [[ -n "$revision_input" ]]; then
  source_commit=$(git -C "$source_root" rev-parse --verify "${revision_input}^{commit}") || {
    printf 'revision not found in source worktree: %s\n' "$revision_input" >&2
    exit 1
  }
elif [[ -z "$(git -C "$source_root" status --porcelain)" ]]; then
  source_commit=$(git -C "$source_root" rev-parse HEAD)
else
  # Snapshot tracked and untracked changes via a temporary index so source HEAD,
  # branch refs, and index stay untouched.
  tmp_index=$(mktemp)
  rm -f "$tmp_index"
  GIT_INDEX_FILE="$tmp_index" git -C "$source_root" read-tree HEAD
  GIT_INDEX_FILE="$tmp_index" git -C "$source_root" add -A
  snapshot_tree=$(GIT_INDEX_FILE="$tmp_index" git -C "$source_root" write-tree)
  source_commit=$(git -C "$source_root" commit-tree "$snapshot_tree" -p HEAD -m "workspace-handoff snapshot")
fi

printf 'Handoff: %s -> %s\n' "$source_root" "$target_root"
printf 'Source revision: %s\n' "$source_commit"
git -C "$target_root" checkout --quiet --detach "$source_commit"

target_commit=$(git -C "$target_root" rev-parse HEAD)
if [[ "$target_commit" != "$source_commit" ]]; then
  printf 'handoff verification failed: target=%s source=%s\n' "$target_commit" "$source_commit" >&2
  exit 1
fi

printf 'Verified target %s detached at %s.\n' "$target_root" "$target_commit"
