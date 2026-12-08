#!/usr/bin/env python3
"""Build the static stop and route index for Now Departing: NYC Bus.

Reads the MTA's six bus GTFS zips (five NYC Transit boroughs plus MTA Bus
Company) and writes compact JSON that the app downloads from GitHub Pages:

  data/stops.json    one row per stop: code, name, lat, lon, heading, routes, opposite stop
  data/routes.json   one entry per route: name, service type, colours, patterns, hours
  data/version.json  feed versions and build time, so apps only download on change

Usage:
  python3 scripts/build_index.py --gtfs-dir scripts/gtfs --out data

Fetch the zips first (the weekly Action does this):
  for f in gtfs_bx gtfs_b gtfs_m gtfs_q gtfs_si gtfs_busco; do
    curl -fsSL -o scripts/gtfs/$f.zip https://rrgtfsfeeds.s3.amazonaws.com/$f.zip
  done

Only the standard library is used, so the Action needs no installs.
"""

from __future__ import annotations

import argparse
import csv
import io
import json
import math
import re
import sys
import zipfile
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

FEEDS = ["gtfs_bx", "gtfs_b", "gtfs_m", "gtfs_q", "gtfs_si", "gtfs_busco"]

# Short-name prefixes, longest first so "BxM" wins over "Bx".
BOROUGH_PREFIXES = [
    ("SIM", "SI"), ("BxM", "Bx"), ("BM", "B"), ("QM", "Q"),
    ("Bx", "Bx"), ("B", "B"), ("M", "M"), ("Q", "Q"), ("S", "SI"), ("X", "SI"),
]
EXPRESS_PREFIXES = ("SIM", "BxM", "BM", "QM", "X")

# Words that stay upper case in stop names.
KEEP_UPPER = {"N", "S", "E", "W", "NE", "NW", "SE", "SW", "JFK", "LGA", "CUNY", "QCC", "LIRR",
              "PS", "IS", "HS", "JHS", "MS", "YMCA", "VA", "US", "II", "III", "IV", "FDR", "BQE", "SBS"}
SMALL_WORDS = {"of", "the", "and", "at", "to", "on"}


# ---------------------------------------------------------------- helpers

def read_csv(zf: zipfile.ZipFile, name: str):
    with zf.open(name) as raw:
        yield from csv.DictReader(io.TextIOWrapper(raw, encoding="utf-8-sig"))


def nice_name(raw: str) -> str:
    """'WILLIS AV/E 138 ST' -> 'Willis Av / E 138 St'."""
    s = re.sub(r"\s*/\s*", " / ", raw.strip())
    s = re.sub(r"\s+", " ", s)
    out = []
    for i, word in enumerate(s.split(" ")):
        if word == "/":
            out.append(word)
            continue
        bare = re.sub(r"[^A-Za-z]", "", word).upper()
        if bare in KEEP_UPPER:
            out.append(word.upper())
        elif re.match(r"^\d", word):
            out.append(word.lower())  # 138, 1st, 2nd
        elif i > 0 and word.lower() in SMALL_WORDS:
            out.append(word.lower())
        else:
            out.append("-".join(p[:1].upper() + p[1:].lower() for p in word.split("-")))
    return " ".join(out)


def clean_headsign(raw: str) -> str:
    """'SELECT BUS SERVICE 125 ST VIA 1 AV' -> '125 St via 1 Av'. The tile already says SBS or LTD."""
    s = re.sub(r"^(select bus service|select bus|limited|ltd|rush)\s+", "", raw.strip(), flags=re.I)
    return re.sub(r"\bVia\b", "via", nice_name(s))


def bearing(a: tuple[float, float], b: tuple[float, float]) -> float:
    lat1, lon1, lat2, lon2 = map(math.radians, (*a, *b))
    y = math.sin(lon2 - lon1) * math.cos(lat2)
    x = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(lon2 - lon1)
    return (math.degrees(math.atan2(y, x)) + 360) % 360


