#!/usr/bin/env bash
# Boots the test server headless, waits for readiness, runs /beamprobe, stops.
# Pattern copied from drive-blockprobe.sh (2026-08-29), which worked without a
# TTY wrapper despite the console notes -- the FIFO-on-stdin form is sufficient
# for scripted single commands.
set -uo pipefail
{
# The harness directory stays OUT of git: it holds auth.enc and generated
# universe/ data. Only this driver is tracked. Override with HYTALE_TEST_SERVER.
SERVER_DIR="${HYTALE_TEST_SERVER:-$(cd "$(dirname "$0")/../../.scratch/hytale-server" && pwd)}"
if [ ! -f "$SERVER_DIR/run-server.sh" ]; then
  echo "No test-server harness at $SERVER_DIR -- see scripts/live-probes/README.md" >&2
  exit 1
fi
cd "$SERVER_DIR"
GAME="$HOME/.var/app/com.hypixel.HytaleLauncher/data/Hytale/install/release/package/game/latest"
JAVA="$HOME/.gradle/jdks/jetbrains_s_r_o_-25-amd64-linux.2/bin/java"
OUT="beamprobe-run.log"
FIFO="$(mktemp -u /tmp/hybeam.XXXXXX)"
mkfifo "$FIFO"

# EVIDENCE ROTATION -- do not clobber the previous build's log. Added 2026-12-19
# after running this driver on 0.8.3 destroyed the only 0.7.6 log, which was the
# baseline a timing question then could not be answered against. The figures had
# survived in the vault; the timings had not. Rotation is keyed on the existing
# log's own mtime, so the suffix says when that evidence was PRODUCED rather than
# when it was displaced.
if [ -f "$OUT" ]; then
  mv "$OUT" "${OUT%.log}-$(date -r "$OUT" +%Y%m%d-%H%M%S).log"
fi
: > "$OUT"
"$JAVA" -jar "$GAME/Server/HytaleServer.jar" \
  --assets "$GAME/Assets.zip" --disable-sentry --allow-op < "$FIFO" > "$OUT" 2>&1 &
PID=$!
exec 3>"$FIFO"

READY=no
for i in $(seq 1 300); do
  grep -q "Universe ready!" "$OUT" && { READY=yes; break; }
  kill -0 "$PID" 2>/dev/null || { echo "SERVER DIED EARLY"; break; }
  sleep 1
done
echo "READY=$READY after ${i}s"
sleep 5

echo "beamprobe" >&3
sleep 20
echo "/beamprobe" >&3
sleep 20
echo "stop" >&3
sleep 15
kill "$PID" 2>/dev/null
wait "$PID" 2>/dev/null
exec 3>&-
rm -f "$FIFO"
echo "DRIVER_VERDICT: COMPLETE"
}
