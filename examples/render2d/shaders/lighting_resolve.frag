#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform uint u_flags;
uniform uint u_lighting_mode;
uniform float u_sdf_ao_strength;
uniform sampler2D u_light_hdr;
uniform sampler2D u_smoke;
uniform sampler2D u_sdf;

void main() {
	vec3 total_light = textureLod(u_light_hdr, v_uv, 0.0).rgb;

	if (u_lighting_mode == LIGHTING_JFA_SDF && u_sdf_ao_strength > 0.001) {
		vec4 sdf_data = textureLod(u_sdf, v_uv, 0.0);
		if (sdf_data.g < 0.5) {
			float luma = dot(total_light, vec3(0.299, 0.587, 0.114));
			float direct_guard = 1.0 / (1.0 + luma * 0.9);
			float ao = mix(1.0, smoothstep(0.0, 6.0, sdf_data.r) * 0.30 + 0.70, u_sdf_ao_strength * direct_guard);
			total_light *= ao;
		}
	}

	if ((u_flags & FLAG_FLUID) != 0u) {
		vec3 smoke = textureLod(u_smoke, v_uv, 0.0).rgb;
		total_light += smoke * total_light * 0.45;
	}

	if ((u_flags & FLAG_DITHER) != 0u) {
		vec2 px_f = floor(v_uv * INTERNAL_RES);
		float dither = bayer4(ivec2(px_f)) * 0.045;
		total_light = max(vec3(0.0), total_light + vec3(dither));
	}

	frag_color = vec4(clamp(total_light, vec3(0.0), vec3(4.0)), 1.0);
}
