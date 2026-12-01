shader_type canvas_item;

// The Christmas menu's night, the part that holds still (scripts/ui/menu/ChristmasScene.gd).
// It is worked out ONCE into a picture, so it can afford to be detailed: a sky
// with the Milky Way, a moon with its seas and craters, thin clouds, three
// ranges of snowy mountains fading with distance, pines along the far shore of
// a frozen lake that mirrors all of it, and the snow in front.
//
// mode 0 gives the picture. mode 1 gives what the moving part needs to know
// about each pixel (winter_live.shader): red = open sky (the northern lights
// show there), green = ice (their reflection shows there), blue = things that
// twinkle (stars, glints in the snow).

uniform float aspect = 1.7778;
uniform float mode = 0.0;

const float SHORE = 0.705;  // how far down the picture the lake's far shore lies
const float MIRROR = 3.0;   // the lake is seen at a low angle: it mirrors three times its own depth of sky

float hash1(float n) { return fract(sin(n) * 43758.5453123); }
float hash2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }

float noise1(float x) {
	float i = floor(x);
	float f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(hash1(i), hash1(i + 1.0), f);
}

float lnoise1(float x) {
	float i = floor(x);
	return mix(hash1(i), hash1(i + 1.0), fract(x));
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int o = 0; o < 5; o++) {
		s += noise2(p) * a;
		p = p * 2.03 + vec2(13.7, 7.1);
		a *= 0.5;
	}
	return s / 0.96875;
}

// sharp crests with straight sides: a mountain range's outline
float ridge(float x) {
	float s = 0.0;
	float a = 0.5;
	float f = 1.0;
	for (int o = 0; o < 6; o++) {
		s += (1.0 - abs(2.0 * lnoise1(x * f + float(o) * 17.3) - 1.0)) * a;
		a *= 0.47;
		f *= 2.17;
	}
	return s / 0.93;
}

// the range's broad shapes only: which way a whole face looks
float broad(float x) {
	return (1.0 - abs(2.0 * lnoise1(x) - 1.0)) * 0.5 + (1.0 - abs(2.0 * lnoise1(x * 2.17 + 17.3) - 1.0)) * 0.235;
}

// stars in a grid of cells: one in some of them, most small, a few large
float stars(vec2 p, float cells) {
	vec2 g = p * cells;
	vec2 c = floor(g);
	vec2 at = vec2(hash2(c + 3.1), hash2(c + 7.7)) * 0.8 + 0.1;
	float d = length(fract(g) - at);
	float size = 0.03 + 0.09 * hash2(c + 11.0) * hash2(c + 5.0);
	return step(0.6, hash2(c)) * smoothstep(size, 0.0, d);
}

// the snow in front, the same line ChristmasPainter.gd stands its cabin and trees on
float ground(float x) {
	float px = x * 720.0;
	return (628.0 + 10.0 * sin(px * 0.006 + 0.8) + 6.0 * sin(px * 0.0021)) / 720.0;
}

