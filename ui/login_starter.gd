extends Control
## First screen: sign in, choose a name, then pick a starter warrior.

const GameData := preload("res://systems/game_data.gd")
const Onboarding := preload("res://systems/auth_onboarding.gd")
const Messages := preload("res://ui/messages.gd")
const WORLD_SCENE := "res://world/exploration.tscn"
## The test phase adds its own button here. Without the "testing" folder this does nothing.
const TEST_PHASE := "res://testing/test_phase.gd"

var _onboarding := Onboarding.new()

@onready var _login_panel: Control = %LoginPanel
@onready var _login_button: Button = %LoginButton
@onready var _name_panel: Control = %NamePanel
@onready var _name_edit: LineEdit = %NameEdit
@onready var _starter_panel: Control = %StarterPanel
@onready var _region_label: Label = %RegionLabel
@onready var _starter_list: HBoxContainer = %StarterList
@onready var _message: Label = %Message


func _ready() -> void:
	_name_edit.max_length = int(GameData.world().onboarding.name_max_length)
	_login_button.pressed.connect(_on_login)
	%NameButton.pressed.connect(func() -> void: _on_name_submitted(_name_edit.text))
	_name_edit.text_submitted.connect(_on_name_submitted)
	_onboarding.step_changed.connect(_show_step)
	_show_step(Onboarding.Step.LOGIN)
	if ResourceLoader.exists(TEST_PHASE):
		load(TEST_PHASE).add_to(self)


func _on_login() -> void:
	_login_button.disabled = true
	_message.text = "Signing in..."
	var result := await _onboarding.login()
	_login_button.disabled = false
	_message.text = "" if result.ok else Messages.describe(result)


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
	match step:
		Onboarding.Step.NAME:
			_name_edit.grab_focus()
		Onboarding.Step.STARTER:
			_fill_starters()
		Onboarding.Step.COMPLETE:
			get_tree().change_scene_to_file.call_deferred(WORLD_SCENE)


func _fill_starters() -> void:
	var region: String = _onboarding.profile.starter_region
	_region_label.text = "You landed in the %s. Choose your first warrior." % GameData.world().regions[region].display_name
	Messages.clear(_starter_list)
	for id: String in _onboarding.starter_options():
		var entry := GameData.warrior(id)
		var native := "\nNative to this region" if entry.primary_biome == region else "\n"
		var button := Messages.button("%s\n%s%s" % [entry.display_name, String(entry.category).capitalize(), native], _on_starter_chosen.bind(id))
		button.custom_minimum_size = Vector2(200, 130)
		_starter_list.add_child(button)
