#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
out vec4 frag_color;

uniform vec2 u_eye_pos_uv;
uniform vec2 u_aim_dir;
uniform vec4 u_cone_params;
uniform uint u_flags;
uniform sampler2D u_albedo;
uniform sampler2D u_light;
uniform sampler2D u_emissive;
uniform sampler2D u_smoke;
uniform sampler2D u_occluder;

float trace_vision_los(vec2 origin, vec2 eye_pos) {
	vec2 dir = eye_pos - origin;
	float px_dist = length(dir * INTERNAL_RES);
	if (px_dist < 2.5) {
		return 1.0;
	}

	vec4 self_occ = textureLod(u_occluder, origin, 0.0);
	bool self_solid = self_occ.r > 0.85;
	int step_count = clamp(int(px_dist / 2.2) + 1, 6, 96);
	float inv_steps = 1.0 / float(step_count);
	float vis = 1.0;
	for (int i = 1; i < 96; i++) {
		if (i >= step_count) {
			break;
		}
		vec2 sample_uv = origin + dir * (float(i) * inv_steps);
		float occ = textureLod(u_occluder, sample_uv, 0.0).r;
		if (occ > 0.86 && !(self_solid && i <= 3)) {
			vis -= 0.55;
			if (vis <= 0.0) {
				return 0.0;
			}
		}
	}
	return vis;
}

void main() {
	vec2 uv = v_uv;
	vec3 albedo = textureLod(u_albedo, uv, 0.0).rgb;
	vec3 light = textureLod(u_light, uv, 0.0).rgb;
	vec3 emissive = textureLod(u_emissive, uv, 0.0).rgb;

	vec3 color = albedo * light + emissive;

	if ((u_flags & FLAG_FLUID) != 0u) {
		vec3 smoke = textureLod(u_smoke, uv, 0.0).rgb;
		color += smoke * (light * 0.36 + vec3(0.04, 0.08, 0.12));
	}

	if ((u_flags & FLAG_VISION_CONE) != 0u) {
		vec2 aspect = vec2(INTERNAL_RES.x / INTERNAL_RES.y, 1.0);
		vec2 to_px = (uv - u_eye_pos_uv) * aspect;
		float dist = length(to_px);
		vec2 dir = dist > 0.0001 ? (to_px / dist) : normalize(u_aim_dir);
		float ang_cos = dot(dir, normalize(u_aim_dir));
		float cone = smoothstep(u_cone_params.y, u_cone_params.x, ang_cos);
		float sense = smoothstep(u_cone_params.z, u_cone_params.z * 0.40, dist);
		float los = trace_vision_los(uv, u_eye_pos_uv);
		float vis = saturate(max(sense, cone) * los);
		float luma = dot(color, vec3(0.299, 0.587, 0.114));
		vec3 shroud = mix(vec3(luma) * vec3(0.76, 0.86, 0.80), color, 0.32) * u_cone_params.w;
		vec3 eye_hint = emissive * (1.0 - vis) * smoothstep(0.95, 0.16, dist) * 0.45;
		color = mix(shroud, color, vis) + eye_hint;
	}

	frag_color = vec4(saturate(color), 1.0);
}
