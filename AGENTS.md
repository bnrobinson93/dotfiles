Linux dotfiles deployed with GNU Stow. A new machine runs `install.sh`: system packages and
mise, then `mise run bootstrap`, which runs the `setup:*` tasks in order. CI runs that same
script on x86_64 and arm64. Day to day: `mise run stow` (configs, `~/.local`, zsh, ssh),
`mise run setup:ai` (agent harness config), and `mise run skills` (skills and plugins);
`mise tasks` lists the rest. CLI tools come from mise, not brew.

## Stow

- Default target is `~/.config` (`.stowrc`); `dot-local` targets `~/.local`, `zsh` targets
  `~`, both with `--dotfiles`. Dry-run with `stow -v2 -n <pkg>`.
- `.stowrc` is a denylist and `stow .` walks the whole repo root, so anything new at the root
  that is not a config package lands in `~/.config` until it gets an `--ignore` line. Each
  pattern must match a single basename and must not match anything inside `ai/`:
  `update-skills.sh` stows `ai/` with the repo root as cwd, so these ignores reach that run too.
- Persistent fish functions live in `fish/functions/`. `install.sh` deletes `~/.config/fish`
  before restowing, so a file only there is lost.

## Omarchy desktop (v4)

Arch + Hyprland. Bar, menu, notifications, lock, OSD, polkit, and idle all run in one
Quickshell process (`omarchy-shell`). Apply the `omarchy` skill for any `hypr/` or `omarchy/`
edit.

- `hypr/`: only `.lua` files are live (plus `xdph.conf`). They hold only
  what differs from `/usr/share/omarchy/default/hypr/`; read that first.
- `omarchy/` holds `extensions/omarchy-menu.jsonc` and `plugins/nightlight` (the sunsetr
  indicator). Deploy with `stow -v2 .`, never
  `stow omarchy`, which folds the directory and pulls Omarchy's generated state into the repo.
- `~/.config/omarchy/shell.json` is the shell's own state: the shell, `omarchy bar`,
  `omarchy plugin`, and upstream migrations all write it. Change the bar through the CLI or
  the bar's right-click menu; a tracked copy or generator would fight them.
- Never edit `/usr/share/omarchy/`. Prefer an extension point (a `type: command` bar module, a
  menu row, an `omarchy toggle` flag, a small `qs.Ui` plugin) over `omarchy plugin clone`.
- Personal plugins come from `github.com/bnrobinson93/omarchy-<id>` via
  `mise run setup:omarchy-plugins`, which only a fresh machine needs.

## Herdr app (`herdr-app/`)

`herdr-app/mods/` holds only Brad's own single-file mods, stowed per file. Borrowed mods
and the `main-jj` layout come from `mise run setup:herdr-app` (`setup/herdr-app/`):
pinned upstream commits plus jj patches, copied into `~/.config/herdr-app`. Herdr refuses a
mod's `./x.js` import through a symlink, and rewrites layout files itself. A fix to a
borrowed mod goes in its `.patch`; an edit only in `~/.config` is lost on the next run.

## Shared AI config (`ai/`)

`~/.dotfiles/ai/` holds harness bootstrap plumbing (`dot-claude/`, `dot-codex/`, `dot-pi/`).
Personal cross-machine skills live in `~/Documents/Vault/.agents/skills/` (Syncthing-synced);
machine-local skills and additive rule files live in `~/Documents/code/home/.agents/`
(local-only, never synced to the Vault). `update-skills.sh` symlinks both skill layers into
`~/.claude/skills`, `~/.codex/skills`, `~/.config/opencode/skills`, and `~/.pi/agent/skills`,
and symlinks local addenda into `~/.config/ai-local/` when present. The Vault holds skills
still changing; a stable personal skill, such as a trimmed upstream one, goes in its harness's
`ai/dot-*/skills/`. Apply the `writing-for-agents` skill for any edit under `ai/` or in
personal skills.

- The code bar loads only through the `simplify` skill description. Anything always-loaded
  (`AGENTS.md`) is paid on every prompt, coding or not.
- A skill's frontmatter `name` equals its directory name; Claude keys off the directory, the
  others off the frontmatter.
- Point at personal skill reference material as `~/Documents/Vault/.agents/skills/...` (or
  `~/.pi/agent/skills/...` inside Pi-specific agents).
- One rule, one home: `simplify` owns the full bar and every learned code preference,
  `think-like-brad` owns judgment outside code, `~/.config/ai-local/` owns work-only addenda,
  and project memory owns repo facts. `learn-preferences` routes new rules.
- A skill its upstream publishes goes in `SKILLS` in `update-skills.sh`, not personal or work
  skill directories.
- `ai/shared/` holds what Pi and OpenCode have in common, and is not stowed. Extensions and
  plugins import its code by relative path, resolved from their symlink's real path.
- Pi and OpenCode agents and workflow skills have one source, `ai/shared/{agents,skills}/`.
  `mise run setup:ai` renders it for each harness, so an edit is live only after that runs.
  Wrap text in `{{#pi}}` or `{{#opencode}}` only where the harnesses' capabilities differ;
  `ai/shared/render.awk` documents the markers.
- `ai/dot-codex/` files are hand-copied seeds; Codex and Herdr rewrite them in place.

## Shell startup

Interactive fish and zsh run `mise activate` so prompt and command tools (`jj`, `atuin`,
etc.) execute directly from install dirs instead of paying shim resolution on every prompt
(~160ms on macOS vs ~11ms for `mise hook-env`). Non-interactive shells keep shims on `PATH`.
Keep everything else off the startup path:

- A plain env var or PATH dir goes in `shell/env` or `shell/path`, which both shells read.
  `shell/` is not stowed: each reader finds it through its own stow symlink's real path.

- Never `tool init | source` for static tool inits (starship, zoxide, atuin, completions).
  Cache generated init with `__cache_gen` (same name in `fish/functions/` and `dot-zshrc`),
  and cache the init a tool *runs*, not a stub that re-invokes it (starship needs
  `--print-full-init`).
- Avoid background execs that cached inits fork (atuin's cost 13ms). `__cache_gen` stamps
  against mise's shims directory when a tool resolves through a shim, because a shim stops
  moving when the tool is upgraded.
- Benchmark a candidate under a scratch `XDG_CONFIG_HOME`; copying over `~/.config/fish`
  writes through the stow symlinks into this repo. Profile fish with
  `fish --profile-startup <file>`, zsh with `zmodload zsh/zprof` under a scratch `ZDOTDIR`.
- Nightly cron readings run under `hyperfine`; a wide σ means disk churn, not drift.
  Re-measure on an idle box before acting on one.

## Signing

Git and JJ commits are SSH-signed with `~/.ssh/id_ed25519_GitHubSigning`; per-machine
overrides (1Password `op-ssh-sign`) go in `~/.gitlocal` and `~/.config/jj/conf.d/z-local.toml`,
which `mise run setup:identity` copies from the Vault's `99-System/`.

Unresolved: on Linux zsh opts into the 1Password agent (`dot-zshenv`, `dot-zshrc`) while fish
opts out (`fish/conf.d/00-env.fish`). Which shell moves is Brad's decision, not a cleanup.
