class_name HostMeet
extends RefCounted
## The host's side of meeting up across the internet.
##
## The host pins a sealed note on its notice board saying where it can be
## reached (its public address, and its addresses on the local network), and
## watches the joiners' board. When a joiner writes where it is coming from,
## the host fires a few packets that way. They are not expected to arrive:
## their job is to make the host's own router expect traffic from that
## address, so the joiner's connection is let through ("hole punching").
##
## The board is anything with post(), listen(), take() and close(); the real
## one talks to a public message service, the tests use one in memory.

enum State { OFF, STARTING, OPEN, FAILED }

## Seconds to keep aiming packets at a joiner that says nothing about timing
## (a copy of the game from before attempts were synchronised).
const PUNCH_SECONDS := 10.0
## Seconds to keep aiming at the address given for one synchronised attempt.
## The joiner moves to a fresh port for its next attempt.
const ATTEMPT_SECONDS := 3.0

var state: State = State.OFF
var code: String = ""
var problem: String = ""
## How many different joiners have announced themselves so far.
var notes_seen: int = 0

var _board: Object
var _note: Dictionary = {}
var _targets: Array = []  # [ip, port, seconds left, seconds until next packet, seconds between packets]
var _seen: Dictionary = {}
var _posted: bool = false
var _posting: bool = false
var _retry_in: float = 0.0
var _retry_step: float = 3.0
var _listening: bool = false


## `public` is {ip, port} as the internet sees the game's port, or {} if unknown.
## `local` is a list of [ip, port] on the local network.
## `nat` says what kind of connection the host found itself on: "ok" (one
## public port for everyone, so it can be reached), "changes" (a different
## port per destination, so it cannot) or "unknown". A joiner that fails to
## get in uses it to say which side is the obstacle.
## `relay` is the address of a relay this game is also reachable through, or "".
func start(board: Object, public: Dictionary, local: Array, p_code: String = "", nat: String = "unknown", relay: String = "") -> void:
	_board = board
	code = p_code if p_code != "" else RoomCode.make()
	_note = {"jb": 1, "lan": local, "nat": nat}
	if relay != "":
		_note["relay"] = relay
	if not public.is_empty():
		_note["pub"] = [public["ip"], public["port"]]
	_board.listen(RoomCode.topic(code, "join"))
	_pin()
	state = State.STARTING


## Advances by `delta` seconds. Returns the [ip, port] pairs to aim a packet at now.
func tick(delta: float) -> Array:
	var fire: Array = []
	if state == State.OFF:
		return fire
	for ev: Array in _board.take():
		match ev[0]:
			"message":
				var data := RoomCode.open(code, ev[2])
				var pub: Variant = data.get("pub")
				if pub is Array and pub.size() == 2 and str(pub[0]).is_valid_ip_address():
					var key := "%s:%d" % [pub[0], int(pub[1])]
					# Whoever wrote this found our note, so it is up, whatever we were told.
					_posted = true
					# A note that numbers its attempt is a starting gun: fire at once
					# (or after the few milliseconds it asks for) and on every tick, so
					# our first packet leaves as the joiner's does. See JoinMeet.
					var timed := data.has("r")
					var lasts := ATTEMPT_SECONDS if timed else PUNCH_SECONDS
					var wait := clampf(float(data.get("hd", 0)) / 1000.0, 0.0, 2.0) if timed else 0.0
					if _seen.has(key):
						_seen[key][2] = lasts + wait
					else:
						notes_seen += 1
						var target := [str(pub[0]), int(pub[1]), lasts + wait, wait, 0.0 if timed else 0.2]
						_seen[key] = target
						_targets.append(target)
			"post_failed":
				# Our note did not go up. Try again shortly, a little later each time;
				# the listening connection is a separate thing and may be fine.
				_posting = false
				problem = str(ev[2])
				if not _posted:
					state = State.FAILED
					_retry_in = _retry_step
					_retry_step = minf(_retry_step * 2.0, 30.0)
			"error":
				problem = str(ev[1])
				_listening = false
				# Once the note is pinned the code keeps working for anyone who looks
				# it up, so a dropped connection (the board reopens it by itself) is
				# not a reason to take the code off the screen.
				if not _posted:
					state = State.FAILED
			"posted":
				_posted = true
				_posting = false
			"listening":
				_listening = true
				if not _posted and not _posting:
					_pin()  # the first try was made with no connection
	if not _posted and not _posting and _retry_in > 0.0:
		_retry_in -= delta
		if _retry_in <= 0.0:
			_pin()
	if _posted and _listening:
		state = State.OPEN
		problem = ""
	for target: Array in _targets:
		target[2] -= delta
		target[3] -= delta
		if target[3] <= 0.0 and target[2] > 0.0:
			target[3] = target[4]
			fire.append([target[0], target[1]])
	_targets = _targets.filter(func(t: Array) -> bool: return t[2] > 0.0)
	for key: String in _seen.keys():
		if _seen[key][2] <= 0.0:
			_seen.erase(key)
	return fire


func _pin() -> void:
	_posting = true
	_board.post(RoomCode.topic(code, "host"), RoomCode.seal(code, _note), true)


## Takes the note down, so someone trying the code later is told the game has gone.
func close() -> void:
	if state == State.OFF:
		return
	state = State.OFF
	_board.post(RoomCode.topic(code, "host"), RoomCode.seal(code, {"jb": 1, "closed": true}), true)
	_board.close()
