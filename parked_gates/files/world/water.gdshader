shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Sea and rivers share one flat plane at sea level. Depth colour and how shallow it is are painted into
// the ground map (alpha is 1 at the waterline), so no depth buffer is needed. The foam right at the shore
// is drawn by the ground itself (biome_terrain.gdshader), which knows its exact height.

uniform sampler2D ground_color : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform float world_size = 30000.0;
uniform vec3 sky_color : source_color = vec3(0.55, 0.78, 0.96);
uniform vec3 sun_color : source_color = vec3(1.0, 0.93, 0.78);
uniform vec3 to_sun = vec3(0.4, 0.7, 0.5);
uniform float gloom = 0.0;

varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 map = texture(ground_color, at.xz / world_size + 0.5);
	float inside = step(max(abs(at.x), abs(at.z)), world_size * 0.5);
	float shore = map.a * inside;
	vec4 a = texture(noise, at.xz * 0.045 + TIME * vec2(0.012, 0.008));
	vec4 b = texture(noise, at.xz * 0.017 - TIME * vec2(0.006, 0.009));
	vec2 ripple = (a.ba + b.ba - 1.0);
	vec3 n = normalize(vec3(ripple.x * 0.55, 1.0, ripple.y * 0.55));
	vec3 eye = normalize(CAMERA_POSITION_WORLD - at);
	float fresnel = 0.04 + 0.80 * pow(1.0 - clamp(dot(n, eye), 0.0, 1.0), 4.0);
	vec3 color = map.rgb * (0.88 + ripple.x * 0.5);
	color = mix(color, sky_color, fresnel);
	float glint = pow(clamp(dot(reflect(-eye, n), to_sun), 0.0, 1.0), 120.0);
	float foam = smoothstep(0.86, 1.0, shore + (a.g - 0.5) * 0.30 + sin(TIME * 0.9 + shore * 9.0 + b.r * 9.0) * 0.05) * 0.6;
	ALBEDO = mix(color, vec3(0.95, 0.98, 1.0), foam * 0.85) + sun_color * glint * 0.9;
	ALBEDO *= 1.0 - 0.82 * gloom;
	ALPHA = clamp(mix(0.96, 0.42, shore) + fresnel * 0.4 + foam * 0.5, 0.0, 1.0);
}
