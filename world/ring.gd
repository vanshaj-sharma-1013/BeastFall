extends MeshInstance3D
## A glowing line on the ground around a fight. Nobody leaves it until the fight is over.

const HEIGHT_M := 1.3
const STEP_M := 1.6


## `ground_height` is func(position: Vector3) -> float.
func draw_around(middle: Vector3, radius: float, ground_height: Callable, color: Color) -> void:
	var steps := ceili(TAU * radius / STEP_M)
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	for i in steps + 1:
		var angle := TAU * i / steps
		var at := middle + Vector3(cos(angle), 0.0, sin(angle)) * radius
		at.y = ground_height.call(at)
		vertices.append(at - middle + Vector3.DOWN * 0.3)
		vertices.append(at - middle + Vector3.UP * HEIGHT_M)
		colors.append(Color(color, 0.75))
		colors.append(Color(color, 0.0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	var strip := ArrayMesh.new()
	strip.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP, arrays)
	mesh = strip
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_fog = true
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	global_position = middle
