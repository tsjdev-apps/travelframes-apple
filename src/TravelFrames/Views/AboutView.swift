import SwiftUI
import UIKit

/// Values verified against Image Sortr's ApplicationInformation.swift for issue #14.
enum ApplicationInformation {
    static let developer = "Thomas Sebastian Jensen"
    static let email = "apps@tsjdev-apps.de"
    static let website = URL(string: "https://www.tsjdev-apps.de")!
    static let linkedIn = URL(string: "https://www.linkedin.com/in/thomassebastianjensen/")!
    static let social = URL(string: "https://x.com/tsjdevapps")!

    static func metadata(_ key: String, from info: [String: Any]? = Bundle.main.infoDictionary) -> String? {
        guard let value = info?[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }

    static func emailURL() -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = email
        components.queryItems = [URLQueryItem(name: "subject", value: "TravelFrames Feedback")]
        return components.url
    }

    @MainActor static func openEmail(using opener: (URL, @escaping (Bool) -> Void) -> Void, failed: @escaping () -> Void) {
        guard let url = emailURL() else { failed(); return }
        opener(url) { accepted in if !accepted { failed() } }
    }
}

/// Opaque adaptive chrome. Its radius never enters the persisted document style.
struct SurfaceCard<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color("ToolSurface"), in: RoundedRectangle(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(contrast == .increased ? 0.4 : 0.12)).allowsHitTesting(false) }
    }
}

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @State private var emailUnavailable = false
    @State private var height: CGFloat = 0
    @State private var headerHeight: CGFloat = 0
    private var version: String { ApplicationInformation.metadata("CFBundleShortVersionString") ?? String(localized: "Unknown") }
    private var build: String { ApplicationInformation.metadata("CFBundleVersion") ?? String(localized: "Unknown") }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("About TravelFrames").font(.headline)
                Spacer(minLength: 8)
                Button("Done") { dismiss() }.buttonStyle(.glass).accessibilityIdentifier("aboutDone")
            }
            .padding(16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
            ScrollView {
                VStack(spacing: 16) {
                    Image("BrandMark").resizable().scaledToFit().frame(width: 80, height: 80).accessibilityHidden(true)
                    Text("TravelFrames").font(.title2.bold())
                    Text("Version \(version) (\(build))").font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("aboutVersion")
                        .accessibilityValue(testAppearance)
                    Text("Arrange your travel memories into a collage, offline. Save the finished image to Photos.").multilineTextAlignment(.center)
                    Text(ApplicationInformation.developer).font(.subheadline)
                    SurfaceCard {
                        VStack(spacing: 0) {
                            Link(destination: ApplicationInformation.website) { row("Website", value: "tsjdev-apps.de", symbol: "globe") }.accessibilityIdentifier("aboutWebsite")
                            Divider()
                            Link(destination: ApplicationInformation.linkedIn) { row("LinkedIn", value: ApplicationInformation.developer, symbol: "person.crop.rectangle") }.accessibilityIdentifier("aboutLinkedIn")
                            Divider()
                            Link(destination: ApplicationInformation.social) { row("X", value: "@tsjdevapps", symbol: "at") }.accessibilityIdentifier("aboutX")
                            Divider()
                            Button {
                                ApplicationInformation.openEmail(using: { url, completion in
                                    #if DEBUG
                                    if ProcessInfo.processInfo.arguments.contains("--ui-testing-mail-unavailable") { completion(false); return }
                                    #endif
                                    openURL(url, completion: completion)
                                }, failed: { emailUnavailable = true })
                            } label: { row("Send email", value: ApplicationInformation.email, symbol: "envelope") }
                            .accessibilityIdentifier("aboutEmail")
                        }
                    }
                }
                .padding(16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("aboutScroll")
        }
        .background(Color("Workspace"))
        .frame(idealHeight: height > 0 ? height + headerHeight : nil)
        .presentationSizing(.form.fitted(horizontal: false, vertical: true))
        .presentationDetents([.height(max(260, height + headerHeight))])
        .alert("Email is unavailable", isPresented: $emailUnavailable) {
            Button("Copy email address") { UIPasteboard.general.string = ApplicationInformation.email }
            Button("Close", role: .cancel) { }
        } message: { Text(verbatim: ApplicationInformation.email) }
    }

    private var testAppearance: String {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing") { return colorScheme == .dark ? "dark" : "light" }
        #endif
        return ""
    }

    private func row(_ title: LocalizedStringKey, value: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 24).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).foregroundStyle(Color(uiColor: .label))
                Text(verbatim: value).font(.caption).foregroundStyle(Color(uiColor: .secondaryLabel))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.vertical, 6).contentShape(Rectangle())
    }
}
