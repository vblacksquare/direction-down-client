"""The crawler (tools/catalogue) against the stand-in for GitHub. Run by tools/test.sh, or:

    GODOT=path PORT=28200 python3 tests/catalogue_test.py [-k name]

The contents of mods are read by a headless Godot (GODOT), everything else is Python.
"""

import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.request
import zlib

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools", "catalogue"))

import pack  # noqa: E402
import texts  # noqa: E402
from github import Failed, GitHub  # noqa: E402
from picture import size_of  # noqa: E402

PORT = int(os.environ.get("PORT", "28200"))
ADDRESS = "http://127.0.0.1:%d" % PORT
GODOT = os.environ.get("GODOT") or "/Applications/Godot.app/Contents/MacOS/Godot"
if not os.path.exists(GODOT):
    GODOT = shutil.which("godot") or GODOT

SCRIPT = """extends ModBase

func setup(api: ModApi) -> void:
	api.item({"id": "one", "effect": "burn"})
	api.item({"id": "two"})
	api.enemy({"id": "brute", "hit_effects": {"slow": 1.0}})
	api.on("damage.after", func(_e): pass)
"""


def write_pack(files):
    """A .pck of format 3 as Godot writes it: {"res path without res://": bytes}."""
    head = 4 * 5 + 4 + 8 + 8 + 16 * 4
    body = b""
    table = []
    for name, data in files.items():
        table.append((name.encode(), len(body), len(data)))
        body += data + b"\0" * (16 - len(data) % 16)
    directory = struct.pack("<I", len(table))
    for name, offset, size in table:
        padded = name + b"\0" * (-len(name) % 4)
        directory += struct.pack("<I", len(padded)) + padded + struct.pack("<QQ", offset, size) + b"\0" * 16
        directory += struct.pack("<I", 0)
    header = struct.pack("<IIIII", pack.MAGIC, 3, 4, 8, 0) + struct.pack("<IQQ", 2, head, head + len(body))
    return header + b"\0" * (16 * 4) + body + directory


def png(width, height):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) \
        + chunk(b"IEND", b"")


