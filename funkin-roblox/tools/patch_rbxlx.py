"""Puts changed and new modules from src/shared into FunkinMenu.rbxlx without Rojo, so a patch
ships the player's own place file with only those scripts changed.

  python tools/patch_rbxlx.py FunkinMenu.rbxlx src/shared/A.luau src/shared/B/init.luau ...

src/shared is ReplicatedStorage.Funkin (default.project.json). A folder with init.luau is a
ModuleScript of the folder's name; any other folder is a Folder. A module that is already in the
place gets its Source replaced; a new one is added (with any folders it needs) as the last child
of its parent. Nothing else in the file changes.
"""
import os
import re
import sys

ITEM_OPEN = re.compile(r'^(\s*)<Item class="(\w+)" referent="([^"]+)">\s*$')
ITEM_CLOSE = re.compile(r"^(\s*)</Item>\s*$")
NAME = re.compile(r'^\s*<string name="Name">(.*)</string>\s*$')


class Node:
    def __init__(self, cls, ref, indent, start):
        self.cls, self.ref, self.indent, self.start = cls, ref, indent, start
        self.name = None
        self.end = None
        self.children = []


def parse(lines):
    root = Node("root", "", "", -1)
    stack = [root]
    in_cdata = False
    for i, line in enumerate(lines):
        if in_cdata:
            if "]]>" in line:
                in_cdata = False
            continue
        if "<![CDATA[" in line and "]]>" not in line.split("<![CDATA[", 1)[1]:
            in_cdata = True
        m = ITEM_OPEN.match(line)
        if m:
            n = Node(m.group(2), m.group(3), m.group(1), i)
            stack[-1].children.append(n)
            stack.append(n)
            continue
        if ITEM_CLOSE.match(line) and len(stack) > 1:
            stack[-1].end = i
            stack.pop()
            continue
        m = NAME.match(line)
        if m and stack[-1].name is None:
            stack[-1].name = m.group(1)
    return root


def find(node, path):
    for part in path:
        node = next((c for c in node.children if c.name == part), None)
        if node is None:
            return None
    return node


def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def module_xml(indent, ref, name, source):
    assert "]]>" not in source
    return [f'{indent}<Item class="ModuleScript" referent="{ref}">\n',
            f"{indent}  <Properties>\n",
            f'{indent}    <string name="Name">{esc(name)}</string>\n',
            f'{indent}    <string name="Source"><![CDATA[{source}]]></string>\n',
            f"{indent}  </Properties>\n",
            f"{indent}</Item>\n"]


def folder_open(indent, ref, name):
    return [f'{indent}<Item class="Folder" referent="{ref}">\n',
            f"{indent}  <Properties>\n",
            f'{indent}    <string name="Name">{esc(name)}</string>\n',
            f"{indent}  </Properties>\n"]


def inst_path(rel):
    """src/shared/X/Y.luau -> [Funkin, X, Y] (and .../Y/init.luau -> [..., Y])"""
    parts = rel.split("/")
    assert parts[0] == "src" and parts[1] == "shared", rel
    parts = parts[2:]
    last = parts[-1][:-5]
    parts = parts[:-1] + ([] if last == "init" else [last])
    return ["ReplicatedStorage", "Funkin"] + parts


def main(place, files):
    text = open(place, encoding="utf-8").read()
    for rel in files:
        lines = text.splitlines(keepends=True)
        root = parse(lines)
        refs = [int(r) for r in re.findall(r'referent="(\d+)"', text)]
        next_ref = max(refs) + 1
        source = open(rel, encoding="utf-8").read().replace("\r\n", "\n")
        path = inst_path(rel)
        node = find(root, path)
        if node is not None:
            # replace the Source (one CDATA block inside its own Properties)
            body = "".join(lines[node.start:node.end + 1])
            m = re.search(r'(<string name="Source"><!\[CDATA\[)(.*?)(\]\]></string>)', body, re.S)
            assert m, rel
            new_body = body[:m.start(2)] + source + body[m.end(2):]
            # the first CDATA in the item is its own (children come after its Properties)
            child = body.find("<Item ", body.index("\n"))
            assert child < 0 or m.start() < child, rel
            lines[node.start:node.end + 1] = [new_body]
            print("changed", "/".join(path[2:]))
        else:
            # make the folders it needs, then the module, as the last child of its parent
            parent = root
            depth = 0
            for part in path[:-1]:
                n = find(parent, [part])
                if n is None:
                    break
                parent = n
                depth += 1
            missing = path[depth:-1]
            indent = parent.indent + "  "
            new = []
            for part in missing:
                new += folder_open(indent, next_ref, part)
                next_ref += 1
                indent += "  "
            if path[-1] in missing or not path[-1]:
                raise SystemExit("bad path " + rel)
            new += module_xml(indent, next_ref, path[-1], source)
            next_ref += 1
            for _ in missing:
                indent = indent[:-2]
                new.append(f"{indent}</Item>\n")
            lines[parent.end:parent.end] = new
            print("added", "/".join(path[2:]), "(new folders: " + ("/".join(missing) or "none") + ")")
        text = "".join(lines)
    open(place, "w", encoding="utf-8", newline="\n").write(text)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
