shader_type canvas_item;
// Worn chalk line around the table's drop zone. rect_size comes from game.gd.

uniform vec2 rect_size = vec2(1120.0, 540.0);
uniform vec4 line_color : source_color = vec4(0.82, 0.76, 0.58, 0.4);
uniform float thickness = 5.0; // px
uniform float radius = 36.0; // corner radius, px

#include "res://shaders/noise.gdshaderinc"

void fragment() {
	vec2 p = (UV - 0.5) * rect_size;
	vec2 q = abs(p) - (rect_size * 0.5 - radius - thickness);
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius; // 0 on the line
	// wobble and break the line
	d += (vnoise(p * 0.02) - 0.5) * 2.5;
	float line = step(abs(d), thickness * 0.5);
	line *= step(0.32, vnoise(p * 0.04) * 0.7 + vnoise(p * 0.35) * 0.3);
	COLOR = vec4(line_color.rgb, line_color.a * line);
}
