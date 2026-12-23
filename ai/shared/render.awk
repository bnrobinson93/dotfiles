# Renders an ai/shared agent or skill file for one harness.
#
#   awk -v harness=pi|opencode -v skills=DIR [-v model=M -v thinking=T] -f render.awk FILE
#
# {{skills}} becomes DIR. {{#pi}}...{{/pi}} and {{#opencode}}...{{/opencode}} keep their text for
# that harness only, inline or with each marker on its own line; inline text cannot contain "{".
# An agent's header gives `model` then `thinking`, which OpenCode writes as model#thinking.

BEGIN {
  other = harness == "pi" ? "opencode" : "pi"
  other_inline = "[{][{]#" other "[}][}][^{]*[{][{]/" other "[}][}]"
  own_marker = "[{][{][#/]" harness "[}][}]"
}

$0 == "{{#" other "}}" { skip = 1; next }
$0 == "{{/" other "}}" { skip = 0; next }
skip || $0 == "{{#" harness "}}" || $0 == "{{/" harness "}}" { next }

/^---$/ { fences++ }

fences == 1 && /^model: / {
  source_model = substr($0, 8)
  next
}
fences == 1 && /^thinking: / {
  level = substr($0, 11)
  if (harness == "pi") {
    print "model: " (model != "" ? model : source_model)
    print "thinking: " (thinking != "" ? thinking : level)
  } else if (model != "") {
    # A model override without a level may name a model that has no such variant.
    print "model: " model (thinking != "" ? "#" thinking : "")
  } else {
    print "model: " source_model "#" level
  }
  next
}

{
  gsub(other_inline, "")
  gsub(own_marker, "")
  gsub(/[{][{]skills[}][}]/, skills)
  print
}
