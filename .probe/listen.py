"""Which messages a window hears when "Text size" is set in the Settings app, and what
Windows' fonts are at that moment.

Usage: python listen.py OUT_DIR"""
import ctypes
import json
import subprocess
import sys
import threading
import time
import winreg
from ctypes import wintypes
from pathlib import Path

import uiautomation as auto
from PIL import ImageGrab

OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
user32 = ctypes.windll.user32
user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))

SETTINGS = r"""
[void][Windows.UI.ViewManagement.UISettings,Windows.UI.ViewManagement,ContentType=WindowsRuntime]
$s = New-Object Windows.UI.ViewManagement.UISettings
'TextScaleFactor {0}' -f $s.TextScaleFactor
foreach ($n in 'AccentLight3','AccentLight2','AccentLight1','Accent','AccentDark1','AccentDark2','AccentDark3') {
  $v = $s.GetColorValue([Windows.UI.ViewManagement.UIColorType]::$n); '{0} #{1:x2}{2:x2}{3:x2}' -f $n, $v.R, $v.G, $v.B }
"""


def ui_settings():
    result = subprocess.run(["powershell.exe", "-NoProfile", "-Command", SETTINGS], capture_output=True, text=True, check=False)
    return dict(line.split() for line in result.stdout.split("\n") if line.count(" ") == 1) or result.stderr[-400:]


class LogFont(ctypes.Structure):
    _fields_ = [("height", wintypes.LONG), ("width", wintypes.LONG), ("escapement", wintypes.LONG), ("orientation", wintypes.LONG),
                ("weight", wintypes.LONG), ("rest", ctypes.c_byte * 8), ("face", wintypes.WCHAR * 32)]


class Metrics(ctypes.Structure):
    _fields_ = [("size", wintypes.UINT), ("border", ctypes.c_int), ("scroll_w", ctypes.c_int), ("scroll_h", ctypes.c_int),
                ("caption_w", ctypes.c_int), ("caption_h", ctypes.c_int), ("caption", LogFont), ("small_w", ctypes.c_int),
                ("small_h", ctypes.c_int), ("small", LogFont), ("menu_w", ctypes.c_int), ("menu_h", ctypes.c_int),
                ("menu", LogFont), ("status", LogFont), ("message", LogFont), ("padded", ctypes.c_int)]


def fonts():
    metrics = Metrics()
    metrics.size = ctypes.sizeof(Metrics)
    ok = user32.SystemParametersInfoW(0x29, metrics.size, ctypes.byref(metrics), 0)
    return {"ok": ok, "message": metrics.message.height, "menu": metrics.menu.height, "caption": metrics.caption.height,
            "face": metrics.message.face, "dpi": user32.GetDpiForSystem()}


def values(key):
    found = {}
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, key) as opened:
            for index in range(200):
                try:
                    name, value, _ = winreg.EnumValue(opened, index)
                except OSError:
                    break
                found[name] = value.hex()[:40] if isinstance(value, bytes) else value
    except OSError:
        return None
    return found


def state():
    return {"ui settings": ui_settings(), "fonts": fonts(), "accessibility": values(r"Software\Microsoft\Accessibility"),
            "window metrics": values(r"Control Panel\Desktop\WindowMetrics")}


class Preference(ctypes.Structure):
    _fields_ = [("start", wintypes.DWORD), ("accent", wintypes.DWORD)]


set_preference = ctypes.WINFUNCTYPE(ctypes.c_long, ctypes.POINTER(Preference), wintypes.BOOL)((122, ctypes.WinDLL("uxtheme")))


def accent(red, green, blue):
    color = 0xFF000000 | blue << 16 | green << 8 | red
    done = set_preference(ctypes.byref(Preference(color, color)), True)
    time.sleep(1.2)
    return {"set": done, "shades": ui_settings()}


