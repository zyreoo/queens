shader_type canvas_item;
// Queens table background ("Pixel Classic", docs/STYLE-PIXEL-CLASSIC.md), two
// styles cross-faded by `style` (0..1):
//   0 = swirl: the original slow vortex of three hues blended by domain-warped
//       value noise (cost: 5 value-noise lookups).
//   1 = marble: liquid-paint marbling as in docs/concept/pixel-classic-table.png.
//       Nested domain warp q = fbm(p), r = fbm(p + k q), f = fbm(p + k r) on
//       value noise, stretched along a diagonal flow. f splits the field into
//       col_a (navy) / col_b (crimson) with a thin dark seam (vein_color) on the
//       boundary, `ink` pools sink into near-black, thin accent streaks (col_c)
//       run along iso-lines of r, brightness is lightly posterised and a static
//       paper grain sits on top (cost: 16 value-noise lookups).
//   tex_mix > 0 swaps the procedural paint for a painted seamless tile (Canva
//       art, see `paint_tex`) moved by the same periodic, domain-warped drift
//       (cost: 2 fbm2 + 1 texture fetch, 2 while presets cross-fade).
// Only the styles with weight > 0 are evaluated. Then mood tint, vignette,
// lightness cap, flash and film grain for both.
// Drift is periodic: every offset orbits with period `period` seconds, so the
// whole field loops cleanly (no float drift, no "plasma" scrolling).
// Procedural only (no textures, no screen reads): safe on gl_compatibility.
// Driven by scripts/ui/table_background.gd (it sets rect_size and t).

// swirl: dark -> mid -> bright hues. marble: col_a / col_b = the two paints,
// col_c = accent streak colour.
uniform vec4 col_a : source_color = vec4(0.0431, 0.1020, 0.1255, 1.0); // #0B1A20 bg_deep
uniform vec4 col_b : source_color = vec4(0.0588, 0.2275, 0.1804, 1.0); // #0F3A2E bg_green
uniform vec4 col_c : source_color = vec4(0.1647, 0.1020, 0.1804, 1.0); // #2A1A2E bg_warm
uniform float weight_b : hint_range(0.0, 1.0) = 0.85;
uniform float weight_c : hint_range(0.0, 1.0) = 0.55;
// Near-black third colour: vignette, marble pools.
uniform vec4 ink : source_color = vec4(0.0235, 0.0627, 0.0588, 1.0); // #06100F
// Marble: colour of the seam between the two paints.
uniform vec4 vein_color : source_color = vec4(0.0235, 0.0275, 0.0510, 1.0);

// 0 = swirl, 1 = marble; in between cross-fades (tweened by the script).
uniform float style : hint_range(0.0, 1.0) = 0.0;

// --- marble tuning ---
// Seconds for one full drift cycle (the field loops exactly).
uniform float period : hint_range(10.0, 120.0) = 50.0;
// How far the drift travels (noise units); 0 = still.
uniform float drift : hint_range(0.0, 2.0) = 0.7;
// Size of the marbling (higher = smaller).
uniform float marble_scale : hint_range(0.3, 6.0) = 3.4;
// Flow direction (radians, screen space, y down; -0.6 = lower-left -> upper-right).
uniform float flow_angle : hint_range(-3.1416, 3.1416) = -0.6;
// Squash across the flow (< 1 stretches the streaks along it).
uniform float flow_stretch : hint_range(0.2, 1.0) = 0.55;
// Domain-warp strength (higher = more folded, more swirls).
uniform float warp : hint_range(0.0, 6.0) = 4.2;
// Fine turbulence: size, how much it moves the paint boundary, how much it
// varies the brightness (paint fibres).
uniform float detail_scale : hint_range(1.0, 16.0) = 7.0;
uniform float detail : hint_range(0.0, 0.4) = 0.26;
uniform float fibre : hint_range(0.0, 2.0) = 1.3;
// Share of col_b (0 = all col_a, 1 = all col_b); edge = softness of the split.
uniform float balance : hint_range(0.0, 1.0) = 0.5;
uniform float split_edge : hint_range(0.001, 0.1) = 0.012;
// Share of the screen sunk into ink pools (~0.2).
uniform float pools : hint_range(0.0, 1.0) = 0.22;
// Overall paint brightness, and how far streak highlights lift above it.
uniform float paint_gain : hint_range(0.0, 2.0) = 1.0;
uniform float paint_light : hint_range(0.0, 2.0) = 0.95;
// Seam width in pixels (between the paints) and its opacity.
uniform float vein_px : hint_range(0.0, 6.0) = 1.6;
uniform float vein_strength : hint_range(0.0, 1.0) = 0.9;
// Accent streaks (col_c): count per field unit, width in px, opacity.
uniform float streak_count : hint_range(0.0, 30.0) = 6.0;
uniform float streak_px : hint_range(0.0, 6.0) = 1.4;
uniform float streak_strength : hint_range(0.0, 1.0) = 0.7;
// Brightness posterisation: levels and how much of it to apply (paint, not plasma).
uniform float quant_levels : hint_range(2.0, 16.0) = 6.0;
uniform float quant_mix : hint_range(0.0, 1.0) = 0.4;
// Static paper texture (screen-fixed, 2 px cells).
uniform float paper : hint_range(0.0, 0.3) = 0.07;