// All that stands above the far shore: sky, moon, clouds, mountains, the wood.
// "open" comes back 1 where nothing is in front of the sky; "star" is how
// bright a twinkling star is there.
vec3 upper(vec2 p, out float open, out float star) {
	open = 1.0;
	// the sky: nearly black overhead, a cold glow towards the horizon
	float h = clamp(p.y / SHORE, 0.0, 1.2);
	vec3 col = mix(vec3(0.010, 0.016, 0.06), vec3(0.025, 0.06, 0.17), smoothstep(0.0, 0.45, h));
	col = mix(col, vec3(0.05, 0.15, 0.31), smoothstep(0.3, 0.75, h));
	col = mix(col, vec3(0.13, 0.33, 0.48), smoothstep(0.65, 1.05, h));
	// the Milky Way, slanting across: dust, a blush of violet, dark lanes, crowds of faint stars
	float bd = (p.y - 0.36) + (p.x - aspect * 0.5) * 0.28;
	float band = exp(-bd * bd * 22.0);
	float dust = fbm(p * vec2(3.0, 5.0) + 7.0);
	col += vec3(0.13, 0.14, 0.3) * band * (0.15 + 1.1 * dust * dust);
	col += vec3(0.22, 0.09, 0.26) * band * smoothstep(0.45, 0.8, fbm(p * 4.0 + 20.0)) * 0.3;
	col *= 1.0 - 0.3 * band * smoothstep(0.52, 0.78, fbm(p * 7.0 + 40.0));
	col += vec3(0.75, 0.82, 1.0) * stars(p + 9.0, 150.0) * (0.25 + 0.6 * band);
	col += vec3(1.0, 0.85, 0.7) * stars(p + 21.0, 95.0) * 0.3;
	float fade = smoothstep(SHORE, SHORE * 0.4, p.y);
	star = (1.5 * stars(p, 30.0) + stars(p + 5.3, 62.0) * (0.6 + band)) * fade;

	// the moon: light round it, a faint ring of ice in the air, seas and craters on it
	vec2 mc = vec2(aspect * 0.4, 0.17);
	float md = length(p - mc);
	float mr = 0.058;
	col += vec3(0.5, 0.66, 1.0) * (0.34 * exp(-md * 9.0) + 0.16 * exp(-md * 2.6));
	col += vec3(0.5, 0.6, 0.9) * 0.045 * exp(-pow((md - mr * 3.3) * 60.0, 2.0));
	float disc = smoothstep(mr + 0.0015, mr - 0.0015, md);
	if (disc > 0.0) {
		vec2 mp = (p - mc) / mr;
		vec3 moon = mix(vec3(1.0, 0.99, 0.94), vec3(0.6, 0.66, 0.76), smoothstep(0.42, 0.66, fbm(mp * 1.9 + 4.0)));
		vec2 cg = mp * 4.2;
		vec2 cc = floor(cg);
		float cr = 0.12 + 0.2 * hash2(cc + 8.0);
		float cd = length(fract(cg) - (vec2(hash2(cc + 1.7), hash2(cc + 4.2)) * 0.5 + 0.25));
		float crater = step(0.45, hash2(cc));
		moon *= 1.0 - 0.14 * crater * smoothstep(cr, cr * 0.7, cd);
		moon += 0.07 * crater * smoothstep(0.035, 0.0, abs(cd - cr));
		moon *= 1.0 - 0.38 * smoothstep(0.3, 1.3, length(mp - vec2(-0.25, -0.3)));
		col = mix(col, moon, disc);
		star *= 1.0 - disc;
		open *= 1.0 - disc;
	}

	// thin clouds high up, silvered where they pass near the moon
	float cl = smoothstep(0.52, 0.82, fbm(vec2(p.x * 1.1 + 2.0, p.y * 6.0))) * smoothstep(0.02, 0.12, p.y) * smoothstep(0.5, 0.3, p.y);
	col = mix(col, mix(vec3(0.05, 0.08, 0.18), vec3(0.5, 0.58, 0.78), exp(-md * 3.0)), cl * 0.26);
	star *= 1.0 - cl * 0.8;
	open *= 1.0 - cl * 0.3;

	// three ranges of mountains, the farthest first: each paler and bluer than the one in front
	for (int k = 0; k < 3; k++) {
		float fk = float(k);
		float sx = p.x * (0.9 + 0.45 * fk) + 3.1 + fk * 6.6;
		float amp = 0.3 - 0.07 * fk;
		float base = 0.64 + 0.03 * fk;
		float r = ridge(sx);
		float top = base - amp * pow(r, 2.4) * 1.25;
		float d = p.y - top;
		float m = smoothstep(-0.0008, 0.0008, d);
		if (m > 0.0) {
			// which way the face looks (the moon is up on the left); the line between a lit face
			// and a shaded one leans away from the crest as it runs down
			float fx = sx + d * 0.55;
			float lit = smoothstep(-0.0035, 0.0035, broad(fx + 0.02) - broad(fx - 0.02));
			// the rock itself: rough, streaked down the slope, creased
			float rough = fbm(vec2(p.x * 26.0 + d * 8.0 * (lit - 0.5), d * 46.0) + fk * 11.0);
			float crease = 1.0 - abs(2.0 * noise2(vec2(p.x * 14.0 - d * 18.0 * (lit - 0.5), d * 22.0) + fk * 5.0) - 1.0);
			lit = clamp(lit * 0.86 + (rough - 0.5) * 0.36 + 0.06, 0.0, 1.0);
			vec3 rock = mix(vec3(0.03, 0.05, 0.12), vec3(0.2, 0.28, 0.44), lit) * (0.8 + 0.4 * rough);
			rock *= 1.0 - 0.25 * smoothstep(0.75, 0.98, crease);
			vec3 snow = mix(vec3(0.22, 0.34, 0.66), vec3(0.97, 0.99, 1.0), lit) * (0.92 + 0.12 * rough);
			// snow: deep on the high peaks with a ragged lower edge, and lying in the gullies below
			float cap = amp * (0.03 + 0.26 * r * r * r) * (0.5 + rough + 0.5 * lnoise1(p.x * 37.0 + fk * 3.0));
			float gully = smoothstep(0.6, 0.78, fbm(vec2(p.x * 40.0, d * 14.0) + fk * 3.0)) * smoothstep(amp * 0.7, 0.0, d) * 0.75;
			vec3 mcol = mix(rock, snow, max(smoothstep(cap, cap * 0.8, d), gully));
			mcol += vec3(0.2, 0.42, 0.4) * smoothstep(0.005, 0.0, d) * 0.3; // (its crest, lit from the sky behind)
			float haze = (0.4 - 0.17 * fk) + smoothstep(0.0, 0.3, d) * 0.32;
			mcol = mix(mcol, vec3(0.08, 0.2, 0.34), clamp(haze, 0.0, 0.92));
			col = mix(col, mcol, m);
			open *= 1.0 - m;
			star *= 1.0 - m;
		}
		// mist lying at its foot
		float mist = fbm(vec2(p.x * 1.6 + fk * 4.0, p.y * 9.0)) * smoothstep(base - 0.1, base + 0.02, p.y);
		col = mix(col, vec3(0.42, 0.6, 0.78), mist * 0.17);
	}

	// pines along the far shore, two rows deep, snow on the side the moon is on
	for (int row = 0; row < 2; row++) {
		float fr = float(row);
		float cx = p.x * (58.0 + 36.0 * fr) + fr * 0.37;
		float id = floor(cx);
		float tall = (0.018 + 0.036 * hash1(id * 1.7 + fr * 9.0)) * (0.7 + 0.5 * noise1(p.x * 3.0 + fr * 5.0)) * (1.0 - 0.3 * fr);
		float foot = SHORE - 0.006 + 0.006 * fr;
		float up = (foot - p.y) / tall;                     // 0 its foot, 1 its tip
		float side = (fract(cx) - 0.5) * 2.0;               // -1..1 across it
		float width = (1.0 - up) * (0.7 + 0.3 * fract(up * 4.0)); // boughs in tiers
		float tree = step(0.0, up) * smoothstep(0.0, 0.08, width - abs(side)) * step(0.25, hash1(id * 4.1 + fr));
		vec3 green = mix(vec3(0.035, 0.1, 0.13), vec3(0.02, 0.06, 0.09), fr);
		green = mix(green, vec3(0.5, 0.63, 0.8), step(side, -0.05) * smoothstep(0.5, 0.75, fract(up * 4.0)) * 0.55);
		col = mix(col, green, tree);
		open *= 1.0 - tree;
		star *= 1.0 - tree;
	}
	// the snowy bank they stand on
	float bank = smoothstep(SHORE - 0.0075, SHORE - 0.006, p.y);
	col = mix(col, vec3(0.42, 0.55, 0.74), bank);
	open *= 1.0 - bank;
	star *= 1.0 - bank;
	return col;
}

