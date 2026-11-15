import Foundation
@testable import MESCore
import Testing

// RFC 0010 and RFC 0011 in MESCore: a matte's subject (a box or points), what `image.locate` finds, and the table and
// vocabulary that carry them.

@Suite("MESCore: image.locate's boxes and image.matte's subject")
struct ImageRegionsTests {
    let box: JSONValue = ["x": 0.1, "y": 0.2, "width": 0.3, "height": 0.4]
    let on: JSONValue = ["x": 0.25, "y": 0.5, "label": "include"], off: JSONValue = ["x": 0.75, "y": 0.5, "label": "exclude"]

    @Test("The table has image.locate and matte's subject; the vocabulary defines them")
    func table() {
        let locate = ImageProfile.operations.operations[ImageProfile.locate]
        #expect(locate?.inputs["image"]?.required == true && locate?.inputs["prompt"]?.required == true)
        #expect(locate?.inputs["prompt"]?.kind == .text && locate?.outputs["boxes"]?.kind == .data)
        #expect(locate?.outputs["boxes"]?.valueSchema == "vocabulary.schema.json#/$defs/boxes")
        #expect(locate?.vocabulary == ["count", "seed"])
        let count = ImageProfile.vocabularySchema("count", operation: ImageProfile.locate)
        #expect(count?["maximum"] == 64 && count?["default"] == 1)
        // Other operations' count is unchanged.
        #expect(ImageProfile.vocabularySchema("count", operation: "image.generate")?["maximum"] == 8)
        #expect(ImageProfile.operations.operations[ImageProfile.matte]?.vocabulary == ["outputs", "subject"])
        let subject = ImageProfile.vocabularySchema("subject", operation: ImageProfile.matte)
        #expect(subject?["oneOf"]?.arrayValue?.count == 2)
        // The references are inlined, so the definition can sit in a descriptor.
        #expect(subject?["oneOf"]?.arrayValue?[0]["properties"]?["box"]?["required"] == ["x", "y", "width", "height"])
        #expect(subject?["oneOf"]?.arrayValue?[1]["properties"]?["points"]?["items"]?["properties"]?["label"]?["enum"] == ["include", "exclude"])
        #expect(ImageProfile.vocabulary["$defs"]?["located_box"]?["required"] == ["x", "y", "width", "height"])
    }

    @Test("A subject is a box or points: one form, a box inside the image, points with an include")
    func subject() {
        #expect(ImageSubject(["box": box]) == .box(SubjectBox(x: 0.1, y: 0.2, width: 0.3, height: 0.4)))
        #expect(ImageSubject(["points": [on, off]]) == .points([ImagePoint(x: 0.25, y: 0.5), ImagePoint(x: 0.75, y: 0.5, include: false)]))
        #expect(ImageSubject(["box": box])?.form == "box" && ImageSubject(["points": [on]])?.form == "points")
        #expect(ImageSubject(["points": [on, off]])?.json == ["points": [on, off]] && ImageSubject(["box": box])?.json == ["box": box])
        let bad: [(JSONValue?, String)] = [
            (nil, "subject is {box"), ([:], "subject is {box"), ("left", "subject is {box"),
            (["box": box, "points": [on]], "not both"),
            (["text": "the character"], "not 'text'"),
            (["box": ["x": 0.8, "y": 0.1, "width": 0.4, "height": 0.5]], "subject.box must have some area"),
            (["box": ["x": 0.2, "y": 0.2, "width": 0, "height": 0.5]], "subject.box must have some area"),
            (["box": ["x": 0.2, "y": 0.2, "width": 0.3]], "subject.box is {x, y, width, height}"),
            (["points": []], "at least one"),
            (["points": [off]], "at least one include"),
            (["points": [["x": 1.2, "y": 0.5, "label": "include"]]], "x and y from 0 to 1"),
            (["points": [["x": 0.2, "y": 0.5, "label": "maybe"]]], "include or exclude"),
            (["points": [["x": 0.2, "y": 0.5]]], "include or exclude"),
        ]
        for (value, words) in bad {
            #expect(ImageSubject.problem(value)?.contains(words) == true, "\(String(describing: value)): \(ImageSubject.problem(value) ?? "no problem")")
            #expect(ImageSubject(value) == nil)
        }
    }

