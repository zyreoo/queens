shader_type canvas_item;
// Queens foil overlay (J, Q, K): animated rainbow sheen band whose angle
// follows the card tilt, masked by the card texture alpha. Uses the same
// fake-3D mapping as card_tilt.gdshader so the mask lines up.
// gl_compatibility-safe: one texture read per fragment.

uniform vec2 tilt = vec2(0.0);
uniform float max_angle = 0.2094;
uniform float intensity = 0.35;
uniform float aspect = 1.5;
uniform float speed = 0.35;

varying vec3 r0;
varying vec3 r1;
varying vec3 r2;
varying vec4 v_mod;

void vertex() {
	float a = -tilt.x * max_angle;
	float b = tilt.y * max_angle;
	float ca = cos(a);
	float sa = sin(a);
	float cb = cos(b);
	float sb = sin(b);
	r0 = vec3(ca, sa * sb, sa * cb);
	r1 = vec3(0.0, cb, -sb);
	r2 = vec3(-sa, ca * sb, ca * cb);
	v_mod = COLOR;
}

vec3 hue_rgb(float h) {
	vec3 k = abs(fract(vec3(h) + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0;
	return clamp(k, 0.0, 1.0);
}

void fragment() {
	vec3 s = vec3(UV.x - 0.5, (UV.y - 0.5) * aspect, 0.0);
	const float D = 2.2;
	vec3 cam = vec3(0.0, 0.0, -D);
	vec3 dir = vec3(s.x, s.y, D);
	vec3 n = vec3(r0.z, r1.z, r2.z);
	float t = D * n.z / max(dot(n, dir), 1e-4);
	vec3 p = cam + t * dir;
	vec2 q = vec2(r0.x * p.x + r1.x * p.y + r2.x * p.z,
	              r0.y * p.x + r1.y * p.y + r2.y * p.z);
	vec2 uv = vec2(q.x + 0.5, q.y / aspect + 0.5);
	vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0));
	float mask = texture(TEXTURE, clamp(uv, vec2(0.0), vec2(1.0))).a * inside.x * inside.y;
	if (mask < 0.004) {
		discard;
	}
	vec2 cq = vec2(q.x, q.y / aspect);
	// Band direction rotates with the tilt.
	float ang = 0.75 + tilt.x * 0.9 - tilt.y * 0.5;
	vec2 bd = vec2(cos(ang), sin(ang));
	float sd = dot(cq, bd);
	float phase = TIME * speed + tilt.x * 0.6 + tilt.y * 0.4;
	// Wide soft band sweeping across, plus fine stripes inside it.
	float band = 0.5 + 0.5 * sin((sd - phase) * 6.2831 * 0.9);
	band = pow(band, 4.0);
	float stripes = 0.75 + 0.25 * sin(sd * 70.0 + TIME * 1.5);
	vec3 rainbow = mix(vec3(1.0), hue_rgb(sd * 1.4 + phase * 0.7), 0.85);
	float a = intensity * (0.25 + 0.75 * band) * stripes * mask;
	COLOR = vec4(rainbow, a) * v_mod;
}
