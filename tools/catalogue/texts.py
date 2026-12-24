"""What strangers write (names, descriptions, notes) is shown on players' screens: it is cleaned here, before it gets
into mods.json. The client cleans it once more (src/core/mod_store.gd) and never reads it as markup."""

import re
import unicodedata

TAG = re.compile(r"[a-z0-9][a-z0-9-]{0,34}")
ID = re.compile(r"[a-z0-9_]{1,64}")
VERSION = re.compile(r"[0-9][0-9A-Za-z.+-]{0,40}")
MOST_TAGS = 12

# Control characters, format characters (among them the ones that turn the direction of text), surrogates, private and
# unassigned code points.
DROPPED = ("Cc", "Cf", "Cs", "Co", "Cn")
# More combining marks than this on one letter are a way to paint over other lines.
MOST_MARKS = 2


def _clean(value, newlines):
    if not isinstance(value, str):
        return ""
    value = unicodedata.normalize("NFC", value[:20000]).replace("\r\n", "\n").replace("\r", "\n")
    out = []
    marks = 0
    for c in value:
        if c == "\n" and newlines:
            out.append(c)
            marks = 0
            continue
        if c in "\t\n" or unicodedata.category(c) in ("Zl", "Zp", "Zs"):
            c = " "
        category = unicodedata.category(c)
        if category in DROPPED:
            continue
        marks = marks + 1 if category[0] == "M" else 0
        if marks <= MOST_MARKS:
            out.append(c)
    return "".join(out)


def _cut(value, most):
    return value if len(value) <= most else value[: most - 1].rstrip() + "…"


def line(value, most):
    """One line of at most `most` characters, "" for what is no text."""
    return _cut(" ".join(_clean(value, False).split()), most)


def block(value, most):
    """A few lines of at most `most` characters."""
    lines = [" ".join(part.split()) for part in _clean(value, True).split("\n")]
    return _cut(re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip(), most)


def description(value, most=600):
    """{language: text} of a "description", which is a text or {language: text}."""
    if isinstance(value, str):
        value = {"en": value}
    if not isinstance(value, dict):
        return {}
    out = {}
    for language in list(value)[:12]:
        text = block(value[language], most)
        if text and re.fullmatch(r"[a-z]{2,3}(_[A-Z]{2})?", str(language)):
            out[str(language)] = text
    return out


def tags(*lists, most=MOST_TAGS):
    """Well formed, unique, at most 12, in the order given: what ModTags.clean does."""
    out = []
    for values in lists:
        if not isinstance(values, list):
            continue
        for tag in values:
            if isinstance(tag, str) and TAG.fullmatch(tag) and tag not in out:
                out.append(tag)
    return out[:most]


def version_key(version):
    """Sorts as the client's VersionOrder does: three numbers, then a release before its test builds."""
    main, _, suffix = version.partition("-")
    numbers = []
    for part in main.split("+")[0].split(".")[:3]:
        digits = re.match(r"[0-9]*", part).group()
        numbers.append(int(digits[:12] or 0))
    numbers += [0] * (3 - len(numbers))
    natural = [int(p[:12]) if p.isdigit() else p for p in re.split(r"([0-9]+)", suffix.lower())]
    return (numbers, suffix == "", [(0, p, "") if isinstance(p, int) else (1, 0, p) for p in natural])
