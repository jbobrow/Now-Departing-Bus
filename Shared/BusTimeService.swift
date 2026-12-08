//
//  BusTimeService.swift
//  Now Departing Bus
//
//  Live arrivals from the Worker, which asks MTA Bus Time at most every 20 s
//  per stop and serves everyone else from its cache.
//

import Foundation

enum BusTimeError: LocalizedError {
    case badStatus(Int)

    var errorDescription: String? {
        switch self {
        case .badStatus(let code): return "Bus Time didn't answer (\(code))."
        }
    }
}

struct BusTimeService {
    static let shared = BusTimeService()

    var session: URLSession = .shared

    /// The next buses at `stopCode`, optionally only on `routes` (e.g. ["M15+"])
    func arrivals(at stopCode: String, routes: [String] = []) async throws -> StopArrivals {
        var components = URLComponents(
            url: BusConfiguration.liveBaseURL.appendingPathComponent("stop").appendingPathComponent(stopCode),
            resolvingAgainstBaseURL: false
        )!
        if !routes.isEmpty {
            components.queryItems = routes.map { URLQueryItem(name: "route", value: $0) }
            // "+" means a space in a query, so SBS routes need it spelled out
            components.percentEncodedQuery = components.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
        }
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw BusTimeError.badStatus(status) }
        return try Self.decoder.decode(StopArrivals.self, from: data)
    }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        decoder.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            if let d = withFraction.date(from: s) ?? plain.date(from: s) { return d }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unreadable date \(s)")
        }
        return decoder
    }()
}
