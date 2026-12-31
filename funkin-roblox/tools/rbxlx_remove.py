"""Remove modules (by their src path) from the place file: python3 tools/rbxlx_remove.py FunkinMenu.rbxlx src/shared/X/Y.luau ..."""
import sys
from patch_rbxlx import parse, find, inst_path

def main(place, files):
    text = open(place, encoding="utf-8").read()
    for rel in files:
        lines = text.splitlines(keepends=True)
        node = find(parse(lines), inst_path(rel))
        if node is None:
            print("not there", rel)
            continue
        del lines[node.start:node.end + 1]
        print("removed", rel)
        text = "".join(lines)
    open(place, "w", encoding="utf-8", newline="\n").write(text)

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
