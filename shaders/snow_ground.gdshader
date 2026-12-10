// Trampled, grimy snow for the menu's ground plane, with a faint sickly green cast.
shader_type spatial;
render_mode cull_back;

uniform vec3 snow : source_color = vec3(0.66, 0.64, 0.60);
uniform vec3 slush : source_color = vec3(0.30, 0.26, 0.20);
uniform vec3 taint : source_color = vec3(0.55, 0.68, 0.42);

varying vec3 wp;

#include "res://shaders/noise.gdshaderinc"

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float big = vnoise(wp.xz * 0.08);
	float mid = vnoise(wp.xz * 0.6);
	float fine = vnoise(wp.xz * 6.0);
	float dirty = smoothstep(0.55, 0.8, big * 0.6 + mid * 0.4); // slushy trodden patches
	vec3 col = mix(snow, slush, dirty * 0.9);
	col = mix(col, col * taint * 1.6, smoothstep(0.6, 0.9, vnoise(wp.xz * 0.03 + 7.0)) * 0.3);
	col *= 0.92 + 0.08 * fine;
	ALBEDO = col;
	ROUGHNESS = mix(0.85, 0.6, dirty);
	SPECULAR = 0.3;
}
