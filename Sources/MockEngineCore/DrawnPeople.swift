import CoreGraphics
import Foundation

/// People drawn from shapes in a plain room, for Motion's tests (§6): no real person's picture is used. Apple's Vision finds
/// a person and a body pose in it, so an engine with a real model can read it too.
public enum DrawnPeople {
    /// Where the drawn person's arms and feet are: one full wave, one arm and then the other, as `phase` goes from 0 to 1.
    /// `at` is how far to the right of the middle they stand, in metres; `scale` their size against the tallest.
    public struct Person: Sendable {
        public var phase: Double, at: Double, scale: Double
        public init(phase: Double, at: Double = 0, scale: Double = 1) { self.phase = phase; self.at = at; self.scale = scale }
    }

    /// The room with `people` in it as BGRA, `width × height × 4` bytes (as a `Clip`'s frames).
    public static func frame(width w: Int, height h: Int, people: [Person]) -> [UInt8] {
        var out = [UInt8](repeating: 255, count: w * h * 4)
        out.withUnsafeMutableBytes { bytes in
            guard let c = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
            let H = Double(h), W = Double(w)
            gradient(c, (0.86, 0.86, 0.84), (0.74, 0.75, 0.76), CGPoint(x: 0, y: H), CGPoint(x: 0, y: H * 0.2))
            c.setFillColor(color(0.55, 0.47, 0.40)); c.fill(CGRect(x: 0, y: 0, width: W, height: H * 0.16))
            for p in people { draw(p, in: c, width: W, height: H) }
        }
        return out
    }

    /// A clip of one person waving, `seconds` long: the conformance suite's Motion video.
    public static func clip(width: Int = 240, height: Int = 320, fps: Double = 24, seconds: Double = 1.5, others: [Person] = [], hidden: Range<Int>? = nil) -> Clip {
        let n = Int((seconds * fps).rounded())
        return Clip(width: width, height: height, fps: fps, frames: (0..<n).map { i in
            let here = hidden?.contains(i) == true ? [] : [Person(phase: Double(i) / fps / 1.5)]
            return frame(width: width, height: height, people: here + others)
        })
    }

