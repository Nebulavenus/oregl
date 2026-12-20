package showcase

import "core:math"
import "core:math/linalg"
import "../../oregl"

S5_GRID :: 256

Scene5_State :: struct {
	pp:             oregl.Ping_Pong,
	pass_seed:      oregl.Compute_Pass,
	pass_step:      oregl.Compute_Pass,
	pass_display:   oregl.Compute_Pass,
	reduction:      oregl.Reduction_Pyramid,
	readback:       oregl.Async_Readback,
	linear_sampler: oregl.Sampler_Handle,
	can_linear:     bool,
	last_preset:    i32,
	step_accum:     f32,
}

S5_SEED_FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
uniform float u_seed_phase;
out vec4 o_out;
void main() {
	float u = 1.0;
	float v = 0.0;
	vec2 c = v_uv - vec2(0.5);
	float r = length(c);
	if (r < 0.06) {
		u = 0.5;
		v = 0.25;
	}
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.785398 + u_seed_phase;
		vec2 p = vec2(0.5) + vec2(cos(a), sin(a)) * (0.22 + 0.06 * sin(float(i) * 2.1));
		if (length(v_uv - p) < 0.032) {
			u = 0.48;
			v = 0.28;
		}
	}
	o_out = vec4(u, v, 0.0, 1.0);
}
`

S5_STEP_FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_state;
uniform vec2 u_texel;
uniform float u_feed;
uniform float u_kill;
uniform vec2 u_brush_uv;
uniform float u_brush_down;
uniform float u_brush_rad;
out vec4 o_out;

void main() {
	vec2 ab = texture(u_state, v_uv).rg;
	vec2 lap = -ab;
	lap += texture(u_state, v_uv + vec2( u_texel.x, 0.0)).rg * 0.2;
	lap += texture(u_state, v_uv + vec2(-u_texel.x, 0.0)).rg * 0.2;
	lap += texture(u_state, v_uv + vec2(0.0,  u_texel.y)).rg * 0.2;
	lap += texture(u_state, v_uv + vec2(0.0, -u_texel.y)).rg * 0.2;
	lap += texture(u_state, v_uv + vec2( u_texel.x,  u_texel.y)).rg * 0.05;
	lap += texture(u_state, v_uv + vec2(-u_texel.x,  u_texel.y)).rg * 0.05;
	lap += texture(u_state, v_uv + vec2( u_texel.x, -u_texel.y)).rg * 0.05;
	lap += texture(u_state, v_uv + vec2(-u_texel.x, -u_texel.y)).rg * 0.05;

	float a = ab.x;
	float b = ab.y;
	float abb = a * b * b;
	float na = a + (1.0 * lap.x - abb + u_feed * (1.0 - a)) * 1.0;
	float nb = b + (0.5 * lap.y + abb - (u_kill + u_feed) * b) * 1.0;

	if (u_brush_down > 0.5) {
		float d = length(v_uv - u_brush_uv);
		if (d < u_brush_rad) {
			na = 0.45;
			nb = 0.35;
		}
	}

	o_out = vec4(clamp(na, 0.0, 1.0), clamp(nb, 0.0, 1.0), 0.0, 1.0);
}
`

S5_DISPLAY_FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_state;
uniform vec2 u_texel;
uniform int u_colormap;
out vec4 o_color;

vec3 map_color(float v, int cm) {
	float t = clamp(v * 2.4, 0.0, 1.0);
	if (cm == 0) {
		vec3 c0 = vec3(0.03, 0.05, 0.11);
		vec3 c1 = vec3(0.06, 0.38, 0.62);
		vec3 c2 = vec3(0.18, 0.92, 0.82);
		vec3 c3 = vec3(0.96, 0.98, 0.86);
		if (t < 0.35) return mix(c0, c1, t / 0.35);
		if (t < 0.72) return mix(c1, c2, (t - 0.35) / 0.37);
		return mix(c2, c3, (t - 0.72) / 0.28);
	}
	if (cm == 1) {
		vec3 c0 = vec3(0.05, 0.02, 0.08);
		vec3 c1 = vec3(0.68, 0.10, 0.28);
		vec3 c2 = vec3(0.98, 0.55, 0.12);
		vec3 c3 = vec3(1.0, 0.97, 0.76);
		if (t < 0.35) return mix(c0, c1, t / 0.35);
		if (t < 0.72) return mix(c1, c2, (t - 0.35) / 0.37);
		return mix(c2, c3, (t - 0.72) / 0.28);
	}
	if (cm == 2) {
		return mix(vec3(0.94, 0.92, 0.87), vec3(0.08, 0.11, 0.16), smoothstep(0.12, 0.68, t));
	}
	return 0.5 + 0.5 * cos(6.28318 * (t * 0.85 + vec3(0.0, 0.33, 0.67)));
}

