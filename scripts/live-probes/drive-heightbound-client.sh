#!/usr/bin/env bash
# CLIENT-ATTACHED height-bound session: /signalprobe, /blockidprobe, /worldgen.
#
# WHY THIS DRIVER EXISTS. Hytale 0.8.3 removed SectionReader.canHoldY(int), which
# was the ONLY live source for the claim that the world is y = 0..319 -- a number
# AnchorParameters.worldHeight() still cites and every residue quantity inherits.
# Nothing replaced it: world height stopped being a property of the reader, and the
# ChunkGridBounds that arrived alongside belongs to entity-attached grids of at most
# MAX_SIZE_CHUNKS = 4, not to the main world. So the bound has to be MEASURED.
#
# WHY A CLIENT IS REQUIRED, when drive-signalprobe.sh is deliberately headless.
# Measured 2026-12-19 on 0.8.3: a headless boot holds NO loaded region --
# `loaded survey at y=64` returned out at all seven offsets, so /signalprobe
# reported `height bound: NOT MEASURED` and SIGNALPROBE_VERDICT: INCONCLUSIVE.
# That is the probe reporting absence correctly, not a failure. Chunk tracking is
# driven by connected players, so a loaded column to read at is exactly what a
# client provides and a console cannot. The engine's own /worldgen exposes no
# world-creation or chunk-loading subcommand to force one.
#
# THREE COMMANDS, ONE JOIN, because the scarce resource is a human at a client:
#
#   /signalprobe   -- THE question. Sweeps y across the boundaries actually in
#                     doubt (see HEIGHT_SWEEP in TerrainSignalProbeCommand) at a
#                     loaded column, reporting in / out / THREW for each. Read the
#                     TRANSITION, not any single row: an `out` high in a column can
#                     be an absent section rather than the ceiling.
#   /blockidprobe  -- the independent check on the same removal. It sweeps y to 319
#                     and prints the player's feet, so it reaches an out-of-range y
#                     by a different route than /signalprobe does. Any THREW here
#                     means the canHoldY guard those three call sites dropped was
#                     load-bearing after all.
#   /worldgen      -- deferral #18's second trigger: does it list a world-creation
#                     subcommand, or still only benchmark + reload? Free to ask once
#                     a server is up, and the first trigger already fired today --
#                     the boot log now reads HytaleAssetsWorldGenProvider{config=...}
#                     rather than HytaleWorldGenProvider{name=...}.
#
# NO HOLD WINDOW. Unlike drive-render-session-client.sh nothing here has to be
# LOOKED at -- every observable is a server-side number that lands in this log. The
# client is needed to load chunks, not to see anything.
#
# Probes fire from the CONSOLE, not chat: output runs to dozens of lines each and
# context.sendMessage goes to whoever issued the command, which in a chat box is
# unreadable.
#
# The whole body is wrapped in `{ ... }` so bash parses the file before executing
# any of it. That is the structural fix scripts/live-probes/README.md names as "two
# lines per file ... and it has not been applied": on 2026-11-07 a one-line comment
# edit to a running driver shifted byte offsets mid-run and resumed at a stale one,
# leaving an orphaned server up for four minutes. These runs last minutes while a
# session keeps working, so the exposure is wide and recurring.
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

  # A server already on 5520 is almost always the interactive one used to run
  # `/auth login device`. This driver must own the boot, because it needs FIFO
  # console control to fire the probes -- so say that rather than letting the second
  # boot fail on bind, which reads like an unrelated transport error.
  #
  # ss -lun, NOT ss -ltn: Hytale's transport is QUIC, so a TCP listener check is a
  # FALSE NEGATIVE on a perfectly healthy server.
  if ss -lun 2>/dev/null | grep -q ':5520'; then
    echo "  !! Something is already listening on 5520 -- probably a server you started by hand."
    ss -lunp 2>/dev/null | grep ':5520' | sed 's/^/  !! /'
    echo "  !! Type 'stop' in that server's window (or kill the pid above), then re-run this."
    echo "  !! This driver needs FIFO console control to fire the probes, so it must boot its own."
    echo "  !! Your client will need to reconnect once this driver's server is ready."
    echo "DRIVER_VERDICT: ABORTED (port 5520 already in use)"
    exit 1
  fi

  out="heightbound-client-run.log"
  fifo="$(mktemp -u /tmp/hyheight.XXXXXX)"
  mkfifo "$fifo"
  # EVIDENCE ROTATION -- do not clobber the previous build's log. Added 2026-12-19
  # after running this driver on 0.8.3 destroyed the only 0.7.6 log, which was the
  # baseline a timing question then could not be answered against. The figures had
  # survived in the vault; the timings had not. Rotation is keyed on the existing
  # log's own mtime, so the suffix says when that evidence was PRODUCED rather than
  # when it was displaced.
  if [ -f "$out" ]; then
    mv "$out" "${out%.log}-$(date -r "$out" +%Y%m%d-%H%M%S).log"
  fi
  : > "$out"
  "$JAVA" -jar "$GAME/Server/HytaleServer.jar" \
    --assets "$GAME/Assets.zip" --disable-sentry --allow-op < "$fifo" > "$out" 2>&1 &
  pid=$!
  exec 3>"$fifo"

  cleanup() { exec 3>&- 2>/dev/null; kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null; rm -f "$fifo"; }

  auth_remedy() {
    echo ""
    echo "  !! THE SERVER CANNOT AUTHENTICATE ITSELF -- no client can join, whatever it does."
    echo "  !! auth.enc's refresh token has expired. Everything else looks healthy: the port"
    echo "  !! binds, the QUIC connection is accepted, and YOUR identity token validates. The"
    echo "  !! refusal is the server's, not yours, and it reads as a plain connection failure."
    grep -ho 'invalid_grant[^"]*' "$out" | head -1 | sed 's/^/  !! server said: /'
    echo "  !! Remedy -- run the server interactively and refresh its credentials:"
    echo "  !!     bash $(pwd)/run-server.sh"
    echo "  !!     /auth login device     (approve the printed code in a browser)"
    echo "  !!     /auth status           (expect an authenticated session)"
    echo "  !!     stop"
    echo "  !! That rewrites auth.enc, so it persists until the next expiry. Then re-run this."
  }

  ready=no
  for i in $(seq 1 300); do
    grep -q "Universe ready!" "$out" && { ready=yes; break; }
    kill -0 "$pid" 2>/dev/null || { echo "  SERVER DIED EARLY"; break; }
    sleep 1
  done
  echo "  READY=$ready after ${i}s"
  if [ "$ready" != yes ]; then
    cleanup
    echo "DRIVER_VERDICT: FAILED (server never became ready)"
    exit 1
  fi

  # The generator identity, echoed here rather than left in the log, because it is
  # deferral #18's first trigger and it FIRED on 0.8.3.
  grep -ho "generator type: '[^']*'" "$out" | head -1 | sed 's/^/  generator: /'

  # Pre-flight on server-side auth, keyed on the restore-failure lines. Cheap check;
  # the authoritative one is the serverAuthUnavailable break in the join loop below,
  # which keys on an actual refusal rather than on a predicted cause.
  if grep -q -e 'Failed to restore session from stored credentials' \
             -e 'No valid OAuth tokens to create game session' "$out"; then
    auth_remedy
    echo "stop" >&3
    sleep 10
    cleanup
    echo "DRIVER_VERDICT: ABORTED (server auth unavailable -- client cannot join)"
    exit 1
  fi

  echo ""
  echo "  >>> CONNECT THE CLIENT NOW: Direct Connect 127.0.0.1:5520"
  echo "  >>> waiting up to 300s for a player to join..."
  joined=no
  refused=no
  for i in $(seq 1 300); do
    grep -q "Player joined:" "$out" && { joined=yes; break; }
    # A refusal is proof the wait is pointless. Without this the loop cannot tell
    # "operator has not connected yet" from "no client can ever connect", and spends
    # its full 300s either way.
    grep -q "serverAuthUnavailable" "$out" && { refused=yes; break; }
    kill -0 "$pid" 2>/dev/null || { echo "  SERVER DIED WHILE WAITING"; break; }
    sleep 1
  done
  echo "  JOINED=$joined after ${i}s"

  if [ "$refused" = yes ]; then
    echo "  A client reached the server and was REFUSED at login."
    auth_remedy
    echo "stop" >&3
    sleep 10
    cleanup
    echo "DRIVER_VERDICT: ABORTED (client refused: serverAuthUnavailable)"
    exit 1
  fi

  if [ "$joined" != yes ]; then
    echo "  no player joined, so no column is loaded -- /signalprobe would report"
    echo "  'height bound: NOT MEASURED' exactly as the headless run already did."
    echo "  Nothing was run, because re-measuring a known INCONCLUSIVE proves nothing."
    echo "stop" >&3
    sleep 20
    cleanup
    echo "DRIVER_VERDICT: ABORTED (no player joined)"
    exit 1
  fi

  # Let the join settle. The whole reason a client is here is that chunk tracking is
  # player-driven, and firing before that tracking exists would reproduce the
  # headless NOT MEASURED result and look like a 0.8.3 finding instead of a race.
  sleep 10

  echo ""
  echo "  --- /signalprobe: the height bound, measured at a loaded column ---"
  echo "signalprobe" >&3
  sleep 15

  echo "  --- /blockidprobe: the same removal, reached by a different route ---"
  echo "blockidprobe" >&3
  sleep 15

  echo "  --- /worldgen: deferral #18's second trigger (subcommand listing) ---"
  echo "worldgen" >&3
  sleep 10

  echo "stop" >&3
  sleep 20
  cleanup

  echo ""
  echo "  log: $SERVER_DIR/$out"
  echo "DRIVER_VERDICT: COMPLETE"
}
