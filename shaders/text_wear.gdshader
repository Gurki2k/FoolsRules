shader_type canvas_item;
// Worn ink for UI text: faded patches and dirt flecks. Letters stay solid.
// The control's own box just gets faint grime. Applied by the TextWear autoload.

uniform float wear : hint_range(0.0, 1.0) = 0.5;
uniform float scale : hint_range(0.1, 4.0) = 1.0; // bigger = finer chips

varying vec2 local_pos;

#include "res://shaders/noise.gdshaderinc"

void vertex() {
	local_pos = VERTEX; // control-local, so wear moves with the text
}

void fragment() {
	vec2 p = local_pos * scale;
	float n = vnoise(p * 0.12) * 0.6 + vnoise(p * 0.45) * 0.4;
	if (textureSize(TEXTURE, 0).x > 1) { // a font glyph
		float faded = step(0.55, n) * wear;
		float fleck = step(1.0 - wear * 0.3, vnoise(p * 0.8));
		vec3 ink = COLOR.rgb;
		vec3 worn = mix(ink, vec3(dot(ink, vec3(0.333))), 0.35) * 0.78 + vec3(0.03, 0.02, 0.0);
		ink = mix(ink, worn, faded);
		COLOR.rgb = mix(ink, ink * 0.55, fleck);
	} else { // the control's own box
		COLOR.rgb *= 1.0 - 0.1 * step(0.62, n);
	}
}
