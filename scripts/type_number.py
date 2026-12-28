#!/usr/bin/env python3
"""Open the dialer keypad, type a number, and prove what landed.

Written for take 3 of the emulator proof. It does not depend on the keypad
labels existing up front: it opens the keypad, prints the live UI tree so the
labels are visible in the job log, taps the digits it can find, and falls back
to `input text` when a label is missing. Either way it finishes by reading the
number field back and printing it, so the log states what the field contains.

A tap is `input swipe x y x y 80`, a press held for exactly 80 ms.
"""
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

BOUNDS = re.compile(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]")
KEYPAD_HINTS = ("dial pad", "dialpad", "keypad", "show dialpad", "Dial pad")
NUMBER = sys.argv[1] if len(sys.argv) > 1 else "987654"


class Result:
    returncode = 1
    stdout = ""
    stderr = "adb unavailable"


def adb(*args):
    try:
        return subprocess.run(["adb", *args], capture_output=True, text=True)
    except OSError as exc:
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
        if m:
            yield n, tuple(map(int, m.groups()))


def labels(root):
    """text/content-desc -> bounds, ignoring text fields."""
    out = {}
    for n, b in nodes(root):
        if "EditText" in (n.get("class") or ""):
            continue
        for key in (n.get("text") or "", n.get("content-desc") or ""):
            if key and key not in out:
                out[key] = b
    return out


def tap(b):
    x, y = (b[0] + b[2]) // 2, (b[1] + b[3]) // 2
    adb("shell", "input", "swipe", str(x), str(y), str(x), str(y), "80")
    print(f"tapped at {x},{y}")
    return x, y


def field_text(root):
    vals = [n.get("text") or "" for n, _ in nodes(root)
            if "EditText" in (n.get("class") or "")]
    return " | ".join(v for v in vals if v)


def print_tree(root, limit=40):
    raw = open("/tmp/ui.xml", encoding="utf-8", errors="replace").read().splitlines()
    print("== UI DUMP, first %d lines" % limit)
    for line in raw[:limit]:
        print(line)
    print("== nodes with a label (text | class | bounds)")
    shown = 0
    for n, b in nodes(root):
        lab = (n.get("text") or "") or (n.get("content-desc") or "")
        if not lab:
            continue
        print(f"  {lab!r} | {n.get('class')} | {b}")
        shown += 1
        if shown >= 45:
            print("  ... more nodes omitted")
            break


def open_keypad():
    adb("shell", "am", "start", "-a", "android.intent.action.DIAL")
    time.sleep(3)
    root = dump()
    if root is None:
        return None
    have = labels(root)
    if any(k in have for k in NUMBER):
        print("keypad already showing")
        return root
    for hint in KEYPAD_HINTS:
        if hint in have:
            print(f"opening keypad with {hint!r}")
            tap(have[hint])
            time.sleep(2)
            return dump()
    print("no keypad label found, tapping the floating dial-pad button by position")
    tap((472, 807, 472, 807))
    time.sleep(2)
    return dump()


def main():
    root = open_keypad()
    if root is None:
        print("could not read the UI tree")
        return 2

    print_tree(root)

    have = labels(root)
    typed = 0
    for digit in NUMBER:
        if digit in have:
            tap(have[digit])
            typed += 1
            time.sleep(1.4)
        else:
            print(f"no label for {digit!r}")
    print(f"tapped {typed} of {len(NUMBER)} digits")

    root = dump()
    current = field_text(root) if root is not None else ""
    print(f"NUMBER_FIELD={current!r}")

    if typed < len(NUMBER) or NUMBER not in current.replace(" ", "").replace("-", ""):
        print("falling back to input text")
        adb("shell", "input", "text", NUMBER)
        time.sleep(2)
        root = dump()
        current = field_text(root) if root is not None else ""
        print(f"NUMBER_FIELD_AFTER_TEXT={current!r}")

    flat = current.replace(" ", "").replace("-", "")
    if NUMBER in flat:
        print(f"TYPING_OK={NUMBER}")
        return 0
    print(f"TYPING_FAILED expected {NUMBER} got {current!r}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
