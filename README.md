# Jetbrawl

A 2.5D jetpack arena shooter for Windows PC, built for keyboard and mouse. Side-view combat, fuel-limited
flight, small vertical arenas, weapons to fight over. Original code, art, sound and maps; built with Godot 4.

![The second hill and its keep on Burrow Hill](docs/screenshot.png)

**Status: Milestone 2 of 5.** You play rounds against practice bots on three maps with six guns, grenades, melee,
pickups, headshots and sound. Online multiplayer, menus and more maps are not built yet; see
[the roadmap](#roadmap) and [docs/DESIGN.md](docs/DESIGN.md).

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

The game opens fullscreen on the Burrow Hill map in a round against five bots; first to 15 kills wins, then a
new round starts.
Options go after the script name:

```powershell
.\play.bat --bots=5 --skill=0.7 --kills=20
```

| Option | Meaning | Default |
| --- | --- | --- |
| `--bots=N` | Number of practice bots, 0 to 7 | the map's own suggestion (5 on Burrow Hill) |
| `--skill=X` | Bot skill from 0 (easy) to 1 (hard) | 0.45 |
| `--kills=N` | Kills to win a round; 0 plays forever | 15 |
| `--map=ID` | `burrow` (the hill fortress), `ridgeback` or `pinecrest` | burrow |
| `--name=TEXT` | Your name on the scoreboard | You |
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

- **Simulation tests** (`tests/`, 112 checks): movement, jumping, jetpack and fuel; walking up and down
  slopes, kerbs, steep faces and thin rock; caves; launch pads, rings, teleporters, hazards, barrels, crates
  and moving platforms; fire rate, magazines and
  reloads; head and body hits, range falloff, crouching; every weapon class, switching, reserve ammo;
  rockets, grenades, blast falloff and walls; melee; armor and each pickup; round end and restart; the data
  files; the synthesized sounds; a check that every drawn rock edge matches its collision; and bot matches on
  every map in which nobody may end up inside the terrain.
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

Not available yet. Networking arrives in Milestone 3 (LAN, server-authoritative) and Milestone 4 (internet
play through a UDP tunnel such as playit.gg, join codes, connection diagnostics). This section will hold the
hosting and joining steps when they exist. The intended design is in [docs/DESIGN.md](docs/DESIGN.md).

## Building a standalone .exe

Not set up yet. It needs Godot's export templates (a separate download of roughly 1 GB) and an export preset;
planned for Milestone 5. Until then the game runs through Godot as shown above.

## Project layout

```
data/        tuning, weapons and maps (JSON)
src/sim/     the game rules: movement, weapons, projectiles, damage, pickups, rounds, bots. No rendering, no input.
src/input/   key bindings and the keyboard/mouse adapter
src/view/    everything drawn in the world: characters, map, backdrop, pickups, camera, particles
src/ui/      the HUD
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

Two more tools for anyone changing a map or the bots, run from Git Bash:
`tools/godot.sh --headless -s res://tools/bot_report.gd -- --map=burrow` plays bot-only matches and reports
kills, weapons used and time spent on each level; `tools/bot_trace.gd` prints what each bot is doing.
| `--sound` | Keep sound on during an automated run |
| `--shots=DIR --shot-every=N` | Save a PNG every N ticks into DIR |
| `--quit-after=N` | Exit after N ticks (60 per second) |
| `--perf` | Print frame-time numbers on exit (use with `--quit-after`) |

Example, from Git Bash: `tools/godot.sh -w --resolution 1280x720 -- --autopilot --bots=7 --perf --quit-after=600`

## Roadmap

| Milestone | Scope | State |
| --- | --- | --- |
| 1. Playable prototype | Movement, jump, jetpack, mouse aim, one weapon, one map, health and death | Done |
| 2. Complete combat | Weapons, switching, ammo, grenades, explosions, melee, pickups, armor, rounds; sound brought forward | Done, awaiting a playtest |
| 3. Multiplayer | Hosting, lobby, joining, prediction and reconciliation, server-authoritative combat | Next |
| 4. Internet play | UDP tunnel support, join codes, diagnostics, latency handling | Planned |
| 5. Polish | Team mode, menus, key remapping, settings, .exe build | Planned |
