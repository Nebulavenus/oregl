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
uniform float u_t_start;
uniform float u_t_end;
uniform float u_up_t_start;
uniform sampler2D u_rc_scene;
uniform sampler2D u_sdf;
uniform sampler2D u_upper_cascade;

vec3 fetch_rc_probe_angle(int px, int py, int ax, int ay, int adim) {
	float tx = float(px * adim + ax) + 0.5;
	float ty = float(py * adim + ay) + 0.5;
	return textureLod(u_upper_cascade, vec2(tx, ty) / RC_ATLAS_RES, 0.0).rgb;
}

vec4 trace_rc_segment(vec2 start_px, vec2 end_px) {
	vec2 seg = end_px - start_px;
	float seg_len = length(seg);
	if (seg_len < 0.001) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	vec2 dir = seg / seg_len;
	float t = 0.0;
	for (int i = 0; i < 28; i++) {
		if (t >= seg_len) {
			break;
		}
		vec2 p = start_px + dir * t;
		if (p.x < 0.0 || p.x >= INTERNAL_RES.x || p.y < 0.0 || p.y >= INTERNAL_RES.y) {
			return vec4(0.0, 0.0, 0.0, 0.0);
		}
		vec2 suv = p / INTERNAL_RES;
		float d = textureLod(u_sdf, suv, 0.0).r;
		if (d < 0.65) {
			vec4 sc = textureLod(u_rc_scene, suv, 0.0);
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
	ivec2 angle_xy = fpx % adim;
	int angle_idx = angle_xy.y * adim + angle_xy.x;
	int angle_count = adim * adim;

	vec2 probe_pos = (vec2(float(probe_xy.x), float(probe_xy.y)) + 0.5) * float(u_probe_step);
	probe_pos.y = min(probe_pos.y, INTERNAL_RES.y - 0.5);

	if (u_cascade_idx + 1u >= u_cascade_count) {
		float theta = (float(angle_idx) + 0.5) * (TAU / float(angle_count));
		vec2 dir = vec2(cos(theta), sin(theta));
		vec4 tr = trace_rc_segment(probe_pos + dir * u_t_start, probe_pos + dir * u_t_end);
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

	vec3 accum = vec3(0.0);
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
			vec2 ray_end = up_pos + dir * u_up_t_start;
			vec4 tr = trace_rc_segment(ray_start, ray_end);
			vec3 rad = tr.rgb;
			if (tr.a > 0.5) {
				rad += fetch_rc_probe_angle(bx, by, cax, cay, up_adim);
			}
			accum += rad * (bw * 0.25);
		}
	}

	frag_color = vec4(accum, 1.0);
}
