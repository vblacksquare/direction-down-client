"""One run of the crawler: finds the repositories of mods, reads their releases, and makes mods.json from them and
from the list published before. __main__.py says the options; README.md the rules."""

import datetime
import hashlib
import io
import json
import os
import re
import subprocess
import tempfile

import texts
from github import Failed, Missing, OutOfRequests
from pack import BadPack, Pack
from picture import size_of

TOPIC = "direction-down-mod"
FORMAT = 1
# Raised when what the crawler reads out of a pack changes: every pack is then read again.
CRAWLER = 1
# The base game's id: nobody's mod.
CORE_ID = "core"
# Ids that only the owner's repositories may have.
OWN_PREFIX = "example_"

MOST_PACK = 256 * 1024 * 1024
MOST_MOD_JSON = 64 * 1024
MOST_SUMS = 64 * 1024
MOST_PICTURE = 2 * 1024 * 1024
MOST_PIXELS = 4096
MOST_VERSIONS = 10
MOST_NEEDS = 32
# What a pack is found to add may be more than the 12 tags an author may name.
MOST_FOUND_TAGS = 48
# The scripts read for what a mod adds: one, all of them, and how many.
MOST_SCRIPT = 256 * 1024
MOST_SCRIPTS = 2 * 1024 * 1024
MOST_SCRIPT_FILES = 300
SCAN_SECONDS = 300
NOTES_MOST = 600

NAME = re.compile(r"[A-Za-z0-9._-]{1,100}/[A-Za-z0-9._-]{1,100}")
PICTURE_PATH = re.compile(r"[\w\- ][\w\-. ]*(/[\w\- ][\w\-. ]*)*\.(png|jpg|jpeg|webp)", re.IGNORECASE)


class Stop(Exception):
    """The run cannot go on; the list published before stays."""


class Refused(Exception):
    """A release that is left out; `lasting` if its file would be refused next time too."""

    def __init__(self, reason, lasting=True, mod_id=""):
        super().__init__(reason)
        self.lasting = lasting
        self.mod_id = mod_id


def now():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def day(value):
    value = str(value or "")[:10]
    return value if re.fullmatch(r"\d{4}-\d{2}-\d{2}", value) else ""


# --- What the owner says -----------------------------------------------------------

def read_json(path, what):
    """{} if there is no file. A broken one stops the run: a typo must not unblock anybody."""
    if not path or not os.path.exists(path):
        return {}
    try:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError, RecursionError) as error:
        raise Stop("%s is not readable: %s" % (what, error))
    if not isinstance(data, dict):
        raise Stop("%s is not an object" % what)
    return data


class Registry:
    """registry/blocked.json, featured.json and ids.json: the owner's hands. Names are compared without case."""

    def __init__(self, folder):
        blocked = read_json(os.path.join(folder, "blocked.json") if folder else "", "blocked.json")
        featured = read_json(os.path.join(folder, "featured.json") if folder else "", "featured.json")
        ids = read_json(os.path.join(folder, "ids.json") if folder else "", "ids.json")
        self.blocked = {}
        for kind in ("repositories", "owners", "ids"):
            values = blocked.get(kind, {})
            if not isinstance(values, dict):
                raise Stop('blocked.json: "%s" must be {name: reason}' % kind)
            self.blocked[kind] = {key.lower(): str(reason) for key, reason in values.items()}
        self.featured = {}
        for kind in ("repositories", "ids"):
            values = featured.get(kind, [])
            if not isinstance(values, list):
                raise Stop('featured.json: "%s" must be a list' % kind)
            self.featured[kind] = {str(value).lower() for value in values}
        self.pinned = {str(key): str(value).lower() for key, value in ids.items() if not key.startswith("_")}

    def why_blocked(self, repo="", mod_id=""):
        """"" or the owner's reason."""
        repo = repo.lower()
        return (self.blocked["repositories"].get(repo) or self.blocked["owners"].get(repo.split("/")[0])
                or self.blocked["ids"].get(mod_id.lower()) or "")

    def is_featured(self, repo, mod_id):
        return repo.lower() in self.featured["repositories"] or mod_id in self.featured["ids"]


