import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import MESCore
import MockEngineCore
import UniformTypeIdentifiers

/// The JSON Schemas of `schemas/v0`, bundled (a test keeps the copy identical to the repo's).
public struct Schemas: Sendable {
    let root: URL
    let loader = SchemaLoader()

    public init() {
        root = Bundle.module.url(forResource: "schemas", withExtension: nil)!.appendingPathComponent("v0")
    }

    /// Issues validating `value` against `target` (`base/job.schema.json`, optionally `#/$defs/…`).
    public func issues(_ value: JSONValue, _ target: String) -> [SchemaValidator.Issue] {
        let parts = target.split(separator: "#", maxSplits: 1).map(String.init)
        let url = root.appendingPathComponent(parts[0])
        guard let document = loader.load(url) else { return [.init(path: "$", message: "no schema \(target)")] }
        var node = document
        if parts.count > 1 { for key in parts[1].split(separator: "/") { node = node[String(key)] ?? .null } }
        return SchemaValidator(loader: loader).validate(value, against: node, in: document, base: url)
    }

    public func require(_ value: JSONValue, _ target: String, _ what: String) throws {
        let found = issues(value, target)
        try check(found.isEmpty, "\(what) doesn't match \(target): \(found.prefix(3).map(\.description).joined(separator: "; "))")
    }

    public func require(_ body: Data, _ target: String, _ what: String) throws {
        guard let value = try? MESJSON.decoder.decode(JSONValue.self, from: body) else {
            throw Failure("\(what) isn't JSON: \(String(decoding: body.prefix(200), as: UTF8.self))")
        }
        try require(value, target, what)
    }
}

/// Test media, made in memory: no files ship with the suite.
public enum Fixtures {
    /// An opaque sRGB gradient, as PNG.
    public static func png(width: Int = 64, height: Int = 48) -> Data {
        draw(width: width, height: height, space: CGColorSpace(name: CGColorSpace.sRGB)!) { x, y in
            (UInt8(x * 255 / max(1, width - 1)), UInt8(y * 255 / max(1, height - 1)), 96, 255)
        }
    }

    /// A red ball on white (Mesh §6), 256×256, as PNG; with `transparent`, the ball cut out on a transparent background.
    public static func ball(size: Int = 256, transparent: Bool = false) -> Data {
        draw(width: size, height: size, space: CGColorSpace(name: CGColorSpace.sRGB)!) { x, y in
            let dx = Double(x - size / 2), dy = Double(y - size / 2), r = Double(size) * 0.35
            let d = (dx * dx + dy * dy).squareRoot()
            guard d <= r else { return transparent ? (0, 0, 0, 0) : (255, 255, 255, 255) }
            let shade = 1 - 0.5 * (d / r)
            return (UInt8(220 * shade + 30), UInt8(40 * shade), UInt8(40 * shade), 255)
        }
    }

    /// Two balls on white, 256×128 (Image §5): a red one on the left and a blue one on the right, each 80 px across, well
    /// apart. `image.locate` finds two things in it, and `image.matte` with a subject keeps one.
    public static func twoBalls() -> Data {
        draw(width: 256, height: 128, space: CGColorSpace(name: CGColorSpace.sRGB)!) { x, y in
            for (cx, color) in [(64, (UInt8(215), UInt8(40), UInt8(40))), (192, (UInt8(40), UInt8(70), UInt8(215)))] {
                let dx = Double(x - cx), dy = Double(y - 64)
                if dx * dx + dy * dy <= 40 * 40 { return (color.0, color.1, color.2, 255) }
            }
            return (255, 255, 255, 255)
        }
    }

    /// In `twoBalls()`: a box around the left ball with room to spare, a point on each ball, and the square well inside
    /// each ball where a mask is read (as `(x0, y0, x1, y1)` in pixels).
    public static let leftBallBox = SubjectBox(x: 0.0625, y: 0.125, width: 0.375, height: 0.75)
    public static let leftBallPoint = ImagePoint(x: 0.25, y: 0.5), rightBallPoint = ImagePoint(x: 0.75, y: 0.5, include: false)
    public static let leftBallCore = (x0: 44, y0: 44, x1: 84, y1: 84), rightBallCore = (x0: 172, y0: 44, x1: 212, y1: 84)

    /// A plain white picture: nothing to find (Image §3.4).
    public static func blank(width: Int = 64, height: Int = 48) -> Data {
        draw(width: width, height: height, space: CGColorSpace(name: CGColorSpace.sRGB)!) { _, _ in (255, 255, 255, 255) }
    }

