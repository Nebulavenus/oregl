#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform sampler2D u_tight;
uniform sampler2D u_wide;

void main() {
	vec3 tight = textureLod(u_tight, v_uv, 0.0).rgb;
	vec3 wide = textureLod(u_wide, v_uv, 0.0).rgb;
	frag_color = vec4(saturate(tight * 0.55 + wide * 0.72), 1.0);
}
