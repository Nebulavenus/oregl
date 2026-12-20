package oregl_tests

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"
import "core:time"
import "../oregl"

TEST_GL_CULL_FACE         :: oregl.GL_Enum(0x0B44)
TEST_GL_RGBA              :: oregl.GL_Enum(0x1908)
TEST_GL_FLOAT             :: oregl.GL_Enum(0x1406)
TEST_GL_INT               :: oregl.GL_Enum(0x1404)
TEST_GL_SAMPLER_2D        :: oregl.GL_Enum(0x8B5E)
TEST_GL_SAMPLER_2D_SHADOW :: oregl.GL_Enum(0x8B62)
TEST_GL_POINTS            :: oregl.GL_Enum(0x0000)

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

	versionless_wgl := oregl.prepare_shader_source("void main() {}", .WebGL2, context.allocator)
	defer delete(versionless_wgl)
	testing.expect(t, strings.contains(versionless_wgl, "precision highp sampler2DArrayShadow;"), "WebGL2 preamble should include sampler2DArrayShadow")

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
		testing.expect(t, ms.enabled_caps[TEST_GL_CULL_FACE])
	}
	testing.expect(t, !ctx.next_state.cull.enable)

	oregl.poll(ctx)
	testing.expect(t, !ms.enabled_caps[TEST_GL_CULL_FACE])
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
	_, rrun_mismatch := oregl.reduction_run(ctx, &red, oregl.ping_pong_read_texture(ctx, &pp, 0))
	testing.expect(t, !rrun_mismatch)
	red_tex, rtok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 13, height = 7, format = .RGBA32F})
	testing.expect(t, rtok)
	_, rrun_ok := oregl.reduction_run(ctx, &red, red_tex)
	testing.expect(t, rrun_ok)
	oregl.texture_destroy(ctx, red_tex)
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
		testing.expect(t, oregl.draw(ctx, dyn_cmd, dyn_args))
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
		width      = 4,
		height     = 4,
		format     = .ETC2_RGBA8,
		anisotropy = 4.0,
		data       = comp_data[:],
	})
	testing.expect(t, ctok)
	testing.expect(t, ms.compressed_tex_calls >= 1)
	testing.expect(t, !oregl.texture_copy_from_framebuffer(ctx, ctex))
	oregl.texture_destroy(ctx, ctex)

	dtex, dtok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width        = 4,
		height       = 4,
		format       = .Depth24,
		compare_mode = true,
		compare_func = .Lequal,
	})
	testing.expect(t, dtok)
	oregl.texture_destroy(ctx, dtex)

	copy_tex, cptok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width  = 4,
		height = 4,
		format = .RGBA8,
	})
	testing.expect(t, cptok)
	testing.expect(t, oregl.texture_copy_from_framebuffer(ctx, copy_tex))
	testing.expect_value(t, ms.copy_tex_calls, 1)
	oregl.texture_destroy(ctx, copy_tex)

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
		mag_filter   = .Linear,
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
	testing.expect(t, oregl.draw(ctx, dual_cmd, dual_args))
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

@(test)
test_audit_regressions_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 320, height = 240})
	testing.expect(t, ok)
	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil)

	verts := [3][2]f32{{-1, -1}, {1, -1}, {0, 1}}
	vbuf, vok := oregl.buffer_create_slice(ctx, verts[:], .Array, .Static_Draw, true)
	el1, e1ok := oregl.elements_create_u16(ctx, []u16{0, 1, 2}, .Triangles, .Dynamic_Draw, true)
	el2, e2ok := oregl.elements_create_u8(ctx, []u8{0, 1, 2}, .Triangles, .Static_Draw, true)
	testing.expect(t, vok && e1ok && e2ok)
	testing.expect_value(t, oregl.elements_count(ctx, el2), i32(3))
	testing.expect_value(t, oregl.elements_size(ctx, el2), 3)
	testing.expect(t, oregl.buffer_update_slice(ctx, vbuf, verts[:]))
	testing.expect(t, oregl.elements_update_slice(ctx, el1, []u16{0, 2, 1}))
	testing.expect(t, oregl.elements_subdata_slice(ctx, el1, []u16{1}))

	attrs := [1]oregl.Attribute_Desc{{name = "a_pos", buffer = vbuf, size = 2, type = .F32}}
	cmd_idx, ciok := oregl.command_create(ctx, oregl.Command_Desc{
		vert       = MOCK_VERT,
		frag       = MOCK_FRAG,
		attributes = attrs[:],
		elements   = el1,
	})
	testing.expect(t, ciok)
	testing.expect(t, oregl.draw(ctx, cmd_idx))
	vao_after_draw := ctx.current_vao
	testing.expect(t, vao_after_draw != 0 && vao_after_draw != ctx.empty_vao)

	testing.expect(t, oregl.elements_subdata(ctx, el1, slice.to_bytes([]u16{0, 1, 2})))
	testing.expect_value(t, ctx.current_vao, ctx.empty_vao)

	el_override_args := oregl.Draw_Args{elements = el2}
	testing.expect(t, oregl.draw(ctx, cmd_idx, el_override_args))
	testing.expect(t, oregl.draw(ctx, cmd_idx))

	inst0 := oregl.Draw_Args{instances = i32(0)}
	draws_before := ms.draw_elements_calls + ms.draw_instanced_calls
	testing.expect(t, oregl.draw(ctx, cmd_idx, inst0))
	testing.expect_value(t, ms.draw_elements_calls + ms.draw_instanced_calls, draws_before)

	batch_draws_before := ms.draw_elements_calls
	testing.expect(t, oregl.draw_batch_count(ctx, cmd_idx, 5))
	testing.expect_value(t, ms.draw_elements_calls, batch_draws_before + 5)

	tex, tok := oregl.texture_create(ctx, oregl.Texture_Desc{target = .Tex_3D, width = 4, height = 4, depth = 2, format = .RGBA8})
	testing.expect(t, tok)
	tw, th, td := oregl.texture_dimensions(ctx, tex)
	testing.expect(t, tw == 4 && th == 4 && td == 2)
	many_u: [40]oregl.Uniform_Binding
	for i in 0 ..< len(many_u) {
		many_u[i] = oregl.Uniform_Binding{name = "u_tex", value = tex}
	}
	many_args := oregl.Draw_Args{uniforms = many_u[:]}
	testing.expect(t, oregl.draw(ctx, cmd_idx, many_args))
	for i in 0 ..< int(ctx.limits.max_texture_units) {
		testing.expect_value(t, ctx.texture_units[i].bind_count, 0)
	}

	stack_arr := [2]f32{1.0, 2.0}
	arr_u := [1]oregl.Uniform_Binding{{name = "u_arr", value = stack_arr[:]}}
	arr_cmd, acok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, uniforms = arr_u[:], count = 3})
	testing.expect(t, acok)
	stack_arr[0] = 99.0
	if int(arr_cmd.id) > 0 && int(arr_cmd.id) <= len(ctx.commands.slots) && ctx.commands.slots[int(arr_cmd.id) - 1].alive {
		cres := &ctx.commands.slots[int(arr_cmd.id) - 1].item
		if cloned, is_f32 := cres.uniforms[0].value.([]f32); is_f32 {
			testing.expect_value(t, cloned[0], f32(1.0))
		} else {
			testing.expect(t, false, "expected cloned []f32 uniform")
		}
	}

	ws_vert := "\n  #version 300 es\nin vec2 a_pos;\nvoid main(){gl_Position=vec4(a_pos,0.0,1.0);}\n"
	wgl_src := oregl.prepare_shader_source(ws_vert, .WebGL2, context.allocator)
	defer delete(wgl_src)
	testing.expect(t, strings.has_prefix(wgl_src, "#version 300 es"))

	no_ver_frag := "uniform sampler3D u_vol; out vec4 o_c; void main(){o_c=vec4(1.0);}"
	wgl_hdr := oregl.prepare_shader_source(no_ver_frag, .WebGL2, context.allocator)
	defer delete(wgl_hdr)
	testing.expect(t, strings.contains(wgl_hdr, "precision highp sampler3D;"))
	testing.expect(t, strings.contains(wgl_hdr, "precision highp isampler2D;"))

	inline_prec := "#version 300 es\nprecision highp float; out vec4 o_c;\nvoid main(){o_c=vec4(1.0);}"
	gl33_src := oregl.prepare_shader_source(inline_prec, .OpenGL, context.allocator)
	defer delete(gl33_src)
	testing.expect(t, strings.contains(gl33_src, "out vec4 o_c;"))
	testing.expect(t, !strings.contains(gl33_src, "precision highp float;"))

	vert_scope, vsok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, count = 3})
	frag_cmd, fcok := oregl.command_create(ctx, oregl.Command_Desc{frag = MOCK_FRAG})
	testing.expect(t, vsok && fcok)
	testing.expect(t, oregl.scope_begin(ctx, vert_scope))
	testing.expect(t, oregl.draw(ctx, frag_cmd))
	oregl.scope_end(ctx)

	prof_scope, psok := oregl.command_create(ctx, oregl.Command_Desc{
		vert    = MOCK_VERT,
		frag    = MOCK_FRAG,
		count   = 3,
		profile = true,
	})
	testing.expect(t, psok)
	ms.mock_query_available = true
	ms.mock_query_result_u64 = 50_000
	testing.expect(t, oregl.scope_begin(ctx, prof_scope))
	testing.expect(t, oregl.draw_scoped(ctx))
	testing.expect_value(t, oregl.poll_timers(ctx), 0)
	testing.expect(t, oregl.draw_scoped(ctx))
	oregl.scope_end(ctx)
	testing.expect_value(t, oregl.poll_timers(ctx), 0)
	pst := oregl.command_stats(ctx, prof_scope)
	testing.expect_value(t, pst.gpu_samples, u64(1))
	testing.expect_value(t, pst.gpu_time_ns, u64(100_000))
	testing.expect_value(t, pst.draw_count, u64(1))

	active_q, aqok := oregl.query_create(ctx, .Time_Elapsed)
	testing.expect(t, aqok)
	end_q_before := ms.end_query_calls
	testing.expect(t, oregl.query_begin(ctx, active_q))
	oregl.query_destroy(ctx, active_q)
	testing.expect_value(t, ms.end_query_calls, end_q_before + 1)

	tb, tbok := oregl.transient_buffer_create(ctx, 128)
	testing.expect(t, tbok)
	_, off1, a1ok := oregl.transient_alloc(ctx, &tb, []byte{1, 2, 3, 4}, 12)
	_, off2, a2ok := oregl.transient_alloc(ctx, &tb, []byte{1, 2, 3, 4}, 12)
	testing.expect(t, a1ok && a2ok)
	testing.expect_value(t, off1, uintptr(0))
	testing.expect_value(t, off2, uintptr(12))
	oregl.transient_destroy(ctx, &tb)

	zero_tf: oregl.TF_Ping_Pong
	prog_count_before := ctx.stats.program_count
	oregl.tf_ping_pong_destroy(ctx, &zero_tf)
	testing.expect_value(t, ctx.stats.program_count, prog_count_before)

	fb_small, fsok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 64, height = 32, color_format = .RGBA8})
	testing.expect(t, fsok)
	custom_vp_scope, cvok := oregl.command_create(ctx, oregl.Command_Desc{
		state = oregl.State_Overrides{
			viewport       = oregl.viewport_state(10, 10, 100, 100),
			scissor        = oregl.scissor_state(10, 10, 100, 100, true),
			polygon_offset = oregl.polygon_offset_state(true, 1.0, 1.0),
			sample         = oregl.sample_state(false, false, 1.0, false),
		},
	})
	fbo_cmd, fbok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
		state = oregl.State_Overrides{framebuffer = fb_small},
	})
	testing.expect(t, cvok && fbok)
	testing.expect(t, oregl.scope_begin(ctx, custom_vp_scope))
	testing.expect(t, oregl.draw(ctx, fbo_cmd))
	testing.expect_value(t, ctx.current_state.viewport.w, i32(64))
	testing.expect_value(t, ctx.current_state.viewport.h, i32(32))
	testing.expect_value(t, ctx.current_state.scissor.box.w, i32(64))
	testing.expect_value(t, ctx.current_state.scissor.box.h, i32(32))
	oregl.scope_end(ctx)

	_ = oregl.viewport_full_fb()
	rb, rbok := oregl.renderbuffer_create(ctx, oregl.Renderbuffer_Desc{width = 16, height = 8, format = .Depth24})
	testing.expect(t, rbok)
	rw, rh := oregl.renderbuffer_size(ctx, rb)
	testing.expect(t, rw == 16 && rh == 8)
	cube, cbok := oregl.framebuffer_cube_create(ctx, oregl.Framebuffer_Cube_Desc{radius = 32, depth = false, stencil = true})
	testing.expect(t, cbok)
	testing.expect_value(t, oregl.framebuffer_cube_radius(ctx, cube), i32(32))

	prev_wgl := ctx.limits.is_webgl2
	ctx.limits.is_webgl2 = true
	wgl_arb, warb_ok := oregl.async_readback_create(ctx, 2, 2, .R32F)
	testing.expect(t, warb_ok)
	testing.expect(t, wgl_arb.needs_repack)
	testing.expect_value(t, wgl_arb.byte_size, 16)
	testing.expect_value(t, wgl_arb.pbo_byte_size, 64)
	testing.expect_value(t, wgl_arb.transfer_format, TEST_GL_RGBA)
	testing.expect_value(t, wgl_arb.transfer_type, TEST_GL_FLOAT)
	testing.expect(t, oregl.async_readback_begin(ctx, &wgl_arb, fb_small))
	r32_dst: [4]f32
	testing.expect(t, oregl.async_readback_read(ctx, &wgl_arb, slice.to_bytes(r32_dst[:])))
	oregl.async_readback_destroy(ctx, &wgl_arb)
	ctx.limits.is_webgl2 = prev_wgl

	oregl.framebuffer_cube_destroy(ctx, cube)
	oregl.renderbuffer_destroy(ctx, rb)
	oregl.command_destroy(ctx, fbo_cmd)
	oregl.command_destroy(ctx, custom_vp_scope)
	oregl.framebuffer_destroy(ctx, fb_small)
	oregl.command_destroy(ctx, prof_scope)
	oregl.command_destroy(ctx, frag_cmd)
	oregl.command_destroy(ctx, vert_scope)
	oregl.command_destroy(ctx, arr_cmd)
	oregl.texture_destroy(ctx, tex)
	oregl.command_destroy(ctx, cmd_idx)
	oregl.elements_destroy(ctx, el2)
	oregl.elements_destroy(ctx, el1)
	oregl.buffer_destroy(ctx, vbuf)
	oregl.destroy(ctx)
}

