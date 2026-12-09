# Now Departing: NYC Bus: App Store screenshots

Seven iPhone screenshots for the App Store listing, rendered at 1320 × 2868 (the 6.9-inch slot) from real captures plus a headline. Same pipeline and look as the subway app's.

```
python3 build.py                # render all seven into out/
python3 build.py 03-countdown   # render one
CHROME=/path/to/chrome python3 build.py
```

Needs Python 3 and Google Chrome or Chromium. No packages to install (Pillow is used if present to drop the alpha channel).

| Path | What it is |
| --- | --- |
| `screens.json` | The copy, order and layout of each screenshot. Edit headlines here |
| `captures/` | One raw capture per slot, named after the slot (`02-nearby.png`) |
| `build.py` | Builds the pages and renders them with headless Chrome |
| `out/` | The finished PNGs to upload |
| `fonts/` | Bricolage Grotesque (SIL Open Font License), as in the subway app's screenshots |
| `build/` | Generated pages. Safe to delete |

## Taking a capture

In an iPhone 18 Pro Max Simulator (and an Apple Watch Series 11 46mm for 06):

```
xcrun simctl status_bar booted override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
xcrun simctl io booted screenshot captures/02-nearby.png
xcrun simctl status_bar booted clear
```

Then set that screen's `"standin"` to `false` in `screens.json` and run `python3 build.py`.

## Rules

- Captures are real screens from the app. Never draw or mock the app's UI or widgets.
- No debug text, badges or personal data in a capture. Retake instead of editing.
- Screens 01 to 03 are what people see in search results; keep the order.
- The watch captures are native watch size, so they can also go in the Apple Watch slot.
