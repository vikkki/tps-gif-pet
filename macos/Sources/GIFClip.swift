import Foundation
import CoreGraphics
import ImageIO

/// Decodes once on selection. All geometry is in *original* GIF canvas pixels,
/// even when the cached display frames have been downsampled.
final class GIFClip {
    let size: CGSize
    let duration: Double
    let leftInset: CGFloat
    let rightInset: CGFloat
    /// Diameter of the circle enclosing the visible loop, relative to its longest side.
    let rotationDiameterRatio: CGFloat
    var frameCount: Int { frames.count }
    private let frames: [CGImage]
    private let endTimes: [Double]

    private enum ClipError: LocalizedError {
        case invalid, tooLarge, tooComplex, invisible

        var errorDescription: String? {
            switch self {
            case .invalid: return String(localized: "Choose a valid GIF file on this Mac.")
            case .tooLarge: return String(localized: "Choose a GIF no larger than 12 MiB.")
            case .tooComplex: return String(localized: "This GIF is too large or has too many frames. Try a smaller or shorter animation.")
            case .invisible: return String(localized: "This GIF is fully transparent. Choose another one.")
            }
        }
    }

    init(url: URL) throws {
        let limit = 12 * 1024 * 1024
        guard url.isFileURL,
              try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw ClipError.invalid }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw ClipError.tooLarge }
        guard data.count >= 13,
              data.starts(with: "GIF89a".utf8) || data.starts(with: "GIF87a".utf8)
        else { throw ClipError.invalid }

        let width = Int(data[6]) + 256 * Int(data[7])
        let height = Int(data[8]) + 256 * Int(data[9])
        guard width > 0, height > 0 else { throw ClipError.invalid }
        guard max(width, height) <= 4096, width * height <= 8_000_000
        else { throw ClipError.tooComplex }

        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              CGImageSourceGetStatus(source) == .statusComplete
        else { throw ClipError.invalid }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { throw ClipError.invalid }
        guard count <= 1_000, count * width * height <= 192_000_000
        else { throw ClipError.tooComplex }

        // Keep the decoded loop under 48 MiB. The source and transient
        // full-resolution frames are released before playback begins.
        let budget = 48 * 1024 * 1024
        let scale = min(1, 768.0 / Double(max(width, height)),
                        sqrt(Double(budget) / Double(4 * width * height * count)))
        let w = max(1, Int(Double(width) * scale))
        let h = max(1, Int(Double(height) * scale))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        var images = [CGImage](), times = [Double]()
        var left = [Int](), right = [Int]()
        var elapsed = 0.0
        var maxDiameterSquared = 0
        for i in 0..<count {
            try autoreleasepool {
                guard let props = CGImageSourceCopyPropertiesAtIndex(source, i, options) as? [CFString: Any],
                      let image = CGImageSourceCreateImageAtIndex(source, i, options),
                      image.width == width, image.height == height,
                      let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                              bytesPerRow: w * 4, space: colorSpace, bitmapInfo: bitmapInfo)
                else { throw ClipError.invalid }
                // ImageIO handles partial rectangles and disposal modes.
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self),
                      let cached = context.makeImage() else { throw ClipError.invalid }
                images.append(cached)
                let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                    ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0
                elapsed += delay > 0 ? delay : 0.1
                times.append(elapsed)

                var minX = w, maxX = -1
                for y in 0..<h {
                    let row = pixels + y * context.bytesPerRow
                    var first = 0, last = w - 1
                    while first < w && row[4 * first + 3] < 16 { first += 1 }
                    guard first < w else { continue }
                    while last > first && row[4 * last + 3] < 16 { last -= 1 }
                    minX = min(minX, first)
                    maxX = max(maxX, last)
                    // Twice the distance from the center to the farthest pixel corner.
                    let dx = max(w - 2 * first, 2 * (last + 1) - w)
                    let dy = max(h - 2 * y, 2 * (y + 1) - h)
                    maxDiameterSquared = max(maxDiameterSquared, dx * dx + dy * dy)
                }
                if minX <= maxX {
                    left.append(minX)
                    right.append(w - maxX - 1)
                }
            }
        }
        guard !left.isEmpty else { throw ClipError.invisible }
        func median(_ samples: [Int]) -> CGFloat {
            let sorted = samples.sorted()
            let middle = sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]
            return CGFloat(middle) * 0.5 * CGFloat(width) / CGFloat(w)
        }
        size = CGSize(width: width, height: height)
        frames = images
        endTimes = times
        duration = elapsed
        leftInset = median(left)
        rightInset = median(right)
        rotationDiameterRatio = (CGFloat(maxDiameterSquared).squareRoot() + 2) / CGFloat(max(w, h))
    }

    func frame(at seconds: Double) -> CGImage {
        let t = seconds.isFinite ? seconds.truncatingRemainder(dividingBy: duration) : 0
        let phase = t < 0 ? t + duration : t
        var low = 0, high = frames.count - 1
        while low < high {
            let mid = (low + high) / 2
            if phase < endTimes[mid] { high = mid } else { low = mid + 1 }
        }
        return frames[low]
    }
}
