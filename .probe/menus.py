#!/usr/bin/env python3
"""Uses the built app's menus and keys as people do. Usage: menus.py NEW_ZIP [OLD_ZIP] [PART...]"""
import re
from kit import *

A, C, V, X_, Z, B, Q, N, W_, COMMA, ESC, TAB, G = 0, 8, 9, 7, 6, 11, 12, 45, 13, 43, 53, 48, 5
ORDER = ["Apple", "Flectar Mail", "File", "Edit", "Format", "View", "Mailbox", "Message", "Window", "Help"]


def key(code, *held, wait=0.6):
    tool("key", code, *held)
    time.sleep(wait)


def words(text, wait=0.6):
    tool("type", text)
    time.sleep(wait)


def bar(app, *path):
    text = tool("menu", app.pid, *path, check=False)
    try:
        return json.loads(text)
    except ValueError:
        say("no menu:", text[:300])
        return []


def item(app, menu, title):
    return next((i for i in bar(app, menu) if i["title"] == title), None)


def inbox():
    """How many conversations the inbox has, and what still has to reach the server."""
    moved = ask("select count(*) from pending_actions")[0][0]
    left = ask("select count(*) from message_folders m join folders f on f.id = m.folder_id where f.role = 'inbox'")[0][0]
    return left, moved


def drafts():
    return [row[0] for row in ask("select subject from messages where is_draft = 1")]


def pasted():
    return run("pbpaste")


def write(app, text):
    """Open the composer, make `text` its subject and go on to the message."""
    key(N, "cmd", wait=1.6)
    if not press_after(app, "Subject"):
        return False
    words(text)
    key(TAB)
    return True


def tree(app, name, depth=30):
    text = tool("tree", app.pid, depth)
    (OUT / f"tree-{name}.txt").write_text(text)
    return text


