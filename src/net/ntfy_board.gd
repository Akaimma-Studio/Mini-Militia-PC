class_name NtfyBoard
extends Node
## The real meeting point: notice boards kept by ntfy.sh, a free, open-source
## message service (it can also be self-hosted; change SERVER to point at
## another copy). A board is a "topic" there: anyone who knows its name can
## write on it or read it, which is why names are derived from the game code
## and everything written is sealed with it (see RoomCode).
##
## The service is somebody else's and free, so this is deliberately gentle
## with it: one long-lived connection to listen, a single request to ask,
## a handful of posts per game, and growing pauses between retries.
##
## Events come out of take():
##   ["message", topic, text]        something new on a board we listen to
##   ["asked", topic, text, reached] the newest kept note on a board ("" if none)
##   ["posted", topic]               a note of ours was accepted
##   ["listening", topic]            the connection to a board we listen to is open
##   ["post_failed", topic, what]    a note of ours was not accepted (followed by an "error")
##   ["error", what]                 the service could not be reached

const SERVER := "ntfy.sh"
const AGENT := "Jetbrawl"

var _events: Array = []
var _listen_topic: String = ""
var _http: HTTPClient
var _stream_stage: int = 0  # 0 idle, 1 connecting, 2 requesting, 3 reading
var _buffer: String = ""
var _retry_in: float = 0.0
var _retry_step: float = 2.0
var _closed: bool = false
var _complained: bool = false


func take() -> Array:
	var out := _events
	_events = []
	return out


## Pins a note. A kept note stays readable for hours; one that is not kept
## only reaches whoever is listening at that moment.
func post(topic: String, text: String, keep: bool) -> void:
	var req := HTTPRequest.new()
	req.timeout = 10.0
	add_child(req)
	req.request_completed.connect(func(result: int, status: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
		req.queue_free()
		if result == HTTPRequest.RESULT_SUCCESS and status == 200:
			_events.append(["posted", topic])
		else:
			_events.append(["post_failed", topic, _why(result, status)])
			_events.append(["error", _why(result, status)]))
	var headers := PackedStringArray(["User-Agent: " + AGENT, "Content-Type: text/plain"])
	if not keep:
		headers.append("Cache: no")
	if req.request("https://%s/%s" % [SERVER, topic], headers, HTTPClient.METHOD_POST, text) != OK:
		req.queue_free()
		_events.append(["error", "Could not start a request to the meeting point."])


## Asks for the newest kept note on a board.
func ask(topic: String) -> void:
	var req := HTTPRequest.new()
	req.timeout = 10.0
	add_child(req)
	req.request_completed.connect(func(result: int, status: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or status != 200:
			_events.append(["asked", topic, "", false])
			return
		var newest := ""
		for line in body.get_string_from_utf8().split("\n", false):
			var message := _message_in(line)
			if message != "":
				newest = message
		_events.append(["asked", topic, newest, true]))
	if req.request("https://%s/%s/json?poll=1&since=12h" % [SERVER, topic], PackedStringArray(["User-Agent: " + AGENT])) != OK:
		req.queue_free()
		_events.append(["asked", topic, "", false])


## Starts listening to a board. Keeps one connection open and quietly reopens it if it drops.
func listen(topic: String) -> void:
	_listen_topic = topic
	_retry_in = 0.0
	_open_stream()


func close() -> void:
	_closed = true
	_listen_topic = ""
	if _http != null:
		_http.close()
		_http = null
	_stream_stage = 0


func _process(delta: float) -> void:
	if _closed or _listen_topic == "":
		return
	if _stream_stage == 0:
		_retry_in -= delta
		if _retry_in <= 0.0:
			_open_stream()
		return
	_http.poll()
	var status := _http.get_status()
	match _stream_stage:
		1:
			if status == HTTPClient.STATUS_CONNECTED:
				var err := _http.request(HTTPClient.METHOD_GET, "/%s/json" % _listen_topic,
						PackedStringArray(["User-Agent: " + AGENT, "Accept: application/x-ndjson"]))
				if err == OK:
					_stream_stage = 2
				else:
					_stream_lost()
			elif status != HTTPClient.STATUS_RESOLVING and status != HTTPClient.STATUS_CONNECTING:
				_stream_lost()
		2:
			if status == HTTPClient.STATUS_BODY:
				if _http.get_response_code() == 200:
					_stream_stage = 3
					_retry_step = 2.0
					_complained = false
					_events.append(["listening", _listen_topic])
				else:
					_stream_lost()
			elif status != HTTPClient.STATUS_REQUESTING:
				_stream_lost()
		3:
			if status != HTTPClient.STATUS_BODY:
				_stream_lost()
				return
			var chunk := _http.read_response_body_chunk()
			if chunk.is_empty():
				return
			_buffer += chunk.get_string_from_utf8()
			var cut := _buffer.rfind("\n")
			if cut < 0:
				return
			var whole := _buffer.substr(0, cut)
			_buffer = _buffer.substr(cut + 1)
			for line in whole.split("\n", false):
				var message := _message_in(line)
				if message != "":
					_events.append(["message", _listen_topic, message])


func _open_stream() -> void:
	_buffer = ""
	_http = HTTPClient.new()
	if _http.connect_to_host(SERVER, 443, TLSOptions.client()) == OK:
		_stream_stage = 1
	else:
		_stream_lost()


## The connection dropped or never opened: wait, then try again, waiting longer each time.
func _stream_lost() -> void:
	if _http != null:
		_http.close()
	_stream_stage = 0
	_retry_in = _retry_step
	_retry_step = minf(_retry_step * 2.0, 60.0)
	if not _complained:
		_complained = true
		_events.append(["error", "Could not reach the meeting point. Check your internet connection."])


## The text of a note, if this line of the service's output carries one.
static func _message_in(line: String) -> String:
	var json := JSON.new()
	if json.parse(line) != OK or not json.data is Dictionary:
		return ""
	var data: Dictionary = json.data
	if data.get("event", "") != "message":
		return ""
	return str(data.get("message", ""))


static func _why(result: int, status: int) -> String:
	if result != HTTPRequest.RESULT_SUCCESS:
		return "Could not reach the meeting point. Check your internet connection."
	if status == 429:
		return "The meeting point is asking this connection to slow down. Wait a few minutes and try again."
	return "The meeting point answered with an error (%d)." % status
