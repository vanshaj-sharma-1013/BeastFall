extends RefCounted
## Player-facing text for system error codes, and small UI builders shared by the screens.

const LoadingScreen := preload("res://ui/loading_screen.gd")
const AVATARS := "res://ui/avatars/%s.png"
const ICONS := "res://ui/art/icons/%s.svg"
const RARITY_COLORS := {"common": Color("#c9c4b8"), "rare": Color("#7db7ff"), "epic": Color("#cf95ff"), "legendary": Color("#ffc34d")}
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
	"google_not_set_up": "Google login is not ready yet. You can play as a guest.",
	"full_health": "Already at full health.",
	"in_fight": "No healing here in the middle of a fight. Use the Eat button, or get away first.",
	"invite_gone": "That invite is too old. Ask again.",
	"login_cancelled": "Login cancelled.",
	"login_expired": "The login took too long. Please try again.",
	"max_level": "Fully upgraded.",
	"missing_requirement": "Build your Home first.",
	"name_characters": "That name has characters we can't use.",
	"no_plot": "Claim a plot first.",
	"no_potion": "You have none of those potions.",
	"not_enough_meat": "Not enough meat.",
	"offline": "No connection to the server. Check your internet and try again.",
	"over_max_raid_warriors": "Too many warriors in the raid.",
	"over_player_contribution": "One player is bringing too many warriors.",
	"over_squad_size": "Your squad is full.",
	"own_code": "That is your own code. Your friend has another one.",
	"party_full": "The party is full.",
	"region_locked": "Unlock this region first.",
	"rooms_not_set_up": "Playing together is not ready yet.",
	"save_corrupt": "Your save could not be read. It has been left untouched.",
	"server_error": "The server has a problem. Please try again later.",
	"session_expired": "Please log in again.",
	"too_many_requests": "Too many tries. Please wait a minute.",
	"unknown_code": "Nobody has that code. Check it with your friend.",
	"under_player_contribution": "Every player must bring a warrior.",
	"visit_over": "Your friend has not let you in. Ask again.",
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


## Such as "120 m" or "3.4 km".
static func distance(metres: float) -> String:
	return "%d m" % roundi(metres) if metres < 1000.0 else "%.1f km" % (metres / 1000.0)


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


## Goes to another screen, with the loading picture in between. It stays until the new screen has drawn
## its first picture, or the game would look frozen. `note` says where the player is going.
static func open_slow_scene(tree: SceneTree, path: String, note := "") -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	var screen := LoadingScreen.new()
	screen.note = note
	layer.add_child(screen)
	tree.root.add_child(layer)
	await screen.fade_in()
	var scene := await screen.load_scene(path)
	if tree.change_scene_to_packed(scene) == OK:
		await tree.scene_changed
		Engine.time_scale = 1.0 # In case the old screen was left in the middle of a slow-motion hit.
		await tree.process_frame
		await tree.process_frame
	screen.fade_out()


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


## A row on a plate of its own, for lists. Dragging on it scrolls the list.
static func card(container: Node, controls: Array, lit := false) -> PanelContainer:
	var plate := PanelContainer.new()
	plate.theme_type_variation = &"RowPanelLit" if lit else &"RowPanel"
	plate.mouse_filter = Control.MOUSE_FILTER_PASS
	row(plate, controls)
	for control: Control in controls:
		control.mouse_filter = Control.MOUSE_FILTER_PASS
		control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	container.add_child(plate)
	return plate


## One of the drawings in ui/art/icons, or null.
static func icon(icon_name: String) -> Texture2D:
	return load(ICONS % icon_name) if ResourceLoader.exists(ICONS % icon_name) else null


static func picture(texture: Texture2D, side: float) -> TextureRect:
	var node := TextureRect.new()
	node.texture = texture
	node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	node.custom_minimum_size = Vector2(side, side)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return node


## A warrior's face in a gold frame, or its first letter while it has no picture.
static func portrait(warrior_name: String, id: String, side: float) -> PanelContainer:
	var frame := PanelContainer.new()
	frame.theme_type_variation = &"Portrait"
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if ResourceLoader.exists(AVATARS % id):
		frame.add_child(picture(load(AVATARS % id), side))
	else:
		var letter := label(warrior_name.left(1))
		letter.theme_type_variation = &"TitleLabel"
		letter.add_theme_font_size_override("font_size", roundi(side * 0.6))
		letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		letter.custom_minimum_size = Vector2(side, side)
		frame.add_child(letter)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return frame


## A number on the corner of a button, such as invites that wait for an answer. Hidden while it is 0.
static func count_on(button_: Button) -> Label:
	var count := label("")
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color("#b8443a")
	plate.set_corner_radius_all(11)
	count.add_theme_stylebox_override("normal", plate)
	count.add_theme_font_size_override("font_size", 14)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count.custom_minimum_size = Vector2(22, 22)
	count.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	count.hide()
	button_.add_child(count)
	count.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 4)
	return count


static func set_count(count: Label, number: int) -> void:
	count.text = str(number)
	count.visible = number > 0


## A small button with a drawing above its name.
static func menu_button(text: String, icon_name: String, action: Callable) -> Button:
	var node := button(text, action)
	node.icon = icon(icon_name)
	node.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	node.expand_icon = true # Fills the room above the name, or the button would grow taller.
	node.theme_type_variation = &"IconButton"
	node.custom_minimum_size = Vector2(72, 56)
	return node
