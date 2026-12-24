extends Control
## Roster overlay: build the squad, turn shards into warriors, and heal between fights.

signal closed

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const SquadEnergy := preload("res://systems/squad_energy.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const EconomyShop := preload("res://systems/economy_shop.gd")
const Messages := preload("res://ui/messages.gd")


func _ready() -> void:
	SaveManager.ensure_current()
	%CloseButton.pressed.connect(closed.emit)
	_refresh()


func _refresh() -> void:
	var profile := SaveManager.current
	%Status.text = "Energy %d / %d    Warriors %d / %d   " % [
		SquadEnergy.total_energy(profile.squad), SquadEnergy.cap_for_level(profile.level),
		profile.squad.size(), int(GameData.energy().max_squad_size)]
	Messages.clear(%RosterList)
	for entry: Dictionary in GameData.warriors():
		_add_row(profile, entry)


func _add_row(profile: Dictionary, entry: Dictionary) -> void:
	var id: String = entry.id
	var shards := ShardUnlock.unconverted(profile, id)
	var info := "%s   %s %s, %d energy" % [entry.display_name, String(entry.rarity).capitalize(), entry.category, entry.energy_cost]
	var controls: Array = []
	if profile.owned_warriors.has(id):
		var state: Dictionary = profile.owned_warriors[id]
		info += "\nLevel %d, %d%% health" % [state.level, roundi(state.hp_ratio * 100)]
		var hurt: bool = state.hp_ratio < 1.0
		controls = [
			Messages.button("Feed (%d)" % profile.meat, _heal.bind(id, "meat"), hurt and profile.meat > 0),
			Messages.button("Potion (%d)" % profile.potions.health, _heal.bind(id, "potion"), hurt and profile.potions.health > 0),
			Messages.button("XP (%d)" % profile.potions.xp, _use_xp.bind(id), profile.potions.xp > 0),
			Messages.button("Remove" if id in profile.squad else "Add", _toggle.bind(id)),
		]
	else:
		info += "\n%d / %d shards" % [shards, entry.shards_required]
		controls = [Messages.button("Unlock", _convert.bind(id), shards >= int(entry.shards_required))]
	Messages.row(%RosterList, [Messages.label(info, true)] + controls)


func _toggle(id: String) -> void:
	var profile := SaveManager.current
	var squad: Array = profile.squad.duplicate()
	if id in squad:
		squad.erase(id)
	else:
		squad.append(id)
	var check := SquadEnergy.validate_squad(squad, profile.level, profile.owned_warriors)
	if check.ok:
		profile.squad = squad
		_finish(GameData.ok())
	else:
		_finish(GameData.fail(check.errors[0].code, check.errors[0]))


func _convert(id: String) -> void:
	_finish(ShardUnlock.convert(SaveManager.current, id), "%s joins your roster!" % GameData.warrior(id).display_name)


func _heal(id: String, item: String) -> void:
	if item == "meat":
		_finish(EconomyShop.feed_warrior(SaveManager.current, id, false, int(Time.get_unix_time_from_system())))
	else:
		_finish(EconomyShop.use_health_potion(SaveManager.current, id))


func _use_xp(id: String) -> void:
	_finish(EconomyShop.use_xp_potion(SaveManager.current, id, int(Time.get_unix_time_from_system())))


func _finish(result: Dictionary, success := "") -> void:
	%Message.text = success if result.ok else Messages.describe(result)
	if result.ok:
		SaveManager.save_current()
	_refresh()
