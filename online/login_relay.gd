extends RefCounted
## Google only sends a player back to a public https address or to "localhost". While testing, the
## browser on the phone therefore comes back to the phone itself. This answers it there and sends it
## on to the server on the PC. It has a thread of its own, because the game sleeps while the browser is open.

const PATH := "GET /auth/google/callback?"

var _server := TCPServer.new()
var _thread := Thread.new()
var _stop := false
var _target := ""


## Not needed (and not started) when the server runs on this device.
func start(api_url: String) -> void:
	if not OS.is_debug_build() or "127.0.0.1" in api_url or "localhost" in api_url or api_url.begins_with("https"):
		return
	_target = api_url
	if _server.listen(api_url.get_slice(":", 2).to_int(), "127.0.0.1") == OK:
		_thread.start(_run)


func stop() -> void:
	_stop = true
	if _thread.is_started():
		_thread.wait_to_finish()
	_server.stop()


func _run() -> void:
	while not _stop:
		if _server.is_connection_available():
			_answer(_server.take_connection())
		OS.delay_msec(50)


func _answer(browser: StreamPeerTCP) -> void:
	var text := ""
	for attempt in 40:
		browser.poll()
		var waiting := browser.get_available_bytes()
		if waiting > 0:
			text += browser.get_utf8_string(mini(waiting, 8192))
		if "\r\n" in text or text.length() > 8192:
			break
		OS.delay_msec(50)
	var line := text.get_slice("\r\n", 0)
	var reply := "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
	if line.begins_with(PATH):
		reply = "HTTP/1.1 302 Found\r\nLocation: %s%s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" % [_target, line.get_slice(" ", 1)]
	browser.put_data(reply.to_utf8_buffer())
	OS.delay_msec(200)
	browser.disconnect_from_host()
