#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

layout(location = 0) in vec4 a_rect_uv;

out vec2 v_uv;

void main() {
	vec2 c = quad_corner(gl_VertexID);
	vec2 uv = mix(a_rect_uv.xy, a_rect_uv.zw, c);
	gl_Position = uv_to_ndc_offscreen(uv);
	v_uv = uv;
}
