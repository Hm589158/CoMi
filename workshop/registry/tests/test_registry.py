"""Tests of tools/registry.py: python3 -m unittest discover -s tests (from the registry folder).

Each test builds a small registry in a temporary folder, so they need no network."""
import hashlib
import io
import json
import os
import shutil
import sys
import tempfile
import unittest
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, "tools"))
import registry  # noqa: E402

REPO = "someone/test-registry"
RAW = f"https://raw.githubusercontent.com/{REPO}/main/packages/"


def make_zip(files, deflate=True):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED if deflate else zipfile.ZIP_STORED) as z:
        for name, data in files.items():
            z.writestr(name, data)
    return buf.getvalue()


def manifest(mid, version="1.0.0", mtype="data", **extra):
    m = {"manifest_version": 1, "id": mid, "name": mid, "version": version, "type": mtype,
         "game_version": ">=0.19", "api_version": "^1"}
    m.update(extra)
    return json.dumps(m)


class Reg:
    """A registry in a temporary folder."""

    def __init__(self):
        self.root = tempfile.mkdtemp()
        shutil.copytree(os.path.join(ROOT, "schema"), os.path.join(self.root, "schema"))
        os.makedirs(os.path.join(self.root, "mods"))
        os.makedirs(os.path.join(self.root, "packages"))
        self.write("registry.json", {"name": "test", "repository": REPO, "branch": "main"})
        self.write("blocklist.json", {"entries": []})

    def write(self, rel, data):
        with open(os.path.join(self.root, rel), "w", encoding="utf-8") as f:
            json.dump(data, f)

    def package(self, name, data):
        with open(os.path.join(self.root, "packages", name), "wb") as f:
            f.write(data)
        return {"url": RAW + name, "sha256": hashlib.sha256(data).hexdigest(), "size": len(data), "format": "zip"}

    def mod(self, mid, versions, mtype="data", file=None, **extra):
        entry = {"id": mid, "name": mid, "summary": "s", "authors": ["a"], "type": mtype, "versions": versions}
        entry.update(extra)
        self.write(f"mods/{file or mid}.json", entry)

    def release(self, mid, version="1.0.0", mtype="data", files=None, **extra):
        files = files or {"mod.json": manifest(mid, version, mtype)}
        r = {"version": version, "released": "2026-01-01", "game_version": ">=0.19", "api_version": "^1"}
        r.update(self.package(f"{mid}-{version}.zip", make_zip(files)))
        r.update(extra)
        return r

    def run(self, *args):
        out = io.StringIO()
        old = sys.stdout
        sys.stdout = out
        try:
            code = registry.main(["--root", self.root, *args])
        finally:
            sys.stdout = old
        return code, out.getvalue()

    def close(self):
        shutil.rmtree(self.root, ignore_errors=True)


