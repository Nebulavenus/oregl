package demo_shared

import "core:math"
import "core:slice"
import "../../oregl"

GRID_SIZE      :: 128
PARTICLE_COUNT :: 512

Particle :: struct {
	pos: [2]f32,
	vel: [2]f32,
}

Frame_UBO :: struct #align(16) {
	time:       f32,
	aspect:     f32,
	attractor:  [2]f32,
}

SIM_FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_state;
uniform vec2 u_texel;
uniform float u_dt;
out vec4 o_out;

void main() {
	vec2 ab = texture(u_state, v_uv).rg;
	vec2 lap =
		texture(u_state, v_uv + vec2(u_texel.x, 0.0)).rg +
		texture(u_state, v_uv - vec2(u_texel.x, 0.0)).rg +
		texture(u_state, v_uv + vec2(0.0, u_texel.y)).rg +
		texture(u_state, v_uv - vec2(0.0, u_texel.y)).rg -
		4.0 * ab;

	float a = ab.r;
	float b = ab.g;
	float abb = a * b * b;
	float feed = 0.037;
	float kill = 0.060;
	float da = 0.21;
	float db = 0.105;

	float na = clamp(a + (da * lap.r - abb + feed * (1.0 - a)) * u_dt, 0.0, 1.0);
	float nb = clamp(b + (db * lap.g + abb - (kill + feed) * b) * u_dt, 0.0, 1.0);
	o_out = vec4(na, nb, 0.0, 1.0);
}
`

DISPLAY_FRAG :: `#version 300 es
precision highp float;
in vec2 v_uv;
uniform sampler2D u_field;
out vec4 o_color;

void main() {
	vec2 ab = texture(u_field, v_uv).rg;
	float v = clamp(ab.g * 2.4, 0.0, 1.0);
	vec3 bg = vec3(0.04, 0.06, 0.11);
	vec3 mid = vec3(0.10, 0.48, 0.72);
	vec3 hi = vec3(0.96, 0.85, 0.45);
	vec3 col = mix(bg, mid, smoothstep(0.05, 0.55, v));
	col = mix(col, hi, smoothstep(0.55, 0.95, v));
	o_color = vec4(col, 1.0);
}
`

PARTICLE_TF_VERT :: `#version 300 es
in vec2 a_pos;
in vec2 a_vel;
layout(std140) uniform FrameParams {
	float u_time;
	float u_aspect;
	vec2 u_attractor;
};
uniform float u_dt;
out vec2 v_pos;
out vec2 v_vel;

void main() {
	vec2 to_attr = u_attractor - a_pos;
	float dist2 = dot(to_attr, to_attr) + 0.08;
	vec2 swirl = vec2(-to_attr.y, to_attr.x) * 0.35;
	vec2 acc = (to_attr * 0.9 + swirl) / dist2;
	vec2 vel = (a_vel + acc * u_dt) * 0.992;
	vec2 pos = a_pos + vel * u_dt;
	if (pos.x < -1.0 || pos.x > 1.0) {
		vel.x = -vel.x * 0.8;
		pos.x = clamp(pos.x, -1.0, 1.0);
	}
	if (pos.y < -1.0 || pos.y > 1.0) {
		vel.y = -vel.y * 0.8;
		pos.y = clamp(pos.y, -1.0, 1.0);
	}
	v_pos = pos;
	v_vel = vel;
}
`

PARTICLE_DRAW_VERT :: `#version 300 es
layout(location = 0) in vec2 a_quad;
layout(location = 1) in vec2 a_inst_pos;
layout(location = 2) in vec2 a_inst_vel;
layout(std140) uniform FrameParams {
	float u_time;
	float u_aspect;
	vec2 u_attractor;
};
out vec2 v_local;
out float v_speed;

void main() {
	v_local = a_quad;
	v_speed = length(a_inst_vel);
	vec2 offset = a_quad * 0.016;
	offset.x /= max(u_aspect, 0.1);
	gl_Position = vec4(a_inst_pos + offset, 0.0, 1.0);
}
`

PARTICLE_DRAW_FRAG :: `#version 300 es
precision highp float;
in vec2 v_local;
in float v_speed;
out vec4 o_color;