# --- The list published before ------------------------------------------------------

class Previous:
    def __init__(self, data):
        if data and (data.get("format") != FORMAT or not isinstance(data.get("mods"), list)):
            raise Stop("the list published before is not a list of this format")
        self.data = data
        self.mods = [e for e in data.get("mods", []) if isinstance(e, dict) and texts.ID.fullmatch(str(e.get("id", "")))]
        self.seen = data.get("seen") if isinstance(data.get("seen"), dict) else {}
        self.scan = str(data.get("scan", ""))
        # Who an id belongs to; kept also for mods that are gone, so that nobody else takes their players over.
        self.ids = {}
        for entry in self.mods:
            repo = str(entry.get("repo", "")).split("@")[0]
            if NAME.fullmatch(repo):
                self.ids[entry["id"]] = {"repo": repo, "repo_id": entry.get("crawl", {}).get("repo_id", 0)}
        for mod_id, owner in (data.get("ids") if isinstance(data.get("ids"), dict) else {}).items():
            if isinstance(owner, dict) and NAME.fullmatch(str(owner.get("repo", ""))):
                self.ids[mod_id] = {"repo": owner["repo"], "repo_id": owner.get("repo_id", 0)}

    def entries_of(self, repo_id, name):
        """The entries of a repository: by its number, which a rename keeps, else by its name."""
        found = [e for e in self.mods if repo_id and e.get("crawl", {}).get("repo_id") == repo_id]
        return found or [e for e in self.mods if str(e.get("repo", "")).lower() == name.lower()]


# --- One repository ------------------------------------------------------------------

def repo_of(raw):
    """What the crawler uses of the API's repository, None if it is none it may list."""
    if not isinstance(raw, dict) or raw.get("private") or raw.get("disabled"):
        return None
    name = str(raw.get("full_name", ""))
    if not NAME.fullmatch(name) or not isinstance(raw.get("id"), int):
        return None
    return {"id": raw["id"], "name": name, "stars": max(int(raw.get("stargazers_count") or 0), 0),
            "created": str(raw.get("created_at") or ""), "pushed": str(raw.get("pushed_at") or ""),
            "topics": [t for t in raw.get("topics") or [] if isinstance(t, str)],
            "about": raw.get("description") or ""}


