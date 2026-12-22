// UIKit's own alert, action sheet and menu on an iPhone, for their shapes. A probe only.
import SwiftUI
import UIKit

func say(_ s: String) { print(s); fflush(stdout) }
@MainActor func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
@MainActor func walk(_ v: UIView, _ depth: Int = 0) {
    let f = v.convert(v.bounds, to: nil)
    let place = "x \(f.minX.rounded(.toNearestOrEven)) y \(f.minY) w \(f.width) h \(f.height) r \(v.layer.cornerRadius)"
    if let l = v as? UILabel { say("  \(String(repeating: " ", count: depth))label '\(l.text?.prefix(24) ?? "")' \(place) \(l.font.fontName) \(l.font.pointSize) align \(l.textAlignment.rawValue)") }
    else { say("  \(String(repeating: " ", count: depth))\(type(of: v)) \(place)") }
    if depth < 14 { for s in v.subviews where !s.isHidden { walk(s, depth + 1) } }
}
@MainActor func shot(_ name: String) async { say("SHOT \(name)"); await pause(1600) }

@MainActor func play(_ dark: Bool) async {
    let scene = UIApplication.shared.connectedScenes.first as! UIWindowScene
    let window = scene.windows.first!
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    let root = window.rootViewController!
    let mode = dark ? "dark" : "light"
    say("== \(mode) window \(window.bounds)")
    func alert(_ name: String, _ title: String, _ info: String, _ style: UIAlertController.Style, _ actions: [(String, UIAlertAction.Style)]) async {
        let a = UIAlertController(title: title, message: info, preferredStyle: style)
        for (t, s) in actions { a.addAction(UIAlertAction(title: t, style: s)) }
        root.present(a, animated: false); await pause(1200)
        say("== \(mode) \(name)")
        if !dark { walk(a.view) }
        await shot("ios-\(mode)-\(name)")
        a.dismiss(animated: false); await pause(700)
    }
    await alert("two", "Move 3 conversations to trash?", "They are deleted for good after 30 days.", .alert, [("Cancel", .cancel), ("Move to trash", .destructive)])
    await alert("plain", "Mark everything as read?", "All 128 unread messages in Inbox are marked as read.", .alert, [("Cancel", .cancel), ("Mark as read", .default)])
    await alert("three", "Delete a repeating event?", "“Stand-up” repeats every weekday.", .alert, [("Delete every event", .destructive), ("Delete only this one", .destructive), ("Cancel", .cancel)])
    let b = UIButton(type: .system); b.setTitle("Menu", for: .normal); b.frame = CGRect(x: 30, y: 200, width: 100, height: 44)
    b.menu = UIMenu(children: [
        UIMenu(options: .displayInline, children: [UIAction(title: "Reply", image: UIImage(systemName: "arrowshape.turn.up.left")) { _ in }, UIAction(title: "Forward", image: UIImage(systemName: "arrowshape.turn.up.right")) { _ in }]),
        UIMenu(options: .displayInline, children: [UIAction(title: "Sort by date", state: .on) { _ in }, UIAction(title: "Sort by sender") { _ in }, UIAction(title: "Not now", attributes: .disabled) { _ in }]),
        UIAction(title: "Move to trash", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in },
    ])
    b.showsMenuAsPrimaryAction = true
    root.view.addSubview(b)
    await pause(300); b.performPrimaryAction(); await pause(1300)
    say("== \(mode) menu")
    if !dark { for w in scene.windows { walk(w) } }
    await shot("ios-\(mode)-menu")
    b.contextMenuInteraction?.dismissMenu(); await pause(700); b.removeFromSuperview()
}

@main struct Probe: App {
    var body: some Scene {
        WindowGroup {
            List { ForEach(0..<20) { Text("Row \($0) with some words") } }
                .task { await pause(1500); await play(false); await play(true); say("DONE"); await pause(500); exit(0) }
        }
    }
}
