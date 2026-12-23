// What UIKit draws under a finger, in a menu, an alert, a switch and buttons. A probe only.
import SwiftUI
import UIKit

func say(_ s: String) { print(s); fflush(stdout) }
@MainActor func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
// The script presses at this place of the screen, takes the picture and lets go somewhere else.
@MainActor func press(_ name: String, _ p: CGPoint, _ size: CGSize) async {
    say("PRESS \(name) \(p.x) \(p.y)")
    try? "\(p.x) \(p.y) \(size.width) \(size.height)".data(using: .utf8)!.write(to: documents.appendingPathComponent("press-\(name)"), options: .atomic)
    for _ in 0..<300 {
        if FileManager.default.fileExists(atPath: documents.appendingPathComponent("done-\(name)").path) { return }
        await pause(100)
    }
    say("no picture of \(name)")
}
func find(_ v: UIView, _ text: String) -> UIView? {
    if let l = v as? UILabel, l.text == text { return l }
    for s in v.subviews.reversed() { if let f = find(s, text) { return f } }
    return nil
}

final class Watcher: UIGestureRecognizer {
    override func touchesBegan(_ t: Set<UITouch>, with e: UIEvent) { say("touch at \(t.first!.location(in: nil))"); state = .failed }
}

@MainActor func play(_ dark: Bool) async {
    let scene = UIApplication.shared.connectedScenes.first as! UIWindowScene
    let window = scene.windows.first!
    let mode = dark ? "dark" : "light"
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    let root = window.rootViewController!, size = window.bounds.size
    func middle(_ text: String) -> CGPoint? {
        for w in scene.windows.reversed() { if let l = find(w, text) { return l.convert(CGPoint(x: l.bounds.midX, y: l.bounds.midY), to: nil) } }
        return nil
    }
    let page = UIView(frame: root.view.bounds); page.backgroundColor = .systemBackground; root.view.addSubview(page)
    if !dark { page.addGestureRecognizer(Watcher()) }
    var y: CGFloat = 80
    func put(_ v: UIView) { v.sizeToFit(); v.frame.origin = CGPoint(x: 40, y: y); y += v.frame.height + 30; page.addSubview(v); v.layoutIfNeeded() }
    let off = UISwitch(), on = UISwitch(); on.isOn = true; put(off); put(on)
    var g = UIButton.Configuration.gray(); g.title = "Gray"; g.buttonSize = .medium; let gray = UIButton(configuration: g); put(gray)
    var f = UIButton.Configuration.filled(); f.title = "Filled"; f.buttonSize = .medium; let filled = UIButton(configuration: f); put(filled)
    await pause(600)
    for (name, v) in [("switch-off", off as UIView), ("switch-on", on), ("gray", gray), ("filled", filled)] { await press("ios-\(mode)-press-\(name)", v.center, size); await pause(500) }
    page.removeFromSuperview()

    let a = UIAlertController(title: "Mark everything as read?", message: "All 128 unread messages in Inbox are marked as read.", preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "Cancel", style: .cancel)); a.addAction(UIAlertAction(title: "Mark as read", style: .default))
    root.present(a, animated: false); await pause(1000)
    if let p = middle("Cancel") { await press("ios-\(mode)-press-alert", p, size) } else { say("no Cancel") }
    await pause(400); if root.presentedViewController != nil { a.dismiss(animated: false) }; await pause(600)

    let b = UIButton(type: .system); b.setTitle("Menu", for: .normal); b.frame = CGRect(x: 30, y: 200, width: 100, height: 44)
    b.menu = UIMenu(children: [
        UIAction(title: "Rename") { _ in }, UIAction(title: "Edit name and color") { _ in }, UIAction(title: "Archive", image: UIImage(systemName: "archivebox")) { _ in },
        UIMenu(options: .displayInline, children: [UIAction(title: "Reply", image: UIImage(systemName: "arrowshape.turn.up.left")) { _ in }, UIAction(title: "Delete label", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in }]),
    ]); b.showsMenuAsPrimaryAction = true
    root.view.addSubview(b); await pause(300)
    for (name, text) in [("menu-first", "Rename"), ("menu-middle", "Edit name and color"), ("menu-last", "Delete label")] {
        b.performPrimaryAction(); await pause(1200)
        if let p = middle(text) { await press("ios-\(mode)-press-\(name)", p, size) } else { say("no \(text)") }
        await pause(400); b.contextMenuInteraction?.dismissMenu(); await pause(700)
    }
    b.removeFromSuperview()
}

@main struct Probe: App {
    var body: some Scene {
        WindowGroup {
            List { ForEach(0..<20) { Text("Row \($0) with some words") } }
                .task { await pause(2500); await play(false); await play(true); say("DONE"); await pause(500); exit(0) }
        }
    }
}
