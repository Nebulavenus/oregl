#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform float u_ambient;
uniform uint u_flags;
uniform sampler2D u_c0;
uniform sampler2D u_occluder;
uniform sampler2D u_normal;
uniform sampler2D u_sdf;

vec3 fetch_c0_probe(int px, int py, int ax, int ay) {
	float tx = float(px * 2 + ax) + 0.5;
	float ty = float(py * 2 + ay) + 0.5;
	return textureLod(u_c0, vec2(tx, ty) / RC_ATLAS_RES, 0.0).rgb;
}

vec3 sample_c0_angle(int x0, int y0, int x1, int y1, vec2 w, int k) {
	int ax = k & 1;
	int ay = k >> 1;
	vec3 r00 = fetch_c0_probe(x0, y0, ax, ay);
	vec3 r10 = fetch_c0_probe(x1, y0, ax, ay);
	vec3 r01 = fetch_c0_probe(x0, y1, ax, ay);
	vec3 r11 = fetch_c0_probe(x1, y1, ax, ay);
	return mix(mix(r00, r10, w.x), mix(r01, r11, w.x), w.y);
}

float quadrant_normal_weight(vec3 normal, float fg, vec2 dir2) {
	vec3 ldir = normalize(vec3(dir2.x, dir2.y, 0.45));
	float ndl = max(dot(normal, ldir), 0.0);
	float rim = safe_pow(max(dot(normal.xy, dir2), 0.0), 2.0) * fg;
	return mix(0.66 + ndl * 0.54, 0.52 + ndl * 0.62 + rim * 0.36, fg);
}

void main() {
	vec2 px = floor(v_uv * INTERNAL_RES) + 0.5;

	vec4 occ_data = textureLod(u_occluder, v_uv, 0.0);
	float occ = occ_data.r;
	float fg = occ_data.b;
	vec3 normal = normalize(textureLod(u_normal, v_uv, 0.0).rgb * 2.0 - 1.0);

	vec2 sample_px = px;
	float wall_att = 1.0;
	if (occ > 0.5) {
		vec2 st = vec2(3.5, 3.5) / INTERNAL_RES;
		float d_r = textureLod(u_sdf, clamp(v_uv + vec2(st.x, 0.0), vec2(0.0), vec2(1.0)), 0.0).r;
		float d_l = textureLod(u_sdf, clamp(v_uv - vec2(st.x, 0.0), vec2(0.0), vec2(1.0)), 0.0).r;
		float d_d = textureLod(u_sdf, clamp(v_uv + vec2(0.0, st.y), vec2(0.0), vec2(1.0)), 0.0).r;
		float d_u = textureLod(u_sdf, clamp(v_uv - vec2(0.0, st.y), vec2(0.0), vec2(1.0)), 0.0).r;
		float max_d = max(max(d_r, d_l), max(d_d, d_u));
		vec2 grad = vec2(d_r - d_l, d_d - d_u) + normal.xy * 0.5;
		float glen = length(grad);
		if (glen > 0.001 && max_d > 0.01) {
			vec2 out_dir = grad / glen;
			float push = clamp(5.0 - max_d, 1.8, 4.2);
			sample_px = clamp(px + out_dir * push, vec2(0.5), INTERNAL_RES - 0.5);
			wall_att = smoothstep(0.0, 3.2, max_d) * 0.82;
		} else {
			wall_att = 0.0;
		}
	}

	int pw = int(RC_ATLAS_RES.x) / 2;
	int ph = int(RC_ATLAS_RES.y) / 2;
	vec2 pf = sample_px - 0.5;
	ivec2 p0 = ivec2(floor(pf));
	vec2 w = fract(pf);

	int x0 = clamp(p0.x, 0, pw - 1);
	int y0 = clamp(p0.y, 0, ph - 1);
	int x1 = clamp(p0.x + 1, 0, pw - 1);
	int y1 = clamp(p0.y + 1, 0, ph - 1);

	vec3 q0 = sample_c0_angle(x0, y0, x1, y1, w, 0);
	vec3 q1 = sample_c0_angle(x0, y0, x1, y1, w, 1);
	vec3 q2 = sample_c0_angle(x0, y0, x1, y1, w, 2);
	vec3 q3 = sample_c0_angle(x0, y0, x1, y1, w, 3);

	vec3 gi = (q0 + q1 + q2 + q3) * 0.25;
	if ((u_flags & FLAG_NORMALS) != 0u) {
		float inv_s = 0.70710678;
		float w0 = quadrant_normal_weight(normal, fg, vec2( inv_s,  inv_s));
		float w1 = quadrant_normal_weight(normal, fg, vec2(-inv_s,  inv_s));
		float w2 = quadrant_normal_weight(normal, fg, vec2(-inv_s, -inv_s));
		float w3 = quadrant_normal_weight(normal, fg, vec2( inv_s, -inv_s));
		gi = (q0 * w0 + q1 * w1 + q2 * w2 + q3 * w3) * 0.25;
	}

	vec3 ambient = vec3(0.55, 0.72, 1.0) * (u_ambient * 0.85);
	frag_color = vec4(gi * wall_att + ambient, 1.0);
}
