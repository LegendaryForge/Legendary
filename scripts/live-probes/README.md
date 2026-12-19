# Live-probe drivers

Each script here boots the test server, issues one probe command from the console,
and prints the result. They exist because a probe is only evidence if someone can
re-run it.

## Why these are tracked and the server directory is not

The drivers are tracked. The harness they drive — `.scratch/hytale-server/` — is
**deliberately not**: it holds `auth.enc` (server OAuth credentials) and a
generated `universe/` that regenerates free on the next boot. Per-session copies of
it had reached 432M by 2026-08-25.

Each driver resolves the harness at `../../.scratch/hytale-server` and fails loudly
if it is absent. Override with `HYTALE_TEST_SERVER=/path/to/server`.

**These were untracked until 2026-10-20**, which is the reason this directory
exists. On that day §5.1 of the 0.7.2 capability assessment recorded measured
figures produced by `drive-weatheroverrideprobe-client.sh` while that script was
git-ignored — the same shape as the `2026-10-20 DEBT` observation about
`.scratch/n12-scan/`, which took three specs' numbers with it when it vanished. A
measurement whose driver is untracked can be neither reproduced nor checked; it can
only be believed or replaced.

**The last two were promoted 2026-10-21** — `drive-signalprobe.sh` and `server-up.sh` — and that
promotion found a second instance of the same hazard, one directory over. The harness still held
**diverged duplicates** of six already-tracked drivers, differing only in lacking the `SERVER_DIR`
resolution block above. Every run that session had used the untracked copies, which means the
tracked ones — the only ones with path resolution — **had never been executed at all**. That was
fixed by running `drive-signalprobe.sh` from this directory and confirming the harness resolved and
the log landed there rather than here; then the duplicates were deleted. They were not on the
keep-list in `docs/integration/live-server-testing.md`, so the project's own cleanup guidance
already treated them as disposable — what it had not anticipated was them being *run* in preference
to the tracked originals. **If you find a `drive-*.sh` inside the harness directory, it is a stale
shadow of a tracked file; delete it rather than run it.**

## A run no longer destroys the previous build's evidence

Every driver used to open its log with `: > "$OUT"` on a fixed filename, so **each run erased the
previous one** — including the previous *game build's*. That cost something real on 2026-12-19:
running `drive-featurelocality.sh` on `0.8.3` overwrote the only `0.7.6` log, and a timing question
that arose an hour later (a 6.6s slow-task warning — was it new?) could not be answered against a
baseline that no longer existed. The *figures* had survived, because they were written into the
vault; the *timings* had not, because nobody had thought to.

Each driver now rotates instead of clobbering, keyed on the existing log's own mtime:

```bash
if [ -f "$OUT" ]; then
  mv "$OUT" "${OUT%.log}-$(date -r "$OUT" +%Y%m%d-%H%M%S).log"
fi
```

The suffix is when that evidence was **produced**, not when it was displaced — the distinction
matters when the question is "what did the previous build do", which is the only question this
mechanism exists to keep answerable. Verified by executing: the `06:17` log survived a `06:48` run
byte-identical as `signalprobe-run-20261219-061737.log`.

**These accumulate, deliberately.** They are ~150K each in a harness that already holds 82M of
prefab cache, and `docs/integration/live-server-testing.md`'s cleanup guidance already deletes by
keep-list, which no rotated log is on. Measure with `du -sh .`, never `du -sh */` — a glob cannot
see the dotfiles where 63M once hid through three cleanups that each reported success.

## Verification status

A driver is a hypothesis about an engine that updates every 2–6 weeks. Re-verify by
executing, not by reading.

