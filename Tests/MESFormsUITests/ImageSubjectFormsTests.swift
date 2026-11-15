import Foundation
import MESCore
@testable import MESFormsUI
@testable import MockEngineCore
import Testing

// MESFormsUI for a matte's subject (RFC 0011) and image.locate (RFC 0010): the subject as a choice of a box (the `box`
// widget) or points (rows), a form that follows the offers, and what it says before sending.

@Suite("MESFormsUI: a matte's subject, and locate", .serialized)
@MainActor
struct ImageSubjectFormsTests {
    @Test("subject is a choice of a box, drawn as the box widget, or points, a row each")
    func widgets() {
        let field = FormSchema.fields(of: MockImageEngine.descriptor(ImageProfile.matte).params).first { $0.name == "subject" }
        guard case .choice(let variants)? = field?.widget else { Issue.record("subject isn't a choice"); return }
        #expect(variants.map(\.title) == ["Box", "Points"])
        #expect(variants[0].fields.map(\.widget) == [.box] && variants[1].fields.map(\.widget) == [.points])
        #expect(FormSchema.variantIndex(of: ["box": Fixtures.box], in: variants) == 0)
        #expect(FormSchema.variantIndex(of: ["points": [ImagePoint(x: 0.2, y: 0.3).json]], in: variants) == 1)
        #expect(PointsEditor.next(after: []) == ["x": 0.5, "y": 0.5, "label": "include"])
        #expect(PointsEditor.next(after: [ImagePoint(x: 0.2, y: 0.3).json])["label"] == "exclude")
        // locate's count is a stepper to the mock's eight boxes.
        let count = FormSchema.fields(of: MockImageEngine.descriptor(ImageProfile.locate).params).first { $0.name == "count" }
        #expect(count?.widget == .stepper(1...8) && count?.defaultValue == 1)
    }

    @Test("The form follows the offers: a subject only where one takes it, and what an engine would refuse is said first")
    func followsOffers() {
        let form = OperationFormModel(descriptor: MockImageEngine.descriptor(ImageProfile.matte))
        func shown() -> Set<String> { Set(form.fields.filter(form.shows).map(\.name)) }
        #expect(shown() == ["outputs", "subject"] && form.issues.isEmpty)
        form.model = "mock-matte-plain"
        #expect(shown() == ["outputs"])
        // A subject on the model that takes none: it shows, so it can be cleared, and the form says why.
        form.setValue(["box": Fixtures.box], at: ["subject"])
        #expect(shown() == ["outputs", "subject"])
        #expect(form.issues["subject"] == "Mock matte, no subject cuts out everything it finds and takes no subject: clear it.")
        form.model = "mock"
        #expect(form.issues["subject"] == nil && form.request().params?["subject"] == ["box": Fixtures.box])
        form.setValue(["points": [ImagePoint(x: 0.2, y: 0.3, include: false).json]], at: ["subject"])
        #expect(form.issues["subject"]?.contains("at least one include") == true)
        form.setValue(["box": ["x": 0.8, "y": 0, "width": 0.5, "height": 1]], at: ["subject"])
        #expect(form.issues["subject"]?.contains("subject.box must have some area") == true)
    }
}

private enum Fixtures {
    static let box: JSONValue = ["x": 0.1, "y": 0.2, "width": 0.3, "height": 0.4]
}