@(test)
test_goal_extended_features_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 320, height = 240})
	testing.expect(t, ok)
	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil)

	testing.expect(t, ctx.limits.max_viewport_dims[0] >= 4096 && ctx.limits.max_viewport_dims[1] >= 4096)
	testing.expect(t, ctx.limits.max_varying_vectors >= 15)
	testing.expect(t, len(ctx.limits.vendor) > 0 && len(ctx.limits.renderer) > 0)
	testing.expect(t, len(ctx.limits.version) > 0 && len(ctx.limits.glsl_version) > 0)
	testing.expect(t, oregl.has_extension(ctx, "EXT_color_buffer_float"))
	testing.expect(t, !oregl.has_extension(ctx, "MISSING_FAKE_EXT"))

	fb, fb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 8, height = 8, color_format = .RGBA8})
	testing.expect(t, fb_ok)
	tex3d, t3_ok := oregl.texture_create(ctx, oregl.Texture_Desc{target = .Tex_3D, width = 4, height = 4, depth = 3, format = .RGBA8})
	tex_arr, ta_ok := oregl.texture_create(ctx, oregl.Texture_Desc{target = .Tex_2D_Array, width = 4, height = 4, depth = 2, format = .RGBA8})
	testing.expect(t, t3_ok && ta_ok)
	copies_before := ms.copy_tex_calls
	testing.expect(t, oregl.texture_copy_from_framebuffer(ctx, tex3d, fb, 0, 0, 4, 4, 0, 0, 0, 0, 2))
	testing.expect(t, oregl.texture_copy_from_framebuffer(ctx, tex_arr, fb, 0, 0, 4, 4, 0, 0, 0, 0, 1))
	testing.expect(t, !oregl.texture_copy_from_framebuffer(ctx, tex_arr, fb, 0, 0, 4, 4, 0, 0, 0, 0, 5))
	testing.expect_value(t, ms.copy_tex_calls, copies_before + 2)

	prev_wgl := ctx.limits.is_webgl2
	ctx.limits.is_webgl2 = true
	elem_data := [4]u16{1, 2, 3, 4}
	elem_buf, eb_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target     = .Element_Array,
		data       = slice.to_bytes(elem_data[:]),
		persistent = true,
	})
	arr_buf, ab_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{
		target     = .Array,
		size       = 8,
		persistent = true,
	})
	testing.expect(t, eb_ok && ab_ok)
	testing.expect(t, oregl.buffer_copy(ctx, elem_buf, arr_buf, 0, 0, 8))
	testing.expect(t, oregl.buffer_copy(ctx, arr_buf, elem_buf, 0, 0, 8))
	ctx.limits.is_webgl2 = prev_wgl

	oregl.set_profiling(ctx, true)
	cmd_opt_out, oo_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert    = MOCK_VERT,
		frag    = MOCK_FRAG,
		count   = 3,
		profile = false,
	})
	cmd_default, cd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
	})
	cmd_opt_in, oi_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert    = MOCK_VERT,
		frag    = MOCK_FRAG,
		count   = 3,
		profile = true,
	})
	testing.expect(t, oo_ok && cd_ok && oi_ok)
	q_before := ms.begin_query_calls
	testing.expect(t, oregl.draw(ctx, cmd_opt_out))
	testing.expect_value(t, ms.begin_query_calls, q_before)
	testing.expect_value(t, oregl.command_stats(ctx, cmd_opt_out).cpu_time_ns, i64(0))
	testing.expect_value(t, oregl.command_stats(ctx, cmd_opt_out).gpu_samples, u64(0))
	testing.expect(t, oregl.draw(ctx, cmd_default))
	testing.expect_value(t, ms.begin_query_calls, q_before + 1)
	oregl.set_profiling(ctx, false)
	testing.expect(t, oregl.draw(ctx, cmd_opt_in))
	testing.expect_value(t, ms.begin_query_calls, q_before + 2)

	pix2d := [16]u8{1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16}
	pix2d_new := [16]u8{16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1}
	ptex, pt_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = 2,
		height     = 2,
		format     = .RGBA8,
		persistent = true,
		data       = pix2d[:],
	})
	testing.expect(t, pt_ok)
	testing.expect(t, oregl.texture_subimage(ctx, ptex, pix2d_new[:]))
	face_px := [4]u8{255, 0, 128, 255}
	cube_faces := [6][]u8{face_px[:], face_px[:], face_px[:], face_px[:], face_px[:], face_px[:]}
	pcube, pc_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		target     = .Tex_Cube,
		width      = 1,
		height     = 1,
		format     = .RGBA8,
		persistent = true,
		cube_faces = cube_faces,
	})
	testing.expect(t, pc_ok)

	mbuf1, mb1_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{size = 64})
	mbuf2, mb2_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{size = 64})
	testing.expect(t, mb1_ok && mb2_ok)
	vao, v_ok := oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {
			{location = 2, buffer = mbuf1, size = 4, type = .F32, stride = 64, divisor = 1, matrix_cols = 4},
		},
	})
	testing.expect(t, v_ok)
	live_vaos_before := ms.live_vaos
	testing.expect(t, oregl.vao_update(ctx, vao, oregl.VAO_Desc{
		attributes = {
			{location = 0, buffer = mbuf2, size = 2, type = .F32, stride = 8},
		},
	}))
	testing.expect_value(t, ms.live_vaos, live_vaos_before)

	progs_before := ms.live_programs
	cmd_loc1, cl1_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert             = MOCK_VERT,
		frag             = MOCK_FRAG,
		count            = 3,
		attrib_locations = {{name = "a_pos", location = 0}},
		attributes       = {{location = 1, buffer = mbuf1, size = 3, type = .F32, stride = 36, matrix_cols = 3}},
	})
	cmd_loc2, cl2_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert             = MOCK_VERT,
		frag             = MOCK_FRAG,
		count            = 3,
		attrib_locations = {{name = "a_pos", location = 3}},
	})
	testing.expect(t, cl1_ok && cl2_ok)
	testing.expect_value(t, ms.live_programs, progs_before + 2)
	testing.expect(t, oregl.draw(ctx, cmd_loc1))
	testing.expect(t, oregl.draw(ctx, cmd_loc2))

	bool_arr := [3]bool{true, false, true}
	u2_arr := [2][2]u32{{1, 2}, {3, 4}}
	u3_arr := [2][3]u32{{1, 2, 3}, {4, 5, 6}}
	u4_arr := [2][4]u32{{1, 2, 3, 4}, {5, 6, 7, 8}}
	m2_arr := [2]matrix[2, 2]f32{
		matrix[2, 2]f32{1, 0, 0, 1},
		matrix[2, 2]f32{2, 0, 0, 2},
	}
	extra_u := [8]oregl.Uniform_Binding{
		{name = "u_b2", value = [2]bool{true, false}},
		{name = "u_b3", value = [3]bool{false, true, false}},
		{name = "u_b4", value = [4]bool{true, false, true, false}},
		{name = "u_ba", value = bool_arr[:]},
		{name = "u_u2a", value = u2_arr[:]},
		{name = "u_u3a", value = u3_arr[:]},
		{name = "u_u4a", value = u4_arr[:]},
		{name = "u_m2a", value = m2_arr[:]},
	}
	cmd_u, cu_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert     = MOCK_VERT,
		frag     = MOCK_FRAG,
		count    = 3,
		uniforms = extra_u[:],
	})
	testing.expect(t, cu_ok)
	u_before := ms.uniform_calls
	u_args := oregl.Draw_Args{uniforms = extra_u[:]}
	testing.expect(t, oregl.draw(ctx, cmd_u, u_args))
	testing.expect(t, ms.uniform_calls >= u_before + 8)

	rb, rb_ok := oregl.renderbuffer_create(ctx, oregl.Renderbuffer_Desc{width = 16, height = 8, format = .Depth24})
	testing.expect(t, rb_ok)
	rbs_before := ms.live_renderbuffers
	testing.expect(t, oregl.renderbuffer_update(ctx, rb, oregl.Renderbuffer_Desc{width = 32, height = 16, format = .Depth24_Stencil8}))
	rw, rh := oregl.renderbuffer_size(ctx, rb)
	testing.expect(t, rw == 32 && rh == 16)
	testing.expect_value(t, ms.live_renderbuffers, rbs_before)

	fbos_before := ms.live_framebuffers
	texs_before := ms.live_textures
	testing.expect(t, oregl.framebuffer_update(ctx, fb, oregl.Framebuffer_Desc{width = 24, height = 12, color_format = .RGBA16F, depth = true}))
	fw, fh := oregl.framebuffer_size(ctx, fb)
	testing.expect(t, fw == 24 && fh == 12)
	testing.expect_value(t, ms.live_framebuffers, fbos_before)
	testing.expect_value(t, ms.live_textures, texs_before)

	cube, cb_ok := oregl.framebuffer_cube_create(ctx, oregl.Framebuffer_Cube_Desc{radius = 16, depth = true})
	testing.expect(t, cb_ok)
	cube_fbos_before := ms.live_framebuffers
	testing.expect(t, oregl.framebuffer_cube_update(ctx, cube, oregl.Framebuffer_Cube_Desc{radius = 64, depth = true}))
	testing.expect_value(t, oregl.framebuffer_cube_radius(ctx, cube), i32(64))
	testing.expect_value(t, ms.live_framebuffers, cube_fbos_before)

	oregl.notify_context_lost(ctx)
	oregl.notify_context_restored(ctx)
	testing.expect(t, oregl.texture_update(ctx, ptex, oregl.Texture_Desc{
		width      = 2,
		height     = 2,
		format     = .RGBA8,
		persistent = true,
		data       = pix2d[:],
	}))
	testing.expect(t, oregl.draw(ctx, cmd_loc1))

	batch_cmd, bcmd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
		uniforms = {
			{name = "u_view", value = f32(1.0)},
			{name = "u_proj", value = f32(2.0)},
			{name = "u_color", value = [4]f32{0, 1, 0, 1}},
		},
	})
	testing.expect(t, bcmd_ok)
	homo_u := [10][1]oregl.Uniform_Binding{}
	homo_items := [10]oregl.Draw_Args{}
	for k in 0 ..< 10 {
		homo_u[k][0] = {name = "u_model", value = f32(k)}
		homo_items[k] = {uniforms = homo_u[k][:]}
	}
	u_before_homo := ms.uniform_calls
	testing.expect(t, oregl.draw_batch(ctx, batch_cmd, homo_items[:]))
	testing.expect_value(t, ms.uniform_calls - u_before_homo, 13)

	het_u0 := [1]oregl.Uniform_Binding{{name = "u_color", value = [4]f32{1, 0, 0, 1}}}
	het_items := [3]oregl.Draw_Args{
		{uniforms = het_u0[:]},
		{},
		{},
	}
	u_before_het := ms.uniform_calls
	testing.expect(t, oregl.draw_batch(ctx, batch_cmd, het_items[:]))
	testing.expect_value(t, ms.uniform_calls - u_before_het, 5)
	oregl.command_destroy(ctx, batch_cmd)

	u8_grid, u8g_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		target = .Tex_3D,
		width  = 4,
		height = 2,
		depth  = 4,
		format = .RGBA8UI,
	})
	u16_grid, u16g_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		target = .Tex_3D,
		width  = 2,
		height = 2,
		depth  = 2,
		format = .RGBA16UI,
	})
	testing.expect(t, u8g_ok && u16g_ok)
	shared_rb := oregl.framebuffer_depth_renderbuffer(ctx, fb)
	testing.expect(t, shared_rb.id != 0)
	fwd_fb, ffb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width            = 24,
		height           = 12,
		color_format     = .RGBA16F,
		depth_attachment = {renderbuffer = shared_rb},
	})
	testing.expect(t, ffb_ok)
	testing.expect(t, oregl.framebuffer_resize(ctx, fb, 32, 16))
	testing.expect(t, oregl.framebuffer_resize(ctx, fwd_fb, 32, 16))
	oregl.framebuffer_destroy(ctx, fwd_fb)
	oregl.texture_destroy(ctx, u16_grid)
	oregl.texture_destroy(ctx, u8_grid)

	pvp_idx := [3]u16{0, 1, 2}
	pvp_ebo, pvp_ebo_ok := oregl.elements_create_u16(ctx, pvp_idx[:])
	testing.expect(t, pvp_ebo_ok)
	pvp_cmd, pvp_cmd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert = MOCK_VERT,
		frag = MOCK_FRAG,
	})
	testing.expect(t, pvp_cmd_ok)
	pvp_args := oregl.Draw_Args{elements = pvp_ebo}
	testing.expect(t, oregl.draw(ctx, pvp_cmd, pvp_args))
	pvp_batch := [2]oregl.Draw_Args{{elements = pvp_ebo}, {count = 3}}
	testing.expect(t, oregl.draw_batch(ctx, pvp_cmd, pvp_batch[:]))
	oregl.command_destroy(ctx, pvp_cmd)
	oregl.elements_destroy(ctx, pvp_ebo)

	oregl.framebuffer_cube_destroy(ctx, cube)
	oregl.renderbuffer_destroy(ctx, rb)
	oregl.command_destroy(ctx, cmd_u)
	oregl.command_destroy(ctx, cmd_loc2)
	oregl.command_destroy(ctx, cmd_loc1)
	oregl.vao_destroy(ctx, vao)
	oregl.buffer_destroy(ctx, mbuf2)
	oregl.buffer_destroy(ctx, mbuf1)
	oregl.texture_destroy(ctx, pcube)
	oregl.texture_destroy(ctx, ptex)
	oregl.command_destroy(ctx, cmd_opt_in)
	oregl.command_destroy(ctx, cmd_default)
	oregl.command_destroy(ctx, cmd_opt_out)
	oregl.buffer_destroy(ctx, arr_buf)
	oregl.buffer_destroy(ctx, elem_buf)
	oregl.texture_destroy(ctx, tex_arr)
	oregl.texture_destroy(ctx, tex3d)
	oregl.framebuffer_destroy(ctx, fb)
	oregl.destroy(ctx)
}

