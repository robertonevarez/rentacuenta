#!/usr/bin/env bash
# Starts Roberto's Google Chrome headless with a throwaway profile for agent-browser testing.
#
#   scripts/chrome-testing.sh          start (no-op if already running)
#   scripts/chrome-testing.sh stop     stop it
#
# Agents: run this as a background job; a normal tool call stops Chrome when it returns.
# Then drive it with: agent-browser --cdp 9333 open http://localhost:3100
# The built-in Factory browser pane can't change the viewport, so web checks use this instead.
set -euo pipefail

PORT="${CHROME_CDP_PORT:-9333}"
PROFILE="${CHROME_TEST_PROFILE:-/tmp/rc-chrome-profile}"
CHROME="${CHROME_BIN:-}"
if [[ -z "$CHROME" ]]; then
  for app in "$HOME/Applications/Google Chrome.app" "/Applications/Google Chrome.app"; do
    [[ -x "$app/Contents/MacOS/Google Chrome" ]] && CHROME="$app/Contents/MacOS/Google Chrome" && break
  done
fi
[[ -n "$CHROME" ]] || { echo "Google Chrome not found in ~/Applications or /Applications." >&2; exit 1; }

running() { curl -sf "http://127.0.0.1:$PORT/json/version" >/dev/null; }

if [[ "${1:-start}" == "stop" ]]; then
  pids="$(lsof -ti "tcp:$PORT" -sTCP:LISTEN || true)"
  [[ -n "$pids" ]] && kill $pids && echo "Stopped Chrome on port $PORT." || echo "Nothing listening on port $PORT."
  exit 0
fi

if running; then
  echo "Chrome already listening on port $PORT."
  exit 0
fi

nohup "$CHROME" --headless=new --remote-debugging-port="$PORT" --user-data-dir="$PROFILE" \
  --no-first-run --no-default-browser-check about:blank >/tmp/rc-chrome.log 2>&1 &
for _ in $(seq 1 20); do
  running && { echo "Chrome ready on port $PORT (profile $PROFILE)."; exit 0; }
  sleep 0.5
done
echo "Chrome did not start; see /tmp/rc-chrome.log." >&2
exit 1
