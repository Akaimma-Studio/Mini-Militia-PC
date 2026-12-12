class_name Game
extends Node
## One running session: owns the simulation, steps it at a fixed rate and
## wires it to input, the world view, the HUD and sound.
##
## Three ways to run:
##  - SOLO: everything in this process, against practice bots.
##  - HOST: the same, plus a NetServer that lets other people in. The host
##    plays directly on the true simulation.
##  - CLIENT: joined to somebody else's game. A NetClient owns the simulation
##    here; it predicts ahead of the server and corrects itself from snapshots.
## In all three the step has the same shape: collect one InputFrame per
## player, advance, hand the resulting events to presentation.

## The session is over and the player should be shown the menu again.
## `message` says why if it was not their choice ("" otherwise).
signal ended(message: String)

enum Mode { SOLO, HOST, CLIENT }

const BOT_NAMES: Array[String] = ["Rivet", "Gasket", "Sprocket", "Dynamo", "Piston", "Ratchet", "Flange"]
## Ticks to wait for a host to answer before giving up.
const CONNECT_TICKS := 8 * 60
## The same when joining by game code: the two routers may need a few tries.
const CODE_CONNECT_TICKS := 14 * 60
## Joining by game code makes several attempts, each from a fresh port.
## [milliseconds the host holds back, milliseconds the joiner holds back]:
## first both at once, then with small shifts either way (the starting gun
## does not reach both at exactly the same moment), then plainly one side
## first for the routers where that works.
## The third number, when not zero, makes it a quiet attempt instead: the
## joiner first opens its own routers with packets that expire after that
## many hops, and the host sends first. Measured on a real provider network,
## that is what gets through where timing alone did not: the provider's own
## address translation sat three hops out, and anything from 3 up worked.
## Several hop counts are tried because the packet has to pass our provider's
## equipment and still expire before the host's.
const ATTEMPTS: Array = [
	[0, 0, 4], [0, 0, 3], [0, 0, 5], [0, 0, 2], [0, 0, 6], [0, 0, 8],
	[0, 0, 0], [0, 20, 0], [20, 0, 0], [0, 900, 0], [900, 0, 0],
]
## Index of the first attempt that does not use short-lived packets.
const FIRST_PLAIN_ATTEMPT := 6
## When the host can also be reached through a relay, how many direct
## attempts are made before using it. A direct link is quicker to play on,
## but not worth half a minute of waiting when a sure way is at hand.
const DIRECT_TRIES_BEFORE_RELAY := 2
## How long to wait for the relay to connect us, in milliseconds.
const RELAY_WAIT_MSEC := 12000
## How long one attempt is given.
const ATTEMPT_MSEC := 2500
## At the start of each attempt, how long the joiner listens on its port for the host's packets.
const LISTEN_MSEC := 500
## In a quiet attempt, how long the joiner stays silent after its note has
## reached the host, so that the host's first packet is on its way before ours.
const QUIET_WAIT_MSEC := 400
## Ticks of silence from the host before the connection counts as lost.
const SILENCE_TICKS := 6 * 60

## Command-line options (see README): bots, skill, map, kills, seed, name, volume, zoom, spawn,
## host, lobby, port, bind, upnp, tunnel, join, meet (use the meeting point even when bound to
## this PC only), room (a fixed game code), announce (joining while bound to this PC only: a
## stand-in public address to announce, so the note really travels), fail-tries (joining by
## code: make this many attempts fail first), relay (address of a relay to use instead of the
## one in data/relay.json), no-relay, relay-only (joining: skip the direct attempts), public-only (joining by code: ignore the host's
## local addresses), try-from and tries (joining by code: which attempts to make),
## and for automated runs: autopilot, selftest, tour, no-grab, sound, shots, shot-every,
## quit-after, perf, netlog, pause-at, leave-at, start-when (host: press Start once this many
## people are in and ready), cancel-once (host: press Cancel partway through the first countdown),
## ready (client: press the ready button at once, or at the tick given).
var options: Dictionary = {}

var mode: Mode = Mode.SOLO
var sim: GameSim
var view: GameView
var hud: Hud
var audio: AudioDirector
var local_id: int = 1
var paused: bool = false
## Codes other people can join this game with, best first: [label, code].
var join_codes: Array = []

var _tuning: Tuning
var _weapons: WeaponDB
var _local_input := LocalInput.new()
## On-screen controls, on phones and tablets (or with --touch).
var _touch: TouchControls
var _bots: Dictionary = {}  # id -> BotBrain
var _autopilot: BotBrain = null
var _autopilot_skill: float = 0.9
var _inputs: Dictionary = {}
var _idle := InputFrame.new()
var _link: EnetLink
var _server: NetServer
var _client: NetClient
var _upnp: UpnpPort
var _board: NtfyBoard
## The connection through the relay, for players who cannot be linked directly.
## A host keeps one open beside its own port; a joiner opens one as a fallback.
var _relay: RelayLink
var _relay_url: String = ""
## Joining: true once the relay is the way in.
var _via_relay: bool = false
var _relay_skip: bool = false
var _last_board: NtfyBoard
var _host_meet: HostMeet
var _join_meet: JoinMeet
var _stun: StunProbe
## Hosting: the game port is opened once its public address has been looked up.
var _waiting_for_stun: bool = false
var _keepalive_left: float = 0.0
## Joining by game code: 0 not in use, 1 finding our own address, 2 asking the
## meeting point, 3 opening our router toward the host, 4 connecting.
var _join_stage: int = 0
var _room: String = ""
var _join_port: int = 0
var _punch_ticks: int = 0
var _join_public: Dictionary = {}
var _attempt: int = 0
var _attempt_phase: int = 0
var _announced_at: int = 0
var _fire_at: int = 0
var _punch_until: int = 0
var _attempt_deadline: int = 0
var _first_attempt: int = 0
var _last_attempt: int = 0
var _ear: PacketPeerUDP
var _opener: TtlPunch
var _opener_failures: int = 0
## What happened in the attempt under way, for the log: "ok", "failed" or "not used".
var _try_helper: String = "not used"
var _try_heard: String = "not checked"
## False until the port whose address was looked up at the start has been used for an attempt.
var _port_used: bool = false
var _attempt_logged: int = -1
var _listen_until: int = 0
var _heard_port: int = 0
## Over all attempts: how often the host's packets reached this PC from the
## port it announced, from some other port, or not at all.
var _heard_same: int = 0
var _heard_moved: int = 0
var _heard_none: int = 0
var _punches_aimed: int = 0
var _notes_counted: int = 0
var _notes_logged: int = 0
var _players_at_note: int = 0
var _arrival_wait: float = 0.0
var _blocked_note: String = ""
var _host_nat_seen: String = "unknown"
var _same_address_seen: bool = false
var _port: int = NetProto.DEFAULT_PORT
var _tunnel_code: String = ""
var _server_peer: int = 0
var _wait_ticks: int = 0
var _status: Label
var _lobby: Lobby
var _was_in_lobby: bool = false
var _said_ready: bool = false
var _cancelled_once: bool = false
var _lobby_note: String = ""
var _target_text: String = ""
var _over: bool = false
var _netlog: bool = false
var _shots_dir: String = ""
var _shot_every: int = 90
var _quit_after: int = 0
var _ticks_run: int = 0
var _grab_mouse: bool = true
var _auto_pause: bool = true
var _perf: bool = false
var _frames: int = 0
var _frame_usec_total: int = 0
var _frame_usec_worst: int = 0
var _last_frame_usec: int = 0
var _render_cpu_total: float = 0.0
var _render_gpu_total: float = 0.0
var _tick_usec_total: int = 0
var _tick_count: int = 0


