// AppKit's own overlay scroll bar, slim and wide: its measures as AppKit holds them (the names are from
// WebKit's NSScrollerImpSPI.h), and pictures of it as the pointer comes and goes. A probe only.
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
func now() -> Double { CACurrentMediaTime() * 1000 }
let high = NSScreen.main!.frame.height
func top(_ r: NSRect) -> CGRect { CGRect(x: r.minX, y: high - r.maxY, width: r.width, height: r.height) }
@MainActor func shot(_ name: String, _ r: CGRect) async {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-t", "png", "-R", "\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", "out/\(name).png"]
    try? p.run(); while p.isRunning { await pause(6) }
}
final class Ground: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirty: NSRect) { NSColor.textBackgroundColor.setFill(); dirty.fill() }
}
func inside(_ bar: NSScroller) -> NSObject? {
    for name in ["scrollerImp", "_scrollerImp"] where bar.responds(to: NSSelectorFromString(name)) {
        return bar.perform(NSSelectorFromString(name))?.takeUnretainedValue() as? NSObject
    }
    var c: AnyClass? = type(of: bar)
    while let k = c {
        var n: UInt32 = 0
        if let list = class_copyIvarList(k, &n) {
            for i in 0..<Int(n) {
                let name = String(cString: ivar_getName(list[i])!)
                if name.lowercased().contains("imp") { print("ivar \(k).\(name)"); if let o = object_getIvar(bar, list[i]) as? NSObject { return o } }
            }
        }
        c = class_getSuperclass(k)
    }
    return nil
}
func measures(_ o: NSObject) -> String {
    ["expanded", "trackBoxWidth", "trackWidth", "trackSideInset", "trackEndInset", "knobEndInset", "knobMinLength",
     "knobOverlapEndInset", "trackOverlapEndInset", "knobAlpha", "trackAlpha", "uiStateTransitionProgress", "expansionTransitionProgress"]
        .map { key in
            let getter = key == "expanded" ? "isExpanded" : key
            return "\(key) \(o.responds(to: NSSelectorFromString(getter)) ? "\(o.value(forKey: key) ?? "nil")" : "-")"
        }.joined(separator: ", ")
}
func send(_ o: NSObject, _ name: String) { let s = NSSelectorFromString(name); if o.responds(to: s) { o.perform(s) } else { print("no \(name)") } }

let app = NSApplication.shared
app.setActivationPolicy(.regular)
Task { @MainActor in
    await pause(400)
    let w = NSWindow(contentRect: NSRect(x: 120, y: high - 520, width: 400, height: 360), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    w.title = "Bars"; w.isReleasedWhenClosed = false; w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    await pause(500)
    for dark in [false, true] {
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let mode = dark ? "dark" : "light"
        for (kind, style) in [("overlay", NSScroller.Style.overlay), ("always", .legacy)] {
            for (long, height) in [("", 1200.0), ("-long", 200_000.0)] {
                let s = NSScrollView(frame: NSRect(x: 40, y: 20, width: 260, height: 320))
                s.hasVerticalScroller = true; s.scrollerStyle = style; s.autohidesScrollers = false; s.borderType = .noBorder
                s.documentView = Ground(frame: NSRect(x: 0, y: 0, width: 260, height: height))
                w.contentView!.addSubview(s); await pause(150); s.scrollerStyle = style
                let on = top(w.convertToScreen(s.convert(s.bounds, to: nil)))
                let area = CGRect(x: on.maxX - 60, y: on.minY, width: 60, height: 320)
                s.contentView.scroll(to: NSPoint(x: 0, y: height * 0.1)); s.reflectScrolledClipView(s.contentView)
                guard let bar = s.verticalScroller, let o = inside(bar) else { print("no scroller inside"); continue }
                s.flashScrollers(); await pause(300)
                let name = "wide-\(mode)-\(kind)\(long)"
                print("== \(name): \(type(of: o)), knob \(bar.rect(for: .knob)), slot \(bar.rect(for: .knobSlot))")
                print("  shown:   \(measures(o))")
                await shot("\(name)-0-shown", area)
                if style == .overlay {
                    send(o, "mouseEnteredScroller")
                    let began = now(); var told = ""
                    let watch = Task { @MainActor in
                        while now() - began < 900 {
                            let line = String(format: "track %.2f wide %.2f", (o.value(forKey: "trackAlpha") as? Double) ?? -1, (o.value(forKey: "expansionTransitionProgress") as? Double) ?? -1)
                            if line != told { told = line; print(String(format: "    %4.0f ms ", now() - began) + line) }
                            await pause(16)
                        }
                    }
                    for i in 1...3 { await shot("\(name)-\(i)-entered-at-\(Int(now() - began))", area) }
                    _ = await watch.value
                    print("  entered: \(measures(o)), knob \(bar.rect(for: .knob)), slot \(bar.rect(for: .knobSlot))")
                    await shot("\(name)-4-wide", area)
                    send(o, "mouseExitedScroller"); await pause(250)
                    print("  left:    \(measures(o))")
                    await shot("\(name)-5-left", area)
                    let from = now(); var alpha = -1.0
                    while now() - from < 2500 {
                        let a = (o.value(forKey: "knobAlpha") as? Double) ?? -1
                        if a != alpha, a == 1 || a == 0 || alpha == 1 || alpha == -1 { print(String(format: "    %4.0f ms after it left: knob %.2f", now() - from + 250, a)) }
                        alpha = a; await pause(16)
                    }
                }
                s.removeFromSuperview()
            }
        }
    }
    print("done"); fflush(stdout); exit(0)
}
app.run()
