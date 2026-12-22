# Reads a prompt on stdin, writes the model's reply on stdout. Callers parse
# that reply, so the --no-* flags are load-bearing: with session, tools, context
# files, or skills left on, the same prompt answers differently per repo and per
# run. AI_SUMMARY_MODEL picks the model per machine (see conf.d/00-env.fish).
function __pi_oneshot
    set -l model anthropic/claude-sonnet-5-5
    set -q AI_SUMMARY_MODEL; and set model $AI_SUMMARY_MODEL
    pi --model $model \
        --no-session --no-tools --no-context-files \
        --no-skills --no-prompt-templates --no-extensions --print
end
