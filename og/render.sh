#!/bin/sh
# Renders og/og-image.html to website/og-image.png (2400x1260) with the Mac's own
# Helvetica Neue and SF, as nowdeparting.app's _og/render.sh does. Reduced motion
# holds the phone on Nearby and the sign on a local stop.
# After re-rendering, bump ?v= on the og:image / twitter:image tags in website/index.html.
cd "$(dirname "$0")/.." || exit 1
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless --hide-scrollbars --force-prefers-reduced-motion \
  --window-size=1200,630 --force-device-scale-factor=2 \
  --virtual-time-budget=2000 \
  --screenshot="$PWD/website/og-image.png" \
  "file://$PWD/og/og-image.html"
