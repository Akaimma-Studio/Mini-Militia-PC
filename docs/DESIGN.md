# Jetbrawl design notes

Engine choice, architecture, risks and plan. Written before Milestone 1 and updated when a decision changes.

## 1. Engine

**Chosen: Godot 4.7, GDScript, Compatibility (OpenGL) renderer.**

The project is steered by an AI agent from the command line, so "can the whole loop be driven without
clicking in an editor" counted as much as engine features.

| Engine | 2D / 2.5D fit | Self-hosted UDP multiplayer | Steerable from a CLI | Verdict |
| --- | --- | --- | --- | --- |
| Godot 4 | Native 2D renderer, small runtime | ENet (UDP) built in, headless server mode | Scenes and scripts are plain text; `--headless`, `--import`, `--script`, `--export-release` | Chosen |
| Unity | Strong 2D | Good third-party stacks | Batch mode exists, but projects lean on the editor, GUID-linked assets and an account login; multi-GB install | Slower loop, more that cannot be checked from text |
| Unreal | Built for 3D | Excellent, but heavyweight | Long C++ builds, binary Blueprints and assets | Overkill |
| Web (Phaser + Node) | Fine | Browsers cannot send raw UDP | Excellent | Fails the UDP requirement |
| Custom (raylib, MonoGame, Bevy) | Fine | Bring your own | Excellent | Would spend the budget on UI, audio and packaging |

Checked on this machine during Milestone 1, not assumed:

- Godot installs with one `winget` command and ships a console executable that prints to stdout.
- The simulation tests run with `--headless -s` and return an exit code.
- A windowed run can be scripted and saves screenshots that the agent reads back.
- Synthetic key and mouse events go through the real input pipeline, headless.

Rendering uses the Compatibility renderer: the game is flat-shaded 2D, and OpenGL 3.3 runs on almost any PC.

**Blender** is not used yet. All Milestone 1 art is drawn in code (characters from capsules and discs, the map
and backdrop as generated meshes), which keeps it original, resolution-independent and editable as text. If
later milestones want pre-rendered props or normal maps for lighting, Blender can be driven the same way
(`blender -b -P script.py`).

## 2. Architecture

```
            InputFrame per player per tick
 keyboard ──► LocalInput ─┐
 bots     ──► BotBrain   ─┼─►  GameSim.step()  ──►  events ──► GameView (draws), Hud
 network  ──► (M3)       ─┘        │
                                   └─ PlayerController, WeaponSystem, projectiles, damage, respawn
```

- **`src/sim`** is the game. Fixed 60 Hz step, no nodes, no `Input`, no rendering. State lives in plain
  objects (`PlayerState`, `Projectile`). Each step takes one `InputFrame` per player and appends to an
  `events` list (shot, impact, damaged, died, spawned, jumped, landed, reload).
- **Collision** is hand-written: an axis-aligned body box against the terrain, with swept tests for
  projectiles. It is simple on purpose: a client has to be able to re-run several ticks of movement in one
  frame during reconciliation, which engine physics bodies do not do cleanly. Terrain is exact rectangles
  plus free-form rock shapes that are sliced into 4-pixel columns of solid spans; both are indexed by x, and
  nothing outside `World` walks the lists.
- **`src/view` and `src/ui`** only read. Rendering interpolates between the last two ticks, so motion stays
  smooth at any frame rate, and the local player's weapon follows the mouse every frame.
- **Data** drives behaviour: `tuning.json`, `weapons.json`, `maps/*.json`. Weapons are entries in a table;
  `WeaponSystem` has no weapon-specific code.
- **Events** are the only channel from rules to presentation. In Milestone 3 the same events travel from
  server to clients.

## 3. Networking (Milestones 3 and 4, as built)

**Model:** authoritative server, clients that predict the whole match and correct themselves from snapshots.

- **Server** (`src/net/net_server.gd`). The host is a listen server: it plays directly on the true `GameSim`
  and a `NetServer` beside it lets others in. Only the server applies damage, kills, pickups and spawns.
  The class knows nothing about sockets: it is handed a `send` callable, so the tests drive it with a fake
  network.
