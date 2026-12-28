extends "res://systems/auth_onboarding.gd".AuthAdapter
## Connects the login steps (systems/auth_onboarding.gd) to the server.

const Session := preload("res://online/session.gd")

var tree: SceneTree


func _init(scene_tree: SceneTree) -> void:
	tree = scene_tree


func sign_in() -> Dictionary:
	return await Session.sign_in_and_sync(tree)
