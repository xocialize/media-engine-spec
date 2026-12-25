import Foundation
import MESCore
@testable import MESFormsUI
@testable import MockEngineCore
import SwiftUI
import Testing

// MESFormsUI for a motion from a video (RFC 0016): a form that follows the offers, and what it says before sending.

@Suite("MESFormsUI: a motion from a video", .serialized)
@MainActor
struct MotionFormsTests {
    @Test("The form follows the offers: whom to follow and a lens only where an offer takes them, the cameras they list")
    func followsOffers() async {
        let form = OperationFormModel(descriptor: await MockMotionEngine().descriptors()[0])
        func shown() -> Set<String> { Set(form.fields.filter(form.shows).map(\.name)) }
        #expect(shown() == ["start_s", "end_s", "subject", "camera", "fov_x_deg"])
        form.model = "mock-gem"
        #expect(shown() == ["start_s", "end_s", "fov_x_deg"])
        form.model = "mock-mocap-open"
        #expect(shown() == ["start_s", "end_s", "subject", "camera"])
        #expect(form.narrowed(form.fields.first { $0.name == "camera" }!).widget == .picker(["still", "free"]))
    }

    @Test("Said before sending: an end before the start, too long a part, a subject or lens the model doesn't take, a moment outside the part")
    func issues() async {
        let form = OperationFormModel(descriptor: await MockMotionEngine().descriptors()[0])
        #expect(form.issues.isEmpty)
        form.setValue(5, at: ["start_s"]); form.setValue(4, at: ["end_s"])
        #expect(form.issues["end_s"] == "The end must come after the start.")
        form.setValue(8, at: ["end_s"])
        #expect(form.issues.isEmpty)
        form.model = "mock-mocap-open"
        #expect(form.issues["end_s"]?.contains("At most 2 s") == true, "\(form.issues)")
        form.setValue(6, at: ["end_s"])
        form.setValue(["x": 0.5, "y": 0.5, "time_s": 7], at: ["subject"])
        #expect(form.issues == ["subject": "That moment is outside the part you chose."])
        form.setValue(["x": 0.5, "y": 0.5, "time_s": 5.5], at: ["subject"])
        #expect(form.issues.isEmpty)
        form.model = "mock-gem"
        #expect(form.issues == ["subject": "Mock GEM picks the person itself: clear it."])
        form.setValue(nil, at: ["subject"]); form.setValue("free", at: ["camera"])
        #expect(form.issues == ["camera": "No model here takes a free camera."])
        form.setValue(nil, at: ["camera"]); form.setValue(50, at: ["fov_x_deg"]); form.model = "mock-mocap-open"
        #expect(form.issues == ["fov_x_deg": "Mock open mocap works the lens out itself: clear it."])
    }
}
