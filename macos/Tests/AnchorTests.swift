import AppKit

@main
struct AnchorTests {
    static func main() {
        let front = CGRect(x: -1100, y: -100, width: 820, height: 740)
        let back = CGRect(x: 0, y: 80, width: 1400, height: 860)
        func entry(_ frame: CGRect, pid: Int = 17, layer: Int = 0, alpha: Double = 1) -> [String: Any] {
            [kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
             kCGWindowAlpha as String: alpha, kCGWindowBounds as String: frame.dictionaryRepresentation]
        }
        let rows = [entry(back, pid: 35), entry(back, layer: 20), entry(back, alpha: 0),
                    entry(.zero), entry(front), entry(back)]
        precondition(AnchorTracker.frontWindow(rows, pid: 17) == front)
        precondition(AnchorTracker.frontWindow(rows, pid: 39) == nil)
        precondition(AnchorTracker.appKit(front, primaryTop: 900) == CGRect(x: -1100, y: 260, width: 820, height: 740))
        let editor = CGRect(x: -910, y: 530, width: 510, height: 30)
        precondition(AnchorTracker.looksLikeComposer(editor, in: front))
        precondition(!AnchorTracker.looksLikeComposer(editor.offsetBy(dx: 0, dy: -460), in: front))
        precondition(!AnchorTracker.looksLikeComposer(editor, in: back))
        print("Anchor tests passed.")
        if CommandLine.arguments.contains("--probe") {
            let focused = NSWorkspace.shared.frontmostApplication
            let target = focused.map(AnchorTracker.isTarget) ?? false
            let apps = NSWorkspace.shared.runningApplications.filter(AnchorTracker.isTarget)
            let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String: Any]]
            let visible = apps.contains { AnchorTracker.frontWindow(windows ?? [], pid: $0.processIdentifier) != nil }
            let anchor = AnchorTracker().find()
            print("Workspace accessible: \(focused != nil), Codex running: \(!apps.isEmpty), visible: \(visible)")
            print("Codex frontmost: \(target), window: \(anchor != nil), focused editor: \(anchor?.composer != nil)")
        }
    }
}
