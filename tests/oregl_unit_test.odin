package oregl_tests

import "core:slice"
import "core:strings"
import "core:testing"
import "../oregl"

MOCK_VERT :: `#version 300 es
in vec2 a_pos;
void main() {
	gl_Position = vec4(a_pos, 0.0, 1.0);
}
`

MOCK_FRAG :: `#version 300 es
precision highp float;
uniform vec4 u_color;
out vec4 o_color;
void main() {
	o_color = u_color;
}
`

@(test)
test_handles_lifetimes_and_cleanup :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 640, height = 480})
	testing.expect(t, ok, "mock init failed")

	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil, "mock state nil")

	verts := [6]f32{-1, -1, 1, -1, 0, 1}
	buf, bok := oregl.buffer_create_slice(ctx, verts[:])
	testing.expect(t, bok, "buffer_create failed")
	testing.expect_value(t, ctx.stats.buffer_count, 1)
	testing.expect_value(t, ms.live_buffers, 1)

	oregl.buffer_destroy(ctx, buf)
	testing.expect_value(t, ctx.stats.buffer_count, 0)
	testing.expect_value(t, ms.live_buffers, 0)

	oregl.buffer_destroy(ctx, buf)
	testing.expect_value(t, ctx.stats.buffer_count, 0)
	testing.expect(t, !oregl.buffer_subdata(ctx, buf, slice.to_bytes(verts[:])), "stale handle subdata should fail")

	buf2, bok2 := oregl.buffer_create_slice(ctx, verts[:])
	testing.expect(t, bok2, "re-alloc buffer failed")
	testing.expect(t, buf2.id == buf.id && buf2.gen != buf.gen, "generational slot reuse should bump gen")

	indices := [3]u16{0, 1, 2}
	el, eok := oregl.elements_create_u16(ctx, indices[:])
	testing.expect(t, eok, "elements_create failed")

	tex, tok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 32, height = 32, format = .RGBA8})
	testing.expect(t, tok, "texture_create failed")

	samp, sok := oregl.sampler_create(ctx, oregl.Sampler_Desc{min_filter = .Linear, mag_filter = .Linear})
	testing.expect(t, sok, "sampler_create failed")

	fb, fok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width  = 32,
		height = 32,
		colors = {{texture = tex}},
		depth  = true,
	})
	testing.expect(t, fok, "framebuffer_create failed")

	oregl.framebuffer_destroy(ctx, fb)
	testing.expect_value(t, ctx.stats.texture_count, 1)

	oregl.texture_destroy(ctx, tex)
	testing.expect_value(t, ctx.stats.texture_count, 0)
	testing.expect_value(t, ms.live_textures, 0)

	_ = el
	_ = samp
	oregl.destroy(ctx)
}

@(test)
test_shader_dedup_adaptation_and_errors :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 320, height = 240})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	ms := oregl.mock_state(ctx)

	adapted_gl := oregl.prepare_shader_source(MOCK_FRAG, .OpenGL, context.allocator)
	defer delete(adapted_gl)
	testing.expect(t, strings.has_prefix(adapted_gl, "#version 330 core\n"), "desktop GL should rewrite header to 330 core")
	testing.expect(t, !strings.contains(adapted_gl, "precision highp float;"), "desktop GL should strip precision qualifier lines")

	adapted_wgl := oregl.prepare_shader_source(MOCK_FRAG, .WebGL2, context.allocator)
	defer delete(adapted_wgl)
	testing.expect(t, strings.has_prefix(adapted_wgl, "#version 300 es"), "WebGL2 should keep 300 es header")

	cmd1, ok1 := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
	cmd2, ok2 := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
	testing.expect(t, ok1 && ok2)
	testing.expect_value(t, ctx.stats.program_count, 1)
	testing.expect_value(t, ms.live_programs, 1)

	oregl.command_destroy(ctx, cmd1)
	testing.expect_value(t, ctx.stats.program_count, 1)
	oregl.command_destroy(ctx, cmd2)
	testing.expect_value(t, ctx.stats.program_count, 0)
	testing.expect_value(t, ms.live_programs, 0)

	ms.fail_next_compile = true
	_, fail_ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
	testing.expect(t, !fail_ok, "expected shader compile failure")
	testing.expect(t, len(ctx.last_error) > 0, "expected error message")
	testing.expect_value(t, ms.live_shaders, 0)
	testing.expect_value(t, ms.live_programs, 0)

	ms.fail_next_link = true
	_, link_ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
	testing.expect(t, !link_ok, "expected program link failure")
	testing.expect_value(t, ms.live_shaders, 0)
	testing.expect_value(t, ms.live_programs, 0)
}

