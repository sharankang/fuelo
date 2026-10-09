#!/usr/bin/env bash
# Build and serve the Fuelo web app with no external dependencies.
#
# Use this for the demo rather than `flutter run -d chrome`. The dev server
# fetches CanvasKit and the Roboto font from gstatic.com, so a laptop with no
# internet renders a blank page. `--no-web-resources-cdn` bundles both locally,
# which makes the demo independent of venue wifi. It also loads faster.
#
#   ./demo/serve.sh            build if needed, then serve on 8080
#   ./demo/serve.sh --rebuild  force a fresh build first
set -euo pipefail

cd "$(dirname "$0")/.."

if [ "${1:-}" = "--rebuild" ] || [ ! -f app/build/web/flutter_bootstrap.js ]; then
  echo "building the web app with local CanvasKit..."
  (cd app && flutter build web --release --no-web-resources-cdn)
fi

if lsof -nP -iTCP:8080 -sTCP:LISTEN >/dev/null 2>&1; then
  echo "Port 8080 is already in use. Stop whatever holds it and try again:"
  lsof -nP -iTCP:8080 -sTCP:LISTEN | tail -n +2
  exit 1
fi

echo "serving http://localhost:8080  (ctrl-c to stop)"
cd app/build/web && exec python3 -m http.server 8080 --bind 127.0.0.1
