// hold down|up X Y W H: the mouse on the Simulator's window, at a place of a screen that is W by H.
import CoreGraphics
import Foundation
let a = CommandLine.arguments
let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
if a[1] == "list" { for w in all { print(w[kCGWindowOwnerName as String] ?? "", w[kCGWindowName as String] ?? "", w[kCGWindowLayer as String] ?? "", w[kCGWindowBounds as String] ?? "") }; exit(0) }
let names = ["simulator", "device"]
let found = all.filter { w in names.contains { (w[kCGWindowOwnerName as String] as? String ?? "").lowercased().contains($0) } && (w[kCGWindowLayer as String] as? Int) == 0 }
    .map { CGRect(dictionaryRepresentation: $0[kCGWindowBounds as String] as! CFDictionary)! }.max { $0.width * $0.height < $1.width * $1.height }
guard let r = found else { print("no Simulator window"); exit(1) }
let x = Double(a[2])!, y = Double(a[3])!, w = Double(a[4])!, h = Double(a[5])!
let scale = r.width / w, top = r.height - h * scale
let p = CGPoint(x: r.minX + x * scale, y: r.minY + top + y * scale)
print(a[1], "window", r, "scale", scale, "bar", top, "at", p)
func post(_ t: CGEventType, _ at: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: at, mouseButton: .left)!.post(tap: .cghidEventTap); usleep(60_000) }
if a[1] == "down" { post(.mouseMoved, p); post(.leftMouseDown, p) }
else { let away = CGPoint(x: r.minX + 200 * scale, y: r.minY + top + (h - 60) * scale); post(.leftMouseDragged, CGPoint(x: (p.x + away.x) / 2, y: (p.y + away.y) / 2)); post(.leftMouseDragged, away); post(.leftMouseUp, away) }