@(test)
test_hardening_validation_and_debug_mock :: proc(t: ^testing.T) {
	Callback_Log :: struct {
		errors:   int,
		warnings: int,
		last_cat: oregl.Debug_Category,
	}
	cb_log: Callback_Log
	debug_cb :: proc(
		ctx: ^oregl.Context,
		severity: oregl.Debug_Severity,
		category: oregl.Debug_Category,
		message: string,
		user_data: rawptr,
	) {
		log := cast(^Callback_Log)user_data
		if severity == .Error {
			log.errors += 1
		} else if severity == .Warning {
			log.warnings += 1
		}
		log.last_cat = category
	}

	ctx, ok := oregl.init(oregl.Init_Options{
		backend               = .Mock,
		width                 = 64,
		height                = 64,
		validation            = .Strict,
		debug_callback        = debug_cb,
		debug_user_data       = &cb_log,
		warn_missing_uniforms = true,
	})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil)
	testing.expect_value(t, ctx.limits.uniform_buffer_offset_alignment, i32(256))
	testing.expect_value(t, ctx.limits.max_uniform_block_size, i32(65536))
	testing.expect_value(t, oregl.gl_error_string(oregl.GL_INVALID_ENUM), "GL_INVALID_ENUM")
	testing.expect_value(t, oregl.check_gl_errors(ctx, "init"), oregl.GL_NO_ERROR)

	oregl.push_debug_group(ctx, "HardeningPass")
	testing.expect_value(t, ms.debug_group_pushes, 1)
	testing.expect_value(t, ms.debug_group_depth, 1)
	oregl.pop_debug_group(ctx)
	testing.expect_value(t, ms.debug_group_depth, 0)
	oregl.flush(ctx)
	oregl.finish(ctx)

	commented_src := "// leading comment\n/* block */\n#version 300 es\nprecision\nhighp float;\nvoid main(){}"
	gl_src := oregl.prepare_shader_source(commented_src, .OpenGL, context.allocator)
	defer delete(gl_src)
	testing.expect(t, strings.has_prefix(gl_src, "#version 330 core\n"))
	testing.expect(t, !strings.contains(gl_src, "#version 300 es"))
	testing.expect(t, !strings.contains(gl_src, "precision"))

	ext_src := "#extension GL_EXT_foo : require\nvoid main(){}"
	wgl_src := oregl.prepare_shader_source(ext_src, .WebGL2, context.allocator)
	defer delete(wgl_src)
	ext_idx := strings.index(wgl_src, "#extension GL_EXT_foo")
	prec_idx := strings.index(wgl_src, "precision highp float;")
	testing.expect(t, ext_idx > 0 && prec_idx > ext_idx)
	testing.expect(t, strings.contains(wgl_src, "precision highp isamplerCube;"))

	bad_def := [1]oregl.Shader_Define{{name = "BAD\nNAME", value = "1"}}
	_, bad_def_ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, defines = bad_def[:]})
	testing.expect(t, !bad_def_ok)

	vbo, vbo_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{target = .Array, size = 64})
	testing.expect(t, vbo_ok)
	testing.expect(t, oregl.buffer_is_valid(ctx, vbo))
	testing.expect(t, !oregl.buffer_copy(ctx, vbo, vbo, 0, 16, 32))
	testing.expect(t, oregl.buffer_copy(ctx, vbo, vbo, 0, 32, 32))

	ebo_u16, ebo_ok := oregl.elements_create_u16(ctx, []u16{0, 1, 2})
	testing.expect(t, ebo_ok)
	testing.expect(t, oregl.elements_is_valid(ctx, ebo_u16))
	testing.expect(t, !oregl.elements_update_slice(ctx, ebo_u16, []u32{0, 1, 2}))

	_, bad_vao_named := oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {{name = "a_pos", buffer = vbo, size = 2}},
	})
	testing.expect(t, !bad_vao_named)
	_, bad_vao_int := oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {{location = 0, buffer = vbo, size = 2, type = .F32, integer = true}},
	})
	testing.expect(t, !bad_vao_int)

	ebo_buf, eb_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{target = .Element_Array, size = 32})
	testing.expect(t, eb_ok)
	_, bad_vao_target := oregl.vao_create(ctx, oregl.VAO_Desc{
		attributes = {{location = 0, buffer = ebo_buf, size = 2}},
	})
	testing.expect(t, !bad_vao_target)

	tb, tb_ok := oregl.transient_buffer_create(ctx, 1024, .Uniform)
	testing.expect(t, tb_ok)
	tb_bytes: [16]byte
	_, off1, a1_ok := oregl.transient_alloc(ctx, &tb, tb_bytes[:], 16)
	_, off2, a2_ok := oregl.transient_alloc(ctx, &tb, tb_bytes[:], 16)
	testing.expect(t, a1_ok && a2_ok)
	testing.expect_value(t, off1, uintptr(0))
	testing.expect_value(t, off2, uintptr(256))
	oregl.transient_destroy(ctx, &tb)

	_, bad_int_lin := oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = 4,
		height     = 4,
		format     = .R32UI,
		min_filter = .Linear,
	})
	testing.expect(t, !bad_int_lin)

	_, bad_mip_flt := oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = 4,
		height     = 4,
		format     = .RGBA8,
		min_filter = .Linear_Mipmap_Linear,
	})
	testing.expect(t, !bad_mip_flt)

	_, bad_mag_flt := oregl.texture_create(ctx, oregl.Texture_Desc{
		width      = 4,
		height     = 4,
		format     = .RGBA8,
		mag_filter = .Linear_Mipmap_Linear,
	})
	testing.expect(t, !bad_mag_flt)

	small_px: [4]u8
	_, bad_short_data := oregl.texture_create(ctx, oregl.Texture_Desc{
		width  = 4,
		height = 4,
		format = .RGBA8,
		data   = small_px[:],
	})
	testing.expect(t, !bad_short_data)

	_, bad_samp_lod := oregl.sampler_create(ctx, oregl.Sampler_Desc{
		min_lod = f32(4.0),
		max_lod = f32(1.0),
	})
	testing.expect(t, !bad_samp_lod)

	att_tex, att_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 8, height = 8, format = .RGBA8})
	testing.expect(t, att_ok)
	ext_fb, ext_fb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width  = 8,
		height = 8,
		colors = {{texture = att_tex}},
	})
	testing.expect(t, ext_fb_ok)
	oregl.texture_destroy(ctx, att_tex)
	oregl.texture_destroy(ctx, att_tex)
	testing.expect(t, oregl.texture_is_valid(ctx, att_tex))
	testing.expect(t, !oregl.framebuffer_resize(ctx, ext_fb, 16, 16))
	oregl.framebuffer_destroy(ctx, ext_fb)
	testing.expect(t, !oregl.texture_is_valid(ctx, att_tex))

	_, bad_msaa_dtex := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width         = 8,
		height        = 8,
		depth         = true,
		depth_texture = true,
		samples       = 4,
	})
	testing.expect(t, !bad_msaa_dtex)

	cmd, cmd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
	})
	testing.expect(t, cmd_ok)

	bad_depth_args := oregl.Draw_Args{state = oregl.State_Overrides{depth = oregl.Depth_State{enable = true}}}
	testing.expect(t, !oregl.draw(ctx, cmd, bad_depth_args))
	bad_stencil_args := oregl.Draw_Args{state = oregl.State_Overrides{stencil = oregl.Stencil_State{enable = true}}}
	testing.expect(t, !oregl.draw(ctx, cmd, bad_stencil_args))
	bad_vp_args := oregl.Draw_Args{state = oregl.State_Overrides{viewport = oregl.Viewport_State{w = 0, h = 0, use_full_fb = false}}}
	testing.expect(t, !oregl.draw(ctx, cmd, bad_vp_args))

	bad_off_args := oregl.Draw_Args{offset = -1}
	testing.expect(t, !oregl.draw(ctx, cmd, bad_off_args))
	bad_inst_args := oregl.Draw_Args{instances = -2}
	testing.expect(t, !oregl.draw(ctx, cmd, bad_inst_args))
	oob_el_args := oregl.Draw_Args{elements = ebo_u16, offset = 2, count = 2}
	testing.expect(t, !oregl.draw(ctx, cmd, oob_el_args))

	stale_fb, sfb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 8, height = 8})
	testing.expect(t, sfb_ok)
	oregl.framebuffer_destroy(ctx, stale_fb)
	stale_fb_args := oregl.Draw_Args{state = oregl.State_Overrides{framebuffer = stale_fb}}
	testing.expect(t, !oregl.draw(ctx, cmd, stale_fb_args))

	oregl.scope_end(ctx)

	vert_scope_cmd, vs_ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, count = 3})
	frag_scope_cmd, fs_ok := oregl.command_create(ctx, oregl.Command_Desc{frag = MOCK_FRAG})
	testing.expect(t, vs_ok && fs_ok)
	local_u := [1]oregl.Uniform_Binding{{name = "u_color", value = [4]f32{1, 0, 0, 1}}}
	scope_args := oregl.Draw_Args{uniforms = local_u[:]}
	testing.expect(t, oregl.scope_begin(ctx, vert_scope_cmd, scope_args))
	local_u[0].name = "clobbered"
	testing.expect(t, oregl.scope_begin(ctx, frag_scope_cmd))
	testing.expect(t, oregl.draw_scoped(ctx))
	oregl.scope_end(ctx)
	oregl.scope_end(ctx)
	oregl.command_destroy(ctx, frag_scope_cmd)
	oregl.command_destroy(ctx, vert_scope_cmd)

	oregl.mock_register_active_uniform(ctx, "u_int", TEST_GL_INT, 1)
	oregl.mock_register_active_uniform(ctx, "u_arr", TEST_GL_FLOAT, 2)
	oregl.mock_register_active_uniform(ctx, "u_tex2d", TEST_GL_SAMPLER_2D, 1)
	oregl.mock_register_active_uniform(ctx, "u_shadow", TEST_GL_SAMPLER_2D_SHADOW, 1)
	oregl.mock_set_ubo_block_size(ctx, "BlockA", 64)
	oregl.mock_set_ubo_block_size(ctx, "BlockB", 64)

	icmd, icmd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT + " ",
		frag  = MOCK_FRAG + " ",
		count = 3,
	})
	testing.expect(t, icmd_ok)

	bad_u_type := oregl.Draw_Args{uniforms = {{name = "u_int", value = f32(1.0)}}}
	testing.expect(t, !oregl.draw(ctx, icmd, bad_u_type))
	good_u_type := oregl.Draw_Args{uniforms = {{name = "u_int", value = i32(1)}}}
	testing.expect(t, oregl.draw(ctx, icmd, good_u_type))

	bad_u_arr := oregl.Draw_Args{uniforms = {{name = "u_arr", value = []f32{1, 2, 3}}}}
	testing.expect(t, !oregl.draw(ctx, icmd, bad_u_arr))

	tex3d, t3_ok := oregl.texture_create(ctx, oregl.Texture_Desc{target = .Tex_3D, width = 2, height = 2, depth = 2, format = .RGBA8})
	testing.expect(t, t3_ok)
	bad_tex_target := oregl.Draw_Args{uniforms = {{name = "u_tex2d", value = tex3d}}}
	testing.expect(t, !oregl.draw(ctx, icmd, bad_tex_target))

	depth_no_cmp, dnc_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 4, format = .Depth24})
	testing.expect(t, dnc_ok)
	bad_shadow := oregl.Draw_Args{uniforms = {{name = "u_shadow", value = depth_no_cmp}}}
	testing.expect(t, !oregl.draw(ctx, icmd, bad_shadow))

	warn_before := cb_log.warnings
	miss_u := oregl.Draw_Args{uniforms = {{name = "missing_uniform", value = f32(1.0)}}}
	testing.expect(t, oregl.draw(ctx, icmd, miss_u))
	testing.expect_value(t, cb_log.warnings, warn_before + 1)

	ubo_buf, ubo_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{target = .Uniform, size = 512})
	testing.expect(t, ubo_ok)
	bad_ubo_align := oregl.Draw_Args{ubos = {{block_name = "BlockA", buffer = ubo_buf, offset = 16, size = 64}}}
	testing.expect(t, !oregl.draw(ctx, icmd, bad_ubo_align))
	bad_ubo_small := oregl.Draw_Args{ubos = {{block_name = "BlockA", buffer = ubo_buf, offset = 0, size = 32}}}
	testing.expect(t, !oregl.draw(ctx, icmd, bad_ubo_small))

	batch_ubos := [2]oregl.Draw_Args{
		{ubos = {{block_name = "BlockA", buffer = ubo_buf, offset = 0, size = 64}}},
		{ubos = {{block_name = "BlockB", buffer = ubo_buf, offset = 256, size = 64}}},
	}
	testing.expect(t, oregl.draw_batch(ctx, icmd, batch_ubos[:]))
	b_idx_a := u32(ms.ubo_name_map["BlockA"])
	b_idx_b := u32(ms.ubo_name_map["BlockB"])
	testing.expect(t, ms.last_ubo_bindings[b_idx_a] != ms.last_ubo_bindings[b_idx_b])

	oregl.mock_clear_active_uniforms(ctx)

	cpass, cpass_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = MOCK_FRAG})
	testing.expect(t, cpass_ok)
	testing.expect(t, !oregl.compute_pass_dispatch(ctx, cpass, {}))
	oregl.compute_pass_destroy(ctx, &cpass)

	_, bad_red_unorm := oregl.reduction_create(ctx, 4, 4, .Sum, .RGBA8)
	testing.expect(t, !bad_red_unorm)
	_, bad_red_int := oregl.reduction_create(ctx, 4, 4, .Max, .R32UI)
	testing.expect(t, !bad_red_int)

	_, bad_pp3d_2d := oregl.ping_pong_3d_create(ctx, oregl.Ping_Pong_3D_Desc{width = 4, height = 4, depth = 2, target = .Tex_2D})
	testing.expect(t, !bad_pp3d_2d)

	arb, arb_ok := oregl.async_readback_create(ctx, 4, 4, .RGBA8)
	testing.expect(t, arb_ok)
	arb_fb, arb_fb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .RGBA8})
	testing.expect(t, arb_fb_ok)
	testing.expect(t, oregl.async_readback_begin(ctx, &arb, arb_fb))
	testing.expect(t, oregl.async_readback_begin(ctx, &arb, arb_fb))
	testing.expect(t, !oregl.async_readback_begin(ctx, &arb, arb_fb))
	short_dst: [8]u8
	testing.expect(t, !oregl.async_readback_read(ctx, &arb, short_dst[:]))
	full_dst: [4 * 4 * 4]u8
	testing.expect(t, oregl.async_readback_read(ctx, &arb, full_dst[:]))
	testing.expect(t, oregl.async_readback_read(ctx, &arb, full_dst[:]))
	oregl.async_readback_destroy(ctx, &arb)
	oregl.framebuffer_destroy(ctx, arb_fb)

	f := oregl.fence_create(ctx)
	testing.expect(t, f != 0)
	testing.expect_value(t, ctx.stats.fence_count, 1)
	testing.expect(t, oregl.fence_is_signaled(ctx, f))
	oregl.fence_destroy(ctx, f)
	oregl.fence_destroy(ctx, f)
	testing.expect_value(t, ctx.stats.fence_count, 0)

	q, q_ok := oregl.query_create(ctx, .Any_Samples_Passed)
	testing.expect(t, q_ok)
	testing.expect(t, oregl.query_begin(ctx, q))
	_, q_premature := oregl.query_result(ctx, q)
	testing.expect(t, !q_premature)
	oregl.query_end(ctx, q)
	_, q_ready := oregl.query_result(ctx, q)
	testing.expect(t, q_ready)
	oregl.query_destroy(ctx, q)

	testing.expect(t, cb_log.errors > 0)
	testing.expect_value(t, ms.double_delete_count, 0)

	oregl.buffer_destroy(ctx, ubo_buf)
	oregl.texture_destroy(ctx, depth_no_cmp)
	oregl.texture_destroy(ctx, tex3d)
	oregl.command_destroy(ctx, icmd)
	oregl.command_destroy(ctx, cmd)
	oregl.buffer_destroy(ctx, ebo_buf)
	oregl.elements_destroy(ctx, ebo_u16)
	oregl.buffer_destroy(ctx, vbo)
}

