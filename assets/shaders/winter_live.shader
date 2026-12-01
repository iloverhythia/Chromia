shader_type canvas_item;

// The Christmas menu's night as it is shown each frame (scripts/ui/menu/ChristmasScene.gd).
// Three ready-made pictures are put together, which costs next to nothing:
// "night" (the still picture, winter_bake.shader), "aurora" (the northern
// lights, a small picture redrawn 30 times a second, winter_aurora.shader)
// and "masks" (where the open sky, the ice and the stars are). The lights go
// over the open sky and, upside down and broken up, over the ice; the stars
// and the glints in the snow twinkle; a shooting star passes now and then.

uniform sampler2D night;
uniform sampler2D masks;
uniform sampler2D aurora;
uniform float aspect = 1.7778;
uniform float beat = 0.0;    // the music's pulse: the lights brighten with it
uniform float dim = 0.62;    // how much of the picture's light is let through: it sits behind the menu, which must stay easy to read

const float SHORE = 0.705;
const float MIRROR = 3.0;

float hash1(float n) { return fract(sin(n) * 43758.5453123); }
float hash2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }

void fragment() {
	float t = TIME;
	vec3 col = texture(night, UV).rgb;
	vec3 mk = texture(masks, UV).rgb;
	vec2 p = vec2(UV.x * aspect, UV.y);
	float glowing = 1.0 + beat * 0.8;

	if (mk.r > 0.004) {
		col += texture(aurora, vec2(UV.x, UV.y / SHORE)).rgb * mk.r * glowing;
		// a shooting star every so often
		float life = mod(t, 11.0);
		if (life < 0.9) {
			float which = floor(t / 11.0);
			vec2 a = vec2(aspect * (0.15 + 0.6 * hash1(which * 3.7)), 0.05 + 0.2 * hash1(which * 9.1));
			vec2 dir = normalize(vec2(hash1(which * 5.3) > 0.5 ? 1.0 : -1.0, 0.45));
			vec2 q = p - (a + dir * life * 0.55);
			float along = dot(q, -dir);
			float across = abs(dot(q, vec2(-dir.y, dir.x)));
			float streak = step(0.0, along) * smoothstep(0.18, 0.0, along) * smoothstep(0.003, 0.0, across);
			col += vec3(1.0) * (streak + 0.6 * smoothstep(0.012, 0.0, length(q))) * (1.0 - life / 0.9) * mk.r;
		}
	} else if (mk.g > 0.004) {
		// the same lights upside down in the ice, broken up by its unevenness
		float dd = p.y - SHORE;
		float qx = p.x + sin(dd * 420.0 + p.x * 23.0 + t * 0.5) * 0.004 * (1.0 + dd * 14.0);
		col += texture(aurora, vec2(qx / aspect, clamp((SHORE - dd * MIRROR) / SHORE, 0.0, 1.0))).rgb * mk.g * glowing * 0.75;
	}
	if (mk.b > 0.004) {
		// each star (and each glint in the snow) in its own time
		float h = hash2(floor(p * 80.0));
		col += vec3(1.0, 0.97, 0.92) * mk.b * (0.6 + 0.4 * sin(t * (1.2 + 3.0 * h) + h * 50.0));
	}

	// the corners fall away into the dark
	vec2 vq = (UV - 0.5) * vec2(1.0, 0.9);
	col *= 1.0 - 0.45 * smoothstep(0.38, 0.95, length(vq));
	// dimmed, and a touch deeper in the darks so it doesn't go grey
	col = mix(col * col * 1.15, col, 0.7) * dim;
	COLOR = vec4(col, 1.0);
}
