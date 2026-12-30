# Without BASE HEAD, `diff` answers with what `commit` would record.
function __vcs --argument-names question
    set -l args $argv[2..]
    set -l kind (__vcs_kind)
    or return 1

    switch $question
        case kind
            echo $kind
        case diff
            __vcs_{$kind}_diff $args 2>/dev/null | __vcs_cap 20000 diff
        case log
            __vcs_{$kind}_log $args 2>/dev/null | __vcs_cap 8000 "commit messages"
        case files
            __vcs_{$kind}_files $args 2>/dev/null
        case pushed
            __vcs_{$kind}_pushed $args
        case '*'
            echo "__vcs: unknown question '$question'" >&2
            return 2
    end
end

function __vcs_kind
    # JJ first: in agent workspaces the shell hook points GIT_DIR at the main checkout.
    if type -q jj; and jj workspace root >/dev/null 2>&1
        echo jj
    else if type -q git; and git rev-parse --git-dir >/dev/null 2>&1
        echo git
    else
        return 1
    end
end

function __vcs_cap --argument-names max_bytes label
    # WARN: `set text (string collect)` reads nothing here; a substitution does not inherit the pipe.
    read -lz text
    if test (printf "%s" "$text" | wc -c | string trim) -gt $max_bytes
        printf "%s" "$text" | head -c $max_bytes
        printf "\n\n[... %s truncated ...]\n" $label
    else
        printf "%s" "$text"
    end
end

function __vcs_jj_diff --argument-names base head
    if test -n "$base"
        jj diff -r "$base..$head"
    else
        jj diff
    end
end

function __vcs_jj_log --argument-names base head
    jj log -r "$base..$head" -T description --no-graph
end

function __vcs_jj_files --argument-names base head
    jj diff -r "$base..$head" --name-only
end

function __vcs_jj_pushed --argument-names bookmark
    set -l on_origin (jj log --no-graph -T 'commit_id ++ "\n"' \
        -r "bookmarks(exact:\"$bookmark\") & remote_bookmarks(exact:\"$bookmark\", exact:\"origin\")" 2>/dev/null)
    if test -z "$on_origin"
        echo "Error: Bookmark '$bookmark' is not on origin, or origin has a different version."
        echo "  Push with: jj git push -b $bookmark"
        return 1
    end
end

function __vcs_git_diff --argument-names base head
    if test -n "$base"
        git diff "$base...$head"
    else
        git diff --staged
    end
end

function __vcs_git_log --argument-names base head
    git log "$base..$head" --pretty=format:"%s%n%b"
end

function __vcs_git_files --argument-names base head
    git diff "$base...$head" --name-only
end

function __vcs_git_pushed --argument-names branch
    if not git rev-parse --verify --quiet "@{u}" >/dev/null 2>&1
        echo "Error: Branch '$branch' has no upstream. Push with: git push -u origin $branch"
        return 1
    end
    if test (count (git log "@{u}..HEAD" --oneline 2>/dev/null)) -gt 0
        echo "Error: Branch '$branch' has unpushed commits. Run: git push"
        return 1
    end
end