func _ready() -> void:
	Controls.register_defaults()
	_tuning = Tuning.load_file("res://data/tuning.json")
	_weapons = WeaponDB.load_file("res://data/weapons.json")
	Engine.physics_ticks_per_second = _tuning.tick_rate

	# Automated runs must never take the mouse away from whoever is at the PC,
	# and must not play sound at them either (pass --sound to hear one anyway).
	var automated := options.has("autopilot") or options.has("selftest") or options.has("touchtest") or options.has("padtest") or options.has("tour") \
			or options.has("no-grab") or options.has("shots")
	_grab_mouse = not automated
	_auto_pause = not automated
	AudioServer.set_bus_mute(0, automated and not options.has("sound"))
	AudioServer.set_bus_volume_db(0, linear_to_db(clampf(float(options.get("volume", 0.5)), 0.0, 1.0)))
	_perf = options.has("perf")
	_netlog = options.has("netlog")
	_shots_dir = str(options.get("shots", ""))
	_shot_every = int(options.get("shot-every", 90))
	_quit_after = int(options.get("quit-after", 0))
	if _shots_dir != "":
		DirAccess.make_dir_recursive_absolute(_shots_dir)
	if options.has("autopilot"):
		_autopilot_skill = 0.9 if str(options["autopilot"]) == "true" else clampf(float(options["autopilot"]), 0.0, 1.0)

	if options.has("join"):
		mode = Mode.CLIENT
		_start_client()
		return

	var map_id := str(options.get("map", "burrow"))
	var world := MapLoader.load_map(map_id)
	if world == null:
		_end("The map '%s' could not be loaded." % map_id)
		return
	var match_seed := int(options.get("seed", Time.get_ticks_usec()))
	sim = GameSim.new(_tuning, _weapons, world, match_seed)
	if options.has("kills"):
		sim.kill_limit = maxi(0, int(options["kills"]))
	var me := sim.add_player(local_id, _player_name())
	if options.has("spawn"):
		# A fixed starting point, for automated runs that need a known place.
		var index := clampi(int(options["spawn"]), 0, world.spawns.size() - 1)
		me.pos = world.spawns[index] - Vector2(0.0, _tuning.body_half_h)
	var bot_count := clampi(int(options.get("bots", world.suggested_bots)), 0, BOT_NAMES.size())
	for i in bot_count:
		var id := local_id + 1 + i
		sim.add_player(id, BOT_NAMES[i], true)
		_bots[id] = BotBrain.new(id, float(options.get("skill", 0.45)))

	if options.has("host"):
		mode = Mode.HOST
		if not _start_host(map_id):
			return
		if options.has("lobby"):
			# People gather first; the round starts when the host says so.
			_server.host_id = local_id
			_server.open_lobby()
			_open_lobby()
			return
	_start_presentation()


func _player_name() -> String:
	var n := str(options.get("name", "")).strip_edges().substr(0, 16)
	if n != "":
		return n
	return "Host" if options.has("host") else "You"


# --- Hosting and joining ---------------------------------------------------------

func _start_host(map_id: String) -> bool:
	_port = clampi(int(options.get("port", NetProto.DEFAULT_PORT)), 1024, 65535)
	_server = NetServer.new()
	_server.sim = sim
	_server.map_id = map_id
	_server.bots = _bots
	_server.send = func(peer: int, bytes: PackedByteArray, reliable: bool) -> void:
		if peer >= RelayLink.PEER_BASE:
			if _relay != null:
				_relay.send(peer, bytes, reliable)
		elif _link != null:
			_link.send(peer, bytes, reliable)
	_server.drop = func(peer: int) -> void:
		if peer >= RelayLink.PEER_BASE:
			if _relay != null:
				_relay.drop(peer)
		elif _link != null:
			_link.drop(peer)
	if _uses_meeting_point() and not _loopback_only():
		# The public address of the game port has to be looked up before the game
		# itself opens that port. It takes a second or two; the lobby does not wait.
		_stun = StunProbe.new()
		_stun.start(_port)
		_waiting_for_stun = true
		return true
	if not _open_host_link():
		return false
	if _uses_meeting_point():
		_start_host_meet({})
	return true


## A game code is offered for lobbies opened from the menu. Runs bound to this
## PC alone (automated ones) only use the meeting point when told to.
func _uses_meeting_point() -> bool:
	return options.has("lobby") and not options.has("no-meet") and (not _loopback_only() or options.has("meet"))


func _loopback_only() -> bool:
	return str(options.get("bind", "*")).begins_with("127.")


func _open_host_link() -> bool:
	_link = EnetLink.new()
	var err := _link.host(_port, str(options.get("bind", "*")))
	if err != OK:
		_link = null
		_end("Could not open port %d for hosting (is another game already hosting on this PC?)." % _port)
		return false
	if options.has("upnp"):
		_upnp = UpnpPort.new()
		_upnp.open(_port)
	elif options.has("upnp-refused"):
		# For checking the lobby's wording without touching a router: behave as
		# if the router had been asked and had said no.
		_upnp = UpnpPort.new()
		_upnp.state = UpnpPort.State.FAILED
		_upnp.problem = "The router answered but does not offer port opening."
	_refresh_codes()
	return true


## Puts this game on the meeting point under a fresh game code.
func _start_host_meet(public: Dictionary) -> void:
	_board = NtfyBoard.new()
	add_child(_board)
	var local: Array = []
	if _loopback_only():
		local.append(["127.0.0.1", _port])
	else:
		for a in JoinCode.local_addresses().slice(0, 3):
			local.append([a, _port])
	var nat := "unknown"
	if _stun != null and _stun.ok:
		nat = "changes" if _stun.changes_port else "ok"
	var code := RoomCode.clean(str(options.get("room", "")))
	if code == "":
		code = RoomCode.make()
	# Also sit on the relay, so anyone whose connection cannot be linked
	# directly to ours can still get in.
	_relay_url = _configured_relay()
	if _relay_url != "":
		_relay = RelayLink.new()
		_relay.host(_relay_url, RoomCode.topic(code, "relay"))
	_host_meet = HostMeet.new()
	_host_meet.start(_board, public, local, code, nat, _relay_url)
	# Closing the window should still say goodbye first (see _quit).
	get_tree().auto_accept_quit = false


## The relay to use: --relay=URL, else the one named in data/relay.json, else none.
func _configured_relay() -> String:
	if options.has("no-relay"):
		return ""
	if options.has("relay"):
		return str(options["relay"]).strip_edges()
	var data: Variant = JsonUtil.read("res://data/relay.json")
	if data is Dictionary:
		return str(data.get("url", "")).strip_edges()
	return ""