| Driver | Probe | Last run green | Against |
|---|---|---|---|
| `drive-heightbound-client.sh` | `/signalprobe` + `/blockidprobe` + `/worldgen` (**client required** — measures the world height bound that 0.8.3 removed `canHoldY` as the source of) | 2026-12-19 | **0.8.3** |
| `drive-signalprobe.sh` | `/signalprobe` (headless) | 2026-12-19 — **INCONCLUSIVE by design**: headless holds no loaded region, so the height bound reads NOT MEASURED. Use `drive-heightbound-client.sh` for that | **0.8.3** |
| `drive-anchordrainage.sh` | `/anchordrainage` (headless; Earth only, ~3.5 min) | 2026-11-07 | **0.7.6** |
| `drive-windchannels.sh` | `/windchannels` (headless; 5 regions, 3 controls) | 2026-11-07 | **0.7.6** |
| `drive-residueseparation.sh` | `/residueseparation` (headless; Earth only) | 2026-11-07 | **0.7.6** |
| `drive-featurelocality.sh` | `/featurelocality` (headless; Parts 1/1b/2 **and 4** — Part 4 reads prefab bounds, not terrain) | 2026-12-19 (x2) | **0.8.3** |
| `drive-blockspoofprobe-client.sh` | `/blockspoofprobe` | 2026-10-20 (partial) | 0.7.2 |
| `drive-blockspoofprobe.sh` | `/blockspoofprobe` (headless subset) | 2026-10-20 | 0.7.2 |
| `drive-weatheroverrideprobe-client.sh` | `/weatheroverrideprobe` | 2026-10-20 | 0.7.2 |
| `drive-weatheroverrideprobe.sh` | `/weatheroverrideprobe` (headless; expects SKIPPED) | 2026-10-20 | 0.7.2 |
| `drive-beamprobe.sh` | `/beamprobe` | 2026-10-20 | 0.7.2 |
| `drive-render-session-client.sh` | `/beamprobe` + `/markerprobe` (hold window is `$1`, default 900s) | 2026-12-19 | **0.8.3** |
| `drive-pointprobe.sh` | `/pointprobe` | 2026-10-20 | 0.7.2 |
| `drive-blockprobe.sh` | `/blockplacementprobe` | 2026-08-29 | **0.6.1 — unverified since** |
| `drive-prefabprobe.sh` | `/prefabprobe` | 2026-08-29 | **0.6.1 — unverified since** |

> **Do not edit a driver while it is running.** Bash reads a script incrementally, so changing the
> file mid-run shifts byte offsets and execution resumes at a stale one — which on 2026-11-07
> produced `syntax error near unexpected token ')'` partway through a probe, after the script had
> already launched a server, and left that server running for four minutes because the failure
> happened before the cleanup block. The edit was a one-line comment fix. **Every driver here is a
> top-level script and shares this exposure**, and these runs last minutes while a session keeps
> working, so the window is wide and recurring. The structural fix is two lines per file — wrap each
> body in a `{ ... }` group, which forces bash to parse the whole file before executing any of it.
>
> **APPLIED to all 16 scripts in this directory on 2026-12-19**, `server-up.sh` included — it is not
> a probe driver but it is a top-level script and carries the identical exposure, and it holds a
> server open for as long as a session keeps working, which is the widest window of any of them.
>
> Verified rather than assumed, because `bash -n` passing is **not** sufficient evidence here: a `}`
> in column 0 inside a heredoc could close the group early and the file would still parse, leaving
> the tail unguarded and reading as fixed. Four files do have an earlier `^}$` — they close
> functions (`cycle()`, `cleanup()`). What rules the hazard out is that all 16 parse clean **and**
> end with `}`: had the group closed early, that trailing brace would be an unmatched token rather
> than a silent pass. `drive-signalprobe.sh` was then run end-to-end to confirm the wrapped form
> still executes (`DRIVER_VERDICT: COMPLETE`).

**`drive-residueseparation.sh` was absent from this table from the day it shipped** (session 30)
until 2026-11-07, and nothing reported it: `checkDocsOrganization`'s indexing rule covers `docs/`,
and this file is under `scripts/`. So the one table listing which probes exist, and which game build
each was last green against, is maintained by whoever remembers — the arrangement that rule exists to
replace. Recorded rather than fixed with a guard, since the guard would be a change to `buildSrc` and
this is a two-row correction.

`server-up.sh` is **not** in the table because it is not a probe driver — see below. It is
nonetheless the **only** route to `/featurelocality`'s Parts 3 and 4, which read the topmost solid
block and so need loaded chunks: boot with `server-up.sh`, connect a client, then
`echo featurelocality > .scratch/hytale-server/console`. The headless driver above covers Parts 1,
1b and 2, which are the critical-path ones.

**`server-up.sh` ran green against `0.7.6` on 2026-11-07** with no changes needed, across five
boot/stop cycles. Worth recording because the game had just moved `0.7.4` → `0.7.6` and this
directory's own warning is that the harness expires with the build — that warning was right to
exist and, this time, did not fire.

The last two predate the 0.7.2 migration and are promoted as-is, labelled rather
than silently endorsed. `/prefabprobe` in particular is known to have changed
behaviour: `World.waitForFutureWithoutLock` was removed in 0.7.2, so it is now an
async chain and **no longer prints when it returns**.

`drive-render-session-client.sh` ran green on 2026-10-20 and closed both of §8's
rendering questions — beams render, and the `spawn`-returns-null anomaly was a headless
artifact (`5 VALID / 0 null` with a client attached). It was committed the same day
marked **never run**, which was correct at the time: compiling against the real jar is
strictly weaker than having executed, and this table exists because a driver is a
hypothesis until it runs.

