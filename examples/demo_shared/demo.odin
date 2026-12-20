package demo_shared

import "core:fmt"
import "core:math"
import "core:strings"
import "../../oregl"

GRID_SIZE      :: 128
PARTICLE_COUNT :: 512

Particle :: struct {
	pos: [2]f32,
	vel: [2]f32,
}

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
	watcher:         oregl.Shader_Watcher,
	watcher_ready:   bool,
	time:            f32,
	rd_accum:        f32,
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
		frag = SHDC_FRAG_SIM,
	})
	if !ok {
		demo_destroy(&d)
		return {}, false
	}

	d.display_cmd, ok = oregl.command_create(ctx, oregl.Command_Desc{
		vert      = oregl.GPGPU_FULLSCREEN_VERT,
		frag      = SHDC_FRAG_DISPLAY,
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

	varyings := TF_PARTICLE_TF_VARYINGS
	tf_attrs := [2]oregl.Attribute_Desc{
		{name = "a_pos", size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, pos)},
		{name = "a_vel", size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, vel)},
	}
	d.particles, ok = oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert           = SHDC_VERT_PARTICLE_TF,
		varyings       = varyings[:],
		attributes     = tf_attrs[:],
		element_count  = PARTICLE_COUNT,
		element_stride = size_of(Particle),
		mode           = .Interleaved,
		label          = "demo_particles_tf",
	})
	if !ok {
		demo_destroy(&d)
		return {}, false
	}
	_ = oregl.tf_ping_pong_upload_slice(ctx, &d.particles, init_particles)

	quad_verts := [6][2]f32{
		{-1, -1}, {1, -1}, {1, 1},
		{-1, -1}, {1, 1}, {-1, 1},
	}
	d.quad_buf, ok = oregl.buffer_create_slice(ctx, quad_verts[:], .Array, .Static_Draw)
	if !ok {
		demo_destroy(&d)
		return {}, false
	}

	ubo_init := FrameParams_UBO{u_time = 0, u_aspect = 1.0, u_attractor = {0, 0}}
	d.frame_ubo, ok = oregl.buffer_create_value(ctx, &ubo_init, .Uniform, .Dynamic_Draw, label = "demo_frame_ubo")
	if !ok {
		demo_destroy(&d)
		return {}, false
	}

	for i in 0 ..< 2 {
		inst_attrs := [3]oregl.Attribute_Desc{
			{location = ATTR_PARTICLE_DRAW_A_QUAD, buffer = d.quad_buf, size = 2, type = .F32, stride = size_of([2]f32), offset = 0, divisor = 0},
			{location = ATTR_PARTICLE_DRAW_A_INST_POS, buffer = d.particles.buffers[i], size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, pos), divisor = 1},
			{location = ATTR_PARTICLE_DRAW_A_INST_VEL, buffer = d.particles.buffers[i], size = 2, type = .F32, stride = size_of(Particle), offset = offset_of(Particle, vel), divisor = 1},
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
		{block_name = UB_FRAME_PARAMS, buffer = d.frame_ubo},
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
		vert  = SHDC_VERT_PARTICLE_DRAW,
		frag  = SHDC_FRAG_PARTICLE_DRAW,
		label = "demo_particles",
	})
	if !ok {
		demo_destroy(&d)
		return {}, false
	}

	return d, true
}

@(private="file")
demo_on_shader_reload :: proc(ev: oregl.Shader_Reload_Event, user_data: rawptr) {
	if !ev.ok {
		fmt.eprintfln("[demo] shader reload failed (%v %s %s): %s", ev.kind, ev.label, ev.path, ev.error)
	}
}

