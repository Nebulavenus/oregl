#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

layout(location = 0) in vec4 a_pos_size;
layout(location = 1) in vec4 a_uv_rect;
layout(location = 2) in vec4 a_tint;
layout(location = 3) in vec4 a_emissive;
layout(location = 4) in vec4 a_rot_pivot;
layout(location = 5) in uvec4 a_meta;

uniform vec2 u_camera_px;
uniform vec2 u_inv_res;

out vec2 v_screen_uv;
out vec2 v_local_uv;
flat out vec4 v_uv_rect;
flat out vec4 v_tint;
flat out vec4 v_emissive;
flat out vec4 v_origin_size;
flat out vec2 v_rot_cs;
flat out uvec4 v_meta;

void main() {
	uint flags = a_meta.x;
	vec2 c = quad_corner(gl_VertexID);

	vec2 base_pos = a_pos_size.xy - u_camera_px;
	vec2 base_size = a_pos_size.zw;

	float pad_x = 0.0;
	float pad_y = 0.0;
	if ((flags & SPRITE_WIND_TOP_ROOT) != 0u) {
		pad_x = 14.0;
	} else if ((flags & SPRITE_WIND_BOT_ROOT) != 0u) {
		pad_x = 4.0;
	} else if ((flags & SPRITE_WIND_CANOPY) != 0u) {
		pad_x = 4.0;
		pad_y = 4.0;
	}

	vec2 quad_pos = vec2(base_pos.x - pad_x, base_pos.y - pad_y);
	vec2 quad_size = vec2(base_size.x + pad_x * 2.0, base_size.y + pad_y * 2.0);
	vec2 unrot_px = quad_pos + c * quad_size;
	vec2 luv = (unrot_px - base_pos) / max(base_size, vec2(1.0));

	float rot = a_rot_pivot.x;
	vec2 rot_cs = vec2(1.0, 0.0);
	vec2 px = unrot_px;
	if (abs(rot) > 0.0001) {
		float cr = cos(rot);
		float sr = sin(rot);
		rot_cs = vec2(cr, sr);
		vec2 piv = base_pos + a_rot_pivot.yz * base_size;
		vec2 rel = unrot_px - piv;
		px = piv + vec2(rel.x * cr - rel.y * sr, rel.x * sr + rel.y * cr);
	}

	vec2 suv = px * u_inv_res;
	gl_Position = uv_to_ndc_offscreen(suv);
	v_screen_uv = suv;
	v_local_uv = luv;
	v_uv_rect = a_uv_rect;
	v_tint = a_tint;
	v_emissive = a_emissive;
	v_origin_size = vec4(base_pos, base_size);
	v_rot_cs = rot_cs;
	v_meta = a_meta;
}