## The host's share of meeting up: aim packets at joiners who have announced
## themselves, and remind the router now and then that the game port is in use.
func _host_meet_tick() -> void:
	if _waiting_for_stun:
		if not _stun.done:
			return
		_stun.finish()
		_waiting_for_stun = false
		if not _open_host_link():
			return
		_start_host_meet({"ip": _stun.public_ip, "port": _stun.public_port} if _stun.ok else {})
	if _host_meet == null or _link == null:
		return
	var dt := 1.0 / _tuning.tick_rate
	var aimed: Array = _host_meet.tick(dt)
	if not aimed.is_empty() and _host_meet.notes_seen > _notes_logged:
		_notes_logged = _host_meet.notes_seen
		print("host: note %d from a player who wants to join; sending toward them (at %d ms, %d joined so far)" % [
			_notes_logged, Time.get_unix_time_from_system() * 1000.0 as int % 100000, _server.player_count()])
	for target: Array in aimed:
		_punches_aimed += 1
		if not _loopback_only():
			_link.punch(target[0], target[1])
	# Somebody announced themselves: if nobody new is in a quarter of a minute
	# later, they did not get through, and the host should hear about it.
	if _host_meet.notes_seen > _notes_counted:
		_notes_counted = _host_meet.notes_seen
		_players_at_note = _server.player_count()
		_arrival_wait = 34.0
	elif _arrival_wait > 0.0:
		_arrival_wait -= dt
		if _server.player_count() > _players_at_note:
			_arrival_wait = 0.0
			_blocked_note = ""
		elif _arrival_wait <= 0.0:
			_blocked_note = "Someone tried to join with your code and could not get through. If it keeps happening, the networks between you are not allowing a direct link. It is also worth checking that Windows Firewall and any antivirus allow Jetbrawl on this PC."
	_keepalive_left -= dt
	if _keepalive_left <= 0.0 and _stun != null and _stun.ok and not _stun.keepalive_to.is_empty():
		_keepalive_left = 15.0
		_link.send_raw(_stun.keepalive_to[0], _stun.keepalive_to[1], StunProbe.request()[0])


## Works out the codes to show: one per way in that we know about.
func _refresh_codes() -> void:
	join_codes.clear()
	var game_code := _host_meet != null and _host_meet.state == HostMeet.State.OPEN
	if game_code:
		join_codes.append(["Game", RoomCode.pretty(_host_meet.code)])
	if _upnp != null and _upnp.state == UpnpPort.State.OPEN:
		join_codes.append(["Internet", JoinCode.encode(_upnp.public_ip, _port)])
	if _tunnel_code == "":
		# Looked up once: a tunnel's public name turned into a code people can type.
		var tunnel := str(options.get("tunnel", "")).strip_edges()
		var t := JoinCode.parse_target(tunnel) if tunnel != "" else {"ok": false}
		_tunnel_code = "-"
		if t["ok"] and t.has("host"):
			var ip: String = t["host"]
			if not ip.is_valid_ip_address():
				ip = IP.resolve_hostname(ip, IP.TYPE_IPV4)
			var code := JoinCode.encode(ip, t["port"]) if ip != "" else ""
			_tunnel_code = code if code != "" else tunnel
	if _tunnel_code != "-":
		join_codes.append(["Tunnel", _tunnel_code])
	if not game_code:
		# Until the game code is live (or with no internet at all) these still work
		# on the local network. Usually one; a PC with a second adapter gets two.
		for a in JoinCode.local_addresses().slice(0, 2):
			join_codes.append(["Same network", JoinCode.encode(a, _port)])
	if hud != null:
		hud.net_lines = _net_lines()


func _net_lines() -> Array[String]:
	var lines: Array[String] = []
	if mode == Mode.HOST:
		for row: Array in join_codes:
			lines.append("%s code   %s" % [row[0], row[1]])
		if _upnp != null:
			match _upnp.state:
				UpnpPort.State.WORKING:
					lines.append("Asking the router to open port %d..." % _port)
				UpnpPort.State.FAILED:
					lines.append(_upnp.problem)
		lines.append("%d joined      C  copy the first code" % _server.player_count())
	elif mode == Mode.CLIENT and _link != null:
		lines.append("Joined %s      ping %d ms" % [_target_text, int(_link.ping_ms(_server_peer))])
		if _netlog:
			lines.append("connected to " + _link.peer_address(_server_peer))
	elif mode == Mode.CLIENT and _via_relay:
		lines.append("Joined %s      through the relay, about %d ms round trip" % [_target_text, int(_client.echo_ms)])
	return lines


func _start_client() -> void:
	_target_text = str(options["join"]).strip_edges()
	var target := JoinCode.parse_target(_target_text)
	if not target["ok"]:
		_end(target["error"])
		return
	_client = NetClient.new(_tuning, _weapons)
	_client.player_name = _player_name() if options.has("name") else "Player"
	_client.send = func(bytes: PackedByteArray, reliable: bool) -> void:
		if _via_relay:
			# Through the relay every packet is counted against a daily allowance,
			# so inputs go every other tick; each already carries the last eight.
			if not reliable:
				_relay_skip = not _relay_skip
				if _relay_skip:
					return
			if _relay != null:
				_relay.send(_server_peer, bytes, reliable)
		elif _link != null:
			_link.send(_server_peer, bytes, reliable)
	var layer := CanvasLayer.new()
	add_child(layer)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 34)
	_status.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	layer.add_child(_status)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if target.has("room"):
		# A game code: look the game up at the meeting point first.
		_room = target["room"]
		_target_text = RoomCode.pretty(_room)
		_status.text = "Looking for game %s ..." % _target_text
		_board = NtfyBoard.new()
		add_child(_board)
		if _loopback_only():
			var stand_in := {}
			var given := JoinCode.parse_target(str(options.get("announce", "")))
			if given["ok"] and given.has("host"):
				stand_in = {"ip": given["host"], "port": given["port"]}
			_join_public = stand_in
			_join_meet = JoinMeet.new()
			_join_meet.start(_board, _room, stand_in)
			_join_stage = 2
		else:
			_join_port = 30000 + randi() % 20000
			_stun = StunProbe.new()
			_stun.start(_join_port)
			_join_stage = 1
		return

	_status.text = "Joining %s ..." % _target_text
	_link = EnetLink.new()
	var err := _link.join(target["host"], target["port"])
	if err != OK:
		_link = null
		_end("Could not find '%s'." % target["host"] if err == ERR_CANT_RESOLVE else "Could not start a connection.")


