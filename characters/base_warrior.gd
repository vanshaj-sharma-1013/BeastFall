extends CharacterBody3D
## Shared controller for every beast warrior, used for the player's active warrior and for
## humanoid pack leaders. Set move_direction / wants_sprint, then call the try_* actions.

signal attacked(move: String)
signal hp_changed(hp: float, max_hp: float)
signal knocked_out
## Hook for face rigs. Models with an "expr_<name>" blend shape are driven automatically.
signal expression_changed(expression: String, weight: float)

const GameData := preload("res://systems/game_data.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const BoneValidator := preload("res://characters/bone_validator.gd")
const PlaceholderRig := preload("res://characters/placeholder_rig.gd")

const PLAYBACK := "parameters/locomotion/playback"
const COMBAT_SELECT := "parameters/combat_select/transition_request"
const COMBAT_REQUEST := "parameters/combat/request"
const BREATHING := "parameters/breathing/add_amount"

@export var warrior_id := "raccoon"
@export var level := 1

var move_direction := Vector3.ZERO
var wants_sprint := false
var hp := 1.0
var max_hp := 1.0
var stamina := 0.0
var stats: Dictionary = {}
var category := ""
## Multiplier for AI-controlled warriors.
var speed_scale := 1.0
## Optional func(position: Vector3) -> bool. Keeps the warrior out of water and fog.
var can_stand_at := Callable()
## Optional func(position: Vector3) -> float.
var ground_height := Callable()

var _dodge_left := 0.0
var _dodge_direction := Vector3.ZERO
var _lockout := 0.0
var _combo := 0
var _combo_left := 0.0
var _blink_in := 2.0

@onready var _rig: Node3D = $Rig
@onready var _player: AnimationPlayer = $AnimationPlayer
@onready var _tree: AnimationTree = $AnimationTree


func _ready() -> void:
	setup(warrior_id, level, 1.0)


## Turns this node into the given warrior. Also used to swap squad members in place.
func setup(id: String, warrior_level: int, hp_ratio: float) -> void:
	warrior_id = id
	level = warrior_level
	stats = CombatMath.warrior_stats(id, level)
	category = GameData.warrior(id).category
	max_hp = stats.max_hp
	hp = max_hp * clampf(hp_ratio, 0.0, 1.0)
	stamina = GameData.energy().stamina.max
	_dodge_left = 0.0
	_lockout = 0.0
	_combo = 0
	_load_model()
	hp_changed.emit(hp, max_hp)


func is_dodging() -> bool:
	return _dodge_left > 0.0


func is_ko() -> bool:
	return hp <= 0.0


func hp_ratio() -> float:
	return hp / max_hp


func stamina_ratio() -> float:
	return stamina / float(GameData.energy().stamina.max)


func facing() -> Vector3:
	return _rig.global_basis.z


func socket(socket_name: String) -> BoneAttachment3D:
	return _rig.find_child("Socket_" + socket_name, true, false) as BoneAttachment3D


func try_dodge() -> bool:
	if is_ko() or is_dodging() or not _spend("dodge"):
		return false
	_dodge_left = GameData.combat().movement.dodge_duration_s
	_dodge_direction = move_direction.normalized() if move_direction.length() > 0.1 else facing()
	return true


## Light attacks chain 1-2-3 while pressed inside the combo window.
func try_attack(heavy := false) -> bool:
	if is_ko() or is_dodging() or _lockout > 0.0:
		return false
	if _combo_left <= 0.0:
		_combo = 0
	var move := "atk_heavy" if heavy else "atk_light_%d" % (_combo + 1)
	if not _spend(move):
		return false
	_combo = 0 if heavy else (_combo + 1) % 3
	_lockout = GameData.combat().moves[move].lockout_s
	_combo_left = _lockout + GameData.combat().combo_window_s
	play_combat(move)
	attacked.emit(move)
	return true


## Applies damage. Dodging avoids it entirely. Returns the damage dealt.
func take_damage(amount: float) -> float:
	if is_ko() or is_dodging():
		return 0.0
	hp = maxf(0.0, hp - amount)
	hp_changed.emit(hp, max_hp)
	if is_ko():
		play_combat("ko")
		set_expression("pain", 1.0)
		knocked_out.emit()
	else:
		play_combat("hit_react")
	return amount


func set_hp_ratio(ratio: float) -> void:
	hp = max_hp * clampf(ratio, 0.0, 1.0)
	hp_changed.emit(hp, max_hp)


func play_combat(animation: String) -> void:
	_tree.set(COMBAT_SELECT, animation)
	_tree.set(COMBAT_REQUEST, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func set_expression(expression: String, weight: float) -> void:
	for node in _rig.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var index := mesh.find_blend_shape_by_name("expr_" + expression)
		if index != -1:
			mesh.set_blend_shape_value(index, weight)
	expression_changed.emit(expression, weight)


func face(direction: Vector3, weight := 1.0) -> void:
	if Vector2(direction.x, direction.z).length() > 0.01:
		_rig.rotation.y = lerp_angle(_rig.rotation.y, atan2(direction.x, direction.z), weight)


func snap_to_ground() -> void:
	if ground_height.is_valid():
		global_position.y = ground_height.call(global_position)


func _physics_process(delta: float) -> void:
	_lockout = maxf(0.0, _lockout - delta)
	_combo_left = maxf(0.0, _combo_left - delta)
	_update_blink(delta)
	var movement: Dictionary = GameData.combat().movement
	var state := "idle_loop"
	var step := Vector3.ZERO
	var sprinting := false
	if is_ko():
		pass
	elif is_dodging():
		_dodge_left -= delta
		step = _dodge_direction * float(movement.dodge_speed)
		state = "dodge"
	elif move_direction.length() > 0.1:
		sprinting = wants_sprint and _spend("sprint_per_s", delta)
		step = move_direction.limit_length() * float(movement.sprint_speed if sprinting else movement.run_speed) * speed_scale
		state = "sprint_loop" if sprinting else "run_loop"
	if not sprinting:
		var energy: Dictionary = GameData.energy().stamina
		stamina = minf(energy.max, stamina + energy.regen_per_s * delta)
	face(step, 1.0 - exp(-14.0 * delta))
	_move(step * delta)
	var playback: AnimationNodeStateMachinePlayback = _tree.get(PLAYBACK)
	if playback.get_current_node() != state:
		playback.travel(state)


## Moves along the ground, sliding along anything it may not enter.
func _move(step: Vector3) -> void:
	for candidate: Vector3 in [step, Vector3(step.x, 0, 0), Vector3(0, 0, step.z)]:
		if candidate.is_zero_approx():
			continue
		if not can_stand_at.is_valid() or can_stand_at.call(global_position + candidate):
			global_position += candidate
			break
	snap_to_ground()


func _spend(action: String, scale_by := 1.0) -> bool:
	var cost := CombatMath.stamina_cost(warrior_id, action) * scale_by
	if stamina < cost:
		return false
	stamina -= cost
	return true


func _update_blink(delta: float) -> void:
	var before := _blink_in
	_blink_in -= delta
	if before > 0.0 and _blink_in <= 0.0:
		set_expression("blink", 1.0)
	elif _blink_in <= -0.12:
		set_expression("blink", 0.0)
		_blink_in = randf_range(2.0, 5.5)


func _load_model() -> void:
	_tree.active = false
	for child in _rig.get_children():
		_rig.remove_child(child)
		child.queue_free()
	for library in _player.get_animation_library_list():
		_player.remove_animation_library(library)

	var entry := GameData.warrior(warrior_id)
	var library := AnimationLibrary.new()
	var model: Node3D
	if ResourceLoader.exists(entry.glb_path):
		model = (load(entry.glb_path) as PackedScene).instantiate()
		var source := BoneValidator.find_node_of_type(model, "AnimationPlayer") as AnimationPlayer
		if source != null:
			for animation in source.get_animation_list():
				library.add_animation(animation.get_file(), source.get_animation(animation))
	else:
		model = PlaceholderRig.build(entry)
		library = PlaceholderRig.animations()
	model.name = "Model"
	_rig.add_child(model)

	var skeleton := BoneValidator.find_node_of_type(model, "Skeleton3D") as Skeleton3D
	var check := BoneValidator.validate_skeleton(skeleton)
	for error: String in check.errors:
		push_warning("%s: %s" % [warrior_id, error])
	if skeleton != null:
		for socket_name: String in entry.sockets:
			var attachment := BoneAttachment3D.new()
			attachment.name = "Socket_" + socket_name
			skeleton.add_child(attachment)
			attachment.bone_name = entry.sockets[socket_name]

	for animation in BoneValidator.required_animations(entry.animation_set):
		if not library.has_animation(animation):
			push_warning("%s: missing animation %s" % [warrior_id, animation])
			library.add_animation(animation, Animation.new())
	_player.add_animation_library("", library)
	_player.root_node = _player.get_path_to(model)
	_tree.root_node = _tree.get_path_to(model)
	_tree.active = true
	_tree.set(BREATHING, 1.0)
