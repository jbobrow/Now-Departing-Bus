# Now Departing: NYC Bus

Live NYC bus times at a glance. A sibling to [Now Departing: NYC Subway](https://github.com/jbobrow/Now-Departing-iOS), for iPhone, Apple Watch, widgets and the Lock Screen.

## How the data flows
- **Stops and routes** come from the MTA's bus GTFS (five boroughs plus MTA Bus Company). A weekly GitHub Action runs `scripts/build_index.py` and publishes the result to GitHub Pages, where installed apps fetch it:
  - `https://jbobrow.github.io/Now-Departing-Bus/v1/stops.json`: every stop: code, name, location, heading, routes, and the stop across the street
  - `https://jbobrow.github.io/Now-Departing-Bus/v1/routes.json`: every route: name, service type (local, limited, SBS, express, rush), stop order in each direction, first and last trips
  - `https://jbobrow.github.io/Now-Departing-Bus/v1/shapes.json`: the streets each route takes, as an encoded polyline from each stop to the next
  - `https://jbobrow.github.io/Now-Departing-Bus/v1/version.json`: feed versions, so apps only download when something changed
- **Live times** come from MTA Bus Time through a small Cloudflare Worker in `worker/`. It holds the MTA key, asks MTA about a stop at most once every 20 seconds, and serves everyone else from its cache.

## In this repo
- `scripts/`: the GTFS index builder (Python standard library only)
- `worker/`: the live-times Worker (TypeScript)
- `.github/workflows/`: the weekly index build and Pages deploy, and the Worker's tests and deploy
- `Now Departing Bus.xcodeproj`, `Now Departing Bus/`: the iPhone app (Nearby and the countdown screen so far)
- `Shared/`: models, the stop index, the live-times client and favorites, kept free of app-only code so widgets and the Watch can use them. `stops.json`, `routes.json` and `version.json` here (and `shapes.json` with the iPhone app, the only one that draws it) are a bundled copy of the index for first launch; the app downloads a newer one when `version.json` changes, checking at most once a day
- The Watch app, widgets and Live Activity come next

## Running things locally
```sh
# Build the index
mkdir -p scripts/gtfs
for f in gtfs_bx gtfs_b gtfs_m gtfs_q gtfs_si gtfs_busco; do
  curl -fsSL -o scripts/gtfs/$f.zip https://rrgtfsfeeds.s3.amazonaws.com/$f.zip
done
python3 scripts/build_index.py --gtfs-dir scripts/gtfs --out site/v1

# Test and run the Worker
cd worker && npm install && npm test
echo 'MTA_BUS_KEY=your-key' > .dev.vars && npm run dev
curl localhost:8787/v1/stop/401687
```

## Worker API
`GET /v1/stop/{stopCode}` returns the next buses at a stop. Add `?route=M15%2B` (repeatable) to keep only some routes. Each arrival has the route, direction, headsign, expected arrival, stops and metres away, Bus Time's distance wording, crowding where reported, and whether the bus is still at the terminal. Alerts for the stop come back alongside.
