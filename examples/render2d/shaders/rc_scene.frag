#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform float u_emissive_boost;
uniform float u_bounce_strength;
uniform int u_has_prev_lit;
uniform sampler2D u_albedo;
uniform sampler2D u_emissive;
uniform sampler2D u_occluder;
uniform sampler2D u_prev_lit;

void main() {
	vec3 emi = textureLod(u_emissive, v_uv, 0.0).rgb;
	float occ = textureLod(u_occluder, v_uv, 0.0).r;
	float max_emi = max(max(emi.r, emi.g), emi.b);

	vec3 rad = emi * u_emissive_boost;
	if (occ > 0.5 && u_has_prev_lit != 0) {
		vec3 alb = textureLod(u_albedo, v_uv, 0.0).rgb;
		vec3 prev = textureLod(u_prev_lit, v_uv, 0.0).rgb;
		rad += alb * min(prev, vec3(2.5)) * u_bounce_strength;
	}

	float hit = (occ > 0.5 || max_emi > 0.02) ? 1.0 : 0.0;
	frag_color = vec4(rad, hit);
}