- **Wire** (`src/net/enet_link.gd`). ENet over UDP used directly (`ENetConnection`), not Godot's scene
  replication, because prediction needs explicit control over ticks and sequence numbers. Channel 0 is
  unreliable (inputs, snapshots), channel 1 reliable (hello, welcome, events).
- **Client to server:** one input frame per tick (7 bytes), each packet repeating the last eight, so a lost
  packet costs nothing. The server applies them strictly in order, one per tick; if none has arrived it
  repeats the last one, and if more than ten are waiting it skips ahead so delay stays bounded. Each
  snapshot tells the client how many of its inputs were waiting, and the client runs a tick more or a tick
  fewer now and then to keep that number small.
- **Server to client:** 20 snapshots a second. A snapshot is the *entire* simulation state
  (`src/sim/sim_codec.gd`), not a selection of fields, compressed with zstd: about 1.1 KB with eight
  players fighting. It also carries the input every player was holding and the number of the last input
  of this client that the server applied. Events go separately on the reliable channel every tick they
  occur, so a kill is never lost and never doubled. Measured: 21 KB/s of snapshots and 6 KB/s of events per
  client in a full fight.
- **Prediction** (`src/net/net_client.gd`). The client owns a complete `GameSim`. On a snapshot it
  overwrites that simulation, then replays the inputs the server has not applied yet, which puts it back
  in its own present. Other players are carried forward on the input they were last seen holding. This
  was chosen over "predict only my own body, interpolate the rest in the past" because the simulation is
  already a pure function of state and inputs: predicting everything reuses it unchanged, and moving
  platforms, crates, pads and projectiles need no special cases. The price is that a remote player who
  changes direction is drawn slightly wrong until the next snapshot; figures ease to their corrected place
  instead of jumping (`PlayerView.net_offset`).
- **Exactness.** The codec writes players and projectiles by walking their script variables, floats as
  doubles, so nothing is rounded and a field added later cannot be forgotten. Inputs are quantized before
  the client uses them, so both ends compute from the same numbers. The test that guards this: with
  everyone's hands off the keys, the state a client predicts for tick T is byte-for-byte what the server
  has at T.