class Crawl:
    def __init__(self, github, registry, previous, owner, scan_key, log=print,
                 download_budget=2048 * 1024 * 1024):
        self.github = github
        self.registry = registry
        self.previous = previous
        self.owner = owner.lower()
        self.scan_key = scan_key
        self.log = log
        self.download_left = download_budget
        self.left_out = []    # (repository or id, reason)
        self.notes = []
        self.deferred = []
        self.seen = {}
        self.to_scan = {}     # key -> {path: text}

    # --- Finding -------------------------------------------------------------

    def find(self, listed=None):
        """[repo, ...] of the topic (or of --repos), with those listed before that the search did not show."""
        found = {}
        if listed is not None:
            for name in listed:
                try:
                    repo = repo_of(self.github.repo(name))
                except Missing:
                    self.left_out.append((name, "no such repository"))
                    continue
                if repo:
                    found[repo["id"]] = repo
            return list(found.values()), []
        for raw in self.github.search("topic:%s fork:true" % TOPIC):
            repo = repo_of(raw)
            if repo:
                found[repo["id"]] = repo
        if self.github.truncated:
            self.notes.append("more than 1000 repositories were created on %s: not all of them were seen"
                              % ", ".join(self.github.truncated))
        kept = []
        names = {repo["name"].lower() for repo in found.values()}
        for entry in self.previous.mods:
            name = str(entry.get("repo", "")).split("@")[0]
            if entry.get("crawl", {}).get("repo_id") in found or name.lower() in names or not NAME.fullmatch(name):
                continue
            # The search lags behind and ends at 1000: ask the repository itself before it is dropped.
            try:
                repo = repo_of(self.github.repo(name))
            except Missing:
                self.left_out.append((name, "the repository is gone or private"))
                continue
            except Failed as error:
                kept.append(entry)
                self.notes.append("%s: not read (%s), kept as it was" % (name, error))
                continue
            if repo is None or TOPIC not in repo["topics"]:
                self.left_out.append((name, "no longer has the topic %s" % TOPIC))
                continue
            found[repo["id"]] = repo
            names.add(repo["name"].lower())
        return list(found.values()), kept

    # --- Reading -------------------------------------------------------------

    def read(self, repos):
        """A candidate entry for every repository that has one, new and changed ones first: when the requests of a
        run do not reach for all, the rest keep what the list said, and go first next time."""
        def order(repo):
            seen = self.previous.seen.get(str(repo["id"]), {})
            changed = seen.get("pushed") != repo["pushed"]
            return (0 if changed else 1, seen.get("checked", ""), repo["created"], repo["name"].lower())

        out = []
        for repo in sorted(repos, key=order):
            reason = self.registry.why_blocked(repo["name"])
            if reason:
                self.left_out.append((repo["name"], "blocked: " + reason))
                continue
            before = self.previous.entries_of(repo["id"], repo["name"])
            seen = dict(self.previous.seen.get(str(repo["id"]), {}))
            seen["name"] = repo["name"]
            try:
                releases = self.github.releases(repo["name"])
                out += self._repository(repo, releases, before, seen)
                seen["checked"] = now()
                # One left unfinished counts as changed, so that it goes first next time.
                if repo["name"] not in self.deferred:
                    seen["pushed"] = repo["pushed"]
            except OutOfRequests:
                self.deferred.append(repo["name"])
                out += [self._kept(repo, e) for e in before]
            except Missing:
                self.left_out.append((repo["name"], "the repository is gone or private"))
                continue
            except Failed as error:
                self.notes.append("%s: not read (%s), kept as it was" % (repo["name"], error))
                out += [self._kept(repo, e) for e in before]
            self.seen[str(repo["id"])] = seen
        return out

    def _kept(self, repo, entry):
        """The entry as it was, with what the search says of the repository now."""
        kept = json.loads(json.dumps(entry))
        kept["stars"] = repo["stars"]
        kept["repo"] = repo["name"]
        kept.setdefault("crawl", {})["repo_id"] = repo["id"]
        kept["crawl"]["topics"] = repo["topics"]
        return {"entry": kept, "created": repo["created"], "info": None}

    def _repository(self, repo, releases, before, seen):
        """[] or [candidate] of a repository whose releases were read."""
        usable, reasons, downloads = self._releases(releases)
        if not usable:
            reason = "; ".join(reasons[:3]) or "no release v<version> with <id>.pck"
            self.left_out.append((repo["name"], reason))
            seen.pop("rejected", None)
            return []
        rejected = seen.get("rejected", {})
        still = {}
        old_versions = {}
        for entry in before:
            for version in entry.get("versions", []):
                old_versions[(version.get("tag"), version.get("asset"))] = (entry, version)
        versions = []
        infos = {}
        mod_id = ""
        later = False
        for release in usable:
            if len(versions) >= MOST_VERSIONS:
                break
            key = str(release["asset"])
            past = rejected.get(key)
            if past and past.get("stamp") == release["stamp"] and past.get("size") == release["size"] \
                    and not self._free(past.get("id", ""), repo):
                still[key] = past
                reasons.append("%s: %s" % (release["tag"], past.get("reason", "")))
                continue
            old = old_versions.get((release["tag"], release["asset"]))
            record = None
            if old and old[1].get("size") == release["size"] and old[1].get("stamp") == release["stamp"]:
                record = dict(old[1], notes=release["notes"], date=release["date"],
                              url=self.github.release_url(repo["name"], release["tag"], release["name"]))
                record_id = old[0]["id"]
            # What the entry says of the mod is read from the newest version's pack.
            wants_info = not versions and not self._same_info(before, release)
            if record is None or wants_info:
                if release["size"] > self.download_left:
                    later = True
                    continue
                try:
                    record, info = self._pack(repo, release)
                    record_id = info["id"]
                except Refused as error:
                    reasons.append("%s: %s" % (release["tag"], error))
                    if error.lasting:
                        still[key] = {"stamp": release["stamp"], "size": release["size"], "reason": str(error),
                                      "id": error.mod_id}
                    continue
                except (Failed, Missing) as error:
                    later = True
                    reasons.append("%s: not downloaded (%s)" % (release["tag"], error))
                    continue
                infos[release["tag"]] = info
            if mod_id and record_id != mod_id:
                reasons.append("%s: another id (%s) than the newest release" % (release["tag"], record_id))
                continue
            refusal = self._claim(record_id, repo)
            if refusal:
                reasons.append("%s: %s" % (release["tag"], refusal))
                still[key] = {"stamp": release["stamp"], "size": release["size"], "reason": refusal, "id": record_id}
                continue
            mod_id = record_id
            versions.append(record)
        if still:
            seen["rejected"] = still
        else:
            seen.pop("rejected", None)
        if later:
            self.deferred.append(repo["name"])
        if not versions:
            self.left_out.append((repo["name"], "; ".join(reasons[:3]) or "left for the next run"))
            return [self._kept(repo, e) for e in before] if later else []
        if reasons:
            self.notes.append("%s: %s" % (repo["name"], "; ".join(reasons[:3])))
        old_entry = next((e for e in before if e["id"] == mod_id), None)
        # The newest version's pack was read just now, or the entry already says what it says.
        newest = next((r for r in usable if r["tag"] == versions[0]["tag"]), None)
        info = infos.get(versions[0]["tag"])
        if info is None and not (old_entry and self._same_info([old_entry], newest)):
            if old_entry is None:
                self.deferred.append(repo["name"])
                return []
        entry = {
            "id": mod_id, "repo": repo["name"], "stars": repo["stars"], "downloads": downloads,
            "created": day(repo["created"]), "updated": max(v.get("date", "") for v in versions),
            "versions": versions,
            "crawl": {"repo_id": repo["id"], "topics": repo["topics"], "about": repo["about"]},
        }
        if info is None:
            for field in ("name", "author", "description", "side", "picture", "contents"):
                if field in old_entry:
                    entry[field] = old_entry[field]
            for field in ("info_from", "info_asset", "info_stamp", "own_tags", "overrides", "scan"):
                if field in old_entry.get("crawl", {}):
                    entry["crawl"][field] = old_entry["crawl"][field]
        return [{"entry": entry, "created": repo["created"], "info": info}]

    def _same_info(self, before, release):
        """Whether an entry of the list already says what this release's pack says."""
        return release is not None and any(
            e.get("crawl", {}).get("info_from") == release["tag"]
            and e["crawl"].get("info_asset") == release["asset"]
            and e["crawl"].get("info_stamp") == release["stamp"]
            and e["crawl"].get("scan") == self.scan_key for e in before)

    def _releases(self, releases):
        """([release...] newest version first, [why others are not], downloads of all packs)."""
        usable = []
        reasons = []
        downloads = 0
        for raw in releases:
            if not isinstance(raw, dict):
                continue
            assets = [a for a in raw.get("assets") or [] if isinstance(a, dict) and isinstance(a.get("name"), str)]
            packs = [a for a in assets if a["name"].endswith(".pck")]
            downloads += sum(max(int(a.get("download_count") or 0), 0) for a in packs)
            if raw.get("draft") or raw.get("prerelease"):
                continue
            tag = str(raw.get("tag_name", ""))
            shown = texts.line(tag, 40)
            if not tag.startswith("v") or not texts.VERSION.fullmatch(tag[1:]):
                reasons.append("%s: a tag is v and the version" % shown)
                continue
            if len(packs) != 1:
                reasons.append("%s: %d packs, not one" % (shown, len(packs)))
                continue
            asset = packs[0]
            mod_id = asset["name"][:-4]
            if not texts.ID.fullmatch(mod_id) or mod_id == CORE_ID:
                reasons.append("%s: the pack is not named <id>.pck" % shown)
                continue
            size = int(asset.get("size") or 0)
            if asset.get("state", "uploaded") != "uploaded" or size <= 0:
                reasons.append("%s: the pack is not uploaded" % shown)
                continue
            if size > MOST_PACK:
                reasons.append("%s: the pack is larger than %d MB" % (shown, MOST_PACK >> 20))
                continue
            notes = "\n".join(l for l in str(raw.get("body") or "").split("\n")
                              if not l.startswith("**Full Changelog**"))
            digest = str(asset.get("digest") or "")
            usable.append({
                "tag": tag, "version": tag[1:], "id": mod_id, "asset": asset.get("id"), "size": size,
                "stamp": str(asset.get("updated_at", "")), "date": day(raw.get("published_at")),
                "notes": texts.block(notes, NOTES_MOST), "name": asset["name"],
                "digest": digest[7:] if digest.startswith("sha256:") else "",
                "sums": next((a for a in assets if a["name"] == "SHA256SUMS"
                              and int(a.get("size") or 0) <= MOST_SUMS), None) is not None,
            })
        usable.sort(key=lambda r: texts.version_key(r["version"]), reverse=True)
        return usable, reasons, downloads

    def _pack(self, repo, release):
        """Downloads a pack and reads it: (version record, what it says of the mod)."""
        url = self.github.release_url(repo["name"], release["tag"], release["name"])
        with tempfile.TemporaryFile() as out:
            size = self.github.download(url, out, min(MOST_PACK, release["size"]))
            self.download_left -= size
            if size != release["size"]:
                raise Refused("the file is not of the size the release says", False)
            out.seek(0)
            digest = hashlib.sha256()
            while True:
                chunk = out.read(1 << 20)
                if not chunk:
                    break
                digest.update(chunk)
            sha = digest.hexdigest()
            if release["digest"] and release["digest"].lower() != sha:
                raise Refused("the file is not the one GitHub says", False)
            if release["sums"] and self._sum_of(repo, release) not in ("", sha):
                raise Refused("SHA256SUMS says another file", False)
            try:
                info = self._info(repo, release, Pack(out))
            except BadPack as error:
                raise Refused(str(error))
        record = {"version": release["version"], "api": info.pop("api"), "requires": info.pop("requires"),
                  "conflicts": info.pop("conflicts"), "url": url, "size": size, "sha256": sha,
                  "date": release["date"], "notes": release["notes"], "tag": release["tag"],
                  "asset": release["asset"], "stamp": release["stamp"]}
        return record, info

    def _sum_of(self, repo, release):
        """The pack's line of SHA256SUMS, "" if it has none."""
        out = io.BytesIO()
        self.github.download(self.github.release_url(repo["name"], release["tag"], "SHA256SUMS"), out, MOST_SUMS)
        for line in out.getvalue().decode("utf-8", "replace").split("\n"):
            parts = line.split()
            if len(parts) == 2 and parts[1].lstrip("*") == release["name"]:
                return parts[0].lower()
        return ""

    def _info(self, repo, release, pack):
        mod_id = release["id"]
        folder = "res://mods/%s/" % mod_id
        raw = pack.read(folder + "mod.json", MOST_MOD_JSON)
        if raw is None:
            raise Refused("no mod.json of %s in the pack, or one larger than %d KB" % (mod_id, MOST_MOD_JSON >> 10))
        try:
            data = json.loads(raw.decode("utf-8-sig"))
        except (ValueError, RecursionError):
            raise Refused("mod.json is not JSON")
        if not isinstance(data, dict):
            raise Refused("mod.json is not an object")
        if str(data.get("id", mod_id)) != mod_id:
            raise Refused("mod.json names another id than %s.pck" % mod_id)
        if str(data.get("version", "")) != release["version"]:
            raise Refused("mod.json says another version than the tag")
        scripts, partial, overrides = self._scripts(pack, folder)
        # Patches named in mod.json change the game, which its scripts need not say.
        overrides = overrides or bool(data.get("patches"))
        if partial:
            self.notes.append("%s: too much to read, what it adds may be short" % repo["name"])
        key = "%s@%s" % (repo["name"], release["tag"])
        self.to_scan[key] = scripts
        api = str(data.get("api", ""))
        side = data.get("side", "both")
        return {
            "id": mod_id,
            "api": api if re.fullmatch(r"[0-9]{1,4}(\.[0-9]{1,4}){0,2}", api) else "",
            "requires": _needs(data.get("requires")),
            "conflicts": _needs(data.get("conflicts")),
            "name": texts.line(data.get("name"), 60) or mod_id,
            "author": texts.line(data.get("author"), 40),
            "description": texts.description(data.get("description")),
            "side": side if side in ("server", "client", "both") else "both",
            "own_tags": texts.tags(data.get("tags")),
            "picture": self._picture(repo, release, data.get("picture")),
            "overrides": overrides,
            "scan_of": key,
            "tag": release["tag"], "asset": release["asset"], "stamp": release["stamp"],
        }

    @staticmethod
    def _scripts(pack, folder):
        """({path in the mod: text} of its scripts, whether some were left out, whether it replaces game files)."""
        out = {}
        total = 0
        partial = False
        overrides = False
        for path in sorted(pack.files):
            own = path.startswith(folder)
            if not own and not path.startswith("res://.godot/") and path != "res://project.binary" \
                    and not path.endswith((".remap", ".uid", ".import")):
                overrides = True
            if not path.endswith(".gd"):
                continue
            data = pack.read(path, MOST_SCRIPT)
            if data is None or total + len(data) > MOST_SCRIPTS or len(out) >= MOST_SCRIPT_FILES:
                partial = True
                continue
            total += len(data)
            name = path[len(folder):] if own else "overrides/" + path[6:]
            out[name] = data.decode("utf-8", "replace")
        return out, partial, overrides

    def _picture(self, repo, release, path):
        """The address of the mod's picture in its repository at the release's tag, "" if it has none that will do."""
        if not isinstance(path, str) or not path:
            return ""
        if len(path) > 200 or not PICTURE_PATH.fullmatch(path) or ".." in path.split("/"):
            self.notes.append("%s: the picture's path is not a path in the mod" % repo["name"])
            return ""
        url = self.github.raw_url(repo["name"], release["tag"], path)
        out = io.BytesIO()
        try:
            self.github.download(url, out, MOST_PICTURE, 60.0)
        except (Failed, Missing) as error:
            self.notes.append("%s: no picture (%s)" % (repo["name"], "not found" if isinstance(error, Missing)
                                                       else error))
            return ""
        size = size_of(out.getvalue())
        if size is None or not (0 < size[0] <= MOST_PIXELS and 0 < size[1] <= MOST_PIXELS):
            self.notes.append("%s: the picture is no PNG, JPEG or WebP of at most %d pixels a side"
                              % (repo["name"], MOST_PIXELS))
            return ""
        return url

    # --- Whose id ------------------------------------------------------------

    def _official(self, name):
        return self.owner != "" and name.split("/")[0].lower() == self.owner

    def _owner_of(self, mod_id):
        return self.registry.pinned.get(mod_id), self.previous.ids.get(mod_id)

    def _claim(self, mod_id, repo):
        """"" if the repository may have the id, else why not. New claims of one run are settled by settle()."""
        reason = self.registry.why_blocked(mod_id=mod_id)
        if reason:
            return "blocked: " + reason
        pinned, owner = self._owner_of(mod_id)
        if pinned:
            return "" if repo["name"].lower() == pinned else "the id %s is given to %s" % (mod_id, pinned)
        if mod_id.startswith(OWN_PREFIX) and not self._official(repo["name"]):
            return "ids that start with %s are the game's own" % OWN_PREFIX
        if owner:
            same_name = owner["repo"].lower() == repo["name"].lower()
            # A repository made anew under an old name is another one, unless it is the owner's.
            if owner.get("repo_id") == repo["id"] or (same_name and (not owner.get("repo_id")
                                                                    or self._official(repo["name"]))):
                return ""
            return "the id %s belongs to %s" % (mod_id, owner["repo"])
        return ""

    def _free(self, mod_id, repo):
        return mod_id != "" and self._claim(mod_id, repo) == ""

    def settle(self, candidates):
        """One entry an id: of two that are new at once, the older repository's."""
        out = {}
        for candidate in sorted(candidates, key=lambda c: (c["created"], c["entry"]["repo"].lower())):
            mod_id = candidate["entry"]["id"]
            repo = candidate["entry"]["repo"]
            reason = self.registry.why_blocked(repo, mod_id)
            if reason:
                self.left_out.append((repo, "blocked: " + reason))
            elif mod_id in out:
                reason = "the id %s belongs to %s" % (mod_id, out[mod_id]["entry"]["repo"])
                self.left_out.append((repo, reason))
                self._remember_refused(candidate["entry"], reason)
            else:
                out[mod_id] = candidate
        return list(out.values())

    def _remember_refused(self, entry, reason):
        """So that the packs of a repository whose id is another's are not downloaded every run."""
        seen = self.seen.get(str(entry.get("crawl", {}).get("repo_id")))
        if seen is None:
            return
        for version in entry["versions"]:
            seen.setdefault("rejected", {})[str(version.get("asset"))] = {
                "stamp": version.get("stamp"), "size": version.get("size"), "reason": reason, "id": entry["id"]}

    # --- Contents and the entry ------------------------------------------------

    def finish(self, candidate, scanned):
        """The entry as mods.json has it."""
        entry = candidate["entry"]
        info = candidate["info"]
        crawl = entry.setdefault("crawl", {})
        if info:
            for field in ("name", "author", "side", "picture", "description"):
                entry[field] = info[field]
            crawl.update(info_from=info["tag"], info_asset=info["asset"], info_stamp=info["stamp"],
                         own_tags=info["own_tags"], overrides=info["overrides"], scan=self.scan_key)
            result = scanned.get(info["scan_of"])
            if result is None:
                entry.pop("contents", None)
                entry["crawl"]["scanned"] = []
            else:
                entry["contents"] = _contents(result, info["overrides"])
                crawl["scanned"] = texts.tags(result.get("tags"), most=MOST_FOUND_TAGS)
        elif "crawl" in candidate["entry"] and "scanned" not in crawl:
            old = next((e for e in self.previous.mods if e["id"] == entry["id"]), {})
            crawl["scanned"] = old.get("crawl", {}).get("scanned", [])
        if "own_tags" in crawl:
            topics = [t for t in crawl.get("topics", []) if t != TOPIC]
            entry["tags"] = texts.tags(crawl["own_tags"], topics)
            entry["auto_tags"] = [t for t in crawl.get("scanned", []) if t not in entry["tags"]]
        else:
            # An entry kept from a list the game's release wrote.
            entry.setdefault("tags", [])
        if not entry.get("description"):
            entry["description"] = texts.description(crawl.get("about", ""))
        entry["official"] = self._official(entry["repo"])
        entry["featured"] = self.registry.is_featured(entry["repo"], entry["id"])
        return entry


