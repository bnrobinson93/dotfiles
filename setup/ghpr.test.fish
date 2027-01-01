#!/usr/bin/env fish
set -l root (path resolve (status dirname)/..)
set -p fish_function_path $root/fish/functions

set -l jj_config $root/jj/config.toml:$root/jj/conf.d
set -x JJ_CONFIG $jj_config
set -x GIT_CONFIG_GLOBAL /dev/null
set -g failed 0
set -l tmp (mktemp -d)

function check --argument-names name
    set -l want "$argv[2..]"
    set -l got (__vcs range 2>/dev/null)
    if test "$got" = "$want"
        echo "ok   $name"
    else
        echo "FAIL $name: want '$want', got '$got'"
        set failed 1
    end
end

function check_match --argument-names name pattern
    read -lz output
    if string match -q -- $pattern (string trim -- "$output" | string collect --allow-empty)
        echo "ok   $name"
    else
        echo "FAIL $name: want '$pattern', got '$output'"
        set failed 1
    end
end

function pushed --argument-names branch
    __vcs pushed $branch >/dev/null; and echo pushed; or echo unpushed
end

cd $tmp
git init -q -b main --bare origin.git
git init -q -b main work
cd work
git config user.name test
git config user.email test@example.com
for message in one two
    git commit -q --allow-empty -m $message
end
git remote add origin ../origin.git
git push -q origin main

git switch -q -c feat
check "plain git branch" feat main main
pushed feat | check_match "git branch without an upstream" unpushed
git branch -q --set-upstream-to origin/main
pushed feat | check_match "git branch level with its upstream" pushed
string repeat -n 30000 x >big
git add big
__vcs diff | check_match "staged diff is capped" '*big*[... diff truncated ...]'
git commit -q -m big
pushed feat | check_match "git branch ahead of its upstream" unpushed
__vcs files main HEAD | check_match "git changed files" big
git push -q -u origin feat
git switch -q main
git switch -q -c other
git commit -q --allow-empty -m other
pushed feat | check_match "pushed git branch that is not checked out" pushed
pushed other | check_match "unpushed git branch beside it" unpushed
__vcs range feat | string join ' ' | check_match "git branch asked for by name" "feat main main"
__vcs range feat "" develop | string join ' ' | check_match "git base asked for by name" "feat develop develop"
__vcs range nope 2>&1 | check_match "missing git branch" "Error: Branch 'nope' not found"
__vcs range "" main 2>&1 | check_match "revision in plain git" "Error: -r/--revision only works*"
git switch -q main
git branch -q -D feat other
git push -q origin :feat

jj git init --quiet --colocate
jj new --quiet 'trunk()' -m feat
jj bookmark create --quiet feat -r @
check "unstacked bookmark" feat main 'trunk()'

jj bookmark create --quiet done -r 'trunk()'
check "merged bookmark left on trunk" feat main 'trunk()'
jj bookmark delete --quiet done

jj new --quiet 'trunk()-' -m old
jj bookmark create --quiet old -r @
jj bookmark create --quiet done -r 'trunk()-'
check "merged bookmark left where the branch forked" old main 'trunk()'
jj bookmark delete --quiet done
jj edit --quiet feat

jj bookmark set --quiet -B main -r 'trunk()-'
check "local main behind origin" feat main 'trunk()'

jj new --quiet -m child
jj bookmark create --quiet child -r @
check "stacked bookmark" child feat feat
__vcs range "" feat | string join ' ' | check_match "bookmark found from a revision" "feat main trunk()"
__vcs range "" nope 2>&1 | check_match "missing revision" "Error: Revision 'nope' not found"
__vcs range child "" main | string join ' ' | check_match "stacked bookmark with a base asked for" "child main main"

jj bookmark create --quiet twin -r @
jj new --quiet -m grandchild
jj bookmark create --quiet grandchild -r @
jj edit --quiet child
jj pr-stack | string join ' ' | check_match "stack lists every bookmark, bottom first" "feat child twin grandchild"
jj bookmark delete --quiet twin grandchild