- **Which events are shown from where.** A replay would repeat events, and a prediction can be wrong, so:
  the local player's own cosmetic actions (shot, jump, jet, reload, switch, pad, ring and so on) are shown
  from prediction, once, when the key goes down; everything else (damage, deaths, explosions, pickups,
  objects, other players' actions, round state) is shown when the server reports it.
- **No lag compensation yet.** The client aims at where it predicts others to be at the tick its input will
  be applied, so with steady targets what you see is what the server checks. It is left out until real
  latency numbers say it is needed.
- **Pause.** In a network game the pause key opens an overlay and the match carries on; the host losing
  window focus no longer stops everyone.
- **Lobby (added at the user's request after the first release).** Hosting from the menu opens a lobby
  rather than a running round. The server has three phases: lobby, countdown, playing. While it is not
  playing it does not step the simulation or send snapshots; it sends a small reliable LOBBY message
  (phase, countdown, who is here and who is ready) whenever something changes and a few times a second
  regardless, so a client can tell a quiet lobby from a dead link. Clients send READY. Start is refused
  unless every person who joined is ready (the host and bots always are); it begins a five second
  countdown, which is called off if anyone un-readies or a newcomer walks in. When it ends the match is
  restarted so everyone spawns fresh, and the first snapshot moves each client from the lobby screen into
  the game. Joining after the start still goes straight in. `src/ui/lobby.gd` only draws what it is told
  and reports clicks; the rules live in `NetServer`, where the tests can reach them. The protocol number
  went from 1 to 2, so a copy without the lobby is turned away rather than left hanging.

**Game codes: joining across networks with no setup** (added after the user tried the first lobby: UPnP
was refused by their router, and they did not want to run a tunnel program). The pieces:

- `StunProbe` asks two public STUN servers what address and port a local UDP port appears to come from.
  It has to use the very port the game will use, and ENet cannot receive a STUN answer on its own socket,
  so the probe binds the port first, on a thread, and the game opens the port when the probe is done; the
  lobby is on screen meanwhile. Two servers, because if they report different ports the router maps per
  destination (symmetric) and nobody can aim at this PC; the lobby then says so instead of promising.
- `RoomCode` is six characters. It names two notice boards (hashes of the code, one for the host and one
  for joiners) and is the AES key for what is written on them.
- `HostMeet` and `JoinMeet` hold the logic and talk to "a board": anything with `post`, `ask`, `listen`
  and `take`. `NtfyBoard` is the real one (ntfy.sh over HTTPS: one streaming connection to listen, one
  request to ask, a note or two to post, growing pauses on retry). The tests use an in-memory board, so
  the test suite never touches the service.
- The host pins its public and local addresses; a joiner reads them, pins its own public address, and the
  host fires packets at it from the game socket (`ENetConnection.socket_send`) five times a second for
  ten seconds. The joiner fires a short burst the other way and then connects from the port it announced.
- `EnetLink.connect_many` tries several addresses for one host side by side, each from its own socket
  (ENet allows one outgoing connection per socket); the first to answer is kept. Behind the same public
  address the local addresses are tried first.
- The host sends a small packet to the STUN server every 15 seconds so the router keeps the mapping.
- A meeting point was unavoidable: without some third place, a host cannot learn where a joiner is
  coming from, and punching needs both sides to send. The user chose the free public service over
  hosting their own. What that costs is written in the README: it is someone else's service, the host's
  note sits there scrambled for up to 12 hours, and a six-character key is not strong secrecy.
- **What the first real test taught.** Two homes on two providers, both reporting one public port for all
  destinations, found each other and failed to link, in both directions. The first design had the joiner
  fire as soon as it had read the host's note, several hundred milliseconds before the host could learn of
  it. On Linux-based provider NAT (very common), a packet arriving for a port that has not yet sent to
  that source can be accepted for the router itself and leave a connection-tracking entry behind; when
  the inside PC then sends to the same source, its packet collides with that entry and is given a
  different public port, and the two sides miss each other for as long as packets keep the entry alive.
  The answer is to start both sides together: the joiner's note is the signal, the host fires on reading
  it, and the joiner fires on seeing its own note echoed from the same board (measured on one PC through
  ntfy.sh: about 10 ms apart). Because the note does not reach both at exactly the same time, the joiner
  makes up to eleven attempts, each from a fresh port (a stale entry is tied to the port pair), sweeping
  a hold-back of 0 to 80 ms either way, then 900 ms either way for routers where one side plainly first
  is what works. The host fires on every tick for three seconds per attempt. This is a reasoned fix for
  an unseen cause: it has not yet been confirmed between those two homes.
- **Measured, not guessed (after the simultaneous start also failed).** With the joiner hearing the host
  on none of eleven tries, the next step was a test that one PC can run alone, against a public STUN
  server that has a second port and will answer from it on request (RFC 5780 style;
  `stun.voipgate.com`). On the user's connection: (1) a local port comes out of the same public port
  toward both server ports; (2) an answer sent from the port we had not written to does not get in;
  (3) after such uninvited answers, our own packet to that port leaves from a different public port
  (65003 became 16618, 65004 became 19562). So the provider's NAT does punish an uninvited packet, and
  since each side's first packet is uninvited at the other, neither order works, and simultaneity would
  have to be closer than the one-way delay between two homes in one city, which a game tick cannot hit.
  (4) If the PC first sends packets with a small hop limit to that port, the server's answers get in
  three out of three and the port stays, for limits of 3 and up; 1 and 2 fail, which puts the
  provider's NAT three hops out. That is the quiet opening now used: the joiner opens its own NAT with
  short-lived packets that expire before the host's network, asks the host to send first, listens, and
  only answers over the full distance once it has heard the host. No timing is involved. The hop limit
  must reach our provider's NAT and stop short of theirs, so several are tried, each from a fresh port.
  Godot cannot set a hop limit, so `TtlPunch` asks Windows through PowerShell (about half a second);
  the address it is given comes from the other player's note and is checked to be a bare IPv4 address
  before it is put on a command line. The same test through the game's own helper gave the same result.
- **The relay (added when the quiet opening also failed between the two homes).** Four versions of
  hole punching had been tried against two provider networks of which only one could be examined, and
  each failed in the field. Rather than a fifth, the game got the one thing that works on any network:
  a relay both sides connect out to. It is a Cloudflare Worker with one Durable Object per game
  (`relay/src/index.js`), chosen because it needs no server to rent and no card: the user created a free
  account and ran `wrangler deploy`. WebSockets with the Hibernation API, nothing stored, frames
  forwarded untouched with a three-byte header on the host's side. `RelayLink` is the game's side and
  reports events in the same shape as `EnetLink`, so `NetServer` and `NetClient` did not change at all:
  the transport-agnostic design paid for itself here. A host holds a relay connection beside its own
  port and peers that arrive through it are numbered from 100000 up; a joiner makes two direct attempts
  and then switches. Everything through the relay is reliable and ordered (it is TCP underneath), which
  the netcode tolerates since it never depended on loss. To stay inside the free plan's daily request
  count (incoming WebSocket messages are billed twenty to one), a relayed client sends its input packet
  every other tick; each packet already carries the last eight frames. Measured from one PC: about
  95 ms added to the round trip. `tools/local_relay.gd` speaks the same frames on this PC so the game's
  side can be tested without the service.
- **Platforms.** One code base, three builds from this Windows PC: Windows (`build.bat`), Android
  (`build_android.bat`, debug-key signed) and macOS (`build_mac.bat`, a universal app with Godot's
  built-in ad-hoc signature, since notarizing needs a paid Apple account). Platform differences are kept
  to input (touch controls on phones, `OS.has_feature("mobile")`) and the quiet opening, which needs
  PowerShell and so is skipped where `TtlPunch.available()` is false. A cross-platform test (emulator
  joining a PC) found the codec numbering weapon names by memory order; names now travel in
  alphabetical order.
- Connections whose own side cannot be punched (symmetric NAT) are told so; with the relay that is now
  information rather than a dead end. UPnP and a tunnel address remain as manual ways in for a host who
  wants a direct link badly enough.

**Address codes, UPnP and tunnels** (`src/net/join_code.gd`, `src/net/upnp_port.gd`): the fallbacks. An
address code is the host's IPv4 address (and port, if not the usual 27815) in a 32-letter alphabet without
0, 1, I and O, with a CRC-8 check: 8 or 12 characters. The join box also takes a plain `host:port`. UPnP
is off unless the host asks, runs on a thread, removes its mapping on exit, and says so when the router is
itself behind another network. playit.gg's site (read December 2026) lists plain UDP tunnels on its free
plan.

**Verified:** everything above on one PC, including a real round trip through ntfy.sh and real STUN
answers. **Not verified:** a punch between two different routers (one PC cannot do it), the Windows
firewall prompt, UPnP against a real router, a real tunnel.

## 4. Risks

| Risk | Why it matters | Plan |
| --- | --- | --- |
| Prediction disagrees with the server | Rubber-banding ruins movement feel | Pure step function, determinism test, smoothing of small corrections; build a latency and packet-loss simulator into the transport before tuning |
| Tunnel behaviour | Free tunnels may not carry UDP, may cap rate or MTU, and relay latency adds 30 to 100 ms | Keep packets under 1200 bytes, make interpolation delay adjustable, show ping and loss in the HUD, **verify playit.gg's current UDP offering before promising it** |
| Hit registration at high ping | Shots that looked good miss | Not built. Clients aim at predicted positions, which is right for steady targets; add bounded server-side rewinding if playtests at 100 ms and more show misses |
| Windows firewall | First launch as host triggers a firewall prompt; declining blocks joins | Explain in the host screen and README; connection test button |
| Feel cannot be judged by the agent | Tests prove behaviour, not fun | All tuning in JSON; needs play sessions from a person after each milestone |
| Draw-call cost | Found in M1: every circle and line was its own draw call, 10 ms per frame | Fixed in M1: scenery is baked into meshes and moving things batch through one texture. Measured on Burrow Hill with 8 players at 1440p: about 0.6 ms of render CPU and 0.5 ms of GPU per frame, 0.6 ms per game tick |
| Standalone build | Needs a 1 GB export-template download; unsigned .exe triggers SmartScreen | Milestone 5; document the warning |
| Scope | Eight weapons, three maps, three modes, menus, audio, netcode | Milestones with a test gate each; nothing is called done until it is verified |

## 5. Plan and gates

| Milestone | Delivers | Gate before moving on |
| --- | --- | --- |
| 1 | Movement, jetpack, aiming, rifle, one map, health, death, respawn, bots, HUD | Done. Tests pass; feel still needs a person to confirm |
| 2 | Pistol, SMG, shotgun, sniper, rocket launcher, grenades, melee; switching; reserve ammo; explosions with knockback; pickups; armor; head zone, range falloff, crouch; rounds; sound (brought forward) | Done. Per-weapon tests pass; pickups respawn; blast damage falls off with distance. Needs a playtest for balance, feel and how it sounds |
| 3 | Wire, server, lobby with ready and countdown, join mid-match, prediction, reconciliation, disconnects | Met on one PC: a host and two clients over loopback agree on the score; over a simulated 50 to 85 ms and 8% loss own-position error averages under a pixel and no kill is lost or doubled. Still owed: a match between two PCs |
| 4 | Join codes, tunnel address, UPnP, ping display, timeouts | Built. Gate not met: a match between two networks through UPnP or a UDP tunnel has not been played |
| 5 | Three maps, FFA and team deathmatch, menus, settings, key remapping, audio, .exe export | Full checklist from the brief |

## 6. Decisions log

- **Name and look.** The brief's working title belongs to an existing game, so this project uses its own
  name, characters and art. The genre and mechanics are the reference, not the specific game.
- **Jetpack fuel is unlimited (changed at the user's request, overriding the brief's fuel system).** The
  tank rules are still there behind `jet_unlimited` in `tuning.json`, tested, and can come back as a host
  option: fuel drains while thrusting and does not regenerate while the key is held. With free flight the
  boost pickup would do nothing, so it now makes flight and running 35% faster for its duration.
- **Fire rate carry.** The weapon cooldown keeps the fraction of a tick it overshoots, so the rate in
  `weapons.json` is exact even when the interval is not a whole number of ticks.
- **Mouse.** The system cursor position is used directly (hidden, with a drawn crosshair) for the lowest
  latency. A sensitivity setting needs a captured, relative-motion cursor; that comes with settings in M5.
- **Art direction (revised after the first playtest feedback).** The first pass used robots in a steel city,
  which read as the wrong genre. It is now cartoon troopers on outdoor terrain: rock, grass, timber, pines.
  These are conventions the genre shares. The designs are this project's own, and nothing is modelled on
  another game's characters or maps. No third-party art or audio is used.
- **Rules adopted from the genre.** A head zone worth +50%, full damage to half range then a slide to half,
  crouching that removes the head zone and halves blast damage, and a boost pickup for the jetpack. The
  numbers are this project's own and live in `tuning.json` and `weapons.json`.
- **Hit zones are rectangles.** A head box above a body box, both checked by the same swept test as walls.
  Cheap, exact for fast bullets, and trivial to replay on a client.
- **Weapon switching sends a slot, not "next".** The wheel is latched on the input side into a wanted slot
  that is repeated every tick until the simulation shows it in hand, so a lost or repeated packet cannot skip
  a weapon. A wheel notch is shorter than a tick, so it is caught as an event rather than polled.
- **Pickups.** Walking over something useful takes it, with no key involved. A new weapon is drawn at once;
  with full hands the spare gun makes way for it, and the unlimited sidearm is never given up.
- **Controls reworked after the second round of feedback.** The user reported the controls as unintuitive
  and picked all four suspects. (1) Flying is one key: W and Space are bound to both jump and jetpack, so a
  tap hops and a hold flies; S crouches on the ground and dives in the air. (2) Every gun fires while the
  trigger is held, and an empty magazine reloads by itself. (3) Grenade is the right mouse button, melee the
  middle button or V, and weapons are picked up by walking over them; with full hands the spare gun makes
  way, never the sidearm and never the gun in hand unless there is nothing else. (4) The camera is zoomed out
  to 0.85, leans less toward the cursor and shakes less. The pause screen lists every control.
  One consequence: every default jump key also thrusts, so the tap-versus-hold jump height from the brief
  only shows as hop versus flight. The variable-height jump is still in the rules for a jump-only binding.
- **Irregular terrain (added after the third round of feedback).** Flat rectangular platforms were a large
  part of why the game played poorly. The user supplied a map from another game as a reference; it was used
  for the kind of features wanted (slopes, a tunnel, a base at each end, floating rocks), not traced. The
  layout, mirrored where the reference is not, and the rock and turf treatment are this project's own.
  How it works: a rock shape is a polygon, cut at load into columns of solid spans. Movement stays a box:
  it steps over rises up to `step_height`, refuses faces steeper than `max_walk_slope` by checking whether the
  ground keeps rising beyond the step, follows the ground down so feet do not skip on a descent, and cuts
  fast moves into short hops so thin rock cannot be skipped. The box rests on its uphill corner, so the
  character is drawn lowered onto the slope. Hit normals are recovered from neighbouring columns so sparks
  and grenade bounces leave a slope at the right angle. Measured with six bots: 0.23 ms per tick.
- **The main map was rebuilt as a hill fortress (fourth round of feedback).** Ridgeback was judged empty,
  plain and lifeless ("rectangles and stones everywhere", nothing to interact with). Three changes answer it.
  *Shape:* maps can now cut `caves` out of rock, and every rock outline is rounded and roughened at load by
  `TerrainShaper`, seeded from the map id so every machine builds the same terrain. *Toys:* pads, rings,
  teleporters, hazards, barrels, crates and moving platforms, defined in the map file with their live state in
  packed arrays on `GameSim`. *Look:* rock with a lit rim, soil, strata and embedded stones; caves drawn as
  dark hollows with dirt floors, stalactites, timber frames and lanterns; bushes, stumps and boulders grown
  along walkable edges; a foreground layer of grass in front of the characters; animated lava, flags, pads,
  rings and doors.
- **Dynamic solids.** Crates and platforms live in a small slot table on `World`, indexed once over
  everywhere they can ever be, and consulted after the static terrain by every query. Static worlds take the
  identical code path as before.
- **Platforms never push or crush.** A platform's place on its track is an integer `phase` in ticks (not the
  simulation tick, which keeps counting while a finished round is frozen). Each tick it finds its riders,
  commits its new position, and carries them; if a rider would be carried into something, or anyone else is
  in the way, the move is undone and it waits. A crate likewise will not reappear around a player. This
  cannot leave anyone inside terrain, which a crush rule could (spawn protection blocks the damage).
- **Barrels chain through a fuse.** A destroyed barrel burns for a moment and remembers who lit it, then
  explodes through the ordinary blast code. That staggers a row of barrels over several ticks and passes the
  kill credit down the chain without recursion. Barrels stop shots but not movement.
- **Hazard kills are credited.** Damage records who dealt it and when; falling into lava within a few seconds
  of being hit gives the kill to that player, otherwise it counts against nobody.
- **Burrow Hill was enlarged about threefold (fifth round of feedback: "the map is too small").** It is now
  8000 x 2260 on three levels, built from several overlapping rock shapes rather than one. Four things were
  added because a map that size needs them, not for their own sake. *Spawning:* the old rule (furthest point
  from every enemy) would mean a long empty walk, so a spawn must now be a safe distance from enemies and
  among the nearest such points to them; it also skips any point a crate or platform is sitting on.
  *Minimap:* built once by sampling the collision itself. *Bot count:* the map file suggests one.
  *Bots that cross the map:* see the next entry.
- **What the bot trace showed.** After the enlargement six bots managed 0 to 12 kills in 90 seconds. A trace
  of their positions showed them pinned against cave ceilings: they thrust upward whenever a target was above
  and out of sight, and the roughened ceilings have small bumps that stopped all sideways motion. Fixes:
  a flying body now slips under a ceiling bump the way a walking one steps over a kerb (which helps human
  players in caves just as much); bots do not thrust under a roof, let go when pinned, give up for a while on
  a target they cannot reach, follow `hints` in the map to change level, and otherwise wander to a pad, door
  or shaft. Result on three seeds: 26 to 30 kills per 90 seconds, 12 to 14% of the time in the mine.
  The lesson kept: "tests pass" said nothing about this; `tools/bot_report.gd` and `tools/bot_trace.gd` exist
  so it is measured.
- **Sound is synthesized.** Every sound is a short recipe of noise bursts and sine sweeps rendered at startup,
  so there are no audio assets to license. Since an automated build cannot listen, tests check level,
  clipping, length and the jet loop seam instead; automated runs are muted so they never play at the user.
