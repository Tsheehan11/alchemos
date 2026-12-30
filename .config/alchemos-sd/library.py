"""The photo library on the computer (~/Pictures/Camera), for alchemos-sd: the card's backup, albums, the Favorites
folder, moving with undo, and lossless rotation. The card is only ever read; nothing in the library is deleted or
overwritten.

A photo keeps one id wherever it is: the card key it was backed up from (alchemos-sd key_of), or one made when a file
is first found in the folder. The index (SQLite, next to alchemos-sd's state) says where each id is now, so a photo
that was moved, renamed or rotated isn't backed up a second time. A file moved with another program is found again by
its inode.
"""
import errno
import fcntl
import hashlib
import json
import os
import re
import shutil
import sqlite3
import struct
import time
from contextlib import contextmanager
from pathlib import Path
from urllib.parse import quote

JPG = (".jpg", ".jpeg")
MOV = (".mov", ".mp4", ".m4v")
FAVORITES = "Favorites"
PART = ".sdpart"                 # a copy that isn't finished: .<name>.sdpart
SPARE = 2_000_000_000            # bytes a backup leaves free
CHUNK = 4 << 20
DAY = re.compile(r"\d{4}-\d\d-\d\d$")
CW = {1: 6, 6: 3, 3: 8, 8: 1, 2: 7, 7: 4, 4: 5, 5: 2}       # EXIF orientation after a quarter turn clockwise


class Fail(Exception):
    pass


# ── what a file says about itself ───────────────
def tiff_tags(t, at, order):
    """{tag: (type, count, offset of its value field)} and the next IFD's offset."""
    n = int.from_bytes(t[at:at + 2], order)
    if at + 2 + 12 * n + 4 > len(t):
        return {}, 0
    tags = {}
    for e in range(at + 2, at + 2 + 12 * n, 12):
        tags[int.from_bytes(t[e:e + 2], order)] = (int.from_bytes(t[e + 2:e + 4], order), int.from_bytes(t[e + 4:e + 8], order), e + 8)
    return tags, int.from_bytes(t[at + 2 + 12 * n:at + 6 + 12 * n], order)


def exif(path):
    """A JPG's EXIF, read from its first 68 kB: {turn, turn_at (offset in the file, None without the tag), order, taken,
    thumb (the camera's small JPEG), seg (offset, length of the APP1 segment)}; {} when it isn't a JPG."""
    with open(path, "rb", buffering=0) as f:
        head = f.read(65536 + 4096)
    if head[:2] != b"\xff\xd8":
        return {}
    out = {"turn": 1, "turn_at": None, "order": "big", "taken": "", "thumb": None, "seg": None, "app0_end": 2}
    at = 2
    while head[at:at + 1] == b"\xff" and head[at + 1:at + 2] not in (b"\xda", b""):
        n = int.from_bytes(head[at + 2:at + 4], "big")
        if head[at + 1] == 0xe0 and at == 2:
            out["app0_end"] = at + 2 + n
        if head[at + 1] == 0xe1 and head[at + 4:at + 10] == b"Exif\0\0":
            break
        at += 2 + n
    else:
        return out
    base = at + 10
    t = head[base:at + 2 + n]
    order = "little" if t[:2] == b"II" else "big"
    out.update(order=order, seg=(at, n + 2))

    def num(tag):
        kind, _, v = tag
        return int.from_bytes(t[v:v + (2 if kind == 3 else 4)], order)
    first, following = tiff_tags(t, int.from_bytes(t[4:8], order), order)
    if 0x0112 in first:
        turn = num(first[0x0112])
        out["turn"], out["turn_at"] = turn if turn in CW else 1, base + first[0x0112][2]
    if 0x8769 in first:
        sub, _ = tiff_tags(t, num(first[0x8769]), order)
        for tag in (0x9003, 0x9004):             # DateTimeOriginal, DateTimeDigitized
            if tag in sub and not out["taken"]:
                a = num(sub[tag])
                out["taken"] = clean_date(t[a:a + 19].decode("ascii", "replace"))
    if following:
        small, _ = tiff_tags(t, following, order)
        if 0x0201 in small and 0x0202 in small:
            a, n = num(small[0x0201]), num(small[0x0202])
            data = t[a:a + n]
            if len(data) == n and data[:2] == b"\xff\xd8":
                out["thumb"] = data
    return out


