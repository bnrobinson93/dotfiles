# uutils' cut -c counts bytes where GNU counts characters, so multibyte input
# truncates differently - accepted, it matches how Go indexes strings. sort is
# excluded: slower than GNU, and its collation changes sort | uniq output.
#
# No interactive guard, unlike the zsh side: agent tooling runs bash/zsh, so
# nothing but a human reaches this file.

if type -q coreutils
    for _uu in uniq tac base64 cut
        alias $_uu "coreutils $_uu"
    end
    set -e _uu
end
