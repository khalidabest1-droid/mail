// How AppKit places and draws menus that a view opens by itself. A probe only.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
let high = NSScreen.screens[0].frame.height
let start = ProcessInfo.processInfo.systemUptime
func now() -> Int { Int((ProcessInfo.processInfo.systemUptime - start) * 1000) }
func say(_ s: String) { print("\(now()) \(s)") }

func capture(_ name: String, _ r: CGRect) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-t", "png", "-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", "out/\(name).png"]
    try? p.run(); p.waitUntilExit()
}
func menuWindows() -> String {
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return all.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == getpid() && ($0[kCGWindowLayer as String] as? Int ?? 0) > 0 }
        .map { w in
            let b = CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! CFDictionary)!
            return "[layer \(w[kCGWindowLayer as String]!) x \(b.minX) y \(b.minY) w \(b.width) h \(b.height)]"
        }.joined(separator: " ")
}
func key(_ code: CGKeyCode) {
    for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)?.post(tap: .cghidEventTap); usleep(20_000) }
}
func mouse(_ type: CGEventType, _ p: CGPoint, _ button: CGMouseButton, _ flags: CGEventFlags = []) {
    let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button)
    e?.flags = flags; e?.post(tap: .cghidEventTap); usleep(40_000)
}

final class Target: NSObject {
    var chosen: String?
    @objc func choose(_ item: NSMenuItem) { chosen = item.title; say("  action of \(item.title), event \(NSApp.currentEvent.map { "\($0.type.rawValue)" } ?? "none")") }
}
let target = Target()