def clean_date(s):
    s = s[:10].replace(":", "-") + " " + s[11:19]
    try:
        t = time.strptime(s, "%Y-%m-%d %H:%M:%S")
        return s if t.tm_year >= 1980 else ""
    except ValueError:
        return ""


def boxes(f, start, end):
    """(type, offset, header length, size) of each MOV / MP4 atom between start and end"""
    while start + 8 <= end:
        f.seek(start)
        h = f.read(16)
        size, head = int.from_bytes(h[:4], "big"), 8
        if size == 1:
            size, head = int.from_bytes(h[8:16], "big"), 16
        elif size == 0:
            size = end - start
        if size < head or start + size > end:
            return
        yield h[4:8], start, head, size
        start += size


def video_info(path):
    """{taken, tracks: [(offset of tkhd's matrix, width, height)]}. Cameras write their own clock as if it were UTC."""
    out = {"taken": "", "tracks": []}
    with open(path, "rb") as f:
        end = os.fstat(f.fileno()).st_size
        for kind, at, head, size in boxes(f, 0, end):
            if kind != b"moov":
                continue
            for k, a, h, n in boxes(f, at + head, at + size):
                if k == b"mvhd":
                    f.seek(a + h)
                    d = f.read(12)
                    secs = int.from_bytes(d[4:12], "big") if d[:1] == b"\1" else int.from_bytes(d[4:8], "big")
                    if secs > 2082844800:                       # 1904 → 1970
                        out["taken"] = clean_date(time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(secs - 2082844800)))
                elif k == b"trak":
                    for k2, a2, h2, n2 in boxes(f, a + h, a + n):
                        if k2 == b"tkhd":
                            f.seek(a2 + h2)
                            d = f.read(n2 - h2)
                            m = 52 if d[:1] == b"\1" else 40
                            w, hh = int.from_bytes(d[m + 36:m + 40], "big") >> 16, int.from_bytes(d[m + 40:m + 44], "big") >> 16
                            if w and hh:
                                out["tracks"].append((a2 + h2 + m, w, hh))
    return out


def taken_of(path, mtime, card=False):
    """'YYYY-MM-DD HH:MM:SS' by the camera's clock. A card's file times are that clock too (read as UTC)."""
    ext = Path(path).suffix.lower()
    try:
        t = exif(path).get("taken") if ext in JPG else video_info(path)["taken"] if ext in MOV else ""
    except (OSError, ValueError, IndexError):
        t = ""
    return t or time.strftime("%Y-%m-%d %H:%M:%S", (time.gmtime if card else time.localtime)(mtime))


# ── turning a picture without touching its pixels ─
def turned_jpg(path, quarter):
    """[(offset, bytes)] to patch and the bytes to insert (offset, removed length, new bytes) for a quarter turns cw."""
    x = exif(path)
    if not x:
        raise Fail("not a JPG inside")
    turn = x["turn"]
    for _ in range(quarter % 4):
        turn = CW[turn]
    if x["turn_at"] is not None:
        return turn, [(x["turn_at"], turn.to_bytes(2, x["order"]))], None
    # no orientation tag: the same EXIF with a new first directory at its end (the old offsets stay true)
    order, e = x["order"], "<" if x["order"] == "little" else ">"
    if x["seg"]:
        at, n = x["seg"]
        with open(path, "rb") as f:
            f.seek(at + 10)
            t = f.read(n - 10)
        old = int.from_bytes(t[4:8], order)
        count = int.from_bytes(t[old:old + 2], order)
        entries = [t[old + 2 + 12 * i:old + 14 + 12 * i] for i in range(count)]
        following = t[old + 2 + 12 * count:old + 6 + 12 * count]
        if any(len(i) != 12 for i in entries) or len(following) != 4:
            raise Fail("its EXIF is damaged")
    else:
        at, n = x["app0_end"], 0
        t, entries, following, e, order = b"MM\0*\0\0\0\0", [], b"\0" * 4, ">", "big"
    entries.append(struct.pack(e + "HHIH", 0x0112, 3, 1, turn) + b"\0\0")
    entries.sort(key=lambda i: int.from_bytes(i[:2], order))
    t += b"\0" * (len(t) % 2)
    t = t[:4] + len(t).to_bytes(4, order) + t[8:] + struct.pack(e + "H", len(entries)) + b"".join(entries) + following
    if len(t) + 8 > 65535:
        raise Fail("its EXIF is full")
    return turn, [], (at, n, b"\xff\xe1" + struct.pack(">H", len(t) + 8) + b"Exif\0\0" + t)