def text_size(notes, wanted):
    """Moves the slider of Accessibility > Text size and presses Apply."""
    subprocess.Popen(["explorer.exe", "ms-settings:easeofaccess-display"])
    window = auto.WindowControl(searchDepth=1, Name="Settings")
    notes["settings opened"] = window.Exists(20, 0.5)
    time.sleep(4)
    ImageGrab.grab().save(OUT / "settings.png")
    if not notes["settings opened"]:
        return
    seen = []
    slider = None
    for control, depth in auto.WalkControl(window, maxDepth=14):
        if control.ControlTypeName in ("SliderControl", "ButtonControl"):
            seen.append([control.ControlTypeName, control.Name, control.AutomationId])
            if control.ControlTypeName == "SliderControl" and slider is None:
                slider = control
    notes["controls"] = seen
    if slider is None:
        return
    slider.GetRangeValuePattern().SetValue(wanted)
    time.sleep(1.5)
    for control, depth in auto.WalkControl(window, maxDepth=14):
        if control.ControlTypeName == "ButtonControl" and control.Name == "Apply":
            notes["apply enabled"] = control.IsEnabled
            control.GetInvokePattern().Invoke()
            break
    time.sleep(8)
    ImageGrab.grab().save(OUT / "settings-after.png")


user32.SystemParametersInfoForDpi.argtypes = [wintypes.UINT, wintypes.UINT, ctypes.c_void_p, wintypes.UINT, wintypes.UINT]
LRESULT = ctypes.c_ssize_t
PROC = ctypes.WINFUNCTYPE(LRESULT, wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM)
user32.DefWindowProcW.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
user32.DefWindowProcW.restype = LRESULT
user32.CreateWindowExW.argtypes = [wintypes.DWORD, wintypes.LPCWSTR, wintypes.LPCWSTR, wintypes.DWORD] + [ctypes.c_int] * 4 + [ctypes.c_void_p] * 4
user32.CreateWindowExW.restype = wintypes.HWND


class WindowClass(ctypes.Structure):
    _fields_ = [("style", wintypes.UINT), ("proc", PROC), ("extra", ctypes.c_int), ("window_extra", ctypes.c_int), ("instance", ctypes.c_void_p),
                ("icon", ctypes.c_void_p), ("cursor", ctypes.c_void_p), ("background", ctypes.c_void_p), ("menu", wintypes.LPCWSTR), ("name", wintypes.LPCWSTR)]


HEARD = []
START = time.time()


def message_font():
    metrics = Metrics()
    metrics.size = ctypes.sizeof(Metrics)
    found = []
    for dpi in (96, 960):
        user32.SystemParametersInfoForDpi(0x29, metrics.size, ctypes.byref(metrics), 0, dpi)
        found.append(metrics.message.height)
    return [fonts()["message"], *found]


@PROC
def heard(window, message, wparam, lparam):
    if message in (0x1A, 0x15, 0x31A, 0x320, 0x7E, 0x2E0):
        text = ctypes.wstring_at(lparam) if message == 0x1A and lparam else ""
        HEARD.append([round(time.time() - START, 3), hex(message), hex(wparam), text, message_font()])
    return user32.DefWindowProcW(window, message, wparam, lparam)


def listen():
    user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
    made = WindowClass(proc=heard, name="Listener")
    user32.RegisterClassW(ctypes.byref(made))
    user32.CreateWindowExW(0, "Listener", "Listener", 0x00CF0000, 0, 0, 200, 100, None, None, None, None)
    message = wintypes.MSG()
    while user32.GetMessageW(ctypes.byref(message), None, 0, 0) > 0:
        user32.DispatchMessageW(ctypes.byref(message))


def main():
    threading.Thread(target=listen, daemon=True).start()
    time.sleep(1)
    notes = {"build": sys.getwindowsversion()[:3], "font before": message_font()}
    for wanted in (110, 150, 100):
        del HEARD[:]
        step = notes[f"text size {wanted}"] = {}
        try:
            text_size(step, wanted)
        except Exception as error:  # What it found so far is worth having.
            step["error"] = repr(error)
        step.pop("controls", None)
        step["heard"] = list(HEARD)
        step["font after"] = message_font()
        step["scale"] = ui_settings().get("TextScaleFactor")
    del HEARD[:]
    notes["accent"] = {"done": accent(255, 185, 0)["set"], "heard": list(HEARD)}
    (OUT / "listen.json").write_text(json.dumps(notes, indent=1))
    print(json.dumps(notes, indent=1))


main()
