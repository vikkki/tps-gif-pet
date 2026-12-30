import Foundation
import CoreGraphics

enum Skin: String, CaseIterable, Codable {
    case toontail, tuxedo, gpt, gemini, deepseek, glm, all4, custom

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let name = try container.decode(String.self)
        // Keep the user's other preferences when upgrading from the retired skin.
        if name == "photocat" { self = .toontail; return }
        guard let skin = Skin(rawValue: name) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown skin")
        }
        self = skin
    }

    static func launchChoice(in arguments: [String]) -> Skin? {
        guard let i = arguments.firstIndex(of: "--skin"), i + 1 < arguments.count,
              let skin = Skin(rawValue: arguments[i + 1]), skin != .custom else { return nil }
        return skin
    }

    var label: String {
        switch self {
        case .toontail: return String(localized: "Loaf · Cartoon Tail")
        case .tuxedo: return String(localized: "Tuxedo · Chibi")
        case .gpt: return String(localized: "GPT Dragon")
        case .gemini: return String(localized: "Gemini Cat")
        case .deepseek: return String(localized: "DeepSeek Whale")
        case .glm: return String(localized: "GLM Fox")
        case .all4: return String(localized: "All Four")
        case .custom: return String(localized: "Custom GIF")
        }
    }
}

// Curve formulas and defaults adapted from KurekouYuki/tps-gif-pet, src/speed_core.js.
enum ResponseCurve: String, CaseIterable, Codable {
    case sqrt = "平方根", linear = "线性", log = "对数", quad = "平方"

    var label: String {
        switch self {
        case .sqrt: return String(localized: "Square root")
        case .linear: return String(localized: "Linear")
        case .log: return String(localized: "Log")
        case .quad: return String(localized: "Quadratic")
        }
    }

    func map(_ fraction: Double) -> Double {
        let x = min(1, max(0, fraction))
        switch self {
        case .sqrt: return x.squareRoot()
        case .linear: return x
        case .log: return log1p(x * 9) / log1p(9)
        case .quad: return x * x
        }
    }
}

enum IdleMode: String, CaseIterable, Codable {
    case minimum = "最低速", slow = "慢放", normal = "原速", pause = "静止"

    var label: String {
        switch self {
        case .minimum: return String(localized: "Minimum")
        case .slow: return String(localized: "Slow")
        case .normal: return String(localized: "Normal")
        case .pause: return String(localized: "Still")
        }
    }

}

struct Preferences: Codable {
    var skin: Skin = .toontail
    var customPath: String?
    var left = false
    var autoMirror = true
    var flip = false
    var customInset: Double?
    var bottomOffset: Double?
    var showBadge = true
    var pinned = false
    var size = 116.0
    var opacity = 1.0
    var minimum = 0.5
    var maximum = 4.5
    var floor = 5.0
    var ceiling = 80.0
    var idle = IdleMode.minimum
    var curve = ResponseCurve.sqrt
    var spin = true
    // Optional so preferences saved by the previous release still decode.
    var continuousSpin: Bool?
    var phrases = String(localized: "What?")

    var alwaysSpin: Bool {
        get { continuousSpin ?? false }
        set { continuousSpin = newValue }
    }
    var mirrored: Bool { flip != (left && autoMirror) }
    var lines: [String] {
        let list = phrases.components(separatedBy: .newlines)
            .map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)) }
            .filter { !$0.isEmpty }
        return list.isEmpty ? [String(localized: "What?")] : Array(list.prefix(20))
    }

    mutating func dock(left: Bool) {
        self.left = left
        customInset = nil
        bottomOffset = nil
    }

    func speed(rate: Double?, active: Bool) -> Double {
        if !active {
            switch idle {
            case .pause: return 0
            case .normal: return 1
            case .slow: return 0.25
            case .minimum: return minimum
            }
        }
        guard let value = rate, value.isFinite, value > 0 else { return minimum }
        let norm = (value - floor) / max(1, ceiling - floor)
        return minimum + (maximum - minimum) * curve.map(norm)
    }

    private static let key = "CodexTPSPet.preferences.v1"
    static func load() -> Preferences {
        guard let data = UserDefaults.standard.data(forKey: key),
              let p = try? JSONDecoder().decode(Preferences.self, from: data) else { return Preferences() }
        return p
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

struct PetPosition {
    static func clamped(_ frame: CGRect, on screen: CGRect) -> CGRect {
        let x = max(screen.minX, min(screen.maxX - frame.width, frame.minX))
        let y = max(screen.minY, min(screen.maxY - frame.height, frame.minY))
        return CGRect(x: x.rounded(), y: y.rounded(), width: frame.width, height: frame.height)
    }

    /// When the input has no AX geometry, estimate the centered conversation column.
    /// Place the pet above the input in narrow windows to avoid the Send button.
    static func frame(window: CGRect, composer: CGRect?, screen: CGRect,
                      size: CGSize, prefs: Preferences, transparentEdge: CGFloat) -> CGRect {
        let inset = prefs.customInset
        let isLeft = prefs.left
        let sideBar: CGFloat = window.width >= 950 ? 248 : 0
        let body = CGRect(x: window.minX + sideBar, y: window.minY,
                          width: window.width - sideBar, height: window.height)
        let width = min(body.width - 40, 760)
        let box = composer?.insetBy(dx: -14, dy: -12)
            ?? CGRect(x: body.midX - width / 2, y: window.minY + 48, width: width, height: 104)
        let sideX = isLeft ? box.minX - size.width + transparentEdge - 3
                           : box.maxX - transparentEdge + 3
        let fits = sideX >= body.minX && sideX + size.width <= body.maxX
        let margin = inset ?? 14
        let reference = inset == nil ? body : window
        let corner = isLeft ? reference.minX + margin : reference.maxX - margin - size.width
        let x = inset == nil && fits ? sideX : corner
        let y = prefs.bottomOffset.map { window.minY + $0 } ?? (fits ? box.minY : box.maxY + 8)
        let inWindow = clamped(CGRect(origin: CGPoint(x: x, y: y), size: size), on: window)
        return clamped(inWindow, on: screen)
    }
}

struct Playback {
    private(set) var time = 0.0
    private(set) var speed = 0.5
    private(set) var angle = 0.0
    private var boost = 0.0
    private var turns = 0.0
    private var lastPoke = -Double.infinity
    private var clicks = 0

    mutating func poke(at now: Double, spin: Bool) -> Bool {
        clicks = now - lastPoke < 0.75 ? clicks + 1 : 1
        lastPoke = now
        guard clicks >= 2 else { return false }
        boost = min(7.0, boost + 1.6)
        if spin { turns = min(3, turns + 1) }
        return true
    }

    mutating func advance(dt: Double, now: Double, duration: Double, target: Double,
                          spin: Bool, continuous: Bool = false) {
        let t = min(0.12, max(0.0, dt))
        if now - lastPoke > 1.3 { boost *= exp(-t * 3.6) }
        if boost < 0.01 { boost = 0 }
        speed += (min(10, target + boost) - speed) * (1 - exp(-t * 6))
        if speed < 0.002 { speed = 0 }
        time = (time + t * speed).truncatingRemainder(dividingBy: duration)
        if continuous {
            // At 1×, one full rotation takes two seconds regardless of GIF loop length.
            turns = 0
            angle = (angle + t * speed * .pi).truncatingRemainder(dividingBy: 2 * .pi)
            return
        }
        if !spin { turns = 0 }
        if turns > 0 {
            let delta = min(turns, t * (1.25 + boost * 0.25))
            turns -= delta
            angle += delta * 2 * Double.pi
        }
        if turns <= 0 { angle = 0 }
    }
}