void main() {
	float v = texture(u_state, v_uv).g;
	float vx = texture(u_state, v_uv + vec2(u_texel.x, 0.0)).g - texture(u_state, v_uv - vec2(u_texel.x, 0.0)).g;
	float vy = texture(u_state, v_uv + vec2(0.0, u_texel.y)).g - texture(u_state, v_uv - vec2(0.0, u_texel.y)).g;
	vec3 N = normalize(vec3(-vx * 18.0, -vy * 18.0, 1.0));
	vec3 L = normalize(vec3(0.5, 0.7, 1.0));
	float shade = 0.62 + 0.48 * max(dot(N, L), 0.0);
	float spec = pow(max(dot(N, normalize(L + vec3(0.0, 0.0, 1.0))), 0.0), 32.0);
	vec3 col = map_color(v, u_colormap) * shade + vec3(0.28) * spec * smoothstep(0.1, 0.4, v);
	o_color = vec4(col, 1.0);
}
`

scene5_apply_preset :: proc(sc: ^Showcase, preset: i32) {
	switch preset {
	case 0:
		sc.params.s5_feed = 0.0545
		sc.params.s5_kill = 0.062
	case 1:
		sc.params.s5_feed = 0.0367
		sc.params.s5_kill = 0.0649
	case 2:
		sc.params.s5_feed = 0.014
		sc.params.s5_kill = 0.045
	case 3:
		sc.params.s5_feed = 0.029
		sc.params.s5_kill = 0.057
	case 4:
		sc.params.s5_feed = 0.030
		sc.params.s5_kill = 0.062
	}
}

scene5_reset :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	if !oregl.compute_pass_is_valid(ctx, sc.s5.pass_seed) {
		return
	}
	u := [1]oregl.Uniform_Binding{
		{name = "u_seed_phase", value = sc.time * 0.7 + f32(sc.params.s5_preset)},
	}
	oregl.compute_pass_dispatch(ctx, sc.s5.pass_seed, oregl.ping_pong_write_fbo(&sc.s5.pp), u[:])
	oregl.ping_pong_swap(&sc.s5.pp)

	for _ in 0 ..< 110 {
		su := [7]oregl.Uniform_Binding{
			{name = "u_state", value = oregl.ping_pong_read_texture(ctx, &sc.s5.pp, 0)},
			{name = "u_texel", value = [2]f32{1.0 / f32(S5_GRID), 1.0 / f32(S5_GRID)}},
			{name = "u_feed", value = sc.params.s5_feed},
			{name = "u_kill", value = sc.params.s5_kill},
			{name = "u_brush_uv", value = [2]f32{-1, -1}},
			{name = "u_brush_down", value = f32(0)},
			{name = "u_brush_rad", value = sc.params.s5_brush_radius},
		}
		oregl.compute_pass_dispatch(ctx, sc.s5.pass_step, oregl.ping_pong_write_fbo(&sc.s5.pp), su[:])
		oregl.ping_pong_swap(&sc.s5.pp)
	}
}

scene5_init :: proc(sc: ^Showcase) -> bool {
	ctx := sc.ctx
	ok: bool
	sc.s5.pp, ok = oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width  = S5_GRID,
		height = S5_GRID,
		format = sc.float_fmt,
		filter = .Nearest,
		wrap   = .Repeat,
	})
	if !ok {
		return false
	}
	sc.s5.pass_seed, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = S5_SEED_FRAG})
	if !ok {
		return false
	}
	sc.s5.pass_step, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = S5_STEP_FRAG})
	if !ok {
		return false
	}
	sc.s5.pass_display, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = S5_DISPLAY_FRAG})
	if !ok {
		return false
	}
	sc.s5.reduction, ok = oregl.reduction_create(ctx, S5_GRID, S5_GRID, .Sum, sc.float_fmt)
	if !ok {
		return false
	}
	sc.s5.readback, ok = oregl.async_readback_create(ctx, 1, 1, .RGBA32F)
	if !ok {
		return false
	}
	sc.s5.can_linear = (sc.float_fmt != .RGBA32F) || ctx.limits.texture_float_linear
	if sc.s5.can_linear {
		sc.s5.linear_sampler, ok = oregl.sampler_create(ctx, oregl.Sampler_Desc{
			min_filter = .Linear,
			mag_filter = .Linear,
			wrap_s     = .Repeat,
			wrap_t     = .Repeat,
		})
		if !ok {
			return false
		}
	}
	sc.s5.last_preset = sc.params.s5_preset
	scene5_reset(sc)
	return true
}

scene5_destroy :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	if sc.s5.linear_sampler.id != 0 { oregl.sampler_destroy(ctx, sc.s5.linear_sampler) }
	oregl.async_readback_destroy(ctx, &sc.s5.readback)
	oregl.reduction_destroy(ctx, &sc.s5.reduction)
	oregl.compute_pass_destroy(ctx, &sc.s5.pass_display)
	oregl.compute_pass_destroy(ctx, &sc.s5.pass_step)
	oregl.compute_pass_destroy(ctx, &sc.s5.pass_seed)
	oregl.ping_pong_destroy(ctx, &sc.s5.pp)
	sc.s5 = {}
}

scene5_render :: proc(sc: ^Showcase, dt: f32) {
	ctx := sc.ctx
	if sc.params.s5_preset != sc.s5.last_preset {
		sc.s5.last_preset = sc.params.s5_preset
		scene5_apply_preset(sc, sc.params.s5_preset)
		scene5_reset(sc)
	}

	if !sc.params.paused {
		base_substeps := int(clamp(sc.params.s5_substeps, i32(1), i32(16)))
		step_dt := f32(1.0) / f32(base_substeps * 60)
		max_steps := base_substeps * 2
		sc.s5.step_accum = min(sc.s5.step_accum + dt * sc.params.time_scale, step_dt * f32(max_steps))
		s := 0
		for sc.s5.step_accum >= step_dt && s < max_steps {
			brush_on: f32 = (sc.pointer_down && s == 0) ? 1.0 : 0.0
			su := [7]oregl.Uniform_Binding{
				{name = "u_state", value = oregl.ping_pong_read_texture(ctx, &sc.s5.pp, 0)},
				{name = "u_texel", value = [2]f32{1.0 / f32(S5_GRID), 1.0 / f32(S5_GRID)}},
				{name = "u_feed", value = sc.params.s5_feed},
				{name = "u_kill", value = sc.params.s5_kill},
				{name = "u_brush_uv", value = [2]f32{sc.pointer_uv[0], 1.0 - sc.pointer_uv[1]}},
				{name = "u_brush_down", value = brush_on},
				{name = "u_brush_rad", value = sc.params.s5_brush_radius},
			}
			oregl.compute_pass_dispatch(ctx, sc.s5.pass_step, oregl.ping_pong_write_fbo(&sc.s5.pp), su[:])
			oregl.ping_pong_swap(&sc.s5.pp)
			sc.s5.step_accum -= step_dt
			s += 1
		}
	}

	red_fbo, gok := oregl.reduction_run_gpu(ctx, &sc.s5.reduction, oregl.ping_pong_read_texture(ctx, &sc.s5.pp, 0))
	if gok {
		sum_val: [4]f32
		if oregl.async_readback_poll_slice(ctx, &sc.s5.readback, sum_val[:]) {
			sc.stats.readback_a = sum_val[1]
			sc.stats.readback_b = (sum_val[1] / f32(S5_GRID * S5_GRID)) * 100.0
		}
		if oregl.async_readback_can_begin(&sc.s5.readback) {
			oregl.async_readback_begin(ctx, &sc.s5.readback, red_fbo, 0, 0, 0)
		}
	}

	disp_sampler := (sc.params.s5_smooth_display && sc.s5.can_linear) ? sc.s5.linear_sampler : oregl.Sampler_Handle{}
	du := [3]oregl.Uniform_Binding{
		{name = "u_state", value = oregl.ping_pong_read_texture(ctx, &sc.s5.pp, 0), sampler = disp_sampler},
		{name = "u_texel", value = [2]f32{1.0 / f32(S5_GRID), 1.0 / f32(S5_GRID)}},
		{name = "u_colormap", value = sc.params.s5_colormap},
	}
	oregl.compute_pass_present(ctx, sc.s5.pass_display, du[:])
}

S6_VOL :: 64

Scene6_State :: struct {
	pp3d:      oregl.Ping_Pong_3D,
	pass_step: oregl.Compute_Pass,
	pass_ray:  oregl.Compute_Pass,
	sim_accum: f32,
}

S6_STEP3D_FRAG :: `#version 300 es
precision highp float;
precision highp sampler3D;

in vec2 v_uv;
uniform sampler3D u_state;
uniform int u_layer;
uniform float u_depth;
uniform float u_time;
uniform float u_swirl;
uniform float u_decay;
uniform float u_reset;

out vec4 o_out;

void main() {
	float z = (float(u_layer) + 0.5) / u_depth;
	vec3 uvw = vec3(v_uv, z);
	vec3 p = uvw * 2.0 - 1.0;

	vec3 vel = vec3(
		-p.z * u_swirl + 0.42 * sin(p.y * 5.8 + u_time * 1.4) + 0.18 * cos(p.z * 9.5 - u_time * 0.9),
		0.48 * cos(p.x * 5.4 - u_time * 1.1) + 0.22 * sin(p.z * 8.2 + u_time * 1.3) + 0.22 * (0.15 - p.y),
		p.x * u_swirl + 0.42 * cos(p.y * 5.8 - u_time * 1.2) + 0.18 * sin(p.x * 9.5 + u_time * 0.8)
	);

	vec3 prev_uvw = clamp(uvw - vel * 0.018, vec3(0.008), vec3(0.992));
	vec4 prev = (u_reset > 0.5) ? vec4(0.0) : texture(u_state, prev_uvw) * u_decay;
	prev.r = max(prev.r - 0.004, 0.0);

	float a = u_time * 1.25;
	vec3 e1 = vec3(cos(a) * 0.48, sin(a * 1.3) * 0.36, sin(a) * 0.48);
	vec3 e2 = vec3(cos(a + 3.14159) * 0.48, -sin(a * 1.1) * 0.36, sin(a + 3.14159) * 0.48);
	vec3 e3 = vec3(cos(-a * 1.6 + 1.1) * 0.32, cos(a * 1.9) * 0.48, sin(-a * 1.6 + 1.1) * 0.32);
	float d1 = exp(-dot(p - e1, p - e1) * 75.0);
	float d2 = exp(-dot(p - e2, p - e2) * 75.0);
	float d3 = exp(-dot(p - e3, p - e3) * 90.0);
	float ring = exp(-pow(length(p.xz) - 0.56, 2.0) * 95.0 - p.y * p.y * 85.0) * 0.55;

	float density = clamp(prev.r + d1 * 0.65 + d2 * 0.65 + d3 * 0.5 + ring * 0.28, 0.0, 2.5);
	float temp = clamp(prev.g + d1 * 0.9 - d2 * 0.35 + d3 * 0.25 + ring * 0.18, 0.0, 2.0);
	float edge_fade = smoothstep(1.0, 0.84, max(max(abs(p.x), abs(p.y)), abs(p.z)));
	o_out = vec4(density * edge_fade, temp * edge_fade, clamp(d2 + d3 * 0.6, 0.0, 1.0), 1.0);
}
`

S6_RAY_FRAG :: `#version 300 es
precision highp float;
precision highp sampler3D;