void main() {
	float r2 = dot(v_local, v_local);
	if (r2 > 1.0) {
		discard;
	}
	float glow = pow(1.0 - r2, 2.0);
	vec3 col = mix(vec3(0.3, 0.85, 1.0), vec3(1.0, 0.5, 0.25), clamp(v_speed * 0.6, 0.0, 1.0));
	o_color = vec4(col * glow, glow * 0.85);
}
`

TEST_ADD_FRAG :: `#version 300 es
precision highp float;
uniform sampler2D u_state;
uniform float u_delta;
out vec4 o_out;

void main() {
	vec4 prev = texelFetch(u_state, ivec2(gl_FragCoord.xy), 0);
	o_out = prev + vec4(u_delta, u_delta * 2.0, 0.0, 0.0);
}
`

Demo :: struct {
	ctx:             ^oregl.Context,
	field:           oregl.Ping_Pong,
	sim_pass:        oregl.Compute_Pass,
	display_cmd:     oregl.Command_Handle,
	particles:       oregl.TF_Ping_Pong,
	quad_buf:        oregl.Buffer_Handle,
	frame_ubo:       oregl.Buffer_Handle,
	particle_scope:  oregl.Command_Handle,
	particle_cmd:    oregl.Command_Handle,
	particle_vaos:   [2]oregl.VAO_Handle,
	time:            f32,
	use_float_field: bool,
}

demo_init :: proc(ctx: ^oregl.Context) -> (Demo, bool) {
	d := Demo{
		ctx             = ctx,
		use_float_field = ctx.limits.color_buffer_float,
	}

	field_fmt := d.use_float_field ? oregl.Texture_Format.RGBA32F : oregl.Texture_Format.RGBA8
	field_filter := (d.use_float_field && !ctx.limits.texture_float_linear) ? oregl.Filter_Mode.Nearest : oregl.Filter_Mode.Linear

	ok: bool
	d.field, ok = oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width  = GRID_SIZE,
		height = GRID_SIZE,
		format = field_fmt,
		filter = field_filter,
		wrap   = .Repeat,
	})
	if !ok {
		return {}, false
	}

	if d.use_float_field {
		init_f32 := make([][4]f32, GRID_SIZE * GRID_SIZE, ctx.allocator)
		defer delete(init_f32, ctx.allocator)
		for y in 0 ..< GRID_SIZE {
			for x in 0 ..< GRID_SIZE {
				dx := f32(x - GRID_SIZE / 2)
				dy := f32(y - GRID_SIZE / 2)
				dist := math.sqrt(dx * dx + dy * dy)
				b_val: f32 = 0.0
				if dist < 10.0 || (abs(dx - 24.0) < 5.0 && abs(dy + 18.0) < 5.0) || (abs(dx + 22.0) < 5.0 && abs(dy - 20.0) < 5.0) {
					b_val = 1.0
				}
				init_f32[y * GRID_SIZE + x] = {1.0, b_val, 0.0, 1.0}
			}
		}
		oregl.ping_pong_upload_slice(ctx, &d.field, init_f32)
	} else {
		init_u8 := make([][4]u8, GRID_SIZE * GRID_SIZE, ctx.allocator)
		defer delete(init_u8, ctx.allocator)
		for y in 0 ..< GRID_SIZE {
			for x in 0 ..< GRID_SIZE {
				dx := f32(x - GRID_SIZE / 2)
				dy := f32(y - GRID_SIZE / 2)
				dist := math.sqrt(dx * dx + dy * dy)
				b_val: u8 = dist < 10.0 ? 255 : 0
				init_u8[y * GRID_SIZE + x] = {255, b_val, 0, 255}
			}
		}
		oregl.ping_pong_upload_slice(ctx, &d.field, init_u8)
	}

	d.sim_pass, ok = oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag = SIM_FRAG,
	})
	if !ok {
		demo_destroy(&d)
		return {}, false
	}

	d.display_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert      = oregl.GPGPU_FULLSCREEN_VERT,
		frag      = DISPLAY_FRAG,
		primitive = .Triangles,
		count     = 3,
		state = oregl.State_Overrides{
			depth = oregl.Depth_State{enable = false, mask = false, func = .Always, range_near = 0, range_far = 1},
		},
	})
	if !ok {
		demo_destroy(&d)
		return {}, false
	}

	init_particles := make([]Particle, PARTICLE_COUNT, ctx.allocator)
	defer delete(init_particles, ctx.allocator)
	for i in 0 ..< PARTICLE_COUNT {
		angle := f32(i) * (2.0 * math.PI / f32(PARTICLE_COUNT))
		radius := 0.25 + 0.55 * f32((i * 73) % 100) / 100.0
		init_particles[i] = Particle{
			pos = {math.cos(angle) * radius, math.sin(angle) * radius},
			vel = {-math.sin(angle) * 0.25, math.cos(angle) * 0.25},
		}
	}

	varyings := [2]string{"v_pos", "v_vel"}
	tf_attrs := [2]oregl.Attribute_Desc{
		{name = "a_pos", size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, pos)},
		{name = "a_vel", size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, vel)},
	}
	d.particles, ok = oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert           = PARTICLE_TF_VERT,
		varyings       = varyings[:],
		attributes     = tf_attrs[:],
		element_count  = PARTICLE_COUNT,
		element_stride = size_of(Particle),
		initial_data   = slice.to_bytes(init_particles),
		mode           = .Interleaved,
	})
	if !ok {
		demo_destroy(&d)
		return {}, false
	}

	quad_verts := [6][2]f32{
		{-1, -1}, {1, -1}, {1, 1},
		{-1, -1}, {1, 1}, {-1, 1},
	}
	d.quad_buf, ok = oregl.buffer_create_slice(ctx, quad_verts[:], .Array, .Static_Draw)
	if !ok {
		demo_destroy(&d)
		return {}, false
	}

	ubo_init := Frame_UBO{time = 0, aspect = 1.0, attractor = {0, 0}}
	d.frame_ubo, ok = oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target = .Uniform,
		usage  = .Dynamic_Draw,
		data   = slice.bytes_from_ptr(&ubo_init, size_of(Frame_UBO)),
	})
	if !ok {
		demo_destroy(&d)
		return {}, false
	}

	for i in 0 ..< 2 {
		inst_attrs := [3]oregl.Attribute_Desc{
			{location = 0, buffer = d.quad_buf, size = 2, type = .F32, stride = size_of([2]f32), offset = 0, divisor = 0},
			{location = 1, buffer = d.particles.buffers[i], size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, pos), divisor = 1},
			{location = 2, buffer = d.particles.buffers[i], size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, vel), divisor = 1},
		}
		d.particle_vaos[i], ok = oregl.vao_create(ctx, oregl.VAO_Desc{
			attributes = inst_attrs[:],
			primitive  = .Triangles,
			count      = 6,
			instances  = PARTICLE_COUNT,
		})
		if !ok {
			demo_destroy(&d)
			return {}, false
		}
	}

	ubos := [1]oregl.UBO_Binding{
		{block_name = "FrameParams", buffer = d.frame_ubo},
	}
	d.particle_scope, ok = oregl.command_create(ctx, oregl.Command_Desc{
		ubos = ubos[:],
		state = oregl.State_Overrides{
			depth = oregl.Depth_State{enable = false, mask = false, func = .Always, range_near = 0, range_far = 1},
			blend = oregl.Blend_State{
				enable    = true,
				src_rgb   = .Src_Alpha,
				dst_rgb   = .One,
				src_alpha = .One,
				dst_alpha = .One,
				eq_rgb    = .Add,
				eq_alpha  = .Add,
			},
		},
	})
	if !ok {
		demo_destroy(&d)
		return {}, false
	}

	d.particle_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert = PARTICLE_DRAW_VERT,
		frag = PARTICLE_DRAW_FRAG,
	})
	if !ok {
		demo_destroy(&d)
		return {}, false
	}

	return d, true
}

demo_step :: proc(d: ^Demo, dt: f32) {
	clamped_dt := clamp(dt, 0.001, 0.05)
	d.time += clamped_dt
	oregl.begin_frame(d.ctx, f64(clamped_dt))

	ubo_data := Frame_UBO{
		time      = d.time,
		aspect    = f32(d.ctx.width) / f32(max(d.ctx.height, 1)),
		attractor = {math.cos(d.time * 0.9) * 0.45, math.sin(d.time * 1.3) * 0.45},
	}
	oregl.buffer_subdata(d.ctx, d.frame_ubo, slice.bytes_from_ptr(&ubo_data, size_of(Frame_UBO)))

	sim_uniforms := [2]oregl.Uniform_Binding{
		{name = "u_texel", value = [2]f32{1.0 / f32(GRID_SIZE), 1.0 / f32(GRID_SIZE)}},
		{name = "u_dt", value = f32(1.0)},
	}
	for _ in 0 ..< 4 {
		oregl.compute_pass_step(d.ctx, d.sim_pass, &d.field, "u_state", sim_uniforms[:])
	}

	tf_uniforms := [1]oregl.Uniform_Binding{
		{name = "u_dt", value = clamped_dt},
	}
	tf_ubos := [1]oregl.UBO_Binding{
		{block_name = "FrameParams", buffer = d.frame_ubo},
	}
	oregl.tf_ping_pong_step(d.ctx, &d.particles, tf_uniforms[:], tf_ubos[:])

	oregl.clear(d.ctx, oregl.Clear_Options{
		color = [4]f32{0.02, 0.03, 0.06, 1.0},
	})

	display_uniforms := [1]oregl.Uniform_Binding{
		{name = "u_field", value = oregl.ping_pong_read_texture(d.ctx, &d.field, 0)},
	}
	display_args := oregl.Draw_Args{
		uniforms = display_uniforms[:],
	}
	oregl.draw(d.ctx, d.display_cmd, &display_args)

	if oregl.scope_begin(d.ctx, d.particle_scope) {
		defer oregl.scope_end(d.ctx)
		p_args := oregl.Draw_Args{
			vao = d.particle_vaos[d.particles.current],
		}
		oregl.draw(d.ctx, d.particle_cmd, &p_args)
	}
}

demo_destroy :: proc(d: ^Demo) {
	if d == nil || d.ctx == nil {
		return
	}
	oregl.command_destroy(d.ctx, d.particle_cmd)
	oregl.command_destroy(d.ctx, d.particle_scope)
	for i in 0 ..< 2 {
		oregl.vao_destroy(d.ctx, d.particle_vaos[i])
	}
	oregl.buffer_destroy(d.ctx, d.frame_ubo)
	oregl.buffer_destroy(d.ctx, d.quad_buf)
	oregl.tf_ping_pong_destroy(d.ctx, &d.particles)
	oregl.command_destroy(d.ctx, d.display_cmd)
	oregl.compute_pass_destroy(d.ctx, &d.sim_pass)
	oregl.ping_pong_destroy(d.ctx, &d.field)
	d^ = {}
}

demo_run_self_test :: proc(ctx: ^oregl.Context) -> (passed: bool, reduced_sum: f32, gl_err: u32) {
	if !ctx.limits.color_buffer_float {
		gl_err = u32(oregl.get_error(ctx))
		return gl_err == 0, 0, gl_err
	}

	pp, ok1 := oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width  = 4,
		height = 4,
		format = .RGBA32F,
		filter = .Nearest,
		wrap   = .Clamp_To_Edge,
	})
	if !ok1 {
		return false, 0, u32(oregl.get_error(ctx))
	}
	defer oregl.ping_pong_destroy(ctx, &pp)

	init_data: [16][4]f32
	for i in 0 ..< 16 {
		init_data[i] = {1.0, 2.0, 0.0, 1.0}
	}
	oregl.ping_pong_upload_slice(ctx, &pp, init_data[:])

	add_pass, ok2 := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag = TEST_ADD_FRAG,
	})
	if !ok2 {
		return false, 0, u32(oregl.get_error(ctx))
	}
	defer oregl.compute_pass_destroy(ctx, &add_pass)

	u := [1]oregl.Uniform_Binding{{name = "u_delta", value = f32(0.5)}}
	for _ in 0 ..< 4 {
		oregl.compute_pass_step(ctx, add_pass, &pp, "u_state", u[:])
	}

	red, ok3 := oregl.reduction_create(ctx, 4, 4, .Sum, .RGBA32F)
	if !ok3 {
		return false, 0, u32(oregl.get_error(ctx))
	}
	defer oregl.reduction_destroy(ctx, &red)

	sum_vec, ok4 := oregl.reduction_run(ctx, &red, oregl.ping_pong_read_texture(ctx, &pp, 0))

	pbo_ok := false
	if arb, arb_ok := oregl.async_readback_create(ctx, 1, 1, .RGBA32F); arb_ok {
		defer oregl.async_readback_destroy(ctx, &arb)
		last_fb := red.levels[len(red.levels) - 1]
		if oregl.async_readback_begin(ctx, &arb, last_fb) {
			f := oregl.fence_create(ctx)
			_ = oregl.fence_wait(ctx, f)
			oregl.fence_destroy(ctx, f)
			pbo_vec: [4]f32
			if oregl.async_readback_poll(ctx, &arb, slice.to_bytes(pbo_vec[:])) || oregl.async_readback_read(ctx, &arb, slice.to_bytes(pbo_vec[:])) {
				pbo_ok = abs(pbo_vec[0] - sum_vec[0]) < 0.01 && abs(pbo_vec[1] - sum_vec[1]) < 0.01
			}
		}
	}

	r32f_pbo_ok := false
	if rfb, rfb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 1, height = 1, color_format = .R32F}); rfb_ok {
		defer oregl.framebuffer_destroy(ctx, rfb)
		oregl.clear_color_attachment_f32(ctx, rfb, 0, [4]f32{7.5, 0, 0, 1})
		if rarb, rarb_ok := oregl.async_readback_create(ctx, 1, 1, .R32F); rarb_ok {
			defer oregl.async_readback_destroy(ctx, &rarb)
			if oregl.async_readback_begin(ctx, &rarb, rfb) {
				r_val: [1]f32
				if oregl.async_readback_read(ctx, &rarb, slice.to_bytes(r_val[:])) {
					r32f_pbo_ok = abs(r_val[0] - 7.5) < 0.01
				}
			}
		}
	}
	pbo_ok = pbo_ok && r32f_pbo_ok

	unpack_ok := false
	unpack_seed := [1][4]f32{{6.25, 0.0, 0.0, 1.0}}
	if upbo, upok := oregl.buffer_create_slice(ctx, unpack_seed[:], .Pixel_Unpack, .Static_Draw); upok {
		defer oregl.buffer_destroy(ctx, upbo)
		if utex, utok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 1, height = 1, format = .RGBA32F, min_filter = .Nearest, mag_filter = .Nearest}); utok {
			defer oregl.texture_destroy(ctx, utex)
			if oregl.texture_subimage_from_buffer(ctx, utex, upbo, 0, 0, 0, 1, 1) {
				if ufb, ufb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 1, height = 1, colors = {{texture = utex}}}); ufb_ok {
					defer oregl.framebuffer_destroy(ctx, ufb)
					u_read: [4]f32
					if oregl.read_pixels(ctx, oregl.Read_Options{width = 1, height = 1, framebuffer = ufb, format = .RGBA32F}, slice.to_bytes(u_read[:])) {
						unpack_ok = abs(u_read[0] - 6.25) < 0.01
					}
				}
			}
		}
	}

	query_ok := false
	if q, qok := oregl.query_create(ctx, .Any_Samples_Passed); qok {
		defer oregl.query_destroy(ctx, q)
		if oregl.query_begin(ctx, q) {
			_ = oregl.compute_pass_step(ctx, add_pass, &pp, "u_state", u[:])
			_ = oregl.query_end(ctx, q)
			if !ctx.limits.is_webgl2 {
				ctx.backend.finish(&ctx.backend)
				avail := oregl.query_result_available(ctx, q)
				res_val, rok := oregl.query_result(ctx, q)
				query_ok = avail && rok && res_val > 0
			} else {
				_ = oregl.query_result_available(ctx, q)
				query_ok = oregl.get_error(ctx) == oregl.GL_NO_ERROR
			}
		}
	}

	sync_ok := false
	f_check := oregl.fence_create(ctx)
	if f_check != 0 {
		if !ctx.limits.is_webgl2 {
			ctx.backend.finish(&ctx.backend)
			sync_ok = oregl.fence_is_signaled(ctx, f_check)
		} else {
			_ = oregl.fence_is_signaled(ctx, f_check)
			sync_ok = oregl.get_error(ctx) == oregl.GL_NO_ERROR
		}
		oregl.fence_destroy(ctx, f_check)
	}

	sampler_ok := false
	if stex, stok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = 2,
		height     = 1,
		format     = .RGBA8,
		min_filter = .Nearest,
		mag_filter = .Nearest,
		wrap_s     = .Clamp_To_Edge,
		wrap_t     = .Clamp_To_Edge,
	}); stok {
		defer oregl.texture_destroy(ctx, stex)
		spix := [2][4]u8{{255, 0, 0, 255}, {0, 255, 0, 255}}
		if oregl.texture_subimage(ctx, stex, slice.to_bytes(spix[:])) {
			s_near, snok := oregl.sampler_create(ctx, oregl.Sampler_Desc{min_filter = .Nearest, mag_filter = .Nearest, wrap_s = .Clamp_To_Edge, wrap_t = .Clamp_To_Edge})
			s_lin, slok := oregl.sampler_create(ctx, oregl.Sampler_Desc{min_filter = .Linear, mag_filter = .Linear, wrap_s = .Clamp_To_Edge, wrap_t = .Clamp_To_Edge})
			if snok && slok {
				defer oregl.sampler_destroy(ctx, s_near)
				defer oregl.sampler_destroy(ctx, s_lin)
				if sfb, sfbok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 1, height = 1, color_format = .RGBA8}); sfbok {
					defer oregl.framebuffer_destroy(ctx, sfb)
					s_frag := `#version 300 es
