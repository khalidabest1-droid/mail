// The edge AppKit draws where a list goes on under the toolbar, and at the list's end. A probe only.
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

final class Rows: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { 40 }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { 60 }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 60))
        // A block of plain color shows how far the edge covers what is under it.
        let block = NSView(frame: NSRect(x: 10, y: 0, width: 60, height: 60)); block.wantsLayer = true
        block.layer!.backgroundColor = (row % 2 == 0 ? NSColor.systemRed : NSColor.systemBlue).cgColor
        cell.addSubview(block)
        let words = NSTextField(labelWithString: "Row \(row) with some words in it"); words.frame = NSRect(x: 84, y: 22, width: 200, height: 18)
        cell.addSubview(words)
        return cell
    }
}
let rows = Rows()
final class Bar: NSObject, NSToolbarDelegate {
    static let act = NSToolbarItem.Identifier("act")
    func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { [Self.act, .flexibleSpace, .sidebarTrackingSeparator] }
    func toolbarDefaultItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator, .flexibleSpace, Self.act] }
    func toolbar(_ t: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: id)
        item.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: "New"); item.isBordered = true
        item.target = self; item.action = #selector(nothing(_:))
        return item
    }
    @objc func nothing(_ sender: Any?) {}
}
let bar = Bar()

let app = NSApplication.shared
app.setActivationPolicy(.regular)
Task { @MainActor in
    await pause(400)
    for dark in [false, true] {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        for (kind, titled, items) in [("title", true, true), ("notitle", false, true), ("empty", false, false)] {
            let side = NSViewController(); side.view = NSView(frame: NSRect(x: 0, y: 0, width: 180, height: 420))
            let table = NSTableView(); table.headerView = nil; table.style = .plain; table.intercellSpacing = .zero
            let column = NSTableColumn(identifier: .init("c")); column.width = 420; table.addTableColumn(column)
            table.dataSource = rows; table.delegate = rows
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 440, height: 420)); scroll.documentView = table; scroll.hasVerticalScroller = true
            let page = NSViewController(); page.view = scroll
            let split = NSSplitViewController()
            split.addSplitViewItem(NSSplitViewItem(sidebarWithViewController: side)); split.addSplitViewItem(NSSplitViewItem(viewController: page))
            side.view.widthAnchor.constraint(equalToConstant: 180).isActive = true
            let w = NSWindow(contentRect: NSRect(x: 100, y: high - 520, width: 620, height: 420), styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Inbox"; w.subtitle = titled ? "3 unread" : ""; w.titleVisibility = titled ? .visible : .hidden
            w.isReleasedWhenClosed = false; w.contentViewController = split; w.setContentSize(NSSize(width: 620, height: 420))
            let toolbar = NSToolbar(identifier: "edge-\(kind)-\(dark)"); toolbar.displayMode = .iconOnly
            if items { toolbar.delegate = bar }
            w.toolbar = toolbar; w.toolbarStyle = .unified
            w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
            await pause(900)
            let mode = "\(kind)-\(dark ? "dark" : "light")"
            print("\(mode) window \(top(w.frame)) scroll \(scroll.frame) insets \(scroll.contentInsets) clip \(scroll.contentView.bounds)")
            await shot("edge-\(mode)-0-top", top(w.frame))
            let start = scroll.contentView.bounds.origin.y
            for (name, y) in [("1-by-8", start + 8), ("2-by-100", start + 100), ("3-end", table.frame.height - scroll.contentView.bounds.height)] {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: y)); scroll.reflectScrolledClipView(scroll.contentView)
                await pause(900)
                print("\(mode) \(name) clip \(scroll.contentView.bounds)")
                await shot("edge-\(mode)-\(name)", top(w.frame))
            }
            w.orderOut(nil)
        }
    }
    print("done"); fflush(stdout); exit(0)
}
app.run()
