import Foundation
import CoreGraphics

@main
struct BehaviorTests {
    static func main() throws {
        var p = Preferences()
        precondition(p.skin == .toontail && p.mirrored == false)
        precondition(Skin.allCases.prefix(2) == [.toontail, .tuxedo])
        precondition(Skin.toontail.label == "Loaf · Cartoon Tail")
        precondition(Skin.launchChoice(in: ["app", "--skin", "toontail"]) == .toontail)
        precondition(Skin.tuxedo.label == "Tuxedo · Chibi")
        precondition(Skin.launchChoice(in: ["app", "--skin", "photocat"]) == nil)
        precondition(Skin.launchChoice(in: ["app", "--skin", "tuxedo"]) == .tuxedo)
        precondition(Skin.launchChoice(in: ["app", "--skin", "custom"]) == nil)
        precondition(Skin.launchChoice(in: ["app", "--skin", "../custom.gif"]) == nil)
        precondition(Skin.launchChoice(in: ["app", "--skin"]) == nil)
        precondition(Skin.launchChoice(in: ["app"]) == nil && !p.alwaysSpin)
        precondition(ResponseCurve.sqrt.rawValue == "平方根" && ResponseCurve.sqrt.label == "Square root")
        precondition(IdleMode.minimum.rawValue == "最低速" && IdleMode.minimum.label == "Minimum")
        var saved = p
        saved.skin = .deepseek
        saved.size = 192
        let oldData = try JSONEncoder().encode(saved)
        var legacy = try JSONSerialization.jsonObject(with: oldData) as! [String: Any]
        legacy["skin"] = "photocat"
        legacy["left"] = true
        let upgraded = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: legacy))
        precondition(upgraded.skin == .toontail && upgraded.left && upgraded.size == 192)
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(upgraded)) as! [String: Any]
        precondition(written["skin"] as? String == "toontail")
        precondition(!String(decoding: oldData, as: UTF8.self).contains("continuousSpin"))
        var restored = try JSONDecoder().decode(Preferences.self, from: oldData)
        precondition(restored.skin == .deepseek && restored.size == 192 && !restored.alwaysSpin)
        restored.skin = .tuxedo
        restored.alwaysSpin.toggle()
        let updated = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(restored))
        precondition(updated.skin == .tuxedo && updated.alwaysSpin)
        precondition(p.speed(rate: 0, active: false) == 0.5)
        precondition(p.speed(rate: nil, active: true) == 0.5)
        for curve in ResponseCurve.allCases {
            p.curve = curve
            var last = 0.0
            for i in -1...300 {
                let result = p.speed(rate: Double(i), active: true)
                precondition(result >= last && result >= p.minimum && result <= p.maximum)
                if Double(i) <= p.floor { precondition(result == p.minimum) }
                if Double(i) >= p.ceiling { precondition(result == p.maximum) }
                last = result
            }
        }
        p.idle = .pause
        precondition(p.speed(rate: 50, active: false) == 0)
        var clock = Playback()
        precondition(!clock.poke(at: 0, spin: true))
        precondition(clock.poke(at: 0.3, spin: true))
        clock.advance(dt: 0.1, now: 0.4, duration: 0.8, target: 0, spin: true)
        precondition(clock.angle > 0 && clock.speed > 0.5)
        for i in 5...95 {
            clock.advance(dt: 0.1, now: Double(i)/10, duration: 0.8, target: 0, spin: true)
            precondition(clock.time >= 0 && clock.time < 0.8)
        }
        precondition(clock.angle == 0 && clock.speed == 0)
        var looping = Playback()
        let fullTurn = 2 * Double.pi
        for i in 1...120 {
            let previous = looping.angle
            looping.advance(dt: 0.05, now: Double(i) * 0.05, duration: 1.3,
                            target: i <= 40 ? 0.5 : 2.5, spin: false, continuous: true)
            let distance = (looping.angle - previous + fullTurn).truncatingRemainder(dividingBy: fullTurn)
            precondition(abs(distance - 0.05 * looping.speed * .pi) < 1e-9)
            precondition(looping.angle >= 0 && looping.angle < fullTurn)
        }
        looping.advance(dt: 0.05, now: 6.05, duration: 1.3, target: 1.0, spin: true)
        precondition(looping.angle == 0)
        let big = CGRect(x: 0, y: 0, width: 1600, height: 1080)
        let small = CGRect(x: 240, y: 200, width: 600, height: 410)
        let box = CGRect(x: 320, y: 48, width: 760, height: 104)
        let size = CGSize(width: 116, height: 129)
        func layout(_ window: CGRect, _ composer: CGRect? = nil) -> CGRect {
            PetPosition.frame(window: window, composer: composer, screen: big,
                              size: size, prefs: p, transparentEdge: 9)
        }
        precondition(layout(big, box).minX > box.maxX)
        precondition(layout(small).minY >= small.minY + 152)
        p.dock(left: true)
        // A 248 pt sidebar leaves too little space next to this editor.
        precondition(layout(big, box).minY > box.maxY && p.mirrored)
        let centered = box.offsetBy(dx: 140, dy: 0)
        precondition(layout(big, centered).maxX < centered.minX)
        p.customInset = 20
        p.bottomOffset = 10
        precondition(layout(small).origin == CGPoint(x: 260, y: 210))
        p.dock(left: false)
        precondition(p.customInset == nil && p.bottomOffset == nil && !p.mirrored)
        precondition(big.contains(layout(small.offsetBy(dx: 1000, dy: -300))))
        p.phrases = " \n  你好！ \n \(String(repeating: "a", count: 70))"
        precondition(p.lines.count == 2 && p.lines[0] == "你好！" && p.lines[1].count == 60)
        print("Playback and layout tests passed")
    }
}
