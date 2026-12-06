#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform int u_step_px;
uniform sampler2D u_jfa;

void main() {
	vec2 px = floor(v_uv * INTERNAL_RES);
	vec2 best_seed = vec2(-1.0, -1.0);
	float best_d2 = 1e12;

	for (int oy = -1; oy <= 1; oy++) {
		for (int ox = -1; ox <= 1; ox++) {
			vec2 n_px = px + vec2(float(ox * u_step_px), float(oy * u_step_px));
			if (n_px.x >= 0.0 && n_px.x < INTERNAL_RES.x && n_px.y >= 0.0 && n_px.y < INTERNAL_RES.y) {
				vec2 n_uv = (n_px + 0.5) / INTERNAL_RES;
				vec2 cand = textureLod(u_jfa, n_uv, 0.0).xy;
				if (cand.x >= 0.0) {
					vec2 diff = cand - px;
					float d2 = dot(diff, diff);
					if (d2 < best_d2) {
						best_d2 = d2;
						best_seed = cand;
					}
				}
			}
		}
	}

	frag_color = vec4(best_seed.x, best_seed.y, 0.0, 1.0);
}
