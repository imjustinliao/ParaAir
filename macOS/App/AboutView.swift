import SwiftUI
import AppKit

/// About ParaAir: the plane over its valley, the version and build, the legal pages, and Get Help… and Copy Diagnostics. It
/// replaces the standard panel and shows the same facts.
struct AboutView: View {
    var version = AppVersionText.current
    var support = SupportActions.live()

    /// The pages the window links, in order.
    static let pages = LegalLinks.about

    var body: some View {
        VStack(spacing: 0) {
            AirScene(mood: .good, planeShare: 0.34).frame(height: 190).airHorizonFade()
            VStack(spacing: Air.Space.xs) {
                Text("ParaAir").airDisplay(Air.Size.hero)
                Text(version.title).foregroundStyle(Air.quiet).multilineTextAlignment(.center)
                if let build = version.build {
                    Text("Build \(build)").font(.callout).monospacedDigit().foregroundStyle(.tertiary)
                        .textSelection(.enabled)
                }
            }
            .accessibilityElement(children: .combine)
            LegalLinksRow(pages: Self.pages)
                .padding(.top, 24)
            SupportButtons(actions: support)
                .controlSize(.small)
                .padding(.top, 18)
                .padding(.horizontal, 24)
        }
        .padding(.bottom, 28)
        .frame(width: 320)
        .airSurface()
    }
}

/// The app menu's About item: opens the About window and brings ParaAir forward (it has no Dock icon).
struct AboutMenuButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("About ParaAir") {
            openWindow(id: "about")
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
