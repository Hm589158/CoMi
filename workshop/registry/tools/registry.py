#!/usr/bin/env python3
"""CoMI Workshop registry tool (used by the registry's CI and by maintainers).

    python3 tools/registry.py check                 schema + rules for every file, index.json up to date
    python3 tools/registry.py build                 write index.json from registry.json, mods/, blocklist.json
    python3 tools/registry.py packages OUT_DIR [--base REF]
                                                    fetch the packages of every version (or only the versions
                                                    added since git REF), check size, SHA-256 and the archive,
                                                    and list them in OUT_DIR/packages.txt for the game's own
                                                    validator (mod_cli.gd validate) to check next
Options: --root DIR (the registry folder, default: this tool's parent).

The JSON Schemas in schema/ are the reference for the format; the game reads the same format with
addons/modkit/workshop_index.gd. Passing these checks means a package is well formed and matches its
listing. It does NOT mean its code is safe: script mods run with the game's rights (see README.md).
Needs Python 3.9+ and the `jsonschema` package (pip install jsonschema).
"""
import argparse
import hashlib
import io
import json
import os
import re
import subprocess
import sys
import urllib.request
import zipfile

try:
    import jsonschema
    from referencing import Registry, Resource
except ImportError:  # pragma: no cover
    sys.exit("needs the jsonschema package: pip install jsonschema")

DEFAULT_HOSTS = ["raw.githubusercontent.com", "github.com", "objects.githubusercontent.com",
                 "release-assets.githubusercontent.com", "codeload.github.com"]
CODE_TYPES = {"script", "overhaul", "total_conversion"}
NATIVE_EXT = {"gdextension", "so", "dll", "dylib", "wasm", "jar", "aar", "apk", "exe", "framework", "a", "lib"}
SCRIPT_EXT = {"gd", "gdc", "gde", "cs"}
MAX_PACKAGE = 536870912
MAX_FILE = 134217728
MAX_FILES = 20000
MAX_RATIO = 200


# ---------------------------------------------------------------- semantic versions (as ModSemVer)
def sv_parse(text):
    s = text.strip()
    if s.startswith("v"):
        s = s[1:]
    if not s:
        return None
    build = pre = ""
    if "+" in s:
        s, build = s.split("+", 1)
    if "-" in s:
        s, pre = s.split("-", 1)
        if not pre:
            return None
    parts = s.split(".")
    if not 1 <= len(parts) <= 3:
        return None
    nums = [0, 0, 0]
    for i, p in enumerate(parts):
        if not re.fullmatch(r"[+-]?[0-9]+", p) or int(p) < 0:
            return None
        nums[i] = int(p)
    return (nums[0], nums[1], nums[2], pre)


def sv_cmp(a, b):
    for x, y in zip(a[:3], b[:3]):
        if x != y:
            return -1 if x < y else 1
    pa, pb = a[3], b[3]
    if pa == pb:
        return 0
    if pa == "":
        return 1
    if pb == "":
        return -1
    xa, xb = pa.split("."), pb.split(".")
    for i in range(min(len(xa), len(xb))):
        if xa[i] == xb[i]:
            continue
        na, nb = xa[i].isdigit(), xb[i].isdigit()
        if na and nb:
            return -1 if int(xa[i]) < int(xb[i]) else 1
        if na != nb:
            return -1 if na else 1
        return -1 if xa[i] < xb[i] else 1
    return (len(xa) > len(xb)) - (len(xa) < len(xb))


def _wild_span(tok):
    nums = []
    for p in tok.split("."):
        if p in ("x", "X", "*"):
            break
        if not re.fullmatch(r"[+-]?[0-9]+", p):
            return None
        nums.append(int(p))
    if not nums:
        return [(">=", (0, 0, 0, ""))]
    if len(nums) >= 3:
        return [("=", (nums[0], nums[1], nums[2], ""))]
    lo = (nums[0], nums[1] if len(nums) > 1 else 0, 0, "")
    hi = (nums[0] + 1, 0, 0, "") if len(nums) == 1 else (nums[0], nums[1] + 1, 0, "")
    return [(">=", lo), ("<", hi)]


def _zero(tok):
    return tok.replace("x", "0").replace("X", "0").replace("*", "0")


def _comparator(tok):
    op = ""
    for o in (">=", "<=", ">", "<", "=", "^", "~"):
        if tok.startswith(o):
            op, tok = o, tok[len(o):]
            break
    if not tok:
        return None
    wild = any(c in tok for c in "xX*") or len(tok.split(".")) < 3
    if op in ("^", "~"):
        base = sv_parse(_zero(tok))
        if base is None:
            return None
        given = len(tok.split("."))
        if op == "^":
            if base[0] > 0 or given == 1:
                hi = (base[0] + 1, 0, 0, "")
            elif base[1] > 0 or given == 2:
                hi = (0, base[1] + 1, 0, "")
            else:
                hi = (0, 0, base[2] + 1, "")
        else:
            hi = (base[0] + 1, 0, 0, "") if given == 1 else (base[0], base[1] + 1, 0, "")
        return [(">=", base), ("<", hi)]
    if wild and op in ("", "="):
        return _wild_span(tok)
    v = sv_parse(_zero(tok))
    return None if v is None else [(op or "=", v)]