precision highp float;
uniform sampler2D u_near;
uniform sampler2D u_lin;
out vec4 o_color;
void main() {
	vec4 n = texture(u_near, vec2(0.5, 0.5));
	vec4 l = texture(u_lin, vec2(0.5, 0.5));
	o_color = vec4(n.r, n.g, l.r, l.g);
}
`
					if scmd, scok := oregl.command_create(ctx, oregl.Command_Desc{
						vert  = oregl.GPGPU_FULLSCREEN_VERT,
						frag  = s_frag,
						count = 3,
						state = oregl.State_Overrides{framebuffer = sfb, depth = oregl.depth_state(enable = false, mask = false)},
					}); scok {
						defer oregl.command_destroy(ctx, scmd)
						su := [2]oregl.Uniform_Binding{
							{name = "u_near", value = stex, sampler = s_near},
							{name = "u_lin", value = stex, sampler = s_lin},
						}
						sargs := oregl.Draw_Args{uniforms = su[:]}
						if oregl.draw(ctx, scmd, &sargs) {
							out_px: [4]u8
							if oregl.read_pixels(ctx, oregl.Read_Options{width = 1, height = 1, framebuffer = sfb, format = .RGBA8}, out_px[:]) {
								n_sharp := (out_px[0] == 255 && out_px[1] == 0) || (out_px[0] == 0 && out_px[1] == 255)
								l_blend := out_px[2] >= 120 && out_px[2] <= 136 && out_px[3] >= 120 && out_px[3] <= 136
								sampler_ok = n_sharp && l_blend
							}
						}
					}
				}
			}
		}
	}

	ext_feat_ok := false
	if ctx.limits.max_viewport_dims[0] > 0 && !oregl.has_extension(ctx, "GL_FAKE_NONEXISTENT_EXT") {
		if afb, afbok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 2, height = 2, color_format = .RGBA8}); afbok {
			defer oregl.framebuffer_destroy(ctx, afb)
			oregl.clear(ctx, oregl.Clear_Options{color = [4]f32{0.0, 1.0, 0.0, 1.0}, framebuffer = afb})
			if atex, atok := oregl.texture_create(ctx, oregl.Texture_Desc{
				target     = .Tex_2D_Array,
				width      = 2,
				height     = 2,
				depth      = 2,
				format     = .RGBA8,
				min_filter = .Nearest,
				mag_filter = .Nearest,
			}); atok {
				defer oregl.texture_destroy(ctx, atex)
				if oregl.texture_copy_from_framebuffer(ctx, atex, afb, 0, 0, 2, 2, 0, 0, 0, 0, 1) {
					if oregl.framebuffer_update(ctx, afb, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .RGBA8}) {
						afw, afh := oregl.framebuffer_size(ctx, afb)
						a_frag := `#version 300 es
