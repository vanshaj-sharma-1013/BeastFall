shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// Island ground. One painted map gives the colour everywhere, close-up grain comes from a single
// four-channel texture, and steep ground gets rock. Vertex colour holds the grain weights:
// r grass, g sand, b snow, a dirt. Ice has almost no weight and lava none.

uniform sampler2D ground_color : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D rock : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D lava : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 haze_color : source_color = vec3(0.70, 0.84, 0.95);
uniform float world_size = 6000.0;
uniform float sea_y = 0.0;
// The low-detail island sinks inside the square of streamed ground, so it never pokes through.
uniform vec2 sink_center = vec2(0.0);
uniform float sink_half = 0.0;
uniform float sink_depth = 100.0;

varying vec3 at;
varying vec3 up;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = NORMAL;
	UV = at.xz / world_size + 0.5;
	if (sink_half > 0.0) {
		vec2 d = abs(at.xz - sink_center);
		VERTEX.y -= sink_depth * (1.0 - smoothstep(sink_half - 150.0, sink_half - 12.0, max(d.x, d.y)));
	}
}

void fragment() {
	vec4 ground = texture(ground_color, UV);
	vec4 grain = texture(detail, at.xz * 0.23) - 0.5;
	float near = clamp(1.0 - length(VERTEX) / 120.0, 0.0, 1.0);
	vec3 color = ground.rgb * (1.0 + dot(grain, COLOR) * 0.8 * near);

	vec3 side = abs(up);
	bool facing_x = side.x > side.z;
	vec2 wall = facing_x ? at.zy : at.xy;
	vec2 dx = facing_x ? dFdx(at.zy) : dFdx(at.xy);
	vec2 dy = facing_x ? dFdy(at.zy) : dFdy(at.xy);
	float steep = smoothstep(0.17, 0.30, 1.0 - up.y + grain.a * 0.12);
	vec3 stone = textureGrad(rock, wall * 0.09, dx * 0.09, dy * 0.09).rgb;
	float strata = textureGrad(rock, wall * 0.014, dx * 0.014, dy * 0.014).g;
	color = mix(color, ground.rgb * stone * (0.7 + strata * 2.6), steep);

	float ice = clamp(1.0 - dot(COLOR, vec4(3.0)), 0.0, 1.0) * step(0.02, dot(COLOR, vec4(1.0)));
	float rim = pow(1.0 - clamp(dot(NORMAL, normalize(VIEW)), 0.0, 1.0), 3.0);
	color = mix(color, haze_color, ice * rim * 0.75);

	float heat = ground.a * step(sea_y + 0.2, at.y);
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
