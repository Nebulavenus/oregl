#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

layout(location = 0) in vec4 a_pos_rad_int;
layout(location = 1) in vec4 a_color_exp;
layout(location = 2) in vec4 a_shape_params;
layout(location = 3) in vec4 a_soft_spec;
layout(location = 4) in uvec4 a_flags_kind;

out vec2 v_uv;
flat out vec4 v_pos_rad_int;
flat out vec4 v_color_exp;
flat out vec4 v_shape_params;
flat out vec4 v_soft_spec;
flat out uvec2 v_flags_kind;

void main() {
	vec2 c = quad_corner(gl_VertexID);
	float r = a_pos_rad_int.z;
	vec2 r_uv = vec2(r * (INTERNAL_RES.y / INTERNAL_RES.x), r);
	uint kind = a_flags_kind.y;

	vec2 pmin = a_pos_rad_int.xy;
	vec2 pmax = a_pos_rad_int.xy;
	if (kind == LIGHT_KIND_CAPSULE) {
		vec2 pb = a_shape_params.xy;
		pmin = min(pmin, pb);
		pmax = max(pmax, pb);
		r_uv += vec2(a_shape_params.z * (INTERNAL_RES.y / INTERNAL_RES.x), a_shape_params.z);
	}

	vec2 min_uv = saturate(pmin - r_uv);
	vec2 max_uv = saturate(pmax + r_uv);
	vec2 uv = mix(min_uv, max_uv, c);

	gl_Position = uv_to_ndc_offscreen(uv);
	v_uv = uv;
	v_pos_rad_int = a_pos_rad_int;
	v_color_exp = a_color_exp;
	v_shape_params = a_shape_params;
	v_soft_spec = a_soft_spec;
	v_flags_kind = a_flags_kind.xy;
}
