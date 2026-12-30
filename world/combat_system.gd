extends Node3D
## Carries out attacks for every fighter. It measures who an attack hits (arcs, cones, circles and
## lines), flies projectiles, runs poison pools, fissure spikes, the whirlwind and summoned pack
## members, and shows simple effects. Every hit goes through Health.take_damage().
## Plain geometry is used instead of physics shapes because it is much cheaper on phones.
## Attack numbers live in data/combat_rules.json.

signal hit_landed(target: Node, amount: float, attacker: Node)

const GameData := preload("res://systems/game_data.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const WARRIOR_SCENE := preload("res://characters/base_warrior.tscn")
const HP_BAR_SHADER := preload("res://world/hp_bar.gdshader")
## Skills that turn to the nearest enemy in reach first. Without one they still go off: the executioner
## lunges straight ahead, the spit and the feathers fly forward.
const LOCK_ON := ["executioner", "piercing_spit", "homing"]
## How far the executioner bites after it lunged ahead without a target.
const LUNGE_STRIKE_M := 1.8
## How wide a body counts as, so the edge of an attack still catches it.
const BODY_RADIUS := 0.45
const COLORS := {
	"fang": Color(1.0, 0.35, 0.3), "claw": Color(1.0, 0.85, 0.45), "venom": Color(0.45, 1.0, 0.3),
	"horn": Color(0.95, 0.6, 0.3), "wing": Color(0.85, 0.95, 1.0), "pack": Color(0.65, 0.75, 1.0), "": Color(1.0, 0.92, 0.75),
}

## Optional func(position: Vector3) -> bool and func(position: Vector3) -> float, from the world.
var can_stand_at := Callable()
var ground_height := Callable()
## Why the last can_use() said no, for a message on screen.
var last_refusal := ""

var _projectiles: Array[Dictionary] = []
var _pools: Array[Dictionary] = []
var _fissures: Array[Dictionary] = []
var _whirls: Array[Dictionary] = []
var _summons: Array[Dictionary] = []
var _effects: Array[Dictionary] = []
var _shoves: Array[Dictionary] = []


# --- Targets -------------------------------------------------------------------------------------

func enemies_of(me: Node) -> Array:
	var found := []
	for health in get_tree().get_nodes_in_group(&"health"):
		if not health.is_dead() and health.body != null and health.is_enemy_of(me) and is_instance_valid(health.body) \
				and health.body.get_world_3d() == get_world_3d():
			found.append(health)
	return found


## Nearest enemy in reach, preferring one in front.
func find_target(me: Node, reach: float, facing: Vector3) -> Node:
	var best: Node = null
	var best_score := INF
	var cone := cos(deg_to_rad(float(GameData.combat().damage.lock_on_cone_deg)) * 0.5)
	for enemy in enemies_of(me):
		var offset: Vector3 = enemy.position() - me.position()
		offset.y = 0.0
		var distance := offset.length()
		if distance > reach + enemy.half_width(offset):
			continue
		var score := distance + (0.0 if distance < 0.5 or facing.dot(offset / distance) >= cone else reach)
		if score < best_score:
			best = enemy
			best_score = score
	return best


## Whether an attack can start now. Only the pack has a size limit: skills always go off, see LOCK_ON.
func can_use(warrior: Node3D, attack: Dictionary) -> bool:
	last_refusal = ""
	if attack.get("kind", "") == "summon" and _summons_of(warrior).size() >= int(attack.max_summons):
		last_refusal = "Your pack is already here"
	return last_refusal.is_empty()


# --- Attacks -------------------------------------------------------------------------------------

## Runs an attack the warrior has already paid for. `combo` picks the hit in a combo.
func perform(warrior: Node3D, attack: Dictionary, combo := 0) -> void:
	var me: Node = warrior.health
	var target: Node = null
	if attack.kind in LOCK_ON:
		target = find_target(me, float(attack.range_m), warrior.facing())
		if target != null:
			warrior.face(target.position() - warrior.global_position)
	if float(attack.get("windup_s", 0.0)) > 0.0:
		await get_tree().create_timer(float(attack.windup_s), false, true).timeout
	if not is_instance_valid(warrior) or warrior.is_ko() or me.has_status("stagger"):
		return
	if not is_instance_valid(target): # Died and went away during the windup: carry on without it.
		target = null
	var origin := warrior.global_position
	var facing: Vector3 = warrior.facing()
	# Settled now, because somebody else may be swapped in before a shot lands.
	attack = attack.merged({"by_attack": me.attack, "by_category": me.category})
	match attack.kind:
		"melee":
			_melee(warrior, attack)
		"arc", "cone":
			sweep(me, origin, facing, attack, combo_multiplier(attack, combo), float(attack.arc_deg))
		"radial":
			sweep(me, origin, facing, attack, float(attack.multiplier), 360.0)
		"dash":
			_dash(warrior, attack)
		"projectile":
			_shoot(me, origin, facing, attack, null)
		"executioner":
			_execute(warrior, attack, target)
		"whirlwind":
			_whirls.append({"warrior": warrior, "attack": attack, "left": float(attack.duration_s), "wait": 0.0, "spin": 0.0})
			warrior.buff_speed(float(attack.move_speed_scale), float(attack.duration_s))
		"piercing_spit":
			_shoot(me, origin, facing if target == null else _toward(origin, target), attack, target)
		"fissure":
			_fissures.append({"me": me, "attack": attack, "origin": origin, "dir": facing, "front": 0.0, "spikes": 0.0, "hit": []})
		"homing":
			_feathers(me, origin, facing, attack, target)
		"summon":
			_summon(warrior, attack)


## Repeats an attack that was started on another phone, by the body that shows that warrior here.
func copy(warrior: Node3D, slot: int, move: String) -> void:
	var attack := CombatMath.attack_for(warrior.category, slot)
	if not attack.is_empty():
		perform(warrior, attack, maxi(0, attack.animation.find(move)) if attack.animation is Array else 0)


static func combo_multiplier(attack: Dictionary, combo: int) -> float:
	var steps: Array = attack.get("combo_multipliers", [])
	return float(steps[combo % steps.size()]) if not steps.is_empty() else float(attack.multiplier)


## Hits everyone in a slice of circle around `origin`. Returns how many were hit.
func sweep(me: Node, origin: Vector3, facing: Vector3, attack: Dictionary, multiplier: float, arc_deg: float) -> int:
	var reach := float(attack.range_m)
	var hits := 0
	for enemy in enemies_of(me):
		var offset: Vector3 = enemy.position() - origin
		offset.y = 0.0
		var distance := offset.length()
		if distance > reach + enemy.half_width(offset) or absf(enemy.position().y - origin.y) > 2.5:
			continue
		if arc_deg < 360.0 and distance > 0.5 and rad_to_deg(facing.angle_to(offset)) > arc_deg * 0.5:
			continue
		var away := offset.normalized() if distance > 0.01 else facing
		strike(enemy, me, attack, multiplier, away * float(attack.get("knockback_m", 0.0)))
		hits += 1
	_fan(origin, facing, reach, arc_deg, _color(me, attack))
	return hits


## One hit on one target, with its bleed, poison, statuses and knockback.
func strike(target: Node, me: Node, attack: Dictionary, multiplier: float, push := Vector3.ZERO, armor_pierce := 0.0) -> float:
	if me.for_show:
		return 0.0
	var raw := _raw_damage(me, attack, target, multiplier)
	if me.is_summon and target.has_status("marked"):
		raw *= 1.0 + float(GameData.combat().damage.marked_bonus_for_summons)
	var dealt: float = target.take_damage(raw, me, attack.get("display_name", attack.kind), push, armor_pierce)
	if dealt <= 0.0:
		return 0.0
	if attack.has("dot"):
		var dot: Dictionary = attack.dot
		target.add_dot(_raw_damage(me, attack, target, float(dot.multiplier_per_tick)), int(dot.ticks), float(dot.duration_s), me, dot.type)
	if attack.has("status"):
		target.add_status(attack.status.name, float(attack.status.duration_s))
	if float(attack.get("stagger_s", 0.0)) > 0.0:
		target.add_status("stagger", float(attack.stagger_s))
	if attack.get("guard_break", false):
		target.add_status("guard_broken", 1.5)
	hit_landed.emit(target, dealt, me)
	return dealt


## Damage before defense, with the strength of the warrior who started the attack.
static func _raw_damage(me: Node, attack: Dictionary, target: Node, multiplier: float) -> float:
	return CombatMath.raw_damage(attack.get("by_attack", me.attack), attack.get("by_category", me.category), target.category, multiplier)


## Pushes a body along the ground. Warriors handle it themselves.
func shove(body: Node3D, push: Vector3) -> void:
	if body == null or push == Vector3.ZERO:
		return
	if body.has_method("push"):
		body.push(push)
	else:
		_shoves.append({"body": body, "velocity": Vector3(push.x, 0.0, push.z) / 0.2, "left": 0.2})


## One hit on the nearest enemy in front. Nobody moves: the warrior strikes from where it stands.
func _melee(warrior: Node3D, attack: Dictionary) -> void:
	var me: Node = warrior.health
	var facing: Vector3 = warrior.facing()
	var target: Node = null
	var nearest := float(attack.range_m)
	for enemy in enemies_of(me):
		var offset: Vector3 = enemy.position() - warrior.global_position
		offset.y = 0.0
		var distance := offset.length()
		var gap: float = distance - enemy.half_width(offset)
		if gap <= nearest and (distance < 0.5 or rad_to_deg(facing.angle_to(offset)) <= float(attack.arc_deg) * 0.5):
			target = enemy
			nearest = gap
	if target != null:
		strike(target, me, attack, float(attack.multiplier), facing * float(attack.get("knockback_m", 0.0)))
	_fan(warrior.global_position, facing, float(attack.range_m), float(attack.arc_deg), _color(me, attack))


## Charges through everyone in a straight line.
func _dash(warrior: Node3D, attack: Dictionary) -> void:
	var me: Node = warrior.health
	var facing: Vector3 = warrior.facing()
	var start := warrior.global_position
	var reach := float(attack.range_m)
	for enemy in enemies_of(me):
		var offset: Vector3 = enemy.position() - start
		offset.y = 0.0
		var along := offset.dot(facing)
		var across := offset - facing * along
		if along > -0.3 and along <= reach + enemy.half_width(facing) and across.length() <= float(attack.width_m) * 0.5 + enemy.half_width(across):
			strike(enemy, me, attack, float(attack.multiplier), facing * float(attack.knockback_m))
	# A dodge or a swap pressed meanwhile waits until the charge is over.
	warrior.hold(warrior.dash(facing, reach, float(attack.speed_mps)) + float(GameData.combat().input.follow_through_s))
	_fan(start + facing * reach * 0.5, facing, reach * 0.55, 50.0, _color(me, attack))


## Leaps at the target and bites it. With nobody in reach it lunges straight ahead and bites whatever
## is in front when it lands, so the skill always visibly does something.
func _execute(warrior: Node3D, attack: Dictionary, target: Node) -> void:
	var me: Node = warrior.health
	var live: bool = target != null and is_instance_valid(target) and not target.is_dead()
	var offset: Vector3 = (target.position() - warrior.global_position) if live else warrior.facing() * float(attack.range_m)
	offset.y = 0.0
	var leap := maxf(0.0, offset.length() - 1.0) if live else maxf(0.0, float(attack.range_m) - 1.0)
	var seconds: float = warrior.dash(offset.normalized(), leap, float(attack.leap_speed_mps))
	if seconds > 0.0:
		warrior.hold(seconds + float(GameData.combat().input.follow_through_s))
		await get_tree().create_timer(seconds, false, true).timeout
	if not is_instance_valid(warrior) or warrior.is_ko():
		return
	if not live:
		target = find_target(me, LUNGE_STRIKE_M, warrior.facing())
	_fan(warrior.global_position, warrior.facing(), LUNGE_STRIKE_M, 90.0, _color(me, attack))
	if not is_instance_valid(target) or target.is_dead() or target.position().distance_to(warrior.global_position) > float(attack.range_m) + 1.5:
		return
	var multiplier := float(attack.multiplier)
	if target.ratio() < float(attack.execute_below_hp):
		multiplier *= 1.0 + float(attack.execute_bonus)
	me.heal(strike(target, me, attack, multiplier) * float(attack.lifesteal))


func _shoot(me: Node, origin: Vector3, direction: Vector3, attack: Dictionary, target: Node) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.16
	mesh.height = 0.32
	_projectiles.append({"me": me, "attack": attack, "target": target, "pos": origin + Vector3.UP * 1.15 + direction * 0.5,
			"dir": direction, "left": float(attack.range_m), "node": _glow(mesh, _color(me, attack)), "homing": false,
			"multiplier": float(attack.multiplier)})


func _feathers(me: Node, origin: Vector3, facing: Vector3, attack: Dictionary, target: Node) -> void:
	var count := int(attack.count)
	for i in count:
		var spread := deg_to_rad(lerpf(-40.0, 40.0, i / maxf(1.0, count - 1.0)))
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.06, 0.06, 0.45)
		_projectiles.append({"me": me, "attack": attack, "target": target, "pos": origin + Vector3.UP * 1.4,
				"dir": (facing.rotated(Vector3.UP, spread) + Vector3.UP * 0.35).normalized(), "left": float(attack.range_m) * 1.8,
				"node": _glow(mesh, _color(me, attack)), "homing": true, "multiplier": float(attack.multiplier)})