// --- painted texture (style 1 with tex_mix > 0) ---
// Seamless marble tiles painted in Canva (assets/backgrounds/marble_<preset>.png,
// made by tools/make_bg_tiles.py). The tile is the colour and vein source; the
// shader only moves it: UVs drift on the same periodic orbit and are domain-warped
// by a slow fbm, so the paint keeps flowing and the tile never reads as a grid.
uniform sampler2D paint_tex : source_color, repeat_enable, filter_linear;
// Previous preset's tile, cross-faded out while tex_fade goes 0 -> 1.
uniform sampler2D paint_tex_prev : source_color, repeat_enable, filter_linear;
uniform float tex_fade : hint_range(0.0, 1.0) = 1.0;
// 0 = procedural marble only, 1 = painted tile only.
uniform float tex_mix : hint_range(0.0, 1.0) = 0.0;
// Tiles per screen height (~0.9: one tile a little bigger than the screen).
uniform float tex_scale : hint_range(0.2, 4.0) = 0.9;
// Warp of the UVs in tile units (how much the paint folds as it drifts).
uniform float tex_warp : hint_range(0.0, 1.0) = 0.22;
// Colour grade on the tile: brightness and saturation.
uniform float tex_gain : hint_range(0.0, 2.0) = 0.85;
uniform float tex_sat : hint_range(0.0, 2.0) = 1.0;

// --- swirl tuning ---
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

// Max HSL-ish lightness of the result (art direction: background stays dark).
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

float fbm2(vec2 p) {
	const mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	return (0.6 * vnoise(p) + 0.3 * vnoise(rot * p * 2.03 + vec2(3.7, 11.9))) / 0.9;
}

vec2 rotate(vec2 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * p.x - s * p.y, s * p.x + c * p.y);
}

// Anti-aliased line of `px` pixels around d == 0, for a field whose screen
// derivative is fw (fwidth).
float iso_line(float d, float fw, float px) {
	float w = max(fw, 1e-5);
	return 1.0 - smoothstep(px * 0.5 * w, (px * 0.5 + 1.0) * w, abs(d));
}

vec3 marble(vec2 p) {
	// Periodic drift: offsets orbit with whole multiples of one phase.
	float ph = 6.2831853 * t / max(period, 1.0);
	vec2 o1 = vec2(cos(ph), sin(ph)) * drift;
	vec2 o2 = vec2(cos(-ph + 1.7), sin(-ph + 1.7)) * drift * 0.7;
	vec2 o3 = vec2(cos(2.0 * ph + 0.4), sin(2.0 * ph + 0.4)) * drift * 0.35;

	// Flow frame: rotate so x runs along the flow, squash across it.
	vec2 u = rotate(p, -flow_angle);
	u = vec2(u.x * flow_stretch, u.y) * marble_scale;

	// Nested domain warp (iq): q -> r -> f.
	vec2 q = vec2(fbm2(u + o1), fbm2(u + vec2(5.2, 1.3) - o1));
	vec2 r = vec2(fbm3(u + warp * q + vec2(1.7, 9.2) + o2),
	              fbm3(u + warp * q + vec2(8.3, 2.8) + o3));
	float f = fbm3(u + warp * r + vec2(4.1, 6.6) + o3);
	// Fine detail carried by the same flow: ragged edges, small islands and
	// paint fibres (the reference is turbulent at every scale, not vector-smooth).
	float d = fbm3(vec2(u.x * 0.5, u.y) * detail_scale + warp * 1.6 * r + o2);
	f += (d - 0.5) * detail;

	// fbm values cluster around 0.5 (sd ~0.1): map shares to thresholds.
	float split = 0.5 + (0.5 - balance) * 0.36;
	float m = smoothstep(split - split_edge, split + split_edge, f);

	// Brightness inside each paint: streaky light from r, darker in the folds.
	float shade = 0.55 + paint_light * (r.y - 0.42) * 2.2 + (q.x - 0.5) * 0.6
		+ (d - 0.5) * fibre;
	shade = clamp(shade, 0.15, 1.6);
	float sq = floor(shade * quant_levels + 0.5) / quant_levels;
	shade = mix(shade, sq, quant_mix) * paint_gain;
	vec3 col = mix(col_a.rgb, col_b.rgb, m) * shade;

	// Ink pools: the lowest share of a slow field sinks to near-black.
	float pool_t = 0.5 - (0.5 - pools) * 0.34;
	float pool = 1.0 - smoothstep(pool_t - 0.05, pool_t + 0.03, r.x * 0.6 + q.y * 0.4);
	col = mix(col, ink.rgb, pool * 0.92);

	// Thin accent streaks along iso-lines of r.y, sparse (only where q.x is high)
	// and mostly inside the col_a paint (crimson threads through the navy).
	float g = (r.y + (d - 0.5) * 0.12) * streak_count;
	float st = iso_line(fract(g) - 0.5, fwidth(g), streak_px);
	float st_mask = smoothstep(0.52, 0.66, q.x) * (1.0 - 0.6 * m) * (1.0 - pool);
	col = mix(col, col_c.rgb * (0.7 + 0.6 * shade), st * st_mask * streak_strength);

	// Seam between the paints (the dark vein of real marbling), thickness varies.
	// Broken, not a cartoon outline: it fades out along part of the boundary.
	float seam = iso_line(f - split, fwidth(f), vein_px * (0.4 + 1.2 * r.x));
	seam *= smoothstep(0.38, 0.56, q.y + (d - 0.5) * 0.5);
	col = mix(col, vein_color.rgb, seam * vein_strength);

	// Static paper grain, 2 px cells, fixed to the screen like the paper itself.
	float pg = hash12(floor(p * rect_size.y * 0.5) + vec2(91.0, 13.0)) - 0.5;
	col *= 1.0 + pg * paper * 2.0;
	return col;
}

