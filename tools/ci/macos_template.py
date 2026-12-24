#!/usr/bin/env python3
"""Makes an export template for macOS that may ask for the local network: a build UUID of its own, and the reason.

    python3 tools/ci/macos_template.py [TEMPLATE.zip]

Every program exported with Godot has the UUID of Godot's template in its executable. macOS tells programs apart by it
when it decides who may use the local network (Apple's TN3179 and TN3178): with one UUID for the game, the client and
every other Godot program it mixes them up, and the game cannot join a server over Wi-Fi though the player allowed it.
The UUID made here depends on the bundle identifier alone, so it stays the same from version to version. The reason is
what the question of macOS shows the player.

The preset "macOS" in export_presets.cfg says the identifier and, as custom_template/release, where the result goes; Godot
signs the program after it. Without the result that export fails. TEMPLATE.zip is the macos.zip of the installed export
templates unless said. The game and the client have the same copy of this script.
"""

import os
import re
import struct
import sys
import uuid
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LC_UUID = 0x1B
MAGIC_64 = 0xFEEDFACF
# What macOS shows under "would like to find devices on your local network", by language; the first is for all others.
REASON = {
    "en": "To join games in your network, over Wi-Fi or a VPN, and to let friends join yours.",
    "ru": "Чтобы заходить в игры в вашей сети, по Wi-Fi или VPN, и чтобы друзья могли зайти к вам.",
}
REASON_KEY = "NSLocalNetworkUsageDescription"
CPUS = {0x0100000C: "arm64", 0x01000007: "x86_64"}


def with_uuid(data, bundle_id, name):
    """The executable `data` (64 bit, one architecture) with the UUID of `bundle_id`."""
    magic, cpu, _, _, commands = struct.unpack_from("<5I", data)
    if magic != MAGIC_64 or cpu not in CPUS:
        sys.exit("macos_template: %s is not an executable this script knows" % name)
    at = 32
    for _ in range(commands):
        command, size = struct.unpack_from("<2I", data, at)
        if command == LC_UUID:
            own = uuid.uuid5(uuid.NAMESPACE_DNS, "%s/%s" % (bundle_id, CPUS[cpu]))
            return data[:at + 8] + own.bytes + data[at + 24:]
        at += size
    sys.exit("macos_template: %s has no UUID to replace" % name)


def with_reason(plist):
    """Info.plist of the template (`plist`, still with Godot's $placeholders, so no plist reader takes it)."""
    text = plist.decode("utf-8")
    end = text.rindex("</dict>")
    return (text[:end] + "\t<key>%s</key>\n\t<string>%s</string>\n" % (REASON_KEY, REASON["en"]) + text[end:]).encode("utf-8")


def preset(option):
    """What export_presets.cfg says of `option`, which only the preset for macOS has."""
    with open(os.path.join(ROOT, "export_presets.cfg"), encoding="utf-8") as f:
        found = re.findall('^%s="(.+)"$' % re.escape(option), f.read(), re.MULTILINE)
    if len(found) != 1:
        sys.exit("macos_template: export_presets.cfg has to say %s once" % option)
    return found[0]


def installed():
    """macos.zip of the export templates of the Godot that exports (GODOT_VERSION, 4.8-stable)."""
    version = os.environ.get("GODOT_VERSION", "4.8-stable").replace("-", ".")
    for folder in ("~/Library/Application Support/Godot", "~/.local/share/godot"):
        path = os.path.join(os.path.expanduser(folder), "export_templates", version, "macos.zip")
        if os.path.exists(path):
            return path
    sys.exit("macos_template: the export templates of Godot %s are not installed" % version)


def main():
    if len(sys.argv) > 2 or sys.argv[1:2] in (["-h"], ["--help"]):
        sys.exit("usage: tools/ci/macos_template.py [TEMPLATE.zip]")
    bundle_id = preset("application/bundle_identifier")
    out = os.path.join(ROOT, preset("custom_template/release"))
    changed = 0
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with zipfile.ZipFile(sys.argv[1] if len(sys.argv) == 2 else installed()) as template, \
            zipfile.ZipFile(out + ".part", "w", zipfile.ZIP_DEFLATED, compresslevel=1) as made:
        for entry in template.infolist():
            name = os.path.basename(entry.filename)
            if name.startswith("godot_macos_debug."):
                continue  # only releases are exported with it
            data = template.read(entry)
            if name.startswith("godot_macos_release."):
                data = with_uuid(data, bundle_id, name)
                changed += 1
            if name == "Info.plist":
                data = with_reason(data)
                resources = os.path.dirname(entry.filename) + "/Resources/"
                for language, reason in REASON.items():
                    made.writestr("%s%s.lproj/InfoPlist.strings" % (resources, language),
                                  '%s = "%s";\n' % (REASON_KEY, reason))
            made.writestr(entry, data, zipfile.ZIP_DEFLATED, 1)
    if not changed:
        sys.exit("macos_template: no executable in the template")
    os.replace(out + ".part", out)


main()