func _summon(warrior: Node3D, attack: Dictionary) -> void:
	var count := 0
	for step: Array in attack.summons_by_level:
		if warrior.level >= int(step[0]):
			count = int(step[1])
	count = mini(count, int(attack.max_summons) - _summons_of(warrior).size())
	for i in count:
		var pal: Node3D = WARRIOR_SCENE.instantiate()
		pal.warrior_id = warrior.warrior_id
		pal.level = warrior.level
		pal.can_stand_at = warrior.can_stand_at if warrior.can_stand_at.is_valid() else can_stand_at
		pal.ground_height = warrior.ground_height if warrior.ground_height.is_valid() else ground_height
		pal.combat = self
		add_child(pal)
		pal.make_summon(warrior.health, float(attack.hp_ratio), float(attack.attack_ratio))
		var spot := warrior.global_position + Vector3.BACK.rotated(Vector3.UP, warrior.rotation.y + TAU * (i + 1) / (count + 1)) * 1.6
		if can_stand_at.is_valid() and not can_stand_at.call(spot):
			spot = warrior.global_position
		pal.global_position = spot
		pal.snap_to_ground()
		pal.play_combat("swap_in")
		_summons.append({"warrior": pal, "owner": warrior, "left": float(attack.duration_s)})


func _summons_of(owner: Node3D) -> Array:
	return _summons.filter(func(s: Dictionary) -> bool: return s.owner == owner and is_instance_valid(s.warrior) and not s.warrior.is_ko())


