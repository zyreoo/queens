shader_type canvas_item;
// Queens table background, two styles cross-faded by `style` (0..1):
//   0 = swirl: a slow vortex of three hues blended by domain-warped value noise
//       (cost: 5 value-noise lookups).
//   1 = lava lamp (brief 1.1 / 8): polar coords around the centre rotating with
//       time into a spiral, domain-warped with uv += 0.3*sin(uv.yx*3 + t)
//       (4 rounds), quantised to col_a / col_b / col_c with soft edges, with
//       dark "ground" pools of `ink` (cost: ~12 sin/cos, no textures).
// Only the styles with weight > 0 are evaluated. Then vignette, mood tint,
// lightness cap, flash and film grain for both.
// Procedural only (no textures, no screen reads): safe on gl_compatibility.
// Driven by scripts/ui/table_background.gd (it sets rect_size and t).

uniform vec4 col_a : source_color = vec4(0.0431, 0.1020, 0.1255, 1.0); // #0B1A20 bg_deep
uniform vec4 col_b : source_color = vec4(0.0588, 0.2275, 0.1804, 1.0); // #0F3A2E bg_green
uniform vec4 col_c : source_color = vec4(0.1647, 0.1020, 0.1804, 1.0); // #2A1A2E bg_warm
uniform float weight_b : hint_range(0.0, 1.0) = 0.85;
uniform float weight_c : hint_range(0.0, 1.0) = 0.55;
uniform vec4 ink : source_color = vec4(0.0235, 0.0627, 0.0588, 1.0); // #06100F

// 0 = swirl, 1 = lava lamp; in between cross-fades (tweened by the script).
uniform float style : hint_range(0.0, 1.0) = 0.0;
// Lava lamp tuning.
uniform float lava_speed : hint_range(0.0, 2.0) = 0.35;
uniform float lava_spin : hint_range(-1.0, 1.0) = 0.06;
uniform float lava_twist : hint_range(0.0, 8.0) = 2.4;
uniform float lava_scale : hint_range(0.3, 4.0) = 1.35;
// Band boundaries as screen-area shares (0..1, from the darkest up):
// ink below lava_dark, col_a up to x, col_b up to y, col_c above y.
uniform vec2 lava_q = vec2(0.55, 0.85);
uniform float lava_edge : hint_range(0.0, 0.2) = 0.035;
// Share of the screen sunk into the dark `ink` ground (~0.3).
uniform float lava_dark : hint_range(0.0, 1.0) = 0.3;
uniform float lava_intensity : hint_range(0.0, 1.5) = 0.85;

// Seconds of animation, accumulated by the script (so speed changes are smooth).
uniform float t = 0.0;
// Drift speed of the noise field, in noise units per second (~0.05-0.1 screen/s).
uniform float speed : hint_range(0.0, 1.0) = 0.08;
// Angular speed of the whole field around the centre (rad/s).
uniform float spin : hint_range(-1.0, 1.0) = 0.10;
// Extra twist towards the centre (vortex).
uniform float twist : hint_range(0.0, 6.0) = 2.2;
// Size of the swirls (higher = smaller blobs).
uniform float noise_scale : hint_range(0.5, 8.0) = 2.4;
// Very faint band ("paint stroke") highlight along iso-lines of the noise.
uniform float bands : hint_range(0.0, 0.3) = 0.06;

uniform vec2 rect_size = vec2(1920.0, 1080.0);

uniform float vignette_strength : hint_range(0.0, 1.0) = 0.6;
uniform float vignette_radius : hint_range(0.1, 1.5) = 0.55;
uniform float vignette_softness : hint_range(0.05, 1.5) = 0.75;

uniform float grain : hint_range(0.0, 0.2) = 0.025;

// Persistent mood tint (set_mood) and short flash (pulse), mixed on top.
uniform vec4 mood_color : source_color = vec4(1.0, 0.7725, 0.2392, 1.0);
uniform float mood_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 0.2941, 0.3608, 1.0);
uniform float flash_strength : hint_range(0.0, 1.0) = 0.0;

// Max HSL-ish lightness of the result (art direction: background <= 35%).
uniform float max_lightness : hint_range(0.0, 1.0) = 0.35;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm3(vec2 p) {
	float v = 0.0;
	float amp = 0.55;
	const mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 3; i++) {
		v += amp * vnoise(p);
		p = rot * p * 2.03 + vec2(17.3, 9.1);
		amp *= 0.5;
	}
	return v / 0.9625; // normalise to ~0..1
}

vec2 rotate(vec2 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * p.x - s * p.y, s * p.x + c * p.y);
}

