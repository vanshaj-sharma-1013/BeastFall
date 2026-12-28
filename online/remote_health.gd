extends "res://systems/health.gd"
## The health of somebody whose real health is kept on another device. Blows are not taken here but
## passed on. The health bar follows what the other device reports, through set_ratio().

const Wire := preload("res://online/wire.gd")

## See Wire.put_blow() for what is in a blow.
signal passed_on(blow: Dictionary, attacker: Node)


## Returns what the blow will probably do, for the number on the screen.
func take_damage(amount: float, attacker: Node = null, damage_type := "", knockback := Vector3.ZERO, armor_pierce := 0.0) -> float:
	if is_dead() or (attacker != null and not is_enemy_of(attacker)):
		return 0.0
	passed_on.emit({"kind": Wire.DAMAGE, "text": damage_type, "a": amount, "b": armor_pierce, "c": 0.0, "push": knockback}, attacker)
	return CombatMath.final_damage(amount, defense, armor_pierce)


func add_dot(per_tick: float, ticks: int, seconds: float, attacker: Node, damage_type: String) -> void:
	if not is_dead() and ticks > 0:
		passed_on.emit({"kind": Wire.DOT, "text": damage_type, "a": per_tick, "b": ticks, "c": seconds, "push": Vector3.ZERO}, attacker)


func add_status(status: String, seconds: float, value := 1.0) -> void:
	super(status, seconds, value)
	passed_on.emit({"kind": Wire.STATUS, "text": status, "a": seconds, "b": value, "c": 0.0, "push": Vector3.ZERO}, null)
