extends Node
## Hit points for anything that can be hurt: warriors, wild animals, summons and objects.
## take_damage() is the single way to hurt something. Numbers come from data/combat_rules.json.

signal health_changed(current_hp: float, max_hp: float)
signal damaged(amount: float, attacker: Node, damage_type: String)
signal knocked(push: Vector3)
signal died(attacker: Node)
signal status_added(status: String, seconds: float)

const GameData := preload("res://systems/game_data.gd")
const CombatMath := preload("res://systems/combat_math.gd")
const GROUP := &"health"
## The names of the two teams in a duel start with this.
const DUEL := "duel"

var max_hp := 1.0
var current_hp := 1.0
var defense := 0.0
var attack := 0.0
var category := ""
## Fighters on the same team never hurt each other.
var team := ""
## The node that moves. Hits are measured from its position.
var body: Node3D
## Half the body's width, and half its length for animals, which are longer than they are wide.
var half_side := 0.45
var half_length := 0.45
## Optional func() -> bool. A dodging warrior returns false and takes no hit.
var can_be_hit := Callable()
## Summons deal extra damage to marked targets.
var is_summon := false
## Belongs to somebody who plays on another phone: their attacks are shown here, but hurt nobody.
var for_show := false

var _statuses: Dictionary = {} # name -> {"left": seconds, "value": float}
var _dots: Array[Dictionary] = []


func _ready() -> void:
	add_to_group(GROUP)


func setup(hp: float, defense_value: float, attack_value: float, category_id: String, team_id: String) -> void:
	max_hp = maxf(1.0, hp)
	current_hp = max_hp
	defense = defense_value
	attack = attack_value
	category = category_id
	team = team_id
	_statuses.clear()
	_dots.clear()
	health_changed.emit(current_hp, max_hp)


func is_dead() -> bool:
	return current_hp <= 0.0


func ratio() -> float:
	return current_hp / max_hp


func position() -> Vector3:
	return body.global_position if body != null else Vector3.ZERO


## How far the body reaches from its middle along `direction`, so attacks count to its edge.
func half_width(direction: Vector3) -> float:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if body == null or half_length <= half_side or flat.length() < 0.01:
		return half_side
	return lerpf(half_side, half_length, absf(body.global_basis.z.normalized().dot(flat.normalized())))


## Whether `other` may hurt this: never itself, never a teammate. Those in a duel only fight each other.
func is_enemy_of(other: Node) -> bool:
	return other != self and other != null and other.get("team") != team and team.begins_with(DUEL) == str(other.get("team")).begins_with(DUEL)


## `amount` is the damage before defense (attack x multiplier x type advantage).
## Returns the damage actually taken.
func take_damage(amount: float, attacker: Node = null, damage_type := "", knockback := Vector3.ZERO, armor_pierce := 0.0) -> float:
	if is_dead() or (attacker != null and not is_enemy_of(attacker)):
		return 0.0
	if can_be_hit.is_valid() and not can_be_hit.call():
		return 0.0
	return _lose(CombatMath.final_damage(amount, defense, armor_pierce), attacker, damage_type, knockback)


## Damage over time: `per_tick` is dealt `ticks` times across `seconds`, ignoring defense.
func add_dot(per_tick: float, ticks: int, seconds: float, attacker: Node, damage_type: String) -> void:
	if is_dead() or ticks <= 0:
		return
	var interval := seconds / ticks
	_dots.append({"amount": maxf(float(GameData.combat().damage.minimum), per_tick), "ticks": ticks, "interval": interval, "wait": interval, "attacker": attacker, "type": damage_type})


## A status lasts `seconds`. A stronger or longer copy refreshes it.
func add_status(status: String, seconds: float, value := 1.0) -> void:
	var old: Dictionary = _statuses.get(status, {"left": 0.0, "value": 0.0})
	_statuses[status] = {"left": maxf(old.left, seconds), "value": maxf(old.value, value)}
	status_added.emit(status, seconds)


func has_status(status: String) -> bool:
	return _statuses.has(status)


func status_value(status: String) -> float:
	return _statuses[status].value if _statuses.has(status) else 0.0


func heal(amount: float) -> void:
	if is_dead():
		return
	current_hp = minf(max_hp, current_hp + amount)
	health_changed.emit(current_hp, max_hp)


func set_ratio(value: float) -> void:
	current_hp = max_hp * clampf(value, 0.0, 1.0)
	health_changed.emit(current_hp, max_hp)


func _process(delta: float) -> void:
	for status: String in _statuses.keys():
		_statuses[status].left -= delta
		if _statuses[status].left <= 0.0:
			_statuses.erase(status)
	for dot in due_ticks(_dots, delta):
		if not is_dead():
			var source: Node = dot.attacker if is_instance_valid(dot.attacker) else null
			_lose(dot.amount, source, dot.type, Vector3.ZERO)


## Moves poison and bleeding on by `delta`, drops what has worn off, and returns those that hurt now.
static func due_ticks(dots_: Array[Dictionary], delta: float) -> Array[Dictionary]:
	var due: Array[Dictionary] = []
	for dot: Dictionary in dots_.duplicate():
		dot.wait -= delta
		if dot.wait > 0.0:
			continue
		dot.wait += dot.interval
		dot.ticks -= 1
		if dot.ticks <= 0:
			dots_.erase(dot)
		due.append(dot)
	return due


## The poison and bleeding at work, for a warrior who leaves the field and takes them along.
func dots() -> Array[Dictionary]:
	return _dots.duplicate()


## Everything at work right now, for the screen: "poison", "bleed" and the statuses.
func effects() -> Array[String]:
	var found := dot_types(_dots)
	for status: String in ["stagger", "slow", "marked"]:
		if has_status(status):
			found.append(status)
	return found


static func dot_types(dots_: Array[Dictionary]) -> Array[String]:
	var found: Array[String] = []
	for dot in dots_:
		if dot.type not in found:
			found.append(dot.type)
	return found


func set_dots(dots_: Array[Dictionary]) -> void:
	_dots.clear()
	if not is_dead():
		_dots.append_array(dots_)


func _lose(amount: float, attacker: Node, damage_type: String, knockback: Vector3) -> float:
	current_hp = maxf(0.0, current_hp - amount)
	damaged.emit(amount, attacker, damage_type)
	health_changed.emit(current_hp, max_hp)
	if knockback != Vector3.ZERO:
		knocked.emit(knockback)
	if is_dead():
		_dots.clear()
		died.emit(attacker)
	return amount
