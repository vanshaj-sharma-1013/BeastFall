extends Control
## The squad down the right edge of the screen, one card each: face, name, health, stamina and what is
## hurting it. The HUD reads the touches; a tap on a card swaps to that warrior.

const AVATARS := "res://ui/avatars/%s.png"
const CARD := Vector2(176, 54)
const STEP := 60.0
## Room for the menu buttons above and the margin to the right.
const TOP := 72.0
const RIGHT := 14.0
## How far the card of the warrior on the field sticks out.
const POP := 12.0
const EFFECTS := {
	"poison": ["Poison", Color("#7be04f")], "bleed": ["Bleed", Color("#ff5a4d")], "slow": ["Slow", Color("#7cc4ff")],
	"stagger": ["Stunned", Color("#ffd24a")], "marked": ["Marked", Color("#d9a0ff")],
}

## One per squad member: {id, name, hp, stamina, effects, active}. Ratios go from 0 to 1.
var _members: Array[Dictionary] = []
var _faces: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


func show_members(members: Array[Dictionary]) -> void:
	if members != _members:
		_members = members
		queue_redraw()


func card_rect(index: int) -> Rect2:
	var pop := POP if _members[index].active else 0.0
	return Rect2(size.x - RIGHT - CARD.x - pop, TOP + index * STEP, CARD.x + pop, CARD.y)


## The warrior whose card is under `at`, or "".
func member_at(at: Vector2) -> String:
	for i in _members.size():
		if card_rect(i).grow((STEP - CARD.y) * 0.5).has_point(at):
			return _members[i].id
	return ""


## The warrior's picture, or null while it has none.
func face(id: String) -> Texture2D:
	if not _faces.has(id):
		_faces[id] = load(AVATARS % id) if ResourceLoader.exists(AVATARS % id) else null
	return _faces[id]


func _draw() -> void:
	var font := get_theme_default_font()
	for i in _members.size():
		var member := _members[i]
		var card := card_rect(i)
		var out: bool = member.hp <= 0.0
		var plate := StyleBoxFlat.new()
		plate.bg_color = Color(0.28, 0.2, 0.05, 0.72) if member.active else Color(0, 0, 0, 0.62)
		plate.border_color = Color("#f2c76b") if member.active else Color(1, 1, 1, 0.3)
		plate.set_border_width_all(2)
		plate.set_corner_radius_all(9)
		draw_style_box(plate, card)
		var picture := Rect2(card.position + Vector2(4, 4), Vector2(46, 46))
		var tint := Color(0.5, 0.5, 0.5, 0.9) if out else Color.WHITE
		if face(member.id):
			draw_texture_rect(face(member.id), picture, false, tint)
		else:
			draw_string(font, picture.position + Vector2(0, 33), str(member.name).left(1), HORIZONTAL_ALIGNMENT_CENTER, 46, 28, tint)
		var at := card.position + Vector2(56, 0)
		var width := card.size.x - 64.0
		draw_string(font, at + Vector2(0, 15), member.name, HORIZONTAL_ALIGNMENT_LEFT, width, 12, Color(0.8, 0.8, 0.8) if out else Color.WHITE)
		_bar(Rect2(at + Vector2(0, 20), Vector2(width, 8)), member.hp, Color("#d04a3c"))
		_bar(Rect2(at + Vector2(0, 30), Vector2(width, 5)), 0.0 if out else member.stamina, Color("#5cb865"))
		if out:
			draw_string(font, at + Vector2(0, 48), "Knocked out", HORIZONTAL_ALIGNMENT_LEFT, width, 12, Color("#ff9a8c"))
			continue
		var x := 0.0
		for effect: String in member.effects:
			var text: String = EFFECTS[effect][0]
			var length := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			if x + length > width:
				break
			draw_string(font, at + Vector2(x, 48), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, EFFECTS[effect][1])
			x += length + 8.0


func _bar(area: Rect2, ratio: float, color: Color) -> void:
	draw_rect(area, Color(0, 0, 0, 0.6))
	draw_rect(Rect2(area.position, Vector2(area.size.x * clampf(ratio, 0.0, 1.0), area.size.y)), color)