func summon_count() -> int:
	return _summons.size()


# --- Things that last ----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_update_projectiles(delta)
	_update_pools(delta)
	_update_fissures(delta)
	_update_whirls(delta)
	_update_summons(delta)
	for shove_ in _shoves.duplicate():
		var body = shove_.body
		shove_.left -= delta
		if not is_instance_valid(body) or shove_.left <= 0.0:
			_shoves.erase(shove_)
			continue
		var next: Vector3 = body.global_position + shove_.velocity * delta
		if not can_stand_at.is_valid() or can_stand_at.call(next):
			next.y = ground_height.call(next) if ground_height.is_valid() else next.y
			body.global_position = next


func _process(delta: float) -> void:
	for effect in _effects.duplicate():
		effect.left -= delta
		var node = effect.node
		if effect.left <= 0.0 or not is_instance_valid(node):
			if is_instance_valid(node):
				node.queue_free()
			_effects.erase(effect)
			continue
		var t: float = 1.0 - effect.left / effect.total
		match effect.kind:
			"fade":
				(node.material_override as StandardMaterial3D).albedo_color.a = effect.alpha * (1.0 - t)
			"rise":
				node.position.y += delta * 1.4
				node.modulate.a = 1.0 - t * t
			"spike":
				node.scale.y = sin(t * PI) * effect.height


