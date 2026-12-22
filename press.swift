// A menu that opens as the button goes down: press, drag to an item and let go. A probe only.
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
    var onLeft: ((NSEvent) -> Void)?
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
    override func mouseDown(with e: NSEvent) { note("mouseDown", e); onLeft?(e) }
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
    let button = NSRect(x: 40, y: 80, width: 120, height: 28), field = NSRect(x: 300, y: 200, width: 180, height: 24)
    page.boxes = [(button, "Button"), (field, "Comfortable")]
    window.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true); window.makeFirstResponder(page)
    await pause(900)
    say("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
    let frame = window.frame
    func screen(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: frame.minX + x, y: high - frame.maxY + y) }
    /// Press at `from`, wait, move to `to` in steps, wait and let go.
    func press(_ name: String, _ from: CGPoint, _ to: CGPoint, hold: UInt32, menu: NSMenu, _ body: @escaping () -> Void) async {
        say("\(name)")
        menu.delegate = delegate; target.chosen = nil
        page.onLeft = { e in
            RunLoop.main.perform(inModes: [.default]) {
                let up = NSEvent.mouseEvent(with: .leftMouseUp, location: e.locationInWindow, modifierFlags: e.modifierFlags, timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: e.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
                page.mouseUp(with: up)
                body()
                say("  returned, chosen \(target.chosen ?? "none"), pressed \(NSEvent.pressedMouseButtons)")
            }
        }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                mouse(.mouseMoved, from, .left); usleep(200_000)
                mouse(.leftMouseDown, from, .left); usleep(hold)
                if from != to {
                    for i in 1...10 { mouse(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * CGFloat(i) / 10, y: from.y + (to.y - from.y) * CGFloat(i) / 10), .left) }
                    usleep(250_000); capture(name, CGRect(x: frame.minX, y: high - frame.maxY, width: 900, height: 420))
                }
                mouse(.leftMouseUp, to, .left); usleep(500_000)
                say("  after the release \(menuWindows())")
                key(53); usleep(500_000)
                done.resume()
            }
        }
        page.onLeft = nil
    }
    let at = screen(field.minX + 40, field.midY), on = screen(button.midX, button.midY)
    var menu = values(3, 0)
    await press("list-drag", at, CGPoint(x: at.x, y: at.y + 48), hold: 500_000, menu: menu) { [menu] in menu.minimumWidth = field.width; anchored(menu, field, pullsDown: false, chosen: 0) }
    menu = values(3, 0)
    await press("list-click", at, at, hold: 70_000, menu: menu) { [menu] in menu.minimumWidth = field.width; anchored(menu, field, pullsDown: false, chosen: 0) }
    menu = values(3, 0)
    await press("list-long-press", at, at, hold: 900_000, menu: menu) { [menu] in menu.minimumWidth = field.width; anchored(menu, field, pullsDown: false, chosen: 0) }
    menu = full()
    await press("menu-drag", on, CGPoint(x: on.x, y: on.y + 56), hold: 500_000, menu: menu) { [menu] in anchored(menu, button, pullsDown: true) }
    menu = full()
    await press("menu-click", on, on, hold: 70_000, menu: menu) { [menu] in anchored(menu, button, pullsDown: true) }
    menu = full()
    await press("menu-long-press", on, on, hold: 900_000, menu: menu) { [menu] in anchored(menu, button, pullsDown: true) }
    say("done"); exit(0)
}
app.run()
