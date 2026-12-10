shader_type canvas_item;
render_mode blend_mix;

// Per-card effects, params set by card.gd.
//   rot_x / rot_y : fake-3D tilt in radians, with real perspective foreshortening.
//                   +rot_x tips the top edge toward you, +rot_y the right edge.
//   bend          : flex along the long axis, + bows the middle toward you. 0 = flat.
//   invalid       : 1 = "can't play this", dull and shadowed.
//   trump         : 1 = rusted-copper tint, frame and glint.
uniform float rot_x = 0.0;
uniform float rot_y = 0.0;
uniform float cam_dist : hint_range(1.5, 10.0) = 4.0; // smaller = stronger perspective
uniform float bend = 0.0;
uniform float invalid = 0.0;
uniform float trump = 0.0;
uniform float back_procedural = 1.0; // backs: 1 = drawn pattern, 0 = recoloured texture
uniform float joker = 0.0; // 1 = gold metal treatment
uniform float face = 0.0; // 1 = face-up, 0 = procedural back
uniform float special = 0.0; // 1 = family frame + nameplate
uniform vec3 family_color : source_color = vec3(0.3, 0.6, 0.9);
uniform vec3 family_outline : source_color = vec3(0.1, 0.2, 0.3);
uniform sampler2D name_tex : filter_linear; // from card.gd's NameView
uniform vec2 seed = vec2(0.0); // so wear differs card to card
uniform float gold_bands : hint_range(2.0, 8.0, 1.0) = 4.0; // cel tone steps
uniform float shimmer_speed = 0.7;
uniform sampler2D rank_tex : filter_linear; // from card.gd's RankView
uniform float use_rank = 0.0; // 1 = replace printed corner ranks with rank_tex
uniform float print_inset : hint_range(0.7, 1.0) = 0.9; // print drawn this much smaller, centred
uniform float ink_wear : hint_range(0.0, 1.0) = 0.6;
uniform float stripes = 0.0; // 1 = Hazard warning stripes
uniform float irradiated = 0.0; // Fallout
uniform float frozen = 0.0; // Frostbite
uniform float burn = 0.0; // 0..1, Flame Hazard / Purge
uniform float glass = 0.0; // 1 = Glass card: cold tint, bevel, hairline cracks
uniform float shatter = 0.0; // 0..1, Glass breaking: cracks race across, then shards drop out
uniform float shed = 0.0; // 0..1, a spent special's paint burning off
uniform float sticky = 0.0; // 1 = Spilt Samogon glaze
uniform float ink_fleck_light = 1.0; // 1 = paper showing through, 0 = dark dirt
uniform float print_damage : hint_range(0.0, 2.0) = 1.0; // rare rubbed patches, chips, scratches

// carries modulate (game.gd dims cards via modulate.a) to the fragment stage
varying vec4 v_modulate;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) { // 0..1
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
		mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float sd_star5(vec2 p, float r, float rf) {
	const vec2 k1 = vec2(0.809016994375, -0.587785252292);
	const vec2 k2 = vec2(-k1.x, k1.y);
	p.x = abs(p.x);
	p -= 2.0 * max(dot(k1, p), 0.0) * k1;
	p -= 2.0 * max(dot(k2, p), 0.0) * k2;
	p.x = abs(p.x);
	p.y -= r;
	vec2 ba = rf * vec2(-k1.y, k1.x) - vec2(0.0, 1.0);
	float h = clamp(dot(p, ba) / dot(ba, ba), 0.0, r);
	return length(p - ba * h) * sign(p.y * ba.x - p.x * ba.y);
}

// Ragged blobs, one in a few cells. `odds` = share of cells with one.
// Returns 0..1 coverage, `hard` sharpens the rim.
float blobs(vec2 p, float cells, float odds, float rmin, float rmax, float hard) {
	float best = 0.0;
	vec2 cell = floor(p * cells);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 id = cell + vec2(float(x), float(y));
			if (hash(id * 1.37 + 4.1) > odds) {
				continue;
			}
			vec2 centre = (id + vec2(hash(id + 1.7), hash(id + 9.2))) / cells;
			float r = mix(rmin, rmax, hash(id + 5.3));
			vec2 d = p - centre;
			float a = hash(id + 2.9) * 6.283;
			d = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * d;
			d.x *= mix(0.55, 1.0, hash(id + 7.7)); // some smeared long
			float ragged = (vnoise(p * 45.0) - 0.5) * 0.45 + (vnoise(p * 11.0) - 0.5) * 0.7;
			float len = length(d) * (1.0 + ragged);
			best = max(best, 1.0 - smoothstep(r * mix(0.5, 0.92, hard), r, len));
		}
	}
	return best;
}

