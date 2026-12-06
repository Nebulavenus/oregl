#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform float u_bloom_strength;
uniform float u_crt_strength;
uniform float u_time;
uniform uint u_inspect_pass;
uniform vec2 u_screen_size;
uniform uint u_flags;
uniform float u_grain_strength;
uniform sampler2D u_main;
uniform sampler2D u_bloom;

void main() {
	vec2 screen_uv = vec2(v_uv.x, 1.0 - v_uv.y);
	vec2 uv = viewport_uv_from_screen(screen_uv, u_screen_size);
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		frag_color = vec4(0.015, 0.02, 0.03, 1.0);
		return;
	}
	if (u_inspect_pass != INSPECT_FINAL_CRT) {
		if (u_inspect_pass == INSPECT_SHADOW_MAP) {
			vec4 sm = textureLod(u_main, uv, 0.0);
			vec3 bg = vec3(0.05, 0.06, 0.09);
			vec3 trans_vis = vec3(1.0) - sm.rgb;
			vec3 col = mix(bg, mix(trans_vis, vec3(0.85, 0.88, 0.94), step(0.95, sm.a)), saturate(sm.a * 1.35));
			frag_color = vec4(col, 1.0);
			return;
		}
		if (u_inspect_pass == INSPECT_JFA_SDF) {
			vec4 sdf = textureLod(u_main, uv, 0.0);
			if (sdf.g > 0.5) {
				frag_color = vec4(0.92, 0.35, 0.48, 1.0);
				return;
			}
			float d_norm = saturate(sdf.r / 96.0);
			float bands = 0.78 + 0.22 * sin(sdf.r * 0.9);
			vec3 col = mix(vec3(0.10, 0.88, 0.85), vec3(0.08, 0.14, 0.34), d_norm) * bands;
			frag_color = vec4(col, 1.0);
			return;
		}
		vec3 dbg = textureLod(u_main, uv, 0.0).rgb;
		frag_color = vec4(saturate(dbg), 1.0);
		return;
	}

	vec2 cuv = uv;
	bool crt_on = (u_flags & FLAG_CRT) != 0u;
	if (crt_on) {
		vec2 centered = uv * 2.0 - 1.0;
		vec2 offset = centered.yx / 5.5;
		vec2 curved = centered + centered * offset * offset * u_crt_strength * 0.85;
		cuv = curved * 0.5 + 0.5;
		if (cuv.x < 0.0 || cuv.x > 1.0 || cuv.y < 0.0 || cuv.y > 1.0) {
			frag_color = vec4(0.015, 0.02, 0.03, 1.0);
			return;
		}
	}

	vec3 col = textureLod(u_main, cuv, 0.0).rgb;
	if (crt_on) {
		float ca = 0.0014 * u_crt_strength;
		float r = textureLod(u_main, cuv + vec2(ca, 0.0), 0.0).r;
		float b = textureLod(u_main, cuv - vec2(ca, 0.0), 0.0).b;
		col = vec3(r, col.g, b);
	}

	if ((u_flags & FLAG_BLOOM) != 0u) {
		vec3 bloom = textureLod(u_bloom, cuv, 0.0).rgb;
		col += bloom * u_bloom_strength;
	}

	if (crt_on) {
		float scan = -cos(cuv.y * INTERNAL_RES.y * TAU) * 0.5 + 0.5;
		float scan_factor = mix(1.0, 0.62 + 0.38 * scan, u_crt_strength);

		float target_aspect = INTERNAL_RES.x / INTERNAL_RES.y;
		float vp_w = min(u_screen_size.x, u_screen_size.y * target_aspect);
		float px_x = cuv.x * vp_w;
		float tri = floor(mod(px_x, 3.0));
		vec3 mask = vec3(1.0);
		if (tri < 0.5) {
			mask = vec3(1.05, 0.92, 0.92);
		} else if (tri < 1.5) {
			mask = vec3(0.92, 1.05, 0.92);
		} else {
			mask = vec3(0.92, 0.92, 1.05);
		}
		col *= mix(vec3(1.0), mask, u_crt_strength * 0.45);
		col *= scan_factor;

		vec2 v = cuv * (1.0 - cuv.yx);
		float vig = safe_pow(saturate(v.x * v.y * 18.0), 0.28 * u_crt_strength);
		col *= vig;
	}

	if ((u_flags & FLAG_FILM_GRAIN) != 0u) {
		float luma = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(vec3(luma), col, 0.84);
		col = col * vec3(1.03, 0.99, 0.93) + vec3(0.004, 0.009, 0.007) * (1.0 - saturate(luma * 2.5));

		vec2 v = cuv * (1.0 - cuv.yx);
		float vig = safe_pow(saturate(v.x * v.y * 15.0), 0.36);
		col *= vig;

		vec2 px_g = floor(cuv * INTERNAL_RES);
		float seed = fract(u_time * 13.7) * 97.0;
		float g = (ign_noise(px_g + vec2(seed)) - 0.5) * u_grain_strength * 2.0;
		col = max(col + vec3(g), vec3(0.0));
	}

	col = col / (col + 0.82) * 1.18;
	frag_color = vec4(saturate(col), 1.0);
}
