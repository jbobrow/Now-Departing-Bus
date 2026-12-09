//
//  Arrival.swift
//  Now Departing Bus
//
//  Live arrivals at a stop, as the Worker returns them, and how to show them.
//

import Foundation

// MARK: - Response

struct StopArrivals: Codable {
    let stop: String
    let generatedAt: Date?
    let arrivals: [Arrival]
    let alerts: [ServiceAlert]
}

struct ServiceAlert: Codable, Identifiable, Hashable {
    let id: String
    let summary: String
    let description: String?
}

enum Occupancy: String, Codable {
    case seatsAvailable, standingAvailable, full

    /// Bars lit out of three
    var level: Int {
        switch self {
        case .seatsAvailable: return 1
        case .standingAvailable: return 2
        case .full: return 3
        }
    }

    var label: String {
        switch self {
        case .seatsAvailable: return "Seats available"
        case .standingAvailable: return "Standing room"
        case .full: return "Full"
        }
    }
}

enum Progress: String, Codable {
    /// On its way to this stop
    case normal
    /// Waiting at the terminal before the trip starts
    case layover
    /// Still finishing the trip before this one
    case prevTrip
    /// Not moving as expected
    case noProgress
}

struct Arrival: Codable, Identifiable, Hashable {
    let route: String
    let name: String
    let direction: Int?
    let headsign: String
    let expected: Date?
    let scheduledDeparture: Date?
    let stopsAway: Int?
    let metresAway: Double?
    let distanceText: String?
    let occupancy: Occupancy?
    let progress: Progress?
    let vehicle: String?
    let recordedAt: Date?
    let alerts: [String]?

    var id: String {
        "\(vehicle ?? "?")|\(route)|\(direction ?? -1)|\(expected?.timeIntervalSince1970 ?? scheduledDeparture?.timeIntervalSince1970 ?? 0)"
    }

    enum CodingKeys: String, CodingKey {
        case route, name, direction, headsign, expected, scheduledDeparture, stopsAway, metresAway
        case distanceText, occupancy, progress, vehicle, recordedAt, alerts
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        route = try c.decode(String.self, forKey: .route)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? route
        direction = try c.decodeIfPresent(Int.self, forKey: .direction)
        headsign = try c.decodeIfPresent(String.self, forKey: .headsign) ?? ""
        expected = try c.decodeIfPresent(Date.self, forKey: .expected)
        scheduledDeparture = try c.decodeIfPresent(Date.self, forKey: .scheduledDeparture)
        stopsAway = try c.decodeIfPresent(Int.self, forKey: .stopsAway)
        metresAway = try c.decodeIfPresent(Double.self, forKey: .metresAway)
        distanceText = try c.decodeIfPresent(String.self, forKey: .distanceText)
        // Unknown values (a new crowding level, say) read as no data rather than failing the stop
        occupancy = (try? c.decodeIfPresent(String.self, forKey: .occupancy)).flatMap { $0.flatMap(Occupancy.init(rawValue:)) }
        progress = (try? c.decodeIfPresent(String.self, forKey: .progress)).flatMap { $0.flatMap(Progress.init(rawValue:)) }
        vehicle = try c.decodeIfPresent(String.self, forKey: .vehicle)
        recordedAt = try c.decodeIfPresent(Date.self, forKey: .recordedAt)
        alerts = try c.decodeIfPresent([String].self, forKey: .alerts)
    }

    /// The bus hasn't started this trip yet: on layover or finishing the one before
    var isAtTerminal: Bool {
        progress == .layover || progress == .prevTrip
    }

    /// Bus Time's distance says it's here or about to be
    var isApproachingOrAtStop: Bool {
        guard let text = distanceText?.lowercased() else { return false }
        return text.contains("approaching") || text.contains("at stop")
    }

    /// The time to show and sort by: the prediction, or the schedule without one
    var time: Date? {
        expected ?? scheduledDeparture
    }

    func displayState(now: Date = Date()) -> ArrivalDisplay {
        guard let expected else {
            if let scheduledDeparture { return .scheduled(scheduledDeparture) }
            return .unknown
        }
        let seconds = expected.timeIntervalSince(now)
        if isApproachingOrAtStop || seconds < 60 { return .now }
        return .minutes(Int(seconds / 60))
    }