func _update_projectiles(delta: float) -> void:
	for shot in _projectiles.duplicate():
		var me = shot.me
		var target = shot.target
		if shot.homing and is_instance_valid(target) and not target.is_dead():
			var want: Vector3 = (target.position() + Vector3.UP * 1.0 - shot.pos).normalized()
			shot.dir = shot.dir.slerp(want, clampf(float(shot.attack.turn_rate) * delta, 0.0, 1.0)).normalized()
		var step: float = float(shot.attack.speed_mps) * delta
		shot.pos += shot.dir * step
		shot.left -= step
		var node: Node3D = shot.node
		node.global_position = shot.pos
		if shot.dir.length() > 0.0 and not shot.dir.is_equal_approx(Vector3.UP):
			node.look_at(shot.pos + shot.dir, Vector3.UP)
		var hit: Node = null
		if not is_instance_valid(target):
			target = null
			shot.target = null
		if is_instance_valid(me):
			for enemy in enemies_of(me):
				var gap: Vector3 = enemy.position() + Vector3.UP * 1.0 - shot.pos
				if Vector2(gap.x, gap.z).length() <= float(shot.attack.get("radius_m", 0.4)) + BODY_RADIUS and absf(gap.y) < 1.3:
					hit = enemy
					break
		var landed: bool = hit != null or shot.left <= 0.0 or not is_instance_valid(me)
		if hit != null:
			strike(hit, me, shot.attack, shot.multiplier, shot.dir * float(shot.attack.get("knockback_m", 0.0)), float(shot.attack.get("armor_pierce", 0.0)))
		if landed:
			if shot.attack.has("pool") and is_instance_valid(me):
				_pool(me, shot.attack, hit.position() if hit != null else shot.pos)
			node.queue_free()
			_projectiles.erase(shot)