in vec2 v_uv;
uniform sampler3D u_vol;
uniform mat4 u_inv_vp;
uniform vec3 u_cam_pos;
uniform float u_emission;
uniform float u_time;
uniform int u_steps;
uniform int u_palette;
uniform int u_slice_view;
uniform float u_slice_z;

out vec4 o_color;

vec3 aces_tonemap(vec3 x) {
	return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}

vec3 vol_palette(float d, float temp, int pal) {
	if (pal == 0) {
		return mix(vec3(0.06, 0.52, 1.0), vec3(1.0, 0.24, 0.78), clamp(temp, 0.0, 1.0));
	}
	if (pal == 1) {
		return mix(vec3(0.95, 0.18, 0.03), vec3(1.0, 0.95, 0.42), clamp(d * 0.85 + temp * 0.45, 0.0, 1.0));
	}
	return mix(vec3(0.05, 0.88, 0.42), vec3(0.82, 1.0, 0.18), clamp(temp, 0.0, 1.0));
}

float box_edge(vec3 p) {
	vec3 a = abs(p);
	float d_xy = min(a.x, a.y);
	float d_xz = min(a.x, a.z);
	float d_yz = min(a.y, a.z);
	float second = max(max(d_xy, d_xz), d_yz);
	return smoothstep(0.976, 0.994, second);
}

void main() {
	if (u_slice_view == 1) {
		vec4 s = texture(u_vol, vec3(v_uv, clamp(u_slice_z, 0.0, 1.0)));
		vec3 col = vol_palette(s.r, s.g, u_palette) * s.r * u_emission * 1.15;
		o_color = vec4(pow(aces_tonemap(col), vec3(1.0 / 2.2)), 1.0);
		return;
	}

	vec2 ndc = v_uv * 2.0 - 1.0;
	vec4 far_w = u_inv_vp * vec4(ndc, 1.0, 1.0);
	vec3 rd = normalize(far_w.xyz / far_w.w - u_cam_pos);
	vec3 ro = u_cam_pos;

	vec3 inv_rd = 1.0 / (rd + vec3(1e-6));
	vec3 t0 = (-vec3(1.0) - ro) * inv_rd;
	vec3 t1 = ( vec3(1.0) - ro) * inv_rd;
	vec3 tmin = min(t0, t1);
	vec3 tmax = max(t0, t1);
	float t_enter = max(max(tmin.x, tmin.y), max(tmin.z, 0.0));
	float t_exit = min(min(tmax.x, tmax.y), tmax.z);

	vec3 bg = mix(vec3(0.003, 0.005, 0.012), vec3(0.012, 0.020, 0.042), v_uv.y);
	if (t_enter >= t_exit) {
		vec3 bg_out = pow(aces_tonemap(bg), vec3(1.0 / 2.2));
		o_color = vec4(bg_out, 1.0);
		return;
	}

	float front_edge = box_edge(ro + rd * t_enter);
	float back_edge = box_edge(ro + rd * t_exit);
	vec3 wire_col = vec3(0.18, 0.42, 0.72);
	vec3 bg_wire = bg + wire_col * (back_edge * 0.16);

	int steps = clamp(u_steps, 16, 96);
	float dt = (t_exit - t_enter) / float(steps);
	float jitter = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
	vec3 light_dir = normalize(vec3(0.6, 0.85, 0.45));
	vec3 accum = vec3(0.0);
	float trans = 1.0;

	for (int i = 0; i < 96; i++) {
		if (i >= steps || trans < 0.015) break;
		float t = t_enter + (float(i) + jitter) * dt;
		vec3 pos = ro + rd * t;
		vec3 uvw = pos * 0.5 + 0.5;
		vec4 s = texture(u_vol, uvw);
		float d_base = max(s.r - 0.05, 0.0);
		if (d_base > 0.002) {
			float wisp = 0.72 + 0.36 * sin(pos.x * 13.0 + pos.y * 9.0 + u_time * 0.9) * cos(pos.z * 11.0 - pos.y * 12.0 - u_time * 0.7);
			float d_sharp = pow(d_base, 1.18) * max(wisp, 0.35);
			float dens = d_sharp * dt * 4.2;
			float occ = texture(u_vol, clamp(uvw + light_dir * 0.075, vec3(0.0), vec3(1.0))).r;
			float shadow = exp(-occ * 2.4);
			float lit = 0.28 + 1.15 * shadow;
			float rim = clamp((d_base - occ) * 2.8, 0.0, 1.0);
			vec3 base_c = vol_palette(s.r, s.g, u_palette);
			vec3 c = (base_c * lit + vec3(0.85, 0.92, 1.0) * rim * 0.35) * u_emission * (0.55 + d_sharp * 1.15);
			accum += trans * c * dens;
			trans *= exp(-dens * 1.45);
		}
	}

	vec3 col = accum + bg_wire * trans + wire_col * (front_edge * 0.30 * trans);
	col = pow(aces_tonemap(col), vec3(1.0 / 2.2));
	o_color = vec4(col, 1.0);
}
`

scene6_reset :: proc(sc: ^Showcase) {
	if !oregl.compute_pass_is_valid(sc.ctx, sc.s6.pass_step) {
		return
	}
	eu := [5]oregl.Uniform_Binding{
		{name = "u_depth", value = f32(S6_VOL)},
		{name = "u_time", value = sc.time},
		{name = "u_swirl", value = sc.params.s6_swirl},
		{name = "u_decay", value = sc.params.s6_decay},
		{name = "u_reset", value = f32(1.0)},
	}
	oregl.compute_pass_step_3d(sc.ctx, sc.s6.pass_step, &sc.s6.pp3d, "u_state", "u_layer", eu[:])
	for i in 0 ..< 18 {
		eu[1].value = sc.time + f32(i + 1) * (1.0 / 60.0)
		eu[4].value = f32(0.0)
		oregl.compute_pass_step_3d(sc.ctx, sc.s6.pass_step, &sc.s6.pp3d, "u_state", "u_layer", eu[:])
	}
	sc.s6.sim_accum = 0
}

scene6_init :: proc(sc: ^Showcase) -> bool {
	ctx := sc.ctx
	vol_fmt := (ctx.limits.color_buffer_half_float || ctx.limits.color_buffer_float) ? oregl.Texture_Format.RGBA16F : oregl.Texture_Format.RGBA8
	ok: bool
	sc.s6.pp3d, ok = oregl.ping_pong_3d_create(ctx, oregl.Ping_Pong_3D_Desc{
		width  = S6_VOL,
		height = S6_VOL,
		depth  = S6_VOL,
		target = .Tex_3D,
		format = vol_fmt,
		filter = .Linear,
		wrap   = .Clamp_To_Edge,
	})
	if !ok {
		return false
	}
	sc.s6.pass_step, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = S6_STEP3D_FRAG})
	if !ok {
		return false
	}
	sc.s6.pass_ray, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = S6_RAY_FRAG})
	if !ok {
		return false
	}
	scene6_reset(sc)
	return true
}

scene6_destroy :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	oregl.compute_pass_destroy(ctx, &sc.s6.pass_ray)
	oregl.compute_pass_destroy(ctx, &sc.s6.pass_step)
	oregl.ping_pong_3d_destroy(ctx, &sc.s6.pp3d)
	sc.s6 = {}
}

scene6_render :: proc(sc: ^Showcase, view, proj, vp: matrix[4, 4]f32, eye: [3]f32, dt: f32) {
	ctx := sc.ctx
	if !sc.params.paused {
		step_dt :: f32(1.0 / 60.0)
		sc.s6.sim_accum = min(sc.s6.sim_accum + dt * sc.params.time_scale, step_dt * 2.0)
		steps_run := 0
		for sc.s6.sim_accum >= step_dt && steps_run < 2 {
			eu := [5]oregl.Uniform_Binding{
				{name = "u_depth", value = f32(S6_VOL)},
				{name = "u_time", value = sc.time},
				{name = "u_swirl", value = sc.params.s6_swirl},
				{name = "u_decay", value = sc.params.s6_decay},
				{name = "u_reset", value = f32(0.0)},
			}
			oregl.compute_pass_step_3d(ctx, sc.s6.pass_step, &sc.s6.pp3d, "u_state", "u_layer", eu[:])
			sc.s6.sim_accum -= step_dt
			steps_run += 1
		}
	}

	inv_vp := linalg.matrix4_inverse_f32(vp)
	ru := [9]oregl.Uniform_Binding{
		{name = "u_vol", value = oregl.ping_pong_3d_read_texture(&sc.s6.pp3d)},
		{name = "u_inv_vp", value = inv_vp},
		{name = "u_cam_pos", value = eye},
		{name = "u_emission", value = sc.params.s6_emission},
		{name = "u_time", value = sc.time},
		{name = "u_steps", value = sc.params.s6_steps},
		{name = "u_palette", value = sc.params.s6_palette},
		{name = "u_slice_view", value = sc.params.s6_slice_view ? i32(1) : i32(0)},
		{name = "u_slice_z", value = sc.params.s6_slice_z},
	}
	oregl.compute_pass_present(ctx, sc.s6.pass_ray, ru[:])
}

S7_MAX_PARTICLES :: 65536

Scene7_State :: struct {
	tf:       oregl.TF_Ping_Pong,
	cmd_draw: oregl.Command_Handle,
}

S7_TF_VERT :: `#version 300 es
layout(location = 0) in vec4 a_pos_life;
layout(location = 1) in vec4 a_vel_seed;

