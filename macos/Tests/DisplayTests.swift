import SwiftUI
import AppKit

@main
struct DisplayTests {
    static func capture(_ v: NSView, as name: String) throws {
        v.layoutSubtreeIfNeeded()
        guard let bitmap = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { fatalError() }
        v.cacheDisplay(in: v.bounds, to: bitmap)
        let url = URL(fileURLWithPath: "build/\(name).png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
        if ["gpt-preview", "toon-tail-preview"].contains(name) {
            precondition(bitmap.colorAt(x: 0, y: 0)!.alphaComponent < 0.05)
            precondition(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)!.alphaComponent > 0.8)
        }
    }

    static func main() throws {
        _ = NSApplication.shared
        let panel = FloatingPanel()
        let pet = PetView()
        panel.contentView = pet
        panel.setFrame(NSRect(x: 0, y: 0, width: 116, height: 129), display: false)
        let clip = try GIFClip(url: URL(fileURLWithPath: "build/Skins/gpt.gif"))
        pet.display(clip.frame(at: 0), mirror: false, angle: 0, label: "≈35 tok/s", working: true)
        try capture(pet, as: "gpt-preview")
        panel.setFrame(NSRect(x: 0, y: 0, width: 116, height: 108), display: false)
        let toonTail = try GIFClip(url: URL(fileURLWithPath: "build/Skins/toontail.gif"))
        precondition(toonTail.size == CGSize(width: 744, height: 560))
        pet.display(toonTail.frame(at: 0), mirror: false, angle: 0, label: "≈35 tok/s", working: true)
        try capture(pet, as: "toon-tail-preview")
        panel.setFrame(NSRect(x: 0, y: 0, width: 116, height: 136), display: false)
        pet.display(toonTail.frame(at: 0.08), mirror: false, angle: .pi / 4, label: "≈35 tok/s",
                    working: true, rotationDiameterRatio: toonTail.rotationDiameterRatio)
        try capture(pet, as: "toon-tail-spin-preview")
        let opt = Options()
        opt.reading = "Generating · ≈35.1 tok/s · 3.03×"
        let settings = NSHostingView(rootView: SettingsView(model: opt).background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: settings.fittingSize),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = settings
        window.displayIfNeeded()
        try capture(settings, as: "settings-preview")
        precondition(settings.frame.width >= 470 && settings.frame.height >= 400)
        print("Display tests passed")
    }
}
