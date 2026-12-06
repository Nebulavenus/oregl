#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform sampler2D u_albedo;
uniform sampler2D u_occluder;

void main() {
	float occ = textureLod(u_occluder, v_uv, 0.0).r;
	if (occ <= 0.01) {
		frag_color = vec4(0.0);
		return;
	}
	if (occ >= 0.96) {
		frag_color = vec4(1.0, 1.0, 1.0, 1.0);
		return;
	}
	vec3 alb = textureLod(u_albedo, v_uv, 0.0).rgb;
	float peak = max(max(alb.r, alb.g), max(alb.b, 0.01));
	vec3 tint = alb / peak;
	vec3 absorb = (vec3(1.0) - tint * 0.96) * occ;
	frag_color = vec4(absorb, occ);
}