def sv_range(text):
    out = []
    for part in text.split("||"):
        p = part.strip()
        if p in ("", "*", "x", "X"):
            out.append([])
            continue
        if " - " in p:
            lo_t, hi_t = p.split(" - ", 1)
            lo = sv_parse(_zero(lo_t.strip()))
            hic = _wild_span(hi_t.strip())
            if lo is None or sv_parse(_zero(hi_t.strip())) is None or not hic:
                return None
            upper = hic[-1] if len(hic) > 1 else ("<=", hic[0][1])
            out.append([(">=", lo), upper])
            continue
        comps = []
        for tok in p.split():
            c = _comparator(tok)
            if c is None:
                return None
            comps.extend(c)
        out.append(comps)
    return out or None


def sv_satisfies(version, range_text):
    v = sv_parse(version)
    sets = sv_range(range_text)
    if v is None or sets is None:
        return False
    for comps in sets:
        if all({"=": lambda r: r == 0, ">": lambda r: r > 0, ">=": lambda r: r >= 0, "<": lambda r: r < 0,
                "<=": lambda r: r <= 0}[op](sv_cmp(v, ver)) for op, ver in comps):
            return True
    return False


# ---------------------------------------------------------------- loading
class Problems:
    def __init__(self):
        self.errors, self.warnings = [], []

    def err(self, where, text):
        self.errors.append(f"{where}: {text}")

    def warn(self, where, text):
        self.warnings.append(f"{where}: {text}")


def read_json(path, probs):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError) as e:
        probs.err(os.path.basename(path), f"not readable JSON ({e})")
        return None


def schemas(root):
    store = {}
    for name in os.listdir(os.path.join(root, "schema")):
        if name.endswith(".schema.json"):
            with open(os.path.join(root, "schema", name), encoding="utf-8") as f:
                s = json.load(f)
            store[s["$id"]] = s
            store[name] = s
    reg = Registry().with_resources([(k, Resource.from_contents(v)) for k, v in store.items() if k.startswith("https://")])
    return {k: jsonschema.Draft202012Validator(v, registry=reg) for k, v in store.items() if not k.startswith("https://")}


def schema_errors(validator, data):
    return [f"{'/'.join(str(p) for p in e.absolute_path) or '(top)'}: {e.message}"
            for e in sorted(validator.iter_errors(data), key=lambda e: list(e.absolute_path))]


def load(root):
    probs = Problems()
    val = schemas(root)
    reg = read_json(os.path.join(root, "registry.json"), probs)
    if reg is not None:
        for e in schema_errors(val["registry.schema.json"], reg):
            probs.err("registry.json", e)
    block = read_json(os.path.join(root, "blocklist.json"), probs)
    if block is not None:
        for e in schema_errors(val["blocklist.schema.json"], block):
            probs.err("blocklist.json", e)
    mods = []
    mdir = os.path.join(root, "mods")
    for name in sorted(os.listdir(mdir)) if os.path.isdir(mdir) else []:
        if not name.endswith(".json"):
            continue
        m = read_json(os.path.join(mdir, name), probs)
        if m is None:
            continue
        errs = schema_errors(val["mod.schema.json"], m)
        for e in errs:
            probs.err("mods/" + name, e)
        if not errs:
            check_mod(m, name, reg or {}, probs)
            mods.append(m)
    if block is not None and not schema_errors(val["blocklist.schema.json"], block):
        for i, b in enumerate(block["entries"]):
            if sv_range(b["versions"]) is None:
                probs.err("blocklist.json", f"entries/{i}: bad version range {b['versions']!r}")
    ids = {m["id"] for m in mods}
    for m in mods:
        for v in m["versions"]:
            for dep in v.get("dependencies", {}):
                if dep not in ids:
                    probs.err(f"mods/{m['id']}.json", f"{v['version']}: depends on {dep}, which is not in the registry")
    return probs, val, reg, mods, block


