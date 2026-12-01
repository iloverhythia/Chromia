shader_type canvas_item;

// The Christmas menu's northern lights (scripts/ui/menu/ChristmasScene.gd).
// They are soft and slow, so they are worked out into a small picture of the
// sky alone, 30 times a second, however fast the menu itself runs;
// winter_live.shader lays that picture over the night (and, upside down, over
// the ice). The picture's height is the sky down to the lake's far shore.

uniform float aspect = 1.7778;
uniform float detail = 1.0;  // 0: lighter (headsets, phones, slow computers)

const float SHORE = 0.705;

float hash1(float n) { return fract(sin(n) * 43758.5453123); }
float hash2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }

float noise1(float x) {
	float i = floor(x);
	float f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(hash1(i), hash1(i + 1.0), f);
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
	float a = pow(clamp(v, 0.0, 1.0), 2.1) * smoothstep(1.0, 0.92, v);
	// clear bright rays with dark between them, not an even wash
	float ray = smoothstep(0.25, 0.95, rays);
	a *= (0.12 + 0.88 * ray) * (0.55 + 0.45 * fine) * (0.6 + 0.4 * sin(x * 0.7 + t * 0.2 + n * 1.7));
	return vec2(a, clamp(v, 0.0, 1.0));
}

// green along the lower edge, turning violet higher up; a blue one and a rose one behind
vec3 lights(vec2 p, float t) {
	vec2 au = curtain(p, 0.0, t);
	vec3 col = mix(vec3(0.55, 0.3, 0.95), vec3(0.2, 1.0, 0.55), smoothstep(0.25, 0.8, au.y)) * au.x * 1.25;
	au = curtain(p, 1.0, t * 0.9);
	col += mix(vec3(0.3, 0.4, 1.0), vec3(0.2, 0.9, 0.95), smoothstep(0.25, 0.8, au.y)) * au.x * 0.7;
	if (detail > 0.5) {
		au = curtain(p, 2.0, t * 1.1);
		col += mix(vec3(0.8, 0.25, 0.8), vec3(1.0, 0.4, 0.55), smoothstep(0.25, 0.8, au.y)) * au.x * 0.4;
	}
	return col;
}

void fragment() {
	COLOR = vec4(lights(vec2(UV.x * aspect, UV.y * SHORE), TIME), 1.0);
}