@(test)
test_state_diffing_and_scoping :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 800, height = 600})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	ms := oregl.mock_state(ctx)

	cmd, cok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
		state = oregl.State_Overrides{
			blend = oregl.Blend_State{enable = true, src_rgb = .Src_Alpha, dst_rgb = .One_Minus_Src_Alpha, src_alpha = .One, dst_alpha = .Zero, eq_rgb = .Add, eq_alpha = .Add},
		},
	})
	testing.expect(t, cok)

	testing.expect(t, oregl.draw(ctx, cmd))
	en_after_first := ms.enable_calls
	prog_after_first := ms.use_program_calls

	testing.expect(t, oregl.draw(ctx, cmd))
	testing.expect_value(t, ms.enable_calls, en_after_first)
	testing.expect_value(t, ms.use_program_calls, prog_after_first)
	testing.expect_value(t, ms.draw_arrays_calls, 2)

	scope_cmd, sok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
		state = oregl.State_Overrides{
			cull = oregl.Cull_State{enable = true, face = .Back},
		},
	})
	testing.expect(t, sok)

	child_cmd, chok := oregl.command_create(ctx, oregl.Command_Desc{})
	testing.expect(t, chok)

	testing.expect(t, !ctx.next_state.cull.enable)
	if oregl.scope_begin(ctx, scope_cmd) {
		defer oregl.scope_end(ctx)
		testing.expect(t, ctx.next_state.cull.enable)
		testing.expect(t, oregl.draw(ctx, child_cmd))
		testing.expect(t, ms.enabled_caps[oregl.GL_CULL_FACE])
	}
	testing.expect(t, !ctx.next_state.cull.enable)

	oregl.poll(ctx)
	testing.expect(t, !ms.enabled_caps[oregl.GL_CULL_FACE])
}

@(test)
test_batch_instancing_and_texture_unit_cache :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 512, height = 512})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	ms := oregl.mock_state(ctx)

	tex, tok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 16, height = 16, format = .RGBA8})
	testing.expect(t, tok)

	cmd, cok := oregl.command_create(ctx, oregl.Command_Desc{
		vert      = MOCK_VERT,
		frag      = MOCK_FRAG,
		count     = 6,
		instances = 10,
	})
	testing.expect(t, cok)

	u1 := [1]oregl.Uniform_Binding{{name = "u_tex", value = tex}}
	u2 := [1]oregl.Uniform_Binding{{name = "u_tex", value = tex}}
	batch := [2]oregl.Draw_Args{
		{uniforms = u1[:]},
		{uniforms = u2[:]},
	}

	binds_before := ms.bind_texture_calls
	testing.expect(t, oregl.draw_batch(ctx, cmd, batch[:]))
	testing.expect_value(t, ms.draw_instanced_calls, 2)
	testing.expect_value(t, ms.last_draw_instances, 10)
	testing.expect_value(t, ms.bind_texture_calls - binds_before, 1)
}

