#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

struct FluidImpulse {
	vec4 pos_sharp_scale;
	vec4 vel_swirl_rad;
	vec4 color_pad;
	uvec4 kind_pad;
};

layout(std140) uniform FluidImpulsesBlock {
	FluidImpulse u_impulses[MAX_IMPULSES];
};

uniform float u_dt;
uniform float u_dissipation;
uniform uint u_flags;
uniform int u_init_frame;
uniform uint u_impulse_count;
uniform sampler2D u_prev_den;
uniform sampler2D u_vel;
uniform sampler2D u_occluder;

void main() {
	if (((u_flags & FLAG_FLUID) == 0u) || u_init_frame != 0) {
		frag_color = vec4(0.0, 0.0, 0.0, 1.0);
		return;
	}
	vec2 uv = v_uv;
	float solid = textureLod(u_occluder, uv, 0.0).r;
	if (solid > 0.5) {
		frag_color = vec4(0.0, 0.0, 0.0, 1.0);
		return;
	}

	float dt = u_dt;
	float dt60 = dt * 60.0;
	vec2 vel = (textureLod(u_vel, uv, 0.0).xy - 0.5) * 2.0;

	vec2 back_uv = clamp(uv - vel * dt * 0.45, vec2(0.002), vec2(0.998));
	vec2 texel = 1.0 / FLUID_RES;
	vec3 center_den = textureLod(u_prev_den, back_uv, 0.0).rgb;
	vec3 nbr_den = (
		textureLod(u_prev_den, back_uv + vec2(texel.x, 0.0), 0.0).rgb +
		textureLod(u_prev_den, back_uv - vec2(texel.x, 0.0), 0.0).rgb +
		textureLod(u_prev_den, back_uv + vec2(0.0, texel.y), 0.0).rgb +
		textureLod(u_prev_den, back_uv - vec2(0.0, texel.y), 0.0).rgb
	) * 0.25;
	float diff_mix = 1.0 - safe_pow(0.72, dt60);
	vec3 den = mix(center_den, nbr_den, diff_mix);
	den *= safe_pow(u_dissipation, dt60);

	uint count = min(u_impulse_count, uint(MAX_IMPULSES));
	for (uint i = 0u; i < count; i++) {
		FluidImpulse imp = u_impulses[i];
		uint kind = imp.kind_pad.x;
		if (kind == IMPULSE_AMBIENT_VENT) {
			vec2 dv = uv - imp.pos_sharp_scale.xy;
			den += imp.color_pad.rgb * exp(-dot(dv, dv) * imp.pos_sharp_scale.z) * dt * imp.pos_sharp_scale.w;
		} else if (kind == IMPULSE_VELOCITY_DENSITY) {
			vec2 d = uv - imp.pos_sharp_scale.xy;
			den += imp.color_pad.rgb * exp(-dot(d, d) * imp.vel_swirl_rad.z) * imp.vel_swirl_rad.w * dt60;
		} else if (kind == IMPULSE_VORTEX_BURST) {
			vec2 db = uv - imp.pos_sharp_scale.xy;
			den += imp.color_pad.rgb * exp(-dot(db, db) * imp.vel_swirl_rad.x) * dt * imp.vel_swirl_rad.y;
		}
	}

	frag_color = vec4(saturate(den), 1.0);
}
