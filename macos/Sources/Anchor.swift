import AppKit
import ApplicationServices

/// Both rectangles use AppKit's global coordinates, in points.
struct PetAnchor {
    let window: CGRect
    let composer: CGRect?
}

/// Call on the main thread. No window capture, AX permission prompt, or text access.
final class AnchorTracker {
    static func isTarget(_ app: NSRunningApplication) -> Bool {
        // The integrated ChatGPT desktop app retains the Codex bundle identifier.
        app.bundleIdentifier?.lowercased() == "com.openai.codex"
    }

    func find() -> PetAnchor? {
        guard let app = NSWorkspace.shared.frontmostApplication, Self.isTarget(app),
              let primary = NSScreen.screens.first,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]],
              let window = Self.frontWindow(rows, pid: app.processIdentifier) else { return nil }

        let composer = AXIsProcessTrusted() ? Self.focusedEditor(pid: app.processIdentifier, in: window) : nil
        return PetAnchor(window: Self.appKit(window, primaryTop: primary.frame.maxY),
                         composer: composer.map { Self.appKit($0, primaryTop: primary.frame.maxY) })
    }

    /// Core Graphics and AX use the top left of the primary display, even on another display.
    static func appKit(_ rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    static func frontWindow(_ rows: [[String: Any]], pid: pid_t) -> CGRect? {
        // Window Server supplies front-to-back order. Ignore menus and invisible helper windows.
        for entry in rows {
            guard (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (entry[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0.05,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width >= 320, frame.height >= 260 else { continue }
            return frame
        }
        return nil
    }

    static func looksLikeComposer(_ rect: CGRect, in window: CGRect) -> Bool {
        let bottomGap = window.maxY - rect.maxY
        return window.insetBy(dx: -2, dy: -2).contains(rect)
            && rect.width >= min(window.width * 0.30, 280)
            && rect.height >= 14 && rect.height <= window.height * 0.50
            && bottomGap >= 0 && bottomGap <= min(window.height * 0.35, 220)
    }

    private static func focusedEditor(pid: pid_t, in window: CGRect) -> CGRect? {
        let target = AXUIElementCreateApplication(pid)
        // Bound synchronous IPC if the target is busy. Restrict the query to geometry and role.
        AXUIElementSetMessagingTimeout(target, 0.04)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(target, kAXFocusedUIElementAttribute as CFString, &raw) == .success,
              let element = raw, CFGetTypeID(element) == AXUIElementGetTypeID() else { return nil }
        let editor = element as! AXUIElement
        AXUIElementSetMessagingTimeout(editor, 0.04)
        let keys = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute] as CFArray
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(editor, keys, [], &values) == .success,
              let attrs = values as? [AnyObject], attrs.count == 3,
              let role = attrs[0] as? String, role == kAXTextAreaRole || role == kAXTextFieldRole,
              CFGetTypeID(attrs[1]) == AXValueGetTypeID(),
              CFGetTypeID(attrs[2]) == AXValueGetTypeID() else { return nil }

        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(attrs[1] as! AXValue, .cgPoint, &point),
              AXValueGetValue(attrs[2] as! AXValue, .cgSize, &size) else { return nil }
        let rect = CGRect(origin: point, size: size)
        return looksLikeComposer(rect, in: window) ? rect : nil
    }
}