def titles(app):
    dump = bar(app)
    (OUT / "menus-nothing.json").write_text(json.dumps(dump, indent=1, ensure_ascii=False))
    names = [menu["title"] for menu in dump]
    verdict(names == ORDER, "the menus and their order", names)
    for menu in dump[1:]:
        entries = [i["title"] for i in menu.get("items", []) if i["title"]]
        twice = {t for t in entries if entries.count(t) > 1}
        verdict(not twice, f"nothing twice in {menu['title']}", sorted(twice))
    edit = [i["title"] for i in dump[3].get("items", [])]
    verdict(any("Dictation" in t for t in edit) and any("Emoji" in t for t in edit), "AppKit's own items in Edit", edit)
    view = [i["title"] for i in dump[5].get("items", [])]
    verdict(sum("Full Screen" in t for t in view) == 1, "one item for full screen", view)
    window = [i["title"] for i in dump[8].get("items", [])]
    say("Window has", window)
    message = {i["title"]: i["on"] for i in dump[7].get("items", []) if i["title"]}
    verdict(not any(message.values()), "Message is gray with no message open", message)
    for name in ORDER[1:]:
        opening = subprocess.Popen([str(HELP), "open", str(app.pid), name], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(1.0)
        screen(f"menu-{name.replace(' ', '-')}", 620)
        tool("key", ESC)
        opening.wait(timeout=15)
        time.sleep(0.3)


def selected(app):
    click(480, 200, 1.6)
    dump = bar(app)
    (OUT / "menus-message.json").write_text(json.dumps(dump, indent=1, ensure_ascii=False))
    message = {i["title"]: i["on"] for i in dump[7].get("items", []) if i["title"]}
    verdict(message.get("Reply") and message.get("Archive"), "Message works with a message open", message)
    file = {i["title"]: i["on"] for i in dump[2].get("items", []) if i["title"]}
    say("File with a message open", file)
    before = inbox()
    say(tool("choose", app.pid, "Message", "Archive"))
    time.sleep(1.5)
    after = inbox()
    verdict(after != before, "Message > Archive archives", before, after)
    shot("menu-archived")
    key(Z, "cmd", wait=1.5)
    verdict(inbox()[0] == before[0], "Command-Z takes it back", inbox())


def places(app):
    for name in ("Calendar", "Files", "Contacts", "Mail"):
        say(tool("choose", app.pid, "View", name))
        time.sleep(1.2)
        shot(f"menu-view-{name}")
        marks = [i["title"] for i in bar(app, "View") if i.get("mark")]
        verdict(name in marks, f"View has a check mark at {name}", marks)
    key(COMMA, "cmd", wait=1.5)
    shot("menu-settings")
    tree(app, "settings")
    key(ESC)


def text(app):
    """The keys of Edit and Format on text, which the window has through the input method."""
    if not verdict(write(app, "Keys"), "Command-N opens a message"):
        shot("composer-missing")
        tree(app, "composer-missing")
        return
    tree(app, "composer")
    words("hello world")
    shot("composer-text")
    key(A, "cmd")
    key(C, "cmd")
    verdict(pasted() == "hello world", "Command-A and Command-C", repr(pasted()))
    key(B, "cmd")
    shot("composer-bold")
    bold = item(app, "Format", "Bold")
    verdict(bool(bold and bold.get("mark")), "Command-B, and its check mark in Format", bold)
    key(X_, "cmd")
    key(A, "cmd")
    run("pbcopy", input="")
    key(C, "cmd")
    verdict(pasted() == "", "Command-X empties it", repr(pasted()))
    key(Z, "cmd")
    key(A, "cmd")
    key(C, "cmd")
    verdict(pasted() == "hello world", "Command-Z", repr(pasted()))
    run("pbcopy", input="and more")
    key(V, "cmd")
    key(A, "cmd")
    key(C, "cmd")
    verdict(pasted() == "and more", "Command-V over the selection", repr(pasted()))
    for name in ("Undo", "Copy", "Paste", "Select All"):
        entry = item(app, "Edit", name)
        verdict(bool(entry and entry["on"]), f"Edit > {name} works while writing", entry)

    def cpu():
        spent = run("ps", "-o", "time=", "-p", app.pid)
        minutes, seconds = spent.strip().rsplit(":", 1)
        return int(minutes.split(":")[-1]) * 60 + float(seconds)
    for name, code, held in (("an arrow key", 124, []), ("Command-A", A, ["cmd"]), ("Command-B", B, ["cmd"])):
        start = cpu()
        for _ in range(60):
            tool("key", code, *held)
        time.sleep(0.5)
        say(f"60 times {name}: {1000 * (cpu() - start) / 60:.1f} ms of the processor each")


def panel(app):
    """A file dialog has the keys and Edit's commands for itself."""
    say(tool("choose", app.pid, "File", "Attach Files…"))
    time.sleep(2.5)
    screen("panel")
    say("windows", tool("windows", app.pid))
    dump = {menu["title"]: {i["title"]: i["on"] for i in menu.get("items", []) if i["title"]} for menu in bar(app)}
    verdict(not any(on for name, on in dump.get("Message", {}).items()), "Message is gray behind a file dialog", dump.get("Message"))
    key(G, "cmd", "shift", wait=1.2)
    run("pbcopy", input="/etc/hosts")
    key(V, "cmd", wait=1.0)
    screen("panel-path")
    key(A, "cmd")
    run("pbcopy", input="")
    key(C, "cmd")
    verdict(pasted().startswith("/etc/hosts"), "Command-V, Command-A and Command-C in a file dialog", repr(pasted()))
    key(ESC, wait=1.0)
    key(ESC, wait=1.0)
    say("windows", tool("windows", app.pid))


def cyrillic(app):
    """Keys on a layout without Latin letters."""
    say(tool("layout", "com.apple.keylayout.Russian"))
    try:
        app.front()
        verdict(write(app, "x"), "Command-N on the Russian layout")
        words("привет")
        key(A, "cmd")
        run("pbcopy", input="")
        key(C, "cmd")
        verdict(pasted() == "привет", "Command-A and Command-C on the Russian layout", repr(pasted()))
        shot("cyrillic")
    finally:
        say(tool("layout", "com.apple.keylayout.US"))


def dock(app):
    back()
    text = tool("dock", "Flectar Mail", check=False)
    say("the Dock's menu", text.replace("\n", " ")[:1500])
    screen("dock")
    names = re.findall(r'"title" : "([^"]*)"', text)
    verdict("New Message" in names and "Check for New Mail" in names, "both items in the Dock's menu", names)
    say(tool("dockchoose", "Flectar Mail", "Check for New Mail", check=False))
    time.sleep(1.5)
    verdict(tool("frontmost") == "Finder", "checking mail leaves the other app in front", tool("frontmost"))
    tool("dock", "Flectar Mail", check=False)
    say(tool("dockchoose", "Flectar Mail", "New Message", check=False))
    time.sleep(2)
    verdict(tool("frontmost") == "Flectar Mail", "a new message brings the app to the front", tool("frontmost"))
    screen("dock-new-message")


def full(app):
    say(tool("choose", app.pid, "View", "Enter Full Screen"))
    time.sleep(2.5)
    names = [i["title"] for i in bar(app, "View")]
    verdict(any("Exit Full Screen" in n for n in names), "View says Exit Full Screen", names)
    screen("menu-full-screen")
    tool("key", 3, "cmd", "ctrl")
    time.sleep(2.5)
    names = [i["title"] for i in bar(app, "View")]
    verdict(any("Enter Full Screen" in n for n in names), "Control-Command-F leaves it", names)


def modifiers(bundle, tag, good):
    """Command that the app never saw go down. `good`: whether this build should have it right."""
    def fresh():
        seed()
        app = App(bundle)
        app.place()
        click(480, 200, 1.6)
        return app, inbox()

    def tell(name, before, archived):
        after = inbox()
        happened = after != before
        verdict(happened == archived, f"{tag}: {name}", "archived" if happened else "not archived", before, after)
    app, before = fresh()
    tool("flagkey", A, "cmd")
    time.sleep(1.6)
    tell("Command-A whose Command only the event tells", before, not good)
    shot(f"modifiers-{tag}-flag")
    app, before = fresh()
    back()
    tool("held", "cmd", "on")
    app.front()
    tool("keydown", A, "cmd")
    tool("keyup", A, "cmd")
    tool("held", "cmd", "off")
    time.sleep(1.6)
    tell("Command held while the app comes to the front, then A", before, not good)
    shot(f"modifiers-{tag}-held")
    app, before = fresh()
    tool("held", "cmd", "on")
    back()
    tool("held", "cmd", "off")
    app.front()
    tool("key", A)
    time.sleep(1.6)
    tell("Command let go in another app, then A alone", before, True)
    app, before = fresh()
    tool("held", "cmd", "on")
    tool("keydown", A, "cmd")
    tool("keyup", A, "cmd")
    tool("held", "cmd", "off")
    time.sleep(1.6)
    tell("Command-A pressed as usual", before, False)
    shot(f"modifiers-{tag}-1-all")
    tool("key", ESC)
    time.sleep(0.5)
    shot(f"modifiers-{tag}-2-escape")
    click(480, 280, 1.6)
    shot(f"modifiers-{tag}-3-opened")
    tool("key", A)
    time.sleep(1.6)
    shot(f"modifiers-{tag}-4-archived")
    tell("A alone after it", before, True)


def quitting(bundle, tag, good):
    """What is saved, however the app is told to quit."""
    ways = {
        "menu": lambda app: tool("choose", app.pid, *(["Flectar Mail", "Quit Flectar Mail"])),
        "key": lambda app: tool("key", Q, "cmd"),
        "event": lambda app: run("osascript", "-e", "tell application \"Flectar Mail\" to quit"),
    }
    for way, act in ways.items():
        seed()
        app = App(bundle)
        app.place(60, 70, 880, 590)
        subject = f"Kept {tag} {way}"
        wrote = write(app, subject)
        words("before the app quits", wait=0.1)
        start = time.monotonic()
        act(app)
        took = app.ended()
        saved = drafts()
        place = (DATA / "windows.json").read_text() if (DATA / "windows.json").exists() else "none"
        verdict(took is not None, f"{tag}: quits by {way}", f"{took} s, {time.monotonic() - start:.1f} s in all")
        verdict((subject in saved) == good, f"{tag}: the message is a draft after quitting by {way}", "wrote it" if wrote else "COULD NOT WRITE", saved)
        say("places", re.sub(r"\s+", " ", place)[:300])


def unsaved(bundle):
    """An event that isn't saved keeps the app open."""
    seed()
    app = App(bundle)
    app.place()
    tool("choose", app.pid, "View", "Calendar")
    time.sleep(1.2)
    tree(app, "calendar")
    if not press_on(app, "New event", "AXButton", wait=1.5):
        return
    tree(app, "event")
    words("Dentist")
    shot("event")
    tool("key", Q, "cmd")
    time.sleep(1.5)
    verdict(app.alive(), "an unsaved event keeps the app open")
    if app.alive():
        shot("event-asks")
        tree(app, "event-asks")
        say(run("osascript", "-e", "tell application \"Flectar Mail\" to quit"))
        time.sleep(1)
        verdict(app.alive(), "also when another program asks the app to quit")
        shot("event-asks-again")


def own_keys(bundle):
    """A key given to an item in System Settings > Keyboard > App Shortcuts."""
    domain = run("defaults", "read", bundle / "Contents/Info", "CFBundleIdentifier")
    defaults(domain, "NSUserKeyEquivalents", "-dict", "Archive", "@~k")
    try:
        seed()
        app = App(bundle)
        app.place()
        click(480, 200, 1.6)
        entry = item(app, "Message", "Archive")
        verdict(bool(entry and entry.get("key") == "K" and entry.get("held") == 2), "Message shows a key given in System Settings", domain, entry)
        before = inbox()
        key(40, "cmd", "alt", wait=1.6)
        verdict(inbox() != before, "and the key works", before, inbox())
        app.stop("own-keys.log")
    finally:
        defaults(domain, "NSUserKeyEquivalents")


def own_windows(bundle):
    """The menus and Command-W in a conversation's and a message's own window."""
    seed(composeInWindow=True)
    app = App(bundle)
    app.place()
    click(480, 200, 1.6)
    one = on_screen(app)
    say(tool("choose", app.pid, "File", "Open in New Window"))
    time.sleep(2)
    verdict(on_screen(app) == one + 1, "a conversation opens in its own window", one, on_screen(app))
    screen("window-conversation")
    states = {menu["title"]: {i["title"]: i["on"] for i in menu.get("items", []) if i["title"]} for menu in bar(app)}
    verdict(states.get("Message", {}).get("Reply") and states.get("Message", {}).get("Archive"), "Message works there", states.get("Message"))
    verdict(states.get("File", {}).get("Close Window") and not states.get("File", {}).get("Close Tab"), "File closes the window and no tab", states.get("File"))
    key(W_, "cmd", wait=1.2)
    verdict(on_screen(app) == one and app.alive(), "Command-W closes the conversation's window alone", on_screen(app))
    key(N, "cmd", wait=2.2)
    verdict(on_screen(app) == one + 1, "Command-N opens a message's window", on_screen(app))
    if press_after(app, "Subject"):
        words("Own window")
        key(TAB)
        words("text in it")
        key(A, "cmd")
        key(B, "cmd")
        bold = item(app, "Format", "Bold")
        verdict(bool(bold and bold.get("mark")), "Command-B there, and Format's check mark", bold)
    screen("window-message")
    key(W_, "cmd", wait=1.6)
    screen("window-message-closed")
    verdict(on_screen(app) == one, "Command-W closes the message's window alone", on_screen(app), drafts())
    app.stop("own-windows.log")


def tabs(bundle):
    """Tabs by their keys, Apple's and the second ones."""
    seed()
    app = App(bundle)
    app.place()

    def now(name, count, current):
        rows = tool("radios", app.pid).splitlines()
        chosen = [i for i, row in enumerate(rows) if row.startswith("*")]
        verdict(len(rows) == count and chosen == [current], name, [row[:40] for row in rows])
    app.has("New tab")
    time.sleep(0.8)
    now("one tab at the start", 1, 0)
    key(17, "cmd", wait=1.2)
    now("Command-T opens a tab", 2, 1)
    shot("tabs-two")
    for name, code, held, current in (("Control-Tab", TAB, ["ctrl"], 0), ("Control-Shift-Tab", TAB, ["ctrl", "shift"], 1),
                                      ("Shift-Command-[", 33, ["cmd", "shift"], 0), ("Shift-Command-]", 30, ["cmd", "shift"], 1)):
        key(code, *held, wait=0.8)
        now(f"{name} goes to the other tab", 2, current)
    key(W_, "cmd", wait=1)
    now("Command-W closes the tab", 1, 0)
    verdict(on_screen(app) == 1, "and not the window")
    key(17, "cmd", "shift", wait=1.2)
    now("Shift-Command-T brings it back", 2, 1)
    app.stop("tabs.log")


def recording(bundle):
    """Settings' own editor has every key while it waits for one."""
    seed()
    app = App(bundle)
    app.place()
    say(tool("choose", app.pid, "Help", "Keyboard Shortcuts"))
    time.sleep(1.8)
    shot("shortcuts")
    app.has("Settings")
    time.sleep(0.6)
    for _ in range(8):
        frame = frame_of(app, "Archive, *", "AXButton", within=0.5)
        if frame and Y + 150 < frame[1] < Y + H - 80:
            break
        tool("scroll", X + 600, Y + 400, -220)
        time.sleep(0.5)
    shot("shortcuts-archive")
    tree(app, "shortcuts")
    if not press_on(app, "Archive, *", "AXButton", wait=1.2):
        return
    shot("shortcut-editor")
    tree(app, "shortcut-editor")
    app.use("Add a shortcut", "AXButton")
    key(46, "cmd", wait=1.2)
    verdict(on_screen(app) == 1, "Command-M is recorded and doesn't minimize the window", on_screen(app))
    shot("shortcut-command-m")
    tree(app, "shortcut-command-m")
    if app.has("Add a shortcut", "AXButton"):
        app.use("Add a shortcut", "AXButton")
    key(40, "cmd", "shift", wait=1.2)
    shot("shortcut-recorded")
    tree(app, "shortcut-recorded")
    app.use("Done", "AXButton")
    key(ESC, wait=1)
    click(480, 200, 1.6)
    entry = item(app, "Message", "Archive")
    verdict(bool(entry and entry.get("key") == "K"), "Message shows the key recorded in Settings", entry)
    before = inbox()
    key(40, "cmd", "shift", wait=1.6)
    verdict(inbox() != before, "and the key works", before, inbox())
    app.stop("recording.log")


def main():
    zips = [a for a in sys.argv[1:] if a.endswith(".zip") and "beta" not in a and "*" not in a]
    parts = [a for a in sys.argv[1:] if not a.endswith(".zip")]
    wanted = lambda name: not parts or name in parts
    bundle = unpack(zips[0], "app")
    old = unpack(zips[1], "old") if len(zips) > 1 else None
    dark(False)
    renderer("cpu")
    if wanted("menus"):
        seed()
        app = App(bundle)
        app.place()
        for part in (titles, selected, places, full):
            step(part, app)
        step(text, app)
        step(panel, app)
        app.stop("menus.log")
        seed()
        app = App(bundle)
        app.place()
        step(cyrillic, app)
        app.stop("cyrillic.log")
        seed()
        app = App(bundle)
        app.place()
        step(dock, app)
        app.stop("dock.log")
    for part in (own_keys, own_windows, tabs, recording):
        if wanted(part.__name__):
            step(part, bundle)
    if wanted("modifiers"):
        step(modifiers, bundle, "new", True)
        if old:
            step(modifiers, old, "old", False)
    if wanted("quitting"):
        step(quitting, bundle, "new", True)
        if old:
            step(quitting, old, "old", False)
        step(unsaved, bundle)
    stop_all()
    say("done")


main()
