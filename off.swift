// AppKit's controls while they are off, and a window behind a sheet and behind an alert. A probe only.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
let high = NSScreen.main!.frame.height
func top(_ r: NSRect) -> CGRect { CGRect(x: r.minX, y: high - r.maxY, width: r.width, height: r.height) }
@MainActor func shot(_ name: String, _ r: CGRect) async {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-t", "png", "-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", "out/\(name).png"]
    try? p.run(); while p.isRunning { await pause(8) }
}
final class Nothing: NSObject { @objc func nothing(_ sender: Any?) {} }
let nothing = Nothing()
@MainActor func button(_ title: String, _ key: String, _ destructive: Bool) -> NSButton {
    let b = NSButton(title: title, target: nothing, action: #selector(Nothing.nothing(_:)))
    b.keyEquivalent = key; b.hasDestructiveAction = destructive
    return b
}
final class Plain: NSView {
    override func draw(_ dirty: NSRect) { NSColor.textBackgroundColor.setFill(); dirty.fill() }
}

@MainActor func controls(_ on: Bool) -> [[NSControl]] {
    let check = NSButton(checkboxWithTitle: "Check", target: nothing, action: #selector(Nothing.nothing(_:)))
    let checked = NSButton(checkboxWithTitle: "Checked", target: nothing, action: #selector(Nothing.nothing(_:)))
    checked.state = .on
    let radio = NSButton(radioButtonWithTitle: "Radio", target: nil, action: nil)
    let chosen = NSButton(radioButtonWithTitle: "Chosen", target: nothing, action: #selector(Nothing.nothing(_:)))
    chosen.state = .on
    let off = NSSwitch(), onSwitch = NSSwitch()
    onSwitch.state = .on
    let pop = NSPopUpButton(frame: .zero, pullsDown: false); pop.addItems(withTitles: ["One", "Two"])
    let field = NSTextField(string: "Text field"), empty = NSTextField(string: "")
    empty.placeholderString = "Placeholder"
    let segments = NSSegmentedControl(labels: ["Day", "Week", "Month"], trackingMode: .selectOne, target: nil, action: nil)
    segments.selectedSegment = 1
    let slider = NSSlider(value: 0.4, minValue: 0, maxValue: 1, target: nil, action: nil)
    let rows: [[NSControl]] = [
        [button("Default", "\r", false), button("Plain", "", false), button("Delete", "", true)],
        [check, checked, radio, chosen, off, onSwitch],
        [pop, field, empty, segments, slider],
    ]
    for c in rows.joined() { c.isEnabled = on; c.sizeToFit() }
    for c in [field, empty, slider] { c.setFrameSize(NSSize(width: 120, height: c.frame.height)) }
    return rows
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
Task { @MainActor in
    await pause(400)
    // How wide a button's words are in each weight, to tell the one AppKit draws.
    for word in ["Default", "Plain", "Delete"] {
        for (name, weight) in [("regular", NSFont.Weight.regular), ("medium", .medium), ("semibold", .semibold)] {
            let font = NSFont.systemFont(ofSize: 13, weight: weight)
            print("width \(word) \(name) \((word as NSString).size(withAttributes: [.font: font]).width)")
        }
        let b = button(word, "", false)
        print("font of \(word) \(b.font.map { "\($0.fontName) \($0.pointSize)" } ?? "none") cell \(b.cell!.titleRect(forBounds: b.bounds)) needs \(b.attributedTitle.size())")
    }
    for dark in [false, true] {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let mode = dark ? "dark" : "light"
        let w = NSWindow(contentRect: NSRect(x: 100, y: high - 440, width: 700, height: 360), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Off"; w.isReleasedWhenClosed = false
        let ground = Plain(frame: w.contentView!.bounds); w.contentView!.addSubview(ground)
        var y: CGFloat = 310
        for on in [true, false] {
            for row in controls(on) {
                var x: CGFloat = 20
                for c in row {
                    c.setFrameOrigin(NSPoint(x: x, y: y)); ground.addSubview(c)
                    print("\(mode) on \(on) \(type(of: c)) \(c.frame)")
                    x = c.frame.maxX + 20
                }
                y -= 52
            }
        }
        w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); w.makeFirstResponder(nil)
        await pause(900)
        await shot("off-\(mode)", top(w.frame))
        w.orderOut(nil)

        // A window as the app's is: AppKit's sidebar, the content, and a toolbar.
        let side = NSViewController(); side.view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 420))
        let page = NSViewController(); page.view = Plain(frame: NSRect(x: 0, y: 0, width: 560, height: 420))
        let split = NSSplitViewController()
        split.addSplitViewItem(NSSplitViewItem(sidebarWithViewController: side)); split.addSplitViewItem(NSSplitViewItem(viewController: page))
        side.view.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let host = NSWindow(contentRect: NSRect(x: 100, y: high - 560, width: 760, height: 460), styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        host.title = "Behind"; host.isReleasedWhenClosed = false; host.contentViewController = split
        host.setContentSize(NSSize(width: 760, height: 460))
        let label = NSTextField(labelWithString: "Text on the page"); label.frame = NSRect(x: 40, y: 60, width: 200, height: 20); page.view.addSubview(label)
        let main = button("Default", "\r", false); main.sizeToFit(); main.setFrameOrigin(NSPoint(x: 40, y: 20)); page.view.addSubview(main)
        let bar = NSToolbar(identifier: "bar-\(mode)"); host.toolbar = bar; host.toolbarStyle = .unified
        host.makeKeyAndOrderFront(nil)
        await pause(1000)
        let area = top(host.frame).insetBy(dx: -30, dy: -30)
        await shot("sheet-\(mode)-0-before", area)

        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 180), styleMask: [.titled], backing: .buffered, defer: false)
        let ok = button("Connect", "\r", false); ok.sizeToFit(); ok.setFrameOrigin(NSPoint(x: 230, y: 20)); ok.isEnabled = false; sheet.contentView!.addSubview(ok)
        let cancel = button("Cancel", "\u{1b}", false); cancel.sizeToFit(); cancel.setFrameOrigin(NSPoint(x: 140, y: 20)); sheet.contentView!.addSubview(cancel)
        host.beginSheet(sheet) { _ in }
        await pause(1200)
        print("\(mode) host \(top(host.frame)) sheet \(top(sheet.frame)) alpha \(host.alphaValue)")
        await shot("sheet-\(mode)-1-sheet", area)
        host.endSheet(sheet); await pause(900)

        let alert = NSAlert(); alert.messageText = "Delete this folder?"; alert.informativeText = "The messages in it are deleted too."
        alert.addButton(withTitle: "Delete"); alert.addButton(withTitle: "Cancel")
        alert.buttons[0].hasDestructiveAction = true
        alert.beginSheetModal(for: host) { _ in }
        await pause(1200)
        print("\(mode) alert \(top(alert.window.frame))")
        await shot("sheet-\(mode)-2-alert", area)
        host.endSheet(alert.window); await pause(700)
        host.orderOut(nil)
    }
    print("done"); fflush(stdout); exit(0)
}
app.run()