## Joining by game code, up to the point where a connection attempt is under way.
func _join_tick() -> void:
	match _join_stage:
		1:
			if not _stun.done:
				return
			_stun.finish()
			_join_public = {"ip": _stun.public_ip, "port": _stun.public_port} if _stun.ok else {}
			_join_meet = JoinMeet.new()
			_join_meet.start(_board, _room, _join_public)
			_join_stage = 2
		2:
			_join_meet.tick()
			if _join_meet.state == JoinMeet.State.FAILED:
				_end(_join_meet.problem)
			elif _join_meet.state == JoinMeet.State.FOUND:
				# try-from and tries narrow the attempts down, for experiments.
				# Two players behind one router reach each other on the local network;
				# the quiet attempts, which wait to hear the host from outside, are no use there.
				# The quiet tries need Windows (see TtlPunch); elsewhere start with the plain ones.
				var start_at := FIRST_PLAIN_ATTEMPT if (_join_meet.same_address or _join_meet.host_public.is_empty() \
						or _loopback_only() or not TtlPunch.available()) else 0
				_first_attempt = clampi(int(options.get("try-from", start_at)), 0, ATTEMPTS.size() - 1)
				_last_attempt = mini(ATTEMPTS.size() - 1, _first_attempt + maxi(1, int(options.get("tries", ATTEMPTS.size()))) - 1)
				_attempt = _first_attempt
				_attempt_phase = 0
				_join_stage = 3
				# Nothing to try directly (or told not to): straight to the relay.
				if _join_meet.relay_url != "" and (options.has("relay-only") or _join_meet.candidates.is_empty()):
					_start_relay_join()
		3:
			_attempt_tick()


## One attempt at linking up, from a port of its own. The first reuses the
## port whose public address was looked up at the start; later ones look up
## a fresh one, because whatever went wrong on the way is tied to the port.
##
## There are two kinds of attempt (see ATTEMPTS). The quiet kind opens our
## own routers with short-lived packets that never reach the host, then
## asks the host to send first and waits to hear it before sending anything
## that travels the whole way. The simultaneous kind has both sides start
## together on the note's signal.
func _attempt_tick() -> void:
	var now := Time.get_ticks_msec()
	_join_meet.tick()
	if _join_meet.state == JoinMeet.State.FAILED:
		_end(_join_meet.problem)  # the meeting point refused a note
		return
	var far: Array = _join_meet.host_public
	var hops: int = ATTEMPTS[_attempt][2]
	var quiet := hops > 0 and not _loopback_only() and not far.is_empty()
	match _attempt_phase:
		0:
			_status.text = "Found game %s. Connecting ... (try %d of %d)" % [_target_text, _attempt - _first_attempt + 1, _last_attempt - _first_attempt + 1]
			if _loopback_only() or not _port_used:
				_port_used = true
				_attempt_phase = 2
			else:
				_join_port = 30000 + randi() % 20000
				_stun = StunProbe.new()
				_stun.start(_join_port)
				_attempt_phase = 1
		1:
			if not _stun.done:
				return
			_stun.finish()
			_join_public = {"ip": _stun.public_ip, "port": _stun.public_port} if _stun.ok else {}
			_attempt_phase = 2
		2:
			if _link != null:
				_link.close()
				_link = null
			_ear = null
			_heard_port = 0
			if quiet and not _join_public.is_empty():
				_opener = TtlPunch.new()
				_opener.start(_join_port, far[0], far[1], hops)
				_attempt_phase = 6
				return
			# For the first half second the port is held by a plain socket that can
			# hear as well as send, which the game's own connection cannot: whether
			# the host's packets reach us, and from which port, is what tells a
			# blocked PC from a blocked network when an attempt fails.
			_open_ear()
			_join_meet.announce(_join_public, _attempt, ATTEMPTS[_attempt][0])
			_announced_at = now
			_attempt_phase = 3
		3:
			# Our own note coming back is the starting gun (the host sees it at
			# about the same moment). Do not wait for it for ever.
			if _join_meet.echoed or _join_public.is_empty() or now - _announced_at > 1500:
				_fire_at = now + int(ATTEMPTS[_attempt][1])
				_attempt_phase = 4
				_attempt_tick()  # no hold-back means this very tick
		4:
			if now < _fire_at:
				return
			if _netlog:
				print("netlog try %d fires at %d ms (own note seen back: %s)" % [_attempt - _first_attempt + 1, Time.get_unix_time_from_system() * 1000.0 as int % 100000, _join_meet.echoed])
			_listen_until = now + (LISTEN_MSEC if _ear != null else 0)
			_attempt_phase = 5
			_attempt_tick()
		5:
			if _ear != null:
				_ear.put_packet(EnetLink.PUNCH)
				_listen()
				if now < _listen_until:
					return
				_count_heard()
			_attempt_connect(now)
		6:
			# Waiting for the short-lived packets to have gone out.
			if not _opener.done:
				return
			_opener.finish()
			_try_helper = "ok" if _opener.ok else "failed"
			if not _opener.ok:
				# This PC would not send them. Once can be bad luck with the port;
				# twice running means PowerShell is missing or blocked, and the
				# quiet tries are dropped for the rest of this join.
				_opener_failures += 1
				if _opener_failures >= 2:
					while _attempt < _last_attempt and ATTEMPTS[_attempt + 1][2] > 0:
						_attempt += 1
				if not _next_attempt():
					_end(_no_answer())
				return
			_opener_failures = 0
			# Our routers now expect the host. Say so, and keep quiet until the host
			# has had time to send: nothing of ours may reach its network first.
			_open_ear()
			_join_meet.announce(_join_public, _attempt, 0)
			_announced_at = now
			_fire_at = 0
			_attempt_phase = 7
		7:
			# The host fires within a tick of reading the note, and our own note
			# coming back tells us when that is. A little after it, answer from the
			# game's own socket whether or not the host was heard here: this PC's
			# firewall may hide the host's packets from the listening socket, but
			# it lets answers to the game's own connection through.
			_listen()
			if _fire_at == 0 and (_join_meet.echoed or now - _announced_at > 1500):
				_fire_at = now + QUIET_WAIT_MSEC
			elif _fire_at != 0 and now >= _fire_at:
				_count_heard()
				_attempt_connect(now)


func _open_ear() -> void:
	_ear = null
	var far: Array = _join_meet.host_public
	if _loopback_only() or far.is_empty() or _join_public.is_empty():
		return
	_ear = PacketPeerUDP.new()
	if _ear.bind(_join_port) != OK:
		_ear = null
	else:
		_ear.set_dest_address(far[0], far[1])


## Notes whether any of the host's packets have arrived on our port.
func _listen() -> void:
	if _ear == null:
		return
	var far: Array = _join_meet.host_public
	while _ear.get_available_packet_count() > 0:
		var bytes := _ear.get_packet()
		var from := _ear.get_packet_ip().trim_prefix("::ffff:")
		if bytes == EnetLink.PUNCH and from == str(far[0]):
			# Keep the expected port if it was heard at all; otherwise the one it came from.
			if _heard_port != int(far[1]):
				_heard_port = _ear.get_packet_port()


func _count_heard() -> void:
	if _ear == null:
		return
	_ear.close()
	_ear = null
	var expected := int(_join_meet.host_public[1])
	if _heard_port == 0:
		_heard_none += 1
		_try_heard = "no"
	elif _heard_port == expected:
		_heard_same += 1
		_try_heard = "yes"
	else:
		_heard_moved += 1
		_try_heard = "yes, from a different port than announced"


