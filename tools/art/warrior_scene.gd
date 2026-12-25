extends SceneTree
## Writes characters/base_warrior.tscn: the body, its collision shape and its animation tree.
## Run it again after changing the move lists in data/roster_manifest.json.
##
##   idle ──────────────┐
##   walk/run/sprint ─ rate ─ moving ─┐
##   dodge, jump, fall, land ─────────┴ locomotion ─ breathing ─ upper ─ whole ─ life ─ output
##
## "upper" plays a combat move on everything above the hips, "whole" on the entire body. Both get the
## same move; "whole" is only used while the warrior stands still or the move needs the legs.

const LOCOMOTION := ["dodge", "jump", "fall_loop", "land"]
const UPPER_BODY := ["Spine", "Chest", "UpperChest", "Neck", "Head", "LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
		"RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand"]
## Crossfade into each state, in seconds.
const FADE_TO := {"ground": 0.18, "dodge": 0.08, "jump": 0.08, "fall_loop": 0.22, "land": 0.08}


func _initialize() -> void:
	var root := CharacterBody3D.new()
	root.name = "BaseWarrior"
	root.set_script(load("res://characters/base_warrior.gd"))
	var add := func(node: Node, node_name: String) -> void:
		node.name = node_name
		root.add_child(node)
		node.owner = root
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.85
	shape.shape = capsule
	shape.position.y = 0.925
	add.call(shape, "CollisionShape3D")
	add.call(Node3D.new(), "Rig")
	add.call(AnimationPlayer.new(), "AnimationPlayer")
	var tree := AnimationTree.new()
	tree.active = false
	tree.tree_root = _whole_tree()
	add.call(tree, "AnimationTree")
	tree.anim_player = NodePath("../AnimationPlayer")
	var scene := PackedScene.new()
	print("pack ", error_string(scene.pack(root)), ", save ", error_string(ResourceSaver.save(scene, "res://characters/base_warrior.tscn")))
	root.free()
	quit()


func _clip(animation: String) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = animation
	return node


## Standing and moving at any speed.
func _ground() -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	tree.add_node("idle", _clip("idle_loop"), Vector2(0, 0))
	tree.add_node("idle_from", AnimationNodeTimeSeek.new(), Vector2(220, 0))
	tree.connect_node("idle_from", 0, "idle")
	var gait := AnimationNodeBlendSpace1D.new()
	gait.min_space = 0.0
	gait.max_space = 2.0
	gait.snap = 0.5
	gait.value_label = "0 walk, 1 run, 2 sprint"
	gait.sync = true
	for i in 3:
		gait.add_blend_point(_clip(["walk_loop", "run_loop", "sprint_loop"][i]), float(i), -1, ["walk", "run", "sprint"][i])
	tree.add_node("gait", gait, Vector2(0, 180))
	tree.add_node("rate", AnimationNodeTimeScale.new(), Vector2(220, 180))
	tree.connect_node("rate", 0, "gait")
	tree.add_node("moving", AnimationNodeBlend2.new(), Vector2(440, 80))
	tree.connect_node("moving", 0, "idle_from")
	tree.connect_node("moving", 1, "rate")
	tree.connect_node("output", 0, "moving")
	tree.set_node_position("output", Vector2(680, 80))
	return tree


func _locomotion() -> AnimationNodeStateMachine:
	var machine := AnimationNodeStateMachine.new()
	machine.add_node("ground", _ground(), Vector2(300, 100))
	for i in LOCOMOTION.size():
		machine.add_node(LOCOMOTION[i], _clip(LOCOMOTION[i]), Vector2(560 + (i % 2) * 240, 20 + (i / 2) * 160))
	var begin := AnimationNodeStateMachineTransition.new()
	begin.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	machine.add_transition("Start", "ground", begin)
	var states: Array = ["ground"] + LOCOMOTION
	for from: String in states:
		for to: String in states:
			if from == to:
				continue
			var step := AnimationNodeStateMachineTransition.new()
			step.xfade_time = FADE_TO[to]
			step.reset = to != "ground" # Walking carries on in step instead of starting over.
			machine.add_transition(from, to, step)
	return machine


func _whole_tree() -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	tree.add_node("locomotion", _locomotion(), Vector2(0, 0))
	tree.add_node("breathing_add", _clip("breathing_add"), Vector2(0, 160))
	tree.add_node("breathing", AnimationNodeAdd2.new(), Vector2(240, 60))
	tree.connect_node("breathing", 0, "locomotion")
	tree.connect_node("breathing", 1, "breathing_add")
	var moves: Array = (load("res://data/roster_manifest.json") as JSON).data.animation_sets.biped_shared.combat.duplicate()
	moves.erase("ko")
	_add_layer(tree, "upper", "breathing", moves, "_upper", Vector2(-420, 300))
	_add_layer(tree, "whole", "upper", moves, "", Vector2(260, 300))
	# Knocked out: falls once and stays down.
	tree.add_node("down", _clip("ko"), Vector2(960, 260))
	var life := AnimationNodeTransition.new()
	life.input_count = 2
	life.set_input_name(0, "up")
	life.set_input_name(1, "down")
	life.set_input_reset(0, false)
	life.set_input_reset(1, true)
	life.xfade_time = 0.12
	tree.add_node("life", life, Vector2(1180, 120))
	tree.connect_node("life", 0, "whole")
	tree.connect_node("life", 1, "down")
	tree.connect_node("output", 0, "life")
	tree.set_node_position("output", Vector2(1420, 120))
	return tree


## One combat layer: all moves, a selector, a rate and the shot that lays the move over `below`.
func _add_layer(tree: AnimationNodeBlendTree, layer: String, below: String, moves: Array, suffix: String, at: Vector2) -> void:
	var pick := AnimationNodeTransition.new()
	pick.input_count = moves.size()
	pick.xfade_time = 0.07 # Chained hits flow into each other.
	tree.add_node(layer + "_move", pick, at + Vector2(240, 0))
	for i in moves.size():
		pick.set_input_name(i, moves[i])
		pick.set_input_reset(i, true)
		tree.add_node(moves[i] + suffix, _clip(moves[i] + suffix), at + Vector2(0, i * 110))
		tree.connect_node(layer + "_move", i, moves[i] + suffix)
	tree.add_node(layer + "_rate", AnimationNodeTimeScale.new(), at + Vector2(480, 0))
	tree.connect_node(layer + "_rate", 0, layer + "_move")
	var shot := AnimationNodeOneShot.new()
	shot.fadein_time = 0.07
	shot.fadeout_time = 0.15
	if layer == "upper":
		shot.filter_enabled = true
		for bone: String in UPPER_BODY:
			for skeleton: String in ["%GeneralSkeleton", "Skeleton3D"]: # Real models and stand-in bodies.
				shot.set_filter_path(NodePath("%s:%s" % [skeleton, bone]), true)
	tree.add_node(layer, shot, Vector2(at.x + 700, 100))
	tree.connect_node(layer, 0, below)
	tree.connect_node(layer, 1, layer + "_rate")
