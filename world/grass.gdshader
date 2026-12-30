shader_type spatial;
render_mode cull_disabled, specular_disabled, world_vertex_coords;

// Grass tufts. Each takes its colour from the painted ground under it, so meadows, dry patches
// and riverbanks blend without seams. UV.y is 0 at the root and 1 at the tip.
// Instance data: r random, g tip brightness, ba where its ground colour is looked up, in metres from it.

uniform sampler2D ground_color : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D noise : filter_linear, repeat_enable;
uniform float world_size = 30000.0;
uniform float radius = 30.0;
uniform float wind = 1.0;
uniform vec3 walker = vec3(0.0);

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float d = distance(root.xz, CAMERA_POSITION_WORLD.xz);
	float keep = 1.0 - smoothstep(radius * 0.62, radius * 0.98, d + INSTANCE_CUSTOM.r * radius * 0.12);
	VERTEX = mix(root, VERTEX, keep);
	float h = UV.y;
	vec2 gust = textureLod(noise, root.xz * 0.011 + TIME * vec2(0.030, 0.021), 0.0).rg - vec2(0.42);
	vec2 bend = (gust * 1.5 + sin(TIME * 2.6 + INSTANCE_CUSTOM.r * 40.0) * 0.05) * wind;
	vec2 away = VERTEX.xz - walker.xz;
	float push = clamp(1.0 - length(away) / 1.1, 0.0, 1.0) * step(abs(root.y - walker.y), 1.5);
	bend += normalize(away + vec2(0.001)) * push * 0.9;
	VERTEX.xz += bend * h * h * 0.42 * keep;
	VERTEX.y -= dot(bend, bend) * h * h * 0.12 * keep;
	vec3 ground = textureLod(ground_color, (root.xz + INSTANCE_CUSTOM.ba) / world_size + 0.5, 0.0).rgb;
	float gusty = clamp(gust.x * 1.2 + 0.25, 0.0, 0.6) * h;
	COLOR.rgb = ground * mix(0.66, 1.32 * INSTANCE_CUSTOM.g, h) + vec3(0.060, 0.100, 0.0) * h * h * INSTANCE_CUSTOM.g + ground * gusty * 0.5;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ROUGHNESS = 1.0;
}

void light() {
	float lit = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float through = pow(clamp(dot(-VIEW, LIGHT), 0.0, 1.0), 3.0) * 0.5 * UV.y;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (lit + through) / PI;
}