@(test)
test_gpgpu_mock_invariants_and_stress :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 256, height = 256})
	testing.expect(t, ok)

	ms := oregl.mock_state(ctx)

	pp, pok := oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{
		width       = 16,
		height      = 16,
		color_count = 2,
		format      = .RGBA32F,
	})
	testing.expect(t, pok)
	testing.expect_value(t, pp.color_count, 2)

	pass, cok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = MOCK_FRAG})
	testing.expect(t, cok)

	fb_before := oregl.ping_pong_read_fbo(&pp)
	names := [2]string{"u_a", "u_b"}
	testing.expect(t, oregl.compute_pass_step_mrt(ctx, pass, &pp, names[:]))
	testing.expect(t, oregl.ping_pong_read_fbo(&pp) != fb_before, "ping_pong should swap after step")
	testing.expect(t, oregl.ping_pong_resize(ctx, &pp, 32, 32))
	testing.expect_value(t, pp.width, 32)

	red, rok := oregl.reduction_create(ctx, 13, 7, .Sum, .RGBA32F)
	testing.expect(t, rok)
	testing.expect_value(t, len(red.levels), 4)
	_, rrun_ok := oregl.reduction_run(ctx, &red, oregl.ping_pong_read_texture(ctx, &pp, 0))
	testing.expect(t, rrun_ok)
	oregl.reduction_destroy(ctx, &red)

	varyings := [1]string{"v_out"}
	attrs := [1]oregl.Attribute_Desc{{name = "a_in", size = 4, type = .F32, stride = 16, offset = 0}}
	tf, tfok := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert           = MOCK_VERT,
		varyings       = varyings[:],
		attributes     = attrs[:],
		element_count  = 32,
		element_stride = 16,
	})
	testing.expect(t, tfok)

	b0 := oregl.tf_ping_pong_read_buffer(&tf)
	testing.expect(t, oregl.tf_ping_pong_step(ctx, &tf))
	testing.expect(t, oregl.tf_ping_pong_read_buffer(&tf) != b0, "TF ping pong should swap")
	testing.expect_value(t, ms.tf_begin_calls, 1)
	testing.expect_value(t, ms.tf_end_calls, 1)
	oregl.tf_ping_pong_destroy(ctx, &tf)

	oregl.compute_pass_destroy(ctx, &pass)
	oregl.ping_pong_destroy(ctx, &pp)

	for _ in 0 ..< 100 {
		tmp_tex, tok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 8, height = 8, format = .RGBA8})
		testing.expect(t, tok)
		tmp_fb, fok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 8, height = 8, color_format = .RGBA8})
		testing.expect(t, fok)
		tmp_cmd, cmd_ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
		testing.expect(t, cmd_ok)
		oregl.draw(ctx, tmp_cmd)
		oregl.command_destroy(ctx, tmp_cmd)
		oregl.framebuffer_destroy(ctx, tmp_fb)
		oregl.texture_destroy(ctx, tmp_tex)
	}

	testing.expect_value(t, ms.live_buffers, 0)
	testing.expect_value(t, ms.live_textures, 0)
	testing.expect_value(t, ms.live_framebuffers, 0)
	testing.expect_value(t, ms.live_programs, 0)
	testing.expect_value(t, ms.live_vaos, 2)

	oregl.destroy(ctx)
}

