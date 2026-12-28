extends Node3D
## A wild animal's body: its model, how it speeds up, turns and leans with the ground, and its
## animations. The walk and run play at the pace the ground passes under the paws.
## The world decides where it goes; the numbers are in data/world_rules.json (wildlife.motion).

## It attacked, flinched, was staggered or died, so other devices can show the same.
signal acted(move: String, seconds: float)

const GameData := preload("res://systems/game_data.gd")
## Walks, runs, attacks and flinches made by tools/art/animal_gaits.gd.
const CLIPS := preload("res://characters/animals/gaits.res")
## Near enough to the goal to stop, in metres.
const ARRIVED_M := 0.3

## Optional func(position: Vector3) -> bool.
var can_stand_at := Callable()
## Optional func(position: Vector3) -> float.
var ground_height := Callable()
## Optional func(position: Vector3) -> Vector3. Moves a place out of trunks and boulders.
var slide := Callable()
var species_id := ""
var size := 1.0

var _species: Dictionary
var _motion: Dictionary
var _model: Node3D
var _anim: AnimationPlayer
var _speed := 0.0
## Seconds the current attack, flinch or stagger still takes. The legs stand still meanwhile.
var _busy := 0.0
var _flinch_wait := 0.0
var _dead := false


## Builds the body. Call before or after adding it to the scene.
func setup(id: String, size_factor := 1.0) -> void:
	species_id = id
	size = size_factor
	_species = GameData.world().wildlife.species[id]
	_motion = GameData.world().wildlife.motion
	if not ResourceLoader.exists(_species.model):
		_model = _stand_in()
		add_child(_model)
		return
	_model = (load(_species.model) as PackedScene).instantiate()
	_model.name = "Model"
	_model.position.y = _height()
	_model.scale = Vector3.ONE * size
	add_child(_model)
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return
	_anim = players[0]
	_anim.add_animation_library("wild", CLIPS)
	for looping: String in ["idle", "walk", "run"]:
		if _anim.has_animation(looping):
			_anim.get_animation(looping).loop_mode = Animation.LOOP_LINEAR
	_anim.play("idle")
	_anim.seek(randf() * _anim.current_animation_length) # So a group does not breathe in step.


func is_busy() -> bool:
	return _busy > 0.0 or _dead


## How fast it strolls when nothing is wrong: the pace at which its walk looks natural.
func stroll_speed() -> float:
	var walk := "%s_walk" % species_id
	var most := float(_species.speed) * 0.35
	if not CLIPS.has_animation(walk):
		return most
	return minf(most, float(CLIPS.get_animation(walk).get_meta("natural_mps")) * size * float(_motion.stroll_pace))


## Heads for `goal` (an offset from here), turning and speeding up gradually, and slowing down just
## before it. Vector3.ZERO stops. Call every physics tick.
func move(goal: Vector3, speed: float, delta: float) -> void:
	_busy -= delta
	_flinch_wait -= delta
	if _dead:
		return
	goal.y = 0.0
	var pull := float(_motion.acceleration)
	var wanted := 0.0
	if goal.length() > ARRIVED_M and _busy <= 0.0:
		var off_course := absf(angle_difference(rotation.y, atan2(goal.x, goal.z)))
		face(goal, delta)
		# Slows down for sharp turns and just before arriving.
		wanted = minf(speed * clampf(cos(off_course), 0.15, 1.0), sqrt(1.6 * pull * goal.length()))
	_speed = move_toward(_speed, wanted, pull * delta)
	if _speed > 0.01:
		var next := _past_obstacles(global_position + global_basis.z * _speed * delta)
		if can_stand_at.is_valid() and not can_stand_at.call(next):
			_speed = 0.0
			next = _past_obstacles(global_position + goal.normalized() * speed * 0.3 * delta) # Works its way around.
		if not can_stand_at.is_valid() or can_stand_at.call(next):
			global_position = next
	if ground_height.is_valid():
		global_position.y = ground_height.call(global_position)
	_lean(delta)
	_step_in_time()


func _past_obstacles(next: Vector3) -> Vector3:
	return slide.call(next) if slide.is_valid() else next


func face(direction: Vector3, delta: float) -> void:
	if _dead or Vector2(direction.x, direction.z).length() < 0.01:
		return
	rotation.y = lerp_angle(rotation.y, atan2(direction.x, direction.z), 1.0 - exp(-float(_motion.turn_rate) * delta))


## Plays the attack. Returns the seconds until it lands.
func attack() -> float:
	var clip := _play_once("attack")
	if clip == null:
		return 0.0
	_busy = clip.length * 0.9
	acted.emit("attack", 0.0)
	return clip.get_marker_time("impact") if clip.has_marker("impact") else 0.0


