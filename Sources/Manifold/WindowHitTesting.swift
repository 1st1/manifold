import AppKit

@MainActor public enum WindowHitTesting {
    /// Resolve the topmost real window under a captured gesture without changing its key window.
    public static func window(at point: NSPoint, ignoring: (NSWindow) -> Bool) -> NSWindow? {
        guard let target = NSApp.orderedWindows.first(where: { $0.isVisible && !ignoring($0) && $0.frame.contains(point) }) else { return nil }
        if NSApp.isActive {
            let excluded = Set(NSApp.windows.filter(ignoring).map(\.windowNumber))
            var number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
            while excluded.contains(number) { number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: number) }
            if number != 0 && number != target.windowNumber { return nil }
        }
        return target
    }
}
