shader_type canvas_item;

// The menu's background at Christmas (scripts/ui/menu/WaveMenuBG.gd, Seasonal.gd):
// a winter night worked out for every pixel. A sky with stars that twinkle,
// northern lights that sway (and brighten with the music), a moon, a shooting
// star now and then, two ranges of snowy mountains, mist, a far wood on a
// hill, snow falling far off. The near hills, the trees, the cabin and the rest
// are drawn over this by ChristmasScene.gd.
//
// "aspect" is the picture's width over its height; "look" moves the layers a
// little against each other (the pointer: -1..1); "beat" is the music's pulse.

uniform float aspect = 1.7778;
uniform vec2 look = vec2(0.0, 0.0);
uniform float beat = 0.0;
uniform float detail = 1.0; // 0: lighter (VR headsets, phones)

float hash1(float n) { return fract(sin(n) * 43758.5453123); }
float hash2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }

float noise1(float x) {
	float i = floor(x);
	float f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(hash1(i), hash1(i + 1.0), f);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

// noise in straight pieces: the mountains' flat faces
float lnoise1(float x) {
	float i = floor(x);
	return mix(hash1(i), hash1(i + 1.0), fract(x));
}

// sharp crests with straight sides: mountains
float ridge(float x) {
	float s = 0.0;
	float a = 0.5;
	float f = 1.0;
	for (int o = 0; o < 5; o++) {
		s += (1.0 - abs(2.0 * lnoise1(x * f + float(o) * 17.3) - 1.0)) * a;
		a *= 0.47;
		f *= 2.17;
	}
	return s / 0.92;
}

// the same range's broad shapes only: which way a whole face looks
float broad(float x) {
	return (1.0 - abs(2.0 * lnoise1(x) - 1.0)) * 0.5 + (1.0 - abs(2.0 * lnoise1(x * 2.17 + 17.3) - 1.0)) * 0.235;
}

// stars in a grid of cells: one star in some of them, each with its own twinkle
float stars(vec2 p, float cells, float t) {
	vec2 g = p * cells;
	vec2 c = floor(g);
	float r = hash2(c);
	vec2 at = vec2(hash2(c + 3.1), hash2(c + 7.7)) * 0.8 + 0.1;
	float d = length(fract(g) - at);
	float size = 0.035 + 0.06 * hash2(c + 11.0);
	float tw = 0.55 + 0.45 * sin(t * (0.6 + 2.2 * r) + r * 40.0);
	return step(0.62, r) * smoothstep(size, 0.0, d) * tw;
}

// one curtain of the northern lights: x how bright, y how far down it (0 its faint top, 1 its
// bright lower edge), in rays that drift along it
vec2 curtain(vec2 p, float n, float t) {
	float x = p.x * 1.15 + n * 2.3;
	float y0 = 0.05 + 0.07 * n + 0.05 * sin(x * 1.3 + t * 0.11 + n) + 0.028 * sin(x * 3.1 - t * 0.07 + n * 2.0) + 0.02 * sin(x * 0.45 + t * 0.05);
	float rays = noise1(p.x * 11.0 + t * 0.28 + n * 10.0) * 0.5 + noise1(p.x * 3.3 - t * 0.17 + n * 5.0) * 0.7;
	float fine = noise1(p.x * 47.0 - t * 0.6 + n * 3.0);
	float h = 0.3 * (0.5 + 0.6 * rays);
	float v = (p.y - y0) / h;
	float a = pow(clamp(v, 0.0, 1.0), 1.5) * smoothstep(1.0, 0.86, v);
	a *= (0.3 + 0.7 * rays) * (0.72 + 0.28 * fine) * (0.6 + 0.4 * sin(x * 0.7 + t * 0.2 + n * 1.7));
	return vec2(a, clamp(v, 0.0, 1.0));
}

void fragment() {
	float t = TIME;
	vec2 p = vec2(UV.x * aspect, UV.y); // y runs down: 0 the top of the picture, 1 the bottom

	// the sky
	vec3 col = mix(vec3(0.016, 0.027, 0.086), vec3(0.031, 0.082, 0.196), smoothstep(0.0, 0.3, p.y));
	col = mix(col, vec3(0.047, 0.141, 0.278), smoothstep(0.25, 0.55, p.y));
	col = mix(col, vec3(0.105, 0.29, 0.44), smoothstep(0.5, 0.85, p.y));
	vec2 sp = p + look * vec2(0.004, 0.002);
	if (p.y < 0.74) { // (lower down there is only mountain and snow)
		// a long faint band of dust and far stars across it
		float band = exp(-pow((sp.y - 0.52 + sp.x * 0.3) * 4.2, 2.0));
		col += vec3(0.1, 0.12, 0.26) * band * (0.25 + 0.5 * noise2(sp * 6.0)) * 0.6;
		float fade = smoothstep(0.78, 0.25, p.y);
		col += vec3(1.0, 0.97, 0.9) * stars(sp, 34.0, t) * fade;
		col += vec3(0.8, 0.88, 1.0) * stars(sp + 5.3, 62.0, t * 1.3) * fade * (0.5 + 0.9 * band);

		// northern lights: green along the lower edge, turning violet higher up
		float glowing = 1.0 + beat * 0.8;
		vec2 au = curtain(sp, 0.0, t);
		col += mix(vec3(0.55, 0.3, 0.95), vec3(0.2, 1.0, 0.55), smoothstep(0.25, 0.8, au.y)) * au.x * 0.85 * glowing;
		au = curtain(sp, 1.0, t * 0.9);
		col += mix(vec3(0.3, 0.4, 1.0), vec3(0.2, 0.9, 0.95), smoothstep(0.25, 0.8, au.y)) * au.x * 0.55 * glowing;
		if (detail > 0.5) {
			au = curtain(sp, 2.0, t * 1.1);
			col += mix(vec3(0.8, 0.25, 0.8), vec3(1.0, 0.4, 0.55), smoothstep(0.25, 0.8, au.y)) * au.x * 0.4 * glowing;
		}

	}

	// the moon, a little light round it
	vec2 mc = vec2(aspect * 0.4 + look.x * 0.006, 0.17 + look.y * 0.004);
	float md = length(p - mc);
	float mr = 0.058;
	col += vec3(0.55, 0.7, 1.0) * (0.3 * exp(-md * 9.0) + 0.14 * exp(-md * 3.0));
	float disc = smoothstep(mr + 0.002, mr - 0.002, md);
	if (disc > 0.0) {
		vec2 mp = (p - mc) / mr;
		float seas = noise2(mp * 2.3 + 4.0) * 0.6 + noise2(mp * 5.5 + 9.0) * 0.4;
		vec3 moon = mix(vec3(0.99, 0.99, 0.95), vec3(0.66, 0.71, 0.8), smoothstep(0.42, 0.75, seas));
		moon *= 1.0 - 0.3 * smoothstep(0.3, 1.2, length(mp - vec2(0.3, -0.3)));
		col = mix(col, moon, disc);
	}

	// a shooting star every so often
	float life = mod(t, 11.0);
	float which = floor(t / 11.0);
	if (life < 0.9 && detail > 0.5) {
		vec2 a = vec2(aspect * (0.15 + 0.6 * hash1(which * 3.7)), 0.05 + 0.2 * hash1(which * 9.1));
		vec2 dir = normalize(vec2(hash1(which * 5.3) > 0.5 ? 1.0 : -1.0, 0.45));
		vec2 head = a + dir * life * 0.55;
		vec2 q = p - head;
		float along = dot(q, -dir);
		float across = abs(dot(q, vec2(-dir.y, dir.x)));
		float streak = step(0.0, along) * smoothstep(0.16, 0.0, along) * smoothstep(0.0035, 0.0, across);
		col += vec3(1.0) * (streak + 0.6 * smoothstep(0.012, 0.0, length(q))) * (1.0 - life / 0.9);
	}

	// two ranges of mountains: snow on the peaks, the side away from the moon in shade
	// (no crest rises above 0.33 of the way down, and the snowy hill hides all below 0.81)
	if (p.y > 0.33 && p.y < 0.81) {
		for (int k = 0; k < 2; k++) {
			float fk = float(k);
			float x = p.x + look.x * (0.006 + 0.006 * fk);
			float sx = x * (1.25 + 0.55 * fk) + 3.1 + fk * 6.6;
			float amp = 0.34 - 0.13 * fk;
			float base = 0.69 + 0.03 * fk + look.y * 0.004;
			float r = ridge(sx);
			float top = base - amp * r * r;
			float below = p.y - top;
			float m = smoothstep(-0.0012, 0.0012, below);
			if (m > 0.0) {
				// which way the face looks (the moon is up on the left); the line between a lit
				// face and a shaded one leans away from the crest as it runs down
				float fx = sx + below * 0.55;
				float lit = smoothstep(-0.006, 0.006, broad(fx + 0.02) - broad(fx - 0.02));
				lit = mix(lit, smoothstep(-0.004, 0.004, ridge(sx + 0.004) - r), 0.25);
				float streak = lnoise1((x + below * (lit - 0.5) * 1.2) * 46.0 + fk * 9.0);
				vec3 rock = mix(vec3(0.07, 0.115, 0.23), vec3(0.2, 0.3, 0.47), lit) * (0.9 + 0.2 * streak) * (1.0 - 0.25 * fk);
				vec3 snow = mix(vec3(0.42, 0.55, 0.8), vec3(0.94, 0.97, 1.0), lit) * (0.95 + 0.07 * streak);
				// snow lies deeper on the higher peaks; its lower edge is ragged
				float cap = amp * (0.035 + 0.3 * r * r * r) * (0.55 + 0.9 * lnoise1(x * 37.0 + fk * 3.0) + 0.35 * streak);
				vec3 mcol = mix(snow, rock, smoothstep(cap * 0.85, cap, below));
				mcol = mix(mcol, vec3(0.1, 0.22, 0.37), smoothstep(0.03, 0.3, below) * 0.7); // (haze towards its foot)
				col = mix(col, mcol, m);
			}
			// mist lying in front of it
			if (p.y > 0.55) {
				float mist = noise2(vec2(x * 1.7 + t * 0.012 + fk * 4.0, p.y * 7.0)) * smoothstep(0.55, 0.7, p.y) * smoothstep(0.88, 0.72, p.y);
				col = mix(col, vec3(0.5, 0.66, 0.82), mist * 0.22);
			}
		}
	}

	// a far hill with a wood along it: the tops of the pines against the mist
	float hx = p.x + look.x * 0.016;
	float hill = 0.755 + 0.022 * sin(hx * 2.1 + 1.3) + 0.012 * sin(hx * 5.3 + 0.4) + look.y * 0.006;
	float cell = hx * 46.0;
	float id = floor(cell);
	float tree = max(0.0, 1.0 - abs(fract(cell) - 0.5) * 2.4) * (0.014 + 0.03 * hash1(id * 1.7)) * step(0.3, hash1(id * 4.1));
	float cell2 = hx * 71.0 + 0.37;
	tree = max(tree, max(0.0, 1.0 - abs(fract(cell2) - 0.5) * 2.6) * (0.01 + 0.018 * hash1(floor(cell2) * 2.9)));
	float wood = smoothstep(-0.001, 0.001, p.y - (hill - tree));
	vec3 woodcol = mix(vec3(0.05, 0.14, 0.17), vec3(0.62, 0.74, 0.88), smoothstep(0.004, -0.002, p.y - (hill - tree) - 0.004 + 0.008 * step(0.5, fract(cell))) * 0.45);
	col = mix(col, woodcol, wood);
	float ground = smoothstep(-0.001, 0.001, p.y - hill);
	vec3 snowfield = mix(vec3(0.2, 0.36, 0.52), vec3(0.1, 0.21, 0.33), smoothstep(hill, 1.0, p.y));
	snowfield += vec3(0.35, 0.45, 0.55) * smoothstep(0.006, 0.0, p.y - hill); // (its crest in the moonlight)
	col = mix(col, snowfield, ground);

	// snow falling far off, two depths (not in the lighter picture: drawn less often, it would jump)
	if (detail > 0.5) {
		for (int k = 0; k < 2; k++) {
			float fk = float(k);
			float cells = 26.0 + 22.0 * fk;
			vec2 g = vec2(p.x + 0.03 * sin(t * 0.4 + p.y * 9.0 + fk), p.y) * cells;
			g.y -= t * (1.5 + 1.1 * fk);
			g.x += t * 0.25;
			vec2 c = floor(g);
			float r = hash2(c + fk * 31.0);
			vec2 at = vec2(hash2(c + 1.3), hash2(c + 2.9)) * 0.7 + 0.15;
			float d = length(fract(g) - at);
			col += vec3(0.95, 0.98, 1.0) * step(0.7, r) * smoothstep(0.11 - 0.03 * fk, 0.0, d) * (0.55 - 0.15 * fk);
		}
	}

	// the corners fall away into the dark
	vec2 vq = (UV - 0.5) * vec2(1.0, 0.9);
	col *= 1.0 - 0.42 * smoothstep(0.42, 0.95, length(vq));
	COLOR = vec4(col, 1.0);
}
