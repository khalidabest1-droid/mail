// NSAlert as a sheet of a window like the app's: its size and shape, where its buttons and texts go, which keys
// they get, and what ends it. A probe only.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
let high = NSScreen.main!.frame.height
func top(_ r: NSRect) -> CGRect { CGRect(x: r.minX, y: high - r.maxY, width: r.width, height: r.height) }
func text(_ r: NSRect) -> String { "(\(Int(r.minX.rounded())),\(Int(r.minY.rounded())),\(Int(r.width.rounded())),\(Int(r.height.rounded())))" }
@MainActor func shot(_ name: String, _ r: CGRect) async {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-t", "png", "-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", "out/\(name).png"]
    try? p.run(); while p.isRunning { await pause(8) }
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down); e?.flags = flags; e?.post(tap: .cghidEventTap) }
}
final class Plain: NSView { override func draw(_ dirty: NSRect) { NSColor.textBackgroundColor.setFill(); dirty.fill() } }

@MainActor func walk(_ v: NSView, _ w: NSWindow, _ depth: Int = 0) {
    let f = v.convert(v.bounds, to: nil), y = w.frame.height - f.maxY
    let place = "x \(Int(f.minX.rounded())) y \(Int(y.rounded())) w \(Int(f.width.rounded())) h \(Int(f.height.rounded()))"
    if let b = v as? NSButton {
        print("      button '\(b.title)' \(place) key \(b.keyEquivalent.debugDescription) mods \(b.keyEquivalentModifierMask.rawValue) destructive \(b.hasDestructiveAction) bezel \(b.bezelStyle.rawValue) size \(b.controlSize.rawValue) font \(b.font?.pointSize ?? 0)")
    } else if let t = v as? NSTextField {
        print("      text '\(t.stringValue.prefix(30))' \(place) font \(t.font?.fontName ?? "") \(t.font?.pointSize ?? 0) align \(t.alignment.rawValue)")
    } else if let i = v as? NSImageView {
        print("      image \(place) \(type(of: i))")
    } else if v.subviews.isEmpty == false || depth < 2 { }
    for s in v.subviews where !s.isHidden { walk(s, w, depth + 1) }
}

struct Case { let name, title, info: String; let buttons: [(String, Bool)]; var style = NSAlert.Style.warning; var accessory = false }
let long = "Everything this account has on this device is deleted, its messages, folders, contacts and calendars. "
    + "What is on the server stays there. Drafts that were never sent and messages that wait to be sent are only on this device, so they are lost.\n\n"
    + "You can add the account again at any time, and its mail is then downloaded again, which can take a while for a large mailbox."
