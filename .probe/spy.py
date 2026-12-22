#!/usr/bin/env python3
"""Who gives the app's window its size as it leaves full screen. Usage: spy.py ZIP"""
import re
from kit import *

F = 3
SPY = OUT.parent / "spy.dylib"


def bounds(app):
    found = re.search(r"^0 (\S+) (\S+) (\S+) (\S+)", tool("layers", app.pid), re.M)
    return tuple(float(v) for v in found.groups()) if found else None


def note(file, words):
    with open(file, "a") as notes:
        notes.write(f"\n######## {words}\n")


def round_trip(app, file, name, by_key=True):
    before = bounds(app)
    for way in ("on", "off"):
        note(file, f"{name}: full screen {way}")
        if by_key:
            app.front()
            tool("key", F, "cmd", "ctrl")
        else:
            tool("fullscreen", app.pid, way)
        time.sleep(3)
        if way == "on":
            inside = bounds(app)
    verdict(bounds(app) == before and inside != before, f"{name}: as before after full screen", before, "->", bounds(app), "inside", inside)


def rounds(bundle, place, name, look):
    seed()
    if place:
        (DATA / "windows.json").write_text(json.dumps({"main": place}))
    file = OUT / f"spy-{name.replace(' ', '-')}.txt"
    app = App(bundle, look=look, DYLD_INSERT_LIBRARIES=str(SPY), SPY_OUT=str(file))
    first = bounds(app)
    say(name, "opens at", first)
    round_trip(app, file, f"{name}, untouched")
    if bounds(app) != first:
        tool("place", app.pid, *first)
    frame = bounds(app)
    right, low = min(frame[0] + frame[2], WIDE) - 2, min(frame[1] + frame[3], HIGH) - 2
    note(file, "a hand makes it smaller")
    tool("drag", right, low, right - 220, low - 130)
    time.sleep(1)
    say("made smaller by hand", bounds(app))
    screen(f"hand-{name.replace(' ', '-')}")
    round_trip(app, file, f"{name}, made smaller by hand")
    note(file, "accessibility places it")
    app.place(120, 90, 720, 480)
    round_trip(app, file, f"{name}, placed by accessibility")
    app.place(120, 90, 720, 480)
    round_trip(app, file, f"{name}, placed and full by accessibility", by_key=False)
    say("saved", (DATA / "windows.json").read_text() if (DATA / "windows.json").exists() else "nothing")
    app.stop(f"app-{name.replace(' ', '-')}.txt")


run("clang", "-dynamiclib", "-fobjc-arc", "-Wno-everything", "-arch", "arm64", "-arch", "x86_64", "-framework", "Cocoa", "-o", SPY, HERE / "spy.m", check=True)
run("ditto", "-x", "-k", sys.argv[1], "app", check=True)
bundle = next(Path("app").resolve().glob("*.app"))
# Signed without the hardened runtime, the app loads the library.
for code in [*bundle.glob("Contents/Frameworks/*"), *(bundle / "Contents/MacOS").iterdir(), bundle]:
    run("codesign", "--force", "--sign", "-", code, check=True)
WIDE, HIGH = (int(float(v)) for v in tool("screen").split())
say(run("sw_vers"), "screen", WIDE, HIGH)
look = sys.argv[2]
step(rounds, bundle, None, "first start", look)
step(rounds, bundle, {"width": 800, "height": 560, "position": [80, 80], "maximized": False}, "small start", look)
