"""Find files and folders whose paths are the same except for capital letters.

Windows (and macOS by default) treat characters_BOY_1.png and characters_boy_1.png as the same
file, so a zip holding both asks to overwrite one with the other when you unzip it. build_assets.py
runs this at the end and stops with an error if it finds any. You can also run it by itself:

    python tools/check_case.py            (checks the whole funkin-roblox folder)
    python tools/check_case.py SOME/FOLDER
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SKIP_DIRS = {"__pycache__", ".git"}


def find_case_clashes(root: str) -> list[list[str]]:
    seen: dict[str, list[str]] = {}
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in dirnames + filenames:
            rel = os.path.relpath(os.path.join(dirpath, name), root).replace(os.sep, "/")
            seen.setdefault(rel.lower(), []).append(rel)
    return sorted(sorted(v) for v in seen.values() if len(v) > 1)


def report(root: str) -> bool:
    clashes = find_case_clashes(root)
    if not clashes:
        print(f"No file names that differ only by capital letters in {root}")
        return True
    print(f"!! {len(clashes)} name(s) in {root} differ only by capital letters, so Windows "
          "can't keep both:")
    for group in clashes:
        print("    " + "  vs  ".join(group))
    print("!! Give one side a different name (see PATH_CLASHES in tools/names.py) and build again.")
    return False


if __name__ == "__main__":
    sys.exit(0 if report(sys.argv[1] if len(sys.argv) > 1 else ROOT) else 1)
