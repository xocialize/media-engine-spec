import Foundation

/// A point on an image (Image §1.11): shares of the upright image from its top-left corner, and whether it is on the
/// thing meant (`include`) or off it (`exclude`). `image.segment`'s `points` and `image.matte`'s `subject.points`.
public struct ImagePoint: Sendable, Equatable {
    public var x: Double, y: Double
    public var include: Bool

    public init(x: Double, y: Double, include: Bool = true) { self.x = x; self.y = y; self.include = include }

    /// From `{x, y, label}`. Nil when it isn't two numbers from 0 to 1 and a label of `include` or `exclude`.
    public init?(_ value: JSONValue?) {
        guard let point = value?.objectValue, Set(point.keys) == ["x", "y", "label"],
              let x = point["x"]?.numberValue, let y = point["y"]?.numberValue, (0...1).contains(x), (0...1).contains(y),
              let label = point["label"]?.stringValue, ["include", "exclude"].contains(label) else { return nil }
        self.init(x: x, y: y, include: label == "include")
    }

    public var json: JSONValue { ["x": .number(x), "y": .number(y), "label": .string(include ? "include" : "exclude")] }
}

/// `image.matte`'s `subject` (Image §3.3, RFC 0011): the one subject to cut out, as a box around it or as points on and
/// off it.
public enum ImageSubject: Sendable, Equatable {
    case box(SubjectBox)
    case points([ImagePoint])

    /// From a request's value. Nil when `problem` says why.
    public init?(_ value: JSONValue?) {
        guard Self.problem(value) == nil, let subject = value?.objectValue else { return nil }
        if let box = SubjectBox(subject["box"]) { self = .box(box); return }
        self = .points(subject["points"]?.arrayValue?.compactMap { ImagePoint($0) } ?? [])
    }

    /// What is wrong with a request's `subject`, or nil (400 `invalid_request`): it is `{box}` or `{points}`, one form;
    /// a box has some area and lies inside the image; points are `{x, y, label}` from 0 to 1, at least one `include`.
    public static func problem(_ value: JSONValue?) -> String? {
        guard let subject = value?.objectValue, !subject.isEmpty else {
            return "subject is {box: {x, y, width, height}} or {points: [{x, y, label}]}."
        }
        if let extra = subject.keys.sorted().first(where: { $0 != "box" && $0 != "points" }) {
            return "subject takes a box or points, not '\(extra)'."
        }
        if subject.count > 1 { return "subject takes a box or points, not both." }
        if let box = subject["box"] { return SubjectBox.problem(box, named: "subject.box") }
        guard let list = subject["points"]?.arrayValue, !list.isEmpty else {
            return "subject.points is a list of {x, y, label}, at least one."
        }
        let points = list.compactMap { ImagePoint($0) }
        guard points.count == list.count else {
            return "Each of subject.points is {x, y, label}: x and y from 0 to 1 of the image, label include or exclude."
        }
        guard points.contains(where: \.include) else {
            return "subject.points needs at least one include point: exclude points alone pick no subject."
        }
        return nil
    }

    /// `box` or `points`: the form, as `supports.subject` lists it.
    public var form: String { if case .box = self { "box" } else { "points" } }

    public var json: JSONValue {
        switch self {
        case .box(let box): ["box": box.json]
        case .points(let points): ["points": .array(points.map(\.json))]
        }
    }
}

/// One thing `image.locate` found (Image §3.4, RFC 0010): its box, what the model calls it, and how sure the model is.
public struct LocatedBox: Sendable, Equatable {
    public var box: SubjectBox
    /// What the box holds, in the prompt's words, where the model says.
    public var label: String?
    /// The model's confidence, 0 to 1, where the offer gives scores.
    public var score: Double?

    public init(box: SubjectBox, label: String? = nil, score: Double? = nil) { self.box = box; self.label = label; self.score = score }

