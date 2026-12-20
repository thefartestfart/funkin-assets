"""
build_cache.py - makes tools/build_assets.py only redo pictures and sounds that are new or changed.

Each time the build cuts up a picture, packs a spritesheet or copies a sound, this remembers:
  - the source files it read (path, size and modified time),
  - the files it wrote (upload/... and src/shared/...),
  - the asset keys it added to AssetIds.luau.
The next run skips that work when the sources are the same and the files it wrote are all still
there, and just adds the same asset keys again. The record lives in .build_cache.json next to the
tools folder (it is only useful on the computer that made it, so it isn't kept in git).

It also stops one bad file from ending the whole build: an error while handling one picture or
sound is printed with "!! FAILED" and the build carries on with the rest.

Run the build with --full to ignore the record and redo everything.
"""

import hashlib
import inspect
import json
import os
import shutil
import traceback

CACHE_NAME = ".build_cache.json"
FORMAT = 1

_state = {
    "enabled": True,
    "old": {},
    "new": {},
    "stack": [],  # one list of written files per wrapped call that is running
    "hits": 0,
    "misses": 0,
    "failed": [],
    "code": "",
}


def _sig(path):
    st = os.stat(path)
    return [path, st.st_size, st.st_mtime_ns]


def _sigs(paths):
    out = []
    for p in paths:
        if p and os.path.isfile(p):
            out.append(_sig(p))
        else:
            out.append([p, -1, -1])
    return out


def _record_output(path):
    for outs in _state["stack"]:
        outs.append(path)


def _find_ids(args, kwargs):
    for a in list(args) + list(kwargs.values()):
        if isinstance(a, dict) and "Images" in a and "Sounds" in a:
            return a
    return None


def _wrap(g, name, key_fn, upload_dir, clean):
    fn = g[name]

    def final_path(p):
        # files in upload/ are renamed to their clean names at the end of the run
        p = os.path.abspath(p)
        if p.startswith(os.path.abspath(upload_dir) + os.sep):
            return os.path.join(os.path.dirname(p), clean(os.path.basename(p)))
        return p

    def wrapper(*args, **kwargs):
        ids = _find_ids(args, kwargs)
        key, sources = None, []
        try:
            key, sources = key_fn(*args, **kwargs)
            if key is not None:
                key = name + "|" + _state["code"] + "|" + key
        except Exception:
            key = None
        if key is not None and ids is not None and _state["enabled"]:
            ent = _state["old"].get(key)
            if (
                ent
                and ent["src"] == _sigs(sources)
                and all(os.path.isfile(p) for p in ent["out"])
            ):
                for section in ("Images", "Sounds"):
                    ids[section].extend(ent["ids"].get(section, []))
                _state["new"][key] = ent
                _state["hits"] += 1
                return ent["result"]
        before = {s: len(ids[s]) for s in ("Images", "Sounds")} if ids is not None else None
        outs = []
        _state["stack"].append(outs)
        try:
            result = fn(*args, **kwargs)
        except Exception as e:
            what = key.split("|", 2)[-1] if key else name
            print(f"!! FAILED {name} ({what}): {type(e).__name__}: {e}")
            print("   " + traceback.format_exc().strip().splitlines()[-2].strip())
            _state["failed"].append(what)
            result = False
        finally:
            _state["stack"].pop()
            # the files written here also count for any wrapped call this one is inside
            for outs_above in _state["stack"]:
                outs_above.extend(outs)
        _state["misses"] += 1
        if key is not None and ids is not None and result is True:
            _state["new"][key] = {
                "src": _sigs(sources),
                "out": sorted({final_path(p) for p in outs}),
                "ids": {s: list(ids[s][before[s]:]) for s in ("Images", "Sounds")},
                "result": result,
            }
        return result

    wrapper.__wrapped__ = fn
    g[name] = wrapper


def _image_key(img):
    h = hashlib.md5()
    h.update(f"{img.mode}{img.size}".encode())
    h.update(img.tobytes())
    return h.hexdigest()


