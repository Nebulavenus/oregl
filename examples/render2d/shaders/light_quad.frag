#version 300 es
#extension GL_GOOGLE_include_directive : enable
precision highp float;

#include "render2d_common.glsl"

in vec2 v_uv;
flat in vec4 v_pos_rad_int;
flat in vec4 v_color_exp;
flat in vec4 v_shape_params;
flat in vec4 v_soft_spec;
flat in uvec2 v_flags_kind;

out vec4 frag_color;

uniform uint u_flags;
uniform uint u_lighting_mode;
uniform float u_sdf_softness;
uniform float u_generic_softness;
uniform float u_generic_absorption;
uniform float u_generic_step_px;
uniform sampler2D u_occluder;
uniform sampler2D u_normal;
uniform sampler2D u_sdf;
uniform sampler2D u_shadow;

float trace_shadow(vec2 origin, vec2 light_pos) {
	vec2 dir = light_pos - origin;
	float dist = length(dir);
	if (dist < 0.008) {
		return 1.0;
	}

	float self_solid = textureLod(u_occluder, origin, 0.0).r;
	float visibility = 1.0;
	for (int i = 1; i < 28; i++) {
		float frac = float(i) / 28.0;
		vec2 sample_uv = origin + dir * frac;
		float occ = textureLod(u_occluder, sample_uv, 0.0).r;
		if (occ > 0.5 && !(self_solid > 0.5 && i <= 2)) {
			visibility -= 0.22;
			if (visibility <= 0.06) {
				return 0.06;
			}
		}
	}
	return visibility;
}

float trace_shadow_sdf(vec2 origin, vec2 light_pos, float softness) {
	vec2 p0 = origin * INTERNAL_RES;
	vec2 p1 = light_pos * INTERNAL_RES;
	vec2 delta_px = p1 - p0;
	float max_t = length(delta_px);
	if (max_t < 2.0) {
		return 1.0;
	}
	vec2 dir = delta_px / max_t;
	bool self_solid = textureLod(u_occluder, origin, 0.0).r > 0.5;
	bool exited_rock = !self_solid;
	float free_rock = max(2.5, max_t * 0.075);
	float air_start_t = 0.0;
	float t = 1.0;
	float ph = 1e10;
	float penumbra = 1.0;
	float solid_pen = 1.0;

	for (int i = 0; i < 32; i++) {
		if (t >= max_t - 1.0) {
			break;
		}
		vec2 suv = (p0 + dir * t) / INTERNAL_RES;
		float d = textureLod(u_sdf, suv, 0.0).r;
		if (d < 0.35) {
			if (!exited_rock && t <= free_rock + 10.0) {
				t += 0.75;
				continue;
			}
			return 0.06;
		}
		if (!exited_rock) {
			exited_rock = true;
			air_start_t = t;
			float excess = max(0.0, (t - 0.35) - free_rock);
			solid_pen = clamp(exp(-excess * 0.22), 0.06, 1.0);
			ph = 1e10;
		}
		float y = (d * d) / (2.0 * ph);
		float h = sqrt(max(0.0, d * d - y * y));
		float denom = max(0.5, t - y);
		if (t > air_start_t + 2.0) {
			penumbra = min(penumbra, softness * h / denom);
		}
		ph = d;
		t += max(d * 0.85, 0.75);
	}
	if (!exited_rock) {
		return 0.06;
	}
	return clamp(penumbra * solid_pen, 0.06, 1.0);
}

vec3 trace_shadow_generic(vec2 origin, vec2 target_uv, float softness, float absorption, float step_px) {
	vec2 p0 = origin * INTERNAL_RES;
	vec2 p1 = target_uv * INTERNAL_RES;
	vec2 delta_px = p1 - p0;
	float dist_px = length(delta_px);
	if (dist_px < 1.5) {
		return vec3(1.0);
	}
	vec2 dir = delta_px / dist_px;

	vec4 occ_self = textureLod(u_occluder, origin, 0.0);
	bool self_dense = occ_self.r > 0.05;
	float receive_bias = occ_self.a;
	float free_dist = self_dense ? max(1.5, receive_bias * 7.5) : 0.0;

	float stride = max(step_px, dist_px / 48.0);
	int steps = clamp(int(ceil(dist_px / stride)), 6, 48);
	float actual_step = dist_px / float(steps);
	float jitter = ign_noise(floor(p0));

	vec3 trans = vec3(1.0);
	for (int i = 0; i < 48; i++) {
		if (i >= steps) {
			break;
		}
		float t = (float(i) + 0.5 + (jitter - 0.5) * 0.85) * actual_step;
		if (t >= dist_px - 0.75) {
			break;
		}
		if (t < free_dist) {
			continue;
		}
		vec2 suv = (p0 + dir * t) / INTERNAL_RES;
		float cone_r = max(0.0, (t - free_dist) * softness);
		float lod = clamp(log2(1.0 + cone_r), 0.0, SHADOW_MAX_MIP);
		vec4 s = textureLod(u_shadow, suv, lod);
		if (s.a > 0.002) {
			trans *= exp(-s.rgb * (actual_step * absorption));
			if (max(max(trans.r, trans.g), trans.b) <= 0.04) {
				return vec3(0.04);
			}
		}
	}
	return clamp(trans, vec3(0.04), vec3(1.0));
}