    /// Where the bus is, counted in stops. Bus Time's own wording only for "approaching" and
    /// "at stop": its miles read like your own distance from the stop, so they're left out.
    var whereText: String? {
        if isAtTerminal && expected == nil { return "At terminal" }
        if isApproachingOrAtStop, let distanceText {
            return distanceText.prefix(1).uppercased() + distanceText.dropFirst()
        }
        if let stopsAway {
            if stopsAway == 0 { return "At the stop" }
            return stopsAway == 1 ? "1 stop away" : "\(stopsAway) stops away"
        }
        return nil
    }

    /// "Harlem 125 St" from "SELECT BUS SERVICE 125 ST via 1 AV"
    var displayHeadsign: String {
        HeadsignFormatter.format(headsign)
    }
}

// MARK: - Display

enum ArrivalDisplay: Equatable {
    /// At the stop, approaching, or under a minute away
    case now
    case minutes(Int)
    /// No live prediction: the scheduled departure, shown in grey
    case scheduled(Date)
    case unknown

    /// The big number, e.g. "Now", "4 min", "8:52"
    var text: String {
        switch self {
        case .now: return "Now"
        case .minutes(let m): return "\(m) min"
        case .scheduled(let d): return ArrivalDisplay.clock.string(from: d)
        case .unknown: return "—"
        }
    }

    /// A short form for the trail of next times, e.g. "Now", "11m", "8:52"
    var shortText: String {
        switch self {
        case .now: return "Now"
        case .minutes(let m): return "\(m)m"
        case .scheduled(let d): return ArrivalDisplay.clock.string(from: d)
        case .unknown: return "—"
        }
    }

    /// For VoiceOver: "4 minutes", not "4 min"
    var spokenText: String {
        switch self {
        case .now: return "Now"
        case .minutes(let m): return m == 1 ? "1 minute" : "\(m) minutes"
        case .scheduled(let d): return "Scheduled for \(ArrivalDisplay.clock.string(from: d))"
        case .unknown: return "No time yet"
        }
    }

    var isScheduled: Bool {
        if case .scheduled = self { return true }
        return false
    }

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        f.timeZone = TimeZone(identifier: "America/New_York")
        return f
    }()
}

// MARK: - Headsigns

enum HeadsignFormatter {
    /// Bus Time's destinations are upper case with service prefixes, a "via"
    /// tail and squeezed abbreviations. Keep the place, in title case, spelled out.
    static func format(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        for prefix in ["SELECT BUS SERVICE ", "SELECT BUS ", "+SELECT ", "LIMITED ", "LTD ", "EXPRESS "] {
            if s.uppercased().hasPrefix(prefix) {
                s = String(s.dropFirst(prefix.count))
                break
            }
        }
        // Subway shuttles: "L TRAIN TO 8 AV-14 ST" already reads after "To"
        if let range = s.range(of: #"^[A-Z0-9]{1,2} (TRAIN|LINE)( SHUTTLE)? TO\s+"#, options: [.regularExpression, .caseInsensitive]) {
            s = String(s[range.upperBound...])
        }
        if let range = s.range(of: #"\s+-?via\s"#, options: [.regularExpression, .caseInsensitive]) {
            s = String(s[..<range.lowerBound])
        }
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return HeadsignAbbreviations.expand(titleCase(s))
    }

    private static let keepUpper: Set<String> = ["LIRR", "JFK", "CUNY", "SUNY", "LGA", "FDR", "LIU", "VA", "NYU", "PATH", "LES", "UES", "UWS", "BMCC", "LIJ", "SBS"]

    static func titleCase(_ s: String) -> String {
        s.split(separator: " ").map { word -> String in
            let w = String(word)
            if keepUpper.contains(w.uppercased()) { return w.uppercased() }
            // Ordinals and numbers stay as they are: "125", "3rd"
            if w.first?.isNumber == true { return w.lowercased() }
            return w.split(separator: "-", omittingEmptySubsequences: false)
                .map { part in
                    keepUpper.contains(part.uppercased())
                        ? part.uppercased()
                        : part.prefix(1).uppercased() + part.dropFirst().lowercased()
                }
                .joined(separator: "-")
        }
        .joined(separator: " ")
    }
}
