import Foundation
import MESCore
import MockEngineCore

/// The Motion profile 0.1 tests (MOTION-nnn, spec/profiles/motion.md §6). The person in the videos is drawn from shapes
/// (`DrawnPeople`): 1.5 s long, facing the camera, waving one arm and then the other.
enum MotionTests {
    typealias P = MotionProfile.Param
    typealias K = MotionProfile.SupportsKey

    static let seconds = 1.5

    static func applies(_ p: Probe) -> String? {
        guard p.info.profiles.contains(where: { $0.id == MotionProfile.id }) else { return "the engine doesn't offer the Motion profile" }
        return p.descriptor(MotionProfile.capture) != nil ? nil : "the engine doesn't offer \(MotionProfile.capture)"
    }

    static func flag(_ m: ModelOffer, _ key: String) -> Bool { m.supports(key)?.boolValue ?? false }
    static func cameras(_ m: ModelOffer) -> [String] { m.supports(K.camera)?.arrayValue?.compactMap(\.stringValue) ?? [MotionProfile.Camera.still] }
    static func has(_ d: Descriptor, _ param: String) -> Bool { d.params["properties"]?[param] != nil }
    static func most(_ m: ModelOffer, _ d: Descriptor) -> Double {
        min(m.limits?.value(MotionProfile.maxDuration) ?? .infinity, d.limits?.value(MotionProfile.maxDuration) ?? .infinity)
    }
    static func runnable(_ d: Descriptor) -> [ModelOffer] { d.models.filter { $0.namedOnly != true } }
    static func said(_ s: Double) -> String { String(format: "%.2f", s) }

    /// The span that makes the suite's video fit offers that read less than its 1.5 s; nil when they all take it whole.
    static func fitting(_ offers: [ModelOffer], _ d: Descriptor) -> [String: JSONValue]? {
        guard let least = offers.map({ most($0, d) }).min(), least < seconds else { return nil }
        return [P.end: .number(least)]
    }

    static func video(_ data: Data) -> RequestInput { .one(.inline(mediaType: "video/mp4", data: data)) }

    static func request(_ p: Probe, _ d: Descriptor, _ m: ModelOffer, video data: Data? = nil, _ params: [String: JSONValue] = [:]) -> JobRequest {
        let all = (params[P.end] == nil ? fitting([m], d) ?? [:] : [:]).merging(params) { $1 }
        return JobRequest(operation: d.operation, inputs: [MotionProfile.Input.video: video(data ?? p.personFixture ?? Data())], params: all, model: m.id, policy: Probe.acceptance(d))
    }

    /// The motion of a job: a VRM Animation, with its facts reported and agreeing with the file (§1.7).
    static func motion(_ p: Probe, _ job: Job) async throws -> (MotionFile, Output) {
        guard let o = job.result?.outputs.first(where: { $0.name == MotionProfile.Output.motion }) else { throw Failure("\(job.operation) returned no 'motion' output") }
        try check(o.kind == .motion && o.mediaType == MotionProfile.mediaType, "the motion is \(o.kind.rawValue) \(o.mediaType), not motion \(MotionProfile.mediaType)")
        let (_, data) = try await p.output(job, o.index)
        do { return (try MotionFile(data: data), o) } catch { throw Failure("the motion isn't a VRM Animation: \(error)") }
    }

    /// Runs, reads the motion, and confirms.
    static func capture(_ p: Probe, _ r: JobRequest) async throws -> (job: Job, file: MotionFile, output: Output) {
        let job = try await p.succeed(r)
        let (file, output) = try await motion(p, job)
        await p.confirm(job)
        return (job, file, output)
    }

