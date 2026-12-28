extends RefCounted
## Who is signed in on this device, talking to the server (see server/), and keeping the save on this
## device and the one in the cloud the same. The game always plays from the file on the device, so it
## goes on without internet, and the cloud catches up later.

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const Onboarding := preload("res://systems/auth_onboarding.gd")
const Finder := preload("res://online/finder.gd")
const LoginRelay := preload("res://online/login_relay.gd")
const GOOGLE_WAIT_S := 300.0

static var account_id := ""
static var is_google := false
## The server answered at the last sign-in. Without it the game is played alone.
static var online := false
## Something to tell the player on the login screen, such as why they are back there.
static var notice := ""

static var _token := ""
static var _api := ""
static var _config: ConfigFile
static var _pushing := false
static var _google_cancelled := false


static func config_path() -> String:
	return SaveManager.home().path_join("online_session.cfg")


static func restore() -> void:
	_config = ConfigFile.new()
	_config.load(config_path()) # A missing file just means nobody has signed in yet.
	_token = _config.get_value("session", "token", "")
	account_id = _config.get_value("session", "account_id", "")
	is_google = _config.get_value("session", "google", false)
	online = false


static func has_session() -> bool:
	return not _token.is_empty()


## Signs in, brings the newest save to this device and says whose it is.
static func sign_in_and_sync(tree: SceneTree) -> Dictionary:
	if _config == null:
		restore()
	online = false
	await find_server(tree)
	var result := GameData.ok()
	if not has_session():
		result = await _guest_sign_in(tree)
	if result.ok:
		result = await _pull(tree)
	if result.get("error", "") == "session_expired":
		var was_google := is_google
		_forget()
		if was_google:
			return result # Only the player can sign in to Google again.
		result = await _guest_sign_in(tree)
		if result.ok:
			result = await _pull(tree)
	online = result.ok
	if online:
		return GameData.ok({"account_id": account_id})
	# No server: play on with what is on this device.
	if not account_id.is_empty():
		var known := FileAccess.file_exists(SaveManager.path_for(account_id))
		return GameData.ok({"account_id": account_id}) if known else GameData.fail("offline")
	return _guest().sign_in()


## A test app on a phone looks for the PC every time, because its address in the Wi-Fi can change.
static func find_server(tree: SceneTree) -> void:
	_api = str(GameData.table("online_rules").api_url)
	for argument in OS.get_cmdline_user_args(): # "npm run play2" names the server on this PC.
		if OS.is_debug_build() and argument.begins_with("--api="):
			_api = argument.trim_prefix("--api=")
	if OS.has_feature("mobile") and OS.is_debug_build() and "127.0.0.1" in _api:
		var found := await Finder.find(tree)
		if not found.is_empty():
			_api = found


## Opens Google's login in the browser and waits for the player to come back. `show_code` gets the
## number that the web page must show too. A guest who does this for the first time keeps their progress.
static func google_sign_in(tree: SceneTree, show_code: Callable) -> Dictionary:
	_google_cancelled = false
	await find_server(tree)
	if not has_session() and FileAccess.file_exists(_guest().id_path):
		var guest := await sign_in_and_sync(tree)
		if not guest.ok:
			return guest
	var start := await request(tree, HTTPClient.METHOD_POST, "/auth/google/start", "{}")
	if not start.ok:
		return start
	show_code.call(start.code)
	var relay := LoginRelay.new()
	relay.start(_api)
	OS.shell_open(start.url)
	var result := await _wait_for_google(tree, start.login_id)
	relay.stop()
	return result


static func _wait_for_google(tree: SceneTree, login_id: String) -> Dictionary:
	var until := Time.get_ticks_msec() + GOOGLE_WAIT_S * 1000.0
	while Time.get_ticks_msec() < until:
		await tree.create_timer(2.0).timeout
		if _google_cancelled:
			return GameData.fail("login_cancelled")
		var answer := await request(tree, HTTPClient.METHOD_POST, "/auth/google/poll", JSON.stringify({"login_id": login_id}))
		if answer.ok and answer.done:
			_remember_session(answer, true)
			if answer.linked: # That guest is a Google player now. The next guest here starts afresh.
				DirAccess.remove_absolute(_guest().id_path)
			return GameData.ok()
		if not answer.ok and answer.error not in ["offline", "too_many_requests"]:
			return answer
	return GameData.fail("login_expired")


static func cancel_google() -> void:
	_google_cancelled = true


static func sign_out(tree: SceneTree) -> void:
	await push(tree)
	await request(tree, HTTPClient.METHOD_POST, "/auth/logout", "{}")
	_forget()


