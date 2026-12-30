extends Control
## Every warrior in the game, each standing on the lobby's platform with its own posture. Pick one from the
## list to see it. A warrior you own can be added to the lobby, or swapped in for one of its five members by
## tapping that slot. The lobby reads the squad again when this screen closes.

signal closed

const GameData := preload("res://systems/game_data.gd")
const SaveManager := preload("res://systems/save_manager.gd")
const SquadEnergy := preload("res://systems/squad_energy.gd")
const ShardUnlock := preload("res://systems/shard_unlock.gd")
const Messages := preload("res://ui/messages.gd")
const HeroStage := preload("res://ui/hero_stage.gd")
const LIST_WIDTH := 360.0
const SLOT_SIZE := Vector2(170, 52)

var _selected := ""
var _status: Label
var _scroll: ScrollContainer
var _list: VBoxContainer
var _slots: VBoxContainer
var _name: Label
var _info: Label
var _add: Button
var _remove: Button
var _unlock: Button
var _message: Label

@onready var _stage: HeroStage = %Stage
@onready var _page: Control = %Page


func _ready() -> void:
	var profile := SaveManager.ensure_current()
	_selected = profile.squad[0] if not profile.squad.is_empty() else str(GameData.warriors()[0].id)
	_page.add_child(_build())
	_refresh()


## The list on the left, the warrior on the platform, and the lobby slots and actions along the bottom.
func _build() -> Control:
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override("separation", 10)
	var header := HBoxContainer.new()
	var title := Messages.label("Warriors", true)
	title.theme_type_variation = &"TitleLabel"
	title.add_theme_font_size_override("font_size", 28)
	header.add_child(title)
	_status = Messages.label("")
	header.add_child(_status)
	var close := Messages.button("Close", closed.emit)
	close.custom_minimum_size = Vector2(120, 48)
	close.icon = Messages.icon("close")
	header.add_child(close)
	column.add_child(header)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var list_panel := PanelContainer.new()
	list_panel.custom_minimum_size = Vector2(LIST_WIDTH, 0)
	list_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	_scroll.add_child(_list)
	list_panel.add_child(_scroll)
	body.add_child(list_panel)
	var room := Control.new() # The warrior stands here, on the lobby's platform.
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(room)
	var slots_panel := PanelContainer.new()
	var slots_column := VBoxContainer.new()
	slots_column.add_theme_constant_override("separation", 8)
	var slots_title := Messages.label("Lobby slots\ntap one to swap")
	slots_title.add_theme_font_size_override("font_size", 14)
	_slots = VBoxContainer.new()
	_slots.add_theme_constant_override("separation", 8)
	slots_column.add_child(slots_title)
	slots_column.add_child(_slots)
	slots_panel.add_child(slots_column)
	body.add_child(slots_panel)
	column.add_child(body)

	var footer := PanelContainer.new() # Low, so the warrior's feet stay in sight.
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 0)
	_name = Messages.label("")
	_name.theme_type_variation = &"TitleLabel"
	_name.add_theme_font_size_override("font_size", 21)
	_info = Messages.label("")
	_info.add_theme_font_size_override("font_size", 14)
	_info.clip_text = true
	words.add_child(_name)
	words.add_child(_info)
	line.add_child(words)
	_message = Messages.label("", true)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_message.size_flags_vertical = Control.SIZE_FILL
	_message.add_theme_font_size_override("font_size", 14)
	_message.add_theme_color_override("font_color", Color(1, 0.8, 0.55, 1))
	line.add_child(_message)
	_add = Messages.button("Add to lobby", _add_selected)
	_remove = Messages.button("Remove", _remove_selected)
	_unlock = Messages.button("Unlock", _unlock_selected)
	for button: Button in [_add, _remove, _unlock]:
		button.custom_minimum_size = Vector2(170, 46)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(button)
	footer.add_child(line)
	column.add_child(footer)
	return column


func _refresh() -> void:
	var profile := SaveManager.current
	var limit := int(GameData.energy().max_squad_size)
	_status.text = "Lobby %d / %d    Energy %d / %d   " % [profile.squad.size(), limit,
		SquadEnergy.total_energy(profile.squad), SquadEnergy.cap_for_level(profile.level)]
	var at := _scroll.scroll_vertical
	Messages.clear(_list)
	var entries := GameData.warriors().filter(_has_body)
	entries.append_array(GameData.warriors().filter(func(entry: Dictionary) -> bool: return not _has_body(entry)))
	for entry: Dictionary in entries:
		_add_row(profile, entry)
	_scroll.set_deferred(&"scroll_vertical", at) # The list stays where the player had it.
	Messages.clear(_slots)
	for place in limit:
		_slots.add_child(_slot_button(profile, place))
	_show_selected(profile)


## Whether the real model is in the game yet. The others are listed last and show a stand-in.
static func _has_body(entry: Dictionary) -> bool:
	return ResourceLoader.exists(entry.glb_path)


