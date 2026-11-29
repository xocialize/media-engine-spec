import DesignScaffold
import Foundation
import SwiftUI

// The engine app's own update (AB-A-0305): the engine sets `EngineConsoleModel.engineUpdate` when it learns of a newer
// version of itself, and the console shows it where it can't be missed. A banner above every page, a mark on the
// menu-bar icon and a menu item above "Open Queue" (EngineStatusItem.swift), and a button on the Add a Plugin sheet when
// a plugin needs a newer engine (`EngineUpdateRequired`). The action is the engine's: `onEngineUpdate`.

/// Thrown by `EnginePluginBackend.add(repository:progress:)` or `update(plugin:to:progress:)` when the plugin needs a
/// newer engine than this one. The Add a Plugin sheet then offers the engine's update beside Cancel.
public struct EngineUpdateRequired: LocalizedError, Sendable, Equatable {
    /// The oldest engine version the plugin runs on, e.g. "1.7.0".
    public var neededVersion: String
    /// The whole sentence to show, e.g. "v0.1.1 needs Gaea 1.7.0 or later: update Gaea first". Nil for a default one.
    public var message: String?

    public init(neededVersion: String, message: String? = nil) {
        self.neededVersion = neededVersion; self.message = message
    }

    public var errorDescription: String? {
        message ?? "This plugin needs version \(neededVersion) or later of the engine: update the engine first."
    }
}

extension EngineConsoleModel {
    /// "Update to Gaea 1.10.0…", the menu items' title; nil when there's no update.
    public var engineUpdateActionTitle: String? {
        engineUpdate.map { "Update to \(info.name) \($0.version)…" }
    }

    /// "Gaea 1.10.0 is available", or "… is ready to install" once it's staged; nil when there's no update.
    public var engineUpdateHeadline: String? {
        engineUpdate.map { "\(info.name) \($0.version) " + (engineUpdateStaged ? "is ready to install" : "is available") }
    }

    /// Whether an update action is wired, so the buttons and menu items can act.
    public var canUpdateEngine: Bool { onEngineUpdate != nil }

    /// Runs the engine's update action (`onEngineUpdate`).
    public func updateEngine() { onEngineUpdate?() }
}

/// The banner above the console's pages while the engine knows of a newer version of itself.
struct EngineUpdateBanner: View {
    let console: EngineConsoleModel
    let update: EngineUpdate

    var body: some View {
        HStack(alignment: .center, spacing: Tokens.Space.m) {
            Image(systemName: console.engineUpdateStaged ? "clock.arrow.circlepath" : "arrow.down.circle.fill")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Tokens.Color.accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(console.engineUpdateHeadline ?? "").font(Tokens.Font.body.weight(.semibold))
                Text(detail).font(Tokens.Font.caption).foregroundStyle(Tokens.Color.secondaryLabel).lineLimit(2)
            }
            Spacer(minLength: Tokens.Space.m)
            if let url = update.url {
                Link("Release Notes", destination: url).font(Tokens.Font.caption)
            }
            if console.canUpdateEngine {
                Button(console.engineUpdateStaged ? "Details…" : "Update…") { console.updateEngine() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("engine-update-action")
            }
        }
        .padding(.horizontal, Tokens.Space.l)
        .padding(.vertical, Tokens.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tokens.Color.accent.opacity(0.08))
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("engine-update-banner")
    }

    private var detail: String {
        if console.engineUpdateStaged { return "It installs once no job is running." }
        if let notes = update.notes, !notes.isEmpty { return notes }
        return "You have \(console.info.version)."
    }
}
