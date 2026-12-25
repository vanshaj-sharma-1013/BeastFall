extends RefCounted
## Player-facing text for system error codes, and small UI builders shared by the screens.

const TEXT := {
	"already_claimed": "Already claimed.",
	"already_owned": "You already own this warrior.",
	"already_unlocked": "Region already unlocked.",
	"building_limit": "Upgrade your Home to build more.",
	"building_not_available": "Not available yet.",
	"daily_cap": "Daily limit reached. Come back tomorrow.",
	"daily_xp_cap": "Daily XP potion limit reached.",
	"duplicate_warrior": "A warrior can only be picked once.",
	"empty_squad": "Pick at least one warrior.",
	"full_health": "Already at full health.",
	"max_level": "Fully upgraded.",
	"missing_requirement": "Build your Home first.",
	"name_characters": "That name has characters we can't use.",
	"no_plot": "Claim a plot first.",
	"no_potion": "You have none of those potions.",
	"not_enough_meat": "Not enough meat.",
	"over_max_raid_warriors": "Too many warriors in the raid.",
	"over_player_contribution": "One player is bringing too many warriors.",
	"over_squad_size": "Your squad is full.",
	"party_full": "The party is full.",
	"region_locked": "Unlock this region first.",
	"save_corrupt": "Your save could not be read. It has been left untouched.",
	"under_player_contribution": "Every player must bring a warrior.",
	"warrior_at_player_level": "This warrior can't pass your player level.",
	"warrior_ko": "This warrior is knocked out.",
	"warrior_locked": "You don't own that warrior.",
	"weekly_cap": "Weekly limit reached.",
}


static func describe(result: Dictionary) -> String:
	var code: String = result.get("error", result.get("code", ""))
	match code:
		"cooldown":
			return "Ready in %d s." % result.get("seconds_left", 0)
		"level_too_low":
			return "Reach level %d first." % result.required
		"name_length":
			return "Use %d to %d characters." % [result.min, result.max]
		"not_enough_coins":
			return "You need %d coins." % result.cost
		"not_enough_shards":
			return "%d of %d shards." % [result.have, result.required]
		"over_energy_cap":
			return "Needs %d energy; your cap is %d." % [result.energy, result.cap]
		"under_min_raid_warriors":
			return "%d of %d warriors ready." % [result.count, result.min]
	return TEXT.get(code, code.capitalize())


## Room to leave on the left and right for a phone's camera notch, in screen units. The same on both
## sides, so nothing jumps when the phone is turned around.
static func notch_inset(viewport: Viewport) -> float:
	if not OS.has_feature("mobile"):
		return 0.0
	return notch_width(DisplayServer.window_get_size(), DisplayServer.get_display_safe_area(), viewport.get_visible_rect().size.x)


static func notch_width(window: Vector2i, safe: Rect2i, shown_width: float) -> float:
	if window.x <= 0 or safe.size.x <= 0:
		return 0.0
	return maxi(0, maxi(safe.position.x, window.x - safe.end.x)) * shown_width / window.x


static func clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


static func label(text: String, expand := false) -> Label:
	var node := Label.new()
	node.text = text
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if expand:
		node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return node


static func button(text: String, action: Callable, enabled := true) -> Button:
	var node := Button.new()
	node.text = text
	node.disabled = not enabled
	node.custom_minimum_size = Vector2(96, 48)
	node.pressed.connect(action)
	return node


static func row(container: Node, controls: Array) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	for control: Control in controls:
		box.add_child(control)
	container.add_child(box)