def install(g, project_dir, full=False):
    """Wraps build_assets' picture, spritesheet and sound steps (g is its globals())."""
    path = os.path.join(project_dir, CACHE_NAME)
    _state["path"] = path
    _state["enabled"] = not full
    if not full and os.path.isfile(path):
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
            if data.get("format") == FORMAT:
                _state["old"] = data.get("entries", {})
        except (ValueError, OSError):
            _state["old"] = {}

    # a change to the code that cuts and packs pictures (or to the name rules) redoes everything
    h = hashlib.md5()
    for fname in ("build_atlas_from", "build_image", "build_grid", "build_animate", "build_packer", "copy_audio",
                  "write_packed_atlas", "save_pages", "save_png", "shelf_pack", "parse_sparrow", "parse_packer",
                  "key_for", "write_module", "flatten_timeline", "write_music_meta", "clean_upload_names"):
        if fname in g:
            try:
                h.update(inspect.getsource(g[fname]).encode())
            except (OSError, TypeError):
                pass
    names_py = os.path.join(os.path.dirname(os.path.abspath(__file__)), "names.py")
    if os.path.isfile(names_py):
        with open(names_py, "rb") as f:
            h.update(f.read())
    h.update(repr((g.get("MAX_PAGE"), g.get("PADDING"))).encode())
    _state["code"] = h.hexdigest()[:12]

    find = g["find_in_build"]
    upload_dir = g["UPLOAD"]
    clean = g["clean"]

    # every file written while a wrapped step runs is remembered as that step's output
    save_png = g["save_png"]

    def save_png_tracked(img, p):
        save_png(img, p)
        _record_output(p)

    g["save_png"] = save_png_tracked
    write_module = g["write_module"]

    def write_module_tracked(rel, text):
        out = write_module(rel, text)
        _record_output(out)
        return out

    g["write_module"] = write_module_tracked
    copyfile = shutil.copyfile

    def copyfile_tracked(src, dst, *a, **kw):
        r = copyfile(src, dst, *a, **kw)
        if _state["stack"]:
            _record_output(dst)
        return r

    shutil.copyfile = copyfile_tracked

    def k_atlas_from(png, xml, rel, ids_needed):
        return f"{rel}|{png}|{xml}", [png, xml]

    def k_image(build, rel, ids_needed, img=None, source=None):
        if img is None:
            png = find(build, rel, ".png")
            return f"{rel}|{png}", [png]
        return f"{rel}|{source}|{_image_key(img)}", []

    def k_grid(build, rel, frame_w, frame_h, ids_needed, png=None):
        png = png or find(build, rel, ".png")
        return f"{rel}|{frame_w}|{frame_h}|{png}", [png]

    def k_animate(build, rel, ids_needed, symbol_anims=None, element_scales=None, anim_path=None, tint_layers=None):
        anim_path = anim_path or find(build, rel + "/Animation", ".json")
        if not anim_path:
            return None, []
        folder = os.path.dirname(anim_path)
        files = sorted(os.path.join(folder, n) for n in os.listdir(folder))
        extra = json.dumps([symbol_anims, element_scales, tint_layers], sort_keys=True, default=str)
        return f"{rel}|{anim_path}|{extra}", files

    def k_packer(build, rel, ids_needed, png=None, txt=None):
        png = png or find(build, rel, ".png")
        txt = txt or find(build, rel, ".txt")
        return f"{rel}|{png}|{txt}", [png, txt]

    def k_audio(build, rel, name, ids_needed):
        src = None
        for ext in (".ogg", ".mp3", ".wav"):
            src = find(build, rel, ext)
            if src:
                break
        meta = find(build, rel + "-metadata", ".json")
        return f"{rel}|{name}|{src}", [src, meta]

    for name, key_fn in (
        ("build_atlas_from", k_atlas_from),
        ("build_image", k_image),
        ("build_grid", k_grid),
        ("build_animate", k_animate),
        ("build_packer", k_packer),
        ("copy_audio", k_audio),
    ):
        if name in g:
            _wrap(g, name, key_fn, upload_dir, clean)


def step(fn, *args, **kwargs):
    """Runs one part of the build; an error there is printed and the rest of the build goes on."""
    try:
        return fn(*args, **kwargs)
    except Exception as e:
        print(f"!! FAILED {getattr(fn, '__name__', fn)}: {type(e).__name__}: {e}")
        traceback.print_exc()
        _state["failed"].append(getattr(fn, "__name__", str(fn)))
        return False


def finish():
    """Saves the record and prints how much was skipped."""
    path = _state.get("path")
    if path:
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump({"format": FORMAT, "entries": _state["new"]}, f)
        os.replace(tmp, path)
    print(f"ok {_state['hits']} file(s) unchanged since the last run and skipped, {_state['misses']} made now")
    if _state["failed"]:
        print(f"!! {len(_state['failed'])} step(s) failed and were skipped (see !! FAILED above):")
        for w in _state["failed"]:
            print("   ", w)
    return not _state["failed"]
