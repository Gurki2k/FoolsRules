// Weathering laid over a mesh as material_overlay: grime and water stains, then snow on upward faces.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

uniform float amount : hint_range(0.0, 1.0) = 0.85; // snow
uniform float grime : hint_range(0.0, 1.0) = 0.0;
uniform vec3 snow_color : source_color = vec3(0.64, 0.62, 0.58);
uniform vec3 faded : source_color = vec3(0.36, 0.35, 0.31); // dull wash that kills the new-paint look
uniform vec3 dirt : source_color = vec3(0.10, 0.085, 0.07);

varying vec3 wn;
varying vec3 wp;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n = vnoise(wp.xz * 4.0) * 0.6 + vnoise(wp.xz * 17.0) * 0.4;
	float s = smoothstep(0.45, 0.75, wn.y + (n - 0.5) * 0.35) * amount;

	vec2 q = wp.xz + vec2(wp.y * 1.7); // works on walls and tops alike
	float blot = smoothstep(0.4, 0.8, vnoise(q * 5.0) * 0.7 + vnoise(q * 23.0) * 0.3);
	float streak = smoothstep(0.5, 0.9, vnoise(vec2((wp.x + wp.z) * 70.0, wp.y * 2.5))) * (1.0 - abs(wn.y)) * 0.5;
	float damp = 1.0 - smoothstep(0.0, 0.5, wp.y);
	float stain = clamp(blot * 0.8 + streak * 0.6 + damp * 0.6, 0.0, 1.0);
	float g = clamp(0.45 + stain * 0.5, 0.0, 1.0) * grime;
	vec3 gcol = mix(faded, dirt, stain);

	float a = g + s - g * s; // snow over grime
	ALBEDO = (gcol * g * (1.0 - s) + snow_color * (0.9 + 0.1 * n) * s) / max(a, 0.001);
	ROUGHNESS = 0.95;
	ALPHA = a;
}