func _pool(me: Node, attack: Dictionary, at: Vector3) -> void:
	var rules: Dictionary = attack.pool
	if ground_height.is_valid():
		at.y = ground_height.call(at)
	var disc := CylinderMesh.new()
	disc.top_radius = float(rules.radius_m)
	disc.bottom_radius = float(rules.radius_m)
	disc.height = 0.05
	var node := _glow(disc, Color(_color(me, attack), 0.4))
	node.global_position = at + Vector3.UP * 0.08
	_pools.append({"me": me, "rules": rules, "attack": attack, "pos": at, "left": float(rules.duration_s), "wait": 0.0, "node": node})


func _update_pools(delta: float) -> void:
	for pool in _pools.duplicate():
		pool.left -= delta
		pool.wait -= delta
		var me = pool.me
		if pool.left <= 0.0 or not is_instance_valid(me):
			pool.node.queue_free()
			_pools.erase(pool)
			continue
		if pool.wait > 0.0:
			continue
		var rules: Dictionary = pool.rules
		pool.wait = float(rules.tick_s)
		for enemy in enemies_of(me) if not me.for_show else []:
			var gap: Vector3 = enemy.position() - pool.pos
			if Vector2(gap.x, gap.z).length() <= float(rules.radius_m) and absf(gap.y) < 2.0:
				enemy.add_dot(_raw_damage(me, pool.attack, enemy, float(rules.multiplier_per_tick)), 1, 0.01, me, "poison")
				enemy.add_status("slow", float(rules.tick_s) + 0.1, float(rules.slow))


