# Live Server Testing — operating notes

> **Verified against:** Hytale Server `0.6.1`. **Written:** 2026-08-29.
>
> **This document expires.** Like [`hytale-capability-audit.md`](hytale-capability-audit.md) it
> describes one build of a game in Early Access that updates every 2–6 weeks. Every command form,
> asset id and method signature below is a *hypothesis* after the next launcher update. Re-verify by
> executing, not by reading — see [Probe discipline](#probe-discipline).
>
> To confirm which build you are on:
> `unzip -p <HytaleServer.jar> META-INF/MANIFEST.MF | grep Implementation-Version`

> ### Partially re-exercised on `0.8.3`, 2026-12-19 — stamp deliberately NOT bumped
>
> The game updated `0.7.7` → `0.8.3` and five server sessions ran that day (PR #159). A good deal
> of this document was therefore executed rather than read, and **held**:
>
> | Still true on `0.8.3` | Evidence |
> |---|---|
> | The harness, `run-server.sh`, and mod-jar deployment into `mods/` | 5 boots, `Universe ready!` in 8–9s each |
> | `auth.enc` expiring, and `/auth login device` as the remedy | expired after 42 days with the documented `invalid_grant`; the remedy rewrote it and worked |
> | The auth failure presenting as the *client's* problem | pre-flight caught it before a join was attempted |
> | `ss -ltn` being a **false negative** — the transport is QUIC | `ss -lun` showed the listener throughout |
> | FIFO console control, and `stop` arriving as a real console command | `Console executed command: stop` in every run |
> | A headless boot holding **no** loaded region | `loaded survey … all out`, with and without a client |
>
> **The stamp stays at `0.6.1` anyway**, because what was *not* re-verified is most of what this
> document is: the in-game command forms, the weather gating, the asset and prefab ids, and the
> `--bare` / `--validate-assets` / `--auth-mode offline` flag behaviours. Bumping a verification
> stamp on the strength of the parts that happened to be exercised is precisely how a stamp stops
> meaning anything — and this file's own warning two paragraphs up is the thing that would be
> devalued. A focused pass that executes the rest is what earns `0.8.3`.
>
> One correction from that day: `.scratch/hytale-server/` is described below as "~24K". It is
> **349M**, almost all regenerated `universe/` plus 82M of `.cache/prefabs/`. That is the documented
> accumulation behaving exactly as the cleaning section predicts, not a new problem — but the figure
> is nine sessions stale and reads as a reassurance.

---

## Why this document exists

These facts were carried as **"Standing cautions"** in the vault's `Hytale_Session_Status.md` —
about thirty bullets across nine per-session sections, chained together by a closing line of the
form *"all session-7 through session-11 cautions still stand."* Assembling the real list meant
reading six sections spread over 750 lines of an 1857-line document, at session start, hours before
any of it applied.

That filing has a measured failure rate. The cwd rule was written on 2026-08-28, read at session
start on 2026-08-29, and violated three times that day. The predictor is frequency, not importance:
`git checkout main` before `gh pr merge` is 8 for 8 as pure prose because it fires at one rare,
deliberate moment, while a rule that fires on every keystroke gets skipped exactly when judgement is
cheapest to skip.

So the cautions were split by **half-life**. This file is the perishable, engine-specific half — the
part that expires when the game ships. It is the committed home for what was previously spread
across the session doc and `.scratch/hytale-server/README.md`, which is **git-ignored** and
therefore was never durable.

The permanent, method-shaped half stays in the session doc's canonical cautions section and in
`Hytale_Observations.md`.

---

## The test server harness

**One server directory, reused:** `.scratch/hytale-server/`. Per-session directories
(`native-objectives-spike/`, `act-ii-verify/`) had accumulated to **432M** by 2026-08-25, almost all
of it generated `universe/` chunk data that regenerates free on the next boot. Both were deleted;
the harness is now ~24K. **Reuse this directory rather than making a new one per session** — that is
what accumulated.

```bash
cd /home/stephaneb/Workspace/Projects/Hytale
./gradlew :mod:hytale:shadowJar
cp mod/hytale/build/libs/*-all.jar .scratch/hytale-server/mods/
bash .scratch/hytale-server/run-server.sh
# connect the client via Direct Connect to 127.0.0.1:5520
```

`auth.enc` and `permissions.json` are kept deliberately — they carry cached server credentials and
`hytale:Admin`, so no `/op` is needed. A fresh server directory starts unprivileged, and the
resulting permission refusal **reads exactly like a syntax error**.

> **`auth.enc` expires, and this paragraph used to say `/auth login device` was never needed.**
> Corrected 2026-10-20. The server authenticates against Hytale's OAuth service **on its own
> behalf**, and a stored *refresh* token has a finite life — the one written on 2026-08-29 was
> rejected 52 days later with `invalid_grant` / *"The refresh token expired."* So the server boots,
> binds the port, accepts the QUIC connection and validates the **client's** identity token, then
> refuses the login with `client.general.disconnect.serverAuthUnavailable` because it has no session
> token of its own to request an auth grant with.
>
> **The failure presents as the client's, and it is the server's.** From the client it is an
> ordinary connection failure. The only places it is visible are `[OAuthClient] Token refresh
> failed` near boot and `SEVERE [HandshakeHandler] Server session token not available` at each
> login attempt.
>
> **It is invisible to a headless probe**, which is why it went unnoticed: server auth is consulted
> only at a *client* login, so `/beamprobe` and `/pointprobe` both ran green that same day with the
> identical two failure lines in their logs. The first probe needing a client is the first that can
> see it.
>
> Remedy — run the server interactively (a FIFO-driven console cannot approve a browser code):
>
> ```
> bash .scratch/hytale-server/run-server.sh
> /auth login device     # approve the printed code in a browser
> /auth status           # expect an authenticated session
> stop
> ```
>
> That rewrites `auth.enc` and persists until the next expiry.
> `drive-weatheroverrideprobe-client.sh` now fails fast on this rather than waiting out its
> join timeout.

### Boot flags that do not do what they look like

- **Never `--auth-mode offline`.** It is a valid value of the flag's enum. The server accepts it,
  boots clean, binds the port — then refuses every client at login with *"offline mode is only valid
  in singleplayer"*. The failure is at login, not at boot, so everything looks healthy until a client
  tries to connect.
- **`--bare` and `--validate-assets` cannot check a mod's assets.** Under `--bare` the
  `PluginManager` never runs, so no mod loads. `--validate-assets --shutdown-after-validate`
  completes before mods load. Both then fail on `failed to validate instances`, which is unrelated
  and reads like a real failure. **Only a normal boot registers a mod's pack.**

### Cleaning the harness

Measure with **`du -sh .`, never `du -sh */`.** A glob cannot see dotfiles: **63M** hid in
`.scratch/hytale-server/.cache/prefabs/` through three cleanups that each reported success.

Delete by what is *not* on the keep-list: `auth.enc`, `config.json`, `permissions.json`,
`README.md`, `reference/`, `run-server.sh`.

---

## Console control

The server console needs a **real TTY**. Launched with plain redirected stdin, JLine falls back to a
`dumb` terminal and **silently ignores every typed command** — no error, no echo. Wrap it:

```bash
script -qfc 'bash .scratch/hytale-server/run-server.sh' /dev/null < fifo
```

**The FIFO holder must not expire, and must not share your shell's process group.** Two
requirements, each learned from its own failure, and the first fix was mistaken for sufficient:

1. `( sleep 3600 > fifo )` expired mid-session; the console stopped accepting commands, `stop` never
   arrived, and it presented as a hung server. Fixed with a holder that cannot time out.
2. The non-expiring holder then **died anyway** on 2026-10-21, signalled along with its launching
   shell. **The server read EOF on stdin, shut down gracefully, and kicked the connected player** —
   `Console executed command: stop` appears zero times in that log.

```bash
setsid nohup tail -f /dev/null > fifo 2>/dev/null &
```

> **This document described failure 2 as failure 1 for a session** — "the console silently stopped
> accepting commands, presenting as a hung server." That understates it: the server *exits*. The two
> are indistinguishable from the console side, which is exactly why the wrong one was recorded, and
> it sent the next reader looking for a hung console rather than a dead holder. Run the **server**
> under `setsid` too — `scripts/live-probes/server-up.sh` does both and prints `HOLDER alive`, since
> the holder's death is what ends a live session. *(Corrected 2026-10-22.)*

**Check liveness by port, not by process name.** `pgrep -f` / `pkill -f` match the shell running
them — that killed one of our own commands and, separately, reported an already-dead server as
"STILL ALIVE".

**Use `-u` (UDP), not `-t` (TCP).** Hytale's transport is QUIC, so `ss -ltn` reports NOT LISTENING
against a perfectly healthy server — a false negative that cost a round trip on 2026-10-21.

```bash
ss -lun | grep 5520
```

> This line read `ss -ltn | grep 5520` until 2026-10-22, while `server-up.sh` had already carried the
> `-u` correction and its reason in a comment. A doc recommending a check its own script documents as
> wrong is worse than no recipe: both failures here — the hung-console misattribution above and this
> one — report **absence**, and an absence is what a reader stops on. *(Corrected 2026-10-22.)*

---

## In-game commands

Required arguments are **positional**; optional arguments are **`--name=value`**:

```
/give <player> <item> --quantity=1
/objective reachLocationMarker add <id>      (places it at your position)
/objective start objectiveLine <id>
/objective history
/gamemode <adventure|creative|a|c>
```

**The chat box autocompletes as you type — that is a better authority than reading argument names
out of the jar.**

- **`/time set <hour>`** — or `dawn|midday|dusk|midnight`. **`/time set hour <n>` is not a command:**
  the wrong form parses, does nothing, and reports nothing. It cost a full sweep before `time` was
  read back to check.
- **`/objective locationmarker` has `enable`/`disable`, world-scoped.** A disabled marker fails
  silently and reads exactly like a broken asset.
- **`/objective complete objective <id>` reaches a state without exercising it** — it does not roll
  up to line-level bookkeeping.
- **`/weather set|get|reset` is console-runnable** (`AbstractWorldCommand`), so weather tests need no
  client. Placing markers and reading `/stormseeker` are player commands and do need one.

---

## Weather-gated content

**Never test weather-gated content with `/weather set`.** It freezes `environmentWeather`; the gate
then fails silently and reads exactly like a broken asset. Instead:

- use **natural** weather;
- **`/time set <hour>`** re-rolls every environment's forecast;
- **`time pause`** freezes a good state before placing markers.

**`weather reset` is not "clear".** It returns to *natural* weather, which can be a storm. A negative
control must force an explicit calm id (`Zone1_Sunny`).

---

## Assets and prefabs

- **Resolve assets by id, never by index.** `Env_Zone1_Plains` moved 65 → 64 → 65 across three
  restarts of the *same build*. A whole hour-sweep ran against the wrong environment before this was
  caught.
- **Prefab names are the path under `Server/Prefabs/` *with* the `.prefab.json` suffix.**
- **Use the 8-arg paste: `paste(…, 1, 4, store)`.** The 6-arg overload writes only into **resident
  chunks** and fails silently — eight successive zero-changed-block probe results were all the 6-arg
  call. With the 8-arg form, placement works **anywhere: no player, chunks unloaded**.
- **`setBlock` is a raw write with no support check.** There is no `placeBlock` in 0.6.1.

  > The capability audit's row describing `world.accessor.BlockAccessor` with `placeBlock`,
  > `testPlaceBlock` and eight `setBlock` overloads is **wrong for 0.6.1** — that class does not
  > exist. The real API is `IChunkAccessorSync`, with two `setBlock` overloads and neither of the
  > other two methods.

- **`ParticleUtil.spawnParticleEffect` is public static and takes a raw position.** A plugin can emit
  any shipped particle anywhere with no NPC; `ActionSpawnParticles` is merely one caller of it.
- **`ChunkPreLoadProcessEvent` fires on every chunk load**, so anything it writes must be idempotent
  via a world-read sentinel.
- **Crystal rock name ≠ shard name.** `Rock_Crystal_Water` drops Blue; `Rock_Crystal_Blue` drops
  Cyan. Read the `Gathering.Breaking.DropList`, do not infer from the family name.

---

## Probe discipline

- **Never place probe markers in a line.** The first `/residueparticleprobe` layout put three markers east
  and two were hidden by terrain and by each other. **A marker you cannot see is indistinguishable
  from one that never rendered.** Use distinct bearings and multiple heights.
- **Place the case you predict will be ABSENT first, while nothing else is on screen.** A marker
  missing among four others is ambiguous; one missing when it is the only marker in the world is not.
- **Signature inspection is a hypothesis; a probe executed on the current build is confirmation.**
  The capability audit was taken by `javap` against 0.5.9 and is materially wrong *per row* — two
  spot-checked rows are still accurate, which is worse than uniform rot, because it reads as
  trustworthy.
- **When a probe returns nothing, change one variable and re-run before explaining why.** Of seven
  iterations of the prefab-paste probe, five were faults in the *instrument* rather than findings:
  wrong metric, wrong location twice, a patch that deleted the method's only `sendText`, and a scan
  box smaller than the prefab.

---

## Inspecting the jar and assets

- **`grep` needs `-a` on class files.** Without it, matches in binary content are suppressed.
- **`unzip 'dir/*'` matches only one level deep.**

Both produced confident **false negatives** about the game's contents before being caught. Treat an
empty result from either as unproven, not as absence.

Regenerate asset vocabularies with `--generate-asset-schema` rather than trusting transcribed lists.