@(test)
test_scatter_prefix_scan_and_float_blend_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend    = .Mock,
		width      = 64,
		height     = 64,
		validation = .Strict,
	})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil)
	testing.expect(t, ctx.limits.float_blend)

	f32_fb, f32_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 1, color_format = .RGBA32F})
	f16_fb, f16_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 1, color_format = .RGBA16F})
	int_fb, int_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 1, color_format = .R32UI})
	depth_fb, depth_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, no_color = true, depth = true})
	testing.expect(t, f32_ok && f16_ok && int_ok && depth_ok)

	blend_cmd, bc_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
		state = oregl.State_Overrides{blend = oregl.blend_additive()},
	})
	testing.expect(t, bc_ok)

	int_blend_args := oregl.Draw_Args{state = oregl.State_Overrides{framebuffer = int_fb}}
	testing.expect(t, !oregl.draw(ctx, blend_cmd, int_blend_args))

	f32_blend_args := oregl.Draw_Args{state = oregl.State_Overrides{framebuffer = f32_fb}}
	testing.expect(t, oregl.draw(ctx, blend_cmd, f32_blend_args))

	ctx.limits.float_blend = false
	testing.expect(t, !oregl.draw(ctx, blend_cmd, f32_blend_args))
	f16_blend_args := oregl.Draw_Args{state = oregl.State_Overrides{framebuffer = f16_fb}}
	testing.expect(t, oregl.draw(ctx, blend_cmd, f16_blend_args))
	ctx.limits.float_blend = true

	_, bad_sc_ok := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{vert = "", op = .Add})
	testing.expect(t, !bad_sc_ok)

	sc_add, sca_ok := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{vert = MOCK_VERT, op = .Add})
	sc_min, scm_ok := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{vert = MOCK_VERT, op = .Min})
	sc_max, scx_ok := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{vert = MOCK_VERT, op = .Max})
	sc_ow, sco_ok := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{vert = MOCK_VERT, op = .Overwrite})
	testing.expect(t, sca_ok && scm_ok && scx_ok && sco_ok)

	testing.expect(t, !oregl.scatter_pass_dispatch(ctx, sc_add, {}, 4))
	testing.expect(t, !oregl.scatter_pass_dispatch(ctx, sc_add, depth_fb, 4))
	testing.expect(t, !oregl.scatter_pass_dispatch(ctx, sc_add, f32_fb, -1))
	testing.expect(t, !oregl.scatter_pass_dispatch(ctx, sc_add, int_fb, 4))

	ctx.limits.float_blend = false
	testing.expect(t, !oregl.scatter_pass_dispatch(ctx, sc_add, f32_fb, 4))
	testing.expect(t, oregl.scatter_pass_dispatch(ctx, sc_add, f16_fb, 4))
	ctx.limits.float_blend = true

	draws_before := ms.draw_arrays_calls
	clears_before := ms.clear_calls
	testing.expect(t, oregl.scatter_pass_dispatch(ctx, sc_add, f32_fb, 0, clear_first = true))
	testing.expect_value(t, ms.draw_arrays_calls, draws_before)
	testing.expect_value(t, ms.clear_calls, clears_before + 1)

	vbo, vbo_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{target = .Array, size = 64})
	vao, vao_ok := oregl.vao_create(ctx, oregl.VAO_Desc{attributes = {{location = 0, buffer = vbo, size = 2}}})
	testing.expect(t, vbo_ok && vao_ok)
	testing.expect(t, oregl.scatter_pass_dispatch(ctx, sc_add, f32_fb, 8, vao = vao))
	testing.expect_value(t, ms.last_draw_mode, TEST_GL_POINTS)
	testing.expect_value(t, ms.last_draw_count, i32(8))

	testing.expect(t, oregl.scatter_pass_dispatch(ctx, sc_min, f16_fb, 4))
	testing.expect(t, oregl.scatter_pass_dispatch(ctx, sc_max, f32_fb, 4))
	testing.expect(t, oregl.scatter_pass_dispatch(ctx, sc_ow, int_fb, 4))

	_, bad_ps_dims := oregl.prefix_scan_create(ctx, 0, 4, .RGBA32F)
	_, bad_ps_unorm := oregl.prefix_scan_create(ctx, 4, 4, .RGBA8)
	_, bad_ps_int := oregl.prefix_scan_create(ctx, 4, 4, .R32UI)
	_, bad_ps_depth := oregl.prefix_scan_create(ctx, 4, 4, .Depth24)
	testing.expect(t, !bad_ps_dims && !bad_ps_unorm && !bad_ps_int && !bad_ps_depth)

	ps4x4, ps4_ok := oregl.prefix_scan_create(ctx, 4, 4, .R32F)
	ps1x1, ps1_ok := oregl.prefix_scan_create(ctx, 1, 1, .R32F)
	ps5x3, ps5_ok := oregl.prefix_scan_create(ctx, 5, 3, .RGBA32F)
	testing.expect(t, ps4_ok && ps1_ok && ps5_ok)

	tex4x4, t4_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 4, format = .R32F})
	tex1x1, t1_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 1, height = 1, format = .R32F})
	tex5x3, t5_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 5, height = 3, format = .RGBA32F})
	tex3d, t3_ok := oregl.texture_create(ctx, oregl.Texture_Desc{target = .Tex_3D, width = 4, height = 4, depth = 2, format = .R32F})
	tex_int, ti_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 4, format = .R32UI})
	testing.expect(t, t4_ok && t1_ok && t5_ok && t3_ok && ti_ok)

	_, bad_size := oregl.prefix_scan_run(ctx, &ps4x4, tex1x1)
	_, bad_3d := oregl.prefix_scan_run(ctx, &ps4x4, tex3d)
	_, bad_int_in := oregl.prefix_scan_run(ctx, &ps4x4, tex_int)
	testing.expect(t, !bad_size && !bad_3d && !bad_int_in)

	d0 := ms.draw_arrays_calls
	res4, r4_ok := oregl.prefix_scan_run(ctx, &ps4x4, tex4x4)
	testing.expect(t, r4_ok && res4.id != 0)
	testing.expect_value(t, ms.draw_arrays_calls - d0, 4)
	testing.expect_value(t, oregl.prefix_scan_result_texture(ctx, &ps4x4), res4)
	testing.expect(t, oregl.prefix_scan_result_fbo(&ps4x4).id != 0)

	d1 := ms.draw_arrays_calls
	res1, r1_ok := oregl.prefix_scan_run(ctx, &ps1x1, tex1x1)
	testing.expect(t, r1_ok && res1.id != 0)
	testing.expect_value(t, ms.draw_arrays_calls - d1, 1)

	d5 := ms.draw_arrays_calls
	res5, r5_ok := oregl.prefix_scan_run(ctx, &ps5x3, tex5x3)
	testing.expect(t, r5_ok && res5.id != 0)
	testing.expect_value(t, ms.draw_arrays_calls - d5, 4)

	testing.expect_value(t, ms.double_delete_count, 0)

	oregl.texture_destroy(ctx, tex_int)
	oregl.texture_destroy(ctx, tex3d)
	oregl.texture_destroy(ctx, tex5x3)
	oregl.texture_destroy(ctx, tex1x1)
	oregl.texture_destroy(ctx, tex4x4)
	oregl.prefix_scan_destroy(ctx, &ps5x3)
	oregl.prefix_scan_destroy(ctx, &ps1x1)
	oregl.prefix_scan_destroy(ctx, &ps4x4)
	oregl.vao_destroy(ctx, vao)
	oregl.buffer_destroy(ctx, vbo)
	oregl.scatter_pass_destroy(ctx, &sc_ow)
	oregl.scatter_pass_destroy(ctx, &sc_max)
	oregl.scatter_pass_destroy(ctx, &sc_min)
	oregl.scatter_pass_destroy(ctx, &sc_add)
	oregl.command_destroy(ctx, blend_cmd)
	oregl.framebuffer_destroy(ctx, depth_fb)
	oregl.framebuffer_destroy(ctx, int_fb)
	oregl.framebuffer_destroy(ctx, f16_fb)
	oregl.framebuffer_destroy(ctx, f32_fb)
}

@(test)
test_half_float_and_compressed_extension_limits_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend    = .Mock,
		width      = 64,
		height     = 64,
		validation = .Strict,
	})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	testing.expect(t, ctx.limits.color_buffer_float)
	testing.expect(t, ctx.limits.color_buffer_half_float)
	testing.expect(t, ctx.limits.compressed_texture_s3tc)
	testing.expect(t, ctx.limits.compressed_texture_etc)
	testing.expect(t, ctx.limits.compressed_texture_astc)

	ctx.limits.color_buffer_float = false
	ctx.limits.color_buffer_half_float = true
	f16_fb, f16_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .RGBA16F})
	testing.expect(t, f16_ok)
	f16_rb, f16_rb_ok := oregl.renderbuffer_create(ctx, oregl.Renderbuffer_Desc{width = 4, height = 4, format = .RGBA16F})
	testing.expect(t, f16_rb_ok)
	_, r16_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .R16F})
	_, rg16_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .RG16F})
	_, f32_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .RGBA32F})
	_, r11_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .R11F_G11F_B10F})
	_, f32_rb_ok := oregl.renderbuffer_create(ctx, oregl.Renderbuffer_Desc{width = 4, height = 4, format = .RGBA32F})
	testing.expect(t, !r16_ok && !rg16_ok && !f32_ok && !r11_ok && !f32_rb_ok)
	oregl.renderbuffer_destroy(ctx, f16_rb)
	oregl.framebuffer_destroy(ctx, f16_fb)

	ctx.limits.color_buffer_half_float = false
	_, f16_denied_fb := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 4, height = 4, color_format = .RGBA16F})
	_, f16_denied_rb := oregl.renderbuffer_create(ctx, oregl.Renderbuffer_Desc{width = 4, height = 4, format = .RGBA16F})
	testing.expect(t, !f16_denied_fb && !f16_denied_rb)
	ctx.limits.color_buffer_float = true
	ctx.limits.color_buffer_half_float = true

	block8 := [8]byte{1, 2, 3, 4, 5, 6, 7, 8}
	block16 := [16]byte{1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16}

	bc1_tex, bc1_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 4, format = .BC1_RGBA, data = block8[:]})
	etc_tex, etc_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 4, format = .ETC2_RGB8, data = block8[:]})
	astc_tex, astc_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 4, format = .ASTC_4x4, data = block16[:]})
	testing.expect(t, bc1_ok && etc_ok && astc_ok)
	oregl.texture_destroy(ctx, astc_tex)
	oregl.texture_destroy(ctx, etc_tex)
	oregl.texture_destroy(ctx, bc1_tex)

	ctx.limits.compressed_texture_s3tc = false
	_, bc1_denied := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 4, format = .BC1_RGB, data = block8[:]})
	_, bc3_denied := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 4, format = .BC3_RGBA, data = block16[:]})
	testing.expect(t, !bc1_denied && !bc3_denied)
	ctx.limits.compressed_texture_s3tc = true

	ctx.limits.compressed_texture_etc = false
	_, etc_denied := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 4, format = .ETC2_RGBA8, data = block16[:]})
	testing.expect(t, !etc_denied)
	ctx.limits.compressed_texture_etc = true

	ctx.limits.compressed_texture_astc = false
	_, astc_denied := oregl.texture_create(ctx, oregl.Texture_Desc{width = 4, height = 4, format = .ASTC_4x4, data = block16[:]})
	testing.expect(t, !astc_denied)
	ctx.limits.compressed_texture_astc = true

	arr_tex, arr_ok := oregl.texture_create(ctx, oregl.Texture_Desc{
		target = .Tex_2D_Array,
		width  = 4,
		height = 4,
		depth  = 2,
		format = .ETC2_RGB8,
		data   = block16[:],
	})
	testing.expect(t, arr_ok)
	sub_ok := oregl.texture_subimage(ctx, arr_tex, block8[:], x = 0, y = 0, w = 4, h = 4, z = 1, d = 1)
	testing.expect(t, sub_ok)
	pbo, pbo_ok := oregl.buffer_create_slice(ctx, block8[:], .Pixel_Unpack, .Stream_Draw)
	testing.expect(t, pbo_ok)
	pbo_sub_ok := oregl.texture_subimage_from_buffer(ctx, arr_tex, pbo, byte_offset = 0, x = 0, y = 0, w = 4, h = 4, z = 1, d = 1, image_size = len(block8))
	testing.expect(t, pbo_sub_ok)
	oregl.buffer_destroy(ctx, pbo)
	oregl.texture_destroy(ctx, arr_tex)
}

@(test)
test_reduction_gpu_and_async_readback_context_loss_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend    = .Mock,
		width      = 64,
		height     = 64,
		validation = .Strict,
	})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil)

	red, rok := oregl.reduction_create(ctx, 8, 8, .Sum, .RGBA32F)
	tex, tok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 8, height = 8, format = .RGBA32F})
	rb, rbok := oregl.async_readback_create(ctx, 1, 1, .RGBA32F)
	testing.expect(t, rok && tok && rbok)
	defer oregl.reduction_destroy(ctx, &red)
	defer oregl.texture_destroy(ctx, tex)
	defer oregl.async_readback_destroy(ctx, &rb)

	d0 := ms.draw_arrays_calls
	res_fbo, gok := oregl.reduction_run_gpu(ctx, &red, tex)
	testing.expect(t, gok && res_fbo.id != 0)
	testing.expect_value(t, res_fbo, oregl.reduction_result_fbo(&red))
	testing.expect(t, oregl.reduction_result_texture(ctx, &red).id != 0)
	testing.expect(t, ms.draw_arrays_calls > d0)

	testing.expect(t, oregl.async_readback_begin(ctx, &rb, res_fbo))
	testing.expect(t, oregl.async_readback_begin(ctx, &rb, res_fbo))
	testing.expect_value(t, rb.count, 2)

	errs_before := ctx.stats.error_count
	warns_before := ctx.stats.warning_count

	oregl.notify_context_lost(ctx)
	oregl.notify_context_restored(ctx)

	out_px: [4]f32
	testing.expect(t, !oregl.async_readback_poll(ctx, &rb, slice.to_bytes(out_px[:])))
	testing.expect_value(t, rb.count, 0)
	testing.expect_value(t, ctx.stats.error_count, errs_before)
	testing.expect_value(t, ctx.stats.warning_count, warns_before)
	testing.expect_value(t, ctx.stats.fence_count, 0)

	testing.expect(t, oregl.async_readback_begin(ctx, &rb, res_fbo))
	testing.expect(t, oregl.async_readback_poll(ctx, &rb, slice.to_bytes(out_px[:])))
	testing.expect_value(t, rb.count, 0)

	testing.expect_value(t, oregl.buffer_usage(ctx, rb.pbos[0]), oregl.Buffer_Usage.Stream_Read)

	prev_wgl2 := ctx.limits.is_webgl2
	ctx.limits.is_webgl2 = true
	wrb, wrbok := oregl.async_readback_create(ctx, 1, 1, .RGBA32F)
	testing.expect(t, wrbok)
	testing.expect_value(t, oregl.buffer_usage(ctx, wrb.pbos[0]), oregl.Buffer_Usage.Stream_Copy)
	oregl.async_readback_destroy(ctx, &wrb)
	ctx.limits.is_webgl2 = prev_wgl2

	q, qok := oregl.query_create(ctx, .Any_Samples_Passed_Conservative)
	testing.expect(t, qok)
	defer oregl.query_destroy(ctx, q)
	testing.expect(t, !oregl.query_is_pending(ctx, q))
	testing.expect(t, oregl.query_begin(ctx, q))
	testing.expect(t, oregl.query_is_pending(ctx, q))
	testing.expect(t, oregl.query_end(ctx, q))
	testing.expect(t, oregl.query_is_pending(ctx, q))
	qval, qvok := oregl.query_result(ctx, q)
	testing.expect(t, qvok && qval == 1)
	testing.expect(t, !oregl.query_is_pending(ctx, q))

	testing.expect(t, oregl.query_begin(ctx, q))
	testing.expect(t, oregl.query_end(ctx, q))
	testing.expect(t, oregl.query_is_pending(ctx, q))
	oregl.notify_context_lost(ctx)
	testing.expect(t, !oregl.query_is_pending(ctx, q))
	oregl.notify_context_restored(ctx)
	testing.expect(t, !oregl.query_is_pending(ctx, q))
	testing.expect(t, oregl.query_begin(ctx, q))
	testing.expect(t, oregl.query_end(ctx, q))
	testing.expect(t, oregl.query_is_pending(ctx, q))
	_, qvok2 := oregl.query_result(ctx, q)
	testing.expect(t, qvok2)
	testing.expect(t, !oregl.query_is_pending(ctx, q))

	testing.expect_value(t, ms.double_delete_count, 0)
}