precision highp float;
precision highp sampler2DArray;
uniform sampler2DArray u_arr;
uniform uvec2 u_u2a[2];
uniform mat2 u_m2a[2];
out vec4 o_color;
void main() {
	vec4 s = texture(u_arr, vec3(0.5, 0.5, 1.0));
	float u_ok = (u_u2a[0].x == 1u && u_u2a[1].x == 3u && u_u2a[1].y == 4u) ? 1.0 : 0.0;
	vec2 mv = u_m2a[1] * vec2(0.5, 0.0);
	float m_ok = abs(mv.x - 1.0) < 0.01 ? 1.0 : 0.0;
	o_color = vec4(u_ok, s.g, m_ok, 1.0);
}
`
						if afw == 4 && afh == 4 {
							if acmd, acok := oregl.command_create(ctx, oregl.Command_Desc{
								vert  = oregl.GPGPU_FULLSCREEN_VERT,
								frag  = a_frag,
								count = 3,
								state = oregl.State_Overrides{framebuffer = afb, depth = oregl.depth_state(enable = false, mask = false)},
							}); acok {
								defer oregl.command_destroy(ctx, acmd)
								du2 := [2][2]u32{{1, 2}, {3, 4}}
								dm2 := [2]matrix[2, 2]f32{
									matrix[2, 2]f32{1, 0, 0, 1},
									matrix[2, 2]f32{2, 0, 0, 2},
								}
								au := [3]oregl.Uniform_Binding{
									{name = "u_arr", value = atex},
									{name = "u_u2a", value = du2[:]},
									{name = "u_m2a", value = dm2[:]},
								}
								aargs := oregl.Draw_Args{uniforms = au[:]}
								if oregl.draw(ctx, acmd, &aargs) {
									apx: [4 * 4 * 4]u8
									if oregl.read_pixels(ctx, oregl.Read_Options{width = 4, height = 4, framebuffer = afb, format = .RGBA8}, apx[:]) {
										ext_feat_ok = apx[0] == 255 && apx[1] == 255 && apx[2] == 255 && apx[3] == 255
									}
								}
							}
						}
					}
				}
			}
		}
	}

	gl_err = u32(oregl.get_error(ctx))
	reduced_sum = sum_vec[0]
	expected_r := f32(16) * (1.0 + 4.0 * 0.5)
	expected_g := f32(16) * (2.0 + 4.0 * 1.0)
	ok_r := abs(sum_vec[0] - expected_r) < 0.01
	ok_g := abs(sum_vec[1] - expected_g) < 0.01
	return ok4 && pbo_ok && unpack_ok && query_ok && sync_ok && sampler_ok && ext_feat_ok && ok_r && ok_g && gl_err == 0, reduced_sum, gl_err
}
