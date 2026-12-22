import AppKit

@main
struct LogoPlacementTests {
    private static func testDisplayMaskBindings() {
        // Simulate the overlay windows retaining their original mask URLs while a new primary screen
        // reverses the order in which the sampler publishes distinguishable display masks.
        let maskDirectory = URL(fileURLWithPath: "/tmp/logoer-test-masks", isDirectory: true)
        let originalOrder: [CGDirectDisplayID] = [42, 84]
        let originalMaskURLs = originalOrder.compactMap { displayMaskURL(displayID: $0, in: maskDirectory) }
        precondition(originalMaskURLs.count == 2)
        let samples: [CGDirectDisplayID: String] = [42: "light menu bar", 84: "dark menu bar"]
        for order in [originalOrder, Array(originalOrder.reversed())] {
            var captured: [URL: String] = [:]
            for id in order {
                if let url = displayMaskURL(displayID: id, in: maskDirectory) { captured[url] = samples[id] }
            }
            precondition(originalMaskURLs.map { captured[$0] } == originalOrder.map { samples[$0] },
                         "Existing overlays must keep their original display's mask after the primary display changes")
        }
        precondition(displayMaskURL(displayID: nil, in: maskDirectory) == nil,
                     "An unknown display identity must not borrow another display's mask")
        print("PASS: display mask bindings survive primary-screen reorder")
    }

    static func main() {
        testDisplayMaskBindings()
        if CommandLine.arguments.contains("--mask-only") { return }

        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        guard let screen = NSScreen.screens.first else { fatalError("A display is required") }
        // Negative and vertically offset display coordinates must stay absolute.
        let cases: [(NSRect, NSRect, NSRect)] = [
            (NSRect(x: -1920, y: 400, width: 1920, height: 1080),
             NSRect(x: -1920, y: 450, width: 1920, height: 1006),
             NSRect(x: -1905, y: 1456.5, width: 24, height: 24)),
            (NSRect(x: 1710, y: -1080, width: 1920, height: 1080),
             NSRect(x: 1710, y: -1080, width: 1920, height: 1056),
             NSRect(x: 1725, y: -23.5, width: 24, height: 24)),
        ]
        for (frame, visible, expected) in cases {
            precondition(LogoWindow.logoFrame(screenFrame: frame, visibleFrame: visible) == expected,
                         "Display arrangement or Dock position changed the logo anchor")
        }
        print("PASS: menu bar geometry works for displays to the left, above, and below")
        let frame = NSRect(x: 0, y: 0, width: 1710, height: 1107)
        precondition(windowServerFrame(frame, primaryFrame: frame) == frame)
        let above = NSRect(x: -500, y: 1107, width: 1920, height: 1080)
        let below = NSRect(x: 200, y: -900, width: 1440, height: 900)
        precondition(windowServerFrame(above, primaryFrame: frame)
                     == NSRect(x: -500, y: -1080, width: 1920, height: 1080))
        precondition(windowServerFrame(below, primaryFrame: frame)
                     == NSRect(x: 200, y: 1107, width: 1440, height: 900))
        print("PASS: full-screen matching and mask sampling use WindowServer coordinates")
        let visible = NSRect(x: 0, y: 0, width: 1710, height: 1072)
        precondition(LogoWindow.logoFrame(screenFrame: frame, visibleFrame: frame, minimumMenuBarHeight: 35)
                     == LogoWindow.logoFrame(screenFrame: frame, visibleFrame: visible),
                     "Hiding the menu bar must not move the anchor")
        print("PASS: hiding the menu bar preserves its vertical anchor")
        let window = LogoWindow(screen: screen)
        window.backgroundColor = .clear
        window.isOpaque = false
        let expected = LogoWindow.logoFrame(screenFrame: screen.frame, visibleFrame: screen.visibleFrame)
        precondition(window.frame == expected, "Initial placement must match menu bar geometry")
        window.orderFront(nil)
        // Reproduce the observed position and verify the repair method directly.
        window.setFrameOrigin(NSPoint(x: screen.frame.maxX - 24, y: screen.frame.midY - 12))
        window.restorePlacement(on: screen)
        guard window.frame == expected else {
            print("FAIL: displaced logo stayed at \(window.frame); expected \(expected)")
            window.close()
            exit(1)
        }
        print("PASS: a displaced logo returns to the menu bar")
        window.setFrame(NSRect(x: 250, y: 250, width: 80, height: 80), display: false)
        window.restorePlacement(on: screen)
        precondition(window.frame == expected, "Window resizing must also be repaired")
        print("PASS: a resized logo returns to its 24-point frame")
        precondition(!window.restorePlacement(on: screen), "Correct placement must not cause another move")
        print("PASS: correct placement does not trigger a redundant move")
        window.setFrameOrigin(NSPoint(x: screen.frame.maxX - 24, y: screen.frame.midY - 12))
        let deadline = Date(timeIntervalSinceNow: 0.6)
        while window.frame != expected && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        guard window.frame == expected else {
            print("FAIL: movement must recover automatically without polling or a manual repair call")
            window.close()
            exit(1)
        }
        print("PASS: a move event automatically restores placement without polling")
        window.setContentSize(NSSize(width: 80, height: 80))
        let resizeDeadline = Date(timeIntervalSinceNow: 0.6)
        while window.frame != expected && Date() < resizeDeadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        precondition(window.frame == expected, "A resize event must recover without polling")
        print("PASS: a resize event automatically restores placement without polling")
        window.setFrameOrigin(NSPoint(x: 250, y: 250))
        window.close()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        precondition(!window.isVisible, "A queued repair must not reopen a closed overlay")
        print("PASS: closing a window cancels its queued placement repair")
        for _ in 0..<20 {
            let overlay = LogoWindow(screen: screen)
            overlay.close()
        }
        print("PASS: overlay windows can be recreated and closed repeatedly")
    }
}
