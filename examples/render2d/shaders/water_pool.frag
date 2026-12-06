#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
flat in vec4 v_rect_uv;
flat in vec4 v_tint_refl;
flat in vec4 v_params;

out vec4 frag_color;

uniform float u_time;
uniform uint u_flags;
uniform sampler2D u_scene;
uniform sampler2D u_occluder;
uniform sampler2D u_vel;

void main() {
	vec2 uv = v_uv;
	vec3 base = textureLod(u_scene, uv, 0.0).rgb;
	if ((u_flags & FLAG_WATER) == 0u) {
		frag_color = vec4(base, 1.0);
		return;
	}

	if (v_params.w > 0.5) {
		vec2 center = vec2((v_rect_uv.x + v_rect_uv.z) * 0.5, (v_rect_uv.y + v_rect_uv.w) * 0.5);
		vec2 half_e = max(vec2((v_rect_uv.z - v_rect_uv.x) * 0.5, (v_rect_uv.w - v_rect_uv.y) * 0.5), vec2(0.001));
		vec2 p = (uv - center) / half_e;
		float ang = atan(p.y, p.x);
		float wobble = sin(ang * 5.0 + 1.3) * 0.08 + cos(ang * 3.0 - 0.7) * 0.07;
		float r = length(p) + wobble;
		float mask = 1.0 - smoothstep(0.72, 1.0, r);
		if (mask <= 0.001) {
			frag_color = vec4(base, 1.0);
			return;
		}
		float t = u_time;
		vec2 fluid_v = (textureLod(u_vel, uv, 0.0).xy - 0.5) * 2.0;
		float rip = sin(r * 22.0 - t * 4.4) * v_params.x * (1.0 - r * 0.45);
		vec2 refl_uv = clamp(uv + vec2(rip * 2.0 + fluid_v.x * 0.012, -0.022 + rip * 1.4 + fluid_v.y * 0.008), vec2(0.005), vec2(0.995));
		vec3 reflected = textureLod(u_scene, refl_uv, 0.0).rgb;
		float rim = smoothstep(0.55, 0.92, r) * (1.0 - smoothstep(0.92, 1.0, r));
		vec3 puddle = mix(base * v_tint_refl.rgb * 0.72, reflected * vec3(0.85, 0.94, 1.0), v_tint_refl.a * 0.66);
		float lit_energy = saturate(dot(base + reflected, vec3(0.333)) * 3.0);
		float sheen = (0.55 + 0.45 * sin(uv.x * 80.0 + uv.y * 55.0 + t * 3.2)) * v_params.z * lit_energy;
		puddle += vec3(0.22, 0.28, 0.30) * sheen * (0.25 + 0.75 * rim);
		frag_color = vec4(saturate(mix(base, puddle, mask)), 1.0);
		return;
	}

	float water_y = v_rect_uv.y;
	float bottom_y = v_rect_uv.w;
	if (uv.y < water_y) {
		frag_color = vec4(base, 1.0);
		return;
	}

	float t = u_time;
	float depth = saturate((uv.y - water_y) / max(bottom_y - water_y, 0.001));
	vec2 fluid_v = (textureLod(u_vel, uv, 0.0).xy - 0.5) * 2.0;
	float occ = textureLod(u_occluder, uv, 0.0).r;

	float wave_amp = v_params.x;
	float caustic_str = v_params.y;
	float shimmer_str = v_params.z;
	float refl_scale = v_tint_refl.a;
	vec3 tint = v_tint_refl.rgb;

	float wave = sin(uv.y * 140.0 - t * 5.2) * wave_amp * (0.4 + depth) + fluid_v.x * 0.018;
	float mirror_y = clamp(water_y - (uv.y - water_y) * refl_scale, 0.01, max(water_y - 0.005, 0.01));
	vec2 refl_uv = vec2(clamp(uv.x + wave, 0.005, 0.995), mirror_y);
	vec3 reflected = textureLod(u_scene, refl_uv, 0.0).rgb;

	vec3 water_col = mix(reflected * vec3(0.68, 0.88, 1.0), base * tint, 0.32 + depth * 0.35);

	if (occ > 0.5) {
		float c1 = sin(uv.x * 85.0 + t * 2.6 + sin(uv.y * 50.0 - t * 1.8));
		float c2 = cos(uv.x * 62.0 - t * 2.1 + uv.y * 42.0);
		float caustic = smoothstep(0.55, 0.98, (c1 * c2) * 0.5 + 0.5) * (1.0 - depth * 0.65);
		float edge_l = textureLod(u_occluder, uv - vec2(3.0 / INTERNAL_RES.x, 0.0), 0.0).r;
		float edge_r = textureLod(u_occluder, uv + vec2(3.0 / INTERNAL_RES.x, 0.0), 0.0).r;
		float edge_u = textureLod(u_occluder, uv - vec2(0.0, 3.0 / INTERNAL_RES.y), 0.0).r;
		float exposed = max(1.0 - min(min(edge_l, edge_r), edge_u), 0.15);
		water_col = mix(base * vec3(0.45, 0.72, 0.85), water_col, 0.18) + vec3(0.22, 0.58, 0.68) * caustic * caustic_str * exposed;
	}

	if (occ < 0.5 && abs(uv.y - water_y) < 0.0065) {
		float shimmer = 0.65 + 0.35 * sin(uv.x * 90.0 + t * 5.0 + fluid_v.x * 12.0);
		water_col += vec3(0.42, 0.85, 0.92) * shimmer * shimmer_str;
	}

	frag_color = vec4(saturate(water_col), 1.0);
}
