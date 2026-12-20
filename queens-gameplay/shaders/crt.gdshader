shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Queens CRT post-process (brief 1.1): applied to everything already drawn.
// Lives on a full-rect ColorRect in a CanvasLayer (layer 100) created by
// Effects.install_crt(). Reads the screen once for G and twice for R / B
// (chromatic aberration), no loops: cheap enough for 60 fps at Retina sizes
// on gl_compatibility.
//   barrel distortion (black outside), scanlines from physical pixel rows,
//   chroma (stronger toward the edges), vignette, per-frame flicker, grain.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;

uniform bool enabled = true;
// Barrel amount: 0.03 bends the edges ~3 %. Normalised so the middle of each
// edge stays on screen; only the corners round off into black.
uniform float curvature : hint_range(0.0, 0.2) = 0.03;
uniform float scanline_strength : hint_range(0.0, 1.0) = 0.12;
// Scanline pairs over the screen height; 0 = auto (one line per ~3 physical px).
uniform float scanline_count = 0.0;
// Chromatic aberration in physical pixels at the screen edge (half in the middle).
uniform float chroma : hint_range(0.0, 6.0) = 1.0;
uniform float vignette : hint_range(0.0, 1.0) = 0.18;
uniform float flicker : hint_range(0.0, 0.2) = 0.02;
uniform float noise : hint_range(0.0, 0.2) = 0.02;
// Width (in UV) of the soft black rim at the curved edge.
uniform float edge_softness : hint_range(0.0, 0.05) = 0.004;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	if (!enabled) {
		COLOR = vec4(textureLod(screen_tex, uv, 0.0).rgb, 1.0);
	} else {
		// Barrel distortion around the centre, in -1..1 space.
		vec2 cc = uv * 2.0 - 1.0;
		float r2 = dot(cc, cc);
		cc *= (1.0 + curvature * r2) / (1.0 + curvature);
		vec2 duv = cc * 0.5 + 0.5;

		// Rounded black outside the tube (soft edge, no aliasing).
		vec2 in_d = (1.0 - abs(cc));
		float mask = smoothstep(0.0, edge_softness * 2.0, min(in_d.x, in_d.y));

		// Chroma: R and B shifted along the radius, stronger at the edges.
		vec2 px = SCREEN_PIXEL_SIZE;
		vec2 dir = cc * (0.5 + 0.5 * r2) * chroma * px;
		float g = textureLod(screen_tex, duv, 0.0).g;
		float r = textureLod(screen_tex, duv + dir, 0.0).r;
		float b = textureLod(screen_tex, duv - dir, 0.0).b;
		vec3 col = vec3(r, g, b);

		// Scanlines: a soft sine per line pair, from physical rows so Retina
		// screens do not moire. Brighter colours bloom through the dark line.
		float lines = scanline_count > 0.0 ? scanline_count : (1.0 / px.y) / 3.0;
		float s = 0.5 + 0.5 * sin(duv.y * lines * 6.2831853);
		float lum = dot(col, vec3(0.299, 0.587, 0.114));
		col *= 1.0 - scanline_strength * s * (1.0 - 0.5 * lum);

		// Vignette: darken toward the corners.
		float v = smoothstep(0.35, 1.45, r2 * 0.75 + 0.25 * max(abs(cc.x), abs(cc.y)));
		col *= 1.0 - vignette * v;

		// Flicker (whole-frame brightness) and grain, 30 Hz.
		float frame = floor(TIME * 30.0);
		col *= 1.0 - flicker * hash12(vec2(frame, 7.31));
		col += (hash12(FRAGCOORD.xy + frame * vec2(37.0, 17.0)) - 0.5) * noise;

		COLOR = vec4(col * mask, 1.0);
	}
}