func _update_fissures(delta: float) -> void:
	for crack in _fissures.duplicate():
		var me = crack.me
		var attack: Dictionary = crack.attack
		var reach := float(attack.range_m)
		crack.front = minf(reach, crack.front + float(attack.spike_speed_mps) * delta)
		while crack.spikes <= crack.front:
			_spike(crack.origin + crack.dir * crack.spikes, _color(me, attack) if is_instance_valid(me) else COLORS[""])
			crack.spikes += 0.7
		if is_instance_valid(me):
			for enemy in enemies_of(me):
				if enemy in crack.hit:
					continue
				var offset: Vector3 = enemy.position() - crack.origin
				offset.y = 0.0
				var along: float = offset.dot(crack.dir)
				if along >= 0.0 and along <= crack.front + BODY_RADIUS and (offset - crack.dir * along).length() <= float(attack.width_m) * 0.5 + BODY_RADIUS:
					crack.hit.append(enemy)
					strike(enemy, me, attack, float(attack.multiplier), crack.dir * 0.6)
		if crack.front >= reach or not is_instance_valid(me):
			_fissures.erase(crack)


func _update_whirls(delta: float) -> void:
	for whirl in _whirls.duplicate():
		var warrior = whirl.warrior
		var attack: Dictionary = whirl.attack
		whirl.left -= delta
		whirl.wait -= delta
		whirl.spin -= delta
		if whirl.left <= 0.0 or not is_instance_valid(warrior) or warrior.is_ko():
			_whirls.erase(whirl)
			continue
		if whirl.spin <= 0.0 and not warrior.is_rolling() and not warrior.is_mirror:
			whirl.spin = maxf(0.2, warrior.move_length(attack.animation))
			warrior.play_combat(attack.animation)
		if whirl.wait <= 0.0:
			whirl.wait = float(attack.tick_s)
			sweep(warrior.health, warrior.global_position, warrior.facing(), attack, float(attack.multiplier), 360.0)


## Ends a whirlwind when its warrior is swapped out.
func forget(warrior: Node3D) -> void:
	_whirls = _whirls.filter(func(whirl: Dictionary) -> bool: return whirl.warrior != warrior)


func _update_summons(delta: float) -> void:
	for pal in _summons.duplicate():
		var warrior = pal.warrior
		pal.left -= delta
		if not is_instance_valid(warrior):
			_summons.erase(pal)
			continue
		if pal.left <= 0.0 or warrior.is_ko() or not is_instance_valid(pal.owner):
			_summons.erase(pal)
			warrior.move_direction = Vector3.ZERO
			get_tree().create_timer(1.2).timeout.connect(warrior.queue_free)
			continue
		var target := find_target(warrior.health, 25.0, warrior.facing())
		if target == null:
			# Stay near the one who called.
			var home: Vector3 = pal.owner.global_position - warrior.global_position
			home.y = 0.0
			warrior.move_direction = home.normalized() if home.length() > 3.0 else Vector3.ZERO
			continue
		var offset: Vector3 = target.position() - warrior.global_position
		offset.y = 0.0
		var reach := float(CombatMath.attack_for(warrior.category, 1).get("range_m", 1.8))
		if offset.length() > reach * 0.8:
			warrior.move_direction = offset.normalized()
		else:
			warrior.move_direction = Vector3.ZERO
			warrior.face(offset)
			warrior.try_slot(1)


# --- Effects -------------------------------------------------------------------------------------

func _color(me: Node, attack: Dictionary) -> Color:
	return COLORS.get("" if attack.get("kind", "") == "radial" else attack.get("by_category", me.category), COLORS[""])


