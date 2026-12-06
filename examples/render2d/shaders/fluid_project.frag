#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform float u_dt;
uniform uint u_flags;
uniform int u_init_frame;
uniform sampler2D u_vel;
uniform sampler2D u_occluder;

vec2 sample_fluid_vel(vec2 p) {
	float occ = textureLod(u_occluder, p, 0.0).r;
	if (occ > 0.5) {
		return vec2(0.0);
	}
	return (textureLod(u_vel, p, 0.0).xy - 0.5) * 2.0;
}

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

	vec2 tx = vec2(1.0 / FLUID_RES.x, 0.0);
	vec2 ty = vec2(0.0, 1.0 / FLUID_RES.y);

	vec2 v_c = sample_fluid_vel(uv);
	vec2 v_l = sample_fluid_vel(uv - tx);
	vec2 v_r = sample_fluid_vel(uv + tx);
	vec2 v_u = sample_fluid_vel(uv - ty);
	vec2 v_d = sample_fluid_vel(uv + ty);

	float curl = (v_r.y - v_l.y) - (v_d.x - v_u.x);
	float grad_x = abs(v_r.y - v_c.y) - abs(v_c.y - v_l.y);
	float grad_y = abs(v_d.x - v_c.x) - abs(v_c.x - v_u.x);
	vec2 n = vec2(grad_x, grad_y);
	n /= length(n) + 0.0001;

	vec2 vort_force = vec2(n.y, -n.x) * curl * 0.22;
	vec2 smooth_v = (v_l + v_r + v_u + v_d) * 0.25;
	float smooth_mix = 1.0 - safe_pow(0.92, u_dt * 60.0);
	vec2 out_v = mix(v_c, smooth_v, smooth_mix) + vort_force * u_dt * 8.0;

	float occ_l = textureLod(u_occluder, uv - tx, 0.0).r;
	float occ_r = textureLod(u_occluder, uv + tx, 0.0).r;
	float occ_u = textureLod(u_occluder, uv - ty, 0.0).r;
	float occ_d = textureLod(u_occluder, uv + ty, 0.0).r;
	if (occ_l > 0.5 && out_v.x < 0.0) out_v.x = -out_v.x * 0.35;
	if (occ_r > 0.5 && out_v.x > 0.0) out_v.x = -out_v.x * 0.35;
	if (occ_u > 0.5 && out_v.y < 0.0) out_v.y = -out_v.y * 0.35;
	if (occ_d > 0.5 && out_v.y > 0.0) out_v.y = -out_v.y * 0.35;

	out_v = clamp(out_v, vec2(-1.0), vec2(1.0));
	frag_color = vec4(out_v * 0.5 + 0.5, abs(curl) * 0.5, 1.0);
}