@(test)
test_phase1_batch_hoisting_scratch_vao_and_helpers :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 640, height = 480})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	ms := oregl.mock_state(ctx)
	oregl.set_profiling(ctx, true)

	verts := [6]f32{-1, -1, 1, -1, 0, 1}
	vbo, vok := oregl.buffer_create_slice(ctx, verts[:])
	testing.expect(t, vok)

	attrs := [1]oregl.Attribute_Desc{
		{name = "a_pos", buffer = vbo, size = 2, type = .F32, stride = 8, offset = 0},
	}
	static_u := [1]oregl.Uniform_Binding{{name = "u_static", value = f32(1.0)}}
	cmd, cok := oregl.command_create(ctx, oregl.Command_Desc{
		vert       = MOCK_VERT,
		frag       = MOCK_FRAG,
		attributes = attrs[:],
		uniforms   = static_u[:],
		count      = 3,
		state = oregl.State_Overrides{
			depth = oregl.depth_state(enable = true),
			blend = oregl.blend_alpha(),
		},
	})
	testing.expect(t, cok)
	testing.expect(t, oregl.depth_state().mask)
	testing.expect(t, oregl.depth_state().range_far == 1.0)
	testing.expect(t, oregl.blend_additive().enable)
	testing.expect(t, !oregl.blend_disabled().enable)

	prog_before := ms.use_program_calls
	vao_binds_before := ms.bind_vao_calls
	items: [5]oregl.Draw_Args
	per_u: [5][1]oregl.Uniform_Binding
	for i in 0 ..< 5 {
		per_u[i][0] = {name = "u_color", value = [4]f32{f32(i), 0, 0, 1}}
		items[i] = oregl.Draw_Args{uniforms = per_u[i][:]}
	}
	testing.expect(t, oregl.draw_batch(ctx, cmd, items[:]))
	testing.expect_value(t, ms.draw_arrays_calls, 5)
	testing.expect_value(t, ms.use_program_calls - prog_before, 1)
	testing.expect_value(t, ms.bind_vao_calls - vao_binds_before, 1)
	testing.expect_value(t, oregl.command_stats(ctx, cmd).draw_count, 5)

	dyn_cmd, dcok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
	})
	testing.expect(t, dcok)

	vao_creates_before := ms.vao_create_calls
	dyn_args := oregl.Draw_Args{attributes = attrs[:]}
	for _ in 0 ..< 10 {
		testing.expect(t, oregl.draw(ctx, dyn_cmd, &dyn_args))
	}
	testing.expect_value(t, ms.vao_create_calls, vao_creates_before)

	scope_cmd, sok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
		state = oregl.State_Overrides{
			cull    = oregl.cull_state(true, .Front),
			scissor = oregl.scissor_state(0, 0, 100, 100),
		},
	})
	testing.expect(t, sok)
	if oregl.scope_begin(ctx, scope_cmd) {
		defer oregl.scope_end(ctx)
		testing.expect(t, oregl.draw_scoped(ctx))
	}
	testing.expect_value(t, ms.draw_arrays_calls, 16)

	idx1 := [3]u16{0, 1, 2}
	idx2 := [6]u16{0, 1, 2, 2, 1, 0}
	el, eok := oregl.elements_create_u16(ctx, idx1[:])
	testing.expect(t, eok)
	bytes_before := ctx.stats.buffer_bytes
	testing.expect(t, oregl.elements_update(ctx, el, slice.to_bytes(idx2[:])))
	testing.expect_value(t, ctx.stats.buffer_bytes - bytes_before, 6)
}