final class Page: NSView {
    var boxes: [(NSRect, String)] = []
    var onRight: ((NSPoint) -> Void)?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func draw(_ dirty: NSRect) {
        NSColor.textBackgroundColor.setFill(); dirty.fill()
        for (r, t) in boxes {
            NSColor.quaternaryLabelColor.setFill(); NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
            (t as NSString).draw(at: NSPoint(x: r.minX + 9, y: r.minY + (r.height - 16) / 2), withAttributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
        }
    }
    func note(_ what: String, _ e: NSEvent) { say("  view got \(what) button \(e.buttonNumber) control \(e.modifierFlags.contains(.control)) pressed \(NSEvent.pressedMouseButtons)") }
    override func mouseDown(with e: NSEvent) { note("mouseDown", e) }
    override func mouseUp(with e: NSEvent) { note("mouseUp", e) }
    override func rightMouseDown(with e: NSEvent) { note("rightMouseDown", e); onRight?(convert(e.locationInWindow, from: nil)) }
    override func rightMouseUp(with e: NSEvent) { note("rightMouseUp", e) }
    override func mouseMoved(with e: NSEvent) { note("mouseMoved", e) }
    override func mouseEntered(with e: NSEvent) { note("mouseEntered", e) }
    override func mouseExited(with e: NSEvent) { note("mouseExited", e) }
    override func flagsChanged(with e: NSEvent) { note("flagsChanged", e) }
}

func dot(_ color: NSColor) -> NSImage {
    let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in color.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill(); return true }
    image.isTemplate = false
    return image
}
func item(_ title: String, _ on: Bool = true) -> NSMenuItem {
    let i = NSMenuItem(title: title, action: #selector(Target.choose(_:)), keyEquivalent: ""); i.target = target; i.isEnabled = on; return i
}
/// The kinds of entries the app has.
func full(_ header: Bool = false) -> NSMenu {
    let menu = NSMenu(title: "Message"); menu.autoenablesItems = false; menu.allowsContextMenuPlugIns = false
    if #available(macOS 15.2, *) { menu.automaticallyInsertsWritingToolsItems = false }
    if header { menu.addItem(.sectionHeader(title: "someone@example.com")) }
    menu.addItem(item("Open in New Tab")); menu.addItem(.separator())
    let checked = item("Show Previews"); checked.state = .on; menu.addItem(checked)
    menu.addItem(item("Not Now", false))
    let sub = item("Move To"); let inner = NSMenu(); inner.autoenablesItems = false; inner.addItem(item("Archive")); inner.addItem(item("Projects")); sub.submenu = inner
    menu.addItem(sub); menu.addItem(.separator())
    let work = item("Work"); work.image = dot(.systemOrange); work.badge = NSMenuItemBadge(string: "3 accounts"); menu.addItem(work)
    let home = item("Home"); home.image = dot(.systemGreen); home.state = .on; menu.addItem(home)
    if #available(macOS 14.4, *) { let s = item("With a Subtitle"); s.subtitle = "3 accounts"; menu.addItem(s) }
    return menu
}
func values(_ n: Int, _ chosen: Int) -> NSMenu {
    let menu = NSMenu(); menu.autoenablesItems = false
    for i in 0..<n { let v = item(["Comfortable", "Compact", "Spacious"][i % 3] + (n > 3 ? " \(i)" : "")); v.tag = i; v.state = i == chosen ? .on : .off; menu.addItem(v) }
    return menu
}

final class Delegate: NSObject, NSMenuDelegate {
    func menuDidClose(_ menu: NSMenu) { say("  menu did close") }
}
let delegate = Delegate()
let app = NSApplication.shared
app.setActivationPolicy(.regular)
var window: NSWindow!
var page: Page!

/// As WebKit's callers do it: a pop-up button's cell on a stand-in view.
func anchored(_ menu: NSMenu, _ frame: NSRect, pullsDown: Bool, chosen: Int = -1, edge: NSRectEdge? = nil) {
    let cell = NSPopUpButtonCell(textCell: "", pullsDown: pullsDown)
    if pullsDown { cell.bezelStyle = .smallSquare; let none = NSMenuItem(title: "", action: nil, keyEquivalent: ""); none.isEnabled = false; menu.insertItem(none, at: 0) }
    else { cell.altersStateOfSelectedItem = false }
    cell.autoenablesItems = false
    cell.menu = menu
    if !pullsDown { cell.selectItem(at: chosen) }
    if let edge { cell.preferredEdge = edge }
    cell.font = .menuFont(ofSize: 13)
    let view = NSView(frame: frame)
    page.addSubview(view)
    cell.attachPopUp(withFrame: view.bounds, in: view)
    cell.performClick(withFrame: view.bounds, in: view)
    view.removeFromSuperview()
}
func atPoint(_ menu: NSMenu, _ point: NSPoint) {
    let event = NSEvent.mouseEvent(with: .rightMouseDown, location: page.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
    NSMenu.popUpContextMenu(menu, with: event, for: page)
}

/// Opens a menu from the run loop, does `meanwhile` on another thread and closes it.
@MainActor func open(_ name: String, _ menu: NSMenu, meanwhile: @escaping @Sendable () -> Void = { key(53) }, _ body: @escaping () -> Void) async {
    menu.delegate = delegate; target.chosen = nil
    say("\(name): size \(menu.size)")
    let frame = window.frame
    let area = CGRect(x: frame.minX, y: high - frame.maxY, width: frame.width, height: frame.height)
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.7) {
            say("  shown \(menuWindows())")
            capture(name, area)
            meanwhile()
        }
        RunLoop.main.perform(inModes: [.default]) {
            body()
            say("  returned, chosen \(target.chosen ?? "none"), modifiers \(NSEvent.modifierFlags.rawValue), pressed \(NSEvent.pressedMouseButtons)")
            done.resume()
        }
    }
    await pause(350)
    say("  a little later, chosen \(target.chosen ?? "none")")
}

