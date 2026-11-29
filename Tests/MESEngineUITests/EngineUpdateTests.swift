import AppKit
import Foundation
import MESCore
@testable import MESEngineUI
import Observation
import Testing

// The engine's own update (AB-A-0305): the model's state and titles, the action, the typed "engine too old" error from
// an add, and the mark on the menu-bar icon.

@MainActor
@Suite("Engine update")
struct EngineUpdateTests {
    func console() -> EngineConsoleModel {
        EngineConsoleModel(info: EngineConsoleInfo(name: "Gaea", profile: "Image", symbol: "photo", version: "1.4.0"))
    }

    @Test("With no update there are no titles and no action; with one, the titles name the engine and the version")
    func titles() {
        let console = console()
        #expect(console.engineUpdate == nil && !console.engineUpdateStaged && !console.canUpdateEngine)
        #expect(console.engineUpdateActionTitle == nil && console.engineUpdateHeadline == nil)

        console.engineUpdate = EngineUpdate(version: "1.10.0", url: URL(string: "https://example.com/notes"))
        #expect(console.engineUpdateActionTitle == "Update to Gaea 1.10.0…")
        #expect(console.engineUpdateHeadline == "Gaea 1.10.0 is available")
        console.engineUpdateStaged = true
        #expect(console.engineUpdateHeadline == "Gaea 1.10.0 is ready to install")
    }

    @Test("The action is the engine's: one call reaches onEngineUpdate, and without it nothing happens")
    func action() {
        let console = console()
        console.engineUpdate = EngineUpdate(version: "1.10.0")
        console.updateEngine()                                    // nothing wired: no crash, no effect
        var calls = 0
        console.onEngineUpdate = { calls += 1 }
        #expect(console.canUpdateEngine)
        console.updateEngine()
        #expect(calls == 1)
    }

    @Test("Setting the action after the update is observed, so a banner already showing gains its button")
    func actionSetLater() async {
        let console = console()
        console.engineUpdate = EngineUpdate(version: "1.10.0")
        let changed = Flag()
        withObservationTracking { _ = console.canUpdateEngine } onChange: { changed.set() }
        console.onEngineUpdate = {}
        #expect(changed.value && console.canUpdateEngine)
    }

    @Test("An add that needs a newer engine throws EngineUpdateRequired with the version, and reads as a sentence")
    func tooOld() async {
        let console = console()
        console.attach(FakeConsoleBackend(modelList: []), plugins: FakePluginManager([]))
        do {
            try await console.addPlugin(repository: URL(string: "https://github.com/newer/gaea-plugin-hairdeck")!)
            Issue.record("the add should have thrown")
        } catch {
            #expect((error as? EngineUpdateRequired)?.neededVersion == "1.7.0")
            #expect(EngineConsoleModel.describe(error).contains("1.7.0"))
        }
        let worded = EngineUpdateRequired(neededVersion: "1.7.0", message: "v0.1.1 needs Gaea 1.7.0 or later: update Gaea first")
        #expect(EngineConsoleModel.describe(worded) == "v0.1.1 needs Gaea 1.7.0 or later: update Gaea first")
        #expect(console.plugins.isEmpty)
    }

    @Test("The menu-bar icon carries a mark for an update: the same size, different pixels; unchanged without one")
    func menuBarMark() throws {
        func pixels(_ image: NSImage) throws -> Data {
            let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(image.size.width) * 2,
                                                    pixelsHigh: Int(image.size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                                                    bitsPerPixel: 0))
            rep.size = image.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            image.draw(in: NSRect(origin: .zero, size: image.size))
            NSGraphicsContext.restoreGraphicsState()
            return try #require(rep.representation(using: .png, properties: [:]))
        }
        let plain = EngineStatusItemController.engineImage(symbol: "photo.stack", count: 0, failed: false)
        let same = EngineStatusItemController.engineImage(symbol: "photo.stack", count: 0, failed: false, update: false)
        let marked = EngineStatusItemController.engineImage(symbol: "photo.stack", count: 0, failed: false, update: true)
        #expect(plain.size == marked.size && marked.isTemplate)
        #expect(try pixels(plain) == pixels(same))
        #expect(try pixels(plain) != pixels(marked))
    }
}

final class Flag: @unchecked Sendable {
    private(set) var value = false
    func set() { value = true }
}
