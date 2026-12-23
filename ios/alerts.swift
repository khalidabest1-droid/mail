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
let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
// The script takes the picture once "shot-NAME" is there and answers with "done-NAME".
@MainActor func shot(_ name: String) async {
    say("SHOT \(name)")
    try? Data().write(to: documents.appendingPathComponent("shot-\(name)"))
    for _ in 0..<500 {
        if FileManager.default.fileExists(atPath: documents.appendingPathComponent("done-\(name)").path) { return }
        await pause(100)
    }
    say("no picture of \(name)")
}

// UIKit's controls at their own sizes, one under the other.
@MainActor func controls(_ root: UIViewController, _ mode: String) async {
    let page = UIView(frame: root.view.bounds); page.backgroundColor = .systemBackground
    root.view.addSubview(page)
    var x: CGFloat = 16, y: CGFloat = 64, row: CGFloat = 0
    func put(_ name: String, _ v: UIView, _ width: CGFloat? = nil) {
        v.sizeToFit()
        let own = v.intrinsicContentSize
        let size = CGSize(width: width ?? max(own.width, v.bounds.width), height: max(own.height, v.bounds.height))
        if x + size.width > page.bounds.width - 10 { x = 16; y += row + 10; row = 0 }
        v.frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
        page.addSubview(v); v.layoutIfNeeded()
        say("control \(mode) \(name): own \(own.width)x\(own.height) placed \(v.frame)")
        x += size.width + 10; row = max(row, size.height)
    }
    func line() { x = 16; y += row + 10; row = 0 }
    let on = UISwitch(); on.isOn = true; put("switch on", on)
    let off = UISwitch(); put("switch off", off)
    let dim = UISwitch(); dim.isOn = true; dim.isEnabled = false; put("switch on, disabled", dim)
    let dimOff = UISwitch(); dimOff.isEnabled = false; put("switch off, disabled", dimOff); line()
    let sizes: [(String, UIButton.Configuration.Size)] = [("mini", .mini), ("small", .small), ("medium", .medium), ("large", .large)]
    let kinds: [(String, UIButton.Configuration)] = [("filled", .filled()), ("gray", .gray()), ("plain", .plain())]
    for (kind, base) in kinds {
        for (size, value) in sizes {
            var c = base; c.buttonSize = value; c.title = size
            put("button \(kind) \(size)", UIButton(configuration: c))
        }
        line()
    }
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
        for (kind, base) in [("glass", UIButton.Configuration.glass()), ("prominentGlass", .prominentGlass())] {
            for (size, value) in sizes {
                var c = base; c.buttonSize = value; c.title = size
                put("button \(kind) \(size)", UIButton(configuration: c))
            }
            line()
        }
    }
    #endif
    for (size, value) in sizes {
        var c = UIButton.Configuration.plain(); c.buttonSize = value; c.image = UIImage(systemName: "pencil")
        put("icon button plain \(size)", UIButton(configuration: c))
    }
    line()
    let field = UITextField(); field.borderStyle = .roundedRect; field.placeholder = "name@example.com"; put("text field", field, 200)
    let segments = UISegmentedControl(items: ["Month", "Agenda"]); segments.selectedSegmentIndex = 0; put("segments", segments); line()
    var popUp = UIButton.Configuration.gray(); popUp.title = "x"
    let pop = UIButton(configuration: popUp); pop.showsMenuAsPrimaryAction = true; pop.changesSelectionAsPrimaryAction = true
    pop.menu = UIMenu(children: [UIAction(title: "Follow app theme", state: .on) { _ in }, UIAction(title: "Light") { _ in }]); put("pop-up button gray", pop)
    let plainPop = UIButton(configuration: .plain()); plainPop.showsMenuAsPrimaryAction = true; plainPop.changesSelectionAsPrimaryAction = true
    plainPop.menu = UIMenu(children: [UIAction(title: "Follow app theme", state: .on) { _ in }, UIAction(title: "Light") { _ in }]); put("pop-up button plain", plainPop); line()
    put("stepper", UIStepper())
    let date = UIDatePicker(); date.preferredDatePickerStyle = .compact; put("compact date", date); line()
    let search = UISearchBar(); search.placeholder = "Search"; put("search bar", search, page.bounds.width - 32); line()
    await pause(700)
    if mode == "light" { walk(page) }
    await shot("ios-\(mode)-controls")
    page.removeFromSuperview()
}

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
        if name.hasPrefix("preferred") { a.preferredAction = a.actions.last }
        root.present(a, animated: false); await pause(1200)
        say("== \(mode) \(name)")
        if !dark { walk(a.view) }
        await shot("ios-\(mode)-\(name)")
        a.dismiss(animated: false); await pause(700)
    }
    await alert("two", "Move 3 conversations to trash?", "They are deleted for good after 30 days.", .alert, [("Cancel", .cancel), ("Move to trash", .destructive)])
    await alert("plain", "Mark everything as read?", "All 128 unread messages in Inbox are marked as read.", .alert, [("Cancel", .cancel), ("Mark as read", .default)])
    await alert("preferred", "Mark everything as read?", "All 128 unread messages in Inbox are marked as read.", .alert, [("Cancel", .cancel), ("Mark as read", .default)])
    await alert("three", "Delete a repeating event?", "“Stand-up” repeats every weekday.", .alert, [("Delete every event", .destructive), ("Delete only this one", .destructive), ("Cancel", .cancel)])
    await alert("long", "About sending later", String(repeating: "The message waits in Outbox until its time. ", count: 8), .alert, [("OK", .default)])
    await controls(root, mode)
    await menu("menu", UIMenu(children: [
        UIMenu(options: .displayInline, children: [UIAction(title: "Reply", image: UIImage(systemName: "arrowshape.turn.up.left")) { _ in }, UIAction(title: "Forward", image: UIImage(systemName: "arrowshape.turn.up.right")) { _ in }]),
        UIMenu(options: .displayInline, children: [UIAction(title: "Sort by date", state: .on) { _ in }, UIAction(title: "Sort by sender") { _ in }, UIAction(title: "Not now", attributes: .disabled) { _ in }]),
        UIAction(title: "Move to trash", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in },
    ]))
    await menu("words", UIMenu(children: [
        UIAction(title: "Rename") { _ in }, UIAction(title: "Edit name and color") { _ in },
        UIMenu(title: "Show in sidebar", children: [UIAction(title: "Always", state: .on) { _ in }, UIAction(title: "Never") { _ in }]),
        UIMenu(options: .displayInline, children: [UIAction(title: "Delete label", attributes: .destructive) { _ in }]),
    ]))
    await menu("titled", UIMenu(title: "Sort by", children: [
        UIAction(title: "Date", state: .on) { _ in }, UIAction(title: "Sender") { _ in }, UIAction(title: "Subject") { _ in },
    ]))

    @MainActor func menu(_ name: String, _ entries: UIMenu) async {
        let b = UIButton(type: .system); b.setTitle("Menu", for: .normal); b.frame = CGRect(x: 30, y: 200, width: 100, height: 44)
        b.menu = entries
        b.showsMenuAsPrimaryAction = true
        root.view.addSubview(b)
        await pause(300); b.performPrimaryAction(); await pause(1300)
        say("== \(mode) \(name)")
        if !dark { for w in scene.windows { walk(w) } }
        await shot("ios-\(mode)-\(name)")
        b.contextMenuInteraction?.dismissMenu(); await pause(700); b.removeFromSuperview()
    }
}

