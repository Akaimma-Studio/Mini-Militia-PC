class_name JoinMeet
extends RefCounted
## A joiner's side of meeting up across the internet: reads the host's note
## from its notice board, writes where it is itself coming from on the
## joiners' board (so the host can open its router toward us), and hands back
## the addresses to try, best first.

enum State { ASKING, FOUND, FAILED }

## When to write our note again if we are not in yet (seconds after the first).
const REPEATS: Array[float] = [2.0, 5.0, 9.0]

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

var _board: Object
var _code: String = ""
var _mine: Dictionary = {}
var _age: float = 0.0
var _repeats_done: int = 0


## `public` is our own {ip, port} as the internet sees it, or {} if unknown.
func start(board: Object, code: String, public: Dictionary) -> void:
	_board = board
	_code = code
	_mine = public
	_board.ask(RoomCode.topic(code, "host"))


func tick(delta: float) -> void:
	for ev: Array in _board.take():
		if ev[0] == "asked" and state == State.ASKING:
			_answer(ev[2], ev[3])
	if state == State.FOUND and not _mine.is_empty():
		_age += delta
		if _repeats_done < REPEATS.size() and _age >= REPEATS[_repeats_done]:
			_repeats_done += 1
			_write()


## Stops writing notes (we are in, or have given up).
func close() -> void:
	_repeats_done = REPEATS.size()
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
	if host_public.is_empty() or same_place or _mine.is_empty():
		candidates = local.duplicate()
		if not host_public.is_empty():
			candidates.append(host_public)
	else:
		candidates = [host_public]
	if candidates.is_empty():
		_fail("The host's game did not say where it can be reached.")
		return
	state = State.FOUND
	_write()


func _write() -> void:
	if not _mine.is_empty():
		_board.post(RoomCode.topic(_code, "join"), RoomCode.seal(_code, {"jb": 1, "pub": [_mine["ip"], _mine["port"]]}), false)


func _fail(why: String) -> void:
	problem = why
	state = State.FAILED