def _needs(value):
    """{mod id: versions} of "requires" or "conflicts", which may also be a list of ids."""
    if isinstance(value, list):
        value = {str(v): "" for v in value[:MOST_NEEDS]}
    if not isinstance(value, dict):
        return {}
    return {k: texts.line(value[k] if isinstance(value[k], str) else "", 40)
            for k in list(value)[:MOST_NEEDS] if texts.ID.fullmatch(str(k))}


def _contents(result, overrides):
    """What ModContents.scan said, held to its shape and to small sizes."""
    def words(value, most):
        if not isinstance(value, list):
            return []
        return [w for w in (texts.line(v, 48) for v in value[:most]) if w]

    adds = result.get("adds") if isinstance(result.get("adds"), dict) else {}
    return {"adds": {texts.line(k, 24): min(int(v), 9999) for k, v in list(adds.items())[:24]
                     if isinstance(v, (int, float)) and v > 0},
            "effects": words(result.get("effects"), 32), "hooks": words(result.get("hooks"), 64),
            "overrides": bool(result.get("overrides")) or overrides}


# --- The scan ------------------------------------------------------------------------

def scan(to_scan, godot, project, log):
    """{key: what ModContents.scan of the game says} of {key: {path: text}}, by the client's own copy of it, in a
    headless Godot that is given texts and no pack."""
    if not to_scan:
        return {}
    with tempfile.TemporaryDirectory() as work:
        def run(part, seconds):
            source = os.path.join(work, "scan.json")
            target = os.path.join(work, "scanned.json")
            with open(source, "w", encoding="utf-8") as f:
                json.dump(part, f)
            if os.path.exists(target):
                os.remove(target)
            try:
                done = subprocess.run(
                    [godot, "--headless", "--path", project, "--script", "res://tools/scan_contents.gd", "--",
                     "--in=" + source, "--out=" + target],
                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=seconds, check=False)
                with open(target, encoding="utf-8") as f:
                    return json.load(f)
            except (OSError, ValueError, subprocess.TimeoutExpired) as error:
                log("catalogue: the scan did not answer (%s)" % type(error).__name__)
                if isinstance(error, FileNotFoundError) and "done" in locals():
                    log(done.stdout.decode("utf-8", "replace")[-2000:])
                return None

        results = run(to_scan, SCAN_SECONDS)
        if results is None:
            # One of them may be what stops it: each by itself.
            results = {}
            failed = 0
            for key in to_scan:
                one = run({key: to_scan[key]}, 60)
                if one is None:
                    failed += 1
                    if failed >= 3 and not results:
                        raise Stop("the scan of contents does not run")
                else:
                    results.update(one)
        return results