    /// A 1,280-face textured sphere, 1 m across, as GLB (Mesh §6): the mesh input.
    public static func glb() throws -> Data { try MockMeshEngine.sphereGLB(faces: 1280) }

    /// The body a part is made for (Mesh §6, RFC 0009): a small VRM 1.0 figure, 1.57 m tall, standing on the ground and
    /// facing +Z, whose head bone is `J_Bip_C_Head`.
    public static func body() throws -> Data { try MockMeshEngine.bodyGLB() }

    /// The box of the ball in `ball()` (Mesh §6): the `subject_box` the suite sends.
    public static let ballBox = SubjectBox(x: 0.15, y: 0.15, width: 0.7, height: 0.7)

    /// The same picture in Display P3, with its profile embedded (IMAGE-006).
    public static func displayP3PNG(width: Int = 64, height: Int = 48) -> Data {
        draw(width: width, height: height, space: CGColorSpace(name: CGColorSpace.displayP3)!) { x, y in
            (UInt8(x * 255 / max(1, width - 1)), 40, UInt8(y * 255 / max(1, height - 1)), 255)
        }
    }

    /// An 8-bit grey mask: black (keep) on the left half, white (change) on the right.
    public static func mask(width: Int = 64, height: Int = 48) -> Data {
        let space = CGColorSpaceCreateDeviceGray()
        var pixels = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height { for x in 0..<width where x >= width / 2 { pixels[y * width + x] = 255 } }
        let image = pixels.withUnsafeMutableBytes { buffer -> CGImage in
            let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            return ctx.makeImage()!
        }
        return encode(image, type: .png)
    }

    /// A JPEG stored `storedWidth × storedHeight` with EXIF orientation 6 (rotate 90° clockwise to view), so it displays
    /// `storedHeight × storedWidth` (IMAGE-005).
    public static func orientedJPEG(storedWidth: Int = 64, storedHeight: Int = 32) -> Data {
        let data = draw(width: storedWidth, height: storedHeight, space: CGColorSpace(name: CGColorSpace.sRGB)!) { x, _ in
            x < storedWidth / 4 ? (255, 0, 0, 255) : (200, 200, 200, 255)
        }
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        return encode(image, type: .jpeg, properties: [kCGImagePropertyOrientation: 6, kCGImageDestinationLossyCompressionQuality: 0.95])
    }

    static func draw(width: Int, height: Int, space: CGColorSpace,
                     _ pixel: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) -> Data {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let (r, g, b, a) = pixel(x, y)
                let i = (y * width + x) * 4
                bytes[i] = r; bytes[i + 1] = g; bytes[i + 2] = b; bytes[i + 3] = a
            }
        }
        let image = bytes.withUnsafeMutableBytes { buffer -> CGImage in
            let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            return ctx.makeImage()!
        }
        return encode(image, type: .png)
    }

    static func encode(_ image: CGImage, type: UTType, properties: [CFString: Any] = [:]) -> Data {
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, properties as CFDictionary)
        CGImageDestinationFinalize(dest)
        return out as Data
    }
}

extension Fixtures {
    /// Speech-like audio: tone bursts with gaps, as a WAV. `bits` 16, 24 or 32 (32 is IEEE float).
    public static func wav(seconds: Double = 2, rate: Int = 24000, channels: Int = 1, bits: Int = 16) -> Data {
        let mono = speechLike(seconds: seconds, rate: rate)
        var pcm = Data()
        for s in mono {
            for _ in 0..<channels {
                switch bits {
                case 24:
                    let v = Int32(s * 8_388_607)
                    pcm.append(contentsOf: [UInt8(v & 0xff), UInt8((v >> 8) & 0xff), UInt8((v >> 16) & 0xff)])
                case 32: withUnsafeBytes(of: s.bitPattern.littleEndian) { pcm.append(contentsOf: $0) }
                default: withUnsafeBytes(of: Int16(s * 32767).littleEndian) { pcm.append(contentsOf: $0) }
                }
            }
        }
        return WAVFile(sampleRate: rate, channels: channels, bitsPerSample: bits, format: bits == 32 ? .float : .int, pcm: pcm).data
    }

