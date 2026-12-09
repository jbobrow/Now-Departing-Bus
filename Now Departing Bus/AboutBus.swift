//
//  AboutBus.swift
//  Now Departing Bus
//
//  What this app shows on the shared About page (AboutView.swift and
//  Signature.swift are the same in all of Jon Bobrow's apps), and its own
//  rows there.
//

import SwiftUI

extension AboutApp {
    @MainActor static let nowDepartingBus = AboutApp(
        name: "Now Departing Bus",
        icon: AppIconStandIn.image,
        description: "Real-time New York City bus departures for the stops around you and your favorite buses, "
            + "on iPhone, Apple Watch, widgets and the Lock Screen.",
        website: URL(string: "https://jbobrow.github.io/Now-Departing-Bus/"),
        support: URL(string: "mailto:jbobrow+nycbus@gmail.com?subject=Now%20Departing%20Bus"),
        privacy: URL(string: "https://jbobrow.github.io/Now-Departing-Bus/privacy.html"),
        credits: "Arrival times from MTA Bus Time. Stops and routes from the MTA's GTFS schedules.",
        // Adds "Share this app" and "Rate this app" (on the App Store) once it's set
        appStoreID: busAppStoreID)
}

/// The subway app, from its sibling's About page
enum SiblingApp {
    static let name = "Now Departing"
    static let appStore = URL(string: "https://apps.apple.com/app/id6740440448")!
}

/// The bus on the stop sign's blue, drawn once, until the app has its icon.
/// TODO(Jon): swap for Image("AppIconImage") once the real icon is in the asset catalog.
enum AppIconStandIn {
    @MainActor static let image: Image = {
        let renderer = ImageRenderer(content:
            Image(systemName: "bus.fill")
                .font(.system(size: 96, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 180, height: 180)
                .background(Color(hex: 0x1C3F94))
        )
        renderer.scale = 3
        return renderer.uiImage.map(Image.init(uiImage:)) ?? Image(systemName: "bus.fill")
    }()
}

/// Where feedback goes: an address just for this app, so it's easy to sort
enum Feedback {
    static let address = "jbobrow+nycbus@gmail.com"
    static let mail = URL(string: "mailto:\(address)?subject=Now%20Departing%20Bus%20feedback")!
}

/// The About page as it opens from Routes: the shared page with this app's rows
struct BusAboutPage: View {
    /// Close the sheet, then show the walkthrough or What's New over the app
    let open: (AboutDestination) -> Void

    var body: some View {
        AboutView(app: .nowDepartingBus) {
            AboutRow(title: "How it works", systemImage: "questionmark.circle") {
                open(.onboarding)
            }
            if let latest = WhatsNew.latest {
                AboutRow(title: "What's new in \(latest.version)", systemImage: "sparkles") {
                    open(.whatsNew(latest))
                }
            }
            AboutLink(title: "\(SiblingApp.name) for the subway", systemImage: "tram.fill", url: SiblingApp.appStore)
            AboutLink(title: "Send feedback", systemImage: "envelope", url: Feedback.mail)
        }
    }
}

/// What About can open once it's closed
enum AboutDestination: Identifiable {
    case onboarding
    case whatsNew(WhatsNew)

    var id: String {
        switch self {
        case .onboarding: return "onboarding"
        case .whatsNew(let whatsNew): return "whatsNew-\(whatsNew.version)"
        }
    }
}
