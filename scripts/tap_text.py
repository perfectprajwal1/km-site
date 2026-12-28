#!/usr/bin/env python3
"""Tap on-screen elements by their label, using one uiautomator dump.

Usage:
  tap_text.py <label> [<label> ...] [--gap 1.4]   tap each label in order
  tap_text.py --check-menu                        report a long-press menu

A tap is sent as `input swipe x y x y 80`: a press held for exactly 80 ms.
Plain `input tap` on a slow emulator can leave a long gap between the down and
the up, which the system reads as a long press and answers with a context menu.
Nothing here can press a control that is not on screen.
"""
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

BOUNDS = re.compile(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]")
MENU_WORDS = ("Home settings", "Widgets", "Wallpapers", "Create new contact",
              "Add to a contact", "Send SMS", "Add to Home screen")


class Result:
    returncode = 1
    stdout = ""
    stderr = "adb unavailable"


def adb(*args):
    try:
        return subprocess.run(["adb", *args], capture_output=True, text=True)
    except OSError as exc:  # adb missing or not executable: keep going
        print(f"adb call failed: {exc}")
        return Result()


def dump():
    for _ in range(6):
        adb("shell", "uiautomator", "dump", "/sdcard/ui.xml")
        if adb("pull", "/sdcard/ui.xml", "/tmp/ui.xml").returncode == 0:
            try:
                return ET.parse("/tmp/ui.xml").getroot()
            except ET.ParseError:
                pass
        time.sleep(1)
    return None


def nodes(root):
    for n in root.iter("node"):
        m = BOUNDS.match(n.get("bounds", ""))
        if not m:
            continue
        yield n, tuple(map(int, m.groups()))


def find(root, want):
    """First non-text-field node whose text or content-desc equals want."""
    for n, b in nodes(root):
        if "EditText" in (n.get("class") or ""):
            continue
        if want in ((n.get("text") or ""), (n.get("content-desc") or "")):
            return b
    return None


def tap(b):
    x, y = (b[0] + b[2]) // 2, (b[1] + b[3]) // 2
    adb("shell", "input", "swipe", str(x), str(y), str(x), str(y), "80")
    return x, y


def main():
    argv = sys.argv[1:]
    gap = 1.4
    if "--gap" in argv:
        i = argv.index("--gap")
        gap = float(argv[i + 1])
        del argv[i:i + 2]

    if argv and argv[0] == "--check-menu":
        root = dump()
        if root is None:
            print("could not read the UI tree")
            return 2
        found = sorted({w for n, _ in nodes(root)
                        for w in MENU_WORDS
                        if w in (n.get("text") or "") or w in (n.get("content-desc") or "")})
        if found:
            print("long-press menu on screen: " + ", ".join(found))
            return 1
        print("no long-press menu on screen")
        return 0

    if not argv:
        print("nothing to tap")
        return 2

    root = dump()
    if root is None:
        print("could not read the UI tree")
        return 2

    ok = True
    for want in argv:
        b = find(root, want)
        if b is None:
            print(f"not on screen: {want!r}")
            ok = False
            continue
        x, y = tap(b)
        print(f"tapped {want!r} at {x},{y}")
        time.sleep(gap)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