@(test)
test_phase2_to_4_mock_contracts :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 256, height = 256})
	testing.expect(t, ok)

	ms := oregl.mock_state(ctx)
	testing.expect(t, ctx.limits.max_anisotropy >= 1.0)

	cube, cok := oregl.framebuffer_cube_create(ctx, oregl.Framebuffer_Cube_Desc{
		radius       = 32,
		color_format = .RGBA8,
		depth        = true,
	})
	testing.expect(t, cok)
	testing.expect(t, ctx.stats.renderbuffer_bytes > 0)
	testing.expect(t, oregl.framebuffer_cube_face(ctx, cube, 0).id != 0)
	testing.expect(t, oregl.framebuffer_cube_color_texture(ctx, cube, 0).id != 0)

	clears_before := ms.clear_calls
	oregl.framebuffer_cube_clear(ctx, cube, oregl.Clear_Options{color = [4]f32{1, 0, 0, 1}})
	testing.expect_value(t, ms.clear_calls - clears_before, 6)
	testing.expect(t, oregl.framebuffer_cube_resize(ctx, cube, 16))
	oregl.framebuffer_cube_destroy(ctx, cube)
	testing.expect_value(t, ctx.stats.renderbuffer_bytes, 0)

	comp_data: [16]u8
	ctex, ctok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width        = 4,
		height       = 4,
		format       = .ETC2_RGBA8,
		anisotropy   = 4.0,
		compare_mode = true,
		compare_func = .Lequal,
		data         = comp_data[:],
	})
	testing.expect(t, ctok)
	testing.expect(t, ms.compressed_tex_calls >= 1)
	testing.expect(t, oregl.texture_copy_from_framebuffer(ctx, ctex))
	testing.expect_value(t, ms.copy_tex_calls, 1)
	oregl.texture_destroy(ctx, ctex)

	pp3d, p3ok := oregl.ping_pong_3d_create(ctx, oregl.Ping_Pong_3D_Desc{
		width  = 4,
		height = 4,
		depth  = 3,
		format = .RGBA32F,
	})
	testing.expect(t, p3ok)
	p3pass, p3pok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = MOCK_FRAG})
	testing.expect(t, p3pok)
	draws_before := ms.draw_arrays_calls
	testing.expect(t, oregl.compute_pass_step_3d(ctx, p3pass, &pp3d))
	testing.expect_value(t, ms.draw_arrays_calls - draws_before, 3)
	oregl.compute_pass_destroy(ctx, &p3pass)
	oregl.ping_pong_3d_destroy(ctx, &pp3d)

	varyings := [2]string{"v_a", "v_b"}
	strides := [2]int{8, 8}
	tf_attrs := [2]oregl.Attribute_Desc{
		{name = "a_pos", size = 2, type = .F32, stride = 8},
		{name = "a_vel", size = 2, type = .F32, stride = 8},
	}
	tf, tfok := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert             = MOCK_VERT,
		varyings         = varyings[:],
		attributes       = tf_attrs[:],
		element_count    = 8,
		mode             = .Separate,
		separate_strides = strides[:],
	})
	testing.expect(t, tfok)
	testing.expect(t, oregl.tf_ping_pong_step(ctx, &tf))
	testing.expect(t, oregl.tf_ping_pong_read_buffer_at(&tf, 1).id != 0)
	oregl.tf_ping_pong_destroy(ctx, &tf)

	rb, rbok := oregl.async_readback_create(ctx, 4, 4, .RGBA32F)
	testing.expect(t, rbok)
	testing.expect(t, oregl.async_readback_begin(ctx, &rb, {}))
	testing.expect_value(t, oregl.async_readback_ready_count(&rb), 1)
	testing.expect_value(t, ms.pbo_read_calls, 1)
	out_buf: [4 * 4 * 16]u8
	testing.expect(t, oregl.async_readback_read(ctx, &rb, out_buf[:]))
	testing.expect_value(t, oregl.async_readback_ready_count(&rb), 0)
	oregl.async_readback_destroy(ctx, &rb)

	Cb_State :: struct {
		lost:     int,
		restored: int,
	}
	cb_state: Cb_State
	oregl.set_context_callbacks(
		ctx,
		proc(c: ^oregl.Context, ud: rawptr) { (cast(^Cb_State)ud).lost += 1 },
		proc(c: ^oregl.Context, ud: rawptr) { (cast(^Cb_State)ud).restored += 1 },
		&cb_state,
	)
	cmd, cmd_ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
	testing.expect(t, cmd_ok)
	oregl.notify_context_lost(ctx)
	testing.expect_value(t, cb_state.lost, 1)
	testing.expect(t, !oregl.draw(ctx, cmd), "draw should fail while context is lost")
	oregl.notify_context_restored(ctx)
	testing.expect_value(t, cb_state.restored, 1)
	testing.expect(t, oregl.draw(ctx, cmd), "draw should resume after context restore")

	oregl.destroy(ctx)
}

