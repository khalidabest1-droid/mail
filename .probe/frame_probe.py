#!/usr/bin/env python3
"""What Windows itself draws of a window: a caption's material and its light or dark, what the
system says of its theme, and the colors of the contrast themes.

Usage: python frame_probe.py OUT_DIR"""
import configparser
import ctypes
import json
import subprocess
import sys
import time
import winreg
from ctypes import wintypes
from pathlib import Path

import numpy as np
from PIL import ImageGrab

import capture_app as c

ASK = sys.argv[1] == "--ask"
OUT = Path("out" if ASK else sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
user32, dwmapi = c.user32, c.dwmapi
gdi32 = ctypes.WinDLL("gdi32")
kernel32 = ctypes.WinDLL("kernel32")
uxtheme = ctypes.WinDLL("uxtheme")
apps_dark = uxtheme[132]
apps_dark.restype = ctypes.c_bool
LRESULT = ctypes.c_ssize_t
WNDPROC = ctypes.WINFUNCTYPE(LRESULT, wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM)


class WNDCLASSW(ctypes.Structure):
    _fields_ = [("style", wintypes.UINT), ("lpfnWndProc", WNDPROC), ("cbClsExtra", ctypes.c_int),
                ("cbWndExtra", ctypes.c_int), ("hInstance", wintypes.HINSTANCE), ("hIcon", wintypes.HANDLE),
                ("hCursor", wintypes.HANDLE), ("hbrBackground", wintypes.HANDLE),
                ("lpszMenuName", wintypes.LPCWSTR), ("lpszClassName", wintypes.LPCWSTR)]


def declare(function, result, *arguments):
    function.restype = result
    function.argtypes = list(arguments)


declare(user32.DefWindowProcW, LRESULT, wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM)
declare(user32.RegisterClassW, wintypes.ATOM, ctypes.POINTER(WNDCLASSW))
declare(user32.CreateWindowExW, wintypes.HWND, wintypes.DWORD, wintypes.LPCWSTR, wintypes.LPCWSTR,
        wintypes.DWORD, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.HWND,
        wintypes.HANDLE, wintypes.HINSTANCE, ctypes.c_void_p)
declare(user32.DestroyWindow, wintypes.BOOL, wintypes.HWND)
declare(user32.PeekMessageW, wintypes.BOOL, ctypes.POINTER(wintypes.MSG), wintypes.HWND, wintypes.UINT,
        wintypes.UINT, wintypes.UINT)
declare(user32.TranslateMessage, wintypes.BOOL, ctypes.POINTER(wintypes.MSG))
declare(user32.DispatchMessageW, LRESULT, ctypes.POINTER(wintypes.MSG))
declare(user32.GetSysColor, wintypes.DWORD, ctypes.c_int)
declare(gdi32.CreateSolidBrush, wintypes.HANDLE, wintypes.DWORD)
declare(kernel32.GetModuleHandleW, wintypes.HMODULE, wintypes.LPCWSTR)
declare(dwmapi.DwmSetWindowAttribute, ctypes.c_long, wintypes.HWND, wintypes.DWORD, ctypes.c_void_p,
        wintypes.DWORD)

HEARD = []


def registry_dark():
    value = c.registry_value(winreg.HKEY_CURRENT_USER, c.PERSONALIZE, "AppsUseLightTheme")
    return None if value is None else value == 0


@WNDPROC
def procedure(hwnd, message, wparam, lparam):
    if message == 0x001A:  # WM_SETTINGCHANGE
        name = ctypes.wstring_at(lparam) if lparam else None
        if name == "ImmersiveColorSet":
            HEARD.append({"ordinal": bool(apps_dark()), "registry": registry_dark()})
    return user32.DefWindowProcW(hwnd, message, wparam, lparam)


def settle(seconds):
    message = wintypes.MSG()
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        while user32.PeekMessageW(ctypes.byref(message), None, 0, 0, 1):
            user32.TranslateMessage(ctypes.byref(message))
            user32.DispatchMessageW(ctypes.byref(message))
        time.sleep(0.01)


def attribute(hwnd, number, value):
    value = ctypes.c_int(value)
    return dwmapi.DwmSetWindowAttribute(hwnd, number, ctypes.byref(value), ctypes.sizeof(value))


class CompositionData(ctypes.Structure):
    _fields_ = [("attribute", wintypes.DWORD), ("data", ctypes.c_void_p), ("size", ctypes.c_size_t)]


def composition_dark(hwnd, dark):
    """winit's call: SetWindowCompositionAttribute(WCA_USEDARKMODECOLORS)."""
    value = wintypes.BOOL(dark)
    data = CompositionData(26, ctypes.cast(ctypes.byref(value), ctypes.c_void_p), ctypes.sizeof(value))
    return user32.SetWindowCompositionAttribute(wintypes.HWND(hwnd), ctypes.byref(data))


def repaint(hwnd, active):
    first, second = (0, 1) if active else (1, 0)
    user32.DefWindowProcW(hwnd, 0x0086, first, 0)  # WM_NCACTIVATE
    user32.DefWindowProcW(hwnd, 0x0086, second, 0)


INSTANCE = kernel32.GetModuleHandleW(None)
KLASS = WNDCLASSW(lpfnWndProc=procedure, hInstance=INSTANCE, hbrBackground=gdi32.CreateSolidBrush(0x808080),
                  lpszClassName="FrameProbe")
user32.RegisterClassW(ctypes.byref(KLASS))


def window():
    hwnd = user32.CreateWindowExW(0, "FrameProbe", "New message", 0x00CF0000, 200, 120, 1100, 500, None, None,
                                  INSTANCE, None)
    return hwnd


def front(hwnd):
    user32.ShowWindow(hwnd, 5)
    user32.SetForegroundWindow(hwnd)
    settle(0.4)
    if user32.GetForegroundWindow() != hwnd:
        x, y, width, height = c.client_on_screen(hwnd)
        user32.SetCursorPos(x + width // 2, y + height // 2)
        settle(0.1)
        user32.mouse_event(0x0002, 0, 0, 0, None)
        settle(0.05)
        user32.mouse_event(0x0004, 0, 0, 0, None)
        settle(0.4)
        c.park_cursor()
    return user32.GetForegroundWindow() == hwnd


def back(hwnd):
    user32.SetCursorPos(user32.GetSystemMetrics(0) - 40, user32.GetSystemMetrics(1) - 160)
    settle(0.1)
    user32.mouse_event(0x0002, 0, 0, 0, None)
    settle(0.05)
    user32.mouse_event(0x0004, 0, 0, 0, None)
    settle(0.4)
    c.park_cursor()
    return user32.GetForegroundWindow() != hwnd


SHOTS = []


def caption(hwnd, name, wait=0.7):
    """The caption's colors at its left, middle and right, between the title and the buttons."""
    settle(wait)
    left, top, right, _ = c.frame_on_screen(hwnd)
    _, y, _, _ = c.client_on_screen(hwnd)
    image = ImageGrab.grab(bbox=(left, top, right, y + 24), all_screens=True).convert("RGB")
    image.save(OUT / f"{name}.png")
    pixels = np.asarray(image)
    row = pixels[8:12].mean(axis=0)
    width = row.shape[0]
    at = [int(width * part) for part in (0.25, 0.5, 0.8)]
    colors = ["#%02x%02x%02x" % tuple(int(round(v)) for v in row[x - 6:x + 6].mean(axis=0)) for x in at]
    edge = "#%02x%02x%02x" % tuple(int(v) for v in pixels[0, width // 2])
    SHOTS.append({"name": name, "caption": colors, "top edge": edge, "dwm": c.window_attributes(hwnd),
                  "in front": user32.GetForegroundWindow() == hwnd})
    print(json.dumps(SHOTS[-1]), flush=True)


def modes():
    """What a new process and a running one hear, for each pair of Windows' own and the apps' mode."""
    result = []
    hwnd = window()
    user32.ShowWindow(hwnd, 5)
    settle(0.3)
    for system_light, apps_light in ((1, 1), (0, 0), (1, 0), (0, 1), (1, 1)):
        HEARD.clear()
        with winreg.CreateKey(winreg.HKEY_CURRENT_USER, c.PERSONALIZE) as handle:
            winreg.SetValueEx(handle, "SystemUsesLightTheme", 0, winreg.REG_DWORD, system_light)
            winreg.SetValueEx(handle, "AppsUseLightTheme", 0, winreg.REG_DWORD, apps_light)
        sent = ctypes.c_size_t()
        for _ in range(2):
            # To this process' own window as the message Settings sends to all.
            user32.SendMessageTimeoutW(wintypes.HWND(0xFFFF), 0x001A, 0, "ImmersiveColorSet", 0x0002, 2000,
                                       ctypes.byref(sent))
            settle(0.4)
        asked = subprocess.run([sys.executable, __file__, "--ask"], capture_output=True, text=True, check=False)
        result.append({"Windows": "light" if system_light else "dark", "apps": "light" if apps_light else "dark",
                       "heard while running": list(HEARD), "running, afterwards": bool(apps_dark()),
                       "a new process": json.loads(asked.stdout) if asked.stdout.strip() else asked.stderr[-300:]})
        print(json.dumps(result[-1]), flush=True)
    user32.DestroyWindow(hwnd)
    settle(0.2)
    return result


NAMES = {"Window": 5, "WindowText": 8, "Hotlight": 26, "GrayText": 17, "Highlight": 13, "HighlightText": 14,
         "ButtonFace": 15, "ButtonText": 18, "ActiveTitle": 2, "TitleText": 9, "InactiveTitle": 3,
         "InactiveTitleText": 19}
ELEMENTS = r"""
[void][Windows.UI.ViewManagement.UISettings,Windows.UI.ViewManagement,ContentType=WindowsRuntime]
$s = New-Object Windows.UI.ViewManagement.UISettings
foreach ($n in 'Window','WindowText','Hotlight','GrayText','Highlight','HighlightText','ButtonFace','ButtonText') {
  $v = $s.UIElementColor([Windows.UI.ViewManagement.UIElementType]::$n); '{0} #{1:x2}{2:x2}{3:x2}' -f $n, $v.R, $v.G, $v.B }
'AutoHideScrollBars {0}' -f $s.AutoHideScrollBars
"""


def system_colors():
    def color(index):
        value = user32.GetSysColor(index)
        return "#%02x%02x%02x" % (value & 255, value >> 8 & 255, value >> 16 & 255)
    return {name: color(index) for name, index in NAMES.items()}


def elements():
    result = subprocess.run(["powershell.exe", "-NoProfile", "-Command", ELEMENTS], capture_output=True, text=True,
                            check=False)
    return dict(line.split() for line in result.stdout.splitlines() if line.count(" ") == 1) or result.stderr[-300:]


def theme_files():
    found = {}
    for path in sorted(Path(r"C:\Windows\Resources\Ease of Access Themes").glob("*.theme")):
        data = path.read_bytes()
        text = data.decode("utf-16" if data[:2] in (b"\xff\xfe", b"\xfe\xff") else "cp1252", errors="replace")
        parser = configparser.ConfigParser(strict=False, interpolation=None)
        parser.optionxform = str
        try:
            parser.read_string(text[text.index("["):])
        except configparser.Error as error:
            found[path.name] = repr(error)
            continue
        colors = {}
        if parser.has_section(r"Control Panel\Colors"):
            for key, value in parser.items(r"Control Panel\Colors"):
                parts = value.split()
                # A file of Windows' own has a value such as "255e".
                if len(parts) == 3 and all(part.isdigit() for part in parts):
                    colors[key] = "#%02x%02x%02x" % tuple(int(part) for part in parts)
                else:
                    colors[key] = value
        name = parser.get("Theme", "DisplayName", fallback=None)
        style = dict(parser.items("VisualStyles")) if parser.has_section("VisualStyles") else {}
        found[path.name] = {"name": name, "colors": colors, "style": style}
    return found


def uncover():
    """Ends whatever covers the middle of the screen, such as the first run's question about privacy."""
    ended = []
    for _ in range(4):
        point = wintypes.POINT(user32.GetSystemMetrics(0) // 2, user32.GetSystemMetrics(1) // 2)
        user32.WindowFromPoint.restype = wintypes.HWND
        user32.WindowFromPoint.argtypes = [wintypes.POINT]
        user32.GetAncestor.restype = wintypes.HWND
        user32.GetAncestor.argtypes = [wintypes.HWND, wintypes.UINT]
        top = user32.GetAncestor(user32.WindowFromPoint(point), 2)
        name = ctypes.create_unicode_buffer(100)
        user32.GetClassNameW(wintypes.HWND(top), name, 100)
        if name.value in ("Progman", "WorkerW", "SysListView32", ""):
            break
        pid = wintypes.DWORD()
        user32.GetWindowThreadProcessId(wintypes.HWND(top), ctypes.byref(pid))
        done = subprocess.run(["taskkill", "/F", "/PID", str(pid.value)], capture_output=True, text=True, check=False)
        ended.append([name.value, pid.value, (done.stdout + done.stderr).strip()])
        time.sleep(2)
    return ended


def main():
    facts = {"before": c.system_facts(), "resolution": c.set_resolution(1920, 1080), "minimized": c.clear_desktop()}
    facts["uncovered"] = uncover()
    print("uncovered", facts["uncovered"], flush=True)
    c.set_transparency(True)
    facts["wallpaper"] = c.set_wallpaper(OUT)
    time.sleep(2)
    facts["themes"] = theme_files()
    facts["colors"] = system_colors()
    facts["elements"] = elements()
    print(json.dumps(facts, indent=1), flush=True)
    facts["modes"] = modes()

    # A plain window, its caption as Windows draws it by default.
    hwnd = window()
    print("in front:", front(hwnd))
    caption(hwnd, "auto-light")
    attribute(hwnd, 20, 1)
    caption(hwnd, "auto-dark-just-set", 0.5)
    repaint(hwnd, True)
    caption(hwnd, "auto-dark-repainted", 0.5)
    attribute(hwnd, 20, 0)
    caption(hwnd, "auto-light-just-set", 0.5)
    repaint(hwnd, True)
    caption(hwnd, "auto-light-repainted", 0.5)
    print("behind:", back(hwnd))
    caption(hwnd, "auto-light-inactive")
    attribute(hwnd, 20, 1)
    caption(hwnd, "auto-dark-inactive-just-set", 0.5)
    repaint(hwnd, False)
    caption(hwnd, "auto-dark-inactive-repainted", 0.5)
    front(hwnd)
    caption(hwnd, "auto-dark-in-front-again")
    # Asked for the material of a whole window.
    attribute(hwnd, 38, 2)
    caption(hwnd, "asked-dark")
    attribute(hwnd, 20, 0)
    repaint(hwnd, True)
    caption(hwnd, "asked-light")
    attribute(hwnd, 38, 0)
    caption(hwnd, "auto-light-again")
    # Both ways to say dark, and what the other then reads.
    ways = {}
    for name, call in (("documented", lambda dark: attribute(hwnd, 20, dark)),
                       ("winit's", lambda dark: composition_dark(hwnd, dark))):
        for dark in (1, 0):
            result = call(dark)
            ways[f"{name} {dark}"] = {"returned": result, "read": c.window_attributes(hwnd)["dark"]}
    composition_dark(hwnd, 1)
    repaint(hwnd, True)
    caption(hwnd, "winit-dark")
    attribute(hwnd, 20, 0)
    repaint(hwnd, True)
    caption(hwnd, "winit-dark-then-documented-light")
    print(json.dumps(ways), flush=True)
    facts["ways"] = ways

    # A contrast theme.
    facts["contrast on"] = c.set_high_contrast(True)
    settle(8)
    facts["contrast colors"] = system_colors()
    facts["contrast elements"] = elements()
    front(hwnd)
    for dark in (0, 1):
        attribute(hwnd, 20, dark)
        repaint(hwnd, True)
        caption(hwnd, f"contrast-dark-{dark}")
    back(hwnd)
    caption(hwnd, "contrast-dark-1-inactive")
    ImageGrab.grab(all_screens=True).save(OUT / "contrast-screen.png")
    facts["contrast off"] = c.set_high_contrast(False)
    settle(3)
    facts["shots"] = SHOTS
    (OUT / "facts.json").write_text(json.dumps(facts, indent=1))
    print(json.dumps({key: facts[key] for key in ("contrast on", "contrast colors", "contrast elements")}, indent=1))


if ASK:
    # A process of its own, which asks as winit does: once its window is made, before that shows,
    # and again later.
    answers = {"before a window": bool(apps_dark())}
    own = window()
    answers["window made"] = bool(apps_dark())
    user32.ShowWindow(own, 5)
    settle(0.5)
    answers.update({"window shown": bool(apps_dark()), "registry": registry_dark()})
    print(json.dumps(answers))
else:
    main()