## Opens the game's own connection on the attempt's port and starts connecting.
func _attempt_connect(now: int) -> void:
	_link = EnetLink.new()
	var bind := "127.0.0.1" if _loopback_only() else "*"
	if _link.open_client(bind, _join_port) != OK and _link.open_client(bind, 0) != OK:
		_link = null
		_end("Could not start a connection.")
		return
	# The public address goes first: it is the one that must leave from the port we announced.
	var far: Array = _join_meet.host_public
	var targets: Array = [] if options.has("public-only") else _join_meet.candidates.duplicate()
	targets.erase(far)
	if not far.is_empty():
		# If the host's packets came from another port than it announced, that
		# port is where its router is really listening for us.
		targets.push_front([far[0], _heard_port] if _heard_port != 0 else far)
	if _attempt < int(options.get("fail-tries", 0)):
		targets = [["127.0.0.1", 9]]  # for testing the retries: an address nobody answers at
	if targets.is_empty() or _link.connect_many(targets) != OK:
		_link = null
		_end("Could not start a connection.")
		return
	_punch_until = now + 700
	_attempt_deadline = now + ATTEMPT_MSEC
	_join_stage = 4


## The attempt under way has failed. Starts the next one, or returns false
## when there are none left.
## One line per attempt in the game's log file, so a join that fails can be
## read afterwards without anyone having had to watch it.
func _log_try(linked: bool) -> void:
	if _room == "" or _attempt_logged == _attempt:
		return
	_attempt_logged = _attempt
	var hops: int = ATTEMPTS[_attempt][2]
	var kind := "quiet opening, %d hops" % hops if hops > 0 and _try_helper != "not used" else "both at once (host held %d ms, joiner %d ms)" % [ATTEMPTS[_attempt][0], ATTEMPTS[_attempt][1]]
	print("join try %d of %d: %s; helper %s; host heard: %s; linked: %s" % [
		_attempt - _first_attempt + 1, _last_attempt - _first_attempt + 1, kind, _try_helper, _try_heard, "yes" if linked else "no"])
	_try_helper = "not used"
	_try_heard = "not checked"


func _next_attempt() -> bool:
	_log_try(false)
	if _room == "" or _via_relay:
		return false
	# With a relay at hand, a couple of direct attempts are enough.
	var use_relay := _join_meet != null and _join_meet.relay_url != "" and not options.has("no-relay") \
			and (_attempt - _first_attempt + 1 >= DIRECT_TRIES_BEFORE_RELAY or _attempt >= _last_attempt)
	if use_relay:
		_start_relay_join()
		return true
	if _attempt >= _last_attempt:
		return false
	_attempt += 1
	_attempt_phase = 0
	_join_stage = 3
	if _ear != null:
		_ear.close()
		_ear = null
	if _link != null:
		_link.close()
		_link = null
	return true


## Gives up on a direct link and goes through the relay instead.
func _start_relay_join() -> void:
	if _ear != null:
		_ear.close()
		_ear = null
	if _link != null:
		_link.close()
		_link = null
	_via_relay = true
	_relay = RelayLink.new()
	_relay.join(_join_meet.relay_url, RoomCode.topic(_room, "relay"))
	_status.text = "Found game %s. Connecting through the relay ..." % _target_text
	_attempt_deadline = Time.get_ticks_msec() + RELAY_WAIT_MSEC
	_join_stage = 4
	print("join: no direct link; going through the relay")


# --- The lobby -------------------------------------------------------------------

func _open_lobby() -> void:
	if _lobby != null:
		return
	if _status != null:
		_status.get_parent().queue_free()
		_status = null
	_was_in_lobby = true
	var layer := CanvasLayer.new()
	add_child(layer)
	_lobby = Lobby.new()
	_lobby.is_host = mode == Mode.HOST
	layer.add_child(_lobby)
	_lobby.leave_pressed.connect(func() -> void: _end(""))
	if mode == Mode.HOST:
		_lobby.start_pressed.connect(func() -> void: _server.start())
		_lobby.cancel_pressed.connect(func() -> void: _server.cancel())
		_lobby.upnp_pressed.connect(_lobby_upnp)
		if str(options.get("tunnel", "")).strip_edges() != "" and _tunnel_code == "-":
			_lobby_note = "The tunnel address typed in the menu could not be used. Paste it again here."
		_lobby.tunnel_entered.connect(_lobby_tunnel)
	else:
		_lobby.ready_changed.connect(func(ready: bool) -> void: _client.set_ready(ready))
	_show_lobby()


func _close_lobby() -> void:
	if _lobby != null:
		_lobby.get_parent().queue_free()
		_lobby = null


func _lobby_upnp() -> void:
	_lobby_note = ""
	if _upnp == null:
		_upnp = UpnpPort.new()
		_upnp.open(_port)


func _lobby_tunnel(address: String) -> void:
	if address == "":
		_lobby_note = "Paste the public address your tunnel program shows, for example example.host:12345."
		return
	var target := JoinCode.parse_target(address)
	if not target["ok"] or not (address.contains(".") or address.contains(":")):
		_lobby_note = "That does not look like a tunnel address. It should be a name or number and a port, like example.host:12345."
		return
	if not str(target["host"]).is_valid_ip_address() and IP.resolve_hostname(target["host"], IP.TYPE_IPV4) == "":
		_lobby_note = "Could not find '%s'. Check the address your tunnel program shows." % target["host"]
		return
	options["tunnel"] = address
	_tunnel_code = ""
	_refresh_codes()
	_lobby_note = "Tunnel code added. Give that one to friends on another network."


func _show_lobby() -> void:
	if _lobby == null:
		return
	var state := {"tick_rate": _tuning.tick_rate, "my_id": local_id}
	if mode == Mode.HOST:
		state["phase"] = _server.phase
		state["countdown"] = _server.countdown_left
		state["players"] = _server.lobby_players()
		state["codes"] = join_codes
		state["can_upnp"] = _upnp == null
		var notes := ""
		var manual := false
		var meeting := _uses_meeting_point()
		# First, how the game code is doing: that is the way in that matters.
		if not meeting:
			notes = "These codes work on your own Wi-Fi or network."
			manual = true
		elif _waiting_for_stun or _host_meet == null or _host_meet.state == HostMeet.State.STARTING:
			notes = "Setting up your game code ..."
		elif _host_meet.state == HostMeet.State.FAILED:
			notes = _host_meet.problem + " Until it can be reached, only friends on your own network can join, with the codes above."
			manual = true
		elif _blocked_note != "":
			notes = _blocked_note
			manual = true
		elif _host_meet.problem != "":
			notes = "Friends anywhere can join with the game code. (Reconnecting to the meeting point ...)"
		elif _stun != null and _stun.ok and _stun.changes_port:
			notes = "The game code is live, but this router sends every connection out from a different port, so friends on other networks may not get through. If they cannot, try one of these:"
			manual = true
		elif _stun != null and not _stun.ok:
			notes = "The game code is live for friends on your own network. This PC's public address could not be found, so friends elsewhere may not get through. If they cannot, try one of these:"
			manual = true
		else:
			notes = "Friends anywhere can join with the game code. It works while this lobby or the game is open."
		# The router and tunnel options are a fallback. What they are doing is only
		# worth saying while they are on offer, or when the host has just used one;
		# a router that refuses must never read as "the game code is not working".
		if _lobby_note != "":
			notes = _lobby_note
			manual = true
		elif manual and _upnp != null and _upnp.state == UpnpPort.State.WORKING:
			notes = "Asking the router to open port %d ..." % _port
		elif manual and _upnp != null and _upnp.state == UpnpPort.State.FAILED:
			notes += " (Asking the router did not help: " + _upnp.problem + ")"
		state["notes"] = notes
		state["show_manual"] = manual
	else:
		state["phase"] = _client.lobby.get("phase", NetProto.Phase.LOBBY)
		state["countdown"] = _client.lobby.get("countdown", 0)
		state["players"] = _client.lobby.get("players", [])
		state["my_id"] = _client.my_id
		state["joined"] = _target_text
	_lobby.show_state(state)


