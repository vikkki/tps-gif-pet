import AppKit
import SwiftUI
import UniformTypeIdentifiers

private final class MenuCommand: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, checked: Bool, key: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(performCommand), keyEquivalent: key)
        target = self
        if checked { state = .on }
    }
    required init(coder: NSCoder) { fatalError("Use init(_:checked:key:handler:)") }
    @objc private func performCommand() { handler() }
}

private extension NSMenu {
    func add(_ title: String, checked: Bool = false, key: String = "", _ handler: @escaping () -> Void) {
        addItem(MenuCommand(title, checked: checked, key: key, handler: handler))
    }
    func caption(_ text: String) {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        addItem(item)
    }
}

@main
final class PetApp: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = PetApp()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private let options = Options()
    private var prefs: Preferences { options.value }
    private let panel = FloatingPanel()
    private let pet = PetView()
    private let bubble = SpeechBubble()
    private let tracker = AnchorTracker()
    private let telemetry = CodexTelemetry()
    private let queue = DispatchQueue(label: "local.codex.pet.telemetry", qos: .utility)
    private var reading = TPSSample(rate: nil, active: false, status: String(localized: "Connecting"))
    private var pollInFlight = false
    private var clip: GIFClip!
    private var status: NSStatusItem!
    private var settings: NSWindow?
    private var lastAnchor: PetAnchor?
    private var playback = Playback()
    private var refresh: Timer?
    private var tracking: Timer?
    private var polling: Timer?
    private var lastTick = 0.0
    private var demoUntil = 0.0
    private var paused = false
    private var phrase = 0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var demo: Bool { now < demoUntil }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let requested = Skin.launchChoice(in: CommandLine.arguments)
        do {
            clip = try GIFClip(url: skinURL(requested ?? prefs.skin))
            if let requested { options.value.skin = requested }
        } catch {
            guard let fallback = try? GIFClip(url: skinURL(Preferences().skin)) else {
                alert(error)
                NSApp.terminate(nil)
                return
            }
            clip = fallback
            options.value.skin = Preferences().skin
        }
        panel.title = "Codex TPS Pet"
        panel.contentView = pet
        pet.requestMenu = { [weak self] in
            let menu = NSMenu()
            self?.populate(menu)
            return menu
        }
        pet.didDrag = { [weak self] in self?.remember($0) }
        pet.onClick = { [weak self] in self?.poke() }
        options.changed = { [weak self] in self?.reposition() }
        options.preview = { [weak self] in self?.preview() }
        options.choose = { [weak self] in self?.pickCustom() }
        options.select = { [weak self] in self?.select($0) }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Codex TPS Pet")
        status.button?.toolTip = "Codex TPS Pet"
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        status.isVisible = true
        follow()
        poll()
        tracking = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.follow() }
        polling = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in self?.poll() }
        polling?.tolerance = 0.12
    }

    private func skinURL(_ skin: Skin) -> URL {
        if skin == .custom, let path = prefs.customPath { return URL(fileURLWithPath: path) }
        return Bundle.main.resourceURL!.appendingPathComponent("Skins/\(skin.rawValue).gif")
    }

    private func alert(_ error: Error) {
        let box = NSAlert()
        box.messageText = String(localized: "Unable to Play GIF")
        box.informativeText = error.localizedDescription
        box.alertStyle = .warning
        box.runModal()
    }

    private func select(_ skin: Skin, file: URL? = nil) {
        do {
            let next = try GIFClip(url: file ?? skinURL(skin))
            clip = next
            var p = prefs
            if let file { p.customPath = file.path }
            p.skin = skin
            playback = Playback()
            options.value = p
        } catch { alert(error) }
    }

    private func pickCustom() {
        let picker = NSOpenPanel()
        picker.title = String(localized: "Choose GIF")
        picker.message = String(localized: "Choose a GIF up to 12 MiB. The pet remembers its location.")
        picker.allowedContentTypes = [.gif]
        picker.allowsMultipleSelection = false
        picker.canChooseDirectories = false
        picker.begin { [weak self] result in
            if result == .OK, let url = picker.url { self?.select(.custom, file: url) }
        }
    }

    private func poll() {
        guard !pollInFlight, panel.isVisible || settings?.isVisible == true else { return }
        pollInFlight = true
        queue.async { [weak self] in
            guard let live = self?.telemetry.poll() else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pollInFlight = false
                self.reading = live
                self.updateStatus()
            }
        }
    }

    private func updateStatus() {
        let rate = reading.rate.map { String(format: " · ≈%.1f tok/s", $0) } ?? ""
        let detail = demo ? String(localized: "Preview") : paused ? String(localized: "Paused") : reading.status + rate
        let label = detail + String(format: " · %.2f×", paused ? 0.0 : playback.speed)
        if options.reading != label { options.reading = label }
        status.button?.toolTip = "Codex TPS Pet  ·  " + label
    }

    private func homeScreen(for rect: CGRect) -> CGRect {
        func area(_ s: NSScreen) -> CGFloat {
            let r = s.frame.intersection(rect)
            return r.isNull ? 0 : r.width * r.height
        }
        return NSScreen.screens.max { area($0) < area($1) }?.visibleFrame ?? rect
    }

    private func follow() {
        guard !pet.pressed else { return }
        let target = tracker.find()
        if let target {
            // The focused text field disappears as soon as the user clicks Send.
            let cached = target.window == lastAnchor?.window ? lastAnchor?.composer : nil
            lastAnchor = PetAnchor(window: target.window, composer: target.composer ?? cached)
        }
        if target != nil || prefs.pinned || demo || (settings?.isVisible == true && NSApp.isActive) {
            if NSApp.isHidden { NSApp.unhideWithoutActivation() }
            if lastAnchor == nil, let frame = NSScreen.main?.visibleFrame {
                lastAnchor = PetAnchor(window: frame, composer: nil)
            }
            reposition()
            if !panel.isVisible {
                lastTick = now
                tick()
                panel.orderFrontRegardless()
            }
            setRefreshRate()
        } else if panel.isVisible {
            panel.orderOut(nil)
            bubble.hideIfNeeded(at: now, force: true)
            refresh?.invalidate()
            refresh = nil
        }
    }

    private func reposition() {
        guard let anchor = lastAnchor, !pet.pressed else { return }
        let scale = prefs.size / max(clip.size.width, clip.size.height)
        let width = prefs.alwaysSpin ? prefs.size : max(80, ceil(clip.size.width * scale))
        let height = prefs.alwaysSpin ? prefs.size : ceil(clip.size.height * scale)
        let size = CGSize(width: width, height: height + (prefs.showBadge ? PetView.badgeHeight : 0))
        let edge = prefs.mirrored == prefs.left ? clip.leftInset : clip.rightInset
        let inset = prefs.alwaysSpin ? 0 : edge * scale
        let frame = PetPosition.frame(window: anchor.window, composer: anchor.composer,
                                      screen: homeScreen(for: anchor.window), size: size,
                                      prefs: prefs, transparentEdge: inset)
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
            bubble.hideIfNeeded(at: now, force: true)
        }
        if panel.alphaValue != prefs.opacity { panel.alphaValue = prefs.opacity }
    }

    private func remember(_ frame: CGRect) {
        guard let window = lastAnchor?.window else { return }
        var p = prefs
        p.left = frame.midX < window.midX
        let x = p.left ? frame.minX - window.minX : window.maxX - frame.maxX
        p.customInset = x < 12 ? 0 : x
        let y = frame.minY - window.minY
        p.bottomOffset = y < 12 ? 0 : y
        options.value = p
    }

    private func setRefreshRate() {
        let spinning = playback.angle != 0 || prefs.alwaysSpin
        let hz: Double = paused ? 3 : (playback.speed > 1.1 || spinning || demo ? 60 : 20)
        let interval = 1 / hz
        if let refresh, abs(refresh.timeInterval - interval) < 0.0001 { return }
        refresh?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = interval * 0.1
        RunLoop.main.add(timer, forMode: .common)
        refresh = timer
    }

    private func tick() {
        let t = now
        let dt = t - lastTick
        lastTick = t
        let preview = demoUntil > t
        let active = preview || reading.active
        let rate = preview ? prefs.floor + (prefs.ceiling - prefs.floor) * (1 - cos((demoUntil - t) * .pi / 4)) / 2
                           : reading.rate
        if !paused {
            playback.advance(dt: dt, now: t, duration: clip.duration,
                             target: prefs.speed(rate: rate, active: active), spin: prefs.spin,
                             continuous: prefs.alwaysSpin)
        }
        let label: String
        if !prefs.showBadge { label = "" }
        else if paused { label = String(localized: "Paused") }
        else if preview { label = String(format: String(localized: "Preview %.1f×"), playback.speed) }
        else if let rate { label = String(format: "≈%.0f tok/s", rate) }
        else if active { label = String(localized: "Working") }
        else if reading.status != String(localized: "Idle") {
            label = reading.status == String(localized: "Connecting") ? reading.status : String(localized: "No data")
        }
        else { label = playback.speed < 0.01 ? String(localized: "Idle") : String(format: String(localized: "Idle %.1f×"), playback.speed) }
        let rotating = prefs.alwaysSpin || playback.angle != 0
        pet.display(clip.frame(at: playback.time), mirror: prefs.mirrored, angle: playback.angle,
                    label: label, working: active && !paused,
                    rotationDiameterRatio: rotating ? clip.rotationDiameterRatio : nil)
        bubble.hideIfNeeded(at: t, force: pet.dragging)
    }

    private func poke() {
        guard !paused, playback.poke(at: now, spin: prefs.spin) else { return }
        let lines = prefs.lines
        bubble.show(lines[phrase % lines.count], at: now, above: panel.frame, screen: homeScreen(for: panel.frame))
        phrase += 1
    }

    private func preview() {
        paused = false
        demoUntil = now + 8
        follow()
        updateStatus()
    }

    private func showSettings() {
        if settings == nil {
            let controller = NSHostingController(rootView: SettingsView(model: options))
            let window = NSWindow(contentViewController: controller)
            window.title = String(localized: "Pet Settings")
            window.isReleasedWhenClosed = false
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.delegate = self
            window.center()
            settings = window
            let menu = NSMenu()
            let item = NSMenuItem()
            let edit = NSMenu(title: String(localized: "Edit"))
            edit.addItem(withTitle: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
            edit.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
            edit.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            edit.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
            edit.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
            menu.addItem(item)
            item.submenu = edit
            NSApp.mainMenu = menu
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if NSApp.isActive { NSApp.deactivate() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) { populate(menu) }

    private func populate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        menu.caption("Codex TPS Pet  ·  " + prefs.skin.label)
        menu.caption(panel.isVisible ? options.reading : String(localized: "Switch to Codex to see your pet"))
        menu.addItem(.separator())
        menu.add(paused ? String(localized: "Resume") : String(localized: "Pause")) { [weak self] in
            self?.paused.toggle()
            self?.demoUntil = 0
            self?.updateStatus()
        }
        menu.add(demo ? String(localized: "End Preview") : String(localized: "Preview Speed (8s)")) { [weak self] in
            guard let self else { return }
            if self.demo { self.demoUntil = 0; self.updateStatus() } else { self.preview() }
        }
        menu.addItem(.separator())
        let skins = NSMenu(title: String(localized: "Skin"))
        for skin in Skin.allCases where skin != .custom || prefs.customPath != nil {
            skins.add(skin.label, checked: skin == prefs.skin) { [weak self] in self?.select(skin) }
        }
        skins.addItem(.separator())
        skins.add(String(localized: "Choose GIF…")) { [weak self] in self?.pickCustom() }
        let item = menu.addItem(withTitle: String(localized: "Skin"), action: nil, keyEquivalent: "")
        item.submenu = skins
        menu.add(String(localized: "Spin Entire Pet"), checked: prefs.alwaysSpin) { [weak self] in self?.options.value.alwaysSpin.toggle() }
        menu.add(String(localized: "Dock Left")) { [weak self] in self?.options.value.dock(left: true) }
        menu.add(String(localized: "Dock Right")) { [weak self] in self?.options.value.dock(left: false) }
        menu.add(String(localized: "Show Speed Badge"), checked: prefs.showBadge) { [weak self] in self?.options.value.showBadge.toggle() }
        menu.add(String(localized: "Show in Other Apps"), checked: prefs.pinned) { [weak self] in self?.options.value.pinned.toggle() }
        menu.addItem(.separator())
        menu.add(String(localized: "Settings…"), key: ",") { [weak self] in self?.showSettings() }
        menu.add(String(localized: "Quit Codex TPS Pet"), key: "q") { NSApp.terminate(nil) }
    }
}
