// Run with: npm test (node --test, TypeScript stripped by Node 22+)
// The fixture is hand-written in the shape Bus Time documents for SIRI v2;
// replace it with a recorded response once the key is in place.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { trimStopMonitoring } from "../src/siri.ts";

const fixture = JSON.parse(readFileSync(new URL("./fixture-stop-monitoring.json", import.meta.url), "utf8"));

test("trims a StopMonitoring response to the app's fields", () => {
  const out = trimStopMonitoring(fixture, "401687");
  assert.equal(out.stop, "401687");
  assert.equal(out.generatedAt, "2026-12-08T14:41:05.123-05:00");
  assert.equal(out.arrivals.length, 4);

  const first = out.arrivals[1];
  assert.deepEqual(first, {
    route: "M15+",
    name: "M15-SBS",
    direction: 0,
    headsign: "SELECT BUS SERVICE 125 ST VIA 1 AV",
    expected: "2026-12-08T14:45:02.000-05:00",
    scheduledDeparture: null,
    stopsAway: 3,
    metresAway: 812.4,
    distanceText: "3 stops away",
    occupancy: "seatsAvailable",
    progress: "normal",
    vehicle: "MTA NYCT_5961",
    recordedAt: "2026-12-08T14:40:51.000-05:00",
    alerts: ["MTA NYCT_lmm:planned_work:101"],
  });
});

test("sorts by predicted time, with layover buses by their scheduled departure", () => {
  const out = trimStopMonitoring(fixture, "401687");
  assert.deepEqual(out.arrivals.map((a) => a.vehicle), ["MTABC_7101", "MTA NYCT_5961", "MTA NYCT_6432", "MTA NYCT_5970"]);
  const layover = out.arrivals[3];
  assert.equal(layover.progress, "layover");
  assert.equal(layover.expected, null);
  assert.equal(layover.scheduledDeparture, "2026-12-08T14:58:00.000-05:00");
  assert.equal(layover.occupancy, null);
});

test("reads SIRI v2's flattened distance fields", () => {
  const q114 = trimStopMonitoring(fixture, "401687").arrivals[0];
  assert.equal(q114.route, "Q114");
  assert.equal(q114.distanceText, "approaching");
  assert.equal(q114.stopsAway, 0);
  assert.equal(q114.metresAway, 120);
});

test("drops a bus still on an earlier trip whose scheduled start has passed", () => {
  const out = trimStopMonitoring(fixture, "401687");
  assert.ok(!out.arrivals.some((a) => a.vehicle === "MTA NYCT_5827"));
});

test("keeps at most four buses per route and direction", () => {
  const many = structuredClone(fixture);
  const visits = many.Siri.ServiceDelivery.StopMonitoringDelivery[0].MonitoredStopVisit;
  for (let i = 0; i < 6; i++) visits.push(structuredClone(visits[0]));
  const m15 = trimStopMonitoring(many, "401687").arrivals.filter((a) => a.route === "M15");
  assert.equal(m15.length, 4);
});

test("returns alerts for the stop as plain text", () => {
  const out = trimStopMonitoring(fixture, "401687");
  assert.equal(out.alerts.length, 1);
  assert.equal(out.alerts[0].summary, "Northbound stop on 1 Av at E 23 St is closed");
  assert.equal(out.alerts[0].description, "Use the stop at E 24 St instead.\nWhat's happening?\nConstruction & paving");
});

test("copes with an empty or unexpected response", () => {
  assert.deepEqual(trimStopMonitoring({}, "401687"), { stop: "401687", generatedAt: null, arrivals: [], alerts: [] });
  assert.deepEqual(trimStopMonitoring(null, "401687").arrivals, []);
});
