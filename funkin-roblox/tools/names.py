"""Name cleaning: the same rules as src/shared/Engine/Names.luau (keep the two in step).

Every file the tool writes (upload pictures and sounds, AssetIds keys, the frame data
modules) goes through clean(), and the game cleans every name it looks up the same way,
so the game's own data can keep the original Funkin ids ("bf", "erect") while every
name you see and upload is the clean one.

Only whole name parts change: a name is split at capitals, digits, "-", "_", "/" and so
on, so "bfAndGF" becomes "boyAndGIRL" but "assets" or "classic" stay as they are. The
case of each part is kept (BF -> BOY, Bf -> Boy, bf -> boy).
A few swear words are also replaced inside parts (see INSIDE).
"""

# whole parts (compared lower case)
WORDS = {
    "erect": "harder",
    "girlfriend": "girl",
    "girlfriends": "girls",
    "gf": "girl",
    "boyfriend": "boy",
    "boyfriends": "boys",
    "bf": "boy",
    "shit": "meh",
    "dipshit": "dummy",
}

# parts written as one word in Funkin's files (compared lower case)
JOINED = {
    "bfpixel": "boypixel",
    "gfpixel": "girlpixel",
    "freeplayerect": "freeplayharder",
}


# Swear words taken out wherever they appear inside a part, not only as a whole part
# (Pissaura -> Concordiaaura, SUPERFUCKYOU -> SUPERFREAKYOU). The case of the matched letters is kept.
# Longer words first, so "fucking" becomes "freaking" and not "freaking" by way of "fuck".
INSIDE = (
    ("fucking", "freaking"),
    ("fuck", "freak"),
    ("piss", "concordia"),
)


def _inside(part):
    low = part.lower()
    if not any(w in low for w, _ in INSIDE):
        return part
    out = []
    i = 0
    while i < len(part):
        for w, new in INSIDE:
            if low.startswith(w, i):
                out.append(_match_case(new, part[i:i + len(w)]))
                i += len(w)
                break
        else:
            out.append(part[i])
            i += 1
    return "".join(out)


# Exact-case parts that, inside a path or an asset key (right after "/" or "_"), would clean
# to a name that only differs by case from another file's: Funkin has both
# characters/BOYFRIEND (a spritesheet) and characters/bf (an Adobe Animate atlas), and both
# would become characters_BOY / characters_boy, which Windows sees as the same file.
PATH_CLASHES = {
    "BOYFRIEND": "BOYCLASSIC",
}


def _split(name):
    """Split a name into parts the same way Names.luau does."""
    parts = []
    i, n = 0, len(name)
    while i < n:
        c = name[i]
        if c.isascii() and c.isupper():
            j = i
            while j < n and name[j].isascii() and name[j].isupper():
                j += 1
            if j < n and name[j].isascii() and name[j].islower():
                if j - i > 1:
                    j -= 1  # the last capital starts the next word
                else:
                    while j < n and name[j].isascii() and name[j].islower():
                        j += 1
        elif c.isascii() and c.islower():
            j = i
            while j < n and name[j].isascii() and name[j].islower():
                j += 1
        elif c.isascii() and c.isdigit():
            j = i
            while j < n and name[j].isascii() and name[j].isdigit():
                j += 1
        else:
            j = i
            while j < n and not (name[j].isascii() and name[j].isalnum()):
                j += 1
        parts.append(name[i:j])
        i = j
    return parts


def _match_case(word, like):
    if len(like) > 1 and like.isupper():
        return word.upper()
    if like[:1].isupper():
        return word[:1].upper() + word[1:]
    return word


def clean(name):
    """Return the clean version of a name (or path)."""
    out = []
    prev = ""
    for part in _split(name):
        low = part.lower()
        if part in PATH_CLASHES and prev[-1:] in ("/", "_"):
            out.append(PATH_CLASHES[part])
        else:
            new = WORDS.get(low) or JOINED.get(low)
            out.append(_match_case(new, part) if new else _inside(part))
        prev = part
    return "".join(out)


def clean_path(path):
    return "/".join(clean(p) for p in path.replace("\\", "/").split("/"))


def _is_word_char(c):
    return c.isascii() and c.isalnum()


def _is_hex_run(run):
    return all(c in "0123456789abcdefABCDEF" for c in run)


# whole phrases in shown text (any case, with or without the space): "Blue Balls" reads "Deaths"
PHRASES = (
    (r"(?<![A-Za-z])blue[ _-]?balled(?![A-Za-z])", "died"),
    (r"(?<![A-Za-z])blue[ _-]?balls(?![A-Za-z])", "deaths"),
    (r"(?<![A-Za-z])blue[ _-]?ball(?![A-Za-z])", "death"),
)


def _phrases(text):
    import re
    for pat, new in PHRASES:
        text = re.sub(pat, lambda m, new=new: _match_case(new, m.group(0)), text, flags=re.IGNORECASE)
    return text


def clean_text(text):
    """clean() every word in a whole text (data, code, a chart), leaving colours and
    hex numbers alone: #BF5A3C, 0xBF5A3C and long hex runs like hashes stay as they are."""
    text = _phrases(text)
    out = []
    i, n = 0, len(text)
    while i < n:
        if not _is_word_char(text[i]):
            j = i
            while j < n and not _is_word_char(text[j]):
                j += 1
            out.append(text[i:j])
            i = j
            continue
        j = i
        while j < n and _is_word_char(text[j]):
            j += 1
        run = text[i:j]
        keep = (
            (i > 0 and text[i - 1] == "#")
            or (len(run) > 2 and run[0] == "0" and run[1] in "xX")
            or (len(run) >= 6 and _is_hex_run(run) and any(c.isdigit() for c in run))
        )
        if keep:
            out.append(run)
        elif i > 0 and text[i - 1] in "/_":
            out.append(clean(text[i - 1] + run)[1:])  # inside a path: PATH_CLASHES applies
        else:
            out.append(clean(run))
        i = j
    return "".join(out)


if __name__ == "__main__":
    import sys

    for arg in sys.argv[1:]:
        print(arg, "->", clean(arg))


# Words taken out of on-screen text (like the title screen's intro lines). Only the word
# goes; the rest of the line stays. A line left empty is dropped.
DROP_WORDS = ("penis", "ass")
import re  # noqa: E402
_DROP_RE = re.compile(r"(?i)(?<![A-Za-z])(?:" + "|".join(DROP_WORDS) + r")(?![A-Za-z])")


def drop_words(text):
    out = []
    for line in text.split("\n"):
        if not _DROP_RE.search(line):
            out.append(line)
            continue
        new = _DROP_RE.sub("", line)
        new = re.sub(r"[ \t]{2,}", " ", new)
        new = re.sub(r"[ \t]*--[ \t]*", "--", new).strip()
        if new.strip("- \t"):
            out.append(new)
    return "\n".join(out)
