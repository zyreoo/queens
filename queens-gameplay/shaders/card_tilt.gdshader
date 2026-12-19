shader_type canvas_item;
// Queens card: fake-3D tilt, specular streak, edge glow, desaturate, flash.
// gl_compatibility-safe: one texture read per fragment, no screen texture.
//
// The card texture has a transparent margin around the opaque card; that
// margin leaves room for the perspective skew and the outer edge glow.

uniform vec2 tilt = vec2(0.0);              // -1..1, x: cursor right, y: cursor down
uniform float max_angle = 0.2094;           // radians at |tilt| = 1 (12 deg)
uniform float spec_strength = 0.12;         // tilt-following streak
uniform float sweep = -4.0;                 // one-shot sweep band position (-1.6..1.6 visible)
uniform vec4 glow_color : source_color = vec4(0.0);
uniform float glow_width = 0.07;            // in card-width units
uniform float glow_pulse = 0.0;             // 1 = slow 1.5 s alpha pulse 0.9..1.0
uniform float desaturate = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 0.294, 0.361, 0.0); // a = amount
uniform vec4 card_rect = vec4(0.14, 0.1033, 0.86, 0.8967); // opaque bbox in UV
uniform float corner = 0.105;               // corner radius, card-width units (matches the chamfer)
uniform float aspect = 1.5;                 // rect height / width (pixels)

varying vec3 r0;
varying vec3 r1;
varying vec3 r2;
varying vec4 v_mod;

void vertex() {
	float a = -tilt.x * max_angle;  // around Y: the side under the cursor sinks
	float b = tilt.y * max_angle;   // around X
	float ca = cos(a);
	float sa = sin(a);
	float cb = cos(b);
	float sb = sin(b);
	// R = Ry(a) * Rx(b), stored as rows.
	r0 = vec3(ca, sa * sb, sa * cb);
	r1 = vec3(0.0, cb, -sb);
	r2 = vec3(-sa, ca * sb, ca * cb);
	v_mod = COLOR;
}

float sd_round_box(vec2 p, vec2 half_size, float r) {
	vec2 q = abs(p) - half_size + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	// Screen point, centred, in card-width units.
	vec3 s = vec3(UV.x - 0.5, (UV.y - 0.5) * aspect, 0.0);
	const float D = 2.2;  // camera distance
	vec3 cam = vec3(0.0, 0.0, -D);
	vec3 dir = vec3(s.x, s.y, D);
	vec3 n = vec3(r0.z, r1.z, r2.z);  // R * (0,0,1)
	float t = D * n.z / max(dot(n, dir), 1e-4);
	vec3 p = cam + t * dir;
	// Back to card-local: R^T * p
	vec2 q = vec2(r0.x * p.x + r1.x * p.y + r2.x * p.z,
	              r0.y * p.x + r1.y * p.y + r2.y * p.z);
	vec2 uv = vec2(q.x + 0.5, q.y / aspect + 0.5);

	vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0));
	vec4 tex = texture(TEXTURE, clamp(uv, vec2(0.0), vec2(1.0)));
	tex.a *= inside.x * inside.y;

	vec3 col = tex.rgb;
	// Light falloff: the side tilted away is a little darker.
	float qn_x = q.x;
	float qn_y = q.y / aspect;
	col *= 1.0 - 0.22 * (qn_x * tilt.x + qn_y * tilt.y);
	col = mix(col, vec3(dot(col, vec3(0.299, 0.587, 0.114))), desaturate);

	// Specular: a diagonal band that slides with tilt, plus a one-shot sweep.
	float sd = dot(vec2(qn_x, qn_y), vec2(0.857, 0.514));
	float c = -(tilt.x * 0.55 + tilt.y * 0.35);
	float band = exp(-pow((sd - c) / 0.10, 2.0)) * spec_strength;
	band += exp(-pow((sd - sweep) / 0.07, 2.0)) * 0.55;
	col += vec3(band) * (1.0 - desaturate * 0.7);

	col = mix(col, flash_color.rgb, flash_color.a * 0.65);

	// Edge glow from a rounded-box SDF of the opaque card area.
	vec2 cc = (card_rect.xy + card_rect.zw) * 0.5 - vec2(0.5);
	vec2 hs = (card_rect.zw - card_rect.xy) * 0.5;
	vec2 lp = vec2(q.x - cc.x, q.y - cc.y * aspect);
	float dist = sd_round_box(lp, vec2(hs.x, hs.y * aspect), corner);
	float ga = glow_color.a * mix(1.0, 0.95 + 0.05 * sin(TIME * 4.18879), glow_pulse);
	// Inside the box but outside the texture (chamfered corners) counts as dist 0.
	float outer = ga * pow(clamp(1.0 - max(dist, 0.0) / glow_width, 0.0, 1.0), 2.0);
	float rim = ga * smoothstep(-glow_width * 0.45, 0.0, dist) * step(dist, 0.0);
	col = mix(col, glow_color.rgb, rim * 0.75);

	float alpha = tex.a + outer * (1.0 - tex.a);
	if (alpha < 0.004) {
		discard;
	}
	vec3 rgb = (col * tex.a + glow_color.rgb * outer * (1.0 - tex.a)) / alpha;
	COLOR = vec4(rgb, alpha) * v_mod;
}