vec3 painted(vec2 p) {
	float ph = 6.2831853 * t / max(period, 1.0);
	vec2 o1 = vec2(cos(ph), sin(ph)) * drift;
	vec2 o2 = vec2(cos(-ph + 1.7), sin(-ph + 1.7)) * drift * 0.7;
	// Slow warp field, itself drifting on the loop (2 cheap fbm2 lookups).
	vec2 w = p * 1.3;
	vec2 q = vec2(fbm2(w + o1), fbm2(w + vec2(5.2, 1.3) + o2));
	// The tile slides along the flow on the orbit (whole loop = whole period).
	vec2 uv = p * tex_scale + (q - 0.5) * tex_warp * 2.0
		+ rotate(vec2(cos(ph), sin(ph) * 0.5) * drift * 0.25, flow_angle);
	vec3 c = texture(paint_tex, uv).rgb;
	if (tex_fade < 0.999) {
		c = mix(texture(paint_tex_prev, uv).rgb, c, tex_fade);
	}
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, tex_sat) * tex_gain;
	// Same paper grain as the procedural marble.
	float pg = hash12(floor(p * rect_size.y * 0.5) + vec2(91.0, 13.0)) - 0.5;
	return c * (1.0 + pg * paper * 2.0);
}

vec3 swirl(vec2 p, float r) {
	// Vortex: everything turns slowly, the centre turns more.
	float ang = t * spin + twist / (1.0 + 6.0 * r) - twist * 0.25;
	vec2 q = rotate(p, ang) * noise_scale;

	// Domain warp: two cheap single-octave lookups.
	float tt = t * speed;
	vec2 warp2 = vec2(vnoise(q * 0.7 + vec2(tt, -tt * 0.6)),
	                  vnoise(q * 0.7 + vec2(5.2 - tt * 0.8, 1.3 + tt)));
	q += (warp2 - 0.5) * 1.6;

	float n = fbm3(q + vec2(tt * 0.5, tt * 0.3));

	// Three-hue blend.
	vec3 col = col_a.rgb;
	col = mix(col, col_b.rgb, weight_b * smoothstep(0.30, 0.75, n));
	col = mix(col, col_c.rgb, weight_c * smoothstep(0.55, 0.95, warp2.x * 0.6 + n * 0.5));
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
		vec3 m;
		if (tex_mix > 0.999) {
			m = painted(p);
		} else if (tex_mix > 0.001) {
			m = mix(marble(p), painted(p), tex_mix);
		} else {
			m = marble(p);
		}
		col = mix(col, m, clamp(style, 0.0, 1.0));
	}

	// Mood tint: recolour toward mood_color keeping the paint's lightness,
	// stronger toward the edges (light leaking in from outside the table).
	// The floor keeps a tint visible even where the paint already has that hue.
	float edge = smoothstep(0.15, 0.95, r);
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 tinted = mood_color.rgb * (lum * 2.2 + 0.06);
	col = mix(col, tinted, mood_strength * (0.12 + 0.88 * edge * edge));

	// Vignette toward ink.
	float vr = length((UV - 0.5) * vec2(1.0 + 0.25 * (aspect - 1.0), 1.0)) * 1.41421;
	float vig = smoothstep(vignette_radius, vignette_radius + vignette_softness, vr);
	col = mix(col, ink.rgb, clamp(vig * vignette_strength * 1.35, 0.0, 1.0));

	// Clamp lightness so the cards and UI stay the light sources.
	float hi = max(col.r, max(col.g, col.b));
	float lo = min(col.r, min(col.g, col.b));
	float light = (hi + lo) * 0.5;
	if (light > max_lightness) {
		col *= max_lightness / light;
	}

	// Flash (pulse) is allowed to break the lightness cap briefly; it lifts
	// toward the flash colour (not just tints) so red still reads on crimson.
	col = mix(col, flash_color.rgb * 0.75, flash_strength * 0.55 * (0.2 + 0.8 * edge));

	// Film grain, 24 fps (frozen with the clock under reduce-motion 0).
	float gr = hash12(FRAGCOORD.xy + floor(t * 24.0) * vec2(37.0, 17.0)) - 0.5;
	col += gr * grain;

	COLOR = vec4(col, 1.0);
}
