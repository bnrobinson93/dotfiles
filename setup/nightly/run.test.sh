#!/usr/bin/env bash
# Runs the shipped nightly-dotfiles.sh with every outside command stubbed. The script puts
# $HOME/.local/bin first on PATH, so stubs under a scratch HOME win.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$here/check.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin=$tmp/.local/bin
mkdir -p "$bin" "$tmp/dotfiles"
ln -s "$here/.." "$tmp/dotfiles/setup"

for stub in "$bin"/{mise,systemctl,hyperfine,fish,zsh,bwrap,socat,flock} "$tmp/dotfiles/update-skills.sh"; do
  echo '#!/bin/sh' >"$stub"
  chmod +x "$stub"
done

cat >"$bin/claude" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *improve-codebase-architecture*) pass=arch ;;
  *--settings*) pass=review; cat >"$HOME/review-prompt" ;;
  *) pass=describe; cat >/dev/null ;;
esac
if [ "$FAILING" = "$pass" ]; then
  echo "Failed to authenticate"
  exit 1
fi
echo "ai: $pass reply"
STUB

cat >"$bin/jj" <<'STUB'
#!/usr/bin/env bash
case "$1 ${2:-}" in
  "resolve --list") exit 1 ;;
  "workspace add") mkdir -p "$3" ;;
  "diff --no-pager") [ "$EDITED" = no ] || echo "M file" ;;
  "abandon @") echo "abandon" >>"$HOME/did" ;;
  "git push") echo "push" >>"$HOME/did" ;;
esac
STUB

cat >"$bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "issue list") echo '[]' ;;
  "issue create") echo "issue: ${4#nightly-dotfiles: }" >>"$HOME/did" ;;
  "api graphql") echo '{"data":{"repository":{"discussions":{"nodes":[]}}}}' ;;
  "pr create")
    if [ "$FAILING" = pr ]; then
      echo "HTTP 401"
      exit 1
    fi
    while [ "$1" != --title ]; do shift; done
    echo "pr: $2" >>"$HOME/did"
    ;;
esac
STUB
chmod +x "$bin"/{claude,jj,gh}

# night EDITED FAILING: what one run did. EDITED is whether the review changes files (yes, no);
# FAILING is the step that fails (arch, review, describe, pr, none).
night() {
  : >"$tmp/did"
  HOME=$tmp DOTFILES=$tmp/dotfiles GH_TOKEN=stub EDITED=$1 FAILING=$2 \
    bash "$here/../../dot-local/bin/nightly-dotfiles.sh" || true
  cat "$tmp/did"
}

check "a quiet night files nothing" "abandon" "$(night no none)"
check "a change becomes a PR" $'push\npr: ai: describe reply' "$(night yes none)"
check "a failed review is not a quiet night" $'issue: claude review failed\nabandon' "$(night no review)"
check "a half-finished review is not published" $'issue: claude review failed\nabandon' "$(night yes review)"
check "a failed PR files an issue" $'push\nissue: gh pr create failed after the branch was pushed' "$(night yes pr)"
check "an error does not become the PR title" $'push\npr: ai: nightly dotfiles review' "$(night yes describe)"
check "a failed architecture review does not stop the night" $'issue: architecture review failed\nabandon' "$(night no arch)"
check "its error stays out of the review prompt" "" "$(grep 'Failed to authenticate' "$tmp/review-prompt" || true)"
