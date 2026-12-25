import Foundation
import MESCore

// Motion forms that follow the offers (Motion §4.1, RFC 0016): whom to follow and the lens only where an offer takes them,
// the cameras the offers list, and what an engine would refuse, said before sending.
extension OperationFormModel {
    typealias TP = MotionProfile.Param
    typealias TK = MotionProfile.SupportsKey

    /// Whether a Motion field belongs on the form. A field that holds a value always shows.
    func motionShows(_ field: FormField) -> Bool {
        guard values[field.name] == nil else { return true }
        switch field.name {
        case TP.subject: return anyOffer(TK.subject)
        case TP.fov: return anyOffer(TK.fov)
        case TP.camera: return offered(TK.camera, absent: [MotionProfile.Camera.still]).count > 1
        default: return true
        }
    }

    /// The camera picker with the cameras the request's offers list.
    func motionNarrowed(_ field: FormField) -> FormField {
        guard field.name == TP.camera, case .picker(let options) = field.widget else { return field }
        let made = offered(TK.camera, absent: [MotionProfile.Camera.still])
        var f = field
        f.widget = .picker(options.filter { $0.stringValue.map(made.contains) ?? false })
        return f
    }

    /// What an engine would refuse in the Motion fields, said before sending (§3.1, §4), by parameter.
    var motionIssues: [String: String] {
        guard descriptor.profile == MotionProfile.id else { return [:] }
        var out: [String: String] = [:]
        let start = values[TP.start]?.numberValue ?? 0, end = values[TP.end]?.numberValue
        if let end, end <= start { out[TP.end] = "The end must come after the start." }
        else if let end, let most = candidateOffers.map({ $0.limits?.value(MotionProfile.maxDuration) ?? .infinity }).max(), end - start > most {
            out[TP.end] = "At most \(Int(most)) s in one go: this is \(FormSchema.display(.number(end - start))) s."
        }
        if let subject = values[TP.subject] {
            if let problem = MotionSubject.problem(subject) { out[TP.subject] = problem }
            else if let at = MotionSubject(subject)?.timeSeconds, at < start || at > end ?? .infinity { out[TP.subject] = "That moment is outside the part you chose." }
            else if model != nil, let m = effectiveModel, m.supports(TK.subject)?.boolValue != true { out[TP.subject] = "\(m.title) picks the person itself: clear it." }
        }
        if values[TP.fov] != nil, model != nil, let m = effectiveModel, m.supports(TK.fov)?.boolValue != true { out[TP.fov] = "\(m.title) works the lens out itself: clear it." }
        if let camera = values[TP.camera]?.stringValue, !offered(TK.camera, absent: [MotionProfile.Camera.still]).contains(camera) {
            out[TP.camera] = "No model here takes a \(camera) camera."
        }
        return out
    }
}
