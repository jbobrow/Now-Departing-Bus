// Now Departing: NYC Bus — live times Worker.
//
//   GET /v1/stop/{stopCode}            every route at the stop
//   GET /v1/stop/{stopCode}?route=M15+ one route (repeat `route` for more)
//   GET /health
//
// Holds the MTA Bus Time key (secret MTA_BUS_KEY), asks MTA for a stop at most
// once per CACHE_SECONDS, and serves everyone else from the edge cache. MTA asks
// for no more than one SIRI call per 30 seconds per client; caching per stop
// keeps traffic proportional to busy stops, not to users.

import { trimStopMonitoring, type StopResponse } from "./siri.ts";

export interface Env {
  MTA_BUS_KEY: string;
  CACHE_SECONDS?: string;
}

const SIRI = "https://bustime.mta.info/api/siri/stop-monitoring.json";
const STOP_CODE = /^\d{6}$/;
const ROUTE_ID = /^[A-Za-z0-9+-]{1,10}$/;

function json(body: unknown, status: number, maxAge: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "content-type": "application/json; charset=utf-8",
      "cache-control": maxAge > 0 ? `public, max-age=${maxAge}` : "no-store",
      "access-control-allow-origin": "*",
    },
  });
}

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    if (request.method !== "GET") return json({ error: "method" }, 405, 0);

    const url = new URL(request.url);
    if (url.pathname === "/health") return json({ ok: true }, 200, 0);

    const match = url.pathname.match(/^\/v1\/stop\/([^/]+)$/);
    if (!match) return json({ error: "not_found" }, 404, 0);
    const stop = match[1];
    if (!STOP_CODE.test(stop)) return json({ error: "bad_stop" }, 400, 0);

    const routes = url.searchParams.getAll("route").filter((r) => ROUTE_ID.test(r)).sort();
    const ttl = Number(env.CACHE_SECONDS ?? "20");

    // One cache entry per stop; route filters are applied after, so every
    // filter shares the same MTA call.
    const cacheKey = new Request(`https://cache.internal/v1/stop/${stop}`);
    const cache = caches.default;

    let body: StopResponse;
    const hit = await cache.match(cacheKey);
    if (hit) {
      body = await hit.json();
    } else {
      const siri = new URL(SIRI);
      siri.searchParams.set("key", env.MTA_BUS_KEY);
      siri.searchParams.set("version", "2");
      siri.searchParams.set("OperatorRef", "MTA");
      siri.searchParams.set("MonitoringRef", stop);
      siri.searchParams.set("StopMonitoringDetailLevel", "normal");

      let upstream: Response;
      try {
        upstream = await fetch(siri.toString());
      } catch {
        return json({ error: "upstream_unreachable" }, 502, 0);
      }
      if (!upstream.ok) return json({ error: "upstream", status: upstream.status }, 502, 0);

      body = trimStopMonitoring(await upstream.json(), stop);
      ctx.waitUntil(cache.put(cacheKey, json(body, 200, ttl)));
    }

    if (routes.length) body = { ...body, arrivals: body.arrivals.filter((a) => routes.includes(a.route)) };
    return json(body, 200, ttl);
  },
};