def turned_video(path, quarter):
    v = video_info(path)
    if not v["tracks"]:
        raise Fail("no picture track found")
    one, out = 65536, []
    with open(path, "rb") as f:
        for at, w, h in v["tracks"]:
            f.seek(at)
            a, b, _, c, d = struct.unpack(">5i", f.read(20))
            names = {(one, 0, 0, one): 0, (0, one, -one, 0): 1, (-one, 0, 0, -one): 2, (0, -one, one, 0): 3}
            if (a, b, c, d) not in names:
                raise Fail("it's flipped or scaled")
            q = (names[a, b, c, d] + quarter) % 4
            a, b, c, d = next(k for k, n in names.items() if n == q)
            x, y = [(0, 0), (h, 0), (w, h), (0, w)][q]
            out.append((at, struct.pack(">9i", a, b, 0, c, d, 0, x * one, y * one, 1 << 30)))
    return out


# ── files ───────────────────────────────────────
def reflink(src, dest):
    """dest, a new file sharing src's data on disk (btrfs); False where the disk can't do that. Never replaces."""
    fd = os.open(dest, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o644)
    try:
        with open(src, "rb") as s:
            fcntl.ioctl(fd, 0x40049409, s.fileno())            # FICLONE
        return True
    except OSError as e:
        os.unlink(dest)
        if e.errno in (errno.EOPNOTSUPP, errno.EXDEV, errno.EINVAL, errno.ENOTTY):
            return False
        raise
    finally:
        os.close(fd)


def sha(path, fresh=False):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        if fresh:                                # from the disk, not from what we just wrote in memory
            os.posix_fadvise(f.fileno(), 0, 0, os.POSIX_FADV_DONTNEED)
        while b := f.read(CHUNK):
            h.update(b)
    return h.hexdigest()


def free_name(folder, name):
    p = Path(name)
    for n in range(1, 10000):
        dest = folder / (name if n == 1 else f"{p.stem} ({n}){p.suffix}")
        if not os.path.lexists(dest):
            return dest
    raise Fail(f"too many files called {name} in {folder}")


def place(tmp, folder, name):
    """tmp gets its name in folder: never over another file, also when one turns up meanwhile."""
    while True:
        dest = free_name(folder, name)
        try:
            os.link(tmp, dest)
        except FileExistsError:
            continue
        os.unlink(tmp)
        return dest