    /// The same audio as FLAC, written by AVFoundation (Audio §1.1: engines MUST accept FLAC).
    public static func flac(seconds: Double = 2, rate: Int = 24000) throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mes-conformance-\(UUID().uuidString).flac")
        defer { try? FileManager.default.removeItem(at: url) }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: Double(rate), AVNumberOfChannelsKey: 1,
                                       AVLinearPCMBitDepthKey: 16]
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1)!
        let mono = speechLike(seconds: seconds, rate: rate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(mono.count))!
        buffer.frameLength = AVAudioFrameCount(mono.count)
        for (i, s) in mono.enumerated() { buffer.floatChannelData![0][i] = s }
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buffer)
        }
        return try Data(contentsOf: url)
    }

    static func speechLike(seconds: Double, rate: Int) -> [Float] {
        let n = Int(seconds * Double(rate))
        return (0..<n).map { i in
            let t = Double(i) / Double(rate)
            let word = Int(t / 0.3), inWord = t.truncatingRemainder(dividingBy: 0.3) < 0.22
            let hz = 180 + Double(word % 3) * 20
            return inWord ? Float(0.3 * sin(2 * .pi * hz * t)) : 0
        }
    }
}

/// A decoded output image: its pixels in sRGB RGBA8, and what its file says about itself.
public struct DecodedImage: Sendable {
    public let width: Int
    public let height: Int
    public let rgba: [UInt8]
    public let bitsPerComponent: Int
    public let isGrey: Bool
    public let hasAlpha: Bool
    /// The embedded profile's name, if any.
    public let profile: String?
    /// The EXIF orientation the file carries (1 when none).
    public let orientation: Int

    public init(_ data: Data) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure("The output isn't a readable image.") }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        let rotated = orientation >= 5
        width = rotated ? image.height : image.width
        height = rotated ? image.width : image.height
        bitsPerComponent = image.bitsPerComponent
        isGrey = image.colorSpace?.model == .monochrome
        hasAlpha = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        profile = props[kCGImagePropertyProfileName] as? String
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let ctx = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        rgba = pixels
    }

    /// The mean of one channel (0 red … 3 alpha) over a pixel rectangle, 0 to 255.
    public func mean(channel: Int, in r: (x0: Int, y0: Int, x1: Int, y1: Int)) -> Double {
        var total = 0, n = 0
        for y in max(0, r.y0)..<min(height, r.y1) { for x in max(0, r.x0)..<min(width, r.x1) { total += Int(rgba[(y * width + x) * 4 + channel]); n += 1 } }
        return n > 0 ? Double(total) / Double(n) : 0
    }

    public func pixel(_ x: Int, _ y: Int) -> [UInt8] {
        let i = (y * width + x) * 4
        return Array(rgba[i..<(i + 4)])
    }
}

extension Fixtures {
    /// The suite's video input (Video §6): 128×96, 17 frames (8 · 2 + 1) at 24 fps, with a 48 kHz stereo AAC track, as
    /// MP4. A bar crosses a coloured field, so frames differ. `marked` puts the AI-content disclosure in its comment item
    /// (Video §1.9), for checking that transformations keep it.
    public static func mp4(codec: Clips.Codec = .h264, marked: Bool = false, frames: Int = 17) async throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mes-conformance-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        try await Clips.write(clip(frames: frames, marked: marked), to: url, codec: codec)
        return try Data(contentsOf: url)
    }

    /// Somebody drawn from shapes, waving one arm and then the other (Motion §6): 240×320, 36 frames at 24 fps, no audio.
    public static func person() async throws -> Data { try await mp4(of: DrawnPeople.clip()) }

    /// A clip as MP4.
    static func mp4(of clip: Clip) async throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mes-conformance-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        try await Clips.write(clip, to: url)
        return try Data(contentsOf: url)
    }

    /// The fixture as frames, for comparing an output's kept frames with it.
    public static func clip(frames: Int = 17, marked: Bool = false) -> Clip {
        let (w, h, fps) = (128, 96, 24.0)
        let pictures = (0..<frames).map { Clips.synthetic(width: w, height: h, color: (30, 110, 190), t: Double($0) / Double(max(1, frames - 1))) }
        let n = Int((Double(frames) / fps * 48_000).rounded())
        let audio = (0..<n).flatMap { i -> [Float] in
            let s = Float(0.2 * sin(2 * Double.pi * 330 * Double(i) / 48_000))
            return [s, s * 0.8]
        }
        return Clip(width: w, height: h, fps: fps, frames: pictures, audio: audio,
                    comment: marked ? VideoProfile.disclosure(model: "the conformance fixture") : nil)
    }
}