// Short hairline scratches, about one per cell at a random angle. 0..1 coverage.
float hairlines(vec2 p, float cells, float odds) {
	float best = 0.0;
	vec2 g = p * cells;
	vec2 cell = floor(g);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 id = cell + vec2(float(x), float(y));
			if (hash(id * 2.31 + 0.7) > odds) {
				continue;
			}
			vec2 d = g - (id + vec2(hash(id + 1.3), hash(id + 2.7)));
			float a = hash(id + 4.1) * 3.1416;
			vec2 dir = vec2(cos(a), sin(a));
			float len = mix(0.4, 1.3, hash(id + 5.9));
			float along = dot(d, dir) / len;
			float across = abs(dot(d, vec2(-dir.y, dir.x)));
			float line = (1.0 - smoothstep(0.0, 0.045, across)) * step(abs(along), 1.0);
			best = max(best, line * (1.0 - abs(along)) * mix(0.5, 1.0, hash(id + 7.3)));
		}
	}
	return best;
}

// Voronoi shards: x = distance to the nearest crack, y/z = that shard's random values.
vec3 shards(vec2 p, float cells) {
	vec2 g = floor(p * cells);
	vec2 f = fract(p * cells);
	float d1 = 8.0;
	float d2 = 8.0;
	vec2 id = g;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x), float(y));
			vec2 c = o + vec2(hash(g + o), hash(g + o + 3.1));
			float d = length(c - f);
			if (d < d1) {
				d2 = d1;
				d1 = d;
				id = g + o;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return vec3(d2 - d1, hash(id + 7.7), hash(id + 1.9));
}

// 1 = ink, 0 = paper
float ink_at(sampler2D t, vec2 a) {
	vec3 c = texture(t, a).rgb;
	return 1.0 - smoothstep(0.55, 0.8, min(c.r, min(c.g, c.b)));
}

// Char front shared by `burn` (whole card) and `shed` (special paint only).
// Behind the front the caller cuts away, on it an ember line, ahead a scorch.
float char_noise(vec2 nuv) { return vnoise(nuv * 5.0) * 0.65 + vnoise(nuv * 17.0) * 0.35; }
vec3 char_front(vec3 col, float n, float t, float scorch) {
	if (n < t)
		return mix(vec3(1.0, 0.78, 0.25), vec3(0.9, 0.25, 0.05), clamp((t - n) / 0.05, 0.0, 1.0));
	return col * (1.0 - scorch * (1.0 - smoothstep(t, t + 0.12, n)));
}

void vertex() {
	v_modulate = COLOR;
}