def check_mod(m, name, reg, probs):
    where = "mods/" + name
    if name != m["id"] + ".json":
        probs.err(where, f"the file must be named {m['id']}.json")
    hosts = set(DEFAULT_HOSTS) | set(reg.get("download_hosts", []))
    seen = set()
    for v in m["versions"]:
        ver = v["version"]
        if ver in seen:
            probs.err(where, f"version {ver} is listed twice")
        seen.add(ver)
        for key in ("game_version", "api_version"):
            if sv_range(v[key]) is None:
                probs.err(where, f"{ver}: {key} {v[key]!r} is not a version range")
        for key in ("dependencies", "optional_dependencies", "conflicts"):
            for dep, rng in v.get(key, {}).items():
                if sv_range(rng) is None:
                    probs.err(where, f"{ver}: {key}.{dep} {rng!r} is not a version range")
                if dep == m["id"]:
                    probs.err(where, f"{ver}: a mod cannot list itself in {key}")
        host = v["url"].split("://", 1)[1].split("/", 1)[0].split(":", 1)[0].lower()
        if host not in hosts:
            probs.err(where, f"{ver}: packages must come from {', '.join(sorted(hosts))} (not {host})")
        if not v["url"].lower().split("?", 1)[0].endswith("." + v["format"]):
            probs.warn(where, f"{ver}: the link does not end in .{v['format']}")
        if m["type"] in CODE_TYPES and v.get("review", {}).get("status") == "reviewed" and not v["review"].get("by"):
            probs.err(where, f"{ver}: a review needs the reviewer (review.by)")
    for key in ("icon",):
        if key in m:
            h = m[key].split("://", 1)[1].split("/", 1)[0].lower()
            if h not in hosts:
                probs.err(where, f"{key} must come from {', '.join(sorted(hosts))}")


def build_index(reg, mods, block):
    return {"format": 1, "registry": reg, "mods": sorted(mods, key=lambda m: m["id"]), "blocklist": block["entries"]}


def dump(index):
    return json.dumps(index, ensure_ascii=False, separators=(",", ":"), sort_keys=False) + "\n"


# ---------------------------------------------------------------- packages
def fetch(url, reg, root):
    """The package bytes: a link into this registry's own repository is read from the checkout."""
    repo, branch = reg.get("repository", ""), reg.get("branch", "main")
    own = f"https://raw.githubusercontent.com/{repo}/{branch}/"
    if repo and url.startswith(own):
        rel = url[len(own):]
        path = os.path.normpath(os.path.join(root, rel))
        if not path.startswith(os.path.abspath(root)) or ".." in rel.split("/"):
            raise ValueError("the link climbs out of the registry")
        with open(path, "rb") as f:
            return f.read()
    req = urllib.request.Request(url, headers={"User-Agent": "CoMI-Workshop-Registry-CI"})
    with urllib.request.urlopen(req, timeout=120) as r:
        data = r.read(MAX_PACKAGE + 1)
    if len(data) > MAX_PACKAGE:
        raise ValueError("larger than 512 MB")
    return data


def check_zip(data, m, v):
    """The archive matches its listing and is safe to unpack (the game checks again on install)."""
    errs = []
    try:
        z = zipfile.ZipFile(io.BytesIO(data))
    except zipfile.BadZipFile:
        return ["not a ZIP archive"]
    infos = [i for i in z.infolist() if not i.filename.endswith("/")]
    if len(infos) > MAX_FILES:
        errs.append(f"{len(infos)} files (at most {MAX_FILES})")
    total = 0
    for i in infos:
        n = i.filename
        segs = n.split("/")
        if n.startswith(("/", "\\")) or "\\" in n or ":" in n or ".." in segs or "" in segs or "." in segs:
            errs.append(f"{n}: unsafe path")
        if i.flag_bits & 1:
            errs.append(f"{n}: encrypted")
        if i.compress_type not in (0, 8):
            errs.append(f"{n}: unsupported compression")
        if i.file_size > MAX_FILE:
            errs.append(f"{n}: larger than 128 MB")
        if i.file_size > 1048576 and i.file_size > max(1, i.compress_size) * MAX_RATIO:
            errs.append(f"{n}: expands {i.file_size // max(1, i.compress_size)}x (a ZIP bomb?)")
        ext = n.rsplit(".", 1)[-1].lower() if "." in n else ""
        if ext in NATIVE_EXT:
            errs.append(f"{n}: native libraries are never loaded from mods")
        if ext in SCRIPT_EXT and m["type"] not in CODE_TYPES:
            errs.append(f"{n}: a {m['type']} mod cannot contain scripts")
        total += i.file_size
    if total > MAX_PACKAGE:
        errs.append("unpacked size larger than 512 MB")
    names = {i.filename for i in infos}
    mpath = "mod.json" if "mod.json" in names else f"mods/{m['id']}/mod.json"
    if mpath not in names:
        return errs + ["no mod.json at the root or under mods/<id>/"]
    try:
        man = json.loads(z.read(mpath).decode("utf-8"))
    except ValueError:
        return errs + ["its mod.json is not valid JSON"]
    for key, want in (("id", m["id"]), ("version", v["version"]), ("type", m["type"])):
        if man.get(key) != want:
            errs.append(f"mod.json {key} is {man.get(key)!r}; the listing says {want!r}")
    for key in ("dependencies", "conflicts"):
        if man.get(key, {}) != v.get(key, {}):
            errs.append(f"mod.json {key} {man.get(key, {})} differ from the listing's {v.get(key, {})}")
    return errs


