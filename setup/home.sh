#!/usr/bin/env bash
# Creates ~/Documents/code/home, the hub for multi-repo work and machine-local agent
# skills and rules. Re-running only fills in what is missing.
set -euo pipefail

code_dir="${CODE_DIR:-$HOME/Documents/code}"
home_dir="${HOME_REPO_DIR:-$code_dir/home}"
vault_obsidian="${VAULT_OBSIDIAN_DIR:-$HOME/Documents/Vault/.obsidian}"

mkdir -p "$home_dir/.agents/skills" "$home_dir/.agents/local"

if [[ ! -d "$home_dir/.jj" ]]; then
  if command -v jj >/dev/null 2>&1; then
    jj git init --colocate "$home_dir"
  elif [[ ! -d "$home_dir/.git" ]]; then
    git -C "$home_dir" init -b main
  fi
fi

if [[ ! -f "$home_dir/.gitignore" ]]; then
  cat >"$home_dir/.gitignore" <<'EOF'
.obsidian/
.DS_Store
EOF
fi

if [[ ! -f "$home_dir/AGENTS.md" ]]; then
  {
    cat <<'EOF'
# Home

Personal hub for cross-repo work and machine-local agent skills/rules.

## Repositories

All repositories live under `~/Documents/code/` (plus `~/.dotfiles`). Read a repository's own
`AGENTS.md` / `CLAUDE.md` and its domain docs in `~/Documents/Vault/2-Areas/Coding/<repo>/Agents/`
before making changes.

- `~/.dotfiles` — dotfiles and harness setup
EOF
    if [[ -d "$code_dir" ]]; then
      for dir in "$code_dir"/*/; do
        [[ -d "$dir" ]] || continue
        name=$(basename "$dir")
        [[ "$name" == "home" || "$name" == *.* ]] && continue
        [[ -d "$dir/.git" || -d "$dir/.jj" ]] || continue
        printf -- '- `~/Documents/code/%s`\n' "$name"
      done
    fi
    cat <<'EOF'

## Layout

- `~/Documents/Vault/2-Areas/Coding/<repo>/Agents/` — Glossary (`CONTEXT.md`) and ADRs per repository
- `~/Documents/Vault/2-Areas/Coding/<repo>/Issues/<effort>/` — Local drafts before GitHub Issues
- `.agents/skills/` — Machine-local skills, symlinked into harnesses by `mise run setup:skills`
- `.agents/local/` — Additive rule files symlinked into `~/.config/ai-local/` by `mise run setup:skills`
EOF
  } >"$home_dir/AGENTS.md"
fi

if [[ -d "$vault_obsidian" && ! -f "$home_dir/.obsidian/appearance.json" ]]; then
  dst="$home_dir/.obsidian"
  mkdir -p "$dst/plugins" "$dst/snippets" "$dst/themes"

  for f in appearance.json backlink.json core-plugins.json graph.json hotkeys.json note-composer.json page-preview.json switcher.json types.json; do
    [[ -f "$vault_obsidian/$f" ]] && cp "$vault_obsidian/$f" "$dst/$f"
  done

  [[ -d "$vault_obsidian/themes" ]] && cp -R "$vault_obsidian/themes/." "$dst/themes/"
  [[ -d "$vault_obsidian/snippets" ]] && cp -R "$vault_obsidian/snippets/." "$dst/snippets/"
  rm -f "$dst/snippets/.DS_Store"

  if [[ -f "$vault_obsidian/app.json" ]] && command -v jq >/dev/null 2>&1; then
    jq 'del(.attachmentFolderPath, .newFileFolderPath) | .newFileLocation = "current"' \
      "$vault_obsidian/app.json" >"$dst/app.json"
  fi

  plugins=(
    obsidian-style-settings
    file-explorer-note-count
    vim-toggle
    mermaid-zoom
    omnisearch
  )
  enabled=()
  for p in "${plugins[@]}"; do
    if [[ -d "$vault_obsidian/plugins/$p" ]]; then
      cp -R "$vault_obsidian/plugins/$p" "$dst/plugins/$p"
      enabled+=("$p")
    fi
  done
  rm -f "$dst/plugins/omnisearch/"*cache* "$dst/plugins/omnisearch/"*.json.gz 2>/dev/null || true

  if [[ "${#enabled[@]}" -gt 0 ]] && command -v jq >/dev/null 2>&1; then
    printf '%s\n' "${enabled[@]}" | jq -R . | jq -s . >"$dst/community-plugins.json"
  fi
fi

printf 'Created %s. Run `mise run setup:skills` to link its skills.\n' "$home_dir"