## Ends the session. With a menu to go back to, hands over to it; when the
## game was started straight into a session from the command line, exits.
func _end(message: String) -> void:
	if _over:
		return
	_over = true
	_close_net()
	if message != "":
		print("session ended: " + message)
	if ended.get_connections().is_empty():
		get_tree().quit(0 if message == "" else 1)
	else:
		ended.emit.call_deferred(message)


func _close_net() -> void:
	if _stun != null:
		_stun.finish()
		_stun = null
	if _opener != null:
		_opener.finish()
		_opener = null
	if _ear != null:
		_ear.close()
		_ear = null
	_waiting_for_stun = false
	# The board is moved out of this session first and given a few seconds to
	# live, so a last note can still go out after the session itself is gone.
	# (Moving it after posting would cut the request off.)
	var board := _board
	_board = null
	if board != null:
		if is_inside_tree() and board.is_inside_tree():
			board.reparent(get_tree().root, false)
			get_tree().create_timer(6.0).timeout.connect(board.queue_free)
			_last_board = board
		else:
			board.queue_free()
	if _host_meet != null:
		_host_meet.close()  # leaves word that the game has ended
		_host_meet = null
		if is_inside_tree():
			get_tree().auto_accept_quit = true
	if _join_meet != null:
		_host_nat_seen = _join_meet.host_nat
		_same_address_seen = _join_meet.same_address
		_join_meet.close()
		_join_meet = null
	if _upnp != null:
		_upnp.close()
		_upnp = null
	if _relay != null:
		_relay.close()
		_relay = null
	if _link != null:
		_link.close()
		_link = null


# --- Presentation ----------------------------------------------------------------

func _start_presentation() -> void:
	_close_lobby()
	if _status != null:
		_status.get_parent().queue_free()
		_status = null
	view = GameView.new()
	view.name = "World"
	add_child(view)
	view.setup(sim, local_id)
	if options.has("zoom"):
		var z := clampf(float(options["zoom"]), 0.15, 1.5)
		view.camera.zoom = Vector2(z, z)

	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 10
	add_child(hud_layer)
	hud = Hud.new()
	hud.sim = sim
	hud.view = view
	hud.local_id = local_id
	hud.networked = mode != Mode.SOLO
	hud.net_lines = _net_lines()
	if mode == Mode.HOST and not join_codes.is_empty():
		hud.net_hint = "Hosting. Friends join with the code  %s   (Esc shows it again)" % join_codes[0][1]
	hud_layer.add_child(hud)

	if options.has("autopilot"):
		_autopilot = BotBrain.new(local_id, _autopilot_skill)
		view.aim_override_active = true
	elif touch_mode():
		var touch_layer := CanvasLayer.new()
		touch_layer.layer = 11
		add_child(touch_layer)
		_touch = TouchControls.new()
		_touch.can_copy = mode == Mode.HOST
		touch_layer.add_child(_touch)
		_touch.pause_pressed.connect(func() -> void: _set_paused(true))
		_touch.resume_pressed.connect(func() -> void: _set_paused(false))
		_touch.main_menu_pressed.connect(func() -> void: _end(""))
		_touch.quit_pressed.connect(_quit)
		_touch.copy_pressed.connect(_copy_code)
		view.aim_override_active = true
		hud.touch = true
	if options.has("tour"):
		var tour := ToyTour.new()
		tour.game = self
		add_child(tour)
	if options.has("padtest"):
		var pad_test := PadTest.new()
		pad_test.game = self
		add_child(pad_test)
	if options.has("touchtest"):
		var touch_test := TouchTest.new()
		touch_test.game = self
		add_child(touch_test)
	if options.has("selftest"):
		var test := SelfTest.new()
		test.game = self
		add_child(test)

	audio = AudioDirector.new()
	audio.sim = sim
	audio.view = view
	audio.local_id = local_id
	add_child(audio)

	if _perf:
		RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_apply_mouse_mode()
	view.on_tick()


func _physics_process(_delta: float) -> void:
	if _over:
		return
	if mode == Mode.CLIENT:
		_client_tick()
	elif sim != null and (mode == Mode.HOST or not paused):
		_local_tick()
	_ticks_run += 1
	if options.has("pause-at") and _ticks_run == int(options["pause-at"]) and hud != null:
		paused = true  # for capturing the pause screen in an automated run
	if options.has("leave-at") and _ticks_run == int(options["leave-at"]):
		_end("")  # what pressing M on the pause screen does
		return
	if _quit_after > 0 and _ticks_run >= _quit_after:
		if _perf:
			_print_perf()
		if _netlog:
			_print_netlog("final")
		_quit()


## The local player's input for this tick. Idle while the pause screen is up
## in a network game, where the match itself carries on.
func _sample(me: PlayerState) -> InputFrame:
	if paused:
		_idle.clear()
		_idle.aim_angle = me.aim_angle
		return _idle
	if _autopilot != null:
		var frame := _autopilot.think(sim, me)
		view.aim_override = me.shoulder() + Vector2.from_angle(frame.aim_angle) * 380.0
		return frame
	if _touch != null:
		var touched := _touch.sample(me)
		view.aim_override = me.shoulder() + Vector2.from_angle(touched.aim_angle) * 380.0
		return touched
	var frame := _local_input.sample(me, view.aim_point())
	# Aiming with a controller's right stick: the camera and crosshair follow
	# the stick, as they follow the mouse otherwise.
	view.aim_override_active = _local_input.pad_aiming
	if _local_input.pad_aiming:
		view.aim_override = me.shoulder() + Vector2.from_angle(frame.aim_angle) * 380.0
	return frame


## True on a phone or tablet, or when asked for with --touch.
func touch_mode() -> bool:
	return options.has("touch") or OS.has_feature("mobile")


func _set_paused(value: bool) -> void:
	paused = value
	if _touch != null:
		_touch.paused = paused
		_touch.queue_redraw()
	_apply_mouse_mode()


func _copy_code() -> void:
	if not join_codes.is_empty():
		DisplayServer.clipboard_set(join_codes[0][1])
		hud.net_note = "Copied %s" % join_codes[0][1]