vec3 lava(vec2 p, float r) {
	float tl = t * lava_speed;
	// Spiral: rotate with time, twist more toward the centre (log spiral).
	float ang = atan(p.y, p.x) + tl * lava_spin * 4.0 + lava_twist * log(r + 0.25);
	vec2 uv = vec2(cos(ang), sin(ang)) * r * lava_scale;
	// Domain warp, 4 rounds of uv += 0.3 * sin(uv.yx * 3 + t).
	uv += 0.3 * sin(uv.yx * 3.0 + vec2(tl, -tl * 0.8));
	uv += 0.3 * sin(uv.yx * 3.0 + vec2(-tl * 0.7 + 1.3, tl * 0.9 + 2.1));
	uv += 0.3 * sin(uv.yx * 2.4 + vec2(tl * 0.5 + 4.2, tl * 0.6 + 0.7));
	uv += 0.3 * sin(uv.yx * 1.8 + vec2(-tl * 0.4 + 2.9, -tl * 0.3 + 5.3));
	// Paint field, quantised by screen-area share (a sine field's value is
	// arcsine distributed: the share below x is acos(1 - 2x) / pi, so invert it).
	float f = 0.5 + 0.5 * sin(uv.x * 2.8 + sin(uv.y * 1.9 + tl * 0.4) * 1.5 - tl * 0.25);
	float t_dark = 0.5 - 0.5 * cos(3.14159265 * lava_dark);
	float t_b = 0.5 - 0.5 * cos(3.14159265 * lava_q.x);
	float t_c = 0.5 - 0.5 * cos(3.14159265 * lava_q.y);
	float e = lava_edge;
	vec3 col = mix(col_a.rgb, col_b.rgb, smoothstep(t_b - e, t_b + e, f));
	col = mix(col, col_c.rgb, smoothstep(t_c - e, t_c + e, f));
	col *= lava_intensity;
	// Dark ground: the lowest `lava_dark` share of the field sinks into ink.
	col = mix(col, ink.rgb, (1.0 - smoothstep(t_dark - e, t_dark + e, f)) * 0.9);
	return col;
}

vec3 swirl(vec2 p, float r) {
	// Vortex: everything turns slowly, the centre turns more.
	float ang = t * spin + twist / (1.0 + 6.0 * r) - twist * 0.25;
	vec2 q = rotate(p, ang) * noise_scale;

	// Domain warp: two cheap single-octave lookups.
	float tt = t * speed;
	vec2 warp = vec2(vnoise(q * 0.7 + vec2(tt, -tt * 0.6)),
	                 vnoise(q * 0.7 + vec2(5.2 - tt * 0.8, 1.3 + tt)));
	q += (warp - 0.5) * 1.6;

	float n = fbm3(q + vec2(tt * 0.5, tt * 0.3));

	// Three-hue blend.
	vec3 col = col_a.rgb;
	col = mix(col, col_b.rgb, weight_b * smoothstep(0.30, 0.75, n));
	col = mix(col, col_c.rgb, weight_c * smoothstep(0.55, 0.95, warp.x * 0.6 + n * 0.5));
	// Faint iso-line bands, like brush strokes in a slow liquid.
	float band = 1.0 - abs(sin(n * 18.0));
	col += col * bands * band * band * band;
	return col;
}

void fragment() {
	float aspect = rect_size.x / max(rect_size.y, 1.0);
	// Centre-relative coords, height normalised to 1.
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0);
	float r = length(p);

	vec3 col = vec3(0.0);
	if (style < 0.999) {
		col = swirl(p, r);
	}
	if (style > 0.001) {
		col = mix(col, lava(p, r), clamp(style, 0.0, 1.0));
	}

	// Mood tint: recolour toward mood_color keeping the swirl's lightness,
	// stronger toward the edges (light leaking in from outside the table).
	float edge = smoothstep(0.15, 0.95, r);
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 tinted = mood_color.rgb * (lum * 2.4 + 0.03);
	col = mix(col, tinted, mood_strength * (0.12 + 0.88 * edge * edge));

	// Vignette toward ink.
	float vr = length((UV - 0.5) * vec2(1.0 + 0.25 * (aspect - 1.0), 1.0)) * 1.41421;
	float vig = smoothstep(vignette_radius, vignette_radius + vignette_softness, vr);
	col = mix(col, ink.rgb, clamp(vig * vignette_strength * 1.35, 0.0, 1.0));

	// Clamp lightness so accents stay the only light sources.
	float hi = max(col.r, max(col.g, col.b));
	float lo = min(col.r, min(col.g, col.b));
	float light = (hi + lo) * 0.5;
	if (light > max_lightness) {
		col *= max_lightness / light;
	}

	// Flash (pulse) is allowed to break the lightness cap briefly.
	col = mix(col, flash_color.rgb * 0.6, flash_strength * 0.55 * (0.2 + 0.8 * edge));

	// Film grain, 24 fps.
	float g = hash12(FRAGCOORD.xy + floor(t * 24.0) * vec2(37.0, 17.0)) - 0.5;
	col += g * grain;

	COLOR = vec4(col, 1.0);
}
