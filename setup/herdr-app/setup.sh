#!/usr/bin/env bash
# Installs the jj-aware Herdr app mods (unpatched jj-changes, jj-menu, jj-workspace from
# herdr-app-jj, jj-graph from dljsjr/herdr-mods, better-files, better-icons, and patched
# better-sidebar from munza/herdr-mods, plus sheet-tabs-jj with the Graph button), then
# builds layouts/main-jj.json from Herdr's shipped main layout.
#
# Copies, not stow links: Herdr refuses a mod's `./*.js` import through a symlink.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
home=${HERDR_APP_HOME:-$HOME/.config/herdr-app}

JJ_REPO=https://github.com/sebcbi1/herdr-app-jj.git
JJ_REV=1ffdc17f5f36b50f3ee502fadf5abf3f4742c1fd
DLJSJR_REPO=https://github.com/dljsjr/herdr-mods.git
DLJSJR_REV=9105e29a4e60d4cba42039fdd7ec3cb4e72465c2
MODS_REPO=https://github.com/munza/herdr-mods.git
MODS_REV=860626068cb7e32a1db96b2f66baadc271d5667a

[ -f "$home/layouts/main.json" ] && [ -d "$home/mods/sheet-tabs" ] || {
  echo "Missing $home/layouts/main.json or mods/sheet-tabs: start Herdr once first." >&2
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
fetch dljsjr "$DLJSJR_REPO" "$DLJSJR_REV"
fetch better "$MODS_REPO" "$MODS_REV"

stage="$work/stage"
mkdir "$stage"
for m in jj-changes jj-menu jj-workspace; do cp -R "$work/jj/mods/$m" "$stage/"; done
cp -R "$work/dljsjr/mods/jj-graph" "$stage/"
for m in better-sidebar better-files better-icons; do
  cp -R "$work/better/$m/mods/$m" "$stage/"
done
cp -R "$home/mods/sheet-tabs" "$stage/sheet-tabs-jj"
for p in "$here"/*.patch; do patch -s -d "$stage" -p1 <"$p"; done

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
