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

# Replace the generated service worker with one that unregisters itself and
# drops its caches. Without this a browser that saw an earlier build on this
# port keeps serving it from cache, so fixes appear not to have landed and old
# bugs appear to come back. A demo is not worth debugging a stale cache over.
cat > app/build/web/flutter_service_worker.js <<'SW'
// Demo build: no caching. Undo any service worker a previous build registered.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      await caches.delete(key);
    }
    await self.registration.unregister();
    for (const client of await self.clients.matchAll({type: 'window'})) {
      client.navigate(client.url);
    }
  })());
});
SW

if lsof -nP -iTCP:8080 -sTCP:LISTEN >/dev/null 2>&1; then
  echo "Port 8080 is already in use. Stop whatever holds it and try again:"
  lsof -nP -iTCP:8080 -sTCP:LISTEN | tail -n +2
  exit 1
fi

echo "serving http://localhost:8080  (ctrl-c to stop)"
cd app/build/web && exec python3 ../../../demo/serve.py 8080