void fragment() {
	// card.gd pads the quad so UV runs past 0..1. The tilted card grows into that margin.
	vec2 c = UV - 0.5;
	vec3 p = vec3(c, 0.0);

	float sx = sin(-rot_x);
	float cx = cos(-rot_x);
	float sy = sin(-rot_y);
	float cy = cos(-rot_y);
	p = vec3(p.x * cy + p.z * sy, p.y, -p.x * sy + p.z * cy); // yaw
	p = vec3(p.x, p.y * cx - p.z * sx, p.y * sx + p.z * cx); // pitch

	float depth = p.z; // + = tipped toward you
	float w = cam_dist / (cam_dist - p.z); // perspective divide
	vec2 uv = p.xy * w + 0.5;

	// Bend: the surface bulges, inverted by fixed-point iteration.
	if (bend != 0.0) {
		vec2 q = uv - 0.5;
		vec2 src = q;
		for (int i = 0; i < 3; i++) {
			float z = bend * (1.0 - 4.0 * src.y * src.y);
			src = q * (cam_dist - z) / cam_dist;
		}
		uv = src + 0.5;
	}

	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		COLOR = vec4(0.0);
	} else {
		vec4 tex = texture(TEXTURE, uv);
		// Inset print: the printed art is drawn smaller so it clears the frames and
		// edge wear. The margin is plain card stock.
		if (face > 0.5) {
			vec2 iuv = (uv - 0.5) / print_inset + 0.5;
			const float CROP = 0.022;
			bool in_print = all(greaterThan(iuv, vec2(CROP))) && all(lessThan(iuv, vec2(1.0 - CROP)));
			tex.rgb = in_print ? texture(TEXTURE, iuv).rgb : vec3(1.0);
			// Corner ranks in the game font: paper over the printed glyph (same box on every
			// face), then lay rank_tex in. Done before ink wear so they wear too.
			if (use_rank > 0.5) {
				const vec2 BOX_MIN = vec2(10.0 / 500.0, 10.0 / 726.0);
				const vec2 BOX_SIZE = vec2(82.0 / 500.0, 76.0 / 726.0);
				vec2 a = (iuv - BOX_MIN) / BOX_SIZE;
				vec2 b = (vec2(1.0) - iuv - BOX_MIN) / BOX_SIZE; // bottom-right, rotated 180
				// the printed Q's tail pokes past the box, paper over it too
				const vec2 TAIL_MIN = vec2(70.0 / 500.0, 84.0 / 726.0);
				const vec2 TAIL_MAX = vec2(92.0 / 500.0, 93.0 / 726.0);
				vec2 flip = vec2(1.0) - iuv;
				if ((all(greaterThan(iuv, TAIL_MIN)) && all(lessThan(iuv, TAIL_MAX)))
						|| (all(greaterThan(flip, TAIL_MIN)) && all(lessThan(flip, TAIL_MAX)))) {
					tex.rgb = vec3(1.0);
				}
				for (int k = 0; k < 2; k++) {
					vec2 r = k == 0 ? a : b;
					if (all(greaterThanEqual(r, vec2(0.0))) && all(lessThanEqual(r, vec2(1.0)))) {
						vec4 g = texture(rank_tex, r);
						tex.rgb = mix(vec3(1.0), g.rgb, g.a);
					}
				}
			}
		}
		// Worn print: ink fades in hard-edged patches, picks up flecks and gets its
		// outlines chewed, more where the card is more handled.
		if (face > 0.5) {
			vec2 iuv = uv + seed;
			float ink_m = 1.0 - smoothstep(0.55, 0.8, min(tex.r, min(tex.g, tex.b)));
			float handled = vnoise(iuv * 2.2 + 7.3); // 0 = pristine, 1 = rubbed
			// Corner indices stay readable: wear and damage ease off there.
			vec2 cuv = (uv - 0.5) / print_inset + 0.5;
			vec2 cflip = vec2(1.0) - cuv;
			const vec2 IDX_MIN = vec2(0.015, 0.01);
			const vec2 IDX_MAX = vec2(0.2, 0.21);
			float corner = max(
				step(IDX_MIN.x, cuv.x) * step(cuv.x, IDX_MAX.x) * step(IDX_MIN.y, cuv.y) * step(cuv.y, IDX_MAX.y),
				step(IDX_MIN.x, cflip.x) * step(cflip.x, IDX_MAX.x) * step(IDX_MIN.y, cflip.y) * step(cflip.y, IDX_MAX.y));
			float wear = clamp(ink_wear * mix(0.35, 1.6, handled), 0.0, 1.0) * mix(1.0, 0.55, corner);
			float patchy = step(0.55, vnoise(iuv * 9.0) * 0.6 + vnoise(iuv * 30.0) * 0.4);
			vec3 c = tex.rgb;
			vec3 faded_c = mix(c, vec3(dot(c, vec3(0.299, 0.587, 0.114))), 0.4) * 0.75 + vec3(0.2, 0.17, 0.13);
			c = mix(c, faded_c, patchy * wear);
			// rotated so specks don't line up on the noise grid
			vec2 fp = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * iuv * 70.0;
			fp += vec2(vnoise(iuv * 18.0), vnoise(iuv * 18.0 + 3.1)) * 2.5;
			float fleck = step(1.0 - wear * 0.36, vnoise(fp) * 0.75 + vnoise(fp * 2.3) * 0.25);
			c = mix(c, mix(c * 0.55, vec3(0.86, 0.81, 0.68), ink_fleck_light), fleck * 0.8);
			// chew outlines: ink next to paper is an edge
			vec2 auv = (uv - 0.5) / print_inset + 0.5;
			vec2 step_uv = vec2(2.5 / 500.0, 2.5 / 726.0) / print_inset;
			float around = min(min(ink_at(TEXTURE, auv + vec2(step_uv.x, 0.0)), ink_at(TEXTURE, auv - vec2(step_uv.x, 0.0))),
				min(ink_at(TEXTURE, auv + vec2(0.0, step_uv.y)), ink_at(TEXTURE, auv - vec2(0.0, step_uv.y))));
			float edge = ink_m * (1.0 - around);
			vec2 bp = mat2(vec2(0.6, -0.8), vec2(0.8, 0.6)) * iuv * 130.0 + vec2(vnoise(iuv * 25.0)) * 3.0;
			float bite = step(1.0 - wear * 0.75, vnoise(bp) * 0.7 + vnoise(iuv * 40.0) * 0.3);
			c = mix(c, vec3(1.0), step(0.5, edge) * bite);
			tex.rgb = mix(tex.rgb, c, ink_m);

			// Rare bigger damage: rubbed patches, chips down to bare stock, the odd scratch.
			if (print_damage > 0.0) {
				vec2 dp = vec2(uv.x, uv.y * 1.452) + seed; // card aspect, so blobs are round
				float spare = mix(1.0, 0.15, corner);
				float rub = blobs(dp, 1.8, 0.2 * print_damage, 0.045, 0.12, 0.0) * spare;
				vec3 paper = vec3(0.9, 0.86, 0.76);
				tex.rgb = mix(tex.rgb, mix(paper, tex.rgb, 0.14), rub * ink_m);
				float chip = blobs(dp + 31.7, 6.0, 0.05 * print_damage, 0.01, 0.024, 1.0);
				float rim = chip * (1.0 - chip) * 4.0 * spare; // peaks at the broken edge
				tex.rgb = mix(tex.rgb, vec3(0.66, 0.6, 0.5) * mix(0.9, 1.05, vnoise(dp * 90.0)), step(0.5, chip) * spare);
				tex.rgb = mix(tex.rgb, tex.rgb * 0.55, rim * 0.7);
				float h = hash(floor(seed * 7.0) + 0.37);
				if (h < 0.3 * print_damage) { // about a third of cards get one
					float a = hash(seed + 3.3) * 3.1416;
					vec2 dir = vec2(cos(a), sin(a));
					vec2 from = dp - seed - vec2(0.2 + 0.6 * hash(seed + 1.1), 0.3 + 0.85 * hash(seed + 2.2));
					float along = dot(from, dir);
					float across = abs(dot(from, vec2(-dir.y, dir.x)) + sin(along * 9.0) * 0.006);
					float run = step(abs(along), 0.12 + 0.2 * hash(seed + 4.4));
					float broken = step(0.4, vnoise(vec2(along * 60.0, h * 50.0)));
					float scratch = (1.0 - smoothstep(0.0012, 0.0032, across)) * run * broken;
					tex.rgb = mix(tex.rgb, paper, scratch * max(ink_m, 0.35) * spare);
				}
			}
		}

		vec3 art = tex.rgb; // untinted print, for the frames
		// distance in from a rounded-rect edge
		vec2 q = abs(uv - 0.5) - (0.5 - 0.08);
		float edge_dist = 0.08 - length(max(q, 0.0)) - min(max(q.x, q.y), 0.0);

		// Shared wear: grime blotches, foxing spots, chipped edges.
		vec2 nuv = uv + seed;
		// a spent special: the char front eats the family paint only
		float shed_n = char_noise(nuv);
		float shed_t = shed * 1.25 - 0.1;
		bool paint_on = special > 0.5 && (shed <= 0.0 || shed_n >= shed_t - 0.05);
		float grime = step(0.62, vnoise(nuv * 3.5) * 0.7 + vnoise(nuv * 15.0) * 0.3);
		float fox = step(0.9, vnoise(nuv * 18.0)) * step(0.5, vnoise(nuv * 4.0));
		float chip = step(0.72, vnoise(nuv * 24.0)) * step(edge_dist, 0.032);
		// aged card stock in 3 cel bands
		float plv = floor(clamp(uv.x * 0.55 + (1.0 - uv.y) * 0.45, 0.0, 0.999) * 3.0) / 2.0;
		vec3 paper = mix(vec3(0.78, 0.71, 0.55), vec3(0.93, 0.88, 0.74), plv);
		paper *= 1.0 - 0.08 * grime;
		paper = mix(paper, vec3(0.62, 0.46, 0.28), fox * 0.5);
		paper *= 1.0 - 0.3 * (1.0 - smoothstep(0.0, 0.04, edge_dist));

		if (trump > 0.5 || joker > 0.5) {
			bool gold = joker > 0.5;
			// Cel-shaded rusted copper (trump) / tarnished gold (Joker), multiplied onto the art
			// so pips stay legible.
			float ramp = uv.x * 0.55 + (1.0 - uv.y) * 0.45;
			ramp += 0.12 * sin(TIME * 1.6 + (uv.x - uv.y) * 5.0);
			float lv = floor(clamp(ramp, 0.0, 0.999) * gold_bands) / (gold_bands - 1.0);
			vec3 tone = gold ? mix(vec3(0.80, 0.52, 0.10), vec3(1.0, 0.92, 0.55), lv)
				: mix(vec3(0.62, 0.26, 0.10), vec3(1.0, 0.74, 0.52), lv);
			// Rust: hard-edged patches, heavier toward the edges. Lit by the same bands as the
			// metal and mottled, with a dark corroded rim, so it reads as part of the surface.
			float n = vnoise(nuv * 7.0) * 0.65 + vnoise(nuv * 19.0) * 0.35;
			// creeps in from the edges, only the odd spot out in the middle
			float thr = (gold ? 0.8 : 0.76) - (0.14 - min(edge_dist, 0.14)) * 2.4;
			float rust = step(thr, n);
			float rust_rim = step(thr - 0.025, n) - rust;
			vec3 patch = gold ? vec3(0.50, 0.44, 0.22) : vec3(0.50, 0.24, 0.12);
			patch *= mix(0.78, 1.12, lv) * mix(0.85, 1.1, vnoise(nuv * 60.0));
			tone = mix(tone, patch, rust * mix(0.55, 0.85, vnoise(nuv * 23.0)));
			tone *= 1.0 - 0.3 * rust_rim;
			tex.rgb *= tone;
			// Red ink sits in the metal, not on it: the light bands shade it (copper and gold
			// barely move the red channel, so multiplying alone left it flat) and it takes on
			// some of the metal's tint.
			float redness = clamp((art.r - max(art.g, art.b)) * 2.0, 0.0, 1.0);
			vec3 red_ink = art * mix(vec3(1.0), tone, 0.5) * mix(0.6, 1.05, lv);
			red_ink = mix(red_ink, vec3(dot(red_ink, vec3(0.3, 0.59, 0.11))) * tone * 1.3, 0.2);
			tex.rgb = mix(tex.rgb, red_ink, redness);
			// Small wear on the bare metal: hairline scratches and pits.
			vec2 mp = vec2(uv.x, uv.y * 1.452) + seed;
			float scratches = max(hairlines(mp, 9.0, 0.5), hairlines(mp + 17.3, 22.0, 0.35) * 0.7) * (1.0 - rust);
			float pit = step(0.9, vnoise(mp * 140.0)) * step(0.55, vnoise(mp * 9.0));
			tex.rgb = mix(tex.rgb, tex.rgb * 1.35 + 0.06, scratches * 0.6);
			tex.rgb *= 1.0 - 0.35 * pit;
			// matte: rust and printed ink don't mirror the light like bare metal
			// red is a thin glaze, so it keeps a little more shine than black ink
			float matte = max(rust, (1.0 - smoothstep(0.55, 0.8, min(art.r, min(art.g, art.b)))) * (0.75 - 0.35 * redness));

			// Two-tone frame, multiplied so corner ranks show through.
			if (edge_dist < 0.045) {
				vec3 frame = gold
					? (edge_dist < 0.015 ? vec3(0.45, 0.28, 0.04) : vec3(1.0, 0.80, 0.25))
					: (edge_dist < 0.015 ? vec3(0.38, 0.14, 0.05) : vec3(0.90, 0.50, 0.28));
				tex.rgb = art * mix(frame, patch * 0.9, rust * 0.7);
			}

			// Glint: a fat stripe and a thin one sweep across, then pause.
			float d = mod((uv.x + uv.y) * 0.5 - TIME * shimmer_speed, 1.7) - 0.5;
			float glint = max(step(abs(d), 0.07), step(abs(d + 0.14), 0.02));
			vec3 glint_col = gold ? vec3(1.0, 0.98, 0.82) : vec3(1.0, 0.86, 0.72);
			tex.rgb = mix(tex.rgb, glint_col, glint * mix(0.7, 0.12, matte));
			// scratches flash as the glint's wider glow passes them
			float glow = 1.0 - smoothstep(0.0, 0.22, abs(d));
			tex.rgb = mix(tex.rgb, glint_col, scratches * glow * 0.8);
		} else if (face < 0.5) {
			// Procedural card back: brick-red print, border, lattice, star medallion.
			vec2 P = (uv - 0.5) * vec2(1.0, 1.452); // 500x726 aspect
			float ink = 0.0;
			if (back_procedural < 0.5) {
				// back texture's darkness becomes brick-red ink
				ink = clamp((1.0 - dot(art, vec3(0.299, 0.587, 0.114))) * 1.5, 0.0, 1.0);
			} else {
			ink = step(0.05, edge_dist) * step(edge_dist, 0.085);
			ink = max(ink, step(0.1, edge_dist) * step(edge_dist, 0.11));
			float rr = length(P);
			if (edge_dist > 0.125 && rr > 0.27) { // lattice, cleared around the medallion
				vec2 g = abs(fract(vec2(P.x + P.y, P.x - P.y) * 7.0) - 0.5);
				ink = max(ink, step(min(g.x, g.y), 0.06));
			}
			ink = max(ink, step(0.235, rr) * step(rr, 0.255));
			ink = max(ink, step(sd_star5(vec2(P.x, -P.y + 0.012), 0.19, 0.45), 0.0));
			}
			// same wear as the face ink
			vec3 brick = vec3(0.55, 0.16, 0.12) * (1.0 - 0.15 * grime);
			float patchy = step(0.55, vnoise(nuv * 9.0) * 0.6 + vnoise(nuv * 30.0) * 0.4);
			brick = mix(brick, vec3(0.5, 0.27, 0.21), patchy * ink_wear);
			float fleck = step(1.0 - ink_wear * 0.25, vnoise(nuv * 70.0));
			brick = mix(brick, mix(brick * 0.55, paper, ink_fleck_light), fleck * 0.8);
			tex.rgb = mix(paper, brick, ink);
		} else {
			tex.rgb *= paper;
			// Special frame in family paint, chipped at the edges.
			if (paint_on && edge_dist < 0.045 && chip < 0.5) {
				vec3 paint = edge_dist < 0.015 ? family_outline : family_color;
				if (stripes > 0.5 && edge_dist >= 0.015) // Hazards: stripes
					paint = mix(family_color, family_outline, step(0.5, fract((uv.x * 0.69 + uv.y) * 9.0)));
				paint *= 1.0 - 0.15 * grime;
				// Paint goes under the print so corner ranks survive dark frames. Ink too close
				// to the paint colour flips to light stock or soot.
				float ink_m = 1.0 - smoothstep(0.55, 0.8, min(art.r, min(art.g, art.b)));
				vec3 ink = art;
				float paint_l = dot(paint, vec3(0.299, 0.587, 0.114));
				if (distance(ink, paint) < 0.45) {
					ink = paint_l < 0.35 ? vec3(0.86, 0.81, 0.68) : vec3(0.1, 0.08, 0.06);
				} else if (paint_l < 0.25) {
					ink = mix(ink, vec3(1.0, 0.8, 0.7), 0.45); // red on soot: lift it
				}
				tex.rgb = mix(paint, ink, ink_m);
				if (shed > 0.0)
					tex.rgb = char_front(tex.rgb, shed_n, shed_t, 0.5);
			}
		}

		// Glass: no paper. A clear slab with the print frosted into it, bevelled edges that
		// catch the light, hairline cracks and a quick cold glint.
		if (glass > 0.5 && face > 0.5) {
			vec2 gp = vec2(uv.x, uv.y * 1.452) + seed;
			float ink = 1.0 - smoothstep(0.55, 0.8, min(art.r, min(art.g, art.b)));
			// cut in, so the groove's top-left wall is shaded and the bottom-right one lit
			vec2 auv = (uv - 0.5) / print_inset + 0.5;
			vec2 st = vec2(2.0 / 500.0, 2.0 / 726.0) / print_inset;
			float wall_dark = clamp(ink - ink_at(TEXTURE, auv - st), 0.0, 1.0);
			float wall_lit = clamp(ink - ink_at(TEXTURE, auv + st), 0.0, 1.0);
			float red = clamp((art.r - max(art.g, art.b)) * 2.0, 0.0, 1.0);
			vec3 etch = mix(vec3(0.84, 0.9, 0.93), vec3(1.0, 0.76, 0.78), red); // suits keep a hint of colour
			vec3 col = mix(vec3(0.66, 0.8, 0.83), etch, ink * 0.9);
			float a = mix(0.3 + 0.1 * vnoise(gp * 3.0), 0.85, ink); // frosted haze, solid etching
			col = col * (1.0 - 0.4 * wall_dark) + 0.3 * wall_lit;
			a += 0.15 * (wall_dark + wall_lit);
			// slab thickness: the edges facing the light glow, the far ones go dark. Tilt moves the light
			vec2 light = normalize(vec2(-1.0, -1.0) + vec2(rot_y, -rot_x) * 3.0);
			float bevel = 1.0 - smoothstep(0.0, 0.022, edge_dist);
			float facing = step(0.0, dot(uv - 0.5, light));
			col = mix(col, mix(col * 0.55, vec3(0.92, 0.98, 1.0), facing), bevel * 0.8);
			a = max(a, bevel * 0.75);
			// Name label: a faint frosted strip where the nameplate would be, clearing the pips,
			// with the name etched like the rest of the print
			vec2 pr = vec2(abs(uv.x - 0.5), abs(uv.y - 0.905));
			if (min(0.43 - pr.x, 0.062 - pr.y) + (vnoise(nuv * 45.0) - 0.5) * 0.01 > 0.0) {
				float name_a = 0.0;
				vec2 tuv = (uv - vec2(0.07, 0.83)) / vec2(0.86, 0.15);
				if (all(greaterThanEqual(tuv, vec2(0.0))) && all(lessThanEqual(tuv, vec2(1.0))))
					name_a = texture(name_tex, tuv).a;
				col = mix(vec3(0.74, 0.85, 0.88) * mix(0.94, 1.0, vnoise(gp * 40.0)), vec3(0.9, 0.95, 0.97), name_a);
				a = mix(0.34, 0.85, name_a);
			}
			// Hazard stripes shrink to a thin band along the top
			if (uv.y < 0.035 && edge_dist > 0.006) {
				col = mix(family_color, family_outline, step(0.5, fract((uv.x * 0.69 + uv.y) * 9.0)));
				a = 0.9;
			}
			float cracks = hairlines(gp, 5.0, 0.4);
			col = mix(col, vec3(0.92, 0.98, 1.0), cracks * 0.6);
			a = max(a, cracks * 0.6);
			float gd = mod((uv.x - uv.y) * 0.6 - TIME * 1.1, 2.2) - 0.5;
			float glint = max(step(abs(gd), 0.035), step(abs(gd + 0.09), 0.012));
			col = mix(col, vec3(0.92, 0.99, 1.0), glint * 0.6);
			a = max(a, glint * 0.5);
			tex.rgb = col;
			tex.a *= a;
		}

		// Special nameplate: a ragged paint strip across the bottom.
		if (paint_on && face > 0.5 && joker < 0.5 && glass < 0.5) { // Glass etches its name instead
			vec2 r = vec2(abs(uv.x - 0.5), abs(uv.y - 0.905));
			float inside = min(0.43 - r.x, 0.075 - r.y) + (vnoise(nuv * 45.0) - 0.5) * 0.01;
			if (inside > 0.0) {
				float worn = step(0.86, vnoise(nuv * 40.0));
				// Hazard plates use the stripes' black so the name reads
				vec3 plate_col = stripes > 0.5 ? family_outline * 1.6 + 0.04 : family_color * 0.85;
				tex.rgb = mix(plate_col * (1.0 - 0.15 * grime), art * paper, worn);
				tex.a = 1.0;
			}
			// name text (NameView 430x109 on a 500x726 card)
			vec2 tuv = (uv - vec2(0.07, 0.83)) / vec2(0.86, 0.15);
			if (all(greaterThanEqual(tuv, vec2(0.0))) && all(lessThanEqual(tuv, vec2(1.0)))) {
				vec4 t = texture(name_tex, tuv);
				tex.rgb = mix(tex.rgb, t.rgb, t.a * (1.0 - 0.6 * step(0.86, vnoise(nuv * 40.0))));
				tex.a = max(tex.a, t.a);
				inside = max(inside, t.a);
			}
			if (shed > 0.0 && inside > 0.0)
				tex.rgb = char_front(tex.rgb, shed_n, shed_t, 0.5);
		}

		// --- Hazard statuses ---------------------------
		if (irradiated > 0.5) { // Fallout: green, pulsing
			float pulse = 0.75 + 0.25 * sin(TIME * 3.0);
			float blot = smoothstep(0.45, 0.7, vnoise(nuv * 4.0) * 0.7 + vnoise(nuv * 13.0) * 0.3);
			vec3 sick = vec3(0.55, 0.85, 0.18);
			tex.rgb = mix(tex.rgb, tex.rgb * vec3(0.75, 1.0, 0.55), 0.35);
			tex.rgb = mix(tex.rgb, sick, blot * 0.45 * pulse);
			tex.rgb += sick * (1.0 - smoothstep(0.0, 0.05, edge_dist)) * 0.35 * pulse;
		}
		if (frozen > 0.5) { // Frostbite: frost from the edges
			float fr = 1.0 - smoothstep(0.0, 0.16, edge_dist + (vnoise(nuv * 18.0) - 0.5) * 0.06);
			tex.rgb = mix(tex.rgb, vec3(0.78, 0.88, 1.0), 0.18);
			tex.rgb = mix(tex.rgb, vec3(0.9, 0.96, 1.0), fr * 0.75);
			tex.rgb += step(0.72, vnoise(nuv * 45.0)) * fr * 0.15;
		}
		if (sticky > 0.5) { // Spilt Samogon: amber glaze and drips
			float drip = step(uv.y, 0.12 + 0.3 * vnoise(vec2(uv.x * 11.0 + seed.x, 0.5)) * step(0.4, vnoise(vec2(uv.x * 23.0, 1.5))));
			float puddle = smoothstep(0.55, 0.75, vnoise(nuv * 3.0));
			vec3 amber = vec3(0.78, 0.5, 0.14);
			tex.rgb = mix(tex.rgb, tex.rgb * amber * 1.35, 0.3 + 0.35 * max(drip, puddle));
			tex.rgb += vec3(0.25, 0.2, 0.1) * step(0.9, vnoise(nuv * 30.0 + TIME * 0.2)) * max(drip, puddle);
		}
		if (shatter > 0.0) { // Glass breaking
			vec3 sh = shards(vec2(uv.x, uv.y * 1.452) + seed, 4.5);
			float crack = 1.0 - smoothstep(0.0, 0.035, sh.x);
			tex.rgb = mix(tex.rgb, vec3(0.93, 0.98, 1.0), crack * clamp(shatter * 4.0, 0.0, 1.0));
			tex.rgb *= 1.0 + 0.25 * (sh.z - 0.5) * step(0.2, shatter); // shards catch light differently
			tex.a *= 1.0 - step(0.3 + sh.y * 0.6, shatter);
		}
		if (burn > 0.0) { // burning away
			float n = char_noise(nuv);
			float t = burn * 1.25 - 0.1;
			if (n < t - 0.05)
				tex.a = 0.0;
			else
				tex.rgb = char_front(tex.rgb, n, t, 0.75);
		}

		// Tilt light: near half steps up a band, far half down, plus a sliding sheen.
		float tilt_amt = clamp(length(vec2(rot_x, rot_y)) * 4.0, 0.0, 1.0);
		tex.rgb *= 1.0 + 0.1 * tilt_amt * (step(0.04, depth) - step(depth, -0.04));
		float sheen_at = (uv.x + uv.y) * 0.5 - 0.5 - (rot_y - rot_x) * 1.6;
		float sheen = step(abs(sheen_at), 0.06) * tilt_amt;
		tex.rgb = mix(tex.rgb, vec3(1.0, 0.96, 0.86), sheen * (trump > 0.5 || joker > 0.5 ? 0.25 : 0.1));
		// Can't play: drained of colour and darkened.
		float grey = dot(tex.rgb, vec3(0.3, 0.59, 0.11));
		tex.rgb = mix(tex.rgb, vec3(grey) * vec3(0.62, 0.6, 0.55), clamp(invalid, 0.0, 1.0) * 0.8);
		COLOR = tex * v_modulate; // keep game.gd's dimming
	}
}
