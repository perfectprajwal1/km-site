#!/usr/bin/env python3
"""Tap the on-screen element whose text or content-desc equals argv[1].

Uses `uiautomator dump` for the element tree, so it does not depend on
hard-coded coordinates or on any AI model. Harmless by construction: it can
only press a control that is already on screen.
"""
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

WANT = sys.argv[1] if len(sys.argv) > 1 else ""
BOUNDS = re.compile(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]")


def adb(*args, **kw):
    return subprocess.run(["adb", *args], capture_output=True, text=True, **kw)


def dump():
    for _ in range(6):
        adb("shell", "uiautomator", "dump", "/sdcard/ui.xml")
        pulled = adb("pull", "/sdcard/ui.xml", "/tmp/ui.xml")
        if pulled.returncode == 0:
            try:
                return ET.parse("/tmp/ui.xml").getroot()
            except ET.ParseError:
                pass
        time.sleep(1)
    return None


def main():
    root = dump()
    if root is None:
        print("could not read the UI tree")
        return 1
    for node in root.iter("node"):
        label = node.get("text") or ""
        desc = node.get("content-desc") or ""
        if WANT and WANT not in (label, desc):
            continue
        m = BOUNDS.match(node.get("bounds", ""))
        if not m:
            continue
        x1, y1, x2, y2 = map(int, m.groups())
        x, y = (x1 + x2) // 2, (y1 + y2) // 2
        adb("shell", "input", "tap", str(x), str(y))
        print(f"tapped {WANT!r} at {x},{y}")
        return 0
    print(f"no element labelled {WANT!r} on screen")
    return 2


if __name__ == "__main__":
    sys.exit(main())