    /// From `{x, y, width, height, label?, score?}`. Nil when the four numbers aren't numbers, a label isn't a string,
    /// a score isn't a number, or there is another member.
    public init?(_ value: JSONValue?) {
        guard let found = value?.objectValue, found.keys.allSatisfy({ ["x", "y", "width", "height", "label", "score"].contains($0) }),
              let box = SubjectBox(.object(found.filter { $0.key != "label" && $0.key != "score" })) else { return nil }
        if let label = found["label"], label.stringValue == nil { return nil }
        if let score = found["score"], score.numberValue == nil { return nil }
        self.init(box: box, label: found["label"]?.stringValue, score: found["score"]?.numberValue)
    }

    /// The `boxes` output's value as boxes. Nil when it isn't a list of them.
    public static func list(_ value: JSONValue?) -> [LocatedBox]? {
        guard let items = value?.arrayValue else { return nil }
        let boxes = items.compactMap { LocatedBox($0) }
        return boxes.count == items.count ? boxes : nil
    }

    public var json: JSONValue {
        var out = box.json.objectValue ?? [:]
        if let label, !label.isEmpty { out["label"] = .string(label) }
        if let score { out["score"] = .number(score) }
        return .object(out)
    }

    /// What an engine's boxes become before they are served (§3.4): each kept inside the image, those left with no
    /// area dropped, scores held to 0–1, the list in descending score (the engine's order among equal or absent
    /// scores), and at most `count` of them.
    public static func served(_ boxes: [LocatedBox], count: Int) -> [LocatedBox] {
        let kept = boxes.compactMap { found -> LocatedBox? in
            guard let box = found.box.clipped else { return nil }
            return LocatedBox(box: box, label: found.label, score: found.score.map { min(1, max(0, $0)) })
        }
        let ordered = kept.enumerated().sorted { a, b in
            let (sa, sb) = (a.element.score ?? -1, b.element.score ?? -1)
            return sa != sb ? sa > sb : a.offset < b.offset
        }.map(\.element)
        return Array(ordered.prefix(max(0, count)))
    }
}

extension SubjectBox {
    /// What is wrong with a box sent under another name (`subject.box`), or nil: as `problem(_:)`, the message naming it.
    public static func problem(_ value: JSONValue?, named name: String) -> String? {
        guard let box = SubjectBox(value) else { return "\(name) is {x, y, width, height}, each a number from 0 to 1 of the image." }
        return box.problem == nil ? nil : "\(name) must have some area and lie inside the image (0 to 1 from its top-left corner)."
    }

    /// The part of the box inside the image, or nil when none of it is, or it has no area.
    public var clipped: SubjectBox? {
        guard [x, y, width, height].allSatisfy(\.isFinite) else { return nil }
        let x0 = min(1, max(0, x)), y0 = min(1, max(0, y))
        let x1 = min(1, max(0, x + width)), y1 = min(1, max(0, y + height))
        guard x1 > x0, y1 > y0 else { return nil }
        return SubjectBox(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// Intersection over union with another box, 0 to 1.
    public func overlap(_ other: SubjectBox) -> Double {
        let w = min(x + width, other.x + other.width) - max(x, other.x)
        let h = min(y + height, other.y + other.height) - max(y, other.y)
        guard w > 0, h > 0 else { return 0 }
        let both = w * h, either = width * height + other.width * other.height - both
        return either > 0 ? both / either : 0
    }

    /// Whether a point (shares of the image) lies in the box.
    public func contains(x px: Double, y py: Double) -> Bool { px >= x && px <= x + width && py >= y && py <= y + height }
}

extension JobResult {
    /// What `image.locate` found (Image §3.4), best first: the `boxes` output's value. Nil when the result has no such
    /// output, or its value isn't inline.
    public var boxes: [LocatedBox]? {
        LocatedBox.list(outputs.first { $0.name == ImageProfile.Output.boxes && $0.kind == .data }?.value)
    }
}
