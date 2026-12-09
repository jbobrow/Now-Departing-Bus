//
//  WhatsNewView.swift
//  Now Departing Bus
//
//  What a version brings, shown once over the whole app to people who updated
//  to it, as in the subway app. Most updates arrive on their own, so this is the
//  only way they'd hear about them.
//

import SwiftUI

struct WhatsNew: Identifiable {
    struct Item: Identifiable {
        let icon: String
        let title: String
        let detail: String

        var id: String { title }
    }

    /// Major and minor only, so a 1.1.1 still shows what 1.1 brought
    let version: String
    let items: [Item]

    var id: String { version }

    /// Every version with something to show, newest first. A version without an
    /// entry shows nothing; 1.0 has none, since everyone new gets the walkthrough.
    static let releases: [WhatsNew] = [
        // WhatsNew(version: "1.1", items: [
        //     Item(icon: "bus.fill", title: "…", detail: "…"),
        // ]),
    ]

    static var currentVersion: String? {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    /// This version's entry, if it has one
    static var current: WhatsNew? {
        #if DEBUG
        // Launch with -previewWhatsNew to see the sheet before any release has an entry
        if ProcessInfo.processInfo.arguments.contains("-previewWhatsNew") { return .preview }
        #endif
        guard let currentVersion else { return nil }
        return releases.first { currentVersion == $0.version || currentVersion.hasPrefix($0.version + ".") }
    }

    /// The newest entry, for the About page
    static var latest: WhatsNew? { releases.first }

    /// A stand-in for previews and the debug launch flag
    static let preview = WhatsNew(version: currentVersion ?? "1.0", items: [
        Item(icon: "signpost.right.fill", title: "Wait for your bus",
             detail: "Tap Wait for bus and it counts down on your Lock Screen and in the Dynamic Island."),
        Item(icon: "bus.fill", title: "Ride without counting stops",
             detail: "Tap I'm on this bus, pick your stop, and get a tap when it's next."),
        Item(icon: "applewatch", title: "On your wrist",
             detail: "Your favorites and the stops around you on Apple Watch, with complications for your watch face."),
    ])
}

/// The version's highlights, in the look of the first-launch walkthrough
struct WhatsNewView: View {
    let whatsNew: WhatsNew
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    Image(systemName: "bus.fill")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 92, height: 92)
                        .background(Color(hex: 0x1C3F94), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .accessibilityHidden(true)
                        .padding(.top, 40)

                    Text("What's New")
                        .font(.system(size: 34, weight: .heavy))
                        .tracking(-0.5)
                        .padding(.top, 18)
                        .accessibilityAddTraits(.isHeader)
                    Text("in Now Departing \(whatsNew.version)")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)

                    VStack(alignment: .leading, spacing: 26) {
                        ForEach(whatsNew.items) { item in
                            row(item)
                        }
                    }
                    .padding(.top, 36)
                    .padding(.bottom, 16)
                    .frame(maxWidth: 420)
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)

            OnboardingButton(title: "Continue", action: onContinue)
        }
        .background(Color.black.ignoresSafeArea())
    }

    private func row(_ item: WhatsNew.Item) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: item.icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.headline)
                Text(item.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    WhatsNewView(whatsNew: .preview) { }
        .preferredColorScheme(.dark)
}
