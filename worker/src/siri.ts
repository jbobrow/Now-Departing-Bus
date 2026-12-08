// Trims an MTA Bus Time SIRI StopMonitoring response down to what the app,
// widgets and Watch draw. Kept free of Worker APIs so it runs under plain Node
// in tests.
//
// Field reference: https://bustime.mta.info/developers/siri/monitored-vehicle-journey

const MAX_PER_LINE = 4;

export type ProgressState = "normal" | "layover" | "prevTrip" | "noProgress";

export interface Arrival {
  /** GTFS route ID, e.g. "M15+" for the M15 SBS. */
  route: string;
  /** Rider-facing route name, e.g. "M15-SBS". */
  name: string;
  /** GTFS direction, 0 or 1. */
  direction: number;
  headsign: string;
  /** Predicted arrival at this stop (ISO 8601), or null when there is no prediction. */
  expected: string | null;
  /** Scheduled departure from the first stop, when the bus hasn't left the terminal. */
  scheduledDeparture: string | null;
  /** Stops between the bus and this stop, 0 = next stop is this one. */
  stopsAway: number | null;
  /** Metres along the route between the bus and this stop. */
  metresAway: number | null;
  /** Bus Time's own wording: "approaching", "at stop", "2 stops away", "1.3 miles away". */
  distanceText: string | null;
  occupancy: "seatsAvailable" | "standingAvailable" | "full" | null;
  progress: ProgressState;
  vehicle: string | null;
  /** When the bus last reported its position (ISO 8601). */
  recordedAt: string | null;
  alerts: string[];
}

export interface Alert {
  id: string;
  summary: string;
  description: string;
}

export interface StopResponse {
  stop: string;
  /** When MTA produced the data (ISO 8601). */
  generatedAt: string | null;
  arrivals: Arrival[];
  alerts: Alert[];
}

// SIRI JSON from Bus Time uses plain strings in version 1 and one-item arrays
// in version 2 for many fields. Accept both.
type Loose = unknown;

function str(v: Loose): string | null {
  if (v == null) return null;
  if (Array.isArray(v)) return v.length ? str(v[0]) : null;
  if (typeof v === "string") return v;
  if (typeof v === "number") return String(v);
  return null;
}

function num(v: Loose): number | null {
  const s = str(v);
  if (s == null || s === "") return null;
  const n = Number(s);
  return Number.isFinite(n) ? n : null;
}

function obj(v: Loose): Record<string, Loose> {
  if (Array.isArray(v)) return obj(v[0]);
  return v && typeof v === "object" ? (v as Record<string, Loose>) : {};
}

function list(v: Loose): Loose[] {
  if (v == null) return [];
  return Array.isArray(v) ? v : [v];
}

/** "MTA NYCT_M15+" -> "M15+" */
function routeId(lineRef: string | null): string {
  if (!lineRef) return "";
  const i = lineRef.indexOf("_");
  return i >= 0 ? lineRef.slice(i + 1) : lineRef;
}

/** "MTA_401687" -> "401687" */
function stopCode(ref: string | null): string {
  if (!ref) return "";
  const i = ref.indexOf("_");
  return i >= 0 ? ref.slice(i + 1) : ref;
}

function progress(rate: string | null, status: string | null): ProgressState {
  const s = `${rate ?? ""} ${status ?? ""}`;
  if (s.includes("layover")) return "layover";
  if (s.includes("prevTrip")) return "prevTrip";
  if (s.includes("noProgress")) return "noProgress";
  return "normal";
}

function occupancy(v: Loose): Arrival["occupancy"] {
  const s = str(v);
  return s === "seatsAvailable" || s === "standingAvailable" || s === "full" ? s : null;
}

export function trimStopMonitoring(raw: Loose, stop: string): StopResponse {
  const delivery = obj(obj(obj(raw).Siri).ServiceDelivery);
  const sm = obj(delivery.StopMonitoringDelivery);

  const arrivals: Arrival[] = list(sm.MonitoredStopVisit).map((visit) => {
    const v = obj(visit);
    const j = obj(v.MonitoredVehicleJourney);
    const call = obj(j.MonitoredCall);
    const dist = obj(obj(call.Extensions).Distances);
    const capacities = obj(obj(call.Extensions).Capacities);
    return {
      route: routeId(str(j.LineRef)),
      name: str(j.PublishedLineName) ?? "",
      direction: num(j.DirectionRef) ?? 0,
      headsign: str(j.DestinationName) ?? "",
      expected: str(call.ExpectedArrivalTime) ?? str(call.ExpectedDepartureTime),
      scheduledDeparture: str(j.OriginAimedDepartureTime),
      // SIRI v1 puts distances under Extensions.Distances; v2 also flattens
      // them onto MonitoredCall. Read whichever is present.
      stopsAway: num(dist.StopsFromCall) ?? num(call.NumberOfStopsAway),
      metresAway: num(dist.DistanceFromCall) ?? num(call.DistanceFromStop),
      distanceText: str(dist.PresentableDistance) ?? str(call.ArrivalProximityText),
      occupancy: occupancy(j.Occupancy ?? capacities.Occupancy),
      progress: progress(str(j.ProgressRate), str(j.ProgressStatus)),
      vehicle: str(j.VehicleRef),
      recordedAt: str(v.RecordedAtTime),
      alerts: list(j.SituationRef)
        .map((r) => str(obj(r).SituationSimpleRef))
        .filter((x): x is string => !!x),
    };
  });

  const generatedAt = str(sm.ResponseTimestamp) ?? str(delivery.ResponseTimestamp);
  const now = generatedAt ? Date.parse(generatedAt) : Date.now();

  // A bus with no prediction whose scheduled departure has already passed is
  // still finishing an earlier trip and has nothing useful to show yet.
  const useful = arrivals.filter((a) => {
    if (a.expected) return true;
    const t = a.scheduledDeparture ? Date.parse(a.scheduledDeparture) : NaN;
    return Number.isFinite(t) && t >= now - 60_000;
  });
  useful.sort((a, b) => sortKey(a) - sortKey(b));

  // The app shows at most a handful of times per route and direction.
  const perLine = new Map<string, number>();
  const kept = useful.filter((a) => {
    const k = `${a.route}|${a.direction}`;
    const n = (perLine.get(k) ?? 0) + 1;
    perLine.set(k, n);
    return n <= MAX_PER_LINE;
  });

  const alerts: Alert[] = list(obj(obj(delivery.SituationExchangeDelivery).Situations).PtSituationElement).map(
    (el) => {
      const e = obj(el);
      return {
        id: str(e.SituationNumber) ?? "",
        summary: plain(str(e.Summary) ?? ""),
        description: plain(str(e.Description) ?? ""),
      };
    },
  );

  return {
    stop: stopCode(str(sm.MonitoringRef)) || stop,
    generatedAt,
    arrivals: kept,
    alerts,
  };
}

/** Alert text arrives as HTML; the app shows plain text. */
function plain(html: string): string {
  return html
    .replace(/<\/(p|div|li)>|<br\s*\/?>/gi, "\n")
    .replace(/<[^>]+>/g, "")
    .replace(/&nbsp;/g, " ")
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/[ \t]+\n/g, "\n")
    .replace(/\n{2,}/g, "\n")
    .trim();
}

function sortKey(a: Arrival): number {
  const t = a.expected ?? a.scheduledDeparture;
  const ms = t ? Date.parse(t) : NaN;
  return Number.isFinite(ms) ? ms : Number.MAX_SAFE_INTEGER;
}
