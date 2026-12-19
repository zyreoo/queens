shader_type canvas_item;
// Cheap pixel flame: hashed value noise scrolled upward, thresholded to
// 3 flat bands (ink edge, orange, gold). canvas_item only, no texture reads.
uniform vec4 color_hot : source_color = vec4(1.0, 0.773, 0.239, 1.0);
uniform vec4 color_mid : source_color = vec4(1.0, 0.541, 0.122, 1.0);
uniform vec4 color_edge : source_color = vec4(0.996, 0.373, 0.333, 1.0);
uniform float intensity : hint_range(0.0, 1.0) = 1.0;
uniform float speed = 1.6;
uniform float pixel = 3.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 uv = floor(UV * vec2(64.0, 32.0) / pixel * 3.0) / (vec2(64.0, 32.0) / pixel * 3.0);
	float t = TIME * speed;
	float n = vnoise(vec2(uv.x * 6.0, uv.y * 4.0 - t)) * 0.6 + vnoise(vec2(uv.x * 12.0 + 7.0, uv.y * 8.0 - t * 1.7)) * 0.4;
	float shape = (1.0 - uv.y) * intensity;              // strong at the bottom, dies upward
	float edge = 1.0 - abs(uv.x - 0.5) * 1.6;             // narrower at the sides
	float v = n * shape * edge * 1.6;
	vec4 c = vec4(0.0);
	if (v > 0.62) c = color_hot; else if (v > 0.42) c = color_mid; else if (v > 0.3) c = color_edge;
	COLOR = c;
}
