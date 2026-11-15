import Foundation
import MESCore

// A matte's subject in forms (Image §3.3, RFC 0011): the form follows the offers, showing `subject` only where an offer
// takes one and saying before sending what an engine would refuse. The box is a `box` widget (Base §6.1), so
// `ImageBoxPicker` draws it on the picture, bound to the subject's `box`; the points are rows.

extension OperationFormModel {
    /// The forms of subject an offer of `image.matte` takes (`supports.subject`).
    static func subjectForms(_ offer: ModelOffer) -> [String] {
        offer.supports(ImageProfile.SupportsKey.subject)?.arrayValue?.compactMap(\.stringValue) ?? []
    }

    /// Whether an Image field belongs on the form: a matte's `subject` only where an offer the request may run on takes
    /// one. A field that holds a value always shows.
    func imageShows(_ field: FormField) -> Bool {
        guard descriptor.operation == ImageProfile.matte, field.name == ImageProfile.Param.subject, values[field.name] == nil else { return true }
        return candidateOffers.contains { !Self.subjectForms($0).isEmpty }
    }

    /// What an engine would refuse in a matte's subject, said before sending (§3.3), by parameter.
    var imageIssues: [String: String] {
        guard descriptor.operation == ImageProfile.matte, let value = values[ImageProfile.Param.subject] else { return [:] }
        if let problem = ImageSubject.problem(value) { return [ImageProfile.Param.subject: problem] }
        guard let subject = ImageSubject(value) else { return [:] }
        let what = subject.form == "box" ? "a subject box" : "subject points"
        if model != nil, let m = effectiveModel, !Self.subjectForms(m).contains(subject.form) {
            return [ImageProfile.Param.subject: Self.subjectForms(m).isEmpty ? "\(m.title) cuts out everything it finds and takes no subject: clear it."
                : "\(m.title) doesn't take \(what)."]
        }
        if !candidateOffers.contains(where: { Self.subjectForms($0).contains(subject.form) }) {
            return [ImageProfile.Param.subject: "No model here takes \(what)."]
        }
        return [:]
    }
}