void fragment() {
	vec2 p = vec2(UV.x * aspect, UV.y); // y runs down: 0 the top of the picture, 1 the bottom
	float open = 0.0;
	float star = 0.0;
	float ice = 0.0;
	vec3 col;
	if (p.y < SHORE) {
		col = upper(p, open, star);
	} else {
		// the frozen lake: everything above it again, upside down, a little wavy; streaks of
		// blown snow and fine cracks on the ice
		float dd = p.y - SHORE;
		float n = fbm(vec2(p.x * 9.0, dd * 90.0));
		float open2;
		float star2;
		vec3 mirror = upper(vec2(p.x + (n - 0.5) * 0.012 * (1.0 + dd * 20.0), SHORE - dd * MIRROR - (n - 0.5) * 0.01), open2, star2);
		float far = smoothstep(0.2, 0.0, dd);
		col = mix(mix(vec3(0.035, 0.09, 0.16), vec3(0.07, 0.17, 0.27), smoothstep(0.0, 0.16, dd)), mirror, 0.38 + 0.3 * far);
		float drift = smoothstep(0.56, 0.74, fbm(vec2(p.x * 2.4 + 5.0, dd * 60.0)));
		col = mix(col, vec3(0.55, 0.68, 0.85), drift * 0.5);
		col += vec3(0.5, 0.7, 0.9) * smoothstep(0.012, 0.0, abs(noise2(vec2(p.x * 7.0, dd * 40.0) + 3.0) - 0.5)) * 0.12 * (1.0 - drift);
		col *= 1.0 - 0.35 * smoothstep(0.012, 0.0, dd); // (the shore's shadow)
		ice = (0.5 + 0.4 * far) * (1.0 - drift * 0.8) * open2;
		star = star2 * 0.35 * (1.0 - drift);
	}

	// the snow in front: drifts, the crest catching the moon, glints
	float g = p.y - ground(p.x);
	float gm = smoothstep(-0.0012, 0.0012, g);
	if (gm > 0.0) {
		float n = fbm(vec2(p.x * 2.2, p.y * 7.0) + 3.0);
		vec3 snow = mix(vec3(0.66, 0.78, 0.95), vec3(0.2, 0.31, 0.53), smoothstep(0.0, 0.16, g));
		snow *= 0.86 + 0.3 * n;
		// long soft drifts, and their shaded sides
		float drifts = fbm(vec2(p.x * 1.3 + 9.0, p.y * 16.0));
		snow *= 0.9 + 0.2 * smoothstep(0.3, 0.7, drifts);
		snow += vec3(0.3, 0.32, 0.3) * smoothstep(0.012, 0.0, g);
		col = mix(col, snow, gm);
		ice *= 1.0 - gm;
		open *= 1.0 - gm;
		star = mix(star, stars(p * vec2(1.0, 1.6) + 31.0, 64.0) * 0.7, gm);
	}

	if (mode > 0.5) {
		COLOR = vec4(open, ice, star, 1.0);
	} else {
		// (a grain finer than a colour step, so the sky's slow fade doesn't show as bands)
		COLOR = vec4(col + (hash2(FRAGCOORD.xy) - 0.5) / 255.0, 1.0);
	}
}