jj new --quiet 'trunk()' -m loose
jj pr-stack | check_match "stack without bookmarks" ""
check "no bookmark above trunk"

git push -q origin 'origin/main:refs/heads/develop'
jj git fetch --quiet
printf '[revset-aliases]\n"trunk()" = "develop@origin"\n' >$tmp/develop.toml
set -x JJ_CONFIG $JJ_CONFIG:$tmp/develop.toml
jj edit --quiet feat
check "default branch other than main" feat develop 'trunk()'
jj pr-stack | string join ' ' | check_match "stack leaves out a trunk other than main" "feat child"

set -x JJ_CONFIG $jj_config
# Without colocation jj lists no `@git` line between one bookmark and the next.
jj git clone --quiet --no-colocate $tmp/origin.git $tmp/clone
cd $tmp/clone
jj new --quiet main -m new
jj bookmark create --quiet fresh loose -r @
jj bookmark untrack --quiet loose --remote origin
pushed develop | check_match "pushed bookmark listed above a new one" pushed
pushed fresh | check_match "new bookmark" unpushed
pushed loose | check_match "untracked new bookmark listed above a pushed one" unpushed
echo change >file
__vcs diff | check_match "working-copy diff" '*file*change*'
__vcs files main fresh | check_match "jj changed files" file

mkdir $tmp/bin
printf '#!/bin/sh\nexit 0\n' >$tmp/bin/gh
printf '#!/bin/sh\nexit 3\n' >$tmp/bin/pi
chmod +x $tmp/bin/gh $tmp/bin/pi
set -x PATH $tmp/bin $PATH
set -x HOME $tmp/home
ghpr --dry-run -b develop -t custom | check_match "missing skill keeps -t" '*Title: custom*'
mkdir -p $HOME/.pi/agent/skills/commit-and-pr
touch $HOME/.pi/agent/skills/commit-and-pr/SKILL.md
ghpr --dry-run -b develop | check_match "failed Pi falls back to a branch title" '*Title: develop*'

printf '#!/bin/sh\ncat >%s/prompt\nprintf "feat: x\\n\\n---\\nwhy\\n"\n' $tmp >$tmp/bin/pi
ghpr --desc-only -b fresh | check_match "Pi's title and body reach the preview" '*Title: feat: x*why*'
check_match "Pi is given files, diff and messages" '*Changed files:*file*+change*Commit Messages*new*' <$tmp/prompt

git clone -q $tmp/origin.git $tmp/plain
cd $tmp/plain
git config user.name test
git config user.email test@example.com
git switch -q -c feat
echo from-feat >file
git add file
git commit -q -m feat
git push -q -u origin feat
git switch -q main
printf '#!/bin/sh\n[ "$2" = create ] && echo "$@" >%s/gh-args\nexit 0\n' $tmp >$tmp/bin/gh
echo y | ghpr -b feat >/dev/null
check_match "PR for a git branch that is not checked out" '*-H feat*' <$tmp/gh-args
check_match "its description comes from that branch" '*+from-feat*' <$tmp/prompt
cd $tmp/clone

jj new --quiet develop -m ahead
jj bookmark move --quiet develop --to @
pushed develop | check_match "bookmark ahead of origin" unpushed

cd $tmp
ghpr | check_match "outside a repo" "Error: Not in a git or jj repository"

function ghpr
    echo "ghpr $argv"
end
printf '[revsets]\ngit-sign-on-push = "none()"\n' >$tmp/unsigned.toml
set -x JJ_CONFIG $jj_config:$tmp/unsigned.toml
cd $tmp/clone
jj new --quiet 'trunk()' -m lone
jj bookmark create --quiet lone -r @
ghprs 2>/dev/null | check_match "ghprs opens a PR for a lone bookmark on @" '*ghpr -b lone'

cd /
rm -rf $tmp
exit $failed
