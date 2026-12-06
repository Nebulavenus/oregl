#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform int u_include_emissive;
uniform sampler2D u_occluder;
uniform sampler2D u_emissive;

void main() {
	vec2 px = floor(v_uv * INTERNAL_RES);
	float occ = textureLod(u_occluder, v_uv, 0.0).r;
	bool is_seed = occ > 0.5;
	if (!is_seed && u_include_emissive != 0) {
		vec3 emi = textureLod(u_emissive, v_uv, 0.0).rgb;
		if (max(max(emi.r, emi.g), emi.b) > 0.02) {
			is_seed = true;
		}
	}
	if (is_seed) {
		frag_color = vec4(px.x, px.y, 0.0, 1.0);
		return;
	}
	frag_color = vec4(-1.0, -1.0, 0.0, 1.0);
}