demo_step :: proc(d: ^Demo, dt: f32) {
	clamped_dt := clamp(dt, f32(0.0), f32(0.1))
	if !d.watcher_ready {
		d.watcher = oregl.shader_watcher_init(d.ctx, 0.25)
		oregl.shader_watcher_set_base_dir(&d.watcher, SHDC_SHADER_DIR)
		oregl.shader_watcher_set_callback(&d.watcher, demo_on_shader_reload)
		_ = oregl.shader_watcher_watch_batch(&d.watcher, {
			shdc_watch_sim(d.sim_pass),
			shdc_watch_display(d.display_cmd),
			shdc_watch_particle_draw(d.particle_cmd),
			shdc_watch_particle_tf(&d.particles),
		})
		d.watcher_ready = true
	}
	_, _ = oregl.shader_watcher_poll(&d.watcher, f64(clamped_dt))
	d.time += clamped_dt
	oregl.begin_frame(d.ctx, f64(clamped_dt))

	ubo_data := FrameParams_UBO{
		u_time      = d.time,
		u_aspect    = f32(d.ctx.width) / f32(max(d.ctx.height, 1)),
		u_attractor = {math.cos(d.time * 0.9) * 0.45, math.sin(d.time * 1.3) * 0.45},
	}
	oregl.buffer_subdata_value(d.ctx, d.frame_ubo, &ubo_data)

	sim_uniforms := sim_bindings({
		u_texel = [2]f32{1.0 / f32(GRID_SIZE), 1.0 / f32(GRID_SIZE)},
		u_dt    = f32(1.0),
	})
	rd_step_dt :: f32(1.0 / 240.0)
	d.rd_accum = min(d.rd_accum + clamped_dt, rd_step_dt * 8.0)
	rd_steps := 0
	for d.rd_accum >= rd_step_dt && rd_steps < 8 {
		oregl.compute_pass_step(d.ctx, d.sim_pass, &d.field, U_SIM_U_STATE, sim_uniforms[:])
		d.rd_accum -= rd_step_dt
		rd_steps += 1
	}

	tf_uniforms := particle_tf_bindings({u_dt = clamped_dt})
	tf_ubos := [1]oregl.UBO_Binding{
		{block_name = UB_FRAME_PARAMS, buffer = d.frame_ubo},
	}
	oregl.tf_ping_pong_step(d.ctx, &d.particles, tf_uniforms[:], tf_ubos[:])

	oregl.clear(d.ctx, oregl.Clear_Options{
		color = [4]f32{0.02, 0.03, 0.06, 1.0},
	})

	disp_u := display_bindings({u_field = {source = oregl.ping_pong_read_texture(d.ctx, &d.field, 0)}})
	oregl.draw(d.ctx, d.display_cmd, {uniforms = disp_u[:]})

	if oregl.scope_begin(d.ctx, d.particle_scope) {
		defer oregl.scope_end(d.ctx)
		oregl.draw(d.ctx, d.particle_cmd, {vao = d.particle_vaos[d.particles.current]})
	}
}

