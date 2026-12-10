shader_type canvas_item;
// Rubber-stamp ink: blotchy, eroded coverage. Used by every stamp in the UI.
uniform float erode = 0.22;
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float n(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + 1.0), f.x), f.y); }
void fragment() {
	vec2 p = FRAGCOORD.xy;
	float wear = n(p * 0.08) * 0.6 + n(p * 0.5) * 0.4; // blotchy patches + fine grain
	COLOR.a *= smoothstep(erode, erode + 0.2, wear) * 0.9;
}