uniform float u_dt;
uniform float u_time;
uniform float u_curl;
uniform float u_attractor;
uniform float u_damping;
uniform vec3 u_target;
uniform float u_reset;

out vec4 v_pos_life;
out vec4 v_vel_seed;

vec3 hash3(float s) {
	vec3 p = fract(vec3(s) * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx) * 2.0 - 1.0;
}

void main() {
	vec3 pos = a_pos_life.xyz;
	float life = a_pos_life.w;
	vec3 vel = a_vel_seed.xyz;
	float seed = a_vel_seed.w;

	if (u_reset > 0.5 || life <= 0.0) {
		vec3 h = hash3(seed + floor(u_time * 0.5) * 0.13);
		float r = 1.6 + 1.2 * abs(h.x);
		float a = h.y * 3.14159265;
		float b = h.z * 1.2;
		pos = vec3(cos(a) * cos(b), sin(b) * 0.65, sin(a) * cos(b)) * r;
		vel = vec3(-pos.z, 0.15 * h.x, pos.x) * 0.45;
		life = 0.6 + 0.6 * fract(seed * 17.31);
	} else {
		vec3 p = pos * 1.15;
		vec3 curl = vec3(
			sin(p.y * 2.1 + u_time) - cos(p.z * 1.9 - u_time * 0.7),
			sin(p.z * 2.3 + u_time * 0.8) - cos(p.x * 2.0 + u_time),
			sin(p.x * 1.8 - u_time * 0.9) - cos(p.y * 2.2 + u_time * 0.6)
		);
		vec3 to_t = u_target - pos;
		float dist = max(length(to_t), 0.35);
		vec3 pull = (to_t / (dist * dist + 0.35)) * u_attractor;
		vec3 swirl = normalize(vec3(-pos.z, 0.05, pos.x) + vec3(1e-4)) * 0.45;

		vel = (vel + (curl * u_curl + pull + swirl) * u_dt) * pow(u_damping, u_dt * 60.0);
		pos += vel * u_dt;
		life -= u_dt * 0.14;
	}

	v_pos_life = vec4(pos, life);
	v_vel_seed = vec4(vel, seed);
}
`

S7_DRAW_VERT :: `#version 300 es
layout(location = 0) in vec4 a_pos_life;
layout(location = 1) in vec4 a_vel_seed;

#include "camera_ubo.glsl"

uniform float u_point_size;
uniform int u_color_mode;

out vec3 v_color;
out float v_alpha;

