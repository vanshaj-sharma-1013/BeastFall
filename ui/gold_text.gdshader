shader_type canvas_item;
// Turns white letters into polished gold, with a gleam that passes over them now and then.
// Set "area" to the size of the label. The dark outline stays dark.

uniform vec2 area = vec2(600.0, 100.0);
uniform vec3 light : source_color = vec3(1.0, 0.93, 0.74);
uniform vec3 middle : source_color = vec3(0.91, 0.71, 0.38);
uniform vec3 dark : source_color = vec3(0.55, 0.34, 0.14);
uniform float gleam = 0.55;

varying vec2 place;

void vertex() {
	place = VERTEX / area;
}

void fragment() {
	vec3 gold = mix(light, middle, smoothstep(0.22, 0.52, place.y));
	gold = mix(gold, dark, smoothstep(0.52, 0.86, place.y));
	float off = abs(place.x + place.y * 0.12 - (fract(TIME * 0.16) * 4.0 - 0.5));
	COLOR.rgb *= gold + gleam * smoothstep(0.09, 0.0, off);
}
