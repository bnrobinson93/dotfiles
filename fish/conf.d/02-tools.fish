if not status is-interactive
    exit
end

# WARN: with no agent socket, ssh-add still forks and fails — 5.5ms of every start.
if type -q ssh-add; and test -S "$SSH_AUTH_SOCK"
    ssh-add -q ~/.ssh/id_ed25519_GitHub ~/.ssh/id_ed25519_GitHubSigning 2>/dev/null
end

# `read`, not `cat`: the fork costs 1.1ms, the builtin 0.04ms.
if test -f ~/.config/gh/auth_token
    read -gx GH_TOKEN <~/.config/gh/auth_token
end

set -l cache_dir $HOME/.cache/fish

# WARN: `brew shellenv` ends in `fish_add_path --move`, which prepends brew's bin and
# sbin ahead of $fish_user_paths; run it before `mise activate` and restore the list
# so mise's active install dirs stay ahead of both brew and shims.
set -l brew_prefix (path filter -t dir /opt/homebrew /home/linuxbrew/.linuxbrew)[1]
if test -n "$brew_prefix"
    __cache_gen $cache_dir/brew.fish $brew_prefix/bin/brew $brew_prefix/bin/brew shellenv
    and source $cache_dir/brew.fish
    and fish_add_path --global --move --path $fish_user_paths
end

# Activate mise in interactive shells so prompt/command tools (`jj`, `atuin`, etc.)
# run directly from install dirs instead of paying shim resolution on every prompt,
# and `[env]` in mise/config.toml exports into the shell.
if type -q mise
    mise activate fish | source
end

# `starship init fish` emits a stub that re-runs starship through psub on every
# start. Without --print-full-init the cache holds that stub and buys nothing.
__cache_gen $cache_dir/starship-full-init.fish starship starship init fish --print-full-init
and source $cache_dir/starship-full-init.fish

__cache_gen $cache_dir/zoxide.fish zoxide zoxide init fish
and source $cache_dir/zoxide.fish

# atuin's init mints the session id with `atuin uuid`, a 2.3ms exec. atuin treats
# the id as an opaque string and skips minting when one is set for this SHLVL, so
# mirror its condition and hand it the kernel's. Darwin has no /proc and still execs.
if not set -q ATUIN_SESSION; or test "$ATUIN_SHLVL" != "$SHLVL"
    if test -r /proc/sys/kernel/random/uuid
        set -gx ATUIN_SESSION (string replace -a - "" </proc/sys/kernel/random/uuid)
        set -gx ATUIN_SHLVL $SHLVL
    end
end

# Up-arrow stays fish's own history (bind_up_arrow = false in atuin/config.toml);
# atuin owns ctrl-r (see fish_user_key_bindings.fish).
# The init also forks `atuin __internal prepare-search-index` on every start, a no-op
# unless search_mode is daemon-fuzzy. Restore it if that mode comes back.
__cache_gen $cache_dir/atuin-init.fish atuin sh -c 'atuin init fish | grep -v prepare-search-index'
and source $cache_dir/atuin-init.fish

# Generated onto fish_complete_path so fish autoloads them on first
# tab-complete instead of parsing them at startup.
set -g fish_complete_path $cache_dir/completions $fish_complete_path
# jj's dynamic shim (not `jj util completion`) completes aliases, revsets and
# bookmarks by invoking jj at tab time.
__cache_gen $cache_dir/completions/jj.fish jj env COMPLETE=fish jj
__cache_gen $cache_dir/completions/mise.fish mise mise completion fish

if test "$TERM_PROGRAM" = WezTerm
    set -l wezterm_integration $HOME/.local/bin/wezterm-shell-integration.sh
    if test -f $wezterm_integration
        source $wezterm_integration
    end
end

if test -s $HOME/.config/envman/load.fish
    source $HOME/.config/envman/load.fish
end

set -gx fzf_preview_dir_cmd eza --all --color=always
# WARN: fzf exits 2 on a missing FZF_DEFAULT_OPTS_FILE, so unguarded this loses
# fzf itself on an unstowed machine, not just its theme.
test -f $HOME/.config/fzf/opts && set -gx FZF_DEFAULT_OPTS_FILE $HOME/.config/fzf/opts
