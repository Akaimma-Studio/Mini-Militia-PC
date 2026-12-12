class_name TtlPunch
extends RefCounted
## Sends a few short-lived packets from a chosen local port to an address.
##
## Why: many provider networks punish an uninvited packet. If the other
## player's packet reaches our provider before we have sent anything that
## way, the provider moves our reply to a different public port and the two
## games never meet (measured on a real connection: the port jumped from
## 65003 to 16618). And our own first packet does the same to them. The way
## out of that circle is a packet with a small hop limit (TTL): it passes our
## own routers, which note that we have sent to that address, and then
## expires on the way, so the far side never sees it. After that the far side
## can send first safely, and we answer.
##
## The engine cannot set a packet's hop limit, so this asks Windows to do it,
## through PowerShell, which every Windows 10 and 11 PC has. It takes a few
## tenths of a second, so it runs on a thread. If PowerShell is missing or
## refuses, `ok` stays false and the caller falls back to other methods.

var done: bool = false
var ok: bool = false

var _thread: Thread
var _command: String = ""


## True where this works at all: PowerShell is a Windows program.
static func available() -> bool:
	return OS.has_feature("windows")


## `ip` must be a plain IPv4 address. It arrives from the other player's
## note, so it is checked here before it goes anywhere near a command line.
func start(local_port: int, ip: String, port: int, hops: int) -> void:
	if not available() or not _is_ipv4(ip) or local_port < 1 or local_port > 65535 or port < 1 or port > 65535:
		done = true
		return
	_command = ("$ErrorActionPreference = 'Stop'; "
		+ "$u = New-Object System.Net.Sockets.UdpClient(%d); " % local_port
		+ "$u.Ttl = %d; " % clampi(hops, 1, 64)
		+ "$b = [byte[]](74, 66, 112, 117, 110, 99, 104); "
		+ "for ($i = 0; $i -lt 4; $i++) { [void]$u.Send($b, $b.Length, '%s', %d); Start-Sleep -Milliseconds 25 }; " % [ip, port]
		+ "$u.Close()")
	_thread = Thread.new()
	_thread.start(_work)


## Call once `done` is true (or to abandon it); joins the thread.
func finish() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null


func _work() -> void:
	var output: Array = []
	var code := OS.execute("powershell.exe", ["-NoProfile", "-NonInteractive", "-Command", _command], output, true, false)
	ok = code == 0
	done = true


static func _is_ipv4(ip: String) -> bool:
	var parts := ip.split(".")
	if parts.size() != 4:
		return false
	for part in parts:
		if part.length() < 1 or part.length() > 3 or not part.is_valid_int() or int(part) < 0 or int(part) > 255:
			return false
		for ch in part:
			if ch < "0" or ch > "9":
				return false
	return true