    @Test("Located boxes read from JSON; served ones are inside the image, best first, at most count")
    func located() {
        let found = LocatedBox(["x": 0.1, "y": 0.2, "width": 0.3, "height": 0.4, "label": "the head", "score": 0.9])
        #expect(found == LocatedBox(box: SubjectBox(x: 0.1, y: 0.2, width: 0.3, height: 0.4), label: "the head", score: 0.9))
        #expect(found?.json == ["x": 0.1, "y": 0.2, "width": 0.3, "height": 0.4, "label": "the head", "score": 0.9])
        #expect(LocatedBox(box)?.label == nil && LocatedBox(box)?.score == nil && LocatedBox(box)?.json == box)
        #expect(LocatedBox(["x": 0.1, "y": 0.2, "width": 0.3]) == nil)
        #expect(LocatedBox(["x": 0.1, "y": 0.2, "width": 0.3, "height": 0.4, "score": "high"]) == nil)
        #expect(LocatedBox(["x": 0.1, "y": 0.2, "width": 0.3, "height": 0.4, "area": 1]) == nil)
        #expect(LocatedBox.list([box, box])?.count == 2 && LocatedBox.list([]) == [] && LocatedBox.list(box) == nil && LocatedBox.list([box, "x"]) == nil)

        func b(_ x: Double, _ w: Double, _ score: Double?) -> LocatedBox { LocatedBox(box: SubjectBox(x: x, y: 0.1, width: w, height: 0.5), score: score) }
        let served = LocatedBox.served([b(0.1, 0.2, 0.3), b(0.9, 0.4, 0.8), b(1.2, 0.2, 0.99), b(-0.1, 0.3, 1.4), b(0.5, 0, 0.7)], count: 3)
        // One past the right edge is cut to it, one outside is dropped, one with no area is dropped, a score over 1 is 1.
        #expect(served.map(\.score) == [1, 0.8, 0.3])
        #expect(served.allSatisfy { $0.box.problem == nil })
        #expect(served[0].box.x == 0 && abs(served[0].box.width - 0.2) < 1e-12 && served[0].box.height == 0.5)
        #expect(abs(served[1].box.width - 0.1) < 1e-12 && served[1].box.x == 0.9)
        #expect(LocatedBox.served([b(0.1, 0.2, 0.3), b(0.4, 0.2, 0.8)], count: 1).map(\.score) == [0.8])
        // Without scores the engine's order stands.
        #expect(LocatedBox.served([b(0.5, 0.2, nil), b(0.1, 0.2, nil)], count: 8).map(\.box.x) == [0.5, 0.1])
        #expect(LocatedBox.served([], count: 4).isEmpty)
    }

    @Test("Boxes overlap by intersection over union, and say what is inside them")
    func overlap() {
        let a = SubjectBox(x: 0, y: 0, width: 0.5, height: 0.5)
        #expect(a.overlap(a) == 1 && a.overlap(SubjectBox(x: 0.5, y: 0.5, width: 0.5, height: 0.5)) == 0)
        #expect(abs(a.overlap(SubjectBox(x: 0.25, y: 0, width: 0.5, height: 0.5)) - 1.0 / 3) < 1e-12)
        #expect(a.contains(x: 0.25, y: 0.25) && !a.contains(x: 0.75, y: 0.25))
        #expect(SubjectBox(x: 0.9, y: 0.9, width: 0.3, height: 0.3).clipped?.problem == nil && SubjectBox(x: 1.1, y: 0, width: 0.2, height: 1).clipped == nil)
    }

    @Test("A job result's boxes are its boxes output")
    func result() throws {
        let json = """
        {"outputs": [{"index": 0, "name": "boxes", "kind": "data", "media_type": "application/json", "bytes": 60, "sha256": "\(String(repeating: "a", count: 64))",
          "href": "/mes/v0/jobs/job_1/outputs/0", "value": [{"x": 0.1, "y": 0.2, "width": 0.3, "height": 0.4, "score": 0.5}]}],
         "effective": {"count": 1},
         "provenance": {"engine": {"id": "e", "name": "E", "implementation": "i", "version": "1"}, "operation": "image.locate", "profile_version": "0.1",
           "model": {"id": "m", "license": {"spdx": "MIT", "commercial_use": true}},
           "timings": {"received_at": "2026-11-15T00:00:00Z", "started_at": "2026-11-15T00:00:00Z", "finished_at": "2026-11-15T00:00:01Z", "queue_ms": 0, "run_ms": 1000}}}
        """
        let result = try MESJSON.decoder.decode(JobResult.self, from: Data(json.utf8))
        #expect(result.boxes == [LocatedBox(box: SubjectBox(x: 0.1, y: 0.2, width: 0.3, height: 0.4), score: 0.5)])
    }
}
