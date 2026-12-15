import AppKit
import SwiftUI

/// The app's colour scheme: the system's (the default), or always light or always dark. Kept per user in the app's
/// defaults and applied through `NSApplication.appearance`, so every window and the menu bar panel follow it; the Air
/// colours resolve against the appearance they are drawn in (`Air.adaptive`), so nothing else changes.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let defaultsKey = "appAppearance"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "Match System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// Nil follows the system.
    var appearanceName: NSAppearance.Name? {
        switch self {
        case .system: nil
        case .light: .aqua
        case .dark: .darkAqua
        }
    }

    /// The stored choice; anything missing or unknown is Match System.
    static func stored(_ defaults: UserDefaults = .standard) -> AppAppearance {
        defaults.string(forKey: defaultsKey).flatMap(AppAppearance.init(rawValue:)) ?? .system
    }

    @MainActor
    static func apply(_ value: AppAppearance) {
        NSApplication.shared.appearance = value.appearanceName.flatMap(NSAppearance.init(named:))
    }
}
