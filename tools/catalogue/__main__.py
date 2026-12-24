"""The crawler of the mod catalogue: makes mods.json of the index release from the repositories on GitHub that have
the topic direction-down-mod. Only Python's library and, for what a mod adds, a headless Godot that is given texts.
Nothing of a mod is run or mounted.

    python3 tools/catalogue --out=DIR [--previous=FILE] [--registry=DIR] [--owner=NAME]
        [--repos=owner/name,...]      only these, whether they have the topic or not (to try it)
        [--api=URL] [--web=URL] [--raw=URL]
        [--godot=PATH] [--budget=800] [--download-mb=2048] [--search-pause=2.5] [--force] [--summary=FILE]

The token is read from GITHUB_TOKEN. DIR of --out gets mods.json, or nothing if the list published before is to stay.
Exit code: 0 done, or nothing to publish yet; 1 the run failed and the old list stays; 2 wrong options.
"""

import argparse
import json
import os
import shutil
import sys

import crawl
from github import Failed, GitHub

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def cell(value):
    """A stranger's words in the summary: one line, no markup."""
    return "`%s`" % " ".join(str(value).split()).replace("`", "'").replace("|", "/")[:300]


def summary(data, done, why, github):
    lines = ["## Mod catalogue", ""]
    if data is None:
        lines.append("**The list published before stays:** %s." % why)
    else:
        lines.append("**%d mods** listed." % len(data["mods"]))
    lines.append("")
    lines.append("Requests to the API: %d of %d." % (github.used, github.budget))
    for title, rows in (("Left out", ["%s: %s" % (cell(who), cell(reason)) for who, reason in done.left_out]),
                        ("Notes", [cell(n) for n in done.notes]),
                        ("Left for the next run", [cell(n) for n in sorted(set(done.deferred))])):
        if rows:
            lines += ["", "### %s (%d)" % (title, len(rows)), ""] + ["- " + r for r in rows[:500]]
    return "\n".join(lines) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(prog="tools/catalogue", description=__doc__.split("\n\n")[0])
    parser.add_argument("--out", required=True)
    parser.add_argument("--previous", default="")
    parser.add_argument("--registry", default=os.path.join(ROOT, "registry"))
    parser.add_argument("--owner", default=os.environ.get("GITHUB_REPOSITORY_OWNER", ""))
    parser.add_argument("--repos", default=None)
    parser.add_argument("--api", default="https://api.github.com")
    parser.add_argument("--web", default="https://github.com")
    parser.add_argument("--raw", default="https://raw.githubusercontent.com")
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--budget", type=int, default=800)
    parser.add_argument("--download-mb", type=int, default=2048)
    parser.add_argument("--search-pause", type=float, default=2.5)
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--summary", default=os.environ.get("GITHUB_STEP_SUMMARY", ""))
    args = parser.parse_args(argv)

    listed = None
    if args.repos is not None:
        listed = [r.strip() for r in args.repos.split(",") if r.strip()]
        if not listed or not all(crawl.NAME.fullmatch(r) for r in listed):
            parser.error("--repos takes owner/name, comma separated")
    if not shutil.which(args.godot):
        parser.error("no Godot at %s (--godot or GODOT)" % args.godot)
    github = GitHub(args.api, args.web, args.raw, os.environ.get("GITHUB_TOKEN", ""), args.budget,
                    search_pause=args.search_pause)
    out = os.path.join(args.out, "mods.json")
    os.makedirs(args.out, exist_ok=True)
    if os.path.exists(out):
        os.remove(out)
    try:
        if args.previous and os.path.exists(args.previous):
            previous = crawl.read_json(args.previous, "the list published before")
        else:
            previous = {}
        data, done, why = crawl.run(github, crawl.Registry(args.registry), previous, args.owner, args.godot, ROOT,
                                    listed, args.force, download_budget=args.download_mb << 20)
    except (crawl.Stop, Failed) as error:
        print("catalogue: %s; the list published before stays" % error, file=sys.stderr)
        return 1
    report = summary(data, done, why, github)
    print(report)
    if args.summary:
        with open(args.summary, "a", encoding="utf-8") as f:
            f.write(report)
    if data is None:
        print("catalogue: nothing to publish: %s" % why)
        return 0 if why == "no mods yet" else 1
    with open(out + ".part", "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"), sort_keys=True)
    os.replace(out + ".part", out)
    print("catalogue: %d mods -> %s" % (len(data["mods"]), out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
