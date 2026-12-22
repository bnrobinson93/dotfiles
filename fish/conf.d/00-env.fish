# shell/ is not stowed: reach it through this file's real path in the repo.
set -g __shell_data (path dirname (path dirname (path dirname (path resolve (status current-filename)))))/shell
for line in (string match -rv '^\s*(#|$)' <$__shell_data/env | string replace '=~' "=$HOME")
    set -gx (string split -m1 = -- $line)
end

if set -q SSH_CONNECTION
    if type -q vim
        set -gx EDITOR vim
    else
        set -gx EDITOR vi
    end
else
    set -gx EDITOR nvim
end

# SSH signing (1Password); SSH auth stays scoped by ~/.ssh/config.
# Each `uname` is a ~0.6ms fork on the startup path.
set -l os (uname)
if test "$os" = Darwin; and not set -q USE_1PASSWORD_SSH
    set -gx USE_1PASSWORD_SSH 1
end
# Work (the Mac) has an OpenAI API key; elsewhere __pi_oneshot defaults to Sonnet.
if test "$os" = Darwin; and not set -q AI_SUMMARY_MODEL
    set -gx AI_SUMMARY_MODEL openai/gpt-5.6-luna
end
if test "$USE_1PASSWORD_SSH" = 1
    set -l onepassword_ssh_sock (path filter -t socket \
        $HOME/.1password/agent.sock \
        "$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock")
    if set -q onepassword_ssh_sock[1]
        set -gx SSH_AUTH_SOCK $onepassword_ssh_sock[1]
    end

    if type -q op; and not test -f $HOME/.ssh/allowed_signers
        op item get --vault Private "GitHub Signing" --fields email,public_key | sed 's/,/ /' >$HOME/.ssh/allowed_signers
    end
else
    # A socket inherited from a universal or parent var would defeat the opt-out.
    if set -q SSH_AUTH_SOCK; and string match -q '*/.1password/agent.sock' -- $SSH_AUTH_SOCK
        set -e SSH_AUTH_SOCK
    end
    if test "$os" = Darwin; and not set -q SSH_AUTH_SOCK
        set -l lsock (launchctl getenv SSH_AUTH_SOCK 2>/dev/null)
        if test -n "$lsock"
            set -gx SSH_AUTH_SOCK $lsock
        end
    end
end

# Uncached, `vivid generate` costs ~900ms per shell start. `read` rather than
# `cat` keeps the warm path fork-free.
set -l vivid_cache $HOME/.cache/fish/vivid-catppuccin-mocha.txt
__cache_gen $vivid_cache vivid vivid generate catppuccin-mocha
and read -gx LS_COLORS <$vivid_cache
and set -gx EZA_COLORS $LS_COLORS
