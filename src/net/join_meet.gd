class_name JoinMeet
extends RefCounted
## A joiner's side of meeting up across the internet: reads the host's note
## from its notice board to learn where the host is, and then, once per
## attempt, writes where it is itself coming from on the joiners' board so
## the host can open its router toward us.
##
## Timing matters more than it looks. Many provider networks remember a
## packet that arrives before anything was sent the other way, and from then
## on send the reply out through a different port, so the two games never
## meet. Both sides therefore have to start sending at the same moment. The
## joiner's note is the starting gun: the host fires when it sees the note,
## and the joiner listens to the same board and fires when it sees its own
## note come back. Each note may also ask the host to hold back a few
## milliseconds, which lets a series of attempts sweep across the difference
## in how fast the note reaches each side.

enum State { ASKING, FOUND, FAILED }

var state: State = State.ASKING
var problem: String = ""
## Addresses to try, best first: [[ip, port], ...].
var candidates: Array = []
## The host's public address, if it has one: [ip, port] or [].
var host_public: Array = []
## What the host said about its own connection: "ok", "changes" or "unknown".
var host_nat: String = "unknown"
## True when the host's public address is the same as ours.
var same_address: bool = false
## The relay the host can also be reached through, or "" if it has none.
var relay_url: String = ""
## True once the note written by the latest announce() has come back to us on
## the board, which is the moment the host sees it too.
var echoed: bool = false

var _board: Object
var _code: String = ""
var _mine: Dictionary = {}
var _nonce: int = 0


## `public` is our own {ip, port} as the internet sees it, or {} if unknown.
func start(board: Object, code: String, public: Dictionary) -> void:
	_board = board
	_code = code
	_mine = public
	_board.listen(RoomCode.topic(code, "join"))
	_board.ask(RoomCode.topic(code, "host"))


func tick(_delta: float = 0.0) -> void:
	for ev: Array in _board.take():
		if ev[0] == "asked" and state == State.ASKING:
			_answer(ev[2], ev[3])
		elif ev[0] == "message" and _nonce != 0:
			if int(RoomCode.open(_code, ev[2]).get("n", 0)) == _nonce:
				echoed = true
		elif ev[0] == "post_failed" and state == State.FOUND:
			# The host never heard this attempt, and more attempts would only press
			# harder on a service that has just said no. Stop and say why.
			_fail(str(ev[2]))


## Writes a note for one attempt: "I am coming from `public`; start opening
## your router toward it `host_delay_ms` after you read this."
func announce(public: Dictionary, attempt: int, host_delay_ms: int) -> void:
	echoed = false
	if public.is_empty():
		_nonce = 0
		return
	_nonce = 1 + randi() % 2000000000
	_board.post(RoomCode.topic(_code, "join"), RoomCode.seal(_code, {
		"jb": 1, "pub": [public["ip"], public["port"]], "r": attempt, "hd": host_delay_ms, "n": _nonce,
	}), false)


func close() -> void:
	_board.close()


func _answer(text: String, reached: bool) -> void:
	if not reached:
		_fail("Could not reach the meeting point. Check your internet connection and try again.")
		return
	var note := RoomCode.open(_code, text) if text != "" else {}
	if note.is_empty():
		_fail("No game was found with that code. Check it with the host; a code only works while their lobby or game is open.")
		return
	if note.get("closed", false):
		_fail("That game has ended. Ask the host for a new code.")
		return
	var pub: Variant = note.get("pub")
	if pub is Array and pub.size() == 2 and str(pub[0]).is_valid_ip_address():
		host_public = [str(pub[0]), int(pub[1])]
	var local: Array = []
	var lan: Variant = note.get("lan")
	if lan is Array:
		for entry: Variant in lan:
			if entry is Array and entry.size() == 2 and str(entry[0]).is_valid_ip_address():
				local.append([str(entry[0]), int(entry[1])])
	# Behind the same router (same public address) the local addresses are the
	# way in, and going out and back through the router often is not.
	var same_place: bool = not host_public.is_empty() and not _mine.is_empty() and host_public[0] == _mine["ip"]
	same_address = same_place
	host_nat = str(note.get("nat", "unknown"))
	# Only a secure address is taken (or one on this PC, which the tests use).
	var relay := str(note.get("relay", ""))
	if relay.begins_with("wss://") or relay.begins_with("ws://127.0.0.1:"):
		relay_url = relay
	if host_public.is_empty() or same_place or _mine.is_empty():
		candidates = local.duplicate()
		if not host_public.is_empty():
			candidates.append(host_public)
	else:
		candidates = [host_public]
	if candidates.is_empty() and relay_url == "":
		_fail("The host's game did not say where it can be reached.")
		return
	state = State.FOUND


func _fail(why: String) -> void:
	problem = why
	state = State.FAILED