void main() {
	vec4 clip = u_view_proj * vec4(a_pos_life.xyz, 1.0);
	gl_Position = clip;
	float dist = max(clip.w, 0.5);
	gl_PointSize = clamp(u_point_size * (7.0 / dist), 1.5, 18.0);

	float spd = clamp(length(a_vel_seed.xyz) * 0.35, 0.0, 1.0);
	if (u_color_mode == 0) {
		v_color = mix(vec3(0.12, 0.52, 1.0), vec3(1.0, 0.35, 0.82), spd);
	} else if (u_color_mode == 1) {
		v_color = mix(vec3(0.95, 0.25, 0.08), vec3(1.0, 0.94, 0.48), spd);
	} else {
		float h = fract(a_vel_seed.w * 1.618 + spd * 0.25);
		v_color = 0.55 + 0.45 * cos(6.28318 * (h + vec3(0.0, 0.33, 0.67)));
	}
	v_alpha = clamp(a_pos_life.w * 1.4, 0.0, 1.0) * 0.65;
}
`

S7_DRAW_FRAG :: `#version 300 es
precision highp float;
in vec3 v_color;
in float v_alpha;
out vec4 o_color;
void main() {
	vec2 d = gl_PointCoord * 2.0 - 1.0;
	float r2 = dot(d, d);
	if (r2 > 1.0) discard;
	float glow = exp(-r2 * 3.2);
	o_color = vec4(v_color * glow, glow * v_alpha);
}
`

scene7_reset :: proc(sc: ^Showcase) {
	if !sc.s7.tf.has_program {
		return
	}
	u := [7]oregl.Uniform_Binding{
		{name = "u_dt", value = f32(0.016)},
		{name = "u_time", value = sc.time},
		{name = "u_curl", value = sc.params.s7_curl},
		{name = "u_attractor", value = sc.params.s7_attractor},
		{name = "u_damping", value = sc.params.s7_damping},
		{name = "u_target", value = [3]f32{0, 0, 0}},
		{name = "u_reset", value = f32(1.0)},
	}
	oregl.tf_ping_pong_step(sc.ctx, &sc.s7.tf, u[:], nil, S7_MAX_PARTICLES)
}

scene7_init :: proc(sc: ^Showcase) -> bool {
	ctx := sc.ctx
	init_pos := make([][4]f32, S7_MAX_PARTICLES)
	init_vel := make([][4]f32, S7_MAX_PARTICLES)
	defer delete(init_pos)
	defer delete(init_vel)

	for i in 0 ..< S7_MAX_PARTICLES {
		fi := f32(i)
		ang := fi * 2.3999632
		rad := 0.6 + 2.4 * math.sqrt(fi / f32(S7_MAX_PARTICLES))
		y := math.sin(fi * 0.37) * 0.85
		init_pos[i] = {math.cos(ang) * rad, y, math.sin(ang) * rad, 0.2 + math.mod(fi * 0.6180339, 1.0)}
		init_vel[i] = {-math.sin(ang) * 0.5, 0.1 * math.cos(fi), math.cos(ang) * 0.5, fi * 0.0137 + 0.1}
	}

	sep_strides := [2]int{size_of([4]f32), size_of([4]f32)}

	ok: bool
	sc.s7.tf, ok = oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert             = S7_TF_VERT,
		varyings         = {"v_pos_life", "v_vel_seed"},
		attributes       = {
			{location = 0, size = 4, stride = size_of([4]f32), offset = 0},
			{location = 1, size = 4, stride = size_of([4]f32), offset = 0},
		},
		element_count    = S7_MAX_PARTICLES,
		mode             = .Separate,
		separate_strides = sep_strides[:],
		label            = "s7_particles_tf",
	})
	if !ok {
		return false
	}
	_ = oregl.tf_ping_pong_upload_at_slice(ctx, &sc.s7.tf, 0, init_pos)
	_ = oregl.tf_ping_pong_upload_at_slice(ctx, &sc.s7.tf, 1, init_vel)

	sc.s7.cmd_draw, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert      = S7_DRAW_VERT,
		frag      = S7_DRAW_FRAG,
		primitive = .Points,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(false, false, .Always),
			blend = oregl.blend_additive(),
			cull  = oregl.cull_state(false),
		},
	})
	return ok
}

scene7_destroy :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	if sc.s7.cmd_draw.id != 0 { oregl.command_destroy(ctx, sc.s7.cmd_draw) }
	oregl.tf_ping_pong_destroy(ctx, &sc.s7.tf)
	sc.s7 = {}
}

scene7_render :: proc(sc: ^Showcase, view, proj, vp: matrix[4, 4]f32, eye: [3]f32, dt: f32) {
	ctx := sc.ctx
	count := clamp(sc.params.s7_count, i32(4096), i32(S7_MAX_PARTICLES))

	target := [3]f32{math.cos(sc.time * 0.65) * 1.4, math.sin(sc.time * 0.9) * 0.7, math.sin(sc.time * 0.65) * 1.4}
	if sc.pointer_down {
		target = {(sc.pointer_uv[0] * 2.0 - 1.0) * 3.0, (1.0 - sc.pointer_uv[1] * 2.0) * 2.2, 0.0}
	}

	if !sc.params.paused {
		tu := [7]oregl.Uniform_Binding{
			{name = "u_dt", value = dt * sc.params.time_scale},
			{name = "u_time", value = sc.time},
			{name = "u_curl", value = sc.params.s7_curl},
			{name = "u_attractor", value = sc.params.s7_attractor},
			{name = "u_damping", value = sc.params.s7_damping},
			{name = "u_target", value = target},
			{name = "u_reset", value = f32(0.0)},
		}
		oregl.tf_ping_pong_step(ctx, &sc.s7.tf, tu[:], nil, count)
	}

	oregl.clear(ctx, oregl.Clear_Options{
		color = [4]f32{0.015, 0.02, 0.04, 1.0},
	})

	cam_ubo := [1]oregl.UBO_Binding{
		{block_name = "CameraUBO", buffer = sc.camera_ubo, offset = 0, size = size_of(Camera_UBO_Data)},
	}
	du := [2]oregl.Uniform_Binding{
		{name = "u_point_size", value = sc.params.s7_point_size},
		{name = "u_color_mode", value = sc.params.s7_color_mode},
	}
	oregl.draw(ctx, sc.s7.cmd_draw, {
		vao      = oregl.tf_ping_pong_read_vao(&sc.s7.tf),
		count    = count,
		ubos     = cam_ubo[:],
		uniforms = du[:],
	})
}

S8_AGENTS :: 16384
S8_GRID :: 256
S8_HIST_BINS :: 64

Scene8_State :: struct {
	agents_tf:    oregl.TF_Ping_Pong,
	deposit_fb:   oregl.Framebuffer_Handle,
	trail_pp:     oregl.Ping_Pong,
	hist_fb:      oregl.Framebuffer_Handle,
	scatter_add:  oregl.Scatter_Pass,
	scatter_max:  oregl.Scatter_Pass,
	scatter_hist: oregl.Scatter_Pass,
	pass_diffuse:  oregl.Compute_Pass,
	pass_display:  oregl.Compute_Pass,
	diffuse_accum: f32,
}

S8_AGENT_TF_VERT :: `#version 300 es
layout(location = 0) in vec4 a_agent;

uniform sampler2D u_trail;
uniform float u_dt;
uniform float u_speed;
uniform float u_sensor_angle;
uniform float u_time;
uniform vec2 u_pointer;
uniform float u_pointer_down;
uniform float u_reset;

out vec4 v_agent;

float hash1(float n) {
	return fract(sin(n) * 43758.5453123);
}

void main() {
	vec2 pos = a_agent.xy;
	float ang = a_agent.z;
	float sp = a_agent.w;

	if (u_reset > 0.5) {
		float id = float(gl_VertexID);
		float rx = hash1(id * 1.13 + u_time);
		float ry = hash1(id * 2.71 + u_time * 1.3);
		pos = vec2(0.06 + rx * 0.88, 0.06 + ry * 0.88);
		ang = hash1(id * 3.97 + u_time) * 6.2831853;
		v_agent = vec4(pos, ang, sp);
		return;
	}

	float sd = 0.018;
	vec2 f_uv = fract(pos + vec2(cos(ang), sin(ang)) * sd);
	vec2 l_uv = fract(pos + vec2(cos(ang + u_sensor_angle), sin(ang + u_sensor_angle)) * sd);
	vec2 r_uv = fract(pos + vec2(cos(ang - u_sensor_angle), sin(ang - u_sensor_angle)) * sd);

	float wf = texture(u_trail, f_uv).r;
	float wl = texture(u_trail, l_uv).r;
	float wr = texture(u_trail, r_uv).r;

	float turn = 0.24 * u_speed;
	float rnd = hash1(float(gl_VertexID) * 0.013 + u_time);
	if (wf > wl && wf > wr) {
		ang += (rnd - 0.5) * 0.04;
	} else if (wf < wl && wf < wr) {
		ang += (rnd - 0.5) * 2.0 * turn;
	} else if (wl > wr) {
		ang += turn;
	} else if (wr > wl) {
		ang -= turn;
	}

	if (u_pointer_down > 0.5) {
		vec2 to_p = u_pointer - pos;
		if (length(to_p) < 0.32) {
			float target_ang = atan(to_p.y, to_p.x);
			ang += sin(target_ang - ang) * 0.22;
		}
	}

	pos = fract(pos + vec2(cos(ang), sin(ang)) * (0.0038 * u_speed) * (u_dt * 60.0));
	v_agent = vec4(pos, ang, sp);
}
`

S8_SCATTER_VERT :: `#version 300 es
layout(location = 0) in vec4 a_agent;
uniform float u_deposit;
out vec4 v_value;
void main() {
	vec2 ndc = a_agent.xy * 2.0 - 1.0;
	gl_Position = vec4(ndc, 0.0, 1.0);
	gl_PointSize = 1.0;
	float s = a_agent.w;
	v_value = vec4(u_deposit, u_deposit * (0.3 + 0.7 * s), u_deposit * (1.0 - s), 1.0);
}
`

S8_MAX_SPLAT_VERT :: `#version 300 es
layout(location = 0) in vec4 a_agent;
uniform float u_time;
out vec4 v_value;
void main() {
	vec2 ndc = a_agent.xy * 2.0 - 1.0;
	gl_Position = vec4(ndc, 0.0, 1.0);
	gl_PointSize = 3.0;
	float h = 0.25 + 0.75 * abs(sin(float(gl_VertexID) * 0.07 + u_time * 1.8));
	v_value = vec4(h, h * a_agent.w, h * (1.0 - a_agent.w), 1.0);
}
`

S8_HIST_VERT :: `#version 300 es
uniform sampler2D u_trail;
out vec4 v_value;
void main() {
	int idx = gl_VertexID;
	int x = (idx % 64) * 4 + 2;
	int y = (idx / 64) * 4 + 2;
	float lum = clamp(texelFetch(u_trail, ivec2(x, y), 0).r * 0.85, 0.0, 0.999);
	int bin = int(lum * 64.0);
	float ndc_x = ((float(bin) + 0.5) / 64.0) * 2.0 - 1.0;
	gl_Position = vec4(ndc_x, 0.0, 0.0, 1.0);
	gl_PointSize = 1.0;
	v_value = vec4(1.0, 0.0, 0.0, 0.0);
}
`

S8_DIFFUSE_FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_trail;
uniform sampler2D u_deposit;
uniform vec2 u_texel;
uniform float u_decay;
out vec4 o_out;

void main() {
	vec3 sum = vec3(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			sum += texture(u_trail, v_uv + vec2(x, y) * u_texel).rgb;
		}
	}
	vec3 dep = texture(u_deposit, v_uv).rgb;
	vec3 out_c = min((sum / 9.0) * u_decay + dep, vec3(3.0));
	o_out = vec4(out_c, 1.0);
}
`