def compass(deg: float) -> str:
    return ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][int((deg + 22.5) // 45) % 8]


def metres(a: tuple[float, float], b: tuple[float, float]) -> float:
    dlat = math.radians(b[0] - a[0])
    dlon = math.radians(b[1] - a[1]) * math.cos(math.radians((a[0] + b[0]) / 2))
    return 6_371_000 * math.hypot(dlat, dlon)


def secs(t: str) -> int:
    h, m, s = t.split(":")
    return int(h) * 3600 + int(m) * 60 + int(s)


def hhmm(n: int) -> str:
    return f"{n // 3600:02d}:{n % 3600 // 60:02d}"  # may exceed 24:00, as in GTFS


def service_type(route_id: str, short: str, long_name: str) -> str:
    text = f"{short} {long_name}".lower()
    if route_id.endswith("+") or short.upper().endswith("-SBS") or "select bus" in text:
        return "sbs"
    if short.startswith(EXPRESS_PREFIXES):
        return "express"
    if re.search(r"\brush\b", text):
        return "rush"
    if re.search(r"\b(ltd|limited)\b", text):
        return "limited"
    return "local"


def borough(short: str) -> str:
    for prefix, b in BOROUGH_PREFIXES:
        if short.startswith(prefix) and short[len(prefix):len(prefix) + 1].isdigit():
            return b
    return "?"


def day_type(row: dict) -> str | None:
    if any(row[d] == "1" for d in ("monday", "tuesday", "wednesday", "thursday", "friday")):
        return "weekday"
    if row["saturday"] == "1":
        return "saturday"
    if row["sunday"] == "1":
        return "sunday"
    return None


# ---------------------------------------------------------------- build

def build(gtfs_dir: Path, out_dir: Path) -> None:
    stops: dict[str, dict] = {}
    routes: dict[str, dict] = {}
    versions: dict[str, str] = {}
    # (route, direction, shape) -> [trip count, a representative trip id, headsign counter]
    patterns: dict[tuple, list] = {}
    rep_stops: dict[str, list[str]] = {}
    # route -> day type -> [first departure, last departure] in seconds
    hours: dict[str, dict[str, list[int]]] = defaultdict(dict)

    for feed in FEEDS:
        path = gtfs_dir / f"{feed}.zip"
        if not path.exists():
            sys.exit(f"missing {path}")
        print(f"reading {feed}", file=sys.stderr)
        with zipfile.ZipFile(path) as zf:
            names = set(zf.namelist())
            if "feed_info.txt" in names:
                for row in read_csv(zf, "feed_info.txt"):
                    versions[feed] = row.get("feed_version", "")

            agency = {}
            for row in read_csv(zf, "routes.txt"):
                rid = row["route_id"]
                agency[rid] = row["agency_id"]
                if rid in routes:
                    continue
                short = row["route_short_name"].strip()
                routes[rid] = {
                    "id": rid,
                    "lineRef": f"{row['agency_id']}_{rid}",
                    "name": short,
                    "type": service_type(rid, short, row.get("route_long_name", "")),
                    "borough": borough(short),
                    "longName": row.get("route_long_name", "").strip(),
                    "via": row.get("route_desc", "").strip(),
                    "mapColor": row.get("route_color", "").strip(),
                }

            for row in read_csv(zf, "stops.txt"):
                if row.get("location_type", "0") not in ("", "0"):
                    continue
                code = row["stop_id"].strip()
                stops.setdefault(code, {
                    "code": code,
                    "name": nice_name(row["stop_name"]),
                    "lat": round(float(row["stop_lat"]), 6),
                    "lon": round(float(row["stop_lon"]), 6),
                })

            days = {row["service_id"]: day_type(row) for row in read_csv(zf, "calendar.txt")}

            trip_info = {}
            for row in read_csv(zf, "trips.txt"):
                rid = row["route_id"]
                if rid not in routes:
                    continue
                key = (rid, row["direction_id"], row.get("shape_id", ""))
                p = patterns.setdefault(key, [0, row["trip_id"], Counter()])
                p[0] += 1
                p[2][row["trip_headsign"].strip()] += 1
                trip_info[row["trip_id"]] = (rid, days.get(row["service_id"]))
            reps = {p[1] for k, p in patterns.items() if k[0] in agency}

            first: dict[str, tuple[int, int]] = {}
            seq_stops: dict[str, list[tuple[int, str]]] = defaultdict(list)
            for row in read_csv(zf, "stop_times.txt"):
                trip = row["trip_id"]
                seq = int(row["stop_sequence"])
                if trip in reps:
                    seq_stops[trip].append((seq, row["stop_id"]))
                cur = first.get(trip)
                if cur is None or seq < cur[0]:
                    first[trip] = (seq, secs(row["departure_time"]))
            for trip, lst in seq_stops.items():
                rep_stops[trip] = [s for _, s in sorted(lst)]
            for trip, (_, t) in first.items():
                rid, dt = trip_info.get(trip, (None, None))
                if rid and dt:
                    span = hours[rid].setdefault(dt, [t, t])
                    span[0] = min(span[0], t)
                    span[1] = max(span[1], t)

    # Patterns per route and direction, busiest first.
    by_dir: dict[tuple, list] = defaultdict(list)
    for (rid, d, shape), (count, trip, heads) in patterns.items():
        if trip in rep_stops:
            by_dir[(rid, d)].append((count, rep_stops[trip], heads))

    stop_routes: dict[str, set] = defaultdict(set)
    stop_headings: dict[str, Counter] = defaultdict(Counter)
    stop_dirs: dict[str, set] = defaultdict(set)
    for (rid, d), plist in by_dir.items():
        plist.sort(key=lambda p: -p[0])
        main = plist[0]
        heads = Counter()
        for _, _, h in plist:
            heads.update(h)
        routes[rid].setdefault("directions", []).append({
            "id": int(d),
            "headsign": clean_headsign(heads.most_common(1)[0][0]),
            "stops": main[1],
        })
        for count, seq, _ in plist:
            for i, code in enumerate(seq):
                if code not in stops:
                    continue
                stop_routes[code].add(rid)
                stop_dirs[code].add((rid, d))
                nxt = seq[i + 1] if i + 1 < len(seq) else None
                prv = seq[i - 1] if i > 0 else None
                a, b = (code, nxt) if nxt in stops else (prv, code)
                if a in stops and b in stops and a != b:
                    pa, pb = stops[a], stops[b]
                    stop_headings[code][compass(bearing((pa["lat"], pa["lon"]), (pb["lat"], pb["lon"])))] += count

    for rid, r in routes.items():
        r["directions"] = sorted(r.get("directions", []), key=lambda x: x["id"])
        r["hours"] = {k: [hhmm(v[0]), hhmm(v[1])] for k, v in sorted(hours.get(rid, {}).items())}

    # Opposite stop: the nearest stop within 200 m served by one of the same
    # routes in the other direction.
    grid: dict[tuple, list[str]] = defaultdict(list)
    cell = lambda s: (round(s["lat"] / 0.002), round(s["lon"] / 0.0026))
    for code in stop_routes:
        grid[cell(stops[code])].append(code)
    out_stops = []
    for code in sorted(stop_routes, key=lambda c: (stops[c]["lat"], stops[c]["lon"])):
        s = stops[code]
        here = (s["lat"], s["lon"])
        want = {(r, "1" if d == "0" else "0") for r, d in stop_dirs[code]}
        best, best_d = None, 200.0
        cy, cx = cell(s)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                for other in grid[(cy + dy, cx + dx)]:
                    if other == code or not (stop_dirs[other] & want):
                        continue
                    dist = metres(here, (stops[other]["lat"], stops[other]["lon"]))
                    if dist < best_d:
                        best, best_d = other, dist
        heading = stop_headings[code].most_common(1)
        out_stops.append([
            code, s["name"], s["lat"], s["lon"],
            heading[0][0] if heading else "",
            sorted(stop_routes[code]),
            best or "",
        ])

    served = [r for r in routes.values() if r["directions"]]
    served.sort(key=lambda r: (r["borough"], re.sub(r"\d+", lambda m: m.group().zfill(4), r["name"])))

    out_dir.mkdir(parents=True, exist_ok=True)
    stops_doc = {
        "fields": ["code", "name", "lat", "lon", "heading", "routes", "opposite"],
        "stops": out_stops,
    }
    (out_dir / "stops.json").write_text(json.dumps(stops_doc, separators=(",", ":"), ensure_ascii=False))
    (out_dir / "routes.json").write_text(json.dumps({"routes": served}, separators=(",", ":"), ensure_ascii=False))
    version = {
        "schema": 1,
        "feeds": versions,
        "built": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "stops": len(out_stops),
        "routes": len(served),
    }
    (out_dir / "version.json").write_text(json.dumps(version, indent=2) + "\n")

    types = Counter(r["type"] for r in served)
    print(f"{len(out_stops)} stops, {len(served)} routes: {dict(types)}", file=sys.stderr)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--gtfs-dir", type=Path, default=Path("scripts/gtfs"))
    ap.add_argument("--out", type=Path, default=Path("data"))
    args = ap.parse_args()
    build(args.gtfs_dir, args.out)
