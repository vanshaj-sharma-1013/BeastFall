extends RefCounted
## Sign-in and first-time setup: login -> name -> region drop -> starter -> complete.

signal step_changed(step: Step)

enum Step { LOGIN, NAME, STARTER, COMPLETE }

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")


## Contract for real backends. Implement sign_in() (it may await a network call) and
## return {"ok": true, "account_id": String} or {"ok": false, "error": String}.
class AuthAdapter:
	extends RefCounted

	func sign_in() -> Dictionary:
		return {"ok": false, "error": "not_implemented"}


## Offline stand-in: a random guest id remembered on this device. It proves nothing
## about who is playing, so replace it before shipping anything competitive.
class GuestAuthAdapter:
	extends AuthAdapter

	var id_path := "user://guest_session.cfg"

	func sign_in() -> Dictionary:
		var config := ConfigFile.new()
		var account_id := ""
		if config.load(id_path) == OK:
			account_id = str(config.get_value("session", "account_id", ""))
		if account_id.is_empty():
			account_id = "guest_" + Crypto.new().generate_random_bytes(12).hex_encode()
			config.set_value("session", "account_id", account_id)
			if config.save(id_path) != OK:
				return {"ok": false, "error": "session_save_failed"}
		return {"ok": true, "account_id": account_id}


var adapter: AuthAdapter
var rng := RandomNumberGenerator.new()
var profile: Dictionary = {}
var step := Step.LOGIN


func _init(auth_adapter: AuthAdapter = null) -> void:
	adapter = auth_adapter if auth_adapter != null else GuestAuthAdapter.new()
	rng.randomize()


func login() -> Dictionary:
	@warning_ignore("redundant_await")
	var session: Dictionary = await adapter.sign_in()
	if not session.get("ok", false):
		return GameData.fail(session.get("error", "sign_in_failed"))
	var account_id: String = session.account_id
	if SaveManager.is_corrupt(account_id):
		# Starting fresh here would overwrite whatever could still be recovered.
		return GameData.fail("save_corrupt")
	profile = SaveManager.load_profile(account_id)
	if profile.is_empty():
		profile = SaveManager.new_profile(account_id)
	SaveManager.current = profile
	if profile.onboarding_complete:
		_go_to(Step.COMPLETE)
	elif profile.display_name.is_empty():
		_go_to(Step.NAME)
	else:
		_drop_into_region()
	return GameData.ok()


func set_display_name(raw_name: String) -> Dictionary:
	if step != Step.NAME:
		return GameData.fail("wrong_step")
	var rules: Dictionary = GameData.world().onboarding
	var clean := raw_name.strip_edges()
	if clean.length() < int(rules.name_min_length) or clean.length() > int(rules.name_max_length):
		return GameData.fail("name_length", {"min": int(rules.name_min_length), "max": int(rules.name_max_length)})
	if RegEx.create_from_string("[\\p{C}<>\\[\\]]").search(clean) != null:
		return GameData.fail("name_characters")
	profile.display_name = clean
	_drop_into_region()
	return SaveManager.save(profile)


func starter_options() -> Array:
	return GameData.world().onboarding.starter_options.get(profile.starter_region, [])


func choose_starter(warrior_id: String) -> Dictionary:
	if step != Step.STARTER:
		return GameData.fail("wrong_step")
	if warrior_id not in starter_options() or GameData.warrior(warrior_id).get("rarity", "") != "common":
		return GameData.fail("invalid_starter")
	ShardUnlock.grant_warrior(profile, warrior_id)
	profile.squad = [warrior_id]
	profile.onboarding_complete = true
	_go_to(Step.COMPLETE)
	return SaveManager.save(profile)


## Rolled once and stored, so restarting the app cannot reroll the region.
func _drop_into_region() -> void:
	if String(profile.starter_region).is_empty():
		var regions: Array = GameData.world().onboarding.starter_regions
		var region: String = regions[rng.randi_range(0, regions.size() - 1)]
		profile.starter_region = region
		profile.current_region = region
		profile.unlocked_regions = [region]
	_go_to(Step.STARTER)


func _go_to(next: Step) -> void:
	step = next
	step_changed.emit(step)
