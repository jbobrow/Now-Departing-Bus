//
//  HeadsignAbbreviations.swift
//  Now Departing Bus
//
//  MTA squeezes destinations onto the bus's sign ("Wshngtn Hts Cloistrs").
//  There's room to spell them out in the app. Only for headsigns: stop names
//  keep the forms printed on the stop's own sign.
//

import Foundation

enum HeadsignAbbreviations {
    /// Lowercased abbreviation to the word it stands for
    static let words: [String: String] = [
        "bl": "Blvd",
        "bch": "Beach",
        "bkln": "Brooklyn",
        "bklyn": "Brooklyn",
        "bensnhrst": "Bensonhurst",
        "brdg": "Bridge",
        "bway": "Broadway",
        "chlsea": "Chelsea",
        "cloistrs": "Cloisters",
        "coll": "College",
        "comm": "Community",
        "crk": "Creek",
        "crosstwn": "Crosstown",
        "ctr": "Center",
        "cty": "City",
        "eltngvlle": "Eltingville",
        "eltvlle": "Eltingville",
        "fac": "Facility",
        "frms": "Farms",
        "ft": "Fort",
        "gdns": "Gardens",
        "gte": "Gate",
        "hts": "Heights",
        "indep": "Independence",
        "isl": "Island",
        "jct": "Junction",
        "kngsbridge": "Kingsbridge",
        "madisn": "Madison",
        "manhttnville": "Manhattanville",
        "nich": "Nicholas",
        "pk": "Park",
        "pky": "Pkwy",
        "plz": "Plaza",
        "pt": "Point",
        "rchmnd": "Richmond",
        "schylr": "Schuyler",
        "shre": "Shore",
        "southrn": "Southern",
        "sta": "Station",
        "terr": "Terrace",
        "trm": "Terminal",
        "twr": "Tower",
        "twrs": "Towers",
        "vill": "Village",
        "washngtn": "Washington",
        "westchtr": "Westchester",
        "willamsbridge": "Williamsbridge",
        "willamsburg": "Williamsburg",
        "wlimsbridge": "Williamsbridge",
        "wlmsbrg": "Williamsburg",
        "wshngtn": "Washington",
        "yrkvlle": "Yorkville",
    ]

    /// Spells out each word, and each part of a hyphenated word ("Bway-Halsey")
    static func expand(_ headsign: String) -> String {
        headsign.split(separator: " ").map { word in
            word.split(separator: "-", omittingEmptySubsequences: false).map { part in
                words[part.lowercased()] ?? String(part)
            }
            .joined(separator: "-")
        }
        .joined(separator: " ")
    }
}
