#!/usr/bin/env fish
set -l root (path resolve (status dirname)/..)
source $root/fish/functions/ghpr.fish

set -x JJ_CONFIG $root/jj/config.toml
set -x GIT_CONFIG_GLOBAL /dev/null
set -g failed 0
set -l tmp (mktemp -d)

function check --argument-names name head base range_start
    set -l is_jj (test -d .jj; and echo true; or echo false)
    set -l target_bookmark ""
    set -l target_revision ""
    set -l custom_base ""
    set -l current_branch ""
    set -l base_branch ""
    set -l ancestor_ref ""
    set -l child_ref ""
    __ghpr_resolve_range >/dev/null
    set -l got "$current_branch $base_branch $ancestor_ref"
    if test "$got" = "$head $base $range_start"
        echo "ok   $name"
    else
        echo "FAIL $name: want '$head $base $range_start', got '$got'"
        set failed 1
    end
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
git switch -q main
git branch -q -D feat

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

jj new --quiet 'trunk()' -m loose
check "no bookmark above trunk" "" "" ""

git push -q origin 'origin/main:refs/heads/develop'
jj git fetch --quiet
printf '[revset-aliases]\n"trunk()" = "develop@origin"\n' >$tmp/develop.toml
set -x JJ_CONFIG $JJ_CONFIG:$tmp/develop.toml
jj edit --quiet feat
check "default branch other than main" feat develop 'trunk()'

cd /
rm -rf $tmp
exit $failed
