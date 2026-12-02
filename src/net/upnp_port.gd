class_name UpnpPort
extends RefCounted
## Asks the home router to let players in from the internet (UPnP), and finds
## out the address they should use. Only ever started because the host asked
## for it: it changes a setting on the router, and takes it back on close().
##
## The search takes a couple of seconds, so it runs on its own thread. Poll
## `state`; when it is OPEN, `public_ip` is the address to share.

enum State { IDLE, WORKING, OPEN, FAILED }

var state: State = State.IDLE
var public_ip: String = ""
var problem: String = ""

var _thread: Thread
## The router handle. Written by the worker thread, read by the main thread
## only after that thread has been joined.
var _upnp: UPNP
var _port: int = 0
## True once the router has accepted the mapping, so close() knows to remove it.
var _mapped: bool = false
var _closed: bool = false


func open(port: int) -> void:
	if state == State.WORKING or state == State.OPEN:
		return
	_port = port
	_closed = false
	_mapped = false
	state = State.WORKING
	_thread = Thread.new()
	_thread.start(_work)


func _work() -> void:
	var upnp := UPNP.new()
	_upnp = upnp
	var found := upnp.discover(2500, 2, "InternetGatewayDevice")
	if found != UPNP.UPNP_RESULT_SUCCESS:
		_finish.call_deferred("", "No router that offers automatic port opening (UPnP) answered.")
		return
	var gateway := upnp.get_gateway()
	if gateway == null or not gateway.is_valid_gateway():
		_finish.call_deferred("", "The router answered but does not offer port opening.")
		return
	var mapped := upnp.add_port_mapping(_port, _port, "Jetbrawl", "UDP", 0)
	if mapped != UPNP.UPNP_RESULT_SUCCESS:
		_finish.call_deferred("", "The router refused to open port %d (UPnP error %d)." % [_port, mapped])
		return
	_mapped = true
	var ip := upnp.query_external_address()
	if ip == "" or not ip.is_valid_ip_address():
		_finish.call_deferred("", "The port is open, but the router would not say what its public address is.")
		return
	_finish.call_deferred(ip, "")


func _finish(ip: String, why: String) -> void:
	if _closed:
		return  # the host stopped while the search was running; close() has dealt with it
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	public_ip = ip
	problem = why
	if ip == "":
		state = State.FAILED
	elif _is_private(ip):
		# The router itself sits behind another one (common with mobile and
		# some fibre providers): a port opened here is not reachable from outside.
		problem = "Your router is itself behind another network (its address is %s), so opening a port on it is not enough. Use a tunnel instead." % ip
		state = State.FAILED
	else:
		state = State.OPEN


## Takes the port mapping back off the router. Safe at any moment, including
## while the search is still running: it waits for the worker first, so a
## mapping made a moment ago is removed too.
func close() -> void:
	_closed = true
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	if _mapped and _upnp != null:
		_upnp.delete_port_mapping(_port, "UDP")
	_mapped = false
	_upnp = null
	public_ip = ""
	state = State.IDLE


static func _is_private(ip: String) -> bool:
	if ip.begins_with("10.") or ip.begins_with("192.168.") or ip.begins_with("127."):
		return true
	var parts := ip.split(".")
	if parts.size() == 4 and parts[0] == "172" and int(parts[1]) >= 16 and int(parts[1]) <= 31:
		return true
	# 100.64.0.0/10 is what providers use for shared (carrier-grade) addresses.
	return parts.size() == 4 and parts[0] == "100" and int(parts[1]) >= 64 and int(parts[1]) <= 127
