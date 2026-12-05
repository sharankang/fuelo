#!/usr/bin/env bash
# Return the demo to a clean, known state between runs.
#
# Clears the demo user's logs and saved meals at the database level (the API has
# no delete-log endpoint, deliberately: a log is a historical fact rather than a
# draft), then re-applies the profile, pantry and a week of history.
#
# Usage, from the repo root:
#   ./demo/reset.sh
#
# Then, in the browser, RELOAD the page and run it once more:
#   ./demo/reset.sh
#
# The reload is what makes the app re-read everything. A reload also starts a new
# session, which clears ticked ingredients by design, which is why the script is
# run again afterwards. See demo/DEMO.md.
set -euo pipefail

cd "$(dirname "$0")/.."

EMAIL="abc@example.com"

if ! curl -fsS --max-time 5 http://localhost:8010/ >/dev/null 2>&1; then
  echo "Backend is not up. Start it with: docker compose up -d"
  exit 1
fi

echo "clearing the demo user's logs and saved meals..."
docker compose exec -T db psql -U fuelo -d fuelo -q <<SQL
DELETE FROM meal_logs  WHERE user_id IN (SELECT id FROM users WHERE email = '${EMAIL}');
DELETE FROM saved_meals WHERE user_id IN (SELECT id FROM users WHERE email = '${EMAIL}');
SQL

python3 demo/seed_demo.py
