// AppKit's own tooltips, overlay scroll bars, menus and popovers: when they come, where, and pictures
// to measure. Everything is drawn by the system in a window of plain system controls.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
func text(_ r: NSRect) -> String { "(\(r.minX),\(r.minY),\(r.width),\(r.height))" }
func now() -> Double { CACurrentMediaTime() * 1000 }
let high = NSScreen.main!.frame.height
/// Screen coordinates from the top, as events and screencapture count.
func top(_ r: NSRect) -> CGRect { CGRect(x: r.minX, y: high - r.maxY, width: r.width, height: r.height) }
func move(_ p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)!.post(tap: .cghidEventTap) }
func wheel(_ by: Int32) { CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: by, wheel2: 0, wheel3: 0)!.post(tap: .cghidEventTap) }
func shot(_ name: String, _ r: CGRect) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-t", "png", "-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", "out/\(name).png"]
    try? p.run(); p.waitUntilExit()
}
/// The same without holding up the program that is being photographed.
@MainActor func shotBeside(_ name: String, _ r: CGRect) async {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-t", "png", "-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", "out/\(name).png"]
    try? p.run(); while p.isRunning { await pause(8) }
}
final class Nothing: NSObject { @objc func nothing(_ sender: Any?) {} }
let nothing = Nothing()
@MainActor func tip() -> NSWindow? { NSApp.windows.first { String(describing: type(of: $0)).contains("ToolTip") && $0.isVisible && $0.alphaValue > 0 } }

/// Follows the tooltip's window and says when it comes and goes.
@MainActor final class Watch {
    var start = 0.0, was = "", full = false, alpha: CGFloat = 1
    var timer: Timer?
    func begin(_ what: String) {
        start = now(); was = tip() == nil ? "" : "there"; full = false
        print("  \(what)")
        timer?.invalidate()
        let t = Timer(timeInterval: 0.004, repeats: true) { _ in MainActor.assumeIsolated { self.look() } }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    func look() {
        let w = tip()
        let is_ = w.map { "\(text($0.frame))" } ?? ""
        if is_ != was, !(was == "there" && w != nil) {
            print(String(format: "    %5.0f ms %@", now() - start, w == nil ? "gone" : "shown \(is_) alpha \(w!.alphaValue) pointer \(NSEvent.mouseLocation)"))
            full = false
        }
        if let w, alpha >= 1, w.alphaValue < 1 { print(String(format: "    %5.0f ms begins to fade", now() - start)) }
        alpha = w?.alphaValue ?? 1
        if let w, !full, w.alphaValue >= 1 { print(String(format: "    %5.0f ms fully there", now() - start)); full = true }
        was = is_
    }
}

final class Rows: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) {
        NSColor.textBackgroundColor.setFill(); dirty.fill()
        for i in stride(from: Int(dirty.minY) / 40, through: Int(dirty.maxY) / 40, by: 1) {
            ("Row \(i)" as NSString).draw(at: NSPoint(x: 12, y: i * 40 + 12), withAttributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
        }
    }
}

