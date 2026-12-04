extends CanvasLayer
# Drunk mod (Rhythia.mod_drunk), added by Game.gd: the picture sways, tilts
# and breathes, waves a little and is seen double. The cursor's half is in
# Cursor.gd (_drunk_step): it follows your aim late and loosely, overshooting
# and wandering. Both build up over the first seconds of the song, and the
# picture is still while the song is paused (so the pause screen can be read).
#
# VR: a CanvasLayer isn't drawn in a headset (only on the computer's screen),
# and moving the world in a headset makes people sick, so there it is only the
# cursor's half.

const SHADER := """
shader_type canvas_item;
uniform float t;
uniform float amt;
void fragment() {
	vec2 c = SCREEN_UV - 0.5;
	// a slow sway (tilt) and breathing (zoom), around the middle
	float a = (sin(t * 0.53) * 0.6 + sin(t * 0.21) * 0.4) * 0.045 * amt;
	float ca = cos(a);
	float sa = sin(a);
	c = vec2(c.x * ca - c.y * sa, c.x * sa + c.y * ca);
	c *= 1.0 - (0.5 + 0.5 * sin(t * 0.77)) * 0.035 * amt;
	c += vec2(sin(t * 0.37), cos(t * 0.29)) * 0.012 * amt;
	vec2 uv = c + 0.5;
	// waves
	uv.x += sin(uv.y * 7.0 + t * 1.6) * 0.0045 * amt;
	uv.y += cos(uv.x * 6.0 + t * 1.25) * 0.0045 * amt;
	// seen double: a second picture drifting around the first
	vec2 dbl = vec2(sin(t * 0.83), cos(t * 0.61)) * 0.016 * amt;
	vec3 one = texture(SCREEN_TEXTURE, uv).rgb;
	vec3 two = texture(SCREEN_TEXTURE, uv + dbl).rgb;
	COLOR = vec4(mix(one, two, 0.38 * min(amt, 1.0)), 1.0);
}
"""
const BUILD_S := 6.0 # seconds into the song to the full effect

var spawn: Node
var rect: ColorRect
var mat: ShaderMaterial
var _t := 0.0
var _amt := 0.0

func _ready():
	layer = 2 # (over the game and Flashlight's darkness, under the menus)
	if Rhythia.vr:
		return
	rect = ColorRect.new()
	rect.anchor_right = 1.0
	rect.anchor_bottom = 1.0
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = SHADER
	mat = ShaderMaterial.new()
	mat.shader = sh
	rect.material = mat
	add_child(rect)

func _process(delta: float):
	if rect == null:
		return
	var paused: bool = spawn != null and is_instance_valid(spawn) and float(spawn.get("pause_state")) == -1.0
	var want: float = 0.0 if paused else 1.0
	_amt += (want - _amt) * min(delta * (3.0 if paused else 1.0 / BUILD_S * 3.0), 1.0)
	_t += delta
	rect.visible = _amt > 0.005
	mat.set_shader_param("t", _t)
	mat.set_shader_param("amt", _amt)