@MainActor func words() {
    let styles: [(String, UIFont.TextStyle)] = [("largeTitle", .largeTitle), ("title1", .title1), ("title2", .title2), ("title3", .title3), ("headline", .headline), ("body", .body),
        ("callout", .callout), ("subheadline", .subheadline), ("footnote", .footnote), ("caption1", .caption1), ("caption2", .caption2)]
    for (name, style) in styles { let f = UIFont.preferredFont(forTextStyle: style); say("text \(name) \(f.pointSize) \(f.fontName) line \(f.lineHeight)") }
    let colors: [(String, UIColor)] = [("label", .label), ("secondaryLabel", .secondaryLabel), ("tertiaryLabel", .tertiaryLabel), ("placeholder", .placeholderText), ("separator", .separator),
        ("red", .systemRed), ("blue", .systemBlue), ("green", .systemGreen), ("fill", .systemFill), ("secondaryFill", .secondarySystemFill), ("tertiaryFill", .tertiarySystemFill),
        ("quaternaryFill", .quaternarySystemFill), ("background", .systemBackground), ("secondaryBackground", .secondarySystemBackground), ("grouped", .systemGroupedBackground), ("secondaryGrouped", .secondarySystemGroupedBackground)]
    for (mode, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
        for (name, color) in colors {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
            say(String(format: "color %@ %@ #%02x%02x%02x %.3f", mode, name, Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()), a))
        }
    }
}

@main struct Probe: App {
    var body: some Scene {
        WindowGroup {
            List { ForEach(0..<20) { Text("Row \($0) with some words") } }
                .task { await pause(1500); words(); await play(false); await play(true); say("DONE"); await pause(500); exit(0) }
        }
    }
}
