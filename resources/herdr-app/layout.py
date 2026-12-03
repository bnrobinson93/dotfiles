"""Write layouts/main-jj.json: Herdr's shipped main layout with the jj mods swapped in.

Built from main each run, so it follows Herdr's updates to main. A theme picked on main-jj
(the theme menu writes the shown layout's root) is carried over.
"""

import json
import sys

home = sys.argv[1]
src, dest = f"{home}/layouts/main.json", f"{home}/layouts/main-jj.json"


def rewrite(node):
    if node.get("id") == "sidebar-lists":
        return {
            "id": "spaces",
            "type": "block",
            "content": {"mod": "better-sidebar", "props": {"view": "lists"}},
        }
    if node.get("type") == "block" and node.get("content", {}).get("mod") == "changes":
        node["content"] = {"mod": "jj-changes"}
    children = node.get("children")
    if children:
        node["children"] = [rewrite(c) for c in children]
    return node


layout = rewrite(json.load(open(src)))
# space-mru's tracker: it draws nothing, but must be in the layout to see every space change.
layout.setdefault("floating", []).append(
    {"id": "space-mru-track", "content": {"mod": "space-mru", "props": {"role": "track"}}}
)
try:
    theme = json.load(open(dest)).get("theme")
    if theme:
        layout["theme"] = theme
except FileNotFoundError:
    pass
json.dump(layout, open(dest, "w"), indent=2)
print(f"wrote {dest}")
