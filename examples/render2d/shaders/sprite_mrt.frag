#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_screen_uv;
in vec2 v_local_uv;
flat in vec4 v_uv_rect;
flat in vec4 v_tint;
flat in vec4 v_emissive;
flat in vec4 v_origin_size;
flat in vec2 v_rot_cs;
flat in uvec4 v_meta;

layout(location = 0) out vec4 out_albedo;
layout(location = 1) out vec4 out_emissive;
layout(location = 2) out vec4 out_normal;
layout(location = 3) out vec4 out_occluder;

uniform float u_time;
uniform vec2 u_camera_px;
uniform vec2 u_player_px;
uniform sampler2D u_atlas_albedo;
uniform sampler2D u_atlas_emissive;
uniform sampler2D u_atlas_normal;
uniform sampler2D u_vel;

void main() {
	uint flags = v_meta.x;
	uint packed_occ = v_meta.y;
	uvec2 tile_rep = v_meta.zw;

	vec2 px = floor(v_screen_uv * INTERNAL_RES);
	vec2 lu = v_local_uv;

	if ((flags & SPRITE_WIND_TOP_ROOT) != 0u) {
		float hang = saturate(lu.y);
		vec2 fluid_v = (textureLod(u_vel, v_screen_uv, 0.0).xy - 0.5) * 2.0;
		float center_x = v_origin_size.x + v_origin_size.z * 0.5;
		vec2 ppos = u_player_px - u_camera_px;
		float player_push = clamp((center_x - ppos.x) / 14.0, -1.0, 1.0) * exp(-length(px - ppos) * 0.09) * 8.0;
		float wind_bend = (sin(u_time * 1.9 + px.y * 0.07 + center_x) * 1.5 + fluid_v.x * v_emissive.a + player_push) * hang;
		lu.x -= floor(wind_bend) / max(v_origin_size.z, 1.0);
	} else if ((flags & SPRITE_WIND_BOT_ROOT) != 0u) {
		float tip = saturate(1.0 - lu.y);
		vec2 fluid_v = (textureLod(u_vel, v_screen_uv, 0.0).xy - 0.5) * 2.0;
		vec2 ppos = u_player_px - u_camera_px;
		float player_push = clamp((px.x - ppos.x) * 0.3, -2.0, 2.0) * exp(-length(px - ppos) * 0.14);
		float grass_bend = round((fluid_v.x * v_emissive.a + player_push) * tip);
		lu.x -= grass_bend / max(v_origin_size.z, 1.0);
	} else if ((flags & SPRITE_WIND_CANOPY) != 0u) {
		vec2 d_c = lu - vec2(0.5, 0.5);
		float edge_w = saturate(length(d_c) * 1.9);
		vec2 fluid_v = (textureLod(u_vel, v_screen_uv, 0.0).xy - 0.5) * 2.0;
		float phase = v_origin_size.x * 0.13 + v_origin_size.y * 0.09;
		vec2 sway = (vec2(sin(u_time * 1.35 + phase) * 1.15, cos(u_time * 1.05 + phase * 1.3) * 0.85) + fluid_v * v_emissive.a) * edge_w;
		lu -= sway / max(v_origin_size.zw, vec2(1.0));
	}

	if (lu.x < 0.0 || lu.x > 1.0 || lu.y < 0.0 || lu.y > 1.0) {
		discard;
	}

	if ((flags & SPRITE_TILE_UV) != 0u) {
		vec2 rep = vec2(float(tile_rep.x) / 16.0, float(tile_rep.y) / 16.0);
		lu = fract(lu * rep);
	}
	if ((flags & SPRITE_FLIP_X) != 0u) {
		lu.x = 1.0 - lu.x;
	}

	vec2 atlas_uv = v_uv_rect.xy + clamp(lu, vec2(0.001), vec2(0.999)) * v_uv_rect.zw;
	vec4 alb = textureLod(u_atlas_albedo, atlas_uv, 0.0);
	if (alb.a < 0.5) {
		discard;
	}

	vec3 emi = vec3(0.0);
	if ((flags & SPRITE_NO_EMISSIVE) == 0u) {
		emi = textureLod(u_atlas_emissive, atlas_uv, 0.0).rgb * v_emissive.rgb;
	}

	vec3 nrm = textureLod(u_atlas_normal, atlas_uv, 0.0).rgb * 2.0 - 1.0;
	if ((flags & SPRITE_FLIP_X) != 0u) {
		nrm.x = -nrm.x;
	}
	nrm = vec3(
		nrm.x * v_rot_cs.x - nrm.y * v_rot_cs.y,
		nrm.x * v_rot_cs.y + nrm.y * v_rot_cs.x,
		nrm.z
	);
	nrm = normalize(nrm);

	float density = 0.0;
	float receive_bias = 0.0;
	if (packed_occ != 0u) {
		vec4 occ_un = unpack_unorm4x8(packed_occ);
		density = occ_un.x;
		receive_bias = occ_un.y;
	} else if ((flags & SPRITE_SOLID_OCCLUDER) != 0u) {
		density = 1.0;
		receive_bias = 0.65;
	} else if ((flags & SPRITE_TRANSLUCENT_CASTER) != 0u) {
		density = 0.72;
		receive_bias = 1.0;
	}

	out_albedo = vec4(alb.rgb * v_tint.rgb, 1.0);
	out_emissive = vec4(emi, 1.0);
	out_normal = vec4(nrm * 0.5 + 0.5, 1.0);
	out_occluder = vec4(density, 0.0, v_tint.a, receive_bias);
}
