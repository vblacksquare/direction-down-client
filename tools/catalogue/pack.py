"""Reads a mod's .pck as bytes: its file table and a few of its files. Nothing of it is ever mounted or run.

A pack is a stranger's file: every number in it is checked against the file's size and against a limit before it is
used. The layout is the one shared/pck_reader.gd reads.
"""

import struct

MAGIC = 0x43504447  # "GDPC"
DIR_ENCRYPTED = 1
FILE_ENCRYPTED = 1
FILE_REMOVAL = 2

MOST_FILES = 20000
MOST_NAME = 4096


class BadPack(Exception):
    pass


class Pack:
    """`files`: "res://..." -> (offset, size). `f` stays open for read()."""

    def __init__(self, f):
        self.f = f
        f.seek(0, 2)
        self.size = f.tell()
        f.seek(0)
        self.files = {}
        self._read_table()

    def _take(self, count):
        data = self.f.read(count)
        if len(data) != count:
            raise BadPack("the file table is cut off")
        return data

    def _u32(self):
        return struct.unpack("<I", self._take(4))[0]

    def _u64(self):
        return struct.unpack("<Q", self._take(8))[0]

    def _seek(self, offset):
        if offset > self.size:
            raise BadPack("an offset is beyond the end of the file")
        self.f.seek(offset)

    def _read_table(self):
        if self._u32() != MAGIC:
            raise BadPack("not a pack")
        layout = self._u32()
        if layout < 2 or layout > 4:
            raise BadPack("a pack of an unknown format")
        self._take(12)  # engine version
        if self._u32() & DIR_ENCRYPTED:
            raise BadPack("the pack is encrypted")
        base = self._u64()
        if layout >= 3:
            self._seek(self._u64())
        else:
            self._take(64)
        count = self._u32()
        if count > MOST_FILES:
            raise BadPack("the pack names %d files" % count)
        for _ in range(count):
            name_size = self._u32()
            if name_size > MOST_NAME:
                raise BadPack("a file name of %d bytes" % name_size)
            try:
                name = self._take(name_size).rstrip(b"\0").decode("utf-8")
            except UnicodeDecodeError:
                raise BadPack("a file name is not UTF-8")
            offset = self._u64()
            size = self._u64()
            self._take(16)  # md5
            flags = self._u32()
            if flags & FILE_REMOVAL:
                continue
            path = name if name.startswith("res://") else "res://" + name
            if not _plain_path(path[6:]):
                raise BadPack("a file name that leads elsewhere")
            if base + offset + size > self.size:
                raise BadPack("a file is beyond the end of the pack")
            if flags & FILE_ENCRYPTED:
                raise BadPack("a file in the pack is encrypted")
            self.files[path] = (base + offset, size)

    def read(self, path, most):
        """The bytes of a file of the pack, None if it is not there or larger than `most`."""
        entry = self.files.get(path)
        if entry is None or entry[1] > most:
            return None
        self.f.seek(entry[0])
        return self.f.read(entry[1])


def _plain_path(path):
    if not path or "\\" in path or any(ord(c) < 32 for c in path):
        return False
    return all(part not in ("", ".", "..") for part in path.split("/"))
