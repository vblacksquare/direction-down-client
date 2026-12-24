# Direction Down: the client

One program that installs versions of the game Direction Down from GitHub, keeps several side by side, installs mods
and starts the chosen version. It needs no server of ours: everything is read from the releases of this repository.

The game itself has a repository of its own, which is private. Its versions are published here, among the releases,
beside the client's. The server list and joining a server are in the game.

- [For players](#for-players)
- [Working on the client](#working-on-the-client)
- [What is shared with the game](#what-is-shared-with-the-game)
- [Releases](#releases)
- [How it works](#how-it-works)
- [What the hashes protect from, and what they do not](#what-the-hashes-protect-from-and-what-they-do-not)

## For players

Download *Client* for your system from the Releases page, unpack it and start it. It lists the versions of the game:
**Install**, then **Play**. From then on it updates itself.

No build is signed with a developer certificate. Windows SmartScreen warns about the client the first time (**More
info**, **Run anyway**), and on macOS the downloaded app has to be released from quarantine
(`xattr -dr com.apple.quarantine "Direction Down Client.app"`). The versions the client downloads itself are not
quarantined.

### Your folders

`%APPDATA%\DirectionDownClient` on Windows, `~/Library/Application Support/DirectionDownClient` on macOS,
`~/.local/share/DirectionDownClient` on Linux: `versions/`, `downloads/` (unfinished), `mods/` and `mods.cfg`
(shared by all versions), `client/` (newer clients), `logs/`, `backups/`, `client.cfg`.

The client opens in the language chosen in it, else in the one the game's settings name, else in the system's. Settings
saved before the game spoke English (`version` below 3) mean Russian, in the game as well: an update switches nobody's
language.

Saves, profile and settings are the game's own and shared by all versions. When a version older than the one played
last is started, they are copied to `backups/` first. Eight copies are kept; the latest one taken from the newest
version is never rotated away.

A mod that needs a newer mod API than the chosen version has is marked, and the game starts without it.

### What is never done to your files

* A version is put together beside the installed ones and takes a place only when every file of it is there and
  adds up. A swap or a removal that a power cut stopped is ended at the next start.
* While a game runs, also one started before the client was closed and opened again, no mod's pack is replaced or
  removed: a downloaded one waits as `<id>.pck.new` and takes its place when the game closes. Its version is not
  checked, repaired or removed either.
* One client runs at a time (`client.lock`: the process id and the program's name, so a crash shuts nobody out).

## Working on the client

A [Godot](https://godotengine.org) 4.8 project. Nothing else is needed to open and start it:

```bash
godot --path .
```

```bash
tools/test.sh
```

runs `tests/*.gd`, each against a local stand-in for GitHub (`tests/mock_github.py`, needs python3): install from
nothing, update by parts, a cut and resumed download, a corrupt file, the API's rate limit, no network, a full disk, a
client update, mods, and every screen and state.

```bash
SHOTS=/tmp/client-shots SIZE=1280x720 tools/test.sh screens
```

draws every screen without a window and saves it (macOS).

Lint: `gdlint src tests tools` (settings in `gdlintrc`, `pip install gdtoolkit==4.5.0`).

The scripts use `GODOT` if set, else the macOS app, else `godot` on the `PATH`.

### With the game's sources

These need the game's repository beside this one (`../direction-down`), or where `GAME=path` says.

```bash
tools/try.sh
```

serves exports of the game as releases on this machine and opens the client against them: install the older version,
update to the newer one (only the changed parts are downloaded), switch between them, install a mod of the catalogue
(the examples of the game's `mods_src/`), press Play. Ctrl+C stops everything. The client and the game it starts get a
home folder of their own, `.home` beside the exports: your settings, profile and saves are not touched. It is kept from
run to run and started afresh when the builds change, or with `--fresh`.

It takes the exports in `build/try` of the game's sources (`TRY_DIR` names another folder), one per version, named by
the version, the older one the lower number:

| System | In `build/try` |
| --- | --- |
| macOS | `0.1.0.zip` and `0.2.0.zip`, as `--export-release "macOS"` writes them |
| Windows, Linux | folders `0.1.0/` and `0.2.0/`, each with the exported program in it |

Each is exported from the commit it stands for:

```bash
godot --headless --path ../direction-down --export-release "macOS" build/try/0.2.0.zip
```

Other builds can be named instead: `tools/try.sh 0.1.0=path 0.2.0=path`. A text beside a build with the ending `.md`
(`0.2.0.md`) is what the client shows as new in it: the title on the first line, an empty line, then Markdown
(headings, lists, bold), as in the message of a release's tag.

`tools/try.sh --prepare` only makes the releases and prints what the update downloads. `tools/try.sh --check` does the
same walk without a window, the game started headless, and says whether all of it worked.

```bash
REAL_BUILD=../direction-down/build/try/0.2.0.zip tools/test.sh real
```

publishes a real export of the game for this system, installs it through the client with a mod and starts it
headless.

`tools/release_local.sh` turns exports of the game into releases laid out as GitHub serves them, says how much
updating from each to the next downloads, and serves them (`tools/release_local.sh OUT 0.1.0=path 0.2.0=path --serve`).

## What is shared with the game

The look of the menus, the rules by which mods fit a version of the game, the fonts, a few sounds and the texts about
mods are the game's. Their copies are committed here (`shared/`, `assets/`, `mods/core/mod.json`, `icon.svg`), so that
the client is whole without the game; `shared/from.txt` says which commit of the game they are from.

**Never edit them here.** Change the original in the game, commit it there, then:

```bash
tools/sync.sh
```

It copies from the game's `main` (`tools/sync.sh REF` from another commit) and checks that every script of the client
still compiles: a copy that names something of the game the client does not have is copied too (the lists in
`tools/sync.sh`) or gets a stand-in in `src/stubs/`.

```bash
tools/sync.sh --check
```

says what has changed in the game since. A different look can wait. **The rules of mods cannot**
(`mod_info`, `mod_requirements`, `mod_set`, `mod_library`, `mod_start`, `modpack`, `pck_reader`): with older ones the
client may call a mod fit for a game that will then refuse it. Bring them here and release a client before the game that
has them. The game's release workflow warns when the copies differ.

## Releases

Everything is published in this repository, by two workflows that do not know of each other:

| Tag | Published by | Writes in the `index` release |
| --- | --- | --- |
| `client-v1.0.0`: the client | this repository, `.github/workflows/release.yml` | `client.json` |
| `v0.1.0`: the game | the game's repository, with a token that may write here | `versions.json`, `mods.json`, the mod packs |

Never delete or rename the `index` release (*Versions and mods*): it is what clients read.

### Releasing the client

1. `tools/sync.sh --check`, and `tools/sync.sh` if anything differs that has to come along.
2. Raise `config/version` in `project.godot` and commit.
3. Tag with the same version and push the tag. The first line of the tag's message is the title, the rest (Markdown)
   the notes; without `--cleanup=verbatim` git drops the headings (lines that start with `#`).

   ```bash
   git tag -a client-v1.1.0 --cleanup=verbatim -F ~/notes.md
   ```

   ```bash
   git push origin client-v1.1.0
   ```

A running client downloads the new one beside its data and starts it from the next launch on; if the new one fails to
reach its first screen twice, the client that offered it is started again.

The game's releases use the tools of this repository (`tools/make_release.gd`, `tools/make_catalogue.gd`,
`tools/ci/`), at the tag that `CLIENT_TAG` in the game's `release.yml` names. After a change of the format of the
manifest or of the index, raise it there.

### Where the address is

[`github.json`](github.json) is the one place: `repo` (`owner/name`) and, for a mirror or a test, `web` and `api`. The
command line overrides it: `-- --repo=owner/name`, `--github-web=`, `--github-api=`.

`repo` is committed **empty**, and must stay so until the repository exists: a made-up name could be registered by
anybody, and the client would run what they publish. With no address the client says so on Play, Versions and
Mods, makes no request and still starts what is installed. A client built by the release workflow gets the
repository it is released in. A client run from the sources takes it from the file or the command line.

## How it works

The release tagged `index` holds three lists, so that the client needs no API call (60 an hour without a token):

| File | Contents |
| --- | --- |
| `versions.json` | Every version of the game: tag, date, channel (`stable` or `test`), title, notes, mod API, sizes, the address of its `manifest.json`. |
| `client.json` | The newest client, the same way. |
| `mods.json` | The mod catalogue: name, author, tags, description by language, picture, and every version with its mod API, requirements, conflicts, size and SHA-256. |

Without `versions.json` and `client.json` the client falls back to the releases API and takes every release that has a
`manifest.json`; there is no catalogue then. What was read last is kept, so without a network the installed versions
still start.

A version's release holds `manifest.json`, the game's files under flat names
(`direction-down-0.2.0-windows--direction-down.exe`) and, for every file of 1 MB or more, a table of its chunks
(`….chunks.json`). The manifest lists per platform every file with its size and SHA-256 and which one is run. The mod
API and the version of the base game in it are read from the exported game itself.

Mods published by others in their own GitHub repositories are installed from the "My mods" tab by `owner/repo`.

### Updates by parts

A chunk table cuts a `.pck`, also one inside the program, along its file table, and everything else into 1 MiB
blocks. The client builds a new version from the chunks an installed one already has and asks only for the rest
with `Range` requests; the whole file's SHA-256 is checked, and a file that does not add up is downloaded whole.
Between builds that differ only in code this is 1.3–4 MB of 270; new models, textures and music are downloaded
as they are. The download is resumed where it stopped.

## What the hashes protect from, and what they do not

Every file's SHA-256 is checked before it is used. **This protects from damage**: a download that was cut, mixed up
or changed on the way, a failing disk.

**It does not protect from somebody who can publish releases.** The hashes come from the same releases as the files:
whoever takes over the repository, or an account that may publish there, can put out a client and a game that pass
every check, and the client will start them on every player's computer. A mod installed by `owner/repo` has no hash
at all, and is as trustworthy as its author: a mod is a program.

The client asks only GitHub, over https (redirects too), besides an address it was pointed at itself
(`github.json`, `--github-web`, `--github-api`, `--mods-api`); an address a list or a manifest names elsewhere is
refused.

What the owner can do about it:

* Turn on two-factor sign-in (better a passkey or a hardware key) on every account with write access.
* Give write access, and with it the right to publish releases, to as few as possible; protect the `v*` and
  `client-v*` tags and the `index` release with a repository rule; review changes to `.github/workflows/`.
* Never keep a token that can write releases outside GitHub Actions.

A signature would be the next step (not built):

1. The owner makes an RSA key pair once (the engine verifies RSA, not `minisign`'s Ed25519); the private key stays
   off GitHub.
2. The public key is part of the client (a file in its pack), so only a new client can change it.
3. The release scripts sign `versions.json`, `client.json`, `mods.json` and every `manifest.json`, as `minisign` does: `<file>.sig`.
4. The client checks the signature (`Crypto.verify`) before it reads a list or a manifest.
5. Signing is then a step of the owner's by hand: a stolen GitHub account can publish, but not what a client takes.

