// A window that is larger than the screen when it opens, as an app's first window can be: what AppKit makes
// of it, and what it is after it was made smaller and went into full screen and back. One case per process:
//   Probe KIND HOW LIKE [WIDTH HEIGHT]     or, as its own helper, Probe ax PID X Y W H | Probe full PID 0|1
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
func text(_ r: NSRect) -> String { "(\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height)))" }

func axWindow(_ pid: pid_t) -> AXUIElement? {
    var v: AnyObject?
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 3)
    AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v)
    return (v as? [AXUIElement])?.first
}
if args.count > 2, args[1] == "ax" || args[1] == "full" {
    guard let e = axWindow(pid_t(args[2])!) else { print("    no window through accessibility"); exit(1) }
    if args[1] == "full" {
        AXUIElementSetAttributeValue(e, "AXFullScreen" as CFString, args[3] == "1" ? kCFBooleanTrue : kCFBooleanFalse)
    } else {
        let n = args[3...6].map { Double($0)! }
        var p = CGPoint(x: n[0], y: n[1]), s = CGSize(width: n[2], height: n[3])
        for _ in 0..<2 {
            AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
            AXUIElementSetAttributeValue(e, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &s)!)
        }
    }
    exit(0)
}

@MainActor func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
func helper(_ words: [String]) async {
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
        let p = Process(); p.executableURL = URL(fileURLWithPath: args[0]); p.arguments = words
        p.terminationHandler = { _ in done.resume() }
        do { try p.run() } catch { print("    helper \(error)"); done.resume() }
    }
}
func post(_ kind: CGEventType, _ p: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
}
/// Drag the window's lower right corner, as a person does.
@MainActor func drag(_ w: NSWindow, to size: NSSize) async {
    let top = NSScreen.screens[0].frame.maxY
    var p = CGPoint(x: min(w.frame.maxX, w.screen!.frame.maxX) - 3, y: top - w.frame.minY - 3)
    let end = CGPoint(x: w.frame.minX + size.width, y: top - w.frame.maxY + size.height)
    post(.mouseMoved, p); await pause(200)
    post(.leftMouseDown, p); await pause(120)
    let step = CGSize(width: (end.x - p.x) / 12, height: (end.y - p.y) / 12)
    for _ in 0..<12 { p.x += step.width; p.y += step.height; post(.leftMouseDragged, p); await pause(30) }
    post(.leftMouseUp, p); await pause(400)
}

@MainActor final class Delegate: NSObject, NSWindowDelegate {
    let like: String
    var zoomed = false, last = "", entered = false, left = false
    init(_ like: String) { self.like = like }
    func note(_ name: String, _ w: NSWindow) {
        let line = "zoomed \(w.isZoomed) frame \(text(w.frame)) bit \(w.styleMask.contains(.fullScreen))"
        if line != last || !name.hasPrefix("resize") { print("    \(name): \(line)") }
        last = line
    }
    func windowWillEnterFullScreen(_ n: Notification) { let w = n.object as! NSWindow; note("will enter", w); zoomed = w.isZoomed }
    func windowDidEnterFullScreen(_ n: Notification) { note("did enter", n.object as! NSWindow); entered = true }
    func windowWillExitFullScreen(_ n: Notification) { note("will exit", n.object as! NSWindow) }
    func windowDidExitFullScreen(_ n: Notification) {
        let w = n.object as! NSWindow
        note("did exit", w)
        if like == "winit" {
            w.styleMask = w.styleMask
            w.makeFirstResponder(w.contentView)
            note("mask set", w)
            if w.isZoomed != zoomed { print("    winit zooms, it noted \(zoomed)"); w.zoom(nil); note("after zoom", w) }
        }
        left = true
    }
    func windowDidResize(_ n: Notification) { note("resize", n.object as! NSWindow) }
    func windowDidMove(_ n: Notification) { note("resize or move", n.object as! NSWindow) }
}

@MainActor func one(_ kind: String, _ how: String, _ like: String) async {
    let screen = NSScreen.main!, free = screen.visibleFrame
    let size = args.count > 5 ? NSSize(width: Double(args[4])!, height: Double(args[5])!)
        : NSSize(width: screen.frame.width + 296, height: screen.frame.height + 32)
    let placed = NSRect(x: 120, y: free.minY + 60, width: 720, height: 480)
    print("== \(kind) \(Int(size.width))x\(Int(size.height)) on \(text(screen.frame)) free \(text(free)), then \(text(placed)) by \(how), handled like \(like)")
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: kind == "grown" ? NSSize(width: 320, height: 320) : size),
        styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.collectionBehavior.insert(.fullScreenPrimary)
    if kind != "system" { w.styleMask.insert(.fullSizeContentView); w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden }
    let d = Delegate(like); w.delegate = d
    w.center()
    d.note("made", w)
    if kind == "sized again" { w.contentMinSize = NSSize(width: 320, height: 320); w.setContentSize(size); d.note("sized", w) }
    w.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    d.note("ordered front", w)
    await pause(500)
    if kind == "sized again" || kind == "grown" { w.setContentSize(size); d.note("sized again", w); await pause(400) }
    d.note("shown", w)
    let top = screen.frame.maxY
    switch how {
    case "ax": await helper(["ax", "\(getpid())", "\(placed.minX)", "\(top - placed.maxY)", "\(placed.width)", "\(placed.height)"])
    case "drag": await drag(w, to: placed.size)
    default: w.setFrame(placed, display: true)
    }
    await pause(500)
    d.note("placed", w)
    let before = w.frame
    if how == "ax" { await helper(["full", "\(getpid())", "1"]) } else { w.toggleFullScreen(nil) }
    for _ in 0..<50 { if d.entered { break }; await pause(100) }
    await pause(600)
    if how == "ax" { await helper(["full", "\(getpid())", "0"]) } else { w.toggleFullScreen(nil) }
    for _ in 0..<50 { if d.left { break }; await pause(100) }
    await pause(700)
    d.note("left", w)
    print(w.frame == before ? "OK  the window is as before" : "NO  the window was \(text(before)) and is \(text(w.frame))")
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
Task { @MainActor in
    await pause(300)
    await one(args[1], args[2], args[3])
    exit(0)
}
app.run()