S8_DISPLAY_FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_trail;
uniform sampler2D u_deposit;
uniform sampler2D u_hist;
uniform int u_mode;
uniform int u_show_hist;
out vec4 o_color;

void main() {
	vec3 src = (u_mode == 0) ? texture(u_trail, v_uv).rgb : texture(u_deposit, v_uv).rgb;
	float v = clamp(src.r, 0.0, 1.5);
	vec3 col;
	if (u_mode == 0) {
		vec3 c0 = vec3(0.02, 0.03, 0.07);
		vec3 c1 = vec3(0.06, 0.42, 0.68);
		vec3 c2 = vec3(0.22, 0.95, 0.72);
		vec3 c3 = vec3(1.0, 0.96, 0.62);
		float t = 1.0 - exp(-max(src.r, 0.0) * 1.25);
		if (t < 0.35) col = mix(c0, c1, t / 0.35);
		else if (t < 0.72) col = mix(c1, c2, (t - 0.35) / 0.37);
		else col = mix(c2, c3, (t - 0.72) / 0.28);
	} else if (u_mode == 1) {
		float t = 1.0 - exp(-max(src.r, 0.0) * 1.8);
		col = mix(vec3(0.02, 0.02, 0.06), vec3(1.0, 0.48, 0.14), sqrt(t));
	} else {
		float t = clamp(v, 0.0, 1.0);
		col = mix(vec3(0.03, 0.04, 0.09), vec3(0.95, 0.25, 0.85), t) + vec3(0.15, 0.85, 1.0) * src.g;
	}

	if (u_show_hist == 1 && v_uv.y < 0.20) {
		int bin = clamp(int(v_uv.x * 64.0), 0, 63);
		float cnt = texelFetch(u_hist, ivec2(bin, 0), 0).r;
		float h = clamp(log(1.0 + cnt) / 7.5, 0.0, 1.0) * 0.18;
		col *= 0.32;
		if (v_uv.y < h) {
			vec3 bar = mix(vec3(0.2, 0.85, 1.0), vec3(1.0, 0.72, 0.2), float(bin) / 63.0);
			col = mix(col, bar, 0.9);
		}
		if (abs(v_uv.y - 0.20) < 0.0025) {
			col = vec3(0.4, 0.55, 0.75);
		}
	}
	o_color = vec4(col, 1.0);
}
`

scene8_reset :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	if !sc.s8.agents_tf.has_program {
		return
	}
	oregl.clear(ctx, oregl.Clear_Options{framebuffer = oregl.ping_pong_write_fbo(&sc.s8.trail_pp), color = [4]f32{0, 0, 0, 1}})
	oregl.ping_pong_swap(&sc.s8.trail_pp)
	oregl.clear(ctx, oregl.Clear_Options{framebuffer = oregl.ping_pong_write_fbo(&sc.s8.trail_pp), color = [4]f32{0, 0, 0, 1}})
	oregl.ping_pong_swap(&sc.s8.trail_pp)

	tu := [8]oregl.Uniform_Binding{
		{name = "u_trail", value = oregl.ping_pong_read_texture(ctx, &sc.s8.trail_pp, 0)},
		{name = "u_dt", value = f32(0.016)},
		{name = "u_speed", value = sc.params.s8_speed},
		{name = "u_sensor_angle", value = sc.params.s8_sensor_angle},
		{name = "u_time", value = sc.time},
		{name = "u_pointer", value = [2]f32{0.5, 0.5}},
		{name = "u_pointer_down", value = f32(0.0)},
		{name = "u_reset", value = f32(1.0)},
	}
	oregl.tf_ping_pong_step(ctx, &sc.s8.agents_tf, tu[:])
}

scene8_init :: proc(sc: ^Showcase) -> bool {
	ctx := sc.ctx
	init_agents := make([][4]f32, S8_AGENTS)
	defer delete(init_agents)
	for i in 0 ..< S8_AGENTS {
		fi := f32(i)
		rx := math.mod(math.sin(fi * 12.9898 + 1.0) * 43758.5453, 1.0)
		ry := math.mod(math.sin(fi * 78.233 + 2.0) * 43758.5453, 1.0)
		ra := math.mod(math.sin(fi * 37.719 + 3.0) * 43758.5453, 1.0)
		init_agents[i] = {
			0.06 + math.abs(rx) * 0.88,
			0.06 + math.abs(ry) * 0.88,
			math.abs(ra) * math.TAU,
			f32(i & 1),
		}
	}

	ok: bool
	sc.s8.agents_tf, ok = oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert           = S8_AGENT_TF_VERT,
		varyings       = {"v_agent"},
		attributes     = {{location = 0, size = 4, stride = size_of([4]f32), offset = 0}},
		element_count  = S8_AGENTS,
		element_stride = size_of([4]f32),
		mode           = .Interleaved,
		label          = "s8_agents_tf",
	})
	if !ok {
		return false
	}
	_ = oregl.tf_ping_pong_upload_slice(ctx, &sc.s8.agents_tf, init_agents)

	sc.s8.deposit_fb, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = S8_GRID,
		height       = S8_GRID,
		color_format = sc.blend_flt_fmt,
		color_filter = .Nearest,
		color_wrap   = .Repeat,
	})
	if !ok {
		return false
	}

	sc.s8.trail_pp, ok = oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width  = S8_GRID,
		height = S8_GRID,
		format = sc.blend_flt_fmt,
		filter = .Nearest,
		wrap   = .Repeat,
	})
	if !ok {
		return false
	}

	sc.s8.hist_fb, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = S8_HIST_BINS,
		height       = 1,
		color_format = sc.blend_flt_fmt,
		color_filter = .Nearest,
		color_wrap   = .Clamp_To_Edge,
	})
	if !ok {
		return false
	}

	sc.s8.scatter_add, ok = oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{
		vert = S8_SCATTER_VERT,
		op   = .Add,
	})
	if !ok {
		return false
	}

	sc.s8.scatter_max, ok = oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{
		vert = S8_MAX_SPLAT_VERT,
		op   = .Max,
	})
	if !ok {
		return false
	}

	sc.s8.scatter_hist, ok = oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{
		vert = S8_HIST_VERT,
		op   = .Add,
	})
	if !ok {
		return false
	}

	sc.s8.pass_diffuse, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = S8_DIFFUSE_FRAG})
	if !ok {
		return false
	}

	sc.s8.pass_display, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = S8_DISPLAY_FRAG})
	return ok
}

scene8_destroy :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	oregl.compute_pass_destroy(ctx, &sc.s8.pass_display)
	oregl.compute_pass_destroy(ctx, &sc.s8.pass_diffuse)
	oregl.scatter_pass_destroy(ctx, &sc.s8.scatter_hist)
	oregl.scatter_pass_destroy(ctx, &sc.s8.scatter_max)
	oregl.scatter_pass_destroy(ctx, &sc.s8.scatter_add)
	if sc.s8.hist_fb.id != 0 { oregl.framebuffer_destroy(ctx, sc.s8.hist_fb) }
	oregl.ping_pong_destroy(ctx, &sc.s8.trail_pp)
	if sc.s8.deposit_fb.id != 0 { oregl.framebuffer_destroy(ctx, sc.s8.deposit_fb) }
	oregl.tf_ping_pong_destroy(ctx, &sc.s8.agents_tf)
	sc.s8 = {}
}

scene8_render :: proc(sc: ^Showcase, dt: f32) {
	ctx := sc.ctx
	if !sc.params.paused {
		tu := [8]oregl.Uniform_Binding{
			{name = "u_trail", value = oregl.ping_pong_read_texture(ctx, &sc.s8.trail_pp, 0)},
			{name = "u_dt", value = dt * sc.params.time_scale},
			{name = "u_speed", value = sc.params.s8_speed},
			{name = "u_sensor_angle", value = sc.params.s8_sensor_angle},
			{name = "u_time", value = sc.time},
			{name = "u_pointer", value = [2]f32{sc.pointer_uv[0], 1.0 - sc.pointer_uv[1]}},
			{name = "u_pointer_down", value = sc.pointer_down ? f32(1.0) : f32(0.0)},
			{name = "u_reset", value = f32(0.0)},
		}
		oregl.tf_ping_pong_step(ctx, &sc.s8.agents_tf, tu[:])
	}

	if sc.params.s8_mode == 2 {
		mu := [1]oregl.Uniform_Binding{{name = "u_time", value = sc.time}}
		oregl.scatter_pass_dispatch(
			ctx,
			sc.s8.scatter_max,
			sc.s8.deposit_fb,
			S8_AGENTS,
			mu[:],
			nil,
			oregl.tf_ping_pong_read_vao(&sc.s8.agents_tf),
			true,
			[4]f32{0, 0, 0, 0},
		)
	} else {
		su := [1]oregl.Uniform_Binding{{name = "u_deposit", value = sc.params.s8_deposit}}
		oregl.scatter_pass_dispatch(
			ctx,
			sc.s8.scatter_add,
			sc.s8.deposit_fb,
			S8_AGENTS,
			su[:],
			nil,
			oregl.tf_ping_pong_read_vao(&sc.s8.agents_tf),
			true,
		)
	}

	if !sc.params.paused && sc.params.s8_mode == 0 {
		diff_dt :: f32(1.0 / 60.0)
		sc.s8.diffuse_accum = min(sc.s8.diffuse_accum + dt * sc.params.time_scale, diff_dt * 2.0)
		dsteps := 0
		for sc.s8.diffuse_accum >= diff_dt && dsteps < 2 {
			dfu := [4]oregl.Uniform_Binding{
				{name = "u_trail", value = oregl.ping_pong_read_texture(ctx, &sc.s8.trail_pp, 0)},
				{name = "u_deposit", value = oregl.framebuffer_color_texture(ctx, sc.s8.deposit_fb, 0)},
				{name = "u_texel", value = [2]f32{1.0 / f32(S8_GRID), 1.0 / f32(S8_GRID)}},
				{name = "u_decay", value = sc.params.s8_decay},
			}
			oregl.compute_pass_dispatch(ctx, sc.s8.pass_diffuse, oregl.ping_pong_write_fbo(&sc.s8.trail_pp), dfu[:])
			oregl.ping_pong_swap(&sc.s8.trail_pp)
			sc.s8.diffuse_accum -= diff_dt
			dsteps += 1
		}
	}

	if sc.params.s8_show_hist {
		hist_src := (sc.params.s8_mode == 0) ? oregl.ping_pong_read_texture(ctx, &sc.s8.trail_pp, 0) : oregl.framebuffer_color_texture(ctx, sc.s8.deposit_fb, 0)
		hu := [1]oregl.Uniform_Binding{{name = "u_trail", value = hist_src}}
		oregl.scatter_pass_dispatch(ctx, sc.s8.scatter_hist, sc.s8.hist_fb, 4096, hu[:], nil, nil, true)
	}

	du := [5]oregl.Uniform_Binding{
		{name = "u_trail", value = oregl.ping_pong_read_texture(ctx, &sc.s8.trail_pp, 0)},
		{name = "u_deposit", value = oregl.framebuffer_color_texture(ctx, sc.s8.deposit_fb, 0)},
		{name = "u_hist", value = oregl.framebuffer_color_texture(ctx, sc.s8.hist_fb, 0)},
		{name = "u_mode", value = sc.params.s8_mode},
		{name = "u_show_hist", value = sc.params.s8_show_hist ? i32(1) : i32(0)},
	}
	oregl.compute_pass_present(ctx, sc.s8.pass_display, du[:])
}

S9_W :: 32
S9_H :: 16
S9_TOTAL :: S9_W * S9_H

Scene9_State :: struct {
	input_fb:     oregl.Framebuffer_Handle,
	compacted_fb: oregl.Framebuffer_Handle,
	pass_gen:     oregl.Compute_Pass,
	scan:         oregl.Prefix_Scan,
	scatter_pack: oregl.Scatter_Pass,
	readback:     oregl.Async_Readback,
	pass_display: oregl.Compute_Pass,
}

S9_GEN_FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
uniform float u_time;
uniform float u_threshold;
uniform int u_pattern;
layout(location = 0) out vec4 o_data;
layout(location = 1) out vec4 o_mask;

void main() {
	ivec2 c = ivec2(gl_FragCoord.xy);
	int idx = c.y * 32 + c.x;
	vec2 p = (vec2(c) + 0.5) / vec2(32.0, 16.0);

	float v = 0.0;
	if (u_pattern == 0) {
		v = 0.5 + 0.5 * sin(p.x * 12.0 - u_time * 1.6) * cos(p.y * 6.0 + u_time * 1.1);
	} else if (u_pattern == 1) {
		float r = length((p - 0.5) * vec2(2.0, 1.0));
		v = 0.5 + 0.5 * cos(r * 18.0 - u_time * 2.4);
	} else if (u_pattern == 2) {
		v = fract(sin(dot(vec2(c), vec2(12.9898, 78.233)) + floor(u_time * 2.0) * 0.37) * 43758.5453);
	} else {
		float wave = sin(float(idx) * 0.21 + u_time * 1.8);
		v = pow(max(wave, 0.0), 2.5);
	}

	float alive = (v >= u_threshold) ? 1.0 : 0.0;
	float hue = float(idx) / 512.0;
	o_data = vec4(v, alive, hue, float(idx) / 512.0);
	o_mask = vec4(alive, 0.0, 0.0, 1.0);
}
`

