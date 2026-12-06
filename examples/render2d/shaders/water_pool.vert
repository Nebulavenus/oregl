#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

layout(location = 0) in vec4 a_rect_uv;
layout(location = 1) in vec4 a_tint_refl;
layout(location = 2) in vec4 a_params;

out vec2 v_uv;
flat out vec4 v_rect_uv;
flat out vec4 v_tint_refl;
flat out vec4 v_params;

void main() {
	vec2 c = quad_corner(gl_VertexID);
	vec2 uv = mix(a_rect_uv.xy, a_rect_uv.zw, c);
	gl_Position = uv_to_ndc_offscreen(uv);
	v_uv = uv;
	v_rect_uv = a_rect_uv;
	v_tint_refl = a_tint_refl;
	v_params = a_params;
}
