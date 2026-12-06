#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform uint u_cascade_idx;
uniform uint u_cascade_count;
uniform uint u_probe_step;
uniform uint u_angle_dim;
uniform uint u_rc_quality;
uniform float u_t_start;
uniform float u_t_end;
uniform float u_up_t_start;
uniform sampler2D u_rc_scene;
uniform sampler2D u_sdf;
uniform sampler2D u_upper_cascade;

const vec2 INV_INTERNAL_RES = vec2(1.0 / 320.0, 1.0 / 180.0);

vec3 fetch_rc_probe_angle(int px, int py, int ax, int ay, int adim) {
	return texelFetch(u_upper_cascade, ivec2(px * adim + ax, py * adim + ay), 0).rgb;
}

vec4 trace_rc_segment(vec2 start_px, vec2 dir, float seg_len, int max_steps) {
	float t = 0.0;
	for (int i = 0; i < 28; i++) {
		if (i >= max_steps || t >= seg_len) {
			break;
		}
		vec2 p = start_px + dir * t;
		if (p.x < 0.0 || p.x >= INTERNAL_RES.x || p.y < 0.0 || p.y >= INTERNAL_RES.y) {
			return vec4(0.0, 0.0, 0.0, 0.0);
		}
		float d = textureLod(u_sdf, p * INV_INTERNAL_RES, 0.0).r;
		if (d < 0.65) {
			vec4 sc = texelFetch(u_rc_scene, ivec2(p), 0);
			if (sc.a > 0.5) {
				return vec4(sc.rgb, 0.0);
			}
			t += 0.65;
		} else {
			t += max(d * 0.85, 0.65);
		}
	}
	return vec4(0.0, 0.0, 0.0, 1.0);
}

void main() {
	ivec2 fpx = ivec2(floor(v_uv * RC_ATLAS_RES));

	int adim = int(u_angle_dim);
	ivec2 probe_xy = fpx / adim;
	int max_probe_y = (int(INTERNAL_RES.y) + int(u_probe_step) - 1) / int(u_probe_step);
	if (probe_xy.y > max_probe_y) {
		frag_color = vec4(0.0, 0.0, 0.0, 1.0);
		return;
	}

	ivec2 angle_xy = fpx % adim;
	int angle_idx = angle_xy.y * adim + angle_xy.x;
	int angle_count = adim * adim;

	vec2 probe_pos = (vec2(float(probe_xy.x), float(probe_xy.y)) + 0.5) * float(u_probe_step);
	probe_pos.y = min(probe_pos.y, INTERNAL_RES.y - 0.5);

	float seg_len = max(0.0, u_t_end - u_t_start);

	if (u_cascade_idx + 1u >= u_cascade_count) {
		float theta = (float(angle_idx) + 0.5) * (TAU / float(angle_count));
		vec2 dir = vec2(cos(theta), sin(theta));
		vec4 tr = trace_rc_segment(probe_pos + dir * u_t_start, dir, seg_len, 28);
		frag_color = vec4(tr.rgb, 1.0);
		return;
	}

	float up_step = float(u_probe_step * 2u);
	int up_adim = adim * 2;
	int up_angle_count = up_adim * up_adim;
	int up_pw = int(RC_ATLAS_RES.x) / up_adim;
	int up_ph = int(RC_ATLAS_RES.y) / up_adim;
	vec2 up_pf = probe_pos / up_step - 0.5;
	ivec2 p0 = ivec2(floor(up_pf));
	vec2 w = fract(up_pf);

	int x0 = clamp(p0.x, 0, up_pw - 1);
	int y0 = clamp(p0.y, 0, up_ph - 1);
	int x1 = clamp(p0.x + 1, 0, up_pw - 1);
	int y1 = clamp(p0.y + 1, 0, up_ph - 1);

	float bw00 = (1.0 - w.x) * (1.0 - w.y);
	float bw10 = w.x * (1.0 - w.y);
	float bw01 = (1.0 - w.x) * w.y;
	float bw11 = w.x * w.y;

	float merge_len = max(seg_len, u_up_t_start - u_t_start);
	int max_steps = u_cascade_idx == 0u ? 6 : (u_cascade_idx == 1u ? 12 : (u_cascade_idx == 2u ? 18 : 24));

	vec3 accum = vec3(0.0);
	if (u_rc_quality != 0u) {
		for (int k = 0; k < 4; k++) {
			int ca = angle_idx * 4 + k;
			int cax = ca % up_adim;
			int cay = ca / up_adim;
			float theta = (float(ca) + 0.5) * (TAU / float(up_angle_count));
			vec2 dir = vec2(cos(theta), sin(theta));
			vec2 ray_start = probe_pos + dir * u_t_start;

			for (int b = 0; b < 4; b++) {
				int bx = (b & 1) == 0 ? x0 : x1;
				int by = (b >> 1) == 0 ? y0 : y1;
				float bw = b == 0 ? bw00 : (b == 1 ? bw10 : (b == 2 ? bw01 : bw11));
				if (bw <= 0.0001) {
					continue;
				}
				vec2 up_pos = (vec2(float(bx), float(by)) + 0.5) * up_step;
				up_pos.y = min(up_pos.y, INTERNAL_RES.y - 0.5);
				vec2 seg = (up_pos + dir * u_up_t_start) - ray_start;
				float seg_len_b = length(seg);
				vec4 tr = seg_len_b < 0.001
					? vec4(0.0, 0.0, 0.0, 1.0)
					: trace_rc_segment(ray_start, seg / seg_len_b, seg_len_b, 28);
				vec3 rad = tr.rgb;
				if (tr.a > 0.5) {
					rad += fetch_rc_probe_angle(bx, by, cax, cay, up_adim);
				}
				accum += rad * (bw * 0.25);
			}
		}
	} else {
		for (int k = 0; k < 4; k++) {
			int ca = angle_idx * 4 + k;
			int cax = ca % up_adim;
			int cay = ca / up_adim;
			float theta = (float(ca) + 0.5) * (TAU / float(up_angle_count));
			vec2 dir = vec2(cos(theta), sin(theta));

			vec4 tr = trace_rc_segment(probe_pos + dir * u_t_start, dir, merge_len, max_steps);
			vec3 rad = tr.rgb;
			if (tr.a > 0.5) {
				vec3 up_rad = vec3(0.0);
				if (bw00 > 0.0001) up_rad += fetch_rc_probe_angle(x0, y0, cax, cay, up_adim) * bw00;
				if (bw10 > 0.0001) up_rad += fetch_rc_probe_angle(x1, y0, cax, cay, up_adim) * bw10;
				if (bw01 > 0.0001) up_rad += fetch_rc_probe_angle(x0, y1, cax, cay, up_adim) * bw01;
				if (bw11 > 0.0001) up_rad += fetch_rc_probe_angle(x1, y1, cax, cay, up_adim) * bw11;
				rad += up_rad;
			}
			accum += rad * 0.25;
		}
	}

	frag_color = vec4(accum, 1.0);
}
