// A window that was zoomed and then made smaller goes into full screen and comes back. What AppKit says of
// its zoomed state on the way, what AppKit makes of its size by itself, and what winit's handling makes of
// it: winit notes isZoomed as full screen begins and zooms the window when that differs at the end.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
func text(_ r: NSRect) -> String { "(\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height)))" }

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

@MainActor func one(_ first: NSSize, _ how: String, _ like: String) async {
    print("== \(Int(first.width))x\(Int(first.height)), zoomed, then \(how), handled like \(like)")
    let screen = NSScreen.main!
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: first),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.collectionBehavior.insert(.fullScreenPrimary)
    w.titlebarAppearsTransparent = true
    let d = Delegate(like); w.delegate = d
    w.center()
    w.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    await pause(600)
    d.note("shown", w)
    w.zoom(nil); await pause(500)
    d.note("zoomed", w)
    let free = screen.visibleFrame
    switch how {
    case "left": break
    case "small by drag": await drag(w, to: NSSize(width: 720, height: 480))
    case "large by drag": await drag(w, to: NSSize(width: 1000, height: 660))
    case "small by call": w.setFrame(NSRect(x: 120, y: free.minY + 60, width: 720, height: 480), display: true)
    default: w.setFrame(NSRect(x: 10, y: free.minY + 12, width: 1000, height: 660), display: true)
    }
    await pause(500)
    let before = w.frame
    d.note("then", w)
    w.toggleFullScreen(nil)
    for _ in 0..<60 { if d.entered { break }; await pause(100) }
    await pause(700)
    w.toggleFullScreen(nil)
    for _ in 0..<60 { if d.left { break }; await pause(100) }
    await pause(700)
    d.note("left", w)
    print(w.frame == before ? "OK  the window is as before" : "NO  the window was \(text(before)) and is \(text(w.frame))")
    w.orderOut(nil); w.close()
    await pause(300)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
Task { @MainActor in
    await pause(500)
    print("screen \(text(NSScreen.main!.frame)) free \(text(NSScreen.main!.visibleFrame))")
    let wide = NSSize(width: 1320, height: 820), fits = NSSize(width: 800, height: 500)
    for like in ["nothing", "winit"] {
        for how in ["small by drag", "large by drag", "small by call", "large by call", "left"] { await one(wide, how, like) }
        await one(fits, "small by drag", like)
        await one(fits, "left", like)
    }
    exit(0)
}
app.run()