func _local_tick() -> void:
	var tick_started := Time.get_ticks_usec()
	if mode == Mode.HOST:
		_host_meet_tick()
		if _over:
			return
		if _relay != null:
			for ev: Array in _relay.poll(1.0 / _tuning.tick_rate):
				match ev[0]:
					RelayLink.CLOSED:
						_server.peer_left(ev[1])
					RelayLink.PACKET:
						_server.packet(ev[1], ev[2])
		if _link != null:
			for ev: Array in _link.poll():
				match ev[0]:
					EnetLink.CLOSED:
						_server.peer_left(ev[1])
					EnetLink.PACKET:
						_server.packet(ev[1], ev[2])
			if _ticks_run % 30 == 0 and (_upnp == null or _upnp.state != UpnpPort.State.WORKING):
				_refresh_codes()
		if view == null:
			# In the lobby: nothing is simulated until the countdown has run out.
			# Unattended runs press the same button a person would.
			if options.has("start-when") and _lobby != null and _server.player_count() >= int(options["start-when"]):
				if _server.phase == NetProto.Phase.LOBBY:
					_lobby.press_action()
				elif options.has("cancel-once") and not _cancelled_once \
						and _server.countdown_left < 3 * _tuning.tick_rate:
					_cancelled_once = true
					_lobby.press_action()
			_server.step(_inputs)
			if _server.phase == NetProto.Phase.PLAYING:
				_start_presentation()
			else:
				_show_lobby()
				if _shots_dir != "" and _ticks_run % _shot_every == 0:
					_save_shot(_ticks_run, "lobby")
				if _netlog and _ticks_run % 1800 == 0 and _ticks_run > 0:
					_print_netlog("lobby %ds" % (_ticks_run / 60))
			return
	_inputs.clear()
	_inputs[local_id] = _sample(sim.players[local_id])
	for id: int in _bots:
		_inputs[id] = _bots[id].think(sim, sim.players[id])

	if mode == Mode.HOST:
		_server.step(_inputs)
		if sim.tick % 30 == 0:
			hud.net_lines = _net_lines()
	else:
		sim.step(_inputs)
	_present()
	_tick_usec_total += Time.get_ticks_usec() - tick_started
	_tick_count += 1


func _client_tick() -> void:
	if _join_stage > 0 and _join_stage < 4:
		_join_tick()
		return
	if _join_meet != null and _server_peer == 0:
		# An attempt is under way: keep opening our own router toward the host for
		# a moment, and move on to the next attempt if this one gets no answer.
		_join_meet.tick()
		var now := Time.get_ticks_msec()
		var far: Array = _join_meet.host_public
		if not _via_relay and now < _punch_until and not far.is_empty() and not _loopback_only():
			_link.punch(far[0], far[1])
		if now > _attempt_deadline:
			if _via_relay:
				_end("Found game %s, but the relay did not connect you in time. %s" % [_target_text, _relay.problem])
			elif not _next_attempt():
				_end(_no_answer())
			return
	for ev: Array in (_relay.poll(1.0 / _tuning.tick_rate) if _via_relay else _link.poll()):
		match ev[0]:
			EnetLink.OPENED:
				_server_peer = ev[1]
				_wait_ticks = 0
				_client.connected()
				if _join_meet != null:
					_join_meet.close()
				if _via_relay:
					print("join: linked through the relay")
				else:
					_log_try(true)
			EnetLink.CLOSED:
				if view != null:
					_end("The host ended the game.")
				elif _was_in_lobby:
					_end("The host closed the lobby.")
				elif _via_relay:
					_end("Found game %s, but could not get in through the relay. %s" % [_target_text, _relay.problem])
				elif not _next_attempt():
					_end(_no_answer())
				return
			EnetLink.PACKET:
				_client.packet(ev[2])
	if _client.state == NetClient.State.REFUSED:
		_end(_client.refusal)
		return

	if view == null:
		# Still getting in: no simulation of our own to show yet.
		_wait_ticks += 1
		_client.tick(_idle)
		if _client.state == NetClient.State.PLAYING:
			sim = _client.sim
			local_id = _client.my_id
			_start_presentation()
		elif not _client.lobby.is_empty():
			# The host has not started yet: wait in the lobby with everyone else.
			local_id = _client.my_id
			_open_lobby()
			_show_lobby()
			if options.has("ready") and not _said_ready and _ticks_run >= int(options["ready"]) \
					and not _client.is_ready() and _lobby.press_action():
				_said_ready = true
			if _shots_dir != "" and _ticks_run % _shot_every == 0:
				_save_shot(_ticks_run, "lobby")
			if _client.silent_ticks > SILENCE_TICKS:
				_end("The connection to the host was lost.")
		elif _room == "" and _wait_ticks > CONNECT_TICKS:
			_end(_no_answer())
		elif _room != "" and _server_peer != 0 and _wait_ticks > CODE_CONNECT_TICKS:
			_end(_no_answer())
		return
	if _client.silent_ticks > SILENCE_TICKS:
		_end("The connection to the host was lost.")
		return

	var tick_started := Time.get_ticks_usec()
	for n in _client.ticks_to_run():
		if not sim.players.has(local_id):
			_end("The host removed you from the game.")
			return
		_client.tick(_sample(sim.players[local_id]))
		# Where a snapshot moved someone, let their figure glide there instead of jumping.
		for id: int in _client.corrections:
			var pv: PlayerView = view.player_views.get(id)
			if pv != null:
				pv.net_offset += _client.corrections[id]
		_client.corrections.clear()
		_present()
	if sim.tick % 30 == 0:
		hud.net_lines = _net_lines()
	_tick_usec_total += Time.get_ticks_usec() - tick_started
	_tick_count += 1


## Why a connection attempt came to nothing, as far as can be told from here.
## Both sides have looked at their own connection, so this can usually name
## the side that is in the way.
func _no_answer() -> String:
	if _room == "":
		return "Nobody answered at %s. Check the code, and that the host has let the game through their firewall." % _target_text
	var found := "Found game %s, but could not connect to it. " % _target_text
	var mine_changes := _stun != null and _stun.ok and _stun.changes_port
	var host_nat := _join_meet.host_nat if _join_meet != null else _host_nat_seen
	var same := _join_meet.same_address if _join_meet != null else _same_address_seen
	if mine_changes:
		return found + "The obstacle is on your side: your internet connection sends every link out from a different port, so nobody can aim at you (phone hotspots and some providers do this). Try another connection, or host the game yourself with the router option in the lobby."
	if host_nat == "changes":
		return found + "The obstacle is on the host's side: their internet connection sends every link out from a different port, so nobody can aim at it (phone hotspots and some providers do this). Your own connection is the kind that can be reached, so host the game yourself and send them your code."
	if same:
		return found + "You and the host share one public address. On the same Wi-Fi that means the host's PC is blocking the game: they should allow Jetbrawl in Windows Firewall (Private and Public) and in any antivirus. In different homes it means your provider puts you both behind one address, which this game cannot get around."
	var tries := _heard_same + _heard_moved + _heard_none
	if _heard_same > 0:
		return found + "The host's packets did reach this PC (on %d of %d tries), so the routers on both sides allow the link. What did not answer is the host's PC itself: its Windows Firewall or antivirus is blocking Jetbrawl. The host should allow it on both Private and Public networks." % [_heard_same, tries]
	if _heard_moved > 0:
		return found + "The host's packets reached this PC, but from a different port than the host announced (on %d of %d tries): the host's provider is moving its connections around, and the link could not be completed." % [_heard_moved, tries]
	if tries > 0:
		return found + "The two games could not link in %d tries, although both connections look able to, and nothing from the host was heard on this PC. Swapping who hosts is worth one try. What each try did is in the game's log file: %s" % [tries, ProjectSettings.globalize_path("user://logs/godot.log")]
	if host_nat == "ok":
		return found + "Both internet connections look able to link directly, but the two games could not meet."
	return found + "The host's game could not work out its own public address, so yours could not aim at it. Host the game yourself and send them your code."


