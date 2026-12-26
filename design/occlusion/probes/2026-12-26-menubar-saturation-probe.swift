// Menubar saturation probe (2026-12-26)
//
// WHY THIS EXISTS
// The app shipped a "menu bar space is full" warning that fired on EVERY
// launch. Measured cause: at launch the status item's window has no vertical
// extent yet (w=31, h=0 at the screen origin) because AppKit has not placed
// it — three seconds later the same window reads x=929, h=33.
//
// Before changing the detection rule we need to know what a *genuinely*
// occluded item looks like on this OS, because the fix must distinguish
// "not placed yet" from "the system refused to place it". This probe fills
// the menu bar with dummy status items and records every window frame, so
// the rule is derived from measurement instead of assumption.
//
// Run:  swiftc -O -o probe <this file> && ./probe
// The probe is self-terminating (~8 s) and touches nothing but its own items.

import AppKit

final class Probe: NSObject, NSApplicationDelegate {
    var items: [NSStatusItem] = []
    var ticks = 0

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)

        // One wide item first (mimics Topiary's own icon), then many narrow
        // ones: together they overflow the right-hand menu bar region.
        for index in 0..<40 {
            let item = NSStatusBar.system.statusItem(withLength: index == 0 ? 31 : 28)
            if let button = item.button {
                let image = NSImage(size: NSSize(width: 14, height: 14))
                image.lockFocus()
                NSColor.black.setFill()
                NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: 14, height: 14)).fill()
                image.unlockFocus()
                button.image = image
                button.toolTip = "probe-\(index)"
            }
            items.append(item)
        }

        let timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            self?.sample()
            self?.ticks += 1
            if self?.ticks ?? 0 >= 14 {
                timer.invalidate()
                self?.finish()
            }
        }
    }

    private func sample() {
        let screen = NSScreen.main
        var band = "-"
        if let left = screen?.auxiliaryTopLeftArea, let right = screen?.auxiliaryTopRightArea,
           right.minX > left.maxX {
            band = "\(left.maxX)...\(right.minX)"
        }
        print("--- tick \(ticks) screen=\(screen?.frame.width ?? 0) notch=\(band) ---")
        if let screen {
            print("    frame=\(screen.frame) visibleFrame=\(screen.visibleFrame) menuBarReserved=\(screen.visibleFrame.maxY < screen.frame.maxY)")
        }
        for (index, item) in items.enumerated() {
            guard let window = item.button?.window else {
                print("  #\(index) NO-WINDOW")
                continue
            }
            let f = window.frame
            let degenerate = f.height < 2 || f.width < 2
            print(String(
                format: "  #%-2d x=%-8.1f y=%-8.1f w=%-6.1f h=%-6.1f %@",
                index, f.origin.x, f.origin.y, f.width, f.height,
                degenerate ? "DEGENERATE" : ""
            ))
        }
        census()
    }

    /// Window-layer census: which on-screen windows still live in the menu
    /// bar strip, and on which WindowServer layer. This is the evidence
    /// needed to tell "the bar is crowded and ours was pushed out" from
    /// "the menu bar is auto-hidden and every item moved off screen" —
    /// both look like "our window is above the screen top".
    private func census() {
        guard let screen = NSScreen.main else { return }
        let top = screen.frame.maxY - 60   // menu bar strip
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        var menuBarLike = 0
        var layers: Set<Int> = []
        for w in list {
            guard let boundsDict = w[kCGWindowBounds as String] as? [String: Any],
                  let owner = w[kCGWindowOwnerName as String] as? String else { continue }
            let x = boundsDict["X"] as? Double ?? 0
            let y = boundsDict["Y"] as? Double ?? 0
            let width = boundsDict["Width"] as? Double ?? 0
            let height = boundsDict["Height"] as? Double ?? 0
            // CGWindow bounds use top-left origin: the menu bar strip is the
            // top 60 points of the display.
            guard y < 120 else { continue }
            menuBarLike += 1
            let layer = w[kCGWindowLayer as String] as? Int ?? -1
            layers.insert(layer)
            print(String(
                format: "    census: owner=%-22@ layer=%-3d x=%-7.0f y=%-5.0f w=%-6.0f h=%-5.0f",
                owner as NSString, layer, x, y, width, height
            ))
        }
        print("    census: menu-bar-like windows=\(menuBarLike) layers=\(layers.sorted())")
    }

    private func finish() {
        // Remove half the items and watch the survivors come back: proves
        // whether a clipped item recovers on its own once space is freed.
        print("=== removing every other item ===")
        for index in stride(from: 0, to: items.count, by: 2) {
            NSStatusBar.system.removeStatusItem(items[index])
        }
        items = items.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)

        var waited = 0
        let timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.sample()
            waited += 1
            if waited >= 6 {
                timer.invalidate()
                NSApp.terminate(nil)
            }
        }
    }
}

let app = NSApplication.shared
let delegate = Probe()
app.delegate = delegate
app.run()