def sync_dir(folder):
    fd = os.open(folder, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def tidy(folder, root):
    """an empty folder we emptied goes, never the library itself"""
    if folder != root and folder.is_relative_to(root):
        try:
            folder.rmdir()
        except OSError:
            pass


def trash():
    return Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "Trash"


def to_trash(path):
    """Into the desktop's trash (freedesktop.org Trash spec), so Dolphin lists it and can restore it."""
    path, t = Path(path), trash()
    for d in (t, t / "files", t / "info"):
        d.mkdir(mode=0o700, parents=True, exist_ok=True)
    for n in range(1, 10000):
        name = path.name if n == 1 else f"{path.stem} ({n}){path.suffix}"
        info = t / "info" / f"{name}.trashinfo"
        try:
            with open(info, "x") as f:           # the info file reserves the name
                f.write(f"[Trash Info]\nPath={quote(str(path))}\nDeletionDate={time.strftime('%Y-%m-%dT%H:%M:%S')}\n")
        except FileExistsError:
            continue
        try:
            os.link(path, t / "files" / name)
        except FileExistsError:
            info.unlink()
            continue
        except OSError as e:
            info.unlink()
            raise Fail(f"{path.name}: the trash is on another disk" if e.errno == errno.EXDEV else f"{path.name}: {e.strerror}")
        os.unlink(path)
        return t / "files" / name
    raise Fail(f"too many files called {path.name} in the trash")


class Library:
    def __init__(self, root, db, media):
        """media: suffixes that count as photos or videos"""
        self.root, self.media = Path(root), media
        Path(db).parent.mkdir(parents=True, exist_ok=True)
        self.db = sqlite3.connect(db, timeout=30, isolation_level=None)
        self.db.row_factory = sqlite3.Row
        os.chmod(db, 0o600)
        self.db.executescript("""
            PRAGMA journal_mode = WAL;
            CREATE TABLE IF NOT EXISTS files (id TEXT PRIMARY KEY, path TEXT, ino INT, size INT, mtime INT, taken TEXT, rev INT DEFAULT 0);
            CREATE TABLE IF NOT EXISTS backed (key TEXT PRIMARY KEY, id TEXT, rel TEXT, size INT, sha TEXT);
            CREATE TABLE IF NOT EXISTS favs (id TEXT PRIMARY KEY, ino INT, size INT, mtime INT);
            CREATE TABLE IF NOT EXISTS undo (n INTEGER PRIMARY KEY AUTOINCREMENT, moves TEXT);
            CREATE TABLE IF NOT EXISTS gone (id TEXT PRIMARY KEY, path TEXT);
        """)

    @contextmanager
    def alone(self):
        """A file and its row change together: the HUD's list, a backup and a move can run at the same time."""
        self.db.execute("BEGIN IMMEDIATE")
        try:
            yield
        except BaseException:
            self.db.execute("ROLLBACK")
            raise
        self.db.execute("COMMIT")

    def row(self, i):
        return self.db.execute("SELECT * FROM files WHERE id = ?", (i,)).fetchone()

    def put(self, i, path, taken, rev=0):
        st = os.stat(path)
        self.db.execute("INSERT OR REPLACE INTO files VALUES (?,?,?,?,?,?,?)", (i, str(path), st.st_ino, st.st_size, st.st_mtime_ns, taken, rev))

    # ── the index follows the folder ──
    def walk(self):
        for folder, dirs, names in os.walk(self.root):
            dirs[:] = [d for d in dirs if not d.startswith(".") and not (d == FAVORITES and folder == str(self.root))]
            for n in names:
                p = Path(folder) / n
                if not n.startswith(".") and p.suffix.lower() in self.media and not p.is_symlink():
                    yield p

    def scan(self):
        """[row] of what's in the library now; files other programs added, moved or changed are taken in."""
        with self.alone():
            return self._scan()

    def _scan(self):
        for g in self.db.execute("SELECT gone.id, gone.path, ino, size, mtime FROM gone JOIN files USING (id)").fetchall():
            try:                                 # restored from the trash with another program
                st = os.stat(g["path"])
            except OSError:
                continue
            if (st.st_ino, st.st_size, st.st_mtime_ns) == (g["ino"], g["size"], g["mtime"]):
                self.db.execute("UPDATE files SET path = ? WHERE id = ?", (g["path"], g["id"]))
                self.db.execute("DELETE FROM gone WHERE id = ?", (g["id"],))
        rows = [dict(r) for r in self.db.execute("SELECT * FROM files")]
        by_ino = {(r["ino"], r["size"], r["mtime"]): r for r in rows}
        by_path = {r["path"]: r for r in rows}
        here, new, used = [], [], set()
        disk = []
        for p in self.walk():
            try:
                st = p.stat()
            except FileNotFoundError:
                continue
            r = by_ino.get((st.st_ino, st.st_size, st.st_mtime_ns))
            if r and r["id"] not in used and (r["path"] == str(p) or not os.path.exists(r["path"])):
                used.add(r["id"])
                if r["path"] != str(p):
                    r["path"] = str(p)
                    new.append(r)
                here.append(r)
            else:
                disk.append((p, st))
        for p, st in disk:
            r = by_path.get(str(p))
            if r and r["id"] not in used:        # edited in place by another program: the same photo, another look
                r["rev"] += 1
            else:
                r = {"id": hashlib.sha1(f"{p}|{st.st_ino}|{st.st_size}|{st.st_mtime_ns}".encode()).hexdigest()[:16],
                     "taken": taken_of(p, st.st_mtime), "rev": 0}
            r.update(path=str(p), ino=st.st_ino, size=st.st_size, mtime=st.st_mtime_ns)
            used.add(r["id"])
            here.append(r)
            new.append(r)
        self.db.executemany("INSERT OR REPLACE INTO files VALUES (:id,:path,:ino,:size,:mtime,:taken,:rev)", new)
        self.db.executemany("DELETE FROM gone WHERE id = ?", [(r["id"],) for r in new])
        return here

    def album(self, path):
        """the folder a photo was put in by hand ("" for the date folders)"""
        folder = Path(path).parent
        if not folder.is_relative_to(self.root) or folder == self.root:
            return ""
        rel = str(folder.relative_to(self.root))
        return "" if DAY.match(rel) else rel

    def albums(self):
        out = set()
        for folder, dirs, _ in os.walk(self.root):
            dirs[:] = [d for d in dirs if not d.startswith(".") and not (d == FAVORITES and folder == str(self.root))]
            out |= {a for d in dirs if (a := self.album(Path(folder) / d / "x"))}
        return sorted(out, key=str.lower)

    # ── backup ──
    def where(self, key):
        """the row of the photo a card key was backed up as, if that file is still on the computer"""
        r = self.db.execute("SELECT files.* FROM backed JOIN files ON files.id = backed.id WHERE backed.key = ?", (key,)).fetchone()
        return r if r and os.path.exists(r["path"]) and not self.deleted(r["id"]) else None

    def deleted(self, i):
        """deleted here on purpose: the backup leaves it on the card"""
        return self.db.execute("SELECT 1 FROM gone WHERE id = ?", (i,)).fetchone() is not None

    def deleted_keys(self):
        return {r["key"] for r in self.db.execute("SELECT key FROM backed JOIN gone ON gone.id = backed.id")}

    def backup(self, items, emit=lambda e: None, wait=lambda: None, gone=lambda: False):
        """Copy the card's items (alchemos-sd media()) that aren't on the computer yet into <root>/<date taken>/.
        Each copy is read back from the disk and compared before it gets its name. wait() returns when the battery
        allows more work. Returns {new, already, failed, bytes, free}."""
        self.root.mkdir(parents=True, exist_ok=True)
        for folder, _, names in os.walk(self.root):             # copies a stopped backup left (we hold the lock)
            for n in names:
                if n.startswith(".") and n.endswith(PART):
                    os.unlink(os.path.join(folder, n))
        self.scan()
        todo, deleted = [], self.deleted_keys()
        for m in items:
            if m["key"] in deleted or self.where(m["key"]):
                continue
            # the same file under another key: a card's file times can shift with the time zone
            for r in self.db.execute("SELECT * FROM backed WHERE rel = ? AND size = ?", (m["rel"], m["size"])).fetchall():
                if (r["key"] in deleted or self.where(r["key"])) and sha(m["path"]) == r["sha"]:
                    self.db.execute("INSERT OR REPLACE INTO backed VALUES (?,?,?,?,?)", (m["key"], r["id"], m["rel"], m["size"], r["sha"]))
                    break
            else:
                todo.append(m)
        total, free = sum(m["size"] for m in todo), self.free()
        if todo and total + SPARE > free:
            raise Fail(f"not enough room for the backup: {total / 1e9:.1f} GB to copy, {free / 1e9:.1f} GB free "
                       f"({SPARE / 1e9:.0f} GB stays spare). Nothing was copied")
        done, count, new, failed = 0, 0, 0, []
        emit({"state": "backup", "done": 0, "count": len(todo), "bytes": 0, "total": total})
        last = [0.0]

        def step(n):
            if time.monotonic() - last[0] > 0.25:
                last[0] = time.monotonic()
                emit({"state": "backup", "done": count, "count": len(todo), "bytes": done + n, "total": total})
        for m in todo:
            wait()
            try:
                new += self.copy_in(m, step, wait)
            except OSError as e:
                if gone():
                    raise Fail(f"the card was taken out: {count} of {len(todo)} copied. The rest follows when it's back")
                if e.errno in (errno.ENOSPC, errno.EDQUOT):
                    raise Fail(f"the disk is full: {count} of {len(todo)} copied")
                failed.append(f"{m['name']}: {e.strerror or e}")
            except Fail as e:
                failed.append(f"{m['name']}: {e}")
            count += 1
            done += m["size"]
            step(0)
        emit({"state": "backup", "done": count, "count": len(todo), "bytes": done, "total": total})
        return {"state": "backedup", "new": new, "already": len(items) - len(todo), "adopted": len(todo) - new - len(failed),
                "failed": failed, "bytes": total, "free": self.free()}

    def free(self):
        s = os.statvfs(self.root)
        return s.f_bavail * s.f_frsize

    def copy_in(self, m, step=lambda n: None, wait=lambda: None):
        """One file from the card. True: copied; False: the same file was in its folder already."""
        src = m["path"]
        taken = taken_of(src, m["mtime"], card=True)
        folder = self.root / taken[:10]
        folder.mkdir(exist_ok=True)
        tmp = folder / f".{m['name']}{PART}"
        try:
            st = os.stat(src)
            with open(src, "rb") as a, open(tmp, "xb") as b:
                h, n = hashlib.sha256(), 0
                while buf := a.read(CHUNK):
                    wait()
                    h.update(buf)
                    b.write(buf)
                    n += len(buf)
                    step(n)
                b.flush()
                os.fsync(b.fileno())
            digest = h.hexdigest()
            if n != m["size"] or sha(tmp, fresh=True) != digest:
                raise Fail("the copy doesn't match the card")
            os.utime(tmp, ns=(st.st_mtime_ns, st.st_mtime_ns))
            stem, ext = Path(m["name"]).stem, Path(m["name"]).suffix
            for p in folder.iterdir():           # the same picture under this name already?
                if p.suffix == ext and re.fullmatch(re.escape(stem) + r"( \(\d+\))?", p.stem) and p.is_file() \
                        and p.stat().st_size == n and sha(p) == digest:
                    r = self.db.execute("SELECT id FROM files WHERE path = ?", (str(p),)).fetchone()
                    i = r["id"] if r else m["key"]
                    if not self.db.execute("SELECT 1 FROM backed WHERE id = ? AND key != ?", (i, m["key"])).fetchone():
                        with self.alone():
                            self.done(m, p, taken, digest)
                        return False
            with self.alone():
                self.done(m, place(tmp, folder, m["name"]), taken, digest)
            sync_dir(folder)
            return True
        finally:
            tmp.unlink(missing_ok=True)

    def done(self, m, path, taken, digest):
        # found in the folder before under an id of its own: from now on it's the card's
        self.db.execute("DELETE FROM files WHERE path = ?", (str(path),))
        self.put(m["key"], path, taken)
        self.db.execute("INSERT OR REPLACE INTO backed VALUES (?,?,?,?,?)", (m["key"], m["key"], m["rel"], m["size"], digest))

    # ── favourites: ~/Pictures/Camera/Favorites ──
    def entry(self, i):
        """our file in Favorites for this photo (also when it was renamed there), unless someone changed it"""
        f = self.db.execute("SELECT * FROM favs WHERE id = ?", (i,)).fetchone()
        if f and (self.root / FAVORITES).is_dir():
            for e in os.scandir(self.root / FAVORITES):
                st = e.stat(follow_symlinks=False)
                if (st.st_ino, st.st_size, st.st_mtime_ns) == (f["ino"], f["size"], f["mtime"]):
                    return Path(e.path)
        return None

    def favourite(self, i, on, renew=False):
        """Put a photo in Favorites or take it out again; the original isn't touched. renew: it was rotated."""
        r, old = self.row(i), self.entry(i)
        if on and old and not renew:
            return
        name = old.name if old else None
        if old:
            old.unlink()
        self.db.execute("DELETE FROM favs WHERE id = ?", (i,))
        if on and r and os.path.exists(r["path"]) and not self.deleted(i):
            folder = self.root / FAVORITES
            folder.mkdir(parents=True, exist_ok=True)
            dest = free_name(folder, name or Path(r["path"]).name)
            if reflink(r["path"], dest):
                shutil.copystat(r["path"], dest)
            else:
                try:
                    os.link(r["path"], dest)     # no reflinks here: a second name for the same file
                except OSError as e:
                    raise Fail(f"can't add to {FAVORITES}: {e.strerror}")
            st = dest.stat()
            self.db.execute("INSERT OR REPLACE INTO favs VALUES (?,?,?,?)", (i, st.st_ino, st.st_size, st.st_mtime_ns))

    def sync_favourites(self, stars):
        """after a backup: starred photos that have just arrived on the computer"""
        have = {r["id"] for r in self.db.execute("SELECT id FROM favs")}
        for i in stars:
            if i not in have:
                self.favourite(i, True)

    # ── albums ──
    def folder(self, name):
        name = name.strip()
        if not name:
            raise Fail("give the folder a name")
        p = Path(name).expanduser()
        base = self.root if not p.is_absolute() or p.is_relative_to(self.root) else Path.home()
        p = self.root / p                        # (an absolute path stays what it is)
        if ".." in p.parts or (p.is_relative_to(base) and any(x.startswith(".") for x in p.relative_to(base).parts)):
            raise Fail("that folder name won't work")
        p = p.resolve()
        if not p.is_relative_to(Path.home().resolve()) and not p.is_relative_to(self.root.resolve()):
            raise Fail("only folders in your home folder")
        if p.is_relative_to(self.root.resolve() / FAVORITES):
            raise Fail(f"{FAVORITES} fills itself: use the star")
        if p.exists() and not p.is_dir():
            raise Fail(f"{p.name} is a file")
        return p

    def mine(self, ids):
        """[(id, row)] of those on the computer, and how many aren't"""
        out = [(i, r) for i in ids if (r := self.row(i)) and os.path.exists(r["path"]) and not self.deleted(i)]
        return out, len(ids) - len(out)

    def shift(self, i, r, folder, name):
        """rename without ever replacing a file"""
        src = Path(r["path"])
        while True:
            dest = free_name(folder, name)
            try:
                os.link(src, dest)
                break
            except FileExistsError:
                continue
            except OSError as e:
                raise Fail(f"can't move to another disk: {folder}" if e.errno == errno.EXDEV else f"{src.name}: {e.strerror}")
        self.db.execute("UPDATE files SET path = ? WHERE id = ?", (str(dest), i))
        os.unlink(src)
        return dest

    def move(self, ids, name):
        rows, missing = self.mine(ids)
        folder = self.folder(name)
        if rows:
            folder.mkdir(parents=True, exist_ok=True)
        log = []
        try:
            for i, r in rows:
                src = Path(r["path"])
                if src.parent.resolve() != folder:
                    with self.alone():
                        dest = self.shift(i, r, folder, src.name)
                    log.append([i, str(src), str(dest)])
                    tidy(src.parent, self.root)
        finally:                                 # what did move can be undone, also when one failed
            if log:
                self.db.execute("INSERT INTO undo (moves) VALUES (?)", (json.dumps(log),))
        return {"count": len(log), "missing": missing, "folder": str(folder)}

    def copy(self, ids, name):
        rows, missing = self.mine(ids)
        folder = self.folder(name)
        if rows:
            folder.mkdir(parents=True, exist_ok=True)
        for _, r in rows:
            src = Path(r["path"])
            tmp = folder / f".{src.name}{PART}"
            tmp.unlink(missing_ok=True)
            try:
                if not reflink(src, tmp):
                    if r["size"] + SPARE > shutil.disk_usage(folder).free:
                        raise Fail("not enough room")
                    shutil.copyfile(src, tmp)
                    if sha(tmp) != sha(src):
                        raise Fail(f"the copy of {src.name} doesn't match")
                shutil.copystat(src, tmp)
                place(tmp, folder, src.name)
            finally:
                tmp.unlink(missing_ok=True)
        return {"count": len(rows), "missing": missing, "folder": str(folder)}

    # ── delete ──
    def delete(self, ids, stars=()):
        """To the desktop's trash, out of Favorites too. Remembered, so the backup doesn't copy them again while they're
        still on the card. Their (then empty) folder stays: a trash can only restore to a folder that exists."""
        rows, missing = self.mine(ids)
        log, failed = [], []
        try:
            for i, r in rows:
                try:
                    with self.alone():
                        self.db.execute("INSERT OR REPLACE INTO gone VALUES (?,?)", (i, r["path"]))
                        now = to_trash(r["path"])
                        self.db.execute("UPDATE files SET path = ? WHERE id = ?", (str(now), i))
                except (Fail, OSError) as e:
                    failed.append(str(e))
                    continue
                log.append([i, r["path"], str(now), i in stars])
                self.favourite(i, False)
        finally:
            if log:
                self.db.execute("INSERT INTO undo (moves) VALUES (?)", (json.dumps(log),))
        return {"count": len(log), "missing": missing, "failed": failed, "keys": [x[0] for x in log]}

    def forget(self, keys):
        """card keys deleted here before: the next backup copies them again. What's in the trash stays there."""
        with self.alone():
            for k in self.deleted_keys() & set(keys):
                i = self.db.execute("SELECT id FROM backed WHERE key = ?", (k,)).fetchone()["id"]
                self.db.execute("DELETE FROM gone WHERE id = ?", (i,))
                self.db.execute("DELETE FROM files WHERE id = ?", (i,))

    def undo(self):
        """Put the last move or delete back."""
        u = self.db.execute("SELECT * FROM undo ORDER BY n DESC LIMIT 1").fetchone()
        if not u:
            raise Fail("nothing to undo")
        back, lost, stars = 0, 0, []
        for i, old, now, *star in reversed(json.loads(u["moves"])):
            r, old = self.row(i), Path(old)
            if not r or r["path"] != now or not os.path.exists(now):
                lost += 1                        # moved again or gone since
                continue
            old.parent.mkdir(parents=True, exist_ok=True)
            with self.alone():
                self.shift(i, r, old.parent, old.name)
                self.db.execute("DELETE FROM gone WHERE id = ?", (i,))
            if star:                             # it was deleted, [True] with its star
                (trash() / "info" / f"{Path(now).name}.trashinfo").unlink(missing_ok=True)
                stars += [i] if star[0] else []
            tidy(Path(now).parent, self.root)
            back += 1
        self.db.execute("DELETE FROM undo WHERE n = ?", (u["n"],))
        return {"count": back, "missing": lost, **({"stars": stars} if stars else {})}

    def can_undo(self):
        u = self.db.execute("SELECT moves FROM undo ORDER BY n DESC LIMIT 1").fetchone()
        return len(json.loads(u["moves"])) if u else 0

    # ── rotation ──
    def rotate(self, ids, quarter):
        """Quarter turns clockwise, by what the file says about its orientation; the picture data stays as it is."""
        rows, missing = self.mine(ids)
        count, failed = 0, []
        for i, r in rows:
            try:
                self.turn(i, r, quarter)
                count += 1
            except (Fail, OSError) as e:
                failed.append(f"{Path(r['path']).name}: {e}")
        return {"count": count, "missing": missing, "failed": failed}

    def turn(self, i, r, quarter):
        path = Path(r["path"])
        ext = path.suffix.lower()
        insert = None
        if ext in JPG:
            turn, patch, insert = turned_jpg(path, quarter)
        elif ext in MOV:
            patch = turned_video(path, quarter)
        else:
            raise Fail(f"{ext[1:].upper()} files can't be turned without loss")
        fav = self.entry(i)
        st = path.stat()
        tmp = path.with_name(f".{path.name}{PART}")
        tmp.unlink(missing_ok=True)
        try:
            if insert:
                at, n, new = insert
                with open(path, "rb") as a, open(tmp, "xb") as b:
                    b.write(a.read(at) + new)
                    a.seek(at + n)
                    shutil.copyfileobj(a, b, CHUNK)
            elif not reflink(path, tmp):
                shutil.copyfile(path, tmp)
            with open(tmp, "r+b") as f:
                for at, b in patch:
                    f.seek(at)
                    f.write(b)
                f.flush()
                os.fsync(f.fileno())
            size = st.st_size + (len(insert[2]) - insert[1] if insert else 0)
            if tmp.stat().st_size != size or (ext in JPG and exif(tmp)["turn"] != turn):
                raise Fail("turning it didn't work; it's unchanged")
            shutil.copystat(path, tmp)
            with self.alone():
                os.replace(tmp, path)            # the same picture with another orientation
                self.put(i, path, r["taken"], r["rev"] + 1)
        finally:
            tmp.unlink(missing_ok=True)
        if fav:
            self.favourite(i, True, renew=True)