def scan_key(project):
    """Changes when what a pack is read for changes."""
    digest = hashlib.sha256()
    for path in ("shared/mod_contents.gd", "shared/mod_tags.gd", "shared/mod_tags.json"):
        try:
            with open(os.path.join(project, path), "rb") as f:
                digest.update(f.read())
        except OSError:
            digest.update(b"-")
    return "%d-%s" % (CRAWLER, digest.hexdigest()[:12])


# --- The run -------------------------------------------------------------------------

def run(github, registry, previous_data, owner, godot, project, listed=None, force=False, log=print,
        download_budget=2048 * 1024 * 1024):
    """(mods.json as data or None if the list published before is to stay, the crawl, why it stays)."""
    previous = Previous(previous_data)
    crawl = Crawl(github, registry, previous, owner, scan_key(project), log, download_budget)
    try:
        repos, kept = crawl.find(listed)
    except (Failed, Missing) as error:
        return None, crawl, "the repositories could not be listed: %s" % error
    candidates = crawl.read(repos)
    candidates += [{"entry": e, "created": "", "info": None} for e in kept]
    chosen = crawl.settle(candidates)
    scanned = scan(crawl.to_scan, godot, project, log)
    mods = [crawl.finish(c, scanned) for c in chosen]
    mods.sort(key=lambda e: (str(e.get("name", e["id"])).casefold(), e["id"]))

    before = [e for e in previous.mods if not registry.why_blocked(str(e.get("repo", "")), e["id"])]
    if not force:
        if before and (not mods or len(mods) * 2 < len(before)):
            return None, crawl, "found %d mods where the list has %d" % (len(mods), len(before))
        if not mods and not previous.mods:
            return None, crawl, "no mods yet"

    ids = dict(previous.ids)
    for entry in mods:
        ids[entry["id"]] = {"repo": entry["repo"], "repo_id": entry.get("crawl", {}).get("repo_id", 0)}
    data = {"format": FORMAT, "generated": now(), "scan": crawl.scan_key, "mods": mods, "ids": ids,
            "seen": crawl.seen}
    return data, crawl, ""