let cases = [
    Case(name: "two", title: "Move 3 conversations to trash?", info: "They are deleted for good after 30 days.", buttons: [("Move to trash", true), ("Cancel", false)]),
    Case(name: "plain", title: "Mark everything as read?", info: "All 128 unread messages in Inbox are marked as read.", buttons: [("Mark as read", false), ("Cancel", false)]),
    Case(name: "three", title: "Delete a repeating event?", info: "“Stand-up” repeats every weekday.", buttons: [("Delete every event", true), ("Delete only this one", true), ("Cancel", false)]),
    Case(name: "long", title: "Remove this account?", info: long, buttons: [("Remove account", true), ("Cancel", false)]),
    Case(name: "labels", title: "Open this link?", info: "The text says example.com, and the link goes to a different site.", buttons: [("Open tracking.example-newsletter.com anyway", false), ("Open example.com", false), ("Cancel", false)]),
    Case(name: "export", title: "Remove this account?", info: long, buttons: [("Remove account", true), ("Cancel", false)], accessory: true),
    Case(name: "critical", title: "Move 3 conversations to trash?", info: "They are deleted for good after 30 days.", buttons: [("Move to trash", true), ("Cancel", false)], style: .critical),
]
@MainActor func make(_ c: Case) -> NSAlert {
    let a = NSAlert()
    a.alertStyle = c.style; a.messageText = c.title; a.informativeText = c.info
    for (title, destroys) in c.buttons { a.addButton(withTitle: title).hasDestructiveAction = destroys }
    if c.accessory {
        let b = NSButton(title: "Export mail…", target: nil, action: nil); b.sizeToFit()
        let s = NSTextField(wrappingLabelWithString: "Saved 1,204 messages to Downloads."); s.font = .systemFont(ofSize: NSFont.smallSystemFontSize); s.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [b, s]); stack.orientation = .vertical; stack.alignment = .centerX; stack.spacing = 6
        stack.frame = NSRect(origin: .zero, size: NSSize(width: 228, height: stack.fittingSize.height))
        a.accessoryView = stack
    }
    return a
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.applicationIconImage = NSImage(size: NSSize(width: 512, height: 512), flipped: false) { r in
    NSColor.systemTeal.setFill(); NSBezierPath(roundedRect: r.insetBy(dx: 50, dy: 50), xRadius: 90, yRadius: 90).fill(); return true
}
Task { @MainActor in
    await pause(400)
    for dark in [false, true] {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let mode = dark ? "dark" : "light"
        let host = NSWindow(contentRect: NSRect(x: 60, y: high - 640, width: 860, height: 560), styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false; host.titlebarAppearsTransparent = true; host.titleVisibility = .hidden
        host.contentView = Plain(frame: NSRect(x: 0, y: 0, width: 860, height: 560))
        host.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        await pause(700)
        for c in cases {
            let a = make(c)
            a.beginSheetModal(for: host) { print("    ended with \($0.rawValue)") }
            await pause(900)
            print("== \(mode) \(c.name): host \(text(top(host.frame))) alert \(text(top(a.window.frame))) key window \(NSApp.keyWindow === a.window) default cell \(a.window.defaultButtonCell?.title ?? "none")")
            if !dark { walk(a.window.contentView!, a.window) }
            await shot("alert-\(mode)-\(c.name)", top(a.window.frame).insetBy(dx: -24, dy: -24))
            // Return on the plain and the destructive one, Escape on those with a Cancel, and an end that the app asks for.
            switch c.name {
            case "two", "plain", "critical": key(36); await pause(700); if a.window.isVisible { print("    Return did nothing"); key(53); await pause(700) }
            case "three", "labels": key(53); await pause(700)
            default: host.endSheet(a.window, returnCode: .stop); await pause(600)
            }
            if a.window.isVisible { print("    still open"); host.endSheet(a.window); await pause(500) }
        }
        if !dark {
            // Keys of the parent window while the alert is open, and quitting.
            let a = make(cases[0]); a.beginSheetModal(for: host) { print("    ended with \($0.rawValue)") }
            await pause(800)
            print("== asks to quit with an alert open, prevents \(a.window.preventsApplicationTerminationWhenModal)")
            NSApp.terminate(nil); await pause(500)
            print("    still running")
            // A second one while the first is open waits for it.
            let b = make(cases[1]); b.beginSheetModal(for: host) { print("    second ended with \($0.rawValue)") }
            await pause(600); print("    second visible \(b.window.isVisible)")
            key(53); await pause(1200); print("    after the first, second visible \(b.window.isVisible)")
            key(53); await pause(900)
            // Escape on a Cancel in another language, with and without the key set by hand.
            for byHand in [false, true] {
                let c = NSAlert(); c.messageText = "¿Eliminar?"; c.informativeText = "No se puede deshacer."
                c.addButton(withTitle: "Eliminar").hasDestructiveAction = true
                let no = c.addButton(withTitle: "Cancelar"); if byHand { no.keyEquivalent = "\u{1b}" }
                c.beginSheetModal(for: host) { print("    ended with \($0.rawValue)") }
                await pause(700); print("== Cancelar, by hand \(byHand): keys \(c.buttons.map { $0.keyEquivalent.debugDescription })")
                key(53); await pause(700)
                if c.window.isVisible { print("    Escape did nothing"); host.endSheet(c.window); await pause(500) }
            }
            // The window goes while its alert is open.
            let g = make(cases[0]); g.beginSheetModal(for: host) { print("    ended with \($0.rawValue)") }
            await pause(700); print("== the window is ordered out"); host.orderOut(nil); await pause(700)
            print("    alert visible \(g.window.isVisible)"); host.makeKeyAndOrderFront(nil); await pause(600)
            print("    back, alert visible \(g.window.isVisible) attached \(host.attachedSheet === g.window)"); host.endSheet(g.window); await pause(500)
        }
        host.orderOut(nil)
    }
    print("done"); fflush(stdout); exit(0)
}
app.run()