**Its first run exposed three defects in the instruments, which is the point of running
them.** One was an ordering bug in this driver: `/beamprobe` fired *first*, and its
holders have a 60s lifetime, so the beams expired within seconds of the 15-minute hold
beginning — the window that exists purely so a human can look at them did not overlap
their lifetime. `/beamprobe` now fires **last**, immediately before the hold. The other
two were in `/markerprobe` and are recorded in its javadoc: it graded its own
non-idempotence as an engine failure, and its assertion details restated expectations
instead of observed values, so a FAIL line read `isRevealed == false` on a call that had
returned `true`.

## `server-up.sh` — a third shape

The drivers above boot, fire, and stop. `drive-blockspoofprobe-client.sh` boots, fires, and
**holds**. `server-up.sh` boots and **holds without firing anything**, leaving a console FIFO at
`.scratch/hytale-server/console` that accepts commands for as long as the server lives:

```bash
bash scripts/live-probes/server-up.sh
echo signalprobe > .scratch/hytale-server/console
echo stop        > .scratch/hytale-server/console
```

It exists because the fire-and-stop shape is wrong whenever a human must get into position
*between* boot and probe. `/signalprobe` is the case that forced it: its decisive readings need a
player standing somewhere specific — underground, beside a light source, at the surface at a
chosen time of day — and a driver that fires on a timer either probes before the operator has
arrived or guesses how long they will take. On 2026-10-21 the same server was held open while five
readings were taken at five positions, which is five client joins the fire-and-stop shape would
have cost.

Two details in it were learned the hard way and are not obvious:

- **The FIFO holder is `tail -f /dev/null`, not `sleep N`.** A sleep-based holder expired
  mid-session once; the console then silently stopped accepting commands and the failure presented
  as a hung server.
- **The readiness check reads `ss -lun`, not `ss -ltn`.** Hytale's transport is QUIC, i.e. **UDP**,
  so the TCP-only form reports `NOT LISTENING` for a perfectly healthy server. That false negative
  was reported to the operator as "the server is down" before it was caught.

## Client-attached vs headless

Most probes answer headless. Two classes do not:

- **Anything whose subject is a player.** `/weatheroverrideprobe` operates on a
  player's `WeatherTracker` and observes a packet to that player's connection. With
  no client it reports `SKIPPED`, never `PASS` — that is no run, not a degraded one.
- **Anything whose observable is rendering.** `/beamprobe` can confirm the server
  accepted a beam; only a client can confirm it was drawn. `/markerprobe` likewise
  confirms the discovery gate flipped, never that an icon appeared on the map.

`drive-render-session-client.sh` is the driver for that second class, and it is the
one script here that fires **two** probes. The pairing is not convenience: the scarce
resource for a rendering question is a human at a connected client, not the server, so
the right unit of work is one join per *hold window* rather than one per probe.
Splitting `/beamprobe` and `/markerprobe` would make the operator connect twice to
answer two halves of the same question. It also fires `/markerprobe` **twice** —
`WorldMapManager` is a `TickingThread`, so a registered `MarkerProvider` publishes
asynchronously and the first invocation cannot observe its own effect. An absent
marker on run 1 is expected; on run 2 it is a finding.

`drive-weatheroverrideprobe-client.sh` waits for `Player joined:` and fires the
probe itself, so there is no window to mistime.

`drive-blockspoofprobe-client.sh` is the exception to the fire-and-stop shape: it
runs the probe and then **holds the server open** (default 900s, overridable as
`$1`) because that probe's decisive test is a list of things only a human can
observe — does the spoofed block render, does it survive a neighbour change, a
chunk reload, a relog. Nothing is measured during the hold, and the probe says so
rather than implying its silence is a result. It fires from the **console**, not
chat: probe output runs to ~60 lines and `context.sendMessage` goes to whoever
issued the command, which in a chat box is unreadable.

## Two failure modes that cost a session each

**Server-side auth expiry.** The server authenticates against Hytale's OAuth
service on its own behalf, and a stored refresh token expires (observed: 52 days).
The server then boots, binds the port, accepts the connection and validates the
*client's* token — then refuses the login with `serverAuthUnavailable`. It presents
as the client's failure. Headless probes never see it, because server auth is only
consulted at a client login. Remedy: run `run-server.sh` interactively, then
`/auth login device` and approve the code in a browser. The client driver now
fails fast on this instead of waiting out its join timeout.

**A server already on 5520.** Usually the interactive one used for that auth. The
drivers need FIFO console control, so they must own the boot; the client driver
pre-checks the port and says so rather than failing on bind.

Full operating notes, including the console TTY/FIFO requirements and the boot
flags that do not do what they look like: `docs/integration/live-server-testing.md`.
