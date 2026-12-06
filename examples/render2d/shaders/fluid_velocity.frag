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

uniform float u_time;
uniform float u_dt;
uniform uint u_flags;
uniform int u_init_frame;
uniform uint u_impulse_count;
uniform sampler2D u_prev_vel;
uniform sampler2D u_occluder;

void main() {
	if (((u_flags & FLAG_FLUID) == 0u) || u_init_frame != 0) {
		frag_color = vec4(0.5, 0.5, 0.0, 1.0);
		return;
	}
	vec2 uv = v_uv;
	float solid = textureLod(u_occluder, uv, 0.0).r;
	if (solid > 0.5) {
		frag_color = vec4(0.5, 0.5, 0.0, 1.0);
		return;
	}

	float dt = u_dt;
	float dt60 = dt * 60.0;
	vec2 prev_sample = textureLod(u_prev_vel, uv, 0.0).xy;
	vec2 vel = (prev_sample - 0.5) * 2.0;

	vec2 back_uv = clamp(uv - vel * dt * 0.45, vec2(0.005), vec2(0.995));
	vec2 advected = (textureLod(u_prev_vel, back_uv, 0.0).xy - 0.5) * 2.0;

	vec2 draft = vec2(sin(uv.y * 12.0 + u_time * 1.4) * 0.018, -0.028);
	float vel_decay = safe_pow(0.968, dt60);
	vec2 new_vel = advected * vel_decay + draft * dt;

	uint count = min(u_impulse_count, uint(MAX_IMPULSES));
	for (uint i = 0u; i < count; i++) {
		FluidImpulse imp = u_impulses[i];
		uint kind = imp.kind_pad.x;
		if (kind == IMPULSE_VELOCITY_DENSITY) {
			vec2 d = uv - imp.pos_sharp_scale.xy;
			float falloff = exp(-dot(d, d) * imp.pos_sharp_scale.z);
			new_vel += imp.vel_swirl_rad.xy * falloff * imp.pos_sharp_scale.w * dt60;
		} else if (kind == IMPULSE_VORTEX_BURST) {
			vec2 dc = uv - imp.pos_sharp_scale.xy;
			float r2 = dot(dc, dc);
			vec2 swirl = vec2(-dc.y, dc.x) * imp.vel_swirl_rad.z + dc * imp.vel_swirl_rad.w;
			new_vel += swirl * exp(-r2 * imp.pos_sharp_scale.z) * dt60 * imp.pos_sharp_scale.w;
		}
	}

	new_vel = clamp(new_vel, vec2(-1.0), vec2(1.0));
	frag_color = vec4(new_vel * 0.5 + 0.5, 0.0, 1.0);
}
