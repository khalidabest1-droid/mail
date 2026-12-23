// Where UIKit puts a menu and a popover near the edges, and what a menu opened from an invisible button does. A probe only.
import SwiftUI
import UIKit

func say(_ s: String) { print(s); fflush(stdout) }
@MainActor func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
// The script presses at this place of the screen, takes the picture and lets go somewhere else.
@MainActor func press(_ name: String, _ p: CGPoint, _ size: CGSize) async {
    say("PRESS \(name) \(p.x) \(p.y)")
    try? "\(p.x) \(p.y) \(size.width) \(size.height)".data(using: .utf8)!.write(to: documents.appendingPathComponent("press-\(name)"), options: .atomic)
    for _ in 0..<40 {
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

// Everything that can show itself as pressed and holds the text, from the inside out.
@MainActor func light(_ text: String, _ scene: UIWindowScene) {
    for w in scene.windows.reversed() {
        guard let l = find(w, text) else { continue }
        var v: UIView? = l
        while let x = v {
            let name = String(describing: type(of: x))
            let can = x.responds(to: NSSelectorFromString("setHighlighted:"))
            say("   \(name) \(x.convert(x.bounds, to: nil)) corner \(x.layer.cornerRadius) highlights \(can)")
            if can && !(x is UILabel) { x.setValue(true, forKey: "highlighted") }
            v = x.superview
        }
        w.layoutIfNeeded(); return
    }
    say("nothing says \(text)")
}
// Where the filled shapes under the text are, and in what color.
@MainActor func shapes(_ v: UIView, _ depth: Int = 0) {
    if let c = v.backgroundColor, c.cgColor.alpha > 0, v.bounds.width > 40, !v.isHidden { say("   shape \(type(of: v)) \(v.convert(v.bounds, to: nil)) corner \(v.layer.cornerRadius) \(c.resolvedColor(with: v.traitCollection))") }
    for s in v.subviews { shapes(s, depth + 1) }
}
@MainActor func shot(_ name: String) async {
    say("SHOT \(name)")
    for _ in 0..<100 {
        if FileManager.default.fileExists(atPath: documents.appendingPathComponent("done-\(name)").path) { return }
        await pause(100)
    }
    say("no picture of \(name)")
}
@MainActor func ask(_ name: String) async {
    try? "shot".data(using: .utf8)!.write(to: documents.appendingPathComponent("shot-\(name)"), options: .atomic); await shot(name)
}


final class Opener: UIButton {
    override func contextMenuInteraction(_ i: UIContextMenuInteraction, willDisplayMenuFor c: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(i, willDisplayMenuFor: c, animator: animator); say("   willDisplay")
    }
    override func contextMenuInteraction(_ i: UIContextMenuInteraction, willEndFor c: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(i, willEndFor: c, animator: animator); say("   willEnd, animator \(animator != nil)")
        animator?.addCompletion { say("   ended") }
    }
}
@MainActor func rects(_ v: UIView, _ names: [String]) {
    let n = String(describing: type(of: v))
    if names.contains(where: { n.contains($0) }) && v.bounds.width > 20 { say("   \(n) \(v.convert(v.bounds, to: nil)) corner \(v.layer.cornerRadius) \(v.layer.cornerCurve.rawValue)") }
    for s in v.subviews { rects(s, names) }
}
func entries(_ n: Int, _ done: @escaping (Int) -> Void = { _ in }) -> UIMenu {
    UIMenu(children: (0..<n).map { i in UIAction(title: "Entry number \(i)") { _ in done(i) } })
}
final class Card: UIViewController, UIPopoverPresentationControllerDelegate {
    override func viewDidLoad() {
        let l = UILabel(); l.text = "Labels"; l.font = .preferredFont(forTextStyle: .headline); l.frame = CGRect(x: 0, y: 0, width: 100, height: 22); view.addSubview(l)
        preferredContentSize = CGSize(width: 250, height: 300)
    }
    func adaptivePresentationStyle(for c: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }
}

@MainActor func play(_ dark: Bool) async {
    let scene = UIApplication.shared.connectedScenes.first as! UIWindowScene
    let window = scene.windows.first!
    let mode = dark ? "dark" : "light"
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    let root = window.rootViewController!, size = window.bounds.size
    say("window \(size) safe \(window.safeAreaInsets) margins \(root.view.layoutMargins)")
    func all() -> [UIWindow] { scene.windows }

    // Menus from an invisible button at the edges and in the corners.
    var places: [(String, CGRect)] = [
        ("top-right", CGRect(x: 340, y: 80, width: 36, height: 36)), ("top-left", CGRect(x: 8, y: 80, width: 36, height: 36)),
        ("bottom-right", CGRect(x: 340, y: 780, width: 36, height: 36)), ("bottom-left", CGRect(x: 8, y: 780, width: 36, height: 36)),
        ("middle", CGRect(x: 180, y: 400, width: 36, height: 36)), ("point", CGRect(x: 250, y: 300, width: 1, height: 1)), ("filter", CGRect(x: 253, y: 76, width: 36, height: 36)),
    ]
    if dark { places = [places[0]] }
    for (name, r) in places {
        let b = Opener(type: .custom); b.frame = r; b.menu = entries(5); b.showsMenuAsPrimaryAction = true; b.isAccessibilityElement = false
        root.view.addSubview(b); await pause(200)
        say("MENU \(name) \(r)"); b.performPrimaryAction(); await pause(1100)
        for w in all() { rects(w, ["ContextMenuListView"]) }
        if ["top-right", "bottom-right", "point"].contains(name) { await ask("ios-\(mode)-at-\(name)") }
        b.contextMenuInteraction?.dismissMenu(); await pause(700); b.removeFromSuperview()
    }
    if !dark {
        // A long one, one with a header, a check, an icon, a dot, a detail and a second menu.
        let b = Opener(type: .custom); b.frame = CGRect(x: 180, y: 400, width: 36, height: 36); b.menu = entries(30); b.showsMenuAsPrimaryAction = true
        root.view.addSubview(b); say("MENU long"); b.performPrimaryAction(); await pause(1100); for w in all() { rects(w, ["ContextMenuListView"]) }; await ask("ios-light-long-menu"); b.contextMenuInteraction?.dismissMenu(); await pause(700)
        let dot = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).image { c in UIColor.systemPurple.setFill(); c.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 12, height: 12)) }.withRenderingMode(.alwaysOriginal)
        b.menu = UIMenu(title: "https://example.com/a/long/address/that/does/not/fit/on/one/line/of/the/menu", children: [
            UIAction(title: "Checked", state: .on) { _ in }, UIAction(title: "Work", image: dot) { _ in }, UIAction(title: "Work, checked", image: dot, state: .on) { _ in },
            UIAction(title: "With a detail", subtitle: "alex@example.com") { _ in }, UIAction(title: "Not now", attributes: .disabled) { _ in },
            UIMenu(title: "More", image: UIImage(systemName: "ellipsis"), children: [UIAction(title: "Inner one") { _ in }, UIAction(title: "Inner two") { _ in }]),
            UIMenu(options: .displayInline, children: [UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in }]),
        ])
        say("MENU rich"); b.performPrimaryAction(); await pause(1100); for w in all() { rects(w, ["ContextMenuListView", "MenuCell"]) }; await ask("ios-light-rich-menu"); b.contextMenuInteraction?.dismissMenu(); await pause(700)
        // Two in one turn, and one removed while it is open.
        say("MENU twice"); b.performPrimaryAction(); b.performPrimaryAction(); await pause(900); say("   open windows \(all().count)"); b.contextMenuInteraction?.dismissMenu(); await pause(600)
        say("MENU removed"); b.performPrimaryAction(); await pause(900); b.removeFromSuperview(); await pause(900); for w in all() { rects(w, ["ContextMenuListView"]) }
    }

    // A popover that stays one on a phone.
    for (name, r, arrows) in [("popover-top", CGRect(x: 300, y: 80, width: 36, height: 36), UIPopoverArrowDirection.up), ("popover-none", CGRect(x: 300, y: 400, width: 36, height: 36), UIPopoverArrowDirection())] {
        let c = Card(); c.modalPresentationStyle = .popover; c.popoverPresentationController!.delegate = c
        c.popoverPresentationController!.sourceView = root.view; c.popoverPresentationController!.sourceRect = r; c.popoverPresentationController!.permittedArrowDirections = arrows
        root.present(c, animated: false); await pause(900)
        say("POPOVER \(name) content \(c.view.convert(c.view.bounds, to: nil)) safe \(c.view.safeAreaInsets) margins \(c.view.layoutMargins) corner \(c.view.layer.cornerRadius)")
        var v: UIView? = c.view; while let x = v { say("   \(type(of: x)) \(x.convert(x.bounds, to: nil)) corner \(x.layer.cornerRadius)"); v = x.superview }
        await ask("ios-\(mode)-\(name)"); c.dismiss(animated: false); await pause(600)
    }

    // An alert with an answer pressed, one taken away by the program, and one shown over another.
    let a = UIAlertController(title: "Mark everything as read?", message: "All 128 unread messages in Inbox are marked as read.", preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in say("   cancel ran") }); let yes = UIAlertAction(title: "Mark as read", style: .default) { _ in say("   yes ran") }; a.addAction(yes); a.preferredAction = yes
    root.present(a, animated: false); await pause(1000)
    light("Cancel", scene); await pause(500); await ask("ios-\(mode)-lit-cancel")
    light("Mark as read", scene); await pause(500); await ask("ios-\(mode)-lit-both")
    let other = UIAlertController(title: "Another", message: nil, preferredStyle: .alert); other.addAction(UIAlertAction(title: "OK", style: .default))
    say("ALERT over another"); a.present(other, animated: false); await pause(800); say("   on top \(root.presentedViewController === a) \(a.presentedViewController === other)")
    a.dismiss(animated: false); await pause(600); say("   after dismissing the first: other shown \(a.presentedViewController === other) first shown \(root.presentedViewController === a)")
    root.dismiss(animated: false); await pause(600); say("   after dismissing from the root: shown \(root.presentedViewController != nil)")
}

@main struct Probe: App {
    var body: some Scene {
        WindowGroup {
            List { ForEach(0..<20) { Text("Row \($0) with some words") } }
                .task { await pause(2500); await ask("ios-warm-up"); await play(false); await play(true); say("DONE"); await pause(500); exit(0) }
        }
    }
}
