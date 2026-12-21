#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != Darwin ]]; then
  echo "T3 Code (JJ) builds a macOS .app; skipping on $(uname -s)."
  exit 0
fi

REPO_URL="https://github.com/trcoffman/t3code.git"
SRC_DIR="${T3CODE_SRC_DIR:-$HOME/.local/src/t3code}"
BUILT_APP_NAME="T3 Code (Beta).app"
DEST_APP_NAME="T3 Code (JJ).app"
DEST_APP="${T3CODE_DEST_APP:-$HOME/Applications/$DEST_APP_NAME}"
SHA_FILE="$SRC_DIR/.installed-sha"

FORCE=0
INSTALL_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    --install-only) INSTALL_ONLY=1 ;;
    -h|--help)
      echo "Usage: $(basename "$0") [--force] [--install-only]"
      echo "  --force         Rebuild even if the JJ commit SHA is already installed"
      echo "  --install-only  Skip fetch/build and install the already-built .app"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 2
      ;;
  esac
done

arch="$(uname -m)"
case "$arch" in
  arm64) BUILD_ARCH="arm64" ;;
  x86_64) BUILD_ARCH="x64" ;;
  *)
    echo "Unsupported macOS architecture: $arch" >&2
    exit 1
    ;;
esac

BUILT_APP="$SRC_DIR/release/mac-$BUILD_ARCH/$BUILT_APP_NAME"

resolve_jj_commit() {
  local parents parent subject
  parents="$(git -C "$SRC_DIR" rev-list --parents -n 1 origin/megamerge | cut -d' ' -f2-)"
  for parent in $parents; do
    subject="$(git -C "$SRC_DIR" show -s --format=%s "$parent")"
    if [[ "$subject" == feat:\ Jujutsu\ support* ]]; then
      echo "$parent"
      return 0
    fi
  done
  echo "error: could not find 'feat: Jujutsu support*' parent on origin/megamerge" >&2
  return 1
}

if [[ "$INSTALL_ONLY" -eq 0 ]]; then
  mkdir -p "$(dirname "$SRC_DIR")"
  if [[ ! -d "$SRC_DIR/.git" ]]; then
    git clone --branch megamerge --depth 10 "$REPO_URL" "$SRC_DIR"
  else
    git -C "$SRC_DIR" fetch --depth 10 origin megamerge
  fi

  target_sha="$(resolve_jj_commit)"
  echo "JJ commit: $target_sha"

  if [[ "$FORCE" -eq 0 && -f "$SHA_FILE" && "$(cat "$SHA_FILE")" == "$target_sha" && -d "$DEST_APP" ]]; then
    echo "Already up to date ($target_sha)."
    exit 0
  fi

  git -C "$SRC_DIR" checkout --detach "$target_sha"
  (
    cd "$SRC_DIR"
    pnpm install --frozen-lockfile
    if [[ -d .desktop-build.lock ]] && ! pgrep -f build-desktop-artifact >/dev/null 2>&1; then
      rm -rf .desktop-build.lock
    fi
    PATH="$PWD/node_modules/.bin:$PATH" \
      node scripts/build-desktop-artifact.ts --platform mac --target dir --arch "$BUILD_ARCH"
  )
else
  target_sha="$(git -C "$SRC_DIR" rev-parse HEAD)"
fi

if [[ ! -d "$BUILT_APP" ]]; then
  echo "error: built app not found at $BUILT_APP" >&2
  exit 1
fi

if pgrep -f "$DEST_APP/Contents/MacOS/" >/dev/null 2>&1; then
  echo "T3 Code (JJ) is running. Quit it, then run:" >&2
  echo "  mise run update:t3code -- --install-only" >&2
  exit 1
fi

echo "Installing $BUILT_APP -> $DEST_APP..."
mkdir -p "$(dirname "$DEST_APP")"
rm -rf "$DEST_APP"
ditto "$BUILT_APP" "$DEST_APP"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName T3 Code (JJ)" "$DEST_APP/Contents/Info.plist"
codesign --force --deep --sign - "$DEST_APP" >/dev/null 2>&1
xattr -dr com.apple.quarantine "$DEST_APP" 2>/dev/null || true
printf '%s\n' "$target_sha" >"$SHA_FILE"
echo "Installed T3 Code (JJ) ($target_sha) to $DEST_APP."