    /// The error a request ends in, at submission or as its job's: the media is read only when the job starts (§3.1).
    static func ends(_ p: Probe, _ r: JobRequest, _ code: String, reason: String? = nil, param: String? = nil, _ what: String) async throws {
        let reply = try await p.wire.json("POST", "jobs", r)
        var found: (code: String?, reason: String?, param: String?)
        if reply.status == 201 {
            let job = try await p.settle(try reply.decode(Job.self))
            try check(job.outcome == .failed, "\(what) ended \(job.outcome?.rawValue ?? job.state.rawValue), not failed \(code)")
            found = (job.error?.code, job.error?.reason, job.error?.param)
        } else {
            try expect(reply, 422, code: code, what, schemas: p.schemas)
            let e = reply.json?["error"]
            found = (e?["code"]?.stringValue, e?["reason"]?.stringValue, e?["param"]?.stringValue)
        }
        try check(found.code == code, "\(what) failed \(found.code ?? "without a code"), not \(code)")
        if let reason { try check(found.reason == reason, "\(what): the reason is \(found.reason ?? "absent"), not \(reason)") }
        if let param { try check(found.param == param, "\(what): the param is \(found.param ?? "absent"), not \(param)") }
    }

    static func refuse(_ p: Probe, _ r: JobRequest, _ status: Int, _ code: String, _ what: String) async throws {
        let reply = try await p.wire.json("POST", "jobs", r)
        if reply.status == 201, let job = try? reply.decode(Job.self) { _ = try? await p.wire.send("DELETE", "jobs/\(job.id)") }
        try expect(reply, status, code: code, what, schemas: p.schemas)
    }

    /// How far, in degrees, the upper arms turn away from where they start.
    static func armSwing(_ f: MotionFile) -> Double {
        ["leftUpperArm", "rightUpperArm"].compactMap { f.turns[$0] }.flatMap { q in
            q.map { k in 2 * acos(min(1, abs(zip(k, q[0]).reduce(0) { $0 + $1.0 * $1.1 }))) * 180 / .pi }
        }.max() ?? 0
    }