func _present() -> void:
	view.on_tick()
	hud.on_tick()
	audio.on_tick()
	if _shots_dir != "" and sim.tick % _shot_every == 0:
		_save_shot(sim.tick)
	if _netlog and sim.tick % 600 == 0:
		_print_netlog("tick %d" % sim.tick)


## One line per player, for comparing what a host and its clients each believe.
func _print_netlog(label: String) -> void:
	var meet := ""
	if _host_meet != null:
		meet = "  meeting point: %s, %d joiner notes, %d punches aimed%s" % [
			HostMeet.State.keys()[_host_meet.state], _host_meet.notes_seen, _punches_aimed,
			("" if _host_meet.problem == "" else " (" + _host_meet.problem + ")")]
	if _stun != null and mode == Mode.HOST:
		meet += "  address lookup: ok=%s changes_port=%s" % [_stun.ok, _stun.changes_port]
	if mode == Mode.CLIENT and _via_relay and _server_peer != 0:
		meet = "  connected through the relay, about %d ms from key to state" % int(_client.echo_ms)
	elif mode == Mode.CLIENT and _link != null and _server_peer != 0:
		var at := _link.peer_address(_server_peer)
		meet = "  about %d ms from key to state; connected to %s" % [int(_client.echo_ms), ("this PC" if at.begins_with("127.") else ("a local address" if at.begins_with("192.168.") or at.begins_with("10.") or at.begins_with("172.") else "a public address"))]
	if view == null:
		print("netlog %s %s still in the lobby%s" % [Mode.keys()[mode], label, meet])
		return
	var rows: Array[String] = []
	for id in sim.order:
		var p: PlayerState = sim.players[id]
		rows.append("%d:%s %d/%d" % [id, p.name, p.kills, p.deaths])
	var extra := ""
	if _client != null:
		extra = "  snapshots %d, worst self-correction %.1f px, ping %d ms" % [
			_client.snapshots_seen, _client.worst_self_correction, int(_link.ping_ms(_server_peer)) if _link != null else 0]
	var stale := 0
	for id: int in view.player_views:
		if not sim.players.has(id) or view.player_views[id].state != sim.players[id]:
			stale += 1
	print("netlog %s %s me=%d  [%s]  figures %d (stale %d)%s%s" % [
		Mode.keys()[mode], label, local_id, ", ".join(rows), view.player_views.size(), stale, extra, meet])


func _process(_delta: float) -> void:
	if hud == null:
		return
	if _perf:
		var now := Time.get_ticks_usec()
		if _last_frame_usec > 0 and sim.tick > 60:
			var d := now - _last_frame_usec
			_frames += 1
			_frame_usec_total += d
			_frame_usec_worst = maxi(_frame_usec_worst, d)
			var vp := get_viewport().get_viewport_rid()
			_render_cpu_total += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
			_render_gpu_total += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		_last_frame_usec = now
	hud.paused = paused
	hud.show_scores = Input.is_action_pressed(&"scoreboard") or (_touch != null and _touch.scores_held)
	if view.aim_override_active:
		hud.crosshair = get_viewport().get_canvas_transform() * view.aim_override
	else:
		hud.crosshair = get_viewport().get_mouse_position()


func _unhandled_input(event: InputEvent) -> void:
	if hud == null:
		# Esc gives up while still connecting. In the lobby it does nothing: a
		# slip of the finger should not throw everyone out; Leave is a button.
		if event.is_action_pressed(&"pause") and _lobby == null:
			_end("")
		elif event.is_action_pressed(&"fullscreen"):
			var windowed := DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if windowed else DisplayServer.WINDOW_MODE_WINDOWED)
		return
	if event.is_action_pressed(&"pause"):
		_set_paused(not paused)
	elif event.is_action_pressed(&"fullscreen"):
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif event.is_action_pressed(&"debug_overlay"):
		hud.show_debug = not hud.show_debug
	elif paused and event is InputEventJoypadButton and event.pressed:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_BACK:
				_end("")  # main menu
			JOY_BUTTON_Y:
				_copy_code()
	elif paused and event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_Q:
				_quit()
			KEY_M:
				_end("")
			KEY_C:
				_copy_code()
	elif not paused and sim != null and _autopilot == null:
		# Weapon selection arrives as events (a wheel notch lasts less than a tick).
		_local_input.handle_event(event, sim.players.get(local_id))


## Leaves the game for the desktop. A host first takes a moment to tell the
## meeting point the game has ended, so its code stops finding it.
func _quit() -> void:
	if _over:
		return
	var farewell := _host_meet != null
	_over = true
	_close_net()
	if farewell and _last_board != null:
		# Wait for the goodbye to be accepted, but not for long.
		var deadline := Time.get_ticks_msec() + 3500
		var sent := false
		while not sent and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
			if not is_instance_valid(_last_board):
				break
			for ev: Array in _last_board.take():
				if ev[0] == "posted" or ev[0] == "error":
					sent = true
	get_tree().quit()


## The phone's Back gesture or button.
func go_back() -> void:
	if hud == null:
		if _lobby == null:
			_end("")  # still connecting: give up
		return
	_set_paused(not paused)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _host_meet != null:
		_quit()  # the window was closed while hosting: the same goodbye
		return
	# A network game does not stop because one window lost focus.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and hud != null and _auto_pause and not paused and mode == Mode.SOLO:
		_set_paused(true)


func _exit_tree() -> void:
	_close_net()
	Shapes.release()


func _apply_mouse_mode() -> void:
	if not _grab_mouse or paused:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN


func _print_perf() -> void:
	if _frames == 0:
		return
	var avg_ms := float(_frame_usec_total) / float(_frames) / 1000.0
	print("perf: %d frames, average %.2f ms (%.0f fps), worst %.2f ms, particles now %d" % [
		_frames, avg_ms, 1000.0 / avg_ms, float(_frame_usec_worst) / 1000.0, view.fx.count() + view.glow.count()])
	print("perf: render cpu %.3f ms, render gpu %.3f ms per frame; game tick (bots + sim + events) %.3f ms; display %.0f Hz" % [
		_render_cpu_total / _frames, _render_gpu_total / _frames,
		float(_tick_usec_total) / maxf(1.0, float(_tick_count)) / 1000.0, DisplayServer.screen_get_refresh_rate()])


func _save_shot(tick: int, prefix: String = "tick") -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := _shots_dir.path_join("%s_%05d.png" % [prefix, tick])
	var err := image.save_png(path)
	if err != OK:
		push_error("Could not save screenshot to %s (error %d)" % [path, err])