class Site:
    """The folder the stand-in serves, and what the crawler has published."""

    def __init__(self):
        self.work = tempfile.mkdtemp(prefix="ddcat.")
        self.root = os.path.join(self.work, "github")
        self.out = os.path.join(self.work, "out")
        self.previous = os.path.join(self.work, "previous.json")
        self.registry = os.path.join(self.work, "registry")
        os.makedirs(self.root)
        os.makedirs(self.registry)
        self.clock = 0
        self.server = subprocess.Popen([sys.executable, "-B", os.path.join(ROOT, "tests", "mock_github.py"),
                                        self.root, str(PORT)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        line = self.server.stdout.readline().decode()
        if "mock GitHub on" not in line:
            raise RuntimeError("the stand-in did not start: " + line + self.server.stdout.read().decode())

    def close(self):
        self.server.kill()
        self.server.wait()
        self.server.stdout.close()
        shutil.rmtree(self.work, ignore_errors=True)

    # --- What is on "GitHub" ---------------------------------------------------

    def write(self, path, data):
        path = os.path.join(self.root, path)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(data if isinstance(data, bytes) else data.encode())
        return path

    def repo(self, name, **meta):
        meta.setdefault("topics", ["direction-down-mod"])
        self.clock += 1
        meta.setdefault("pushed_at", "2026-02-01T00:00:%02dZ" % (self.clock % 60))
        self.write(name + "/_repo.json", json.dumps(meta))

    def change_repo(self, name, **meta):
        path = os.path.join(self.root, name, "_repo.json")
        with open(path) as f:
            data = json.load(f)
        data.update(meta)
        self.write(name + "/_repo.json", json.dumps(data))

    def release(self, name, mod_id, version, info=None, files=None, data=None, tag=None, asset=None, meta=None,
                raw=None):
        mod = {"id": mod_id, "name": mod_id.title(), "version": version, "author": "Someone", "api": "1.0"}
        mod.update(info or {})
        content = {"mods/%s/mod.json" % mod_id: json.dumps(mod).encode(),
                   "mods/%s/main.gd" % mod_id: SCRIPT.encode()}
        content.update(files or {})
        tag = tag or "v" + version
        self.write("%s/%s/%s" % (name, tag, asset or mod_id + ".pck"), data or write_pack(content))
        details = {"published_at": "2026-03-%02dT10:00:00Z" % (int(version.split(".")[1]) % 28 + 1),
                   "body": "Notes of " + version}
        details.update(meta or {})
        self.write("%s/%s/_release.json" % (name, tag), json.dumps(details))
        for path, value in (raw or {}).items():
            self.write("%s/%s/_raw/%s" % (name, tag, path), value)

    def mod(self, name, mod_id, version="1.0.0", repo=None, **release):
        self.repo(name, **(repo or {}))
        self.release(name, mod_id, version, **release)

    def faults(self, **faults):
        self.write("_faults.json", json.dumps(faults))

    def log(self):
        path = os.path.join(self.root, "_log.jsonl")
        if not os.path.exists(path):
            return []
        with open(path) as f:
            return [json.loads(line) for line in f]

    def forget_log(self):
        path = os.path.join(self.root, "_log.jsonl")
        if os.path.exists(path):
            os.remove(path)

    def downloaded(self):
        return [e["path"] for e in self.log() if e["path"].startswith("/cdn/") and ".pck" in e["path"]]

    # --- A run -----------------------------------------------------------------

    def crawl(self, *more, publish=True):
        """(exit code, the list made or None, what it printed)."""
        args = [sys.executable, "-I", "-B", os.path.join(ROOT, "tools", "catalogue"), "--out=" + self.out,
                "--previous=" + self.previous, "--registry=" + self.registry, "--owner=owner",
                "--api=" + ADDRESS, "--web=" + ADDRESS, "--raw=" + ADDRESS + "/raw", "--godot=" + GODOT,
                "--search-pause=0"] + list(more)
        env = dict(os.environ, GITHUB_TOKEN="test-token", GITHUB_STEP_SUMMARY="")
        done = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env, timeout=600)
        text = done.stdout.decode("utf-8", "replace")
        made = os.path.join(self.out, "mods.json")
        data = None
        if os.path.exists(made):
            with open(made, encoding="utf-8") as f:
                data = json.load(f)
            if publish:
                shutil.copy(made, self.previous)
        if "Traceback" in text or "SCRIPT ERROR" in text:
            raise AssertionError(text)
        return done.returncode, data, text


def by_id(data):
    return {e["id"]: e for e in data["mods"]}


class Case(unittest.TestCase):
    def setUp(self):
        self.site = Site()
        self.addCleanup(self.site.close)


class Listing(Case):
    def test_what_an_entry_holds(self):
        site = self.site
        site.mod("owner/first", "first", repo={"stars": 7, "downloads": 5, "topics": [
            "direction-down-mod", "grapple", "godot"]}, info={
                "name": "First Mod", "tags": ["item", "grapple"], "description": {"ru": "Крюк.", "en": "A hook."},
                "requires": {"core": "0.1"}, "side": "client"})
        site.mod("someone/second", "second", repo={"description": "About the second"})
        site.repo("someone/empty")
        site.repo("someone/other", topics=["game"])
        with open(os.path.join(site.registry, "featured.json"), "w") as f:
            json.dump({"ids": ["second"], "repositories": []}, f)
        code, data, text = site.crawl()
        self.assertEqual(code, 0, text)
        self.assertEqual(data["format"], 1)
        mods = by_id(data)
        self.assertEqual(sorted(mods), ["first", "second"], text)
        first = mods["first"]
        self.assertEqual(first["name"], "First Mod")
        self.assertEqual(first["repo"], "owner/first")
        self.assertEqual(first["author"], "Someone")
        self.assertEqual(first["side"], "client")
        self.assertEqual((first["stars"], first["downloads"]), (7, 5))
        self.assertEqual((first["official"], first["featured"]), (True, False))
        self.assertEqual((mods["second"]["official"], mods["second"]["featured"]), (False, True))
        self.assertEqual(first["created"], "2026-01-01")
        self.assertEqual(first["updated"], "2026-03-01")
        self.assertEqual(first["tags"], ["item", "grapple", "godot"])
        self.assertEqual(first["description"], {"ru": "Крюк.", "en": "A hook."})
        self.assertEqual(mods["second"]["description"], {"en": "About the second"})
        contents = first["contents"]
        self.assertEqual(contents["adds"], {"item": 2, "enemy": 1})
        self.assertEqual(contents["effects"], ["burn", "slow"])
        self.assertEqual(contents["hooks"], ["damage.after"])
        self.assertFalse(contents["overrides"])
        self.assertNotIn("tags", contents)
        self.assertNotIn("item", first["auto_tags"])
        for tag in ("enemy", "burn", "slow"):
            self.assertIn(tag, first["auto_tags"])
        version = first["versions"][0]
        self.assertEqual(version["version"], "1.0.0")
        self.assertEqual(version["url"], ADDRESS + "/owner/first/releases/download/v1.0.0/first.pck")
        self.assertEqual(version["requires"], {"core": "0.1"})
        self.assertEqual(version["notes"], "Notes of 1.0.0")
        self.assertEqual(version["date"], "2026-03-01")
        self.assertEqual(len(version["sha256"]), 64)
        self.assertGreater(version["size"], 0)
        self.assertIn("someone/empty", text)
        self.assertNotIn("someone/other", [e["repo"] for e in data["mods"]])
        # The token is the API's alone.
        for entry in site.log():
            api = entry["path"].startswith(("/repos/", "/search/"))
            self.assertEqual(entry["auth"], api, entry)

    def test_a_pack_that_godot_made(self):
        site = self.site
        folder = os.path.join(site.work, "real_mod")
        os.makedirs(os.path.join(folder, "overrides", "src"))
        for name, text in (("mod.json", json.dumps({"id": "real", "name": "Real", "version": "2.1.0"})),
                           ("main.gd", SCRIPT), ("overrides/src/thing.gd", "extends Node\n")):
            with open(os.path.join(folder, name), "w") as f:
                f.write(text)
        packer = os.path.join(site.work, "packer")
        os.makedirs(packer)
        with open(os.path.join(packer, "project.godot"), "w") as f:
            f.write("config_version=5\n")
        with open(os.path.join(packer, "pack.gd"), "w") as f:
            f.write("extends SceneTree\nfunc _init() -> void:\n\tvar a := OS.get_cmdline_user_args()\n"
                    "\tvar p := PCKPacker.new()\n\tp.pck_start(a[1])\n"
                    "\tfor n in ['mod.json', 'main.gd']:\n"
                    "\t\tp.add_file('res://mods/real/' + n, a[0].path_join(n))\n"
                    "\tp.add_file('res://src/thing.gd', a[0].path_join('overrides/src/thing.gd'))\n"
                    "\tp.flush()\n\tquit()\n")
        out = os.path.join(site.work, "real.pck")
        subprocess.run([GODOT, "--headless", "--path", packer, "--script", "res://pack.gd", "--", folder, out],
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=True, timeout=120)
        with open(out, "rb") as f:
            made = f.read()
        site.repo("someone/real")
        site.release("someone/real", "real", "2.1.0", data=made)
        code, data, text = site.crawl()
        self.assertEqual(code, 0, text)
        entry = by_id(data)["real"]
        self.assertEqual(entry["contents"]["adds"], {"item": 2, "enemy": 1})
        self.assertTrue(entry["contents"]["overrides"])

    def test_patches_of_mod_json_are_a_change_of_the_game(self):
        self.site.mod("someone/p", "p", info={"patches": {"res://src/x.gd": "x.gd"}})
        code, data, text = self.site.crawl()
        self.assertTrue(by_id(data)["p"]["contents"]["overrides"], text)

    def test_unchanged_releases_are_not_fetched_again(self):
        site = self.site
        site.mod("someone/a", "a", info={"tags": ["burn"]})
        site.mod("someone/b", "b")
        code, first, _ = site.crawl()
        self.assertEqual(code, 0)
        self.assertEqual(len(site.downloaded()), 2)
        site.forget_log()
        site.change_repo("someone/a", stars=3, downloads=9, topics=["direction-down-mod", "dash"])
        code, second, text = site.crawl()
        self.assertEqual(code, 0, text)
        self.assertEqual(site.downloaded(), [])
        a = by_id(second)["a"]
        self.assertEqual((a["stars"], a["downloads"], a["tags"]), (3, 9, ["burn", "dash"]))
        self.assertEqual(a["contents"], by_id(first)["a"]["contents"])
        self.assertEqual(a["name"], "A")
        # A new release: only it is fetched, the older version stays for older games.
        site.release("someone/a", "a", "1.1.0", info={"api": "1.5", "name": "A again"})
        site.change_repo("someone/a", pushed_at="2026-04-01T00:00:00Z")
        site.forget_log()
        code, third, text = site.crawl()
        self.assertEqual(code, 0, text)
        self.assertEqual(site.downloaded(), ["/cdn/someone/a/v1.1.0/a.pck?sig=1"])
        a = by_id(third)["a"]
        self.assertEqual([v["version"] for v in a["versions"]], ["1.1.0", "1.0.0"])
        self.assertEqual(a["name"], "A again")
        # The newest is taken back: the entry says what the one before says, read anew.
        shutil.rmtree(os.path.join(site.root, "someone/a/v1.1.0"))
        code, fourth, text = site.crawl()
        self.assertEqual(code, 0, text)
        self.assertEqual(by_id(fourth)["a"]["name"], "A")

    def test_more_than_a_search_gives(self):
        site = self.site
        for i in range(1100):
            site.write("many/m%04d/_repo.json" % i, json.dumps({
                "topics": ["direction-down-mod"], "created_at": "2026-%02d-%02dT00:00:00Z" % (i % 11 + 1, i % 28 + 1)}))
        site.release("many/m0999", "found", "1.0.0")
        code, data, text = site.crawl("--budget=1500")
        self.assertEqual(code, 0, text)
        self.assertEqual(sorted(by_id(data)), ["found"])
        asked = {e["path"].split("/")[3] for e in site.log() if e["path"].startswith("/repos/many/")}
        self.assertEqual(len(asked), 1100)


class Ids(Case):
    def test_an_id_stays_with_who_had_it(self):
        site = self.site
        site.mod("first/repo", "hook", repo={"id": 10, "created_at": "2026-02-01T00:00:00Z"})
        site.mod("second/repo", "hook", repo={"id": 11, "created_at": "2026-03-01T00:00:00Z"})
        site.mod("else/other", "other")
        code, data, text = site.crawl()
        self.assertEqual(code, 0, text)
        self.assertEqual(by_id(data)["hook"]["repo"], "first/repo")
        self.assertIn("belongs to first/repo", text)
        site.forget_log()
        site.crawl()
        self.assertEqual(site.downloaded(), [], "a refused pack is not fetched every run")
        # The first one goes: its players are not handed to the second.
        shutil.rmtree(os.path.join(site.root, "first"))
        site.mod("third/repo", "third")
        code, data, text = site.crawl()
        self.assertEqual(code, 0, text)
        self.assertEqual(sorted(by_id(data)), ["other", "third"], text)
        self.assertEqual(data["ids"]["hook"]["repo"], "first/repo")
        # Somebody takes the name it had: another repository, by its number.
        site.mod("first/repo", "hook", repo={"id": 99})
        code, data, text = site.crawl()
        self.assertNotIn("hook", by_id(data), text)
        # The owner hands the id over.
        with open(os.path.join(site.registry, "ids.json"), "w") as f:
            json.dump({"hook": "second/repo"}, f)
        code, data, text = site.crawl()
        self.assertEqual(by_id(data)["hook"]["repo"], "second/repo", text)

    def test_a_renamed_repository_keeps_its_id(self):
        site = self.site
        site.mod("someone/old", "hook", repo={"id": 10})
        site.crawl()
        os.rename(os.path.join(site.root, "someone/old"), os.path.join(site.root, "someone/new"))
        code, data, text = site.crawl()
        self.assertEqual(by_id(data)["hook"]["repo"], "someone/new", text)
        self.assertIn("someone/new", by_id(data)["hook"]["versions"][0]["url"])

    def test_the_games_own_ids(self):
        site = self.site
        site.mod("someone/fake", "example_hook", repo={"created_at": "2025-01-01T00:00:00Z"})
        site.mod("someone/core", "core")
        site.mod("owner/real", "example_hook")
        code, data, text = site.crawl()
        self.assertEqual(code, 0, text)
        self.assertEqual([(e["id"], e["repo"]) for e in data["mods"]], [("example_hook", "owner/real")])
        self.assertIn("are the game's own", text)

    def test_a_list_the_game_wrote(self):
        site = self.site
        with open(site.previous, "w") as f:
            json.dump({"format": 1, "mods": [{"id": "example_hook", "repo": "owner/hook", "name": "Hook",
                       "versions": [{"version": "1.0.0", "url": "example_hook-1.0.0.pck", "sha256": "0" * 64}]}]}, f)
        # No topic yet: the old list stays.
        site.mod("owner/hook", "example_hook", repo={"topics": []})
        code, data, text = site.crawl()
        self.assertEqual((code, data), (1, None), text)
        self.assertIn("no longer has the topic", text)
        site.mod("intruder/hook", "example_hook")
        code, data, text = site.crawl()
        self.assertEqual((code, data), (1, None), text)
        site.change_repo("owner/hook", topics=["direction-down-mod"])
        code, data, text = site.crawl()
        self.assertEqual(code, 0, text)
        self.assertEqual(by_id(data)["example_hook"]["repo"], "owner/hook")


class OwnersHands(Case):
    def test_blocked(self):
        site = self.site
        site.mod("good/one", "one")
        site.mod("bad/two", "two")
        site.mod("so/three", "three")
        site.mod("so/four", "four")
        site.mod("so/five", "five")
        self.assertEqual(len(site.crawl()[1]["mods"]), 5)
        with open(os.path.join(site.registry, "blocked.json"), "w") as f:
            json.dump({"owners": {"Bad": "spam"}, "repositories": {"so/three": "steals"},
                       "ids": {"four": "broken", "five": "broken"}}, f)
        # One of five is left: the owner's doing, not a run gone wrong.
        code, data, text = site.crawl()
        self.assertEqual(code, 0, text)
        self.assertEqual(sorted(by_id(data)), ["one"], text)
        for reason in ("spam", "steals", "broken"):
            self.assertIn(reason, text)

    def test_a_broken_registry_stops_the_run(self):
        site = self.site
        site.mod("good/one", "one")
        with open(os.path.join(site.registry, "blocked.json"), "w") as f:
            f.write('{"owners": {')
        code, data, text = site.crawl()
        self.assertEqual((code, data), (1, None), text)


class Trouble(Case):
    def test_too_little_keeps_the_old_list(self):
        site = self.site
        for i in range(5):
            site.mod("o%d/r" % i, "m%d" % i)
        self.assertEqual(len(site.crawl()[1]["mods"]), 5)
        for i in range(3):
            site.change_repo("o%d/r" % i, topics=[])
        code, data, text = site.crawl()
        self.assertEqual((code, data), (1, None), text)
        self.assertIn("found 2 mods where the list has 5", text)
        code, data, text = site.crawl("--force")
        self.assertEqual((code, len(data["mods"])), (0, 2), text)

    def test_nothing_at_all(self):
        code, data, text = self.site.crawl()
        self.assertEqual((code, data), (0, None), text)

    def test_the_api_fails(self):
        site = self.site
        site.mod("someone/a", "a")
        site.mod("someone/b", "b")
        site.crawl()
        site.faults(rate_limit=True)
        code, data, text = site.crawl()
        self.assertEqual((code, data), (1, None), text)
        site.faults(api_status={"/search/": 500})
        code, data, text = site.crawl()
        self.assertEqual((code, data), (1, None), text)
        # One repository that cannot be read keeps what was said of it.
        site.faults(api_status={"/repos/someone/a/releases": 502})
        site.change_repo("someone/a", stars=2)
        code, data, text = site.crawl()
        self.assertEqual((code, len(data["mods"])), (0, 2), text)
        self.assertEqual(by_id(data)["a"]["stars"], 2)
        site.faults(api_redirect={"/repos/someone/a/releases": "http://example.invalid/steal"})
        code, data, text = site.crawl()
        self.assertEqual((code, len(data["mods"])), (0, 2), text)
        self.assertIn("foreign address", text)

    def test_a_budget_of_requests(self):
        site = self.site
        for i in range(4):
            site.mod("o%d/r" % i, "m%d" % i)
        # One search and two repositories.
        code, data, text = site.crawl("--budget=3")
        self.assertEqual((code, len(data["mods"])), (0, 2), text)
        self.assertIn("Left for the next run (2)", text)
        code, data, text = site.crawl("--budget=3")
        self.assertEqual(len(data["mods"]), 4, "those left go first: " + text)
        code, data, text = site.crawl("--budget=3")
        self.assertEqual((code, len(data["mods"])), (0, 4), text)

    def test_a_list_of_repositories(self):
        site = self.site
        site.mod("someone/a", "a", repo={"topics": []})
        code, data, text = site.crawl("--repos=someone/a,no/such", publish=False)
        self.assertEqual((code, sorted(by_id(data))), (0, ["a"]), text)
        self.assertIn("no/such", text)


class Hostile(Case):
    def refused(self, why, **release):
        """A release of a stranger beside a good one: it is left out, with its reason."""
        site = self.site
        site.mod("good/one", "one")
        release.setdefault("mod_id", "bad")
        release.setdefault("version", "1.0.0")
        site.mod("bad/repo", **release)
        code, data, text = site.crawl()
        self.assertEqual(code, 0, text)
        self.assertEqual(sorted(by_id(data)), ["one"], text)
        self.assertIn(why, text)

    def whole(self):
        return write_pack({"mods/bad/mod.json": b'{"id": "bad", "version": "1.0.0"}'})

    def table_of(self, data):
        return struct.unpack_from("<Q", data, 32)[0]

    def test_cut_off(self):
        self.refused("cut off", data=self.whole()[:-30])

    def test_no_pack_at_all(self):
        self.refused("not a pack", data=b"MZ" + b"\0" * 500)

    def test_an_offset_beyond_the_end(self):
        data = bytearray(self.whole())
        struct.pack_into("<Q", data, 32, 1 << 60)
        self.refused("beyond the end", data=bytes(data))

    def test_a_file_beyond_the_end(self):
        data = bytearray(self.whole())
        # The size of the only file, before its md5 and flags at the very end.
        struct.pack_into("<Q", data, len(data) - 28, 1 << 62)
        self.refused("beyond the end", data=bytes(data))

    def test_billions_of_files(self):
        data = bytearray(self.whole())
        struct.pack_into("<I", data, self.table_of(data), 0xFFFFFFF0)
        self.refused("names 4294967280 files", data=bytes(data))

    def test_a_name_that_leads_elsewhere(self):
        self.refused("leads elsewhere", files={"mods/bad/../core/x.gd": b"extends Node"})

    def test_a_huge_mod_json(self):
        self.refused("larger than 64 KB", files={"mods/bad/mod.json": b'{"id": "bad", "x": "%s"}' % (b"a" * 70000)})

    def test_mod_json_that_is_not_json(self):
        self.refused("not JSON", files={"mods/bad/mod.json": b"[" * 30000})

    def test_mod_json_of_another_mod(self):
        self.refused("another id", files={"mods/bad/mod.json": b'{"id": "one", "version": "1.0.0"}'})

    def test_mod_json_of_another_version(self):
        self.refused("another version", info={"version": "9.0.0"})

    def test_sums_that_say_otherwise(self):
        self.site.write("bad/repo/v1.0.0/SHA256SUMS", "%s  bad.pck\n" % ("0" * 64))
        self.refused("SHA256SUMS")

    def test_a_tag_that_is_no_version(self):
        self.refused("a tag is v and the version", tag="latest")

    def test_two_packs(self):
        self.site.write("bad/repo/v1.0.0/more.pck", self.whole())
        self.refused("2 packs")

    def test_a_pack_with_a_strange_name(self):
        self.refused("not named", asset="Bad Mod.pck")

    def test_prerelease_and_draft(self):
        self.refused("no release", meta={"prerelease": True})
        self.site.release("bad/repo", "bad", "1.0.0", meta={"draft": True})
        code, data, text = self.site.crawl()
        self.assertEqual(sorted(by_id(data)), ["one"], text)

    def test_words_of_strangers(self):
        site = self.site
        nasty = "Fire\u202egnp.exe\u0007\n[color=red]red[/color]\u200b Z" + "\u0301" * 40
        site.mod("some/words", "words", info={
            "name": nasty, "author": "a\r\nb\x00c" + "x" * 500,
            "description": {"ru": "один\n\n\n\n\nдва\x1b[31m", "<b>": "no", "en": 5},
            "tags": ["ok-tag", "Not A Tag", "-bad", 7, None, "x" * 60, "ok-tag", "line\n"]
            + ["t%d" % i for i in range(30)],
            "requires": {"core": "0.1\n::error::x", "Bad Id": "1"}, "conflicts": ["other"], "side": "evil",
            "api": "1.0; rm"}, meta={"body": "Hi\u202e\x07\n**Full Changelog**: http://x\n" + "n" * 2000})
        code, data, text = site.crawl()
        self.assertEqual(code, 0, text)
        entry = by_id(data)["words"]
        for value in (entry["name"], entry["author"], json.dumps(entry["description"], ensure_ascii=False),
                      entry["versions"][0]["notes"]):
            for bad in ("\u202e", "\u200b", "\u0007", "\x00", "\x1b"):
                self.assertNotIn(bad, value)
        self.assertNotIn("\n", entry["name"] + entry["author"])
        self.assertLessEqual(len(entry["name"]), 60)
        self.assertLessEqual(len(entry["author"]), 40)
        self.assertNotIn("\u0301" * 3, entry["name"])
        self.assertIn("[color=red]", entry["name"], "shown as the letters they are")
        self.assertEqual(list(entry["description"]), ["ru"])
        self.assertEqual(entry["description"]["ru"], "один\n\nдва[31m")
        self.assertEqual(entry["tags"][0], "ok-tag")
        self.assertEqual(len(entry["tags"]), 12)
        self.assertEqual(entry["side"], "both")
        version = entry["versions"][0]
        self.assertEqual(version["requires"], {"core": "0.1 ::error::x"})
        self.assertEqual(version["conflicts"], {"other": ""})
        self.assertEqual(version["api"], "")
        self.assertLessEqual(len(version["notes"]), 600)
        self.assertNotIn("Full Changelog", version["notes"])
        for line in text.split("\n"):
            self.assertFalse(line.startswith("::"), line)

    def test_pictures(self):
        site = self.site
        site.mod("some/good", "good", info={"picture": "art/cover.png"}, raw={"art/cover.png": png(640, 360)})
        cases = [("../x.png", None), ("/etc/passwd.png", None), ("http://evil.example/x.png", None),
                 ("x.svg", b"<svg/>"), ("not.png", b"text"), ("huge.png", png(30000, 30000)),
                 ("fat.png", png(8, 8) + b"\0" * (3 << 20)), ("gone.png", None)]
        for i, (path, content) in enumerate(cases):
            site.mod("some/p%d" % i, "p%d" % i, info={"picture": path}, raw={path: content} if content else {})
        code, data, text = site.crawl()
        self.assertEqual(code, 0, text)
        mods = by_id(data)
        self.assertEqual(mods["good"]["picture"], ADDRESS + "/raw/some/good/v1.0.0/art/cover.png")
        with urllib.request.urlopen(mods["good"]["picture"]) as answer:
            self.assertEqual(size_of(answer.read()), (640, 360))
        for i in range(len(cases)):
            self.assertEqual(mods["p%d" % i]["picture"], "", text)
        self.assertFalse([e for e in site.log() if "passwd" in e["path"] or "evil" in e["path"]])

    def test_a_script_that_holds_the_scan_up(self):
        calls = "".join("func f%d(api: ModApi):\n\tapi.item(f%d)\n" % (i, i) for i in range(4000))
        self.site.mod("bad/slow", "slow", files={"mods/slow/main.gd": calls.encode()})
        self.site.mod("good/one", "one")
        began = time.monotonic()
        code, data, text = self.site.crawl()
        self.assertEqual(code, 0, text)
        self.assertEqual(by_id(data)["one"]["contents"]["adds"], {"item": 2, "enemy": 1})
        print("   a hostile script: %.1f s" % (time.monotonic() - began), file=sys.stderr)


class Pieces(unittest.TestCase):
    def test_versions_sort_as_the_client_does(self):
        order = ["0.9", "1.0.0-test2", "1.0.0-test10", "1.0.0", "1.2", "1.10.0"]
        self.assertEqual(sorted(reversed(order), key=texts.version_key), order)

    def test_only_github_is_asked(self):
        github = GitHub("https://api.github.com", "https://github.com", "https://raw.githubusercontent.com")
        self.assertTrue(github.allowed("https://objects.githubusercontent.com/x"))
        for url in ("http://github.com/x", "https://evil.com/x", "https://github.com.evil.com/x",
                    "file:///etc/passwd", "https://github.com:8443/x", "https://127.0.0.1/x"):
            self.assertFalse(github.allowed(url), url)
            with self.assertRaises(Failed):
                github._open(url, {})


if __name__ == "__main__":
    unittest.main(verbosity=2)
