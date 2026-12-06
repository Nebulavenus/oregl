#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform sampler2D u_jfa;
uniform sampler2D u_occluder;

void main() {
	vec2 px = floor(v_uv * INTERNAL_RES);
	vec2 seed = textureLod(u_jfa, v_uv, 0.0).xy;
	float occ = textureLod(u_occluder, v_uv, 0.0).r;
	float dist_px = seed.x >= 0.0 ? length(px - seed) : 512.0;
	frag_color = vec4(dist_px, occ, 0.0, 1.0);
}