@(test)
test_qol_includes_ubo_pass_and_reload_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend    = .Mock,
		width      = 64,
		height     = 64,
		validation = .Strict,
	})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)

	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil)

	testing.expect(t, !oregl.shader_register_include(ctx, "", "x"))
	testing.expect(t, !oregl.shader_register_include(ctx, "bad\"name", "x"))
	testing.expect(t, oregl.shader_register_include(ctx, "leaf.glsl", "vec4 leaf_col() { return vec4(1.0, 0.0, 0.0, 1.0); }"))
	testing.expect(t, oregl.shader_register_include(ctx, "mid.glsl", "#include \"leaf.glsl\"\nvec4 mid_col() { return leaf_col(); }"))

	frag_with_inc := "#version 300 es\nprecision highp float;\n/*\n#include \"commented_out.glsl\"\n*/\n#include \"mid.glsl\"\nout vec4 o_col;\nvoid main() { o_col = mid_col(); }\n"
	cmd_inc, ci_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = frag_with_inc,
		count = 3,
	})
	testing.expect(t, ci_ok)
	defer oregl.command_destroy(ctx, cmd_inc)

	_, miss_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = "#version 300 es\n#include \"does_not_exist.glsl\"\nvoid main() {}\n",
		count = 3,
	})
	testing.expect(t, !miss_ok)

	testing.expect(t, oregl.shader_register_include(ctx, "cyc_a.glsl", "#include \"cyc_b.glsl\""))
	testing.expect(t, oregl.shader_register_include(ctx, "cyc_b.glsl", "#include \"cyc_a.glsl\""))
	_, cyc_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = "#version 300 es\n#include \"cyc_a.glsl\"\nvoid main() {}\n",
		count = 3,
	})
	testing.expect(t, !cyc_ok)
	oregl.shader_unregister_include(ctx, "cyc_a.glsl")
	oregl.shader_unregister_include(ctx, "cyc_b.glsl")

	testing.expect(t, oregl.shader_register_include(ctx, "leaf.glsl", "vec4 leaf_col() { return vec4(0.0, 1.0, 0.0, 1.0); }"))
	reloaded, failed := oregl.shader_reload_all_using_includes(ctx)
	testing.expect_value(t, reloaded, 1)
	testing.expect_value(t, failed, 0)

	progs_before := ctx.stats.program_count
	ms.fail_next_compile = true
	testing.expect(t, !oregl.command_reload_shader(ctx, cmd_inc, frag = "#version 300 es\nbroken"))
	testing.expect_value(t, ctx.stats.program_count, progs_before)
	testing.expect(t, oregl.draw(ctx, cmd_inc))

	testing.expect(t, oregl.command_reload_shader(ctx, cmd_inc, frag = MOCK_FRAG))
	testing.expect(t, oregl.draw(ctx, cmd_inc))

	oregl.shader_clear_includes(ctx)
	oregl.notify_context_lost(ctx)
	oregl.notify_context_restored(ctx)
	testing.expect(t, oregl.draw(ctx, cmd_inc))

	ubo_tb, utb_ok := oregl.transient_buffer_create(ctx, 4096, .Uniform)
	arr_tb, atb_ok := oregl.transient_buffer_create(ctx, 4096, .Array)
	testing.expect(t, utb_ok && atb_ok)
	defer oregl.transient_destroy(ctx, &ubo_tb)
	defer oregl.transient_destroy(ctx, &arr_tb)

	Test_UBO :: struct {
		a: [4]f32,
		b: [4]f32,
	}
	u_data := Test_UBO{a = {1, 2, 3, 4}, b = {5, 6, 7, 8}}
	_, bad_target := oregl.transient_alloc_ubo(ctx, &arr_tb, "TestUBO", &u_data)
	testing.expect(t, !bad_target)

	u1, u1_ok := oregl.transient_alloc_ubo(ctx, &ubo_tb, "TestUBO", &u_data)
	u2, u2_ok := oregl.transient_alloc_ubo(ctx, &ubo_tb, "TestUBO", &u_data)
	testing.expect(t, u1_ok && u2_ok)
	testing.expect_value(t, u1.offset, 0)
	testing.expect_value(t, u1.size, size_of(Test_UBO))
	align := max(16, int(ctx.limits.uniform_buffer_offset_alignment))
	testing.expect(t, u2.offset >= size_of(Test_UBO) && (u2.offset % align) == 0)

	msaa_fb, mfb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 32, height = 32, color_format = .RGBA8, samples = 4, depth = true})
	res_fb, rfb_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 32, height = 32, color_format = .RGBA8})
	testing.expect(t, mfb_ok && rfb_ok)
	defer oregl.framebuffer_destroy(ctx, res_fb)
	defer oregl.framebuffer_destroy(ctx, msaa_fb)

	testing.expect(t, !oregl.pass_begin(ctx, oregl.Pass_Desc{framebuffer = msaa_fb, resolve_fbo = msaa_fb}))

	clears0 := ms.clear_calls
	blits0 := ms.blit_calls
	inv0 := ms.invalidate_calls
	dbg0 := ms.debug_group_pushes

	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer      = msaa_fb,
		clear_color      = [4]f32{0.1, 0.2, 0.3, 1.0},
		clear_depth      = 1.0,
		resolve_fbo      = res_fb,
		invalidate_depth = true,
		debug_label      = "msaa_pass",
	}))
	testing.expect(t, oregl.draw(ctx, cmd_inc))
	oregl.pass_end(ctx)

	testing.expect_value(t, ms.clear_calls, clears0 + 1)
	testing.expect_value(t, ms.blit_calls, blits0 + 1)
	testing.expect_value(t, ms.invalidate_calls, inv0 + 1)
	testing.expect_value(t, ms.debug_group_pushes, dbg0 + 1)
	testing.expect_value(t, ms.debug_group_depth, 0)
	testing.expect_value(t, ctx.pass_depth, 0)
	testing.expect_value(t, ms.double_delete_count, 0)
}

@(test)
test_qol_audit_edge_cases_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend    = .Mock,
		width      = 64,
		height     = 64,
		validation = .Strict,
	})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)
	ms := oregl.mock_state(ctx)

	u32_fb, u32_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 16,
		height       = 16,
		color_format = .R32UI,
		depth        = true,
	})
	i32_fb, i32_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 16,
		height       = 16,
		color_format = .R32I,
	})
	mrt_fb, mrt_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width         = 16,
		height        = 16,
		color_formats = []oregl.Texture_Format{.RGBA8, .R32UI},
	})
	testing.expect(t, u32_ok && i32_ok && mrt_ok)
	defer oregl.framebuffer_destroy(ctx, u32_fb)
	defer oregl.framebuffer_destroy(ctx, i32_fb)
	defer oregl.framebuffer_destroy(ctx, mrt_fb)

	testing.expect(t, !oregl.pass_begin(ctx, oregl.Pass_Desc{clear_color_u32 = [4]u32{1, 0, 0, 0}}))
	testing.expect(t, !oregl.pass_begin(ctx, oregl.Pass_Desc{clear_color_i32 = [4]i32{-1, 0, 0, 0}}))
	testing.expect(t, !oregl.pass_begin(ctx, oregl.Pass_Desc{framebuffer = u32_fb, clear_color = [4]f32{0, 0, 0, 1}}))
	testing.expect(t, !oregl.pass_begin(ctx, oregl.Pass_Desc{framebuffer = u32_fb, clear_color_i32 = [4]i32{1, 0, 0, 0}}))
	testing.expect(t, !oregl.pass_begin(ctx, oregl.Pass_Desc{framebuffer = i32_fb, clear_color_u32 = [4]u32{1, 0, 0, 0}}))
	testing.expect_value(t, ctx.pass_depth, 0)

	mixed_clears_before := ms.clear_calls
	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{framebuffer = mrt_fb, clear_color = [4]f32{0, 0, 0, 1}}))
	oregl.pass_end(ctx)
	testing.expect_value(t, ms.clear_calls, mixed_clears_before + 1)

	clears_before := ms.clear_calls
	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer     = u32_fb,
		clear_color_u32 = [4]u32{42, 0, 0, 0},
		clear_depth     = 1.0,
	}))
	oregl.pass_end(ctx)
	testing.expect(t, ms.clear_calls >= clears_before + 2)

	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer     = i32_fb,
		clear_color_i32 = [4]i32{-7, 0, 0, 0},
	}))
	oregl.pass_end(ctx)

	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer     = mrt_fb,
		clear_color     = [4]f32{0.2, 0.3, 0.4, 1.0},
		clear_color_u32 = [4]u32{99, 0, 0, 0},
	}))
	oregl.pass_end(ctx)

	temp_msaa, tm_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 16,
		height       = 16,
		color_format = .RGBA8,
		samples      = 4,
		depth        = true,
	})
	temp_res, tr_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 16,
		height       = 16,
		color_format = .RGBA8,
	})
	testing.expect(t, tm_ok && tr_ok)
	blits_before := ms.blit_calls
	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer      = temp_msaa,
		clear_color      = [4]f32{0, 0, 0, 1},
		resolve_fbo      = temp_res,
		invalidate_depth = true,
	}))
	oregl.framebuffer_destroy(ctx, temp_res)
	oregl.pass_end(ctx)
	testing.expect_value(t, ms.blit_calls, blits_before)
	testing.expect_value(t, ctx.pass_depth, 0)
	oregl.framebuffer_destroy(ctx, temp_msaa)

	testing.expect(t, oregl.shader_register_include(ctx, "scope_leaf.glsl", "vec4 leaf_color() { return vec4(1.0, 0.0, 0.0, 1.0); }\n"))
	defer oregl.shader_clear_includes(ctx)

	trailing_comment_vert := "#version 300 es\n#include \"scope_leaf.glsl\" /* start comment\n#include \"missing_in_trailing_comment.glsl\"\nend comment */\nvoid main() { gl_Position = vec4(0.0); }\n"
	tc_cmd, tc_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = trailing_comment_vert,
		frag  = "#version 300 es\nprecision mediump float;\nout vec4 o; void main() { o = vec4(1.0); }\n",
		count = 3,
	})
	testing.expect(t, tc_ok)
	oregl.command_destroy(ctx, tc_cmd)

	scope_vert, sv_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert = "#version 300 es\nvoid main() { gl_Position = vec4(0.0); }\n",
	})
	child_frag, cf_ok := oregl.command_create(ctx, oregl.Command_Desc{
		frag  = "#version 300 es\nprecision mediump float;\n#include \"scope_leaf.glsl\"\nout vec4 o; void main() { o = leaf_color(); }\n",
		count = 3,
	})
	testing.expect(t, sv_ok && cf_ok)
	defer oregl.command_destroy(ctx, child_frag)
	defer oregl.command_destroy(ctx, scope_vert)

	testing.expect(t, oregl.scope_begin(ctx, scope_vert))
	testing.expect(t, oregl.draw(ctx, child_frag))
	ids_after_first := ms.next_id
	live_after_first := ms.live_programs
	testing.expect(t, oregl.draw(ctx, child_frag))
	testing.expect_value(t, ms.next_id, ids_after_first)
	testing.expect_value(t, ms.live_programs, live_after_first)
	oregl.scope_end(ctx)

	testing.expect(t, oregl.shader_register_include(ctx, "scope_leaf.glsl", "vec4 leaf_color() { return vec4(0.0, 1.0, 0.0, 1.0); }\n"))
	reloaded_inc, failed_inc := oregl.shader_reload_all_using_includes(ctx)
	testing.expect_value(t, reloaded_inc, 1)
	testing.expect_value(t, failed_inc, 0)

	testing.expect(t, oregl.scope_begin(ctx, scope_vert))
	testing.expect(t, oregl.draw(ctx, child_frag))
	testing.expect(t, ms.next_id > ids_after_first)
	ids_after_inc_reload := ms.next_id
	testing.expect(t, oregl.draw(ctx, child_frag))
	testing.expect_value(t, ms.next_id, ids_after_inc_reload)
	oregl.scope_end(ctx)

	testing.expect(t, !oregl.command_reload_shader(ctx, child_frag, frag = "#version 300 es\n#include \"does_not_exist.glsl\"\nvoid main() {}\n"))
	testing.expect(t, oregl.command_reload_shader(ctx, scope_vert, vert = "#version 300 es\nvoid main() { gl_Position = vec4(0.5); }\n"))
	testing.expect(t, oregl.scope_begin(ctx, scope_vert))
	testing.expect(t, oregl.draw(ctx, child_frag))
	testing.expect(t, ms.next_id > ids_after_inc_reload)
	oregl.scope_end(ctx)

	testing.expect(t, oregl.shader_register_include(ctx, "tf_inc.glsl", "float tf_delta() { return 1.0; }\n"))
	tf_vert := "#version 300 es\n#include \"tf_inc.glsl\"\nin float a_val;\nout float v_out;\nvoid main() { v_out = a_val + tf_delta(); }\n"
	tf, tf_ok := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert           = tf_vert,
		varyings       = []string{"v_out"},
		mode           = .Interleaved,
		element_count  = 4,
		element_stride = 4,
		attributes     = []oregl.Attribute_Desc{{name = "a_val", size = 1, stride = 4}},
	})
	testing.expect(t, tf_ok)
	defer oregl.tf_ping_pong_destroy(ctx, &tf)
	testing.expect(t, oregl.tf_ping_pong_step(ctx, &tf))
	old_tf_prog := tf.program_idx

	testing.expect(t, oregl.shader_register_include(ctx, "tf_inc.glsl", "float tf_delta() { return 2.0; }\n"))
	testing.expect(t, oregl.tf_ping_pong_reload_shader(ctx, &tf))
	testing.expect(t, tf.program_idx != old_tf_prog)
	testing.expect(t, oregl.tf_ping_pong_step(ctx, &tf))

	prog_before_fail := tf.program_idx
	ms.fail_next_compile = true
	testing.expect(t, !oregl.tf_ping_pong_reload_shader(ctx, &tf, "#version 300 es\nbroken"))
	testing.expect_value(t, tf.program_idx, prog_before_fail)
	testing.expect(t, oregl.tf_ping_pong_step(ctx, &tf))

	ms.attrib_name_map["a_val"] = -1
	testing.expect(t, !oregl.tf_ping_pong_reload_shader(ctx, &tf, "#version 300 es\nin float a_other; out float v_out; void main() { v_out = a_other; }\n"))
	testing.expect_value(t, tf.program_idx, prog_before_fail)
	testing.expect(t, oregl.tf_ping_pong_step(ctx, &tf))

	testing.expect_value(t, ms.double_delete_count, 0)
}