demo_destroy :: proc(d: ^Demo) {
	if d == nil || d.ctx == nil {
		return
	}
	oregl.shader_watcher_destroy(&d.watcher)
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

@(private="file")
demo_silent_debug_cb :: proc(ctx: ^oregl.Context, severity: oregl.Debug_Severity, category: oregl.Debug_Category, msg: string, user_data: rawptr) {}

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
		frag = SHDC_FRAG_TEST_ADD,
	})
	if !ok2 {
		return false, 0, u32(oregl.get_error(ctx))
	}
	defer oregl.compute_pass_destroy(ctx, &add_pass)

	u := test_add_bindings({u_delta = f32(0.5)})
	for _ in 0 ..< 4 {
		oregl.compute_pass_step(ctx, add_pass, &pp, U_TEST_ADD_U_STATE, u[:])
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
			if oregl.async_readback_poll_slice(ctx, &arb, pbo_vec[:]) || oregl.async_readback_read_slice(ctx, &arb, pbo_vec[:]) {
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
				if oregl.async_readback_read_slice(ctx, &rarb, r_val[:]) {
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
					if oregl.read_pixels_slice(ctx, oregl.Read_Options{width = 1, height = 1, framebuffer = ufb, format = .RGBA32F}, u_read[:]) {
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
		if oregl.texture_subimage_slice(ctx, stex, spix[:]) {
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
						if oregl.draw_u(
							ctx,
							scmd,
							{name = "u_near", value = stex, sampler = s_near},
							{name = "u_lin", value = stex, sampler = s_lin},
						) {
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
								if oregl.draw_u(
									ctx,
									acmd,
									{name = "u_arr", value = atex},
									{name = "u_u2a", value = du2[:]},
									{name = "u_m2a", value = dm2[:]},
								) {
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

	shader_qol_ok := false
	{
		qol_err_ok := false
		if oregl.shader_register_include(ctx, "demo_qol_err.glsl", "vec4 qol_fn() {\n    float v = 1.0;\n    return demo_bad_ident;\n}\n") {
			defer oregl.shader_unregister_include(ctx, "demo_qol_err.glsl")
			prev_cb := ctx.debug_callback
			prev_ud := ctx.debug_user_data
			oregl.set_debug_callback(ctx, demo_silent_debug_cb, nil)
			bad_frag := "#version 300 es\nprecision highp float;\n#include \"demo_qol_err.glsl\"\nout vec4 o;\nvoid main() { o = qol_fn(); }\n"
			_, fail_ok := oregl.command_create(ctx, oregl.Command_Desc{
				vert  = oregl.GPGPU_FULLSCREEN_VERT,
				frag  = bad_frag,
				count = 3,
				label = "demo_qol_err",
			})
			qol_err_ok = !fail_ok &&
				strings.contains(ctx.last_error, "[demo_qol_err]") &&
				strings.contains(ctx.last_error, "demo_qol_err.glsl:3") &&
				strings.contains(ctx.last_error, "demo_bad_ident")
			oregl.set_debug_callback(ctx, prev_cb, prev_ud)
			oregl.clear_error(ctx)
		}

		qol_gd_ok := false
		if qfb, qfbok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 2, height = 2, color_format = .RGBA8}); qfbok {
			defer oregl.framebuffer_destroy(ctx, qfb)
			gd_frag := "#version 300 es\nprecision highp float;\nout vec4 o;\nvoid main() {\n#ifdef DEMO_QOL_BLUE\n    o = vec4(0.0, 0.0, 1.0, 1.0);\n#else\n    o = vec4(1.0, 0.0, 0.0, 1.0);\n#endif\n}\n"
			if gcp, gcpok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = gd_frag, label = "demo_qol_gd"}); gcpok {
				defer oregl.compute_pass_destroy(ctx, &gcp)
				p0, p1: [4]u8
				if oregl.compute_pass_dispatch(ctx, gcp, qfb) &&
				   oregl.read_pixels_slice(ctx, oregl.Read_Options{width = 1, height = 1, framebuffer = qfb, format = .RGBA8}, p0[:]) {
					if oregl.shader_set_global_define(ctx, "DEMO_QOL_BLUE", "1") {
						r_cnt, f_cnt := oregl.shader_reload_all_programs(ctx)
						if r_cnt >= 1 && f_cnt == 0 &&
						   oregl.compute_pass_dispatch(ctx, gcp, qfb) &&
						   oregl.read_pixels_slice(ctx, oregl.Read_Options{width = 1, height = 1, framebuffer = qfb, format = .RGBA8}, p1[:]) {
							qol_gd_ok = p0[0] > 240 && p0[2] < 15 && p1[2] > 240 && p1[0] < 15
						}
						_ = oregl.shader_unset_global_define(ctx, "DEMO_QOL_BLUE")
						_, _ = oregl.shader_reload_all_programs(ctx)
					}
				}
			}
		}

		shader_qol_ok = qol_err_ok && qol_gd_ok
	}

	gl_err = u32(oregl.get_error(ctx))
	reduced_sum = sum_vec[0]
	expected_r := f32(16) * (1.0 + 4.0 * 0.5)
	expected_g := f32(16) * (2.0 + 4.0 * 1.0)
	ok_r := abs(sum_vec[0] - expected_r) < 0.01
	ok_g := abs(sum_vec[1] - expected_g) < 0.01
	return ok4 && pbo_ok && unpack_ok && query_ok && sync_ok && sampler_ok && ext_feat_ok && shader_qol_ok && ok_r && ok_g && gl_err == 0, reduced_sum, gl_err
}