## A small recoil, unless the animal is attacking or flinched a moment ago.
func flinch() -> void:
	if is_busy() or _flinch_wait > 0.0:
		return
	_flinch_wait = float(_motion.flinch_every_s)
	acted.emit("flinch", 0.0)
	if _play_once("hit") != null:
		_busy = minf(0.35, _anim.current_animation_length)


## Staggered: whatever it was doing stops for `seconds`.
func stagger(seconds: float) -> void:
	if not _dead:
		_play_once("hit")
		_busy = seconds
		acted.emit("stagger", seconds)


## Falls down, lies there for a moment, sinks into the ground and is gone.
func die() -> void:
	_dead = true
	acted.emit("die", 0.0)
	var lies := float(_motion.corpse_s)
	var clip := _play_once("death")
	if clip != null:
		_anim.speed_scale = maxf(1.0, clip.length / float(_motion.death_s))
	var gone := create_tween()
	if _model.position.y > 0.0:
		gone.tween_property(_model, "position:y", 0.0, 0.45).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	gone.tween_interval(lies)
	gone.tween_property(_model, "position:y", -0.6 * size, 0.8).set_ease(Tween.EASE_IN)
	gone.tween_callback(queue_free)


## Puts an animal that a friend's phone moves where it is now. Call it every physics frame.
func mirror(at: Vector3, turned: float) -> void:
	var delta := get_physics_process_delta_time()
	_busy -= delta
	_flinch_wait -= delta
	if _dead:
		return
	var moved := minf(Vector2(at.x - global_position.x, at.z - global_position.z).length() / delta, float(_species.speed) * 1.5)
	_speed = lerpf(_speed, moved, 1.0 - exp(-12.0 * delta))
	global_position = at
	rotation.y = turned
	_lean(delta)
	_step_in_time()


## Does what the same animal did on the server.
func act(move: String, seconds: float) -> void:
	match move:
		"attack": attack()
		"flinch": flinch()
		"stagger": stagger(seconds)
		"die": die()


## The species' own version of a clip where there is one, otherwise the model's.
func _clip(animation: String) -> String:
	var own := "wild/%s_%s" % [species_id, animation]
	return own if _anim.has_animation(own) else (animation if _anim.has_animation(animation) else "")


func _play_once(animation: String) -> Animation:
	var clip := _clip(animation) if _anim != null else ""
	if clip.is_empty():
		return null
	_anim.speed_scale = 1.0
	_anim.play(clip, 0.1)
	_anim.seek(0.0)
	return _anim.get_animation(clip)


## Stands, walks or runs, at the pace that keeps the paws from sliding.
func _step_in_time() -> void:
	if _anim == null or _busy > 0.0:
		return
	var full := float(_species.speed)
	var gait := "idle" if _speed < 0.2 else ("run" if _speed > full * 0.5 else "walk")
	var clip := _clip(gait)
	if clip.is_empty():
		return
	var animation := _anim.get_animation(clip)
	var rate := 1.0
	if gait != "idle" and animation.has_meta("natural_mps"):
		rate = minf(_speed / (float(animation.get_meta("natural_mps")) * size), animation.length * float(_motion.max_steps_per_s))
	_anim.speed_scale = rate
	if _anim.current_animation != clip:
		_anim.play(clip, 0.22)


## Tilts the body to match the ground under its paws. Animals that fly stay level.
func _lean(delta: float) -> void:
	if _height() > 0.0 or not ground_height.is_valid():
		return
	var length := float(_species.length_m) * size
	var ahead := global_basis.z * length * 0.35
	var side := global_basis.x * length * 0.15
	var nose_up: float = ground_height.call(global_position + ahead) - ground_height.call(global_position - ahead)
	var side_up: float = ground_height.call(global_position + side) - ground_height.call(global_position - side)
	var share := float(_motion.slope_tilt)
	var ease := 1.0 - exp(-10.0 * delta)
	_model.rotation.x = lerp_angle(_model.rotation.x, -atan2(nose_up, length * 0.7) * share, ease)
	_model.rotation.z = lerp_angle(_model.rotation.z, atan2(side_up, length * 0.3) * share, ease)


func _height() -> float:
	return float(_species.get("fly_height_m", 0.0))


## Simple blocks for a species whose model is missing.
func _stand_in() -> Node3D:
	var body := Node3D.new()
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.from_hsv(fposmod(hash(_species.display_name) * 0.0001, 0.12), 0.35, 0.5)
	for part: Array in [[Vector3(0.45, 0.45, 1.0), Vector3(0, 0.62, 0)], [Vector3(0.3, 0.3, 0.42), Vector3(0, 0.88, 0.62)],
			[Vector3(0.36, 0.42, 0.14), Vector3(0, 0.21, 0.36)], [Vector3(0.36, 0.42, 0.14), Vector3(0, 0.21, -0.36)]]:
		var box := BoxMesh.new()
		box.size = part[0]
		box.material = material
		var mesh := MeshInstance3D.new()
		mesh.mesh = box
		mesh.position = part[1]
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(mesh)
	return body
