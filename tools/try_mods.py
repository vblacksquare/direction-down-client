#!/usr/bin/env python3
"""The mod catalogue of a try-out (tools/release_local.sh): stand-in repositories of the game's example mods and of two
invented community mods in the folder the stand-in for GitHub serves, and then the crawler itself run against it, so
that what the client shows is what the real one would make.

    try_mods.py --game=DIR --godot=PATH --site=DIR --port=N

The packs' addresses are of that port, so the folder has to be served on it.
"""

import argparse
import hashlib
import json
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Scripts of the invented mods: what they name is what the crawler finds; nothing calls it, so in the game they do
# nothing.
INERT = '''extends ModBase
## Invented to try the client's search of mods: nothing here is ever called.


func _mod_init() -> void:
	pass


func _never_called() -> void:
%s
'''
INVENTED = [
    {"repo": "moss-lantern/direction-down-frostbite", "stars": 41, "downloads": 1290, "created": "2026-11-02",
     "picture": "face", "topics": ["freeze"],
     "releases": [("1.0.0", "2026-11-03", "The first lantern."),
                  ("1.3.0", "2026-12-20", "- The lantern's light now slows.\n- Fixed a crash at the second planet.")],
     "mod": {"id": "frostbite_lantern", "name": "Frostbite Lantern", "author": "moss-lantern", "api": "1.1",
             "tags": ["item", "freeze", "slow", "lantern"],
             "description": {"ru": "Фонарь, чей свет студит: враги в нём вязнут и замерзают. Выдуман для пробы поиска.",
                             "en": "A lantern whose light chills: enemies in it bog down and freeze. Invented to try "
                                   "the search."}},
     "calls": ['api.item({"id": "lantern", "effect": "freeze"})', 'api.item({"id": "wick", "effect": "slow"})']},
    {"repo": "tin-orchard/sky-tether", "stars": 7, "downloads": 85, "created": "2026-12-18", "picture": "climb",
     "topics": ["grapple", "movement"],
     "releases": [("0.4.0", "2026-12-23", "Faster reeling in.")],
     "mod": {"id": "sky_tether", "name": "Небесный трос", "author": "Tin Orchard", "api": "1.1",
             "tags": ["ability", "grapple", "flight"],
             "description": {"ru": "Зацепиться тросом за небо и качаться над стаей. Выдуман для пробы поиска.",
                             "en": "Hook a tether to the sky and swing above the swarm. Invented to try the search."}},
     "calls": ['api.ability({"id": "tether"})', 'api.movement({"id": "tether"})']},
]


def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data if isinstance(data, bytes) else data.encode("utf-8"))


def read_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def number(text, most):
    """A number that is always the same for a name, for the stars and downloads of the examples."""
    return int(hashlib.md5(text.encode()).hexdigest()[:8], 16) % most


def release(args, repo, folder, version, date, notes):
    """Packs `folder` with the game's own packer into the release of the repository."""
    out = os.path.join(args.site, repo, "v" + version)
    os.makedirs(out, exist_ok=True)
    done = subprocess.run([args.godot, "--headless", "--path", args.game, "--script", "res://tools/pack_mod.gd", "--",
                           folder, out], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=300)
    if not any(name.endswith(".pck") for name in os.listdir(out)):
        sys.exit("try_mods: %s was not packed:\n%s" % (folder, done.stdout.decode("utf-8", "replace")))
    write(os.path.join(out, "_release.json"), json.dumps({"published_at": date + "T12:00:00Z", "body": notes}))


def examples(args):
    source = os.path.join(args.game, "mods_src")
    for name in sorted(os.listdir(source)):
        folder = os.path.join(source, name)
        if not os.path.exists(os.path.join(folder, "mod.json")):
            continue
        info = read_json(os.path.join(folder, "mod.json"))
        repo = "local/" + str(info.get("repo") or name).split("/")[-1]
        date = "2026-12-%02d" % (1 + number(name, 22))
        release(args, repo, folder, info["version"], date, "An example of the game.")
        write(os.path.join(args.site, repo, "_repo.json"), json.dumps({
            "topics": ["direction-down-mod"], "stars": number(name + "s", 60), "downloads": number(name + "d", 900),
            "created_at": date + "T09:00:00Z"}))


def invented(args, work):
    for mod in INVENTED:
        repo = mod["repo"]
        for version, date, notes in mod["releases"]:
            folder = os.path.join(work, "%s-%s" % (mod["mod"]["id"], version))
            info = dict(mod["mod"], version=version, side="both", picture="cover.jpg")
            write(os.path.join(folder, "mod.json"), json.dumps(info, ensure_ascii=False, indent="\t"))
            write(os.path.join(folder, "main.gd"), INERT % "\n".join("\t" + line for line in mod["calls"]))
            release(args, repo, folder, version, date, notes)
            with open(os.path.join(ROOT, "art", mod["picture"] + ".jpg"), "rb") as f:
                write(os.path.join(args.site, repo, "v" + version, "_raw", "cover.jpg"), f.read())
        write(os.path.join(args.site, repo, "_repo.json"), json.dumps({
            "topics": ["direction-down-mod"] + mod["topics"], "stars": mod["stars"], "downloads": mod["downloads"],
            "created_at": mod["created"] + "T09:00:00Z"}))


def crawl(args):
    address = "http://127.0.0.1:%d" % args.port
    server = subprocess.Popen([sys.executable, "-B", os.path.join(ROOT, "tests", "mock_github.py"), args.site,
                               str(args.port)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    try:
        if b"mock GitHub on" not in server.stdout.readline():
            sys.exit("try_mods: cannot serve on port %d (taken? set PORT)" % args.port)
        registry = os.path.join(args.site, ".registry")
        write(os.path.join(registry, "featured.json"), json.dumps({"ids": ["example_necromancer"],
                                                                  "repositories": []}))
        out = os.path.join(args.site, "local", "direction-down", "index")
        done = subprocess.run(
            [sys.executable, "-I", "-B", os.path.join(ROOT, "tools", "catalogue"), "--out=" + out,
             "--registry=" + registry, "--owner=local", "--api=" + address, "--web=" + address,
             "--raw=" + address + "/raw", "--godot=" + args.godot, "--search-pause=0"],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            env={k: v for k, v in os.environ.items() if k not in ("GITHUB_TOKEN", "GITHUB_STEP_SUMMARY")})
        text = done.stdout.decode("utf-8", "replace")
        if done.returncode != 0 or not os.path.exists(os.path.join(out, "mods.json")):
            sys.exit("try_mods: the crawler made no list:\n" + text)
        print(text.strip().split("\n")[-1])
    finally:
        server.kill()
        server.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    for name in ("--game", "--godot", "--site"):
        parser.add_argument(name, required=True)
    parser.add_argument("--port", type=int, required=True)
    args = parser.parse_args()
    args.game = os.path.abspath(args.game)
    args.site = os.path.abspath(args.site)
    with tempfile.TemporaryDirectory() as work:
        examples(args)
        invented(args, work)
    crawl(args)


if __name__ == "__main__":
    main()