void main() {
	vec2 uv = v_uv;
	vec2 lpos = v_pos_rad_int.xy;
	float radius = v_pos_rad_int.z;
	float intensity = v_pos_rad_int.w;
	vec3 color = v_color_exp.rgb;
	float falloff_exp = v_color_exp.a;
	uint lflags = v_flags_kind.x;
	uint kind = v_flags_kind.y;

	vec2 aspect = vec2(INTERNAL_RES.x / INTERNAL_RES.y, 1.0);
	vec2 target_uv = lpos;
	vec2 delta = (lpos - uv) * aspect;
	float d = length(delta);

	if (kind == LIGHT_KIND_CAPSULE) {
		vec2 pb = v_shape_params.xy;
		vec2 ab = (pb - lpos) * aspect;
		vec2 ap = (uv - lpos) * aspect;
		float ab_len2 = max(dot(ab, ab), 1e-6);
		float seg_t = saturate(dot(ap, ab) / ab_len2);
		target_uv = mix(lpos, pb, seg_t);
		delta = (target_uv - uv) * aspect;
		d = max(length(delta) - v_shape_params.z, 0.0);
	}

	if (d >= radius || radius <= 0.0001) {
		frag_color = vec4(0.0);
		return;
	}

	float cone = 1.0;
	if (kind == LIGHT_KIND_SPOT) {
		vec2 from_light = d > 0.0001 ? (-delta / d) : v_shape_params.xy;
		vec2 sdir = normalize(v_shape_params.xy);
		float cos_a = dot(from_light, sdir);
		cone = smoothstep(v_shape_params.w, v_shape_params.z, cos_a);
		if (cone <= 0.0001) {
			frag_color = vec4(0.0);
			return;
		}
	}

	float atten = 0.0;
	if ((lflags & LIGHT_EXP_FALLOFF) != 0u) {
		float edge = saturate(1.0 - safe_pow(d / radius, 4.0));
		atten = exp(-d * falloff_exp) * edge;
	} else {
		atten = safe_pow(1.0 - d / radius, falloff_exp);
	}
	atten *= cone;

	vec3 vis_rgb = vec3(1.0);
	if (((lflags & LIGHT_CASTS_SHADOW) != 0u) && ((u_flags & FLAG_SHADOWS) != 0u)) {
		if (u_lighting_mode == LIGHTING_JFA_SDF) {
			vis_rgb = vec3(trace_shadow_sdf(uv, target_uv, u_sdf_softness));
		} else if (u_lighting_mode == LIGHTING_GENERIC_RAYMARCH) {
			float eff_soft = u_generic_softness * (v_soft_spec.x > 0.001 ? v_soft_spec.x : 1.0);
			vis_rgb = trace_shadow_generic(uv, target_uv, eff_soft, u_generic_absorption, u_generic_step_px);
		} else {
			vis_rgb = vec3(trace_shadow(uv, target_uv));
		}
	}

	float ndl = 1.0;
	float spec = 0.0;
	if (((lflags & LIGHT_USE_NORMALS) != 0u) && ((u_flags & FLAG_NORMALS) != 0u)) {
		float fg = textureLod(u_occluder, uv, 0.0).b;
		vec3 normal = normalize(textureLod(u_normal, uv, 0.0).rgb * 2.0 - 1.0);
		vec3 ldir = normalize(vec3(delta.x, delta.y, 0.28));
		float raw_ndl = max(dot(normal, ldir), 0.0);
		vec2 rim_dir = d > 0.0001 ? (delta / d) : vec2(0.0);
		float rim_dot = max(dot(normal.xy, rim_dir), 0.0);
		float rim = safe_pow(rim_dot, 2.0) * fg;
		ndl = mix(0.45 + raw_ndl * 0.85, 0.35 + raw_ndl * 1.15 + rim * 1.25, fg);

		float spec_str = v_soft_spec.y;
		if (spec_str > 0.001) {
			float shininess = max(v_soft_spec.z, 4.0);
			vec3 half_v = normalize(ldir + vec3(0.0, 0.0, 1.0));
			float ndh = max(dot(normal, half_v), 0.0);
			spec = safe_pow(ndh, shininess) * spec_str * (0.30 + 0.70 * fg);
		}
	}

	frag_color = vec4(color * atten * intensity * vis_rgb * (ndl + spec), 0.0);
}
