extends Control
## First screen: sign in, choose a name, then pick a starter warrior. The lobby comes next.

const GameData := preload("res://systems/game_data.gd")
const Onboarding := preload("res://systems/auth_onboarding.gd")
const Session := preload("res://online/session.gd")
const CloudAuth := preload("res://online/cloud_auth.gd")
const Messages := preload("res://ui/messages.gd")
const LOBBY_SCENE := "res://ui/lobby.tscn"
## The test phase adds its own button here. Without the "testing" folder this does nothing.
const TEST_PHASE := "res://testing/test_phase.gd"

var _onboarding: Onboarding
var _waiting_for_google := false

@onready var _login_panel: Control = %LoginPanel
@onready var _login_button: Button = %LoginButton
@onready var _google_button: Button = %GoogleButton
@onready var _sign_out_button: Button = %SignOutButton
@onready var _name_panel: Control = %NamePanel
@onready var _name_edit: LineEdit = %NameEdit
@onready var _starter_panel: Control = %StarterPanel
@onready var _region_label: Label = %RegionLabel
@onready var _title: Control = %Title
@onready var _starter_list: HBoxContainer = %StarterList
@onready var _message: Label = %Message


func _ready() -> void:
	var notch := Messages.notch_inset(get_viewport())
	$Center.offset_left = notch
	$Center.offset_right = -notch
	Session.restore()
	_onboarding = Onboarding.new(CloudAuth.new(get_tree()))
	_name_edit.max_length = int(GameData.world().onboarding.name_max_length)
	_login_button.pressed.connect(_on_login)
	_google_button.pressed.connect(_on_google)
	_sign_out_button.pressed.connect(_on_sign_out)
	%NameButton.pressed.connect(func() -> void: _on_name_submitted(_name_edit.text))
	_name_edit.text_submitted.connect(_on_name_submitted)
	_onboarding.step_changed.connect(_show_step)
	_show_step(Onboarding.Step.LOGIN)
	_show_account()
	_message.text = Session.notice
	Session.notice = ""
	if ResourceLoader.exists(TEST_PHASE):
		load(TEST_PHASE).add_to(self)


func _on_login() -> void:
	_set_busy(true)
	_message.text = "Signing in..."
	var result := await _onboarding.login()
	_set_busy(false)
	_show_account()
	_message.text = "" if result.ok else Messages.describe(result)


## Google's page opens in the browser. Meanwhile the same button cancels.
func _on_google() -> void:
	if _waiting_for_google:
		Session.cancel_google()
		return
	_set_busy(true)
	_message.text = "Connecting..."
	var result := await Session.google_sign_in(get_tree(), func(code: String) -> void:
		_message.text = "Log in with your browser. Your number is %s." % code
		_waiting_for_google = true
		_google_button.text = "Cancel"
		_google_button.disabled = false)
	_waiting_for_google = false
	_google_button.text = "Continue with Google"
	_set_busy(false)
	_show_account()
	if result.ok:
		_on_login()
	else:
		_message.text = Messages.describe(result)


func _on_sign_out() -> void:
	_set_busy(true)
	await Session.sign_out(get_tree())
	_set_busy(false)
	_show_account()


func _set_busy(busy: bool) -> void:
	for button: Button in [_login_button, _google_button, _sign_out_button]:
		button.disabled = busy


func _show_account() -> void:
	_login_button.text = "Play" if Session.is_google else "Play as guest"
	_google_button.visible = not Session.is_google
	_sign_out_button.visible = Session.is_google


func _on_name_submitted(text: String) -> void:
	var result := _onboarding.set_display_name(text)
	_message.text = "" if result.ok else Messages.describe(result)


func _on_starter_chosen(warrior_id: String) -> void:
	var result := _onboarding.choose_starter(warrior_id)
	if not result.ok:
		_message.text = Messages.describe(result)


func _show_step(step: Onboarding.Step) -> void:
	_login_panel.visible = step == Onboarding.Step.LOGIN
	_name_panel.visible = step == Onboarding.Step.NAME
	_starter_panel.visible = step == Onboarding.Step.STARTER
	_title.visible = step != Onboarding.Step.STARTER # The warriors need the room.
	match step:
		Onboarding.Step.NAME:
			_name_edit.grab_focus()
		Onboarding.Step.STARTER:
			_fill_starters()
		Onboarding.Step.COMPLETE:
			Messages.open_slow_scene(get_tree(), LOBBY_SCENE)


func _fill_starters() -> void:
	var region: String = _onboarding.profile.starter_region
	_region_label.text = "You landed in the %s. Choose your first warrior." % GameData.world().regions[region].display_name
	Messages.clear(_starter_list)
	for id: String in _onboarding.starter_options():
		var entry := GameData.warrior(id)
		_starter_list.add_child(_starter_card(entry, entry.primary_biome == region))


func _starter_card(entry: Dictionary, native: bool) -> Button:
	var card := Messages.button("", _on_starter_chosen.bind(entry.id))
	card.name = entry.id
	card.custom_minimum_size = Vector2(206, 252)
	var lines := VBoxContainer.new()
	lines.alignment = BoxContainer.ALIGNMENT_CENTER
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
	var face := Messages.portrait(entry.display_name, entry.id, 112.0)
	face.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	lines.add_child(face)
	var title := Messages.label(entry.display_name)
	title.theme_type_variation = &"TitleLabel"
	title.add_theme_font_size_override("font_size", 26)
	var native_line := Messages.label("Native to this region" if native else "")
	native_line.add_theme_font_size_override("font_size", 14)
	native_line.add_theme_color_override("font_color", Color("#ace094"))
	for line: Label in [title, Messages.label(String(entry.category).capitalize()), native_line]:
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lines.add_child(line)
	card.add_child(lines)
	return card