class RegistryTest(unittest.TestCase):
    def setUp(self):
        self.r = Reg()
        self.out = tempfile.mkdtemp()

    def tearDown(self):
        self.r.close()
        shutil.rmtree(self.out, ignore_errors=True)

    def build_ok(self):
        code, text = self.r.run("build")
        self.assertEqual(code, 0, text)

    def test_good_registry_builds_checks_and_packages_pass(self):
        self.r.mod("alpha", [self.r.release("alpha")])
        dep = self.r.release("beta", files={"mod.json": manifest("beta", dependencies={"alpha": "^1"})},
                             dependencies={"alpha": "^1"})
        self.r.mod("beta", [dep])
        self.build_ok()
        code, text = self.r.run("check")
        self.assertEqual(code, 0, text)
        self.assertIn("REGISTRY CHECK: PASS (2 mods)", text)
        code, text = self.r.run("packages", self.out)
        self.assertEqual(code, 0, text)
        with open(os.path.join(self.out, "packages.txt")) as f:
            self.assertEqual(len(f.read().split()), 2)
        with open(os.path.join(self.r.root, "index.json")) as f:
            ix = json.load(f)
        self.assertEqual([m["id"] for m in ix["mods"]], ["alpha", "beta"])
        self.assertEqual(ix["format"], 1)

    def test_stale_index_fails_check(self):
        self.r.mod("alpha", [self.r.release("alpha")])
        self.build_ok()
        self.r.mod("gamma", [self.r.release("gamma")])
        code, text = self.r.run("check")
        self.assertEqual(code, 1)
        self.assertIn("out of date", text)

    def expect_check_error(self, fragment):
        code, text = self.r.run("check")
        self.assertEqual(code, 1, text)
        self.assertIn(fragment, text)

    def test_schema_rejects_bad_fields(self):
        rel = self.r.release("alpha")
        rel["sha256"] = "xyz"
        self.r.mod("alpha", [rel])
        self.expect_check_error("sha256")

    def test_http_link_refused(self):
        rel = self.r.release("alpha")
        rel["url"] = "http://example.com/alpha.zip"
        self.r.mod("alpha", [rel])
        self.expect_check_error("url")

    def test_host_must_be_allowed(self):
        rel = self.r.release("alpha")
        rel["url"] = "https://example.com/alpha-1.0.0.zip"
        self.r.mod("alpha", [rel])
        self.expect_check_error("packages must come from")

    def test_file_name_must_match_id(self):
        self.r.mod("alpha", [self.r.release("alpha")], file="other")
        self.expect_check_error("must be named alpha.json")

    def test_duplicate_version(self):
        rel = self.r.release("alpha")
        self.r.mod("alpha", [rel, dict(rel)])
        self.expect_check_error("listed twice")

    def test_missing_dependency(self):
        self.r.mod("alpha", [self.r.release("alpha", dependencies={"nothere": "^1"})])
        self.expect_check_error("not in the registry")

    def test_bad_range_and_self_dependency(self):
        self.r.mod("alpha", [self.r.release("alpha", conflicts={"alpha": ">>1"})])
        code, text = self.r.run("check")
        self.assertEqual(code, 1)
        self.assertIn("is not a version range", text)
        self.assertIn("cannot list itself", text)

    def test_reviewed_code_mod_needs_reviewer(self):
        files = {"mod.json": manifest("alpha", mtype="script", entry="main.gd"), "main.gd": "extends Node\n"}
        self.r.mod("alpha", [self.r.release("alpha", mtype="script", files=files, review={"status": "reviewed"})],
                   mtype="script")
        self.expect_check_error("review.by")

    def test_blocklist_bad_range(self):
        self.r.mod("alpha", [self.r.release("alpha")])
        self.r.write("blocklist.json", {"entries": [{"id": "alpha", "versions": "1..2", "reason": "r",
                                                     "date": "2026-01-01"}]})
        self.expect_check_error("bad version range")

    def test_unknown_key_refused(self):
        self.r.mod("alpha", [self.r.release("alpha")], downloads=12000)
        self.expect_check_error("Additional properties")

    def package_errors(self, mid, files, mtype="data", **extra):
        self.r.mod(mid, [self.r.release(mid, mtype=mtype, files=files, **extra)], mtype=mtype)
        self.build_ok()
        code, text = self.r.run("packages", self.out)
        self.assertEqual(code, 1, text)
        return text

    def test_package_wrong_sha(self):
        rel = self.r.release("alpha")
        rel["sha256"] = "0" * 64
        self.r.mod("alpha", [rel])
        self.build_ok()
        code, text = self.r.run("packages", self.out)
        self.assertEqual(code, 1)
        self.assertIn("SHA-256", text)

    def test_package_wrong_size(self):
        rel = self.r.release("alpha")
        rel["size"] += 1
        self.r.mod("alpha", [rel])
        self.build_ok()
        code, text = self.r.run("packages", self.out)
        self.assertIn("bytes; the listing says", text)

    def test_package_path_traversal(self):
        text = self.package_errors("alpha", {"mod.json": manifest("alpha"), "../evil.txt": "x"})
        self.assertIn("unsafe path", text)

    def test_package_absolute_path(self):
        text = self.package_errors("alpha", {"mod.json": manifest("alpha"), "/etc/evil": "x"})
        self.assertIn("unsafe path", text)

    def test_package_zip_bomb(self):
        text = self.package_errors("alpha", {"mod.json": manifest("alpha"), "big.txt": "0" * (3 * 1048576)})
        self.assertIn("ZIP bomb", text)

    def test_data_mod_with_script(self):
        text = self.package_errors("alpha", {"mod.json": manifest("alpha"), "x.gd": "extends Node"})
        self.assertIn("cannot contain scripts", text)

    def test_native_library(self):
        files = {"mod.json": manifest("alpha", mtype="script", entry="main.gd"), "main.gd": "", "lib.so": "x"}
        text = self.package_errors("alpha", files, mtype="script")
        self.assertIn("native libraries", text)

    def test_manifest_must_match_listing(self):
        text = self.package_errors("alpha", {"mod.json": manifest("alpha", version="2.0.0")})
        self.assertIn("mod.json version", text)

    def test_manifest_dependencies_must_match(self):
        self.r.mod("beta", [self.r.release("beta")])
        text = self.package_errors("alpha", {"mod.json": manifest("alpha", dependencies={"beta": "^1"})})
        self.assertIn("dependencies", text)

    def test_link_cannot_climb_out(self):
        rel = self.r.release("alpha")
        rel["url"] = RAW + "../../../../etc/passwd.zip"
        self.r.mod("alpha", [rel])
        self.build_ok()
        code, text = self.r.run("packages", self.out)
        self.assertEqual(code, 1)
        self.assertIn("cannot fetch", text)

    def test_withdrawn_versions_not_fetched(self):
        rel = self.r.release("alpha", withdrawn="broken")
        rel["sha256"] = "0" * 64
        self.r.mod("alpha", [rel])
        self.build_ok()
        code, text = self.r.run("packages", self.out)
        self.assertEqual(code, 0, text)


class SemVerTest(unittest.TestCase):
    """The same answers as the game's ModSemVer (addons/modkit/mod_semver.gd)."""

    def test_ranges(self):
        cases = [("1.2.3", "^1.0", True), ("2.0.0", "^1.0", False), ("0.2.5", "^0.2", True), ("0.3.0", "^0.2", False),
                 ("1.2.9", "~1.2", True), ("1.3.0", "~1.2", False), ("1.5.0", "1.x", True), ("2.0.0", "1.x", False),
                 ("1.0.0", ">=1.0 <2", True), ("2.0.0", ">=1.0 <2", False), ("1.5.0", "1.0 - 1.9", True),
                 ("3.0.0", "^1 || ^3", True), ("0.19.0", ">=0.19", True), ("0.18.9", ">=0.19", False),
                 ("1.0.0-beta", "^1.0", False), ("5.0.0", "*", True)]
        for v, r, want in cases:
            self.assertEqual(registry.sv_satisfies(v, r), want, f"{v} {r}")

    def test_compare(self):
        p = registry.sv_parse
        self.assertLess(registry.sv_cmp(p("1.0.0-alpha"), p("1.0.0")), 0)
        self.assertLess(registry.sv_cmp(p("1.0.0-alpha.2"), p("1.0.0-alpha.10")), 0)
        self.assertGreater(registry.sv_cmp(p("1.10.0"), p("1.9.0")), 0)


if __name__ == "__main__":
    unittest.main()