func _add_row(profile: Dictionary, entry: Dictionary) -> void:
	var id: String = entry.id
	var owned: bool = profile.owned_warriors.has(id)
	var where := ""
	if id in profile.squad:
		where = "in lobby, slot %d" % (profile.squad.find(id) + 1)
	elif owned:
		where = "owned, level %d" % profile.owned_warriors[id].level
	else:
		where = "locked, %d / %d shards" % [ShardUnlock.unconverted(profile, id), int(entry.shards_required)]
	if not _has_body(entry):
		where = where.get_slice(",", 0) + ", model to come"
	var lines := VBoxContainer.new()
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lines.add_theme_constant_override("separation", 0)
	var title := Messages.label(entry.display_name)
	title.theme_type_variation = &"TitleLabel"
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", Messages.RARITY_COLORS[entry.rarity])
	var text := Messages.label("%s %s\n%s" % [String(entry.rarity).capitalize(), entry.category, where])
	text.add_theme_font_size_override("font_size", 13)
	lines.add_child(title)
	lines.add_child(text)
	var face := Messages.portrait(entry.display_name, id, 48.0)
	if not owned:
		face.modulate = Color(0.55, 0.55, 0.55)
	var show := Messages.button("Show", _select.bind(id))
	show.custom_minimum_size = Vector2(84, 44)
	Messages.card(_list, [face, lines, show], id == _selected)


func _slot_button(profile: Dictionary, place: int) -> Button:
	var text := "%d  Empty" % (place + 1)
	if place < profile.squad.size():
		text = "%d  %s" % [place + 1, GameData.warrior(profile.squad[place]).display_name]
	var slot := Messages.button(text, _put_in_slot.bind(place))
	slot.custom_minimum_size = SLOT_SIZE
	slot.clip_text = true
	if place < profile.squad.size() and profile.squad[place] == _selected:
		slot.add_theme_stylebox_override("normal", get_theme_stylebox("hover_pressed", "Button"))
	return slot


func _select(id: String) -> void:
	_selected = id
	_refresh()


## The warrior on the platform, its name and what it is strong against, and what can be done with it.
func _show_selected(profile: Dictionary) -> void:
	var entry := GameData.warrior(_selected)
	var owned: bool = profile.owned_warriors.has(_selected)
	var level: int = profile.owned_warriors[_selected].level if owned else 1
	_stage.show_warrior(_selected, level)
	_name.text = entry.display_name
	_name.add_theme_color_override("font_color", Messages.RARITY_COLORS[entry.rarity])
	var kind: Dictionary = GameData.combat().categories[entry.category]
	var strong := " and ".join(kind.strong_vs.map(func(name_: String) -> String: return name_.capitalize()))
	var weak := " and ".join(kind.weak_vs.map(func(name_: String) -> String: return name_.capitalize()))
	var state := "Level %d, %d%% health" % [level, roundi(profile.owned_warriors[_selected].hp_ratio * 100.0)] if owned \
			else "Not owned yet: %d / %d shards" % [ShardUnlock.unconverted(profile, _selected), int(entry.shards_required)]
	_info.text = "%s, %d energy\nStrong against %s, weak against %s" % [state, entry.energy_cost, strong, weak]
	var in_lobby: bool = _selected in profile.squad
	_add.visible = owned and not in_lobby
	_message.text = ""
	_remove.visible = in_lobby
	_unlock.visible = not owned
	_unlock.disabled = ShardUnlock.unconverted(profile, _selected) < int(entry.shards_required)
	_unlock.text = "Unlock (%d shards)" % int(entry.shards_required)


func _add_selected() -> void:
	var profile := SaveManager.current
	if profile.squad.size() >= int(GameData.energy().max_squad_size):
		_say("The lobby is full. Tap a slot to swap %s in for one of them." % GameData.warrior(_selected).display_name)
		return
	_apply((profile.squad + [_selected]) as Array, "%s joins the lobby." % GameData.warrior(_selected).display_name)


func _remove_selected() -> void:
	var profile := SaveManager.current
	if profile.squad.size() <= 1:
		_say("Keep at least one warrior in the lobby.")
		return
	var squad: Array = profile.squad.duplicate()
	squad.erase(_selected)
	_apply(squad, "%s leaves the lobby." % GameData.warrior(_selected).display_name)


## Puts the selected warrior in this slot. A warrior in another slot stays where it is.
func _put_in_slot(place: int) -> void:
	var profile := SaveManager.current
	if not profile.owned_warriors.has(_selected):
		_say("Unlock %s first." % GameData.warrior(_selected).display_name)
		return
	var squad: Array = profile.squad.duplicate()
	var at := squad.find(_selected)
	if at == place:
		return
	if at != -1:
		_say("%s is already in slot %d." % [GameData.warrior(_selected).display_name, at + 1])
		return
	var swapped := "" if place >= squad.size() else str(GameData.warrior(squad[place]).display_name)
	if place < squad.size():
		squad[place] = _selected
	else:
		squad.append(_selected)
	var done := "%s takes slot %d." % [GameData.warrior(_selected).display_name, place + 1]
	if not swapped.is_empty():
		done = "%s takes the place of %s." % [GameData.warrior(_selected).display_name, swapped]
	_apply(squad, done)


func _unlock_selected() -> void:
	var profile := SaveManager.current
	var result := ShardUnlock.convert(profile, _selected)
	if result.ok:
		SaveManager.save_current()
	_refresh()
	_say("%s joins your roster!" % GameData.warrior(_selected).display_name if result.ok else Messages.describe(result))


## Keeps the squad only when the energy cap and the size limit still hold. Otherwise says why.
func _apply(squad: Array, done: String) -> void:
	var profile := SaveManager.current
	var check := SquadEnergy.validate_squad(squad, profile.level, profile.owned_warriors)
	if check.ok:
		profile.squad = squad
		SaveManager.save_current()
	else:
		done = Messages.describe(GameData.fail(check.errors[0].code, check.errors[0]))
	_refresh()
	_say(done)


func _say(text: String) -> void:
	_message.text = text