@(test)
test_shader_pipeline_google_include_and_watcher_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend    = .Mock,
		width      = 64,
		height     = 64,
		validation = .Strict,
	})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)
	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil)

	src_es := "#version 300 es\n#extension GL_GOOGLE_include_directive : enable\n#extension GL_OES_standard_derivatives : enable\nprecision highp float;\nout vec4 o; void main() { o = vec4(1.0); }\n"
	wgl_es := oregl.prepare_shader_source(src_es, .WebGL2, ctx.allocator)
	defer delete(wgl_es, ctx.allocator)
	testing.expect(t, !strings.contains(wgl_es, "GL_GOOGLE_include_directive"))
	testing.expect(t, strings.contains(wgl_es, "GL_OES_standard_derivatives"))

	gl_es := oregl.prepare_shader_source(src_es, .OpenGL, ctx.allocator)
	defer delete(gl_es, ctx.allocator)
	testing.expect(t, !strings.contains(gl_es, "GL_GOOGLE_include_directive"))
	testing.expect(t, strings.contains(gl_es, "GL_OES_standard_derivatives"))
	testing.expect(t, strings.has_prefix(gl_es, "#version 330 core\n"))

	src_vless := "#extension GL_GOOGLE_include_directive : require\n#extension GL_OES_standard_derivatives : enable\nout vec4 o; void main() { o = vec4(1.0); }\n"
	wgl_vless := oregl.prepare_shader_source(src_vless, .WebGL2, ctx.allocator)
	defer delete(wgl_vless, ctx.allocator)
	testing.expect(t, !strings.contains(wgl_vless, "GL_GOOGLE_include_directive"))
	testing.expect(t, strings.contains(wgl_vless, "GL_OES_standard_derivatives"))

	tdir, td_err := os.temp_dir(ctx.allocator)
	testing.expect(t, td_err == nil)
	defer delete(tdir, ctx.allocator)
	inc_path := fmt.aprintf("%s/oregl_watch_inc_test.glsl", tdir, allocator = ctx.allocator)
	frag_path := fmt.aprintf("%s/oregl_watch_cmd_test.frag", tdir, allocator = ctx.allocator)
	tf_path := fmt.aprintf("%s/oregl_watch_tf_test.vert", tdir, allocator = ctx.allocator)
	defer delete(inc_path, ctx.allocator)
	defer delete(frag_path, ctx.allocator)
	defer delete(tf_path, ctx.allocator)
	defer os.remove(inc_path)
	defer os.remove(frag_path)
	defer os.remove(tf_path)

	inc_v1 := "vec4 w_tint() { return vec4(1.0, 0.0, 0.0, 1.0); }\n"
	frag_v1 := "#version 300 es\n#extension GL_GOOGLE_include_directive : enable\nprecision highp float;\n#include \"w_inc.glsl\"\nout vec4 o; void main() { o = w_tint(); }\n"
	tf_v1 := "#version 300 es\n#extension GL_GOOGLE_include_directive : enable\n#include \"w_inc.glsl\"\nlayout(location = 0) in float a_x;\nout float v_x;\nvoid main() { v_x = a_x + w_tint().x; }\n"

	testing.expect(t, os.write_entire_file_from_string(inc_path, inc_v1) == nil)
	testing.expect(t, os.write_entire_file_from_string(frag_path, frag_v1) == nil)
	testing.expect(t, os.write_entire_file_from_string(tf_path, tf_v1) == nil)

	testing.expect(t, oregl.shader_register_include(ctx, "w_inc.glsl", inc_v1))
	defer oregl.shader_unregister_include(ctx, "w_inc.glsl")

	cmd, cmd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = oregl.GPGPU_FULLSCREEN_VERT,
		frag  = frag_v1,
		count = 3,
	})
	testing.expect(t, cmd_ok)
	defer oregl.command_destroy(ctx, cmd)

	cpass, cp_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{frag = frag_v1})
	testing.expect(t, cp_ok)
	defer oregl.compute_pass_destroy(ctx, &cpass)

	tf, tf_ok := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert           = tf_v1,
		varyings       = []string{"v_x"},
		mode           = .Interleaved,
		element_count  = 4,
		element_stride = 4,
		attributes     = []oregl.Attribute_Desc{{location = 0, size = 1, stride = 4}},
	})
	testing.expect(t, tf_ok)
	defer oregl.tf_ping_pong_destroy(ctx, &tf)

	w := oregl.shader_watcher_init(ctx, 0.1)
	defer oregl.shader_watcher_destroy(&w)
	testing.expect(t, oregl.shader_watcher_watch_include(&w, "w_inc.glsl", inc_path))
	testing.expect(t, oregl.shader_watcher_watch_command(&w, cmd, "", frag_path))
	testing.expect(t, oregl.shader_watcher_watch_compute_pass(&w, cpass, frag_path))
	testing.expect(t, oregl.shader_watcher_watch_tf(&w, &tf, tf_path))

	r0, f0 := oregl.shader_watcher_poll(&w, 0.2)
	testing.expect_value(t, r0, 0)
	testing.expect_value(t, f0, 0)

	inc_v2 := "vec4 w_tint() { return vec4(0.0, 1.0, 0.0, 1.0); }\n"
	testing.expect(t, os.write_entire_file_from_string(inc_path, inc_v2) == nil)
	t1 := time.time_add(time.now(), 2 * time.Second)
	testing.expect(t, os.chtimes(inc_path, t1, t1) == nil)

	r1, f1 := oregl.shader_watcher_poll(&w, 0.2)
	testing.expect_value(t, r1, 3)
	testing.expect_value(t, f1, 0)

	r1_repeat, f1_repeat := oregl.shader_watcher_poll(&w, 0.2)
	testing.expect_value(t, r1_repeat, 0)
	testing.expect_value(t, f1_repeat, 0)

	frag_v2 := "#version 300 es\n#extension GL_GOOGLE_include_directive : enable\nprecision highp float;\n#include \"w_inc.glsl\"\nout vec4 o; void main() { o = w_tint() * 0.5; }\n"
	testing.expect(t, os.write_entire_file_from_string(frag_path, frag_v2) == nil)
	t2 := time.time_add(time.now(), 4 * time.Second)
	testing.expect(t, os.chtimes(frag_path, t2, t2) == nil)
	ms.fail_next_compile = true
	r2, f2 := oregl.shader_watcher_poll(&w, 0.2)
	testing.expect_value(t, r2, 1)
	testing.expect_value(t, f2, 1)

	r2_repeat, f2_repeat := oregl.shader_watcher_poll(&w, 0.2)
	testing.expect_value(t, r2_repeat, 0)
	testing.expect_value(t, f2_repeat, 0)

	frag_v3 := "#version 300 es\n#extension GL_GOOGLE_include_directive : enable\nprecision highp float;\n#include \"w_inc.glsl\"\nout vec4 o; void main() { o = w_tint() * 0.25; }\n"
	testing.expect(t, os.write_entire_file_from_string(frag_path, frag_v3) == nil)
	t3 := time.time_add(time.now(), 6 * time.Second)
	testing.expect(t, os.chtimes(frag_path, t3, t3) == nil)
	r3, f3 := oregl.shader_watcher_poll(&w, 0.2)
	testing.expect_value(t, r3, 2)
	testing.expect_value(t, f3, 0)

	testing.expect_value(t, ms.double_delete_count, 0)
}

@(test)
test_api_qol_wave2_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend    = .Mock,
		width      = 128,
		height     = 128,
		validation = .Strict,
	})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)
	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil)

	testing.expect(t, !oregl.framebuffer_is_valid(ctx, {}))

	last_dbg_cat := oregl.Debug_Category.Validation
	dbg_cb :: proc(ctx: ^oregl.Context, sev: oregl.Debug_Severity, cat: oregl.Debug_Category, msg: string, user_data: rawptr) {
		p := cast(^oregl.Debug_Category)user_data
		if sev == .Error {
			p^ = cat
		}
	}
	oregl.set_debug_callback(ctx, dbg_cb, &last_dbg_cat)
	ms.fail_next_compile = true
	_, bad_cmd_ok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG})
	testing.expect(t, !bad_cmd_ok)
	testing.expect_value(t, last_dbg_cat, oregl.Debug_Category.Shader)
	oregl.set_debug_callback(ctx, nil, nil)

	labels_before := ms.label_calls
	Test_UBO :: struct {
		color: [4]f32,
	}
	ubo_v := Test_UBO{color = {0.2, 0.4, 0.6, 1.0}}
	ubo_buf, uok := oregl.buffer_create_value(ctx, &ubo_v, .Uniform, .Dynamic_Draw, label = "w2_ubo")
	testing.expect(t, uok)
	defer oregl.buffer_destroy(ctx, ubo_buf)
	testing.expect_value(t, oregl.buffer_usage(ctx, ubo_buf), oregl.Buffer_Usage.Dynamic_Draw)
	ubo_v.color = {0.9, 0.1, 0.2, 1.0}
	testing.expect(t, oregl.buffer_subdata_value(ctx, ubo_buf, &ubo_v))
	ubo_read: [1]Test_UBO
	testing.expect(t, oregl.buffer_read_slice(ctx, ubo_buf, ubo_read[:]))

	el_idx := [3]u16{0, 1, 2}
	el_h, eok := oregl.elements_create_u16(ctx, el_idx[:], label = "w2_ebo")
	testing.expect(t, eok)
	defer oregl.elements_destroy(ctx, el_h)

	px_init := [4][4]u8{{255, 0, 0, 255}, {0, 255, 0, 255}, {0, 0, 255, 255}, {255, 255, 255, 255}}
	tex_h, tok := oregl.texture_create_slice(ctx, oregl.Texture_Desc{width = 2, height = 2, format = .RGBA8, label = "w2_tex"}, px_init[:])
	testing.expect(t, tok)
	defer oregl.texture_destroy(ctx, tex_h)
	testing.expect(t, oregl.texture_subimage_slice(ctx, tex_h, px_init[:]))

	smp_h, smok := oregl.sampler_create(ctx, oregl.Sampler_Desc{label = "w2_sampler"})
	testing.expect(t, smok)
	defer oregl.sampler_destroy(ctx, smp_h)

	rb_h, rbok := oregl.renderbuffer_create(ctx, oregl.Renderbuffer_Desc{width = 8, height = 8, format = .Depth24, label = "w2_rb"})
	testing.expect(t, rbok)
	defer oregl.renderbuffer_destroy(ctx, rb_h)

	mrt_fb, mok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width         = 16,
		height        = 16,
		color_formats = []oregl.Texture_Format{.RGBA8, .RGBA16F},
		depth         = true,
		label         = "w2_mrt",
	})
	testing.expect(t, mok)
	defer oregl.framebuffer_destroy(ctx, mrt_fb)
	testing.expect(t, oregl.framebuffer_is_valid(ctx, mrt_fb))

	res_fb, rok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width         = 16,
		height        = 16,
		color_formats = []oregl.Texture_Format{.RGBA8, .RGBA16F},
		depth         = true,
		label         = "w2_resolve",
	})
	testing.expect(t, rok)
	defer oregl.framebuffer_destroy(ctx, res_fb)

	Struct_Layout_Test :: struct {
		pos:   [3]f32,
		id:    i32,
		uv:    [2]u16,
		xform: matrix[4, 4]f32,
		tint:  [4]f32,
	}
	vbuf, vbok := oregl.buffer_create(ctx, oregl.Buffer_Desc{target = .Array, size = 256, label = "w2_vbuf"})
	testing.expect(t, vbok)
	defer oregl.buffer_destroy(ctx, vbuf)
	attrs, aok := oregl.attributes_from_struct(Struct_Layout_Test, vbuf, start_location = 1, divisor = 1, allocator = ctx.allocator)
	testing.expect(t, aok)
	defer delete(attrs, ctx.allocator)
	testing.expect_value(t, len(attrs), 5)
	testing.expect_value(t, attrs[0].location, i32(1))
	testing.expect_value(t, attrs[0].size, i32(3))
	testing.expect_value(t, attrs[0].type, oregl.Data_Type.F32)
	testing.expect_value(t, attrs[1].location, i32(2))
	testing.expect_value(t, attrs[1].integer, true)
	testing.expect_value(t, attrs[2].location, i32(3))
	testing.expect_value(t, attrs[2].type, oregl.Data_Type.U16)
	testing.expect_value(t, attrs[2].integer, true)
	testing.expect_value(t, attrs[3].location, i32(4))
	testing.expect_value(t, attrs[3].matrix_cols, i32(4))
	testing.expect_value(t, attrs[4].location, i32(8))
	testing.expect_value(t, attrs[4].divisor, u32(1))

	Bad_Struct :: struct {
		name: string,
	}
	bad_attrs, bad_aok := oregl.attributes_from_struct(Bad_Struct, vbuf, allocator = ctx.allocator)
	testing.expect(t, !bad_aok && bad_attrs == nil)

	vao_h, vok := oregl.vao_create(ctx, oregl.VAO_Desc{attributes = attrs, count = 3, label = "w2_vao"})
	testing.expect(t, vok)
	defer oregl.vao_destroy(ctx, vao_h)

	cmd, cok := oregl.command_create(ctx, oregl.Command_Desc{
		vert    = MOCK_VERT,
		frag    = MOCK_FRAG,
		count   = 3,
		profile = true,
		label   = "w2_cmd",
	})
	testing.expect(t, cok)
	defer oregl.command_destroy(ctx, cmd)
	testing.expect(t, ms.label_calls >= labels_before + 9)

	testing.expect(t, oregl.draw_u(ctx, cmd, {name = "u_color", value = [4]f32{1, 0, 0, 1}}))
	_ = oregl.poll_timers(ctx)
	st := oregl.command_stats(ctx, cmd)
	testing.expect_value(t, st.draw_count, u64(1))
	testing.expect(t, st.last_cpu_time_ns >= 0)
	testing.expect(t, st.last_gpu_time_ns > 0)

	scope_cmd, scok := oregl.command_create(ctx, oregl.Command_Desc{vert = MOCK_VERT, frag = MOCK_FRAG, count = 3})
	testing.expect(t, scok)
	defer oregl.command_destroy(ctx, scope_cmd)
	testing.expect(t, oregl.scope_call(ctx, scope_cmd, {}, nil, proc(c: ^oregl.Context, _: rawptr) {
		_ = oregl.draw_scoped_u(c, {name = "u_color", value = [4]f32{0, 1, 0, 1}})
	}))

	cc_good := [2]Maybe([4]f32){[4]f32{1, 0, 0, 1}, nil}
	cc_too_many := [3]Maybe([4]f32){[4]f32{1, 0, 0, 1}, nil, nil}
	testing.expect(t, !oregl.pass_begin(ctx, oregl.Pass_Desc{clear_colors = cc_good[:]}))
	testing.expect(t, !oregl.pass_begin(ctx, oregl.Pass_Desc{framebuffer = mrt_fb, clear_colors = cc_too_many[:]}))
	testing.expect(t, !oregl.pass_begin(ctx, oregl.Pass_Desc{framebuffer = mrt_fb, resolve_fbo = res_fb, resolve_attachment = 2}))
	testing.expect(t, !oregl.pass_begin(ctx, oregl.Pass_Desc{framebuffer = mrt_fb, resolve_fbo = res_fb, resolve_attachment = -1}))
	testing.expect(t, !oregl.pass_begin(ctx, oregl.Pass_Desc{framebuffer = mrt_fb, state = oregl.State_Overrides{framebuffer = res_fb}}))

	blits_before := ms.blit_calls
	clears_before := ms.clear_calls
	testing.expect(t, oregl.pass_begin(ctx, oregl.Pass_Desc{
		framebuffer        = mrt_fb,
		state              = oregl.State_Overrides{cull = oregl.cull_state(true, .Back)},
		ubos               = {{block_name = "TestUBO", buffer = ubo_buf}},
		clear_colors       = cc_good[:],
		resolve_fbo        = res_fb,
		resolve_attachment = 1,
		resolve_depth      = true,
		resolve_filter     = .Nearest,
	}))
	testing.expect_value(t, ms.clear_calls, clears_before + 1)
	testing.expect(t, oregl.draw_u(ctx, cmd, {name = "u_color", value = [4]f32{0.5, 0.5, 0.5, 1}}))
	testing.expect(t, ms.enabled_caps[TEST_GL_CULL_FACE])
	oregl.pass_end(ctx)
	testing.expect_value(t, ms.blit_calls, blits_before + 2)
	testing.expect_value(t, len(ctx.scoped_ubos), 0)
	testing.expect_value(t, len(ctx.scope_owned_ubos), 0)

	rp_out: [4]u8
	testing.expect(t, oregl.read_pixels_slice(ctx, oregl.Read_Options{width = 1, height = 1, framebuffer = res_fb, format = .RGBA8}, rp_out[:]))

	cp, cpok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag    = MOCK_FRAG,
		profile = true,
		label   = "w2_cp",
	})
	testing.expect(t, cpok)
	defer oregl.compute_pass_destroy(ctx, &cp)
	testing.expect(t, oregl.compute_pass_is_valid(ctx, cp))
	testing.expect(t, !oregl.compute_pass_is_valid(ctx, {}))
	testing.expect(t, oregl.compute_pass_present(ctx, cp))
	testing.expect_value(t, oregl.compute_pass_stats(ctx, cp).draw_count, u64(1))
	testing.expect(t, oregl.compute_pass_reload_shader(ctx, cp, MOCK_FRAG))

	pp, ppok := oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{width = 4, height = 4, formats = []oregl.Texture_Format{.RGBA32F, .RGBA32F}, label = "w2_pp"})
	testing.expect(t, ppok)
	defer oregl.ping_pong_destroy(ctx, &pp)
	testing.expect(t, oregl.compute_pass_step_mrt(ctx, cp, &pp, []string{"u_a", "u_b"}, sampler = smp_h))
	pp_out: [16][4]f32
	testing.expect(t, oregl.ping_pong_readback_slice(ctx, &pp, pp_out[:], 0))

	pp3, pp3ok := oregl.ping_pong_3d_create(ctx, oregl.Ping_Pong_3D_Desc{width = 2, height = 2, depth = 2, format = .RGBA32F, label = "w2_pp3"})
	testing.expect(t, pp3ok)
	defer oregl.ping_pong_3d_destroy(ctx, &pp3)
	vol_in: [8][4]f32
	vol_layer: [4][4]f32
	testing.expect(t, oregl.ping_pong_3d_upload_slice(ctx, &pp3, vol_in[:]))
	testing.expect(t, oregl.ping_pong_3d_readback_layer_slice(ctx, &pp3, 0, vol_layer[:]))

	cube_fb, cube_ok := oregl.framebuffer_cube_create(ctx, oregl.Framebuffer_Cube_Desc{radius = 8, color_format = .RGBA8, depth = true, label = "w2_cube"})
	testing.expect(t, cube_ok)
	defer oregl.framebuffer_cube_destroy(ctx, cube_fb)

	arb, arbok := oregl.async_readback_create(ctx, 1, 1, .RGBA32F)
	testing.expect(t, arbok)
	defer oregl.async_readback_destroy(ctx, &arb)
	testing.expect(t, oregl.async_readback_can_begin(&arb))
	testing.expect(t, oregl.async_readback_begin(ctx, &arb, res_fb))
	arb_px: [4]f32
	testing.expect(t, oregl.async_readback_poll_slice(ctx, &arb, arb_px[:]))
	testing.expect(t, oregl.async_readback_begin(ctx, &arb, res_fb))
	testing.expect(t, oregl.async_readback_read_slice(ctx, &arb, arb_px[:]))

	tf_s, tfsok := oregl.tf_ping_pong_create(ctx, oregl.TF_Ping_Pong_Desc{
		vert             = "#version 300 es\nin float a_v; out float v_o; void main() { v_o = a_v; }\n",
		varyings         = []string{"v_o"},
		mode             = .Separate,
		element_count    = 4,
		separate_strides = []int{4},
		attributes       = []oregl.Attribute_Desc{{name = "a_v", size = 1, stride = 4}},
		label            = "w2_tf_s",
	})
	testing.expect(t, tfsok)
	defer oregl.tf_ping_pong_destroy(ctx, &tf_s)
	tf_seed := [4]f32{1, 2, 3, 4}
	testing.expect(t, oregl.tf_ping_pong_upload_slice(ctx, &tf_s, tf_seed[:]))
	testing.expect(t, oregl.tf_ping_pong_upload_at_slice(ctx, &tf_s, 0, tf_seed[:]))
	tf_buf_out: [4]f32
	testing.expect(t, oregl.tf_ping_pong_readback_at_slice(ctx, &tf_s, 0, tf_buf_out[:]))

	sp, spok := oregl.scatter_pass_create(ctx, oregl.Scatter_Pass_Desc{
		vert    = MOCK_VERT,
		op      = .Add,
		profile = true,
		label   = "w2_scatter",
	})
	testing.expect(t, spok)
	defer oregl.scatter_pass_destroy(ctx, &sp)
	testing.expect(t, oregl.scatter_pass_is_valid(ctx, sp))
	testing.expect(t, !oregl.scatter_pass_is_valid(ctx, {}))
	testing.expect_value(t, oregl.scatter_pass_stats(ctx, sp).draw_count, u64(0))
	testing.expect(t, oregl.scatter_pass_reload_shader(ctx, sp, MOCK_VERT))

	tdir, td_err := os.temp_dir(ctx.allocator)
	testing.expect(t, td_err == nil)
	defer delete(tdir, ctx.allocator)
	sp_file := "oregl_w2_scatter_test.vert"
	sp_full := fmt.aprintf("%s/%s", tdir, sp_file, allocator = ctx.allocator)
	defer delete(sp_full, ctx.allocator)
	defer os.remove(sp_full)
	testing.expect(t, os.write_entire_file_from_string(sp_full, MOCK_VERT) == nil)

	w := oregl.shader_watcher_init(ctx, 0.1)
	defer oregl.shader_watcher_destroy(&w)
	oregl.shader_watcher_set_base_dir(&w, tdir)
	testing.expect(t, oregl.shader_watcher_watch_scatter_pass(&w, sp, sp_file))
	testing.expect(t, os.write_entire_file_from_string(sp_full, "#version 300 es\nin vec2 a_pos; void main() { gl_Position = vec4(a_pos * 0.5, 0.0, 1.0); }\n") == nil)
	tfut := time.time_add(time.now(), 2 * time.Second)
	testing.expect(t, os.chtimes(sp_full, tfut, tfut) == nil)
	rw, fw := oregl.shader_watcher_poll(&w, 0.2)
	testing.expect_value(t, rw, 1)
	testing.expect_value(t, fw, 0)

	restore_labels_before := ms.label_calls
	oregl.notify_context_lost(ctx)
	oregl.notify_context_restored(ctx)
	testing.expect(t, ms.label_calls >= restore_labels_before + 9)

	testing.expect_value(t, ms.double_delete_count, 0)
}

