function commit --description 'AI-generated commit message'
    argparse d/dry-run 'm/message=' -- $argv
    or return 1

    set -l dry_run false
    if set -q _flag_dry_run
        set dry_run true
    end

    set -l custom_message ""
    if set -q _flag_message
        set custom_message $_flag_message
    end

    set -l kind (__vcs kind)
    or begin
        echo "Error: Not in a git or jj repository"
        return 1
    end

    set -l diff_content (__vcs diff | string collect)

    if test -z "$diff_content"
        if test $kind = jj
            echo "Error: No changes in working copy"
        else
            echo "Error: No staged changes. Stage files with: git add <files>"
        end
        return 1
    end

    set -l commit_message ""

    if test -n "$custom_message"
        set commit_message $custom_message
    else if type -q pi
        echo "✓ Generating commit message..."

        set -l prompt "Generate a git commit message for these changes.

Rules:
- Conventional commit format: <type>(<scope>): <description>
- Scope is optional — omit unless changes are clearly scoped to one area
- Subject line: imperative mood, max 72 chars, no period
- No body unless the change genuinely needs explanation
- Output ONLY the commit message, nothing else

## Diff
$diff_content"

        set commit_message (printf "%s" "$prompt" | __pi_oneshot 2>/dev/null | string collect)

        # Extract the first Conventional Commit subject; models sometimes add analysis or markdown.
        set commit_message (printf "%s" "$commit_message" | awk '
            {
                line = $0
                sub(/^[[:space:]]*/, "", line)
                sub(/[[:space:]]*$/, "", line)
                sub(/^[-*][[:space:]]+/, "", line)
                if (line ~ /^[a-z][a-z0-9-]*(\\([^)]*\\))?!?:[[:space:]]+[^[:space:]]/) {
                    print line
                    exit
                }
            }' | string collect | string trim)
    end

    if test -z "$commit_message"
        echo "Error: Failed to generate commit message"
        return 1
    end

    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "Commit message:"
    echo "────────────────────────────────────────────────────"
    printf "%s\n" "$commit_message"
    echo "────────────────────────────────────────────────────"
    echo ""

    if test "$dry_run" = true
        echo "Dry run — no commit created"
        return 0
    end

    while true
        read -P "Commit? [Y/n/e(dit)]: " -l confirm
        switch $confirm
            case "" Y y
                break
            case e E
                set -l temp_file (mktemp)
                printf "%s\n" "$commit_message" >$temp_file

                set -l editor_cmd
                if test -n "$VISUAL"
                    set editor_cmd (string split ' ' -- $VISUAL)
                else if test -n "$EDITOR"
                    set editor_cmd (string split ' ' -- $EDITOR)
                else
                    set editor_cmd vim
                end

                $editor_cmd -- $temp_file
                set commit_message (string trim (string collect <$temp_file))
                rm $temp_file

                echo ""
                echo "────────────────────────────────────────────────────"
                printf "%s\n" "$commit_message"
                echo "────────────────────────────────────────────────────"
                echo ""
            case '*'
                echo "Cancelled."
                return 0
        end
    end

    if test $kind = jj
        jj commit -m "$commit_message"
    else
        git commit -m "$commit_message"
    end
end
