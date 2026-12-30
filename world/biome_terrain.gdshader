shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Island ground. One painted map gives the colour everywhere, close-up grain comes from a single
// four-channel texture, and steep ground gets rock. Vertex colour holds the grain weights:
// r grass, g sand, b snow, a dirt. Ice is snow at six tenths and lava has no weight at all.
// UV.x tells how worn the ground is (6 on the edge of a trail, more inside) and UV2 where to look in the
// painted map, in metres from here, so that the borders between grounds are not blurry lines.

uniform sampler2D ground_color : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D rock : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D lava : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 haze_color : source_color = vec3(0.70, 0.84, 0.95);
uniform float world_size = 30000.0;
uniform float sea_y = 0.0;
// The low-detail island sinks inside the square of streamed ground, so it never pokes through.
uniform vec2 sink_center = vec2(0.0);
uniform float sink_half = 0.0;
uniform float sink_depth = 100.0;

varying vec3 at;
varying vec3 up;
varying float wear;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = NORMAL;
	wear = UV.x - 6.0;
	UV = (at.xz + UV2) / world_size + 0.5;
	if (sink_half > 0.0) {
		vec2 d = abs(at.xz - sink_center);
		VERTEX.y -= sink_depth * (1.0 - smoothstep(sink_half - 150.0, sink_half - 12.0, max(d.x, d.y)));
	}
}

void fragment() {
	vec4 ground = texture(ground_color, UV);
	vec4 grain = texture(detail, at.xz * 0.23) - 0.5;
	vec4 patch = texture(detail, at.zx * vec2(0.0127, -0.0127)) - 0.5;
	float far = length(VERTEX);
	float near = clamp(1.0 - far / 120.0, 0.0, 1.0);
	float total = dot(COLOR, vec4(1.0));
	vec3 color = ground.rgb * (1.0 + dot(grain, COLOR) * 0.8 * near) * (1.0 + patch.a * 0.55 + patch.r * 0.25);
	// Trails and camps.
	if (wear > -2.5) {
		vec3 dust = COLOR.r * vec3(0.255, 0.155, 0.070) + COLOR.g * ground.rgb * 0.72 + COLOR.b * vec3(0.46, 0.48, 0.54) + COLOR.a * (ground.rgb * 1.25 + vec3(0.050, 0.036, 0.022));
		float worn = smoothstep(-0.9, 0.9, wear + grain.a * 2.2 + patch.b * 2.5);
		color = mix(color, dust * (1.0 + grain.a * 0.9 * near), worn * 0.88);
	}
	// Wet sand and a line of foam where the water ends.
	float depth = sea_y - at.y;
	if (depth > -0.6 && depth < 0.4) {
		float swash = sin(TIME * 0.8 + patch.r * 16.0) * 0.05;
		color *= 1.0 - 0.30 * smoothstep(-0.55, -0.10, depth);
		float foam = smoothstep(-0.06, 0.02, depth + swash) * (1.0 - smoothstep(0.04, 0.26, depth + swash + grain.g * 0.22));
		color = mix(color, vec3(0.86, 0.93, 0.98), foam * 0.85);
	}

	vec3 side = abs(up);
	bool facing_x = side.x > side.z;
	vec2 wall = facing_x ? at.zy : at.xy;
	vec2 dx = facing_x ? dFdx(at.zy) : dFdx(at.xy);
	vec2 dy = facing_x ? dFdy(at.zy) : dFdy(at.xy);
	float steep = smoothstep(0.17, 0.30, 1.0 - up.y + grain.a * 0.12);
	if (steep > 0.0) {
		vec3 stone = textureGrad(rock, wall * 0.09, dx * 0.09, dy * 0.09).rgb;
		float strata = textureGrad(rock, wall * 0.014, dx * 0.014, dy * 0.014).g;
		// Whole mountains are seen from kilometres away, where that is only an even grey.
		float cliffs = textureGrad(rock, wall * 0.0021, dx * 0.0021, dy * 0.0021).g;
		strata = mix(strata, cliffs, smoothstep(200.0, 900.0, far) * 0.8);
		color = mix(color, ground.rgb * stone * (0.7 + strata * 2.6), steep);
	}

	float ice = smoothstep(0.92, 0.68, total) * step(0.55, total) * step(0.9 * total, COLOR.b);
	float rim = pow(1.0 - clamp(dot(NORMAL, normalize(VIEW)), 0.0, 1.0), 3.0);
	color = mix(color, haze_color, ice * rim * 0.75);

	// Close by, the lava ends exactly where the game says it does; far away the painted map is finer.
	float heat = mix(smoothstep(0.15, 0.85, 1.0 - total), ground.a * smoothstep(0.01, 0.12, 1.0 - total), smoothstep(120.0, 320.0, far)) * step(sea_y + 0.2, at.y);
	if (heat > 0.03) {
		vec2 gx = dFdx(at.xz) * 0.05;
		vec2 gy = dFdy(at.xz) * 0.05;
		vec3 flow = textureGrad(lava, at.xz * 0.05 + TIME * vec2(0.010, 0.006), gx, gy).rgb;
		float molten = smoothstep(0.40, 0.62, heat + grain.a * 0.45);
		color = mix(color * (1.0 - 0.6 * heat), vec3(0.03, 0.01, 0.01), molten);
		EMISSION = flow * flow * 4.2 * molten + vec3(1.0, 0.22, 0.02) * (1.0 - molten) * smoothstep(0.04, 0.6, heat) * 0.55;
	}
	ALBEDO = color;
	ROUGHNESS = 1.0;
}
