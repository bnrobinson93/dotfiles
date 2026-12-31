# Without BASE HEAD, `diff` answers with what `commit` would record.
# `range BRANCH REVISION BASE`, each possibly empty, prints a PR's head, base and diff start.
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
        case range
            __vcs_{$kind}_range $args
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

function __vcs_jj_range --argument-names bookmark revision base
    set -l names 'local_bookmarks.map(|b| b.name() ++ "\n").join("")'
    set -l head $bookmark

    if test -z "$head" -a -n "$revision"
        set head (jj log -r "$revision" -T $names --no-graph 2>/dev/null)
        if test $status -ne 0
            echo "Error: Revision '$revision' not found" >&2
            return 1
        end
        if test (count $head) -gt 1
            echo "Error: Revision '$revision' has multiple local bookmarks" >&2
            echo "  Use -b/--bookmark with one of: "(string join ", " $head) >&2
            return 1
        end
        if test -z "$head"
            echo "Error: Revision '$revision' has no local bookmark" >&2
            echo "  Pass -b <bookmark> or create one with: jj bookmark create <name> -r '$revision'" >&2
            return 1
        end
    else if test -z "$head"
        set head (jj log -r 'closest_bookmark(@)' -T $names --no-graph 2>/dev/null | head -n1)
        if test -z "$head"
            echo "Error: No bookmark found. Create one with: jj bookmark create <name>" >&2
            return 1
        end
    end

    if test -n "$base"
        printf '%s\n' $head $base $base
        return
    end

    set -l parent (jj log -r "closest_bookmark($head-)" -T $names --no-graph 2>/dev/null | head -n1)
    if test -n "$parent"
        echo "✓ Stacked PR: ancestor '$parent'" >&2
        printf '%s\n' $head $parent $parent
        return
    end

    # A clone sets trunk() to `<default branch>@origin`; unset, jj looks for these three names.
    set base (jj config get 'revset-aliases."trunk()"' 2>/dev/null | string match -rg '^"?([\w./-]+)"?(?:@\S+)?$')
    test -n "$base"; or set base (jj log -r 'trunk()' -T 'bookmarks.map(|b| b.name()).join("\n")' --no-graph 2>/dev/null | string match -r '^(?:main|master|trunk)$' | head -n1)
    test -n "$base"; or set base main
    printf '%s\n' $head $base 'trunk()'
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
    if not git rev-parse --verify --quiet "$branch@{u}" >/dev/null 2>&1
        echo "Error: Branch '$branch' has no upstream. Push with: git push -u origin $branch"
        return 1
    end
    if test (count (git log "$branch@{u}..$branch" --oneline 2>/dev/null)) -gt 0
        echo "Error: Branch '$branch' has unpushed commits. Run: git push"
        return 1
    end
end

function __vcs_git_range --argument-names branch revision base
    if test -n "$branch"
        if not git show-ref --verify --quiet "refs/heads/$branch"
            echo "Error: Branch '$branch' not found" >&2
            return 1
        end
    else if test -n "$revision"
        echo "Error: -r/--revision only works in jj repositories" >&2
        return 1
    else
        set branch (git branch --show-current 2>/dev/null)
        if test -z "$branch"
            echo "Error: No branch found" >&2
            return 1
        end
    end

    if test -z "$base"
        if git show-ref --verify --quiet refs/heads/main
            set base main
        else if git show-ref --verify --quiet refs/heads/master
            set base master
        else
            set base (git symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | string replace refs/remotes/origin/ '')
            test -n "$base"; or set base main
        end
    end
    printf '%s\n' $branch $base $base
end
