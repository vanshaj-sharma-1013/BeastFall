extends Control
## Roster overlay: build the squad, turn shards into warriors, and heal between fights.

signal closed

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const SquadEnergy := preload("res://systems/squad_energy.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const EconomyShop := preload("res://systems/economy_shop.gd")
const Messages := preload("res://ui/messages.gd")

## Set by the world while enemies are after the player. Nobody is healed here then, or a fight could be
## paused to heal the whole squad.
var in_fight := false


func _ready() -> void:
	SaveManager.ensure_current()
	%CloseButton.pressed.connect(closed.emit)
	if in_fight:
		%Message.text = Messages.TEXT.in_fight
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
	var info := "%s %s, %d energy" % [String(entry.rarity).capitalize(), entry.category, entry.energy_cost]
	var controls: Array = []
	if profile.owned_warriors.has(id):
		var state: Dictionary = profile.owned_warriors[id]
		info += "\nLevel %d, %d%% health" % [state.level, roundi(state.hp_ratio * 100)]
		var hurt: bool = state.hp_ratio < 1.0
		controls = [
			Messages.button("Feed (%d)" % profile.meat, _heal.bind(id, "meat"), hurt and profile.meat > 0 and not in_fight),
			Messages.button("Potion (%d)" % profile.potions.health, _heal.bind(id, "potion"), hurt and profile.potions.health > 0 and not in_fight),
			Messages.button("XP (%d)" % profile.potions.xp, _use_xp.bind(id), profile.potions.xp > 0),
			Messages.button("Remove" if id in profile.squad else "Add", _toggle.bind(id)),
		]
		for i in 3:
			controls[i].icon = Messages.icon(["eat", "potion", "potion"][i])
			controls[i].add_theme_constant_override("icon_max_width", 22)
	else:
		info += "\n%d / %d shards" % [shards, entry.shards_required]
		controls = [Messages.button("Unlock", _convert.bind(id), shards >= int(entry.shards_required))]
	var face := Messages.portrait(entry.display_name, id, 52.0)
	if not profile.owned_warriors.has(id):
		face.modulate = Color(0.55, 0.55, 0.55)
	Messages.card(%RosterList, [face, _about(entry, info)] + controls, id in profile.squad)


func _about(entry: Dictionary, info: String) -> VBoxContainer:
	var lines := VBoxContainer.new()
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lines.add_theme_constant_override("separation", 0)
	var title := Messages.label(entry.display_name)
	title.theme_type_variation = &"TitleLabel"
	title.add_theme_font_size_override("font_size", 21)
	title.add_theme_color_override("font_color", Messages.RARITY_COLORS[entry.rarity])
	lines.add_child(title)
	var text := Messages.label(info)
	text.add_theme_font_size_override("font_size", 14)
	lines.add_child(text)
	return lines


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
	if in_fight:
		_finish(GameData.fail("in_fight"))
	elif item == "meat":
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
