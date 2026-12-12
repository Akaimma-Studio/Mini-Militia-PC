# Jetbrawl

A 2.5D jetpack arena shooter for Windows PC, built for keyboard and mouse. Side-view combat, fuel-limited
flight, small vertical arenas, weapons to fight over. Original code, art, sound and maps; built with Godot 4.

![The second hill and its keep on Burrow Hill](docs/screenshot.png)

**Status: Milestones 3 and 4 of 5 are built and waiting for a real playtest.** You play rounds against
practice bots, or host a game that other people join with a short code, on the same network or across the
internet, with nothing extra to install. Six guns, grenades, melee, pickups, headshots, sound, three maps.
Network play has been tested on one PC and over a simulated bad connection, not yet between two homes; see
[Hosting and multiplayer](#hosting-and-multiplayer), [the roadmap](#roadmap) and [docs/DESIGN.md](docs/DESIGN.md).

This is an original game in the jetpack-arena genre. It borrows rules that the genre shares (headshots, damage
that drops with range, crouching for cover, boost pickups) and does not use any other game's characters, maps,
artwork or audio.

## Setup

You need Windows and Godot 4.7 or newer (standard build, not .NET).

```powershell
winget install GodotEngine.GodotEngine
```

## Play

Double-click `play.bat`, or from this folder:

```powershell
.\play.bat
```

The game opens fullscreen on a menu: **Play against bots**, **Host a game** or **Join a game**. A round is
first to 15 kills, then a new one starts. Esc during a game opens its menu (controls, join codes, M for the
main menu, Q to quit).

![The front menu](docs/menu.png)

Any of these options after the script name skips the menu and starts a round directly:

```powershell
.\play.bat --bots=5 --skill=0.7 --kills=20
```

| Option | Meaning | Default |
| --- | --- | --- |
| `--bots=N` | Number of practice bots, 0 to 7 | the map's own suggestion (5 on Burrow Hill) |
| `--skill=X` | Bot skill from 0 (easy) to 1 (hard) | 0.45 |
| `--kills=N` | Kills to win a round; 0 plays forever | 15 |
| `--map=ID` | `burrow` (the hill fortress), `ridgeback` or `pinecrest` | burrow |
| `--name=TEXT` | Your name on the scoreboard | what you typed in the menu |
| `--host` | Host a game others can join (see below) | |
| `--join=CODE` | Join a game by code or address | |
| `--volume=X` | Master volume from 0 to 1 | 0.5 |
| `--zoom=X` | Camera zoom; smaller shows more of the map | 0.85 |
| `--seed=N` | Fixed random seed, for repeatable matches | time based |

`play.bat` finds Godot for you. winget does not create a plain `godot` command; if you want to call the engine
yourself, the executable is `Godot_v4.7.2-stable_win64.exe` under
`%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_*`, and the arguments are
`--path <this folder> -- --bots=5`.

## Controls

| Action | Input |
| --- | --- |
| Fly | Hold W or Space. A tap is a hop; holding keeps you climbing. Fuel never runs out |
| Move | A / D (or arrow keys) |
| Crouch / dive | Hold S: crouch on the ground, drop faster in the air |
| Aim | Mouse |
| Shoot | Left mouse button. Every gun keeps firing while it is held |
| Throw grenade | Right mouse button (or G) |
| Melee | Middle mouse button (or V, or E) |
| Switch weapon | Mouse wheel, or 1 / 2 / 3, or Q for the last one |
| Reload early | R. An empty magazine reloads by itself |
| Scoreboard | Hold Tab |
| Pause and control list | Esc (then Q quits) |
| Fullscreen on/off | F11 |
| Debug overlay | F3 |

Weapons, health and everything else on the map are picked up by walking over them.

**With a game controller** (any pad Windows sees; button names here are Xbox ones). Plug it in at any
time; the menus and the control list switch to it, and the mouse takes aiming back as soon as it moves.

| Action | Controller |
| --- | --- |
| Move | Left stick, or the D-pad |
| Fly | Push the left stick up, or hold A |
| Crouch / dive | Pull the left stick down, or D-pad down |
| Aim | Right stick (the aim stays where you leave it) |
| Shoot / grenade | RT / LT |
| Melee | B |
| Switch weapon | RB or Y (next), LB (previous) |
| Reload early | X |
| Scoreboard | Hold Back |
| Menu | Start; while it is open, Back goes to the main menu |
| Menus | D-pad or left stick to move, A to press, B to go back |

**On a phone** see [Android](#android).

Bindings are defined in one table, [src/input/controls.gd](src/input/controls.gd). An in-game remapping
screen is part of Milestone 5.

## Maps

![The whole of Burrow Hill](docs/map-burrow.png)

**Burrow Hill** is the main map, about five screens wide and two and a half high, on three levels.

- **West:** a fort behind a trench, a watchtower, broken stone walls and trees.
- **The main hill:** a tunnel right through its base into a bunker room, a cave room on each side, a log
  tower on the summit, and a lift that runs from the summit down through the bunker to the mine.
- **The ravine:** a deep cut between the two hills, crossed by a rope bridge whose planks can be shot out.
- **The second hill:** smaller and steeper, with its own tunnel and room and a stone keep on top.
- **East:** more ruins, a lava pit with a ferry, and the east fort.
- **The mine, underneath:** galleries under both hills, a lava river crossed by mine carts and stepping
  stones, drop shafts down from the tunnels, and a small lift in the ravine.
- **The sky, overhead:** three rock islands and two airships that drift between them. The sniper rifle is
  on the highest island; the rocket launcher is down in the mine.

A minimap in the top-left corner shows the terrain, the lava, weapons lying around, everyone's position and
the part of the map you are looking at. You respawn a safe distance from enemies but close to the fighting.
The map asks for five bots by default.

Things on the map that do something:

| Thing | What it does |
| --- | --- |
| Launch pad (glowing cyan plate) | Throws you across the map: at the hill feet, on terraces and fort roofs, and out of the ravine |
| Boost ring (gold ring in the air) | Fly through it for a burst of speed along the way you are going |
| Teleporter (framed doorway) | Steps you through to its twin: west fort to the second hill, east fort to the main hill, mine to the sky |
| Lifts, ferry, mine carts, airships | Ride them. They wait rather than crush if someone is in the way |
| Bridge plank | Holds you until someone shoots it out; it comes back after a while |
| Red barrel | Explodes when shot or blasted, and sets off the next one. The kill is yours |
| Crate | Cover until it is shot apart; it comes back after a while |
| Lava | Kills. Knock someone in within a few seconds of hitting them and the kill is yours |

**Ridgeback** (floating rocks and a tunnelled ridge) and **Pinecrest** (flat walkways) are smaller maps:
`.\play.bat --map=ridgeback`.

Slopes can be walked up to 45 degrees; anything steeper needs the jetpack. Low kerbs are stepped over, and
when flying along a cave roof you slip under small bumps instead of catching on them.

## How combat works

- **Headshots** do 50% more damage. Shooting down at someone from the air tends to land them.
- **Range matters.** Every gun does full damage out to half its range, then slides down to half damage at the
  end of it. Shotgun pellets and SMG rounds simply stop at their range.
- **Crouching** (on the ground only) takes your head out of the fight, halves blast damage, tightens your
  spread and slows you to a crawl.
- **Jetpack.** Fuel is unlimited. Speed you build in flight carries after you let go, and holding S in the
  air brings you down fast. (The fuel-tank rules still exist behind `jet_unlimited` in `data/tuning.json`.)
- **Blasts** throw people, including you. Your own explosives hurt you half as much.
- **Health** creeps back if you avoid damage for a few seconds. Fresh spawns blink and are briefly shielded.
- You spawn with a submachine gun, a pistol that never runs dry, two grenades and room for one more gun.

| Weapon | Style | Notes |
| --- | --- | --- |
| P9 Sidekick | Pistol | Unlimited spare ammo; always with you |
| Buzzer | Submachine gun | Fast and wild; best up close |
| AR-7 Rattler | Assault rifle | The all-rounder; map pickup |
| Boomstick | Shotgun, 8 pellets | Brutal inside a few steps, useless beyond; map pickup |
| Longshot | Sniper rifle | Two hits or one headshot; the view leans further with it; map pickup |
| Thumper | Rocket launcher | Splash damage and a big shove; map pickup |
| Frag | Grenade | Bounces, 1.7 second fuse |
| Rifle butt | Melee | Short reach, heavy hit, knocks back |

| Pickup | Effect |
| --- | --- |
| Weapon | Fills a free slot and is drawn at once. With full hands, your spare gun makes way for it. Refills ammo if you own it |
| Health | +50 health |
| Armor | Soaks 60% of incoming damage until 50 points are used up |
| Jet boost | 12 seconds of faster flight and running |
| Grenades | +2, up to 4 |

## Sound

Every sound is synthesized in code at startup ([src/audio/sound_bank.gd](src/audio/sound_bank.gd)); there are
no audio files. World sounds pan and fade with distance. The sounds were built and checked numerically
(level, clipping, length, seamless jet loop) but have not been listened to by a person yet, so expect to want
tweaks. Each one is a short recipe that is easy to change, and loudness per sound is a table in
[src/audio/audio_director.gd](src/audio/audio_director.gd).

## Tests

```powershell
.\test.bat
```

Runs without opening a window and exits non-zero on failure. Two parts:

- **Simulation tests** (`tests/`, 136 checks): movement, jumping, jetpack and fuel; walking up and down
  slopes, kerbs, steep faces and thin rock; caves; launch pads, rings, teleporters, hazards, barrels, crates
  and moving platforms; fire rate, magazines and
  reloads; head and body hits, range falloff, crouching; every weapon class, switching, reserve ammo;
  rockets, grenades, blast falloff and walls; melee; armor and each pickup; round end and restart; the data
  files; the synthesized sounds; a check that every drawn rock edge matches its collision; bot matches on
  every map in which nobody may end up inside the terrain; and network play: saving and restoring a match
  exactly, join codes, a server with clients over a pretend connection that delays, reorders and drops
  packets, the lobby, and meeting up by game code through a stand-in for the meeting point (the real
  service is never contacted by the tests).
- **Controller test** (`--padtest`, 20 checks): the same, with controller sticks, triggers and buttons.
- **Touch test** (`--touch --touchtest`, 18 checks, needs a window so not part of `test.bat`): the same,
  with screen touches on the phone controls.
- **Input self-test** (`--selftest`, 24 checks): feeds synthetic key, mouse-button and mouse-wheel events
  through the engine's normal input path and checks that the player really moves, crouches, flies, shoots,
  reloads, switches weapon, throws, swings and pauses.

What the tests cannot tell you is whether the game *feels* good, or how it sounds. That needs a person.

## Tuning without touching code

| File | What it controls |
| --- | --- |
| [data/tuning.json](data/tuning.json) | Movement, jetpack, health, crouch, damage rules, loadout, pickups, rounds |
| [data/weapons.json](data/weapons.json) | One entry per weapon: damage, range, fire rate, spread, magazine, blast |
| [data/maps/](data/maps) | One file per map: rock, caves, rectangles, interactive objects, scenery, spawns, pickups |

Edit, save, restart. `test.bat` checks the files for unknown keys, that every spawn and pickup stands on
solid ground, and that every rock shape can be drawn and matches its collision.

A map is made of `polys` (free-form solid rock, as lists of corner points; any edge you could walk on grows
grass), `caves` (hollows cut out of the rock), `solids` (exact rectangles: up to 44 pixels tall they are
timber walkways, taller ones are rock, and the style `"fort"` makes log walls), and lists of interactive
objects: `pads`, `rings`, `teleporters`, `hazards`, `barrels`, `crates` and `platforms`. Rock outlines are
rounded and roughened when the map loads, so you draw simple shapes and get natural ones. Heights of things
that stand on the ground are only hints: they are dropped onto the terrain. The full format is described at
the top of [src/sim/map_loader.gd](src/sim/map_loader.gd). Burrow Hill is generated by
[tools/make_burrow.py](tools/make_burrow.py), which is the easiest place to start a new map from.

## Hosting and multiplayer

Up to eight players, counting bots. One person hosts; their PC runs the match and decides everything
(movement, hits, kills). Everyone else joins it, from the same room or from another country, with one
short code and nothing else to install.

**To host:** menu, *Host a game*, *Open the lobby*. After a second or two the lobby shows a **game code**
such as `K7M-2QX` with a **Copy** button: send it to your friends. As they arrive they appear in the list,
and each presses **I am ready**. When everyone is ready, **Start game** lights up; pressing it counts down
from 5 and the round begins for everybody at once. Someone un-readying, or a newcomer walking in, stops
the countdown; the host can also cancel it. The first time you host, Windows asks whether to let the game
through the firewall: allow it, or nobody can reach you.

**To join:** menu, *Join a game*, type the code. You land in the host's lobby; press **I am ready**. If
the round has already started you go straight in instead, and when the game is full a bot steps aside
for you. Codes never contain 0, 1, I or O. A code works while the host's lobby or game is open.

**How one code reaches across networks.** Home routers refuse connections from outside unless the PC
behind them has just sent something to that same outside address. So the two games arrange to send to
each other at the same moment:

1. Each game asks a public STUN server "what address and port do I appear to come from?".
2. The host pins a note with its answer on a notice board at the meeting point; the joiner looks the note
   up with the game code and pins its own.
3. Both fire a few packets at each other at the same moment. Each router now expects the other side, and
   the real connection goes straight from PC to PC. Nothing of the game itself passes through anyone's
   server.

The order matters, and getting it wrong is what made the first real games fail. Many providers' networks
punish an uninvited packet: if the other player's packet arrives before this PC has sent anything that
way, the provider moves this PC's reply to a different public port, and the two games never meet. (On the
connection this was measured on, the port jumped from 65003 to 16618.) Each side's first packet is
uninvited at the other, so simply sending does not work, and nor did trying to send at the same instant.

So the joiner opens its own side quietly first. It sends a few packets with a small hop limit: they pass
its own routers, which note that this PC has sent to the host, and then expire on the way, so the host's
network never sees them. Then it pins its note; the host sends, its packets are now expected and get
through, and only when the joiner has actually heard the host does it answer with packets that travel the
whole way. Measured on the same connection: with that opening, the far side's packets got in three times
out of three and the port stayed put, from a hop limit of 3 upward. The right hop limit depends on where
each provider's equipment sits, so the joiner tries several (4, 3, 5, 2, 6, 8), each from a fresh port,
and after those falls back to both sides starting together. A join that cannot get through gives up
after about half a minute and says on how many tries the host was heard.

The engine cannot set a packet's hop limit, so the game asks Windows to send those few packets, through
PowerShell. If that is unavailable the quiet tries are skipped.

Two players behind the same router are simply pointed at each other's local address.

**The relay, for when a direct link will not form.** Some pairs of connections cannot be linked directly
whatever is tried. For those the game has a relay: a small program on Cloudflare's network
([relay/](relay)) that both games connect out to, which every network allows, and which passes the game's
packets between them. A host connects to it as soon as its lobby opens. A joiner makes two direct
attempts (a few seconds) and, if neither links, goes through the relay without being asked. Players who
link directly and players who come through the relay can be in the same game. The Esc screen says which
way you are connected. Through the relay everything takes a detour, about a tenth of a second there and
back as measured from one PC in Bangladesh; your own movement still responds at once, and other
players are a little further behind.

**What leaves your PC to make that work, and to whom.**

- *The meeting point* is [ntfy.sh](https://ntfy.sh), a free, open-source message service, used without an
  account. The host's note holds its public address and port and its local network addresses; a joiner's
  note holds its public address and port. Notes are scrambled with the game code and pinned to boards
  whose names are derived from the code, so the service sees only noise, plus (like any web server) the
  IP address each request came from. The host's note is kept by the service for up to 12 hours; joiners'
  notes are not kept. A six-character code is a short key: it keeps addresses away from casual readers,
  it is not strong secrecy. Give a code only to people you would let connect to your PC.
- *STUN servers* run by Google and Cloudflare are asked the "where do I appear to come from" question.
  They see your IP address and nothing about the game.
- It is somebody else's free service. If it is down or slow, the lobby says the game code is not
  available and falls back to same-network codes; to use another copy of the service, change `SERVER`
  in [src/net/ntfy_board.gd](src/net/ntfy_board.gd).
- *The relay* runs on Cloudflare, under the account of whoever deployed it; its address is in
  [data/relay.json](data/relay.json). When a game goes through it, the game's packets (positions, shots,
  names) pass through Cloudflare, encrypted on the way there and back but readable by the relay itself,
  which only forwards them and keeps nothing. It runs on Cloudflare's free plan, which allows about
  100,000 requests a day with twenty relayed packets counted as one: a few hours of relayed play. When
  the day's allowance is used up, joining through the relay fails until midnight UTC; direct links are
  not affected. To run your own, see [relay/wrangler.toml](relay/wrangler.toml), then put its address in
  `data/relay.json`. An empty address there turns the relay off.

**When it does not get through.** A minority of connections cannot be linked directly: some mobile
hotspots and some providers hand every outgoing connection a different port, and then nobody outside can
aim at you. The lobby says so when it sees that on the host's side, and only then offers two manual ways
in: **Ask my router (UPnP)**, or pasting the public address of a tunnel program (for example a
[playit.gg](https://playit.gg) UDP tunnel to `127.0.0.1` port `27815`). The longer 8 or 12 character codes
those produce are the host's address written out, and the join box also takes a plain `host:port`. With
no internet at all, the lobby shows a same-network code that works on the local network.

**Trying it on one PC:** start the game twice. Host in one window, and in the other join with the game
code (or `localhost`).

**What has been checked, and what has not.** Checked on one PC: a host and two clients over real sockets
agree on the scoreboard tick for tick; over a simulated link with 50 to 85 ms delay each way and 8% loss a
client's own position is off by less than a pixel on average, every kill arrives exactly once, and late
joining, leaving and a full game behave; the lobby, ready, start, cancel and countdown work from both
sides with the real buttons; a host and a joiner found each other by game code through the real meeting
point, including a joiner who arrived after the lobby had been open for three minutes, and with the
host's packets aimed at the address the joiner announced; a code for a game whose host has quit says the
game has ended; the address lookup works against the real STUN servers, and this PC's router keeps one
port for all destinations, which is the kind that can be reached. A full fight with eight players costs each
client about 27 KB a second.
A direct link between two homes has still not been seen to work. The first real attempts, in both
directions between two providers, found the game and then failed to link; so did a version that started
both sides together, and one that opened quietly with short-lived packets (that last one was built on a
measurement of what one of the two providers does, and works against a test server from that
connection, but did not link the two homes). That is why the relay exists. The relay has been checked
from one PC through the real Cloudflare deployment: a host with one player linked directly and another
through the relay at the same time, all three agreeing on the score, and the fallback from failed direct
attempts to the relay. What has not been done yet is two people in two homes playing through it. A phone hotspot is a poor stand-in for a second home: many of them are the kind that cannot be
reached, and a failure there says little about ordinary broadband. Also not checked: the firewall prompt,
UPnP on a real router, a real tunnel.

**How it feels with lag.** Your own movement and shots respond at once (the client plays ahead and the
server corrects it). Other players are shown where they will be if they keep doing what they were doing, so
at high ping a sudden turn shows up as a small slide. What you hit is decided on the host, as you saw it
plus that guesswork; there is no extra rewinding for high-ping players yet.

## Mac

The game runs on Macs with Apple Silicon (M1 and later) or Intel, on macOS 13 or newer for Apple Silicon
and 11 or newer for Intel. Keyboard and mouse (or trackpad) work as on Windows, and so do game
controllers. Macs play in the same games as PCs and phones.

**Installing:** download `Jetbrawl-macos.zip`, open it, and drag `Jetbrawl.app` into Applications.
The app is signed but not notarized by Apple (that needs a paid Apple developer account), so the first
time macOS refuses to open it with a message that it cannot check it. Then:

1. Open **System Settings > Privacy & Security**, scroll down to the message about Jetbrawl, and click
   **Open Anyway**. Confirm with your password. After that it opens normally.
2. Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/Jetbrawl.app`

When you host or join, macOS may ask whether Jetbrawl may find devices on your local network, and (if
the firewall is on) whether it may accept incoming connections. Allow both, or other players cannot
reach you. The quiet opening described under hosting needs Windows, so a Mac that cannot link directly
goes through the relay a little sooner. The log file is in
`~/Library/Application Support/Godot/app_userdata/Jetbrawl/logs/godot.log`.

**Building it:** `.\build_mac.bat` writes `build\Jetbrawl-macos.zip` from this Windows PC. It needs
Godot's macOS export template. The signature is ad-hoc, made by Godot itself.

Checked from Windows only: the zip holds a universal program for Apple Silicon and Intel, both signed,
marked executable, needing macOS 13 or newer on Apple Silicon. **Not** checked: running it on a Mac. Nobody
has started it on one yet, and the steps above for getting past Gatekeeper are as Apple documents them
for recent macOS, not tried on macOS 27.

## Android

The game also runs on Android phones and tablets (Android 7 and newer, 64-bit), with on-screen controls:

- **Left thumb**, anywhere on the left half: a stick appears where you touch. Sideways moves, up flies
  (a quick push hops), down crouches on the ground and dives in the air.
- **Right thumb**, anywhere on the right half: aims. Pushed past the red ring it shoots, and keeps
  shooting while held there.
- **Buttons** on the right: Nade, Hit (melee), Swap (next weapon), R (reload). **II** on the left opens
  the menu, **Tab** on the right shows the scoreboard while held. The phone's Back gesture opens the
  menu too.

A phone and a PC can play in the same game, either hosting, with the same game codes. The quiet opening
described under hosting is Windows only, so a phone that cannot link directly goes through the relay a
little sooner.

**Installing:** copy `Jetbrawl.apk` to the phone and open it. Android asks once to allow installing
apps from that source (the Files app, the browser); allow it, install, and the game appears with your
other apps. It is not on the Play Store.

**Building it:** `.\build_android.bat` writes `build\Jetbrawl.apk` (about 53 MB). It needs Java 17, the
Android SDK, and Godot's Android export template, with the Java and Android SDK paths set in Godot's
editor settings. The APK is signed with this PC's Android debug key, which is fine for installing it
yourself; a phone only updates the app in place from an APK signed by the same key, so keep building
it on the same PC (or uninstall the old one first). A Play Store release would need a proper release key.

Checked on the Android emulator (Android 15, using this PC's graphics card): the menu, a round with both
thumbs, and joining a PC host's lobby by game code and playing. That test found a real bug, now fixed:
weapon names were numbered differently on a phone than on a PC. **Not** checked: a real phone. How fast
it runs and how the controls feel under real thumbs need one. The emulator's software graphics mode
draws nothing at all (its graphics driver refuses Godot's shaders); real phones use their own GPU.

## Building a standalone .exe

```powershell
.\build.bat
```

This writes `build\Jetbrawl\Jetbrawl.exe` (one file, about 110 MB, the engine and the game together) and
`build\Jetbrawl-win64.zip` (about 38 MB: the exe and a short `README.txt` for players). Send someone the zip;
they unzip it and double-click the exe. They do not need Godot.

- It needs Godot's export templates for the installed version, once: in the Godot editor, *Editor > Manage
  Export Templates*, or unpack the official `.tpz` (1.3 GB) into
  `%APPDATA%\Godot\export_templates\4.7.2.stable`. Only the two `windows_*_x86_64.exe` files and
  `version.txt` are used.
- The exe is not signed, so Windows shows "Windows protected your PC" the first time: *More info*, then
  *Run anyway*.
- Everyone in a network game needs the same build; a host turns away a copy with different rules.
- The exe takes the same options as `play.bat`, after a bare `--`:  `Jetbrawl.exe -- --bots=7`.
- `build\` is not committed (the exe is over GitHub's file size limit); a build belongs in a release.

Checked: the built exe, unzipped into an empty folder, passes the 24 input checks, hosts and joins over
loopback, and draws the menu and a round the same as the editor run.

## Project layout

```
data/        tuning, weapons and maps (JSON)
src/sim/     the game rules: movement, weapons, projectiles, damage, pickups, rounds, bots. No rendering, no input.
src/input/   key and controller bindings, the keyboard/mouse/controller adapter, and the phone's touch controls
src/view/    everything drawn in the world: characters, map, backdrop, pickups, camera, particles
src/ui/      the HUD and the front menu
src/net/     network play: protocol, server, predicting client, the ENet wire, game codes and the meeting point,
             address lookup (STUN), the relay connection, address codes, router port opening
relay/       the relay itself, a Cloudflare Worker (deploy with wrangler)
src/audio/   synthesized sounds and the event-to-sound mapping
src/game/    one running session: steps the simulation and connects it to input, view, HUD and audio
src/dev/     the input self-test
tests/       headless simulation tests
tools/       godot.sh, a wrapper for running Godot from Git Bash
```

The rule that holds this together: `src/sim` never reads the keyboard or touches a node. It is advanced with
one `InputFrame` per player per tick and reports what happened as a list of events. That is what makes it
testable headless today and runnable on a server later.

## Options for automated runs

Used by the tests and for taking screenshots. They never grab the mouse and are silent unless told otherwise.

| Option | Meaning |
| --- | --- |
| `--autopilot` | A bot plays for you |
| `--selftest` | Run the input self-test and exit |
| `--no-grab` | Leave the mouse cursor free |
| `--spawn=N` | Start at spawn point N instead of the usual choice |
| `--tour` | Visit every kind of interactive object in turn, report what happened, and exit |
| `--sound` | Keep sound on during an automated run |
| `--shots=DIR --shot-every=N` | Save a PNG every N ticks into DIR |
| `--quit-after=N` | Exit after N ticks (60 per second) |
| `--perf` | Print frame-time numbers on exit (use with `--quit-after`) |
| `--bind=127.0.0.1` | With `--host`: accept connections from this PC only (no firewall prompt) |
| `--lobby` | With `--host`: open a lobby first instead of starting the round at once |
| `--meet`, `--room=CODE` | With `--lobby --bind=127.0.0.1`: put the game on the meeting point anyway, under a given game code |
| `--no-meet` | With `--lobby`: no game code, no outside services |
| `--relay=ADDRESS`, `--no-relay` | Use another relay than the one in `data/relay.json`, or none |
| `--relay-only` | With `--join`: skip the direct attempts and go straight through the relay |
| `--start-when=N` | With `--lobby`: press Start as soon as N people have joined and are ready |
| `--ready` or `--ready=N` | With `--join`: say ready at once, or at tick N |
| `--netlog` | Print the scoreboard every ten seconds, to compare a host with its clients |
| `--pause-at=N` | Open the in-game menu at tick N, to capture it |
| `--menu=host`, `--menu-shot=FILE`, `--menu-auto=STEP` | Open the front menu on a panel, save a picture of it, or work it unattended |

`tools/local_relay.gd` is a stand-in for the relay that runs on this PC and speaks the same frames, for
testing the game's side without any outside service:
`tools/godot.sh --headless -s res://tools/local_relay.gd -- --port=27930`, then `--relay=ws://127.0.0.1:27930`.

Two more tools for anyone changing a map or the bots, run from Git Bash:
`tools/godot.sh --headless -s res://tools/bot_report.gd -- --map=burrow` plays bot-only matches and reports
kills, weapons used and time spent on each level; `tools/bot_trace.gd` prints what each bot is doing.

Example, from Git Bash: `tools/godot.sh -w --resolution 1280x720 -- --autopilot --bots=7 --perf --quit-after=600`

## Roadmap

| Milestone | Scope | State |
| --- | --- | --- |
| 1. Playable prototype | Movement, jump, jetpack, mouse aim, one weapon, one map, health and death | Done |
| 2. Complete combat | Weapons, switching, ammo, grenades, explosions, melee, pickups, armor, rounds; sound brought forward | Done, awaiting a playtest |
| 3. Multiplayer | Hosting, a lobby with ready and countdown, joining mid-match, prediction and reconciliation, server-authoritative combat | Built; tested on one PC and over a simulated bad link. Needs a match between two PCs |
| 4. Internet play | One game code that works across networks: meeting point, STUN, hole punching, and a relay for when no direct link forms; UPnP and tunnel addresses as manual fallbacks | Built. Direct links between two homes have not worked in real tries; the relay works from one PC through the real deployment and awaits a try between two homes |
| 5. Polish | Team mode, menus, key remapping, settings, .exe build | Planned |