    static let all: [ConformanceTest] = [
        ConformanceTest("MOTION-001", "The descriptor matches the profile table: the required input and output of the right kinds, only vocabulary parameters",
                        spec: "Motion §3, §6", applies: applies) { p in
            for d in p.operations where d.profile == MotionProfile.id {
                guard let spec = MotionProfile.operations.operations[d.operation] else { throw Failure("\(d.operation) isn't a Motion 0.1 operation (Base §6 rule 6)") }
                for (name, io) in spec.inputs {
                    guard let input = d.inputs.first(where: { $0.name == name }) else { throw Failure("\(d.operation) lacks input '\(name)'") }
                    try check(input.kind == io.kind && input.required == (io.required ?? false), "\(d.operation) input '\(name)' is \(input.required ? "a required" : "an optional") \(input.kind.rawValue)")
                }
                for input in d.inputs { try check(spec.inputs[input.name] != nil, "\(d.operation) has input '\(input.name)', which the profile doesn't define") }
                for (name, io) in spec.outputs {
                    guard let out = d.outputs.first(where: { $0.name == name }) else {
                        try check(io.required == false, "\(d.operation) lacks output '\(name)'")
                        continue
                    }
                    try check(out.kind == io.kind, "\(d.operation) output '\(name)' is \(out.kind.rawValue), not \(io.kind.rawValue)")
                    if io.required != false { try check((out.min ?? 1) >= 1, "\(d.operation) output '\(name)' may be absent") }
                }
                for out in d.outputs { try check(spec.outputs[out.name] != nil, "\(d.operation) has output '\(out.name)', which the profile doesn't define") }
                for name in (d.params["properties"]?.objectValue ?? [:]).keys where !name.hasPrefix("x-") {
                    try check(spec.vocabulary.contains(name), "\(d.operation) param '\(name)' isn't Motion vocabulary (Base §6 rule 1)")
                }
                try check((d.params["required"]?.arrayValue ?? []).isEmpty, "\(d.operation) requires a parameter; Motion requires none")
            }
            return nil
        },
        ConformanceTest("MOTION-002", "Offers' supports keys and limits have the profile's types; the descriptor lists contacts exactly when an offer makes it",
                        spec: "Motion §3.1, §4", applies: applies) { p in
            let d = p.descriptor(MotionProfile.capture)!
            if let limits = d.limits { try p.schemas.require(try JSONValue(encoding: limits), "profiles/motion/supports.schema.json#/$defs/capture_limits", "\(d.operation) limits") }
            for m in d.models {
                try p.schemas.require(.object(m.supports ?? [:]), "profiles/motion/supports.schema.json#/$defs/capture_supports", "\(m.id) supports")
                if let limits = m.limits { try p.schemas.require(try JSONValue(encoding: limits), "profiles/motion/supports.schema.json#/$defs/capture_limits", "\(m.id) limits") }
            }
            let making = d.models.filter { flag($0, K.contacts) }.count, listed = d.outputs.first { $0.name == MotionProfile.Output.contacts }
            try check((listed != nil) == (making > 0), making > 0 ? "an offer states contacts, but the descriptor lists no such output" : "the descriptor lists contacts, which no offer makes")
            if let listed, making < d.models.count { try check(listed.min == 0, "contacts' min is \(listed.min.map(String.init) ?? "absent (1)"), but \(d.models.count - making) of the offers make none") }
            return nil
        },
        ConformanceTest("MOTION-003", "A motion is a VRM Animation 1.0 by the conventions: one track per bone and the hips' way, the required bones, fingers exactly when stated",
                        spec: "Motion §1.1, §1.2", applies: applies) { p in
            let d = p.descriptor(MotionProfile.capture)!
            var notes: [String] = []
            for m in runnable(d) {
                let (_, file, o) = try await capture(p, request(p, d, m))
                let problems = file.fileProblems(fingers: flag(m, K.fingers))
                try check(problems.isEmpty, "\(m.id): \(problems.prefix(3).joined(separator: "; "))")
                notes.append("\(m.id): \(o.bones ?? 0) bones")
            }
            return Note(notes.joined(separator: "; "))
        },
        ConformanceTest("MOTION-004", "Facts and time: fps, frames, duration_s and bones are reported and the file agrees; keys from 0, evenly spaced, for the whole span",
                        spec: "Motion §1.6, §1.7, Base §10.1", applies: applies) { p in
            let d = p.descriptor(MotionProfile.capture)!
            var notes: [String] = []
            for m in runnable(d) {
                let r = request(p, d, m)
                let (_, file, o) = try await capture(p, r)
                let problems = file.timeProblems()
                try check(problems.isEmpty, "\(m.id): \(problems.prefix(3).joined(separator: "; "))")
                guard let fps = o.fps, let frames = o.frames, let duration = o.durationSeconds, let bones = o.bones else {
                    throw Failure("\(m.id)'s motion doesn't report fps, frames, duration_s and bones (Base §10.1)")
                }
                let facts = try file.facts()
                try check(facts.frames == frames && facts.bones == bones, "\(m.id): the file has \(facts.frames) keys and \(facts.bones) bones, the output says \(frames) and \(bones)")
                try check(abs(facts.fps - fps) <= 0.01 * fps, "\(m.id): the file's rate is \(facts.fps), the output says \(fps)")
                try check(abs(Double(frames) / fps - duration) <= 0.5 / fps, "\(m.id): \(frames) frames at \(fps) fps, but duration_s is \(duration)")
                let asked = r.params?[P.end]?.numberValue ?? seconds
                try check(abs(duration - asked) <= 2 / fps + 1e-6, "\(m.id): the clip is \(said(duration)) s for a span of \(said(asked)) s")
                notes.append("\(m.id): \(frames) frames at \(fps) fps")
            }
            return Note(notes.joined(separator: "; "))
        },
        ConformanceTest("MOTION-005", "Where they stand: a T-pose at rest on the floor, over the origin at the start, and facing +Z when they face the camera",
                        spec: "Motion §1.3, §1.4, §1.5", applies: applies) { p in
            let d = p.descriptor(MotionProfile.capture)!
            var notes: [String] = []
            for m in runnable(d) {
                let (_, file, _) = try await capture(p, request(p, d, m))
                let problems = file.placeProblems()
                try check(problems.isEmpty, "\(m.id): \(problems.prefix(3).joined(separator: "; "))")
                guard let way = file.facing(at: 0) else { throw Failure("\(m.id): the hips don't turn") }
                let off = atan2(way[0], way[2]) * 180 / .pi
                try check(abs(off) <= 45, "\(m.id): somebody facing the camera starts turned \(said(off))° from +Z")
                notes.append("\(m.id): \(said(off))° from +Z")
            }
            return Note(notes.joined(separator: "; "))
        },
        ConformanceTest("MOTION-006", "The span: start_s and end_s are kept and reported; end_s not above start_s is 400; past the video's end or longer than max_duration_s is 422",
                        spec: "Motion §3.1, §4.2", applies: applies) { p in
            let d = p.descriptor(MotionProfile.capture)!
            var checked: [String] = []
            guard has(d, P.start), has(d, P.end) else { return Note("the descriptor takes no span") }
            for m in runnable(d) {
                let (job, _, o) = try await capture(p, request(p, d, m, [P.start: 0.25, P.end: 1]))
                try check(abs((o.durationSeconds ?? 0) - 0.75) <= 2 / (o.fps ?? 30) + 1e-6, "\(m.id): 0.25 to 1 s gave a clip of \(said(o.durationSeconds ?? 0)) s")
                let e = job.result?.effective ?? [:]
                try check(abs((e[P.start]?.numberValue ?? -1) - 0.25) <= 0.05 && abs((e[P.end]?.numberValue ?? -1) - 1) <= 0.05, "\(m.id): effective says \(e[P.start]?.numberValue ?? -1) to \(e[P.end]?.numberValue ?? -1) s, not 0.25 to 1")
                try await refuse(p, request(p, d, m, [P.start: 1, P.end: 0.5]), 400, "invalid_request", "\(m.id): end_s below start_s")
                try await ends(p, request(p, d, m, [P.start: 1, P.end: .number(seconds + 1)]), "out_of_limits", "\(m.id): a span past the video's end")
                let limit = most(m, d)
                if limit.isFinite { try await ends(p, request(p, d, m, [P.start: 0, P.end: .number(limit + 1)]), "out_of_limits", "\(m.id): a span of \(limit + 1) s with max_duration_s \(limit)") }
                if limit <= 10 {
                    var r = request(p, d, m, video: try await Fixtures.mp4(of: DrawnPeople.clip(seconds: limit + 0.5)))
                    r.params?[P.end] = nil
                    try await ends(p, r, "out_of_limits", "\(m.id): a whole video of \(limit + 0.5) s with max_duration_s \(limit)")
                    checked.append("\(m.id) refused \(said(limit + 0.5)) s whole")
                }
            }
            return checked.isEmpty ? nil : Note(checked.joined(separator: "; "))
        },
        ConformanceTest("MOTION-007", "Nobody there: an empty room fails input_invalid with reason person_not_found; bytes that aren't a video are input_invalid",
                        spec: "Motion §3.1, §5", applies: applies) { p in
            let d = p.descriptor(MotionProfile.capture)!
            let room = try await Fixtures.mp4(of: DrawnPeople.clip(hidden: 0..<1000))
            for m in runnable(d) {
                try await ends(p, request(p, d, m, video: room), "input_invalid", reason: MotionProfile.Reason.personNotFound, param: MotionProfile.Input.video, "\(m.id): an empty room")
                try await ends(p, request(p, d, m, video: Data("this is not a video".utf8)), "input_invalid", "\(m.id): bytes that aren't a video")
            }
            return nil
        },
        ConformanceTest("MOTION-008", "subject: outside the picture is 400; refused by an offer without it; with it, that person is followed, and an empty corner is nobody; others in view are warned",
                        spec: "Motion §2, §3.1, §4.1", applies: applies) { p in
            let d = p.descriptor(MotionProfile.capture)!
            // Two people: the one on the left waves, the one on the right stands still.
            var both = DrawnPeople.clip(width: 480, others: [])
            both.frames = both.frames.indices.map { DrawnPeople.frame(width: 480, height: 320, people: [.init(phase: Double($0) / 36, at: -0.75), .init(phase: 0, at: 0.75)]) }
            let pair = try await Fixtures.mp4(of: both)
            func at(_ x: Double, _ y: Double) -> [String: JSONValue] { [P.subject: MotionSubject(timeSeconds: 0.5, x: x, y: y).json] }
            var notes: [String] = []
            for m in runnable(d) {
                if has(d, P.subject) {
                    try await refuse(p, request(p, d, m, at(1.2, 0.5)), 400, "invalid_request", "\(m.id): a subject outside the picture")
                    if flag(m, K.subject) {
                        let (job, waving, _) = try await capture(p, request(p, d, m, video: pair, at(0.26, 0.45)))
                        let (_, still, _) = try await capture(p, request(p, d, m, video: pair, at(0.74, 0.45)))
                        let subject = job.result?.effective[P.subject]
                        try check(MotionSubject(subject).map { abs($0.x - 0.26) < 0.01 } == true, "\(m.id): effective doesn't report the subject")
                        try check(armSwing(waving) > armSwing(still) + 15, "\(m.id): the one waving swings an arm \(said(armSwing(waving)))°, the one standing still \(said(armSwing(still)))°")
                        try await ends(p, request(p, d, m, at(0.03, 0.03)), "input_invalid", reason: MotionProfile.Reason.personNotFound, param: P.subject, "\(m.id): a subject in an empty corner")
                        notes.append("\(m.id) followed the one pointed at")
                    } else {
                        try await refuse(p, request(p, d, m, at(0.5, 0.45)), 422, "unsupported_parameter", "\(m.id): a subject to an offer without supports.subject")
                        notes.append("\(m.id) refused a subject")
                    }
                }
                let (job, _, _) = try await capture(p, request(p, d, m, video: pair))
                try check(job.warnings.contains { $0.code == MotionProfile.WarningCode.severalPeople }, "\(m.id): two people in view and no subject, without a several_people warning")
            }
            return Note(notes.joined(separator: "; "))
        },
        ConformanceTest("MOTION-009", "camera and fov_x_deg: what an offer doesn't support is 422; what ran is in effective",
                        spec: "Motion §3.1, §4.1", applies: applies) { p in
            let d = p.descriptor(MotionProfile.capture)!
            var notes: [String] = []
            for m in runnable(d) {
                let listed = cameras(m)
                for camera in [MotionProfile.Camera.still, MotionProfile.Camera.free] where has(d, P.camera) && !listed.contains(camera) {
                    try await refuse(p, request(p, d, m, [P.camera: .string(camera)]), 422, "unsupported_parameter", "\(m.id): a \(camera) camera")
                }
                if has(d, P.fov), !flag(m, K.fov) { try await refuse(p, request(p, d, m, [P.fov: 50]), 422, "unsupported_parameter", "\(m.id): fov_x_deg to an offer without supports.fov") }
                let (bare, _, _) = try await capture(p, request(p, d, m))
                try check(bare.result?.effective[P.camera]?.stringValue == listed.first, "\(m.id): effective.camera is \(bare.result?.effective[P.camera]?.stringValue ?? "absent"), its default is \(listed.first ?? "")")
                var params: [String: JSONValue] = [:]
                if has(d, P.camera), let last = listed.last { params[P.camera] = .string(last) }
                if has(d, P.fov), flag(m, K.fov) {
                    try check(bare.result?.effective[P.fov]?.numberValue != nil, "\(m.id) takes a field of view, but effective doesn't report the one it used")
                    params[P.fov] = 50
                }
                guard !params.isEmpty else { continue }
                let (asked, _, _) = try await capture(p, request(p, d, m, params))
                for (k, v) in params { try check(asked.result?.effective[k] == v, "\(m.id): asked for \(k) \(v), effective says \(asked.result?.effective[k].map { "\($0)" } ?? "nothing")") }
                notes.append("\(m.id): \(listed.joined(separator: ", "))\(flag(m, K.fov) ? ", a field of view" : "")")
            }
            return Note(notes.joined(separator: "; "))
        },
        ConformanceTest("MOTION-010", "contacts comes exactly when the offer states it, with the motion's fps and frames and a number for each bone in each frame",
                        spec: "Motion §3.1, §4.1", applies: applies) { p in
            let d = p.descriptor(MotionProfile.capture)!
            for m in runnable(d) {
                let job = try await p.succeed(request(p, d, m))
                let (_, o) = try await motion(p, job)
                let output = job.result?.outputs.first { $0.name == MotionProfile.Output.contacts }
                try check((output != nil) == flag(m, K.contacts), "\(m.id) \(output == nil ? "states contacts and returned none" : "returned contacts it doesn't state")")
                if let output {
                    let (_, data) = try await p.output(job, output.index)
                    try p.schemas.require(data, "profiles/motion/vocabulary.schema.json#/$defs/contacts", "\(m.id)'s contacts")
                    let contacts = try MESJSON.decoder.decode(MotionContacts.self, from: data)
                    try check(contacts.problems.isEmpty, "\(m.id): \(contacts.problems.joined(separator: "; "))")
                    try check(contacts.frames == o.frames && abs(contacts.fps - (o.fps ?? 0)) < 0.01, "\(m.id): contacts has \(contacts.frames) frames at \(contacts.fps) fps, the motion \(o.frames ?? 0) at \(o.fps ?? 0)")
                }
                await p.confirm(job)
            }
            return nil
        },
        ConformanceTest("MOTION-011", "Losing them: person_lost and effective.lost come together, in order, inside the span, and cover the time the person is gone",
                        spec: "Motion §3.1, §5", applies: applies) { p in
            let d = p.descriptor(MotionProfile.capture)!
            let gone = try await Fixtures.mp4(of: DrawnPeople.clip(hidden: 14..<24))  // 0.58 to 1 s
            var notes: [String] = []
            for m in runnable(d) {
                for (data, missing) in [(p.personFixture, false), (gone, true)] {
                    let r = request(p, d, m, video: data)
                    let (job, _, o) = try await capture(p, r)
                    let e = job.result?.effective ?? [:], frame = 1 / (o.fps ?? 30), end = r.params?[P.end]?.numberValue ?? seconds
                    let warned = job.warnings.contains { $0.code == MotionProfile.WarningCode.personLost }
                    try check(warned == (e[MotionProfile.Effective.lost] != nil), "\(m.id): \(warned ? "person_lost without effective.lost" : "effective.lost without a person_lost warning")")
                    if let value = e[MotionProfile.Effective.lost] {
                        try p.schemas.require(value, "profiles/motion/vocabulary.schema.json#/$defs/lost", "\(m.id)'s effective.lost")
                        let lost = MotionSpan.list(value) ?? []
                        try check(lost.allSatisfy { $0.end > $0.start && $0.start >= -1e-6 && $0.end <= end + 2 * frame } && zip(lost, lost.dropFirst()).allSatisfy { $0.end <= $1.start + 1e-6 },
                                  "\(m.id): the gaps aren't in order inside the span: \(lost.map { "\(said($0.start))-\(said($0.end))" })")
                    }
                    if missing, end >= 1 {
                        try check(job.result?.personLost.contains { $0.start < 0.9 && $0.end > 0.7 } == true, "\(m.id): nobody is in the room from 0.58 to 1 s, and no gap says so")
                        notes.append("\(m.id) lost them \(job.result?.personLost.map { "\(said($0.start)) to \(said($0.end)) s" }.joined(separator: ", ") ?? "")")
                    }
                }
            }
            return Note(notes.joined(separator: "; "))
        },
        ConformanceTest("MOTION-012", "Disclosure and licences: the file says ai_generated and the model; an offer's attribution is in asset.copyright",
                        spec: "Motion §1.9, §1.10, Base §10.2", applies: applies) { p in
            let d = p.descriptor(MotionProfile.capture)!
            var notes: [String] = []
            for m in runnable(d) {
                let (_, file, _) = try await capture(p, request(p, d, m))
                try check(file.glb.mesExtras["ai_generated"]?.boolValue == true, "\(m.id): asset.extras.mes.ai_generated isn't true")
                try check(file.glb.mesExtras["model"]?.stringValue?.isEmpty == false, "\(m.id): asset.extras.mes names no model")
                guard let words = m.license.attribution else { continue }
                try check(file.glb.asset["copyright"]?.stringValue?.contains(words) == true, "\(m.id): asset.copyright is \(file.glb.asset["copyright"]?.stringValue ?? "absent"), without \"\(words)\"")
                notes.append("\(m.id): \(words)")
            }
            return Note(notes.isEmpty ? "no offer needs an attribution" : notes.joined(separator: "; "))
        },
    ]
}