@(test)
test_render2d_retrospective_additions_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend = .Mock,
		width   = 64,
		height  = 64,
	})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)
	oregl.set_validation_mode(ctx, .Strict)

	b_def := oregl.blend_state()
	testing.expect(t, b_def.enable && b_def.src_rgb == .One && b_def.dst_rgb == .Zero && b_def.eq_rgb == .Add && b_def.eq_alpha == .Add)
	b_add1 := oregl.blend_additive_one()
	testing.expect(t, b_add1.enable && b_add1.src_rgb == .One && b_add1.dst_rgb == .One && b_add1.src_alpha == .One && b_add1.dst_alpha == .One && b_add1.eq_rgb == .Add)

	Test_Kind :: enum u32 { A, B }
	Test_Flag :: enum u32 { F0, F1 }
	Test_Flags :: bit_set[Test_Flag; u32]
	Test_Inst :: struct {
		pos:   [2]f32,
		flags: Test_Flags,
		kind:  Test_Kind,
		_pad0: u32 `oregl:"skip"`,
		_pad1: u32 `oregl:"-"`,
	}
	Test_All_Skip :: struct {
		_p: u32 `oregl:"skip"`,
	}

	vbuf, vb_ok := oregl.buffer_create(ctx, oregl.Buffer_Desc{target = .Array, usage = .Dynamic_Draw, size = 128})
	testing.expect(t, vb_ok)
	defer oregl.buffer_destroy(ctx, vbuf)

	attrs, aok := oregl.attributes_from_struct(Test_Inst, vbuf, 0, 1, 0, ctx.allocator)
	testing.expect(t, aok)
	defer delete(attrs, ctx.allocator)
	testing.expect_value(t, len(attrs), 3)
	testing.expect(t, attrs[0].location == 0 && attrs[0].type == .F32 && !attrs[0].integer && attrs[0].size == 2 && attrs[0].divisor == 1)
	testing.expect(t, attrs[1].location == 1 && attrs[1].type == .U32 && attrs[1].integer && attrs[1].size == 1 && attrs[1].offset == offset_of(Test_Inst, flags))
	testing.expect(t, attrs[2].location == 2 && attrs[2].type == .U32 && attrs[2].integer && attrs[2].size == 1 && attrs[2].offset == offset_of(Test_Inst, kind))

	_, skip_ok := oregl.attributes_from_struct(Test_All_Skip, vbuf, 0, 0, 0, ctx.allocator)
	testing.expect(t, !skip_ok)

	mip_fb, mip_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 32,
		height       = 32,
		color_format = .RGBA8,
		color_filter = .Linear,
		color_wrap   = .Clamp_To_Edge,
		color_mipmap = true,
	})
	testing.expect(t, mip_ok)
	defer oregl.framebuffer_destroy(ctx, mip_fb)
	testing.expect(t, oregl.framebuffer_generate_mipmaps(ctx, mip_fb))
	testing.expect(t, !oregl.framebuffer_generate_mipmaps(ctx, mip_fb, 1))
	testing.expect(t, !oregl.framebuffer_generate_mipmaps(ctx, {}))

	_, bad_int_mip := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 16,
		height       = 16,
		color_format = .RGBA8UI,
		color_mipmap = true,
	})
	testing.expect(t, !bad_int_mip)

	_, bad_msaa_mip := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{
		width        = 16,
		height       = 16,
		color_format = .RGBA8,
		samples      = 4,
		color_mipmap = true,
	})
	testing.expect(t, !bad_msaa_mip)

	ctx.limits.color_buffer_float = true
	ctx.limits.color_buffer_half_float = true
	testing.expect(t, oregl.format_is_color_renderable(ctx, .RG16F))
	testing.expect(t, !oregl.format_is_color_renderable(ctx, .Depth24))
	f0, f0_ok := oregl.choose_color_format(ctx, .RG16F, .RGBA16F, .RGBA8)
	testing.expect(t, f0_ok && f0 == .RG16F)

	ctx.limits.color_buffer_float = false
	ctx.limits.color_buffer_half_float = true
	testing.expect(t, !oregl.format_is_color_renderable(ctx, .RG16F))
	testing.expect(t, oregl.format_is_color_renderable(ctx, .RGBA16F))
	f1, f1_ok := oregl.choose_color_format(ctx, .RG16F, .RGBA16F, .RGBA8)
	testing.expect(t, f1_ok && f1 == .RGBA16F)

	ctx.limits.color_buffer_half_float = false
	f2, f2_ok := oregl.choose_color_format(ctx, .RG16F, .RGBA16F, .RGBA8)
	testing.expect(t, f2_ok && f2 == .RGBA8)
	_, f3_ok := oregl.choose_color_format(ctx, .RG16F, .RGBA16F)
	testing.expect(t, !f3_ok)

	cmd, cmd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
		state = oregl.State_Overrides{blend = oregl.blend_additive_one()},
	})
	testing.expect(t, cmd_ok)
	defer oregl.command_destroy(ctx, cmd)

	oregl.begin_frame(ctx, 0.016)
	testing.expect_value(t, ctx.stats.frame_draw_calls, u64(0))
	testing.expect(t, oregl.draw(ctx, cmd))
	testing.expect(t, oregl.draw(ctx, cmd))
	testing.expect_value(t, ctx.stats.frame_draw_calls, u64(2))
	testing.expect(t, ctx.stats.frame_state_changes > 0)
	f1_states := ctx.stats.frame_state_changes

	oregl.begin_frame(ctx, 0.016)
	testing.expect_value(t, ctx.stats.last_frame_draw_calls, u64(2))
	testing.expect_value(t, ctx.stats.last_frame_state_changes, f1_states)
	testing.expect_value(t, ctx.stats.frame_draw_calls, u64(0))
	testing.expect_value(t, ctx.stats.frame_state_changes, u64(0))
	testing.expect(t, oregl.draw(ctx, cmd))
	testing.expect_value(t, ctx.stats.frame_draw_calls, u64(1))
	testing.expect_value(t, ctx.stats.draw_calls, u64(3))
}