S9_PACK_VERT :: `#version 300 es
uniform sampler2D u_data;
uniform sampler2D u_scan;
out vec4 v_value;

void main() {
	int idx = gl_VertexID;
	ivec2 src = ivec2(idx % 32, idx / 32);
	vec4 d = texelFetch(u_data, src, 0);
	if (d.g < 0.5) {
		gl_Position = vec4(2.0, 2.0, 0.0, 1.0);
		gl_PointSize = 1.0;
		v_value = vec4(0.0);
		return;
	}
	int dst_idx = int(texelFetch(u_scan, src, 0).r - 0.5);
	int dx = dst_idx % 32;
	int dy = dst_idx / 32;
	vec2 ndc = ((vec2(float(dx), float(dy)) + 0.5) / vec2(32.0, 16.0)) * 2.0 - 1.0;
	gl_Position = vec4(ndc, 0.0, 1.0);
	gl_PointSize = 1.0;
	v_value = vec4(d.r, 1.0, d.b, d.a);
}
`

S9_DISPLAY_FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_data;
uniform sampler2D u_scan;
uniform sampler2D u_packed;
uniform int u_zoom;
out vec4 o_color;

vec3 hue_rgb(float h) {
	return 0.55 + 0.45 * cos(6.28318 * (h + vec3(0.0, 0.33, 0.67)));
}

