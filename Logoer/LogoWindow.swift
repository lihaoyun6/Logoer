import AppKit
import os.log

// AppKit measures upward from the primary display's bottom edge.
// WindowServer and screencapture measure downward from its top edge.
func windowServerFrame(_ frame: NSRect, primaryFrame: NSRect) -> CGRect {
    CGRect(x: frame.minX - primaryFrame.minX, y: primaryFrame.maxY - frame.maxY,
           width: frame.width, height: frame.height)
}

// Changing the primary screen can reorder NSScreen.screens while overlay windows stay alive.
// Bind each mask to the same display identity as its overlay, never to its position in that list.
func displayMaskURL(displayID: CGDirectDisplayID?, in directory: URL) -> URL? {
    guard let displayID else { return nil }
    return directory.appendingPathComponent("mask-display-\(displayID).png")
}

/// An overlay belongs to a display even if the system moves it onto another one.
final class LogoWindow: NSWindow, NSWindowDelegate {
    let targetDisplayID: CGDirectDisplayID?
    private var menuBarHeight: CGFloat
    private var pendingPlacementRepair: DispatchWorkItem?
    private var isApplyingPlacement = false

    static func logoFrame(screenFrame: NSRect, visibleFrame: NSRect, minimumMenuBarHeight: CGFloat = 22) -> NSRect {
        let menuBarHeight = max(screenFrame.maxY - visibleFrame.maxY, minimumMenuBarHeight) - 1
        return NSRect(x: screenFrame.minX + 15,
                      y: screenFrame.maxY - menuBarHeight / 2 - 12,
                      width: 24, height: 24)
    }

    private static func visibleMenuBarHeight(on screen: NSScreen) -> CGFloat {
        var notchInset: CGFloat = 0
        if #available(macOS 12, *) { notchInset = screen.safeAreaInsets.top }
        return max(screen.frame.maxY - screen.visibleFrame.maxY,
                   notchInset, NSStatusBar.system.thickness)
    }

    init(screen: NSScreen) {
        targetDisplayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        menuBarHeight = Self.visibleMenuBarHeight(on: screen)
        super.init(contentRect: Self.logoFrame(screenFrame: screen.frame, visibleFrame: screen.visibleFrame,
                                               minimumMenuBarHeight: menuBarHeight),
                   styleMask: [.borderless], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isMovable = false
        isMovableByWindowBackground = false
        delegate = self
    }

    func windowDidMove(_ notification: Notification) { schedulePlacementRepair() }

    func windowDidResize(_ notification: Notification) { schedulePlacementRepair() }

    func windowWillClose(_ notification: Notification) {
        pendingPlacementRepair?.cancel()
        pendingPlacementRepair = nil
    }

    private func schedulePlacementRepair() {
        guard !isApplyingPlacement, pendingPlacementRepair == nil else { return }
        let repair = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.pendingPlacementRepair = nil
            guard self.isVisible, let displayID = self.targetDisplayID,
                  let screen = NSScreen.screens.first(where: {
                      $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == displayID
                  }) else { return }
            self.restorePlacement(on: screen)
        }
        pendingPlacementRepair = repair
        // Coalesce a burst of system moves, then repair once after it settles.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: repair)
    }

    // This overlay intentionally occupies the menu bar, outside visibleFrame.
    // AppKit's normal frame constraint would push it below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    @discardableResult
    func restorePlacement(on screen: NSScreen) -> Bool {
        precondition(Thread.isMainThread)
        pendingPlacementRepair?.cancel()
        pendingPlacementRepair = nil
        // Full screen and auto-hide temporarily remove the menu bar from visibleFrame.
        // Retain its last visible height so that those transitions cannot move the anchor.
        let topInset = screen.frame.maxY - screen.visibleFrame.maxY
        if topInset > 0 {
            menuBarHeight = Self.visibleMenuBarHeight(on: screen)
        }
        let expected = Self.logoFrame(screenFrame: screen.frame, visibleFrame: screen.visibleFrame,
                                      minimumMenuBarHeight: menuBarHeight)
        guard frame != expected else { return false }
        os_log("Restoring logo on display %u from (%{public}.1f, %{public}.1f) to (%{public}.1f, %{public}.1f)",
               log: .default, type: .info, targetDisplayID ?? 0,
               Double(frame.minX), Double(frame.minY), Double(expected.minX), Double(expected.minY))
        isApplyingPlacement = true
        defer { isApplyingPlacement = false }
        setFrame(expected, display: true)
        return true
    }
}