Task { @MainActor in
    await pause(400)
    let visible = NSScreen.screens[0].visibleFrame
    window = NSWindow(contentRect: NSRect(x: 60, y: visible.minY + 8, width: 900, height: visible.height - 60), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    window.titlebarAppearsTransparent = true
    page = Page(frame: window.contentView!.bounds); window.contentView = page
    page.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: page))
    let button = NSRect(x: 40, y: 80, width: 120, height: 28), field = NSRect(x: 300, y: 200, width: 180, height: 24)
    let end = NSRect(x: 700, y: 80, width: 36, height: 36), low = NSRect(x: 40, y: page.bounds.height - 60, width: 120, height: 28)
    let round = NSRect(x: 800, y: page.bounds.height - 90, width: 52, height: 52)
    page.boxes = [(button, "Button"), (field, "Comfortable"), (end, ""), (low, "Low"), (round, "")]
    window.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true); window.makeFirstResponder(page)
    await pause(900)
    say("macOS \(ProcessInfo.processInfo.operatingSystemVersionString) window \(window.frame) visible \(visible) scale \(window.backingScaleFactor)")
    for name in ["light", "dark"] {
        app.appearance = NSAppearance(named: name == "light" ? .aqua : .darkAqua); await pause(300)
        var menu = full()
        await open("\(name)-context", menu) { atPoint(menu, NSPoint(x: 300, y: 300)) }
        menu = full(true)
        await open("\(name)-below", menu) { anchored(menu, button, pullsDown: true) }
        menu = values(3, 0)
        await open("\(name)-select-first", menu) { menu.minimumWidth = field.width; anchored(menu, field, pullsDown: false, chosen: 0) }
        if name == "light" {
            menu = values(3, 2)
            await open("select-third", menu) { menu.minimumWidth = field.width; anchored(menu, field, pullsDown: false, chosen: 2) }
            menu = values(3, -1)
            await open("select-none", menu) { menu.minimumWidth = field.width; anchored(menu, field, pullsDown: false) }
            menu = values(200, 120)
            await open("select-long", menu) { menu.minimumWidth = field.width; anchored(menu, field, pullsDown: false, chosen: 120) }
            menu = full()
            await open("end", menu) { let w = menu.size.width; anchored(menu, NSRect(x: end.maxX - w, y: end.minY, width: w, height: end.height), pullsDown: true) }
            menu = full()
            await open("low", menu) { anchored(menu, low, pullsDown: true) }
            menu = full()
            await open("above", menu) { let w = menu.size.width; anchored(menu, NSRect(x: round.maxX - w, y: round.minY, width: w, height: round.height), pullsDown: true, edge: .minY) }
            menu = full()
            await open("point-low", menu) { atPoint(menu, NSPoint(x: 400, y: page.bounds.height - 30)) }
            menu = full()
            await open("positioning", menu) { menu.popUp(positioning: nil, at: NSPoint(x: 40, y: 112), in: page) }
            // Chosen by key: what comes first, the action or the return.
            menu = full()
            await open("chosen-below", menu, meanwhile: { key(125); key(125); key(36) }) { anchored(menu, button, pullsDown: true) }
            menu = full()
            await open("chosen-context", menu, meanwhile: { key(125); key(36) }) { atPoint(menu, NSPoint(x: 300, y: 300)) }
            menu = values(3, 0)
            await open("chosen-select", menu, meanwhile: { key(125); key(36) }) { menu.minimumWidth = field.width; anchored(menu, field, pullsDown: false, chosen: 0) }
            // Closed by the app.
            menu = full()
            await open("cancelled", menu, meanwhile: { DispatchQueue.main.async { say("  cancel"); menu.cancelTracking() } }) { anchored(menu, button, pullsDown: true) }
        }
    }
    // AppKit's own buttons with the same menus, to see where it has them, and where a cell thinks its title is.
    app.appearance = NSAppearance(named: .aqua); await pause(300)
    page.boxes = []; page.needsDisplay = true
    for (name, chosen) in [("first", 0), ("third", 2)] {
        let pop = NSPopUpButton(frame: field, pullsDown: false)
        pop.menu = values(3, -1); pop.autoenablesItems = false; pop.selectItem(at: chosen); pop.sizeToFit(); pop.setFrameSize(NSSize(width: 180, height: pop.frame.height))
        page.addSubview(pop); await pause(200)
        say("real \(name): frame \(pop.frame) alignment \(pop.alignmentRect(forFrame: pop.frame)) title \(pop.cell!.titleRect(forBounds: pop.bounds)) minimum \(pop.menu!.minimumWidth)")
        capture("real-\(name)-closed", CGRect(x: window.frame.minX, y: high - window.frame.maxY, width: 900, height: window.frame.height))
        await open("real-\(name)", pop.menu!) { pop.performClick(nil) }
        pop.removeFromSuperview()
    }
    let pull = NSPopUpButton(frame: button, pullsDown: true)
    let own = full(); own.insertItem(item("Button"), at: 0); pull.menu = own; pull.autoenablesItems = false; pull.sizeToFit()
    page.addSubview(pull); await pause(200)
    say("real pull-down: frame \(pull.frame) alignment \(pull.alignmentRect(forFrame: pull.frame))")
    await open("real-pull", own) { pull.performClick(nil) }
    pull.removeFromSuperview()
    page.boxes = [(button, "Button"), (field, "Comfortable"), (end, ""), (low, "Low"), (round, "")]; page.needsDisplay = true
    for (name, style, bordered) in [("push", NSButton.BezelStyle.push, true), ("smallSquare", .smallSquare, true), ("toolbar", .toolbar, true), ("bare", .push, false)] {
        let cell = NSPopUpButtonCell(textCell: "", pullsDown: false); cell.bezelStyle = style; cell.isBordered = bordered; cell.menu = values(3, 0); cell.selectItem(at: 0); cell.font = .menuFont(ofSize: 13)
        say("cell \(name): title \(cell.titleRect(forBounds: NSRect(x: 0, y: 0, width: 180, height: 24)))")
        let menu = values(3, 0)
        await open("cell-\(name)", menu) {
            let c = NSPopUpButtonCell(textCell: "", pullsDown: false); c.bezelStyle = style; c.isBordered = bordered; c.altersStateOfSelectedItem = false; c.autoenablesItems = false; c.menu = menu; c.selectItem(at: 0); c.font = .menuFont(ofSize: 13)
            let view = NSView(frame: field); page.addSubview(view); c.attachPopUp(withFrame: view.bounds, in: view); c.performClick(withFrame: view.bounds, in: view); view.removeFromSuperview()
        }
    }
    let up = full()
    let middle = NSRect(x: 500, y: 400, width: 120, height: 28)
    await open("above-with-room", up) { anchored(up, middle, pullsDown: true, edge: .maxY) }

    // Real presses: what the view hears of a right click whose menu opens a turn later.
    app.appearance = NSAppearance(named: .aqua)
    let frame = window.frame
    func screen(_ p: NSPoint) -> CGPoint { CGPoint(x: frame.minX + p.x, y: high - frame.maxY + p.y) }
    let spot = NSPoint(x: 300, y: 330)
    for hold in [60, 900] {
        say("right click held \(hold) ms")
        let menu = full(); menu.delegate = delegate; target.chosen = nil
        page.onRight = { p in RunLoop.main.perform(inModes: [.default]) { atPoint(menu, p); say("  returned, chosen \(target.chosen ?? "none"), pressed \(NSEvent.pressedMouseButtons)") } }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                mouse(.mouseMoved, screen(spot), .left); usleep(200_000)
                mouse(.rightMouseDown, screen(spot), .right); usleep(UInt32(hold) * 1000)
                mouse(.rightMouseUp, screen(spot), .right); usleep(500_000)
                say("  after the release \(menuWindows())")
                key(53); usleep(400_000)
                mouse(.mouseMoved, screen(NSPoint(x: 310, y: 340)), .left); usleep(200_000)
                done.resume()
            }
        }
    }
    page.onRight = nil
    say("control-click")
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
        DispatchQueue.global().async {
            mouse(.leftMouseDown, screen(spot), .left, .maskControl); usleep(100_000)
            mouse(.leftMouseUp, screen(spot), .left, .maskControl); usleep(300_000)
            say("and Control let go before the button")
            mouse(.leftMouseDown, screen(spot), .left, .maskControl); usleep(100_000)
            mouse(.leftMouseUp, screen(spot), .left); usleep(300_000)
            done.resume()
        }
    }
    say("done"); exit(0)
}
app.run()