def changed_versions(root, base):
    """(id, version) pairs added since git ref `base` (None: every version)."""
    if not base:
        return None
    out = set()
    for name in os.listdir(os.path.join(root, "mods")):
        if not name.endswith(".json"):
            continue
        rel = os.path.relpath(os.path.join(root, "mods", name), root_of_git(root))
        try:
            old = json.loads(subprocess.run(["git", "show", f"{base}:{rel}"], capture_output=True, check=True,
                                            cwd=root_of_git(root)).stdout)
            had = {v["version"]: v for v in old.get("versions", [])}
        except (subprocess.CalledProcessError, ValueError):
            had = {}
        with open(os.path.join(root, "mods", name), encoding="utf-8") as f:
            cur = json.load(f)
        for v in cur.get("versions", []):
            if v["version"] not in had or {k: had[v["version"]].get(k) for k in ("url", "sha256", "size")} != {k: v.get(k) for k in ("url", "sha256", "size")}:
                out.add((cur["id"], v["version"]))
    return out


def root_of_git(root):
    return subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True, cwd=root).stdout.strip() or root


def check_packages(root, reg, mods, out_dir, base):
    probs = Problems()
    want = changed_versions(root, base)
    os.makedirs(out_dir, exist_ok=True)
    listed = []
    for m in mods:
        for v in m["versions"]:
            if v.get("withdrawn") or (want is not None and (m["id"], v["version"]) not in want):
                continue
            where = f"{m['id']} {v['version']}"
            try:
                data = fetch(v["url"], reg, root)
            except Exception as e:  # noqa: BLE001 (any network or file problem is reported)
                probs.err(where, f"cannot fetch {v['url']} ({e})")
                continue
            if len(data) != v["size"]:
                probs.err(where, f"the file has {len(data)} bytes; the listing says {v['size']}")
            sha = hashlib.sha256(data).hexdigest()
            if sha != v["sha256"]:
                probs.err(where, f"SHA-256 is {sha}; the listing says {v['sha256']}")
            if v["format"] == "zip":
                for e in check_zip(data, m, v):
                    probs.err(where, e)
            path = os.path.join(out_dir, f"{m['id']}-{v['version']}.{v['format']}")
            with open(path, "wb") as f:
                f.write(data)
            listed.append(path)
    with open(os.path.join(out_dir, "packages.txt"), "w", encoding="utf-8") as f:
        f.write("".join(p + "\n" for p in listed))
    return probs, listed


# ---------------------------------------------------------------- main
def report(probs, ok_text):
    for w in probs.warnings:
        print("warning: " + w)
    for e in probs.errors:
        print("error: " + e)
        if os.environ.get("GITHUB_ACTIONS"):
            print(f"::error::{e}")
    print(ok_text if not probs.errors else f"FAILED ({len(probs.errors)} errors)")
    return 0 if not probs.errors else 1


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("check")
    sub.add_parser("build")
    pk = sub.add_parser("packages")
    pk.add_argument("out")
    pk.add_argument("--base", default="")
    a = ap.parse_args(argv)
    probs, val, reg, mods, block = load(a.root)
    if a.cmd == "build":
        if probs.errors:
            return report(probs, "")
        index = build_index(reg, mods, block)
        errs = schema_errors(val["index.schema.json"], index)
        for e in errs:
            probs.err("index.json", e)
        if not errs:
            with open(os.path.join(a.root, "index.json"), "w", encoding="utf-8") as f:
                f.write(dump(index))
        return report(probs, f"index.json: {len(mods)} mods, {len(block['entries'])} blocklist entries")
    if a.cmd == "check":
        if not probs.errors:
            index = build_index(reg, mods, block)
            for e in schema_errors(val["index.schema.json"], index):
                probs.err("index.json", e)
            path = os.path.join(a.root, "index.json")
            current = ""
            if os.path.exists(path):
                with open(path, encoding="utf-8") as f:
                    current = f.read()
            if current != dump(index):
                probs.err("index.json", "out of date: run `python3 tools/registry.py build` and commit it")
        return report(probs, f"REGISTRY CHECK: PASS ({len(mods)} mods)")
    if a.cmd == "packages":
        if probs.errors:
            return report(probs, "")
        pp, listed = check_packages(a.root, reg, mods, a.out, a.base)
        return report(pp, f"PACKAGES: PASS ({len(listed)} checked)")
    return 2


if __name__ == "__main__":
    sys.exit(main())