func _glow(mesh: Mesh, color: Color) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


## A flat, fading slice of circle on the ground that shows where an attack reached.
func _fan(origin: Vector3, facing: Vector3, reach: float, arc_deg: float, color: Color) -> void:
	var vertices := PackedVector3Array()
	var segments := 18
	var start := -deg_to_rad(minf(arc_deg, 360.0)) * 0.5
	var forward := atan2(facing.x, facing.z)
	for i in segments:
		var a := forward + start + deg_to_rad(minf(arc_deg, 360.0)) * i / segments
		var b := forward + start + deg_to_rad(minf(arc_deg, 360.0)) * (i + 1) / segments
		vertices.append_array([Vector3.ZERO, Vector3(sin(b), 0.0, cos(b)) * reach, Vector3(sin(a), 0.0, cos(a)) * reach])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := _glow(mesh, Color(color, 0.35))
	(node.material_override as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	node.global_position = origin + Vector3.UP * 0.25
	_effects.append({"node": node, "kind": "fade", "left": 0.22, "total": 0.22, "alpha": 0.35})


func _spike(at: Vector3, color: Color) -> void:
	if ground_height.is_valid():
		at.y = ground_height.call(at)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.32
	cone.height = 1.0
	cone.radial_segments = 6
	var node := _glow(cone, color.darkened(0.35))
	node.global_position = at + Vector3.UP * 0.5
	node.scale = Vector3(1.0, 0.01, 1.0)
	_effects.append({"node": node, "kind": "spike", "left": 0.7, "total": 0.7, "height": 1.2})


## A number that rises from whoever was hurt.
func show_number(target: Node, amount: float, color: Color) -> void:
	if target.body == null:
		return
	var label := Label3D.new()
	label.text = str(maxi(1, roundi(amount)))
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 64
	label.pixel_size = 0.006
	label.outline_size = 12
	label.modulate = color
	label.no_depth_test = true
	add_child(label)
	label.global_position = target.position() + Vector3(randf_range(-0.3, 0.3), 2.1, 0.0)
	_effects.append({"node": label, "kind": "rise", "left": 0.7, "total": 0.7})


## A small health bar that floats over a hurt enemy.
func show_bar(target: Node) -> void:
	var body: Node3D = target.body
	if body == null or body.has_node("HpBar"):
		return
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 0.12)
	var material := ShaderMaterial.new()
	material.shader = HP_BAR_SHADER
	var bar := MeshInstance3D.new()
	bar.name = "HpBar"
	bar.mesh = quad
	bar.material_override = material
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(bar)
	bar.position.y = _height_of(body) + 0.35
	material.set_shader_parameter("ratio", target.ratio())
	target.health_changed.connect(func(current: float, most: float) -> void: material.set_shader_parameter("ratio", current / most))


## Height of a body's top above its feet, from its meshes.
static func _height_of(body: Node3D) -> float:
	var top := -INF
	for mesh: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		if mesh.name != "HpBar":
			top = maxf(top, (mesh.global_transform * mesh.get_aabb()).end.y)
	return top - body.global_position.y if top > -INF else 1.9


## A short white flash on whatever was hit.
func flash(body: Node3D) -> void:
	if body == null:
		return
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	white.albedo_color = Color(1, 1, 1, 0.55)
	white.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var meshes := body.find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool: return m.name != "HpBar")
	var before := meshes.map(func(m: MeshInstance3D) -> Material: return m.material_overlay)
	for mesh: MeshInstance3D in meshes:
		mesh.material_overlay = white
	await get_tree().create_timer(float(GameData.combat().damage.flash_s), true, false, true).timeout
	for i in meshes.size():
		if is_instance_valid(meshes[i]):
			meshes[i].material_overlay = before[i]


func _toward(origin: Vector3, target: Node) -> Vector3:
	var offset: Vector3 = target.position() - origin
	offset.y = 0.0
	return offset.normalized()
