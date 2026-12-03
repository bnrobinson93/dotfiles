#!/usr/bin/env bash
# Installs the jj-aware Herdr app mods (unpatched jj-changes, jj-menu, jj-workspace from
# herdr-app-jj, plus better-sidebar from herdr-mods with better-sidebar.patch), then
# builds layouts/main-jj.json from Herdr's shipped main layout.
#
# Copies, not stow links: Herdr refuses a mod's `./*.js` import through a symlink.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
home=${HERDR_APP_HOME:-$HOME/.config/herdr-app}

JJ_REPO=https://github.com/sebcbi1/herdr-app-jj.git
JJ_REV=1ffdc17f5f36b50f3ee502fadf5abf3f4742c1fd
MODS_REPO=https://github.com/munza/herdr-mods.git
MODS_REV=860626068cb7e32a1db96b2f66baadc271d5667a

[ -f "$home/layouts/main.json" ] || {
  echo "No $home/layouts/main.json: start Herdr once first." >&2
  exit 1
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fetch() {
  git init -q "$work/$1"
  git -C "$work/$1" fetch -q --depth 1 "$2" "$3"
  git -C "$work/$1" checkout -q FETCH_HEAD
}
fetch jj "$JJ_REPO" "$JJ_REV"
fetch better "$MODS_REPO" "$MODS_REV"

stage="$work/stage"
mkdir "$stage"
for m in jj-changes jj-menu jj-workspace; do cp -R "$work/jj/mods/$m" "$stage/"; done
cp -R "$work/better/better-sidebar/mods/better-sidebar" "$stage/"
patch -s -d "$stage" -p1 <"$here/better-sidebar.patch"

mkdir -p "$home/mods"
for dir in "$stage"/*/; do
  m=$(basename "$dir")
  rm -rf "${home:?}/mods/$m"
  cp -R "$dir" "$home/mods/$m"
  if command -v herdr-app >/dev/null; then herdr-app check "$home/mods/$m"; fi
done

python3 "$here/layout.py" "$home"
# Switching away first forces a reload when main-jj is already shown.
herdr-app do layout.switch --name main >/dev/null 2>&1 || true
herdr-app do layout.switch --name main-jj >/dev/null 2>&1 || true