@(test)
test_shader_qol_line_mapping_global_defines_watcher_and_ubo_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{
		backend    = .Mock,
		width      = 64,
		height     = 64,
		validation = .Strict,
	})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)
	ms := oregl.mock_state(ctx)
	testing.expect(t, ms != nil)

	src_defs := "#version 300 es\nprecision highp float;\nout vec4 o;\nvoid main() { o = vec4(1.0); }\n"
	defs := [1]oregl.Shader_Define{{name = "USE_TEST", value = "1"}}
	gl_with_defs := oregl.prepare_shader_source(src_defs, .OpenGL, ctx.allocator, defs[:])
	defer delete(gl_with_defs, ctx.allocator)
	testing.expect(t, strings.contains(gl_with_defs, "#define USE_TEST 1\n#line 2 0\n"))
	testing.expect(t, !strings.contains(gl_with_defs, "precision highp float;"))

	wgl_with_defs := oregl.prepare_shader_source(src_defs, .WebGL2, ctx.allocator, defs[:])
	defer delete(wgl_with_defs, ctx.allocator)
	testing.expect(t, strings.contains(wgl_with_defs, "#define USE_TEST 1\n#line 2 0\n"))

	wgl_vless := oregl.prepare_shader_source("out vec4 o;\nvoid main() { o = vec4(1.0); }\n", .WebGL2, ctx.allocator)
	defer delete(wgl_vless, ctx.allocator)
	testing.expect(t, strings.contains(wgl_vless, "#line 1 0\n"))

	inc_err_src := "vec4 helper() {\n    return bad_sym;\n}\n"
	frag_inc_src := "#version 300 es\nprecision highp float;\n#include \"inc_err.glsl\"\nout vec4 o;\nvoid main() { o = helper(); }\n"
	testing.expect(t, oregl.shader_register_include(ctx, "inc_err.glsl", inc_err_src))
	defer oregl.shader_unregister_include(ctx, "inc_err.glsl")

	ms.fail_next_compile = true
	ms.fail_next_compile_stage = .Fragment
	ms.mock_compile_error_log = "ERROR: 1:2: 'bad_sym' : undeclared identifier"
	_, angle_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = oregl.GPGPU_FULLSCREEN_VERT,
		frag  = frag_inc_src,
		count = 3,
		label = "my_pass",
	})
	testing.expect(t, !angle_ok)
	testing.expect(t, strings.contains(ctx.last_error, "[my_pass]"))
	testing.expect(t, strings.contains(ctx.last_error, "inc_err.glsl:2"))
	testing.expect(t, strings.contains(ctx.last_error, "2 |     return bad_sym;"))

	ms.fail_next_compile = true
	ms.fail_next_compile_stage = .Fragment
	ms.mock_compile_error_log = "1(2) : error C1008: undefined variable \"bad_sym\""
	_, nv_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = oregl.GPGPU_FULLSCREEN_VERT,
		frag  = frag_inc_src,
		count = 3,
		label = "nv_pass",
	})
	testing.expect(t, !nv_ok)
	testing.expect(t, strings.contains(ctx.last_error, "[nv_pass]"))
	testing.expect(t, strings.contains(ctx.last_error, "inc_err.glsl:2"))
	testing.expect(t, strings.contains(ctx.last_error, "2 |     return bad_sym;"))
	ms.mock_compile_error_log = ""

	testing.expect(t, !oregl.shader_set_global_define(ctx, "", "1"))
	testing.expect(t, !oregl.shader_set_global_define(ctx, "BAD NAME", "1"))
	testing.expect(t, oregl.shader_set_global_define(ctx, "QUALITY", "1"))
	testing.expect(t, oregl.shader_set_global_define(ctx, "USE_BLOOM", "1"))

	gd_cmd1, gd_ok1 := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = MOCK_VERT,
		frag  = MOCK_FRAG,
		count = 3,
		label = "gd_cmd1",
	})
	testing.expect(t, gd_ok1)
	defer oregl.command_destroy(ctx, gd_cmd1)

	gd_cmd2, gd_ok2 := oregl.command_create(ctx, oregl.Command_Desc{
		vert    = MOCK_VERT,
		frag    = MOCK_FRAG,
		count   = 3,
		defines = []oregl.Shader_Define{{name = "QUALITY", value = "2"}},
		label   = "gd_cmd2",
	})
	testing.expect(t, gd_ok2)
	defer oregl.command_destroy(ctx, gd_cmd2)
	testing.expect_value(t, ctx.stats.program_count, 2)

	testing.expect(t, oregl.shader_set_global_define(ctx, "QUALITY", "3"))
	r_all, f_all := oregl.shader_reload_all_programs(ctx)
	testing.expect_value(t, r_all, 2)
	testing.expect_value(t, f_all, 0)

	testing.expect(t, oregl.shader_set_global_define(ctx, "QUALITY", "4"))
	ms.fail_next_compile = true
	r_fail, f_fail := oregl.shader_reload_all_programs(ctx)
	testing.expect_value(t, r_fail, 1)
	testing.expect_value(t, f_fail, 1)

	testing.expect(t, oregl.shader_unset_global_define(ctx, "USE_BLOOM"))
	testing.expect(t, !oregl.shader_unset_global_define(ctx, "USE_BLOOM"))
	oregl.shader_clear_global_defines(ctx)

	Watch_Log :: struct {
		events: [dynamic]oregl.Shader_Reload_Kind,
		oks:    [dynamic]bool,
		errors: int,
		labels: int,
	}
	wlog := Watch_Log{
		events = make([dynamic]oregl.Shader_Reload_Kind, ctx.allocator),
		oks    = make([dynamic]bool, ctx.allocator),
	}
	defer delete(wlog.events)
	defer delete(wlog.oks)

	on_reload := proc(ev: oregl.Shader_Reload_Event, ud: rawptr) {
		l := cast(^Watch_Log)ud
		append(&l.events, ev.kind)
		append(&l.oks, ev.ok)
		if len(ev.error) > 0 {
			l.errors += 1
		}
		if len(ev.label) > 0 {
			l.labels += 1
		}
	}

	tdir, td_err := os.temp_dir(ctx.allocator)
	testing.expect(t, td_err == nil)
	defer delete(tdir, ctx.allocator)
	sub_dir := fmt.aprintf("%s/oregl_sqol_watch_%d", tdir, time.now()._nsec, allocator = ctx.allocator)
	defer delete(sub_dir, ctx.allocator)
	testing.expect(t, os.make_directory(sub_dir) == nil)
	defer os.remove(sub_dir)

	dir_inc_path := fmt.aprintf("%s/dir_common.glsl", sub_dir, allocator = ctx.allocator)
	dir_frag_path := fmt.aprintf("%s/dir_pass.frag", sub_dir, allocator = ctx.allocator)
	defer delete(dir_inc_path, ctx.allocator)
	defer delete(dir_frag_path, ctx.allocator)
	defer os.remove(dir_inc_path)
	defer os.remove(dir_frag_path)

	dir_inc_v1 := "vec4 dir_tint() { return vec4(1.0); }\n"
	dir_frag_v1 := "#version 300 es\nprecision highp float;\n#include \"dir_common.glsl\"\nout vec4 o;\nvoid main() { o = dir_tint(); }\n"
	testing.expect(t, os.write_entire_file_from_string(dir_inc_path, dir_inc_v1) == nil)
	testing.expect(t, os.write_entire_file_from_string(dir_frag_path, dir_frag_v1) == nil)

	w := oregl.shader_watcher_init(ctx, 0.1)
	defer oregl.shader_watcher_destroy(&w)
	oregl.shader_watcher_set_base_dir(&w, sub_dir)
	oregl.shader_watcher_set_callback(&w, on_reload, &wlog)
	inc_watched := oregl.shader_watcher_watch_includes_dir(&w, "", ".glsl", true)
	testing.expect_value(t, inc_watched, 1)
	defer oregl.shader_unregister_include(ctx, "dir_common.glsl")

	wcp, wcp_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = dir_frag_v1,
		label = "dir_compute",
	})
	testing.expect(t, wcp_ok)
	defer oregl.compute_pass_destroy(ctx, &wcp)

	batch_watched := oregl.shader_watcher_watch_batch(&w, {
		{compute_pass = wcp, frag_path = "dir_pass.frag"},
	})
	testing.expect_value(t, batch_watched, 1)

	dir_inc_v2 := "vec4 dir_tint() { return vec4(0.5); }\n"
	testing.expect(t, os.write_entire_file_from_string(dir_inc_path, dir_inc_v2) == nil)
	mt1 := time.time_add(time.now(), 2 * time.Second)
	testing.expect(t, os.chtimes(dir_inc_path, mt1, mt1) == nil)
	wr1, wf1 := oregl.shader_watcher_poll(&w, 0.2)
	testing.expect_value(t, wr1, 1)
	testing.expect_value(t, wf1, 0)
	testing.expect(t, len(wlog.events) >= 2)
	testing.expect_value(t, wlog.events[0], oregl.Shader_Reload_Kind.Include)
	testing.expect_value(t, wlog.events[1], oregl.Shader_Reload_Kind.Compute_Pass)
	testing.expect(t, wlog.labels >= 1)

	dir_frag_v2 := "#version 300 es\nprecision highp float;\n#include \"dir_common.glsl\"\nout vec4 o;\nvoid main() { o = dir_tint() * 0.2; }\n"
	testing.expect(t, os.write_entire_file_from_string(dir_frag_path, dir_frag_v2) == nil)
	mt2 := time.time_add(time.now(), 4 * time.Second)
	testing.expect(t, os.chtimes(dir_frag_path, mt2, mt2) == nil)
	ms.fail_next_compile = true
	wr2, wf2 := oregl.shader_watcher_poll(&w, 0.2)
	testing.expect_value(t, wr2, 0)
	testing.expect_value(t, wf2, 1)
	testing.expect_value(t, wlog.errors, 1)
}

@(test)
test_uniform_sampler_and_empty_binding_skip_mock :: proc(t: ^testing.T) {
	ctx, ok := oregl.init(oregl.Init_Options{backend = .Mock, width = 64, height = 64})
	testing.expect(t, ok)
	defer oregl.destroy(ctx)
	ms := oregl.mock_state(ctx)

	tex, tex_ok := oregl.texture_create(ctx, oregl.Texture_Desc{width = 8, height = 8, format = .RGBA8})
	testing.expect(t, tex_ok)
	defer oregl.texture_destroy(ctx, tex)

	fbo, fbo_ok := oregl.framebuffer_create(ctx, oregl.Framebuffer_Desc{width = 8, height = 8, color_format = .RGBA8})
	testing.expect(t, fbo_ok)
	defer oregl.framebuffer_destroy(ctx, fbo)

	cube_fbo, cube_ok := oregl.framebuffer_cube_create(ctx, oregl.Framebuffer_Cube_Desc{radius = 8, color_format = .RGBA8})
	testing.expect(t, cube_ok)
	defer oregl.framebuffer_cube_destroy(ctx, cube_fbo)

	samp, samp_ok := oregl.sampler_create(ctx, oregl.Sampler_Desc{min_filter = .Linear, mag_filter = .Linear})
	testing.expect(t, samp_ok)
	defer oregl.sampler_destroy(ctx, samp)

	ub_tex := oregl.uniform_sampler("u_tex", {source = tex, sampler = samp})
	testing.expect_value(t, ub_tex.name, "u_tex")
	testing.expect_value(t, ub_tex.sampler, samp)
	tv, is_tex := ub_tex.value.(oregl.Texture_Handle)
	testing.expect(t, is_tex && tv == tex)

	ub_fbo := oregl.uniform_sampler("u_fbo", {source = fbo})
	fv, is_fbo := ub_fbo.value.(oregl.Framebuffer_Handle)
	testing.expect(t, is_fbo && fv == fbo)

	ub_cube := oregl.uniform_sampler("u_cube", {source = cube_fbo})
	cv, is_cube := ub_cube.value.(oregl.Framebuffer_Cube_Handle)
	testing.expect(t, is_cube && cv == cube_fbo)

	ub_nil := oregl.uniform_sampler("u_empty", {})
	testing.expect_value(t, ub_nil.name, "")

	vert := "#version 300 es\nvoid main() { gl_Position = vec4(0.0); }\n"
	frag := "#version 300 es\nprecision highp float;\nuniform float u_a;\nuniform float u_b;\nuniform sampler2D u_tex;\nuniform sampler2D u_fbo;\nout vec4 o;\nvoid main() { o = vec4(u_a, u_b, 0.0, 1.0) + texture(u_tex, vec2(0.0)) + texture(u_fbo, vec2(0.0)); }\n"

	cmd, cmd_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = vert,
		frag  = frag,
		count = 3,
		uniforms = {
			{name = "u_a", value = f32(1.0)},
			{},
			ub_tex,
			{},
		},
	})
	testing.expect(t, cmd_ok)
	defer oregl.command_destroy(ctx, cmd)

	scope_cmd, sc_ok := oregl.command_create(ctx, oregl.Command_Desc{
		uniforms = {{}, {name = "u_b", value = f32(5.0)}, {}},
	})
	testing.expect(t, sc_ok)
	defer oregl.command_destroy(ctx, scope_cmd)

	u_before := ms.uniform_calls
	tex_before := ms.bind_texture_calls
	samp_before := ms.bind_sampler_calls
	oregl.draw_u(ctx, cmd, {}, {name = "u_b", value = f32(2.0)}, ub_fbo, {})
	testing.expect_value(t, ms.uniform_calls - u_before, 4)
	testing.expect_value(t, ms.bind_texture_calls - tex_before, 2)
	testing.expect_value(t, ms.bind_sampler_calls - samp_before, 1)

	u_batch_before := ms.uniform_calls
	items := [2]oregl.Draw_Args{
		{uniforms = {{}, {name = "u_a", value = f32(9.0)}, {name = "u_b", value = f32(3.0)}, {}}},
		{uniforms = {{name = "u_b", value = f32(4.0)}, {}}},
	}
	oregl.draw_batch(ctx, cmd, items[:])
	testing.expect_value(t, ms.uniform_calls - u_batch_before, 6)

	u_scope_before := ms.uniform_calls
	oregl.scope_begin(ctx, scope_cmd, oregl.Draw_Args{
		uniforms = {{}, {name = "u_b", value = f32(6.0)}, {}},
	})
	oregl.draw(ctx, cmd)
	oregl.scope_end(ctx)
	testing.expect_value(t, ms.uniform_calls - u_scope_before, 4)

	cp, cp_ok := oregl.compute_pass_create(ctx, oregl.Compute_Pass_Desc{
		frag  = frag,
		label = "skip_empty_cp",
	})
	testing.expect(t, cp_ok)
	defer oregl.compute_pass_destroy(ctx, &cp)

	pp, pp_ok := oregl.ping_pong_create(ctx, oregl.Ping_Pong_Desc{width = 8, height = 8, format = .RGBA8})
	testing.expect(t, pp_ok)
	defer oregl.ping_pong_destroy(ctx, &pp)

	u_cp_before := ms.uniform_calls
	oregl.compute_pass_step(ctx, cp, &pp, "u_fbo", {
		{},
		{name = "u_a", value = f32(1.0)},
		{},
		ub_tex,
	})
	testing.expect_value(t, ms.uniform_calls - u_cp_before, 3)

	b2 := [2][2]bool{{true, false}, {false, true}}
	b3 := [1][3]bool{{true, true, false}}
	b4 := [1][4]bool{{true, false, true, false}}
	m23 := [2]matrix[2, 3]f32{}
	m32 := [2]matrix[3, 2]f32{}
	m24 := [2]matrix[2, 4]f32{}
	m42 := [2]matrix[4, 2]f32{}
	m34 := [2]matrix[3, 4]f32{}
	m43 := [2]matrix[4, 3]f32{}

	ext_cmd, ext_ok := oregl.command_create(ctx, oregl.Command_Desc{
		vert  = vert,
		frag  = frag,
		count = 3,
		uniforms = {
			{name = "u_b2", value = b2[:]},
			{name = "u_b3", value = b3[:]},
			{name = "u_b4", value = b4[:]},
			{name = "u_m23", value = m23[:]},
			{name = "u_m32", value = m32[:]},
			{name = "u_m24", value = m24[:]},
			{name = "u_m42", value = m42[:]},
			{name = "u_m34", value = m34[:]},
			{name = "u_m43", value = m43[:]},
		},
	})
	testing.expect(t, ext_ok)
	defer oregl.command_destroy(ctx, ext_cmd)

	u_ext_before := ms.uniform_calls
	oregl.draw(ctx, ext_cmd)
	testing.expect_value(t, ms.uniform_calls - u_ext_before, 9)
}