@(test)
test_phase5_to_7_mock_invariants :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 320, height = 240})
	testing.expect(t, ok)

	ms := oregl.mock_state(ctx)

	vp := oregl.current_viewport(ctx)
	testing.expect_value(t, vp.w, 320)
	testing.expect_value(t, vp.h, 240)
	fw, fh := oregl.current_framebuffer_size(ctx)
	testing.expect_value(t, fw, 320)
	testing.expect_value(t, fh, 240)

	rb, rbok := oregl.async_readback_create(ctx, 2, 2, .RGBA32F)
	testing.expect(t, rbok)
	ms.mock_sync_ready = false
	testing.expect(t, oregl.async_readback_begin(ctx, &rb, {}))
	testing.expect_value(t, ms.live_syncs, 1)
	dst_bytes: [2 * 2 * 16]u8
	testing.expect(t, !oregl.async_readback_poll(ctx, &rb, dst_bytes[:]), "poll must not block when fence not signaled")
	testing.expect_value(t, oregl.async_readback_ready_count(&rb), 1)
	ms.mock_sync_ready = true
	testing.expect(t, oregl.async_readback_poll(ctx, &rb, dst_bytes[:]), "poll should succeed once fence signaled")
	testing.expect_value(t, oregl.async_readback_ready_count(&rb), 0)
	testing.expect_value(t, ms.live_syncs, 0)
	oregl.async_readback_destroy(ctx, &rb)

	pbuf, pbok := oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target     = .Pixel_Unpack,
		usage      = .Static_Draw,
		size       = 64,
		persistent = true,
	})
	testing.expect(t, pbok)
	tex, tok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 2, height = 2, format = .RGBA32F})
	testing.expect(t, tok)
	testing.expect(t, oregl.texture_subimage_from_buffer(ctx, tex, pbuf, 0, 0, 0, 2, 2))
	testing.expect_value(t, ms.pbo_unpack_calls, 1)

	q, qok := oregl.query_create(ctx, .Transform_Feedback_Primitives_Written)
	testing.expect(t, qok)
	ms.mock_query_result = 42
	testing.expect(t, oregl.query_begin(ctx, q))
	testing.expect(t, oregl.query_end(ctx, q))
	testing.expect(t, oregl.query_result_available(ctx, q))
	qval, qrok := oregl.query_result(ctx, q)
	testing.expect(t, qrok && qval == 42)

	tb, tbok := oregl.transient_buffer_create(ctx, 64)
	testing.expect(t, tbok)
	v1 := [4]f32{1, 2, 3, 4}
	_, off1, a1ok := oregl.transient_alloc_slice(ctx, &tb, v1[:], 16)
	_, off2, a2ok := oregl.transient_alloc_slice(ctx, &tb, v1[:], 16)
	testing.expect(t, a1ok && a2ok && off1 == 0 && off2 == 16)
	big: [64]u8
	_, _, ov_ok := oregl.transient_alloc(ctx, &tb, big[:])
	testing.expect(t, !ov_ok, "transient overflow should fail cleanly")
	oregl.transient_reset(ctx, &tb)
	_, off3, a3ok := oregl.transient_alloc_slice(ctx, &tb, v1[:], 16)
	testing.expect(t, a3ok && off3 == 0)
	oregl.transient_destroy(ctx, &tb)

	defs_a := [1]oregl.Shader_Define{{name = "SCALE", value = "2.0"}}
	defs_b := [1]oregl.Shader_Define{{name = "SCALE", value = "3.0"}}
	src_a := oregl.prepare_shader_source(MOCK_FRAG, .WebGL2, context.allocator, defs_a[:])
	defer delete(src_a)
	testing.expect(t, strings.contains(src_a, "#define SCALE 2.0\n"))

	c1, c1ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, defines = defs_a[:], count = 3})
	c2, c2ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, defines = defs_a[:], count = 3})
	c3, c3ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, defines = defs_b[:], count = 3})
	testing.expect(t, c1ok && c2ok && c3ok)
	testing.expect_value(t, ctx.stats.program_count, 2)

	fb, fok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 16, height = 16, color_format = .RGBA8, depth = true})
	testing.expect(t, fok)
	oregl.framebuffer_invalidate(ctx, fb, false, true, false)
	testing.expect_value(t, ms.invalidate_calls, 1)

	oregl.notify_context_lost(ctx)
	testing.expect_value(t, ms.live_programs, 0)
	testing.expect_value(t, ms.live_buffers, 0)
	oregl.notify_context_restored(ctx)
	testing.expect_value(t, ms.live_programs, 2)
	testing.expect_value(t, ms.live_buffers, 1)
	testing.expect_value(t, ms.live_framebuffers, 1)
	testing.expect_value(t, ms.live_queries, 1)
	testing.expect(t, oregl.draw(ctx, c1), "draw after full context restore should succeed")

	oregl.command_destroy(ctx, c1)
	oregl.command_destroy(ctx, c2)
	oregl.command_destroy(ctx, c3)
	oregl.framebuffer_destroy(ctx, fb)
	oregl.query_destroy(ctx, q)
	oregl.texture_destroy(ctx, tex)
	oregl.buffer_destroy(ctx, pbuf)
	oregl.destroy(ctx)
}