vec3 draw_cell_border(vec3 col, vec2 cell_uv) {
	vec2 e = min(cell_uv, 1.0 - cell_uv);
	float m = min(e.x, e.y);
	return mix(vec3(0.04, 0.05, 0.09), col, smoothstep(0.04, 0.09, m));
}

void main() {
	vec3 bg = vec3(0.03, 0.04, 0.07);
	if (u_zoom == 1) {
		vec2 p = clamp((v_uv - vec2(0.04, 0.08)) / vec2(0.92, 0.84), 0.0, 0.9999);
		if (v_uv.x < 0.04 || v_uv.x > 0.96 || v_uv.y < 0.08 || v_uv.y > 0.92) {
			o_color = vec4(bg, 1.0);
			return;
		}
		vec2 g = p * vec2(32.0, 16.0);
		ivec2 c = ivec2(g);
		vec4 pk = texelFetch(u_packed, c, 0);
		vec3 col = (pk.g > 0.5) ? hue_rgb(pk.b) * (0.45 + 0.65 * pk.r) : vec3(0.07, 0.09, 0.14);
		o_color = vec4(draw_cell_border(col, fract(g)), 1.0);
		return;
	}

	if (v_uv.x < 0.05 || v_uv.x > 0.95) {
		o_color = vec4(bg, 1.0);
		return;
	}
	float ux = (v_uv.x - 0.05) / 0.90;

	if (v_uv.y >= 0.68 && v_uv.y <= 0.94) {
		float uy = (v_uv.y - 0.68) / 0.26;
		vec2 g = vec2(ux * 32.0, uy * 16.0);
		vec4 d = texelFetch(u_data, ivec2(g), 0);
		vec3 col = (d.g > 0.5) ? hue_rgb(d.b) * (0.5 + 0.55 * d.r) : vec3(0.09, 0.11, 0.16) * (0.5 + 0.5 * d.r);
		o_color = vec4(draw_cell_border(col, fract(g)), 1.0);
		return;
	}

	if (v_uv.y >= 0.37 && v_uv.y <= 0.63) {
		float uy = (v_uv.y - 0.37) / 0.26;
		vec2 g = vec2(ux * 32.0, uy * 16.0);
		float s = texelFetch(u_scan, ivec2(g), 0).r;
		float total = max(texelFetch(u_scan, ivec2(31, 15), 0).r, 1.0);
		float norm = clamp(s / total, 0.0, 1.0);
		vec3 col = mix(vec3(0.08, 0.22, 0.55), vec3(1.0, 0.78, 0.22), norm);
		o_color = vec4(draw_cell_border(col, fract(g)), 1.0);
		return;
	}

	if (v_uv.y >= 0.06 && v_uv.y <= 0.32) {
		float uy = (v_uv.y - 0.06) / 0.26;
		vec2 g = vec2(ux * 32.0, uy * 16.0);
		vec4 pk = texelFetch(u_packed, ivec2(g), 0);
		vec3 col = (pk.g > 0.5) ? hue_rgb(pk.b) * (0.5 + 0.55 * pk.r) : vec3(0.06, 0.08, 0.12);
		o_color = vec4(draw_cell_border(col, fract(g)), 1.0);
		return;
	}

	o_color = vec4(bg, 1.0);
}
`

scene9_init :: proc(sc: ^Showcase) -> bool {
	ctx := sc.ctx
	ok: bool
	fmts := [2]oregl.Texture_Format{sc.float_fmt, sc.float_fmt}
	sc.s9.input_fb, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width         = S9_W,
		height        = S9_H,
		color_formats = fmts[:],
		color_filter  = .Nearest,
		color_wrap    = .Clamp_To_Edge,
	})
	if !ok {
		return false
	}

	sc.s9.compacted_fb, ok = oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = S9_W,
		height       = S9_H,
		color_format = sc.float_fmt,
		color_filter = .Nearest,
		color_wrap   = .Clamp_To_Edge,
	})
	if !ok {
		return false
	}

	sc.s9.pass_gen, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = S9_GEN_FRAG})
	if !ok {
		return false
	}

	sc.s9.scan, ok = oregl.prefix_scan_create(ctx, S9_W, S9_H, sc.float_fmt)
	if !ok {
		return false
	}

	sc.s9.scatter_pack, ok = oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{
		vert = S9_PACK_VERT,
		op   = .Overwrite,
	})
	if !ok {
		return false
	}

	sc.s9.readback, ok = oregl.async_readback_create(ctx, 1, 1, .RGBA32F)
	if !ok {
		return false
	}

	sc.s9.pass_display, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = S9_DISPLAY_FRAG})
	return ok
}

scene9_destroy :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	oregl.compute_pass_destroy(ctx, &sc.s9.pass_display)
	oregl.async_readback_destroy(ctx, &sc.s9.readback)
	oregl.scatter_pass_destroy(ctx, &sc.s9.scatter_pack)
	oregl.prefix_scan_destroy(ctx, &sc.s9.scan)
	oregl.compute_pass_destroy(ctx, &sc.s9.pass_gen)
	if sc.s9.compacted_fb.id != 0 { oregl.framebuffer_destroy(ctx, sc.s9.compacted_fb) }
	if sc.s9.input_fb.id != 0 { oregl.framebuffer_destroy(ctx, sc.s9.input_fb) }
	sc.s9 = {}
}

scene9_render :: proc(sc: ^Showcase) {
	ctx := sc.ctx
	gu := [3]oregl.Uniform_Binding{
		{name = "u_time", value = sc.time * sc.params.s9_anim_speed},
		{name = "u_threshold", value = sc.params.s9_threshold},
		{name = "u_pattern", value = sc.params.s9_pattern},
	}
	oregl.compute_pass_dispatch(ctx, sc.s9.pass_gen, sc.s9.input_fb, gu[:])

	mask_tex := oregl.framebuffer_color_texture(ctx, sc.s9.input_fb, 1)
	scan_tex, sok := oregl.prefix_scan_run(ctx, &sc.s9.scan, mask_tex)
	if !sok {
		return
	}

	pu := [2]oregl.Uniform_Binding{
		{name = "u_data", value = oregl.framebuffer_color_texture(ctx, sc.s9.input_fb, 0)},
		{name = "u_scan", value = scan_tex},
	}
	oregl.scatter_pass_dispatch(ctx, sc.s9.scatter_pack, sc.s9.compacted_fb, S9_TOTAL, pu[:], nil, nil, true, [4]f32{0, 0, 0, 0})

	rb_out: [4]f32
	if oregl.async_readback_poll_slice(ctx, &sc.s9.readback, rb_out[:]) {
		sc.stats.readback_a = rb_out[0]
		sc.stats.readback_b = f32(S9_TOTAL)
	}
	if oregl.async_readback_can_begin(&sc.s9.readback) {
		oregl.async_readback_begin(ctx, &sc.s9.readback, oregl.prefix_scan_result_fbo(&sc.s9.scan), 0, S9_W - 1, S9_H - 1)
	}

	du := [4]oregl.Uniform_Binding{
		{name = "u_data", value = oregl.framebuffer_color_texture(ctx, sc.s9.input_fb, 0)},
		{name = "u_scan", value = scan_tex},
		{name = "u_packed", value = oregl.framebuffer_color_texture(ctx, sc.s9.compacted_fb, 0)},
		{name = "u_zoom", value = sc.params.s9_zoom_compacted ? i32(1) : i32(0)},
	}
	oregl.compute_pass_present(ctx, sc.s9.pass_display, du[:])
}
