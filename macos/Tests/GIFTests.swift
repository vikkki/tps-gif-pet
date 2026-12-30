import Foundation
import ImageIO

@main
struct GIFTests {
    static func main() throws {
        let skins = CommandLine.arguments.count > 1
            ? URL(fileURLWithPath: CommandLine.arguments[1])
            : URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("build/Skins")
        // Median margins measured independently from the rendered loops.
        let fixtures: [(String, CGFloat, CGFloat)] = [
            ("toontail", 22, 229), ("tuxedo", 33, 26),
            ("gemini", 39, 85), ("gpt", 42, 88.5), ("glm", 36, 84),
            ("deepseek", 50.5, 89.5), ("all4", 29, 62.5)
        ]
        let supplied = try FileManager.default.contentsOfDirectory(atPath: skins.path).filter { $0.hasSuffix(".gif") }
        precondition(Set(supplied) == Set(fixtures.map { $0.0 + ".gif" }))
        for (name, left, right) in fixtures {
            try autoreleasepool {
                let url = skins.appendingPathComponent(name + ".gif")
                let clip = try GIFClip(url: url)
                let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
                let isLoaf = name == "toontail"
                let count = isLoaf ? 24 : name == "tuxedo" ? 10 : 12
                let duration = isLoaf ? 0.96 : name == "tuxedo" ? 1.0 : 0.8
                precondition(clip.frameCount == count && clip.frameCount == CGImageSourceGetCount(source))
                precondition(clip.leftInset == left && clip.rightInset == right)
                precondition(abs(clip.duration - duration) < 0.000_001)
                var elapsed = 0.0
                var ids = Set<ObjectIdentifier>()
                var catPoses = Set<Data>()
                var faces = Set<Data>()
                var bytes = 0
                for i in 0..<clip.frameCount {
                    let props = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as! [CFString: Any]
                    let gif = props[kCGImagePropertyGIFDictionary] as! [CFString: Any]
                    let delay = (gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ??
                        (gif[kCGImagePropertyGIFDelayTime] as? Double) ?? 0
                    let time = delay > 0 ? delay : 0.1
                    let t = elapsed + time / 2
                    let frame = clip.frame(at: t)
                    if isLoaf {
                        precondition(frame.width == 744 && frame.height == 560)
                        let pixels = frame.dataProvider!.data! as Data
                        var face = Data()
                        for y in 170..<362 {
                            let start = frame.bytesPerRow*y + 42*4
                            face.append(pixels[start..<(start+120*4)])
                        }
                        faces.insert(face)
                        catPoses.insert(pixels)
                    }
                    precondition(frame === clip.frame(at: t + clip.duration * 2))
                    precondition(frame === clip.frame(at: t - clip.duration))
                    precondition(ids.insert(ObjectIdentifier(frame)).inserted)
                    bytes += frame.bytesPerRow * frame.height
                    elapsed += time
                }
                precondition(abs(clip.duration - elapsed) < 0.000_001)
                precondition(clip.frame(at: 0) === clip.frame(at: clip.duration))
                precondition(clip.frame(at: 0) === clip.frame(at: .nan))
                precondition(bytes <= 48 * 1024 * 1024)
                if isLoaf {
                    precondition(catPoses.count == count && faces.count == 1, "moving tail and fixed face")
                }
                print("\(name) \(clip.frameCount) frames, \(clip.duration)s, left/right \(clip.leftInset)/\(clip.rightInset), \(bytes) bytes")
            }
        }

        let invalid = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".gif")
        defer { try? FileManager.default.removeItem(at: invalid) }
        try Data("invalid".utf8).write(to: invalid)
        precondition((try? GIFClip(url: invalid)) == nil)
        try Data(count: 12 * 1024 * 1024 + 1).write(to: invalid)
        do {
            _ = try GIFClip(url: invalid)
            preconditionFailure("Oversized file accepted")
        } catch {
            precondition(error.localizedDescription.contains("12 MiB"))
        }
        print("GIF tests passed")
    }
}