@(test)
test_samplers_and_gpu_profiling_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 320, height = 240})
	testing.expect(t, ok)
	testing.expect(t, ctx.limits.timer_query)
	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil)

	s1, s1ok := oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter   = .Nearest,
		mag_filter   = .Linear_Mipmap_Linear,
		wrap_s       = .Clamp_To_Edge,
		wrap_t       = .Clamp_To_Edge,
		anisotropy   = 8.0,
		compare_mode = true,
		compare_func = .Lequal,
		min_lod      = f32(0.0),
		max_lod      = f32(4.0),
	})
	s2, s2ok := oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_filter = .Linear,
		mag_filter = .Linear,
		wrap_s     = .Repeat,
		wrap_t     = .Repeat,
	})
	testing.expect(t, s1ok && s2ok)
	testing.expect_value(t, ctx.stats.sampler_count, 2)
	testing.expect_value(t, ms.live_samplers, 2)

	params_before := ms.sampler_param_calls
	testing.expect(t, oregl.sampler_update(ctx, s1, oregl.Sampler_Desc{
		min_filter   = .Nearest,
		mag_filter   = .Nearest,
		wrap_s       = .Clamp_To_Edge,
		wrap_t       = .Clamp_To_Edge,
		anisotropy   = 0.0,
		compare_mode = false,
		min_lod      = f32(0.5),
		max_lod      = f32(2.0),
	}))
	testing.expect(t, ms.sampler_param_calls > params_before)

	tex, tok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 4, format = .RGBA8})
	testing.expect(t, tok)

	dual_cmd, dok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
	})
	testing.expect(t, dok)

	dual_u := [2]oregl.Uniform_Binding{
		{name = "u_a", value = tex, sampler = s1},
		{name = "u_b", value = tex, sampler = s2},
	}
	dual_args := oregl.Draw_Args{uniforms = dual_u[:]}
	binds_before := ms.bind_sampler_calls
	testing.expect(t, oregl.draw(ctx, dual_cmd, &dual_args))
	testing.expect(t, ms.bind_sampler_calls >= binds_before + 2)

	oregl.notify_context_lost(ctx)
	testing.expect_value(t, ms.live_samplers, 0)
	oregl.notify_context_restored(ctx)
	testing.expect_value(t, ms.live_samplers, 2)

	oregl.sampler_destroy(ctx, s2)
	testing.expect_value(t, ctx.stats.sampler_count, 1)
	testing.expect(t, !oregl.sampler_update(ctx, s2, oregl.Sampler_Desc{}))

	cmd_prof, cpok := oregl.command_create(ctx, oregl.Command_Desc{
		vert    = MOCK_VERT,
		frag    = MOCK_FRAG,
		count   = 3,
		profile = true,
	})
	cmd_plain, cplok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
	})
	scope_cmd, scok := oregl.command_create(ctx, oregl.Command_Desc{
		profile = true,
	})
	testing.expect(t, cpok && cplok && scok)

	testing.expect(t, oregl.draw(ctx, cmd_plain))
	testing.expect_value(t, oregl.pending_timer_queries(ctx), 0)

	ms.mock_query_available = false
	ms.mock_query_result_u64 = 250_000
	testing.expect(t, oregl.draw(ctx, cmd_prof))
	testing.expect_value(t, oregl.pending_timer_queries(ctx), 1)
	testing.expect_value(t, oregl.poll_timers(ctx), 1)
	testing.expect_value(t, oregl.command_stats(ctx, cmd_prof).gpu_samples, u64(0))

	ms.mock_query_available = true
	oregl.begin_frame(ctx, 0.016)
	testing.expect_value(t, oregl.pending_timer_queries(ctx), 0)
	st := oregl.command_stats(ctx, cmd_prof)
	testing.expect_value(t, st.draw_count, u64(1))
	testing.expect_value(t, st.gpu_samples, u64(1))
	testing.expect_value(t, st.gpu_time_ns, u64(250_000))

	live_q_before := ms.live_queries
	testing.expect(t, oregl.draw(ctx, cmd_prof))
	testing.expect_value(t, ms.live_queries, live_q_before)
	testing.expect_value(t, oregl.poll_timers(ctx), 0)
	testing.expect_value(t, oregl.command_stats(ctx, cmd_prof).gpu_time_ns, u64(500_000))
	oregl.command_reset_stats(ctx, cmd_prof)
	testing.expect_value(t, oregl.command_stats(ctx, cmd_prof).gpu_time_ns, u64(0))

	ms.mock_query_result_u64 = 100_000
	testing.expect(t, oregl.scope_begin(ctx, scope_cmd))
	testing.expect(t, oregl.draw(ctx, cmd_plain))
	testing.expect(t, oregl.draw(ctx, cmd_plain))
	oregl.scope_end(ctx)
	testing.expect_value(t, oregl.pending_timer_queries(ctx), 2)
	testing.expect_value(t, oregl.poll_timers(ctx), 0)
	scope_st := oregl.command_stats(ctx, scope_cmd)
	testing.expect_value(t, scope_st.gpu_samples, u64(1))
	testing.expect_value(t, scope_st.gpu_time_ns, u64(200_000))
	testing.expect_value(t, oregl.command_stats(ctx, cmd_plain).gpu_samples, u64(0))

	ms.mock_timer_disjoint = true
	testing.expect(t, oregl.draw(ctx, cmd_prof))
	testing.expect_value(t, oregl.poll_timers(ctx), 0)
	testing.expect_value(t, oregl.command_stats(ctx, cmd_prof).gpu_samples, u64(0))
	testing.expect_value(t, oregl.command_stats(ctx, cmd_prof).gpu_time_ns, u64(0))
	ms.mock_timer_disjoint = false

	temp_cmd, tcok := oregl.command_create(ctx, oregl.Command_Desc{
		vert    = MOCK_VERT,
		frag    = MOCK_FRAG,
		count   = 3,
		profile = true,
	})
	testing.expect(t, tcok)
	ms.mock_query_available = false
	testing.expect(t, oregl.draw(ctx, temp_cmd))
	oregl.command_destroy(ctx, temp_cmd)
	ms.mock_query_available = true
	testing.expect_value(t, oregl.poll_timers(ctx), 0)

	tq, tqok := oregl.query_create(ctx, .Time_Elapsed)
	testing.expect(t, tqok)
	testing.expect(t, oregl.query_begin(ctx, tq))
	testing.expect(t, oregl.draw(ctx, cmd_prof))
	testing.expect_value(t, oregl.pending_timer_queries(ctx), 0)
	testing.expect(t, oregl.query_end(ctx, tq))
	q_ns, q_ok := oregl.query_result_u64(ctx, tq)
	testing.expect(t, q_ok)
	testing.expect_value(t, q_ns, u64(100_000))
	oregl.query_destroy(ctx, tq)

	oregl.command_destroy(ctx, scope_cmd)
	oregl.command_destroy(ctx, cmd_plain)
	oregl.command_destroy(ctx, cmd_prof)
	oregl.command_destroy(ctx, dual_cmd)
	oregl.texture_destroy(ctx, tex)
	oregl.sampler_destroy(ctx, s1)
	oregl.destroy(ctx)
}