    typealias RGB = (Double, Double, Double)
    static func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
        CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [min(1, r), min(1, g), min(1, b), a])!
    }
    static func gradient(_ c: CGContext, _ a: RGB, _ b: RGB, _ from: CGPoint, _ to: CGPoint) {
        let colors = [color(a.0, a.1, a.2), color(b.0, b.1, b.2)] as CFArray
        c.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1])!, start: from, end: to,
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    static func draw(_ p: Person, in c: CGContext, width W: Double, height H: Double) {
        let u = H * 0.82 / 1.7 * p.scale, cx = W / 2 + p.at * u, floor = H * 0.07  // u: pixels per metre
        func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: cx + x * u, y: floor + y * u) }
        func round(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect { CGRect(origin: P(x, y), size: CGSize(width: w * u, height: h * u)) }
        /// Paints inside `path`, lit from the left.
        func paint(_ path: CGPath, _ k: RGB, lit: Double, dark: Double, _ from: CGPoint, _ to: CGPoint) {
            c.saveGState(); c.addPath(path); c.clip()
            gradient(c, (k.0 * lit, k.1 * lit, k.2 * lit), (k.0 * dark, k.1 * dark, k.2 * dark), from, to)
            c.restoreGState()
        }
        /// A limb that narrows from one end to the other: two round ends and what lies between, painted one by one.
        func limb(_ a: CGPoint, _ b: CGPoint, _ ra: Double, _ rb: Double, _ k: RGB) {
            let ra = ra * u, rb = rb * u, dx = b.x - a.x, dy = b.y - a.y, l = max(hypot(dx, dy), 1e-6), nx = -dy / l, ny = dx / l
            let side = CGMutablePath()
            side.addLines(between: [CGPoint(x: a.x + nx * ra, y: a.y + ny * ra), CGPoint(x: b.x + nx * rb, y: b.y + ny * rb),
                                    CGPoint(x: b.x - nx * rb, y: b.y - ny * rb), CGPoint(x: a.x - nx * ra, y: a.y - ny * ra)])
            side.closeSubpath()
            let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), R = max(ra, rb)
            let ends = [(a, ra), (b, rb)].map { q, r in CGPath(ellipseIn: CGRect(x: q.x - r, y: q.y - r, width: 2 * r, height: 2 * r), transform: nil) }
            for path in ends + [side] { paint(path, k, lit: 1.15, dark: 0.62, CGPoint(x: m.x - R, y: m.y), CGPoint(x: m.x + R, y: m.y)) }
        }
        let skin: RGB = (0.86, 0.66, 0.54), shirt: RGB = (0.20, 0.36, 0.62), trousers: RGB = (0.20, 0.20, 0.24), shoe: RGB = (0.12, 0.10, 0.10)
        let s = sin(p.phase * 2 * .pi)
        c.setFillColor(color(0, 0, 0, 0.25)); c.fillEllipse(in: round(-0.32, -0.05, 0.64, 0.10))
        for side in [-1.0, 1.0] {
            let lift = max(0, side * s) * 0.06
            limb(P(side * 0.09, 0.92), P(side * 0.105, 0.50 + lift), 0.085, 0.058, trousers)
            limb(P(side * 0.105, 0.50 + lift), P(side * 0.11, 0.09 + lift), 0.056, 0.040, trousers)
            limb(P(side * 0.11, 0.05 + lift), P(side * 0.135, 0.025 + lift), 0.042, 0.036, shoe)
        }
        limb(P(0, 1.36), P(0, 1.50), 0.055, 0.05, (skin.0 * 0.9, skin.1 * 0.9, skin.2 * 0.9))
        let torso = CGMutablePath()
        torso.move(to: P(-0.20, 1.38)); torso.addQuadCurve(to: P(0.20, 1.38), control: P(0, 1.46)); torso.addQuadCurve(to: P(0.15, 0.92), control: P(0.17, 1.12))
        torso.addLine(to: P(-0.15, 0.92)); torso.addQuadCurve(to: P(-0.20, 1.38), control: P(-0.17, 1.12))
        paint(torso, shirt, lit: 1.25, dark: 0.6, P(-0.2, 1), P(0.2, 1))
        for side in [-1.0, 1.0] {
            let a = 0.22 + 0.9 * max(0, side * s), b = a + 0.25  // the arm's angle from hanging, and the forearm's
            let shoulder = (side * 0.195, 1.365), elbow = (shoulder.0 + side * sin(a) * 0.28, shoulder.1 - cos(a) * 0.28)
            let wrist = (elbow.0 + side * sin(b) * 0.25, elbow.1 - cos(b) * 0.25)
            limb(P(shoulder.0, shoulder.1), P(elbow.0, elbow.1), 0.058, 0.044, shirt)
            limb(P(elbow.0, elbow.1), P(wrist.0, wrist.1), 0.040, 0.028, skin)
            limb(P(wrist.0, wrist.1), P(wrist.0 + side * sin(b) * 0.10, wrist.1 - cos(b) * 0.10), 0.034, 0.026, skin)
        }
        c.setFillColor(color(0.22, 0.14, 0.10)); c.fillEllipse(in: round(-0.095, 1.49, 0.19, 0.245))
        paint(CGPath(ellipseIn: round(-0.075, 1.475, 0.15, 0.205), transform: nil), (0.83, 0.64, 0.53), lit: 1.15, dark: 0.85, P(-0.08, 1.58), P(0.08, 1.58))
        c.setFillColor(color(0.1, 0.07, 0.06))
        for side in [-1.0, 1.0] { c.fillEllipse(in: round(side * 0.032 - 0.011, 1.578, 0.022, 0.013)); c.fill(round(side * 0.032 - 0.018, 1.603, 0.036, 0.006)) }
        c.setFillColor(color(0.66, 0.46, 0.38)); c.fill(round(-0.006, 1.538, 0.014, 0.034))
        c.setFillColor(color(0.62, 0.28, 0.27)); c.fillEllipse(in: round(-0.026, 1.507, 0.052, 0.013))
    }
}
