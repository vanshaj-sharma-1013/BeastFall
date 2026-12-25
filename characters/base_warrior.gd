extends CharacterBody3D
## Shared controller for every beast warrior, used for the player's active warrior and for
## humanoid pack leaders and summoned pack members. Set move_direction / wants_sprint, then call
## the try_* actions. Attacks use three slots: 1 the animal type's attack, 2 the shared stomp,
## 3 the type's skill (see data/combat_rules.json). Hit points live in the Health child.

## An attack started. `combo` is the hit number for attacks that chain.
signal slot_used(slot: int, attack: Dictionary, combo: int)
signal hp_changed(hp: float, max_hp: float)
signal knocked_out
## Hook for face rigs. Models with an "expr_<name>" blend shape are driven automatically.
signal expression_changed(expression: String, weight: float)

const GameData := preload("res://systems/game_data.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const BoneValidator := preload("res://characters/bone_validator.gd")
const PlaceholderRig := preload("res://characters/placeholder_rig.gd")
const Health := preload("res://systems/health.gd")
const FootPlacement := preload("res://characters/foot_placement.gd")

## Places in the animation tree (made by tools/art/warrior_scene.gd).
const PLAYBACK := "parameters/locomotion/playback"
const GAIT := "parameters/locomotion/ground/gait/blend_position"
const GAIT_RATE := "parameters/locomotion/ground/rate/scale"
const MOVING := "parameters/locomotion/ground/moving/blend_amount"
const IDLE_FROM := "parameters/locomotion/ground/idle_from/seek_request"
const LIFE := "parameters/life/transition_request"
const BREATHING := "parameters/breathing/add_amount"
const GAITS := ["walk_loop", "run_loop", "sprint_loop"]

@export var warrior_id := "raccoon"
@export var level := 1

var move_direction := Vector3.ZERO
var wants_sprint := false
var hp: float:
	get:
		return health.current_hp
	set(value):
		health.current_hp = value
var max_hp: float:
	get:
		return health.max_hp
var stamina := 0.0
var stats: Dictionary = {}
var category := ""
## Multiplier for AI-controlled warriors.
var speed_scale := 1.0
## Optional func(position: Vector3) -> bool. Keeps the warrior out of water and fog.
var can_stand_at := Callable()
## Optional func(position: Vector3) -> float.
var ground_height := Callable()
## Height of the water surface. Deeper water slows the warrior down.
var water_y := -INF
## Fits the feet to slopes. Set before adding the warrior to the scene; the player's own one uses it.
@export var careful_feet := false
## Team used to tell friend from foe: "player" or "wild".
var team := "player"
## The world's combat system, which works out what an attack hits. Without it attacks only animate.
var combat: Node
var health: Node = Health.new()

var _dodge_left := 0.0
var _dodge_direction := Vector3.ZERO
var _lockout := 0.0
var _combo := 0
var _combo_left := 0.0
var _cooldowns: Dictionary = {} # slot -> seconds left
var _forced_velocity := Vector3.ZERO
var _forced_left := 0.0
var _speed_buff := 1.0
var _speed_buff_left := 0.0
var _blink_in := 2.0
## Upward speed while in the air.
var _rise := 0.0
var _airborne := false
var _velocity := Vector3.ZERO
## How fast the feet really travel over the ground, for the walking animation.
var _ground_speed := 0.0
var _moving := 0.0
var _lean := 0.0
var _land_left := 0.0
## Metres covered by one cycle of each gait, for this warrior's legs.
var _strides := [1.5, 3.0, 4.0]
## The combat move being played: seconds until it hits, until it lets go of the legs, and until it ends.
var _hit_in := 0.0
var _legs_busy := 0.0
var _move_left := 0.0
var _move := ""
var _whole_body := false
var _move_scale := 1.0
var _feet: FootPlacement

@onready var _rig: Node3D = $Rig
@onready var _player: AnimationPlayer = $AnimationPlayer
@onready var _tree: AnimationTree = $AnimationTree


func _ready() -> void:
	health.name = "Health"
	health.body = self
	health.can_be_hit = func() -> bool: return not is_dodging()
	add_child(health)
	health.damaged.connect(_on_damaged)
	health.status_added.connect(_on_status_added)
	health.died.connect(_on_died)
	health.knocked.connect(push)
	health.health_changed.connect(func(current: float, most: float) -> void: hp_changed.emit(current, most))
	setup(warrior_id, level, 1.0)


## Turns this node into the given warrior. Also used to swap squad members in place.
func setup(id: String, warrior_level: int, hp_ratio: float) -> void:
	warrior_id = id
	level = warrior_level
	stats = CombatMath.warrior_stats(id, level)
	category = GameData.warrior(id).category
	health.setup(stats.max_hp, stats.defense, stats.attack, category, team)
	health.set_ratio(hp_ratio)
	stamina = GameData.energy().stamina.max
	_dodge_left = 0.0
	_lockout = 0.0
	_combo = 0
	_cooldowns.clear()
	_forced_left = 0.0
	_velocity = Vector3.ZERO
	_move_left = 0.0
	_legs_busy = 0.0
	_load_model()


## Turns this warrior into a summoned helper of `caller` with a share of its health and attack.
func make_summon(caller: Node, hp_share: float, attack_share: float) -> void:
	team = caller.team
	health.setup(caller.max_hp * hp_share, caller.defense, caller.attack * attack_share, category, team)
	health.is_summon = true
	var ghost := StandardMaterial3D.new()
	ghost.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ghost.albedo_color = Color(0.55, 0.75, 1.0, 0.35)
	ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for mesh in _rig.find_children("*", "MeshInstance3D", true, false):
		mesh.material_overlay = ghost


func is_dodging() -> bool:
	return _dodge_left > 0.0


func is_ko() -> bool:
	return health.is_dead()


func is_staggered() -> bool:
	return health.has_status("stagger")


func is_airborne() -> bool:
	return _airborne


func hp_ratio() -> float:
	return health.ratio()


func stamina_ratio() -> float:
	return stamina / float(GameData.energy().stamina.max)


func facing() -> Vector3:
	return _rig.global_basis.z


func socket(socket_name: String) -> BoneAttachment3D:
	return _rig.find_child("Socket_" + socket_name, true, false) as BoneAttachment3D


func try_dodge() -> bool:
	if is_ko() or is_dodging() or _airborne or not _spend("dodge"):
		return false
	_dodge_left = GameData.combat().movement.dodge_duration_s
	_dodge_direction = move_direction.normalized() if move_direction.length() > 0.1 else facing()
	return true


func try_jump() -> bool:
	if is_ko() or is_dodging() or _airborne or not _spend("jump"):
		return false
	var movement: Dictionary = GameData.combat().movement
	_rise = sqrt(2.0 * float(movement.gravity) * float(movement.jump_height_m))
	_airborne = true
	return true


## Uses attack slot 1, 2 or 3. Returns false when it cannot be used right now.
func try_slot(slot: int) -> bool:
	if is_ko() or is_dodging() or is_staggered() or _lockout > 0.0 or cooldown_left(slot) > 0.0:
		return false
	var attack := CombatMath.attack_for(category, slot)
	if attack.is_empty() or (combat != null and not combat.can_use(self, attack)):
		return false
	var cost := CombatMath.attack_stamina(warrior_id, attack)
	if stamina < cost:
		return false
	stamina -= cost
	var combo := 0
	var steps: Array = attack.get("combo_multipliers", [])
	if not steps.is_empty():
		if _combo_left <= 0.0:
			_combo = 0
		combo = _combo
		_combo = (_combo + 1) % steps.size()
	_lockout = float(attack.lockout_s)
	_combo_left = _lockout + float(attack.get("combo_window_s", 0.0))
	_cooldowns[slot] = float(attack.cooldown_s)
	var animation = attack.animation
	play_combat(animation[combo] if animation is Array else animation, float(attack.get("impact_s", attack.get("windup_s", 0.0))))
	_move_scale = float(attack.get("move_scale", 1.0))
	slot_used.emit(slot, attack, combo)
	if combat != null:
		combat.perform(self, attack, combo)
	return true


func cooldown_left(slot: int) -> float:
	return _cooldowns.get(slot, 0.0)


## 0 when ready, 1 just after use.
func cooldown_ratio(slot: int) -> float:
	var full := float(CombatMath.attack_for(category, slot).get("cooldown_s", 0.0))
	return cooldown_left(slot) / full if full > 0.0 else 0.0


## Hurts this warrior. `amount` is the damage before defense. Dodging avoids it entirely.
func take_damage(amount: float, attacker: Node = null, damage_type := "", knockback := Vector3.ZERO) -> float:
	return health.take_damage(amount, attacker, damage_type, knockback)


## Slides the warrior along the ground, e.g. from a knockback.
func push(offset: Vector3) -> void:
	dash(Vector3(offset.x, 0.0, offset.z).normalized(), Vector3(offset.x, 0.0, offset.z).length(), 12.0)


## Moves `distance` metres along `direction` at `speed`. Returns how long it takes.
func dash(direction: Vector3, distance: float, speed: float) -> float:
	if distance <= 0.0 or speed <= 0.0 or direction.length() < 0.01:
		return 0.0
	_forced_velocity = direction.normalized() * speed
	_forced_left = distance / speed
	return _forced_left


func buff_speed(scale: float, seconds: float) -> void:
	_speed_buff = scale
	_speed_buff_left = seconds


## A blow makes the warrior flinch, unless it is busy with an attack or still flinching.
func _on_damaged(_amount: float, _attacker: Node, type: String) -> void:
	if is_ko() or type in ["bleed", "poison"] or _lockout > 0.0:
		return
	if _move != "hit_react" or _move_left < move_length("hit_react") * 0.5:
		play_combat("hit_react")


## Staggering interrupts whatever the warrior was doing for as long as it lasts.
func _on_status_added(status: String, seconds: float) -> void:
	if status == "stagger" and not is_ko():
		play_combat("hit_react", 0.0, move_length("hit_react") / maxf(0.1, seconds))


func _on_died(_attacker: Node) -> void:
	play_combat("ko")
	set_expression("pain", 1.0)
	knocked_out.emit()


func set_hp_ratio(ratio: float) -> void:
	health.set_ratio(ratio)


## Plays a combat move. `hits_in` stretches the wind-up so the blow lands after that many seconds.
## Standing still it uses the whole body. On the move the legs keep running, except for moves that
## need the legs, such as a stomp.
func play_combat(move: String, hits_in := 0.0, rate := 1.0) -> void:
	if move == "ko":
		_tree.set(LIFE, "down")
		return
	var clip := _player.get_animation(move)
	var hit := clip.get_marker_time("impact") if clip.has_marker("impact") else 0.0
	_hit_in = hits_in if hit > 0.0 else 0.0
	if _hit_in > 0.0:
		rate = hit / _hit_in
	_move = move
	_move_left = clip.length / rate if _hit_in <= 0.0 else _hit_in + clip.length - hit
	_move_scale = 1.0
	_legs_busy = maxf(0.0, _hit_in) + float(clip.get_meta("whole")) if clip.has_meta("whole") else 0.0
	_whole_body = _legs_busy > 0.0 or (_ground_speed < 0.5 and not _airborne)
	for layer: String in ["upper", "whole"]:
		_tree.set("parameters/%s_move/transition_request" % layer, move)
		_tree.set("parameters/%s_rate/scale" % layer, rate)
	_tree.set("parameters/upper/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	_tree.set("parameters/whole/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE if _whole_body
			else AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)


## Seconds a move takes at normal speed.
func move_length(move: String) -> float:
	return _player.get_animation(move).length if _player.has_animation(move) else 0.0


func _update_move(delta: float) -> void:
	if _hit_in > 0.0:
		_hit_in -= delta
		if _hit_in <= 0.0: # The blow has landed: the rest plays at normal speed.
			for layer: String in ["upper", "whole"]:
				_tree.set("parameters/%s_rate/scale" % layer, 1.0)
	_legs_busy -= delta
	_move_left -= delta
	if _move_left <= 0.0:
		_whole_body = false
	elif _whole_body and _legs_busy <= 0.0 and (_ground_speed > 1.0 or _airborne) and _forced_left <= 0.0:
		_whole_body = false # Running off: the legs run while the upper body finishes the move.
		_tree.set("parameters/whole/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)
		if _player.get_animation(_move).has_meta("whole"): # A stomp or slam has nothing left to finish.
			_tree.set("parameters/upper/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)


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
	_airborne = false
	_rise = 0.0
	if ground_height.is_valid():
		global_position.y = ground_height.call(global_position)


func _physics_process(delta: float) -> void:
	_lockout = maxf(0.0, _lockout - delta)
	_combo_left = maxf(0.0, _combo_left - delta)
	for slot: int in _cooldowns:
		_cooldowns[slot] = maxf(0.0, _cooldowns[slot] - delta)
	_speed_buff_left -= delta
	if _speed_buff_left <= 0.0:
		_speed_buff = 1.0
	_update_blink(delta)
	_update_move(delta)
	var movement: Dictionary = GameData.combat().movement
	var state := "ground"
	var wanted := Vector3.ZERO # Where the player or the AI wants to go.
	var forced := Vector3.ZERO # Dashes, knockbacks and dodges move the body whatever it wants.
	var sprinting := false
	var push := move_direction.length()
	if is_ko():
		_velocity = Vector3.ZERO
	elif _forced_left > 0.0:
		_forced_left -= delta
		forced = _forced_velocity
	elif is_staggered():
		pass
	elif is_dodging():
		_dodge_left -= delta
		forced = _dodge_direction * float(movement.dodge_speed)
		_velocity = move_direction.normalized() * float(movement.run_speed) if push > 0.1 else Vector3.ZERO
		state = "dodge"
	elif push > 0.1:
		# A light push on the stick walks, a full push runs.
		var walking := push < float(movement.walk_below_stick) and not wants_sprint
		sprinting = wants_sprint and not _airborne and _spend("sprint_per_s", delta)
		var speed: float = movement.sprint_speed if sprinting else (movement.walk_speed if walking else movement.run_speed)
		if water_y - global_position.y > 0.35 and not _airborne:
			speed *= float(movement.wade_speed_scale)
		if _legs_busy > 0.0:
			speed *= _move_scale
		wanted = move_direction.normalized() * speed * speed_scale * _speed_buff * (1.0 - health.status_value("slow"))
	if not sprinting:
		var energy: Dictionary = GameData.energy().stamina
		stamina = minf(energy.max, stamina + energy.regen_per_s * delta)
	var facing_before := _rig.rotation.y
	if _forced_left <= 0.0:
		face(forced if is_dodging() else wanted, 1.0 - exp(-14.0 * delta))
	if forced == Vector3.ZERO:
		_velocity = _velocity.move_toward(wanted, delta * float(movement.acceleration if wanted.length() >= _velocity.length() else movement.braking))
	var before := global_position
	_step(forced * delta if forced != Vector3.ZERO else _velocity * delta)
	if forced == Vector3.ZERO:
		_ground_speed = Vector2(global_position.x - before.x, global_position.z - before.z).length() / delta
	_fall(delta)
	_land_left -= delta
	if _airborne:
		state = "jump" if _rise > 0.0 else "fall_loop"
	elif _land_left > 0.0 and _ground_speed < 1.0 and state == "ground":
		state = "land"
	_animate(delta, wrapf(_rig.rotation.y - facing_before, -PI, PI) / delta)
	var playback: AnimationNodeStateMachinePlayback = _tree.get(PLAYBACK)
	if playback.get_current_node() != state:
		playback.travel(state)


## Matches the legs to the ground: which mix of walk, run and sprint, and how quickly they step.
func _animate(delta: float, turning: float) -> void:
	var movement: Dictionary = GameData.combat().movement
	var walk := float(movement.walk_speed)
	var run := float(movement.run_speed)
	var gait := clampf(inverse_lerp(walk, run, _ground_speed), 0.0, 1.0)
	if _ground_speed > run:
		gait = 1.0 + clampf(inverse_lerp(run, float(movement.sprint_speed), _ground_speed), 0.0, 1.0)
	var below := mini(int(gait), 1)
	var stride: float = lerpf(_strides[below], _strides[below + 1], gait - below)
	_moving = move_toward(_moving, clampf(_ground_speed / walk, 0.0, 1.0), delta * 6.0)
	_tree.set(GAIT, gait)
	_tree.set(GAIT_RATE, _ground_speed / stride)
	_tree.set(MOVING, _moving)
	# Lean into turns, more at speed.
	var most := deg_to_rad(float(movement.turn_lean_deg))
	_lean = lerpf(_lean, clampf(-turning * _ground_speed * 0.012, -most, most), 1.0 - exp(-9.0 * delta))
	_rig.rotation.z = _lean
	if _feet != null:
		_feet.moving = _moving
		_feet.grip = move_toward(_feet.grip, 0.0 if _airborne or is_dodging() or is_ko() else 1.0, delta * 8.0)


## Moves along the ground, sliding along anything it may not enter or climb.
func _step(step: Vector3) -> void:
	for candidate: Vector3 in [step, Vector3(step.x, 0, 0), Vector3(0, 0, step.z)]:
		if candidate.is_zero_approx():
			continue
		var next := global_position + candidate
		if can_stand_at.is_valid() and not can_stand_at.call(next):
			continue
		if not _can_climb(next):
			continue
		global_position.x = next.x
		global_position.z = next.z
		return


## Ground too steep to walk up blocks the way. In the air, only ground above the feet does.
func _can_climb(next: Vector3) -> bool:
	if not ground_height.is_valid():
		return true
	var target: float = ground_height.call(next)
	if _airborne:
		return target <= global_position.y + 0.05
	var run := Vector2(next.x - global_position.x, next.z - global_position.z).length()
	var limit := tan(deg_to_rad(float(GameData.combat().movement.max_climb_deg)))
	return target - global_position.y <= run * limit + 0.02


func _fall(delta: float) -> void:
	if not ground_height.is_valid():
		return
	var floor_y: float = ground_height.call(global_position)
	if not _airborne and floor_y < global_position.y - 0.6:
		_airborne = true # Walked off a ledge.
		_rise = 0.0
	if not _airborne:
		global_position.y = floor_y
		return
	_rise -= float(GameData.combat().movement.gravity) * delta
	global_position.y += _rise * delta
	if global_position.y <= floor_y:
		global_position.y = floor_y
		_airborne = false
		if _rise < -4.0:
			_land_left = move_length("land") * 0.75
		_rise = 0.0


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
	var wanted := BoneValidator.required_animations(entry.animation_set)
	var library: AnimationLibrary
	var model: Node3D
	if ResourceLoader.exists(entry.glb_path):
		model = (load(entry.glb_path) as PackedScene).instantiate()
		library = _model_animations(model, wanted, entry.get("clips", {}))
		_dress(model)
	else:
		model = PlaceholderRig.build(entry)
		library = PlaceholderRig.animations()
	model.name = "Model"
	_rig.add_child(model)

	var skeleton := BoneValidator.find_node_of_type(model, "Skeleton3D") as Skeleton3D
	_feet = null
	if careful_feet and skeleton != null:
		_feet = FootPlacement.new()
		skeleton.add_child(_feet)
		_feet.body = self
		_feet.ground_height = func(at: Vector3) -> float: return ground_height.call(at) if ground_height.is_valid() else global_position.y
		if not _feet.prepare(skeleton):
			_feet.queue_free()
			_feet = null
	var check := BoneValidator.validate_skeleton(skeleton)
	for error: String in check.errors:
		push_warning("%s: %s" % [warrior_id, error])
	if skeleton != null:
		for socket_name: String in entry.sockets:
			var attachment := BoneAttachment3D.new()
			attachment.name = "Socket_" + socket_name
			skeleton.add_child(attachment)
			attachment.bone_name = entry.sockets[socket_name]

	for move: String in GameData.table("roster_manifest").animation_sets[entry.animation_set].combat:
		wanted.append(move + "_upper")
	var missing := wanted.filter(func(animation: String) -> bool: return not library.has_animation(animation))
	if not missing.is_empty():
		library = library.duplicate() # The placeholder library is shared.
	for animation: String in missing:
		if animation == "breathing_add" and skeleton != null:
			library.add_animation(animation, _breathing(model, skeleton))
			continue
		if animation.ends_with("_upper") and library.has_animation(animation.trim_suffix("_upper")):
			library.add_animation(animation, library.get_animation(animation.trim_suffix("_upper")))
			continue
		push_warning("%s: missing animation %s" % [warrior_id, animation])
		library.add_animation(animation, Animation.new())
	_player.add_animation_library("", library)
	_player.root_node = _player.get_path_to(model)
	_tree.root_node = _tree.get_path_to(model)
	var leg := 0.9
	if skeleton != null and skeleton.find_bone("LeftUpperLeg") != -1:
		leg = skeleton.get_bone_global_rest(skeleton.find_bone("LeftUpperLeg")).origin.y
	for i in GAITS.size():
		var clip := library.get_animation(GAITS[i])
		_strides[i] = leg * float(clip.get_meta("stride", [1.9, 4.0, 5.0][i]))
	_tree.active = true
	_tree.set(BREATHING, 1.0)
	_tree.set(LIFE, "up")
	_tree.set(IDLE_FROM, randf() * library.get_animation("idle_loop").length) # So a pack does not sway in step.


## The shared humanoid clips, replaced by any clips the model brings itself. "clips" in the roster
## swaps a move for another one from the library, e.g. {"ko": "ko_female"}.
static func _model_animations(model: Node, wanted: Array[String], swaps: Dictionary) -> AnimationLibrary:
	var library := AnimationLibrary.new()
	var shared_path: String = GameData.table("roster_manifest").rig.get("clip_library", "")
	if ResourceLoader.exists(shared_path):
		var shared := load(shared_path) as AnimationLibrary
		for animation in shared.get_animation_list():
			library.add_animation(animation, shared.get_animation(swaps.get(String(animation), animation)))
	var own := BoneValidator.find_node_of_type(model, "AnimationPlayer") as AnimationPlayer
	if own != null:
		for animation in own.get_animation_list():
			var clip := own.get_animation(animation)
			var clip_name := _clip_name(String(animation).get_file(), clip, wanted)
			for layer: String in [clip_name, clip_name + "_upper"]:
				if library.has_animation(layer):
					library.remove_animation(layer)
			library.add_animation(clip_name, clip)
		own.get_parent().remove_child(own)
		own.queue_free()
	return library


## Godot's importer turns "idle_loop" into a looping clip called "idle". This puts the name back.
static func _clip_name(clip_name: String, clip: Animation, wanted: Array[String]) -> String:
	if clip_name not in wanted and clip.loop_mode != Animation.LOOP_NONE and clip_name + "_loop" in wanted:
		return clip_name + "_loop"
	return clip_name


## Shows vertex colours on models without textures, with a soft rim light.
static func _dress(model: Node) -> void:
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		var mesh := mesh_instance.mesh as ArrayMesh
		if mesh == null:
			continue
		for surface in mesh.get_surface_count():
			var material := mesh_instance.get_active_material(surface) as BaseMaterial3D
			if material == null or material.albedo_texture != null or (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) == 0:
				continue
			var dressed := material.duplicate() as BaseMaterial3D
			dressed.vertex_color_use_as_albedo = true
			dressed.rim_enabled = true
			dressed.rim = 0.35
			dressed.rim_tint = 0.6
			mesh_instance.set_surface_override_material(surface, dressed)


## A slow breath in the chest and neck, made for this skeleton's own rest pose.
static func _breathing(model: Node, skeleton: Skeleton3D) -> Animation:
	var animation := Animation.new()
	animation.length = 3.2
	animation.loop_mode = Animation.LOOP_LINEAR
	var path := String(model.get_path_to(skeleton))
	for bone_tilt: Array in [["Chest", -2.5], ["Neck", 1.8]]:
		var bone := skeleton.find_bone(bone_tilt[0])
		if bone == -1:
			continue
		var rest := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
		var track := animation.add_track(Animation.TYPE_ROTATION_3D)
		animation.track_set_path(track, "%s:%s" % [path, bone_tilt[0]])
		animation.rotation_track_insert_key(track, 0.0, rest)
		animation.rotation_track_insert_key(track, 1.4, rest * Quaternion(Vector3.RIGHT, deg_to_rad(bone_tilt[1])))
		animation.rotation_track_insert_key(track, 3.2, rest)
	return animation