## Sends the save on this device to the cloud, if it has changed since the last time.
static func push(tree: SceneTree) -> Dictionary:
	var path := SaveManager.path_for(account_id)
	var text := FileAccess.get_file_as_string(path)
	var mark := text.md5_text()
	if not has_session() or _pushing or text.is_empty() or mark == _config.get_value(account_id, "mark", ""):
		return GameData.ok()
	_pushing = true
	var owner := account_id
	var body := "{\"base\":%d,\"profile\":%s}" % [_config.get_value(owner, "revision", 0), text]
	var answer := await request(tree, HTTPClient.METHOD_PUT, "/profile", body)
	_pushing = false
	if answer.ok:
		_remember_sync(owner, int(answer.revision), mark)
	return answer


## Returns the server's answer with "ok", or {"ok": false, "error": code}. No answer at all is "offline".
static func request(tree: SceneTree, method: HTTPClient.Method, path: String, body := "") -> Dictionary:
	var rules := GameData.table("online_rules")
	var http := HTTPRequest.new()
	http.timeout = float(rules.request_timeout_s)
	http.max_redirects = 0
	tree.root.add_child(http)
	var headers := PackedStringArray()
	if not body.is_empty():
		headers.append("Content-Type: application/json")
	if has_session():
		headers.append("Authorization: Bearer " + _token)
	if _api.is_empty():
		_api = str(rules.api_url)
	var error := http.request(_api + path, headers, method, body)
	if error != OK:
		http.queue_free()
		return GameData.fail("offline")
	var answer: Array = await http.request_completed
	http.queue_free()
	if answer[0] != HTTPRequest.RESULT_SUCCESS:
		return GameData.fail("offline")
	var json := JSON.new()
	if json.parse((answer[3] as PackedByteArray).get_string_from_utf8()) != OK or not json.data is Dictionary:
		return GameData.fail("server_error")
	if answer[1] != 200:
		return GameData.fail(str(json.data.get("error", "server_error")))
	return GameData.ok(json.data)


static func _guest() -> Onboarding.GuestAuthAdapter:
	var guest := Onboarding.GuestAuthAdapter.new()
	guest.id_path = SaveManager.home().path_join("guest_session.cfg")
	return guest


static func _guest_sign_in(tree: SceneTree) -> Dictionary:
	var guest := _guest().sign_in()
	if not guest.ok:
		return guest
	var answer := await request(tree, HTTPClient.METHOD_POST, "/auth/guest", JSON.stringify({"key": guest.account_id}))
	if answer.ok:
		_remember_session(answer, false)
	return answer


## Gets the save from the cloud, unless this device has newer progress that was not sent yet.
static func _pull(tree: SceneTree) -> Dictionary:
	var answer := await request(tree, HTTPClient.METHOD_GET, "/profile")
	if not answer.ok:
		return answer
	var path := SaveManager.path_for(account_id)
	var mine := SaveManager.load_profile(account_id)
	var revision := int(answer.revision)
	if not answer.profile is Dictionary:
		if mine.is_empty() and not is_google:
			# The first time online: take along what this guest did before.
			var guest := SaveManager.load_profile(_guest().sign_in().account_id)
			if not guest.is_empty():
				guest.account_id = account_id
				return SaveManager.save(guest)
		return GameData.ok()
	var changed: bool = not mine.is_empty() and FileAccess.get_file_as_string(path).md5_text() != _config.get_value(account_id, "mark", "")
	if changed and (answer.get("mine", false) or revision == int(_config.get_value(account_id, "revision", -1))):
		_remember_sync(account_id, revision, "")
		return GameData.ok()
	var cloud := SaveManager.from_json(answer.profile, account_id)
	var saved := SaveManager.save(cloud)
	if saved.ok:
		_remember_sync(account_id, revision, FileAccess.get_file_as_string(path).md5_text())
	return saved


static func _remember_session(answer: Dictionary, google: bool) -> void:
	_token = answer.token
	account_id = answer.account_id
	is_google = google
	_config.set_value("session", "token", _token)
	_config.set_value("session", "account_id", account_id)
	_config.set_value("session", "google", google)
	_config.save(config_path())


static func _forget() -> void:
	_token = ""
	account_id = ""
	is_google = false
	online = false
	if _config.has_section("session"):
		_config.erase_section("session")
	_config.save(config_path())


## `mark` is the fingerprint of the file as the cloud has it.
static func _remember_sync(id: String, revision: int, mark: String) -> void:
	_config.set_value(id, "revision", revision)
	_config.set_value(id, "mark", mark)
	_config.save(config_path())