@MainActor func scroller(_ name: String, _ height: CGFloat, _ style: NSScroller.Style, in content: NSView, at frame: NSRect) async {
    let s = NSScrollView(frame: frame)
    s.hasVerticalScroller = true; s.scrollerStyle = style; s.autohidesScrollers = false; s.borderType = .noBorder
    s.documentView = Rows(frame: NSRect(x: 0, y: 0, width: frame.width, height: height))
    content.addSubview(s)
    await pause(200)
    s.scrollerStyle = style
    let on = top(content.window!.convertToScreen(s.convert(s.bounds, to: nil)))
    move(CGPoint(x: on.midX, y: on.midY)); await pause(150)
    for _ in 0..<4 { wheel(-30); await pause(20) }
    await pause(250)
    let bar = s.verticalScroller!
    func say(_ when: String) { print("  \(name) \(when): style \(bar.scrollerStyle.rawValue) scroller \(bar.frame) knob \(bar.rect(for: .knob)) slot \(bar.rect(for: .knobSlot)) flashed") }
    say("scrolled"); shot("\(name)-0-scrolled", on)
    // Onto the bar as a hand goes there, step by step, while it still shows.
    for _ in 0..<3 { wheel(-10); await pause(20) }
    for i in 0...14 { move(CGPoint(x: on.midX + (on.maxX - 7 - on.midX) * CGFloat(i) / 14, y: on.midY)); await pause(10) }
    let began = now()
    let hand = Task { @MainActor in for i in 0..<70 { move(CGPoint(x: on.maxX - 7, y: on.midY + CGFloat(i % 2))); await pause(20) } }
    for i in 1...3 { await shotBeside("\(name)-\(i)-on-it", on); print(String(format: "    shot %d at %.0f ms", i, now() - began)) }
    await pause(500); await shotBeside("\(name)-4-wide", on); say("wide")
    _ = await hand.value
    await pause(1200); await shotBeside("\(name)-5-resting-on-it", on)
    s.removeFromSuperview()
    move(CGPoint(x: on.midX, y: on.midY)); await pause(200)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
Task { @MainActor in
    await pause(400)
    let w = NSWindow(contentRect: NSRect(x: 120, y: high - 620, width: 700, height: 460),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    w.title = "Tips"; w.isReleasedWhenClosed = false
    let content = w.contentView!
    var buttons: [NSButton] = []
    for (i, words) in ["Archive", "Delete", "Move to folder…",
                       "A longer explanation of what this button does when it is pressed, which is more than one line of a tooltip"].enumerated() {
        let b = NSButton(image: NSImage(systemSymbolName: ["archivebox", "trash", "folder", "info.circle"][i], accessibilityDescription: words)!, target: nil, action: nil)
        b.bezelStyle = .toolbar; b.toolTip = words
        b.frame = NSRect(x: 60 + i * 44, y: 380, width: 40, height: 32)
        content.addSubview(b); buttons.append(b)
    }
    w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    await pause(700)
    print("scale \(w.backingScaleFactor) delay \(UserDefaults.standard.object(forKey: "NSInitialToolTipDelay") ?? "default")")
    func at(_ b: NSButton) -> CGPoint { let r = top(w.convertToScreen(b.convert(b.bounds, to: nil))); return CGPoint(x: r.midX, y: r.midY) }
    let away = CGPoint(x: top(w.frame).midX, y: top(w.frame).maxY - 60)
    let watch = Watch()
    for dark in [false, true] {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let mode = dark ? "dark" : "light"
        print("== tooltips, \(mode)")
        move(away); await pause(900)
        watch.begin("onto the first"); move(at(buttons[0])); await pause(2600)
        var r = top(w.frame); r = CGRect(x: r.minX, y: r.minY, width: 440, height: 170)
        if let t = tip() { print("    panel \(type(of: t)) level \(t.level.rawValue) frame from the top \(top(t.frame)) button centre \(at(buttons[0]))"); shot("tip-\(mode)-short", r) }
        watch.begin("on to the second, beside it"); move(at(buttons[1])); await pause(1800)
        shot("tip-\(mode)-second", r)
        watch.begin("away for 100 ms, then the third"); move(away); await pause(100); move(at(buttons[2])); await pause(1800)
        watch.begin("away for 600 ms, then the first"); move(away); await pause(600); move(at(buttons[0])); await pause(2000)
        watch.begin("onto the long one"); move(at(buttons[3])); await pause(2400)
        shot("tip-\(mode)-long", r)
        if let t = tip() { print("    long \(text(t.frame))") }
        watch.begin("off the button"); move(away); await pause(1800)
        move(at(buttons[0])); await pause(2200)
        watch.begin("a small move on the same button"); let near = at(buttons[0]); move(CGPoint(x: near.x + 5, y: near.y + 3)); await pause(900)
        if !dark { watch.begin("left alone on the button"); await pause(14_000) }
        move(away); await pause(1500); move(at(buttons[3])); await pause(2200)
        watch.begin("a press takes it away"); let p = at(buttons[3])
        for t in [CGEventType.leftMouseDown, .leftMouseUp] { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!.post(tap: .cghidEventTap); await pause(50) }
        await pause(1500)
    }
    watch.timer?.invalidate()
    for dark in [false, true] {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let mode = dark ? "dark" : "light"
        print("== scroll bars, \(mode)")
        let frame = NSRect(x: 40, y: 30, width: 260, height: 320)
        await scroller("bar-\(mode)-overlay", 1200, .overlay, in: content, at: frame)
        await scroller("bar-\(mode)-overlay-long", 200_000, .overlay, in: content, at: frame)
        if !dark {
            await scroller("bar-\(mode)-legacy", 1200, .legacy, in: content, at: frame)
            await scroller("bar-\(mode)-legacy-long", 200_000, .legacy, in: content, at: frame)
        }
    }
    for dark in [false, true] {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let mode = dark ? "dark" : "light"
        print("== menu, \(mode)")
        let m = NSMenu(); m.autoenablesItems = false
        func add(_ t: String, _ key: String = "", on: Bool = true, checked: Bool = false, symbol: String? = nil, below: Bool = false) {
            let i = NSMenuItem(title: t, action: #selector(Nothing.nothing(_:)), keyEquivalent: key); i.target = nothing
            i.isEnabled = on; i.state = checked ? .on : .off
            if let symbol { i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            if below { let s = NSMenu(); s.addItem(withTitle: "Inbox", action: nil, keyEquivalent: ""); i.submenu = s; i.action = nil }
            m.addItem(i)
        }
        add("Reply", "r"); add("Reply all", "R"); m.addItem(.separator())
        add("Show previews", checked: true); add("Move to", below: true); add("Not now", on: false); m.addItem(.separator())
        add("Delete", "\u{8}", symbol: "trash"); add("Archive", "e")
        let where_ = NSPoint(x: 330, y: 330)
        let onScreen = top(w.convertToScreen(NSRect(origin: where_, size: .zero)))
        let area = CGRect(x: onScreen.minX - 30, y: onScreen.minY - 30, width: 300, height: 300)
        move(away)
        let t = Timer(timeInterval: 0.7, repeats: false) { _ in
            shot("menu-\(mode)-open", area)
            move(CGPoint(x: onScreen.minX + 60, y: onScreen.minY + 42))
        }
        let t2 = Timer(timeInterval: 1.5, repeats: false) { _ in
            shot("menu-\(mode)-lit", area)
            MainActor.assumeIsolated {
                for x in NSApp.windows where x.isVisible && x !== w { print("    window \(type(of: x)) \(text(x.frame)) level \(x.level.rawValue)") }
                print("    size \(m.size)")
                m.cancelTracking()
            }
        }
        for x in [t, t2] { RunLoop.main.add(x, forMode: .common) }
        m.popUp(positioning: nil, at: where_, in: content)
        await pause(400)
        // A popover, for the surface of what floats.
        let pop = NSPopover(); let c = NSViewController(); c.view = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 70))
        let l = NSTextField(labelWithString: "Message sent"); l.frame = NSRect(x: 16, y: 26, width: 150, height: 18); c.view.addSubview(l)
        pop.contentViewController = c; pop.behavior = .applicationDefined
        pop.show(relativeTo: NSRect(x: 450, y: 220, width: 20, height: 20), of: content, preferredEdge: .maxY)
        await pause(700)
        if let pw = c.view.window { print("    popover \(text(top(pw.frame))) content \(text(top(pw.convertToScreen(c.view.convert(c.view.bounds, to: nil)))))"); shot("popover-\(mode)", top(pw.frame).insetBy(dx: -30, dy: -30)) }
        pop.close(); await pause(300)
    }
    print("done"); fflush(stdout); exit(0)
}
app.run()
