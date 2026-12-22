// A window that is larger than the screen when it opens, as an app's first window can be: what AppKit makes
// of it, and what it is after it was made smaller and went into full screen and back.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
func text(_ r: NSRect) -> String { "(\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height)))" }

@MainActor final class Delegate: NSObject, NSWindowDelegate {
    var last = "", entered = false, left = false
    func note(_ name: String, _ w: NSWindow) {
        let line = "zoomed \(w.isZoomed) frame \(text(w.frame)) bit \(w.styleMask.contains(.fullScreen))"
        if line != last || !name.hasPrefix("resize") { print("    \(name): \(line)") }
        last = line
    }
    func windowWillEnterFullScreen(_ n: Notification) { note("will enter", n.object as! NSWindow) }
    func windowDidEnterFullScreen(_ n: Notification) { note("did enter", n.object as! NSWindow); entered = true }
    func windowWillExitFullScreen(_ n: Notification) { note("will exit", n.object as! NSWindow) }
    func windowDidExitFullScreen(_ n: Notification) { note("did exit", n.object as! NSWindow); left = true }
    func windowDidResize(_ n: Notification) { note("resize", n.object as! NSWindow) }
    func windowDidMove(_ n: Notification) { note("resize or move", n.object as! NSWindow) }
}

/// What another program does through accessibility, off the main thread.
func ax(_ body: @escaping @Sendable (AXUIElement) -> Void) async {
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
        DispatchQueue.global().async {
            var v: AnyObject?
            AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute as CFString, &v)
            if let w = (v as? [AXUIElement])?.first { body(w) } else { print("    no window through accessibility") }
            done.resume()
        }
    }
}

@MainActor func one(_ kind: String, _ size: NSSize, _ placed: NSRect, byAX: Bool) async {
    print("== \(kind) \(Int(size.width))x\(Int(size.height)), then \(text(placed)) by \(byAX ? "accessibility" : "call")")
    let screen = NSScreen.main!
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
        styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.collectionBehavior.insert(.fullScreenPrimary)
    if kind != "system" { w.styleMask.insert(.fullSizeContentView); w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden }
    if kind == "sized again" { w.contentMinSize = NSSize(width: 320, height: 320); w.setContentSize(size) }
    let d = Delegate(); w.delegate = d
    w.center()
    d.note("made", w)
    w.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    d.note("ordered front", w)
    await pause(900)
    d.note("shown", w)
    if kind == "sized again" { w.setContentSize(size); d.note("sized again", w); await pause(400) }
    let top = screen.frame.maxY
    if byAX {
        let p0 = CGPoint(x: placed.minX, y: top - placed.maxY), s0 = CGSize(width: placed.width, height: placed.height)
        await ax { e in
            var p = p0, s = s0
            AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
            AXUIElementSetAttributeValue(e, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &s)!)
            AXUIElementSetAttributeValue(e, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!)
        }
    } else { w.setFrame(placed, display: true) }
    await pause(600)
    d.note("placed", w)
    let before = w.frame
    if byAX { await ax { AXUIElementSetAttributeValue($0, "AXFullScreen" as CFString, kCFBooleanTrue) } } else { w.toggleFullScreen(nil) }
    for _ in 0..<60 { if d.entered { break }; await pause(100) }
    await pause(800)
    if byAX { await ax { AXUIElementSetAttributeValue($0, "AXFullScreen" as CFString, kCFBooleanFalse) } } else { w.toggleFullScreen(nil) }
    for _ in 0..<60 { if d.left { break }; await pause(100) }
    await pause(900)
    d.note("left", w)
    print(w.frame == before ? "OK  the window is as before" : "NO  the window was \(text(before)) and is \(text(w.frame))")
    w.orderOut(nil); w.close()
    await pause(300)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
Task { @MainActor in
    await pause(500)
    let s = NSScreen.main!.frame, free = NSScreen.main!.visibleFrame
    print("screen \(text(s)) free \(text(free))")
    let wide = NSSize(width: s.width + 296, height: s.height + 32)
    let small = NSRect(x: 120, y: free.minY + 60, width: 720, height: 480)
    for kind in ["system", "full size", "sized again"] {
        await one(kind, wide, small, byAX: true)
        await one(kind, wide, small, byAX: false)
    }
    exit(0)
}
app.run()
